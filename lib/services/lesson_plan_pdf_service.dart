import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../widgets/plan_block_image.dart';
import 'plan_export_content.dart';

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
    final imageBytes = await loadBlockImages(plan, loadImage);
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
    return pw.Container(
      width: double.infinity,
      margin: const pw.EdgeInsets.only(bottom: 8),
      child: pw.Column(
        children: [
          pw.Text(
            exportTitle(plan),
            textAlign: pw.TextAlign.center,
            style: pw.TextStyle(
              fontSize: 11,
              fontWeight: pw.FontWeight.bold,
              letterSpacing: .4,
            ),
          ),
          if (exportPeriod(plan).isNotEmpty)
            pw.Padding(
              padding: const pw.EdgeInsets.only(top: 3),
              child: pw.Text(
                exportPeriod(plan),
                textAlign: pw.TextAlign.center,
                style: const pw.TextStyle(fontSize: 9),
              ),
            ),
        ],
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
    final rows = <pw.TableRow>[];
    final team = [
      if (_value(plan, 'teachers').isNotEmpty)
        "Professor(a): ${_value(plan, 'teachers')}",
      if (_value(plan, 'auxiliaries').isNotEmpty)
        "Auxiliares: ${_value(plan, 'auxiliaries')}",
    ];
    if (team.isNotEmpty) rows.add(_tableRow(_cellText(team.join('\n'))));
    if (_value(plan, 'school').isNotEmpty) {
      rows.add(
        _tableRow(
          pw.Text(
            "Unidade escolar: ${_value(plan, 'school')}",
            style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold),
          ),
          minHeight: 24,
        ),
      );
    }
    for (final entry
        in {'class': 'Turma', 'subject': 'Componente curricular'}.entries) {
      final v = _value(plan, entry.key);
      if (v.isNotEmpty) rows.add(_tableRow(_cellText('${entry.value}: $v')));
    }
    {
      if (_value(plan, 'objective').isNotEmpty) {
        rows.add(_tableRow(_cellHeading('OBJETIVOS'), minHeight: 24));
        rows.add(
          _tableRow(_cellText(_value(plan, 'objective')), minHeight: 28),
        );
      }
      if (_value(plan, 'methodology').isNotEmpty) {
        rows.add(
          _tableRow(_cellHeading('PROCEDIMENTOS METODOLÓGICOS'), minHeight: 24),
        );
        rows.add(
          _tableRow(_cellText(_value(plan, 'methodology')), minHeight: 28),
        );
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

    bool manualBreak = false;
    for (final block in blocks) {
      final type = block['type']?.toString() ?? 'text';
      final value = block['value']?.toString() ?? '';
      if (type == 'pagebreak') {
        manualBreak = true;
        continue;
      }
      if (manualBreak) {
        flushRows();
        pages.add(pw.NewPage());
        manualBreak = false;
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
        flushRows();
        pages.add(
          pw.Table(
            border: pw.TableBorder.all(color: _line, width: .55),
            columnWidths: {
              for (var c = 0; c < colCount; c++) c: const pw.FlexColumnWidth(),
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
              crossAxisAlignment: pw.CrossAxisAlignment.start,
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
      // A table row cannot span sheets. Let MultiPage paginate large paragraphs.
      if (_plain(value).split('\n').any((line) => line.length > 1200)) {
        flushRows();
        pages.addAll(_richLines(value, paginate: true));
        continue;
      }
      final lines = _richLines(value);
      if (lines.isEmpty) {
        currentRows.add(_tableRow(pw.SizedBox(), minHeight: 28));
      }
      for (final line in lines) {
        currentRows.add(_tableRow(line, vertical: 2.5));
      }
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

  pw.TableRow _tableRow(
    pw.Widget content, {
    double minHeight = 22,
    double vertical = 4,
  }) => pw.TableRow(
    children: [
      pw.Container(
        width: double.infinity,
        constraints: pw.BoxConstraints(minHeight: minHeight),
        padding: pw.EdgeInsets.symmetric(horizontal: 5, vertical: vertical),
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

  List<pw.Widget> _richLines(String raw, {bool paginate = false}) {
    return exportLines(raw).map((line) {
      final header = line.attrs['header'];
      return pw.RichText(
        overflow: paginate ? pw.TextOverflow.span : pw.TextOverflow.clip,
        textAlign: switch (line.attrs['align']) {
          'center' => pw.TextAlign.center,
          'right' => pw.TextAlign.right,
          'justify' => pw.TextAlign.justify,
          _ => pw.TextAlign.left,
        },
        text: pw.TextSpan(
          style: const pw.TextStyle(fontSize: 11, color: _ink),
          children: [
            if (line.prefix.isNotEmpty) pw.TextSpan(text: line.prefix),
            if (line.runs.isEmpty) pw.TextSpan(text: ' '),
            for (final run in line.runs)
              pw.TextSpan(
                text: run.text,
                style: pw.TextStyle(
                  fontSize: exportSize(run.attrs, header),
                  fontWeight:
                      run.attrs['bold'] == true || header != null
                          ? pw.FontWeight.bold
                          : pw.FontWeight.normal,
                  fontStyle:
                      run.attrs['italic'] == true
                          ? pw.FontStyle.italic
                          : pw.FontStyle.normal,
                  color: PdfColor.fromInt(
                    0xff000000 | int.parse(exportColor(run.attrs), radix: 16),
                  ),
                  decoration:
                      run.attrs['underline'] == true ||
                              run.attrs['link'] != null
                          ? pw.TextDecoration.underline
                          : null,
                ),
              ),
          ],
        ),
      );
    }).toList();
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

  Future<Map<String, Uint8List>> loadBlockImages(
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
