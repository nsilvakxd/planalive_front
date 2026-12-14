import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../model/auth_user.dart';

class AuthService {
  static String? validateEmail(String? value) {
    final email = value?.trim() ?? '';
    if (email.isEmpty) return 'Informe seu e-mail.';
    final local = email.split('@').first;
    return email.length <= 254 &&
            local.length <= 64 &&
            !local.startsWith('.') &&
            !local.endsWith('.') &&
            !local.contains('..') &&
            RegExp(
              r'^[^@\s]+@(?:[a-zA-Z0-9](?:[a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?\.)+[a-zA-Z]{2,63}$',
            ).hasMatch(email)
        ? null
        : 'Informe um e-mail válido.';
  }

  static const _configuredBaseUrl = String.fromEnvironment('PLANALIVE_API_URL');
  static String get _baseUrl {
    if (_configuredBaseUrl.isNotEmpty) return _configuredBaseUrl;
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      return 'http://10.0.2.2:8080';
    }
    return 'http://localhost:8080';
  }

  Future<int?> recover(String action, Map<String, String> values) async {
    final response = await http
        .post(
          Uri.parse('$_baseUrl/api/auth/recuperacao/$action'),
          headers: const {'Content-Type': 'application/json; charset=utf-8'},
          body: jsonEncode(values),
        )
        .timeout(const Duration(seconds: 15));
    if (response.statusCode == 410) throw const ExpiredLink();
    if (response.statusCode == 400) {
      throw AuthException(
        action == 'solicitar'
            ? 'Informe um e-mail válido.'
            : 'Confira a senha e a confirmação.',
      );
    }
    if (response.statusCode != 202 && response.statusCode != 204) {
      throw const AuthException('Serviço indisponível. Tente novamente.');
    }
    return int.tryParse(response.headers['x-link-remaining-ms'] ?? '');
  }

  Future<bool> revoked(AuthUser user) async {
    final response = await http
        .get(
          Uri.parse('$_baseUrl/api/auth/me'),
          headers: {'Authorization': user.authorization},
        )
        .timeout(const Duration(seconds: 12));
    return response.statusCode == 401;
  }

  Future<AuthUser> login(String email, String password) async {
    final authorization =
        'Basic ${base64Encode(utf8.encode('${email.trim()}:$password'))}';
    final response = await http
        .post(
          Uri.parse('$_baseUrl/api/auth/login'),
          headers: {'Authorization': authorization},
        )
        .timeout(const Duration(seconds: 12));

    if (response.statusCode == 401 || response.statusCode == 403) {
      throw const AuthException(
        'E-mail ou senha inválidos, ou conta inativa ou suspensa.',
      );
    }
    if (response.statusCode != 200) {
      throw AuthException(
        'O servidor respondeu com erro (${response.statusCode}).',
      );
    }

    final data =
        jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
    final token = data['token'];
    if (token is! String || token.isEmpty) {
      throw const AuthException('O servidor não retornou o token de acesso.');
    }
    return AuthUser.fromJson(data, 'Bearer $token');
  }
}

class ExpiredLink implements Exception {
  const ExpiredLink();
}

class AuthException implements Exception {
  const AuthException(this.message);
  final String message;
}
