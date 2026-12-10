import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../model/auth_user.dart';

class LessonPlanService {
  final _imageCache = <int, Future<Uint8List>>{};
  static const _configuredBaseUrl = String.fromEnvironment('PLANALIVE_API_URL');
  static String get _baseUrl {
    if (_configuredBaseUrl.isNotEmpty) return _configuredBaseUrl;
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      return 'http://10.0.2.2:8080';
    }
    return 'http://localhost:8080';
  }

  Uri get _plansUri => Uri.parse('$_baseUrl/api/planos');

  Future<List<Map<String, dynamic>>> listImages(
    AuthUser user, {
    required String query,
    required int page,
  }) async {
    final response = await http
        .get(
          Uri.parse(
            '$_baseUrl/api/imagens',
          ).replace(queryParameters: {'q': query, 'pagina': '$page'}),
          headers: _headers(user),
        )
        .timeout(const Duration(seconds: 15));
    _check(response);
    return (jsonDecode(utf8.decode(response.bodyBytes)) as List)
        .cast<Map<String, dynamic>>();
  }

  Future<int> uploadImage(AuthUser user, String name, Uint8List bytes) async {
    final response = await http
        .post(
          Uri.parse(
            '$_baseUrl/api/imagens',
          ).replace(queryParameters: {'nome': name}),
          headers: {
            ..._headers(user),
            'Content-Type': 'application/octet-stream',
          },
          body: bytes,
        )
        .timeout(const Duration(seconds: 30));
    if (response.statusCode == 400) {
      throw Exception('Selecione uma imagem PNG ou JPEG válida.');
    }
    if (response.statusCode == 413) {
      throw Exception('A imagem deve ter até 10 MB e 24 megapixels.');
    }
    _check(response);
    return (jsonDecode(utf8.decode(response.bodyBytes))['id'] as num).toInt();
  }

  Future<Uint8List> loadImage(AuthUser user, int id) {
    final cached = _imageCache.remove(id);
    if (cached != null) {
      _imageCache[id] = cached;
      return cached;
    }
    final request = _fetchImage(user, id);
    _imageCache[id] = request;
    if (_imageCache.length > 12) _imageCache.remove(_imageCache.keys.first);
    return request;
  }

  Future<Uint8List> _fetchImage(AuthUser user, int id) async {
    try {
      final response = await http
          .get(Uri.parse('$_baseUrl/api/imagens/$id'), headers: _headers(user))
          .timeout(const Duration(seconds: 15));
      _check(response);
      return response.bodyBytes;
    } catch (_) {
      _imageCache.remove(id);
      rethrow;
    }
  }

  Future<List<Map<String, dynamic>>> listAnnouncements(AuthUser user) async {
    final response = await http
        .get(Uri.parse('$_baseUrl/api/comunicados'), headers: _headers(user))
        .timeout(const Duration(seconds: 15));
    _check(response);
    return (jsonDecode(utf8.decode(response.bodyBytes)) as List)
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
  }

  Future<void> createAnnouncement(
    AuthUser user, {
    required String title,
    required String body,
    int? classId,
    int? guardianId,
  }) async {
    final response = await http
        .post(
          Uri.parse('$_baseUrl/api/comunicados'),
          headers: _headers(user, json: true),
          body: jsonEncode({
            'titulo': title,
            'conteudo': body,
            'salaAulaId': classId,
            'responsavelId': guardianId,
          }),
        )
        .timeout(const Duration(seconds: 15));
    _check(response);
  }

  Future<void> updateAnnouncement(
    AuthUser user,
    int id, {
    required String title,
    required String body,
    int? classId,
    int? guardianId,
  }) async {
    final response = await http
        .put(
          Uri.parse('$_baseUrl/api/comunicados/$id'),
          headers: _headers(user, json: true),
          body: jsonEncode({
            'titulo': title,
            'conteudo': body,
            'salaAulaId': classId,
            'responsavelId': guardianId,
          }),
        )
        .timeout(const Duration(seconds: 15));
    _check(response);
  }

  Future<void> deleteAnnouncement(AuthUser user, int id) async {
    final response = await http
        .delete(
          Uri.parse('$_baseUrl/api/comunicados/$id'),
          headers: _headers(user),
        )
        .timeout(const Duration(seconds: 15));
    _check(response);
  }

  Future<List<Map<String, dynamic>>> listAnnouncementRecipients(
    AuthUser user,
    int classId,
  ) async {
    final response = await http
        .get(
          Uri.parse('$_baseUrl/api/comunicados/turmas/$classId/destinatarios'),
          headers: _headers(user),
        )
        .timeout(const Duration(seconds: 15));
    _check(response);
    return (jsonDecode(utf8.decode(response.bodyBytes)) as List)
        .cast<Map<String, dynamic>>();
  }

  Future<List<Map<String, dynamic>>> list(AuthUser user) async {
    final response = await http
        .get(_plansUri, headers: _headers(user))
        .timeout(const Duration(seconds: 15));
    _check(response);
    return (jsonDecode(utf8.decode(response.bodyBytes)) as List<dynamic>)
        .map((item) => _fromApi(item as Map<String, dynamic>))
        .toList();
  }

  Future<List<Map<String, dynamic>>> listClasses(AuthUser user) async {
    final response = await http
        .get(
          _plansUri.replace(path: '${_plansUri.path}/turmas'),
          headers: _headers(user),
        )
        .timeout(const Duration(seconds: 15));
    _check(response);
    return (jsonDecode(utf8.decode(response.bodyBytes)) as List<dynamic>)
        .map((item) => Map<String, dynamic>.from(item as Map))
        .toList();
  }

  Future<List<Map<String, dynamic>>> listTeachers(AuthUser user) async {
    final response = await http
        .get(
          _plansUri.replace(path: '${_plansUri.path}/docentes'),
          headers: _headers(user),
        )
        .timeout(const Duration(seconds: 15));
    _check(response);
    return (jsonDecode(utf8.decode(response.bodyBytes)) as List<dynamic>)
        .map((row) => Map<String, dynamic>.from(row as Map))
        .toList();
  }

  Future<Map<String, dynamic>> save(
    AuthUser user,
    Map<String, dynamic> plan,
  ) async {
    final id = plan['id'];
    final response =
        id == null
            ? await http
                .post(
                  _plansUri,
                  headers: _headers(user, json: true),
                  body: jsonEncode(_toApi(plan)),
                )
                .timeout(const Duration(seconds: 15))
            : await http
                .put(
                  _plansUri.replace(path: '${_plansUri.path}/$id'),
                  headers: _headers(user, json: true),
                  body: jsonEncode(_toApi(plan)),
                )
                .timeout(const Duration(seconds: 15));
    _check(response);
    return _fromApi(
      jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>,
    );
  }

  Future<void> delete(AuthUser user, int id) async {
    final response = await http
        .delete(
          _plansUri.replace(path: '${_plansUri.path}/$id'),
          headers: _headers(user),
        )
        .timeout(const Duration(seconds: 15));
    _check(response);
  }

  Map<String, String> _headers(AuthUser user, {bool json = false}) => {
    'Authorization': user.authorization,
    if (json) 'Content-Type': 'application/json',
  };

  Map<String, dynamic> _toApi(Map<String, dynamic> plan) => {
    'titulo': plan['title']?.toString() ?? '',
    'objetivo': plan['objective']?.toString() ?? '',
    'metodologia': plan['methodology']?.toString() ?? '',
    'turma': plan['class']?.toString() ?? '',
    'componenteCurricular': plan['subject']?.toString() ?? '',
    'tema': plan['theme']?.toString() ?? '',
    'professores': plan['teachers']?.toString() ?? '',
    'auxiliares': plan['auxiliaries']?.toString() ?? '',
    'unidadeEscolar': plan['school']?.toString() ?? '',
    'periodoPlanejamento': plan['planningPeriod']?.toString() ?? '',
    'status': plan['status'] == 'Publicado' ? 'PUBLICADO' : 'RASCUNHO',
    'bncc':
        ((plan['bncc'] as List?) ?? [])
            .map((value) => value.toString())
            .toList(),
    'salaAulaId': plan['salaAulaId'],
    'blocks':
        ((plan['blocks'] as List?) ?? []).map((raw) {
          final block = Map<String, dynamic>.from(raw as Map);
          return {
            'id': block['id']?.toString(),
            'type': block['type']?.toString() ?? 'text',
            'title': block['title']?.toString() ?? '',
            'value': block['value']?.toString() ?? '',
            'time': block['time']?.toString() ?? '',
            'dayDate': block['dayDate']?.toString() ?? '',
            'image': block['image']?.toString() ?? '',
            'imageAlign': block['imageAlign']?.toString() ?? 'center',
            'mediaId': block['mediaId'],
            'imageWidth': block['imageWidth'],
            'rows': block['rows'],
            'cols': block['cols'],
            'items':
                ((block['items'] as List?) ?? [])
                    .map((item) => item.toString())
                    .toList(),
          };
        }).toList(),
  };

  Map<String, dynamic> _fromApi(Map<String, dynamic> json) => {
    'id': (json['id'] as num).toInt(),
    'title': json['title']?.toString() ?? '',
    'objective': json['objective']?.toString() ?? '',
    'methodology': json['methodology']?.toString() ?? '',
    'class': json['className']?.toString() ?? '',
    'subject': json['subject']?.toString() ?? '',
    'theme': json['theme']?.toString() ?? '',
    'teachers': json['teachers']?.toString() ?? '',
    'auxiliaries': json['auxiliaries']?.toString() ?? '',
    'school': json['school']?.toString() ?? '',
    'planningPeriod': json['planningPeriod']?.toString() ?? '',
    'status': json['status'] == 'PUBLICADO' ? 'Publicado' : 'Rascunho',
    'date': json['createdAt']?.toString() ?? '',
    'bncc':
        ((json['bncc'] as List?) ?? [])
            .map((value) => value.toString())
            .toList(),
    'salaAulaId': json['salaAulaId'],
    'blocks':
        ((json['blocks'] as List?) ?? []).map((raw) {
          final block = Map<String, dynamic>.from(raw as Map);
          return {
            'id':
                block['id']?.toString() ??
                'block_${DateTime.now().microsecondsSinceEpoch}',
            'type': block['type']?.toString() ?? 'text',
            'title': block['title']?.toString() ?? '',
            'value': block['value']?.toString() ?? '',
            'time': block['time']?.toString() ?? '',
            'dayDate': block['dayDate']?.toString() ?? '',
            'image': block['image']?.toString() ?? '',
            'imageAlign': block['imageAlign']?.toString() ?? 'center',
            'mediaId': block['mediaId'],
            'imageWidth': block['imageWidth'],
            'rows': block['rows'],
            'cols': block['cols'],
            'items':
                ((block['items'] as List?) ?? [])
                    .map((item) => item.toString())
                    .toList(),
          };
        }).toList(),
  };

  void _check(http.Response response) {
    if (response.statusCode >= 200 && response.statusCode < 300) return;
    final message = switch (response.statusCode) {
      401 => 'Sua sessão expirou. Entre novamente.',
      403 => 'Seu perfil não pode realizar esta operação.',
      404 => 'Plano não encontrado ou sem acesso.',
      400 => 'Os dados do plano são inválidos.',
      _ => 'Erro ao comunicar com o servidor (${response.statusCode}).',
    };
    throw LessonPlanException(message);
  }
}

class LessonPlanException implements Exception {
  const LessonPlanException(this.message);
  final String message;
  @override
  String toString() => message;
}
