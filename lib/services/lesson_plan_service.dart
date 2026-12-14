import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' show DateTimeRange;
import 'package:http/http.dart' as http;

import '../model/auth_user.dart';

class LessonPlanService {
  final _imageCache = <int, Future<Uint8List>>{};
  final _sharedImages = <int>{};

  void refreshSharedImages(Iterable<Map<String, dynamic>> plans) {
    _sharedImages.clear();
    for (final plan in plans.where((p) => p['own'] != true)) {
      for (final block in plan['blocks'] as List) {
        final id = block['mediaId'];
        if (id is int) {
          _sharedImages.add(id);
          _imageCache.remove(id);
        }
      }
    }
  }

  static const _configuredBaseUrl = String.fromEnvironment('PLANALIVE_API_URL');
  static String get _baseUrl {
    if (_configuredBaseUrl.isNotEmpty) return _configuredBaseUrl;
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      return 'http://10.0.2.2:8080';
    }
    return 'http://localhost:8080';
  }

  Uri get _plansUri => Uri.parse('$_baseUrl/api/planos');

  Future<List<Map<String, dynamic>>> _collection(
    AuthUser user,
    String path,
  ) async {
    final response = await http
        .get(Uri.parse('$_plansUri/$path'), headers: _headers(user))
        .timeout(const Duration(seconds: 15));
    _check(response);
    return (jsonDecode(utf8.decode(response.bodyBytes)) as List)
        .cast<Map<String, dynamic>>();
  }

  Future<List<Map<String, dynamic>>> shared(AuthUser user) async =>
      (await _collection(user, 'acervo'))
          .map(
            (row) => {
              ..._fromApi(row['plano']),
              'author': row['autor'],
              'own': row['proprio'],
              'manage': row['gerencia'],
            },
          )
          .toList();

  Future<List<Map<String, dynamic>>> readers(AuthUser user, int room) =>
      _collection(user, 'acervo/$room/auxiliares');

  Future<void> _toggle(AuthUser user, String path, bool enabled) async {
    final response = await http
        .put(
          Uri.parse('$_plansUri/$path?ativo=$enabled'),
          headers: _headers(user),
        )
        .timeout(const Duration(seconds: 15));
    _check(response);
  }

  Future<void> substitute(
    AuthUser user,
    int room,
    int id,
    DateTimeRange? period,
  ) async {
    final uri = Uri.parse('$_plansUri/acervo/$room/substitutos/$id').replace(
      queryParameters: {
        'ativo': '${period != null}',
        if (period != null) ...{
          'inicio': period.start.toIso8601String().substring(0, 10),
          'fim': period.end.toIso8601String().substring(0, 10),
        },
      },
    );
    _check(
      await http
          .put(uri, headers: _headers(user))
          .timeout(const Duration(seconds: 15)),
    );
  }

  Future<void> grant(AuthUser user, int room, int assistant, bool enabled) =>
      _toggle(user, 'acervo/$room/auxiliares/$assistant', enabled);

  Future<void> share(AuthUser user, int id, bool enabled) =>
      _toggle(user, '$id/compartilhamento', enabled);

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
    if (user.profile == 'RESPONSAVEL' || _sharedImages.contains(id)) {
      return _fetchImage(user, id);
    }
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

  /// Registra a leitura dos comunicados exibidos; repetir a chamada não duplica o registro.
  Future<void> markAnnouncementsRead(AuthUser user, List<int> ids) async {
    if (ids.isEmpty) return;
    final response = await http
        .post(
          Uri.parse('$_baseUrl/api/comunicados/leituras'),
          headers: _headers(user, json: true),
          body: jsonEncode({'ids': ids}),
        )
        .timeout(const Duration(seconds: 15));
    _check(response);
  }

  /// Destinatários do comunicado com a data de leitura (nula quando ainda não leu).
  Future<List<Map<String, dynamic>>> announcementReads(
    AuthUser user,
    int id,
  ) async {
    final response = await http
        .get(
          Uri.parse('$_baseUrl/api/comunicados/$id/leituras'),
          headers: _headers(user),
        )
        .timeout(const Duration(seconds: 15));
    _check(response);
    return (jsonDecode(utf8.decode(response.bodyBytes)) as List)
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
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

  Future<Map<String, dynamic>> duplicate(
    AuthUser user,
    int id,
    int? roomId,
    String period,
  ) async {
    final response = await http
        .post(
          _plansUri.replace(path: '${_plansUri.path}/$id/duplicar'),
          headers: _headers(user, json: true),
          body: jsonEncode({
            'salaAulaId': roomId,
            'periodoPlanejamento': period,
          }),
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
    'bnccIgnoradas': plan['bnccIgnoradas'],
    'bnccRevisaoId': plan['bnccRevisaoId'],
    'salaAulaId': plan['salaAulaId'],
    'compartilhar': plan['compartilhar'] == true,
    'versao': plan['version'],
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
    'bnccRevisao': json['bnccRevisao'],
    'bnccRevisaoId': json['bnccRevisaoId'],
    'bnccIgnoradas': json['bnccIgnoradas'],
    'bnccContextos': json['bnccContextos'],
    'salaAulaId': json['salaAulaId'],
    'version': (json['version'] as num?)?.toInt(),
    'updatedAt': json['updatedAt']?.toString(),
    'updatedBy': json['updatedBy']?.toString(),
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

  /// Versões salvas do plano, da mais recente para a mais antiga.
  Future<List<Map<String, dynamic>>> versions(AuthUser user, int id) =>
      _collection(user, '$id/versoes');

  Future<Map<String, dynamic>> version(
    AuthUser user,
    int id,
    int number,
  ) async {
    final response = await http
        .get(
          Uri.parse('$_plansUri/$id/versoes/$number'),
          headers: _headers(user),
        )
        .timeout(const Duration(seconds: 15));
    _check(response);
    return _fromApi(
      jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>,
    );
  }

  /// Aplica o conteúdo de [number] como nova versão; [expected] é a versão aberta no editor.
  Future<Map<String, dynamic>> restore(
    AuthUser user,
    int id,
    int number,
    int? expected,
  ) async {
    final response = await http
        .post(
          Uri.parse(
            '$_plansUri/$id/versoes/$number/restaurar'
            '${expected == null ? '' : '?versao=$expected'}',
          ),
          headers: _headers(user),
        )
        .timeout(const Duration(seconds: 15));
    _check(response);
    return _fromApi(
      jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>,
    );
  }

  /// Renova a presença no editor e devolve versão atual, autor da última
  /// alteração e demais docentes com o plano aberto.
  Future<Map<String, dynamic>> editing(AuthUser user, int id) async {
    final response = await http
        .put(Uri.parse('$_plansUri/$id/edicao'), headers: _headers(user))
        .timeout(const Duration(seconds: 15));
    _check(response);
    return Map<String, dynamic>.from(
      jsonDecode(utf8.decode(response.bodyBytes)) as Map,
    );
  }

  Future<void> leaveEditing(AuthUser user, int id) async {
    await http
        .delete(Uri.parse('$_plansUri/$id/edicao'), headers: _headers(user))
        .timeout(const Duration(seconds: 15));
  }

  void _check(http.Response response) {
    if (response.statusCode >= 200 && response.statusCode < 300) return;
    if (response.statusCode == 409) {
      Object? body;
      try {
        body = jsonDecode(utf8.decode(response.bodyBytes));
      } on FormatException {
        body = null;
      }
      if (body is Map && body['conflito'] == 'VERSAO') {
        throw PlanVersionConflict(
          version: (body['versao'] as num?)?.toInt(),
          updatedBy: body['alteradoPor']?.toString(),
          updatedAt: DateTime.tryParse(body['alteradoEm']?.toString() ?? ''),
        );
      }
    }
    final message = switch (response.statusCode) {
      401 => 'Sua sessão expirou. Entre novamente.',
      403 => 'Seu perfil não pode realizar esta operação.',
      404 => 'Plano não encontrado ou sem acesso.',
      400 => 'Os dados do plano são inválidos.',
      409 => 'A BNCC mudou. Reabra o plano atualizado antes de salvar.',
      422 => 'Vincule códigos verificados em Gerenciar BNCC antes de publicar.',
      _ => 'Erro ao comunicar com o servidor (${response.statusCode}).',
    };
    throw LessonPlanException(message, response.statusCode);
  }
}

class LessonPlanException implements Exception {
  final int? status;
  const LessonPlanException(this.message, [this.status]);
  final String message;
  @override
  String toString() => message;
}

/// Outra pessoa salvou o plano depois que ele foi aberto no editor.
class PlanVersionConflict extends LessonPlanException {
  const PlanVersionConflict({this.version, this.updatedBy, this.updatedAt})
    : super(
        'Este plano foi alterado por outra pessoa depois que você o abriu.',
        409,
      );

  final int? version;
  final String? updatedBy;
  final DateTime? updatedAt;
}
