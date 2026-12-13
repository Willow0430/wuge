# 物格（Wuge）— 驿站取件地图

一个离线可用的 Flutter Android 应用：把驿站货架画成地图，扫码/拍照识别取件码后，自动规划出一条「必须走门、不穿墙」的取件路线。

- 地图数据全部来自 `assets/map/station_map.json`（单一数据源，无硬编码坐标）
- 寻路：网格 Dijkstra（8 方向，斜向代价 √2）+ 视线平滑 + TSP 排序
- OCR：本地 MLKit 中文识别，**不上传、不联网**
- 隐私：手机号、姓名等隐私信息不显示、不保存、不写日志；取件码只存本地

---

## 1. 环境与构建

本机环境（Windows）：

| 组件 | 位置 | 版本 |
| --- | --- | --- |
| Flutter | `C:\Users\Lenovo\dev\flutter` | 3.50.3 (stable) |
| JDK | `C:\Users\Lenovo\dev\jdk-21` | 21 |
| Android SDK | `C:\Users\Lenovo\dev\android-sdk` | platform android-36, build-tools 36.0.0 |

每次在终端构建前先导出环境变量（shell 状态不跨命令保留）：

```bash
export PATH="/c/Users/Lenovo/dev/flutter/bin:$PATH"
export JAVA_HOME="C:\Users\Lenovo\dev\jdk-21"
```

### 运行测试

```bash
flutter test
```

### 打包 release APK

```bash
flutter build apk --release
```

产物路径：

```
build/app/outputs/flutter-apk/app-release.apk
```

（本机已构建出的 APK：`C:\Users\Lenovo\dev\wuge\build\app\outputs\flutter-apk\app-release.apk`，约 76 MB，含离线中文 OCR 模型。）

### 国内网络：镜像已配置

`services.gradle.org` 与 `google()/mavenCentral()` 在国内直连很慢、易下载失败，本项目已改用国内镜像（不影响功能，出包更快）：

- Gradle 发行包：`android/gradle/wrapper/gradle-wrapper.properties` → 腾讯镜像 `mirrors.cloud.tencent.com`
- Maven 依赖：`android/settings.gradle.kts`、`android/build.gradle.kts` → 阿里云 `maven.aliyun.com`（原 `google()/mavenCentral()` 保留作兜底）

如需还原为官方源，把上述文件里的镜像地址删掉即可。

### 中文 OCR 模型

`google_mlkit_text_recognition` 默认只带拉丁文模型。中文识别需要额外引入 `com.google.mlkit:text-recognition-chinese`（已在 `android/app/build.gradle.kts` 中加入），并在 `android/app/proguard-rules.pro` 中 `-dontwarn` 掉未使用的日/韩/天城文模型类，否则 release 的 R8 混淆会报缺失类。

### 安装到手机

```bash
adb install -r build/app/outputs/flutter-apk/app-release.apk
```

---

## 2. 编辑地图数据 `assets/map/station_map.json`

坐标系：**左上角为原点 (0,0)**，x 向右，y 向下；整张地图为 **1000 × 800**。

### 顶层结构

```jsonc
{
  "meta": { "name": "驿站取件地图", "width": 1000, "height": 800, "grid": 5, "calibrated": false },
  "shelves": [ /* 货架与区域 */ ],
  "walls":   [ /* 墙段 */ ],
  "doors":   [ /* 门 */ ],
  "entrances": [ /* 四个角入口 */ ]
}
```

`grid` 是寻路网格边长（像素），默认 5，越小越精确但越慢。`calibrated` 为 `false` 时界面显示「地图校准中，距离仅供参考」。

### 货架 `shelves[]`

```jsonc
{ "id": "内31", "label": "31", "type": "postal", "number": 31,
  "x": 550, "y": 410, "w": 60, "h": 32, "verified": true }
```

