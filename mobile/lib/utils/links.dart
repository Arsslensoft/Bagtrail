import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

/// Opens [url] in the app it belongs to, or the browser. The app itself
/// never loads a page: a link opens only when the traveller taps it.
Future<void> openExternalUrl(Uri url) async {
  final opened = await launchUrl(url, mode: LaunchMode.externalApplication);
  if (!opened) throw PlatformException(code: 'launch_failed', message: "Couldn't open $url");
}
