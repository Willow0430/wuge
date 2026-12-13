import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import '../../models/station_map.dart';
import 'path_smoothing.dart';
import 'tsp.dart';

/// 一次 Dijkstra 的结果。
class DijkstraResult {
  final Float64List dist;
  final Int32List prev;
  DijkstraResult(this.dist, this.prev);
}

/// 网格寻路引擎。
///
/// 可通行区域 = 整个地图 - 货架(hive/postal) - 墙(含厚度)。
/// 门在墙上“挖”出开口；京东/顺丰区(area)视为可通行的房间（本身不阻塞）。
class RoutingEngine {
  final StationMap map;
  final double grid;
  final int gw, gh;
  final Uint8List blocked;

  RoutingEngine(this.map)
      : grid = map.grid.toDouble(),
        gw = (map.width / map.grid).ceil(),
        gh = (map.height / map.grid).ceil(),
        blocked = Uint8List(
            (map.width / map.grid).ceil() * (map.height / map.grid).ceil()) {
    _build();
  }

  int get cellCount => gw * gh;

  int _idx(int i, int j) => j * gw + i;
  bool _inBounds(int i, int j) => i >= 0 && j >= 0 && i < gw && j < gh;
  bool isBlocked(int i, int j) => !_inBounds(i, j) || blocked[_idx(i, j)] == 1;

  double cellX(int i) => i * grid + grid / 2;
  double cellY(int j) => j * grid + grid / 2;
  Offset cellCenter(int i, int j) => Offset(cellX(i), cellY(j));

  void _build() {
    // 1) 墙（含厚度）阻塞
    for (final w in map.walls) {
      _blockWall(w);
    }
    // 2) 门挖开口（只清掉墙的阻塞；货架随后会重新阻塞）
    for (final d in map.doors) {
      _carveDoor(d);
    }
    // 3) 货架阻塞（area 区域可通行，不阻塞）
    for (final s in map.shelves) {
      if (s.isArea) continue;
      _blockRect(s.x, s.y, s.w, s.h);
    }
  }

  void _blockRect(double x, double y, double w, double h) {
    final i0 = (x / grid).floor().clamp(0, gw - 1);
    final i1 = ((x + w) / grid).floor().clamp(0, gw - 1);
    final j0 = (y / grid).floor().clamp(0, gh - 1);
    final j1 = ((y + h) / grid).floor().clamp(0, gh - 1);
    for (int j = j0; j <= j1; j++) {
      for (int i = i0; i <= i1; i++) {
        final cx = cellX(i), cy = cellY(j);
        if (cx >= x && cx < x + w && cy >= y && cy < y + h) {
          blocked[_idx(i, j)] = 1;
        }
      }
    }
  }

  void _blockWall(Wall w) {
    final h = w.thickness / 2;
    final minX = math.min(w.x1, w.x2) - h, maxX = math.max(w.x1, w.x2) + h;
    final minY = math.min(w.y1, w.y2) - h, maxY = math.max(w.y1, w.y2) + h;
    final i0 = (minX / grid).floor().clamp(0, gw - 1);
    final i1 = (maxX / grid).floor().clamp(0, gw - 1);
    final j0 = (minY / grid).floor().clamp(0, gh - 1);
    final j1 = (maxY / grid).floor().clamp(0, gh - 1);
    for (int j = j0; j <= j1; j++) {
      for (int i = i0; i <= i1; i++) {
        if (w.containsPoint(cellX(i), cellY(j))) blocked[_idx(i, j)] = 1;
      }
    }
  }

  void _carveDoor(Door d) {
    final r = d.clearRect;
    final i0 = (r.left / grid).floor().clamp(0, gw - 1);
    final i1 = (r.right / grid).floor().clamp(0, gw - 1);
    final j0 = (r.top / grid).floor().clamp(0, gh - 1);
    final j1 = (r.bottom / grid).floor().clamp(0, gh - 1);
    for (int j = j0; j <= j1; j++) {
      for (int i = i0; i <= i1; i++) {
        final cx = cellX(i), cy = cellY(j);
        if (cx >= r.left && cx <= r.right && cy >= r.top && cy <= r.bottom) {
          blocked[_idx(i, j)] = 0;
        }
      }
    }
  }

