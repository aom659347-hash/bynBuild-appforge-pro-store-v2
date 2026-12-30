class GitHubUser {
  final String login;
  final String name;
  final String avatarUrl;
  final int publicRepos;
  final int privateRepos;
  final List<String> scopes;

  const GitHubUser({
    required this.login,
    required this.name,
    required this.avatarUrl,
    required this.publicRepos,
    required this.privateRepos,
    required this.scopes,
  });

  bool get hasRepoAndWorkflow =>
      scopes.isEmpty || (scopes.contains('repo') && scopes.contains('workflow'));

  factory GitHubUser.fromJson(
      Map<String, dynamic> json, List<String> scopes) {
    return GitHubUser(
      login: (json['login'] ?? '').toString(),
      name: (json['name'] ?? json['login'] ?? '').toString(),
      avatarUrl: (json['avatar_url'] ?? '').toString(),
      publicRepos: (json['public_repos'] ?? 0) as int,
      privateRepos: (json['total_private_repos'] ?? 0) as int,
      scopes: scopes,
    );
  }
}

class GitHubRepo {
  final int id;
  final String name;
  final String fullName;
  final String owner;
  final String defaultBranch;
  final bool isPrivate;
  final String description;
  final String updatedAt;
  final String htmlUrl;

  const GitHubRepo({
    required this.id,
    required this.name,
    required this.fullName,
    required this.owner,
    required this.defaultBranch,
    required this.isPrivate,
    required this.description,
    required this.updatedAt,
    required this.htmlUrl,
  });

  factory GitHubRepo.fromJson(Map<String, dynamic> json) {
    final ownerMap = json['owner'] as Map<String, dynamic>? ?? {};
    return GitHubRepo(
      id: (json['id'] ?? 0) as int,
      name: (json['name'] ?? '').toString(),
      fullName: (json['full_name'] ?? '').toString(),
      owner: (ownerMap['login'] ?? '').toString(),
      defaultBranch: (json['default_branch'] ?? 'main').toString(),
      isPrivate: (json['private'] ?? false) as bool,
      description: (json['description'] ?? '').toString(),
      updatedAt: (json['updated_at'] ?? '').toString(),
      htmlUrl: (json['html_url'] ?? '').toString(),
    );
  }
}

class WorkflowRun {
  final int id;
  final String name;
  final String status;
  final String conclusion;
  final String headBranch;
  final String createdAt;
  final String htmlUrl;
  final int runNumber;

  const WorkflowRun({
    required this.id,
    required this.name,
    required this.status,
    required this.conclusion,
    required this.headBranch,
    required this.createdAt,
    required this.htmlUrl,
    required this.runNumber,
  });

  bool get isActive =>
      status == 'queued' || status == 'in_progress' || status == 'waiting';
  bool get isSuccess => status == 'completed' && conclusion == 'success';
  bool get isFailure =>
      status == 'completed' &&
      (conclusion == 'failure' || conclusion == 'timed_out');

  factory WorkflowRun.fromJson(Map<String, dynamic> json) {
    return WorkflowRun(
      id: (json['id'] ?? 0) as int,
      name: (json['name'] ?? 'Build Workflow').toString(),
      status: (json['status'] ?? 'unknown').toString(),
      conclusion: (json['conclusion'] ?? '').toString(),
      headBranch: (json['head_branch'] ?? 'main').toString(),
      createdAt: (json['created_at'] ?? '').toString(),
      htmlUrl: (json['html_url'] ?? '').toString(),
      runNumber: (json['run_number'] ?? 0) as int,
    );
  }
}

class WorkflowJobStep {
  final String name;
  final String status;
  final String conclusion;
  final int number;

  const WorkflowJobStep({
    required this.name,
    required this.status,
    required this.conclusion,
    required this.number,
  });

  factory WorkflowJobStep.fromJson(Map<String, dynamic> json) {
    return WorkflowJobStep(
      name: (json['name'] ?? '').toString(),
      status: (json['status'] ?? '').toString(),
      conclusion: (json['conclusion'] ?? '').toString(),
      number: (json['number'] ?? 0) as int,
    );
  }
}

class WorkflowJobInfo {
  final int jobId;
  final String name;
  final String status;
  final String conclusion;
  final List<WorkflowJobStep> steps;

  const WorkflowJobInfo({
    required this.jobId,
    required this.name,
    required this.status,
    required this.conclusion,
    required this.steps,
  });
}

