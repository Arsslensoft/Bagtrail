#!/usr/bin/env python3
"""The names the item model learns from, with what each thing is.

    python3 ml/names.py       # writes ml/build/names.tsv, for the GPU

They come from the public sources gather.py downloads, from our own lists
(words.tsv, words_more.tsv) and from patterns: "orange scarf", "Weinglas" and
"copa de vino" are ordinary things, whatever their words say.
"""

import collections
import csv
import io
import json
import pathlib
import random
import re
import sys
import unicodedata
import zipfile

HERE = pathlib.Path(__file__).resolve().parent
APP = HERE.parent / "mobile"
CACHE = HERE / "cache"
BUILD = HERE / "build"

SEED = 7
OURS = 6.0  # How much a name of our own lists counts, to a source's 1.

# ---------------------------------------------------------------------------
# Traits, read from the app so the two can't drift apart
# ---------------------------------------------------------------------------

_source = (APP / "lib/features/customs/traits.dart").read_text(encoding="utf-8")
_enum = re.findall(r"^  (\w+)\('([a-z_]+)', topic: '\w+'(.*?)\)[,;]", _source, re.M)
TRAITS = [name for _, name, _ in _enum]
_by_dart = {dart: name for dart, name, _ in _enum}
IMPLIES = {name: _by_dart[m[1]] for _, name, rest in _enum if (m := re.search(r"implies: (\w+)", rest))}
INDEX = {name: i for i, name in enumerate(TRAITS)}


def implied(traits):
    found = set()
    for trait in traits:
        while trait:
            found.add(trait)
            trait = IMPLIES.get(trait)
    return found


# ---------------------------------------------------------------------------
# Text, as the app folds it
# ---------------------------------------------------------------------------

_marks = re.compile("[\u0300-\u036f]")
_word = re.compile(r"[^\W_]+")


def fold(text):
    return _marks.sub("", unicodedata.normalize("NFKD", text.lower()))


# ---------------------------------------------------------------------------
# The names and their traits
# ---------------------------------------------------------------------------

# What each file from gather.py says a thing is. None leaves a file out.
CLASS_TRAITS = {
    "supplement": "medicine", "medicinal_plant": None,
    "food": "food", "dish": "food", "meat": "meat", "dairy": "dairy", "fish": "fish", "caviar": "caviar", "egg": "egg",
    "honey": "honey", "fruit": "fruit_veg", "vegetable": "fruit_veg", "nut": "food", "spice": "food", "confectionery": "food",
    "bread": "food", "pasta": "food", "tea_coffee": "food", "soft_drink": "", "chewing_gum": "chewing_gum", "plant": "plant",
    "wood": "wood", "henna": "henna", "betel": "betel",
    "beer": "beer", "cider": "cider", "wine": "wine", "grape": "wine", "sparkling_wine": "sparkling_wine",
    "fortified_wine": "fortified_wine", "liquor": "spirits", "liqueur": "spirits", "whisky": "spirits", "sake": "other_alcohol",
    "cocktail": "other_alcohol", "cigarette": "cigarettes", "cigar": "cigars", "cigarillo": "cigarillos",
    "smoking_tobacco": "smoking_tobacco", "tobacco": None, "heated_tobacco": "heated_tobacco", "vape": "vape", "shisha": "shisha",
    "smokeless_tobacco": "smokeless_tobacco", "nicotine_pouch": "nicotine_pouch",
    "battery": "battery", "phone": "phone", "drone": "drone", "radio": "radio", "optics": "optics_gps", "laser": "radar_laser",
    "jewellery": "jewellery", "gold": "precious_metal", "banknote": "cash",
    "gun": "weapon", "firearm": "weapon", "sword": "weapon", "blade": "blade", "pepper_spray": "self_defence",
    "firework": "fireworks", "toy_gun": "toy_gun", "bong": "drug_gear", "ivory": "protected_species",
    "clothing": "", "cosmetics": "", "toy": "", "kitchen": "", "furniture": "", "tool": "", "instrument": "", "stationery": "",
    "camera": "?battery", "electronics": "?battery", "appliance": "?battery", "sport": "", "outdoor": "outdoor_gear", "bag": "",
    "textile": "", "watch": "", "health_aid": "",
    "beer_brand": "beer", "wine_brand": "wine", "sparkling_wine_brand": "sparkling_wine", "whisky_brand": "spirits",
    "liquor_brand": "spirits", "cigarette_brand": "cigarettes", "cigar_brand": "cigars", "cheese_brand": "dairy",
    "vape_brand": "vape", "drone_brand": "drone",
}  # fmt: skip

# Files whose things are only what they say when no narrower file has them:
# everything edible is under "food" in Wikidata, wine and beer included.
BROAD = {"food", "dish", "liquor", "wine", "plant", "firearm", "supplement", "confectionery", "clothing", "kitchen", "toy", "tool"}

# Medicines by the start of their ATC code, the first that fits.
ATC = [
    ("N06BA01", "med_amphetamine"), ("N06BA02", "med_amphetamine"), ("N06BA03", "med_amphetamine"),
    # As the app's keyword list has it: Japan asks for a permit for it, as for narcotics.
    ("N06BA12", "med_narcotic"),
    ("N06BA04", "med_psychotropic"), ("N06BA11", "med_psychotropic"), ("N06BA07", "med_psychotropic"), ("N06BA09", "medicine"),
    ("N02A", "med_narcotic"), ("N07BC", "med_narcotic"), ("N01AH", "med_narcotic"), ("R05DA04", "med_narcotic"),
    ("N05BA", "med_psychotropic"), ("N05CA", "med_psychotropic"), ("N05CB", "med_psychotropic"), ("N05CD", "med_psychotropic"),
    ("N05CF", "med_psychotropic"), ("N03AA", "med_psychotropic"), ("N03AE", "med_psychotropic"), ("A08AA01", "med_psychotropic"),
    ("N01AX03", "med_psychotropic"), ("R01BA02", "med_pseudoephedrine"), ("R03CA02", "med_pseudoephedrine"),
    ("N02BG10", "cannabis"),
    # Water, salts, gases, antiseptics, fluoride, foods for diets: things that are more than a medicine.
    ("V", None), ("B05", None), ("A12", None), ("A01AA", None), ("D08", None), ("D02", None), ("A06AG", None), ("Q", None),
]  # fmt: skip

BY_SUBSTANCE = [
    (r"lisdexam", "med_narcotic"),  # As in ATC above.
    (r"(?<!lisdex)(?:amphetamine|amfetamine)", "med_amphetamine"),
    (r"pseudoephedrine|ephedrine", "med_pseudoephedrine"),
    (r"codeine|codone|(?<!apo)morph(?!ol)|fentan|tramadol|tapentadol|methadone|buprenorphine|meperidine|\bopium|butorphanol", "med_narcotic"),
    (r"azepam|azolam(?!ide)|zolpidem|zopiclone|zaleplon|clobazam|chlordiazepoxide|methylphenidate|modafinil|phentermine|barbital|ketamine|meprobamate", "med_psychotropic"),
]  # fmt: skip

