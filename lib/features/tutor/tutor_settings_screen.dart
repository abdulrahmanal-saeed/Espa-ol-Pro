import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/ai/ai_provider.dart';
import '../../core/providers.dart';
import '../../core/settings.dart';
import '../../core/widgets/common.dart';

/// Switch, service, key, model and limits of the AI tutor.
class TutorSettingsScreen extends ConsumerStatefulWidget {
  const TutorSettingsScreen({super.key});

  @override
  ConsumerState<TutorSettingsScreen> createState() =>
      _TutorSettingsScreenState();
}

class _TutorSettingsScreenState extends ConsumerState<TutorSettingsScreen> {
  final _key = TextEditingController();
  late final _model = TextEditingController(text: _currentModel);
  List<String> _models = const [];
  bool _loadingModels = false;
  String? _message;

  AppSettings get _s => ref.read(settingsProvider);
  AiProvider get _provider => AiProvider.byId(_s.aiProvider);
  String get _currentModel => _s.aiModelFor(_s.aiProvider);

  @override
  void dispose() {
    _key.dispose();
    _model.dispose();
    super.dispose();
  }

  void _update(AppSettings next) =>
      ref.read(settingsProvider.notifier).update(next);

  void _say(String text) => setState(() => _message = text);

  Future<void> _toggle(bool on) async {
    if (on && !await _consent()) return;
    _update(_s.copyWith(aiEnabled: on));
  }

