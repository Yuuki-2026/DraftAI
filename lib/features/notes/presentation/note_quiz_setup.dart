import 'package:flutter/material.dart';

import '../../../core/presentation/design.dart';
import '../../../core/presentation/strings.dart';
import '../domain/entities.dart';
import '../domain/note_document.dart';
import '../domain/note_sections.dart';
import '../domain/ports.dart';

typedef NoteQuizSetup = ({
  String text,
  AiQuizDifficulty difficulty,
  int questionCount,
});

Future<NoteQuizSetup?> showNoteQuizSetup(BuildContext context, Note note) =>
    showDialog<NoteQuizSetup>(
      context: context,
      builder: (_) => _QuizSetupDialog(note: note),
    );

enum _Scope {
  all('Todo el apunte'),
  topics('Seleccionar temas'),
  dates('Seleccionar fechas');

  const _Scope(this.label);
  final String label;
}

class _QuizSetupDialog extends StatefulWidget {
  final Note note;
  const _QuizSetupDialog({required this.note});

  @override
  State<_QuizSetupDialog> createState() => _QuizSetupDialogState();
}

class _QuizSetupDialogState extends State<_QuizSetupDialog> {
  var _scope = _Scope.all;
  var _difficulty = AiQuizDifficulty.intermediate;
  final _count = TextEditingController(
    text: '${AiQuizDifficulty.intermediate.suggestedCount}',
  );
  bool _customCount = false;
  final _topics = <String>{};
  late final _sections = NoteSections.read(widget.note)
      .where((section) => section.text.trim().isNotEmpty)
      .toList(growable: false);
  DateTime? _from, _until;
  String? _error;

  @override
  void dispose() {
    _count.dispose();
    super.dispose();
  }

  String _wholeText() {
    final stored = widget.note.plainText.trim();
    if (stored.isNotEmpty) return stored;
    return NoteDocument.delta(widget.note)
        .map((operation) => operation['insert'])
        .whereType<String>()
        .join();
  }

  void _submit() {
    final count = int.tryParse(_count.text.trim(), radix: 10);
    if (!AiQuizLimits.acceptsCount(count)) {
      _showError(AiQuizLimits.invalidCount);
      return;
    }
    if (_scope == _Scope.dates) {
      if (_from == null && _until == null) {
        _showError('Elige al menos una fecha.');
        return;
      }
      final from = _from, until = _until;
      if (from != null && until != null && from.isAfter(until)) {
        _showError('La fecha inicial debe ser anterior a la fecha final.');
        return;
      }
    }
    final text = switch (_scope) {
      _Scope.all => _wholeText(),
      _Scope.topics =>
        NoteSections.select(
              widget.note,
              topics: _topics,
              textOnly: true,
            )?.plainText ??
            '',
      _Scope.dates =>
        NoteSections.select(
              widget.note,
              from: _from,
              until: _until,
              textOnly: true,
            )?.plainText ??
            '',
    };
    final source = text.replaceAll('\uFFFC', ' ').trim();
    if (source.isEmpty) {
      _showError(
        _scope == _Scope.all
            ? 'Añade texto al apunte para crear un cuestionario.'
            : 'Selecciona temas o fechas que incluyan texto.',
      );
    } else if (source.length > aiTextCharacterLimit) {
      _showError(
        'La selección supera los {limit} caracteres. Elige menos temas o acota las fechas.',
      );
    } else {
      Navigator.pop(context, (
        text: source,
        difficulty: _difficulty,
        questionCount: count!,
      ));
    }
  }

  void _showError(String message) => setState(() {
    _error = tr(
      context,
      message,
    ).replaceFirst('{limit}', '$aiTextCharacterLimit');
  });

  Future<void> _chooseDate(bool start) async {
    final today = DateUtils.dateOnly(DateTime.now());
    final date = await showDatePicker(
      context: context,
      initialDate: (start ? _from : _until) ?? today,
      firstDate: DateTime(1900),
      lastDate: today,
    );
    if (!mounted || date == null) return;
    setState(() {
      if (start) {
        _from = date;
      } else {
        _until = date;
      }
      _error = null;
    });
  }

  Widget _topicList() {
    if (_sections.isEmpty) {
      return Text(
        tr(context, 'Añade texto al apunte para crear un cuestionario.'),
      );
    }
    return SizedBox(
      height: 180,
      child: ListView.builder(
        primary: false,
        itemCount: _sections.length,
        itemBuilder: (_, index) {
          final section = _sections[index];
          return CheckboxListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            title: Text(section.title),
            subtitle: Text(dateLabel(section.date)),
            value: _topics.contains(section.id),
            onChanged: (checked) => setState(() {
              if (checked == true) {
                _topics.add(section.id);
              } else {
                _topics.remove(section.id);
              }
              _error = null;
            }),
          );
        },
      ),
    );
  }

  Widget _dateButton(bool start, DateTime? date) => OutlinedButton.icon(
    onPressed: () => _chooseDate(start),
    icon: const Icon(Icons.calendar_today_outlined, size: 16),
    label: Text(
      '${tr(context, start ? 'Desde' : 'Hasta')} '
      '${date == null ? tr(context, start ? 'el inicio' : 'hoy') : dateLabel(date)}',
    ),
  );

  String _difficultyLabel(AiQuizDifficulty difficulty) => switch (difficulty) {
    AiQuizDifficulty.easy => 'Fácil',
    AiQuizDifficulty.intermediate => 'Intermedia',
    AiQuizDifficulty.hard => 'Difícil',
  };

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(tr(context, 'Cuestionario')),
    scrollable: true,
    content: SizedBox(
      width: 420,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(tr(context, 'Dificultad')),
          Wrap(
            spacing: 8,
            children: [
              for (final difficulty in AiQuizDifficulty.values)
                ChoiceChip(
                  label: Text(tr(context, _difficultyLabel(difficulty))),
                  selected: _difficulty == difficulty,
                  onSelected: (_) => setState(() {
                    _difficulty = difficulty;
                    if (!_customCount) {
                      _count.text = '${difficulty.suggestedCount}';
                    }
                  }),
                ),
            ],
          ),
          const SizedBox(height: 12),
          TextField(
            key: const Key('quiz-question-count'),
            controller: _count,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(
              labelText: tr(context, 'Cantidad de preguntas'),
            ),
            onChanged: (_) => setState(() {
              _customCount = true;
              _error = null;
            }),
          ),
          const SizedBox(height: 12),
          Text(tr(context, 'Contenido del cuestionario')),
          Wrap(
            spacing: 8,
            children: [
              for (final scope in _Scope.values)
                ChoiceChip(
                  label: Text(tr(context, scope.label)),
                  selected: _scope == scope,
                  onSelected: (_) => setState(() {
                    _scope = scope;
                    _error = null;
                  }),
                ),
            ],
          ),
          if (_scope == _Scope.topics) _topicList(),
          if (_scope == _Scope.dates)
            Wrap(
              spacing: 8,
              children: [_dateButton(true, _from), _dateButton(false, _until)],
            ),
          const SizedBox(height: 12),
          Text(
            tr(context, 'Se enviará solo el texto elegido al servicio de IA.'),
          ),
          if (_error case final error?)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                error,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(tr(context, 'Cancelar')),
      ),
      FilledButton(
        onPressed: _submit,
        child: Text(tr(context, 'Generar cuestionario')),
      ),
    ],
  );
}
