#!/usr/bin/env python3
"""Trains the photo recogniser the app ships. Runs on a GPU, after collect.py
and look.py.

    python3 train.py --work work --minutes 70

EfficientNetV2-B1, begun from ImageNet's weights (Apache 2.0) and trained on
what look.py says each photo shows. Its weights are rounded to 8 bits, and it is
written as work/things.tflite, with the names it can say inside, as the app
reads them (mobile/lib/features/snap_to_add/recognizer.dart).

Prints how often its first name, and any of its first four, is one people gave
the photo, on photos of the dataset's test and validation parts; and the same
for the model the app has now, on the things that one can name.
"""

import argparse
import concurrent.futures
import io
import math
import os
import pathlib
import time
import zipfile

import keras
import numpy as np
import tensorflow as tf

from collect import SIDE, things

SIZE = 240
BATCH = 96
NAMES = [name for name, _, _ in things()]
NONE = "nothing"
TOP = 2.5e-4  # The learning rate at its highest.
HEAD_STEPS = 800


def rows_of(work, part):
    rows = [line.split("\t") for line in (work / f"{part}.tsv").read_text(encoding="utf-8").splitlines()]
    files = np.array([str(work / part / f"{row[0]}.jpg") for row in rows])
    said = [[NAMES.index(name) if name else len(NAMES) for name in row[1].split("|")] for row in rows]
    return files, said, np.load(work / f"{part}_scores.npy").astype(np.float32)


def opened(file):
    photo = tf.io.decode_jpeg(tf.io.read_file(file), channels=3)
    photo.set_shape((None, None, 3))
    return photo


@tf.function
def as_seen(photos):
    """Photos as other travellers might have taken them. On the GPU: Colab's
    two processor cores have their hands full with opening the files."""
    count = tf.shape(photos)[0]

    def some(low, high):
        return tf.random.uniform([count], low, high)

    def each(values):
        return tf.reshape(values, (-1, 1, 1, 1))

    def often(share, changed, photos):
        return tf.where(each(some(0, 1) < share), changed, photos)

    part, narrow, upright = some(0.62, 1), some(0.85, 1), some(0, 1) < 0.5
    high, wide = tf.where(upright, part, part * narrow), tf.where(upright, part * narrow, part)
    top, left = some(0, 1) * (1 - high), some(0, 1) * (1 - wide)
    boxes = tf.stack([top, left, top + high, left + wide], 1)
    photos = tf.image.crop_and_resize(tf.cast(photos, tf.float32) / 255, boxes, tf.range(count), (SIZE, SIZE))
    photos = often(0.5, tf.reverse(photos, [2]), photos)
    # Things lie on a bed any way round.
    turn = some(0, 1)
    for k in (1, 2, 3):
        photos = tf.where(each((turn >= 0.35 * (k - 1) / 3) & (turn < 0.35 * k / 3)), tf.image.rot90(photos, k), photos)
    photos += each(some(-0.2, 0.2))
    mean = tf.reduce_mean(photos, (1, 2), keepdims=True)
    photos = mean + (photos - mean) * each(some(0.7, 1.35))
    grey = tf.reduce_sum(photos * (0.299, 0.587, 0.114), 3, keepdims=True)
    photos = grey + (photos - grey) * each(some(0.6, 1.4))
    photos = tf.image.random_hue(photos, 0.03)
    photos = often(0.15, tf.image.resize(tf.image.resize(photos, (72, 72)), (SIZE, SIZE)), photos)
    photos = often(0.25, photos + tf.random.normal(tf.shape(photos), stddev=0.04), photos)
    return tf.clip_by_value(photos, 0, 1) * 255


def plain(file):
    return tf.image.resize(opened(file), (SIZE, SIZE), antialias=True)


def figures(scores, said):
    order = np.argsort(-scores, axis=1)
    first = np.mean([order[i, 0] in may for i, may in enumerate(said)])
    four = np.mean([bool(set(order[i, :4]) & set(may)) for i, may in enumerate(said)])
    return f"first name right {first:.1%}, among the first four {four:.1%}"


def by_thing(scores, said):
    """The same, each thing counting alike however many photos it has."""
    order = np.argsort(-scores, axis=1)
    groups = {}
    for i, may in enumerate(said):
        for name in may:
            groups.setdefault(name, []).append((order[i, 0] in may, bool(set(order[i, :4]) & set(may))))
    means = np.array([np.mean(rows, axis=0) for name, rows in groups.items() if name < len(NAMES) and len(rows) >= 5])
    return f"each thing alike: first {means[:, 0].mean():.1%}, first four {means[:, 1].mean():.1%} ({len(means)} things)"


