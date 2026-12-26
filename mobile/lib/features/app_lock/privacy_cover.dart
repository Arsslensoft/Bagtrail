import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'app_lock.dart';

/// While the lock is on, hides the app in the app switcher: a cover over
/// the window on iOS (`PrivacyCoverChannel.swift`), and `FLAG_SECURE` on
/// Android (`MainActivity.kt`), which also blocks screenshots.
class PrivacyCover {
  const PrivacyCover([this._channel = const MethodChannel('com.arsslensoft.bagtrail/privacy_cover')]);

  final MethodChannel _channel;

  Future<void> setProtected(bool protected) async {
    try {
      await _channel.invokeMethod<void>('setProtected', {'protected': protected});
    } on MissingPluginException {
      // A platform without the channel: there is no app switcher to hide from.
    } on PlatformException catch (err) {
      debugPrint('Could not set the privacy cover: $err');
    }
  }
}

/// Keeps [cover] on while [lock] is on, from now on.
void keepPrivacyCover(AppLock lock, {PrivacyCover cover = const PrivacyCover()}) {
  bool? protected;
  void sync() {
    if (protected == lock.enabled) return;
    protected = lock.enabled;
    unawaited(cover.setProtected(lock.enabled));
  }

  lock.addListener(sync);
  sync();
}
