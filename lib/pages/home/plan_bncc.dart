part of '../home_page.dart';

extension _PlanBnccPart on _HomePageState {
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
                  width: AppDialog.regular,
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
                      const SizedBox(height: AppSpace.sm),
                      if (loading) const LinearProgressIndicator(),
                      if (error != null)
                        Padding(
                          padding: const EdgeInsets.all(AppSpace.sm),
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
              width: AppDialog.compact,
              child: TextField(
                minLines: 4,
                maxLines: 8,
                onChanged: (value) => data = value,
                decoration: const InputDecoration(
                  labelText: 'Lista JSON de habilidades',
                  helperText: 'Campos obrigatórios: "codigo" e "descricao".',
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
      if (mounted) {
        _notice(
          count == 1
              ? '1 habilidade importada.'
              : '$count habilidades importadas.',
        );
      }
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
}
