import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import '../theme/app_theme.dart';
import '../services/auth_service.dart';

enum _Stage { request, sent, reset }

class RecoveryPage extends StatefulWidget {
  const RecoveryPage({
    super.key,
    required this.onLogin,
    this.initialEmail = '',
    this.token,
  });
  final VoidCallback onLogin;
  final String initialEmail;
  final String? token;
  @override
  State<RecoveryPage> createState() => _RecoveryPageState();
}

class _RecoveryPageState extends State<RecoveryPage> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  final _auth = AuthService();
  var _stage = _Stage.request;
  bool _busy = false,
      _valid = false,
      _expired = false,
      _done = false,
      _hide = true;
  String? _error;
  Timer? _timer;
  int _wait = 0;
  int? _remaining;

  String get _time {
    final seconds = _remaining!;
    return '${(seconds ~/ 60).toString().padLeft(2, '0')}:${(seconds % 60).toString().padLeft(2, '0')}';
  }

  @override
  void initState() {
    super.initState();
    _email.text = widget.initialEmail;
    if (widget.token != null) {
      _stage = _Stage.reset;
      _send('validar');
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _email.dispose();
    _password.dispose();
    _confirm.dispose();
    super.dispose();
  }

  void _countdown(int milliseconds) {
    _timer?.cancel();
    final started = DateTime.now();
    final sent = _stage == _Stage.sent;
    _wait = sent ? 60 : 0;
    _remaining = (milliseconds / 1000).ceil();
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      // Recalcular também quando o navegador suspende a aba.
      final elapsed = DateTime.now().difference(started).inSeconds;
      final seconds = elapsed > timer.tick ? elapsed : timer.tick;
      setState(() {
        _wait = sent && seconds < 60 ? 60 - seconds : 0;
        _remaining = (milliseconds / 1000).ceil() - seconds;
        if (_remaining! <= 0) {
          timer.cancel();
          _remaining = 0;
          if (!sent) {
            _expired = true;
            _valid = false;
            _password.clear();
            _confirm.clear();
          }
        }
      });
    });
  }

  void _restart() {
    _timer?.cancel();
    _remaining = null;
    _password.clear();
    _confirm.clear();
    setState(() {
      _stage = _Stage.request;
      _error = null;
      _expired = false;
      _valid = false;
    });
  }

  Future<void> _send(String action) async {
    if (_busy) return;
    if (action != 'validar' && !(_form.currentState?.validate() ?? false)) {
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final remainingMs = await _auth.recover(
        action,
        action == 'solicitar'
            ? {'email': _email.text.trim()}
            : {
              'token': widget.token ?? '',
              if (action == 'redefinir') ...{
                'senha': _password.text,
                'confirmacao': _confirm.text,
              },
            },
      );
      if (!mounted) return;
      if (action == 'solicitar') {
        _stage = _Stage.sent;
        _countdown(900000);
      } else if (action == 'validar') {
        if (remainingMs != null && remainingMs <= 0) throw const ExpiredLink();
        _valid = true;
        if (remainingMs != null) _countdown(remainingMs);
      } else {
        _timer?.cancel();
        _expired = false;
        _done = true;
        _password.clear();
        _confirm.clear();
      }
    } on ExpiredLink {
      _timer?.cancel();
      _expired = true;
      _valid = false;
    } on AuthException catch (e) {
      _error = e.message;
    } catch (_) {
      _error = 'Não foi possível conectar ao servidor. Tente novamente.';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String? _check(String? raw) {
    final text = raw ?? '';
    if (text.trim().isEmpty || text.length < 8) {
      return 'Use pelo menos 8 caracteres.';
    }
    if (utf8.encode(text).length > 72) {
      return 'A senha é muito longa. Use menos caracteres.';
    }
    return null;
  }

  Widget _strength() {
    final text = _password.text;
    final variety =
        [
          RegExp('[A-Z]'),
          RegExp('[a-z]'),
          RegExp('[0-9]'),
          RegExp('[^A-Za-z0-9]'),
        ].where((r) => r.hasMatch(text)).length;
    final score =
        _check(text) != null || text.runes.toSet().length < 4
            ? 0
            : text.length >= 14 && variety >= 3
            ? 3
            : text.length >= 11 || variety >= 3
            ? 2
            : 1;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        LinearProgressIndicator(
          value: text.isEmpty ? 0 : (score + 1) / 4,
          color: [Colors.red, Colors.orange, Colors.blue, Colors.green][score],
        ),
        const SizedBox(height: 6),
        Text(
          text.isEmpty
              ? 'Use pelo menos 8 caracteres.'
              : 'Força estimada: ${['muito fraca', 'fraca', 'moderada', 'forte'][score]}',
          style: const TextStyle(fontSize: AppFont.caption),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final request = _stage == _Stage.request;
    final sent = _stage == _Stage.sent;
    final title =
        request
            ? 'Recuperar senha'
            : sent
            ? 'Solicitação processada'
            : _done
            ? 'Senha atualizada'
            : _expired
            ? 'Link expirado ou inválido'
            : 'Redefinir senha';
    final message =
        request
            ? 'Informe o e-mail cadastrado no PlanAlive.'
            : sent
            ? 'Se a conta estiver apta, enviaremos um link para o e-mail informado. Ele vale por 15 minutos. Verifique também a pasta de spam.'
            : _done
            ? 'Suas sessões anteriores foram encerradas. Entre com a nova senha.'
            : _expired
            ? 'Este link não está mais disponível. Solicite outro para continuar.'
            : _valid
            ? 'Crie uma senha que você não usa em outros serviços.'
            : 'Verificando o link de recuperação.';
    return Scaffold(
      backgroundColor: const Color(0xFFF6F7FB),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 430),
              child: Card(
                elevation: 0,
                color: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(24),
                  side: const BorderSide(color: Color(0xFFE9EAF1)),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(28),
                  child: Form(
                    key: _form,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Center(
                          child: Container(
                            width: 58,
                            height: 58,
                            decoration: BoxDecoration(
                              color: const Color(0xFF4F46E5),
                              borderRadius: BorderRadius.circular(17),
                            ),
                            child: Icon(
                              _done
                                  ? Icons.check_rounded
                                  : sent
                                  ? Icons.mark_email_read_outlined
                                  : Icons.lock_reset,
                              color: Colors.white,
                              size: 31,
                            ),
                          ),
                        ),
                        const SizedBox(height: 14),
                        const Text(
                          'PLANALIVE',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: AppFont.caption,
                            letterSpacing: 2,
                            color: Color(0xFF4F46E5),
                          ),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          title,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: AppFont.headline,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF20243B),
                          ),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          message,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            height: 1.45,
                            color: Color(0xFF606780),
                          ),
                        ),
                        if ((sent || _valid) &&
                            !_done &&
                            _remaining != null) ...[
                          const SizedBox(height: AppSpace.md),
                          Text(
                            _remaining == 0
                                ? 'Prazo encerrado. Reenvie o e-mail para receber outro link.'
                                : 'Tempo restante do link: $_time',
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontWeight: FontWeight.w600,
                              color: Color(0xFF4F46E5),
                            ),
                          ),
                        ],
                        const SizedBox(height: 22),
                        if (request)
                          TextFormField(
                            controller: _email,
                            enabled: !_busy,
                            keyboardType: TextInputType.emailAddress,
                            decoration: const InputDecoration(
                              labelText: 'E-mail',
                              prefixIcon: Icon(Icons.alternate_email),
                              border: OutlineInputBorder(),
                            ),
                            validator: AuthService.validateEmail,
                            onFieldSubmitted: (_) => _send('solicitar'),
                          ),
                        if (_valid && !_done) ...[
                          TextFormField(
                            controller: _password,
                            enabled: !_busy,
                            obscureText: _hide,
                            autocorrect: false,
                            enableSuggestions: false,
                            autofillHints: const [AutofillHints.newPassword],
                            onChanged: (_) => setState(() {}),
                            validator: _check,
                            decoration: InputDecoration(
                              labelText: 'Nova senha',
                              border: const OutlineInputBorder(),
                              suffixIcon: IconButton(
                                tooltip:
                                    _hide ? 'Mostrar senhas' : 'Ocultar senhas',
                                onPressed: () => setState(() => _hide = !_hide),
                                icon: Icon(
                                  _hide
                                      ? Icons.visibility_outlined
                                      : Icons.visibility_off_outlined,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: AppSpace.md),
                          _strength(),
                          const SizedBox(height: 18),
                          TextFormField(
                            controller: _confirm,
                            enabled: !_busy,
                            obscureText: _hide,
                            autocorrect: false,
                            enableSuggestions: false,
                            decoration: const InputDecoration(
                              labelText: 'Confirmar nova senha',
                              border: OutlineInputBorder(),
                            ),
                            validator:
                                (s) =>
                                    s == _password.text
                                        ? null
                                        : 'As senhas não coincidem.',
                            onFieldSubmitted: (_) => _send('redefinir'),
                          ),
                        ],
                        if (_error != null)
                          Padding(
                            padding: const EdgeInsets.only(top: AppSpace.md),
                            child: Text(
                              _error!,
                              style: const TextStyle(color: Color(0xFFB42318)),
                            ),
                          ),
                        const SizedBox(height: AppSpace.lg),
                        if (_busy)
                          const Center(child: CircularProgressIndicator())
                        else
                          SizedBox(
                            height: 48,
                            child: FilledButton(
                              onPressed:
                                  _done
                                      ? widget.onLogin
                                      : _expired
                                      ? _restart
                                      : sent && _wait > 0
                                      ? null
                                      : () => _send(
                                        request || sent
                                            ? 'solicitar'
                                            : _valid
                                            ? 'redefinir'
                                            : 'validar',
                                      ),
                              child: Text(
                                _done
                                    ? 'Entrar'
                                    : _expired
                                    ? 'Solicitar novo link'
                                    : request
                                    ? 'Enviar recuperação'
                                    : sent
                                    ? (_wait > 0
                                        ? 'Reenviar em ${_wait}s'
                                        : 'Reenviar e-mail')
                                    : _valid
                                    ? 'Salvar nova senha'
                                    : 'Tentar novamente',
                              ),
                            ),
                          ),
                        if (sent)
                          TextButton(
                            onPressed: _busy ? null : _restart,
                            child: const Text('Corrigir e-mail'),
                          ),
                        if (!_done)
                          TextButton(
                            onPressed: _busy ? null : widget.onLogin,
                            child: const Text('Voltar ao login'),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
