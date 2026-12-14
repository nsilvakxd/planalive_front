import 'package:flutter/material.dart';

class PlanAliveLogo extends StatelessWidget {
  const PlanAliveLogo({super.key, this.horizontal = false});

  final bool horizontal;

  // Janelas sobre o JPEG original de 2048 px. As duas partes usam o mesmo asset.
  Widget _part(Rect region, double height) {
    final scale = height / region.height;
    return SizedBox(
      width: region.width * scale,
      height: height,
      child: Stack(
        children: [
          Positioned(
            left: -region.left * scale,
            top: -region.top * scale,
            child: Image.asset(
              'assets/branding/planalive.jpeg',
              width: 2048 * scale,
              height: 2048 * scale,
              filterQuality: FilterQuality.medium,
              excludeFromSemantics: true,
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Semantics(
    image: true,
    label: 'PlanAlive',
    child: FittedBox(
      fit: BoxFit.scaleDown,
      child: horizontal
          ? Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _part(const Rect.fromLTRB(606, 454, 1442, 1290), 46),
                const SizedBox(width: 9),
                _part(const Rect.fromLTRB(470, 1378, 1584, 1595), 27),
              ],
            )
          : _part(const Rect.fromLTRB(458, 448, 1590, 1600), 116),
    ),
  );
}
