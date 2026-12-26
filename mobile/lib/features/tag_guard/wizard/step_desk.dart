import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../ui/ui.dart';
import '../../../utils/baggage_tag.dart';
import '../../scan/barcode_scanner.dart';
import '../checks.dart';
import '../events.dart' show jsNumberString;
import '../guard_photos.dart';
import '../models.dart';
import '../store.dart';
import 'details.dart';
import 'guard_trip.dart';
import 'shots.dart';
import 'step_photos.dart';
import 'stubs.dart';
import 'wizard_shell.dart';

/// How a tag number got into the record, as its chip says (`FROM_LABELS`).
const _fromLabels = {ValueFrom.photo: 'From the tag photo', ValueFrom.scan: 'Scanned', ValueFrom.typed: 'Typed'};

/// A scanned code that is a bag tag's ten digits; null for anything else.
String? tagDigits(String raw) {
  final digits = raw.replaceAll(RegExp(r'\D'), '');
  return digits.length == 10 ? digits : null;
}

/// Asks the bag-tag scanner for a claim stub or an airline tag, until it reads ten digits.
String? validateTagScan(ScannedCode code) => tagDigits(code.value) == null ? "That isn't a bag tag. Aim at the barcode on the tag." : null;

/// Step 5: at the desk, with no camera needed. The desk number, then each
/// bag's tag number from its claim stub, which the agent often hands over
/// only at the end, and its weight on the desk scale. A scan keeps the
/// digits, never an image. Photos here are an extra, offered behind a
/// caution, and never something the record needs.
class StepDesk extends ConsumerStatefulWidget {
  const StepDesk({
    super.key,
    required this.tripId,
    required this.bags,
    required this.desk,
    required this.location,
    required this.onRetryLocation,
    this.fix,
  });

  final String tripId;
  final List<RecordedBag> bags;

  /// The desk number as typed; the wizard keeps it until the step is left.
  final TextEditingController desk;
  final LocationState location;
  final VoidCallback onRetryLocation;

  /// Where the phone is, kept with any photo taken here.
  final GeoFix? fix;

  @override
  ConsumerState<StepDesk> createState() => _StepDeskState();
}

class _StepDeskState extends ConsumerState<StepDesk> {
  final _controllers = <String, TextEditingController>{};
  final _focus = <String, FocusNode>{};
  final _weights = <String, TextEditingController>{};
  final _weightFocus = <String, FocusNode>{};
  String? _note;

  /// Whether the traveller asked for the photos at the desk. Open from the start when some were taken.
  late bool _photos = widget.bags.any((bag) => deskShots.any((info) => hasShot(bag, info.shot)));

  GuardStore get _store => ref.read(guardStoreProvider);

  TextEditingController _controllerFor(RecordedBag bag) => _controllers.putIfAbsent(bag.luggage.id, () {
    final id = bag.luggage.id;
    final node = _focus[id] = FocusNode();
    // Leaving the field saves the number, once it is ten digits, or clears it.
    node.addListener(() {
      if (!node.hasFocus) _saveTyped(id);
    });
    return TextEditingController(text: formatBaggageTag(bag.evidence.tagNumber ?? ''));
  });

  TextEditingController _weightFor(RecordedBag bag) => _weights.putIfAbsent(bag.luggage.id, () {
    final id = bag.luggage.id;
    final node = _weightFocus[id] = FocusNode();
    // Leaving the field saves the weight, once it is one.
    node.addListener(() {
      if (!node.hasFocus) _saveWeight(id);
    });
    final kg = bag.evidence.weightKg;
    return TextEditingController(text: kg == null ? '' : jsNumberString(kg));
  });

  @override
  void dispose() {
    for (final controller in [..._controllers.values, ..._weights.values]) {
      controller.dispose();
    }
    for (final node in [..._focus.values, ..._weightFocus.values]) {
      node.dispose();
    }
    super.dispose();
  }

  void _saveWeight(String bagId) {
    if (!mounted) return;
    final kg = parseWeight(_weights[bagId]?.text ?? '');
    if (kg != null && kg.isNaN) return;
    if (kg == evidenceFor(_store.getGuardRecord(widget.tripId), bagId).weightKg) return;
    _store.updateBagEvidence(widget.tripId, bagId, BagDetails(weightKg: kg, weightFrom: kg == null ? null : ValueFrom.typed));
  }

