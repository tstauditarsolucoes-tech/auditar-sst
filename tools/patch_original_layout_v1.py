#!/usr/bin/env python3
"""Final visual patch for the original Flutter app (Web, Android, Windows).
On Web, keep field actions reachable in a collapsed card; native layout unchanged.

No checkpoint, earlier patch, workflow, business rule or CIPA file is changed.
Run only on an assembled app copy. Exact source/target hashes and unique
anchors fail closed; a completely applied patch is an explicit no-op.
"""
from pathlib import Path
import argparse
import hashlib
import sys

SCREEN = Path("lib/screens/routine_hub_screen.dart")
TEST = Path("test/auditar_routine_layout_v1_test.dart")
FIXTURE = Path(__file__).resolve().parent / "layout_v1/routine_layout_test.dart.txt"
BEFORE_SHA256 = "2d02a494e4248589630563cfbc21adecc6927a6a985bc0a45212bc52274c60c7"
AFTER_SHA256 = "b6c1fcb4f6e759aa04bbb5601e7158b2e0c118562138fdb2b5f9a7bade1e6b86"

ANCHORS = (
    (
        "import 'package:flutter/material.dart';",
        "import 'package:flutter/material.dart';\nimport 'package:flutter/foundation.dart' show kIsWeb;",
    ),
    (
        '''                child: ListView(
                  padding: const EdgeInsets.fromLTRB(14, 14, 14, 28),
                  children: [
                    const Text(
                      'Resumo do dia',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w900,
                        color: AuditarBrand.navy,
                      ),
                    ),
                    const SizedBox(height: 10),
                    _summaryCard(),
                    const SizedBox(height: 20),
                    const Text(
                      'Ferramentas',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w900,
                        color: AuditarBrand.navy,
                      ),
                    ),
                    const SizedBox(height: 10),
                    _tool(
                      'AGENDA',
                      'Agenda SST',
                      'Inspeções, reuniões, treinamentos e prazos.',
                      Icons.calendar_month_outlined,
                      AuditarBrand.navy,
                    ),
                    _tool(
                      'DDS',
                      'DDS',
                      'Histórico permanente por empresa, assinaturas e ficha em PDF.',
                      Icons.record_voice_over_outlined,
                      AuditarBrand.greenDark,
                    ),
                    _tool(
                      'APR_PT',
                      'APR / PT',
                      'Atividade, riscos, controles, responsável e validade.',
                      Icons.assignment_outlined,
                      const Color(0xFFF29D18),
                    ),
                    _tool(
                      'INCIDENTE',
                      'Acidentes e incidentes',
                      'Acidente, incidente e quase acidente com acompanhamento.',
                      Icons.health_and_safety_outlined,
                      const Color(0xFFD93025),
                    ),
                    _tool(
                      'EQUIPAMENTO',
                      'Equipamentos e máquinas',
                      'Cadastro, identificação e próxima inspeção.',
                      Icons.precision_manufacturing_outlined,
                      const Color(0xFF6A4BBC),
                    ),
                  ],
                ),
              ),
    );
  }

  Widget _summaryCard() {
''',
        '''                child: RoutineHubContent(
                  summary: summary,
                  onOpen: _open,
                ),
              ),
    );
  }
}

/// Visual content only. Data loading, permissions and navigation stay in
/// RoutineHubScreen; accepting a callback lets the layout use offline fixtures.
class RoutineHubContent extends StatelessWidget {
  final Map<String, int> summary;
  final Future<void> Function(String) onOpen;
  // Default follows the actual target; injectable for offline widget tests.
  final bool web;

  const RoutineHubContent({
    super.key,
    required this.summary,
    required this.onOpen,
    this.web = kIsWeb,
  });

  double _readableWidth(BuildContext context, double base) {
    final ratio = MediaQuery.textScalerOf(context).scale(14) / 14;
    return base * ratio.clamp(1.0, 2.5).toDouble();
  }

  @override
  Widget build(BuildContext context) {
    final agenda = _tool(
      'AGENDA',
      'Agenda SST',
      'Inspeções, reuniões, treinamentos e prazos.',
      Icons.calendar_month_outlined,
      AuditarBrand.navy,
    );
    final dds = _tool(
      'DDS',
      'DDS',
      'Histórico permanente por empresa, assinaturas e ficha em PDF.',
      Icons.record_voice_over_outlined,
      AuditarBrand.greenDark,
    );
    final aprPt = _tool(
      'APR_PT',
      'APR / PT',
      'Atividade, riscos, controles, responsável e validade.',
      Icons.assignment_outlined,
      const Color(0xFFF29D18),
    );
    final incident = _tool(
      'INCIDENTE',
      'Acidentes e incidentes',
      'Acidente, incidente e quase acidente com acompanhamento.',
      Icons.health_and_safety_outlined,
      const Color(0xFFD93025),
    );
    final equipment = _tool(
      'EQUIPAMENTO',
      'Equipamentos e máquinas',
      'Cadastro, identificação e próxima inspeção.',
      Icons.precision_manufacturing_outlined,
      const Color(0xFF6A4BBC),
    );
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 28),
      children: [
        Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1120),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Resumo do dia',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w900,
                    color: AuditarBrand.navy,
                  ),
                ),
                const SizedBox(height: 10),
                _summaryCard(context),
                const SizedBox(height: 20),
                const Text(
                  'Ferramentas',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w900,
                    color: AuditarBrand.navy,
                  ),
                ),
                const SizedBox(height: 10),
                ResponsiveWrap(
                  minItemWidth: _readableWidth(context, 320),
                  maxColumns: 3,
                  spacing: 12,
                  runSpacing: 12,
                  children: web
                      ? [agenda, incident]
                      : [agenda, dds, aprPt, incident, equipment],
                ),
                if (web) ...[
                  const SizedBox(height: 16),
                  Card(
                    margin: EdgeInsets.zero,
                    child: ExpansionTile(
                      key: const PageStorageKey('routine-field-tools'),
                      initiallyExpanded: false,
                      leading: const Icon(Icons.phone_android_rounded, color: AuditarBrand.neutral),
                      title: const Text('Ferramentas de campo', style: TextStyle(fontWeight: FontWeight.w800)),
                      subtitle: const Text('Em campo, use o app Android'),
                      childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                      children: [
                        ResponsiveWrap(
                          minItemWidth: _readableWidth(context, 320),
                          maxColumns: 3,
                          spacing: 12,
                          runSpacing: 12,
                          children: [dds, aprPt, equipment],
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _summaryCard(BuildContext context) {
''',
    ),
    (
        '''      minItemWidth: 155,
      maxColumns: 2,''',
        '''      minItemWidth: _readableWidth(context, 174),
      maxColumns: 4,
      spacing: 10,
      runSpacing: 10,''',
    ),
    (
        '''              constraints: const BoxConstraints(minHeight: 72),''',
        '''              constraints: const BoxConstraints(minHeight: 84),''',
    ),
    (
        '''                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w600,
                                height: 1.15,''',
        '''                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                height: 1.3,''',
    ),
    (
        '''  Widget _tool(
    String type,
    String title,
    String subtitle,
    IconData icon,
    Color color,
  ) => Padding(
    padding: const EdgeInsets.only(bottom: 9),
    child: Card(
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
        leading: Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: color.withValues(alpha: .10),
            borderRadius: BorderRadius.circular(13),
          ),
          child: Icon(icon, color: color),
        ),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
        subtitle: Text(subtitle, style: const TextStyle(fontSize: 11.5)),
        trailing: const Icon(Icons.chevron_right_rounded),
        onTap: () => _open(type),
      ),
    ),
  );
}
''',
        '''  Widget _tool(
    String type,
    String title,
    String subtitle,
    IconData icon,
    Color color,
  ) => Card(
    margin: EdgeInsets.zero,
    child: ListTile(
      key: ValueKey('routine-tool-$type'),
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      minVerticalPadding: 10,
      leading: Container(
        width: 44,
        height: 44,
        decoration: BoxDecoration(
          color: color.withValues(alpha: .10),
          borderRadius: BorderRadius.circular(13),
        ),
        child: Icon(icon, color: color),
      ),
      title: Text(
        title,
        style: const TextStyle(fontWeight: FontWeight.w800),
      ),
      subtitle: Text(
        subtitle,
        style: const TextStyle(fontSize: 13, height: 1.3),
      ),
      trailing: const Icon(Icons.chevron_right_rounded, size: 20),
      onTap: () => onOpen(type),
    ),
  );
}
''',
    ),
)

