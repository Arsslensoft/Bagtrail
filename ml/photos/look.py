#!/usr/bin/env python3
"""Has a large model say which thing each photo shows. Runs on a GPU.

    python3 look.py --work work

Open Images says that a photo shows "footwear"; the app has to say trainers,
sandals or boots. SigLIP 2 (Apache 2.0) compares each photo with a line of
text for each thing in things.tsv. What people said about the photo then
counts most: a thing its classes don't name needs far better scores.

Writes work/{train,test}_scores.npy: for each photo, how much it is each
thing, and last, none of them.
"""

import argparse
import concurrent.futures
import pathlib
import time

import numpy as np
import torch
from PIL import Image
from transformers import AutoModel, AutoProcessor

from collect import things

MODEL = "google/siglip2-so400m-patch14-224"
FRAMES = ("a photo of {}.", "{} on a table.", "a close-up photo of {}.", "a product photo of {}.")
NOTHING = [
    "a person", "people in a street", "a face", "a landscape", "a building", "an empty room", "an empty table", "a floor", "a wall", "a car", "an animal", "a dog", "a cat", "a tree",
    "the sky", "a kitchen", "a bed", "a shop", "a crowd", "a blurry photo", "a sofa", "a plate of cooked food", "a road", "water", "a hand",
]  # fmt: skip
NAMED = 30.0  # How much more a thing counts when people said the photo shows its class.


def main():
    options = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    options.add_argument("--work", type=pathlib.Path, default=pathlib.Path("work"))
    options.add_argument("--batch", type=int, default=128)
    args = options.parse_args()
    # A run that was cut short may have done one or both.
    parts = [part for part in ("test", "train") if not (args.work / f"{part}_scores.npy").exists()]
    if not parts:
        return
    model = AutoModel.from_pretrained(MODEL, dtype=torch.float16).to("cuda").eval()
    processor = AutoProcessor.from_pretrained(MODEL)

    listed = list(things())
    names = [name for name, _, _ in listed]
    vectors = []
    with torch.inference_mode():

        def told(lines):
            batch = processor(text=[line.lower() for line in lines], padding="max_length", max_length=64, truncation=True, return_tensors="pt").to("cuda")
            found = model.get_text_features(**batch)
            found = getattr(found, "pooler_output", found).float()
            return found / found.norm(dim=-1, keepdim=True)

        for _, _, looks in listed:
            mean = told([frame.format(look) for look in looks for frame in FRAMES]).mean(0)
            vectors.append(mean / mean.norm())
        nothing = told([f"a photo of {look}." for look in NOTHING])
        vectors = torch.cat([torch.stack(vectors), nothing])
        scale = model.logit_scale.exp().float()

        def opened(path):
            with Image.open(path) as photo:
                return np.asarray(photo.convert("RGB").resize((224, 224), Image.Resampling.BICUBIC))

        for part in parts:
            rows = [line.split("\t") for line in (args.work / f"{part}.tsv").read_text(encoding="utf-8").splitlines()]
            out = np.zeros((len(rows), len(names) + 1), np.float16)
            start = time.time()
            with concurrent.futures.ThreadPoolExecutor(4) as pool:
                blocks = [range(at, min(at + args.batch, len(rows))) for at in range(0, len(rows), args.batch)]
                ahead = []
                for turn, block in enumerate(blocks):
                    while len(ahead) < 4 and turn + len(ahead) < len(blocks):
                        ahead.append([pool.submit(opened, args.work / part / f"{rows[i][0]}.jpg") for i in blocks[turn + len(ahead)]])
                    pixels = torch.from_numpy(np.stack([job.result() for job in ahead.pop(0)])).to("cuda").permute(0, 3, 1, 2)
                    seen = model.get_image_features(pixel_values=(pixels.float() / 127.5 - 1).half())
                    seen = getattr(seen, "pooler_output", seen).float()
                    logits = scale * (seen / seen.norm(dim=-1, keepdim=True)) @ vectors.T
                    logits = torch.cat([logits[:, : len(names)], logits[:, len(names) :].logsumexp(1, keepdim=True) - np.log(4)], 1)
                    said = torch.zeros_like(logits)
                    for row, i in enumerate(block):
                        for name in rows[i][1].split("|"):
                            said[row, names.index(name) if name else -1] = np.log(NAMED)
                    # The test photos are measured by what people said alone.
                    out[block.start : block.stop] = (logits + (said if part == "train" else 0)).softmax(1).cpu().numpy()
                    if turn % 100 == 0:
                        print(f"{part}: {block.stop}/{len(rows)}, {(time.time() - start) / 60:.0f} min", flush=True)
            np.save(args.work / "part.npy", out)
            (args.work / "part.npy").replace(args.work / f"{part}_scores.npy")
            right = [out[i, [names.index(n) for n in rows[i][1].split("|") if n]].sum() for i in range(len(rows)) if rows[i][1]]
            print(f"{part}: {np.mean(right):.1%} of the weight on what people said", flush=True)


if __name__ == "__main__":
    main()
