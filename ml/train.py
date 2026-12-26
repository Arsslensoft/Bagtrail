#!/usr/bin/env python3
"""Trains the item model on a GPU: first two large teachers, then the small
model the app ships. Runs on a T4; see colab.sh.

    python3 train.py --names build/names.tsv --generated generated.tsv

The teachers are multilingual encoders (BAAI/bge-m3 and
intfloat/multilingual-e5-large, both MIT). They know what words mean in a
hundred languages, and are a thousand times too big for a phone. Each learns
from half of the names in the sources, which are often labelled wrong, and
from all of ours. It then scores the half it never saw, so that a wrong label
isn't learnt twice, and a million names put together from pieces of others.
The small model (reader.py) learns those scores.

Without a GPU, --labels-only leaves the teachers out and trains the small model
on the labels as they are: some two hours on four cores, and less accurate.

Writes student.npz, for measure.py. Tuned on the dev names only: the test
names never leave the computer that measures.
"""

import argparse
import collections
import math
import pathlib
import random
import re
import time
import zlib

import numpy as np
import torch
from torch import nn
from torch.nn import functional as F

import names as N
import reader as R

SEED = 7
TEACHERS = ("BAAI/bge-m3", "intfloat/multilingual-e5-large")
TRAITS, INDEX = N.TRAITS, N.INDEX
# Of the names a step sees, how many are of things with no trait: most of what
# people pack is, and a model that seldom sees any finds food everywhere.
ORDINARY = 0.42
# A trait a thing may have must not score below this. The app takes a score near
# nothing for a sure no, and a laptop does have a battery in it.
MAYBE = 0.1
GPU = "cuda" if torch.cuda.is_available() else "cpu"
START = time.time()


def say(*words):
    print(f"[{(time.time() - START) / 60:5.1f}]", *words, flush=True)


def loss_of(logits, goal, care):
    """How far off the scores are. Where the label is only a maybe (care is
    0), any score is as good as another, but for a sure no."""
    maybe = torch.maximum(logits.detach().float().sigmoid(), goal.clamp(min=MAYBE))
    return F.binary_cross_entropy_with_logits(logits, torch.where(care > 0, goal, maybe), reduction="none").sum(1).mean()


# ---------------------------------------------------------------------------
# Names
# ---------------------------------------------------------------------------


class Names:
    """Names with what each is: target holds the traits, care where they are
    known, weight how often a name is seen, trust how much its label counts
    beside a teacher's score."""

    def __init__(self):
        self.texts, self.target, self.care, self.weight, self.trust, self.kind = [], [], [], [], [], []

    def add(self, text, sure, maybe, weight, trust):
        target, care = np.zeros(len(TRAITS), np.float32), np.ones(len(TRAITS), np.float32)
        sure = N.implied(sure)
        for trait in N.implied(maybe) - sure:
            care[INDEX[trait]] = 0
        for trait in sure:
            target[INDEX[trait]] = 1
        self.texts.append(text)
        self.target.append(target)
        self.care.append(care)
        self.weight.append(weight)
        self.trust.append(trust)
        self.kind.append(N.frame_kind(sure))

    def close(self):
        self.target, self.care = np.stack(self.target), np.stack(self.care)
        self.weight, self.trust = np.array(self.weight, np.float32), np.array(self.trust, np.float32)
        return self

    def chance(self, among):
        """How often to draw each: rare traits more than their share."""
        real = self.target * self.care
        sizes = np.maximum((real * self.weight[:, None])[among].sum(0), 1)
        plain = real.sum(1) == 0
        chance = self.weight * np.where(plain, 1, (real / np.sqrt(sizes)).max(1)) * among
        chance[plain] *= ORDINARY / chance[plain].sum()
        chance[~plain] *= (1 - ORDINARY) / chance[~plain].sum()
        return chance


# An amount's unit that lost its number says nothing.
_unit = re.compile(r"^(?:ml|cl|dl|l|mg|g|kg|oz|lb|mm|cm|er|мл|л|г|кг)\.? (?=\S)")


