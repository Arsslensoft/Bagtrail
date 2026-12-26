/// The check-in wizard's details step at home: a bag's weight on a home
/// scale, the seal on its zips and its marks, as typed, and what changed
/// from the record.
library;

import '../checks.dart';
import '../events.dart';
import '../models.dart';
import '../store.dart';

/// `23,5` or `23.5` → 23.5; null for an empty field, NaN for nonsense or a
/// weight outside 0–100 kg.
double? parseWeight(String text) {
  final trimmed = text.trim().replaceFirst(',', '.');
  if (trimmed.isEmpty) return null;
  final value = _jsNumber(trimmed);
  return value.isFinite && value > 0 && value <= 100 ? (value * 10).round() / 10 : double.nan;
}

/// [text] read as JavaScript's `Number()` reads trimmed text: decimals with
/// an optional exponent, or `0x`, `0o` and `0b` integers; NaN otherwise.
double _jsNumber(String text) {
  if (RegExp(r'^[+-]?(\d+\.?\d*|\.\d+)([eE][+-]?\d+)?$').hasMatch(text)) return double.parse(text);
  final prefixed = RegExp(r'^0([xob])([0-9a-f]+)$', caseSensitive: false).firstMatch(text);
  if (prefixed != null) {
    final radix = switch (prefixed[1]!.toLowerCase()) {
      'x' => 16,
      'o' => 8,
      _ => 2,
    };
    return int.tryParse(prefixed[2]!, radix: radix)?.toDouble() ?? double.nan;
  }
  return double.nan;
}

/// What goes on a bag's zips, as the traveller reads it (`CLOSURE_LABELS`).
const closureLabels = {ClosureKind.zipTie: 'numbered zip tie', ClosureKind.tape: 'security tape', ClosureKind.lock: 'lock'};

/// A bag's details as the form holds them.
class Draft {
  const Draft({this.weight = '', this.closure, this.closureNumber = '', this.marks = ''});

  final String weight;

  /// The kind of seal on the zips; null for none.
  final ClosureKind? closure;
  final String closureNumber;
  final String marks;

  Draft copyWith({String? weight, Object? closure = _none, String? closureNumber, String? marks}) => Draft(
    weight: weight ?? this.weight,
    closure: identical(closure, _none) ? this.closure : closure as ClosureKind?,
    closureNumber: closureNumber ?? this.closureNumber,
    marks: marks ?? this.marks,
  );
}

const _none = Object();

Draft draftFor(RecordedBag bag) {
  final evidence = bag.evidence;
  final weight = evidence.homeWeightKg;
  return Draft(
    weight: weight != null ? jsNumberString(weight) : '',
    closure: evidence.closure?.kind,
    closureNumber: evidence.closure?.number ?? '',
    marks: evidence.marks ?? '',
  );
}

/// What changed between a bag's saved details and its draft, ready for the
/// store; empty when nothing did. Null when the weight is not a weight.
BagDetails? detailChanges(RecordedBag bag, Draft draft) {
  final evidence = bag.evidence;
  final weightKg = parseWeight(draft.weight);
  if (weightKg != null && weightKg.isNaN) return null;

  final kind = draft.closure;
  final number = draft.closureNumber.trim();
  final closure = kind == null ? null : Closure(kind: kind, number: number.isEmpty ? null : number);
  final saved = evidence.closure;
  final closureChanged = closure?.kind != saved?.kind || closure?.number != saved?.number;
  final trimmedMarks = draft.marks.trim();
  final marks = trimmedMarks.isEmpty ? null : trimmedMarks;

  var changes = BagDetails();
  if (weightKg != evidence.homeWeightKg) changes = changes.merge(BagDetails(homeWeightKg: weightKg));
  if (closureChanged) changes = changes.merge(BagDetails(closure: closure));
  if (marks != evidence.marks) changes = changes.merge(BagDetails(marks: marks));
  return changes;
}
