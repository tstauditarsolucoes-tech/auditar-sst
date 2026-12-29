"""Exact original anchors for the two form layouts, delivery 03.

Consumed exclusively by tools/patch_original_layout_v1.py after earlier patches.
"""
FORM_SPECS = (
    (
        'lib/screens/create_action_screen.dart',
        'test/auditar_action_layout_v1_test.dart',
        'action_layout_test.dart.txt',
        'f0164c1e8d8128df4506ebc2eff10b3c5cd9d54945b33de46168a4660f1a7e6e',
        '4ae2fbd131225b002b0b58ef19acb2207710da72477bf73a0fded84dafecad1d',
        (
            (
                r'''import '../models.dart';''',
                r'''import '../models.dart';
import '../widgets/responsive_wrap.dart';''',
            ),
            (
                r'''      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: ListTile(
              leading: const Icon(Icons.warning_amber_rounded),
              title: Text(
                nc!.code,
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              subtitle: Text(nc!.description),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: actionController,
            maxLines: 3,
            decoration: const InputDecoration(labelText: 'Ação corretiva *'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: locationController,
            maxLines: 2,
            decoration: const InputDecoration(
              labelText: 'Local exato / ponto de referência',
              hintText: 'Ex.: Forno 2 • ao lado do painel elétrico',
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: responsibleController,
            decoration: const InputDecoration(
              labelText: 'Responsável pela ação',
            ),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            isExpanded: true,
            value: priority,
            decoration: const InputDecoration(labelText: 'Prioridade'),
            items: const [
              DropdownMenuItem(value: 'Baixa', child: Text('Baixa')),
              DropdownMenuItem(value: 'Média', child: Text('Média')),
              DropdownMenuItem(value: 'Alta', child: Text('Alta')),
              DropdownMenuItem(value: 'Crítica', child: Text('Crítica')),
            ],
            onChanged: (value) {
              if (value != null) setState(() => priority = value);
            },
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: _pickDate,
            icon: const Icon(Icons.calendar_month),
            label: Text(dueLabel),
          ),
          const SizedBox(height: 20),
          FilledButton.icon(
            onPressed: saving ? null : _save,
            icon: const Icon(Icons.add_task),
            label: Padding(
              padding: const EdgeInsets.symmetric(vertical: 14),
              child: Text(saving ? 'Salvando...' : 'Criar plano de ação'),
            ),
          ),
        ],
      ),
    );
  }
}
''',
                r'''      body: CreateActionFormContent(
        code: nc!.code,
        description: nc!.description,
        actionController: actionController,
        locationController: locationController,
        responsibleController: responsibleController,
        priority: priority,
        dueLabel: dueLabel,
        saving: saving,
        onPriorityChanged: (value) {
          if (value != null) setState(() => priority = value);
        },
        onPickDate: _pickDate,
        onSave: _save,
      ),
    );
  }
}

/// Presentation only; the parent still loads, validates and saves the action.
class CreateActionFormContent extends StatelessWidget {
  final String code;
  final String description;
  final TextEditingController actionController;
  final TextEditingController locationController;
  final TextEditingController responsibleController;
  final String priority;
  final String dueLabel;
  final bool saving;
  final ValueChanged<String?> onPriorityChanged;
  final VoidCallback onPickDate;
  final VoidCallback onSave;

  const CreateActionFormContent({
    super.key,
    required this.code,
    required this.description,
    required this.actionController,
    required this.locationController,
    required this.responsibleController,
    required this.priority,
    required this.dueLabel,
    required this.saving,
    required this.onPriorityChanged,
    required this.onPickDate,
    required this.onSave,
  });

  @override
  Widget build(BuildContext context) {
    final ratio = MediaQuery.textScalerOf(context).scale(14) / 14;
    final fieldWidth = 260 * ratio.clamp(1.0, 2.5).toDouble();
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Card(
                  margin: EdgeInsets.zero,
                  child: ListTile(
                    leading: const Icon(Icons.warning_amber_rounded),
                    title: Text(
                      code,
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    subtitle: Text(description),
                  ),
                ),
                const SizedBox(height: 12),
                Card(
                  margin: EdgeInsets.zero,
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        TextField(
                          key: const ValueKey('action-corrective'),
                          controller: actionController,
                          maxLines: 3,
                          decoration: const InputDecoration(labelText: 'Ação corretiva *'),
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          key: const ValueKey('action-location'),
                          controller: locationController,
                          maxLines: 2,
                          decoration: const InputDecoration(
                            labelText: 'Local exato / ponto de referência',
                            hintText: 'Ex.: Forno 2 • ao lado do painel elétrico',
                          ),
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          key: const ValueKey('action-responsible'),
                          controller: responsibleController,
                          decoration: const InputDecoration(
                            labelText: 'Responsável pela ação',
                          ),
                        ),
                        const SizedBox(height: 12),
                        ResponsiveWrap(
                          minItemWidth: fieldWidth,
                          maxColumns: 2,
                          spacing: 12,
                          runSpacing: 12,
                          children: [
                            DropdownButtonFormField<String>(
                              key: const ValueKey('action-priority'),
                              isExpanded: true,
                              value: priority,
                              decoration: const InputDecoration(labelText: 'Prioridade'),
                              items: const [
                                DropdownMenuItem(value: 'Baixa', child: Text('Baixa')),
                                DropdownMenuItem(value: 'Média', child: Text('Média')),
                                DropdownMenuItem(value: 'Alta', child: Text('Alta')),
                                DropdownMenuItem(value: 'Crítica', child: Text('Crítica')),
                              ],
                              onChanged: onPriorityChanged,
                            ),
                            ConstrainedBox(
                              constraints: const BoxConstraints(minHeight: 56),
                              child: OutlinedButton.icon(
                                key: const ValueKey('action-date'),
                                onPressed: onPickDate,
                                icon: const Icon(Icons.calendar_month),
                                label: Text(dueLabel),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                FilledButton.icon(
                  key: const ValueKey('action-save'),
                  onPressed: saving ? null : onSave,
                  icon: const Icon(Icons.add_task),
                  label: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    child: Text(saving ? 'Salvando...' : 'Criar plano de ação'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
''',
            ),
        ),
    ),
    (
        'lib/screens/checklist_items_screen.dart',
        'test/auditar_checklist_form_layout_v1_test.dart',
        'checklist_form_layout_test.dart.txt',
        '6cf5c64d940cedbad5355b87236a3ca24e9728d9d25662a54a3afe44a1eb2583',
        '95da69ee6ef6b74223a97d746c2f3217f15844b16c576433b37ada0e6aadbe61',
        (
            (
                r'''import '../models.dart';''',
                r'''import '../models.dart';
import '../widgets/responsive_wrap.dart';''',
            ),
            (
                r'''                  content: SingleChildScrollView(
                    child: Column(
                      children: [
                        TextField(
                          controller: question,
                          autofocus: item == null,
                          maxLines: 4,
                          decoration: const InputDecoration(
                            labelText: 'Pergunta do checklist *',
                            hintText:
                                'Ex.: A proteção da máquina está instalada e em boas condições?',
                          ),
                        ),
                        const SizedBox(height: 10),
                        TextField(
                          controller: category,
                          decoration: const InputDecoration(
                            labelText: 'Categoria',
                            hintText: 'Ex.: Máquinas, EPI, Organização...',
                          ),
                        ),
                        const SizedBox(height: 10),
                        TextField(
                          controller: reference,
                          decoration: const InputDecoration(
                            labelText: 'NR / Referência',
                            hintText: 'Ex.: NR-12',
                          ),
                        ),
                        const SizedBox(height: 10),
                        DropdownButtonFormField<String>(
                          isExpanded: true,
                          value: priority,
                          decoration: const InputDecoration(
                            labelText: 'Prioridade padrão',
                          ),
                          items: const [
                            DropdownMenuItem(
                              value: 'Baixa',
                              child: Text('Baixa'),
                            ),
                            DropdownMenuItem(
                              value: 'Média',
                              child: Text('Média'),
                            ),
                            DropdownMenuItem(
                              value: 'Alta',
                              child: Text('Alta'),
                            ),
                            DropdownMenuItem(
                              value: 'Crítica',
                              child: Text('Crítica'),
                            ),
                          ],
                          onChanged: (value) {
                            setDialogState(() => priority = value ?? 'Média');
                          },
                        ),
                        const SizedBox(height: 8),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('Pergunta ativa'),
                          subtitle: const Text(
                            'Desative para esconder a pergunta sem excluí-la.',
                          ),
                          value: active,
                          onChanged: (value) {
                            setDialogState(() => active = value);
                          },
                        ),
                      ],
                    ),
                  ),
''',
                r'''                  insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
                  contentPadding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
                  content: SingleChildScrollView(
                    child: SizedBox(
                      width: 540,
                      child: ChecklistQuestionFormContent(
                        question: question,
                        category: category,
                        reference: reference,
                        priority: priority,
                        autofocus: item == null,
                        active: active,
                        onPriorityChanged: (value) {
                          setDialogState(() => priority = value ?? 'Média');
                        },
                        onActiveChanged: (value) {
                          setDialogState(() => active = value);
                        },
                      ),
                    ),
                  ),
''',
            ),
            (
                r'''                  content: SingleChildScrollView(
                    child: Column(
                      children: [
                        TextField(
                          controller: questions,
                          autofocus: true,
                          minLines: 6,
                          maxLines: 12,
                          decoration: const InputDecoration(
                            labelText: 'Uma pergunta por linha *',
                            hintText:
                                'A área está organizada?\nOs EPIs estão sendo utilizados?\nAs proteções das máquinas estão instaladas?',
                            alignLabelWithHint: true,
                          ),
                        ),
                        const SizedBox(height: 10),
                        TextField(
                          controller: category,
                          decoration: const InputDecoration(
                            labelText: 'Categoria para essas perguntas',
                          ),
                        ),
                        const SizedBox(height: 10),
                        TextField(
                          controller: reference,
                          decoration: const InputDecoration(
                            labelText: 'NR / Referência',
                          ),
                        ),
                        const SizedBox(height: 10),
                        DropdownButtonFormField<String>(
                          isExpanded: true,
                          value: priority,
                          decoration: const InputDecoration(
                            labelText: 'Prioridade padrão',
                          ),
                          items: const [
                            DropdownMenuItem(
                              value: 'Baixa',
                              child: Text('Baixa'),
                            ),
                            DropdownMenuItem(
                              value: 'Média',
                              child: Text('Média'),
                            ),
                            DropdownMenuItem(
                              value: 'Alta',
                              child: Text('Alta'),
                            ),
                            DropdownMenuItem(
                              value: 'Crítica',
                              child: Text('Crítica'),
                            ),
                          ],
                          onChanged: (value) {
                            setDialogState(() => priority = value ?? 'Média');
                          },
                        ),
                      ],
                    ),
                  ),
''',
                r'''                  insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
                  contentPadding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
                  content: SingleChildScrollView(
                    child: SizedBox(
                      width: 540,
                      child: ChecklistQuestionFormContent(
                        question: questions,
                        category: category,
                        reference: reference,
                        priority: priority,
                        autofocus: true,
                        bulk: true,
                        onPriorityChanged: (value) {
                          setDialogState(() => priority = value ?? 'Média');
                        },
                      ),
                    ),
                  ),
''',
            ),
            (
                r'''
  }
}
''',
                r'''
  }
}

/// Reusable presentation for the existing single and bulk question dialogs.
class ChecklistQuestionFormContent extends StatelessWidget {
  final TextEditingController question;
  final TextEditingController category;
  final TextEditingController reference;
  final String priority;
  final bool autofocus;
  final bool bulk;
  final bool active;
  final ValueChanged<String?> onPriorityChanged;
  final ValueChanged<bool>? onActiveChanged;

  const ChecklistQuestionFormContent({
    super.key,
    required this.question,
    required this.category,
    required this.reference,
    required this.priority,
    required this.autofocus,
    this.bulk = false,
    this.active = true,
    required this.onPriorityChanged,
    this.onActiveChanged,
  }) : assert(bulk || onActiveChanged != null);

  @override
  Widget build(BuildContext context) {
    final ratio = MediaQuery.textScalerOf(context).scale(14) / 14;
    final fieldWidth = 240 * ratio.clamp(1.0, 2.5).toDouble();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (bulk)
          TextField(
            key: const ValueKey('checklist-questions'),
            controller: question,
            autofocus: autofocus,
            minLines: 6,
            maxLines: 12,
            decoration: const InputDecoration(
              labelText: 'Uma pergunta por linha *',
              hintText:
                  'A área está organizada?\nOs EPIs estão sendo utilizados?\nAs proteções das máquinas estão instaladas?',
              alignLabelWithHint: true,
            ),
          )
        else
          TextField(
            key: const ValueKey('checklist-question'),
            controller: question,
            autofocus: autofocus,
            maxLines: 4,
            decoration: const InputDecoration(
              labelText: 'Pergunta do checklist *',
              hintText: 'Ex.: A proteção da máquina está instalada e em boas condições?',
            ),
          ),
        const SizedBox(height: 12),
        ResponsiveWrap(
          minItemWidth: fieldWidth,
          maxColumns: 2,
          spacing: 12,
          runSpacing: 12,
          children: [
            TextField(
              key: const ValueKey('checklist-category'),
              controller: category,
              decoration: bulk
                  ? const InputDecoration(labelText: 'Categoria para essas perguntas')
                  : const InputDecoration(
                    labelText: 'Categoria',
                    hintText: 'Ex.: Máquinas, EPI, Organização...',
                  ),
            ),
            TextField(
              key: const ValueKey('checklist-reference'),
              controller: reference,
              decoration: bulk
                  ? const InputDecoration(labelText: 'NR / Referência')
                  : const InputDecoration(
                    labelText: 'NR / Referência',
                    hintText: 'Ex.: NR-12',
                  ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
          key: const ValueKey('checklist-priority'),
          isExpanded: true,
          value: priority,
          decoration: const InputDecoration(labelText: 'Prioridade padrão'),
          items: const [
            DropdownMenuItem(value: 'Baixa', child: Text('Baixa')),
            DropdownMenuItem(value: 'Média', child: Text('Média')),
            DropdownMenuItem(value: 'Alta', child: Text('Alta')),
            DropdownMenuItem(value: 'Crítica', child: Text('Crítica')),
          ],
          onChanged: onPriorityChanged,
        ),
        if (!bulk) ...[
          const SizedBox(height: 8),
          SwitchListTile(
            key: const ValueKey('checklist-active'),
            contentPadding: EdgeInsets.zero,
            title: const Text('Pergunta ativa'),
            subtitle: const Text('Desative para esconder a pergunta sem excluí-la.'),
            value: active,
            onChanged: onActiveChanged,
          ),
        ],
      ],
    );
  }
}
''',
            ),
        ),
    ),
)