def read_names(path, generated, held_out):
    found, unsure = Names(), []
    seen = set()
    for line in path.read_text(encoding="utf-8").splitlines()[1:]:
        text, traits, weight, _ = line.split("\t")
        traits = [] if traits == "-" else traits.split(",")
        weight = float(weight)
        ours = weight >= N.OURS
        # Patterns were made to be right; the sources often aren't.
        trust = 0.85 if ours else 0.6 if weight == 0.5 else 0.3
        found.add(text, [t for t in traits if t[0] != "?"], [t[1:] for t in traits if t[0] == "?"], weight, trust)
        seen.add(text)
    agreed = 0
    for line in generated.read_text(encoding="utf-8").splitlines() if generated else ():
        name, asked, read = line.split("\t")
        text = _unit.sub("", " ".join(N.fold(name).split()))
        if text in seen or text in held_out or not 2 <= len(text) <= 60:
            continue
        seen.add(text)
        asked = {a for a in asked.split(",") if a != "-"}
        maybe = {a[1:] for a in asked if a[0] == "?"}
        asked = N.implied(a for a in asked if a[0] != "?")
        read = N.implied(r for r in read.split(",") if r != "-")
        both = asked & read
        if both or not (asked or read):
            agreed += 1
            found.add(text, both, (asked | read | maybe) - both, 2.0, 0.6)
        else:
            unsure.append(text)
    say(f"{len(found.texts)} names, {agreed} of them written by the language model; {len(unsure)} more it wasn't sure of")
    return found.close(), unsure


def evaluation(files):
    rows = []
    for file in files:
        for name, traits in N.lines(file):
            traits = traits.split(",")
            rows.append((" ".join(N.fold(name).split()), N.implied(t for t in traits if t[0] not in "-?"), N.implied(t[1:] for t in traits if t[0] == "?")))
    return rows


def report(title, rows, scores):
    """Prints how a threshold for all traits does, for a few of them."""
    for threshold in (0.3, 0.4, 0.5, 0.6, 0.7):
        found = [N.implied(TRAITS[i] for i in np.flatnonzero(row >= threshold)) for row in scores]
        right = sum(len(f & r) for (_, r, _), f in zip(rows, found))
        wanted = sum(len(r) for _, r, _ in rows)
        wrong = sum(len(f - r - fine) for (_, r, fine), f in zip(rows, found))
        plain = [f - fine for (_, r, fine), f in zip(rows, found) if not r]
        noticed = [bool(f & r) for (_, r, _), f in zip(rows, found) if r]
        say(
            f"{title} at {threshold}: noticed {np.mean(noticed):.1%}  recall {right / wanted:.1%}  precision {right / max(1, right + wrong):.1%}"
            f"  false alarms {np.mean([bool(f) for f in plain]):.1%}"
        )


_letters = "abcdefghijklmnoprstuvyz"


def mistyped(text, pick):
    words = text.split(" ")
    long = [i for i, word in enumerate(words) if len(word) >= 5 and word.isalpha() and ord(word[0]) < 0x590]
    if not long:
        return text
    i = pick.choice(long)
    word, at = words[i], pick.randrange(1, len(words[i]) - 1)
    way = pick.random()
    if way < 0.35:
        word = word[:at] + word[at + 1 :]
    elif way < 0.6:
        word = word[:at] + word[at + 1] + word[at] + word[at + 2 :]
    elif way < 0.8:
        word = word[:at] + word[at] + word[at:]
    elif ord(word[at]) < 0x250:
        word = word[:at] + pick.choice(_letters) + word[at + 1 :]
    words[i] = word
    return " ".join(words)


_kept_frames = {kind: [N.fold(frame) for frame in frames] for kind, frames in N.FRAMES.items()}


def written(text, kind, pick):
    """text in one of the ways people write it down."""
    way = pick.random()
    if way < 0.35:
        text = pick.choice(_kept_frames[kind]).format(text)
    elif way < 0.42:
        text = pick.choice(_kept_frames["other"][:8]).format(text)
    return mistyped(text, pick) if pick.random() < 0.12 else text


AND = (" and ", " & ", ", ", " + ", " et ", " und ", " y ", " e ", " en ", " i ", " ve ", " و", " и ", "和", "と", " με ")


