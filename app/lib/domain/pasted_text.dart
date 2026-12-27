import 'dart:convert';

import 'names.dart';

/// A text pasted into quick-add (CAP-014), for its two choices: one item for each line, or one item with a body.
class PastedText {
  PastedText(String text) : _all = const LineSplitter().convert(text);

  final List<String> _all;

  /// The lines that are not empty, each to be read on its own.
  late final List<String> lines = [
    for (final line in _all)
      if (line.trim().isNotEmpty) line.trim(),
  ];

  bool get hasSeveralLines => lines.length > 1;
  bool get isTooLong => lines.length > 50;

  String get firstLine => lines.firstOrNull ?? '';

  /// All that follows the first line, as it stands: an empty line parts two paragraphs, and spaces make a list.
  String get rest => _all
      .skipWhile((line) => line.trim().isEmpty)
      .skip(1)
      .join('\n')
      .replaceFirst(RegExp(r'^(\s*\n)+'), '')
      .trimRight();

  /// Whether [rest] is longer than the text of an item can be.
  bool get isRestTooLong => rest.runes.length > maxBody;
}
