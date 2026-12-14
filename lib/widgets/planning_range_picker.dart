import 'package:flutter/material.dart';
import '../theme/app_theme.dart';
import 'package:intl/intl.dart';

class PlanningRangePicker extends StatefulWidget {
  const PlanningRangePicker({super.key, this.initialRange, this.lastDate});
  final DateTime? lastDate;

  final DateTimeRange? initialRange;

  @override
  State<PlanningRangePicker> createState() => _PlanningRangePickerState();
}

class _PlanningRangePickerState extends State<PlanningRangePicker> {
  static const _blue = Color(0xFF0847FF);
  static const _ink = Color(0xFF20253B);
  static const _muted = Color(0xFF676C80);
  static const _wash = Color(0xFFDCE6FF);
  static const _panel = Color(0xFFF2F3F5);
  DateTime get _firstMonth => DateTime(widget.lastDate == null ? 1900 : 2000);
  bool _typing = false;
  final _form = GlobalKey<FormState>();
  DateTime? _fromInput;
  DateTime? _toInput;

  Widget _input(String label, DateTime? value, bool first) => TextFormField(
    initialValue: value == null ? '' : _shortDate.format(value),
    decoration: InputDecoration(
      labelText: label,
      hintText: 'dd/mm/aaaa',
      border: const OutlineInputBorder(),
      errorMaxLines: 2,
    ),
    keyboardType: TextInputType.datetime,
    validator: (text) {
      final date = _shortDate.tryParseStrict(text?.trim() ?? '');
      if (first) {
        _fromInput = date;
      } else {
        _toInput = date;
      }
      if (date == null || _shortDate.format(date) != text?.trim()) {
        return 'Use o formato dd/mm/aaaa.';
      }
      if (date.isBefore(_firstMonth) || date.isAfter(widget.lastDate!)) {
        return 'Informe uma data entre 01/01/2000 e hoje.';
      }
      if (!first && _fromInput != null && date.isBefore(_fromInput!)) {
        return 'O fim deve ser igual ou posterior ao início.';
      }
      return null;
    },
  );
  void _applyInput() {
    if (_form.currentState!.validate()) {
      Navigator.pop(context, DateTimeRange(start: _fromInput!, end: _toInput!));
    }
  }

  DateTime get _lastMonth =>
      widget.lastDate == null
          ? DateTime(2100, 12)
          : DateTime(widget.lastDate!.year, widget.lastDate!.month);
  static final _shortDate = DateFormat('dd/MM/yyyy');
  static const _months = [
    'Janeiro',
    'Fevereiro',
    'Março',
    'Abril',
    'Maio',
    'Junho',
    'Julho',
    'Agosto',
    'Setembro',
    'Outubro',
    'Novembro',
    'Dezembro',
  ];
  static const _weekdays = ['Seg', 'Ter', 'Qua', 'Qui', 'Sex', 'Sáb', 'Dom'];

  final _today = DateUtils.dateOnly(DateTime.now());
  DateTime? _start;
  DateTime? _end;
  late DateTime _month;

  @override
  void initState() {
    super.initState();
    _start = widget.initialRange?.start;
    _end = widget.initialRange?.end;
    final initial = _start ?? _today;
    _month = DateTime(initial.year, initial.month);
  }

  void _select(DateTime day) {
    setState(() {
      final start = _start;
      if (start == null || _end != null) {
        _start = day;
        _end = null;
      } else if (day.isBefore(start)) {
        _start = day;
        _end = start;
      } else {
        _end = day;
      }
    });
  }

  void _navigate(int year, int month) {
    final target = DateTime(year, month);
    setState(() => _month = target.isAfter(_lastMonth) ? _lastMonth : target);
  }

  void _moveMonth(int offset) {
    setState(() => _month = DateTime(_month.year, _month.month + offset));
  }

