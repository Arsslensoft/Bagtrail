#!/usr/bin/env python3
"""Has a language model write names for things, as people put them on a
packing list, and say what each is. Runs on a T4 with vLLM; see colab.sh.

    python3 generate.py --minutes 60 --out generated.tsv

The public lists have brands and species, and few of the words people use:
"nan's arthritis meds", "2 packs of fags", "bouteille de rouge". Qwen3-8B
(Apache 2.0) writes those, in the app's languages, for each kind of thing and
for ordinary things that only sound like one. It then reads every name again,
without knowing what it was written as. train.py trusts the names on which
the two agree.

Only our own descriptions of the kinds go in. Nothing of a traveller's does.
"""

import argparse
import collections
import json
import pathlib
import random
import re
import time

import names as N

MODEL = "Qwen/Qwen3-8B-AWQ"

LANGUAGES = [
    "English", "French", "German", "Spanish", "Italian", "Portuguese", "Dutch", "Polish", "Turkish", "Arabic", "Russian", "Chinese",
    "Japanese", "Greek", "Hindi", "Swedish",
]  # fmt: skip

# What each trait of the app means, for the model.
KINDS = {
    "medicine": "medicines: prescription drugs, painkillers, antibiotics, vitamins, food supplements, creams and drops from a pharmacy",
    "med_amphetamine": "amphetamine medicines, such as Adderall, Dexedrine or Vyvanse",
    "med_narcotic": "opioid or narcotic medicines, such as codeine, morphine, tramadol, oxycodone or fentanyl patches",
    "med_pseudoephedrine": "cold and sinus medicines with pseudoephedrine or ephedrine, such as Sudafed or Actifed",
    "med_psychotropic": "controlled sleeping pills, tranquillisers and ADHD medicines, such as Xanax, Valium, zolpidem or Ritalin",
    "med_herbal": "herbal, homeopathic or traditional remedies, such as echinacea, arnica pills, ginseng or Chinese medicine",
    "cannabis": "cannabis: weed, hashish, joints, edibles, and CBD or THC oil or sweets",
    "food": "food that is not meat, dairy, fish, egg, honey, fruit or vegetables: biscuits, chocolate, bread, pasta, rice, sauces, spices, snacks, coffee, tea",
    "meat": "meat and things made of it: sausages, ham, jerky, pâté, meat pies, broth",
    "dairy": "milk products: cheese, butter, yoghurt, milk, cream, milk powder",
    "fish": "fish and seafood to eat, fresh, dried, smoked or tinned",
    "caviar": "caviar and fish roe",
    "egg": "eggs to eat, and things made mostly of egg",
    "honey": "honey and things from the beehive to eat, such as honeycomb or royal jelly",
    "fruit_veg": "fruit, vegetables, mushrooms and pulses, fresh, dried or pickled",
    "plant": "living plants, seeds, bulbs, cuttings, cut or dried flowers, herbs, leaves and straw",
    "wood": "things made of wood, bamboo or bark",
    "palm": "parts of palms, such as date palms, coconuts to plant, palm leaf baskets or hats",
    "henna": "henna, for hair or skin",
    "betel": "betel nut, betel leaf, paan and gutka",
    "chewing_gum": "chewing gum",
    "outdoor_gear": "gear that has touched soil or water outdoors: hiking boots, tents, golf clubs, fishing rods, wellies, bicycles, riding gear",
    "beer": "beer",
    "cider": "cider and perry with alcohol",
    "wine": "still wine",
    "sparkling_wine": "champagne and other sparkling wine",
    "fortified_wine": "fortified wine, such as port, sherry, vermouth or madeira",
    "spirits": "spirits and liqueurs: whisky, gin, rum, vodka, brandy, tequila, arak and the like",
    "other_alcohol": "other alcoholic drinks: sake, mead, hard seltzer, tinned cocktails, rice wine",
    "cigarettes": "cigarettes",
    "cigarillos": "cigarillos and little cigars",
    "cigars": "cigars",
    "smoking_tobacco": "rolling tobacco and pipe tobacco",
    "heated_tobacco": "heated tobacco: IQOS, HEETS, Terea sticks, glo, Ploom",
    "vape": "vapes, e-cigarettes, pods and e-liquid",
    "shisha": "shisha or hookah tobacco and water pipes for it",
    "smokeless_tobacco": "snus, chewing tobacco, snuff and nass",
    "nicotine_pouch": "nicotine pouches without tobacco, such as Zyn or Velo",
    "cuban": "Cuban cigars and Cuban rum",
    "battery": "loose or spare batteries, power banks, e-scooters and other things that are mostly a big battery",
    "phone": "mobile phones",
    "drone": "drones and quadcopters with cameras",
    "radio": "radios that send: walkie-talkies, satellite phones, ham radios",
    "optics_gps": "binoculars, night vision, telescopes, rifle scopes and GPS receivers",
    "radar_laser": "radar detectors, radar jammers and laser pointers",
    "jewellery": "jewellery of value: gold rings, necklaces, diamonds, pearls, and luxury watches",
    "precious_metal": "gold bars, silver coins, bullion and loose gems",
    "cash": "cash, banknotes, foreign money and traveller's cheques",
    "antique": "antiques, old coins, fossils, old manuscripts and finds from the ground",
    "weapon": "weapons: guns, ammunition, swords, bows, batons, brass knuckles, handcuffs",
    "blade": "knives to carry: pocket knives, hunting knives, daggers, machetes",
    "self_defence": "pepper spray, tear gas and stun guns",
    "fireworks": "fireworks, firecrackers, sparklers and flares",
    "toy_gun": "toy guns, water pistols, airsoft guns and replicas of guns",
    "drug_gear": "things for smoking drugs: bongs, grinders, glass pipes, rolling papers",
    "gambling": "gambling things: poker chips, roulette sets, slot machines, lottery tickets",
    "protected_species": "things made of protected animals or plants: ivory, coral, tortoiseshell, crocodile or snake leather, furs of wild cats, stuffed animals",
    "used_clothes": "used or second-hand clothes and shoes",
}

