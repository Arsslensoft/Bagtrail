import 'dart:convert';

import '../../core/time.dart';
import '../../utils/baggage_tag.dart';
import 'checks.dart' show alarming;
import 'events.dart';
import 'i18n.dart';
import 'location.dart';
import 'models.dart';
import 'seal.dart';
import 'sign.dart';

const _photoCaptions = {
  PhotoKind.bag: 'The whole bag, closed',
  PhotoKind.tag: 'Airline tag on the bag',
  PhotoKind.scale: 'Check-in scale',
  PhotoKind.packed: 'Packed, before closing',
  PhotoKind.closure: 'Seal on the zips',
  PhotoKind.stub: 'Claim stub, photographed after the airport',
};

/// What each carousel outcome means, in the report and on screen.
const arrivalLabels = {
  ArrivalOutcome.match: 'Collected: tag and bag both theirs',
  ArrivalOutcome.notMyBag: 'Their tag was on a bag that is not theirs',
  ArrivalOutcome.notYours: 'Scanned a tag that is not theirs',
  ArrivalOutcome.noTag: 'Their bag arrived without its tag',
  ArrivalOutcome.missing: 'Their bag did not arrive',
  ArrivalOutcome.tampered: 'Their bag, but with its seal broken, missing or changed, or a different weight',
};

const _closures = {ClosureKind.zipTie: 'Numbered zip tie', ClosureKind.tape: 'Security tape', ClosureKind.lock: 'Lock'};

const _from = {
  ValueFrom.typed: 'typed by the passenger',
  ValueFrom.scan: 'scanned from the claim stub',
  ValueFrom.photo: 'read from the photo',
};

const _events = {
  GuardEventType.bags: 'Picked the bags to check in',
  GuardEventType.desk: 'Check-in desk or location',
  GuardEventType.details: 'Changed a bag’s details',
  GuardEventType.photoAdded: 'Photo added',
  GuardEventType.photoRemoved: 'Photo removed',
  GuardEventType.videoAdded: 'Video added',
  GuardEventType.videoRemoved: 'Video removed',
  GuardEventType.sealed: 'Sealed',
  GuardEventType.unsealed: 'Unsealed to make changes',
  GuardEventType.signed: 'Signed by the phone',
  GuardEventType.shared: 'Sent to someone else',
  GuardEventType.arrival: 'Checked at the carousel',
  GuardEventType.arrivalSealed: 'Carousel checks sealed and signed by the phone',
  GuardEventType.arrivalPhotoAdded: 'Photo taken after the airport added to a carousel check',
  GuardEventType.cctvRequested: 'Asked for CCTV to be kept',
};

/// What an event is called in the report: an unseal says why, when it was not to make changes.
String _eventLabel(GuardEvent event) => switch (event.data['for']) {
  'desk' when event.knownType == GuardEventType.unsealed => 'Seal made at home followed by the check-in desk',
  'later' when event.knownType == GuardEventType.unsealed => 'Opened to add a photo taken after the airport',
  _ => _events[event.knownType] ?? event.type,
};

const _htmlEscapes = {'&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;'};

String _escapeHtml(String text) => text.replaceAllMapped(RegExp('[&<>"\']'), (m) => _htmlEscapes[m[0]]!);

/// `2026-10-13 08:12 UTC`: one clock for every reader, whatever their time zone.
String _utc(String iso) => _utcText(iso, 16);

/// With seconds, for the change log.
String _utcSeconds(String iso) => _utcText(iso, 19);

String _utcText(String iso, int length) {
  final time = parseIso(iso);
  if (time == null) return _escapeHtml(iso);
  return '${isoString(time).substring(0, length).replaceFirst('T', ' ')} UTC';
}

String _num(num value) => jsNumberString(value);

bool _has(String? text) => text != null && text.isNotEmpty;

/// A fingerprint or other code from the record, escaped like any other
/// value: the record is read back from storage, and the report is markup.
String _code(String text) => _escapeHtml(text);

