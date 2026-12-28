import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile/core/auth/local_auth_service.dart';
import 'package:mobile/core/constants/api_endpoints.dart';
import 'package:mobile/core/routing/app_router.dart';
import 'package:mobile/core/storage/secure_storage_service.dart';
import 'package:mobile/core/theme/app_theme.dart';
import 'package:mobile/features/auth/data/auth_repository.dart';
import 'package:mobile/features/auth/presentation/screens/otp_verification_screen.dart';

class LoginScreen extends StatefulWidget {
  final LocalAuthService? localAuthService;

  const LoginScreen({super.key, this.localAuthService});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _usernameController = TextEditingController();
  final _passwordController = TextEditingController();

  // Create an instance of our AuthRepository:
  final _authRepo = AuthRepository();
  final _storage = SecureStorageService();
  late final LocalAuthService _localAuthService =
      widget.localAuthService ?? LocalAuthService();

  bool _obscurePassword = true;
  bool _isLoading = false;
  bool _biometricAvailable = false;
  String? _savedUsername;

  @override
  void initState() {
    super.initState();
    _checkBiometricQuickUnlock();
    _loadSavedServerUrl();
  }

  Future<void> _loadSavedServerUrl() async {
    try {
      if (ApiEndpoints.hasEnvOverride) return;
      final savedUrl = await _storage.getServerUrl();
      if (savedUrl != null && savedUrl.trim().isNotEmpty && mounted) {
        setState(() => ApiEndpoints.setBaseUrl(savedUrl));
      }
    } catch (_) {
      // Ignore storage unavailability in widget/headless tests.
    }
  }

