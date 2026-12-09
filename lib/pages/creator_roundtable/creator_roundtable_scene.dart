import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';

import '../../config/client_assets.dart';
import 'creator_roundtable_seat_layer.dart';

/// Stable slot IDs are independent of the number of occupied seats.
class RoundtableGeometry {
  RoundtableGeometry(int count) : tier = count <= 3 ? 0 : (count <= 6 ? 1 : 2);

  final int tier;
  double get tableScale => const [.76, .88, 1.0][tier];

  // This camera matches the room and every table render.
  static const _cameraHeight = 5.24;
  static const _cameraZ = 6.45;
  static final _pitch = math.atan2(_cameraHeight - 1.10, _cameraZ);
  static final _focalLength = .5 / math.tan(17 * math.pi / 180);
  static final _sinPitch = math.sin(_pitch);
  static final _cosPitch = math.cos(_pitch);

  // All 8 seats form a symmetric audience-facing horseshoe around the back and
  // upper sides of the table so nobody sits with their back to the viewer.
  static const _chairCenters = [
    Offset(-0.56, -1.80),
    Offset(0.56, -1.80),
    Offset(-1.62, -1.52),
    Offset(1.62, -1.52),
    Offset(-2.05, -0.74),
    Offset(2.05, -0.74),
    Offset(-2.12, 0.04),
    Offset(2.12, 0.04),
  ];

  Offset _project(Offset ground, double height) {
    final forward = _cameraZ - ground.dy;
    final below = _cameraHeight - height;
    final depth = forward * _cosPitch + below * _sinPitch;
    final up = forward * _sinPitch - below * _cosPitch;
    return Offset(
      .5 +
          ground.dx *
              _focalLength /
              (depth * creatorRoundtableSceneSize.aspectRatio),
      .5 - up * _focalLength / depth,
    );
  }

  Offset _chair(int slot) => _chairCenters[slot] * tableScale;

  Rect seat(int slot) {
    final chair = _chair(slot);
    final feet = _project(chair, 0);
    final head = _project(chair, 2.04);
    final height = feet.dy - head.dy;
    // The box is wide enough to keep a seated silhouette at its projected height.
    final width = height * .63;
    return Rect.fromLTWH(head.dx - width / 2, head.dy, width, height);
  }

  Rect badge(int slot) {
    final head = _project(_chair(slot), 2.04);
    return Rect.fromCenter(
      center: head + const Offset(0, -.034),
      width: .098,
      height: .048,
    );
  }

  Rect framing(
    Size viewport,
    Iterable<int> occupied,
    double bottomControlsHeight,
  ) {
    // Visible bounds of the three transparent table assets, rounded outward.
    var subject = const [
      Rect.fromLTRB(.323, .384, .677, .719),
      Rect.fromLTRB(.294, .370, .706, .725),
      Rect.fromLTRB(.265, .358, .735, .731),
    ][tier];
    final framedSeats = tier == 2
        ? Iterable<int>.generate(creatorRoundtableMaxSeats)
        : occupied;
    for (final slot in framedSeats) {
      subject =
          subject.expandToInclude(seat(slot)).expandToInclude(badge(slot));
    }

    final aspectRatio = creatorRoundtableSceneSize.aspectRatio;
    final target = applyBoxFit(
      BoxFit.contain,
      creatorRoundtableSceneSize,
      viewport,
    ).destination;
    final margin = math.min(16.0, viewport.shortestSide * .05);
    final visible = Rect.fromLTRB(
      margin,
      math.min(56.0, viewport.height * .4),
      viewport.width - margin,
      viewport.height -
          math.min(
              math.max(margin, bottomControlsHeight + 8), viewport.height * .4),
    );
    final preferredZoom = switch (occupied.length) {
      0 || 1 => 1.60,
      2 || 3 => 1.43,
      4 || 5 || 6 => 1.24,
      _ => 1.05,
    };
    final width = math.min(
      target.width * preferredZoom,
      math.min(visible.width / subject.width,
          visible.height * aspectRatio / subject.height),
    );
    final height = width / aspectRatio;

    // Keep the optical center unless moving it is needed to include every seat.
    double keepVisible(double preferred, double min, double max) =>
        preferred.clamp(min, math.max(min, max));
    return Rect.fromLTWH(
      keepVisible(
          (viewport.width - width) / 2,
          visible.left - subject.left * width,
          visible.right - subject.right * width),
      keepVisible(
          (viewport.height - height) / 2,
          visible.top - subject.top * height,
          visible.bottom - subject.bottom * height),
      width,
      height,
    );
  }

