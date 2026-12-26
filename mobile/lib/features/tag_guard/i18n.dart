/// Tag guard's emergency card and the labels of its baggage record, in the
/// language of the country the traveller lands in: police, customs officers
/// and lawyers there read their own language first.
///
/// Every string was written for this app, from the English below, and ships
/// with it. Nothing is machine-translated at runtime. The wording is formal
/// and plain because it may be read in a police station or a court, so a
/// change to the English must be made in every language, without adding
/// claims.
library;

import 'package:unorm_dart/unorm_dart.dart' as unorm;

/// The languages the card and the record come in.
enum Lang {
  en,
  es,
  pt,
  fr,
  de,
  it,
  nl,
  tr,
  ar,
  ja,
  zh,
  zhHant,
  th,
  id,
  ru,
  ko;

  /// The language with [code], or English for a code this build does not
  /// know, such as one saved by a newer version.
  static Lang fromCode(String? code) {
    for (final lang in values) {
      if (lang.code == code) return lang;
    }
    return en;
  }

  /// The BCP 47 code: two letters, like `pt`, or `zh-Hant` for Traditional
  /// Chinese.
  String get code => this == zhHant ? 'zh-Hant' : name;
}

class LanguageInfo {
  const LanguageInfo({required this.code, required this.name, required this.english, this.rtl = false});

  final Lang code;

  /// The language's own name, e.g. "Español".
  final String name;

  /// Its English name, e.g. "Spanish".
  final String english;

  /// Written right to left.
  final bool rtl;
}

/// What the statement card says, in one language.
class EmergencyStrings {
  const EmergencyStrings({
    required this.title,
    required this.innocent,
    required this.recorded,
    required this.fingerprint,
    required this.copySentTo,
    required this.myBags,
    required this.tagNumber,
    required this.weight,
    required this.showRecord,
    required this.cctv,
    required this.rights,
  });

  final String title;
  final String innocent;
  final String Function({required String time}) recorded;
  final String Function({required String fingerprint}) fingerprint;

  /// Shown only once the traveller has said the copy went to their contact.
  final String Function({required String name}) copySentTo;
  final String myBags;
  final String tagNumber;
  final String weight;
  final String showRecord;
  final String Function({required String flight, required String date, required String airport}) cctv;
  final String rights;
}

/// The labels of the baggage record, in one language.
class ReportStrings {
  const ReportStrings({
    required this.title,
    required this.notice,
    required this.notAirlineDocument,
    required this.passengerAndFlight,
    required this.passenger,
    required this.flight,
    required this.departure,
    required this.checkedBags,
    required this.checkInDesk,
    required this.location,
    required this.tagNumber,
    required this.tagIssuedBy,
    required this.weightAtCheckIn,
    required this.weightAtHome,
    required this.noAirportPhotos,
    required this.howToRecognise,
    required this.closure,
    required this.packedContents,
    required this.video,
    required this.atTheCarousel,
    required this.signature,
    required this.signedByPhone,
    required this.signatureShows,
    required this.phoneTime,
    required this.notSigned,
    required this.fingerprint,
    required this.translationNote,
  });

  final String title;
  final String Function({required String time}) notice;
  final String notAirlineDocument;
  final String passengerAndFlight;
  final String passenger;
  final String flight;
  final String departure;
  final String checkedBags;
  final String checkInDesk;
  final String location;
  final String tagNumber;
  final String tagIssuedBy;
  final String weightAtCheckIn;
  final String weightAtHome;

  /// Says that a record with no photos from inside the airport is the normal case.
  final String noAirportPhotos;
  final String howToRecognise;
  final String closure;
  final String packedContents;
  final String video;
  final String atTheCarousel;

  /// The heading over the phone's signature.
  final String signature;

  /// [key] is the start of the key's fingerprint.
  final String Function({required String key}) signedByPhone;

  /// Says what the phone's signature shows, and that it isn't the time.
  final String signatureShows;

  /// Says the time is the phone's own, and that nobody else confirmed it.
  final String phoneTime;
  final String notSigned;
  final String fingerprint;

  /// Says the English and the sealed data prevail. Empty in English.
  final String translationNote;
}

class _Translation {
  const _Translation({required this.emergency, required this.report});

  final EmergencyStrings emergency;
  final ReportStrings report;
}

/// "Côte d’Ivoire", "cote d'ivoire" and "The Netherlands" become "cote d ivoire" and "netherlands".
String _normalise(String text) => unorm
    .nfd(text)
    .replaceAll(RegExp(r'\p{M}', unicode: true), '')
    .toLowerCase()
    .replaceAll('&', ' and ')
    .replaceAll(RegExp('[^a-z0-9]+'), ' ')
    .trim()
    .replaceFirst(RegExp('^the '), '');

final Map<String, Lang> _countryLanguage = {
  for (final MapEntry(key: lang, value: countries) in _countries.entries)
    for (final MapEntry(key: code, value: names) in countries.entries)
      for (final name in [code, ...names]) _normalise(name): lang,
};

/// The language travellers most likely meet at the border of a country.
/// Takes an ISO 3166-1 alpha-2 code ("BR") or an English country name
/// ("Brazil", "Türkiye"/"Turkey", "United States") in any case, since airport
/// lookups give either. Falls back to English.
Lang languageForCountry(String? country) => (country == null || country.isEmpty ? null : _countryLanguage[_normalise(country)]) ?? Lang.en;

EmergencyStrings emergencyStrings(Lang lang) => (_translations[lang] ?? _translations[Lang.en]!).emergency;

ReportStrings reportStrings(Lang lang) => (_translations[lang] ?? _translations[Lang.en]!).report;

/// Whether text in this language runs right to left.
bool isRtl(Lang lang) => languages.any((language) => language.code == lang && language.rtl);

/// English first, then the rest alphabetically by English name.
const List<LanguageInfo> languages = [
  LanguageInfo(code: Lang.en, name: 'English', english: 'English'),
  LanguageInfo(code: Lang.ar, name: 'العربية', english: 'Arabic', rtl: true),
  LanguageInfo(code: Lang.zh, name: '简体中文', english: 'Chinese (Simplified)'),
  LanguageInfo(code: Lang.zhHant, name: '繁體中文', english: 'Chinese (Traditional)'),
  LanguageInfo(code: Lang.nl, name: 'Nederlands', english: 'Dutch'),
  LanguageInfo(code: Lang.fr, name: 'Français', english: 'French'),
  LanguageInfo(code: Lang.de, name: 'Deutsch', english: 'German'),
  LanguageInfo(code: Lang.id, name: 'Bahasa Indonesia', english: 'Indonesian'),
  LanguageInfo(code: Lang.it, name: 'Italiano', english: 'Italian'),
  LanguageInfo(code: Lang.ja, name: '日本語', english: 'Japanese'),
  LanguageInfo(code: Lang.ko, name: '한국어', english: 'Korean'),
  LanguageInfo(code: Lang.pt, name: 'Português', english: 'Portuguese'),
  LanguageInfo(code: Lang.ru, name: 'Русский', english: 'Russian'),
  LanguageInfo(code: Lang.es, name: 'Español', english: 'Spanish'),
  LanguageInfo(code: Lang.th, name: 'ไทย', english: 'Thai'),
  LanguageInfo(code: Lang.tr, name: 'Türkçe', english: 'Turkish'),
];

