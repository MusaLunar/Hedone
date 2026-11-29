import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class BiometricAuthResult {
  const BiometricAuthResult({
    required this.authenticated,
    this.errorCode,
    this.errorMessage,
  });

  final bool authenticated;
  final String? errorCode;
  final String? errorMessage;
}

/// Bridges Android `BiometricPrompt` and Windows Hello via `hedone/app_lock`.
class AppLockService {
  AppLockService({
    Future<bool> Function()? canAuthenticateOverride,
    Future<BiometricAuthResult> Function(String reason)? authenticateOverride,
  }) : _canAuthenticateOverride = canAuthenticateOverride,
       _authenticateOverride = authenticateOverride;

  static const MethodChannel _channel = MethodChannel('hedone/app_lock');

  final Future<bool> Function()? _canAuthenticateOverride;
  final Future<BiometricAuthResult> Function(String reason)?
  _authenticateOverride;

  Future<bool> canUseBiometrics() async {
    final override = _canAuthenticateOverride;
    if (override != null) {
      return override();
    }
    try {
      final supported = await _channel.invokeMethod<bool>('canAuthenticate');
      return supported == true;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  Future<BiometricAuthResult> authenticate({
    String title = '解锁 Hedone',
    String subtitle = '请验证指纹或系统生物识别以继续',
    String cancelText = '使用密码',
  }) async {
    final override = _authenticateOverride;
    if (override != null) {
      return override(subtitle);
    }
    try {
      final raw = await _channel.invokeMapMethod<String, dynamic>(
        'authenticate',
        {
          'title': title,
          'subtitle': subtitle,
          'cancelText': cancelText,
        },
      );
      if (raw == null) {
        return const BiometricAuthResult(
          authenticated: false,
          errorCode: 'empty_response',
          errorMessage: '未收到生物识别结果',
        );
      }
      final code = raw['errorCode']?.toString();
      final msg = raw['errorMessage']?.toString();
      return BiometricAuthResult(
        authenticated: raw['authenticated'] == true,
        errorCode: code,
        errorMessage: (msg != null && msg.isNotEmpty) ? msg : _mapErrorCode(code),
      );
    } on MissingPluginException {
      return const BiometricAuthResult(
        authenticated: false,
        errorCode: 'unsupported',
        errorMessage: '当前环境不支持系统生物识别',
      );
    } on PlatformException catch (e) {
      return BiometricAuthResult(
        authenticated: false,
        errorCode: e.code,
        errorMessage: e.message ?? '生物识别调用失败',
      );
    }
  }

  static String? _mapErrorCode(String? code) => switch (code) {
    null => null,
    'cancelled' => '已取消生物识别验证',
    'device_not_present' => '当前设备未检测到可用的生物识别硬件',
    'not_configured' => '尚未在系统设置中配置指纹、人脸或 PIN',
    'disabled' => '系统策略已禁用生物识别验证',
    'busy' => '生物识别设备正忙，请稍后重试',
    'retries_exhausted' => '生物识别尝试次数过多，请改用密码解锁',
    'unsupported' => '当前系统未开启或不支持生物识别',
    _ => '生物识别验证未通过',
  };
}

/// Coordinates lock/unlock state across app lifecycle and AppLockGate.
class AppLockController extends ChangeNotifier {
  AppLockController({bool initialLocked = false}) : _isLocked = initialLocked;

  bool _isLocked;
  bool _isAuthenticatingBiometric = false;
  int _lastBiometricFinishedMs = 0;

  bool get isLocked => _isLocked;
  bool get isAuthenticatingBiometric => _isAuthenticatingBiometric;

  bool get recentlyAuthenticatedBiometric =>
      DateTime.now().millisecondsSinceEpoch - _lastBiometricFinishedMs < 500;

  void resetBiometricCooldown() {
    _lastBiometricFinishedMs = 0;
  }

  void lock() {
    if (_isLocked) return;
    _isLocked = true;
    notifyListeners();
  }

  void unlock() {
    if (!_isLocked) return;
    _isLocked = false;
    notifyListeners();
  }

  void setAuthenticatingBiometric(bool active) {
    _isAuthenticatingBiometric = active;
    if (!active) {
      _lastBiometricFinishedMs = DateTime.now().millisecondsSinceEpoch;
    }
  }
}