/// A self-contained HTML page for the traveller to send to someone they
/// trust, or to show a lawyer or the police. It opens in any browser,
/// offline, and carries the exact sealed text, the phone's signature and
/// the key that checks it, so anyone can check them without the app.
///
/// [history] is every seal of the record, oldest first, to show its
/// history. [media] holds photos and videos as data URLs, by the SHA-256 of
/// their bytes. [arrivalsSealed] is false when some carousel checks came
/// after [arrivalSeal], which then doesn't cover them yet. [lang] is the
/// language of the country the traveller lands in; labels then show in
/// English and in it.
String buildReportHtml({
  required Seal seal,
  List<Seal> history = const [],
  required Map<String, String> media,
  List<ArrivalCheck> arrivals = const [],
  ArrivalSeal? arrivalSeal,
  List<ArrivalSeal> earlierArrivalSeals = const [],
  bool arrivalsSealed = true,
  List<GuardEvent> events = const [],
  Lang lang = Lang.en,
}) => _Report(
  seal: seal,
  history: history,
  media: media,
  arrivals: arrivals,
  arrivalSeal: arrivalSeal,
  earlierArrivalSeals: earlierArrivalSeals,
  arrivalsSealed: arrivalsSealed,
  events: events,
  lang: lang,
).build();

class _Report {
  _Report({
    required this.seal,
    required this.history,
    required this.media,
    required this.arrivals,
    required this.arrivalSeal,
    required this.earlierArrivalSeals,
    required this.arrivalsSealed,
    required this.events,
    required Lang lang,
  }) : manifest = parseManifest(seal),
       tr = lang == Lang.en ? null : reportStrings(lang),
       dir = isRtl(lang) ? ' dir="rtl"' : '';

  final Seal seal;
  final List<Seal> history;
  final Map<String, String> media;
  final List<ArrivalCheck> arrivals;
  final ArrivalSeal? arrivalSeal;
  final List<ArrivalSeal> earlierArrivalSeals;
  final bool arrivalsSealed;
  final List<GuardEvent> events;

  /// The seals before this one, oldest first: kept, each with its own signature.
  late final List<Seal> earlier = history.where((s) => s.sha256 != seal.sha256).toList();
  final SealManifest manifest;
  final ReportStrings en = reportStrings(Lang.en);
  final ReportStrings? tr;
  final String dir;

  /// An English label, with its translation after it when there is one.
  String label(String Function(ReportStrings strings) pick) {
    final translation = tr;
    return translation == null
        ? _escapeHtml(pick(en))
        : '${_escapeHtml(pick(en))} <span class="tr"$dir>· ${_escapeHtml(pick(translation))}</span>';
  }

  /// A table row headed by a label; nothing when [value] is missing. [raw] values are HTML already.
  String row(String Function(ReportStrings strings) pick, String? value, {bool raw = false}) => _row(label(pick), value, raw: raw);

  /// A table row headed by [heading], which is HTML already; nothing when [value] is missing.
  String textRow(String heading, String? value) => _row(heading, value);

  String _row(String th, String? value, {bool raw = false}) =>
      _has(value) ? '<tr><th>$th</th><td>${raw ? value : _escapeHtml(value!)}</td></tr>' : '';

  String place(GeoFix fix) =>
      '<a href="${_escapeHtml(mapLink(fix))}">${_num(fix.lat)}, ${_num(fix.lon)}</a> (±${_num(fix.accuracyM)} m, ${_utc(fix.at)})';

  late final Map<String, String> bagNames = {for (final bag in manifest.bags) bag.id: bag.name};
  late final Map<String, double?> weights = {for (final bag in manifest.bags) bag.id: bag.weightKg ?? bag.homeWeightKg};

