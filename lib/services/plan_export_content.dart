import 'dart:convert';

class ExportLine {
  final List<({String text, Map attrs})> runs;
  final Map attrs;
  final String prefix;
  ExportLine(this.runs, this.attrs, this.prefix);
}

// Quill stores paragraph attributes on the newline, separately from the runs.
List<ExportLine> exportLines(String raw) {
  List ops = [
    {'insert': raw},
  ];
  if (raw.trimLeft().startsWith('[')) {
    try {
      final data = jsonDecode(raw);
      if (data is List &&
          data.isNotEmpty &&
          data.every((op) => op is Map && op.containsKey('insert'))) {
        ops = data;
      }
    } on FormatException {
      /* literal text */
    }
  }
  final lines = <ExportLine>[];
  var runs = <({String text, Map attrs})>[];
  int number = 0;
  void finish(Map attrs) {
    if (attrs['list'] != 'ordered') number = 0;
    final prefix = switch (attrs['list']) {
      'ordered' => '${++number}.  ',
      'bullet' => '•  ',
      'checked' => '[x]  ',
      'unchecked' => '[ ]  ',
      _ => '',
    };
    lines.add(ExportLine(runs, attrs, prefix));
    runs = [];
  }

  for (final op in ops.whereType<Map>()) {
    if (op['insert'] is! String) continue;
    final attrs = op['attributes'] is Map ? op['attributes'] as Map : const {};
    final parts = (op['insert'] as String).replaceAll('\r\n', '\n').split('\n');
    for (var i = 0; i < parts.length; i++) {
      if (i > 0) finish(attrs);
      if (parts[i].isNotEmpty) runs.add((text: parts[i], attrs: attrs));
    }
  }
  if (runs.isNotEmpty || lines.isEmpty) finish(const {});
  return lines;
}

double exportSize(Map attrs, Object? header) {
  final size = attrs['size']?.toString();
  final px = double.tryParse(size ?? '');
  if (px != null && px.isFinite) return (px * 1.5).round().clamp(14, 60) / 2;
  return switch (size) {
    'small' => 9,
    'large' => 13.5,
    'huge' => 16.5,
    _ => switch (header) {
      1 => 14,
      2 => 12,
      3 => 10.5,
      _ => 11,
    },
  };
}

String exportColor(Map attrs) {
  if (attrs['link'] != null) return '1A73E8';
  final color = (attrs['color'] ?? '').toString().replaceFirst(
    RegExp(r'^(#|0x)'),
    '',
  );
  return RegExp(r'^(?:[a-fA-F0-9]{2})?[a-fA-F0-9]{6}$').hasMatch(color)
      ? color.substring(color.length - 6)
      : '111827';
}

String exportTitle(Map plan) {
  String value(String key) => (plan[key] ?? '').toString().trim();
  return [
    value('title'),
    value('theme'),
    'Planejamento semanal',
  ].firstWhere((s) => s.isNotEmpty).toUpperCase();
}

/// Período do plano, impresso na linha abaixo do título.
String exportPeriod(Map plan) {
  String value(String key) => (plan[key] ?? '').toString().trim();
  final period = value('planningPeriod');
  final date = value('date');
  final parsed = DateTime.tryParse(date);
  final fallback =
      parsed == null
          ? date
          : "${parsed.day.toString().padLeft(2, '0')}/${parsed.month.toString().padLeft(2, '0')}/${parsed.year}";
  return period.isEmpty ? fallback : period;
}
