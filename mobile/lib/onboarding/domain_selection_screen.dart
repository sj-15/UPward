import 'dart:async';
import 'dart:math';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:material_ui/material_ui.dart';
import 'package:upward_mobile/onboarding/onboarding_repository.dart';
import 'package:upward_mobile/onboarding/onboarding_state.dart';
import 'package:upward_mobile/onboarding/first_habit_screen.dart';
import 'package:upward_mobile/onboarding/profile_basics_screen.dart';
import 'package:upward_mobile/ledger/local_ledger_repository.dart';
import 'package:upward_mobile/ledger/ledger_push_repository.dart';
import 'package:upward_mobile/today/today_screen.dart';

class DomainSelectionScreen extends StatefulWidget {
  const DomainSelectionScreen({
    required this.repository,
    required this.accountId,
    this.ledgerRepository,
    this.pushRepository,
    this.connectivity,
    required this.onSignOut,
    super.key,
  });

  final OnboardingRepository repository;
  final String accountId;
  final LocalLedgerRepository? ledgerRepository;
  final LedgerPushRepository? pushRepository;
  final Connectivity? connectivity;
  final Future<void> Function() onSignOut;

  @override
  State<DomainSelectionScreen> createState() => _DomainSelectionScreenState();
}

class _DomainSelectionScreenState extends State<DomainSelectionScreen> {
  static const _domains = [
    (key: 'career', title: 'Career', subtitle: 'Coding, projects'),
    (key: 'health', title: 'Health', subtitle: 'Gym, walking, sleep'),
    (key: 'knowledge', title: 'Knowledge', subtitle: 'Reading, learning'),
    (key: 'academics', title: 'Academics', subtitle: 'Study and exams'),
    (key: 'finance', title: 'Finance', subtitle: 'Saving and spending'),
    (
      key: 'digital_wellness',
      title: 'Digital Wellness',
      subtitle: 'Build a more balanced relationship with devices',
    ),
    (
      key: 'behaviour',
      title: 'Behaviour',
      subtitle: 'Habits you want to change',
    ),
    (key: 'lifestyle', title: 'Lifestyle', subtitle: 'Everyday routines'),
  ];

  OnboardingState? _state;
  List<OnboardingDomainSelection> _selectedDomains = [];
  final _customDomainController = TextEditingController();
  bool _loading = true;
  bool _saving = false;
  bool _signingOut = false;
  bool _showCustomDomainForm = false;
  String? _error;
  String? _notice;
  String? _customDomainError;

  @override
  void initState() {
    super.initState();
    _loadState();
  }

  @override
  void dispose() {
    _customDomainController.dispose();
    super.dispose();
  }

