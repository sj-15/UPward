/// Aggregates qualifying records for one period into the [qualifyingTotal]
/// consumed by [PeriodEvaluationEngine].
///
/// Deduplication is by record id. If the same id appears more than once (for
/// example because an offline sync delivered duplicate entries) only the first
/// occurrence is counted.
///
/// All records must carry the same [periodKey] as this aggregator.  Records
/// from a different period are rejected immediately.
library;

final class QualifyingRecord {
  QualifyingRecord({
    required this.recordId,
    required this.periodKey,
    required this.value,
  }) {
    if (recordId.trim().isEmpty) {
      throw ArgumentError.value(recordId, 'recordId', 'must not be blank');
    }
    if (periodKey.trim().isEmpty) {
      throw ArgumentError.value(periodKey, 'periodKey', 'must not be blank');
    }
    _requireNonNegative(value, 'value');
  }

  final String recordId;
  final String periodKey;

  /// Decimal string value (e.g. "4", "0.5").  Must be non-negative.
  final String value;
}

final class PeriodAggregator {
  PeriodAggregator(this.periodKey) {
    if (periodKey.trim().isEmpty) {
      throw ArgumentError.value(
        periodKey,
        'periodKey',
        'must not be blank',
      );
    }
  }

  final String periodKey;

  /// Insertion-ordered map from record id to decimal string value.
  final Map<String, String> _seen = {};

  /// Adds one record.  Returns [this] for fluent chaining.
  PeriodAggregator add(QualifyingRecord record) {
    if (record.periodKey != periodKey) {
      throw ArgumentError(
        "record period key '${record.periodKey}' "
        "does not match aggregator period key '$periodKey'",
      );
    }
    _seen.putIfAbsent(record.recordId, () => record.value);
    return this;
  }

  /// Adds all records in the iterable.  Returns [this] for fluent chaining.
  PeriodAggregator addAll(Iterable<QualifyingRecord> records) {
    for (final r in records) {
      add(r);
    }
    return this;
  }

  /// Sum of all deduplicated record values as a decimal string.
  String total() {
    if (_seen.isEmpty) return '0';
    // BigInt accumulation avoids floating-point rounding.
    var sumCoeff = BigInt.zero;
    var sumScale = 0;
    for (final v in _seen.values) {
      final d = _parseDec(v);
      if (d.scale > sumScale) {
        sumCoeff =
            sumCoeff * BigInt.from(10).pow(d.scale - sumScale) + d.coefficient;
        sumScale = d.scale;
      } else {
        sumCoeff +=
            d.coefficient * BigInt.from(10).pow(sumScale - d.scale);
      }
    }
    if (sumScale == 0) return sumCoeff.toString();
    final s = sumCoeff.toString().padLeft(sumScale + 1, '0');
    final intPart = s.substring(0, s.length - sumScale);
    final fracPart = s.substring(s.length - sumScale);
    final trimmed = fracPart.replaceAll(RegExp(r'0+$'), '');
    return trimmed.isEmpty ? intPart : '$intPart.$trimmed';
  }

  /// Number of distinct records (after deduplication).
  int get distinctCount => _seen.length;
}

void _requireNonNegative(String value, String name) {
  final match = RegExp(r'^([+-]?)(\d+)(?:\.(\d*))?$').firstMatch(value);
  if (match == null) {
    throw ArgumentError.value(value, name, 'must be a valid decimal');
  }
  if (match.group(1) == '-') {
    throw ArgumentError.value(value, name, 'must not be negative');
  }
}

({bool negative, BigInt coefficient, int scale}) _parseDec(String value) {
  final match = RegExp(r'^([+-]?)(\d+)(?:\.(\d*))?$').firstMatch(value);
  if (match == null) {
    throw ArgumentError.value(value, 'decimal', 'must be a plain base-10 value');
  }
  final fractional = match.group(3) ?? '';
  final digits = '${match.group(2)}$fractional';
  return (
    negative: match.group(1) == '-',
    coefficient: BigInt.parse(digits),
    scale: fractional.length,
  );
}
