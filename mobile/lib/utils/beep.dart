import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The bundled scanner beep, as an `AssetSource` path (the audio cache adds
/// `assets/`).
const beepAsset = 'sounds/beep.wav';

/// Plays the short beep of a barcode scanner when a code is read.
abstract interface class Beeper {
  /// Plays the beep. Never throws: a phone that cannot play it stays quiet.
  Future<void> playBeep();

  Future<void> dispose();
}

/// The beep, loaded once and kept ready. Tests override this with a fake
/// (`test/fakes/fake_beeper.dart`), since there is no audio plugin there.
final beeperProvider = Provider<Beeper>((ref) {
  final beeper = AssetBeeper();
  ref.onDispose(beeper.dispose);
  return beeper;
});

/// Plays [beepAsset] through one low-latency player that keeps the sound
/// loaded, so the beep starts at once on every read.
///
/// The Capacitor app synthesised a 1750 Hz sine with Web Audio, and had to
/// unlock iOS's audio on the first tap; a bundled sound needs neither. The
/// beep mixes with whatever else is playing and keeps to the phone's silent
/// switch or ringer mode: the haptic that comes with a read still tells
/// the traveller it worked.
class AssetBeeper implements Beeper {
  AssetBeeper({AudioPlayer Function()? player}) : _newPlayer = player ?? AudioPlayer.new;

  final AudioPlayer Function() _newPlayer;
  Future<AudioPlayer?>? _player;

  /// A UI sound: on iOS the ambient session, which mixes with other audio
  /// and is silenced by the switch; on Android the sonification usage, which
  /// asks for no audio focus and follows the system volume.
  static final beepContext = AudioContext(
    android: const AudioContextAndroid(
      usageType: AndroidUsageType.assistanceSonification,
      contentType: AndroidContentType.sonification,
      audioFocus: AndroidAudioFocus.none,
    ),
    iOS: AudioContextIOS(category: AVAudioSessionCategory.ambient),
  );

  Future<AudioPlayer?> _load() async {
    final player = _newPlayer();
    try {
      await player.setPlayerMode(PlayerMode.lowLatency);
      await player.setAudioContext(beepContext);
      await player.setReleaseMode(ReleaseMode.stop);
      await player.setSource(AssetSource(beepAsset));
      return player;
    } catch (error) {
      debugPrint('Beep unavailable: $error');
      await player.dispose().catchError((_) {});
      return null;
    }
  }

  /// Loads the sound ahead of the first read. Safe to call more than once.
  Future<void> warmUp() async {
    await (_player ??= _load());
  }

  @override
  Future<void> playBeep() async {
    try {
      final player = await (_player ??= _load());
      if (player == null) {
        // Try loading again next time, as the Capacitor app retried a failed audio context.
        _player = null;
        return;
      }
      // Rewinds a beep still sounding from a quick second read.
      await player.stop();
      await player.resume();
    } catch (_) {
      // Sound is a nicety: never let it break a scan.
    }
  }

  @override
  Future<void> dispose() async {
    final player = await _player?.catchError((_) => null);
    _player = null;
    await player?.dispose().catchError((_) {});
  }
}
