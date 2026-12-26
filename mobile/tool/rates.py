#!/usr/bin/env python3
"""Writes assets/rates.json, the exchange rates shipped with the app.

The app has no network access, so it converts prices with the rates it was
built with and shows their date. Run this before each release:

    python3 tool/rates.py

The rates are the European Central Bank's daily reference rates, which it
publishes for anyone to use.
"""

import json
import pathlib
import sys
import urllib.request
import xml.etree.ElementTree as ET

URL = 'https://www.ecb.europa.eu/stats/eurofxref/eurofxref-daily.xml'
CUBE = '{http://www.ecb.int/vocabulary/2002-08-01/eurofxref}Cube'

# Currencies the ECB leaves out, fixed to one it publishes: units per anchor.
PEGS = {'AED': ('USD', 3.6725)}


def read(xml: bytes) -> dict:
    day = next(c for c in ET.fromstring(xml).iter(CUBE) if 'time' in c.attrib)
    rates = {c.attrib['currency']: float(c.attrib['rate']) for c in day}
    if len(rates) < 20 or any(rate <= 0 for rate in rates.values()):
        sys.exit(f'expected at least 20 positive rates, got {len(rates)}')
    rates['EUR'] = 1.0
    for code, (anchor, rate) in PEGS.items():
        rates[code] = round(rates[anchor] * rate, 6)
    return {'date': day.attrib['time'], 'perEuro': dict(sorted(rates.items()))}


if __name__ == '__main__':
    if len(sys.argv) > 1:
        raw = pathlib.Path(sys.argv[1]).read_bytes()
    else:
        with urllib.request.urlopen(URL, timeout=30) as answer:
            raw = answer.read()
    out = pathlib.Path(__file__).resolve().parent.parent / 'assets' / 'rates.json'
    out.write_text(json.dumps(read(raw), indent=2) + '\n', encoding='utf-8')
    print(f'wrote {out}')
