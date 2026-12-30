import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'screens/home_screen.dart';
import 'screens/login_screen.dart';
import 'services/storage_service.dart';
import 'services/theme_controller.dart';
import 'widgets/glass_scaffold.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await AppThemeController.loadSavedTheme();
  runApp(const AppForgeApp());
}

class AppForgeApp extends StatelessWidget {
  const AppForgeApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<AppThemePreset>(
      valueListenable: AppThemeController.notifier,
      builder: (_, t, __) {
        final baseTheme = ThemeData.dark(useMaterial3: true);
        final scheme = ColorScheme.fromSeed(
          seedColor: t.accent,
          brightness: Brightness.dark,
          primary: t.accent,
          onPrimary: t.onAccent,
          secondary: t.accentBright,
          onSecondary: t.onAccent,
          surface: t.bgMid,
        );

        return MaterialApp(
          title: 'AppForge Pro',
          debugShowCheckedModeBanner: false,
          theme: baseTheme.copyWith(
            scaffoldBackgroundColor: t.bgDark,
            colorScheme: scheme,
            textTheme: GoogleFonts.cairoTextTheme(baseTheme.textTheme).apply(
              bodyColor: AppColors.textPrimary,
              displayColor: AppColors.textPrimary,
            ),
            appBarTheme: AppBarTheme(
              backgroundColor: Colors.transparent,
              elevation: 0,
              foregroundColor: AppColors.textPrimary,
              iconTheme: IconThemeData(color: t.accentBright),
            ),
            dialogTheme: DialogThemeData(
              backgroundColor: t.bgMid,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(28),
                side: BorderSide(color: t.cardBorder, width: 1.1),
              ),
            ),
            bottomSheetTheme: BottomSheetThemeData(
              backgroundColor: t.bgMid,
              shape: const RoundedRectangleBorder(
                borderRadius: BorderRadius.vertical(top: Radius.circular(30)),
              ),
            ),
            cardTheme: CardThemeData(
              color: t.cardFill,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(24),
                side: BorderSide(color: t.cardBorder, width: 1),
              ),
            ),
            elevatedButtonTheme: ElevatedButtonThemeData(
              style: ElevatedButton.styleFrom(
                backgroundColor: t.accent,
                foregroundColor: t.onAccent,
                elevation: 6,
                shadowColor: t.accent.withValues(alpha: 0.45),
                textStyle: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(20),
                ),
              ),
            ),
            outlinedButtonTheme: OutlinedButtonThemeData(
              style: OutlinedButton.styleFrom(
                foregroundColor: t.accentBright,
                side: BorderSide(color: t.cardBorder, width: 1.2),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(18),
                ),
              ),
            ),
            chipTheme: baseTheme.chipTheme.copyWith(
              backgroundColor: const Color(0xFF18181F),
              selectedColor: t.accent.withValues(alpha: 0.24),
              checkmarkColor: t.accentBright,
              labelStyle: const TextStyle(color: AppColors.textPrimary, fontSize: 12.5),
              side: BorderSide(color: t.cardBorder, width: 0.9),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
            ),
            inputDecorationTheme: InputDecorationTheme(
              filled: true,
              fillColor: const Color(0xFF18181F),
              labelStyle: const TextStyle(color: AppColors.textMuted, fontSize: 13),
              hintStyle: const TextStyle(color: Colors.white24),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(18),
                borderSide: BorderSide(color: t.cardBorder),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(18),
                borderSide: BorderSide(color: t.accent.withValues(alpha: 0.2)),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(18),
                borderSide: BorderSide(color: t.accent, width: 1.4),
              ),
            ),
            dividerTheme: DividerThemeData(
              color: t.accent.withValues(alpha: 0.18),
              thickness: 1,
            ),
          ),
          builder: (context, child) {
            return Directionality(
              textDirection: TextDirection.rtl,
              child: child ?? const SizedBox.shrink(),
            );
          },
          home: const _AuthGate(),
        );
      },
    );
  }
}

class _AuthGate extends StatefulWidget {
  const _AuthGate();

  @override
  State<_AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<_AuthGate> {
  String? _token;
  String _savedPin = '';
  bool _unlocked = false;
  bool _checking = true;
  final _pinCtrl = TextEditingController();
  String? _pinError;

  @override
  void initState() {
    super.initState();
    _checkSession();
  }

  @override
  void dispose() {
    _pinCtrl.dispose();
    super.dispose();
  }

  Future<void> _checkSession() async {
    final t = await StorageService.getToken();
    final pin = await StorageService.getAppPin();
    if (mounted) {
      setState(() {
        _token = t;
        _savedPin = pin;
        if (pin.isEmpty) _unlocked = true;
        _checking = false;
      });
    }
  }

  void _verifyPin() {
    if (_pinCtrl.text.trim() == _savedPin) {
      setState(() {
        _unlocked = true;
        _pinError = null;
        _pinCtrl.clear();
      });
    } else {
      setState(() => _pinError = 'رمز PIN غير صحيح. حاول مجدداً.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = AppThemeController.current;
    if (_checking) {
      return ForgeScaffold(
        body: Center(
          child: CircularProgressIndicator(color: theme.accentBright),
        ),
      );
    }
    if (_savedPin.isNotEmpty && !_unlocked) {
      return ForgeScaffold(
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: GlassCard(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      child: Container(
                        width: 82,
                        height: 82,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: RadialGradient(
                            colors: [
                              theme.accent.withValues(alpha: 0.3),
                              theme.accent.withValues(alpha: 0.05),
                            ],
                          ),
                          border: Border.all(
                            color: theme.accentBright.withValues(alpha: 0.6),
                            width: 1.5,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: theme.accent.withValues(alpha: 0.32),
                              blurRadius: 24,
                            ),
                          ],
                        ),
                        child: Icon(Icons.fingerprint_rounded,
                            size: 44, color: theme.accentBright),
                      ),
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      'AppForge Pro مقفل',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      'أدخل رمز PIN للوصول إلى حساباتك ومشاريعك',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                          fontSize: 13, color: AppColors.textMuted),
                    ),
                    const SizedBox(height: 18),
                    TextField(
                      controller: _pinCtrl,
                      obscureText: true,
                      keyboardType: TextInputType.number,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 22,
                        letterSpacing: 6,
                        color: AppColors.textPrimary,
                      ),
                      decoration: const InputDecoration(
                        hintText: '••••',
                      ),
                      onSubmitted: (_) => _verifyPin(),
                    ),
                    if (_pinError != null) ...[
                      const SizedBox(height: 8),
                      Text(
                        _pinError!,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                            color: Colors.redAccent, fontSize: 12.5),
                      ),
                    ],
                    const SizedBox(height: 16),
                    ElevatedButton.icon(
                      onPressed: _verifyPin,
                      icon: const Icon(Icons.lock_open_rounded),
                      label: const Text('فتح التطبيق'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: theme.accent,
                        foregroundColor: theme.onAccent,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }
    if (_token == null) {
      return LoginScreen(onLoggedIn: _checkSession);
    }
    return HomeScreen(
      key: ValueKey(_token),
      token: _token!,
      onLoggedOut: _checkSession,
    );
  }
}
