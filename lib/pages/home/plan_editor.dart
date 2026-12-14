part of '../home_page.dart';

extension _PlanEditorPart on _HomePageState {
  Future<void> _editPlan(Map<String, dynamic> plan, {bool isNew = false}) =>
      _once('editor', () => _openEditor(plan, isNew: isNew));

  Future<void> _openEditor(
    Map<String, dynamic> plan, {
    bool isNew = false,
  }) async {
    try {
      final teachersFromApi = await _lessonPlanService.listTeachers(
        widget.user,
      );
      _registeredTeachers
        ..clear()
        ..addAll(teachersFromApi);
    } catch (error) {
      if (mounted) {
        _notice(
          'Não foi possível consultar os docentes. ${userMessage(error)}',
        );
      }
      return;
    }
    if (!mounted) return;
    final original = plan;
    final backup =
        plan['own'] != false && plan['status'] != 'Publicado'
            ? EditorBackup(widget.user.id, widget.user.email, plan['id'])
            : null;
    final recovery = backup?.read();
    bool restored = false;
    if (recovery != null) {
      final choice = await showDialog<bool>(
        context: context,
        builder:
            (ctx) => AlertDialog(
              title: const Text('Recuperar alterações?'),
              content: Text(
                'Há uma cópia local de “${recovery['title']?.toString().trim().isNotEmpty == true ? recovery['title'] : "Plano sem título"}”. Recuperar abre o conteúdo no editor sem alterar o servidor. Confira antes de salvar.',
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: const Text('Descartar cópia'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  child: const Text('Recuperar'),
                ),
              ],
            ),
      );
      if (!mounted || choice == null) return;
      if (choice) {
        restored = true;
        plan = {
          ...original,
          for (final field in [
            'title',
            'subject',
            'teachers',
            'auxiliaries',
            'school',
            'planningPeriod',
            'objective',
            'methodology',
            'bncc',
            'bnccIgnoradas',
            'blocks',
            'class',
            'salaAulaId',
            // A cópia local guarda a versão em que foi escrita: salvá-la sobre uma
            // versão mais nova passa pela confirmação de conflito.
            'version',
          ])
            if (recovery.containsKey(field)) field: recovery[field],
        };
        if (plan['salaAulaId'] != null &&
            !_planClasses.any((c) => c['id'] == plan['salaAulaId'])) {
          plan['salaAulaId'] = null;
          plan['class'] = '';
        }
      } else {
        backup?.clear();
      }
    }
    final title = TextEditingController(text: plan['title']?.toString() ?? '');
    final subject = TextEditingController(
      text: plan['subject']?.toString() ?? '',
    );
    final teachers = TextEditingController(
      text: plan['teachers']?.toString() ?? '',
    );
    final auxiliaries = TextEditingController(
      text: plan['auxiliaries']?.toString() ?? '',
    );
    final school = TextEditingController(
      text: plan['school']?.toString() ?? '',
    );
    final planningPeriod = TextEditingController(
      text: plan['planningPeriod']?.toString() ?? '',
    );
    final planningDateFormat = DateFormat('dd/MM/yyyy');
    DateTimeRange? initialPlanningRange() {
      final parts = planningPeriod.text.trim().split(RegExp(r'\s+a\s+'));
      if (parts.length > 2 || parts.first.isEmpty) return null;
      try {
        final start = planningDateFormat.parseStrict(parts.first);
        final end = planningDateFormat.parseStrict(parts.last);
        if (start.year < 1900 || end.year > 2100 || end.isBefore(start)) {
          return null;
        }
        return DateTimeRange(start: start, end: end);
      } on FormatException {
        return null;
      }
    }

    final objective = TextEditingController(
      text: plan['objective']?.toString() ?? '',
    );
    final methodology = TextEditingController(
      text: plan['methodology']?.toString() ?? '',
    );
    final skills = TextEditingController(
      text: ((plan['bncc'] as List?) ?? []).join(', '),
    );
    var className = plan['class']?.toString() ?? '';
    int? selectedClassId = (plan['salaAulaId'] as num?)?.toInt();
    var shareDraft = _canManageClasses;
    if (selectedClassId == null && className.isNotEmpty) {
      for (final room in _planClasses) {
        if (room['nome'] == className) {
          selectedClassId = (room['id'] as num).toInt();
        }
      }
    }
    var status = plan['status']?.toString() ?? 'Rascunho';
    final blocks =
        ((plan['blocks'] as List?) ?? [])
            .map((item) => jsonDecode(jsonEncode(item)) as Map<String, dynamic>)
            .toList();
    final ignored =
        ((plan['bnccIgnoradas'] as List?) ?? []).cast<String>().toSet();
    final manualCode = TextEditingController();
    Set<String> currentTags() =>
        skills.text
            .split(',')
            .map((v) => v.trim().toUpperCase())
            .where((v) => v.isNotEmpty)
            .toSet();
    var previousMentions = bnccTags(plan);
    var typingTags = <String>{};
    void syncBncc() {
      final mentions = bnccTags([
        title.text,
        objective.text,
        methodology.text,
        plan['theme'],
        blocks,
      ]);
      final active =
          currentTags()..removeAll(previousMentions.difference(mentions));
      ignored.retainAll(mentions);
      active.addAll(mentions.difference(ignored));
      previousMentions = mentions;
      final value = active.join(', ');
      if (skills.text != value) skills.text = value;
    }

    void addManual(String value) {
      for (final code in bnccTags(value)) {
        ignored.remove(code);
        _addBnccTag(skills, code);
      }
    }

    final usedBlockIds = <String>{};
    var blockIdSequence = 0;
    String nextBlockId() {
      String candidate;
      do {
        candidate =
            'block_${DateTime.now().microsecondsSinceEpoch}_${blockIdSequence++}';
      } while (usedBlockIds.contains(candidate));
      usedBlockIds.add(candidate);
      return candidate;
    }

    var savingPlan = false;
    String? saveError;
    final uploadingImages = <Object?>{};
    var editorDialogOpen = true;
    final editorScroll = ScrollController();
    var scrollRequest = 0;
    (Map<String, dynamic>, BuildContext)? lastRenderedBlock;
    QuillController? activeRichController;
    Timer? pageEstimateTimer;
    Map<int, int> editorPageNumbers = {};

    const contentWidthPx = (595 - (_docxSideMarginPt * 2)) * _docxPreviewScale;
    final blockHeights = Map<Map<String, dynamic>, double>.identity();
    int blocksRevision = 0;
    Object? paginationKey;
    ({Map<int, int> pages, Map<int, int> automaticStarts})? cachedPagination;

    void invalidateBlock(Map<String, dynamic> block) {
      blockHeights.remove(block);
      blocksRevision++;
    }

    void schedulePageEstimate(
      StateSetter refresh, {
      Map<String, dynamic>? block,
    }) {
      if (block != null) invalidateBlock(block);
      pageEstimateTimer?.cancel();
      pageEstimateTimer = Timer(const Duration(milliseconds: 250), () {
        if (mounted && editorDialogOpen) refresh(() {});
      });
    }

    void scheduleEditorMutation(StateSetter refresh, VoidCallback mutation) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !editorDialogOpen) return;
        refresh(mutation);
      });
    }

    Future<void> showAddedBlocks(int request) async {
      // The scroll extent of a lazy list is refined as its last items appear.

      for (var pass = 0; pass < 12; pass++) {
        await WidgetsBinding.instance.endOfFrame;
        if (!editorDialogOpen ||
            request != scrollRequest ||
            !editorScroll.hasClients ||
            blocks.isEmpty) {
          return;
        }
        final rendered = lastRenderedBlock;
        if (rendered != null &&
            identical(rendered.$1, blocks.last) &&
            rendered.$2.mounted) {
          await Scrollable.ensureVisible(rendered.$2);
          return;
        }
        final position = editorScroll.position;
        if (position.extentAfter < 1) return;
        editorScroll.jumpTo(position.maxScrollExtent);
      }
    }

    for (var i = 0; i < blocks.length; i++) {
      final block = blocks[i];
      final existingId = block['id']?.toString().trim() ?? '';
      if (existingId.isEmpty || !usedBlockIds.add(existingId)) {
        block['id'] = nextBlockId();
      } else {
        block['id'] = existingId;
      }
      final oldType = block['type']?.toString() ?? 'text';
      block['type'] = switch (oldType) {
        'routine' => 'schedule',
        'table' || 'container' => 'grid',
        'pageBreak' => 'pagebreak',
        _ => oldType,
      };
      block['value'] ??= '';
      if (block['type'] == 'grid') {
        final items = List<String>.from(
          (block['items'] as List?)?.map((e) => e.toString()) ?? const [],
        );
        var rows = ((block['rows'] as num?)?.toInt() ?? 1).clamp(1, 8);
        final cols = ((block['cols'] as num?)?.toInt() ?? 1).clamp(1, 8);
        final rowsNeeded = ((items.length + cols - 1) ~/ cols).clamp(1, 8);
        if (rowsNeeded > rows) rows = rowsNeeded;
        block['rows'] = rows;
        block['cols'] = cols;
        while (items.length < rows * cols) {
          items.add('');
        }
        block['items'] = items;
      }
    }

    void appendBlock(
      StateSetter refresh,
      String type, {
      int rows = 1,
      int cols = 1,
    }) {
      refresh(() {
        activeRichController = null;
        blocksRevision++;
        blocks.add({
          'id': nextBlockId(),
          'type': type,
          'value': '',
          if (type == 'schedule') 'time': '',
          if (type == 'grid') 'rows': rows,
          if (type == 'grid') 'cols': cols,
          if (type == 'grid') 'items': List<String>.filled(rows * cols, ''),
          if (type == 'image') 'imageAlign': 'center',
        });
      });
      unawaited(showAddedBlocks(++scrollRequest));
    }

    void appendDay(StateSetter refresh) {
      refresh(() {
        activeRichController = null;
        final dayCount =
            blocks.where((block) => block['type'] == 'day').length + 1;
        blocksRevision++;
        blocks.add({
          'id': nextBlockId(),
          'type': 'day',
          'title': 'DIA DE AULA $dayCount',
          'value': '',
        });
        blocks.addAll(_dailyRoutineTemplate(0, idGenerator: nextBlockId));
      });
      unawaited(showAddedBlocks(++scrollRequest));
    }

    Widget labeledField(
      String label,
      TextEditingController controller, {
      int lines = 1,
      String? hint,
      ValueChanged<String>? onChanged,
      bool enableLookup = true,
    }) => Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Autocomplete<String>(
        initialValue: TextEditingValue(text: controller.text),
        optionsBuilder: (value) {
          if (!enableLookup) return const Iterable<String>.empty();
          final query = value.text.trim().toLowerCase();
          final eligibleTeachers = _registeredTeachers.where((teacher) {
            final profile = teacher['perfil']?.toString() ?? '';
            return label == 'Professor(a)'
                ? profile == 'DOCENTE_TITULAR'
                : profile == 'DOCENTE_AUXILIAR' ||
                    profile == 'DOCENTE_SUBSTITUTO';
          });
          return eligibleTeachers
              .map((teacher) => teacher['nome'].toString())
              .where(
                (name) => query.isEmpty || name.toLowerCase().contains(query),
              );
        },
        onSelected: (value) {
          controller.text = value;
          onChanged?.call(value);
          FocusScope.of(context).unfocus();
        },
        fieldViewBuilder: (context, fieldController, focusNode, submit) {
          return TextField(
            controller: fieldController,
            focusNode: focusNode,
            minLines: lines,
            maxLines: lines == 1 ? 1 : lines + 2,
            onChanged: (value) {
              controller.text = value;
              onChanged?.call(value);
            },
            decoration: InputDecoration(
              labelText: label,
              hintText: hint,
              border: const OutlineInputBorder(),
              alignLabelWithHint: lines > 1,
              suffixIcon:
                  enableLookup
                      ? IconButton(
                        tooltip: 'Buscar cadastro',
                        icon: const Icon(Icons.search),
                        onPressed: () async {
                          final selected = await showDialog<String>(
                            context: context,
                            builder:
                                (context) => SimpleDialog(
                                  title: Text('Selecionar $label cadastrado'),
                                  children:
                                      _registeredTeachers
                                          .where((teacher) {
                                            final profile =
                                                teacher['perfil']?.toString() ??
                                                '';
                                            return label == 'Professor(a)'
                                                ? profile == 'DOCENTE_TITULAR'
                                                : profile ==
                                                        'DOCENTE_AUXILIAR' ||
                                                    profile ==
                                                        'DOCENTE_SUBSTITUTO';
                                          })
                                          .map((teacher) {
                                            final name =
                                                teacher['nome'].toString();
                                            return SimpleDialogOption(
                                              onPressed:
                                                  () => Navigator.pop(
                                                    context,
                                                    name,
                                                  ),
                                              child: Text(name),
                                            );
                                          })
                                          .toList(),
                                ),
                          );
                          if (selected != null) {
                            fieldController.text = selected;
                            controller.text = selected;
                            onChanged?.call(selected);
                          }
                        },
                      )
                      : null,
            ),
          );
        },
      ),
    );

    final blockToolbarStyle = OutlinedButton.styleFrom(
      foregroundColor: const Color(0xFF4F46E5),
      backgroundColor: Colors.white,
      side: const BorderSide(color: Color(0xFFD9DDEC)),
      padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 11),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      textStyle: Theme.of(context).textTheme.labelLarge?.copyWith(
        fontSize: 12,
        fontWeight: FontWeight.w600,
      ),
    );

    Widget blockToolbarButton(
      StateSetter refresh,
      String label,
      IconData icon,
      String type,
    ) => OutlinedButton.icon(
      onPressed: () => appendBlock(refresh, type),
      style: blockToolbarStyle,
      icon: Icon(icon, size: 16),
      label: Text(label),
    );

    syncBncc();
    // Versão do servidor sobre a qual esta edição foi feita.
    int? baseVersion = (plan['version'] as num?)?.toInt();
    final planId = isNew ? null : (plan['id'] as num?)?.toInt();
    String snapshot() => jsonEncode({
      'version': baseVersion,
      'title': title.text,
      'subject': subject.text,
      'teachers': teachers.text,
      'auxiliaries': auxiliaries.text,
      'school': school.text,
      'planningPeriod': planningPeriod.text,
      'objective': objective.text,
      'methodology': methodology.text,
      'bncc': currentTags().toList(),
      'bnccIgnoradas': ignored.toList(),
      'blocks': blocks,
      'class': className,
      'salaAulaId': selectedClassId,
      'share': shareDraft,
      'status': status,
    });
    final initial = snapshot();
    String? changes() {
      final value = snapshot();
      return !restored && value == initial ? null : value;
    }

    bool exiting = false;
    ModalRoute<bool>? editorRoute;
    backup?.start(changes, () {
      if (mounted && editorDialogOpen && editorRoute?.isCurrent == true) {
        showDialog<void>(
          context: context,
          builder:
              (ctx) => AlertDialog(
                title: const Text('Cópia local indisponível'),
                content: const Text(
                  'Salve o rascunho antes de fechar esta aba.',
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(ctx),
                    child: const Text('Entendi'),
                  ),
                ],
              ),
        );
      }
    });

    // Edição colaborativa: quem mais está no plano, se há versão mais nova e se o acesso continua.
    StateSetter? editorRefresh;
    var otherEditors = <String>[];
    PlanVersionConflict? newerVersion;
    String? accessLost;
    int? restoredVersion;
    void loseAccess(String reason) =>
        editorRefresh?.call(() => accessLost ??= reason);
    Future<void> checkEditing() async {
      if (planId == null || !editorDialogOpen) return;
      try {
        final info = await _lessonPlanService.editing(widget.user, planId);
        if (!editorDialogOpen) return;
        final current = (info['versao'] as num?)?.toInt();
        editorRefresh?.call(() {
          otherEditors =
              ((info['editores'] as List?) ?? [])
                  .map((name) => name.toString())
                  .toList();
          newerVersion =
              current != null && baseVersion != null && current > baseVersion!
                  ? PlanVersionConflict(
                    version: current,
                    updatedBy: info['alteradoPor']?.toString(),
                    updatedAt: DateTime.tryParse(
                      info['alteradoEm']?.toString() ?? '',
                    ),
                  )
                  : null;
        });
      } on LessonPlanException catch (error) {
        if (!editorDialogOpen) return;
        if (error.status == 403 || error.status == 404) {
          loseAccess('Seu acesso a este plano foi retirado.');
        } else if (error.status == 401) {
          loseAccess('Sua sessão expirou.');
        }
      } catch (_) {
        // Falha de rede: a próxima verificação tenta de novo.
      }
    }

    _editorPresence?.cancel();
    if (planId != null) {
      _editorPresence = Timer.periodic(
        const Duration(seconds: 20),
        (_) => unawaited(checkEditing()),
      );
    }
    if (plan['own'] == false) {
      _delegatedRevoked =
          () => loseAccess('Seu acesso a este plano foi retirado.');
    }
    _editingPlanId = planId;

    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder:
          (dialogContext) => StatefulBuilder(
            builder: (dialogContext, refresh) {
              final firstBuild = editorRefresh == null;
              editorRefresh = refresh;
              if (firstBuild) unawaited(checkEditing());
              editorRoute ??= ModalRoute.of<bool>(dialogContext);
              if (plan['own'] == false) {
                _delegatedEditor = editorRoute;
                _delegatedId = plan['id'];
              }
              syncBncc();
              final auxiliaryEdit =
                  widget.user.profile == 'DOCENTE_AUXILIAR' &&
                  plan['own'] == false;
              final canPublish = _planClasses.any(
                (room) =>
                    room['id'] == selectedClassId &&
                    room['podePublicar'] == true,
              );

              Widget detailsPanel() => Container(
                color: const Color(0xFFF8F7FC),
                child: ListView(
                  padding: const EdgeInsets.all(18),
                  children: [
                    const Text(
                      'DADOS DO PLANO',
                      style: TextStyle(
                        fontWeight: FontWeight.w900,
                        color: Color(0xFF4F46E5),
                        letterSpacing: 1,
                      ),
                    ),
                    const SizedBox(height: 14),
                    TextField(
                      controller: title,
                      onChanged: (_) => refresh(() {}),
                      decoration: const InputDecoration(
                        labelText: 'Título do plano',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: subject,
                      onChanged: (_) => refresh(() {}),
                      decoration: const InputDecoration(
                        labelText: 'Componente curricular',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 12),
                    labeledField(
                      'Professor(a)',
                      teachers,
                      onChanged: (_) => refresh(() {}),
                    ),
                    labeledField(
                      'Auxiliares',
                      auxiliaries,
                      onChanged: (_) => refresh(() {}),
                    ),
                    Autocomplete<String>(
                      initialValue: TextEditingValue(text: school.text),
                      optionsBuilder: (value) {
                        final units =
                            _planClasses
                                .map(
                                  (room) =>
                                      room['unidadeEscolar']?.toString() ?? '',
                                )
                                .where((s) => s.isNotEmpty)
                                .toSet();
                        return units.where(
                          (unit) =>
                              value.text.isEmpty ||
                              unit.toLowerCase().contains(
                                value.text.toLowerCase(),
                              ),
                        );
                      },
                      onSelected: (value) {
                        school.text = value;
                        refresh(() {});
                      },
                      fieldViewBuilder: (
                        context,
                        fieldController,
                        focusNode,
                        submit,
                      ) {
                        if (fieldController.text != school.text) {
                          fieldController.text = school.text;
                        }
                        return TextField(
                          controller: fieldController,
                          focusNode: focusNode,
                          onChanged: (value) {
                            school.text = value;
                            refresh(() {});
                          },
                          decoration: InputDecoration(
                            labelText: 'Unidade escolar',
                            border: const OutlineInputBorder(),
                            suffixIcon: IconButton(
                              tooltip: 'Buscar unidade vinculada à turma',
                              icon: const Icon(Icons.search),
                              onPressed: () async {
                                final units =
                                    _planClasses
                                        .map(
                                          (room) =>
                                              room['unidadeEscolar']
                                                  ?.toString() ??
                                              '',
                                        )
                                        .where((s) => s.isNotEmpty)
                                        .toSet()
                                        .toList();
                                final selected = await showDialog<String>(
                                  context: context,
                                  builder:
                                      (context) => SimpleDialog(
                                        title: const Text(
                                          'Unidades escolares cadastradas',
                                        ),
                                        children:
                                            units
                                                .map(
                                                  (unit) => SimpleDialogOption(
                                                    onPressed:
                                                        () => Navigator.pop(
                                                          context,
                                                          unit,
                                                        ),
                                                    child: Text(unit),
                                                  ),
                                                )
                                                .toList(),
                                      ),
                                );
                                if (selected != null) {
                                  fieldController.text = selected;
                                  school.text = selected;
                                  refresh(() {});
                                }
                              },
                            ),
                          ),
                        );
                      },
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: planningPeriod,
                      readOnly: true,
                      decoration: const InputDecoration(
                        labelText: 'Período de planejamento',
                        hintText: 'Selecionar data inicial e final',
                        suffixIcon: Icon(Icons.calendar_month_outlined),
                      ),
                      onTap: () async {
                        final range = await showDialog<DateTimeRange>(
                          context: context,
                          builder:
                              (_) => PlanningRangePicker(
                                initialRange: initialPlanningRange(),
                              ),
                        );
                        if (range == null || !context.mounted) return;
                        refresh(() {
                          planningPeriod.text =
                              '${planningDateFormat.format(range.start)} a ${planningDateFormat.format(range.end)}';
                        });
                      },
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<int>(
                      key: ValueKey(selectedClassId),
                      isExpanded: true,
                      initialValue:
                          _planClasses.any(
                                (room) =>
                                    (room['id'] as num).toInt() ==
                                    selectedClassId,
                              )
                              ? selectedClassId
                              : null,
                      decoration: InputDecoration(
                        labelText: 'Turma',
                        border: const OutlineInputBorder(),
                        helperText:
                            _planClasses.isEmpty
                                ? 'Nenhuma turma vinculada à sua conta. O plano fica no acervo pessoal.'
                                : null,
                        helperMaxLines: 3,
                      ),
                      items: [
                        ..._planClasses.map(
                          (c) => DropdownMenuItem(
                            value: (c['id'] as num).toInt(),
                            child: Text(
                              c['nome']?.toString() ?? '',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                      ],
                      onChanged:
                          auxiliaryEdit
                              ? null
                              : (value) => refresh(() {
                                selectedClassId = value;
                                final selected = _planClasses.where(
                                  (c) => (c['id'] as num).toInt() == value,
                                );
                                className =
                                    selected.isEmpty
                                        ? ''
                                        : selected.first['nome'].toString();
                                if (selected.isNotEmpty) {
                                  school.text =
                                      selected.first['unidadeEscolar']
                                          ?.toString() ??
                                      '';
                                }
                              }),
                    ),
                    if (plan['id'] == null &&
                        selectedClassId != null &&
                        (_canManageClasses || canPublish))
                      Material(
                        color: Colors.transparent,
                        child: CheckboxListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text(
                            'Compartilhar com a equipe da turma',
                          ),
                          subtitle: const Text(
                            'O titular e o substituto vigente podem editar. Auxiliares vinculados podem editar e copiar planos do titular.',
                          ),
                          value: shareDraft,
                          onChanged:
                              (value) =>
                                  refresh(() => shareDraft = value == true),
                        ),
                      ),
                    const SizedBox(height: 12),
                    labeledField(
                      'Objetivo pedagógico',
                      objective,
                      lines: 3,
                      enableLookup: false,
                      onChanged: (_) => schedulePageEstimate(refresh),
                    ),
                    if (plan['bnccRevisao'] == true)
                      const Text(
                        'Sob revisão · vincule habilidades verificadas nesta turma.',
                        style: TextStyle(color: Color(0xff92400e)),
                      ),
                    Container(
                      key: const ValueKey('bncc-tags'),
                      padding: const EdgeInsets.all(10),
                      margin: const EdgeInsets.only(bottom: 12),
                      decoration: BoxDecoration(
                        border: Border.all(
                          color: Theme.of(dialogContext).colorScheme.outline,
                        ),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            runSpacing: 4,
                            spacing: 4,
                            children: [
                              for (final code in currentTags())
                                InputChip(
                                  label: Text(code),
                                  tooltip: 'Consultar $code no catálogo',
                                  onPressed:
                                      () => showDialog<void>(
                                        context: context,
                                        builder:
                                            (dialog) => AlertDialog(
                                              scrollable: true,
                                              title: Text(code),
                                              content: SizedBox(
                                                width: AppDialog.compact,
                                                child: BnccReference(
                                                  user: widget.user,
                                                  code: code,
                                                ),
                                              ),
                                              actions: [
                                                TextButton(
                                                  onPressed:
                                                      () =>
                                                          Navigator.pop(dialog),
                                                  child: const Text('Fechar'),
                                                ),
                                              ],
                                            ),
                                      ),
                                  deleteButtonTooltipMessage: 'Remover $code',
                                  onDeleted:
                                      () => refresh(() {
                                        ignored.add(code);
                                        manualCode.clear();
                                        typingTags.clear();
                                        skills.text = (currentTags()
                                              ..remove(code))
                                            .join(', ');
                                      }),
                                ),
                            ],
                          ),
                          Row(
                            children: [
                              Expanded(
                                child: Padding(
                                  padding: const EdgeInsets.only(top: 10),
                                  child: TextField(
                                    controller: manualCode,
                                    decoration: const InputDecoration(
                                      labelText: 'Códigos BNCC',
                                      hintText: 'EF01LP01',
                                      border: UnderlineInputBorder(),
                                    ),
                                    onChanged: (v) {
                                      refresh(() {
                                        final tags =
                                            currentTags()
                                              ..removeAll(typingTags);
                                        typingTags = bnccTags(
                                          v,
                                        ).difference(tags);
                                        skills.text = tags.join(', ');
                                        addManual(v);
                                      });
                                    },
                                    onSubmitted:
                                        (v) => refresh(() {
                                          addManual(v);
                                          typingTags.clear();
                                          manualCode.clear();
                                        }),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              IconButton(
                                tooltip: 'Buscar e selecionar no catálogo BNCC',
                                icon: const Icon(Icons.search),
                                onPressed: () async {
                                  final code = await _chooseBncc();
                                  if (code == null ||
                                      !dialogContext.mounted ||
                                      !editorDialogOpen) {
                                    return;
                                  }
                                  ignored.remove(code.toUpperCase());
                                  _addBnccTag(skills, code);
                                  schedulePageEstimate(refresh);
                                },
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    DropdownButtonFormField<String>(
                      initialValue: status,
                      decoration: const InputDecoration(
                        labelText: 'Situação',
                        border: OutlineInputBorder(),
                      ),
                      items: const [
                        DropdownMenuItem(
                          value: 'Rascunho',
                          child: Text('Rascunho'),
                        ),
                        DropdownMenuItem(
                          value: 'Publicado',
                          child: Text('Publicado'),
                        ),
                      ],
                      onChanged:
                          auxiliaryEdit
                              ? null
                              : (value) =>
                                  refresh(() => status = value ?? status),
                    ),
                  ],
                ),
              );

              Widget documentHeader() => Align(
                alignment: Alignment.topCenter,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 662),
                  child: Container(
                    width: double.infinity,
                    margin: const EdgeInsets.only(bottom: 16),
                    padding: const EdgeInsets.fromLTRB(7, 24, 7, 12),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      border: Border.all(color: const Color(0xFF202124)),
                    ),
                    child: Column(
                      children: [
                        Text(
                          !isNew && title.text.trim().isEmpty
                              ? 'PLANEJAMENTO SEMANAL'
                              : title.text.trim().toUpperCase(),
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 1.2,
                          ),
                        ),
                        if (planningPeriod.text.isNotEmpty) ...[
                          const SizedBox(height: 5),
                          Text(
                            planningPeriod.text,
                            style: const TextStyle(fontSize: 10),
                          ),
                        ],
                        const SizedBox(height: 14),
                        Table(
                          border: TableBorder.all(
                            color: const Color(0xFF202124),
                            width: .7,
                          ),
                          columnWidths: const {
                            0: FixedColumnWidth(125),
                            1: FlexColumnWidth(),
                          },
                          children: [
                            for (final entry in [
                              ('PROFESSOR(A):', teachers.text),
                              ('AUXILIARES:', auxiliaries.text),
                              ('UNIDADE ESCOLAR:', school.text),
                              (
                                'TURMA / COMPONENTE:',
                                [className.trim(), subject.text.trim()]
                                    .where((value) => value.isNotEmpty)
                                    .join(' · '),
                              ),
                            ])
                              TableRow(
                                children: [
                                  Padding(
                                    padding: const EdgeInsets.all(7),
                                    child: Text(
                                      entry.$1,
                                      style: const TextStyle(
                                        fontSize: 10,
                                        fontWeight: FontWeight.w900,
                                      ),
                                    ),
                                  ),
                                  Padding(
                                    padding: const EdgeInsets.all(7),
                                    child: Text(
                                      entry.$2,
                                      style: const TextStyle(fontSize: 10),
                                    ),
                                  ),
                                ],
                              ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        const Text(
                          'PLANEJAMENTO SEMANAL',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 1.1,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );

              Widget blockEditor(Map<String, dynamic> block, int index) {
                final type = block['type']?.toString() ?? 'text';
                final rows = ((block['rows'] as num?)?.toInt() ?? 1).clamp(
                  1,
                  8,
                );
                final cols = ((block['cols'] as num?)?.toInt() ?? 1).clamp(
                  1,
                  8,
                );
                final items =
                    type == 'grid'
                        ? block['items'] as List<String>
                        : const <String>[];
                final typeLabel = switch (type) {
                  'heading' => 'Título / seção',
                  'day' => 'Dia de planejamento',
                  'schedule' => 'Rotina / etapa',
                  'grid' => 'Container de texto · $rows × $cols',
                  'image' => 'Imagem',
                  'pagebreak' =>
                    'Quebra manual · página ${(editorPageNumbers[index] ?? 1) + 1}',
                  _ => 'Texto',
                };

                return Align(
                  key: ObjectKey(block),
                  alignment: Alignment.topCenter,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 662),
                    child: Container(
                      margin: EdgeInsets.zero,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color:
                            type == 'pagebreak'
                                ? const Color(0xFFF8FAFC)
                                : Colors.white,
                        borderRadius: BorderRadius.zero,
                        border: Border.all(
                          color:
                              type == 'pagebreak'
                                  ? const Color(0xFF94A3B8)
                                  : const Color(0xFFD1D5DB),
                          style:
                              type == 'pagebreak'
                                  ? BorderStyle.solid
                                  : BorderStyle.solid,
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              CircleAvatar(
                                radius: 13,
                                backgroundColor: const Color(0xFFEEF2FF),
                                child: Text(
                                  '${index + 1}',
                                  style: const TextStyle(
                                    fontSize: 10,
                                    color: Color(0xFF4338CA),
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 9),
                              Expanded(
                                child: Text(
                                  typeLabel,
                                  style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                              if (type == 'schedule')
                                SizedBox(
                                  width: 100,
                                  child: TextFormField(
                                    initialValue:
                                        block['time']?.toString() ?? '',
                                    onChanged: (value) {
                                      block['time'] = value;
                                      schedulePageEstimate(
                                        refresh,
                                        block: block,
                                      );
                                    },
                                    decoration: const InputDecoration(
                                      isDense: true,
                                      labelText: 'Horário',
                                    ),
                                  ),
                                ),
                              IconButton(
                                tooltip: 'Remover bloco',
                                onPressed:
                                    () => scheduleEditorMutation(refresh, () {
                                      invalidateBlock(block);
                                      final blockId = block['id'];
                                      blocks.removeWhere(
                                        (candidate) =>
                                            candidate['id'] == blockId,
                                      );
                                      activeRichController = null;
                                    }),
                                icon: const Icon(
                                  Icons.delete_outline,
                                  color: Colors.redAccent,
                                ),
                              ),
                              ReorderableDragStartListener(
                                index: index,
                                child: const Padding(
                                  padding: EdgeInsets.all(8),
                                  child: Tooltip(
                                    message: 'Arraste para reordenar',
                                    child: Icon(Icons.drag_indicator),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          if (type == 'heading' ||
                              type == 'schedule' ||
                              type == 'day')
                            TextFormField(
                              initialValue: block['title']?.toString() ?? '',
                              onChanged: (value) {
                                block['title'] = value;
                                schedulePageEstimate(refresh, block: block);
                              },
                              decoration: const InputDecoration(
                                labelText: 'Título / atividade',
                                border: OutlineInputBorder(),
                              ),
                            ),
                          if (type == 'day') ...[
                            const SizedBox(height: 10),
                            TextFormField(
                              initialValue: block['dayDate']?.toString() ?? '',
                              onChanged: (value) {
                                block['dayDate'] = value;
                                schedulePageEstimate(refresh, block: block);
                              },
                              decoration: const InputDecoration(
                                labelText: 'Data do dia',
                                hintText: 'Ex.: 03/11/2026',
                                border: OutlineInputBorder(),
                              ),
                            ),
                          ],
                          if (type == 'text' ||
                              type == 'heading' ||
                              type == 'schedule') ...[
                            if (type == 'heading' || type == 'schedule')
                              const SizedBox(height: 10),
                            Container(
                              decoration: BoxDecoration(
                                border: Border.all(
                                  color: const Color(0xFFD1D5DB),
                                ),
                                borderRadius: BorderRadius.circular(4),
                                color: Colors.white,
                              ),
                              child: RichBlockField(
                                key: ValueKey('rich_${block['id']}'),
                                value: block['value']?.toString() ?? '',
                                placeholder: 'Escreva o conteúdo deste bloco…',
                                onChanged: (value) {
                                  block['value'] = value;
                                  schedulePageEstimate(refresh, block: block);
                                },
                                onFocus:
                                    (controller) => refresh(
                                      () => activeRichController = controller,
                                    ),
                              ),
                            ),
                          ],
                          if (type == 'grid')
                            Column(
                              children: List.generate(
                                rows,
                                (row) => Padding(
                                  padding: const EdgeInsets.only(bottom: 8),
                                  child: Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: List.generate(cols, (col) {
                                      final cellIndex = row * cols + col;
                                      return Expanded(
                                        child: Padding(
                                          padding: EdgeInsets.only(
                                            left: col == 0 ? 0 : 6,
                                          ),
                                          child: RichBlockField(
                                            key: ValueKey(
                                              '${block['id']}_cell_$cellIndex',
                                            ),
                                            value: items[cellIndex],
                                            placeholder:
                                                'Container ${cellIndex + 1}',
                                            minHeight: 80,
                                            onChanged: (value) {
                                              items[cellIndex] = value;
                                              schedulePageEstimate(
                                                refresh,
                                                block: block,
                                              );
                                            },
                                            onFocus:
                                                (controller) => refresh(
                                                  () =>
                                                      activeRichController =
                                                          controller,
                                                ),
                                          ),
                                        ),
                                      );
                                    }),
                                  ),
                                ),
                              ),
                            ),
                          if (type == 'image') ...[
                            ImageBlockEditor(
                              key: ValueKey(block['id']),
                              block: block,
                              user: widget.user,
                              service: _lessonPlanService,
                              onUploadStateChanged: (busy) {
                                if (!editorDialogOpen ||
                                    !dialogContext.mounted) {
                                  return;
                                }
                                refresh(() {
                                  if (busy) {
                                    uploadingImages.add(block['id']);
                                  } else {
                                    uploadingImages.remove(block['id']);
                                  }
                                });
                              },
                              onChanged: (changes) {
                                refresh(() {
                                  block.addAll(changes);
                                  invalidateBlock(block);
                                });
                              },
                            ),
                            const SizedBox(height: 10),
                            TextFormField(
                              initialValue: block['value']?.toString() ?? '',
                              onChanged: (value) {
                                block['value'] = value;
                                schedulePageEstimate(refresh, block: block);
                              },
                              decoration: const InputDecoration(
                                labelText: 'Legenda',
                                border: OutlineInputBorder(),
                              ),
                            ),
                          ],
                          if (type == 'pagebreak')
                            const Text(
                              'Os blocos abaixo desta marca iniciam a próxima página do plano.',
                              style: TextStyle(
                                fontSize: 12,
                                color: Color(0xFF64748B),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                );
              }

              Map<String, dynamic> exportData() {
                syncBncc();
                return {
                  ...plan,
                  'title': title.text,
                  'subject': subject.text,
                  'teachers': teachers.text,
                  'auxiliaries': auxiliaries.text,
                  'school': school.text,
                  'planningPeriod': planningPeriod.text,
                  'class': className,
                  'objective': objective.text,
                  'methodology': methodology.text,
                  'bncc': currentTags().toList(),
                  'bnccContextos':
                      selectedClassId != null &&
                              selectedClassId == plan['salaAulaId']
                          ? plan['bnccContextos']
                          : null,
                  'blocks': blocks,
                };
              }

              Future<void> savePlan({required bool publish}) async {
                if (savingPlan ||
                    uploadingImages.isNotEmpty ||
                    accessLost != null) {
                  return;
                }
                if (title.text.trim().isEmpty) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text(
                        'Informe o título do plano antes de salvar.',
                      ),
                    ),
                  );
                  return;
                }
                final validTeacherNames =
                    _registeredTeachers
                        .map((t) => t['nome'].toString().toLowerCase())
                        .toSet();
                final selectedTeachers = teachers.text
                    .split(',')
                    .map((s) => s.trim())
                    .where((s) => s.isNotEmpty);
                final selectedAssistants = auxiliaries.text
                    .split(',')
                    .map((s) => s.trim())
                    .where((s) => s.isNotEmpty);
                final teachersChanged =
                    isNew || teachers.text.trim() != (plan['teachers'] ?? '');
                final assistantsChanged =
                    isNew ||
                    auxiliaries.text.trim() != (plan['auxiliaries'] ?? '');
                if (selectedTeachers.isEmpty ||
                    teachersChanged &&
                        selectedTeachers.any(
                          (name) =>
                              !validTeacherNames.contains(name.toLowerCase()),
                        ) ||
                    assistantsChanged &&
                        selectedAssistants.any(
                          (name) =>
                              !validTeacherNames.contains(name.toLowerCase()),
                        )) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text(
                        'Selecione docentes cadastrados nas sugestões antes de salvar.',
                      ),
                    ),
                  );
                  return;
                }
                if (_isShared(plan['id']) &&
                    selectedClassId != plan['salaAulaId']) {
                  refresh(
                    () =>
                        saveError =
                            'Retire o plano do acervo antes de mudar de turma.',
                  );
                  return;
                }
                if (publish && selectedClassId == null) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text(
                        'Selecione uma turma cadastrada para vincular o plano antes de publicar.',
                      ),
                    ),
                  );
                  return;
                }
                syncBncc();
                final draft = <String, dynamic>{
                  'bnccIgnoradas': ignored.toList(),
                  ...plan,
                  'version': baseVersion,
                  'title': title.text.trim(),
                  'subject': subject.text.trim(),
                  'teachers': teachers.text.trim(),
                  'auxiliaries': auxiliaries.text.trim(),
                  'school': school.text.trim(),
                  'planningPeriod': planningPeriod.text.trim(),
                  'class': className,
                  'salaAulaId': selectedClassId,
                  'compartilhar':
                      shareDraft &&
                      selectedClassId != null &&
                      (_canManageClasses || canPublish),
                  'objective': objective.text.trim(),
                  'methodology': methodology.text.trim(),
                  'bncc':
                      skills.text
                          .split(',')
                          .map((value) => value.trim())
                          .where((value) => value.isNotEmpty)
                          .toList(),
                  'blocks': blocks,
                  'status': publish ? 'Publicado' : 'Rascunho',
                };
                refresh(() {
                  savingPlan = true;
                  saveError = null;
                });
                var saveDraftInstead = false;
                var overwrite = false;
                try {
                  final persisted = await _lessonPlanService.save(
                    widget.user,
                    draft,
                  );
                  original
                    ..clear()
                    ..addAll(persisted);
                  if (dialogContext.mounted) Navigator.pop(dialogContext, true);
                } on PlanVersionConflict catch (conflict) {
                  if (dialogContext.mounted) {
                    overwrite =
                        await _confirmOverwrite(
                          dialogContext,
                          conflict,
                          planId,
                        ) ??
                        false;
                    if (overwrite) baseVersion = conflict.version;
                  }
                } catch (error) {
                  if (dialogContext.mounted &&
                      error is LessonPlanException &&
                      error.status == 422) {
                    saveDraftInstead =
                        await showDialog<bool>(
                          context: dialogContext,
                          builder:
                              (ctx) => AlertDialog(
                                title: const Text('Publicação bloqueada'),
                                scrollable: true,
                                content: SizedBox(
                                  width: AppDialog.compact,
                                  child: Text(
                                    'Há habilidades da BNCC ainda não verificadas nesta turma. Salve o rascunho e confira os códigos em Gerenciar BNCC. Se um vínculo foi removido, adicione o código verificado pela lupa.${skills.text.isEmpty ? '' : '\n\nCódigos vinculados: ${skills.text}'}',
                                  ),
                                ),
                                actions: [
                                  TextButton(
                                    onPressed: () => Navigator.pop(ctx, false),
                                    child: const Text('Voltar ao plano'),
                                  ),
                                  FilledButton.icon(
                                    onPressed: () => Navigator.pop(ctx, true),
                                    icon: const Icon(Icons.save_outlined),
                                    label: const Text('Salvar como rascunho'),
                                  ),
                                ],
                              ),
                        ) ??
                        false;
                  }
                  if (dialogContext.mounted && !saveDraftInstead) {
                    refresh(
                      () =>
                          saveError =
                              'Não foi possível ${publish ? 'publicar' : 'salvar'} o plano. ${userMessage(error)}',
                    );
                  }
                } finally {
                  if (dialogContext.mounted) refresh(() => savingPlan = false);
                }
                if (saveDraftInstead && dialogContext.mounted) {
                  await savePlan(publish: false);
                }
                if (overwrite && dialogContext.mounted) {
                  refresh(() => newerVersion = null);
                  await savePlan(publish: publish);
                }
              }

              Widget editorCanvas() {
                final key = (
                  blocksRevision,
                  title.text,
                  planningPeriod.text,
                  teachers.text,
                  auxiliaries.text,
                  school.text,
                  objective.text,
                  methodology.text,
                  skills.text,
                );
                if (key != paginationKey) {
                  cachedPagination = _paginatePlanBlocks(
                    blocks: blocks,
                    contentWidthPx: contentWidthPx,
                    estimateBlockHeight:
                        (block) => blockHeights.putIfAbsent(
                          block,
                          () => _estimatePlanBlockHeight(block, contentWidthPx),
                        ),
                    editorHeaderHeightPx: _estimateEditorHeaderHeight(
                      title: title.text,
                      period: planningPeriod.text,
                      teacher: teachers.text,
                      auxiliaries: auxiliaries.text,
                      school: school.text,
                    ),
                    objective: objective.text,
                    methodology: methodology.text,
                  );
                  paginationKey = key;
                }
                final pagination = cachedPagination!;
                editorPageNumbers = pagination.pages;
                return Container(
                  color: const Color(0xFFF3F4F6),
                  child: ReorderableListView.builder(
                    scrollController: editorScroll,
                    padding: const EdgeInsets.symmetric(
                      vertical: 24,
                      horizontal: 18,
                    ),
                    itemCount: blocks.length,
                    buildDefaultDragHandles: false,
                    onReorderStart: (_) {
                      scrollRequest++;
                      FocusScope.of(dialogContext).unfocus();
                      if (activeRichController != null) {
                        refresh(() => activeRichController = null);
                      }
                    },
                    // Keep live Quill editors out of the drag overlay. Moving
                    // their render objects during layout breaks the lazy list.
                    proxyDecorator: (_, index, _) {
                      final block = blocks[index];
                      final title = block['title']?.toString().trim() ?? '';
                      final content =
                          _plainRichText(
                            block['value']?.toString() ?? '',
                          ).trim();
                      final label = switch (block['type']) {
                        'image' => 'Imagem',
                        'grid' => 'Contêiner',
                        'pagebreak' => 'Quebra de página',
                        'day' => 'Dia de planejamento',
                        'schedule' => 'Rotina',
                        'heading' => 'Título',
                        _ => 'Texto',
                      };
                      return Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 662),
                          child: Material(
                            elevation: 5,
                            color: const Color(0xffeef2ff),
                            borderRadius: BorderRadius.circular(10),
                            child: ListTile(
                              leading: const Icon(Icons.drag_indicator),
                              title: Text(
                                '${index + 1} · ${title.isEmpty ? label : title}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              subtitle:
                                  content.isEmpty
                                      ? null
                                      : Text(
                                        content,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                            ),
                          ),
                        ),
                      );
                    },
                    header: Column(
                      children: [
                        _editorPaper(top: true, child: documentHeader()),
                        if (blocks.isEmpty)
                          _editorPaper(
                            child: Align(
                              alignment: Alignment.topCenter,
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(
                                  maxWidth: 662,
                                ),
                                child: Container(
                                  width: double.infinity,
                                  padding: const EdgeInsets.all(8),
                                  decoration: BoxDecoration(
                                    color: Colors.white,
                                    border: Border.all(
                                      color: const Color(0xFFD1D5DB),
                                    ),
                                  ),
                                  child: const Text(
                                    'Adicione um bloco ou arraste os blocos para organizar a sequência do plano.',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(color: Color(0xFF64748B)),
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                    itemBuilder: (context, index) {
                      final block = blocks[index];
                      final page = pagination.automaticStarts[index];
                      final manualBreak = block['type'] == 'pagebreak';
                      return Column(
                        // Recreate only displaced rows from the block model,
                        // instead of reparenting keyed editors between slots.
                        key: ValueKey((block['id'], index)),
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (manualBreak || page != null) ...[
                            const _EditorPaperMargin(),
                            _editorPageGap(
                              page ?? (pagination.pages[index] ?? 1) + 1,
                              manualControl:
                                  manualBreak
                                      ? blockEditor(block, index)
                                      : null,
                            ),
                          ],
                          if (!manualBreak)
                            _editorPaper(
                              top: page != null,
                              child: Builder(
                                builder: (context) {
                                  if (index == blocks.length - 1) {
                                    lastRenderedBlock = (block, context);
                                  }
                                  return blockEditor(block, index);
                                },
                              ),
                            )
                          else
                            const _EditorPaperMargin(top: true),
                        ],
                      );
                    },
                    footer: const _EditorPaperMargin(),
                    onReorderItem:
                        (oldIndex, newIndex) => refresh(() {
                          if (oldIndex < 0 || oldIndex >= blocks.length) return;
                          final block = blocks.removeAt(oldIndex);
                          final targetIndex = newIndex.clamp(0, blocks.length);
                          blocks.insert(targetIndex, block);
                          blocksRevision++;
                        }),
                  ),
                );
              }

              Future<void> exportDocx() async {
                try {
                  await LessonPlanDocxService().save(
                    exportData(),
                    loadImage:
                        (id) => _lessonPlanService.loadImage(widget.user, id),
                  );
                } catch (error) {
                  if (dialogContext.mounted) {
                    refresh(
                      () =>
                          saveError =
                              'Não foi possível gerar o DOCX. ${userMessage(error)}',
                    );
                  }
                }
              }

              final compactFooter =
                  MediaQuery.sizeOf(dialogContext).width < 600;
              final secondaryActions = <(IconData, String, VoidCallback)>[
                (
                  Icons.file_download_outlined,
                  'Importar acervo',
                  _importPortfolio,
                ),
                (
                  Icons.picture_as_pdf_outlined,
                  'Gerar PDF A4',
                  () => _exportPlanPdf(exportData()),
                ),
                (Icons.description_outlined, 'Baixar DOCX', exportDocx),
                (
                  Icons.print_outlined,
                  'Conferir páginas A4',
                  () => _previewPlanPages(exportData()),
                ),
              ];

              Widget? collaborationNotice() {
                final IconData icon;
                final Color color;
                final String message;
                if (accessLost != null) {
                  icon = Icons.lock_outline;
                  color = const Color(0xFFB91C1C);
                  message =
                      '$accessLost As alterações não podem mais ser salvas no original. Para guardar o que escreveu, gere o PDF ou baixe o DOCX.';
                } else if (newerVersion != null) {
                  icon = Icons.update;
                  color = const Color(0xFFB45309);
                  message =
                      '${_savedBy(newerVersion!)}. Ao salvar, você poderá decidir se mantém a sua.';
                } else if (otherEditors.isNotEmpty) {
                  icon = Icons.groups_outlined;
                  color = const Color(0xFF4338CA);
                  message =
                      '${otherEditors.join(', ')} também ${otherEditors.length == 1 ? 'está' : 'estão'} com este plano aberto.';
                } else {
                  return null;
                }
                return Container(
                  width: double.infinity,
                  color: color.withValues(alpha: .08),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 9,
                  ),
                  child: Row(
                    children: [
                      Icon(icon, size: 18, color: color),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          message,
                          style: TextStyle(
                            fontSize: 13,
                            color: color,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              }

              Future<void> openHistory() async {
                final id = planId;
                if (id == null) return;
                final number = await showDialog<int>(
                  context: dialogContext,
                  builder:
                      (_) => _PlanHistoryDialog(
                        load:
                            () => _lessonPlanService.versions(widget.user, id),
                        onPreview: (version) => _previewVersion(id, version),
                        canRestore: accessLost == null,
                      ),
                );
                if (number == null || !dialogContext.mounted) return;
                final pending = changes() != null;
                final confirmed = await showDialog<bool>(
                  context: dialogContext,
                  builder:
                      (ctx) => AlertDialog(
                        title: Text('Restaurar a versão $number?'),
                        content: SizedBox(
                          width: AppDialog.compact,
                          child: Text(
                            'O plano volta ao conteúdo da versão $number e isso é salvo como uma nova versão. A versão atual continua no histórico.'
                            '${pending ? '\n\nAs alterações não salvas neste editor serão descartadas.' : ''}',
                          ),
                        ),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(ctx, false),
                            child: const Text('Cancelar'),
                          ),
                          FilledButton(
                            onPressed: () => Navigator.pop(ctx, true),
                            child: const Text('Restaurar'),
                          ),
                        ],
                      ),
                );
                if (confirmed != true || !dialogContext.mounted) return;
                refresh(() {
                  savingPlan = true;
                  saveError = null;
                });
                try {
                  final restoredPlan = await _lessonPlanService.restore(
                    widget.user,
                    id,
                    number,
                    baseVersion,
                  );
                  final kept = {
                    for (final key in ['author', 'own', 'manage'])
                      if (original.containsKey(key)) key: original[key],
                  };
                  original
                    ..clear()
                    ..addAll(restoredPlan)
                    ..addAll(kept);
                  restoredVersion = number;
                  if (dialogContext.mounted) Navigator.pop(dialogContext, true);
                } on PlanVersionConflict catch (conflict) {
                  if (dialogContext.mounted) {
                    refresh(
                      () =>
                          saveError =
                              '${_savedBy(conflict)}. Feche o editor e abra o plano de novo antes de restaurar.',
                    );
                  }
                } catch (error) {
                  if (dialogContext.mounted) {
                    refresh(
                      () =>
                          saveError =
                              'Não foi possível restaurar a versão. ${userMessage(error)}',
                    );
                  }
                } finally {
                  if (dialogContext.mounted) refresh(() => savingPlan = false);
                }
              }

              Future<void> requestExit() async {
                if (exiting || savingPlan || !editorDialogOpen) return;
                exiting = true;
                try {
                  if (changes() != null || uploadingImages.isNotEmpty) {
                    final discard = await showDialog<bool>(
                      context: dialogContext,
                      builder:
                          (ctx) => AlertDialog(
                            title: const Text('Descartar alterações?'),
                            content: const Text(
                              'Se sair agora, as alterações não salvas serão perdidas.',
                            ),
                            actions: [
                              TextButton(
                                onPressed: () => Navigator.pop(ctx, false),
                                child: const Text('Continuar editando'),
                              ),
                              FilledButton(
                                onPressed: () => Navigator.pop(ctx, true),
                                child: const Text('Descartar e sair'),
                              ),
                            ],
                          ),
                    );
                    if (discard != true) return;
                  }
                  if (dialogContext.mounted && editorRoute?.isCurrent == true) {
                    Navigator.pop(dialogContext, false);
                  }
                } finally {
                  exiting = false;
                }
              }

              final notice = collaborationNotice();
              return PopScope<bool>(
                canPop: false,
                onPopInvokedWithResult: (didPop, result) {
                  if (!didPop) requestExit();
                },
                child: Dialog(
                  insetPadding: const EdgeInsets.all(16),
                  clipBehavior: Clip.antiAlias,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(22),
                  ),
                  child: SizedBox(
                    width: MediaQuery.sizeOf(dialogContext).width * .96,
                    height: MediaQuery.sizeOf(dialogContext).height * .94,
                    child: Column(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 18,
                            vertical: 11,
                          ),
                          color: const Color(0xFFEEF2FF),
                          child: Row(
                            children: [
                              const Icon(
                                Icons.edit_document,
                                color: Color(0xFF4F46E5),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      isNew
                                          ? 'Novo plano de aula'
                                          : 'Editar plano de aula',
                                      style: const TextStyle(
                                        fontSize: 17,
                                        fontWeight: FontWeight.w900,
                                      ),
                                    ),
                                    if (!isNew && _lastChange(plan) != null)
                                      Text(
                                        _lastChange(plan)!,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 12,
                                          color: Color(0xFF64748B),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                              if (planId != null)
                                IconButton(
                                  tooltip: 'Histórico de versões',
                                  onPressed:
                                      savingPlan || accessLost != null
                                          ? null
                                          : openHistory,
                                  icon: const Icon(Icons.history),
                                ),
                              IconButton(
                                onPressed: savingPlan ? null : requestExit,
                                icon: const Icon(Icons.close),
                              ),
                            ],
                          ),
                        ),
                        if (notice != null) notice,
                        Material(
                          color: const Color(0xFFF8FAFC),
                          child: Container(
                            width: double.infinity,
                            decoration: const BoxDecoration(
                              border: Border(
                                bottom: BorderSide(color: Color(0xFFE5E7EB)),
                              ),
                            ),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 10,
                            ),
                            child: Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                blockToolbarButton(
                                  refresh,
                                  'Texto',
                                  Icons.notes,
                                  'text',
                                ),
                                blockToolbarButton(
                                  refresh,
                                  'Título',
                                  Icons.title,
                                  'heading',
                                ),
                                blockToolbarButton(
                                  refresh,
                                  'Rotina',
                                  Icons.schedule,
                                  'schedule',
                                ),
                                OutlinedButton.icon(
                                  onPressed: () => appendDay(refresh),
                                  style: blockToolbarStyle,
                                  icon: const Icon(
                                    Icons.calendar_month_outlined,
                                    size: 16,
                                  ),
                                  label: const Text('Novo dia + rotina'),
                                ),
                                OutlinedButton.icon(
                                  onPressed: () async {
                                    final size = await showDialog<List<int>>(
                                      context: dialogContext,
                                      builder:
                                          (pickerContext) => AlertDialog(
                                            title: const Text(
                                              'Escolha o tamanho do container',
                                            ),
                                            content: Wrap(
                                              spacing: 8,
                                              runSpacing: 8,
                                              children: [
                                                for (var r = 1; r <= 4; r++)
                                                  for (var c = 1; c <= 4; c++)
                                                    OutlinedButton(
                                                      onPressed:
                                                          () => Navigator.pop(
                                                            pickerContext,
                                                            [r, c],
                                                          ),
                                                      child: Text('$r × $c'),
                                                    ),
                                              ],
                                            ),
                                          ),
                                    );
                                    if (size != null &&
                                        dialogContext.mounted &&
                                        editorDialogOpen) {
                                      appendBlock(
                                        refresh,
                                        'grid',
                                        rows: size[0],
                                        cols: size[1],
                                      );
                                    }
                                  },
                                  style: blockToolbarStyle,
                                  icon: const Icon(Icons.grid_view, size: 16),
                                  label: const Text('Containers'),
                                ),
                                blockToolbarButton(
                                  refresh,
                                  'Imagem',
                                  Icons.image_outlined,
                                  'image',
                                ),
                                blockToolbarButton(
                                  refresh,
                                  'Página',
                                  Icons.insert_page_break_outlined,
                                  'pagebreak',
                                ),
                              ],
                            ),
                          ),
                        ),
                        if (activeRichController != null)
                          Container(
                            decoration: const BoxDecoration(
                              color: Colors.white,
                              border: Border(
                                bottom: BorderSide(color: Color(0xFFE5E7EB)),
                              ),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 4,
                              ),
                              child: QuillSimpleToolbar(
                                controller: activeRichController!,
                                config: const QuillSimpleToolbarConfig(
                                  // Wrap buttons into rows instead of putting the
                                  // toolbar's Expanded scroll controls in an
                                  // unbounded horizontal scroll view.
                                  multiRowsDisplay: true,
                                  buttonOptions:
                                      QuillSimpleToolbarButtonOptions(
                                        fontSize:
                                            QuillToolbarFontSizeButtonOptions(
                                              items: {
                                                '9 pt': '12',
                                                '10 pt': '13.3333',
                                                '11 pt': '14.6667',
                                                '12 pt': '16',
                                                '14 pt': '18.6667',
                                                '16 pt': '21.3333',
                                                '18 pt': '24',
                                              },
                                              initialValue: '11 pt',
                                              defaultDisplayText: '11 pt',
                                            ),
                                      ),
                                  showFontFamily: true,
                                  showFontSize: true,
                                  showBoldButton: true,
                                  showItalicButton: true,
                                  showUnderLineButton: true,
                                  showHeaderStyle: true,
                                  showAlignmentButtons: true,
                                  showListNumbers: true,
                                  showListBullets: true,
                                  showListCheck: true,
                                  showLink: true,
                                  showColorButton: true,
                                  showBackgroundColorButton: false,
                                  showStrikeThrough: false,
                                  showInlineCode: false,
                                  showCodeBlock: false,
                                  showQuote: false,
                                  showSubscript: false,
                                  showSuperscript: false,
                                  showSearchButton: false,
                                  showIndent: false,
                                ),
                              ),
                            ),
                          ),
                        Expanded(
                          child: LayoutBuilder(
                            builder: (context, constraints) {
                              if (constraints.maxWidth >= 900) {
                                return Row(
                                  children: [
                                    SizedBox(width: 315, child: detailsPanel()),
                                    const VerticalDivider(width: 1),
                                    Expanded(child: editorCanvas()),
                                  ],
                                );
                              }
                              return Column(
                                children: [
                                  SizedBox(
                                    height: math.min(
                                      210.0,
                                      constraints.maxHeight * .35,
                                    ),
                                    child: detailsPanel(),
                                  ),
                                  const Divider(height: 1),
                                  Expanded(child: editorCanvas()),
                                ],
                              );
                            },
                          ),
                        ),
                        if (saveError != null)
                          Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 8,
                            ),
                            child: Text(
                              saveError!,
                              style: TextStyle(
                                color:
                                    Theme.of(dialogContext).colorScheme.error,
                              ),
                            ),
                          ),
                        Padding(
                          padding: const EdgeInsets.all(12),
                          child: Wrap(
                            alignment: WrapAlignment.end,
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              if (compactFooter)
                                PopupMenuButton<VoidCallback>(
                                  tooltip: 'Importar e exportar',
                                  onSelected: (action) => action(),
                                  itemBuilder:
                                      (_) => [
                                        for (final action in secondaryActions)
                                          PopupMenuItem(
                                            value: action.$3,
                                            child: ListTile(
                                              dense: true,
                                              contentPadding: EdgeInsets.zero,
                                              leading: Icon(action.$1),
                                              title: Text(action.$2),
                                            ),
                                          ),
                                      ],
                                  child: const Padding(
                                    padding: EdgeInsets.symmetric(
                                      horizontal: 12,
                                      vertical: 10,
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(Icons.more_horiz, size: 20),
                                        SizedBox(width: 6),
                                        Text('Mais ações'),
                                      ],
                                    ),
                                  ),
                                )
                              else
                                for (final action in secondaryActions)
                                  OutlinedButton.icon(
                                    onPressed: action.$3,
                                    icon: Icon(action.$1),
                                    label: Text(action.$2),
                                  ),
                              TextButton(
                                onPressed: savingPlan ? null : requestExit,
                                child: const Text('Cancelar'),
                              ),
                              OutlinedButton.icon(
                                onPressed:
                                    auxiliaryEdit
                                        ? null
                                        : () async {
                                          final selected = await showDialog<
                                            int
                                          >(
                                            context: dialogContext,
                                            builder:
                                                (context) => SimpleDialog(
                                                  title: const Text(
                                                    'Vincular o plano a uma turma',
                                                  ),
                                                  children:
                                                      _planClasses
                                                          .map(
                                                            (
                                                              room,
                                                            ) => SimpleDialogOption(
                                                              onPressed:
                                                                  () => Navigator.pop(
                                                                    context,
                                                                    (room['id']
                                                                            as num)
                                                                        .toInt(),
                                                                  ),
                                                              child: Text(
                                                                room['nome']
                                                                        ?.toString() ??
                                                                    '',
                                                              ),
                                                            ),
                                                          )
                                                          .toList(),
                                                ),
                                          );
                                          if (selected != null &&
                                              dialogContext.mounted &&
                                              editorDialogOpen) {
                                            refresh(() {
                                              selectedClassId = selected;
                                              className =
                                                  _planClasses
                                                      .firstWhere(
                                                        (room) =>
                                                            (room['id'] as num)
                                                                .toInt() ==
                                                            selected,
                                                      )['nome']
                                                      .toString();
                                              school.text =
                                                  _planClasses
                                                      .firstWhere(
                                                        (room) =>
                                                            (room['id'] as num)
                                                                .toInt() ==
                                                            selected,
                                                      )['unidadeEscolar']
                                                      ?.toString() ??
                                                  '';
                                            });
                                          }
                                        },
                                icon: const Icon(Icons.link),
                                label: Text(
                                  selectedClassId == null
                                      ? 'Vincular turma'
                                      : 'Turma vinculada: $className',
                                ),
                              ),
                              FilledButton.icon(
                                onPressed:
                                    savingPlan ||
                                            uploadingImages.isNotEmpty ||
                                            accessLost != null
                                        ? null
                                        : () => savePlan(
                                          publish:
                                              auxiliaryEdit &&
                                              plan['status'] == 'Publicado',
                                        ),
                                icon: const Icon(Icons.save_outlined),
                                label: Text(
                                  auxiliaryEdit
                                      ? 'Salvar alterações no original'
                                      : plan['status'] == 'Publicado'
                                      ? 'Retirar do mural'
                                      : 'Salvar rascunho',
                                ),
                              ),
                              if (!auxiliaryEdit)
                                Tooltip(
                                  message:
                                      selectedClassId == null
                                          ? 'Vincule uma turma para publicar'
                                          : canPublish
                                          ? 'Publicar para a turma vinculada'
                                          : 'Seu perfil pode salvar rascunhos nesta turma. A publicação depende do docente responsável.',
                                  child: FilledButton.icon(
                                    onPressed:
                                        savingPlan ||
                                                uploadingImages.isNotEmpty ||
                                                accessLost != null ||
                                                !canPublish
                                            ? null
                                            : () => savePlan(publish: true),
                                    icon: const Icon(Icons.publish),
                                    label: const Text('Publicar'),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
    );
    backup?.stop();
    if (saved != null) backup?.clear();
    _editorPresence?.cancel();
    _editorPresence = null;
    _delegatedRevoked = null;
    _editingPlanId = null;
    if (planId != null && accessLost == null) {
      unawaited(
        _lessonPlanService.leaveEditing(widget.user, planId).catchError((_) {}),
      );
    }
    if (_delegatedEditor == editorRoute) {
      _delegatedEditor = null;
      _delegatedId = null;
    }
    editorDialogOpen = false;
    pageEstimateTimer?.cancel();
    await editorRoute?.completed;
    editorScroll.dispose();

    for (final controller in [
      title,
      subject,
      teachers,
      auxiliaries,
      school,
      planningPeriod,
      objective,
      methodology,
      skills,
      manualCode,
    ]) {
      controller.dispose();
    }

    if (mounted && saved == true && (original['title'] as String).isNotEmpty) {
      _refresh(() {
        if (isNew) _plans.insert(0, original);
        _page = 1;
      });
      _notice(
        restoredVersion != null
            ? 'Versão $restoredVersion restaurada.'
            : original['status'] == 'Publicado'
            ? 'Plano publicado salvo.'
            : 'Rascunho salvo.',
      );
      if (_staffLibrary) await _refreshShared();
      // Após restaurar, o editor reabre com o conteúdo recuperado.
      if (restoredVersion != null && mounted) return _openEditor(original);
    }
  }
}
