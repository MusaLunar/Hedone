import 'dart:io';

import 'package:dio/dio.dart';

/// Current application version matching `pubspec.yaml` (`version: 1.1.0+2`).
const String kAppVersion = '1.1.0+2';
const String kAppVersionName = '1.1.0';
const String kAppBuildNumber = '2';
const String kAppLicense = 'AGPL-3.0';
const String kGithubRepoUrl = 'https://github.com/MusaLunar/Hedone';
const String kGithubReleasesPageUrl =
    'https://github.com/MusaLunar/Hedone/releases';
const String kGithubLatestReleaseApiUrl =
    'https://api.github.com/repos/MusaLunar/Hedone/releases/latest';

/// Parsed semantic version supporting `v1.2.3-beta.1+4` style tags.
class AppSemanticVersion implements Comparable<AppSemanticVersion> {
  const AppSemanticVersion({
    required this.major,
    required this.minor,
    required this.patch,
    this.preRelease = '',
    this.buildNumber,
  });

  final int major;
  final int minor;
  final int patch;
  final String preRelease;
  final int? buildNumber;

  static AppSemanticVersion? tryParse(String raw) {
    final cleaned = raw.trim().replaceFirst(RegExp(r'^[vV]'), '');
    final match = RegExp(
      r'^(\d+)(?:\.(\d+))?(?:\.(\d+))?(?:-([0-9A-Za-z.\-]+))?(?:\+([0-9]+))?$',
    ).firstMatch(cleaned);
    if (match == null) return null;

    final major = int.tryParse(match.group(1) ?? '');
    final minor = int.tryParse(match.group(2) ?? '0');
    final patch = int.tryParse(match.group(3) ?? '0');
    if (major == null || minor == null || patch == null) return null;

    final preRelease = match.group(4)?.trim() ?? '';
    final buildNumber =
        match.group(5) != null ? int.tryParse(match.group(5)!) : null;
    return AppSemanticVersion(
      major: major,
      minor: minor,
      patch: patch,
      preRelease: preRelease,
      buildNumber: buildNumber,
    );
  }

  /// Compares `major.minor.patch` and pre-release precedence.
  int compareCoreTo(AppSemanticVersion other) {
    if (major != other.major) return major.compareTo(other.major);
    if (minor != other.minor) return minor.compareTo(other.minor);
    if (patch != other.patch) return patch.compareTo(other.patch);

    if (preRelease.isEmpty && other.preRelease.isEmpty) return 0;
    if (preRelease.isEmpty) return 1;
    if (other.preRelease.isEmpty) return -1;

    final leftParts = preRelease.split('.');
    final rightParts = other.preRelease.split('.');
    final len =
        leftParts.length > rightParts.length ? leftParts.length : rightParts.length;
    for (var i = 0; i < len; i++) {
      if (i >= leftParts.length) return -1;
      if (i >= rightParts.length) return 1;
      final lNum = int.tryParse(leftParts[i]);
      final rNum = int.tryParse(rightParts[i]);
      if (lNum != null && rNum != null) {
        if (lNum != rNum) return lNum.compareTo(rNum);
      } else if (lNum != null) {
        return -1;
      } else if (rNum != null) {
        return 1;
      } else {
        final cmp = leftParts[i].compareTo(rightParts[i]);
        if (cmp != 0) return cmp;
      }
    }
    return 0;
  }

  @override
  int compareTo(AppSemanticVersion other) {
    final core = compareCoreTo(other);
    if (core != 0) return core;
    return (buildNumber ?? 0).compareTo(other.buildNumber ?? 0);
  }

  /// Returns whether [remote] represents a newer release than [current].
  ///
  /// GitHub tags typically omit `+build` metadata (for example `v1.0.0` vs
  /// local `1.0.0+1`). When core versions match and [remote] specifies no build
  /// number, it is treated as up-to-date rather than stale or newer.
  static bool isRemoteNewer({
    required AppSemanticVersion current,
    required AppSemanticVersion remote,
  }) {
    final core = remote.compareCoreTo(current);
    if (core != 0) return core > 0;
    if (remote.buildNumber != null && current.buildNumber != null) {
      return remote.buildNumber! > current.buildNumber!;
    }
    return false;
  }
}

