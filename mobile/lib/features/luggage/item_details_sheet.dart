import 'dart:async';

import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/ids.dart';
import '../../core/providers.dart';
import '../../core/time.dart';
import '../../data/trips_repository.dart';
import '../../models/product.dart';
import '../../ui/ui.dart';
import '../../utils/money.dart';
import '../../utils/product_lookup.dart';
import '../allowance/liquids.dart';
import '../allowance/net_content.dart';
import '../allowance/weights.dart';
import '../tag_guard/camera/camera_capture.dart';
import 'product_credit.dart';
import 'product_item.dart';

/// Opens the details of one packed item: what it cost and when it was
/// bought (for a claim or customs), its weight and volume (for the
/// airline's limits), and a photo of it or its receipt. Each opening starts
/// from what is saved. Does nothing when the item is no longer in the bag.
Future<void> showItemDetailsSheet(BuildContext context, {required String luggageId, required String productId}) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final exists = container.read(tripsRepositoryProvider).luggageById(luggageId)?.products.any((p) => p.id == productId) ?? false;
  if (!exists) return;
  await showAppSheet<void>(context, (_) => ItemDetailsSheet(luggageId: luggageId, productId: productId));
}

/// A whole number above zero and below [max]; null when empty, NaN otherwise.
double? parseWhole(String text, double max) {
  final trimmed = text.trim().replaceFirst(',', '.');
  if (trimmed.isEmpty) return null;
  final value = double.tryParse(trimmed);
  return value != null && value.isFinite && value > 0 && value < max ? value.roundToDouble() : double.nan;
}

const _weightHint = {
  WeightSource.entered: '',
  WeightSource.pack: 'from the pack size',
  WeightSource.typical: 'typical for this kind of item',
  WeightSource.guess: 'a guess',
};

bool _isNaN(double? value) => value != null && value.isNaN;

/// `649.9` as the field shows it: `649.9`, and `710` without a decimal point.
String _numberText(double? value) {
  if (value == null) return '';
  return value == value.roundToDouble() ? value.round().toString() : value.toString();
}

/// What the app knows about one packed item beyond its name: what it cost and
/// when it was bought (for a claim or customs), its weight and volume (for
/// the airline's limits), and a photo of it or its receipt.
///
/// Leaving keeps every valid field and drops the invalid ones; Done won't
/// close while a field can't be read. Photo changes are saved straight away,
/// so the item never points at a deleted photo.
class ItemDetailsSheet extends ConsumerStatefulWidget {
  const ItemDetailsSheet({super.key, required this.luggageId, required this.productId});

  final String luggageId;
  final String productId;

  @override
  ConsumerState<ItemDetailsSheet> createState() => _ItemDetailsSheetState();
}

class _ItemDetailsSheetState extends ConsumerState<ItemDetailsSheet> {
  /// The item as it was when the sheet opened.
  late final Product? _product = ref
      .read(tripsRepositoryProvider)
      .luggageById(widget.luggageId)
      ?.products
      .firstWhereOrNull((p) => p.id == widget.productId);

  late final _name = TextEditingController(text: _product?.name ?? '');
  late final _value = TextEditingController(text: _numberText(_product?.value));
  late final _weight = TextEditingController(text: _numberText(_product?.weightGrams));
  late final _volume = TextEditingController(text: _numberText(_product?.volumeMl));
  late String _currency = _product?.currency ?? defaultCurrency(ref.read(luggagesProvider));
  late String? _purchasedAt = _product?.purchasedAt;
  late final _date = TextEditingController(text: _dateText(_purchasedAt));
  late bool _boughtOnTrip = _product?.boughtOnTrip ?? false;
  late String? _photoId = _product?.photoId;
  String? _error;
  bool _cameraOpen = false;

  /// Bumped on each opening: a fresh camera shows itself as it is first built.
  int _cameraSession = 0;
  bool _left = false;

  @override
  void initState() {
    super.initState();
    for (final field in [_name, _value, _weight, _volume]) {
      field.addListener(_changed);
    }
  }

