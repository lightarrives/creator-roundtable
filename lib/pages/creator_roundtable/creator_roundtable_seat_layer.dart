import 'dart:io';

import 'package:flutter/material.dart';

const creatorRoundtableSceneSize = Size(1586, 992);
const creatorRoundtableMaxSeats = 8;

/// The scene owns placement and depth; the portrait keeps its natural ratio.
class CreatorRoundtableSeatLayer extends StatelessWidget {
  const CreatorRoundtableSeatLayer(
      {super.key, required this.slot, this.portrait, this.shadowOnly = false});

  final int slot;
  final Future<File?>? portrait;
  final bool shadowOnly;

  @override
  Widget build(BuildContext context) => FutureBuilder<File?>(
        key: ObjectKey(portrait),
        future: portrait,
        builder: (context, snapshot) {
          final file = snapshot.data;
          if (file == null) return const SizedBox.expand();
          if (shadowOnly) return const RoundtableFloorShadow(opacity: .34);
          return Image.file(
            file,
            key: ValueKey('generated-seat-$slot'),
            alignment: Alignment.bottomCenter,
            fit: BoxFit.contain,
            filterQuality: FilterQuality.medium,
            excludeFromSemantics: true,
            errorBuilder: (_, __, ___) => const SizedBox.shrink(),
          );
        },
      );
}

class RoundtableFloorShadow extends StatelessWidget {
  const RoundtableFloorShadow({
    super.key,
    required this.opacity,
    this.falloffStart = 0,
  });

  final double opacity;
  final double falloffStart;

  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: FittedBox(
          fit: BoxFit.fill,
          child: SizedBox.square(
            dimension: 100,
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  colors: [
                    const Color(0xff211a16).withValues(alpha: opacity),
                    const Color(0x00211a16),
                  ],
                  stops: [falloffStart, 1],
                ),
              ),
            ),
          ),
        ),
      );
}
