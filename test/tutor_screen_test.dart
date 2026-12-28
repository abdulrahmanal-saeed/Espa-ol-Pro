import 'package:espanol_pro/core/content/models.dart';
import 'package:espanol_pro/core/settings.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_ai.dart';
import 'support.dart';
import 'widget_support.dart';

void main() {
  late ContentPack pack;
  setUpAll(() async {
    pack = await loadRealContent();
    await loadAppFonts();
  });

  const key = 'test-key-not-real-123456';

  testWidgets('off by default: explains itself and sends nothing', (t) async {
    final app = TestApp(pack);
    await app.pump(t, location: '/tutor');
    expect(find.text('المعلّم متوقف حالياً'), findsOneWidget);
    expect(find.byKey(const ValueKey('tutor-input')), findsNothing);
    await app.dispose(t);
  });

  testWidgets('setup: consent, key, model list, then a chat', (t) async {
    final paths = <String>[];
    final app = TestApp(
      pack,
      httpClient: MockClient((r) async {
        paths.add(r.url.path);
        if (r.url.path.endsWith('/models')) {
          return jsonResponse({
            'data': [
              {'id': 'gpt-6-luna'},
            ],
          });
        }
        return jsonResponse(
          openAiReply(
            tutorJson(
              corrections: [
                {
                  'wrong': 'Yo es Omar',
                  'right': 'Yo soy Omar',
                  'why_ar': 'مع yo نقول soy.',
                  'category': 'grammar',
                },
              ],
            ),
          ),
        );
      }),
    );
    await app.pump(t, location: '/tutor');
    await t.tapKey('tutor-setup');

    // Declining the notice leaves it off.
    await t.tapKey('ai-switch');
    await t.tapSettled(find.text('إلغاء'));
    expect(
      t.widget<SwitchListTile>(find.byKey(const ValueKey('ai-switch'))).value,
      isFalse,
    );
    await t.tapKey('ai-switch');
    await t.tapKey('ai-consent');

    await t.enterText(find.byKey(const ValueKey('ai-key-field')), 'x y');
    await t.tapKey('ai-key-save');
    expect(app.secrets.keys, isEmpty);
    await t.enterText(find.byKey(const ValueKey('ai-key-field')), key);
    await t.tapKey('ai-key-save');
    expect(app.secrets.keys, {'openai': key});
    expect(find.text('يوجد مفتاح محفوظ'), findsOneWidget);
    expect(find.text(key), findsNothing, reason: 'the field is cleared');

    await t.tapKey('ai-model-list');
    await t.tapKey('ai-model-gpt-6-luna');

    await t.tapSettled(find.byType(BackButton));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const ValueKey('tutor-input')), 'Yo es Omar');
    await t.tapKey('tutor-send');
    expect(paths, ['/v1/models', '/v1/responses']);
    expect(find.text('Yo soy Omar'), findsOneWidget);
    expect(find.text('جيد جداً! وغداً؟'), findsOneWidget);

    expect(await app.db.select(app.db.errorRecords).get(), isEmpty);
    await t.tapSettled(find.text('أضف إلى دفتر أخطائي'));
    final kept = (await app.db.select(app.db.errorRecords).get()).single;
    expect(kept.correct, 'Yo soy Omar');
    expect(find.text('في دفتر أخطائك'), findsOneWidget);

    // Nothing the learner wrote is stored except what they kept.
    await t.tapKey('tutor-clear');
    expect(find.text('Yo soy Omar'), findsNothing);
    await app.dispose(t);
  });

  testWidgets('a failure keeps the message and offers a retry', (t) async {
    var fail = true;
    final app = TestApp(
      pack,
      httpClient: MockClient(
        (_) async => fail
            ? jsonResponse({}, 429)
            : jsonResponse(openAiReply(tutorJson())),
      ),
    );
    app.secrets.keys['openai'] = key;
    await app.pump(
      t,
      location: '/tutor?mode=recruiter',
      settings: const AppSettings(aiEnabled: true),
    );
    expect(
      t
          .widget<ChoiceChip>(
            find.byKey(const ValueKey('tutor-mode-recruiter')),
          )
          .selected,
      isTrue,
    );
    await t.enterText(find.byKey(const ValueKey('tutor-input')), 'Buenos días');
    await t.tapKey('tutor-send');
    expect(find.byKey(const ValueKey('tutor-error')), findsOneWidget);
    expect(find.text('Buenos días'), findsOneWidget);
    fail = false;
    await t.tapKey('tutor-retry');
    expect(find.byKey(const ValueKey('tutor-error')), findsNothing);
    expect(find.text('¡Muy bien! ¿Y mañana?'), findsOneWidget);
    await app.dispose(t);
  });

  testWidgets('recording: record, stop, play, delete, and cleanup', (t) async {
    final app = TestApp(pack);
    await app.pump(t, location: '/interview');
    await t.tapKey('interview-start');
    await t.tapKey('voice-record');
    await t.tapKey('voice-stop');
    await t.tapKey('voice-play');
    await t.tapKey('voice-delete');
    expect(app.recorder.calls, ['start', 'stop', 'play', 'discard']);
    expect(find.byKey(const ValueKey('voice-play')), findsNothing);
    await t.tapKey('voice-record');
    await app.dispose(t);
    expect(app.recorder.calls.last, 'discard');

    final denied = TestApp(pack);
    denied.recorder.allowed = false;
    await denied.pump(t, location: '/interview');
    await t.tapKey('interview-start');
    await t.tapKey('voice-record');
    expect(find.textContaining('لم يبدأ التسجيل'), findsOneWidget);
    await denied.dispose(t);
  });
}
