#!/usr/bin/env python3
"""Field tools less prominent on the Web (Fly homologation, 20261229).

Web chain only. The owner's decision: field functions (new inspection, quick
visit, express round, extinguishers) stay available on the Web, but out of the
way: they leave the first screens and the quick-access lists and live in a
collapsed "Ferramentas de campo" card at the end of the home and company pages.
In the field, the Android app is the place for them. Android and Windows are
unchanged (every change is behind kIsWeb). Every anchor must match once.
"""
import sys
from pathlib import Path


def _read(path: Path):
    raw = path.read_bytes().decode('utf-8')
    crlf = '\r\n' in raw
    return (raw.replace('\r\n', '\n') if crlf else raw), crlf


def replace(path: Path, old: str, new: str, count: int = 1) -> None:
    # Keep each file's own line endings (some original files use CRLF).
    text, crlf = _read(path)
    found = text.count(old)
    if found != count:
        raise SystemExit(f'{path}: expected {count} anchor(s), found {found}: {old[:80]!r}')
    text = text.replace(old, new)
    path.write_bytes((text.replace('\n', '\r\n') if crlf else text).encode('utf-8'))


HOME_TILE = '''
  // Web (20261229): field tools stay available but out of the way; in the field,
  // the Android app is the place for them.
  Widget _webFieldToolsTile() {
    return Card(
      margin: EdgeInsets.zero,
      child: ExpansionTile(
        leading: const Icon(Icons.phone_android_rounded, color: AuditarBrand.neutral),
        title: const Text('Ferramentas de campo', style: TextStyle(fontWeight: FontWeight.w800)),
        subtitle: const Text('Vistoria, ronda e visita rápida. Em campo, use o app Android.'),
        childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
        children: [
          _newInspectionButton(),
          const SizedBox(height: 8),
          _expressRoundButton(),
          const SizedBox(height: 8),
          _fieldQuickButton(),
        ],
      ),
    );
  }

  Widget _companyResourcesCard() {'''

COMPANY_CARD = '''  // Web (20261229): field tools stay available but out of the way; in the field,
  // the Android app is the place for them.
  Widget _webFieldToolsCard() {
    return Card(
      margin: EdgeInsets.zero,
      child: ExpansionTile(
        leading: const Icon(Icons.phone_android_rounded, color: AuditarBrand.neutral),
        title: const Text('Ferramentas de campo', style: TextStyle(fontWeight: FontWeight.w800)),
        subtitle: const Text('Vistoria, visita, ronda e extintores. Em campo, use o app Android.'),
        childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
        children: [
          _shortcut(
            icon: Icons.add_task_rounded,
            title: 'Nova vistoria',
            subtitle: 'Iniciar já vinculada a esta empresa',
            onTap: () => _open(NewInspectionScreen(initialCompany: widget.company)),
          ),
          const SizedBox(height: 8),
          _shortcut(
            icon: Icons.add_location_alt_outlined,
            title: 'Visita nesta empresa',
            subtitle: 'Iniciar uma visita rápida vinculada a esta empresa',
            onTap: () => _open(QuickVisitScreen(initialCompany: widget.company)),
          ),
          const SizedBox(height: 8),
          _shortcut(
            icon: Icons.directions_walk_rounded,
            title: 'Ronda',
            subtitle: 'Registrar várias ocorrências rapidamente durante a ronda',
            onTap: () => _open(ExpressRoundScreen(company: widget.company)),
          ),
          const SizedBox(height: 8),
          _shortcut(
            icon: Icons.fire_extinguisher_rounded,
            title: 'Extintores',
            subtitle: 'Cadastro, validade, vistoria e responsabilidade',
            onTap: () => _open(ExtinguishersScreen(company: widget.company)),
          ),
        ],
      ),
    );
  }

  Widget _companyQuickActions() {'''


