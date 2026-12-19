enum OnboardingStep { domains, basics, firstHabit, complete }

enum WeekStartDay { monday, sunday }

class OnboardingDomainSelection {
  const OnboardingDomainSelection({required this.domainKey, this.customName});

  final String domainKey;
  final String? customName;

  Map<String, Object?> toJson() => {
    'domainKey': domainKey,
    'customName': customName,
  };

  factory OnboardingDomainSelection.fromJson(Map<String, dynamic> json) {
    final key = json['domainKey'];
    final name = json['customName'];
    if (key is! String || (name != null && name is! String)) {
      throw const FormatException('Invalid onboarding domain.');
    }
    return OnboardingDomainSelection(
      domainKey: key,
      customName: name as String?,
    );
  }
}

class OnboardingState {
  const OnboardingState({
    this.currentStep = OnboardingStep.domains,
    this.selectedDomains = const [],
    this.timeZoneId,
    this.weekStartDay = WeekStartDay.monday,
    this.primaryObjective,
    this.skipForNow = false,
  });

  final OnboardingStep currentStep;
  final List<OnboardingDomainSelection> selectedDomains;
  final String? timeZoneId;
  final WeekStartDay weekStartDay;
  final String? primaryObjective;
  final bool skipForNow;

  Map<String, Object?> toJson() => {
    'currentStep': _stepValue(currentStep),
    'selectedDomains': selectedDomains
        .map((domain) => domain.toJson())
        .toList(),
    'timeZoneId': timeZoneId,
    'weekStartDay': weekStartDay.name.toUpperCase(),
    'primaryObjective': primaryObjective,
    'skipForNow': skipForNow,
  };

  factory OnboardingState.fromJson(Map<String, dynamic> json) {
    final step = json['currentStep'];
    final domains = json['selectedDomains'];
    final zone = json['timeZoneId'];
    final weekStart = json['weekStartDay'];
    final objective = json['primaryObjective'];
    final skipForNow = json['skipForNow'];
    if (step is! String ||
        domains is! List ||
        weekStart is! String ||
        (zone != null && zone is! String) ||
        (objective != null && objective is! String) ||
        (skipForNow != null && skipForNow is! bool)) {
      throw const FormatException('Invalid onboarding state.');
    }
    final parsedStep = OnboardingStep.values.firstWhere(
      (value) => _stepValue(value) == step,
      orElse: () => throw const FormatException('Invalid onboarding step.'),
    );
    final parsedWeekStart = WeekStartDay.values.firstWhere(
      (value) => value.name.toUpperCase() == weekStart,
      orElse: () => throw const FormatException('Invalid week start day.'),
    );
    return OnboardingState(
      currentStep: parsedStep,
      selectedDomains: domains
          .map((value) {
            if (value is! Map<String, dynamic>) {
              throw const FormatException('Invalid onboarding domain.');
            }
            return OnboardingDomainSelection.fromJson(value);
          })
          .toList(growable: false),
      timeZoneId: zone as String?,
      weekStartDay: parsedWeekStart,
      primaryObjective: objective as String?,
      skipForNow: skipForNow as bool? ?? false,
    );
  }

  static String _stepValue(OnboardingStep value) => switch (value) {
    OnboardingStep.domains => 'DOMAINS',
    OnboardingStep.basics => 'BASICS',
    OnboardingStep.firstHabit => 'FIRST_HABIT',
    OnboardingStep.complete => 'COMPLETE',
  };
}
