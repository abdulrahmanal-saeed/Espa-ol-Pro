import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

/// Why a tutor request did not produce a usable reply.
enum AiProblem {
  /// The key was rejected.
  auth,

  /// The account has no credit or hit its spending cap.
  billing,

  /// Too many requests right now.
  busy,

  /// The model name is unknown to the service.
  model,

  /// The service rejected the request itself.
  rejected,

  /// No connection, or no answer in time.
  network,

  /// The service declined to answer.
  refused,

  /// The answer was cut off by the length limit.
  tooLong,

  /// The answer was not in the expected shape.
  badReply,

  /// The app's own daily or monthly limit.
  limit,

  /// Tutor switched off, or no key saved.
  notReady,
}

class AiException implements Exception {
  const AiException(this.problem, this.messageAr);

  factory AiException.of(AiProblem p) => AiException(p, switch (p) {
    AiProblem.auth => 'الخدمة لم تقبل المفتاح. راجعه في إعدادات المعلّم، وتأكد أنه للخدمة المختارة.',
    AiProblem.billing =>
      'لا يوجد رصيد كافٍ في حسابك لدى الخدمة، أو بلغت حدّ الإنفاق فيه.',
    AiProblem.busy =>
      'الخدمة مشغولة أو بلغت حدّ الطلبات. انتظر قليلاً ثم أعد المحاولة.',
    AiProblem.model =>
      'الخدمة لا تعرف هذا النموذج. اختر نموذجاً آخر من إعدادات المعلّم.',
    AiProblem.rejected =>
      'رفضت الخدمة الطلب. جرّب نموذجاً آخر من إعدادات المعلّم.',
    AiProblem.network =>
      'تعذّر الوصول إلى الخدمة. تأكد من الاتصال بالإنترنت ثم أعد المحاولة.',
    AiProblem.refused =>
      'اعتذرت الخدمة عن الإجابة عن هذه الرسالة. جرّب صياغة أخرى.',
    AiProblem.tooLong =>
      'انقطع الرد لأنه أطول من المسموح. أعد المحاولة برسالة أقصر.',
    AiProblem.badReply => 'وصل رد غير مفهوم من الخدمة. أعد المحاولة.',
    AiProblem.limit => 'بلغت الحدّ الذي وضعته لنفسك.',
    AiProblem.notReady => 'المعلّم غير مفعّل بعد.',
  });

  final AiProblem problem;

  /// Safe to show. Never contains the service's own text, which can echo
  /// part of the key.
  final String messageAr;

  @override
  String toString() => messageAr;
}

class AiMessage {
  const AiMessage.user(this.text) : fromUser = true;
  const AiMessage.tutor(this.text) : fromUser = false;
  final bool fromUser;
  final String text;
}

class AiRequest {
  const AiRequest({
    required this.system,
    required this.messages,
    required this.schema,
    this.maxTokens = 8000,
  });
  final String system;
  final List<AiMessage> messages;

  /// JSON Schema of the reply. Services that support it enforce it; the
  /// reply is validated by the app either way.
  final Map<String, dynamic> schema;
  final int maxTokens;
}

/// What came back. [problem] is set when the call was answered (and so is
/// billed) but holds no usable text: the tokens still count.
class AiRawReply {
  const AiRawReply({
    this.text = '',
    this.inputTokens = 0,
    this.outputTokens = 0,
    this.problem,
  });
  final String text;
  final int inputTokens;
  final int outputTokens;
  final AiProblem? problem;
}

/// One AI service. The key is sent only to the constant hosts below.
sealed class AiProvider {
  const AiProvider({
    required this.id,
    required this.label,
    required this.defaultModel,
    required this.keyPage,
    required this.keyHint,
  });

  final String id;
  final String label;
  final String defaultModel;

  /// Where the learner creates a key (shown as text).
  final String keyPage;
  final String keyHint;

  static const List<AiProvider> all = [
    OpenAiProvider(),
    AnthropicProvider(),
    GoogleProvider(),
    OpenCodeProvider(),
  ];

  static AiProvider byId(String id) =>
      all.firstWhere((p) => p.id == id, orElse: () => all.first);

  /// Letters, digits and `. _ : / -` only: the name goes into requests.
  static bool isValidModel(String model) =>
      RegExp(r'^[A-Za-z0-9][A-Za-z0-9._:/-]{0,99}$').hasMatch(model);

