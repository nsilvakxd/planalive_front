import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_quill/flutter_quill.dart'
    show FlutterQuillLocalizations;
import 'package:flutter_app/model/auth_user.dart';
import 'package:flutter_app/pages/home_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  testWidgets(
    'O editor vincula turma com nome longo e adiciona blocos pela barra',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1440, 1000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final saves = <Map<String, dynamic>>[];
      final client = MockClient((request) async {
        if (request.method == 'POST' && request.url.path == '/api/planos') {
          final draft = jsonDecode(request.body) as Map<String, dynamic>;
          saves.add(draft);
          if (saves.length == 1) return http.Response('{}', 500);
          return http.Response(
            jsonEncode({
              'id': 101,
              'title': draft['titulo'],
              'status': draft['status'],
              'className': 'Turma de teste',
              'salaAulaId': draft['salaAulaId'],
            }),
            201,
          );
        }
        return http.Response(switch (request.url.path) {
          '/api/planos/docentes' =>
            '[{"id":1,"nome":"Docente","perfil":"DOCENTE_TITULAR"}]',
          '/api/planos/turmas' =>
            '[{"id":7,"nome":"Turma de teste com um nome muito longo para caber inteiro na largura do painel de planejamento semanal","quantidadeAlunos":0,"podePublicar":true}]',
          _ => '[]',
        }, 200);
      });
      addTearDown(client.close);

      await http.runWithClient(() async {
        await tester.pumpWidget(
          MaterialApp(
            localizationsDelegates: const [
              GlobalMaterialLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              FlutterQuillLocalizations.delegate,
            ],
            home: HomePage(
              user: const AuthUser(
                id: 1,
                name: 'Docente',
                email: 'docente@example.test',
                profile: 'DOCENTE_TITULAR',
                authorization: 'Bearer teste',
              ),
              onLogout: () {},
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(ListTile, 'Planos de Aula'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Novo Plano Semanal'));
        await tester.pumpAndSettle();
        final editor = find.byType(Dialog);
        expect(
          find.descendant(of: editor, matching: find.text('Docente')),
          findsNothing,
        );
        expect(
          find.descendant(
            of: find.byType(ReorderableListView),
            matching: find.textContaining('Turma de teste'),
          ),
          findsNothing,
        );
        expect(find.text('CONTEÚDO'), findsNothing);
        expect(find.text('PLANEJAMENTO SEMANAL'), findsOneWidget);

        final detailsScroll =
            find.descendant(of: editor, matching: find.byType(ListView)).first;
        final scrollable =
            find
                .descendant(
                  of: detailsScroll,
                  matching: find.byType(Scrollable),
                )
                .first;
        await tester.enterText(
          find.byWidgetPredicate(
            (widget) =>
                widget is TextField &&
                widget.decoration?.labelText == 'Título do plano',
          ),
          'Planejamento da turma',
        );
        final teacherField = find.byWidgetPredicate(
          (widget) =>
              widget is TextField &&
              widget.decoration?.labelText == 'Professor(a)',
        );
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          teacherField,
          100,
          scrollable: scrollable,
        );
        await tester.enterText(teacherField, 'Docente');
        FocusManager.instance.primaryFocus?.unfocus();
        await tester.pumpAndSettle();
        final catalog = find.byWidgetPredicate(
          (widget) =>
              widget is IconButton &&
              widget.tooltip == 'Buscar e selecionar no catálogo BNCC',
        );
        await tester.scrollUntilVisible(catalog, 160, scrollable: scrollable);
        await tester.pumpAndSettle();
        await tester.tap(catalog);
        await tester.pumpAndSettle();
        expect(find.textContaining('Nenhum resultado'), findsOneWidget);
        await tester.enterText(
          find.widgetWithText(TextField, 'Buscar por código ou descrição'),
          'ef01lp01',
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Usar código digitado'));
        await tester.pumpAndSettle();

        final bnccField = find.byWidgetPredicate(
          (widget) =>
              widget is TextField &&
              widget.decoration?.labelText == 'Habilidades BNCC (códigos)',
        );
        expect(
          tester.widget<TextField>(bnccField).controller!.text,
          'EF01LP01',
        );
        await tester.tap(find.text('Imagem'));
        await tester.pumpAndSettle();
        expect(find.text('Anexar imagem').hitTestable(), findsOneWidget);

        await tester.tap(find.text('Vincular turma'));
        await tester.pumpAndSettle();
        await tester.tap(
          find.widgetWithText(
            SimpleDialogOption,
            'Turma de teste com um nome muito longo para caber inteiro na largura do painel de planejamento semanal',
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.textContaining('Turma vinculada: Turma de teste'),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);

        final canvas = find.byType(ReorderableListView);
        final initialCount =
            tester.widget<ReorderableListView>(canvas).itemCount;
        for (final label in ['Título', 'Texto']) {
          await tester.tap(
            find.widgetWithText(OutlinedButton, label).hitTestable(),
          );
          await tester.pumpAndSettle();
        }
        expect(
          tester.widget<ReorderableListView>(canvas).itemCount,
          initialCount + 2,
        );
        expect(tester.takeException(), isNull);
        await tester.tap(find.widgetWithText(OutlinedButton, 'Imagem'));
        await tester.pumpAndSettle();
        expect(
          tester.widget<ReorderableListView>(canvas).itemCount,
          initialCount + 3,
        );
        await tester.tap(find.widgetWithText(FilledButton, 'Publicar'));
        await tester.pumpAndSettle();
        expect(
          find.textContaining('Não foi possível publicar o plano'),
          findsOneWidget,
        );
        expect(saves.single['salaAulaId'], 7);
        expect(saves.single['status'], 'PUBLICADO');
        await tester.tap(find.widgetWithText(FilledButton, 'Publicar'));
        await tester.pumpAndSettle();
        expect(saves, hasLength(2));
        expect(find.text('PLANEJAMENTO DA TURMA'), findsOneWidget);
        expect(tester.takeException(), isNull);
      }, () => client);
    },
  );
}
