import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// Indicador de carregamento com a explicação do que está sendo buscado.
class LoadingState extends StatelessWidget {
  const LoadingState(this.message, {super.key});

  final String message;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(AppSpace.xl),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(
            width: 28,
            height: 28,
            child: CircularProgressIndicator(strokeWidth: 3),
          ),
          const SizedBox(height: AppSpace.md),
          Text(
            message,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: AppFont.body,
              color: AppColors.muted,
            ),
          ),
        ],
      ),
    ),
  );
}

/// Estado vazio: o que falta e, quando houver, o próximo passo.
class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    this.message,
    this.dense = false,
  });

  /// Versão para dentro de cartões: sem margem vertical e com rolagem se faltar altura.
  final bool dense;
  final IconData icon;
  final String title;
  final String? message;

  @override
  Widget build(BuildContext context) => Center(
    child: SingleChildScrollView(
      padding: EdgeInsets.symmetric(
        horizontal: dense ? AppSpace.sm : AppSpace.xl,
        vertical: dense ? 0 : AppSpace.xxl,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.all(AppSpace.md),
            decoration: const BoxDecoration(
              color: Color(0xFFEEF2FF),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, color: AppColors.primary, size: 28),
          ),
          const SizedBox(height: AppSpace.md),
          Text(
            title,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: AppFont.subtitle,
              fontWeight: FontWeight.w700,
              color: AppColors.ink,
            ),
          ),
          if (message != null) ...[
            const SizedBox(height: AppSpace.xs),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Text(
                message!,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: AppFont.body,
                  color: AppColors.muted,
                ),
              ),
            ),
          ],
        ],
      ),
    ),
  );
}
