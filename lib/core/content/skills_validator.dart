import 'content_validator.dart';
import 'models.dart';

final _arabic = RegExp(r'[؀-ۿ]');
final _latin = RegExp(r'[A-Za-zÁÉÍÓÚÜÑáéíóúüñ]');

/// Structural checks for readings, missions and interview questions.
List<ContentIssue> validateSkills(ContentPack pack) {
  final issues = <ContentIssue>[];
  final ids = <String>{};
  final lessons = {for (final l in pack.orderedLessons) l.id};

  void err(String where, String m) => issues.add(ContentIssue(where, m));

  void es(String where, String text) {
    if (!_latin.hasMatch(text)) err(where, 'Spanish text is missing');
    if (_arabic.hasMatch(text)) err(where, 'Spanish contains Arabic script');
    if (text.replaceAll('___', '').contains('_')) {
      err(where, 'Spanish contains "_" (an internal id?)');
    }
    for (final (open, close) in [('¿', '?'), ('¡', '!')]) {
      if (open.allMatches(text).length != close.allMatches(text).length) {
        err(where, 'unbalanced $open $close in "$text"');
      }
    }
  }

  void ar(String where, String text) {
    if (!_arabic.hasMatch(text)) err(where, 'Arabic text is missing');
  }

  for (final a in <SkillActivity>[...pack.readings, ...pack.missions]) {
    final w = 'skill:${a.id}';
    if (!ids.add(a.id)) err(w, 'duplicate id');
    if (pack.unit(a.unitId)?.levelId != a.levelId) {
      err(w, 'unit "${a.unitId}" is not in level "${a.levelId}"');
    }
    if (a.lessonIds.isEmpty) err(w, 'must be linked to a lesson');
    for (final l in a.lessonIds) {
      if (!lessons.contains(l)) err(w, 'unknown lesson "$l"');
    }
    es(w, a.titleEs);
    ar(w, a.titleAr);
    switch (a) {
      case Reading r:
        ar(w, r.introAr);
        if (r.paragraphs.isEmpty) err(w, 'needs paragraphs');
        for (final p in [...r.paragraphs, ...r.glossary]) {
          es(w, p.es);
          ar(w, p.ar);
        }
        if (r.steps.any((s) => s.type != 'choice')) {
          err(w, 'a reading only has choice questions');
        }
      case Mission m:
        ar(w, m.scenarioAr);
        if (m.goalsAr.isEmpty) err(w, 'needs goals_ar');
        if (!m.steps.any((s) => s.type == 'write' || s.type == 'order')) {
          err(w, 'a mission must make the learner produce Spanish');
        }
    }
    if (a.steps.where((s) => s.isMeasured).length < 3) {
      err(w, 'needs at least 3 graded steps');
    }
    for (final s in a.steps) {
      final sw = '$w/${s.id}';
      if (!ids.add(s.id)) err(sw, 'duplicate id');
      if (!s.id.startsWith('${a.id}.')) {
        err(sw, 'id must start with its parent');
      }
      if (s.type != 'speak') ar(sw, s.promptAr);
      switch (s.type) {
        case 'choice':
          if (s.choices.length < 3) err(sw, 'needs at least 3 choices');
          if (s.choices.toSet().length != s.choices.length) {
            err(sw, 'choices must be distinct');
          }
          if (s.answer < 0 || s.answer >= s.choices.length) {
            err(sw, 'answer must be a valid index');
          }
          if (s.choicesEs) {
            for (final c in s.choices) {
              es(sw, c);
            }
          }
          if (s.textEs != null) es(sw, s.textEs!);
          if (s.explainAr.trim().isEmpty) err(sw, 'needs explain_ar');
        case 'write':
          if (s.accepted.isEmpty) err(sw, 'needs accepted answers');
          for (final x in s.accepted) {
            es(sw, x);
          }
          final t = s.templateEs;
          if (t != null) {
            es(sw, t);
            if ('___'.allMatches(t).length != 1) {
              err(sw, 'template needs exactly one ___');
            }
          }
        case 'order':
          if (s.words.length < 3) err(sw, 'needs at least 3 words');
          for (final x in [...s.words, ...s.extra]) {
            es(sw, x);
          }
          if (s.extra.any(s.words.contains)) {
            err(sw, 'an extra word is part of the answer');
          }
        case 'speak':
          es(sw, s.es);
          ar(sw, s.ar);
        default:
          err(sw, 'unknown type "${s.type}"');
      }
    }
  }

  for (final q in pack.interview) {
    final w = 'interview:${q.id}';
    if (!ids.add(q.id)) err(w, 'duplicate id');
    if (pack.level(q.levelId) == null) err(w, 'unknown level "${q.levelId}"');
    if (q.tipsAr.isEmpty || q.frames.isEmpty) err(w, 'needs tips and frames');
    for (final t in q.tipsAr) {
      ar(w, t);
    }
    for (final p in [BilingualText(q.es, q.ar), ...q.frames, q.model]) {
      es(w, p.es);
      ar(w, p.ar);
    }
  }
  return issues;
}
