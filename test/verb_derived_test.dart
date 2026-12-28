import 'package:espanol_pro/core/content/models.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

/// Forms computed from other tenses: future, imperfect subjunctive,
/// participle and gerund.
void main() {
  late Map<String, Verb> byId;
  setUpAll(() async {
    byId = {for (final v in (await loadRealContent()).verbs) v.id: v};
  });

  test('the future shares the stem of the conditional', () {
    expect(byId['enviar']!.future.values, [
      'enviaré',
      'enviarás',
      'enviará',
      'enviaremos',
      'enviaréis',
      'enviarán',
    ]);
    expect(byId['tener']!.future['yo'], 'tendré');
    expect(byId['hacer']!.future['el'], 'hará');
    expect(byId['poder']!.future['nosotros'], 'podremos');
  });

  test('the imperfect subjunctive comes from the ellos past', () {
    expect(byId['hablar']!.imperfectSubjunctive.values, [
      'hablara',
      'hablaras',
      'hablara',
      'habláramos',
      'hablarais',
      'hablaran',
    ]);
    expect(byId['tener']!.imperfectSubjunctive['nosotros'], 'tuviéramos');
    expect(byId['ser']!.imperfectSubjunctive['yo'], 'fuera');
    expect(byId['seguir']!.imperfectSubjunctive['el'], 'siguiera');
  });

  test('participles and gerunds, regular and irregular', () {
    String p(String id) => byId[id]!.participle;
    String g(String id) => byId[id]!.gerund;
    expect(
      [p('hablar'), p('comer'), p('vivir')],
      ['hablado', 'comido', 'vivido'],
    );
    expect(
      [
        for (final v in ['abrir', 'escribir', 'hacer', 'ver', 'volver']) p(v),
      ],
      ['abierto', 'escrito', 'hecho', 'visto', 'vuelto'],
    );
    expect([p('devolver'), p('proponer')], ['devuelto', 'propuesto']);
    expect([p('ser'), p('ir'), p('creer')], ['sido', 'ido', 'creído']);
    expect(
      [g('hablar'), g('comer'), g('vivir')],
      ['hablando', 'comiendo', 'viviendo'],
    );
    expect(
      [
        for (final v in ['seguir', 'preferir', 'creer', 'ir', 'poder']) g(v),
      ],
      ['siguiendo', 'prefiriendo', 'creyendo', 'yendo', 'pudiendo'],
    );
  });

  test('every verb has complete derived forms', () {
    for (final v in byId.values) {
      for (final t in Verb.derivedTenses) {
        expect(t.forms(v).keys, Verb.persons, reason: v.id);
      }
      expect(v.participle, isNotEmpty);
      expect(v.gerund, endsWith('ndo'));
    }
  });
}
