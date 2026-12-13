import 'package:flutter/material.dart';

import '../models/station_map.dart';
import '../services/ocr/parse_rules.dart';
import '../state/app_state.dart';

/// 识别结果确认页。展示识别出的条目，用户勾选后加入取件清单。
class OcrConfirmPage extends StatefulWidget {
  final List<RecognizedItem> recognized;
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
  late final Set<int> _selected;

  @override
  void initState() {
    super.initState();
    _selected = {
      for (int i = 0; i < widget.recognized.length; i++)
        if (widget.recognized[i].matched) i,
    };
  }

  @override
  Widget build(BuildContext context) {
    final matchedCount = _selected.length;
    return Scaffold(
      appBar: AppBar(title: const Text('确认取件信息')),
      body: widget.recognized.isEmpty
          ? const Center(child: Text('没有识别到取件信息'))
          : ListView.builder(
              padding: const EdgeInsets.all(12),
              itemCount: widget.recognized.length,
              itemBuilder: (context, i) {
                final r = widget.recognized[i];
                return _buildItem(context, i, r);
              },
            ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: FilledButton(
            onPressed: matchedCount == 0
                ? null
                : () {
                    final items = <PickupItem>[];
                    for (final i in _selected) {
                      final r = widget.recognized[i];
                      items.add(PickupItem(
                        shelfId: r.shelfId!,
                        layer: r.item.layer,
                        pickupCode: r.item.pickupCode,
                        company: r.item.company,
                      ));
                    }
                    widget.onConfirm(items);
                    Navigator.of(context).pop();
                  },
            child: Text('加入取件清单（$matchedCount）'),
          ),
        ),
      ),
    );
  }

  Widget _buildItem(BuildContext context, int i, RecognizedItem r) {
    if (!r.matched) {
      return Card(
        child: ListTile(
          leading: const Icon(Icons.help_outline, color: Colors.grey),
          title: const Text('未识别'),
          subtitle: Text(
            r.item.source,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      );
    }
    final shelf = widget.map.shelfById(r.shelfId!);
    final label = shelf?.label ?? r.shelfId!;
    final typeLabel = r.item.type.label;
    final details = <String>[];
    if (r.item.layer != null && r.item.layer!.isNotEmpty) {
      details.add('层 ${r.item.layer}');
    }
    if (r.item.pickupCode != null && r.item.pickupCode!.isNotEmpty) {
      details.add('取件号 ${r.item.pickupCode}');
    }
    if (r.item.company != null && r.item.company!.isNotEmpty) {
      details.add(r.item.company!);
    }
    final selected = _selected.contains(i);
    return Card(
      child: CheckboxListTile(
        value: selected,
        onChanged: (v) {
          setState(() {
            if (v == true) {
              _selected.add(i);
            } else {
              _selected.remove(i);
            }
          });
        },
        title: Text('$typeLabel · 货架 $label'),
        subtitle: Text(details.join('  ')),
        secondary: Text(label, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600)),
      ),
    );
  }
}
