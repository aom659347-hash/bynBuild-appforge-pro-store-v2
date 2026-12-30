import 'dart:convert';
import 'dart:typed_data';
import 'package:http/http.dart' as http;
import '../models/github_models.dart';

class AiFixerService {
  static const List<String> _fallbackModels = [
    'gemini-3.5-flash-lite',
    'gemini-3.5-flash',
    'gemini-2.5-flash',
  ];

  static Uri _endpoint(String apiKey, String model) => Uri.parse(
        'https://generativelanguage.googleapis.com/v1beta/models/$model:generateContent?key=$apiKey',
      );

  static Future<String> _callGemini({
    required String apiKey,
    required String prompt,
    bool jsonMode = false,
    Duration timeout = const Duration(seconds: 45),
  }) async {
    final payload = <String, dynamic>{
      'contents': [
        {
          'parts': [
            {'text': prompt}
          ]
        }
      ],
    };
    if (jsonMode) {
      payload['generationConfig'] = {
        'responseMimeType': 'application/json',
      };
    }

    String lastErr = 'فشل الاتصال بـ Gemini';
    for (final model in _fallbackModels) {
      final res = await http
          .post(
            _endpoint(apiKey, model),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode(payload),
          )
          .timeout(timeout);

      if (res.statusCode >= 200 && res.statusCode < 300) {
        final data = jsonDecode(res.body) as Map<String, dynamic>;
        final candidates = data['candidates'] as List<dynamic>? ?? [];
        if (candidates.isEmpty) {
          throw Exception('لم يرجع المساعد الذكي أي استجابة.');
        }
        final parts =
            (candidates.first['content']?['parts'] as List<dynamic>? ?? []);
        if (parts.isEmpty) {
          throw Exception('الرد فارغ من المساعد الذكي.');
        }
        return (parts.first['text'] ?? '').toString().trim();
      }

      lastErr = 'فشل الاتصال بـ Gemini (${res.statusCode})';
      try {
        final j = jsonDecode(res.body);
        if (j['error']?['message'] != null) {
          lastErr = j['error']['message'].toString();
        }
      } catch (_) {}

      final low = lastErr.toLowerCase();
      final isModelUnavailable = res.statusCode == 404 ||
          low.contains('no longer available') ||
          low.contains('not found');
      if (!isModelUnavailable) {
        throw Exception(lastErr);
      }
    }
    throw Exception(lastErr);
  }

  static Map<String, dynamic> _parseJsonObject(String raw) {
    var cleaned = raw.trim();
    if (cleaned.startsWith('```')) {
      cleaned = cleaned.replaceFirst(RegExp(r'^```[a-zA-Z]*\s*'), '');
      cleaned = cleaned.replaceFirst(RegExp(r'\s*```$'), '');
    }
    final start = cleaned.indexOf('{');
    final end = cleaned.lastIndexOf('}');
    if (start == -1 || end == -1 || end <= start) {
      throw Exception('لم يرجع الذكاء الاصطناعي بيانات JSON صالحة.');
    }
    final slice = cleaned.substring(start, end + 1);
    final decoded = jsonDecode(slice);
    if (decoded is! Map<String, dynamic>) {
      throw Exception('صيغة JSON غير متوقعة.');
    }
    return decoded;
  }

  static Future<String> analyzeBuildError({
    required String apiKey,
    required String logs,
  }) async {
    final lines = logs.split('\n');
    final tail = lines.length > 140
        ? lines.sublist(lines.length - 140).join('\n')
        : logs;

    final prompt = '''
أنت خبير تطوير Flutter وAndroid وGitHub Actions.
حلل سجل خطأ البناء التالي وأعطني رداً عربياً مختصراً ومباشراً في 3 نقاط:
1. السبب الدقيق للخطأ.
2. اسم الملف المتأثر (إن وجد).
3. خطوات أو كود الإصلاح الفوري.

سجل البناء:
$tail
''';
    return _callGemini(apiKey: apiKey, prompt: prompt);
  }