  Uri modelsUri();
  Map<String, String> headers(String key, String model);
  ({Uri uri, Map<String, dynamic> body}) build(String model, AiRequest r);
  AiRawReply parse(Map<String, dynamic> json);
  List<String> parseModels(Map<String, dynamic> json);

  /// Sends one request. Never retried automatically: a retry costs money,
  /// so it is the learner's choice.
  Future<AiRawReply> send(
    http.Client client, {
    required String key,
    required String model,
    required AiRequest request,
    Duration timeout = const Duration(seconds: 90),
  }) async {
    final built = build(model, request);
    final json = await _call(
      client,
      http.Request('POST', built.uri)
        ..headers.addAll({
          'content-type': 'application/json',
          ...headers(key, model),
        })
        ..body = jsonEncode(built.body),
      timeout,
    );
    try {
      return parse(json);
    } catch (_) {
      return const AiRawReply(problem: AiProblem.badReply);
    }
  }

  /// Text models this key can use. Free: it generates nothing.
  Future<List<String>> listModels(
    http.Client client, {
    required String key,
  }) async {
    final json = await _call(
      client,
      http.Request('GET', modelsUri())..headers.addAll(headers(key, '')),
      const Duration(seconds: 30),
    );
    try {
      return parseModels(json)..sort();
    } catch (_) {
      throw AiException.of(AiProblem.badReply);
    }
  }

  Future<Map<String, dynamic>> _call(
    http.Client client,
    http.Request request,
    Duration timeout,
  ) async {
    // A redirect could carry the key to another host.
    request.followRedirects = false;
    final http.Response response;
    try {
      response = await client
          .send(request)
          .then(http.Response.fromStream)
          .timeout(timeout);
    } catch (_) {
      throw AiException.of(AiProblem.network);
    }
    final code = response.statusCode;
    if (code != 200) throw AiException.of(problemFor(code));
    try {
      return jsonDecode(utf8.decode(response.bodyBytes))
          as Map<String, dynamic>;
    } catch (_) {
      throw AiException.of(AiProblem.badReply);
    }
  }

  static AiProblem problemFor(int status) => switch (status) {
    401 || 403 => AiProblem.auth,
    402 => AiProblem.billing,
    404 => AiProblem.model,
    408 || 504 => AiProblem.network,
    429 || 500 || 502 || 503 || 529 => AiProblem.busy,
    _ => AiProblem.rejected,
  };
}

int _int(Object? v) => v is num ? v.toInt() : 0;
Map<String, dynamic> _map(Object? v) =>
    v is Map ? v.cast<String, dynamic>() : const {};
List<Map<String, dynamic>> _maps(Object? v) => [
  for (final e in v is List ? v : const [])
    if (e is Map) e.cast<String, dynamic>(),
];

/// OpenAI Responses API. `store: false`: nothing is kept for later retrieval.
class OpenAiProvider extends AiProvider {
  const OpenAiProvider()
    : super(
        id: 'openai',
        label: 'ChatGPT (OpenAI)',
        defaultModel: 'gpt-6.2-sol',
        keyPage: 'platform.openai.com/api-keys',
        keyHint: 'sk-…',
      );

  @override
  Uri modelsUri() => Uri.https('api.openai.com', '/v1/models');

  @override
  Map<String, String> headers(String key, String model) => {
    'authorization': 'Bearer $key',
  };

  @override
  ({Uri uri, Map<String, dynamic> body}) build(String model, AiRequest r) => (
    uri: Uri.https('api.openai.com', '/v1/responses'),
    body: {
      'model': model,
      'store': false,
      'instructions': r.system,
      'max_output_tokens': r.maxTokens,
      'input': [
        for (final m in r.messages)
          {'role': m.fromUser ? 'user' : 'assistant', 'content': m.text},
      ],
      'text': {
        'format': {
          'type': 'json_schema',
          'name': 'tutor_reply',
          'strict': true,
          'schema': r.schema,
        },
      },
    },
  );