# Sold as drugs in the United States, and as toiletries to anyone's eyes.
NOT_MEDICINE = re.compile(
    r"sunscreen|spf|sunblock|sanitiz|toothpaste|mouthwash|deodorant|antiperspirant|shampoo|soap|lotion|cleanser|lip balm|lipstick"
    r"|foundation|makeup|moisturi|wipes|foam|oxygen|nitrogen|air\b|water|cream|avobenzone|octinoxate|zinc oxide|fluoride|alcohol"
    r"|benzalkonium|triclosan|dimethicone|menthol|petrolatum|titanium|glycerin|allergenic|pollen",
    re.I,
)


def lines(path):
    for line in path.read_text(encoding="utf-8").splitlines():
        if line and not line.startswith("#"):
            yield line.split("\t")


def own_words():
    for file in ("words.tsv", "words_more.tsv"):
        for names, traits in lines(HERE / file):
            for name in names.split("|"):
                yield name, traits.strip()


def keyword_lists():
    """The app's own keywords, which are names of things too."""
    source = (APP / "lib/features/customs/keywords.dart").read_text(encoding="utf-8")
    table = source[source.index("const _traitKeywords") : source.index("final _cuban")]
    for dart, words in re.findall(r"ItemTrait\.(\w+): \[(.*?)\]", table, re.S):
        for word in re.findall(r"'((?:[^'\\]|\\.)*)'", words):
            yield word, _by_dart[dart]


def named(name):
    """The rows of a file from Wikidata, with the other names of its things."""
    for path in (CACHE / f"wikidata_{name}.json", CACHE / f"wikidata_{name}_also.json"):
        if path.exists():
            for item, lang, label, extra in json.loads(path.read_text(encoding="utf-8")):
                # Codes and formulas are other names too: "C8H9NO2", "R-54718".
                if path.stem.endswith("_also") and (len(label) < 4 or re.search(r"\d.*\d.*\d|[\[\]{}]", label)):
                    continue
                yield item, lang, label, extra


def wikidata():
    """(name, language, traits) for each thing, by the narrowest file that has it."""
    things = collections.defaultdict(lambda: (set(), []))
    for name, traits in CLASS_TRAITS.items():
        for item, lang, label, _ in named(name) if traits is not None else ():
            files, names = things[item]
            files.add(name)
            names.append((lang, label))
    for files, names in things.values():
        narrow = files - BROAD or files
        traits = {CLASS_TRAITS[f] for f in narrow} - {""}
        real = {t for t in traits if not t.startswith("?")}
        yield from ((label, lang, real or traits) for lang, label in set(names))
    for _, lang, label, codes in named("atc"):
        if all(len(code) < 5 for code in codes):
            continue  # A class, such as "antivirals", or a code cut short.
        traits = {next((t for start, t in ATC if code.startswith(start)), "medicine") for code in codes if len(code) >= 5}
        if None not in traits:
            yield label, lang, traits


def openfda():
    path = CACHE / "openfda_ndc.json.zip"
    if not path.exists():
        return
    with zipfile.ZipFile(path) as archive:
        entries = json.loads(archive.read(archive.namelist()[0]))["results"]
    for entry in entries:
        generic = entry.get("generic_name") or ""
        kind = entry.get("product_type") or ""
        if "PRESCRIPTION" not in kind and "OTC" not in kind:
            continue
        for name in {entry.get("brand_name") or "", generic}:
            if not 3 < len(name) < 48 or NOT_MEDICINE.search(name) or ("OTC" in kind and NOT_MEDICINE.search(generic)):
                continue
            traits = {trait for pattern, trait in BY_SUBSTANCE if re.search(pattern, fold(generic))}
            yield name, traits or {"medicine"}


def bdpm():
    """Medicines sold in France, by their name without its strength and form."""
    names, substances = CACHE / "CIS_bdpm.txt", CACHE / "CIS_COMPO_bdpm.txt"
    if not names.exists() or not substances.exists():
        return
    made_of = collections.defaultdict(str)
    for line in substances.read_text(encoding="cp1252", errors="replace").splitlines():
        fields = line.split("\t")
        made_of[fields[0]] += " " + fields[3]
    for line in names.read_text(encoding="cp1252", errors="replace").splitlines():
        code, full, _, route, *_ = line.split("\t")
        name = re.split(r",|\s\d|\sPOUR CENT|\(", full)[0].strip()
        if not 3 < len(name) < 48 or "\ufffd" in name or NOT_MEDICINE.search(name):
            continue
        substance = made_of[code]
        herbal = "HOMÉOPATHIQUE" in substance or "HOMÉOPATHIQUE" in full.upper()
        traits = {trait for pattern, trait in BY_SUBSTANCE if re.search(pattern, fold(substance))}
        yield name, {"med_herbal"} if herbal else traits or {"medicine"}


# What a food is, by the start of its category in the USDA's list; the first
# that fits. A dish may have most things in it, so those are not held for or
# against it.
IN_A_DISH = "?meat,?dairy,?fish,?egg,?fruit_veg"
USDA = [
    (r"alcohol|variety packs|miscell|includes products|baking decorations|water enhancer|^$", None),
    (r"plant based milk|milk/milk subs|vegetarian|vegetable based|gelatin", f"food,{IN_A_DISH}"),
    (r"juice(?!.*frozen)|soda|drinks|water|beverages|iced & bottle", "?food,?fruit_veg,?dairy"),
    (r"chewing gum", "food,?chewing_gum"),
    (r"supplement|vitamins|weight control|health care", "medicine,?med_herbal,?food"),
    (r"frozen dinner|appetizer|entree|dinner|lunch|deli|sandwich|subs|wraps|pizza|soup|chili|dough based|meals|cooked|sushi|sides|patties|stuffing|rice dishes|baby", f"food,{IN_A_DISH}"),
    (r"sauce|gravy|dressing|dips|seasoning|condiment|mixes|spread$|puddings|ice cream|frozen dessert|desserts|cakes|pastr|croissant|pancake|savoury|sweet bakery|pies|crackers|snack|chips|breads? *$|breads", f"food,{IN_A_DISH}"),
    (r"nut & seed butters", "food"),
    (r"cheese|yogurt|^milk$|^cream|^butter|dairy", "dairy"),
    (r"fish|seafood|tuna|shellfish", "fish"),
    (r"pepperoni|sausage|bacon|meat|poultry|chicken", "meat"),
    (r"^eggs", "egg"),
    (r"^honey", "honey"),
    (r"jam|syrups|chutney", "food,?fruit_veg"),
    (r"fruit|vegetable|tomato|beans|pickles", "fruit_veg"),
    (r"herbs|tea|rice|grains|coffee|flour|seeds", "food,?plant"),
]  # fmt: skip

# In a food's name, a word for something else that may be in it.
MAY_HOLD = [
    (r"\b(beef|chicken|pork|ham|bacon|turkey|sausage|salami|pepperoni|meat|lamb|duck|jerky|chorizo)", "meat"),
    (r"\b(cheese|cheddar|mozzarella|parmesan|milk|cream|yogurt|butter|ranch|alfredo)", "dairy"),
    (r"\b(fish|tuna|salmon|shrimp|crab|lobster|anchov|clam|cod)", "fish"),
    (r"\begg", "egg"),
    (r"\bhoney", "honey"),
    (r"\b(gum)\b", "chewing_gum"),
    (r"\b(apple|berr|cherr|lemon|lime|orange|mango|raisin|tomato|vegetable|fruit|bean|pepper|onion|garlic|spinach|potato|coconut|date)", "fruit_veg"),
]


