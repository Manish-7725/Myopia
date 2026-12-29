import 'package:material_ui/material_ui.dart';
import 'package:mobile/core/auth/local_auth_service.dart';
import 'package:mobile/core/routing/app_router.dart';
import 'package:mobile/core/theme/app_theme.dart';
import 'package:mobile/core/update/app_update_dialog.dart';
import 'package:mobile/core/update/app_update_service.dart';
import 'package:mobile/features/auth/data/auth_repository.dart';
import 'package:mobile/features/auth/presentation/logout_helper.dart';

class ClinicianProfileScreen extends StatefulWidget {
  final VoidCallback? onProfileUpdated;
  final AuthRepository? authRepository;
  final LocalAuthService? localAuthService;
  final AppUpdateService? updateService;

  const ClinicianProfileScreen({
    super.key,
    this.onProfileUpdated,
    this.authRepository,
    this.localAuthService,
    this.updateService,
  });

  @override
  State<ClinicianProfileScreen> createState() => _ClinicianProfileScreenState();
}

class _ClinicianProfileScreenState extends State<ClinicianProfileScreen> {
  late final AuthRepository _authRepo;
  late final LocalAuthService _localAuth;
  late final AppUpdateService _updateService;
  final _formKey = GlobalKey<FormState>();
  final _usernameController = TextEditingController();
  final _currentPasswordController = TextEditingController();
  final _newPasswordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();