# Kinds with few names of their own: asked for thirty, the model makes them up.
FEW = {
    "med_amphetamine", "med_pseudoephedrine", "caviar", "egg", "honey", "palm", "henna", "betel", "chewing_gum", "cider", "cigarillos", "heated_tobacco",
    "smokeless_tobacco", "nicotine_pouch", "cuban", "radar_laser",
}  # fmt: skip

STYLES = [
    "the plain words people use for them every day, including less common ones",
    "real brands and product names, those known where {language} is spoken first",
    "short phrases of two to six words, the way a traveller would type them in a hurry: with an amount, a size, who it is for, a nickname, an abbreviation or slang",
]

# Things no customs rule is about, by theme.
ORDINARY = [
    "clothes for summer", "clothes for winter", "smart clothes and suits", "underwear, socks and nightwear", "shoes", "sportswear", "baby and children's clothes",
    "traditional dress of the region", "hats, scarves, belts and gloves", "washing and shower things", "make-up and nail things", "hair things", "perfume and skin care",
    "shaving and hygiene things", "baby care things without food", "documents and tickets", "books, magazines and stationery", "toys and games that are not guns",
    "kitchen tools and crockery, empty", "empty bottles, boxes, tins and jars", "tableware for wine, beer, coffee and tea", "home textiles", "home decoration and candles",
    "souvenirs such as magnets, mugs and T-shirts", "gifts for a wedding, a birth or a birthday that are not food or drink", "tools and hardware without batteries",
    "sports equipment that stays clean, for indoors or the beach", "swimming and beach things", "musical instruments and their parts", "bags, suitcases and wallets", "travel accessories",
    "chargers, cables, adapters and phone cases", "craft and sewing things", "things for pets that are not food", "office and school things", "medical aids that are not medicines",
    "costumes and party things", "art and pictures made recently", "car and motorbike parts", "cleaning and laundry things", "electronic gadgets of everyday life", "religious things such as prayer mats",
]  # fmt: skip
GADGETS = "electronic gadgets of everyday life"  # These may have a battery in them.


