import 'package:flutter/material.dart';

/// Cores da interface. Os tons de texto foram escolhidos para manter contraste
/// mínimo de 4,5:1 sobre fundo claro, inclusive projetados.
abstract final class AppColors {
  static const ink = Color(0xFF20253B);
  static const muted = Color(0xFF5F6474);
  static const subtle = Color(0xFF6B7280);
  static const brand = Color(0xFF6558D3);
  static const primary = Color(0xFF4F46E5);
  static const background = Color(0xFFF7F7FB);
  static const border = Color(0xFFE5E7EB);
}

/// Escala tipográfica única. Fora da folha A4 do editor (que replica o
/// documento exportado), nenhum texto usa tamanho fora desta lista.
abstract final class AppFont {
  static const double micro = 11;
  static const double caption = 12;
  static const double label = 13;
  static const double body = 14;
  static const double subtitle = 16;
  static const double title = 18;
  static const double headline = 22;
  static const double display = 28;
}

/// Espaçamentos padrão (múltiplos de 4).
abstract final class AppSpace {
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 24;
  static const double xxl = 32;
}

/// Larguras padrão de diálogos.
abstract final class AppDialog {
  /// Confirmações e formulários curtos.
  static const double compact = 440;

  /// Formulários com vários campos e listas.
  static const double regular = 560;

  /// Formulários em duas colunas e históricos.
  static const double wide = 720;

  /// Prévia de documento.
  static const double document = 860;
}

ThemeData buildAppTheme() {
  final scheme = ColorScheme.fromSeed(seedColor: AppColors.brand);
  final base = ThemeData(
    colorScheme: scheme,
    scaffoldBackgroundColor: AppColors.background,
    useMaterial3: true,
  );
  final text = base.textTheme.apply(
    bodyColor: AppColors.ink,
    displayColor: AppColors.ink,
  );
  return base.copyWith(
    textTheme: text.copyWith(
      headlineSmall: text.headlineSmall?.copyWith(
        fontSize: AppFont.headline,
        fontWeight: FontWeight.w800,
      ),
      titleLarge: text.titleLarge?.copyWith(
        fontSize: AppFont.title,
        fontWeight: FontWeight.w800,
      ),
      titleMedium: text.titleMedium?.copyWith(
        fontSize: AppFont.subtitle,
        fontWeight: FontWeight.w700,
      ),
      bodyLarge: text.bodyLarge?.copyWith(fontSize: AppFont.subtitle),
      bodyMedium: text.bodyMedium?.copyWith(fontSize: AppFont.body),
      bodySmall: text.bodySmall?.copyWith(
        fontSize: AppFont.caption,
        color: AppColors.muted,
      ),
      labelLarge: text.labelLarge?.copyWith(
        fontSize: AppFont.body,
        fontWeight: FontWeight.w700,
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(AppSpace.xl),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      titleTextStyle: text.titleLarge?.copyWith(
        fontSize: AppFont.title,
        fontWeight: FontWeight.w800,
        color: AppColors.ink,
      ),
    ),
    tooltipTheme: const TooltipThemeData(
      textStyle: TextStyle(fontSize: AppFont.caption, color: Colors.white),
    ),
  );
}
