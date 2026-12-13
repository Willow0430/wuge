import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/station_map.dart';

/// 一条已选取件项（货架 + 可选 OCR 细节）。
class PickupItem {
  final String shelfId;
  final String? layer; // 层数（邮政码）
  final String? pickupCode; // 取件号
  final String? company; // 快递公司

  const PickupItem({
    required this.shelfId,
    this.layer,
    this.pickupCode,
    this.company,
  });

  Map<String, dynamic> toJson() => {
        'shelfId': shelfId,
        'layer': layer,
        'pickupCode': pickupCode,
        'company': company,
      };

  factory PickupItem.fromJson(Map<String, dynamic> j) => PickupItem(
        shelfId: j['shelfId'] as String,
        layer: j['layer'] as String?,
        pickupCode: j['pickupCode'] as String?,
        company: j['company'] as String?,
      );
}

/// 全局应用状态（已选货架、识别结果），并负责本地持久化。
class AppState extends ChangeNotifier {
  static const _prefKey = 'pickup_items_v1';

  StationMap? map;
  final Map<String, PickupItem> _items = {}; // key = shelfId

  List<PickupItem> get items => List.unmodifiable(_items.values);

  bool isSelected(String id) => _items.containsKey(id);

  PickupItem? itemOf(String id) => _items[id];

  /// 点击地图切换选中。
  void toggleShelf(String id) {
    if (_items.containsKey(id)) {
      _items.remove(id);
    } else {
      _items[id] = PickupItem(shelfId: id);
    }
    notifyListeners();
    persist();
  }

  /// 加入识别结果（若已选同货架则合并细节）。
  void addItem(PickupItem item) {
    _items[item.shelfId] = item;
    notifyListeners();
    persist();
  }

  void removeItem(String id) {
    _items.remove(id);
    notifyListeners();
    persist();
  }

  void clear() {
    _items.clear();
    notifyListeners();
    persist();
  }

  Future<void> persist() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final list = _items.values.map((e) => e.toJson()).toList();
      await prefs.setString(_prefKey, jsonEncode(list));
    } catch (_) {
      // 存储失败不影响使用
    }
  }

  Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefKey);
      if (raw == null) return;
      final list = jsonDecode(raw) as List;
      _items.clear();
      for (final e in list) {
        final item = PickupItem.fromJson(e as Map<String, dynamic>);
        // 仅保留仍存在于地图中的货架
        if (map != null && map!.shelfById(item.shelfId) != null) {
          _items[item.shelfId] = item;
        }
      }
      notifyListeners();
    } catch (_) {}
  }
}
