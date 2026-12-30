import 'dart:convert';
import 'dart:math';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

class GitHubAuthService {
  static const MethodChannel _oauthChannel = MethodChannel('appforge/oauth');
  static const String redirectUri = 'appforge://auth';
  static const String scopes = 'repo workflow delete_repo';

  /// Cloudflare Worker OAuth token-exchange proxy (keeps Client Secret off the APK)
  static const String oauthProxyUrl =
      'https://frosty-shape-feb2.aom659347.workers.dev';

  static const String _envClientId =
      String.fromEnvironment('GH_CLIENT_ID', defaultValue: '');
  static const String _envClientSecret =
      String.fromEnvironment('GH_CLIENT_SECRET', defaultValue: '');

  static String get defaultClientId =>
      _envClientId.isNotEmpty ? _envClientId : 'Ov23liDf1SUA7rrMc21B';

  static String get defaultClientSecret => _envClientSecret;

  static bool get hasCloudProxy => oauthProxyUrl.isNotEmpty;

  static String generateState() {
    final rand = Random.secure();
    const chars = 'abcdefghijklmnopqrstuvwxyz0123456789';
    return List.generate(24, (_) => chars[rand.nextInt(chars.length)]).join();
  }

  static Uri buildAuthorizeUri({
    required String clientId,
    required String state,
  }) {
    return Uri.https('github.com', '/login/oauth/authorize', {
      'client_id': clientId.trim(),
      'redirect_uri': redirectUri,
      'scope': scopes,
      'state': state,
    });
  }

  static void listenForCallbacks(void Function(Uri uri) onCallback) {
    _oauthChannel.setMethodCallHandler((call) async {
      if (call.method == 'onOAuthCallback') {
        final raw = call.arguments?.toString() ?? '';
        if (raw.startsWith(redirectUri)) {
          final parsed = Uri.tryParse(raw);
          if (parsed != null) {
            onCallback(parsed);
          }
        }
      }
    });
  }

  static void stopListening() {
    _oauthChannel.setMethodCallHandler(null);
  }

  static Future<Uri?> consumeInitialCallback() async {
    try {
      final raw = await _oauthChannel.invokeMethod<String>('getInitialAuthUri');
      if (raw != null && raw.startsWith(redirectUri)) {
        return Uri.tryParse(raw);
      }
    } catch (_) {}
    return null;
  }

  static Future<String> exchangeCodeForToken({
    required String clientId,
    required String clientSecret,
    required String code,
  }) async {
    final cleanId = clientId.trim();
    final cleanSecret = clientSecret.trim();
    final cleanCode = code.trim();

    if (cleanId.isEmpty) {
      throw Exception('معرّف تطبيق GitHub OAuth غير مضبوط.');
    }

    late final http.Response res;
    if (cleanSecret.isEmpty && hasCloudProxy) {
      // Secure Cloudflare Worker proxy exchange (no Client Secret in APK)
      res = await http
          .post(
            Uri.parse(oauthProxyUrl),
            headers: const {
              'Accept': 'application/json',
              'Content-Type': 'application/json',
              'User-Agent': 'AppForge-Pro-Builder',
            },
            body: jsonEncode({
              'code': cleanCode,
              'redirect_uri': redirectUri,
            }),
          )
          .timeout(const Duration(seconds: 25));
    } else {
      if (cleanSecret.isEmpty) {
        throw Exception(
          'يرجى إدخال Client ID و Client Secret الخاصين بتطبيق GitHub OAuth.',
        );
      }
      res = await http
          .post(
            Uri.parse('https://github.com/login/oauth/access_token'),
            headers: const {
              'Accept': 'application/json',
              'Content-Type': 'application/x-www-form-urlencoded',
              'User-Agent': 'AppForge-Pro-Builder',
            },
            body: {
              'client_id': cleanId,
              'client_secret': cleanSecret,
              'code': cleanCode,
              'redirect_uri': redirectUri,
            },
          )
          .timeout(const Duration(seconds: 25));
    }

    Map<String, dynamic> data = {};
    try {
      final decoded = jsonDecode(res.body);
      if (decoded is Map<String, dynamic>) {
        data = decoded;
      }
    } catch (_) {}

    final token = (data['access_token'] ?? '').toString().trim();
    if (token.isNotEmpty) {
      return token;
    }

    final errDesc = (data['error_description'] ?? data['error'] ?? '').toString();
    if (errDesc.isNotEmpty) {
      throw Exception('فشل تسجيل الدخول عبر GitHub: $errDesc');
    }
    throw Exception(
      'تعذر إتمام تسجيل الدخول من GitHub (الحالة ${res.statusCode}).',
    );
  }
}
