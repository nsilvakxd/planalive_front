part of '../home_page.dart';

extension _GuardiansPart on _HomePageState {
  Future<void> _loadGuardians() async {
    try {
      final rows = await _adminUserService.listGuardians(widget.user);
      if (!mounted) return;
      _refresh(() {
        _guardians
          ..clear()
          ..addAll(
            rows.map(
              (r) => {
                'id': '${r['id']}',
                'name': '${r['nome']}',
                'email': '${r['email']}',
                'class':
                    ((r['vinculos'] as List?) ?? []).isNotEmpty
                        ? ((r['vinculos'] as List)
                            .map((link) => '${link['turma']}: ${link['aluno']}')
                            .join(', '))
                        : ((r['turmas'] as List?) ?? [])
                            .map(
                              (room) => '${room['nome']}: aluno não informado',
                            )
                            .join(', '),
                'active': accountStatusLabel(r['status']),
              },
            ),
          );
      });
      final audit = await _adminUserService.listGuardianAudit(widget.user);
      if (mounted) {
        _refresh(() {
          _guardianAudit
            ..clear()
            ..addAll(
              audit.map(
                (row) => {
                  'responsavel': '${row['responsavel']}',
                  'turma': '${row['turma']}',
                  'aluno': '${row['aluno'] ?? ''}',
                  'operador': '${row['operador']}',
                  'quando': '${row['quando']}',
                  'acao': '${row['acao'] ?? 'VINCULADO'}',
                },
              ),
            );
        });
      }
    } catch (error) {
      if (mounted) {
        _notice(
          'Não foi possível carregar os responsáveis. ${userMessage(error)}',
        );
      }
    }
  }

