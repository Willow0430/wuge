/// 一行 OCR 识别结果（含位置与置信度）。
///
/// 由 MLKit 的 [TextLine] 转换而来，用于后续按「关键词 + 空间邻近」做语义分类，
/// 而不是只拿到一段纯文本。
class OcrLine {
  final String text;
  final double left;
  final double top;
  final double width;
  final double height;

  /// 该行文字的可信度（MLKit 仅 Android 提供；无法提供时为 null）。
  final double? confidence;

  const OcrLine({
    required this.text,
    this.left = 0,
    this.top = 0,
    this.width = 0,
    this.height = 0,
    this.confidence,
  });

  /// 构造一个没有位置信息的纯文本行（用于单元测试 / 简单场景）。
  factory OcrLine.text(String text) => OcrLine(text: text);

  double get right => left + width;
  double get bottom => top + height;

  double get centerX => left + width / 2;
  double get centerY => top + height / 2;
}
