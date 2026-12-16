import '../../models/ocr_line.dart';
import '../../models/station_map.dart';

/// 一个快递订单的识别结果（订单数据层）。
///
/// 字段含义与「物格 WUGE 识别规则」一致：
/// - pickup_code：取件码 / 快递号
/// - shelf_number：货架编号（多少号位置）
/// - shelf_type：hive（丰巢柜）/ postal（驿站货架）/ area（京东·顺丰区）
/// - location：存放位置描述（如「建筑大学服务中心南侧」）
/// - cabinet_name：柜机 / 位置类型（丰巢、菜鸟驿站、京东、顺丰…）
/// - carrier：已弃用（不再提取快递公司，去向由柜机 / 位置决定）
/// - tracking_number：物流单号（不参与路线规划）
/// - delivery_status：送达状态（若图中存在）
class OrderInfo {
  final String? pickupCode;
  final int? shelfNumber;
  final String? shelfType; // ShelfType.hive / postal / area
  final String? location;
  final String? cabinetName;
  final String? carrier;
  final String? trackingNumber;
  final String? deliveryStatus;

  /// 取件码所在行的 OCR 置信度；无法提供时为 null。
  final double? pickupCodeConfidence;

  /// 货架编号所在行的 OCR 置信度；无法提供时为 null。
  final double? shelfNumberConfidence;

  /// 是否缺少关键信息、需要用户确认。
  final bool confirmationRequired;

  /// 命中的原始文本（用于展示 / 兜底）。
  final String source;

  const OrderInfo({
    this.pickupCode,
    this.shelfNumber,
    this.shelfType,
    this.location,
    this.cabinetName,
    this.carrier,
    this.trackingNumber,
    this.deliveryStatus,
    this.pickupCodeConfidence,
    this.shelfNumberConfidence,
    this.confirmationRequired = false,
    required this.source,
  });
}

/// 识别 + 匹配货架后的结果（路线数据层的入口）。
class RecognizedOrder {
  final OrderInfo order;
  final String? shelfId; // 匹配到的货架 id；null = 未匹配
  const RecognizedOrder(this.order, this.shelfId);

  bool get matched => shelfId != null;
}

// ---------- 关键词表 ----------

/// 数字 / 字母数字串之间的分隔符（OCR 常把 - 认成这些）。
const _sep = r'[\s\-－—–·•.、＿_~～]+';

/// 取件码关键词（后跟数字 / 字母数字串）。
const _codeKeywords = ['取件密码', '取件码', '取货码', '提货码', '开柜码', '柜机密码'];

/// 「验证码」仅在取件语境下兜底使用，避免把登录验证码当取件码。
const _codeKeywordFallback = '验证码';

/// 物流单号关键词。
const _trackingKeywords = ['快递单号', '物流单号', '运单号', '快递编号', '物流追踪'];

/// 柜机 / 位置类型（决定去地图哪里，与快递公司无关）。
/// 「菜鸟驿站 / 驿站」归室内邮政货架，「丰巢 / 蜂巢」归户外丰巢柜。
const _cabinets = ['丰巢', '蜂巢', '菜鸟驿站', '驿站', '快递柜', '智能柜', '代收点', '京东', '顺丰'];

/// 送达状态。
const _statuses = ['待取件', '待领取', '已送达', '已签收', '已取件', '派送中', '已入库'];

/// 货架号两种形态：数字在前 / 数字在后。
final _shelfNumFirst = RegExp(r'(\d+)\s*[号#]?\s*(?:丰巢|蜂巢)?\s*(?:柜|货架|架|驿站|格口)');
final _shelfNumLast = RegExp(r'(?:丰巢|蜂巢)?(?:柜|货架|架)\s*[号#]?\s*(\d+)');

/// 取件码的值：字母数字组，组间可用分隔符。
const _codeValuePattern = r'[A-Za-z0-9]+(?:' + _sep + r'[A-Za-z0-9]+){0,3}';