  String figure({
    required String sha256,
    required String caption,
    String? takenAt,
    MediaSource? source,
    String? exifTakenAt,
    String? originalSha256,
    GeoFix? location,
  }) {
    final src = media[sha256];
    final origin = switch (source) {
      MediaSource.camera => 'Taken with the app’s camera',
      MediaSource.file =>
        'Picked from the phone’s files'
            '${_has(exifTakenAt) ? '; the camera says it was taken ${_escapeHtml(exifTakenAt!)}' : ''}'
            '${_has(originalSha256) ? '; original file <code>${_code(originalSha256!)}</code>' : ''}',
      null => '',
    };
    final image = src != null
        ? '<img src="${_escapeHtml(src)}" alt="${_escapeHtml(caption)}">'
        : '<div class="gone">No photo with this fingerprint on this device</div>';
    return '<figure>$image\n'
        '<figcaption>${_escapeHtml(caption)}${_has(takenAt) ? ' · ${_utc(takenAt!)}' : ''}${origin.isNotEmpty ? '<br>$origin' : ''}'
        '${location != null ? '<br>${place(location)}' : ''}<br><code>${_code(sha256)}</code></figcaption></figure>';
  }

  String videoFigure(ManifestVideo video) {
    final src = media[video.sha256];
    final duration = video.durationS;
    final player = src != null
        ? '<video controls playsinline preload="metadata" src="${_escapeHtml(src)}"></video>'
        : '<div class="gone">No video with this fingerprint on this device</div>';
    return '<figure>$player\n'
        '<figcaption>Video${duration != null && duration != 0 ? ', ${_num(duration)} s' : ''} · ${_utc(video.takenAt)}'
        '${video.source == MediaSource.file ? '<br>Picked from the phone’s files' : '<br>Recorded with the app’s camera'}'
        '<br><code>${_code(video.sha256)}</code></figcaption></figure>';
  }

