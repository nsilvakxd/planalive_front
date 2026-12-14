import 'package:flutter/material.dart';
import '../theme/app_theme.dart';
import 'package:intl/intl.dart';
import '../model/auth_user.dart';
import '../widgets/planning_range_picker.dart';
import '../services/admin_user_service.dart';

const _roles = {
  'ADMIN': 'Administrador',
  'DOCENTE_TITULAR': 'Titular',
  'DOCENTE_SUBSTITUTO': 'Substituto',
  'DOCENTE_AUXILIAR': 'Auxiliar',
};
const _actions = {
  'PLANO_PUBLICAR': 'Plano publicado',
  'PLANO_CRIAR': 'Rascunho criado',
  'PLANO_ANTERIOR': 'Criação de plano · registro anterior',
  'CONTA_EXCLUIR': 'Conta excluída',
  'BNCC_VERIFICAR': 'Habilidade verificada',
  'BNCC_EDITAR': 'Habilidade atualizada',
  'PLANO_EDITAR': 'Plano editado',
  'PLANO_RESTAURAR': 'Versão anterior restaurada',
  'PLANO_COPIAR': 'Plano duplicado',
  'PLANO_EXCLUIR': 'Plano excluído',
  'PLANO_DESPUBLICAR': 'Publicação retirada',
  'PLANO_COMPARTILHAR': 'Plano compartilhado',
  'PLANO_RETIRAR': 'Plano retirado do acervo',
  'SUB_VINCULAR': 'Substituto vinculado',
  'SUB_REMOVER': 'Substituto desvinculado',
  'SUB_VIGENCIA': 'Vigência alterada',
  'AUX_VINCULAR': 'Auxiliar vinculado',
  'AUX_REMOVER': 'Auxiliar desvinculado',
  'RESP_CONTA': 'Conta de responsável atualizada',
  'RESP_VINCULADO': 'Responsável vinculado',
  'RESP_EDITADO': 'Vínculo atualizado',
  'RESP_REMOVIDO': 'Responsável desvinculado',
  'TURMA_CRIAR': 'Turma criada',
  'TURMA_EDITAR': 'Turma atualizada',
  'TURMA_EXCLUIR': 'Turma excluída',
  'DOCENTE_CRIAR': 'Docente cadastrado',
  'DOCENTE_EDITAR': 'Docente atualizado',
  'CONTA_STATUS': 'Situação da conta alterada',
  'AVISO_CRIAR': 'Comunicado emitido',
  'AVISO_EDITAR': 'Comunicado editado',
  'AVISO_EXCLUIR': 'Comunicado excluído',
};

class ActivityReportPage extends StatefulWidget {
  final AuthUser user;
  final Widget Function(String, String, IconData, Color) metric;
  const ActivityReportPage({
    super.key,
    required this.user,
    required this.metric,
  });
  @override
  State<ActivityReportPage> createState() => _ActivityReportPageState();
}

class _ActivityReportPageState extends State<ActivityReportPage> {
  final search = TextEditingController();
  final date = DateFormat('dd/MM/yyyy');
  final timestamp = DateFormat('dd/MM/yyyy HH:mm:ss');
  final api = AdminUserService();
  var rows = <Map<String, dynamic>>[];
  bool loading = false, failed = false;
  String category = '', role = '', room = '';
  DateTimeRange? range;