class GithubReleaseInfo {
  const GithubReleaseInfo({
    required this.tagName,
    required this.title,
    required this.body,
    required this.htmlUrl,
    this.publishedAt,
    this.apkDownloadUrl,
    this.apkFileName,
    this.apkSizeBytes,
    this.windowsDownloadUrl,
    this.windowsFileName,
    this.windowsSizeBytes,
  });

  final String tagName;
  final String title;
  final String body;
  final String htmlUrl;
  final DateTime? publishedAt;
  final String? apkDownloadUrl;
  final String? apkFileName;
  final int? apkSizeBytes;
  final String? windowsDownloadUrl;
  final String? windowsFileName;
  final int? windowsSizeBytes;

  String get normalizedVersion =>
      tagName.trim().replaceFirst(RegExp(r'^[vV]'), '');

  bool isVersionIgnored(String ignoredVersion) {
    final cleanIgnored =
        ignoredVersion.trim().replaceFirst(RegExp(r'^[vV]'), '');
    if (cleanIgnored.isEmpty || normalizedVersion.isEmpty) return false;
    return cleanIgnored == normalizedVersion;
  }

  String get preferredDownloadUrlForCurrentPlatform {
    if (Platform.isWindows) return windowsDownloadUrl ?? htmlUrl;
    if (Platform.isAndroid) return apkDownloadUrl ?? htmlUrl;
    return htmlUrl;
  }

  String? get preferredAssetNameForCurrentPlatform {
    if (Platform.isWindows) return windowsFileName ?? apkFileName;
    if (Platform.isAndroid) return apkFileName ?? windowsFileName;
    return null;
  }

  int? get preferredAssetSizeForCurrentPlatform {
    if (Platform.isWindows) return windowsSizeBytes ?? apkSizeBytes;
    if (Platform.isAndroid) return apkSizeBytes ?? windowsSizeBytes;
    return null;
  }

  factory GithubReleaseInfo.fromJson(Map<String, dynamic> json) {
    final tagName = (json['tag_name'] ?? '').toString().trim();
    final rawName = (json['name'] ?? '').toString().trim();
    final body = (json['body'] ?? '').toString().trim();
    final htmlUrl = (json['html_url'] ?? kGithubReleasesPageUrl).toString().trim();
    final publishedRaw = (json['published_at'] ?? '').toString().trim();

    String? apkUrl;
    String? apkName;
    int? apkSize;
    String? winUrl;
    String? winName;
    int? winSize;
    final assets = json['assets'];
    if (assets is List) {
      for (final rawAsset in assets) {
        if (rawAsset is! Map) continue;
        final name = (rawAsset['name'] ?? '').toString().trim();
        final lower = name.toLowerCase();
        final url = (rawAsset['browser_download_url'] ?? '').toString().trim();
        if (url.isEmpty) continue;
        final rawSize = rawAsset['size'];
        final parsedSize = rawSize is int ? rawSize : int.tryParse('$rawSize');

        if (apkUrl == null && lower.endsWith('.apk')) {
          apkName = name;
          apkUrl = url;
          apkSize = parsedSize;
        } else if (winUrl == null &&
            (lower.endsWith('.exe') ||
                lower.endsWith('.msix') ||
                (lower.endsWith('.zip') &&
                    (lower.contains('windows') || lower.contains('win'))))) {
          winName = name;
          winUrl = url;
          winSize = parsedSize;
        }
      }
    }

    return GithubReleaseInfo(
      tagName: tagName,
      title: rawName.isNotEmpty ? rawName : tagName,
      body: body,
      htmlUrl: htmlUrl.isNotEmpty ? htmlUrl : kGithubReleasesPageUrl,
      publishedAt: publishedRaw.isNotEmpty ? DateTime.tryParse(publishedRaw) : null,
      apkDownloadUrl: apkUrl,
      apkFileName: apkName,
      apkSizeBytes: apkSize,
      windowsDownloadUrl: winUrl,
      windowsFileName: winName,
      windowsSizeBytes: winSize,
    );
  }
}

