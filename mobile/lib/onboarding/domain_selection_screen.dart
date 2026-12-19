import 'dart:math';

import 'package:flutter/material.dart';
import 'package:upward_mobile/onboarding/onboarding_repository.dart';
import 'package:upward_mobile/onboarding/onboarding_state.dart';

class DomainSelectionScreen extends StatefulWidget {
  const DomainSelectionScreen({
    required this.repository,
    required this.onSignOut,
    super.key,
  });

  final OnboardingRepository repository;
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
  bool _loading = true;
  bool _saving = false;
  bool _signingOut = false;
  String? _error;
  String? _notice;

  @override
  void initState() {
    super.initState();
    _loadState();
  }

  Future<void> _loadState() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final state = await widget.repository.load();
      if (!mounted) return;
      setState(() {
        _state = state;
        _selectedDomains = List.of(state.selectedDomains);
        _loading = false;
      });
    } on OnboardingException {
      if (!mounted) return;
      setState(() {
        _error = 'Could not load your onboarding choices. Check your connection and try again.';
        _loading = false;
      });
    } on FormatException {
      if (!mounted) return;
      setState(() {
        _error = 'The server returned invalid onboarding data.';
        _loading = false;
      });
    } on Exception {
      if (!mounted) return;
      setState(() {
        _error = 'Could not load your onboarding choices. Check your connection and try again.';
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

  Future<void> _addCustomDomain() async {
    final controller = TextEditingController();
    final formKey = GlobalKey<FormState>();
    final value = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Create a domain'),
        content: Form(
          key: formKey,
          child: TextFormField(
            controller: controller,
            autofocus: true,
            maxLength: 40,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(
              labelText: 'Domain name',
              hintText: 'e.g. Creative work',
            ),
            validator: (value) {
              if (value == null || value.trim().isEmpty) {
                return 'Enter a domain name.';
              }
              final duplicate = _selectedDomains.any(
                (domain) =>
                    domain.customName?.toLowerCase() ==
                    value.trim().toLowerCase(),
              );
              if (duplicate) return 'That custom domain is already selected.';
              return null;
            },
            onFieldSubmitted: (_) {
              if (formKey.currentState!.validate()) {
                Navigator.of(dialogContext).pop(controller.text.trim());
              }
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              if (formKey.currentState!.validate()) {
                Navigator.of(dialogContext).pop(controller.text.trim());
              }
            },
            child: const Text('Create'),
          ),
        ],
      ),
    );
    controller.dispose();

    if (value == null || !mounted) return;
    _toggleDomain('custom:${_newUuidV4()}', customName: value);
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

  @override
  Widget build(BuildContext context) {
    final state = _state;
    final domainStepComplete =
        state != null && state.currentStep != OnboardingStep.domains;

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
          : _error != null && state == null
          ? _buildLoadError()
          : _buildContent(domainStepComplete),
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

  Widget _buildContent(bool domainStepComplete) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 600),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(24, 24, 24, 32),
          children: [
            Text(
              domainStepComplete ? 'Your domains' : 'What do you want to grow?',
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            const SizedBox(height: 8),
            Text(
              domainStepComplete ? 'Your domain choices are saved.' : 'Choose one or more areas. You can change your choices later.',
              style: Theme.of(context).textTheme.bodyLarge,
            ),
            const SizedBox(height: 8),
            Text(
              domainStepComplete ? '1 of 3 · Saved' : '1 of 3',
              style: Theme.of(context).textTheme.labelLarge,
            ),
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
              OutlinedButton.icon(
                onPressed: _saving ? null : _addCustomDomain,
                icon: const Icon(Icons.add),
                label: const Text('Create your own'),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(52),
                ),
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
      leading: const Icon(Icons.check_circle_outline),
      title: Text(title),
      contentPadding: EdgeInsets.zero,
    );
  }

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
