import 'package:bagtrail/features/tag_guard/i18n.dart';
import 'package:flutter_test/flutter_test.dart';

// Distinctive values, so a placeholder left out of a translation is caught.
const time = 'T-0812';

/// Every field of the card, with the functions called with test values, and the values each must contain.
Map<String, (String, List<String>)> emergencyFields(EmergencyStrings s) => {
  'title': (s.title, []),
  'innocent': (s.innocent, []),
  'recorded': (s.recorded(time: time), [time]),
  'fingerprint': (s.fingerprint(fingerprint: 'FP-123'), ['FP-123']),
  'copySentTo': (s.copySentTo(name: 'Maria'), ['Maria']),
  'myBags': (s.myBags, []),
  'tagNumber': (s.tagNumber, []),
  'weight': (s.weight, []),
  'showRecord': (s.showRecord, []),
  'cctv': (s.cctv(flight: 'TK1883', date: 'D-1013', airport: 'IST-AIRPORT'), ['TK1883', 'D-1013', 'IST-AIRPORT']),
  'rights': (s.rights, []),
};

Map<String, (String, List<String>)> reportFields(ReportStrings s) => {
  'title': (s.title, []),
  'notice': (s.notice(time: time), [time]),
  'notAirlineDocument': (s.notAirlineDocument, []),
  'passengerAndFlight': (s.passengerAndFlight, []),
  'passenger': (s.passenger, []),
  'flight': (s.flight, []),
  'departure': (s.departure, []),
  'checkedBags': (s.checkedBags, []),
  'checkInDesk': (s.checkInDesk, []),
  'location': (s.location, []),
  'tagNumber': (s.tagNumber, []),
  'tagIssuedBy': (s.tagIssuedBy, []),
  'weightAtCheckIn': (s.weightAtCheckIn, []),
  'weightAtHome': (s.weightAtHome, []),
  'noAirportPhotos': (s.noAirportPhotos, []),
  'howToRecognise': (s.howToRecognise, []),
  'closure': (s.closure, []),
  'packedContents': (s.packedContents, []),
  'video': (s.video, []),
  'atTheCarousel': (s.atTheCarousel, []),
  'signature': (s.signature, []),
  'signedByPhone': (s.signedByPhone(key: 'KEY-123'), ['KEY-123']),
  'signatureShows': (s.signatureShows, []),
  'phoneTime': (s.phoneTime, []),
  'notSigned': (s.notSigned, []),
  'fingerprint': (s.fingerprint, []),
};

void expectComplete(Map<String, (String, List<String>)> fields) {
  for (final MapEntry(key: key, value: (text, placeholders)) in fields.entries) {
    expect(text.trim(), isNot(''), reason: key);
    expect(text, isNot(matches(RegExp('[{}]'))), reason: key);
    for (final placeholder in placeholders) {
      expect(text, contains(placeholder), reason: key);
    }
  }
}

