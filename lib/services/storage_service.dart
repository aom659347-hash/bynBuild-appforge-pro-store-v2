import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/github_models.dart';

class StorageService {
  static const _kToken = 'appforge_gh_token';
  static const _kLogin = 'appforge_gh_login';
  static const _kName = 'appforge_gh_name';
  static const _kAvatar = 'appforge_gh_avatar';
  static const _kSavedBuilds = 'appforge_saved_builds_v1';
  static const _kGeminiKey = 'appforge_gemini_api_key';
  static const _kPinnedRepos = 'appforge_pinned_repos_v1';
  static const _kOAuthClientId = 'appforge_github_oauth_client_id';
  static const _kOAuthClientSecret = 'appforge_github_oauth_client_secret';
  static const _kSavedAccounts = 'appforge_saved_accounts_v1';
  static const _kAppPin = 'appforge_app_pin_v1';
  static const _kWebhookUrl = 'appforge_webhook_url_v1';

  static Future<void> saveSession({
    required String token,
    required String login,
    required String name,
    required String avatarUrl,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final cleanToken = token.trim();
    await prefs.setString(_kToken, cleanToken);
    await prefs.setString(_kLogin, login);
    await prefs.setString(_kName, name);
    await prefs.setString(_kAvatar, avatarUrl);

    if (login.trim().isNotEmpty && cleanToken.isNotEmpty) {
      final accounts = await getSavedAccounts();
      accounts.removeWhere((a) => a['login'] == login);
      accounts.insert(0, {
        'token': cleanToken,
        'login': login,
        'name': name,
        'avatar': avatarUrl,
      });
      await prefs.setString(_kSavedAccounts, jsonEncode(accounts));
    }
  }

  static Future<List<Map<String, String>>> getSavedAccounts() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_kSavedAccounts);
    if (raw == null || raw.isEmpty) return [];
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      return list
          .whereType<Map>()
          .map((m) => m.map((k, v) => MapEntry(k.toString(), v.toString())))
          .toList();
    } catch (_) {
      return [];
    }
  }

  static Future<bool> switchAccount(String login) async {
    final accounts = await getSavedAccounts();
    for (final acc in accounts) {
      if (acc['login'] == login && (acc['token'] ?? '').isNotEmpty) {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(_kToken, acc['token']!);
        await prefs.setString(_kLogin, acc['login'] ?? '');
        await prefs.setString(_kName, acc['name'] ?? '');
        await prefs.setString(_kAvatar, acc['avatar'] ?? '');
        return true;
      }
    }
    return false;
  }

  static Future<void> removeSavedAccount(String login) async {
    final prefs = await SharedPreferences.getInstance();
    final accounts = await getSavedAccounts();
    accounts.removeWhere((a) => a['login'] == login);
    await prefs.setString(_kSavedAccounts, jsonEncode(accounts));
  }

  static Future<String?> getToken() async {
    final prefs = await SharedPreferences.getInstance();
    final t = prefs.getString(_kToken);
    return (t == null || t.trim().isEmpty) ? null : t.trim();
  }

  static Future<void> saveGeminiApiKey(String key) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kGeminiKey, key.trim());
  }

  static Future<String?> getGeminiApiKey() async {
    final prefs = await SharedPreferences.getInstance();
    final k = prefs.getString(_kGeminiKey);
    return (k == null || k.trim().isEmpty) ? null : k.trim();
  }

  static Future<Map<String, String>> getCachedProfile() async {
    final prefs = await SharedPreferences.getInstance();
    return {
      'login': prefs.getString(_kLogin) ?? '',
      'name': prefs.getString(_kName) ?? '',
      'avatar': prefs.getString(_kAvatar) ?? '',
    };
  }

  static Future<List<SavedBuildRecord>> getSavedBuilds() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_kSavedBuilds);
    if (raw == null || raw.isEmpty) return [];
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      return list
          .map((e) => SavedBuildRecord.fromJson(e as Map<String, dynamic>))
          .toList();
    } catch (_) {
      return [];
    }
  }

  static Future<void> addSavedBuild(SavedBuildRecord record) async {
    final current = await getSavedBuilds();
    current.removeWhere((r) => r.filePath == record.filePath);
    current.insert(0, record);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _kSavedBuilds,
      jsonEncode(current.map((e) => e.toJson()).toList()),
    );
  }

  static Future<void> removeSavedBuild(String id) async {
    final current = await getSavedBuilds();
    current.removeWhere((r) => r.id == id);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _kSavedBuilds,
      jsonEncode(current.map((e) => e.toJson()).toList()),
    );
  }

  static Future<void> clearSession() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_kToken);
    await prefs.remove(_kLogin);
    await prefs.remove(_kName);
    await prefs.remove(_kAvatar);
  }

  static Future<Set<String>> getPinnedRepos() async {
    final prefs = await SharedPreferences.getInstance();
    final list = prefs.getStringList(_kPinnedRepos) ?? [];
    return list.toSet();
  }

  static Future<Set<String>> togglePinnedRepo(String fullName) async {
    final prefs = await SharedPreferences.getInstance();
    final current = (prefs.getStringList(_kPinnedRepos) ?? []).toSet();
    if (current.contains(fullName)) {
      current.remove(fullName);
    } else {
      current.add(fullName);
    }
    await prefs.setStringList(_kPinnedRepos, current.toList());
    return current;
  }

  static Future<void> saveOAuthClientId(String clientId) async {
    final prefs = await SharedPreferences.getInstance();
    final clean = clientId.trim();
    if (clean.isEmpty) {
      await prefs.remove(_kOAuthClientId);
    } else {
      await prefs.setString(_kOAuthClientId, clean);
    }
  }

  static Future<String> getOAuthClientId() async {
    final prefs = await SharedPreferences.getInstance();
    return (prefs.getString(_kOAuthClientId) ?? '').trim();
  }

  static Future<void> saveOAuthClientSecret(String clientSecret) async {
    final prefs = await SharedPreferences.getInstance();
    final clean = clientSecret.trim();
    if (clean.isEmpty) {
      await prefs.remove(_kOAuthClientSecret);
    } else {
      await prefs.setString(_kOAuthClientSecret, clean);
    }
  }

  static Future<String> getOAuthClientSecret() async {
    final prefs = await SharedPreferences.getInstance();
    return (prefs.getString(_kOAuthClientSecret) ?? '').trim();
  }

  static Future<String> getAppPin() async {
    final prefs = await SharedPreferences.getInstance();
    return (prefs.getString(_kAppPin) ?? '').trim();
  }

  static Future<void> saveAppPin(String pin) async {
    final prefs = await SharedPreferences.getInstance();
    final clean = pin.trim();
    if (clean.isEmpty) {
      await prefs.remove(_kAppPin);
    } else {
      await prefs.setString(_kAppPin, clean);
    }
  }

  static Future<String> getWebhookUrl() async {
    final prefs = await SharedPreferences.getInstance();
    return (prefs.getString(_kWebhookUrl) ?? '').trim();
  }

  static Future<void> saveWebhookUrl(String url) async {
    final prefs = await SharedPreferences.getInstance();
    final clean = url.trim();
    if (clean.isEmpty) {
      await prefs.remove(_kWebhookUrl);
    } else {
      await prefs.setString(_kWebhookUrl, clean);
    }
  }

  static Future<String> exportSettingsJson() async {
    final prefs = await SharedPreferences.getInstance();
    final data = {
      'pinned_repos': prefs.getStringList(_kPinnedRepos) ?? [],
      'webhook_url': prefs.getString(_kWebhookUrl) ?? '',
      'oauth_client_id': prefs.getString(_kOAuthClientId) ?? '',
    };
    return const JsonEncoder.withIndent('  ').convert(data);
  }

  static Future<void> importSettingsJson(String raw) async {
    final prefs = await SharedPreferences.getInstance();
    final map = jsonDecode(raw) as Map<String, dynamic>;
    if (map['pinned_repos'] is List) {
      final list =
          (map['pinned_repos'] as List).map((e) => e.toString()).toList();
      await prefs.setStringList(_kPinnedRepos, list);
    }
    if (map['webhook_url'] is String) {
      await prefs.setString(_kWebhookUrl, map['webhook_url'] as String);
    }
    if (map['oauth_client_id'] is String &&
        (map['oauth_client_id'] as String).isNotEmpty) {
      await prefs.setString(_kOAuthClientId, map['oauth_client_id'] as String);
    }
  }

  static Future<List<Map<String, dynamic>>> getProjectRoadmap(
      String repoFullName) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('appforge_roadmap_$repoFullName');
    if (raw == null || raw.isEmpty) return [];
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      return list
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();
    } catch (_) {
      return [];
    }
  }

  static Future<void> saveProjectRoadmap(
    String repoFullName,
    List<Map<String, dynamic>> items,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('appforge_roadmap_$repoFullName', jsonEncode(items));
  }
}
