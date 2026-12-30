import 'dart:convert';
import 'dart:typed_data';
import 'package:http/http.dart' as http;
import '../models/github_models.dart';

class GitHubApiException implements Exception {
  final int statusCode;
  final String message;
  GitHubApiException(this.statusCode, this.message);

  @override
  String toString() => message;
}

class GitHubService {
  static const String _base = 'https://api.github.com';
  final String token;

  GitHubService(this.token);

  Map<String, String> get _headers => {
        'Authorization': 'Bearer $token',
        'Accept': 'application/vnd.github+json',
        'X-GitHub-Api-Version': '2022-11-28',
        'User-Agent': 'AppForge-Pro-Builder',
      };

  dynamic _decode(http.Response res) {
    if (res.statusCode >= 200 && res.statusCode < 300) {
      if (res.body.isEmpty) return {};
      return jsonDecode(res.body);
    }
    String msg = 'خطأ من GitHub (${res.statusCode})';
    try {
      final err = jsonDecode(res.body);
      if (err is Map && err['message'] != null) {
        msg = '${err['message']} (${res.statusCode})';
      }
    } catch (_) {}
    if (res.statusCode == 401) {
      msg = 'الرمز غير صالح أو منتهي الصلاحية. يرجى تسجيل الدخول مجدداً.';
    } else if (res.statusCode == 403) {
      msg = 'الصلاحيات غير كافية (تأكد من تفعيل repo و workflow في الرمز الكلاسيكي).';
    }
    throw GitHubApiException(res.statusCode, msg);
  }

  Future<GitHubUser> getCurrentUser() async {
    final res = await http
        .get(Uri.parse('$_base/user'), headers: _headers)
        .timeout(const Duration(seconds: 20));
    final data = _decode(res) as Map<String, dynamic>;
    final rawScopes = res.headers['x-oauth-scopes'] ?? '';
    final scopes = rawScopes
        .split(',')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
    return GitHubUser.fromJson(data, scopes);
  }