def usda():
    """Foods sold in the United States, and the brands that make one kind."""
    path = CACHE / "usda_branded.zip"
    if not path.exists():
        return
    kept = BUILD / "usda.json"
    if not kept.exists():
        csv.field_size_limit(10**9)
        with zipfile.ZipFile(path) as archive:
            where = {pathlib.PurePath(name).name: name for name in archive.namelist()}

            def table(name):
                return csv.DictReader(io.TextIOWrapper(archive.open(where[name]), encoding="utf-8", errors="replace"))

            names = {row["fdc_id"]: row["description"] for row in table("food.csv")}
            foods = {(names.get(row["fdc_id"], "").lower(), row["branded_food_category"], row["brand_name"].lower()) for row in table("branded_food.csv")}
        kept.write_text(json.dumps(sorted(foods), ensure_ascii=False), encoding="utf-8")
    groups, brands = collections.defaultdict(set), collections.defaultdict(collections.Counter)
    for name, category, brand in json.loads(kept.read_text(encoding="utf-8")):
        traits = next((t for pattern, t in USDA if re.search(pattern, category.lower())), "food")
        if traits is None:
            continue
        real = next((t for t in traits.split(",") if t[0] != "?"), None)
        if brand:
            brands[brand][real] += 1
        if 2 < len(name) <= 60:
            held = {f"?{trait}" for pattern, trait in MAY_HOLD if re.search(pattern, name)} if real else set()
            groups[category].add((name, ",".join(sorted(set(traits.split(",")) | (held - {f"?{real}"})))))
    pick = random.Random(SEED)
    for _, foods in sorted(groups.items()):
        for name, traits in pick.sample(sorted(foods), min(len(foods), 900)):
            yield name, set(traits.split(","))
    for brand, kinds in brands.items():
        (kind, most), total = kinds.most_common(1)[0], kinds.total()
        if kind and total >= 8 and most >= 0.95 * total and len(brand) > 3:
            yield brand, {kind} if kind == "food" else {kind, "?food"}


def iowa():
    """Spirits sold in Iowa, by the names of their bottles."""
    path = CACHE / "iowa_liquor.zip"
    if not path.exists():
        return
    with zipfile.ZipFile(path) as archive:
        for row in csv.DictReader(io.TextIOWrapper(archive.open(archive.namelist()[0]), encoding="utf-8", errors="replace")):
            name = re.sub(r"\s+(w/|\d+pk|mini|pet|dnr|ltd|hd|h/).*$", "", row["im_desc"].lower()).strip()
            if 3 < len(name) <= 60:
                yield name, {"other_alcohol", "?spirits"} if "RTD" in row["category_name"] else {"spirits"}


# ---------------------------------------------------------------------------
# Patterns
# ---------------------------------------------------------------------------

