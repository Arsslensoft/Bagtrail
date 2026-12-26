#!/usr/bin/env python3
"""Writes assets/airports.txt, the airport table shipped with the app.

The app has no network access, so it looks airports up in this table: code,
country, position, city and name. Run this before a release, now and then:

    python3 tool/airports.py path/to/airports.csv

The file comes from https://ourairports.com/data/ (airports.csv), which
OurAirports releases into the public domain. Without a path it is downloaded
from the project's GitHub copy.
"""

import csv
import io
import pathlib
import re
import sys
import urllib.request

URL = 'https://raw.githubusercontent.com/davidmegginson/ourairports-data/main/airports.csv'
SIZES = {'large_airport': 3, 'medium_airport': 2, 'small_airport': 1, 'seaplane_base': 1}


def clean(text: str) -> str:
    return re.sub(r'\s+', ' ', text.replace('|', '/')).strip()


def rows(text: str) -> list[str]:
    best = {}
    for row in csv.DictReader(io.StringIO(text)):
        code, size = row['iata_code'].strip().upper(), SIZES.get(row['type'], 0)
        scheduled = row['scheduled_service'] == 'yes'
        # Airports with flights, and larger ones that may get some.
        if not re.fullmatch(r'[A-Z]{3}', code) or not size or not (scheduled or size > 1):
            continue
        if not re.fullmatch(r'[A-Z]{2}', row['iso_country']):
            continue
        lat, lon = float(row['latitude_deg']), float(row['longitude_deg'])
        if abs(lat) > 90 or abs(lon) > 180:
            continue
        rank = (scheduled, size)
        if code in best and best[code][0] >= rank:
            continue
        # "Paris (Roissy-en-France, Val-d'Oise)" is "Paris" to a traveller.
        city = re.sub(r'\s*[(/].*', '', clean(row['municipality'])) or clean(row['name'])
        best[code] = (rank, f"{code}|{row['iso_country']}|{lat:.4f}|{lon:.4f}|{city}|{clean(row['name'])}")
    return [line for _, (_, line) in sorted(best.items())]


if __name__ == '__main__':
    if len(sys.argv) > 1:
        source = pathlib.Path(sys.argv[1]).read_text(encoding='utf-8')
    else:
        with urllib.request.urlopen(URL, timeout=60) as answer:
            source = answer.read().decode('utf-8')
    lines = rows(source)
    if len(lines) < 3000:
        sys.exit(f'only {len(lines)} airports: the file is cut short or its columns changed')
    out = pathlib.Path(__file__).resolve().parent.parent / 'assets' / 'airports.txt'
    out.write_text('\n'.join(lines) + '\n', encoding='utf-8')
    print(f'wrote {len(lines)} airports to {out}')
