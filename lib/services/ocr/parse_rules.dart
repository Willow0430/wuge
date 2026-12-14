import '../../models/station_map.dart';

/// 关键词驱动的取件信息解析。
///
/// 不同快递 App / 短信的截图排版差异很大，因此不用固定格式，而是做关键词识别：
/// 1. 公司（去哪）：出现「丰巢 / 京东 / 顺丰」等关键词判断类型；其余（邮政、菜鸟、
///    驿站、中通、圆通、韵达、申通、极兔…）统一进室内「邮政」货架。
/// 2. 取件码（快递号）：「取件码 / 取货码 / 提货码 / 快递号 / 取件号」后面紧跟的数字。
/// 3. 货架号（多少号位置）：「X号柜 / X柜 / X号货架 / 货架X」；或取件码第一段
///    （如 31-3-8437 的 31）。

enum ParcelType { hive, postal, area }

extension ParcelTypeLabel on ParcelType {
  String get label => switch (this) {
        ParcelType.hive => '丰巢',
        ParcelType.postal => '邮政',
        ParcelType.area => '区域',
      };
}

/// 一条解析结果。
class ParsedItem {
  final ParcelType type;
  final int? number; // 货架号 / 柜号（多少号位置）
  final String? layer; // 层数（可选，取件码第二段）
  final String? pickupCode; // 取件码 / 快递号（最后一段数字）
  final String? company; // 快递公司
  final String source; // 命中的原始文本

  const ParsedItem({
    required this.type,
    required this.number,
    required this.layer,
    required this.pickupCode,
    required this.company,
    required this.source,
  });

  @override
  String toString() =>
      'ParsedItem(${type.label}, num=$number, layer=$layer, code=$pickupCode, company=$company)';
}

/// 匹配后的条目（含货架）。
class RecognizedItem {
  final ParsedItem item;
  final String? shelfId; // 匹配到的货架 id；null = 未匹配（进"未识别"）
  const RecognizedItem(this.item, this.shelfId);

  bool get matched => shelfId != null;
}

// ---------- 关键词表 ----------

/// 数字组之间的分隔符：中英文连字符、点、下划线、空格等（OCR 常把 - 认成这些）。
const _sep = r'[\s\-－—–·•.、＿_~～]+';

/// 取件码关键词：后面紧跟数字。
const _codeKeywords = ['取件码', '取货码', '提货码', '快递号', '取件号'];

/// 货架号两种形态：数字在前 / 数字在后。
final _shelfNumFirst = RegExp(r'(\d+)\s*[号#]?\s*(?:丰巢)?(?:柜|货架|格口)');
final _shelfNumLast = RegExp(r'(?:丰巢柜|货架|丰巢)\s*[号#]?\s*(\d+)');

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

/// 识别快递公司，返回 (类型, 公司名)。
(ParcelType, String) _detectCompany(String t) {
  if (t.contains('丰巢')) return (ParcelType.hive, '丰巢');
  if (t.contains('京东')) return (ParcelType.area, '京东');
  if (t.contains('顺丰')) return (ParcelType.area, '顺丰');
  // 其余（邮政 / 菜鸟 / 驿站 / 中通 / 圆通 / 韵达 / 申通 / 极兔…）都进室内邮政货架。
  return (ParcelType.postal, '驿站');
}

/// 是否含任一公司/快递关键词（用于兜底判断是否真的是一段取件通知）。
bool _hasCompanyKeyword(String t) =>
    t.contains('丰巢') ||
    t.contains('京东') ||
    t.contains('顺丰') ||
    t.contains('邮政') ||
    t.contains('菜鸟') ||
    t.contains('驿站') ||
    t.contains('快递') ||
    t.contains('包裹') ||
    t.contains('中通') ||
    t.contains('圆通') ||
    t.contains('韵达') ||
    t.contains('申通') ||
    t.contains('极兔') ||
    t.contains('百世') ||
    t.contains('EMS');

