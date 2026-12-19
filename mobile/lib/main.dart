import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';
import 'package:material_ui/material_ui.dart';
import 'package:upward_mobile/auth/auth_service.dart';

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
  runApp(
    UpwardApp(
      authService: AuthService(
        baseUri: Uri.parse(apiBaseUri),
        googleAuthenticator: GoogleSignInAuthenticator(
          serverClientId: googleServerClientId,
        ),
        credentialStore: SecureSessionCredentialStore(),
        httpClient: _createApiHttpClient(localDevCaBase64),
      ),
    ),
  );
}

http.Client _createApiHttpClient(String localDevCaBase64) {
  if (kDebugMode) {
    debugPrint(
        'Local development CA configured for API: ${localDevCaBase64.isNotEmpty}');
  }
  if (!kDebugMode || localDevCaBase64.isEmpty) {
    return http.Client();
  }

  final securityContext = SecurityContext(withTrustedRoots: true)
    ..setTrustedCertificatesBytes(base64Decode(localDevCaBase64));
  return IOClient(HttpClient(context: securityContext));
}

class UpwardApp extends StatelessWidget {
  const UpwardApp({required this.authService, super.key});

  final AuthService authService;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'UPward',
      theme:
          ThemeData(colorScheme: ColorScheme.fromSeed(seedColor: Colors.teal)),
      home: SignInScreen(authService: authService),
    );
  }
}

class SignInScreen extends StatefulWidget {
  const SignInScreen({required this.authService, super.key});

  final AuthService authService;

  @override
  State<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends State<SignInScreen> {
  AuthUser? _user;
  DateTime? _birthDate;
  String? _message;
  bool _loading = true;
  bool _busy = false;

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
        _message =
            'Could not verify the server certificate. Check the local development certificate setup.';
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
          'Your date of birth is sent to the UPward server only to check '
          'age eligibility and is not stored. Your Google account '
          'identifier is stored to associate your account. The server '
          'stores a hash of your UPward session token; the token itself '
          'is kept in Android secure storage. This summarizes the '
          'sign-in flow and is not a complete privacy notice.',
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
    } on http.ClientException catch (exception) {
      if (!mounted) return;
      debugPrint('Sign-in API request failed: ${exception.message}');
      setState(() {
        _message = kDebugMode
            ? 'Could not reach the UPward API: ${exception.message}'
            : 'Sign-in could not be completed. Check your connection.';
        _busy = false;
      });
    } on PlatformException catch (exception) {
      if (!mounted) return;
      debugPrint(
        'Google sign-in platform error: ${exception.code}: ${exception.message}',
      );
      setState(() {
        _message = kDebugMode
            ? 'Google sign-in failed (${exception.code}): ${exception.message ?? 'no details'}'
            : 'Google sign-in could not be completed.';
        _busy = false;
      });
    } on HandshakeException catch (exception) {
      if (!mounted) return;
      final details = exception.toString();
      debugPrint('Sign-in TLS handshake failed: $details');
      setState(() {
        _message = kDebugMode
            ? 'TLS certificate check failed: $details'
            : 'Could not verify the server certificate. Check the local development certificate setup.';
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
    return Scaffold(
      appBar: AppBar(title: const Text('UPward')),
      body: Center(
        child: _loading
            ? const CircularProgressIndicator()
            : ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: _user == null ? _buildSignIn() : _buildSignedIn(),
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
          onPressed: _busy || _birthDate == null ? null : _signIn,
          child: _busy
              ? const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('Continue with Google'),
        ),
        Align(
          alignment: Alignment.center,
          child: TextButton(
            onPressed: _showPrivacyNotice,
            child: const Text('Privacy Notice'),
          ),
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
        Text('You are signed in.',
            style: Theme.of(context).textTheme.titleLarge),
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
