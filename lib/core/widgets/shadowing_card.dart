import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../providers.dart';
import '../recording/voice_recorder.dart';
import 'common.dart';

/// Record yourself, then listen to your take next to the model.
///
/// Optional and self-judged: the take stays on the phone, is replaced by the
/// next one, and is deleted when this card goes away.
class ShadowingCard extends ConsumerStatefulWidget {
  const ShadowingCard({super.key, this.modelEs});

  /// Spanish to compare with; null when there is no single right sentence.
  final String? modelEs;

  /// A forgotten recording stops by itself.
  static const maxLength = Duration(seconds: 90);

  @override
  ConsumerState<ShadowingCard> createState() => _ShadowingCardState();
}

enum _Take { none, recording, ready }

class _ShadowingCardState extends ConsumerState<ShadowingCard> {
  late final VoiceRecorder _recorder = ref.read(voiceRecorderProvider);
  late final AppLifecycleListener _lifecycle;
  _Take _take = _Take.none;
  bool _denied = false;
  bool _busy = false;
  bool _used = false;
  Timer? _limit;

  @override
  void initState() {
    super.initState();
    // Never keep recording in the background.
    _lifecycle = AppLifecycleListener(
      onHide: () {
        if (_take == _Take.recording) _stop();
      },
    );
  }

  @override
  void didUpdateWidget(ShadowingCard old) {
    super.didUpdateWidget(old);
    // A new sentence needs a new take. Revealing the model of the same
    // question (null → text) keeps it: comparing is the whole point.
    if (old.modelEs != null &&
        old.modelEs != widget.modelEs &&
        _take != _Take.none) {
      _discard();
    }
  }

  @override
  void dispose() {
    _limit?.cancel();
    _lifecycle.dispose();
    if (_used) unawaited(_recorder.discard());
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    _busy = true;
    try {
      await action();
    } finally {
      _busy = false;
      if (mounted) setState(() {});
    }
  }

  Future<void> _start() => _run(() async {
    await ref.read(speechProvider).stop();
    _used = true;
    final ok = await _recorder.start();
    if (!mounted) {
      await _recorder.discard();
      return;
    }
    _denied = !ok;
    _take = ok ? _Take.recording : _Take.none;
    if (ok) _limit = Timer(ShadowingCard.maxLength, _stop);
  });

  Future<void> _stop() => _run(() async {
    _limit?.cancel();
    _take = await _recorder.stop() ? _Take.ready : _Take.none;
  });

  Future<void> _discard() => _run(() async {
    _limit?.cancel();
    await _recorder.discard();
    _take = _Take.none;
  });

  Future<void> _playTake() => _run(() async {
    await ref.read(speechProvider).stop();
    await _recorder.play();
  });

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final model = widget.modelEs;
    final small = t.textTheme.bodySmall!.copyWith(
      color: t.colorScheme.onSurfaceVariant,
      height: 1.6,
    );
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (_take == _Take.recording)
                  FilledButton.icon(
                    key: const ValueKey('voice-stop'),
                    style: FilledButton.styleFrom(
                      backgroundColor: t.colorScheme.error,
                      foregroundColor: t.colorScheme.onError,
                    ),
                    onPressed: _stop,
                    icon: const Icon(Icons.stop_rounded),
                    label: const Text('أوقف التسجيل'),
                  )
                else
                  OutlinedButton.icon(
                    key: const ValueKey('voice-record'),
                    onPressed: _start,
                    icon: const Icon(Icons.mic_rounded),
                    label: Text(
                      _take == _Take.ready ? 'سجّل من جديد' : 'سجّل صوتك',
                    ),
                  ),
                if (_take == _Take.ready) ...[
                  OutlinedButton.icon(
                    key: const ValueKey('voice-play'),
                    onPressed: _playTake,
                    icon: const Icon(Icons.play_arrow_rounded),
                    label: const Text('تسجيلي'),
                  ),
                  if (model != null)
                    OutlinedButton.icon(
                      key: const ValueKey('voice-model'),
                      onPressed: () => SpeakButton.play(context, ref, model),
                      icon: const Icon(Icons.volume_up_rounded),
                      label: const Text('النموذج'),
                    ),
                  IconButton(
                    key: const ValueKey('voice-delete'),
                    tooltip: 'احذف التسجيل',
                    onPressed: _discard,
                    icon: const Icon(Icons.delete_outline_rounded),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 8),
            Text(
              _denied
                  ? 'لم يبدأ التسجيل. اسمح للتطبيق باستعمال الميكروفون من إعدادات الجهاز. يمكنك المتابعة دون تسجيل.'
                  : 'اختياري: سجّل نفسك وقارن بأذنك. التسجيل يبقى على جهازك ويُحذف عند مغادرة الشاشة، ولا يقيّمه التطبيق.',
              key: const ValueKey('voice-note'),
              style: _denied
                  ? small.copyWith(color: t.colorScheme.error)
                  : small,
            ),
          ],
        ),
      ),
    );
  }
}