  void _changed() => setState(() {});

  @override
  void dispose() {
    for (final field in [_name, _value, _weight, _volume, _date]) {
      field.dispose();
    }
    super.dispose();
  }

  double? get _amount => parseAmount(_value.text, currency: _currencyCode);
  double? get _grams => parseWhole(_weight.text, 100000);
  double? get _ml => parseWhole(_volume.text, 100000);
  String get _currencyCode => _currency.trim().toUpperCase();

  bool get _invalidName => _name.text.trim().isEmpty;
  bool get _invalidValue => _isNaN(_amount);
  bool get _invalidCurrency => _amount != null && !isCurrencyCode(_currencyCode);
  bool get _invalidWeight => _isNaN(_grams);
  bool get _invalidVolume => _isNaN(_ml);
  bool get _invalid => _invalidName || _invalidValue || _invalidCurrency || _invalidWeight || _invalidVolume;

  /// Keeps every valid field and drops the invalid ones.
  void _save() {
    final product = _product;
    if (product == null) return;
    final amount = _amount;
    final valueKept = _invalidValue || _invalidCurrency;
    Product next(Product p) => p.copyWith(
      name: _name.text.trim().isEmpty ? p.name : _name.text.trim(),
      value: valueKept ? p.value : amount,
      currency: amount != null && !valueKept ? _currencyCode : p.currency,
      purchasedAt: _purchasedAt == null || _purchasedAt!.isEmpty ? null : _purchasedAt,
      boughtOnTrip: _boughtOnTrip ? true : null,
      weightGrams: _invalidWeight ? p.weightGrams : _grams,
      volumeMl: _invalidVolume ? p.volumeMl : _ml,
      photoId: _photoId,
    );
    final repository = ref.read(tripsRepositoryProvider);
    final current = repository.luggageById(widget.luggageId)?.products.firstWhereOrNull((p) => p.id == product.id);
    // Gone meanwhile, or nothing changed: nothing to write.
    if (current == null || const DeepCollectionEquality().equals(next(current).toJson(), current.toJson())) return;
    repository.updateProduct(widget.luggageId, product.id, next);
    final name = next(current).name;
    if (name != current.name) ref.read(productNamesProvider).remember(product.barcode, name);
  }

  void _done() {
    if (_invalid) {
      HapticFeedback.heavyImpact();
      return;
    }
    Navigator.of(context).maybePop();
  }

  void _onLeave() {
    if (_left) return;
    _left = true;
    _save();
  }

  Future<void> _keepPhoto(CapturedMedia media) async {
    final product = _product;
    if (product == null) return;
    setState(() => _error = null);
    try {
      // Read before the photo is saved: the sheet may be closed meanwhile,
      // and the item still points at its new photo.
      final repository = ref.read(tripsRepositoryProvider);
      final photos = ref.read(appStorageProvider).itemPhotos;
      final id = generateId();
      await photos.save(id, media.bytes);
      // Photo changes are saved straight away, so the item never points at a deleted photo.
      repository.updateProduct(widget.luggageId, product.id, (p) => p.copyWith(photoId: id));
      final old = _photoId;
      if (old != null) unawaited(photos.delete([old]));
      if (mounted) setState(() => _photoId = id);
    } catch (err) {
      final message = err.toString();
      if (mounted) setState(() => _error = message.isEmpty ? 'Could not save that photo.' : message);
    }
  }

  void _removePhoto() {
    final product = _product;
    final old = _photoId;
    if (product == null || old == null) return;
    unawaited(ref.read(appStorageProvider).itemPhotos.delete([old]));
    setState(() => _photoId = null);
    ref.read(tripsRepositoryProvider).updateProduct(widget.luggageId, product.id, (p) => p.copyWith(photoId: null));
  }

