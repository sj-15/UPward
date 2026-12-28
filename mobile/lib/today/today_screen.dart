import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:material_ui/material_ui.dart';
import 'package:upward_mobile/onboarding/first_habit_models.dart';
import 'package:upward_mobile/onboarding/onboarding_repository.dart';
import 'package:upward_mobile/onboarding/onboarding_state.dart';
import 'package:upward_mobile/ledger/local_activity_record.dart';
import 'package:upward_mobile/ledger/local_ledger_repository.dart';
import 'package:upward_mobile/ledger/ledger_time_zone.dart';
import 'package:upward_mobile/ledger/ledger_push_repository.dart';
import 'package:upward_mobile/today/habit_detail_screen.dart';
import 'package:upward_mobile/today/ledger_conflict_screen.dart';
import 'package:upward_mobile/today/quantity_log_sheet.dart';

class TodayScreen extends StatefulWidget {
  const TodayScreen({
    required this.initialState,
    required this.repository,
    required this.accountId,
    this.ledgerRepository,
    this.pushRepository,
    this.connectivity,
    required this.onSignOut,
    super.key,
  });

  final OnboardingState initialState;
  final OnboardingRepository repository;
  final String accountId;
  final LocalLedgerRepository? ledgerRepository;
  final LedgerPushRepository? pushRepository;
  final Connectivity? connectivity;
  final Future<void> Function() onSignOut;

  @override
  State<TodayScreen> createState() => _TodayScreenState();
}

class _TodayScreenState extends State<TodayScreen> {
  static const _feedbackDuration = Duration(seconds: 4);

  List<FirstHabit> _habits = [];
  List<LocalActivityRecord> _todayRecords = [];
  bool _loading = true;
  bool _signingOut = false;
  String? _error;
  String? _habitsRefreshError;
  Timer? _feedbackTimer;
  StreamSubscription<List<ConnectivityResult>>? _connectivitySubscription;
  Set<String> _pendingRecordIds = {};
  List<LocalLedgerConflict> _conflicts = [];
  bool _syncInProgress = false;
  bool _syncRequestedWhileRunning = false;
  bool _syncFailed = false;

  @override
  void initState() {
    super.initState();
    _loadHabits();
    _connectivitySubscription = widget.connectivity?.onConnectivityChanged
        .listen((results) {
          if (results.any((result) => result != ConnectivityResult.none)) {
            unawaited(_synchronizeSafely());
          }
        });
  }

  @override
  void dispose() {
    _feedbackTimer?.cancel();
    _connectivitySubscription?.cancel();
    super.dispose();
  }

  void _showFeedback(SnackBar snackBar) {
    _feedbackTimer?.cancel();
    final messenger = ScaffoldMessenger.of(context);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(snackBar);
    _feedbackTimer = Timer(_feedbackDuration, () {
      if (mounted) messenger.hideCurrentSnackBar();
    });
  }

