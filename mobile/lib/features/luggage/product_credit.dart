import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/product.dart';
import '../../ui/ui.dart';
import '../../utils/links.dart';

/// Opens the product database's site. Tests override it.
final productCreditOpenerProvider = Provider<Future<void> Function(Uri url)>((ref) => openExternalUrl);

/// Whether the product list filled the item in. Codes added by their own
/// text keep that text as their name, and items added by photo or by name
/// have no barcode.
bool fromProductDatabase(Product product) => product.hasBarcode && product.resolved == true && product.name != product.barcode;

/// A product's page, or the database's home page without a [barcode]. It
/// sends a product page on to the sister database that holds it.
Uri productCreditUrl([String? barcode]) => Uri.parse(
  barcode == null ? 'https://world.openfoodfacts.org' : 'https://world.openfoodfacts.org/product/${Uri.encodeComponent(barcode)}',
);

/// The credit, as screen readers read it.
const productCreditText = 'Product names from Open Food Facts contributors, under the Open Database License.';

/// Credits the database the product list comes from wherever its names show,
/// as its licence asks: who wrote it, under which licence, and a link to it,
/// which opens in the browser. With a [barcode], it opens that product's page.
class ProductCredit extends ConsumerWidget {
  const ProductCredit({super.key, this.barcode, this.textAlign = TextAlign.start});

  final String? barcode;
  final TextAlign textAlign;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final t = context.t;
    final url = productCreditUrl(barcode);
    Future<void> open() async {
      try {
        await ref.read(productCreditOpenerProvider)(url);
      } catch (_) {
        if (context.mounted) showAppSnack(context, "Couldn't open Open Food Facts.");
      }
    }

    return Semantics(
      container: true,
      link: true,
      linkUrl: url,
      label: productCreditText,
      onTap: () => unawaited(open()),
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => unawaited(open()),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Text.rich(
            TextSpan(
              children: [
                const TextSpan(text: 'Product names from '),
                TextSpan(
                  text: 'Open Food Facts',
                  style: TextStyle(
                    color: c.accentText,
                    decoration: TextDecoration.underline,
                    decorationColor: c.accent.withValues(alpha: 0.4),
                  ),
                ),
                const TextSpan(text: ' contributors, under the Open Database License.'),
              ],
            ),
            textAlign: textAlign,
            style: t.caption.copyWith(color: c.text3, fontSize: 12),
          ),
        ),
      ),
    );
  }
}
