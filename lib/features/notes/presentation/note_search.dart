import 'package:flutter/material.dart';

import '../../../core/presentation/strings.dart';

class NoteSearchQuery {
  final String text;
  final int index;
  final RegExp pattern;
  NoteSearchQuery(this.text, this.index)
    : pattern = RegExp(
        RegExp.escape(text),
        caseSensitive: false,
        unicode: true,
      );
}

/// Scans visible text in document order during one render.
class NoteSearchRender {
  final NoteSearchQuery query;
  final ColorScheme colors;
  final target = GlobalKey();
  int count = 0;

  NoteSearchRender(this.query, this.colors);

  Widget text(
    List<InlineSpan> spans,
    TextStyle style, {
    TextAlign? align,
    int? maxLines,
  }) {
    final before = count;
    final decorated = <InlineSpan>[];
    final runs = <TextSpan>[];
    void flush() {
      decorated.addAll(_highlight(runs));
      runs.clear();
    }

    for (final span in spans) {
      if (span is TextSpan) {
        runs.add(span);
      } else {
        flush();
        decorated.add(span);
      }
    }
    flush();
    final active = before <= query.index && query.index < count;
    return Text.rich(
      TextSpan(style: style, children: decorated),
      key: active ? target : null,
      textAlign: align,
      maxLines: active ? null : maxLines,
      overflow: active || maxLines == null ? null : TextOverflow.ellipsis,
    );
  }

  List<TextSpan> _highlight(List<TextSpan> runs) {
    final text = runs.map((span) => span.text ?? '').join();
    final matches = query.pattern.allMatches(text).toList();
    if (matches.isEmpty) return List.of(runs);
    final result = <TextSpan>[];
    var offset = 0;
    var next = 0;
    for (final run in runs) {
      final value = run.text ?? '';
      var start = 0;
      final end = offset + value.length;
      while (next < matches.length && matches[next].start < end) {
        final hit = matches[next];
        final from = (hit.start - offset).clamp(start, value.length);
        final to = (hit.end - offset).clamp(from, value.length);
        if (from > start) {
          result.add(
            TextSpan(text: value.substring(start, from), style: run.style),
          );
        }
        final active = count + next == query.index;
        result.add(
          TextSpan(
            text: value.substring(from, to),
            style: (run.style ?? const TextStyle()).copyWith(
              backgroundColor: colors.tertiaryContainer.withValues(
                alpha: active ? 1 : .55,
              ),
              color: active ? colors.onTertiaryContainer : null,
            ),
          ),
        );
        start = to;
        if (hit.end <= end) {
          next++;
        } else {
          break;
        }
      }
      if (start < value.length) {
        result.add(TextSpan(text: value.substring(start), style: run.style));
      }
      offset = end;
    }
    count += matches.length;
    return result;
  }
}

class NoteSearchBar extends StatelessWidget {
  final TextEditingController controller;
  final FocusNode focus;
  final NoteSearchQuery? query;
  final int count;
  final ValueChanged<String> onChanged;
  final ValueChanged<int> onStep;
  final VoidCallback onClose;

  const NoteSearchBar({
    super.key,
    required this.controller,
    required this.focus,
    required this.query,
    required this.count,
    required this.onChanged,
    required this.onStep,
    required this.onClose,
  });

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 12),
    child: Row(
      children: [
        Expanded(
          child: TextField(
            controller: controller,
            focusNode: focus,
            onChanged: onChanged,
            onSubmitted: (_) => onStep(1),
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              hintText: tr(context, 'Buscar en este apunte'),
              isDense: true,
            ),
          ),
        ),
        if (query != null)
          Padding(
            padding: const EdgeInsets.only(left: 8),
            child: Text(
              count == 0 ? '0 / 0' : '${query!.index + 1} / $count',
              style: Theme.of(context).textTheme.labelSmall,
            ),
          ),
        IconButton(
          tooltip: tr(context, 'Coincidencia anterior'),
          onPressed: count == 0 ? null : () => onStep(-1),
          icon: const Icon(Icons.keyboard_arrow_up),
        ),
        IconButton(
          tooltip: tr(context, 'Coincidencia siguiente'),
          onPressed: count == 0 ? null : () => onStep(1),
          icon: const Icon(Icons.keyboard_arrow_down),
        ),
        IconButton(
          tooltip: tr(context, 'Cerrar búsqueda'),
          onPressed: onClose,
          icon: const Icon(Icons.close),
        ),
      ],
    ),
  );
}
