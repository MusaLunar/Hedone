import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/storage/local_store.dart';
import '../../core/theme/md3_tokens.dart';
import '../../core/update/github_release_checker.dart';
import '../prism/aura_components.dart';

Future<void> showAppUpdateDialog(
  BuildContext context, {
  required GithubReleaseInfo release,
  required LocalStore store,
  Future<void> Function(String url)? onOpenUrl,
}) {
  return showDialog<void>(
    context: context,
    builder: (ctx) {
      final theme = Theme.of(ctx);
      final cs = theme.colorScheme;
      final assetName = release.preferredAssetNameForCurrentPlatform;
      final assetSize = release.preferredAssetSizeForCurrentPlatform;
      final targetUrl = release.preferredDownloadUrlForCurrentPlatform;

      return AlertDialog(
        icon: Icon(
          Icons.system_update_rounded,
          color: cs.primary,
          size: 32,
        ),
        title: Text(
          '发现新版本 ${release.tagName}',
          style: Md3Typography.emphasized(theme.textTheme.titleLarge),
        ),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420, maxHeight: 340),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  '当前版本 v$kAppVersion → 最新版本 ${release.tagName}',
                  style: theme.textTheme.labelMedium
                      ?.copyWith(color: cs.primary)
                      .tabular,
                ),
                if (assetName != null) ...[
                  const SizedBox(height: MD3Spacing.space50),
                  Text(
                    assetSize != null
                        ? '安装包：$assetName (${(assetSize / (1024 * 1024)).toStringAsFixed(1)} MB)'
                        : '安装包：$assetName',
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: cs.onSurfaceVariant)
                        .tabular,
                  ),
                ],
                const SizedBox(height: MD3Spacing.space150),
                SurfaceCard(
                  level: MD3SurfaceLevel.level2,
                  cornerRadius: MD3Radius.medium,
                  padding: const EdgeInsetsDirectional.all(MD3Spacing.space150),
                  child: Text(
                    release.body.isNotEmpty
                        ? release.body
                        : '本次更新包含体验优化与问题修复，建议升级至最新版本。',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            key: const Key('update_dialog_ignore_button'),
            onPressed: () async {
              await store.setIgnoredUpdateVersion(release.normalizedVersion);
              if (ctx.mounted) Navigator.pop(ctx);
            },
            child: const Text('忽略此版本'),
          ),
          TextButton(
            key: const Key('update_dialog_later_button'),
            onPressed: () => Navigator.pop(ctx),
            child: const Text('稍后提醒'),
          ),
          FilledButton.icon(
            key: const Key('update_dialog_download_button'),
            onPressed: () async {
              if (ctx.mounted) Navigator.pop(ctx);
              if (onOpenUrl != null) {
                await onOpenUrl(targetUrl);
              } else {
                final uri = Uri.tryParse(targetUrl);
                if (uri != null) {
                  await launchUrl(uri, mode: LaunchMode.externalApplication);
                }
              }
            },
            icon: const Icon(Icons.download_rounded, size: 18),
            label: const Text('前往下载'),
          ),
        ],
      );
    },
  );
}
