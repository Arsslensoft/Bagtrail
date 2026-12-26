import 'package:bagtrail/features/tag_guard/compose.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

import 'guard_test_kit.dart';

void main() {
  group('mailtoUrl', () {
    test('leaves the recipient of a letter to the traveller', () {
      expect(mailtoUrl('CCTV', 'Dear Sir'), 'mailto:?subject=CCTV&body=Dear%20Sir');
    });

    test("encodes text as the browser's encodeURIComponent does", () {
      expect(mailtoUrl('a', "it's (1) ~ ok! * ü\n"), "mailto:?subject=a&body=it's%20(1)%20~%20ok!%20*%20%C3%BC%0A");
    });
  });

  group('ExternalLinks', () {
    test('logs only the kind of link that would not open, never the letter in it', () async {
      final logged = <String?>[];
      final quiet = debugPrint;
      debugPrint = (String? message, {int? wrapWidth}) => logged.add(message);
      addTearDown(() => debugPrint = quiet);

      // There is no phone here to open it, so it fails.
      final link = mailtoUrl('CCTV', 'Booking ABC123');
      expect(await const ExternalLinks().openExternal(link), isFalse);

      expect(logged, hasLength(1));
      expect(logged.single, startsWith('Could not open a mailto link'));
      expect(logged.single, isNot(contains('ABC123')));
    });
  });

  group('contactMessage', () {
    test('says what the record is, when it was sealed, and what to check the file against', () {
      final message = contactMessage(
        contactName: 'Maria Silva',
        tripName: 'Lisbon',
        flight: 'TK1883',
        fingerprint: 'ab' * 32,
        sealedAt: '2026-10-13T08:11:58Z',
        key: '3f2a 9c1d 77e0 12ab',
        arrivals: (sealedAt: '2026-10-13T20:40:10Z', fingerprint: 'cd' * 32),
      );

      expect(message, startsWith('Hi Maria, this is the record of my checked bags for Lisbon (flight TK1883).'));
      // The time says whose clock it is from.
      expect(message, contains("Sealed at 2026-10-13 08:11 UTC by my phone's clock. Fingerprint: ${'ab' * 32}\n"));
      expect(message, contains("Signed with my phone's key: 3f2a 9c1d 77e0 12ab"));
      expect(message, contains('my checks at the carousel, sealed at 2026-10-13 20:40 UTC. Their fingerprint: ${'cd' * 32}'));
      expect(message, contains('Please keep this message and the file.'));
      expect(message, isNot(contains('http')));
    });

    test('greets nobody by name without a contact, and works without the trip’s name', () {
      final message = contactMessage(tripName: 'Rome', fingerprint: 'cd', sealedAt: '2026-10-13T08:12:04Z');
      expect(message, startsWith('This is the record of my checked bags for Rome.'));
      expect(message, contains("Sealed at 2026-10-13 08:12 UTC by my phone's clock. Fingerprint: cd"));
      expect(message, isNot(contains('Signed')));
      expect(contactMessage(tripName: '', fingerprint: 'cd', sealedAt: guardStamp), startsWith('This is the record of my checked bags. '));
    });
  });
}