# Ordinary things named after what is on them, in them or made with them. In
# each language: the things, then what they are named after.
NAMED_AFTER = {
    "en": (
        "{} mug|{} T-shirt|{} shirt|{} dress|{} socks|{} pyjamas|{} slippers|{} cap|{} costume|{} onesie|{} scarf|{} tie|{} cushion|{} pillow|{} blanket|{} beach towel|{} curtains"
        "|{} lamp|{} poster|{} art print|{} stickers|{} fridge magnet|{} keyring|{} notebook|{} birthday card|{} book|book about {}|{} jigsaw|toy {}|{} toy|plush {}|{} soft toy|{} balloon"
        "|{} tote bag|{} phone case|{} swimsuit|{} print bag|inflatable {}|plastic {}|{} shaped soap|{} night light|{} fancy dress|{} pattern wallpaper|{} colouring book|{} apron|{} umbrella",
        "wine|beer|whisky|gin|cocktail|champagne|coffee|tea|milk|cheese|egg|bread|cake|cupcake|biscuit|honey bee|lemon|orange|apple|cherry|banana|strawberry|peach|pineapple|coconut|avocado|olive"
        "|mushroom|fish|salmon|shrimp|crab|lobster|octopus|chicken|duck|pig|cow|sheep|lamb|rabbit|turkey|bacon|sausage|hot dog|burger|pizza|taco|sushi|noodle|chocolate|sweets|ice cream|popcorn"
        "|peanut|pepper|chilli|pumpkin|carrot|tomato|flower|rose|tulip|sunflower|daisy|cactus|palm tree|leaf|tree|cannabis|cannabis leaf|cigar|pill|tiger|leopard|zebra|crocodile|snake|elephant"
        "|turtle|shark|parrot|seahorse|dragon|pirate|dinosaur|rocket|robot|knight|cowboy|police",
    ),
    "en ": (
        "{} body lotion|{} shampoo|{} conditioner|{} soap|{} shower gel|{} bubble bath|{} hand cream|{} lip balm|{} scented candle|{} perfume|{} face mask|{} body butter|{} bath bomb|{} scrub|{} hand wash|{} air freshener|{} hair oil"
        "|shampoo with {}|soap with {}",
        "honey|milk|goat milk|orange|lemon|lime|cherry|peach|apple|banana|strawberry|raspberry|coconut|vanilla|almond|olive|olive oil|mint|lavender|rose|jasmine|cucumber|avocado|chocolate|green tea|coffee|bamboo|aloe vera|oat|egg|caviar|argan|tobacco|whisky|champagne|beer|fig|pine|cedar wood|sandalwood|eucalyptus|tea tree",
    ),
    "en  ": (
        "{} dress|{} shirt|{} jumper|{} trousers|{} shoes|{} sandals|{} handbag|{} coat|{} cardigan|{} jacket|{} hat|{} gloves|{} blouse|{} skirt|{} lipstick|{} nail polish|{} eyeshadow|{} paint|{} ribbon|{} wool|{} curtains|{} suitcase|{} scarf|{}-coloured dress",
        "orange|lemon|lime green|peach|plum|cherry red|raspberry|olive|olive green|mint|mint green|chocolate|chocolate brown|coffee|cream|champagne|burgundy|bordeaux|wine red|mustard|salmon|salmon pink|coral|ivory|gold|silver|bronze|copper|pearl|jade|emerald|ruby red|amber|rose|lavender|honey|caramel|cinnamon|camel|tobacco brown|aubergine|apricot|pistachio|avocado green|egg shell|leopard print|snake print|zebra print|crocodile print|tiger print|floral|flower|leaf print|palm print|fruit print",
    ),
    "en   ": (
        "{} glass|{} glasses|{} opener|{} cooler sleeve|{} bottle holder|{} coasters|{} jug|{} flask empty|empty {} bottle|{} tasting guide|{} stopper",
        "wine|beer|champagne|whisky|gin|cocktail|martini|sherry|port|brandy|cider|vodka|sake|tequila|prosecco|juice|water",
    ),
    "en    ": (
        "{} slicer|{} knife|{} timer|{} cutter|{} peeler|{} bowl|{} mould|{} tin empty|{} tongs|{} tray|{} dish|{} fork|{} spoon|{} jar empty|{} container empty|{} storage bags|{} maker|{} machine|{} press|{} recipe book|empty {} box|{} scissors|{} scale",
        "egg|bread|cheese|butter|lemon|orange|apple|banana|avocado|mango|pineapple|tomato|garlic|onion|potato|salad|fruit|vegetable|fish|meat|steak|oyster|lobster|crab|cake|pie|pizza|pasta|noodle|rice|soup|biscuit|cookie|chocolate|sweet|sugar|spice|herb|nut|olive|honey|jam|yoghurt|ice cream|popcorn|waffle|pancake|sandwich|coffee|tea|sushi|taco",
    ),
    "fr": (
        "t-shirt {}|chaussettes {}|coussin {}|déguisement {}|peluche {}|affiche {}|magnet {}|porte-clés {}|sac {}|housse de téléphone {}|pyjama {}|tasse motif {}|robe imprimé {}|chemise imprimé {}|livre sur {}|autocollant {}|jouet {}|{} en plastique|{} gonflable|bougie {}|savon {}|shampooing {}|gel douche {}|crème mains {}|parfum {}|lampe {}",
        "vin|bière|café|thé|lait|fromage|œuf|pain|gâteau|miel|citron|orange|pomme|cerise|banane|fraise|pêche|ananas|coco|avocat|olive|champignon|poisson|saumon|crevette|crabe|homard|poulet|canard|cochon|vache|mouton|lapin|pizza|sushi|chocolat|bonbon|glace|vanille|amande|menthe|lavande|rose|fleur|tournesol|cactus|palmier|feuille|cannabis|tigre|léopard|zèbre|crocodile|serpent|éléphant|tortue|requin|perroquet|dragon|pirate",
    ),
    "fr ": (
        "verre à {}|verres à {}|tasse à {}|carafe à {}|couteau à {}|moule à {}|boîte à {} vide|bouteille de {} vide|pince à {}|cuillère à {}|assiette à {}|bol à {}|pot à {} vide|machine à {}|corbeille à {}|torchon {}",
        "vin|bière|champagne|whisky|cognac|eau|café|thé|lait|pain|fromage|beurre|œuf|huître|poisson|viande|gâteau|tarte|dessert|soupe|salade|fruits|légumes|citron|sucre|sel|épices|glace|pâtes|riz|pizza|gaufre|crêpe|miel|confiture|biscuits|bonbons|chocolat",
    ),
    "fr  ": (
        "robe {}|chemise {}|pull {}|pantalon {}|chaussures {}|sandales {}|sac {}|manteau {}|veste {}|écharpe {}|jupe {}|rouge à lèvres {}|vernis {}|peinture {}|rideaux {}|valise {}",
        "orange|citron|pêche|prune|cerise|framboise|olive|menthe|chocolat|café|crème|champagne|bordeaux|lie de vin|moutarde|saumon|corail|ivoire|or|doré|dorée|argenté|argent|bronze|cuivre|perle|jade|émeraude|rubis|ambre|rose|lavande|miel|caramel|cannelle|camel|tabac|aubergine|abricot|pistache|léopard|python imprimé|zèbre|croco imprimé|à fleurs|à motifs fruits",
    ),
    "de": (
        "{}-Socken|{}-Kissen|{}-Kostüm|{}-T-Shirt|{} Kuscheltier|{} Poster|{} Magnet|{}-Schlüsselanhänger|{}-Handyhülle|{} aus Plastik|aufblasbare {}|Buch über {}|{}-Seife|{}-Shampoo|{}-Duschgel|{}-Duftkerze|{}-Handcreme|{}-Lampe|{}-Aufkleber|Spielzeug-{}",
        "Wein|Bier|Kaffee|Tee|Milch|Käse|Ei|Brot|Kuchen|Honig|Zitrone|Orange|Apfel|Kirsch|Banane|Erdbeere|Pfirsich|Ananas|Kokos|Avocado|Olive|Pilz|Fisch|Lachs|Krabbe|Hummer|Huhn|Ente|Schwein|Kuh|Schaf|Hase|Pizza|Sushi|Schokolade|Eis|Vanille|Mandel|Minze|Lavendel|Rose|Blume|Sonnenblume|Kaktus|Palme|Blatt|Hanfblatt|Tiger|Leopard|Zebra|Krokodil|Schlange|Elefant|Schildkröte|Hai|Papagei|Drache|Pirat",
    ),
    "de ": (
        "{}glas|{}gläser|{}flasche leer|{}kanne|{}becher|{}löffel|{}messer|{}form|{}schale|{}teller|{}dose leer|{}maschine|{}schneider|{}karton leer",
        "Wein|Bier|Sekt|Whisky|Schnaps|Kaffee|Tee|Milch|Brot|Käse|Butter|Eier|Fisch|Fleisch|Kuchen|Suppen|Salat|Obst|Gemüse|Zitronen|Zucker|Gewürz|Eis|Nudel|Reis|Pizza|Waffel|Honig|Keks|Bonbon|Müsli",
    ),
    "es": (
        "camiseta de {}|calcetines de {}|cojín de {}|disfraz de {}|peluche de {}|póster de {}|imán de {}|llavero de {}|funda de móvil de {}|vestido estampado de {}|libro sobre {}|{} de plástico|{} hinchable|{} de juguete|vela de {}|jabón de {}|champú de {}|gel de ducha de {}|crema de manos de {}|pegatinas de {}|lámpara de {}|taza con dibujo de {}",
        "vino|cerveza|café|té|leche|queso|huevo|pan|tarta|miel|limón|naranja|manzana|cereza|plátano|fresa|melocotón|piña|coco|aguacate|oliva|seta|pescado|salmón|gamba|cangrejo|langosta|pollo|pato|cerdo|vaca|oveja|conejo|pizza|sushi|chocolate|caramelo|helado|vainilla|almendra|menta|lavanda|rosa|flor|girasol|cactus|palmera|hoja|marihuana|tigre|leopardo|cebra|cocodrilo|serpiente|elefante|tortuga|tiburón|loro|dragón|pirata",
    ),
    "es ": (
        "copa de {} vacía|copas de {} de cristal|vaso de {}|jarra de {} vacía|taza de {} de cerámica|cuchillo de {}|molde de {}|botella de {} vacía|caja de {} vacía|bandeja para {}|cuchara de {}|plato de {} de cerámica|máquina de {}|tarro de {} vacío",
        "vino|cerveza|cava|whisky|tequila|agua|café|té|leche|pan|queso|mantequilla|huevos|pescado|carne|tarta|sopa|ensalada|fruta|verdura|limón|azúcar|sal|especias|helado|pasta|arroz|pizza|miel|galletas|caramelos",
    ),
    "it": (
        "maglietta con {}|calzini con {}|cuscino {}|costume da {}|peluche {}|poster {}|calamita {}|portachiavi {}|cover {}|vestito con stampa {}|libro su {}|{} di plastica|{} gonfiabile|{} giocattolo|candela alla {}|sapone al {}|shampoo al {}|bagnoschiuma {}|crema mani {}|adesivi {}|lampada {}",
        "vino|birra|caffè|tè|latte|formaggio|uovo|pane|torta|miele|limone|arancia|mela|ciliegia|banana|fragola|pesca|ananas|cocco|avocado|oliva|fungo|pesce|salmone|gambero|granchio|aragosta|pollo|anatra|maiale|mucca|pecora|coniglio|pizza|sushi|cioccolato|gelato|vaniglia|mandorla|menta|lavanda|rosa|fiore|girasole|cactus|palma|foglia|canapa|tigre|leopardo|zebra|coccodrillo|serpente|elefante|tartaruga|squalo|pappagallo|drago|pirata",
    ),
    "it ": (
        "bicchiere da {}|bicchieri da {}|calice da {}|tazza da {}|caraffa da {}|coltello da {}|stampo per {}|bottiglia di {} vuota|scatola di {} vuota|cucchiaio da {}|piatto da {}|macchina per {}|barattolo di {} vuoto",
        "vino|birra|spumante|whisky|grappa|acqua|caffè|tè|latte|pane|formaggio|burro|uova|pesce|carne|torta|zuppa|insalata|frutta|verdura|limone|zucchero|sale|spezie|gelato|pasta|riso|pizza|miele|biscotti|caramelle",
    ),
    "pt": (
        "camiseta de {}|meias de {}|almofada de {}|fantasia de {}|pelúcia de {}|pôster de {}|ímã de {}|chaveiro de {}|capinha de {}|vestido estampado de {}|livro sobre {}|{} de plástico|{} inflável|{} de brinquedo|vela de {}|sabonete de {}|xampu de {}|gel de banho de {}|creme de mãos de {}|adesivos de {}|luminária de {}",
        "vinho|cerveja|café|chá|leite|queijo|ovo|pão|bolo|mel|limão|laranja|maçã|cereja|banana|morango|pêssego|abacaxi|coco|abacate|azeitona|cogumelo|peixe|salmão|camarão|caranguejo|lagosta|frango|pato|porco|vaca|ovelha|coelho|pizza|sushi|chocolate|sorvete|baunilha|amêndoa|menta|lavanda|rosa|flor|girassol|cacto|palmeira|folha|maconha|tigre|onça|zebra|jacaré|cobra|elefante|tartaruga|tubarão|papagaio|dragão|pirata",
    ),
    "pt ": (
        "taça de {} vazia|copo de {}|copos de {} de vidro|caneca de {} de cerâmica|xícara de {}|faca de {}|forma de {}|garrafa de {} vazia|caixa de {} vazia|colher de {}|prato de {} de cerâmica|máquina de {}|pote de {} vazio",
        "vinho|cerveja|champanhe|uísque|cachaça|água|café|chá|leite|pão|queijo|manteiga|ovos|peixe|carne|bolo|sopa|salada|frutas|legumes|limão|açúcar|sal|temperos|sorvete|massa|arroz|pizza|mel|biscoitos|balas",
    ),
    "nl": (
        "{}sokken|{}kussen|{}kostuum|{} T-shirt|{}knuffel|{} poster|{}magneet|{} sleutelhanger|{} telefoonhoesje|{} van plastic|opblaasbare {}|boek over {}|{}zeep|{}shampoo|{}douchegel|{}kaars|{} handcrème|{}lamp|{}stickers|speelgoed {}",
        "wijn|bier|koffie|thee|melk|kaas|ei|brood|taart|honing|citroen|sinaasappel|appel|kersen|banaan|aardbei|perzik|ananas|kokos|avocado|olijf|vis|zalm|krab|kreeft|kip|eend|varken|koe|schaap|konijn|pizza|sushi|chocolade|ijs|vanille|amandel|munt|lavendel|rozen|bloemen|zonnebloem|cactus|palmboom|blad|wiet|tijger|luipaard|zebra|krokodil|slang|olifant|schildpad|haai|papegaai|draak|piraat",
    ),
    "nl ": (
        "{}glas|{}glazen|lege {}fles|{}kan|{}beker|{}lepel|{}mes|{}vorm|{}schaal|{}bord|leeg {}blik|{}machine|{}snijder",
        "wijn|bier|champagne|whisky|jenever|koffie|thee|melk|brood|kaas|boter|eier|vis|vlees|taart|soep|sla|fruit|groente|citroen|suiker|kruiden|ijs|pasta|rijst|pizza|wafel|honing|koek|snoep",
    ),
    "pl": (
        "koszulka z motywem {}|skarpetki z motywem {}|poduszka z motywem {}|strój {}|pluszak {}|plakat {}|magnes {}|brelok {}|etui {}|sukienka z motywem {}|książka o {}|plastikowy {}|zabawkowy {}|świeczka {}|mydło {}|szampon {}|żel pod prysznic {}|naklejki {}|lampka {}",
        "wino|piwo|kawa|herbata|mleko|ser|jajko|chleb|tort|miód|cytryna|pomarańcza|jabłko|wiśnia|banan|truskawka|brzoskwinia|ananas|kokos|awokado|oliwka|grzyb|ryba|łosoś|krab|homar|kurczak|kaczka|świnka|krowa|owca|królik|pizza|sushi|czekolada|lody|wanilia|migdał|mięta|lawenda|róża|kwiaty|słonecznik|kaktus|palma|liść|marihuana|tygrys|lampart|zebra|krokodyl|wąż|słoń|żółw|rekin|papuga|smok|pirat",
    ),
    "tr": (
        "{} desenli tişört|{} desenli çorap|{} yastık|{} kostümü|peluş {}|{} posteri|{} magnet|{} anahtarlık|{} telefon kılıfı|{} desenli elbise|{} hakkında kitap|plastik {}|şişme {}|oyuncak {}|{} kokulu mum|{} sabunu|{} şampuanı|{} duş jeli|{} el kremi|{} çıkartma|{} lamba",
        "şarap|bira|kahve|çay|süt|peynir|yumurta|ekmek|pasta|bal|limon|portakal|elma|kiraz|muz|çilek|şeftali|ananas|hindistan cevizi|avokado|zeytin|mantar|balık|somon|karides|yengeç|ıstakoz|tavuk|ördek|domuz|inek|koyun|tavşan|pizza|suşi|çikolata|dondurma|vanilya|badem|nane|lavanta|gül|çiçek|ayçiçeği|kaktüs|palmiye|yaprak|kenevir|kaplan|leopar|zebra|timsah|yılan|fil|kaplumbağa|köpekbalığı|papağan|ejderha|korsan",
    ),
    "tr ": (
        "{} bardağı|{} kadehi|{} fincanı|boş {} şişesi|{} sürahisi|{} bıçağı|{} kalıbı|{} kaşığı|{} tabağı|{} kasesi|boş {} kutusu|{} makinesi|{} kesici",
        "şarap|bira|şampanya|viski|rakı|su|kahve|çay|süt|ekmek|peynir|tereyağı|yumurta|balık|et|kek|çorba|salata|meyve|sebze|limon|şeker|tuz|baharat|dondurma|makarna|pilav|pizza|bal|kurabiye",
    ),
    "ar": (
        "تيشيرت عليه {}|جوارب عليها {}|مخدة شكل {}|زي {}|دمية {}|بوستر {}|مغناطيس {}|ميدالية مفاتيح {}|كفر جوال {}|فستان برسمة {}|كتاب عن {}|{} بلاستيك|{} لعبة|شمعة برائحة {}|صابون {}|شامبو {}|جل استحمام {}|كريم يدين {}|ملصقات {}|مصباح شكل {}",
        "النبيذ|البيرة|القهوة|الشاي|الحليب|الجبن|البيض|الخبز|الكيك|العسل|الليمون|البرتقال|التفاح|الكرز|الموز|الفراولة|الخوخ|الأناناس|جوز الهند|الأفوكادو|الزيتون|الفطر|السمك|السلمون|الروبيان|السلطعون|الدجاج|البط|الخنزير|البقرة|الخروف|الأرنب|البيتزا|السوشي|الشوكولاتة|الآيس كريم|الفانيليا|اللوز|النعناع|الخزامى|الورد|الزهور|عباد الشمس|الصبار|النخيل|الحشيش|النمر|الفهد|التمساح|الأفعى|الفيل|السلحفاة|القرش|الببغاء|التنين",
    ),
    "ar ": (
        "كأس {} زجاج|كؤوس {}|فنجان {}|إبريق {}|سكين {}|قالب {}|ملعقة {}|صحن {}|علبة {} فارغة|زجاجة {} فارغة|ماكينة {}|قطاعة {}",
        "نبيذ|بيرة|شمبانيا|ماء|قهوة|شاي|حليب|خبز|جبنة|زبدة|بيض|سمك|لحم|كيك|شوربة|سلطة|فواكه|خضار|ليمون|سكر|ملح|بهارات|آيس كريم|معكرونة|رز|بيتزا|عسل|بسكويت|حلوى",
    ),
    "ru": (
        "футболка с рисунком {}|носки с рисунком {}|подушка {}|костюм {}|плюшевая игрушка {}|постер {}|магнит {}|брелок {}|чехол {}|платье с рисунком {}|книга про {}|игрушка {}|свеча {}|мыло {}|шампунь {}|гель для душа {}|наклейки {}|лампа {}",
        "вино|пиво|кофе|чай|молоко|сыр|яйцо|хлеб|торт|мед|лимон|апельсин|яблоко|вишня|банан|клубника|персик|ананас|кокос|авокадо|оливка|гриб|рыба|лосось|краб|курица|утка|свинья|корова|овца|кролик|пицца|суши|шоколад|мороженое|ваниль|миндаль|мята|лаванда|роза|цветы|кактус|пальма|лист|тигр|леопард|зебра|крокодил|змея|слон|черепаха|акула|попугай|дракон",
    ),
    "zh": (
        "{}图案T恤|{}袜子|{}抱枕|{}服装道具|{}毛绒玩具|{}海报|{}冰箱贴|{}钥匙扣|{}手机壳|{}图案裙子|{}书|塑料{}|玩具{}|{}香薰蜡烛|{}香皂|{}洗发水|{}沐浴露|{}护手霜|{}贴纸|{}台灯|{}杯子",
        "葡萄酒|啤酒|咖啡|茶|牛奶|奶酪|鸡蛋|面包|蛋糕|蜂蜜|柠檬|橙子|苹果|樱桃|香蕉|草莓|桃子|菠萝|椰子|牛油果|橄榄|蘑菇|鱼|三文鱼|虾|螃蟹|龙虾|鸡|鸭子|猪|牛|羊|兔子|披萨|寿司|巧克力|糖果|冰淇淋|香草|杏仁|薄荷|薰衣草|玫瑰|花|向日葵|仙人掌|棕榈树|树叶|大麻叶|老虎|豹纹|斑马|鳄鱼|蛇|大象|乌龟|鲨鱼|鹦鹉|龙",
    ),
    "ja": (
        "{}柄Tシャツ|{}柄の靴下|{}クッション|{}の着ぐるみ|{}のぬいぐるみ|{}のポスター|{}のマグネット|{}のキーホルダー|{}のスマホケース|{}柄ワンピース|{}の本|おもちゃの{}|{}の香りのキャンドル|{}石鹸|{}シャンプー|{}ボディソープ|{}ハンドクリーム|{}のシール|{}ランプ|{}グラス|{}カップ",
        "ワイン|ビール|コーヒー|お茶|牛乳|チーズ|卵|パン|ケーキ|はちみつ|レモン|オレンジ|りんご|さくらんぼ|バナナ|いちご|桃|パイナップル|ココナッツ|アボカド|オリーブ|きのこ|魚|サーモン|エビ|カニ|にわとり|アヒル|豚|牛|羊|うさぎ|ピザ|寿司|チョコ|アイス|バニラ|アーモンド|ミント|ラベンダー|バラ|花|ひまわり|サボテン|ヤシの木|葉っぱ|虎|ヒョウ|シマウマ|ワニ|ヘビ|象|亀|サメ|龍",
    ),
    "el": (
        "μπλουζάκι με {}|κάλτσες με {}|μαξιλάρι {}|στολή {}|λούτρινο {}|αφίσα {}|μαγνητάκι {}|μπρελόκ {}|θήκη κινητού {}|φόρεμα με {}|βιβλίο για {}|πλαστικό {}|παιχνίδι {}|κερί {}|σαπούνι {}|σαμπουάν {}|αφρόλουτρο {}|ποτήρι {}|κούπα {}",
        "κρασί|μπύρα|καφές|τσάι|γάλα|τυρί|αυγό|ψωμί|κέικ|μέλι|λεμόνι|πορτοκάλι|μήλο|κεράσι|μπανάνα|φράουλα|ροδάκινο|ανανάς|καρύδα|αβοκάντο|ελιά|μανιτάρι|ψάρι|σολομός|καβούρι|κότα|πάπια|γουρούνι|αγελάδα|πρόβατο|κουνέλι|πίτσα|σοκολάτα|παγωτό|βανίλια|αμύγδαλο|μέντα|λεβάντα|τριαντάφυλλο|λουλούδι|κάκτος|τίγρης|λεοπάρδαλη|κροκόδειλος|φίδι|ελέφαντας|χελώνα|καρχαρίας",
    ),
    "hi": (
        "{} प्रिंट टी-शर्ट|{} मोजे|{} तकिया|{} खिलौना|{} पोस्टर|{} मैग्नेट|{} की किताब|प्लास्टिक का {}|{} मोमबत्ती|{} साबुन|{} शैम्पू|{} क्रीम|{} का गिलास|{} मग",
        "शराब|बीयर|कॉफी|चाय|दूध|पनीर|अंडा|ब्रेड|केक|शहद|नींबू|संतरा|सेब|केला|आम|नारियल|मछली|मुर्गी|गाय|भेड़|खरगोश|पिज्जा|चॉकलेट|आइसक्रीम|बादाम|पुदीना|गुलाब|फूल|पत्ती|शेर|चीता|मगरमच्छ|सांप|हाथी|कछुआ",
    ),
    "sv": (
        "{}strumpor|{}kudde|{}dräkt|T-shirt med {}|gosedjur {}|affisch {}|kylskåpsmagnet {}|nyckelring {}|mobilskal {}|klänning med {}|bok om {}|{} i plast|leksaks{}|{}tvål|{}schampo|{}ljus|{}glas|{}mugg|{}kniv|tom {}flaska",
        "vin|öl|kaffe|te|mjölk|ost|ägg|bröd|kak|honung|citron|apelsin|äpple|körsbär|banan|jordgubb|persika|ananas|kokos|avokado|oliv|svamp|fisk|lax|krabb|hummer|kyckling|anka|gris|ko|får|kanin|pizza|sushi|choklad|glass|vanilj|mandel|mint|lavendel|ros|blom|kaktus|palm|löv|tiger|leopard|krokodil|orm|elefant|sköldpadda|haj",
    ),
}  # fmt: skip