def requests():
    """(what was asked for, or "-", and the question)."""
    form = "Write {count} different ones in {language}, one on each line. Only the names: no numbers, no explanations, no translations, no category words."
    for language in LANGUAGES:
        for kind, meaning in KINDS.items():
            for style in STYLES:
                yield kind, f"Things a traveller may pack that are {meaning}.\nGive {style.format(language=language)}.\n{form.format(count=12 if kind in FEW else 30, language=language)}"
            yield "-", (
                f"Ordinary things a traveller may pack that are NOT {meaning}, though a careless reader could think so from a word in their name: things named after one, "
                "printed with one, shaped, coloured or scented like one, made for storing or using one, or toys of one. For wine that would be a wine glass, a wine red dress and a "
                f"book about wine; for oranges an orange scarf, an orange juicer and an orange shampoo. None may contain the real thing.\n{form.format(count=30, language=language)}"
            )
        for theme in ORDINARY:
            for style in ("the plain words people use every day", STYLES[2]):
                yield "?battery" if theme == GADGETS else "-", f"Ordinary things a traveller may pack: {theme}.\nGive {style}.\n{form.format(count=30, language=language)}"


READING = (
    "You sort what travellers pack, for customs. You get the name of one thing, in any language. Answer with the codes of all the kinds it is, parted by commas, or with "
    '"none" when it is an ordinary thing such as clothing, toiletries, a toy, a tool, a book, crockery, a soft drink or a gadget. Judge what the thing is, not the words in its name: '
    "a wine glass, an orange scarf, a chocolate brown bag, honey shampoo and an empty beer bottle are all none.\n\nThe codes:\n"
    + "\n".join(f"{code}: {meaning}" for code, meaning in KINDS.items())
    + "\n\nExamples:\nParma ham 200g -> meat\n2 bouteilles de rouge -> wine\nwine glasses -> none\nCohiba Robusto -> cigars, cuban\nXanax -> med_psychotropic\nlemon shower gel -> none\nhomemade cheese pie -> dairy, food"
    "\nusb cable -> none\nصابون -> none"
)

# Many names at a time: a T4 reads some seven a second one by one.
READING_MANY = (
    READING.replace("You get the name of one thing, in any language. Answer with the codes", "You get a numbered list of names, each of one thing, in any language; they have nothing to do with each other. "
    "Answer with one line for each and nothing else: its number, a colon, and the codes")
    + "\n\nSo a list is answered like this:\n1: meat\n2: none\n3: dairy, food"
)  # fmt: skip


def codes_in(text):
    return list(dict.fromkeys(code for code in re.findall(r"[a-z_]+", text) if code in KINDS))


def read_names(llm, names, per):
    """What the model takes each name for, a list of codes, or None where it
    didn't say."""
    from vllm import SamplingParams

    quiet = {"chat_template_kwargs": {"enable_thinking": False}, "use_tqdm": False}
    if per == 1:
        sampling = SamplingParams(temperature=0, max_tokens=24, stop=["\n"])
        answers = llm.chat([[{"role": "system", "content": READING}, {"role": "user", "content": name}] for name in names], sampling, **quiet)
        return [codes_in(answer.outputs[0].text) for answer in answers]
    lists = [names[at : at + per] for at in range(0, len(names), per)]
    asked = ["\n".join(f"{n}: {name}" for n, name in enumerate(some, 1)) for some in lists]
    sampling = SamplingParams(temperature=0, max_tokens=24 * per)
    answers = llm.chat([[{"role": "system", "content": READING_MANY}, {"role": "user", "content": question}] for question in asked], sampling, **quiet)
    out = []
    for some, answer in zip(lists, answers, strict=True):
        said = {int(n): text for n, text in re.findall(r"^\s*(\d+)\s*[:.)]\s*(.*)$", answer.outputs[0].text, re.M)}
        for n in range(1, len(some) + 1):
            text = said.get(n, "").lower()
            out.append(codes_in(text) if codes_in(text) or "none" in text else None)
    return out


def how_many(llm):
    """How many names to read at a time: as many as it reads about as well as
    one, by the names whose answers we know."""
    known = [(name, traits.split(",")) for file in ("eval/dev.tsv", "eval.tsv") for name, traits in N.lines(N.HERE / file)]
    random.Random(7).shuffle(known)
    scores = {}
    for per in (20, 10, 1):
        start, right, wrong, missed = time.time(), 0, 0, 0
        for (_, traits), codes in zip(known, read_names(llm, [name for name, _ in known], per), strict=True):
            sure, maybe = N.implied(t for t in traits if t[0] not in "-?"), N.implied(t[1:] for t in traits if t[0] == "?")
            codes = N.implied(codes or [])
            right, wrong, missed = right + len(codes & sure), wrong + len(codes - sure - maybe), missed + len(sure - codes)
        scores[per] = 2 * right / max(1, 2 * right + wrong + missed)
        print(f"{per} at a time: {scores[per]:.1%} right, {len(known) / (time.time() - start):.0f} names a second", flush=True)
    return max(per for per in scores if scores[per] >= max(scores.values()) - 0.015)


