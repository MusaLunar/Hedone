import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import 'core/app_dependencies.dart';
import 'core/theme/hedone_theme.dart';
import 'core/theme/md3_tokens.dart';
import 'core/update/github_release_checker.dart';
import 'ui/prism/aura_components.dart';
import 'ui/prism/prism_theme_cross_fade.dart';
import 'ui/shell/adaptive_shell.dart';
import 'ui/widgets/app_lock_gate.dart';

/// Enables pointer dragging across touch, mouse, trackpad, and stylus devices.
class HedoneScrollBehavior extends MaterialScrollBehavior {
  const HedoneScrollBehavior();

  @override
  Set<PointerDeviceKind> get dragDevices => const {
    PointerDeviceKind.touch,
    PointerDeviceKind.mouse,
    PointerDeviceKind.trackpad,
    PointerDeviceKind.stylus,
    PointerDeviceKind.invertedStylus,
  };
}

class HedoneApp extends StatefulWidget {
  const HedoneApp({
    super.key,
    required this.deps,
    this.enableAutoUpdateCheck,
    this.updateCheckerOverride,
    this.onOpenUpdateUrl,
  });

  final AppDependencies deps;
  final bool? enableAutoUpdateCheck;
  final Future<UpdateCheckResult> Function()? updateCheckerOverride;
  final Future<void> Function(String url)? onOpenUpdateUrl;

  @override
  State<HedoneApp> createState() => _HedoneAppState();
}

class _HedoneAppState extends State<HedoneApp> {
  int? _cachedSeedValue;
  bool? _cachedAmoledBlack;
  double? _cachedContrastLevel;
  late ThemeData _lightTheme;
  late ThemeData _darkTheme;
  late final Listenable _themeListenable = Listenable.merge([
    widget.deps.store,
    widget.deps.dynamicTheme,
  ]);

  Color _effectiveSeedColor() {
    final store = widget.deps.store;
    final dynamicSeed = widget.deps.dynamicTheme.seedColor;
    if (store.useDynamicColor && dynamicSeed != null) {
      return dynamicSeed;
    }
    return HedoneTheme.seedColorFromId(store.themeSeedId);
  }

  void _ensureThemes() {
    final store = widget.deps.store;
    final seed = _effectiveSeedColor();
    final seedValue = seed.toARGB32();
    if (_cachedSeedValue == seedValue &&
        _cachedAmoledBlack == store.amoledBlack &&
        _cachedContrastLevel == store.contrastLevel) {
      return;
    }
    _cachedSeedValue = seedValue;
    _cachedAmoledBlack = store.amoledBlack;
    _cachedContrastLevel = store.contrastLevel;
    _lightTheme = HedoneTheme.buildTheme(
      brightness: Brightness.light,
      seedColor: seed,
      contrastLevel: store.contrastLevel,
    );
    _darkTheme = HedoneTheme.buildTheme(
      brightness: Brightness.dark,
      seedColor: seed,
      amoledBlack: store.amoledBlack,
      contrastLevel: store.contrastLevel,
    );
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.deps.store;
    return ListenableBuilder(
      listenable: _themeListenable,
      builder: (context, _) {
        _ensureThemes();
        final themeKey = (
          store.themeMode,
          _cachedSeedValue,
          store.amoledBlack,
          store.contrastLevel,
        );
        return MaterialApp(
          title: 'Hedone',
          debugShowCheckedModeBanner: false,
          scrollBehavior: const HedoneScrollBehavior(),
          themeMode: store.themeMode,
          themeAnimationDuration: Duration.zero,
          theme: _lightTheme,
          darkTheme: _darkTheme,
          builder: (context, child) {
            return PrismThemeCrossFade(
              duration: MD3Duration.medium1,
              themeKey: themeKey,
              child: AppLockGate(
                deps: widget.deps,
                child: child ?? const SizedBox.shrink(),
              ),
            );
          },
          home: GlassBudgetScope(
            maxNestedDepth: 1,
            child: AdaptiveShell(
              deps: widget.deps,
              enableAutoUpdateCheck: widget.enableAutoUpdateCheck,
              updateCheckerOverride: widget.updateCheckerOverride,
              onOpenUpdateUrl: widget.onOpenUpdateUrl,
            ),
          ),
        );
      },
    );
  }
}
