import 'dart:convert';
import 'dart:typed_data';
import '../models/github_models.dart';

class TemplateGenerator {
  static Map<String, Uint8List> generate({
    required ProjectSourceMode template,
    required String appName,
    String webUrl = 'https://google.com',
    String storeWhatsapp = 'https://wa.me/aryosi_.404?s=t',
    String rssUrl = 'https://www.aljazeera.net/aljazeerarss/a7c186be-1baa-4bd4-9d80-a84db769f779/73d0e1b4-532f-45ef-b135-bfdff8b8cab9',
    String bioLink = 'https://wa.me/aryosi_.404?s=t',
  }) {
    final safeName = appName.trim().isEmpty ? 'تطبيقي' : appName.trim();
    switch (template) {
      case ProjectSourceMode.templateWebView:
        return _webViewTemplate(
            safeName, webUrl.trim().isEmpty ? 'https://google.com' : webUrl.trim());
      case ProjectSourceMode.templateAdhkar:
        return _adhkarTemplate(safeName);
      case ProjectSourceMode.templateStore:
        return _storeTemplate(safeName, storeWhatsapp.trim());
      case ProjectSourceMode.templateTasks:
        return _tasksTemplate(safeName);
      case ProjectSourceMode.templateNews:
        return _newsTemplate(safeName, rssUrl.trim());
      case ProjectSourceMode.templateLinks:
        return _linksTemplate(safeName, bioLink.trim());
      case ProjectSourceMode.templateGame:
        return _snakeGameTemplate(safeName);
      case ProjectSourceMode.templateRadio:
        return _radioTemplate(safeName, webUrl.trim());
      case ProjectSourceMode.zipUpload:
      case ProjectSourceMode.aiGenerator:
      case ProjectSourceMode.githubUrl:
        return {};
    }
  }

  static Map<String, Uint8List> _encodeMap(Map<String, String> src) {
    return src.map((k, v) => MapEntry(k, Uint8List.fromList(utf8.encode(v))));
  }

  static Map<String, Uint8List> _webViewTemplate(String appName, String url) {
    final cleanUrl = url.startsWith('http') ? url : 'https://$url';
    return _encodeMap({
      'pubspec.yaml': '''name: webview_app
description: "$appName"
publish_to: 'none'
version: 1.0.0+1

environment:
  sdk: '>=3.4.0 <4.0.0'

dependencies:
  flutter:
    sdk: flutter
  webview_flutter: ^4.10.0

flutter:
  uses-material-design: true
''',
      'lib/main.dart': '''import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const MyWebApp());
}

class MyWebApp extends StatelessWidget {
  const MyWebApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '$appName',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark(useMaterial3: true),
      home: const WebShellPage(),
    );
  }
}

class WebShellPage extends StatefulWidget {
  const WebShellPage({super.key});

  @override
  State<WebShellPage> createState() => _WebShellPageState();
}

class _WebShellPageState extends State<WebShellPage> {
  late final WebViewController _ctrl;
  int _progress = 0;
  bool _hasError = false;

  @override
  void initState() {
    super.initState();
    _ctrl = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(
        NavigationDelegate(
          onProgress: (p) => setState(() => _progress = p),
          onPageStarted: (_) => setState(() => _hasError = false),
          onWebResourceError: (_) => setState(() => _hasError = true),
        ),
      )
      ..loadRequest(Uri.parse('$cleanUrl'));
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (!didPop && await _ctrl.canGoBack()) {
          await _ctrl.goBack();
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text('$appName'),
          actions: [
            IconButton(
              icon: const Icon(Icons.refresh_rounded),
              onPressed: () => _ctrl.reload(),
            ),
          ],
        ),
        body: Column(
          children: [
            if (_progress > 0 && _progress < 100)
              LinearProgressIndicator(value: _progress / 100),
            Expanded(
              child: _hasError
                  ? Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.wifi_off_rounded, size: 54),
                          const SizedBox(height: 12),
                          const Text('تعذر الاتصال بالموقع'),
                          const SizedBox(height: 12),
                          ElevatedButton(
                            onPressed: () => _ctrl.reload(),
                            child: const Text('إعادة المحاولة'),
                          ),
                        ],
                      ),
                    )
                  : WebViewWidget(controller: _ctrl),
            ),
          ],
        ),
      ),
    );
  }
}
''',
    });
  }

