import 'package:flutter/material.dart';

import '../../../core/presentation/design.dart';
import '../../../core/presentation/strings.dart';
import 'note_reader.dart';

class NoteFormulaDialog extends StatefulWidget {
  const NoteFormulaDialog({super.key});

  @override
  State<NoteFormulaDialog> createState() => _NoteFormulaDialogState();
}

class _NoteFormulaDialogState extends State<NoteFormulaDialog> {
  static const _templates = {
    'Fracción': r'\frac{a}{b}',
    'Raíz': r'\sqrt{x}',
    'Potencia': r'x^{2}',
  };

  final _input = TextEditingController();

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  void _useTemplate(String template) {
    final text = _input.text;
    final selection = _input.selection;
    final start = selection.isValid ? selection.start : text.length;
    final end = selection.isValid ? selection.end : text.length;
    setState(() {
      _input.value = TextEditingValue(
        text: text.replaceRange(start, end, template),
        selection: TextSelection(
          baseOffset: start,
          extentOffset: start + template.length,
        ),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final input = _input.text.trim();
    final preview = noteMathPattern.hasMatch(input)
        ? input
        : r'\[' + input + r'\]';
    return AlertDialog(
      scrollable: true,
      title: Text(tr(context, 'Fórmula')),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              for (final entry in _templates.entries)
                ActionChip(
                  label: Text(tr(context, entry.key)),
                  onPressed: () => _useTemplate(entry.value),
                ),
            ],
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _input,
            onChanged: (_) => setState(() {}),
            autofocus: true,
            minLines: 1,
            maxLines: 4,
            decoration: InputDecoration(
              hintText: _templates['Fracción'],
              helperText: tr(
                context,
                'La fórmula se verá renderizada al guardar el apunte.',
              ),
              helperMaxLines: 3,
            ),
          ),
          if (input.isNotEmpty) ...[
            const SizedBox(height: 12),
            Surface(
              child: NoteMathText(
                preview,
                style: Theme.of(context).textTheme.bodyMedium!
                    .copyWith(fontSize: 22),
              ),
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(tr(context, 'Cancelar')),
        ),
        FilledButton(
          onPressed: input.isEmpty ? null : () => Navigator.pop(context, input),
          child: Text(tr(context, 'Insertar')),
        ),
      ],
    );
  }
}
