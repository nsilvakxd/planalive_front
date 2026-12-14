part of '../home_page.dart';

extension _DashboardPart on _HomePageState {
  Widget _dashboard(double width) {
    if (_role == 'Responsável') return _guardianDashboard(width);
    return ListView(
      padding: EdgeInsets.zero,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Boas-vindas, ${widget.user.name}',
                    style: TextStyle(
                      fontSize: width >= 900 ? 30 : 23,
                      fontWeight: FontWeight.w700,
                      color: const Color(0xFF111827),
                    ),
                  ),
                  const SizedBox(height: 7),
                  Wrap(
                    spacing: 6,
                    runSpacing: 5,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      const Text(
                        'Perfil de acesso:',
                        style: TextStyle(
                          fontSize: AppFont.label,
                          color: Color(0xFF6B7280),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: AppSpace.xs,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFEEF2FF),
                          borderRadius: BorderRadius.circular(5),
                          border: Border.all(color: const Color(0xFFC7D2FE)),
                        ),
                        child: Text(
                          _role.toUpperCase(),
                          style: const TextStyle(
                            fontSize: AppFont.micro,
                            color: Color(0xFF4338CA),
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 28),
        // Falhas de entrega pedem ação: o cartão sobe para antes das métricas.
        if (_inbox?.queue case final queue? when queue.failures > 0) ...[
          _deliveryCard(queue),
          const SizedBox(height: 28),
        ],
        LayoutBuilder(
          builder: (context, c) {
            final columns = c.maxWidth > 760 ? 3 : 1;
            final cards = [
              _dashboardMetric(
                'Planos de Aula',
                '${_plans.length}',
                'Planos cadastrados',
                Icons.menu_book_outlined,
                const Color(0xFF4F46E5),
                () => _refresh(() => _page = 1),
              ),
              _dashboardMetric(
                'Comunicados',
                '${_announcements.length}',
                'Mural da escola',
                Icons.notifications_none,
                const Color(0xFF059669),
                () => _selectPage(5),
              ),
              if (_canAccessPage(2))
                _dashboardMetric(
                  'Alunos cadastrados',
                  _studentCount?.toString() ?? '—',
                  _loadingPlans
                      ? 'Carregando turmas…'
                      : _studentCount == null
                      ? 'Contagem indisponível'
                      : _planClasses.length == 1
                      ? 'Em 1 turma'
                      : 'Em ${_planClasses.length} turmas',
                  Icons.people_outline,
                  const Color(0xFFEA580C),
                  () => _refresh(() => _page = 2),
                ),
            ];
            return GridView.count(
              crossAxisCount: columns,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              crossAxisSpacing: 24,
              mainAxisSpacing: 14,
              mainAxisExtent: 220,
              children: cards,
            );
          },
        ),
        const SizedBox(height: 28),
        if (_inbox?.queue case final queue? when queue.failures == 0) ...[
          _deliveryCard(queue),
          const SizedBox(height: 28),
        ],
        Container(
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
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 20, 20, 16),
                child: _headingLayout(
                  minInlineWidth: 520,
                  heading: Wrap(
                    spacing: 10,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      const Text(
                        'Comunicados Recentes',
                        style: TextStyle(
                          fontSize: AppFont.title,
                          color: Color(0xFF111827),
                          fontWeight: FontWeight.w700,
                        ),
                      ),

                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: AppSpace.xs,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFEEF2FF),
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(color: const Color(0xFFC7D2FE)),
                        ),
                        child: Text(
                          '${_announcements.length} ${_announcements.length == 1 ? 'comunicado' : 'comunicados'}',
                          style: const TextStyle(
                            fontSize: AppFont.micro,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF4338CA),
                          ),
                        ),
                      ),
                    ],
                  ),
                  actions: [
                    TextButton.icon(
                      onPressed: () => _selectPage(5),
                      iconAlignment: IconAlignment.end,
                      icon: const Icon(Icons.chevron_right, size: 17),
                      label: const Text('Ver todos'),
                      style: TextButton.styleFrom(
                        foregroundColor: const Color(0xFF4F46E5),
                        textStyle: const TextStyle(
                          fontSize: AppFont.caption,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1, color: Color(0xFFF3F4F6)),
              ..._announcements.take(5).toList().asMap().entries.map((entry) {
                final a = entry.value;
                return InkWell(
                  onTap: () => _selectPage(5),
                  child: Padding(
                    padding: const EdgeInsets.all(22),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(
                            color:
                                entry.key.isEven
                                    ? const Color(0xFFF5F3FF)
                                    : const Color(0xFFEEF2FF),
                            borderRadius: BorderRadius.circular(15),
                            border: Border.all(color: const Color(0xFFE0E7FF)),
                          ),
                          child: Icon(
                            Icons.notifications_none,
                            size: 21,
                            color:
                                entry.key.isEven
                                    ? const Color(0xFF7C3AED)
                                    : const Color(0xFF4F46E5),
                          ),
                        ),
                        const SizedBox(width: 15),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: AppSpace.sm,
                                      vertical: 3,
                                    ),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFFEEF2FF),
                                      borderRadius: BorderRadius.circular(5),
                                    ),
                                    child: Text(
                                      _audienceLabel(a).toUpperCase(),
                                      style: const TextStyle(
                                        fontSize: AppFont.micro,
                                        fontWeight: FontWeight.w900,
                                        color: Color(0xFF4338CA),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 7),
                                  Flexible(
                                    child: Text(
                                      '• ${a['by']}',
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: AppFont.micro,
                                        color: Color(0xFF6B7280),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              Text(
                                a['title']!,
                                style: const TextStyle(
                                  fontSize: AppFont.body,
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFF111827),
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                a['body']!,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: AppFont.caption,
                                  height: 1.5,
                                  color: Color(0xFF4B5563),
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                _announcementAge(a),
                                style: const TextStyle(
                                  fontSize: AppFont.micro,
                                  color: AppColors.subtle,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const Icon(
                          Icons.chevron_right,
                          size: 20,
                          color: Color(0xFFD1D5DB),
                        ),
                      ],
                    ),
                  ),
                );
              }),
            ],
          ),
        ),
      ],
    );
  }

  Widget _guardianDashboard(double width) => ListView(
    padding: EdgeInsets.zero,
    children: [
      Container(
        padding: const EdgeInsets.all(26),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: const Color(0xFFF3F4F6)),
          boxShadow: const [
            BoxShadow(color: Color(0x08000000), blurRadius: 12),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
              decoration: BoxDecoration(
                color: const Color(0xFFEEF2FF),
                borderRadius: BorderRadius.circular(20),
              ),
              child: const Text(
                'MURAL DA FAMÍLIA',
                style: TextStyle(
                  fontSize: AppFont.micro,
                  color: Color(0xFF4338CA),
                  fontWeight: FontWeight.w900,
                  letterSpacing: 1,
                ),
              ),
            ),
            const SizedBox(height: 11),
            const Text(
              'Acompanhamento Pedagógico',
              style: TextStyle(
                fontSize: AppFont.display,
                fontWeight: FontWeight.w900,
                color: Color(0xFF111827),
              ),
            ),
            const SizedBox(height: 5),
            const Text(
              'Uma janela para acompanhar as atividades e os aprendizados da turma.',
              style: TextStyle(
                fontSize: AppFont.caption,
                color: Color(0xFF6B7280),
              ),
            ),
            const SizedBox(height: AppSpace.lg),
            Row(
              children: [
                const CircleAvatar(
                  radius: 18,
                  backgroundColor: Color(0xFFE0E7FF),
                  child: Icon(Icons.person_outline, color: Color(0xFF4F46E5)),
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.user.name,
                        style: const TextStyle(
                          fontSize: AppFont.caption,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(
                        _loadingPlans
                            ? 'Carregando turmas…'
                            : _planError != null
                            ? 'Não foi possível carregar as turmas'
                            : _planClasses.isEmpty
                            ? 'Nenhuma turma vinculada'
                            : _planClasses
                                .map((room) => room['nome'])
                                .join(', '),
                        style: const TextStyle(
                          fontSize: AppFont.micro,
                          color: Color(0xFF6B7280),
                        ),
                      ),
                    ],
                  ),
                ),
                OutlinedButton.icon(
                  onPressed: () => _selectPage(1),
                  icon: const Icon(Icons.auto_stories_outlined, size: 16),
                  label: const Text('Ver planos'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFF4F46E5),
                  ),
                ),
              ],
            ),
            TextButton.icon(
              onPressed: _loadingAnnouncements ? null : _loadPlans,
              icon: const Icon(Icons.refresh, size: 18),
              label: Text(
                _planError == null ? 'Atualizar mural' : 'Tentar novamente',
              ),
            ),
          ],
        ),
      ),
      const SizedBox(height: 22),
      LayoutBuilder(
        builder: (context, c) {
          final cols = c.maxWidth > 520 ? 2 : 1;
          return GridView(
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: cols,
              crossAxisSpacing: 16,
              mainAxisSpacing: 14,
              mainAxisExtent: 92,
            ),
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            children: [
              _smallMetric(
                'Planos publicados',
                '${_plans.where((p) => p['status'] == 'Publicado').length}',
                Icons.menu_book_outlined,
                const Color(0xFF4F46E5),
              ),
              _smallMetric(
                'Comunicados da turma',
                '${_announcements.length}',
                Icons.notifications_none,
                const Color(0xFF059669),
              ),
            ],
          );
        },
      ),
      const SizedBox(height: 20),
      _sectionCard(
        title: 'Planos de aula publicados',
        action: 'Ver todos',
        onAction: () => _selectPage(1),
        child: Column(
          children:
              _plans
                  .where((p) => p['status'] == 'Publicado')
                  .map(
                    (p) => ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const CircleAvatar(
                        backgroundColor: Color(0xFFEEF2FF),
                        child: Icon(
                          Icons.menu_book_outlined,
                          color: Color(0xFF4F46E5),
                        ),
                      ),
                      title: Text(
                        p['title'].toString(),
                        style: const TextStyle(
                          fontSize: AppFont.label,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      subtitle: Text(
                        _dotted([p['subject'], _displayDate(p['date'])]),
                        style: const TextStyle(
                          fontSize: AppFont.micro,
                          color: Color(0xFF6B7280),
                        ),
                      ),
                      trailing: const Icon(
                        Icons.chevron_right,
                        color: Color(0xFF9CA3AF),
                      ),
                      onTap: () => _previewPlan(p),
                    ),
                  )
                  .toList(),
        ),
      ),
      const SizedBox(height: AppSpace.lg),
      _sectionCard(
        title: 'Mural de Comunicados',
        action: 'Ver mural',
        onAction: () => _selectPage(5),
        child: Column(
          children:
              _announcements
                  .map(
                    (a) => ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const CircleAvatar(
                        radius: 18,
                        backgroundColor: Color(0xFFF5F3FF),
                        child: Icon(
                          Icons.notifications_none,
                          size: 18,
                          color: Color(0xFF7C3AED),
                        ),
                      ),
                      title: Text(
                        a['title']!,
                        style: const TextStyle(
                          fontSize: AppFont.caption,
                          fontWeight: FontWeight.w700,
                          color: _ink,
                        ),
                      ),
                      subtitle: Text(
                        '${a['body']}\n${_dotted([a['by'], _announcementAge(a)])}',
                        style: const TextStyle(
                          fontSize: AppFont.micro,
                          color: _muted,
                          height: 1.5,
                        ),
                      ),
                    ),
                  )
                  .toList(),
        ),
      ),
    ],
  );

  Widget _dashboardMetric(
    String title,
    String value,
    String note,
    IconData icon,
    Color color,
    VoidCallback onTap,
  ) => InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(24),
    child: Container(
      padding: const EdgeInsets.all(AppSpace.xl),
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
          Container(
            width: 48,
            height: 48,
            margin: const EdgeInsets.only(bottom: 14),
            decoration: BoxDecoration(
              color: color.withValues(alpha: .08),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Icon(icon, color: color, size: 24),
          ),
          Text(
            title,
            style: const TextStyle(
              fontSize: AppFont.subtitle,
              color: Color(0xFF111827),
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: TextStyle(
              fontSize: AppFont.headline,
              color: color,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: AppSpace.xs),
          Text(
            note,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: AppFont.label,
              color: Color(0xFF6B7280),
            ),
          ),
        ],
      ),
    ),
  );

  Widget _familyRoomFilter(bool plans) => Padding(
    padding: const EdgeInsets.only(top: 14),
    child: DropdownButtonFormField<int>(
      key: ValueKey(
        'room-$plans-${plans ? _familyPlanRoom : _familyNoticeRoom}',
      ),
      initialValue: (plans ? _familyPlanRoom : _familyNoticeRoom) ?? 0,
      isExpanded: true,
      decoration: InputDecoration(
        labelText: plans ? 'Turma dos planos' : 'Turma dos comunicados',
        border: const OutlineInputBorder(),
      ),
      items: [
        const DropdownMenuItem(value: 0, child: Text('Todas as turmas')),
        for (final room in _planClasses)
          DropdownMenuItem<int>(
            value: room['id'],
            child: Text(room['nome'], overflow: TextOverflow.ellipsis),
          ),
      ],
      onChanged:
          (id) => _refresh(() {
            if (plans) {
              _familyPlanRoom = id == 0 ? null : id;
            } else {
              _familyNoticeRoom = id == 0 ? null : id;
            }
          }),
    ),
  );
}
