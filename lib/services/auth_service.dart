import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../model/auth_user.dart';

class AuthService {
  static const _configuredBaseUrl = String.fromEnvironment('PLANALIVE_API_URL');
  static String get _baseUrl {
    if (_configuredBaseUrl.isNotEmpty) return _configuredBaseUrl;
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      return 'http://10.0.2.2:8080';
    }
    return 'http://localhost:8080';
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
      throw const AuthException('E-mail ou senha inválidos, ou conta inativa.');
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

class AuthException implements Exception {
  const AuthException(this.message);
  final String message;
}
