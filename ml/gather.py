#!/usr/bin/env python3
"""Downloads what the item model learns from, into ml/cache/.

    python3 -I ml/gather.py

Five sources, none with terms that would reach the trained weights:

- Wikidata (CC0): names of things in eleven languages, by the class they
  belong to, and medicines with their ATC code.
- openFDA's drug directory (public domain): brand and generic names of
  medicines sold in the United States, with their DEA schedule.
- The French public medicines database (Etalab open licence 2.0, which asks
  for the source and its date to be named, as docs/bundled-data.md does):
  names of medicines sold in France, with their substances.

- The USDA's branded foods (CC0): what food sold in the United States is
  called, by its kind.
- Iowa's list of the spirits its shops may order (CC BY 4.0, which asks for
  the source to be named, as docs/bundled-data.md does).

Not Open Food Facts: its licence is share-alike, and whether that reaches a
model trained on it is unclear. The app's barcode list comes from there, and
stays apart from the model.

One request at a time, with pauses. A file already in the cache is not
asked for again, so a run that stops can be started again. No text from a
traveller is ever part of this: the lists come from the sources above.
"""

import http.client
import json
import pathlib
import sys
import time
import urllib.error
import urllib.parse
import urllib.request

CACHE = pathlib.Path(__file__).resolve().parent / "cache"
AGENT = {"User-Agent": "trait-list-builder/1.0"}
LANGUAGES = ["en", "fr", "de", "es", "it", "pt", "nl", "sv", "pl", "tr", "ar"]

# Class ids by the name the training data files them under. names.py says
# which traits each name gives. The number is the fewest Wikipedia articles
# a thing needs: it keeps the big classes to what people have heard of.
CLASSES = {
    # Medicine: the ATC codes and openFDA bring the rest
    "supplement": (["Q645858"], 0),
    "medicinal_plant": (["Q188840"], 5),
    # Food and plants
    "food": (["Q2095"], 8),
    "dish": (["Q746549"], 3),
    "meat": (["Q10990", "Q1427844", "Q131419", "Q170486"], 0),
    "dairy": (["Q185217", "Q10943", "Q13317"], 0),
    "fish": (["Q600396", "Q192935"], 0),
    "caviar": (["Q186385"], 0),
    "egg": (["Q93189"], 0),
    "honey": (["Q10987"], 0),
    "fruit": (["Q3314483"], 0),
    "vegetable": (["Q11004"], 0),
    "nut": (["Q3320037"], 0),
    "spice": (["Q42527"], 0),
    "confectionery": (["Q5159627", "Q195", "Q13276"], 0),
    "bread": (["Q7802"], 0),
    "pasta": (["Q178"], 0),
    "tea_coffee": (["Q6097", "Q8486"], 0),
    "soft_drink": (["Q147538", "Q178921", "Q8492"], 0),
    "chewing_gum": (["Q130878"], 0),
    "plant": (["Q203834", "Q199182", "Q1576780"], 3),
    "wood": (["Q287"], 0),
    "henna": (["Q10521987"], 0),
    "betel": (["Q159532"], 0),
    # Drinks and tobacco
    "beer": (["Q44", "Q1998962"], 0),
    "cider": (["Q167296"], 0),
    "wine": (["Q282"], 0),
    "grape": (["Q958314"], 3),
    "sparkling_wine": (["Q321263"], 0),
    "fortified_wine": (["Q722338"], 0),
    "liquor": (["Q56139"], 0),
    "liqueur": (["Q178780"], 0),
    "whisky": (["Q281"], 0),
    "sake": (["Q170219"], 0),
    "cocktail": (["Q134768"], 2),
    "cigarette": (["Q1578"], 0),
    "cigar": (["Q1576"], 0),
    "cigarillo": (["Q8382"], 0),
    "smoking_tobacco": (["Q1903577"], 0),
    "tobacco": (["Q1566", "Q44106"], 0),
    "heated_tobacco": (["Q28657989"], 0),
    "vape": (["Q189511"], 0),
    "shisha": (["Q105397"], 0),
    "smokeless_tobacco": (["Q842813", "Q212894"], 0),
    "nicotine_pouch": (["Q85789044"], 0),
    # Electronics
    "battery": (["Q267298", "Q2208745"], 0),
    "phone": (["Q17517", "Q22645"], 1),
    "drone": (["Q484000", "Q43965"], 1),
    "radio": (["Q938319", "Q954187"], 0),
    # Not telescopes, which are mostly observatories.
    "optics": (["Q102626", "Q1486497"], 0),
    "laser": (["Q1365018", "Q930654"], 0),
    # Valuables
    "jewellery": (["Q2142903", "Q189299"], 0),
    "gold": (["Q945025", "Q860641"], 0),
    "banknote": (["Q47433"], 0),
    # Weapons and the like
    "gun": (["Q1907525", "Q185785", "Q181947"], 3),
    "firearm": (["Q12796"], 4),
    "sword": (["Q12791", "Q459414"], 0),
    "blade": (["Q182780", "Q230711"], 0),
    "pepper_spray": (["Q622653"], 0),
    "firework": (["Q127933"], 0),
    "toy_gun": (["Q356049", "Q1142497", "Q193427"], 0),
    "bong": (["Q502672"], 0),
    "ivory": (["Q82001", "Q171446", "Q13486671", "Q104154276"], 1),
    # Ordinary things, which no rule is about
    "clothing": (["Q11460", "Q161928", "Q80151", "Q191022", "Q212989"], 0),
    "cosmetics": (["Q131207", "Q3246832", "Q34396", "Q180204", "Q827658", "Q35855", "Q131746"], 0),
    "toy": (["Q11422", "Q168658", "Q682582", "Q131436"], 1),
    "kitchen": (["Q1521410", "Q851782", "Q2366864", "Q81727", "Q80228"], 0),
    "furniture": (["Q14745", "Q163446", "Q99895", "Q5852"], 1),
    "tool": (["Q2578402"], 0),
    "instrument": (["Q34379"], 2),
    "stationery": (["Q875696", "Q14674", "Q165447"], 0),
    "camera": (["Q15328", "Q62927"], 0),
    "electronics": (["Q581105", "Q2858615", "Q3962", "Q155972", "Q5362345", "Q186819", "Q8076", "Q188447", "Q4576564"], 0),
    "appliance": (["Q212920"], 1),
    "sport": (["Q768186", "Q18545", "Q172226", "Q457689"], 0),
    "outdoor": (["Q170544", "Q1756271", "Q37152", "Q11442"], 0),
    "bag": (["Q1323314", "Q200814"], 0),
    "textile": (["Q28823", "Q131696"], 1),
    "watch": (["Q178794", "Q217541", "Q37501", "Q23797"], 0),
    "health_aid": (["Q815867", "Q376724", "Q646", "Q187359", "Q134205"], 0),
}

