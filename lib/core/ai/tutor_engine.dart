import 'dart:convert';

import 'package:http/http.dart' as http;

import '../settings.dart';
import 'ai_provider.dart';
import 'ai_usage_repository.dart';
import 'secret_store.dart';

/// What the learner is doing with the tutor.
enum TutorMode {
  chat(
    'محادثة',
    'تكلّم عن أي شيء بالإسبانية',
    'Hold a friendly everyday conversation. End with one short question.',
  ),
  customer(
    'عميل',
    'خدمة عميل لديه طلب أو شكوى',
    'Play a customer who contacts the learner with a question, an order or a '
        'complaint. Stay in character. The learner is the employee.',
  ),
  buyer(
    'مدير مشتريات',
    'تفاوض مع مدير مشتريات',
    'Play a busy purchasing manager the learner is trying to sell a service '
        'to. Ask about price, deadlines and guarantees; object now and then. '
        'Stay in character.',
  ),
  recruiter(
    'مقابلة عمل',
    'مقابلة مع مسؤول توظيف',
    'Play a recruiter interviewing the learner for an office job in Spanish. '
        'Ask one question at a time and react to the answers. Stay in '
        'character.',
  ),
  writing(
    'صحّح كتابتي',
    'أرسل نصاً ليصحّحه لك',
    'The learner sends a text to be corrected. Do not chat and do not answer '
        'its content. Put the full corrected text in reply_es, changing only '
        'what is wrong or clearly unnatural, and a short general comment in '
        'reply_ar.',
  );

  const TutorMode(this.label, this.hint, this.instruction);
  final String label;
  final String hint;
  final String instruction;

  static TutorMode byName(String? name) =>
      values.firstWhere((m) => m.name == name, orElse: () => chat);
}

class TutorCorrection {
  const TutorCorrection({
    required this.wrong,
    required this.right,
    required this.whyAr,
    required this.category,
  });
  final String wrong;
  final String right;
  final String whyAr;

  /// One of [categories].
  final String category;

  static const categories = ['grammar', 'spelling', 'vocabulary', 'word_order'];
}

class TutorReply {
  const TutorReply({
    required this.es,
    required this.ar,
    this.corrections = const [],
  });
  final String es;
  final String ar;
  final List<TutorCorrection> corrections;

  static const _string = {'type': 'string'};

  /// Every property is required and nothing else is allowed, which all the
  /// services' strict modes accept.
  static const Map<String, dynamic> schema = {
    'type': 'object',
    'properties': {
      'reply_es': _string,
      'reply_ar': _string,
      'corrections': {
        'type': 'array',
        'items': {
          'type': 'object',
          'properties': {
            'wrong': _string,
            'right': _string,
            'why_ar': _string,
            'category': {'type': 'string', 'enum': TutorCorrection.categories},
          },
          'required': ['wrong', 'right', 'why_ar', 'category'],
          'additionalProperties': false,
        },
      },
    },
    'required': ['reply_es', 'reply_ar', 'corrections'],
    'additionalProperties': false,
  };

  /// Null when [text] is not a usable reply. Model output is untrusted:
  /// wrong types are rejected and a bad correction is dropped, not shown.
  static TutorReply? tryParse(String text) {
    // Some models wrap the object in a code fence or a sentence.
    final from = text.indexOf('{');
    final to = text.lastIndexOf('}');
    if (from < 0 || to <= from) return null;
    final Object? json;
    try {
      json = jsonDecode(text.substring(from, to + 1));
    } catch (_) {
      return null;
    }
    if (json is! Map) return null;
    final es = json['reply_es'];
    final ar = json['reply_ar'];
    if (es is! String || es.trim().isEmpty || ar is! String) return null;
    final corrections = <TutorCorrection>[];
    for (final c
        in json['corrections'] is List
            ? json['corrections'] as List
            : const []) {
      if (c is! Map) continue;
      final wrong = c['wrong'], right = c['right'], why = c['why_ar'];
      if (wrong is! String || right is! String) continue;
      if (wrong.trim().isEmpty || right.trim().isEmpty) continue;
      if (wrong.trim() == right.trim()) continue;
      corrections.add(
        TutorCorrection(
          wrong: wrong.trim(),
          right: right.trim(),
          whyAr: why is String ? why.trim() : '',
          category: TutorCorrection.categories.contains(c['category'])
              ? c['category'] as String
              : 'grammar',
        ),
      );
      if (corrections.length == 12) break;
    }
    return TutorReply(es: es.trim(), ar: ar.trim(), corrections: corrections);
  }
}

/// Turns a conversation into one request: checks the switch, the key and the
/// limits, sends, counts, and validates the answer.
class TutorEngine {
  TutorEngine({
    required this.client,
    required this.secrets,
    required this.usage,
  });
  final http.Client client;
  final SecretStore secrets;
  final AiUsageRepository usage;

  /// Longest message accepted, in characters.
  static const maxInput = 3000;

  /// Only the latest messages are sent, to keep the cost of a long
  /// conversation flat.
  static const historyLimit = 12;

  static String systemPrompt(TutorMode mode, String levelCode) =>
      'You are a warm, precise Spanish teacher. Your only student is an adult '
      'native Arabic speaker who learns Spanish for work. Current level: '
      '$levelCode (CEFR).\n\n'
      'Task: ${mode.instruction}\n\n'
      'Rules:\n'
      '- reply_es: natural Spanish at the student\'s level or slightly above'
      '${mode == TutorMode.writing ? '.' : ', at most 3 short sentences.'}\n'
      '- reply_ar: ${mode == TutorMode.writing ? 'a short comment' : 'a faithful translation of reply_es'} '
      'in clear, simple Modern Standard Arabic.\n'
      '- corrections: real mistakes in the student\'s last message only, most '
      'important first, at most 5. "wrong" is the student\'s own sentence or '
      'phrase, "right" the full corrected version, "why_ar" one simple Arabic '
      'sentence. Missing accents count as spelling. An empty list when the '
      'message has no mistake or is not in Spanish. Never invent a mistake.\n'
      '- If the student writes in Arabic, help them say it in Spanish.\n'
      '- You cannot hear the student: never judge pronunciation.\n'
      '- Do not ask for private data such as full names, phone numbers, '
      'passwords or company secrets.';

  Future<TutorReply> ask({
    required AppSettings settings,
    required TutorMode mode,
    required String levelCode,
    required List<AiMessage> history,
  }) async {
    if (!settings.aiEnabled) throw AiException.of(AiProblem.notReady);
    final provider = AiProvider.byId(settings.aiProvider);
    final key = await secrets.read(provider.id);
    if (key == null) throw AiException.of(AiProblem.notReady);
    if (!await usage.reserve(
      dailyRequests: settings.aiDailyRequests,
      monthlyTokens: settings.aiMonthlyTokens,
    )) {
      throw AiException.of(AiProblem.limit);
    }

    var recent = history.length > historyLimit
        ? history.sublist(history.length - historyLimit)
        : history;
    // Services expect the conversation to open with the learner.
    recent = recent.skipWhile((m) => !m.fromUser).toList();

    final raw = await provider.send(
      client,
      key: key,
      model: settings.aiModelFor(provider.id),
      request: AiRequest(
        system: systemPrompt(mode, levelCode),
        messages: recent,
        schema: TutorReply.schema,
      ),
    );
    await usage.addTokens(input: raw.inputTokens, output: raw.outputTokens);
    if (raw.problem != null) throw AiException.of(raw.problem!);
    return TutorReply.tryParse(raw.text) ??
        (throw AiException.of(AiProblem.badReply));
  }
}