def mixtures(names, unsure, count, pick):
    """Names put together from pieces of others, for the teachers to score."""
    ground = [i for i, weight in enumerate(names.weight) if weight >= 0.5 and len(names.texts[i]) < 40]
    groups = collections.defaultdict(list)
    for i in ground:
        text = names.texts[i]
        groups["a" if ord(text[0]) < 0x250 else chr(ord(text[0]) >> 7)].append(text)
    keys = list(groups)
    sizes = [len(groups[key]) ** 0.8 for key in keys]
    found = set(unsure)
    while len(found) < count + len(unsure):
        group = groups[pick.choices(keys, sizes)[0]]
        one, two = pick.choice(group).split(" "), pick.choice(group).split(" ")
        way = pick.random()
        if way < 0.45 and len(one) > 1:  # A word of it changed for another's.
            one[pick.randrange(len(one))] = pick.choice(two)
            text = " ".join(one)
        elif way < 0.75:
            text = " ".join([pick.choice(one), pick.choice(two)])
        elif way < 0.9:
            text = " ".join(one + two)
        else:
            text = " ".join(one) + pick.choice(AND) + " ".join(two)
        if len(text) <= 60:
            found.add(text)
    return sorted(found - set(names.texts))


# ---------------------------------------------------------------------------
# The teachers
# ---------------------------------------------------------------------------


class Teacher(nn.Module):
    def __init__(self, name):
        super().__init__()
        from transformers import AutoModel, AutoTokenizer

        self.tokenizer = AutoTokenizer.from_pretrained(name)
        self.body = AutoModel.from_pretrained(name, dtype=torch.float32, add_pooling_layer=False)
        self.head = nn.Linear(self.body.config.hidden_size, len(TRAITS))
        nn.init.constant_(self.head.bias, -4)

    def forward(self, texts):
        batch = self.tokenizer(texts, padding=True, truncation=True, max_length=40, return_tensors="pt").to(GPU)
        hidden = self.body(**batch).last_hidden_state
        mask = batch["attention_mask"][..., None]
        return self.head((hidden * mask).sum(1) / mask.sum(1)).float()


def teach(name, names, among, minutes, seed):
    torch.manual_seed(seed)
    pick, rng = random.Random(seed), np.random.default_rng(seed)
    model = Teacher(name).to(GPU).train()
    # The word vectors are most of its numbers, and good as they are.
    model.body.get_input_embeddings().requires_grad_(False)
    groups = [
        {"params": [p for p in model.body.parameters() if p.requires_grad], "lr": 2e-5, "top": 2e-5},
        {"params": model.head.parameters(), "lr": 1e-3, "top": 1e-3},
    ]
    optimizer = torch.optim.AdamW(groups, weight_decay=0.01, fused=True)
    scaler = torch.amp.GradScaler()
    chance = names.chance(among)
    batch, start, step, total = 96, time.time(), 0, 0.0
    draws = iter(())
    while (done := (time.time() - start) / (minutes * 60)) < 1:
        rate = min(1, step / 400) * (0.02 + 0.98 * 0.5 * (1 + math.cos(math.pi * done)))
        for group in groups:
            group["lr"] = group["top"] * rate
        for ours, theirs in zip(optimizer.param_groups, groups):
            ours["lr"] = theirs["lr"]
        chosen = next(draws, None)
        if chosen is None:
            draws = iter(rng.choice(len(chance), (400, batch), p=chance / chance.sum()))
            chosen = next(draws)
        texts = [written(names.texts[i], names.kind[i], pick) for i in chosen]
        target = torch.from_numpy(names.target[chosen]).to(GPU)
        care = torch.from_numpy(names.care[chosen]).to(GPU)
        with torch.autocast(GPU, dtype=torch.float16):
            logits = model(texts)
        # A little doubt about every label keeps one wrong name from shouting.
        loss = loss_of(logits, target * 0.98 + 0.002, care)
        optimizer.zero_grad(set_to_none=True)
        scaler.scale(loss).backward()
        scaler.unscale_(optimizer)
        nn.utils.clip_grad_norm_(model.parameters(), 1.0)
        scaler.step(optimizer)
        scaler.update()
        total += loss.item()
        step += 1
        if step % 1000 == 0:
            say(f"  {name}: step {step}, {done:.0%}, loss {total / 1000:.3f}")
            total = 0.0
    return model.eval()


@torch.inference_mode()
def scored(model, texts, batch=768):
    """The model's logits for each text."""
    order = np.argsort([len(text) for text in texts])
    out = np.zeros((len(texts), len(TRAITS)), np.float16)
    for at in range(0, len(texts), batch):
        some = order[at : at + batch]
        with torch.autocast(GPU, dtype=torch.float16):
            out[some] = model([texts[i] for i in some]).clamp(-30, 30).half().cpu().numpy()
    return out


