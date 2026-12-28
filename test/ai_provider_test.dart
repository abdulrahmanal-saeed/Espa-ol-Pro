import 'dart:convert';

import 'package:espanol_pro/core/ai/ai_provider.dart';
import 'package:espanol_pro/core/ai/ai_usage_repository.dart';
import 'package:espanol_pro/core/ai/secret_store.dart';
import 'package:espanol_pro/core/ai/tutor_engine.dart';
import 'package:espanol_pro/core/backup/backup_service.dart';
import 'package:espanol_pro/core/learning/progress_repository.dart';
import 'package:espanol_pro/core/settings.dart';
import 'package:espanol_pro/core/srs/review_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'fake_ai.dart';
import 'support.dart';

const _key = 'test-key-not-real-123456';

const _request = AiRequest(
  system: 'SYSTEM',
  messages: [
    AiMessage.user('Hola'),
    AiMessage.tutor('¿Qué tal?'),
    AiMessage.user('Yo es bien'),
  ],
  schema: TutorReply.schema,
);

/// Sends [_request] through [p], returning the captured request.
Future<({http.Request request, AiRawReply reply})> _send(
  AiProvider p,
  Object body, {
  String? model,
}) async {
  late http.Request seen;
  final reply = await p.send(
    MockClient((r) async {
      seen = r;
      return jsonResponse(body);
    }),
    key: _key,
    model: model ?? p.defaultModel,
    request: _request,
  );
  return (request: seen, reply: reply);
}

/// Every object in a schema must forbid extra keys and require all of its
/// own, or the strict modes reject the request.
void _checkStrict(Object? node) {
  if (node is Map) {
    if (node['type'] == 'object') {
      expect(node['additionalProperties'], isFalse);
      expect(
        (node['required'] as List).toSet(),
        (node['properties'] as Map).keys.toSet(),
      );
    }
    node.values.forEach(_checkStrict);
  } else if (node is List) {
    node.forEach(_checkStrict);
  }
}

