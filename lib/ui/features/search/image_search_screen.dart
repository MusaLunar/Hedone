import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/app_dependencies.dart';
import '../../../core/theme/md3_tokens.dart';
import '../../../core/utils/local_image_picker.dart';
import '../../../data/services/image_search_service.dart';
import '../../../domain/models/comic_item.dart';
import '../../../domain/models/comic_source.dart';
import '../../prism/aura_components.dart';
import '../../widgets/jm_descrambled_image.dart';
import '../detail/comic_detail_screen.dart';
import '../settings/settings_screen.dart';

/// Unified multi-engine reverse image search workbench (SauceNAO, trace.moe,
/// ascii2d, iqdb + external browser search helpers) with Hedone deep linking.
class ImageSearchScreen extends StatefulWidget {
  const ImageSearchScreen({
    super.key,
    required this.deps,
    this.initialInput,
    this.initialImageLoader,
    this.onSearchTag,
    this.onSearchScope,
    this.onOpenSettings,
  });

  final AppDependencies deps;
  final ImageSearchInput? initialInput;
  final Future<ImageSearchInput> Function()? initialImageLoader;
  final void Function(ComicSource source, String tagQuery)? onSearchTag;
  final void Function(SourceScope scope, String query)? onSearchScope;
  final VoidCallback? onOpenSettings;

  @override
  State<ImageSearchScreen> createState() => _ImageSearchScreenState();
}

class _ImageSearchScreenState extends State<ImageSearchScreen> {
  static final List<ImageSearchEngine> _inAppEngines = ImageSearchEngine.values
      .where((e) => e.inAppSupported)
      .toList();
  static final List<ImageSearchEngine> _externalEngines = ImageSearchEngine.values
      .where((e) => !e.inAppSupported)
      .toList();

  late final ImageSearchService _service;
  late final TextEditingController _urlController;

  final Set<ImageSearchEngine> _selectedEngines = _inAppEngines.toSet();
  final Map<ImageSearchEngine, ImageSearchEngineResult> _results = {};

  ImageSearchInput? _input;
  bool _preparingInitial = false;
  String? _initialError;
  String? _savedTempPath;
  int _searchSeq = 0;

  @override
  void initState() {
    super.initState();
    _service = ImageSearchService(deps: widget.deps);
    _urlController = TextEditingController(
      text: widget.initialInput?.imageUrl ?? '',
    );

    if (widget.initialInput != null) {
      _input = widget.initialInput;
      _savedTempPath = widget.initialInput?.localFilePath;
      if (_input!.isValid) {
        _startSearch(skipPreSetState: true);
      }
    } else if (widget.initialImageLoader != null) {
      _preparingInitial = true;
      unawaited(_loadInitialFromDelegate());
    }
  }

  @override
  void dispose() {
    _urlController.dispose();
    super.dispose();
  }

