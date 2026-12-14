import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import '../widgets/planalive_logo.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:printing/printing.dart';
import '../model/auth_user.dart';
import '../services/admin_user_service.dart';
import '../services/auth_service.dart';
import '../services/editor_backup.dart';
import '../services/user_message.dart';
import '../services/lesson_plan_service.dart';
import '../services/lesson_plan_pdf_service.dart';
import '../services/lesson_plan_docx_service.dart';
import '../services/notification_service.dart';
import '../services/bncc_catalog_service.dart';
import '../model/bncc_tags.dart';
import 'bncc_page.dart';
import 'activity_report_page.dart';
import '../widgets/account_email_fields.dart';
import '../widgets/bncc_reference.dart';
import '../widgets/rich_block_field.dart';
import '../widgets/image_block_editor.dart';
import '../widgets/plan_block_image.dart';
import '../widgets/planning_range_picker.dart';
import '../widgets/notification_center.dart';

const _ink = Color(0xFF20253B);
const _muted = Color(0xFF777C8C);
const _purple = Color(0xFF6558D3);

const _passwordCriteria =
    'Use de 8 a 100 caracteres. A senha não pode conter apenas espaços. '
    'Maiúsculas, números e símbolos são opcionais.';
const _widerDialog = 190.0;

bool _validInitialPassword(String password) =>
    password.length >= 8 &&
    password.length <= 100 &&
    password.trim().isNotEmpty;

Widget _passwordGuidance(BuildContext context) => Padding(
  padding: const EdgeInsets.only(top: 12, bottom: 8),
  child: Align(
    alignment: AlignmentDirectional.centerStart,
    child: Text(
      _passwordCriteria,
      style: Theme.of(context).textTheme.bodySmall,
    ),
  ),
);

const _classLifecycleLabels = {
  'PLANEJADA': 'Planejada',
  'ATIVA': 'Ativa',
  'ENCERRADA': 'Encerrada',
  'ARQUIVADA': 'Arquivada',
};

String _displayDate(Object? value) {
  final raw = value?.toString() ?? '';
  final date = DateTime.tryParse(raw);
  return date == null ? raw : DateFormat('dd/MM/yyyy').format(date);
}

class HomePage extends StatefulWidget {
  const HomePage({super.key, required this.user, required this.onLogout});

  final AuthUser user;
  final VoidCallback onLogout;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  int _page = 0;
  int? _familyPlanRoom, _familyNoticeRoom;
  late final String _role = widget.user.profileLabel;
  bool _drawerMode = false;
  String _planSearch = '';
  String _planStatusFilter = 'Todos';
  String _announcementSearch = '';
  String _announcementFilter = 'Todos';
  final List<Map<String, dynamic>> _plans = [];
  final List<Map<String, dynamic>> _planClasses = [];
  final List<Map<String, dynamic>> _registeredTeachers = [];
  final List<Map<String, String>> _announcements = [];
  final List<Map<String, String>> _classes = [];
  final List<Map<String, String>> _teachers = [];
  final List<Map<String, String>> _guardians = [];
  final List<Map<String, String>> _guardianAudit = [];
  final _nav = const [
    ('Dashboard', Icons.dashboard_outlined),
    ('Planos de Aula', Icons.menu_book_outlined),
    ('Minhas Turmas', Icons.school_outlined),
    ('Docentes', Icons.badge_outlined),
    ('Gerenciar Responsáveis', Icons.people_alt_outlined),
    ('Comunicados', Icons.notifications_none_outlined),
    ('Relatório de Docentes', Icons.description_outlined),
  ];
  final _adminUserService = AdminUserService();
  final _lessonPlanService = LessonPlanService();
  final _lessonPlanPdfService = LessonPlanPdfService();
  final _bnccCatalogService = BnccCatalogService();
  bool _loadingTeachers = false;
  bool _loadingPlans = false;
  int? get _studentCount {
    if (_loadingPlans || _planError != null) return null;
    var count = 0;
    for (final room in _planClasses) {
      final students = room['quantidadeAlunos'];
      if (students is! num) return null;
      count += students.toInt();
    }
    return count;
  }

  bool _loadingAnnouncements = false;
  Timer? _announcementPolling;

  int get _unreadAnnouncements =>
      _announcements.where((a) => a['read'] == 'false').length;

  final _notificationService = NotificationService();
  NotificationInbox? _inbox;
  Timer? _inboxPolling;
  final _knownNotificationIds = <int>{};
  bool _inboxPrimed = false;

  void _selectPage(int page) {
    setState(() => _page = page);
    if (_family || page == 5) unawaited(_loadAnnouncements());
    if (page == 1 && _staffLibrary) unawaited(_refreshShared());
  }

