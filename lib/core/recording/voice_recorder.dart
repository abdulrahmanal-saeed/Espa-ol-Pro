import 'dart:io';

import 'package:audioplayers/audioplayers.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

/// Records the learner's own voice to compare it with the model by ear.
///
/// One take at a time, in the app's temporary folder. It is never uploaded,
/// never analysed and never scored.
abstract class VoiceRecorder {
  /// Starts a new take, replacing the previous one. False when the
  /// microphone is not allowed or not available.
  Future<bool> start();

  /// Ends the take. False when nothing was recorded.
  Future<bool> stop();
  Future<void> play();
  Future<void> discard();
}

class DeviceVoiceRecorder implements VoiceRecorder {
  AudioRecorder? _recorder;
  AudioPlayer? _player;

  Future<File> _file() async =>
      File(p.join((await getTemporaryDirectory()).path, 'voice_take.m4a'));

  @override
  Future<bool> start() async {
    try {
      final recorder = _recorder ??= AudioRecorder();
      if (!await recorder.hasPermission()) return false;
      await discard();
      await recorder.start(
        const RecordConfig(numChannels: 1),
        path: (await _file()).path,
      );
      return true;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> stop() async {
    try {
      return await _recorder?.stop() != null && (await _file()).existsSync();
    } catch (_) {
      return false;
    }
  }

  @override
  Future<void> play() async {
    try {
      final player = _player ??= AudioPlayer();
      await player.stop();
      await player.play(DeviceFileSource((await _file()).path));
    } catch (_) {}
  }

  @override
  Future<void> discard() async {
    try {
      if (await _recorder?.isRecording() ?? false) await _recorder?.stop();
      await _player?.stop();
      final file = await _file();
      if (file.existsSync()) await file.delete();
    } catch (_) {}
  }
}
