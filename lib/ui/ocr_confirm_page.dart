import 'package:flutter/material.dart';

import '../models/station_map.dart';
import '../services/ocr/parse_rules.dart';
import '../state/app_state.dart';

/// 识别结果确认页：展示识别出的订单，用户可勾选、编辑、删除、手动添加。
class OcrConfirmPage extends StatefulWidget {
  final List<RecognizedOrder> recognized;
  final StationMap map;
  final void Function(List<PickupItem> items) onConfirm;

  const OcrConfirmPage({
    super.key,
    required this.recognized,
    required this.map,
    required this.onConfirm,
  });

  @override
  State<OcrConfirmPage> createState() => _OcrConfirmPageState();
}

class _OcrConfirmPageState extends State<OcrConfirmPage> {
  late final List<RecognizedOrder> _orders;
  late final Set<int> _selected;

  @override
  void initState() {
    super.initState();
    _orders = List.of(widget.recognized);
    _selected = {
      for (int i = 0; i < _orders.length; i++)
        if (_orders[i].matched) i,
    };
  }

  @override
  Widget build(BuildContext context) {
    final matchedCount = _selected.length;
    return Scaffold(
      appBar: AppBar(
        title: const Text('确认取件信息'),
        actions: [
          IconButton(
            icon: const Icon(Icons.add),
            tooltip: '手动添加',
            onPressed: _manualAdd,
          ),
        ],
      ),
      body: _orders.isEmpty
          ? const Center(child: Text('没有识别到取件信息'))
          : ListView.builder(
              padding: const EdgeInsets.all(12),
              itemCount: _orders.length,
              itemBuilder: (context, i) => _buildItem(context, i, _orders[i]),
            ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: FilledButton(
            onPressed: matchedCount == 0 ? null : () => _confirm(),
            child: Text('加入取件清单（$matchedCount）'),
          ),
        ),
      ),
    );
  }

  void _confirm() {
    final items = <PickupItem>[];
    for (final i in _selected) {
      final r = _orders[i];
      if (!r.matched) continue; // 只有匹配到有效货架的才进路线
      final o = r.order;
      items.add(PickupItem(
        id: 'ocr_${DateTime.now().microsecondsSinceEpoch}_$i',
        shelfId: r.shelfId!,
        pickupCode: o.pickupCode,
        cabinetName: o.cabinetName,
        location: o.location,
      ));
    }
    widget.onConfirm(items);
    Navigator.of(context).pop();
  }

  void _remove(int i) {
    setState(() {
      _orders.removeAt(i);
      final next = <int>{};
      for (final s in _selected) {
        if (s < i) {
          next.add(s);
        } else if (s > i) {
          next.add(s - 1);
        }
      }
      _selected..clear()..addAll(next);
    });
  }

  /// 编辑一条订单：改取件码 / 货架号 / 柜机位置，保存后重新匹配货架。
  Future<void> _edit(int i) async {
    final o = _orders[i].order;
    final code = TextEditingController(text: o.pickupCode ?? '');
    final shelf = TextEditingController(text: o.shelfNumber?.toString() ?? '');
    final cabinet = TextEditingController(text: o.cabinetName ?? '');

    final r = await showDialog<(String, String, String)>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('编辑取件信息'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: code,
              decoration: const InputDecoration(labelText: '取件码'),
            ),
            TextField(
              controller: shelf,
              decoration: const InputDecoration(labelText: '货架号'),
              keyboardType: TextInputType.number,
            ),
            TextField(
              controller: cabinet,
              decoration: const InputDecoration(
                labelText: '柜机 / 位置',
                helperText: '如：丰巢、菜鸟驿站、京东、顺丰',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.pop(ctx, (code.text, shelf.text, cabinet.text)),
            child: const Text('保存'),
          ),
        ],
      ),
    );
    if (r == null) return;

    final newCode = r.$1.trim().isEmpty ? null : r.$1.trim();
    final newShelf = int.tryParse(r.$2.trim());
    final newCabinet = r.$3.trim().isEmpty ? null : r.$3.trim();
    final newType = _shelfTypeFor(newCabinet, o.shelfType);

    final newOrder = OrderInfo(
      pickupCode: newCode,
      shelfNumber: newShelf,
      shelfType: newType,
      location: o.location,
      cabinetName: newCabinet,
      trackingNumber: o.trackingNumber,
      deliveryStatus: o.deliveryStatus,
      confirmationRequired:
          newCode == null || (newType != ShelfType.area && newShelf == null),
      source: o.source,
    );
    setState(() {
      _orders[i] =
          RecognizedOrder(newOrder, matchShelfId(newOrder, widget.map));
    });
  }

  Future<void> _manualAdd() async {
    final code = TextEditingController();
    final shelf = TextEditingController();
    final cabinet = TextEditingController();

    final r = await showDialog<(String, String, String)>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('手动添加订单'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: shelf,
              decoration: const InputDecoration(labelText: '货架号'),
              keyboardType: TextInputType.number,
            ),
            TextField(
              controller: code,
              decoration: const InputDecoration(labelText: '取件码'),
            ),
            TextField(
              controller: cabinet,
              decoration: const InputDecoration(
                labelText: '柜机 / 位置',
                helperText: '如：丰巢、菜鸟驿站、京东、顺丰',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.pop(ctx, (code.text, shelf.text, cabinet.text)),
            child: const Text('添加'),
          ),
        ],
      ),
    );
    if (r == null) return;

    final newShelf = int.tryParse(r.$1.trim());
    final newCode = r.$2.trim().isEmpty ? null : r.$2.trim();
    final newCabinet = r.$3.trim().isEmpty ? null : r.$3.trim();
    final newType = _shelfTypeFor(newCabinet, null);

    final order = OrderInfo(
      pickupCode: newCode,
      shelfNumber: newShelf,
      shelfType: newType,
      cabinetName: newCabinet,
      confirmationRequired:
          newCode == null || (newType != ShelfType.area && newShelf == null),
      source: '手动添加',
    );
    setState(() {
      _orders.add(RecognizedOrder(order, matchShelfId(order, widget.map)));
      _selected.add(_orders.length - 1);
    });
  }

  /// 根据柜机 / 位置推导货架类型（不按快递公司）。
  String _shelfTypeFor(String? cabinet, String? fallback) {
    if (cabinet == '丰巢' || cabinet == '蜂巢') return ShelfType.hive;
    if (cabinet == '京东') return ShelfType.area;
    if (cabinet == '顺丰') return ShelfType.area;
    return fallback ?? ShelfType.postal;
  }

  Widget _buildItem(BuildContext context, int i, RecognizedOrder r) {
    final o = r.order;
    final selected = _selected.contains(i);

    final String location;
    if (r.matched) {
      final shelf = widget.map.shelfById(r.shelfId!);
      final label = shelf?.label ?? r.shelfId!;
      location = o.shelfType == ShelfType.area
          ? '${o.cabinetName ?? '区域'}区'
          : '货架 $label';
    } else if (o.shelfNumber != null) {
      location = '货架 ${o.shelfNumber}（未匹配）';
    } else if (o.shelfType == ShelfType.area) {
      location = '${o.cabinetName}区';
    } else {
      location = '未识别位置';
    }

    final details = <String>[];
    if (o.cabinetName != null && o.cabinetName!.isNotEmpty) {
      details.add(o.cabinetName!);
    }
    if (o.location != null && o.location!.isNotEmpty) details.add(o.location!);
    if (o.pickupCode != null && o.pickupCode!.isNotEmpty) {
      details.add('取件码 ${o.pickupCode}');
    }
    if (o.deliveryStatus != null && o.deliveryStatus!.isNotEmpty) {
      details.add(o.deliveryStatus!);
    }

    final needCheck = o.confirmationRequired || !r.matched;
    return Card(
      child: ListTile(
        leading: Checkbox(
          value: selected,
          onChanged: r.matched
              ? (v) => setState(() {
                    if (v == true) {
                      _selected.add(i);
                    } else {
                      _selected.remove(i);
                    }
                  })
              : null,
        ),
        title: Text(location),
        subtitle: Text(
          details.isEmpty ? '（无更多信息）' : details.join(' · '),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (needCheck)
              const Icon(Icons.warning_amber_rounded, color: Colors.orange),
            IconButton(
              icon: const Icon(Icons.edit_outlined),
              tooltip: '编辑',
              onPressed: () => _edit(i),
            ),
            IconButton(
              icon: const Icon(Icons.delete_outline),
              tooltip: '删除',
              onPressed: () => _remove(i),
            ),
          ],
        ),
      ),
    );
  }
}
