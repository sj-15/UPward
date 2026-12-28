import 'package:upward_mobile/ledger/ledger_time_zone.dart';

enum LocalActivityStatus { active, voided }

enum LocalActivitySource { manual }

enum LocalVerificationStatus { userReported }

class LocalModificationEntry {
  const LocalModificationEntry({
    required this.changeType,
    required this.previousValue,
    required this.resultingValue,
    required this.changeInstant,
    required this.actor,
    this.previousStatus,
    this.resultingStatus,
  });

  final String changeType;
  final double? previousValue;
  final double resultingValue;
  final String changeInstant;
  final String actor;
  final String? previousStatus;
  final String? resultingStatus;

  Map<String, Object?> toJson() => {
    'changeType': changeType,
    'previousValue': previousValue,
    'resultingValue': resultingValue,
    'changeInstant': changeInstant,
    'actor': actor,
    'previousStatus': previousStatus,
    'resultingStatus': resultingStatus,
  };

  factory LocalModificationEntry.fromJson(Map<String, dynamic> json) =>
      LocalModificationEntry(
        changeType: json['changeType'] as String,
        previousValue: (json['previousValue'] as num?)?.toDouble(),
        resultingValue: (json['resultingValue'] as num).toDouble(),
        changeInstant: json['changeInstant'] as String,
        actor: json['actor'] as String,
        previousStatus: json['previousStatus'] as String?,
        resultingStatus: json['resultingStatus'] as String?,
      );
}

class LocalActivityRecord {
  const LocalActivityRecord({
    required this.id,
    required this.accountId,
    required this.habitId,
    required this.localActivityDate,
    required this.occurrenceInstant,
    required this.recordedInstant,
    required this.sourceTimeZone,
    required this.quantity,
    required this.unit,
    required this.source,
    required this.verificationStatus,
    required this.status,
    required this.modificationHistory,
    this.version = 1,
  });

  final String id;
  final String accountId;
  final String habitId;
  final String localActivityDate;
  final String occurrenceInstant;
  final String recordedInstant;
  final String sourceTimeZone;
  final double quantity;
  final String unit;
  final LocalActivitySource source;
  final LocalVerificationStatus verificationStatus;
  final LocalActivityStatus status;
  final List<LocalModificationEntry> modificationHistory;
  final int version;

  bool get isQualifying => LedgerTimeZone.isQualifying(
    activityDate: localActivityDate,
    recordedInstant: recordedInstant,
    timeZoneId: sourceTimeZone,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'accountId': accountId,
    'habitId': habitId,
    'localActivityDate': localActivityDate,
    'occurrenceInstant': occurrenceInstant,
    'recordedInstant': recordedInstant,
    'sourceTimeZone': sourceTimeZone,
    'quantity': quantity,
    'unit': unit,
    'source': 'MANUAL',
    'verificationStatus': 'USER_REPORTED',
    'status': status.name.toUpperCase(),
    'version': version,
    'modificationHistory': modificationHistory
        .map((entry) => entry.toJson())
        .toList(),
  };

  factory LocalActivityRecord.fromJson(Map<String, dynamic> json) {
    if (json['source'] != 'MANUAL' ||
        json['verificationStatus'] != 'USER_REPORTED') {
      throw const FormatException('Invalid local activity provenance.');
    }
    final history = json['modificationHistory'];
    if (history is! List) {
      throw const FormatException('Invalid local activity history.');
    }
    return LocalActivityRecord(
      id: json['id'] as String,
      accountId: json['accountId'] as String,
      habitId: json['habitId'] as String,
      localActivityDate: json['localActivityDate'] as String,
      occurrenceInstant: json['occurrenceInstant'] as String,
      recordedInstant: json['recordedInstant'] as String,
      sourceTimeZone: json['sourceTimeZone'] as String,
      quantity: (json['quantity'] as num).toDouble(),
      unit: json['unit'] as String,
      source: LocalActivitySource.manual,
      verificationStatus: LocalVerificationStatus.userReported,
      status: (json['status'] as String) == 'VOIDED'
          ? LocalActivityStatus.voided
          : LocalActivityStatus.active,
      version: (json['version'] as num?)?.toInt() ?? 1,
      modificationHistory: history
          .whereType<Map<String, dynamic>>()
          .map(LocalModificationEntry.fromJson)
          .toList(growable: false),
    );
  }
}
