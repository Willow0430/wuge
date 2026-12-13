import 'dart:math' as math;
import 'dart:ui';

/// 货架类型。
class ShelfType {
  static const hive = 'hive'; // 丰巢（蓝）
  static const postal = 'postal'; // 邮政（橙）
  static const area = 'area'; // 京东/顺丰（灰）
}

/// 货架 / 取件区域。area 类型也当作可选中目标参与路线计算。
class Shelf {
  final String id;
  final String label;
  final String type; // hive / postal / area
  final int? number; // 用于 OCR 匹配的编号；area 为 null
  final double x, y, w, h;
  final bool verified; // false = 编号或位置未核对，界面用虚线框

  const Shelf({
    required this.id,
    required this.label,
    required this.type,
    required this.number,
    required this.x,
    required this.y,
    required this.w,
    required this.h,
    required this.verified,
  });

  double get cx => x + w / 2;
  double get cy => y + h / 2;

  Rect get rect => Rect.fromLTWH(x, y, w, h);

  bool get isArea => type == ShelfType.area;

  /// 判断某点是否在货架矩形内。
  bool containsPoint(double px, double py) =>
      px >= x && px < x + w && py >= y && py < y + h;

  /// 判断线段是否与货架矩形相交（用于路线校验）。
  bool intersectsSegment(double ax, double ay, double bx, double by) {
    // 线段端点之一在矩形内 → 相交
    if (containsPoint(ax, ay) || containsPoint(bx, by)) return true;
    // 与四条边相交检测
    return _segSeg(ax, ay, bx, by, x, y, x + w, y) ||
        _segSeg(ax, ay, bx, by, x + w, y, x + w, y + h) ||
        _segSeg(ax, ay, bx, by, x + w, y + h, x, y + h) ||
        _segSeg(ax, ay, bx, by, x, y + h, x, y);
  }

  factory Shelf.fromJson(Map<String, dynamic> j) => Shelf(
        id: j['id'] as String,
        label: (j['label'] ?? j['id']) as String,
        type: j['type'] as String,
        number: j['number'] as int?,
        x: (j['x'] as num).toDouble(),
        y: (j['y'] as num).toDouble(),
        w: (j['w'] as num).toDouble(),
        h: (j['h'] as num).toDouble(),
        verified: (j['verified'] ?? true) as bool,
      );
}

/// 墙段（带厚度）。可以是任意方向的线段。
class Wall {
  final String id;
  final String name;
  final double x1, y1, x2, y2;
  final double thickness;

  const Wall({
    required this.id,
    required this.name,
    required this.x1,
    required this.y1,
    required this.x2,
    required this.y2,
    required this.thickness,
  });

  bool get isHorizontal => (y1 - y2).abs() < (x1 - x2).abs();

  /// 墙的包围盒（含厚度）。
  Rect get bounds {
    final h = thickness / 2;
    final minX = (x1 < x2 ? x1 : x2) - h;
    final maxX = (x1 < x2 ? x2 : x1) + h;
    final minY = (y1 < y2 ? y1 : y2) - h;
    final maxY = (y1 < y2 ? y2 : y1) + h;
    return Rect.fromLTRB(minX, minY, maxX, maxY);
  }

  /// 点是否在墙（含厚度）内。
  bool containsPoint(double px, double py) {
    final h = thickness / 2;
    final minX = (x1 < x2 ? x1 : x2) - h;
    final maxX = (x1 < x2 ? x2 : x1) + h;
    final minY = (y1 < y2 ? y1 : y2) - h;
    final maxY = (y1 < y2 ? y2 : y1) + h;
    if (px < minX || px > maxX || py < minY || py > maxY) return false;
    // 到线段距离
    return _distToSeg(px, py, x1, y1, x2, y2) <= h;
  }

  /// 线段是否与墙（含厚度）相交。简化：线段与墙段包围盒相交且与墙段本身距离足够近。
  bool intersectsSegment(double ax, double ay, double bx, double by) {
    final h = thickness / 2;
    // 端点落在墙内
    if (containsPoint(ax, ay) || containsPoint(bx, by)) return true;
    // 线段与墙段（含厚度矩形近似）相交
    final minX = (x1 < x2 ? x1 : x2) - h;
    final maxX = (x1 < x2 ? x2 : x1) + h;
    final minY = (y1 < y2 ? y1 : y2) - h;
    final maxY = (y1 < y2 ? y2 : y1) + h;
    return _segRect(ax, ay, bx, by, minX, minY, maxX, maxY);
  }

  factory Wall.fromJson(Map<String, dynamic> j) => Wall(
        id: j['id'] as String,
        name: (j['name'] ?? j['id']) as String,
        x1: (j['x1'] as num).toDouble(),
        y1: (j['y1'] as num).toDouble(),
        x2: (j['x2'] as num).toDouble(),
        y2: (j['y2'] as num).toDouble(),
        thickness: (j['thickness'] ?? 8).toDouble(),
      );
}

/// 门。门在墙上“挖”出一个开口。
class Door {
  final String id;
  final String name;
  final double x, y; // 中心点
  final double width; // 开口宽度（沿墙方向）
  final double depth; // 开口深度（穿墙方向）
  final String axis; // horizontal / vertical
  final String? wallId;

  const Door({
    required this.id,
    required this.name,
    required this.x,
    required this.y,
    required this.width,
    required this.depth,
    required this.axis,
    this.wallId,
  });

