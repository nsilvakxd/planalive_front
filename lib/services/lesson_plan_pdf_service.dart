import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../widgets/plan_block_image.dart';

class LessonPlanPdfService {
  static const _ink = PdfColor.fromInt(0xff111827);
  static const _line = PdfColor.fromInt(0xff202124);
  static const _muted = PdfColor.fromInt(0xff64748b);
  // Dimensions and margins copied from the supplied DOCX page sections
  // (11900 × 16820 twips; left/right 992 twips; regular top 1380 twips).
  static const _pageFormat = PdfPageFormat(595, 841);

  Future<bool> printOrSave(
    Map<String, dynamic> plan, {
    required Future<Uint8List> Function(int) loadImage,
  }) async {
    final bytes = await buildPdf(plan, loadImage: loadImage);
    final safeName = _value(plan, 'title')
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
        .replaceAll(RegExp(r'^_|_$'), '');
    return Printing.layoutPdf(
      name: '${safeName.isEmpty ? 'plano_de_aula' : safeName}.pdf',
      format: _pageFormat,
      onLayout: (_) => bytes,
    );
  }

  Future<Uint8List> buildPdf(
    Map<String, dynamic> plan, {
    required Future<Uint8List> Function(int) loadImage,
  }) async {
    final font = await _loadTheme();
    final document = pw.Document(theme: font);
    final imageBytes = await _loadBlockImages(plan, loadImage);
    document.addPage(
      pw.MultiPage(
        pageFormat: _pageFormat,
        margin: const pw.EdgeInsets.fromLTRB(49.6, 69, 49.6, 55),
        maxPages: 100,
        footer:
            (context) => pw.Container(
              alignment: pw.Alignment.centerRight,
              margin: const pw.EdgeInsets.only(top: 8),
              child: pw.Text(
                '${context.pageNumber}',
                style: const pw.TextStyle(fontSize: 9, color: _muted),
              ),
            ),
        build:
            (context) => [
              _documentTitle(plan),
              ..._buildTablePages(plan, imageBytes),
            ],
      ),
    );
    return document.save();
  }

  Future<pw.ThemeData> _loadTheme() async {
    final regular = pw.Font.ttf(
      await rootBundle.load('assets/fonts/Roboto-Regular.ttf'),
    );
    final bold = pw.Font.ttf(
      await rootBundle.load('assets/fonts/Roboto-Bold.ttf'),
    );
    final italic = pw.Font.ttf(
      await rootBundle.load('assets/fonts/Roboto-Italic.ttf'),
    );
    final boldItalic = pw.Font.ttf(
      await rootBundle.load('assets/fonts/Roboto-BoldItalic.ttf'),
    );
    return pw.ThemeData.withFont(
      base: regular,
      bold: bold,
      italic: italic,
      boldItalic: boldItalic,
    );
  }

  pw.Widget _documentTitle(Map<String, dynamic> plan) {
    final title =
        _value(plan, 'title').isNotEmpty
            ? _value(plan, 'title')
            : _value(plan, 'theme');
    final date =
        _value(plan, 'planningPeriod').isNotEmpty
            ? _value(plan, 'planningPeriod')
            : _value(plan, 'date');
    return pw.Container(
      width: double.infinity,
      margin: const pw.EdgeInsets.only(bottom: 8),
      child: pw.Text(
        '${title.isEmpty ? 'PLANEJAMENTO SEMANAL' : title.toUpperCase()}${date.isEmpty ? '' : '  ${date.toUpperCase()}'}',
        textAlign: pw.TextAlign.center,
        style: pw.TextStyle(
          fontSize: 11,
          fontWeight: pw.FontWeight.bold,
          letterSpacing: 1.1,
        ),
      ),
    );
  }

  List<pw.Widget> _buildTablePages(
    Map<String, dynamic> plan,
    Map<String, Uint8List> images,
  ) {
    final blocks =
        (plan['blocks'] as List? ?? [])
            .map((raw) => Map<String, dynamic>.from(raw as Map))
            .toList();
    final rows = <pw.TableRow>[
      _tableRow(
        pw.Text(
          'Professor(a): ${_value(plan, 'teachers')}\nAuxiliares: ${_value(plan, 'auxiliaries')}',
          style: const pw.TextStyle(fontSize: 11),
        ),
        minHeight: 30,
      ),
      _tableRow(
        pw.Text(
          'Unidade escolar: ${_value(plan, 'school')}',
          style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold),
        ),
        minHeight: 24,
      ),
    ];

