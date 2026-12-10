import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_app/model/auth_user.dart';
import 'package:flutter_app/pages/home_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  testWidgets(
    'A turma abre a ficha do responsável com os alunos daquela sala',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final guardian = {
        'id': 8,
        'nome': 'Responsável de teste',
        'email': 'familia@example.test',
        'status': 'ATIVO',
        'turmas': [],
        'vinculos': [
          {
            'id': 15,
            'turmaId': 7,
            'turma': 'Turma Azul',
            'aluno': 'Aluno Azul',
          },
          {
            'id': 16,
            'turmaId': 9,
            'turma': 'Turma Verde',
            'aluno': 'Aluno Verde',
          },
        ],
      };
      final client = MockClient((request) async {
        final data = switch (request.url.path) {
          '/api/planos/turmas' => [
            {
              'id': 7,
              'nome': 'Turma Azul',
              'docenteTitular': 'Titular',
              'quantidadeAlunos': 1,
            },
          ],
          '/api/admin/users/turmas/7/responsaveis' => [
            {
              ...guardian,
              'vinculos': [(guardian['vinculos'] as List).first],
            },
          ],
          '/api/admin/users/responsaveis/8' => guardian,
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
                name: 'Titular',
                email: 'titular@example.test',
                profile: 'DOCENTE_TITULAR',
                authorization: 'Bearer teste',
              ),
              onLogout: () {},
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(ListTile, 'Minhas Turmas'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Ver turma'));
        await tester.pumpAndSettle();
        expect(find.text('Cadastrar responsável'), findsOneWidget);
        await tester.tap(find.text('Responsável de teste'));
        await tester.pumpAndSettle();
        expect(find.text('Aluno Azul').hitTestable(), findsOneWidget);
        expect(find.text('Aluno Verde'), findsNothing);
        expect(find.byTooltip('Editar aluno'), findsOneWidget);
        expect(find.byTooltip('Remover vínculo do aluno'), findsOneWidget);
      }, () => client);
    },
  );
}
