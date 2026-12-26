import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The app is free, hosts nothing and never goes online. These hold it to
/// that: code that could connect fails here before it reaches a phone.
void main() {
  final code = [
    for (final file in Directory('lib').listSync(recursive: true))
      if (file is File && file.path.endsWith('.dart')) (path: file.path, text: file.readAsStringSync()),
  ];

  test('no code opens a connection', () {
    final connects = RegExp(
      r'package:(?:http|dio|web_socket\w*|grpc|firebase\w*|sentry\w*|flutter_webrtc|in_app_purchase\w*)/'
      r"|dart:(?:html|js_interop)'"
      r'|\b(?:HttpClient|HttpServer|WebSocket|RawSocket|SecureSocket|RawDatagramSocket|ServerSocket|InternetAddress)\b'
      r'|\bSocket\.connect\b|\bNetworkImage\b|\bImage\.network\b|\bSvgPicture\.network\b|\bNetworkAssetBundle\b'
      r'|\bVideoPlayerController\.network\w*|\bUrlSource\b|\bPdfGoogleFonts\b|\bnetworkImage\b',
    );

    expect(code, isNotEmpty);
    expect([
      for (final (:path, :text) in code)
        for (final match in connects.allMatches(text)) '$path: ${match[0]}',
    ], isEmpty);
  });

  test('the app itself depends on no network package', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    final direct = pubspec.substring(pubspec.indexOf('\ndependencies:'), pubspec.indexOf('\ndev_dependencies:'));

    expect(
      RegExp(
        r'^  (?:http|dio|web_socket\w*|grpc|firebase\w*|sentry\w*|flutter_webrtc|in_app_purchase\w*):',
        multiLine: true,
      ).hasMatch(direct),
      isFalse,
    );
  });

  test('Android refuses the app any connection, whatever a library asks for', () {
    final manifest = File('android/app/src/main/AndroidManifest.xml').readAsStringSync();

    for (final permission in ['INTERNET', 'ACCESS_NETWORK_STATE']) {
      expect(manifest, contains('<uses-permission android:name="android.permission.$permission" tools:node="remove" />'));
    }
  });
}
