import 'package:espanol_pro/core/content/models.dart';
import 'package:espanol_pro/core/content/skills_validator.dart';
import 'package:espanol_pro/core/learning/answer_evaluator.dart';
import 'package:espanol_pro/core/learning/exercises.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support.dart';
import 'widget_support.dart';

void main() {
  late ContentPack pack;
  setUpAll(() async {
    pack = await loadRealContent();
    await loadAppFonts();
  });

  group('content', () {
    test('every level has a reading; missions reach C1', () {
      expect(pack.readings.map((r) => r.levelId).toSet(), {
        for (final l in pack.levels) l.id,
      });
      expect(pack.missions.length, 8);
      expect(pack.interview.length, 12);
      expect(validateSkills(pack), isEmpty);
    });

    test('readings grow with the level', () {
      double average(String level) {
        final r = pack.readings.where((r) => r.levelId == level).toList();
        return r.fold(0, (n, x) => n + x.wordCount) / r.length;
      }

      expect(average('pre_a1'), lessThan(average('a1')));
      expect(average('a1'), lessThan(average('a2')));
      expect(average('a2'), lessThan(average('b1')));
      expect(average('b1'), lessThan(average('c1')));
    });

    test(
      'every step builds, its answer is accepted, and is not always first',
      () {
        final builder = ExerciseBuilder(pack);
        final positions = <int>{};
        for (final a in <SkillActivity>[...pack.readings, ...pack.missions]) {
          final steps = builder.buildSkill(a);
          expect(steps.length, a.steps.length);
          for (final s in steps) {
            switch (s) {
              case ChoiceExercise e:
                expect(e.options[e.correctIndex], e.expected);
                positions.add(e.correctIndex);
              case TypeExercise e:
                for (final x in e.accepted) {
                  expect(
                    evaluateAnswer(
                      x,
                      e.accepted,
                      strictAccents: e.strictAccents,
                    ).verdict,
                    AnswerVerdict.correct,
                  );
                }
              case OrderExercise e:
                expect(e.check(e.answer), isTrue);
                expect(e.tokens, isNot(e.answer));
              case SpeakExercise e:
                expect(e.isMeasured, isFalse);
              default:
                fail('unexpected ${s.runtimeType}');
            }
          }
        }
        expect(positions, {0, 1, 2});
      },
    );

    test('the validator catches broken content', () {
      ContentPack broken(SkillStep step) => ContentPack(
        version: pack.version,
        levels: pack.levels,
        sources: pack.sources,
        readings: [
          Reading(
            id: 'read_x',
            levelId: 'a1',
            unitId: 'a1_u1',
            lessonIds: const ['nope'],
            titleEs: 'Hola',
            titleAr: 'مرحباً',
            introAr: 'نص',
            paragraphs: const [BilingualText('¿Qué tal', 'كيف الحال')],
            glossary: const [],
            steps: [step],
          ),
        ],
      );
      final text = validateSkills(
        broken(
          const SkillStep(
            id: 'other.q1',
            type: 'choice',
            promptAr: 'سؤال',
            choices: ['a', 'a', 'b'],
            answer: 7,
          ),
        ),
      ).join('\n');
      for (final m in [
        'unknown lesson "nope"',
        'unbalanced ¿ ?',
        'choices must be distinct',
        'answer must be a valid index',
        'needs explain_ar',
        'at least 3 graded steps',
        'id must start with its parent',
      ]) {
        expect(text, contains(m));
      }
    });
  });

  group('screens', () {
    Future<void> complete(TestApp app, List<String> lessons) async {
      for (final id in lessons) {
        await app.db.customStatement(
          'INSERT INTO lesson_progress (lesson_id, status, best_score, '
          'last_score, completions, started_at, first_completed_at, '
          'last_completed_at, content_version) '
          "VALUES (?, 'completed', 1, 1, 1, 1, 2, 2, '1.0.0')",
          [id],
        );
      }
    }

    testWidgets('a reading stays locked until its lesson is done', (t) async {
      final app = TestApp(pack);
      await app.pump(t, location: '/reading');
      final tile = find.byKey(const ValueKey('skill-read_primer_dia'));
      expect(t.widget<ListTile>(tile).enabled, isFalse);
      await app.dispose(t);
    });

    testWidgets('a reading: translation on request, questions, progress', (
      t,
    ) async {
      final app = TestApp(pack);
      await complete(app, ['pa1_u3_l3']);
      await app.pump(t, location: '/reading');
      await t.tapKey('skill-read_primer_dia');
      final r = pack.reading('read_primer_dia')!;
      expect(find.text(r.paragraphs.first.es), findsOneWidget);
      expect(find.text(r.paragraphs.first.ar), findsNothing);
      await t.tapKey('reading-translation');
      expect(find.text(r.paragraphs.first.ar), findsOneWidget);

      await t.tapKey('reading-questions');
      for (final s in ExerciseBuilder(pack).buildSkill(r)) {
        await t.answer(s);
      }
      expect(find.textContaining('3 من 3'), findsOneWidget);
      await t.tapKey('skill-done');
      await t.tapSettled(find.byType(BackButton));
      await t.pumpAndSettle();
      expect(find.textContaining('3 من 3 صحيحة'), findsOneWidget);
      final rows = await app.db.select(app.db.activityAttempts).get();
      expect(rows.every((a) => a.context == 'reading'), isTrue);
      await app.dispose(t);
    });

    testWidgets('a whole mission can be finished', (t) async {
      final app = TestApp(pack);
      final m = pack.missions.first;
      await complete(app, m.lessonIds);
      await app.pump(t, location: '/missions/${m.id}');
      await t.tapKey('mission-start');
      for (final s in ExerciseBuilder(pack).buildSkill(m)) {
        await t.answer(s);
      }
      final measured = m.steps.where((s) => s.isMeasured).length;
      expect(find.textContaining('$measured من $measured'), findsOneWidget);
      await app.dispose(t);
    });

    testWidgets('interview: the model stays hidden, then next', (t) async {
      final app = TestApp(pack);
      await app.pump(t, location: '/interview');
      await t.tapKey('interview-start');
      expect(find.byKey(const ValueKey('interview-model')), findsNothing);
      await t.tapKey('voice-record');
      await t.tapKey('voice-stop');
      await t.tapKey('interview-show-model');
      expect(find.byKey(const ValueKey('interview-model')), findsOneWidget);
      expect(
        app.recorder.calls,
        isNot(contains('discard')),
        reason: 'the take is kept to compare with the model',
      );
      await t.tapKey('voice-model');
      await t.tapKey('interview-next');
      expect(find.text(pack.interview[1].es), findsOneWidget);
      expect(find.byKey(const ValueKey('voice-play')), findsNothing);
      await app.dispose(t);
    });

    testWidgets('the practice hub links to everything new', (t) async {
      final app = TestApp(pack);
      await app.pump(t, location: '/practice');
      for (final k in ['reading', 'missions', 'interview', 'tutor']) {
        await t.scrollUntilVisible(find.byKey(ValueKey('practice-$k')), 120);
      }
      await app.dispose(t);
    });
  });
}
