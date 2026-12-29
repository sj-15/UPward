enum HabitBehaviourType { positive, reduction, abstinence }

enum HabitMeasurementType {
  booleanValue,
  count,
  duration,
  quantity,
  currency,
  percentage,
  frequency,
  milestone,
  rating,
}

enum HabitTargetOperator { atLeast, atMost }

enum HabitScheduleKind { daily, timesPerWeek }

String _enumValue(String value) => switch (value) {
  'booleanValue' => 'BOOLEAN',
  'atLeast' => 'AT_LEAST',
  'atMost' => 'AT_MOST',
  'timesPerWeek' => 'TIMES_PER_WEEK',
  _ => value.toUpperCase(),
};

T _parseEnum<T extends Enum>(Iterable<T> values, String value) {
  final expected = value.toUpperCase();
  for (final candidate in values) {
    if (_enumValue(candidate.name) == expected) return candidate;
  }
  throw FormatException('Unknown habit value: $value');
}

class HabitSuggestion {
  const HabitSuggestion({
    required this.templateKey,
    required this.templateVersion,
    required this.domainKey,
    required this.name,
    required this.description,
    required this.behaviourType,
    required this.measurementType,
    required this.unit,
    required this.target,
    required this.targetOperator,
    required this.scheduleKind,
    required this.frequencyCount,
  });

  final String templateKey;
  final int templateVersion;
  final String domainKey;
  final String name;
  final String description;
  final HabitBehaviourType behaviourType;
  final HabitMeasurementType measurementType;
  final String unit;
  final double target;
  final HabitTargetOperator targetOperator;
  final HabitScheduleKind scheduleKind;
  final int frequencyCount;

  factory HabitSuggestion.fromJson(Map<String, dynamic> json) =>
      HabitSuggestion(
        templateKey: _requiredString(json, 'templateKey'),
        templateVersion: _requiredInt(json, 'templateVersion'),
        domainKey: _requiredString(json, 'domainKey'),
        name: _requiredString(json, 'name'),
        description: _requiredString(json, 'description'),
        behaviourType: _parseEnum(
          HabitBehaviourType.values,
          _requiredString(json, 'behaviourType'),
        ),
        measurementType: _parseEnum(
          HabitMeasurementType.values,
          _requiredString(json, 'measurementType'),
        ),
        unit: _requiredString(json, 'unit'),
        target: _requiredNumber(json, 'target'),
        targetOperator: _parseEnum(
          HabitTargetOperator.values,
          _requiredString(json, 'targetOperator'),
        ),
        scheduleKind: _parseEnum(
          HabitScheduleKind.values,
          _requiredString(json, 'scheduleKind'),
        ),
        frequencyCount: _requiredInt(json, 'frequencyCount'),
      );
}

class FirstHabitDraft {
  const FirstHabitDraft({
    this.templateKey,
    required this.domainKey,
    required this.name,
    this.description = '',
    required this.behaviourType,
    required this.measurementType,
    required this.unit,
    required this.target,
    required this.targetOperator,
    required this.scheduleKind,
    required this.frequencyCount,
  });

  final String? templateKey;
  final String domainKey;
  final String name;
  final String description;
  final HabitBehaviourType behaviourType;
  final HabitMeasurementType measurementType;
  final String unit;
  final double target;
  final HabitTargetOperator targetOperator;
  final HabitScheduleKind scheduleKind;
  final int frequencyCount;

  Map<String, Object?> toJson() => {
    'templateKey': templateKey,
    'domainKey': domainKey,
    'name': name,
    'description': description,
    'behaviourType': _enumValue(behaviourType.name),
    'measurementType': _enumValue(measurementType.name),
    'unit': unit,
    'target': target,
    'targetOperator': _enumValue(targetOperator.name),
    'scheduleKind': _enumValue(scheduleKind.name),
    'frequencyCount': frequencyCount,
  };
}

class FirstHabit {
  const FirstHabit({
    required this.id,
    required this.domainKey,
    required this.name,
    this.description,
    required this.behaviourType,
    required this.measurementType,
    required this.unit,
    required this.target,
    required this.targetOperator,
    required this.scheduleKind,
    required this.frequencyCount,
    this.sourceTemplateKey,
    this.sourceTemplateVersion,
  });

  final String id;
  final String domainKey;
  final String name;
  final String? description;
  final HabitBehaviourType behaviourType;
  final HabitMeasurementType measurementType;
  final String unit;
  final double target;
  final HabitTargetOperator targetOperator;
  final HabitScheduleKind scheduleKind;
  final int frequencyCount;
  final String? sourceTemplateKey;
  final int? sourceTemplateVersion;

  Map<String, Object?> toJson() => {
    'id': id,
    'domainKey': domainKey,
    'name': name,
    'description': description,
    'behaviourType': _enumValue(behaviourType.name),
    'measurementType': _enumValue(measurementType.name),
    'unit': unit,
    'target': target,
    'targetOperator': _enumValue(targetOperator.name),
    'scheduleKind': _enumValue(scheduleKind.name),
    'frequencyCount': frequencyCount,
    'sourceTemplateKey': sourceTemplateKey,
    'sourceTemplateVersion': sourceTemplateVersion,
  };

  factory FirstHabit.fromJson(Map<String, dynamic> json) => FirstHabit(
    id: _requiredString(json, 'id'),
    domainKey: _requiredString(json, 'domainKey'),
    name: _requiredString(json, 'name'),
    description: json['description'] as String?,
    behaviourType: _parseEnum(
      HabitBehaviourType.values,
      _requiredString(json, 'behaviourType'),
    ),
    measurementType: _parseEnum(
      HabitMeasurementType.values,
      _requiredString(json, 'measurementType'),
    ),
    unit: _requiredString(json, 'unit'),
    target: _requiredNumber(json, 'target'),
    targetOperator: _parseEnum(
      HabitTargetOperator.values,
      _requiredString(json, 'targetOperator'),
    ),
    scheduleKind: _parseEnum(
      HabitScheduleKind.values,
      _requiredString(json, 'scheduleKind'),
    ),
    frequencyCount: _requiredInt(json, 'frequencyCount'),
    sourceTemplateKey: json['sourceTemplateKey'] as String?,
    sourceTemplateVersion: json['sourceTemplateVersion'] as int?,
  );
}

String _requiredString(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value is! String) throw FormatException('Invalid $key.');
  return value;
}

int _requiredInt(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value is! num || value % 1 != 0) throw FormatException('Invalid $key.');
  return value.toInt();
}

double _requiredNumber(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value is! num) throw FormatException('Invalid $key.');
  return value.toDouble();
}