/// 全角数字 → 半角（OCR 可能输出 ３１ 而不是 31）。
String _normalize(String s) {
  const full = '０１２３４５６７８９';
  const half = '0123456789';
  final sb = StringBuffer();
  for (final ch in s.split('')) {
    final i = full.indexOf(ch);
    sb.write(i >= 0 ? half[i] : ch);
  }
  return sb.toString();
}

/// 在 [keywords] 里找最早出现的一个。
String? _firstHit(String t, List<String> keywords) {
  String? best;
  var bestIdx = 1 << 30;
  for (final k in keywords) {
    final i = t.indexOf(k);
    if (i >= 0 && i < bestIdx) {
      best = k;
      bestIdx = i;
    }
  }
  return best;
}

/// 从 [s] 开头（跳过冒号与空白）取一个匹配 [valueRe] 的值；不匹配返回 null。
/// 只做「前缀匹配」，避免把关键词后面很远的无关数字误当作值。
String? _anchoredValue(String s, RegExp valueRe) {
  final m = valueRe.matchAsPrefix(s);
  final v = m?.group(1)?.trim();
  return (v == null || v.isEmpty) ? null : v;
}

/// 提取所有取件码（逐行 + 下一行兜底）。
List<String> _extractPickupCodes(List<String> lines) {
  final valueRe = RegExp(r'[：:]*\s*(' + _codeValuePattern + r')');
  final wholeLineRe = RegExp(r'^' + _codeValuePattern + r'$');
  final codes = <String>[];

  void collect(String kw) {
    for (var i = 0; i < lines.length; i++) {
      final idx = lines[i].indexOf(kw);
      if (idx < 0) continue;
      final rest = lines[i].substring(idx + kw.length);
      final code = _anchoredValue(rest, valueRe);
      if (code != null) {
        codes.add(code);
        continue;
      }
      // 关键词在行尾，值独占下一行（如「取件码\n311810」）。
      if (i + 1 < lines.length) {
        final next = lines[i + 1].trim();
        if (wholeLineRe.hasMatch(next)) codes.add(next);
      }
    }
  }

  for (final kw in _codeKeywords) {
    collect(kw);
  }
  if (codes.isEmpty) collect(_codeKeywordFallback);

  final seen = <String>{};
  return codes.where(seen.add).toList();
}

/// 提取物流单号（只用于信息区分，不进入路线）。
String? _extractTrackingNumber(String t) {
  final valueRe = RegExp(r'[：:]*\s*(\d{6,})');
  for (final kw in _trackingKeywords) {
    final i = t.indexOf(kw);
    if (i >= 0) {
      final code = _anchoredValue(t.substring(i + kw.length), valueRe);
      if (code != null) return code;
    }
  }
  // 「中通快递：79167208939596」「邮政快递包裹：9841793238437」这种公司名 + 长数字。
  final m = RegExp(
    r'(?:中通|圆通|申通|韵达|顺丰|京东|极兔|百世|邮政|德邦|天天|优速|安能)'
    r'\s*快递\s*(?:包裹)?\s*[：:]?\s*(\d{8,})',
  ).firstMatch(t);
  return m?.group(1);
}

/// 提取货架号与其所在行的位置描述。
(int, String?)? _extractShelf(String t) {
  final m1 = _shelfNumFirst.firstMatch(t);
  final m2 = _shelfNumLast.firstMatch(t);
  Match? m;
  int number;
  if (m1 != null) {
    m = m1;
    number = int.parse(m1.group(1)!);
  } else if (m2 != null) {
    m = m2;
    number = int.parse(m2.group(1)!);
  } else {
    return null;
  }

  // 位置：货架号所在行、匹配位置之前的文本。
  final lineStart = t.lastIndexOf('\n', m.start);
  final prefix = t.substring(lineStart + 1, m.start);
  final location = _cleanLocation(prefix);
  return (number, location);
}

/// 清洗位置描述：去掉公司 / 柜机 / 快递等词与标点。
String? _cleanLocation(String prefix) {
  var s = prefix;
  for (final k in [..._cabinets, '快递', '物流', '取件', '包裹']) {
    s = s.replaceAll(k, ' ');
  }
  s = s.replaceAll(RegExp(r'[\s，,。．:：、·•—\-－＿_~～]+'), ' ');
  s = s.trim();
  return s.isEmpty ? null : s;
}

