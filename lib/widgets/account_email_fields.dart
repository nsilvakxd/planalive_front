import 'package:flutter/material.dart';
import '../services/auth_service.dart';
import '../theme/app_theme.dart';

class AccountEmailFields extends StatefulWidget {
  const AccountEmailFields({
    super.key,
    required this.onChanged,
    this.initial = '',
  });
  final String initial;
  final ValueChanged<String> onChanged;
  @override
  State<AccountEmailFields> createState() => _AccountEmailFieldsState();
}

class _AccountEmailFieldsState extends State<AccountEmailFields> {
  late String email = widget.initial;
  @override
  Widget build(BuildContext context) => Column(
    children: [
      TextFormField(
        initialValue: widget.initial,
        decoration: const InputDecoration(
          labelText: 'E-mail de acesso',
          border: OutlineInputBorder(),
        ),
        autocorrect: false,
        keyboardType: TextInputType.emailAddress,
        validator: AuthService.validateEmail,
        onChanged: (value) {
          setState(() => email = value.trim());
          widget.onChanged(email);
        },
      ),
      if (widget.initial.isEmpty ||
          widget.initial.toLowerCase() != email.toLowerCase()) ...[
        const SizedBox(height: AppSpace.md),
        TextFormField(
          keyboardType: TextInputType.emailAddress,
          autocorrect: false,
          decoration: const InputDecoration(
            labelText: 'Confirmar e-mail',
            border: OutlineInputBorder(),
          ),
          validator:
              (value) =>
                  value?.trim().toLowerCase() == email.toLowerCase()
                      ? null
                      : 'Os e-mails não coincidem.',
        ),
      ],
      const SizedBox(height: AppSpace.md),
    ],
  );
}
