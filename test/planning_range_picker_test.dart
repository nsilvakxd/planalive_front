import 'package:flutter/material.dart';
import 'package:flutter_app/widgets/planning_range_picker.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('O calendário confirma um período entre dois meses', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 540));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    DateTimeRange? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) {
              return TextButton(
                onPressed: () async {
                  result = await showDialog<DateTimeRange>(
                    context: context,
                    builder:
                        (_) => PlanningRangePicker(
                          initialRange: DateTimeRange(
                            start: DateTime(2026, 11, 3),
                            end: DateTime(2026, 11, 14),
                          ),
                        ),
                  );
                },
                child: const Text('Abrir calendário'),
              );
            },
          ),
        ),
      ),
    );
    await tester.tap(find.text('Abrir calendário'));
    await tester.pumpAndSettle();
    expect(find.text('03/11/2026'), findsOneWidget);
    Finder day(String label) => find.byWidgetPredicate(
      (widget) => widget is Text && widget.semanticsLabel == label,
    );
    await tester.tap(day('28/11/2026'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
      isNull,
    );
    await tester.tap(find.byTooltip('Próximo mês'));
    await tester.pumpAndSettle();
    expect(find.text('Dezembro'), findsOneWidget);
    expect(find.text('2026'), findsOneWidget);
    await tester.tap(day('02/12/2026'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Aplicar'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Aplicar'));
    await tester.pumpAndSettle();
    expect(result?.start, DateTime(2026, 11, 28));
    expect(result?.end, DateTime(2026, 12, 2));
  });
}
