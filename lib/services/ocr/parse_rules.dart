import '../../models/station_map.dart';

/// 解析规则：把 OCR 文本解析成取件信息。
///
/// 规则独立放在本文件，方便以后修改。
///
/// 规则：
/// 1. "N号丰巢柜" → 丰巢(hive) 货架 N（建筑外的 N 号）。
/// 2. 邮政取件码 "31-3-8437" → 邮政(postal) 货架 31（即建筑内 "内31"），
///    第二段=层数，第三段=取件号。
/// 3. 出现"京东"/"顺丰"取件信息 → 对应 京东区 / 顺丰区(area)。
/// 4. 匹配货架时同时看类型和编号，邮政码只匹配 postal，丰巢只匹配 hive。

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
  final int? number; // 货架号（area 为 null）
  final String? layer; // 层数（仅 postal）
  final String? pickupCode; // 取件号（仅 postal）
  final String? company; // 快递公司
  final String source; // 命中的原始文本片段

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

/// 数字组之间的分隔符：中英文连字符、点、下划线、空格等（OCR 常把 - 认成这些）。
const _sep = r'[\s\-－—–·•.、＿_~～]+';

final _hiveRe = RegExp(r'(\d+)\s*[号#]?\s*丰巢[柜格口]*');
final _postalRe = RegExp(r'(\d+)' + _sep + r'(\d+)' + _sep + r'(\d+)');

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

/// 解析单行文本。未识别返回 null。
ParsedItem? parseLine(String line) {
  final t = _normalize(line).trim();
  if (t.isEmpty) return null;

  // 1) 丰巢
  final hive = _hiveRe.firstMatch(t);
  if (hive != null) {
    return ParsedItem(
      type: ParcelType.hive,
      number: int.tryParse(hive.group(1) ?? ''),
      layer: null,
      pickupCode: null,
      company: '丰巢',
      source: t,
    );
  }

  // 2) 邮政取件码
  final postal = _postalRe.firstMatch(t);
  if (postal != null) {
    return ParsedItem(
      type: ParcelType.postal,
      number: int.tryParse(postal.group(1) ?? ''),
      layer: postal.group(2),
      pickupCode: postal.group(3),
      company: '邮政',
      source: t,
    );
  }

  // 3) 京东 / 顺丰
  final hasJd = t.contains('京东');
  final hasSf = t.contains('顺丰');
  if (hasJd || hasSf) {
    final company = hasJd ? '京东' : '顺丰';
    return ParsedItem(
      type: ParcelType.area,
      number: null,
      layer: null,
      pickupCode: null,
      company: company,
      source: t,
    );
  }

  return null;
}

/// 从整段 OCR 文本解析出所有条目（按行处理，去重）。
List<ParsedItem> parseAll(String text) {
  final lines = text.split(RegExp(r'[\r\n]+'));
  final items = <ParsedItem>[];
  final seen = <String>{};
  for (final line in lines) {
    final item = parseLine(line);
    if (item == null) continue;
    // 去重（同一行只取一次）
    final key = '${item.type}:${item.number}:${item.layer}:${item.pickupCode}:${item.company}';
    if (seen.add(key)) items.add(item);
  }
  return items;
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
