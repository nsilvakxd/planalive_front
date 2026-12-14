import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

int planImageWidth(Map<dynamic, dynamic> block) =>
    ((block['imageWidth'] as num?)?.toInt() ?? 100).clamp(25, 100);

class PlanBlockImage extends StatelessWidget {
  const PlanBlockImage({
    super.key,
    required this.block,
    required this.loadImage,
    this.maxHeight = 420,
  });

  final Map<String, dynamic> block;
  final Future<Uint8List> Function(int) loadImage;
  final double maxHeight;

  @override
  Widget build(BuildContext context) {
    final id = (block['mediaId'] as num?)?.toInt();
    final url = block['image']?.toString().trim() ?? '';
    if (id == null && url.isEmpty) return const SizedBox.shrink();
    const unavailable = Text('Imagem indisponível');
    final uri = Uri.tryParse(url);
    if (id == null &&
        (uri == null ||
            !uri.hasAuthority ||
            (uri.scheme != 'http' && uri.scheme != 'https'))) {
      return unavailable;
    }
    final alignment = switch (block['imageAlign']) {
      'left' => Alignment.centerLeft,
      'right' => Alignment.centerRight,
      _ => Alignment.center,
    };
    final widthFactor = planImageWidth(block) / 100;
    return FractionallySizedBox(
      alignment: alignment,
      widthFactor: widthFactor,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight * widthFactor),
        child:
            id == null
                ? Image.network(
                  url,
                  fit: BoxFit.contain,
                  errorBuilder: (_, _, _) => unavailable,
                )
                : FutureBuilder<Uint8List>(
                  key: ValueKey(id),
                  future: loadImage(id),
                  builder: (context, snapshot) {
                    if (snapshot.hasError) return unavailable;
                    if (!snapshot.hasData) {
                      return const Center(
                        child: Padding(
                          padding: EdgeInsets.all(AppSpace.md),
                          child: CircularProgressIndicator(),
                        ),
                      );
                    }
                    return Image.memory(
                      snapshot.data!,
                      fit: BoxFit.contain,
                      errorBuilder: (_, _, _) => unavailable,
                    );
                  },
                ),
      ),
    );
  }
}
