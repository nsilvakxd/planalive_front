part of '../home_page.dart';

extension _NotificationsPart on _HomePageState {
  Future<void> _refreshInbox() async {
    try {
      final inbox = await _notificationService.inbox(widget.user);
      if (mounted) _applyInbox(inbox);
    } catch (_) {
      // Mantém o último estado conhecido; o painel de avisos informa a falha quando aberto.
    }
  }

  void _applyInbox(NotificationInbox inbox) {
    final fresh =
        inbox.items
            .where((n) => !n.read && !_knownNotificationIds.contains(n.id))
            .toList();
    final primed = _inboxPrimed;
    final newAnnouncements =
        inbox.unreadAnnouncements - (_inbox?.unreadAnnouncements ?? 0);
    _knownNotificationIds.addAll(inbox.items.map((n) => n.id));
    _inboxPrimed = true;
    _refresh(() => _inbox = inbox);
    if (!primed) return;
    // Uma única mensagem por atualização, para não interromper quem está trabalhando.
    final total = fresh.length + math.max(0, newAnnouncements);
    if (total == 1 && fresh.length == 1) {
      _notice('Novo aviso: ${fresh.single.title}');
    } else if (total == 1) {
      _notice('Novo comunicado no mural.');
    } else if (total > 1) {
      _notice('$total novidades: veja o sino e o mural de comunicados.');
    }
    bool any(bool Function(String type) test) => fresh.any((n) => test(n.type));
    // Vínculos e publicações mudam o que o usuário pode ver: recarrega turmas e planos.
    if (any(
      (t) =>
          t == 'PLANO_PUBLICADO' ||
          t.startsWith('VINCULO_') ||
          t.startsWith('TITULARIDADE_') ||
          t.startsWith('SUBSTITUICAO_') ||
          t.startsWith('ACESSO_'),
    )) {
      unawaited(_loadPlans());
    }
    if (_staffLibrary &&
        any((t) => t == 'PLANO_COMPARTILHADO' || t.startsWith('ACESSO_'))) {
      unawaited(_refreshShared());
    }
    if (inbox.unreadAnnouncements != _unreadAnnouncements) {
      unawaited(_loadAnnouncements(silent: true));
    }
  }

  Future<void> _openNotifications() => _once(
    'notifications',
    () => showDialog<void>(
      context: context,
      builder:
          (_) => NotificationPanel(
            initial: _inbox,
            load: () => _notificationService.inbox(widget.user),
            markRead:
                (item) => _notificationService.markRead(widget.user, item.id),
            markAllRead: () => _notificationService.markAllRead(widget.user),
            onChanged: (inbox) {
              if (mounted) _applyInbox(inbox);
            },
            onOpen: _openNotification,
          ),
    ),
  );

  Future<void> _openNotification(AppNotification item) async {
    switch (item.type) {
      case 'COMUNICADO':
        _selectPage(5);
      case 'PLANO_PUBLICADO' when _family:
        Map<String, dynamic>? find() =>
            _plans.where((p) => p['id'] == item.referenceId).firstOrNull;
        if (find() == null) await _loadPlans();
        if (!mounted) return;
        final plan = find();
        if (plan == null) {
          _notice('Este plano não está mais disponível.');
        } else {
          _previewPlan(plan);
        }
      case 'PLANO_PUBLICADO' ||
          'PLANO_COMPARTILHADO' ||
          'ACESSO_CONCEDIDO' ||
          'ACESSO_REVOGADO':
        _selectPage(1);
      case String type
          when type.startsWith('TITULARIDADE_') ||
              type.startsWith('SUBSTITUICAO_'):
        _selectPage(_canAccessPage(2) ? 2 : 0);
      default:
        _selectPage(0);
    }
  }

  Widget _deliveryCard(DeliveryQueue queue) => DeliveryQueueCard(
    queue: queue,
    onRetry: (failure) async {
      await _notificationService.retry(widget.user, failure);
      await _refreshInbox();
    },
  );

  Widget _bell() => NotificationBell(
    unread: _inbox?.unread ?? 0,
    onPressed: _openNotifications,
  );
}