enum UpdateCheckStatus {
  upToDate,
  updateAvailable,
  noRelease,
  error,
}

class UpdateCheckResult {
  const UpdateCheckResult._({
    required this.status,
    required this.currentVersion,
    this.release,
    this.errorMessage,
  });

  const UpdateCheckResult.upToDate({
    required String currentVersion,
    required GithubReleaseInfo release,
  }) : this._(
         status: UpdateCheckStatus.upToDate,
         currentVersion: currentVersion,
         release: release,
       );

  const UpdateCheckResult.updateAvailable({
    required String currentVersion,
    required GithubReleaseInfo release,
  }) : this._(
         status: UpdateCheckStatus.updateAvailable,
         currentVersion: currentVersion,
         release: release,
       );

  const UpdateCheckResult.noRelease({required String currentVersion})
    : this._(status: UpdateCheckStatus.noRelease, currentVersion: currentVersion);

  const UpdateCheckResult.error({
    required String currentVersion,
    required String errorMessage,
  }) : this._(
         status: UpdateCheckStatus.error,
         currentVersion: currentVersion,
         errorMessage: errorMessage,
       );

  final UpdateCheckStatus status;
  final String currentVersion;
  final GithubReleaseInfo? release;
  final String? errorMessage;
}

class GithubReleaseChecker {
  GithubReleaseChecker(
    this._dio, {
    this.currentVersion = kAppVersion,
  });

  final Dio _dio;
  final String currentVersion;

  Future<UpdateCheckResult> checkLatestRelease() async {
    try {
      final resp = await _dio.get<dynamic>(
        kGithubLatestReleaseApiUrl,
        options: Options(
          headers: const {
            'Accept': 'application/vnd.github+json',
            'X-GitHub-Api-Version': '2022-11-28',
          },
        ),
      );
      final code = resp.statusCode ?? 0;
      if (code == 404) {
        return UpdateCheckResult.noRelease(currentVersion: currentVersion);
      }
      if (code < 200 || code >= 300) {
        final msg = _extractApiMessage(resp.data);
        return UpdateCheckResult.error(
          currentVersion: currentVersion,
          errorMessage: msg.isNotEmpty ? 'HTTP $code：$msg' : 'GitHub 返回 HTTP $code',
        );
      }

      if (resp.data is! Map) {
        return UpdateCheckResult.error(
          currentVersion: currentVersion,
          errorMessage: 'Release 响应格式无效',
        );
      }

      final release = GithubReleaseInfo.fromJson(
        Map<String, dynamic>.from(resp.data as Map),
      );
      if (release.tagName.isEmpty) {
        return UpdateCheckResult.noRelease(currentVersion: currentVersion);
      }

      final localSemver = AppSemanticVersion.tryParse(currentVersion);
      final remoteSemver = AppSemanticVersion.tryParse(release.tagName);
      final hasUpdate = (localSemver != null && remoteSemver != null)
          ? AppSemanticVersion.isRemoteNewer(
              current: localSemver,
              remote: remoteSemver,
            )
          : release.tagName.replaceFirst(RegExp(r'^[vV]'), '') !=
                currentVersion.split('+').first;

      if (hasUpdate) {
        return UpdateCheckResult.updateAvailable(
          currentVersion: currentVersion,
          release: release,
        );
      }
      return UpdateCheckResult.upToDate(
        currentVersion: currentVersion,
        release: release,
      );
    } on DioException catch (e) {
      if (e.response?.statusCode == 404) {
        return UpdateCheckResult.noRelease(currentVersion: currentVersion);
      }
      return UpdateCheckResult.error(
        currentVersion: currentVersion,
        errorMessage: e.message ?? '网络请求失败，请检查代理或网络连接',
      );
    } catch (e) {
      return UpdateCheckResult.error(
        currentVersion: currentVersion,
        errorMessage: e.toString(),
      );
    }
  }

  static String _extractApiMessage(dynamic data) {
    if (data is Map && data['message'] != null) {
      return data['message'].toString().trim();
    }
    return '';
  }
}