  Future<bool> _consent() async =>
      await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('قبل التفعيل'),
          content: const SingleChildScrollView(
            child: Text(
              'ما تكتبه للمعلّم، مع آخر رسائل المحادثة ومستواك، يُرسَل عبر الإنترنت إلى الخدمة التي تختارها، وتعالجه وفق شروطها، وقد تحتفظ به مدة. لا يُرسَل تقدّمك ولا صوتك ولا ملفاتك.\n\n'
              'لا تكتب أسماء عملاء حقيقيين ولا أسرار عمل ولا كلمات مرور.\n\n'
              'كل رسالة تُحسب على رصيدك لدى الخدمة. ضع هناك أيضاً حدّ إنفاق.',
              style: TextStyle(height: 1.7),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              key: const ValueKey('ai-consent'),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('موافق، فعّل'),
            ),
          ],
        ),
      ) ??
      false;

  void _selectProvider(String? id) {
    if (id == null || id == _s.aiProvider) return;
    _update(_s.copyWith(aiProvider: id));
    setState(() {
      _key.clear();
      _models = const [];
      _message = null;
      _model.text = _currentModel;
    });
  }

  Future<void> _saveKey() async {
    final key = _key.text.trim();
    if (key.length < 8 || key.contains(RegExp(r'\s'))) {
      _say('هذا لا يبدو مفتاحاً كاملاً. انسخه مرة أخرى.');
      return;
    }
    final id = _provider.id;
    try {
      await ref.read(secretStoreProvider).write(id, key);
    } catch (_) {
      if (mounted) _say('تعذّر حفظ المفتاح في التخزين المشفّر لهذا الجهاز.');
      return;
    }
    if (!mounted) return;
    _key.clear();
    ref.invalidate(hasAiKeyProvider(id));
    _say('حُفظ المفتاح مشفّراً على هذا الجهاز.');
  }

  Future<void> _deleteKey() async {
    final id = _provider.id;
    await ref.read(secretStoreProvider).delete(id);
    if (!mounted) return;
    ref.invalidate(hasAiKeyProvider(id));
    _say('حُذف المفتاح من هذا الجهاز. لإبطاله نهائياً احذفه من موقع الخدمة.');
  }

  void _saveModel(String value) {
    final model = value.trim();
    if (!AiProvider.isValidModel(model)) {
      _say('اسم النموذج غير صالح.');
      return;
    }
    _update(_s.copyWith(aiModels: {..._s.aiModels, _s.aiProvider: model}));
    _say('النموذج المستخدم الآن: $model');
  }

  Future<void> _loadModels() async {
    final provider = _provider;
    final key = await ref.read(secretStoreProvider).read(provider.id);
    if (!mounted) return;
    if (key == null) {
      _say('احفظ المفتاح أولاً.');
      return;
    }
    setState(() => _loadingModels = true);
    String? message;
    var models = const <String>[];
    try {
      models = await provider.listModels(
        ref.read(httpClientProvider),
        key: key,
      );
      if (models.isEmpty) message = 'لم تعرض الخدمة نماذج نصية لهذا المفتاح.';
    } on AiException catch (e) {
      message = e.messageAr;
    }
    if (!mounted) return;
    setState(() {
      _loadingModels = false;
      if (_provider.id != provider.id) return;
      _models = models;
      _message = message;
    });
  }

  static String _tokens(int n) =>
      n >= 1000000 ? '${n ~/ 1000000} مليون' : '${n ~/ 1000} ألف';

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final s = ref.watch(settingsProvider);
    final provider = AiProvider.byId(s.aiProvider);
    final hasKey = ref.watch(hasAiKeyProvider(provider.id)).value ?? false;
    final usage = ref.watch(aiUsageProvider).value;
    final small = t.textTheme.bodySmall!.copyWith(
      color: t.colorScheme.onSurfaceVariant,
      height: 1.6,
    );

    Widget card(List<Widget> children) => Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        ),
      ),
    );

    return Scaffold(
      appBar: AppBar(title: const Text('إعدادات المعلّم الذكي')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          Card(
            child: SwitchListTile(
              key: const ValueKey('ai-switch'),
              title: const Text('تشغيل المعلّم الذكي'),
              subtitle: const Text('إيقافه يوقف كل إرسال فوراً'),
              value: s.aiEnabled,
              onChanged: _toggle,
            ),
          ),
          if (_message != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                _message!,
                key: const ValueKey('ai-message'),
                style: TextStyle(
                  color: t.colorScheme.primary,
                  fontWeight: FontWeight.w600,
                  height: 1.6,
                ),
              ),
            ),
          const SectionTitle('الخدمة والمفتاح'),
          card([
            DropdownButtonFormField<String>(
              key: const ValueKey('ai-provider'),
              initialValue: provider.id,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'الخدمة'),
              items: [
                for (final p in AiProvider.all)
                  DropdownMenuItem(value: p.id, child: Text(p.label)),
              ],
              onChanged: _selectProvider,
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Icon(
                  hasKey ? Icons.lock_rounded : Icons.lock_open_rounded,
                  size: 20,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    hasKey ? 'يوجد مفتاح محفوظ' : 'لا يوجد مفتاح بعد',
                    key: const ValueKey('ai-key-status'),
                  ),
                ),
                if (hasKey)
                  TextButton(
                    key: const ValueKey('ai-key-delete'),
                    onPressed: _deleteKey,
                    child: const Text('احذفه'),
                  ),
              ],
            ),
            TextField(
              key: const ValueKey('ai-key-field'),
              controller: _key,
              obscureText: true,
              autocorrect: false,
              enableSuggestions: false,
              textDirection: TextDirection.ltr,
              decoration: InputDecoration(
                labelText: hasKey ? 'استبدل المفتاح' : 'الصق المفتاح',
                hintText: provider.keyHint,
              ),
            ),
            const SizedBox(height: 10),
            FilledButton(
              key: const ValueKey('ai-key-save'),
              onPressed: _saveKey,
              child: const Text('احفظ المفتاح'),
            ),
            const SizedBox(height: 10),
            Text(
              'أنشئ المفتاح من: \u2066${provider.keyPage}\u2069\n'
              'يُحفظ مشفّراً على هذا الجهاز، ولا يدخل في النسخة الاحتياطية، ولا يُرسَل إلا إلى هذه الخدمة.',
              style: small,
            ),
          ]),
          const SectionTitle('النموذج'),
          card([
            TextField(
              key: const ValueKey('ai-model-field'),
              controller: _model,
              autocorrect: false,
              textDirection: TextDirection.ltr,
              decoration: const InputDecoration(labelText: 'اسم النموذج'),
              onSubmitted: _saveModel,
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.tonal(
                  key: const ValueKey('ai-model-save'),
                  onPressed: () => _saveModel(_model.text),
                  child: const Text('استعمله'),
                ),
                OutlinedButton(
                  key: const ValueKey('ai-model-list'),
                  onPressed: _loadingModels ? null : _loadModels,
                  child: Text(
                    _loadingModels ? 'جارٍ الجلب…' : 'اجلب النماذج المتاحة',
                  ),
                ),
              ],
            ),
            for (final m in _models)
              ListTile(
                key: ValueKey('ai-model-$m'),
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: EsText(m, size: 14),
                trailing: m == s.aiModelFor(provider.id)
                    ? const Icon(Icons.check_rounded)
                    : null,
                onTap: () {
                  _model.text = m;
                  _saveModel(m);
                },
              ),
            const SizedBox(height: 8),
            Text(
              'النماذج الأصغر أرخص وتكفي غالباً للمحادثة. جلب القائمة مجاني.',
              style: small,
            ),
          ]),
          const SectionTitle('حدود الاستهلاك'),
          card([
            DropdownButtonFormField<int>(
              key: const ValueKey('ai-daily'),
              initialValue: s.aiDailyRequests,
              decoration: const InputDecoration(labelText: 'رسائل في اليوم'),
              items: [
                for (final n in AppSettings.aiDailyChoices)
                  DropdownMenuItem(value: n, child: Text('$n')),
              ],
              onChanged: (v) => _update(_s.copyWith(aiDailyRequests: v)),
            ),
            const SizedBox(height: 14),
            DropdownButtonFormField<int>(
              key: const ValueKey('ai-monthly'),
              initialValue: s.aiMonthlyTokens,
              decoration: const InputDecoration(
                labelText: 'رموز (Tokens) في الشهر',
              ),
              items: [
                for (final n in AppSettings.aiMonthlyChoices)
                  DropdownMenuItem(value: n, child: Text(_tokens(n))),
              ],
              onChanged: (v) => _update(_s.copyWith(aiMonthlyTokens: v)),
            ),
            const SizedBox(height: 12),
            Text(
              'استهلاكك: اليوم ${usage?.requestsToday ?? 0} رسالة، وهذا الشهر ${usage?.tokensThisMonth ?? 0} رمز.\n'
              'يتوقف المعلّم عند أول حدّ تبلغه؛ وقد يتجاوز آخر ردّ الحدّ الشهري قليلاً. السعر الفعلي تحدده الخدمة، فضع حدّ إنفاق في حسابك لديها أيضاً.',
              key: const ValueKey('ai-usage'),
              style: small,
            ),
          ]),
        ],
      ),
    );
  }
}
