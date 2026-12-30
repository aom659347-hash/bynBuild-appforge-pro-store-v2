import 'dart:convert';
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import '../services/github_service.dart';
import '../services/project_builder_service.dart';
import '../services/theme_controller.dart';
import '../widgets/glass_scaffold.dart';
import 'repo_detail_screen.dart';

class WebToApkScreen extends StatefulWidget {
  final GitHubService gh;
  final VoidCallback onRepoCreated;
  final VoidCallback onBuildDownloaded;

  const WebToApkScreen({
    super.key,
    required this.gh,
    required this.onRepoCreated,
    required this.onBuildDownloaded,
  });

  @override
  State<WebToApkScreen> createState() => _WebToApkScreenState();
}

class _WebToApkScreenState extends State<WebToApkScreen> {
  final _urlCtrl = TextEditingController(text: 'https://');
  final _appNameCtrl = TextEditingController();
  final _repoNameCtrl = TextEditingController();
  bool _fullscreen = false;
  bool _isPrivate = false;
  bool _enableZoom = false;
  bool _enableSplash = true;
  bool _pullToRefresh = true;
  bool _handleExternalLinks = true;
  String _splashColorHex = '0xFF10B981';
  Uint8List? _customIconBytes;
  String? _customIconName;
  bool _building = false;
  String _status = '';
  double _progress = 0.0;

  static const List<(String, Color, String)> _splashPalette = [
    ('زمردي', Color(0xFF10B981), '0xFF10B981'),
    ('أزرق ملكي', Color(0xFF3B82F6), '0xFF3B82F6'),
    ('بنفسجي', Color(0xFF8B5CF6), '0xFF8B5CF6'),
    ('ذهبي', Color(0xFFF59E0B), '0xFFF59E0B'),
    ('أحمر قرمزي', Color(0xFFEF4444), '0xFFEF4444'),
  ];

  @override
  void dispose() {
    _urlCtrl.dispose();
    _appNameCtrl.dispose();
    _repoNameCtrl.dispose();
    super.dispose();
  }

  String _slugify(String input) {
    final s = input
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
        .replaceAll(RegExp(r'^-+|-+$'), '');
    if (s.isEmpty) {
      return 'web-app-${DateTime.now().millisecondsSinceEpoch % 10000}';
    }
    return s;
  }

  Future<void> _pickCustomIcon() async {
    try {
      final file = await FilePicker.pickFile(type: FileType.image);
      if (file == null) return;
      final bytes = await file.readAsBytes();
      if (bytes.isEmpty) return;
      setState(() {
        _customIconBytes = bytes;
        _customIconName = file.name;
      });
    } catch (e) {
      if (mounted) showForgeSnack(context, 'تعذر اختيار الأيقونة: $e');
    }
  }