void main() {
  group('providers', () {
    test('the reply schema is strict', () => _checkStrict(TutorReply.schema));

    test('OpenAI: request shape, storage off, answer and usage', () async {
      final r = await _send(const OpenAiProvider(), openAiReply('{"a":1}'));
      expect(r.request.url.toString(), 'https://api.openai.com/v1/responses');
      expect(r.request.headers['authorization'], 'Bearer $_key');
      expect(r.request.followRedirects, isFalse);
      final body = jsonDecode(r.request.body) as Map;
      expect(body['store'], isFalse);
      expect(body['instructions'], 'SYSTEM');
      expect((body['input'] as List).map((m) => m['role']), [
        'user',
        'assistant',
        'user',
      ]);
      expect(body['text']['format']['strict'], isTrue);
      expect(r.reply.text, '{"a":1}');
      expect(r.reply.inputTokens, 100);
      expect(r.reply.outputTokens, 40);
      expect(r.reply.problem, isNull);
    });

    test(
      'OpenAI: a cut-off or refused answer is a problem, still counted',
      () async {
        final cut = await _send(const OpenAiProvider(), {
          ...openAiReply('{"a'),
          'status': 'incomplete',
          'incomplete_details': {'reason': 'max_output_tokens'},
        });
        expect(cut.reply.problem, AiProblem.tooLong);
        expect(cut.reply.outputTokens, 40);
        final refused = await _send(const OpenAiProvider(), {
          'status': 'completed',
          'output': [
            {
              'type': 'message',
              'content': [
                {'type': 'refusal', 'refusal': 'no'},
              ],
            },
          ],
        });
        expect(refused.reply.problem, AiProblem.refused);
      },
    );

    test('Claude: headers, effort, fallback and the last text block', () async {
      final answer = {
        'stop_reason': 'end_turn',
        'content': [
          {'type': 'thinking', 'thinking': '', 'signature': 's'},
          {'type': 'text', 'text': 'first'},
          {'type': 'text', 'text': '{"a":1}'},
        ],
        'usage': {
          'input_tokens': 10,
          'cache_read_input_tokens': 5,
          'output_tokens': 7,
        },
      };
      final r = await _send(const AnthropicProvider(), answer);
      expect(r.request.url.toString(), 'https://api.anthropic.com/v1/messages');
      expect(r.request.headers['x-api-key'], _key);
      expect(r.request.headers['anthropic-version'], '2026-10-21');
      expect(r.request.headers['anthropic-beta'], contains('fallback'));
      final body = jsonDecode(r.request.body) as Map;
      expect(body['system'], 'SYSTEM');
      expect(body['fallbacks'], 'default');
      expect(body['output_config']['effort'], 'low');
      expect(body['output_config']['format']['type'], 'json_schema');
      expect(body.keys, isNot(contains('temperature')));
      expect(body.keys, isNot(contains('thinking')));
      expect(r.reply.text, '{"a":1}');
      expect(r.reply.inputTokens, 15);

      // Models without these features must not be sent them.
      final haiku = await _send(
        const AnthropicProvider(),
        answer,
        model: 'claude-haiku-4-5',
      );
      final plain = jsonDecode(haiku.request.body) as Map;
      expect(plain.keys, isNot(contains('fallbacks')));
      expect(plain['output_config'], isNot(contains('effort')));
      expect(haiku.request.headers, isNot(contains('anthropic-beta')));
    });

    test('Claude: only end_turn is usable', () async {
      for (final (reason, problem) in [
        ('refusal', AiProblem.refused),
        ('max_tokens', AiProblem.tooLong),
        ('schema_enforcement_failed', AiProblem.badReply),
      ]) {
        final r = await _send(const AnthropicProvider(), {
          'stop_reason': reason,
          'content': <Object>[],
          'usage': {'output_tokens': 3},
        });
        expect(r.reply.problem, problem);
        expect(r.reply.outputTokens, 3);
      }
    });

    test('Gemini: key in a header, roles, thoughts skipped', () async {
      final r = await _send(const GoogleProvider(), {
        'candidates': [
          {
            'finishReason': 'STOP',
            'content': {
              'parts': [
                {'text': 'hidden', 'thought': true},
                {'text': '{"a":1}'},
              ],
            },
          },
        ],
        'usageMetadata': {
          'promptTokenCount': 9,
          'candidatesTokenCount': 4,
          'thoughtsTokenCount': 2,
        },
      });
      expect(
        r.request.url.toString(),
        'https://generativelanguage.googleapis.com/v1beta/models/'
        'gemini-3.8-flash:generateContent',
      );
      expect(r.request.url.toString(), isNot(contains(_key)));
      expect(r.request.headers['x-goog-api-key'], _key);
      final body = jsonDecode(r.request.body) as Map;
      expect((body['contents'] as List).map((m) => m['role']), [
        'user',
        'model',
        'user',
      ]);
      expect(r.reply.text, '{"a":1}');
      expect(r.reply.outputTokens, 6);

      final blocked = await _send(const GoogleProvider(), {
        'promptFeedback': {'blockReason': 'SAFETY'},
      });
      expect(blocked.reply.problem, AiProblem.refused);
    });

    test('OpenCode: chat completions with the schema in the prompt', () async {
      final r = await _send(const OpenCodeProvider(), {
        'choices': [
          {
            'finish_reason': 'stop',
            'message': {'content': '{"a":1}'},
          },
        ],
        'usage': {'prompt_tokens': 8, 'completion_tokens': 3},
      });
      expect(
        r.request.url.toString(),
        'https://opencode.ai/inference/openai/v1/chat/completions',
      );
      final messages = (jsonDecode(r.request.body) as Map)['messages'] as List;
      expect(messages.first['role'], 'system');
      expect(messages.first['content'], contains('reply_es'));
      expect(r.reply.text, '{"a":1}');
      expect(r.reply.inputTokens, 8);
    });

    test('an unexpected 200 body is a bad reply, not a crash', () async {
      for (final p in AiProvider.all) {
        final r = await _send(p, {'something': 'else'});
        expect(r.reply.problem, isNotNull, reason: p.id);
      }
    });

    test('errors are explained without the service text or the key', () async {
      for (final (status, problem) in [
        (401, AiProblem.auth),
        (402, AiProblem.billing),
        (404, AiProblem.model),
        (429, AiProblem.busy),
        (529, AiProblem.busy),
        (400, AiProblem.rejected),
        (302, AiProblem.rejected),
      ]) {
        var calls = 0;
        await expectLater(
          const OpenAiProvider().send(
            MockClient((r) async {
              calls++;
              return jsonResponse({
                'error': {'message': 'Incorrect key $_key'},
              }, status);
            }),
            key: _key,
            model: 'gpt-6.2-sol',
            request: _request,
          ),
          throwsA(
            isA<AiException>()
                .having((e) => e.problem, 'problem', problem)
                .having((e) => '$e', 'text', isNot(contains(_key))),
          ),
        );
        expect(calls, 1, reason: 'no silent paid retry');
      }
      await expectLater(
        const OpenAiProvider().send(
          MockClient((r) async => throw http.ClientException('offline $_key')),
          key: _key,
          model: 'gpt-6.2-sol',
          request: _request,
        ),
        throwsA(
          isA<AiException>()
              .having((e) => e.problem, 'problem', AiProblem.network)
              .having((e) => '$e', 'text', isNot(contains(_key))),
        ),
      );
    });

    test('model lists keep text models only', () async {
      Future<List<String>> list(AiProvider p, Object body) =>
          p.listModels(MockClient((_) async => jsonResponse(body)), key: _key);
      expect(
        await list(const OpenAiProvider(), {
          'data': [
            {'id': 'gpt-6.2-sol'},
            {'id': 'gpt-image-3'},
            {'id': 'text-embedding-4'},
            {'id': 'gpt-6-luna'},
          ],
        }),
        ['gpt-6-luna', 'gpt-6.2-sol'],
      );
      expect(
        await list(const GoogleProvider(), {
          'models': [
            {
              'name': 'models/gemini-3.8-flash',
              'supportedGenerationMethods': ['generateContent'],
            },
            {
              'name': 'models/gemini-embedding-2',
              'supportedGenerationMethods': ['embedContent'],
            },
          ],
        }),
        ['gemini-3.8-flash'],
      );
      expect(
        await list(const OpenCodeProvider(), {
          'data': [
            {
              'id': 'glm-5.3-flash',
              'type': 'chat',
              'api': {'chat-completions': <String, Object>{}},
            },
            {
              'id': 'other',
              'type': 'chat',
              'api': {'messages': <String, Object>{}},
            },
          ],
        }),
        ['glm-5.3-flash'],
      );
    });

    test('model names cannot change the address', () {
      expect(AiProvider.isValidModel('gemini-3.8-flash'), isTrue);
      expect(AiProvider.isValidModel('org/model:free'), isTrue);
      for (final bad in ['', ' x', 'a b', '../x', 'a?key=1', 'a#b', 'نموذج']) {
        expect(AiProvider.isValidModel(bad), isFalse, reason: bad);
      }
      for (final p in AiProvider.all) {
        expect(AiProvider.isValidModel(p.defaultModel), isTrue);
      }
    });
  });

  group('reply parsing', () {
    test('accepts fenced JSON, drops unusable corrections', () {
      final r = TutorReply.tryParse(
        '```json\n${tutorJson(corrections: [
          {'wrong': 'yo es', 'right': 'yo soy', 'why_ar': 'مع yo نقول soy.', 'category': 'grammar'},
          {'wrong': 'igual', 'right': 'igual', 'why_ar': '', 'category': 'grammar'},
          {'wrong': 'a', 'right': 'b', 'why_ar': '', 'category': 'nonsense'},
          {'wrong': '', 'right': 'b', 'why_ar': '', 'category': 'grammar'},
        ])}\n```',
      )!;
      expect(r.corrections, hasLength(2));
      expect(r.corrections.first.right, 'yo soy');
      expect(r.corrections.last.category, 'grammar');
    });

    test('rejects anything else', () {
      for (final bad in [
        '',
        'hola',
        '{',
        '[]',
        '{"reply_es": 3, "reply_ar": "x"}',
        '{"reply_es": "", "reply_ar": "x"}',
      ]) {
        expect(TutorReply.tryParse(bad), isNull, reason: bad);
      }
    });
  });

  group('engine', () {
    const on = AppSettings(aiEnabled: true, aiDailyRequests: 10);

    Future<TutorReply> ask(
      TutorEngine e, {
      AppSettings settings = on,
      List<AiMessage> history = const [AiMessage.user('Hola')],
    }) => e.ask(
      settings: settings,
      mode: TutorMode.chat,
      levelCode: 'A2',
      history: history,
    );

    Matcher fails(AiProblem p) =>
        throwsA(isA<AiException>().having((e) => e.problem, 'problem', p));

    test('sends nothing when switched off or without a key', () async {
      final db = memoryDb();
      addTearDown(db.close);
      final usage = AiUsageRepository(db, clock: FakeClock().call);
      await expectLater(
        ask(
          TutorEngine(
            client: noNetwork(),
            secrets: MemorySecretStore({'openai': _key}),
            usage: usage,
          ),
          settings: const AppSettings(),
        ),
        fails(AiProblem.notReady),
      );
      await expectLater(
        ask(
          TutorEngine(
            client: noNetwork(),
            secrets: MemorySecretStore({'google': _key}),
            usage: usage,
          ),
        ),
        fails(AiProblem.notReady),
      );
      expect((await usage.summary()).requestsToday, 0);
    });

    test('counts before sending and stops at both limits', () async {
      final db = memoryDb();
      addTearDown(db.close);
      final clock = FakeClock();
      final usage = AiUsageRepository(db, clock: clock.call);
      var calls = 0;
      var offline = true;
      final engine = TutorEngine(
        client: MockClient((_) async {
          calls++;
          if (offline) throw http.ClientException('offline');
          return jsonResponse(
            openAiReply(tutorJson(), input: 60000, output: 50000),
          );
        }),
        secrets: MemorySecretStore({'openai': _key}),
        usage: usage,
      );
      // A failed request still counts against the daily limit.
      await expectLater(ask(engine), fails(AiProblem.network));
      expect((await usage.summary()).requestsToday, 1);
      offline = false;

      // Monthly tokens: 110k used after one answer.
      final monthly = on.copyWith(aiMonthlyTokens: 100000);
      expect((await ask(engine, settings: monthly)).es, isNotEmpty);
      await expectLater(ask(engine, settings: monthly), fails(AiProblem.limit));
      expect(calls, 2);

      // Daily requests.
      for (var i = 0; i < 8; i++) {
        await ask(engine, settings: on.copyWith(aiMonthlyTokens: 3000000));
      }
      final wide = on.copyWith(aiMonthlyTokens: 3000000);
      await expectLater(ask(engine, settings: wide), fails(AiProblem.limit));
      expect(calls, 10);

      // A new day opens the daily limit; the month's tokens stay.
      clock.advance(const Duration(days: 1));
      expect((await usage.summary()).requestsToday, 0);
      expect((await usage.summary()).tokensThisMonth, 990000);
      clock.advance(const Duration(days: 31));
      expect((await usage.summary()).tokensThisMonth, 0);
    });

    test('an unusable answer is reported and its tokens are counted', () async {
      final db = memoryDb();
      addTearDown(db.close);
      final usage = AiUsageRepository(db, clock: FakeClock().call);
      final engine = TutorEngine(
        client: MockClient((_) async => jsonResponse(openAiReply('hola'))),
        secrets: MemorySecretStore({'openai': _key}),
        usage: usage,
      );
      await expectLater(ask(engine), fails(AiProblem.badReply));
      expect((await usage.summary()).tokensThisMonth, 140);
    });

    test('only recent messages are sent, opening with the learner', () async {
      final db = memoryDb();
      addTearDown(db.close);
      late List<dynamic> input;
      final engine = TutorEngine(
        client: MockClient((r) async {
          input = (jsonDecode(r.body) as Map)['input'] as List;
          return jsonResponse(openAiReply(tutorJson()));
        }),
        secrets: MemorySecretStore({'openai': _key}),
        usage: AiUsageRepository(db, clock: FakeClock().call),
      );
      await ask(
        engine,
        history: [
          for (var i = 0; i < 20; i++) ...[
            AiMessage.user('u$i'),
            AiMessage.tutor('t$i'),
          ],
          const AiMessage.user('last'),
        ],
      );
      expect(input.length, lessThanOrEqualTo(TutorEngine.historyLimit));
      expect(input.first['role'], 'user');
      expect(input.last['content'], 'last');
    });
  });

  group('data', () {
    test('keys and usage stay out of backups; reset keeps the usage', () async {
      final db = memoryDb();
      addTearDown(db.close);
      final clock = FakeClock();
      final usage = AiUsageRepository(db, clock: clock.call);
      await usage.reserve(dailyRequests: 10, monthlyTokens: 1000);
      await SettingsRepository(db).save(
        const AppSettings(
          aiEnabled: true,
          aiModels: {'google': 'gemini-3.8-flash'},
        ),
      );
      final backup = BackupService(db);
      final json = await backup.exportJson(
        contentVersion: '1.0.0',
        now: clock.now,
      );
      expect(json, isNot(contains('ai_usage')));
      expect(json, isNot(contains('ai_key')));
      await backup.restoreJson(json);
      await backup.resetProgress();
      expect((await usage.summary()).requestsToday, 1);
    });

    test('settings survive a round trip and reject nonsense', () {
      const s = AppSettings(
        aiEnabled: true,
        aiProvider: 'anthropic',
        aiModels: {'anthropic': 'claude-sonnet-5-6'},
        aiDailyRequests: 80,
        aiMonthlyTokens: 1000000,
      );
      final back = AppSettings.fromMap(s.toMap());
      expect(back.aiEnabled, isTrue);
      expect(back.aiModelFor('anthropic'), 'claude-sonnet-5-6');
      expect(back.aiModelFor('google'), 'gemini-3.8-flash');
      expect(back.aiDailyRequests, 80);
      expect(back.aiMonthlyTokens, 1000000);
      final odd = AppSettings.fromMap({
        'aiProvider': 'evil',
        'aiModel_openai': '../x',
        'aiDailyRequests': '999999',
        'aiMonthlyTokens': '-1',
      });
      expect(odd.aiEnabled, isFalse);
      expect(odd.aiProvider, 'openai');
      expect(odd.aiModelFor('openai'), 'gpt-6.2-sol');
      expect(odd.aiDailyRequests, 40);
      expect(odd.aiMonthlyTokens, 500000);
    });

    test('a kept correction joins the notebook and can be practised', () async {
      final db = memoryDb();
      addTearDown(db.close);
      final clock = FakeClock();
      final progress = ProgressRepository(
        db,
        ReviewRepository(db, clock: clock.call),
        clock: clock.call,
      );
      Future<void> keep() => progress.addTutorCorrection(
        wrong: 'Yo es de Egipto',
        right: 'Yo soy de Egipto',
        whyAr: 'مع yo نقول soy.',
        category: 'grammar',
      );
      await keep();
      await keep();
      var open = await progress.openErrors();
      expect(open.single.count, 2);
      final ex = ProgressRepository.tutorErrorExercises(open).single;
      expect(ex.expected, 'Yo soy de Egipto');

      for (var i = 0; i < 2; i++) {
        await progress.recordAttempt(
          ex,
          isCorrect: true,
          userAnswer: 'Yo soy de Egipto',
          context: 'practice',
        );
      }
      open = await progress.openErrors();
      expect(open, isEmpty, reason: 'two right answers in a row settle it');
      final attempts = await db.select(db.activityAttempts).get();
      expect(attempts.every((a) => !a.isMeasured), isTrue);
    });
  });
}
