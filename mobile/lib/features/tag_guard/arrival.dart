/// What to do at the carousel when something is wrong with a bag.
library;

import '../../utils/baggage_tag.dart';
import 'models.dart';

/// A weight change worth raising: scales differ a little, a swapped or opened bag rarely weighs the same.
const weightGapKg = 1;

/// The steps to take for an alarming [outcome] (`not-my-bag`, `no-tag`,
/// `missing` or `tampered`; see `alarming` in `checks.dart`), for the bag
/// whose claim stub reads [tag].
List<String> reportSteps(ArrivalOutcome outcome, String tag) => switch (outcome) {
  ArrivalOutcome.tampered => [
    "Don't open the bag, and don't let anyone hand you anything to put in it.",
    "Take it to your airline's baggage desk now. Ask them to note the broken seal or the weight in a Property Irregularity Report and give you a copy.",
    'Show them your claim stub (${formatBaggageTag(tag)}), your check-in photos and this record.',
    'Ask for the CCTV and baggage records to be kept (below).',
    'If police or customs question you, stay calm, show them the statement card, and ask for a lawyer and for your consulate.',
  ],
  ArrivalOutcome.missing => [
    "Report it at your airline's baggage desk before you leave the baggage hall, and get a written report with a reference number.",
    'Give them the number on your claim stub: ${formatBaggageTag(tag)}.',
    'Ask for the CCTV and baggage records to be kept (below). If your tag later turns up on another bag, this record shows what yours looked like, weighed and held.',
  ],
  _ => [
    "Stay in the baggage hall. Don't touch or move a bag that isn't yours.",
    "Go to your airline's baggage desk now. Ask them to write it up in a Property Irregularity Report and give you a copy.",
    'Show them your claim stub (${formatBaggageTag(tag)}) and this record.',
    'Ask, in writing, that the airline and both airports keep their CCTV and baggage scan records for your flight (below).',
    'If police or customs question you, stay calm, show them the statement card, and ask for a lawyer and for your consulate.',
  ],
};
