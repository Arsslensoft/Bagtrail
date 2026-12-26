#!/usr/bin/env python3
"""Collects photos of things people pack, from Open Images V7.

    python3 collect.py --work work --most 900

For each thing in things.tsv: photos that people checked show one of its
classes, cut to the thing where its box is known, as a traveller's photo
would be. Photos for training come from the dataset's train part, those to
measure with from its test and validation parts, which share no photo with it.

Writes work/{train,test}/NNN.jpg shards and work/{train,test}.tsv: the file,
the things its class may be, and whether it was cut to a box. The photos stay
on the machine that trains, and none is shipped.

The annotations are Google's, CC BY 4.0; the photos are listed as CC BY 2.0.
"""

import argparse
import collections
import concurrent.futures
import csv
import io
import pathlib
import random
import urllib.request

from PIL import Image, ImageFile

ImageFile.LOAD_TRUNCATED_IMAGES = True
HERE = pathlib.Path(__file__).resolve().parent
LISTS = "https://storage.googleapis.com/openimages/"
FILES = {
    "classes.csv": "v7/oidv7-class-descriptions.csv",
    "train_boxes.csv": "v6/oidv6-train-annotations-bbox.csv",
    "validation_boxes.csv": "v5/validation-annotations-bbox.csv",
    "test_boxes.csv": "v5/test-annotations-bbox.csv",
    "train_labels.csv": "v7/oidv7-train-annotations-human-imagelabels.csv",
    "validation_labels.csv": "v7/oidv7-val-annotations-human-imagelabels.csv",
    "test_labels.csv": "v7/oidv7-test-annotations-human-imagelabels.csv",
}
PHOTO = "https://open-images-dataset.s3.amazonaws.com/{part}/{id}.jpg"
AGENT = {"User-Agent": "photo-list-builder/1.0"}
SIDE = 320  # What a photo is kept at; training cuts 224 to 288 out of it.
# Ordinary scenes, so that a photo of no thing at all is no thing.
NOTHING = [
    "Person", "Human face", "Dog", "Cat", "Bird", "Tree", "Car", "Building", "House", "Sky", "Beach", "Mountain", "Street", "Room", "Bed", "Table", "Floor", "Couch",
    "Chair", "Kitchen", "Bathroom", "Airport", "Train", "Bus", "Boat", "Food", "Horse", "Window", "Door", "Wall", "Computer monitor", "Television", "Sink", "Bathtub",
]  # fmt: skip


def things():
    for line in (HERE / "things.tsv").read_text(encoding="utf-8").splitlines():
        if line and line[0] != "#":
            name, classes, looks = line.split("\t")
            yield name, classes.split("|"), looks.split("|")


def fetch(url, timeout=60):
    for _ in range(3):
        try:
            with urllib.request.urlopen(urllib.request.Request(url, headers=AGENT), timeout=timeout) as answer:
                return answer.read()
        except OSError:
            continue
    return None


def download(path, url):
    if path.exists():
        return
    part = path.with_suffix(".part")
    with urllib.request.urlopen(urllib.request.Request(url, headers=AGENT), timeout=120) as answer, part.open("wb") as file:
        while block := answer.read(1 << 22):
            file.write(block)
    part.rename(path)
    print(path.name, path.stat().st_size >> 20, "MB", flush=True)


def candidates(work, part, wanted):
    """{class: [(photo, box or None)]} of a part of the dataset."""
    found, boxed = collections.defaultdict(list), set()
    with (work / f"{part}_boxes.csv").open(encoding="utf-8") as file:
        rows = csv.reader(file)
        at = {name: i for i, name in enumerate(next(rows))}
        photo, label, group, inside, drawing = (at[k] for k in ("ImageID", "LabelName", "IsGroupOf", "IsInside", "IsDepiction"))
        left, right, top, bottom = (at[k] for k in ("XMin", "XMax", "YMin", "YMax"))
        for row in rows:
            if row[label] in wanted and row[inside] != "1" and row[drawing] != "1":
                box = tuple(float(row[i]) for i in (left, top, right, bottom))
                # Too small a thing is a blur once cut out.
                if (box[2] - box[0]) * (box[3] - box[1]) >= (0.04 if row[group] != "1" else 0.2):
                    found[row[label]].append((row[photo], box))
                boxed.add((row[photo], row[label]))
    with (work / f"{part}_labels.csv").open(encoding="utf-8") as file:
        rows = csv.reader(file)
        at = {name: i for i, name in enumerate(next(rows))}
        photo, label, sure = at["ImageID"], at["LabelName"], at["Confidence"]
        for row in rows:
            if row[label] in wanted and float(row[sure]) == 1 and (row[photo], row[label]) not in boxed:
                found[row[label]].append((row[photo], None))
    return found


