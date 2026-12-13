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
/// 更新信息 JSON 放在 GitHub Release 的 `latest` tag 里，App 每次检查：
///   https://github.com/Willow0430/wuge/releases/download/latest/update.json
/// 该 Release 同时挂着 APK（`wuge-release.apk`），update.json 里的 url 指向它。
/// （raw.githubusercontent.com 国内被墙，走 Release 资产更稳。）
///
/// ```json
/// {
///   "version": "1.0.0",
///   "build": 1,
///   "url": "https://github.com/Willow0430/wuge/releases/download/latest/wuge-release.apk",
///   "note": "首个可用版本"
/// }
/// ```
///
/// 发新版：改 pubspec 的 version（build 号 +1）→ build APK → 在 GitHub 的
/// `latest` Release 里删掉旧 apk/update.json，上传新两个文件即可（URL 不变）。
class UpdateService {
  /// 固定指向 `latest` Release 里的 update.json。
  static const String updateUrl =
      'https://github.com/Willow0430/wuge/releases/download/latest/update.json';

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