  /// 开口的矩形区域（用于把墙“打通”）。
  Rect get clearRect {
    if (axis == 'vertical') {
      return Rect.fromLTRB(
          x - depth / 2, y - width / 2, x + depth / 2, y + width / 2);
    }
    return Rect.fromLTRB(
        x - width / 2, y - depth / 2, x + width / 2, y + depth / 2);
  }

  factory Door.fromJson(Map<String, dynamic> j) => Door(
        id: j['id'] as String,
        name: (j['name'] ?? j['id']) as String,
        x: (j['x'] as num).toDouble(),
        y: (j['y'] as num).toDouble(),
        width: (j['width'] as num).toDouble(),
        depth: (j['depth'] ?? 16).toDouble(),
        axis: (j['axis'] ?? 'horizontal') as String,
        wallId: j['wallId'] as String?,
      );
}

/// 入口（四个角）。
class Entrance {
  final String id;
  final String name;
  final double x, y;

  const Entrance({required this.id, required this.name, required this.x, required this.y});

  factory Entrance.fromJson(Map<String, dynamic> j) => Entrance(
        id: j['id'] as String,
        name: j['name'] as String,
        x: (j['x'] as num).toDouble(),
        y: (j['y'] as num).toDouble(),
      );
}

/// 整张地图。
class StationMap {
  final String name;
  final double width;
  final double height;
  final int grid;
  final bool calibrated;
  final List<Shelf> shelves;
  final List<Wall> walls;
  final List<Door> doors;
  final List<Entrance> entrances;

  const StationMap({
    required this.name,
    required this.width,
    required this.height,
    required this.grid,
    required this.calibrated,
    required this.shelves,
    required this.walls,
    required this.doors,
    required this.entrances,
  });

  Shelf? shelfById(String id) {
    for (final s in shelves) {
      if (s.id == id) return s;
    }
    return null;
  }

  /// 所有可选目标：货架 + 区域。
  List<Shelf> get selectable => shelves;

  factory StationMap.fromJson(Map<String, dynamic> j) {
    final m = j['meta'] as Map<String, dynamic>;
    return StationMap(
      name: m['name'] as String,
      width: (m['width'] as num).toDouble(),
      height: (m['height'] as num).toDouble(),
      grid: (m['grid'] ?? 5) as int,
      calibrated: (m['calibrated'] ?? false) as bool,
      shelves: (j['shelves'] as List)
          .map((e) => Shelf.fromJson(e as Map<String, dynamic>))
          .toList(),
      walls: (j['walls'] as List)
          .map((e) => Wall.fromJson(e as Map<String, dynamic>))
          .toList(),
      doors: (j['doors'] as List)
          .map((e) => Door.fromJson(e as Map<String, dynamic>))
          .toList(),
      entrances: (j['entrances'] as List)
          .map((e) => Entrance.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
  }
}

// ---------- 几何辅助 ----------

double _cross(double ox, double oy, double ax, double ay, double bx, double by) =>
    (ax - ox) * (by - oy) - (ay - oy) * (bx - ox);

bool _onSeg(double ox, double oy, double ax, double ay, double bx, double by) =>
    ox >= (ax < bx ? ax : bx) - 1e-9 &&
    ox <= (ax < bx ? bx : ax) + 1e-9 &&
    oy >= (ay < by ? ay : by) - 1e-9 &&
    oy <= (ay < by ? by : ay) + 1e-9;

bool _segSeg(double ax, double ay, double bx, double by, double cx, double cy,
    double dx, double dy) {
  final d1 = _cross(cx, cy, dx, dy, ax, ay);
  final d2 = _cross(cx, cy, dx, dy, bx, by);
  final d3 = _cross(ax, ay, bx, by, cx, cy);
  final d4 = _cross(ax, ay, bx, by, dx, dy);
  if (((d1 > 0 && d2 < 0) || (d1 < 0 && d2 > 0)) &&
      ((d3 > 0 && d4 < 0) || (d3 < 0 && d4 > 0))) {
    return true;
  }
  if (d1.abs() < 1e-9 && _onSeg(ax, ay, cx, cy, dx, dy)) return true;
  if (d2.abs() < 1e-9 && _onSeg(bx, by, cx, cy, dx, dy)) return true;
  if (d3.abs() < 1e-9 && _onSeg(cx, cy, ax, ay, bx, by)) return true;
  if (d4.abs() < 1e-9 && _onSeg(dx, dy, ax, ay, bx, by)) return true;
  return false;
}

bool _segRect(double ax, double ay, double bx, double by, double minX,
    double minY, double maxX, double maxY) {
  // 端点在内
  if (ax >= minX && ax <= maxX && ay >= minY && ay <= maxY) return true;
  if (bx >= minX && bx <= maxX && by >= minY && by <= maxY) return true;
  // 与四条边相交
  return _segSeg(ax, ay, bx, by, minX, minY, maxX, minY) ||
      _segSeg(ax, ay, bx, by, maxX, minY, maxX, maxY) ||
      _segSeg(ax, ay, bx, by, maxX, maxY, minX, maxY) ||
      _segSeg(ax, ay, bx, by, minX, maxY, minX, minY);
}

double _distToSeg(double px, double py, double x1, double y1, double x2, double y2) {
  final dx = x2 - x1, dy = y2 - y1;
  final len2 = dx * dx + dy * dy;
  var t = len2 == 0 ? 0.0 : ((px - x1) * dx + (py - y1) * dy) / len2;
  t = t.clamp(0.0, 1.0);
  final cx = x1 + t * dx, cy = y1 + t * dy;
  final ex = px - cx, ey = py - cy;
  return math.sqrt(ex * ex + ey * ey);
}
