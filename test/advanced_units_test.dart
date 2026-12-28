import 'package:espanol_pro/core/assessment/assessment_engine.dart';
import 'package:espanol_pro/core/assessment/assessment_repository.dart';
import 'package:espanol_pro/core/content/content_validator.dart';
import 'package:espanol_pro/core/content/models.dart';
import 'package:espanol_pro/core/learning/difficulty.dart';
import 'package:espanol_pro/core/learning/exercises.dart';
import 'package:espanol_pro/core/learning/progress_repository.dart';
import 'package:espanol_pro/core/srs/review_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;

import 'support.dart';
import 'widget_support.dart';

/// Every unit from B1-U4 to the end of C2 meets the same bar as the units
/// before it: complete lessons, explained mistakes, reachable dialogues, a
/// checkpoint, and a full run of every lesson through the app.
void main() {
  late ContentPack pack;
  setUpAll(() async {
    pack = await loadRealContent();
    await loadAppFonts();
    tzdata.initializeTimeZones();
  });

  List<Unit> units() {
    final all = [for (final l in pack.levels) ...l.units];
    final from = all.indexWhere((u) => u.id == 'b1_u4');
    return [
      for (final u in all.skip(from))
        if (u.isAvailable) u,
    ];
  }

  test('the package is valid and each lesson follows the previous one', () {
    expect(ContentValidator().validate(pack), isEmpty);
    final order = pack.orderedLessons;
    for (final u in units()) {
      expect(u.lessons, hasLength(6), reason: u.id);
      for (final l in u.lessons) {
        final i = order.indexWhere((x) => x.id == l.id);
        expect(l.prerequisites, [order[i - 1].id], reason: l.id);
      }
    }
  });

  test('every lesson practises every skill and explains wrong answers', () {
    for (final l in units().expand((u) => u.lessons)) {
      expect(
        l.activities.map((a) => a.type).toSet(),
        containsAll([
          'note',
          'listen_choose',
          'listen_pick_es',
          'type_es',
          'order',
          'dictation',
          'fill',
          'respond',
          'choice',
          'speak',
          'match',
        ]),
        reason: l.id,
      );
      expect(l.items.length, inInclusiveRange(7, 10), reason: l.id);
      expect(l.grammarIds, isNotEmpty, reason: l.id);
      for (final a in l.activities.where(
        (a) => a.type == 'fill' || a.data['skill'] == 'grammar',
      )) {
        expect(a.data['explain_ar'], isNotEmpty, reason: a.id);
      }
      for (final a in l.activities.where((a) => a.type == 'fill')) {
        final options = (a.data['options'] as List).cast<String>();
        expect(options.toSet(), hasLength(3), reason: a.id);
        expect(options.first, a.data['answer'], reason: a.id);
      }
    }
  });

  test('lesson 6 is a longer reading with four questions, and its dialogue '
      'has at least twelve turns', () {
    for (final u in units()) {
      final l6 = u.lessons.last;
      final reading = [
        for (final a in l6.activities)
          if (a.type == 'choice' && a.data['skill'] == 'reading') a,
      ];
      expect(reading.length, greaterThanOrEqualTo(4), reason: l6.id);
      final text = reading.first.data['stimulus_es'] as String;
      expect(wordsOf(text).length, greaterThanOrEqualTo(110), reason: l6.id);
      final long = pack.dialogues.where((d) => d.lessonIds.contains(l6.id));
      expect(long, isNotEmpty, reason: l6.id);
      expect(long.first.turns.length, greaterThanOrEqualTo(12));
    }
  });

  test('dialogues are within reach right after their lessons', () {
    final order = [for (final l in pack.orderedLessons) l.id];
    for (final u in units()) {
      final ds = pack.dialogues.where((d) => d.unitId == u.id).toList();
      expect(ds, hasLength(4), reason: u.id);
      for (final d in ds) {
        final last = d.lessonIds
            .map(order.indexOf)
            .reduce((a, b) => a > b ? a : b);
        final e = estimateDialogue(
          d,
          LearnerExposure.from(pack, order.take(last + 1)),
        );
        expect(
          e.band,
          isIn([DifficultyBand.veryEasy, DifficultyBand.appropriate]),
          reason: '${d.id}: ${e.reasonsAr}',
        );
      }
    }
  });

  test('checkpoints: 12 questions, every lesson covered, strict accents', () {
    for (final u in units()) {
      final chk = pack.assessment('chk_${u.id}')!;
      expect(chk.questions, hasLength(12), reason: chk.id);
      expect(
        {for (final c in chk.canDos) ...c.lessonIds},
        {for (final l in u.lessons) l.id},
        reason: chk.id,
      );
      expect(chk.questions.where((q) => q.dialogueTurnId != null).length, 3);
      expect(chk.questions.map((q) => q.skill).toSet(), hasLength(5));
      for (final q in chk.questions.where((q) => q.skill == 'grammar')) {
        expect(q.explainAr, isNotEmpty, reason: q.id);
      }
      final graded = gradeAssessment(chk, {
        for (final q in chk.questions) q.id: q.correctAnswer,
      }, strictAccents: true);
      expect(graded.every((g) => g.isCorrect), isTrue, reason: chk.id);
    }
  });

  test('B1 to C2 each end in a level test over all their units, and it opens '
      'the next level', () {
    for (var i = 0; i < pack.levels.length; i++) {
      final level = pack.levels[i];
      if (!const ['b1', 'b2', 'c1', 'c2'].contains(level.id)) continue;
      if (level.units.any((u) => !u.isAvailable)) continue;
      final lvl = pack.levelAssessmentFor(level.id)!;
      expect(lvl.questions.length, greaterThanOrEqualTo(20), reason: lvl.id);
      expect(
        {for (final c in lvl.canDos) ...c.lessonIds},
        {
          for (final u in level.units)
            for (final l in u.lessons) l.id,
        },
        reason: lvl.id,
      );
      if (i + 1 < pack.levels.length) {
        expect(pack.levels[i + 1].requiresPass, lvl.id);
      }
    }
  });

  // One test per level keeps each run short.
  for (final level in ['b1', 'b2', 'c1', 'c2']) {
    testWidgets('every new $level lesson can be completed in the app', (
      tester,
    ) async {
      final lessons = [
        for (final u in units())
          if (u.levelId == level) ...u.lessons,
      ];
      for (final lesson in lessons) {
        final app = TestApp(pack);
        final repo = ProgressRepository(
          app.db,
          ReviewRepository(app.db, clock: app.clock.call, enableFuzzing: false),
          clock: app.clock.call,
        );
        for (final l in pack.orderedLessons) {
          if (l.id == lesson.id) break;
          await repo.completeLesson(
            l,
            score: 1,
            seconds: 60,
            contentVersion: pack.version,
          );
        }
        for (final gate in {
          for (final l in pack.levels)
            if (l.requiresPass != null) l.requiresPass!,
        }) {
          final lvl = pack.assessment(gate)!;
          await AssessmentRepository(app.db, clock: app.clock.call).submit(
            assessment: lvl,
            graded: gradeAssessment(lvl, {
              for (final q in lvl.questions) q.id: q.correctAnswer,
            }),
            startedAt: app.clock(),
            contentVersion: pack.version,
          );
        }
        final before = (await app.db.select(app.db.reviewCards).get()).length;
        final steps = ExerciseBuilder(pack).buildLesson(lesson);
        await app.pump(tester, location: '/lesson/${lesson.id}');
        await tester.tapKey('start-lesson');
        for (final step in steps) {
          try {
            await tester.answer(step);
          } on StateError catch (e) {
            fail('${lesson.id} / ${step.id}: ${e.message}');
          }
          expect(tester.takeException(), isNull, reason: step.id);
        }
        expect(find.text('أكملت الدرس'), findsOneWidget, reason: lesson.id);
        await tester.tapKey('finish-lesson');
        expect(await app.db.select(app.db.errorRecords).get(), isEmpty);
        final cards = await app.db.select(app.db.reviewCards).get();
        expect(cards.length - before, lesson.items.length * 2);
        await app.dispose(tester);
      }
    });
  }
}
