import 'dart:convert';

import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/product.dart';
import '../../ui/ui.dart';
import '../../utils/item_photos.dart';
import '../../utils/money.dart';
import '../customs/advisor.dart';

/// The paper-white behind a product's picture, so cut-out product shots
/// sit on something in either scheme.
const productImageBackground = Color(0xFFF3F1EA);

/// The bytes of a `data:` URL, or null when [url] isn't one. The scan page
/// keeps the frame a barcode was read in as one, as the Capacitor app did.
Uint8List? dataUrlBytes(String url) {
  if (!url.startsWith('data:')) return null;
  final comma = url.indexOf(',');
  if (comma == -1) return null;
  final payload = url.substring(comma + 1);
  try {
    return url.substring(5, comma).endsWith(';base64')
        ? base64Decode(payload)
        : Uint8List.fromList(utf8.encode(Uri.decodeComponent(payload)));
  } on FormatException {
    return null;
  } on ArgumentError {
    return null;
  }
}

/// Decoded `data:` URLs, so a rebuild shows the same image instead of decoding it again.
final _dataUrls = <String, Uint8List?>{};

Uint8List? _cachedDataUrl(String url) {
  if (_dataUrls.containsKey(url)) return _dataUrls[url];
  if (_dataUrls.length > 48) _dataUrls.remove(_dataUrls.keys.first);
  return _dataUrls[url] = dataUrlBytes(url);
}

/// A product's picture in a rounded tile: the photo taken of it when it has
/// one, else the frame it was scanned in, else [icon] on [background]. A
/// picture that can't be loaded shows the icon too. Decorative unless
/// [semanticLabel] names it.
class ProductThumb extends ConsumerWidget {
  const ProductThumb({
    super.key,
    required this.product,
    this.size = 52,
    this.radius = 15,
    this.icon = Icons.inventory_2_outlined,
    this.iconSize,
    this.background,
    this.iconColor,
    this.semanticLabel,
  });

  final Product product;
  final double size;
  final double radius;
  final IconData icon;
  final double? iconSize;

  /// Behind the icon; `surface2` by default.
  final Color? background;
  final Color? iconColor;

  /// Names the picture for screen readers, when there is one.
  final String? semanticLabel;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final fallback = ColoredBox(
      color: background ?? c.surface2,
      child: Center(
        child: Icon(icon, size: iconSize ?? size * 0.46, color: iconColor ?? c.text3),
      ),
    );
    final picture = _picture(context, ref, fallback);
    final tile = ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: SizedBox.square(
        dimension: size,
        child: AnimatedSwitcher(
          duration: Motion.medium,
          child: picture == null
              ? KeyedSubtree(key: const ValueKey('icon'), child: fallback)
              : ColoredBox(key: const ValueKey('picture'), color: productImageBackground, child: picture),
        ),
      ),
    );
    if (picture == null || semanticLabel == null) return ExcludeSemantics(child: tile);
    return Semantics(container: true, image: true, label: semanticLabel, excludeSemantics: true, child: tile);
  }

  Widget? _picture(BuildContext context, WidgetRef ref, Widget fallback) {
    final cacheWidth = (size * MediaQuery.devicePixelRatioOf(context)).round();
    Widget failed(BuildContext context, Object error, StackTrace? stack) => fallback;
    if (product.photoId case final id?) {
      final photo = ref.watch(itemPhotoProvider(id)).value;
      if (photo != null) {
        return Image.memory(photo, fit: BoxFit.cover, cacheWidth: cacheWidth, gaplessPlayback: true, errorBuilder: failed);
      }
    }
    final url = product.imageUrl;
    final bytes = url != null && url.startsWith('data:') ? _cachedDataUrl(url) : null;
    if (bytes == null) return null;
    return Image.memory(bytes, fit: BoxFit.cover, cacheWidth: cacheWidth, gaplessPlayback: true, errorBuilder: failed);
  }
}

/// One packed item in the bag's list: its picture, name and details, its
/// customs and security chips, and steppers for how many are packed.
///
/// Tapping the quantity lets it be typed in. At one, the minus becomes a
/// bin that takes the item out; swiping the row left offers the details
/// and removing it, whatever the quantity. [onDelete] removes at once:
/// callers offer the undo.
class ProductItem extends StatefulWidget {
  const ProductItem({
    super.key,
    required this.product,
    required this.onDelete,
    required this.onUpdateQuantity,
    this.customsTags = const [],
    this.ruleTags = const [],
    this.onOpen,
  });