# Brands and makers, by what they make.
MAKERS = {
    "beer_brand": "Q44",
    "wine_brand": "Q282",
    "sparkling_wine_brand": "Q321263",
    "whisky_brand": "Q281",
    "liquor_brand": "Q56139",
    "cigarette_brand": "Q1578",
    "cigar_brand": "Q1576",
    "cheese_brand": "Q10943",
    "vape_brand": "Q189511",
    "drone_brand": "Q484000",
}

# Classes too big, or too bare of words, for their other names to help.
NO_ALIASES = {"jewellery", "banknote", "gold", "gun", "firearm", "optics", "drone", "phone", "radio", "battery", "wine_brand", "camera"}

BDPM = "https://base-donnees-publique.medicaments.gouv.fr/download/file/"

# A newer one comes out twice a year: https://fdc.nal.usda.gov/download-datasets
USDA = "https://fdc.nal.usda.gov/fdc-datasets/FoodData_Central_branded_food_csv_2026-10-29.zip"

IOWA = "https://idh-be.iowa.gov/api/v1/datasets/1029/rows.csv"  # A zip, whatever its name says.

NDC = "https://download.open.fda.gov/drug/ndc/drug-ndc-0001-of-0001.json.zip"


def fetch(url, data=None, accept=None, timeout=70):
    headers = dict(AGENT, **({"Accept": accept} if accept else {}))
    for wait in (0, 15, 45):
        time.sleep(wait)
        try:
            with urllib.request.urlopen(urllib.request.Request(url, data=data, headers=headers), timeout=timeout) as answer:
                return answer.read()
        except urllib.error.HTTPError as error:
            if error.code not in (429, 500, 502, 503, 504):
                raise
            print(f"  {error.code}, waiting", flush=True)
        except (OSError, http.client.HTTPException) as error:
            print(f"  {error}, waiting", flush=True)
    return None


def ask(query):
    """The rows a query gives, or None when the service could not finish it."""
    body = urllib.parse.urlencode({"query": query}).encode()
    answer = fetch("https://query.wikidata.org/sparql", body, "application/sparql-results+json")
    time.sleep(1)
    try:
        return [{key: cell["value"] for key, cell in row.items()} for row in json.loads(answer)["results"]["bindings"]]
    except (TypeError, ValueError):
        # No answer, or one the service cut off at its time limit.
        return None