# ---------------------------------------------------------------------------
# The small model: reader.py's network, in PyTorch
# ---------------------------------------------------------------------------


class Layer(nn.Module):
    def __init__(self):
        super().__init__()
        self.norm1, self.norm2 = nn.LayerNorm(R.WIDTH, eps=1e-5), nn.LayerNorm(R.WIDTH, eps=1e-5)
        self.query, self.key, self.value, self.join = (nn.Linear(R.WIDTH, R.WIDTH) for _ in range(4))
        self.up, self.down = nn.Linear(R.WIDTH, R.INNER), nn.Linear(R.INNER, R.WIDTH)

    def forward(self, x, mask, drop):
        batch, length, _ = x.shape
        y = self.norm1(x)
        q, k, v = (part(y).view(batch, length, R.HEADS, -1).transpose(1, 2) for part in (self.query, self.key, self.value))
        y = F.scaled_dot_product_attention(q, k, v, attn_mask=mask[:, None, None, :])
        x = x + F.dropout(self.join(y.transpose(1, 2).reshape(batch, length, -1)), drop, self.training)
        return x + F.dropout(self.down(F.relu(self.up(self.norm2(x)))), drop, self.training)


class Student(nn.Module):
    def __init__(self):
        super().__init__()
        self.table = nn.Parameter(torch.randn(R.ROWS, R.EMBED) * 0.05)
        self.project = nn.Linear(R.EMBED, R.WIDTH)
        self.place = nn.Parameter(torch.randn(R.MOST + 1, R.WIDTH) * 0.02)
        self.layers = nn.ModuleList(Layer() for _ in range(R.LAYERS))
        self.norm = nn.LayerNorm(R.WIDTH, eps=1e-5)
        self.out = nn.Linear(R.WIDTH, len(TRAITS))
        nn.init.constant_(self.out.bias, -4)

    def forward(self, words, vocabulary, drop=0.0):
        """words: BATCH x MOST numbers of words, 0 for none."""
        length = int((words > 0).sum(1).max().clamp(min=1))
        words = words[:, :length]
        there = words > 0
        x = self.project(vocabulary.vectors(self.table, words[there], self.training))
        full = torch.zeros(*words.shape, R.WIDTH, device=x.device, dtype=x.dtype)
        full[there] = x
        x = torch.cat([full.new_zeros(len(words), 1, R.WIDTH), full], 1) + self.place[: length + 1]
        mask = torch.cat([there.new_ones(len(words), 1), there], 1)
        x = F.dropout(x, drop, self.training)
        for layer in self.layers:
            x = layer(x, mask, drop)
        return self.out(self.norm(x[:, 0]))

    def numbers(self):
        """Its arrays by reader.py's names; a matrix there is from x to."""
        state = {name: value.detach().float().cpu().numpy() for name, value in self.state_dict().items()}
        return {name: value.T if name.endswith(".weight") and value.ndim == 2 else value for name, value in state.items()}


class Vocabulary:
    """The words met, each with its rows of the table."""

    def __init__(self):
        self.known = {}

    def read(self, text):
        out = np.zeros(R.MOST, np.int32)
        for i, word in enumerate(R.words(text)):
            out[i] = self.known.setdefault(word, len(self.known) + 1)
        return out

    def close(self):
        lists = [[], *(R.pieces(word) for word in self.known)]
        self.count = torch.tensor([len(rows) for rows in lists], device=GPU)
        self.start = torch.cumsum(self.count, 0) - self.count
        self.rows = torch.tensor([row for rows in lists for row in rows], device=GPU)
        self.first = torch.zeros(len(self.rows), dtype=torch.bool, device=GPU)
        self.first[self.start[1:]] = True
        say(f"{len(self.known)} words, {len(self.rows)} pieces")
        return self

    def vectors(self, table, words, training):
        count = self.count[words]
        ends = torch.cumsum(count, 0)
        which = torch.repeat_interleave(torch.arange(len(words), device=GPU), count)
        at = torch.arange(int(ends[-1]), device=GPU) - (ends - count)[which] + self.start[words][which]
        rows = self.rows[at]
        kept = torch.ones(len(rows), device=GPU)
        if training:
            # Without the whole word now and then, it learns from the pieces,
            # which is all it has for a word it never saw.
            chance = torch.where(self.first[at] & (count[which] > 1), 0.35, 0.08)
            kept = (torch.rand_like(kept) >= chance).float()
        total = table.new_zeros(len(words), R.EMBED).index_add_(0, which, F.embedding(rows, table) * kept[:, None])
        return total / table.new_zeros(len(words)).index_add_(0, which, kept).clamp(min=1)[:, None]