| 字段 | 含义 |
| --- | --- |
| `id` | 唯一标识（建筑内重号货架用「内25」这类 id 区分） |
| `label` | 图上显示的编号/名称 |
| `type` | `hive`(丰巢,蓝) / `postal`(邮政,橙) / `area`(京东/顺丰,灰) |
| `number` | 用于 OCR 匹配的编号；`area` 为 `null` |
| `x,y,w,h` | 矩形左上角与宽高（像素） |
| `verified` | `false` 时界面用虚线框（编号/位置未核对） |

> `area` 类型（京东区/顺丰区）是**可通行**的房间，本身不阻塞，但也是可选中的取件目标。它们的 `id` 必须是 `京东`、`顺丰`（OCR 按 `label` 匹配）。

### 墙 `walls[]`

```jsonc
{ "id": "W-N", "name": "北外墙", "x1": 100, "y1": 320, "x2": 980, "y2": 320, "thickness": 8 }
```

任意方向的线段，`thickness` 是墙厚（寻路时按 `thickness/2` 向两侧扩展成阻塞带）。

### 门 `doors[]`

```jsonc
{ "id": "jd", "name": "京东门", "x": 300, "y": 320,
  "width": 32, "depth": 16, "axis": "horizontal", "wallId": "W-N" }
```

| 字段 | 含义 |
| --- | --- |
| `x,y` | 门中心点 |
| `width` | 开口宽度（沿墙方向） |
| `depth` | 开口深度（穿墙方向） |
| `axis` | `horizontal`(墙是横的) / `vertical`(墙是竖的) |

门会在墙上「挖」出一个开口，路线只能从开口穿过墙。**改墙的位置/厚度后，要同步检查门是否仍盖住墙的开口。**

### 入口 `entrances[]`

```jsonc
{ "id": "e1", "name": "①左上", "x": 20, "y": 80 }
```

四个角入口（e1 左上 / e2 左下 / e3 右上 / e4 右下），作为路线起点/终点。

---

## 3. OCR 解析规则

规则集中在 `lib/services/ocr/parse_rules.dart`，按行解析，命中即返回：

| 识别文本 | 结果 |
| --- | --- |
| `15号丰巢柜` | 丰巢 hive 15 |
| `31-3-8437`（`-`/`－`/`—` 均可） | 邮政 postal 31（=建筑内「内31」），层 3，取件号 8437 |
| 含 `京东` | 京东区 area |
| 含 `顺丰` | 顺丰区 area |

匹配货架时**同时看类型和编号**：邮政码只匹配 `postal` 货架，丰巢只匹配 `hive` 货架，避免 31 号丰巢与「内31」邮政混淆。匹配不到 → 进入「未识别」列表。

---

## 4. 目录结构

```
lib/
  main.dart                     # 入口 + 深色模式切换
  models/station_map.dart       # 数据模型（Shelf/Wall/Door/Entrance/StationMap）
  services/
    map_loader.dart             # 读取 assets/map/station_map.json
    routing/
      routing_engine.dart       # 网格 Dijkstra + 路线拼接 + 高层 RoutePlanner
      path_smoothing.dart       # 视线法折线平滑（基于网格）
      tsp.dart                  # 货架访问顺序（≤7 穷举，>7 最近邻 + 2-opt）
    ocr/
      parse_rules.dart          # 解析规则（独立，方便修改）
      ocr_service.dart          # MLKit 本地 OCR
  state/app_state.dart          # 选中货架 / 起终点 / 本地持久化
  ui/
    map_view.dart               # 缩放拖拽 + 点击命中
    map_painter.dart            # 绘制地图（墙/门/货架/路线/调试）
    home_page.dart              # 主界面 + 路线计算 + 拍照识别入口
    ocr_confirm_page.dart       # 识别结果确认
```

---

## 5. iOS 版（需 Mac）

iOS 的 Dart 代码与 Android 完全共用（跨平台），`ios/` 目录已生成并配好：

- `ios/Runner/Info.plist`：已加入相机、相册权限描述（OCR 拍照/选图需要）。
- `ios/Podfile`：已设置 `platform :ios, '15.5'`（`google_mlkit_text_recognition` 要求 iOS ≥ 15.5）。
- 中文 OCR 模型：iOS 侧由 `GoogleMLKit/TextRecognition` 这个 CocoaPods 依赖全包，无需额外配置。