  Future<void> _loadInitialFromDelegate() async {
    try {
      final loaded = await widget.initialImageLoader!();
      if (!mounted) return;
      setState(() {
        _input = loaded;
        _preparingInitial = false;
        _initialError = null;
        _savedTempPath = loaded.localFilePath;
        if (loaded.hasUrl) {
          _urlController.text = loaded.imageUrl!;
        }
      });
      _startSearch();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _preparingInitial = false;
        _initialError = '准备识图图片失败：$e';
      });
    }
  }

  Future<void> _pickLocalImage() async {
    final picked = await LocalImagePicker.pickImage();
    if (!mounted || picked == null) return;
    setState(() {
      _input = ImageSearchInput(
        bytes: picked.bytes,
        fileName: picked.fileName,
        localFilePath: picked.filePath,
        sourceLabel: '本地图片 · ${picked.fileName}',
        isPublicDirectUrl: false,
      );
      _savedTempPath = picked.filePath;
      _initialError = null;
      _urlController.clear();
      _results.clear();
    });
  }

  void _applyUrlInput() {
    final raw = _urlController.text.trim();
    if (raw.isEmpty ||
        (!raw.startsWith('http://') && !raw.startsWith('https://'))) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('请输入以 http:// 或 https:// 开头的图片 URL')),
      );
      return;
    }
    setState(() {
      _input = ImageSearchInput(
        imageUrl: raw,
        sourceLabel: '图片链接',
        isPublicDirectUrl: true,
      );
      _savedTempPath = null;
      _initialError = null;
      _results.clear();
    });
  }

  void _clearInput() {
    setState(() {
      _input = null;
      _savedTempPath = null;
      _initialError = null;
      _urlController.clear();
      _results.clear();
    });
  }

  void _startSearch({bool skipPreSetState = false}) {
    final activeInput = _input;
    if (activeInput == null || !activeInput.isValid) {
      if (!skipPreSetState && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('请先选择本地图片或输入图片 URL')),
        );
      }
      return;
    }
    if (_selectedEngines.isEmpty) {
      if (!skipPreSetState && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('请至少选择一个应用内识图引擎')),
        );
      }
      return;
    }

    final seq = ++_searchSeq;
    _results.clear();
    for (final engine in _selectedEngines) {
      _results[engine] = ImageSearchEngineResult(
        engine: engine,
        status: ImageSearchStatus.loading,
        browserFallbackUrl: ImageSearchService.buildExternalSearchUrl(
          engine,
          publicImageUrl:
              activeInput.isPublicDirectUrl ? activeInput.imageUrl : null,
        ),
      );
    }

    if (!skipPreSetState && mounted) {
      setState(() {});
    }

    for (final engine in _selectedEngines) {
      unawaited(_runSingleEngine(engine, activeInput, seq));
    }
  }

  Future<void> _runSingleEngine(
    ImageSearchEngine engine,
    ImageSearchInput input,
    int seq, {
    bool setLoading = false,
  }) async {
    if (setLoading && mounted) {
      setState(() {
        _results[engine] = ImageSearchEngineResult(
          engine: engine,
          status: ImageSearchStatus.loading,
          browserFallbackUrl: ImageSearchService.buildExternalSearchUrl(
            engine,
            publicImageUrl: input.isPublicDirectUrl ? input.imageUrl : null,
          ),
        );
      });
    }
    final res = await _service.searchEngine(engine, input);
    if (!mounted || seq != _searchSeq) return;
    setState(() {
      _results[engine] = res;
    });
  }

  Future<String?> _ensureTempImageSaved({bool copyPath = false}) async {
    final input = _input;
    if (input == null || !input.hasBytes) return null;
    if (_savedTempPath != null && await File(_savedTempPath!).exists()) {
      if (copyPath && mounted) {
        await Clipboard.setData(ClipboardData(text: _savedTempPath!));
      }
      return _savedTempPath;
    }
    final file = await _service.saveTempImage(
      input.bytes!,
      fileName: input.fileName,
    );
    if (!mounted) return file.path;
    setState(() {
      _savedTempPath = file.path;
    });
    if (copyPath) {
      await Clipboard.setData(ClipboardData(text: file.path));
    }
    return file.path;
  }

  Future<void> _openExternalEngine(ImageSearchEngine engine) async {
    final input = _input;
    final targetUrl = ImageSearchService.buildExternalSearchUrl(
      engine,
      publicImageUrl:
          (input != null && input.isPublicDirectUrl) ? input.imageUrl : null,
    );

    if (input != null && input.hasBytes && !input.isPublicDirectUrl) {
      final path = await _ensureTempImageSaved(copyPath: true);
      if (mounted && path != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('已保存待传图片并复制路径：$path')),
        );
      }
    }

    await _launchExternalUrl(targetUrl);
  }

  Future<void> _launchExternalUrl(String rawUrl) async {
    final uri = Uri.tryParse(rawUrl);
    var launched = false;
    if (uri != null) {
      try {
        launched = await launchUrl(uri, mode: LaunchMode.externalApplication);
      } catch (_) {
        launched = false;
      }
    }
    if (!launched && mounted) {
      await Clipboard.setData(ClipboardData(text: rawUrl));
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('已复制链接到剪贴板：$rawUrl')),
      );
    }
  }

  void _openEhGallery(ImageSearchMatch match) {
    final eh = match.ehLink;
    if (eh == null) return;
    final summary = ComicSummary(
      id: eh.gid,
      token: eh.token,
      source: ComicSource.ehentai,
      title: match.title,
      coverUrl: match.thumbnailUrl,
      author: match.author,
      isExHentai: eh.isExHentai || widget.deps.store.ehUseExHentai,
    );
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ComicDetailScreen(
          deps: widget.deps,
          summary: summary,
          onSearchTag: widget.onSearchTag,
          onSearchScope: widget.onSearchScope,
          onOpenSettings: widget.onOpenSettings,
        ),
      ),
    );
  }

  void _openJmAlbum(ImageSearchMatch match) {
    final jmId = match.jmId;
    if (jmId == null || jmId.isEmpty) return;
    final summary = ComicSummary(
      id: jmId,
      source: ComicSource.jmcomic,
      title: match.title.isNotEmpty ? match.title : 'JM$jmId',
      coverUrl: widget.deps.jmRepo.coverUrl(jmId),
      author: match.author,
    );
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ComicDetailScreen(
          deps: widget.deps,
          summary: summary,
          onSearchTag: widget.onSearchTag,
          onSearchScope: widget.onSearchScope,
          onOpenSettings: widget.onOpenSettings,
        ),
      ),
    );
  }

  void _searchTitleAcrossSources(String query) {
    final q = query.trim();
    if (q.isEmpty) return;
    if (widget.onSearchScope != null) {
      Navigator.of(context).popUntil((route) => route.isFirst);
      widget.onSearchScope!(SourceScope.all, q);
    } else if (widget.onSearchTag != null) {
      Navigator.of(context).popUntil((route) => route.isFirst);
      widget.onSearchTag!(ComicSource.jmcomic, q);
    } else {
      Navigator.of(context).pop(q);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final pageMargin = Md3Breakpoints.pageMargin(MediaQuery.sizeOf(context).width);
    final activeInput = _input;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          '以图搜本',
          style: Md3Typography.emphasized(theme.textTheme.titleLarge),
        ),
        actions: [
          IconButton(
            tooltip: 'SauceNAO API Key 设置',
            onPressed: () => showSauceNaoApiKeyDialog(context, widget.deps),
            icon: const Icon(Icons.key_rounded),
          ),
        ],
      ),
      body: ListView(
        padding: EdgeInsetsDirectional.fromSTEB(
          pageMargin,
          MD3Spacing.space100,
          pageMargin,
          MD3Spacing.space400,
        ),
        children: [
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 880),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildInputCard(theme, cs, activeInput),
                  const SizedBox(height: MD3Spacing.space200),
                  PageSection(
                    title: '应用内直连识图',
                    subtitle: '支持上传图片字节或 URL，自动提取 E-Hentai 链接与标题关键词',
                    child: SurfaceCard(
                      level: MD3SurfaceLevel.level1,
                      padding: const EdgeInsetsDirectional.all(
                        MD3Spacing.space150,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Wrap(
                            spacing: MD3Spacing.space100,
                            runSpacing: MD3Spacing.space75,
                            children: _inAppEngines.map((engine) {
                              final selected =
                                  _selectedEngines.contains(engine);
                              return FilterChip(
                                selected: selected,
                                label: Text(engine.displayName),
                                onSelected: (v) {
                                  setState(() {
                                    if (v) {
                                      _selectedEngines.add(engine);
                                    } else {
                                      _selectedEngines.remove(engine);
                                    }
                                  });
                                },
                              );
                            }).toList(),
                          ),
                          const SizedBox(height: MD3Spacing.space150),
                          FluidButton(
                            key: const Key('image_search_start_button'),
                            label: '开始识图',
                            icon: Icons.image_search_rounded,
                            expanded: true,
                            onPressed: activeInput != null && activeInput.isValid
                                ? () => _startSearch()
                                : null,
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (_results.isNotEmpty) ...[
                    const SizedBox(height: MD3Spacing.space200),
                    for (final engine in _inAppEngines)
                      if (_results.containsKey(engine)) ...[
                        _buildEngineResultCard(
                          theme,
                          cs,
                          _results[engine]!,
                        ),
                        const SizedBox(height: MD3Spacing.space150),
                      ],
                  ],
                  const SizedBox(height: MD3Spacing.space100),
                  PageSection(
                    title: '外部浏览器识图站点',
                    subtitle: '有公开图片 URL 时直接携带链接搜索；本地或加密图片会先保存临时文件供上传',
                    child: SurfaceCard(
                      level: MD3SurfaceLevel.level1,
                      padding: const EdgeInsetsDirectional.all(
                        MD3Spacing.space150,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Wrap(
                            spacing: MD3Spacing.space100,
                            runSpacing: MD3Spacing.space100,
                            children: _externalEngines.map((engine) {
                              return FluidButton(
                                key: Key('external_engine_${engine.name}'),
                                label: engine.displayName,
                                icon: Icons.open_in_new_rounded,
                                variant: FluidButtonVariant.tonal,
                                size: FluidButtonSize.compact,
                                onPressed: () => _openExternalEngine(engine),
                              );
                            }).toList(),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildInputCard(
    ThemeData theme,
    ColorScheme cs,
    ImageSearchInput? activeInput,
  ) {
    Widget previewBox;
    if (_preparingInitial) {
      previewBox = const Center(child: CircularProgressIndicator());
    } else if (_initialError != null) {
      previewBox = Center(
        child: Padding(
          padding: const EdgeInsetsDirectional.all(MD3Spacing.space100),
          child: Text(
            _initialError!,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall?.copyWith(color: cs.error),
          ),
        ),
      );
    } else if (activeInput != null &&
        activeInput.hasBytes &&
        ImageSearchService.hasValidImageBytes(activeInput.bytes!)) {
      previewBox = Image.memory(
        activeInput.bytes!,
        fit: BoxFit.contain,
        gaplessPlayback: true,
      );
    } else if (activeInput != null && activeInput.hasUrl) {
      previewBox = HedoneImage(
        url: activeInput.imageUrl!,
        httpClient: widget.deps.httpClient,
        fit: BoxFit.contain,
      );
    } else {
      previewBox = Padding(
        padding: const EdgeInsetsDirectional.all(MD3Spacing.space75),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.add_photo_alternate_outlined,
              size: 28,
              color: cs.onSurfaceVariant,
            ),
            const SizedBox(height: MD3Spacing.space50),
            Flexible(
              child: Text(
                '选择图片或 URL',
                textAlign: TextAlign.center,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: cs.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ),
      );
    }

    return SurfaceCard(
      level: MD3SurfaceLevel.level1,
      padding: const EdgeInsetsDirectional.all(MD3Spacing.space150),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: MD3Spacing.space150,
            runSpacing: MD3Spacing.space150,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              ClipRSuperellipse(
                borderRadius: BorderRadius.circular(MD3Radius.medium),
                child: Container(
                  width: 112,
                  height: 140,
                  color: cs.surfaceContainerHighest.withValues(alpha: 0.45),
                  child: previewBox,
                ),
              ),
              ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 180, maxWidth: 640),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (activeInput != null && activeInput.sourceLabel.isNotEmpty)
                      Padding(
                        padding: const EdgeInsetsDirectional.only(
                          bottom: MD3Spacing.space75,
                        ),
                        child: StatusBadge(
                          label: activeInput.sourceLabel,
                          tone: AuraStatusTone.info,
                        ),
                      ),
                    if (activeInput != null && activeInput.hasBytes)
                      Padding(
                        padding: const EdgeInsetsDirectional.only(
                          bottom: MD3Spacing.space75,
                        ),
                        child: Text(
                          '图片体积：${(activeInput.bytes!.length / 1024).toStringAsFixed(1)} KB',
                          style: Md3Typography.tabularFigures(
                            theme.textTheme.bodySmall?.copyWith(
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ),
                    Wrap(
                      spacing: MD3Spacing.space100,
                      runSpacing: MD3Spacing.space75,
                      children: [
                        FluidButton(
                          key: const Key('image_search_pick_local'),
                          label: '本地选图',
                          icon: Icons.folder_open_rounded,
                          variant: FluidButtonVariant.tonal,
                          size: FluidButtonSize.compact,
                          onPressed: _pickLocalImage,
                        ),
                        if (activeInput != null && activeInput.hasBytes)
                          FluidButton(
                            key: const Key('image_search_save_temp'),
                            label: '保存临时图片',
                            icon: Icons.save_alt_rounded,
                            variant: FluidButtonVariant.outlined,
                            size: FluidButtonSize.compact,
                            onPressed: () async {
                              final path = await _ensureTempImageSaved(
                                copyPath: true,
                              );
                              if (mounted && path != null) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text('已保存并复制路径：$path'),
                                  ),
                                );
                              }
                            },
                          ),
                        if (activeInput != null)
                          FluidButton(
                            label: '清空',
                            icon: Icons.close_rounded,
                            variant: FluidButtonVariant.ghost,
                            size: FluidButtonSize.compact,
                            onPressed: _clearInput,
                          ),
                      ],
                    ),
                    if (_savedTempPath != null) ...[
                      const SizedBox(height: MD3Spacing.space75),
                      Text(
                        '临时文件：$_savedTempPath',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: MD3Spacing.space125),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: TextField(
                  key: const Key('image_search_url_input'),
                  controller: _urlController,
                  decoration: const InputDecoration(
                    labelText: '或输入图片直链 URL',
                    hintText: 'https://...',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  onSubmitted: (_) => _applyUrlInput(),
                ),
              ),
              const SizedBox(width: MD3Spacing.space100),
              FluidButton(
                key: const Key('image_search_apply_url'),
                label: '载入',
                variant: FluidButtonVariant.tonal,
                size: FluidButtonSize.medium,
                onPressed: _applyUrlInput,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildEngineResultCard(
    ThemeData theme,
    ColorScheme cs,
    ImageSearchEngineResult result,
  ) {
    final (String badgeText, AuraStatusTone tone) = switch (result.status) {
      ImageSearchStatus.idle => ('待检索', AuraStatusTone.neutral),
      ImageSearchStatus.loading => ('检索中...', AuraStatusTone.info),
      ImageSearchStatus.success => (
          '命中 ${result.matches.length} 条',
          AuraStatusTone.ok,
        ),
      ImageSearchStatus.empty => ('无匹配', AuraStatusTone.neutral),
      ImageSearchStatus.blockedChallenge => ('需要人机验证', AuraStatusTone.warning),
      ImageSearchStatus.rateLimited => ('请求配额受限', AuraStatusTone.warning),
      ImageSearchStatus.error => ('请求失败', AuraStatusTone.error),
    };

    return SurfaceCard(
      level: MD3SurfaceLevel.level1,
      padding: const EdgeInsetsDirectional.all(MD3Spacing.space150),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: MD3Spacing.space100,
            runSpacing: MD3Spacing.space75,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Wrap(
                spacing: MD3Spacing.space100,
                runSpacing: MD3Spacing.space50,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    result.engine.displayName,
                    style: Md3Typography.emphasized(theme.textTheme.titleSmall),
                  ),
                  StatusBadge(
                    label: badgeText,
                    tone: tone,
                    livePulse: false,
                  ),
                ],
              ),
              Wrap(
                spacing: MD3Spacing.space75,
                runSpacing: MD3Spacing.space50,
                children: [
                  if (result.status != ImageSearchStatus.loading)
                    FluidButton(
                      label: '重试',
                      size: FluidButtonSize.compact,
                      variant: FluidButtonVariant.ghost,
                      onPressed: _input == null
                          ? null
                          : () => _runSingleEngine(
                                result.engine,
                                _input!,
                                _searchSeq,
                                setLoading: true,
                              ),
                    ),
                  FluidButton(
                    label: '浏览器打开',
                    icon: Icons.open_in_new_rounded,
                    size: FluidButtonSize.compact,
                    variant: FluidButtonVariant.tonal,
                    onPressed: () => _openExternalEngine(result.engine),
                  ),
                ],
              ),
            ],
          ),
          if (result.status == ImageSearchStatus.loading) ...[
            const SizedBox(height: MD3Spacing.space150),
            const Center(child: CircularProgressIndicator(strokeWidth: 2)),
          ] else if (result.message != null && result.matches.isEmpty) ...[
            const SizedBox(height: MD3Spacing.space100),
            Text(
              result.message!,
              style: theme.textTheme.bodySmall?.copyWith(
                color: result.status == ImageSearchStatus.error
                    ? cs.error
                    : cs.onSurfaceVariant,
              ),
            ),
            if (result.engine == ImageSearchEngine.saucenao &&
                result.status == ImageSearchStatus.rateLimited) ...[
              const SizedBox(height: MD3Spacing.space100),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: FluidButton(
                  label: '配置 SauceNAO API Key',
                  icon: Icons.key_rounded,
                  size: FluidButtonSize.compact,
                  variant: FluidButtonVariant.outlined,
                  onPressed: () =>
                      showSauceNaoApiKeyDialog(context, widget.deps),
                ),
              ),
            ],
          ],
          for (final match in result.matches) ...[
            const Divider(height: MD3Spacing.space250),
            _buildMatchItem(theme, cs, match),
          ],
        ],
      ),
    );
  }

  Widget _buildMatchItem(
    ThemeData theme,
    ColorScheme cs,
    ImageSearchMatch match,
  ) {
    final primaryUrl = match.externalUrls.isNotEmpty
        ? match.externalUrls.first
        : null;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (match.thumbnailUrl.isNotEmpty) ...[
          ClipRSuperellipse(
            borderRadius: BorderRadius.circular(MD3Radius.small),
            child: SizedBox(
              width: 72,
              height: 96,
              child: HedoneImage(
                url: match.thumbnailUrl,
                httpClient: widget.deps.httpClient,
                fit: BoxFit.cover,
              ),
            ),
          ),
          const SizedBox(width: MD3Spacing.space125),
        ],
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: MD3Spacing.space75,
                runSpacing: MD3Spacing.space50,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (match.similarity != null)
                    StatusBadge(
                      label: '${match.similarity!.toStringAsFixed(1)}%',
                      tone: match.similarity! >= 80
                          ? AuraStatusTone.ok
                          : AuraStatusTone.info,
                    ),
                  if (match.sourceSite.isNotEmpty)
                    StatusBadge(
                      label: match.sourceSite,
                      tone: AuraStatusTone.neutral,
                    ),
                ],
              ),
              const SizedBox(height: MD3Spacing.space75),
              Text(
                match.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: Md3Typography.emphasized(theme.textTheme.bodyMedium),
              ),
              if (match.author.isNotEmpty || match.extraInfo.isNotEmpty) ...[
                const SizedBox(height: MD3Spacing.space50),
                Text(
                  [
                    if (match.author.isNotEmpty) '作者：${match.author}',
                    if (match.extraInfo.isNotEmpty) match.extraInfo,
                  ].join(' · '),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: cs.onSurfaceVariant,
                  ),
                ),
              ],
              const SizedBox(height: MD3Spacing.space100),
              Wrap(
                spacing: MD3Spacing.space75,
                runSpacing: MD3Spacing.space75,
                children: [
                  if (match.ehLink != null)
                    FluidButton(
                      label: '在 Hedone 中直接打开',
                      icon: Icons.auto_stories_rounded,
                      size: FluidButtonSize.compact,
                      variant: FluidButtonVariant.filled,
                      onPressed: () => _openEhGallery(match),
                    ),
                  if (match.jmId != null)
                    FluidButton(
                      label: '直达 JM${match.jmId}',
                      icon: Icons.bolt_rounded,
                      size: FluidButtonSize.compact,
                      variant: FluidButtonVariant.tonal,
                      onPressed: () => _openJmAlbum(match),
                    ),
                  if (match.suggestedSearchQuery.isNotEmpty)
                    FluidButton(
                      label: '跨源搜索此作品',
                      icon: Icons.travel_explore_rounded,
                      size: FluidButtonSize.compact,
                      variant: FluidButtonVariant.tonal,
                      onPressed: () =>
                          _searchTitleAcrossSources(match.suggestedSearchQuery),
                    ),
                  if (primaryUrl != null) ...[
                    FluidButton(
                      label: '打开来源',
                      icon: Icons.open_in_new_rounded,
                      size: FluidButtonSize.compact,
                      variant: FluidButtonVariant.outlined,
                      onPressed: () => _launchExternalUrl(primaryUrl),
                    ),
                    FluidButton(
                      label: '复制链接',
                      icon: Icons.copy_rounded,
                      size: FluidButtonSize.compact,
                      variant: FluidButtonVariant.ghost,
                      onPressed: () async {
                        await Clipboard.setData(ClipboardData(text: primaryUrl));
                        if (!mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('已复制来源链接')),
                        );
                      },
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}
