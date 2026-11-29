import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/app_dependencies.dart';
import '../../../core/theme/md3_tokens.dart';
import '../../../core/utils/volume_key_controller.dart';
import '../../../data/bika/bika_api_service.dart';
import '../../../data/services/image_search_service.dart';
import '../../../domain/models/comic_item.dart';
import '../../../domain/models/comic_source.dart';
import '../../../domain/models/download_task.dart';
import '../../../domain/models/reader_models.dart';
import '../../prism/aura_components.dart';
import '../../prism/prism_segmented_control.dart';
import '../../widgets/async_state_view.dart';
import '../../widgets/jm_descrambled_image.dart';
import '../search/image_search_screen.dart';
import 'reader_view_model.dart';

class ComicReaderScreen extends StatefulWidget {
  const ComicReaderScreen({
    super.key,
    required this.deps,
    required this.summary,
    this.detail,
    this.initialChapter,
    this.initialPageIndex = 0,
    this.offlineTask,
    this.onSearchTag,
    this.onSearchScope,
    this.onOpenSettings,
  });

  final AppDependencies deps;
  final ComicSummary summary;
  final ComicDetail? detail;
  final ComicChapter? initialChapter;
  final int initialPageIndex;
  final DownloadTask? offlineTask;
  final void Function(ComicSource source, String tagQuery)? onSearchTag;
  final void Function(SourceScope scope, String query)? onSearchScope;
  final VoidCallback? onOpenSettings;

  @override
  State<ComicReaderScreen> createState() => _ComicReaderScreenState();
}

class _ComicReaderScreenState extends State<ComicReaderScreen> {
  late final ReaderViewModel _vm;
  late PageController _pageController;
  late ScrollController _webtoonScrollController;
  final FocusNode _focusNode = FocusNode();
  final Set<int> _autoNlRetriedPages = {};
  final VolumeKeyController _volumeKeyController = VolumeKeyController();

  bool _showHud = true;
  bool _isAnimatingPage = false;
  bool _savingImage = false;

