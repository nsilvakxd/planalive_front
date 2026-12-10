import 'package:flutter/material.dart';
import 'package:flutter_app/model/auth_user.dart';
import 'package:flutter_app/pages/home_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  testWidgets('Ações da listagem de planos cabem em uma tela estreita', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(360, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final client = MockClient((_) async => http.Response('[]', 200));
    addTearDown(client.close);

    await http.runWithClient(() async {
      await tester.pumpWidget(
        MaterialApp(
          home: HomePage(
            user: const AuthUser(
              id: 1,
              name: 'Docente',
              email: 'docente@example.test',
              profile: 'DOCENTE_AUXILIAR',
              authorization: 'Bearer teste',
            ),
            onLogout: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Ativar escala de cinza'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Desativar escala de cinza'), findsOneWidget);
      await tester.tap(find.byTooltip('Desativar escala de cinza'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Ativar escala de cinza'), findsOneWidget);
      await tester.tap(find.byTooltip('Abrir menu'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ListTile, 'Planos de Aula'));
      await tester.pumpAndSettle();
      expect(find.text('Novo Plano Semanal').hitTestable(), findsOneWidget);
      expect(
        find.text('Importar Portfólio do Titular').hitTestable(),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    }, () => client);
  });

  testWidgets('Cadastros exibem e validam os critérios da senha inicial', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1280, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final client = MockClient((_) async => http.Response('[]', 200));
    addTearDown(client.close);

    await http.runWithClient(() async {
      await tester.pumpWidget(
        MaterialApp(
          home: HomePage(
            user: const AuthUser(
              id: 1,
              name: 'Administrador',
              email: 'admin@example.test',
              profile: 'ADMIN',
              authorization: 'Bearer teste',
            ),
            onLogout: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      for (final cadastro in [
        ('Docentes', 'Cadastrar Docente', 'Criar acesso'),
        ('Gerenciar Responsáveis', 'Cadastrar responsável', 'Salvar'),
      ]) {
        await tester.tap(find.widgetWithText(ListTile, cadastro.$1));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(FilledButton, cadastro.$2));
        await tester.pumpAndSettle();
        final criteria = find.textContaining('Use de 8 a 100 caracteres');
        expect(criteria, findsOneWidget);
        expect(
          tester.getTopLeft(criteria).dy,
          lessThan(tester.getTopLeft(find.text('Senha inicial')).dy),
        );
        await tester.tap(find.widgetWithText(FilledButton, cadastro.$3));
        await tester.pumpAndSettle();
        expect(
          find.text('Digite uma senha que atenda aos critérios acima.'),
          findsOneWidget,
        );
        if (cadastro.$1 == 'Docentes') {
          expect(find.text('Período de atuação'), findsNothing);
          await tester.tap(find.byType(DropdownButtonFormField<String>));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Substituto').last);
          await tester.pumpAndSettle();
          expect(find.text('Turma de atuação'), findsOneWidget);
          await tester.tap(find.text('Período de atuação'));
          await tester.pumpAndSettle();
          expect(find.text('Aplicar'), findsOneWidget);
          await tester.tap(find.text('Cancelar').last);
          await tester.pumpAndSettle();
        }
        await tester.tap(find.widgetWithText(TextButton, 'Cancelar'));
        await tester.pumpAndSettle();
      }
    }, () => client);
  });
}
