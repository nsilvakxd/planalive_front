class AuthUser {
  const AuthUser({
    required this.id,
    required this.name,
    required this.email,
    required this.profile,
    required this.authorization,
  });

  final int id;
  final String name;
  final String email;
  final String profile;

  /// JWT mantido apenas em memória durante a sessão.
  final String authorization;

  factory AuthUser.fromJson(Map<String, dynamic> json, String authorization) {
    return AuthUser(
      id: (json['id'] as num).toInt(),
      name: json['nome'] as String,
      email: json['email'] as String,
      profile: json['perfil'] as String,
      authorization: authorization,
    );
  }

  String get profileLabel => switch (profile) {
    'ADMIN' => 'Administrador',
    'DOCENTE_TITULAR' => 'Docente Titular',
    'DOCENTE_AUXILIAR' => 'Docente Auxiliar',
    'DOCENTE_SUBSTITUTO' => 'Docente Substituto',
    'RESPONSAVEL' => 'Responsável',
    _ => 'Usuário',
  };
}
