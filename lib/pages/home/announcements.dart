part of '../home_page.dart';

extension _AnnouncementsPart on _HomePageState {
  /// Confirmação explícita: só o clique do destinatário conta como leitura para quem publicou.
  Future<void> _confirmAnnouncement(Map<String, String> a) => _once(
    'confirm-${a['id']}',
    () async {
      try {
        await _lessonPlanService.markAnnouncementsRead(widget.user, [
          int.parse(a['id']!),
        ]);
      } catch (error) {
        _notice('Não foi possível confirmar a leitura. ${userMessage(error)}');
        return;
      }
      if (!mounted) return;
      _refresh(() => a['read'] = 'true');
      unawaited(_refreshInbox());
    },
  );

  void _replaceAnnouncements(Iterable<Map<String, dynamic>> rows) {
    _announcements
      ..clear()
      ..addAll(
        rows.map(
          (a) => {
            'id': '${a['id']}',
            'title': '${a['title'] ?? ''}',
            'body': '${a['body'] ?? ''}',
            'by': '${a['by'] ?? ''}',
            'when': _displayDate(a['when']),
            'whenRaw': '${a['when'] ?? ''}',
            'type': a['type'] == 'Geral' ? 'Geral (equipe)' : '${a['type']}',
            'targetClass': '${a['targetClass'] ?? ''}',
            'salaAulaId': '${a['salaAulaId'] ?? ''}',
            'responsavelId': '${a['responsavelId'] ?? ''}',
            'podeEditar': '${!_family && a['podeEditar'] == true}',
            // lido nulo: o usuário não é destinatário (autor, administrador).
            'read': '${a['lido'] != false}',
            'recipient': '${a['lido'] != null}',
            'reads': '${a['leituras'] ?? ''}',
            'recipients': '${a['destinatarios'] ?? ''}',
          },
        ),
      );
  }

  Future<void> _loadAnnouncements({bool silent = false}) async {
    if (_family) return _loadPlans();
    if (!mounted || _loadingAnnouncements) return;
    _refresh(() => _loadingAnnouncements = true);
    try {
      final rows = await _lessonPlanService.listAnnouncements(widget.user);
      if (!mounted) return;
      _refresh(() => _replaceAnnouncements(rows));
    } catch (error) {
      if (mounted && !silent) {
        _notice(
          'Não foi possível carregar os comunicados. ${userMessage(error)}',
        );
      }
    } finally {
      if (mounted) _refresh(() => _loadingAnnouncements = false);
    }
  }

  /// Público do comunicado, como aparece nas etiquetas do painel e do mural.
  String _audienceLabel(Map<String, String> a) => switch (a['type']) {
    'Turma' => 'Turma ${a['targetClass']}'.trim(),
    'Responsável' => 'Individual',
    _ => 'Geral (equipe)',
  };

  String _announcementAge(Map<String, String> a) {
    final raw = DateTime.tryParse(a['whenRaw'] ?? '');
    return raw == null ? a['when'] ?? '' : relativeTime(raw);
  }