  Future<void> _showServerSettingsDialog() async {
    final previousUrl = ApiEndpoints.baseUrl;
    final updated = await showDialog<bool>(
      context: context,
      builder: (ctx) => _ServerSettingsDialog(storage: _storage),
    );
    if (updated == true && mounted) {
      if (ApiEndpoints.baseUrl != previousUrl) {
        await _storage.clearAll();
        if (!mounted) return;
        setState(() {
          _biometricAvailable = false;
          _savedUsername = null;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Server changed. Previous session was cleared; please sign in.',
            ),
            behavior: SnackBarBehavior.floating,
          ),
        );
        return;
      }
      setState(() {});
    }
  }

  Future<void> _checkBiometricQuickUnlock() async {
    try {
      final hasSession = await _authRepo.hasSavedSession();
      final lockEnabled = await _authRepo.isBiometricLockEnabled();
      final supported = await _localAuthService.isDeviceSupported();
      final username = hasSession ? await _authRepo.getSavedUsername() : null;
      if (!mounted) return;
      setState(() {
        _biometricAvailable = hasSession && lockEnabled && supported;
        _savedUsername = username;
      });
    } catch (_) {
      // Ignore storage or plugin unavailability on headless runners.
    }
  }

  Future<void> _handleBiometricUnlock() async {
    if (_isLoading) return;
    setState(() => _isLoading = true);
    final outcome = await _localAuthService.authenticateSession(
      reason: 'Verify your identity to continue your clinical session',
    );
    if (!mounted) return;
    setState(() => _isLoading = false);

    if (outcome.authenticated) {
      AppRouter.goToDashboard(context);
      return;
    }

    if (outcome.errorMessage != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(outcome.errorMessage!),
          backgroundColor: AppTheme.warningColor,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  @override
  void dispose() {
    _usernameController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  // Real asynchronous login calling Django:
  Future<void> _handleLogin() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() => _isLoading = true);

    try {
      final result = await _authRepo.login(
        username: _usernameController.text,
        password: _passwordController.text,
      );

      if (mounted) {
        setState(() => _isLoading = false);
        final role = result['role'] ?? 'user';

        // 1. Success feedback!
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Row(
              children: [
                const Icon(Icons.check_circle, color: Colors.white),
                const SizedBox(width: 10),
                Expanded(child: Text('Logged in successfully! Role: $role')),
              ],
            ),
            backgroundColor: AppTheme.successColor,
            behavior: SnackBarBehavior.floating,
          ),
        ); // <--- showSnackBar ends here!

        // 2. Navigate to Dashboard Shell
        AppRouter.goToDashboard(context);
      }
    } on VerificationRequiredException catch (e) {
      if (mounted) {
        setState(() => _isLoading = false);
        final email = e.email.isNotEmpty
            ? e.email
            : (_usernameController.text.contains('@')
                  ? _usernameController.text.trim()
                  : '');
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(e.message),
            backgroundColor: AppTheme.warningColor,
            behavior: SnackBarBehavior.floating,
            duration: const Duration(seconds: 6),
            action: email.isNotEmpty
                ? SnackBarAction(
                    label: 'Verify OTP',
                    textColor: Colors.white,
                    onPressed: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => OtpVerificationScreen(email: email),
                        ),
                      );
                    },
                  )
                : null,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isLoading = false);

        // 2. Error feedback (e.g. wrong password or server down)
        final errorMessage = e.toString().replaceFirst('Exception: ', '');
        final isConnectionError = errorMessage.contains(
          'Cannot reach Django server',
        );

        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Row(
              children: [
                const Icon(Icons.error_outline, color: Colors.white),
                const SizedBox(width: 10),
                Expanded(child: Text(errorMessage)),
              ],
            ),
            backgroundColor: AppTheme.errorColor,
            behavior: SnackBarBehavior.floating,
            action: isConnectionError
                ? SnackBarAction(
                    label: 'Server',
                    textColor: Colors.white,
                    onPressed: _showServerSettingsDialog,
                  )
                : null,
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    // Check if device is a tablet (shortestSide >= 600)
    final isTablet = AppTheme.isTablet(context);
    final accent = AppTheme.accentColor(context);
    final muted = AppTheme.mutedTextColor(context);

    final formContent = Form(
      key: _formKey,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Logo & Branding
          Center(
            child: Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(
                color: AppTheme.primaryColor.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(20),
              ),
              child: const Icon(
                Icons.visibility,
                size: 40,
                color: AppTheme.primaryColor,
              ),
            ),
          ),
          const SizedBox(height: 16),
          // Title & Subtitle with adaptive dark/light contrast:
          Text(
            'Pediatric Myopia Study',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 24,
              fontWeight: FontWeight.w800,
              color: Theme.of(context)
                  .colorScheme
                  .onSurface, // Crisp white in Dark mode!
              letterSpacing: -0.5,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Clinical Examination & Field Screening Portal',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 14,
              color: Theme.of(context).brightness == Brightness.dark
                  ? const Color(0xFF94A3B8) // Slate 400 for dark mode
                  : const Color(0xFF64748B),
            ),
          ),
          const SizedBox(height: 28),

          // Username Field
          TextFormField(
            controller: _usernameController,
            decoration: const InputDecoration(
              labelText: 'Username or Email',
              prefixIcon: Icon(Icons.person_outline),
            ),
            validator: (val) {
              if (val == null || val.trim().isEmpty) {
                return 'Please enter your username';
              }
              return null;
            },
          ),
          const SizedBox(height: 16),

          // Password Field with Show/Hide toggle
          TextFormField(
            controller: _passwordController,
            obscureText: _obscurePassword,
            decoration: InputDecoration(
              labelText: 'Password',
              prefixIcon: const Icon(Icons.lock_outline),
              suffixIcon: IconButton(
                icon: Icon(
                  _obscurePassword ? Icons.visibility_off : Icons.visibility,
                  color: Colors.grey,
                ),
                onPressed: () =>
                    setState(() => _obscurePassword = !_obscurePassword),
              ),
            ),
            validator: (val) {
              if (val == null || val.isEmpty) {
                return 'Please enter your password';
              }
              return null;
            },
          ),
          const SizedBox(height: 24),
          // Forgot Password Link
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: () => AppRouter.pushForgotPassword(context),
              child: Text(
                'Forgot Password?',
                style: TextStyle(
                  color: accent,
                  fontWeight: FontWeight.w600,
                  fontSize: 13,
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),

          // Sign In Button
          ElevatedButton(
            onPressed: _isLoading ? null : _handleLogin,
            child: _isLoading
                ? const SizedBox(
                    height: 20,
                    width: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : const Text('Sign In'),
          ),
          if (_biometricAvailable) ...[
            const SizedBox(height: 12),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(double.infinity, 48),
              ),
              onPressed: _isLoading ? null : _handleBiometricUnlock,
              icon: const Icon(Icons.fingerprint),
              label: Text(
                (_savedUsername != null && _savedUsername!.trim().isNotEmpty)
                    ? 'Unlock as Dr. ${_savedUsername!.trim()} with Biometrics'
                    : 'Unlock with Biometrics',
              ),
            ),
          ],

          // ADD THIS: "Don't have an account? Sign Up" link:
          Wrap(
            alignment: WrapAlignment.center,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text("Don't have an account? ", style: TextStyle(color: muted)),
              TextButton(
                onPressed: () => AppRouter.pushSignup(context),
                child: Text(
                  'Sign Up',
                  style: TextStyle(color: accent, fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
          Center(
            child: TextButton(
              onPressed: _isLoading ? null : _showServerSettingsDialog,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.dns_outlined, size: 16, color: muted),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      'Server: ${ApiEndpoints.baseUrl}',
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: muted, fontSize: 12),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
        ],
      ),
    );

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24.0),
            // On Tablet: Center in a card (max-width 460). On Phone: Full width
            child: isTablet
                ? Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 460),
                      child: Card(
                        elevation: 3,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(36.0),
                          child: formContent,
                        ),
                      ),
                    ),
                  )
                : formContent,
          ),
        ),
      ),
    );
  }
}

