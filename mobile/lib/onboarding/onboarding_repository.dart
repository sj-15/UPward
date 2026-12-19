import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:upward_mobile/onboarding/first_habit_models.dart';
import 'package:upward_mobile/onboarding/onboarding_state.dart';

typedef SessionTokenReader = Future<String?> Function();

class OnboardingRepository {
  OnboardingRepository({
    required this.baseUri,
    required this.readSessionToken,
    http.Client? httpClient,
  }) : _httpClient = httpClient ?? http.Client();

  final Uri baseUri;
  final SessionTokenReader readSessionToken;
  final http.Client _httpClient;

  Future<OnboardingState> load() async {
    final response = await _httpClient.get(
      baseUri.resolve('/api/onboarding'),
      headers: await _authorizationHeader(),
    );
    if (response.statusCode != 200) {
      throw OnboardingException('load_failed_${response.statusCode}');
    }
    final value = jsonDecode(response.body);
    if (value is! Map<String, dynamic>) {
      throw const OnboardingException('invalid_server_response');
    }
    return OnboardingState.fromJson(value);
  }

  Future<OnboardingState> save(OnboardingState state) async {
    final response = await _httpClient.put(
      baseUri.resolve('/api/onboarding'),
      headers: {
        ...await _authorizationHeader(),
        'content-type': 'application/json',
      },
      body: jsonEncode(state.toJson()),
    );
    if (response.statusCode != 200) {
      throw OnboardingException('save_failed_${response.statusCode}');
    }
    final value = jsonDecode(response.body);
    if (value is! Map<String, dynamic>) {
      throw const OnboardingException('invalid_server_response');
    }
    return OnboardingState.fromJson(value);
  }

  Future<List<HabitSuggestion>> loadFirstHabitSuggestions() async {
    final response = await _httpClient.get(
      baseUri.resolve('/api/onboarding/first-habit-suggestions'),
      headers: await _authorizationHeader(),
    );
    if (response.statusCode != 200) {
      throw OnboardingException(
        'suggestions_load_failed_${response.statusCode}',
      );
    }
    final value = jsonDecode(response.body);
    if (value is! List) {
      throw const OnboardingException('invalid_server_response');
    }
    return value
        .map((entry) {
          if (entry is! Map<String, dynamic>) {
            throw const FormatException('Invalid habit suggestion.');
          }
          return HabitSuggestion.fromJson(entry);
        })
        .toList(growable: false);
  }

  Future<List<FirstHabit>> loadFirstHabits() async {
    final response = await _httpClient.get(
      baseUri.resolve('/api/onboarding/first-habits'),
      headers: await _authorizationHeader(),
    );
    if (response.statusCode != 200) {
      throw OnboardingException('habits_load_failed_${response.statusCode}');
    }
    final value = jsonDecode(response.body);
    if (value is! List) {
      throw const OnboardingException('invalid_server_response');
    }
    return value
        .map((entry) {
          if (entry is! Map<String, dynamic>) {
            throw const FormatException('Invalid first habit.');
          }
          return FirstHabit.fromJson(entry);
        })
        .toList(growable: false);
  }

  Future<FirstHabit> createFirstHabit(FirstHabitDraft draft) async {
    final response = await _httpClient.post(
      baseUri.resolve('/api/onboarding/first-habits'),
      headers: {
        ...await _authorizationHeader(),
        'content-type': 'application/json',
      },
      body: jsonEncode(draft.toJson()),
    );
    if (response.statusCode != 200) {
      throw OnboardingException('habit_create_failed_${response.statusCode}');
    }
    final value = jsonDecode(response.body);
    if (value is! Map<String, dynamic>) {
      throw const OnboardingException('invalid_server_response');
    }
    return FirstHabit.fromJson(value);
  }

  Future<Map<String, String>> _authorizationHeader() async {
    final token = await readSessionToken();
    if (token == null || token.isEmpty) {
      throw const OnboardingException('not_signed_in');
    }
    return {'authorization': 'Bearer $token'};
  }

  void close() => _httpClient.close();
}

class OnboardingException implements Exception {
  const OnboardingException(this.code);

  final String code;

  @override
  String toString() => 'OnboardingException: $code';
}
