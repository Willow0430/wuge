# 物格（Wuge）

面向快递驿站的离线取件地图与多目标路线规划应用。

物格将真实快递驿站中的货架、墙体、门和出入口抽象为可计算的空间地图，结合本地文字识别、空间约束下的路径搜索与多目标访问顺序优化，为用户规划多件快递的取件路线。

它解决的是一个具体的问题：在快递驿站一次性取多件快递时，用户需要反复寻找货架、判断先后顺序与行走路线。物格把这些空间信息结构化，自动给出「必须走门、不穿墙」的取件路线，而不是简单的货架位置查询。

核心特性：

- 真实场景的空间建模：将驿站布局转化为二维空间数据，统一维护、避免坐标硬编码。
- OCR 取件信息识别：本地识别取件码，识别过程不上传图片。
- 墙体与门洞约束下的路径规划：路线只能从门洞穿墙。
- 多目标访问顺序优化：一次规划多件快递的取件顺序。
- 从实际生活需求出发的独立软件设计与开发。

---

## 项目当前状态

> 本项目处于**试点与持续完善**阶段，尚未覆盖其他场地。

| 项目 | 现状 |
| --- | --- |
| 试点场景 | 沈阳建筑大学校内快递驿站 |
| 当前平台 | Android |
| 地图适配范围 | 当前试点驿站（尚未完成其他学校、其他快递驿站的地图适配） |
| 开发状态 | 试点与持续完善阶段 |

目前项目中的地图数据依据沈阳建筑大学校内快递驿站的实际场景配置，尚未完成其他学校、其他快递驿站的地图适配。当前仅提供 Android 版本，暂未提供可供用户使用的 iOS 版本。

---

## 核心功能与技术特点

### 空间地图建模

- 使用 JSON 描述货架、墙体、门洞和出入口。
- 将实际驿站布局转化为二维空间数据。
- 地图数据统一维护在 `assets/map/station_map.json`，运行时读取，避免坐标硬编码到代码中。

### 本地 OCR 识别

- 使用 Google ML Kit 中文文字识别。
- 支持选择图片识别取件信息。
- 在设备本地完成图片文字识别，不上传识别图片。
- 识别前对图片做预处理（灰度、放大、增强对比度），提升对低对比度 / 小字图片的识别准确率。

### 路径搜索

- 使用网格 Dijkstra 算法。
- 支持八方向移动。
- 斜向移动代价为 √2。
- 将墙体（含厚度）、门洞等空间约束纳入路径搜索：墙体会阻塞通行，门洞在墙上「挖」出开口，路线只能从开口穿墙。

### 多目标路线优化

- 使用 TSP 思路优化多个取件目标的访问顺序。
- 目标数量不超过 7 时采用穷举。
- 超过 7 个目标时采用最近邻与 2-opt 方法。
- 使用视线平滑方法优化最终路径，得到更简洁的折线。

---

## 技术栈

| 技术类别 | 使用技术 |
| --- | --- |
| 应用框架 | Flutter |
| 开发语言 | Dart |
| 文字识别 | Google ML Kit |
| 地图数据 | JSON |
| 路径搜索 | Dijkstra |
| 多目标优化 | TSP、最近邻、2-opt |
| 本地数据存储 | SharedPreferences |

---

## 路线规划流程

1. 加载驿站地图数据。
2. 识别用户提供的取件信息。
3. 匹配对应货架与取件区域。
4. 根据墙体、门洞等空间约束计算可行路径。
5. 优化多个取件目标的访问顺序。
6. 展示最终取件路线。

---

## 项目目录结构

```
lib/
  main.dart                       # 入口 + 深色模式切换
  models/
    station_map.dart              # 数据模型（Shelf / Wall / Door / Entrance / StationMap）
  services/
    map_loader.dart               # 读取 assets/map/station_map.json
    update_service.dart           # 应用内自动更新
    routing/
      routing_engine.dart         # 网格 Dijkstra + 高层 RoutePlanner
      path_smoothing.dart         # 视线法折线平滑
      tsp.dart                    # 取件顺序优化（穷举 / 最近邻 + 2-opt）
    ocr/
      ocr_service.dart            # MLKit 本地 OCR + 图像预处理
      parse_rules.dart            # OCR 解析规则
  state/
    app_state.dart                # 已选货架 / 起终点 / 本地持久化
  ui/
    map_view.dart                 # 缩放拖拽 + 点击命中
    map_painter.dart              # 绘制地图（墙 / 门 / 货架 / 路线）
    home_page.dart                # 主界面 + 路线计算 + 选图识别入口
    ocr_confirm_page.dart         # 识别结果确认
assets/
  map/
    station_map.json              # 地图数据（唯一数据源）
test/
  parse_rules_test.dart           # 解析规则单元测试
  routing_test.dart               # 路线约束单元测试
```

