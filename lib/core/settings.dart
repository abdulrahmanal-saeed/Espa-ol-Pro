import 'package:drift/drift.dart';

import 'ai/ai_provider.dart';
import 'db/database.dart';

/// User preferences. Persisted as key/value rows in SQLite.
class AppSettings {
  const AppSettings({
    this.dailyMinutes = 20,
    this.themeMode = 'system',
    this.textScale = 1.0,
    this.accent = 'es-MX',
    this.speechRate = 0.45,
    this.showEnglish = false,
    this.desiredRetention = 0.9,
    this.autoPlayAudio = true,
    this.reminderEnabled = false,
    this.reminderMinuteOfDay = 19 * 60,
    this.aiEnabled = false,
    this.aiProvider = 'openai',
    this.aiModels = const {},
    this.aiDailyRequests = 40,
    this.aiMonthlyTokens = 500000,
  });

  /// 20 (quick), 45 (standard) or 60 (intensive).
  final int dailyMinutes;

  /// system | light | dark
  final String themeMode;
  final double textScale;

  /// BCP-47 tag of the preferred Spanish voice.
  final String accent;
  final double speechRate;
  final bool showEnglish;

  /// FSRS target probability of recall (0.80–0.95).
  final double desiredRetention;
  final bool autoPlayAudio;

  /// Daily local study reminder. Off until the learner turns it on.
  final bool reminderEnabled;

  /// Local time of the reminder, as minutes after midnight (0–1439).
  final int reminderMinuteOfDay;
  int get reminderHour => reminderMinuteOfDay ~/ 60;
  int get reminderMinute => reminderMinuteOfDay % 60;

  /// The AI tutor's main switch. Off until the learner turns it on after
  /// reading what is sent; turning it off stops every request.
  final bool aiEnabled;

  /// Id of the chosen [AiProvider].
  final String aiProvider;

  /// Model chosen per provider id; the provider's default when absent.
  final Map<String, String> aiModels;
  String aiModelFor(String providerId) =>
      aiModels[providerId] ?? AiProvider.byId(providerId).defaultModel;

  /// The learner's own limits, enforced before each request.
  final int aiDailyRequests;
  final int aiMonthlyTokens;
  static const aiDailyChoices = [10, 20, 40, 80, 150];
  static const aiMonthlyChoices = [100000, 300000, 500000, 1000000, 3000000];

  static const accents = {
    'es-MX': 'إسبانية المكسيك (أمريكا اللاتينية)',
    'es-ES': 'إسبانية إسبانيا',
    'es-US': 'إسبانية الولايات المتحدة',
  };

  AppSettings copyWith({
    int? dailyMinutes,
    String? themeMode,
    double? textScale,
    String? accent,
    double? speechRate,
    bool? showEnglish,
    double? desiredRetention,
    bool? autoPlayAudio,
    bool? reminderEnabled,
    int? reminderMinuteOfDay,
    bool? aiEnabled,
    String? aiProvider,
    Map<String, String>? aiModels,
    int? aiDailyRequests,
    int? aiMonthlyTokens,
  }) => AppSettings(
    dailyMinutes: dailyMinutes ?? this.dailyMinutes,
    themeMode: themeMode ?? this.themeMode,
    textScale: textScale ?? this.textScale,
    accent: accent ?? this.accent,
    speechRate: speechRate ?? this.speechRate,
    showEnglish: showEnglish ?? this.showEnglish,
    desiredRetention: desiredRetention ?? this.desiredRetention,
    autoPlayAudio: autoPlayAudio ?? this.autoPlayAudio,
    reminderEnabled: reminderEnabled ?? this.reminderEnabled,
    reminderMinuteOfDay: reminderMinuteOfDay ?? this.reminderMinuteOfDay,
    aiEnabled: aiEnabled ?? this.aiEnabled,
    aiProvider: aiProvider ?? this.aiProvider,
    aiModels: aiModels ?? this.aiModels,
    aiDailyRequests: aiDailyRequests ?? this.aiDailyRequests,
    aiMonthlyTokens: aiMonthlyTokens ?? this.aiMonthlyTokens,
  );

