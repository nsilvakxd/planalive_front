import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../model/auth_user.dart';

String accountStatusLabel(String? status) => switch (status) {
  'ATIVO' => 'Ativo',
  'SUSPENSO' => 'Suspenso',
  'INATIVO' => 'Inativo',
  'EXCLUIDO' => 'Excluída',
  _ => 'Indefinido',
};

class AdminUserService {
  static const _configuredBaseUrl = String.fromEnvironment('PLANALIVE_API_URL');
  static String get _baseUrl {
    if (_configuredBaseUrl.isNotEmpty) return _configuredBaseUrl;
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      return 'http://10.0.2.2:8080';
    }
    return 'http://localhost:8080';
  }

  Future<dynamic> _request(
    AuthUser user,
    String method,
    String path, {
    Map<String, dynamic>? body,
  }) async {
    final request = http.Request(
      method,
      Uri.parse('$_baseUrl/api/admin/users$path'),
    )..headers['Authorization'] = user.authorization;
    if (body != null) {
      request.headers['Content-Type'] = 'application/json';
      request.body = jsonEncode(body);
    }
    final response = await request
        .send()
        .then(http.Response.fromStream)
        .timeout(const Duration(seconds: 12));
    _ensureSuccess(response);
    if (response.bodyBytes.isEmpty) return null;
    return jsonDecode(utf8.decode(response.bodyBytes));
  }

  Future<List<Map<String, dynamic>>> activities(AuthUser user) async {
    final rows = <Map<String, dynamic>>[];
    while (true) {
      final cursor = rows.isEmpty ? '' : '?antes=${rows.last['id']}';
      final batch =
          (await _request(user, 'GET', '/atividades$cursor') as List)
              .cast<Map<String, dynamic>>();
      if (batch.isNotEmpty &&
          rows.isNotEmpty &&
          batch.first['id'] >= rows.last['id']) {
        throw const FormatException('Página de atividades repetida.');
      }
      rows.addAll(batch);
      if (batch.length < 250) return rows;
    }
  }

  Future<Map<String, dynamic>> guardian(AuthUser user, int id) async =>
      Map<String, dynamic>.from(
        await _request(user, 'GET', '/responsaveis/$id') as Map,
      );

  Future<List<Map<String, dynamic>>> classGuardians(
    AuthUser user,
    int id,
  ) async =>
      (await _request(user, 'GET', '/turmas/$id/responsaveis') as List)
          .cast<Map<String, dynamic>>();

  Future<void> editAccount(
    AuthUser user,
    int id,
    String name, {
    required bool guardian,
    required String email,
  }) async {
    await _request(
      user,
      'PUT',
      guardian ? '/responsaveis/$id' : '/$id',
      body: {'nome': name, 'email': email},
    );
  }

  Future<void> deleteAccount(AuthUser user, int id) async {
    await _request(user, 'DELETE', '/$id');
  }

  Future<void> editStudent(
    AuthUser user,
    int guardianId,
    int roomId,
    int linkId,
    String name,
  ) async {
    await _request(
      user,
      'PUT',
      '/responsaveis/$guardianId/turmas/$roomId/vinculos/$linkId',
      body: {'aluno': name},
    );
  }

  Future<void> removeGuardianLink(
    AuthUser user,
    int guardianId,
    int roomId, {
    int? linkId,
  }) async {
    final suffix = linkId == null ? '' : '/vinculos/$linkId';
    await _request(
      user,
      'DELETE',
      '/responsaveis/$guardianId/turmas/$roomId$suffix',
    );
  }

  Future<void> deleteClass(AuthUser user, int id) async {
    await _request(user, 'DELETE', '/turmas/$id');
  }

  Future<List<Map<String, String>>> listTeachers(AuthUser admin) async {
    final response = await http
        .get(
          Uri.parse('$_baseUrl/api/admin/users'),
          headers: {
            'Authorization': admin.authorization,
            'Content-Type': 'application/json',
          },
        )
        .timeout(const Duration(seconds: 12));
    _ensureSuccess(response);
    final rows = jsonDecode(utf8.decode(response.bodyBytes)) as List<dynamic>;
    return rows
        .cast<Map<String, dynamic>>()
        .where((row) => (row['perfil'] as String).startsWith('DOCENTE_'))
        .map(
          (row) => {
            'id': '${row['id']}',
            'name': row['nome'] as String,
            'email': row['email'] as String,
            'subject': '—',
            'type': switch (row['perfil']) {
              'DOCENTE_TITULAR' => 'Titular',
              'DOCENTE_AUXILIAR' => 'Auxiliar',
              'DOCENTE_SUBSTITUTO' => 'Substituto',
              _ => 'Perfil desconhecido',
            },
            'classes': row['turma']?.toString() ?? 'Atribuição a configurar',
            'inicio': row['inicio']?.toString() ?? '',
            'fim': row['fim']?.toString() ?? '',
            'active': accountStatusLabel(row['status']),
          },
        )
        .toList();
  }

  Future<List<Map<String, dynamic>>> listGuardians(AuthUser admin) async {
    final response = await http
        .get(
          Uri.parse('$_baseUrl/api/admin/users/responsaveis'),
          headers: {
            'Authorization': admin.authorization,
            'Content-Type': 'application/json',
          },
        )
        .timeout(const Duration(seconds: 12));
    _ensureSuccess(response);
    return (jsonDecode(utf8.decode(response.bodyBytes)) as List<dynamic>)
        .map((row) => Map<String, dynamic>.from(row as Map))
        .toList();
  }

  Future<List<Map<String, dynamic>>> listGuardianAudit(AuthUser admin) async {
    final response = await http
        .get(
          Uri.parse('$_baseUrl/api/admin/users/auditoria-responsaveis'),
          headers: {'Authorization': admin.authorization},
        )
        .timeout(const Duration(seconds: 12));
    _ensureSuccess(response);
    return (jsonDecode(utf8.decode(response.bodyBytes)) as List<dynamic>)
        .map((row) => Map<String, dynamic>.from(row as Map))
        .toList();
  }

  Future<Map<String, String>> createTeacher({
    required AuthUser admin,
    required String name,
    required String email,
    required String password,
    required String profile,
    int? substituteRoomId,
    DateTime? substituteStart,
    DateTime? substituteEnd,
  }) async {
    final row = await createAccount(
      admin: admin,
      name: name,
      email: email,
      password: password,
      profile: profile,
      substituteRoomId: substituteRoomId,
      substituteStart: substituteStart,
      substituteEnd: substituteEnd,
    );
    return {
      'id': '${row['id']}',
      'name': row['nome'] as String,
      'email': row['email'] as String,
      'subject': '—',
      'type': switch (row['perfil']) {
        'DOCENTE_TITULAR' => 'Titular',
        'DOCENTE_AUXILIAR' => 'Auxiliar',
        'DOCENTE_SUBSTITUTO' => 'Substituto',
        _ => 'Perfil desconhecido',
      },
      'classes': 'Atribuição a configurar',
      'active': 'Ativo',
    };
  }

  Future<Map<String, dynamic>> createAccount({
    required AuthUser admin,
    required String name,
    required String email,
    required String password,
    required String profile,
    int? substituteRoomId,
    DateTime? substituteStart,
    DateTime? substituteEnd,
  }) async {
    final response = await http
        .post(
          Uri.parse('$_baseUrl/api/admin/users'),
          headers: {
            'Authorization': admin.authorization,
            'Content-Type': 'application/json',
          },
          body: jsonEncode({
            'nome': name,
            'email': email,
            'senha': password,
            'perfil': profile,
            if (substituteRoomId != null) 'salaAulaId': substituteRoomId,
            if (substituteStart != null)
              'dataInicioVigencia':
                  substituteStart.toIso8601String().split('T').first,
            if (substituteEnd != null)
              'dataFimVigencia':
                  substituteEnd.toIso8601String().split('T').first,
          }),
        )
        .timeout(const Duration(seconds: 12));
    _ensureSuccess(response);
    return Map<String, dynamic>.from(
      jsonDecode(utf8.decode(response.bodyBytes)) as Map,
    );
  }

  Future<void> linkGuardianToClass({
    required AuthUser admin,
    required int guardianId,
    required int classId,
    required String studentName,
  }) async {
    final response = await http
        .put(
          Uri.parse(
            '$_baseUrl/api/admin/users/responsaveis/$guardianId/turmas/$classId',
          ),
          headers: {
            'Authorization': admin.authorization,
            'Content-Type': 'application/json',
          },
          body: jsonEncode({'aluno': studentName}),
        )
        .timeout(const Duration(seconds: 12));
    _ensureSuccess(response);
  }

  Future<void> updatePeriod(
    AuthUser user,
    int id,
    DateTime start,
    DateTime end,
  ) async {
    await _request(
      user,
      'PUT',
      '/$id/vigencia',
      body: {
        'inicio': start.toIso8601String().split('T').first,
        'fim': end.toIso8601String().split('T').first,
      },
    );
  }

  Future<void> updateStatus(
    AuthUser admin,
    int id, {
    required String status,
  }) async {
    await _request(admin, 'PUT', '/$id/status', body: {'status': status});
  }

  Future<List<Map<String, dynamic>>> statusHistory(
    AuthUser admin,
    int id,
  ) async =>
      (await _request(admin, 'GET', '/$id/historico-status') as List)
          .cast<Map<String, dynamic>>();

  Future<void> createLinkedGuardian(
    AuthUser operator, {
    required String name,
    required String email,
    required String password,
    required int roomId,
    required String student,
  }) async {
    final response = await http
        .post(
          Uri.parse('$_baseUrl/api/admin/users/responsaveis'),
          headers: {
            'Authorization': operator.authorization,
            'Content-Type': 'application/json',
          },
          body: jsonEncode({
            'nome': name,
            'email': email,
            'senha': password,
            'turmaId': roomId,
            'aluno': student,
          }),
        )
        .timeout(const Duration(seconds: 12));
    _ensureSuccess(response);
  }

  Future<Map<String, dynamic>> createClass({
    required AuthUser admin,
    required String name,
    required String school,
    required int titularId,
    required DateTime start,
    required DateTime end,
    String? lifecycleStatus,
    int? roomId,
  }) async {
    String date(DateTime value) => value.toIso8601String().split('T').first;
    final response = await _request(
      admin,
      roomId == null ? 'POST' : 'PUT',
      roomId == null ? '/turmas' : '/turmas/$roomId',
      body: {
        'nome': name,
        'unidadeEscolar': school,
        'titularId': titularId,
        'inicioLetivo': date(start),
        'fimLetivo': date(end),
        if (lifecycleStatus != null) 'statusCicloVida': lifecycleStatus,
      },
    );
    return Map<String, dynamic>.from(response as Map);
  }

  void _ensureSuccess(http.Response response) {
    if (response.statusCode >= 200 && response.statusCode < 300) return;
    dynamic error;
    try {
      error = jsonDecode(utf8.decode(response.bodyBytes));
    } on FormatException {
      // Empty and non-JSON responses are possible when blocked by security.
    }
    if (error is Map &&
        error['message'] is String &&
        (error['message'] as String).isNotEmpty) {
      throw AdminUserException(error['message'] as String);
    }
    if (response.statusCode == 401 || response.statusCode == 403) {
      throw const AdminUserException(
        'Seu perfil não tem permissão para realizar esta operação.',
      );
    }
    if (response.statusCode == 409) {
      throw const AdminUserException(
        'A operação conflita com um cadastro ou vínculo existente.',
      );
    }
    if (response.statusCode == 400) {
      throw const AdminUserException(
        'Confira os dados e use uma senha com pelo menos 8 caracteres.',
      );
    }
    throw AdminUserException('Erro do servidor (${response.statusCode}).');
  }
}

class AdminUserException implements Exception {
  const AdminUserException(this.message);
  final String message;
  @override
  String toString() => message;
}