  Map<String, Uint8List> _generateWebViewProject({
    required String url,
    required String appName,
    required String pkgSlug,
    required bool fullscreen,
    required bool enableZoom,
    required bool enableSplash,
    required bool pullToRefresh,
    required bool handleExternalLinks,
    required String splashColorHex,
    Uint8List? iconBytes,
  }) {
    final safeAppName = appName.replaceAll("'", "").replaceAll('"', '');
    final safeUrl = url.replaceAll("'", "");
    var projName = pkgSlug.replaceAll('-', '_');
    if (projName.isEmpty || !RegExp(r'^[a-z]').hasMatch(projName)) {
      projName = 'app_$projName';
    }

    final pubspec = '''name: $projName
description: "$safeAppName - Built with AppForge Pro Web-to-APK Pro"
publish_to: 'none'
version: 1.0.0+1

environment:
  sdk: '>=3.10.0 <4.0.0'

dependencies:
  flutter:
    sdk: flutter
  webview_flutter: ^4.10.0
  url_launcher: ^6.3.1

dev_dependencies:
  flutter_test:
    sdk: flutter

flutter:
  uses-material-design: true
''';

    final mainDart = '''import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const WebSiteApp());
}

class WebSiteApp extends StatelessWidget {
  const WebSiteApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '$safeAppName',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark(useMaterial3: true),
      home: const WebHomeScreen(),
    );
  }
}

class WebHomeScreen extends StatefulWidget {
  const WebHomeScreen({super.key});

  @override
  State<WebHomeScreen> createState() => _WebHomeScreenState();
}

class _WebHomeScreenState extends State<WebHomeScreen> {
  static const String _targetUrl = '$safeUrl';
  late final WebViewController _controller;
  int _progress = 0;
  bool _hasError = false;
  bool _showSplash = $enableSplash;

  @override
  void initState() {
    super.initState();
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..enableZoom($enableZoom)
      ..setNavigationDelegate(
        NavigationDelegate(
          onProgress: (p) {
            if (mounted) {
              setState(() {
                _progress = p;
                if (p >= 85 && _showSplash) _showSplash = false;
              });
            }
          },
          onPageStarted: (_) {
            if (mounted) setState(() => _hasError = false);
          },
          onPageFinished: (_) {
            if (mounted && _showSplash) setState(() => _showSplash = false);
          },
          onNavigationRequest: (req) {
            final u = req.url;
            if ($handleExternalLinks &&
                (u.startsWith('tel:') ||
                    u.startsWith('mailto:') ||
                    u.startsWith('whatsapp:') ||
                    u.startsWith('tg:') ||
                    u.contains('wa.me/'))) {
              final uri = Uri.tryParse(u);
              if (uri != null) {
                launchUrl(uri, mode: LaunchMode.externalApplication);
              }
              return NavigationDecision.prevent;
            }
            return NavigationDecision.navigate;
          },
          onWebResourceError: (err) {
            if (err.isForMainFrame == true && mounted) {
              setState(() {
                _hasError = true;
                _showSplash = false;
              });
            }
          },
        ),
      )
      ..loadRequest(Uri.parse(_targetUrl));
  }

  Future<void> _reloadPage() async {
    setState(() => _hasError = false);
    await _controller.reload();
  }

  @override
  Widget build(BuildContext context) {
    final content = _hasError
        ? Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.wifi_off_rounded, size: 56),
                  const SizedBox(height: 12),
                  const Text(
                    'تعذر تحميل الموقع. تحقق من اتصالك بالإنترنت.',
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 16),
                  ElevatedButton.icon(
                    onPressed: () {
                      setState(() => _hasError = false);
                      _controller.loadRequest(Uri.parse(_targetUrl));
                    },
                    icon: const Icon(Icons.refresh_rounded),
                    label: const Text('إعادة المحاولة'),
                  ),
                ],
              ),
            ),
          )
        : WebViewWidget(controller: _controller);

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (await _controller.canGoBack()) {
          await _controller.goBack();
        } else if (context.mounted) {
          Navigator.of(context).maybePop();
        }
      },
      child: Scaffold(
        appBar: ${fullscreen ? 'null' : '''AppBar(
          title: const Text('$safeAppName'),
          actions: [
            IconButton(
              icon: const Icon(Icons.refresh_rounded),
              onPressed: _reloadPage,
            ),
          ],
        )'''},
        floatingActionButton: ${fullscreen && pullToRefresh ? '''FloatingActionButton.small(
          onPressed: _reloadPage,
          backgroundColor: const Color($splashColorHex),
          child: const Icon(Icons.refresh_rounded, color: Colors.black),
        )''' : 'null'},
        body: SafeArea(
          child: Stack(
            children: [
              Column(
                children: [
                  if (_progress > 0 && _progress < 100)
                    LinearProgressIndicator(
                      value: _progress / 100.0,
                      minHeight: 3,
                      color: const Color($splashColorHex),
                    ),
                  Expanded(child: content),
                ],
              ),
              if (_showSplash)
                AnimatedOpacity(
                  opacity: _showSplash ? 1.0 : 0.0,
                  duration: const Duration(milliseconds: 350),
                  child: Container(
                    color: const Color(0xFF06130F),
                    width: double.infinity,
                    height: double.infinity,
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Container(
                          width: 78,
                          height: 78,
                          decoration: BoxDecoration(
                            color: const Color($splashColorHex).withOpacity(0.18),
                            borderRadius: BorderRadius.circular(24),
                            border: Border.all(
                              color: const Color($splashColorHex),
                              width: 1.5,
                            ),
                          ),
                          child: const Icon(
                            Icons.language_rounded,
                            size: 40,
                            color: Color($splashColorHex),
                          ),
                        ),
                        const SizedBox(height: 18),
                        const Text(
                          '$safeAppName',
                          style: TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.bold,
                            color: Colors.white,
                          ),
                        ),
                        const SizedBox(height: 16),
                        const SizedBox(
                          width: 28,
                          height: 28,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.6,
                            color: Color($splashColorHex),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
''';

    final workflow = '''name: Build $safeAppName APK

on:
  push:
    branches: [ main, master ]
  workflow_dispatch:

permissions:
  contents: write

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

      - name: Generate Android project
        run: |
          flutter create --platforms=android --org com.appforge --project-name $projName .
          rm -rf test

      - name: Copy custom launcher icons
        run: |
          if [ -d "android_res" ]; then
            cp -rf android_res/* android/app/src/main/res/
          fi

      - name: Configure Manifest and SDK 36
        run: |
          python3 - << 'PYEOF'
          import os, re
          mpath = "android/app/src/main/AndroidManifest.xml"
          m = open(mpath, encoding="utf-8").read()
          if "android.permission.INTERNET" not in m:
              m = m.replace("<application", '    <uses-permission android:name="android.permission.INTERNET"/>\\n    <application', 1)
          m = re.sub(r'android:label="[^"]*"', 'android:label="$safeAppName"', m, count=1)
          if 'usesCleartextTraffic' not in m:
              m = m.replace("<application", '<application android:usesCleartextTraffic="true"', 1)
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

      - name: Upload APK Artifact
        uses: actions/upload-artifact@v4
        with:
          name: $pkgSlug-apk
          path: build/app/outputs/flutter-apk/app-release.apk
          retention-days: 14
''';

    final out = <String, Uint8List>{
      'pubspec.yaml': Uint8List.fromList(utf8.encode(pubspec)),
      'lib/main.dart': Uint8List.fromList(utf8.encode(mainDart)),
      '.github/workflows/build.yml': Uint8List.fromList(utf8.encode(workflow)),
    };

    if (iconBytes != null && iconBytes.isNotEmpty) {
      final iconFiles = ProjectBuilderService.generateAndroidIconSet(iconBytes);
      out.addAll(iconFiles);
    }

    return out;
  }

