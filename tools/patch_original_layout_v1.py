#!/usr/bin/env python3
"""Final visual-only patch for the original Flutter app (Web, Android, Windows).

No checkpoint, earlier patch, workflow, business rule or CIPA file is changed.
Run only on an assembled app copy. Exact source/target hashes and unique
anchors fail closed; a completely applied patch is an explicit no-op.
"""
from pathlib import Path
import argparse
import hashlib
import sys

from layout_v1.form_layout_anchors import FORM_SPECS

SCREEN = Path("lib/screens/routine_hub_screen.dart")
TEST = Path("test/auditar_routine_layout_v1_test.dart")
FIXTURE = Path(__file__).resolve().parent / "layout_v1/routine_layout_test.dart.txt"
BEFORE_SHA256 = "2d02a494e4248589630563cfbc21adecc6927a6a985bc0a45212bc52274c60c7"
AFTER_SHA256 = "1a001bc25d25d30ddd8f2d5492978b56f0895db5d05854d0007323a668646c11"

ANCHORS = (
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

  const RoutineHubContent({
    super.key,
    required this.summary,
    required this.onOpen,
  });

  double _readableWidth(BuildContext context, double base) {
    final ratio = MediaQuery.textScalerOf(context).scale(14) / 14;
    return base * ratio.clamp(1.0, 2.5).toDouble();
  }

  @override
  Widget build(BuildContext context) {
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
                  children: [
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


def prepare_screen(root, screen_rel, test_rel, fixture, before_sha, after_sha, anchors):
    screen, test = root / screen_rel, root / test_rel
    if not screen.is_file() or not test.parent.is_dir():
        raise ValueError(f"assembled app or test directory missing: {screen_rel}")
    source = screen.read_text(encoding="utf-8")
    test_source = fixture.read_bytes()
    state = digest(source)
    if state == after_sha:
        if not test.is_file() or test.read_bytes() != test_source:
            raise ValueError(f"partial or altered layout installation: {screen_rel}")
        return "after", ()
    if state != before_sha:
        raise ValueError(f"unexpected original screen; no change: {screen_rel}")
    if test.exists():
        raise ValueError(f"unexpected existing layout test; no change: {test_rel}")
    updated = source
    for before, after in anchors:
        count = updated.count(before)
        if count != 1:
            raise ValueError(f"unexpected anchor count {count}: {screen_rel} {before[:75]!r}")
        updated = updated.replace(before, after, 1)
    if digest(updated) != after_sha:
        raise ValueError(f"unexpected patch result; no change: {screen_rel}")
    return "before", ((screen, updated.encode("utf-8")), (test, test_source))


def patch(root):
    specs = [(SCREEN, TEST, FIXTURE, BEFORE_SHA256, AFTER_SHA256, ANCHORS)]
    for screen, test, fixture, before, after, anchors in FORM_SPECS:
        specs.append((Path(screen), Path(test), FIXTURE.parent / fixture, before, after, anchors))
    # Validate all three screens and tests before touching any file. Accept only
    # a clean checkpoint, a complete prior delivery (routine only), or a
    # complete current delivery. Any other mixture indicates a partial patch.
    plans = [prepare_screen(root, *spec) for spec in specs]
    states = tuple(state for state, _ in plans)
    if states == ("after", "after", "after"):
        return "already applied; no changes"
    if states not in (("before", "before", "before"), ("after", "before", "before")):
        raise ValueError(f"incomplete layout delivery: {states}; no change")
    for _, writes in plans:
        for path, data in writes:
            path.write_bytes(data)
    return "routine and form navigation refined; widget tests installed"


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
