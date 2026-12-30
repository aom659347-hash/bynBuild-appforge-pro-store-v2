import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:archive/archive.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/github_models.dart';
import '../services/github_service.dart';
import '../services/theme_controller.dart';
import '../widgets/glass_scaffold.dart';
import 'repo_detail_screen.dart';

class UltraToolsScreen extends StatefulWidget {
  final GitHubService gh;
  final List<GitHubRepo> repos;
  final VoidCallback onRepoCreated;
  final VoidCallback onBuildDownloaded;

  const UltraToolsScreen({
    super.key,
    required this.gh,
    required this.repos,
    required this.onRepoCreated,
    required this.onBuildDownloaded,
  });

  @override
  State<UltraToolsScreen> createState() => _UltraToolsScreenState();
}

class _UltraToolsScreenState extends State<UltraToolsScreen> {
  // 1. Offline HTML -> APK
  final _htmlAppNameCtrl = TextEditingController();
  final _htmlCodeCtrl = TextEditingController(
    text:
        '<!DOCTYPE html>\n<html lang="ar" dir="rtl">\n<head><meta charset="UTF-8"><meta name="viewport" content="width=device-width,initial-scale=1.0"><title>تطبيقي</title><style>body{background:#060b09;color:#f0fdf8;font-family:sans-serif;text-align:center;padding:40px;}</style></head>\n<body><h1>مرحباً بك في تطبيقي!</h1><p>يعمل بالكامل بدون إنترنت.</p></body>\n</html>',
  );
  bool _buildingHtml = false;

  // 2. Batch Queue Builder
  final Set<String> _selectedRepos = {};
  bool _runningBatch = false;

  // 3. One-Tap Fork
  final _forkUrlCtrl = TextEditingController();
  bool _forking = false;

  // 4. Privacy Policy Generator
  final _ppAppCtrl = TextEditingController();
  final _ppEmailCtrl = TextEditingController();
  String _generatedPrivacy = '';

  // 5. Local APK Inspector
  Map<String, dynamic>? _apkInfo;

  @override
  void dispose() {
    _htmlAppNameCtrl.dispose();
    _htmlCodeCtrl.dispose();
    _forkUrlCtrl.dispose();
    _ppAppCtrl.dispose();
    _ppEmailCtrl.dispose();
    super.dispose();
  }

  String _slugify(String s) {
    final slug = s
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
        .replaceAll(RegExp(r'^-+|-+$'), '');
    return slug.isEmpty
        ? 'html-app-${DateTime.now().millisecondsSinceEpoch % 10000}'
        : slug;
  }

