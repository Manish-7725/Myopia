import 'package:material_ui/material_ui.dart';
import 'package:mobile/core/auth/local_auth_service.dart';
import 'package:mobile/core/storage/secure_storage_service.dart';
import 'package:mobile/core/theme/app_theme.dart';

/// Locks an authenticated session after being backgrounded for [lockTimeout]
/// (default: 10 minutes), requiring fingerprint / Face ID unlock without
/// deleting stored tokens or unsynced offline screenings.
class SessionLockGate extends StatefulWidget {
  final Widget child;
  final Duration lockTimeout;
  final LocalAuthService? localAuthService;
  final SecureStorageService? storage;
  final DateTime Function()? nowProvider;
  final VoidCallback? onSignInWithPassword;
  final bool Function()? shouldLock;

  const SessionLockGate({
    super.key,
    required this.child,
    this.lockTimeout = const Duration(minutes: 10),
    this.localAuthService,
    this.storage,
    this.nowProvider,
    this.onSignInWithPassword,
    this.shouldLock,
  });

  @override
  State<SessionLockGate> createState() => _SessionLockGateState();
}

class _SessionLockGateState extends State<SessionLockGate>
    with WidgetsBindingObserver {
  late final LocalAuthService _localAuth =
      widget.localAuthService ?? LocalAuthService();
  late final SecureStorageService _storage =
      widget.storage ?? SecureStorageService();

  DateTime? _backgroundedAt;
  bool _isLocked = false;
  bool _isUnlocking = false;
  String? _errorMessage;

  DateTime _now() => (widget.nowProvider ?? DateTime.now)();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      _backgroundedAt ??= _now();
      return;
    }

    if (state == AppLifecycleState.resumed) {
      final pausedAt = _backgroundedAt;
      _backgroundedAt = null;
      if (pausedAt != null &&
          _now().difference(pausedAt) >= widget.lockTimeout) {
        _lockIfAuthenticated();
      }
    }
  }

  Future<void> _lockIfAuthenticated() async {
    if (widget.shouldLock != null && !widget.shouldLock!()) return;
    try {
      final usable = await _storage.hasUsableSession();
      final lockEnabled = await _storage.isBiometricLockEnabled();
      final supported = await _localAuth.isDeviceSupported();
      if (!mounted) return;
      if (usable && lockEnabled && supported) {
        setState(() {
          _isLocked = true;
          _errorMessage = null;
        });
      }
    } catch (_) {
      // Ignore storage/plugin unavailability on headless test runners.
    }
  }

  Future<void> _unlockWithBiometrics() async {
    if (_isUnlocking) return;
    setState(() {
      _isUnlocking = true;
      _errorMessage = null;
    });

    final outcome = await _localAuth.authenticateSession(
      reason: 'Use fingerprint or Face ID to resume your clinical session',
    );
    if (!mounted) return;

    if (outcome.authenticated) {
      final usable = await _storage.hasUsableSession();
      if (!mounted) return;
      if (!usable) {
        setState(() => _isUnlocking = false);
        await _fallbackToPasswordLogin();
        return;
      }
      setState(() {
        _isUnlocking = false;
        _isLocked = false;
        _errorMessage = null;
      });
    } else {
      setState(() {
        _isUnlocking = false;
        _errorMessage = outcome.errorMessage;
      });
    }
  }

  Future<void> _fallbackToPasswordLogin() async {
    await _storage.clearAll();
    if (!mounted) return;
    setState(() {
      _isLocked = false;
      _errorMessage = null;
    });
    widget.onSignInWithPassword?.call();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        ExcludeSemantics(
          excluding: _isLocked,
          child: IgnorePointer(ignoring: _isLocked, child: widget.child),
        ),
        if (_isLocked)
          Positioned.fill(
          child: Material(
            color: Theme.of(context).scaffoldBackgroundColor,
            child: SafeArea(
              child: Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(24),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 380),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Icon(
                          Icons.fingerprint,
                          size: 64,
                          color: AppTheme.primaryColor,
                        ),
                        const SizedBox(height: 16),
                        Text(
                          'Session Locked',
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.headlineSmall
                              ?.copyWith(fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'Your session was locked after inactivity. Unsynced offline records remain safe on this device.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: AppTheme.mutedTextColor(context),
                          ),
                        ),
                        if (_errorMessage != null) ...[
                          const SizedBox(height: 12),
                          Text(
                            _errorMessage!,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              color: AppTheme.errorColor,
                              fontSize: 13,
                            ),
                          ),
                        ],
                        const SizedBox(height: 24),
                        ElevatedButton.icon(
                          onPressed: _isUnlocking
                              ? null
                              : _unlockWithBiometrics,
                          icon: _isUnlocking
                              ? const SizedBox(
                                  height: 18,
                                  width: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : const Icon(Icons.fingerprint),
                          label: const Text(
                            'Unlock with Fingerprint / Face ID',
                          ),
                        ),
                        const SizedBox(height: 12),
                        OutlinedButton(
                          onPressed: _isUnlocking
                              ? null
                              : _fallbackToPasswordLogin,
                          child: const Text('Sign In with Password'),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
