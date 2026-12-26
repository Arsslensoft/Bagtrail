import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../models/product.dart';
import '../../ui/ui.dart';
import 'product_item.dart';
import 'qr_transfer.dart';

/// Opens what a scanned bag code holds. Resolves to the items to add to
/// [targetLuggageName]'s bag when the traveller imports them, or null.
Future<List<Product>?> showQRImportSheet(BuildContext context, {required LuggageQRPayload payload, required String targetLuggageName}) =>
    showAppSheet<List<Product>>(context, (_) => QRImportSheet(payload: payload, targetLuggageName: targetLuggageName));

/// The items of another phone's bag, as its code has them.
class QRImportSheet extends StatelessWidget {
  const QRImportSheet({super.key, required this.payload, required this.targetLuggageName});

  final LuggageQRPayload payload;
  final String targetLuggageName;

  @override
  Widget build(BuildContext context) {
    final products = [for (final row in payload.rows) row.toProduct()];
    final count = products.length;

    return AppSheet(
      title: 'Import from QR Code',
      icon: Icons.qr_code_2_rounded,
      subtitle: '${payload.name} · $count product${count != 1 ? 's' : ''} into $targetLuggageName',
      actions: [
        AppButton.secondary(label: 'Cancel', large: true, expand: true, onPressed: () => Navigator.of(context).maybePop()),
        AppButton(
          label: 'Import all',
          icon: Icons.merge_rounded,
          large: true,
          expand: true,
          onPressed: products.isEmpty ? null : () => Navigator.of(context).pop(products),
        ),
      ],
      children: [
        for (final (i, product) in products.indexed) ...[
          if (i > 0) const SizedBox(height: 8),
          Rise(
            index: math.min(i, 10),
            child: _ImportRow(product: product),
          ),
        ],
      ],
    );
  }
}

class _ImportRow extends StatelessWidget {
  const _ImportRow({required this.product});

  final Product product;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final t = context.t;
    final brand = product.brand;
    final hasBrand = brand != null && brand.isNotEmpty;
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: c.surfaceRaised,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: c.line),
      ),
      child: Row(
        children: [
          ProductThumb(product: product, size: 40, radius: 12, icon: Icons.shopping_bag_outlined, iconSize: 20),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(product.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.smallStrong),
                if (hasBrand || product.hasBarcode)
                  Text.rich(
                    TextSpan(
                      children: [
                        if (hasBrand) TextSpan(text: product.hasBarcode ? '$brand · ' : brand),
                        if (product.hasBarcode)
                          TextSpan(
                            text: product.barcode,
                            style: t.mono(size: 12, weight: FontWeight.w500, color: c.text3),
                          ),
                      ],
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: t.caption.copyWith(color: c.text3),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text('×${product.quantity}', style: t.mono(size: 14, color: c.text2)),
        ],
      ),
    );
  }
}