  Rect chairShadow(int slot) {
    final anchor = _chair(slot) + const Offset(0, -.06);
    final center = _project(anchor, 0);
    final edge = _project(anchor + const Offset(.70, 0), 0);
    final near = _project(anchor + const Offset(0, .44), 0);
    return Rect.fromCenter(
      center: center,
      width: (edge.dx - center.dx) * 2,
      height: (near.dy - center.dy) * 2,
    );
  }

  // Match the table render's two rotated elliptical bases on the floor plane.
  Rect tableFoot(int side) {
    const radius = .221;
    final yaw = side * .20;
    final center = _project(Offset(side * .66 * 1.15 * tableScale, 0), 0);
    var bounds = Rect.fromPoints(center, center);
    for (var point = 0; point < 24; point++) {
      final angle = point * 2 * math.pi / 24;
      final x = radius * math.cos(angle);
      final z = radius * 1.73 * math.sin(angle);
      final ground = Offset(
        (side * .66 + x * math.cos(yaw) + z * math.sin(yaw)) *
            1.15 *
            tableScale,
        (z * math.cos(yaw) - x * math.sin(yaw)) * .98 * tableScale,
      );
      final edge = _project(ground, 0);
      bounds = bounds.expandToInclude(Rect.fromPoints(edge, edge));
    }
    return bounds;
  }

  Rect get tableShadow {
    final center = _project(Offset(0, .18 * tableScale), 0);
    final edge = _project(Offset(1.78 * tableScale, .18 * tableScale), 0);
    final near = _project(Offset(0, 1.22 * tableScale), 0);
    return Rect.fromCenter(
      center: center,
      width: (edge.dx - center.dx) * 2,
      height: (near.dy - center.dy) * 2,
    );
  }
}

class CreatorRoundtableScene extends StatefulWidget {
  const CreatorRoundtableScene({
    super.key,
    required this.portraits,
    required this.badges,
    this.bottomControlsHeight = 0,
    this.showZoomControls = true,
  });

  final Map<int, Future<File?>?> portraits;
  final Map<int, Widget> badges;
  final double bottomControlsHeight;
  final bool showZoomControls;

  @override
  State<CreatorRoundtableScene> createState() => _CreatorRoundtableSceneState();
}

class _CreatorRoundtableSceneState extends State<CreatorRoundtableScene> {
  static const _minZoom = .6;
  static const _maxZoom = 1.8;
  double _zoom = 1;

  @override
  void didUpdateWidget(CreatorRoundtableScene oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (RoundtableGeometry(oldWidget.badges.length).tier !=
        RoundtableGeometry(widget.badges.length).tier) {
      _zoom = 1;
    }
  }

  void _changeZoom(double factor) {
    setState(() => _zoom = (_zoom * factor).clamp(_minZoom, _maxZoom));
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final geometry = RoundtableGeometry(widget.badges.length);
        final duration = MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 280);
        final size = box.biggest;
        final art = geometry.framing(
          size,
          widget.badges.keys,
          widget.bottomControlsHeight,
        );
        Rect pixels(Rect rect) => Rect.fromLTWH(
            art.left + rect.left * art.width,
            art.top + rect.top * art.height,
            rect.width * art.width,
            rect.height * art.height);
        Widget positioned(Key key, Rect rect, Widget child) =>
            AnimatedPositioned.fromRect(
              key: key,
              rect: pixels(rect),
              duration: duration,
              curve: Curves.easeOutCubic,
              child: child,
            );
        Widget tableFootShadow(int side) {
          final foot = geometry.tableFoot(side);
          final shadow = Rect.fromCenter(
            center: foot.center + Offset(0, foot.height * .14),
            width: foot.width * 1.85,
            height: foot.height * 1.95,
          );
          return positioned(
            ValueKey('roundtable-foot-shadow-$side'),
            shadow,
            const Stack(fit: StackFit.expand, children: [
              RoundtableFloorShadow(opacity: .34, falloffStart: .18),
              Align(
                alignment: Alignment(0, .06),
                child: FractionallySizedBox(
                  widthFactor: .70,
                  heightFactor: .62,
                  child: RoundtableFloorShadow(opacity: .52, falloffStart: .45),
                ),
              ),
            ]),
          );
        }