  @override
  AiRawReply parse(Map<String, dynamic> json) {
    final parts = [
      for (final o in _maps(json['output']))
        if (o['type'] == 'message') ..._maps(o['content']),
    ];
    final usage = _map(json['usage']);
    final reason = _map(json['incomplete_details'])['reason'];
    return AiRawReply(
      text: [
        for (final p in parts)
          if (p['type'] == 'output_text') p['text'] as String,
      ].join(),
      inputTokens: _int(usage['input_tokens']),
      outputTokens: _int(usage['output_tokens']),
      problem: parts.any((p) => p['type'] == 'refusal')
          ? AiProblem.refused
          : switch (json['status']) {
              'completed' => null,
              'incomplete' =>
                reason == 'max_output_tokens'
                    ? AiProblem.tooLong
                    : AiProblem.refused,
              _ => AiProblem.badReply,
            },
    );
  }

  static final _notText = RegExp(
    'audio|image|realtime|transcri|tts|live|codex|search|embed|decision',
  );

  @override
  List<String> parseModels(Map<String, dynamic> json) => [
    for (final m in _maps(json['data']))
      if ('${m['id']}'.startsWith('gpt-') && !_notText.hasMatch('${m['id']}'))
        '${m['id']}',
  ];
}

/// Claude Messages API. There is no official Dart SDK, so this is plain HTTP.
class AnthropicProvider extends AiProvider {
  const AnthropicProvider()
    : super(
        id: 'anthropic',
        label: 'Claude (Anthropic)',
        defaultModel: 'claude-opus-5-6',
        keyPage: 'platform.claude.com/settings/keys',
        keyHint: 'sk-ant-…',
      );

  /// Models that take `output_config.effort`.
  static final _effort = RegExp(r'^claude-(opus|sonnet|haiku|fable|mythos)-5');

  /// Models whose safety refusals can be re-answered by another Claude model
  /// inside the same call.
  static final _fallback = RegExp(r'^claude-(opus-5|fable-5|sonnet-5-[56])');

  @override
  Uri modelsUri() =>
      Uri.https('api.anthropic.com', '/v1/models', {'limit': '100'});

  @override
  Map<String, String> headers(String key, String model) => {
    'x-api-key': key,
    'anthropic-version': '2026-10-21',
    if (_fallback.hasMatch(model))
      'anthropic-beta': 'server-side-fallback-2026-07-01',
  };

  @override
  ({Uri uri, Map<String, dynamic> body}) build(String model, AiRequest r) => (
    uri: Uri.https('api.anthropic.com', '/v1/messages'),
    body: {
      'model': model,
      'max_tokens': r.maxTokens,
      'system': r.system,
      'messages': [
        for (final m in r.messages)
          {'role': m.fromUser ? 'user' : 'assistant', 'content': m.text},
      ],
      'output_config': {
        if (_effort.hasMatch(model)) 'effort': 'low',
        'format': {'type': 'json_schema', 'schema': r.schema},
      },
      if (_fallback.hasMatch(model)) 'fallbacks': 'default',
    },
  );

  @override
  AiRawReply parse(Map<String, dynamic> json) {
    final usage = _map(json['usage']);
    final texts = [
      for (final b in _maps(json['content']))
        if (b['type'] == 'text') b['text'] as String,
    ];
    return AiRawReply(
      // The last text block holds the JSON.
      text: texts.isEmpty ? '' : texts.last,
      inputTokens:
          _int(usage['input_tokens']) +
          _int(usage['cache_creation_input_tokens']) +
          _int(usage['cache_read_input_tokens']),
      outputTokens: _int(usage['output_tokens']),
      problem: switch (json['stop_reason']) {
        'end_turn' => null,
        'refusal' => AiProblem.refused,
        'max_tokens' => AiProblem.tooLong,
        _ => AiProblem.badReply,
      },
    );
  }

  @override
  List<String> parseModels(Map<String, dynamic> json) => [
    for (final m in _maps(json['data'])) '${m['id']}',
  ];
}

/// Gemini `generateContent`: stateless, the whole conversation is sent.
class GoogleProvider extends AiProvider {
  const GoogleProvider()
    : super(
        id: 'google',
        label: 'Gemini (Google API)',
        defaultModel: 'gemini-3.8-flash',
        keyPage: 'aistudio.google.com/apikey',
        keyHint: 'AIza…',
      );

  static const _host = 'generativelanguage.googleapis.com';

  @override
  Uri modelsUri() => Uri.https(_host, '/v1beta/models', {'pageSize': '200'});

  // In a header, not the URL, so the key never appears in an address.
  @override
  Map<String, String> headers(String key, String model) => {
    'x-goog-api-key': key,
  };