  final Product product;
  final List<ProductCustomsTag> customsTags;

  /// What airport security or the airline will object to, shown after the customs tags.
  final List<ProductCustomsTag> ruleTags;

  /// Removes the product straight away; callers offer an undo.
  final ValueChanged<String> onDelete;
  final void Function(String productId, int quantity) onUpdateQuantity;

  /// Opens the item's details: value, weight, photo.
  final ValueChanged<String>? onOpen;

  @override
  State<ProductItem> createState() => _ProductItemState();
}

class _ProductItemState extends State<ProductItem> {
  final _quantity = TextEditingController();
  final _focus = FocusNode();
  bool _editing = false;

  /// Bumped whenever the quantity changes after the row was built, to replay the pop.
  int _bump = 0;

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (!_focus.hasFocus) _commit();
    });
  }

  @override
  void didUpdateWidget(ProductItem old) {
    super.didUpdateWidget(old);
    if (old.product.quantity != widget.product.quantity) _bump++;
  }

  @override
  void dispose() {
    _quantity.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _startEditing() {
    _quantity.value = TextEditingValue(
      text: '${widget.product.quantity}',
      selection: TextSelection(baseOffset: 0, extentOffset: '${widget.product.quantity}'.length),
    );
    setState(() => _editing = true);
  }

  /// Keeps a typed quantity, as `parseInt` read it: the leading digits. Zero
  /// takes the item out, with the undo; anything else puts the old one back.
  void _commit() {
    if (!_editing) return;
    final digits = RegExp(r'^\s*(\d+)').firstMatch(_quantity.text)?.group(1);
    final value = digits == null ? null : int.tryParse(digits);
    setState(() => _editing = false);
    if (value == null || value == widget.product.quantity) return;
    if (value == 0) {
      widget.onDelete(widget.product.id);
    } else {
      widget.onUpdateQuantity(widget.product.id, value);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final t = context.t;
    final product = widget.product;
    final unresolved = product.resolved == false;
    final lead = widget.customsTags.firstOrNull;
    final tone = lead == null ? null : customsTone(c, lead.color.name);
    final subtitle = unresolved
        ? 'Not in the product database'
        : [product.brand, if (product.name != product.description) product.description].nonNulls.where((s) => s.isNotEmpty).join(' · ');
    final details = [
      if (product.hasBarcode && product.name != product.barcode) product.barcode,
      if ((product.value, product.currency) case (final value?, final currency?) when currency.isNotEmpty) formatMoney(value, currency),
    ].join(' · ');
    final open = widget.onOpen == null ? null : () => widget.onOpen!(product.id);
    final chips = [...widget.customsTags, ...widget.ruleTags];

    final text = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(product.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: t.bodyStrong.copyWith(fontSize: 15, height: 1.3)),
        if (subtitle.isNotEmpty)
          Text(
            subtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: t.small.copyWith(color: unresolved ? c.warn : c.text2, height: 1.4),
          ),
        if (details.isNotEmpty) ...[
          const SizedBox(height: 2),
          Text(
            details,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: t.mono(size: 11, weight: FontWeight.w500, color: c.text3).copyWith(letterSpacing: 0.22),
          ),
        ],
      ],
    );

    final card = Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: c.line),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          GestureDetector(
            onTap: open,
            child: ProductThumb(
              product: product,
              icon: unresolved ? Icons.help_outline_rounded : Icons.inventory_2_outlined,
              background: tone?.bg,
              iconColor: unresolved ? c.warn : tone?.fg,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (open == null)
                  text
                else
                  Semantics(
                    container: true,
                    button: true,
                    label: 'Details of ${product.name}',
                    value: [subtitle, details].where((s) => s.isNotEmpty).join(', '),
                    onTap: open,
                    excludeSemantics: true,
                    child: Pressable(
                      onTap: open,
                      scale: 0.99,
                      borderRadius: BorderRadius.circular(8),
                      child: SizedBox(width: double.infinity, child: text),
                    ),
                  ),
                if (chips.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 5,
                    runSpacing: 5,
                    children: [for (final tag in chips) CustomsChip(label: tag.label, color: tag.color.name)],
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 8),
          _stepper(c, t),
        ],
      ),
    );

    return SwipeActions(
      label: product.name,
      radius: 20,
      actions: [
        if (open != null) AppAction(label: 'Details', icon: Icons.tune_rounded, onSelect: open),
        AppAction(label: 'Remove', icon: Icons.delete_outline_rounded, danger: true, onSelect: () => widget.onDelete(product.id)),
      ],
      child: card,
    );
  }

  /// More on top, how many in the middle, fewer (or the bin, at one) below:
  /// upright, so the name, details and chips keep the card's width.
  Widget _stepper(AppColors c, AppText t) {
    final product = widget.product;
    final one = product.quantity <= 1;
    final fewer = AnimatedSwitcher(
      duration: Motion.fast,
      transitionBuilder: (child, animation) => ScaleTransition(scale: animation, child: child),
      child: one
          ? _StepButton(
              key: const ValueKey('remove'),
              icon: Icons.delete_outline_rounded,
              label: 'Remove product',
              color: c.danger,
              onTap: () => widget.onDelete(product.id),
            )
          : _StepButton(
              key: const ValueKey('decrease'),
              icon: Icons.remove_rounded,
              label: 'Decrease',
              onTap: () => widget.onUpdateQuantity(product.id, product.quantity - 1),
            ),
    );
    return Container(
      width: 44,
      decoration: BoxDecoration(color: c.surface2, borderRadius: BorderRadius.circular(14)),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _StepButton(icon: Icons.add_rounded, label: 'Increase', onTap: () => widget.onUpdateQuantity(product.id, product.quantity + 1)),
          if (_editing)
            Container(
              width: 44,
              height: 32,
              decoration: BoxDecoration(
                color: c.tintOver(c.accent, 0.12, on: c.surface2),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Semantics(
                label: 'Quantity',
                child: TextField(
                  controller: _quantity,
                  focusNode: _focus,
                  autofocus: true,
                  textAlign: TextAlign.center,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(4)],
                  textInputAction: TextInputAction.done,
                  style: t.mono(size: 15),
                  onSubmitted: (_) => _commit(),
                  onTapOutside: (_) => _focus.unfocus(),
                  decoration: const InputDecoration(
                    filled: false,
                    isCollapsed: true,
                    contentPadding: EdgeInsets.symmetric(vertical: 6),
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                  ),
                ),
              ),
            )
          else
            Semantics(
              container: true,
              button: true,
              label: 'Quantity ${product.quantity}, edit',
              onTap: _startEditing,
              excludeSemantics: true,
              child: Pressable(
                onTap: _startEditing,
                scale: 0.92,
                borderRadius: BorderRadius.circular(8),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minWidth: 44, minHeight: 32),
                  child: Center(
                    child: _Bump(
                      bump: _bump,
                      child: Text('${product.quantity}', style: t.mono(size: 15)),
                    ),
                  ),
                ),
              ),
            ),
          fewer,
        ],
      ),
    );
  }
}

