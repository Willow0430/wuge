import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';

/// 本地 OCR（Google MLKit 中文模型，完全离线，图片不上传）。
class OcrService {
  /// 识别一张图片，返回全部文本。
  Future<String> recognizeText(String imagePath) async {
    final recognizer = TextRecognizer(script: TextRecognitionScript.chinese);
    try {
      final input = InputImage.fromFilePath(imagePath);
      final result = await recognizer.processImage(input);
      return result.text;
    } finally {
      await recognizer.close();
    }
  }
}
