import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import '../services/github_auth_service.dart';
import '../services/github_service.dart';
import '../services/notification_service.dart';
import '../services/storage_service.dart';
import '../services/theme_controller.dart';
import '../widgets/glass_scaffold.dart';

class LoginScreen extends StatefulWidget {
  final VoidCallback onLoggedIn;
  const LoginScreen({super.key, required this.onLoggedIn});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _tokenController = TextEditingController();
  bool _loading = false;
  bool _waitingBrowserAuth = false;
  bool _obscure = true;
  bool _showTokenForm = false;
  String? _error;

  String _clientId = '';
  String _clientSecret = '';
  String? _pendingState;

  @override
  void initState() {
    super.initState();
    _initOAuth();
  }

  Future<void> _initOAuth() async {
    final storedId = await StorageService.getOAuthClientId();
    final storedSecret = await StorageService.getOAuthClientSecret();
    final effId =
        storedId.isNotEmpty ? storedId : GitHubAuthService.defaultClientId;
    final effSecret = storedSecret.isNotEmpty
        ? storedSecret
        : GitHubAuthService.defaultClientSecret;

    if (mounted) {
      setState(() {
        _clientId = effId;
        _clientSecret = effSecret;
      });
    }

    GitHubAuthService.listenForCallbacks(_handleOAuthCallback);

    final initialUri = await GitHubAuthService.consumeInitialCallback();
    if (initialUri != null && mounted) {
      await _handleOAuthCallback(initialUri);
    }
  }

  @override
  void dispose() {
    GitHubAuthService.stopListening();
    _tokenController.dispose();
    super.dispose();
  }