  String bagSection(ManifestBag bag) {
    final airline = _has(bag.tagNumber) ? parseBaggageTag(bag.tagNumber)?.airline : null;
    final figures = [
      for (final photo in bag.photos)
        figure(
          sha256: photo.sha256,
          caption: _photoCaptions[photo.kind]!,
          takenAt: photo.takenAt,
          source: photo.source,
          exifTakenAt: photo.exifTakenAt,
          originalSha256: photo.originalSha256,
          location: photo.location,
        ),
      for (final sha256 in bag.packedPhotos ?? const <String>[]) figure(sha256: sha256, caption: 'Packed bag, from the claim pack'),
    ].join('\n');
    final videos = [for (final video in bag.videos ?? const <ManifestVideo>[]) videoFigure(video)].join('\n');
    final contents = bag.contents.isNotEmpty
        ? '<table class="contents"><thead><tr><th>Item</th><th>Barcode</th><th>Qty</th></tr></thead><tbody>${[for (final item in bag.contents) '<tr><td>${_escapeHtml(_has(item.brand) ? '${item.name} (${item.brand})' : item.name)}</td>'
                '<td><code>${_escapeHtml(item.barcode)}</code></td><td>${item.quantity}</td></tr>'].join()}</tbody></table>'
        : '<p class="muted">No packing list was recorded for this bag.</p>';
    final closure = bag.closure == null
        ? null
        : '${_closures[bag.closure!.kind]}${_has(bag.closure!.number) ? ' no. ${bag.closure!.number}' : ''}';
    final tag = _has(bag.tagNumber)
        ? '${formatBaggageTag(bag.tagNumber)}${bag.tagFrom != null ? ' (${_from[bag.tagFrom]})' : ''}'
        : 'Not recorded: the claim stub had not been handed over';

    return '<section class="bag">\n'
        '<h2>${_escapeHtml(bag.name)}</h2>\n'
        '<table>${row((s) => s.tagNumber, tag)}${row((s) => s.tagIssuedBy, airline != null ? '${airline.name} (${airline.iata})' : null)}'
        '${row((s) => s.weightAtCheckIn, bag.weightKg != null ? '${_num(bag.weightKg!)} kg${bag.weightFrom != null ? ' (${_from[bag.weightFrom]})' : ''}' : null)}'
        '${row((s) => s.weightAtHome, bag.homeWeightKg != null ? '${_num(bag.homeWeightKg!)} kg (typed by the passenger)' : null)}'
        '${row((s) => s.howToRecognise, bag.marks)}${row((s) => s.closure, closure)}</table>\n'
        '${figures.isNotEmpty ? '<div class="photos">$figures</div>' : ''}\n'
        '${videos.isNotEmpty ? '<h3>${label((s) => s.video)}</h3><div class="photos">$videos</div>' : ''}\n'
        '<h3>${label((s) => s.packedContents)}</h3>\n'
        '$contents\n'
        '</section>';
  }

  /// A paragraph in English, with its translation under it when there is one.
  String _both(String Function(ReportStrings strings) pick, {bool muted = false}) {
    final translation = tr;
    return '<p${muted ? ' class="muted"' : ''}>${_escapeHtml(pick(en))}'
        '${translation != null ? '<br><span class="tr"$dir>${_escapeHtml(pick(translation))}</span>' : ''}</p>';
  }

  /// Who signed [item], what that shows, and whose clock its time is from.
  String signatureBlock(Signable item) {
    final signature = item.signature;
    return [
      if (signature == null)
        _both((s) => s.notSigned)
      else ...[
        _both((s) => s.signedByPhone(key: shortKey(signature))),
        _both((s) => s.signatureShows),
      ],
      _both((s) => s.phoneTime),
    ].join('\n');
  }

  String arrivalLog() {
    if (arrivals.isEmpty) return '';
    final rows = [
      for (final check in arrivals)
        textRow(
          _utc(check.at),
          [
            arrivalLabels[check.outcome]!,
            ?(check.luggageId == null ? null : bagNames[check.luggageId]),
            if (_has(check.scannedTag)) 'tag ${formatBaggageTag(check.scannedTag!)}${check.tagFrom == ValueFrom.typed ? ' (typed)' : ''}',
            ?_arrivalWeight(check),
            ?_arrivalSeal(check),
          ].join(' · '),
        ),
    ].join();
    final photos = [
      for (final check in arrivals)
        for (final (photo, later) in [
          for (final photo in check.photos ?? const <GuardPhoto>[]) (photo, false),
          for (final photo in check.laterPhotos ?? const <GuardPhoto>[]) (photo, true),
        ])
          figure(
            sha256: photo.sha256,
            caption: '${later ? 'After the airport' : 'At the carousel'}: ${_photoCaptions[photo.kind]!.toLowerCase()}',
            takenAt: photo.takenAt,
            source: photo.source,
            exifTakenAt: photo.exifTakenAt,
            originalSha256: photo.originalSha256,
            location: photo.location,
          ),
    ];
    final seal = arrivalSeal;
    final problem = arrivals.any((check) => alarming.contains(check.outcome) || check.outcome == ArrivalOutcome.notYours);
    final asked = events.where((e) => e.knownType == GuardEventType.cctvRequested).firstOrNull;
    final cctv = !problem
        ? ''
        : asked != null
        ? '<p>The passenger asked the airline and both airports to keep their CCTV and baggage records for this flight (${_utc(asked.at)}).</p>'
        : '<p>The airline’s and both airports’ CCTV and baggage records for this flight can show who handled this bag. Ask them to keep it.</p>';
    final unsealed = seal == null
        ? ' They are not sealed yet.'
        : !arrivalsSealed
        ? ' Some of them, or photos added to them, came after the seal below, which does not cover them yet.'
        : '';
    return '<section><h2>${label((s) => s.atTheCarousel)}</h2><p class="muted">Recorded after the check-in seal'
        '${seal != null ? ', and sealed on their own (below)' : ''}.$unsealed</p><table>$rows</table>$cctv'
        '${photos.isNotEmpty ? '<div class="photos">${photos.join('\n')}</div>' : ''}'
        '${seal != null ? '<h3>Carousel checks seal</h3><div class="seal">${label((s) => s.fingerprint)}: ${_code(seal.sha256)}</div>${signatureBlock(seal)}' : ''}'
        '${earlierArrivalSeals.isNotEmpty ? '<h3>Earlier seals of the carousel checks</h3><p class="muted">Each was signed before a later check, or a photo taken after the airport, was added, and is kept unchanged.</p><table>${[for (final earlier in earlierArrivalSeals) textRow('Sealed ${_utc(earlier.sealedAt)}', '${_proof(earlier)} · ${earlier.sha256}')].join()}</table>' : ''}'
        '</section>';
  }

  String? _arrivalSeal(ArrivalCheck check) => switch (check.closureState) {
    ClosureState.intact => switch (check.closureNumberMatches) {
      true => 'seal on the zips unbroken, with the number recorded at home',
      false => 'seal on the zips unbroken, but with another number than the one recorded at home',
      null => 'seal on the zips unbroken',
    },
    ClosureState.broken => 'seal on the zips broken',
    ClosureState.missing => 'seal on the zips missing',
    null => null,
  };

  String? _arrivalWeight(ArrivalCheck check) {
    final weight = check.weightKg;
    if (weight == null) return null;
    final atCheckIn = check.luggageId == null ? null : weights[check.luggageId];
    if (atCheckIn == null) return 'weighed ${_num(weight)} kg';
    final change = weight - atCheckIn;
    final since = check.luggageId != null && manifest.bags.any((b) => b.id == check.luggageId && b.weightKg == null) ? 'home' : 'check-in';
    return 'weighed ${_num(weight)} kg (${change >= 0 ? '+' : ''}${change.toStringAsFixed(1)} kg since $since)';
  }

  /// Who signed an earlier seal, in words.
  static String _proof(Signable item) {
    final signature = item.signature;
    return signature == null ? 'not signed' : 'signed on the passenger’s phone, key ${shortKey(signature)}';
  }

  /// Whether the change log still starts with the entries this seal
  /// fingerprinted: its manifest holds how many there were and the hash of
  /// the last, which a log rewritten since would no longer have.
  ({bool ok, int count}) sealedLog() {
    final log = manifest.log;
    final count = log.count;
    final head = count == 0 ? genesis : (count <= events.length ? events[count - 1].hash : null);
    return (ok: count >= 0 && head == log.head, count: count);
  }

  String historySection() {
    if (earlier.isEmpty && events.isEmpty) return '';
    final seals = earlier.isEmpty
        ? ''
        : '<p>Earlier seals, each kept when a later one replaced it: the one made at home before the passenger left for the airport, '
              'or one the passenger unsealed to make changes. Each was signed on its own; its files are under “Checking it yourself”.</p>'
              '<table>${[for (final s in earlier) textRow('Version ${s.version}${isHomeSeal(s) ? ', at home' : ''}', 'sealed ${_utc(s.sealedAt)} by the phone’s clock${_has(s.supersededAt) ? ', replaced ${_utc(s.supersededAt!)}' : ''} · ${_proof(s)} · ${s.sha256}')].join()}</table>';
    var log = '';
    if (events.isNotEmpty) {
      final chain = verifyChain(events);
      final sealed = sealedLog();
      final entries = [
        for (final e in events)
          '<tr><td>${_num(e.seq)}</td><td>${_utcSeconds(e.at)}</td><td>${_escapeHtml(_eventLabel(e))}</td>'
              '<td><code>${_code(e.hash.length > 16 ? e.hash.substring(0, 16) : e.hash)}…</code></td></tr>',
      ].join();
      final matches = sealed.count == 0
          ? ''
          : sealed.ok
          ? ' The first ${sealed.count} entries are the ones version ${seal.version} sealed: the hash of entry ${sealed.count} is the one its fingerprinted text holds.'
          : ' <strong>The log does not start with the entries version ${seal.version} sealed: the hash of entry ${sealed.count} is not the one its fingerprinted text holds.</strong>';
      log =
          '<p>Every change to the record, in order, by the phone’s clock. Each entry carries the hash of the one before it, so an entry cannot be changed or '
          'removed without breaking every hash after it. '
          '${chain.ok ? 'The chain is intact.' : '<strong>The chain is broken at entry ${chain.brokenAt ?? '?'}.</strong>'}$matches</p>'
          '<table class="log"><thead><tr><th>#</th><th>When</th><th>What</th><th>Hash</th></tr></thead><tbody>$entries</tbody></table>';
    }
    return '<section><h2>History of this record</h2>\n$seals\n$log\n</section>';
  }

  /// Every sealed text in the report: this seal, the earlier versions, then
  /// the carousel checks.
  late final List<_Sealed> _sealed = [
    _Sealed(
      'This record, version ${seal.version}',
      heading: 'record.b64',
      name: 'record',
      signature: 'signature',
      item: seal,
      manifest: seal.manifest,
      sha256: seal.sha256,
    ),
    for (final s in earlier)
      _Sealed(
        'Version ${s.version}',
        heading: 'Version ${s.version}: record-v${s.version}.b64',
        name: 'record-v${s.version}',
        signature: 'signature-v${s.version}',
        item: s,
        manifest: s.manifest,
        sha256: s.sha256,
      ),
    for (final (i, s) in earlierArrivalSeals.indexed)
      _Sealed(
        'Earlier carousel checks ${i + 1}',
        heading: 'Earlier carousel checks: arrival-${i + 1}.b64',
        name: 'arrival-${i + 1}',
        signature: 'arrival-${i + 1}-signature',
        item: s,
        manifest: s.manifest,
        sha256: s.sha256,
      ),
    if (arrivalSeal case final s?)
      _Sealed(
        'Carousel checks',
        heading: 'Carousel checks: arrival.b64',
        name: 'arrival',
        signature: 'arrival-signature',
        item: s,
        manifest: s.manifest,
        sha256: s.sha256,
      ),
  ];

  /// The keys the phone signed with, by the file each is saved as: one,
  /// unless the app was installed again, or its data deleted, in between.
  late final Map<String, String> _keyFiles = () {
    final keys = <String, String>{};
    for (final sealed in _sealed) {
      final key = sealed.item.signature?.publicKey;
      if (key != null) keys.putIfAbsent(key, () => keys.isEmpty ? 'key.pem' : 'key-${keys.length + 1}.pem');
    }
    return keys;
  }();

  /// How to check the record and its signatures with openssl, and the files
  /// to do it with.
  String verifySection() {
    final byPhone = _sealed.where((s) => s.item.signature != null).firstOrNull;
    final steps = [
      'The record: <code>base64 -d record.b64 &gt; record.json</code>, then <code>sha256sum record.json</code>. The result must equal the '
          'fingerprint ${_code(seal.sha256)}. Any change to a tag number, weight, photo, video or item gives a different result. Each photo’s and '
          'video’s code above is the SHA-256 of that file.',
      if (byPhone != null) ...[_phoneSteps(byPhone), _keyStep()],
      if (_sealed.length > 1) 'Every other sealed text checks the same way, with its own files, listed here.${_fileTable()}',
    ];
    // The record alone checks with no openssl.
    final openssl = byPhone == null
        ? ''
        : ' (OpenSSL 3.0 or later; the <code>openssl</code> that comes with a Mac is another program, so install OpenSSL there first)';
    return '<section>\n'
        '<h2>Checking it yourself</h2>\n'
        '<p>It needs neither the app nor a connection. Save each block below to a file of the name shown, then run the commands$openssl.</p>\n'
        '<ol>\n'
        '${[for (final step in steps) '<li>$step</li>'].join('\n')}\n'
        '</ol>\n'
        '${_sealed.map(_files).join('\n')}\n'
        '</section>';
  }

  String _phoneSteps(_Sealed s) {
    final key = _keyFiles[s.item.signature!.publicKey]!;
    return 'The phone’s signature: <code>${s.signature}.b64</code> holds it, and <code>$key</code> the key that checks it.\n'
        '<pre>base64 -d ${s.name}.b64 &gt; ${s.name}.json\n'
        'base64 -d ${s.signature}.b64 &gt; ${s.signature}.bin\n'
        'openssl dgst -sha256 -binary -out ${s.name}.sha256 ${s.name}.json\n'
        'openssl pkeyutl -verify -pubin -inkey $key -rawin -in ${s.name}.sha256 -sigfile ${s.signature}.bin</pre>\n'
        'The last command must print “Signature Verified Successfully”. What the phone signed, with Ed25519, is the 32 bytes the third command '
        'writes: the SHA-256 of the sealed text. Change one byte of <code>${s.name}.json</code> and it prints “Signature Verification Failure”.';
  }

  /// What ties the key to the passenger, and what the signature leaves open.
  String _keyStep() =>
      'The key: ${[for (final MapEntry(key: pem, value: file) in _keyFiles.entries) '<code>openssl pkey -pubin -in $file -outform DER | openssl dgst -sha256</code> must give <code>${_code(keyFingerprint(pem))}</code>.'].join(' ')} '
      'Compare its start with the key in the passenger’s message that came with this file, or on their phone, not only with this report: anyone '
      'able to change this report could change the key and the signature in it too. The signature shows the record has not changed since the '
      'phone with this key signed it, not when that was. If this file came by email, the date the receiving mail server wrote in the message’s '
      'headers is separate evidence that the file existed by then, by a clock that is not the phone’s.';

  /// Which files go together, for a record with more than one sealed text.
  String _fileTable() {
    final rows = [
      for (final s in _sealed)
        '<tr><td>${s.what}</td><td>${[
          '<code>${s.name}.b64</code>',
          if (s.item.signature case final signature?) ...['<code>${s.signature}.b64</code>', '<code>${_keyFiles[signature.publicKey]}</code>'] else 'not signed',
        ].join(', ')}</td><td><code>${_code(s.sha256)}</code></td></tr>',
    ].join();
    return '<table class="log"><thead><tr><th>What</th><th>Files</th><th>Fingerprint</th></tr></thead><tbody>$rows</tbody></table>';
  }

  /// The blocks to save for one sealed text: the text, its signature, and
  /// the key when no block before it had it.
  String _files(_Sealed s) {
    String block(String heading, String text) => '<h3>$heading</h3>\n<pre>${_escapeHtml(text)}</pre>';
    final blocks = [block(s.heading, _base64(s.manifest))];
    if (s.item.signature case final signature?) {
      blocks.add(block('${s.signature}.b64', signature.signature));
      final first = _sealed.firstWhere((other) => other.item.signature?.publicKey == signature.publicKey);
      if (identical(first, s)) blocks.add(block(_keyFiles[signature.publicKey]!, signature.publicKey.trim()));
    }
    return blocks.join('\n');
  }

  String build() {
    final trip = manifest.trip;
    final passenger = manifest.passenger;
    final desk = manifest.desk;
    final route = _has(trip.from) && _has(trip.to) ? '${trip.from} → ${trip.to}' : null;
    final noticeTime = _utc(seal.sealedAt);
    final translation = tr;
    final previous = manifest.previous;
    final bags = [for (final bag in manifest.bags) bagSection(bag)].join('\n');
    // No photo from inside the airport is the normal case, and the report says so, so that none reads as a gap.
    final airportPhotos = manifest.bags.any((bag) => bag.photos.any((p) => p.kind == PhotoKind.scale || p.kind == PhotoKind.tag));
    final atHome = manifest.stage == homeStage || history.any(isHomeSeal);
    final noAirportPhotos = !atHome || manifest.bags.isEmpty || airportPhotos
        ? ''
        : '<p class="muted">${_escapeHtml(en.noAirportPhotos)}'
              '${translation != null ? '<br><span class="tr"$dir>${_escapeHtml(translation.noAirportPhotos)}</span>' : ''}</p>';

    return '''
<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Checked baggage record: ${_escapeHtml(trip.name)}</title>
<style>
$_css
</style>
</head>
<body>
<h1>${label((s) => s.title)}</h1>
<p class="muted">${_escapeHtml(trip.name)}${route != null ? ' · ${_escapeHtml(route)}' : ''}${_has(trip.flightNumber) ? ' · ${_escapeHtml(trip.flightNumber!)}' : ''} · version ${seal.version}${manifest.stage == homeStage ? ', sealed at home before the airport' : ''}</p>

<div class="notice">
<strong>${_escapeHtml(en.notice(time: noticeTime))}</strong> ${_escapeHtml(en.notAirlineDocument)}
${translation != null ? '<p class="tr"$dir>${_escapeHtml(translation.notice(time: noticeTime))} ${_escapeHtml(translation.notAirlineDocument)}</p><p class="muted"$dir>${_escapeHtml(translation.translationNote)}</p>' : ''}
<div class="seal">${label((s) => s.fingerprint)}: ${_code(seal.sha256)}</div>
${previous != null ? '<p class="muted">Replaces version ${previous.version} of this record (fingerprint ${_code(previous.sha256)}).</p>' : ''}
</div>

<div class="signature">
<strong>${label((s) => s.signature)}</strong>
${signatureBlock(seal)}
</div>
<p class="muted">$_clocks</p>

<h2>${label((s) => s.passengerAndFlight)}</h2>
<table>${row((s) => s.passenger, passenger?.name)}${row((s) => s.flight, passenger != null ? '${passenger.flight} · ${passenger.from} → ${passenger.to} · ${passenger.date}' : trip.flightNumber)}${row((s) => s.departure, _has(trip.departureAt) ? _utc(trip.departureAt!) : null)}${row((s) => s.checkInDesk, desk?.desk)}${row((s) => s.location, desk?.location != null ? place(desk!.location!) : null, raw: true)}${row((s) => s.checkedBags, '${manifest.bags.length}')}</table>
$noAirportPhotos

$bags

${arrivalLog()}

${historySection()}

${verifySection()}
</body>
</html>
''';
  }
}

