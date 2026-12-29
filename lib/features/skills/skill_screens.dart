import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../core/content/models.dart';
import '../../core/learning/progress_repository.dart';
import '../../core/providers.dart';
import '../../core/widgets/common.dart';
import '../lesson/exercise_runner.dart';
import '../listening/listening_progress.dart';

/// Attempt context and study kind, per activity type.
String skillKind(SkillActivity a) => a is Reading ? 'reading' : 'mission';

DialogueProgress skillProgress(WidgetRef ref, SkillActivity a) =>
    DialogueProgress.forQuestions(
      {
        for (final s in a.steps)
          if (s.isMeasured) s.id,
      },
      skillKind(a),
      ref.watch(attemptsProvider).value ?? const [],
    );

class ReadingLibraryScreen extends ConsumerWidget {
  const ReadingLibraryScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => _SkillList(
    title: 'مكتبة القراءة',
    intro:
        'نصوص قصيرة أصلية تكبر مع مستواك. يُفتح كل نص بعد إكمال الدرس الذي '
        'يعتمد عليه.',
    items: ref.watch(contentProvider).readings,
    route: '/reading',
    icon: Icons.menu_book_rounded,
    detail: (a) =>
        '${(a as Reading).wordCount} كلمة · ${a.steps.length} أسئلة فهم',
  );
}

class MissionsScreen extends ConsumerWidget {
  const MissionsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => _SkillList(
    title: 'مهام العمل',
    intro:
        'كل مهمة موقف مهني كامل من أوله إلى آخره: تفهم، ثم تختار، ثم تكتب '
        'وتقول بنفسك.',
    items: ref.watch(contentProvider).missions,
    route: '/missions',
    icon: Icons.work_outline_rounded,
    detail: (a) => '${a.steps.length} خطوات',
  );
}

class _SkillList extends ConsumerWidget {
  const _SkillList({
    required this.title,
    required this.intro,
    required this.items,
    required this.route,
    required this.icon,
    required this.detail,
  });

  final String title;
  final String intro;
  final List<SkillActivity> items;
  final String route;
  final IconData icon;
  final String Function(SkillActivity) detail;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = Theme.of(context);
    final pack = ref.watch(contentProvider);
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: AsyncView(
        value: ref.watch(lessonProgressProvider),
        builder: (lessons) => ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
          children: [
            Text(
              intro,
              style: t.textTheme.bodyMedium!.copyWith(
                color: t.colorScheme.onSurfaceVariant,
                height: 1.6,
              ),
            ),
            for (final level in pack.levels)
              if (items.any((a) => a.levelId == level.id)) ...[
                SectionTitle('${level.code} · ${level.titleAr}'),
                for (final a in items.where((a) => a.levelId == level.id))
                  _tile(context, ref, a, [
                    for (final id in a.lessonIds)
                      if (!ProgressRepository.isCompleted(lessons[id]))
                        pack.lesson(id)?.titleAr ?? id,
                  ]),
              ],
          ],
        ),
      ),
    );
  }

  Widget _tile(
    BuildContext context,
    WidgetRef ref,
    SkillActivity a,
    List<String> missing,
  ) {
    final t = Theme.of(context);
    final unlocked = missing.isEmpty;
    final p = skillProgress(ref, a);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Card(
        clipBehavior: Clip.antiAlias,
        child: ListTile(
          key: ValueKey('skill-${a.id}'),
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 8,
          ),
          leading: Icon(
            !unlocked
                ? Icons.lock_outline_rounded
                : p.completed
                ? Icons.check_circle_rounded
                : icon,
            color: !unlocked
                ? t.colorScheme.outline
                : p.completed
                ? AppColors.of(context).success
                : t.colorScheme.primary,
          ),
          title: Text(
            a.titleAr,
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          subtitle: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              EsText(a.titleEs, size: 14),
              const SizedBox(height: 2),
              Text(
                !unlocked
                    ? 'أكمل أولاً: ${missing.join('، ')}'
                    : p.completed
                    ? '${p.correct} من ${p.total} صحيحة من المحاولة الأولى'
                    : detail(a),
                style: t.textTheme.bodySmall,
              ),
            ],
          ),
          enabled: unlocked,
          onTap: () => context.push('$route/${a.id}'),
        ),
      ),
    );
  }
}

/// Runs the steps of [activity] and shows the result.
class SkillRun extends ConsumerStatefulWidget {
  const SkillRun({super.key, required this.activity, required this.onDone});
  final SkillActivity activity;
  final VoidCallback onDone;

  @override
  ConsumerState<SkillRun> createState() => _SkillRunState();
}

class _SkillRunState extends ConsumerState<SkillRun> {
  late final _steps = ref
      .read(exerciseBuilderProvider)
      .buildSkill(widget.activity);
  RunResult? _result;

