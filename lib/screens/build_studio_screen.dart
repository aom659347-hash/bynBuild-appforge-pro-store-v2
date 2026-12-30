import 'dart:convert';
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:share_plus/share_plus.dart';
import '../data/ai_prompt_data.dart';
import '../models/github_models.dart';
import '../services/ai_fixer_service.dart';
import '../services/build_monitor_service.dart';
import '../services/github_service.dart';
import '../services/notification_service.dart';
import '../services/storage_service.dart';
import '../services/icon_studio_service.dart';
import '../services/project_builder_service.dart';
import '../services/template_generator.dart';
import '../widgets/glass_scaffold.dart';
import 'repo_detail_screen.dart';

class BuildStudioScreen extends StatefulWidget {
  final GitHubService gh;
  final List<GitHubRepo> repos;
  final VoidCallback onRepoCreated;
  final VoidCallback onBuildDownloaded;

  const BuildStudioScreen({
    super.key,
    required this.gh,
    required this.repos,
    required this.onRepoCreated,
    required this.onBuildDownloaded,
  });

  @override
  State<BuildStudioScreen> createState() => _BuildStudioScreenState();
}

class _BuildStudioScreenState extends State<BuildStudioScreen> {
  ProjectSourceMode _sourceMode = ProjectSourceMode.zipUpload;

  // ZIP source
  String? _zipName;
  Uint8List? _zipBytes;
  List<String> _preflightNotes = [];
  bool _preflightMissingWorkflow = false;

  // Template fields
  final _webUrlCtrl = TextEditingController(text: 'https://google.com');
  final _waStoreCtrl =
      TextEditingController(text: 'https://wa.me/aryosi_.404?s=t');
  final _aiIdeaCtrl = TextEditingController();
  final _githubUrlCtrl = TextEditingController();
  final _rssUrlCtrl = TextEditingController(
      text: 'https://www.aljazeera.net/aljazeerarss/a7c186be-1baa-4bd4-9d80-a84db769f779/73d0e1b4-532f-45ef-b135-bfdff8b8cab9');
  final _bioLinkCtrl =
      TextEditingController(text: 'https://wa.me/aryosi_.404?s=t');
  final _admobIdCtrl = TextEditingController();
  final _apiUrlCtrl = TextEditingController();

  // Custom App Icon
  Uint8List? _iconBytes;
  bool _previewCircle = false;

  // Splash Screen Customizer
  String _splashHex = '#07101E';
  bool _showIconOnSplash = true;
  static const _splashPalette = [
    ('#07101E', Color(0xFF07101E)),
    ('#064E3B', Color(0xFF064E3B)),
    ('#1E1B4B', Color(0xFF1E1B4B)),
    ('#18181B', Color(0xFF18181B)),
    ('#FFFFFF', Color(0xFFFFFFFF)),
    ('#0F766E', Color(0xFF0F766E)),
  ];

  // Target Repo
  bool _createNewRepo = true;
  bool _isPrivateRepo = false;
  GitHubRepo? _selectedRepo;

  // App Identity & Build Format
  final _repoNameCtrl = TextEditingController();
  final _appLabelCtrl = TextEditingController();
  final _pkgIdCtrl = TextEditingController(text: 'com.myapp.android');
  final _versionNameCtrl = TextEditingController(text: '1.0.0');
  final _versionCodeCtrl = TextEditingController(text: '1');
  BuildOutputFormat _outputFormat = BuildOutputFormat.apkOnly;
  bool _autoInjectWorkflow = true;
  bool _publishDirectRelease = true;
  bool _autoIncrementVersion = true;

  // Visual Permissions & Packages Editor
  final Set<String> _selectedPerms = {'INTERNET'};
  final Map<String, String> _selectedPkgs = {};

  static const _availablePerms = [
    ('INTERNET', 'الإنترنت'),
    ('CAMERA', 'الكاميرا'),
    ('ACCESS_FINE_LOCATION', 'الموقع'),
    ('RECORD_AUDIO', 'الميكروفون'),
    ('POST_NOTIFICATIONS', 'الإشعارات'),
    ('VIBRATE', 'الاهتزاز'),
  ];

  static const _availablePkgs = {
    'http': '^1.2.2',
    'shared_preferences': '^2.3.2',
    'google_fonts': '^6.2.1',
    'url_launcher': '^6.3.1',
    'audioplayers': '^6.1.0',
    'webview_flutter': '^4.10.0',
  };

  bool _isBuilding = false;
  String _progressText = '';
  double _progressValue = 0;

  @override
  void initState() {
    super.initState();
    if (widget.repos.isNotEmpty) _selectedRepo = widget.repos.first;
  }

  @override
  void dispose() {
    _webUrlCtrl.dispose();
    _waStoreCtrl.dispose();
    _aiIdeaCtrl.dispose();
    _githubUrlCtrl.dispose();
    _rssUrlCtrl.dispose();
    _bioLinkCtrl.dispose();
    _admobIdCtrl.dispose();
    _apiUrlCtrl.dispose();
    _repoNameCtrl.dispose();
    _appLabelCtrl.dispose();
    _pkgIdCtrl.dispose();
    _versionNameCtrl.dispose();
    _versionCodeCtrl.dispose();
    super.dispose();
  }

  void _runPreflightCheck(Uint8List bytes) {
    final notes = <String>[];
    bool missingWf = false;
    try {
      final files = ProjectBuilderService.extractZipSafely(bytes);
      final keys = files.keys.toList();
      final hasPubspec = keys.contains('pubspec.yaml');
      final hasMain = keys.contains('lib/main.dart');
      final hasWorkflow = keys.any((k) =>
          k.startsWith('.github/workflows/') &&
          (k.endsWith('.yml') || k.endsWith('.yaml')));
      notes.add(hasPubspec
          ? '✅ ملف pubspec.yaml موجود وسليم'
          : '⚠️ لم يتم العثور على pubspec.yaml في الجذر');
      notes.add(hasMain
          ? '✅ ملف lib/main.dart موجود'
          : '⚠️ لم يتم العثور على lib/main.dart');
      if (hasWorkflow) {
        notes.add('✅ ملف البناء الجاهز (GitHub Workflow) موجود داخل الـ ZIP');
      } else {
        missingWf = true;
        notes.add('⚠️ لا يوجد ملف بناء داخل الـ ZIP — يُنصح بتفعيل «حقن ملف البناء الذكي»');
      }
      notes.add('📦 إجمالي الملفات المفحوصة: ${files.length} ملف');
    } catch (e) {
      notes.add('⚠️ تعذر فحص محتويات الـ ZIP: $e');
    }
    _preflightNotes = notes;
    _preflightMissingWorkflow = missingWf;
  }

