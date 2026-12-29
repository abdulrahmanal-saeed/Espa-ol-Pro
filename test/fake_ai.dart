import 'dart:convert';

import 'package:espanol_pro/core/recording/voice_recorder.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// A client that fails on any request: tests must never reach the network.
http.Client noNetwork() =>
    MockClient((r) async => throw StateError('unexpected request: ${r.url}'));

http.Response jsonResponse(Object body, [int status = 200]) =>
    http.Response.bytes(
      utf8.encode(jsonEncode(body)),
      status,
      headers: {'content-type': 'application/json'},
    );

/// The tutor JSON the app asks a model for.
String tutorJson({
  String es = '¡Muy bien! ¿Y mañana?',
  String ar = 'جيد جداً! وغداً؟',
  List<Map<String, String>> corrections = const [],
}) => jsonEncode({'reply_es': es, 'reply_ar': ar, 'corrections': corrections});

/// A successful OpenAI Responses answer holding [text].
Map<String, dynamic> openAiReply(
  String text, {
  int input = 100,
  int output = 40,
}) => {
  'status': 'completed',
  'output': [
    {'type': 'reasoning', 'summary': <Object>[]},
    {
      'type': 'message',
      'content': [
        {'type': 'output_text', 'text': text},
      ],
    },
  ],
  'usage': {'input_tokens': input, 'output_tokens': output},
};

class FakeRecorder implements VoiceRecorder {
  bool allowed = true;
  final List<String> calls = [];

  @override
  Future<bool> start() async {
    calls.add('start');
    return allowed;
  }

  @override
  Future<bool> stop() async {
    calls.add('stop');
    return true;
  }

  @override
  Future<void> play() async => calls.add('play');

  @override
  Future<void> discard() async => calls.add('discard');
}