  UserProfile? _profile;
  InstalledAppVersion? _installedVersion;
  bool _isLoading = true;
  bool _isSaving = false;
  bool _isCheckingUpdate = false;
  bool _changePassword = false;
  bool _biometricSupported = false;
  bool _biometricLockEnabled = true;
  bool _obscureCurrent = true;
  bool _obscureNew = true;
  bool _obscureConfirm = true;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _authRepo = widget.authRepository ?? AuthRepository();
    _localAuth = widget.localAuthService ?? LocalAuthService();
    _updateService = widget.updateService ?? AppUpdateService();
    _loadProfile();
    _loadInstalledVersion();
  }

  Future<void> _loadInstalledVersion() async {
    final version = await _updateService.getInstalledVersion();
    if (!mounted || version == null) return;
    setState(() => _installedVersion = version);
  }

  Future<void> _checkForUpdates() async {
    if (_isCheckingUpdate) return;
    setState(() => _isCheckingUpdate = true);
    try {
      final result = await _updateService.checkForUpdate(silent: false);
      if (!mounted) return;
      setState(() => _isCheckingUpdate = false);
      if (result == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('In-app APK updates are available on Android devices.'),
          ),
        );
        return;
      }
      if (result.hasUpdate) {
        await showAppUpdateDialog(
          context: context,
          updateService: _updateService,
          installed: result.installed,
          release: result.availableRelease!,
        );
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'You are on the latest version (${result.installed.displayLabel}).',
            ),
            backgroundColor: AppTheme.successColor,
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _isCheckingUpdate = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(e.toString().replaceFirst('Exception: ', '')),
          backgroundColor: AppTheme.errorColor,
        ),
      );
    }
  }

  @override
  void dispose() {
    _usernameController.dispose();
    _currentPasswordController.dispose();
    _newPasswordController.dispose();
    _confirmPasswordController.dispose();
    super.dispose();
  }

  Future<void> _loadProfile() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final profile = await _authRepo.getProfile();
      final bioEnabled = await _authRepo.isBiometricLockEnabled();
      if (!mounted) return;
      setState(() {
        _profile = profile;
        _usernameController.text = profile.username;
        _biometricLockEnabled = bioEnabled;
        _isLoading = false;
      });
      _loadBiometricSupport();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = e.toString().replaceFirst('Exception: ', '');
        _isLoading = false;
      });
    }
  }

  Future<void> _loadBiometricSupport() async {
    final supported = await _localAuth.isDeviceSupported();
    if (!mounted) return;
    setState(() => _biometricSupported = supported);
  }

  void _clearPasswordFields() {
    _currentPasswordController.clear();
    _newPasswordController.clear();
    _confirmPasswordController.clear();
  }

  Future<void> _saveProfile() async {
    if (!(_formKey.currentState?.validate() ?? false) || _isSaving) {
      return;
    }

    setState(() => _isSaving = true);
    try {
      final result = await _authRepo.updateProfile(
        username: _usernameController.text,
        currentPassword: _changePassword
            ? _currentPasswordController.text
            : null,
        newPassword: _changePassword ? _newPasswordController.text : null,
      );

      if (!mounted) return;
      setState(() {
        _isSaving = false;
        _profile = result.user;
        _usernameController.text = result.user.username;
        if (!result.requiresReauth) {
          _changePassword = false;
          _clearPasswordFields();
        }
      });

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(result.message),
          backgroundColor: AppTheme.successColor,
        ),
      );

      widget.onProfileUpdated?.call();

      if (result.requiresReauth) {
        await _authRepo.logout();
        if (!mounted) return;
        AppRouter.goToLogin(context);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _isSaving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(e.toString().replaceFirst('Exception: ', '')),
          backgroundColor: AppTheme.errorColor,
        ),
      );
    }
  }

  Widget _buildPasswordField({
    required TextEditingController controller,
    required String labelText,
    required IconData prefixIcon,
    required bool obscureText,
    required VoidCallback onToggleObscure,
    required String? Function(String?) validator,
  }) {
    return TextFormField(
      controller: controller,
      obscureText: obscureText,
      decoration: InputDecoration(
        labelText: labelText,
        prefixIcon: Icon(prefixIcon),
        suffixIcon: IconButton(
          tooltip: obscureText ? 'Show password' : 'Hide password',
          icon: Icon(obscureText ? Icons.visibility_off : Icons.visibility),
          onPressed: onToggleObscure,
        ),
      ),
      validator: validator,
    );
  }

  Widget _buildHeaderCard(Color accent, Color muted) {
    final username = _profile?.username ?? '';
    return Card(
      elevation: 2,
      child: Padding(
        padding: const EdgeInsets.all(20.0),
        child: Row(
          children: [
            CircleAvatar(
              radius: 30,
              backgroundColor: accent.withValues(alpha: 0.15),
              child: Text(
                username.isNotEmpty ? username[0].toUpperCase() : 'C',
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.bold,
                  color: accent,
                ),
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Dr. $username',
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    _profile?.email ?? '',
                    style: TextStyle(fontSize: 13, color: muted),
                  ),
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      _profile?.role == 'admin'
                          ? 'STUDY ADMIN'
                          : 'CLINICAL INVESTIGATOR',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        color: accent,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isTablet = AppTheme.isTablet(context);
    final accent = AppTheme.accentColor(context);
    final muted = AppTheme.mutedTextColor(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Clinician Profile'),
        actions: [
          IconButton(
            tooltip: 'Refresh profile',
            icon: const Icon(Icons.refresh),
            onPressed: _loadProfile,
          ),
        ],
      ),
      body: SafeArea(
        child: _isLoading
            ? const Center(child: CircularProgressIndicator())
            : _errorMessage != null
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(24.0),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.error_outline,
                        size: 48,
                        color: AppTheme.errorColor,
                      ),
                      const SizedBox(height: 12),
                      Text(_errorMessage!, textAlign: TextAlign.center),
                      const SizedBox(height: 16),
                      ElevatedButton(
                        onPressed: _loadProfile,
                        child: const Text('Retry'),
                      ),
                    ],
                  ),
                ),
              )
            : RefreshIndicator(
                onRefresh: _loadProfile,
                child: SingleChildScrollView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.all(20.0),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: isTablet ? 700 : 500,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _buildHeaderCard(accent, muted),
                          const SizedBox(height: 16),
                          Card(
                            elevation: 1,
                            child: Padding(
                              padding: const EdgeInsets.all(20.0),
                              child: Form(
                                key: _formKey,
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    const Text(
                                      'Account Details',
                                      style: TextStyle(
                                        fontSize: 16,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                    const SizedBox(height: 16),
                                    TextFormField(
                                      controller: _usernameController,
                                      decoration: const InputDecoration(
                                        labelText: 'Username',
                                        prefixIcon: Icon(Icons.person_outline),
                                      ),
                                      textInputAction: TextInputAction.next,
                                      validator: (value) {
                                        if (value == null ||
                                            value.trim().isEmpty) {
                                          return 'Username is required';
                                        }
                                        return null;
                                      },
                                    ),
                                    const SizedBox(height: 12),
                                    TextFormField(
                                      key: ValueKey(_profile?.email ?? ''),
                                      initialValue: _profile?.email ?? '',
                                      readOnly: true,
                                      enabled: false,
                                      decoration: const InputDecoration(
                                        labelText: 'Email Address',
                                        prefixIcon: Icon(Icons.email_outlined),
                                      ),
                                    ),
                                    const SizedBox(height: 12),
                                    SwitchListTile(
                                      contentPadding: EdgeInsets.zero,
                                      title: const Text('Biometric Quick Unlock'),
                                      subtitle: Text(
                                        _biometricSupported
                                            ? 'Unlock saved sessions with device fingerprint or Face ID'
                                            : 'Biometric authentication is not available on this device',
                                      ),
                                      value:
                                          _biometricSupported &&
                                          _biometricLockEnabled,
                                      onChanged: _biometricSupported
                                          ? (val) async {
                                              await _authRepo
                                                  .setBiometricLockEnabled(val);
                                              if (!mounted) return;
                                              setState(
                                                () => _biometricLockEnabled =
                                                    val,
                                              );
                                            }
                                          : null,
                                    ),
                                    SwitchListTile(
                                      contentPadding: EdgeInsets.zero,
                                      title: const Text('Change Password'),
                                      subtitle: const Text(
                                        'Requires current password verification',
                                      ),
                                      value: _changePassword,
                                      onChanged: (val) {
                                        setState(() {
                                          _changePassword = val;
                                          if (!val) _clearPasswordFields();
                                        });
                                      },
                                    ),
                                    if (_changePassword) ...[
                                      const SizedBox(height: 12),
                                      _buildPasswordField(
                                        controller: _currentPasswordController,
                                        labelText: 'Current Password',
                                        prefixIcon: Icons.lock_outline,
                                        obscureText: _obscureCurrent,
                                        onToggleObscure: () => setState(
                                          () => _obscureCurrent =
                                              !_obscureCurrent,
                                        ),
                                        validator: (value) {
                                          if (_changePassword &&
                                              (value == null ||
                                                  value.isEmpty)) {
                                            return 'Current password is required';
                                          }
                                          return null;
                                        },
                                      ),
                                      const SizedBox(height: 12),
                                      _buildPasswordField(
                                        controller: _newPasswordController,
                                        labelText: 'New Password',
                                        prefixIcon: Icons.password_outlined,
                                        obscureText: _obscureNew,
                                        onToggleObscure: () => setState(
                                          () => _obscureNew = !_obscureNew,
                                        ),
                                        validator: (value) {
                                          if (!_changePassword) return null;
                                          if (value == null || value.isEmpty) {
                                            return 'New password is required';
                                          }
                                          if (value.length < 8) {
                                            return 'Use at least 8 characters';
                                          }
                                          return null;
                                        },
                                      ),
                                      const SizedBox(height: 12),
                                      _buildPasswordField(
                                        controller: _confirmPasswordController,
                                        labelText: 'Confirm New Password',
                                        prefixIcon: Icons.lock_reset_outlined,
                                        obscureText: _obscureConfirm,
                                        onToggleObscure: () => setState(
                                          () => _obscureConfirm =
                                              !_obscureConfirm,
                                        ),
                                        validator: (value) {
                                          if (!_changePassword) return null;
                                          if (value !=
                                              _newPasswordController.text) {
                                            return 'Passwords do not match';
                                          }
                                          return null;
                                        },
                                      ),
                                    ],
                                    const SizedBox(height: 20),
                                    ElevatedButton.icon(
                                      style: ElevatedButton.styleFrom(
                                        minimumSize: const Size(
                                          double.infinity,
                                          48,
                                        ),
                                      ),
                                      onPressed:
                                          _isSaving ? null : _saveProfile,
                                      icon: _isSaving
                                          ? const SizedBox(
                                              width: 18,
                                              height: 18,
                                              child: CircularProgressIndicator(
                                                strokeWidth: 2,
                                                color: Colors.white,
                                              ),
                                            )
                                          : const Icon(Icons.save_outlined),
                                      label: Text(
                                        _isSaving
                                            ? 'Saving Changes...'
                                            : 'Save Profile',
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                          if (_updateService.isSupported) ...[
                            const SizedBox(height: 16),
                            Card(
                              elevation: 1,
                              child: Padding(
                                padding: const EdgeInsets.all(20.0),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.stretch,
                                  children: [
                                    const Text(
                                      'App Updates',
                                      style: TextStyle(
                                        fontSize: 16,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                    const SizedBox(height: 6),
                                    Text(
                                      _installedVersion != null
                                          ? 'Installed: ${_installedVersion!.displayLabel}'
                                          : 'Check for the latest signed release.',
                                      style: TextStyle(
                                        fontSize: 13,
                                        color: muted,
                                      ),
                                    ),
                                    const SizedBox(height: 12),
                                    OutlinedButton.icon(
                                      style: OutlinedButton.styleFrom(
                                        minimumSize: const Size(
                                          double.infinity,
                                          46,
                                        ),
                                      ),
                                      onPressed: _isCheckingUpdate
                                          ? null
                                          : _checkForUpdates,
                                      icon: _isCheckingUpdate
                                          ? const SizedBox(
                                              width: 16,
                                              height: 16,
                                              child: CircularProgressIndicator(
                                                strokeWidth: 2,
                                              ),
                                            )
                                          : const Icon(Icons.system_update),
                                      label: Text(
                                        _isCheckingUpdate
                                            ? 'Checking for Updates...'
                                            : 'Check for Updates',
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                          const SizedBox(height: 16),
                          OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size(double.infinity, 48),
                              foregroundColor: AppTheme.errorColor,
                              side: BorderSide(
                                color: AppTheme.errorColor.withValues(
                                  alpha: 0.4,
                                ),
                              ),
                            ),
                            onPressed: () =>
                                confirmAndLogout(context, _authRepo),
                            icon: const Icon(Icons.logout),
                            label: const Text('Log Out'),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
      ),
    );
  }
}
