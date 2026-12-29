import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/ai/ai_provider.dart';
import '../../core/ai/tutor_engine.dart';
import '../../core/learning/progress_repository.dart';
import '../../core/providers.dart';
import '../../core/widgets/common.dart';
import '../library/library_screen.dart' show errorCategoryLabels;

/// Chat, role-play and writing correction through the AI service the learner
/// chose, with their own key. The conversation is kept in memory only.
class TutorScreen extends ConsumerStatefulWidget {
  const TutorScreen({super.key, this.initialMode});
  final String? initialMode;

  @override
  ConsumerState<TutorScreen> createState() => _TutorScreenState();
}

class _Turn {
  _Turn(this.text);
  final String text;
  TutorReply? reply;
}

class _TutorScreenState extends ConsumerState<TutorScreen> {
  late TutorMode _mode = TutorMode.byName(widget.initialMode);
  final _input = TextEditingController();
  final _scroll = ScrollController();
  final List<_Turn> _turns = [];
  final Set<TutorCorrection> _kept = {};
  final Stopwatch _watch = Stopwatch();
  AiException? _error;
  bool _busy = false;

  /// Bumped when the conversation is cleared, so a late answer to an old
  /// conversation is dropped.
  int _session = 0;

  /// Read early: `ref` cannot be used in [dispose].
  late final ProgressRepository _progress;

  @override
  void initState() {
    super.initState();
    _progress = ref.read(progressRepositoryProvider);
  }

