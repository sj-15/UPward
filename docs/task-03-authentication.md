# US-01a Task 3: Authentication and Session Lifecycle

## Flow

- The Flutter client checks the supplied date of birth before opening Google sign-in and sends the date only
  with the sign-in request, using the UTC calendar date. The server independently checks the date against UTC
  before verifying Google or accessing the account/session repository. Under-18 requests receive
  `403 age_restriction`; invalid/future dates receive `400 invalid_birth_date`.
- The server verifies the Google ID token signature, expiry, issuer and configured OAuth audience. A valid
  Google subject is used to upsert an account; birth date and age are not stored. Sign-in returns a random
  256-bit opaque session token. Only its SHA-256 hash is stored in `user_sessions`.
- The client stores the session token with `flutter_secure_storage`; startup restoration calls
  `GET /api/auth/me`. `POST /api/auth/signout` revokes the token before the client deletes it. A revoked,
  expired, unknown, or missing bearer token receives `401` from the protected endpoint.

The server does not log the request body or birth date. Age rejection occurs before token verification and
before any account/session database access. There are no birth date or age columns in the schema.

In debug builds, the signed-in screen includes explicit **Copy session token (debug only)** and
**Print session token (debug only)** actions for local API testing. The token is not displayed in the app. Copying sends
it to the device clipboard; printing writes it to the Flutter debug console only after the print action is tapped. Treat
it like a password, clear the clipboard and terminal output after use, and never use these actions with shared logs or
real accounts. Both actions are absent from profile and release builds.

## Configuration and integration

Set `GOOGLE_OAUTH_CLIENT_ID` in the local `.env` to the Google OAuth **web/server client ID** used as the
ID-token audience. Leaving it unset disables successful Google verification; it does not disable server
startup. The Flutter application should construct `GoogleSignInAuthenticator` with that same server client ID
and construct `AuthService` with the backend base URI and `SecureSessionCredentialStore`.

The Android app calls `restoreSession()` on startup, `signInWithGoogle(birthDate: ...)` after the user enters
their birth date, and `signOut()` to log out. The app can be launched with
`--dart-define=UPWARD_API_BASE_URI=https://localhost:8443` and
`--dart-define=GOOGLE_SERVER_CLIENT_ID=<web-client-id>`. Register the Android application ID and its signing
certificate with Google OAuth as well. On Android, the secure-storage plugin uses platform-backed encrypted
storage. The session token itself is never put in ordinary preferences, logs, or the database as plaintext.

For local Android debug builds, pass the current local CA to Dart's TLS context as well; trusting it in the
phone's browser does not configure Flutter's HTTP client. From the `mobile` directory in PowerShell:

```powershell
$devCaBase64 = [Convert]::ToBase64String([IO.File]::ReadAllBytes("..\local-dev-ca.crt"))
$webClientId = ((Get-Content .\android\app\google-services.json -Raw | ConvertFrom-Json).client[0].oauth_client | Where-Object client_type -eq 3 | Select-Object -First 1 -ExpandProperty client_id)
flutter run --dart-define=UPWARD_API_BASE_URI=https://localhost:8443 --dart-define="GOOGLE_SERVER_CLIENT_ID=$webClientId" --dart-define="UPWARD_DEV_CA_BASE64=$devCaBase64"
```

## Routes

| Method | Route | Behavior |
| --- | --- | --- |
| `POST` | `/api/auth/google` | Accepts `{ "idToken": "...", "birthDate": "YYYY-MM-DD" }`; creates/reuses an eligible account and issues a session. |
| `GET` | `/api/auth/me` | Protected endpoint; returns the authenticated account ID. |
| `POST` | `/api/auth/signout` | Revokes the bearer session and returns `204`. |

`POST /api/auth/google` allows 5 requests per client IP in each 60-second window by default. Configure
`GOOGLE_SIGNIN_RATE_LIMIT_MAX_REQUESTS` and `GOOGLE_SIGNIN_RATE_LIMIT_WINDOW_SECONDS` to adjust the local
service limit. The limit is checked before JSON deserialization; excess requests return `429
rate_limit_exceeded` and a `Retry-After` header. The limiter is process-local and bounded; production
deployments with multiple backend instances must also enforce the
approved shared edge/API-gateway rate limit rather than relying on per-instance counters alone.

If sign-out cannot contact the server or receives an unexpected response, the client reports the error and
retains the local credential rather than claiming that a still-valid server token was revoked. A `401` from
sign-out means the supplied token is already invalid, so local cleanup proceeds.

## Validation

Run backend tests/build with `mvn -f backend/pom.xml -pl server -am test`.
Run mobile tests with `cd mobile; flutter test`; run the Android app with
`flutter run --dart-define=UPWARD_API_BASE_URI=https://localhost:8443 --dart-define=GOOGLE_SERVER_CLIENT_ID=YOUR_WEB_CLIENT_ID`.
