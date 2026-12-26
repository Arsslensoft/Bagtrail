#!/usr/bin/env python3
"""Writes assets/climate.txt, the usual weather at each airport by month.

The app has no network access, so its packing lists plan for the usual
weather instead of a forecast. Run this after tool/airports.py added airports:

    python3 tool/climate.py path/to/cache-folder

The numbers are NASA POWER's 2001-2025 monthly climatology (from MERRA-2, a
grid of about 50 km), which NASA lets anyone use. Answers are kept in the
cache folder, so a run that stops can go on where it was.

One line per airport: its code, then 36 bytes in Base64: for each month the
usual daily low and high in degrees Celsius plus 60, then for each month the
rain and melted snow in mm, halved.
"""

import base64
import collections
import csv
import io
import math
import pathlib
import sys
import time
import urllib.error
import urllib.request

URL = 'https://power.larc.nasa.gov/api/temporal/climatology/regional'
MONTHS = ['JAN', 'FEB', 'MAR', 'APR', 'MAY', 'JUN', 'JUL', 'AUG', 'SEP', 'OCT', 'NOV', 'DEC']
DAYS = [31, 28.25, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]
ASSETS = pathlib.Path(__file__).resolve().parent.parent / 'assets'


def fetch(cache: pathlib.Path, name: str, west: int, south: int) -> str:
    kept = cache / f'{name}_{west}_{south}.csv'
    if kept.exists():
        return kept.read_text()
    query = f'parameters={name}&community=AG&longitude-min={west}&longitude-max={west + 10}&latitude-min={south}&latitude-max={south + 10}&format=CSV'
    for wait in (5, 30, 120, 300, None):
        try:
            with urllib.request.urlopen(f'{URL}?{query}', timeout=60) as answer:
                text = answer.read().decode()
            if 'PARAMETER,LAT,LON' not in text:
                raise ValueError('no data in the answer')
            kept.write_text(text)
            # A free service, and it refuses callers in a hurry.
            time.sleep(1.5)
            return text
        except (urllib.error.URLError, TimeoutError, ValueError) as err:
            if wait is None:
                raise SystemExit(f'{name} at {west},{south}: {err}')
            asked = getattr(err, 'headers', None) and err.headers.get('Retry-After')
            time.sleep(max(wait, min(int(asked), 900) if asked and asked.isdigit() else 0))


def cells(text: str) -> dict:
    table = text[text.index('PARAMETER,LAT,LON'):]
    return {(float(r['LAT']), float(r['LON'])): [float(r[m]) for m in MONTHS] for r in csv.DictReader(io.StringIO(table))}


def nearest(mean: dict, spread: dict, rain: dict, lat: float, lon: float):
    """The cell the airport is in, or the nearest one on land.

    Half of a coast's cells are sea, where days and nights differ by a degree
    or two. A land cell close by tells more, unless its height gives it
    another climate.
    """
    known = [c for c in mean if min(*mean[c], *spread[c], *rain[c]) > -900]
    if not known:
        return None
    near = sorted(known, key=lambda c: (c[0] - lat) ** 2 + ((c[1] - lon) * math.cos(math.radians(lat))) ** 2)
    own = near[0]
    year = lambda grid, cell: sum(grid[cell]) / 12
    for cell in near[:9]:
        if year(spread, cell) >= 5.5 and abs(year(mean, cell) - year(mean, own)) <= 2.5:
            return cell
    return own


def byte(value: float) -> int:
    return max(0, min(255, round(value)))


def main(cache: pathlib.Path) -> None:
    boxes = collections.defaultdict(list)
    for line in (ASSETS / 'airports.txt').read_text(encoding='utf-8').splitlines():
        code, _, lat, lon, *_ = line.split('|')
        lat, lon = float(lat), float(lon)
        west, south = min(170, math.floor(lon / 10) * 10), min(80, math.floor(lat / 10) * 10)
        boxes[west, south].append((code, lat, lon))
    names = ('T2M', 'T2M_RANGE', 'PRECTOTCORR')
    jobs = [(name, *box) for box in boxes for name in names]
    print(f'{len(jobs)} requests for {len(boxes)} areas', flush=True)
    for i, job in enumerate(jobs, 1):
        fetch(cache, *job)
        if i % 100 == 0:
            print(i, flush=True)
    lines = []
    for box, airports in boxes.items():
        mean, spread, rain = (cells(fetch(cache, name, *box)) for name in names)
        for code, lat, lon in airports:
            cell = nearest(mean, spread, rain, lat, lon)
            if cell is None:
                continue
            t, r, p = mean[cell], spread[cell], rain[cell]
            packed = bytes(
                [byte(t[m] - r[m] / 2 + 60) for m in range(12)]
                + [byte(t[m] + r[m] / 2 + 60) for m in range(12)]
                + [byte(p[m] * DAYS[m] / 2) for m in range(12)]
            )
            lines.append(f'{code}|{base64.b64encode(packed).decode()}')
    (ASSETS / 'climate.txt').write_text('\n'.join(sorted(lines)) + '\n')
    print(f'wrote {len(lines)} airports')


if __name__ == '__main__':
    folder = pathlib.Path(sys.argv[1])
    folder.mkdir(parents=True, exist_ok=True)
    main(folder)