/// The countries, by ISO 3166-1 alpha-2 code with their English names and
/// common variants, whose border staff most likely read each language. Every
/// other country gets English.
const Map<Lang, Map<String, List<String>>> _countries = {
  Lang.es: {
    'ES': ['Spain'],
    'MX': ['Mexico'],
    'AR': ['Argentina'],
    'CO': ['Colombia'],
    'PE': ['Peru'],
    'CL': ['Chile'],
    'VE': ['Venezuela', 'Venezuela, Bolivarian Republic of', 'Bolivarian Republic of Venezuela'],
    'EC': ['Ecuador'],
    'BO': ['Bolivia', 'Bolivia, Plurinational State of', 'Plurinational State of Bolivia'],
    'PY': ['Paraguay'],
    'UY': ['Uruguay'],
    'CR': ['Costa Rica'],
    'PA': ['Panama'],
    'DO': ['Dominican Republic'],
    'GT': ['Guatemala'],
    'HN': ['Honduras'],
    'SV': ['El Salvador'],
    'NI': ['Nicaragua'],
    'CU': ['Cuba'],
    'PR': ['Puerto Rico'],
    'GQ': ['Equatorial Guinea'],
  },
  Lang.pt: {
    'BR': ['Brazil', 'Brasil'],
    'PT': ['Portugal'],
    'AO': ['Angola'],
    'MZ': ['Mozambique'],
    'CV': ['Cape Verde', 'Cabo Verde'],
    'GW': ['Guinea-Bissau'],
    'ST': ['São Tomé and Príncipe'],
    'TL': ['Timor-Leste', 'East Timor'],
  },
  Lang.fr: {
    'FR': ['France'],
    'BE': ['Belgium'],
    'LU': ['Luxembourg'],
    'MC': ['Monaco'],
    'SN': ['Senegal'],
    'CI': ['Côte d\'Ivoire', 'Ivory Coast'],
    'CM': ['Cameroon'],
    'ML': ['Mali'],
    'BF': ['Burkina Faso'],
    'NE': ['Niger'],
    'TG': ['Togo'],
    'BJ': ['Benin'],
    'GA': ['Gabon'],
    'CG': ['Congo', 'Republic of the Congo', 'Republic of Congo', 'Congo-Brazzaville'],
    'CD': [
      'Democratic Republic of the Congo',
      'Democratic Republic of Congo',
      'Congo, The Democratic Republic of the',
      'Congo, Democratic Republic of the',
      'DR Congo',
      'DRC',
      'Congo-Kinshasa',
    ],
    'MG': ['Madagascar'],
    'HT': ['Haiti'],
    'GN': ['Guinea'],
    'TD': ['Chad'],
    'CF': ['Central African Republic'],
    'DJ': ['Djibouti'],
    'KM': ['Comoros'],
    'BI': ['Burundi'],
    'PF': ['French Polynesia'],
    'NC': ['New Caledonia'],
    'RE': ['Réunion'],
    'GP': ['Guadeloupe'],
    'MQ': ['Martinique'],
    'GF': ['French Guiana'],
    'YT': ['Mayotte'],
    'MF': ['Saint Martin', 'Saint Martin (French part)'],
  },
  Lang.de: {
    'DE': ['Germany'],
    'AT': ['Austria'],
    'CH': ['Switzerland'],
    'LI': ['Liechtenstein'],
  },
  Lang.it: {
    'IT': ['Italy'],
    'SM': ['San Marino'],
    'VA': ['Vatican City', 'Vatican', 'Holy See', 'Holy See (Vatican City State)'],
  },
  Lang.nl: {
    'NL': ['Netherlands', 'Holland'],
    'SR': ['Suriname'],
    'CW': ['Curaçao'],
    'AW': ['Aruba'],
    'SX': ['Sint Maarten', 'Sint Maarten (Dutch part)'],
    'BQ': ['Caribbean Netherlands', 'Bonaire', 'Bonaire, Sint Eustatius and Saba'],
  },
  Lang.tr: {
    'TR': ['Türkiye', 'Turkey'],
  },
  Lang.ar: {
    'AE': ['United Arab Emirates', 'UAE'],
    'SA': ['Saudi Arabia'],
    'QA': ['Qatar'],
    'KW': ['Kuwait'],
    'BH': ['Bahrain'],
    'OM': ['Oman'],
    'EG': ['Egypt'],
    'JO': ['Jordan'],
    'LB': ['Lebanon'],
    'IQ': ['Iraq'],
    'SY': ['Syria', 'Syrian Arab Republic'],
    'YE': ['Yemen'],
    'LY': ['Libya'],
    'SD': ['Sudan'],
    'MA': ['Morocco'],
    'DZ': ['Algeria'],
    'TN': ['Tunisia'],
    'MR': ['Mauritania'],
    'PS': ['Palestine', 'State of Palestine', 'Palestine, State of', 'Palestinian Territories'],
  },
  Lang.ja: {
    'JP': ['Japan'],
  },
  Lang.zh: {
    'CN': ['China', 'People\'s Republic of China', 'PRC'],
  },
  Lang.zhHant: {
    'TW': ['Taiwan', 'Taiwan, Province of China'],
    'HK': ['Hong Kong', 'Hong Kong SAR', 'Hong Kong SAR China'],
    'MO': ['Macao', 'Macau', 'Macao SAR', 'Macao SAR China'],
  },
  Lang.th: {
    'TH': ['Thailand'],
  },
  Lang.id: {
    'ID': ['Indonesia'],
  },
  Lang.ru: {
    'RU': ['Russia', 'Russian Federation'],
    'BY': ['Belarus'],
    'KZ': ['Kazakhstan'],
    'KG': ['Kyrgyzstan', 'Kyrgyz Republic'],
  },
  Lang.ko: {
    'KR': ['South Korea', 'Korea', 'Republic of Korea', 'Korea, Republic of', 'Korea, South'],
    'KP': ['North Korea', 'Democratic People\'s Republic of Korea', 'Korea, Democratic People\'s Republic of'],
  },
};

