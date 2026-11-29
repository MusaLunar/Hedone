import 'package:flutter/material.dart';

import '../../core/app_dependencies.dart';
import '../../core/network/eh_network_accelerator.dart';
import '../../core/network/source_route_models.dart';
import '../../core/theme/md3_tokens.dart';
import '../../data/bika/bika_api_service.dart';
import '../../data/jmcomic/jm_api_service.dart';
import '../prism/aura_components.dart';
import 'comic_grid_layout.dart';
import 'jm_descrambled_image.dart';
import 'route_selector_dialog.dart';

/// Unified top-right quick-settings sheet combining grid layout, JMComic routing,
/// CDN image shunt selection, E-Hentai/ExHentai site switching, and full settings access.
Future<void> showQuickSettingsSheet(
  BuildContext context,
  AppDependencies deps, {
  VoidCallback? onOpenSettings,
}) async {
  await showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (sheetCtx) {
      final margin = Md3Breakpoints.pageMargin(MediaQuery.sizeOf(sheetCtx).width);
      final maxHeight = MediaQuery.sizeOf(sheetCtx).height * 0.84;

      return SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxHeight),
          child: SingleChildScrollView(
            padding: EdgeInsetsDirectional.fromSTEB(
              margin,
              0,
              margin,
              MD3Spacing.space300,
            ),
            child: Center(
              widthFactor: 1,
              heightFactor: 1,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 560),
                child: ListenableBuilder(
                  listenable: deps.store,
                  builder: (ctx, _) {
                    final store = deps.store;
                    final theme = Theme.of(ctx);
                    final cs = theme.colorScheme;
                    final ehMode = deps.httpClient.effectiveEhNetworkMode;
                    final (
                      String ehAccBadge,
                      AuraStatusTone ehAccTone,
                      String ehAccSubtitle,
                    ) = switch (ehMode) {
                      EhNetworkMode.proxy => (
                        '代理优先',
                        AuraStatusTone.info,
                        '已配置 HTTP 代理，内置加速自动让渡代理',
                      ),
                      EhNetworkMode.accelerated => (
                        '直连加速',
                        AuraStatusTone.ok,
                        '内置优选 IP + SNI 绕过 / DoH 已生效',
                      ),
                      EhNetworkMode.direct => (
                        '已关闭',
                        AuraStatusTone.neutral,
                        '关闭后按系统默认 DNS 直连请求',
                      ),
                    };

                    return Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                '快捷排版与线路设置',
                                style: Md3Typography.emphasized(
                                  theme.textTheme.titleMedium,
                                ),
                              ),
                            ),
                            StatusBadge(
                              label: gridColumnsLabel(store.gridColumns),
                              tone: AuraStatusTone.info,
                            ),
                          ],
                        ),
                        const SizedBox(height: MD3Spacing.space150),
                        PageSection(
                          title: '网格排版列数',
                          subtitle: '固定 2 至 5 列或按窗口宽度自动适配',
                          child: SurfaceCard(
                            level: MD3SurfaceLevel.level1,
                            padding: const EdgeInsetsDirectional.all(
                              MD3Spacing.space150,
                            ),
                            child: Wrap(
                              spacing: MD3Spacing.space100,
                              runSpacing: MD3Spacing.space100,
                              children: kGridColumnOptions.map((cols) {
                                return ChoiceChip(
                                  selected: store.gridColumns == cols,
                                  label: Text(gridColumnsLabel(cols)),
                                  onSelected: (_) => store.setGridColumns(cols),
                                );
                              }).toList(),
                            ),
                          ),
                        ),
                        const SizedBox(height: MD3Spacing.space200),
                        PageSection(
                          title: '线路与站点切换',
                          child: MotionListSection(
                            children: [
                              ActionTile.navigation(
                                leading: const Icon(Icons.speed_rounded),
                                title: const Text('JMComic API 线路测速'),
                                subtitle: Text(
                                  store.jmApiHost,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                badge: StatusBadge(
                                  label: '图源 ${store.jmImgShunt}',
                                  tone: AuraStatusTone.info,
                                ),
                                onTap: () => showJmHostSpeedDialog(ctx, deps),
                              ),
                              Padding(
                                padding: const EdgeInsetsDirectional.fromSTEB(
                                  MD3Spacing.space200,
                                  MD3Spacing.space150,
                                  MD3Spacing.space200,
                                  MD3Spacing.space150,
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Icon(
                                          Icons.image_outlined,
                                          size: 20,
                                          color: cs.onSurfaceVariant,
                                        ),
                                        const SizedBox(
                                          width: MD3Spacing.space150,
                                        ),
                                        Expanded(
                                          child: Text(
                                            'JMComic 图片 CDN 分流',
                                            style: theme.textTheme.bodyMedium,
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: MD3Spacing.space50),
                                    Text(
                                      store.jmImgHost,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: theme.textTheme.bodySmall?.copyWith(
                                        color: cs.onSurfaceVariant,
                                      ),
                                    ),
                                    const SizedBox(height: MD3Spacing.space100),
                                      Wrap(
                                        spacing: MD3Spacing.space100,
                                        runSpacing: MD3Spacing.space100,
                                        children: const [1, 2, 3, 4].map((shunt) {
                                          return ChoiceChip(
                                            selected: store.jmImgShunt == shunt,
                                            label: Text('图源$shunt'),
                                            onSelected: (_) async {
                                              await store.setJmNetwork(
                                                imgShunt: shunt,
                                              );
                                              await deps.jmApi.syncSetting(
                                                silent: true,
                                              );
                                              clearHedoneImageMemoryCache();
                                            },
                                          );
                                        }).toList(),
                                      ),
                                    ],
                                  ),
                                ),
                                ActionTile.navigation(
                                  leading: const Icon(Icons.network_check_rounded),
                                  title: const Text('图片 CDN 测速与择优'),
                                  subtitle: Text(
                                    '当前图源 ${store.jmImgShunt} · ${store.jmImgHost}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: Md3Typography.tabularFigures(null),
                                  ),
                                  badge: StatusBadge(
                                    label: '图源 ${store.jmImgShunt}',
                                    tone: AuraStatusTone.info,
                                  ),
                                  onTap: () => showJmImgSpeedDialog(ctx, deps),
                                ),
                                Padding(
                                  padding: const EdgeInsetsDirectional.fromSTEB(
                                    MD3Spacing.space200,
                                    MD3Spacing.space150,
                                    MD3Spacing.space200,
                                    MD3Spacing.space150,
                                  ),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Icon(
                                            Icons.pets_outlined,
                                            size: 20,
                                            color: cs.onSurfaceVariant,
                                          ),
                                          const SizedBox(
                                            width: MD3Spacing.space150,
                                          ),
                                          Expanded(
                                            child: Text(
                                              'Bika 哔咔分流与画质',
                                              style: theme.textTheme.bodyMedium,
                                            ),
                                          ),
                                          StatusBadge(
                                            label: '分流 ${store.bikaChannel}',
                                            tone: store.isBikaLoggedIn
                                                ? AuraStatusTone.ok
                                                : AuraStatusTone.neutral,
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: MD3Spacing.space100),
                                      Wrap(
                                        spacing: MD3Spacing.space100,
                                        runSpacing: MD3Spacing.space100,
                                        children: BikaApiService.channels.map((c) {
                                          return ChoiceChip(
                                            selected: store.bikaChannel == c.$1,
                                            label: Text(c.$2),
                                            onSelected: (_) => store.setBikaNetwork(
                                              channel: c.$1,
                                            ),
                                          );
                                        }).toList(),
                                      ),
                                      const SizedBox(height: MD3Spacing.space100),
                                      Wrap(
                                        spacing: MD3Spacing.space100,
                                        runSpacing: MD3Spacing.space100,
                                        children: BikaApiService.imageQualities
                                            .map((q) {
                                          return ChoiceChip(
                                            selected:
                                                store.bikaImageQuality == q.$1,
                                            label: Text(q.$2),
                                            onSelected: (_) {
                                              store.setBikaNetwork(
                                                imageQuality: q.$1,
                                              );
                                              clearHedoneImageMemoryCache();
                                            },
                                          );
                                        }).toList(),
                                      ),
                                      const SizedBox(height: MD3Spacing.space100),
                                      Wrap(
                                        spacing: MD3Spacing.space100,
                                        runSpacing: MD3Spacing.space100,
                                        children: BikaApiService
                                            .imageSwitchHosts
                                            .map((h) {
                                          return ChoiceChip(
                                            selected:
                                                store.bikaImageHost == h.$1,
                                            label: Text(h.$2),
                                            onSelected: (_) {
                                              store.setBikaNetwork(
                                                imageHost: h.$1,
                                              );
                                              clearHedoneImageMemoryCache();
                                            },
                                          );
                                        }).toList(),
                                      ),
                                    ],
                                  ),
                                ),
                                ActionTile.toggle(
                                  leading: const Icon(Icons.visibility_outlined),
                                title: const Text('使用 ExHentai 里站'),
                                subtitle: Text(
                                  store.isEhLoggedIn
                                      ? '已配置账号 Cookie'
                                      : '需先配置 Cookie（含 igneous）',
                                ),
                                badge: StatusBadge(
                                  label: store.ehUseExHentai
                                      ? 'ExHentai'
                                      : 'E-Hentai',
                                  tone: store.ehUseExHentai
                                      ? AuraStatusTone.ok
                                      : AuraStatusTone.neutral,
                                ),
                                value: store.ehUseExHentai,
                                onChanged: (next) {
                                  if (next && !store.isEhLoggedIn) {
                                    Navigator.pop(sheetCtx);
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: const Text(
                                          '请先在设置中配置 E-Hentai Cookie',
                                        ),
                                        action: onOpenSettings != null
                                            ? SnackBarAction(
                                                label: '去设置',
                                                onPressed: onOpenSettings,
                                              )
                                            : null,
                                      ),
                                    );
                                    return;
                                  }
                                  store.setEhUseExHentai(next);
                                },
                              ),
                              ActionTile.toggle(
                                leading: const Icon(Icons.bolt_rounded),
                                title: const Text('E-Hentai 网络加速'),
                                subtitle: Text(ehAccSubtitle),
                                badge: StatusBadge(
                                  label: ehAccBadge,
                                  tone: ehAccTone,
                                ),
                                value: store.ehEnableAcceleration,
                                onChanged: (next) =>
                                    store.setEhAccelerationConfig(
                                  enableAcceleration: next,
                                ),
                              ),
                              ActionTile.navigation(
                                leading: const Icon(
                                  Icons.radar_rounded,
                                ),
                                title: const Text('E-Hentai 线路测速与择优'),
                                subtitle: Text(
                                  store.ehPreferredHosts.isNotEmpty
                                      ? '已固定 ${store.ehPreferredHosts.length} 个优选 IP · 点按测试或切换'
                                      : '测试并择优 e-hentai / exhentai / ehgt 链路',
                                  style: Md3Typography.tabularFigures(null),
                                ),
                                badge: store.ehPreferredHosts.isNotEmpty
                                    ? StatusBadge(
                                        label:
                                            '${store.ehPreferredHosts.length} 固定',
                                        tone: AuraStatusTone.info,
                                      )
                                    : null,
                                onTap: () => showEhAccelerationProbeDialog(
                                  ctx,
                                  deps,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (onOpenSettings != null) ...[
                          const SizedBox(height: MD3Spacing.space200),
                          FluidButton(
                            label: '打开完整设置与账号管理',
                            icon: Icons.settings_outlined,
                            trailingIcon: Icons.chevron_right_rounded,
                            variant: FluidButtonVariant.tonal,
                            expanded: true,
                            onPressed: () {
                              Navigator.pop(sheetCtx);
                              onOpenSettings();
                            },
                          ),
                        ],
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
}

/// Shared JMComic API host latency probe and switching dialog used by both
/// [showQuickSettingsSheet] and the JMComic settings page.
Future<void> showJmHostSpeedDialog(
  BuildContext context,
  AppDependencies deps,
) async {
  await deps.jmApi.refreshHostList(silent: true);
  final hosts = deps.jmApi.availableHosts;
  final results = <String, JmHostSpeedResult?>{
    for (final h in hosts) h: null,
  };
  var completed = false;
  var probeRunId = 0;

  if (!context.mounted) return;
  await showUnifiedRouteSelectorDialog(
    context: context,
    title: 'JMComic 线路测速与切换',
    probingHeadline: '正在并发探测 JMComic API 线路...',
    currentSummary: () => '当前：${deps.store.jmApiHost}',
    isCompleted: () => completed,
    onStartProbe: (refresh) {
      final runId = ++probeRunId;
      for (final h in hosts) {
        results[h] = null;
      }
      completed = false;
      var remaining = hosts.length;
      if (remaining == 0) {
        completed = true;
        refresh();
        return;
      }
      for (final h in hosts) {
        deps.jmApi.pingHost(h).then((res) {
          if (runId != probeRunId) return;
          results[h] = res;
          remaining--;
          if (remaining <= 0) {
            completed = true;
          }
          refresh();
        });
      }
    },
    buildOptions: () {
      return hosts.map((host) {
        final res = results[host];
        return RouteNodeOption(
          id: host,
          title: host,
          subtitle: deps.jmApi.hostLabels[host] ?? 'API 节点',
          latencyMs: res?.latencyMs,
          isSelected: deps.store.jmApiHost == host,
          isProbing: res == null,
          extra: res,
        );
      }).toList();
    },
    fastestActionLabel: (fastest) =>
        '一键切换最优线路 (${fastest.latencyMs}ms)',
    onApplyFastest: (fastest) async {
      final res = fastest.extra as JmHostSpeedResult?;
      await deps.store.setJmNetwork(
        apiHost: fastest.id,
        imgHost: res?.imgHost,
      );
      if (res?.imgHost != null && res!.imgHost!.isNotEmpty) {
        clearHedoneImageMemoryCache();
      }
    },
    onSelectNode: (node) async {
      final res = node.extra as JmHostSpeedResult?;
      await deps.store.setJmNetwork(
        apiHost: node.id,
        imgHost: res?.imgHost,
      );
      if (res?.imgHost != null && res!.imgHost!.isNotEmpty) {
        clearHedoneImageMemoryCache();
      }
    },
    customFieldLabel: '自定义域名（不含 https://）',
    customFieldHint: '例如 www.cdnbtd.cc',
    customSubmitLabel: '使用自定义域名',
    onSubmitCustom: (manual) async {
      final cleaned = manual
          .replaceFirst(RegExp(r'^https?://'), '')
          .replaceAll(RegExp(r'/+$'), '');
      if (cleaned.isNotEmpty) {
        await deps.store.setJmNetwork(apiHost: cleaned);
      }
    },
  );
}

/// Shared JMComic image CDN shunt latency probe & one-tap switching dialog.
Future<void> showJmImgSpeedDialog(
  BuildContext context,
  AppDependencies deps,
) async {
  final results = <String, JmImgSpeedResult>{};
  var completed = false;
  var probeRunId = 0;

  await showUnifiedRouteSelectorDialog(
    context: context,
    title: 'JMComic 图片 CDN 测速',
    probingHeadline: '正在并发探测图源 1–4 真实节点延迟...',
    currentSummary: () =>
        '当前：图源 ${deps.store.jmImgShunt} (${deps.store.jmImgHost})',
    isCompleted: () => completed,
    onStartProbe: (refresh) {
      final runId = ++probeRunId;
      results.clear();
      completed = false;
      deps.jmApi
          .probeAllImgHosts(
            onProgress: (res) {
              if (runId != probeRunId) return;
              results[res.imgHost] = res;
              refresh();
            },
          )
          .then((finalList) {
            if (runId != probeRunId) return;
            for (final r in finalList) {
              results[r.imgHost] = r;
            }
            completed = true;
            refresh();
          });
    },
    buildOptions: () {
      final currentHost = deps.store.jmImgHost;
      return results.values.map((r) {
        final isSelected =
            r.imgHost == currentHost ||
            (r.shunt != null &&
                r.shunt == deps.store.jmImgShunt &&
                r.imgHost == currentHost);
        return RouteNodeOption(
          id: r.imgHost,
          title: r.imgHost,
          subtitle: r.shunt != null ? '${r.label} (shunt=${r.shunt})' : r.label,
          latencyMs: r.latencyMs,
          isSelected: isSelected,
          extra: r,
        );
      }).toList();
    },
    fastestActionLabel: (fastest) =>
        '一键切换最优图源 (${fastest.latencyMs}ms)',
    onApplyFastest: (fastest) async {
      final r = fastest.extra as JmImgSpeedResult?;
      await deps.store.setJmNetwork(
        imgShunt: r?.shunt,
        imgHost: fastest.id,
      );
      clearHedoneImageMemoryCache();
    },
    onSelectNode: (node) async {
      final r = node.extra as JmImgSpeedResult?;
      await deps.store.setJmNetwork(
        imgShunt: r?.shunt,
        imgHost: node.id,
      );
      clearHedoneImageMemoryCache();
    },
    customFieldLabel: '自定义图源域名（可选 https://）',
    customFieldHint: '例如 cdn-msp.jmapiproxy2.cc',
    customSubmitLabel: '使用自定义图源',
    onSubmitCustom: (manual) async {
      final cleaned = manual
          .replaceFirst(RegExp(r'^https?://'), '')
          .replaceAll(RegExp(r'/+$'), '');
      if (cleaned.isNotEmpty) {
        await deps.store.setJmNetwork(imgHost: cleaned);
        clearHedoneImageMemoryCache();
      }
    },
  );
}

/// Shared E-Hentai / ExHentai acceleration connectivity probe & node selector dialog.
Future<void> showEhAccelerationProbeDialog(
  BuildContext context,
  AppDependencies deps,
) async {
  final results = <String, EhAccelerationProbeResult>{};
  var completed = false;
  var probeRunId = 0;
  VoidCallback? latestRefresh;

  void triggerProbe(VoidCallback refresh) {
    latestRefresh = refresh;
    final runId = ++probeRunId;
    results.clear();
    completed = false;
    deps.httpClient
        .probeEhAcceleration(
          onProgress: (res) {
            if (runId != probeRunId) return;
            results[res.host] = res;
            refresh();
          },
        )
        .then((finalList) {
          if (runId != probeRunId) return;
          for (final r in finalList) {
            results[r.host] = r;
          }
          completed = true;
          refresh();
        });
  }

  await showUnifiedRouteSelectorDialog(
    context: context,
    title: 'E-Hentai 线路测速与择优',
    popOnSelect: false,
    sortByLatency: false,
    probingBadgeText: '探测中',
    completedBadgeText: '完成',
    timeoutText: '不可达',
    probingHeadline: '等待连接握手...',
    headerBuilder: (ctx, refresh) {
      final mode = deps.httpClient.effectiveEhNetworkMode;
      final (String modeText, AuraStatusTone modeTone) = switch (mode) {
        EhNetworkMode.proxy => ('代理优先', AuraStatusTone.info),
        EhNetworkMode.accelerated => ('直连加速', AuraStatusTone.ok),
        EhNetworkMode.direct => ('系统直连', AuraStatusTone.neutral),
      };
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text(
                '当前策略：',
                style: Theme.of(ctx).textTheme.bodySmall,
              ),
              StatusBadge(label: modeText, tone: modeTone),
              const Spacer(),
              Switch(
                value: deps.store.ehEnableAcceleration,
                onChanged: (next) async {
                  await deps.store.setEhAccelerationConfig(
                    enableAcceleration: next,
                  );
                  triggerProbe(refresh);
                },
              ),
            ],
          ),
          if (mode == EhNetworkMode.accelerated)
            Text(
              '点按任意域名可查看并固定具体优选 IP 节点',
              style: Theme.of(ctx).textTheme.labelSmall?.copyWith(
                color: Theme.of(ctx).colorScheme.onSurfaceVariant,
              ),
            ),
        ],
      );
    },
    currentSummary: () => deps.store.ehPreferredHosts.isNotEmpty
        ? '已固定 ${deps.store.ehPreferredHosts.length} 个优选节点'
        : '自动选择最快节点',
    isCompleted: () => completed,
    onStartProbe: triggerProbe,
    buildOptions: () {
      return EhNetworkAccelerator.coreProbeTargets.map((target) {
        final host = target.$1;
        final label = target.$2;
        final r = results[host];
        final pinned = deps.store.ehPreferredHosts[host];
        final ipInfo = r?.resolvedIp ?? pinned;
        return RouteNodeOption(
          id: host,
          title: '$host ($label)',
          subtitle: r == null
              ? '等待连接握手...'
              : '${r.mode.label}${ipInfo != null ? ' · $ipInfo' : ''}',
          latencyMs: r?.latencyMs,
          isProbing: r == null,
          isSelected: pinned != null,
          badgeNote: pinned != null ? '固定' : null,
          extra: r,
        );
      }).toList();
    },
    fastestActionLabel: (fastest) {
      final hasReachableIp = results.values.any(
        (r) => r.resolvedIp != null && r.resolvedIp!.isNotEmpty,
      );
      return hasReachableIp
          ? '一键择优并固定全部节点 (${fastest.latencyMs}ms)'
          : '全部链路连通正常 (最快 ${fastest.latencyMs}ms)';
    },
    onApplyFastest: (_) async {
      final bestMap = <String, String>{};
      for (final r in results.values) {
        final ip = r.resolvedIp;
        if (ip != null && ip.isNotEmpty) {
          bestMap[r.host] = ip;
        }
      }
      if (bestMap.isNotEmpty) {
        await deps.store.setEhPreferredHosts(bestMap);
        deps.httpClient.ehAccelerator.loadPinnedIps(bestMap);
      }
      if (context.mounted) {
        Navigator.pop(context);
      }
    },
    onSelectNode: (node) async {
      if (deps.httpClient.effectiveEhNetworkMode != EhNetworkMode.accelerated) {
        return;
      }
      await _showEhHostCandidatesDialog(context, deps, node.id);
      triggerProbe(latestRefresh ?? () {});
    },
    secondaryActionLabel: '恢复自动',
    onSecondaryAction: (refresh) async {
      await deps.store.clearEhPreferredHosts();
      deps.httpClient.ehAccelerator.loadPinnedIps(const {});
      deps.httpClient.ehAccelerator.clearCache();
      triggerProbe(refresh);
    },
  );
}

