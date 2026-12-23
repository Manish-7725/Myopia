import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:mobile/core/sync/sync_service.dart';
import 'package:mobile/core/theme/app_theme.dart';
import 'package:mobile/features/auth/data/auth_repository.dart';
import 'package:mobile/features/auth/presentation/logout_helper.dart';
import 'package:mobile/features/dashboard/data/dashboard.dart';
import 'package:mobile/features/dashboard/presentation/screens/clinician_profile_screen.dart';
import 'package:mobile/features/biometrics/presentation/screens/eye_analysis_screen.dart';
import 'package:mobile/features/biometrics/presentation/screens/face_scanner_screen.dart';

class OverviewScreen extends StatefulWidget {
  final VoidCallback onStartScreening;
  final VoidCallback onViewStudents;
  final VoidCallback? onOpenProfile;
  final Listenable? refreshSignal;

  const OverviewScreen({
    super.key,
    required this.onStartScreening,
    required this.onViewStudents,
    this.onOpenProfile,
    this.refreshSignal,
  });

  @override
  State<OverviewScreen> createState() => _OverviewScreenState();
}

class _OverviewScreenState extends State<OverviewScreen> {
  final _dashRepo = DashboardRepository();
  final _authRepo = AuthRepository();
  final _syncService = SyncService();

  int _pendingSyncCount = 0;
  bool _isSyncing = false;