def main(root: Path) -> None:
    lib = root / 'lib' / 'screens'
    home = lib / 'home_screen.dart'
    if '_webFieldToolsTile' in _read(home)[0]:
        raise SystemExit(f'{home}: already patched')
    # Quick visit leaves the module lists on the Web (it stays in the field card).
    replace(home, "    _ModuleData(\n      title: 'Vistoria rápida',\n",
            "    if (!sstWebFoundation.kIsWeb)\n    _ModuleData(\n      title: 'Vistoria rápida',\n")
    # Phone and narrow layout: the three field buttons leave the top.
    replace(home, "          _newInspectionButton(),\n          const SizedBox(height: 8),\n          _expressRoundButton(),\n"
                  "          const SizedBox(height: 8),\n          _fieldQuickButton(),\n",
            "          if (!sstWebFoundation.kIsWeb) ...[\n            _newInspectionButton(),\n            const SizedBox(height: 8),\n"
            "            _expressRoundButton(),\n            const SizedBox(height: 8),\n            _fieldQuickButton(),\n          ],\n")
    # Computer layout: the side menu keeps only the multi-company management button.
    replace(home, "              Padding(\n                padding: const EdgeInsets.symmetric(horizontal: 12),\n"
                  "                child: SizedBox(\n                  width: double.infinity,\n                  child: OutlinedButton.icon(\n"
                  "                    onPressed: () => _open(const NewInspectionScreen()),\n",
            "              if (!sstWebFoundation.kIsWeb)\n              Padding(\n                padding: const EdgeInsets.symmetric(horizontal: 12),\n"
            "                child: SizedBox(\n                  width: double.infinity,\n                  child: OutlinedButton.icon(\n"
            "                    onPressed: () => _open(const NewInspectionScreen()),\n")
    # Both layouts: the collapsed field card closes the page.
    replace(home, "          _companyResourcesCard(),\n          const SizedBox(height: 18),\n",
            "          _companyResourcesCard(),\n"
            "          if (sstWebFoundation.kIsWeb) ...[const SizedBox(height: 12), _webFieldToolsTile()],\n"
            "          const SizedBox(height: 18),\n")
    replace(home, "                _companyResourcesCard(),\n                const SizedBox(height: 20),\n",
            "                _companyResourcesCard(),\n"
            "                if (sstWebFoundation.kIsWeb) ...[const SizedBox(height: 12), _webFieldToolsTile()],\n"
            "                const SizedBox(height: 20),\n")
    replace(home, "\n  Widget _companyResourcesCard() {", HOME_TILE)

    company = lib / 'company_detail_screen.dart'
    replace(company, "import 'package:flutter/material.dart';\n",
            "import 'package:flutter/material.dart';\nimport 'package:flutter/foundation.dart' as sstWebFieldTools;\n")
    replace(company, "            IconButton(\n              tooltip: 'Iniciar visita nesta empresa',\n",
            "            if (!sstWebFieldTools.kIsWeb)\n            IconButton(\n              tooltip: 'Iniciar visita nesta empresa',\n")
    replace(company, "        _shortcut(\n          icon: Icons.add_task_rounded,\n          title: 'Nova vistoria',\n",
            "        if (!sstWebFieldTools.kIsWeb)\n        _shortcut(\n          icon: Icons.add_task_rounded,\n          title: 'Nova vistoria',\n")
    ronda = ("          _shortcut(\n            icon: Icons.directions_walk_rounded,\n            title: 'Ronda',\n            subtitle:\n"
             "                'Registrar várias ocorrências rapidamente durante a ronda',\n"
             "            onTap: () => _open(ExpressRoundScreen(company: widget.company)),\n          ),\n          const SizedBox(height: 10),\n")
    replace(company, ronda, "          if (!sstWebFieldTools.kIsWeb) ...[\n" + ronda + "          ],\n")
    equipment = ("          const Text(\n            'Equipamentos de emergência',\n            style: TextStyle(\n              fontSize: 16,\n"
                 "              fontWeight: FontWeight.w800,\n              color: AuditarBrand.navy,\n            ),\n          ),\n"
                 "          const SizedBox(height: 8),\n          _shortcut(\n            icon: Icons.fire_extinguisher_rounded,\n"
                 "            title: 'Extintores',\n            subtitle: 'Cadastro, validade, vistoria e responsabilidade',\n"
                 "            onTap: () => _open(ExtinguishersScreen(company: widget.company)),\n          ),\n          const SizedBox(height: 14),\n")
    replace(company, equipment, "          if (!sstWebFieldTools.kIsWeb) ...[\n" + equipment + "          ],\n")
    replace(company, "          else\n            ...sectorPerformance.map(_sectorCard),\n        ],\n",
            "          else\n            ...sectorPerformance.map(_sectorCard),\n"
            "          if (sstWebFieldTools.kIsWeb) ...[const SizedBox(height: 16), _webFieldToolsCard()],\n        ],\n")
    replace(company, "  Widget _companyQuickActions() {", COMPANY_CARD)


if __name__ == '__main__':
    if len(sys.argv) != 2:
        raise SystemExit('usage: patch_web_field_tools_v1.py APP_ROOT')
    main(Path(sys.argv[1]))
