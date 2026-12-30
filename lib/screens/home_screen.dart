import 'dart:io';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:open_filex/open_filex.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import '../models/github_models.dart';
import '../services/github_service.dart';
import '../services/notification_service.dart';
import '../services/storage_service.dart';
import '../services/theme_controller.dart';
import '../services/update_service.dart';
import '../widgets/glass_scaffold.dart';
import 'build_studio_screen.dart';
import 'repo_detail_screen.dart';
import 'web_to_apk_screen.dart';
import 'ultra_tools_screen.dart';
import 'analytics_screen.dart';
import 'dev_suite_screen.dart';

class HomeScreen extends StatefulWidget {
  final String token;
  final VoidCallback onLoggedOut;

  const HomeScreen({
    super.key,
    required this.token,
    required this.onLoggedOut,
  });

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  late final GitHubService _gh;
  int _tabIndex = 0;
  bool _dockVisible = true;
  List<GitHubRepo> _repos = [];
  List<SavedBuildRecord> _savedBuilds = [];
  Set<String> _pinnedRepos = {};
  bool _loadingRepos = true;
  String? _reposError;
  String _searchQuery = '';
  Map<String, String> _profile = {};
  List<Map<String, String>> _savedAccounts = [];
  bool _scanningStorage = false;
  bool _cleaningAllArtifacts = false;
  int _scannedArtifactBytes = 0;
  int _scannedArtifactCount = 0;
  bool _hasScannedStorage = false;

  @override
  void initState() {
    super.initState();
    _gh = GitHubService(widget.token);
    _loadInitial();
  }

  Future<void> _loadInitial() async {
    await NotificationService.requestPermission();
    final p = await StorageService.getCachedProfile();
    final pinned = await StorageService.getPinnedRepos();
    final accs = await StorageService.getSavedAccounts();
    if (mounted) setState(() { _profile = p; _pinnedRepos = pinned; _savedAccounts = accs; });
    await Future.wait([_loadRepos(), _loadSavedBuilds()]);
    if (mounted) {
      UpdateService.checkAndPrompt(context);
    }
  }

  Future<void> _loadRepos() async {
    setState(() {
      _loadingRepos = true;
      _reposError = null;
    });
    try {
      final list = await _gh.listRepos();
      if (mounted) {
        setState(() {
          _repos = list;
          _loadingRepos = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _reposError = e.toString();
          _loadingRepos = false;
        });
      }
    }
  }

  Future<void> _loadSavedBuilds() async {
    final list = await StorageService.getSavedBuilds();
    if (mounted) setState(() => _savedBuilds = list);
  }

