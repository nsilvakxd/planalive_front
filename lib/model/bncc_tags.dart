import 'dart:convert';

final bnccPattern = RegExp(
  r'(?<![A-Z0-9])(?:EI[0-9]{2}[A-Z]{2}[0-9]{2}|EF[0-9]{2}[A-Z]{2}[0-9]{2}|EM[0-9]{2}[A-Z]{2,3}[0-9]{2,3})(?![A-Z0-9])',
);

Set<String> bnccTags(Object? content) {
  final result = <String>{};
  void visit(Object? node) {
    if (node is Map) {
      for (final key in [
        'title',
        'objective',
        'methodology',
        'theme',
        'blocks',
        'items',
        'value',
        'children',
        'insert',
      ]) {
        visit(node[key]);
      }
    } else if (node is Iterable) {
      for (final entry in node) {
        visit(entry);
      }
    } else if (node is String) {
      var text = node;
      if (text.trimLeft().startsWith('[')) {
        try {
          final delta = jsonDecode(text);
          if (delta is List &&
              delta.isNotEmpty &&
              delta.first is Map &&
              (delta.first as Map).containsKey('insert')) {
            text =
                delta
                    .map(
                      (op) =>
                          op is Map && op['insert'] is String
                              ? op['insert']
                              : ' ',
                    )
                    .join();
          }
        } on FormatException {
          /* Texto comum iniciado por colchete. */
        }
      }
      for (final m in bnccPattern.allMatches(text.toUpperCase())) {
        result.add(m[0]!);
      }
    }
  }

  visit(content);
  return result;
}
