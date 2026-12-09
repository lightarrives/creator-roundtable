import 'dart:io';
import 'dart:ui' as ui;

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
          if (shadowOnly) {
            return const RoundtableFloorShadow(opacity: .26, falloffStart: .10);
          }
          Widget portraitImage([Key? key]) => Image.file(
                file,
                key: key,
                alignment: Alignment.bottomCenter,
                fit: BoxFit.contain,
                filterQuality: FilterQuality.medium,
                excludeFromSemantics: true,
                errorBuilder: (_, __, ___) => const SizedBox.shrink(),
              );
          return Stack(
            clipBehavior: Clip.none,
            fit: StackFit.expand,
            children: [
              RoundtableSilhouetteShadow(
                opacity: .42,
                maskStart: .62,
                maskEnd: .86,
                dyFactor: .020,
                blurX: 9.0,
                blurY: 4.5,
                child: portraitImage(),
              ),
              RoundtableSilhouetteShadow(
                opacity: .80,
                maskStart: .76,
                maskEnd: .90,
                dyFactor: .009,
                blurX: 2.8,
                blurY: 1.6,
                child: portraitImage(),
              ),
              portraitImage(ValueKey('generated-seat-$slot')),
            ],
          );
        },
      );
}

/// Projects a pixel-accurate floor contact shadow from a cutout's alpha mask.
class RoundtableSilhouetteShadow extends StatelessWidget {
  const RoundtableSilhouetteShadow({
    super.key,
    required this.child,
    required this.opacity,
    required this.maskStart,
    required this.maskEnd,
    required this.dyFactor,
    required this.blurX,
    required this.blurY,
  });

  final Widget child;
  final double opacity, maskStart, maskEnd, dyFactor, blurX, blurY;

  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final dy = constraints.maxHeight * dyFactor;
            return Stack(
              clipBehavior: Clip.none,
              fit: StackFit.expand,
              children: [
                Positioned(
                  left: -24,
                  right: -24,
                  top: 0,
                  bottom: -24,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
                    child: Transform.translate(
                      offset: Offset(0, dy),
                      child: ImageFiltered(
                        imageFilter: ui.ImageFilter.blur(
                          sigmaX: blurX,
                          sigmaY: blurY,
                          tileMode: ui.TileMode.decal,
                        ),
                        child: ShaderMask(
                          blendMode: BlendMode.dstIn,
                          shaderCallback: (bounds) => LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: const [
                              Colors.transparent,
                              Colors.white,
                            ],
                            stops: [maskStart, maskEnd],
                          ).createShader(bounds),
                          child: ColorFiltered(
                            colorFilter: ColorFilter.mode(
                              const Color(0xff0d0805)
                                  .withValues(alpha: opacity),
                              BlendMode.srcIn,
                            ),
                            child: child,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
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
  Widget build(BuildContext context) {
    const base = Color(0xff140e0a);
    final midStop = falloffStart + (1 - falloffStart) * .52;
    return IgnorePointer(
      child: FittedBox(
        fit: BoxFit.fill,
        child: SizedBox.square(
          dimension: 100,
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(
                colors: [
                  base.withValues(alpha: opacity),
                  base.withValues(alpha: opacity * .42),
                  base.withValues(alpha: 0),
                ],
                stops: [falloffStart, midStop, 1],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
