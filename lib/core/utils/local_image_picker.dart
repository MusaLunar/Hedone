import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Selected local image payload returned by [LocalImagePicker].
class PickedLocalImage {
  const PickedLocalImage({
    required this.bytes,
    required this.fileName,
    this.filePath,
  });

  final Uint8List bytes;
  final String fileName;
  final String? filePath;
}

/// Zero-dependency native image picker backed by `hedone/image_picker` MethodChannel
/// (Win32 `GetOpenFileNameW` on Windows, `ACTION_OPEN_DOCUMENT` on Android).
class LocalImagePicker {
  static const MethodChannel _channel = MethodChannel('hedone/image_picker');

  @visibleForTesting
  static Future<PickedLocalImage?> Function()? pickImageOverride;

  static Future<PickedLocalImage?> pickImage() async {
    final override = pickImageOverride;
    if (override != null) {
      return override();
    }

    try {
      final result = await _channel.invokeMapMethod<String, dynamic>(
        'pickImage',
      );
      if (result == null) return null;
      final path = result['path']?.toString().trim() ?? '';
      if (path.isEmpty) return null;
      final file = File(path);
      if (!await file.exists()) return null;
      final bytes = await file.readAsBytes();
      if (bytes.isEmpty) return null;
      final rawName = result['name']?.toString().trim() ?? '';
      final fileName = rawName.isNotEmpty
          ? rawName
          : file.uri.pathSegments.lastWhere(
              (s) => s.isNotEmpty,
              orElse: () => 'picked_image.jpg',
            );
      return PickedLocalImage(
        bytes: bytes,
        fileName: fileName,
        filePath: file.path,
      );
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }
}