  Future<void> _generateAndBuild() async {
    var url = _urlCtrl.text.trim();
    final appName = _appNameCtrl.text.trim();
    if (url.isEmpty || url == 'https://' || !url.contains('.')) {
      showForgeSnack(context, 'أدخل رابط موقع صحيح (مثلاً https://example.com)');
      return;
    }
    if (!url.startsWith('http://') && !url.startsWith('https://')) {
      url = 'https://$url';
    }
    if (appName.isEmpty) {
      showForgeSnack(context, 'أدخل اسم التطبيق أولاً.');
      return;
    }

    final repoSlug = _repoNameCtrl.text.trim().isNotEmpty
        ? _slugify(_repoNameCtrl.text.trim())
        : _slugify(appName);

    setState(() {
      _building = true;
      _progress = 0.1;
      _status = 'جاري إنشاء مستودع $repoSlug على GitHub...';
    });

    try {
      final repo = await widget.gh.createRepo(
        name: repoSlug,
        description: 'Web-to-APK Pro for $url (AppForge Pro)',
        isPrivate: _isPrivate,
      );

      final files = _generateWebViewProject(
        url: url,
        appName: appName,
        pkgSlug: repoSlug,
        fullscreen: _fullscreen,
        enableZoom: _enableZoom,
        enableSplash: _enableSplash,
        pullToRefresh: _pullToRefresh,
        handleExternalLinks: _handleExternalLinks,
        splashColorHex: _splashColorHex,
        iconBytes: _customIconBytes,
      );

      await widget.gh.pushFilesAtomic(
        owner: repo.owner,
        repo: repo.name,
        branch: repo.defaultBranch,
        files: files,
        commitMessage: 'AppForge Pro: Web-to-APK Pro initial project',
        onProgress: (msg, p) {
          if (mounted) {
            setState(() {
              _status = msg;
              _progress = p;
            });
          }
        },
      );

      widget.onRepoCreated();
      if (!mounted) return;
      showForgeSnack(context, 'تم إنشاء المشروع وبدأ بناء الـ APK تلقائياً!');
      Navigator.pushReplacement(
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
      if (mounted) {
        setState(() {
          _building = false;
          _status = '';
        });
        showForgeSnack(context, 'تعذر الإنشاء: $e');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = AppThemeController.current;
    return ForgeScaffold(
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        title: const Text('تحويل موقع إلى APK Pro 🌐'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
        children: [
          GlassCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(Icons.language_rounded, color: theme.accentBright),
                    const SizedBox(width: 10),
                    const Expanded(
                      child: Text(
                        'حوّل أي موقع ويب إلى تطبيق أندرويد احترافي',
                        style: TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.bold,
                          color: AppColors.textPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                const Text(
                  'يدعم الأيقونة المخصصة، شاشة الترحيب، الروابط الخارجية (واتساب/هاتف)، ورفع الـ APK مباشرة إلى Artifacts.',
                  style: TextStyle(
                      color: AppColors.textMuted, fontSize: 12.5, height: 1.5),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: _urlCtrl,
                  textDirection: TextDirection.ltr,
                  keyboardType: TextInputType.url,
                  style: const TextStyle(color: AppColors.textPrimary),
                  decoration: const InputDecoration(
                    labelText: 'رابط الموقع (URL)',
                    hintText: 'https://example.com',
                    prefixIcon: Icon(Icons.link_rounded),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _appNameCtrl,
                  style: const TextStyle(color: AppColors.textPrimary),
                  decoration: const InputDecoration(
                    labelText: 'اسم التطبيق (يظهر على الهاتف)',
                    hintText: 'مثلاً: متجري أو مدونتي',
                    prefixIcon: Icon(Icons.badge_rounded),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _repoNameCtrl,
                  textDirection: TextDirection.ltr,
                  style: const TextStyle(color: AppColors.textPrimary),
                  decoration: const InputDecoration(
                    labelText: 'اسم المستودع على GitHub (اختياري)',
                    hintText: 'my-web-app',
                    prefixIcon: Icon(Icons.folder_special_rounded),
                  ),
                ),
                const SizedBox(height: 14),
                OutlinedButton.icon(
                  onPressed: _building ? null : _pickCustomIcon,
                  icon: Icon(
                    _customIconBytes != null
                        ? Icons.check_circle_rounded
                        : Icons.image_rounded,
                    color: theme.accentBright,
                  ),
                  label: Text(
                    _customIconBytes != null
                        ? 'تم اختيار الأيقونة: ${_customIconName ?? "صورة"}'
                        : 'اختيار أيقونة مخصصة للتطبيق (اختياري)',
                  ),
                ),
                const SizedBox(height: 12),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _enableSplash,
                  onChanged: _building
                      ? null
                      : (v) => setState(() => _enableSplash = v),
                  title: const Text('شاشة ترحيب أنيقة (Splash Screen)',
                      style: TextStyle(fontSize: 13.5)),
                ),
                if (_enableSplash) ...[
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: _splashPalette.map((item) {
                      final selected = _splashColorHex == item.$3;
                      return ChoiceChip(
                        avatar: CircleAvatar(backgroundColor: item.$2, radius: 7),
                        label: Text(item.$1, style: const TextStyle(fontSize: 12)),
                        selected: selected,
                        onSelected: _building
                            ? null
                            : (_) => setState(() => _splashColorHex = item.$3),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 6),
                ],
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _fullscreen,
                  onChanged: _building
                      ? null
                      : (v) => setState(() => _fullscreen = v),
                  title: const Text('وضع الشاشة الكاملة (بدون شريط علوي)',
                      style: TextStyle(fontSize: 13.5)),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _pullToRefresh,
                  onChanged: _building
                      ? null
                      : (v) => setState(() => _pullToRefresh = v),
                  title: const Text('زر تحديث سريع للموقع',
                      style: TextStyle(fontSize: 13.5)),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _handleExternalLinks,
                  onChanged: _building
                      ? null
                      : (v) => setState(() => _handleExternalLinks = v),
                  title: const Text('فتح روابط واتساب والاتصال خارجياً',
                      style: TextStyle(fontSize: 13.5)),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _enableZoom,
                  onChanged: _building
                      ? null
                      : (v) => setState(() => _enableZoom = v),
                  title: const Text('السماح بالتكبير والتصغير (Zoom)',
                      style: TextStyle(fontSize: 13.5)),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _isPrivate,
                  onChanged: _building
                      ? null
                      : (v) => setState(() => _isPrivate = v),
                  title: const Text('مستودع خاص (Private)',
                      style: TextStyle(fontSize: 13.5)),
                ),
                if (_building) ...[
                  const SizedBox(height: 12),
                  Text(_status,
                      style:
                          const TextStyle(color: AppColors.cyan, fontSize: 12.5)),
                  const SizedBox(height: 8),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: LinearProgressIndicator(
                      value: _progress,
                      minHeight: 7,
                      color: theme.accentBright,
                      backgroundColor: Colors.white12,
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                ElevatedButton.icon(
                  onPressed: _building ? null : _generateAndBuild,
                  icon: _building
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                              strokeWidth: 2, color: Colors.white),
                        )
                      : const Icon(Icons.rocket_launch_rounded),
                  label: Text(_building
                      ? 'جاري التوليد والرفع...'
                      : 'توليد وبناء الـ APK الآن'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: theme.accent,
                    foregroundColor: theme.onAccent,
                    padding: const EdgeInsets.symmetric(vertical: 15),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
