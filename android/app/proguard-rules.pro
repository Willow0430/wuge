# google_mlkit_text_recognition 会静态引用多种文字的识别选项，
# 但本应用只用中文模型，其余文字模型未引入，R8 会报缺失类。
# 这里抑制这些未引入文字的告警（不影响中文识别）。
-dontwarn com.google.mlkit.vision.text.devanagari.**
-dontwarn com.google.mlkit.vision.text.japanese.**
-dontwarn com.google.mlkit.vision.text.korean.**