        Widget person(int slot) => positioned(
              ValueKey('roundtable-person-$slot'),
              geometry.seat(slot),
              CreatorRoundtableSeatLayer(
                slot: slot,
                portrait: widget.portraits[slot],
              ),
            );
        return ClipRect(
            child: Stack(fit: StackFit.expand, children: [
          Image.asset(
            ClientAssets.path('assets/images/creator_roundtable_room.webp'),
            key: const ValueKey('roundtable-scene'),
            fit: BoxFit.cover,
            filterQuality: FilterQuality.medium,
            excludeFromSemantics: true,
          ),
          Transform.scale(
            key: const ValueKey('roundtable-viewer'),
            scale: _zoom,
            child: RepaintBoundary(
              child: Stack(fit: StackFit.expand, children: [
                positioned(
                    const ValueKey('roundtable-table-shadow'),
                    geometry.tableShadow,
                    const RoundtableFloorShadow(
                        opacity: .48, falloffStart: .24)),
                for (final side in const [-1, 1]) tableFootShadow(side),
                for (final slot in widget.badges.keys)
                  if (widget.portraits[slot] != null)
                    positioned(
                        ValueKey('roundtable-shadow-$slot'),
                        geometry.chairShadow(slot),
                        CreatorRoundtableSeatLayer(
                          slot: slot,
                          portrait: widget.portraits[slot],
                          shadowOnly: true,
                        )),
                for (final slot in const [0, 1, 2, 3, 4, 5, 6, 7])
                  if (widget.badges.containsKey(slot)) person(slot),
                AnimatedPositioned.fromRect(
                  rect: art,
                  duration: duration,
                  curve: Curves.easeOutCubic,
                  child: IgnorePointer(
                    child: AnimatedSwitcher(
                      duration: duration,
                      child: () {
                        Widget tableAsset() => Image.asset(
                              ClientAssets.path(
                                  'assets/images/creator_roundtable_table_${geometry.tier}.webp'),
                              width: art.width,
                              height: art.height,
                              fit: BoxFit.fill,
                              filterQuality: FilterQuality.medium,
                              excludeFromSemantics: true,
                              gaplessPlayback: true,
                            );
                        return Stack(
                          key: ValueKey('roundtable-table-${geometry.tier}'),
                          clipBehavior: Clip.none,
                          fit: StackFit.expand,
                          children: [
                            RoundtableSilhouetteShadow(
                              opacity: .82,
                              maskStart: .64,
                              maskEnd: .70,
                              dyFactor: .005,
                              blurX: 3.8,
                              blurY: 2.0,
                              child: tableAsset(),
                            ),
                            tableAsset(),
                          ],
                        );
                      }(),
                    ),
                  ),
                ),
                for (final entry in widget.badges.entries)
                  positioned(
                    ValueKey('roundtable-seat-${entry.key}'),
                    geometry.badge(entry.key),
                    Center(
                        child: FittedBox(
                            fit: BoxFit.scaleDown, child: entry.value)),
                  ),
              ]),
            ),
          ),
          if (widget.showZoomControls)
            Positioned(
              top: 12,
              left: 12,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: .88),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: Colors.white.withValues(alpha: .82)),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x1F0F202C),
                      blurRadius: 12,
                      offset: Offset(0, 3),
                    ),
                  ],
                ),
                child: Material(
                  type: MaterialType.transparency,
                  borderRadius: BorderRadius.circular(10),
                  clipBehavior: Clip.antiAlias,
                  child: SizedBox(
                    height: 34,
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      IconButton(
                        tooltip: '缩小圆桌',
                        padding: EdgeInsets.zero,
                        constraints:
                            const BoxConstraints.tightFor(width: 32, height: 34),
                        onPressed: _zoom > _minZoom
                            ? () => _changeZoom(1 / 1.2)
                            : null,
                        icon: const Icon(CupertinoIcons.minus, size: 14),
                      ),
                      TextButton(
                        key: const ValueKey('roundtable-zoom-reset'),
                        style: TextButton.styleFrom(
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          minimumSize: const Size(46, 34),
                          fixedSize: const Size.fromHeight(34),
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          foregroundColor: const Color(0xFF1B3440),
                          textStyle: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        onPressed: () => setState(() => _zoom = 1),
                        child: Text('${(_zoom * 100).round()}%'),
                      ),
                      IconButton(
                        tooltip: '放大圆桌',
                        padding: EdgeInsets.zero,
                        constraints:
                            const BoxConstraints.tightFor(width: 32, height: 34),
                        onPressed:
                            _zoom < _maxZoom ? () => _changeZoom(1.2) : null,
                        icon: const Icon(CupertinoIcons.add, size: 14),
                      ),
                    ]),
                  ),
                ),
              ),
            ),
        ]));
      });
}
