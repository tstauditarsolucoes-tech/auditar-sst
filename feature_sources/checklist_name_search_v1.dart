/// Offline search for checklist names. Does not alter IDs, labels or records.
class ChecklistNameSearch {
  ChecklistNameSearch._();

  static String normalize(String value) {
    const accents = 'áàâãäéèêëíìîïóòôõöúùûüçñ';
    const ascii = 'aaaaaeeeeiiiiooooouuuucn';
    var text = value.toLowerCase();
    for (var i = 0; i < accents.length; i++) {
      text = text.replaceAll(accents[i], ascii[i]);
    }
    return text.replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim();
  }

  // Only specific canonical names receive synonyms. This keeps similar but
  // different templates (e.g. forklift battery charging) distinguishable.
  static const _aliases = <String, List<String>>{
    'caminhao munck guindauto': ['munk', 'munc', 'munque', 'guindaste articulado', 'caminhao guincho articulado'],
    'pemt plataforma elevatoria movel de trabalho': ['pta', 'plataforma de trabalho aereo', 'plataforma tesoura', 'plataforma articulada', 'cesto elevatorio'],
    'empilhadeira': ['forklift', 'empilhador'],
    'empilhadeira inspecao diaria pre uso': ['forklift diario', 'empilhadeira diaria', 'empilhadeira preuso'],
    'empilhadeira retratil': ['forklift retratil'],
    'ponte rolante': ['ponte de carga'],
    'talha monovia e portico': ['talha eletrica', 'talha manual', 'portico de carga'],
    'cintas cabos correntes manilhas e ganchos': ['linga', 'lingas', 'acessorios de icamento', 'cinta de carga'],
    'lixadeira esmerilhadeira angular': ['lixadeira angular', 'esmerilhadeira', 'rebarbadora'],
    'serra circular de bancada': ['serra de bancada', 'serra circular'],
    'cinturao paraquedista e talabarte': ['cinto de seguranca', 'cinto paraquedista', 'cinturao de seguranca'],
    'ancoragem e linha de vida': ['ponto de ancoragem'],
    'bloqueio e etiquetagem de energias perigosas loto': ['bloqueio de energia', 'lockout tagout'],
    'equipamentos maquinas moveis retroescavadeira inspecao de seguranca': ['retro escavadeira', 'retro'],
    'equipamentos maquinas moveis pa carregadeira inspecao individual': ['p carregadeira', 'carregadeira de rodas', 'loader'],
    'equipamentos maquinas moveis escavadeira hidraulica inspecao de seguranca': ['escavadeira de esteira', 'escavadeira'],
    'equipamentos maquinas moveis trator agricola inspecao de seguranca': ['trator rural'],
    'espaco confinado inspecao pre entrada': ['preentrada', 'entrada espaco confinado'],
  };

  static bool matches(String name, String query) {
    final needle = normalize(query);
    if (needle.isEmpty) return true;
    final title = normalize(name);
    final terms = needle.split(' ');
    final searchText = [title, ...?_aliases[title]].join(' ');
    return terms.every(searchText.contains);
  }
}
