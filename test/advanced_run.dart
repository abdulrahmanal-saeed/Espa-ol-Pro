import 'package:espanol_pro/core/assessment/assessment_engine.dart';
import 'package:espanol_pro/core/assessment/assessment_repository.dart';
import 'package:espanol_pro/core/content/models.dart';
import 'package:espanol_pro/core/learning/exercises.dart';
import 'package:espanol_pro/core/learning/progress_repository.dart';
import 'package:espanol_pro/core/srs/review_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;

import 'support.dart';
import 'widget_support.dart';

/// Completes every lesson of [level], from B1-U4 on, in the running app.
///
/// Each level has its own test file so that the long runs share the cores.
void runAdvancedLevel(String level) {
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
