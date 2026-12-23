import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:mobile/core/theme/app_theme.dart';
import 'package:mobile/features/biometrics/presentation/screens/face_scanner_screen.dart';
import 'package:mobile/features/clinical_entry/presentation/screens/followup_entry_wizard.dart';
import 'package:mobile/features/students/data/student.dart';
import 'package:mobile/features/students/presentation/screens/student_detail_screen.dart';

class StudentsScreen extends StatefulWidget {
  final VoidCallback onStartScreening;
  final Listenable? refreshSignal;

  const StudentsScreen({
    super.key,
    required this.onStartScreening,
    this.refreshSignal,
  });

  @override
  State<StudentsScreen> createState() => _StudentsScreenState();
}

class _StudentsScreenState extends State<StudentsScreen> {
  final _repo = StudentRepository();
  final _searchController = TextEditingController();
  Timer? _debounce;

  List<StudentSummary> _students = [];
  int _totalCount = 0;
  bool _isLoading = true;
  String? _errorMessage;

  String _selectedGender = 'All';
  DateTimeRange? _selectedDateRange;
  int _currentPage = 1;
  bool _hasMore = false;
  bool _isLoadingMore = false;
  int _requestSequence = 0;

  @override
  void initState() {
    super.initState();
    widget.refreshSignal?.addListener(_refreshFromSignal);
    _fetchStudents();
  }

