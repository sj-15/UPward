import 'package:flutter_test/flutter_test.dart';
import 'package:upward_mobile/onboarding/onboarding_state.dart';

void main() {
  test('completed onboarding and explicit skip survive serialization', () {
    const state = OnboardingState(
      currentStep: OnboardingStep.complete,
      selectedDomains: [OnboardingDomainSelection(domainKey: 'career')],
      timeZoneId: 'Asia/Kolkata',
      weekStartDay: WeekStartDay.monday,
      primaryObjective: 'Prepare for interviews',
      skipForNow: true,
    );

    final restored = OnboardingState.fromJson(state.toJson());

    expect(restored.currentStep, OnboardingStep.complete);
    expect(restored.skipForNow, isTrue);
    expect(restored.selectedDomains.single.domainKey, 'career');
  });

  test('older onboarding responses default the skip choice to false', () {
    final restored = OnboardingState.fromJson({
      'currentStep': 'FIRST_HABIT',
      'selectedDomains': [
        {'domainKey': 'career', 'customName': null},
      ],
      'timeZoneId': 'Asia/Kolkata',
      'weekStartDay': 'MONDAY',
      'primaryObjective': 'Prepare for interviews',
    });

    expect(restored.currentStep, OnboardingStep.firstHabit);
    expect(restored.skipForNow, isFalse);
  });
}
