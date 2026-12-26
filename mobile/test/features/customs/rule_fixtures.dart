/// Made-up regions for the allowance tests. Their numbers are not real rules.
library;

/// An EU-like region.
const testland = r'''{
  "id": "test", "name": "Testland",
  "countries": ["TL", "TM"],
  "freeMovementFrom": ["TL", "TM"],
  "currency": "EUR",
  "agencies": {"*": {"name": "Testland Customs", "url": "https://customs.example"}, "TM": {"name": "TM Customs", "url": "https://tm.example"}},
  "sources": [{"id": "allow", "title": "Allowances", "url": "https://customs.example/allowances"}],
  "variants": [
    {
      "when": {"traveller": "resident", "minHoursAway": 48},
      "goods": {"amount": 800, "currency": "EUR", "source": "allow", "quote": "800"},
      "alcohol": {"minAge": 18, "groups": [
        {"label": "Alcohol", "alternatives": [{"types": ["spirits", "wine", "beer"], "litres": 2}], "source": "allow", "quote": "2 L"}
      ]}
    },
    {
      "when": {"traveller": "any"},
      "goods": {"amount": 430, "currency": "EUR", "source": "allow", "quote": "430"},
      "alcohol": {"minAge": 17, "groups": [
        {"label": "Spirits or other alcohol", "alternatives": [
          {"label": "spirits over 22%", "abvMin": 22, "abvMinExclusive": true, "litres": 1},
          {"label": "alcohol up to 22%", "abvMax": 22, "types": ["sparkling_wine", "fortified_wine", "other_alcohol", "spirits"], "litres": 2}
        ], "source": "allow", "quote": "1 L or 2 L"},
        {"label": "Still wine", "alternatives": [{"types": ["wine"], "litres": 4}], "source": "allow", "quote": "4 L"},
        {"label": "Beer", "alternatives": [{"types": ["beer"], "litres": 16}], "source": "allow", "quote": "16 L"}
      ]},
      "tobacco": {"minAge": 17, "groups": [
        {"label": "Tobacco", "alternatives": [
          {"types": ["cigarettes", "heated_tobacco"], "count": 200},
          {"types": ["cigars"], "count": 50},
          {"types": ["smoking_tobacco"], "grams": 250}
        ], "source": "allow", "quote": "200 or 50 or 250 g"}
      ]}
    }
  ],
  "restrictions": [{"topic": "medicine", "text": "Carry a prescription.", "source": "allow"}],
  "verifiedAt": "2026-10-13"
}''';

/// No duty-free cigarettes at all, like Singapore.
const zeroland = r'''{
  "id": "zero", "name": "Zeroland", "countries": ["ZL"], "currency": "ZLD",
  "agencies": {"*": {"name": "Zeroland Customs", "url": "https://zl.example"}},
  "sources": [{"id": "s", "title": "Rules", "url": "https://zl.example/rules"}],
  "variants": [{"when": {}, "tobacco": {"groups": [
    {"label": "Cigarettes", "alternatives": [{"types": ["cigarettes"], "count": 0}], "source": "s", "quote": "no duty-free"}
  ]}}],
  "verifiedAt": "2026-10-13"
}''';

/// Lets the traveller pick one alternative, like Canada.
const exland = r'''{
  "id": "ex", "name": "Exland", "countries": ["EX"], "currency": "EXD",
  "agencies": {"*": {"name": "Exland Customs", "url": "https://ex.example"}},
  "sources": [{"id": "s", "title": "Rules", "url": "https://ex.example/rules"}],
  "variants": [{"when": {}, "alcohol": {"groups": [
    {"label": "Alcohol", "exclusive": true, "alternatives": [
      {"label": "wine", "types": ["wine", "sparkling_wine"], "litres": 1.5},
      {"label": "beer", "types": ["beer"], "litres": 8.5},
      {"label": "any alcohol", "types": ["beer", "wine", "sparkling_wine", "fortified_wine", "spirits", "other_alcohol"], "litres": 1.14}
    ], "source": "s", "quote": "1.5 L of wine or 1.14 L of alcoholic beverages or 8.5 L of beer"}
  ]}}],
  "verifiedAt": "2026-10-13"
}''';

/// Pick one, with no alternative that covers a mix.
const pickland = r'''{
  "id": "pk", "name": "Pickland", "countries": ["PK"], "currency": "PKD",
  "agencies": {"*": {"name": "Pickland Customs", "url": "https://pk.example"}},
  "sources": [{"id": "s", "title": "Rules", "url": "https://pk.example/rules"}],
  "variants": [{"when": {}, "alcohol": {"groups": [
    {"label": "Alcohol", "exclusive": true, "alternatives": [
      {"types": ["wine"], "litres": 1.5},
      {"types": ["beer"], "litres": 8.5}
    ], "source": "s", "quote": "wine or beer"}
  ]}}],
  "verifiedAt": "2026-10-13"
}''';

/// Caps all liquor together, like Singapore, and drops the liquor allowance
/// for arrivals from one neighbour.
const totalland = r'''{
  "id": "tt", "name": "Totalland", "countries": ["TT"], "currency": "TTD",
  "agencies": {"*": {"name": "Totalland Customs", "url": "https://tt.example"}},
  "sources": [{"id": "s", "title": "Rules", "url": "https://tt.example/rules"}],
  "variants": [
    {"when": {"notFrom": ["NB"]}, "alcohol": {"groups": [
      {"label": "Spirits", "alternatives": [{"types": ["spirits"], "litres": 1}], "source": "s", "quote": "1 L spirits"},
      {"label": "Wine and beer", "alternatives": [{"types": ["wine"], "litres": 2}, {"types": ["beer"], "litres": 2}], "source": "s", "quote": "2 L"}
    ], "total": {"label": "All liquor together", "litres": 2, "source": "s", "quote": "2 L in all"}}},
    {"when": {}, "alcohol": {"groups": [
      {"label": "No liquor", "alternatives": [{"types": ["spirits", "wine", "beer"], "litres": 0}], "source": "s", "quote": "none"}
    ]}}
  ],
  "verifiedAt": "2026-10-13"
}''';
