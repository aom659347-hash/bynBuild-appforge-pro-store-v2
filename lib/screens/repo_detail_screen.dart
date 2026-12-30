import 'dart:async';
import 'dart:io';
import 'package:archive/archive.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import '../models/github_models.dart';
import '../services/ai_fixer_service.dart';
import '../services/github_service.dart';
import '../services/project_builder_service.dart';
import '../services/build_monitor_service.dart';
import '../services/notification_service.dart';
import '../services/theme_controller.dart';
import '../services/storage_service.dart';
import '../widgets/glass_scaffold.dart';

class RepoDetailScreen extends StatefulWidget {
  final GitHubService gh;
  final GitHubRepo repo;
  final VoidCallback onBuildDownloaded;

  const RepoDetailScreen({
    super.key,
    required this.gh,
    required this.repo,
    required this.onBuildDownloaded,
  });

  @override
  State<RepoDetailScreen> createState() => _RepoDetailScreenState();
}

class _RepoDetailScreenState extends State<RepoDetailScreen>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late TabController _tabController;
  List<WorkflowRun> _runs = [];
  List<GitHubRelease> _releases = [];
  List<RepoTreeItem> _files = [];
  List<RepoCommit> _commits = [];
  List<CodeSearchHit> _codeHits = [];

  bool _loadingRuns = true;
  bool _loadingFiles = true;
  bool _loadingCommits = true;
  bool _searchingCode = false;
  late String _activeBranch;
  bool _codeSearchMode = false;

  String? _runsError;
  String? _filesError;
  String _fileQuery = '';
  final _codeSearchCtrl = TextEditingController();
  Timer? _pollTimer;
  final Set<int> _trackedActiveRunIds = {};
  DateTime? _forcePollUntil;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _activeBranch = widget.repo.defaultBranch;
    _tabController = TabController(length: 3, vsync: this);
    _loadRuns();
    _loadFiles();
    _loadCommits();
    _pollTimer = Timer.periodic(const Duration(seconds: 4), (_) {
      final force = _forcePollUntil != null && DateTime.now().isBefore(_forcePollUntil!);
      if (force || _runs.any((r) => r.isActive) || _trackedActiveRunIds.isNotEmpty) {
        _loadRuns(silent: true);
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      _loadRuns(silent: true);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _pollTimer?.cancel();
    _codeSearchCtrl.dispose();
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _loadRuns({bool silent = false}) async {
    if (!silent) {
      setState(() {
        _loadingRuns = true;
        _runsError = null;
      });
    }
    try {
      final list = await widget.gh
          .listWorkflowRuns(widget.repo.owner, widget.repo.name);
      List<GitHubRelease> rels = [];
      try {
        rels = await widget.gh
            .listReleases(widget.repo.owner, widget.repo.name);
      } catch (_) {}

      for (final run in list) {
        if (run.isActive) {
          _trackedActiveRunIds.add(run.id);
          BuildMonitorService.instance.watchRepo(
            gh: widget.gh,
            owner: widget.repo.owner,
            repo: widget.repo.name,
            runId: run.id,
          );
        } else if (_trackedActiveRunIds.contains(run.id)) {
          _trackedActiveRunIds.remove(run.id);
          await NotificationService.showBuildNotification(
            id: run.id % 100000,
            title: run.isSuccess
                ? 'نجح بناء ${widget.repo.name} ✓'
                : 'فشل بناء ${widget.repo.name} ✗',
            body: run.isSuccess
                ? 'التشغيلة ${run.runNumber} جاهزة للتثبيت والمشاركة.'
                : 'التشغيلة ${run.runNumber} فشلت. افتح السجل للتحليل بالذكاء الاصطناعي.',
          );
        }
      }

      if (mounted) {
        setState(() {
          _runs = list;
          _releases = rels;
          _loadingRuns = false;
        });
      }
    } catch (e) {
      if (mounted && !silent) {
        setState(() {
          _runsError = e.toString();
          _loadingRuns = false;
        });
      }
    }
  }

  Future<void> _loadFiles() async {
    setState(() {
      _loadingFiles = true;
      _filesError = null;
    });
    try {
      final list = await widget.gh.listRepoFiles(
        widget.repo.owner,
        widget.repo.name,
        _activeBranch,
      );
      if (mounted) {
        setState(() {
          _files = list.where((f) => !f.isDir).toList();
          _loadingFiles = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _filesError = e.toString();
          _loadingFiles = false;
        });
      }
    }
  }

  Future<void> _loadCommits() async {
    setState(() => _loadingCommits = true);
    try {
      final list = await widget.gh.listCommits(
        widget.repo.owner,
        widget.repo.name,
        _activeBranch,
      );
      if (mounted) {
        setState(() {
          _commits = list;
          _loadingCommits = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loadingCommits = false);
    }
  }

  Future<void> _runGlobalCodeSearch() async {
    final q = _codeSearchCtrl.text.trim();
    if (q.isEmpty) return;
    setState(() {
      _searchingCode = true;
      _codeHits = [];
    });
    try {
      final hits = await widget.gh
          .searchCodeInRepo(widget.repo.owner, widget.repo.name, q);
      if (mounted) {
        setState(() {
          _codeHits = hits;
          _searchingCode = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _searchingCode = false);
        showForgeSnack(context, 'فشل البحث في الكود: $e');
      }
    }
  }


  Future<void> _openCommitDiffSheet(RepoCommit commit) async {
    showModalBottomSheet(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      backgroundColor: AppColors.bgMid,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.78,
        maxChildSize: 0.95,
        builder: (_, scrollCtrl) => FutureBuilder<List<GitCommitFileDiff>>(
          future: widget.gh.getCommitDetails(
            widget.repo.owner,
            widget.repo.name,
            commit.sha,
          ),
          builder: (_, snap) {
            if (snap.connectionState == ConnectionState.waiting) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snap.hasError) {
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Text('تعذر جلب الفروقات: ${snap.error}',
                      style: const TextStyle(color: Colors.redAccent)),
                ),
              );
            }
            final diffs = snap.data ?? [];
            return ListView(
              controller: scrollCtrl,
              padding: const EdgeInsets.all(16),
              children: [
                Row(
                  children: [
                    const Icon(Icons.difference_rounded, color: AppColors.cyan),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'فروقات التعديل (${commit.shortSha})',
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 15.5,
                          color: AppColors.textPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  commit.message,
                  style: const TextStyle(color: AppColors.textMuted, fontSize: 12.5),
                ),
                const SizedBox(height: 14),
                if (diffs.isEmpty)
                  const Text('لا توجد ملفات معدّلة في هذا التعديل.',
                      style: TextStyle(color: AppColors.textMuted))
                else
                  ...diffs.map((d) => Container(
                        margin: const EdgeInsets.only(bottom: 12),
                        decoration: BoxDecoration(
                          color: Colors.black38,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: AppColors.cardBorder),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 12, vertical: 8),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      d.filename,
                                      textDirection: TextDirection.ltr,
                                      style: const TextStyle(
                                        color: AppColors.textPrimary,
                                        fontWeight: FontWeight.bold,
                                        fontSize: 12.5,
                                      ),
                                    ),
                                  ),
                                  Text('+${d.additions} ',
                                      style: const TextStyle(
                                          color: AppColors.accentBright,
                                          fontSize: 11.5)),
                                  Text('-${d.deletions}',
                                      style: const TextStyle(
                                          color: Colors.redAccent,
                                          fontSize: 11.5)),
                                  const SizedBox(width: 6),
                                  if (d.status != 'removed')
                                    TextButton(
                                      onPressed: () async {
                                        try {
                                          final oldContent =
                                              await widget.gh.getFileAtRef(
                                            widget.repo.owner,
                                            widget.repo.name,
                                            d.filename,
                                            commit.sha,
                                          );
                                          String? curSha;
                                          try {
                                            final cur =
                                                await widget.gh.getFileContent(
                                              widget.repo.owner,
                                              widget.repo.name,
                                              d.filename,
                                              _activeBranch,
                                            );
                                            curSha = cur['sha']?.toString();
                                          } catch (_) {}
                                          await widget.gh.putFileContent(
                                            owner: widget.repo.owner,
                                            repo: widget.repo.name,
                                            path: d.filename,
                                            content: oldContent,
                                            existingSha: curSha,
                                            branch: _activeBranch,
                                            commitMessage:
                                                'Revert ${d.filename} to ${commit.shortSha}',
                                          );
                                          if (mounted) {
                                            showForgeSnack(context,
                                                'تم استرجاع ${d.filename} لنسخة ${commit.shortSha} ✓');
                                            _loadCommits();
                                          }
                                        } catch (e) {
                                          if (mounted) {
                                            showForgeSnack(
                                                context, 'فشل الاسترجاع: $e');
                                          }
                                        }
                                      },
                                      child: const Text('استرجاع',
                                          style: TextStyle(fontSize: 12)),
                                    ),
                                ],
                              ),
                            ),
                            if (d.patch.isNotEmpty) ...[
                              const Divider(height: 1, color: AppColors.cardBorder),
                              Container(
                                padding: const EdgeInsets.all(8),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.stretch,
                                  children: d.patch
                                      .split('\n')
                                      .take(45)
                                      .map((line) {
                                    final isAdd = line.startsWith('+') &&
                                        !line.startsWith('+++');
                                    final isDel = line.startsWith('-') &&
                                        !line.startsWith('---');
                                    return Container(
                                      color: isAdd
                                          ? AppColors.accent.withOpacity(0.18)
                                          : isDel
                                              ? Colors.redAccent.withOpacity(0.18)
                                              : Colors.transparent,
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 4, vertical: 1),
                                      child: Text(
                                        line,
                                        textDirection: TextDirection.ltr,
                                        style: TextStyle(
                                          fontFamily: 'monospace',
                                          fontSize: 11,
                                          color: isAdd
                                              ? const Color(0xFF6EE7B7)
                                              : isDel
                                                  ? const Color(0xFFFCA5A5)
                                                  : AppColors.textMuted,
                                        ),
                                      ),
                                    );
                                  }).toList(),
                                ),
                              ),
                            ],
                          ],
                        ),
                      )),
              ],
            );
          },
        ),
      ),
    );
  }

  Future<void> _openPullRequestsSheet() async {
    String stateFilter = 'open';
    showModalBottomSheet(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      backgroundColor: AppColors.bgMid,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.78,
          maxChildSize: 0.94,
          builder: (_, scrollCtrl) => Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const Icon(Icons.merge_type_rounded,
                        color: AppColors.accentBright),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text(
                        'طلبات الدمج (Pull Requests)',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 15.5,
                          color: AppColors.textPrimary,
                        ),
                      ),
                    ),
                    TextButton.icon(
                      icon: const Icon(Icons.add_rounded, size: 18),
                      label: const Text('PR جديد'),
                      onPressed: () async {
                        final titleCtrl = TextEditingController();
                        final headCtrl = TextEditingController();
                        final baseCtrl = TextEditingController(text: _activeBranch);
                        final ok = await showDialog<bool>(
                          context: ctx,
                          builder: (dCtx) => AlertDialog(
                            backgroundColor: AppColors.bgMid,
                            title: const Text('إنشاء Pull Request جديد'),
                            content: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                TextField(
                                  controller: titleCtrl,
                                  decoration: const InputDecoration(
                                      labelText: 'عنوان الطلب'),
                                ),
                                const SizedBox(height: 8),
                                TextField(
                                  controller: headCtrl,
                                  textDirection: TextDirection.ltr,
                                  decoration: const InputDecoration(
                                      labelText: 'الفرع المصدر (Head)'),
                                ),
                                const SizedBox(height: 8),
                                TextField(
                                  controller: baseCtrl,
                                  textDirection: TextDirection.ltr,
                                  decoration: const InputDecoration(
                                      labelText: 'الفرع الهدف (Base)'),
                                ),
                              ],
                            ),
                            actions: [
                              TextButton(
                                onPressed: () => Navigator.pop(dCtx, false),
                                child: const Text('إلغاء'),
                              ),
                              ElevatedButton(
                                onPressed: () => Navigator.pop(dCtx, true),
                                child: const Text('إنشاء'),
                              ),
                            ],
                          ),
                        );
                        if (ok == true &&
                            titleCtrl.text.trim().isNotEmpty &&
                            headCtrl.text.trim().isNotEmpty) {
                          try {
                            await widget.gh.createPullRequest(
                              owner: widget.repo.owner,
                              repo: widget.repo.name,
                              title: titleCtrl.text.trim(),
                              head: headCtrl.text.trim(),
                              base: baseCtrl.text.trim().isEmpty
                                  ? _activeBranch
                                  : baseCtrl.text.trim(),
                            );
                            if (mounted) {
                              showForgeSnack(context, 'تم إنشاء طلب الدمج بنجاح ✓');
                            }
                            setSheetState(() {});
                          } catch (e) {
                            if (mounted) {
                              showForgeSnack(context, 'فشل إنشاء PR: $e');
                            }
                          }
                        }
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    ChoiceChip(
                      label: const Text('مفتوحة'),
                      selected: stateFilter == 'open',
                      onSelected: (_) => setSheetState(() => stateFilter = 'open'),
                    ),
                    const SizedBox(width: 8),
                    ChoiceChip(
                      label: const Text('مغلقة'),
                      selected: stateFilter == 'closed',
                      onSelected: (_) =>
                          setSheetState(() => stateFilter = 'closed'),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Expanded(
                  child: FutureBuilder<List<GitHubPullRequest>>(
                    future: widget.gh.listPullRequests(
                      widget.repo.owner,
                      widget.repo.name,
                      state: stateFilter,
                    ),
                    builder: (_, snap) {
                      if (snap.connectionState == ConnectionState.waiting) {
                        return const Center(child: CircularProgressIndicator());
                      }
                      final prs = snap.data ?? [];
                      if (prs.isEmpty) {
                        return const Center(
                          child: Text('لا توجد طلبات دمج في هذه القائمة.',
                              style: TextStyle(color: AppColors.textMuted)),
                        );
                      }
                      return ListView.builder(
                        controller: scrollCtrl,
                        itemCount: prs.length,
                        itemBuilder: (_, i) {
                          final pr = prs[i];
                          return GlassCard(
                            margin: const EdgeInsets.only(bottom: 10),
                            child: Row(
                              children: [
                                Icon(
                                  pr.merged
                                      ? Icons.check_circle_rounded
                                      : Icons.merge_type_rounded,
                                  color: pr.merged
                                      ? Colors.purpleAccent
                                      : AppColors.accentBright,
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        '${pr.title} (${pr.number})',
                                        style: const TextStyle(
                                          color: AppColors.textPrimary,
                                          fontWeight: FontWeight.bold,
                                          fontSize: 13.5,
                                        ),
                                      ),
                                      const SizedBox(height: 3),
                                      Text(
                                        '${pr.headRef} ← ${pr.baseRef} • ${pr.author}',
                                        style: const TextStyle(
                                          color: AppColors.textMuted,
                                          fontSize: 11.5,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                if (pr.state == 'open')
                                  ElevatedButton(
                                    onPressed: () async {
                                      try {
                                        await widget.gh.mergePullRequest(
                                          owner: widget.repo.owner,
                                          repo: widget.repo.name,
                                          number: pr.number,
                                        );
                                        if (mounted) {
                                          showForgeSnack(
                                              context, 'تم دمج PR ${pr.number} بنجاح ✓');
                                          _loadCommits();
                                        }
                                        setSheetState(() {});
                                      } catch (e) {
                                        if (mounted) {
                                          showForgeSnack(
                                              context, 'تعذر الدمج: $e');
                                        }
                                      }
                                    },
                                    child: const Text('دمج'),
                                  ),
                              ],
                            ),
                          );
                        },
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }


  Future<void> _openVersionBumperDialog() async {
    try {
      final file = await widget.gh.getFileContent(
        widget.repo.owner,
        widget.repo.name,
        'pubspec.yaml',
        _activeBranch,
      );
      final content = (file['content'] ?? '').toString();
      final sha = file['sha']?.toString();
      final m = RegExp(r'^version:\s*(\d+)\.(\d+)\.(\d+)\+(\d+)', multiLine: true)
          .firstMatch(content);
      if (m == null) {
        if (mounted) {
          showForgeSnack(context, 'لم يتم العثور على سطر version: X.Y.Z+B في pubspec.yaml');
        }
        return;
      }
      final maj = int.parse(m.group(1)!);
      final min = int.parse(m.group(2)!);
      final pat = int.parse(m.group(3)!);
      final bld = int.parse(m.group(4)!);
      final currentVer = '$maj.$min.$pat+$bld';

      if (!mounted) return;
      final nextVer = await showDialog<String>(
        context: context,
        builder: (dCtx) => AlertDialog(
          backgroundColor: AppColors.bgMid,
          title: const Text('رفع رقم الإصدار تلقائياً 🚀'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('الإصدار الحالي: $currentVer',
                  style: const TextStyle(color: AppColors.textMuted)),
              const SizedBox(height: 14),
              ElevatedButton(
                onPressed: () =>
                    Navigator.pop(dCtx, '$maj.$min.${pat + 1}+${bld + 1}'),
                child: Text('تحديث فرعي (Patch): $maj.$min.${pat + 1}+${bld + 1}'),
              ),
              const SizedBox(height: 8),
              ElevatedButton(
                onPressed: () =>
                    Navigator.pop(dCtx, '$maj.${min + 1}.0+${bld + 1}'),
                child: Text('ميزة جديدة (Minor): $maj.${min + 1}.0+${bld + 1}'),
              ),
              const SizedBox(height: 8),
              OutlinedButton(
                onPressed: () =>
                    Navigator.pop(dCtx, '${maj + 1}.0.0+${bld + 1}'),
                child: Text('إصدار رئيسي (Major): ${maj + 1}.0.0+${bld + 1}'),
              ),
            ],
          ),
        ),
      );
      if (nextVer == null) return;

      final updated = content.replaceFirst(
        RegExp(r'^version:\s*\d+\.\d+\.\d+\+\d+', multiLine: true),
        'version: $nextVer',
      );
      await widget.gh.putFileContent(
        owner: widget.repo.owner,
        repo: widget.repo.name,
        path: 'pubspec.yaml',
        content: updated,
        existingSha: sha,
        branch: _activeBranch,
        commitMessage: 'Bump version to $nextVer via AppForge Pro',
      );
      if (mounted) {
        showForgeSnack(context, 'تم رفع الإصدار إلى $nextVer وبدأ البناء تلقائياً ✓');
        _loadRuns(silent: true);
      }
    } catch (e) {
      if (mounted) showForgeSnack(context, 'تعذر رفع الإصدار: $e');
    }
  }

  Future<void> _openProjectRoadmapSheet() async {
    var items = await StorageService.getProjectRoadmap(widget.repo.fullName);
    if (!mounted) return;
    final taskCtrl = TextEditingController();
    showModalBottomSheet(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      backgroundColor: AppColors.bgMid,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.76,
          maxChildSize: 0.94,
          builder: (_, scrollCtrl) => Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const Icon(Icons.checklist_rtl_rounded, color: AppColors.cyan),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text(
                        'مفكرة وخريطة طريق المشروع',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 15.5,
                          color: AppColors.textPrimary,
                        ),
                      ),
                    ),
                    TextButton.icon(
                      icon: const Icon(Icons.upload_rounded, size: 18),
                      label: const Text('تصدير TODO.md'),
                      onPressed: () async {
                        final md = StringBuffer('# Roadmap - ${widget.repo.name}\n\n');
                        for (final it in items) {
                          final done = it['done'] == true ? 'x' : ' ';
                          md.writeln('- [$done] ${it['title']}');
                        }
                        try {
                          String? sha;
                          try {
                            final cur = await widget.gh.getFileContent(
                              widget.repo.owner,
                              widget.repo.name,
                              'TODO.md',
                              _activeBranch,
                            );
                            sha = cur['sha']?.toString();
                          } catch (_) {}
                          await widget.gh.putFileContent(
                            owner: widget.repo.owner,
                            repo: widget.repo.name,
                            path: 'TODO.md',
                            content: md.toString(),
                            existingSha: sha,
                            branch: _activeBranch,
                            commitMessage: 'Update TODO.md roadmap via AppForge Pro',
                          );
                          if (mounted) {
                            showForgeSnack(context, 'تم تصدير TODO.md إلى المستودع ✓');
                          }
                        } catch (e) {
                          if (mounted) showForgeSnack(context, 'فشل التصدير: $e');
                        }
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: taskCtrl,
                        decoration: const InputDecoration(
                          hintText: 'أضف مهمة أو ميزة قادمة...',
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    ElevatedButton(
                      onPressed: () async {
                        final text = taskCtrl.text.trim();
                        if (text.isEmpty) return;
                        items = [...items, {'title': text, 'done': false}];
                        taskCtrl.clear();
                        await StorageService.saveProjectRoadmap(
                            widget.repo.fullName, items);
                        setSheetState(() {});
                      },
                      child: const Text('إضافة'),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Expanded(
                  child: items.isEmpty
                      ? const Center(
                          child: Text('لا توجد مهام بعد. أضف أول فكرة للمشروع!',
                              style: TextStyle(color: AppColors.textMuted)),
                        )
                      : ListView.builder(
                          controller: scrollCtrl,
                          itemCount: items.length,
                          itemBuilder: (_, i) {
                            final it = items[i];
                            final done = it['done'] == true;
                            return CheckboxListTile(
                              value: done,
                              title: Text(
                                (it['title'] ?? '').toString(),
                                style: TextStyle(
                                  decoration: done
                                      ? TextDecoration.lineThrough
                                      : null,
                                  color: done
                                      ? AppColors.textMuted
                                      : AppColors.textPrimary,
                                ),
                              ),
                              secondary: IconButton(
                                icon: const Icon(Icons.delete_outline_rounded,
                                    color: Colors.redAccent, size: 20),
                                onPressed: () async {
                                  items.removeAt(i);
                                  await StorageService.saveProjectRoadmap(
                                      widget.repo.fullName, items);
                                  setSheetState(() {});
                                },
                              ),
                              onChanged: (v) async {
                                items[i]['done'] = v ?? false;
                                await StorageService.saveProjectRoadmap(
                                    widget.repo.fullName, items);
                                setSheetState(() {});
                              },
                            );
                          },
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _openIssuesSheet() async {
    List<Map<String, dynamic>> issues = [];
    bool loading = true;
    final titleCtrl = TextEditingController();
    final theme = AppThemeController.current;

    await showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      backgroundColor: theme.bgMid,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          Future<void> loadIssues() async {
            setSheetState(() => loading = true);
            try {
              final list = await widget.gh
                  .listIssues(widget.repo.owner, widget.repo.name);
              setSheetState(() {
                issues = list;
                loading = false;
              });
            } catch (_) {
              setSheetState(() => loading = false);
            }
          }

          if (loading && issues.isEmpty) {
            Future.microtask(loadIssues);
          }

          return Padding(
            padding: EdgeInsets.fromLTRB(
              20,
              18,
              20,
              MediaQuery.of(ctx).viewInsets.bottom + 24,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Icon(Icons.bug_report_rounded, color: theme.accentBright),
                      const SizedBox(width: 10),
                      const Expanded(
                        child: Text(
                          'مهام ومشاكل المشروع (Issues)',
                          style: TextStyle(
                              fontSize: 16, fontWeight: FontWeight.bold),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.refresh_rounded),
                        onPressed: loadIssues,
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: titleCtrl,
                          decoration: const InputDecoration(
                            hintText: 'أضف مهمة أو ميزة جديدة...',
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      ElevatedButton(
                        onPressed: () async {
                          final t = titleCtrl.text.trim();
                          if (t.isEmpty) return;
                          await widget.gh.createIssue(
                            owner: widget.repo.owner,
                            repo: widget.repo.name,
                            title: t,
                          );
                          titleCtrl.clear();
                          await loadIssues();
                        },
                        child: const Text('إضافة'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  if (loading)
                    const Center(child: CircularProgressIndicator())
                  else if (issues.isEmpty)
                    const Padding(
                      padding: EdgeInsets.all(14),
                      child: Text(
                        'لا توجد مهام مسجلة في هذا المستودع.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: AppColors.textMuted),
                      ),
                    )
                  else
                    ...issues.take(20).map((it) {
                      final num = (it['number'] ?? 0) as int;
                      final isOpen = (it['state'] ?? 'open') == 'open';
                      return Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        decoration: BoxDecoration(
                          color: Colors.black26,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: ListTile(
                          dense: true,
                          leading: Icon(
                            isOpen
                                ? Icons.radio_button_unchecked_rounded
                                : Icons.check_circle_rounded,
                            color: isOpen ? Colors.amber : theme.accentBright,
                          ),
                          title: Text(
                            (it['title'] ?? '').toString(),
                            style: TextStyle(
                              decoration:
                                  isOpen ? null : TextDecoration.lineThrough,
                            ),
                          ),
                          trailing: TextButton(
                            onPressed: () async {
                              await widget.gh.setIssueState(
                                owner: widget.repo.owner,
                                repo: widget.repo.name,
                                issueNumber: num,
                                state: isOpen ? 'closed' : 'open',
                              );
                              await loadIssues();
                            },
                            child: Text(isOpen ? 'إغلاق' : 'فتح'),
                          ),
                        ),
                      );
                    }),
                ],
              ),
            ),
          );
        },
      ),
    );
    titleCtrl.dispose();
  }

  Future<void> _downloadRepoBackupZip() async {
    showForgeSnack(context, 'جاري تنزيل النسخة الاحتياطية ZIP...');
    try {
      final bytes = await widget.gh.downloadRepoArchiveZip(
        widget.repo.owner,
        widget.repo.name,
        _activeBranch,
      );
      final baseDir = await getExternalStorageDirectory() ??
          await getApplicationDocumentsDirectory();
      final out = File('${baseDir.path}/${widget.repo.name}_backup.zip');
      await out.writeAsBytes(bytes);
      if (!mounted) return;
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(out.path)],
          text: 'نسخة احتياطية لمستودع ${widget.repo.name}',
        ),
      );
    } catch (e) {
      if (mounted) showForgeSnack(context, 'تعذر التحميل: $e');
    }
  }

  Future<void> _togglePrivacyDialog() async {
    final targetPrivate = !widget.repo.isPrivate;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.bgMid,
        title: const Text('تغيير خصوصية المستودع'),
        content: Text(
          targetPrivate
              ? 'هل تريد تحويل "${widget.repo.name}" إلى مستودع خاص (Private)؟'
              : 'هل تريد تحويل "${widget.repo.name}" إلى مستودع عام (Public)؟',
          style: const TextStyle(color: AppColors.textMuted),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('إلغاء'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('تأكيد'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await widget.gh.toggleRepoPrivacy(
        widget.repo.owner,
        widget.repo.name,
        targetPrivate,
      );
      if (mounted) {
        showForgeSnack(
          context,
          targetPrivate
              ? 'تم تحويل المستودع إلى خاص (Private) 🔒'
              : 'تم تحويل المستودع إلى عام (Public) 🌍',
        );
      }
    } catch (e) {
      if (mounted) showForgeSnack(context, 'تعذر التغيير: $e');
    }
  }

  Future<void> _openSecretsManagerSheet() async {
    List<Map<String, String>> secrets = [];
    bool loading = true;
    String? errMsg;
    final theme = AppThemeController.current;

    await showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      backgroundColor: theme.bgMid,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          Future<void> fetchSecrets() async {
            setSheetState(() {
              loading = true;
              errMsg = null;
            });
            try {
              final list = await widget.gh
                  .listRepoSecrets(widget.repo.owner, widget.repo.name);
              setSheetState(() {
                secrets = list;
                loading = false;
              });
            } catch (e) {
              setSheetState(() {
                loading = false;
                errMsg = e.toString().replaceFirst('Exception: ', '');
              });
            }
          }

          if (loading && secrets.isEmpty && errMsg == null) {
            Future.microtask(fetchSecrets);
          }

          const presets = [
            'GH_CLIENT_ID',
            'GH_CLIENT_SECRET',
            'KEYSTORE_BASE64',
            'KEY_ALIAS',
            'KEY_PASSWORD',
            'STORE_PASSWORD',
          ];

          return Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 26),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Icon(Icons.vpn_key_rounded, color: theme.accentBright),
                      const SizedBox(width: 10),
                      const Expanded(
                        child: Text(
                          'إدارة أسرار المستودع (Secrets)',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            color: AppColors.textPrimary,
                          ),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.refresh_rounded),
                        onPressed: fetchSecrets,
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'اضغط على أي اسم سر شائع لنسخه وفتح صفحة التشفير الرسمية في GitHub لإضافته، أو احذف الأسرار الموجودة مباشرة:',
                    style: TextStyle(
                        color: AppColors.textMuted, fontSize: 12, height: 1.4),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: presets.map((name) {
                      return ActionChip(
                        avatar: Icon(Icons.add_rounded,
                            size: 15, color: theme.accentBright),
                        label: Text(name,
                            style: const TextStyle(fontSize: 11.5)),
                        onPressed: () async {
                          await Clipboard.setData(ClipboardData(text: name));
                          await launchUrl(
                            Uri.parse(
                              'https://github.com/${widget.repo.owner}/${widget.repo.name}/settings/secrets/actions/new',
                            ),
                            mode: LaunchMode.externalApplication,
                          );
                        },
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 14),
                  if (loading)
                    const Padding(
                      padding: EdgeInsets.all(20),
                      child: Center(child: CircularProgressIndicator()),
                    )
                  else if (errMsg != null)
                    Text(errMsg!,
                        style: const TextStyle(
                            color: Colors.redAccent, fontSize: 12.5))
                  else if (secrets.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 14),
                      child: Text(
                        'لا توجد أسرار (Secrets) مضافة في هذا المستودع حالياً.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                            color: AppColors.textMuted, fontSize: 13),
                      ),
                    )
                  else
                    ...secrets.map((s) {
                      final sName = s['name'] ?? '';
                      final updated = (s['updated_at'] ?? '').split('T').first;
                      return Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        decoration: BoxDecoration(
                          color: Colors.black26,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: Colors.white12),
                        ),
                        child: ListTile(
                          dense: true,
                          leading: Icon(Icons.lock_rounded,
                              color: theme.accentBright, size: 19),
                          title: Text(
                            sName,
                            textDirection: TextDirection.ltr,
                            style: const TextStyle(
                                color: AppColors.textPrimary,
                                fontWeight: FontWeight.bold,
                                fontSize: 13),
                          ),
                          subtitle: Text(
                            'آخر تحديث: $updated',
                            style: const TextStyle(
                                color: AppColors.textMuted, fontSize: 11),
                          ),
                          trailing: IconButton(
                            icon: const Icon(Icons.delete_outline_rounded,
                                color: Colors.redAccent, size: 20),
                            onPressed: () async {
                              try {
                                await widget.gh.deleteRepoSecret(
                                  widget.repo.owner,
                                  widget.repo.name,
                                  sName,
                                );
                                await fetchSecrets();
                              } catch (e) {
                                setSheetState(() => errMsg = e.toString());
                              }
                            },
                          ),
                        ),
                      );
                    }),
                  const SizedBox(height: 10),
                  ElevatedButton.icon(
                    onPressed: () => launchUrl(
                      Uri.parse(
                        'https://github.com/${widget.repo.owner}/${widget.repo.name}/settings/secrets/actions/new',
                      ),
                      mode: LaunchMode.externalApplication,
                    ),
                    icon: const Icon(Icons.open_in_new_rounded, size: 18),
                    label: const Text('إضافة سر جديد في GitHub'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: theme.accent,
                      foregroundColor: theme.onAccent,
                      padding: const EdgeInsets.symmetric(vertical: 12),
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

  Future<void> _cleanRepoArtifactsDialog() async {
    showForgeSnack(context, 'جاري فحص ملفات البناء القديمة...');
    try {
      final artifacts = await widget.gh
          .listRepoArtifacts(widget.repo.owner, widget.repo.name);
      if (!mounted) return;
      if (artifacts.isEmpty) {
        showForgeSnack(context, 'لا توجد ملفات Artifacts قديمة في هذا المستودع.');
        return;
      }
      final totalBytes =
          artifacts.fold<int>(0, (sum, a) => sum + a.sizeInBytes);
      final totalMb = (totalBytes / (1024 * 1024)).toStringAsFixed(1);

      final confirm = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: AppColors.bgMid,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(22),
            side: const BorderSide(color: AppColors.cardBorder),
          ),
          title: const Row(
            children: [
              Icon(Icons.cleaning_services_rounded, color: AppColors.cyan),
              SizedBox(width: 10),
              Expanded(child: Text('تنظيف ملفات البناء')),
            ],
          ),
          content: Text(
            'تم العثور على ${artifacts.length} ملف بناء بحجم إجمالي $totalMb MB في مستودع ${widget.repo.name}.\n\nهل تريد حذفها لتفريغ مساحة حسابك في GitHub؟ (لن يتأثر الكود أو الـ Releases)',
            style: const TextStyle(color: AppColors.textMuted, height: 1.5),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('إلغاء'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.accent,
                foregroundColor: AppColors.onGold,
              ),
              child: const Text('حذف الكل الآن'),
            ),
          ],
        ),
      );
      if (confirm != true || !mounted) return;

      int deleted = 0;
      for (final a in artifacts) {
        try {
          await widget.gh.deleteArtifact(
              widget.repo.owner, widget.repo.name, a.id);
          deleted++;
        } catch (_) {}
      }
      if (mounted) {
        showForgeSnack(
          context,
          'تم حذف $deleted من أصل ${artifacts.length} ملف بناء (تم تفريغ ~$totalMb MB).',
        );
      }
    } catch (e) {
      if (mounted) showForgeSnack(context, 'تعذر التنظيف: $e');
    }
  }

  Future<void> _deleteRepositoryDialog() async {
    final confirmCtrl = TextEditingController();
    bool deleting = false;
    String? errText;

    final deleted = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          backgroundColor: AppColors.bgMid,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(22),
            side: BorderSide(color: Colors.redAccent.withAlpha(140)),
          ),
          title: const Row(
            children: [
              Icon(Icons.delete_forever_rounded, color: Colors.redAccent),
              SizedBox(width: 10),
              Expanded(
                child: Text(
                  'حذف المستودع نهائياً',
                  style: TextStyle(color: Colors.redAccent, fontSize: 17),
                ),
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'سيتم حذف المستودع "${widget.repo.name}" بالكامل مع جميع ملفاته وتاريخه. لا يمكن التراجع عن هذه العملية.',
                style: const TextStyle(
                    color: AppColors.textMuted, fontSize: 13, height: 1.5),
              ),
              const SizedBox(height: 12),
              Text(
                'للتأكيد، اكتب اسم المستودع: ${widget.repo.name}',
                style: const TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 12.5,
                    fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: confirmCtrl,
                textDirection: TextDirection.ltr,
                style: const TextStyle(color: AppColors.textPrimary),
                decoration: InputDecoration(
                  hintText: widget.repo.name,
                  hintStyle: const TextStyle(color: Colors.white30),
                  filled: true,
                  fillColor: Colors.black26,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide.none,
                  ),
                ),
                onChanged: (_) => setDlgState(() => errText = null),
              ),
              if (errText != null) ...[
                const SizedBox(height: 8),
                Text(
                  errText!,
                  style: const TextStyle(color: Colors.redAccent, fontSize: 12),
                ),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: deleting ? null : () => Navigator.pop(ctx, false),
              child: const Text('إلغاء'),
            ),
            ElevatedButton(
              onPressed: deleting
                  ? null
                  : () async {
                      if (confirmCtrl.text.trim() != widget.repo.name) {
                        setDlgState(() => errText = 'الاسم غير مطابق.');
                        return;
                      }
                      setDlgState(() {
                        deleting = true;
                        errText = null;
                      });
                      try {
                        await widget.gh.deleteRepository(
                            widget.repo.owner, widget.repo.name);
                        if (ctx.mounted) Navigator.pop(ctx, true);
                      } catch (e) {
                        setDlgState(() {
                          deleting = false;
                          errText = e.toString().replaceFirst('Exception: ', '');
                        });
                      }
                    },
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.redAccent,
                foregroundColor: Colors.white,
              ),
              child: deleting
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                          strokeWidth: 2, color: Colors.white),
                    )
                  : const Text('تأكيد الحذف'),
            ),
          ],
        ),
      ),
    );
    confirmCtrl.dispose();

    if (deleted == true && mounted) {
      showForgeSnack(context, 'تم حذف المستودع ${widget.repo.name} بنجاح.');
      Navigator.pop(context);
    }
  }

  Future<void> _triggerNewBuild() async {
    try {
      await widget.gh.triggerWorkflow(
        owner: widget.repo.owner,
        repo: widget.repo.name,
        branch: _activeBranch,
      );
      await NotificationService.requestPermission();
      _forcePollUntil = DateTime.now().add(const Duration(seconds: 60));
      BuildMonitorService.instance.watchRepo(
        gh: widget.gh,
        owner: widget.repo.owner,
        repo: widget.repo.name,
      );
      showForgeSnack(context, 'تم إرسال أمر البناء بنجاح! ستتحدث المراحل تلقائياً وسنصلك إشعار عند الانتهاء 🔔');
      await Future.delayed(const Duration(seconds: 3));
      _loadRuns(silent: true);
    } catch (e) {
      showForgeSnack(context, e.toString());
    }
  }

  void _openRunSheet(WorkflowRun run) {
    showModalBottomSheet(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      backgroundColor: AppColors.bgMid,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(30)),
      ),
      builder: (_) => _RunDetailsSheet(
        gh: widget.gh,
        repo: widget.repo,
        run: run,
        onActionDone: () => _loadRuns(),
        onBuildDownloaded: widget.onBuildDownloaded,
      ),
    );
  }

  Future<void> _openFileByPath(String path, {int size = 0}) async {
    if (size > 1024 * 1024) {
      showForgeSnack(context, 'حجم الملف أكبر من 1 ميجابايت ولا يمكن تحريره نصياً.');
      return;
    }
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => const Center(child: CircularProgressIndicator()),
    );
    try {
      final data = await widget.gh.getFileContent(
        widget.repo.owner,
        widget.repo.name,
        path,
        _activeBranch,
      );
      if (!mounted) return;
      Navigator.pop(context);
      final saved = await Navigator.push<dynamic>(
        context,
        MaterialPageRoute(
          builder: (_) => _CodeEditorScreen(
            gh: widget.gh,
            repo: widget.repo,
            filePath: path,
            initialContent: data['content'] as String,
            sha: data['sha'] as String,
          ),
        ),
      );
      if (saved == true || saved == 'rebuild') {
        _loadFiles();
        _loadCommits();
        if (saved == 'rebuild') {
          _tabController.animateTo(0);
          _triggerNewBuild();
        } else {
          _loadRuns();
        }
      }
    } catch (e) {
      if (mounted) Navigator.pop(context);
      showForgeSnack(context, 'تعذر فتح الملف: $e');
    }
  }

  Future<void> _openStoreListingGenerator() async {
    var key = await StorageService.getGeminiApiKey();
    if (key == null || key.isEmpty) {
      final kCtrl = TextEditingController();
      if (!mounted) return;
      final okKey = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('أدخل مفتاح Gemini API المجاني',
              style: TextStyle(color: AppColors.textPrimary, fontSize: 16)),
          content: TextField(
            controller: kCtrl,
            textDirection: TextDirection.ltr,
            style: const TextStyle(color: AppColors.textPrimary),
            decoration: const InputDecoration(labelText: 'AIzaSy...'),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('إلغاء'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('حفظ وتوليد'),
            ),
          ],
        ),
      );
      if (okKey != true || kCtrl.text.trim().isEmpty) return;
      key = kCtrl.text.trim();
      await StorageService.saveGeminiApiKey(key);
    }

    if (!mounted) return;
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => const Center(
        child: CircularProgressIndicator(color: AppColors.accentBright),
      ),
    );

    try {
      String pubContent = '';
      String mainSnippet = '';
      try {
        final p = await widget.gh.getFileContent(
            widget.repo.owner, widget.repo.name, 'pubspec.yaml', _activeBranch);
        pubContent = (p['content'] ?? '').toString();
      } catch (_) {}
      try {
        final m = await widget.gh.getFileContent(
            widget.repo.owner, widget.repo.name, 'lib/main.dart', _activeBranch);
        mainSnippet = (m['content'] ?? '').toString();
      } catch (_) {}

      final kit = await AiFixerService.generateStoreListing(
        apiKey: key,
        appName: widget.repo.name,
        pubspecContent: pubContent,
        mainDartSnippet: mainSnippet,
      );
      if (mounted) Navigator.pop(context);
      if (!mounted) return;

      showModalBottomSheet(
        context: context,
      useSafeArea: true,
        isScrollControlled: true,
        backgroundColor: AppColors.bgMid,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(30)),
        ),
        builder: (_) => DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.78,
          maxChildSize: 0.94,
          builder: (_, ctrl) => ListView(
            controller: ctrl,
            padding: const EdgeInsets.all(20),
            children: [
              Row(
                children: [
                  const Icon(Icons.storefront_rounded,
                      color: AppColors.accentBright),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text(
                      'حزمة النشر على Google Play 🏪',
                      style: TextStyle(
                        color: AppColors.accentBright,
                        fontWeight: FontWeight.bold,
                        fontSize: 16,
                      ),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.copy_rounded,
                        color: AppColors.accentBright),
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: kit));
                      showForgeSnack(context, 'تم نسخ وصف المتجر وسياسة الخصوصية!');
                    },
                  ),
                  IconButton(
                    icon: const Icon(Icons.share_rounded,
                        color: AppColors.accentBright),
                    onPressed: () =>
                        SharePlus.instance.share(ShareParams(text: kit)),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              SelectableText(
                kit,
                style: const TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: 13.5,
                  height: 1.65,
                ),
              ),
            ],
          ),
        ),
      );
    } catch (e) {
      if (mounted) Navigator.pop(context);
      if (mounted) showForgeSnack(context, 'فشل توليد صفحة المتجر: $e');
    }
  }

  Future<void> _openBranchesAndReleasesSheet() async {
    List<String> branches = [_activeBranch];
    try {
      branches = await widget.gh.listBranches(widget.repo.owner, widget.repo.name);
    } catch (_) {}
    if (!mounted) return;

    final newBranchCtrl = TextEditingController();
    bool creating = false;

    await showModalBottomSheet(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      backgroundColor: AppColors.bgMid,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(30)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.72,
          maxChildSize: 0.92,
          builder: (_, ctrl) => ListView(
            controller: ctrl,
            padding: const EdgeInsets.all(20),
            children: [
              const Row(
                children: [
                  Icon(Icons.account_tree_rounded, color: AppColors.accentBright),
                  SizedBox(width: 8),
                  Text(
                    'إدارة الفروع وأرشيف الإصدارات',
                    style: TextStyle(
                      color: AppColors.accentBright,
                      fontWeight: FontWeight.bold,
                      fontSize: 16,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              const Text('الفروع المتاحة (اضغط للتبديل):',
                  style: TextStyle(color: AppColors.textMuted, fontSize: 12.5)),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: branches.map((b) {
                  return ChoiceChip(
                    label: Text(b),
                    selected: _activeBranch == b,
                    onSelected: (_) {
                      setState(() => _activeBranch = b);
                      Navigator.pop(ctx);
                      _loadFiles();
                      _loadCommits();
                      showForgeSnack(context, 'تم التبديل إلى الفرع: $b');
                    },
                  );
                }).toList(),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: newBranchCtrl,
                      textDirection: TextDirection.ltr,
                      style: const TextStyle(color: AppColors.textPrimary),
                      decoration: const InputDecoration(
                        labelText: 'إنشاء فرع جديد (مثال: dev)',
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  ElevatedButton(
                    onPressed: creating
                        ? null
                        : () async {
                            final nb = newBranchCtrl.text.trim();
                            if (nb.isEmpty ||
                                !RegExp(r'^[a-zA-Z0-9._/-]+$').hasMatch(nb)) {
                              showForgeSnack(context, 'اسم الفرع غير صالح.');
                              return;
                            }
                            setModalState(() => creating = true);
                            try {
                              await widget.gh.createBranch(
                                owner: widget.repo.owner,
                                repo: widget.repo.name,
                                newBranchName: nb,
                                fromBranch: _activeBranch,
                              );
                              setState(() => _activeBranch = nb);
                              if (mounted) {
                                Navigator.pop(ctx);
                                _loadFiles();
                                _loadCommits();
                                showForgeSnack(
                                    context, 'تم إنشاء الفرع $nb والتبديل إليه!');
                              }
                            } catch (e) {
                              setModalState(() => creating = false);
                              if (mounted) {
                                showForgeSnack(context, 'فشل إنشاء الفرع: $e');
                              }
                            }
                          },
                    child: Text(creating ? '...' : 'إنشاء'),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              const Divider(),
              const SizedBox(height: 10),
              Text(
                'أرشيف الإصدارات (${_releases.length})',
                style: const TextStyle(
                  color: AppColors.textPrimary,
                  fontWeight: FontWeight.bold,
                  fontSize: 15,
                ),
              ),
              const SizedBox(height: 8),
              if (_releases.isEmpty)
                const Text(
                  'لا توجد إصدارات منشورة بعد لهذا المستودع.',
                  style: TextStyle(color: AppColors.textMuted, fontSize: 13),
                )
              else
                ..._releases.map((rel) {
                  final link = rel.directApkUrl.isNotEmpty
                      ? rel.directApkUrl
                      : rel.htmlUrl;
                  return GlassCard(
                    margin: const EdgeInsets.only(bottom: 10),
                    padding: const EdgeInsets.all(12),
                    child: Row(
                      children: [
                        const Icon(Icons.new_releases_rounded,
                            color: AppColors.accentBright),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(rel.tagName,
                                  style: const TextStyle(
                                      color: AppColors.textPrimary,
                                      fontWeight: FontWeight.bold)),
                              Text(rel.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                      color: AppColors.textMuted, fontSize: 12)),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: 'QR',
                          icon: const Icon(Icons.qr_code_2_rounded,
                              color: AppColors.accentBright),
                          onPressed: () => _showQrCodeDialog(link, rel.tagName),
                        ),
                        IconButton(
                          tooltip: 'نسخ',
                          icon: const Icon(Icons.copy_rounded,
                              color: AppColors.accentBright),
                          onPressed: () {
                            Clipboard.setData(ClipboardData(text: link));
                            showForgeSnack(context, 'تم نسخ رابط ${rel.tagName}');
                          },
                        ),
                      ],
                    ),
                  );
                }),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openAiFeatureEditor() async {
    var key = await StorageService.getGeminiApiKey();
    if (key == null || key.isEmpty) {
      final kCtrl = TextEditingController();
      if (!mounted) return;
      final okKey = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: AppColors.bgMid,
          title: const Text('أدخل مفتاح Gemini API المجاني',
              style: TextStyle(color: AppColors.textPrimary, fontSize: 16)),
          content: TextField(
            controller: kCtrl,
            textDirection: TextDirection.ltr,
            style: const TextStyle(color: AppColors.textPrimary),
            decoration: const InputDecoration(
              labelText: 'AIzaSy...',
              labelStyle: TextStyle(color: AppColors.textMuted),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('إلغاء'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('حفظ ومتابعة'),
            ),
          ],
        ),
      );
      if (okKey != true || kCtrl.text.trim().isEmpty) return;
      key = kCtrl.text.trim();
      await StorageService.saveGeminiApiKey(key);
    }

    final reqCtrl = TextEditingController();
    if (!mounted) return;
    final go = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.bgMid,
        title: const Text('تطوير المشروع بالذكاء الاصطناعي ✨',
            style: TextStyle(color: AppColors.textPrimary, fontSize: 16)),
        content: TextField(
          controller: reqCtrl,
          maxLines: 4,
          style: const TextStyle(color: AppColors.textPrimary, fontSize: 13.5),
          decoration: const InputDecoration(
            hintText:
                'مثال: أضف زر تبديل الوضع الفاتح والداكن أو غيّر اللون الرئيسي للأزرق...',
            hintStyle: TextStyle(color: AppColors.textMuted),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('إلغاء'),
          ),
          ElevatedButton.icon(
            onPressed: () => Navigator.pop(ctx, true),
            icon: const Icon(Icons.auto_awesome_rounded, size: 16),
            label: const Text('تجهيز التعديل'),
          ),
        ],
      ),
    );
    if (go != true || reqCtrl.text.trim().isEmpty) return;

    if (!mounted) return;
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => const Center(child: CircularProgressIndicator()),
    );

    try {
      final tree = _files.isNotEmpty
          ? _files
          : await widget.gh.listRepoFiles(
              widget.repo.owner,
              widget.repo.name,
              _activeBranch,
            );
      final filePaths =
          tree.where((e) => !e.isDir).map((e) => e.path).toList();

      final patch = await AiFixerService.proposeFeatureEdit(
        apiKey: key,
        instruction: reqCtrl.text.trim(),
        repoFilePaths: filePaths,
        readFileWithSha: (p) => widget.gh.getFileContent(
          widget.repo.owner,
          widget.repo.name,
          p,
          _activeBranch,
        ),
      );
      if (mounted) Navigator.pop(context);
      if (!mounted) return;

      bool applying = false;
      await showModalBottomSheet(
        context: context,
      useSafeArea: true,
        isScrollControlled: true,
        backgroundColor: AppColors.bgMid,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(30)),
        ),
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setModalState) => DraggableScrollableSheet(
            expand: false,
            initialChildSize: 0.78,
            maxChildSize: 0.94,
            builder: (_, scrollCtrl) => ListView(
              controller: scrollCtrl,
              padding: const EdgeInsets.all(18),
              children: [
                const Row(
                  children: [
                    Icon(Icons.auto_awesome_rounded, color: AppColors.cyan),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'مراجعة التعديل المقترح (AI Feature Editor)',
                        style: TextStyle(
                          color: AppColors.textPrimary,
                          fontWeight: FontWeight.bold,
                          fontSize: 15.5,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  'الملف: ${patch.filePath}',
                  textDirection: TextDirection.ltr,
                  style: const TextStyle(
                      color: AppColors.cyan,
                      fontFamily: 'monospace',
                      fontSize: 12.5),
                ),
                const SizedBox(height: 6),
                Text(patch.summary,
                    style: const TextStyle(
                        color: AppColors.textPrimary, fontSize: 13.5)),
                const SizedBox(height: 12),
                _buildSimpleDiffBox(patch.originalContent, patch.fixedContent),
                const SizedBox(height: 14),
                ElevatedButton.icon(
                  onPressed: applying
                      ? null
                      : () async {
                          setModalState(() => applying = true);
                          try {
                            await widget.gh.putFileContent(
                              owner: widget.repo.owner,
                              repo: widget.repo.name,
                              path: patch.filePath,
                              content: patch.fixedContent,
                              branch: _activeBranch,
                              commitMessage:
                                  'AppForge AI Feature: ${patch.filePath}',
                              existingSha: patch.fileSha,
                            );
                            await widget.gh.triggerWorkflow(
                              owner: widget.repo.owner,
                              repo: widget.repo.name,
                              branch: _activeBranch,
                            );
                            if (mounted) {
                              Navigator.pop(ctx);
                              showForgeSnack(context,
                                  'تم تطبيق التعديل وبدء بناء جديد تلقائياً!');
                              _loadFiles();
                              _loadCommits();
                              _loadRuns();
                            }
                          } catch (e) {
                            setModalState(() => applying = false);
                            if (mounted) {
                              showForgeSnack(context, 'فشل التطبيق: $e');
                            }
                          }
                        },
                  icon: const Icon(Icons.bolt_rounded),
                  label: Text(applying
                      ? 'جاري الرفع وتشغيل البناء...'
                      : 'تطبيق التعديل وإعادة البناء الآن ⚡'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.accent,
                    foregroundColor: AppColors.onGold,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    } catch (e) {
      if (mounted) Navigator.pop(context);
      if (mounted) showForgeSnack(context, 'تعذر التطوير الذكي: $e');
    }
  }

  Future<void> _openWhiteLabelCloner() async {
    final newRepoCtrl =
        TextEditingController(text: '${widget.repo.name}-v2');
    final newLabelCtrl = TextEditingController();
    final newPkgCtrl = TextEditingController(text: 'com.myapp.clone');
    bool isPriv = widget.repo.isPrivate;
    bool cloning = false;

    await showModalBottomSheet(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      backgroundColor: AppColors.bgMid,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(30)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => Padding(
          padding: EdgeInsets.fromLTRB(
            20,
            20,
            20,
            20 + MediaQuery.of(ctx).viewInsets.bottom,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'استنساخ وتخصيص سريع (White-Label Cloner)',
                style: TextStyle(
                  color: AppColors.textPrimary,
                  fontWeight: FontWeight.bold,
                  fontSize: 16,
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: newRepoCtrl,
                textDirection: TextDirection.ltr,
                style: const TextStyle(color: AppColors.textPrimary),
                decoration: const InputDecoration(
                  labelText: 'اسم المستودع الجديد (بالإنجليزية)',
                  labelStyle: TextStyle(color: AppColors.textMuted),
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: newLabelCtrl,
                style: const TextStyle(color: AppColors.textPrimary),
                decoration: const InputDecoration(
                  labelText: 'اسم التطبيق الجديد على الهاتف',
                  labelStyle: TextStyle(color: AppColors.textMuted),
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: newPkgCtrl,
                textDirection: TextDirection.ltr,
                style: const TextStyle(color: AppColors.textPrimary),
                decoration: const InputDecoration(
                  labelText: 'معرّف الحزمة الجديد (Package ID)',
                  labelStyle: TextStyle(color: AppColors.textMuted),
                ),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('مستودع خاص (Private)',
                    style:
                        TextStyle(color: AppColors.textPrimary, fontSize: 13)),
                value: isPriv,
                activeColor: AppColors.accentBright,
                onChanged: (v) => setModalState(() => isPriv = v),
              ),
              const SizedBox(height: 10),
              ElevatedButton.icon(
                onPressed: cloning
                    ? null
                    : () async {
                        final rName = newRepoCtrl.text.trim();
                        if (rName.isEmpty ||
                            !RegExp(r'^[a-zA-Z0-9._-]+$').hasMatch(rName)) {
                          showForgeSnack(context,
                              'اسم المستودع يجب أن يكون بالإنجليزية بدون فراغات.');
                          return;
                        }
                        setModalState(() => cloning = true);
                        try {
                          final zipBytes = await widget.gh.downloadRepoZipFromUrl(
                              '${widget.repo.owner}/${widget.repo.name}');
                          final extracted =
                              ProjectBuilderService.extractZipSafely(zipBytes);
                          final ready = ProjectBuilderService.applyCustomizations(
                            projectFiles: extracted,
                            config: PreBuildConfig(
                              appLabel: newLabelCtrl.text.trim(),
                              packageId: newPkgCtrl.text.trim(),
                              versionName: '1.0.0',
                              versionCode: 1,
                              outputFormat: BuildOutputFormat.apkOnly,
                              autoInjectWorkflow: true,
                              publishDirectRelease: true,
                              autoIncrementVersion: true,
                            ),
                          );
                          final created = await widget.gh.createRepo(
                            name: rName,
                            isPrivate: isPriv,
                          );
                          await Future.delayed(const Duration(seconds: 2));
                          await widget.gh.pushFilesAtomic(
                            owner: created.owner,
                            repo: created.name,
                            branch: created.defaultBranch,
                            files: ready,
                            commitMessage:
                                'AppForge White-Label Clone from ${widget.repo.name}',
                          );
                          if (mounted) {
                            Navigator.pop(ctx);
                            showForgeSnack(context,
                                'تم استنساخ المشروع إلى ${created.name} وبدء البناء!');
                            Navigator.pushReplacement(
                              context,
                              MaterialPageRoute(
                                builder: (_) => RepoDetailScreen(
                                  gh: widget.gh,
                                  repo: created,
                                  onBuildDownloaded: widget.onBuildDownloaded,
                                ),
                              ),
                            );
                          }
                        } catch (e) {
                          setModalState(() => cloning = false);
                          if (mounted) {
                            showForgeSnack(context, 'فشل الاستنساخ: $e');
                          }
                        }
                      },
                icon: cloning
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                            strokeWidth: 2, color: Colors.white),
                      )
                    : const Icon(Icons.copy_all_rounded),
                label: Text(cloning
                    ? 'جاري الاستنساخ والتخصيص...'
                    : 'استنساخ وبدء البناء الآن'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.accent,
                  foregroundColor: AppColors.onGold,
                  padding: const EdgeInsets.symmetric(vertical: 13),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _createNewFileDialog() async {
    final pathCtrl = TextEditingController();
    final contentCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.bgMid,
        title: const Text('إنشاء ملف جديد',
            style: TextStyle(color: AppColors.textPrimary)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: pathCtrl,
              textDirection: TextDirection.ltr,
              style: const TextStyle(color: AppColors.textPrimary),
              decoration: const InputDecoration(
                labelText: 'مسار الملف (مثال: lib/notes.dart)',
                labelStyle: TextStyle(color: AppColors.textMuted),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: contentCtrl,
              maxLines: 4,
              textDirection: TextDirection.ltr,
              style: const TextStyle(color: AppColors.textPrimary),
              decoration: const InputDecoration(
                labelText: 'المحتوى',
                labelStyle: TextStyle(color: AppColors.textMuted),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('إلغاء'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('حفظ ورفع'),
          ),
        ],
      ),
    );
    if (ok == true && pathCtrl.text.trim().isNotEmpty) {
      try {
        await widget.gh.putFileContent(
          owner: widget.repo.owner,
          repo: widget.repo.name,
          path: pathCtrl.text.trim(),
          content: contentCtrl.text,
          branch: _activeBranch,
          commitMessage: 'AppForge: create ${pathCtrl.text.trim()}',
        );
        showForgeSnack(context, 'تم إنشاء الملف بنجاح.');
        _loadFiles();
        _loadCommits();
      } catch (e) {
        showForgeSnack(context, 'فشل إنشاء الملف: $e');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final filteredFiles = _files
        .where((f) =>
            _fileQuery.isEmpty ||
            f.path.toLowerCase().contains(_fileQuery.toLowerCase()))
        .toList();

    return ForgeScaffold(
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(widget.repo.name, style: const TextStyle(fontSize: 16)),
            Text(
              'الفرع: $_activeBranch',
              style: const TextStyle(color: AppColors.accentBright, fontSize: 11),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'بدء بناء جديد',
            icon: const Icon(Icons.play_circle_fill_rounded,
                color: AppColors.accentBright),
            onPressed: _triggerNewBuild,
          ),
          IconButton(
            tooltip: 'تحديث',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: () {
              _loadRuns();
              _loadFiles();
              _loadCommits();
            },
          ),
          PopupMenuButton<String>(
            tooltip: 'أدوات متقدمة',
            color: AppColors.bgMid,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
              side: const BorderSide(color: AppColors.cardBorder),
            ),
            onSelected: (val) {
              if (val == 'ai_edit') _openAiFeatureEditor();
              if (val == 'store_kit') _openStoreListingGenerator();
              if (val == 'branches') _openBranchesAndReleasesSheet();
              if (val == 'clone') _openWhiteLabelCloner();
              if (val == 'issues') _openIssuesSheet();
              if (val == 'pull_requests') _openPullRequestsSheet();
              if (val == 'version_bump') _openVersionBumperDialog();
              if (val == 'roadmap') _openProjectRoadmapSheet();
              if (val == 'backup_zip') _downloadRepoBackupZip();
              if (val == 'toggle_privacy') _togglePrivacyDialog();
              if (val == 'secrets') _openSecretsManagerSheet();
              if (val == 'clean_artifacts') _cleanRepoArtifactsDialog();
              if (val == 'delete_repo') _deleteRepositoryDialog();
            },
            itemBuilder: (_) => const [
              PopupMenuItem(
                value: 'ai_edit',
                child: Row(children: [
                  Icon(Icons.auto_awesome_rounded,
                      color: AppColors.accentBright, size: 19),
                  SizedBox(width: 10),
                  Text('تطوير بالذكاء الاصطناعي ✨'),
                ]),
              ),
              PopupMenuItem(
                value: 'store_kit',
                child: Row(children: [
                  Icon(Icons.storefront_rounded,
                      color: AppColors.accentBright, size: 19),
                  SizedBox(width: 10),
                  Text('تجهيز صفحة Google Play 🏪'),
                ]),
              ),
              PopupMenuItem(
                value: 'branches',
                child: Row(children: [
                  Icon(Icons.account_tree_rounded,
                      color: AppColors.accentBright, size: 19),
                  SizedBox(width: 10),
                  Text('الفروع وأرشيف الإصدارات'),
                ]),
              ),
              PopupMenuItem(
                value: 'clone',
                child: Row(children: [
                  Icon(Icons.copy_all_rounded,
                      color: AppColors.accentBright, size: 19),
                  SizedBox(width: 10),
                  Text('استنساخ وتخصيص سريع'),
                ]),
              ),
              PopupMenuItem(
                value: 'issues',
                child: Row(children: [
                  Icon(Icons.bug_report_rounded,
                      color: AppColors.accentBright, size: 19),
                  SizedBox(width: 10),
                  Text('مهام ومشاكل المشروع (Issues)'),
                ]),
              ),
              PopupMenuItem(
                value: 'pull_requests',
                child: Row(children: [
                  Icon(Icons.merge_type_rounded,
                      color: AppColors.accentBright, size: 19),
                  SizedBox(width: 10),
                  Text('طلبات الدمج (Pull Requests)'),
                ]),
              ),
              PopupMenuItem(
                value: 'version_bump',
                child: Row(children: [
                  Icon(Icons.upgrade_rounded,
                      color: AppColors.accentBright, size: 19),
                  SizedBox(width: 10),
                  Text('رفع رقم الإصدار تلقائياً (Bump)'),
                ]),
              ),
              PopupMenuItem(
                value: 'roadmap',
                child: Row(children: [
                  Icon(Icons.checklist_rtl_rounded,
                      color: AppColors.cyan, size: 19),
                  SizedBox(width: 10),
                  Text('مفكرة وخريطة طريق المشروع'),
                ]),
              ),
              PopupMenuItem(
                value: 'backup_zip',
                child: Row(children: [
                  Icon(Icons.archive_rounded,
                      color: AppColors.cyan, size: 19),
                  SizedBox(width: 10),
                  Text('تحميل نسخة احتياطية ZIP'),
                ]),
              ),
              PopupMenuItem(
                value: 'toggle_privacy',
                child: Row(children: [
                  Icon(Icons.lock_person_rounded,
                      color: Colors.amber, size: 19),
                  SizedBox(width: 10),
                  Text('تبديل الخصوصية (عام / خاص)'),
                ]),
              ),
              PopupMenuItem(
                value: 'secrets',
                child: Row(children: [
                  Icon(Icons.vpn_key_rounded,
                      color: AppColors.accentBright, size: 19),
                  SizedBox(width: 10),
                  Text('إدارة أسرار المستودع (Secrets)'),
                ]),
              ),
              PopupMenuItem(
                value: 'clean_artifacts',
                child: Row(children: [
                  Icon(Icons.cleaning_services_rounded,
                      color: AppColors.cyan, size: 19),
                  SizedBox(width: 10),
                  Text('تنظيف ملفات البناء (Artifacts)'),
                ]),
              ),
              PopupMenuItem(
                value: 'delete_repo',
                child: Row(children: [
                  Icon(Icons.delete_forever_rounded,
                      color: Colors.redAccent, size: 19),
                  SizedBox(width: 10),
                  Text('حذف المستودع نهائياً',
                      style: TextStyle(color: Colors.redAccent)),
                ]),
              ),
            ],
          ),
        ],
        bottom: TabBar(
          controller: _tabController,
          indicatorColor: AppColors.accentBright,
          labelColor: AppColors.accentBright,
          unselectedLabelColor: AppColors.textMuted,
          tabs: const [
            Tab(icon: Icon(Icons.build_circle_outlined), text: 'البناء'),
            Tab(icon: Icon(Icons.code_rounded), text: 'الملفات'),
            Tab(icon: Icon(Icons.history_rounded), text: 'التعديلات'),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabController,
        children: [
          // Tab 1: Builds & Direct Public Release Link
          _loadingRuns
              ? const Center(child: CircularProgressIndicator())
              : _runsError != null
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(20),
                        child: Text(_runsError!,
                            style: const TextStyle(color: Colors.redAccent)),
                      ),
                    )
                  : RefreshIndicator(
                      onRefresh: _loadRuns,
                      child: ListView(
                        padding: const EdgeInsets.all(14),
                        children: [
                          Container(
                            margin: const EdgeInsets.only(bottom: 10),
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                            decoration: BoxDecoration(
                              color: AppColors.cardFill,
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(color: AppColors.cardBorder),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  _runs.any((r) => r.isActive)
                                      ? Icons.sensors_rounded
                                      : Icons.autorenew_rounded,
                                  size: 17,
                                  color: AppColors.accentBright,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    _runs.any((r) => r.isActive)
                                        ? 'تحديث تلقائي مباشر كل 4 ثوانٍ أثناء البناء'
                                        : 'مراقبة البناء التلقائية جاهزة (كل 4 ثوانٍ)',
                                    style: const TextStyle(
                                      color: AppColors.textPrimary,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (_releases.isNotEmpty) _buildDirectReleaseBanner(_releases.first),
                          if (_runs.isEmpty)
                            Padding(
                              padding: const EdgeInsets.only(top: 60),
                              child: Column(
                                children: [
                                  const Icon(Icons.rocket_outlined,
                                      size: 56, color: AppColors.textMuted),
                                  const SizedBox(height: 12),
                                  const Text('لا توجد عمليات بناء حتى الآن',
                                      style: TextStyle(color: AppColors.textMuted)),
                                  const SizedBox(height: 14),
                                  ElevatedButton.icon(
                                    onPressed: _triggerNewBuild,
                                    icon: const Icon(Icons.play_arrow_rounded),
                                    label: const Text('ابدأ أول بناء'),
                                  ),
                                ],
                              ),
                            )
                          else
                            ..._runs.map(_buildRunCard),
                        ],
                      ),
                    ),

          // Tab 2: Files & Global Code Search
          Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
                child: Row(
                  children: [
                    ChoiceChip(
                      label: const Text('تصفح الملفات'),
                      selected: !_codeSearchMode,
                      onSelected: (_) => setState(() => _codeSearchMode = false),
                    ),
                    const SizedBox(width: 8),
                    ChoiceChip(
                      label: const Text('بحث داخل الكود'),
                      selected: _codeSearchMode,
                      onSelected: (_) => setState(() => _codeSearchMode = true),
                    ),
                    const Spacer(),
                    IconButton.filled(
                      onPressed: _createNewFileDialog,
                      style: IconButton.styleFrom(
                          backgroundColor: AppColors.accent),
                      icon: const Icon(Icons.note_add_rounded,
                          color: Colors.white),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
                child: _codeSearchMode
                    ? Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _codeSearchCtrl,
                              textDirection: TextDirection.ltr,
                              onSubmitted: (_) => _runGlobalCodeSearch(),
                              style: const TextStyle(color: AppColors.textPrimary),
                              decoration: InputDecoration(
                                hintText: 'ابحث عن دالة أو نص داخل كل الكود...',
                                hintStyle: const TextStyle(color: AppColors.textMuted),
                                filled: true,
                                fillColor: Colors.black26,
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(18),
                                  borderSide: BorderSide.none,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          ElevatedButton(
                            onPressed: _searchingCode ? null : _runGlobalCodeSearch,
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppColors.cyan,
                              foregroundColor: AppColors.onGold,
                            ),
                            child: const Text('بحث'),
                          ),
                        ],
                      )
                    : TextField(
                        onChanged: (v) => setState(() => _fileQuery = v),
                        style: const TextStyle(color: AppColors.textPrimary),
                        decoration: InputDecoration(
                          hintText: 'ابحث باسم الملف...',
                          hintStyle: const TextStyle(color: AppColors.textMuted),
                          prefixIcon: const Icon(Icons.search_rounded,
                              color: AppColors.textMuted),
                          filled: true,
                          fillColor: Colors.black26,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(18),
                            borderSide: BorderSide.none,
                          ),
                          contentPadding: const EdgeInsets.symmetric(vertical: 0),
                        ),
                      ),
              ),
              Expanded(
                child: _codeSearchMode
                    ? _searchingCode
                        ? const Center(child: CircularProgressIndicator())
                        : _codeHits.isEmpty
                            ? const Center(
                                child: Text(
                                  'اكتب كلمة واضغط «بحث» للبحث داخل جميع ملفات المشروع',
                                  style: TextStyle(color: AppColors.textMuted),
                                ),
                              )
                            : ListView.builder(
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 14),
                                itemCount: _codeHits.length,
                                itemBuilder: (_, i) {
                                  final hit = _codeHits[i];
                                  return GlassCard(
                                    margin: const EdgeInsets.only(bottom: 8),
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 14, vertical: 8),
                                    child: ListTile(
                                      contentPadding: EdgeInsets.zero,
                                      leading: const Icon(Icons.find_in_page_rounded,
                                          color: AppColors.accentBright),
                                      title: Text(
                                        hit.path,
                                        textDirection: TextDirection.ltr,
                                        style: const TextStyle(
                                            color: AppColors.textPrimary,
                                            fontSize: 13.5),
                                      ),
                                      onTap: () => _openFileByPath(hit.path),
                                    ),
                                  );
                                },
                              )
                    : _loadingFiles
                        ? const Center(child: CircularProgressIndicator())
                        : _filesError != null
                            ? Center(
                                child: Text(_filesError!,
                                    style: const TextStyle(
                                        color: Colors.redAccent)),
                              )
                            : ListView.builder(
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 14),
                                itemCount: filteredFiles.length,
                                itemBuilder: (_, i) {
                                  final item = filteredFiles[i];
                                  return GlassCard(
                                    margin: const EdgeInsets.only(bottom: 8),
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 14, vertical: 10),
                                    child: ListTile(
                                      contentPadding: EdgeInsets.zero,
                                      leading: const Icon(
                                          Icons.description_outlined,
                                          color: AppColors.cyan),
                                      title: Text(
                                        item.path,
                                        textDirection: TextDirection.ltr,
                                        style: const TextStyle(
                                            color: AppColors.textPrimary,
                                            fontSize: 13.5),
                                      ),
                                      subtitle: Text(
                                        '${(item.size / 1024).toStringAsFixed(1)} KB',
                                        style: const TextStyle(
                                            color: AppColors.textMuted,
                                            fontSize: 11.5),
                                      ),
                                      trailing: IconButton(
                                        icon: const Icon(Icons.delete_outline,
                                            color: Colors.redAccent, size: 20),
                                        onPressed: () async {
                                          try {
                                            await widget.gh.deleteFile(
                                              owner: widget.repo.owner,
                                              repo: widget.repo.name,
                                              path: item.path,
                                              sha: item.sha,
                                              branch: _activeBranch,
                                            );
                                            showForgeSnack(
                                                context, 'تم حذف ${item.path}');
                                            _loadFiles();
                                            _loadCommits();
                                          } catch (e) {
                                            showForgeSnack(
                                                context, 'فشل الحذف: $e');
                                          }
                                        },
                                      ),
                                      onTap: () => _openFileByPath(item.path,
                                          size: item.size),
                                    ),
                                  );
                                },
                              ),
              ),
            ],
          ),

          // Tab 3: Commit History
          _loadingCommits
              ? const Center(child: CircularProgressIndicator())
              : _commits.isEmpty
                  ? const Center(
                      child: Text('لا يوجد سجل تعديلات بعد',
                          style: TextStyle(color: AppColors.textMuted)),
                    )
                  : RefreshIndicator(
                      onRefresh: _loadCommits,
                      child: ListView.builder(
                        padding: const EdgeInsets.all(14),
                        itemCount: _commits.length,
                        itemBuilder: (_, i) {
                          final c = _commits[i];
                          return GlassCard(
                            margin: const EdgeInsets.only(bottom: 10),
                            child: Row(
                              children: [
                                const Icon(Icons.commit_rounded,
                                    color: AppColors.accentBright),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        c.message,
                                        style: const TextStyle(
                                          color: AppColors.textPrimary,
                                          fontWeight: FontWeight.w600,
                                          fontSize: 14,
                                        ),
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        '${c.author} • ${c.date} • ${c.shortSha}',
                                        style: const TextStyle(
                                          color: AppColors.textMuted,
                                          fontSize: 11.5,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                IconButton(
                                  tooltip: 'عرض الفروقات والاسترجاع (Diff)',
                                  icon: const Icon(Icons.difference_rounded,
                                      size: 20, color: AppColors.cyan),
                                  onPressed: () => _openCommitDiffSheet(c),
                                ),
                                IconButton(
                                  tooltip: 'نسخ SHA',
                                  icon: const Icon(Icons.copy_rounded,
                                      size: 18, color: AppColors.textMuted),
                                  onPressed: () {
                                    Clipboard.setData(
                                        ClipboardData(text: c.sha));
                                    showForgeSnack(
                                        context, 'تم نسخ ${c.shortSha}');
                                  },
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    ),
        ],
      ),
    );
  }

  void _showQrCodeDialog(String url, String tagName) {
    final qrUrl =
        'https://api.qrserver.com/v1/create-qr-code/?size=360x360&margin=12&data=${Uri.encodeComponent(url)}';
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.bgMid,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
        title: Text(
          'كود التحميل المباشر ($tagName)',
          textAlign: TextAlign.center,
          style: const TextStyle(color: AppColors.textPrimary, fontSize: 16),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Image.network(
                qrUrl,
                width: 220,
                height: 220,
                loadingBuilder: (_, child, progress) => progress == null
                    ? child
                    : const SizedBox(
                        width: 220,
                        height: 220,
                        child: Center(child: CircularProgressIndicator()),
                      ),
                errorBuilder: (_, __, ___) => const SizedBox(
                  width: 220,
                  height: 220,
                  child: Center(
                    child: Text(
                      'تعذر تحميل صورة QR.\nتأكد من الاتصال بالإنترنت.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.black87, fontSize: 12.5),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            const Text(
              'امسح الكود بكاميرا أي هاتف لتحميل الـ APK مباشرة',
              textAlign: TextAlign.center,
              style: TextStyle(color: AppColors.textMuted, fontSize: 12),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () {
              Clipboard.setData(ClipboardData(text: url));
              showForgeSnack(context, 'تم نسخ الرابط!');
            },
            child: const Text('نسخ الرابط'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.accent,
              foregroundColor: AppColors.onGold,
            ),
            child: const Text('إغلاق'),
          ),
        ],
      ),
    );
  }

  void _showReleaseQrDialog(String tagName, String link) {
    final qrUrl =
        'https://api.qrserver.com/v1/create-qr-code/?size=360x360&margin=10&data=${Uri.encodeComponent(link)}';
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.bgMid,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        title: Text(
          'رمز QR للإصدار ($tagName)',
          textAlign: TextAlign.center,
          style: const TextStyle(
            color: AppColors.textPrimary,
            fontSize: 16,
            fontWeight: FontWeight.bold,
          ),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(18),
              ),
              child: Image.network(
                qrUrl,
                width: 210,
                height: 210,
                fit: BoxFit.contain,
                errorBuilder: (_, __, ___) => const SizedBox(
                  width: 210,
                  height: 210,
                  child: Center(
                    child: Text(
                      'تعذر تحميل رمز QR',
                      style: TextStyle(color: Colors.black54),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            const Text(
              'امسح الرمز بكاميرا الهاتف لتحميل ملف APK مباشرة',
              textAlign: TextAlign.center,
              style: TextStyle(color: AppColors.textMuted, fontSize: 12),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () {
              Clipboard.setData(ClipboardData(text: link));
              Navigator.pop(ctx);
              showForgeSnack(context, 'تم نسخ رابط التحميل المباشر!');
            },
            child: const Text('نسخ الرابط',
                style: TextStyle(color: AppColors.accentBright)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('إغلاق',
                style: TextStyle(color: AppColors.textMuted)),
          ),
        ],
      ),
    );
  }

  Widget _buildDirectReleaseBanner(GitHubRelease rel) {
    final link = rel.directApkUrl.isNotEmpty ? rel.directApkUrl : rel.htmlUrl;
    return GlassCard(
      margin: const EdgeInsets.only(bottom: 14),
      borderColor: AppColors.accentBright.withOpacity(0.6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.public_rounded, color: AppColors.accentBright),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'رابط التحميل المباشر (${rel.tagName})',
                  style: const TextStyle(
                    color: AppColors.accentBright,
                    fontWeight: FontWeight.bold,
                    fontSize: 14.5,
                  ),
                ),
              ),
              IconButton(
                tooltip: 'رمز QR للمشاركة',
                icon: const Icon(Icons.qr_code_2_rounded, color: AppColors.accentBright),
                onPressed: () => _showReleaseQrDialog(rel.tagName, link),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            link,
            textDirection: TextDirection.ltr,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: AppColors.textMuted, fontSize: 12),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: link));
                    showForgeSnack(context, 'تم نسخ رابط التحميل المباشر!');
                  },
                  icon: const Icon(Icons.copy_rounded, size: 16),
                  label: const Text('نسخ'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.accentBright,
                    side: const BorderSide(color: AppColors.accent),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                onPressed: () => _showQrCodeDialog(link, rel.tagName),
                icon: const Icon(Icons.qr_code_2_rounded, size: 18),
                label: const Text('QR'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.cyan,
                  side: const BorderSide(color: AppColors.cyan),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: () => SharePlus.instance.share(
                    ShareParams(
                      text: 'حمّل تطبيق ${widget.repo.name} مباشرة:\n$link',
                    ),
                  ),
                  icon: const Icon(Icons.share_rounded, size: 16),
                  label: const Text('مشاركة'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.accent,
                    foregroundColor: AppColors.onGold,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildRunCard(WorkflowRun run) {
    Color badgeColor;
    IconData icon;
    String statusText;

    if (run.isActive) {
      badgeColor = Colors.amber;
      icon = Icons.hourglass_top_rounded;
      statusText = 'جارٍ البناء...';
    } else if (run.isSuccess) {
      badgeColor = AppColors.accentBright;
      icon = Icons.check_circle_rounded;
      statusText = 'نجح البناء';
    } else if (run.isFailure) {
      badgeColor = Colors.redAccent;
      icon = Icons.cancel_rounded;
      statusText = 'فشل البناء';
    } else {
      badgeColor = AppColors.textMuted;
      icon = Icons.info_outline_rounded;
      statusText = run.conclusion.isEmpty ? run.status : run.conclusion;
    }

    return GestureDetector(
      onTap: () => _openRunSheet(run),
      child: GlassCard(
        margin: const EdgeInsets.only(bottom: 10),
        borderColor: badgeColor.withOpacity(0.4),
        child: Row(
          children: [
            Icon(icon, color: badgeColor, size: 28),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${run.runNumber} • ${run.name}',
                    style: const TextStyle(
                      color: AppColors.textPrimary,
                      fontWeight: FontWeight.bold,
                      fontSize: 14.5,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '$statusText  •  الفرع: ${run.headBranch}',
                    style: TextStyle(color: badgeColor, fontSize: 12.5),
                  ),
                ],
              ),
            ),
            const Icon(Icons.chevron_left_rounded, color: AppColors.textMuted),
          ],
        ),
      ),
    );
  }
}

class _RunDetailsSheet extends StatefulWidget {
  final GitHubService gh;
  final GitHubRepo repo;
  final WorkflowRun run;
  final VoidCallback onActionDone;
  final VoidCallback onBuildDownloaded;

  const _RunDetailsSheet({
    required this.gh,
    required this.repo,
    required this.run,
    required this.onActionDone,
    required this.onBuildDownloaded,
  });

  @override
  State<_RunDetailsSheet> createState() => _RunDetailsSheetState();
}

class _RunDetailsSheetState extends State<_RunDetailsSheet> {
  WorkflowJobInfo? _job;
  List<BuildArtifact> _artifacts = [];
  bool _loading = true;
  bool _downloading = false;
  double? _dlProgress;
  bool _isLivePolling = false;
  String _dlStatus = '';
  Timer? _liveTimer;

  @override
  void initState() {
    super.initState();
    _isLivePolling = widget.run.isActive;
    if (widget.run.isActive) {
      BuildMonitorService.instance.watchRepo(
        gh: widget.gh,
        owner: widget.repo.owner,
        repo: widget.repo.name,
        runId: widget.run.id,
      );
    }
    _loadDetails();
    _liveTimer = Timer.periodic(const Duration(seconds: 4), (_) {
      if (!mounted) return;
      final jobDone = _job != null && _job!.status == 'completed';
      if (!jobDone && (_isLivePolling || widget.run.isActive)) {
        _loadDetails(silent: true);
      } else if (jobDone && _isLivePolling) {
        setState(() => _isLivePolling = false);
        _liveTimer?.cancel();
        widget.onActionDone();
      }
    });
  }

  @override
  void dispose() {
    _liveTimer?.cancel();
    super.dispose();
  }

  Future<void> _loadDetails({bool silent = false}) async {
    if (!silent) setState(() => _loading = true);
    try {
      final job = await widget.gh
          .getPrimaryJob(widget.repo.owner, widget.repo.name, widget.run.id);
      final artifacts = await widget.gh
          .listArtifacts(widget.repo.owner, widget.repo.name, widget.run.id);
      final stillRunning = job == null ? widget.run.isActive : job.status != 'completed';
      if (mounted) {
        final justFinished = _isLivePolling && !stillRunning;
        setState(() {
          _job = job;
          _artifacts = artifacts;
          _isLivePolling = stillRunning;
          _loading = false;
        });
        if (justFinished) {
          _liveTimer?.cancel();
          widget.onActionDone();
        }
      }
    } catch (_) {
      if (mounted && !silent) setState(() => _loading = false);
    }
  }

  Future<void> _openLogsViewer() async {
    if (_job == null) return;
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => _BuildLogsScreen(
          gh: widget.gh,
          repo: widget.repo,
          jobId: _job!.jobId,
          runNumber: widget.run.runNumber,
        ),
      ),
    );
  }

  Future<void> _downloadSaveAndOpen(BuildArtifact artifact,
      {bool share = false}) async {
    setState(() {
      _downloading = true;
      _dlProgress = 0.0;
      _dlStatus = 'جاري بدء تنزيل ${artifact.name}...';
    });
    try {
      final zipBytes = await widget.gh.downloadArtifactBytes(
        artifact.archiveDownloadUrl,
        onProgress: (received, total) {
          if (!mounted) return;
          final recMb = (received / (1024 * 1024)).toStringAsFixed(1);
          if (total > 0) {
            final totMb = (total / (1024 * 1024)).toStringAsFixed(1);
            final pct = ((received / total) * 100).clamp(0, 100).toInt();
            setState(() {
              _dlProgress = (received / total).clamp(0.0, 1.0);
              _dlStatus = 'جاري التنزيل: $recMb MB / $totMb MB ($pct%)';
            });
          } else {
            setState(() {
              _dlProgress = null;
              _dlStatus = 'جاري التنزيل: $recMb MB...';
            });
          }
        },
      );
      setState(() {
        _dlProgress = null;
        _dlStatus = 'جاري الاستخراج والحفظ في سجل التنزيلات...';
      });
      final archive = ZipDecoder().decodeBytes(zipBytes);

      final baseDir = await getExternalStorageDirectory() ??
          await getApplicationDocumentsDirectory();
      final buildsDir = Directory('${baseDir.path}/AppForge_Builds');
      if (!await buildsDir.exists()) await buildsDir.create(recursive: true);

      File? targetFile;
      for (final f in archive) {
        if (!f.isFile) continue;
        final rawName = f.name.split('/').last;
        if (rawName.endsWith('.apk') || rawName.endsWith('.aab')) {
          final ts = DateTime.now().millisecondsSinceEpoch;
          final savedName =
              '${widget.repo.name}_${widget.run.runNumber}_$rawName';
          final outFile = File('${buildsDir.path}/$savedName');
          final data = f.content as List<int>;
          await outFile.writeAsBytes(data);
          targetFile = outFile;

          await StorageService.addSavedBuild(SavedBuildRecord(
            id: '$ts',
            fileName: savedName,
            filePath: outFile.path,
            repoName: widget.repo.name,
            sizeBytes: data.length,
            savedAt: DateTime.now()
                .toIso8601String()
                .substring(0, 16)
                .replaceAll('T', ' '),
          ));
          widget.onBuildDownloaded();
          break;
        }
      }

      if (targetFile == null) {
        throw Exception('لم يتم العثور على ملف APK أو AAB داخل الحزمة.');
      }

      if (share) {
        await SharePlus.instance.share(
          ShareParams(
            files: [XFile(targetFile.path)],
            text: 'تطبيق مبني عبر AppForge Pro',
          ),
        );
      } else {
        await OpenFilex.open(targetFile.path);
      }
    } catch (e) {
      if (mounted) showForgeSnack(context, 'خطأ: $e');
    } finally {
      if (mounted) {
        setState(() {
          _downloading = false;
          _dlProgress = null;
          _dlStatus = '';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final steps = _job?.steps ?? [];
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.75,
      maxChildSize: 0.94,
      builder: (_, scrollCtrl) => Padding(
        padding: const EdgeInsets.all(18),
        child: ListView(
          controller: scrollCtrl,
          children: [
            Row(
              children: [
                Expanded(
                  child: Row(
                    children: [
                      Text(
                        'تشغيلة ${widget.run.runNumber}',
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  if (_isLivePolling) ...[
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: AppThemeController.current.accent.withValues(alpha: 0.2),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        '● تحديث تلقائي',
                        style: TextStyle(fontSize: 11, color: AppThemeController.current.accentBright, fontWeight: FontWeight.bold),
                      ),
                    ),
                  ],
                    ],
                  ),
                ),
                if (widget.run.isActive)
                  TextButton.icon(
                    onPressed: () async {
                      await widget.gh.cancelRun(
                          widget.repo.owner, widget.repo.name, widget.run.id);
                      widget.onActionDone();
                      if (mounted) Navigator.pop(context);
                    },
                    icon: const Icon(Icons.stop_circle, color: Colors.redAccent),
                    label: const Text('إيقاف',
                        style: TextStyle(color: Colors.redAccent)),
                  )
                else
                  TextButton.icon(
                    onPressed: () async {
                      await widget.gh.rerunWorkflow(
                          widget.repo.owner, widget.repo.name, widget.run.id);
                      widget.onActionDone();
                      if (mounted) Navigator.pop(context);
                    },
                    icon: const Icon(Icons.replay_rounded,
                        color: AppColors.accentBright),
                    label: const Text('إعادة البناء',
                        style: TextStyle(color: AppColors.accentBright)),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            if (!_loading && _job != null && !widget.run.isActive)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: OutlinedButton.icon(
                  onPressed: _openLogsViewer,
                  icon: Icon(
                    widget.run.isFailure
                        ? Icons.auto_awesome_rounded
                        : Icons.terminal_rounded,
                    size: 18,
                  ),
                  label: Text(widget.run.isFailure
                      ? 'عرض السجل والتحليل بالذكاء الاصطناعي ✨'
                      : 'عرض سجل البناء الكامل (Logs)'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: widget.run.isFailure
                        ? Colors.redAccent
                        : AppColors.cyan,
                    side: BorderSide(
                      color: widget.run.isFailure
                          ? Colors.redAccent
                          : AppColors.cyan,
                    ),
                  ),
                ),
              ),
            if (_loading)
              const Center(
                child: Padding(
                  padding: EdgeInsets.all(24),
                  child: CircularProgressIndicator(),
                ),
              )
            else ...[
              if (_artifacts.isNotEmpty) ...[
                const Text(
                  'حزم التطبيق الجاهزة للتحميل والتثبيت',
                  style: TextStyle(
                    color: AppColors.accentBright,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 8),
                if (_downloading)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(_dlStatus,
                            style: const TextStyle(
                                color: AppColors.cyan, fontSize: 12.5)),
                        const SizedBox(height: 6),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: LinearProgressIndicator(
                            value: _dlProgress,
                            minHeight: 7,
                            color: AppColors.accentBright,
                            backgroundColor: Colors.white12,
                          ),
                        ),
                      ],
                    ),
                  ),
                ..._artifacts.map((a) => GlassCard(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.all(12),
                      child: Row(
                        children: [
                          const Icon(Icons.android_rounded,
                              color: AppColors.accentBright, size: 28),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(a.name,
                                    style: const TextStyle(
                                        color: AppColors.textPrimary,
                                        fontWeight: FontWeight.w600)),
                                Text(
                                  a.expired
                                      ? 'منتهية الصلاحية'
                                      : 'الحجم: ${a.formattedSize}',
                                  style: const TextStyle(
                                      color: AppColors.textMuted, fontSize: 12),
                                ),
                              ],
                            ),
                          ),
                          if (!a.expired) ...[
                            IconButton(
                              tooltip: 'مشاركة',
                              icon: const Icon(Icons.share_rounded,
                                  color: AppColors.cyan),
                              onPressed: _downloading
                                  ? null
                                  : () => _downloadSaveAndOpen(a, share: true),
                            ),
                            ElevatedButton(
                              onPressed: _downloading
                                  ? null
                                  : () => _downloadSaveAndOpen(a),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: AppColors.accent,
                                foregroundColor: AppColors.onGold,
                              ),
                              child: const Text('تثبيت'),
                            ),
                          ],
                        ],
                      ),
                    )),
                const SizedBox(height: 14),
              ],
              const Text(
                'خطوات البناء (Live Steps)',
                style: TextStyle(
                  color: AppColors.textPrimary,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 8),
              ...steps.map((s) {
                IconData icon = Icons.circle_outlined;
                Color col = AppColors.textMuted;
                if (s.conclusion == 'success') {
                  icon = Icons.check_circle_rounded;
                  col = AppColors.accentBright;
                } else if (s.conclusion == 'failure') {
                  icon = Icons.error_rounded;
                  col = Colors.redAccent;
                } else if (s.status == 'in_progress') {
                  icon = Icons.sync_rounded;
                  col = Colors.amber;
                }
                return ListTile(
                  dense: true,
                  leading: Icon(icon, color: col, size: 20),
                  title: Text(
                    s.name,
                    textDirection: TextDirection.ltr,
                    style: const TextStyle(
                        color: AppColors.textPrimary, fontSize: 13),
                  ),
                );
              }),
            ],
          ],
        ),
      ),
    );
  }
}

class _BuildLogsScreen extends StatefulWidget {
  final GitHubService gh;
  final GitHubRepo repo;
  final int jobId;
  final int runNumber;

  const _BuildLogsScreen({
    required this.gh,
    required this.repo,
    required this.jobId,
    required this.runNumber,
  });

  @override
  State<_BuildLogsScreen> createState() => _BuildLogsScreenState();
}

class _BuildLogsScreenState extends State<_BuildLogsScreen> {
  String _fullLogs = '';
  bool _loading = true;
  bool _errorsOnly = false;
  bool _analyzingAi = false;
  bool _autoFixing = false;
  String? _err;

  @override
  void initState() {
    super.initState();
    _fetch();
  }

  Future<void> _fetch() async {
    try {
      final txt = await widget.gh
          .getJobLogs(widget.repo.owner, widget.repo.name, widget.jobId);
      if (mounted) {
        setState(() {
          _fullLogs = txt;
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _err = e.toString();
          _loading = false;
        });
      }
    }
  }

  Future<String?> _getOrAskGeminiKey() async {
    var key = await StorageService.getGeminiApiKey();
    if (key != null && key.isNotEmpty) return key;
    final ctrl = TextEditingController();
    if (!mounted) return null;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.bgMid,
        title: const Text('أدخل مفتاح Gemini API المجاني',
            style: TextStyle(color: AppColors.textPrimary, fontSize: 16)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: ctrl,
              textDirection: TextDirection.ltr,
              style: const TextStyle(color: AppColors.textPrimary),
              decoration: const InputDecoration(
                labelText: 'AIzaSy...',
                labelStyle: TextStyle(color: AppColors.textMuted),
              ),
            ),
            const SizedBox(height: 8),
            TextButton.icon(
              onPressed: () => launchUrl(
                Uri.parse('https://aistudio.google.com/apikey'),
                mode: LaunchMode.externalApplication,
              ),
              icon: const Icon(Icons.open_in_new_rounded, size: 16),
              label: const Text('احصل على مفتاح مجاني من Google AI Studio'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('إلغاء'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('حفظ ومتابعة'),
          ),
        ],
      ),
    );
    if (ok != true || ctrl.text.trim().isEmpty) return null;
    key = ctrl.text.trim();
    await StorageService.saveGeminiApiKey(key);
    return key;
  }

  Future<void> _autoFixAndRebuild() async {
    final key = await _getOrAskGeminiKey();
    if (key == null) return;
    setState(() => _autoFixing = true);
    try {
      final tree = await widget.gh.listRepoFiles(
        widget.repo.owner,
        widget.repo.name,
        widget.repo.defaultBranch,
      );
      final filePaths =
          tree.where((e) => !e.isDir).map((e) => e.path).toList();

      final patch = await AiFixerService.proposeAutoFix(
        apiKey: key,
        logs: _fullLogs,
        repoFilePaths: filePaths,
        readFileWithSha: (p) => widget.gh.getFileContent(
          widget.repo.owner,
          widget.repo.name,
          p,
          widget.repo.defaultBranch,
        ),
      );
      if (!mounted) return;

      bool applying = false;
      await showModalBottomSheet(
        context: context,
      useSafeArea: true,
        isScrollControlled: true,
        backgroundColor: AppColors.bgMid,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(30)),
        ),
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setModalState) => DraggableScrollableSheet(
            expand: false,
            initialChildSize: 0.78,
            maxChildSize: 0.94,
            builder: (_, scrollCtrl) => ListView(
              controller: scrollCtrl,
              padding: const EdgeInsets.all(18),
              children: [
                const Row(
                  children: [
                    Icon(Icons.bolt_rounded, color: AppColors.accentBright),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'الإصلاح التلقائي المقترح (AI Auto-Fix)',
                        style: TextStyle(
                          color: AppColors.textPrimary,
                          fontWeight: FontWeight.bold,
                          fontSize: 16,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.black26,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: AppColors.cardBorder),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'الملف المستهدف: ${patch.filePath}',
                        textDirection: TextDirection.ltr,
                        style: const TextStyle(
                          color: AppColors.cyan,
                          fontFamily: 'monospace',
                          fontSize: 12.5,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        patch.summary,
                        style: const TextStyle(
                            color: AppColors.textPrimary, fontSize: 13.5),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                const Text(
                  'معاينة الفروقات (Diff):',
                  style: TextStyle(
                      color: AppColors.textMuted,
                      fontSize: 12.5,
                      fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 6),
                _buildSimpleDiffBox(patch.originalContent, patch.fixedContent),
                const SizedBox(height: 16),
                ElevatedButton.icon(
                  onPressed: applying
                      ? null
                      : () async {
                          setModalState(() => applying = true);
                          try {
                            await widget.gh.putFileContent(
                              owner: widget.repo.owner,
                              repo: widget.repo.name,
                              path: patch.filePath,
                              content: patch.fixedContent,
                              branch: widget.repo.defaultBranch,
                              commitMessage:
                                  'AppForge AI Auto-Fix: ${patch.filePath}',
                              existingSha: patch.fileSha,
                            );
                            await widget.gh.triggerWorkflow(
                              owner: widget.repo.owner,
                              repo: widget.repo.name,
                              branch: widget.repo.defaultBranch,
                            );
                            if (mounted) {
                              Navigator.pop(ctx);
                              Navigator.pop(context);
                              showForgeSnack(context,
                                  'تم تطبيق الإصلاح على ${patch.filePath} وتشغيل بناء جديد!');
                            }
                          } catch (e) {
                            setModalState(() => applying = false);
                            if (mounted) {
                              showForgeSnack(context, 'فشل تطبيق الإصلاح: $e');
                            }
                          }
                        },
                  icon: applying
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                              strokeWidth: 2, color: Colors.white),
                        )
                      : const Icon(Icons.auto_fix_high_rounded),
                  label: Text(applying
                      ? 'جاري رفع الإصلاح وتشغيل البناء...'
                      : 'تطبيق الإصلاح وإعادة البناء الآن ⚡'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.accent,
                    foregroundColor: AppColors.onGold,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    } catch (e) {
      if (mounted) showForgeSnack(context, 'تعذر الإصلاح التلقائي: $e');
    } finally {
      if (mounted) setState(() => _autoFixing = false);
    }
  }

  Future<void> _analyzeWithAi() async {
    var key = await StorageService.getGeminiApiKey();
    if (key == null || key.isEmpty) {
      final ctrl = TextEditingController();
      if (!mounted) return;
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: AppColors.bgMid,
          title: const Text('أدخل مفتاح Gemini API المجاني',
              style: TextStyle(color: AppColors.textPrimary, fontSize: 16)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: ctrl,
                textDirection: TextDirection.ltr,
                style: const TextStyle(color: AppColors.textPrimary),
                decoration: const InputDecoration(
                  labelText: 'AIzaSy...',
                  labelStyle: TextStyle(color: AppColors.textMuted),
                ),
              ),
              const SizedBox(height: 8),
              TextButton.icon(
                onPressed: () => launchUrl(
                  Uri.parse('https://aistudio.google.com/apikey'),
                  mode: LaunchMode.externalApplication,
                ),
                icon: const Icon(Icons.open_in_new_rounded, size: 16),
                label: const Text('احصل على مفتاح مجاني من Google AI Studio'),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('إلغاء'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('حفظ وتحليل'),
            ),
          ],
        ),
      );
      if (ok != true || ctrl.text.trim().isEmpty) return;
      key = ctrl.text.trim();
      await StorageService.saveGeminiApiKey(key);
    }

    setState(() => _analyzingAi = true);
    try {
      final answer = await AiFixerService.analyzeBuildError(
        apiKey: key,
        logs: _fullLogs,
      );
      if (!mounted) return;
      showModalBottomSheet(
        context: context,
      useSafeArea: true,
        isScrollControlled: true,
        backgroundColor: AppColors.bgMid,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(30)),
        ),
        builder: (_) => DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.7,
          maxChildSize: 0.92,
          builder: (_, ctrl) => ListView(
            controller: ctrl,
            padding: const EdgeInsets.all(20),
            children: [
              Row(
                children: [
                  const Icon(Icons.auto_awesome_rounded,
                      color: AppColors.accentBright),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text(
                      'تحليل وإصلاح الخطأ (Gemini AI)',
                      style: TextStyle(
                        color: AppColors.textPrimary,
                        fontWeight: FontWeight.bold,
                        fontSize: 16,
                      ),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.copy_rounded,
                        color: AppColors.accentBright),
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: answer));
                      showForgeSnack(context, 'تم نسخ الحل إلى الحافظة!');
                    },
                  ),
                ],
              ),
              const SizedBox(height: 12),
              SelectableText(
                answer,
                style: const TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: 14,
                  height: 1.6,
                ),
              ),
            ],
          ),
        ),
      );
    } catch (e) {
      if (mounted) showForgeSnack(context, 'فشل التحليل الذكي: $e');
    } finally {
      if (mounted) setState(() => _analyzingAi = false);
    }
  }

  String get _displayedText {
    final lines = _fullLogs.split('\n');
    if (_errorsOnly) {
      final filtered = lines.where((l) {
        final low = l.toLowerCase();
        return low.contains('error') ||
            low.contains('failure') ||
            low.contains('exception') ||
            low.contains('failed');
      }).toList();
      if (filtered.isEmpty) {
        return 'لم يتم العثور على أسطر أخطاء صريحة في السجل.';
      }
      return filtered.length > 150
          ? filtered.sublist(filtered.length - 150).join('\n')
          : filtered.join('\n');
    }
    return lines.length > 220
        ? lines.sublist(lines.length - 220).join('\n')
        : _fullLogs;
  }

  @override
  Widget build(BuildContext context) {
    return ForgeScaffold(
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        title: Text('سجل التشغيلة ${widget.runNumber}'),
        actions: [
          IconButton(
            tooltip: 'نسخ السجل',
            icon: const Icon(Icons.copy_rounded, color: AppColors.accentBright),
            onPressed: _fullLogs.isEmpty
                ? null
                : () {
                    Clipboard.setData(ClipboardData(text: _displayedText));
                    showForgeSnack(context, 'تم نسخ السجل إلى الحافظة!');
                  },
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _err != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Text(_err!,
                        style: const TextStyle(color: Colors.redAccent)),
                  ),
                )
              : Column(
                  children: [
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 8),
                      child: Row(
                        children: [
                          ChoiceChip(
                            label: const Text('آخر السطور'),
                            selected: !_errorsOnly,
                            onSelected: (_) =>
                                setState(() => _errorsOnly = false),
                          ),
                          const SizedBox(width: 8),
                          ChoiceChip(
                            label: const Text('الأخطاء فقط'),
                            selected: _errorsOnly,
                            onSelected: (_) =>
                                setState(() => _errorsOnly = true),
                          ),
                          const SizedBox(width: 8),
                          OutlinedButton.icon(
                            onPressed: _analyzingAi ? null : _analyzeWithAi,
                            icon: _analyzingAi
                                ? const SizedBox(
                                    width: 14,
                                    height: 14,
                                    child: CircularProgressIndicator(strokeWidth: 2),
                                  )
                                : const Icon(Icons.auto_awesome_rounded, size: 15),
                            label: const Text('تحليل', style: TextStyle(fontSize: 12)),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: AppColors.cyan,
                              side: const BorderSide(color: AppColors.cyan),
                              padding: const EdgeInsets.symmetric(horizontal: 10),
                            ),
                          ),
                          const SizedBox(width: 6),
                          ElevatedButton.icon(
                            onPressed: _autoFixing ? null : _autoFixAndRebuild,
                            icon: _autoFixing
                                ? const SizedBox(
                                    width: 14,
                                    height: 14,
                                    child: CircularProgressIndicator(
                                        strokeWidth: 2, color: Colors.white),
                                  )
                                : const Icon(Icons.bolt_rounded, size: 16),
                            label: Text(
                              _autoFixing ? 'جاري الإصلاح...' : 'إصلاح تلقائي',
                              style: const TextStyle(fontSize: 12),
                            ),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppColors.accent,
                              foregroundColor: AppColors.onGold,
                              padding: const EdgeInsets.symmetric(horizontal: 10),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: Container(
                        width: double.infinity,
                        margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: Colors.black54,
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(color: AppColors.cardBorder),
                        ),
                        child: SingleChildScrollView(
                          child: SelectableText(
                            _displayedText,
                            textDirection: TextDirection.ltr,
                            style: const TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 11.5,
                              color: Color(0xFFE2E8F0),
                              height: 1.45,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
    );
  }
}

class _SyntaxHighlightingController extends TextEditingController {
  _SyntaxHighlightingController({super.text});

  static final RegExp _tokenRegex = RegExp(
    r'(//[^\n]*|/\*[\s\S]*?\*/|'
    r"'(?:\\.|[^'\\])*'|"
    r'"(?:\\.|[^"\\])*"|'
    r'\b(?:import|export|class|extends|implements|with|mixin|enum|void|final|const|var|late|static|return|if|else|for|while|switch|case|default|break|continue|try|catch|finally|throw|async|await|Future|Stream|Widget|BuildContext|State|StatefulWidget|StatelessWidget|true|false|null|required|override|super|this|new|typedef|dynamic|int|double|bool|String|List|Map|Set)\b|'
    r'\b\d+(?:\.\d+)?\b)',
  );

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    final baseStyle = style ?? const TextStyle(fontFamily: 'monospace', fontSize: 13);
    final src = text;
    if (src.length > 22000) {
      return TextSpan(style: baseStyle, text: src);
    }
    final spans = <TextSpan>[];
    int last = 0;
    for (final m in _tokenRegex.allMatches(src)) {
      if (m.start > last) {
        spans.add(TextSpan(text: src.substring(last, m.start)));
      }
      final tok = m.group(0)!;
      Color color = AppColors.textPrimary;
      if (tok.startsWith('//') || tok.startsWith('/*')) {
        color = const Color(0xFF6B7280);
      } else if (tok.startsWith("'") || tok.startsWith('"')) {
        color = const Color(0xFFFCD34D);
      } else if (RegExp(r'^\d').hasMatch(tok)) {
        color = const Color(0xFF60A5FA);
      } else if (tok[0].toUpperCase() == tok[0]) {
        color = const Color(0xFF34D399);
      } else {
        color = const Color(0xFFC084FC);
      }
      spans.add(TextSpan(text: tok, style: baseStyle.copyWith(color: color)));
      last = m.end;
    }
    if (last < src.length) {
      spans.add(TextSpan(text: src.substring(last)));
    }
    return TextSpan(style: baseStyle, children: spans);
  }
}

class _CodeEditorScreen extends StatefulWidget {
  final GitHubService gh;
  final GitHubRepo repo;
  final String filePath;
  final String initialContent;
  final String sha;

  const _CodeEditorScreen({
    required this.gh,
    required this.repo,
    required this.filePath,
    required this.initialContent,
    required this.sha,
  });

  @override
  State<_CodeEditorScreen> createState() => _CodeEditorScreenState();
}

class _CodeEditorScreenState extends State<_CodeEditorScreen> {
  late _SyntaxHighlightingController _ctrl;
  final _findCtrl = TextEditingController();
  final _replaceCtrl = TextEditingController();
  bool _saving = false;
  bool _showFindBar = false;
  bool _aiEditing = false;

  @override
  void initState() {
    super.initState();
    _ctrl = _SyntaxHighlightingController(text: widget.initialContent);
    _ctrl.addListener(() {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _ctrl.dispose();
    _findCtrl.dispose();
    _replaceCtrl.dispose();
    super.dispose();
  }

  void _replaceAllMatches() {
    final q = _findCtrl.text;
    if (q.isEmpty) return;
    final count = q.allMatches(_ctrl.text).length;
    if (count == 0) {
      showForgeSnack(context, 'لم يتم العثور على مطابقات.');
      return;
    }
    _ctrl.text = _ctrl.text.replaceAll(q, _replaceCtrl.text);
    showForgeSnack(context, 'تم استبدال $count مطابقة ✓');
  }

  Future<void> _openAiInlineEditDialog() async {
    final key = await StorageService.getGeminiApiKey();
    if (!mounted) return;
    if (key == null || key.isEmpty) {
      showForgeSnack(context, 'أضف مفتاح Gemini API من الإعدادات لتفعيل التعديل الذكي.');
      return;
    }
    final promptCtrl = TextEditingController();
    final go = await showDialog<bool>(
      context: context,
      builder: (dCtx) => AlertDialog(
        backgroundColor: AppColors.bgMid,
        title: const Text('عدّل الملف بالذكاء الاصطناعي ✨'),
        content: TextField(
          controller: promptCtrl,
          maxLines: 4,
          decoration: const InputDecoration(
            hintText: 'مثلاً: أضف زر مشاركة في الشريط العلوي أو حسّن الألوان...',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dCtx, false),
            child: const Text('إلغاء'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(dCtx, true),
            child: const Text('تطبيق التعديل'),
          ),
        ],
      ),
    );
    if (go != true || promptCtrl.text.trim().isEmpty) return;

    setState(() => _aiEditing = true);
    try {
      final updated = await AiFixerService.editCodeWithAi(
        apiKey: key,
        filePath: widget.filePath,
        currentCode: _ctrl.text,
        instruction: promptCtrl.text.trim(),
      );
      if (!mounted) return;
      setState(() => _aiEditing = false);

      final accept = await showModalBottomSheet<bool>(
        context: context,
      useSafeArea: true,
        isScrollControlled: true,
        backgroundColor: AppColors.bgMid,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
        builder: (ctx) => Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'معاينة تعديل الذكاء الاصطناعي (Diff)',
                style: TextStyle(
                  color: AppColors.textPrimary,
                  fontWeight: FontWeight.bold,
                  fontSize: 15.5,
                ),
              ),
              const SizedBox(height: 12),
              _buildSimpleDiffBox(_ctrl.text, updated),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.pop(ctx, false),
                      child: const Text('رفض'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ElevatedButton(
                      onPressed: () => Navigator.pop(ctx, true),
                      child: const Text('اعتماد في المحرر'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
      if (accept == true) {
        _ctrl.text = updated;
        showForgeSnack(context, 'تم اعتماد التعديل! اضغط حفظ لرفعه إلى GitHub.');
      }
    } catch (e) {
      if (mounted) {
        setState(() => _aiEditing = false);
        showForgeSnack(context, 'فشل التعديل الذكي: $e');
      }
    }
  }

  void _openDiffPreview() {
    showModalBottomSheet(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      backgroundColor: AppColors.bgMid,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(30)),
      ),
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.72,
        maxChildSize: 0.94,
        builder: (_, scrollCtrl) => ListView(
          controller: scrollCtrl,
          padding: const EdgeInsets.all(18),
          children: [
            const Row(
              children: [
                Icon(Icons.compare_arrows_rounded, color: AppColors.cyan),
                SizedBox(width: 8),
                Text(
                  'معاينة الفروقات قبل الحفظ (Diff)',
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontWeight: FontWeight.bold,
                    fontSize: 15.5,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            _buildSimpleDiffBox(widget.initialContent, _ctrl.text),
            const SizedBox(height: 14),
            ElevatedButton.icon(
              onPressed: () {
                Navigator.pop(ctx);
                _save();
              },
              icon: const Icon(Icons.save_rounded),
              label: const Text('حفظ ورفع التعديلات الآن'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      await widget.gh.putFileContent(
        owner: widget.repo.owner,
        repo: widget.repo.name,
        path: widget.filePath,
        content: _ctrl.text,
        existingSha: widget.sha,
        branch: widget.repo.defaultBranch,
        commitMessage: 'Edit ${widget.filePath} via AppForge Pro',
      );
      if (!mounted) return;
      showForgeSnack(context, 'تم حفظ الملف وبدء بناء جديد تلقائياً ✓');
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        showForgeSnack(context, e.toString());
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final lineCount = _ctrl.text.split('\n').length;
    final matchCount = _findCtrl.text.isEmpty
        ? 0
        : _findCtrl.text.allMatches(_ctrl.text).length;

    return ForgeScaffold(
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.filePath.split('/').last,
              style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.bold),
            ),
            Text(
              '${widget.filePath} • $lineCount سطر',
              style: const TextStyle(fontSize: 11, color: AppColors.textMuted),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'بحث واستبدال',
            icon: Icon(
              Icons.find_replace_rounded,
              color: _showFindBar ? AppColors.accentBright : AppColors.textMuted,
            ),
            onPressed: () => setState(() => _showFindBar = !_showFindBar),
          ),
          IconButton(
            tooltip: 'تعديل بالذكاء الاصطناعي',
            icon: _aiEditing
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.auto_awesome_rounded,
                    color: AppColors.accentBright),
            onPressed: _aiEditing ? null : _openAiInlineEditDialog,
          ),
          IconButton(
            tooltip: 'معاينة الفروقات (Diff)',
            icon: const Icon(Icons.compare_arrows_rounded, color: AppColors.cyan),
            onPressed: _openDiffPreview,
          ),
          IconButton(
            tooltip: 'حفظ ورفع',
            icon: _saving
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.save_rounded, color: AppColors.accentBright),
            onPressed: _saving ? null : _save,
          ),
        ],
      ),
      body: Column(
        children: [
          if (_showFindBar)
            Container(
              margin: const EdgeInsets.fromLTRB(12, 4, 12, 8),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: Colors.black45,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: AppColors.cardBorder),
              ),
              child: Column(
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _findCtrl,
                          textDirection: TextDirection.ltr,
                          onChanged: (_) => setState(() {}),
                          decoration: InputDecoration(
                            isDense: true,
                            hintText: 'بحث...',
                            suffixText: '$matchCount',
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: _replaceCtrl,
                          textDirection: TextDirection.ltr,
                          decoration: const InputDecoration(
                            isDense: true,
                            hintText: 'استبدال بـ...',
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      ElevatedButton(
                        onPressed: _replaceAllMatches,
                        child: const Text('استبدال الكل',
                            style: TextStyle(fontSize: 11.5)),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
              child: Container(
                decoration: BoxDecoration(
                  color: Colors.black38,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: AppColors.cardBorder),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Container(
                      width: 42,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      decoration: const BoxDecoration(
                        color: Colors.black26,
                        borderRadius: BorderRadius.only(
                          topRight: Radius.circular(20),
                          bottomRight: Radius.circular(20),
                        ),
                      ),
                      child: SingleChildScrollView(
                        physics: const NeverScrollableScrollPhysics(),
                        child: Text(
                          List.generate(
                            lineCount > 400 ? 400 : lineCount,
                            (i) => '${i + 1}',
                          ).join('\n'),
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 12,
                            color: Colors.white38,
                            height: 1.56,
                          ),
                        ),
                      ),
                    ),
                    Expanded(
                      child: TextField(
                        controller: _ctrl,
                        maxLines: null,
                        expands: true,
                        textDirection: TextDirection.ltr,
                        style: const TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 13,
                          color: AppColors.textPrimary,
                          height: 1.45,
                        ),
                        decoration: const InputDecoration(
                          border: InputBorder.none,
                          contentPadding: EdgeInsets.all(12),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

Widget _buildSimpleDiffBox(String oldText, String newText) {
  final oldLines = oldText.split('\n');
  final newLines = newText.split('\n');
  final maxLen = oldLines.length > newLines.length ? oldLines.length : newLines.length;
  final diffWidgets = <Widget>[];
  int added = 0;
  int removed = 0;

  for (int i = 0; i < maxLen; i++) {
    final o = i < oldLines.length ? oldLines[i] : null;
    final n = i < newLines.length ? newLines[i] : null;
    if (o == n) continue;
    if (o != null) {
      removed++;
      diffWidgets.add(
        Container(
          width: double.infinity,
          color: Colors.redAccent.withOpacity(0.16),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
          child: Text(
            '- L${i + 1}: $o',
            textDirection: TextDirection.ltr,
            style: const TextStyle(
              fontFamily: 'monospace',
              fontSize: 11.5,
              color: Color(0xFFFCA5A5),
            ),
          ),
        ),
      );
    }
    if (n != null) {
      added++;
      diffWidgets.add(
        Container(
          width: double.infinity,
          color: AppColors.accent.withOpacity(0.18),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
          child: Text(
            '+ L${i + 1}: $n',
            textDirection: TextDirection.ltr,
            style: const TextStyle(
              fontFamily: 'monospace',
              fontSize: 11.5,
              color: Color(0xFF6EE7B7),
            ),
          ),
        ),
      );
    }
  }

  if (diffWidgets.isEmpty) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.black26,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.cardBorder),
      ),
      child: const Text(
        'لا توجد تعديلات بعد مقارنة بالنسخة الحالية.',
        style: TextStyle(color: AppColors.textMuted, fontSize: 13),
      ),
    );
  }

  return Container(
    constraints: const BoxConstraints(maxHeight: 280),
    decoration: BoxDecoration(
      color: Colors.black54,
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: AppColors.cardBorder),
    ),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          child: Row(
            children: [
              Text('+$added سطر',
                  style: const TextStyle(
                      color: AppColors.accentBright,
                      fontSize: 12,
                      fontWeight: FontWeight.bold)),
              const SizedBox(width: 12),
              Text('-$removed سطر',
                  style: const TextStyle(
                      color: Colors.redAccent,
                      fontSize: 12,
                      fontWeight: FontWeight.bold)),
            ],
          ),
        ),
        const Divider(height: 1, color: AppColors.cardBorder),
        Flexible(
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: diffWidgets.take(120).toList(),
            ),
          ),
        ),
      ],
    ),
  );
}
