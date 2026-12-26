import 'dart:convert';

import 'package:bagtrail/core/storage/app_storage.dart';
import 'package:bagtrail/core/storage/keys.dart';
import 'package:bagtrail/models/luggage.dart';
import 'package:bagtrail/models/trip.dart';
import 'package:bagtrail/ui/ui.dart';
import 'package:bagtrail/utils/share_file.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../../helpers/test_app.dart';

/// A tall phone screen, 400 by 1400 points, so most of a page is on screen
/// without scrolling, and taps land on what they aim at.
void useTallPhone(WidgetTester tester) {
  tester.view.physicalSize = const Size(1200, 4200);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
}

/// Storage in memory holding [trips] and [luggages], and any other [records].
AppStorage seededStorage({List<Trip> trips = const [], List<Luggage> luggages = const [], Map<String, String> records = const {}}) =>
    memoryStorage({
      StorageKeys.trips: jsonEncode([for (final trip in trips) trip.toJson()]),
      StorageKeys.luggages: jsonEncode([for (final luggage in luggages) luggage.toJson()]),
      ...records,
    });

/// Stands in for the share sheet and keeps what was shared.
class FakeSharer extends FileSharer {
  FakeSharer() : super(AppStorage.memory());

  final List<({String fileName, String json, ShareCopy copy})> saved = [];

  Override get asOverride => fileSharerProvider.overrideWithValue(this);

  @override
  Future<ShareResult> saveJsonFile(String fileName, String json, ShareCopy copy, {Rect? origin}) async {
    saved.add((fileName: fileName, json: json, copy: copy));
    return ShareResult.shared;
  }
}

/// The text field labelled [label].
Finder fieldOf(String label) => find.widgetWithText(TextField, label);

/// What the field labelled [label] holds.
String textOf(WidgetTester tester, String label) => tester.widget<TextField>(fieldOf(label)).controller!.text;

/// The swipe row (or card) named [label].
Finder rowOf(String label) => find.ancestor(of: find.text(label).first, matching: find.byType(SwipeActions)).first;

/// Opens the row named [label] with a long press, as a finger swiping it
/// would, and taps its [action].
Future<void> tapRowAction(WidgetTester tester, String label, String action) async {
  final row = rowOf(label);
  await tester.longPress(row);
  await tester.pumpAndSettle();
  await tester.tap(find.descendant(of: row, matching: find.text(action)));
  await tester.pumpAndSettle();
}

/// The [label] button in the open bottom sheet, like a confirmation's "Delete".
Finder inSheet(String label) => find.descendant(of: find.byType(BottomSheet), matching: find.text(label));

/// Where the router is.
String locationOf(GoRouter router) => router.state.uri.path;

/// Clocks show 24 hours until the test ends, so times read `10:00` and the
/// time picker has no AM and PM to set.
void use24HourClock(WidgetTester tester) {
  tester.platformDispatcher.alwaysUse24HourFormatTestValue = true;
  addTearDown(tester.platformDispatcher.clearAlwaysUse24HourTestValue);
}

/// Picks [day] of the month on show (moving [months] ahead first) and
/// [hour]:[minute] in the date and time field labelled [label], when it is
/// empty. Needs [use24HourClock].
Future<void> pickDateTime(
  WidgetTester tester,
  String label, {
  required int day,
  required int hour,
  required int minute,
  int months = 0,
}) async {
  final field = find.ancestor(of: find.text(label), matching: find.byType(InputDecorator)).first;
  await tester.tap(find.descendant(of: field, matching: find.text('Pick a date and time')));
  await tester.pumpAndSettle();
  for (var i = 0; i < months; i++) {
    await tester.tap(find.byTooltip('Next month'));
    await tester.pumpAndSettle();
  }
  await tester.tap(find.text('$day'));
  await tester.tap(find.text('OK'));
  await tester.pumpAndSettle();
  await tester.tap(find.byTooltip('Switch to text input mode'));
  await tester.pumpAndSettle();
  final inputs = find.descendant(of: find.byType(Dialog), matching: find.byType(TextField));
  await tester.enterText(inputs.at(0), '$hour'.padLeft(2, '0'));
  await tester.enterText(inputs.at(1), '$minute'.padLeft(2, '0'));
  await tester.tap(find.text('OK'));
  await tester.pumpAndSettle();
}
