part of '../home_page.dart';

const double _docxPreviewScale = 4 / 3;
const double _docxPageHeightPt = 841;
const double _docxTopMarginPt = 69;
const double _docxBottomMarginPt = 55;
const double _docxSideMarginPt = 49.6;
const double _docxBodyFontPt = 12;

extension _PlanLayoutPart on _HomePageState {
  int _estimatedLineCount(
    String raw,
    double widthPx, {
    double fontSizePx = _docxBodyFontPt * _docxPreviewScale,
  }) {
    final text = _plainRichText(raw);
    if (text.isEmpty) return 0;
    final charsPerLine = math.max(8, (widthPx / (fontSizePx * .5)).floor());
    return text
        .split('\n')
        .fold<int>(
          0,
          (total, line) =>
              total + math.max(1, (line.length / charsPerLine).ceil()),
        );
  }

  double _estimateEditorHeaderHeight({
    required String title,
    required String period,
    required String teacher,
    required String auxiliaries,
    required String school,
  }) {
    const pageContentWidth =
        (595 - (_docxSideMarginPt * 2)) * _docxPreviewScale;
    const fontSize = 11 * _docxPreviewScale;
    int lines(String text, double width) =>
        _estimatedLineCount(text, width, fontSizePx: fontSize);
    final titleLines =
        lines(title, pageContentWidth) +
        (period.trim().isEmpty ? 0 : lines(period, pageContentWidth));
    final staffLines = lines(
      'Professor(a): $teacher\nAuxiliares: $auxiliaries',
      pageContentWidth - 14,
    );
    final schoolLines = lines(
      'Unidade escolar: $school',
      pageContentWidth - 14,
    );
    return ((math.max(1, titleLines) * 13) +
            8 +
            math.max(30, staffLines * 13 + 8) +
            math.max(24, schoolLines * 13 + 8)) *
        _docxPreviewScale;
  }

  double _estimatePlanBlockHeight(
    Map<String, dynamic> block,
    double contentWidthPx,
  ) {
    const scale = _docxPreviewScale;
    const lineHeightPt = 14.4;
    const rowVerticalPaddingPt = 8.0;
    double rowHeight(double minimumPt, int lines) =>
        math.max(minimumPt, lines * lineHeightPt + rowVerticalPaddingPt) *
        scale;
    int lines(String value, {double width = 0, double fontPx = 16}) =>
        _estimatedLineCount(
          value,
          width > 0 ? width : contentWidthPx - 14,
          fontSizePx: fontPx,
        );

    final type = block['type']?.toString() ?? 'text';
    final value = block['value']?.toString() ?? '';
    final title = block['title']?.toString() ?? '';
    switch (type) {
      case 'pagebreak':
        return 0;
      case 'heading':
      case 'section':
        final heading = rowHeight(24, lines(title, fontPx: 16));
        return heading + (value.isEmpty ? 0 : rowHeight(26, lines(value)));
      case 'day':
        return rowHeight(27, lines(title, fontPx: 16));
      case 'schedule':
      case 'routine':
        return rowHeight(26, lines('$title: $value', fontPx: 16));
      case 'grid':
      case 'container':
      case 'table':
        final rowCount = ((block['rows'] as num?)?.toInt() ?? 1).clamp(1, 8);
        final columnCount = ((block['cols'] as num?)?.toInt() ?? 1).clamp(1, 8);
        final items =
            (block['items'] as List? ?? []).map((e) => e.toString()).toList();
        final cellWidth = (contentWidthPx / columnCount) - 18;
        var height = rowVerticalPaddingPt * scale;
        for (var row = 0; row < rowCount; row++) {
          var tallestCellLines = 0;
          for (var col = 0; col < columnCount; col++) {
            final itemIndex = row * columnCount + col;
            final cellLines =
                items.length > itemIndex
                    ? lines(items[itemIndex], width: cellWidth)
                    : 0;
            tallestCellLines = math.max(tallestCellLines, cellLines);
          }
          height +=
              math.max(42.0, (tallestCellLines * lineHeightPt) + 12) * scale;
        }
        return height;
      case 'image':
        final imageHeight =
            (block['mediaId'] != null ||
                    (block['image']?.toString().trim().isNotEmpty ?? false))
                ? (block['imageWidth'] == null
                    ? 210.0
                    : 260 * planImageWidth(block) / 100)
                : 0.0;
        return math.max(
              32.0,
              imageHeight +
                  (lines(value) * lineHeightPt) +
                  rowVerticalPaddingPt,
            ) *
            scale;
      default:
        return rowHeight(value.isEmpty ? 28 : 22, lines(value));
    }
  }

