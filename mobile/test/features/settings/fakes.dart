import 'package:flutter_test/flutter_test.dart';

/// Lets file work started by the page (deleting the share folders) finish,
/// since real IO doesn't run on the test's fake clock.
Future<void> settleFiles(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump();
  }
  await tester.pumpAndSettle();
}