def digest(text):
    return hashlib.sha256(text.encode("utf-8")).hexdigest()


def patch(root):
    screen, test = root / SCREEN, root / TEST
    if not screen.is_file() or not test.parent.is_dir():
        raise ValueError("assembled app or test directory missing")
    source = screen.read_text(encoding="utf-8")
    test_source = FIXTURE.read_bytes()
    state = digest(source)
    if state == AFTER_SHA256:
        if not test.is_file() or test.read_bytes() != test_source:
            raise ValueError("partial or altered layout installation")
        return "already applied; no changes"
    if state != BEFORE_SHA256:
        raise ValueError("unexpected original routine screen; no change")
    if test.exists():
        raise ValueError("unexpected existing layout test; no change")
    updated = source
    for before, after in ANCHORS:
        count = updated.count(before)
        if count != 1:
            raise ValueError(f"unexpected anchor count {count}: {before[:75]!r}")
        updated = updated.replace(before, after, 1)
    if digest(updated) != AFTER_SHA256:
        raise ValueError("unexpected patch result; no change")
    # Validate every input and result before writing either file.
    screen.write_bytes(updated.encode("utf-8"))
    test.write_bytes(test_source)
    return "routine navigation refined; widget test installed"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("app_root", type=Path)
    args = parser.parse_args()
    try:
        print(patch(args.app_root))
    except (OSError, UnicodeError, ValueError) as exc:
        print(f"layout patch refused: {exc}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