def names_of(ids, kind="rdfs:label"):
    """[id, language, name] for each of ids, a batch at a time."""
    languages = ", ".join(f'"{lang}"' for lang in LANGUAGES)
    rows = []
    for start in range(0, len(ids), 800):
        values = " ".join("wd:" + i for i in ids[start : start + 800])
        batch = ask(
            f"SELECT ?item ?name (LANG(?name) AS ?lang) WHERE {{ VALUES ?item {{ {values} }}"
            f" ?item {kind} ?name . FILTER(LANG(?name) IN ({languages})) }}"
        )
        if batch is None:
            return None
        rows += [[r["item"].rsplit("/", 1)[-1], r["lang"], r["name"]] for r in batch]
    return rows


def keep(name, patterns, extra=False):
    """Keeps the names of the things the patterns find, unless the cache has them."""
    path = CACHE / f"wikidata_{name}.json"
    if path.exists():
        return True
    found = {}
    for pattern in patterns:
        rows = ask(f"SELECT DISTINCT ?item {'?extra' if extra else ''} WHERE {{ {pattern} }} LIMIT 12000")
        if rows is None:
            print(f"{name}: no answer", flush=True)
            return False
        for row in rows:
            found.setdefault(row["item"].rsplit("/", 1)[-1], []).append(row.get("extra", ""))
    names = names_of(list(found))
    if names is None:
        print(f"{name}: no names", flush=True)
        return False
    path.write_text(json.dumps([[*row, sorted(set(found[row[0]]))] for row in names], ensure_ascii=False), encoding="utf-8")
    print(f"{name}: {len(found)} things, {len(names)} names", flush=True)
    return True


def keep_aliases(name):
    """Keeps what else the things of a file are called: Ventoline for salbutamol."""
    path, labels = CACHE / f"wikidata_{name}_also.json", CACHE / f"wikidata_{name}.json"
    if path.exists() or not labels.exists():
        return True
    rows = json.loads(labels.read_text(encoding="utf-8"))
    extra = {row[0]: row[3] for row in rows}
    names = names_of(list(extra), "skos:altLabel")
    if names is None:
        print(f"{name}: no other names", flush=True)
        return False
    path.write_text(json.dumps([[*row, extra[row[0]]] for row in names], ensure_ascii=False), encoding="utf-8")
    print(f"{name}: {len(names)} other names", flush=True)
    return True


def main():
    CACHE.mkdir(parents=True, exist_ok=True)
    missing = []
    jobs = [("atc", ["?item wdt:P267 ?extra ."], True)]
    for name, (ids, links) in CLASSES.items():
        known = f"?item wikibase:sitelinks ?links . FILTER(?links >= {links})" if links else ""
        # Kinds of the class, then things that are one of those kinds. Written
        # from the class down, and read in that order: the service otherwise
        # starts from every item it has, and runs out of time.
        down = 'hint:Query hint:optimizer "None" .'
        ways = [
            way
            for i in ids
            for way in (
                f"{down} wd:{i} ^wdt:P279* ?item . {known}",
                f"{down} wd:{i} ^wdt:P279* ?kind . ?item wdt:P31 ?kind . {known}",
            )
        ]
        jobs.append((name, ways, False))
    jobs += [(name, [f'hint:Query hint:optimizer "None" . wd:{made} ^wdt:P279* ?kind . ?item wdt:P1056 ?kind .'], False) for name, made in MAKERS.items()]
    for job in jobs:
        if not keep(*job):
            missing.append(job[0])

    for name in ["atc", *CLASSES, *MAKERS]:
        if name not in NO_ALIASES and not keep_aliases(name):
            missing.append(name + " (other names)")

    for name in ("CIS_bdpm.txt", "CIS_COMPO_bdpm.txt"):
        path = CACHE / name
        if not path.exists():
            answer = fetch(BDPM + name)
            if answer is None:
                missing.append(name)
            else:
                path.write_bytes(answer)
                print(f"{name}: {len(answer) >> 10} KB", flush=True)

    for name, file, url in (
        ("openFDA", "openfda_ndc.json.zip", NDC),
        ("USDA", "usda_branded.zip", USDA),
        ("Iowa", "iowa_liquor.zip", IOWA),
    ):
        path = CACHE / file
        if not path.exists():
            answer = fetch(url, timeout=300)
            if answer is None:
                missing.append(name)
            else:
                path.write_bytes(answer)
                print(f"{name}: {len(answer) >> 20} MB", flush=True)
    if missing:
        sys.exit("Not downloaded, run again: " + ", ".join(missing))
    print("Everything is in the cache.")


if __name__ == "__main__":
    main()
