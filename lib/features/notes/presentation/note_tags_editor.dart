import 'package:flutter/material.dart';

import '../../../core/presentation/strings.dart';
import '../domain/note_tags.dart';

class NoteTagsEditor extends StatelessWidget {
  const NoteTagsEditor({
    super.key,
    required this.tags,
    required this.onChanged,
  });

  final List<String> tags;
  final ValueChanged<List<String>>? onChanged;

  Future<void> _addTag(BuildContext context) async {
    final tag = await showDialog<String>(
      context: context,
      builder: (_) => _AddTagDialog(tags: tags),
    );
    if (tag != null && context.mounted) onChanged?.call([...tags, tag]);
  }

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 6,
    runSpacing: 4,
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [
      for (var i = 0; i < tags.length; i++)
        InputChip(
          label: Text('#${tags[i]}'),
          deleteButtonTooltipMessage: tr(context, 'Quitar etiqueta'),
          onDeleted: onChanged == null
              ? null
              : () => onChanged!([...tags]..removeAt(i)),
        ),
      ActionChip(
        avatar: const Icon(Icons.add, size: 16),
        label: Text(tr(context, 'Añadir etiqueta')),
        onPressed: onChanged == null ? null : () => _addTag(context),
      ),
    ],
  );
}

class _AddTagDialog extends StatelessWidget {
  _AddTagDialog({required this.tags});

  final List<String> tags;
  final _form = GlobalKey<FormState>();
  void _submit() {
    final form = _form.currentState!;
    if (form.validate()) form.save();
  }

  String? _validate(BuildContext context, String? input) {
    final key = NoteTags.key(input ?? '');
    if (key.isEmpty) return tr(context, 'Escribe el nombre de la etiqueta.');
    if (tags.any((tag) => NoteTags.key(tag) == key)) {
      return tr(context, 'Esa etiqueta ya está en el apunte.');
    }
    return null;
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: Text(tr(context, 'Añadir etiqueta')),
    content: Form(
      key: _form,
      child: TextFormField(
        autofocus: true,
        maxLength: 40,
        textInputAction: TextInputAction.done,
        decoration: InputDecoration(
          labelText: tr(context, 'Etiqueta'),
          hintText: tr(context, '#examen'),
          errorMaxLines: 2,
        ),
        onSaved: (text) => Navigator.pop(context, NoteTags.clean(text ?? '')),
        validator: (text) => _validate(context, text),
        onFieldSubmitted: (_) => _submit(),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(tr(context, 'Cancelar')),
      ),
      FilledButton(onPressed: _submit, child: Text(tr(context, 'Añadir'))),
    ],
  );
}
