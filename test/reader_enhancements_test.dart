import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hedone/core/app_dependencies.dart';
import 'package:hedone/core/utils/image_saver_service.dart';
import 'package:hedone/domain/models/comic_item.dart';
import 'package:hedone/domain/models/comic_source.dart';
import 'package:hedone/domain/models/download_task.dart';
import 'package:hedone/domain/models/reader_models.dart';
import 'package:hedone/ui/features/reader/comic_reader_screen.dart';
import 'package:hedone/ui/features/reader/reader_view_model.dart';
import 'package:hedone/ui/widgets/jm_descrambled_image.dart';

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
  test('ReaderViewModel.computePreloadIndices respects direction, 3-5 clamp, and doublePage spread', () {
    expect(
      ReaderViewModel.computePreloadIndices(
        currentIndex: 2,
        totalPages: 12,
        preloadCount: 4,
        direction: 1,
        mode: ReaderMode.ltrPaged,
      ),
      [3, 4, 5, 6],
    );
    expect(
      ReaderViewModel.computePreloadIndices(
        currentIndex: 5,
        totalPages: 12,
        preloadCount: 3,
        direction: -1,
        mode: ReaderMode.webtoon,
      ),
      [4, 3, 2],
    );
    expect(
      ReaderViewModel.computePreloadIndices(
        currentIndex: 0,
        totalPages: 10,
        preloadCount: 99, // clamped to 5
        direction: 1,
        mode: ReaderMode.doublePage,
      ),
      [2, 3, 4, 5, 6],
    );
    expect(
      ReaderViewModel.computePreloadIndices(
        currentIndex: 1,
        totalPages: 10,
        preloadCount: 1, // clamped to 3
        direction: -1,
        mode: ReaderMode.ltrPaged,
      ),
      [0],
    );
  });

  test('ReaderViewModel preloads 4 upcoming pages in reading direction into image cache', () async {
    clearHedoneImageMemoryCache();
    final deps = await AppDependencies.create(inMemoryOnly: true);
    addTearDown(deps.dispose);
    await deps.store.setReaderPreloadCount(4);

    final fetchedUrls = <String>[];
    deps.httpClient.dio.httpClientAdapter = _FakeHttpAdapter((options, _) async {
      final url = options.uri.toString();
      if (url.contains('/pages')) {
        return ResponseBody.fromString(
          jsonEncode({
            'code': 200,
            'data': {
              'pages': {
                'docs': [
                  for (var i = 1; i <= 7; i++)
                    {
                      'media': {
                        'fileServer': 'https://img.example.com',
                        'path': 'static/page_$i.png',
                      },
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
      fetchedUrls.add(url);
      return ResponseBody.fromBytes(Uint8List.fromList(_kSamplePngBytes), 200);
    });

    const summary = ComicSummary(
      id: 'bika_1',
      source: ComicSource.bika,
      title: '预加载测试本',
      coverUrl: '',
    );
    final vm = ReaderViewModel(
      deps: deps,
      summary: summary,
      initialChapter: const ComicChapter(
        id: 'ep1',
        title: '第 1 话',
        sort: '1',
        index: 0,
      ),
    );
    addTearDown(vm.dispose);

    await vm.init();
    await Future<void>.delayed(const Duration(milliseconds: 60));

    // From page 0 forward with count=4 -> pages 2, 3, 4, 5 (indices 1..4) preloaded
    expect(
      getCachedHedoneImageBytes('https://img.example.com/static/static/page_2.png') ??
          getCachedHedoneImageBytes('https://img.example.com/static/page_2.png'),
      isNotNull,
    );
    expect(fetchedUrls.length, 4);

    // Move forward to page index 2 -> preloads 3..6
    vm.onPageChanged(2);
    await Future<void>.delayed(const Duration(milliseconds: 60));
    expect(
      fetchedUrls.any((u) => u.endsWith('page_7.png')),
      isTrue,
    );

    // Reverse direction (index 2 -> index 1) -> direction = -1 warms index 0 (page_1.png)
    vm.onPageChanged(1);
    await Future<void>.delayed(const Duration(milliseconds: 60));
    expect(
      fetchedUrls.any((u) => u.endsWith('page_1.png')),
      isTrue,
    );
  });

  testWidgets('ComicReaderScreen supports double-tap zoom toggle, long-press save, volume keys, and eye-care filter', (tester) async {
    Uint8List? savedBytes;
    String? savedName;
    final mockSaver = ImageSaverService(
      saveOverride: (bytes, fileName) async {
        savedBytes = bytes;
        savedName = fileName;
        return SavedImageResult(
          success: true,
          savedPath: '/pictures/$fileName',
          displayLocation: 'Pictures/Hedone/$fileName',
        );
      },
    );

    final deps = await AppDependencies.create(
      inMemoryOnly: true,
      imageSaverOverride: mockSaver,
    );
    addTearDown(deps.dispose);

    final tmpDir = Directory.systemTemp.createTempSync('hedone_enh_test_');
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
      id: '9002',
      source: ComicSource.jmcomic,
      title: '增强交互测试',
      coverUrl: '',
    );
    final task = DownloadTask(
      id: 'jm_9002',
      source: ComicSource.jmcomic,
      summary: summary,
      chapterId: '9002',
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

    // 1. Eye-care warm filter toggle (independent of brightness)
    expect(find.byKey(const Key('reader_eye_care_filter')), findsNothing);
    await tester.tap(find.byKey(const Key('reader_eye_care_toggle')));
    await tester.pump();
    expect(deps.store.readerEyeCareEnabled, isTrue);
    expect(deps.store.readerBrightness, 1.0);
    expect(find.byKey(const Key('reader_eye_care_filter')), findsOneWidget);

    // 2. Double-tap zooms to ~2.5x without hiding HUD, second double-tap resets to 1.0x
    final viewerFinder = find.byType(InteractiveViewer).first;
    final center = tester.getCenter(viewerFinder);
    await tester.tapAt(center);
    await tester.pump(kDoubleTapMinTime);
    await tester.tapAt(center);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    final scaleZoomed = tester
        .widget<InteractiveViewer>(find.byType(InteractiveViewer).first)
        .transformationController!
        .value
        .getMaxScaleOnAxis();
    expect(scaleZoomed, closeTo(2.5, 0.05));
    expect(find.byKey(const Key('reader_eye_care_toggle')), findsOneWidget);

    await tester.tapAt(center);
    await tester.pump(kDoubleTapMinTime);
    await tester.tapAt(center);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    final scaleReset = tester
        .widget<InteractiveViewer>(find.byType(InteractiveViewer).first)
        .transformationController!
        .value
        .getMaxScaleOnAxis();
    expect(scaleReset, closeTo(1.0, 0.05));

    // 3. Long-press current page saves original image and displays SnackBar
    await tester.longPress(find.byType(JmDescrambledImage).first);
    for (var i = 0; i < 15 && savedBytes == null; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }
    await tester.pump(const Duration(milliseconds: 200));
    expect(savedBytes, isNotNull);
    expect(savedBytes!, _kSamplePngBytes);
    expect(savedName, startsWith('hedone_jmcomic_9002_p1_'));
    expect(savedName, endsWith('.png'));
    expect(find.textContaining('已保存第 1 页原图'), findsOneWidget);

    // 4. Volume keys flip pages (both LogicalKeyboardKey & hedone/volume_keys channel)
    expect(tester.widget<Slider>(find.byType(Slider)).value, 1.0);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.audioVolumeDown);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.audioVolumeDown);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.widget<Slider>(find.byType(Slider)).value, 2.0);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.audioVolumeUp);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.audioVolumeUp);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.widget<Slider>(find.byType(Slider)).value, 1.0);

    // Simulated Android MethodChannel volume key callback
    const codec = StandardMethodCodec();
    await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .handlePlatformMessage(
          'hedone/volume_keys',
          codec.encodeMethodCall(const MethodCall('onVolumeKey', 'down')),
          (_) {},
        );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.widget<Slider>(find.byType(Slider)).value, 2.0);

    // Disabled volume key setting stops volume key flipping
    await deps.store.setReaderVolumeKeyTurn(false);
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.audioVolumeUp);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.audioVolumeUp);
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.widget<Slider>(find.byType(Slider)).value, 2.0);

    PaintingBinding.instance.imageCache.clear();
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });
}
