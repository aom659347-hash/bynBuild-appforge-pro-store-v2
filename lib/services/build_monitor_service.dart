import 'dart:async';
import 'github_service.dart';
import 'notification_service.dart';
import 'storage_service.dart';

class _WatchedRepo {
  final GitHubService gh;
  final String owner;
  final String repo;
  final Set<int> activeRunIds = {};
  DateTime watchUntil;

  _WatchedRepo({
    required this.gh,
    required this.owner,
    required this.repo,
    required this.watchUntil,
  });
}

class BuildMonitorService {
  static final BuildMonitorService instance = BuildMonitorService._();
  BuildMonitorService._();

  final Map<String, _WatchedRepo> _watched = {};
  final Set<int> _notifiedRunIds = {};
  Timer? _timer;

  void watchRepo({
    required GitHubService gh,
    required String owner,
    required String repo,
    int? runId,
    Duration minWatchDuration = const Duration(minutes: 15),
  }) {
    final key = '$owner/$repo';
    final until = DateTime.now().add(minWatchDuration);
    final entry = _watched.putIfAbsent(
      key,
      () => _WatchedRepo(gh: gh, owner: owner, repo: repo, watchUntil: until),
    );
    if (until.isAfter(entry.watchUntil)) entry.watchUntil = until;
    if (runId != null && !_notifiedRunIds.contains(runId)) {
      entry.activeRunIds.add(runId);
    }
    _ensureTimer();
  }

  void _ensureTimer() {
    _timer ??= Timer.periodic(const Duration(seconds: 6), (_) => _tick());
  }

  Future<void> _tick() async {
    if (_watched.isEmpty) {
      _timer?.cancel();
      _timer = null;
      return;
    }
    final now = DateTime.now();
    final keysToRemove = <String>[];

    for (final entry in _watched.entries.toList()) {
      final w = entry.value;
      try {
        final runs = await w.gh.listWorkflowRuns(w.owner, w.repo);
        bool anyActive = false;
        for (final run in runs) {
          if (run.isActive) {
            anyActive = true;
            if (!_notifiedRunIds.contains(run.id)) {
              w.activeRunIds.add(run.id);
            }
          } else if (w.activeRunIds.contains(run.id)) {
            w.activeRunIds.remove(run.id);
            if (_notifiedRunIds.add(run.id)) {
              final whUrl = await StorageService.getWebhookUrl();
              if (whUrl.isNotEmpty) {
                await GitHubService.sendWebhookNotification(
                  webhookUrl: whUrl,
                  message: run.isSuccess
                      ? '✅ AppForge Pro: نجح بناء ${w.repo} (التشغيلة ${run.runNumber})'
                      : '❌ AppForge Pro: فشل بناء ${w.repo} (التشغيلة ${run.runNumber})',
                );
              }
          await NotificationService.showBuildNotification(
                id: run.id % 100000,
                title: run.isSuccess
                    ? 'نجح بناء ${w.repo} ✓'
                    : 'فشل بناء ${w.repo} ✗',
                body: run.isSuccess
                    ? 'التشغيلة ${run.runNumber} اكتملت بنجاح وجاهزة للتثبيت!'
                    : 'التشغيلة ${run.runNumber} فشلت. افتح التطبيق لتحليل الخطأ.',
              );
            }
          }
        }
        if (!anyActive && w.activeRunIds.isEmpty && now.isAfter(w.watchUntil)) {
          keysToRemove.add(entry.key);
        }
      } catch (_) {}
    }

    for (final k in keysToRemove) {
      _watched.remove(k);
    }
    if (_watched.isEmpty) {
      _timer?.cancel();
      _timer = null;
    }
  }
}
