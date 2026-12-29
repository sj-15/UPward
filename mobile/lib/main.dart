import 'dart:convert';
import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';
import 'package:upward_mobile/auth/auth_service.dart';
import 'package:upward_mobile/onboarding/domain_selection_screen.dart';
import 'package:upward_mobile/onboarding/onboarding_repository.dart';
import 'package:upward_mobile/ledger/ledger_push_repository.dart';
import 'package:upward_mobile/ledger/local_ledger_repository.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  const localDevCaBase64 = String.fromEnvironment('UPWARD_DEV_CA_BASE64');
  const apiBaseUri = String.fromEnvironment(
    'UPWARD_API_BASE_URI',
    defaultValue: 'https://localhost:8443',
  );
  const googleServerClientId = String.fromEnvironment(
    'GOOGLE_SERVER_CLIENT_ID',
  );
  final baseUri = Uri.parse(apiBaseUri);
  final apiHttpClient = _createApiHttpClient(localDevCaBase64);
  final credentialStore = SecureSessionCredentialStore();
  final authService = AuthService(
    baseUri: baseUri,
    googleAuthenticator: GoogleSignInAuthenticator(
      serverClientId: googleServerClientId,
    ),
    credentialStore: credentialStore,
    httpClient: apiHttpClient,
  );
  runApp(
    UpwardApp(
      authService: authService,
      apiHttpClient: apiHttpClient,
      onboardingRepository: OnboardingRepository(
        baseUri: baseUri,
        readSessionToken: authService.readSessionToken,
        httpClient: apiHttpClient,
      ),
    ),
  );
}

http.Client _createApiHttpClient(String localDevCaBase64) {
  if (kDebugMode) {
    debugPrint(
      'Local development CA configured for API: ${localDevCaBase64.isNotEmpty}',
    );
  }
  if (!kDebugMode || localDevCaBase64.isEmpty) {
    return http.Client();
  }

  final securityContext = SecurityContext(withTrustedRoots: true)
    ..setTrustedCertificatesBytes(base64Decode(localDevCaBase64));
  return IOClient(HttpClient(context: securityContext));
}

class UpwardApp extends StatelessWidget {
  const UpwardApp({
    required this.authService,
    this.apiHttpClient,
    this.onboardingRepository,
    super.key,
  });

  final AuthService authService;
  final http.Client? apiHttpClient;
  final OnboardingRepository? onboardingRepository;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'UPward',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.teal),
      ),
      darkTheme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: Colors.teal,
          brightness: Brightness.dark,
        ),
      ),
      themeMode: ThemeMode.system,
      home: SignInScreen(
        authService: authService,
        apiHttpClient: apiHttpClient,
        onboardingRepository: onboardingRepository,
      ),
    );
  }
}

class SignInScreen extends StatefulWidget {
  const SignInScreen({
    required this.authService,
    this.apiHttpClient,
    this.onboardingRepository,
    super.key,
  });

  final AuthService authService;
  final http.Client? apiHttpClient;
  final OnboardingRepository? onboardingRepository;