  static Map<String, Uint8List> _adhkarTemplate(String appName) {
    return _encodeMap({
      'pubspec.yaml': '''name: adhkar_app
description: "$appName"
publish_to: 'none'
version: 1.0.0+1

environment:
  sdk: '>=3.4.0 <4.0.0'

dependencies:
  flutter:
    sdk: flutter
  google_fonts: ^6.2.1

flutter:
  uses-material-design: true
''',
      'lib/main.dart': '''import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

void main() => runApp(const AdhkarApp());

class AdhkarApp extends StatelessWidget {
  const AdhkarApp({super.key});

  @override
  Widget build(BuildContext context) {
    final base = ThemeData.dark(useMaterial3: true);
    return MaterialApp(
      title: '$appName',
      debugShowCheckedModeBanner: false,
      theme: base.copyWith(
        textTheme: GoogleFonts.cairoTextTheme(base.textTheme),
      ),
      builder: (ctx, child) => Directionality(
        textDirection: TextDirection.rtl,
        child: child ?? const SizedBox.shrink(),
      ),
      home: const AdhkarHome(),
    );
  }
}

class AdhkarHome extends StatefulWidget {
  const AdhkarHome({super.key});

  @override
  State<AdhkarHome> createState() => _AdhkarHomeState();
}

class _AdhkarHomeState extends State<AdhkarHome> {
  int _count = 0;
  int _phraseIdx = 0;
  final _phrases = const [
    'سبحان الله وبحمده',
    'الحمد لله رب العالمين',
    'لا إله إلا الله وحده لا شريك له',
    'الله أكبر كبيراً',
    'أستغفر الله العظيم وأتوب إليه',
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF06151C),
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        title: const Text('$appName'),
      ),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.center,
                children: List.generate(_phrases.length, (i) {
                  return ChoiceChip(
                    label: Text(_phrases[i]),
                    selected: _phraseIdx == i,
                    onSelected: (_) => setState(() {
                      _phraseIdx = i;
                      _count = 0;
                    }),
                  );
                }),
              ),
              const SizedBox(height: 36),
              GestureDetector(
                onTap: () => setState(() => _count++),
                child: Container(
                  width: 190,
                  height: 190,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: const LinearGradient(
                      colors: [Color(0xFF10B981), Color(0xFF047857)],
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: const Color(0xFF10B981).withOpacity(0.35),
                        blurRadius: 24,
                      ),
                    ],
                  ),
                  child: Center(
                    child: Text(
                      '\$_count',
                      style: const TextStyle(
                        fontSize: 48,
                        fontWeight: FontWeight.bold,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 24),
              TextButton.icon(
                onPressed: () => setState(() => _count = 0),
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('تصفير العداد'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
''',
    });
  }

  static Map<String, Uint8List> _storeTemplate(String appName, String waLink) {
    final cleanWa = waLink.isEmpty ? 'https://wa.me/' : waLink;
    return _encodeMap({
      'pubspec.yaml': '''name: whatsapp_store_app
description: "$appName"
publish_to: 'none'
version: 1.0.0+1

environment:
  sdk: '>=3.4.0 <4.0.0'

dependencies:
  flutter:
    sdk: flutter
  google_fonts: ^6.2.1
  url_launcher: ^6.3.1

flutter:
  uses-material-design: true
''',
      'lib/main.dart': '''import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:url_launcher/url_launcher.dart';

void main() => runApp(const StoreApp());

class StoreApp extends StatelessWidget {
  const StoreApp({super.key});

  @override
  Widget build(BuildContext context) {
    final base = ThemeData.dark(useMaterial3: true);
    return MaterialApp(
      title: '$appName',
      debugShowCheckedModeBanner: false,
      theme: base.copyWith(
        textTheme: GoogleFonts.cairoTextTheme(base.textTheme),
      ),
      builder: (ctx, child) => Directionality(
        textDirection: TextDirection.rtl,
        child: child ?? const SizedBox.shrink(),
      ),
      home: const StoreHome(),
    );
  }
}

class StoreHome extends StatelessWidget {
  const StoreHome({super.key});

  static const _items = [
    {'title': 'منتج مميز 1', 'price': '199 د.م', 'desc': 'جودة عالية وتوصيل سريع'},
    {'title': 'منتج مميز 2', 'price': '299 د.م', 'desc': 'تصميم عصري وضمان شامل'},
    {'title': 'منتج مميز 3', 'price': '149 د.م', 'desc': 'عرض خاص لفترة محدودة'},
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0B1324),
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        title: const Text('$appName'),
      ),
      body: ListView.builder(
        padding: const EdgeInsets.all(16),
        itemCount: _items.length,
        itemBuilder: (_, i) {
          final item = _items[i];
          return Card(
            color: const Color(0xFF162238),
            margin: const EdgeInsets.only(bottom: 12),
            child: ListTile(
              title: Text(item['title']!,
                  style: const TextStyle(fontWeight: FontWeight.bold)),
              subtitle: Text(item['desc']!),
              trailing: ElevatedButton(
                onPressed: () => launchUrl(
                  Uri.parse('$cleanWa'),
                  mode: LaunchMode.externalApplication,
                ),
                child: Text(item['price']!),
              ),
            ),
          );
        },
      ),
    );
  }
}
''',
    });
  }