  Future<void> _loadHabits() async {
    setState(() {
      _loading = true;
      _error = null;
      _habitsRefreshError = null;
    });
    try {
      final ledger = widget.ledgerRepository;
      final cachedHabits = ledger == null
          ? <FirstHabit>[]
          : await ledger.loadCachedHabits();
      if (cachedHabits.isNotEmpty) {
        await _showHabits(cachedHabits);
        unawaited(_refreshHabitsFromServer());
      } else {
        await _refreshHabitsFromServer();
      }
    } on Exception {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Could not load today\'s habits. Check your connection and try again.';
      });
    }
  }

  Future<void> _refreshHabitsFromServer() async {
    try {
      final habits = await widget.repository.loadFirstHabits();
      await widget.ledgerRepository?.cacheHabits(habits);
      await _showHabits(habits);
    } on Exception {
      if (!mounted) return;
      setState(() {
        if (_habits.isEmpty) {
          _loading = false;
          _error = 'Could not load today\'s habits. Check your connection and try again.';
        } else {
          _habitsRefreshError = 'Could not refresh habits. Showing the saved copy on this device.';
        }
      });
    }
  }

  Future<void> _showHabits(List<FirstHabit> habits) async {
    final ledger = widget.ledgerRepository;
    final today = _effectiveToday;
    final records = ledger == null
        ? <List<LocalActivityRecord>>[]
        : await Future.wait(
            habits.map((habit) => ledger.loadForHabitAndDate(habit.id, today)),
          );
    final pendingRecordIds = ledger == null
        ? <String>{}
        : await ledger.loadPendingRecordIds();
    final conflicts = ledger == null
        ? <LocalLedgerConflict>[]
        : await ledger.loadConflicts();
    if (!mounted) return;
    setState(() {
      _habits = habits;
      _todayRecords = records.expand((entry) => entry).toList();
      _pendingRecordIds = pendingRecordIds;
      _conflicts = conflicts;
      _habitsRefreshError = null;
      _loading = false;
      _error = null;
    });
    unawaited(_synchronizeSafely());
  }

  DateTime get _effectiveToday =>
      LedgerTimeZone.today(widget.initialState.timeZoneId ?? 'UTC');

  Future<void> _signOut() async {
    if (_signingOut) return;
    setState(() => _signingOut = true);
    await widget.onSignOut();
    if (mounted) setState(() => _signingOut = false);
  }

  Future<void> _refreshLocalRecords() async {
    final ledger = widget.ledgerRepository;
    if (ledger == null) return;
    final records = await Future.wait(
      _habits.map(
        (habit) => ledger.loadForHabitAndDate(habit.id, _effectiveToday),
      ),
    );
    if (!mounted) return;
    setState(() {
      _todayRecords = records.expand((entry) => entry).toList();
    });
    final pendingRecordIds = await ledger.loadPendingRecordIds();
    if (!mounted) return;
    final conflicts = await ledger.loadConflicts();
    if (!mounted) return;
    setState(() {
      _pendingRecordIds = pendingRecordIds;
      _conflicts = conflicts;
    });
  }

  Future<void> _quickLog(
    FirstHabit habit,
    double quantity, [
    DateTime? activityDate,
  ]) async {
    final ledger = widget.ledgerRepository;
    if (ledger == null) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Saved locally is unavailable in this view.'),
        ),
      );
      return;
    }

    try {
      final now = DateTime.now();
      final timeZoneId = widget.initialState.timeZoneId ?? 'UTC';
      final selectedDate =
          activityDate ?? LedgerTimeZone.today(timeZoneId, instant: now);
      final record = await ledger.create(
        habit: habit,
        quantity: quantity,
        activityDate: selectedDate,
        occurredAt: LedgerTimeZone.occurrenceForDate(
          date: selectedDate,
          now: now,
          timeZoneId: timeZoneId,
        ),
        sourceTimeZone: timeZoneId,
      );
      await ledger.queueCreate(record);
      await _refreshLocalRecords();
      if (!mounted) return;
      _showFeedback(
        SnackBar(
          duration: _feedbackDuration,
          content: Row(
            children: [
              const Expanded(child: Text('Saved on this device')),
              TextButton(
                onPressed: () => _undoRecord(record.id),
                style: TextButton.styleFrom(
                  foregroundColor: Theme.of(context).colorScheme.inversePrimary,
                  minimumSize: const Size(48, 48),
                ),
                child: const Text('Undo'),
              ),
            ],
          ),
        ),
      );
      unawaited(_synchronizeSafely());
    } on LocalLedgerException catch (exception) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(_ledgerErrorMessage(exception))));
    } on LedgerTimeZoneException {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('The saved time zone is not valid.')),
      );
    }
  }

  Future<void> _undoRecord(String recordId) async {
    final ledger = widget.ledgerRepository;
    if (ledger == null) return;
    try {
      await ledger.voidRecord(recordId);
      final records = await ledger.load();
      final matches = records.where((entry) => entry.id == recordId);
      if (matches.isNotEmpty) await ledger.queueVoid(matches.first);
      await _refreshLocalRecords();
      if (!mounted) return;
      _showFeedback(
        const SnackBar(
          duration: _feedbackDuration,
          content: Text('Log undone'),
        ),
      );
      unawaited(_synchronizeSafely());
    } on LocalLedgerException catch (exception) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(_ledgerErrorMessage(exception))));
    }
  }

  Future<void> _synchronizeSafely() async {
    final ledger = widget.ledgerRepository;
    final sync = widget.pushRepository;
    if (ledger == null || sync == null) return;
    if (_syncInProgress) {
      _syncRequestedWhileRunning = true;
      return;
    }
    _syncInProgress = true;
    do {
      _syncRequestedWhileRunning = false;
      try {
        await sync.synchronize(ledger);
        await _refreshLocalRecords();
        if (mounted) setState(() => _syncFailed = false);
      } on LedgerPushException {
        await _refreshLocalRecords();
        if (mounted) setState(() => _syncFailed = true);
      }
    } while (mounted && _syncRequestedWhileRunning);
    _syncInProgress = false;
  }

  String _ledgerErrorMessage(LocalLedgerException exception) =>
      switch (exception.code) {
        'future_activity_date' => 'The activity date cannot be in the future.',
        'invalid_time_zone' => 'The saved time zone is not valid.',
        'activity_date_mismatch' =>
          'The activity date does not match the selected time zone.',
        'invalid_quantity' => 'Enter a valid quantity.',
        'invalid_unit' => 'This habit has no valid unit.',
        'record_not_found' => 'The saved log could not be found.',
        'record_conflicted' =>
          'Resolve the sync conflict before changing this log.',
        _ => 'The log could not be saved.',
      };

  Future<void> _openQuantityLog(FirstHabit habit) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) => QuantityLogSheet(
        habit: habit,
        timeZoneId: widget.initialState.timeZoneId ?? 'UTC',
        onSave: _quickLog,
      ),
    );
  }

  Future<void> _openHabitDetail(FirstHabit habit) async {
    final ledger = widget.ledgerRepository;
    if (ledger == null) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => HabitDetailScreen(
          habit: habit,
          ledgerRepository: ledger,
          onRecordsChanged: _refreshAndSynchronize,
        ),
      ),
    );
    await _refreshLocalRecords();
  }

  Future<void> _refreshAndSynchronize() async {
    await _refreshLocalRecords();
    unawaited(_synchronizeSafely());
  }

  Future<void> _openConflicts() async {
    final ledger = widget.ledgerRepository;
    if (ledger == null) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => LedgerConflictScreen(
          ledgerRepository: ledger,
          onResolutionQueued: _synchronizeSafely,
          onRetrySync: _synchronizeSafely,
        ),
      ),
    );
    await _refreshLocalRecords();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final syncPending =
        _syncFailed || _pendingRecordIds.isNotEmpty || _conflicts.isNotEmpty;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Today'),
        actions: [
          IconButton(
            tooltip: syncPending ? 'Sync pending. Tap to retry' : 'All synced',
            onPressed: syncPending
                ? () => unawaited(_synchronizeSafely())
                : null,
            icon: Icon(
              Icons.sync,
              color: syncPending ? colors.tertiary : colors.outline,
            ),
          ),
          IconButton(
            tooltip: 'Sign out',
            onPressed: _signingOut ? null : _signOut,
            icon: _signingOut
                ? const SizedBox.square(
                    dimension: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.logout),
          ),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 600),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(24, 24, 24, 32),
            children: [
              Text(
                MaterialLocalizations.of(context)
                    .formatMediumDate(_effectiveToday),
                style: Theme.of(context).textTheme.labelLarge,
              ),
              const SizedBox(height: 8),
              Text(
                'What should I do today?',
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              if (widget.initialState.primaryObjective
                  case final objective?) ...[
                const SizedBox(height: 16),
                Card(
                  child: ListTile(
                    leading: const Icon(Icons.flag_outlined),
                    title: const Text('Focus'),
                    subtitle: Text(objective),
                  ),
                ),
              ],
              const SizedBox(height: 20),
              Text(
                'Today\'s habits',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              if (_habitsRefreshError case final refreshError?) ...[
                const SizedBox(height: 8),
                Text(refreshError, style: TextStyle(color: colors.error)),
              ],
              if (_conflicts.isNotEmpty) ...[
                const SizedBox(height: 8),
                Card(
                  key: const ValueKey('ledger-conflicts-card'),
                  child: ListTile(
                    leading: Icon(
                      Icons.sync_problem_outlined,
                      color: colors.tertiary,
                    ),
                    title: Text(
                      '${_conflicts.length} sync conflict${_conflicts.length == 1 ? '' : 's'}',
                    ),
                    subtitle: const Text('Choose which version to keep.'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: _openConflicts,
                  ),
                ),
              ],
              const SizedBox(height: 8),
              if (_loading)
                const Padding(
                  padding: EdgeInsets.all(24),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (_error != null)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(_error!, style: TextStyle(color: colors.error)),
                        const SizedBox(height: 8),
                        Align(
                          alignment: AlignmentDirectional.centerEnd,
                          child: TextButton(
                            onPressed: _loadHabits,
                            child: const Text('Try again'),
                          ),
                        ),
                      ],
                    ),
                  ),
                )
              else if (_habits.isEmpty)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      children: [
                        Icon(
                          Icons.self_improvement,
                          size: 36,
                          color: colors.primary,
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'No habits yet',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: 4),
                        const Text(
                          'You can start with a habit whenever you are ready.',
                        ),
                      ],
                    ),
                  ),
                )
              else
                for (final habit in _habits) _buildHabitCard(habit),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHabitCard(FirstHabit habit) => Card(
    key: ValueKey('today-habit-${habit.id}'),
    margin: const EdgeInsets.only(bottom: 8),
    child: ListTile(
      onTap: () => _openHabitDetail(habit),
      leading: const Icon(Icons.circle_outlined),
      title: Text(habit.name),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${_domainName(habit.domainKey)} \u00b7 ${_targetSummary(habit)} \u00b7 ${_schedule(habit)}',
          ),
          if (habit.description?.isNotEmpty ?? false) Text(habit.description!),
          if (_todayRecords
              .where((record) => record.habitId == habit.id)
              .isNotEmpty)
            Text(
              'Today: ${_todaySummary(habit)}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
        ],
      ),
      isThreeLine: true,
      trailing: SizedBox(
        width: habit.measurementType == HabitMeasurementType.quantity ? 72 : 48,
        child: switch (habit.measurementType) {
          HabitMeasurementType.booleanValue => IconButton(
            tooltip: 'Log ${habit.name}',
            onPressed: () => _quickLog(habit, 1),
            icon: const Icon(Icons.check_circle_outline),
          ),
          HabitMeasurementType.count => IconButton(
            tooltip: 'Add 1 ${habit.unit}',
            onPressed: () => _quickLog(habit, 1),
            icon: const Icon(Icons.add_circle_outline),
          ),
          _ => TextButton(
            onPressed: () => _openQuantityLog(habit),
            child: const Text('Log'),
          ),
        },
      ),
    ),
  );

  String _todaySummary(FirstHabit habit) {
    final records = _todayRecords
        .where((record) => record.habitId == habit.id)
        .toList();
    if (habit.measurementType == HabitMeasurementType.booleanValue) {
      return records.isEmpty ? '0' : 'Logged';
    }

    final total = records.fold<double>(
      0,
      (sum, record) => sum + record.quantity,
    );
    final formatted = total == total.roundToDouble()
        ? total.toInt().toString()
        : total.toString();
    return '$formatted ${habit.unit}';
  }

  String _domainName(String key) {
    for (final domain in widget.initialState.selectedDomains) {
      if (domain.domainKey == key) {
        return domain.customName ?? _knownDomainName(key);
      }
    }
    return _knownDomainName(key);
  }

  String _knownDomainName(String key) => switch (key) {
    'career' => 'Career',
    'academics' => 'Academics',
    'health' => 'Health',
    'knowledge' => 'Knowledge',
    'finance' => 'Finance',
    'digital_wellness' => 'Digital Wellness',
    'behaviour' => 'Behaviour',
    'lifestyle' => 'Lifestyle',
    _ => key,
  };

  String _targetSummary(FirstHabit habit) {
    final operator = habit.targetOperator == HabitTargetOperator.atLeast
        ? 'At least'
        : 'At most';
    final target = habit.target == habit.target.roundToDouble()
        ? habit.target.toInt().toString()
        : habit.target.toString();
    return '$operator $target ${habit.unit}';
  }

  String _schedule(FirstHabit habit) =>
      habit.scheduleKind == HabitScheduleKind.daily
      ? 'Daily'
      : '${habit.frequencyCount} times per week';
}
