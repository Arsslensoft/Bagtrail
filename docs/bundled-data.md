# Bundled data

The app looks nothing up online. What it needs to know ships inside it, made
by the scripts below from public sources, and ages until the next release.
Run them before a release, from `mobile/`, and look at the difference.

| File in `mobile/assets` | What it is | Made by | Source and terms |
|---|---|---|---|
| `airports.txt` | Airports: code, country, position, city, name | `tool/airports.py` | [OurAirports](https://ourairports.com/data/), public domain |
| `climate.txt` | Usual low, high and rain at each airport, by month, 2001 to 2025 | `tool/climate.py` | [NASA POWER](https://power.larc.nasa.gov/), free to use; NASA asks to be credited |
| `rates.json` | Exchange rates of one day, shown with their date | `tool/rates.py` | European Central Bank reference rates, free to reuse with the source named |
| `barcodes.txt` | Names of about 57,500 products by barcode | `tool/barcodes.py` | [Open Food Facts](https://world.openfoodfacts.org) and [Open Beauty Facts](https://world.openbeautyfacts.org), under the [Open Database License](https://opendatacommons.org/licenses/odbl/1-0/) |
| `customs/*.json` | Duty-free limits and restrictions of 15 regions | By hand: [`customs-rules.md`](customs-rules.md) | Government pages, named in each file |
| `models/items.bin` | Reads what an item is from its name | [`ml/`](../ml/) | Trained on Wikidata (CC0), openFDA (public domain), the [French public medicines database](https://base-donnees-publique.medicaments.gouv.fr) as updated on 30 November 2026 ([Etalab open licence 2.0](https://www.etalab.gouv.fr/licence-ouverte-open-licence/)), the USDA's [branded foods](https://fdc.nal.usda.gov/) of 29 October 2026 (CC0), the [Iowa Liquor Products](https://data.iowa.gov/) list of the State of Iowa ([CC BY 4.0](https://creativecommons.org/licenses/by/4.0/)) and our own lists. More names were written by Qwen3 (Apache 2.0), and BGE-M3 and multilingual E5 (both MIT) taught it |
| `models/things.tflite` | Names the thing in a photo | [`ml/photos/`](../ml/photos/) | Trained on photos of [Open Images V7](https://storage.googleapis.com/openimages/web/index.html): its labels are Google's ([CC BY 4.0](https://creativecommons.org/licenses/by/4.0/)), and it lists the photos as [CC BY 2.0](https://creativecommons.org/licenses/by/2.0/). None of them is in the app. It began from EfficientNetV2's ImageNet weights, and SigLIP 2 taught it (both Apache 2.0) |

## The barcode list's licence

The Open Database License asks three things of us: to credit the source,
which the app does under any item it named from the list; to keep the list
open; and to offer changed versions under the same licence. `barcodes.txt` is
such a version. Anyone may take it from this repository or from the app and
use it under the same terms. It stays a file of its own, and the item model
isn't trained on it, so the licence covers the list and nothing else.

## How old it may get

- **Customs rules:** a test fails 180 days after a file was last checked.
- **Rates:** the app shows their date beside every converted amount. They
  matter for value limits, so refresh them with every release.
- **Airports, barcodes, climate:** once or twice a year is enough. An unknown
  barcode asks for a name, which the phone then remembers.