  static Map<String, Uint8List> _tasksTemplate(String appName) {
    return _encodeMap({
      'pubspec.yaml': '''name: tasks_notes_app
description: "$appName"
publish_to: 'none'
version: 1.0.0+1

environment:
  sdk: '>=3.4.0 <4.0.0'

dependencies:
  flutter:
    sdk: flutter
  google_fonts: ^6.2.1
  shared_preferences: ^2.3.2

flutter:
  uses-material-design: true
''',
      'lib/main.dart': '''import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() => runApp(const TasksApp());

class TasksApp extends StatelessWidget {
  const TasksApp({super.key});

  @override
  Widget build(BuildContext context) {
    final base = ThemeData.dark(useMaterial3: true);
    return MaterialApp(
      title: '$appName',
      debugShowCheckedModeBanner: false,
      theme: base.copyWith(
        textTheme: GoogleFonts.cairoTextTheme(base.textTheme),
      ),
      builder: (ctx, child) => Directionality(
        textDirection: TextDirection.rtl,
        child: child ?? const SizedBox.shrink(),
      ),
      home: const TasksHome(),
    );
  }
}

class TasksHome extends StatefulWidget {
  const TasksHome({super.key});

  @override
  State<TasksHome> createState() => _TasksHomeState();
}

class _TasksHomeState extends State<TasksHome> {
  final _ctrl = TextEditingController();
  List<Map<String, dynamic>> _tasks = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('tasks_list');
    if (raw != null) {
      final list = jsonDecode(raw) as List<dynamic>;
      setState(() {
        _tasks = list.map((e) => Map<String, dynamic>.from(e as Map)).toList();
      });
    }
  }

  Future<void> _save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('tasks_list', jsonEncode(_tasks));
  }

  void _addTask() {
    final txt = _ctrl.text.trim();
    if (txt.isEmpty) return;
    setState(() {
      _tasks.insert(0, {'title': txt, 'done': false});
      _ctrl.clear();
    });
    _save();
  }

  @override
  Widget build(BuildContext context) {
    final doneCount = _tasks.where((t) => t['done'] == true).length;
    return Scaffold(
      backgroundColor: const Color(0xFF0A1120),
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        title: Text('$appName (\$doneCount/\${_tasks.length})'),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _ctrl,
                    onSubmitted: (_) => _addTask(),
                    decoration: InputDecoration(
                      hintText: 'أضف مهمة أو ملاحظة جديدة...',
                      filled: true,
                      fillColor: const Color(0xFF162238),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                ElevatedButton(
                  onPressed: _addTask,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF10B981),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(
                        vertical: 16, horizontal: 18),
                  ),
                  child: const Icon(Icons.add_rounded),
                ),
              ],
            ),
          ),
          Expanded(
            child: _tasks.isEmpty
                ? const Center(
                    child: Text('لا توجد مهام بعد — أضف أول مهمة لك!'),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    itemCount: _tasks.length,
                    itemBuilder: (_, i) {
                      final t = _tasks[i];
                      final isDone = t['done'] == true;
                      return Card(
                        color: const Color(0xFF162238),
                        margin: const EdgeInsets.only(bottom: 10),
                        child: ListTile(
                          leading: Checkbox(
                            value: isDone,
                            onChanged: (v) {
                              setState(() => t['done'] = v ?? false);
                              _save();
                            },
                          ),
                          title: Text(
                            t['title'].toString(),
                            style: TextStyle(
                              decoration: isDone
                                  ? TextDecoration.lineThrough
                                  : null,
                              color: isDone ? Colors.white54 : Colors.white,
                            ),
                          ),
                          trailing: IconButton(
                            icon: const Icon(Icons.delete_outline,
                                color: Colors.redAccent),
                            onPressed: () {
                              setState(() => _tasks.removeAt(i));
                              _save();
                            },
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
''',
    });
  }