# Words that make a thing something else: what they do, in each language, to
# which things.
MADE = [
    ("used_clothes", "used {}|second-hand {}|second hand {}|pre-owned {}|thrifted {}|charity shop {}|old worn {}", "clothes|jeans|jacket|coat|dress|shoes|trainers|jumper|boots|baby clothes|shirts|suit"),
    ("used_clothes", "{} d'occasion|{} de seconde main|{} usagés|{} de friperie", "vêtements|jean|veste|manteau|robe|chaussures|baskets|pull|bottes|habits bébé|chemises"),
    ("used_clothes", "gebrauchte {}|getragene {}|{} secondhand|{} aus zweiter Hand", "Kleidung|Jeans|Jacke|Schuhe|Hosen|Babykleidung|Hemden|Stiefel"),
    ("used_clothes", "{} de segunda mano|{} de segunda mão|{} usada|{} usados", "ropa|chaqueta|vaqueros|zapatos|abrigo|vestido|roupa|casaco|sapatos|botas"),
    ("used_clothes", "{} di seconda mano|{} usati|tweedehands {}|używane {}|ikinci el {}|{} مستعملة|подержанные {}|二手{}|中古の{}", "vestiti|scarpe|jeans|kleren|schoenen|jas|ubrania|buty|kurtki|kıyafet|ayakkabı|ملابس|أحذية|вещи|ботинки|衣服|鞋子|外套|服|靴"),
    ("antique", "antique {}|ancient {}|18th century {}|19th century {}|{} from 1850|200 year old {}|medieval {}|{} ancien|{} du XVIIIe siècle|antike {}|{} antiguo|{} antico|antieke {}|{} antigo|antika {}|старинный {}", "vase|clock|coin|book|map|painting|rug|statue|lamp|mirror|chair|manuscript|sword hilt|plate|icon|horloge|tableau|livre|Uhr|Vase|Münze|reloj|cuadro|libro|orologio|quadro|klok|relógio|halı|saat|самовар"),
    ("wood", "wooden {}|{} in wood|carved wooden {}|hand-carved wood {}|{} en bois|{} aus Holz|Holz{}|{} de madera|{} in legno|{} de madeira|houten {}|drewniany {}|ahşap {}|{} خشب|деревянная {}|木制{}|木製{}", "bowl|spoon|statue|box|mask|toy|elephant|tray|chopping board|figurine|comb|frame|bol|cuillère|masque|boîte|löffel|spielzeug|figur|cuchara|caja|máscara|cucchiaio|scatola|tigela|caixa|kom|lepel|kaşık|kutu|ملعقة|صندوق|шкатулка|ложка|勺子|盒子|スプーン"),
    ("toy_gun", "toy {}|plastic {}|kids' {}|{} toy for kids|fake {} for costume|water {}|foam {} toy|{} en plastique jouet|{} jouet|Spielzeug-{}|{} de juguete|{} giocattolo|{} de brinquedo|speelgoed{}|oyuncak {}|{} لعبة|игрушечный {}|玩具{}|おもちゃの{}", "gun|pistol|rifle|machine gun|revolver|shotgun|pistolet|fusil|pistole|gewehr|pistola|escopeta|fucile|arma|pistool|geweer|tabanca|tüfek|مسدس|رشاش|автомат|пистолет|手枪|步枪|ピストル"),
    ("plant", "{} seeds|{} seedlings|{} cuttings|live {} plant|{} bulbs|{} seed packet|graines de {}|plant de {}|{} Samen|{} Setzlinge|semillas de {}|semi di {}|sementes de {}|{} zaden|nasiona {}|{} tohumu|بذور {}|семена {}|{}种子|{}の種", "tomato|chilli|basil|sunflower|tulip|rose|lavender|pumpkin|cactus|olive tree|lemon tree|mint|poppy|grass|tomate|basilic|tournesol|lavande|Tomaten|Basilikum|Sonnenblumen|albahaca|girasol|pomodoro|basilico|manjericão|tulpen|pomidor|bazylia|domates|fesleğen|طماطم|ريحان|томатов|番茄|トマト"),
    ("jewellery,?precious_metal", "gold {}|18k gold {}|silver {}|sterling silver {}|diamond {}|pearl {}|{} en or|{} en argent|goldene {}|{} de oro|{} de plata|{} d'oro|{} de ouro|gouden {}|złote {}|altın {}|{} ذهب|золотые {}|金{}", "ring|necklace|bracelet|earrings|chain|pendant|bangle|brooch|bague|collier|boucles d'oreilles|chaîne|Ringe|Kette|Ohrringe|anillo|collar|pendientes|cadena|anello|collana|orecchini|anel|colar|brincos|ketting|armband|kolczyki|yüzük|kolye|küpe|خاتم|سلسلة|حلق|серьги|项链|耳环"),
    ("cannabis", "CBD {}|THC {}|weed {}|cannabis {}|marijuana {}|{} with THC|{} au CBD|CBD-{}|{} de CBD|{} al CBD", "oil|gummies|cream|capsules|tea|drops|cookies|brownies|chocolate|edibles|huile|bonbons|infusion|Öl|Tropfen|aceite|gominolas|olio|caramelle|óleo"),
    ("?battery", "cordless {}|rechargeable {}|wireless {}|electric {}|USB {}|bluetooth {}|{} électrique|{} sans fil|{} rechargeable|elektrische {}|{} eléctrico|{} elettrico|{} elétrico|elektryczna {}|şarjlı {}|{} كهربائي|электрическая {}|电动{}|電動{}", "toothbrush|shaver|razor|drill|screwdriver|lamp|fan|speaker|headphones|keyboard|mouse|hair clipper|torch|massager|brosse à dents|rasoir|tondeuse|ventilateur|Zahnbürste|Lampe|cepillo|ventilador|spazzolino|barbeador|szczoteczka|fırça|مشط|щетка|牙刷|歯ブラシ"),
    ("-", "empty {}|{} (empty)|{} vide|leere {}|{} vacía|{} vuota|{} vazia|lege {}|pusta {}|boş {}|{} فارغة|пустая {}|空{}|空の{}", "wine bottle|beer bottle|jam jar|cigarette packet|biscuit tin|chocolate box|pill box|lunch box|cool box|bouteille|boîte|gourde|Flasche|Dose|Brotdose|botella|caja|bottiglia|scatola|garrafa|caixa|fles|doos|butelka|puszka|şişe|kutu|زجاجة|علبة|бутылка|коробка|瓶子|盒子|ボトル|箱"),
]  # fmt: skip

