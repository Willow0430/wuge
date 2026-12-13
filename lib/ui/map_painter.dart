import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../models/station_map.dart';

/// 地图配色（支持深浅色）。
class MapPalette {
  final Color background;
  final Color hive;
  final Color postal;
  final Color area;
  final Color areaFill;
  final Color wall;
  final Color door;
  final Color entrance;
  final Color selected;
  final Color route;
  final Color label;
  final Color blockedOverlay;

  const MapPalette({
    required this.background,
    required this.hive,
    required this.postal,
    required this.area,
    required this.areaFill,
    required this.wall,
    required this.door,
    required this.entrance,
    required this.selected,
    required this.route,
    required this.label,
    required this.blockedOverlay,
  });

  static const light = MapPalette(
    background: Color(0xFFF7F7F5),
    hive: Color(0xFFDBE8FB),
    postal: Color(0xFFFDE6C8),
    area: Color(0xFFBBBBBB),
    areaFill: Color(0x33BBBBBB),
    wall: Color(0xFF888888),
    door: Color(0xFFE53935),
    entrance: Color(0xFFE0603C),
    selected: Color(0xFF2F6FED),
    route: Color(0xFFE0603C),
    label: Color(0xFF222222),
    blockedOverlay: Color(0x33FF0000),
  );

  static const dark = MapPalette(
    background: Color(0xFF18181A),
    hive: Color(0xFF27405F),
    postal: Color(0xFF5A4326),
    area: Color(0xFF555555),
    areaFill: Color(0x33555555),
    wall: Color(0xFF555555),
    door: Color(0xFFE53935),
    entrance: Color(0xFFE0603C),
    selected: Color(0xFF6C9BFF),
    route: Color(0xFFE0603C),
    label: Color(0xFFEEEEEE),
    blockedOverlay: Color(0x33FF0000),
  );
}

Color _shelfColor(Shelf s, MapPalette p) {
  switch (s.type) {
    case ShelfType.hive:
      return p.hive;
    case ShelfType.postal:
      return p.postal;
    default:
      return p.areaFill;
  }
}

class MapPainter extends CustomPainter {
  final StationMap map;
  final Set<String> selected;
  final List<Offset> route;
  final bool debug;
  final MapPalette palette;
  final Uint8List? blocked; // debug 用可通行/阻塞网格
  final int? gw, gh;
  final double? grid;
  final Offset? start; // 起点（入口/门）
  final Offset? end; // 终点

  MapPainter({
    required this.map,
    required this.selected,
    required this.route,
    required this.debug,
    required this.palette,
    this.blocked,
    this.gw,
    this.gh,
    this.grid,
    this.start,
    this.end,
  });

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(
        Rect.fromLTWH(0, 0, size.width, size.height),
        Paint()..color = palette.background);

    // 调试：阻塞格子
    if (debug && blocked != null && gw != null && gh != null && grid != null) {
      final paint = Paint()..color = palette.blockedOverlay;
      final g = grid!;
      for (int j = 0; j < gh!; j++) {
        for (int i = 0; i < gw!; i++) {
          if (blocked![j * gw! + i] == 1) {
            canvas.drawRect(
                Rect.fromLTWH(i * g, j * g, g, g), paint);
          }
        }
      }
    }

    // 货架
    for (final s in map.shelves) {
      _drawShelf(canvas, s);
    }

    // 墙
    final wallPaint = Paint()
      ..color = palette.wall
      ..strokeWidth = 5
      ..strokeCap = StrokeCap.round;
    for (final w in map.walls) {
      canvas.drawLine(Offset(w.x1, w.y1), Offset(w.x2, w.y2), wallPaint);
      if (debug) {
        final th = Paint()
          ..color = palette.wall.withValues(alpha: 0.35)
          ..strokeWidth = w.thickness
          ..strokeCap = StrokeCap.round;
        canvas.drawLine(Offset(w.x1, w.y1), Offset(w.x2, w.y2), th);
      }
    }

    // 门
    for (final d in map.doors) {
      _drawDoor(canvas, d);
    }

    // 入口
    for (final e in map.entrances) {
      canvas.drawCircle(Offset(e.x, e.y), 9, Paint()..color = palette.entrance);
      canvas.drawCircle(
          Offset(e.x, e.y), 9, Paint()..style = PaintingStyle.stroke ..strokeWidth = 2 ..color = Colors.white);
    }

