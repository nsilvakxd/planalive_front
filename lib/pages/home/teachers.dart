part of '../home_page.dart';

extension _TeachersPart on _HomePageState {
  Future<void> _loadTeachers() async {
    _refresh(() {
      _loadingTeachers = true;
      _teacherError = null;
    });
    try {
      final teachers = await _adminUserService.listTeachers(widget.user);
      if (mounted) {
        _refresh(
          () =>
              _teachers
                ..clear()
                ..addAll(teachers),
        );
      }
    } catch (error) {
      if (mounted) _refresh(() => _teacherError = error.toString());
    } finally {
      if (mounted) _refresh(() => _loadingTeachers = false);
    }
  }

  Future<void> _changePeriod(Map<String, String> teacher) =>
      _once('period', () => _periodForm(teacher));

  Future<void> _periodForm(Map<String, String> teacher) async {
    final start = DateTime.tryParse(teacher['inicio'] ?? '');
    final end = DateTime.tryParse(teacher['fim'] ?? '');
    final range = await showDialog<DateTimeRange>(
      context: context,
      builder:
          (_) => PlanningRangePicker(
            initialRange:
                start == null || end == null
                    ? null
                    : DateTimeRange(start: start, end: end),
          ),
    );
    if (!mounted || range == null) return;
    final confirm = await showDialog<bool>(
      context: context,
      builder:
          (ctx) => AlertDialog(
            title: const Text('Alterar vigência?'),
            content: Text(
              "${teacher['name']} · ${teacher['classes']}\n${_displayDate(range.start)} a ${_displayDate(range.end)}\nA alteração encerra as sessões anteriores.",
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancelar'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Confirmar'),
              ),
            ],
          ),
    );
    if (!mounted || confirm != true) return;
    try {
      await _adminUserService.updatePeriod(
        widget.user,
        int.parse(teacher['id']!),
        range.start,
        range.end,
      );
      if (mounted) await _loadTeachers();
      if (mounted) _notice('Vigência atualizada.');
    } catch (e) {
      if (mounted) {
        _notice('Não foi possível atualizar a vigência. ${userMessage(e)}');
      }
    }
  }

  Widget _teachersPage() => ListView(
    padding: EdgeInsets.zero,
    children: [
      _pageHeading(
        'Gerenciamento de Docentes',
        'Ambiente de segurança administrativa para gerenciar professores, auxiliares e atribuições.',
        'Cadastrar docente',
        Icons.person_add_alt_1,
        _createTeacher,
      ),
      const SizedBox(height: 22),
      LayoutBuilder(
        builder: (context, c) {
          final cols =
              c.maxWidth > 760
                  ? 4
                  : c.maxWidth >= 400
                  ? 2
                  : 1;
          final count = _teachers.length;
          return GridView.count(
            crossAxisCount: cols,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            crossAxisSpacing: 16,
            mainAxisSpacing: 16,
            mainAxisExtent: 96,
            children: [
              _smallMetric(
                'Total de docentes',
                '$count',
                Icons.people_outline,
                const Color(0xFF4F46E5),
              ),
              _smallMetric(
                'Titulares',
                '${_teachers.where((t) => t['type'] == 'Titular').length}',
                Icons.verified_user_outlined,
                const Color(0xFF059669),
              ),
              _smallMetric(
                'Auxiliares',
                '${_teachers.where((t) => t['type'] == 'Auxiliar').length}',
                Icons.menu_book_outlined,
                const Color(0xFFEA580C),
              ),
              _smallMetric(
                'Substitutos',
                '${_teachers.where((t) => t['type'] == 'Substituto').length}',
                Icons.calendar_month_outlined,
                const Color(0xFF9333EA),
              ),
            ],
          );
        },
      ),
      const SizedBox(height: 18),
      _searchField(
        'Pesquisar docente por nome, e-mail ou matéria…',
        (v) => _refresh(() => _teacherSearch = v),
      ),
      const SizedBox(height: 18),
      if (_teacherError != null)
        Padding(
          padding: const EdgeInsets.only(bottom: AppSpace.md),
          child: Text(
            _teacherError!,
            style: const TextStyle(color: Colors.red),
          ),
        ),
      if (_loadingTeachers) const LinearProgressIndicator(),
      _peopleTable(
        empty:
            _loadingTeachers
                ? 'Carregando docentes…'
                : _teacherSearch.trim().isNotEmpty
                ? 'Nenhum docente encontrado para esta pesquisa.'
                : 'Nenhum docente cadastrado. Use Cadastrar docente para começar.',
        headers: const [
          'Docente',
          'Informações',
          'Competência',
          'Status',
          'Ações',
        ],
        rows:
            _teachers
                .where(
                  (t) => '${t['name']} ${t['email']} ${t['type']}'
                      .toLowerCase()
                      .contains(_teacherSearch.toLowerCase()),
                )
                .map(
                  (t) => [
                    Text(
                      t['name']!,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    Text(
                      t['email']!,
                      style: const TextStyle(
                        fontSize: AppFont.micro,
                        color: Color(0xFF6B7280),
                      ),
                    ),
                    Text(
                      t['type'] == 'Substituto'
                          ? "Substituto · ${t['classes']}\n${_displayDate(t['inicio'])} a ${_displayDate(t['fim'])}"
                          : t['type']!,
                    ),
                    _status(t['active']!),
                    Wrap(
                      children: [
                        IconButton(
                          tooltip: 'Editar docente',
                          icon: const Icon(Icons.edit_outlined),
                          onPressed: () async {
                            if (await _editAccount(
                              int.parse(t['id']!),
                              t['name']!,
                              t['email']!,
                              guardian: false,
                            )) {
                              await Future.wait([
                                _loadTeachers(),
                                _loadPlans(),
                              ]);
                            }
                          },
                        ),
                        if (t['type'] == 'Substituto')
                          IconButton(
                            tooltip: 'Alterar vigência',
                            icon: const Icon(Icons.date_range_outlined),
                            onPressed: () => _changePeriod(t),
                          ),
                        _accountStatusAction(t, _loadTeachers),
                        IconButton(
                          tooltip: 'Excluir docente',
                          icon: const Icon(Icons.delete_outline),
                          onPressed: () async {
                            if (await _deleteAccount(
                              int.parse(t['id']!),
                              t['name']!,
                            )) {
                              await _loadTeachers();
                            }
                          },
                        ),
                      ],
                    ),
                  ],
                )
                .toList(),
      ),
    ],
  );

  Future<bool> _editAccount(
    int id,
    String currentName,
    String currentEmail, {
    required bool guardian,
  }) async {
    final data = await _formDialog(
      guardian ? 'Editar responsável' : 'Editar docente',
      [('name', 'Nome completo'), ('email', 'E-mail de acesso')],
      initial: {'name': currentName, 'email': currentEmail},
    );
    final name = data?['name']?.trim();
    if (!mounted || data == null) return false;
    final email = data['email']?.trim() ?? '';
    if (name == null ||
        name.isEmpty ||
        AuthService.validateEmail(email) != null) {
      _notice('Informe o nome e um e-mail válido.');
      return false;
    }
    try {
      await _adminUserService.editAccount(
        widget.user,
        id,
        name,
        guardian: guardian,
        email: email,
      );
      return true;
    } catch (error) {
      if (mounted) _notice(error.toString());
      return false;
    }
  }

  Future<bool> _deleteAccount(int id, String name) async {
    if (!await _confirm(
          'Excluir conta',
          'Excluir a conta de $name? O acesso é encerrado e o e-mail fica livre '
              'para um novo cadastro. Planos, comunicados e registros de auditoria '
              'continuam no histórico.',
        ) ||
        !mounted) {
      return false;
    }
    try {
      await _adminUserService.deleteAccount(widget.user, id);
      return true;
    } catch (error) {
      if (mounted) _notice(error.toString());
      return false;
    }
  }

  Future<void> _createTeacher() => _once('teacher', _teacherForm);

  Future<void> _teacherForm() async {
    final accountKey = GlobalKey<FormState>();
    if (widget.user.profile != 'ADMIN') return;
    var name = '';
    int? substituteRoomId;
    DateTimeRange? substitutePeriod;
    String? substituteError;
    var email = '';
    var password = '';
    String? passwordError;
    var profile = 'DOCENTE_TITULAR';
    final values = await showDialog<Map<String, String>>(
      context: context,
      builder:
          (dialogContext) => StatefulBuilder(
            builder:
                (dialogContext, refresh) => AlertDialog(
                  title: const Text('Cadastrar docente'),
                  scrollable: true,
                  content: SizedBox(
                    width: AppDialog.wide,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Form(
                          key: accountKey,
                          child: Column(
                            children: [
                              TextFormField(
                                validator:
                                    (value) =>
                                        (value ?? '').trim().isEmpty
                                            ? 'Informe o nome completo.'
                                            : null,
                                onChanged: (value) => name = value,
                                decoration: const InputDecoration(
                                  labelText: 'Nome completo',
                                ),
                              ),
                              const SizedBox(height: AppSpace.md),
                              AccountEmailFields(
                                onChanged: (value) => email = value,
                              ),
                            ],
                          ),
                        ),

                        _passwordGuidance(dialogContext),
                        TextField(
                          onChanged: (value) => password = value,
                          obscureText: true,
                          decoration: InputDecoration(
                            labelText: 'Senha inicial',
                            errorText: passwordError,
                          ),
                        ),
                        const SizedBox(height: AppSpace.md),
                        DropdownButtonFormField<String>(
                          initialValue: profile,
                          decoration: const InputDecoration(
                            labelText: 'Perfil docente',
                          ),
                          items: const [
                            DropdownMenuItem(
                              value: 'DOCENTE_TITULAR',
                              child: Text('Titular'),
                            ),
                            DropdownMenuItem(
                              value: 'DOCENTE_AUXILIAR',
                              child: Text('Auxiliar'),
                            ),
                            DropdownMenuItem(
                              value: 'DOCENTE_SUBSTITUTO',
                              child: Text('Substituto'),
                            ),
                          ],
                          onChanged:
                              (value) =>
                                  refresh(() => profile = value ?? profile),
                        ),
                        if (profile == 'DOCENTE_SUBSTITUTO') ...[
                          const SizedBox(height: AppSpace.md),
                          DropdownButtonFormField<int>(
                            initialValue: substituteRoomId,
                            isExpanded: true,
                            decoration: const InputDecoration(
                              labelText: 'Turma de atuação',
                            ),
                            items: [
                              for (final room in _planClasses)
                                DropdownMenuItem(
                                  value: (room['id'] as num).toInt(),
                                  child: Text(
                                    '${room['nome']}',
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                            ],
                            onChanged: (value) => substituteRoomId = value,
                          ),
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: const Icon(Icons.calendar_month_outlined),
                            title: const Text('Período de atuação'),
                            subtitle: Text(
                              substitutePeriod == null
                                  ? 'Selecione a data inicial e final'
                                  : '${_displayDate(substitutePeriod!.start)} a ${_displayDate(substitutePeriod!.end)}',
                            ),
                            onTap: () async {
                              final range = await showDialog<DateTimeRange>(
                                context: dialogContext,
                                builder:
                                    (_) => PlanningRangePicker(
                                      initialRange: substitutePeriod,
                                    ),
                              );
                              if (range == null || !dialogContext.mounted) {
                                return;
                              }
                              refresh(() {
                                substitutePeriod = range;
                                substituteError = null;
                              });
                            },
                          ),
                          if (substituteError != null)
                            Text(
                              substituteError!,
                              style: TextStyle(
                                color:
                                    Theme.of(dialogContext).colorScheme.error,
                              ),
                            ),
                        ],
                      ],
                    ),
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(dialogContext),
                      child: const Text('Cancelar'),
                    ),
                    FilledButton(
                      onPressed: () {
                        final valid = accountKey.currentState!.validate();
                        if (!_validInitialPassword(password)) {
                          refresh(
                            () =>
                                passwordError =
                                    'Digite uma senha que atenda aos critérios acima.',
                          );
                          return;
                        }
                        if (!valid) return;
                        if (profile == 'DOCENTE_SUBSTITUTO' &&
                            (substituteRoomId == null ||
                                substitutePeriod == null)) {
                          refresh(
                            () =>
                                substituteError =
                                    'Selecione a turma e o período de atuação.',
                          );
                          return;
                        }
                        Navigator.pop(dialogContext, {
                          'name': name.trim(),
                          'email': email.trim(),
                          'password': password,
                          'profile': profile,
                        });
                      },
                      child: const Text('Criar acesso'),
                    ),
                  ],
                ),
          ),
    );
    if (!mounted || values == null) return;
    try {
      final teacher = await _adminUserService.createTeacher(
        admin: widget.user,
        name: values['name']!,
        email: values['email']!,
        password: values['password']!,
        profile: values['profile']!,
        substituteRoomId:
            values['profile'] == 'DOCENTE_SUBSTITUTO' ? substituteRoomId : null,
        substituteStart:
            values['profile'] == 'DOCENTE_SUBSTITUTO'
                ? substitutePeriod?.start
                : null,
        substituteEnd:
            values['profile'] == 'DOCENTE_SUBSTITUTO'
                ? substitutePeriod?.end
                : null,
      );
      if (mounted) {
        _refresh(() => _teachers.add(teacher));
        _notice('Conta docente criada. Entregue a senha inicial ao usuário.');
      }
    } catch (error) {
      if (mounted) _notice(error.toString());
    }
  }

  Widget _accountStatusAction(
    Map<String, String> account,
    Future<void> Function() reload,
  ) {
    final id = int.tryParse(account['id'] ?? '');
    if (id == null || widget.user.profile != 'ADMIN') {
      return const SizedBox.shrink();
    }
    final current = account['active'];
    const actions = {
      'ATIVO': 'Reativar conta',
      'SUSPENSO': 'Suspender conta',
      'INATIVO': 'Inativar conta',
    };
    return PopupMenuButton<String>(
      tooltip: 'Gerenciar conta',
      icon: const Icon(Icons.manage_accounts_outlined),
      itemBuilder:
          (_) => [
            for (final action in actions.entries)
              if (accountStatusLabel(action.key) != current)
                PopupMenuItem(value: action.key, child: Text(action.value)),
            const PopupMenuDivider(),
            const PopupMenuItem(
              value: 'history',
              child: Text('Histórico de status'),
            ),
          ],
      onSelected:
          (value) => _once('status-$id', () async {
            if (value == 'history') {
              await _showStatusHistory(id, account['name']!);
              return;
            }
            final confirmed = await showDialog<bool>(
              context: context,
              builder:
                  (dialog) => AlertDialog(
                    title: Text(actions[value]!),
                    content: Text(
                      "${account['name']} · $current → ${accountStatusLabel(value)}\n\n"
                      "${value == 'ATIVO' ? 'Será necessário entrar novamente.' : 'O acesso será bloqueado e as sessões serão revogadas. Os dados e vínculos serão preservados.'}",
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(dialog, false),
                        child: const Text('Cancelar'),
                      ),
                      FilledButton(
                        onPressed: () => Navigator.pop(dialog, true),
                        child: const Text('Confirmar'),
                      ),
                    ],
                  ),
            );
            if (confirmed != true || !mounted) return;
            try {
              await _adminUserService.updateStatus(
                widget.user,
                id,
                status: value,
              );
              if (mounted) await reload();
              if (mounted) {
                _notice('Status atualizado para ${accountStatusLabel(value)}.');
              }
            } catch (error) {
              if (mounted) {
                _notice(
                  'Não foi possível alterar o status. ${userMessage(error)}',
                );
              }
            }
          }),
    );
  }

  Future<void> _showStatusHistory(int id, String name) async {
    try {
      final events = await _adminUserService.statusHistory(widget.user, id);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder:
            (dialog) => AlertDialog(
              title: Text('Histórico de status · $name'),
              content: SizedBox(
                width: AppDialog.compact,
                child:
                    events.isEmpty
                        ? const Text('Nenhuma alteração registrada.')
                        : ListView.builder(
                          shrinkWrap: true,
                          itemCount: events.length,
                          itemBuilder: (_, i) {
                            final event = events[i];
                            final time =
                                DateTime.parse(event['ocorridoEm']).toLocal();
                            return ListTile(
                              contentPadding: EdgeInsets.zero,
                              title: Text(
                                '${accountStatusLabel(event['anterior'])} → ${accountStatusLabel(event['atual'])}',
                              ),
                              subtitle: Text(
                                "${DateFormat('dd/MM/yyyy HH:mm:ss').format(time)} · ${event['operador']}",
                              ),
                            );
                          },
                        ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialog),
                  child: const Text('Fechar'),
                ),
              ],
            ),
      );
    } catch (error) {
      if (mounted) {
        _notice('Não foi possível carregar o histórico. ${userMessage(error)}');
      }
    }
  }
}