Future<void> _showEhHostCandidatesDialog(
  BuildContext context,
  AppDependencies deps,
  String host,
) async {
  var results =
      <({String ip, int? latencyMs, String source, String? errorMessage})>[];
  var completed = false;
  var probeRunId = 0;

  await showUnifiedRouteSelectorDialog(
    context: context,
    title: '$host 候选 IP 测速',
    probingHeadline: '正在并发探测 $host 的内置节点与 DoH IP...',
    currentSummary: () {
      final pinned = deps.store.ehPreferredHosts[host];
      return pinned != null ? '当前固定：$pinned' : '当前策略：自动择优';
    },
    isCompleted: () => completed,
    onStartProbe: (refresh) {
      final runId = ++probeRunId;
      results = [];
      completed = false;
      deps.httpClient.ehAccelerator
          .probeHostCandidates(
            host,
            domainFronting: deps.store.ehDomainFronting,
            enableDoh: deps.store.ehEnableDoh,
            onProgress: (res) {
              if (runId != probeRunId) return;
              results = [
                ...results.where((e) => e.ip != res.ip),
                res,
              ];
              refresh();
            },
          )
          .then((finalList) {
            if (runId != probeRunId) return;
            results = finalList;
            completed = true;
            refresh();
          });
    },
    buildOptions: () {
      final pinned = deps.store.ehPreferredHosts[host];
      return results.map((r) {
        return RouteNodeOption(
          id: r.ip,
          title: r.ip,
          subtitle: '${r.source}${pinned == r.ip ? ' · 已固定' : ''}',
          latencyMs: r.latencyMs,
          isSelected: pinned == r.ip,
          extra: r,
        );
      }).toList();
    },
    fastestActionLabel: (fastest) => '固定最快 IP (${fastest.latencyMs}ms)',
    onApplyFastest: (fastest) async {
      await deps.store.setEhPreferredHost(host, fastest.id);
      deps.httpClient.ehAccelerator.setPinnedIp(host, fastest.id);
    },
    onSelectNode: (node) async {
      await deps.store.setEhPreferredHost(host, node.id);
      deps.httpClient.ehAccelerator.setPinnedIp(host, node.id);
    },
    customFieldLabel: '自定义固定 IPv4 地址',
    customFieldHint: '例如 172.66.132.196',
    customSubmitLabel: '固定此 IP',
    onSubmitCustom: (manual) async {
      await deps.store.setEhPreferredHost(host, manual);
      deps.httpClient.ehAccelerator.setPinnedIp(host, manual);
    },
    secondaryActionLabel: '恢复自动',
    onSecondaryAction: (_) async {
      await deps.store.setEhPreferredHost(host, null);
      deps.httpClient.ehAccelerator.setPinnedIp(host, null);
    },
  );
}