    // 路线
    if (route.length >= 2) {
      _drawDashedPath(canvas, route, palette.route, 8, 5);
    }

    // 起点 / 终点标记
    if (start != null) {
      _drawMarker(canvas, start!, const Color(0xFF2E7D32), '起');
    }
    if (end != null) {
      _drawMarker(canvas, end!, const Color(0xFF1565C0), '终');
    }
  }

  void _drawMarker(Canvas canvas, Offset p, Color color, String text) {
    canvas.drawCircle(p, 11, Paint()..color = color);
    canvas.drawCircle(p, 11,
        Paint()..style = PaintingStyle.stroke ..strokeWidth = 2 ..color = Colors.white);
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 11,
          fontWeight: FontWeight.w600,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, Offset(p.dx - tp.width / 2, p.dy - tp.height / 2));
  }

  void _drawShelf(Canvas canvas, Shelf s) {
    final color = _shelfColor(s, palette);
    final rect = s.rect;
    final fill = Paint()..color = color;
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = s.isArea ? 2 : 1.5
      ..color = s.isArea ? palette.area : palette.wall;

    if (s.isArea) {
      canvas.drawRect(rect, fill);
      _drawDashedRect(canvas, rect, stroke, 4, 3);
    } else {
      canvas.drawRRect(
          RRect.fromRectAndRadius(rect, const Radius.circular(3)), fill);
      if (s.verified) {
        canvas.drawRRect(RRect.fromRectAndRadius(rect, const Radius.circular(3)),
            stroke);
      } else {
        _drawDashedRRect(canvas, rect, stroke, 4, 3);
      }
    }

    // 选中边框
    if (selected.contains(s.id)) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect.inflate(4), const Radius.circular(4)),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 4
          ..color = palette.selected,
      );
    }

    // 标签
    final tp = TextPainter(
      text: TextSpan(
        text: s.label,
        style: TextStyle(
          color: palette.label,
          fontSize: s.h < 30 ? 11 : 14,
          fontWeight: FontWeight.w500,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, Offset(s.cx - tp.width / 2, s.cy - tp.height / 2));
  }

  void _drawDoor(Canvas canvas, Door d) {
    canvas.drawCircle(Offset(d.x, d.y), 5, Paint()..color = palette.door);
    if (debug) {
      canvas.drawRect(
          d.clearRect, Paint()..color = palette.door.withValues(alpha: 0.25));
    }
  }

  void _drawDashedPath(Canvas canvas, List<Offset> pts, Color color,
      double dash, double gap) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    final path = Path()..moveTo(pts.first.dx, pts.first.dy);
    for (int i = 1; i < pts.length; i++) {
      path.lineTo(pts[i].dx, pts[i].dy);
    }
    final dashed = _dashPath(path, dash, gap);
    canvas.drawPath(dashed, paint);
  }

  void _drawDashedRect(Canvas canvas, Rect r, Paint paint, double dash,
      double gap) {
    final path = Path()
      ..addRect(r);
    canvas.drawPath(_dashPath(path, dash, gap), paint);
  }

  void _drawDashedRRect(Canvas canvas, Rect r, Paint paint, double dash,
      double gap) {
    final path = Path()
      ..addRRect(RRect.fromRectAndRadius(r, const Radius.circular(3)));
    canvas.drawPath(_dashPath(path, dash, gap), paint);
  }

  Path _dashPath(Path source, double dash, double gap) {
    final out = Path();
    for (final metric in source.computeMetrics()) {
      double distance = 0;
      bool draw = true;
      while (distance < metric.length) {
        final len = draw ? dash : gap;
        final end = (distance + len).clamp(0.0, metric.length);
        if (draw) {
          out.addPath(metric.extractPath(distance, end), Offset.zero);
        }
        distance += len;
        draw = !draw;
      }
    }
    return out;
  }

  @override
  bool shouldRepaint(covariant MapPainter old) =>
      old.selected != selected ||
      old.route != route ||
      old.debug != debug ||
      old.palette != palette ||
      old.blocked != blocked ||
      old.start != start ||
      old.end != end;
}
