import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;

import '../models/station_map.dart';

/// 从 assets 读取地图 JSON（完全离线）。JSON 是唯一数据源。
class MapLoader {
  static const String assetPath = 'assets/map/station_map.json';

  /// 解析 JSON 字符串（纯函数，便于单元测试）。
  static StationMap parse(String jsonStr) {
    final decoded = jsonDecode(jsonStr) as Map<String, dynamic>;
    return StationMap.fromJson(decoded);
  }

  /// 从 assets 加载地图。
  static Future<StationMap> load() async {
    final jsonStr = await rootBundle.loadString(assetPath);
    return parse(jsonStr);
  }
}
