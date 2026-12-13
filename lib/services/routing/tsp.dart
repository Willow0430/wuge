import 'dart:math' as math;

/// 决定取件顺序。
///
/// [shelfIndices] 是货架节点下标（不含起点/终点）。
/// [dist] 是完整节点距离矩阵，起点下标 [startIdx]，终点下标 [endIdx]。
/// 返回按建议顺序排列的货架下标。
List<int> optimizeOrder(
  List<int> shelfIndices,
  List<List<double>> dist,
  int startIdx,
  int endIdx,
) {
  if (shelfIndices.isEmpty) return [];
  if (shelfIndices.length <= 7) {
    return _exhaustive(shelfIndices, dist, startIdx, endIdx);
  }
  return _nn2opt(shelfIndices, dist, startIdx, endIdx);
}

double _cost(List<int> order, List<List<double>> dist, int start, int end) {
  double total = dist[start][order.first];
  for (int i = 0; i < order.length - 1; i++) {
    total += dist[order[i]][order[i + 1]];
  }
  return total + dist[order.last][end];
}

/// 穷举所有排列（货架数 ≤ 7）。
List<int> _exhaustive(
    List<int> indices, List<List<double>> dist, int start, int end) {
  var best = List<int>.of(indices);
  var bestCost = _cost(best, dist, start, end);

  void rec(List<int> cur, List<int> rest) {
    if (rest.isEmpty) {
      final c = _cost(cur, dist, start, end);
      if (c < bestCost) {
        bestCost = c;
        best = List.of(cur);
      }
      return;
    }
    for (int k = 0; k < rest.length; k++) {
      rec([...cur, rest[k]], [...rest.sublist(0, k), ...rest.sublist(k + 1)]);
    }
  }

  rec([], indices);
  return best;
}

/// 最近邻构造 + 2-opt 改进（货架数 > 7）。
List<int> _nn2opt(
    List<int> indices, List<List<double>> dist, int start, int end) {
  // 最近邻构造
  final order = <int>[];
  final rest = List<int>.of(indices);
  var cur = start;
  while (rest.isNotEmpty) {
    rest.sort((a, b) => dist[cur][a].compareTo(dist[cur][b]));
    final next = rest.removeAt(0);
    order.add(next);
    cur = next;
  }

  double totalCost(List<int> o) => _cost(o, dist, start, end);

  // 2-opt
  var improved = true;
  while (improved) {
    improved = false;
    for (int i = 0; i < order.length - 1; i++) {
      for (int j = i + 1; j < order.length; j++) {
        final candidate = List<int>.of(order);
        // 反转 i..j 段
        for (int k = 0; k <= (j - i) ~/ 2; k++) {
          final t = candidate[i + k];
          candidate[i + k] = candidate[j - k];
          candidate[j - k] = t;
        }
        if (totalCost(candidate) < totalCost(order) - 1e-9) {
          order.setAll(0, candidate);
          improved = true;
        }
      }
    }
  }
  return order;
}

/// 供测试使用的欧氏距离辅助（不依赖网格）。
double euclidean(double ax, double ay, double bx, double by) =>
    math.sqrt((ax - bx) * (ax - bx) + (ay - by) * (ay - by));
