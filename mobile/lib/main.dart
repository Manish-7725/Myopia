import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile/core/constants/api_endpoints.dart';
import 'package:mobile/core/network/api_client.dart';
import 'package:mobile/core/routing/app_router.dart';
import 'package:mobile/core/storage/secure_storage_service.dart';
import 'package:mobile/core/theme/app_theme.dart';
import 'package:mobile/features/auth/presentation/session_lock_gate.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (kReleaseMode) {
    // Release builds must always supply --dart-define=API_BASE_URL=https://...
    ApiEndpoints.ensureConfiguredForBuild();
  } else {
    try {
      final savedUrl = await SecureStorageService().getServerUrl();
      if (!ApiEndpoints.hasEnvOverride &&
          savedUrl != null &&
          savedUrl.trim().isNotEmpty) {
        ApiEndpoints.setBaseUrl(savedUrl);
      } else {
        await ApiEndpoints.resolveReachableAndroidBaseUrl();
      }
    } catch (_) {
      await ApiEndpoints.resolveReachableAndroidBaseUrl();
    }
  }
  runApp(const ProviderScope(child: MyopiaApp()));
}

class MyopiaApp extends StatefulWidget {
  final GoRouter? router;

  const MyopiaApp({super.key, this.router});

  @override
  State<MyopiaApp> createState() => _MyopiaAppState();
}

class _MyopiaAppState extends State<MyopiaApp> {
  late final GoRouter _router = widget.router ?? createAppRouter();

  @override
  void initState() {
    super.initState();
    ApiClient().onSessionExpired = _handleSessionExpired;
  }

  void _handleSessionExpired() {
    if (!mounted) return;
    Future.microtask(() {
      if (mounted) {
        _router.go(AppRoutes.login);
      }
    });
  }

  @override
  void dispose() {
    if (identical(ApiClient().onSessionExpired, _handleSessionExpired)) {
      ApiClient().onSessionExpired = null;
    }
    if (widget.router == null) {
      _router.dispose();
    }
    super.dispose();
  }

  bool _isOnProtectedRoute() {
    final path = _router.routerDelegate.currentConfiguration.uri.path;
    const publicRoutes = {
      AppRoutes.login,
      AppRoutes.signup,
      AppRoutes.verifyOtp,
      AppRoutes.forgotPassword,
      AppRoutes.passwordResetOtp,
      AppRoutes.resetPassword,
    };
    return !publicRoutes.contains(path);
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      title: 'Pediatric Myopia Study',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme,
      darkTheme: AppTheme.darkTheme,
      themeMode: ThemeMode.system,
      routerConfig: _router,
      builder: (context, child) => SessionLockGate(
        shouldLock: _isOnProtectedRoute,
        onSignInWithPassword: () => _router.go(AppRoutes.login),
        child: child ?? const SizedBox.shrink(),
      ),
    );
  }
}
