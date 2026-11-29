import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../data/bika/bika_api_service.dart';
import '../../domain/models/comic_item.dart';
import '../../domain/models/comic_source.dart';
import '../../domain/models/reader_models.dart';
import '../../ui/widgets/jm_descrambled_image.dart';
import '../app_dependencies.dart';

class SavedImageResult {
  const SavedImageResult({
    required this.success,
    this.savedPath,
    this.displayLocation,
    this.errorMessage,
  });

  final bool success;
  final String? savedPath;
  final String? displayLocation;
  final String? errorMessage;
}

/// Saves original/descrambled reader page images to the OS gallery (Android MediaStore)
/// or Pictures/Hedone folder (Windows/Desktop).
class ImageSaverService {
  ImageSaverService({
    Future<SavedImageResult> Function(Uint8List bytes, String fileName)?
    saveOverride,
  }) : _saveOverride = saveOverride;

  static const MethodChannel _channel = MethodChannel('hedone/media_saver');

  final Future<SavedImageResult> Function(Uint8List bytes, String fileName)?
  _saveOverride;

  static String detectImageExtension(Uint8List bytes) {
    if (bytes.length >= 8 &&
        bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4E &&
        bytes[3] == 0x47) {
      return '.png';
    }
    if (bytes.length >= 12 &&
        bytes[0] == 0x52 &&
        bytes[1] == 0x49 &&
        bytes[2] == 0x46 &&
        bytes[3] == 0x46 &&
        bytes[8] == 0x57 &&
        bytes[9] == 0x45 &&
        bytes[10] == 0x42 &&
        bytes[11] == 0x50) {
      return '.webp';
    }
    if (bytes.length >= 6 &&
        bytes[0] == 0x47 &&
        bytes[1] == 0x49 &&
        bytes[2] == 0x46 &&
        bytes[3] == 0x38) {
      return '.gif';
    }
    if (bytes.length >= 2 && bytes[0] == 0x42 && bytes[1] == 0x4D) {
      return '.bmp';
    }
    return '.jpg';
  }

  static String mimeTypeForExtension(String ext) => switch (ext.toLowerCase()) {
    '.png' => 'image/png',
    '.webp' => 'image/webp',
    '.gif' => 'image/gif',
    '.bmp' => 'image/bmp',
    _ => 'image/jpeg',
  };

  static String sanitizeFileName(String raw) {
    final cleaned = raw.trim().replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
    return cleaned.isEmpty ? 'hedone_image' : cleaned;
  }

  Future<SavedImageResult> saveImageBytes({
    required Uint8List bytes,
    required String baseFileName,
  }) async {
    if (bytes.isEmpty) {
      return const SavedImageResult(
        success: false,
        errorMessage: '图片数据为空，无法保存',
      );
    }

    final ext = detectImageExtension(bytes);
    final sanitized = sanitizeFileName(baseFileName);
    final withoutExt = sanitized.replaceFirst(
      RegExp(r'\.(png|jpe?g|webp|gif|bmp)$', caseSensitive: false),
      '',
    );
    final fileName =
        '${withoutExt.isEmpty ? 'hedone_image' : withoutExt}_${DateTime.now().millisecondsSinceEpoch}$ext';

    final override = _saveOverride;
    if (override != null) {
      return override(bytes, fileName);
    }

    if (Platform.isAndroid) {
      try {
        final raw = await _channel.invokeMapMethod<String, dynamic>(
          'saveImageToGallery',
          {
            'bytes': bytes,
            'fileName': fileName,
            'mimeType': mimeTypeForExtension(ext),
          },
        );
        if (raw == null) {
          return const SavedImageResult(
            success: false,
            errorMessage: '系统相册未返回保存结果',
          );
        }
        return SavedImageResult(
          success: raw['success'] == true,
          savedPath: raw['savedPath']?.toString(),
          displayLocation: raw['displayLocation']?.toString(),
          errorMessage: raw['errorMessage']?.toString(),
        );
      } on MissingPluginException {
        return const SavedImageResult(
          success: false,
          errorMessage: '未找到相册保存通道',
        );
      } on PlatformException catch (e) {
        return SavedImageResult(
          success: false,
          errorMessage: e.message ?? '保存相册失败',
        );
      }
    }

    try {
      final dir = await _resolveDesktopSaveDir();
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      final file = File(p.join(dir.path, fileName));
      await file.writeAsBytes(bytes, flush: true);
      return SavedImageResult(
        success: true,
        savedPath: file.path,
        displayLocation: file.path,
      );
    } catch (e) {
      return SavedImageResult(
        success: false,
        errorMessage: e.toString(),
      );
    }
  }

  Future<Directory> _resolveDesktopSaveDir() async {
    if (Platform.isWindows) {
      final userProfile = Platform.environment['USERPROFILE'];
      if (userProfile != null && userProfile.trim().isNotEmpty) {
        return Directory(p.join(userProfile.trim(), 'Pictures', 'Hedone'));
      }
    }
    final docs = await getApplicationDocumentsDirectory();
    return Directory(p.join(docs.path, 'Hedone', 'SavedImages'));
  }

  Future<Uint8List?> resolveReaderPageBytes({
    required AppDependencies deps,
    required ComicSummary summary,
    required ComicPageData page,
    required Future<ComicPageData?> Function() ensureEhResolved,
  }) async {
    final localPath = page.localFilePath;
    if (localPath != null && localPath.isNotEmpty) {
      try {
        final fileBytes = await File(localPath).readAsBytes();
        if (fileBytes.isNotEmpty) return fileBytes;
      } on FileSystemException {
        // Fall through to memory cache / network fallback.
      }
    }

    switch (summary.source) {
      case ComicSource.jmcomic:
        final url = page.imageUrl ?? '';
        if (url.isEmpty) return null;
        final cached = getCachedHedoneImageBytes(
          jmImageCacheKey(page.chapterId, page.scrambleId, url),
        );
        if (cached != null) return cached;
        return prefetchJmDescrambledImage(
          chapterId: page.chapterId,
          imageUrl: url,
          scrambleId: page.scrambleId,
          httpClient: deps.httpClient,
        );

      case ComicSource.bika:
        final url = page.imageUrl ?? '';
        if (url.isEmpty) return null;
        final cached = getCachedHedoneImageBytes(url);
        if (cached != null) return cached;
        return prefetchHedoneImage(
          url: url,
          httpClient: deps.httpClient,
          headers: BikaApiService.buildImageHeaders(),
        );

      case ComicSource.ehentai:
        var resolvedPage = page;
        if (resolvedPage.imageUrl == null || resolvedPage.imageUrl!.isEmpty) {
          final updated = await ensureEhResolved();
          if (updated == null) return null;
          resolvedPage = updated;
        }
        final url = resolvedPage.imageUrl ?? '';
        if (url.isEmpty) return null;
        final cached = getCachedHedoneImageBytes(url);
        if (cached != null) return cached;
        return prefetchHedoneImage(
          url: url,
          httpClient: deps.httpClient,
          headers: deps.ehApi.buildImageHeaders(
            url,
            useExHentai: deps.ehRepo.isExHentai,
            referer: resolvedPage.ehPageUrl,
          ),
        );
    }
  }
}
