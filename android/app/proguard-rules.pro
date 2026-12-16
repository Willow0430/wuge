# google_mlkit_text_recognition 内部用反射 / getClass() 加载脚本模型，
# release(R8) 会把这些类裁剪或改名，导致运行时空指针崩溃：
#   Attempt to invoke virtual method 'java.lang.Class java.lang.Object.getClass()' on a null object reference
# 这里 keep 住整个 MLKit，避免被混淆破坏。
-keep class com.google.mlkit.** { *; }
-dontwarn com.google.mlkit.**
