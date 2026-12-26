# The two models

Both run on the phone, with no network.

- **The item model** reads what a thing is from its name: that "Leberwurst" is meat, and "Xanor" a controlled medicine. The customs check has to know before it can look up a rule.
- **The photo model** names the thing in a photo, for adding an item with the camera. It lives in [`photos/`](photos/).

Neither says what customs allow. That comes from the rule files in `mobile/assets/customs/`, which people check.

## How the item model and the keywords work together

The keyword rules in `mobile/lib/features/customs/keywords.dart` know words. The model knows more words, and what words mean together. So:

- What the model is sure of is added to what the keywords find.
- What the model is sure a thing is not is taken away: "coffee grinder" is no food, although "coffee" is.
- A controlled medicine, cannabis, a weapon, a blade, pepper spray or a radar detector that the keywords find always stays. Missing one of those costs a traveller the most.

`mobile/lib/features/customs/item_reader.dart` does this. The model itself is plain Dart (`item_model.dart`), with no machine-learning library: word pieces from a table, two small transformer layers, and a score for each trait in `traits.dart`.

## Files

| File | What it is |
| --- | --- |
| `gather.py` | Downloads the public names into `cache/`. It can be stopped and started again. |
| `words.tsv`, `words_more.tsv` | Our own names, in many languages, with ordinary things that look like something else. |
| `names.py` | Puts all names together with their labels, in `build/names.tsv`. |
| `generate.py` | On a GPU: has a language model write more names, then read them again without knowing what was asked. |
| `train.py` | On a GPU: teaches two large models, then the small one from them. |
| `measure.py` | Says how well it does, writes the file the app reads, and puts it in the app. |
| `reader.py` | The model as the app runs it, and its file format. |
| `photos/things.tsv` | The 286 things the photo model can name, and the Open Images classes that show them. |
| `photos/collect.py` | Collects photos of them that people have labelled. |
| `photos/look.py` | On a GPU: has a large model say what each photo shows. |
| `photos/train.py` | On a GPU: teaches the photo model from that, compares it with the one in the app, and writes the file the app reads. |
| `colab.sh` | Runs all of the GPU work on a Colab T4. |
| `eval.tsv`, `eval/dev.tsv` | Names to tune with. |
| `eval/test.tsv` | Names for the final figures. Nobody who works on the lists should read it. |

`cache/` and `build/` are not in git.

## Training

It needs Python 3 with numpy, Dart, and Google's `colab` command, signed in.

```sh
python3 ml/gather.py
ml/colab.sh start    # a T4 of its own
ml/colab.sh mind     # leave this running: it saves, and starts again if Colab cuts it off
ml/colab.sh stop
python3 ml/measure.py ml/build/run/student.npz   # on the dev names
python3 ml/measure.py --final                # on the test names, once
python3 ml/measure.py --ship
tail ml/build/run/photos.log                 # the photo model against the app's
cp ml/build/run/things.tflite mobile/assets/models/
cd mobile && flutter test test/features/customs test/features/snap_to_add
```

Without a GPU, `python3 ml/train.py --labels-only --batch 512 --student-minutes 90` trains the small model from the labels alone, on four cores. It is less accurate.

Look at three things before shipping:

- **`rules and model` against `keyword rules alone`.** The names are hard ones on purpose. The difference is what counts.
- **`false alarms`.** The share of ordinary things, such as a beer mug, that get a trait. A wrong warning costs more trust than a missed one saves.
- **The names it lists as missed or extra.** Fix a wrong label, or add a kind of thing to `words_more.tsv`. Never add the name itself: that only makes the figures look better. `names.py` takes evaluation names out of our lists for that reason.

Each report comes twice: for all names, and for those the model never trained on. The public lists have about a third of the evaluation names, and the app should know those, so they stay in the training. Quote the second figures.

`measure.py` also counts the right keywords that the model overrules. That should be next to none.

Tune on dev only. Each look at the test names makes them worth less.

## How good they are

On the 875 test names it never trained on, 551 of them with a trait. The names are hard on purpose: misspelt, in many languages, or ordinary things that look like something else.

| | Keywords alone | The model before | This model |
| --- | --- | --- | --- |
| Things with a trait that are noticed | 34.5% | 85.5% | 90.7% |
| Traits found | 35.2% | 84.8% | 90.0% |
| Traits said that are right | 74.8% | 88.9% | 89.5% |
| Ordinary things that get a trait | 13.3% | 9.9% | 10.8% |

"This model" and "the model before" are each with the keywords, as in the app. The one before learned from the labels alone, on a CPU; this one also from the names Qwen3 wrote and from the two large teachers, on a T4. It misses a third fewer things, for one more false alarm in a hundred ordinary names. About one thing in eleven that customs ask about still goes unnoticed, and the app must not promise more.

## How good the photo model is

It was measured on photos of Open Images' test and validation parts, which it never trained on. A name counts as right when people gave it to that photo. The app offers the first four.

| | First name right | One of the first four right |
| --- | --- | --- |
| The model before, on the 8,936 photos of things it could name | 55.0% | 77.6% |
| This model, on the same photos | 65.4% | 85.7% |
| This model, on all 19,987 photos and 286 things | 61.4% | 81.2% |

The model before was EfficientNet-Lite0, which names 1,000 things from ImageNet, 150 of them ever packed. This one is EfficientNetV2-B1, trained for 70 minutes on a T4 on 78,460 photos.

- **It mixes up things that look alike:** tea and coffee, a swimsuit and a bikini, sandals and high heels, cash and coins. So the traveller always picks the name.
- **The photos are not travellers' own.** They come from Flickr, and nobody took them to pack a bag. How it does on a phone is still to be tried.
- **Photos prepared by the app's own code do as well** as those prepared by the training's: 60.4% against 60.0% on 500 of them.
- **It opens in TensorFlow Lite 2.12,** the oldest the app meets, on iPhones, and gives the same first name there for 99% of 202 photos.

## Where the names and photos come from

The names: Wikidata (CC0), the US National Drug Code directory from openFDA (public domain), the French public medicines database (Etalab open licence 2.0), the USDA's branded foods (CC0), Iowa's list of spirits (CC BY 4.0) and our own lists. Open Food Facts is left out: its licence could reach the trained weights. The large models that write, read and teach are Qwen3 (Apache 2.0), BGE-M3 and multilingual E5 (both MIT).

The photos: Open Images V7, whose labels are Google's (CC BY 4.0) and whose photos are listed as CC BY 2.0. The model began from EfficientNetV2's ImageNet weights, and SigLIP 2 said what each photo shows (both Apache 2.0).

See [docs/bundled-data.md](../docs/bundled-data.md).