  @override
  Widget build(BuildContext context) {
    final a = widget.activity;
    final result = _result;
    if (result != null) {
      return Scaffold(
        appBar: AppBar(title: Text(a.titleAr)),
        body: EmptyState(
          icon: Icons.task_alt_rounded,
          title: a is Reading ? 'أنهيت أسئلة النص' : 'أنجزت المهمة',
          message:
              'الصحيح من المحاولة الأولى: ${result.firstTryCorrect} من ${result.measured}\n'
              'هذا تدريب، وليس اختباراً لمستواك.',
          action: FilledButton(
            key: const ValueKey('skill-done'),
            onPressed: widget.onDone,
            child: const Text('تم'),
          ),
        ),
      );
    }
    final progress = ref.read(progressRepositoryProvider);
    return Scaffold(
      body: ExerciseRunner(
        steps: _steps,
        onExit: widget.onDone,
        onAttempt: (ex, s, attemptNumber) => progress.recordAttempt(
          ex,
          isCorrect: s.correct,
          userAnswer: s.answer,
          context: skillKind(a),
          lessonId: a.lessonIds.last,
          attemptNumber: attemptNumber,
        ),
        onFinished: (r) async {
          await progress.logStudy(
            kind: skillKind(a),
            refId: a.id,
            seconds: r.seconds < 1 ? 1 : r.seconds,
          );
          if (mounted) setState(() => _result = r);
        },
      ),
    );
  }
}

const _notFound = EmptyState(
  icon: Icons.search_off_rounded,
  title: 'المحتوى غير موجود',
  message: 'قد يكون من إصدار محتوى مختلف.',
);

class ReadingScreen extends ConsumerStatefulWidget {
  const ReadingScreen({super.key, required this.id});
  final String id;

  @override
  ConsumerState<ReadingScreen> createState() => _ReadingScreenState();
}

class _ReadingScreenState extends ConsumerState<ReadingScreen> {
  bool _translation = false;
  bool _questions = false;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final r = ref.watch(contentProvider).reading(widget.id);
    if (r == null) return Scaffold(appBar: AppBar(), body: _notFound);
    if (_questions) {
      return SkillRun(
        activity: r,
        onDone: () => setState(() => _questions = false),
      );
    }
    return Scaffold(
      appBar: AppBar(title: Text(r.titleAr)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        children: [
          EsText(
            r.titleEs,
            size: 22,
            weight: FontWeight.w700,
            color: t.colorScheme.primary,
          ),
          const SizedBox(height: 6),
          Text(r.introAr, style: const TextStyle(height: 1.6)),
          SwitchListTile(
            key: const ValueKey('reading-translation'),
            contentPadding: EdgeInsets.zero,
            title: const Text('إظهار الترجمة العربية'),
            subtitle: const Text('اقرأ أولاً، ثم تحقق'),
            value: _translation,
            onChanged: (v) => setState(() => _translation = v),
          ),
          for (final p in r.paragraphs)
            Card(
              margin: const EdgeInsets.only(bottom: 10),
              child: Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(16, 14, 6, 14),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          EsText(p.es, size: 17),
                          if (_translation) ...[
                            const SizedBox(height: 8),
                            Text(
                              p.ar,
                              style: t.textTheme.bodyMedium!.copyWith(
                                color: t.colorScheme.onSurfaceVariant,
                                height: 1.7,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    SpeakButton(p.es),
                  ],
                ),
              ),
            ),
          if (r.glossary.isNotEmpty) ...[
            const SectionTitle('كلمات جديدة'),
            for (final g in r.glossary)
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: EsText(g.es, weight: FontWeight.w600),
                subtitle: Text(g.ar),
                trailing: SpeakButton(g.es),
              ),
          ],
          const SizedBox(height: 16),
          FilledButton.icon(
            key: const ValueKey('reading-questions'),
            onPressed: () => setState(() => _questions = true),
            icon: const Icon(Icons.quiz_outlined),
            label: Text('أسئلة الفهم (${r.steps.length})'),
          ),
        ],
      ),
    );
  }
}

class MissionScreen extends ConsumerStatefulWidget {
  const MissionScreen({super.key, required this.id});
  final String id;

  @override
  ConsumerState<MissionScreen> createState() => _MissionScreenState();
}

class _MissionScreenState extends ConsumerState<MissionScreen> {
  bool _started = false;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final m = ref.watch(contentProvider).mission(widget.id);
    if (m == null) return Scaffold(appBar: AppBar(), body: _notFound);
    if (_started) {
      return SkillRun(
        activity: m,
        onDone: () => setState(() => _started = false),
      );
    }
    return Scaffold(
      appBar: AppBar(title: Text(m.titleAr)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        children: [
          EsText(
            m.titleEs,
            size: 22,
            weight: FontWeight.w700,
            color: t.colorScheme.primary,
          ),
          const SizedBox(height: 12),
          Text(
            m.scenarioAr,
            style: t.textTheme.bodyLarge!.copyWith(height: 1.7),
          ),
          const SectionTitle('ستتدرّب على'),
          for (final g in m.goalsAr)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                children: [
                  Icon(
                    Icons.check_rounded,
                    size: 20,
                    color: t.colorScheme.primary,
                  ),
                  const SizedBox(width: 10),
                  Expanded(child: Text(g)),
                ],
              ),
            ),
          const SizedBox(height: 16),
          FilledButton.icon(
            key: const ValueKey('mission-start'),
            onPressed: () => setState(() => _started = true),
            icon: const Icon(Icons.play_arrow_rounded),
            label: Text('ابدأ المهمة (${m.steps.length} خطوات)'),
          ),
        ],
      ),
    );
  }
}