  ({Map<int, int> pages, Map<int, int> automaticStarts}) _paginatePlanBlocks({
    required List<Map<String, dynamic>> blocks,
    required double contentWidthPx,
    required double Function(Map<String, dynamic>) estimateBlockHeight,
    required double editorHeaderHeightPx,
    required String objective,
    required String methodology,
  }) {
    const pageHeightPx = _docxPageHeightPt * _docxPreviewScale;
    const topMarginPx = _docxTopMarginPt * _docxPreviewScale;
    const bottomMarginPx = _docxBottomMarginPt * _docxPreviewScale;
    const rowPaddingPt = 8.0;
    const bodyLineHeightPt = 14.4;
    const footerHeightPx = 20 * _docxPreviewScale;
    final pageBottomPx = pageHeightPx - bottomMarginPx - footerHeightPx;
    var currentPage = 1;
    var usedHeight = topMarginPx + editorHeaderHeightPx;
    final pageNumbers = <int, int>{};
    final automaticStarts = <int, int>{};

    int linesFor(
      String text, {
      double fontPx = _docxBodyFontPt * _docxPreviewScale,
    }) => _estimatedLineCount(text, contentWidthPx - 14, fontSizePx: fontPx);
    double rowHeight(double minPt, int lineCount) =>
        math.max(minPt, lineCount * bodyLineHeightPt + rowPaddingPt) *
        _docxPreviewScale;

    final headingNames =
        blocks
            .where(
              (block) =>
                  block['type'] == 'heading' || block['type'] == 'section',
            )
            .map((block) => (block['title']?.toString() ?? '').toUpperCase())
            .toSet();
    if (objective.trim().isNotEmpty && !headingNames.contains('OBJETIVOS')) {
      usedHeight +=
          rowHeight(24, linesFor('OBJETIVOS')) +
          rowHeight(28, linesFor(objective));
    }
    if (methodology.trim().isNotEmpty &&
        !headingNames.contains('PROCEDIMENTOS METODOLÓGICOS')) {
      usedHeight +=
          rowHeight(24, linesFor('PROCEDIMENTOS METODOLÓGICOS')) +
          rowHeight(28, linesFor(methodology));
    }

    for (var index = 0; index < blocks.length; index++) {
      final block = blocks[index];
      if (block['type'] == 'pagebreak') {
        pageNumbers[index] = currentPage;
        currentPage++;
        usedHeight = topMarginPx;
        continue;
      }

      final blockHeight = estimateBlockHeight(block);
      if (usedHeight + blockHeight > pageBottomPx && usedHeight > topMarginPx) {
        currentPage++;
        automaticStarts[index] = currentPage;
        usedHeight = topMarginPx;
      }
      pageNumbers[index] = currentPage;
      final usablePageHeight = pageBottomPx - topMarginPx;
      final pagesUsed = math.max(1, (blockHeight / usablePageHeight).ceil());
      if (pagesUsed > 1) currentPage += pagesUsed - 1;
      final heightOnFinalPage =
          blockHeight - ((pagesUsed - 1) * usablePageHeight);
      usedHeight =
          (pagesUsed > 1 ? topMarginPx : usedHeight) + heightOnFinalPage;
    }

    return (pages: pageNumbers, automaticStarts: automaticStarts);
  }

  Widget _editorPaper({bool top = false, required Widget child}) => Center(
    child: Container(
      width: 758,
      padding: EdgeInsets.fromLTRB(20, top ? 44 : 0, 20, 0),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border(
          left: _EditorPaperMargin.edge,
          right: _EditorPaperMargin.edge,
          top: top ? _EditorPaperMargin.edge : BorderSide.none,
        ),
      ),
      child: child,
    ),
  );

  Widget _editorPageGap(int page, {Widget? manualControl}) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 9),
    child:
        manualControl ??
        Center(
          child: Text(
            'QUEBRA ESTIMADA · PÁGINA $page',
            style: const TextStyle(
              color: Color(0xFF4F46E5),
              fontSize: 10,
              fontWeight: FontWeight.w800,
              letterSpacing: .5,
            ),
          ),
        ),
  );

  String _plainRichText(String raw) {
    try {
      final parsed = jsonDecode(raw);
      if (parsed is List) {
        return Document.fromJson(parsed).toPlainText().trimRight();
      }
    } catch (_) {
      // Older saved blocks are plain text.
    }
    return raw;
  }
}