  @override
  void initState() {
    super.initState();
    _vm = ReaderViewModel(
      deps: widget.deps,
      summary: widget.summary,
      detail: widget.detail,
      initialChapter: widget.initialChapter,
      initialPageIndex: widget.initialPageIndex,
      offlineTask: widget.offlineTask,
    );
    _pageController = PageController(initialPage: _initialControllerPage());
    _webtoonScrollController = ScrollController();
    _webtoonScrollController.addListener(_onWebtoonScroll);
    _vm.addListener(_onVmUpdated);
    _vm.init().then((_) {
      if (mounted && _vm.mode == ReaderMode.webtoon && widget.initialPageIndex > 0) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          _jumpToPage(widget.initialPageIndex);
        });
      }
    });
    widget.deps.store.addListener(_onStoreChanged);
    _syncVolumeKeyChannel();
  }

  void _syncVolumeKeyChannel() {
    unawaited(
      _volumeKeyController.setEnabled(
        widget.deps.store.readerVolumeKeyTurn,
        onVolumeKey: (isUp) {
          if (mounted) {
            _turnPage(isUp ? -1 : 1);
          }
        },
      ),
    );
  }

  int _initialControllerPage() {
    if (_vm.mode == ReaderMode.doublePage) {
      return widget.initialPageIndex ~/ 2;
    }
    return widget.initialPageIndex;
  }

  @override
  void dispose() {
    unawaited(_volumeKeyController.dispose());
    widget.deps.store.removeListener(_onStoreChanged);
    _vm.removeListener(_onVmUpdated);
    _pageController.dispose();
    _webtoonScrollController.dispose();
    _focusNode.dispose();
    _vm.dispose();
    super.dispose();
  }

  void _onStoreChanged() {
    _syncVolumeKeyChannel();
    if (mounted) setState(() {});
  }

  void _onVmUpdated() {
    if (!mounted) return;
    if (_vm.mode != ReaderMode.webtoon && _pageController.hasClients) {
      final target = _vm.mode == ReaderMode.doublePage
          ? _vm.currentPageIndex ~/ 2
          : _vm.currentPageIndex;
      if ((_pageController.page?.round() ?? 0) != target && !_isAnimatingPage) {
        _pageController.jumpToPage(target);
      }
    }
  }

  void _onWebtoonScroll() {
    if (!_webtoonScrollController.hasClients || _vm.pages.isEmpty) return;
    final pos = _webtoonScrollController.position;
    if (pos.maxScrollExtent <= 0) return;
    final ratio = (pos.pixels / pos.maxScrollExtent).clamp(0.0, 1.0);
    final estimated = (ratio * (_vm.pages.length - 1)).round();
    if (estimated != _vm.currentPageIndex) {
      _vm.onPageChanged(estimated);
    }
  }

  void _jumpToPage(int pageIndex) {
    if (_vm.pages.isEmpty) return;
    final clamped = pageIndex.clamp(0, _vm.pages.length - 1);
    _vm.onPageChanged(clamped);

    if (_vm.mode == ReaderMode.webtoon) {
      if (_webtoonScrollController.hasClients) {
        final max = _webtoonScrollController.position.maxScrollExtent;
        final ratio = _vm.pages.length <= 1 ? 0.0 : clamped / (_vm.pages.length - 1);
        _webtoonScrollController.jumpTo(max * ratio);
      }
    } else if (_pageController.hasClients) {
      final target = _vm.mode == ReaderMode.doublePage ? clamped ~/ 2 : clamped;
      _pageController.jumpToPage(target);
    }
  }

  void _turnPage(int delta) {
    if (_vm.pages.isEmpty) return;
    final disableAnim = MediaQuery.disableAnimationsOf(context);
    final turnDuration = MD3Motion.resolveDuration(context, MD3Duration.short4);
    final turnCurve = MD3Motion.resolveCurve(
      context,
      MD3Easing.emphasizedDecelerate,
    );

    if (_vm.mode == ReaderMode.webtoon) {
      if (_webtoonScrollController.hasClients) {
        final vh = MediaQuery.sizeOf(context).height * 0.78;
        final next = (_webtoonScrollController.offset + delta * vh).clamp(
          0.0,
          _webtoonScrollController.position.maxScrollExtent,
        );
        if (disableAnim) {
          _webtoonScrollController.jumpTo(next);
        } else {
          _webtoonScrollController.animateTo(
            next,
            duration: turnDuration,
            curve: turnCurve,
          );
        }
      }
      return;
    }

    final step = _vm.mode == ReaderMode.doublePage ? delta * 2 : delta;
    final nextIdx = (_vm.currentPageIndex + step).clamp(0, _vm.pages.length - 1);
    final controllerTarget =
        _vm.mode == ReaderMode.doublePage ? nextIdx ~/ 2 : nextIdx;
    if (disableAnim) {
      _pageController.jumpToPage(controllerTarget);
      return;
    }
    _isAnimatingPage = true;
    _pageController
        .animateToPage(
          controllerTarget,
          duration: turnDuration,
          curve: turnCurve,
        )
        .whenComplete(() => _isAnimatingPage = false);
  }

  void _handleTapPosition(TapUpDetails details) {
    final size = MediaQuery.sizeOf(context);
    final dxRatio = details.localPosition.dx / size.width;
    if (dxRatio >= 0.3 && dxRatio <= 0.7) {
      setState(() => _showHud = !_showHud);
      return;
    }
    final isRtl = _vm.mode == ReaderMode.rtlPaged;
    if (dxRatio < 0.3) {
      _turnPage(isRtl ? 1 : -1);
    } else {
      _turnPage(isRtl ? -1 : 1);
    }
  }

  KeyEventResult _handleKeyEvent(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    final isRtl = _vm.mode == ReaderMode.rtlPaged;

    if (key == LogicalKeyboardKey.escape) {
      Navigator.of(context).pop();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowRight) {
      _turnPage(isRtl ? -1 : 1);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowLeft) {
      _turnPage(isRtl ? 1 : -1);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowDown ||
        key == LogicalKeyboardKey.space ||
        key == LogicalKeyboardKey.pageDown) {
      _turnPage(1);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowUp ||
        key == LogicalKeyboardKey.pageUp) {
      _turnPage(-1);
      return KeyEventResult.handled;
    }
    if (widget.deps.store.readerVolumeKeyTurn) {
      if (key == LogicalKeyboardKey.audioVolumeDown) {
        _turnPage(1);
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.audioVolumeUp) {
        _turnPage(-1);
        return KeyEventResult.handled;
      }
    }
    return KeyEventResult.ignored;
  }

  Future<void> _saveOriginalImageForPage(int pageIndex) async {
    if (_savingImage || pageIndex < 0 || pageIndex >= _vm.pages.length) return;
    _savingImage = true;
    unawaited(HapticFeedback.mediumImpact());
    try {
      final messenger = ScaffoldMessenger.of(context);
      final bytes = await widget.deps.imageSaver.resolveReaderPageBytes(
        deps: widget.deps,
        summary: widget.summary,
        page: _vm.pages[pageIndex],
        ensureEhResolved: () async {
          await _vm.ensureEhPageResolved(pageIndex);
          if (pageIndex < _vm.pages.length) {
            return _vm.pages[pageIndex];
          }
          return null;
        },
      );
      if (!mounted) return;
      if (bytes == null || bytes.isEmpty) {
        messenger.hideCurrentSnackBar();
        messenger.showSnackBar(
          const SnackBar(content: Text('当前页图片尚未加载完成，请稍后重试')),
        );
        return;
      }
      final page = _vm.pages[pageIndex];
      final res = await widget.deps.imageSaver.saveImageBytes(
        bytes: bytes,
        baseFileName:
            'hedone_${widget.summary.source.name}_${widget.summary.id}_p${page.pageNumber}',
      );
      if (!mounted) return;
      messenger.hideCurrentSnackBar();
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            res.success
                ? '已保存第 ${page.pageNumber} 页原图：${res.displayLocation ?? res.savedPath ?? '本地相册'}'
                : '保存原图失败：${res.errorMessage ?? '未知错误'}',
          ),
        ),
      );
    } finally {
      _savingImage = false;
    }
  }

  Future<void> _showReaderSettingsSheet() async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            final store = widget.deps.store;
            final theme = Theme.of(ctx);
            return SafeArea(
              child: SingleChildScrollView(
                padding: const EdgeInsetsDirectional.fromSTEB(
                  MD3Spacing.space200,
                  0,
                  MD3Spacing.space200,
                  MD3Spacing.space250,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '阅读设置',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      '阅读模式',
                      style: theme.textTheme.labelLarge,
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: ReaderMode.values.map((m) {
                        return ChoiceChip(
                          selected: _vm.mode == m,
                          label: Text(m.label),
                          onSelected: (_) async {
                            final curPage = _vm.currentPageIndex;
                            await _vm.setMode(m);
                            _pageController.dispose();
                            _pageController = PageController(
                              initialPage: m == ReaderMode.doublePage
                                  ? curPage ~/ 2
                                  : curPage,
                            );
                            setModalState(() {});
                          },
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        const Icon(Icons.brightness_6_outlined, size: 20),
                        const SizedBox(width: 8),
                        const Text('夜间调光'),
                        const Spacer(),
                        Text(
                          '${(store.readerBrightness * 100).round()}%',
                          style: Md3Typography.tabularFigures(null),
                        ),
                      ],
                    ),
                    Slider(
                      value: store.readerBrightness,
                      min: 0.2,
                      max: 1.0,
                      onChanged: (v) async {
                        await store.setReaderBrightness(v);
                        setModalState(() {});
                      },
                    ),
                    SwitchListTile(
                      key: const Key('reader_eye_care_switch'),
                      contentPadding: EdgeInsets.zero,
                      secondary: const Icon(Icons.wb_sunny_outlined, size: 20),
                      title: const Text('护眼暖色滤镜'),
                      subtitle: const Text('独立于亮度调节叠加柔和暖色护眼膜'),
                      value: store.readerEyeCareEnabled,
                      onChanged: (v) async {
                        await store.setReaderEyeCareEnabled(v);
                        setModalState(() {});
                      },
                    ),
                    if (store.readerEyeCareEnabled) ...[
                      Row(
                        children: [
                          const SizedBox(width: 28),
                          const Text('暖色强度'),
                          const Spacer(),
                          Text(
                            '${(store.readerEyeCareStrength * 100).round()}%',
                            style: Md3Typography.tabularFigures(null),
                          ),
                        ],
                      ),
                      Slider(
                        key: const Key('reader_eye_care_slider'),
                        value: store.readerEyeCareStrength,
                        min: 0.1,
                        max: 0.85,
                        onChanged: (v) async {
                          await store.setReaderEyeCareStrength(v);
                          setModalState(() {});
                        },
                      ),
                    ],
                    const SizedBox(height: 8),
                    Text('智能预加载后续页数', style: theme.textTheme.labelLarge),
                    const SizedBox(height: 8),
                    PrismSegmentedControl<int>(
                      value: store.readerPreloadCount,
                      segments: const [
                        (3, '3 页'),
                        (4, '4 页'),
                        (5, '5 页'),
                      ],
                      onChanged: (v) async {
                        await store.setReaderPreloadCount(v);
                        _vm.triggerDirectionalPreload(_vm.currentPageIndex);
                        setModalState(() {});
                      },
                    ),
                    const SizedBox(height: 8),
                    SwitchListTile(
                      key: const Key('reader_volume_key_switch'),
                      contentPadding: EdgeInsets.zero,
                      secondary: const Icon(Icons.volume_up_outlined, size: 20),
                      title: const Text('音量键翻页'),
                      subtitle: const Text('阅读时使用音量+/-键快捷上下翻页'),
                      value: store.readerVolumeKeyTurn,
                      onChanged: (v) async {
                        await store.setReaderVolumeKeyTurn(v);
                        setModalState(() {});
                      },
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: FluidButton(
                            key: const Key('reader_sheet_save_image_button'),
                            label: '保存当前页原图',
                            icon: Icons.download_rounded,
                            variant: FluidButtonVariant.tonal,
                            expanded: true,
                            onPressed: _vm.pages.isEmpty
                                ? null
                                : () {
                                    Navigator.pop(ctx);
                                    _saveOriginalImageForPage(
                                      _vm.currentPageIndex,
                                    );
                                  },
                          ),
                        ),
                        const SizedBox(width: MD3Spacing.space100),
                        Expanded(
                          child: FluidButton(
                            key: const Key('reader_sheet_image_search_button'),
                            label: '以图搜本',
                            icon: Icons.image_search_rounded,
                            variant: FluidButtonVariant.outlined,
                            expanded: true,
                            onPressed: _vm.pages.isEmpty
                                ? null
                                : () {
                                    Navigator.pop(ctx);
                                    _openCurrentPageImageSearch();
                                  },
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  void _openCurrentPageImageSearch() {
    if (_vm.pages.isEmpty) return;
    final pageIdx = _vm.currentPageIndex.clamp(0, _vm.pages.length - 1);
    final page = _vm.pages[pageIdx];
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ImageSearchScreen(
          deps: widget.deps,
          initialImageLoader: () =>
              ImageSearchService(deps: widget.deps).resolveReaderPageForSearch(
            summary: widget.summary,
            page: page,
            ensureEhResolved: () => _vm.ensureEhPageResolved(pageIdx),
          ),
          onSearchTag: widget.onSearchTag,
          onSearchScope: widget.onSearchScope,
          onOpenSettings: widget.onOpenSettings,
        ),
      ),
    );
  }

  Future<void> _showChapterPicker() async {
    if (_vm.chapters.isEmpty) return;
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) {
        return SafeArea(
          child: ListView.builder(
            shrinkWrap: true,
            itemCount: _vm.chapters.length,
            itemBuilder: (_, idx) {
              final ch = _vm.chapters[idx];
              final isCurrent = ch.id == _vm.currentChapter?.id;
              return ListTile(
                title: Text(ch.title),
                selected: isCurrent,
                trailing: isCurrent ? const Icon(Icons.check) : null,
                onTap: () {
                  Navigator.pop(ctx);
                  _vm.switchChapter(ch);
                },
              );
            },
          ),
        );
      },
    );
  }

  Widget _buildSinglePageWidget(int index) {
    final page = _vm.pages[index];
    if (widget.summary.source == ComicSource.ehentai &&
        page.localFilePath == null &&
        (page.imageUrl == null || page.imageUrl!.isEmpty) &&
        !page.isLoading &&
        page.errorMessage == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _vm.ensureEhPageResolved(index);
      });
    }

    if (widget.summary.source == ComicSource.jmcomic) {
      return JmDescrambledImage(
        chapterId: page.chapterId,
        imageUrl: page.imageUrl ?? '',
        scrambleId: page.scrambleId,
        localFilePath: page.localFilePath,
        httpClient: widget.deps.httpClient,
        fit: _vm.mode == ReaderMode.webtoon ? BoxFit.fitWidth : BoxFit.contain,
      );
    }

    if (widget.summary.source == ComicSource.bika) {
      return HedoneImage(
        url: page.imageUrl ?? '',
        localFilePath: page.localFilePath,
        httpClient: widget.deps.httpClient,
        headers: BikaApiService.buildImageHeaders(),
        fit: _vm.mode == ReaderMode.webtoon ? BoxFit.fitWidth : BoxFit.contain,
      );
    }

    // E-Hentai page
    final cs = Theme.of(context).colorScheme;
    final mutedWhite = Colors.white.withValues(alpha: 0.78);
    if (page.isLoading) {
      return SizedBox(
        height: 280,
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const CircularProgressIndicator(),
              const SizedBox(height: 10),
              Text('正在解析 E-Hentai 图片地址...', style: TextStyle(color: mutedWhite)),
            ],
          ),
        ),
      );
    }

    if (page.errorMessage != null) {
      return SizedBox(
        height: 280,
        child: Center(
          child: Padding(
            padding: const EdgeInsetsDirectional.all(MD3Spacing.space300),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.broken_image_outlined, color: cs.error, size: 42),
                const SizedBox(height: MD3Spacing.space100),
                Text(
                  page.errorMessage!,
                  textAlign: TextAlign.center,
                  style: TextStyle(color: mutedWhite, fontSize: 12),
                ),
                const SizedBox(height: MD3Spacing.space150),
                FluidButton(
                  label: '使用 nl 节点重新加载',
                  icon: Icons.refresh_rounded,
                  variant: FluidButtonVariant.tonal,
                  onPressed: () =>
                      _vm.ensureEhPageResolved(index, forceNlReload: true),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return HedoneImage(
      url: page.imageUrl ?? '',
      localFilePath: page.localFilePath,
      httpClient: widget.deps.httpClient,
      headers: widget.deps.ehApi.buildImageHeaders(
        page.imageUrl ?? '',
        useExHentai: widget.deps.ehRepo.isExHentai,
        referer: page.ehPageUrl,
      ),
      onLoadFailed: () {
        if (page.skipHathKey != null &&
            page.skipHathKey!.isNotEmpty &&
            _autoNlRetriedPages.add(index)) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) {
              _vm.ensureEhPageResolved(index, forceNlReload: true);
            }
          });
        }
      },
      fit: _vm.mode == ReaderMode.webtoon ? BoxFit.fitWidth : BoxFit.contain,
      errorBuilder: (_, err, retry) {
        return SizedBox(
          height: 280,
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.broken_image_outlined, color: cs.error, size: 40),
                const SizedBox(height: MD3Spacing.space100),
                Text(
                  '加载失败: $err',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context)
                      .textTheme
                      .bodySmall
                      ?.copyWith(color: mutedWhite),
                ),
                const SizedBox(height: MD3Spacing.space125),
                Wrap(
                  spacing: MD3Spacing.space100,
                  children: [
                    FluidButton(
                      label: '重试',
                      size: FluidButtonSize.compact,
                      variant: FluidButtonVariant.tonal,
                      onPressed: retry,
                    ),
                    if (page.skipHathKey != null)
                      FluidButton(
                        label: '切换 nl 节点',
                        size: FluidButtonSize.compact,
                        variant: FluidButtonVariant.outlined,
                        onPressed: () =>
                            _vm.ensureEhPageResolved(index, forceNlReload: true),
                      ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildReaderBody() {
    if (_vm.isLoadingChapter) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_vm.error != null && _vm.pages.isEmpty) {
      return AsyncStatePlaceholder(
        isLoading: false,
        error: _vm.error,
        isEmpty: true,
        onRetry: _vm.init,
      );
    }
    if (_vm.pages.isEmpty) {
      return Center(
        child: Text(
          '本章节暂无图片',
          style: TextStyle(color: Colors.white.withValues(alpha: 0.78)),
        ),
      );
    }

    switch (_vm.mode) {
      case ReaderMode.webtoon:
        return _ReaderZoomViewport(
          isWebtoon: true,
          onTapUp: _handleTapPosition,
          onZoomedSingleTap: () => setState(() => _showHud = !_showHud),
          child: ListView.builder(
            controller: _webtoonScrollController,
            padding: const EdgeInsets.symmetric(vertical: 48),
            itemCount: _vm.pages.length,
            itemBuilder: (_, index) => GestureDetector(
              behavior: HitTestBehavior.opaque,
              onLongPress: () => _saveOriginalImageForPage(index),
              child: _buildSinglePageWidget(index),
            ),
          ),
        );

      case ReaderMode.rtlPaged:
      case ReaderMode.ltrPaged:
        return PageView.builder(
          controller: _pageController,
          reverse: _vm.mode == ReaderMode.rtlPaged,
          itemCount: _vm.pages.length,
          onPageChanged: _vm.onPageChanged,
          itemBuilder: (_, index) {
            return _ReaderZoomViewport(
              isWebtoon: false,
              onTapUp: _handleTapPosition,
              onZoomedSingleTap: () => setState(() => _showHud = !_showHud),
              onLongPress: () => _saveOriginalImageForPage(index),
              onWheelNextPage: () => _turnPage(1),
              onWheelPreviousPage: () => _turnPage(-1),
              child: Center(child: _buildSinglePageWidget(index)),
            );
          },
        );

      case ReaderMode.doublePage:
        final spreadCount = (_vm.pages.length / 2).ceil();
        return PageView.builder(
          controller: _pageController,
          itemCount: spreadCount,
          onPageChanged: (spreadIndex) => _vm.onPageChanged(spreadIndex * 2),
          itemBuilder: (_, spreadIndex) {
            final first = spreadIndex * 2;
            final second = first + 1;
            return _ReaderZoomViewport(
              isWebtoon: false,
              onTapUp: _handleTapPosition,
              onZoomedSingleTap: () => setState(() => _showHud = !_showHud),
              onWheelNextPage: () => _turnPage(1),
              onWheelPreviousPage: () => _turnPage(-1),
              child: Row(
                children: [
                  Expanded(
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onLongPress: () => _saveOriginalImageForPage(first),
                      child: Center(child: _buildSinglePageWidget(first)),
                    ),
                  ),
                  if (second < _vm.pages.length)
                    Expanded(
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onLongPress: () => _saveOriginalImageForPage(second),
                        child: Center(child: _buildSinglePageWidget(second)),
                      ),
                    )
                  else
                    const Expanded(child: SizedBox.shrink()),
                ],
              ),
            );
          },
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final brightness = widget.deps.store.readerBrightness;
    final hudDuration = MD3Motion.resolveDuration(
      context,
      MD3Duration.short3,
    );
    final hudCurve = MD3Motion.resolveCurve(context, MD3Easing.fastEffects);
    final isWide =
        !Md3Breakpoints.ofWidth(MediaQuery.sizeOf(context).width).isCompact;

    return Focus(
      focusNode: _focusNode,
      autofocus: true,
      onKeyEvent: _handleKeyEvent,
      child: ListenableBuilder(
        listenable: _vm,
        builder: (context, _) {
          final total = _vm.pages.length;
          final current = total == 0 ? 0 : (_vm.currentPageIndex + 1).clamp(1, total);
          final bottomHudContent = SafeArea(
            top: false,
            bottom: !isWide,
            child: Padding(
              padding: EdgeInsetsDirectional.fromSTEB(
                isWide ? MD3Spacing.space200 : MD3Spacing.space150,
                MD3Spacing.space100,
                isWide ? MD3Spacing.space200 : MD3Spacing.space150,
                MD3Spacing.space100,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (total > 1)
                    Row(
                      children: [
                        Text(
                          '$current',
                          style: Md3Typography.tabularFigures(
                            theme.textTheme.labelMedium,
                          ),
                        ),
                        Expanded(
                          child: Directionality(
                            textDirection: _vm.mode == ReaderMode.rtlPaged
                                ? TextDirection.rtl
                                : TextDirection.ltr,
                            child: Slider(
                              value: current.toDouble(),
                              min: 1,
                              max: total.toDouble(),
                              divisions: total > 1 ? total - 1 : 1,
                              label: '$current / $total',
                              onChanged: (v) => _jumpToPage(v.round() - 1),
                            ),
                          ),
                        ),
                        Text(
                          '$total',
                          style: Md3Typography.tabularFigures(
                            theme.textTheme.labelMedium,
                          ),
                        ),
                      ],
                    ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      TextButton.icon(
                        onPressed:
                            _vm.hasPrevChapter ? _vm.goToPrevChapter : null,
                        icon: const Icon(Icons.skip_previous_rounded),
                        label: const Text('上一话'),
                      ),
                      if (_vm.chapters.length > 1)
                        TextButton.icon(
                          onPressed: _showChapterPicker,
                          icon: const Icon(Icons.list_rounded),
                          label: const Text('章节'),
                        ),
                      TextButton.icon(
                        onPressed:
                            _vm.hasNextChapter ? _vm.goToNextChapter : null,
                        icon: const Icon(Icons.skip_next_rounded),
                        label: const Text('下一话'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );

          final eyeCareEnabled = widget.deps.store.readerEyeCareEnabled;
          final eyeCareTint = Color.lerp(
            Colors.white,
            const Color(0xFFFFCF8B),
            widget.deps.store.readerEyeCareStrength,
          )!;
          final readerBody = _buildReaderBody();

          return Scaffold(
            backgroundColor: Colors.black,
            body: GlassBudgetScope(
              maxNestedDepth: 1,
              child: Stack(
                children: [
                  if (eyeCareEnabled)
                    ColorFiltered(
                      key: const Key('reader_eye_care_filter'),
                      colorFilter: ColorFilter.mode(
                        eyeCareTint,
                        BlendMode.multiply,
                      ),
                      child: readerBody,
                    )
                  else
                    readerBody,

                  // Software brightness dimmer overlay
                  if (brightness < 0.99)
                    IgnorePointer(
                      child: ColoredBox(
                        color: Colors.black.withValues(alpha: 1.0 - brightness),
                      ),
                    ),

                  // Top HUD bar (single-layer GPU glass + RepaintBoundary)
                  AnimatedPositionedDirectional(
                    duration: hudDuration,
                    curve: hudCurve,
                    top: _showHud ? 0 : -110,
                    start: 0,
                    end: 0,
                    child: RepaintBoundary(
                      child: SurfaceCard(
                        enableGlass: true,
                        level: MD3SurfaceLevel.level2,
                        cornerRadius: MD3Radius.none,
                        borderSide: BorderSide(
                          color: cs.outlineVariant.withValues(alpha: 0.30),
                          width: 0.6,
                        ),
                        padding: EdgeInsetsDirectional.zero,
                        child: SafeArea(
                          bottom: false,
                          child: SizedBox(
                            height: 56,
                            child: Row(
                              children: [
                                IconButton(
                                  onPressed: () => Navigator.of(context).pop(),
                                  icon: const Icon(Icons.arrow_back_rounded),
                                ),
                                Expanded(
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        _vm.currentChapter?.title ??
                                            widget.summary.title,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: Md3Typography.emphasized(
                                          theme.textTheme.titleSmall,
                                        ),
                                      ),
                                      Text(
                                        '${_vm.mode.label} · $current / $total',
                                        style: theme.textTheme.labelSmall
                                            ?.copyWith(
                                              color: cs.onSurfaceVariant,
                                            )
                                            .tabular,
                                      ),
                                    ],
                                  ),
                                ),
                                IconButton(
                                  key: const Key('reader_eye_care_toggle'),
                                  tooltip: eyeCareEnabled
                                      ? '关闭护眼暖色滤镜'
                                      : '开启护眼暖色滤镜',
                                  onPressed: () =>
                                      widget.deps.store.setReaderEyeCareEnabled(
                                        !eyeCareEnabled,
                                      ),
                                  icon: Icon(
                                    eyeCareEnabled
                                        ? Icons.wb_sunny_rounded
                                        : Icons.wb_sunny_outlined,
                                    color: eyeCareEnabled ? cs.primary : null,
                                  ),
                                ),
                                IconButton(
                                  key: const Key('reader_image_search_button'),
                                  tooltip: '识图当前页',
                                  onPressed: _vm.pages.isEmpty
                                      ? null
                                      : _openCurrentPageImageSearch,
                                  icon: const Icon(Icons.image_search_rounded),
                                ),
                                IconButton(
                                  tooltip: '阅读设置',
                                  onPressed: _showReaderSettingsSheet,
                                  icon: const Icon(Icons.tune_rounded),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),

                  // Bottom HUD bar (floating glass pill on wide screens, docked on compact)
                  AnimatedPositionedDirectional(
                    duration: hudDuration,
                    curve: hudCurve,
                    bottom: _showHud ? 0 : -160,
                    start: 0,
                    end: 0,
                    child: RepaintBoundary(
                      child: isWide
                          ? SafeArea(
                              top: false,
                              child: Center(
                                child: ConstrainedBox(
                                  constraints:
                                      const BoxConstraints(maxWidth: 680),
                                  child: Padding(
                                    padding: const EdgeInsetsDirectional.only(
                                      bottom: MD3Spacing.space200,
                                    ),
                                    child: SurfaceCard(
                                      enableGlass: true,
                                      level: MD3SurfaceLevel.level3,
                                      restingElevation: 2,
                                      cornerRadius: MD3Radius.extraLarge,
                                      padding: EdgeInsetsDirectional.zero,
                                      child: bottomHudContent,
                                    ),
                                  ),
                                ),
                              ),
                            )
                          : SurfaceCard(
                              enableGlass: true,
                              level: MD3SurfaceLevel.level2,
                              cornerRadius: MD3Radius.none,
                              borderSide: BorderSide(
                                color: cs.outlineVariant.withValues(alpha: 0.30),
                                width: 0.6,
                              ),
                              padding: EdgeInsetsDirectional.zero,
                              child: bottomHudContent,
                            ),
                    ),
                  ),

                  // Subtle always-on corner page badge when HUD is hidden
                  if (!_showHud && total > 0)
                    PositionedDirectional(
                      end: MD3Spacing.space150,
                      bottom: MD3Spacing.space150,
                      child: IgnorePointer(
                        child: Container(
                          padding: const EdgeInsetsDirectional.symmetric(
                            horizontal: MD3Spacing.space150,
                            vertical: MD3Spacing.space50,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.62),
                            borderRadius: BorderRadius.circular(
                              MD3Radius.medium,
                            ),
                          ),
                          child: Text(
                            '$current / $total',
                            style: Md3Typography.emphasized(
                              theme.textTheme.labelMedium?.copyWith(
                                color: Colors.white,
                              ),
                            )?.tabular,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Wraps reader content so plain mouse wheel scrolls webtoon / flips pages
/// instead of zooming, while double-tap, pinch, and `Ctrl + Wheel` zoom cleanly.
class _ReaderZoomViewport extends StatefulWidget {
  const _ReaderZoomViewport({
    required this.isWebtoon,
    required this.child,
    this.onTapUp,
    this.onZoomedSingleTap,
    this.onLongPress,
    this.onWheelNextPage,
    this.onWheelPreviousPage,
  });

  final bool isWebtoon;
  final Widget child;
  final ValueChanged<TapUpDetails>? onTapUp;
  final VoidCallback? onZoomedSingleTap;
  final VoidCallback? onLongPress;
  final VoidCallback? onWheelNextPage;
  final VoidCallback? onWheelPreviousPage;

  @override
  State<_ReaderZoomViewport> createState() => _ReaderZoomViewportState();
}

class _ReaderZoomViewportState extends State<_ReaderZoomViewport>
    with SingleTickerProviderStateMixin {
  final TransformationController _transformController =
      TransformationController();
  late final AnimationController _zoomAnimController = AnimationController(
    vsync: this,
  );
  Animation<Matrix4>? _zoomAnimation;
  final Set<int> _activeTouchPointers = {};
  double _currentScale = 1.0;
  int _lastWheelTurnMs = 0;
  Offset? _doubleTapDownPosition;

  @override
  void initState() {
    super.initState();
    _transformController.addListener(_onTransformChanged);
    _zoomAnimController.addListener(_onZoomTick);
  }

  @override
  void dispose() {
    _zoomAnimController.removeListener(_onZoomTick);
    _zoomAnimController.dispose();
    _transformController.removeListener(_onTransformChanged);
    _transformController.dispose();
    super.dispose();
  }

  void _onZoomTick() {
    final anim = _zoomAnimation;
    if (anim != null) {
      _transformController.value = anim.value;
    }
  }

  void _onTransformChanged() {
    final nextScale = _transformController.value.getMaxScaleOnAxis();
    if ((nextScale - _currentScale).abs() > 0.01) {
      setState(() {
        _currentScale = nextScale;
      });
    }
  }

  void _handleDoubleTapDown(TapDownDetails details) {
    _doubleTapDownPosition = details.localPosition;
  }

  void _handleDoubleTap() {
    final currentMatrix = _transformController.value.clone();
    final currentScale = currentMatrix.getMaxScaleOnAxis();
    final size = context.size ?? Size.zero;

    final Matrix4 targetMatrix;
    if (currentScale > 1.05) {
      targetMatrix = Matrix4.identity();
    } else {
      const double targetScale = 2.5;
      final focal =
          _doubleTapDownPosition ??
          (size.isEmpty ? Offset.zero : size.center(Offset.zero));
      final tx = focal.dx * (1.0 - targetScale);
      final ty = focal.dy * (1.0 - targetScale);
      final zoomed = Matrix4.translationValues(tx, ty, 0.0)
        ..multiply(Matrix4.diagonal3Values(targetScale, targetScale, 1.0));
      if (!size.isEmpty) {
        final storage = zoomed.storage;
        storage[12] = storage[12].clamp(
          size.width * (1.0 - targetScale),
          0.0,
        );
        storage[13] = storage[13].clamp(
          size.height * (1.0 - targetScale),
          0.0,
        );
      }
      targetMatrix = zoomed;
    }

    final duration = MD3Motion.resolveDuration(context, MD3Duration.medium1);
    if (duration == Duration.zero) {
      _transformController.value = targetMatrix;
      return;
    }
    final curve = MD3Motion.resolveCurve(
      context,
      MD3Easing.emphasizedDecelerate,
    );
    _zoomAnimController.duration = duration;
    _zoomAnimation = Matrix4Tween(
      begin: currentMatrix,
      end: targetMatrix,
    ).animate(CurvedAnimation(parent: _zoomAnimController, curve: curve));
    _zoomAnimController.forward(from: 0.0);
  }

  void _handleSingleTapUp(TapUpDetails details) {
    if (_transformController.value.getMaxScaleOnAxis() > 1.05) {
      widget.onZoomedSingleTap?.call();
      return;
    }
    widget.onTapUp?.call(details);
  }

  void _onPointerDown(PointerDownEvent event) {
    if (_zoomAnimController.isAnimating) {
      _zoomAnimController.stop();
    }
    if (event.kind == PointerDeviceKind.touch ||
        event.kind == PointerDeviceKind.stylus) {
      setState(() {
        _activeTouchPointers.add(event.pointer);
      });
    }
  }

  void _onPointerEnd(int pointer) {
    if (_activeTouchPointers.remove(pointer)) {
      setState(() {});
    }
  }

  void _onPointerSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent) return;
    final dy = event.scrollDelta.dy;
    if (dy.abs() < 0.1) return;

    if (_zoomAnimController.isAnimating) {
      _zoomAnimController.stop();
    }

    final isCtrl = HardwareKeyboard.instance.isControlPressed;
    final size = context.size ?? Size.zero;

    if (isCtrl) {
      final currentMatrix = _transformController.value.clone();
      final currentScale = currentMatrix.getMaxScaleOnAxis();
      final factor = dy < 0 ? 1.15 : (1.0 / 1.15);
      final nextScale = (currentScale * factor).clamp(1.0, 4.0);
      if (nextScale <= 1.01) {
        _transformController.value = Matrix4.identity();
        return;
      }
      final ratio = nextScale / currentScale;
      final focal = event.localPosition;
      final deltaMatrix = Matrix4.translationValues(
        focal.dx * (1.0 - ratio),
        focal.dy * (1.0 - ratio),
        0.0,
      )..multiply(Matrix4.diagonal3Values(ratio, ratio, 1.0));
      final updated = deltaMatrix..multiply(currentMatrix);
      if (!size.isEmpty) {
        final minTx = size.width * (1.0 - nextScale);
        final minTy = size.height * (1.0 - nextScale);
        final storage = updated.storage;
        storage[12] = storage[12].clamp(minTx, 0.0);
        storage[13] = storage[13].clamp(minTy, 0.0);
      }
      _transformController.value = updated;
      return;
    }

    if (widget.isWebtoon) {
      // Plain wheel in webtoon mode belongs to the ListView scroller.
      return;
    }

    final currentScale = _transformController.value.getMaxScaleOnAxis();
    if (currentScale > 1.02) {
      if (!size.isEmpty) {
        final updated = _transformController.value.clone();
        final storage = updated.storage;
        final minTy = size.height * (1.0 - currentScale);
        storage[13] = (storage[13] - dy).clamp(minTy, 0.0);
        _transformController.value = updated;
      }
      return;
    }

    final nowMs = DateTime.now().millisecondsSinceEpoch;
    if (nowMs - _lastWheelTurnMs < 140) return;
    _lastWheelTurnMs = nowMs;
    if (dy > 0) {
      widget.onWheelNextPage?.call();
    } else {
      widget.onWheelPreviousPage?.call();
    }
  }

  @override
  Widget build(BuildContext context) {
    final isPinching = _activeTouchPointers.length >= 2;
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTapUp: _handleSingleTapUp,
      onDoubleTapDown: _handleDoubleTapDown,
      onDoubleTap: _handleDoubleTap,
      onLongPress: widget.onLongPress,
      child: Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: _onPointerDown,
        onPointerUp: (e) => _onPointerEnd(e.pointer),
        onPointerCancel: (e) => _onPointerEnd(e.pointer),
        onPointerSignal: _onPointerSignal,
        child: InteractiveViewer(
          transformationController: _transformController,
          minScale: 1.0,
          maxScale: 4.0,
          scaleEnabled: isPinching,
          panEnabled: isPinching || _currentScale > 1.02,
          child: widget.child,
        ),
      ),
    );
  }
}
