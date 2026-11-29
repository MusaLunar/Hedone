import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hedone/app.dart';
import 'package:hedone/core/app_dependencies.dart';
import 'package:hedone/core/security/app_lock_service.dart';
import 'package:hedone/core/theme/hedone_theme.dart';
import 'package:hedone/core/update/github_release_checker.dart';
import 'package:hedone/domain/models/comic_item.dart';
import 'package:hedone/domain/models/comic_source.dart';
import 'package:hedone/domain/models/download_task.dart';
import 'package:hedone/domain/models/reader_models.dart';
import 'package:hedone/ui/features/explore/explore_view_model.dart';
import 'package:hedone/ui/features/library/library_screen.dart';
import 'package:hedone/ui/features/reader/comic_reader_screen.dart';
import 'package:hedone/ui/prism/prism_navigation_dock.dart';
import 'package:hedone/ui/widgets/desktop_horizontal_rail.dart';

/// Minimal valid 1x1 transparent PNG bytes.
final List<int> _kSamplePngBytes = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=',
);

class _FakeHttpAdapter implements HttpClientAdapter {
  _FakeHttpAdapter(this._handler);

  final Future<ResponseBody> Function(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
  )
  _handler;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) {
    return _handler(options, requestStream);
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  test('ExploreViewModel.interleaveSources mixes JM, Bika, and EH round-robin without duplicates', () async {
    final deps = await AppDependencies.create(inMemoryOnly: true);
    addTearDown(deps.dispose);
    await deps.store.setBikaAuth(token: 'jwt', email: 'test@bika.org');

    String ehHtml(String prefix) => '''
      <html><body><table class="itg gltc"><tbody>
        <tr>
          <td class="gl1c glcat"><div class="cn">Doujinshi</div></td>
          <td class="gl2c"><div class="glthumb"><div><img src="" /></div></div></td>
          <td class="gl3c glname"><a href="https://e-hentai.org/g/101/abcdef1234/"><div class="glink">${prefix}1</div></a></td>
          <td class="gl2c"><div><div class="ir" style="background-position:-0px -1px"></div></div></td>
        </tr>
        <tr>
          <td class="gl1c glcat"><div class="cn">Doujinshi</div></td>
          <td class="gl2c"><div class="glthumb"><div><img src="" /></div></div></td>
          <td class="gl3c glname"><a href="https://e-hentai.org/g/102/abcdef1234/"><div class="glink">${prefix}2</div></a></td>
          <td class="gl2c"><div><div class="ir" style="background-position:-0px -1px"></div></div></td>
        </tr>
      </tbody></table></body></html>
    ''';

    deps.httpClient.dio.httpClientAdapter = _FakeHttpAdapter((options, _) async {
      final u = options.uri.toString();
      if (u.contains('e-hentai.org')) {
        return ResponseBody.fromString(
          ehHtml('EH最新 '),
          200,
          headers: {Headers.contentTypeHeader: ['text/html; charset=utf-8']},
        );
      }
      if (u.contains('/promote')) {
        return ResponseBody.fromString(
          jsonEncode({
            'code': 200,
            'data': [
              {
                'id': '1',
                'title': '本周精选',
                'content': [
                  {'id': 'jm_p1', 'name': 'JM精选1', 'author': 'A'},
                  {'id': 'jm_p2', 'name': 'JM精选2', 'author': 'B'},
                ],
              },
            ],
          }),
          200,
          headers: {Headers.contentTypeHeader: ['application/json']},
        );
      }
      if (u.contains('/latest')) {
        return ResponseBody.fromString(
          jsonEncode({
            'code': 200,
            'data': [
              {'id': 'jm_l1', 'name': 'JM最新1', 'author': 'A'},
              {'id': 'jm_l2', 'name': 'JM最新2', 'author': 'B'},
            ],
          }),
          200,
          headers: {Headers.contentTypeHeader: ['application/json']},
        );
      }
      if (u.contains('/comics')) {
        return ResponseBody.fromString(
          jsonEncode({
            'code': 200,
            'data': {
              'comics': {
                'docs': [
                  {
                    '_id': 'bk1',
                    'title': 'Bika最新1',
                    'author': 'K',
                    'totalViews': 10,
                    'likesCount': 2,
                    'categories': ['同人'],
                  },
                  {
                    '_id': 'bk2',
                    'title': 'Bika最新2',
                    'author': 'L',
                    'totalViews': 8,
                    'likesCount': 1,
                    'categories': ['同人'],
                  },
                ],
                'page': 1,
                'pages': 1,
              },
            },
          }),
          200,
          headers: {Headers.contentTypeHeader: ['application/json']},
        );
      }
      return ResponseBody.fromBytes(Uint8List(0), 404);
    });

    final vm = ExploreViewModel(deps: deps);
    addTearDown(vm.dispose);
    await vm.refresh();
    await Future<void>.delayed(const Duration(milliseconds: 50));

    expect(
      vm.aggFeatured.map((e) => e.source).take(3).toList(),
      [ComicSource.jmcomic, ComicSource.bika, ComicSource.ehentai],
    );
    expect(
      vm.aggItems.map((e) => e.source).toList(),
      [
        ComicSource.jmcomic,
        ComicSource.bika,
        ComicSource.ehentai,
        ComicSource.jmcomic,
      ],
    );
    // Featured and main feed must have zero duplicate comics
    final featuredKeys = vm.aggFeatured.map((e) => e.uniqueKey).toSet();
    expect(
      vm.aggItems.any((e) => featuredKeys.contains(e.uniqueKey)),
      isFalse,
    );
  });

  testWidgets('DesktopHorizontalCardRail scrolls via chevron button and Shift+Wheel', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        scrollBehavior: const HedoneScrollBehavior(),
        home: Scaffold(
          body: SizedBox(
            width: 320,
            child: DesktopHorizontalCardRail(
              height: 140,
              itemCount: 10,
              itemBuilder: (_, i) => SizedBox(
                width: 120,
                child: Card(child: Center(child: Text('Item $i'))),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final rightChevron = find.byTooltip('向右滚动');
    expect(rightChevron, findsOneWidget);
    final scrollable = find.descendant(
      of: find.byType(DesktopHorizontalCardRail),
      matching: find.byType(Scrollable),
    );
    final offsetBefore =
        tester.state<ScrollableState>(scrollable).position.pixels;
    expect(offsetBefore, 0.0);

    await tester.tap(rightChevron);
    await tester.pumpAndSettle();
    final offsetAfterClick =
        tester.state<ScrollableState>(scrollable).position.pixels;
    expect(offsetAfterClick, greaterThan(100.0));

    // Shift + Wheel scrolls further horizontally
    final railCenter = tester.getCenter(find.byType(DesktopHorizontalCardRail));
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendEventToBinding(
      PointerScrollEvent(
        position: railCenter,
        scrollDelta: const Offset(0, 120),
      ),
    );
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pumpAndSettle();
    final offsetAfterWheel =
        tester.state<ScrollableState>(scrollable).position.pixels;
    expect(offsetAfterWheel, greaterThan(offsetAfterClick));
  });

  testWidgets('ComicReaderScreen mouse wheel does not zoom in webtoon or paged modes without Ctrl', (tester) async {
    final deps = await AppDependencies.create(inMemoryOnly: true);
    addTearDown(deps.dispose);

    final tmpDir = Directory.systemTemp.createTempSync('hedone_reader_test_');
    addTearDown(() {
      try {
        tmpDir.deleteSync(recursive: true);
      } catch (_) {}
    });
    final img1 = File('${tmpDir.path}${Platform.pathSeparator}p1.png')
      ..writeAsBytesSync(_kSamplePngBytes);
    final img2 = File('${tmpDir.path}${Platform.pathSeparator}p2.png')
      ..writeAsBytesSync(_kSamplePngBytes);

    const summary = ComicSummary(
      id: '9001',
      source: ComicSource.jmcomic,
      title: '测试阅读画廊',
      coverUrl: '',
    );
    final task = DownloadTask(
      id: 'jm_9001',
      source: ComicSource.jmcomic,
      summary: summary,
      chapterId: '9001',
      chapterTitle: '第 1 话',
      scrambleId: 0,
      status: DownloadStatus.completed,
      downloadedCount: 2,
      totalCount: 2,
      createdAtMs: 0,
      pages: [
        DownloadPageAsset(pageNumber: 1, localPath: img1.path, completed: true),
        DownloadPageAsset(pageNumber: 2, localPath: img2.path, completed: true),
      ],
    );

    await deps.store.setDefaultReaderMode(ReaderMode.ltrPaged);
    await tester.pumpWidget(
      MaterialApp(
        home: ComicReaderScreen(
          deps: deps,
          summary: summary,
          offlineTask: task,
        ),
      ),
    );
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump(const Duration(milliseconds: 300));

    final viewerFinder = find.byType(InteractiveViewer).first;
    final center = tester.getCenter(viewerFinder);

    // Wheel up without Ctrl -> must NOT zoom (scale remains 1.0)
    await tester.sendEventToBinding(
      PointerScrollEvent(position: center, scrollDelta: const Offset(0, -120)),
    );
    await tester.pump(const Duration(milliseconds: 200));
    final scaleAfterPlainWheel = tester
        .widget<InteractiveViewer>(viewerFinder)
        .transformationController!
        .value
        .getMaxScaleOnAxis();
    expect(scaleAfterPlainWheel, closeTo(1.0, 0.001));

    // Advance wall clock beyond the 140ms wheel turn cooldown before flipping page
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 160)),
    );

    // Wheel down flips to page 2 without zooming
    await tester.sendEventToBinding(
      PointerScrollEvent(position: center, scrollDelta: const Offset(0, 120)),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pump(const Duration(milliseconds: 250));
    expect(tester.widget<Slider>(find.byType(Slider)).value, 2.0);

    // Wheel up with Ctrl pressed zooms in cleanly
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendEventToBinding(
      PointerScrollEvent(position: center, scrollDelta: const Offset(0, -120)),
    );
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump(const Duration(milliseconds: 200));
    final scaleAfterCtrlWheel = tester
        .widget<InteractiveViewer>(find.byType(InteractiveViewer).first)
        .transformationController!
        .value
        .getMaxScaleOnAxis();
    expect(scaleAfterCtrlWheel, greaterThan(1.05));

    PaintingBinding.instance.imageCache.clear();
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  test('GithubReleaseInfo parses Windows assets and checks ignored versions', () {
    final info = GithubReleaseInfo.fromJson({
      'tag_name': 'v2.1.0',
      'name': 'Hedone 2.1.0',
      'body': '新增内容',
      'html_url': 'https://github.com/MusaLunar/Hedone/releases/tag/v2.1.0',
      'assets': [
        {
          'name': 'Hedone-v2.1.0-android.apk',
          'browser_download_url': 'https://example.com/app.apk',
          'size': 20971520,
        },
        {
          'name': 'Hedone-v2.1.0-windows-x64.zip',
          'browser_download_url': 'https://example.com/win.zip',
          'size': 31457280,
        },
      ],
    });
    expect(info.apkDownloadUrl, 'https://example.com/app.apk');
    expect(info.windowsDownloadUrl, 'https://example.com/win.zip');
    if (Platform.isWindows) {
      expect(info.preferredDownloadUrlForCurrentPlatform, 'https://example.com/win.zip');
    }
    expect(info.isVersionIgnored('2.1.0'), isTrue);
    expect(info.isVersionIgnored('v2.1.0'), isTrue);
    expect(info.isVersionIgnored('2.0.0'), isFalse);
  });

  testWidgets('Startup auto-update dialog allows ignoring version and launching download', (tester) async {
    final deps = await AppDependencies.create(inMemoryOnly: true);
    addTearDown(deps.dispose);

    const release = GithubReleaseInfo(
      tagName: 'v9.9.0',
      title: 'Hedone v9.9.0',
      body: '重要修复与体验优化',
      htmlUrl: 'https://github.com/MusaLunar/Hedone/releases/tag/v9.9.0',
      apkDownloadUrl: 'https://example.com/hedone.apk',
      windowsDownloadUrl: 'https://example.com/hedone-windows.zip',
    );

    String? launchedUrl;
    await tester.pumpWidget(
      HedoneApp(
        deps: deps,
        enableAutoUpdateCheck: true,
        updateCheckerOverride: () async => UpdateCheckResult.updateAvailable(
          currentVersion: kAppVersion,
          release: release,
        ),
        onOpenUpdateUrl: (url) async {
          launchedUrl = url;
        },
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('发现新版本 v9.9.0'), findsOneWidget);
    await tester.tap(find.byKey(const Key('update_dialog_ignore_button')));
    await tester.pumpAndSettle();
    expect(deps.store.ignoredUpdateVersion, '9.9.0');

    // Re-mounting while version is ignored must NOT show dialog again.
    await tester.pumpWidget(
      HedoneApp(
        key: const ValueKey('recheck_ignored'),
        deps: deps,
        enableAutoUpdateCheck: true,
        updateCheckerOverride: () async => UpdateCheckResult.updateAvailable(
          currentVersion: kAppVersion,
          release: release,
        ),
        onOpenUpdateUrl: (url) async {
          launchedUrl = url;
        },
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('发现新版本 v9.9.0'), findsNothing);

    // Clearing ignored version restores prompt and download button launches platform URL.
    await deps.store.setIgnoredUpdateVersion('');
    await tester.pumpWidget(
      HedoneApp(
        key: const ValueKey('recheck_download'),
        deps: deps,
        enableAutoUpdateCheck: true,
        updateCheckerOverride: () async => UpdateCheckResult.updateAvailable(
          currentVersion: kAppVersion,
          release: release,
        ),
        onOpenUpdateUrl: (url) async {
          launchedUrl = url;
        },
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('发现新版本 v9.9.0'), findsOneWidget);
    await tester.tap(find.byKey(const Key('update_dialog_download_button')));
    await tester.pumpAndSettle();
    expect(launchedUrl, release.preferredDownloadUrlForCurrentPlatform);
  });

  testWidgets('SnackBar sits cleanly above PrismNavigationDock without overlapping', (tester) async {
    tester.view.physicalSize = const Size(420, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final deps = await AppDependencies.create(inMemoryOnly: true);
    addTearDown(deps.dispose);

    await tester.pumpWidget(HedoneApp(deps: deps));
    await tester.pumpAndSettle();

    final dockFinder = find.byType(PrismNavigationDock);
    expect(dockFinder, findsOneWidget);

    final shellContext = tester.element(find.byType(Scaffold).first);
    ScaffoldMessenger.of(shellContext).showSnackBar(
      const SnackBar(content: Text('收藏成功通知测试')),
    );
    await tester.pumpAndSettle();

    final snackRect = tester.getRect(
      find.descendant(
        of: find.byType(SnackBar),
        matching: find.byType(Material),
      ),
    );
    final dockRect = tester.getRect(dockFinder);
    expect(snackRect.bottom, lessThanOrEqualTo(dockRect.top));
  });

  testWidgets('Mobile Cloud Favorites 3-source switcher fits 390x844 and 2.0x text scale without truncation or overflow', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final deps = await AppDependencies.create(inMemoryOnly: true);
    addTearDown(deps.dispose);

    await tester.pumpWidget(
      MaterialApp(
        theme: HedoneTheme.buildTheme(
          brightness: Brightness.dark,
          seedColor: HedoneTheme.presets.first.color,
        ),
        home: LibraryScreen(
          deps: deps,
          onSearchTag: (_, _) {},
          onOpenSettings: () {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('云端收藏'));
    await tester.pumpAndSettle();
    expect(find.text('JMComic'), findsOneWidget);
    expect(find.text('Bika'), findsOneWidget);
    expect(find.text('E-Hentai'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // 2.0x font scale uses compact labels and zero overflow
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(textScaler: TextScaler.linear(2.0)),
        child: MaterialApp(
          theme: HedoneTheme.buildTheme(
            brightness: Brightness.dark,
            seedColor: HedoneTheme.presets.first.color,
          ),
          home: LibraryScreen(
            deps: deps,
            onSearchTag: (_, _) {},
            onOpenSettings: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('云端收藏'));
    await tester.pumpAndSettle();
    expect(find.text('JM'), findsOneWidget);
    expect(find.text('Bika'), findsOneWidget);
    expect(find.text('EH'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Material You dynamic color drives HedoneApp ColorScheme dynamically', (tester) async {
    final deps = await AppDependencies.create(inMemoryOnly: true);
    addTearDown(deps.dispose);

    const dynamicSeed = Color(0xFF00AA55);
    deps.dynamicTheme.setTestState(supported: true, seedColor: dynamicSeed);
    await deps.store.setUseDynamicColor(true);

    await tester.pumpWidget(HedoneApp(deps: deps));
    await tester.pumpAndSettle();

    final expectedDynamicPrimary = ColorScheme.fromSeed(
      seedColor: dynamicSeed,
      brightness: Brightness.dark,
    ).primary;
    final actualDynamicPrimary = Theme.of(
      tester.element(find.byType(PrismNavigationDock)),
    ).colorScheme.primary;
    expect(actualDynamicPrimary, expectedDynamicPrimary);

    await deps.store.setUseDynamicColor(false);
    await tester.pumpAndSettle();
    final expectedPresetPrimary = ColorScheme.fromSeed(
      seedColor: HedoneTheme.seedColorFromId(deps.store.themeSeedId),
      brightness: Brightness.dark,
    ).primary;
    final actualPresetPrimary = Theme.of(
      tester.element(find.byType(PrismNavigationDock)),
    ).colorScheme.primary;
    expect(actualPresetPrimary, expectedPresetPrimary);
  });

  testWidgets('AppLock protects PIN via salted hash, unlocks on PIN & biometrics, and re-locks on resume', (tester) async {
    var bioCalled = 0;
    var bioSucceed = false;
    final mockBio = AppLockService(
      canAuthenticateOverride: () async => true,
      authenticateOverride: (_) async {
        bioCalled++;
        return BiometricAuthResult(
          authenticated: bioSucceed,
          errorCode: bioSucceed ? null : 'cancelled',
          errorMessage: bioSucceed ? null : '已取消生物识别',
        );
      },
    );
    final deps = await AppDependencies.create(
      inMemoryOnly: true,
      appLockOverride: mockBio,
    );
    addTearDown(deps.dispose);

    await deps.store.setAppLockPin('2580');
    expect(deps.store.verifyAppLockPin('2580'), isTrue);
    expect(deps.store.verifyAppLockPin('1111'), isFalse);

    await deps.store.setAppLockEnabled(true);
    await deps.store.setAppLockUseBiometrics(true);
    deps.appLockController.lock();

    await tester.pumpWidget(HedoneApp(deps: deps));
    await tester.pumpAndSettle();

    // Auto-prompts biometrics on initial lock when enabled, remains locked when cancelled
    expect(bioCalled, 1);
    expect(find.byKey(const Key('app_lock_overlay')), findsOneWidget);

    // Wrong 4-digit PIN keeps lock and shows error when submitted
    for (final d in [1, 1, 1, 1]) {
      await tester.tap(find.byKey(Key('app_lock_digit_$d')));
    }
    await tester.pump();
    await tester.tap(find.byKey(const Key('app_lock_submit_button')));
    await tester.pumpAndSettle();
    expect(find.text('密码不正确，请重试'), findsOneWidget);
    expect(find.byKey(const Key('app_lock_overlay')), findsOneWidget);

    // Correct PIN unlocks automatically
    for (final d in [2, 5, 8, 0]) {
      await tester.tap(find.byKey(Key('app_lock_digit_$d')));
    }
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('app_lock_overlay')), findsNothing);

    // Background transition -> resume re-locks app cleanly
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('app_lock_overlay')), findsOneWidget);

    // Tap biometric button when bio succeeds -> unlocks cleanly
    bioSucceed = true;
    final beforeCalls = bioCalled;
    await tester.tap(find.byKey(const Key('app_lock_biometric_button')));
    await tester.pumpAndSettle();
    expect(bioCalled, greaterThan(beforeCalls));
    expect(find.byKey(const Key('app_lock_overlay')), findsNothing);
  });
}