# A list's own numbers and dashes, but not an amount: "50 ml nail polish".
_junk = re.compile(r"^\s*(?:\d{1,3}[.)、]\s+|[-*•–—]+\s*)?[\s\"'«»“”]*|[\s\"'«»“”.,;:]+$")


def names_in(answer):
    for line in answer.split("\n"):
        if line.rstrip(" *").endswith((":", "：")):
            continue  # "Here are 30 names:"
        name = _junk.sub("", re.sub(r"\s*[(（][^)）]*[)）]\s*$", "", line.strip()))
        if 2 <= len(name) <= 60 and ":" not in name and "**" not in name:
            yield " ".join(name.split())


def main():
    options = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    options.add_argument("--minutes", type=float, default=60, help="for writing; reading takes somewhat longer")
    options.add_argument("--out", type=pathlib.Path, default=pathlib.Path("generated.tsv"))
    options.add_argument("--batch", type=int, default=256)
    args = options.parse_args()

    from vllm import LLM, SamplingParams

    # A T4 has no bfloat16.
    llm = LLM(MODEL, dtype="half", max_model_len=4096, gpu_memory_utilization=0.92, max_num_seqs=128, seed=7)
    quiet = {"chat_template_kwargs": {"enable_thinking": False}, "use_tqdm": False}

    raw = args.out.with_suffix(".jsonl")
    written = collections.defaultdict(collections.Counter)
    done = 0
    if raw.exists():  # Goes on where a stopped run was.
        for line in raw.read_text(encoding="utf-8").splitlines():
            kind, names = json.loads(line)
            done += 1
            for name in names:
                written[name][kind] += 1
    jobs = list(requests())
    random.Random(7).shuffle(jobs)
    print(f"{len(jobs)} questions, {done} answered before", flush=True)
    start = time.time()
    sampling = SamplingParams(temperature=0.9, top_p=0.95, max_tokens=420, presence_penalty=0.4)
    for at in range(done, len(jobs), args.batch):
        if time.time() - start > args.minutes * 60:
            break
        some = jobs[at : at + args.batch]
        answers = llm.chat([[{"role": "user", "content": question}] for _, question in some], sampling, **quiet)
        with raw.open("a", encoding="utf-8") as file:
            for (kind, _), answer in zip(some, answers, strict=True):
                # A line cut off at the limit is no name.
                text = answer.outputs[0].text
                names = list(names_in(text if answer.outputs[0].finish_reason == "stop" else text.rpartition("\n")[0]))
                file.write(json.dumps([kind, names], ensure_ascii=False) + "\n")
                for name in names:
                    written[name][kind] += 1
        print(f"{at + len(some)}/{len(jobs)} questions, {len(written)} names, {(time.time() - start) / 60:.0f} min", flush=True)

    # Goes on here too, without the line a stopped run may have cut off.
    lines = args.out.read_text(encoding="utf-8").splitlines() if args.out.exists() else []
    lines = [line for line in lines[:-1] if line.count("\t") == 2]
    read = {line.split("\t")[0] for line in lines}
    names = sorted(name for name in written if name not in read)
    random.Random(7).shuffle(names)
    print(f"Reading {len(names)} names, {len(read)} read before", flush=True)
    per, unread = how_many(llm), 0
    start = time.time()
    with args.out.open("w", encoding="utf-8") as file:
        file.writelines(line + "\n" for line in lines)
        for at in range(0, len(names), 4096):
            some = names[at : at + 4096]
            for name, codes in zip(some, read_names(llm, some, per), strict=True):
                if codes is None:
                    unread += 1
                    continue
                asked = ",".join(kind for kind, _ in written[name].most_common())
                file.write(f"{name}\t{asked}\t{','.join(codes) or '-'}\n")
            file.flush()
            print(f"{at + len(some)}/{len(names)} read, {unread} without an answer, {(time.time() - start) / 60:.0f} min", flush=True)


if __name__ == "__main__":
    main()
