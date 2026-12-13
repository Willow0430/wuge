import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../models/station_map.dart';
import 'map_painter.dart';

/// 点击命中的目标类型。
enum MapHitType { shelf, entrance, door }

/// 一次点击命中。
class MapHit {
  final String id;
  final MapHitType type;
  const MapHit(this.id, this.type);
}

/// 可缩放/拖动的地图视图。内部坐标系 = 地图原始坐标（0..width, 0..height）。
class MapView extends StatefulWidget {
  final StationMap map;
  final Set<String> selected;
  final List<Offset> route;
  final bool debug;
  final MapPalette palette;
  final Uint8List? blocked;
  final int? gw, gh;
  final Offset? startPoint;
  final Offset? endPoint;
  final void Function(MapHit hit)? onTap;

  const MapView({
    super.key,
    required this.map,
    required this.selected,
    required this.route,
    required this.debug,
    required this.palette,
    this.blocked,
    this.gw,
    this.gh,
    this.startPoint,
    this.endPoint,
    this.onTap,
  });

  @override
  State<MapView> createState() => _MapViewState();
}

class _MapViewState extends State<MapView> {
  final TransformationController _controller = TransformationController();
  bool _fitApplied = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _fitToView(BoxConstraints c) {
    final fit = math.min(c.maxWidth / widget.map.width, c.maxHeight / widget.map.height);
    final tx = (c.maxWidth - widget.map.width * fit) / 2;
    final ty = (c.maxHeight - widget.map.height * fit) / 2;
    _controller.value = Matrix4.translationValues(tx, ty, 0)
      ..multiply(Matrix4.diagonal3Values(fit, fit, 1.0));
  }

  MapHit? _hitTest(Offset local) {
    final map = widget.map;
    // 货架（后画的在上层 → 反向遍历）
    for (int i = map.shelves.length - 1; i >= 0; i--) {
      final s = map.shelves[i];
      if (s.containsPoint(local.dx, local.dy)) {
        return MapHit(s.id, MapHitType.shelf);
      }
    }
    // 门（扩大命中半径）
    for (final d in map.doors) {
      final dx = local.dx - d.x, dy = local.dy - d.y;
      if (dx * dx + dy * dy <= 15 * 15) {
        return MapHit(d.id, MapHitType.door);
      }
    }
    // 入口
    for (final e in map.entrances) {
      final dx = local.dx - e.x, dy = local.dy - e.y;
      if (dx * dx + dy * dy <= 18 * 18) {
        return MapHit(e.id, MapHitType.entrance);
      }
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      if (!_fitApplied) {
        _fitApplied = true;
        _fitToView(c);
      }
      final fit = math.min(c.maxWidth / widget.map.width, c.maxHeight / widget.map.height);
      return InteractiveViewer(
        transformationController: _controller,
        constrained: false,
        boundaryMargin: const EdgeInsets.all(80),
        minScale: fit * 0.6,
        maxScale: fit * 8,
        child: GestureDetector(
          onTapUp: (d) {
            final hit = _hitTest(d.localPosition);
            if (hit != null) widget.onTap?.call(hit);
          },
          child: SizedBox(
            width: widget.map.width,
            height: widget.map.height,
            child: CustomPaint(
              painter: MapPainter(
                map: widget.map,
                selected: widget.selected,
                route: widget.route,
                debug: widget.debug,
                palette: widget.palette,
                blocked: widget.blocked,
                gw: widget.gw,
                gh: widget.gh,
                grid: widget.map.grid.toDouble(),
                start: widget.startPoint,
                end: widget.endPoint,
              ),
            ),
          ),
        ),
      );
    });
  }
}