  @override
  void initState() {
    super.initState();
    if (widget.user.profile == 'ADMIN') load();
  }

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  Future<void> load() async {
    if (loading) return;
    setState(() {
      loading = true;
      failed = false;
    });
    try {
      final data = await api.activities(widget.user);
      if (!mounted) return;
      for (final row in data) {
        row['local'] = DateTime.parse(row['instante']).toLocal();
      }
      rows = data;
    } catch (_) {
      failed = true;
      rows = [];
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> chooseDates() async {
    final today = DateTime.now();
    final chosen = await showDialog<DateTimeRange>(
      context: context,
      builder: (_) => PlanningRangePicker(initialRange: range, lastDate: today),
    );
    if (chosen != null && mounted) setState(() => range = chosen);
  }

  Widget selector(
    String label,
    String value,
    Map<String, String> choices,
    ValueChanged<String> change,
  ) => DropdownButtonFormField<String>(
    key: ValueKey('$label-$value'),
    initialValue: value,
    isExpanded: true,
    decoration: InputDecoration(
      labelText: label,
      border: const OutlineInputBorder(),
      isDense: true,
    ),
    items: [
      for (final entry in choices.entries)
        DropdownMenuItem(
          value: entry.key,
          child: Text(entry.value, overflow: TextOverflow.ellipsis),
        ),
    ],
    onChanged: (v) => setState(() => change(v ?? '')),
  );

  @override
  Widget build(BuildContext context) {
    if (widget.user.profile != 'ADMIN') {
      return const Center(child: Text('Acesso restrito à administração.'));
    }
    final rooms = <String, String>{'': 'Todas as turmas', '0': 'Sem turma'};
    final term = search.text.trim().toLowerCase();
    for (final e in rows) {
      if (e['turmaId'] != null) {
        rooms.putIfAbsent("${e['turmaId']}", () => e['turma']);
      }
    }
    if (!rooms.containsKey(room)) rooms[room] = 'Turma #$room';
    final visible =
        rows.where((e) {
          final String action = e['acao'];
          final day = DateUtils.dateOnly(e['local']);
          if (range != null &&
              (day.isBefore(range!.start) || day.isAfter(range!.end))) {
            return false;
          }
          if (role.isNotEmpty && role != e['perfil']) return false;
          if (room.isNotEmpty && room != "${e['turmaId'] ?? 0}") return false;
          if (category == 'SUB'
              ? !action.startsWith('SUB_') &&
                  e['perfil'] != 'DOCENTE_SUBSTITUTO'
              : category == 'AUX'
              ? !action.startsWith('AUX_') && e['perfil'] != 'DOCENTE_AUXILIAR'
              : !action.startsWith(category)) {
            return false;
          }
          return [
            e['autor'],
            e['turma'],
            e['destino'],
            _actions[action],
            _roles[e['perfil']],
            e['destinoId'],
          ].whereType<Object>().join(' ').toLowerCase().contains(term);
        }).toList();
    final counters = [
      (
        'Total de ações',
        visible.length,
        Icons.trending_up,
        const Color(0xff4f46e5),
      ),
      (
        'Planos publicados',
        visible.where((e) => e['acao'] == 'PLANO_PUBLICAR').length,
        Icons.menu_book_outlined,
        const Color(0xff059669),
      ),
      (
        'Substituições',
        visible.where((e) => e['acao'] == 'SUB_VINCULAR').length,
        Icons.person_outline,
        const Color(0xff9333ea),
      ),
      (
        'Ações de auxiliares',
        visible.where((e) => e['perfil'] == 'DOCENTE_AUXILIAR').length,
        Icons.groups_outlined,
        const Color(0xffea580c),
      ),
    ];
    return ListView.builder(
      padding: EdgeInsets.zero,
      itemCount: loading || failed ? 1 : visible.length + 1,
      itemBuilder: (context, index) {
        if (index == 0) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Relatório de Docentes',
                      style: TextStyle(
                        fontSize: AppFont.display,
                        fontWeight: FontWeight.w700,
                        color: Color(0xff111827),
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Atualizar relatório',
                    onPressed: loading ? null : load,
                    icon: const Icon(Icons.refresh),
                  ),
                ],
              ),
              const Text(
                'Histórico de ações por autor, turma e período. Os totais acompanham os filtros.',
                style: TextStyle(color: Color(0xff606780)),
              ),
              const SizedBox(height: 18),
              if (loading)
                const LinearProgressIndicator()
              else if (failed)
                TextButton(
                  onPressed: load,
                  child: const Text(
                    'Não foi possível carregar as atividades. Tentar novamente',
                  ),
                )
              else ...[
                LayoutBuilder(
                  builder:
                      (context, c) => GridView.count(
                        crossAxisCount:
                            c.maxWidth >= 960
                                ? 4
                                : c.maxWidth >= 480
                                ? 2
                                : 1,
                        mainAxisExtent: 100,
                        mainAxisSpacing: 10,
                        crossAxisSpacing: 10,
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        children: [
                          for (final m in counters)
                            widget.metric(m.$1, '${m.$2}', m.$3, m.$4),
                        ],
                      ),
                ),
                const SizedBox(height: AppSpace.lg),
                Material(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(18),
                  child: Padding(
                    padding: const EdgeInsets.all(AppSpace.lg),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        TextField(
                          controller: search,
                          onChanged: (_) => setState(() {}),
                          decoration: const InputDecoration(
                            prefixIcon: Icon(Icons.search),
                            hintText:
                                'Pesquisar por docente, turma, ação ou destino',
                            border: InputBorder.none,
                          ),
                        ),
                        const SizedBox(height: 10),
                        LayoutBuilder(
                          builder:
                              (context, c) => Wrap(
                                spacing: 12,
                                runSpacing: 12,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  SizedBox(
                                    width: c.maxWidth < 480 ? c.maxWidth : 222,
                                    child: selector(
                                      'Turma',
                                      room,
                                      rooms,
                                      (v) => room = v,
                                    ),
                                  ),
                                  SizedBox(
                                    width: c.maxWidth < 480 ? c.maxWidth : 200,
                                    child: selector('Perfil do autor', role, {
                                      '': 'Todos os perfis',
                                      ..._roles,
                                    }, (v) => role = v),
                                  ),
                                  OutlinedButton.icon(
                                    onPressed: chooseDates,
                                    icon: const Icon(Icons.date_range),
                                    label: Text(
                                      range == null
                                          ? 'Selecionar período'
                                          : '${date.format(range!.start)} – ${date.format(range!.end)}',
                                    ),
                                  ),
                                  TextButton(
                                    onPressed:
                                        () => setState(() {
                                          role = room = category = '';
                                          range = null;
                                          search.clear();
                                        }),
                                    child: const Text('Limpar filtros'),
                                  ),
                                ],
                              ),
                        ),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          children: [
                            for (final item
                                in const {
                                  '': 'Todas as atividades',
                                  'PLANO_': 'Planos de aula',
                                  'SUB': 'Substituições',
                                  'AUX': 'Auxiliares',
                                  'RESP_': 'Responsáveis',
                                  'AVISO_': 'Comunicados',
                                  'TURMA_': 'Turmas',
                                  'BNCC_': 'BNCC',
                                }.entries)
                              ChoiceChip(
                                label: Text(item.value),
                                selected: category == item.key,
                                onSelected:
                                    (_) => setState(() => category = item.key),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: AppSpace.lg),
                  child: Text(
                    rows.isEmpty
                        ? 'Ainda não há atividades registradas.'
                        : visible.isEmpty
                        ? 'Nenhuma atividade com estes filtros.'
                        : '${visible.length} de ${rows.length} atividades · mais recentes primeiro',
                  ),
                ),
              ],
            ],
          );
        }
        final e = visible[index - 1];
        return Card(
          color: Colors.white,
          elevation: 0,
          margin: const EdgeInsets.only(bottom: AppSpace.sm),
          child: Padding(
            padding: const EdgeInsets.all(AppSpace.lg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 16,
                  runSpacing: 4,
                  children: [
                    Text(
                      _actions[e['acao']] ?? e['acao'],
                      style: const TextStyle(
                        color: Color(0xff4338ca),
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    Text(
                      timestamp.format(e['local']),
                      style: const TextStyle(color: Color(0xff606780)),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  "${e['autor']} · ${_roles[e['perfil']] ?? e['perfil']} · ${e['turma'] ?? 'Sem turma'}",
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                Text("#${e['destinoId']} · ${e['destino']}"),
              ],
            ),
          ),
        );
      },
    );
  }
}