  static Map<String, Uint8List> _newsTemplate(String appName, String rssUrl) {
    final cleanRss = rssUrl.isEmpty
        ? 'https://www.aljazeera.net/aljazeerarss/a7c186be-1baa-4bd4-9d80-a84db769f779/73d0e1b4-532f-45ef-b135-bfdff8b8cab9'
        : rssUrl;
    return _encodeMap({
      'pubspec.yaml': '''name: rss_news_app
description: "$appName"
publish_to: 'none'
version: 1.0.0+1

environment:
  sdk: '>=3.4.0 <4.0.0'

dependencies:
  flutter:
    sdk: flutter
  google_fonts: ^6.2.1
  http: ^1.2.2
  url_launcher: ^6.3.1

flutter:
  uses-material-design: true
''',
      'lib/main.dart': '''import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

void main() => runApp(const NewsApp());

class NewsApp extends StatelessWidget {
  const NewsApp({super.key});

  @override
  Widget build(BuildContext context) {
    final base = ThemeData.dark(useMaterial3: true);
    return MaterialApp(
      title: '$appName',
      debugShowCheckedModeBanner: false,
      theme: base.copyWith(
        textTheme: GoogleFonts.cairoTextTheme(base.textTheme),
      ),
      builder: (ctx, child) => Directionality(
        textDirection: TextDirection.rtl,
        child: child ?? const SizedBox.shrink(),
      ),
      home: const NewsHome(),
    );
  }
}

class NewsHome extends StatefulWidget {
  const NewsHome({super.key});

  @override
  State<NewsHome> createState() => _NewsHomeState();
}

class _NewsHomeState extends State<NewsHome> {
  List<Map<String, String>> _articles = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _fetchFeed();
  }

  String _cleanTag(String raw) {
    return raw
        .replaceAll(RegExp(r'<!\\[CDATA\\[|\\]\\]>'), '')
        .replaceAll(RegExp(r'<[^>]*>'), '')
        .trim();
  }

  Future<void> _fetchFeed() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await http
          .get(Uri.parse('$cleanRss'))
          .timeout(const Duration(seconds: 20));
      final body = utf8.decode(res.bodyBytes, allowMalformed: true);
      final items = RegExp(r'<item>(.*?)</item>', dotAll: true).allMatches(body);
      final parsed = <Map<String, String>>[];
      for (final m in items) {
        final block = m.group(1) ?? '';
        final title = RegExp(r'<title>(.*?)</title>', dotAll: true)
                .firstMatch(block)
                ?.group(1) ??
            '';
        final link = RegExp(r'<link>(.*?)</link>', dotAll: true)
                .firstMatch(block)
                ?.group(1) ??
            '';
        final date = RegExp(r'<pubDate>(.*?)</pubDate>', dotAll: true)
                .firstMatch(block)
                ?.group(1) ??
            '';
        if (title.isNotEmpty) {
          parsed.add({
            'title': _cleanTag(title),
            'link': _cleanTag(link),
            'date': _cleanTag(date),
          });
        }
      }
      setState(() {
        _articles = parsed;
        _loading = false;
      });
    } catch (e) {
      setState(() {
        _error = 'تعذر تحميل الأخبار. تأكد من الاتصال بالإنترنت.';
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF091221),
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        title: const Text('$appName'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh_rounded),
            onPressed: _fetchFeed,
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(child: Text(_error!))
              : RefreshIndicator(
                  onRefresh: _fetchFeed,
                  child: ListView.builder(
                    padding: const EdgeInsets.all(14),
                    itemCount: _articles.length,
                    itemBuilder: (_, i) {
                      final a = _articles[i];
                      return Card(
                        color: const Color(0xFF152238),
                        margin: const EdgeInsets.only(bottom: 12),
                        child: ListTile(
                          title: Text(
                            a['title'] ?? '',
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                          subtitle: Text(
                            a['date'] ?? '',
                            style: const TextStyle(
                                color: Colors.white54, fontSize: 12),
                          ),
                          trailing: const Icon(Icons.open_in_new_rounded),
                          onTap: () {
                            final u = a['link'] ?? '';
                            if (u.startsWith('http')) {
                              launchUrl(Uri.parse(u),
                                  mode: LaunchMode.externalApplication);
                            }
                          },
                        ),
                      );
                    },
                  ),
                ),
    );
  }
}
''',
    });
  }