  Widget _guardiansPage() => ListView(
    padding: EdgeInsets.zero,
    children: [
      _pageHeading(
        'Gerenciamento de Responsáveis',
        'Conecte famílias aos alunos, liberando acessos aos planos publicados e comunicados pedagógicos.',
        'Cadastrar responsável',
        Icons.person_add_alt_1,
        _createGuardian,
      ),
      const SizedBox(height: 22),
      LayoutBuilder(
        builder: (context, c) {
          final cols = c.maxWidth > 760 ? 3 : 1;
          return GridView.count(
            crossAxisCount: cols,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            crossAxisSpacing: 18,
            mainAxisSpacing: 14,
            mainAxisExtent: 96,
            children: [
              _smallMetric(
                'Total de responsáveis',
                '${_guardians.length}',
                Icons.favorite_border,
                const Color(0xFFDB2777),
              ),
              _smallMetric(
                'Responsáveis vinculados',
                '${_guardians.where((g) => (g['class'] ?? '').isNotEmpty).length}',
                Icons.child_care,
                const Color(0xFF4F46E5),
              ),
              _smallMetric(
                'Acesso ativo',
                '${_guardians.where((g) => g['active'] == 'Ativo').length} ${_guardians.where((g) => g['active'] == 'Ativo').length == 1 ? 'conta' : 'contas'}',
                Icons.check_circle_outline,
                const Color(0xFF059669),
              ),
            ],
          );
        },
      ),
      const SizedBox(height: 18),
      _searchField(
        'Pesquisar responsável pelo nome, e-mail ou aluno…',
        (v) => _refresh(() => _guardianSearch = v),
      ),
      const SizedBox(height: 18),
      _peopleTable(
        empty:
            _guardianSearch.trim().isEmpty
                ? 'Nenhum responsável cadastrado. Use Cadastrar responsável para vincular uma família a um aluno.'
                : 'Nenhum responsável encontrado para esta pesquisa.',
        headers: const [
          'Responsável',
          'Contato',
          'Turmas vinculadas',
          'Status',
          'Ações',
        ],
        rows:
            _guardians
                .where(
                  (g) => '${g['name']} ${g['email']} ${g['class']}'
                      .toLowerCase()
                      .contains(_guardianSearch.toLowerCase()),
                )
                .map(
                  (g) => [
                    Text(
                      g['name']!,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    Text(g['email'] ?? '—'),
                    Text(
                      (g['class'] ?? '').isEmpty
                          ? 'Nenhuma turma'
                          : g['class']!,
                    ),
                    _status(g['active']!),
                    Wrap(
                      children: [
                        IconButton(
                          tooltip: 'Ver e editar responsável',
                          icon: const Icon(Icons.person_search_outlined),
                          onPressed: () => _openGuardian(int.parse(g['id']!)),
                        ),
                        IconButton(
                          tooltip: 'Vincular a outra turma cadastrada',
                          icon: const Icon(Icons.link),
                          onPressed: () => _linkGuardian(g),
                        ),
                        _accountStatusAction(g, _loadGuardians),
                      ],
                    ),
                  ],
                )
                .toList(),
      ),
      const SizedBox(height: AppSpace.xl),
      const Text(
        'Histórico de vínculos',
        style: TextStyle(
          fontSize: AppFont.subtitle,
          fontWeight: FontWeight.w800,
        ),
      ),
      const SizedBox(height: 10),
      _peopleTable(
        empty: 'Nenhuma alteração de vínculo registrada.',
        headers: const [
          'Responsável',
          'Turma',
          'Aluno',
          'Ação',
          'Operador',
          'Data e hora',
        ],
        rows:
            _guardianAudit
                .take(50)
                .map(
                  (event) => [
                    Text(event['responsavel'] ?? ''),
                    Text(event['turma'] ?? ''),
                    Text(event['aluno'] ?? ''),
                    Text(event['acao'] ?? ''),
                    Text(event['operador'] ?? ''),
                    Text(_displayDateTime(event['quando'] ?? '')),
                  ],
                )
                .toList(),
      ),
    ],
  );

  String _studentNames(Map<String, dynamic> guardian) {
    final names = (guardian['vinculos'] as List)
        .map((link) => link['aluno'])
        .join(', ');
    return names.isEmpty ? 'Aluno não informado' : names;
  }

  Future<void> _openGuardian(int id, {int? roomId}) async {
    var details = _adminUserService.guardian(widget.user, id);
    await showDialog<void>(
      context: context,
      builder:
          (dialogContext) => StatefulBuilder(
            builder: (context, refresh) {
              Future<void> reload() async {
                if (dialogContext.mounted) {
                  refresh(
                    () => details = _adminUserService.guardian(widget.user, id),
                  );
                }
                if (mounted) {
                  await Future.wait([_loadGuardians(), _loadPlans()]);
                }
              }

              return FutureBuilder<Map<String, dynamic>>(
                future: details,
                builder: (context, snapshot) {
                  final data =
                      snapshot.connectionState == ConnectionState.done
                          ? snapshot.data
                          : null;
                  final links =
                      ((data?['vinculos'] as List?) ?? [])
                          .where(
                            (link) =>
                                roomId == null || link['turmaId'] == roomId,
                          )
                          .toList();
                  final rooms =
                      ((data?['turmas'] as List?) ?? [])
                          .where(
                            (room) => roomId == null || room['id'] == roomId,
                          )
                          .toList();
                  return AlertDialog(
                    title: Text(data?['nome']?.toString() ?? 'Responsável'),
                    content: SizedBox(
                      width: AppDialog.regular,
                      height: 370,
                      child:
                          snapshot.hasError
                              ? Text(
                                'Não foi possível carregar. ${userMessage(snapshot.error!)}',
                              )
                              : data == null
                              ? const LoadingState(
                                'Carregando vínculos do responsável…',
                              )
                              : ListView(
                                children: [
                                  Text(
                                    '${data['email']} · ${accountStatusLabel(data['status'])}',
                                  ),
                                  const SizedBox(height: AppSpace.md),
                                  TextButton.icon(
                                    onPressed: () async {
                                      await _linkGuardian({
                                        'id': '$id',
                                        'name': '${data['nome']}',
                                      }, fixedRoomId: roomId);
                                      await reload();
                                    },
                                    icon: const Icon(Icons.link),
                                    label: const Text('Vincular aluno'),
                                  ),
                                  if (links.isEmpty && rooms.isEmpty)
                                    const Text(
                                      'Nenhum aluno vinculado neste escopo.',
                                    ),
                                  for (final link in links)
                                    ListTile(
                                      contentPadding: EdgeInsets.zero,
                                      title: Text('${link['aluno']}'),
                                      subtitle: Text('${link['turma']}'),
                                      trailing: Wrap(
                                        children: [
                                          IconButton(
                                            tooltip: 'Editar aluno',
                                            icon: const Icon(
                                              Icons.edit_outlined,
                                            ),
                                            onPressed: () async {
                                              final form = await _formDialog(
                                                'Editar aluno',
                                                [('student', 'Nome do aluno')],
                                                initial: {
                                                  'student': '${link['aluno']}',
                                                },
                                              );
                                              final name =
                                                  form?['student']?.trim();
                                              if (name == null ||
                                                  name.isEmpty ||
                                                  !mounted) {
                                                return;
                                              }
                                              try {
                                                await _adminUserService
                                                    .editStudent(
                                                      widget.user,
                                                      id,
                                                      (link['turmaId'] as num)
                                                          .toInt(),
                                                      (link['id'] as num)
                                                          .toInt(),
                                                      name,
                                                    );
                                                await reload();
                                              } catch (error) {
                                                if (mounted) {
                                                  _notice(error.toString());
                                                }
                                              }
                                            },
                                          ),
                                          IconButton(
                                            tooltip: 'Remover vínculo do aluno',
                                            icon: const Icon(Icons.link_off),
                                            onPressed: () async {
                                              if (await _removeGuardianLink(
                                                id,
                                                (link['turmaId'] as num)
                                                    .toInt(),
                                                '${link['aluno']}',
                                                linkId:
                                                    (link['id'] as num).toInt(),
                                              )) {
                                                if (roomId != null &&
                                                    links.length == 1 &&
                                                    dialogContext.mounted) {
                                                  Navigator.pop(dialogContext);
                                                }
                                                await reload();
                                              }
                                            },
                                          ),
                                        ],
                                      ),
                                    ),
                                  for (final room in rooms.where(
                                    (room) =>
                                        !links.any(
                                          (link) =>
                                              link['turmaId'] == room['id'],
                                        ),
                                  ))
                                    ListTile(
                                      contentPadding: EdgeInsets.zero,
                                      title: Text('${room['nome']}'),
                                      subtitle: const Text(
                                        'Aluno não informado',
                                      ),
                                      trailing: IconButton(
                                        tooltip: 'Desvincular da turma',
                                        icon: const Icon(Icons.link_off),
                                        onPressed: () async {
                                          if (await _removeGuardianLink(
                                            id,
                                            (room['id'] as num).toInt(),
                                            '${room['nome']}',
                                          )) {
                                            if (roomId != null &&
                                                dialogContext.mounted) {
                                              Navigator.pop(dialogContext);
                                            }
                                            await reload();
                                          }
                                        },
                                      ),
                                    ),
                                ],
                              ),
                    ),
                    actions: [
                      if (data != null) ...[
                        TextButton(
                          onPressed: () async {
                            if (await _editAccount(
                              id,
                              '${data['nome']}',
                              '${data['email']}',
                              guardian: true,
                            )) {
                              await reload();
                            }
                          },
                          child: const Text('Editar responsável'),
                        ),
                        if (_canManageClasses)
                          TextButton(
                            onPressed: () async {
                              if (await _deleteAccount(id, '${data['nome']}')) {
                                if (dialogContext.mounted) {
                                  Navigator.pop(dialogContext);
                                }
                                if (mounted) await _loadGuardians();
                              }
                            },
                            child: const Text('Excluir conta'),
                          ),
                      ],
                      TextButton(
                        onPressed: () => Navigator.pop(dialogContext),
                        child: const Text('Fechar'),
                      ),
                    ],
                  );
                },
              );
            },
          ),
    );
  }

  Future<bool> _removeGuardianLink(
    int guardianId,
    int roomId,
    String name, {
    int? linkId,
  }) async {
    if (!await _confirm('Remover vínculo', 'Remover o vínculo de $name?') ||
        !mounted) {
      return false;
    }
    try {
      await _adminUserService.removeGuardianLink(
        widget.user,
        guardianId,
        roomId,
        linkId: linkId,
      );
      return true;
    } catch (error) {
      if (mounted) _notice(error.toString());
      return false;
    }
  }

  Future<void> _createGuardian({int? fixedRoomId}) =>
      _once('guardian', () => _guardianForm(fixedRoomId: fixedRoomId));

  Future<void> _guardianForm({int? fixedRoomId}) async {
    final admin = widget.user.profile == 'ADMIN';
    final linked = !admin || fixedRoomId != null;
    if (!admin && _planClasses.isEmpty) {
      _notice(
        'É necessário ter uma turma vinculada para cadastrar responsáveis.',
      );
      return;
    }
    final d = await _formDialog('Cadastrar responsável', [
      ('name', 'Nome completo'),
      ('email', 'E-mail de acesso'),
      ('password', 'Senha inicial'),
      if (linked) ('student', 'Nome do aluno'),
    ], selectRoom: linked && fixedRoomId == null);
    if (d == null ||
        (d['name'] ?? '').trim().isEmpty ||
        AuthService.validateEmail(d['email']) != null ||
        !_validInitialPassword(d['password'] ?? '')) {
      if (d != null) {
        _notice(
          'Preencha nome, e-mail válido e uma senha que atenda aos critérios.',
        );
      }
      return;
    }
    if (!mounted) return;
    final roomId = fixedRoomId ?? int.tryParse(d['roomId'] ?? '');
    if (linked && (roomId == null || (d['student'] ?? '').isEmpty)) {
      _notice('Selecione uma turma e informe o nome do aluno.');
      return;
    }
    try {
      if (!linked) {
        await _adminUserService.createAccount(
          admin: widget.user,
          name: d['name']!,
          email: d['email']!,
          password: d['password']!,
          profile: 'RESPONSAVEL',
        );
      } else {
        await _adminUserService.createLinkedGuardian(
          widget.user,
          name: d['name']!,
          email: d['email']!,
          password: d['password']!,
          roomId: roomId!,
          student: d['student']!,
        );
      }
      if (!mounted) return;
      await Future.wait([_loadGuardians(), if (linked) _loadPlans()]);
      if (!mounted) return;
      _notice(
        linked
            ? 'Responsável cadastrado e vinculado à turma.'
            : 'Responsável cadastrado. Selecione-o na lista para vincular a uma turma e informar o aluno.',
      );
    } catch (error) {
      if (mounted) {
        _notice(
          'Não foi possível cadastrar o responsável. ${userMessage(error)}',
        );
      }
    }
  }

  Future<void> _linkGuardian(
    Map<String, String> guardian, {
    int? fixedRoomId,
  }) => _once(
    'guardian-link',
    () => _linkGuardianForm(guardian, fixedRoomId: fixedRoomId),
  );

  Future<void> _linkGuardianForm(
    Map<String, String> guardian, {
    int? fixedRoomId,
  }) async {
    final guardianId = int.tryParse(guardian['id'] ?? '');
    if (guardianId == null || _planClasses.isEmpty) {
      _notice('Cadastre o responsável e uma turma antes de criar o vínculo.');
      return;
    }
    final studentController = TextEditingController();
    int? roomId = fixedRoomId;
    final accepted = await showDialog<bool>(
      context: context,
      builder:
          (context) => StatefulBuilder(
            builder:
                (context, refresh) => AlertDialog(
                  title: Text('Vincular ${guardian['name']}'),
                  scrollable: true,
                  content: SizedBox(
                    width: AppDialog.compact,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (fixedRoomId == null)
                          DropdownButtonFormField<int>(
                            isExpanded: true,
                            decoration: const InputDecoration(
                              labelText: 'Turma cadastrada',
                            ),
                            items:
                                _planClasses
                                    .map(
                                      (room) => DropdownMenuItem(
                                        value: (room['id'] as num).toInt(),
                                        child: Text('${room['nome']}'),
                                      ),
                                    )
                                    .toList(),
                            onChanged: (value) => refresh(() => roomId = value),
                          ),
                        const SizedBox(height: AppSpace.md),
                        TextField(
                          controller: studentController,
                          decoration: const InputDecoration(
                            labelText: 'Nome do aluno',
                          ),
                        ),
                      ],
                    ),
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(context, false),
                      child: const Text('Cancelar'),
                    ),
                    FilledButton(
                      onPressed: () => Navigator.pop(context, true),
                      child: const Text('Vincular'),
                    ),
                  ],
                ),
          ),
    );
    if (accepted != true) {
      studentController.dispose();
      return;
    }
    if (roomId == null || studentController.text.trim().isEmpty) {
      studentController.dispose();
      _notice('Selecione uma turma e informe o nome do aluno.');
      return;
    }
    try {
      await _adminUserService.linkGuardianToClass(
        admin: widget.user,
        guardianId: guardianId,
        classId: roomId!,
        studentName: studentController.text.trim(),
      );
      await Future.wait([_loadGuardians(), _loadPlans()]);
      if (!mounted) return;
      _notice(
        'Vínculo salvo. A lista agora mostra as turmas associadas ao responsável.',
      );
    } catch (error) {
      _notice('Não foi possível vincular. ${userMessage(error)}');
    }
    studentController.dispose();
  }
}
