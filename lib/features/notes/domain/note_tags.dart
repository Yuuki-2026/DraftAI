abstract final class NoteTags {
  static final _prefix = RegExp(r'^#+');
  static final _whitespace = RegExp(r'\s+');

  static String clean(String raw) =>
      raw.trim().replaceFirst(_prefix, '').trim().replaceAll(_whitespace, ' ');

  static String key(String raw) => clean(raw).toLowerCase();

  static List<String> unique(Iterable<String> tags) {
    final labels = <String, String>{};
    for (final raw in tags) {
      final label = clean(raw);
      if (label.isNotEmpty) {
        labels.putIfAbsent(label.toLowerCase(), () => label);
      }
    }
    return List.unmodifiable(labels.values);
  }
}