  @override
  void dispose() {
    _logTime();
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _logTime() {
    if (_turns.isEmpty) return;
    _progress
        .logStudy(kind: 'tutor', seconds: _watch.elapsed.inSeconds)
        .ignore();
  }

  void _clear(TutorMode mode) {
    _logTime();
    setState(() {
      _session++;
      _mode = mode;
      _turns.clear();
      _kept.clear();
      _watch
        ..stop()
        ..reset();
      _error = null;
      _busy = false;
    });
  }

  /// The furthest level in which a lesson has been completed.
  String _levelCode() {
    final progress = ref.read(lessonProgressProvider).value ?? const {};
    var code = 'A1';
    for (final level in ref.read(contentProvider).levels) {
      if (level.units.any(
        (u) => u.lessons.any(
          (l) => ProgressRepository.isCompleted(progress[l.id]),
        ),
      )) {
        code = level.code;
      }
    }
    return code;
  }

  void _send() {
    final text = _input.text.trim();
    if (text.isEmpty || _busy) return;
    _input.clear();
    _turns.add(_Turn(text));
    _watch.start();
    _ask();
  }

  Future<void> _ask() async {
    final session = _session;
    setState(() {
      _busy = true;
      _error = null;
    });
    _scrollDown();
    final turn = _turns.last;
    // A text to correct stands alone; earlier ones would only add cost.
    final turns = _mode == TutorMode.writing ? [turn] : _turns;
    try {
      final reply = await ref
          .read(tutorEngineProvider)
          .ask(
            settings: ref.read(settingsProvider),
            mode: _mode,
            levelCode: _levelCode(),
            history: [
              for (final t in turns) ...[
                AiMessage.user(t.text),
                if (t.reply != null) AiMessage.tutor(t.reply!.es),
              ],
            ],
          );
      if (!mounted || session != _session) return;
      setState(() => turn.reply = reply);
    } on AiException catch (e) {
      if (!mounted || session != _session) return;
      setState(() => _error = e);
    } catch (_) {
      if (!mounted || session != _session) return;
      setState(() => _error = AiException.of(AiProblem.badReply));
    }
    setState(() => _busy = false);
    _scrollDown();
  }

  void _scrollDown() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (_scroll.hasClients) {
      _scroll.animateTo(
        _scroll.position.maxScrollExtent,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOut,
      );
    }
  });

  Future<void> _keep(TutorCorrection c) async {
    await _progress.addTutorCorrection(
      wrong: c.wrong,
      right: c.right,
      whyAr: c.whyAr,
      category: c.category,
    );
    if (mounted) setState(() => _kept.add(c));
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(settingsProvider);
    final hasKey = ref.watch(hasAiKeyProvider(s.aiProvider));
    final ready = s.aiEnabled && hasKey.value == true;
    return Scaffold(
      appBar: AppBar(
        title: const Text('المعلّم الذكي'),
        actions: [
          if (_turns.isNotEmpty)
            IconButton(
              key: const ValueKey('tutor-clear'),
              tooltip: 'محادثة جديدة',
              icon: const Icon(Icons.refresh_rounded),
              onPressed: () => _clear(_mode),
            ),
          IconButton(
            key: const ValueKey('tutor-settings'),
            tooltip: 'إعدادات المعلّم',
            icon: const Icon(Icons.tune_rounded),
            onPressed: () => context.push('/tutor/settings'),
          ),
        ],
      ),
      body: hasKey.isLoading
          ? const Center(child: CircularProgressIndicator())
          : ready
          ? _conversation(context)
          : const _SetupIntro(),
    );
  }

  Widget _conversation(BuildContext context) {
    final t = Theme.of(context);
    final s = ref.watch(settingsProvider);
    final today = ref.watch(aiUsageProvider).value?.requestsToday ?? 0;
    return SafeArea(
      child: Column(
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: Row(
              children: [
                for (final m in TutorMode.values)
                  Padding(
                    padding: const EdgeInsetsDirectional.only(end: 8),
                    child: ChoiceChip(
                      key: ValueKey('tutor-mode-${m.name}'),
                      label: Text(m.label),
                      selected: m == _mode,
                      onSelected: (_) {
                        if (m != _mode) _clear(m);
                      },
                    ),
                  ),
              ],
            ),
          ),
          Expanded(
            child: ListView(
              controller: _scroll,
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              children: [
                Text(
                  '${_mode.hint}. الردود من ${AiProvider.byId(s.aiProvider).label} وقد تخطئ.',
                  style: t.textTheme.bodySmall!.copyWith(
                    color: t.colorScheme.onSurfaceVariant,
                    height: 1.6,
                  ),
                ),
                for (final turn in _turns) ...[
                  _bubble(
                    context,
                    own: true,
                    child: Text(
                      turn.text,
                      textDirection: _arabic.hasMatch(turn.text)
                          ? TextDirection.rtl
                          : TextDirection.ltr,
                      style: const TextStyle(height: 1.5),
                    ),
                  ),
                  if (turn.reply != null) ..._reply(context, turn.reply!),
                ],
                if (_busy)
                  const Padding(
                    padding: EdgeInsets.all(16),
                    child: Center(child: CircularProgressIndicator()),
                  ),
                if (_error != null) _errorCard(context, _error!),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(
                      child: TextField(
                        key: const ValueKey('tutor-input'),
                        controller: _input,
                        minLines: 1,
                        maxLines: 6,
                        maxLength: TutorEngine.maxInput,
                        decoration: InputDecoration(
                          counterText: '',
                          hintText: _mode == TutorMode.writing
                              ? 'الصق النص الإسباني هنا'
                              : 'اكتب بالإسبانية أو اسأل بالعربية',
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton.filled(
                      key: const ValueKey('tutor-send'),
                      tooltip: 'أرسل',
                      onPressed: _busy ? null : _send,
                      icon: const Icon(Icons.send_rounded),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  'طلبات اليوم: ${fraction(today, s.aiDailyRequests)}',
                  key: const ValueKey('tutor-today'),
                  style: t.textTheme.labelSmall!.copyWith(
                    color: t.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  static final _arabic = RegExp(r'[؀-ۿ]');

  Widget _bubble(
    BuildContext context, {
    required bool own,
    required Widget child,
  }) {
    final c = Theme.of(context).colorScheme;
    return Align(
      alignment: own
          ? AlignmentDirectional.centerEnd
          : AlignmentDirectional.centerStart,
      child: Container(
        margin: const EdgeInsets.only(top: 12),
        padding: const EdgeInsets.all(14),
        constraints: const BoxConstraints(maxWidth: 520),
        decoration: BoxDecoration(
          color: own ? c.primaryContainer : c.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(16),
        ),
        child: child,
      ),
    );
  }

  List<Widget> _reply(BuildContext context, TutorReply r) {
    final t = Theme.of(context);
    return [
      _bubble(
        context,
        own: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            EsText(r.es, weight: FontWeight.w600),
            const SizedBox(height: 8),
            Text(
              r.ar,
              style: t.textTheme.bodyMedium!.copyWith(
                color: t.colorScheme.onSurfaceVariant,
                height: 1.6,
              ),
            ),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: SpeakButton(r.es),
            ),
          ],
        ),
      ),
      for (final c in r.corrections)
        Card(
          margin: const EdgeInsets.only(top: 8),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  errorCategoryLabels[c.category] ?? c.category,
                  style: t.textTheme.labelMedium!.copyWith(
                    color: t.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 4),
                EsText(
                  c.wrong,
                  style: t.textTheme.bodyLarge!.copyWith(
                    decoration: TextDecoration.lineThrough,
                  ),
                  color: t.colorScheme.error,
                ),
                EsText(c.right, weight: FontWeight.w700),
                if (c.whyAr.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(c.whyAr, style: const TextStyle(height: 1.6)),
                ],
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TextButton.icon(
                    onPressed: _kept.contains(c) ? null : () => _keep(c),
                    icon: Icon(
                      _kept.contains(c)
                          ? Icons.check_rounded
                          : Icons.bookmark_add_outlined,
                    ),
                    label: Text(
                      _kept.contains(c)
                          ? 'في دفتر أخطائك'
                          : 'أضف إلى دفتر أخطائي',
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
    ];
  }

  Widget _errorCard(BuildContext context, AiException e) {
    final c = Theme.of(context).colorScheme;
    return Container(
      key: const ValueKey('tutor-error'),
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: c.errorContainer,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            e.problem == AiProblem.limit
                ? 'بلغت الحدّ اليومي أو الشهري الذي وضعته لنفسك. يمكنك تغييره من إعدادات المعلّم.'
                : e.messageAr,
            style: TextStyle(color: c.onErrorContainer, height: 1.6),
          ),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton(
              key: const ValueKey('tutor-retry'),
              onPressed: _busy ? null : _ask,
              child: const Text('أعد المحاولة'),
            ),
          ),
        ],
      ),
    );
  }
}

class _SetupIntro extends StatelessWidget {
  const _SetupIntro();

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    Widget bullet(String s) => Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.check_rounded, size: 20, color: t.colorScheme.primary),
          const SizedBox(width: 10),
          Expanded(child: Text(s, style: const TextStyle(height: 1.6))),
        ],
      ),
    );
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Text(
          'المعلّم متوقف حالياً',
          style: t.textTheme.titleLarge!.copyWith(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 8),
        Text(
          'يعمل بمفتاحك أنت لدى ChatGPT أو Claude أو Gemini أو OpenCode، والتكلفة على حسابك هناك. باقي التطبيق يعمل كاملاً دونه ودون إنترنت.',
          style: t.textTheme.bodyLarge!.copyWith(height: 1.7),
        ),
        const SizedBox(height: 20),
        bullet('محادثة بالإسبانية بمستواك مع ترجمة عربية.'),
        bullet('تمثيل أدوار: عميل، مدير مشتريات، مسؤول توظيف.'),
        bullet('تصحيح كتابتك، وإضافة ما تختاره إلى دفتر أخطائك.'),
        bullet('حدّ يومي وشهري تضعه أنت، ومفتاح إيقاف واحد.'),
        const SizedBox(height: 12),
        FilledButton.icon(
          key: const ValueKey('tutor-setup'),
          onPressed: () => context.push('/tutor/settings'),
          icon: const Icon(Icons.key_rounded),
          label: const Text('إعداد المعلّم'),
        ),
      ],
    );
  }
}
