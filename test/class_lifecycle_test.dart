import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_app/model/auth_user.dart';
import 'package:flutter_app/pages/home_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  testWidgets('Admin arquiva uma turma e a lista reflete o status salvo', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1280, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    var status = 'ATIVA';
    final client = MockClient((request) async {
      if (request.method == 'PUT' &&
          request.url.path == '/api/admin/users/turmas/7') {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        status = body['statusCicloVida'] as String;
        return http.Response('{}', 200);
      }
      final result = switch (request.url.path) {
        '/api/planos/turmas' => [
          {
            'id': 7,
            'nome': 'Turma Azul',
            'titularId': 5,
            'docenteTitular': 'Docente titular',
            'inicioLetivo': '2026-01-01',
            'fimLetivo': '2026-12-31',
            'statusCicloVida': status,
            'quantidadeAlunos': 0,
          },
        ],
        '/api/admin/users' => [
          {
            'id': 5,
            'nome': 'Docente titular',
            'email': 'titular@example.test',
            'perfil': 'DOCENTE_TITULAR',
            'status': 'ATIVO',
          },
        ],
        _ => [],
      };
      return http.Response(jsonEncode(result), 200);
    });
    addTearDown(client.close);
    await http.runWithClient(() async {
      await tester.pumpWidget(
        MaterialApp(
          home: HomePage(
            user: const AuthUser(
              id: 1,
              name: 'Admin',
              email: 'admin@example.test',
              profile: 'ADMIN',
              authorization: 'Bearer teste',
            ),
            onLogout: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ListTile, 'Minhas Turmas'));
      await tester.pumpAndSettle();
      expect(find.text('Ativa'), findsOneWidget);
      await tester.tap(find.text('Ver turma'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Editar turma'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(DropdownButtonFormField<String>));
      await tester.pumpAndSettle();
      expect(find.text('Planejada'), findsWidgets);
      expect(find.text('Encerrada'), findsWidgets);
      await tester.tap(find.text('Arquivada').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Salvar turma'));
      await tester.pumpAndSettle();
      expect(status, 'ARQUIVADA');
      expect(find.text('Arquivada'), findsOneWidget);
      expect(tester.takeException(), isNull);
    }, () => client);
  });
}