def distil(names, target, care, chance, extra, extra_target, dev, minutes, seed, out, batch):
    pick, rng = random.Random(seed), np.random.default_rng(seed)
    torch.manual_seed(seed)
    vocabulary = Vocabulary()
    # Each name as it is and in ways people write it, more for those seen often.
    texts, source = [], []
    copies = np.clip(np.round(2 + 6 * chance / np.quantile(chance[chance > 0], 0.97)), 2, 10).astype(int)
    for i, text in enumerate(names.texts):
        for turn in range(copies[i]):
            texts.append(vocabulary.read(text if turn == 0 else written(text, names.kind[i], pick)))
            source.append(i)
    # Two things in one name are both.
    pairs = []
    some = rng.choice(len(chance), (250_000, 2), p=chance / chance.sum())
    for one, two in some:
        texts.append(vocabulary.read(names.texts[one] + pick.choice(AND) + names.texts[two]))
        pairs.append((one, two))
    for text in extra:
        texts.append(vocabulary.read(text))
    say("read the names")
    dev_words = np.stack([vocabulary.read(text) for text, _, _ in dev])
    vocabulary.close()

    texts = torch.from_numpy(np.stack(texts)).to(GPU)
    source, pairs = np.array(source), np.array(pairs)
    target, care = torch.from_numpy(target).half().to(GPU), torch.from_numpy(care).bool().to(GPU)
    extra_target = torch.from_numpy(extra_target).half().to(GPU)
    draw = np.concatenate([
        0.62 * (chance / copies)[source] / (chance / copies)[source].sum(),
        np.full(len(pairs), 0.08 / len(pairs)),
        np.full(len(extra), 0.30 / max(1, len(extra))),
    ])  # fmt: skip
    # Sampling by a running sum, on the GPU.
    summed = torch.from_numpy(np.cumsum(draw / draw.sum())).to(GPU)
    source, pairs = torch.from_numpy(source).to(GPU), torch.from_numpy(pairs).to(GPU)
    say(f"{len(texts)} texts to learn from")

    top = 3e-3 if batch >= 2048 else 2e-3
    model = Student().to(GPU).train()
    mean = Student().to(GPU).eval()
    mean.load_state_dict(model.state_dict())
    optimizer = torch.optim.AdamW(model.parameters(), lr=top, weight_decay=0.03, betas=(0.9, 0.99), fused=True)
    start, step, total = time.time(), 0, 0.0
    dev_words = torch.from_numpy(dev_words).to(GPU)
    told = 0.0
    while (done := (time.time() - start) / (minutes * 60)) < 1:
        for group in optimizer.param_groups:
            group["lr"] = top * min(1, step / 500) * (0.01 + 0.99 * 0.5 * (1 + math.cos(math.pi * done)))
        chosen = torch.searchsorted(summed, torch.rand(batch, device=GPU, dtype=torch.float64)).clamp(max=len(texts) - 1)
        goal, cared = torch.zeros(batch, len(TRAITS), device=GPU), torch.ones(batch, len(TRAITS), device=GPU)
        one = chosen < len(source)
        goal[one], cared[one] = target[source[chosen[one]]].float(), care[source[chosen[one]]].float()
        two = ~one & (chosen < len(source) + len(pairs))
        both = pairs[chosen[two] - len(source)]
        goal[two] = torch.maximum(target[both[:, 0]], target[both[:, 1]]).float()
        cared[two] = (care[both[:, 0]] & care[both[:, 1]]).float()
        rest = chosen >= len(source) + len(pairs)
        goal[rest] = extra_target[chosen[rest] - len(source) - len(pairs)].float()
        logits = model(texts[chosen].long(), vocabulary, 0.1)
        loss = loss_of(logits, goal, cared)
        optimizer.zero_grad(set_to_none=True)
        loss.backward()
        nn.utils.clip_grad_norm_(model.parameters(), 1.0)
        optimizer.step()
        with torch.no_grad():
            weight = min(0.9995, (step + 1) / (step + 50))
            torch._foreach_lerp_(list(mean.parameters()), list(model.parameters()), 1 - weight)
        total += loss.item()
        step += 1
        if done > told + 0.2:
            told = done
            say(f"  student: step {step}, {done:.0%}, loss {total / step:.3f}")
            with torch.inference_mode():
                report("  dev", dev, mean(dev_words.long(), vocabulary).sigmoid().cpu().numpy())
    with torch.inference_mode():
        scores = mean(dev_words.long(), vocabulary).sigmoid().cpu().numpy()
    say(f"student after {step} steps")
    report("student", dev, scores)
    part = out.with_name("part.npz")
    np.savez(part, names=np.array(TRAITS), **mean.numbers())
    part.replace(out)
    return mean


