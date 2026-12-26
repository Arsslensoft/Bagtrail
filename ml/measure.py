#!/usr/bin/env python3
"""Measures the item model, and puts it in the app.

    python3 ml/measure.py student.npz   # writes ml/build/items.bin, on dev
    python3 ml/measure.py --final       # that model on the test names, once
    python3 ml/measure.py --ship        # puts it in the app

train.py makes student.npz. Here its numbers are rounded to int8, and its
thresholds chosen: how sure it must be to say a thing is something, and how
sure it must be that a thing isn't to overrule the keyword rules.

The names measured with were written by someone who never saw the lists it
learns from. Tune on dev only: each look at the test names makes them worth
less, so --final prints totals and no name.
"""

import argparse
import collections
import json
import pathlib
import subprocess

import numpy as np

import names as N
import reader as R

GOLDEN = "items_golden.json"
EXTRA = [
    "", "x", "élan 12 vital", "a" * 70, "one two three four five six seven eight nine ten eleven twelve thirteen fourteen fifteen sixteen seventeen eighteen nineteen twenty twenty-one",
    "寿司", "ワインオープナー", "日本酒四合瓶お土産用大吟醸精米歩合五十パーセント限定品", "김치", "चप्पल दो जोड़ी", "ملابس داخلية ٣", "👜",
]  # fmt: skip


def rows_of(*files):
    return read_by_keywords([line for file in files for line in N.lines(N.HERE / file)])


def read_by_keywords(names):
    """(folded name, what it is, what it may be, what the keyword rules say)."""
    keywords = subprocess.run(
        ["dart", "run", "tool/keyword_traits.dart"], cwd=N.APP, input="\n".join(name for name, _ in names), capture_output=True, text=True, check=True
    ).stdout.splitlines()
    out = []
    for (name, traits), line in zip(names, keywords, strict=True):
        text, words = line.split("\t")
        assert text == R.fold(name), (text, R.fold(name))
        traits = traits.split(",")
        out.append((text, N.implied(t for t in traits if t[0] not in "-?"), N.implied(t[1:] for t in traits if t[0] == "?"), set(filter(None, words.split(",")))))
    return out


def figures(rows, found):
    right = sum(len(f & r) for (_, r, _, _), f in zip(rows, found, strict=True))
    wanted = sum(len(r) for _, r, _, _ in rows)
    wrong = sum(len(f - r - fine) for (_, r, fine, _), f in zip(rows, found, strict=True))
    plain = [f - fine for (_, r, fine, _), f in zip(rows, found, strict=True) if not r]
    noticed = [bool(f & r) for (_, r, _, _), f in zip(rows, found, strict=True) if r]
    return {
        "noticed": np.mean(noticed),
        "recall": right / wanted,
        "precision": right / max(1, right + wrong),
        "false alarms": np.mean([bool(f) for f in plain]),
    }


def told(scores, least):
    return [N.implied(N.TRAITS[i] for i in np.flatnonzero(row >= least)) for row in scores]


def together(rows, scores, least, doubt):
    """What the app says: the model's traits, and the keywords' unless the
    model is sure they are wrong. As ItemReader does (item_reader.dart)."""
    out = []
    for (*_, words), row, found in zip(rows, scores, told(scores, least), strict=True):
        out.append(N.implied(found | {w for w in words if w in KEPT or row[N.INDEX[w]] >= doubt}))
    return out


# What the keywords find of these stays, whatever the model thinks: missing one
# costs a traveller the most. item_reader.dart has the same list.
KEPT = {t for t in N.TRAITS if t.startswith("med_") and t != "med_herbal"} | {"cannabis", "weapon", "blade", "self_defence", "radar_laser"}


def show(title, values):
    print(f"  {title:28}" + "  ".join(f"{name} {value:6.1%}" for name, value in values.items()), flush=True)


def new_to_it(rows):
    """Which rows the model was never trained on. The public lists have some of
    the evaluation names, and names.py leaves those in: the app should know
    them. So only the others show how it does on a name it hasn't seen."""
    with (N.BUILD / "names.tsv").open(encoding="utf-8") as file:
        next(file)
        trained = {line.split("\t", 1)[0] for line in file}
    # The language model wrote some of them too, by chance. train.py leaves out
    # the dev names, but can't know the test names.
    written = N.BUILD / "run/generated.tsv"
    if written.exists():
        dev = {" ".join(N.fold(name).split()) for file in ("eval/dev.tsv", "eval.tsv") for name, _ in N.lines(N.HERE / file)}
        trained |= {" ".join(N.fold(line.split("\t", 1)[0]).split()) for line in written.read_text(encoding="utf-8").splitlines()} - dev
    return np.array([" ".join(text.split()) not in trained for text, *_ in rows])


def report(title, rows, scores, least, doubt):
    new = new_to_it(rows)
    both = told_of(f"{title}, all", rows, scores, least, doubt)
    told_of(f"{title}, never trained on", [row for row, n in zip(rows, new, strict=True) if n], scores[new], least, doubt)
    return both


