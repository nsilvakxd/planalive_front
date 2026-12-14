import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../model/auth_user.dart';

class AppNotification {
  const AppNotification({
    required this.id,
    required this.type,
    required this.title,
    required this.message,
    required this.createdAt,
    required this.read,
    this.classId,
    this.referenceId,
  });

  factory AppNotification.fromJson(Map<String, dynamic> json) =>
      AppNotification(
        id: (json['id'] as num).toInt(),
        type: '${json['tipo'] ?? ''}',
        title: '${json['titulo'] ?? ''}',
        message: '${json['mensagem'] ?? ''}',
        createdAt: DateTime.tryParse('${json['criadaEm']}'),
        read: json['lida'] == true,
        classId: (json['turmaId'] as num?)?.toInt(),
        referenceId: (json['referenciaId'] as num?)?.toInt(),
      );

  final int id;
  final String type;
  final String title;
  final String message;
  final DateTime? createdAt;
  final bool read;
  final int? classId;
  final int? referenceId;

  AppNotification markedRead() => AppNotification(
    id: id,
    type: type,
    title: title,
    message: message,
    createdAt: createdAt,
    read: true,
    classId: classId,
    referenceId: referenceId,
  );
}

/// Item que não chegou ao destino depois de todas as tentativas (visível ao administrador).
class DeliveryFailure {
  const DeliveryFailure({
    required this.id,
    required this.channel,
    required this.title,
    required this.attempts,
    this.recipient,
    this.error,
  });

  factory DeliveryFailure.fromJson(Map<String, dynamic> json) =>
      DeliveryFailure(
        id: (json['id'] as num).toInt(),
        channel: '${json['canal'] ?? ''}',
        title: '${json['titulo'] ?? ''}',
        attempts: (json['tentativas'] as num?)?.toInt() ?? 0,
        recipient: json['destinatario']?.toString(),
        error: json['erro']?.toString(),
      );

  final int id;
  final String channel;
  final String title;
  final int attempts;
  final String? recipient;
  final String? error;

  bool get email => channel == 'EMAIL';
}

class DeliveryQueue {
  const DeliveryQueue({
    required this.pending,
    required this.pendingEmails,
    required this.sentEmails,
    required this.failures,
    required this.recentFailures,
  });

  factory DeliveryQueue.fromJson(Map<String, dynamic> json) => DeliveryQueue(
    pending: (json['pendentes'] as num?)?.toInt() ?? 0,
    pendingEmails: (json['emailsPendentes'] as num?)?.toInt() ?? 0,
    sentEmails: (json['emailsEnviados'] as num?)?.toInt() ?? 0,
    failures: (json['falhas'] as num?)?.toInt() ?? 0,
    recentFailures:
        ((json['ultimasFalhas'] as List?) ?? const [])
            .map(
              (item) =>
                  DeliveryFailure.fromJson(Map<String, dynamic>.from(item)),
            )
            .toList(),
  );

  final int pending;
  final int pendingEmails;
  final int sentEmails;
  final int failures;
  final List<DeliveryFailure> recentFailures;
}

class NotificationInbox {
  const NotificationInbox({
    required this.unread,
    required this.unreadAnnouncements,
    required this.items,
    this.queue,
  });

  factory NotificationInbox.fromJson(
    Map<String, dynamic> json,
  ) => NotificationInbox(
    unread: (json['naoLidas'] as num?)?.toInt() ?? 0,
    unreadAnnouncements: (json['comunicadosNaoLidos'] as num?)?.toInt() ?? 0,
    items:
        ((json['itens'] as List?) ?? const [])
            .map(
              (item) =>
                  AppNotification.fromJson(Map<String, dynamic>.from(item)),
            )
            .toList(),
    queue:
        json['fila'] is Map
            ? DeliveryQueue.fromJson(Map<String, dynamic>.from(json['fila']))
            : null,
  );

  final int unread;
  final int unreadAnnouncements;
  final List<AppNotification> items;
  final DeliveryQueue? queue;

  NotificationInbox copyWith({int? unread, List<AppNotification>? items}) =>
      NotificationInbox(
        unread: unread ?? this.unread,
        unreadAnnouncements: unreadAnnouncements,
        items: items ?? this.items,
        queue: queue,
      );
}

class NotificationException implements Exception {
  const NotificationException(this.message);
  final String message;

  @override
  String toString() => message;
}

class NotificationService {
  static const _configuredBaseUrl = String.fromEnvironment('PLANALIVE_API_URL');
  static String get _baseUrl {
    if (_configuredBaseUrl.isNotEmpty) return _configuredBaseUrl;
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      return 'http://10.0.2.2:8080';
    }
    return 'http://localhost:8080';
  }

  Future<http.Response> _send(AuthUser user, String method, String path) async {
    final request = http.Request(
      method,
      Uri.parse('$_baseUrl/api/notificacoes$path'),
    )..headers['Authorization'] = user.authorization;
    final response = await http.Response.fromStream(
      await request.send().timeout(const Duration(seconds: 15)),
    );
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw NotificationException(switch (response.statusCode) {
        401 => 'Sua sessão expirou. Entre novamente.',
        403 => 'Seu perfil não pode realizar esta operação.',
        404 => 'O aviso não está mais disponível.',
        _ => 'Não foi possível atualizar os avisos agora.',
      });
    }
    return response;
  }

  Future<NotificationInbox> inbox(AuthUser user) async {
    final response = await _send(user, 'GET', '');
    return NotificationInbox.fromJson(
      Map<String, dynamic>.from(jsonDecode(utf8.decode(response.bodyBytes))),
    );
  }

  Future<void> markRead(AuthUser user, int id) =>
      _send(user, 'POST', '/$id/lida');

  Future<void> markAllRead(AuthUser user) => _send(user, 'POST', '/lidas');

  Future<void> retry(AuthUser user, DeliveryFailure failure) => _send(
    user,
    'POST',
    '/fila/${failure.email ? 'email' : 'aplicacao'}/${failure.id}/reprocessar',
  );
}
