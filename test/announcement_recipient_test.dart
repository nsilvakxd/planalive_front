import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_app/model/auth_user.dart';
import 'package:flutter_app/pages/home_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  testWidgets('Professor envia comunicado somente ao responsável escolhido', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1280, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final sent = <Map<String, dynamic>>[];
    final client = MockClient((request) async {
      if (request.method == 'POST' && request.url.path == '/api/comunicados') {
        sent.add(jsonDecode(request.body) as Map<String, dynamic>);
        return http.Response('{}', 201);
      }
      final data = switch (request.url.path) {
        '/api/planos/turmas' => [
          {'id': 7, 'nome': 'Turma Azul', 'quantidadeAlunos': 2},
        ],
        '/api/comunicados/turmas/7/destinatarios' => [
          {'id': 8, 'nome': 'Ana Responsável'},
          {'id': 9, 'nome': 'Bruno Responsável'},
        ],
        _ => [],
      };
      return http.Response(
        jsonEncode(data),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    });
    addTearDown(client.close);

    await http.runWithClient(() async {
      await tester.pumpWidget(
        MaterialApp(
          home: HomePage(
            user: const AuthUser(
              id: 1,
              name: 'Docente titular',
              email: 'docente@example.test',
              profile: 'DOCENTE_TITULAR',
              authorization: 'Bearer teste',
            ),
            onLogout: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ListTile, 'Comunicados'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Novo Comunicado'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Título'),
        'Reunião',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Conteúdo'),
        'Podemos conversar amanhã?',
      );
      await tester.tap(find.byType(DropdownButtonFormField<int>).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Turma Azul').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Salvar'));
      await tester.pumpAndSettle();
      expect(sent, isEmpty);
      expect(
        find.text('Confirme para quem deseja enviar o comunicado.'),
        findsOneWidget,
      );

      final recipient = find.byType(DropdownButtonFormField<int>).last;
      await tester.tap(recipient);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ana Responsável').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Salvar'));
      await tester.pumpAndSettle();
      expect(sent.single, {
        'titulo': 'Reunião',
        'conteudo': 'Podemos conversar amanhã?',
        'salaAulaId': 7,
        'responsavelId': 8,
      });
      expect(find.text('Comunicado salvo.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    }, () => client);
  });
}