String _base64(String text) => base64Encode(utf8.encode(text));

/// A sealed text and the names its files go by, without their endings.
class _Sealed {
  const _Sealed(
    this.what, {
    required this.heading,
    required this.name,
    required this.signature,
    required this.item,
    required this.manifest,
    required this.sha256,
  });

  final String what;
  final String heading;
  final String name;
  final String signature;
  final Signable item;
  final String manifest;
  final String sha256;
}

/// Which clock the times in the report are from.
const _clocks =
    'Times in this record are from the passenger’s phone, whose clock its owner can set. They are what the phone said: no outside authority '
    'confirmed them.';

const _css =
    'body{font:15px/1.5 system-ui,-apple-system,"Segoe UI",sans-serif;color:#15171c;background:#fff;max-width:860px;margin:0 auto;padding:24px 16px}\n'
    'h1{font-size:26px;margin:0 0 4px}h2{font-size:19px;margin:28px 0 8px}h3{font-size:15px;margin:18px 0 6px}\n'
    '.notice{background:#f4f1ff;border:1px solid #d9d0ff;border-radius:10px;padding:12px 14px;margin:16px 0}\n'
    '.signature{background:#effaf4;border:1px solid #bfe8d1;border-radius:10px;padding:12px 14px;margin:16px 0}.signature p{margin:4px 0}\n'
    '.seal{font-family:ui-monospace,Menlo,monospace;font-size:13px;word-break:break-all}\n'
    '.tr{color:#5b4bb7}\n'
    'table{border-collapse:collapse;width:100%}th,td{text-align:left;vertical-align:top;padding:5px 8px;border-bottom:1px solid #e6e8ec}\n'
    'th{width:38%;font-weight:600;color:#4a505c}.contents th,.log th{width:auto}\n'
    '.photos{display:grid;grid-template-columns:repeat(auto-fill,minmax(240px,1fr));gap:12px;margin-top:12px}\n'
    'figure{margin:0}img,video{width:100%;border-radius:8px;display:block;background:#000}figcaption{font-size:12px;color:#4a505c;margin-top:4px}\n'
    'code{font-family:ui-monospace,Menlo,monospace;font-size:11px;word-break:break-all}\n'
    '.gone{padding:40px 8px;text-align:center;background:#f2f3f5;border-radius:8px;color:#6b7280}\n'
    '.muted{color:#6b7280}.bag{border-top:2px solid #15171c;margin-top:28px}\n'
    'pre{white-space:pre-wrap;word-break:break-all;font-size:11px;background:#f6f7f9;padding:10px;border-radius:8px}';