**但 iOS 的编译必须在 macOS + Xcode 上完成，Windows 无法出 iOS 包。** 拿到一台 Mac 后：

```bash
cd 项目目录
flutter pub get
flutter build ios --release      # 或 flutter build ipa --release
```

产物在 `build/ios/` 下；真机安装需在 Xcode 里用 Apple ID 签名（免费账号即可侧载到自己的 iPhone）。

> 国内网络下，首次在 Mac 上构建前建议给 CocoaPods 配清华镜像源，否则 GoogleMLKit 下载很慢：
> ```bash
> gem sources --add https://mirrors.tuna.tsinghua.edu.cn/gems/ --remove https://rubygems.org/
> ```

---

## 6. 应用内自动更新（GitHub）

App 右上角有「检查更新」图标，点它会请求仓库里的 `update.json`，比对本机版本号，有新版本就弹窗提示下载并跳转系统安装。以后你只在仓库里更新 APK 和 `update.json`，其他人打开 App 点一下就能更新。

### 一次性配置（GitHub）

1. 在 `github.com/Willow0430/wuge` 仓库根目录放一个 `update.json`（格式见下）。
2. 把 APK 作为 **Release 附件** 上传（比 raw 稳定）：
   仓库页右侧 **Releases → Create a new release** → 填 Tag（如 `v1.0.1`）→ 上传 `wuge-release.apk` → **Publish release**。发布后 APK 地址形如：
   `https://github.com/Willow0430/wuge/releases/download/v1.0.1/wuge-release.apk`
3. `update.json` 里的 `url` 填上面这个 Release 地址。
4. `lib/services/update_service.dart` 里的 `updateUrl` 已配成你的仓库：
   `https://raw.githubusercontent.com/Willow0430/wuge/main/update.json`（默认分支为 `main`，如用 `master` 请自行改）。

### ⚠️ 国内网络（重要）

GitHub 的 raw / Release 下载在国内经常被墙或极慢，**78MB 的 APK 大概率下不动**。如果别人点「检查更新」一直失败，改用 Gitee 码云（国内快、免费、流程相同）：

1. 注册 [gitee.com](https://gitee.com)，建公开仓库（如 `wuge-update`），把 `update.json` 和 `wuge-release.apk` 传到仓库根目录。
2. 改 `lib/services/update_service.dart` 顶部 `updateUrl` 为：
   `https://gitee.com/<用户名>/wuge-update/raw/master/update.json`
3. 重新 `flutter build apk --release` 出包再发。

### `update.json` 格式

```json
{
  "version": "1.0.1",
  "build": 2,
  "url": "https://github.com/Willow0430/wuge/releases/download/v1.0.1/wuge-release.apk",
  "note": "1. 修复路线问题\n2. 新增XX"
}
```

- `build` 要和 `pubspec.yaml` 的 `version: x.y.z+build` 里的 build 号一致（当前是 1）。发新版时 build 号 +1。
- `url` 是 APK 的下载直链。

### 每次发新版流程

1. 改 `pubspec.yaml` 的 `version`，build 号 +1（如 `1.0.1+2`）。
2. `flutter build apk --release` 出新 APK。
3. 新建一个 Release 上传新 APK（或覆盖旧文件），并更新 `update.json` 的 `build`/`url`/`note`。
4. 其他人下次打开 App 点「检查更新」即可看到并更新。

> 注意：Android 首次安装需允许「安装未知来源应用」；App 内更新下载完成后会跳系统安装页，点「安装」完成更新。若 GitHub/Gitee 的大文件下载都不稳定，可把 APK 传到阿里云 OSS / 腾讯云 COS 拿到稳定直链，再把 `update.json` 里的 `url` 换成 OSS 地址即可。

---

## 7. 已知说明

- `flutter analyze` 会提示 `package:flutter/material.dart` 已被弃用（Flutter 3.50 引入 `material_ui`，info 级）。为稳定起见保留 `material.dart`，不影响构建与运行。
- Android Studio 未安装；命令行 Android SDK 足以完成 APK 构建。