  @override
  void didUpdateWidget(covariant StudentsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.refreshSignal != widget.refreshSignal) {
      oldWidget.refreshSignal?.removeListener(_refreshFromSignal);
      widget.refreshSignal?.addListener(_refreshFromSignal);
    }
  }

  void _refreshFromSignal() {
    if (!mounted) return;
    _fetchStudents();
  }

  @override
  void dispose() {
    widget.refreshSignal?.removeListener(_refreshFromSignal);
    _searchController.dispose();
    _debounce?.cancel();
    super.dispose();
  }

  void _onSearchChanged(String query) {
    setState(() {});
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 400), () {
      if (!mounted) return;
      _fetchStudents();
    });
  }

  String _formatShortDate(DateTime date) {
    final y = date.year.toString().padLeft(4, '0');
    final m = date.month.toString().padLeft(2, '0');
    final d = date.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  String _dateChipLabel() {
    final range = _selectedDateRange;
    if (range == null) return 'Visit Date';
    final start = _formatShortDate(range.start);
    final end = _formatShortDate(range.end);
    return start == end ? start : '$start → $end';
  }

  Future<void> _pickVisitDateRange() async {
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2000),
      lastDate: DateTime(now.year + 1, 12, 31),
      initialDateRange: _selectedDateRange,
      helpText: 'Filter by clinical visit date',
    );
    if (picked == null || !mounted) return;
    setState(() {
      _selectedDateRange = picked;
      _currentPage = 1;
    });
    _fetchStudents();
  }

  void _clearDateFilter() {
    setState(() {
      _selectedDateRange = null;
      _currentPage = 1;
    });
    _fetchStudents();
  }

  Future<void> _fetchStudents({bool isLoadMore = false}) async {
    final requestId = ++_requestSequence;
    final targetPage = isLoadMore ? _currentPage + 1 : 1;
    if (isLoadMore) {
      setState(() => _isLoadingMore = true);
    } else {
      setState(() {
        _isLoading = true;
        _errorMessage = null;
      });
    }

    try {
      final res = await _repo.fetchStudents(
        search: _searchController.text.trim(),
        gender: _selectedGender,
        visitFrom: _selectedDateRange?.start,
        visitTo: _selectedDateRange?.end,
        page: targetPage,
      );

      // Ignore stale responses if a newer search/filter request was fired meanwhile.
      if (!mounted || requestId != _requestSequence) return;
      setState(() {
        _currentPage = targetPage;
        if (isLoadMore) {
          _students.addAll(res.results);
          _isLoadingMore = false;
        } else {
          _students = res.results;
          _totalCount = res.count;
          _isLoading = false;
        }
        _hasMore = res.next != null;
      });
    } catch (e) {
      if (!mounted || requestId != _requestSequence) return;
      final msg = e.toString().replaceFirst('Exception: ', '');
      setState(() {
        if (!isLoadMore) {
          _errorMessage = msg;
        }
        _isLoading = false;
        _isLoadingMore = false;
      });
      if (isLoadMore) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to load more students: $msg'),
            backgroundColor: AppTheme.errorColor,
          ),
        );
      }
    }
  }

  void _loadNextPage() {
    if (_hasMore && !_isLoadingMore) {
      _fetchStudents(isLoadMore: true);
    }
  }

  void _showStudentQuickView(StudentSummary s) {
    final accent = AppTheme.accentColor(context);
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(
            24.0,
            24.0,
            24.0,
            24.0 + MediaQuery.viewInsetsOf(ctx).bottom,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  CircleAvatar(
                    radius: 28,
                    backgroundColor: accent.withValues(alpha: 0.15),
                    child: Text(
                      s.name.isNotEmpty ? s.name[0].toUpperCase() : 'S',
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
                          s.name,
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          s.studentId,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: accent,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  _buildStatusChip(s.status),
                ],
              ),
              const Divider(height: 28),
              _buildDetailRow(
                Icons.school_outlined,
                'School',
                s.schoolName.isEmpty ? 'Not specified' : s.schoolName,
              ),
              _buildDetailRow(
                Icons.cake_outlined,
                'Age & Gender',
                '${s.age} years • ${s.gender}',
              ),
              _buildDetailRow(
                Icons.event_available_outlined,
                'Last Visit',
                s.lastVisit,
              ),
              const SizedBox(height: 20),
              ElevatedButton.icon(
                onPressed: () {
                  Navigator.pop(ctx);
                  final navigator = Navigator.of(context);
                  navigator
                      .push(
                        MaterialPageRoute(
                          builder: (_) =>
                              StudentDetailScreen(studentId: s.studentId),
                        ),
                      )
                      .then((_) {
                        if (mounted) _fetchStudents();
                      });
                },
                icon: const Icon(Icons.person_search_outlined),
                label: const Text('View Clinical Profile & Timeline'),
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: () {
                  Navigator.pop(ctx);
                  final navigator = Navigator.of(context);
                  navigator
                      .push(
                        MaterialPageRoute(
                          builder: (_) => FollowupEntryWizard(
                            studentId: s.studentId,
                            studentName: s.name,
                            onFinished: () => navigator.pop(),
                          ),
                        ),
                      )
                      .then((_) {
                        if (mounted) _fetchStudents();
                      });
                },
                icon: const Icon(Icons.add_chart),
                label: const Text('Record Follow-up Visit'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildDetailRow(IconData icon, String label, String value) {
    final muted = AppTheme.mutedTextColor(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6.0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20, color: muted),
          const SizedBox(width: 12),
          Expanded(
            child: RichText(
              text: TextSpan(
                style: DefaultTextStyle.of(context).style.copyWith(fontSize: 14),
                children: [
                  TextSpan(
                    text: '$label: ',
                    style: TextStyle(color: muted),
                  ),
                  TextSpan(
                    text: value,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStatusChip(String status) {
    final isDark = AppTheme.isDark(context);
    Color bg;
    Color fg;
    switch (status.toLowerCase()) {
      case 'active':
        bg = AppTheme.successColor.withValues(alpha: 0.16);
        fg = isDark ? const Color(0xFF34D399) : const Color(0xFF047857);
        break;
      case 'flagged':
        bg = AppTheme.warningColor.withValues(alpha: 0.16);
        fg = isDark ? const Color(0xFFFBBF24) : const Color(0xFFB45309);
        break;
      default:
        bg = const Color(0xFF64748B).withValues(alpha: 0.16);
        fg = AppTheme.mutedTextColor(context);
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        status.toUpperCase(),
        style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: fg),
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
        title: const Text('Student Cohort Directory'),
        actions: [
          IconButton(
            tooltip: 'Refresh cohort',
            icon: const Icon(Icons.refresh),
            onPressed: () {
              _currentPage = 1;
              _fetchStudents();
            },
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: isTablet ? 900 : double.infinity,
            ),
            child: RefreshIndicator(
              onRefresh: () async {
                _currentPage = 1;
                await _fetchStudents();
              },
              child: CustomScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                slivers: [
                  SliverToBoxAdapter(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // 1. Search Bar & Filter Pills
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                          child: TextField(
                            controller: _searchController,
                            onChanged: _onSearchChanged,
                            decoration: InputDecoration(
                              hintText: 'Search by student name, ID or school...',
                              prefixIcon: const Icon(Icons.search),
                              suffixIcon: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (_searchController.text.isNotEmpty)
                                    IconButton(
                                      icon: const Icon(Icons.clear),
                                      onPressed: () {
                                        _debounce?.cancel();
                                        _searchController.clear();
                                        setState(() => _currentPage = 1);
                                        _fetchStudents();
                                      },
                                    ),
                                  // Biometric Face Scanner Button
                                  IconButton(
                                    tooltip: 'Scan Face to Identify',
                                    icon: Icon(
                                      Icons.face_retouching_natural,
                                      color: accent,
                                    ),
                                    onPressed: () {
                                      Navigator.push(
                                        context,
                                        MaterialPageRoute(
                                          builder: (_) =>
                                              const FaceScannerScreen(),
                                        ),
                                      );
                                    },
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),

                        // 2. Gender & Visit Date Filter Chips
                        SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16.0,
                            vertical: 4.0,
                          ),
                          child: Row(
                            children: [
                              Padding(
                                padding: const EdgeInsets.only(right: 8.0),
                                child: InputChip(
                                  avatar: Icon(
                                    Icons.calendar_today_outlined,
                                    size: 16,
                                    color: _selectedDateRange != null
                                        ? accent
                                        : muted,
                                  ),
                                  label: Text(_dateChipLabel()),
                                  selected: _selectedDateRange != null,
                                  selectedColor: accent.withValues(alpha: 0.2),
                                  labelStyle: TextStyle(
                                    color: _selectedDateRange != null
                                        ? accent
                                        : muted,
                                    fontWeight: _selectedDateRange != null
                                        ? FontWeight.bold
                                        : FontWeight.normal,
                                  ),
                                  onPressed: _pickVisitDateRange,
                                  onDeleted: _selectedDateRange != null
                                      ? _clearDateFilter
                                      : null,
                                ),
                              ),
                              ...['All', 'Male', 'Female', 'Other'].map((g) {
                                final isSelected = _selectedGender == g;
                                return Padding(
                                  padding: const EdgeInsets.only(right: 8.0),
                                  child: ChoiceChip(
                                    label: Text(g),
                                    selected: isSelected,
                                    selectedColor: accent.withValues(alpha: 0.2),
                                    labelStyle: TextStyle(
                                      color: isSelected ? accent : muted,
                                      fontWeight: isSelected
                                          ? FontWeight.bold
                                          : FontWeight.normal,
                                    ),
                                    onSelected: (selected) {
                                      if (selected) {
                                        setState(() {
                                          _selectedGender = g;
                                          _currentPage = 1;
                                        });
                                        _fetchStudents();
                                      }
                                    },
                                  ),
                                );
                              }),
                            ],
                          ),
                        ),

                        // 3. Counter Badge
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 18.0,
                            vertical: 6.0,
                          ),
                          child: Row(
                            children: [
                              Flexible(
                                child: Text(
                                  'Total Enrolled: $_totalCount Students',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: muted,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),

                  // 4. Students Content Sliver
                  if (_isLoading)
                    const SliverFillRemaining(
                      hasScrollBody: false,
                      child: Center(child: CircularProgressIndicator()),
                    )
                  else if (_errorMessage != null)
                    SliverFillRemaining(
                      hasScrollBody: false,
                      child: Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24.0),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.cloud_off,
                                size: 48,
                                color: AppTheme.errorColor,
                              ),
                              const SizedBox(height: 12),
                              Text(
                                _errorMessage!,
                                textAlign: TextAlign.center,
                              ),
                              const SizedBox(height: 12),
                              ElevatedButton(
                                onPressed: () => _fetchStudents(),
                                child: const Text('Try Again'),
                              ),
                            ],
                          ),
                        ),
                      ),
                    )
                  else if (_students.isEmpty)
                    SliverFillRemaining(
                      hasScrollBody: false,
                      child: Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24.0),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.school_outlined,
                                size: 54,
                                color: muted,
                              ),
                              const SizedBox(height: 12),
                              const Text(
                                'No students found',
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'Try adjusting your search or filter criteria',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: muted,
                                  fontSize: 13,
                                ),
                              ),
                              const SizedBox(height: 16),
                              ElevatedButton.icon(
                                onPressed: widget.onStartScreening,
                                icon: const Icon(Icons.add_circle_outline),
                                label: const Text('Start New Screening'),
                              ),
                            ],
                          ),
                        ),
                      ),
                    )
                  else
                    SliverPadding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16.0,
                        vertical: 8.0,
                      ),
                      sliver: SliverList.separated(
                        itemCount: _students.length + (_hasMore ? 1 : 0),
                        separatorBuilder: (_, _) => const SizedBox(height: 10),
                        itemBuilder: (context, index) {
                          if (index == _students.length) {
                            return Padding(
                              padding: const EdgeInsets.symmetric(
                                vertical: 16.0,
                              ),
                              child: Center(
                                child: ElevatedButton(
                                  onPressed: _isLoadingMore
                                      ? null
                                      : _loadNextPage,
                                  child: _isLoadingMore
                                      ? const SizedBox(
                                          height: 20,
                                          width: 20,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                          ),
                                        )
                                      : const Text('Load More Students'),
                                ),
                              ),
                            );
                          }

                          final s = _students[index];
                          return Card(
                            elevation: 1,
                            child: InkWell(
                              borderRadius: BorderRadius.circular(12),
                              onTap: () => _showStudentQuickView(s),
                              child: Padding(
                                padding: const EdgeInsets.all(14.0),
                                child: Row(
                                  children: [
                                    CircleAvatar(
                                      radius: 22,
                                      backgroundColor: accent.withValues(
                                        alpha: 0.12,
                                      ),
                                      child: Text(
                                        s.name.isNotEmpty
                                            ? s.name[0].toUpperCase()
                                            : 'S',
                                        style: TextStyle(
                                          fontWeight: FontWeight.bold,
                                          color: accent,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 14),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Row(
                                            children: [
                                              Expanded(
                                                child: Text(
                                                  s.name,
                                                  style: const TextStyle(
                                                    fontSize: 15,
                                                    fontWeight: FontWeight.bold,
                                                  ),
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                ),
                                              ),
                                              const SizedBox(width: 8),
                                              _buildStatusChip(s.status),
                                            ],
                                          ),
                                          const SizedBox(height: 3),
                                          Text(
                                            '${s.studentId} • ${s.age} yrs (${s.gender})',
                                            style: TextStyle(
                                              fontSize: 12,
                                              color: muted,
                                            ),
                                          ),
                                          if (s.schoolName.isNotEmpty) ...[
                                            const SizedBox(height: 2),
                                            Text(
                                              s.schoolName,
                                              style: TextStyle(
                                                fontSize: 12,
                                                color: accent,
                                                fontWeight: FontWeight.w500,
                                              ),
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ],
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Icon(
                                      Icons.chevron_right,
                                      color: muted,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        },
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
}