  Future<void> _loadState() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final cachedState = await widget.ledgerRepository
          ?.loadCachedOnboardingState();
      if (cachedState != null) {
        if (!mounted) return;
        setState(() {
          _state = cachedState;
          _selectedDomains = List.of(cachedState.selectedDomains);
          _loading = false;
        });
        unawaited(_refreshStateFromServer());
        return;
      }
      await _refreshStateFromServer();
    } on Exception {
      if (!mounted) return;
      setState(() {
        _error = 'Could not load your onboarding choices. Check your connection and try again.';
        _loading = false;
      });
    }
  }

  Future<void> _refreshStateFromServer() async {
    try {
      final state = await widget.repository.load();
      await widget.ledgerRepository?.cacheOnboardingState(state);
      if (!mounted) return;
      setState(() {
        _state = state;
        _selectedDomains = List.of(state.selectedDomains);
        _loading = false;
        _error = null;
      });
    } on Exception {
      if (!mounted) return;
      setState(() {
        if (_state == null) {
          _error = 'Could not load your onboarding choices. Check your connection and try again.';
        }
        _loading = false;
      });
    }
  }

  void _toggleDomain(String domainKey, {String? customName}) {
    setState(() {
      final isSelected = _selectedDomains.any(
        (domain) => domain.domainKey == domainKey,
      );
      if (isSelected) {
        _selectedDomains = _selectedDomains
            .where((domain) => domain.domainKey != domainKey)
            .toList();
      } else {
        _selectedDomains = [
          ..._selectedDomains,
          OnboardingDomainSelection(
            domainKey: domainKey,
            customName: customName,
          ),
        ];
      }
      _notice = null;
    });
  }

  void _beginCustomDomain() {
    setState(() {
      _showCustomDomainForm = true;
      _customDomainError = null;
    });
  }

  void _createCustomDomain() {
    final name = _customDomainController.text.trim();
    if (name.isEmpty) {
      setState(() => _customDomainError = 'Enter a domain name.');
      return;
    }
    final duplicate = _selectedDomains.any(
      (domain) => domain.customName?.toLowerCase() == name.toLowerCase(),
    );
    if (duplicate) {
      setState(
        () => _customDomainError = 'That custom domain is already selected.',
      );
      return;
    }

    FocusScope.of(context).unfocus();
    setState(() {
      _selectedDomains = [
        ..._selectedDomains,
        OnboardingDomainSelection(
          domainKey: 'custom:${_newUuidV4()}',
          customName: name,
        ),
      ];
      _customDomainController.clear();
      _customDomainError = null;
      _showCustomDomainForm = false;
      _notice = null;
    });
  }

  void _cancelCustomDomain() {
    FocusScope.of(context).unfocus();
    setState(() {
      _customDomainController.clear();
      _customDomainError = null;
      _showCustomDomainForm = false;
    });
  }

  Future<void> _continue() async {
    final currentState = _state;
    if (currentState == null || _selectedDomains.isEmpty || _saving) return;
    setState(() {
      _saving = true;
      _error = null;
      _notice = null;
    });
    try {
      final saved = await widget.repository.save(
        OnboardingState(
          currentStep: OnboardingStep.basics,
          selectedDomains: List.unmodifiable(_selectedDomains),
          timeZoneId: currentState.timeZoneId,
          weekStartDay: currentState.weekStartDay,
          primaryObjective: currentState.primaryObjective,
        ),
      );
      if (!mounted) return;
      setState(() {
        _state = saved;
        _saving = false;
        _notice = 'Your domains are saved.';
      });
      _cacheState(saved);
    } on OnboardingException {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = 'Could not save your domain choices. Check your connection and try again.';
      });
    } on FormatException {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = 'The server returned invalid onboarding data.';
      });
    } on Exception {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = 'Could not save your domain choices. Check your connection and try again.';
      });
    }
  }

  Future<void> _signOut() async {
    if (_signingOut) return;
    setState(() => _signingOut = true);
    await widget.onSignOut();
    if (mounted) setState(() => _signingOut = false);
  }

  void _cacheState(OnboardingState state) {
    if (!mounted) return;
    setState(() => _state = state);
    final ledger = widget.ledgerRepository;
    if (ledger != null) unawaited(ledger.cacheOnboardingState(state));
  }

  @override
  Widget build(BuildContext context) {
    final state = _state;
    if (!_loading && state?.currentStep == OnboardingStep.basics) {
      return ProfileBasicsScreen(
        initialState: state!,
        repository: widget.repository,
        onSignOut: _signOut,
        onSaved: _cacheState,
      );
    }
    if (!_loading && state?.currentStep == OnboardingStep.firstHabit) {
      return FirstHabitScreen(
        initialState: state!,
        repository: widget.repository,
        onSignOut: _signOut,
        onComplete: _cacheState,
      );
    }
    if (!_loading && state?.currentStep == OnboardingStep.complete) {
      return TodayScreen(
        initialState: state!,
        repository: widget.repository,
        accountId: widget.accountId,
        ledgerRepository: widget.ledgerRepository,
        pushRepository: widget.pushRepository,
        connectivity: widget.connectivity,
        onSignOut: _signOut,
      );
    }
    final domainStepComplete =
        state != null && state.currentStep != OnboardingStep.domains;
    final basicsStepComplete = state?.currentStep == OnboardingStep.firstHabit;

    return Scaffold(
      appBar: AppBar(
        title: const Text('UPward'),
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
          : _error != null && state == null
          ? _buildLoadError()
          : _buildContent(domainStepComplete, basicsStepComplete),
      bottomNavigationBar: _loading || state == null || domainStepComplete
          ? null
          : SafeArea(
              minimum: const EdgeInsets.fromLTRB(24, 8, 24, 16),
              child: FilledButton(
                onPressed: _selectedDomains.isEmpty || _saving
                    ? null
                    : _continue,
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(52),
                ),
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

  Widget _buildLoadError() => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(_error!, textAlign: TextAlign.center),
          const SizedBox(height: 16),
          FilledButton.tonal(
            onPressed: _loadState,
            child: const Text('Try again'),
          ),
        ],
      ),
    ),
  );

  Widget _buildContent(bool domainStepComplete, bool basicsStepComplete) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 600),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(24, 24, 24, 32),
          children: [
            Text(
              basicsStepComplete
                  ? 'Profile basics saved'
                  : domainStepComplete
                  ? 'Your domains'
                  : 'What do you want to grow?',
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            const SizedBox(height: 8),
            Text(
              basicsStepComplete
                  ? 'Your time zone, week start and objective are saved.'
                  : domainStepComplete
                  ? 'Your domain choices are saved.'
                  : 'Choose one or more areas. You can change your choices later.',
              style: Theme.of(context).textTheme.bodyLarge,
            ),
            const SizedBox(height: 8),
            Text(
              basicsStepComplete
                  ? 'Step 2 of 3 complete'
                  : domainStepComplete
                  ? 'Step 1 of 3 complete'
                  : 'Step 1 of 3',
              style: Theme.of(context).textTheme.labelLarge,
            ),
            const SizedBox(height: 4),
            Text('${_selectedDomains.length} selected'),
            const SizedBox(height: 16),
            if (domainStepComplete)
              ..._selectedDomains.map(_buildSavedDomain)
            else ...[
              for (final domain in _domains)
                _buildDomainTile(domain.key, domain.title, domain.subtitle),
              for (final domain in _selectedDomains.where(
                (item) => item.customName != null,
              ))
                _buildDomainTile(
                  domain.domainKey,
                  domain.customName!,
                  'Custom domain',
                ),
              const SizedBox(height: 8),
              if (_showCustomDomainForm)
                _buildCustomDomainForm()
              else
                OutlinedButton.icon(
                  key: const ValueKey('create-custom-domain'),
                  onPressed: _saving ? null : _beginCustomDomain,
                  icon: const Icon(Icons.add),
                  label: const Text('Create your own'),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(52),
                  ),
                ),
            ],
            if (basicsStepComplete && _state != null) ...[
              const Divider(height: 32),
              _buildSavedProfileValue('Time zone', _state!.timeZoneId ?? ''),
              _buildSavedProfileValue(
                'Week starts',
                _state!.weekStartDay == WeekStartDay.monday
                    ? 'Monday'
                    : 'Sunday',
              ),
              _buildSavedProfileValue(
                'Primary objective',
                _state!.primaryObjective ?? '',
              ),
            ],
            if (_notice != null) ...[
              const SizedBox(height: 12),
              Text(
                _notice!,
                style: TextStyle(color: Theme.of(context).colorScheme.primary),
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildDomainTile(String key, String title, String subtitle) {
    final selected = _selectedDomains.any((domain) => domain.domainKey == key);
    return Card(
      key: ValueKey('domain-$key'),
      margin: const EdgeInsets.only(bottom: 8),
      child: CheckboxListTile(
        value: selected,
        onChanged: _saving ? null : (_) => _toggleDomain(key),
        controlAffinity: ListTileControlAffinity.leading,
        title: Text(title),
        subtitle: Text(subtitle),
      ),
    );
  }

  Widget _buildCustomDomainForm() {
    return Card(
      key: const ValueKey('custom-domain-form'),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Create a domain',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _customDomainController,
              maxLength: 40,
              textCapitalization: TextCapitalization.sentences,
              textInputAction: TextInputAction.done,
              decoration: InputDecoration(
                labelText: 'Domain name',
                hintText: 'e.g. Creative work',
                errorText: _customDomainError,
              ),
              onChanged: (_) {
                if (_customDomainError != null) {
                  setState(() => _customDomainError = null);
                }
              },
              onSubmitted: (_) => _createCustomDomain(),
            ),
            const SizedBox(height: 8),
            Wrap(
              alignment: WrapAlignment.end,
              spacing: 8,
              runSpacing: 8,
              children: [
                TextButton(
                  onPressed: _saving ? null : _cancelCustomDomain,
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  onPressed: _saving ? null : _createCustomDomain,
                  child: const Text('Create'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSavedDomain(OnboardingDomainSelection domain) {
    final matchingDomain = _domains.where(
      (item) => item.key == domain.domainKey,
    );
    final title =
        domain.customName ??
        (matchingDomain.isEmpty
            ? domain.domainKey
            : matchingDomain.first.title);
    return ListTile(
      key: ValueKey('saved-domain-${domain.domainKey}'),
      leading: const Icon(Icons.check_circle_outline),
      title: Text(title),
      contentPadding: EdgeInsets.zero,
    );
  }

  Widget _buildSavedProfileValue(String label, String value) => ListTile(
    title: Text(label),
    subtitle: Text(value),
    contentPadding: EdgeInsets.zero,
  );

  static String _newUuidV4() {
    final random = Random.secure();
    final bytes = List<int>.generate(16, (_) => random.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final hex = bytes
        .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
        .join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
        '${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
  }
}
