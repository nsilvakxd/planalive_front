part of '../home_page.dart';

extension _ClassesPart on _HomePageState {
  Widget _classesPage() => ListView(
    padding: EdgeInsets.zero,
    children: [
      _pageHeading(
        'Estrutura de Turmas',
        'Gerencie as salas de aula, docentes titulares, auxiliares e substitutos.',
        _canManageClasses ? 'Cadastrar turma' : null,
        _canManageClasses ? Icons.add : null,
        _canManageClasses ? _createClass : null,
      ),
      const SizedBox(height: 22),
      LayoutBuilder(
        builder: (context, c) {
          if (_loadingPlans) {
            return const LoadingState('Carregando turmas…');
          }
          if (_planError != null) {
            return Text(
              'Não foi possível carregar as turmas. ${userMessage(_planError!)}',
            );
          }
          if (_classes.isEmpty) {
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 48),
              child: Center(
                child: Text(
                  _canManageClasses
                      ? 'Nenhuma turma cadastrada. Use Cadastrar turma para começar.'
                      : 'Você ainda não está vinculado(a) a nenhuma turma. Peça à administração da escola para associar sua conta a uma turma.',
                  textAlign: TextAlign.center,
                ),
              ),
            );
          }
          final cols =
              c.maxWidth >= 850
                  ? 3
                  : c.maxWidth >= 560
                  ? 2
                  : 1;
          return GridView.count(
            crossAxisCount: cols,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            crossAxisSpacing: 18,
            mainAxisSpacing: 18,
            mainAxisExtent: 284,
            children: _classes.map(_classCard).toList(),
          );
        },
      ),
    ],
  );

  Widget _classCard(Map<String, String> cls) => Container(
    padding: const EdgeInsets.all(20),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(24),
      border: Border.all(color: const Color(0xFFF3F4F6)),
      boxShadow: const [
        BoxShadow(
          color: Color(0x08000000),
          blurRadius: 12,
          offset: Offset(0, 3),
        ),
      ],
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              width: 43,
              height: 43,
              decoration: BoxDecoration(
                color: const Color(0xFFEEF2FF),
                borderRadius: BorderRadius.circular(14),
              ),
              child: const Icon(
                Icons.school_outlined,
                color: Color(0xFF4F46E5),
              ),
            ),
            const SizedBox(width: AppSpace.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    cls['name']!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: AppFont.body,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF111827),
                    ),
                  ),
                  Text(
                    (cls['school'] ?? '').isEmpty
                        ? 'Unidade escolar não informada'
                        : cls['school']!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: AppFont.micro,
                      color: AppColors.subtle,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 18),
        const Divider(height: 1),
        const SizedBox(height: 14),
        const Text(
          'DOCENTE TITULAR',
          style: TextStyle(
            fontSize: AppFont.micro,
            fontWeight: FontWeight.w900,
            letterSpacing: 1,
            color: AppColors.subtle,
          ),
        ),
        const SizedBox(height: AppSpace.sm),
        Row(
          children: [
            const CircleAvatar(
              radius: 14,
              backgroundColor: Color(0xFFE0E7FF),
              child: Icon(Icons.person, size: 15, color: Color(0xFF4F46E5)),
            ),
            const SizedBox(width: AppSpace.sm),
            Text(
              cls['teacher']!,
              style: const TextStyle(
                fontSize: AppFont.micro,
                fontWeight: FontWeight.w700,
                color: Color(0xFF374151),
              ),
            ),
          ],
        ),
        if ((cls['substitute'] ?? '').isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: AppSpace.md),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0xFFFAF5FF),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                'SUBSTITUTO ATIVO · ${cls['substitute']}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: AppFont.micro,
                  color: Color(0xFF7E22CE),
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ),
        const Spacer(),
        Row(
          children: [
            Expanded(
              child: Text(
                _classLifecycleLabels[cls['lifecycleStatus']] ?? 'Não definido',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF374151),
                ),
              ),
            ),
            if (_canManageClasses || cls['titularId'] == '${widget.user.id}')
              IconButton(
                tooltip: 'Gerenciar equipe',
                icon: const Icon(Icons.group_add_outlined),
                onPressed:
                    () => _manageReaders({
                      'id': int.parse(cls['id']!),
                      'nome': cls['name'],
                    }),
              ),
            TextButton.icon(
              onPressed: () => _openClass(cls),
              icon: const Icon(Icons.groups_outlined),
              label: const Text('Ver turma'),
            ),
          ],
        ),
      ],
    ),
  );

  Future<void> _createClass({Map<String, String>? existing}) =>
      _once('class', () => _classForm(existing: existing));

  Future<void> _classForm({Map<String, String>? existing}) async {
    if (widget.user.profile != 'ADMIN') return;
    var name = existing?['name'] ?? '';
    var school = existing?['school'] ?? '';
    var lifecycleStatus = existing?['lifecycleStatus'];
    if (!_classLifecycleLabels.containsKey(lifecycleStatus)) {
      lifecycleStatus = null;
    }
    final year = DateTime.now().year;
    var start = DateTime.tryParse(existing?['start'] ?? '') ?? DateTime(year);
    var end =
        DateTime.tryParse(existing?['end'] ?? '') ?? DateTime(year, 12, 31);
    int? titularId = int.tryParse(existing?['titularId'] ?? '');
    Future<DateTime?> pickDate(BuildContext context, DateTime selected) =>
        showDatePicker(
          context: context,
          initialDate: selected,
          firstDate: DateTime(1900),
          lastDate: DateTime(2100, 12, 31),
        );
    final result = await showDialog<bool>(
      context: context,
      builder:
          (dialogContext) => StatefulBuilder(
            builder:
                (dialogContext, refresh) => AlertDialog(
                  title: Text(
                    existing == null ? 'Cadastrar turma' : 'Editar turma',
                  ),
                  content: SizedBox(
                    width: AppDialog.compact,
                    child: SingleChildScrollView(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          TextFormField(
                            initialValue: name,
                            onChanged: (value) => name = value,
                            decoration: const InputDecoration(
                              labelText: 'Nome da turma',
                            ),
                          ),
                          TextFormField(
                            initialValue: school,
                            onChanged: (value) => school = value,
                            decoration: const InputDecoration(
                              labelText: 'Unidade escolar',
                            ),
                          ),
                          ListTile(
                            title: const Text('Início do período letivo'),
                            subtitle: Text(
                              MaterialLocalizations.of(
                                dialogContext,
                              ).formatCompactDate(start),
                            ),
                            trailing: const Icon(Icons.calendar_today_outlined),
                            onTap: () async {
                              final date = await pickDate(dialogContext, start);
                              if (date != null && dialogContext.mounted) {
                                refresh(() => start = date);
                              }
                            },
                          ),
                          ListTile(
                            title: const Text('Fim do período letivo'),
                            subtitle: Text(
                              MaterialLocalizations.of(
                                dialogContext,
                              ).formatCompactDate(end),
                            ),
                            trailing: const Icon(Icons.calendar_today_outlined),
                            onTap: () async {
                              final date = await pickDate(dialogContext, end);
                              if (date != null && dialogContext.mounted) {
                                refresh(() => end = date);
                              }
                            },
                          ),
                          const SizedBox(height: AppSpace.md),
                          DropdownButtonFormField<String>(
                            initialValue: lifecycleStatus,
                            isExpanded: true,
                            decoration: const InputDecoration(
                              labelText: 'Status do ciclo de vida',
                              hintText: 'Definido pelo período letivo',
                            ),
                            items: [
                              for (final status
                                  in _classLifecycleLabels.entries)
                                DropdownMenuItem(
                                  value: status.key,
                                  child: Text(status.value),
                                ),
                            ],
                            onChanged: (value) => lifecycleStatus = value,
                          ),
                          const SizedBox(height: AppSpace.md),
                          DropdownButtonFormField<int>(
                            initialValue: titularId,
                            decoration: const InputDecoration(
                              labelText: 'Docente titular cadastrado',
                            ),
                            items:
                                _teachers
                                    .where((t) => t['type'] == 'Titular')
                                    .map(
                                      (t) => DropdownMenuItem(
                                        value: int.tryParse(t['id'] ?? ''),
                                        child: Text(t['name'] ?? ''),
                                      ),
                                    )
                                    .where((item) => item.value != null)
                                    .toList(),
                            onChanged:
                                (value) => refresh(() => titularId = value),
                          ),
                        ],
                      ),
                    ),
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(dialogContext, false),
                      child: const Text('Cancelar'),
                    ),
                    FilledButton(
                      onPressed: () => Navigator.pop(dialogContext, true),
                      child: const Text('Salvar turma'),
                    ),
                  ],
                ),
          ),
    );
    final className = name.trim();
    final schoolName = school.trim();
    if (!mounted || result != true) return;
    if (className.isEmpty || titularId == null || end.isBefore(start)) {
      _notice('Informe o nome, o período letivo válido e o docente titular.');
      return;
    }
    try {
      await _adminUserService.createClass(
        admin: widget.user,
        name: className,
        school: schoolName,
        titularId: titularId!,
        start: start,
        end: end,
        lifecycleStatus: lifecycleStatus,
        roomId: int.tryParse(existing?['id'] ?? ''),
      );
      await _loadPlans();
      if (mounted) _notice('Turma salva.');
    } catch (error) {
      if (mounted) {
        _notice('Não foi possível salvar a turma. ${userMessage(error)}');
      }
    }
  }

  Future<void> _pickGuardianForClass(int roomId) async {
    try {
      final rows = await _adminUserService.listGuardians(widget.user);
      if (!mounted) return;
      if (rows.isEmpty) {
        _notice('Nenhum responsável disponível para vincular.');
        return;
      }
      final selected = await showDialog<Map<String, dynamic>>(
        context: context,
        builder:
            (context) => SimpleDialog(
              title: const Text('Vincular responsável existente'),
              constraints: const BoxConstraints(minWidth: AppDialog.compact),
              children: [
                for (final row in rows)
                  SimpleDialogOption(
                    onPressed: () => Navigator.pop(context, row),
                    child: Text('${row['nome']} · ${row['email']}'),
                  ),
              ],
            ),
      );
      if (mounted && selected != null) {
        await _linkGuardian({
          'id': '${selected['id']}',
          'name': '${selected['nome']}',
        }, fixedRoomId: roomId);
      }
    } catch (error) {
      if (mounted) _notice(error.toString());
    }
  }

  Future<void> _openClass(Map<String, String> room) async {
    final id = int.parse(room['id']!);
    var roster = _adminUserService.classGuardians(widget.user, id);
    await showDialog<void>(
      context: context,
      builder:
          (dialogContext) => StatefulBuilder(
            builder: (context, refresh) {
              void reload() {
                if (dialogContext.mounted) {
                  refresh(
                    () =>
                        roster = _adminUserService.classGuardians(
                          widget.user,
                          id,
                        ),
                  );
                }
              }

              return AlertDialog(
                title: Text(room['name']!),
                content: SizedBox(
                  width: AppDialog.regular,
                  height: 382,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text('${room['school']} · Titular: ${room['teacher']}'),
                      Text('Período letivo: ${room['period']}'),
                      Text(
                        'Status: ${_classLifecycleLabels[room['lifecycleStatus']] ?? 'Não definido'}',
                      ),
                      const SizedBox(height: AppSpace.md),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          FilledButton.tonal(
                            onPressed: () async {
                              await _createGuardian(fixedRoomId: id);
                              reload();
                            },
                            child: const Text('Cadastrar responsável'),
                          ),
                          OutlinedButton(
                            onPressed: () async {
                              await _pickGuardianForClass(id);
                              reload();
                            },
                            child: const Text('Vincular responsável'),
                          ),
                        ],
                      ),
                      const SizedBox(height: AppSpace.md),
                      Expanded(
                        child: FutureBuilder<List<Map<String, dynamic>>>(
                          future: roster,
                          builder: (context, snapshot) {
                            if (snapshot.connectionState !=
                                ConnectionState.done) {
                              return const LoadingState(
                                'Carregando responsáveis da turma…',
                              );
                            }
                            if (snapshot.hasError) {
                              return Text(
                                'Não foi possível carregar. ${userMessage(snapshot.error!)}',
                              );
                            }
                            final rows = snapshot.data!;
                            if (rows.isEmpty) {
                              return const Text(
                                'Nenhum responsável vinculado a esta turma.',
                              );
                            }
                            return ListView(
                              children: [
                                for (final row in rows)
                                  ListTile(
                                    contentPadding: EdgeInsets.zero,
                                    title: Text('${row['nome']}'),
                                    subtitle: Text(_studentNames(row)),
                                    trailing: const Icon(Icons.chevron_right),
                                    onTap: () async {
                                      await _openGuardian(
                                        (row['id'] as num).toInt(),
                                        roomId: id,
                                      );
                                      reload();
                                    },
                                  ),
                              ],
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                ),
                actions: [
                  if (_canManageClasses) ...[
                    TextButton(
                      onPressed: () {
                        Navigator.pop(dialogContext);
                        _createClass(existing: room);
                      },
                      child: const Text('Editar turma'),
                    ),
                    TextButton(
                      onPressed: () async {
                        if (!await _confirm(
                              'Excluir turma',
                              'Excluir ${room['name']}?',
                            ) ||
                            !dialogContext.mounted) {
                          return;
                        }
                        try {
                          await _adminUserService.deleteClass(widget.user, id);
                          if (dialogContext.mounted) {
                            Navigator.pop(dialogContext);
                          }
                          if (mounted) await _loadPlans();
                        } catch (error) {
                          if (mounted) _notice(error.toString());
                        }
                      },
                      child: const Text('Excluir turma'),
                    ),
                  ],
                  TextButton(
                    onPressed: () => Navigator.pop(dialogContext),
                    child: const Text('Fechar'),
                  ),
                ],
              );
            },
          ),
    );
  }
}
