part of '../home_page.dart';

final _changeTime = DateFormat("dd/MM 'às' HH:mm");

extension _PlansPart on _HomePageState {
  Future<void> _exportPlanPdf(Map<String, dynamic> plan) async {
    try {
      await _lessonPlanPdfService.printOrSave(
        plan,
        loadImage: (id) => _lessonPlanService.loadImage(widget.user, id),
      );
    } catch (error) {
      if (mounted) {
        _notice('Não foi possível gerar o PDF. ${userMessage(error)}');
      }
    }
  }

  Future<void> _previewPlanPages(Map<String, dynamic> plan) async {
    final bytes = _lessonPlanPdfService.buildPdf(
      plan,
      loadImage: (id) => _lessonPlanService.loadImage(widget.user, id),
    );
    await showDialog<void>(
      context: context,
      builder:
          (context) => Dialog(
            insetPadding: const EdgeInsets.all(AppSpace.lg),
            clipBehavior: Clip.antiAlias,
            child: SizedBox(
              width: AppDialog.document,
              height: 850,
              child: Column(
                children: [
                  ListTile(
                    title: const Text('Páginas para impressão'),
                    trailing: IconButton(
                      tooltip: 'Fechar prévia',
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.close),
                    ),
                  ),
                  Expanded(
                    child: PdfPreview(
                      build: (_) => bytes,
                      initialPageFormat: const PdfPageFormat(595, 841),
                      canChangePageFormat: false,
                      canChangeOrientation: false,
                      canDebug: false,
                      useActions: false,
                    ),
                  ),
                ],
              ),
            ),
          ),
    );
  }

  Widget _plansPage() {
    final guardian = _role == 'Responsável';
    final visiblePlans =
        _plans
            .where(
              (p) =>
                  (!guardian || p['status'] == 'Publicado') &&
                  (_planStatusFilter == 'Todos' ||
                      p['status'] == _planStatusFilter) &&
                  (!guardian ||
                      _familyPlanRoom == null ||
                      p['salaAulaId'] == _familyPlanRoom) &&
                  "${p['title']} ${guardian ? '' : (p['bncc'] as List? ?? []).join(' ')}"
                      .toLowerCase()
                      .contains(_planSearch.toLowerCase()),
            )
            .toList();
    return ListView(
      padding: EdgeInsets.zero,
      children: [
        _headingLayout(
          minInlineWidth: guardian ? 560 : 940,
          heading: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                guardian ? 'Planos publicados' : 'Planos de Aula',
                style: TextStyle(
                  fontSize: MediaQuery.sizeOf(context).width > 1050 ? 44 : 32,
                  fontWeight: FontWeight.w900,
                  letterSpacing: -1.5,
                  color: const Color(0xFF202124),
                ),
              ),
              const SizedBox(height: AppSpace.sm),
              Text(
                guardian
                    ? 'Planos compartilhados com sua família.'
                    : 'Crie, compartilhe com a equipe e publique os planejamentos das turmas.',
                style: const TextStyle(
                  fontSize: AppFont.body,
                  color: Color(0xFF6B7280),
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          actions: [
            if (widget.user.profile == 'DOCENTE_AUXILIAR')
              OutlinedButton.icon(
                onPressed: _importPortfolio,
                icon: const Icon(Icons.file_download_outlined, size: 18),
                label: const Text('Importar portfólio do titular'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: const Color(0xFF7E22CE),
                  minimumSize: const Size(0, 44),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
              ),
            if (widget.user.profile == 'ADMIN' ||
                (const {
                      'DOCENTE_TITULAR',
                      'DOCENTE_SUBSTITUTO',
                    }.contains(widget.user.profile) &&
                    _planClasses.any((r) => r['podePublicar'] == true)))
              OutlinedButton.icon(
                icon: const Icon(Icons.fact_check_outlined),
                label: const Text('Gerenciar BNCC'),
                onPressed: () async {
                  await Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder:
                          (_) => BnccPage(
                            user: widget.user,
                            rooms:
                                _planClasses
                                    .where(
                                      (r) =>
                                          widget.user.profile == 'ADMIN' ||
                                          r['podePublicar'] == true,
                                    )
                                    .toList(),
                          ),
                    ),
                  );
                  if (mounted) await _loadPlans();
                },
              ),
            if (!guardian)
              FilledButton.icon(
                onPressed: _newPlan,
                icon: const Icon(Icons.add, size: 18),
                label: const Text('Novo plano semanal'),
                style: _pageActionStyle(color: const Color(0xFF1A73E8)),
              ),
          ],
        ),
        if (guardian) _familyRoomFilter(true),
        const SizedBox(height: 28),
        Container(
          padding: const EdgeInsets.all(AppSpace.sm),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(25),
            border: Border.all(color: const Color(0xFFF3F4F6)),
            boxShadow: const [
              BoxShadow(color: Color(0x10000000), blurRadius: 15),
            ],
          ),
          child: Row(
            children: [
              const SizedBox(width: 15),
              const Icon(Icons.search, color: Color(0xFF1A73E8)),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  decoration: InputDecoration(
                    hintText:
                        guardian
                            ? 'Pesquisar planos pelo título'
                            : 'Pesquisar planos por título ou código BNCC',
                    border: InputBorder.none,
                    hintStyle: const TextStyle(
                      fontSize: AppFont.body,
                      color: Color(0xFF6B7280),
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  onChanged: (v) => _refresh(() => _planSearch = v),
                ),
              ),
              if (!guardian)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: AppSpace.md),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF9FAFB),
                    border: Border.all(color: const Color(0xFFE5E7EB)),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<String>(
                      value: _planStatusFilter,
                      icon: const Icon(Icons.filter_list, size: 18),
                      items: const [
                        DropdownMenuItem(value: 'Todos', child: Text('Todos')),
                        DropdownMenuItem(
                          value: 'Rascunho',
                          child: Text('Rascunhos'),
                        ),
                        DropdownMenuItem(
                          value: 'Publicado',
                          child: Text('Publicados'),
                        ),
                      ],
                      onChanged:
                          (value) => _refresh(
                            () => _planStatusFilter = value ?? 'Todos',
                          ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        if (_staffLibrary) ...[
          const SizedBox(height: AppSpace.xxl),
          Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: const Color(0xFFFAF5FF),
                  borderRadius: BorderRadius.circular(15),
                ),
                child: const Icon(
                  Icons.groups_outlined,
                  color: Color(0xFF9333EA),
                ),
              ),
              const SizedBox(width: AppSpace.md),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Planos Compartilhados',
                      style: TextStyle(
                        fontSize: AppFont.title,
                        fontWeight: FontWeight.w900,
                        color: Color(0xFF111827),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const Padding(
            padding: EdgeInsets.only(top: 11, bottom: 18),
            child: Divider(color: Color(0xFFD1D5DB), height: 1),
          ),
          _sharedLibrary(),
        ],
        const SizedBox(height: AppSpace.xxl),
        Row(
          children: [
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                color: const Color(0xFFE8F0FE),
                borderRadius: BorderRadius.circular(15),
              ),
              child: const Icon(
                Icons.menu_book_outlined,
                color: Color(0xFF1A73E8),
              ),
            ),
            const SizedBox(width: AppSpace.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    guardian
                        ? 'Planos publicados da turma'
                        : 'Meu Acervo Pessoal & Importações',
                    style: const TextStyle(
                      fontSize: AppFont.title,
                      fontWeight: FontWeight.w900,
                      color: Color(0xFF111827),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        const Padding(
          padding: EdgeInsets.only(top: 11, bottom: 18),
          child: Divider(color: Color(0xFFD1D5DB), height: 1),
        ),
        LayoutBuilder(
          builder: (context, c) {
            final columns =
                c.maxWidth >= 1050
                    ? 3
                    : c.maxWidth >= 650
                    ? 2
                    : 1;
            return GridView.count(
              crossAxisCount: columns,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              crossAxisSpacing: 20,
              mainAxisSpacing: 20,
              mainAxisExtent: columns == 1 ? 340 : 380,
              children:
                  visiblePlans.isEmpty
                      ? [
                        Container(
                          padding: const EdgeInsets.all(AppSpace.xxl),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(color: const Color(0xFFE5E7EB)),
                          ),
                          child:
                              _loadingPlans
                                  ? const LoadingState('Carregando planos…')
                                  : _planError != null
                                  ? Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        _planError!,
                                        textAlign: TextAlign.center,
                                        style: const TextStyle(
                                          color: Color(0xFFB91C1C),
                                        ),
                                      ),
                                      const SizedBox(height: AppSpace.md),
                                      OutlinedButton.icon(
                                        onPressed: _loadPlans,
                                        icon: const Icon(Icons.refresh),
                                        label: const Text('Tentar novamente'),
                                      ),
                                    ],
                                  )
                                  : _planSearch.trim().isNotEmpty ||
                                      _planStatusFilter != 'Todos'
                                  ? const EmptyState(
                                    dense: true,
                                    icon: Icons.search_off,
                                    title: 'Nenhum plano encontrado',
                                    message:
                                        'Ajuste a pesquisa ou o filtro de status para ver os demais planos.',
                                  )
                                  : guardian
                                  ? const EmptyState(
                                    dense: true,
                                    icon: Icons.menu_book_outlined,
                                    title: 'Ainda não há planos publicados',
                                    message:
                                        'Os planos aparecem aqui quando a escola os publica para a turma do seu dependente.',
                                  )
                                  : const EmptyState(
                                    dense: true,
                                    icon: Icons.note_add_outlined,
                                    title: 'Seu acervo ainda está vazio',
                                    message:
                                        'Use Novo plano semanal para criar o primeiro plano ou copie um plano compartilhado com a equipe.',
                                  ),
                        ),
                      ]
                      : visiblePlans.map(_planCard).toList(),
            );
          },
        ),
      ],
    );
  }

  Future<void> _refreshShared() async {
    if (!_staffLibrary) return;
    final request = ++_sharedRequest;
    List<Map<String, dynamic>> rows = [];
    var failed = false;
    try {
      rows = await _lessonPlanService.shared(widget.user);
    } catch (_) {
      failed = true;
    }
    if (!mounted || request != _sharedRequest) return;
    if (!failed) _lessonPlanService.refreshSharedImages(rows);
    final editor = _delegatedEditor;
    if (!failed &&
        editor != null &&
        editor.isActive &&
        !rows.any(
          (row) => row['id'] == _delegatedId && row['manage'] == true,
        )) {
      // O editor continua aberto, sem salvar no original, para não perder o texto.
      _delegatedRevoked?.call();
    }
    if (!failed) {
      // Planos próprios alterados por outros docentes chegam pelo acervo.
      for (final row in rows.where((row) => row['own'] == true)) {
        if (row['id'] == _editingPlanId || row['version'] == null) continue;
        final mine =
            _plans.where((plan) => plan['id'] == row['id']).firstOrNull;
        if (mine != null && mine['version'] != row['version']) {
          mine
            ..clear()
            ..addAll(row)
            ..remove('author')
            ..remove('own')
            ..remove('manage');
        }
      }
    }
    _refresh(() {
      _sharedError = failed;
      _shared
        ..clear()
        ..addAll(rows);
    });
    final route = _previewRoute;
    if (route != null && route.isActive && !_isShared(_previewId)) {
      route.navigator?.removeRoute(route);
    }
  }

  bool _isShared(Object? id) => _shared.any((item) => item['id'] == id);

  Future<void> _sharePlan(Map<String, dynamic> plan, bool enable) =>
      _once('share', () => _changeSharing(plan, enable));

  Future<void> _changeSharing(Map<String, dynamic> plan, bool enable) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder:
          (ctx) => AlertDialog(
            title: Text(
              enable ? 'Compartilhar com a equipe?' : 'Retirar do acervo?',
            ),
            content: Text(
              enable
                  ? "${plan['title']} · ${plan['class']}\n\nAuxiliares autorizados poderão editar e copiar planos do titular. Titular e substituto vigente poderão editar e publicar. A família só vê planos publicados."
                  : 'As cópias serão mantidas. Enquanto publicado, o plano do titular continuará disponível aos auxiliares autorizados e às famílias.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancelar'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: Text(enable ? 'Compartilhar' : 'Retirar'),
              ),
            ],
          ),
    );
    if (confirm != true || !mounted) return;
    try {
      await _lessonPlanService.share(widget.user, plan['id'], enable);
      if (mounted) await _refreshShared();
      if (mounted) {
        _notice(
          enable
              ? 'Plano compartilhado com a equipe.'
              : 'Compartilhamento retirado.',
        );
      }
    } catch (e) {
      if (mounted) {
        _notice(
          'Não foi possível alterar o compartilhamento. ${userMessage(e)}',
        );
      }
    }
  }

  Future<void> _manageReaders(Map<String, dynamic> room) async {
    final id = room['id'] as int;
    try {
      final readers = await _lessonPlanService.readers(widget.user, id);
      if (!mounted) return;
      var busy = false;
      String? error;
      await showDialog<void>(
        context: context,
        builder:
            (ctx) => StatefulBuilder(
              builder:
                  (dialog, refresh) => AlertDialog(
                    title: Text("Equipe · ${room['nome']}"),
                    content: SizedBox(
                      width: AppDialog.compact,
                      child: SingleChildScrollView(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Text(
                              'Auxiliares podem editar e copiar rascunhos compartilhados e planos publicados do titular. Substitutos podem editar e publicar durante a vigência. Para mudar de turma, desvincule o substituto da turma anterior.',
                            ),
                            if (readers.isEmpty)
                              const Text(
                                'Nenhum auxiliar ou substituto disponível.',
                              ),
                            if (error != null)
                              Text(
                                error!,
                                style: const TextStyle(color: Colors.red),
                              ),
                            for (final reader in readers)
                              if (reader['substituto'] == true)
                                ListTile(
                                  title: Text("Substituto · ${reader['nome']}"),
                                  subtitle: Text(
                                    reader['autorizado'] == true
                                        ? "${_displayDate(reader['inicio'])} a ${_displayDate(reader['fim'])}"
                                        : 'Disponível',
                                  ),
                                  trailing: Wrap(
                                    children: [
                                      for (final remove in [
                                        false,
                                        if (reader['autorizado'] == true) true,
                                      ])
                                        IconButton(
                                          tooltip:
                                              remove
                                                  ? 'Desvincular substituto'
                                                  : 'Vincular ou alterar vigência',
                                          icon: Icon(
                                            remove
                                                ? Icons.link_off
                                                : Icons.date_range,
                                          ),
                                          onPressed:
                                              busy
                                                  ? null
                                                  : () async {
                                                    final now = DateTime.now();
                                                    DateTimeRange? period;
                                                    if (!remove) {
                                                      period =
                                                          await showDateRangePicker(
                                                            context: dialog,
                                                            firstDate: DateTime(
                                                              now.year - 1,
                                                            ),
                                                            lastDate: DateTime(
                                                              now.year + 5,
                                                            ),
                                                            helpText:
                                                                'Vigência da substituição',
                                                            saveText:
                                                                'Vincular',
                                                          );
                                                      if (period == null) {
                                                        return;
                                                      }
                                                    } else if (await showDialog<
                                                          bool
                                                        >(
                                                          context: dialog,
                                                          builder:
                                                              (
                                                                c,
                                                              ) => AlertDialog(
                                                                title: Text(
                                                                  "Desvincular ${reader['nome']}?",
                                                                ),
                                                                content: const Text(
                                                                  'A sessão do substituto será encerrada.',
                                                                ),
                                                                actions: [
                                                                  TextButton(
                                                                    onPressed:
                                                                        () => Navigator.pop(
                                                                          c,
                                                                          false,
                                                                        ),
                                                                    child: const Text(
                                                                      'Cancelar',
                                                                    ),
                                                                  ),
                                                                  FilledButton(
                                                                    onPressed:
                                                                        () => Navigator.pop(
                                                                          c,
                                                                          true,
                                                                        ),
                                                                    child: const Text(
                                                                      'Desvincular',
                                                                    ),
                                                                  ),
                                                                ],
                                                              ),
                                                        ) !=
                                                        true) {
                                                      return;
                                                    }
                                                    if (!dialog.mounted) return;
                                                    refresh(() {
                                                      busy = true;
                                                      error = null;
                                                    });
                                                    try {
                                                      await _lessonPlanService
                                                          .substitute(
                                                            widget.user,
                                                            id,
                                                            reader['id'],
                                                            period,
                                                          );
                                                      reader['autorizado'] =
                                                          !remove;
                                                      reader['inicio'] = period
                                                          ?.start
                                                          .toIso8601String()
                                                          .substring(0, 10);
                                                      reader['fim'] = period
                                                          ?.end
                                                          .toIso8601String()
                                                          .substring(0, 10);
                                                    } catch (_) {
                                                      error =
                                                          'Não foi possível atualizar o vínculo. Confira a turma, a conta e as datas.';
                                                    } finally {
                                                      if (dialog.mounted) {
                                                        refresh(
                                                          () => busy = false,
                                                        );
                                                      }
                                                    }
                                                  },
                                        ),
                                    ],
                                  ),
                                )
                              else
                                SwitchListTile(
                                  title: Text(reader['nome']),
                                  subtitle: Text(reader['email']),
                                  value: reader['autorizado'] == true,
                                  onChanged:
                                      busy
                                          ? null
                                          : (enabled) async {
                                            refresh(() {
                                              busy = true;
                                              error = null;
                                            });
                                            try {
                                              await _lessonPlanService.grant(
                                                widget.user,
                                                id,
                                                reader['id'],
                                                enabled,
                                              );
                                              reader['autorizado'] = enabled;
                                            } catch (e) {
                                              error =
                                                  'Operação recusada. Confira a conta e a turma.';
                                            } finally {
                                              if (dialog.mounted) {
                                                refresh(() => busy = false);
                                              }
                                            }
                                          },
                                ),
                          ],
                        ),
                      ),
                    ),
                    actions: [
                      TextButton(
                        onPressed: busy ? null : () => Navigator.pop(ctx),
                        child: const Text('Fechar'),
                      ),
                    ],
                  ),
            ),
      );
    } catch (e) {
      if (mounted) {
        _notice('Não foi possível consultar a equipe. ${userMessage(e)}');
      }
    }
  }

  Widget _sharedLibrary() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Wrap(
        spacing: 8,
        runSpacing: 6,
        children: [
          OutlinedButton.icon(
            onPressed: _refreshShared,
            icon: const Icon(Icons.refresh),
            label: const Text('Atualizar acervo'),
          ),
          for (final room in _planClasses.where(
            (r) => _canManageClasses || r['titularId'] == widget.user.id,
          ))
            OutlinedButton.icon(
              onPressed: () => _manageReaders(room),
              icon: const Icon(Icons.group_add_outlined),
              label: Text("Acessos · ${room['nome']}"),
            ),
        ],
      ),
      const SizedBox(height: AppSpace.md),
      if (_shared.isEmpty)
        Text(
          _sharedError
              ? 'Não foi possível atualizar o acervo. Tente novamente.'
              : 'Não há planos compartilhados',
        ),
      for (final item in _shared)
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item['title'],
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: AppFont.subtitle,
                  ),
                ),
                Text(
                  "${item['class']} · ${item['author']} · ${item['status']}",
                ),
                if (_lastChange(item) != null)
                  Text(
                    _lastChange(item)!,
                    style: const TextStyle(
                      fontSize: AppFont.caption,
                      color: Color(0xFF64748B),
                    ),
                  ),
                Wrap(
                  spacing: 8,
                  children: [
                    TextButton(
                      onPressed: () => _previewPlan(item),
                      child: const Text('Consultar'),
                    ),
                    TextButton(
                      onPressed: () => _duplicatePlan(item),
                      child: const Text('Copiar para meu acervo'),
                    ),
                    if (item['manage'] == true)
                      TextButton(
                        onPressed: () async {
                          await _refreshShared();
                          if (!mounted) return;
                          final current =
                              _shared
                                  .where(
                                    (p) =>
                                        p['id'] == item['id'] &&
                                        p['manage'] == true,
                                  )
                                  .firstOrNull;
                          if (current == null) {
                            _notice('Plano indisponível.');
                            return;
                          }
                          await _editPlan(current);
                          if (mounted) {
                            await Future.wait([_loadPlans(), _refreshShared()]);
                          }
                        },
                        child: const Text('Editar plano da turma'),
                      ),
                    if (item['own'] == true ||
                        widget.user.profile == 'DOCENTE_TITULAR')
                      TextButton(
                        onPressed: () => _sharePlan(item, false),
                        child: const Text('Retirar do acervo'),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
    ],
  );

  Widget _planCard(Map<String, dynamic> p) {
    final isPublished = p['status'] == 'Publicado';
    return InkWell(
      onTap: () => _role == 'Responsável' ? _previewPlan(p) : _editPlan(p),
      borderRadius: BorderRadius.circular(34),
      child: Container(
        padding: const EdgeInsets.all(22),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(34),
          border: Border(
            bottom: BorderSide(color: const Color(0xFF1A73E8), width: 5),
          ),
          boxShadow: const [
            BoxShadow(
              color: Color(0x08000000),
              blurRadius: 16,
              offset: Offset(0, 5),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: const Color(0xFFE8F0FE),
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: const Icon(
                    Icons.description_outlined,
                    color: Color(0xFF1A73E8),
                    size: 25,
                  ),
                ),
                const Spacer(),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    _status(
                      isPublished
                          ? 'Finalizado'
                          : p['bnccRevisao'] == true
                          ? 'Sob revisão'
                          : 'Elaboração',
                    ),
                    const SizedBox(height: 5),
                    const Text(
                      'ACERVO PESSOAL',
                      style: TextStyle(
                        fontSize: AppFont.micro,
                        color: Color(0xFF1A73E8),
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 22),
            Text(
              (p['title'] ?? '').toString().toUpperCase(),
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: AppFont.title,
                fontWeight: FontWeight.w900,
                height: 1.15,
                letterSpacing: -.4,
                color: Color(0xFF111827),
              ),
            ),
            const Spacer(),
            const Divider(color: Color(0xFFF3F4F6)),
            const SizedBox(height: AppSpace.md),
            Row(
              children: [
                const Icon(
                  Icons.calendar_today_outlined,
                  size: 14,
                  color: Color(0xFFBFDBFE),
                ),
                const SizedBox(width: 7),
                Expanded(
                  child: Text(
                    p['updatedBy'] != null && p['updatedBy'] != widget.user.name
                        ? _dotted([
                          p['class'],
                          'alterado por ${p['updatedBy']}',
                        ])
                        : _dotted([_displayDate(p['date']), p['class']]),
                    style: const TextStyle(
                      fontSize: AppFont.micro,
                      color: AppColors.subtle,
                      fontWeight: FontWeight.w800,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpace.md),
            Row(
              children: [
                const Spacer(),
                if (_staffLibrary &&
                    _planClasses.any(
                      (r) =>
                          r['id'] == p['salaAulaId'] &&
                          (_canManageClasses || r['podePublicar'] == true),
                    ))
                  IconButton(
                    tooltip:
                        _isShared(p['id'])
                            ? 'Retirar do acervo'
                            : 'Compartilhar com a equipe',
                    icon: Icon(
                      _isShared(p['id'])
                          ? Icons.group
                          : Icons.group_add_outlined,
                      size: 18,
                    ),
                    onPressed: () => _sharePlan(p, !_isShared(p['id'])),
                  ),
                if (_role != 'Responsável')
                  IconButton(
                    tooltip: 'Duplicar plano',
                    onPressed: () => _duplicatePlan(p),
                    icon: const Icon(
                      Icons.copy_outlined,
                      size: 18,
                      color: Color(0xFF9CA3AF),
                    ),
                  ),
                if (_role == 'Administrador' || _role == 'Docente Titular')
                  IconButton(
                    tooltip: 'Excluir plano',
                    onPressed: () => _deletePlan(p),
                    icon: const Icon(
                      Icons.delete_outline,
                      size: 18,
                      color: Color(0xFF9CA3AF),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _newPlan() async {
    final plan = <String, dynamic>{
      'title': '',
      'class': '',
      'salaAulaId': null,
      'subject': '',
      'theme': '',
      'teachers': '',
      'auxiliaries': '',
      'school': '',
      'planningPeriod': '',
      'date': '',
      'status': 'Rascunho',
      'objective': '',
      'methodology': '',
      'bncc': <String>[],
      'blocks': <Map<String, dynamic>>[
        {'type': 'heading', 'title': '', 'value': ''},
        {'type': 'text', 'value': ''},
      ],
    };
    await _editPlan(plan, isNew: true);
  }

  List<Map<String, dynamic>> _dailyRoutineTemplate(
    int seed, {
    String Function()? idGenerator,
  }) {
    const routine = [
      ('07:00', 'ACOLHIDA'),
      ('07:30', 'ORAÇÃO'),
      ('07:35', 'CAFÉ DA MANHÃ'),
      ('08:00', 'PARQUINHO / BRINQUEDOS / PASSEIO'),
      ('08:30', 'LANCHE / FRUTAS'),
      ('08:40', 'EXPLORAÇÃO DO MATERIAL DE SALA'),
      ('09:00', 'HIGIENIZAÇÃO / ESCOVAÇÃO'),
      ('10:00', 'ALMOÇO'),
      ('10:20', 'DESCANSO'),
      ('13:20', 'HIGIENIZAÇÃO E ORGANIZAÇÃO DA SALA'),
      ('13:30', 'LANCHE / FRUTAS'),
      ('14:00', 'HORA DA HISTÓRIA'),
      ('14:10', 'RODA DE CONVERSA'),
      ('14:30', 'ATIVIDADE DE REGISTRO'),
      ('15:00', 'MUSICALIZAÇÃO'),
      ('15:30', 'JANTAR'),
      ('16:00', 'HIGIENIZAÇÃO'),
      ('16:30', 'ORGANIZAÇÃO PARA SAÍDA'),
      ('', 'OBSERVAÇÕES'),
    ];
    return [
      for (var i = 0; i < routine.length; i++)
        {
          'id': idGenerator?.call() ?? 'block_${seed + i}',
          'type': 'schedule',
          'time': routine[i].$1,
          'title': routine[i].$2,
          'value': '',
        },
    ];
  }

  Future<void> _previewPlan(Map<String, dynamic> selected) async {
    if (_family) {
      await _loadPlans();
    } else {
      await _refreshShared();
    }
    if (!mounted || _previewRoute != null) return;
    final plan =
        (_family ? _plans : _shared)
            .where((p) => p['id'] == selected['id'])
            .firstOrNull;
    if (plan == null) {
      _notice(_planError ?? 'Este plano não está mais disponível.');
      return;
    }
    _previewId = plan['id'];
    final route = DialogRoute<void>(
      context: context,
      builder:
          (context) => AlertDialog(
            title: Text(plan['title']?.toString() ?? 'Plano de aula'),
            content: SizedBox(
              width: AppDialog.wide,
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Turma: ${plan['class'] ?? ''} · Componente: ${plan['subject'] ?? ''}',
                    ),
                    const SizedBox(height: AppSpace.md),
                    const Text(
                      'OBJETIVO',
                      style: TextStyle(fontWeight: FontWeight.w900),
                    ),
                    Text(plan['objective']?.toString() ?? ''),
                    if ((plan['methodology'] ?? '')
                        .toString()
                        .trim()
                        .isNotEmpty) ...[
                      const SizedBox(height: AppSpace.md),
                      const Text(
                        'METODOLOGIA',
                        style: TextStyle(fontWeight: FontWeight.w900),
                      ),
                      Text(plan['methodology']?.toString() ?? ''),
                    ],
                    ...(plan['blocks'] as List? ?? []).expand<Widget>((raw) {
                      final block = Map<String, dynamic>.from(raw as Map);
                      final type = block['type']?.toString() ?? 'text';
                      if (type == 'pagebreak') {
                        return [
                          const Padding(
                            padding: EdgeInsets.symmetric(
                              vertical: AppSpace.lg,
                            ),
                            child: Divider(thickness: 2),
                          ),
                        ];
                      }
                      if (type == 'grid' ||
                          type == 'container' ||
                          type == 'table') {
                        final rows = (block['rows'] as num?)?.toInt() ?? 1;
                        final cols = (block['cols'] as num?)?.toInt() ?? 1;
                        final items = List<String>.from(
                          (block['items'] as List?)?.map(
                                (item) => item.toString(),
                              ) ??
                              const [],
                        );
                        return [
                          Padding(
                            padding: const EdgeInsets.only(top: 14),
                            child: Column(
                              children: List.generate(
                                rows,
                                (row) => Padding(
                                  padding: const EdgeInsets.only(bottom: 6),
                                  child: Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: List.generate(cols, (col) {
                                      final index = row * cols + col;
                                      return Expanded(
                                        child: Container(
                                          constraints: const BoxConstraints(
                                            minHeight: 56,
                                          ),
                                          margin: EdgeInsets.only(
                                            left: col == 0 ? 0 : 6,
                                          ),
                                          padding: const EdgeInsets.all(
                                            AppSpace.sm,
                                          ),
                                          decoration: BoxDecoration(
                                            border: Border.all(
                                              color: const Color(0xFF9CA3AF),
                                            ),
                                          ),
                                          child: Text(
                                            index < items.length
                                                ? _plainRichText(items[index])
                                                : '',
                                          ),
                                        ),
                                      );
                                    }),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ];
                      }
                      final title = block['title']?.toString() ?? '';
                      final value = block['value']?.toString() ?? '';
                      final imageUrl = block['image']?.toString() ?? '';
                      return [
                        Padding(
                          padding: const EdgeInsets.only(top: 14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (block['time']?.toString().isNotEmpty == true)
                                Text(
                                  block['time'].toString(),
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              if (title.isNotEmpty)
                                Text(
                                  title,
                                  style: TextStyle(
                                    fontSize: type == 'heading' ? 18 : 14,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              if (block['mediaId'] != null ||
                                  imageUrl.isNotEmpty)
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: AppSpace.sm,
                                  ),
                                  child: PlanBlockImage(
                                    block: block,
                                    loadImage:
                                        (id) => _lessonPlanService.loadImage(
                                          widget.user,
                                          id,
                                        ),
                                  ),
                                ),
                              if (value.isNotEmpty) Text(_plainRichText(value)),
                            ],
                          ),
                        ),
                      ];
                    }),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Fechar'),
              ),
            ],
          ),
    );
    _previewRoute = route;
    try {
      await Navigator.of(context, rootNavigator: true).push(route);
    } finally {
      _previewRoute = null;
      _previewId = null;
    }
  }

  Future<void> _duplicatePlan(Map<String, dynamic> plan) =>
      _once('copy', () => _copyPlan(plan));

  Future<void> _copyPlan(Map<String, dynamic> plan) async {
    final rooms = _planClasses;
    int? roomId =
        rooms.any((r) => r['id'] == plan['salaAulaId'])
            ? plan['salaAulaId'] as int?
            : null;
    var period = plan['planningPeriod']?.toString() ?? '';
    final confirmed = await showDialog<bool>(
      context: context,
      builder:
          (dialog) => AlertDialog(
            title: const Text('Duplicar plano'),
            content: SizedBox(
              width: AppDialog.compact,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${plan['title']} (Cópia)',
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: AppSpace.md),
                    const Text(
                      'Somente você verá o rascunho. Os blocos e imagens serão reutilizados e a BNCC será conferida na turma escolhida.',
                    ),
                    const SizedBox(height: 20),
                    DropdownButtonFormField<int>(
                      initialValue: roomId ?? 0,
                      decoration: const InputDecoration(
                        labelText: 'Turma de destino',
                      ),
                      isExpanded: true,
                      items: [
                        const DropdownMenuItem(
                          value: 0,
                          child: Text('Sem turma por enquanto'),
                        ),
                        for (final room in rooms)
                          DropdownMenuItem(
                            value: room['id'] as int,
                            child: Text(
                              _dotted([room['nome'], room['unidadeEscolar']]),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                      onChanged: (value) => roomId = value == 0 ? null : value,
                    ),
                    const SizedBox(height: AppSpace.lg),
                    TextFormField(
                      initialValue: period,
                      maxLength: 255,
                      decoration: const InputDecoration(
                        labelText: 'Período da cópia',
                        helperText:
                            'As datas dentro dos blocos serão mantidas.',
                      ),
                      onChanged: (value) => period = value,
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialog, false),
                child: const Text('Cancelar'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(dialog, true),
                child: const Text('Criar rascunho'),
              ),
            ],
          ),
    );
    if (!mounted || confirmed != true) return;
    try {
      final persisted = await _lessonPlanService.duplicate(
        widget.user,
        plan['id'] as int,
        roomId,
        period.trim(),
      );
      if (!mounted) return;
      _refresh(() {
        _planStatusFilter = 'Todos';
        _plans.insert(0, persisted);
      });
      _notice(
        persisted['bnccRevisao'] == true
            ? 'Rascunho privado criado. Revise a BNCC antes de publicar.'
            : 'Cópia salva como rascunho privado.',
      );
    } catch (error) {
      if (mounted) {
        _notice('Não foi possível duplicar o plano. ${userMessage(error)}');
      }
    }
  }

  Future<void> _deletePlan(Map<String, dynamic> plan) =>
      _once('plan-delete', () => _removePlan(plan));

  Future<void> _removePlan(Map<String, dynamic> plan) async {
    final yes = await _confirm(
      'Excluir plano',
      'Deseja realmente excluir “${plan['title']}”?',
    );
    if (yes) {
      try {
        await _lessonPlanService.delete(
          widget.user,
          (plan['id'] as num).toInt(),
        );
        if (mounted) _refresh(() => _plans.remove(plan));
        if (mounted) _notice('Plano excluído.');
      } catch (error) {
        _notice('Não foi possível excluir o plano. ${userMessage(error)}');
      }
    }
  }

  Future<void> _importPortfolio() => _once('import', _importFromPortfolio);

  Future<void> _importFromPortfolio() async {
    await _refreshShared();
    if (!mounted) return;
    final available =
        _shared
            .where(
              (p) =>
                  p['own'] != true &&
                  (widget.user.profile != 'DOCENTE_AUXILIAR' ||
                      p['manage'] == true),
            )
            .toList();
    if (_sharedError || available.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            _sharedError
                ? 'Não foi possível atualizar o acervo. Tente novamente.'
                : 'Nenhum plano disponível para importar.',
          ),
        ),
      );
      return;
    }
    final pick = await showDialog<Map<String, dynamic>>(
      context: context,
      builder:
          (context) => SimpleDialog(
            title: const Text('Importar portfólio do titular'),
            children:
                available
                    .map(
                      (p) => SimpleDialogOption(
                        onPressed: () => Navigator.pop(context, p),
                        child: Text(
                          "${p['title']} · ${p['class']} · ${p['author']} · ${p['status']}",
                        ),
                      ),
                    )
                    .toList(),
          ),
    );
    if (pick != null && mounted) await _duplicatePlan(pick);
  }

  /// "Versão 4 · alterada por Fulana em 13/12 às 14:32", quando o servidor informa.
  String? _lastChange(Map<String, dynamic> plan) {
    final by = plan['updatedBy']?.toString();
    if (by == null || by.isEmpty) return null;
    final at = DateTime.tryParse(plan['updatedAt']?.toString() ?? '');
    final version = plan['version'];
    return '${version == null ? '' : 'Versão $version · '}alterada por '
        '${by == widget.user.name ? 'você' : by}'
        '${at == null ? '' : ' em ${_changeTime.format(at)}'}';
  }

  String _savedBy(PlanVersionConflict conflict) {
    final by = conflict.updatedBy;
    final who =
        by == null || by.isEmpty
            ? 'Outra pessoa'
            : by == widget.user.name
            ? 'Você, em outra janela,'
            : by;
    final at = conflict.updatedAt;
    return '$who salvou uma nova versão'
        '${at == null ? '' : ' em ${_changeTime.format(at)}'}';
  }

  Future<void> _previewVersion(int planId, int number) async {
    try {
      final version = await _lessonPlanService.version(
        widget.user,
        planId,
        number,
      );
      if (mounted) await _previewPlanPages(version);
    } catch (error) {
      if (mounted) {
        _notice('Não foi possível abrir a versão. ${userMessage(error)}');
      }
    }
  }

  /// Pergunta se a edição deve substituir a versão salva por outra pessoa.
  Future<bool?> _confirmOverwrite(
    BuildContext context,
    PlanVersionConflict conflict,
    int? planId,
  ) => showDialog<bool>(
    context: context,
    builder:
        (ctx) => AlertDialog(
          title: const Text('Plano alterado por outra pessoa'),
          content: SizedBox(
            width: AppDialog.compact,
            child: Text(
              '${_savedBy(conflict)}, depois que você abriu este plano.\n\n'
              'Se salvar agora, a sua versão passa a ser a atual. A versão substituída '
              'continua no histórico e pode ser restaurada.',
            ),
          ),
          actions: [
            if (planId != null && conflict.version != null)
              TextButton.icon(
                onPressed: () => _previewVersion(planId, conflict.version!),
                icon: const Icon(Icons.visibility_outlined),
                label: const Text('Ver versão atual'),
              ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Continuar editando'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Salvar minha versão'),
            ),
          ],
        ),
  );
}
