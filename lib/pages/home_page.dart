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
import '../widgets/state_message.dart';
import '../theme/app_theme.dart';

part 'home/notifications.dart';
part 'home/announcements.dart';
part 'home/shared_ui.dart';
part 'home/guardians.dart';
part 'home/teachers.dart';
part 'home/classes.dart';
part 'home/dashboard.dart';
part 'home/plans.dart';
part 'home/plan_bncc.dart';
part 'home/plan_editor.dart';
part 'home/plan_editor_support.dart';

const _ink = AppColors.ink;
const _muted = AppColors.muted;
const _purple = AppColors.brand;

const _passwordCriteria =
    'Use de 8 a 100 caracteres. A senha não pode conter apenas espaços. '
    'Maiúsculas, números e símbolos são opcionais.';

bool _validInitialPassword(String password) =>
    password.length >= 8 &&
    password.length <= 100 &&
    password.trim().isNotEmpty;

Widget _passwordGuidance(BuildContext context) => Padding(
  padding: const EdgeInsets.only(top: AppSpace.md, bottom: AppSpace.sm),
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

/// Junta as partes preenchidas com " · ", sem separador sobrando.
String _dotted(List<Object?> parts) => parts
    .map((part) => part?.toString().trim() ?? '')
    .where((part) => part.isNotEmpty)
    .join(' · ');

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
  // As telas ficam em extensions (lib/pages/home/); setState é protegido e passa por aqui.
  void _refresh(VoidCallback fn) => setState(fn);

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

  @override
  Widget build(BuildContext context) => Title(
    // A aba do navegador mostra a tela aberta.
    title: '${_nav[_page].$1} · PlanAlive',
    color: AppColors.brand,
    child: _shell(context),
  );

  Widget _shell(BuildContext context) {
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
                              horizontal: AppSpace.md,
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
                    padding: const EdgeInsets.only(bottom: AppSpace.xs),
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
                          fontSize: AppFont.caption,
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
                                    _unreadAnnouncements == 1
                                        ? '1 comunicado não lido'
                                        : '$_unreadAnnouncements comunicados não lidos',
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
          const SizedBox(height: AppSpace.md),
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
                    fontSize: AppFont.body,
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
                        fontSize: AppFont.caption,
                        fontWeight: FontWeight.w700,
                        color: _ink,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(
                      _role.toUpperCase(),
                      style: const TextStyle(
                        fontSize: AppFont.micro,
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

  String _teacherSearch = '';
  String _guardianSearch = '';

  final _pendingOperations = <String>{};
  Future<void> _once(String key, Future<void> Function() action) async {
    if (!_pendingOperations.add(key)) return;
    try {
      await action();
    } finally {
      _pendingOperations.remove(key);
    }
  }

  void _notice(String message) {
    final messenger = ScaffoldMessenger.of(context);
    messenger.clearSnackBars();
    messenger.showSnackBar(
      SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
    );
  }
}