  /// Identifies the single broken file from build logs, reads it from GitHub,
  /// and asks Gemini to return a complete patched version ready to commit.
  static Future<AiPatchSuggestion> proposeAutoFix({
    required String apiKey,
    required String logs,
    required List<String> repoFilePaths,
    required Future<Map<String, dynamic>> Function(String path) readFileWithSha,
  }) async {
    final lines = logs.split('\n');
    final tail = lines.length > 140
        ? lines.sublist(lines.length - 140).join('\n')
        : logs;

    final candidateFiles = repoFilePaths
        .where((p) =>
            p.endsWith('.dart') ||
            p.endsWith('.yaml') ||
            p.endsWith('.yml') ||
            p.endsWith('.gradle') ||
            p.endsWith('.kts') ||
            p.endsWith('.xml'))
        .take(80)
        .toList();

    if (candidateFiles.isEmpty) {
      throw Exception('لا توجد ملفات كود قابلة للإصلاح في هذا المستودع.');
    }

    final locatePrompt = '''
You are a senior Flutter & GitHub Actions engineer.
Given the build failure log and the list of files in the repository, choose the SINGLE file path most responsible for the error.
Return ONLY valid JSON: {"file_path": "<exact path from list>"}

Repository files:
${candidateFiles.join('\n')}

Build error log:
$tail
''';

    final locateRaw = await _callGemini(
      apiKey: apiKey,
      prompt: locatePrompt,
      jsonMode: true,
    );
    final locateJson = _parseJsonObject(locateRaw);
    var targetPath = (locateJson['file_path'] ?? '').toString().trim();

    if (!candidateFiles.contains(targetPath)) {
      final fallback = candidateFiles.firstWhere(
        (p) => p == 'lib/main.dart' || p == 'pubspec.yaml',
        orElse: () => candidateFiles.first,
      );
      targetPath = fallback;
    }

    final fileData = await readFileWithSha(targetPath);
    final originalContent = (fileData['content'] ?? '').toString();
    final fileSha = (fileData['sha'] ?? '').toString();

    final fixPrompt = '''
You are an expert Flutter & GitHub Actions engineer.
Fix the build error in the file below.
Return ONLY valid JSON with these exact keys:
{
  "summary": "شرح قصير بالعربية للخطأ وما تم إصلاحه في سطرين",
  "file_path": "$targetPath",
  "fixed_content": "<COMPLETE corrected file content without markdown fences or omissions>"
}

Build error log:
$tail

Current content of $targetPath:
$originalContent
''';

    final fixRaw = await _callGemini(
      apiKey: apiKey,
      prompt: fixPrompt,
      jsonMode: true,
      timeout: const Duration(seconds: 60),
    );
    final fixJson = _parseJsonObject(fixRaw);
    final fixedContent = (fixJson['fixed_content'] ?? '').toString();
    final summary = (fixJson['summary'] ?? 'تم تجهيز الإصلاح المقترح للملف.').toString();

    if (fixedContent.trim().isEmpty) {
      throw Exception('لم يتمكن الذكاء الاصطناعي من توليد كود الإصلاح.');
    }

    return AiPatchSuggestion(
      summary: summary,
      filePath: targetPath,
      originalContent: originalContent,
      fixedContent: fixedContent,
      fileSha: fileSha,
    );
  }

  /// Generates a complete, build-ready Arabic RTL Flutter project from a user idea.
  static Future<Map<String, Uint8List>> generateFlutterApp({
    required String apiKey,
    required String idea,
    required String appName,
  }) async {
    final safeAppName = appName.trim().isEmpty ? 'تطبيقي الذكي' : appName.trim();
    final prompt = '''
You are an expert Flutter Android developer.
Generate a complete, working, build-ready Arabic RTL Flutter app for the user idea below.

STRICT RULES:
1. Return ONLY valid JSON with this structure:
   {"files": {"pubspec.yaml": "...", "lib/main.dart": "..."}}
   You may include additional files under lib/ if helpful (keep total files concise, 2 to 5 files).
2. In pubspec.yaml:
   - Use environment sdk: '>=3.4.0 <4.0.0'
   - Only use stable standard packages if needed: http: ^1.2.2, shared_preferences: ^2.3.2, google_fonts: ^6.2.1, url_launcher: ^6.3.1
   - Do NOT reference local image/font assets that do not exist.
3. In Dart code:
   - Material 3 modern dark UI, Arabic RTL (Directionality textDirection: TextDirection.rtl).
   - Every button and feature must actually work (no TODO, no placeholder stubs).
   - No deprecated or removed Flutter APIs; verify all imports and syntax carefully.
   - Do NOT include android/, ios/, or test/ files.

App Name: $safeAppName
User Idea: $idea
''';

    final raw = await _callGemini(
      apiKey: apiKey,
      prompt: prompt,
      jsonMode: true,
      timeout: const Duration(seconds: 75),
    );
    final decoded = _parseJsonObject(raw);
    final filesObj = decoded['files'];
    if (filesObj is! Map<String, dynamic> || filesObj.isEmpty) {
      throw Exception('لم يقم الذكاء الاصطناعي بإرجاع ملفات المشروع.');
    }

    final result = <String, Uint8List>{};
    for (final entry in filesObj.entries) {
      final cleanPath = entry.key.replaceAll('\\', '/').replaceFirst(RegExp(r'^/+'), '');
      if (cleanPath.isEmpty || cleanPath.contains('..')) continue;
      final content = (entry.value ?? '').toString();
      result[cleanPath] = Uint8List.fromList(utf8.encode(content));
    }

    if (!result.containsKey('pubspec.yaml') || !result.containsKey('lib/main.dart')) {
      throw Exception('المشروع المُولَّد ينقصه pubspec.yaml أو lib/main.dart. حاول وصف الفكرة بوضوح أكبر.');
    }
    return result;
  }