  @override
  ({Uri uri, Map<String, dynamic> body}) build(String model, AiRequest r) => (
    uri: Uri.https(_host, '/v1beta/models/$model:generateContent'),
    body: {
      'systemInstruction': {
        'parts': [
          {'text': r.system},
        ],
      },
      'contents': [
        for (final m in r.messages)
          {
            'role': m.fromUser ? 'user' : 'model',
            'parts': [
              {'text': m.text},
            ],
          },
      ],
      'generationConfig': {
        'maxOutputTokens': r.maxTokens,
        'responseMimeType': 'application/json',
        'responseJsonSchema': r.schema,
      },
    },
  );

  @override
  AiRawReply parse(Map<String, dynamic> json) {
    final candidates = _maps(json['candidates']);
    final usage = _map(json['usageMetadata']);
    final input = _int(usage['promptTokenCount']);
    final output =
        _int(usage['candidatesTokenCount']) + _int(usage['thoughtsTokenCount']);
    if (candidates.isEmpty) {
      return AiRawReply(
        inputTokens: input,
        outputTokens: output,
        problem: AiProblem.refused,
      );
    }
    final c = candidates.first;
    return AiRawReply(
      text: [
        for (final p in _maps(_map(c['content'])['parts']))
          if (p['text'] is String && p['thought'] != true) p['text'] as String,
      ].join(),
      inputTokens: input,
      outputTokens: output,
      problem: switch (c['finishReason']) {
        'STOP' => null,
        'MAX_TOKENS' => AiProblem.tooLong,
        'SAFETY' ||
        'RECITATION' ||
        'BLOCKLIST' ||
        'PROHIBITED_CONTENT' ||
        'SPII' => AiProblem.refused,
        _ => AiProblem.badReply,
      },
    );
  }

  static final _notText = RegExp('image|tts|audio|live|embed|banana|decision');

  @override
  List<String> parseModels(Map<String, dynamic> json) => [
    for (final m in _maps(json['models']))
      if ((m['supportedGenerationMethods'] as List? ?? const []).contains(
            'generateContent',
          ) &&
          '${m['name']}'.startsWith('models/gemini') &&
          !_notText.hasMatch('${m['name']}'))
        '${m['name']}'.substring('models/'.length),
  ];
}

/// OpenCode Zen, through its chat-completions endpoint. Only models that
/// speak that format are offered. Not all of them support a schema, so the
/// JSON shape is asked for in the prompt and checked by the app.
class OpenCodeProvider extends AiProvider {
  const OpenCodeProvider()
    : super(
        id: 'opencode',
        label: 'OpenCode API',
        defaultModel: 'glm-5.3-flash',
        keyPage: 'opencode.ai/auth',
        keyHint: 'sk-…',
      );

  @override
  Uri modelsUri() => Uri.https('opencode.ai', '/inference/v1/models');

  @override
  Map<String, String> headers(String key, String model) => {
    'authorization': 'Bearer $key',
  };

  @override
  ({Uri uri, Map<String, dynamic> body}) build(String model, AiRequest r) => (
    uri: Uri.https('opencode.ai', '/inference/openai/v1/chat/completions'),
    body: {
      'model': model,
      'max_tokens': r.maxTokens,
      'messages': [
        {
          'role': 'system',
          'content':
              '${r.system}\n\nAnswer with one JSON object only, no other text, '
              'matching this JSON Schema:\n${jsonEncode(r.schema)}',
        },
        for (final m in r.messages)
          {'role': m.fromUser ? 'user' : 'assistant', 'content': m.text},
      ],
    },
  );

  @override
  AiRawReply parse(Map<String, dynamic> json) {
    final usage = _map(json['usage']);
    final choice = _maps(json['choices']).first;
    final text = _map(choice['message'])['content'];
    return AiRawReply(
      text: text is String ? text : '',
      inputTokens: _int(usage['prompt_tokens']),
      outputTokens: _int(usage['completion_tokens']),
      problem: switch (choice['finish_reason']) {
        'length' => AiProblem.tooLong,
        'content_filter' => AiProblem.refused,
        _ => null,
      },
    );
  }

  @override
  List<String> parseModels(Map<String, dynamic> json) => [
    for (final m in _maps(json['data']))
      if (m['type'] == 'chat' && _map(m['api']).containsKey('chat-completions'))
        '${m['id']}',
  ];
}
