import 'dart:io';
import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:wuge/models/station_map.dart';
import 'package:wuge/services/map_loader.dart';
import 'package:wuge/services/routing/path_smoothing.dart';
import 'package:wuge/services/routing/routing_engine.dart';

StationMap loadMap() {
  final f = File('assets/map/station_map.json');
  return MapLoader.parse(f.readAsStringSync());
}

RouteResult compute(
    StationMap map, String start, String end, List<String> shelves) {
  final engine = RoutingEngine(map);
  final planner = RoutePlanner(engine);
  return planner.compute(
      RouteRequest(startId: start, endId: end, shelfIds: shelves));
}

Door? doorOf(StationMap map, String id) {
  for (final d in map.doors) {
    if (d.id == id) return d;
  }
  return null;
}

// ---- 几何辅助：线段与矩形相交 ----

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
  if (d1.abs() < 1e-9 && _onSeg(ax, ay, cx, cy, dx, dy)) {
    return true;
  }
  if (d2.abs() < 1e-9 && _onSeg(bx, by, cx, cy, dx, dy)) {
    return true;
  }
  if (d3.abs() < 1e-9 && _onSeg(cx, cy, ax, ay, bx, by)) {
    return true;
  }
  if (d4.abs() < 1e-9 && _onSeg(dx, dy, ax, ay, bx, by)) {
    return true;
  }
  return false;
}

bool _segRect(Offset a, Offset b, Rect r) {
  if (r.contains(a) || r.contains(b)) {
    return true;
  }
  return _segSeg(a.dx, a.dy, b.dx, b.dy, r.left, r.top, r.right, r.top) ||
      _segSeg(a.dx, a.dy, b.dx, b.dy, r.right, r.top, r.right, r.bottom) ||
      _segSeg(a.dx, a.dy, b.dx, b.dy, r.right, r.bottom, r.left, r.bottom) ||
      _segSeg(a.dx, a.dy, b.dx, b.dy, r.left, r.bottom, r.left, r.top);
}

/// 路线是否穿过某个门（开口矩形）。
bool routePassesDoor(List<Offset> route, Door door) {
  final r = door.clearRect.inflate(4);
  for (int i = 0; i < route.length - 1; i++) {
    if (_segRect(route[i], route[i + 1], r)) {
      return true;
    }
  }
  return false;
}

/// 路线每一段是否都不与墙/货架相交（用网格视线判断，门已挖开）。
bool routeIsClear(StationMap map, List<Offset> route) {
  final engine = RoutingEngine(map);
  final smoother = PathSmoother(engine.blocked, engine.gw, engine.gh, engine.grid);
  for (int i = 0; i < route.length - 1; i++) {
    if (!smoother.lineOfSight(route[i], route[i + 1])) {
      return false;
    }
  }
  return true;
}

void main() {
  final map = loadMap();

  group('路线必须走门', () {
    test('①→内31 必须经过 中间下门 或 右上门', () {
      final res = compute(map, 'e1', 'e4', ['内31']);
      expect(res.ok, isTrue, reason: res.error ?? '');
      final viaZj = routePassesDoor(res.points, doorOf(map, 'zj')!);
      final viaYs = routePassesDoor(res.points, doorOf(map, 'ys')!);
      expect(viaZj || viaYs, isTrue,
          reason: '应经中间下门或右上门，实际路线：${res.points}');
    });

    test('厅→44 必须经过 内门', () {
      // 从中间下门（下厅）出发，到 44 必须穿过内门才能进入上厅。
      final res = compute(map, 'zj', 'e4', ['44']);
      expect(res.ok, isTrue, reason: res.error ?? '');
      expect(routePassesDoor(res.points, doorOf(map, 'nm')!), isTrue,
          reason: '下厅→44 应经过内门');
    });

    test('①→京东区 必须经过 京东门', () {
      final res = compute(map, 'e1', 'e4', ['京东']);
      expect(res.ok, isTrue, reason: res.error ?? '');
      expect(routePassesDoor(res.points, doorOf(map, 'jd')!), isTrue,
          reason: '①→京东区 应经过京东门');
    });

    test('①→顺丰区 必须经过 顺丰门', () {
      final res = compute(map, 'e1', 'e4', ['顺丰']);
      expect(res.ok, isTrue, reason: res.error ?? '');
      expect(routePassesDoor(res.points, doorOf(map, 'sf')!), isTrue,
          reason: '①→顺丰区 应经过顺丰门');
    });
  });

  group('路线不穿墙/不穿货架', () {
    test('随机 5 组货架，每一段都不与墙/货架相交', () {
      final candidates = map.shelves
          .where((s) => s.type != 'area')
          .map((s) => s.id)
          .toList();
      final rng = math.Random(42);
      for (int t = 0; t < 5; t++) {
        final ids = <String>{};
        final count = 2 + rng.nextInt(5); // 2..6 个
        while (ids.length < count) {
          ids.add(candidates[rng.nextInt(candidates.length)]);
        }
        final res = compute(map, 'e1', 'e4', ids.toList());
        expect(res.ok, isTrue,
            reason: '第$t组 ${ids.toList()} 不可达：${res.error}');
        expect(routeIsClear(map, res.points), isTrue,
            reason: '第$t组 ${ids.toList()} 路线穿墙/穿货架');
      }
    });

    test('所有货架逐一起点可达性（排除区域）', () {
      // 抽样校验若干关键货架都能被规划出来。
      const keys = ['内31', '44', '内23', '34', '35', '48', '49', '50', '51', '46'];
      for (final id in keys) {
        final res = compute(map, 'e1', 'e4', [id]);
        expect(res.ok, isTrue, reason: '$id 不可达：${res.error}');
      }
    });
  });
}