  @override
  Widget build(BuildContext context) {
    final titles = [
      'استوديو البناء (AppForge Pro)',
      'مستودعاتي على GitHub',
      'تطبيقاتي المبنية',
      'الحساب والإعدادات',
    ];

    return ForgeScaffold(
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                titles[_tabIndex],
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 18,
                  letterSpacing: 0.2,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
              decoration: BoxDecoration(
                color: AppThemeController.current.accent.withValues(alpha: 0.18),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: AppThemeController.current.accent.withValues(alpha: 0.5),
                  width: 0.9,
                ),
              ),
              child: Text(
                'v22',
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.bold,
                  color: AppThemeController.current.accentBright,
                ),
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            visualDensity: VisualDensity.compact,
            constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
            padding: const EdgeInsets.symmetric(horizontal: 4),
            tooltip: 'تحويل موقع إلى APK',
            icon: Icon(Icons.language_rounded, color: AppThemeController.current.accentBright),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => WebToApkScreen(
                  gh: _gh,
                  onRepoCreated: _loadRepos,
                  onBuildDownloaded: _loadSavedBuilds,
                ),
              ),
            ),
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
            padding: const EdgeInsets.symmetric(horizontal: 4),
            tooltip: 'أدوات المطور المتقدمة',
            icon: Icon(Icons.handyman_rounded, color: AppThemeController.current.accentBright),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => DevSuiteScreen(
                  gh: _gh,
                  repos: _repos,
                ),
              ),
            ),
          ),
          if (_tabIndex == 1)
            IconButton(
              visualDensity: VisualDensity.compact,
              constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
              padding: const EdgeInsets.symmetric(horizontal: 4),
              icon: const Icon(Icons.refresh_rounded),
              onPressed: _loadRepos,
            ),
          if (_tabIndex == 2)
            IconButton(
              visualDensity: VisualDensity.compact,
              constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
              padding: const EdgeInsets.symmetric(horizontal: 4),
              icon: const Icon(Icons.refresh_rounded),
              onPressed: _loadSavedBuilds,
            ),
          PopupMenuButton<String>(
            tooltip: 'المزيد من الأدوات',
            icon: Icon(Icons.more_vert_rounded, color: AppThemeController.current.accentBright),
            color: AppThemeController.current.bgMid,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
              side: BorderSide(color: AppThemeController.current.cardBorder),
            ),
            onSelected: (val) {
              if (val == 'ultra') {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => UltraToolsScreen(
                      gh: _gh,
                      repos: _repos,
                      onRepoCreated: _loadRepos,
                      onBuildDownloaded: _loadSavedBuilds,
                    ),
                  ),
                );
              } else if (val == 'analytics') {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => AnalyticsScreen(
                      gh: _gh,
                      repos: _repos,
                    ),
                  ),
                );
              } else if (val == 'accounts') {
                _showAccountSwitcherSheet();
              } else if (val == 'themes') {
                _showThemePickerSheet();
              }
            },
            itemBuilder: (_) => [
              PopupMenuItem(
                value: 'ultra',
                child: Row(children: [
                  Icon(Icons.bolt_rounded, color: AppThemeController.current.accentBright, size: 20),
                  const SizedBox(width: 10),
                  const Text('أدوات AppForge الخارقة'),
                ]),
              ),
              PopupMenuItem(
                value: 'analytics',
                child: Row(children: [
                  Icon(Icons.bar_chart_rounded, color: AppThemeController.current.accentBright, size: 20),
                  const SizedBox(width: 10),
                  const Text('إحصائيات البناء'),
                ]),
              ),
              PopupMenuItem(
                value: 'accounts',
                child: Row(children: [
                  Icon(Icons.switch_account_rounded, color: AppThemeController.current.accentBright, size: 20),
                  const SizedBox(width: 10),
                  const Text('تبديل حساب GitHub'),
                ]),
              ),
              PopupMenuItem(
                value: 'themes',
                child: Row(children: [
                  Icon(Icons.palette_outlined, color: AppThemeController.current.accentBright, size: 20),
                  const SizedBox(width: 10),
                  const Text('ألوان التطبيق'),
                ]),
              ),
            ],
          ),
        ],
      ),
      body: NotificationListener<UserScrollNotification>(
        onNotification: (notification) {
          if (notification.metrics.axis == Axis.vertical) {
            if (notification.direction == ScrollDirection.reverse &&
                _dockVisible) {
              setState(() => _dockVisible = false);
            } else if (notification.direction == ScrollDirection.forward &&
                !_dockVisible) {
              setState(() => _dockVisible = true);
            }
          }
          return false;
        },
        child: IndexedStack(
          index: _tabIndex,
          children: [
            BuildStudioScreen(
              gh: _gh,
              repos: _repos,
              onRepoCreated: _loadRepos,
              onBuildDownloaded: _loadSavedBuilds,
            ),
            _buildReposTab(),
            _buildDownloadsTab(),
            _buildSettingsTab(),
          ],
        ),
      ),
      bottomNavigationBar: AnimatedSlide(
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOutCubic,
        offset: _dockVisible ? Offset.zero : const Offset(0, 1.45),
        child: AnimatedOpacity(
          duration: const Duration(milliseconds: 200),
          opacity: _dockVisible ? 1.0 : 0.0,
          child: IgnorePointer(
            ignoring: !_dockVisible,
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: Container(
            height: 66,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(28),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.55),
                  blurRadius: 24,
                  offset: const Offset(0, 10),
                ),
                BoxShadow(
                  color: AppThemeController.current.accent.withValues(alpha: 0.14),
                  blurRadius: 20,
                  spreadRadius: -4,
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(28),
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                  decoration: BoxDecoration(
                    color: AppThemeController.current.bgMid.withValues(alpha: 0.86),
                    borderRadius: BorderRadius.circular(28),
                    border: Border.all(
                      color: AppThemeController.current.cardBorder,
                      width: 1.15,
                    ),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceAround,
                    children: [
                      _dockItem(0, Icons.auto_fix_high_outlined, Icons.auto_fix_high_rounded, 'الاستوديو'),
                      _dockItem(1, Icons.folder_outlined, Icons.folder_rounded, 'المشاريع'),
                      _dockItem(2, Icons.download_done_outlined, Icons.download_done_rounded, 'تنزيلاتي'),
                      _dockItem(3, Icons.settings_outlined, Icons.settings_rounded, 'الإعدادات'),
                    ],
                  ),
                ),
              ),
            ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }


  Widget _dockItem(int index, IconData icon, IconData activeIcon, String label) {
    final t = AppThemeController.current;
    final selected = _tabIndex == index;
    return Expanded(
      flex: selected ? 2 : 1,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          setState(() {
            _tabIndex = index;
            _dockVisible = true;
          });
          if (index == 2) _loadSavedBuilds();
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          margin: const EdgeInsets.symmetric(horizontal: 3),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
          decoration: BoxDecoration(
            color: selected ? t.accent.withValues(alpha: 0.22) : Colors.transparent,
            borderRadius: BorderRadius.circular(22),
            border: selected
                ? Border.all(color: t.accent.withValues(alpha: 0.5), width: 1)
                : null,
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                selected ? activeIcon : icon,
                size: 22,
                color: selected ? t.accentBright : AppColors.textMuted,
              ),
              if (selected) ...[
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    label,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: t.accentBright,
                      fontWeight: FontWeight.bold,
                      fontSize: 12,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }


  Widget _buildQuickRebuildPinnedBar() {
    final pinned =
        _repos.where((r) => _pinnedRepos.contains(r.fullName)).toList();
    if (pinned.isEmpty) return const SizedBox.shrink();
    final t = AppThemeController.current;
    return SizedBox(
      height: 76,
      child: ListView.separated(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
        scrollDirection: Axis.horizontal,
        itemCount: pinned.length,
        separatorBuilder: (_, __) => const SizedBox(width: 10),
        itemBuilder: (_, i) {
          final repo = pinned[i];
          return GlassCard(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            borderRadius: 18,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                GestureDetector(
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => RepoDetailScreen(
                        gh: _gh,
                        repo: repo,
                        onBuildDownloaded: _loadSavedBuilds,
                      ),
                    ),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        repo.name,
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 13,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      Text(
                        'مثبّت ⚡',
                        style: TextStyle(fontSize: 11, color: t.accentBright),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                IconButton(
                  tooltip: 'إعادة بناء فورية',
                  icon: Icon(Icons.play_circle_fill_rounded,
                      color: t.accentBright, size: 28),
                  onPressed: () async {
                    try {
                      await _gh.triggerWorkflow(
                        owner: repo.owner,
                        repo: repo.name,
                        branch: repo.defaultBranch,
                      );
                      if (mounted) {
                        showForgeSnack(
                            context, 'تم إطلاق بناء فوري لـ ${repo.name} ⚡');
                      }
                    } catch (e) {
                      if (mounted) {
                        showForgeSnack(context, 'تعذر بدء البناء: $e');
                      }
                    }
                  },
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildReposTab() {
    final filtered = _repos
        .where((r) =>
            _searchQuery.isEmpty ||
            r.name.toLowerCase().contains(_searchQuery.toLowerCase()))
        .toList()
      ..sort((a, b) {
        final ap = _pinnedRepos.contains(a.fullName) ? 0 : 1;
        final bp = _pinnedRepos.contains(b.fullName) ? 0 : 1;
        return ap.compareTo(bp);
      });

    return Column(
      children: [
        _buildStorageMonitorBanner(),
        _buildQuickRebuildPinnedBar(),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
          child: TextField(
            onChanged: (v) => setState(() => _searchQuery = v),
            style: const TextStyle(color: AppColors.textPrimary),
            decoration: InputDecoration(
              hintText: 'ابحث باسم المشروع...',
              hintStyle: const TextStyle(color: AppColors.textMuted),
              prefixIcon:
                  const Icon(Icons.search_rounded, color: AppColors.textMuted),
              filled: true,
              fillColor: Colors.black26,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(20),
                borderSide: BorderSide.none,
              ),
            ),
          ),
        ),
        Expanded(
          child: _loadingRepos
              ? const Center(child: CircularProgressIndicator())
              : _reposError != null
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(20),
                        child: Text(_reposError!,
                            style: const TextStyle(color: Colors.redAccent)),
                      ),
                    )
                  : RefreshIndicator(
                      onRefresh: _loadRepos,
                      child: ListView.builder(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 124),
                        itemCount: filtered.length,
                        itemBuilder: (_, i) {
                          final repo = filtered[i];
                          return GestureDetector(
                            onTap: () => Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => RepoDetailScreen(
                                  gh: _gh,
                                  repo: repo,
                                  onBuildDownloaded: _loadSavedBuilds,
                                ),
                              ),
                            ),
                            child: GlassCard(
                              margin: const EdgeInsets.only(bottom: 10),
                              child: Row(
                                children: [
                                  Icon(
                                    repo.isPrivate
                                        ? Icons.lock_rounded
                                        : Icons.public_rounded,
                                    color: repo.isPrivate
                                        ? Colors.amber
                                        : AppColors.accentBright,
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          repo.name,
                                          style: const TextStyle(
                                            color: AppColors.textPrimary,
                                            fontWeight: FontWeight.bold,
                                            fontSize: 15,
                                          ),
                                        ),
                                        if (repo.description.isNotEmpty)
                                          Text(
                                            repo.description,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              color: AppColors.textMuted,
                                              fontSize: 12,
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                  IconButton(
                                    tooltip: _pinnedRepos.contains(repo.fullName)
                                        ? 'إلغاء التثبيت'
                                        : 'تثبيت في الأعلى',
                                    icon: Icon(
                                      _pinnedRepos.contains(repo.fullName)
                                          ? Icons.push_pin_rounded
                                          : Icons.push_pin_outlined,
                                      size: 19,
                                      color: _pinnedRepos.contains(repo.fullName)
                                          ? AppColors.accentBright
                                          : AppColors.textMuted,
                                    ),
                                    onPressed: () async {
                                      final updated =
                                          await StorageService.togglePinnedRepo(
                                              repo.fullName);
                                      if (mounted) {
                                        setState(() => _pinnedRepos = updated);
                                      }
                                    },
                                  ),
                                  IconButton(
                                    tooltip: 'بناء سريع',
                                    icon: const Icon(
                                      Icons.play_circle_outline_rounded,
                                      size: 21,
                                      color: AppColors.accentBright,
                                    ),
                                    onPressed: () async {
                                      try {
                                        await _gh.triggerWorkflow(
                                          owner: repo.owner,
                                          repo: repo.name,
                                          branch: repo.defaultBranch,
                                        );
                                        if (mounted) {
                                          showForgeSnack(context,
                                              'تم تشغيل بناء سريع لـ ${repo.name}!');
                                        }
                                      } catch (e) {
                                        if (mounted) {
                                          showForgeSnack(
                                              context, 'تعذر بدء البناء: $e');
                                        }
                                      }
                                    },
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    ),
        ),
      ],
    );
  }

  Widget _buildAnalyticsCard() {
    final totalBytes =
        _savedBuilds.fold<int>(0, (sum, item) => sum + item.sizeBytes);
    final totalMb = (totalBytes / (1024 * 1024)).toStringAsFixed(1);
    final apkCount = _savedBuilds.where((b) => !b.isAab).length;
    final aabCount = _savedBuilds.where((b) => b.isAab).length;

    return GlassCard(
      margin: const EdgeInsets.only(bottom: 14),
      borderColor: AppColors.cyan.withOpacity(0.45),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.analytics_rounded, color: AppColors.cyan),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'لوحة إحصائيات الاستوديو',
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontWeight: FontWeight.bold,
                    fontSize: 15,
                  ),
                ),
              ),
              if (_savedBuilds.isNotEmpty)
                TextButton.icon(
                  onPressed: () async {
                    for (final b in _savedBuilds) {
                      final f = File(b.filePath);
                      if (await f.exists()) await f.delete();
                      await StorageService.removeSavedBuild(b.id);
                    }
                    _loadSavedBuilds();
                    if (mounted) {
                      showForgeSnack(context, 'تم تنظيف جميع الحزم المحفوظة.');
                    }
                  },
                  icon: const Icon(Icons.cleaning_services_rounded,
                      size: 15, color: Colors.redAccent),
                  label: const Text('تنظيف الكل',
                      style: TextStyle(color: Colors.redAccent, fontSize: 12)),
                ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              _statBox('المشاريع', '${_repos.length}', AppColors.accentBright),
              const SizedBox(width: 8),
              _statBox('APK / AAB', '$apkCount / $aabCount', AppColors.cyan),
              const SizedBox(width: 8),
              _statBox('المساحة', '$totalMb MB', Colors.amberAccent),
            ],
          ),
        ],
      ),
    );
  }

  Widget _statBox(String label, String value, Color col) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
        decoration: BoxDecoration(
          color: Colors.black26,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: AppColors.cardBorder),
        ),
        child: Column(
          children: [
            Text(
              value,
              style: TextStyle(
                color: col,
                fontWeight: FontWeight.bold,
                fontSize: 15,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              label,
              style: const TextStyle(color: AppColors.textMuted, fontSize: 11),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDownloadsTab() {
    if (_savedBuilds.isEmpty) {
      return const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.folder_open_rounded,
                size: 56, color: AppColors.textMuted),
            SizedBox(height: 12),
            Text(
              'لا توجد تطبيقات محفوظة بعد',
              style: TextStyle(color: AppColors.textMuted, fontSize: 15),
            ),
            SizedBox(height: 6),
            Text(
              'أي ملف APK أو AAB تقوم بتثبيته سيُحفظ هنا تلقائياً',
              style: TextStyle(color: AppColors.textMuted, fontSize: 12),
            ),
          ],
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 124),
      itemCount: _savedBuilds.length + 1,
      itemBuilder: (_, i) {
        if (i == 0) return _buildAnalyticsCard();
        final b = _savedBuilds[i - 1];
        return GlassCard(
          margin: const EdgeInsets.only(bottom: 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    b.isAab ? Icons.inventory_2_rounded : Icons.android_rounded,
                    color: b.isAab ? AppColors.cyan : AppColors.accentBright,
                    size: 28,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          b.fileName,
                          textDirection: TextDirection.ltr,
                          style: const TextStyle(
                            color: AppColors.textPrimary,
                            fontWeight: FontWeight.bold,
                            fontSize: 13.5,
                          ),
                        ),
                        Text(
                          '${b.formattedSize} • ${b.savedAt}',
                          style: const TextStyle(
                            color: AppColors.textMuted,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton.icon(
                    onPressed: () async {
                      final f = File(b.filePath);
                      if (await f.exists()) await f.delete();
                      await StorageService.removeSavedBuild(b.id);
                      _loadSavedBuilds();
                    },
                    icon: const Icon(Icons.delete_outline,
                        color: Colors.redAccent, size: 18),
                    label: const Text('حذف',
                        style: TextStyle(color: Colors.redAccent)),
                  ),
                  const SizedBox(width: 6),
                  TextButton.icon(
                    onPressed: () async {
                      final f = File(b.filePath);
                      if (!await f.exists()) {
                        showForgeSnack(context, 'الملف لم يعد موجوداً على الجهاز.');
                        return;
                      }
                      await SharePlus.instance.share(
                        ShareParams(files: [XFile(f.path)], text: b.fileName),
                      );
                    },
                    icon: const Icon(Icons.share_rounded,
                        color: AppColors.cyan, size: 18),
                    label: const Text('مشاركة',
                        style: TextStyle(color: AppColors.cyan)),
                  ),
                  const SizedBox(width: 6),
                  ElevatedButton.icon(
                    onPressed: () async {
                      final f = File(b.filePath);
                      if (!await f.exists()) {
                        showForgeSnack(context, 'الملف لم يعد موجوداً على الجهاز.');
                        return;
                      }
                      await OpenFilex.open(f.path);
                    },
                    icon: const Icon(Icons.install_mobile_rounded, size: 18),
                    label: Text(b.isAab ? 'فتح' : 'تثبيت'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.accent,
                      foregroundColor: AppColors.onGold,
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildStorageMonitorBanner() {
    final theme = AppThemeController.current;
    final usedMb = _scannedArtifactBytes / (1024 * 1024);
    final ratio = (usedMb / 500.0).clamp(0.0, 1.0);
    final barColor = usedMb > 420
        ? Colors.redAccent
        : (usedMb > 280 ? Colors.amber : theme.accentBright);

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 4),
      child: GlassCard(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.cloud_done_rounded, color: barColor, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _hasScannedStorage
                        ? 'مساحة الـ Artifacts: ${usedMb.toStringAsFixed(1)} MB / 500 MB ($_scannedArtifactCount ملف)'
                        : 'مراقب مساحة GitHub (حد 500 MB)',
                    style: const TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: 12.5,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                if (_scanningStorage || _cleaningAllArtifacts)
                  const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                else ...[
                  TextButton(
                    onPressed: _repos.isEmpty ? null : _scanAccountStorage,
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: Text(
                      _hasScannedStorage ? 'تحديث' : 'فحص المساحة',
                      style: TextStyle(color: theme.accentBright, fontSize: 12),
                    ),
                  ),
                  if (_hasScannedStorage && _scannedArtifactCount > 0)
                    TextButton(
                      onPressed: _cleanAllAccountArtifacts,
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      child: const Text(
                        'تنظيف شامل',
                        style: TextStyle(color: Colors.redAccent, fontSize: 12),
                      ),
                    ),
                ],
              ],
            ),
            if (_hasScannedStorage) ...[
              const SizedBox(height: 8),
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: LinearProgressIndicator(
                  value: ratio,
                  minHeight: 6,
                  color: barColor,
                  backgroundColor: Colors.white12,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _scanAccountStorage() async {
    setState(() => _scanningStorage = true);
    int totalBytes = 0;
    int totalCount = 0;
    try {
      final subset = _repos.take(15).toList();
      for (final r in subset) {
        try {
          final arts = await _gh.listRepoArtifacts(r.owner, r.name);
          for (final a in arts) {
            if (!a.expired) {
              totalBytes += a.sizeInBytes;
              totalCount++;
            }
          }
        } catch (_) {}
      }
      if (mounted) {
        setState(() {
          _scannedArtifactBytes = totalBytes;
          _scannedArtifactCount = totalCount;
          _hasScannedStorage = true;
          _scanningStorage = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _scanningStorage = false);
        showForgeSnack(context, 'تعذر فحص المساحة: $e');
      }
    }
  }

  Future<void> _cleanAllAccountArtifacts() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.bgMid,
        title: const Text('تنظيف شامل لملفات الـ Artifacts'),
        content: Text(
          'سيتم حذف $_scannedArtifactCount ملف بناء قديم عبر مستودعاتك لتفريغ مساحة حسابك في GitHub. لن يتم حذف أي كود أو Releases.',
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
              backgroundColor: Colors.redAccent,
              foregroundColor: Colors.white,
            ),
            child: const Text('تنظيف الكل'),
          ),
        ],
      ),
    );
    if (confirm != true || !mounted) return;

    setState(() => _cleaningAllArtifacts = true);
    int deleted = 0;
    try {
      final subset = _repos.take(15).toList();
      for (final r in subset) {
        try {
          final arts = await _gh.listRepoArtifacts(r.owner, r.name);
          for (final a in arts) {
            try {
              await _gh.deleteArtifact(r.owner, r.name, a.id);
              deleted++;
            } catch (_) {}
          }
        } catch (_) {}
      }
      if (mounted) {
        setState(() {
          _cleaningAllArtifacts = false;
          _scannedArtifactBytes = 0;
          _scannedArtifactCount = 0;
        });
        showForgeSnack(context, 'تم حذف $deleted ملف بناء بنجاح! ✨');
      }
    } catch (e) {
      if (mounted) {
        setState(() => _cleaningAllArtifacts = false);
        showForgeSnack(context, 'خطأ أثناء التنظيف: $e');
      }
    }
  }

  Future<void> _showAccountSwitcherSheet() async {
    final accounts = await StorageService.getSavedAccounts();
    if (!mounted) return;
    setState(() => _savedAccounts = accounts);
    final currentLogin = _profile['login'] ?? '';
    final theme = AppThemeController.current;

    await showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      backgroundColor: theme.bgMid,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 26),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.switch_account_rounded, color: theme.accentBright),
                const SizedBox(width: 10),
                const Expanded(
                  child: Text(
                    'حسابات GitHub المحفوظة',
                    style: TextStyle(
                      fontSize: 16.5,
                      fontWeight: FontWeight.bold,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (accounts.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: Text(
                  'الحساب الحالي فقط مسجّل. اضغط «إضافة حساب آخر» لحفظ حساب ثانٍ والتبديل بينهما بضغطة زر.',
                  style: TextStyle(color: AppColors.textMuted, fontSize: 12.5),
                ),
              )
            else
              ...accounts.map((acc) {
                final login = acc['login'] ?? '';
                final isActive = login == currentLogin;
                return Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  decoration: BoxDecoration(
                    color: isActive
                        ? theme.accent.withValues(alpha: 0.18)
                        : Colors.black26,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: isActive ? theme.accentBright : Colors.white12,
                    ),
                  ),
                  child: ListTile(
                    leading: CircleAvatar(
                      backgroundImage: (acc['avatar'] ?? '').isNotEmpty
                          ? NetworkImage(acc['avatar']!)
                          : null,
                      child: (acc['avatar'] ?? '').isEmpty
                          ? const Icon(Icons.person_rounded)
                          : null,
                    ),
                    title: Text(
                      acc['name']?.isNotEmpty == true ? acc['name']! : login,
                      style: const TextStyle(
                          color: AppColors.textPrimary,
                          fontWeight: FontWeight.bold),
                    ),
                    subtitle: Text(
                      '@$login',
                      textDirection: TextDirection.ltr,
                      style: TextStyle(color: theme.accentBright, fontSize: 12),
                    ),
                    trailing: isActive
                        ? Icon(Icons.check_circle_rounded,
                            color: theme.accentBright)
                        : IconButton(
                            icon: const Icon(Icons.delete_outline_rounded,
                                color: Colors.redAccent, size: 20),
                            onPressed: () async {
                              await StorageService.removeSavedAccount(login);
                              if (ctx.mounted) Navigator.pop(ctx);
                              if (mounted) _showAccountSwitcherSheet();
                            },
                          ),
                    onTap: isActive
                        ? null
                        : () async {
                            final ok =
                                await StorageService.switchAccount(login);
                            if (ctx.mounted) Navigator.pop(ctx);
                            if (ok && mounted) {
                              widget.onLoggedOut();
                            }
                          },
                  ),
                );
              }),
            const SizedBox(height: 10),
            ElevatedButton.icon(
              onPressed: () async {
                await StorageService.clearSession();
                if (ctx.mounted) Navigator.pop(ctx);
                widget.onLoggedOut();
              },
              icon: const Icon(Icons.person_add_alt_1_rounded),
              label: const Text('إضافة حساب GitHub آخر'),
              style: ElevatedButton.styleFrom(
                backgroundColor: theme.accent,
                foregroundColor: theme.onAccent,
                padding: const EdgeInsets.symmetric(vertical: 13),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showPinSetupDialog() async {
    final existing = await StorageService.getAppPin();
    final ctrl = TextEditingController(text: existing);
    if (!mounted) return;
    final res = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.bgMid,
        title: const Text('قفل التطبيق برمز PIN'),
        content: TextField(
          controller: ctrl,
          keyboardType: TextInputType.number,
          obscureText: true,
          decoration: const InputDecoration(
            labelText: 'أدخل رمز PIN (اتركه فارغاً لإلغاء القفل)',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('إلغاء'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: const Text('حفظ'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (res != null) {
      await StorageService.saveAppPin(res);
      if (mounted) {
        showForgeSnack(
          context,
          res.isEmpty ? 'تم إيقاف قفل PIN.' : 'تم تفعيل قفل AppForge Pro بنجاح 🔒',
        );
      }
    }
  }

  Future<void> _showWebhookDialog() async {
    final existing = await StorageService.getWebhookUrl();
    final ctrl = TextEditingController(text: existing);
    if (!mounted) return;
    final res = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.bgMid,
        title: const Text('رابط Webhook للإشعارات'),
        content: TextField(
          controller: ctrl,
          textDirection: TextDirection.ltr,
          decoration: const InputDecoration(
            labelText: 'Discord / Telegram Webhook URL',
            hintText: 'https://discord.com/api/webhooks/...',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('إلغاء'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: const Text('حفظ'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (res != null) {
      await StorageService.saveWebhookUrl(res);
      if (mounted) {
        showForgeSnack(
          context,
          res.isEmpty ? 'تم حذف رابط Webhook.' : 'تم حفظ رابط Webhook بنجاح!',
        );
      }
    }
  }

  Future<void> _showSettingsBackupDialog() async {
    final exported = await StorageService.exportSettingsJson();
    final ctrl = TextEditingController(text: exported);
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.bgMid,
        title: const Text('نسخ واستعادة الإعدادات'),
        content: SingleChildScrollView(
          child: TextField(
            controller: ctrl,
            maxLines: 8,
            textDirection: TextDirection.ltr,
            style: const TextStyle(fontSize: 12, fontFamily: 'monospace'),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: ctrl.text));
              if (ctx.mounted) Navigator.pop(ctx);
              if (mounted) showForgeSnack(context, 'تم نسخ إعداداتك الاحتياطية!');
            },
            child: const Text('نسخ JSON'),
          ),
          ElevatedButton(
            onPressed: () async {
              try {
                await StorageService.importSettingsJson(ctrl.text);
                if (ctx.mounted) Navigator.pop(ctx);
                await _loadInitial();
                if (mounted) showForgeSnack(context, 'تم استعادة الإعدادات بنجاح!');
              } catch (e) {
                if (mounted) showForgeSnack(context, 'صيغة JSON غير صالحة.');
              }
            },
            child: const Text('استيراد'),
          ),
        ],
      ),
    );
    ctrl.dispose();
  }

  void _showThemePickerSheet() {
    showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      backgroundColor: AppThemeController.current.bgMid,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'اختر لون ومظهر التطبيق 🎨',
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.bold,
                color: AppThemeController.current.accentBright,
              ),
            ),
            const SizedBox(height: 6),
            const Text(
              'يتغير لون التطبيق بالكامل فوراً ويُحفظ تلقائياً.',
              style: TextStyle(color: AppColors.textMuted, fontSize: 12.5),
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: AppThemeController.presets.map((p) {
                final selected = AppThemeController.current.id == p.id;
                return InkWell(
                  borderRadius: BorderRadius.circular(18),
                  onTap: () async {
                    await AppThemeController.setTheme(p.id);
                    if (ctx.mounted) Navigator.pop(ctx);
                    if (mounted) {
                      setState(() {});
                      showForgeSnack(context, 'تم تغيير اللون إلى ${p.nameAr} ✨');
                    }
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    decoration: BoxDecoration(
                      color: p.accent.withValues(alpha: selected ? 0.28 : 0.12),
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(
                        color: selected ? p.accentBright : p.accent.withValues(alpha: 0.4),
                        width: selected ? 1.8 : 1,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 18,
                          height: 18,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: p.accent,
                            border: Border.all(color: Colors.white54, width: 1),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          p.nameAr,
                          style: const TextStyle(
                            color: AppColors.textPrimary,
                            fontWeight: FontWeight.bold,
                            fontSize: 13,
                          ),
                        ),
                        if (selected) ...[
                          const SizedBox(width: 6),
                          Icon(Icons.check_circle_rounded, size: 16, color: p.accentBright),
                        ],
                      ],
                    ),
                  ),
                );
              }).toList(),
            ),
            const SizedBox(height: 12),
          ],
        ),
      ),
    );
  }

  Widget _buildSettingsTab() {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 124),
      children: [
        GlassCard(
          child: Row(
            children: [
              CircleAvatar(
                radius: 28,
                backgroundColor: AppColors.accent.withOpacity(0.2),
                backgroundImage: (_profile['avatar'] ?? '').isNotEmpty
                    ? NetworkImage(_profile['avatar']!)
                    : null,
                child: (_profile['avatar'] ?? '').isEmpty
                    ? const Icon(Icons.person_rounded,
                        color: AppColors.accentBright)
                    : null,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _profile['name'] ?? 'مطور AppForge Pro',
                      style: const TextStyle(
                        color: AppColors.textPrimary,
                        fontWeight: FontWeight.bold,
                        fontSize: 16,
                      ),
                    ),
                    Text(
                      '@${_profile['login'] ?? ''}',
                      textDirection: TextDirection.ltr,
                      style: const TextStyle(
                        color: AppColors.accentBright,
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        GlassCard(
          child: ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.switch_account_rounded,
                color: AppThemeController.current.accentBright),
            title: const Text('تبديل حساب GitHub أو إضافة حساب آخر',
                style: TextStyle(color: AppColors.textPrimary)),
            subtitle: Text(
              'الحسابات المحفوظة: ${_savedAccounts.length} • بدّل بينها بضغطة زر',
              style: const TextStyle(color: AppColors.textMuted, fontSize: 12),
            ),
            trailing: const Icon(Icons.chevron_left_rounded,
                color: AppColors.textMuted),
            onTap: _showAccountSwitcherSheet,
          ),
        ),
        const SizedBox(height: 14),
        GlassCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.palette_rounded, color: AppThemeController.current.accentBright),
                  const SizedBox(width: 10),
                  const Text(
                    'ألوان ومظهر التطبيق',
                    style: TextStyle(color: AppColors.textPrimary, fontWeight: FontWeight.bold, fontSize: 15),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: AppThemeController.presets.map((p) {
                  final sel = AppThemeController.current.id == p.id;
                  return ChoiceChip(
                    avatar: CircleAvatar(backgroundColor: p.accent, radius: 7),
                    label: Text(p.nameAr),
                    selected: sel,
                    selectedColor: p.accent.withValues(alpha: 0.3),
                    onSelected: (_) async {
                      await AppThemeController.setTheme(p.id);
                      if (mounted) {
                        setState(() {});
                        showForgeSnack(context, 'تم تفعيل لون ${p.nameAr} 🎨');
                      }
                    },
                  );
                }).toList(),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        GlassCard(
          child: ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.auto_awesome_rounded,
                color: AppColors.accentBright),
            title: const Text('مفتاح Gemini AI (لإصلاح أخطاء البناء)',
                style: TextStyle(color: AppColors.textPrimary)),
            subtitle: const Text(
                'أضف مفتاحك المجاني لتحليل أخطاء البناء واقتراح الحل بالعربية',
                style: TextStyle(color: AppColors.textMuted, fontSize: 12)),
            trailing: const Icon(Icons.key_rounded, color: AppColors.accentBright),
            onTap: () async {
              final existing = await StorageService.getGeminiApiKey() ?? '';
              final ctrl = TextEditingController(text: existing);
              if (!mounted) return;
              final saved = await showDialog<bool>(
                context: context,
                builder: (ctx) => AlertDialog(
                  backgroundColor: AppColors.bgMid,
                  title: const Text('مفتاح Gemini API',
                      style: TextStyle(color: AppColors.textPrimary)),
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
                      const SizedBox(height: 10),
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
                      child: const Text('حفظ'),
                    ),
                  ],
                ),
              );
              if (saved == true) {
                await StorageService.saveGeminiApiKey(ctrl.text);
                if (mounted) {
                  showForgeSnack(context, 'تم حفظ مفتاح Gemini AI بنجاح!');
                }
              }
            },
          ),
        ),
        const SizedBox(height: 14),
        GlassCard(
          child: ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.lock_outline_rounded,
                color: AppThemeController.current.accentBright),
            title: const Text('قفل التطبيق برمز PIN',
                style: TextStyle(color: AppColors.textPrimary)),
            subtitle: const Text('حماية حساباتك وتوكنات GitHub عند فتح التطبيق',
                style: TextStyle(color: AppColors.textMuted, fontSize: 12)),
            onTap: _showPinSetupDialog,
          ),
        ),
        const SizedBox(height: 14),
        GlassCard(
          child: ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.webhook_rounded,
                color: AppThemeController.current.accentBright),
            title: const Text('إشعارات Discord / Telegram Webhook',
                style: TextStyle(color: AppColors.textPrimary)),
            subtitle: const Text('إرسال تنبيه فوري عند نجاح أو فشل أي بناء',
                style: TextStyle(color: AppColors.textMuted, fontSize: 12)),
            onTap: _showWebhookDialog,
          ),
        ),
        const SizedBox(height: 14),
        GlassCard(
          child: ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.backup_rounded, color: AppColors.cyan),
            title: const Text('نسخ واستعادة إعدادات AppForge Pro',
                style: TextStyle(color: AppColors.textPrimary)),
            subtitle: const Text('تصدير أو استيراد المشاريع المثبتة وإعداداتك كـ JSON',
                style: TextStyle(color: AppColors.textMuted, fontSize: 12)),
            onTap: _showSettingsBackupDialog,
          ),
        ),
        const SizedBox(height: 14),
        GlassCard(
          child: ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.system_update_rounded,
                color: AppColors.accentBright),
            title: const Text('التحقق من تحديثات AppForge Pro',
                style: TextStyle(color: AppColors.textPrimary)),
            subtitle: const Text('الإصدار الحالي v22.0.0 — فحص فوري لآخر نسخة',
                style: TextStyle(color: AppColors.textMuted, fontSize: 12)),
            onTap: () => UpdateService.checkAndPrompt(context, manual: true),
          ),
        ),
        const SizedBox(height: 14),
        GlassCard(
          child: ListTile(
            contentPadding: EdgeInsets.zero,
            leading:
                const Icon(Icons.notifications_active_rounded, color: AppColors.cyan),
            title: const Text('اختبار إشعارات البناء',
                style: TextStyle(color: AppColors.textPrimary)),
            subtitle: const Text('التأكد من وصول إشعارات انتهاء البناء على جهازك',
                style: TextStyle(color: AppColors.textMuted, fontSize: 12)),
            onTap: () async {
              await NotificationService.requestPermission();
              await NotificationService.showBuildNotification(
                title: 'AppForge Pro ✓',
                body: 'إشعارات البناء تعمل بنجاح على هاتفك!',
                id: 999,
              );
              if (mounted) {
                showForgeSnack(context, 'تم إرسال إشعار تجريبي! تحقق من شريط الإشعارات بالأعلى 🔔');
              }
            },
          ),
        ),
        const SizedBox(height: 14),
        GlassCard(
          child: ListTile(
            contentPadding: EdgeInsets.zero,
            leading:
                const Icon(Icons.chat_rounded, color: AppColors.accentBright),
            title: const Text('التواصل عبر واتساب',
                style: TextStyle(color: AppColors.textPrimary)),
            subtitle: const Text('للدعم الفني والمقترحات',
                style: TextStyle(color: AppColors.textMuted, fontSize: 12)),
            trailing: const Icon(Icons.open_in_new_rounded,
                color: AppColors.textMuted, size: 18),
            onTap: () => launchUrl(
              Uri.parse('https://wa.me/aryosi_.404?s=t'),
              mode: LaunchMode.externalApplication,
            ),
          ),
        ),
        const SizedBox(height: 14),
        ElevatedButton.icon(
          onPressed: () async {
            await StorageService.clearSession();
            widget.onLoggedOut();
          },
          icon: const Icon(Icons.logout_rounded),
          label: const Text('تسجيل الخروج'),
          style: ElevatedButton.styleFrom(
            backgroundColor: Colors.redAccent.withOpacity(0.2),
            foregroundColor: Colors.redAccent,
            elevation: 0,
            padding: const EdgeInsets.symmetric(vertical: 14),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
              side: const BorderSide(color: Colors.redAccent),
            ),
          ),
        ),
      ],
    );
  }
}
