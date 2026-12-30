import 'dart:convert';
import 'package:archive/archive.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import '../models/github_models.dart';
import '../services/github_service.dart';
import '../services/theme_controller.dart';
import '../widgets/glass_scaffold.dart';

class DevSuiteScreen extends StatefulWidget {
  final GitHubService gh;
  final List<GitHubRepo> repos;

  const DevSuiteScreen({
    super.key,
    required this.gh,
    required this.repos,
  });

  @override
  State<DevSuiteScreen> createState() => _DevSuiteScreenState();
}

class _DevSuiteScreenState extends State<DevSuiteScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabs;
  GitHubRepo? _selectedRepo;

  // Tab 1: Pub.dev Manager
  final _pubSearchCtrl = TextEditingController();
  bool _searchingPub = false;
  List<({String name, String version, String desc})> _pubResults = [];
  String? _addingPkg;

  // Tab 2: Security Scanner
  bool _scanning = false;
  int _securityScore = 100;
  List<({String file, String severity, String detail})> _findings = [];
  int _scannedFilesCount = 0;

  // Tab 3: APK Diff Analyzer
  Map<String, dynamic>? _oldApk;
  Map<String, dynamic>? _newApk;
  Map<String, dynamic>? _apkDiff;

  // Tab 4: Live Theme Designer
  Color _primaryColor = const Color(0xFF10B981);
  Color _secondaryColor = const Color(0xFF34D399);
  Color _bgColor = const Color(0xFF060E0B);
  double _cardRadius = 22;
  bool _injectingTheme = false;

  static const List<Color> _swatches = [
    Color(0xFF10B981),
    Color(0xFF3B82F6),
    Color(0xFFA855F7),
    Color(0xFFF59E0B),
    Color(0xFFEF4444),
    Color(0xFF06B6D4),
    Color(0xFFEC4899),
    Color(0xFF22C55E),
  ];

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: 4, vsync: this);
    if (widget.repos.isNotEmpty) {
      _selectedRepo = widget.repos.first;
    }
  }

  @override
  void dispose() {
    _tabs.dispose();
    _pubSearchCtrl.dispose();
    super.dispose();
  }

  // ---------------- TAB 1: PUB.DEV ----------------
  Future<void> _searchPubDev() async {
    final q = _pubSearchCtrl.text.trim();
    if (q.isEmpty) return;
    setState(() {
      _searchingPub = true;
      _pubResults = [];
    });
    try {
      final res = await http
          .get(Uri.parse('https://pub.dev/api/search?q=${Uri.encodeQueryComponent(q)}'))
          .timeout(const Duration(seconds: 15));
      if (res.statusCode != 200) {
        throw Exception('HTTP ${res.statusCode}');
      }
      final data = jsonDecode(res.body) as Map<String, dynamic>;
      final pkgs = (data['packages'] as List<dynamic>? ?? []).take(8).toList();
      final out = <({String name, String version, String desc})>[];
      for (final p in pkgs) {
        final name = (p['package'] ?? '').toString();
        if (name.isEmpty) continue;
        try {
          final infoRes = await http
              .get(Uri.parse('https://pub.dev/api/packages/$name'))
              .timeout(const Duration(seconds: 10));
          if (infoRes.statusCode == 200) {
            final info = jsonDecode(infoRes.body) as Map<String, dynamic>;
            final latest = info['latest'] as Map<String, dynamic>? ?? {};
            final pubspec = latest['pubspec'] as Map<String, dynamic>? ?? {};
            out.add((
              name: name,
              version: (latest['version'] ?? '1.0.0').toString(),
              desc: (pubspec['description'] ?? '').toString(),
            ));
          }
        } catch (_) {}
      }
      if (mounted) setState(() => _pubResults = out);
    } catch (e) {
      if (mounted) showForgeSnack(context, 'تعذر البحث في pub.dev: $e');
    } finally {
      if (mounted) setState(() => _searchingPub = false);
    }
  }

  Future<void> _addPackageToRepo(String pkgName, String version) async {
    final repo = _selectedRepo;
    if (repo == null) {
      showForgeSnack(context, 'اختر مستودعاً أولاً.');
      return;
    }
    setState(() => _addingPkg = pkgName);
    try {
      final file = await widget.gh.getFileContent(
        repo.owner,
        repo.name,
        'pubspec.yaml',
        repo.defaultBranch,
      );
      var content = (file['content'] ?? '').toString();
      final sha = file['sha']?.toString();
      final depLine = '  $pkgName: ^$version';
      final existingRx = RegExp('^\\s*$pkgName\\s*:.*\$', multiLine: true);
      if (existingRx.hasMatch(content)) {
        content = content.replaceFirst(existingRx, depLine);
      } else if (content.contains('dependencies:')) {
        content = content.replaceFirst(
          'dependencies:',
          'dependencies:\n$depLine',
        );
      } else {
        content = '$content\ndependencies:\n$depLine\n';
      }
      await widget.gh.putFileContent(
        owner: repo.owner,
        repo: repo.name,
        path: 'pubspec.yaml',
        content: content,
        existingSha: sha,
        branch: repo.defaultBranch,
        commitMessage: 'Add $pkgName ^$version via AppForge Pro',
      );
      if (mounted) {
        showForgeSnack(context, 'تمت إضافة $pkgName: ^$version إلى ${repo.name} ✓');
      }
    } catch (e) {
      if (mounted) showForgeSnack(context, 'فشل التحديث: $e');
    } finally {
      if (mounted) setState(() => _addingPkg = null);
    }
  }

  // ---------------- TAB 2: SECURITY SCANNER ----------------
  Future<void> _runSecurityScan() async {
    final repo = _selectedRepo;
    if (repo == null) {
      showForgeSnack(context, 'اختر مستودعاً أولاً.');
      return;
    }
    setState(() {
      _scanning = true;
      _findings = [];
      _securityScore = 100;
      _scannedFilesCount = 0;
    });

    final patterns = <(RegExp, String, String, int)>[
      (RegExp(r'ghp_[A-Za-z0-9]{20,}'), 'عالي', 'تم العثور على GitHub Token مكشوف!', 35),
      (RegExp(r'github_pat_[A-Za-z0-9_]{20,}'), 'عالي', 'تم العثور على GitHub PAT مكشوف!', 35),
      (RegExp(r'AIza[0-9A-Za-z\-_]{30,}'), 'عالي', 'تم العثور على Google/Gemini API Key مكشوف!', 30),
      (RegExp(r'AKIA[0-9A-Z]{16}'), 'عالي', 'تم العثور على AWS Access Key مكشوف!', 35),
      (RegExp(r'(?:password|secret|api_key)\s*[:=]\s*["\x27][^"\x27]{6,}["\x27]', caseSensitive: false), 'متوسط', 'قيمة سرية أو كلمة مرور مكتوبة نصياً في الكود', 15),
      (RegExp(r'http://(?!localhost|127\.0\.0\.1)'), 'منخفض', 'رابط HTTP غير مشفّر (يُفضّل HTTPS)', 5),
    ];

    try {
      final tree = await widget.gh.listRepoFiles(
        repo.owner,
        repo.name,
        repo.defaultBranch,
      );
      final targets = tree
          .where((f) =>
              !f.isDir &&
              (f.path.endsWith('.dart') ||
                  f.path == 'pubspec.yaml' ||
                  f.path.endsWith('AndroidManifest.xml') ||
                  f.path.endsWith('.yml')))
          .take(14)
          .toList();

      int score = 100;
      final found = <({String file, String severity, String detail})>[];

      for (final item in targets) {
        try {
          final file = await widget.gh.getFileContent(
            repo.owner,
            repo.name,
            item.path,
            repo.defaultBranch,
          );
          final text = (file['content'] ?? '').toString();
          _scannedFilesCount++;
          for (final p in patterns) {
            if (p.$1.hasMatch(text)) {
              found.add((file: item.path, severity: p.$2, detail: p.$3));
              score -= p.$4;
            }
          }
        } catch (_) {}
      }

      if (score < 0) score = 0;
      if (mounted) {
        setState(() {
          _securityScore = score;
          _findings = found;
        });
      }
    } catch (e) {
      if (mounted) showForgeSnack(context, 'تعذر الفحص: $e');
    } finally {
      if (mounted) setState(() => _scanning = false);
    }
  }

  // ---------------- TAB 3: APK DIFF ANALYZER ----------------
  Future<void> _pickApkForDiff(bool isOld) async {
    try {
      final file = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: ['apk'],
      );
      if (file == null) return;
      final bytes = await file.readAsBytes();
      final archive = ZipDecoder().decodeBytes(bytes);
      final entryNames = <String>{};
      final abis = <String>{};
      int dexCount = 0;
      for (final e in archive) {
        entryNames.add(e.name);
        if (e.name.endsWith('.dex')) dexCount++;
        if (e.name.startsWith('lib/')) {
          final parts = e.name.split('/');
          if (parts.length >= 2) abis.add(parts[1]);
        }
      }
      final info = <String, dynamic>{
        'name': file.name,
        'sizeBytes': bytes.length,
        'files': entryNames,
        'dex': dexCount,
        'abis': abis.isEmpty ? 'Universal' : abis.join(', '),
      };
      setState(() {
        if (isOld) {
          _oldApk = info;
        } else {
          _newApk = info;
        }
        if (_oldApk != null && _newApk != null) {
          final oldFiles = _oldApk!['files'] as Set<String>;
          final newFiles = _newApk!['files'] as Set<String>;
          final added = newFiles.difference(oldFiles);
          final removed = oldFiles.difference(newFiles);
          final diffBytes =
              (_newApk!['sizeBytes'] as int) - (_oldApk!['sizeBytes'] as int);
          _apkDiff = {
            'diffMb': (diffBytes / (1024 * 1024)).toStringAsFixed(2),
            'increased': diffBytes > 0,
            'addedCount': added.length,
            'removedCount': removed.length,
            'sampleAdded': added.take(5).toList(),
            'sampleRemoved': removed.take(5).toList(),
          };
        }
      });
    } catch (e) {
      if (mounted) showForgeSnack(context, 'تعذر قراءة ملف APK: $e');
    }
  }

  // ---------------- TAB 4: LIVE THEME GENERATOR ----------------
  String _toHex(Color c) =>
      '0x${c.toARGB32().toRadixString(16).padLeft(8, '0').toUpperCase()}';

  Future<void> _injectGeneratedTheme() async {
    final repo = _selectedRepo;
    if (repo == null) {
      showForgeSnack(context, 'اختر مستودعاً أولاً.');
      return;
    }
    setState(() => _injectingTheme = true);
    try {
      final pHex = _toHex(_primaryColor);
      final sHex = _toHex(_secondaryColor);
      final bHex = _toHex(_bgColor);
      final rVal = _cardRadius.toStringAsFixed(0);
      final code = '''import 'package:flutter/material.dart';

class GeneratedAppTheme {
  static const Color primary = Color($pHex);
  static const Color secondary = Color($sHex);
  static const Color background = Color($bHex);
  static const double cardRadius = $rVal;

  static ThemeData build() {
    return ThemeData.dark(useMaterial3: true).copyWith(
      scaffoldBackgroundColor: background,
      colorScheme: ColorScheme.fromSeed(
        seedColor: primary,
        primary: primary,
        secondary: secondary,
        brightness: Brightness.dark,
      ),
      cardTheme: CardThemeData(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(cardRadius),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: primary,
          foregroundColor: Colors.black,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(cardRadius - 4),
          ),
        ),
      ),
    );
  }
}
''';
      String? existingSha;
      try {
        final cur = await widget.gh.getFileContent(
          repo.owner,
          repo.name,
          'lib/app_theme.dart',
          repo.defaultBranch,
        );
        existingSha = cur['sha']?.toString();
      } catch (_) {}

      await widget.gh.putFileContent(
        owner: repo.owner,
        repo: repo.name,
        path: 'lib/app_theme.dart',
        content: code,
        existingSha: existingSha,
        branch: repo.defaultBranch,
        commitMessage: 'Inject lib/app_theme.dart via AppForge Pro Theme Designer',
      );
      if (mounted) {
        showForgeSnack(context, 'تم حقن lib/app_theme.dart في ${repo.name} بنجاح ✓');
      }
    } catch (e) {
      if (mounted) showForgeSnack(context, 'تعذر الحقن: $e');
    } finally {
      if (mounted) setState(() => _injectingTheme = false);
    }
  }

  Widget _repoDropdown() {
    if (widget.repos.isEmpty) {
      return const Text('لا توجد مستودعات متاحة.',
          style: TextStyle(color: AppColors.textMuted));
    }
    return DropdownButtonFormField<GitHubRepo>(
      initialValue: _selectedRepo,
      dropdownColor: AppColors.bgMid,
      decoration: const InputDecoration(
        labelText: 'المستودع المستهدف',
        prefixIcon: Icon(Icons.folder_special_rounded),
      ),
      items: widget.repos
          .map((r) => DropdownMenuItem(
                value: r,
                child: Text(r.name, overflow: TextOverflow.ellipsis),
              ))
          .toList(),
      onChanged: (v) => setState(() => _selectedRepo = v),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = AppThemeController.current;
    return ForgeScaffold(
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        title: const Text('أدوات المطور المتقدمة 🛠️'),
        bottom: TabBar(
          controller: _tabs,
          isScrollable: true,
          indicatorColor: t.accentBright,
          labelColor: t.accentBright,
          unselectedLabelColor: AppColors.textMuted,
          tabs: const [
            Tab(icon: Icon(Icons.inventory_2_rounded), text: 'حزم pub.dev'),
            Tab(icon: Icon(Icons.shield_rounded), text: 'فحص الأمان'),
            Tab(icon: Icon(Icons.compare_rounded), text: 'مقارنة APK'),
            Tab(icon: Icon(Icons.color_lens_rounded), text: 'مصمم الثيم'),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabs,
        children: [
          // TAB 1: PUB.DEV
          ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
            children: [
              GlassCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _repoDropdown(),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _pubSearchCtrl,
                            textDirection: TextDirection.ltr,
                            onSubmitted: (_) => _searchPubDev(),
                            decoration: const InputDecoration(
                              hintText: 'ابحث عن حزمة (مثلاً: webview_flutter)',
                              prefixIcon: Icon(Icons.search_rounded),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        ElevatedButton(
                          onPressed: _searchingPub ? null : _searchPubDev,
                          child: const Text('بحث'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              if (_searchingPub)
                const Center(child: CircularProgressIndicator())
              else
                ..._pubResults.map((p) => GlassCard(
                      margin: const EdgeInsets.only(bottom: 10),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '${p.name}  ^${p.version}',
                                  textDirection: TextDirection.ltr,
                                  style: TextStyle(
                                    color: t.accentBright,
                                    fontWeight: FontWeight.bold,
                                    fontSize: 14,
                                  ),
                                ),
                                if (p.desc.isNotEmpty) ...[
                                  const SizedBox(height: 4),
                                  Text(
                                    p.desc,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: AppColors.textMuted,
                                      fontSize: 12,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          ElevatedButton(
                            onPressed: _addingPkg == p.name
                                ? null
                                : () => _addPackageToRepo(p.name, p.version),
                            child: Text(_addingPkg == p.name ? '...' : 'إضافة'),
                          ),
                        ],
                      ),
                    )),
            ],
          ),

          // TAB 2: SECURITY SCANNER
          ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
            children: [
              GlassCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _repoDropdown(),
                    const SizedBox(height: 12),
                    ElevatedButton.icon(
                      onPressed: _scanning ? null : _runSecurityScan,
                      icon: _scanning
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.security_rounded),
                      label: Text(_scanning
                          ? 'جاري فحص ملفات المشروع...'
                          : 'بدء فحص الأمان والأسرار'),
                    ),
                  ],
                ),
              ),
              if (_scannedFilesCount > 0) ...[
                const SizedBox(height: 14),
                GlassCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'درجة الأمان: $_securityScore / 100',
                            style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.bold,
                              color: _securityScore >= 80
                                  ? t.accentBright
                                  : Colors.orangeAccent,
                            ),
                          ),
                          Text(
                            'فُحص $_scannedFilesCount ملف',
                            style: const TextStyle(
                                color: AppColors.textMuted, fontSize: 12),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      if (_findings.isEmpty)
                        const Text(
                          'ممتاز! لم يتم العثور على أي مفاتيح مكشوفة أو مشاكل أمنية واضحة ✓',
                          style: TextStyle(color: AppColors.accentBright),
                        )
                      else
                        ..._findings.map((f) => Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: Text(
                                '• [${f.severity}] ${f.file}: ${f.detail}',
                                style: TextStyle(
                                  color: f.severity == 'عالي'
                                      ? Colors.redAccent
                                      : Colors.amber,
                                  fontSize: 12.5,
                                ),
                              ),
                            )),
                    ],
                  ),
                ),
              ],
            ],
          ),

          // TAB 3: APK DIFF ANALYZER
          ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
            children: [
              GlassCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    OutlinedButton.icon(
                      onPressed: () => _pickApkForDiff(true),
                      icon: const Icon(Icons.android_rounded),
                      label: Text(_oldApk == null
                          ? 'اختيار ملف APK القديم'
                          : 'القديم: ${_oldApk!['name']} (${((_oldApk!['sizeBytes'] as int) / (1024 * 1024)).toStringAsFixed(2)} MB)'),
                    ),
                    const SizedBox(height: 10),
                    OutlinedButton.icon(
                      onPressed: () => _pickApkForDiff(false),
                      icon: const Icon(Icons.new_releases_rounded),
                      label: Text(_newApk == null
                          ? 'اختيار ملف APK الجديد'
                          : 'الجديد: ${_newApk!['name']} (${((_newApk!['sizeBytes'] as int) / (1024 * 1024)).toStringAsFixed(2)} MB)'),
                    ),
                  ],
                ),
              ),
              if (_apkDiff != null) ...[
                const SizedBox(height: 14),
                GlassCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'فرق الحجم: ${_apkDiff!['increased'] == true ? '+' : ''}${_apkDiff!['diffMb']} MB',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          color: _apkDiff!['increased'] == true
                              ? Colors.amber
                              : t.accentBright,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'ملفات مضافة: +${_apkDiff!['addedCount']}  •  ملفات محذوفة: -${_apkDiff!['removedCount']}',
                        style: const TextStyle(
                            color: AppColors.textPrimary, fontSize: 13),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'معماريات الجديد: ${_newApk!['abis']}  •  ملفات DEX: ${_newApk!['dex']}',
                        style: const TextStyle(
                            color: AppColors.textMuted, fontSize: 12),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),

          // TAB 4: LIVE THEME DESIGNER
          ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
            children: [
              GlassCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _repoDropdown(),
                    const SizedBox(height: 14),
                    const Text('اللون الأساسي (Primary):',
                        style: TextStyle(fontSize: 13, color: AppColors.textMuted)),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      children: _swatches
                          .map((c) => GestureDetector(
                                onTap: () => setState(() => _primaryColor = c),
                                child: Container(
                                  width: 34,
                                  height: 34,
                                  decoration: BoxDecoration(
                                    color: c,
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                      color: _primaryColor == c
                                          ? Colors.white
                                          : Colors.transparent,
                                      width: 2.5,
                                    ),
                                  ),
                                ),
                              ))
                          .toList(),
                    ),
                    const SizedBox(height: 12),
                    Text('استدارة الحواف: ${_cardRadius.toStringAsFixed(0)} px',
                        style: const TextStyle(
                            fontSize: 13, color: AppColors.textMuted)),
                    Slider(
                      value: _cardRadius,
                      min: 8,
                      max: 32,
                      activeColor: _primaryColor,
                      onChanged: (v) => setState(() => _cardRadius = v),
                    ),
                    const SizedBox(height: 8),
                    // Live Preview Box
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: _bgColor,
                        borderRadius: BorderRadius.circular(_cardRadius),
                        border: Border.all(
                            color: _primaryColor.withValues(alpha: 0.6)),
                      ),
                      child: Row(
                        children: [
                          CircleAvatar(
                            backgroundColor: _primaryColor,
                            child: const Icon(Icons.auto_awesome_rounded,
                                color: Colors.black),
                          ),
                          const SizedBox(width: 12),
                          const Expanded(
                            child: Text(
                              'معاينة حية لبطاقة تطبيقك',
                              style: TextStyle(
                                  fontWeight: FontWeight.bold, fontSize: 14),
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 12, vertical: 6),
                            decoration: BoxDecoration(
                              color: _primaryColor,
                              borderRadius:
                                  BorderRadius.circular(_cardRadius - 4),
                            ),
                            child: const Text('زر',
                                style: TextStyle(
                                    color: Colors.black,
                                    fontWeight: FontWeight.bold)),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    ElevatedButton.icon(
                      onPressed: _injectingTheme ? null : _injectGeneratedTheme,
                      icon: const Icon(Icons.upload_file_rounded),
                      label: Text(_injectingTheme
                          ? 'جاري حقن الثيم...'
                          : 'توليد وحقن lib/app_theme.dart في المستودع'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
