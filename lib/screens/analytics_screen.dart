import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../models/github_models.dart';
import '../services/github_service.dart';
import '../services/storage_service.dart';
import '../services/theme_controller.dart';
import '../widgets/glass_scaffold.dart';

class AnalyticsScreen extends StatefulWidget {
  final GitHubService gh;
  final List<GitHubRepo> repos;

  const AnalyticsScreen({
    super.key,
    required this.gh,
    required this.repos,
  });

  @override
  State<AnalyticsScreen> createState() => _AnalyticsScreenState();
}

class _AnalyticsScreenState extends State<AnalyticsScreen> {
  bool _loading = true;
  int _totalRuns = 0;
  int _successRuns = 0;
  int _failedRuns = 0;
  int _cancelledRuns = 0;
  int _savedBuildsCount = 0;
  final List<({String repoName, int total, int success, int latestRunNumber})> _repoStats = [];
  final List<String> _updateAlerts = [];

  @override
  void initState() {
    super.initState();
    _loadAnalytics();
  }

  Future<void> _loadAnalytics() async {
    setState(() {
      _loading = true;
      _totalRuns = 0;
      _successRuns = 0;
      _failedRuns = 0;
      _cancelledRuns = 0;
      _repoStats.clear();
      _updateAlerts.clear();
    });

    try {
      final saved = await StorageService.getSavedBuilds();
      _savedBuildsCount = saved.length;

      final topRepos = widget.repos.take(8).toList();
      for (final repo in topRepos) {
        try {
          final runs = await widget.gh.listWorkflowRuns(repo.owner, repo.name);
          if (runs.isEmpty) continue;
          int ok = 0;
          for (final run in runs) {
            _totalRuns++;
            if (run.isSuccess) {
              _successRuns++;
              ok++;
            } else if (run.isFailure) {
              _failedRuns++;
            } else if (run.conclusion == 'cancelled') {
              _cancelledRuns++;
            }
          }
          final latestSuccess = runs.where((r) => r.isSuccess).toList();
          final latestNum = latestSuccess.isNotEmpty ? latestSuccess.first.runNumber : 0;
          _repoStats.add((
            repoName: repo.name,
            total: runs.length,
            success: ok,
            latestRunNumber: latestNum,
          ));

          if (latestSuccess.isNotEmpty) {
            final matchingLocal = saved.where((b) => b.repoName == repo.name).toList();
            if (matchingLocal.isNotEmpty) {
              final latestCreated = DateTime.tryParse(latestSuccess.first.createdAt);
              final localSaved = DateTime.tryParse(matchingLocal.first.savedAt);
              if (latestCreated != null &&
                  localSaved != null &&
                  latestCreated.isAfter(localSaved)) {
                _updateAlerts.add(
                  '${repo.name}: تتوفر نسخة أحدث على GitHub (التشغيلة $latestNum)',
                );
              }
            }
          }
        } catch (_) {}
      }
    } catch (_) {}

    if (mounted) setState(() => _loading = false);
  }

