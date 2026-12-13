import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';

/// 一条更新信息。
class UpdateInfo {
  final String version;
  final int build;
  final String url;
  final String note;
  const UpdateInfo({
    required this.version,
    required this.build,
    required this.url,
    required this.note,
  });
}

/// 应用内自动更新服务。
///
/// 更新信息 JSON 放在 GitHub 仓库里，格式：
/// ```json
/// {
///   "version": "1.0.1",
///   "build": 2,
///   "url": "https://github.com/Willow0430/wuge/releases/download/v1.0.1/wuge-release.apk",
///   "note": "1. 修复 xxx\n2. 新增 yyy"
/// }
/// ```
/// `update.json` 走 raw 地址，APK 建议用 GitHub Release 附件（比 raw 稳定）。
///
/// ⚠️ 国内网络：raw.githubusercontent.com / github.com 常被墙或极慢，
/// 78MB 的 APK 很可能下不动。若别人点「检查更新」一直失败，改用 Gitee 码云
/// （把 update.json 和 APK 放 Gitee 公开仓库，再把下面 updateUrl 换成 Gitee raw 地址）。
class UpdateService {
  /// 改成你自己的 GitHub 仓库 update.json 的 raw 地址。
  static const String updateUrl =
      'https://raw.githubusercontent.com/Willow0430/wuge/main/update.json';

  static const MethodChannel _channel = MethodChannel('com.wuge.app/installer');

  /// 检查是否有新版本。没有更新返回 null。
  Future<UpdateInfo?> check() async {
    final info = await PackageInfo.fromPlatform();
    final currentBuild = int.tryParse(info.buildNumber) ?? 0;

    final resp = await Dio().get(updateUrl);
    final raw = resp.data;
    final data = (raw is String ? jsonDecode(raw) : raw) as Map<String, dynamic>;

    final latestBuild = (data['build'] as num?)?.toInt() ?? 0;
    final latestVersion = data['version'] as String? ?? '';
    final url = data['url'] as String? ?? '';
    final note = data['note'] as String? ?? '';

    if (url.isEmpty || latestBuild <= currentBuild) return null;

    return UpdateInfo(
      version: latestVersion,
      build: latestBuild,
      url: url,
      note: note,
    );
  }

  /// 下载 APK 到临时目录，返回本地文件路径。
  Future<String> download(String url,
      {void Function(double progress)? onProgress}) async {
    final dir = await getTemporaryDirectory();
    final path = '${dir.path}${Platform.pathSeparator}wuge-update.apk';
    await Dio().download(url, path, onReceiveProgress: (received, total) {
      if (total > 0 && onProgress != null) {
        onProgress(received / total);
      }
    });
    return path;
  }

  /// 调起系统安装 APK。
  Future<void> install(String path) async {
    await _channel.invokeMethod('installApk', {'path': path});
  }
}