  /// 找 (x,y) 附近的可通行格子（半径逐步扩大）。
  List<int> cellsNear(double x, double y, {double r = 5, double maxFactor = 10}) {
    for (double R = r; R <= r * maxFactor; R += r) {
      final res = <int>[];
      final i0 = math.max(0, ((x - R) / grid).floor());
      final i1 = math.min(gw - 1, ((x + R) / grid).floor());
      final j0 = math.max(0, ((y - R) / grid).floor());
      final j1 = math.min(gh - 1, ((y + R) / grid).floor());
      for (int j = j0; j <= j1; j++) {
        for (int i = i0; i <= i1; i++) {
          if (blocked[_idx(i, j)] == 1) continue;
          final cx = cellX(i), cy = cellY(j);
          if ((cx - x) * (cx - x) + (cy - y) * (cy - y) <= R * R) {
            res.add(_idx(i, j));
          }
        }
      }
      if (res.isNotEmpty) return res;
    }
    return [];
  }

  /// 货架取件点：货架旁边最近的可通行格子（不能是货架内部）。
  /// 对四周被围住的货架，半径会扩到足够大直到找到能走到的格子。
  List<int> shelfPickupCells(Shelf s, {double maxR = 120}) {
    for (double R = 10; R <= maxR; R += 10) {
      final res = <int>[];
      final i0 = math.max(0, ((s.x - R) / grid).floor());
      final i1 = math.min(gw - 1, ((s.x + s.w + R) / grid).floor());
      final j0 = math.max(0, ((s.y - R) / grid).floor());
      final j1 = math.min(gh - 1, ((s.y + s.h + R) / grid).floor());
      for (int j = j0; j <= j1; j++) {
        for (int i = i0; i <= i1; i++) {
          if (blocked[_idx(i, j)] == 1) continue;
          final cx = cellX(i), cy = cellY(j);
          final dx = math.max(s.x - cx, math.max(0.0, cx - (s.x + s.w)));
          final dy = math.max(s.y - cy, math.max(0.0, cy - (s.y + s.h)));
          if (dx * dx + dy * dy <= R * R) res.add(_idx(i, j));
        }
      }
      if (res.isNotEmpty) return res;
    }
    return [];
  }

  /// 多源 Dijkstra（8 方向，斜向代价 √2）。
  DijkstraResult dijkstra(List<int> sources) {
    final dist = Float64List(cellCount);
    for (int i = 0; i < cellCount; i++) {
      dist[i] = double.infinity;
    }
    final prev = Int32List(cellCount);
    for (int i = 0; i < cellCount; i++) {
      prev[i] = -1;
    }
    // 二叉堆：[距离, 格子索引]
    final heap = <List<num>>[];
    void push(double d, int c) {
      heap.add([d, c]);
      int k = heap.length - 1;
      while (k > 0) {
        final p = (k - 1) >> 1;
        if (heap[p][0] <= heap[k][0]) break;
        final t = heap[p];
        heap[p] = heap[k];
        heap[k] = t;
        k = p;
      }
    }

    (double d, int c) pop() {
      final top = heap[0];
      final last = heap.removeLast();
      if (heap.isNotEmpty) {
        heap[0] = last;
        int k = 0;
        for (;;) {
          final a = 2 * k + 1, b = a + 1;
          int m = k;
          if (a < heap.length && heap[a][0] < heap[m][0]) m = a;
          if (b < heap.length && heap[b][0] < heap[m][0]) m = b;
          if (m == k) break;
          final t = heap[m];
          heap[m] = heap[k];
          heap[k] = t;
          k = m;
        }
      }
      return (top[0].toDouble(), top[1].toInt());
    }

    for (final c in sources) {
      if (c < 0 || c >= cellCount) continue;
      dist[c] = 0;
      push(0, c);
    }

    while (heap.isNotEmpty) {
      final (d, c) = pop();
      if (d > dist[c]) continue;
      final i = c % gw, j = c ~/ gw;
      for (int dj = -1; dj <= 1; dj++) {
        for (int di = -1; di <= 1; di++) {
          if (di == 0 && dj == 0) continue;
          final ni = i + di, nj = j + dj;
          if (!_inBounds(ni, nj)) continue;
          final n = _idx(ni, nj);
          if (blocked[n] == 1) continue;
          // 禁止斜穿墙角
          if (di != 0 && dj != 0) {
            if (blocked[_idx(i + di, j)] == 1 || blocked[_idx(i, j + dj)] == 1) {
              continue;
            }
          }
          final nd = d + (di != 0 && dj != 0 ? math.sqrt2 : 1.0);
          if (nd < dist[n]) {
            dist[n] = nd;
            prev[n] = c;
            push(nd, n);
          }
        }
      }
    }
    return DijkstraResult(dist, prev);
  }