void main() {
  for (final LanguageInfo(:code, :english) in languages) {
    group('$english strings', () {
      test('fill every field of the emergency card', () {
        expectComplete(emergencyFields(emergencyStrings(code)));
      });

      test('fill every field of the report', () {
        final strings = reportStrings(code);

        expectComplete(reportFields(strings));
        if (code == Lang.en) {
          expect(strings.translationNote, '');
        } else {
          expect(strings.translationNote.trim(), isNot(''));
        }
      });
    });
  }

  group('the English card and record', () {
    test('claim only what the seal shows: the phone clock, no check-in, and nothing about changes being impossible', () {
      final card = emergencyStrings(Lang.en);
      final recorded = card.recorded(time: time);
      final notice = reportStrings(Lang.en).notice(time: time);

      for (final text in [recorded, notice]) {
        expect(text, isNot(contains('check-in')));
        expect(text, isNot(contains('cannot have been changed')));
      }
      expect(recorded, contains("by my phone's clock"));
      expect(notice, contains('by the clock on their phone'));
      final strings = reportStrings(Lang.en);
      expect(strings.phoneTime, 'The time comes from the phone’s clock. No outside authority confirmed it.');
      expect(strings.signatureShows, endsWith('It does not show when that was.'));
      expect(card.copySentTo(name: 'Maria'), 'A copy of the record was sent to Maria.');
    });
  });

  test('every language has its own words for the phone’s signature and clock, none left in English', () {
    final english = reportStrings(Lang.en);
    for (final lang in Lang.values.where((lang) => lang != Lang.en)) {
      final strings = reportStrings(lang);
      for (final (theirs, ours) in [
        (strings.signedByPhone(key: ''), english.signedByPhone(key: '')),
        (strings.signatureShows, english.signatureShows),
        (strings.phoneTime, english.phoneTime),
        (strings.notSigned, english.notSigned),
      ]) {
        expect(theirs, isNot(ours), reason: lang.name);
      }
    }
  });

  group('LANGUAGES', () {
    test('lists each language once, English first and the rest by English name', () {
      final codes = [for (final language in languages) language.code];
      final rest = [for (final language in languages.skip(1)) language.english];

      expect(codes.toSet().length, codes.length);
      expect(codes, hasLength(16));
      expect(codes.toSet(), Lang.values.toSet());
      expect(codes.first, Lang.en);
      expect(rest, [...rest]..sort((a, b) => a.compareTo(b)));
    });

    test('marks only Arabic as right to left', () {
      expect(
        [
          for (final language in languages)
            if (language.rtl) language.code,
        ],
        [Lang.ar],
      );
      expect(
        [
          for (final language in languages)
            if (isRtl(language.code)) language.code,
        ],
        [Lang.ar],
      );
    });
  });

  group('languageForCountry', () {
    const cases = [
      ('BR', Lang.pt),
      ('br', Lang.pt),
      ('brazil', Lang.pt),
      ('BRAZIL', Lang.pt),
      ('São Tomé and Príncipe', Lang.pt),
      ('Türkiye', Lang.tr),
      ('turkey', Lang.tr),
      ('TURKIYE', Lang.tr),
      ("Côte d'Ivoire", Lang.fr),
      ('cote d’ivoire', Lang.fr),
      ('Ivory Coast', Lang.fr),
      ('Democratic Republic of the Congo', Lang.fr),
      ('ch', Lang.de),
      ('Austria', Lang.de),
      ('Italy', Lang.it),
      ('The Netherlands', Lang.nl),
      ('Mexico', Lang.es),
      ('United Arab Emirates', Lang.ar),
      ('Morocco', Lang.ar),
      ('JP', Lang.ja),
      ('CN', Lang.zh),
      ('China', Lang.zh),
      ('Hong Kong', Lang.zhHant),
      ('TW', Lang.zhHant),
      ('Taiwan', Lang.zhHant),
      ('Macau', Lang.zhHant),
      ('MO', Lang.zhHant),
      ('Thailand', Lang.th),
      ('Indonesia', Lang.id),
      ('Russian Federation', Lang.ru),
      ('Republic of Korea', Lang.ko),
      ('South Korea', Lang.ko),
      ('Korea, Republic of', Lang.ko),
    ];
    for (final (country, lang) in cases) {
      test('reads $country as ${lang.code}', () {
        expect(languageForCountry(country), lang);
      });
    }

    const english = ['United States', 'US', 'gb', 'Cyprus', 'CY', 'Viet Nam', 'Singapore', 'XX', 'Atlantis', '', null];
    for (final country in english) {
      test('falls back to English for $country', () {
        expect(languageForCountry(country), Lang.en);
      });
    }
  });

  group('an unknown language code', () {
    test('gets the English strings, left to right', () {
      for (final code in ['xx', 'constructor', null]) {
        final lang = Lang.fromCode(code);
        expect(identical(emergencyStrings(lang), emergencyStrings(Lang.en)), isTrue);
        expect(identical(reportStrings(lang), reportStrings(Lang.en)), isTrue);
        expect(isRtl(lang), isFalse);
      }
      expect(Lang.fromCode('pt'), Lang.pt);
      expect(Lang.fromCode('zh'), Lang.zh);
      expect(Lang.fromCode('zh-Hant'), Lang.zhHant);
      expect(Lang.fromCode('zhHant'), Lang.en);
    });
  });
}
