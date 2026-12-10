import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_app/main.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  testWidgets('PlanAlive apresenta o formulário de login', (tester) async {
    await tester.pumpWidget(const MainApp());

    expect(find.text('PLANALIVE'), findsOneWidget);
    expect(find.text('E-mail'), findsOneWidget);
    expect(find.text('Senha'), findsOneWidget);
    expect(find.text('Entrar'), findsOneWidget);
  });

  testWidgets('Responsável entra com JWT e vê os dados da sua turma', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1280, 1100));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final requests = <String>[];
    const headers = {'content-type': 'application/json; charset=utf-8'};
    final client = MockClient((request) async {
      final path = request.url.path;
      requests.add(path);
      if (path == '/api/auth/login') {
        expect(request.headers['authorization'], startsWith('Basic '));
        return http.Response(
          jsonEncode({
            'id': 9,
            'nome': 'Família de teste',
            'email': 'familia@example.test',
            'perfil': 'RESPONSAVEL',
            'token': 'token-do-teste',
          }),
          200,
          headers: headers,
        );
      }
      expect(request.headers['authorization'], 'Bearer token-do-teste');
      final payload = switch (path) {
        '/api/planos' => [
          {
            'id': 3,
            'title': 'Plano da turma',
            'subject': 'Matemática',
            'createdAt': '2026-12-03T11:02:35.328194',
            'status': 'PUBLICADO',
          },
        ],
        '/api/planos/turmas' => [
          {'id': 6, 'nome': 'Turma Horizonte'},
        ],
        '/api/comunicados' => [
          {
            'id': 12,
            'title': 'Comunicado individual',
            'body': 'Mensagem para sua família.',
            'type': 'Responsável',
            'targetClass': 'Turma Horizonte',
            'salaAulaId': 6,
            'responsavelId': 9,
          },
          {
            'id': 11,
            'title': 'Reunião da turma',
            'body': 'Encontro nesta semana.',
            'by': 'Docente',
            'when': '2026-12-01T10:00:00',
            'type': 'Turma',
            'targetClass': 'Turma Horizonte',
            'salaAulaId': 6,
            'podeEditar': false,
          },
        ],
        _ => throw StateError('Rota inesperada: $path'),
      };
      return http.Response(jsonEncode(payload), 200, headers: headers);
    });
    addTearDown(client.close);

    await http.runWithClient(() async {
      await tester.pumpWidget(const MainApp());
      await tester.enterText(
        find.byType(TextFormField).at(0),
        'familia@example.test',
      );
      await tester.enterText(find.byType(TextFormField).at(1), 'SenhaDeTeste');
      await tester.tap(find.text('Entrar'));
      await tester.pumpAndSettle();

      expect(
        requests,
        containsAll([
          '/api/auth/login',
          '/api/planos/turmas',
          '/api/comunicados',
        ]),
      );
      expect(find.text('Família de teste'), findsWidgets);
      expect(find.text('Turma Horizonte'), findsWidgets);
      expect(find.text('Reunião da turma'), findsWidgets);
      expect(find.textContaining('03/12/2026'), findsWidgets);
      expect(find.textContaining('T11:02:35'), findsNothing);
      final unread = find.byWidgetPredicate(
        (widget) =>
            widget is Semantics &&
            widget.properties.label == '2 comunicados não lidos',
      );
      expect(unread, findsOneWidget);
      await tester.tap(find.widgetWithText(ListTile, 'Comunicados'));
      await tester.pumpAndSettle();
      expect(unread, findsNothing);
      expect(find.text('Comunicado individual'), findsWidgets);
      await tester.pumpWidget(const SizedBox.shrink());
      expect(find.text('Família Rodrigues'), findsNothing);
    }, () => client);
  });
}