    if (blocks.isEmpty) {
      for (final label in [
        'CONTEÚDO',
        'OBJETIVOS',
        'INTERAÇÕES',
        'AUTONOMIA',
        'IDENTIDADE',
        'CORPO, GESTOS E MOVIMENTOS',
        'TRAÇOS, SONS, CORES E IMAGENS',
        'ESPAÇOS, TEMPOS, QUANTIDADES, RELAÇÕES E TRANSFORMAÇÕES',
        'ESCUTA, FALA, PENSAMENTO E IMAGINAÇÃO',
        'AVALIAÇÃO',
        'PROCEDIMENTOS METODOLÓGICOS',
      ]) {
        rows.add(_tableRow(_cellHeading(label), minHeight: 24));
        rows.add(_tableRow(pw.SizedBox(), minHeight: 28));
      }
      blocks.add({'type': 'day', 'title': 'DIA DE AULA', 'value': ''});
    } else {
      final headingNames =
          blocks
              .where(
                (block) =>
                    block['type'] == 'heading' || block['type'] == 'section',
              )
              .map((block) => (block['title']?.toString() ?? '').toUpperCase())
              .toSet();
      if (_value(plan, 'objective').isNotEmpty &&
          !headingNames.contains('OBJETIVOS')) {
        rows.add(_tableRow(_cellHeading('OBJETIVOS'), minHeight: 24));
        rows.add(
          _tableRow(_cellText(_value(plan, 'objective')), minHeight: 28),
        );
      }
      if (_value(plan, 'methodology').isNotEmpty &&
          !headingNames.contains('PROCEDIMENTOS METODOLÓGICOS')) {
        rows.add(
          _tableRow(_cellHeading('PROCEDIMENTOS METODOLÓGICOS'), minHeight: 24),
        );
        rows.add(
          _tableRow(_cellText(_value(plan, 'methodology')), minHeight: 28),
        );
      }
      final bncc = (plan['bncc'] as List? ?? []);
      if (bncc.isNotEmpty) {
        rows.add(
          _tableRow(
            _cellHeading('HABILIDADES / OBJETIVOS DE APRENDIZAGEM'),
            minHeight: 24,
          ),
        );
        for (final item in bncc) {
          rows.add(
            _tableRow(_cellText('□  ${item.toString()}'), minHeight: 22),
          );
        }
      }
    }

    final pages = <pw.Widget>[];
    var currentRows = rows;
    void flushRows() {
      if (currentRows.isEmpty) return;
      pages.add(
        pw.Table(
          border: pw.TableBorder(
            left: pw.BorderSide(color: _line, width: 1),
            right: pw.BorderSide(color: _line, width: 1),
            top: pw.BorderSide(color: _line, width: 1),
            bottom: pw.BorderSide(color: _line, width: 1),
            horizontalInside: pw.BorderSide(color: _line, width: 1),
          ),
          columnWidths: const {0: pw.FlexColumnWidth()},
          children: currentRows,
        ),
      );
      currentRows = <pw.TableRow>[];
    }

