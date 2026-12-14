import '../widgets/bncc_reference.dart';
import 'package:flutter/material.dart';
import '../theme/app_theme.dart';
import '../widgets/state_message.dart';
import '../model/auth_user.dart';
import '../model/bncc_tags.dart';
import '../services/bncc_catalog_service.dart';

String _planCount(Object? value, String one, String many) {
  final n = value is num ? value.toInt() : int.tryParse('$value') ?? 0;
  return '$n ${n == 1 ? one : many}';
}

class BnccPage extends StatefulWidget {
  final AuthUser user;
  final List<Map<String, dynamic>> rooms;
  const BnccPage({super.key, required this.user, required this.rooms});
  @override
  State<BnccPage> createState() => _BnccPageState();
}

class _BnccPageState extends State<BnccPage> {
  final api = BnccCatalogService();
  final _scroll = ScrollController(keepScrollOffset: false);

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  int? room;
  String filter = '';
  Future<List<Map<String, dynamic>>>? results;

  @override
  void initState() {
    super.initState();
    if (widget.rooms.length == 1 && widget.user.profile != 'ADMIN') {
      room = widget.rooms.single['id'];
      results = api.forClass(widget.user, room!);
    }
  }

  void reload() {
    final next = api.forClass(widget.user, room!);
    setState(() {
      results = next;
    });
  }

