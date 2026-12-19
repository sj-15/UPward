import 'package:flutter/services.dart';

class DeviceTimeZone {
  static const _channel = MethodChannel('com.upward/device');

  static const fallbackIds = [
    'UTC',
    'Asia/Kolkata',
    'Asia/Dubai',
    'Asia/Singapore',
    'Europe/London',
    'Europe/Paris',
    'America/New_York',
    'America/Los_Angeles',
    'Australia/Sydney',
  ];

  static Future<DeviceTimeZoneOptions?> readOptions() async {
    try {
      final value = await _channel.invokeMapMethod<String, dynamic>(
        'getTimeZoneOptions',
      );
      if (value == null || value['currentId'] is! String) return null;
      final availableIds = value['availableIds'];
      if (availableIds is! List) return null;
      return DeviceTimeZoneOptions(
        currentId: (value['currentId'] as String).trim(),
        availableIds: availableIds.whereType<String>().toList(growable: false),
      );
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }
}

class DeviceTimeZoneOptions {
  const DeviceTimeZoneOptions({
    required this.currentId,
    required this.availableIds,
  });

  final String currentId;
  final List<String> availableIds;
}