    for (final block in blocks) {
      final type = block['type']?.toString() ?? 'text';
      final value = block['value']?.toString() ?? '';
      if (type == 'pagebreak') {
        flushRows();
        pages.add(pw.NewPage());
        continue;
      }
      if (type == 'heading' || type == 'section') {
        final title = block['title']?.toString() ?? _plain(value).toUpperCase();
        currentRows.add(_tableRow(_cellHeading(title), minHeight: 24));
        if (value.isNotEmpty && block['title'] != null) {
          currentRows.add(_tableRow(_cellText(value), minHeight: 26));
        }
        continue;
      }
      if (type == 'day') {
        final date = block['dayDate']?.toString() ?? '';
        final title = block['title']?.toString() ?? 'DIA DE AULA';
        currentRows.add(
          _tableRow(
            pw.Center(
              child: pw.Text(
                '$title${date.isEmpty ? '' : '  –  $date'}',
                textAlign: pw.TextAlign.center,
                style: pw.TextStyle(
                  fontSize: 11,
                  fontWeight: pw.FontWeight.bold,
                ),
              ),
            ),
            minHeight: 27,
          ),
        );
        continue;
      }
      if (type == 'schedule' || type == 'routine') {
        final time = block['time']?.toString() ?? '';
        final title = block['title']?.toString() ?? '';
        currentRows.add(
          _tableRow(
            pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Text(
                  '${title.toUpperCase()}${time.isEmpty ? '' : ' ($time)'}:${value.isEmpty ? '' : ' '}',
                  style: pw.TextStyle(
                    fontSize: 11,
                    fontWeight: pw.FontWeight.bold,
                  ),
                ),
                if (value.isNotEmpty) ..._richLines(value),
              ],
            ),
            minHeight: 26,
          ),
        );
        continue;
      }
      if (type == 'grid' || type == 'container' || type == 'table') {
        final rowCount = ((block['rows'] as num?)?.toInt() ?? 1).clamp(1, 8);
        final colCount = ((block['cols'] as num?)?.toInt() ?? 1).clamp(1, 8);
        final items =
            (block['items'] as List? ?? []).map((e) => e.toString()).toList();
        currentRows.add(
          _tableRow(
            pw.Table(
              border: pw.TableBorder.all(color: _line, width: .55),
              columnWidths: {
                for (var c = 0; c < colCount; c++)
                  c: const pw.FlexColumnWidth(),
              },
              children: [
                for (var row = 0; row < rowCount; row++)
                  pw.TableRow(
                    children: [
                      for (var col = 0; col < colCount; col++)
                        pw.Container(
                          constraints: const pw.BoxConstraints(minHeight: 42),
                          padding: const pw.EdgeInsets.all(6),
                          child: pw.Column(
                            crossAxisAlignment: pw.CrossAxisAlignment.start,
                            children: _richLines(
                              items.length > row * colCount + col
                                  ? items[row * colCount + col]
                                  : '',
                            ),
                          ),
                        ),
                    ],
                  ),
              ],
            ),
            minHeight: 32,
          ),
        );
        continue;
      }
      if (type == 'image') {
        final url = block['image']?.toString() ?? '';
        final id = (block['mediaId'] as num?)?.toInt();
        final bytes = images[id == null ? url : 'media:$id'];
        currentRows.add(
          _tableRow(
            pw.Column(
              children: [
                if (bytes != null) _planImage(bytes, block),
                if (value.isNotEmpty) ..._richLines(value),
                if (bytes == null && url.isNotEmpty)
                  pw.Text(
                    url,
                    style: const pw.TextStyle(fontSize: 8, color: _muted),
                  ),
              ],
            ),
            minHeight: 32,
          ),
        );
        continue;
      }
      currentRows.add(
        _tableRow(_cellText(value), minHeight: value.isEmpty ? 28 : 22),
      );
    }
    flushRows();
    return pages;
  }

  pw.Widget _planImage(Uint8List bytes, Map<dynamic, dynamic> block) {
    final image = pw.MemoryImage(bytes);
    final factor = planImageWidth(block) / 100;
    final width = (_pageFormat.width - 99.2 - 10) * factor;
    final height = width * (image.height ?? 1) / (image.width ?? 1);
    final cap = block['imageWidth'] == null ? 210.0 : 260.0 * factor;
    final alignment = switch (block['imageAlign']) {
      'left' => pw.Alignment.centerLeft,
      'right' => pw.Alignment.centerRight,
      _ => pw.Alignment.center,
    };
    return pw.Align(
      alignment: alignment,
      child: pw.Image(
        image,
        width: width,
        height: math.min(height, cap),
        fit: pw.BoxFit.contain,
        alignment: alignment,
      ),
    );
  }

  pw.TableRow _tableRow(pw.Widget content, {double minHeight = 22}) =>
      pw.TableRow(
        children: [
          pw.Container(
            width: double.infinity,
            constraints: pw.BoxConstraints(minHeight: minHeight),
            padding: const pw.EdgeInsets.symmetric(horizontal: 5, vertical: 4),
            child: content,
          ),
        ],
      );

  pw.Widget _cellHeading(String title) => pw.Text(
    title.toUpperCase(),
    style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold),
  );

  pw.Widget _cellText(String value) => pw.Column(
    crossAxisAlignment: pw.CrossAxisAlignment.start,
    children: _richLines(value),
  );

  List<pw.Widget> _richLines(String raw) {
    List<dynamic>? delta;
    try {
      final parsed = jsonDecode(raw);
      if (parsed is List) delta = parsed;
    } catch (_) {
      // Existing plans may still store plain strings.
    }
    if (delta == null) {
      if (raw.isEmpty) return [];
      return raw
          .split('\n')
          .map(
            (line) => pw.Padding(
              padding: const pw.EdgeInsets.only(bottom: 1),
              child: pw.Text(
                line,
                style: const pw.TextStyle(fontSize: 11, color: _ink),
              ),
            ),
          )
          .toList();
    }

    final result = <pw.Widget>[];
    var spans = <pw.InlineSpan>[];
    var alignment = pw.TextAlign.left;
    var linePrefix = '';
    void flush() {
      final lineSpans = <pw.InlineSpan>[
        if (linePrefix.isNotEmpty) pw.TextSpan(text: linePrefix),
        ...spans,
      ];
      result.add(
        pw.Padding(
          padding: const pw.EdgeInsets.only(bottom: 1),
          child: pw.RichText(
            textAlign: alignment,
            text: pw.TextSpan(children: lineSpans),
          ),
        ),
      );
      spans = <pw.InlineSpan>[];
      alignment = pw.TextAlign.left;
      linePrefix = '';
    }

    for (final rawOperation in delta) {
      if (rawOperation is! Map) continue;
      final insert = rawOperation['insert'];
      if (insert is! String) continue;
      final attributes =
          rawOperation['attributes'] is Map
              ? Map<String, dynamic>.from(rawOperation['attributes'] as Map)
              : <String, dynamic>{};
      final header = attributes['header'];
      final baseSize = switch (header) {
        1 => 14.0,
        2 => 12.0,
        3 => 10.5,
        _ => 11.0,
      };
      final color = _parseColor(attributes['color']?.toString());
      final segments = insert.split('\n');
      for (var partIndex = 0; partIndex < segments.length; partIndex++) {
        final segment = segments[partIndex];
        if (segment.isNotEmpty) {
          spans.add(
            pw.TextSpan(
              text: segment,
              style: pw.TextStyle(
                fontSize: _size(attributes['size'], baseSize),
                fontWeight:
                    attributes['bold'] == true || header != null
                        ? pw.FontWeight.bold
                        : pw.FontWeight.normal,
                fontStyle:
                    attributes['italic'] == true
                        ? pw.FontStyle.italic
                        : pw.FontStyle.normal,
                color:
                    attributes['link'] == null
                        ? color
                        : const PdfColor.fromInt(0xff1a73e8),
                decoration:
                    attributes['underline'] == true ||
                            attributes['link'] != null
                        ? pw.TextDecoration.underline
                        : null,
              ),
            ),
          );
        }
        if (partIndex < segments.length - 1) {
          alignment = switch (attributes['align']) {
            'center' => pw.TextAlign.center,
            'right' => pw.TextAlign.right,
            'justify' => pw.TextAlign.justify,
            _ => alignment,
          };
          linePrefix = switch (attributes['list']) {
            'bullet' => '•  ',
            'checked' => '☑  ',
            'unchecked' => '☐  ',
            'ordered' => '1.  ',
            _ => '',
          };
          if (header != null && spans.isNotEmpty) {
            spans = [
              pw.TextSpan(
                style: pw.TextStyle(
                  fontSize: baseSize,
                  fontWeight: pw.FontWeight.bold,
                ),
                children: spans,
              ),
            ];
          }
          flush();
        }
      }
    }
    if (spans.isNotEmpty || result.isEmpty) flush();
    return result;
  }

  double _size(dynamic value, double fallback) {
    // Quill stores font sizes in CSS pixels; PDF coordinates use points.
    if (value is num) return (value.toDouble() * .75).clamp(7, 30);
    return switch (value?.toString()) {
      'small' => 9,
      'large' => 13.5,
      'huge' => 16.5,
      _ => fallback,
    };
  }

  PdfColor _parseColor(String? value) {
    if (value == null) return _ink;
    final cleaned = value.replaceAll('#', '').replaceAll('0x', '');
    try {
      final rgb = int.parse(
        cleaned.length == 8 ? cleaned.substring(2) : cleaned,
        radix: 16,
      );
      return PdfColor.fromInt(0xff000000 | rgb);
    } catch (_) {
      return _ink;
    }
  }

  String _plain(String value) {
    try {
      final parsed = jsonDecode(value);
      if (parsed is List) {
        return parsed
            .whereType<Map>()
            .map((op) => op['insert'] is String ? op['insert'] as String : '')
            .join();
      }
    } catch (_) {
      return value;
    }
    return value;
  }

  String _value(Map<String, dynamic> data, String key) =>
      data[key]?.toString().trim() ?? '';

  Future<Map<String, Uint8List>> _loadBlockImages(
    Map<String, dynamic> plan,
    Future<Uint8List> Function(int) loadImage,
  ) async {
    final result = <String, Uint8List>{};
    final blocks = (plan['blocks'] as List? ?? []).whereType<Map>().where(
      (block) => block['type'] == 'image',
    );
    final ids =
        blocks
            .map((block) => block['mediaId'])
            .whereType<num>()
            .map((id) => id.toInt())
            .toSet();
    for (final id in ids) {
      result['media:$id'] = await loadImage(id);
    }
    final urls =
        blocks
            .where((block) => block['mediaId'] == null)
            .map((block) => block['image']?.toString() ?? '')
            .where(
              (url) => url.startsWith('http://') || url.startsWith('https://'),
            )
            .toSet();
    for (final url in urls) {
      try {
        final response = await http
            .get(Uri.parse(url))
            .timeout(const Duration(seconds: 8));
        if (response.statusCode == 200) result[url] = response.bodyBytes;
      } catch (_) {
        // Keep the URL as text in the document if the image cannot be fetched.
      }
    }
    return result;
  }
}
