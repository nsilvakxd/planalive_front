import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import '../theme/app_theme.dart';
import 'state_message.dart';

import '../model/auth_user.dart';
import '../services/lesson_plan_service.dart';
import '../services/user_message.dart';
import 'plan_block_image.dart';

class ImageBlockEditor extends StatefulWidget {
  const ImageBlockEditor({
    super.key,
    required this.block,
    required this.user,
    required this.service,
    required this.onChanged,
    required this.onUploadStateChanged,
  });

  final Map<String, dynamic> block;
  final AuthUser user;
  final LessonPlanService service;
  final ValueChanged<Map<String, dynamic>> onChanged;
  final ValueChanged<bool> onUploadStateChanged;

  @override
  State<ImageBlockEditor> createState() => _ImageBlockEditorState();
}

class _ImageBlockEditorState extends State<ImageBlockEditor> {
  bool _uploading = false;
  int _urlRevision = 0;

  Future<void> _attach() async {
    final onUploadStateChanged = widget.onUploadStateChanged;
    setState(() => _uploading = true);
    onUploadStateChanged(true);
    try {
      final file = await openFile(
        acceptedTypeGroups: const [
          XTypeGroup(
            label: 'Imagens PNG e JPEG',
            extensions: ['png', 'jpg', 'jpeg'],
            mimeTypes: ['image/png', 'image/jpeg'],
            uniformTypeIdentifiers: ['public.png', 'public.jpeg'],
          ),
        ],
      );
      if (file == null || !mounted) return;
      if (await file.length() > 10 * 1024 * 1024) {
        throw Exception('Selecione um arquivo de até 10 MB.');
      }
      final id = await widget.service.uploadImage(
        widget.user,
        file.name,
        await file.readAsBytes(),
      );
      if (mounted) _select(id);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Não foi possível anexar a imagem. ${userMessage(error)}',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _uploading = false);
      onUploadStateChanged(false);
    }
  }

  void _select(int id) {
    widget.onChanged({
      'mediaId': id,
      'image': '',
      'imageWidth': widget.block['imageWidth'] ?? 70,
    });
  }

  Future<void> _openLibrary() async {
    final selected = await showDialog<int>(
      context: context,
      builder: (_) => _ImageLibrary(user: widget.user, service: widget.service),
    );
    if (mounted && selected != null) _select(selected);
  }

  @override
  Widget build(BuildContext context) {
    final block = widget.block;
    final url = block['image']?.toString() ?? '';
    final attached = block['mediaId'] != null || url.trim().isNotEmpty;
    final width = planImageWidth(block);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            FilledButton.tonalIcon(
              onPressed: _uploading ? null : _attach,
              icon: const Icon(Icons.upload_file_outlined),
              label: Text(_uploading ? 'Anexando…' : 'Anexar imagem'),
            ),
            OutlinedButton.icon(
              onPressed: _uploading ? null : _openLibrary,
              icon: const Icon(Icons.photo_library_outlined),
              label: const Text('Biblioteca de imagens'),
            ),
            if (attached)
              IconButton(
                tooltip: 'Retirar imagem do bloco',
                onPressed:
                    _uploading
                        ? null
                        : () {
                          setState(() => _urlRevision++);
                          widget.onChanged({'mediaId': null, 'image': ''});
                        },
                icon: const Icon(Icons.close),
              ),
          ],
        ),
        if (block['mediaId'] == null)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: TextFormField(
              key: ValueKey(_urlRevision),
              initialValue: url,
              onChanged: (value) => widget.onChanged({'image': value}),
              decoration: const InputDecoration(
                labelText: 'URL da imagem (opcional)',
                border: OutlineInputBorder(),
              ),
            ),
          ),
        if (attached) ...[
          const SizedBox(height: 10),
          PlanBlockImage(
            block: block,
            loadImage: (id) => widget.service.loadImage(widget.user, id),
          ),
          const SizedBox(height: AppSpace.sm),
          Text('Largura da imagem • $width%'),
          Slider(
            min: 25,
            max: 100,
            divisions: 15,
            value: width.toDouble(),
            label: '$width%',
            onChanged:
                (value) => widget.onChanged({'imageWidth': value.round()}),
          ),
        ],
      ],
    );
  }
}

class _ImageLibrary extends StatefulWidget {
  const _ImageLibrary({required this.user, required this.service});

  final AuthUser user;
  final LessonPlanService service;

  @override
  State<_ImageLibrary> createState() => _ImageLibraryState();
}

class _ImageLibraryState extends State<_ImageLibrary> {
  var _page = 0;
  var _query = '';
  late var _items = _load();
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<List<Map<String, dynamic>>> _load() =>
      widget.service.listImages(widget.user, query: _query, page: _page);

  void _showPage(int page) => setState(() {
    _page = page;
    _items = _load();
  });

  void _submitSearch(String value) {
    _query = value.trim();
    _showPage(0);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Biblioteca de imagens'),
    content: SizedBox(
      width: AppDialog.compact,
      height: 360,
      child: Column(
        children: [
          TextField(
            controller: _search,
            onSubmitted: _submitSearch,
            decoration: InputDecoration(
              labelText: 'Buscar pelo nome do arquivo',
              suffixIcon: IconButton(
                tooltip: 'Buscar',
                icon: const Icon(Icons.search),
                onPressed: () => _submitSearch(_search.text),
              ),
            ),
          ),
          const SizedBox(height: AppSpace.sm),
          Expanded(
            child: FutureBuilder<List<Map<String, dynamic>>>(
              future: _items,
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return const LoadingState('Carregando imagens…');
                }
                if (snapshot.hasError) {
                  return Center(
                    child: TextButton(
                      onPressed: () => _showPage(_page),
                      child: const Text(
                        'Não foi possível carregar. Tentar novamente',
                      ),
                    ),
                  );
                }
                final items = snapshot.data!;
                return Column(
                  children: [
                    Expanded(
                      child:
                          items.isEmpty
                              ? const Center(
                                child: Text('Nenhuma imagem nesta página.'),
                              )
                              : ListView.builder(
                                itemCount: items.length,
                                itemBuilder: (context, index) {
                                  final item = items[index];
                                  final id = (item['id'] as num).toInt();
                                  return ListTile(
                                    key: ValueKey(id),
                                    leading: SizedBox(
                                      width: 42,
                                      height: 36,
                                      child: FutureBuilder<Uint8List>(
                                        future: widget.service.loadImage(
                                          widget.user,
                                          id,
                                        ),
                                        builder:
                                            (_, image) =>
                                                image.hasData
                                                    ? Image.memory(
                                                      image.data!,
                                                      fit: BoxFit.cover,
                                                    )
                                                    : const Icon(
                                                      Icons.image_outlined,
                                                    ),
                                      ),
                                    ),
                                    title: Text(
                                      item['nome'].toString(),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    onTap: () => Navigator.pop(context, id),
                                  );
                                },
                              ),
                    ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        IconButton(
                          tooltip: 'Página anterior',
                          icon: const Icon(Icons.chevron_left),
                          onPressed:
                              _page > 0 ? () => _showPage(_page - 1) : null,
                        ),
                        Text('${_page + 1}'),
                        IconButton(
                          tooltip: 'Próxima página',
                          icon: const Icon(Icons.chevron_right),
                          onPressed:
                              items.length == 30
                                  ? () => _showPage(_page + 1)
                                  : null,
                        ),
                      ],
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
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Fechar'),
      ),
    ],
  );
}
