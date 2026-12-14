import 'dart:async';

import 'package:flutter/material.dart';
import 'services/auth_service.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_quill/flutter_quill.dart'
    show FlutterQuillLocalizations;
import 'model/auth_user.dart';
import 'pages/home_page.dart';
import 'pages/login_page.dart';
import 'pages/recovery_page.dart';
import 'package:flutter/services.dart' show SystemNavigator;

void main() {
  runApp(const MainApp());
}

class MainApp extends StatefulWidget {
  const MainApp({super.key});

  @override
  State<MainApp> createState() => _MainAppState();
}

class _MainAppState extends State<MainApp> {
  AuthUser? _user;
  Timer? _sessionCheck;
  bool _revoked = false;
  String? _resetToken;

  @override
  void initState() {
    super.initState();
    final fragment = Uri.tryParse(Uri.base.fragment);
    if (fragment?.path == '/redefinir') {
      _resetToken = fragment!.queryParameters['token'] ?? '';
      WidgetsBinding.instance.addPostFrameCallback((_) {
        SystemNavigator.routeInformationUpdated(
          uri: Uri.parse('/'),
          replace: true,
        );
      });
    }
  }

  void _changeUser(AuthUser? user, {bool revoked = false}) {
    _sessionCheck?.cancel();
    setState(() {
      _user = user;
      _revoked = revoked;
    });
    if (user == null) return;
    _sessionCheck = Timer.periodic(const Duration(seconds: 30), (_) async {
      try {
        final denied = await AuthService().revoked(user);
        if (mounted && identical(user, _user) && denied) {
          _changeUser(null, revoked: true);
        }
      } catch (_) {
        // Uma falha de rede não confirma revogação. Tentar de novo no próximo ciclo.
      }
    });
  }

  @override
  void dispose() {
    _sessionCheck?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      key: ObjectKey(_user),
      title: 'PlanAlive',
      initialRoute: '/',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF6558D3)),
        scaffoldBackgroundColor: const Color(0xFFF7F7FB),
        useMaterial3: true,
      ),
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        FlutterQuillLocalizations.delegate,
      ],
      supportedLocales: const [Locale('pt', 'BR'), Locale('en', 'US')],
      home:
          _resetToken != null
              ? RecoveryPage(
                token: _resetToken,
                onLogin: () => setState(() => _resetToken = null),
              )
              : _user == null
              ? Column(
                children: [
                  if (_revoked)
                    const Material(
                      color: Color(0xFFFFF4E6),
                      child: SafeArea(
                        bottom: false,
                        child: Padding(
                          padding: EdgeInsets.all(12),
                          child: Text(
                            'Sessão encerrada. Entre novamente ou consulte a administração.',
                          ),
                        ),
                      ),
                    ),
                  Expanded(child: LoginPage(onAuthenticated: _changeUser)),
                ],
              )
              : HomePage(user: _user!, onLogout: () => _changeUser(null)),
      debugShowCheckedModeBanner: false,
    );
  }
}
