# AccountKit

**Purpose:** Whether this device is signed in, and every way that changes: Sign in with Apple, Google or an emailed code, the account's sign-in methods, restoring and checking the stored session, signing out, deleting the account.
**Tier:** Services
**Project deps:** `APIClientKit` (packages: `FactoryKit`, OpenAPIRuntime)
**Public Factory keys:** `authSession` (`.cached`, `@MainActor`), `agentConnectionsSession` (`Scope.account`, `@MainActor`), `appleSignInManager`, `googleSignInManager`, `authAPIManager`, `agentConnectionsManager`, `keychainManager` (all `.singleton`, with `.onPreview` / `.onTest` fakes), `accountEndHandler` (bound by the app)
**Entry points:**
- `AuthSession` — `@MainActor @Observable` facade. `phase: .signedOut(notice:) | .signingIn | .signedIn(Account)`; `signInWithApple()`, `signInWithGoogle()`, `sendEmailCode(to:)` and `signInWithEmail(_:code:)`, `connectApple()`, `connectGoogle()`, `sendConnectEmailCode(to:)` and `connectEmail(_:code:)`, `disconnect(_:)`, `refreshAccount()`, `signOut()`, `deleteAccount()`; `sessionToken` and `sessionRefused(token:)` back the app's `SessionCredentials` binding.
- `AccountEndHandler` — work outside this module that runs whenever a session ends, before `Scope.account` resets (the app stops the spot sync and clears local spots).
- `AppleSignInManager` — `ASAuthorizationController` behind one `async` call; makes the nonce per attempt. `credentialState` asks Apple whether a stored Apple user id still signs in here (the completion-handler form: the async one throws away `.notFound`), `revocations` streams `credentialRevokedNotification`. `.live`, `.preview`; `init(signIn:)` never revokes.
- `GoogleSignInManager` — Google's OAuth for native apps with no SDK: `ASWebAuthenticationSession` with PKCE to the reversed client id's scheme, then the code exchanged on the device for the ID token (with a nonce). The client id is the app's Info.plist `GoogleClientID`, from the `GOOGLE_IOS_CLIENT_ID` build setting (`xcconfigs/Common.xcconfig`); the placeholder throws `.notConfigured`. `.live(clientID:)`, `.preview`.
- `AuthAPIManager` — `POST /v1/auth/apple`, `/v1/auth/google`, `/v1/auth/email/code` and `/v1/auth/email`, `GET /v1/me`, `POST /v1/auth/logout`, `DELETE /v1/me`, and `/v1/me/sign-in-methods/…` (connect Apple, Google or an email, disconnect), each mapped to `AuthAPIError` (409's `email_in_use`, `already_linked_elsewhere` and `last_method` have cases of their own). `.live(makeClient:)`, `.preview`.
- `KeychainManager` — generic-password items, after-first-unlock, this device only. `.live(service:)`, `.inMemory(_:)`, `.preview(signedInAs:)`.
- `Nonce` — random nonce and its SHA-256 hex (Apple gets the hash, the API the raw value).
- `AgentConnectionsSession` + `AgentConnectionsManager` — agents connected through MCP: `connections` (`GET /v1/me/connections`, nil until the first load this session, not cached), `disconnect(_:)`, and a connect code's `request(code:)`, `approve(code:)` and `deny(code:)` (`/v1/connect/{code}`; 404 is `AgentConnectionsError.notFound`, an expired code).
- `Account`, `SignedInAccount`, `SignedOutNotice`, `AppleCredential`, `GoogleCredential`, `SignInMethod` (`Account.signInMethods`, from `/v1/me`, nil until the server first lists them, stored with the account; a connect or disconnect answers with the new list, which replaces it). From `/v1/me`, an account that isn't a curator may carry `curatorInvite` (a `CuratorCity` it may apply to curate: id, name, its spots on the map there) or `curatorProgress` (on the way there: the city and how many spots it takes); stored with the account, so Contribute shows them after a kill.

**Ownership map:**
- Session token + account + the Apple user id it signed in with → one Keychain item (`auth.session`), owned by `AuthSession`. Nothing else stores them.
- Signed-in or not, and why the last session ended → `AuthSession.phase`.
- Account-scoped objects → `Scope.account` (APIClientKit), reset by `AuthSession` whenever a session ends, right after `accountEndHandler` runs.

## Rules

- Features talk to `AuthSession`, never to the managers.
- The stored session is restored synchronously in `init` so the first frame is right; the server check is `refreshAccount()`, which the app calls on foreground. Offline or a 5xx keeps the stored account; `401` ends the session (`.sessionExpired`), `403` too (`.accountDisabled`).
- **A revoked Apple ID signs out** (Ertem, 2026-10-20): `refreshAccount()` (launch and every foreground) first asks Apple about the session's Apple user id, and so does Apple's `credentialRevokedNotification`. `.revoked` or `.notFound` (the person stopped using Sign in with Apple for the app, or deleted their Apple Account, which sends no notification) ends the session as a `401` does (`.sessionExpired`, no new copy), then signs out on the server best-effort. `.authorized`, `.transferred` or a failed check keep it: the check never signs anyone out by failing. Sessions stored before the id was kept skip the check until the next sign-in. The server hears the same from Apple's server-to-server notices and ends the account's sessions there.
- Every API call that needs a session takes the token explicitly, and a late answer only ends the session if that token is still current. Keep both when adding calls.
- Closing Apple's or Google's sheet is not a failure: back to `.signedOut(notice: nil)`. Every other failure leaves a `SignedOutNotice` for the sign-in screen (Google's `email_in_use` is `.emailInUse`: sign in the old way, then connect Google in Settings), except email sign-in, which throws to its sheet and leaves no notice. Connecting turns a closed sheet into a `CancellationError`.
- Disconnecting Apple forgets the session's Apple user id, so Apple's revocation check no longer applies to it.
- Sign-out is local first, then best-effort on the server. Deletion is server first; the session ends only once the server confirms.
- Never log a `ClientError` description: it includes request headers. Log the `AuthAPIError` case or the error's type, as `AuthSession` does.
- Tests build a real `AuthSession` with stub managers (`AuthSessionTests`); the live `AuthAPIManager` is tested against canned responses in the API's real wire format (`AuthAPIManagerTests`).