/// Lista as versões salvas de um plano, com consulta e escolha da versão a restaurar.
class _PlanHistoryDialog extends StatefulWidget {
  const _PlanHistoryDialog({
    required this.load,
    required this.onPreview,
    required this.canRestore,
  });

  final Future<List<Map<String, dynamic>>> Function() load;
  final Future<void> Function(int version) onPreview;
  final bool canRestore;

  @override
  State<_PlanHistoryDialog> createState() => _PlanHistoryDialogState();
}

class _PlanHistoryDialogState extends State<_PlanHistoryDialog> {
  late Future<List<Map<String, dynamic>>> _versions = widget.load();
  static final _time = DateFormat("dd/MM/yyyy 'às' HH:mm");

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Histórico de versões'),
    content: SizedBox(
      width: AppDialog.regular,
      child: FutureBuilder<List<Map<String, dynamic>>>(
        future: _versions,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const SizedBox(
              height: 140,
              child: LoadingState('Carregando versões salvas…'),
            );
          }
          if (snapshot.hasError) {
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Não foi possível carregar o histórico. ${userMessage(snapshot.error!)}',
                ),
                const SizedBox(height: 8),
                TextButton.icon(
                  onPressed: () => setState(() => _versions = widget.load()),
                  icon: const Icon(Icons.refresh),
                  label: const Text('Tentar novamente'),
                ),
              ],
            );
          }
          final versions = snapshot.data ?? const [];
          if (versions.isEmpty) {
            return const Text('Este plano ainda não tem versões salvas.');
          }
          return ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 420),
            child: ListView.separated(
              shrinkWrap: true,
              itemCount: versions.length,
              separatorBuilder: (_, _) => const Divider(height: 1),
              itemBuilder: (context, index) {
                final version = versions[index];
                final number = (version['numero'] as num).toInt();
                final current = version['atual'] == true;
                final at = DateTime.tryParse(
                  version['criadoEm']?.toString() ?? '',
                );
                final details = [
                  if (version['autor'] != null) version['autor'].toString(),
                  if (at != null) _time.format(at),
                ].join(' · ');
                return ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    current ? 'Versão $number · atual' : 'Versão $number',
                    style: TextStyle(
                      fontWeight: current ? FontWeight.w800 : FontWeight.w600,
                    ),
                  ),
                  subtitle: Text(
                    [
                      if (details.isNotEmpty) details,
                      if ((version['titulo'] ?? '').toString().isNotEmpty)
                        version['titulo'].toString(),
                    ].join('\n'),
                  ),
                  isThreeLine:
                      details.isNotEmpty &&
                      (version['titulo'] ?? '').toString().isNotEmpty,
                  trailing: Wrap(
                    spacing: 4,
                    children: [
                      IconButton(
                        tooltip: 'Ver páginas desta versão',
                        onPressed: () => widget.onPreview(number),
                        icon: const Icon(Icons.visibility_outlined),
                      ),
                      if (!current && widget.canRestore)
                        TextButton(
                          onPressed: () => Navigator.pop(context, number),
                          child: const Text('Restaurar'),
                        ),
                    ],
                  ),
                );
              },
            ),
          );
        },
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Fechar'),
      ),
    ],
  );
}

class _EditorPaperMargin extends StatelessWidget {
  const _EditorPaperMargin({this.top = false});

  static const edge = BorderSide(color: Color(0xFFD1D5DB));
  final bool top;

  @override
  Widget build(BuildContext context) => Center(
    child: Container(
      width: 758,
      height: 44,
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border(
          left: edge,
          right: edge,
          top: top ? edge : BorderSide.none,
          bottom: top ? BorderSide.none : edge,
        ),
      ),
    ),
  );
}
