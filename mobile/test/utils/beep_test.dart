import 'package:audioplayers/audioplayers.dart';
import 'package:bagtrail/utils/beep.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockPlayer extends Mock implements AudioPlayer {}

void main() {
  setUpAll(() {
    registerFallbackValue(PlayerMode.lowLatency);
    registerFallbackValue(ReleaseMode.stop);
    registerFallbackValue(AssetSource(beepAsset));
    registerFallbackValue(AssetBeeper.beepContext);
  });

  _MockPlayer player({bool loads = true}) {
    final p = _MockPlayer();
    when(() => p.setPlayerMode(any())).thenAnswer((_) async {});
    when(() => p.setAudioContext(any())).thenAnswer((_) async {});
    when(() => p.setReleaseMode(any())).thenAnswer((_) async {});
    when(() => p.setSource(any())).thenAnswer((_) async {
      if (!loads) throw Exception('no audio plugin');
    });
    when(() => p.stop()).thenAnswer((_) async {});
    when(() => p.resume()).thenAnswer((_) async {});
    when(() => p.dispose()).thenAnswer((_) async {});
    return p;
  }

  test('loads the beep once, in low-latency mode, and plays it from the start on every read', () async {
    final p = player();
    var made = 0;
    final beeper = AssetBeeper(
      player: () {
        made++;
        return p;
      },
    );

    await beeper.playBeep();
    await beeper.playBeep();

    expect(made, 1);
    verify(() => p.setPlayerMode(PlayerMode.lowLatency)).called(1);
    final source = verify(() => p.setSource(captureAny())).captured.single as AssetSource;
    expect(source.path, 'sounds/beep.wav');
    verify(() => p.stop()).called(2);
    verify(() => p.resume()).called(2);

    await beeper.dispose();
    verify(() => p.dispose()).called(1);
  });

  test('mixes with other sound and keeps to the silent switch', () async {
    final p = player();
    final beeper = AssetBeeper(player: () => p);

    await beeper.warmUp();

    final context = verify(() => p.setAudioContext(captureAny())).captured.single as AudioContext;
    expect(context.iOS.category, AVAudioSessionCategory.ambient);
    expect(context.android.audioFocus, AndroidAudioFocus.none);
    expect(context.android.usageType, AndroidUsageType.assistanceSonification);
  });

  test('stays quiet when the sound cannot load, and tries again next time', () async {
    var players = 0;
    final beeper = AssetBeeper(
      player: () {
        players++;
        return player(loads: players > 1);
      },
    );

    await beeper.playBeep();
    expect(players, 1);

    await beeper.playBeep();
    expect(players, 2);
  });

  test('never throws when playing fails', () async {
    final p = player();
    when(() => p.resume()).thenThrow(Exception('audio focus lost'));
    final beeper = AssetBeeper(player: () => p);

    await expectLater(beeper.playBeep(), completes);
  });
}
