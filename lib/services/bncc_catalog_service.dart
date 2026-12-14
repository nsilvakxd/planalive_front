import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../model/auth_user.dart';

class BnccCatalogService {
  static const _configured = String.fromEnvironment('PLANALIVE_API_URL');
  static String get _base =>
      _configured.isNotEmpty
          ? _configured
          : (!kIsWeb && defaultTargetPlatform == TargetPlatform.android
              ? 'http://10.0.2.2:8080'
              : 'http://localhost:8080');
  Future<List<Map<String, dynamic>>> forClass(AuthUser user, int room) async {
    final response = await http
        .get(
          Uri.parse('$_base/api/bncc/turmas/$room'),
          headers: {'Authorization': user.authorization},
        )
        .timeout(const Duration(seconds: 12));
    if (response.statusCode != 200) {
      throw Exception(
        'Não foi possível consultar a BNCC da turma (${response.statusCode}).',
      );
    }
    final linked =
        (jsonDecode(utf8.decode(response.bodyBytes)) as List)
            .cast<Map<String, dynamic>>();
    final all = await search(user, '', complete: true);
    final byCode = {for (final i in linked) i['codigo']: i};
    for (final reference in all) {
      final code = reference['codigo'];
      final row = byCode.putIfAbsent(
        code,
        () => <String, dynamic>{
          'codigo': code,
          'catalogOnly': true,
          'rascunhos': 0,
          'publicados': 0,
        },
      );
      row['descricao'] = reference['descricao'];
    }
    return byCode.values.toList();
  }

  Future<void> saveForClass(
    AuthUser user,
    int room,
    Map<String, dynamic> data,
  ) async {
    final response = await http
        .put(
          Uri.parse('$_base/api/bncc/turmas/$room'),
          headers: {
            'Authorization': user.authorization,
            'Content-Type': 'application/json',
          },
          body: jsonEncode(data),
        )
        .timeout(const Duration(seconds: 12));
    if (response.statusCode == 409) {
      throw Exception(
        'Código duplicado ou alterado em outra sessão. Atualize a lista.',
      );
    }
    if (response.statusCode != 200) {
      throw Exception(
        'Não foi possível salvar a BNCC da turma (${response.statusCode}).',
      );
    }
  }

  Future<List<Map<String, dynamic>>> search(
    AuthUser user,
    String query, {
    bool complete = false,
  }) async {
    final uri = Uri.parse(
      '$_base/api/bncc',
    ).replace(queryParameters: {'q': query, if (complete) 'completo': 'true'});
    final response = await http
        .get(uri, headers: {'Authorization': user.authorization})
        .timeout(const Duration(seconds: 12));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception(
        'Falha ao consultar catálogo BNCC (${response.statusCode}).',
      );
    }
    return (jsonDecode(utf8.decode(response.bodyBytes)) as List)
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
  }

  Future<void> create(
    AuthUser user, {
    required String code,
    required String description,
    String? category,
    String? stage,
  }) async {
    final response = await http
        .post(
          Uri.parse('$_base/api/bncc'),
          headers: {
            'Authorization': user.authorization,
            'Content-Type': 'application/json',
          },
          body: jsonEncode({
            'codigo': code,
            'descricao': description,
            'categoria': category,
            'etapa': stage,
          }),
        )
        .timeout(const Duration(seconds: 12));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('Falha ao salvar item BNCC (${response.statusCode}).');
    }
  }

  Future<int> importOfficial(AuthUser user, String data) async {
    final json = jsonDecode(data);
    if (json is! List || json.isEmpty) {
      throw const FormatException('Informe uma lista JSON de habilidades.');
    }
    final response = await http
        .post(
          Uri.parse('$_base/api/bncc/importar'),
          headers: {
            'Authorization': user.authorization,
            'Content-Type': 'application/json',
          },
          body: jsonEncode(json),
        )
        .timeout(const Duration(seconds: 60));
    if (response.statusCode != 200) {
      if (response.statusCode == 409) {
        throw Exception(
          'A lista contém um código protegido ou já cadastrado. Nenhuma alteração foi salva.',
        );
      }
      throw Exception('Falha ao importar a BNCC (${response.statusCode}).');
    }
    return jsonDecode(utf8.decode(response.bodyBytes)) as int;
  }
}