  DashboardOverview? _overview;
  String _clinicianName = 'Clinician';
  bool _isLoading = true;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    widget.refreshSignal?.addListener(_loadDashboardData);
    _loadDashboardData();
  }

  @override
  void didUpdateWidget(covariant OverviewScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.refreshSignal != widget.refreshSignal) {
      oldWidget.refreshSignal?.removeListener(_loadDashboardData);
      widget.refreshSignal?.addListener(_loadDashboardData);
    }
  }

  @override
  void dispose() {
    widget.refreshSignal?.removeListener(_loadDashboardData);
    super.dispose();
  }

  Future<void> _loadDashboardData() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final count = await _syncService.getPendingCount();
      final name = await _dashRepo.getClinicianUsername();
      if (mounted) {
        setState(() {
          _pendingSyncCount = count;
          _clinicianName = (name != null && name.isNotEmpty) ? name : 'Clinician';
        });
      }

      final data = await _dashRepo.fetchOverview();

      if (mounted) {
        setState(() {
          _overview = data;
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _errorMessage = e.toString().replaceFirst('Exception: ', '');
          _isLoading = false;
        });
      }
    }
  }

  Future<void> _handleManualSync() async {
    if (_isSyncing || _pendingSyncCount == 0) return;

    setState(() => _isSyncing = true);
    final res = await _syncService.syncAll();
    final count = await _syncService.getPendingCount();

    if (mounted) {
      setState(() {
        _isSyncing = false;
        _pendingSyncCount = count;
      });

      final droppedCount = res['dropped'] ?? 0;
      final summaryText = droppedCount > 0
          ? 'Sync complete: ${res['synced']} uploaded, ${res['failed']} failed ($droppedCount rejected by server validation)'
          : 'Sync complete: ${res['synced']} uploaded, ${res['failed']} pending';

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(summaryText),
          backgroundColor: res['failed'] == 0
              ? AppTheme.successColor
              : AppTheme.warningColor,
        ),
      );

      _loadDashboardData();
    }
  }

  Future<void> _openProfile() async {
    if (widget.onOpenProfile != null) {
      widget.onOpenProfile!();
      return;
    }
    await Navigator.push<void>(
      context,
      MaterialPageRoute(builder: (_) => const ClinicianProfileScreen()),
    );
    if (mounted) {
      _loadDashboardData();
    }
  }

  Future<void> _handleLogout() => confirmAndLogout(context, _authRepo);

  Future<void> _openEyeAnalysis() async {
    final shouldStartScreening = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => const EyeAnalysisScreen()),
    );
    if (shouldStartScreening == true && mounted) {
      widget.onStartScreening();
    }
  }

  @override
  Widget build(BuildContext context) {
    final isTablet = AppTheme.isTablet(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Clinical Study Dashboard'),
        actions: [
          IconButton(
            tooltip: 'Clinician profile',
            icon: const Icon(Icons.account_circle_outlined),
            onPressed: _openProfile,
          ),
          IconButton(
            tooltip: 'Refresh data',
            icon: const Icon(Icons.refresh),
            onPressed: _loadDashboardData,
          ),
          IconButton(
            tooltip: 'Log out',
            icon: const Icon(Icons.logout),
            onPressed: _handleLogout,
          ),
        ],
      ),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _loadDashboardData,
          child: SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(20.0),
            child: Center(
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: isTablet ? 900 : 500),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // 1. Clinician Header Banner
                    _buildClinicianCard(context),
                    const SizedBox(height: 16),

                    // 2. Offline Sync Status Pill
                    _buildSyncStatusBanner(),
                    const SizedBox(height: 24),

                    // 3. Metric Cards Grid
                    if (_isLoading)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 40.0),
                        child: Center(child: CircularProgressIndicator()),
                      )
                    else if (_errorMessage != null)
                      _buildErrorCard()
                    else
                      _buildMetricCards(isTablet),

                    const SizedBox(height: 28),

                    // 4. Quick Actions
                    const Text(
                      'Clinical Field Actions',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 14),
                    _buildActionButtons(isTablet),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildClinicianCard(BuildContext context) {
    final muted = AppTheme.mutedTextColor(context);
    return Card(
      elevation: 2,
      child: InkWell(
        onTap: _openProfile,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.all(20.0),
          child: Row(
            children: [
              CircleAvatar(
                radius: 28,
                backgroundColor: AppTheme.primaryColor.withValues(alpha: 0.15),
                child: const Icon(
                  Icons.person,
                  size: 32,
                  color: AppTheme.primaryColor,
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Welcome, Dr. $_clinicianName',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: Theme.of(context).colorScheme.onSurface,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Pediatric Field Screening • Tap to view profile',
                      style: TextStyle(fontSize: 13, color: muted),
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right, color: muted),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSyncStatusBanner() {
    final hasPending = _pendingSyncCount > 0;
    final bannerTextColor = hasPending
        ? AppTheme.bannerWarningText(context)
        : AppTheme.bannerSuccessText(context);

    return InkWell(
      onTap: hasPending ? _handleManualSync : null,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          color: (hasPending ? AppTheme.warningColor : AppTheme.successColor)
              .withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: (hasPending ? AppTheme.warningColor : AppTheme.successColor)
                .withValues(alpha: 0.35),
          ),
        ),
        child: Row(
          children: [
            if (_isSyncing)
              const SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: AppTheme.warningColor,
                ),
              )
            else
              Icon(
                hasPending
                    ? Icons.sync_problem_outlined
                    : Icons.cloud_done_outlined,
                color: bannerTextColor,
                size: 22,
              ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                hasPending
                    ? 'Offline Queue: $_pendingSyncCount screening(s) pending • Tap to Sync'
                    : 'Online Mode: Cloud database connected & live synced',
                style: TextStyle(
                  fontSize: 13,
                  color: bannerTextColor,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            if (hasPending && !_isSyncing)
              Icon(Icons.refresh, size: 18, color: bannerTextColor),
          ],
        ),
      ),
    );
  }

  Widget _buildMetricCards(bool isTablet) {
    final overview = _overview!;

    final items = [
      _MetricData(
        title: 'Enrolled Students',
        value: '${overview.totalStudents}',
        icon: Icons.school_outlined,
        color: const Color(0xFF0D9488),
      ),
      _MetricData(
        title: 'Total Visits',
        value: '${overview.totalVisits}',
        icon: Icons.remove_red_eye_outlined,
        color: const Color(0xFF3B82F6),
      ),
      _MetricData(
        title: 'Today\'s Screenings',
        value: '${overview.todayEntries}',
        icon: Icons.event_available_outlined,
        color: const Color(0xFF10B981),
      ),
      _MetricData(
        title: 'Pending Follow-ups',
        value: '${overview.pendingCount}',
        icon: Icons.schedule_outlined,
        color: overview.overdueCount > 0
            ? const Color(0xFFEF4444)
            : const Color(0xFFF59E0B),
      ),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = (isTablet && constraints.maxWidth >= 720) ? 4 : 2;
        final textScale = AppTheme.textScaleFactor(context);
        final cardHeight = math.max(138.0, 92.0 + 46.0 * textScale);

        return GridView.builder(
          physics: const NeverScrollableScrollPhysics(),
          shrinkWrap: true,
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: columns,
            mainAxisSpacing: 14,
            crossAxisSpacing: 14,
            mainAxisExtent: cardHeight,
          ),
          itemCount: items.length,
          itemBuilder: (context, index) {
            final item = items[index];
            return Card(
              elevation: 2,
              child: Padding(
                padding: const EdgeInsets.all(14.0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: item.color.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Icon(item.icon, color: item.color, size: 22),
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Text(
                            item.value,
                            style: const TextStyle(
                              fontSize: 24,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          item.title,
                          style: TextStyle(
                            fontSize: 12,
                            color: AppTheme.mutedTextColor(context),
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildErrorCard() {
    return Card(
      color: AppTheme.errorColor.withValues(alpha: 0.1),
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          children: [
            const Icon(Icons.cloud_off, color: AppTheme.errorColor, size: 36),
            const SizedBox(height: 8),
            Text(_errorMessage!, textAlign: TextAlign.center),
            const SizedBox(height: 8),
            TextButton(
              onPressed: _loadDashboardData,
              child: const Text('Try Again'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildActionButtons(bool isTablet) {
    final accent = AppTheme.accentColor(context);
    final textScale = AppTheme.textScaleFactor(context);

    final primaryAction = ElevatedButton.icon(
      style: ElevatedButton.styleFrom(
        padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 12),
      ),
      onPressed: widget.onStartScreening,
      icon: const Icon(Icons.add_circle_outline),
      label: const Text('New Screening'),
    );

    final secondaryAction = OutlinedButton.icon(
      style: OutlinedButton.styleFrom(
        padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 12),
        side: BorderSide(color: accent),
      ),
      onPressed: widget.onViewStudents,
      icon: Icon(Icons.people_outline, color: accent),
      label: Text('View Cohort', style: TextStyle(color: accent)),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            final stackButtons = constraints.maxWidth < 340 || textScale >= 1.3;
            if (stackButtons) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  primaryAction,
                  const SizedBox(height: 12),
                  secondaryAction,
                ],
              );
            }
            return Row(
              children: [
                Expanded(child: primaryAction),
                const SizedBox(width: 14),
                Expanded(child: secondaryAction),
              ],
            );
          },
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(
            minimumSize: const Size(double.infinity, 50),
            backgroundColor: accent.withValues(alpha: 0.08),
            side: BorderSide(color: accent.withValues(alpha: 0.4)),
          ),
          onPressed: () {
            Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const FaceScannerScreen()),
            );
          },
          icon: Icon(Icons.face_retouching_natural, color: accent),
          label: Text(
            'Scan Student Face to Re-Identify',
            style: TextStyle(color: accent, fontWeight: FontWeight.bold),
          ),
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(
            minimumSize: const Size(double.infinity, 50),
            backgroundColor: AppTheme.infoColor.withValues(alpha: 0.08),
            side: BorderSide(color: AppTheme.infoColor.withValues(alpha: 0.4)),
          ),
          onPressed: _openEyeAnalysis,
          icon: const Icon(
            Icons.remove_red_eye_outlined,
            color: AppTheme.infoColor,
          ),
          label: const Text(
            'Eye Image Analysis',
            style: TextStyle(
              color: AppTheme.infoColor,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
      ],
    );
  }
}

class _MetricData {
  final String title;
  final String value;
  final IconData icon;
  final Color color;

  _MetricData({
    required this.title,
    required this.value,
    required this.icon,
    required this.color,
  });
}
