#!/usr/bin/env python3
"""Writes assets/barcodes.txt, the products the app knows by their barcode.

The app has no network access, so a scan finds a name only here, or among
the names the traveller typed before. Run this now and then:

    python3 tool/barcodes.py

It streams the daily exports of Open Food Facts and Open Beauty Facts (over
1 GB, read without keeping them) and takes the products people scan most.
The result is a part of those databases, so it stays under their Open
Database License (docs/bundled-data.md), and the app credits them.

One product per line, in the order of their codes as text:
`code|name|brand|quantity`.
"""

import csv
import gzip
import heapq
import io
import pathlib
import re
import sys
import urllib.request

EXPORTS = {
    'https://static.openfoodfacts.org/data/en.openfoodfacts.org.products.csv.gz': 50_000,
    'https://static.openbeautyfacts.org/data/en.openbeautyfacts.org.products.csv.gz': 8_000,
}


def field(text: str, most: int) -> str:
    text = re.sub(r'[\s\x00-\x1f\x7f|]+', ' ', text or '').strip()
    return text[:most].rstrip()


def products(raw):
    reader = csv.DictReader(io.TextIOWrapper(gzip.GzipFile(fileobj=raw), encoding='utf-8', errors='replace'), delimiter='\t', quoting=csv.QUOTE_NONE)
    for row in reader:
        code = (row.get('code') or '').strip()
        name = field(row.get('product_name'), 80) or field(row.get('generic_name'), 80)
        # Codes shorter than an EAN-13 are kept as they are printed.
        if not re.fullmatch(r'\d{8}|\d{12,14}', code) or len(name) < 2 or name.isdigit():
            continue
        try:
            scans = int(float(row.get('unique_scans_n') or 0))
        except ValueError:
            scans = 0
        if scans > 0:
            yield scans, code, name, field((row.get('brands') or '').split(',')[0], 40), field(row.get('quantity'), 24)


def main() -> None:
    csv.field_size_limit(10**9)
    kept = {}
    for url, most in EXPORTS.items():
        with urllib.request.urlopen(url, timeout=60) as raw:
            best = heapq.nlargest(most, products(raw))
        if len(best) < most // 4:
            sys.exit(f'only {len(best)} products in {url}: its columns may have changed')
        for _, code, name, brand, quantity in best:
            kept.setdefault(code, f'{code}|{name}|{brand}|{quantity}')
        print(f'{len(best)} from {url}', flush=True)
    out = pathlib.Path(__file__).resolve().parent.parent / 'assets' / 'barcodes.txt'
    out.write_text('\n'.join(kept[code] for code in sorted(kept)) + '\n', encoding='utf-8')
    print(f'wrote {len(kept)} products, {out.stat().st_size:,} bytes')


if __name__ == '__main__':
    main()