  @override
  Widget build(BuildContext context) {
    final theme = AppThemeController.current;
    final successRate = _totalRuns == 0 ? 0.0 : (_successRuns / _totalRuns) * 100;

    return ForgeScaffold(
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        title: const Text('إحصائيات ولوحة البناء 📊'),
        actions: [
          IconButton(
            tooltip: 'تحديث الإحصائيات',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: _loadAnalytics,
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
              children: [
                Row(
                  children: [
                    Expanded(
                      child: _kpiCard(
                        'إجمالي البناءات',
                        '$_totalRuns',
                        Icons.bolt_rounded,
                        theme.accentBright,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _kpiCard(
                        'نسبة النجاح',
                        '${successRate.toStringAsFixed(0)}%',
                        Icons.verified_rounded,
                        const Color(0xFF34D399),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: _kpiCard(
                        'بناءات فاشلة',
                        '$_failedRuns',
                        Icons.error_outline_rounded,
                        Colors.redAccent,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _kpiCard(
                        'تطبيقات محملة',
                        '$_savedBuildsCount',
                        Icons.android_rounded,
                        AppColors.cyan,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                GlassCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'توزيع نتائج البناء',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 15,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 16),
                      Row(
                        children: [
                          SizedBox(
                            width: 120,
                            height: 120,
                            child: CustomPaint(
                              painter: _DonutChartPainter(
                                success: _successRuns,
                                failed: _failedRuns,
                                other: math.max(0, _totalRuns - _successRuns - _failedRuns),
                              ),
                              child: Center(
                                child: Text(
                                  '${successRate.toStringAsFixed(0)}%',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 18,
                                    color: AppColors.textPrimary,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 20),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                _legendRow('ناجح', _successRuns, const Color(0xFF10B981)),
                                const SizedBox(height: 8),
                                _legendRow('فاشل', _failedRuns, Colors.redAccent),
                                const SizedBox(height: 8),
                                _legendRow('ملغى / قيد العمل', _cancelledRuns, Colors.amber),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                if (_updateAlerts.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  GlassCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(Icons.system_update_rounded, color: theme.accentBright),
                            const SizedBox(width: 8),
                            const Text(
                              'تنبيهات التحديثات الجديدة',
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 14.5,
                                color: AppColors.textPrimary,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        ..._updateAlerts.map(
                          (msg) => Padding(
                            padding: const EdgeInsets.only(bottom: 6),
                            child: Text(
                              '• $msg',
                              style: const TextStyle(
                                color: AppColors.cyan,
                                fontSize: 12.5,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 14),
                GlassCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'نشاط المشاريع الأخيرة',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 15,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 12),
                      if (_repoStats.isEmpty)
                        const Text(
                          'لا توجد بيانات بناء بعد في مشاريعك.',
                          style: TextStyle(color: AppColors.textMuted),
                        )
                      else
                        ..._repoStats.map((st) {
                          final ratio = st.total == 0 ? 0.0 : st.success / st.total;
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 12),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: [
                                    Expanded(
                                      child: Text(
                                        st.repoName,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          color: AppColors.textPrimary,
                                          fontWeight: FontWeight.w600,
                                          fontSize: 13.5,
                                        ),
                                      ),
                                    ),
                                    Text(
                                      '${st.success}/${st.total} ناجح',
                                      style: const TextStyle(
                                        color: AppColors.textMuted,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(6),
                                  child: LinearProgressIndicator(
                                    value: ratio,
                                    minHeight: 7,
                                    color: theme.accentBright,
                                    backgroundColor: Colors.white12,
                                  ),
                                ),
                              ],
                            ),
                          );
                        }),
                    ],
                  ),
                ),
              ],
            ),
    );
  }

  Widget _kpiCard(String title, String value, IconData icon, Color color) {
    return GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color, size: 22),
          const SizedBox(height: 8),
          Text(
            value,
            style: const TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.bold,
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            title,
            style: const TextStyle(color: AppColors.textMuted, fontSize: 12),
          ),
        ],
      ),
    );
  }

  Widget _legendRow(String label, int count, Color color) {
    return Row(
      children: [
        Container(
          width: 11,
          height: 11,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(label, style: const TextStyle(color: AppColors.textPrimary, fontSize: 13)),
        ),
        Text(
          '$count',
          style: const TextStyle(
            color: AppColors.textMuted,
            fontWeight: FontWeight.bold,
            fontSize: 13,
          ),
        ),
      ],
    );
  }
}

class _DonutChartPainter extends CustomPainter {
  final int success;
  final int failed;
  final int other;

  _DonutChartPainter({
    required this.success,
    required this.failed,
    required this.other,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final total = success + failed + other;
    final rect = Rect.fromCircle(
      center: Offset(size.width / 2, size.height / 2),
      radius: math.min(size.width, size.height) / 2 - 8,
    );
    final bgPaint = Paint()
      ..color = Colors.white12
      ..style = PaintingStyle.stroke
      ..strokeWidth = 14;
    canvas.drawArc(rect, 0, math.pi * 2, false, bgPaint);

    if (total <= 0) return;

    double start = -math.pi / 2;
    void drawSlice(int val, Color color) {
      if (val <= 0) return;
      final sweep = (val / total) * math.pi * 2;
      final p = Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 14
        ..strokeCap = StrokeCap.butt;
      canvas.drawArc(rect, start, sweep, false, p);
      start += sweep;
    }

    drawSlice(success, const Color(0xFF10B981));
    drawSlice(failed, Colors.redAccent);
    drawSlice(other, Colors.amber);
  }

  @override
  bool shouldRepaint(covariant _DonutChartPainter oldDelegate) =>
      oldDelegate.success != success ||
      oldDelegate.failed != failed ||
      oldDelegate.other != other;
}