  Future<List<GitHubRepo>> listRepos() async {
    final res = await http
        .get(
          Uri.parse('$_base/user/repos?per_page=100&sort=updated&direction=desc'),
          headers: _headers,
        )
        .timeout(const Duration(seconds: 25));
    final list = _decode(res) as List<dynamic>;
    return list
        .map((e) => GitHubRepo.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<GitHubRepo> createRepo({
    required String name,
    String description = 'Created with AppForge Pro Studio',
    bool isPrivate = false,
  }) async {
    final res = await http
        .post(
          Uri.parse('$_base/user/repos'),
          headers: {..._headers, 'Content-Type': 'application/json'},
          body: jsonEncode({
            'name': name,
            'description': description,
            'private': isPrivate,
            'auto_init': true,
          }),
        )
        .timeout(const Duration(seconds: 25));
    final data = _decode(res) as Map<String, dynamic>;
    return GitHubRepo.fromJson(data);
  }

  Future<List<WorkflowRun>> listWorkflowRuns(String owner, String repo) async {
    final res = await http
        .get(
          Uri.parse('$_base/repos/$owner/$repo/actions/runs?per_page=20'),
          headers: _headers,
        )
        .timeout(const Duration(seconds: 20));
    final data = _decode(res) as Map<String, dynamic>;
    final runs = (data['workflow_runs'] as List<dynamic>? ?? []);
    return runs
        .map((e) => WorkflowRun.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<WorkflowJobInfo?> getPrimaryJob(
      String owner, String repo, int runId) async {
    final res = await http
        .get(
          Uri.parse('$_base/repos/$owner/$repo/actions/runs/$runId/jobs'),
          headers: _headers,
        )
        .timeout(const Duration(seconds: 20));
    final data = _decode(res) as Map<String, dynamic>;
    final jobs = (data['jobs'] as List<dynamic>? ?? []);
    if (jobs.isEmpty) return null;
    final first = jobs.first as Map<String, dynamic>;
    final steps = (first['steps'] as List<dynamic>? ?? [])
        .map((e) => WorkflowJobStep.fromJson(e as Map<String, dynamic>))
        .toList();
    return WorkflowJobInfo(
      jobId: (first['id'] ?? 0) as int,
      name: (first['name'] ?? 'build').toString(),
      status: (first['status'] ?? '').toString(),
      conclusion: (first['conclusion'] ?? '').toString(),
      steps: steps,
    );
  }

  /// Fetches full plain-text build logs for a job (handles GitHub 302 redirect cleanly).
  Future<String> getJobLogs(String owner, String repo, int jobId) async {
    final client = http.Client();
    try {
      final req = http.Request(
        'GET',
        Uri.parse('$_base/repos/$owner/$repo/actions/jobs/$jobId/logs'),
      )
        ..headers.addAll(_headers)
        ..followRedirects = false;
      final streamed = await client.send(req).timeout(const Duration(seconds: 25));
      if (streamed.statusCode == 302 || streamed.statusCode == 301) {
        final loc = streamed.headers['location'];
        if (loc == null || loc.isEmpty) {
          throw GitHubApiException(500, 'تعذر الحصول على رابط سجل الأخطاء.');
        }
        final dl = await http.get(Uri.parse(loc)).timeout(const Duration(seconds: 30));
        if (dl.statusCode >= 200 && dl.statusCode < 300) {
          return utf8.decode(dl.bodyBytes, allowMalformed: true);
        }
        throw GitHubApiException(dl.statusCode, 'فشل جلب سجل البناء (${dl.statusCode}).');
      }
      final bytes = await streamed.stream.toBytes();
      if (streamed.statusCode >= 200 && streamed.statusCode < 300) {
        return utf8.decode(bytes, allowMalformed: true);
      }
      throw GitHubApiException(
          streamed.statusCode, 'السجل غير متاح بعد أو انتهت صلاحيته.');
    } finally {
      client.close();
    }
  }

  Future<void> triggerWorkflow({
    required String owner,
    required String repo,
    required String branch,
    String workflowFile = 'build.yml',
  }) async {
    final res = await http
        .post(
          Uri.parse(
              '$_base/repos/$owner/$repo/actions/workflows/$workflowFile/dispatches'),
          headers: {..._headers, 'Content-Type': 'application/json'},
          body: jsonEncode({'ref': branch}),
        )
        .timeout(const Duration(seconds: 20));
    if (res.statusCode == 404) {
      final wfRes = await http.get(
        Uri.parse('$_base/repos/$owner/$repo/actions/workflows'),
        headers: _headers,
      );
      final wfData = _decode(wfRes) as Map<String, dynamic>;
      final wfs = (wfData['workflows'] as List<dynamic>? ?? []);
      if (wfs.isEmpty) {
        throw GitHubApiException(
            404, 'لا يوجد ملف بناء داخل .github/workflows/ في هذا المستودع.');
      }
      final wfId = wfs.first['id'];
      final retry = await http.post(
        Uri.parse('$_base/repos/$owner/$repo/actions/workflows/$wfId/dispatches'),
        headers: {..._headers, 'Content-Type': 'application/json'},
        body: jsonEncode({'ref': branch}),
      );
      _decode(retry);
      return;
    }
    _decode(res);
  }

  Future<void> cancelRun(String owner, String repo, int runId) async {
    final res = await http
        .post(
          Uri.parse('$_base/repos/$owner/$repo/actions/runs/$runId/cancel'),
          headers: _headers,
        )
        .timeout(const Duration(seconds: 20));
    _decode(res);
  }

  Future<void> rerunWorkflow(String owner, String repo, int runId) async {
    final res = await http
        .post(
          Uri.parse('$_base/repos/$owner/$repo/actions/runs/$runId/rerun'),
          headers: _headers,
        )
        .timeout(const Duration(seconds: 20));
    _decode(res);
  }

  Future<List<BuildArtifact>> listArtifacts(
      String owner, String repo, int runId) async {
    final res = await http
        .get(
          Uri.parse('$_base/repos/$owner/$repo/actions/runs/$runId/artifacts'),
          headers: _headers,
        )
        .timeout(const Duration(seconds: 20));
    final data = _decode(res) as Map<String, dynamic>;
    final list = (data['artifacts'] as List<dynamic>? ?? []);
    return list
        .map((e) => BuildArtifact.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<Uint8List> downloadArtifactBytes(
    String downloadUrl, {
    void Function(int received, int total)? onProgress,
  }) async {
    final client = http.Client();
    try {
      final req = http.Request('GET', Uri.parse(downloadUrl))
        ..headers.addAll(_headers)
        ..followRedirects = false;
      final streamed =
          await client.send(req).timeout(const Duration(seconds: 30));
      http.StreamedResponse target = streamed;
      if (streamed.statusCode == 302 || streamed.statusCode == 301) {
        final loc = streamed.headers['location'];
        if (loc == null || loc.isEmpty) {
          throw GitHubApiException(500, 'تعذر الحصول على رابط التحميل المؤقت.');
        }
        final dlReq = http.Request('GET', Uri.parse(loc));
        target = await client.send(dlReq).timeout(const Duration(minutes: 4));
      }
      if (target.statusCode < 200 || target.statusCode >= 300) {
        throw GitHubApiException(
            target.statusCode, 'فشل تنزيل حزمة البناء (${target.statusCode}).');
      }
      final total = target.contentLength ?? 0;
      final builder = BytesBuilder(copy: false);
      int received = 0;
      await for (final chunk in target.stream) {
        builder.add(chunk);
        received += chunk.length;
        onProgress?.call(received, total);
      }
      return builder.takeBytes();
    } finally {
      client.close();
    }
  }

  Future<List<BuildArtifact>> listRepoArtifacts(
      String owner, String repo) async {
    final res = await http
        .get(
          Uri.parse('$_base/repos/$owner/$repo/actions/artifacts?per_page=100'),
          headers: _headers,
        )
        .timeout(const Duration(seconds: 25));
    final data = _decode(res) as Map<String, dynamic>;
    final list = (data['artifacts'] as List<dynamic>? ?? []);
    return list
        .map((e) => BuildArtifact.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<void> deleteArtifact(String owner, String repo, int artifactId) async {
    final res = await http
        .delete(
          Uri.parse('$_base/repos/$owner/$repo/actions/artifacts/$artifactId'),
          headers: _headers,
        )
        .timeout(const Duration(seconds: 20));
    if (res.statusCode == 204 || (res.statusCode >= 200 && res.statusCode < 300)) {
      return;
    }
    _decode(res);
  }

  Future<void> deleteRepository(String owner, String repo) async {
    final res = await http
        .delete(
          Uri.parse('$_base/repos/$owner/$repo'),
          headers: _headers,
        )
        .timeout(const Duration(seconds: 25));
    if (res.statusCode == 204 || (res.statusCode >= 200 && res.statusCode < 300)) {
      return;
    }
    if (res.statusCode == 403) {
      throw GitHubApiException(
        403,
        'حذف المستودع يتطلب صلاحية delete_repo. سجّل الخروج ثم أعد الدخول لمنح الصلاحية.',
      );
    }
    _decode(res);
  }

  Future<List<RepoTreeItem>> listRepoFiles(
      String owner, String repo, String branch) async {
    final res = await http
        .get(
          Uri.parse('$_base/repos/$owner/$repo/git/trees/$branch?recursive=1'),
          headers: _headers,
        )
        .timeout(const Duration(seconds: 25));
    final data = _decode(res) as Map<String, dynamic>;
    final tree = (data['tree'] as List<dynamic>? ?? []);
    return tree
        .map((e) => RepoTreeItem.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<Map<String, dynamic>> getFileContent(
      String owner, String repo, String path, String branch) async {
    final res = await http
        .get(
          Uri.parse('$_base/repos/$owner/$repo/contents/$path?ref=$branch'),
          headers: _headers,
        )
        .timeout(const Duration(seconds: 20));
    final data = _decode(res) as Map<String, dynamic>;
    final rawB64 = (data['content'] ?? '').toString().replaceAll('\n', '');
    final decoded = utf8.decode(base64Decode(rawB64), allowMalformed: true);
    return {
      'sha': (data['sha'] ?? '').toString(),
      'content': decoded,
      'size': (data['size'] ?? 0) as int,
    };
  }

  Future<void> putFileContent({
    required String owner,
    required String repo,
    required String path,
    required String content,
    required String branch,
    required String commitMessage,
    String? existingSha,
  }) async {
    final body = <String, dynamic>{
      'message': commitMessage,
      'content': base64Encode(utf8.encode(content)),
      'branch': branch,
    };
    if (existingSha != null && existingSha.isNotEmpty) {
      body['sha'] = existingSha;
    }
    final res = await http
        .put(
          Uri.parse('$_base/repos/$owner/$repo/contents/$path'),
          headers: {..._headers, 'Content-Type': 'application/json'},
          body: jsonEncode(body),
        )
        .timeout(const Duration(seconds: 25));
    _decode(res);
  }

  Future<void> deleteFile({
    required String owner,
    required String repo,
    required String path,
    required String sha,
    required String branch,
  }) async {
    final res = await http
        .delete(
          Uri.parse('$_base/repos/$owner/$repo/contents/$path'),
          headers: {..._headers, 'Content-Type': 'application/json'},
          body: jsonEncode({
            'message': 'AppForge: delete $path',
            'sha': sha,
            'branch': branch,
          }),
        )
        .timeout(const Duration(seconds: 20));
    _decode(res);
  }

  Future<void> pushFilesAtomic({
    required String owner,
    required String repo,
    required String branch,
    required Map<String, Uint8List> files,
    required String commitMessage,
    void Function(String status, double progress)? onProgress,
  }) async {
    onProgress?.call('جاري قراءة الفرع ($branch)...', 0.05);

    Map<String, dynamic>? refData;
    for (int attempt = 0; attempt < 4; attempt++) {
      final refRes = await http
          .get(
            Uri.parse('$_base/repos/$owner/$repo/git/ref/heads/$branch'),
            headers: _headers,
          )
          .timeout(const Duration(seconds: 20));
      if (refRes.statusCode == 200) {
        refData = jsonDecode(refRes.body) as Map<String, dynamic>;
        break;
      }
      if (attempt < 3) {
        await Future.delayed(const Duration(milliseconds: 1500));
      } else {
        _decode(refRes);
      }
    }

    final baseCommitSha = (refData!['object']['sha'] ?? '').toString();
    final commitRes = await http
        .get(
          Uri.parse('$_base/repos/$owner/$repo/git/commits/$baseCommitSha'),
          headers: _headers,
        )
        .timeout(const Duration(seconds: 20));
    final commitData = _decode(commitRes) as Map<String, dynamic>;
    final baseTreeSha = (commitData['tree']['sha'] ?? '').toString();

    final treeEntries = <Map<String, dynamic>>[];
    final entries = files.entries.toList();
    for (int i = 0; i < entries.length; i++) {
      final entry = entries[i];
      final ratio = 0.1 + (0.75 * (i + 1) / entries.length);
      onProgress?.call(
        'جاري رفع الملفات (${i + 1} / ${entries.length}): ${entry.key}',
        ratio,
      );

      final blobRes = await http
          .post(
            Uri.parse('$_base/repos/$owner/$repo/git/blobs'),
            headers: {..._headers, 'Content-Type': 'application/json'},
            body: jsonEncode({
              'content': base64Encode(entry.value),
              'encoding': 'base64',
            }),
          )
          .timeout(const Duration(seconds: 30));
      final blobData = _decode(blobRes) as Map<String, dynamic>;
      treeEntries.add({
        'path': entry.key,
        'mode': '100644',
        'type': 'blob',
        'sha': blobData['sha'],
      });
    }

    onProgress?.call('جاري بناء شجرة المشروع...', 0.88);
    final treeRes = await http
        .post(
          Uri.parse('$_base/repos/$owner/$repo/git/trees'),
          headers: {..._headers, 'Content-Type': 'application/json'},
          body: jsonEncode({
            'base_tree': baseTreeSha,
            'tree': treeEntries,
          }),
        )
        .timeout(const Duration(seconds: 30));
    final newTreeSha = (_decode(treeRes) as Map<String, dynamic>)['sha'];

    onProgress?.call('جاري إنشاء الالتزام (Commit)...', 0.94);
    final newCommitRes = await http
        .post(
          Uri.parse('$_base/repos/$owner/$repo/git/commits'),
          headers: {..._headers, 'Content-Type': 'application/json'},
          body: jsonEncode({
            'message': commitMessage,
            'tree': newTreeSha,
            'parents': [baseCommitSha],
          }),
        )
        .timeout(const Duration(seconds: 25));
    final newCommitSha = (_decode(newCommitRes) as Map<String, dynamic>)['sha'];

    onProgress?.call('جاري تحديث الفرع وتشغيل البناء...', 0.98);
    final updateRefRes = await http
        .patch(
          Uri.parse('$_base/repos/$owner/$repo/git/refs/heads/$branch'),
          headers: {..._headers, 'Content-Type': 'application/json'},
          body: jsonEncode({'sha': newCommitSha, 'force': false}),
        )
        .timeout(const Duration(seconds: 20));
    _decode(updateRefRes);
    onProgress?.call('تم الرفع بنجاح! بدأ البناء تلقائياً.', 1.0);
  }

  Future<List<GitHubRelease>> listReleases(String owner, String repo) async {
    final res = await http
        .get(
          Uri.parse('$_base/repos/$owner/$repo/releases?per_page=10'),
          headers: _headers,
        )
        .timeout(const Duration(seconds: 20));
    final list = _decode(res) as List<dynamic>;
    return list
        .map((e) => GitHubRelease.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<List<RepoCommit>> listCommits(
      String owner, String repo, String branch) async {
    final res = await http
        .get(
          Uri.parse(
              '$_base/repos/$owner/$repo/commits?sha=$branch&per_page=25'),
          headers: _headers,
        )
        .timeout(const Duration(seconds: 20));
    final list = _decode(res) as List<dynamic>;
    return list
        .map((e) => RepoCommit.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<List<CodeSearchHit>> searchCodeInRepo(
      String owner, String repo, String query) async {
    final q = Uri.encodeQueryComponent('$query repo:$owner/$repo');
    final res = await http
        .get(
          Uri.parse('$_base/search/code?q=$q&per_page=25'),
          headers: _headers,
        )
        .timeout(const Duration(seconds: 20));
    final data = _decode(res) as Map<String, dynamic>;
    final items = (data['items'] as List<dynamic>? ?? []);
    return items
        .map((e) => CodeSearchHit.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  static ({String owner, String repo}) parseGitHubUrl(String rawInput) {
    var s = rawInput.trim();
    s = s.replaceFirst(RegExp(r'^https?://', caseSensitive: false), '');
    s = s.replaceFirst(RegExp(r'^(www\.)?github\.com/', caseSensitive: false), '');
    s = s.replaceAll(RegExp(r'\.git$', caseSensitive: false), '');
    final segments = s.split('/').where((e) => e.trim().isNotEmpty).toList();
    if (segments.length < 2) {
      throw GitHubApiException(
        400,
        'رابط GitHub غير صالح. الصيغة الصحيحة: https://github.com/owner/repo',
      );
    }
    return (owner: segments[0].trim(), repo: segments[1].trim());
  }

  /// Downloads any public (or accessible private) GitHub repo as a ZIP archive.
  Future<Uint8List> downloadRepoZipFromUrl(String repoUrl) async {
    final parsed = parseGitHubUrl(repoUrl);
    final infoRes = await http
        .get(
          Uri.parse('$_base/repos/${parsed.owner}/${parsed.repo}'),
          headers: _headers,
        )
        .timeout(const Duration(seconds: 20));
    final info = _decode(infoRes) as Map<String, dynamic>;
    final branch = (info['default_branch'] ?? 'main').toString();

    final client = http.Client();
    try {
      final req = http.Request(
        'GET',
        Uri.parse('$_base/repos/${parsed.owner}/${parsed.repo}/zipball/$branch'),
      )
        ..headers.addAll(_headers)
        ..followRedirects = false;
      final streamed = await client.send(req).timeout(const Duration(seconds: 30));
      if (streamed.statusCode == 302 || streamed.statusCode == 301) {
        final loc = streamed.headers['location'];
        if (loc == null || loc.isEmpty) {
          throw GitHubApiException(500, 'تعذر الحصول على رابط تحميل المستودع.');
        }
        final dlRes = await http
            .get(Uri.parse(loc))
            .timeout(const Duration(minutes: 2));
        if (dlRes.statusCode >= 200 && dlRes.statusCode < 300) {
          return dlRes.bodyBytes;
        }
        throw GitHubApiException(
            dlRes.statusCode, 'فشل تنزيل ملفات المستودع (${dlRes.statusCode}).');
      }
      final bytes = await streamed.stream.toBytes();
      if (streamed.statusCode >= 200 && streamed.statusCode < 300) {
        return bytes;
      }
      throw GitHubApiException(
          streamed.statusCode, 'تعذر استيراد المستودع (${streamed.statusCode}).');
    } finally {
      client.close();
    }
  }

  Future<List<String>> listBranches(String owner, String repo) async {
    final res = await http
        .get(
          Uri.parse('$_base/repos/$owner/$repo/branches?per_page=30'),
          headers: _headers,
        )
        .timeout(const Duration(seconds: 20));
    final list = _decode(res) as List<dynamic>;
    return list
        .map((e) => ((e as Map<String, dynamic>)['name'] ?? '').toString())
        .where((name) => name.isNotEmpty)
        .toList();
  }

  Future<void> createBranch({
    required String owner,
    required String repo,
    required String newBranchName,
    required String fromBranch,
  }) async {
    final refRes = await http
        .get(
          Uri.parse('$_base/repos/$owner/$repo/git/ref/heads/$fromBranch'),
          headers: _headers,
        )
        .timeout(const Duration(seconds: 20));
    final refData = _decode(refRes) as Map<String, dynamic>;
    final sha = (refData['object']?['sha'] ?? '').toString();
    if (sha.isEmpty) {
      throw GitHubApiException(404, 'تعذر قراءة الفرع الأساسي $fromBranch.');
    }
    final createRes = await http
        .post(
          Uri.parse('$_base/repos/$owner/$repo/git/refs'),
          headers: {..._headers, 'Content-Type': 'application/json'},
          body: jsonEncode({
            'ref': 'refs/heads/$newBranchName',
            'sha': sha,
          }),
        )
        .timeout(const Duration(seconds: 20));
    _decode(createRes);
  }

  Future<List<Map<String, String>>> listRepoSecrets(
      String owner, String repo) async {
    final res = await http
        .get(
          Uri.parse('$_base/repos/$owner/$repo/actions/secrets?per_page=100'),
          headers: _headers,
        )
        .timeout(const Duration(seconds: 20));
    final data = _decode(res) as Map<String, dynamic>;
    final list = (data['secrets'] as List<dynamic>? ?? []);
    return list.whereType<Map<String, dynamic>>().map((s) {
      return {
        'name': (s['name'] ?? '').toString(),
        'updated_at': (s['updated_at'] ?? '').toString(),
      };
    }).toList();
  }

  Future<void> deleteRepoSecret(
      String owner, String repo, String secretName) async {
    final res = await http
        .delete(
          Uri.parse('$_base/repos/$owner/$repo/actions/secrets/$secretName'),
          headers: _headers,
        )
        .timeout(const Duration(seconds: 20));
    if (res.statusCode == 204 || (res.statusCode >= 200 && res.statusCode < 300)) {
      return;
    }
    _decode(res);
  }

  Future<GitHubRepo> forkRepository(String owner, String repo) async {
    final res = await http
        .post(
          Uri.parse('$_base/repos/$owner/$repo/forks'),
          headers: _headers,
        )
        .timeout(const Duration(seconds: 25));
    final data = _decode(res) as Map<String, dynamic>;
    return GitHubRepo.fromJson(data);
  }

  Future<GitHubRepo> toggleRepoPrivacy(
      String owner, String repo, bool isPrivate) async {
    final res = await http
        .patch(
          Uri.parse('$_base/repos/$owner/$repo'),
          headers: {..._headers, 'Content-Type': 'application/json'},
          body: jsonEncode({'private': isPrivate}),
        )
        .timeout(const Duration(seconds: 20));
    final data = _decode(res) as Map<String, dynamic>;
    return GitHubRepo.fromJson(data);
  }

  Future<List<Map<String, dynamic>>> listIssues(
      String owner, String repo) async {
    final res = await http
        .get(
          Uri.parse('$_base/repos/$owner/$repo/issues?state=all&per_page=40'),
          headers: _headers,
        )
        .timeout(const Duration(seconds: 20));
    final list = _decode(res) as List<dynamic>;
    return list
        .whereType<Map<String, dynamic>>()
        .where((e) => e['pull_request'] == null)
        .toList();
  }

  Future<void> createIssue({
    required String owner,
    required String repo,
    required String title,
    String body = '',
  }) async {
    final res = await http
        .post(
          Uri.parse('$_base/repos/$owner/$repo/issues'),
          headers: {..._headers, 'Content-Type': 'application/json'},
          body: jsonEncode({'title': title, 'body': body}),
        )
        .timeout(const Duration(seconds: 20));
    _decode(res);
  }

  Future<void> setIssueState({
    required String owner,
    required String repo,
    required int issueNumber,
    required String state,
  }) async {
    final res = await http
        .patch(
          Uri.parse('$_base/repos/$owner/$repo/issues/$issueNumber'),
          headers: {..._headers, 'Content-Type': 'application/json'},
          body: jsonEncode({'state': state}),
        )
        .timeout(const Duration(seconds: 20));
    _decode(res);
  }

  Future<Uint8List> downloadRepoArchiveZip(
      String owner, String repo, String branch) async {
    final client = http.Client();
    try {
      final req = http.Request(
        'GET',
        Uri.parse('$_base/repos/$owner/$repo/zipball/$branch'),
      )
        ..headers.addAll(_headers)
        ..followRedirects = false;
      final streamed =
          await client.send(req).timeout(const Duration(seconds: 30));
      if (streamed.statusCode == 302 || streamed.statusCode == 301) {
        final loc = streamed.headers['location'];
        if (loc == null || loc.isEmpty) {
          throw GitHubApiException(500, 'تعذر الحصول على رابط النسخة الاحتياطية.');
        }
        final dlRes = await http
            .get(Uri.parse(loc))
            .timeout(const Duration(minutes: 2));
        if (dlRes.statusCode >= 200 && dlRes.statusCode < 300) {
          return dlRes.bodyBytes;
        }
        throw GitHubApiException(
            dlRes.statusCode, 'فشل تنزيل النسخة الاحتياطية (${dlRes.statusCode}).');
      }
      final bytes = await streamed.stream.toBytes();
      if (streamed.statusCode >= 200 && streamed.statusCode < 300) {
        return bytes;
      }
      throw GitHubApiException(
          streamed.statusCode, 'تعذر تنزيل النسخة الاحتياطية (${streamed.statusCode}).');
    } finally {
      client.close();
    }
  }

  static Future<void> sendWebhookNotification({
    required String webhookUrl,
    required String message,
  }) async {
    final clean = webhookUrl.trim();
    if (clean.isEmpty) return;
    try {
      final isDiscord = clean.contains('discord.com/api/webhooks') ||
          clean.contains('discordapp.com/api/webhooks');
      final payload = isDiscord ? {'content': message} : {'text': message};
      await http
          .post(
            Uri.parse(clean),
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode(payload),
          )
          .timeout(const Duration(seconds: 12));
    } catch (_) {}
  }

  Future<List<GitCommitFileDiff>> getCommitDetails(
      String owner, String repo, String sha) async {
    final res = await http
        .get(
          Uri.parse('$_base/repos/$owner/$repo/commits/$sha'),
          headers: _headers,
        )
        .timeout(const Duration(seconds: 25));
    final data = _decode(res) as Map<String, dynamic>;
    final files = (data['files'] as List<dynamic>? ?? []);
    return files
        .map((e) => GitCommitFileDiff.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<String> getFileAtRef(
      String owner, String repo, String path, String ref) async {
    final encodedPath = path.split('/').map(Uri.encodeComponent).join('/');
    final res = await http
        .get(
          Uri.parse('$_base/repos/$owner/$repo/contents/$encodedPath?ref=$ref'),
          headers: _headers,
        )
        .timeout(const Duration(seconds: 20));
    final data = _decode(res) as Map<String, dynamic>;
    final rawB64 = (data['content'] ?? '').toString().replaceAll('\n', '');
    return utf8.decode(base64Decode(rawB64), allowMalformed: true);
  }

  Future<List<GitHubPullRequest>> listPullRequests(
    String owner,
    String repo, {
    String state = 'open',
  }) async {
    final res = await http
        .get(
          Uri.parse('$_base/repos/$owner/$repo/pulls?state=$state&per_page=30'),
          headers: _headers,
        )
        .timeout(const Duration(seconds: 20));
    final data = _decode(res) as List<dynamic>;
    return data
        .map((e) => GitHubPullRequest.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<GitHubPullRequest> createPullRequest({
    required String owner,
    required String repo,
    required String title,
    required String head,
    required String base,
    String body = '',
  }) async {
    final res = await http
        .post(
          Uri.parse('$_base/repos/$owner/$repo/pulls'),
          headers: {..._headers, 'Content-Type': 'application/json'},
          body: jsonEncode({
            'title': title,
            'head': head,
            'base': base,
            'body': body,
          }),
        )
        .timeout(const Duration(seconds: 25));
    final data = _decode(res) as Map<String, dynamic>;
    return GitHubPullRequest.fromJson(data);
  }

  Future<void> mergePullRequest({
    required String owner,
    required String repo,
    required int number,
  }) async {
    final res = await http
        .put(
          Uri.parse('$_base/repos/$owner/$repo/pulls/$number/merge'),
          headers: {..._headers, 'Content-Type': 'application/json'},
          body: jsonEncode({
            'commit_title': 'Merge PR $number via AppForge Pro',
            'merge_method': 'merge',
          }),
        )
        .timeout(const Duration(seconds: 25));
    _decode(res);
  }
}