/// 提取所有「取件码」关键词后面的数字串（可含连字符）。
List<String> _extractCodes(String t) {
  final codes = <String>[];
  for (final kw in _codeKeywords) {
    for (final m in kw.allMatches(t)) {
      final rest = t.substring(m.end);
      final cm = RegExp(r'(\d+(?:' + _sep + r'\d+){0,3})').firstMatch(rest);
      if (cm != null) codes.add(cm.group(1)!);
    }
  }
  // 去重保序
  final seen = <String>{};
  return codes.where(seen.add).toList();
}

/// 兜底：没有取件码关键词时，找「数字-数字-数字」这种像取件码的模式。
String? _fallbackCode(String t) {
  final m = RegExp(r'(\d+' + _sep + r'\d+' + _sep + r'\d+)').firstMatch(t);
  return m?.group(1);
}

/// 把取件码按分隔符拆成数字段。
List<String> _splitCode(String code) =>
    code.split(RegExp(_sep)).where((s) => s.isNotEmpty).toList();

/// 提取货架号（多少号位置）：
/// 1) 「X号柜 / X柜 / X号货架 / 货架X / X号丰巢柜 / 丰巢柜X」；
/// 2) 取件码第一段（如 31-3-8437 的 31）。
int? _extractShelfNumber(String t, String? code) {
  final m1 = _shelfNumFirst.firstMatch(t);
  if (m1 != null) return int.tryParse(m1.group(1)!);
  final m2 = _shelfNumLast.firstMatch(t);
  if (m2 != null) return int.tryParse(m2.group(1)!);
  if (code != null) {
    final parts = _splitCode(code);
    if (parts.length >= 2) return int.tryParse(parts.first);
  }
  return null;
}

/// 从整段 OCR 文本解析出所有条目。
List<ParsedItem> parseAll(String text) {
  final t = _normalize(text).trim();
  if (t.isEmpty) return [];

  final (type, company) = _detectCompany(t);

  var codes = _extractCodes(t);
  if (codes.isEmpty) {
    final fb = _fallbackCode(t);
    if (fb != null) codes = [fb];
  }

  final items = <ParsedItem>[];
  if (codes.isEmpty) {
    // 没有取件码：靠「公司关键词 + 柜号」也能定位。
    final number = _extractShelfNumber(t, null);
    if (number == null && !_hasCompanyKeyword(t)) return [];
    items.add(ParsedItem(
      type: type,
      number: number,
      layer: null,
      pickupCode: null,
      company: company,
      source: t,
    ));
  } else {
    for (final code in codes) {
      final segs = _splitCode(code);
      items.add(ParsedItem(
        type: type,
        number: _extractShelfNumber(t, code),
        layer: segs.length >= 3 ? segs[1] : null,
        pickupCode: segs.isEmpty ? null : segs.last,
        company: company,
        source: t,
      ));
    }
  }
  return items;
}

/// 解析单行文本（兼容旧调用），未识别返回 null。
ParsedItem? parseLine(String line) {
  final items = parseAll(line);
  return items.isEmpty ? null : items.first;
}

/// 根据类型 + 编号匹配货架。
///
/// - hive N → 建筑外 type=hive 且 number=N 的货架。
/// - postal N → type=postal 且 number=N 的货架（即建筑内的 "内N"）。
/// - area(京东/顺丰) → id 为 "京东" / "顺丰" 的区域。
String? matchShelfId(ParsedItem item, StationMap map) {
  for (final s in map.shelves) {
    switch (item.type) {
      case ParcelType.hive:
        if (s.type == ShelfType.hive && s.number == item.number) return s.id;
        break;
      case ParcelType.postal:
        if (s.type == ShelfType.postal && s.number == item.number) return s.id;
        break;
      case ParcelType.area:
        if (s.type == ShelfType.area && s.label == item.company) return s.id;
        break;
    }
  }
  return null;
}

/// 一次性解析并匹配，返回带货架的条目列表。
List<RecognizedItem> recognize(String text, StationMap map) {
  return parseAll(text)
      .map((item) => RecognizedItem(item, matchShelfId(item, map)))
      .toList();
}