# A few that the patterns would get wrong.
NOT_ORDINARY = re.compile(
    r"^(gold|silver|pearl|jade|coral|ivory|amber|emerald) (ribbon|wool)$|^(plastic|inflatable) (flower|rose) |(cannabis|cedar wood|sandalwood) (soap|oil)"
    r"|^(tea|coffee|milk|champagne|whisky|gin|wine|water|juice) (jug|glass)es? full|^toy (gun|pistol)|vin d|fruit dish|(meat|cheese|rice|vegetable|fish|egg|pasta|noodle) dish|(egg|cheese|salad|fruit|vegetable|sushi) (tray|bowl)$",
    re.I,
)


def patterns():
    """Names put together from the lists above."""
    for frames, words in NAMED_AFTER.values():
        for frame in frames.split("|"):
            for word in words.split("|"):
                name = frame.format(word)
                if not NOT_ORDINARY.search(name):
                    yield name, set()
    for traits, frames, things in MADE:
        latin = re.compile(r"^[\x00-\u024f]+$")
        for frame in frames.split("|"):
            for thing in things.split("|"):
                # A frame and a thing in different scripts are no name.
                if bool(latin.match(frame)) == bool(latin.match(thing)):
                    yield frame.format(thing), set() if traits == "-" else set(traits.split(","))