  @override
  Widget build(BuildContext context) {
    final start = _start;
    final end = _end;
    final firstCell = _month.weekday - DateTime.monday;
    final days = DateUtils.getDaysInMonth(_month.year, _month.month);
    final weeks = (firstCell + days + 6) ~/ 7;
    return Dialog(
      backgroundColor: _panel,
      surfaceTintColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(AppSpace.lg),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      child: SizedBox(
        width: 378,
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_typing)
                Form(
                  key: _form,
                  child: Column(
                    children: [
                      const Text('Período de atividade'),
                      const SizedBox(height: AppSpace.lg),
                      _input('Início', start, true),
                      const SizedBox(height: AppSpace.lg),
                      _input('Fim', end, false),
                    ],
                  ),
                )
              else ...[
                Row(
                  children: [
                    IconButton(
                      style: IconButton.styleFrom(
                        backgroundColor: Colors.white,
                      ),
                      tooltip: 'Mês anterior',
                      onPressed:
                          _month.isAfter(_firstMonth)
                              ? () => _moveMonth(-1)
                              : null,
                      icon: const Icon(Icons.chevron_left),
                    ),
                    Expanded(
                      child: Wrap(
                        alignment: WrapAlignment.center,
                        spacing: 3,
                        runSpacing: 3,
                        children: [
                          _headerMenu(
                            tooltip: 'Selecionar mês',
                            label: _months[_month.month - 1],
                            selected: _month.month,
                            items:
                                _months
                                    .asMap()
                                    .entries
                                    .map(
                                      (entry) => PopupMenuItem(
                                        value: entry.key + 1,
                                        child: Text(entry.value),
                                      ),
                                    )
                                    .toList(),
                            onSelected:
                                (month) => _navigate(_month.year, month),
                          ),
                          _headerMenu(
                            tooltip: 'Selecionar ano',
                            label: '${_month.year}',
                            selected: _month.year,
                            items: [
                              for (
                                var year = _firstMonth.year;
                                year <= _lastMonth.year;
                                year++
                              )
                                PopupMenuItem(
                                  value: year,
                                  child: Text('$year'),
                                ),
                            ],
                            onSelected: (year) => _navigate(year, _month.month),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      style: IconButton.styleFrom(
                        backgroundColor: Colors.white,
                      ),
                      tooltip: 'Próximo mês',
                      onPressed:
                          _month.isBefore(_lastMonth)
                              ? () => _moveMonth(1)
                              : null,
                      icon: const Icon(Icons.chevron_right),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpace.md),
                Row(
                  children: [
                    for (final label in _weekdays)
                      Expanded(
                        child: Center(
                          child: Text(
                            label,
                            style: const TextStyle(
                              color: _ink,
                              fontSize: AppFont.caption,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                for (var week = 0; week < weeks; week++)
                  Row(
                    children: [
                      for (var weekday = 0; weekday < 7; weekday++)
                        Expanded(
                          child: _dayCell(
                            week * 7 + weekday - firstCell + 1,
                            days,
                          ),
                        ),
                    ],
                  ),
                const SizedBox(height: AppSpace.md),
                const Divider(height: 1),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(child: _dateSummary('Início', start)),
                    const SizedBox(width: AppSpace.sm),
                    Expanded(child: _dateSummary('Fim', end)),
                  ],
                ),
              ],
              const SizedBox(height: AppSpace.sm),
              Wrap(
                alignment: WrapAlignment.end,
                spacing: 8,
                children: [
                  if (widget.lastDate != null)
                    IconButton(
                      tooltip: _typing ? 'Mostrar calendário' : 'Digitar datas',
                      icon: Icon(
                        _typing ? Icons.calendar_month : Icons.edit_outlined,
                      ),
                      onPressed: () => setState(() => _typing = !_typing),
                    ),
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Cancelar'),
                  ),
                  FilledButton(
                    style: FilledButton.styleFrom(backgroundColor: _blue),
                    onPressed:
                        _typing
                            ? _applyInput
                            : start == null || end == null
                            ? null
                            : () => Navigator.pop(
                              context,
                              DateTimeRange(start: start, end: end),
                            ),
                    child: const Text('Aplicar'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _headerMenu({
    required String tooltip,
    required String label,
    required int selected,
    required List<PopupMenuEntry<int>> items,
    required ValueChanged<int> onSelected,
  }) => PopupMenuButton<int>(
    tooltip: tooltip,
    initialValue: selected,
    onSelected: onSelected,
    itemBuilder: (_) => items,
    child: Ink(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(6),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: AppSpace.sm),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            style: const TextStyle(
              color: _ink,
              fontSize: AppFont.body,
              fontWeight: FontWeight.w800,
            ),
          ),
          const Icon(Icons.arrow_drop_down, size: 15, color: _blue),
        ],
      ),
    ),
  );

  Widget _dateSummary(String label, DateTime? date) => DecoratedBox(
    decoration: BoxDecoration(
      color: Colors.white,
      border: Border.all(color: const Color(0xFFE4E8F0)),
      borderRadius: BorderRadius.circular(10),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(color: _muted, fontSize: AppFont.micro),
          ),
          Text(
            date == null ? 'Selecionar' : _shortDate.format(date),
            style: const TextStyle(
              color: _ink,
              fontSize: AppFont.label,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    ),
  );

  Widget _dayCell(int number, int daysInMonth) {
    final date = DateTime(_month.year, _month.month, number);
    if (number < 1 || number > daysInMonth) {
      return SizedBox(
        height: 39,
        child: Center(
          child: Text(
            '${date.day}',
            style: const TextStyle(
              color: Color(0xFF798497),
              fontSize: AppFont.label,
            ),
          ),
        ),
      );
    }

    final start = _start;
    final end = _end;
    final endpoint =
        DateUtils.isSameDay(date, start) || DateUtils.isSameDay(date, end);
    final inRange =
        start != null &&
        end != null &&
        !date.isBefore(start) &&
        !date.isAfter(end);
    final today = DateUtils.isSameDay(date, _today);
    return Padding(
      padding: const EdgeInsets.all(2),
      child: SizedBox(
        height: 35,
        child: Semantics(
          selected: inRange || endpoint,
          child: TextButton(
            onPressed:
                widget.lastDate != null && date.isAfter(widget.lastDate!)
                    ? null
                    : () => _select(date),
            style: TextButton.styleFrom(
              backgroundColor:
                  endpoint
                      ? _blue
                      : inRange
                      ? _wash
                      : Colors.white,
              foregroundColor:
                  endpoint
                      ? Colors.white
                      : inRange
                      ? _blue
                      : _ink,
              padding: EdgeInsets.zero,
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(6),
              ),
              side: today && !endpoint ? const BorderSide(color: _blue) : null,
            ),
            child: Text(
              '$number',
              semanticsLabel: _shortDate.format(date),
              style: const TextStyle(
                fontSize: AppFont.label,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
