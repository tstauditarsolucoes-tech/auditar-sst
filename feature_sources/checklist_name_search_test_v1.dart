import 'package:flutter_test/flutter_test.dart';
import '../lib/services/checklist_name_search.dart';

void main() {
  test('Munck has spelling aliases without changing displayed title', () {
    const name = 'Caminhão Munck / Guindauto';
    for (final q in ['munk', 'MUNCK', 'guindauto', 'guindaste articulado']) {
      expect(ChecklistNameSearch.matches(name, q), isTrue, reason: q);
    }
    expect(ChecklistNameSearch.matches('Guindaste Móvel', 'munk'), isFalse);
  });
  test('Accent, punctuation and unordered terms', () {
    expect(ChecklistNameSearch.matches('Pá carregadeira', 'pa carregadeira'), isTrue);
    expect(ChecklistNameSearch.matches('Empilhadeira - Inspeção Diária / Pré-Uso', 'diaria empilhadeira'), isTrue);
    expect(ChecklistNameSearch.matches('Caminhão Munck / Guindauto', '  '), isTrue);
  });
  test('PEMT and lifting accessories synonyms', () {
    expect(ChecklistNameSearch.matches('PEMT / Plataforma Elevatória Móvel de Trabalho', 'pta'), isTrue);
    expect(ChecklistNameSearch.matches('Cintas, Cabos, Correntes, Manilhas e Ganchos', 'lingas'), isTrue);
    expect(ChecklistNameSearch.matches('Empilhadeira Retrátil', 'pta'), isFalse);
  });
  test('Unknown names retain ordinary partial search', () {
    expect(ChecklistNameSearch.matches('Amassadeira', 'amass'), isTrue);
    expect(ChecklistNameSearch.matches('Amassadeira', 'munk'), isFalse);
    expect(ChecklistNameSearch.matches('Recarga de Baterias de Empilhadeiras', 'forklift'), isFalse);
  });
}
