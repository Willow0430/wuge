import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

/// 路径平滑：把网格折线简化成更自然的折线。
///
/// 使用网格视线法（line-of-sight）：从当前点尽量跳到最远的可见点，
/// 每一段沿途都不经过任何阻塞格子。门已在网格中“挖开”，因此可以穿门而过。
class PathSmoother {
  final Uint8List blocked;
  final int gw, gh;
  final double grid;

  PathSmoother(this.blocked, this.gw, this.gh, this.grid);

  /// 线段 a-b 是否沿途不经过阻塞格子。
  bool lineOfSight(Offset a, Offset b) {
    final dx = b.dx - a.dx, dy = b.dy - a.dy;
    final len = math.sqrt(dx * dx + dy * dy);
    final steps = math.max(1, (len / (grid / 2)).ceil());
    for (int k = 0; k <= steps; k++) {
      final x = a.dx + dx * k / steps;
      final y = a.dy + dy * k / steps;
      final i = (x / grid).floor();
      final j = (y / grid).floor();
      if (i < 0 || j < 0 || i >= gw || j >= gh) return false;
      if (blocked[j * gw + i] == 1) return false;
    }
    return true;
  }

  /// 对折线做平滑，返回更简洁的折线。
  List<Offset> smooth(List<Offset> path) {
    if (path.length <= 2) return List.of(path);
    final result = <Offset>[path.first];
    int i = 0;
    while (i < path.length - 1) {
      int j = path.length - 1;
      while (j > i + 1 && !lineOfSight(path[i], path[j])) {
        j--;
      }
      result.add(path[j]);
      i = j;
    }
    return result;
  }
}