def dataset(held_out=frozenset()):
    """[(folded name, its traits, how much it counts)]. Names in held_out are
    taken from our own lists, which the same hand wrote, and left in the
    sources'. A trait with a "?" is one that may be there or not."""
    found = collections.defaultdict(set)
    weight = {}

    def add(name, traits, importance):
        text = " ".join(fold(name).split())
        if len(text) < 2 or len(text) > 60 or not _word.search(text):
            return
        found[text] |= set(traits)
        weight[text] = max(weight.get(text, 0), importance)

    for name, _, traits in wikidata():
        add(re.sub(r"\s*\(.*?\)", "", name), traits, 1.0)
    for source, importance in ((openfda(), 0.4), (bdpm(), 0.6), (usda(), 0.4), (iowa(), 0.5)):
        for name, traits in source:
            add(name, traits, importance)
    ours = {}
    for source in (keyword_lists(), own_words()):
        for name, traits in source:
            ours.setdefault(fold(name).strip(), set()).update(() if traits == "-" else traits.split(","))
    dropped = [text for text in held_out if ours.pop(text, None) is not None]
    made = {}
    for name, traits in patterns():
        text = fold(name).strip()
        if text not in ours and text not in held_out:
            made.setdefault(text, traits)
    for text, traits in made.items():
        found[text], weight[text] = traits, 0.5
    # Our own word on a thing beats the sources'.
    for text, traits in ours.items():
        found[text] = traits
        weight[text] = OURS
    # "A thing" and "perhaps a thing" is the thing.
    rows = [(text, sorted(t for t in traits if t[0] != "?" or t[1:] not in traits), weight[text]) for text, traits in sorted(found.items())]
    print(f"{len(rows)} names, {len(ours)} of them our own and {len(made)} from patterns; {len(dropped)} evaluation names taken out of ours", file=sys.stderr)
    return rows


