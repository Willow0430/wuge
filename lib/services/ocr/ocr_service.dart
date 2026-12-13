import 'dart:io';

import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:image/image.dart' as img;
import 'package:path_provider/path_provider.dart';

/// 本地 OCR（Google MLKit 中文模型，完全离线，图片不上传）。
///
/// 识别前先做图像预处理（转灰度 → 放大 → 增强对比度），
/// 提升 MLKit 对手机拍摄的低对比度 / 小字 / 倾斜图片的识别准确率。
class OcrService {
  /// 识别一张图片，返回全部文本。
  Future<String> recognizeText(String imagePath) async {
    final recognizer = TextRecognizer(script: TextRecognitionScript.chinese);
    try {
      final preprocessed = await _preprocess(imagePath);
      final input = preprocessed == null
          ? InputImage.fromFilePath(imagePath)
          : InputImage.fromFilePath(preprocessed);
      final result = await recognizer.processImage(input);
      return result.text;
    } finally {
      await recognizer.close();
    }
  }

  /// 预处理图片，返回处理后临时文件路径；解码失败返回 null（退回原图）。
  Future<String?> _preprocess(String imagePath) async {
    try {
      final bytes = await File(imagePath).readAsBytes();
      var decoded = img.decodeImage(bytes);
      if (decoded == null) return null;

      // 应用 EXIF 旋转（手机竖拍会带旋转标记，先摆正再识别）。
      decoded = img.bakeOrientation(decoded);

      // 转灰度，去掉色彩噪声。
      decoded = img.grayscale(decoded);

      // 短边过小时放大，帮助识别小字（最多 2 倍）。
      final shortSide =
          decoded.width < decoded.height ? decoded.width : decoded.height;
      if (shortSide < 1200) {
        final scale = (1200 / shortSide).clamp(1.0, 2.0);
        decoded = img.copyResize(
          decoded,
          width: (decoded.width * scale).round(),
        );
      }

      // 增强对比度，让文字与背景更分明。
      decoded = img.adjustColor(decoded, contrast: 1.4);

      final jpg = img.encodeJpg(decoded, quality: 95);
      final dir = await getTemporaryDirectory();
      final tmp = File(
        '${dir.path}${Platform.pathSeparator}'
        'ocr_${DateTime.now().millisecondsSinceEpoch}.jpg',
      );
      await tmp.writeAsBytes(jpg);
      return tmp.path;
    } catch (_) {
      return null; // 预处理失败就退回原图
    }
  }
}
