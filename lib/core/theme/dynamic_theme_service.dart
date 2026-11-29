import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Reads the OS Material You / system accent color via `hedone/system_theme`.
class DynamicThemeService extends ChangeNotifier {
  static const MethodChannel _channel = MethodChannel('hedone/system_theme');

  bool _supported = false;
  Color? _seedColor;
  bool _handlerRegistered = false;

  bool get isSupported => _supported;
  Color? get seedColor => _seedColor;

  Future<void> init({bool skipPlatformChannel = false}) async {
    if (skipPlatformChannel) return;
    if (!_handlerRegistered) {
      _channel.setMethodCallHandler(_handleMethodCall);
      _handlerRegistered = true;
    }
    await refresh();
  }

  Future<dynamic> _handleMethodCall(MethodCall call) async {
    if (call.method == 'onAccentColorChanged') {
      final raw = call.arguments;
      int? colorInt;
      if (raw is int) {
        colorInt = raw;
      } else if (raw is Map && raw['seedColor'] is int) {
        colorInt = raw['seedColor'] as int;
      }
      if (colorInt != null) {
        _supported = true;
        _seedColor = Color(colorInt);
        notifyListeners();
      }
    }
    return null;
  }

  Future<void> refresh() async {
    try {
      final raw = await _channel.invokeMapMethod<String, dynamic>(
        'getSystemAccentColor',
      );
      if (raw == null) return;
      final supported = raw['supported'] == true;
      final seedInt = raw['seedColor'];
      _supported = supported;
      _seedColor = seedInt is int ? Color(seedInt) : null;
      notifyListeners();
    } on MissingPluginException {
      _supported = false;
      _seedColor = null;
    } on PlatformException {
      _supported = false;
      _seedColor = null;
    }
  }

  @visibleForTesting
  void setTestState({required bool supported, Color? seedColor}) {
    _supported = supported;
    _seedColor = seedColor;
    notifyListeners();
  }
}
