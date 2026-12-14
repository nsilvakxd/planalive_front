import 'package:flutter/material.dart';
import '../theme/app_theme.dart';
import 'package:intl/intl.dart';

import '../services/notification_service.dart';

const _ink = Color(0xFF20253B);
const _muted = Color(0xFF6B7280);
const _indigo = Color(0xFF4F46E5);

/// "agora", "há 5 min", "há 3 h", "ontem às 14:20" ou a data.
String relativeTime(DateTime? when, {DateTime? now}) {
  if (when == null) return '';
  final reference = now ?? DateTime.now();
  final diff = reference.difference(when);
  if (diff.inMinutes < 1) return 'agora';
  if (diff.inMinutes < 60) return 'há ${diff.inMinutes} min';
  final today = DateTime(reference.year, reference.month, reference.day);
  final day = DateTime(when.year, when.month, when.day);
  if (day == today) return 'há ${diff.inHours} h';
  if (today.difference(day).inDays == 1) {
    return 'ontem às ${DateFormat('HH:mm').format(when)}';
  }
  return DateFormat('dd/MM/yyyy').format(when);
}

(IconData, Color) _look(String type) => switch (type) {
  'COMUNICADO' => (Icons.campaign_outlined, const Color(0xFF059669)),
  'PLANO_PUBLICADO' => (Icons.menu_book_outlined, _indigo),
  'PLANO_COMPARTILHADO' => (
    Icons.folder_shared_outlined,
    const Color(0xFF7C3AED),
  ),
  'ACESSO_REVOGADO' ||
  'VINCULO_REVOGADO' ||
  'TITULARIDADE_REVOGADA' ||
  'SUBSTITUICAO_ENCERRADA' => (
    Icons.person_remove_outlined,
    const Color(0xFFDC2626),
  ),
  _ => (Icons.how_to_reg_outlined, const Color(0xFF0E7490)),
};

class NotificationBell extends StatelessWidget {
  const NotificationBell({
    super.key,
    required this.unread,
    required this.onPressed,
  });

  final int unread;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final label =
        unread == 0
            ? 'Avisos'
            : unread == 1
            ? 'Avisos: 1 não lido'
            : 'Avisos: $unread não lidos';
    return Semantics(
      button: true,
      label: label,
      child: ExcludeSemantics(
        child: IconButton(
          tooltip: label,
          onPressed: onPressed,
          icon: Badge(
            isLabelVisible: unread > 0,
            label: unread > 0 ? Text(unread > 99 ? '99+' : '$unread') : null,
            child: Icon(
              unread > 0
                  ? Icons.notifications_active_outlined
                  : Icons.notifications_none_outlined,
              color: _muted,
            ),
          ),
        ),
      ),
    );
  }
}

/// Painel de avisos. Mantém a última lista conhecida quando o servidor não responde.
class NotificationPanel extends StatefulWidget {
  const NotificationPanel({
    super.key,
    required this.load,
    required this.markRead,
    required this.markAllRead,
    required this.onOpen,
    required this.onChanged,
    this.initial,
  });

  final Future<NotificationInbox> Function() load;
  final Future<void> Function(AppNotification item) markRead;
  final Future<void> Function() markAllRead;
  final void Function(AppNotification item) onOpen;
  final void Function(NotificationInbox inbox) onChanged;
  final NotificationInbox? initial;

  @override
  State<NotificationPanel> createState() => _NotificationPanelState();
}

