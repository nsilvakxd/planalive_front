import 'package:flutter/material.dart';
import '../model/auth_user.dart';
import '../model/bncc_tags.dart';
import '../services/bncc_catalog_service.dart';

class BnccReference extends StatefulWidget {
  final AuthUser user;
  final String code;
  final ValueChanged<String>? onUse;
  const BnccReference({
    super.key,
    required this.user,
    required this.code,
    this.onUse,
  });

  @override
  State<BnccReference> createState() => _BnccReferenceState();
}

class _BnccReferenceState extends State<BnccReference> {
  late Future<List<Map<String, dynamic>>> search;
  void load() {
    search =
        bnccPattern.firstMatch(widget.code)?[0] == widget.code
            ? BnccCatalogService().search(widget.user, widget.code)
            : Future.value([]);
  }

  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void didUpdateWidget(BnccReference oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.code != widget.code) load();
  }

  @override
  Widget build(BuildContext context) {
    if (bnccPattern.firstMatch(widget.code)?[0] != widget.code) {
      return const SizedBox.shrink();
    }
    return FutureBuilder<List<Map<String, dynamic>>>(
      future: search,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const LinearProgressIndicator();
        }
        if (snapshot.hasError) {
          return TextButton.icon(
            onPressed: () => setState(load),
            icon: const Icon(Icons.refresh),
            label: const Text(
              'Não foi possível consultar o catálogo. Tentar novamente',
            ),
          );
        }
        final matches = snapshot.data!.where((i) => i['codigo'] == widget.code);
        if (matches.isEmpty) {
          return const Text(
            'Código ausente do catálogo local. Confira o código e o guia da BNCC.',
          );
        }
        final item = matches.first;
        final desc = item['descricao'] as String;
        final page = item['paginaMec'];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              page == null
                  ? 'Descrição do catálogo'
                  : 'Descrição oficial · MEC · PDF pág. $page',
              style: const TextStyle(
                fontWeight: FontWeight.bold,
                color: Color(0xff4338ca),
              ),
            ),
            Text(
              [
                item['categoria'],
                item['etapa'],
              ].whereType<String>().join(' · '),
            ),
            const SizedBox(height: 6),
            SelectableText(desc),
            if (widget.onUse != null)
              TextButton(
                onPressed: () => widget.onUse!(desc),
                child: const Text('Usar descrição como ponto de partida'),
              ),
          ],
        );
      },
    );
  }
}