  static Map<String, Uint8List> _linksTemplate(String appName, String mainLink) {
    final cleanLink = mainLink.isEmpty ? 'https://wa.me/' : mainLink;
    return _encodeMap({
      'pubspec.yaml': '''name: bio_links_app
description: "$appName"
publish_to: 'none'
version: 1.0.0+1

environment:
  sdk: '>=3.4.0 <4.0.0'

dependencies:
  flutter:
    sdk: flutter
  google_fonts: ^6.2.1
  url_launcher: ^6.3.1

flutter:
  uses-material-design: true
''',
      'lib/main.dart': '''import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:url_launcher/url_launcher.dart';

void main() => runApp(const BioLinksApp());

class BioLinksApp extends StatelessWidget {
  const BioLinksApp({super.key});

  @override
  Widget build(BuildContext context) {
    final base = ThemeData.dark(useMaterial3: true);
    return MaterialApp(
      title: '$appName',
      debugShowCheckedModeBanner: false,
      theme: base.copyWith(
        textTheme: GoogleFonts.cairoTextTheme(base.textTheme),
      ),
      builder: (ctx, child) => Directionality(
        textDirection: TextDirection.rtl,
        child: child ?? const SizedBox.shrink(),
      ),
      home: const BioHome(),
    );
  }
}

class BioHome extends StatelessWidget {
  const BioHome({super.key});

  static const _links = [
    {'title': 'تواصل معي مباشرة', 'icon': 'chat', 'url': '$cleanLink'},
    {'title': 'الموقع الرسمي', 'icon': 'web', 'url': 'https://github.com'},
    {'title': 'قناتي على يوتيوب', 'icon': 'play', 'url': 'https://youtube.com'},
  ];

  IconData _iconFor(String key) {
    if (key == 'chat') return Icons.chat_rounded;
    if (key == 'play') return Icons.play_circle_fill_rounded;
    return Icons.language_rounded;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF07101E),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            const SizedBox(height: 24),
            const CircleAvatar(
              radius: 46,
              backgroundColor: Color(0xFF10B981),
              child: Icon(Icons.person_rounded, size: 48, color: Colors.white),
            ),
            const SizedBox(height: 16),
            const Text(
              '$appName',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 6),
            const Text(
              'مرحباً بك! هنا تجد جميع روابطي الرسمية ومشاريعي.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.white70),
            ),
            const SizedBox(height: 28),
            ..._links.map((item) => Container(
                  margin: const EdgeInsets.only(bottom: 12),
                  child: ElevatedButton.icon(
                    onPressed: () => launchUrl(
                      Uri.parse(item['url']!),
                      mode: LaunchMode.externalApplication,
                    ),
                    icon: Icon(_iconFor(item['icon']!)),
                    label: Text(
                      item['title']!,
                      style: const TextStyle(fontSize: 15),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF162238),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                  ),
                )),
          ],
        ),
      ),
    );
  }
}
''',
    });
  }