/// A square stepper button, named for screen readers.
class _StepButton extends StatelessWidget {
  const _StepButton({super.key, required this.icon, required this.label, required this.onTap, this.color});

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Color? color;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: label,
    excludeFromSemantics: true,
    child: Semantics(
      container: true,
      button: true,
      label: label,
      onTap: onTap,
      excludeSemantics: true,
      child: Pressable(
        onTap: onTap,
        scale: 0.88,
        borderRadius: BorderRadius.circular(14),
        child: SizedBox.square(dimension: 44, child: Icon(icon, size: 19, color: color ?? context.c.text)),
      ),
    ),
  );
}

/// Pops its child up and back each time [bump] changes, as the count does
/// when it goes up or down (`lo-bump`). Still when motion is reduced.
class _Bump extends StatelessWidget {
  const _Bump({required this.bump, required this.child});

  final int bump;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (bump == 0 || Motion.reduced(context)) return child;
    return TweenAnimationBuilder<double>(
      key: ValueKey(bump),
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 380),
      builder: (context, t, child) {
        // Up to 1.3 at a third of the way, then a springy settle.
        final scale = t < 0.35 ? 1 + 0.3 * Curves.easeOut.transform(t / 0.35) : 1 + 0.3 * (1 - Motion.pop.transform((t - 0.35) / 0.65));
        return Transform.scale(scale: scale, child: child);
      },
      child: child,
    );
  }
}