def choose(found, groups, most, pick):
    """Up to most photos for each thing, boxed ones first, from all of its classes."""
    chosen = {}
    for name, ids in groups:
        lists = []
        for i in ids:
            some = found.get(i, [])[:]
            pick.shuffle(some)
            some.sort(key=lambda row: row[1] is None)
            lists.append(some)
        count = 0
        for turn in range(max(map(len, lists), default=0)):
            for i, some in zip(ids, lists):
                if turn < len(some) and count < most:
                    if some[turn] not in chosen:
                        count += 1
                    chosen.setdefault(some[turn], set()).add(i)
        print(f"  {name}: {count}", flush=True)
    return chosen


def cut(data, box, pick):
    photo = Image.open(io.BytesIO(data))
    photo.draft("RGB", (SIDE * 2, SIDE * 2)) if box is None else None
    photo = photo.convert("RGB")
    if box:
        wide, high = photo.size
        left, top, right, bottom = box[0] * wide, box[1] * high, box[2] * wide, box[3] * high
        # A square around the thing, with some of what is about it.
        side = max(right - left, bottom - top) * pick.uniform(1.1, 1.6)
        across, down = (left + right) / 2 + pick.uniform(-0.05, 0.05) * side, (top + bottom) / 2 + pick.uniform(-0.05, 0.05) * side
        side = min(side, max(wide, high))
        area = [across - side / 2, down - side / 2, across + side / 2, down + side / 2]
        area = [max(0, area[0]), max(0, area[1]), min(wide, area[2]), min(high, area[3])]
        photo = photo.crop(tuple(int(v) for v in area))
    if min(photo.size) < 64:
        return None
    # The middle square, as the app takes it.
    side = min(photo.size)
    left, top = (photo.size[0] - side) // 2, (photo.size[1] - side) // 2
    if not box:
        photo = photo.crop((left, top, left + side, top + side))
    photo = photo.resize((SIDE, SIDE), Image.Resampling.BICUBIC if box is None or side < SIDE else Image.Resampling.LANCZOS)
    out = io.BytesIO()
    photo.save(out, "JPEG", quality=88)
    return out.getvalue()


def take(job):
    number, part, photo, box = job
    data = fetch(PHOTO.format(part=part, id=photo), 30)
    try:
        return number, data and cut(data, box, random.Random(number))
    except (OSError, ValueError):
        return number, None


def main():
    options = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    options.add_argument("--work", type=pathlib.Path, default=pathlib.Path("work"))
    options.add_argument("--most", type=int, default=900, help="photos for each thing")
    options.add_argument("--threads", type=int, default=48)
    args = options.parse_args()
    args.work.mkdir(exist_ok=True)
    with concurrent.futures.ThreadPoolExecutor(4) as pool:
        list(pool.map(lambda item: download(args.work / item[0], LISTS + item[1]), FILES.items()))
    with (args.work / "classes.csv").open(encoding="utf-8") as file:
        ids = {}
        for label, name in list(csv.reader(file))[1:]:
            ids.setdefault(name.lower(), []).append(label)
    listed = list(things())
    groups = [(name, [i for c in classes for i in ids[c.lower()]]) for name, classes, _ in listed]
    groups.append(("", [i for c in NOTHING for i in ids[c.lower()]]))
    names = collections.defaultdict(list)
    for name, some in groups:
        for i in some:
            names[i].append(name)
    pick = random.Random(7)
    for part, sources, most in (("test", ("test", "validation"), 60), ("train", ("train",), args.most)):
        jobs = []
        for source in sources:
            print(source, flush=True)
            for (photo, box), classes in choose(candidates(args.work, source, names.keys()), groups, most, pick).items():
                jobs.append((source, photo, box, sorted({name for i in classes for name in names[i]})))
        folder = args.work / part
        folder.mkdir(exist_ok=True)
        print(f"{part}: {len(jobs)} photos to fetch", flush=True)
        kept = 0
        with (args.work / f"{part}.tsv").open("w", encoding="utf-8") as file, concurrent.futures.ProcessPoolExecutor(2) as makers:
            # Two processes, each with its own threads: fetching waits, cutting works.
            blocks = [[(i, *jobs[i][:3]) for i in range(at, min(at + 500, len(jobs)))] for at in range(0, len(jobs), 500)]
            for done, block in enumerate(makers.map(_block, [(args.threads // 2, block, folder) for block in blocks])):
                for number in block:
                    _, photo, box, may = jobs[number]
                    file.write(f"{number}\t{'|'.join(may)}\t{int(box is not None)}\t{photo}\n")
                kept += len(block)
                if done % 20 == 0:
                    file.flush()
                    print(f"  {kept} kept of {min((done + 1) * 500, len(jobs))}", flush=True)
        print(f"{part}: {kept} photos", flush=True)


def _block(work):
    threads, jobs, folder = work
    kept = []
    with concurrent.futures.ThreadPoolExecutor(threads) as pool:
        for number, data in pool.map(take, jobs):
            if data:
                (folder / f"{number}.jpg").write_bytes(data)
                kept.append(number)
    return kept


if __name__ == "__main__":
    main()