  Future<void> _openUrl(String url) async {
    final uri = Uri.parse(url);
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  Future<void> _openCreateTokenPage() async {
    await _openUrl(
      'https://github.com/settings/tokens/new?scopes=repo,workflow,delete_repo&description=AppForge-Pro',
    );
  }

  Future<void> _completeLoginWithToken(String token) async {
    final gh = GitHubService(token);
    final user = await gh.getCurrentUser();
    if (!user.hasRepoAndWorkflow) {
      throw Exception(
        'الرمز ينقصه صلاحية repo أو workflow. تأكد من الموافقة على الصلاحيتين.',
      );
    }
    await StorageService.saveSession(
      token: token,
      login: user.login,
      name: user.name,
      avatarUrl: user.avatarUrl,
    );
    await NotificationService.requestPermission();
    if (!mounted) return;
    widget.onLoggedIn();
  }

  Future<void> _onDirectGitHubTap() async {
    if (_loading) return;
    if (_clientId.isEmpty || (!GitHubAuthService.hasCloudProxy && _clientSecret.isEmpty)) {
      final ok = await _showOAuthSetupSheet();
      if (!ok) return;
    }

    final state = GitHubAuthService.generateState();
    setState(() {
      _pendingState = state;
      _waitingBrowserAuth = true;
      _error = null;
      _showTokenForm = false;
    });

    final authUri = GitHubAuthService.buildAuthorizeUri(
      clientId: _clientId,
      state: state,
    );

    try {
      final launched = await launchUrl(
        authUri,
        mode: LaunchMode.externalApplication,
      );
      if (!launched && mounted) {
        setState(() {
          _waitingBrowserAuth = false;
          _error = 'تعذر فتح متصفح GitHub. تأكد من وجود متصفح مثبت على جهازك.';
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _waitingBrowserAuth = false;
          _error = 'تعذر فتح صفحة التفويض: $e';
        });
      }
    }
  }

  Future<void> _handleOAuthCallback(Uri uri) async {
    if (!mounted) return;

    final err = uri.queryParameters['error'];
    if (err != null && err.isNotEmpty) {
      setState(() {
        _waitingBrowserAuth = false;
        _loading = false;
        _error = err == 'access_denied'
            ? 'تم إلغاء التفويض من حساب GitHub.'
            : (uri.queryParameters['error_description'] ??
                'فشل تسجيل الدخول عبر GitHub.');
      });
      return;
    }

    final code = (uri.queryParameters['code'] ?? '').trim();
    final returnedState = uri.queryParameters['state'];
    if (code.isEmpty) return;

    if (_pendingState != null &&
        returnedState != null &&
        returnedState != _pendingState) {
      setState(() {
        _waitingBrowserAuth = false;
        _loading = false;
        _error = 'فشل التحقق الأمني للجلسة. يرجى المحاولة مرة أخرى.';
      });
      return;
    }

    setState(() {
      _waitingBrowserAuth = false;
      _loading = true;
      _error = null;
    });

    try {
      final token = await GitHubAuthService.exchangeCodeForToken(
        clientId: _clientId,
        clientSecret: _clientSecret,
        code: code,
      );
      await _completeLoginWithToken(token);
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = e.toString().replaceFirst('Exception: ', '');
        });
      }
    }
  }

  Future<bool> _showOAuthSetupSheet() async {
    final idCtrl = TextEditingController(text: _clientId);
    final secretCtrl = TextEditingController(text: _clientSecret);
    final theme = AppThemeController.current;
    bool obscureSecret = true;

    final saved = await showModalBottomSheet<bool>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      backgroundColor: theme.bgMid,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            return Padding(
              padding: EdgeInsets.fromLTRB(
                20,
                18,
                20,
                MediaQuery.of(ctx).viewInsets.bottom + 24,
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.verified_user_rounded,
                            color: theme.accentBright),
                        const SizedBox(width: 10),
                        const Expanded(
                          child: Text(
                            'ربط الدخول المباشر بضغطة زر (مرة واحدة)',
                            style: TextStyle(
                              fontSize: 15.5,
                              fontWeight: FontWeight.bold,
                              color: AppColors.textPrimary,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    const Text(
                      'أنشئ GitHub OAuth App مجاني مرة واحدة، وبعدها سيفتح لك زر «السماح» في GitHub ويعيدك للتطبيق تلقائياً بضغطة زر:',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: AppColors.textMuted,
                        height: 1.5,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Colors.black26,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: Colors.white12),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            '1. افتح صفحة إنشاء OAuth App من الزر أدناه.',
                            style: TextStyle(
                                fontSize: 12,
                                color: AppColors.textPrimary,
                                height: 1.5),
                          ),
                          const Text(
                            '2. اكتب الاسم AppForge Pro ورابط الصفحة https://github.com.',
                            style: TextStyle(
                                fontSize: 12,
                                color: AppColors.textPrimary,
                                height: 1.5),
                          ),
                          const SizedBox(height: 6),
                          Row(
                            children: [
                              const Expanded(
                                child: Text(
                                  '3. ضع في Callback URL:\nappforge://auth',
                                  style: TextStyle(
                                      fontSize: 12,
                                      color: AppColors.textPrimary,
                                      height: 1.4),
                                ),
                              ),
                              TextButton.icon(
                                onPressed: () async {
                                  await Clipboard.setData(
                                    const ClipboardData(text: 'appforge://auth'),
                                  );
                                  if (ctx.mounted) {
                                    ScaffoldMessenger.of(ctx).showSnackBar(
                                      const SnackBar(
                                        content: Text('تم نسخ appforge://auth'),
                                        behavior: SnackBarBehavior.floating,
                                      ),
                                    );
                                  }
                                },
                                icon: Icon(Icons.copy_rounded,
                                    size: 16, color: theme.accentBright),
                                label: Text(
                                  'نسخ',
                                  style: TextStyle(color: theme.accentBright),
                                ),
                              ),
                            ],
                          ),
                          const Text(
                            '4. انسخ Client ID واضغط Generate a new client secret ثم الصقهما هنا.',
                            style: TextStyle(
                                fontSize: 12,
                                color: AppColors.textPrimary,
                                height: 1.5),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    OutlinedButton.icon(
                      onPressed: () => _openUrl(
                          'https://github.com/settings/applications/new'),
                      icon: const Icon(Icons.open_in_new_rounded, size: 18),
                      label: const Text('فتح صفحة إنشاء OAuth App في GitHub'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: theme.accentBright,
                        side: BorderSide(color: theme.accent),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: idCtrl,
                      textDirection: TextDirection.ltr,
                      style: const TextStyle(color: AppColors.textPrimary),
                      decoration: InputDecoration(
                        labelText: 'Client ID',
                        hintText: 'Ov23liXXXXXXXXXXXXXX',
                        hintStyle: const TextStyle(color: Colors.white30),
                        labelStyle: const TextStyle(color: AppColors.textMuted),
                        filled: true,
                        fillColor: Colors.black26,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(16),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: secretCtrl,
                      obscureText: obscureSecret,
                      textDirection: TextDirection.ltr,
                      style: const TextStyle(color: AppColors.textPrimary),
                      decoration: InputDecoration(
                        labelText: 'Client Secret',
                        hintText: 'xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx',
                        hintStyle: const TextStyle(color: Colors.white30),
                        labelStyle: const TextStyle(color: AppColors.textMuted),
                        filled: true,
                        fillColor: Colors.black26,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(16),
                          borderSide: BorderSide.none,
                        ),
                        suffixIcon: IconButton(
                          icon: Icon(
                            obscureSecret
                                ? Icons.visibility_off_rounded
                                : Icons.visibility_rounded,
                            color: AppColors.textMuted,
                          ),
                          onPressed: () => setSheetState(
                              () => obscureSecret = !obscureSecret),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    ElevatedButton.icon(
                      onPressed: () async {
                        final id = idCtrl.text.trim();
                        final sec = secretCtrl.text.trim();
                        if (id.isEmpty || sec.isEmpty) return;
                        await StorageService.saveOAuthClientId(id);
                        await StorageService.saveOAuthClientSecret(sec);
                        if (ctx.mounted) Navigator.pop(ctx, true);
                      },
                      icon: const Icon(Icons.check_circle_rounded),
                      label: const Text('حفظ ومتابعة الدخول بـ GitHub'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: theme.accent,
                        foregroundColor: theme.onAccent,
                        padding: const EdgeInsets.symmetric(vertical: 13),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );

    final newId = idCtrl.text.trim();
    final newSecret = secretCtrl.text.trim();
    idCtrl.dispose();
    secretCtrl.dispose();

    if (saved == true && mounted) {
      setState(() {
        _clientId = newId;
        _clientSecret = newSecret;
      });
      return true;
    }
    return false;
  }

  Future<void> _signInWithToken() async {
    final token = _tokenController.text.trim();
    if (token.isEmpty) {
      setState(
          () => _error = 'يرجى لصق رمز الوصول (GitHub Classic Token) أولاً.');
      return;
    }

    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      await _completeLoginWithToken(token);
    } catch (e) {
      if (mounted) {
        setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _showThemePicker() {
    final active = AppThemeController.current;
    showModalBottomSheet(
      context: context,
      useSafeArea: true,
      backgroundColor: active.bgMid,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 26),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'اختر لون التطبيق المفضل',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: 14),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: AppThemeController.presets.map((p) {
                final selected = p.id == AppThemeController.current.id;
                return InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: () async {
                    await AppThemeController.setTheme(p.id);
                    if (ctx.mounted) Navigator.pop(ctx);
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: p.cardFill,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: selected ? p.accentBright : Colors.white12,
                        width: selected ? 2 : 1,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        CircleAvatar(radius: 8, backgroundColor: p.accent),
                        const SizedBox(width: 8),
                        Text(
                          p.nameAr,
                          style: const TextStyle(
                            color: AppColors.textPrimary,
                            fontSize: 13,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              }).toList(),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildWaitingBrowserView(AppThemePreset theme) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(
          child: SizedBox(
            width: 38,
            height: 38,
            child: CircularProgressIndicator(
              strokeWidth: 3,
              color: theme.accentBright,
            ),
          ),
        ),
        const SizedBox(height: 16),
        const Text(
          'بانتظار الضغط على «السماح» في GitHub...',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 15.5,
            fontWeight: FontWeight.bold,
            color: AppColors.textPrimary,
          ),
        ),
        const SizedBox(height: 8),
        const Text(
          'بمجرد الضغط على زر السماح الأخضر في صفحة GitHub، ستعود تلقائياً إلى AppForge Pro مسجّل الدخول.',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 12.5,
            color: AppColors.textMuted,
            height: 1.5,
          ),
        ),
        const SizedBox(height: 16),
        TextButton(
          onPressed: () => setState(() {
            _waitingBrowserAuth = false;
            _pendingState = null;
          }),
          child: const Text(
            'إلغاء والعودة',
            style: TextStyle(color: AppColors.textMuted),
          ),
        ),
      ],
    );
  }

  Widget _buildTokenFormView(AppThemePreset theme) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            IconButton(
              onPressed: () => setState(() {
                _showTokenForm = false;
                _error = null;
              }),
              icon: const Icon(Icons.arrow_back_rounded,
                  color: AppColors.textMuted),
              tooltip: 'رجوع',
            ),
            const Expanded(
              child: Text(
                'الدخول بالتوكن (بديل)',
                style: TextStyle(
                  fontSize: 15.5,
                  fontWeight: FontWeight.bold,
                  color: AppColors.textPrimary,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        const Text(
          'افتح GitHub بصلاحيتي (repo + workflow) محددتين تلقائياً، ثم انسخ الرمز والصقه هنا.',
          style: TextStyle(
            fontSize: 12.5,
            color: AppColors.textMuted,
            height: 1.5,
          ),
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: _openCreateTokenPage,
          icon: const Icon(Icons.key_rounded, size: 18),
          label: const Text('إنشاء رمز جديد من GitHub'),
          style: OutlinedButton.styleFrom(
            foregroundColor: theme.accentBright,
            side: BorderSide(color: theme.accent),
            padding: const EdgeInsets.symmetric(vertical: 12),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
          ),
        ),
        const SizedBox(height: 14),
        TextField(
          controller: _tokenController,
          obscureText: _obscure,
          textDirection: TextDirection.ltr,
          style: const TextStyle(color: AppColors.textPrimary),
          decoration: InputDecoration(
            labelText: 'GitHub Classic Token',
            hintText: 'ghp_xxxxxxxxxxxxxxxxxxxx',
            hintStyle: const TextStyle(color: Colors.white30),
            labelStyle: const TextStyle(color: AppColors.textMuted),
            filled: true,
            fillColor: Colors.black26,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(16),
              borderSide: BorderSide.none,
            ),
            suffixIcon: IconButton(
              icon: Icon(
                _obscure
                    ? Icons.visibility_off_rounded
                    : Icons.visibility_rounded,
                color: AppColors.textMuted,
              ),
              onPressed: () => setState(() => _obscure = !_obscure),
            ),
          ),
        ),
        const SizedBox(height: 16),
        ElevatedButton.icon(
          onPressed: _loading ? null : _signInWithToken,
          icon: _loading
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : const Icon(Icons.login_rounded),
          label: Text(_loading ? 'جاري التحقق...' : 'دخول إلى الاستوديو'),
          style: ElevatedButton.styleFrom(
            backgroundColor: theme.accent,
            foregroundColor: theme.onAccent,
            padding: const EdgeInsets.symmetric(vertical: 14),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<AppThemePreset>(
      valueListenable: AppThemeController.notifier,
      builder: (context, theme, _) {
        return ForgeScaffold(
          appBar: AppBar(
            backgroundColor: Colors.transparent,
            elevation: 0,
            title: const Text(
              'AppForge Pro',
              style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18),
            ),
            actions: [
              IconButton(
                onPressed: _showThemePicker,
                icon: Icon(Icons.palette_outlined, color: theme.accentBright),
                tooltip: 'تغيير ألوان التطبيق',
              ),
              IconButton(
                onPressed: _showOAuthSetupSheet,
                icon:
                    const Icon(Icons.tune_rounded, color: AppColors.textMuted),
                tooltip: 'إعدادات GitHub OAuth',
              ),
            ],
          ),
          body: SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(22),
                child: GlassCard(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 22,
                    vertical: 28,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Center(
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(24),
                          child: Image.asset(
                            'assets/icon/app_icon.png',
                            width: 88,
                            height: 88,
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      const Text(
                        'AppForge Pro',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 26,
                          fontWeight: FontWeight.w800,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'سجّل الدخول بحسابك في GitHub بضغطة زر لرفع مشاريعك ومتابعة البناء مباشرة من هاتفك.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 13.5,
                          color: AppColors.textMuted,
                          height: 1.5,
                        ),
                      ),
                      const SizedBox(height: 24),
                      if (_waitingBrowserAuth)
                        _buildWaitingBrowserView(theme)
                      else if (_showTokenForm)
                        _buildTokenFormView(theme)
                      else ...[
                        ElevatedButton.icon(
                          onPressed: _loading ? null : _onDirectGitHubTap,
                          icon: _loading
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : const Icon(Icons.login_rounded, size: 20),
                          label: Text(
                            _loading
                                ? 'جاري إكمال تسجيل الدخول...'
                                : 'تسجيل الدخول بجيت هاب',
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: theme.accent,
                            foregroundColor: theme.onAccent,
                            padding: const EdgeInsets.symmetric(vertical: 15),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        OutlinedButton.icon(
                          onPressed: _loading
                              ? null
                              : () => setState(() {
                                    _showTokenForm = true;
                                    _error = null;
                                  }),
                          icon: const Icon(Icons.key_rounded, size: 19),
                          label: const Text(
                            'الدخول بالتوكن (بديل)',
                            style: TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: AppColors.textPrimary,
                            side: const BorderSide(color: Colors.white24),
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                            ),
                          ),
                        ),
                      ],
                      if (_error != null) ...[
                        const SizedBox(height: 16),
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: Colors.redAccent.withAlpha(30),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: Colors.redAccent.withAlpha(120),
                            ),
                          ),
                          child: Row(
                            children: [
                              const Icon(Icons.error_outline_rounded,
                                  color: Colors.redAccent, size: 20),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  _error!,
                                  style: const TextStyle(
                                    color: Colors.redAccent,
                                    fontSize: 12.5,
                                    height: 1.4,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