  @override
  State<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends State<SignInScreen> {
  AuthUser? _user;
  DateTime? _birthDate;
  String? _message;
  bool _loading = true;
  bool _busy = false;
  bool _acceptedTerms = false;

  @override
  void initState() {
    super.initState();
    _restoreSession();
  }

  Future<void> _restoreSession() async {
    try {
      final user = await widget.authService.restoreSession();
      if (!mounted) return;
      setState(() {
        _user = user;
        _loading = false;
      });
    } on AuthException {
      if (!mounted) return;
      setState(() {
        _message = 'Could not verify your session. Check your connection.';
        _loading = false;
      });
    } on http.ClientException {
      if (!mounted) return;
      setState(() {
        _message = 'Could not verify your session. Check your connection.';
        _loading = false;
      });
    } on PlatformException {
      if (!mounted) return;
      setState(() {
        _message = 'Could not verify your session. Check your connection.';
        _loading = false;
      });
    } on HandshakeException {
      if (!mounted) return;
      setState(() {
        _message = 'Could not verify the server certificate. Check the local development certificate setup.';
        _loading = false;
      });
    } on FormatException {
      if (!mounted) return;
      setState(() {
        _message = 'The server returned an invalid session response.';
        _loading = false;
      });
    }
  }

  Future<void> _chooseBirthDate() async {
    final now = DateTime.now();
    final selected = await showDatePicker(
      context: context,
      initialDate: _birthDate ?? DateTime(now.year - 18, now.month, now.day),
      firstDate: DateTime(1900),
      lastDate: DateTime(now.year, now.month, now.day),
    );
    if (selected != null && mounted) {
      setState(() {
        _birthDate = selected;
        _message = null;
      });
    }
  }

  Future<void> _showPrivacyNotice() => showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Privacy Notice'),
      content: const SingleChildScrollView(
        child: Text(
          'Development build privacy notice\n\n'
          'UPward sends your date of birth to its server to check that you '
          'are at least 18. The server does not store the date of birth. '
          'Google verifies your sign-in; UPward stores the Google account '
          'identifier to associate your data with your account.\n\n'
          'If you sign in, the app stores your UPward session credential in '
          'Android secure storage. The server stores only a hash of that '
          'credential. You can sign out to revoke it.\n\n'
          'Onboarding data stored for your account includes selected '
          'domains and custom-domain names, time zone, week-start day, '
          'primary objective, and first-habit details such as name, domain, '
          'behaviour, measurement, target, schedule, and template source. '
          'The app sends this data to the UPward backend over HTTPS. The '
          'onboarding flow does not connect external habit providers.\n\n'
          'This development build does not provide in-app data export or '
          'account deletion. Do not enter production-sensitive information. '
          'Production privacy contact, hosting region, and retention details '
          'will be published before production use.',
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Close'),
        ),
      ],
    ),
  );

  Future<void> _showTerms() => showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Terms of Use — development draft'),
      content: const SingleChildScrollView(
        child: Text(
          'These draft terms apply to this development build. You must be '
          'at least 18 to create an account. Use UPward only for your own '
          'personal growth planning, keep your sign-in credentials private, '
          'and enter only information you are allowed to provide. UPward is '
          'not medical, mental-health, legal, or financial advice. This '
          'draft is separate from the Privacy Notice and must be replaced '
          'with the approved terms before production use.',
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Close'),
        ),
      ],
    ),
  );

  Future<void> _signIn() async {
    final birthDate = _birthDate;
    if (birthDate == null) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final user = await widget.authService.signInWithGoogle(
        birthDate: birthDate,
      );
      if (!mounted) return;
      setState(() {
        _user = user;
        _busy = false;
      });
    } on AgeRestrictionException {
      if (!mounted) return;
      setState(() {
        _birthDate = null;
        _message = 'You must be 18 or older to create an account.';
        _busy = false;
      });
    } on AuthException catch (exception) {
      if (!mounted) return;
      debugPrint('Sign-in authentication error: ${exception.code}');
      setState(() {
        _message = kDebugMode
            ? 'Sign-in failed (${exception.code}). Please try again.'
            : 'Sign-in could not be completed. Please try again.';
        _busy = false;
      });
    } on http.ClientException {
      if (!mounted) return;
      debugPrint('Sign-in API request failed.');
      setState(() {
        _message = kDebugMode
            ? 'Could not reach the UPward API.'
            : 'Sign-in could not be completed. Check your connection.';
        _busy = false;
      });
    } on PlatformException catch (exception) {
      if (!mounted) return;
      debugPrint('Google sign-in platform error: ${exception.code}.');
      setState(() {
        _message = kDebugMode
            ? 'Google sign-in failed (${exception.code}). Please try again.'
            : 'Google sign-in could not be completed.';
        _busy = false;
      });
    } on HandshakeException {
      if (!mounted) return;
      debugPrint('Sign-in TLS handshake failed.');
      setState(() {
        _message = kDebugMode ? 'TLS certificate check failed.' : 'Could not verify the server certificate. Check the local development certificate setup.';
        _busy = false;
      });
    } on FormatException {
      if (!mounted) return;
      setState(() {
        _message = 'The server returned an invalid sign-in response.';
        _busy = false;
      });
    }
  }

  Future<void> _signOut() async {
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      await widget.authService.signOut();
      if (!mounted) return;
      setState(() {
        _user = null;
        _birthDate = null;
        _busy = false;
      });
    } on AuthException {
      if (!mounted) return;
      setState(() {
        _message = 'Could not sign out. Check your connection and try again.';
        _busy = false;
      });
    } on http.ClientException {
      if (!mounted) return;
      setState(() {
        _message = 'Could not sign out. Check your connection and try again.';
        _busy = false;
      });
    } on PlatformException {
      if (!mounted) return;
      setState(() {
        _message = 'Could not clear the device sign-in. Please try again.';
        _busy = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final onboardingRepository = widget.onboardingRepository;
    if (!_loading && _user != null && onboardingRepository != null) {
      return DomainSelectionScreen(
        repository: onboardingRepository,
        accountId: _user!.id,
        ledgerRepository: LocalLedgerRepository(accountId: _user!.id),
        pushRepository: LedgerPushRepository(
          baseUri: onboardingRepository.baseUri,
          accountId: _user!.id,
          readSessionToken: widget.authService.readSessionToken,
          httpClient: widget.apiHttpClient,
        ),
        connectivity: Connectivity(),
        onSignOut: _signOut,
      );
    }
    return Scaffold(
      appBar: AppBar(title: const Text('UPward')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : SafeArea(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 420),
                    child: _user == null ? _buildSignIn() : _buildSignedIn(),
                  ),
                ),
              ),
            ),
    );
  }

  Widget _buildSignIn() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Sign in to UPward',
          style: Theme.of(context).textTheme.headlineSmall,
        ),
        const SizedBox(height: 12),
        const Text('You must be at least 18 years old to continue.'),
        const SizedBox(height: 20),
        OutlinedButton(
          onPressed: _busy ? null : _chooseBirthDate,
          child: Text(
            _birthDate == null
                ? 'Choose date of birth'
                : 'Date selected: ${_formatDate(_birthDate!)}',
          ),
        ),
        const SizedBox(height: 12),
        FilledButton(
          onPressed: _busy || _birthDate == null || !_acceptedTerms
              ? null
              : _signIn,
          child: _busy
              ? const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('Continue with Google'),
        ),
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          value: _acceptedTerms,
          onChanged: (value) {
            setState(() => _acceptedTerms = value ?? false);
          },
          title: const Text('I agree to the Terms of Use (development draft)'),
          controlAffinity: ListTileControlAffinity.leading,
        ),
        Wrap(
          alignment: WrapAlignment.center,
          children: [
            TextButton(
              onPressed: _showTerms,
              child: const Text('Read Terms of Use'),
            ),
            TextButton(
              onPressed: _showPrivacyNotice,
              child: const Text('Privacy Notice'),
            ),
          ],
        ),
        if (_message != null) ...[
          const SizedBox(height: 16),
          Text(_message!, textAlign: TextAlign.center),
        ],
      ],
    );
  }

  Widget _buildSignedIn() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'You are signed in.',
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SizedBox(height: 20),
        OutlinedButton(
          onPressed: _busy ? null : _signOut,
          child: _busy
              ? const CircularProgressIndicator()
              : const Text('Sign out'),
        ),
        if (_message != null) ...[
          const SizedBox(height: 16),
          Text(_message!, textAlign: TextAlign.center),
        ],
      ],
    );
  }

  static String _formatDate(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-'
      '${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';
}