  Map<String, String> toMap() => {
    'dailyMinutes': '$dailyMinutes',
    'themeMode': themeMode,
    'textScale': '$textScale',
    'accent': accent,
    'speechRate': '$speechRate',
    'showEnglish': '$showEnglish',
    'desiredRetention': '$desiredRetention',
    'autoPlayAudio': '$autoPlayAudio',
    'reminderEnabled': '$reminderEnabled',
    'reminderMinuteOfDay': '$reminderMinuteOfDay',
    'aiEnabled': '$aiEnabled',
    'aiProvider': aiProvider,
    for (final e in aiModels.entries) 'aiModel_${e.key}': e.value,
    'aiDailyRequests': '$aiDailyRequests',
    'aiMonthlyTokens': '$aiMonthlyTokens',
  };

  /// Tolerant of missing/corrupt values: anything invalid falls back to the
  /// default instead of breaking startup.
  factory AppSettings.fromMap(Map<String, String> m) {
    const d = AppSettings();
    final minutes = int.tryParse(m['dailyMinutes'] ?? '');
    final retention = double.tryParse(m['desiredRetention'] ?? '');
    final scale = double.tryParse(m['textScale'] ?? '');
    final rate = double.tryParse(m['speechRate'] ?? '');
    final reminderAt = int.tryParse(m['reminderMinuteOfDay'] ?? '');
    final daily = int.tryParse(m['aiDailyRequests'] ?? '');
    final monthly = int.tryParse(m['aiMonthlyTokens'] ?? '');
    return AppSettings(
      dailyMinutes: const [20, 45, 60].contains(minutes)
          ? minutes!
          : d.dailyMinutes,
      themeMode: const ['system', 'light', 'dark'].contains(m['themeMode'])
          ? m['themeMode']!
          : d.themeMode,
      textScale: scale == null ? d.textScale : scale.clamp(0.85, 1.4),
      accent: accents.containsKey(m['accent']) ? m['accent']! : d.accent,
      speechRate: rate == null ? d.speechRate : rate.clamp(0.2, 0.7),
      showEnglish: m['showEnglish'] == 'true',
      desiredRetention: retention == null
          ? d.desiredRetention
          : retention.clamp(0.8, 0.95),
      autoPlayAudio: m['autoPlayAudio'] != 'false',
      reminderEnabled: m['reminderEnabled'] == 'true',
      reminderMinuteOfDay:
          reminderAt != null && reminderAt >= 0 && reminderAt < 1440
          ? reminderAt
          : d.reminderMinuteOfDay,
      aiEnabled: m['aiEnabled'] == 'true',
      aiProvider: AiProvider.byId(m['aiProvider'] ?? '').id,
      aiModels: {
        for (final p in AiProvider.all)
          if (AiProvider.isValidModel(m['aiModel_${p.id}'] ?? ''))
            p.id: m['aiModel_${p.id}']!,
      },
      aiDailyRequests: aiDailyChoices.contains(daily)
          ? daily!
          : d.aiDailyRequests,
      aiMonthlyTokens: aiMonthlyChoices.contains(monthly)
          ? monthly!
          : d.aiMonthlyTokens,
    );
  }
}

class SettingsRepository {
  SettingsRepository(this.db);
  final AppDatabase db;

  Future<AppSettings> load() async {
    final rows = await db.select(db.settings).get();
    return AppSettings.fromMap({for (final r in rows) r.key: r.value});
  }

  Future<void> save(AppSettings s) async {
    await db.batch((b) {
      for (final e in s.toMap().entries) {
        b.insert(
          db.settings,
          SettingsCompanion.insert(key: e.key, value: e.value),
          mode: InsertMode.insertOrReplace,
        );
      }
    });
  }
}