  void _saveTyped(String bagId) {
    if (!mounted) return;
    final digits = (_controllers[bagId]?.text ?? '').replaceAll(RegExp(r'\D'), '');
    final saved = evidenceFor(_store.getGuardRecord(widget.tripId), bagId).tagNumber ?? '';
    if (digits == saved) return;
    if (digits.isEmpty) {
      _store.updateBagEvidence(widget.tripId, bagId, BagDetails(tagNumber: null, tagFrom: null));
    } else if (parseBaggageTag(digits) != null) {
      _store.updateBagEvidence(widget.tripId, bagId, BagDetails(tagNumber: digits, tagFrom: ValueFrom.typed));
    }
  }

  void _assign(RecordedBag bag, String digits, ValueFrom from) {
    _store.updateBagEvidence(widget.tripId, bag.luggage.id, BagDetails(tagNumber: digits, tagFrom: from));
    _controllerFor(bag).text = formatBaggageTag(digits);
  }

  void _say(String note) {
    HapticFeedback.mediumImpact();
    setState(() => _note = note);
  }

  Future<void> _scan() async {
    FocusManager.instance.primaryFocus?.unfocus();
    final code = await scanBarcode(
      context,
      title: 'Scan a claim stub',
      subtitle: 'Aim at the barcode on the stub',
      hint: 'Aim at the barcode on the claim stub',
      mode: ScanMode.bagTag,
      validate: validateTagScan,
    );
    final digits = code == null ? null : tagDigits(code.value);
    if (digits == null || !mounted) return;
    _handleScan(digits);
  }

  void _handleScan(String digits) {
    final bags = [
      for (final bag in widget.bags)
        RecordedBag(luggage: bag.luggage, evidence: evidenceFor(_store.getGuardRecord(widget.tripId), bag.luggage.id)),
    ];
    final match = bagForStub(bags, digits);
    if (match != null && match.known) {
      // A stub matching the number read off the tag photo confirms it.
      if (match.bag.evidence.tagFrom == ValueFrom.photo) _assign(match.bag, digits, ValueFrom.scan);
      _say('${formatBaggageTag(digits)} matches ${match.bag.luggage.name}.');
    } else if (match != null) {
      _assign(match.bag, digits, ValueFrom.scan);
      _say('${formatBaggageTag(digits)} added to ${match.bag.luggage.name}.');
    } else {
      _pickBag(bags, digits);
    }
  }

  /// Asks which bag a stub is for, when it can't be told.
  Future<void> _pickBag(List<RecordedBag> bags, String digits) async {
    final picked = await showAppSheet<RecordedBag>(
      context,
      (context) => AppSheet(
        title: 'Which bag is this stub for?',
        subtitle: formatBaggageTag(digits),
        icon: Icons.confirmation_number_outlined,
        actions: [AppButton.secondary(label: 'Cancel', large: true, expand: true, onPressed: () => Navigator.of(context).pop())],
        children: [
          for (final bag in bags) ...[_BagChoice(bag: bag, onTap: () => Navigator.of(context).pop(bag)), const SizedBox(height: 8)],
        ],
      ),
    );
    if (picked == null || !mounted) return;
    _assign(picked, digits, ValueFrom.scan);
    _say('${formatBaggageTag(digits)} added to ${picked.luggage.name}.');
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const StepIntro(
          title: 'At the check-in desk',
          body: 'No camera needed. The agent may hand you the claim stubs only at the end, often stuck to your boarding pass: scan each one, or type its number. Note the weight the desk scale shows.',
        ),
        Rise(
          child: StepCard(
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: widget.desk,
                  inputFormatters: [LengthLimitingTextInputFormatter(12)],
                  textInputAction: TextInputAction.done,
                  textCapitalization: TextCapitalization.characters,
                  onTapOutside: (_) => FocusManager.instance.primaryFocus?.unfocus(),
                  style: context.t.mono(size: 17, weight: FontWeight.w600),
                  decoration: const InputDecoration(
                    labelText: 'Check-in desk number',
                    hintText: 'e.g. 42',
                    helperText: 'Tells investigators which camera filmed your bags.',
                    helperMaxLines: 2,
                    prefixIcon: Icon(Icons.tag_rounded),
                  ),
                ),
                const SizedBox(height: 12),
                AnimatedSwitcher(
                  duration: Motion.medium,
                  child: KeyedSubtree(
                    key: ValueKey(widget.location.runtimeType),
                    child: _LocationLine(location: widget.location, onRetry: widget.onRetryLocation),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        Rise(
          child: AppButton(label: 'Scan a claim stub', icon: Icons.qr_code_scanner_rounded, large: true, expand: true, onPressed: _scan),
        ),
        AnimatedSize(
          duration: Motion.medium,
          curve: Motion.out,
          alignment: Alignment.topCenter,
          child: _note == null
              ? const SizedBox(width: double.infinity)
              : Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Notice(message: _note!, tone: NoticeTone.success, onClose: () => setState(() => _note = null)),
                ),
        ),
        const SizedBox(height: 16),
        for (final (i, bag) in widget.bags.indexed) ...[
          if (i > 0) const SizedBox(height: 10),
          Rise(
            index: i + 1,
            child: _StubCard(
              bag: bag,
              controller: _controllerFor(bag),
              focusNode: _focus[bag.luggage.id]!,
              weight: _weightFor(bag),
              weightFocus: _weightFocus[bag.luggage.id]!,
              onChanged: () => setState(() {}),
              onScan: _scan,
              chip: (bag.evidence.tagNumber ?? '').isNotEmpty && bag.evidence.tagFrom != null ? _fromLabels[bag.evidence.tagFrom] : null,
            ),
          ),
        ],
        const SizedBox(height: 20),
        Rise(
          index: widget.bags.length + 1,
          child: _DeskPhotos(
            open: _photos,
            onOpen: () => setState(() => _photos = true),
            child: StepPhotos(
              tripId: widget.tripId,
              bags: widget.bags,
              fix: widget.fix,
              shots: deskShots,
              order: deskSession,
              intro: false,
            ),
          ),
        ),
      ],
    );
  }
}