/// 在文字里找柜机 / 位置关键词，按优先级返回（不按出现顺序）。
/// 优先级：丰巢/蜂巢 > 京东/顺丰 > 菜鸟驿站/驿站 > 其他柜机。
String? _findCabinet(String t) {
  if (t.contains('丰巢')) return '丰巢';
  if (t.contains('蜂巢')) return '蜂巢';
  if (t.contains('京东')) return '京东';
  if (t.contains('顺丰')) return '顺丰';
  if (t.contains('菜鸟驿站')) return '菜鸟驿站';
  if (t.contains('驿站')) return '驿站';
  if (t.contains('快递柜')) return '快递柜';
  if (t.contains('智能柜')) return '智能柜';
  if (t.contains('代收点')) return '代收点';
  return null;
}

/// 确定货架类型（按柜机 / 位置，不按快递公司）。
String _determineShelfType(String? cabinet) {
  if (cabinet == '丰巢' || cabinet == '蜂巢') return ShelfType.hive;
  if (cabinet == '京东') return ShelfType.area;
  if (cabinet == '顺丰') return ShelfType.area;
  return ShelfType.postal;
}

/// 解析整段 OCR 文本（已按行拆好），返回所有订单。
List<OrderInfo> _parseOrders(List<String> lines) {
  final t = lines.join('\n');
  final cabinet = _findCabinet(t);
  final shelfType = _determineShelfType(cabinet);
  var shelf = _extractShelf(t);
  final tracking = _extractTrackingNumber(t);
  final status = _firstHit(t, _statuses);
  final codes = _extractPickupCodes(lines);

  // 没有「X号柜/货架」等显式货架号时，从分段取件码第一段推导
  // （如 31-3-8437 的 31 号货架）。
  if (shelf == null && codes.isNotEmpty) {
    final segs =
        codes.first.split(RegExp(_sep)).where((s) => s.isNotEmpty).toList();
    if (segs.length >= 2) {
      final n = int.tryParse(segs.first);
      if (n != null) shelf = (n, null);
    }
  }

  OrderInfo build(String? code) => OrderInfo(
        pickupCode: code,
        shelfNumber: shelf?.$1,
        shelfType: shelfType,
        location: shelf?.$2,
        cabinetName: cabinet,
        trackingNumber: tracking,
        deliveryStatus: status,
        confirmationRequired:
            code == null || (shelfType != ShelfType.area && shelf?.$1 == null),
        source: t,
      );

  if (codes.isEmpty) {
    // 没有取件码，但能定位（有货架号 / 柜机）时仍生成一条，交由用户补码。
    if (shelf == null && cabinet == null) return [];
    return [build(null)];
  }
  return [for (final c in codes) build(c)];
}

/// 根据类型 + 编号匹配货架。
///
/// - hive N → 建筑外 type=hive 且 number=N 的货架。
/// - postal N → type=postal 且 number=N 的货架（即建筑内「内N」）。
/// - area(京东/顺丰) → id 为「京东」/「顺丰」的区域。
String? matchShelfId(OrderInfo o, StationMap map) {
  for (final s in map.shelves) {
    if (o.shelfType == ShelfType.area) {
      if (s.type == ShelfType.area && s.label == o.cabinetName) return s.id;
    } else {
      if (s.type == o.shelfType && s.number == o.shelfNumber) return s.id;
    }
  }
  return null;
}

/// 一次性解析并匹配，返回带货架的订单列表。
List<RecognizedOrder> recognize(List<OcrLine> lines, StationMap map) {
  final normalized = [
    for (final l in lines) _normalize(l.text).trim(),
  ]..removeWhere((s) => s.isEmpty);
  if (normalized.isEmpty) return [];

  return [
    for (final o in _parseOrders(normalized))
      RecognizedOrder(o, matchShelfId(o, map)),
  ];
}

/// 兼容旧调用：纯文本识别（把整段文字当作一行处理）。
List<RecognizedOrder> recognizeText(String text, StationMap map) =>
    recognize([OcrLine.text(text)], map);
