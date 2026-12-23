import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile/features/auth/presentation/screens/forgot_password_screen.dart';
import 'package:mobile/features/auth/presentation/screens/login_screen.dart';
import 'package:mobile/features/auth/presentation/screens/otp_verification_screen.dart';
import 'package:mobile/features/auth/presentation/screens/password_reset_otp_screen.dart';
import 'package:mobile/features/auth/presentation/screens/reset_password_screen.dart';
import 'package:mobile/features/auth/presentation/screens/signup_screen.dart';
import 'package:mobile/features/biometrics/presentation/screens/eye_analysis_screen.dart';
import 'package:mobile/features/biometrics/presentation/screens/face_scanner_screen.dart';
import 'package:mobile/features/dashboard/presentation/screens/clinician_profile_screen.dart';
import 'package:mobile/features/dashboard/presentation/screens/dashboard_shell.dart';
import 'package:mobile/features/students/presentation/screens/student_detail_screen.dart';

abstract final class AppRoutes {
  static const String login = '/login';
  static const String signup = '/signup';
  static const String verifyOtp = '/verify-otp';
  static const String forgotPassword = '/forgot-password';
  static const String passwordResetOtp = '/password-reset-otp';
  static const String resetPassword = '/reset-password';
  static const String dashboard = '/dashboard';
  static const String profile = '/profile';
  static const String scanner = '/scanner';
  static const String eyeAnalysis = '/eye-analysis';
  static const String studentDetail = '/students/:studentId';

  static String studentDetailPath(String studentId) =>
      '/students/${Uri.encodeComponent(studentId)}';

  static String scannerPath({String? studentId, String? studentName}) {
    final params = <String, String>{};
    if (studentId != null && studentId.trim().isNotEmpty) {
      params['studentId'] = studentId.trim();
    }
    if (studentName != null && studentName.trim().isNotEmpty) {
      params['studentName'] = studentName.trim();
    }
    return Uri(
      path: scanner,
      queryParameters: params.isEmpty ? null : params,
    ).toString();
  }
}

GoRouter createAppRouter({
  String initialLocation = AppRoutes.login,
  List<NavigatorObserver>? observers,
}) {
  return GoRouter(
    initialLocation: initialLocation,
    observers: observers,
    routes: [
      GoRoute(
        path: AppRoutes.login,
        name: 'login',
        builder: (context, state) => const LoginScreen(),
      ),
      GoRoute(
        path: AppRoutes.signup,
        name: 'signup',
        builder: (context, state) => const SignupScreen(),
      ),
      GoRoute(
        path: AppRoutes.verifyOtp,
        name: 'verify-otp',
        builder: (context, state) => OtpVerificationScreen(
          email: state.uri.queryParameters['email'] ?? '',
        ),
      ),
      GoRoute(
        path: AppRoutes.forgotPassword,
        name: 'forgot-password',
        builder: (context, state) => const ForgotPasswordScreen(),
      ),
      GoRoute(
        path: AppRoutes.passwordResetOtp,
        name: 'password-reset-otp',
        builder: (context, state) => PasswordResetOtpScreen(
          email: state.uri.queryParameters['email'] ?? '',
        ),
      ),
      GoRoute(
        path: AppRoutes.resetPassword,
        name: 'reset-password',
        builder: (context, state) => ResetPasswordScreen(
          email: state.uri.queryParameters['email'] ?? '',
          otp: state.uri.queryParameters['otp'] ?? '',
        ),
      ),
      GoRoute(
        path: AppRoutes.dashboard,
        name: 'dashboard',
        builder: (context, state) => const DashboardShell(),
      ),
      GoRoute(
        path: AppRoutes.profile,
        name: 'profile',
        builder: (context, state) => const ClinicianProfileScreen(),
      ),
      GoRoute(
        path: AppRoutes.scanner,
        name: 'scanner',
        builder: (context, state) => FaceScannerScreen(
          studentId: state.uri.queryParameters['studentId'],
          studentName: state.uri.queryParameters['studentName'],
        ),
      ),
      GoRoute(
        path: AppRoutes.eyeAnalysis,
        name: 'eye-analysis',
        builder: (context, state) => const EyeAnalysisScreen(),
      ),
      GoRoute(
        path: AppRoutes.studentDetail,
        name: 'student-detail',
        builder: (context, state) => StudentDetailScreen(
          studentId: state.pathParameters['studentId'] ?? '',
        ),
      ),
    ],
  );
}

abstract final class AppRouter {
  static void goToDashboard(BuildContext context) {
    final router = GoRouter.maybeOf(context);
    if (router != null) {
      router.go(AppRoutes.dashboard);
      return;
    }
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(builder: (_) => const DashboardShell()),
    );
  }

  static void goToLogin(BuildContext context) {
    final router = GoRouter.maybeOf(context);
    if (router != null) {
      router.go(AppRoutes.login);
      return;
    }
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const LoginScreen()),
      (route) => false,
    );
  }

  static Future<void> pushSignup(BuildContext context) {
    final router = GoRouter.maybeOf(context);
    if (router != null) {
      return router.push(AppRoutes.signup);
    }
    return Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const SignupScreen()),
    );
  }

  static Future<void> pushForgotPassword(BuildContext context) {
    final router = GoRouter.maybeOf(context);
    if (router != null) {
      return router.push(AppRoutes.forgotPassword);
    }
    return Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const ForgotPasswordScreen()),
    );
  }
}
