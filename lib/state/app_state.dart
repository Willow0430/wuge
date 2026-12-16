import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/station_map.dart';

/// 一条已选取件项（订单数据层的一份记录）。
///
/// 同一货架可以有多个取件码（不同快递），因此用 [id] 唯一标识，
/// 而不是用货架号做 key。
class PickupItem {
  final String id; // 唯一标识
  final String shelfId; // 路由用的货架 id
  final String? pickupCode; // 取件码
  final String? carrier; // 快递公司
  final String? cabinetName; // 柜机 / 存放类型
  final String? location; // 位置描述

  const PickupItem({
    required this.id,
    required this.shelfId,
    this.pickupCode,
    this.carrier,
    this.cabinetName,
    this.location,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'shelfId': shelfId,
        'pickupCode': pickupCode,
        'carrier': carrier,
        'cabinetName': cabinetName,
        'location': location,
      };

  factory PickupItem.fromJson(Map<String, dynamic> j) => PickupItem(
        id: (j['id'] ?? '') as String,
        shelfId: j['shelfId'] as String,
        pickupCode: j['pickupCode'] as String?,
        carrier: j['carrier'] as String?,
        cabinetName: j['cabinetName'] as String?,
        location: j['location'] as String?,
      );
}

/// 全局应用状态（已选货架、识别结果），并负责本地持久化。
class AppState extends ChangeNotifier {
  static const _prefKey = 'pickup_items_v2';

  StationMap? map;
  final List<PickupItem> _items = [];

  List<PickupItem> get items => List.unmodifiable(_items);

  /// 某个货架是否已被选中（用于地图高亮，按货架去重）。
  bool isSelected(String shelfId) => _items.any((e) => e.shelfId == shelfId);

  /// 点击地图切换选中（按货架整体增删）。
  void toggleShelf(String shelfId) {
    if (_items.any((e) => e.shelfId == shelfId)) {
      _items.removeWhere((e) => e.shelfId == shelfId);
    } else {
      _items.add(PickupItem(id: _newId(), shelfId: shelfId));
    }
    notifyListeners();
    persist();
  }

  void addItem(PickupItem item) {
    _items.add(item);
    notifyListeners();
    persist();
  }

  void removeItem(String id) {
    _items.removeWhere((e) => e.id == id);
    notifyListeners();
    persist();
  }

  void clear() {
    _items.clear();
    notifyListeners();
    persist();
  }

  String _newId() => DateTime.now().microsecondsSinceEpoch.toString();

  Future<void> persist() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final list = _items.map((e) => e.toJson()).toList();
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
          _items.add(item);
        }
      }
      notifyListeners();
    } catch (_) {}
  }
}