class BuildArtifact {
  final int id;
  final String name;
  final int sizeInBytes;
  final bool expired;
  final String archiveDownloadUrl;

  const BuildArtifact({
    required this.id,
    required this.name,
    required this.sizeInBytes,
    required this.expired,
    required this.archiveDownloadUrl,
  });

  String get formattedSize {
    if (sizeInBytes < 1024) return '$sizeInBytes B';
    if (sizeInBytes < 1024 * 1024) {
      return '${(sizeInBytes / 1024).toStringAsFixed(1)} KB';
    }
    return '${(sizeInBytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  factory BuildArtifact.fromJson(Map<String, dynamic> json) {
    return BuildArtifact(
      id: (json['id'] ?? 0) as int,
      name: (json['name'] ?? '').toString(),
      sizeInBytes: (json['size_in_bytes'] ?? 0) as int,
      expired: (json['expired'] ?? false) as bool,
      archiveDownloadUrl: (json['archive_download_url'] ?? '').toString(),
    );
  }
}

class GitHubRelease {
  final String tagName;
  final String name;
  final String htmlUrl;
  final String publishedAt;
  final String directApkUrl;

  const GitHubRelease({
    required this.tagName,
    required this.name,
    required this.htmlUrl,
    required this.publishedAt,
    required this.directApkUrl,
  });

  factory GitHubRelease.fromJson(Map<String, dynamic> json) {
    final assets = (json['assets'] as List<dynamic>? ?? []);
    String apkUrl = '';
    for (final a in assets) {
      final m = a as Map<String, dynamic>;
      final n = (m['name'] ?? '').toString().toLowerCase();
      if (n.endsWith('.apk')) {
        apkUrl = (m['browser_download_url'] ?? '').toString();
        break;
      }
    }
    if (apkUrl.isEmpty && assets.isNotEmpty) {
      apkUrl = ((assets.first as Map<String, dynamic>)['browser_download_url'] ?? '')
          .toString();
    }
    return GitHubRelease(
      tagName: (json['tag_name'] ?? '').toString(),
      name: (json['name'] ?? json['tag_name'] ?? 'Release').toString(),
      htmlUrl: (json['html_url'] ?? '').toString(),
      publishedAt: (json['published_at'] ?? '').toString(),
      directApkUrl: apkUrl,
    );
  }
}

class RepoCommit {
  final String sha;
  final String message;
  final String author;
  final String date;

  const RepoCommit({
    required this.sha,
    required this.message,
    required this.author,
    required this.date,
  });

  String get shortSha => sha.length >= 7 ? sha.substring(0, 7) : sha;

  factory RepoCommit.fromJson(Map<String, dynamic> json) {
    final commit = json['commit'] as Map<String, dynamic>? ?? {};
    final authorMap = commit['author'] as Map<String, dynamic>? ?? {};
    final rawDate = (authorMap['date'] ?? '').toString();
    return RepoCommit(
      sha: (json['sha'] ?? '').toString(),
      message: (commit['message'] ?? '').toString().split('\n').first,
      author: (authorMap['name'] ?? 'Unknown').toString(),
      date: rawDate.length >= 16 ? rawDate.substring(0, 16).replaceAll('T', ' ') : rawDate,
    );
  }
}

class CodeSearchHit {
  final String path;
  final String name;
  final String sha;

  const CodeSearchHit({
    required this.path,
    required this.name,
    required this.sha,
  });