  Future<void> edit([Map<String, dynamic>? item]) async {
    final target = room!;
    var code = item?['codigo'] as String? ?? '';
    var contextText = item?['contexto'] as String? ?? '';
    var verified = item?['verificado'] == true;
    var busy = false;
    var contextVersion = 0;
    String? error;
    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder:
          (ctx) => StatefulBuilder(
            builder:
                (ctx, update) => AlertDialog(
                  title: Text(
                    item == null ? 'Adicionar código' : 'Detalhar habilidade',
                  ),
                  scrollable: true,
                  content: SizedBox(
                    width: AppDialog.compact,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        TextFormField(
                          initialValue: code,
                          enabled: !busy,
                          textCapitalization: TextCapitalization.characters,
                          decoration: const InputDecoration(
                            labelText: 'Código BNCC',
                            hintText: 'EF01LP01',
                          ),
                          onChanged:
                              (v) => update(() {
                                code = v.trim().toUpperCase();
                                verified = false;
                              }),
                        ),
                        const SizedBox(height: AppSpace.md),
                        BnccReference(
                          user: widget.user,
                          code: code,
                          onUse:
                              busy || contextText.trim().isNotEmpty
                                  ? null
                                  : (desc) => update(() {
                                    contextText = desc;
                                    contextVersion++;
                                    verified = false;
                                  }),
                        ),
                        const SizedBox(height: AppSpace.lg),
                        TextFormField(
                          key: ValueKey(contextVersion),
                          initialValue: contextText,
                          enabled: !busy,
                          minLines: 3,
                          maxLines: 8,
                          decoration: const InputDecoration(
                            labelText: 'Contexto pedagógico',
                            border: OutlineInputBorder(),
                          ),
                          onChanged: (v) {
                            contextText = v;
                            update(() => verified = false);
                          },
                        ),
                        CheckboxListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text(
                            'Conferi o código e o contexto com a BNCC',
                          ),
                          value: verified,
                          onChanged:
                              busy ? null : (v) => update(() => verified = v!),
                        ),
                        if (item?['verificado'] == true ||
                            item?['codigo'] != null && code != item?['codigo'])
                          const Text(
                            'Ao alterar, os rascunhos perdem o vínculo e ficam sob revisão. Publicações anteriores são preservadas.',
                          ),
                        if (error != null)
                          Text(
                            error!,
                            style: TextStyle(
                              color: Theme.of(ctx).colorScheme.error,
                            ),
                          ),
                      ],
                    ),
                  ),
                  actions: [
                    TextButton(
                      onPressed: busy ? null : () => Navigator.pop(ctx),
                      child: const Text('Cancelar'),
                    ),
                    FilledButton(
                      onPressed:
                          busy
                              ? null
                              : () async {
                                if (bnccPattern.firstMatch(code)?[0] != code ||
                                    (verified && contextText.trim().isEmpty)) {
                                  update(
                                    () =>
                                        error =
                                            'Confira o código e preencha o contexto para verificar.',
                                  );
                                  return;
                                }
                                update(() {
                                  busy = true;
                                  error = null;
                                });
                                try {
                                  await api.saveForClass(widget.user, target, {
                                    'id': item?['id'],
                                    'versao': item?['versao'],
                                    'codigo': code,
                                    'contexto': contextText,
                                    'verificado': verified,
                                    'original': item?['codigo'],
                                  });
                                  if (ctx.mounted) Navigator.pop(ctx, true);
                                } catch (e) {
                                  if (ctx.mounted) {
                                    update(() {
                                      busy = false;
                                      error = e.toString();
                                    });
                                  }
                                }
                              },
                      child: Text(
                        verified ? 'Salvar e verificar' : 'Salvar pendente',
                      ),
                    ),
                  ],
                ),
          ),
    );
    if (saved == true && mounted) reload();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: const Color(0xfff7f8fc),
    appBar: AppBar(
      backgroundColor: Colors.white,
      title: const Text('Gerenciar BNCC'),
      actions: [
        IconButton(
          tooltip: 'Atualizar',
          onPressed: room == null ? null : reload,
          icon: const Icon(Icons.refresh),
        ),
        if (MediaQuery.sizeOf(context).width > 550)
          FilledButton.icon(
            onPressed: room == null ? null : () => edit(),
            icon: const Icon(Icons.add),
            label: const Text('Adicionar código'),
          )
        else
          IconButton(
            tooltip: 'Adicionar código',
            onPressed: room == null ? null : () => edit(),
            icon: const Icon(Icons.add),
          ),
        const SizedBox(width: AppSpace.lg),
      ],
    ),
    body: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 880),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            children: [
              const Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  'Habilidades da turma',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: AppFont.headline,
                  ),
                ),
              ),
              const SizedBox(height: 6),
              const Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  'Selecione uma habilidade para revisar o contexto ou confirmar a verificação antes de publicar.',
                ),
              ),
              const SizedBox(height: 18),
              DropdownButtonFormField<int>(
                initialValue: room,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Turma',
                  border: OutlineInputBorder(),
                ),
                items: [
                  for (final r in widget.rooms)
                    DropdownMenuItem<int>(
                      value: r['id'],
                      child: Text(
                        r['nome'].toString(),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: (v) {
                  if (v != null) {
                    room = v;
                    reload();
                  }
                },
              ),
              if (room == null)
                Padding(
                  padding: const EdgeInsets.all(20),
                  child: Text(
                    widget.rooms.isEmpty
                        ? 'Nenhuma turma disponível.'
                        : 'Selecione a turma para consultar e salvar os códigos.',
                  ),
                ),
              if (room != null) ...[
                const SizedBox(height: AppSpace.md),
                TextField(
                  decoration: const InputDecoration(
                    filled: true,
                    fillColor: Colors.white,
                    border: OutlineInputBorder(),
                    prefixIcon: Icon(Icons.search),
                    hintText: 'Pesquisar código ou contexto',
                  ),
                  onChanged: (v) {
                    if (_scroll.hasClients) _scroll.jumpTo(0);
                    setState(() => filter = v.toLowerCase());
                  },
                ),
                Expanded(
                  child: FutureBuilder<List<Map<String, dynamic>>>(
                    future: results,
                    builder: (ctx, s) {
                      if (s.connectionState != ConnectionState.done) {
                        return const LoadingState('Buscando habilidades…');
                      }
                      if (s.hasError) {
                        return Center(child: Text(s.error.toString()));
                      }
                      final rows =
                          s.data!
                              .where(
                                (i) =>
                                    "${i['codigo']} ${i['contexto'] ?? ''} ${i['descricao'] ?? ''}"
                                        .toLowerCase()
                                        .contains(filter),
                              )
                              .toList();
                      if (rows.isEmpty) {
                        return const Center(
                          child: Text(
                            'Nenhum código encontrado. Use + para adicionar.',
                          ),
                        );
                      }
                      return ScrollConfiguration(
                        behavior: ScrollConfiguration.of(
                          ctx,
                        ).copyWith(scrollbars: false),
                        child: RawScrollbar(
                          controller: _scroll,
                          thumbVisibility: true,
                          trackVisibility: true,
                          interactive: true,
                          thickness: 12,
                          minThumbLength: 48,
                          radius: const Radius.circular(6),
                          thumbColor: const Color(0xff4f46e5),
                          trackColor: const Color(0xffe0e7ff),
                          child: ListView.separated(
                            controller: _scroll,
                            padding: const EdgeInsets.only(right: 18),
                            itemCount: rows.length,
                            separatorBuilder: (_, __) => const Divider(),
                            itemBuilder: (_, index) {
                              final i = rows[index];
                              final ok = i['verificado'] == true;
                              return ListTile(
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: AppSpace.md,
                                  vertical: AppSpace.sm,
                                ),
                                titleTextStyle: Theme.of(
                                  context,
                                ).textTheme.titleMedium?.copyWith(
                                  color: Color(0xff202124),
                                  fontSize: AppFont.subtitle,
                                  fontWeight: FontWeight.w600,
                                ),
                                onTap: () => edit(i),
                                leading: Icon(
                                  ok ? Icons.verified : Icons.pending_outlined,
                                  color: ok ? Colors.teal : Colors.orange,
                                ),
                                title: Text(
                                  "${i['codigo']} · ${i['catalogOnly'] == true
                                      ? 'Catálogo'
                                      : ok
                                      ? 'Verificado'
                                      : 'Pendente'}",
                                ),
                                subtitle: Text(
                                  "${i['contexto'] ?? i['descricao'] ?? 'Sem contexto'}\n${_planCount(i['rascunhos'], 'rascunho', 'rascunhos')} · ${_planCount(i['publicados'], 'publicado', 'publicados')}",
                                  maxLines: 4,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                trailing: const Icon(Icons.edit_outlined),
                              );
                            },
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    ),
  );
}