  /// 从 prev 重建从某个源到 targetCell 的格子序列。
  List<int> reconstruct(Int32List prev, int target) {
    final path = <int>[];
    int c = target;
    while (c != -1) {
      path.add(c);
      c = prev[c];
    }
    return path.reversed.toList();
  }

  /// 网格视线检测：线段 a-b 沿途是否不穿过任何阻塞格子。
  /// 门在网格中已“挖开”，因此穿过门开口的线段是允许的。
  bool lineOfSight(double ax, double ay, double bx, double by) {
    final dx = bx - ax, dy = by - ay;
    final len = math.sqrt(dx * dx + dy * dy);
    final steps = math.max(1, (len / (grid / 2)).ceil());
    for (int k = 0; k <= steps; k++) {
      final x = ax + dx * k / steps;
      final y = ay + dy * k / steps;
      final i = (x / grid).floor();
      final j = (y / grid).floor();
      if (i < 0 || j < 0 || i >= gw || j >= gh) return false;
      if (blocked[j * gw + i] == 1) return false;
    }
    return true;
  }
}

/// 一次路线计算请求。
class RouteRequest {
  final String startId; // entrance 或 door 的 id
  final String endId;
  final List<String> shelfIds;
  const RouteRequest(
      {required this.startId, required this.endId, required this.shelfIds});
}

/// 路线计算结果。
class RouteResult {
  final bool ok;
  final List<String> order; // 按建议顺序排列的 shelf id
  final List<Offset> points; // 平滑后的路线点
  final List<String> unreachable; // 走不到的货架
  final String? error;
  const RouteResult({
    required this.ok,
    this.order = const [],
    this.points = const [],
    this.unreachable = const [],
    this.error,
  });
}

/// 一个目标节点（起点 / 终点 / 货架）。
class _Node {
  final String id;
  final Offset point; // 展示点（起点/终点为入口或门坐标）
  final List<int> cells; // 候选格子
  DijkstraResult? result;
  _Node(this.id, this.point, this.cells);
}

/// 高层路线计算器。
class RoutePlanner {
  final RoutingEngine engine;

  RoutePlanner(this.engine);

  StationMap get map => engine.map;

  Offset _resolvePoint(String id) {
    for (final e in map.entrances) {
      if (e.id == id) return Offset(e.x, e.y);
    }
    for (final d in map.doors) {
      if (d.id == id) return Offset(d.x, d.y);
    }
    return Offset.zero;
  }

  List<int> _resolveCells(String id, Offset p) {
    for (final e in map.entrances) {
      if (e.id == id) return engine.cellsNear(e.x, e.y);
    }
    for (final d in map.doors) {
      if (d.id == id) return engine.cellsNear(d.x, d.y, r: 4, maxFactor: 12);
    }
    return engine.cellsNear(p.dx, p.dy);
  }