def told_of(title, rows, scores, least, doubt):
    print(f"{title} ({len(rows)} names, {sum(bool(r) for _, r, _, _ in rows)} with a trait)")
    both = together(rows, scores, least, doubt)
    show("keyword rules alone", figures(rows, [words for *_, words in rows]))
    show("model alone", figures(rows, told(scores, least)))
    show("both, no keyword overruled", figures(rows, together(rows, scores, least, 0)))
    show("rules and model", figures(rows, both))
    cleared, kept = cleared_wrongly(rows, scores, doubt)
    print(f"  keywords that were right, or may be: {len(cleared)} of {len(cleared) + kept} overruled")
    return both


def cleared_wrongly(rows, scores, doubt):
    """What the keywords found, rightly or perhaps, and the model clears; and
    how much of it stays. The figures above don't count a perhaps."""
    cleared, kept = [], 0
    for (text, right, fine, words), row in zip(rows, scores, strict=True):
        for trait in words & (right | fine):
            if trait in KEPT or row[N.INDEX[trait]] >= doubt:
                kept += 1
            else:
                cleared.append((text, trait))
    return cleared, kept


def main():
    options = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    options.add_argument("student", type=pathlib.Path, nargs="?")
    options.add_argument("--least", type=float, help="the score that counts, instead of the one dev picks")
    options.add_argument("--doubt", type=float, default=0.02, help="below it, the model overrules a keyword")
    options.add_argument("--final", action="store_true")
    options.add_argument("--ship", action="store_true")
    args = options.parse_args()
    N.BUILD.mkdir(exist_ok=True)
    path, golden = N.BUILD / "items.bin", N.BUILD / GOLDEN

    if args.ship:
        (N.APP / "assets/models/items.bin").write_bytes(path.read_bytes())
        (N.APP / "test/fixtures/customs" / GOLDEN).write_bytes(golden.read_bytes())
        print("Shipped to the app.")
        return
    if args.final:
        model, test = R.load(path), rows_of("eval/test.tsv")
        report("test", test, model.scores([text for text, *_ in test]), model.thresholds, args.doubt)
        return

    saved = np.load(args.student)
    assert list(saved["names"]) == N.TRAITS
    numbers = {name: saved[name] for name, _ in R.shapes(len(N.TRAITS))}
    whole = R.Reader(N.TRAITS, np.full(len(N.TRAITS), 0.5), saved["table"], numbers)
    model = R.save(path, whole)
    dev = rows_of("eval/dev.tsv", "eval.tsv")
    scores = model.scores([text for text, *_ in dev])
    print(f"{path.stat().st_size / 1e6:.1f} MB; rounding moves a score by {np.abs(scores - whole.scores([text for text, *_ in dev])).max():.3f} at most")
    if args.least is None:

        def worth(least):
            # A tag on a T-shirt costs trust: worth three things missed.
            f = figures(dev, together(dev, scores, least, args.doubt))
            return f["recall"] + f["noticed"] - 3 * f["false alarms"] - 0.5 * (1 - f["precision"])

        args.least = max((round(t, 2) for t in np.arange(0.2, 0.96, 0.05)), key=worth)
    print(f"A score counts from {args.least}")
    model.thresholds = np.full(len(N.TRAITS), args.least, np.float32)
    model = R.save(path, model)
    both = report("dev", dev, scores, model.thresholds, args.doubt)
    for doubt in (0.01, 0.02, 0.05, 0.1, 0.2):
        show(f"  overruling below {doubt}", figures(dev, together(dev, scores, args.least, doubt)))
    held_out = N.held_out()
    ours = read_by_keywords([(name, traits) for source in (N.own_words(), N.keyword_lists()) for name, traits in source if N.fold(name).strip() not in held_out])
    cleared, kept = cleared_wrongly(ours, model.scores([text for text, *_ in ours]), args.doubt)
    print(f"Our own names: {len(cleared)} of {len(cleared) + kept} right keywords overruled:", ", ".join(f"{text} ({trait})" for text, trait in cleared[:40]))
    missed, extra = collections.Counter(), collections.Counter()
    for (text, right, fine, _), found in zip(dev, both, strict=True):
        if right - found or found - right - fine:
            print(f"    {text}: missed {sorted(right - found)} extra {sorted(found - right - fine)}")
            missed.update(right - found)
            extra.update(found - right - fine)
    print("missed", missed.most_common(20), "\nextra", extra.most_common(20))

    texts = [R.fold(text) for text in [text for text, *_ in dev[::12]] + EXTRA]
    values = [
        {"text": text, "words": [R.pieces(word) for word in R.words(text)], "scores": [round(float(s), 5) for s in row]}
        for text, row in zip(texts, model.scores(texts), strict=True)
    ]
    golden.write_text(json.dumps(values, ensure_ascii=False, indent=0) + "\n", encoding="utf-8")


if __name__ == "__main__":
    main()