  Widget _announcementsPage() {
    final rows =
        _announcements
            .where(
              (a) =>
                  (!_family ||
                      _familyNoticeRoom == null ||
                      a['salaAulaId'] == '$_familyNoticeRoom') &&
                  '${a['title']} ${a['body']} ${a['by']}'
                      .toLowerCase()
                      .contains(_announcementSearch.toLowerCase()) &&
                  (_announcementFilter == 'Todos' ||
                      a['type'] == _announcementFilter),
            )
            .toList();
    return ListView(
      padding: EdgeInsets.zero,
      children: [
        _headingLayout(
          heading: _headingText(
            'Comunicados Escolares',
            _role == 'Responsável'
                ? 'Avisos da escola e das turmas dos seus dependentes.'
                : 'Mantenha as famílias e equipes informadas sobre avisos, reuniões e atividades pedagógicas.',
          ),
          actions: [
            IconButton(
              tooltip: 'Atualizar comunicados',
              onPressed: _loadingAnnouncements ? null : _loadAnnouncements,
              icon: const Icon(Icons.refresh),
            ),
            if (_role != 'Responsável')
              FilledButton.icon(
                onPressed: _newAnnouncement,
                icon: const Icon(Icons.add, size: 18),
                label: const Text('Novo comunicado'),
                style: _pageActionStyle(),
              ),
          ],
        ),
        if (_family) _familyRoomFilter(false),
        const SizedBox(height: 20),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: const Color(0xFFF3F4F6)),
          ),
          child: Column(
            children: [
              TextField(
                onChanged: (v) => _refresh(() => _announcementSearch = v),
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.search),
                  hintText: 'Buscar por título, conteúdo ou autor…',
                  border: InputBorder.none,
                ),
              ),
              Wrap(
                spacing: 8,
                children:
                    [
                          'Todos',
                          if (_family) 'Geral' else 'Geral (equipe)',
                          'Turma',
                          'Responsável',
                        ]
                        .map(
                          (f) => ChoiceChip(
                            label: Text(f),
                            selected: _announcementFilter == f,
                            onSelected:
                                (_) => _refresh(() => _announcementFilter = f),
                          ),
                        )
                        .toList(),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        if (_loadingAnnouncements) const LinearProgressIndicator(),
        if (_family && _planError != null)
          Text(_planError!)
        else if (!_loadingAnnouncements && rows.isEmpty)
          _announcementSearch.trim().isNotEmpty ||
                  _announcementFilter != 'Todos'
              ? const EmptyState(
                icon: Icons.search_off,
                title: 'Nenhum comunicado encontrado',
                message:
                    'Ajuste a pesquisa ou escolha outro filtro de público.',
              )
              : _family
              ? const EmptyState(
                icon: Icons.campaign_outlined,
                title: 'Nenhum comunicado por enquanto',
                message:
                    'Os avisos da escola e da turma do seu dependente aparecem aqui.',
              )
              : const EmptyState(
                icon: Icons.campaign_outlined,
                title: 'Nenhum comunicado publicado',
                message:
                    'Use Novo comunicado para avisar as famílias ou a equipe.',
              ),
        ...rows.map(
          (a) => Card(
            color: Colors.white,
            elevation: 0,
            margin: const EdgeInsets.only(bottom: AppSpace.md),
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      _status(a['type']!),
                      if (a['read'] == 'false')
                        Padding(
                          padding: const EdgeInsetsDirectional.only(start: 8),
                          child: _status('Novo'),
                        ),
                      const Spacer(),
                      Text(
                        _announcementAge(a),
                        style: const TextStyle(
                          fontSize: AppFont.micro,
                          color: AppColors.subtle,
                        ),
                      ),
                      if (a['podeEditar'] == 'true')
                        PopupMenuButton<String>(
                          onSelected: (v) {
                            if (v == 'Editar') _editAnnouncement(a);
                            if (v == 'Excluir') _deleteAnnouncement(a);
                          },
                          itemBuilder:
                              (_) =>
                                  ['Editar', 'Excluir']
                                      .map(
                                        (v) => PopupMenuItem(
                                          value: v,
                                          child: Text(v),
                                        ),
                                      )
                                      .toList(),
                        ),
                    ],
                  ),
                  if (a['salaAulaId']!.isNotEmpty)
                    Text(
                      a['targetClass']!,
                      style: const TextStyle(color: Color(0xFF4F46E5)),
                    ),
                  Text(
                    a['title']!,
                    style: const TextStyle(
                      fontSize: AppFont.subtitle,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    a['body']!,
                    style: const TextStyle(
                      fontSize: AppFont.caption,
                      height: 1.5,
                    ),
                  ),
                  const SizedBox(height: AppSpace.md),
                  Text(
                    a['by']!,
                    style: const TextStyle(
                      fontSize: AppFont.micro,
                      color: Color(0xFF6B7280),
                    ),
                  ),
                  if (a['recipients']!.isNotEmpty) _readReceipt(a),
                  if (a['recipient'] == 'true') _confirmation(a),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _confirmation(Map<String, String> a) => Padding(
    padding: const EdgeInsets.only(top: AppSpace.md),
    child:
        a['read'] == 'false'
            ? FilledButton.tonalIcon(
              onPressed: () => _confirmAnnouncement(a),
              icon: const Icon(Icons.done, size: 18),
              label: const Text('Confirmar leitura'),
            )
            : const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.done_all, size: 16, color: Color(0xFF15803D)),
                SizedBox(width: 6),
                Text(
                  'Leitura confirmada',
                  style: TextStyle(
                    fontSize: AppFont.caption,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF15803D),
                  ),
                ),
              ],
            ),
  );

  Widget _readReceipt(Map<String, String> a) {
    final reads = int.tryParse(a['reads']!) ?? 0;
    final total = int.tryParse(a['recipients']!) ?? 0;
    final label =
        total == 0
            ? 'Sem destinatários no momento'
            : reads == total
            ? 'Leitura confirmada por todos ($total)'
            : reads == 0
            ? 'Nenhuma leitura confirmada (0 de $total)'
            : 'Leitura confirmada por $reads de $total';
    return Padding(
      padding: const EdgeInsets.only(top: AppSpace.sm),
      child: TextButton.icon(
        style: TextButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: AppSpace.sm),
          visualDensity: VisualDensity.compact,
        ),
        onPressed: total == 0 ? null : () => _showReads(a),
        icon: Icon(
          reads == total && total > 0
              ? Icons.done_all
              : reads == 0
              ? Icons.schedule
              : Icons.done,
          size: 16,
        ),
        label: Text(label, style: const TextStyle(fontSize: AppFont.caption)),
      ),
    );
  }

  Future<void> _showReads(
    Map<String, String> a,
  ) => _once('reads-${a['id']}', () async {
    final List<Map<String, dynamic>> people;
    try {
      people = await _lessonPlanService.announcementReads(
        widget.user,
        int.parse(a['id']!),
      );
    } catch (error) {
      _notice('Não foi possível carregar as leituras. ${userMessage(error)}');
      return;
    }
    if (!mounted) return;
    final pending = people.where((p) => p['lidoEm'] == null).length;
    await showDialog<void>(
      context: context,
      builder:
          (dialogContext) => AlertDialog(
            title: Text('Leituras · ${a['title']}'),
            content: SizedBox(
              width: AppDialog.compact,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    pending == 0
                        ? 'Todos os destinatários confirmaram a leitura.'
                        : pending == 1
                        ? '1 destinatário ainda não confirmou a leitura.'
                        : '$pending destinatários ainda não confirmaram a leitura.',
                    style: const TextStyle(color: _muted),
                  ),
                  const SizedBox(height: AppSpace.sm),
                  Flexible(
                    child: ListView(
                      shrinkWrap: true,
                      children: [
                        for (final p in people)
                          ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            leading: Icon(
                              p['lidoEm'] == null
                                  ? Icons.schedule
                                  : Icons.done_all,
                              color:
                                  p['lidoEm'] == null
                                      ? const Color(0xFFB45309)
                                      : const Color(0xFF15803D),
                            ),
                            title: Text('${p['nome']}'),
                            subtitle: Text(
                              p['lidoEm'] == null
                                  ? 'Ainda não confirmou'
                                  : 'Confirmou em ${_displayDateTime('${p['lidoEm']}')}',
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: const Text('Fechar'),
              ),
            ],
          ),
    );
  });

  Future<void> _newAnnouncement() => _saveAnnouncement();

  Future<void> _editAnnouncement(Map<String, String> a) => _saveAnnouncement(a);

  Future<void> _saveAnnouncement([Map<String, String>? existing]) =>
      _once('announcement', () => _announcementForm(existing));

  Future<void> _announcementForm(Map<String, String>? existing) async {
    var title = existing?['title'] ?? '';
    var body = existing?['body'] ?? '';
    var roomId = int.tryParse(existing?['salaAulaId'] ?? '') ?? 0;
    int? guardianId =
        existing == null
            ? null
            : int.tryParse(existing['responsavelId'] ?? '') ?? 0;
    Future<List<Map<String, dynamic>>>? recipients;
    if (roomId != 0) {
      recipients = _lessonPlanService.listAnnouncementRecipients(
        widget.user,
        roomId,
      );
    }
    final form = GlobalKey<FormState>();
    final draft = await showDialog<
      ({String title, String body, int? classId, int? guardianId})
    >(
      context: context,
      builder:
          (dialogContext) => StatefulBuilder(
            builder:
                (context, refresh) => AlertDialog(
                  title: Text(
                    existing == null ? 'Novo comunicado' : 'Editar comunicado',
                  ),
                  content: Form(
                    key: form,
                    child: SizedBox(
                      width: AppDialog.compact,
                      child: SingleChildScrollView(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            TextFormField(
                              initialValue: title,
                              onChanged: (value) => title = value,
                              decoration: const InputDecoration(
                                labelText: 'Título',
                              ),
                              validator:
                                  (text) =>
                                      text!.trim().isEmpty
                                          ? 'Informe o título.'
                                          : null,
                            ),
                            TextFormField(
                              initialValue: body,
                              onChanged: (value) => body = value,
                              maxLines: 4,
                              decoration: const InputDecoration(
                                labelText: 'Conteúdo',
                              ),
                              validator:
                                  (text) =>
                                      text!.trim().isEmpty
                                          ? 'Informe o conteúdo.'
                                          : null,
                            ),
                            DropdownButtonFormField<int>(
                              initialValue:
                                  roomId == 0 ||
                                          _planClasses.any(
                                            (room) => room['id'] == roomId,
                                          )
                                      ? roomId
                                      : null,
                              validator:
                                  (value) =>
                                      value == null
                                          ? 'Selecione um destino disponível.'
                                          : null,
                              isExpanded: true,
                              decoration: const InputDecoration(
                                labelText: 'Destino (equipe ou turma)',
                                helperText:
                                    'Para avisar famílias, escolha uma turma.',
                                helperMaxLines: 2,
                              ),
                              items: [
                                const DropdownMenuItem(
                                  value: 0,
                                  child: Text('Geral (equipe)'),
                                ),
                                for (final room in _planClasses)
                                  DropdownMenuItem(
                                    value: (room['id'] as num).toInt(),
                                    child: Text('${room['nome']}'),
                                  ),
                              ],
                              onChanged:
                                  (value) => refresh(() {
                                    roomId = value!;
                                    guardianId = null;
                                    recipients =
                                        roomId == 0
                                            ? null
                                            : _lessonPlanService
                                                .listAnnouncementRecipients(
                                                  widget.user,
                                                  roomId,
                                                );
                                  }),
                            ),
                            if (recipients != null)
                              FutureBuilder<List<Map<String, dynamic>>>(
                                future: recipients,
                                builder: (context, snapshot) {
                                  final ready =
                                      snapshot.connectionState ==
                                          ConnectionState.done &&
                                      snapshot.hasData;
                                  final options =
                                      ready
                                          ? snapshot.data!
                                          : const <Map<String, dynamic>>[];
                                  final selected =
                                      guardianId == 0 ||
                                              options.any(
                                                (item) =>
                                                    item['id'] == guardianId,
                                              )
                                          ? guardianId
                                          : null;
                                  return DropdownButtonFormField<int>(
                                    key: ValueKey((roomId, ready)),
                                    initialValue: ready ? selected : null,
                                    isExpanded: true,
                                    decoration: InputDecoration(
                                      labelText: 'Destinatário',
                                      helperText:
                                          snapshot.hasError
                                              ? 'Não foi possível carregar os responsáveis. Selecione a turma novamente.'
                                              : !ready
                                              ? 'Carregando responsáveis…'
                                              : options.isEmpty
                                              ? 'Nenhum responsável vinculado a esta turma.'
                                              : null,
                                      helperMaxLines: 2,
                                    ),
                                    validator:
                                        (value) =>
                                            !ready || value == null
                                                ? 'Confirme para quem deseja enviar o comunicado.'
                                                : null,
                                    items: [
                                      const DropdownMenuItem(
                                        value: 0,
                                        child: Text(
                                          'Todos os responsáveis da turma',
                                        ),
                                      ),
                                      for (final item in options)
                                        DropdownMenuItem(
                                          value: (item['id'] as num).toInt(),
                                          child: Text('${item['nome']}'),
                                        ),
                                    ],
                                    onChanged:
                                        ready
                                            ? (value) => guardianId = value
                                            : null,
                                  );
                                },
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(dialogContext),
                      child: const Text('Cancelar'),
                    ),
                    FilledButton(
                      onPressed: () {
                        if (!form.currentState!.validate()) return;
                        Navigator.pop(dialogContext, (
                          title: title.trim(),
                          body: body.trim(),
                          classId: roomId == 0 ? null : roomId,
                          guardianId:
                              roomId == 0 || guardianId == 0
                                  ? null
                                  : guardianId,
                        ));
                      },
                      child: const Text('Salvar'),
                    ),
                  ],
                ),
          ),
    );
    if (draft == null || !mounted) return;
    try {
      if (existing == null) {
        await _lessonPlanService.createAnnouncement(
          widget.user,
          title: draft.title,
          body: draft.body,
          classId: draft.classId,
          guardianId: draft.guardianId,
        );
      } else {
        await _lessonPlanService.updateAnnouncement(
          widget.user,
          int.parse(existing['id']!),
          title: draft.title,
          body: draft.body,
          classId: draft.classId,
          guardianId: draft.guardianId,
        );
      }
      await _loadAnnouncements();
      if (mounted) _notice('Comunicado salvo.');
    } catch (error) {
      if (mounted) {
        _notice('Não foi possível salvar o comunicado. ${userMessage(error)}');
      }
    }
  }

  Future<void> _deleteAnnouncement(Map<String, String> announcement) =>
      _once('announcement-delete', () => _removeAnnouncement(announcement));

  Future<void> _removeAnnouncement(Map<String, String> announcement) async {
    final id = int.tryParse(announcement['id'] ?? '');
    if (id == null ||
        !await _confirm(
          'Excluir comunicado',
          'Deseja realmente excluir este comunicado?',
        )) {
      return;
    }
    try {
      await _lessonPlanService.deleteAnnouncement(widget.user, id);
      await _loadAnnouncements();
      if (mounted) _notice('Comunicado excluído.');
    } catch (error) {
      if (mounted) {
        _notice('Não foi possível excluir o comunicado. ${userMessage(error)}');
      }
    }
  }
}