/// Photos at the desk: closed until asked for, behind a caution that says
/// the record doesn't need them.
class _DeskPhotos extends StatelessWidget {
  const _DeskPhotos({required this.open, required this.onOpen, required this.child});

  final bool open;
  final VoidCallback onOpen;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final t = context.t;
    return StepCard(
      label: 'Photos at the desk',
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Photos at the desk (optional)', style: t.bodyStrong.copyWith(fontSize: 15)),
          const SizedBox(height: 4),
          Text(
            "$airportCaution Rules on photos at airports differ by country, and your record doesn't need them: your bags were recorded at home.",
            style: t.small.copyWith(color: c.text2),
          ),
          const SizedBox(height: 12),
          AnimatedSize(
            duration: Motion.medium,
            curve: Motion.out,
            alignment: Alignment.topCenter,
            child: open
                ? child
                : AppButton.quiet(label: 'Add photos of my bags', icon: Icons.add_a_photo_outlined, expand: true, onPressed: onOpen),
          ),
        ],
      ),
    );
  }
}

/// Keeps a tag number to ten digits, grouped as `0 220 123456` while it is typed.
class TagNumberFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    final digits = newValue.text.replaceAll(RegExp(r'\D'), '');
    final text = formatBaggageTag(digits.length > 10 ? digits.substring(0, 10) : digits);
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }
}

class _StubCard extends StatelessWidget {
  const _StubCard({
    required this.bag,
    required this.controller,
    required this.focusNode,
    required this.weight,
    required this.weightFocus,
    required this.onChanged,
    required this.onScan,
    required this.chip,
  });

  final RecordedBag bag;
  final TextEditingController controller;
  final FocusNode focusNode;
  final TextEditingController weight;
  final FocusNode weightFocus;
  final VoidCallback onChanged;
  final VoidCallback onScan;
  final String? chip;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final t = context.t;
    final name = bag.luggage.name;
    final digits = controller.text.replaceAll(RegExp(r'\D'), '');
    final info = parseBaggageTag(digits);
    final invalid = digits.isNotEmpty && info == null;
    final airline = info?.airline;
    final helper = info == null
        ? 'Not given yet'
        : '${airline != null ? '${airline.name} (${airline.iata})' : 'Airline ${info.unknownPrefix}'} · ${info.typeLabel}';
    final photo = bag.evidence.photos.where((p) => p.kind == PhotoKind.bag).firstOrNull;
    final kg = parseWeight(weight.text);
    final fromPhoto = bag.evidence.weightFrom == ValueFrom.photo && kg != null && kg == bag.evidence.weightKg;

