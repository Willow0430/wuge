import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../models/station_map.dart';
import '../services/map_loader.dart';
import '../services/ocr/ocr_service.dart';
import '../services/ocr/parse_rules.dart';
import '../services/routing/routing_engine.dart';
import '../services/update_service.dart';
import '../state/app_state.dart';
import 'map_painter.dart';
import 'map_view.dart';
import 'ocr_confirm_page.dart';

class HomePage extends StatefulWidget {
  final VoidCallback onToggleTheme;
  const HomePage({super.key, required this.onToggleTheme});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final AppState _state = AppState();
  final OcrService _ocr = OcrService();
  final ImagePicker _picker = ImagePicker();
  final UpdateService _update = UpdateService();

  StationMap? _map;
  RoutingEngine? _engine;
  RoutePlanner? _planner;

  String? _startId;
  String? _endId;
  List<Offset> _route = [];
  List<String> _order = [];
  String? _routeError;
  bool _debug = false;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _state.addListener(_onStateChanged);
    _init();
  }

  void _onStateChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _state.removeListener(_onStateChanged);
    super.dispose();
  }

  Future<void> _init() async {
    final map = await MapLoader.load();
    _state.map = map;
    await _state.load();
    final engine = RoutingEngine(map);
    if (!mounted) return;
    setState(() {
      _map = map;
      _engine = engine;
      _planner = RoutePlanner(engine);
      _startId = map.entrances.isEmpty ? null : map.entrances.first.id;
      _endId = map.entrances.length >= 4
          ? map.entrances[3].id
          : (map.entrances.isEmpty ? null : map.entrances.first.id);
    });
  }

  Set<String> get _selectedIds =>
      {for (final it in _state.items) it.shelfId};

  Offset _pointOf(String id) {
    final map = _map!;
    for (final e in map.entrances) {
      if (e.id == id) return Offset(e.x, e.y);
    }
    for (final d in map.doors) {
      if (d.id == id) return Offset(d.x, d.y);
    }
    return Offset.zero;
  }

  List<(String, String)> _waypoints() {
    final map = _map!;
    final list = <(String, String)>[];
    for (final e in map.entrances) {
      list.add((e.id, e.name));
    }
    for (final d in map.doors) {
      list.add((d.id, d.name));
    }
    return list;
  }

  void _onTap(MapHit hit) {
    switch (hit.type) {
      case MapHitType.shelf:
        _state.toggleShelf(hit.id);
        break;
      case MapHitType.entrance:
      case MapHitType.door:
        _snack('起点/终点请在下方下拉框选择');
        break;
    }
  }

  void _computeRoute() {
    final planner = _planner;
    final map = _map;
    if (planner == null || map == null) return;
    if (_startId == null || _endId == null) {
      _snack('请先选择起点和终点');
      return;
    }
    final ids = [for (final it in _state.items) it.shelfId];
    if (ids.isEmpty) {
      _snack('请先在地图上点选货架');
      return;
    }
    final res = planner.compute(
        RouteRequest(startId: _startId!, endId: _endId!, shelfIds: ids));
    setState(() {
      if (res.ok) {
        _route = res.points;
        _order = res.order;
        _routeError = null;
      } else {
        _route = [];
        _order = [];
        _routeError = res.error;
      }
    });
    if (!res.ok && res.error != null) {
      _snack(res.error!);
    }
  }

  void _clear() {
    _state.clear();
    setState(() {
      _route = [];
      _order = [];
      _routeError = null;
    });
  }

  Future<void> _pickAndOcr() async {
    final map = _map;
    if (map == null) return;
    try {
      final files = await _picker.pickMultiImage();
      if (files.isEmpty) return;
      setState(() => _busy = true);
      final recognized = <RecognizedItem>[];
      for (final f in files) {
        final text = await _ocr.recognizeText(f.path);
        recognized.addAll(recognize(text, map));
      }
      final deduped = _dedupe(recognized);
      if (!mounted) return;
      setState(() => _busy = false);
      if (deduped.isEmpty) {
        _snack('没有识别到取件信息');
        return;
      }
      Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => OcrConfirmPage(
          recognized: deduped,
          map: map,
          onConfirm: (items) {
            for (final it in items) {
              _state.addItem(it);
            }
          },
        ),
      ));
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        _snack('识别失败：$e');
      }
    }
  }

  List<RecognizedItem> _dedupe(List<RecognizedItem> list) {
    final seenShelf = <String>{};
    final seenSource = <String>{};
    final out = <RecognizedItem>[];
    for (final r in list) {
      if (r.matched) {
        if (!seenShelf.add(r.shelfId!)) continue;
      } else {
        if (!seenSource.add(r.item.source)) continue;
      }
      out.add(r);
    }
    return out;
  }

  void _snack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _checkUpdate() async {
    try {
      final info = await _update.check();
      if (!mounted) return;
      if (info == null) {
        _snack('已是最新版本');
        return;
      }
      final doUpdate = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text('发现新版本 v${info.version}'),
          content: Text(info.note.isEmpty ? '是否立即更新？' : info.note),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('稍后'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('立即更新'),
            ),
          ],
        ),
      );
      if (doUpdate != true || !mounted) return;
      showDialog(
        context: context,
        barrierDismissible: false,
        builder: (_) => _UpdateDownloadDialog(update: info),
      );
    } catch (e) {
      if (mounted) _snack('检查更新失败：$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_map == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final map = _map!;
    final bright = Theme.of(context).brightness;
    final palette = bright == Brightness.dark ? MapPalette.dark : MapPalette.light;
    final waypoints = _waypoints();

    return Scaffold(
      appBar: AppBar(
        title: const Text('物格 · 驿站取件'),
        actions: [
          IconButton(
            icon: const Icon(Icons.system_update_alt),
            tooltip: '检查更新',
            onPressed: _checkUpdate,
          ),
          IconButton(
            icon: Icon(_debug ? Icons.bug_report : Icons.bug_report_outlined),
            tooltip: '调试模式',
            onPressed: () => setState(() => _debug = !_debug),
          ),
          IconButton(
            icon: Icon(bright == Brightness.dark ? Icons.light_mode : Icons.dark_mode),
            tooltip: '切换深浅色',
            onPressed: widget.onToggleTheme,
          ),
        ],
      ),
      body: Column(
        children: [
          if (!map.calibrated)
            Container(
              width: double.infinity,
              color: Theme.of(context).colorScheme.tertiaryContainer,
              padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 12),
              child: const Text('地图校准中，距离仅供参考',
                  style: TextStyle(fontSize: 12)),
            ),
          Expanded(
            child: MapView(
              map: map,
              selected: _selectedIds,
              route: _route,
              debug: _debug,
              palette: palette,
              blocked: _engine?.blocked,
              gw: _engine?.gw,
              gh: _engine?.gh,
              startPoint: _startId == null ? null : _pointOf(_startId!),
              endPoint: _endId == null ? null : _pointOf(_endId!),
              onTap: _onTap,
            ),
          ),
          _buildPanel(context, map, waypoints),
        ],
      ),
    );
  }

  Widget _buildPanel(BuildContext context, StationMap map, List<(String, String)> waypoints) {
    return Material(
      elevation: 8,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      initialValue: _startId,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: '起点',
                        isDense: true,
                        border: OutlineInputBorder(),
                      ),
                      items: [
                        for (final (id, label) in waypoints)
                          DropdownMenuItem(value: id, child: Text(label, overflow: TextOverflow.ellipsis)),
                      ],
                      onChanged: (v) => setState(() => _startId = v),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      initialValue: _endId,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: '终点',
                        isDense: true,
                        border: OutlineInputBorder(),
                      ),
                      items: [
                        for (final (id, label) in waypoints)
                          DropdownMenuItem(value: id, child: Text(label, overflow: TextOverflow.ellipsis)),
                      ],
                      onChanged: (v) => setState(() => _endId = v),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              if (_state.items.isNotEmpty)
                SizedBox(
                  height: 40,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    children: [
                      for (final it in _state.items)
                        Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: InputChip(
                            label: Text(_shelfLabel(it.shelfId)),
                            onDeleted: () => _state.removeItem(it.shelfId),
                          ),
                        ),
                    ],
                  ),
                ),
              if (_order.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    '建议顺序：${_order.map(_shelfLabel).join(' → ')}',
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
              if (_routeError != null)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(_routeError!,
                      style: TextStyle(
                          fontSize: 12,
                          color: Theme.of(context).colorScheme.error)),
                ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _busy ? null : _pickAndOcr,
                      icon: const Icon(Icons.document_scanner),
                      label: Text(_busy ? '识别中…' : '识别取件'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: _busy ? null : _computeRoute,
                      icon: const Icon(Icons.route),
                      label: const Text('计算路线'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.outlined(
                    tooltip: '清空',
                    onPressed: _busy ? null : _clear,
                    icon: const Icon(Icons.delete_outline),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _shelfLabel(String id) {
    final s = _map?.shelfById(id);
    return s?.label ?? id;
  }
}

/// 下载 APK 并调起安装的对话框。
class _UpdateDownloadDialog extends StatefulWidget {
  final UpdateInfo update;
  const _UpdateDownloadDialog({required this.update});

  @override
  State<_UpdateDownloadDialog> createState() => _UpdateDownloadDialogState();
}

class _UpdateDownloadDialogState extends State<_UpdateDownloadDialog> {
  final UpdateService _service = UpdateService();
  double _progress = 0;
  String? _error;

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    try {
      final path = await _service.download(widget.update.url, onProgress: (p) {
        if (mounted) setState(() => _progress = p);
      });
      if (!mounted) return;
      await _service.install(path);
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final Widget content;
    if (_error != null) {
      content = Text('下载失败：$_error');
    } else {
      content = Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text('正在下载更新…'),
          const SizedBox(height: 12),
          LinearProgressIndicator(value: _progress > 0 ? _progress : null),
          const SizedBox(height: 4),
          Text('${(_progress * 100).toStringAsFixed(0)}%',
              style: const TextStyle(fontSize: 12)),
        ],
      );
    }
    return AlertDialog(
      title: Text('更新 v${widget.update.version}'),
      content: content,
      actions: _error == null
          ? null
          : [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('关闭'),
              ),
            ],
    );
  }
}
