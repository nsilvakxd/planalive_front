import 'dart:async';

/// Converte uma falha em uma frase curta para o usuário, sem termos técnicos.
String userMessage(Object error) {
  if (error is TimeoutException) {
    return 'O servidor demorou para responder. Tente novamente.';
  }
  var text = error.toString().trim();
  if (text.startsWith('Exception:')) {
    text = text.substring('Exception:'.length).trim();
  }
  final lower = text.toLowerCase();
  if (lower.contains('clientexception') ||
      lower.contains('xmlhttprequest') ||
      lower.contains('failed to fetch') ||
      lower.contains('socketexception') ||
      lower.contains('connection refused')) {
    return 'Sem conexão com o servidor. Verifique se o PlanAlive está em execução.';
  }
  if (text.isEmpty) return 'Tente novamente.';
  return text.endsWith('.') ? text : '$text.';
}