  factory CodeSearchHit.fromJson(Map<String, dynamic> json) {
    return CodeSearchHit(
      path: (json['path'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
      sha: (json['sha'] ?? '').toString(),
    );
  }
}

class RepoTreeItem {
  final String path;
  final String type;
  final String sha;
  final int size;

  const RepoTreeItem({
    required this.path,
    required this.type,
    required this.sha,
    required this.size,
  });

  bool get isDir => type == 'tree';

  factory RepoTreeItem.fromJson(Map<String, dynamic> json) {
    return RepoTreeItem(
      path: (json['path'] ?? '').toString(),
      type: (json['type'] ?? 'blob').toString(),
      sha: (json['sha'] ?? '').toString(),
      size: (json['size'] ?? 0) as int,
    );
  }
}

class SavedBuildRecord {
  final String id;
  final String fileName;
  final String filePath;
  final String repoName;
  final int sizeBytes;
  final String savedAt;

  const SavedBuildRecord({
    required this.id,
    required this.fileName,
    required this.filePath,
    required this.repoName,
    required this.sizeBytes,
    required this.savedAt,
  });

  bool get isAab => fileName.toLowerCase().endsWith('.aab');

  String get formattedSize {
    if (sizeBytes < 1024 * 1024) {
      return '${(sizeBytes / 1024).toStringAsFixed(1)} KB';
    }
    return '${(sizeBytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'fileName': fileName,
        'filePath': filePath,
        'repoName': repoName,
        'sizeBytes': sizeBytes,
        'savedAt': savedAt,
      };

  factory SavedBuildRecord.fromJson(Map<String, dynamic> json) {
    return SavedBuildRecord(
      id: (json['id'] ?? '').toString(),
      fileName: (json['fileName'] ?? '').toString(),
      filePath: (json['filePath'] ?? '').toString(),
      repoName: (json['repoName'] ?? '').toString(),
      sizeBytes: (json['sizeBytes'] ?? 0) as int,
      savedAt: (json['savedAt'] ?? '').toString(),
    );
  }
}

enum BuildOutputFormat {
  apkOnly,
  apkSplitAbi,
  aabOnly,
  both,
}

enum ProjectSourceMode {
  zipUpload,
  aiGenerator,
  githubUrl,
  templateWebView,
  templateAdhkar,
  templateStore,
  templateTasks,
  templateNews,
  templateLinks,
  templateGame,
  templateRadio,
}

class AiPatchSuggestion {
  final String summary;
  final String filePath;
  final String originalContent;
  final String fixedContent;
  final String fileSha;

  const AiPatchSuggestion({
    required this.summary,
    required this.filePath,
    required this.originalContent,
    required this.fixedContent,
    required this.fileSha,
  });
}

class PreBuildConfig {
  final String appLabel;
  final String packageId;
  final String versionName;
  final int versionCode;
  final BuildOutputFormat outputFormat;
  final bool autoInjectWorkflow;
  final String splashHexColor;
  final bool showIconOnSplash;
  final bool publishDirectRelease;
  final bool autoIncrementVersion;
  final String admobAppId;
  final String apiBaseUrl;
  final List<String> androidPermissions;
  final Map<String, String> extraPackages;

  const PreBuildConfig({
    required this.appLabel,
    required this.packageId,
    required this.versionName,
    required this.versionCode,
    required this.outputFormat,
    required this.autoInjectWorkflow,
    this.splashHexColor = '#07101E',
    this.showIconOnSplash = true,
    this.publishDirectRelease = true,
    this.autoIncrementVersion = true,
    this.admobAppId = '',
    this.apiBaseUrl = '',
    this.androidPermissions = const ['INTERNET'],
    this.extraPackages = const {},
  });
}


class GitCommitFileDiff {
  final String filename;
  final String status;
  final int additions;
  final int deletions;
  final String patch;

  const GitCommitFileDiff({
    required this.filename,
    required this.status,
    required this.additions,
    required this.deletions,
    required this.patch,
  });

  factory GitCommitFileDiff.fromJson(Map<String, dynamic> json) {
    return GitCommitFileDiff(
      filename: (json['filename'] ?? '').toString(),
      status: (json['status'] ?? 'modified').toString(),
      additions: (json['additions'] ?? 0) as int,
      deletions: (json['deletions'] ?? 0) as int,
      patch: (json['patch'] ?? '').toString(),
    );
  }
}

class GitHubPullRequest {
  final int number;
  final String title;
  final String state;
  final String headRef;
  final String baseRef;
  final String author;
  final String createdAt;
  final String htmlUrl;
  final bool merged;

  const GitHubPullRequest({
    required this.number,
    required this.title,
    required this.state,
    required this.headRef,
    required this.baseRef,
    required this.author,
    required this.createdAt,
    required this.htmlUrl,
    required this.merged,
  });

  factory GitHubPullRequest.fromJson(Map<String, dynamic> json) {
    final head = json['head'] as Map<String, dynamic>? ?? {};
    final base = json['base'] as Map<String, dynamic>? ?? {};
    final user = json['user'] as Map<String, dynamic>? ?? {};
    return GitHubPullRequest(
      number: (json['number'] ?? 0) as int,
      title: (json['title'] ?? '').toString(),
      state: (json['state'] ?? 'open').toString(),
      headRef: (head['ref'] ?? '').toString(),
      baseRef: (base['ref'] ?? '').toString(),
      author: (user['login'] ?? '').toString(),
      createdAt: (json['created_at'] ?? '').toString(),
      htmlUrl: (json['html_url'] ?? '').toString(),
      merged: json['merged_at'] != null,
    );
  }
}
