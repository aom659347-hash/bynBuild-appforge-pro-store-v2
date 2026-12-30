import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';
import 'theme_controller.dart';
import '../widgets/glass_scaffold.dart';

class AppUpdateInfo {
  final int buildNumber;
  final String version;
  final String downloadUrl;
  final String notes;
  final bool forceUpdate;

  const AppUpdateInfo({
    required this.buildNumber,
    required this.version,
    required this.downloadUrl,
    required this.notes,
    this.forceUpdate = false,
  });
}

class UpdateService {
  static const int currentBuildNumber = 23;
  static const String currentVersion = '22.0.0';
  static const String versionEndpoint =
      'https://frosty-shape-feb2.aom659347.workers.dev/version';

  static Future<AppUpdateInfo?> checkForUpdate() async {
    try {
      final res = await http
          .get(
            Uri.parse(versionEndpoint),
            headers: const {
              'Accept': 'application/json',
              'User-Agent': 'AppForge-Pro-Updater',
            },
          )
          .timeout(const Duration(seconds: 8));
      if (res.statusCode != 200) return null;
      final decoded = jsonDecode(res.body);
      if (decoded is! Map<String, dynamic>) return null;

      final remoteBuild = int.tryParse('${decoded['build'] ?? 0}') ?? 0;
      final remoteVer = (decoded['version'] ?? '').toString().trim();
      final url = (decoded['url'] ?? '').toString().trim();
      final notes = (decoded['notes'] ?? '').toString().trim();
      final force = decoded['force'] == true;

      if (remoteBuild > currentBuildNumber && url.startsWith('http')) {
        return AppUpdateInfo(
          buildNumber: remoteBuild,
          version: remoteVer.isNotEmpty ? remoteVer : 'v$remoteBuild',
          downloadUrl: url,
          notes: notes,
          forceUpdate: force,
        );
      }
    } catch (_) {
      // Fail silently when offline or when /version route is not yet configured
    }
    return null;
  }

  static Future<void> checkAndPrompt(
    BuildContext context, {
    bool manual = false,
  }) async {
    final info = await checkForUpdate();
    if (!context.mounted) return;
    if (info == null) {
      if (manual) {
        showForgeSnack(
          context,
          'تطبيقك محدّث إلى آخر إصدار (v$currentVersion) ✓',
        );
      }
      return;
    }

    final t = AppThemeController.current;
    await showDialog<void>(
      context: context,
      barrierDismissible: !info.forceUpdate,
      builder: (ctx) => AlertDialog(
        backgroundColor: t.bgMid,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
          side: BorderSide(color: t.cardBorder, width: 1.2),
        ),
        title: Row(
          children: [
            Icon(Icons.system_update_rounded, color: t.accentBright),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'تحديث جديد (${info.version})',
                style: const TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: 17,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'يتوفر إصدار أحدث من AppForge Pro لتحسين الأداء وإضافة ميزات جديدة.',
              style: const TextStyle(color: AppColors.textMuted, fontSize: 13.5),
            ),
            if (info.notes.isNotEmpty) ...[
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: t.bgDark.withValues(alpha: 0.7),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: t.cardBorder),
                ),
                child: Text(
                  info.notes,
                  style: const TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 12.5,
                    height: 1.5,
                  ),
                ),
              ),
            ],
          ],
        ),
        actions: [
          if (!info.forceUpdate)
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text(
                'لاحقاً',
                style: TextStyle(color: AppColors.textMuted),
              ),
            ),
          ElevatedButton.icon(
            onPressed: () async {
              Navigator.pop(ctx);
              await launchUrl(
                Uri.parse(info.downloadUrl),
                mode: LaunchMode.externalApplication,
              );
            },
            icon: const Icon(Icons.download_rounded, size: 18),
            label: const Text('تحديث الآن'),
          ),
        ],
      ),
    );
  }
}
