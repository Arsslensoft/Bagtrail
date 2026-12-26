import 'package:bagtrail/features/luggage/product_item.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/fixtures.dart';
import '../../helpers/test_app.dart';

void main() {
  group('ProductThumb', () {
    /// The address the thumbnail of an item pictured at [url] fetches, or null when it fetches none.
    Future<String?> fetched(WidgetTester tester, String url) async {
      await pumpScreen(
        tester,
        Center(
          child: ProductThumb(
            product: makeProduct(change: (p) => p.copyWith(imageUrl: url)),
          ),
        ),
      );
      final images = find.byType(Image);
      if (images.evaluate().isEmpty) return null;
      var provider = tester.widget<Image>(images.first).image;
      if (provider is ResizeImage) provider = provider.imageProvider;
      return provider is NetworkImage ? provider.url : null;
    }

    for (final url in ['https://tracker.example/pixel.gif?bag=1', 'https://images.openfoodfacts.org/images/products/1.jpg']) {
      testWidgets('fetches nothing from $url, and shows the icon', (tester) async {
        expect(await fetched(tester, url), isNull);
        expect(find.byIcon(Icons.inventory_2_outlined), findsOneWidget);
      });
    }
  });
}