def main():
    options = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    options.add_argument("--names", type=pathlib.Path, default=N.BUILD / "names.tsv")
    options.add_argument("--generated", type=pathlib.Path)
    options.add_argument("--dev", type=pathlib.Path, nargs="*", default=[N.HERE / "eval/dev.tsv", N.HERE / "eval.tsv"])
    options.add_argument("--teacher-minutes", type=float, default=25, help="for each of the two")
    options.add_argument("--student-minutes", type=float, default=30)
    options.add_argument("--labels-only", action="store_true", help="no teachers")
    options.add_argument("--batch", type=int, default=4096, help="for the small model")
    options.add_argument("--mixtures", type=int, default=900_000)
    options.add_argument("--out", type=pathlib.Path, default=pathlib.Path("student.npz"))
    args = options.parse_args()

    dev = evaluation(args.dev)
    names, unsure = read_names(args.names, args.generated, {text for text, _, _ in dev})
    everything = names.chance(np.ones(len(names.texts), bool))
    if args.labels_only:
        nothing = np.zeros((0, len(TRAITS)), np.float32)
        distil(names, names.target * 0.98 + 0.002, names.care, everything, [], nothing, dev, args.student_minutes, SEED, args.out, args.batch)
        return
    fold = np.array([zlib.crc32(text.encode()) % 2 for text in names.texts])
    ours = names.weight >= N.OURS

    # What each teacher said is kept, for a run that is cut short.
    logits, extra_logits, dev_logits, extra = [], [], [], None
    for turn, name in enumerate(TEACHERS):
        kept = args.out.with_name(f"teacher_{turn}.npz")
        if not kept.exists():
            extra = extra or mixtures(names, unsure, args.mixtures, random.Random(SEED))
            model = teach(name, names, ours | (fold != turn), args.teacher_minutes, SEED + turn)
            said = {"names": scored(model, names.texts), "extra": scored(model, extra), "dev": scored(model, [text for text, _, _ in dev])}
            del model
            if GPU == "cuda":
                torch.cuda.empty_cache()
            part = args.out.with_name("part.npz")
            np.savez(part, texts=np.array(extra), **said)
            part.replace(kept)
        with np.load(kept) as saved:
            assert len(saved["names"]) == len(names.texts), f"{kept} is of other names"
            extra = [str(text) for text in saved["texts"]]
            logits.append(saved["names"])
            extra_logits.append(saved["extra"])
            dev_logits.append(saved["dev"])
        report(name, dev, torch.from_numpy(dev_logits[-1]).float().sigmoid().numpy())
        say(f"{name} scored {len(names.texts) + len(extra)} names")

    def chance_of(array):
        return torch.from_numpy(array.astype(np.float32)).sigmoid().numpy()

    # A source's name by the teacher that never saw it; the others by both.
    mean = (logits[0].astype(np.float32) + logits[1]) / 2
    unseen = np.where((fold == 0)[:, None], logits[0], logits[1])
    theirs = chance_of(np.where(ours[:, None], mean, unseen))
    extra_target = chance_of((extra_logits[0].astype(np.float32) + extra_logits[1]) / 2)
    dev_scores = chance_of((dev_logits[0].astype(np.float32) + dev_logits[1]) / 2)
    report("both teachers", dev, dev_scores)

    # Where a label is only a maybe, the teachers' word is all there is.
    trust = names.trust[:, None] * names.care
    target = trust * names.target + (1 - trust) * theirs.astype(np.float32)
    target = np.where(names.care > 0, target, np.maximum(target, MAYBE))
    distil(names, target, np.ones_like(names.care), everything, extra, extra_target, dev, args.student_minutes, SEED, args.out, args.batch)


if __name__ == "__main__":
    main()