def run(model, files):
    """The scores of a TensorFlow Lite model, as the app gets them."""

    def some(files):
        interpreter = tf.lite.Interpreter(model_content=model, num_threads=2)
        interpreter.allocate_tensors()
        into, out = interpreter.get_input_details()[0], interpreter.get_output_details()[0]
        size = into["shape"][1]
        scores = []
        for file in files:
            photo = tf.image.resize(opened(file), (size, size), antialias=True).numpy()
            photo = np.clip(np.round(photo), 0, 255).astype(np.uint8) if into["dtype"] == np.uint8 else (photo - 127.5) / 127.5
            interpreter.set_tensor(into["index"], photo[None])
            interpreter.invoke()
            score = interpreter.get_tensor(out["index"])[0].astype(np.float32)
            scale, zero = out["quantization"]
            scores.append((score - zero) * scale if scale else score)
        return np.stack(scores)

    parts = max(1, min(len(files), len(os.sched_getaffinity(0)) // 2))
    with concurrent.futures.ThreadPoolExecutor(parts) as pool:
        return np.concatenate(list(pool.map(some, np.array_split(files, parts))))


def before(model, files, said):
    """How the model the app has does, on the photos of things it can name."""
    names = [*NAMES, NONE]
    with zipfile.ZipFile(io.BytesIO(model)) as inside:
        theirs = inside.read("labels_without_background.txt").decode().splitlines()
    to = {at: names.index(name) for at, name in enumerate(theirs) if name in names}
    can = set(to.values())
    some = [i for i, may in enumerate(said) if set(may) & can]
    raw = run(model, files[some])
    scores = np.zeros((len(some), len(names)), np.float32)
    for at, name in to.items():
        scores[:, name] = raw[:, at]
    return some, scores


def main():
    options = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    options.add_argument("--work", type=pathlib.Path, default=pathlib.Path("work"))
    options.add_argument("--minutes", type=float, default=70)
    options.add_argument("--before", type=pathlib.Path, help="the model the app has now, to compare with")
    options.add_argument("--only-export", action="store_true", help="make the app's file from work/things.weights.h5")
    args = options.parse_args()
    test, test_said, looked = rows_of(args.work, "test")
    if not args.only_export:
        learn(args, test, test_said, looked)
    export(args, test, test_said)


def learn(args, test, test_said, looked):
    keras.mixed_precision.set_global_policy("mixed_float16")
    files, said, target = rows_of(args.work, "train")
    # A photo whose class the large model can't see in it teaches nothing.
    sure = np.array([target[i, may].sum() for i, may in enumerate(said)]) > 0.5
    files, target = files[sure], target[sure]
    print(f"{len(files)} photos to learn from, {len(sure) - len(files)} left out; {len(test)} to measure with", flush=True)
    print("the large model:", figures(looked, test_said), "|", by_thing(looked, test_said), flush=True)

    # Things with few photos are shown more often than their share.
    share = target.sum(0) + 1
    chance = (target / np.sqrt(share)).sum(1)
    chance /= chance.sum()

    rng = np.random.default_rng(7)

    def drawn():
        while True:
            some = rng.choice(len(files), BATCH, p=chance)
            yield files[some], target[some]

    def ready(file, target):
        photo = tf.io.decode_jpeg(tf.io.read_file(file), channels=3, dct_method="INTEGER_FAST")
        return tf.ensure_shape(photo, (SIDE, SIDE, 3)), target

    data = tf.data.Dataset.from_generator(drawn, output_signature=(tf.TensorSpec([BATCH], tf.string), tf.TensorSpec([BATCH, len(NAMES) + 1])))
    data = iter(data.unbatch().map(ready, tf.data.AUTOTUNE, deterministic=False).batch(BATCH, drop_remainder=True).prefetch(4))

    tests = tf.data.Dataset.from_tensor_slices(test).map(plain, tf.data.AUTOTUNE).batch(128).prefetch(2)

    start = time.time()
    # Kept as it goes, for a run that is cut short; the file's name says how
    # many minutes it has learnt for, and of how many.
    kept = sorted(args.work.glob("photo_model_*.keras"))
    if kept:
        learnt = float(kept[-1].stem.split("_")[2])
        model = keras.models.load_model(kept[-1])
        print(f"goes on after {learnt:.0f} of {args.minutes:.0f} min", flush=True)
    else:
        body = keras.applications.EfficientNetV2B1(include_top=False, weights="imagenet", input_shape=(SIZE, SIZE, 3), pooling="avg")
        into = keras.Input((SIZE, SIZE, 3))
        x = body(into)
        x = keras.layers.Dropout(0.25)(x)
        out = keras.layers.Dense(len(NAMES) + 1, activation="softmax", dtype="float32")(x)
        model = keras.Model(into, out)
        body.trainable = False
        model.compile(keras.optimizers.Adam(2e-3), "categorical_crossentropy")
        for _ in range(HEAD_STEPS):
            photos, goal = next(data)
            loss = model.train_on_batch(as_seen(photos), goal)
        print(f"its last layer learnt first, {(time.time() - start) / 60:.0f} min, loss {loss:.3f}", flush=True)
        body.trainable = True
        # The running means of its layers are kept: small batches would blur them.
        for layer in body.layers:
            if isinstance(layer, keras.layers.BatchNormalization):
                layer.trainable = False
        model.compile(
            keras.optimizers.AdamW(1e-6, weight_decay=0.02, use_ema=True, ema_momentum=0.9995, clipnorm=1.0), keras.losses.CategoricalCrossentropy(label_smoothing=0.05)
        )
        learnt = 0.0
    # By the clock, however fast the machine is.
    saved, steps = learnt, 0
    while learnt < args.minutes:
        step_start = time.time()
        done = learnt / args.minutes
        model.optimizer.learning_rate = TOP * min(1, done / 0.04 + 0.004) * (0.01 + 0.99 * 0.5 * (1 + math.cos(math.pi * done)))
        photos, goal = next(data)
        loss = model.train_on_batch(as_seen(photos), goal)
        steps += 1
        learnt += (time.time() - step_start) / 60
        if learnt - saved >= args.minutes / 7:
            print(f"{learnt:.0f} min, {steps} steps, loss {loss:.3f}:", figures(model.predict(tests, verbose=0), test_said), flush=True)
            model.reset_metrics()
            model.save(args.work / "part.keras")
            (args.work / "part.keras").replace(args.work / f"photo_model_{learnt:06.2f}_{args.minutes:.0f}.keras")
            for old in sorted(args.work.glob("photo_model_*.keras"))[:-1]:
                old.unlink()
            saved = learnt
    model.optimizer.finalize_variable_values(model.trainable_variables)
    scores = model.predict(tests, verbose=0)
    print("trained:", figures(scores, test_said), "|", by_thing(scores, test_said), flush=True)
    model.save_weights(args.work / "things.weights.h5")


def export(args, test, test_said):
    """The network for the app: weights in 8 bits, the sums in floats. With the
    sums in 8 bits too, the first name was right two times in a hundred less."""
    keras.mixed_precision.set_global_policy("float32")
    body = keras.applications.EfficientNetV2B1(include_top=False, weights=None, input_shape=(SIZE, SIZE, 3), pooling="avg")
    into = keras.Input((SIZE, SIZE, 3), batch_size=1)
    whole = keras.Model(into, keras.layers.Dense(len(NAMES) + 1, activation="softmax")(keras.layers.Dropout(0.25)(body(into, training=False))))
    whole.load_weights(args.work / "things.weights.h5")
    # The app gives it -1 to 1 (recognizer.dart).
    seen = keras.Input((SIZE, SIZE, 3), batch_size=1)
    converter = tf.lite.TFLiteConverter.from_keras_model(keras.Model(seen, whole(keras.layers.Rescaling(127.5, 127.5)(seen))))
    converter.optimizations = [tf.lite.Optimize.DEFAULT]
    # iPhones get TensorFlow Lite 2.12, which can't open the newer form.
    converter._experimental_disable_per_channel_quantization_for_dense_layers = True
    small = converter.convert()
    scores = run(small, test)
    print(f"for the app, {len(small) / 1e6:.1f} MB:", figures(scores, test_said), "|", by_thing(scores, test_said), flush=True)
    np.save(args.work / "test_small.npy", scores)

    if args.before:
        some, theirs = before(args.before.read_bytes(), test, test_said)
        said = [test_said[i] for i in some]
        print(f"on the {len(some)} photos of things the present model can name:")
        print("  the present model:", figures(theirs, said), "|", by_thing(theirs, said))
        print("  this one:         ", figures(scores[some], said), "|", by_thing(scores[some], said), flush=True)

    # The names go in a zip after the model, as TensorFlow Lite's metadata does.
    names = io.BytesIO(small)
    with zipfile.ZipFile(names, "a", zipfile.ZIP_STORED) as inside:
        inside.writestr("labels_without_background.txt", "\n".join([*NAMES, NONE]) + "\n")
    (args.work / "things.tflite").write_bytes(names.getvalue())
    order = np.argsort(-scores, axis=1)
    wrong = {}
    for i, may in enumerate(test_said):
        if order[i, 0] not in may:
            pair = (NAMES[may[0]] if may[0] < len(NAMES) else NONE, [*NAMES, NONE][order[i, 0]])
            wrong[pair] = wrong.get(pair, 0) + 1
    print("often mistaken:", sorted(wrong.items(), key=lambda row: -row[1])[:40], flush=True)


if __name__ == "__main__":
    main()