final Map<Lang, _Translation> _translations = {
  Lang.en: _Translation(
    emergency: EmergencyStrings(
      title: 'Statement from a traveller',
      innocent: 'I did not pack anything illegal. My airline baggage tag may have been moved onto a bag that is not mine.',
      recorded: ({required time}) => 'I recorded my checked bags in this app and sealed the record at $time UTC, by my phone\'s clock.',
      fingerprint: ({required fingerprint}) => 'Record fingerprint: $fingerprint',
      copySentTo: ({required name}) => 'A copy of the record was sent to $name.',
      myBags: 'My bags',
      tagNumber: 'Tag number',
      weight: 'Weight at check-in',
      showRecord: 'Please compare my record with the bag: it shows what my bags looked like, what they weighed and what they contained.',
      cctv: ({required flight, required date, required airport}) =>
          'Please preserve the CCTV footage and baggage-handling records for flight $flight on $date at $airport.',
      rights: 'I ask to speak to a lawyer and to my country\'s consulate before I answer any questions.',
    ),
    report: ReportStrings(
      title: 'Checked baggage record',
      notice: ({required time}) =>
          'Recorded by the passenger and sealed at $time, by the clock on their phone. It shows each checked bag, its airline tag, its weight and what was packed in it. If a bag carrying this passenger\'s tag does not match these photos, weight or contents, the tag may have been moved from their bag.',
      notAirlineDocument: 'This is not an airline document.',
      passengerAndFlight: 'Passenger and flight',
      passenger: 'Passenger',
      flight: 'Flight',
      departure: 'Departure',
      checkedBags: 'Checked bags',
      checkInDesk: 'Check-in desk',
      location: 'Location',
      tagNumber: 'Tag number',
      tagIssuedBy: 'Tag issued by',
      weightAtCheckIn: 'Weight at check-in',
      weightAtHome: 'Weight at home, before the trip',
      noAirportPhotos: 'No photos were taken inside the airport, and none are needed: each bag was recorded at home, and no photos are asked for where rules on photography differ. The tag numbers and weights at the desk were typed or scanned.',
      howToRecognise: 'How to recognise it',
      closure: 'Seal on the bag',
      packedContents: 'Packed contents',
      video: 'Video',
      atTheCarousel: 'At the baggage carousel',
      signature: 'Signature',
      signedByPhone: ({required key}) => 'Signed on the passenger’s phone. Key fingerprint: $key',
      signatureShows: 'The signature shows that the record has not changed since this phone signed it. It does not show when that was.',
      phoneTime: 'The time comes from the phone’s clock. No outside authority confirmed it.',
      notSigned: 'Not signed.',
      fingerprint: 'Fingerprint (SHA-256)',
      translationNote: '',
    ),
  ),
  Lang.ar: _Translation(
    emergency: EmergencyStrings(
      title: 'إفادة مسافر',
      innocent: 'لم أضع في أمتعتي أي شيء غير قانوني. وربما نُقلت بطاقة الأمتعة الخاصة بي الصادرة عن شركة الطيران إلى حقيبة ليست لي.',
      recorded: ({required time}) => 'وثّقت حقائبي المسجلة في هذا التطبيق، ثم ختمت السجل في $time بتوقيت UTC، وفق ساعة هاتفي.',
      fingerprint: ({required fingerprint}) => 'البصمة الرقمية للسجل: $fingerprint',
      copySentTo: ({required name}) => 'أُرسلت نسخة من السجل إلى $name.',
      myBags: 'حقائبي',
      tagNumber: 'رقم بطاقة الأمتعة',
      weight: 'الوزن عند إنهاء إجراءات السفر',
      showRecord: 'يُرجى مقارنة سجلي بالحقيبة: فهو يبيّن شكل حقائبي ووزنها وما كانت تحتويه.',
      cctv: ({required flight, required date, required airport}) =>
          'يُرجى الاحتفاظ بتسجيلات كاميرات المراقبة (CCTV) وسجلات مناولة الأمتعة الخاصة بالرحلة $flight بتاريخ $date في $airport.',
      rights: 'أطلب التحدث إلى محامٍ وإلى قنصلية بلدي قبل أن أجيب عن أي أسئلة.',
    ),
    report: ReportStrings(
      title: 'سجل الأمتعة المسجلة',
      notice: ({required time}) =>
          'سجّله المسافر وخُتم في $time، وفق الساعة على هاتفه. ويبيّن كل حقيبة مسجلة وبطاقة شركة الطيران الخاصة بها ووزنها وما وُضع فيها. وإذا كانت حقيبة تحمل بطاقة هذا المسافر لا تطابق هذه الصور أو هذا الوزن أو هذه المحتويات، فربما نُقلت البطاقة من حقيبته.',
      notAirlineDocument: 'هذه ليست وثيقة صادرة عن شركة طيران.',
      passengerAndFlight: 'المسافر والرحلة',
      passenger: 'المسافر',
      flight: 'الرحلة',
      departure: 'المغادرة',
      checkedBags: 'الأمتعة المسجلة',
      checkInDesk: 'مكتب إنهاء إجراءات السفر',
      location: 'الموقع',
      tagNumber: 'رقم بطاقة الأمتعة',
      tagIssuedBy: 'جهة إصدار البطاقة',
      weightAtCheckIn: 'الوزن عند إنهاء إجراءات السفر',
      weightAtHome: 'الوزن في المنزل قبل السفر',
      noAirportPhotos: 'لم تُلتقط أي صور داخل المطار، ولا حاجة إليها: سُجّلت كل حقيبة في المنزل، ولا تُطلب صور حيث تختلف قواعد التصوير. أُدخلت أرقام البطاقات والأوزان عند مكتب إنهاء إجراءات السفر يدويًا أو بالمسح الضوئي.',
      howToRecognise: 'كيفية التعرف عليها',
      closure: 'الختم المثبّت على الحقيبة',
      packedContents: 'محتويات الحقيبة',
      video: 'الفيديو',
      atTheCarousel: 'عند سير استلام الأمتعة',
      signature: 'التوقيع',
      signedByPhone: ({required key}) => 'وُقّع على هاتف المسافر. البصمة الرقمية للمفتاح: $key',
      signatureShows: 'يُظهر التوقيع أن السجل لم يتغيّر منذ أن وقّعه هذا الهاتف، لكنه لا يُظهر متى كان ذلك.',
      phoneTime: 'الوقت مأخوذ من ساعة الهاتف، ولم تؤكده أي جهة خارجية.',
      notSigned: 'غير موقّع.',
      fingerprint: 'البصمة الرقمية (SHA-256)',
      translationNote: 'هذه الترجمة مقدمة للتيسير، والمعتمد هو النص الإنجليزي والبيانات المختومة.',
    ),
  ),
  Lang.zh: _Translation(
    emergency: EmergencyStrings(
      title: '旅客声明',
      innocent: '我没有在行李中放入任何违法物品。我的航空公司行李牌可能已被转移到一件不属于我的行李上。',
      recorded: ({required time}) => '我在本应用中记录了我的托运行李，并按我手机上的时钟于 $time UTC 封存了这份记录。',
      fingerprint: ({required fingerprint}) => '记录的数字指纹：$fingerprint',
      copySentTo: ({required name}) => '该记录的副本已发送给 $name。',
      myBags: '我的行李',
      tagNumber: '行李牌号码',
      weight: '值机时的重量',
      showRecord: '请将我的记录与该行李进行比对：记录显示了我的行李的外观、重量和所装物品。',
      cctv: ({required flight, required date, required airport}) => '请保存 $flight 航班（$date，$airport）的闭路电视（CCTV）监控录像和行李处理记录。',
      rights: '在回答任何问题之前，我要求与律师及我国领事馆进行沟通。',
    ),
    report: ReportStrings(
      title: '托运行李记录',
      notice: ({required time}) =>
          '由旅客记录，并按其手机上的时钟于 $time 封存。记录显示了每件托运行李及其航空公司行李牌、重量和其中所装物品。如果带有该旅客行李牌的行李与这些照片、重量或所装物品不符，则该行李牌可能是从该旅客的行李上转移过来的。',
      notAirlineDocument: '本文件并非航空公司文件。',
      passengerAndFlight: '旅客与航班',
      passenger: '旅客',
      flight: '航班',
      departure: '出发',
      checkedBags: '托运行李',
      checkInDesk: '值机柜台',
      location: '地点',
      tagNumber: '行李牌号码',
      tagIssuedBy: '行李牌签发方',
      weightAtCheckIn: '值机时的重量',
      weightAtHome: '出发前在家中称得的重量',
      noAirportPhotos: '未在机场内拍摄任何照片，也无需拍摄：每件行李都已在家中记录，在摄影规定各不相同的地方不要求拍照。值机柜台的行李牌号码和重量为手动输入或扫描所得。',
      howToRecognise: '识别特征',
      closure: '行李上的封签',
      packedContents: '所装物品',
      video: '视频',
      atTheCarousel: '在行李转盘处',
      signature: '签名',
      signedByPhone: ({required key}) => '已在旅客的手机上签名。密钥的数字指纹：$key',
      signatureShows: '签名表明，记录自该手机签名后未被更改，但不表明签名的时间。',
      phoneTime: '时间来自手机的时钟，未经任何外部机构确认。',
      notSigned: '未签名。',
      fingerprint: '数字指纹（SHA-256）',
      translationNote: '本译文仅为方便阅读而提供。以英文文本和封存的数据为准。',
    ),
  ),
  // Written for Taiwan, Hong Kong and Macao alike: where their usage
  // differs, the wording is the one all three read in formal text.
  Lang.zhHant: _Translation(
    emergency: EmergencyStrings(
      title: '旅客聲明',
      innocent: '我沒有在行李中放入任何違法物品。我的航空公司行李牌可能已被移到一件不屬於我的行李上。',
      recorded: ({required time}) => '我在本應用程式中記錄了我的託運行李，並依我手機上的時鐘於 $time UTC 封存了這份紀錄。',
      fingerprint: ({required fingerprint}) => '紀錄的數位指紋：$fingerprint',
      copySentTo: ({required name}) => '該紀錄的副本已傳送給 $name。',
      myBags: '我的行李',
      tagNumber: '行李牌號碼',
      weight: '辦理登機手續時的重量',
      showRecord: '請將我的紀錄與該行李進行比對：紀錄顯示了我的行李的外觀、重量和所裝物品。',
      cctv: ({required flight, required date, required airport}) => '請保存 $flight 航班（$date，$airport）的監視錄影（CCTV）和行李處理紀錄。',
      rights: '在回答任何問題之前，我要求與律師及我國領事館聯絡。',
    ),
    report: ReportStrings(
      title: '託運行李紀錄',
      notice: ({required time}) =>
          '由旅客記錄，並依其手機上的時鐘於 $time 封存。紀錄顯示了每件託運行李及其航空公司行李牌、重量和其中所裝物品。如果帶有該旅客行李牌的行李與這些照片、重量或所裝物品不符，則該行李牌可能是從該旅客的行李上移過來的。',
      notAirlineDocument: '本文件並非航空公司文件。',
      passengerAndFlight: '旅客與航班',
      passenger: '旅客',
      flight: '航班',
      departure: '出發',
      checkedBags: '託運行李',
      checkInDesk: '登機手續櫃檯',
      location: '地點',
      tagNumber: '行李牌號碼',
      tagIssuedBy: '行李牌簽發方',
      weightAtCheckIn: '辦理登機手續時的重量',
      weightAtHome: '出發前在家中秤得的重量',
      noAirportPhotos: '未在機場內拍攝任何照片，也無需拍攝：每件行李都已在家中記錄，在攝影規定各不相同的地方不要求拍照。報到櫃檯的行李牌號碼和重量為手動輸入或掃描所得。',
      howToRecognise: '識別特徵',
      closure: '行李上的封條',
      packedContents: '所裝物品',
      video: '影片',
      atTheCarousel: '在行李轉盤處',
      signature: '簽章',
      signedByPhone: ({required key}) => '已在旅客的手機上簽署。金鑰的數位指紋：$key',
      signatureShows: '簽章表明，紀錄自這部手機簽署後未被更改，但不表明簽署的時間。',
      phoneTime: '時間來自手機的時鐘，未經任何外部機構確認。',
      notSigned: '未簽署。',
      fingerprint: '數位指紋（SHA-256）',
      translationNote: '本譯文僅為方便閱讀而提供，以英文文本和封存的資料為準。',
    ),
  ),
  Lang.nl: _Translation(
    emergency: EmergencyStrings(
      title: 'Verklaring van een reiziger',
      innocent: 'Ik heb niets illegaals ingepakt. Mijn bagagelabel van de luchtvaartmaatschappij is mogelijk verplaatst naar een bagagestuk dat niet van mij is.',
      recorded: ({required time}) =>
          'Ik heb mijn ingecheckte bagage in deze app vastgelegd en deze registratie op $time UTC verzegeld, volgens de klok van mijn telefoon.',
      fingerprint: ({required fingerprint}) => 'Digitale vingerafdruk van de registratie: $fingerprint',
      copySentTo: ({required name}) => 'Een kopie van de registratie is verstuurd naar $name.',
      myBags: 'Mijn bagage',
      tagNumber: 'Labelnummer',
      weight: 'Gewicht bij het inchecken',
      showRecord: 'Vergelijk alstublieft mijn registratie met het bagagestuk. Daarop is te zien hoe mijn bagagestukken eruitzagen, hoeveel ze wogen en wat ze bevatten.',
      cctv: ({required flight, required date, required airport}) =>
          'Ik verzoek u de camerabeelden (CCTV) en de gegevens van de bagageafhandeling van vlucht $flight van $date op luchthaven $airport te bewaren.',
      rights: 'Ik verzoek om een advocaat en het consulaat van mijn land te spreken voordat ik vragen beantwoord.',
    ),
    report: ReportStrings(
      title: 'Registratie van ingecheckte bagage',
      notice: ({required time}) =>
          'Door de passagier vastgelegd en op $time verzegeld, volgens de klok van de telefoon van de passagier. Deze registratie toont elk ingecheckt bagagestuk, het bagagelabel van de luchtvaartmaatschappij, het gewicht en wat erin was ingepakt. Als een bagagestuk met het label van deze passagier niet overeenkomt met deze foto’s, dit gewicht of deze inhoud, is het label mogelijk verplaatst van het bagagestuk van de passagier.',
      notAirlineDocument: 'Dit is geen document van een luchtvaartmaatschappij.',
      passengerAndFlight: 'Passagier en vlucht',
      passenger: 'Passagier',
      flight: 'Vlucht',
      departure: 'Vertrek',
      checkedBags: 'Ingecheckte bagage',
      checkInDesk: 'Incheckbalie',
      location: 'Locatie',
      tagNumber: 'Labelnummer',
      tagIssuedBy: 'Label uitgegeven door',
      weightAtCheckIn: 'Gewicht bij het inchecken',
      weightAtHome: 'Gewicht thuis, vóór de reis',
      noAirportPhotos: 'Er zijn geen foto’s in de luchthaven gemaakt, en dat is ook niet nodig: elke koffer is thuis vastgelegd, en waar de regels voor fotograferen verschillen, worden geen foto’s gevraagd. De labelnummers en gewichten bij de incheckbalie zijn ingetypt of gescand.',
      howToRecognise: 'Herkenningskenmerken',
      closure: 'Zegel op het bagagestuk',
      packedContents: 'Ingepakte inhoud',
      video: 'Video',
      atTheCarousel: 'Bij de bagageband',
      signature: 'Handtekening',
      signedByPhone: ({required key}) => 'Ondertekend op de telefoon van de passagier. Digitale vingerafdruk van de sleutel: $key',
      signatureShows: 'De handtekening laat zien dat de registratie niet is gewijzigd sinds deze telefoon haar heeft ondertekend. Ze laat niet zien wanneer dat was.',
      phoneTime: 'De tijd komt van de klok van de telefoon. Geen externe instantie heeft die bevestigd.',
      notSigned: 'Niet ondertekend.',
      fingerprint: 'Digitale vingerafdruk (SHA-256)',
      translationNote: 'Deze vertaling is bedoeld als hulpmiddel. De Engelse tekst en de verzegelde gegevens zijn bepalend.',
    ),
  ),
  Lang.fr: _Translation(
    emergency: EmergencyStrings(
      title: 'Déclaration d’un voyageur',
      innocent: 'Je n’ai rien mis d’illégal dans mes bagages. Mon étiquette bagage de la compagnie aérienne a pu être déplacée sur un bagage qui n’est pas le mien.',
      recorded: ({required time}) =>
          'J’ai documenté mes bagages en soute dans cette application, puis j’ai scellé ce dossier le $time UTC, selon l’horloge de mon téléphone.',
      fingerprint: ({required fingerprint}) => 'Empreinte numérique du dossier\u{a0}: $fingerprint',
      copySentTo: ({required name}) => 'Une copie du dossier a été envoyée à $name.',
      myBags: 'Mes bagages',
      tagNumber: 'Numéro d’étiquette',
      weight: 'Poids à l’enregistrement',
      showRecord: 'Veuillez comparer mon dossier avec le bagage\u{a0}: il montre l’aspect de mes bagages, leur poids et leur contenu.',
      cctv: ({required flight, required date, required airport}) =>
          'Veuillez conserver les images de vidéosurveillance et les registres de manutention des bagages du vol $flight du $date à $airport.',
      rights: 'Je demande à parler à un avocat et au consulat de mon pays avant de répondre à toute question.',
    ),
    report: ReportStrings(
      title: 'Dossier des bagages enregistrés',
      notice: ({required time}) =>
          'Établi par le passager et scellé le $time, selon l’horloge de son téléphone. Il présente chaque bagage enregistré, son étiquette de la compagnie aérienne, son poids et ce qu’il contenait. Si un bagage portant l’étiquette de ce passager ne correspond pas à ces photos, à ce poids ou à ce contenu, l’étiquette a pu être déplacée depuis le bagage de ce passager.',
      notAirlineDocument: 'Ce document n’émane pas d’une compagnie aérienne.',
      passengerAndFlight: 'Passager et vol',
      passenger: 'Passager',
      flight: 'Vol',
      departure: 'Départ',
      checkedBags: 'Bagages enregistrés',
      checkInDesk: 'Comptoir d’enregistrement',
      location: 'Lieu',
      tagNumber: 'Numéro d’étiquette',
      tagIssuedBy: 'Étiquette émise par',
      weightAtCheckIn: 'Poids à l’enregistrement',
      weightAtHome: 'Poids à domicile, avant le voyage',
      noAirportPhotos: 'Aucune photo n’a été prise dans l’aéroport, et aucune n’est nécessaire : chaque bagage a été enregistré au domicile, et aucune photo n’est demandée là où les règles sur la photographie diffèrent. Les numéros d’étiquette et les poids au comptoir d’enregistrement ont été saisis ou scannés.',
      howToRecognise: 'Comment le reconnaître',
      closure: 'Scellé de sécurité sur le bagage',
      packedContents: 'Contenu du bagage',
      video: 'Vidéo',
      atTheCarousel: 'Au tapis de livraison des bagages',
      signature: 'Signature',
      signedByPhone: ({required key}) => 'Signé sur le téléphone du passager. Empreinte numérique de la clé\u{a0}: $key',
      signatureShows:
          'La signature montre que le dossier n’a pas été modifié depuis que ce téléphone l’a signé. Elle ne montre pas quand c’était.',
      phoneTime: 'L’heure provient de l’horloge du téléphone. Aucune autorité extérieure ne l’a confirmée.',
      notSigned: 'Non signé.',
      fingerprint: 'Empreinte numérique (SHA-256)',
      translationNote: 'Cette traduction est fournie à titre indicatif. Seuls le texte anglais et les données scellées font foi.',
    ),
  ),
  Lang.de: _Translation(
    emergency: EmergencyStrings(
      title: 'Erklärung eines Reisenden',
      innocent: 'Ich habe nichts Illegales eingepackt. Mein Gepäckanhänger der Fluggesellschaft wurde möglicherweise an ein Gepäckstück umgehängt, das nicht mir gehört.',
      recorded: ({required time}) =>
          'Ich habe meine aufgegebenen Gepäckstücke in dieser App erfasst und diese Aufzeichnung am $time UTC versiegelt, nach der Uhr meines Telefons.',
      fingerprint: ({required fingerprint}) => 'Digitaler Fingerabdruck der Aufzeichnung: $fingerprint',
      copySentTo: ({required name}) => 'Eine Kopie der Aufzeichnung wurde an $name gesendet.',
      myBags: 'Meine Gepäckstücke',
      tagNumber: 'Anhängernummer',
      weight: 'Gewicht beim Check-in',
      showRecord: 'Bitte vergleichen Sie meine Aufzeichnung mit dem Gepäckstück. Die Aufzeichnung zeigt, wie meine Gepäckstücke aussahen, was sie wogen und was sie enthielten.',
      cctv: ({required flight, required date, required airport}) =>
          'Bitte sichern Sie die Aufnahmen der Videoüberwachung (CCTV) und die Daten der Gepäckabfertigung für Flug $flight vom $date am Flughafen $airport.',
      rights: 'Bevor ich Fragen beantworte, bitte ich darum, mit einem Rechtsanwalt und mit dem Konsulat meines Landes zu sprechen.',
    ),
    report: ReportStrings(
      title: 'Aufzeichnung des aufgegebenen Gepäcks',
      notice: ({required time}) =>
          'Vom Fluggast erstellt und am $time versiegelt, nach der Uhr seines Telefons. Die Aufzeichnung zeigt jedes aufgegebene Gepäckstück, seinen Gepäckanhänger der Fluggesellschaft, sein Gewicht und was darin eingepackt war. Passt ein Gepäckstück mit dem Anhänger dieses Fluggasts nicht zu diesen Fotos, diesem Gewicht oder diesem Inhalt, wurde der Anhänger möglicherweise vom Gepäckstück des Fluggasts umgehängt.',
      notAirlineDocument: 'Dies ist kein Dokument einer Fluggesellschaft.',
      passengerAndFlight: 'Fluggast und Flug',
      passenger: 'Fluggast',
      flight: 'Flug',
      departure: 'Abflug',
      checkedBags: 'Aufgegebenes Gepäck',
      checkInDesk: 'Check-in-Schalter',
      location: 'Ort',
      tagNumber: 'Anhängernummer',
      tagIssuedBy: 'Anhänger ausgestellt von',
      weightAtCheckIn: 'Gewicht beim Check-in',
      weightAtHome: 'Gewicht zu Hause, vor der Reise',
      noAirportPhotos: 'Im Flughafen wurden keine Fotos aufgenommen, und es sind auch keine nötig: Jedes Gepäckstück wurde zu Hause erfasst, und wo die Regeln zum Fotografieren unterschiedlich sind, werden keine Fotos verlangt. Die Anhängernummern und Gewichte am Check-in-Schalter wurden eingetippt oder gescannt.',
      howToRecognise: 'Erkennungsmerkmale',
      closure: 'Plombe am Gepäckstück',
      packedContents: 'Inhalt des Gepäckstücks',
      video: 'Video',
      atTheCarousel: 'Am Gepäckband',
      signature: 'Signatur',
      signedByPhone: ({required key}) => 'Auf dem Telefon des Fluggasts signiert. Digitaler Fingerabdruck des Schlüssels: $key',
      signatureShows: 'Die Signatur zeigt, dass die Aufzeichnung nicht verändert wurde, seit dieses Telefon sie signiert hat. Sie zeigt nicht, wann das war.',
      phoneTime: 'Die Zeitangabe stammt von der Uhr des Telefons. Keine externe Stelle hat sie bestätigt.',
      notSigned: 'Nicht signiert.',
      fingerprint: 'Digitaler Fingerabdruck (SHA-256)',
      translationNote: 'Diese Übersetzung dient der Orientierung. Maßgeblich sind der englische Text und die versiegelten Daten.',
    ),
  ),
  Lang.id: _Translation(
    emergency: EmergencyStrings(
      title: 'Pernyataan seorang pelaku perjalanan',
      innocent: 'Saya tidak mengemas barang ilegal apa pun. Label bagasi maskapai milik saya mungkin telah dipindahkan ke tas yang bukan milik saya.',
      recorded: ({required time}) =>
          'Saya mendokumentasikan bagasi tercatat saya di aplikasi ini, lalu menyegel catatan tersebut pada $time UTC, menurut jam ponsel saya.',
      fingerprint: ({required fingerprint}) => 'Sidik jari digital catatan: $fingerprint',
      copySentTo: ({required name}) => 'Salinan catatan ini telah dikirim kepada $name.',
      myBags: 'Bagasi saya',
      tagNumber: 'Nomor label',
      weight: 'Berat saat check-in',
      showRecord: 'Mohon bandingkan catatan saya dengan tas ini: catatan tersebut menunjukkan rupa tas saya, beratnya, dan isinya.',
      cctv: ({required flight, required date, required airport}) =>
          'Mohon simpan rekaman CCTV dan catatan penanganan bagasi untuk penerbangan $flight pada tanggal $date di $airport.',
      rights: 'Saya meminta untuk berbicara dengan pengacara dan dengan konsulat negara saya sebelum menjawab pertanyaan apa pun.',
    ),
    report: ReportStrings(
      title: 'Dokumentasi bagasi tercatat',
      notice: ({required time}) =>
          'Dicatat oleh penumpang dan disegel pada $time, menurut jam di ponselnya. Dokumen ini menunjukkan setiap bagasi tercatat, label maskapainya, beratnya, dan barang yang dikemas di dalamnya. Jika tas yang memakai label penumpang ini tidak sesuai dengan foto, berat, atau isi tersebut, label itu mungkin telah dipindahkan dari tas milik penumpang.',
      notAirlineDocument: 'Ini bukan dokumen maskapai.',
      passengerAndFlight: 'Penumpang dan penerbangan',
      passenger: 'Penumpang',
      flight: 'Penerbangan',
      departure: 'Keberangkatan',
      checkedBags: 'Bagasi tercatat',
      checkInDesk: 'Konter check-in',
      location: 'Lokasi',
      tagNumber: 'Nomor label',
      tagIssuedBy: 'Label diterbitkan oleh',
      weightAtCheckIn: 'Berat saat check-in',
      weightAtHome: 'Berat di rumah, sebelum perjalanan',
      noAirportPhotos: 'Tidak ada foto yang diambil di dalam bandara, dan memang tidak diperlukan: setiap tas dicatat di rumah, dan tidak ada foto yang diminta di tempat aturan fotografi berbeda-beda. Nomor label dan berat di konter check-in diketik atau dipindai.',
      howToRecognise: 'Ciri-ciri pengenal',
      closure: 'Segel pada tas',
      packedContents: 'Isi yang dikemas',
      video: 'Video',
      atTheCarousel: 'Di ban berjalan bagasi',
      signature: 'Tanda tangan',
      signedByPhone: ({required key}) => 'Ditandatangani di ponsel penumpang. Sidik jari digital kunci: $key',
      signatureShows: 'Tanda tangan ini menunjukkan bahwa catatan tidak berubah sejak ditandatangani oleh ponsel ini. Tanda tangan ini tidak menunjukkan kapan hal itu terjadi.',
      phoneTime: 'Waktunya berasal dari jam ponsel. Tidak ada pihak luar yang mengonfirmasinya.',
      notSigned: 'Tidak ditandatangani.',
      fingerprint: 'Sidik jari digital (SHA-256)',
      translationNote: 'Terjemahan ini disediakan untuk kemudahan. Yang berlaku adalah teks bahasa Inggris dan data yang disegel.',
    ),
  ),
  Lang.it: _Translation(
    emergency: EmergencyStrings(
      title: 'Dichiarazione di un viaggiatore',
      innocent: 'Non ho messo nulla di illegale nel mio bagaglio. La mia etichetta bagaglio della compagnia aerea potrebbe essere stata spostata su un bagaglio che non è mio.',
      recorded: ({required time}) =>
          'Ho documentato i miei bagagli registrati in questa app e ho sigillato la documentazione il $time UTC, secondo l’orologio del mio telefono.',
      fingerprint: ({required fingerprint}) => 'Impronta della documentazione: $fingerprint',
      copySentTo: ({required name}) => 'Una copia della documentazione è stata inviata a $name.',
      myBags: 'I miei bagagli',
      tagNumber: 'Numero dell’etichetta',
      weight: 'Peso al check-in',
      showRecord: 'La prego di confrontare la mia documentazione con il bagaglio: mostra l’aspetto dei miei bagagli, quanto pesavano e che cosa contenevano.',
      cctv: ({required flight, required date, required airport}) =>
          'Chiedo che vengano conservate le registrazioni della videosorveglianza (TVCC) e i dati sulla movimentazione dei bagagli del volo $flight del $date a $airport.',
      rights: 'Chiedo di parlare con un avvocato e con il consolato del mio Paese prima di rispondere a qualsiasi domanda.',
    ),
    report: ReportStrings(
      title: 'Documentazione del bagaglio registrato',
      notice: ({required time}) =>
          'Redatta dal passeggero e sigillata il $time, secondo l’orologio del suo telefono. Mostra ogni bagaglio registrato, la sua etichetta della compagnia aerea, il suo peso e ciò che conteneva. Se un bagaglio che porta l’etichetta di questo passeggero non corrisponde a queste foto, a questo peso o a questo contenuto, l’etichetta potrebbe essere stata spostata dal bagaglio del passeggero.',
      notAirlineDocument: 'Questo non è un documento di una compagnia aerea.',
      passengerAndFlight: 'Passeggero e volo',
      passenger: 'Passeggero',
      flight: 'Volo',
      departure: 'Partenza',
      checkedBags: 'Bagagli registrati',
      checkInDesk: 'Banco del check-in',
      location: 'Luogo',
      tagNumber: 'Numero dell’etichetta',
      tagIssuedBy: 'Etichetta emessa da',
      weightAtCheckIn: 'Peso al check-in',
      weightAtHome: 'Peso a casa, prima del viaggio',
      noAirportPhotos: 'Nessuna foto è stata scattata all’interno dell’aeroporto, e non ne servono: ogni bagaglio è stato registrato a casa, e non si chiedono foto dove le regole sulla fotografia variano. I numeri delle etichette e i pesi al banco del check-in sono stati digitati o scansionati.',
      howToRecognise: 'Come riconoscerlo',
      closure: 'Sigillo sul bagaglio',
      packedContents: 'Contenuto del bagaglio',
      video: 'Video',
      atTheCarousel: 'Al nastro di riconsegna bagagli',
      signature: 'Firma',
      signedByPhone: ({required key}) => 'Firmato sul telefono del passeggero. Impronta della chiave: $key',
      signatureShows:
          'La firma mostra che la documentazione non è cambiata da quando questo telefono l’ha firmata. Non mostra quando è avvenuto.',
      phoneTime: 'L’ora proviene dall’orologio del telefono. Nessuna autorità esterna l’ha confermata.',
      notSigned: 'Non firmato.',
      fingerprint: 'Impronta (SHA-256)',
      translationNote: 'Questa traduzione è fornita per comodità. Fanno fede il testo inglese e i dati sigillati.',
    ),
  ),
  Lang.ja: _Translation(
    emergency: EmergencyStrings(
      title: '旅行者の陳述書',
      innocent: '私は違法な物を一切荷物に入れていません。航空会社発行の私の手荷物タグが、私のものではない荷物に付け替えられた可能性があります。',
      recorded: ({required time}) => 'このアプリで預け入れ手荷物を記録し、私のスマートフォンの時計で$time UTCにその記録を封印しました。',
      fingerprint: ({required fingerprint}) => '記録のフィンガープリント：$fingerprint',
      copySentTo: ({required name}) => 'この記録の写しを$nameに送りました。',
      myBags: '私の荷物',
      tagNumber: 'タグ番号',
      weight: 'チェックイン時の重量',
      showRecord: '私の記録と荷物を照合してくださいますよう、お願いいたします。記録には、私の荷物の外観、重量、中身が示されています。',
      cctv: ({required flight, required date, required airport}) => '$dateの$airportにおける$flight便の防犯カメラ映像および手荷物取扱記録を保全してくださいますよう、お願いいたします。',
      rights: '質問にお答えする前に、弁護士および自国の領事館と話をすることを求めます。',
    ),
    report: ReportStrings(
      title: '預け入れ手荷物の記録',
      notice: ({required time}) =>
          '旅客が記録し、旅客のスマートフォンの時計で$timeに封印したものです。預け入れた各手荷物について、航空会社のタグ、重量、中に詰めた物を示しています。この旅客のタグが付いた手荷物がこれらの写真、重量、中身と一致しない場合、タグがこの旅客の手荷物から付け替えられた可能性があります。',
      notAirlineDocument: 'これは航空会社の発行する書類ではありません。',
      passengerAndFlight: '旅客と便',
      passenger: '旅客',
      flight: '便名',
      departure: '出発',
      checkedBags: '預け入れ手荷物',
      checkInDesk: 'チェックインカウンター',
      location: '場所',
      tagNumber: 'タグ番号',
      tagIssuedBy: 'タグ発行元',
      weightAtCheckIn: 'チェックイン時の重量',
      weightAtHome: '出発前に自宅で量った重量',
      noAirportPhotos: '空港内では写真を撮影しておらず、その必要もありません。各手荷物は自宅で記録されており、撮影に関する規則が異なる場所では写真を求めていません。チェックインカウンターでのタグ番号と重量は、入力またはスキャンされたものです。',
      howToRecognise: '見分け方',
      closure: '荷物の封印',
      packedContents: '中身',
      video: '動画',
      atTheCarousel: '手荷物受取ターンテーブルにて',
      signature: '署名',
      signedByPhone: ({required key}) => '旅客のスマートフォンで署名済み。鍵のフィンガープリント：$key',
      signatureShows: 'この署名は、このスマートフォンが署名した後に記録が変更されていないことを示します。いつ署名したかを示すものではありません。',
      phoneTime: '時刻はスマートフォンの時計によるもので、外部の機関による確認は受けていません。',
      notSigned: '署名はありません。',
      fingerprint: 'フィンガープリント（SHA-256）',
      translationNote: 'この翻訳は便宜上のものです。英語の原文と封印されたデータが正式なものとなります。',
    ),
  ),
  Lang.ko: _Translation(
    emergency: EmergencyStrings(
      title: '여행자 진술서',
      innocent: '저는 불법적인 물건을 짐에 전혀 넣지 않았습니다. 항공사가 발행한 제 수하물 태그가 제 것이 아닌 가방으로 옮겨졌을 수 있습니다.',
      recorded: ({required time}) => '이 앱에서 제 위탁 수하물을 기록했으며, 제 휴대전화 시계 기준 $time UTC에 그 기록을 봉인했습니다.',
      fingerprint: ({required fingerprint}) => '기록의 디지털 지문: $fingerprint',
      copySentTo: ({required name}) => '기록 사본을 $name에게 보냈습니다.',
      myBags: '제 수하물',
      tagNumber: '태그 번호',
      weight: '체크인 시 무게',
      showRecord: '제 기록과 이 가방을 대조해 주십시오. 기록에는 제 가방의 외관, 무게, 내용물이 나와 있습니다.',
      cctv: ({required flight, required date, required airport}) => '$date $airport의 $flight편 관련 CCTV 영상과 수하물 처리 기록을 보존해 주십시오.',
      rights: '어떤 질문에든 답하기 전에 변호사 및 본국 영사관과 이야기할 수 있게 해 주실 것을 요청합니다.',
    ),
    report: ReportStrings(
      title: '위탁 수하물 기록',
      notice: ({required time}) =>
          '승객이 기록하고 승객의 휴대전화 시계 기준 $time에 봉인한 기록입니다. 각 위탁 수하물과 항공사 태그, 무게, 그 안에 넣은 물품을 보여 줍니다. 이 승객의 태그가 붙은 가방이 이 사진, 무게 또는 내용물과 일치하지 않는다면, 태그가 이 승객의 가방에서 옮겨졌을 수 있습니다.',
      notAirlineDocument: '이 문서는 항공사 문서가 아닙니다.',
      passengerAndFlight: '승객 및 항공편',
      passenger: '승객',
      flight: '항공편',
      departure: '출발',
      checkedBags: '위탁 수하물',
      checkInDesk: '체크인 카운터',
      location: '위치',
      tagNumber: '태그 번호',
      tagIssuedBy: '태그 발행처',
      weightAtCheckIn: '체크인 시 무게',
      weightAtHome: '출발 전 집에서 잰 무게',
      noAirportPhotos:
          '공항 안에서는 사진을 찍지 않았으며 그럴 필요도 없습니다. 각 수하물은 집에서 기록되었고, 촬영 규정이 다른 곳에서는 사진을 요구하지 않습니다. 체크인 카운터의 태그 번호와 무게는 직접 입력하거나 스캔한 것입니다.',
      howToRecognise: '식별 방법',
      closure: '가방 봉인',
      packedContents: '내용물',
      video: '동영상',
      atTheCarousel: '수하물 수취대에서',
      signature: '서명',
      signedByPhone: ({required key}) => '승객의 휴대전화에서 서명했습니다. 키의 디지털 지문: $key',
      signatureShows: '이 서명은 이 휴대전화가 서명한 이후 기록이 변경되지 않았음을 보여 줍니다. 서명한 시각을 보여 주지는 않습니다.',
      phoneTime: '시각은 휴대전화의 시계를 따른 것이며, 외부 기관이 확인하지 않았습니다.',
      notSigned: '서명되지 않았습니다.',
      fingerprint: '디지털 지문(SHA-256)',
      translationNote: '이 번역은 편의를 위해 제공됩니다. 영어 원문과 봉인된 데이터가 우선합니다.',
    ),
  ),
  Lang.pt: _Translation(
    emergency: EmergencyStrings(
      title: 'Declaração de um viajante',
      innocent: 'Não coloquei nada ilegal na minha bagagem. A minha etiqueta de bagagem da companhia aérea pode ter sido transferida para uma mala que não é minha.',
      recorded: ({required time}) =>
          'Documentei minhas malas despachadas neste aplicativo e selei esse registro em $time UTC, segundo o relógio do meu celular.',
      fingerprint: ({required fingerprint}) => 'Impressão digital do registro: $fingerprint',
      copySentTo: ({required name}) => 'Uma cópia do registro foi enviada para $name.',
      myBags: 'Minhas malas',
      tagNumber: 'Número da etiqueta',
      weight: 'Peso no check-in',
      showRecord:
          'Por favor, compare o meu registro com a mala: ele mostra a aparência das minhas malas, quanto pesavam e o que continham.',
      cctv: ({required flight, required date, required airport}) =>
          'Solicito que sejam preservadas as gravações do circuito fechado de televisão (CFTV) e os registros de manuseio de bagagem do voo $flight de $date em $airport.',
      rights: 'Peço para falar com um advogado e com o consulado do meu país antes de responder a qualquer pergunta.',
    ),
    report: ReportStrings(
      title: 'Registro da bagagem despachada',
      notice: ({required time}) =>
          'Registrado pelo passageiro e selado em $time, segundo o relógio do seu celular. Mostra cada mala despachada, a sua etiqueta da companhia aérea, o seu peso e o que continha. Se uma mala com a etiqueta deste passageiro não corresponder a estas fotos, a este peso ou a este conteúdo, a etiqueta pode ter sido transferida da mala do passageiro.',
      notAirlineDocument: 'Este não é um documento de companhia aérea.',
      passengerAndFlight: 'Passageiro e voo',
      passenger: 'Passageiro',
      flight: 'Voo',
      departure: 'Partida',
      checkedBags: 'Malas despachadas',
      checkInDesk: 'Balcão de check-in',
      location: 'Local',
      tagNumber: 'Número da etiqueta',
      tagIssuedBy: 'Etiqueta emitida por',
      weightAtCheckIn: 'Peso no check-in',
      weightAtHome: 'Peso em casa, antes da viagem',
      noAirportPhotos: 'Nenhuma foto foi tirada dentro do aeroporto, e nenhuma é necessária: cada mala foi registrada em casa, e não se pedem fotos onde as regras sobre fotografia variam. Os números das etiquetas e os pesos no balcão de check-in foram digitados ou escaneados.',
      howToRecognise: 'Como reconhecê-la',
      closure: 'Lacre da mala',
      packedContents: 'Conteúdo da mala',
      video: 'Vídeo',
      atTheCarousel: 'Na esteira de bagagens',
      signature: 'Assinatura',
      signedByPhone: ({required key}) => 'Assinado no celular do passageiro. Impressão digital da chave: $key',
      signatureShows:
          'A assinatura mostra que o registro não foi alterado desde que este celular o assinou. Não mostra quando isso aconteceu.',
      phoneTime: 'A hora vem do relógio do celular. Nenhuma autoridade externa a confirmou.',
      notSigned: 'Não assinado.',
      fingerprint: 'Impressão digital (SHA-256)',
      translationNote: 'Esta tradução é fornecida por conveniência. Prevalecem o texto em inglês e os dados selados.',
    ),
  ),
  Lang.ru: _Translation(
    emergency: EmergencyStrings(
      title: 'Заявление путешественника',
      innocent: 'Мной не было упаковано ничего незаконного. Возможно, мою багажную бирку авиакомпании перевесили на сумку, которая мне не принадлежит.',
      recorded: ({required time}) =>
          'Мной в этом приложении был задокументирован мой сданный багаж, и эта запись была запечатана в $time UTC по часам моего телефона.',
      fingerprint: ({required fingerprint}) => 'Цифровой отпечаток записи: $fingerprint',
      copySentTo: ({required name}) => 'Копия записи была отправлена получателю: $name.',
      myBags: 'Мой багаж',
      tagNumber: 'Номер бирки',
      weight: 'Вес при регистрации',
      showRecord:
          'Прошу сравнить мою запись с этой сумкой: в записи показано, как выглядели мои сумки, сколько они весили и что в них находилось.',
      cctv: ({required flight, required date, required airport}) =>
          'Прошу сохранить записи камер видеонаблюдения и данные об обработке багажа рейса $flight от $date в аэропорту $airport.',
      rights:
          'Прежде чем отвечать на какие-либо вопросы, я прошу дать мне возможность поговорить с адвокатом и с консульством моей страны.',
    ),
    report: ReportStrings(
      title: 'Запись о сданном багаже',
      notice: ({required time}) =>
          'Составлена пассажиром и запечатана в $time по часам его телефона. В ней указаны каждое место сданного багажа, его бирка авиакомпании, вес и уложенное в него содержимое. Если сумка с биркой этого пассажира не соответствует этим фотографиям, весу или содержимому, бирка могла быть перевешена с сумки этого пассажира.',
      notAirlineDocument: 'Это не документ авиакомпании.',
      passengerAndFlight: 'Пассажир и рейс',
      passenger: 'Пассажир',
      flight: 'Рейс',
      departure: 'Вылет',
      checkedBags: 'Сданный багаж',
      checkInDesk: 'Стойка регистрации',
      location: 'Место',
      tagNumber: 'Номер бирки',
      tagIssuedBy: 'Кем выдана бирка',
      weightAtCheckIn: 'Вес при регистрации',
      weightAtHome: 'Вес дома, до поездки',
      noAirportPhotos: 'В аэропорту фотографии не делались, и они не нужны: каждая сумка была записана дома, а там, где правила фотосъёмки различаются, фотографии не требуются. Номера бирок и вес у стойки регистрации были введены вручную или отсканированы.',
      howToRecognise: 'Отличительные признаки',
      closure: 'Пломба на сумке',
      packedContents: 'Содержимое',
      video: 'Видео',
      atTheCarousel: 'У багажной ленты',
      signature: 'Подпись',
      signedByPhone: ({required key}) => 'Подписано на телефоне пассажира. Цифровой отпечаток ключа: $key',
      signatureShows:
          'Подпись показывает, что запись не менялась с тех пор, как этот телефон её подписал. Она не показывает, когда это было.',
      phoneTime: 'Время взято с часов телефона. Никакая сторонняя организация его не подтвердила.',
      notSigned: 'Не подписано.',
      fingerprint: 'Цифровой отпечаток (SHA-256)',
      translationNote: 'Этот перевод предоставлен для удобства. Определяющими являются текст на английском языке и запечатанные данные.',
    ),
  ),
  Lang.es: _Translation(
    emergency: EmergencyStrings(
      title: 'Declaración de un viajero',
      innocent: 'No he puesto nada ilegal en mi equipaje. Es posible que mi etiqueta de equipaje de la aerolínea haya sido trasladada a una maleta que no es mía.',
      recorded: ({required time}) =>
          'Dejé constancia de mis maletas facturadas en esta aplicación y sellé ese registro el $time UTC, según el reloj de mi teléfono.',
      fingerprint: ({required fingerprint}) => 'Huella digital del registro: $fingerprint',
      copySentTo: ({required name}) => 'Se envió una copia del registro a $name.',
      myBags: 'Mis maletas',
      tagNumber: 'Número de etiqueta',
      weight: 'Peso al facturar',
      showRecord: 'Por favor, compare mi registro con la maleta: muestra cómo eran mis maletas, cuánto pesaban y qué contenían.',
      cctv: ({required flight, required date, required airport}) =>
          'Solicito que se conserven las grabaciones de las cámaras de videovigilancia (CCTV) y los registros de manipulación del equipaje del vuelo $flight del $date en $airport.',
      rights: 'Solicito hablar con un abogado y con el consulado de mi país antes de responder a cualquier pregunta.',
    ),
    report: ReportStrings(
      title: 'Registro del equipaje facturado',
      notice: ({required time}) =>
          'Registrado por el pasajero y sellado el $time, según el reloj de su teléfono. Muestra cada maleta facturada, su etiqueta de la aerolínea, su peso y lo que contenía. Si una maleta que lleva la etiqueta de este pasajero no coincide con estas fotos, este peso o este contenido, es posible que la etiqueta haya sido trasladada desde la maleta del pasajero.',
      notAirlineDocument: 'Este no es un documento de una aerolínea.',
      passengerAndFlight: 'Pasajero y vuelo',
      passenger: 'Pasajero',
      flight: 'Vuelo',
      departure: 'Salida',
      checkedBags: 'Maletas facturadas',
      checkInDesk: 'Mostrador de facturación',
      location: 'Ubicación',
      tagNumber: 'Número de etiqueta',
      tagIssuedBy: 'Etiqueta emitida por',
      weightAtCheckIn: 'Peso al facturar',
      weightAtHome: 'Peso en casa, antes del viaje',
      noAirportPhotos: 'No se tomaron fotos dentro del aeropuerto, y no hacen falta: cada maleta se registró en casa, y no se piden fotos donde las normas sobre fotografía varían. Los números de etiqueta y los pesos en el mostrador de facturación se escribieron o se escanearon.',
      howToRecognise: 'Cómo reconocerla',
      closure: 'Precinto de la maleta',
      packedContents: 'Contenido de la maleta',
      video: 'Video',
      atTheCarousel: 'En la cinta de recogida de equipaje',
      signature: 'Firma',
      signedByPhone: ({required key}) => 'Firmado en el teléfono del pasajero. Huella digital de la clave: $key',
      signatureShows: 'La firma muestra que el registro no ha cambiado desde que este teléfono lo firmó. No muestra cuándo fue.',
      phoneTime: 'La hora procede del reloj del teléfono. Ninguna autoridad externa la ha confirmado.',
      notSigned: 'Sin firmar.',
      fingerprint: 'Huella digital (SHA-256)',
      translationNote: 'Esta traducción se ofrece para mayor comodidad. Prevalecen el texto en inglés y los datos sellados.',
    ),
  ),
  Lang.th: _Translation(
    emergency: EmergencyStrings(
      title: 'คำแถลงของผู้เดินทาง',
      innocent: 'ข้าพเจ้าไม่ได้บรรจุสิ่งของผิดกฎหมายใด ๆ ลงในสัมภาระ ป้ายสัมภาระที่สายการบินออกให้ข้าพเจ้าอาจถูกย้ายไปติดกับกระเป๋าที่ไม่ใช่ของข้าพเจ้า',
      recorded: ({required time}) =>
          'ข้าพเจ้าได้บันทึกสัมภาระโหลดใต้ท้องเครื่องของข้าพเจ้าไว้ในแอปนี้ และได้ปิดผนึกบันทึกดังกล่าวเมื่อ $time UTC ตามนาฬิกาในโทรศัพท์ของข้าพเจ้า',
      fingerprint: ({required fingerprint}) => 'ลายนิ้วมือดิจิทัลของบันทึก: $fingerprint',
      copySentTo: ({required name}) => 'ได้ส่งสำเนาของบันทึกนี้ให้แก่ $name แล้ว',
      myBags: 'กระเป๋าของข้าพเจ้า',
      tagNumber: 'หมายเลขป้ายสัมภาระ',
      weight: 'น้ำหนักขณะเช็กอิน',
      showRecord:
          'โปรดเปรียบเทียบบันทึกของข้าพเจ้ากับกระเป๋าใบนี้ บันทึกแสดงลักษณะภายนอกของกระเป๋าของข้าพเจ้า น้ำหนัก และสิ่งของที่บรรจุอยู่ภายใน',
      cctv: ({required flight, required date, required airport}) =>
          'โปรดเก็บรักษาภาพจากกล้องวงจรปิด (CCTV) และบันทึกการจัดการสัมภาระของเที่ยวบิน $flight วันที่ $date ที่ $airport',
      rights: 'ข้าพเจ้าขอพูดคุยกับทนายความและสถานกงสุลของประเทศข้าพเจ้าก่อนตอบคำถามใด ๆ',
    ),
    report: ReportStrings(
      title: 'บันทึกสัมภาระโหลดใต้ท้องเครื่อง',
      notice: ({required time}) =>
          'ผู้โดยสารบันทึกไว้และปิดผนึกเมื่อ $time ตามนาฬิกาในโทรศัพท์ของผู้โดยสาร บันทึกนี้แสดงสัมภาระโหลดใต้ท้องเครื่องแต่ละใบ ป้ายสัมภาระของสายการบิน น้ำหนัก และสิ่งของที่บรรจุไว้ภายใน หากกระเป๋าที่ติดป้ายสัมภาระของผู้โดยสารรายนี้ไม่ตรงกับภาพถ่าย น้ำหนัก หรือสิ่งของเหล่านี้ ป้ายนั้นอาจถูกย้ายมาจากกระเป๋าของผู้โดยสาร',
      notAirlineDocument: 'เอกสารนี้ไม่ใช่เอกสารของสายการบิน',
      passengerAndFlight: 'ผู้โดยสารและเที่ยวบิน',
      passenger: 'ผู้โดยสาร',
      flight: 'เที่ยวบิน',
      departure: 'การออกเดินทาง',
      checkedBags: 'สัมภาระโหลดใต้ท้องเครื่อง',
      checkInDesk: 'เคาน์เตอร์เช็กอิน',
      location: 'สถานที่',
      tagNumber: 'หมายเลขป้ายสัมภาระ',
      tagIssuedBy: 'ผู้ออกป้ายสัมภาระ',
      weightAtCheckIn: 'น้ำหนักขณะเช็กอิน',
      weightAtHome: 'น้ำหนักที่บ้านก่อนเดินทาง',
      noAirportPhotos: 'ไม่มีการถ่ายภาพภายในสนามบิน และไม่จำเป็นต้องถ่าย กระเป๋าแต่ละใบได้รับการบันทึกที่บ้าน และไม่มีการขอให้ถ่ายภาพในที่ที่กฎการถ่ายภาพแตกต่างกัน หมายเลขป้ายและน้ำหนักที่เคาน์เตอร์เช็กอินได้มาจากการพิมพ์หรือการสแกน',
      howToRecognise: 'ลักษณะที่ใช้สังเกต',
      closure: 'ซีลปิดกระเป๋า',
      packedContents: 'สิ่งของที่บรรจุ',
      video: 'วิดีโอ',
      atTheCarousel: 'ที่สายพานรับกระเป๋า',
      signature: 'การลงนาม',
      signedByPhone: ({required key}) => 'ลงนามบนโทรศัพท์ของผู้โดยสาร ลายนิ้วมือดิจิทัลของกุญแจ: $key',
      signatureShows: 'การลงนามนี้แสดงว่าบันทึกไม่ได้ถูกเปลี่ยนแปลงนับตั้งแต่โทรศัพท์เครื่องนี้ลงนาม แต่ไม่ได้แสดงว่าลงนามเมื่อใด',
      phoneTime: 'เวลามาจากนาฬิกาของโทรศัพท์ และไม่มีหน่วยงานภายนอกใดยืนยันเวลานี้',
      notSigned: 'ไม่ได้ลงนาม',
      fingerprint: 'ลายนิ้วมือดิจิทัล (SHA-256)',
      translationNote: 'คำแปลนี้จัดทำขึ้นเพื่อความสะดวก ข้อความภาษาอังกฤษและข้อมูลที่ปิดผนึกไว้เป็นฉบับที่ใช้อ้างอิง',
    ),
  ),
  Lang.tr: _Translation(
    emergency: EmergencyStrings(
      title: 'Bir yolcunun beyanı',
      innocent: 'Bagajıma yasa dışı hiçbir şey koymadım. Havayolu bagaj etiketim, bana ait olmayan bir bavula aktarılmış olabilir.',
      recorded: ({required time}) =>
          'Teslim ettiğim bavulları bu uygulamada kayıt altına aldım ve bu kaydı telefonumun saatine göre $time UTC’de mühürledim.',
      fingerprint: ({required fingerprint}) => 'Kaydın dijital parmak izi: $fingerprint',
      copySentTo: ({required name}) => 'Kaydın bir kopyası $name adlı kişiye gönderildi.',
      myBags: 'Bagajlarım',
      tagNumber: 'Etiket numarası',
      weight: 'Check-in sırasındaki ağırlık',
      showRecord: 'Lütfen kaydımı bavulla karşılaştırın: Kayıt, bavullarımın nasıl göründüğünü, ne kadar ağır olduklarını ve içlerinde ne bulunduğunu göstermektedir.',
      cctv: ({required flight, required date, required airport}) =>
          'Lütfen $flight sefer sayılı uçuşa ($date, $airport) ait güvenlik kamerası (CCTV) görüntülerini ve bagaj elleçleme kayıtlarını muhafaza edin.',
      rights: 'Herhangi bir soruyu yanıtlamadan önce bir avukatla ve ülkemin konsolosluğuyla görüşmeyi talep ediyorum.',
    ),
    report: ReportStrings(
      title: 'Teslim edilen bagaj kaydı',
      notice: ({required time}) =>
          'Yolcu tarafından kayıt altına alınmış ve yolcunun telefonunun saatine göre $time tarihinde mühürlenmiştir. Kayıtta teslim edilen her bavul, bavulun havayolu etiketi, ağırlığı ve içine konulan eşyalar yer almaktadır. Bu yolcunun etiketini taşıyan bir bavul bu fotoğraflar, ağırlık veya içerikle uyuşmuyorsa, etiket yolcunun kendi bavulundan başka bir bavula aktarılmış olabilir.',
      notAirlineDocument: 'Bu belge bir havayolu belgesi değildir.',
      passengerAndFlight: 'Yolcu ve uçuş',
      passenger: 'Yolcu',
      flight: 'Uçuş',
      departure: 'Kalkış',
      checkedBags: 'Teslim edilen bagajlar',
      checkInDesk: 'Check-in bankosu',
      location: 'Konum',
      tagNumber: 'Etiket numarası',
      tagIssuedBy: 'Etiketi düzenleyen',
      weightAtCheckIn: 'Check-in sırasındaki ağırlık',
      weightAtHome: 'Yolculuktan önce evdeki ağırlık',
      noAirportPhotos: 'Havalimanı içinde fotoğraf çekilmedi ve buna gerek de yok: her bavul evde kaydedildi ve fotoğraf kurallarının farklı olduğu yerlerde fotoğraf istenmez. Check-in bankosundaki etiket numaraları ve ağırlıklar elle yazılarak ya da taranarak girildi.',
      howToRecognise: 'Nasıl tanınır',
      closure: 'Bavuldaki mühür',
      packedContents: 'Bavulun içindekiler',
      video: 'Video',
      atTheCarousel: 'Bagaj bandında',
      signature: 'İmza',
      signedByPhone: ({required key}) => 'Yolcunun telefonunda imzalandı. Anahtarın dijital parmak izi: $key',
      signatureShows: 'İmza, bu telefonun imzalamasından bu yana kaydın değişmediğini gösterir. Bunun ne zaman olduğunu göstermez.',
      phoneTime: 'Zaman bilgisi telefonun saatinden alınmıştır. Hiçbir dış kurum bunu doğrulamamıştır.',
      notSigned: 'İmzalanmadı.',
      fingerprint: 'Dijital parmak izi (SHA-256)',
      translationNote: 'Bu çeviri kolaylık sağlamak amacıyla sunulmuştur. Esas alınan, İngilizce metin ve mühürlü verilerdir.',
    ),
  ),
};
