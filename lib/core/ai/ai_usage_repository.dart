import 'package:drift/drift.dart';

import '../db/database.dart';
import '../learning/progress_repository.dart' show dayKey;
import '../srs/review_repository.dart' show Clock;

class AiUsageSummary {
  const AiUsageSummary({this.requestsToday = 0, this.tokensThisMonth = 0});
  final int requestsToday;
  final int tokensThisMonth;
}

/// Counts tutor requests and tokens per local day. Kept out of backups and
/// untouched by "reset progress" or restore, so no action on learning data
/// can reset a spending limit.
class AiUsageRepository {
  AiUsageRepository(this.db, {required this.clock});
  final AppDatabase db;
  final Clock clock;

  String get _today => dayKey(clock().toLocal());

  AiUsageSummary _summarize(List<AiUsageData> rows) {
    final today = _today;
    final month = today.substring(0, 7);
    return AiUsageSummary(
      requestsToday: rows
          .where((r) => r.day == today)
          .fold(0, (n, r) => n + r.requests),
      tokensThisMonth: rows
          .where((r) => r.day.startsWith(month))
          .fold(0, (n, r) => n + r.inputTokens + r.outputTokens),
    );
  }

  Future<AiUsageSummary> summary() async =>
      _summarize(await db.select(db.aiUsage).get());

  Stream<AiUsageSummary> watch() =>
      db.select(db.aiUsage).watch().map(_summarize);

  /// Counts one request BEFORE it is sent, so a crash or a lost answer still
  /// counts against the limit. Returns false, counting nothing, when a limit
  /// is already reached. Atomic: two taps cannot share the last request.
  Future<bool> reserve({
    required int dailyRequests,
    required int monthlyTokens,
  }) => db.transaction(() async {
    final s = await summary();
    if (s.requestsToday >= dailyRequests ||
        s.tokensThisMonth >= monthlyTokens) {
      return false;
    }
    await _add(requests: 1);
    return true;
  });

  Future<void> addTokens({required int input, required int output}) =>
      _add(input: input, output: output);

  Future<void> _add({int requests = 0, int input = 0, int output = 0}) =>
      db.customInsert(
        'INSERT INTO ai_usage (day, requests, input_tokens, output_tokens) '
        'VALUES (?1, ?2, ?3, ?4) ON CONFLICT(day) DO UPDATE SET '
        'requests = requests + ?2, input_tokens = input_tokens + ?3, '
        'output_tokens = output_tokens + ?4',
        variables: [
          Variable.withString(_today),
          Variable.withInt(requests),
          Variable.withInt(input),
          Variable.withInt(output),
        ],
        updates: {db.aiUsage},
      );
}
