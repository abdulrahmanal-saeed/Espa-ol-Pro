import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/content/models.dart';
import '../../core/learning/progress_repository.dart';
import '../../core/providers.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/shadowing_card.dart';

/// Common interview questions, one at a time: hear it, plan, answer aloud,
/// then compare with a model answer. Self-judged and never scored.
class InterviewScreen extends ConsumerStatefulWidget {
  const InterviewScreen({super.key});

  @override
  ConsumerState<InterviewScreen> createState() => _InterviewScreenState();
}

class _InterviewScreenState extends ConsumerState<InterviewScreen> {
  final _watch = Stopwatch();
  final _notes = TextEditingController();
  int? _index;
  bool _model = false;

  /// Read early: `ref` cannot be used in [dispose].
  late final ProgressRepository _progress;

  @override
  void initState() {
    super.initState();
    _progress = ref.read(progressRepositoryProvider);
  }

  @override
  void dispose() {
    _log();
    _notes.dispose();
    super.dispose();
  }

  void _log() {
    if (_index == null) return;
    _progress
        .logStudy(kind: 'interview', seconds: _watch.elapsed.inSeconds)
        .ignore();
  }

  void _open(int? index) => setState(() {
    if (index == null) {
      _log();
      _watch
        ..stop()
        ..reset();
    } else {
      _watch.start();
    }
    _index = index;
    _model = false;
    _notes.clear();
  });

  @override
  Widget build(BuildContext context) {
    final pack = ref.watch(contentProvider);
    final i = _index;
    return i == null
        ? _list(context, pack)
        : _question(context, pack.interview, i);
  }

  Widget _list(BuildContext context, ContentPack pack) {
    final t = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('مدرّب المقابلات')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        children: [
          Text(
            'اسمع السؤال، خطّط لإجابتك، قلها بصوت مسموع، ثم قارنها بإجابة نموذجية. لا يقيّم التطبيق إجابتك هنا.',
            style: t.textTheme.bodyMedium!.copyWith(
              color: t.colorScheme.onSurfaceVariant,
              height: 1.6,
            ),
          ),
          const SizedBox(height: 14),
          FilledButton.icon(
            key: const ValueKey('interview-start'),
            onPressed: () => _open(0),
            icon: const Icon(Icons.play_arrow_rounded),
            label: const Text('ابدأ من السؤال الأول'),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            key: const ValueKey('interview-tutor'),
            onPressed: () => context.push('/tutor?mode=recruiter'),
            icon: const Icon(Icons.smart_toy_outlined),
            label: const Text('مقابلة حيّة مع المعلّم الذكي'),
          ),
          const SectionTitle('الأسئلة'),
          for (var k = 0; k < pack.interview.length; k++)
            Card(
              margin: const EdgeInsets.only(bottom: 10),
              clipBehavior: Clip.antiAlias,
              child: ListTile(
                key: ValueKey('interview-$k'),
                title: EsText(pack.interview[k].es, weight: FontWeight.w600),
                subtitle: Text(pack.interview[k].ar),
                trailing: Text(
                  pack.level(pack.interview[k].levelId)?.code ?? '',
                  style: t.textTheme.labelMedium,
                ),
                onTap: () => _open(k),
              ),
            ),
        ],
      ),
    );
  }

  Widget _question(BuildContext context, List<InterviewQuestion> all, int i) {
    final t = Theme.of(context);
    final q = all[i];
    final last = i == all.length - 1;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _open(null);
      },
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            tooltip: 'كل الأسئلة',
            onPressed: () => _open(null),
            icon: const Icon(Icons.close_rounded),
          ),
          title: Text('السؤال ${fraction(i + 1, all.length)}'),
        ),
        body: ListView(
          key: ValueKey(q.id),
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    EsText(q.es, size: 21, weight: FontWeight.w700),
                    const SizedBox(height: 6),
                    Text(q.ar, style: t.textTheme.bodyLarge),
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: SpeakButton(q.es),
                    ),
                  ],
                ),
              ),
            ),
            const SectionTitle('كيف تجيب'),
            for (final tip in q.tipsAr)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text('• $tip', style: const TextStyle(height: 1.6)),
              ),
            const SizedBox(height: 6),
            for (final f in q.frames)
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: EsText(f.es, weight: FontWeight.w600),
                subtitle: Text(f.ar),
              ),
            TextField(
              key: const ValueKey('interview-notes'),
              controller: _notes,
              minLines: 2,
              maxLines: 6,
              textDirection: TextDirection.ltr,
              decoration: const InputDecoration(
                labelText: 'مسودة إجابتك (اختياري، لا تُحفظ)',
              ),
            ),
            const SizedBox(height: 12),
            ShadowingCard(modelEs: _model ? q.model.es : null),
            const SizedBox(height: 12),
            if (_model)
              Card(
                key: const ValueKey('interview-model'),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text('إجابة نموذجية', style: t.textTheme.labelLarge),
                      const SizedBox(height: 6),
                      EsText(q.model.es, size: 17),
                      const SizedBox(height: 8),
                      Text(
                        q.model.ar,
                        style: t.textTheme.bodyMedium!.copyWith(
                          color: t.colorScheme.onSurfaceVariant,
                          height: 1.7,
                        ),
                      ),
                      Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: SpeakButton(q.model.es),
                      ),
                      Text(
                        'راجع نفسك: هل أجبت عن السؤال؟ هل أعطيت مثالاً؟ هل كانت الأفعال في زمنها الصحيح؟',
                        style: t.textTheme.bodySmall!.copyWith(height: 1.6),
                      ),
                    ],
                  ),
                ),
              )
            else
              OutlinedButton(
                key: const ValueKey('interview-show-model'),
                onPressed: () => setState(() => _model = true),
                child: const Text('أجبت، أرني الإجابة النموذجية'),
              ),
            const SizedBox(height: 12),
            FilledButton(
              key: const ValueKey('interview-next'),
              onPressed: () => _open(last ? null : i + 1),
              child: Text(last ? 'إنهاء' : 'السؤال التالي'),
            ),
          ],
        ),
      ),
    );
  }
}