  Future<void> _pickDate() async {
    final now = ref.read(clockProvider)();
    final today = DateTime(now.year, now.month, now.day);
    final current = parseIso(_purchasedAt);
    final picked = await showDatePicker(
      context: context,
      initialDate: current == null || current.isAfter(today) ? today : current,
      firstDate: DateTime(1970),
      lastDate: today,
      helpText: 'Bought on',
    );
    if (picked != null && mounted) _setPurchasedAt(isoDate(picked));
  }

  void _setPurchasedAt(String? date) {
    _date.text = _dateText(date);
    setState(() => _purchasedAt = date);
  }

  /// `2025-06-14` as the phone writes dates: `Jun 14, 2025`.
  static String _dateText(String? date) {
    final parsed = parseIso(date);
    return parsed == null ? '' : DateFormat.yMMMd().format(parsed);
  }

  @override
  Widget build(BuildContext context) {
    final product = _product;
    if (product == null) return AppSheet(title: 'Item', onClose: () => Navigator.of(context).maybePop());
    final c = context.c;
    final t = context.t;

    final estimate = itemWeight(product.copyWith(weightGrams: null));
    final packMl = parseNetContent(product.netContent)?.ml;
    final showVolume = product.volumeMl != null || isLiquid(product);
    final code = _currencyCode;
    final currencies = commonCurrencies.contains(code) ? commonCurrencies : [code, ...commonCurrencies];
    final title = _name.text.trim().isEmpty ? product.name : _name.text.trim();

    InputDecoration field(String label, {String? helper, String? error, String? hint, String? suffix}) => InputDecoration(
      labelText: label,
      helperText: error == null ? helper : null,
      helperMaxLines: 3,
      errorText: error,
      errorMaxLines: 3,
      hintText: hint,
      suffixText: suffix,
      suffixStyle: t.mono(size: 14, weight: FontWeight.w500, color: c.text3),
    );

    final sheet = AppSheet(
      title: product.name,
      subtitle: product.hasBarcode ? product.barcode : 'Added by photo or by name',
      onClose: () => Navigator.of(context).maybePop(),
      actions: [AppButton(label: 'Done', large: true, expand: true, onPressed: _done)],
      children: [
        if (_error != null) ...[
          Notice(message: _error!, tone: NoticeTone.error, onClose: () => setState(() => _error = null)),
          const SizedBox(height: 18),
        ],
        _PhotoRow(
          product: product.copyWith(photoId: _photoId),
          hasPhoto: _photoId != null,
          onTake: () => setState(() {
            _cameraOpen = true;
            _cameraSession++;
          }),
          onRemove: _removePhoto,
        ),
        const SizedBox(height: 22),
        TextField(
          controller: _name,
          textCapitalization: TextCapitalization.sentences,
          textInputAction: TextInputAction.next,
          decoration: field('Name', error: _invalidName ? 'Give the item a name.' : null),
        ),
        const SizedBox(height: 18),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: TextField(
                controller: _value,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                textInputAction: TextInputAction.next,
                style: t.mono(size: 16, weight: FontWeight.w500),
                decoration: field(
                  'Value of one',
                  helper: 'What it cost, or would cost to replace.',
                  error: _invalidValue ? 'Enter an amount, for example 49.90.' : null,
                ),
              ),
            ),
            const SizedBox(width: 10),
            SizedBox(
              width: 116,
              child: DropdownButtonFormField<String>(
                initialValue: code,
                isExpanded: true,
                menuMaxHeight: 320,
                borderRadius: BorderRadius.circular(16),
                dropdownColor: c.menu,
                style: t.mono(size: 16, weight: FontWeight.w500),
                decoration: field('Currency', error: _invalidCurrency ? 'Pick one' : null),
                items: [for (final code in currencies) DropdownMenuItem(value: code, child: Text(code))],
                onChanged: (value) {
                  if (value != null) setState(() => _currency = value);
                },
              ),
            ),
          ],
        ),
        const SizedBox(height: 18),
        TextField(
          readOnly: true,
          onTap: _pickDate,
          controller: _date,
          decoration: field('Bought on', helper: 'Airlines take the age of an item into account.').copyWith(
            suffixIcon: _purchasedAt == null
                ? Icon(Icons.calendar_today_rounded, size: 18, color: c.text3)
                : IconButton(
                    tooltip: 'Clear the date',
                    icon: Icon(Icons.close_rounded, size: 18, color: c.text3),
                    onPressed: () => _setPurchasedAt(null),
                  ),
          ),
        ),
        const SizedBox(height: 10),
        SwitchRow(
          title: 'Bought on this trip',
          subtitle: 'Counts towards the duty-free limits when you go home.',
          value: _boughtOnTrip,
          onChanged: (value) => setState(() => _boughtOnTrip = value),
        ),
        const SizedBox(height: 14),
        _pair(
          TextField(
            controller: _weight,
            keyboardType: TextInputType.number,
            style: t.mono(size: 16, weight: FontWeight.w500),
            decoration: field(
              'Weight of one',
              hint: _numberText(estimate.grams),
              suffix: 'g',
              helper: 'About ${formatGrams(estimate.grams)} if left empty, ${_weightHint[estimate.source]}.',
              error: _invalidWeight ? 'Grams, for example 350.' : null,
            ),
          ),
          showVolume
              ? TextField(
                  controller: _volume,
                  keyboardType: TextInputType.number,
                  style: t.mono(size: 16, weight: FontWeight.w500),
                  decoration: field(
                    'Volume',
                    hint: packMl?.toString(),
                    suffix: 'ml',
                    helper: packMl != null ? '$packMl ml from the pack size.' : 'For the 100 ml rule.',
                    error: _invalidVolume ? 'Millilitres, for example 100.' : null,
                  ),
                )
              : null,
        ),
        if (fromProductDatabase(product)) ...[const SizedBox(height: 10), ProductCredit(barcode: product.barcode)],
      ],
    );

    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) _onLeave();
      },
      child: Stack(
        children: [
          sheet,
          Positioned(
            left: 0,
            top: 0,
            child: CameraCapture(
              key: ValueKey(_cameraSession),
              open: _cameraOpen,
              onClose: () => setState(() => _cameraOpen = false),
              mode: CameraMode.photo,
              title: title,
              hint: 'The item, or its receipt.',
              onCapture: _keepPhoto,
            ),
          ),
        ],
      ),
    );
  }

  /// Two fields side by side, or the first alone; stacked when the text is large.
  Widget _pair(Widget first, Widget? second) {
    if (second == null) return first;
    return LayoutBuilder(
      builder: (context, constraints) {
        final stacked = MediaQuery.textScalerOf(context).scale(16) > 19 && constraints.maxWidth < 420;
        if (stacked) return Column(children: [first, const SizedBox(height: 18), second]);
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: first),
            const SizedBox(width: 10),
            Expanded(child: second),
          ],
        );
      },
    );
  }
}

/// The item's photo, or a placeholder, with the buttons that change it.
class _PhotoRow extends StatelessWidget {
  const _PhotoRow({required this.product, required this.hasPhoto, required this.onTake, required this.onRemove});

  final Product product;
  final bool hasPhoto;
  final VoidCallback onTake;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final t = context.t;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            DecoratedBox(
              position: DecorationPosition.foreground,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: c.line),
              ),
              child: ProductThumb(
                // Only the photo shows here, not the database's picture.
                product: product.copyWith(imageUrl: null),
                size: 76,
                radius: 18,
                semanticLabel: 'Photo of ${product.name}',
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                'A photo of the item or its receipt backs up a claim if the bag goes missing.',
                style: t.small.copyWith(color: c.text2),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: AppButton.secondary(
                label: hasPhoto ? 'Replace photo' : 'Add photo',
                icon: Icons.add_a_photo_outlined,
                expand: true,
                onPressed: onTake,
              ),
            ),
            if (hasPhoto) ...[
              const SizedBox(width: 8),
              AppButton.quiet(label: 'Remove', icon: Icons.delete_outline_rounded, onPressed: onRemove),
            ],
          ],
        ),
      ],
    );
  }
}