  Future<void> _pickZipFile() async {
    try {
      final file = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: ['zip'],
      );
      if (file == null) return;
      final bytes = await file.readAsBytes();
      if (bytes.isEmpty) {
        showForgeSnack(context, 'تعذر قراءة ملف ZIP.');
        return;
      }
      setState(() {
        _zipName = file.name;
        _zipBytes = bytes;
        _runPreflightCheck(bytes);
        if (_repoNameCtrl.text.trim().isEmpty) {
          final clean = file.name
              .replaceAll(RegExp(r'\.zip$', caseSensitive: false), '')
              .replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
          _repoNameCtrl.text = clean.isEmpty ? 'my_flutter_app' : clean;
        }
      });
    } catch (e) {
      showForgeSnack(context, 'خطأ في اختيار الملف: $e');
    }
  }

  Future<void> _pickAppIcon() async {
    try {
      final file = await FilePicker.pickFile(type: FileType.image);
      if (file == null) return;
      final bytes = await file.readAsBytes();
      if (bytes.isEmpty) return;
      setState(() => _iconBytes = bytes);
    } catch (e) {
      showForgeSnack(context, 'خطأ في اختيار الأيقونة: $e');
    }
  }

  Future<void> _openIconStudioSheet() async {
    int selectedIdx = 0;
    final symbolCtrl = TextEditingController(
      text: _appLabelCtrl.text.trim().isNotEmpty
          ? _appLabelCtrl.text.trim().characters.first
          : 'A',
    );
    bool showFrame = true;
    bool rendering = false;

    await showModalBottomSheet(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      backgroundColor: AppColors.bgMid,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(30)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final preset = IconStudioService.presets[selectedIdx];
          final previewChar =
              symbolCtrl.text.trim().isEmpty ? 'A' : symbolCtrl.text.trim();
          return Padding(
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
                  'استوديو تصميم الأيقونة الفوري ✨',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: AppColors.accentBright,
                    fontSize: 17,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 14),
                Center(
                  child: Container(
                    width: 104,
                    height: 104,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(26),
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [preset.startColor, preset.endColor],
                      ),
                      border: showFrame
                          ? Border.all(
                              color: preset.textColor.withOpacity(0.75),
                              width: 3,
                            )
                          : null,
                    ),
                    child: Center(
                      child: Text(
                        previewChar,
                        style: TextStyle(
                          color: preset.textColor,
                          fontSize: previewChar.runes.length <= 1 ? 44 : 28,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: symbolCtrl,
                  maxLength: 3,
                  onChanged: (_) => setModalState(() {}),
                  style: const TextStyle(color: AppColors.textPrimary),
                  decoration: const InputDecoration(
                    labelText: 'الحرف أو الرمز وسط الأيقونة (مثال: A أو 🚀 أو ت)',
                    counterText: '',
                  ),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: List.generate(IconStudioService.presets.length, (i) {
                    final p = IconStudioService.presets[i];
                    return ChoiceChip(
                      label: Text(p.name, style: const TextStyle(fontSize: 12)),
                      selected: selectedIdx == i,
                      onSelected: (_) => setModalState(() => selectedIdx = i),
                    );
                  }),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('إطار داخلي أنيق',
                      style: TextStyle(
                          color: AppColors.textPrimary, fontSize: 13)),
                  value: showFrame,
                  activeColor: AppColors.accentBright,
                  onChanged: (v) => setModalState(() => showFrame = v),
                ),
                const SizedBox(height: 8),
                ElevatedButton.icon(
                  onPressed: rendering
                      ? null
                      : () async {
                          setModalState(() => rendering = true);
                          try {
                            final pngBytes =
                                await IconStudioService.renderIconPng(
                              preset: preset,
                              symbol: symbolCtrl.text,
                              showGoldFrame: showFrame,
                            );
                            if (mounted) {
                              setState(() => _iconBytes = pngBytes);
                              Navigator.pop(ctx);
                              showForgeSnack(context,
                                  'تم تصميم الأيقونة واعتمادها بنجاح!');
                            }
                          } catch (e) {
                            setModalState(() => rendering = false);
                            if (mounted) {
                              showForgeSnack(context, 'فشل توليد الأيقونة: $e');
                            }
                          }
                        },
                  icon: const Icon(Icons.auto_awesome_rounded),
                  label: Text(rendering
                      ? 'جاري توليد الأيقونة...'
                      : 'اعتماد هذه الأيقونة'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.accent,
                    foregroundColor: AppColors.onGold,
                    padding: const EdgeInsets.symmetric(vertical: 13),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Future<void> _openKeystoreHelper() async {
    String? base64Preview;
    String? ksFileName;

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
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'تجهيز توقيع Google Play (Keystore)',
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.bold,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'يدعم ملف البناء الذكي التوقيع التلقائي بمجرد إضافة الأسرار الأربعة التالية في إعدادات مستودعك على GitHub:',
                style: TextStyle(color: AppColors.textMuted, fontSize: 12.5),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: const [
                  'KEYSTORE_BASE64',
                  'KEY_ALIAS',
                  'KEY_PASSWORD',
                  'STORE_PASSWORD',
                ].map((secret) {
                  return ActionChip(
                    avatar: const Icon(Icons.copy_rounded, size: 15),
                    label: Text(secret, style: const TextStyle(fontSize: 11.5)),
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: secret));
                      showForgeSnack(context, 'تم نسخ $secret');
                    },
                  );
                }).toList(),
              ),
              const SizedBox(height: 14),
              OutlinedButton.icon(
                onPressed: () async {
                  final f = await FilePicker.pickFile(type: FileType.any);
                  if (f == null) return;
                  final bytes = await f.readAsBytes();
                  final b64 = base64Encode(bytes);
                  await Clipboard.setData(ClipboardData(text: b64));
                  setModalState(() {
                    ksFileName = f.name;
                    base64Preview = '${b64.substring(0, b64.length > 36 ? 36 : b64.length)}...';
                  });
                  if (mounted) {
                    showForgeSnack(context, 'تم تحويل المفتاح إلى Base64 ونسخه للحافظة!');
                  }
                },
                icon: const Icon(Icons.enhanced_encryption_rounded),
                label: Text(ksFileName == null
                    ? 'تحويل ملف (.jks / .keystore) إلى Base64 ونسخه'
                    : 'تم تحويل ونسخ: $ksFileName'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.accentBright,
                  side: const BorderSide(color: AppColors.accent),
                  padding: const EdgeInsets.symmetric(vertical: 12),
                ),
              ),
              if (base64Preview != null) ...[
                const SizedBox(height: 8),
                Text(
                  base64Preview!,
                  textDirection: TextDirection.ltr,
                  style: const TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 11,
                      color: AppColors.cyan),
                ),
              ],
              const SizedBox(height: 12),
              if (_selectedRepo != null)
                ElevatedButton.icon(
                  onPressed: () {
                    final url =
                        'https://github.com/${_selectedRepo!.owner}/${_selectedRepo!.name}/settings/secrets/actions';
                    launchUrl(Uri.parse(url),
                        mode: LaunchMode.externalApplication);
                  },
                  icon: const Icon(Icons.open_in_new_rounded),
                  label: Text('فتح صفحة Secrets لمستودع ${_selectedRepo!.name}'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.accent,
                    foregroundColor: AppColors.onGold,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  void _openPromptLibrarySheet() {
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
        initialChildSize: 0.75,
        maxChildSize: 0.92,
        builder: (_, ctrl) => ListView(
          controller: ctrl,
          padding: const EdgeInsets.all(18),
          children: [
            const Row(
              children: [
                Icon(Icons.library_books_rounded, color: AppColors.cyan),
                SizedBox(width: 8),
                Text(
                  'مكتبة البرومتات الجاهزة',
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontWeight: FontWeight.bold,
                    fontSize: 16.5,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            ...kPromptLibrary.map((item) => GlassCard(
                  margin: const EdgeInsets.only(bottom: 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.title,
                        style: const TextStyle(
                          color: AppColors.textPrimary,
                          fontWeight: FontWeight.bold,
                          fontSize: 14.5,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        item.subtitle,
                        style: const TextStyle(
                          color: AppColors.textMuted,
                          fontSize: 12,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: ElevatedButton.icon(
                              onPressed: () {
                                Clipboard.setData(
                                    ClipboardData(text: item.content));
                                showForgeSnack(
                                    context, 'تم نسخ "${item.title}"!');
                              },
                              icon: const Icon(Icons.copy_rounded, size: 16),
                              label: const Text('نسخ'),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: AppColors.accent,
                                foregroundColor: AppColors.onGold,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          OutlinedButton.icon(
                            onPressed: () => SharePlus.instance.share(
                              ShareParams(text: item.content),
                            ),
                            icon: const Icon(Icons.share_rounded, size: 16),
                            label: const Text('مشاركة'),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: AppColors.cyan,
                              side: const BorderSide(color: AppColors.cyan),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                )),
          ],
        ),
      ),
    );
  }

  void _openPromptPreviewSheet() {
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
        initialChildSize: 0.72,
        maxChildSize: 0.92,
        builder: (_, ctrl) => ListView(
          controller: ctrl,
          padding: const EdgeInsets.all(20),
          children: [
            Row(
              children: [
                const Icon(Icons.psychology_rounded,
                    color: AppColors.accentBright),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'برومت برمجة التطبيق بالذكاء الاصطناعي',
                    style: TextStyle(
                      color: AppColors.textPrimary,
                      fontWeight: FontWeight.bold,
                      fontSize: 15.5,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'نسخ',
                  icon: const Icon(Icons.copy_rounded,
                      color: AppColors.accentBright),
                  onPressed: () {
                    Clipboard.setData(
                        const ClipboardData(text: kAiStarterPrompt));
                    showForgeSnack(
                        context, 'تم نسخ البرومت بنجاح! الصقه في أي ذكاء اصطناعي.');
                  },
                ),
              ],
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.black38,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: AppColors.cardBorder),
              ),
              child: const SelectableText(
                kAiStarterPrompt,
                style: TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: 13,
                  height: 1.6,
                ),
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: () {
                      Clipboard.setData(
                          const ClipboardData(text: kAiStarterPrompt));
                      showForgeSnack(context,
                          'تم نسخ البرومت بنجاح! الصقه الآن في أي ذكاء اصطناعي.');
                    },
                    icon: const Icon(Icons.copy_rounded, size: 18),
                    label: const Text('نسخ البرومت'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.accent,
                      foregroundColor: AppColors.onGold,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => SharePlus.instance.share(
                      ShareParams(text: kAiStarterPrompt),
                    ),
                    icon: const Icon(Icons.share_rounded, size: 18),
                    label: const Text('مشاركة'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.cyan,
                      side: const BorderSide(color: AppColors.cyan),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<String?> _ensureGeminiKey() async {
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

  Future<void> _startUploadAndBuild() async {
    if (_sourceMode == ProjectSourceMode.zipUpload && _zipBytes == null) {
      showForgeSnack(context, 'اختر ملف المشروع (ZIP) أولاً أو اختر مصدراً آخر.');
      return;
    }
    if (_sourceMode == ProjectSourceMode.aiGenerator &&
        _aiIdeaCtrl.text.trim().length < 6) {
      showForgeSnack(context, 'اكتب وصفاً واضحاً لفكرة تطبيقك أولاً.');
      return;
    }
    if (_sourceMode == ProjectSourceMode.githubUrl &&
        _githubUrlCtrl.text.trim().isEmpty) {
      showForgeSnack(context, 'الصق رابط مستودع GitHub المراد استيراده أولاً.');
      return;
    }

    if (_createNewRepo) {
      final rName = _repoNameCtrl.text.trim();
      if (rName.isEmpty || !RegExp(r'^[a-zA-Z0-9._-]+$').hasMatch(rName)) {
        showForgeSnack(context,
            'اسم المستودع يجب أن يكون بالإنجليزية بدون فراغات (أحرف وأرقام و _ أو -).');
        return;
      }
    } else if (_selectedRepo == null) {
      showForgeSnack(context, 'اختر مستودعاً مستهدفاً أولاً.');
      return;
    }

    final pkgId = _pkgIdCtrl.text.trim();
    if (pkgId.isNotEmpty &&
        !RegExp(r'^[a-zA-Z][a-zA-Z0-9_]*(\.[a-zA-Z][a-zA-Z0-9_]*)+$')
            .hasMatch(pkgId)) {
      showForgeSnack(context, 'معرّف الحزمة غير صالح (مثال: com.name.myapp).');
      return;
    }

    String? geminiKey;
    if (_sourceMode == ProjectSourceMode.aiGenerator) {
      geminiKey = await _ensureGeminiKey();
      if (geminiKey == null) return;
    }

    setState(() {
      _isBuilding = true;
      if (_sourceMode == ProjectSourceMode.zipUpload) {
        _progressText = 'جاري فك ضغط المشروع وفحص الأمان...';
      } else if (_sourceMode == ProjectSourceMode.aiGenerator) {
        _progressText = 'جاري برمجة وتوليد ملفات تطبيقك بالذكاء الاصطناعي...';
      } else if (_sourceMode == ProjectSourceMode.githubUrl) {
        _progressText = 'جاري استيراد المشروع من رابط GitHub...';
      } else {
        _progressText = 'جاري توليد ملفات القالب الجاهز...';
      }
      _progressValue = 0.08;
    });

    try {
      final resolvedAppName = _appLabelCtrl.text.trim().isEmpty
          ? _repoNameCtrl.text.trim()
          : _appLabelCtrl.text.trim();
      Map<String, Uint8List> baseFiles;
      if (_sourceMode == ProjectSourceMode.zipUpload) {
        baseFiles = ProjectBuilderService.extractZipSafely(_zipBytes!);
      } else if (_sourceMode == ProjectSourceMode.aiGenerator) {
        baseFiles = await AiFixerService.generateFlutterApp(
          apiKey: geminiKey!,
          idea: _aiIdeaCtrl.text.trim(),
          appName: resolvedAppName,
        );
      } else if (_sourceMode == ProjectSourceMode.githubUrl) {
        final remoteZip =
            await widget.gh.downloadRepoZipFromUrl(_githubUrlCtrl.text.trim());
        baseFiles = ProjectBuilderService.extractZipSafely(remoteZip);
      } else {
        baseFiles = TemplateGenerator.generate(
          template: _sourceMode,
          appName: resolvedAppName,
          webUrl: _webUrlCtrl.text.trim(),
          storeWhatsapp: _waStoreCtrl.text.trim(),
          rssUrl: _rssUrlCtrl.text.trim(),
          bioLink: _bioLinkCtrl.text.trim(),
        );
      }

      setState(() {
        _progressText = _iconBytes != null
            ? 'جاري تجهيز الأيقونة وشاشة البداية وإعدادات SDK 36...'
            : 'جاري تجهيز شاشة البداية وإعدادات البناء...';
        _progressValue = 0.18;
      });

      final config = PreBuildConfig(
        appLabel: _appLabelCtrl.text.trim(),
        packageId: pkgId,
        versionName: _versionNameCtrl.text.trim().isEmpty
            ? '1.0.0'
            : _versionNameCtrl.text.trim(),
        versionCode: int.tryParse(_versionCodeCtrl.text.trim()) ?? 1,
        outputFormat: _outputFormat,
        autoInjectWorkflow:
            _sourceMode != ProjectSourceMode.zipUpload || _autoInjectWorkflow,
        splashHexColor: _splashHex,
        showIconOnSplash: _showIconOnSplash,
        publishDirectRelease: _publishDirectRelease,
        autoIncrementVersion: _autoIncrementVersion,
        admobAppId: _admobIdCtrl.text.trim(),
        apiBaseUrl: _apiUrlCtrl.text.trim(),
        androidPermissions: _selectedPerms.toList(),
        extraPackages: Map<String, String>.from(_selectedPkgs),
      );

      final validationIssues =
          ProjectBuilderService.validateProjectFiles(baseFiles);
      if (validationIssues.isNotEmpty && mounted) {
        final proceed = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('تنبيهات الفحص قبل البناء',
                style: TextStyle(color: AppColors.accentBright, fontSize: 16)),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: validationIssues
                  .map((w) => Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Text('• $w',
                            style: const TextStyle(
                                color: AppColors.textPrimary, fontSize: 13)),
                      ))
                  .toList(),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('إلغاء للتصحيح'),
              ),
              ElevatedButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('متابعة البناء'),
              ),
            ],
          ),
        );
        if (proceed != true) {
          setState(() => _isBuilding = false);
          return;
        }
      }

      final readyFiles = ProjectBuilderService.applyCustomizations(
        projectFiles: baseFiles,
        config: config,
        customIconBytes: _iconBytes,
      );

      GitHubRepo targetRepo;
      if (_createNewRepo) {
        setState(() {
          _progressText = 'جاري إنشاء المستودع على GitHub...';
          _progressValue = 0.25;
        });
        targetRepo = await widget.gh.createRepo(
          name: _repoNameCtrl.text.trim(),
          isPrivate: _isPrivateRepo,
        );
        widget.onRepoCreated();
        await Future.delayed(const Duration(seconds: 2));
      } else {
        targetRepo = _selectedRepo!;
      }

      await widget.gh.pushFilesAtomic(
        owner: targetRepo.owner,
        repo: targetRepo.name,
        branch: targetRepo.defaultBranch,
        files: readyFiles,
        commitMessage: 'AppForge Pro: upload & build (${config.versionName})',
        onProgress: (txt, val) {
          if (mounted) {
            setState(() {
              _progressText = txt;
              _progressValue = 0.28 + (val * 0.72);
            });
          }
        },
      );

      if (!mounted) return;
      showForgeSnack(context, 'تم رفع المشروع وبدء البناء تلقائياً!');
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => RepoDetailScreen(
            gh: widget.gh,
            repo: targetRepo,
            onBuildDownloaded: widget.onBuildDownloaded,
          ),
        ),
      );
    } catch (e) {
      if (mounted) showForgeSnack(context, 'فشل الرفع أو التجهيز: $e');
    } finally {
      if (mounted) setState(() => _isBuilding = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 124),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Quick AI Prompt Strip (Compact & Elegant)
          GlassCard(
            padding: const EdgeInsets.all(14),
            borderColor: AppColors.accent.withOpacity(0.55),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    Icon(Icons.auto_awesome_rounded,
                        color: AppColors.accentBright, size: 20),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'برومتات الذكاء الاصطناعي الجاهزة',
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.bold,
                          color: AppColors.accentBright,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      flex: 2,
                      child: ElevatedButton.icon(
                        onPressed: () {
                          Clipboard.setData(
                              const ClipboardData(text: kAiStarterPrompt));
                          showForgeSnack(context,
                              'تم نسخ البرومت بنجاح! الصقه الآن في أي ذكاء اصطناعي.');
                        },
                        icon: const Icon(Icons.copy_rounded, size: 17),
                        label: const Text('نسخ البرومت'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.accent,
                          foregroundColor: AppColors.onGold,
                          padding: const EdgeInsets.symmetric(vertical: 11),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton.icon(
                      onPressed: _openPromptLibrarySheet,
                      icon: const Icon(Icons.library_books_rounded, size: 17),
                      label: const Text('المكتبة (4)'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppColors.accentBright,
                        padding: const EdgeInsets.symmetric(
                            vertical: 11, horizontal: 12),
                      ),
                    ),
                    const SizedBox(width: 4),
                    IconButton(
                      tooltip: 'مشاركة البرومت',
                      onPressed: () => SharePlus.instance.share(
                        ShareParams(text: kAiStarterPrompt),
                      ),
                      icon: const Icon(Icons.share_rounded,
                          color: AppColors.accentBright),
                    ),
                  ],
                ),
              ],
            ),
          ),

          const SizedBox(height: 14),

          // STEP 1: Project Source (Cleanly Grouped: Custom vs Ready Templates)
          GlassCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    Icon(Icons.widgets_rounded, color: AppColors.accentBright),
                    SizedBox(width: 8),
                    Text(
                      '1. اختر مصدر المشروع',
                      style: TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.bold,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                const Text(
                  'إنشاء أو استيراد مشروع:',
                  style: TextStyle(color: AppColors.textMuted, fontSize: 12),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    ChoiceChip(
                      label: const Text('ملف ZIP'),
                      selected: _sourceMode == ProjectSourceMode.zipUpload,
                      onSelected: (_) => setState(
                          () => _sourceMode = ProjectSourceMode.zipUpload),
                    ),
                    ChoiceChip(
                      label: const Text('مولّد AI ✨'),
                      selected: _sourceMode == ProjectSourceMode.aiGenerator,
                      onSelected: (_) => setState(() {
                        _sourceMode = ProjectSourceMode.aiGenerator;
                        if (_repoNameCtrl.text.isEmpty) {
                          _repoNameCtrl.text = 'my-ai-flutter-app';
                        }
                      }),
                    ),
                    ChoiceChip(
                      label: const Text('رابط GitHub 🔗'),
                      selected: _sourceMode == ProjectSourceMode.githubUrl,
                      onSelected: (_) => setState(
                          () => _sourceMode = ProjectSourceMode.githubUrl),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                const Text(
                  'أو اختر قالباً جاهزاً بدون كود:',
                  style: TextStyle(color: AppColors.textMuted, fontSize: 12),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    ChoiceChip(
                      label: const Text('موقع WebView'),
                      selected:
                          _sourceMode == ProjectSourceMode.templateWebView,
                      onSelected: (_) => setState(() {
                        _sourceMode = ProjectSourceMode.templateWebView;
                        if (_repoNameCtrl.text.isEmpty) {
                          _repoNameCtrl.text = 'my-webview-app';
                        }
                      }),
                    ),
                    ChoiceChip(
                      label: const Text('أذكار وتسبيح'),
                      selected: _sourceMode == ProjectSourceMode.templateAdhkar,
                      onSelected: (_) => setState(() {
                        _sourceMode = ProjectSourceMode.templateAdhkar;
                        if (_repoNameCtrl.text.isEmpty) {
                          _repoNameCtrl.text = 'my-adhkar-app';
                        }
                      }),
                    ),
                    ChoiceChip(
                      label: const Text('متجر واتساب'),
                      selected: _sourceMode == ProjectSourceMode.templateStore,
                      onSelected: (_) => setState(() {
                        _sourceMode = ProjectSourceMode.templateStore;
                        if (_repoNameCtrl.text.isEmpty) {
                          _repoNameCtrl.text = 'my-whatsapp-store';
                        }
                      }),
                    ),
                    ChoiceChip(
                      label: const Text('مهام وملاحظات'),
                      selected: _sourceMode == ProjectSourceMode.templateTasks,
                      onSelected: (_) => setState(() {
                        _sourceMode = ProjectSourceMode.templateTasks;
                        if (_repoNameCtrl.text.isEmpty) {
                          _repoNameCtrl.text = 'my-tasks-app';
                        }
                      }),
                    ),
                    ChoiceChip(
                      label: const Text('أخبار RSS'),
                      selected: _sourceMode == ProjectSourceMode.templateNews,
                      onSelected: (_) => setState(() {
                        _sourceMode = ProjectSourceMode.templateNews;
                        if (_repoNameCtrl.text.isEmpty) {
                          _repoNameCtrl.text = 'my-news-app';
                        }
                      }),
                    ),
                    ChoiceChip(
                      label: const Text('صفحة روابط'),
                      selected: _sourceMode == ProjectSourceMode.templateLinks,
                      onSelected: (_) => setState(() {
                        _sourceMode = ProjectSourceMode.templateLinks;
                        if (_repoNameCtrl.text.isEmpty) {
                          _repoNameCtrl.text = 'my-bio-links';
                        }
                      }),
                    ),
                    ChoiceChip(
                      label: const Text('لعبة الثعبان 🎮'),
                      selected: _sourceMode == ProjectSourceMode.templateGame,
                      onSelected: (_) => setState(() {
                        _sourceMode = ProjectSourceMode.templateGame;
                        if (_repoNameCtrl.text.isEmpty) {
                          _repoNameCtrl.text = 'my-snake-game';
                        }
                      }),
                    ),
                    ChoiceChip(
                      label: const Text('راديو وبث مباشر 📻'),
                      selected: _sourceMode == ProjectSourceMode.templateRadio,
                      onSelected: (_) => setState(() {
                        _sourceMode = ProjectSourceMode.templateRadio;
                        if (_repoNameCtrl.text.isEmpty) {
                          _repoNameCtrl.text = 'my-radio-app';
                        }
                      }),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                if (_sourceMode == ProjectSourceMode.zipUpload)
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      InkWell(
                        onTap: _isBuilding ? null : _pickZipFile,
                    borderRadius: BorderRadius.circular(20),
                    child: Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: const Color(0xFF18181F),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: _zipBytes != null
                              ? AppColors.accent
                              : AppColors.cardBorder,
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            _zipBytes != null
                                ? Icons.check_circle_rounded
                                : Icons.upload_file_rounded,
                            color: _zipBytes != null
                                ? AppColors.accentBright
                                : AppColors.textMuted,
                            size: 26,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              _zipName ??
                                  'اضغط لاختيار ملف ZIP لمشروع Flutter أو Kotlin',
                              style: const TextStyle(
                                color: AppColors.textPrimary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                      if (_preflightNotes.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: AppColors.cardFill,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: AppColors.cardBorder),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'تقرير فحص ما قبل البناء (Pre-Flight)',
                                style: TextStyle(
                                  color: AppColors.accentBright,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 12.5,
                                ),
                              ),
                              const SizedBox(height: 6),
                              ..._preflightNotes.map(
                                (n) => Padding(
                                  padding: const EdgeInsets.only(bottom: 3),
                                  child: Text(
                                    n,
                                    style: const TextStyle(
                                      color: AppColors.textPrimary,
                                      fontSize: 12,
                                    ),
                                  ),
                                ),
                              ),
                              if (_preflightMissingWorkflow && !_autoInjectWorkflow) ...[
                                const SizedBox(height: 8),
                                OutlinedButton.icon(
                                  onPressed: () =>
                                      setState(() => _autoInjectWorkflow = true),
                                  icon: const Icon(Icons.auto_fix_high_rounded, size: 16),
                                  label: const Text('تفعيل حقن ملف البناء الذكي'),
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: AppColors.accentBright,
                                    side: const BorderSide(color: AppColors.accent),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ],
                  )
                else if (_sourceMode == ProjectSourceMode.aiGenerator)
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      TextField(
                        controller: _aiIdeaCtrl,
                        maxLines: 4,
                        style: const TextStyle(
                            color: AppColors.textPrimary, fontSize: 13.5),
                        decoration: const InputDecoration(
                          labelText: 'اكتب فكرة تطبيقك أو لعبتك بالتفصيل...',
                          hintText:
                              'مثال: تطبيق حاسبة مصاريف يومية مع حفظ تلقائي ومجموع شهري...',
                        ),
                      ),
                      const SizedBox(height: 6),
                      const Text(
                        'سيقوم Gemini AI ببرمجة ملفات المشروع ورفعها وبناء APK تلقائياً.',
                        style: TextStyle(
                            color: AppColors.accentBright, fontSize: 11.5),
                      ),
                    ],
                  )
                else if (_sourceMode == ProjectSourceMode.githubUrl)
                  TextField(
                    controller: _githubUrlCtrl,
                    textDirection: TextDirection.ltr,
                    onChanged: (val) {
                      if (_repoNameCtrl.text.trim().isEmpty &&
                          val.contains('/')) {
                        final segs = val
                            .trim()
                            .replaceAll(RegExp(r'\.git$'), '')
                            .split('/')
                            .where((e) => e.isNotEmpty)
                            .toList();
                        if (segs.isNotEmpty) {
                          _repoNameCtrl.text = segs.last
                              .replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
                        }
                      }
                    },
                    style: const TextStyle(
                        color: AppColors.textPrimary, fontSize: 14),
                    decoration: const InputDecoration(
                      labelText: 'رابط مستودع GitHub (مفتوح المصدر أو خاص بك)',
                      hintText: 'https://github.com/owner/flutter-app',
                    ),
                  )
                else if (_sourceMode == ProjectSourceMode.templateWebView)
                  _buildField(
                    controller: _webUrlCtrl,
                    label: 'رابط الموقع المراد تحويله لتطبيق',
                    hint: 'https://example.com',
                    ltr: true,
                  )
                else if (_sourceMode == ProjectSourceMode.templateStore)
                  _buildField(
                    controller: _waStoreCtrl,
                    label: 'رابط واتساب لاستقبال الطلبات',
                    hint: 'https://wa.me/212600000000',
                    ltr: true,
                  )
                else if (_sourceMode == ProjectSourceMode.templateNews)
                  _buildField(
                    controller: _rssUrlCtrl,
                    label: 'رابط خلاصة الأخبار (RSS Feed URL)',
                    hint: 'https://example.com/rss.xml',
                    ltr: true,
                  )
                else if (_sourceMode == ProjectSourceMode.templateLinks)
                  _buildField(
                    controller: _bioLinkCtrl,
                    label: 'رابط التواصل الرئيسي (واتساب / إنستغرام / موقع)',
                    hint: 'https://wa.me/212600000000',
                    ltr: true,
                  )
                else if (_sourceMode == ProjectSourceMode.templateGame)
                  const Text(
                    'سيتم توليد لعبة الثعبان (Snake 2D) عربية كاملة مع تحكم باللمس والأزرار وحفظ أعلى نتيجة.',
                    style:
                        TextStyle(color: AppColors.accentBright, fontSize: 12.5),
                  )
                else if (_sourceMode == ProjectSourceMode.templateRadio)
                  _buildField(
                    controller: _webUrlCtrl,
                    label: 'رابط البث الصوتي المباشر (اختياري)',
                    hint: 'https://stream.radiojar.com/8s5u5tpdtwzuv',
                    ltr: true,
                  )
                else if (_sourceMode == ProjectSourceMode.templateTasks)
                  const Text(
                    'سيتم توليد تطبيق مهام وملاحظات عربي مع حفظ محلي دائم.',
                    style:
                        TextStyle(color: AppColors.accentBright, fontSize: 12.5),
                  )
                else
                  const Text(
                    'سيتم توليد تطبيق أذكار ومسبحة إلكترونية عربي كامل وجاهز للبناء تلقائياً.',
                    style:
                        TextStyle(color: AppColors.accentBright, fontSize: 12.5),
                  ),
              ],
            ),
          ),

          const SizedBox(height: 14),

          // STEP 2: Essentials (App Name, Package ID & Target GitHub Repo)
          GlassCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    Icon(Icons.cloud_upload_rounded,
                        color: AppColors.accentBright),
                    SizedBox(width: 8),
                    Text(
                      '2. الهوية والمستودع على GitHub',
                      style: TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.bold,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                _buildField(
                  controller: _appLabelCtrl,
                  label: 'اسم التطبيق على الهاتف',
                  hint: 'مثال: تطبيقي الاحترافي',
                ),
                const SizedBox(height: 10),
                _buildField(
                  controller: _pkgIdCtrl,
                  label: 'معرّف الحزمة (Package ID)',
                  hint: 'com.myapp.android',
                  ltr: true,
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: ChoiceChip(
                        label: const Center(child: Text('مستودع جديد')),
                        selected: _createNewRepo,
                        onSelected: (_) =>
                            setState(() => _createNewRepo = true),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: ChoiceChip(
                        label: const Center(child: Text('مستودع حالي')),
                        selected: !_createNewRepo,
                        onSelected: widget.repos.isEmpty
                            ? null
                            : (_) => setState(() => _createNewRepo = false),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                if (_createNewRepo) ...[
                  _buildField(
                    controller: _repoNameCtrl,
                    label: 'اسم المستودع الجديد (بالإنجليزية)',
                    hint: 'my-awesome-app',
                    ltr: true,
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('مستودع خاص (Private)',
                        style: TextStyle(
                            color: AppColors.textPrimary, fontSize: 13)),
                    value: _isPrivateRepo,
                    activeColor: AppColors.accentBright,
                    onChanged: (v) => setState(() => _isPrivateRepo = v),
                  ),
                ] else if (widget.repos.isNotEmpty)
                  DropdownButtonFormField<GitHubRepo>(
                    value: _selectedRepo,
                    dropdownColor: AppColors.bgMid,
                    style: const TextStyle(color: AppColors.textPrimary),
                    items: widget.repos
                        .map((r) => DropdownMenuItem(
                              value: r,
                              child: Text(r.fullName,
                                  overflow: TextOverflow.ellipsis),
                            ))
                        .toList(),
                    onChanged: (r) => setState(() => _selectedRepo = r),
                  ),
              ],
            ),
          ),

          const SizedBox(height: 14),

          // STEP 3: Appearance (Collapsible Icon & Splash Customizer)
          GlassCard(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            borderColor: _iconBytes != null
                ? AppColors.accent
                : AppColors.cardBorder,
            child: Theme(
              data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
              child: ExpansionTile(
                leading: const Icon(Icons.palette_rounded,
                    color: AppColors.accentBright),
                iconColor: AppColors.accentBright,
                collapsedIconColor: AppColors.textMuted,
                title: const Text(
                  '3. المظهر: الأيقونة وشاشة البداية',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                    color: AppColors.textPrimary,
                  ),
                ),
                subtitle: Text(
                  _iconBytes != null
                      ? 'تم اختيار أيقونة مخصصة • خلفية $_splashHex'
                      : 'اختياري — خصّص أيقونة ولون شاشة البداية',
                  style: const TextStyle(
                      color: AppColors.textMuted, fontSize: 11.5),
                ),
                childrenPadding: const EdgeInsets.fromLTRB(8, 0, 8, 12),
                children: [
                  Row(
                    children: [
                      GestureDetector(
                        onTap: _isBuilding ? null : _pickAppIcon,
                        child: Container(
                          width: 72,
                          height: 72,
                          decoration: BoxDecoration(
                            color: const Color(0xFF18181F),
                            borderRadius: BorderRadius.circular(
                                _previewCircle ? 36 : 20),
                            border: Border.all(
                              color: _iconBytes != null
                                  ? AppColors.accentBright
                                  : AppColors.cardBorder,
                              width: 1.5,
                            ),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: _iconBytes != null
                              ? Image.memory(_iconBytes!, fit: BoxFit.cover)
                              : const Icon(Icons.add_photo_alternate_rounded,
                                  color: AppColors.accentBright, size: 30),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            ElevatedButton.icon(
                              onPressed: _isBuilding ? null : _pickAppIcon,
                              icon: const Icon(Icons.image_rounded, size: 17),
                              label: Text(_iconBytes == null
                                  ? 'اختيار أيقونة التطبيق'
                                  : 'تغيير الأيقونة'),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: AppColors.accent,
                                foregroundColor: AppColors.onGold,
                              ),
                            ),
                            const SizedBox(height: 6),
                            OutlinedButton.icon(
                              onPressed:
                                  _isBuilding ? null : _openIconStudioSheet,
                              icon: const Icon(Icons.brush_rounded, size: 16),
                              label: const Text('تصميم أيقونة فورية ✨'),
                            ),
                            if (_iconBytes != null)
                              Row(
                                children: [
                                  TextButton(
                                    onPressed: () => setState(() =>
                                        _previewCircle = !_previewCircle),
                                    child: Text(_previewCircle
                                        ? 'معاينة مربعة'
                                        : 'معاينة دائرية'),
                                  ),
                                  TextButton(
                                    onPressed: () =>
                                        setState(() => _iconBytes = null),
                                    child: const Text('إزالة',
                                        style:
                                            TextStyle(color: Colors.redAccent)),
                                  ),
                                ],
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  const Align(
                    alignment: Alignment.centerRight,
                    child: Text(
                      'لون شاشة البداية (Splash):',
                      style: TextStyle(
                          color: AppColors.textMuted, fontSize: 12.5),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    children: _splashPalette.map((item) {
                      final selected = _splashHex == item.$1;
                      return GestureDetector(
                        onTap: () => setState(() => _splashHex = item.$1),
                        child: Container(
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(
                            color: item.$2,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: selected
                                  ? AppColors.accentBright
                                  : Colors.white24,
                              width: selected ? 3 : 1,
                            ),
                          ),
                          child: selected
                              ? Icon(
                                  Icons.check_rounded,
                                  size: 18,
                                  color: item.$1 == '#FFFFFF'
                                      ? Colors.black
                                      : AppColors.accentBright,
                                )
                              : null,
                        ),
                      );
                    }).toList(),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text(
                      'إظهار أيقونة التطبيق وسط شاشة البداية',
                      style: TextStyle(
                          color: AppColors.textPrimary, fontSize: 13),
                    ),
                    value: _showIconOnSplash,
                    activeColor: AppColors.accentBright,
                    onChanged: (v) => setState(() => _showIconOnSplash = v),
                  ),
                ],
              ),
            ),
          ),

          const SizedBox(height: 14),

          // STEP 4: Advanced Build Settings (Collapsible — Keeps Main UI Clean!)
          GlassCard(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            child: Theme(
              data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
              child: ExpansionTile(
                leading: const Icon(Icons.tune_rounded,
                    color: AppColors.accentBright),
                iconColor: AppColors.accentBright,
                collapsedIconColor: AppColors.textMuted,
                title: const Text(
                  '4. إعدادات متقدمة (الصيغة، الصلاحيات، AdMob، التوقيع)',
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.bold,
                    color: AppColors.textPrimary,
                  ),
                ),
                subtitle: const Text(
                  'اختياري — مهيأة افتراضياً للبناء المباشر كـ APK',
                  style: TextStyle(color: AppColors.textMuted, fontSize: 11.5),
                ),
                childrenPadding: const EdgeInsets.fromLTRB(8, 4, 8, 14),
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: _buildField(
                          controller: _versionNameCtrl,
                          label: 'الإصدار (Version)',
                          hint: '1.0.0',
                          ltr: true,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _buildField(
                          controller: _versionCodeCtrl,
                          label: 'رقم البناء (Code)',
                          hint: '1',
                          ltr: true,
                          keyboardType: TextInputType.number,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  const Align(
                    alignment: Alignment.centerRight,
                    child: Text('صيغة الإخراج:',
                        style: TextStyle(
                            color: AppColors.textMuted, fontSize: 12.5)),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      ChoiceChip(
                        label: const Text('APK شامل'),
                        selected: _outputFormat == BuildOutputFormat.apkOnly,
                        onSelected: (_) => setState(
                            () => _outputFormat = BuildOutputFormat.apkOnly),
                      ),
                      ChoiceChip(
                        label: const Text('APK خفيف (Split-ABI)'),
                        selected: _outputFormat == BuildOutputFormat.apkSplitAbi,
                        onSelected: (_) => setState(
                            () => _outputFormat = BuildOutputFormat.apkSplitAbi),
                      ),
                      ChoiceChip(
                        label: const Text('AAB لـ Google Play'),
                        selected: _outputFormat == BuildOutputFormat.aabOnly,
                        onSelected: (_) => setState(
                            () => _outputFormat = BuildOutputFormat.aabOnly),
                      ),
                      ChoiceChip(
                        label: const Text('APK + AAB معاً'),
                        selected: _outputFormat == BuildOutputFormat.both,
                        onSelected: (_) => setState(
                            () => _outputFormat = BuildOutputFormat.both),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  const Align(
                    alignment: Alignment.centerRight,
                    child: Text('صلاحيات أندرويد (بدون كود):',
                        style: TextStyle(
                            color: AppColors.textMuted, fontSize: 12.5)),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: _availablePerms.map((p) {
                      final sel = _selectedPerms.contains(p.$1);
                      return FilterChip(
                        label: Text(p.$2, style: const TextStyle(fontSize: 11.5)),
                        selected: sel,
                        onSelected: (v) {
                          setState(() {
                            if (v) {
                              _selectedPerms.add(p.$1);
                            } else if (p.$1 != 'INTERNET') {
                              _selectedPerms.remove(p.$1);
                            }
                          });
                        },
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 12),
                  const Align(
                    alignment: Alignment.centerRight,
                    child: Text('إضافة حزم Flutter تلقائياً:',
                        style: TextStyle(
                            color: AppColors.textMuted, fontSize: 12.5)),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: _availablePkgs.entries.map((e) {
                      final sel = _selectedPkgs.containsKey(e.key);
                      return FilterChip(
                        label:
                            Text(e.key, style: const TextStyle(fontSize: 11.5)),
                        selected: sel,
                        onSelected: (v) {
                          setState(() {
                            if (v) {
                              _selectedPkgs[e.key] = e.value;
                            } else {
                              _selectedPkgs.remove(e.key);
                            }
                          });
                        },
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 10),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text(
                      'إنشاء رابط تحميل مباشر (GitHub Release)',
                      style:
                          TextStyle(color: AppColors.textPrimary, fontSize: 13),
                    ),
                    value: _publishDirectRelease,
                    activeColor: AppColors.accentBright,
                    onChanged: (v) => setState(() => _publishDirectRelease = v),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text(
                      'رفع رقم الإصدار تلقائياً (Auto-Version)',
                      style:
                          TextStyle(color: AppColors.textPrimary, fontSize: 13),
                    ),
                    value: _autoIncrementVersion,
                    activeColor: AppColors.accentBright,
                    onChanged: (v) => setState(() => _autoIncrementVersion = v),
                  ),
                  if (_sourceMode == ProjectSourceMode.zipUpload)
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text(
                        'حقن ملف البناء الذكي تلقائياً (build.yml)',
                        style: TextStyle(
                            color: AppColors.textPrimary, fontSize: 13),
                      ),
                      value: _autoInjectWorkflow,
                      activeColor: AppColors.accentBright,
                      onChanged: (v) => setState(() => _autoInjectWorkflow = v),
                    ),
                  const SizedBox(height: 8),
                  _buildField(
                    controller: _admobIdCtrl,
                    label: 'معرّف تطبيق AdMob (اختياري)',
                    hint: 'ca-app-pub-3940256099942544~3347511713',
                    ltr: true,
                  ),
                  const SizedBox(height: 8),
                  _buildField(
                    controller: _apiUrlCtrl,
                    label: 'رابط API الرئيسي (اختياري)',
                    hint: 'https://api.example.com',
                    ltr: true,
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: _openKeystoreHelper,
                      icon: const Icon(Icons.verified_user_rounded, size: 18),
                      label: const Text('إعداد توقيع Google Play (Keystore)'),
                    ),
                  ),
                ],
              ),
            ),
          ),

          const SizedBox(height: 18),

          if (_isBuilding) ...[
            GlassCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(_progressText,
                      style: const TextStyle(
                          color: AppColors.accentBright, fontSize: 13)),
                  const SizedBox(height: 10),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: LinearProgressIndicator(
                      value: _progressValue,
                      minHeight: 7,
                      backgroundColor: Colors.white12,
                      color: AppColors.accentBright,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
          ],

          // Primary Luxury Gold Action Button
          Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(30),
              gradient: const LinearGradient(
                colors: [AppColors.accent, AppColors.accentBright],
              ),
              boxShadow: [
                BoxShadow(
                  color: AppColors.accent.withOpacity(0.35),
                  blurRadius: 18,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: ElevatedButton.icon(
              onPressed: _isBuilding ? null : _startUploadAndBuild,
              icon: _isBuilding
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                          strokeWidth: 2.2, color: AppColors.onGold),
                    )
                  : const Icon(Icons.rocket_launch_rounded),
              label: Text(
                _isBuilding
                    ? 'جاري الرفع والتجهيز...'
                    : 'رفع المشروع وبدء البناء الآن',
                style:
                    const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.transparent,
                shadowColor: Colors.transparent,
                foregroundColor: AppColors.onGold,
                padding: const EdgeInsets.symmetric(vertical: 16),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(30),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildField({
    required TextEditingController controller,
    required String label,
    required String hint,
    bool ltr = false,
    TextInputType? keyboardType,
  }) {
    return TextField(
      controller: controller,
      textDirection: ltr ? TextDirection.ltr : TextDirection.rtl,
      keyboardType: keyboardType,
      style: const TextStyle(color: AppColors.textPrimary, fontSize: 14),
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        hintStyle: const TextStyle(color: Colors.white24),
        labelStyle: const TextStyle(color: AppColors.textMuted, fontSize: 13),
        filled: true,
        fillColor: Colors.black26,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: BorderSide.none,
        ),
      ),
    );
  }
}
