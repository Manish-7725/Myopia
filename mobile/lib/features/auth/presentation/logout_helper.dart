import 'package:material_ui/material_ui.dart';
import 'package:mobile/core/routing/app_router.dart';
import 'package:mobile/core/theme/app_theme.dart';
import 'package:mobile/features/auth/data/auth_repository.dart';

/// Prompts the clinician to confirm sign-out, clears session tokens, and
/// replaces the navigation stack with [LoginScreen].
Future<void> confirmAndLogout(
  BuildContext context,
  AuthRepository authRepo,
) async {
  final confirm = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Log Out'),
      content: const Text(
        'Are you sure you want to end your clinical screening session?',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          style: ElevatedButton.styleFrom(
            backgroundColor: AppTheme.errorColor,
          ),
          onPressed: () => Navigator.pop(ctx, true),
          child: const Text('Log Out'),
        ),
      ],
    ),
  );

  if (confirm == true) {
    await authRepo.logout();
    if (!context.mounted) return;
    AppRouter.goToLogin(context);
  }
}
