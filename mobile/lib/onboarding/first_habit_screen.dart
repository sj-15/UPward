import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:upward_mobile/onboarding/first_habit_models.dart';
import 'package:upward_mobile/onboarding/onboarding_repository.dart';
import 'package:upward_mobile/onboarding/onboarding_state.dart';

class FirstHabitScreen extends StatefulWidget {
  const FirstHabitScreen({
    required this.initialState,
    required this.repository,
    required this.onSignOut,
    required this.onComplete,
    super.key,
  });

  final OnboardingState initialState;
  final OnboardingRepository repository;
  final Future<void> Function() onSignOut;
  final ValueChanged<OnboardingState> onComplete;

  @override
  State<FirstHabitScreen> createState() => _FirstHabitScreenState();
}

class _FirstHabitScreenState extends State<FirstHabitScreen> {
  final _nameController = TextEditingController();
  final _descriptionController = TextEditingController();
  final _unitController = TextEditingController();
  final _targetController = TextEditingController();
  final _frequencyController = TextEditingController();

  List<HabitSuggestion> _suggestions = [];
  List<FirstHabit> _habits = [];
  String? _domainKey;
  String? _templateKey;
  String? _templateDomainKey;
  HabitBehaviourType _behaviourType = HabitBehaviourType.positive;
  HabitMeasurementType _measurementType = HabitMeasurementType.count;
  HabitTargetOperator _targetOperator = HabitTargetOperator.atLeast;
  HabitScheduleKind _scheduleKind = HabitScheduleKind.daily;
  bool _loading = true;
  bool _saving = false;
  bool _editing = false;
  bool _signingOut = false;
  String? _error;
  String? _notice;

  @override
  void initState() {
    super.initState();
    _domainKey = widget.initialState.selectedDomains.isEmpty
        ? null
        : widget.initialState.selectedDomains.first.domainKey;
    _load();
  }