class _NotificationPanelState extends State<NotificationPanel> {
  NotificationInbox? _inbox;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _inbox = widget.initial;
    _refresh();
  }

  Future<void> _refresh() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final inbox = await widget.load();
      if (!mounted) return;
      setState(() => _inbox = inbox);
      widget.onChanged(inbox);
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _apply(NotificationInbox inbox) {
    setState(() => _inbox = inbox);
    widget.onChanged(inbox);
  }

  Future<void> _open(AppNotification item) async {
    final inbox = _inbox;
    if (!item.read && inbox != null) {
      _apply(
        inbox.copyWith(
          unread: (inbox.unread - 1).clamp(0, inbox.unread),
          items: [
            for (final other in inbox.items)
              other.id == item.id ? other.markedRead() : other,
          ],
        ),
      );
      // A navegação não espera a confirmação; se falhar, o aviso volta como não lido na próxima atualização.
      widget.markRead(item).catchError((_) {});
    }
    Navigator.of(context).pop();
    widget.onOpen(item);
  }

  Future<void> _markAll() async {
    final inbox = _inbox;
    if (inbox == null) return;
    try {
      await widget.markAllRead();
      if (!mounted) return;
      _apply(
        inbox.copyWith(
          unread: 0,
          items: [for (final item in inbox.items) item.markedRead()],
        ),
      );
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    }
  }

  @override
  Widget build(BuildContext context) {
    final inbox = _inbox;
    final items = inbox?.items ?? const <AppNotification>[];
    return Dialog(
      alignment: Alignment.topRight,
      insetPadding: const EdgeInsets.fromLTRB(16, 56, 16, 16),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440, maxHeight: 600),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 8, 6),
              child: Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Avisos',
                      style: TextStyle(
                        fontSize: AppFont.subtitle,
                        fontWeight: FontWeight.w800,
                        color: _ink,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed:
                        (inbox?.unread ?? 0) > 0 && !_loading ? _markAll : null,
                    child: const Text('Marcar todos como lidos'),
                  ),
                  IconButton(
                    tooltip: 'Fechar',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close, size: 20),
                  ),
                ],
              ),
            ),
            if (_loading) const LinearProgressIndicator(minHeight: 2),
            if (_error != null)
              Container(
                margin: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFFBEB),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFFFDE68A)),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.cloud_off_outlined,
                      size: 18,
                      color: Color(0xFFB45309),
                    ),
                    const SizedBox(width: AppSpace.sm),
                    Expanded(
                      child: Text(
                        inbox == null
                            ? _error!
                            : '$_error A lista abaixo pode estar desatualizada.',
                        style: const TextStyle(
                          fontSize: AppFont.caption,
                          color: _ink,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: _loading ? null : _refresh,
                      child: const Text('Tentar novamente'),
                    ),
                  ],
                ),
              ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.only(bottom: AppSpace.md),
                children: [
                  if (inbox != null && items.isEmpty)
                    const Padding(
                      padding: EdgeInsets.fromLTRB(24, 28, 24, 28),
                      child: Column(
                        children: [
                          Icon(
                            Icons.notifications_none_outlined,
                            size: 34,
                            color: Color(0xFFC7D2FE),
                          ),
                          SizedBox(height: 10),
                          Text(
                            'Nenhum aviso por enquanto.',
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              color: _ink,
                            ),
                          ),
                          SizedBox(height: AppSpace.xs),
                          Text(
                            'Publicações, comunicados e mudanças de acesso aparecem aqui.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: AppFont.caption,
                              color: _muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ...items.map(_tile),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _tile(AppNotification item) {
    final (icon, color) = _look(item.type);
    return InkWell(
      onTap: () => _open(item),
      child: Container(
        color: item.read ? null : const Color(0xFFF5F7FF),
        padding: const EdgeInsets.fromLTRB(18, 12, 18, 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            CircleAvatar(
              radius: 17,
              backgroundColor: color.withValues(alpha: 0.1),
              child: Icon(icon, size: 18, color: color),
            ),
            const SizedBox(width: AppSpace.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.title,
                    style: TextStyle(
                      fontSize: AppFont.label,
                      color: _ink,
                      fontWeight: item.read ? FontWeight.w600 : FontWeight.w800,
                    ),
                  ),
                  if (item.message.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      item.message,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: AppFont.caption,
                        height: 1.4,
                        color: _muted,
                      ),
                    ),
                  ],
                  const SizedBox(height: AppSpace.xs),
                  Text(
                    relativeTime(item.createdAt),
                    style: const TextStyle(
                      fontSize: AppFont.micro,
                      color: AppColors.subtle,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
            if (!item.read)
              Semantics(
                label: 'Não lido',
                child: Container(
                  width: 9,
                  height: 9,
                  margin: const EdgeInsets.only(top: 6, left: AppSpace.sm),
                  decoration: const BoxDecoration(
                    color: _indigo,
                    shape: BoxShape.circle,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Situação da entrega de avisos, exibida no painel do administrador.
class DeliveryQueueCard extends StatefulWidget {
  const DeliveryQueueCard({
    super.key,
    required this.queue,
    required this.onRetry,
  });

  final DeliveryQueue queue;

  /// Reenvia o item e atualiza a fila; erros são relançados para o cartão exibir.
  final Future<void> Function(DeliveryFailure failure) onRetry;

  @override
  State<DeliveryQueueCard> createState() => _DeliveryQueueCardState();
}

class _DeliveryQueueCardState extends State<DeliveryQueueCard> {
  final _retrying = <String>{};
  String? _error;

  Future<void> _retry(DeliveryFailure failure) async {
    final key = '${failure.channel}-${failure.id}';
    setState(() {
      _retrying.add(key);
      _error = null;
    });
    try {
      await widget.onRetry(failure);
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    } finally {
      if (mounted) setState(() => _retrying.remove(key));
    }
  }

  @override
  Widget build(BuildContext context) {
    final queue = widget.queue;
    final healthy = queue.failures == 0;
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: healthy ? Colors.white : const Color(0xFFFFF7ED),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(
          color: healthy ? const Color(0xFFF3F4F6) : const Color(0xFFFED7AA),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 18,
                backgroundColor:
                    healthy ? const Color(0xFFF0FDF4) : const Color(0xFFFFEDD5),
                child: Icon(
                  healthy
                      ? Icons.mark_email_read_outlined
                      : Icons.error_outline,
                  size: 19,
                  color:
                      healthy
                          ? const Color(0xFF15803D)
                          : const Color(0xFFC2410C),
                ),
              ),
              const SizedBox(width: AppSpace.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      healthy
                          ? 'Entrega de avisos em dia'
                          : queue.failures == 1
                          ? '1 entrega não concluída'
                          : '${queue.failures} entregas não concluídas',
                      style: const TextStyle(
                        fontSize: AppFont.body,
                        fontWeight: FontWeight.w800,
                        color: _ink,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Aguardando distribuição: ${queue.pending} · '
                      'E-mails na fila: ${queue.pendingEmails} · '
                      'E-mails enviados: ${queue.sentEmails}',
                      style: const TextStyle(
                        fontSize: AppFont.caption,
                        color: _muted,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(
                _error!,
                style: const TextStyle(
                  fontSize: AppFont.caption,
                  color: Color(0xFFC2410C),
                ),
              ),
            ),
          for (final failure in queue.recentFailures) ...[
            const Divider(height: 24),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        failure.title,
                        style: const TextStyle(
                          fontSize: AppFont.label,
                          fontWeight: FontWeight.w700,
                          color: _ink,
                        ),
                      ),
                      Text(
                        [
                          failure.email
                              ? 'E-mail para ${failure.recipient ?? 'destinatário removido'}'
                              : 'Distribuição na aplicação',
                          failure.attempts == 1
                              ? '1 tentativa'
                              : '${failure.attempts} tentativas',
                        ].join(' · '),
                        style: const TextStyle(
                          fontSize: AppFont.caption,
                          color: _muted,
                        ),
                      ),
                      if (failure.error != null)
                        Text(
                          failure.error!,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: AppFont.caption,
                            color: Color(0xFFC2410C),
                          ),
                        ),
                    ],
                  ),
                ),
                TextButton.icon(
                  onPressed:
                      _retrying.contains('${failure.channel}-${failure.id}')
                          ? null
                          : () => _retry(failure),
                  icon: const Icon(Icons.refresh, size: 16),
                  label: const Text('Reenviar'),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
