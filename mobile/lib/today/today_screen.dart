import 'package:material_ui/material_ui.dart';
import 'package:upward_mobile/onboarding/first_habit_models.dart';
import 'package:upward_mobile/onboarding/onboarding_repository.dart';
import 'package:upward_mobile/onboarding/onboarding_state.dart';

class TodayScreen extends StatefulWidget {
  const TodayScreen({
    required this.initialState,
    required this.repository,
    required this.onSignOut,
    super.key,
  });

  final OnboardingState initialState;
  final OnboardingRepository repository;
  final Future<void> Function() onSignOut;

  @override
  State<TodayScreen> createState() => _TodayScreenState();
}

class _TodayScreenState extends State<TodayScreen> {
  List<FirstHabit> _habits = [];
  bool _loading = true;
  bool _signingOut = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadHabits();
  }

  Future<void> _loadHabits() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final habits = await widget.repository.loadFirstHabits();
      if (!mounted) return;
      setState(() {
        _habits = habits;
        _loading = false;
      });
    } on Exception {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Could not load today\'s habits. Check your connection and try again.';
      });
    }
  }

  Future<void> _signOut() async {
    if (_signingOut) return;
    setState(() => _signingOut = true);
    await widget.onSignOut();
    if (mounted) setState(() => _signingOut = false);
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Today'),
        actions: [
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
                    .formatMediumDate(DateTime.now()),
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
      leading: const Icon(Icons.circle_outlined),
      title: Text(habit.name),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${_domainName(habit.domainKey)} \u00b7 ${_targetSummary(habit)} \u00b7 ${_schedule(habit)}',
          ),
          if (habit.description?.isNotEmpty ?? false) Text(habit.description!),
        ],
      ),
      isThreeLine: true,
    ),
  );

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
