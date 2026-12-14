import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:image/image.dart' as img;

import '../widgets/plan_block_image.dart';
import 'lesson_plan_pdf_service.dart';
import 'plan_export_content.dart';

class LessonPlanDocxService {
  static const _rel =
      'http://schemas.openxmlformats.org/officeDocument/2006/relationships';
  static const _mime =
      'application/vnd.openxmlformats-officedocument.wordprocessingml.document';

  Future<void> save(
    Map<String, dynamic> plan, {
    required Future<Uint8List> Function(int) loadImage,
  }) async {
    final name = plan['title'].toString().replaceAll(
      RegExp(r'[^a-zA-Z0-9À-ÿ_-]+'),
      '_',
    );
    final fileName = '${name.isEmpty ? 'plano' : name}.docx';
    final path =
        kIsWeb
            ? fileName
            : (await getSaveLocation(
              suggestedName: fileName,
              acceptedTypeGroups: const [
                XTypeGroup(label: 'Word', extensions: ['docx']),
              ],
            ))?.path;
    if (path == null) return;
    final bytes = await buildDocx(plan, loadImage: loadImage);
    await XFile.fromData(bytes, name: fileName, mimeType: _mime).saveTo(path);
  }

  String _xml(String s) => const HtmlEscape(
    HtmlEscapeMode.element,
  ).convert(s.replaceAll(RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F]'), ''));
  String _run(String text, [Map attrs = const {}, Object? header]) {
    final size = (exportSize(attrs, header) * 2).round();
    final font = attrs['font']?.toString() ?? '';
    final family =
        RegExp(r'^[a-zA-Z0-9 _-]{1,60}$').hasMatch(font) ? font : 'Arial';
    return '<w:r><w:rPr><w:rFonts w:ascii="$family" w:hAnsi="$family"/>'
        '${attrs['bold'] == true || header != null ? '<w:b/>' : ''}'
        '${attrs['italic'] == true ? '<w:i/>' : ''}'
        '<w:color w:val="${exportColor(attrs)}"/><w:sz w:val="$size"/>'
        '${attrs['underline'] == true || attrs['link'] != null ? '<w:u w:val="single"/>' : ''}'
        '</w:rPr><w:t xml:space="preserve">${_xml(text)}</w:t></w:r>';
  }

  String _p(
    String runs, {
    String align = 'left',
    bool heading = false,
    int after = 0,
  }) =>
      '<w:p><w:pPr>${heading ? '<w:keepNext/>' : ''}<w:widowControl w:val="0"/><w:spacing w:before="0" w:after="$after" w:line="240" w:lineRule="auto"/><w:jc w:val="$align"/></w:pPr>$runs</w:p>';

  String _heading(String text, {String align = 'left'}) =>
      _p(_run(text, {'bold': true}), heading: true, align: align);

  Iterable<String> _paragraphs(String raw) => exportLines(raw).map((line) {
    final runs = StringBuffer();
    if (line.prefix.isNotEmpty) runs.write(_run(line.prefix));
    for (final run in line.runs) {
      runs.write(_run(run.text, run.attrs, line.attrs['header']));
    }
    final align = switch (line.attrs['align']) {
      'right' => 'right',
      'center' => 'center',
      'justify' => 'both',
      _ => 'left',
    };
    return _p(runs.toString(), align: align);
  });

  String _rich(String raw) => _paragraphs(raw).join();

  String _tableStart(int cols, {bool grid = false}) {
    final width = 9916 ~/ cols;
    final borders =
        ['top', 'left', 'bottom', 'right', 'insideH', 'insideV']
            .map(
              (side) =>
                  '<w:$side w:val="single" w:sz="${grid ? 4 : 8}" w:color="202124"/>',
            )
            .join();
    final margins =
        ['top', 'left', 'bottom', 'right']
            .map(
              (side) =>
                  '<w:$side w:w="${grid ? 120 : (side == 'top' || side == 'bottom' ? 55 : 100)}" w:type="dxa"/>',
            )
            .join();
    return '<w:tbl><w:tblPr><w:tblW w:w="9916" w:type="dxa"/><w:tblBorders>$borders</w:tblBorders>'
        '<w:tblLayout w:type="fixed"/><w:tblCellMar>$margins</w:tblCellMar></w:tblPr>'
        '<w:tblGrid>${'<w:gridCol w:w="$width"/>' * cols}</w:tblGrid>';
  }

  String _table(Map block) {
    final rows = ((block['rows'] as num?)?.toInt() ?? 1).clamp(1, 8);
    final cols = ((block['cols'] as num?)?.toInt() ?? 1).clamp(1, 8);
    final items = block['items'] as List? ?? [];
    final width = 9916 ~/ cols;
    final t = StringBuffer(_tableStart(cols, grid: true));
    for (int r = 0; r < rows; r++) {
      t.write(
        '<w:tr><w:trPr><w:cantSplit/><w:trHeight w:val="600" w:hRule="atLeast"/></w:trPr>',
      );
      for (int c = 0; c < cols; c++) {
        final n = r * cols + c;
        t.write(
          '<w:tc><w:tcPr><w:tcW w:w="$width" w:type="dxa"/></w:tcPr>${_rich(n < items.length ? items[n].toString() : '')}</w:tc>',
        );
      }
      t.write('</w:tr>');
    }
    return '$t</w:tbl>';
  }

  Future<Uint8List> buildDocx(
    Map<String, dynamic> plan, {
    required Future<Uint8List> Function(int) loadImage,
  }) async {
    final images = await LessonPlanPdfService().loadBlockImages(
      plan,
      loadImage,
    );
    final zip = Archive();
    void add(String path, String data) => zip.addFile(
      ArchiveFile.string(
        path,
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>$data',
      ),
    );
    const rels = 'http://schemas.openxmlformats.org/package/2006/relationships';
    const wp =
        'http://schemas.openxmlformats.org/drawingml/2006/wordprocessingDrawing';
    const pic = 'http://schemas.openxmlformats.org/drawingml/2006/picture';
    const drawing = 'http://schemas.openxmlformats.org/drawingml/2006/main';
    const word = 'http://schemas.openxmlformats.org/wordprocessingml/2006/main';
    final links = StringBuffer(
      '<Relationships xmlns="$rels"><Relationship Id="footer" Type="$_rel/footer" Target="footer1.xml"/><Relationship Id="styles" Type="$_rel/styles" Target="styles.xml"/>',
    );
    String field(String k) => (plan[k] ?? '').toString().trim();
    final period = exportPeriod(plan);
    final body = StringBuffer(
      _p(
        _run(exportTitle(plan), {'bold': true}),
        align: 'center',
        heading: true,
        after: period.isEmpty ? 160 : 40,
      ),
    );
    if (period.isNotEmpty) {
      body.write(
        _p(_run(period, {'size': 'small'}), align: 'center', after: 160),
      );
    }
    var open = false;
    void close() {
      if (open) body.write('</w:tbl>');
      open = false;
    }

    void row(String content, {int height = 22}) {
      if (!open) body.write(_tableStart(1));
      open = true;
      body.write(
        // O Word soma as margens internas à altura mínima da célula.
        '<w:tr><w:trPr><w:trHeight w:val="${height * 20 - 110}" w:hRule="atLeast"/></w:trPr>'
        '<w:tc><w:tcPr><w:tcW w:w="9916" w:type="dxa"/></w:tcPr>$content</w:tc></w:tr>',
      );
    }

    final team = [
      if (field('teachers').isNotEmpty) "Professor(a): ${field('teachers')}",
      if (field('auxiliaries').isNotEmpty)
        "Auxiliares: ${field('auxiliaries')}",
    ];
    if (team.isNotEmpty) row(_rich(team.join('\n')));
    if (field('school').isNotEmpty) {
      row(
        _p(_run("Unidade escolar: ${field('school')}", {'bold': true})),
        height: 24,
      );
    }
    for (final entry
        in {'class': 'Turma', 'subject': 'Componente curricular'}.entries) {
      if (field(entry.key).isNotEmpty) {
        row(_p(_run('${entry.value}: ${field(entry.key)}')));
      }
    }
    for (final entry
        in {
          'objective': 'OBJETIVOS',
          'methodology': 'PROCEDIMENTOS METODOLÓGICOS',
        }.entries) {
      if (field(entry.key).isNotEmpty) {
        row(_heading(entry.value), height: 24);
        row(_rich(field(entry.key)), height: 28);
      }
    }
    int id = 0;
    bool page = false;
    for (final block in (plan['blocks'] as List? ?? []).whereType<Map>()) {
      final type = block['type'];
      if (type == 'pagebreak') {
        page = true;
        continue;
      }
      if (page) {
        close();
        body.write(
          '<w:p><w:pPr><w:spacing w:line="20" w:lineRule="exact"/></w:pPr><w:r><w:br w:type="page"/></w:r></w:p>',
        );
        page = false;
      }
      final text = (block['value'] ?? '').toString();
      final label = (block['title'] ?? '').toString();
      if (const {'grid', 'container', 'table'}.contains(type)) {
        close();
        body.write(_table(block));
        continue;
      }
      if (type == 'day') {
        final date = block['dayDate']?.toString() ?? '';
        row(
          _heading(
            [label, if (date.isNotEmpty) date].join('  –  '),
            align: 'center',
          ),
          height: 27,
        );
        continue;
      }
      if (type == 'schedule' || type == 'routine') {
        final time = block['time']?.toString() ?? '';
        row(
          _heading("${label.toUpperCase()}${time.isEmpty ? '' : ' ($time)'}:") +
              (text.isEmpty ? '' : _rich(text)),
          height: 26,
        );
        continue;
      }
      if (type == 'heading' || type == 'section') {
        row(_heading(label.toUpperCase()), height: 24);
        if (text.isNotEmpty) row(_rich(text), height: 26);
        continue;
      }
      if (type == 'image') {
        final url = block['image'] ?? '';
        final bytes =
            images[block['mediaId'] == null
                ? url
                : 'media:${block['mediaId']}'];
        if (bytes != null) {
          final image = img.decodeImage(bytes);
          if (image == null) throw const FormatException('Imagem inválida');
          final factor = planImageWidth(block) / 100;
          final scale = math.min(
            485.8 * factor / image.width,
            (block['imageWidth'] == null ? 210 : 260 * factor) / image.height,
          );
          final size =
              'cx="${(image.width * scale * 12700).round()}" cy="${(image.height * scale * 12700).round()}"';
          final path = 'media/image${++id}.png';
          zip.addFile(ArchiveFile.bytes('word/$path', img.encodePng(image)));
          links.write(
            '<Relationship Id="img$id" Type="$_rel/image" Target="$path"/>',
          );
          row(
            _p(
                  '<w:r><w:drawing><wp:inline><wp:extent $size/><wp:docPr id="$id" name="Imagem $id"/><a:graphic><a:graphicData uri="$pic"><pic:pic><pic:nvPicPr><pic:cNvPr id="$id" name="Imagem $id"/><pic:cNvPicPr/></pic:nvPicPr><pic:blipFill><a:blip r:embed="img$id"/><a:stretch><a:fillRect/></a:stretch></pic:blipFill><pic:spPr><a:xfrm><a:off x="0" y="0"/><a:ext $size/></a:xfrm><a:prstGeom prst="rect"><a:avLst/></a:prstGeom></pic:spPr></pic:pic></a:graphicData></a:graphic></wp:inline></w:drawing></w:r>',
                  align:
                      const {'left', 'right'}.contains(block['imageAlign'])
                          ? block['imageAlign']
                          : 'center',
                ) +
                (text.isEmpty ? '' : _rich(text)),
            height: 32,
          );
        } else {
          row(_rich(text) + (url == '' ? '' : _p(_run(url.toString()))));
        }
        continue;
      }
      if (exportLines(text).any(
        (line) => line.runs.fold<int>(0, (n, r) => n + r.text.length) > 1200,
      )) {
        close();
        body.write(_rich(text));
      } else {
        for (final p in _paragraphs(text)) {
          row(p);
        }
      }
    }
    close();
    add(
      '[Content_Types].xml',
      '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Default Extension="png" ContentType="image/png"/><Override PartName="/word/document.xml" ContentType="$_mime.main+xml"/><Override PartName="/word/footer1.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.footer+xml"/><Override PartName="/word/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.styles+xml"/></Types>',
    );
    add(
      '_rels/.rels',
      '<Relationships xmlns="$rels"><Relationship Id="doc" Type="$_rel/officeDocument" Target="word/document.xml"/></Relationships>',
    );
    add('word/_rels/document.xml.rels', '$links</Relationships>');
    add(
      'word/styles.xml',
      '<w:styles xmlns:w="$word"><w:style w:type="paragraph" w:default="1" w:styleId="Normal"><w:name w:val="Normal"/><w:rPr><w:rFonts w:ascii="Arial" w:hAnsi="Arial"/><w:sz w:val="22"/></w:rPr></w:style></w:styles>',
    );
    add(
      'word/footer1.xml',
      '<w:ftr xmlns:w="$word"><w:p><w:pPr><w:jc w:val="right"/></w:pPr><w:fldSimple w:instr="PAGE"><w:r><w:rPr><w:color w:val="64748B"/><w:sz w:val="18"/></w:rPr><w:t>1</w:t></w:r></w:fldSimple></w:p></w:ftr>',
    );
    add(
      'word/document.xml',
      '<w:document xmlns:w="$word" xmlns:r="$_rel" xmlns:wp="$wp" xmlns:a="$drawing" xmlns:pic="$pic"><w:body>$body<w:sectPr><w:footerReference w:type="default" r:id="footer"/><w:pgSz w:w="11900" w:h="16820"/><w:pgMar w:top="1380" w:right="992" w:bottom="1100" w:left="992" w:header="500" w:footer="1110" w:gutter="0"/></w:sectPr></w:body></w:document>',
    );
    return Uint8List.fromList(ZipEncoder().encode(zip));
  }
}