  @override
  void dispose() {
    _announcementPolling?.cancel();
    _inboxPolling?.cancel();
    _editorPresence?.cancel();
    super.dispose();
  }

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
    setState(() => _inbox = inbox);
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
      setState(() => a['read'] = 'true');
      unawaited(_refreshInbox());
    },
  );

  String? _teacherError;
  String? _planError;

  @override
  void initState() {
    super.initState();
    _loadPlans();
    if (!_family) _loadAnnouncements();
    unawaited(_refreshInbox());
    _inboxPolling = Timer.periodic(
      const Duration(seconds: 20),
      (_) => unawaited(_refreshInbox()),
    );
    if (_staffLibrary) {
      unawaited(_refreshShared());
      _announcementPolling = Timer.periodic(const Duration(seconds: 10), (_) {
        if (_page == 1 || _previewRoute != null) unawaited(_refreshShared());
      });
    }
    if (widget.user.profile == 'RESPONSAVEL') {
      _announcementPolling = Timer.periodic(
        const Duration(seconds: 30),
        (_) => unawaited(_loadAnnouncements(silent: true)),
      );
    }
    if (widget.user.profile == 'ADMIN') {
      _loadTeachers();
    }
    if (_canAccessPage(4)) {
      _loadGuardians();
    }
  }

  bool get _family => widget.user.profile == 'RESPONSAVEL';
  Future<void>? _refreshing;
  DialogRoute<void>? _previewRoute;
  Object? _previewId;

  Future<void> _loadPlans() =>
      _family
          ? _refreshing ??= _fetchPlans().whenComplete(() => _refreshing = null)
          : _fetchPlans();

  Future<void> _fetchPlans() async {
    if (mounted) {
      setState(() {
        if (_family) _loadingAnnouncements = true;
        _loadingPlans = !_family || _planClasses.isEmpty;
        if (!_family) _planError = null;
      });
    }
    try {
      final results = await Future.wait([
        _lessonPlanService.list(widget.user),
        _lessonPlanService.listClasses(widget.user),
        if (_family) _lessonPlanService.listAnnouncements(widget.user),
      ], eagerError: true);
      if (mounted) {
        setState(() {
          _planError = null;
          final rooms =
              results[1].map((room) => room['id']).whereType<int>().toSet();
          if (_family) {
            if (!rooms.contains(_familyPlanRoom)) _familyPlanRoom = null;
            if (!rooms.contains(_familyNoticeRoom)) _familyNoticeRoom = null;
          }
          _plans
            ..clear()
            ..addAll(
              results[0].where(
                (p) =>
                    !_family ||
                    (p['status'] == 'Publicado' &&
                        rooms.contains(p['salaAulaId'])),
              ),
            );
          if (_family) {
            _replaceAnnouncements(
              results[2].where(
                (a) =>
                    rooms.contains(a['salaAulaId']) &&
                    (a['responsavelId'] == null ||
                        a['responsavelId'] == widget.user.id),
              ),
            );
          }
          _planClasses
            ..clear()
            ..addAll(results[1]);
          _classes
            ..clear()
            ..addAll(
              results[1].map(
                (room) => {
                  'id': '${room['id']}',
                  'name': '${room['nome']}',
                  'school': '${room['unidadeEscolar'] ?? ''}',
                  'period':
                      '${room['inicioLetivo'] ?? '—'} / ${room['fimLetivo'] ?? '—'}',
                  'lifecycleStatus': '${room['statusCicloVida'] ?? ''}',
                  'start': '${room['inicioLetivo'] ?? ''}',
                  'end': '${room['fimLetivo'] ?? ''}',
                  'titularId': '${room['titularId'] ?? ''}',
                  'students': '${room['quantidadeAlunos'] ?? '—'}',
                  'teacher': '${room['docenteTitular'] ?? 'Sem titular'}',
                  'substitute': '',
                  'guardians': '—',
                },
              ),
            );
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _planError = error.toString();
          if (_family) {
            _planError = 'Não foi possível atualizar o mural. Tente novamente.';
            _familyPlanRoom = null;
            _familyNoticeRoom = null;
            _plans.clear();
            _planClasses.clear();
            _classes.clear();
            _announcements.clear();
          }
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          if (_family) _loadingAnnouncements = false;
          _loadingPlans = false;
        });
        final route = _previewRoute;
        if (_family &&
            route != null &&
            route.isActive &&
            !_plans.any((p) => p['id'] == _previewId)) {
          route.navigator?.removeRoute(route);
        }
      }
    }
  }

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
    setState(() => _loadingAnnouncements = true);
    try {
      final rows = await _lessonPlanService.listAnnouncements(widget.user);
      if (!mounted) return;
      setState(() => _replaceAnnouncements(rows));
    } catch (error) {
      if (mounted && !silent) {
        _notice(
          'Não foi possível carregar os comunicados. ${userMessage(error)}',
        );
      }
    } finally {
      if (mounted) setState(() => _loadingAnnouncements = false);
    }
  }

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
            insetPadding: const EdgeInsets.all(16),
            clipBehavior: Clip.antiAlias,
            child: SizedBox(
              width: 850,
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

  Future<void> _loadTeachers() async {
    setState(() {
      _loadingTeachers = true;
      _teacherError = null;
    });
    try {
      final teachers = await _adminUserService.listTeachers(widget.user);
      if (mounted) {
        setState(
          () =>
              _teachers
                ..clear()
                ..addAll(teachers),
        );
      }
    } catch (error) {
      if (mounted) setState(() => _teacherError = error.toString());
    } finally {
      if (mounted) setState(() => _loadingTeachers = false);
    }
  }

  Future<void> _loadGuardians() async {
    try {
      final rows = await _adminUserService.listGuardians(widget.user);
      if (!mounted) return;
      setState(() {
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
        setState(() {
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

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        final wide = box.maxWidth >= 900;
        _drawerMode = !wide;
        final shell = Scaffold(
          backgroundColor: const Color(0xFFF9FAFB),
          drawer: wide ? null : Drawer(child: _sidebar()),
          body: Row(
            children: [
              if (wide) SizedBox(width: 256, child: _sidebar()),
              Expanded(
                child: Column(
                  children: [
                    if (!wide)
                      SafeArea(
                        bottom: false,
                        child: ColoredBox(
                          color: Colors.white,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 2,
                            ),
                            child: Row(
                              children: [
                                if (!wide)
                                  Builder(
                                    builder:
                                        (context) => IconButton(
                                          onPressed:
                                              () =>
                                                  Scaffold.of(
                                                    context,
                                                  ).openDrawer(),
                                          tooltip: 'Abrir menu',
                                          icon: Badge(
                                            isLabelVisible:
                                                _unreadAnnouncements > 0,
                                            child: const Icon(Icons.menu),
                                          ),
                                        ),
                                  ),
                                const Spacer(),
                                _bell(),
                              ],
                            ),
                          ),
                        ),
                      ),
                    // Na tela larga, o sino fica no canto superior direito do conteúdo, como na tela estreita.
                    if (wide)
                      Align(
                        alignment: Alignment.topCenter,
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 1216),
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(32, 10, 24, 0),
                            child: Row(children: [const Spacer(), _bell()]),
                          ),
                        ),
                      ),
                    Expanded(
                      child: Align(
                        alignment: Alignment.topCenter,
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 1216),
                          child: Padding(
                            padding: EdgeInsets.fromLTRB(
                              wide ? 32 : 18,
                              wide ? 0 : 10,
                              wide ? 32 : 18,
                              18,
                            ),
                            child: _pageBody(box.maxWidth),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
        return shell;
      },
    );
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

  Widget _sidebar() => Material(
    color: Colors.white,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(24, 24, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const PlanAliveLogo(horizontal: true),
          const SizedBox(height: 30),
          Expanded(
            child: ListView(
              padding: EdgeInsets.zero,
              children: [
                ...List.generate(_nav.length, (i) {
                  if (!_canAccessPage(i)) return const SizedBox.shrink();
                  final selected = i == _page;
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: ListTile(
                      dense: true,
                      minLeadingWidth: 20,
                      horizontalTitleGap: 12,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 14,
                      ),
                      visualDensity: const VisualDensity(vertical: 1),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      selected: selected,
                      selectedTileColor: const Color(0xFFEEF2FF),
                      leading: Icon(
                        _nav[i].$2,
                        size: 19,
                        color:
                            selected
                                ? const Color(0xFF4F46E5)
                                : const Color(0xFF9CA3AF),
                      ),
                      title: Text(
                        _nav[i].$1,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight:
                              selected ? FontWeight.w700 : FontWeight.w600,
                          color:
                              selected
                                  ? const Color(0xFF4338CA)
                                  : const Color(0xFF6B7280),
                        ),
                      ),
                      trailing:
                          i == 5 && _unreadAnnouncements > 0
                              ? Semantics(
                                label:
                                    '$_unreadAnnouncements comunicados não lidos',
                                child: ExcludeSemantics(
                                  child: Badge.count(
                                    count: _unreadAnnouncements,
                                  ),
                                ),
                              )
                              : selected
                              ? const Icon(
                                Icons.chevron_right,
                                size: 16,
                                color: Color(0xFF818CF8),
                              )
                              : null,
                      onTap: () {
                        _selectPage(i);
                        if (_drawerMode) Navigator.maybePop(context);
                      },
                    ),
                  );
                }),
              ],
            ),
          ),
          const SizedBox(height: 14),
          const Divider(height: 1),
          const SizedBox(height: 12),
          Row(
            children: [
              CircleAvatar(
                radius: 18,
                backgroundColor: Color(0xFFE0E7FF),
                child: Text(
                  widget.user.email.trim().isEmpty
                      ? '?'
                      : widget.user.email.trim().characters.first.toUpperCase(),
                  style: const TextStyle(
                    color: Color(0xFF4338CA),
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.user.name,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: _ink,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(
                      _role.toUpperCase(),
                      style: const TextStyle(
                        fontSize: 8,
                        color: Color(0xFF4F46E5),
                        fontWeight: FontWeight.w800,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Sair',
                onPressed: widget.onLogout,
                icon: const Icon(
                  Icons.logout,
                  size: 17,
                  color: Color(0xFFEF4444),
                ),
              ),
            ],
          ),
        ],
      ),
    ),
  );

  Widget _pageBody(double width) {
    if (!_canAccessPage(_page)) {
      return const Center(
        child: Text('Seu perfil não tem acesso a esta área.'),
      );
    }
    if (_page == 1) return _plansPage();
    if (_page == 2) return _classesPage();
    if (_page == 3) return _teachersPage();
    if (_page == 4) return _guardiansPage();
    if (_page == 5) return _announcementsPage();
    if (_page == 6) {
      return ActivityReportPage(user: widget.user, metric: _smallMetric);
    }
    return _dashboard(width);
  }

  bool _canAccessPage(int index) => switch (widget.user.profile) {
    'ADMIN' => true,
    'DOCENTE_TITULAR' ||
    'DOCENTE_SUBSTITUTO' => const {0, 1, 2, 4, 5}.contains(index),
    'DOCENTE_AUXILIAR' => const {0, 1, 2, 4, 5}.contains(index),
    'RESPONSAVEL' => const {0, 1, 5}.contains(index),
    _ => false,
  };

  bool get _canManageClasses => widget.user.profile == 'ADMIN';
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
                    'Bem-vindo, ${widget.user.name}',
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
                          fontSize: 13,
                          color: Color(0xFF6B7280),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFEEF2FF),
                          borderRadius: BorderRadius.circular(5),
                          border: Border.all(color: const Color(0xFFC7D2FE)),
                        ),
                        child: Text(
                          _role.toUpperCase(),
                          style: const TextStyle(
                            fontSize: 9,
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
                () => setState(() => _page = 1),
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
                  () => setState(() => _page = 2),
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
                          fontSize: 18,
                          color: Color(0xFF111827),
                          fontWeight: FontWeight.w700,
                        ),
                      ),

                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFEEF2FF),
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(color: const Color(0xFFC7D2FE)),
                        ),
                        child: Text(
                          '${_announcements.length} comunicados',
                          style: const TextStyle(
                            fontSize: 10,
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
                          fontSize: 12,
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
                                      horizontal: 8,
                                      vertical: 3,
                                    ),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFFEEF2FF),
                                      borderRadius: BorderRadius.circular(5),
                                    ),
                                    child: Text(
                                      _audienceLabel(a).toUpperCase(),
                                      style: const TextStyle(
                                        fontSize: 8,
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
                                        fontSize: 10,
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
                                  fontSize: 15,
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
                                  fontSize: 12,
                                  height: 1.5,
                                  color: Color(0xFF4B5563),
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                _announcementAge(a),
                                style: const TextStyle(
                                  fontSize: 10,
                                  color: Color(0xFF9CA3AF),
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
                  fontSize: 9,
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
                fontSize: 27,
                fontWeight: FontWeight.w900,
                color: Color(0xFF111827),
              ),
            ),
            const SizedBox(height: 5),
            const Text(
              'Uma janela para acompanhar as atividades e os aprendizados da turma.',
              style: TextStyle(fontSize: 12, color: Color(0xFF6B7280)),
            ),
            const SizedBox(height: 16),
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
                          fontSize: 12,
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
                          fontSize: 10,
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
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      subtitle: Text(
                        '${p['subject']} · ${_displayDate(p['date'])}',
                        style: const TextStyle(
                          fontSize: 10,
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
      const SizedBox(height: 16),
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
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: _ink,
                        ),
                      ),
                      subtitle: Text(
                        '${a['body']}\n${a['by']} · ${_announcementAge(a)}',
                        style: const TextStyle(
                          fontSize: 10,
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
      padding: const EdgeInsets.all(24),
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
              fontSize: 17,
              color: Color(0xFF111827),
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: TextStyle(
              fontSize: 23,
              color: color,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            note,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 13, color: Color(0xFF6B7280)),
          ),
        ],
      ),
    ),
  );
  Widget _sectionCard({
    required String title,
    required Widget child,
    String? action,
    VoidCallback? onAction,
  }) => Material(
    color: Colors.white,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(16),
      side: const BorderSide(color: Color(0xFFEDEDF3)),
    ),
    child: Padding(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: _ink,
                  ),
                ),
              ),
              if (action != null)
                TextButton(
                  onPressed: onAction,
                  child: Text(
                    action,
                    style: const TextStyle(fontSize: 11, color: _purple),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          child,
        ],
      ),
    ),
  );

  Widget _status(String text) {
    final positive =
        text == 'Publicado' ||
        text == 'Finalizado' ||
        text == 'Ativo' ||
        text == 'Novo';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: positive ? const Color(0xFFEAF7F1) : const Color(0xFFFFF4E6),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 9,
          fontWeight: FontWeight.w700,
          color: positive ? const Color(0xFF25855F) : const Color(0xFFAF741D),
        ),
      ),
    );
  }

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
          (id) => setState(() {
            if (plans) {
              _familyPlanRoom = id == 0 ? null : id;
            } else {
              _familyNoticeRoom = id == 0 ? null : id;
            }
          }),
    ),
  );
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
              const SizedBox(height: 8),
              Text(
                guardian
                    ? 'Planos compartilhados com sua família.'
                    : 'Crie, compartilhe com a equipe e publique os planejamentos das turmas.',
                style: const TextStyle(
                  fontSize: 14,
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
                label: const Text('Importar Portfólio do Titular'),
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
                label: const Text('Novo Plano Semanal'),
                style: _pageActionStyle(color: const Color(0xFF1A73E8)),
              ),
          ],
        ),
        if (guardian) _familyRoomFilter(true),
        const SizedBox(height: 28),
        Container(
          padding: const EdgeInsets.all(8),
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
                      fontSize: 14,
                      color: Color(0xFF6B7280),
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  onChanged: (v) => setState(() => _planSearch = v),
                ),
              ),
              if (!guardian)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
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
                          (value) => setState(
                            () => _planStatusFilter = value ?? 'Todos',
                          ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        if (_staffLibrary) ...[
          const SizedBox(height: 32),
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
              const SizedBox(width: 12),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Planos Compartilhados',
                      style: TextStyle(
                        fontSize: 19,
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
        const SizedBox(height: 32),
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
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    guardian
                        ? 'Planos publicados da turma'
                        : 'Meu Acervo Pessoal & Importações',
                    style: const TextStyle(
                      fontSize: 19,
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
                          padding: const EdgeInsets.all(32),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(color: const Color(0xFFE5E7EB)),
                          ),
                          child:
                              _loadingPlans
                                  ? const CircularProgressIndicator()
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
                                      const SizedBox(height: 12),
                                      OutlinedButton.icon(
                                        onPressed: _loadPlans,
                                        icon: const Icon(Icons.refresh),
                                        label: const Text('Tentar novamente'),
                                      ),
                                    ],
                                  )
                                  : Text(
                                    guardian
                                        ? 'Nenhum plano publicado foi compartilhado com esta família.'
                                        : 'Cadastre um novo plano',
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(
                                      color: Color(0xFF6B7280),
                                    ),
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

  final _shared = <Map<String, dynamic>>[];
  ModalRoute<bool>? _delegatedEditor;
  Object? _delegatedId;
  // Editor aberto: renovação de presença, aviso de revogação e plano em edição.
  Timer? _editorPresence;
  VoidCallback? _delegatedRevoked;
  int? _editingPlanId;
  bool _sharedError = false;
  int _sharedRequest = 0;
  bool get _staffLibrary =>
      _canManageClasses || widget.user.profile.startsWith('DOCENTE_');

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
    setState(() {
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
                      width: 460,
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
      const SizedBox(height: 12),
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
                    fontSize: 16,
                  ),
                ),
                Text(
                  "${item['class']} · ${item['author']} · ${item['status']}",
                ),
                if (_lastChange(item) != null)
                  Text(
                    _lastChange(item)!,
                    style: const TextStyle(
                      fontSize: 12,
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
                          ? 'Sobre revisão'
                          : 'Elaboração',
                    ),
                    const SizedBox(height: 5),
                    const Text(
                      'ACERVO PESSOAL',
                      style: TextStyle(
                        fontSize: 8,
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
                fontSize: 19,
                fontWeight: FontWeight.w900,
                height: 1.15,
                letterSpacing: -.4,
                color: Color(0xFF111827),
              ),
            ),
            const Spacer(),
            const Divider(color: Color(0xFFF3F4F6)),
            const SizedBox(height: 12),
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
                        ? '${p['class']} · alterado por ${p['updatedBy']}'
                        : '${_displayDate(p['date'])} · ${p['class']}',
                    style: const TextStyle(
                      fontSize: 9,
                      color: Color(0xFF9CA3AF),
                      fontWeight: FontWeight.w800,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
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
                    tooltip: 'Duplicar Plano',
                    onPressed: () => _duplicatePlan(p),
                    icon: const Icon(
                      Icons.copy_outlined,
                      size: 18,
                      color: Color(0xFF9CA3AF),
                    ),
                  ),
                if (_role == 'Administrador' || _role == 'Docente Titular')
                  IconButton(
                    tooltip: 'Excluir Plano',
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

  Widget _classesPage() => ListView(
    padding: EdgeInsets.zero,
    children: [
      _pageHeading(
        'Estrutura de Turmas',
        'Gerencie as salas de aula, docentes titulares, auxiliares e substitutos.',
        _canManageClasses ? 'Cadastrar Turma' : null,
        _canManageClasses ? Icons.add : null,
        _canManageClasses ? _createClass : null,
      ),
      const SizedBox(height: 22),
      LayoutBuilder(
        builder: (context, c) {
          if (_loadingPlans) {
            return const Center(child: CircularProgressIndicator());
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
                      ? 'Nenhuma turma cadastrada. Use Cadastrar Turma para começar.'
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
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    cls['name']!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 15,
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
                      fontSize: 10,
                      color: Color(0xFF9CA3AF),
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
            fontSize: 9,
            fontWeight: FontWeight.w900,
            letterSpacing: 1,
            color: Color(0xFF9CA3AF),
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            const CircleAvatar(
              radius: 14,
              backgroundColor: Color(0xFFE0E7FF),
              child: Icon(Icons.person, size: 15, color: Color(0xFF4F46E5)),
            ),
            const SizedBox(width: 8),
            Text(
              cls['teacher']!,
              style: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: Color(0xFF374151),
              ),
            ),
          ],
        ),
        if ((cls['substitute'] ?? '').isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 12),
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
                  fontSize: 9,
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

  Widget _teachersPage() => ListView(
    padding: EdgeInsets.zero,
    children: [
      _pageHeading(
        'Gerenciamento de Docentes',
        'Ambiente de segurança administrativa para gerenciar professores, auxiliares e atribuições.',
        'Cadastrar Docente',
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
                'Total Docentes',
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
        'Pesquisar docente por nome, e-mail ou matéria...',
        (v) => setState(() => _teacherSearch = v),
      ),
      const SizedBox(height: 18),
      if (_teacherError != null)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Text(
            _teacherError!,
            style: const TextStyle(color: Colors.red),
          ),
        ),
      if (_loadingTeachers) const LinearProgressIndicator(),
      _peopleTable(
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
                        fontSize: 10,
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

  String _teacherSearch = '';
  String _guardianSearch = '';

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
                'Total Responsáveis',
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
                'Acesso Ativo',
                '${_guardians.where((g) => g['active'] == 'Ativo').length} Contas',
                Icons.check_circle_outline,
                const Color(0xFF059669),
              ),
            ],
          );
        },
      ),
      const SizedBox(height: 18),
      _searchField(
        'Pesquisar responsável pelo nome, e-mail ou aluno...',
        (v) => setState(() => _guardianSearch = v),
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
      const SizedBox(height: 24),
      const Text(
        'Histórico de vínculos',
        style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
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
                    Text(event['quando'] ?? ''),
                  ],
                )
                .toList(),
      ),
    ],
  );

  Widget _headingLayout({
    required Widget heading,
    required List<Widget> actions,
    double minInlineWidth = 540,
  }) {
    if (actions.isEmpty) return heading;
    return LayoutBuilder(
      builder: (context, constraints) {
        final inline = constraints.maxWidth >= minInlineWidth;
        final buttons = Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          alignment: inline ? WrapAlignment.end : WrapAlignment.start,
          children: actions,
        );
        if (!inline) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [heading, const SizedBox(height: 12), buttons],
          );
        }
        return Row(
          children: [
            Expanded(child: heading),
            const SizedBox(width: 16),
            buttons,
          ],
        );
      },
    );
  }

  Widget _headingText(String title, String subtitle) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        title,
        style: const TextStyle(
          fontSize: 29,
          fontWeight: FontWeight.w700,
          color: Color(0xFF111827),
        ),
      ),
      const SizedBox(height: 5),
      Text(
        subtitle,
        style: const TextStyle(
          fontSize: 12,
          height: 1.4,
          color: Color(0xFF6B7280),
        ),
      ),
    ],
  );

  ButtonStyle _pageActionStyle({Color color = const Color(0xFF4F46E5)}) =>
      FilledButton.styleFrom(
        backgroundColor: color,
        foregroundColor: Colors.white,
        minimumSize: const Size(0, 44),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        textStyle: Theme.of(context).textTheme.labelLarge?.copyWith(
          fontSize: 13,
          fontWeight: FontWeight.w600,
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      );

  Widget _pageHeading(
    String title,
    String subtitle,
    String? action,
    IconData? icon,
    VoidCallback? onPressed,
  ) => _headingLayout(
    heading: _headingText(title, subtitle),
    actions: [
      if (action != null && icon != null)
        FilledButton.icon(
          onPressed: onPressed,
          icon: Icon(icon, size: 18),
          label: Text(action),
          style: _pageActionStyle(),
        ),
    ],
  );

  Widget _smallMetric(String title, String value, IconData icon, Color color) =>
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 17, vertical: 12),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: const Color(0xFFF3F4F6)),
          boxShadow: const [
            BoxShadow(color: Color(0x08000000), blurRadius: 10),
          ],
        ),
        child: Row(
          children: [
            Container(
              width: 43,
              height: 43,
              decoration: BoxDecoration(
                color: color.withValues(alpha: .08),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Icon(icon, color: color, size: 21),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title.toUpperCase(),
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      letterSpacing: .5,
                      color: Color(0xFF6B7280),
                    ),
                  ),
                  Text(
                    value,
                    style: const TextStyle(
                      fontSize: 21,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF111827),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );

  Widget _searchField(String hint, ValueChanged<String> onChanged) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 4),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: const Color(0xFFF3F4F6)),
      boxShadow: const [BoxShadow(color: Color(0x08000000), blurRadius: 10)],
    ),
    child: Row(
      children: [
        const Icon(Icons.search, size: 20, color: Color(0xFF9CA3AF)),
        const SizedBox(width: 11),
        Expanded(
          child: TextField(
            onChanged: onChanged,
            decoration: InputDecoration(
              hintText: hint,
              border: InputBorder.none,
              hintStyle: const TextStyle(
                fontSize: 12,
                color: Color(0xFF9CA3AF),
              ),
            ),
          ),
        ),
      ],
    ),
  );

  Widget _peopleTable({
    required List<String> headers,
    required List<List<Widget>> rows,
    String empty = 'Nenhum registro para exibir.',
  }) => Container(
    width: double.infinity,
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(22),
      border: Border.all(color: const Color(0xFFF3F4F6)),
      boxShadow: const [BoxShadow(color: Color(0x08000000), blurRadius: 10)],
    ),
    child: LayoutBuilder(
      builder: (context, constraints) {
        if (rows.isEmpty) {
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 28),
            child: Text(
              empty,
              style: const TextStyle(fontSize: 14, color: Color(0xFF6B7280)),
            ),
          );
        }
        final tableWidth =
            constraints.maxWidth < 720 ? 720.0 : constraints.maxWidth;
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: SizedBox(
            width: tableWidth,
            child: DataTable(
              dataRowMinHeight: 52,
              dataRowMaxHeight: double.infinity,
              headingRowColor: WidgetStateProperty.all(const Color(0xFFF9FAFB)),
              headingTextStyle: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w800,
                letterSpacing: .5,
                color: Color(0xFF6B7280),
              ),
              dataTextStyle: const TextStyle(
                fontSize: 13,
                color: Color(0xFF374151),
              ),
              columnSpacing: 24,
              horizontalMargin: 22,
              columns:
                  headers
                      .map(
                        (h) => DataColumn(
                          columnWidth: const FlexColumnWidth(),
                          label: Text(h.toUpperCase()),
                        ),
                      )
                      .toList(),
              rows:
                  rows
                      .map(
                        (cells) => DataRow(
                          cells: cells.map((w) => DataCell(w)).toList(),
                        ),
                      )
                      .toList(),
            ),
          ),
        );
      },
    ),
  );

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
                label: const Text('Novo Comunicado'),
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
                onChanged: (v) => setState(() => _announcementSearch = v),
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.search),
                  hintText: 'Buscar por título, conteúdo ou autor...',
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
                                (_) => setState(() => _announcementFilter = f),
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
          const Padding(
            padding: EdgeInsets.only(bottom: 16),
            child: Text('Nenhum comunicado para exibir.'),
          ),
        ...rows.map(
          (a) => Card(
            color: Colors.white,
            elevation: 0,
            margin: const EdgeInsets.only(bottom: 12),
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
                          fontSize: 10,
                          color: Color(0xFF9CA3AF),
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
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    a['body']!,
                    style: const TextStyle(fontSize: 12, height: 1.5),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    a['by']!,
                    style: const TextStyle(
                      fontSize: 10,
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
    padding: const EdgeInsets.only(top: 12),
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
                    fontSize: 12,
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
            : 'Leitura confirmada por $reads de $total';
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: TextButton.icon(
        style: TextButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          visualDensity: VisualDensity.compact,
        ),
        onPressed: total == 0 ? null : () => _showReads(a),
        icon: Icon(
          reads == total && total > 0 ? Icons.done_all : Icons.done,
          size: 16,
        ),
        label: Text(label, style: const TextStyle(fontSize: 12)),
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
              width: 420,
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
                  const SizedBox(height: 8),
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

  String _displayDateTime(String raw) {
    final value = DateTime.tryParse(raw);
    return value == null ? raw : DateFormat('dd/MM/yyyy HH:mm').format(value);
  }

  final _pendingOperations = <String>{};
  Future<void> _once(String key, Future<void> Function() action) async {
    if (!_pendingOperations.add(key)) return;
    try {
      await action();
    } finally {
      _pendingOperations.remove(key);
    }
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

  Future<String?> _chooseBncc() async {
    var query = '';
    List<Map<String, dynamic>> items = [];
    var loading = false;
    var requestedInitialSearch = false;
    var searchVersion = 0;
    String? error;
    final selected = await showDialog<String>(
      context: context,
      builder:
          (dialogContext) => StatefulBuilder(
            builder: (context, refresh) {
              Future<void> search(String value) async {
                if (!context.mounted) return;
                final currentSearch = ++searchVersion;
                refresh(() {
                  loading = true;
                  error = null;
                });
                try {
                  final result = await _bnccCatalogService.search(
                    widget.user,
                    value,
                  );
                  if (context.mounted && currentSearch == searchVersion) {
                    refresh(() => items = result);
                  }
                } catch (e) {
                  if (context.mounted && currentSearch == searchVersion) {
                    refresh(() => error = e.toString());
                  }
                } finally {
                  if (context.mounted && currentSearch == searchVersion) {
                    refresh(() => loading = false);
                  }
                }
              }

              if (!requestedInitialSearch) {
                requestedInitialSearch = true;
                WidgetsBinding.instance.addPostFrameCallback((_) => search(''));
              }
              return AlertDialog(
                title: const Text('Catálogo de habilidades BNCC'),
                content: SizedBox(
                  width: 520,
                  height: 420,
                  child: Column(
                    children: [
                      TextField(
                        decoration: const InputDecoration(
                          prefixIcon: Icon(Icons.search),
                          hintText: 'Buscar por código ou descrição',
                        ),
                        onChanged: (value) {
                          query = value;
                          search(value);
                        },
                      ),
                      const SizedBox(height: 8),
                      if (loading) const LinearProgressIndicator(),
                      if (error != null)
                        Padding(
                          padding: const EdgeInsets.all(8),
                          child: Text(
                            error!,
                            style: const TextStyle(color: Colors.red),
                          ),
                        ),
                      Expanded(
                        child:
                            items.isEmpty && !loading
                                ? const Center(
                                  child: Text(
                                    'Nenhum resultado. Digite um código para vinculá-lo ao plano ou cadastre uma habilidade reutilizável.',
                                  ),
                                )
                                : ListView.builder(
                                  itemCount: items.length,
                                  itemBuilder: (_, index) {
                                    final item = items[index];
                                    return ListTile(
                                      dense: true,
                                      title: Text(
                                        '${item['codigo']} · ${item['descricao'] ?? ''}',
                                      ),
                                      subtitle: Text(
                                        '${item['categoria'] ?? 'Sem categoria'} · ${item['etapa'] ?? ''} · ${item['origem'] ?? ''}',
                                      ),
                                      onTap:
                                          () => Navigator.pop(
                                            dialogContext,
                                            item['codigo'] as String,
                                          ),
                                    );
                                  },
                                ),
                      ),
                    ],
                  ),
                ),
                actions: [
                  TextButton(
                    onPressed:
                        !RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(query.trim())
                            ? null
                            : () => Navigator.pop(
                              dialogContext,
                              query.trim().toUpperCase(),
                            ),
                    child: const Text('Usar código digitado'),
                  ),
                  if (widget.user.profile == 'ADMIN')
                    TextButton.icon(
                      onPressed: () async {
                        if (await _importOfficialBncc() && context.mounted) {
                          await search(query);
                        }
                      },
                      icon: const Icon(Icons.upload_file_outlined),
                      label: const Text('Importar complementos'),
                    ),
                  if (widget.user.profile == 'ADMIN')
                    TextButton.icon(
                      onPressed: () async {
                        final code = TextEditingController();
                        final description = TextEditingController();
                        final category = TextEditingController();
                        final data = await showDialog<List<String>>(
                          context: dialogContext,
                          builder:
                              (ctx) => AlertDialog(
                                title: const Text(
                                  'Nova habilidade reutilizável',
                                ),
                                content: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    TextField(
                                      controller: code,
                                      decoration: const InputDecoration(
                                        labelText:
                                            'Código (ou identificador local)',
                                      ),
                                    ),
                                    TextField(
                                      controller: description,
                                      decoration: const InputDecoration(
                                        labelText: 'Descrição',
                                      ),
                                      maxLines: 3,
                                    ),
                                    TextField(
                                      controller: category,
                                      decoration: const InputDecoration(
                                        labelText:
                                            'Campo de experiência / categoria',
                                      ),
                                    ),
                                  ],
                                ),
                                actions: [
                                  TextButton(
                                    onPressed: () => Navigator.pop(ctx),
                                    child: const Text('Cancelar'),
                                  ),
                                  FilledButton(
                                    onPressed:
                                        () => Navigator.pop(ctx, [
                                          code.text,
                                          description.text,
                                          category.text,
                                        ]),
                                    child: const Text('Salvar'),
                                  ),
                                ],
                              ),
                        );
                        if (data == null ||
                            data[0].trim().isEmpty ||
                            data[1].trim().isEmpty) {
                          return;
                        }
                        try {
                          await _bnccCatalogService.create(
                            widget.user,
                            code: data[0],
                            description: data[1],
                            category: data[2],
                          );
                          if (dialogContext.mounted) {
                            Navigator.pop(
                              dialogContext,
                              data[0].trim().toUpperCase(),
                            );
                          }
                        } catch (e) {
                          if (dialogContext.mounted) _notice(e.toString());
                        }
                      },
                      icon: const Icon(Icons.add),
                      label: const Text('Adicionar habilidade própria'),
                    ),
                  TextButton(
                    onPressed: () => Navigator.pop(dialogContext),
                    child: const Text('Fechar'),
                  ),
                ],
              );
            },
          ),
    );

    return selected;
  }

  Future<bool> _importOfficialBncc() async {
    var data = '';
    final input = await showDialog<String>(
      context: context,
      builder:
          (dialogContext) => AlertDialog(
            title: const Text('Importar habilidades complementares'),
            content: SizedBox(
              width: 480,
              child: TextField(
                minLines: 4,
                maxLines: 8,
                onChanged: (value) => data = value,
                decoration: const InputDecoration(
                  labelText: 'Lista JSON de habilidades',
                  helperText: 'Campos obrigatórios: codigo e descricao.',
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('Cancelar'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(dialogContext, data),
                child: const Text('Importar'),
              ),
            ],
          ),
    );
    if (input == null || !mounted) return false;
    try {
      final count = await _bnccCatalogService.importOfficial(
        widget.user,
        input,
      );
      if (mounted) _notice('$count habilidades importadas.');
      return true;
    } catch (error) {
      if (mounted) _notice(error.toString());
      return false;
    }
  }

  void _addBnccTag(TextEditingController tags, String code) {
    final selected =
        tags.text
            .split(',')
            .map((item) => item.trim())
            .where((item) => item.isNotEmpty)
            .toList();
    if (selected.any((item) => item.toUpperCase() == code.toUpperCase())) {
      return;
    }
    tags.text = [...selected, code].join(', ');
  }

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
                              tooltip: 'Buscar unidade vinculada a turma',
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
                        'Sobre revisão · vincule habilidades verificadas nesta turma.',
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
                                                width: 460,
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
                                placeholder:
                                    'Escreva o conteúdo deste bloco...',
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
                                  width: 420,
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
                          width: 420,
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
      setState(() {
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

  static const double _docxPreviewScale = 4 / 3;
  static const double _docxPageHeightPt = 841;
  static const double _docxTopMarginPt = 69;
  static const double _docxBottomMarginPt = 55;
  static const double _docxSideMarginPt = 49.6;
  static const double _docxBodyFontPt = 12;

  int _estimatedLineCount(
    String raw,
    double widthPx, {
    double fontSizePx = _docxBodyFontPt * _docxPreviewScale,
  }) {
    final text = _plainRichText(raw);
    if (text.isEmpty) return 0;
    final charsPerLine = math.max(8, (widthPx / (fontSizePx * .5)).floor());
    return text
        .split('\n')
        .fold<int>(
          0,
          (total, line) =>
              total + math.max(1, (line.length / charsPerLine).ceil()),
        );
  }

  double _estimateEditorHeaderHeight({
    required String title,
    required String period,
    required String teacher,
    required String auxiliaries,
    required String school,
  }) {
    const pageContentWidth =
        (595 - (_docxSideMarginPt * 2)) * _docxPreviewScale;
    const fontSize = 11 * _docxPreviewScale;
    int lines(String text, double width) =>
        _estimatedLineCount(text, width, fontSizePx: fontSize);
    final titleLines = lines('$title  $period', pageContentWidth);
    final staffLines = lines(
      'Professor(a): $teacher\nAuxiliares: $auxiliaries',
      pageContentWidth - 14,
    );
    final schoolLines = lines(
      'Unidade escolar: $school',
      pageContentWidth - 14,
    );
    return ((math.max(1, titleLines) * 13) +
            8 +
            math.max(30, staffLines * 13 + 8) +
            math.max(24, schoolLines * 13 + 8)) *
        _docxPreviewScale;
  }

  double _estimatePlanBlockHeight(
    Map<String, dynamic> block,
    double contentWidthPx,
  ) {
    const scale = _docxPreviewScale;
    const lineHeightPt = 14.4;
    const rowVerticalPaddingPt = 8.0;
    double rowHeight(double minimumPt, int lines) =>
        math.max(minimumPt, lines * lineHeightPt + rowVerticalPaddingPt) *
        scale;
    int lines(String value, {double width = 0, double fontPx = 16}) =>
        _estimatedLineCount(
          value,
          width > 0 ? width : contentWidthPx - 14,
          fontSizePx: fontPx,
        );

    final type = block['type']?.toString() ?? 'text';
    final value = block['value']?.toString() ?? '';
    final title = block['title']?.toString() ?? '';
    switch (type) {
      case 'pagebreak':
        return 0;
      case 'heading':
      case 'section':
        final heading = rowHeight(24, lines(title, fontPx: 16));
        return heading + (value.isEmpty ? 0 : rowHeight(26, lines(value)));
      case 'day':
        return rowHeight(27, lines(title, fontPx: 16));
      case 'schedule':
      case 'routine':
        return rowHeight(26, lines('$title: $value', fontPx: 16));
      case 'grid':
      case 'container':
      case 'table':
        final rowCount = ((block['rows'] as num?)?.toInt() ?? 1).clamp(1, 8);
        final columnCount = ((block['cols'] as num?)?.toInt() ?? 1).clamp(1, 8);
        final items =
            (block['items'] as List? ?? []).map((e) => e.toString()).toList();
        final cellWidth = (contentWidthPx / columnCount) - 18;
        var height = rowVerticalPaddingPt * scale;
        for (var row = 0; row < rowCount; row++) {
          var tallestCellLines = 0;
          for (var col = 0; col < columnCount; col++) {
            final itemIndex = row * columnCount + col;
            final cellLines =
                items.length > itemIndex
                    ? lines(items[itemIndex], width: cellWidth)
                    : 0;
            tallestCellLines = math.max(tallestCellLines, cellLines);
          }
          height +=
              math.max(42.0, (tallestCellLines * lineHeightPt) + 12) * scale;
        }
        return height;
      case 'image':
        final imageHeight =
            (block['mediaId'] != null ||
                    (block['image']?.toString().trim().isNotEmpty ?? false))
                ? (block['imageWidth'] == null
                    ? 210.0
                    : 260 * planImageWidth(block) / 100)
                : 0.0;
        return math.max(
              32.0,
              imageHeight +
                  (lines(value) * lineHeightPt) +
                  rowVerticalPaddingPt,
            ) *
            scale;
      default:
        return rowHeight(value.isEmpty ? 28 : 22, lines(value));
    }
  }

  ({Map<int, int> pages, Map<int, int> automaticStarts}) _paginatePlanBlocks({
    required List<Map<String, dynamic>> blocks,
    required double contentWidthPx,
    required double Function(Map<String, dynamic>) estimateBlockHeight,
    required double editorHeaderHeightPx,
    required String objective,
    required String methodology,
  }) {
    const pageHeightPx = _docxPageHeightPt * _docxPreviewScale;
    const topMarginPx = _docxTopMarginPt * _docxPreviewScale;
    const bottomMarginPx = _docxBottomMarginPt * _docxPreviewScale;
    const rowPaddingPt = 8.0;
    const bodyLineHeightPt = 14.4;
    const footerHeightPx = 20 * _docxPreviewScale;
    final pageBottomPx = pageHeightPx - bottomMarginPx - footerHeightPx;
    var currentPage = 1;
    var usedHeight = topMarginPx + editorHeaderHeightPx;
    final pageNumbers = <int, int>{};
    final automaticStarts = <int, int>{};

    int linesFor(
      String text, {
      double fontPx = _docxBodyFontPt * _docxPreviewScale,
    }) => _estimatedLineCount(text, contentWidthPx - 14, fontSizePx: fontPx);
    double rowHeight(double minPt, int lineCount) =>
        math.max(minPt, lineCount * bodyLineHeightPt + rowPaddingPt) *
        _docxPreviewScale;

    final headingNames =
        blocks
            .where(
              (block) =>
                  block['type'] == 'heading' || block['type'] == 'section',
            )
            .map((block) => (block['title']?.toString() ?? '').toUpperCase())
            .toSet();
    if (objective.trim().isNotEmpty && !headingNames.contains('OBJETIVOS')) {
      usedHeight +=
          rowHeight(24, linesFor('OBJETIVOS')) +
          rowHeight(28, linesFor(objective));
    }
    if (methodology.trim().isNotEmpty &&
        !headingNames.contains('PROCEDIMENTOS METODOLÓGICOS')) {
      usedHeight +=
          rowHeight(24, linesFor('PROCEDIMENTOS METODOLÓGICOS')) +
          rowHeight(28, linesFor(methodology));
    }

    for (var index = 0; index < blocks.length; index++) {
      final block = blocks[index];
      if (block['type'] == 'pagebreak') {
        pageNumbers[index] = currentPage;
        currentPage++;
        usedHeight = topMarginPx;
        continue;
      }

      final blockHeight = estimateBlockHeight(block);
      if (usedHeight + blockHeight > pageBottomPx && usedHeight > topMarginPx) {
        currentPage++;
        automaticStarts[index] = currentPage;
        usedHeight = topMarginPx;
      }
      pageNumbers[index] = currentPage;
      final usablePageHeight = pageBottomPx - topMarginPx;
      final pagesUsed = math.max(1, (blockHeight / usablePageHeight).ceil());
      if (pagesUsed > 1) currentPage += pagesUsed - 1;
      final heightOnFinalPage =
          blockHeight - ((pagesUsed - 1) * usablePageHeight);
      usedHeight =
          (pagesUsed > 1 ? topMarginPx : usedHeight) + heightOnFinalPage;
    }

    return (pages: pageNumbers, automaticStarts: automaticStarts);
  }

  Widget _editorPaper({bool top = false, required Widget child}) => Center(
    child: Container(
      width: 758,
      padding: EdgeInsets.fromLTRB(20, top ? 44 : 0, 20, 0),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border(
          left: _EditorPaperMargin.edge,
          right: _EditorPaperMargin.edge,
          top: top ? _EditorPaperMargin.edge : BorderSide.none,
        ),
      ),
      child: child,
    ),
  );

  Widget _editorPageGap(int page, {Widget? manualControl}) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 9),
    child:
        manualControl ??
        Center(
          child: Text(
            'QUEBRA ESTIMADA · PÁGINA $page',
            style: const TextStyle(
              color: Color(0xFF4F46E5),
              fontSize: 10,
              fontWeight: FontWeight.w800,
              letterSpacing: .5,
            ),
          ),
        ),
  );

  String _plainRichText(String raw) {
    try {
      final parsed = jsonDecode(raw);
      if (parsed is List) {
        return Document.fromJson(parsed).toPlainText().trimRight();
      }
    } catch (_) {
      // Older saved blocks are plain text.
    }
    return raw;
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
              width: 650,
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Turma: ${plan['class'] ?? ''} · Componente: ${plan['subject'] ?? ''}',
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      'OBJETIVO',
                      style: TextStyle(fontWeight: FontWeight.w900),
                    ),
                    Text(plan['objective']?.toString() ?? ''),
                    if ((plan['methodology'] ?? '')
                        .toString()
                        .trim()
                        .isNotEmpty) ...[
                      const SizedBox(height: 12),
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
                            padding: EdgeInsets.symmetric(vertical: 16),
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
                                          padding: const EdgeInsets.all(8),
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
                                    vertical: 8,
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
              width: 430,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${plan['title']} (Cópia)',
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 12),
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
                              '${room['nome']} · ${room['unidadeEscolar'] ?? ''}',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                      onChanged: (value) => roomId = value == 0 ? null : value,
                    ),
                    const SizedBox(height: 16),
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
      setState(() {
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
        if (mounted) setState(() => _plans.remove(plan));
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

  Future<Map<String, String>?> _formDialog(
    String title,
    List<(String, String)> fields, {
    Map<String, String>? initial,
    bool selectRoom = false,
  }) async {
    int? roomId;
    final formKey = GlobalKey<FormState>();
    final controllers = <String, TextEditingController>{
      for (final f in fields)
        f.$1: TextEditingController(text: initial?[f.$1] ?? ''),
    };
    final result = await showDialog<Map<String, String>>(
      context: context,
      builder:
          (context) => AlertDialog(
            title: Text(title),
            content: SizedBox(
              width: 520 + _widerDialog,
              child: SingleChildScrollView(
                child: Form(
                  key: formKey,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (final f in fields) ...[
                        if (f.$1 == 'password') _passwordGuidance(context),
                        if (f.$1 == 'email')
                          AccountEmailFields(
                            initial: initial?['email'] ?? '',
                            onChanged:
                                (value) => controllers['email']!.text = value,
                          )
                        else
                          Padding(
                            padding: const EdgeInsets.only(bottom: 12),
                            child: TextFormField(
                              controller: controllers[f.$1],
                              validator:
                                  (value) =>
                                      f.$1 != 'password' &&
                                              (value ?? '').trim().isEmpty
                                          ? 'Preencha este campo.'
                                          : f.$1 == 'password' &&
                                              !_validInitialPassword(
                                                value ?? '',
                                              )
                                          ? 'Digite uma senha que atenda aos critérios acima.'
                                          : null,
                              obscureText: f.$1 == 'password',
                              minLines:
                                  [
                                        'body',
                                        'objective',
                                        'methodology',
                                      ].contains(f.$1)
                                      ? 3
                                      : 1,
                              maxLines:
                                  [
                                        'body',
                                        'objective',
                                        'methodology',
                                      ].contains(f.$1)
                                      ? 5
                                      : 1,
                              decoration: InputDecoration(
                                labelText: f.$2,
                                border: const OutlineInputBorder(),
                              ),
                            ),
                          ),
                      ],
                      if (selectRoom)
                        DropdownButtonFormField<int>(
                          decoration: const InputDecoration(
                            labelText: 'Turma do aluno',
                          ),
                          isExpanded: true,
                          items: [
                            for (final room in _planClasses)
                              DropdownMenuItem(
                                value: (room['id'] as num).toInt(),
                                child: Text('${room['nome']}'),
                              ),
                          ],
                          validator:
                              (value) =>
                                  value == null ? 'Selecione uma turma.' : null,
                          onChanged: (value) => roomId = value,
                        ),
                    ],
                  ),
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Cancelar'),
              ),
              FilledButton(
                onPressed: () {
                  if (!formKey.currentState!.validate()) return;
                  Navigator.pop(context, {
                    for (final e in controllers.entries)
                      e.key:
                          e.key == 'password'
                              ? e.value.text
                              : e.value.text.trim(),
                    if (roomId != null) 'roomId': '$roomId',
                  });
                },
                child: const Text('Salvar'),
              ),
            ],
          ),
    );
    for (final c in controllers.values) {
      c.dispose();
    }
    return result;
  }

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
                    width: 420,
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
                          const SizedBox(height: 12),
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
                          const SizedBox(height: 12),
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
    if (!await _confirm('Excluir conta', 'Excluir a conta de $name?') ||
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
              constraints: const BoxConstraints(minWidth: 280 + _widerDialog),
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
                  width: 585,
                  height: 382,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text('${room['school']} · Titular: ${room['teacher']}'),
                      Text('Período letivo: ${room['period']}'),
                      Text(
                        'Status: ${_classLifecycleLabels[room['lifecycleStatus']] ?? 'Não definido'}',
                      ),
                      const SizedBox(height: 12),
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
                      const SizedBox(height: 12),
                      Expanded(
                        child: FutureBuilder<List<Map<String, dynamic>>>(
                          future: roster,
                          builder: (context, snapshot) {
                            if (snapshot.connectionState !=
                                ConnectionState.done) {
                              return const Center(
                                child: CircularProgressIndicator(),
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
                      width: 550,
                      height: 370,
                      child:
                          snapshot.hasError
                              ? Text(
                                'Não foi possível carregar. ${userMessage(snapshot.error!)}',
                              )
                              : data == null
                              ? const Center(child: CircularProgressIndicator())
                              : ListView(
                                children: [
                                  Text(
                                    '${data['email']} · ${accountStatusLabel(data['status'])}',
                                  ),
                                  const SizedBox(height: 12),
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
                    width: 440 + _widerDialog,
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
                              const SizedBox(height: 12),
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
                        const SizedBox(height: 12),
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
                          const SizedBox(height: 12),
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
        setState(() => _teachers.add(teacher));
        _notice('Conta docente criada. Entregue a senha inicial ao usuário.');
      }
    } catch (error) {
      if (mounted) _notice(error.toString());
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
                width: 450,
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
                    width: 470,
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
                        const SizedBox(height: 12),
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

  Future<bool> _confirm(String title, String message) async =>
      await showDialog<bool>(
        context: context,
        builder:
            (context) => AlertDialog(
              title: Text(title),
              content: Text(message),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context, false),
                  child: const Text('Cancelar'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(context, true),
                  style: FilledButton.styleFrom(
                    backgroundColor: Colors.redAccent,
                  ),
                  child: const Text('Excluir'),
                ),
              ],
            ),
      ) ??
      false;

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
                    existing == null ? 'Novo Comunicado' : 'Editar Comunicado',
                  ),
                  content: Form(
                    key: form,
                    child: SizedBox(
                      width: 420,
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

  void _notice(String message) {
    final messenger = ScaffoldMessenger.of(context);
    messenger.clearSnackBars();
    messenger.showSnackBar(
      SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
    );
  }

  static final _changeTime = DateFormat("dd/MM 'às' HH:mm");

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
            width: 440,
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

/// Lista as versões salvas de um plano, com consulta e escolha da versão a restaurar.
class _PlanHistoryDialog extends StatefulWidget {
  const _PlanHistoryDialog({
    required this.load,
    required this.onPreview,
    required this.canRestore,
  });

  final Future<List<Map<String, dynamic>>> Function() load;
  final Future<void> Function(int version) onPreview;
  final bool canRestore;

  @override
  State<_PlanHistoryDialog> createState() => _PlanHistoryDialogState();
}

class _PlanHistoryDialogState extends State<_PlanHistoryDialog> {
  late Future<List<Map<String, dynamic>>> _versions = widget.load();
  static final _time = DateFormat("dd/MM/yyyy 'às' HH:mm");

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Histórico de versões'),
    content: SizedBox(
      width: 520,
      child: FutureBuilder<List<Map<String, dynamic>>>(
        future: _versions,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const SizedBox(
              height: 120,
              child: Center(child: CircularProgressIndicator()),
            );
          }
          if (snapshot.hasError) {
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Não foi possível carregar o histórico. ${userMessage(snapshot.error!)}',
                ),
                const SizedBox(height: 8),
                TextButton.icon(
                  onPressed: () => setState(() => _versions = widget.load()),
                  icon: const Icon(Icons.refresh),
                  label: const Text('Tentar novamente'),
                ),
              ],
            );
          }
          final versions = snapshot.data ?? const [];
          if (versions.isEmpty) {
            return const Text('Este plano ainda não tem versões salvas.');
          }
          return ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 420),
            child: ListView.separated(
              shrinkWrap: true,
              itemCount: versions.length,
              separatorBuilder: (_, _) => const Divider(height: 1),
              itemBuilder: (context, index) {
                final version = versions[index];
                final number = (version['numero'] as num).toInt();
                final current = version['atual'] == true;
                final at = DateTime.tryParse(
                  version['criadoEm']?.toString() ?? '',
                );
                final details = [
                  if (version['autor'] != null) version['autor'].toString(),
                  if (at != null) _time.format(at),
                ].join(' · ');
                return ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    current ? 'Versão $number · atual' : 'Versão $number',
                    style: TextStyle(
                      fontWeight: current ? FontWeight.w800 : FontWeight.w600,
                    ),
                  ),
                  subtitle: Text(
                    [
                      if (details.isNotEmpty) details,
                      if ((version['titulo'] ?? '').toString().isNotEmpty)
                        version['titulo'].toString(),
                    ].join('\n'),
                  ),
                  isThreeLine:
                      details.isNotEmpty &&
                      (version['titulo'] ?? '').toString().isNotEmpty,
                  trailing: Wrap(
                    spacing: 4,
                    children: [
                      IconButton(
                        tooltip: 'Ver páginas desta versão',
                        onPressed: () => widget.onPreview(number),
                        icon: const Icon(Icons.visibility_outlined),
                      ),
                      if (!current && widget.canRestore)
                        TextButton(
                          onPressed: () => Navigator.pop(context, number),
                          child: const Text('Restaurar'),
                        ),
                    ],
                  ),
                );
              },
            ),
          );
        },
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Fechar'),
      ),
    ],
  );
}

class _EditorPaperMargin extends StatelessWidget {
  const _EditorPaperMargin({this.top = false});

  static const edge = BorderSide(color: Color(0xFFD1D5DB));
  final bool top;

  @override
  Widget build(BuildContext context) => Center(
    child: Container(
      width: 758,
      height: 44,
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border(
          left: edge,
          right: edge,
          top: top ? edge : BorderSide.none,
          bottom: top ? BorderSide.none : edge,
        ),
      ),
    ),
  );
}
