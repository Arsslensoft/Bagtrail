# Customs rule data

One JSON file per region in `mobile/assets/customs/`, bundled with the app.
The app reads them with `lib/features/customs/rules.dart`, which refuses a
file with a mistake in it, and `test/features/customs/rules_test.dart` reads
every one, so a typo can't silently drop a country. The same test fails once
a file is more than 180 days past its `verifiedAt`: the rules reach
travellers only with a release, so a release must not ship old ones.

## Rules for editing

- Every number comes from an official government (or EU) page that is
  listed in `sources`, and carries a short verbatim `quote` from that page.
- Never fill a limit from memory, a travel blog or an airline site. If a
  number can't be verified, leave it out and say why in `gaps`.
- Update `verifiedAt` whenever you re-check a file against its sources.
- Scope is an adult arriving by air. Rules for children, land crossings
  and the like go in `notes`.

## Format

- `countries`: ISO 3166-1 alpha-2 codes the region covers. A country may
  be in only one file.
- `freeMovementFrom`: arrivals from these countries have no allowance
  limits (travel inside the EU, for example).
- `agencies`: the border agency per country, with `"*"` as the default.
- `variants`: allowance sets. The first one whose `when` matches the trip
  is used, so put the most specific first. `when.traveller` is `resident`
  (returning home), `visitor` or `any`; `when.minHoursAway` is the time
  abroad the variant needs.
- `goods`: the value allowance for goods bought abroad, per person. Set
  `includesAlcoholTobacco` when alcohol and tobacco count towards it too
  (Switzerland).
- `alcohol` and `tobacco`: independent `groups`. The `alternatives` inside
  one group share one allowance, so a traveller's usage is the sum of
  `amount / limit` over the alternatives and must stay at or below 1. An
  item counts in the first group with an alternative that matches it.
  Each alternative has exactly one limit (`litres`, `count`, `grams` or
  `millilitres`) and matches by `types` and/or strength (`abvMin`,
  `abvMinExclusive`, `abvMax`). A limit of 0 means no duty-free allowance.
  Set `exclusive` on a group when the traveller must pick one alternative
  rather than share (Canada: wine or beer or any alcohol); one alternative
  then has to cover everything in the group.
- `restrictions`: what may not come in, or only with a permit or a
  declaration. The app shows these texts as they are, so write them for the
  traveller:
  - `title`: the advice in a few words.
  - `text`: the rule in full, and `source`, the id of the page it is from.
  - `topic`: `medicine`, `biosecurity`, `alcohol`, `tobacco`, `cash`,
    `valuables`, `electronics` or `other`.
  - `severity`: `high` where the item can be seized or fined for, `medium`
    where something has to be done, `low` where it is good to know.
  - `when`: which items it is about. `traits` lists what an item can be, by
    the names in `lib/features/customs/traits.dart`; an item with any of
    them brings the advice up. `over` brings it up once an allowance is used
    up: `goods`, `alcohol` or `tobacco`. One of the two is needed. `from` and
    `notFrom` say where the trip may start, `traveller` narrows it to a
    `resident` or a `visitor`, and `insideToo` keeps it for trips that
    `freeMovementFrom` frees from the limits.

Item types: `beer`, `cider`, `wine` (still), `sparkling_wine`, `fortified_wine`,
`spirits`, `other_alcohol`, `cigarettes`, `cigarillos`, `cigars`,
`smoking_tobacco`, `heated_tobacco`, `e_liquid`.