---

## 地图数据结构

地图数据为单一 JSON 文件，坐标原点在左上角 (0,0)，x 向右、y 向下，地图尺寸 1000 × 800。

### 顶层结构

```jsonc
{
  "meta":      { "name": "驿站取件地图", "width": 1000, "height": 800, "grid": 5 },
  "shelves":   [ /* 货架与区域 */ ],
  "walls":     [ /* 墙段 */ ],
  "doors":     [ /* 门 */ ],
  "entrances": [ /* 出入口 */ ]
}
```

`grid` 是寻路网格边长（像素），默认 5，越小越精确但越慢。

### 字段说明

- `shelves[]`：货架或取件区域。字段 `id`、`label`、`type`（`hive` 丰巢 / `postal` 邮政 / `area` 京东·顺丰）、`number`（用于 OCR 匹配，`area` 为 `null`）、`x/y/w/h`、`verified`（未核对时界面用虚线框）。
- `walls[]`：任意方向墙段。字段 `x1/y1/x2/y2` 与 `thickness`（墙厚，寻路时向两侧扩展为阻塞带）。
- `doors[]`：门，在墙上挖出开口。字段 `x/y`（中心点）、`width`（沿墙开口宽度）、`depth`（穿墙深度）、`axis`（`horizontal` / `vertical`）。
- `entrances[]`：出入口，作为路线起点 / 终点。

```jsonc
{
  "id": "内31", "label": "31", "type": "postal", "number": 31,
  "x": 550, "y": 410, "w": 60, "h": 32, "verified": true
}
```

---

## OCR 解析规则

规则集中在 `lib/services/ocr/parse_rules.dart`，按行解析，命中即返回：

| 识别文本 | 匹配结果 |
| --- | --- |
| `15号丰巢柜` | 丰巢（hive）货架 15 |
| `31-3-8437`（`-` / `－` / `—` 均可） | 邮政（postal）货架 31，层 3，取件号 8437 |
| 含 `京东` | 京东区（area） |
| 含 `顺丰` | 顺丰区（area） |

匹配货架时**同时看类型和编号**：邮政码只匹配 `postal` 货架，丰巢只匹配 `hive` 货架，避免「31 号丰巢」与「内 31 邮政」因编号相同而互相混淆。匹配不到则进入「未识别」列表。

---

## 本地运行与构建

### 环境要求

- Flutter（含 Dart）
- Android SDK 与 JDK

### 安装依赖

```bash
flutter pub get
```

### 运行测试

```bash
flutter test
```

### 构建 release APK

```bash
flutter build apk --release
```

产物位于 `build/app/outputs/flutter-apk/app-release.apk`（含离线中文 OCR 模型，体积较大）。

### 中文 OCR 依赖

`google_mlkit_text_recognition` 默认只带拉丁文模型。中文识别需要在 `android/app/build.gradle.kts` 中额外引入 `com.google.mlkit:text-recognition-chinese`，并在 `android/app/proguard-rules.pro` 中 `-dontwarn` 掉未引入的日 / 韩 / 天城文模型类，否则 release 的 R8 混淆会报缺失类。

### 国内网络镜像

`google()` / `mavenCentral()` 与 Gradle 发行包在国内直连较慢、易下载失败，本项目已配置国内镜像：

- Gradle 发行包：`android/gradle/wrapper/gradle-wrapper.properties` 指向腾讯镜像。
- Maven 依赖：`android/settings.gradle.kts`、`android/build.gradle.kts` 使用阿里云镜像（官方源保留作兜底）。

如需还原官方源，删除上述文件中的镜像地址即可。

---

## 版本更新

应用内「检查更新」会请求 `latest` Release 中固定地址的 `update.json`，比对本地版本号，有新版本则弹窗下载并跳转系统安装。

```json
{
  "version": "1.0.0",
  "build": 1,
  "url": "https://github.com/Willow0430/wuge/releases/download/latest/wuge-release.apk",
  "note": "首个可用版本"
}
```

- `build` 与 `pubspec.yaml` 的 `version: x.y.z+build` 中的 build 号保持一致，发新版时 build 号递增。
- `url` 固定指向 `latest` Release 的 APK，无需改动。
- 使用 GitHub Release 而非 `raw.githubusercontent.com` 直链，是因为后者在国内访问不稳定，而 Release 下载链路更可靠。

---

## 项目定位与后续适配

物格目前针对沈阳建筑大学校内快递驿站进行场景适配。若要推广至其他驿站，需要重新采集、配置和校准对应场地的空间地图数据（货架位置、墙体、门洞与出入口）。

项目的核心价值在于将**真实空间建模**、**文字识别**与**路径优化**结合起来：它不只是展示货架位置，而是把一个具体的物理空间转化为可计算的数据结构，并在其上完成有约束的路径搜索与顺序优化。