  Future<void> _pickHtmlFile() async {
    final file = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: ['html', 'htm'],
    );
    if (file == null) return;
    final bytes = await file.readAsBytes();
    if (bytes.isNotEmpty && mounted) {
      setState(() {
        _htmlCodeCtrl.text = utf8.decode(bytes, allowMalformed: true);
        if (_htmlAppNameCtrl.text.trim().isEmpty) {
          _htmlAppNameCtrl.text = file.name.replaceAll(RegExp(r'\.html?$', caseSensitive: false), '');
        }
      });
    }
  }

  Future<void> _buildOfflineHtmlApk() async {
    final appName = _htmlAppNameCtrl.text.trim();
    final html = _htmlCodeCtrl.text.trim();
    if (appName.isEmpty || html.isEmpty) {
      showForgeSnack(context, 'أدخل اسم التطبيق وكود HTML أولاً.');
      return;
    }
    setState(() => _buildingHtml = true);
    try {
      final slug = _slugify(appName);
      final projName = slug.replaceAll('-', '_');
      final safeApp = appName.replaceAll("'", '').replaceAll('"', '');
      final htmlB64 = base64Encode(utf8.encode(html));

      final pubspec = '''name: $projName
description: "$safeApp - Offline HTML App built with AppForge Pro"
publish_to: 'none'
version: 1.0.0+1

environment:
  sdk: '>=3.10.0 <4.0.0'

dependencies:
  flutter:
    sdk: flutter
  webview_flutter: ^4.10.0

flutter:
  uses-material-design: true
''';

      final mainDart = '''import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const OfflineHtmlApp());
}

class OfflineHtmlApp extends StatelessWidget {
  const OfflineHtmlApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '$safeApp',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark(useMaterial3: true),
      home: const OfflineHtmlPage(),
    );
  }
}

class OfflineHtmlPage extends StatefulWidget {
  const OfflineHtmlPage({super.key});

  @override
  State<OfflineHtmlPage> createState() => _OfflineHtmlPageState();
}

class _OfflineHtmlPageState extends State<OfflineHtmlPage> {
  static const String _htmlBase64 = '$htmlB64';
  late final WebViewController _ctrl;

  @override
  void initState() {
    super.initState();
    final decodedHtml = utf8.decode(base64Decode(_htmlBase64));
    _ctrl = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..loadHtmlString(decodedHtml);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(child: WebViewWidget(controller: _ctrl)),
    );
  }
}
''';

      final workflow = '''name: Build $safeApp Offline APK

on:
  push:
    branches: [ main, master ]
  workflow_dispatch:

jobs:
  build:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - uses: actions/setup-java@v5
        with:
          distribution: 'temurin'
          java-version: '17'
      - uses: subosito/flutter-action@v2
        with:
          channel: 'stable'
          cache: true
      - run: |
          flutter create --platforms=android --org com.appforge --project-name $projName .
          rm -rf test
      - name: Configure App Name & SDK 36
        run: |
          python3 - << 'PYEOF'
          import os, re
          mpath = "android/app/src/main/AndroidManifest.xml"
          m = open(mpath, encoding="utf-8").read()
          m = re.sub(r'android:label="[^"]*"', 'android:label="$safeApp"', m, count=1)
          open(mpath, "w", encoding="utf-8").write(m)
          gpath = "android/app/build.gradle.kts" if os.path.exists("android/app/build.gradle.kts") else "android/app/build.gradle"
          g = open(gpath, encoding="utf-8").read()
          g = re.sub(r'compileSdk\\s*=\\s*flutter\\.compileSdkVersion', 'compileSdk = 36', g)
          g = re.sub(r'targetSdk\\s*=\\s*flutter\\.targetSdkVersion', 'targetSdk = 36', g)
          g = re.sub(r'minSdk\\s*=\\s*flutter\\.minSdkVersion', 'minSdk = 24', g)
          open(gpath, "w", encoding="utf-8").write(g)
          PYEOF
      - run: flutter pub get
      - run: flutter build apk --release
      - uses: actions/upload-artifact@v4
        with:
          name: $slug-apk
          path: build/app/outputs/flutter-apk/app-release.apk
          retention-days: 14
''';

      final repo = await widget.gh.createRepo(
        name: slug,
        description: 'Offline HTML-to-APK built with AppForge Pro',
      );
      await widget.gh.pushFilesAtomic(
        owner: repo.owner,
        repo: repo.name,
        branch: repo.defaultBranch,
        files: {
          'pubspec.yaml': Uint8List.fromList(utf8.encode(pubspec)),
          'lib/main.dart': Uint8List.fromList(utf8.encode(mainDart)),
          '.github/workflows/build.yml': Uint8List.fromList(utf8.encode(workflow)),
        },
        commitMessage: 'AppForge Pro: Offline HTML-to-APK project',
      );
      widget.onRepoCreated();
      if (!mounted) return;
      showForgeSnack(context, 'تم رفع مشروع HTML أوفلاين وبدأ بناء الـ APK!');
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => RepoDetailScreen(
            gh: widget.gh,
            repo: repo,
            onBuildDownloaded: widget.onBuildDownloaded,
          ),
        ),
      );
    } catch (e) {
      if (mounted) showForgeSnack(context, 'خطأ: $e');
    } finally {
      if (mounted) setState(() => _buildingHtml = false);
    }
  }

  Future<void> _runBatchBuilds() async {
    if (_selectedRepos.isEmpty) {
      showForgeSnack(context, 'اختر مستودعاً واحداً على الأقل.');
      return;
    }
    setState(() => _runningBatch = true);
    int ok = 0;
    for (final fullName in _selectedRepos) {
      final repo = widget.repos.firstWhere((r) => r.fullName == fullName);
      try {
        await widget.gh.triggerWorkflow(
          owner: repo.owner,
          repo: repo.name,
          branch: repo.defaultBranch,
        );
        ok++;
      } catch (_) {}
    }
    if (mounted) {
      setState(() => _runningBatch = false);
      showForgeSnack(
        context,
        'تم إطلاق البناء لـ $ok من أصل ${_selectedRepos.length} مشروع بنجاح!',
      );
    }
  }

  Future<void> _runFork() async {
    final raw = _forkUrlCtrl.text.trim();
    if (raw.isEmpty) {
      showForgeSnack(context, 'أدخل رابط مستودع GitHub عام أولاً.');
      return;
    }
    setState(() => _forking = true);
    try {
      final parsed = GitHubService.parseGitHubUrl(raw);
      final forked = await widget.gh.forkRepository(parsed.owner, parsed.repo);
      widget.onRepoCreated();
      if (!mounted) return;
      showForgeSnack(context, 'تم استنساخ ${forked.name} إلى حسابك بنجاح!');
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => RepoDetailScreen(
            gh: widget.gh,
            repo: forked,
            onBuildDownloaded: widget.onBuildDownloaded,
          ),
        ),
      );
    } catch (e) {
      if (mounted) showForgeSnack(context, 'تعذر الاستنساخ: $e');
    } finally {
      if (mounted) setState(() => _forking = false);
    }
  }

  void _generatePrivacyPolicy() {
    final app = _ppAppCtrl.text.trim().isEmpty ? 'تطبيقي' : _ppAppCtrl.text.trim();
    final email = _ppEmailCtrl.text.trim().isEmpty
        ? 'support@example.com'
        : _ppEmailCtrl.text.trim();
    final date = DateTime.now().toIso8601String().split('T').first;
    setState(() {
      _generatedPrivacy = '''<!DOCTYPE html>
<html lang="ar" dir="rtl">
<head><meta charset="UTF-8"><meta name="viewport" content="width=device-width,initial-scale=1.0"><title>سياسة الخصوصية - $app</title></head>
<body style="font-family:sans-serif;max-width:760px;margin:30px auto;padding:20px;line-height:1.8;">
<h1>سياسة الخصوصية لتطبيق $app</h1>
<p><strong>آخر تحديث:</strong> $date</p>
<p>يحترم تطبيق <strong>$app</strong> خصوصية مستخدميه. لا نقوم ببيع أو مشاركة أي بيانات شخصية مع أطراف خارجية غير مصرح لها.</p>
<h2>1. البيانات التي نستخدمها</h2>
<p>قد يستخدم التطبيق الإعدادات المحلية المحفوظة على جهازك فقط لتحسين تجربتك دون رفعها لأي خادم خارجي إلا عند طلبك الصريح.</p>
<h2>2. الأذونات</h2>
<p>يستخدم التطبيق فقط الأذونات الضرورية لتشغيل ميزاته الأساسية (مثل الاتصال بالإنترنت عند الحاجة).</p>
<h2>3. التواصل معنا</h2>
<p>لأي استفسار حول الخصوصية، تواصل معنا عبر البريد: <a href="mailto:$email">$email</a></p>
</body>
</html>''';
    });
  }

  Future<void> _inspectLocalApk() async {
    final file = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: ['apk'],
    );
    if (file == null) return;
    try {
      final bytes = await file.readAsBytes();
      final archive = ZipDecoder().decodeBytes(bytes);
      final abis = <String>{};
      int dexCount = 0;
      bool hasManifest = false;
      bool hasFlutter = false;
      for (final item in archive) {
        if (item.name == 'AndroidManifest.xml') hasManifest = true;
        if (item.name.endsWith('.dex')) dexCount++;
        if (item.name.contains('libflutter.so')) hasFlutter = true;
        if (item.name.startsWith('lib/')) {
          final parts = item.name.split('/');
          if (parts.length >= 2) abis.add(parts[1]);
        }
      }
      if (mounted) {
        setState(() {
          _apkInfo = {
            'name': file.name,
            'sizeMb': (bytes.length / (1024 * 1024)).toStringAsFixed(2),
            'files': archive.length,
            'dex': dexCount,
            'manifest': hasManifest,
            'flutter': hasFlutter,
            'abis': abis.isEmpty ? 'Universal / None' : abis.join(', '),
          };
        });
      }
    } catch (e) {
      if (mounted) showForgeSnack(context, 'تعذر قراءة ملف APK: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = AppThemeController.current;
    return ForgeScaffold(
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        title: const Text('أدوات AppForge الخارقة ⚡'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
        children: [
          // Tool 1: Offline HTML -> APK
          GlassCard(
            margin: const EdgeInsets.only(bottom: 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(Icons.html_rounded, color: theme.accentBright),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text(
                        '1. محوّل HTML/CSS/JS إلى APK أوفلاين',
                        style: TextStyle(
                            fontWeight: FontWeight.bold, fontSize: 15),
                      ),
                    ),
                    TextButton.icon(
                      onPressed: _pickHtmlFile,
                      icon: const Icon(Icons.upload_file_rounded, size: 17),
                      label: const Text('استيراد ملف'),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _htmlAppNameCtrl,
                  decoration: const InputDecoration(
                    labelText: 'اسم التطبيق',
                    hintText: 'مثلاً: لعبتي أوفلاين',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _htmlCodeCtrl,
                  maxLines: 5,
                  textDirection: TextDirection.ltr,
                  style: const TextStyle(fontSize: 12, fontFamily: 'monospace'),
                  decoration: const InputDecoration(
                    labelText: 'كود HTML الكامل',
                  ),
                ),
                const SizedBox(height: 12),
                ElevatedButton.icon(
                  onPressed: _buildingHtml ? null : _buildOfflineHtmlApk,
                  icon: _buildingHtml
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                              strokeWidth: 2, color: Colors.white),
                        )
                      : const Icon(Icons.rocket_launch_rounded),
                  label: Text(_buildingHtml
                      ? 'جاري التوليد والرفع...'
                      : 'بناء تطبيق أوفلاين APK'),
                ),
              ],
            ),
          ),

          // Tool 2: Batch Queue Builder
          GlassCard(
            margin: const EdgeInsets.only(bottom: 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(Icons.playlist_play_rounded, color: theme.accentBright),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text(
                        '2. البناء الجماعي (Batch Queue)',
                        style: TextStyle(
                            fontWeight: FontWeight.bold, fontSize: 15),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                const Text(
                  'اختر عدة مشاريع لتشغيل البناء لها جميعاً دفعة واحدة:',
                  style: TextStyle(color: AppColors.textMuted, fontSize: 12),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: widget.repos.take(12).map((r) {
                    final sel = _selectedRepos.contains(r.fullName);
                    return FilterChip(
                      label: Text(r.name, style: const TextStyle(fontSize: 12)),
                      selected: sel,
                      onSelected: (v) {
                        setState(() {
                          if (v) {
                            _selectedRepos.add(r.fullName);
                          } else {
                            _selectedRepos.remove(r.fullName);
                          }
                        });
                      },
                    );
                  }).toList(),
                ),
                const SizedBox(height: 12),
                ElevatedButton.icon(
                  onPressed: _runningBatch ? null : _runBatchBuilds,
                  icon: const Icon(Icons.play_arrow_rounded),
                  label: Text(_runningBatch
                      ? 'جاري تشغيل الطابور...'
                      : 'تشغيل البناء للمحدد (${_selectedRepos.length})'),
                ),
              ],
            ),
          ),

          // Tool 3: One-Tap Fork
          GlassCard(
            margin: const EdgeInsets.only(bottom: 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(Icons.call_split_rounded, color: theme.accentBright),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text(
                        '3. استنساخ مستودع عام إلى حسابك (Fork)',
                        style: TextStyle(
                            fontWeight: FontWeight.bold, fontSize: 15),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _forkUrlCtrl,
                  textDirection: TextDirection.ltr,
                  decoration: const InputDecoration(
                    labelText: 'رابط المستودع العام على GitHub',
                    hintText: 'https://github.com/user/repo',
                  ),
                ),
                const SizedBox(height: 10),
                ElevatedButton.icon(
                  onPressed: _forking ? null : _runFork,
                  icon: const Icon(Icons.fork_right_rounded),
                  label: Text(_forking ? 'جاري النسخ...' : 'نسخ لحسابي الآن'),
                ),
              ],
            ),
          ),

          // Tool 4: Local APK Inspector
          GlassCard(
            margin: const EdgeInsets.only(bottom: 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(Icons.troubleshoot_rounded, color: theme.accentBright),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text(
                        '4. محلل ملفات APK المحلية',
                        style: TextStyle(
                            fontWeight: FontWeight.bold, fontSize: 15),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: _inspectLocalApk,
                  icon: const Icon(Icons.android_rounded),
                  label: const Text('اختيار ملف APK من الهاتف للفحص'),
                ),
                if (_apkInfo != null) ...[
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colors.black26,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('الملف: ${_apkInfo!['name']}',
                            style: const TextStyle(fontWeight: FontWeight.bold)),
                        Text('الحجم: ${_apkInfo!['sizeMb']} MB',
                            style: const TextStyle(color: AppColors.textMuted)),
                        Text('عدد الملفات الداخلية: ${_apkInfo!['files']}',
                            style: const TextStyle(color: AppColors.textMuted)),
                        Text('ملفات DEX: ${_apkInfo!['dex']}',
                            style: const TextStyle(color: AppColors.textMuted)),
                        Text('المعماريات (ABI): ${_apkInfo!['abis']}',
                            style: const TextStyle(color: AppColors.textMuted)),
                        Text(
                          'محرك Flutter: ${_apkInfo!['flutter'] == true ? 'نعم ✓' : 'لا (Native/أخرى)'}',
                          style: TextStyle(color: theme.accentBright),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),

          // Tool 5: Privacy Policy Generator
          GlassCard(
            margin: const EdgeInsets.only(bottom: 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(Icons.policy_rounded, color: theme.accentBright),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text(
                        '5. مولّد سياسة الخصوصية لـ Google Play',
                        style: TextStyle(
                            fontWeight: FontWeight.bold, fontSize: 15),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _ppAppCtrl,
                  decoration: const InputDecoration(labelText: 'اسم التطبيق'),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _ppEmailCtrl,
                  textDirection: TextDirection.ltr,
                  decoration:
                      const InputDecoration(labelText: 'بريد الدعم الفني'),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: ElevatedButton.icon(
                        onPressed: _generatePrivacyPolicy,
                        icon: const Icon(Icons.auto_awesome_rounded, size: 18),
                        label: const Text('توليد HTML'),
                      ),
                    ),
                    if (_generatedPrivacy.isNotEmpty) ...[
                      const SizedBox(width: 8),
                      OutlinedButton.icon(
                        onPressed: () async {
                          await Clipboard.setData(
                              ClipboardData(text: _generatedPrivacy));
                          if (mounted) {
                            showForgeSnack(context, 'تم نسخ كود سياسة الخصوصية!');
                          }
                        },
                        icon: const Icon(Icons.copy_rounded, size: 17),
                        label: const Text('نسخ'),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
