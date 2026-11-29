import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/app_dependencies.dart';
import '../../core/theme/md3_tokens.dart';

/// Covers the entire navigator above routes when [AppLockController.isLocked]
/// is active, supporting PIN entry, hardware keyboard input, biometrics, and
/// lifecycle auto-locking with a biometric re-lock guard.
class AppLockGate extends StatefulWidget {
  const AppLockGate({
    super.key,
    required this.deps,
    required this.child,
  });

  final AppDependencies deps;
  final Widget child;

  @override
  State<AppLockGate> createState() => _AppLockGateState();
}

class _AppLockGateState extends State<AppLockGate>
    with WidgetsBindingObserver {
  final FocusNode _focusNode = FocusNode();
  String _enteredPin = '';
  String? _errorText;
  int? _backgroundedAtMs;
  bool _biometricsSupported = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.deps.appLockController.addListener(_onControllerChanged);
    widget.deps.store.addListener(_onStoreChanged);
    _checkBiometricsAndMaybePrompt(initialLaunch: true);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.deps.appLockController.removeListener(_onControllerChanged);
    widget.deps.store.removeListener(_onStoreChanged);
    _focusNode.dispose();
    super.dispose();
  }

  void _onControllerChanged() {
    if (!mounted) return;
    if (!widget.deps.appLockController.isLocked) {
      _enteredPin = '';
      _errorText = null;
    } else {
      _focusNode.requestFocus();
    }
    setState(() {});
  }

  void _onStoreChanged() {
    if (!mounted) return;
    if (!widget.deps.store.appLockEnabled &&
        widget.deps.appLockController.isLocked) {
      widget.deps.appLockController.unlock();
    }
    setState(() {});
  }

  Future<void> _checkBiometricsAndMaybePrompt({
    bool initialLaunch = false,
  }) async {
    final supported = await widget.deps.appLock.canUseBiometrics();
    if (!mounted) return;
    setState(() {
      _biometricsSupported = supported;
    });
    if (initialLaunch &&
        widget.deps.appLockController.isLocked &&
        widget.deps.store.appLockUseBiometrics &&
        supported) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && widget.deps.appLockController.isLocked) {
          _triggerBiometrics();
        }
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final controller = widget.deps.appLockController;
    final store = widget.deps.store;

    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      if (!controller.isAuthenticatingBiometric &&
          !controller.isLocked &&
          store.appLockEnabled &&
          store.hasAppLockPin) {
        _backgroundedAtMs ??= DateTime.now().millisecondsSinceEpoch;
      }
      return;
    }

    if (state == AppLifecycleState.resumed) {
      final bgAt = _backgroundedAtMs;
      _backgroundedAtMs = null;
      if (bgAt == null) return;
      if (!store.appLockEnabled ||
          !store.hasAppLockPin ||
          controller.isLocked ||
          controller.isAuthenticatingBiometric ||
          controller.recentlyAuthenticatedBiometric) {
        return;
      }
      final elapsedMs = DateTime.now().millisecondsSinceEpoch - bgAt;
      if (elapsedMs >= store.appLockTimeoutSeconds * 1000) {
        controller.lock();
        if (store.appLockUseBiometrics && _biometricsSupported) {
          _triggerBiometrics();
        }
      }
    }
  }

  Future<void> _triggerBiometrics() async {
    final controller = widget.deps.appLockController;
    if (controller.isAuthenticatingBiometric || !controller.isLocked) return;

    controller.setAuthenticatingBiometric(true);
    try {
      final res = await widget.deps.appLock.authenticate();
      if (!mounted) return;
      if (res.authenticated) {
        controller.unlock();
      } else if (res.errorMessage != null &&
          res.errorMessage!.isNotEmpty &&
          res.errorCode != 'cancelled') {
        setState(() {
          _errorText = res.errorMessage;
        });
      }
    } finally {
      controller.setAuthenticatingBiometric(false);
    }
  }

  void _appendDigit(int digit) {
    if (_enteredPin.length >= 8) return;
    setState(() {
      _errorText = null;
      _enteredPin = '$_enteredPin$digit';
    });
    if (widget.deps.store.verifyAppLockPin(_enteredPin)) {
      widget.deps.appLockController.resetBiometricCooldown();
      widget.deps.appLockController.unlock();
    }
  }

  void _backspace() {
    if (_enteredPin.isEmpty) return;
    setState(() {
      _errorText = null;
      _enteredPin = _enteredPin.substring(0, _enteredPin.length - 1);
    });
  }

  void _submitPin() {
    if (_enteredPin.isEmpty) return;
    if (widget.deps.store.verifyAppLockPin(_enteredPin)) {
      widget.deps.appLockController.resetBiometricCooldown();
      widget.deps.appLockController.unlock();
    } else {
      setState(() {
        _errorText = '密码不正确，请重试';
        _enteredPin = '';
      });
    }
  }

  KeyEventResult _handleKeyEvent(FocusNode _, KeyEvent event) {
    if (!widget.deps.appLockController.isLocked || event is! KeyDownEvent) {
      return KeyEventResult.ignored;
    }
    final char = event.character;
    if (char != null && char.length == 1) {
      final code = char.codeUnitAt(0);
      if (code >= 48 && code <= 57) {
        _appendDigit(code - 48);
        return KeyEventResult.handled;
      }
    }
    if (event.logicalKey == LogicalKeyboardKey.backspace) {
      _backspace();
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.enter ||
        event.logicalKey == LogicalKeyboardKey.numpadEnter) {
      _submitPin();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final isLocked = widget.deps.appLockController.isLocked;
    final showBioButton =
        widget.deps.store.appLockUseBiometrics && _biometricsSupported;
    final cs = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Stack(
      fit: StackFit.expand,
      children: [
        ExcludeSemantics(
          excluding: isLocked,
          child: IgnorePointer(
            ignoring: isLocked,
            child: widget.child,
          ),
        ),
        if (isLocked)
          Focus(
            key: const Key('app_lock_overlay'),
            focusNode: _focusNode,
            autofocus: true,
            onKeyEvent: _handleKeyEvent,
            child: Material(
              color: cs.surface,
              child: SafeArea(
                child: Center(
                  child: SingleChildScrollView(
                    padding: const EdgeInsetsDirectional.all(MD3Spacing.space300),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 340),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(
                              MD3Radius.largeIncreased,
                            ),
                            child: Image.asset(
                              'assets/images/logo.png',
                              width: 64,
                              height: 64,
                            ),
                          ),
                          const SizedBox(height: MD3Spacing.space150),
                          Text(
                            'Hedone 已锁定',
                            style: Md3Typography.emphasized(
                              textTheme.titleLarge,
                            ),
                          ),
                          const SizedBox(height: MD3Spacing.space50),
                          Text(
                            '请输入解锁密码${showBioButton ? '或使用指纹解锁' : ''}',
                            style: textTheme.bodySmall?.copyWith(
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: MD3Spacing.space250),
                          _PinDotsIndicator(length: _enteredPin.length),
                          if (_errorText != null) ...[
                            const SizedBox(height: MD3Spacing.space100),
                            Text(
                              _errorText!,
                              style: textTheme.bodySmall?.copyWith(
                                color: cs.error,
                              ),
                              textAlign: TextAlign.center,
                            ),
                          ],
                          const SizedBox(height: MD3Spacing.space250),
                          _NumericKeypad(
                            showBiometricButton: showBioButton,
                            onDigit: _appendDigit,
                            onBackspace: _backspace,
                            onBiometric: _triggerBiometrics,
                            onClear: () => setState(() {
                              _enteredPin = '';
                              _errorText = null;
                            }),
                          ),
                          const SizedBox(height: MD3Spacing.space150),
                          FilledButton(
                            key: const Key('app_lock_submit_button'),
                            onPressed:
                                _enteredPin.length >= 4 ? _submitPin : null,
                            child: const Text('确认解锁'),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _PinDotsIndicator extends StatelessWidget {
  const _PinDotsIndicator({required this.length});

  final int length;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final slotCount = length > 6 ? length : 6;
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        for (var i = 0; i < slotCount; i++) ...[
          Container(
            width: 14,
            height: 14,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: i < length ? cs.primary : cs.surfaceContainerHighest,
              border: Border.all(
                color: i < length ? cs.primary : cs.outlineVariant,
              ),
            ),
          ),
          if (i < slotCount - 1) const SizedBox(width: MD3Spacing.space125),
        ],
      ],
    );
  }
}

class _NumericKeypad extends StatelessWidget {
  const _NumericKeypad({
    required this.showBiometricButton,
    required this.onDigit,
    required this.onBackspace,
    required this.onBiometric,
    required this.onClear,
  });

  final bool showBiometricButton;
  final ValueChanged<int> onDigit;
  final VoidCallback onBackspace;
  final VoidCallback onBiometric;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final rows = [
      [1, 2, 3],
      [4, 5, 6],
      [7, 8, 9],
    ];

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final row in rows) ...[
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              for (final digit in row) _KeypadDigitButton(
                digit: digit,
                onTap: () => onDigit(digit),
              ),
            ],
          ),
          const SizedBox(height: MD3Spacing.space125),
        ],
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            if (showBiometricButton)
              _KeypadActionButton(
                key: const Key('app_lock_biometric_button'),
                tooltip: '指纹 / 生物识别解锁',
                icon: Icons.fingerprint_rounded,
                onTap: onBiometric,
              )
            else
              _KeypadActionButton(
                key: const Key('app_lock_clear_button'),
                tooltip: '清空',
                icon: Icons.clear_all_rounded,
                onTap: onClear,
              ),
            _KeypadDigitButton(
              digit: 0,
              onTap: () => onDigit(0),
            ),
            _KeypadActionButton(
              key: const Key('app_lock_backspace'),
              tooltip: '退格',
              icon: Icons.backspace_outlined,
              onTap: onBackspace,
            ),
          ],
        ),
      ],
    );
  }
}

class _KeypadDigitButton extends StatelessWidget {
  const _KeypadDigitButton({
    required this.digit,
    required this.onTap,
  });

  final int digit;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return Material(
      color: cs.surfaceContainerHigh,
      shape: const CircleBorder(),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: Key('app_lock_digit_$digit'),
        onTap: onTap,
        customBorder: const CircleBorder(),
        child: SizedBox(
          width: 64,
          height: 64,
          child: Center(
            child: Text(
              '$digit',
              style: Md3Typography.emphasized(textTheme.headlineSmall)?.tabular,
            ),
          ),
        ),
      ),
    );
  }
}

class _KeypadActionButton extends StatelessWidget {
  const _KeypadActionButton({
    super.key,
    required this.tooltip,
    required this.icon,
    required this.onTap,
  });

  final String tooltip;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Semantics(
      label: tooltip,
      button: true,
      child: Material(
        color: Colors.transparent,
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          customBorder: const CircleBorder(),
          child: SizedBox(
            width: 64,
            height: 64,
            child: Center(
              child: Icon(icon, color: cs.onSurfaceVariant, size: 26),
            ),
          ),
        ),
      ),
    );
  }
}