  /// Edits an existing repository file using a natural-language user instruction.
  static Future<AiPatchSuggestion> proposeFeatureEdit({
    required String apiKey,
    required String instruction,
    required List<String> repoFilePaths,
    required Future<Map<String, dynamic>> Function(String path) readFileWithSha,
  }) async {
    final candidateFiles = repoFilePaths
        .where((p) =>
            p.endsWith('.dart') ||
            p.endsWith('.yaml') ||
            p.endsWith('.yml') ||
            p.endsWith('.kt') ||
            p.endsWith('.xml'))
        .take(80)
        .toList();

    if (candidateFiles.isEmpty) {
      throw Exception('لا توجد ملفات كود قابلة للتعديل في هذا المستودع.');
    }

    final locatePrompt = '''
You are a senior Flutter & Android developer.
Given the user's feature/UI change request and the repository file list, pick the SINGLE most relevant file to modify.
Return ONLY valid JSON: {"file_path": "<exact path from list>"}

Repository files:
${candidateFiles.join('\n')}

User request:
$instruction
''';

    final locateRaw = await _callGemini(
      apiKey: apiKey,
      prompt: locatePrompt,
      jsonMode: true,
    );
    final locateJson = _parseJsonObject(locateRaw);
    var targetPath = (locateJson['file_path'] ?? '').toString().trim();

    if (!candidateFiles.contains(targetPath)) {
      targetPath = candidateFiles.firstWhere(
        (p) => p == 'lib/main.dart',
        orElse: () => candidateFiles.first,
      );
    }

    final fileData = await readFileWithSha(targetPath);
    final originalContent = (fileData['content'] ?? '').toString();
    final fileSha = (fileData['sha'] ?? '').toString();

    final editPrompt = '''
You are an expert Flutter & Android engineer.
Apply the user's requested modification cleanly to the file below without breaking existing functionality or imports.
Return ONLY valid JSON with these exact keys:
{
  "summary": "شرح مختصر بالعربية لما تم تعديله أو إضافته",
  "file_path": "$targetPath",
  "fixed_content": "<COMPLETE updated file content without markdown fences or omissions>"
}

User request:
$instruction

Current content of $targetPath:
$originalContent
''';

    final editRaw = await _callGemini(
      apiKey: apiKey,
      prompt: editPrompt,
      jsonMode: true,
      timeout: const Duration(seconds: 65),
    );
    final editJson = _parseJsonObject(editRaw);
    final fixedContent = (editJson['fixed_content'] ?? '').toString();
    final summary =
        (editJson['summary'] ?? 'تم تجهيز التعديل المطلوب بنجاح.').toString();

    if (fixedContent.trim().isEmpty) {
      throw Exception('لم يرجع الذكاء الاصطناعي محتوى معدّل للملف.');
    }

    return AiPatchSuggestion(
      summary: summary,
      filePath: targetPath,
      originalContent: originalContent,
      fixedContent: fixedContent,
      fileSha: fileSha,
    );
  }

  /// Generates a complete Google Play Store listing + Privacy Policy in Arabic & English.
  static Future<String> generateStoreListing({
    required String apiKey,
    required String appName,
    required String pubspecContent,
    required String mainDartSnippet,
  }) async {
    final snippet = mainDartSnippet.length > 2200
        ? mainDartSnippet.substring(0, 2200)
        : mainDartSnippet;
    final prompt = '''
أنت خبير تسويق ونشر تطبيقات أندرويد على Google Play (ASO).
بناءً على بيانات المشروع التالية، أنشئ ملف نشر كامل وجاهز للنسخ مباشرة بالعربية والإنجليزية يتضمن:
1. اسم التطبيق التسويقي (بحد أقصى 30 حرفاً).
2. الوصف القصير (Short Description - بحد أقصى 80 حرفاً).
3. الوصف الكامل الاحترافي مع نقاط المميزات (Full Description).
4. ملاحظات التحديث (Release Notes).
5. الكلمات المفتاحية المقترحة (Keywords).
6. نموذج سياسة خصوصية مختصر وجاهز (Privacy Policy).

اسم المستودع/التطبيق: $appName
pubspec.yaml:
$pubspecContent

مقتطف من lib/main.dart:
$snippet
''';
    return _callGemini(
      apiKey: apiKey,
      prompt: prompt,
      timeout: const Duration(seconds: 55),
    );
  }

  static Future<String> editCodeWithAi({
    required String apiKey,
    required String filePath,
    required String currentCode,
    required String instruction,
  }) async {
    final prompt = '''
أنت مهندس Flutter وDart وYAML محترف.
عدّل محتوى الملف ($filePath) وفقاً لطلب المستخدم التالي بدقة، وحافظ على سلامة الكود بالكامل دون حذف أي أجزاء غير مطلوبة.
أرجع محتوى الملف الكامل المعدّل فقط دون أي شرح إضافي أو علامات markdown.

طلب التعديل:
$instruction

الكود الحالي:
$currentCode
''';
    var raw = await _callGemini(
      apiKey: apiKey,
      prompt: prompt,
      timeout: const Duration(seconds: 60),
    );
    raw = raw.trim();
    if (raw.startsWith('```')) {
      raw = raw.replaceFirst(RegExp(r'^```[a-zA-Z0-9_]*\s*'), '');
      raw = raw.replaceFirst(RegExp(r'\s*```$'), '');
    }
    return raw.trim();
  }
}
