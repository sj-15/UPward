import 'package:material_ui/material_ui.dart';
import 'package:upward_mobile/ledger/local_activity_record.dart';
import 'package:upward_mobile/ledger/local_ledger_repository.dart';
import 'package:upward_mobile/onboarding/first_habit_models.dart';
import 'package:upward_mobile/today/record_history_screen.dart';

class HabitDetailScreen extends StatelessWidget {
  const HabitDetailScreen({
    required this.habit,
    required this.ledgerRepository,
    required this.onRecordsChanged,
    super.key,
  });

  final FirstHabit habit;
  final LocalLedgerRepository ledgerRepository;
  final Future<void> Function() onRecordsChanged;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(habit.name)),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          child: ListTile(
            title: Text(_targetSummary()),
            subtitle: Text(_scheduleSummary()),
          ),
        ),
        FutureBuilder<List<LocalActivityRecord>>(
          future: ledgerRepository.loadHistoryForHabit(habit.id),
          builder: (context, snapshot) => Card(
            child: ListTile(
              leading: const Icon(Icons.history),
              title: const Text('Record history'),
              subtitle: Text(
                snapshot.hasError
                    ? 'History could not be loaded.'
                    : snapshot.hasData
                    ? '${snapshot.data!.length} records'
                    : 'Loading records…',
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.of(context).push<void>(
                MaterialPageRoute(
                  builder: (_) => RecordHistoryScreen(
                    habit: habit,
                    ledgerRepository: ledgerRepository,
                    onRecordsChanged: onRecordsChanged,
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    ),
  );

  String _targetSummary() {
    final operator = switch (habit.targetOperator) {
      HabitTargetOperator.atLeast => 'At least',
      HabitTargetOperator.atMost => 'At most',
    };
    final target = habit.target == habit.target.roundToDouble()
        ? habit.target.toInt().toString()
        : habit.target.toString();
    return '$operator $target ${habit.unit}';
  }

  String _scheduleSummary() => switch (habit.scheduleKind) {
    HabitScheduleKind.daily => 'Daily',
    HabitScheduleKind.timesPerWeek => '${habit.frequencyCount} times per week',
  };
}
