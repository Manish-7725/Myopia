import 'package:material_ui/material_ui.dart';
import 'package:mobile/core/theme/app_theme.dart';
import 'package:mobile/core/update/app_update_dialog.dart';
import 'package:mobile/core/update/app_update_service.dart';
import 'package:mobile/features/dashboard/presentation/screens/clinician_profile_screen.dart';
import 'package:mobile/features/dashboard/presentation/screens/overview_screen.dart';
import 'package:mobile/features/clinical_entry/presentation/screens/clinical_entry_wizard.dart';
import 'package:mobile/features/students/presentation/screens/students_screen.dart';

class DashboardShell extends StatefulWidget {
  final AppUpdateService? updateService;
  final bool enableAutoUpdateCheck;

  const DashboardShell({
    super.key,
    this.updateService,
    this.enableAutoUpdateCheck = true,
  });

  @override
  State<DashboardShell> createState() => _DashboardShellState();
}

class _DashboardShellState extends State<DashboardShell> {
  static bool _hasCheckedUpdateThisSession = false;

  int _currentIndex = 0;
  int _screeningRevision = 0;
  final _overviewRefreshSignal = ValueNotifier<int>(0);
  final _studentsRefreshSignal = ValueNotifier<int>(0);
  late final AppUpdateService _updateService =
      widget.updateService ?? AppUpdateService();

  @override
  void initState() {
    super.initState();
    if (widget.enableAutoUpdateCheck &&
        !_hasCheckedUpdateThisSession &&
        _updateService.isSupported) {
      _hasCheckedUpdateThisSession = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _checkForAppUpdate();
      });
    }
  }

  Future<void> _checkForAppUpdate() async {
    final result = await _updateService.checkForUpdate(silent: true);
    if (!mounted || result == null || !result.hasUpdate) return;
    await showAppUpdateDialog(
      context: context,
      updateService: _updateService,
      installed: result.installed,
      release: result.availableRelease!,
    );
  }

  @override
  void dispose() {
    _overviewRefreshSignal.dispose();
    _studentsRefreshSignal.dispose();
    super.dispose();
  }

  void _navigateToIndex(int index) {
    ScaffoldMessenger.maybeOf(context)?.clearSnackBars();
    setState(() => _currentIndex = index);
    if (index == 0) {
      _overviewRefreshSignal.value++;
    } else if (index == 1) {
      _studentsRefreshSignal.value++;
    }
  }

  void _handleScreeningFinished() {
    setState(() {
      _screeningRevision++;
      _currentIndex = 0;
    });
    _overviewRefreshSignal.value++;
    _studentsRefreshSignal.value++;
  }

  @override
  Widget build(BuildContext context) {
    final isTablet = AppTheme.isTablet(context);
    final accent = AppTheme.accentColor(context);

    final pages = [
      // Tab 0: Overview Dashboard
      OverviewScreen(
        onStartScreening: () => _navigateToIndex(2),
        onViewStudents: () => _navigateToIndex(1),
        onOpenProfile: () => _navigateToIndex(3),
        refreshSignal: _overviewRefreshSignal,
      ),

      StudentsScreen(
        onStartScreening: () => _navigateToIndex(2),
        refreshSignal: _studentsRefreshSignal,
      ),

      // Tab 2: Clinical Examination Intake Wizard (preserved across tab switches)
      ClinicalEntryWizard(
        key: ValueKey('screening_wizard_$_screeningRevision'),
        onFinished: _handleScreeningFinished,
      ),

      // Tab 3: Clinician Profile & Password Management
      ClinicianProfileScreen(
        onProfileUpdated: () => _overviewRefreshSignal.value++,
        updateService: _updateService,
      ),
    ];

    if (isTablet) {
      // Tablet Layout: Scroll-safe Navigation Rail on Left
      return Scaffold(
        body: Row(
          children: [
            LayoutBuilder(
              builder: (context, constraints) {
                return SingleChildScrollView(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      minHeight: constraints.maxHeight,
                    ),
                    child: IntrinsicHeight(
                      child: NavigationRail(
                        selectedIndex: _currentIndex,
                        onDestinationSelected: _navigateToIndex,
                        labelType: NavigationRailLabelType.all,
                        leading: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 20.0),
                          child: Container(
                            width: 48,
                            height: 48,
                            decoration: BoxDecoration(
                              color: accent.withValues(alpha: 0.15),
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: Icon(
                              Icons.visibility,
                              color: accent,
                              size: 28,
                            ),
                          ),
                        ),
                        destinations: [
                          NavigationRailDestination(
                            icon: const Icon(Icons.dashboard_outlined),
                            selectedIcon: Icon(Icons.dashboard, color: accent),
                            label: const Text('Overview'),
                          ),
                          NavigationRailDestination(
                            icon: const Icon(Icons.people_outline),
                            selectedIcon: Icon(Icons.people, color: accent),
                            label: const Text('Students'),
                          ),
                          NavigationRailDestination(
                            icon: const Icon(Icons.add_circle_outline),
                            selectedIcon: Icon(Icons.add_circle, color: accent),
                            label: const Text('Screening'),
                          ),
                          NavigationRailDestination(
                            icon: const Icon(Icons.person_outline),
                            selectedIcon: Icon(Icons.person, color: accent),
                            label: const Text('Profile'),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
            const VerticalDivider(thickness: 1, width: 1),
            Expanded(
              child: IndexedStack(index: _currentIndex, children: pages),
            ),
          ],
        ),
      );
    }

    // Phone Layout: Bottom Navigation Bar
    return Scaffold(
      body: IndexedStack(index: _currentIndex, children: pages),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _currentIndex,
        onDestinationSelected: _navigateToIndex,
        destinations: [
          NavigationDestination(
            icon: const Icon(Icons.dashboard_outlined),
            selectedIcon: Icon(Icons.dashboard, color: accent),
            label: 'Overview',
          ),
          NavigationDestination(
            icon: const Icon(Icons.people_outline),
            selectedIcon: Icon(Icons.people, color: accent),
            label: 'Students',
          ),
          NavigationDestination(
            icon: const Icon(Icons.add_circle_outline),
            selectedIcon: Icon(Icons.add_circle, color: accent),
            label: 'Screening',
          ),
          NavigationDestination(
            icon: const Icon(Icons.person_outline),
            selectedIcon: Icon(Icons.person, color: accent),
            label: 'Profile',
          ),
        ],
      ),
    );
  }
}