  static Map<String, Uint8List> _snakeGameTemplate(String appName) {
    return _encodeMap({
      'pubspec.yaml': '''name: snake_arcade_app
description: "$appName"
publish_to: 'none'
version: 1.0.0+1

environment:
  sdk: '>=3.4.0 <4.0.0'

dependencies:
  flutter:
    sdk: flutter
  google_fonts: ^6.2.1
  shared_preferences: ^2.3.2

flutter:
  uses-material-design: true
''',
      'lib/main.dart': '''import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() => runApp(const SnakeApp());

class SnakeApp extends StatelessWidget {
  const SnakeApp({super.key});

  @override
  Widget build(BuildContext context) {
    final base = ThemeData.dark(useMaterial3: true);
    return MaterialApp(
      title: '$appName',
      debugShowCheckedModeBanner: false,
      theme: base.copyWith(
        textTheme: GoogleFonts.cairoTextTheme(base.textTheme),
      ),
      builder: (ctx, child) => Directionality(
        textDirection: TextDirection.rtl,
        child: child ?? const SizedBox.shrink(),
      ),
      home: const SnakeGamePage(),
    );
  }
}

class SnakeGamePage extends StatefulWidget {
  const SnakeGamePage({super.key});

  @override
  State<SnakeGamePage> createState() => _SnakeGamePageState();
}

class _SnakeGamePageState extends State<SnakeGamePage> {
  static const int _rows = 20;
  static const int _cols = 20;
  final _rng = Random();
  Timer? _timer;
  List<int> _snake = [45, 65, 85];
  int _food = 125;
  String _dir = 'down';
  bool _running = false;
  bool _gameOver = false;
  int _score = 0;
  int _best = 0;

  @override
  void initState() {
    super.initState();
    _loadBest();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _loadBest() async {
    final prefs = await SharedPreferences.getInstance();
    if (mounted) setState(() => _best = prefs.getInt('snake_best') ?? 0);
  }

  Future<void> _saveBest(int val) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('snake_best', val);
  }

  void _startGame() {
    _timer?.cancel();
    setState(() {
      _snake = [45, 65, 85];
      _dir = 'down';
      _score = 0;
      _gameOver = false;
      _running = true;
      _spawnFood();
    });
    _timer = Timer.periodic(const Duration(milliseconds: 175), (_) => _tick());
  }

  void _togglePause() {
    if (_gameOver) return;
    if (_running) {
      _timer?.cancel();
      setState(() => _running = false);
    } else {
      setState(() => _running = true);
      _timer = Timer.periodic(const Duration(milliseconds: 175), (_) => _tick());
    }
  }

  void _spawnFood() {
    int next = _rng.nextInt(_rows * _cols);
    while (_snake.contains(next)) {
      next = _rng.nextInt(_rows * _cols);
    }
    _food = next;
  }

  void _setDir(String d) {
    if ((_dir == 'up' && d == 'down') ||
        (_dir == 'down' && d == 'up') ||
        (_dir == 'left' && d == 'right') ||
        (_dir == 'right' && d == 'left')) {
      return;
    }
    _dir = d;
  }

  void _tick() {
    final head = _snake.last;
    int next;
    if (_dir == 'down') {
      next = (head + _cols) % (_rows * _cols);
    } else if (_dir == 'up') {
      next = head - _cols < 0 ? head + (_rows - 1) * _cols : head - _cols;
    } else if (_dir == 'right') {
      next = (head + 1) % _cols == 0 ? head + 1 - _cols : head + 1;
    } else {
      next = head % _cols == 0 ? head + _cols - 1 : head - 1;
    }

    if (_snake.contains(next)) {
      _timer?.cancel();
      setState(() {
        _running = false;
        _gameOver = true;
      });
      return;
    }

    setState(() {
      _snake.add(next);
      if (next == _food) {
        _score += 10;
        if (_score > _best) {
          _best = _score;
          _saveBest(_best);
        }
        _spawnFood();
      } else {
        _snake.removeAt(0);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF07101E),
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        title: const Text('$appName'),
        actions: [
          IconButton(
            icon: Icon(_running ? Icons.pause_rounded : Icons.play_arrow_rounded),
            onPressed: _running || _score > 0 ? _togglePause : _startGame,
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('النقاط: \$_score',
                    style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF34D399))),
                Text('أعلى نتيجة: \$_best',
                    style: const TextStyle(fontSize: 16, color: Colors.amber)),
              ],
            ),
          ),
          Expanded(
            child: Center(
              child: AspectRatio(
                aspectRatio: 1,
                child: GestureDetector(
                  onVerticalDragUpdate: (d) {
                    if (d.delta.dy > 0) _setDir('down');
                    if (d.delta.dy < 0) _setDir('up');
                  },
                  onHorizontalDragUpdate: (d) {
                    if (d.delta.dx > 0) _setDir('right');
                    if (d.delta.dx < 0) _setDir('left');
                  },
                  child: Container(
                    margin: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: const Color(0xFF0E1B31),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: Colors.white24),
                    ),
                    child: GridView.builder(
                      physics: const NeverScrollableScrollPhysics(),
                      itemCount: _rows * _cols,
                      gridDelegate:
                          const SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: _cols,
                      ),
                      itemBuilder: (_, idx) {
                        Color c = Colors.transparent;
                        if (idx == _snake.last) {
                          c = const Color(0xFF34D399);
                        } else if (_snake.contains(idx)) {
                          c = const Color(0xFF10B981);
                        } else if (idx == _food) {
                          c = Colors.redAccent;
                        }
                        return Container(
                          margin: const EdgeInsets.all(1),
                          decoration: BoxDecoration(
                            color: c,
                            borderRadius: BorderRadius.circular(4),
                          ),
                        );
                      },
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (!_running)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: ElevatedButton.icon(
                onPressed: _startGame,
                icon: const Icon(Icons.play_arrow_rounded),
                label: Text(_gameOver ? 'انتهت اللعبة — العب مجدداً' : 'ابدأ اللعب'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF10B981),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 12),
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.only(bottom: 20),
            child: Column(
              children: [
                IconButton.filled(
                  onPressed: () => _setDir('up'),
                  icon: const Icon(Icons.keyboard_arrow_up_rounded),
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    IconButton.filled(
                      onPressed: () => _setDir('right'),
                      icon: const Icon(Icons.keyboard_arrow_right_rounded),
                    ),
                    const SizedBox(width: 44),
                    IconButton.filled(
                      onPressed: () => _setDir('left'),
                      icon: const Icon(Icons.keyboard_arrow_left_rounded),
                    ),
                  ],
                ),
                IconButton.filled(
                  onPressed: () => _setDir('down'),
                  icon: const Icon(Icons.keyboard_arrow_down_rounded),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
''',
    });
  }

