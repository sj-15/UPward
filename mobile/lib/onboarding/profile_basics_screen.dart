import 'package:material_ui/material_ui.dart';
import 'package:upward_mobile/onboarding/device_time_zone.dart';
import 'package:upward_mobile/onboarding/onboarding_repository.dart';
import 'package:upward_mobile/onboarding/onboarding_state.dart';

class ProfileBasicsScreen extends StatefulWidget {
  const ProfileBasicsScreen({
    required this.initialState,
    required this.repository,
    required this.onSignOut,
    required this.onSaved,
    super.key,
  });

  final OnboardingState initialState;
  final OnboardingRepository repository;
  final Future<void> Function() onSignOut;
  final ValueChanged<OnboardingState> onSaved;

  @override
  State<ProfileBasicsScreen> createState() => _ProfileBasicsScreenState();
}

class _ProfileBasicsScreenState extends State<ProfileBasicsScreen> {
  late final TextEditingController _objectiveController;
  late WeekStartDay _weekStartDay;
  String? _timeZoneId;
  List<String> _timeZoneIds = DeviceTimeZone.fallbackIds;
  bool _detectingTimeZone = true;
  bool _saving = false;
  bool _signingOut = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _timeZoneId = widget.initialState.timeZoneId;
    _objectiveController = TextEditingController(
      text: widget.initialState.primaryObjective ?? '',
    );
    _weekStartDay = widget.initialState.weekStartDay;
    _loadTimeZoneOptions();
  }

  @override
  void dispose() {
    _objectiveController.dispose();
    super.dispose();
  }

  Future<void> _loadTimeZoneOptions() async {
    final options = await DeviceTimeZone.readOptions();
    if (!mounted) return;
    setState(() {
      final ids = options?.availableIds.isNotEmpty == true
          ? options!.availableIds
          : DeviceTimeZone.fallbackIds;
      _timeZoneIds = [...ids];
      final currentId = _timeZoneId ?? options?.currentId;
      if (currentId != null) {
        _timeZoneId = currentId;
        if (!_timeZoneIds.contains(currentId)) {
          _timeZoneIds.insert(0, currentId);
        }
      }
      _detectingTimeZone = false;
    });
  }

  Future<void> _save() async {
    final timeZoneId = _timeZoneId?.trim() ?? '';
    final objective = _objectiveController.text.trim();
    if (timeZoneId.isEmpty) {
      setState(() => _error = 'Enter your time zone to continue.');
      return;
    }
    if (objective.isEmpty) {
      setState(
        () => _error = 'Enter at least one primary objective to continue.',
      );
      return;
    }
    if (objective.length > 500) {
      setState(
        () => _error = 'Keep your objective to 500 characters or fewer.',
      );
      return;
    }
    if (_saving) return;

    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final saved = await widget.repository.save(
        OnboardingState(
          currentStep: OnboardingStep.firstHabit,
          selectedDomains: widget.initialState.selectedDomains,
          timeZoneId: timeZoneId,
          weekStartDay: _weekStartDay,
          primaryObjective: objective,
        ),
      );
      if (!mounted) return;
      widget.onSaved(saved);
    } on OnboardingException catch (exception) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = exception.code == 'save_failed_400'
            ? 'Enter a valid IANA time zone, such as Asia/Kolkata.'
            : 'Could not save your profile basics. Check your connection and try again.';
      });
    } on Exception {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = 'Could not save your profile basics. Check your connection and try again.';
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
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 600),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(24, 24, 24, 32),
            children: [
              Text(
                'A few basics',
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              const SizedBox(height: 8),
              Text(
                'Step 2 of 3',
                style: Theme.of(context).textTheme.labelLarge,
              ),
              const SizedBox(height: 20),
              DropdownMenu<String>(
                enabled: !_detectingTimeZone && !_saving,
                initialSelection: _timeZoneId,
                label: const Text('Time zone'),
                helperText: _detectingTimeZone
                    ? 'Detecting your device time zone…'
                    : 'Detected from this device. Select another if needed.',
                leadingIcon: _detectingTimeZone
                    ? const Padding(
                        padding: EdgeInsets.all(14),
                        child: SizedBox.square(
                          dimension: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      )
                    : const Icon(Icons.public),
                enableFilter: true,
                enableSearch: true,
                requestFocusOnTap: true,
                menuHeight: 400,
                dropdownMenuEntries: _timeZoneIds
                    .map(
                      (timeZoneId) => DropdownMenuEntry<String>(
                        value: timeZoneId,
                        label: timeZoneId,
                      ),
                    )
                    .toList(growable: false),
                onSelected: (timeZoneId) {
                  if (timeZoneId == null) return;
                  setState(() {
                    _timeZoneId = timeZoneId;
                    _error = null;
                  });
                },
              ),
              const SizedBox(height: 20),
              Text(
                'Week starts',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              SegmentedButton<WeekStartDay>(
                segments: const [
                  ButtonSegment(
                    value: WeekStartDay.monday,
                    label: Text('Monday'),
                  ),
                  ButtonSegment(
                    value: WeekStartDay.sunday,
                    label: Text('Sunday'),
                  ),
                ],
                selected: {_weekStartDay},
                onSelectionChanged: _saving
                    ? null
                    : (selection) =>
                          setState(() => _weekStartDay = selection.first),
              ),
              const SizedBox(height: 20),
              TextField(
                controller: _objectiveController,
                enabled: !_saving,
                maxLength: 500,
                minLines: 2,
                maxLines: 4,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  labelText: 'Your main objective',
                  hintText: 'e.g. Prepare for interviews',
                  alignLabelWithHint: true,
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: 8),
                Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ],
            ],
          ),
        ),
      ),
      bottomNavigationBar: SafeArea(
        minimum: const EdgeInsets.fromLTRB(24, 8, 24, 16),
        child: FilledButton(
          onPressed: _saving || _detectingTimeZone ? null : _save,
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
          child: _saving
              ? const SizedBox.square(
                  dimension: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('Continue'),
        ),
      ),
    );
  }
}
