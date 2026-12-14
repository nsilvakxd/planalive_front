import 'package:flutter/material.dart';
import '../theme/app_theme.dart';
import '../widgets/planalive_logo.dart';

import '../model/auth_user.dart';
import '../services/auth_service.dart';
import 'recovery_page.dart';

class LoginPage extends StatefulWidget {
  const LoginPage({super.key, required this.onAuthenticated});

  final ValueChanged<AuthUser> onAuthenticated;

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _auth = AuthService();
  bool _loading = false;
  bool _hidePassword = true;
  String? _error;

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_loading || !_formKey.currentState!.validate()) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final user = await _auth.login(
        _emailController.text,
        _passwordController.text,
      );
      if (mounted) widget.onAuthenticated(user);
    } on AuthException catch (e) {
      if (mounted) {
        setState(() {
          _hidePassword = true;
          _error = e.message;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(
          () =>
              _error =
                  'Não foi possível conectar ao servidor. Verifique se o PlanAlive está em execução.',
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF6F7FB),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(AppSpace.xl),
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
                padding: EdgeInsets.all(
                  MediaQuery.sizeOf(context).width < 400 ? 20 : 32,
                ),
                child: Form(
                  key: _formKey,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const PlanAliveLogo(),
                      const SizedBox(height: AppSpace.md),
                      const Text(
                        'Entre com sua conta cadastrada pela administração.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: Color(0xFF777C8C)),
                      ),
                      const SizedBox(height: 28),
                      TextFormField(
                        controller: _emailController,
                        readOnly: _loading,
                        textInputAction: TextInputAction.next,
                        onChanged: (_) {
                          if (_error != null) setState(() => _error = null);
                        },
                        keyboardType: TextInputType.emailAddress,
                        autofillHints: const [AutofillHints.username],
                        decoration: const InputDecoration(
                          labelText: 'E-mail',
                          prefixIcon: Icon(Icons.alternate_email),
                          border: OutlineInputBorder(),
                        ),
                        validator: AuthService.validateEmail,
                      ),
                      const SizedBox(height: 14),
                      TextFormField(
                        controller: _passwordController,
                        readOnly: _loading,
                        enableSuggestions: false,
                        autocorrect: false,
                        onChanged: (_) {
                          if (_error != null) setState(() => _error = null);
                        },
                        obscureText: _hidePassword,
                        autofillHints: const [AutofillHints.password],
                        onFieldSubmitted: (_) => _submit(),
                        decoration: InputDecoration(
                          labelText: 'Senha',
                          prefixIcon: const Icon(Icons.lock_outline),
                          border: const OutlineInputBorder(),
                          suffixIcon: IconButton(
                            tooltip:
                                _hidePassword
                                    ? 'Mostrar senha'
                                    : 'Ocultar senha',
                            onPressed:
                                () => setState(
                                  () => _hidePassword = !_hidePassword,
                                ),
                            icon: Icon(
                              _hidePassword
                                  ? Icons.visibility_outlined
                                  : Icons.visibility_off_outlined,
                            ),
                          ),
                        ),
                        validator:
                            (value) =>
                                value == null || value.isEmpty
                                    ? 'Informe sua senha.'
                                    : null,
                      ),
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton(
                          onPressed:
                              _loading
                                  ? null
                                  : () => Navigator.push(
                                    context,
                                    MaterialPageRoute<void>(
                                      builder:
                                          (ctx) => RecoveryPage(
                                            initialEmail:
                                                _emailController.text.trim(),
                                            onLogin: () => Navigator.pop(ctx),
                                          ),
                                    ),
                                  ),
                          child: const Text('Esqueci minha senha'),
                        ),
                      ),
                      if (_error != null) ...[
                        const SizedBox(height: 14),
                        Semantics(
                          liveRegion: true,
                          child: Text(
                            _error!,
                            style: const TextStyle(color: Color(0xFFB42318)),
                          ),
                        ),
                      ],
                      const SizedBox(height: 22),
                      SizedBox(
                        height: 50,
                        child: FilledButton(
                          onPressed: _loading ? null : _submit,
                          child:
                              _loading
                                  ? const SizedBox(
                                    width: 21,
                                    height: 21,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: Colors.white,
                                    ),
                                  )
                                  : const Text('Entrar'),
                        ),
                      ),
                      const SizedBox(height: 14),
                      const Text(
                        'Acesso individual. Docentes e responsáveis precisam ser cadastrados pelo administrador.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: AppFont.micro,
                          color: Color(0xFF777C8C),
                          height: 1.4,
                        ),
                      ),
                    ],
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