  static Map<String, Uint8List> _radioTemplate(String appName, String customStreamUrl) {
    final safeName = appName.replaceAll("'", "");
    final defaultUrl = customStreamUrl.startsWith('http')
        ? customStreamUrl.replaceAll("'", "")
        : 'https://stream.radiojar.com/8s5u5tpdtwzuv';
    return _encodeMap({
      'pubspec.yaml': '''name: radio_stream_app
description: "$safeName - Radio & Live Stream"
publish_to: 'none'
version: 1.0.0+1

environment:
  sdk: '>=3.4.0 <4.0.0'

dependencies:
  flutter:
    sdk: flutter
  webview_flutter: ^4.10.0

flutter:
  uses-material-design: true
''',
      'lib/main.dart': '''import 'dart:async';
import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const RadioLiveApp());
}

class RadioLiveApp extends StatelessWidget {
  const RadioLiveApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '$safeName',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark(useMaterial3: true).copyWith(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF10B981),
          brightness: Brightness.dark,
        ),
      ),
      home: const Directionality(
        textDirection: TextDirection.rtl,
        child: RadioHomePage(),
      ),
    );
  }
}

class _RadioStation {
  final String name;
  final String category;
  final String url;
  const _RadioStation(this.name, this.category, this.url);
}

class RadioHomePage extends StatefulWidget {
  const RadioHomePage({super.key});

  @override
  State<RadioHomePage> createState() => _RadioHomePageState();
}

class _RadioHomePageState extends State<RadioHomePage> {
  final List<_RadioStation> _stations = const [
    _RadioStation('البث الرئيسي المباشر', 'بث مباشر', '$defaultUrl'),
    _RadioStation('إذاعة القرآن الكريم', 'ديني', 'https://stream.radiojar.com/8s5u5tpdtwzuv'),
    _RadioStation('أخبار العالم المباشرة', 'إخباري', 'https://live-hls-web-aja.getaj.net/AJA/index.m3u8'),
  ];

  late WebViewController _playerCtrl;
  int _activeIndex = 0;
  bool _isPlaying = false;
  int _sleepMinutesLeft = 0;
  Timer? _sleepTimer;
  final Set<int> _favorites = {0};

  @override
  void initState() {
    super.initState();
    _playerCtrl = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted);
  }

  @override
  void dispose() {
    _sleepTimer?.cancel();
    super.dispose();
  }

  void _playStation(int index) {
    final st = _stations[index];
    final html = '<!DOCTYPE html><html><body style="background:#000;margin:0;">'
        '<audio id="a" autoplay playsinline src="\${st.url}"></audio>'
        '<script>document.getElementById("a").play().catch(()=>{});</script>'
        '</body></html>';
    _playerCtrl.loadHtmlString(html);
    setState(() {
      _activeIndex = index;
      _isPlaying = true;
    });
  }

  void _stopPlayback() {
    _playerCtrl.loadHtmlString('<html><body></body></html>');
    setState(() => _isPlaying = false);
  }

  void _setSleepTimer(int mins) {
    _sleepTimer?.cancel();
    if (mins <= 0) {
      setState(() => _sleepMinutesLeft = 0);
      return;
    }
    setState(() => _sleepMinutesLeft = mins);
    _sleepTimer = Timer.periodic(const Duration(minutes: 1), (t) {
      if (!mounted) {
        t.cancel();
        return;
      }
      if (_sleepMinutesLeft <= 1) {
        t.cancel();
        _stopPlayback();
        setState(() => _sleepMinutesLeft = 0);
      } else {
        setState(() => _sleepMinutesLeft--);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final current = _stations[_activeIndex];
    return Scaffold(
      backgroundColor: const Color(0xFF06130F),
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        title: const Text('$safeName 📻'),
        actions: [
          PopupMenuButton<int>(
            tooltip: 'مؤقت النوم',
            icon: const Icon(Icons.bedtime_rounded),
            onSelected: _setSleepTimer,
            itemBuilder: (_) => const [
              PopupMenuItem(value: 0, child: Text('إلغاء مؤقت النوم')),
              PopupMenuItem(value: 15, child: Text('إيقاف بعد 15 دقيقة')),
              PopupMenuItem(value: 30, child: Text('إيقاف بعد 30 دقيقة')),
              PopupMenuItem(value: 60, child: Text('إيقاف بعد 60 دقيقة')),
            ],
          ),
        ],
      ),
      body: Column(
        children: [
          SizedBox(height: 1, width: 1, child: WebViewWidget(controller: _playerCtrl)),
          Container(
            margin: const EdgeInsets.all(16),
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFF0D2E23), Color(0xFF071A14)],
              ),
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: const Color(0xFF10B981).withOpacity(0.4)),
            ),
            child: Column(
              children: [
                Icon(
                  _isPlaying ? Icons.graphic_eq_rounded : Icons.radio_rounded,
                  size: 56,
                  color: const Color(0xFF34D399),
                ),
                const SizedBox(height: 12),
                Text(
                  current.name,
                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 4),
                Text(
                  _isPlaying ? 'جاري البث المباشر الآن...' : 'متوقف — اضغط للتشغيل',
                  style: const TextStyle(color: Colors.white60, fontSize: 13),
                ),
                if (_sleepMinutesLeft > 0) ...[
                  const SizedBox(height: 6),
                  Text(
                    'مؤقت النوم: متبقي \$_sleepMinutesLeft دقيقة',
                    style: const TextStyle(color: Colors.amber, fontSize: 12),
                  ),
                ],
                const SizedBox(height: 16),
                ElevatedButton.icon(
                  onPressed: () => _isPlaying ? _stopPlayback() : _playStation(_activeIndex),
                  icon: Icon(_isPlaying ? Icons.stop_rounded : Icons.play_arrow_rounded),
                  label: Text(_isPlaying ? 'إيقاف البث' : 'تشغيل البث'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF10B981),
                    foregroundColor: Colors.black,
                    padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 12),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              itemCount: _stations.length,
              itemBuilder: (_, i) {
                final st = _stations[i];
                final active = i == _activeIndex && _isPlaying;
                final fav = _favorites.contains(i);
                return Card(
                  color: active ? const Color(0xFF10B981).withOpacity(0.18) : Colors.white10,
                  margin: const EdgeInsets.only(bottom: 10),
                  child: ListTile(
                    leading: Icon(
                      active ? Icons.volume_up_rounded : Icons.podcasts_rounded,
                      color: const Color(0xFF34D399),
                    ),
                    title: Text(st.name),
                    subtitle: Text(st.category, style: const TextStyle(color: Colors.white60)),
                    trailing: IconButton(
                      icon: Icon(
                        fav ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                        color: fav ? Colors.redAccent : Colors.white54,
                      ),
                      onPressed: () => setState(() {
                        if (fav) {
                          _favorites.remove(i);
                        } else {
                          _favorites.add(i);
                        }
                      }),
                    ),
                    onTap: () => _playStation(i),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
''',
    });
  }
}