  RouteResult compute(RouteRequest req) {
    final startP = _resolvePoint(req.startId);
    final endP = _resolvePoint(req.endId);

    final shelves = <Shelf>[];
    for (final id in req.shelfIds) {
      final s = map.shelfById(id);
      if (s != null) shelves.add(s);
    }

    // 构建节点：起点 + 各货架 + 终点
    final nodes = <_Node>[
      _Node('__start__', startP, _resolveCells(req.startId, startP)),
      for (final s in shelves)
        _Node(s.id, Offset(s.cx, s.cy), engine.shelfPickupCells(s)),
      _Node('__end__', endP, _resolveCells(req.endId, endP)),
    ];

    // 不可达的货架（没有任何可通行取件点）
    final unreachable = <String>[];
    for (final n in nodes) {
      if (n.cells.isEmpty) {
        if (n.id != '__start__' && n.id != '__end__') unreachable.add(n.id);
      }
    }

    // 对每个节点跑一次 Dijkstra
    for (final n in nodes) {
      n.result = engine.dijkstra(n.cells.isEmpty ? [] : n.cells);
    }

    final n = nodes.length;
    final distMat = List.generate(n, (_) => List<double>.filled(n, double.infinity));
    for (int i = 0; i < n; i++) {
      for (int j = 0; j < n; j++) {
        if (i == j) {
          distMat[i][j] = 0;
          continue;
        }
        double best = double.infinity;
        for (final c in nodes[j].cells) {
          final d = nodes[i].result!.dist[c];
          if (d < best) best = d;
        }
        distMat[i][j] = best;
      }
    }

    // 货架顺序（节点 1..n-2）
    final shelfIndices = <int>[for (int i = 1; i < n - 1; i++) i];
    final order = optimizeOrder(shelfIndices, distMat, 0, n - 1);

    // 检查是否全部可达
    bool anyUnreachable = false;
    final seq = [0, ...order, n - 1];
    for (int k = 0; k < seq.length - 1; k++) {
      if (!distMat[seq[k]][seq[k + 1]].isFinite) anyUnreachable = true;
    }
    // 也把没有取件点的货架算作不可达
    final finalUnreachable = [...unreachable];
    for (final o in order) {
      final nd = nodes[o];
      if (nd.cells.isEmpty && !finalUnreachable.contains(nd.id)) {
        finalUnreachable.add(nd.id);
      }
    }

    if (anyUnreachable || finalUnreachable.isNotEmpty) {
      return RouteResult(
        ok: false,
        unreachable: finalUnreachable,
        error: _describeUnreachable(finalUnreachable, shelves),
      );
    }

    // 拼接路径：起点 → 货架1 → ... → 终点。
    // 顺序推进，每一段都从上一段结束的格子继续，保证在货架处连续、不跳变穿货架。
    // 记录每个必经点（起点/各货架取件点/终点）在 rawPts 中的下标，供逐段平滑使用。
    final rawPts = <Offset>[nodes[0].point];
    final waypoints = <int>[0];
    var curCells = nodes[0].cells;
    for (final o in order) {
      final to = nodes[o];
      final dres = engine.dijkstra(curCells);
      var bestCell = -1;
      var bestDist = double.infinity;
      for (final c in to.cells) {
        final d = dres.dist[c];
        if (d < bestDist) {
          bestDist = d;
          bestCell = c;
        }
      }
      if (bestCell == -1) {
        return RouteResult(ok: false, unreachable: [to.id]);
      }
      for (final c in engine.reconstruct(dres.prev, bestCell)) {
        rawPts.add(engine.cellCenter(c % engine.gw, c ~/ engine.gw));
      }
      waypoints.add(rawPts.length - 1);
      curCells = [bestCell];
    }
    final endDres = engine.dijkstra(curCells);
    var bestEnd = -1;
    var bestEndDist = double.infinity;
    for (final c in nodes[n - 1].cells) {
      final d = endDres.dist[c];
      if (d < bestEndDist) {
        bestEndDist = d;
        bestEnd = c;
      }
    }
    if (bestEnd == -1) {
      return const RouteResult(ok: false);
    }
    for (final c in engine.reconstruct(endDres.prev, bestEnd)) {
      rawPts.add(engine.cellCenter(c % engine.gw, c ~/ engine.gw));
    }
    rawPts.add(nodes[n - 1].point);
    waypoints.add(rawPts.length - 1);

    // 平滑：逐段（每个必经点之间）平滑，保证货架/区域取件点是必须经过的折返点，
    // 避免把“下到京东/顺丰区再原路返回”的折返压缩成一条直线跳过取件点。
    final smoother = PathSmoother(engine.blocked, engine.gw, engine.gh, engine.grid);
    final smoothPts = <Offset>[];
    for (int k = 0; k < waypoints.length - 1; k++) {
      final seg = rawPts.sublist(waypoints[k], waypoints[k + 1] + 1);
      final s = smoother.smooth(seg);
      smoothPts.addAll(k == 0 ? s : s.sublist(1));
    }

    return RouteResult(
      ok: true,
      order: order.map((i) => nodes[i].id).toList(),
      points: smoothPts,
    );
  }

  String _describeUnreachable(List<String> ids, List<Shelf> shelves) {
    final parts = ids.map((id) {
      final s = map.shelfById(id);
      if (s == null) return id;
      return '${s.label}(${s.type})';
    }).join('、');
    return '以下货架走不到：$parts。可能是墙或门的位置还没校准，或该货架被围住。';
  }
}