# How names are written on a list: with an amount, a size, a word of what it is.
FRAMES = {
    "medicine": ["{} 500mg", "{} 20 mg", "{} 10mg x 28", "{} tablets", "{} 100 mg comprimés", "{} Tabletten", "{} pastillas", "{} compresse", "{} hap", "box of {}", "boîte de {}", "my {}", "{} x2", "mum's {}", "{} (prescription)", "ordonnance {}", "2 boxes of {}", "{} syrup", "{} حبوب", "таблетки {}", "{} 5ml"],
    "drink": ["{} 70cl", "{} 750ml", "{} 0.7L", "{} 40%", "bottle of {}", "bouteille de {}", "bouteilles de {}", "Flasche {}", "botella de {}", "bottiglia di {}", "garrafa de {}", "fles {}", "butelka {}", "şişe {}", "2x {}", "{} 1L", "{} 6 pack", "6 x {} 330ml", "{} duty free", "{} for dad", "زجاجة {}", "бутылка {}", "{} 500ml", "2 bottles {}"],
    "smoke": ["{} carton", "carton of {}", "pack of {}", "paquet de {}", "2 packs {}", "cartouche {}", "{} x200", "Stange {}", "cartón de {}", "stecca di {}", "{} 20", "{} duty free", "box of {}", "2 {}", "علبة {}", "пачка {}", "{} for uncle"],
    "food": ["{} 500g", "{} 200 g", "pack of {}", "homemade {}", "{} 1kg", "paquet de {}", "some {}", "fresh {}", "bag of {}", "boîte de {}", "{} from home", "{} for grandma", "jar of {}", "pot de {}", "Packung {}", "paquete de {}", "pacco di {}", "pacote de {}", "2x {}", "{} maison", "tin of {}", "{} vacuum packed", "{} sous vide", "كيلو {}", "пакет {}", "ev yapımı {}", "leftover {}"],
    "other": ["{} x2", "2 {}", "my {}", "new {}", "small {}", "big {}", "{} for mum", "{} (gift)", "{} for the kids", "un {}", "une {}", "ein {}", "una {}", "um {}", "een {}", "blue {}", "black {}", "red {}", "{} set", "{} size M", "mon {}", "mes {}", "mein {}", "mi {}", "mis {}", "{} pour maman", "{} + spare", "3 pairs of {}", "{} travel size", "spare {}", "dad's {}", "{} noir", "{} rouge", "{} negro", "{} nero", "{} schwarz", "{} جديد"],
}  # fmt: skip


def frame_kind(traits):
    text = " ".join(traits)
    if "med" in text:
        return "medicine"
    if re.search("beer|wine|spirits|cider|alcohol", text):
        return "drink"
    if re.search("cig|tobacco|vape|nicotine", text):
        return "smoke"
    if re.search("food|meat|dairy|fish|egg|honey|fruit", text):
        return "food"
    return "other"


def held_out():
    """The names to measure with, folded."""
    return {fold(name).strip() for file in ("eval.tsv", "eval/dev.tsv", "eval/test.tsv") for name, _ in lines(HERE / file)}


def main():
    BUILD.mkdir(exist_ok=True)
    out = [",".join(TRAITS)]
    for text, traits, weight in dataset(held_out()):
        sure = sorted(implied(t for t in traits if t[0] != "?"))
        out.append("\t".join((text, ",".join(sure + [t for t in traits if t[0] == "?" and t[1:] not in sure]) or "-", str(weight), frame_kind(traits))))
    (BUILD / "names.tsv").write_text("\n".join(out) + "\n", encoding="utf-8")
    print(f"Wrote {BUILD / 'names.tsv'}")


if __name__ == "__main__":
    main()