  @override
  void dispose() {
    _nameController.dispose();
    _descriptionController.dispose();
    _unitController.dispose();
    _targetController.dispose();
    _frequencyController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await Future.wait<Object>([
        widget.repository.loadFirstHabitSuggestions(),
        widget.repository.loadFirstHabits(),
      ]);
      if (!mounted) return;
      setState(() {
        _suggestions = results[0] as List<HabitSuggestion>;
        _habits = results[1] as List<FirstHabit>;
        _loading = false;
      });
    } on Exception {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Could not load first-habit choices. Check your connection and try again.';
      });
    }
  }

  void _editSuggestion(HabitSuggestion suggestion) {
    setState(() {
      _templateKey = suggestion.templateKey;
      _templateDomainKey = suggestion.domainKey;
      _domainKey = suggestion.domainKey;
      _nameController.text = suggestion.name;
      _descriptionController.text = suggestion.description;
      _unitController.text = suggestion.unit;
      _targetController.text = _formatNumber(suggestion.target);
      _frequencyController.text = suggestion.frequencyCount.toString();
      _behaviourType = suggestion.behaviourType;
      _measurementType = suggestion.measurementType;
      _targetOperator = suggestion.targetOperator;
      _scheduleKind = suggestion.scheduleKind;
      _editing = true;
      _error = null;
      _notice = null;
    });
  }

  void _makeOwn() {
    setState(() {
      _templateKey = null;
      _templateDomainKey = null;
      _domainKey = widget.initialState.selectedDomains.first.domainKey;
      _nameController.clear();
      _descriptionController.clear();
      _unitController.text = 'times';
      _targetController.text = '1';
      _frequencyController.text = '1';
      _behaviourType = HabitBehaviourType.positive;
      _measurementType = HabitMeasurementType.count;
      _targetOperator = HabitTargetOperator.atLeast;
      _scheduleKind = HabitScheduleKind.daily;
      _editing = true;
      _error = null;
      _notice = null;
    });
  }

  void _cancelEdit() {
    FocusScope.of(context).unfocus();
    setState(() {
      _editing = false;
      _templateKey = null;
      _templateDomainKey = null;
      _error = null;
    });
  }

  Future<void> _saveHabit() async {
    final name = _nameController.text.trim();
    final description = _descriptionController.text.trim();
    final unit = _unitController.text.trim();
    final target = double.tryParse(_targetController.text.trim());
    final frequencyCount = _scheduleKind == HabitScheduleKind.daily
        ? 1
        : int.tryParse(_frequencyController.text.trim());
    if (name.isEmpty) {
      setState(() => _error = 'Enter a habit name.');
      return;
    }
    if (description.length > 1000) {
      setState(
        () => _error = 'Keep the description to 1,000 characters or fewer.',
      );
      return;
    }
    if (_domainKey == null ||
        !widget.initialState.selectedDomains.any(
          (domain) => domain.domainKey == _domainKey,
        )) {
      setState(() => _error = 'Choose one of your selected domains.');
      return;
    }
    if (unit.isEmpty) {
      setState(() => _error = 'Enter a measurement unit.');
      return;
    }
    if (target == null || !target.isFinite || target < 0) {
      setState(() => _error = 'Enter a valid target of zero or more.');
      return;
    }
    if (frequencyCount == null || frequencyCount < 1 || frequencyCount > 7) {
      setState(() => _error = 'Choose between 1 and 7 times per week.');
      return;
    }
    if (_saving) return;

    FocusScope.of(context).unfocus();
    setState(() {
      _saving = true;
      _error = null;
      _notice = null;
    });
    try {
      final habit = await widget.repository.createFirstHabit(
        FirstHabitDraft(
          templateKey: _templateKey,
          domainKey: _domainKey!,
          name: name,
          description: description,
          behaviourType: _behaviourType,
          measurementType: _measurementType,
          unit: unit,
          target: target,
          targetOperator: _targetOperator,
          scheduleKind: _scheduleKind,
          frequencyCount: frequencyCount,
        ),
      );
      if (!mounted) return;
      setState(() {
        _habits = [..._habits, habit];
        _saving = false;
        _editing = false;
        _templateKey = null;
        _templateDomainKey = null;
        _notice = 'Habit added.';
      });
    } on OnboardingException catch (exception) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = exception.code == 'habit_create_failed_400'
            ? 'Check the habit details and try again.'
            : 'Could not add this habit. Check your connection and try again.';
      });
    } on Exception {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error =
            'Could not add this habit. Check your connection and try again.';
      });
    }
  }

  Future<void> _finishOnboarding({required bool skipForNow}) async {
    if (_saving || (!skipForNow && _habits.isEmpty)) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _saving = true;
      _error = null;
      _notice = null;
    });
    try {
      final saved = await widget.repository.save(
        OnboardingState(
          currentStep: OnboardingStep.complete,
          selectedDomains: widget.initialState.selectedDomains,
          timeZoneId: widget.initialState.timeZoneId,
          weekStartDay: widget.initialState.weekStartDay,
          primaryObjective: widget.initialState.primaryObjective,
          skipForNow: skipForNow,
        ),
      );
      if (!mounted) return;
      widget.onComplete(saved);
    } on OnboardingException catch (exception) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = exception.code == 'save_failed_400'
            ? 'Add a habit or choose Skip for now before finishing.'
            : 'Could not finish onboarding. Check your connection and try again.';
      });
    } on Exception {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error =
            'Could not finish onboarding. Check your connection and try again.';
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
    return Scaffold(
      appBar: AppBar(
        title: const Text('UPWARD'),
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
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _buildContent(),
    );
  }

  Widget _buildContent() {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 600),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(24, 24, 24, 32),
          children: [
            Text(
              'Start with one habit',
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            const SizedBox(height: 8),
            Text('Step 3 of 3', style: Theme.of(context).textTheme.labelLarge),
            const SizedBox(height: 16),
            if (_error != null) ...[
              Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
              const SizedBox(height: 12),
            ],
            if (_notice != null) ...[
              Text(
                _notice!,
                style: TextStyle(color: Theme.of(context).colorScheme.primary),
              ),
              const SizedBox(height: 12),
            ],
            if (_editing)
              _buildEditor()
            else ...[
              if (_habits.isNotEmpty) ...[
                Text(
                  'Added habits',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                for (final habit in _habits) _buildHabitTile(habit),
                const SizedBox(height: 12),
              ],
              if (_suggestions.isEmpty) ...[
                const Text('No suggestions for your selected domains yet.'),
                const SizedBox(height: 8),
              ] else ...[
                Text(
                  'Suggestions',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                for (final suggestion in _suggestions)
                  _buildSuggestionTile(suggestion),
              ],
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: _makeOwn,
                icon: const Icon(Icons.add),
                label: const Text('Make my own'),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(52),
                ),
              ),
              const SizedBox(height: 20),
              FilledButton(
                onPressed: _saving || _habits.isEmpty
                    ? null
                    : () => _finishOnboarding(skipForNow: false),
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(52),
                ),
                child: _saving
                    ? const SizedBox.square(
                        dimension: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text('Done'),
              ),
              TextButton(
                onPressed: _saving
                    ? null
                    : () => _finishOnboarding(skipForNow: true),
                child: const Text('Skip for now'),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildSuggestionTile(HabitSuggestion suggestion) {
    return Card(
      key: ValueKey('suggestion-${suggestion.templateKey}'),
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              suggestion.name,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 4),
            Text(suggestion.description),
            const SizedBox(height: 4),
            Text(_summary(suggestion)),
            const SizedBox(height: 8),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: FilledButton.tonal(
                onPressed: _saving ? null : () => _editSuggestion(suggestion),
                child: const Text('Use and edit'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEditor() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              _templateKey == null ? 'Make my own' : 'Review and edit',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _nameController,
              maxLength: 120,
              enabled: !_saving,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(labelText: 'Habit name'),
            ),
            const SizedBox(height: 8),
            TextField(
              key: const ValueKey('first-habit-description'),
              controller: _descriptionController,
              maxLength: 1000,
              maxLines: 3,
              enabled: !_saving,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Description (optional)',
                hintText: 'Add helpful context for this habit',
              ),
            ),
            DropdownMenu<String>(
              initialSelection: _domainKey,
              label: const Text('Domain'),
              enabled: !_saving,
              dropdownMenuEntries: widget.initialState.selectedDomains
                  .map(
                    (domain) => DropdownMenuEntry<String>(
                      value: domain.domainKey,
                      label: _domainName(domain),
                    ),
                  )
                  .toList(growable: false),
              onSelected: (value) {
                if (value != null) {
                  setState(() {
                    _domainKey = value;
                    if (value != _templateDomainKey) _templateKey = null;
                  });
                }
              },
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<HabitBehaviourType>(
              initialValue: _behaviourType,
              decoration: const InputDecoration(labelText: 'Behaviour type'),
              items: HabitBehaviourType.values
                  .map(
                    (value) => DropdownMenuItem(
                      value: value,
                      child: Text(_behaviourLabel(value)),
                    ),
                  )
                  .toList(growable: false),
              onChanged: _saving
                  ? null
                  : (value) {
                      if (value == null) return;
                      setState(() {
                        _behaviourType = value;
                        if (value == HabitBehaviourType.positive) {
                          _targetOperator = HabitTargetOperator.atLeast;
                        } else {
                          _targetOperator = HabitTargetOperator.atMost;
                        }
                        if (value == HabitBehaviourType.abstinence) {
                          _targetController.text = '0';
                        }
                      });
                    },
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<HabitMeasurementType>(
              initialValue: _measurementType,
              decoration: const InputDecoration(labelText: 'Measurement'),
              items: HabitMeasurementType.values
                  .map(
                    (value) => DropdownMenuItem(
                      value: value,
                      child: Text(_measurementLabel(value)),
                    ),
                  )
                  .toList(growable: false),
              onChanged: _saving
                  ? null
                  : (value) {
                      if (value != null) {
                        setState(() => _measurementType = value);
                      }
                    },
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _unitController,
              maxLength: 40,
              enabled: !_saving,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Measurement unit',
                hintText: 'e.g. pages, minutes, sessions',
              ),
            ),
            const SizedBox(height: 8),
            DropdownButtonFormField<HabitTargetOperator>(
              initialValue: _targetOperator,
              decoration: const InputDecoration(labelText: 'Target rule'),
              items: const [
                DropdownMenuItem(
                  value: HabitTargetOperator.atLeast,
                  child: Text('At least'),
                ),
                DropdownMenuItem(
                  value: HabitTargetOperator.atMost,
                  child: Text('At most'),
                ),
              ],
              onChanged: _saving
                  ? null
                  : (value) {
                      if (value != null) {
                        setState(() => _targetOperator = value);
                      }
                    },
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _targetController,
              enabled: !_saving,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d*')),
              ],
              decoration: const InputDecoration(labelText: 'Target'),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<HabitScheduleKind>(
              initialValue: _scheduleKind,
              decoration: const InputDecoration(labelText: 'Schedule'),
              items: const [
                DropdownMenuItem(
                  value: HabitScheduleKind.daily,
                  child: Text('Daily'),
                ),
                DropdownMenuItem(
                  value: HabitScheduleKind.timesPerWeek,
                  child: Text('Times per week'),
                ),
              ],
              onChanged: _saving
                  ? null
                  : (value) {
                      if (value != null) setState(() => _scheduleKind = value);
                    },
            ),
            if (_scheduleKind == HabitScheduleKind.timesPerWeek) ...[
              const SizedBox(height: 12),
              TextField(
                controller: _frequencyController,
                enabled: !_saving,
                keyboardType: TextInputType.number,
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(1),
                ],
                decoration: const InputDecoration(
                  labelText: 'Times per week (1–7)',
                ),
              ),
            ],
            const SizedBox(height: 12),
            Wrap(
              alignment: WrapAlignment.end,
              spacing: 8,
              runSpacing: 8,
              children: [
                TextButton(
                  onPressed: _saving ? null : _cancelEdit,
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  onPressed: _saving ? null : _saveHabit,
                  child: _saving
                      ? const SizedBox.square(
                          dimension: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('Add habit'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHabitTile(FirstHabit habit) => Card(
    key: ValueKey('first-habit-${habit.id}'),
    child: ListTile(
      title: Text(habit.name),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${_domainNameByKey(habit.domainKey)} \u00b7 ${_summaryHabit(habit)}',
          ),
          if (habit.description?.isNotEmpty ?? false) Text(habit.description!),
        ],
      ),
      leading: const Icon(Icons.check_circle_outline),
    ),
  );

  String _domainName(OnboardingDomainSelection domain) =>
      domain.customName ?? _domainNameByKey(domain.domainKey);

  String _domainNameByKey(String key) {
    for (final domain in widget.initialState.selectedDomains) {
      if (domain.domainKey == key && domain.customName != null) {
        return domain.customName!;
      }
    }
    return switch (key) {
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
  }

  String _summary(HabitSuggestion suggestion) => _habitSummary(
    suggestion.measurementType,
    suggestion.unit,
    suggestion.target,
    suggestion.targetOperator,
    suggestion.scheduleKind,
    suggestion.frequencyCount,
  );

  String _summaryHabit(FirstHabit habit) => _habitSummary(
    habit.measurementType,
    habit.unit,
    habit.target,
    habit.targetOperator,
    habit.scheduleKind,
    habit.frequencyCount,
  );

  String _habitSummary(
    HabitMeasurementType measurement,
    String unit,
    double target,
    HabitTargetOperator operator,
    HabitScheduleKind schedule,
    int count,
  ) {
    final targetLabel = operator == HabitTargetOperator.atLeast
        ? 'At least'
        : 'At most';
    final scheduleLabel = schedule == HabitScheduleKind.daily
        ? 'Daily'
        : '$count times per week';
    return '$targetLabel ${_formatNumber(target)} $unit - '
        '${_measurementLabel(measurement)} - $scheduleLabel';
  }

  String _behaviourLabel(HabitBehaviourType value) => switch (value) {
    HabitBehaviourType.positive => 'Build',
    HabitBehaviourType.reduction => 'Reduce',
    HabitBehaviourType.abstinence => 'Avoid',
  };

  String _measurementLabel(HabitMeasurementType value) => switch (value) {
    HabitMeasurementType.booleanValue => 'Done',
    HabitMeasurementType.count => 'Count',
    HabitMeasurementType.duration => 'Duration',
    HabitMeasurementType.quantity => 'Amount',
    HabitMeasurementType.currency => 'Currency',
    HabitMeasurementType.percentage => 'Percentage',
    HabitMeasurementType.frequency => 'Frequency',
    HabitMeasurementType.milestone => 'Milestone',
    HabitMeasurementType.rating => 'Rating',
  };

  static String _formatNumber(double value) =>
      value == value.roundToDouble() ? value.toInt().toString() : '$value';
}
