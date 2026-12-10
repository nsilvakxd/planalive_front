import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_app/model/auth_user.dart';
import 'package:flutter_app/services/lesson_plan_pdf_service.dart';
import 'package:flutter_app/services/lesson_plan_service.dart';
import 'package:flutter_app/widgets/image_block_editor.dart';
import 'package:flutter_app/widgets/plan_block_image.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

final _samplePng = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAIAAAADCAYAAAC56t6BAAAAFUlEQVR4nGM0iFpTz8DAwMAEIlAYACmfAbtrG/IaAAAAAElFTkSuQmCC',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Imagem da biblioteca é reutilizada e redimensionada no bloco', (
    tester,
  ) async {
    const user = AuthUser(
      id: 1,
      name: 'Docente',
      email: 'docente@example.test',
      profile: 'DOCENTE_TITULAR',
      authorization: 'Bearer teste',
    );
    final service = LessonPlanService();
    final block = <String, dynamic>{'type': 'image'};
    final requested = <String>[];
    final client = MockClient((request) async {
      requested.add(request.url.path);
      return request.url.path.endsWith('/7')
          ? http.Response.bytes(_samplePng, 200)
          : http.Response('[{"id":7,"nome":"atividade.png"}]', 200);
    });
    addTearDown(client.close);
    await http.runWithClient(() async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder:
                  (_, refresh) => ImageBlockEditor(
                    block: block,
                    user: user,
                    service: service,
                    onChanged:
                        (changes) => refresh(() => block.addAll(changes)),
                    onUploadStateChanged: (_) {},
                  ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Biblioteca de imagens'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('atividade.png'));
      await tester.pumpAndSettle();
      expect(block['mediaId'], 7);
      expect(find.byType(PlanBlockImage), findsOneWidget);
      expect(find.text('Largura da imagem • 70%'), findsOneWidget);
      tester.widget<Slider>(find.byType(Slider)).onChanged!(45);
      await tester.pumpAndSettle();
      expect(block['imageWidth'], 45);
      expect(find.text('Largura da imagem • 45%'), findsOneWidget);
      expect(requested.where((path) => path == '/api/imagens/7').length, 1);
    }, () => client);
  });

  test('PDF carrega uma vez a imagem compartilhada por dois blocos', () async {
    final loads = <int>[];
    final bytes = await LessonPlanPdfService().buildPdf(
      {
        'title': 'Plano de teste',
        'blocks': [
          {'type': 'image', 'mediaId': 7, 'imageWidth': 35},
          {'type': 'image', 'mediaId': 7, 'imageWidth': 75},
        ],
      },
      loadImage: (id) async {
        loads.add(id);
        return _samplePng;
      },
    );
    expect(loads, [7]);
    expect(ascii.decode(bytes.take(4).toList()), '%PDF');
    expect(latin1.decode(bytes), matches(RegExp(r'/Subtype\s*/Image')));
  });

  test('O PDF da prévia separa os blocos em duas folhas na quebra manual', () async {
    final bytes = await LessonPlanPdfService().buildPdf(
      {
        'title': 'Plano semanal',
        'blocks': [
          {'type': 'text', 'value': 'Primeira atividade'},
          {'type': 'pagebreak'},
          {'type': 'text', 'value': 'Segunda atividade'},
        ],
      },
      loadImage: (_) async => throw StateError('Sem imagens neste plano'),
    );
    expect(RegExp(r'/Type\s*/Page\b').allMatches(latin1.decode(bytes)).length, 2);
  });
}
