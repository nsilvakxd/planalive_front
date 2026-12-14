part of '../home_page.dart';

extension _SharedUiPart on _HomePageState {
  Widget _sectionCard({
    required String title,
    required Widget child,
    String? action,
    VoidCallback? onAction,
  }) => Material(
    color: Colors.white,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(16),
      side: const BorderSide(color: Color(0xFFEDEDF3)),
    ),
    child: Padding(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontSize: AppFont.body,
                    fontWeight: FontWeight.w700,
                    color: _ink,
                  ),
                ),
              ),
              if (action != null)
                TextButton(
                  onPressed: onAction,
                  child: Text(
                    action,
                    style: const TextStyle(
                      fontSize: AppFont.micro,
                      color: _purple,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: AppSpace.sm),
          child,
        ],
      ),
    ),
  );

  Widget _status(String text) {
    final positive =
        text == 'Publicado' ||
        text == 'Finalizado' ||
        text == 'Ativo' ||
        text == 'Novo';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: positive ? const Color(0xFFEAF7F1) : const Color(0xFFFFF4E6),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: AppFont.micro,
          fontWeight: FontWeight.w700,
          color: positive ? const Color(0xFF25855F) : const Color(0xFFAF741D),
        ),
      ),
    );
  }

  Widget _headingLayout({
    required Widget heading,
    required List<Widget> actions,
    double minInlineWidth = 540,
  }) {
    if (actions.isEmpty) return heading;
    return LayoutBuilder(
      builder: (context, constraints) {
        final inline = constraints.maxWidth >= minInlineWidth;
        final buttons = Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          alignment: inline ? WrapAlignment.end : WrapAlignment.start,
          children: actions,
        );
        if (!inline) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [heading, const SizedBox(height: AppSpace.md), buttons],
          );
        }
        return Row(
          children: [
            Expanded(child: heading),
            const SizedBox(width: AppSpace.lg),
            buttons,
          ],
        );
      },
    );
  }

  Widget _headingText(String title, String subtitle) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        title,
        style: const TextStyle(
          fontSize: AppFont.display,
          fontWeight: FontWeight.w700,
          color: Color(0xFF111827),
        ),
      ),
      const SizedBox(height: 5),
      Text(
        subtitle,
        style: const TextStyle(
          fontSize: AppFont.caption,
          height: 1.4,
          color: Color(0xFF6B7280),
        ),
      ),
    ],
  );

  ButtonStyle _pageActionStyle({Color color = const Color(0xFF4F46E5)}) =>
      FilledButton.styleFrom(
        backgroundColor: color,
        foregroundColor: Colors.white,
        minimumSize: const Size(0, 44),
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpace.lg,
          vertical: 10,
        ),
        textStyle: Theme.of(context).textTheme.labelLarge?.copyWith(
          fontSize: AppFont.label,
          fontWeight: FontWeight.w600,
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      );

  Widget _pageHeading(
    String title,
    String subtitle,
    String? action,
    IconData? icon,
    VoidCallback? onPressed,
  ) => _headingLayout(
    heading: _headingText(title, subtitle),
    actions: [
      if (action != null && icon != null)
        FilledButton.icon(
          onPressed: onPressed,
          icon: Icon(icon, size: 18),
          label: Text(action),
          style: _pageActionStyle(),
        ),
    ],
  );

  Widget _smallMetric(
    String title,
    String value,
    IconData icon,
    Color color,
  ) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 17, vertical: AppSpace.md),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(22),
      border: Border.all(color: const Color(0xFFF3F4F6)),
      boxShadow: const [BoxShadow(color: Color(0x08000000), blurRadius: 10)],
    ),
    child: Row(
      children: [
        Container(
          width: 43,
          height: 43,
          decoration: BoxDecoration(
            color: color.withValues(alpha: .08),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Icon(icon, color: color, size: 21),
        ),
        const SizedBox(width: AppSpace.md),
        Expanded(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title.toUpperCase(),
                style: const TextStyle(
                  fontSize: AppFont.micro,
                  fontWeight: FontWeight.w800,
                  letterSpacing: .5,
                  color: Color(0xFF6B7280),
                ),
              ),
              Text(
                value,
                style: const TextStyle(
                  fontSize: AppFont.headline,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF111827),
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );

  Widget _searchField(String hint, ValueChanged<String> onChanged) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 18, vertical: AppSpace.xs),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: const Color(0xFFF3F4F6)),
      boxShadow: const [BoxShadow(color: Color(0x08000000), blurRadius: 10)],
    ),
    child: Row(
      children: [
        const Icon(Icons.search, size: 20, color: Color(0xFF9CA3AF)),
        const SizedBox(width: 11),
        Expanded(
          child: TextField(
            onChanged: onChanged,
            decoration: InputDecoration(
              hintText: hint,
              border: InputBorder.none,
              hintStyle: const TextStyle(
                fontSize: AppFont.caption,
                color: AppColors.subtle,
              ),
            ),
          ),
        ),
      ],
    ),
  );

  Widget _peopleTable({
    required List<String> headers,
    required List<List<Widget>> rows,
    String empty = 'Nenhum registro para exibir.',
  }) => Container(
    width: double.infinity,
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(22),
      border: Border.all(color: const Color(0xFFF3F4F6)),
      boxShadow: const [BoxShadow(color: Color(0x08000000), blurRadius: 10)],
    ),
    child: LayoutBuilder(
      builder: (context, constraints) {
        if (rows.isEmpty) {
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 28),
            child: Text(
              empty,
              style: const TextStyle(
                fontSize: AppFont.body,
                color: Color(0xFF6B7280),
              ),
            ),
          );
        }
        final tableWidth =
            constraints.maxWidth < 720 ? 720.0 : constraints.maxWidth;
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: SizedBox(
            width: tableWidth,
            child: DataTable(
              dataRowMinHeight: 52,
              dataRowMaxHeight: double.infinity,
              headingRowColor: WidgetStateProperty.all(const Color(0xFFF9FAFB)),
              headingTextStyle: const TextStyle(
                fontSize: AppFont.micro,
                fontWeight: FontWeight.w800,
                letterSpacing: .5,
                color: Color(0xFF6B7280),
              ),
              dataTextStyle: const TextStyle(
                fontSize: AppFont.label,
                color: Color(0xFF374151),
              ),
              columnSpacing: 24,
              horizontalMargin: 22,
              columns:
                  headers
                      .map(
                        (h) => DataColumn(
                          columnWidth: const FlexColumnWidth(),
                          label: Text(h.toUpperCase()),
                        ),
                      )
                      .toList(),
              rows:
                  rows
                      .map(
                        (cells) => DataRow(
                          cells: cells.map((w) => DataCell(w)).toList(),
                        ),
                      )
                      .toList(),
            ),
          ),
        );
      },
    ),
  );

  String _displayDateTime(String raw) {
    final value = DateTime.tryParse(raw);
    return value == null ? raw : DateFormat('dd/MM/yyyy HH:mm').format(value);
  }

  Future<Map<String, String>?> _formDialog(
    String title,
    List<(String, String)> fields, {
    Map<String, String>? initial,
    bool selectRoom = false,
  }) async {
    int? roomId;
    final formKey = GlobalKey<FormState>();
    final controllers = <String, TextEditingController>{
      for (final f in fields)
        f.$1: TextEditingController(text: initial?[f.$1] ?? ''),
    };
    final result = await showDialog<Map<String, String>>(
      context: context,
      builder:
          (context) => AlertDialog(
            title: Text(title),
            content: SizedBox(
              width: AppDialog.wide,
              child: SingleChildScrollView(
                child: Form(
                  key: formKey,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (final f in fields) ...[
                        if (f.$1 == 'password') _passwordGuidance(context),
                        if (f.$1 == 'email')
                          AccountEmailFields(
                            initial: initial?['email'] ?? '',
                            onChanged:
                                (value) => controllers['email']!.text = value,
                          )
                        else
                          Padding(
                            padding: const EdgeInsets.only(bottom: AppSpace.md),
                            child: TextFormField(
                              controller: controllers[f.$1],
                              validator:
                                  (value) =>
                                      f.$1 != 'password' &&
                                              (value ?? '').trim().isEmpty
                                          ? 'Preencha este campo.'
                                          : f.$1 == 'password' &&
                                              !_validInitialPassword(
                                                value ?? '',
                                              )
                                          ? 'Digite uma senha que atenda aos critérios acima.'
                                          : null,
                              obscureText: f.$1 == 'password',
                              minLines:
                                  [
                                        'body',
                                        'objective',
                                        'methodology',
                                      ].contains(f.$1)
                                      ? 3
                                      : 1,
                              maxLines:
                                  [
                                        'body',
                                        'objective',
                                        'methodology',
                                      ].contains(f.$1)
                                      ? 5
                                      : 1,
                              decoration: InputDecoration(
                                labelText: f.$2,
                                border: const OutlineInputBorder(),
                              ),
                            ),
                          ),
                      ],
                      if (selectRoom)
                        DropdownButtonFormField<int>(
                          decoration: const InputDecoration(
                            labelText: 'Turma do aluno',
                          ),
                          isExpanded: true,
                          items: [
                            for (final room in _planClasses)
                              DropdownMenuItem(
                                value: (room['id'] as num).toInt(),
                                child: Text('${room['nome']}'),
                              ),
                          ],
                          validator:
                              (value) =>
                                  value == null ? 'Selecione uma turma.' : null,
                          onChanged: (value) => roomId = value,
                        ),
                    ],
                  ),
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Cancelar'),
              ),
              FilledButton(
                onPressed: () {
                  if (!formKey.currentState!.validate()) return;
                  Navigator.pop(context, {
                    for (final e in controllers.entries)
                      e.key:
                          e.key == 'password'
                              ? e.value.text
                              : e.value.text.trim(),
                    if (roomId != null) 'roomId': '$roomId',
                  });
                },
                child: const Text('Salvar'),
              ),
            ],
          ),
    );
    for (final c in controllers.values) {
      c.dispose();
    }
    return result;
  }

  Future<bool> _confirm(String title, String message) async =>
      await showDialog<bool>(
        context: context,
        builder:
            (context) => AlertDialog(
              title: Text(title),
              content: Text(message),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context, false),
                  child: const Text('Cancelar'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(context, true),
                  style: FilledButton.styleFrom(
                    backgroundColor: Colors.redAccent,
                  ),
                  child: const Text('Excluir'),
                ),
              ],
            ),
      ) ??
      false;
}