class _ServerSettingsDialog extends StatefulWidget {
  final SecureStorageService storage;

  const _ServerSettingsDialog({required this.storage});

  @override
  State<_ServerSettingsDialog> createState() => _ServerSettingsDialogState();
}

class _ServerSettingsDialogState extends State<_ServerSettingsDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: ApiEndpoints.baseUrl,
  );
  String? _errorText;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Backend Server URL'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: _controller,
              keyboardType: TextInputType.url,
              decoration: InputDecoration(
                labelText: 'Django Server URL',
                hintText: ApiEndpoints.emulatorAndroidBaseUrl,
                errorText: _errorText,
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                ActionChip(
                  label: const Text('Emulator (10.0.2.2)'),
                  onPressed: () => setState(() {
                    _controller.text = ApiEndpoints.emulatorAndroidBaseUrl;
                    _errorText = null;
                  }),
                ),
                ActionChip(
                  label: const Text('USB / Local (127.0.0.1)'),
                  onPressed: () => setState(() {
                    _controller.text = ApiEndpoints.loopbackBaseUrl;
                    _errorText = null;
                  }),
                ),
              ],
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () async {
            final navigator = Navigator.of(context);
            try {
              await widget.storage.clearServerUrl();
            } catch (_) {}
            ApiEndpoints.baseUrl = ApiEndpoints.defaultBaseUrl;
            await ApiEndpoints.resolveReachableAndroidBaseUrl();
            if (mounted) navigator.pop(true);
          },
          child: const Text('Auto Detect'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          onPressed: () async {
            final navigator = Navigator.of(context);
            final normalized = ApiEndpoints.normalizeBaseUrl(_controller.text);
            final uri = Uri.tryParse(normalized);
            final validScheme = kReleaseMode
                ? (uri?.scheme == 'https')
                : (uri?.scheme == 'http' || uri?.scheme == 'https');
            if (uri == null || !validScheme || uri.host.isEmpty) {
              setState(() {
                _errorText = kReleaseMode
                    ? 'Enter a valid https:// URL'
                    : 'Enter a valid http:// or https:// URL';
              });
              return;
            }
            ApiEndpoints.setBaseUrl(normalized);
            try {
              await widget.storage.saveServerUrl(normalized);
            } catch (_) {}
            if (mounted) navigator.pop(true);
          },
          child: const Text('Save'),
        ),
      ],
    );
  }
}