    return StepCard(
      label: name,
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              if (photo != null)
                PhotoThumb(photo: photo, alt: '$name at check-in', size: 44)
              else
                SizedBox(
                  width: 44,
                  child: Center(child: BagGlyph(color: hexColor(bag.luggage.color), size: 34)),
                ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.bodyStrong.copyWith(fontSize: 15)),
              ),
              AnimatedSwitcher(
                duration: Motion.medium,
                child: chip == null
                    ? const SizedBox.shrink()
                    : Pill(key: ValueKey(chip), label: chip!, icon: _chipIcon(bag.evidence.tagFrom)),
              ),
            ],
          ),
          const SizedBox(height: 12),
          TextField(
            controller: controller,
            focusNode: focusNode,
            keyboardType: TextInputType.number,
            textInputAction: TextInputAction.done,
            inputFormatters: [TagNumberFormatter()],
            onChanged: (_) => onChanged(),
            onTapOutside: (_) => FocusManager.instance.primaryFocus?.unfocus(),
            style: t.mono(size: 19, weight: FontWeight.w600).copyWith(letterSpacing: 1.4),
            decoration: InputDecoration(
              labelText: 'Tag number for $name',
              hintText: '0 000 000000',
              errorText: invalid ? 'Tag numbers have 10 digits.' : null,
              helperText: invalid ? null : helper,
              suffixIcon: Padding(
                padding: const EdgeInsets.only(right: 4),
                child: CircleButton(
                  icon: Icons.qr_code_scanner_rounded,
                  label: 'Scan the stub for $name',
                  onPressed: onScan,
                  flat: true,
                  color: c.accent,
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: weight,
            focusNode: weightFocus,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            textInputAction: TextInputAction.done,
            onChanged: (_) => onChanged(),
            onTapOutside: (_) => FocusManager.instance.primaryFocus?.unfocus(),
            style: t.mono(size: 17, weight: FontWeight.w600),
            decoration: InputDecoration(
              labelText: 'Weight of $name on the desk scale',
              hintText: bag.evidence.homeWeightKg != null ? jsNumberString(bag.evidence.homeWeightKg!) : '23.4',
              prefixIcon: const Icon(Icons.scale_outlined),
              suffixIcon: Padding(
                padding: const EdgeInsets.only(right: 14),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (fromPhoto) ...[const Pill(label: 'From the photo', icon: Icons.auto_awesome_outlined), const SizedBox(width: 8)],
                    Text('kg', style: t.small.copyWith(color: c.text3)),
                  ],
                ),
              ),
              suffixIconConstraints: const BoxConstraints(minHeight: 0, minWidth: 0),
              errorText: kg != null && kg.isNaN ? 'Enter the weight in kilograms, for example 23.4.' : null,
            ),
          ),
        ],
      ),
    );
  }

  static IconData? _chipIcon(ValueFrom? from) => switch (from) {
    ValueFrom.photo => Icons.auto_awesome_outlined,
    ValueFrom.scan => Icons.qr_code_scanner_rounded,
    ValueFrom.typed => Icons.keyboard_outlined,
    null => null,
  };
}

/// A bag to give a scanned stub to: its check-in photo or glyph, its name, and the number it would replace.
class _BagChoice extends StatelessWidget {
  const _BagChoice({required this.bag, required this.onTap});

  final RecordedBag bag;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final t = context.t;
    final photo = bag.evidence.photos.where((p) => p.kind == PhotoKind.bag).firstOrNull;
    final tag = bag.evidence.tagNumber ?? '';
    return AppCard(
      onTap: onTap,
      padding: const EdgeInsets.all(12),
      radius: 18,
      child: Row(
        children: [
          if (photo != null)
            PhotoThumb(photo: photo, alt: '${bag.luggage.name} at check-in', size: 56)
          else
            SizedBox(
              width: 56,
              child: Center(child: BagGlyph(color: hexColor(bag.luggage.color), size: 44)),
            ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(bag.luggage.name, style: t.bodyStrong),
                Text(
                  tag.isNotEmpty ? 'Replaces ${formatBaggageTag(tag)}' : 'No stub yet',
                  style: t.mono(size: 13, weight: FontWeight.w500, color: c.text3),
                ),
              ],
            ),
          ),
          Icon(Icons.chevron_right_rounded, color: c.text3),
        ],
      ),
    );
  }
}

/// Where the phone is, and what the record will say about it.
class _LocationLine extends StatelessWidget {
  const _LocationLine({required this.location, required this.onRetry});

  final LocationState location;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final t = context.t;
    Widget line(IconData icon, Color color, String text, {Widget? action}) => Row(
      children: [
        Icon(icon, size: 18, color: color),
        const SizedBox(width: 8),
        Expanded(
          child: Text(text, style: t.small.copyWith(color: color)),
        ),
        ?action,
      ],
    );
    return switch (location) {
      Locating() => line(Icons.my_location_rounded, c.text3, 'Finding where you are…'),
      LocationOff() => line(
        Icons.location_off_outlined,
        c.text3,
        'Location is off. The record will say it has no location.',
        action: AppButton.quiet(label: 'Try again', onPressed: onRetry),
      ),
      LocationFound(:final distance) => () {
        final far = distance != null && distance.km > airportRadiusKm;
        return line(
          Icons.location_on_outlined,
          far ? c.warn : c.success,
          distance == null
              ? 'Location found: the record will show where it was made.'
              : far
              ? 'About ${distance.km.round()} km from ${distance.code}. Record your bags at the desk if you can.'
              : 'At ${distance.code}: the record will show where it was made.',
        );
      }(),
    };
  }
}
