import 'package:flutter/services.dart';

/// Intercepts Android hardware volume keys via `hedone/volume_keys` while reading.
class VolumeKeyController {
  static const MethodChannel _channel = MethodChannel('hedone/volume_keys');

  void Function(bool isVolumeUp)? _onVolumeKey;
  bool _enabled = false;

  Future<void> setEnabled(
    bool enabled, {
    void Function(bool isVolumeUp)? onVolumeKey,
  }) async {
    _onVolumeKey = enabled ? onVolumeKey : null;
    if (enabled) {
      _channel.setMethodCallHandler(_handleMethodCall);
    } else {
      _channel.setMethodCallHandler(null);
    }
    if (_enabled == enabled) return;
    _enabled = enabled;
    try {
      await _channel.invokeMethod<void>('setInterceptEnabled', enabled);
    } on MissingPluginException {
      // Non-Android / unit tests ignore silently.
    } on PlatformException {
      // Ignore transient platform channel errors.
    }
  }

  Future<dynamic> _handleMethodCall(MethodCall call) async {
    if (call.method == 'onVolumeKey') {
      final arg = call.arguments?.toString();
      if (arg == 'up') {
        _onVolumeKey?.call(true);
      } else if (arg == 'down') {
        _onVolumeKey?.call(false);
      }
    }
    return null;
  }

  Future<void> dispose() async {
    _onVolumeKey = null;
    _channel.setMethodCallHandler(null);
    if (!_enabled) return;
    _enabled = false;
    try {
      await _channel.invokeMethod<void>('setInterceptEnabled', false);
    } on MissingPluginException {
      // Non-Android / unit tests ignore silently.
    } on PlatformException {
      // Ignore transient platform channel errors.
    }
  }
}
