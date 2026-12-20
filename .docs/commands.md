# Commands

Tool versions are pinned in `.mise.toml`; run commands through `mise`.

## Setup

```sh
mise install                  # tuist, swiftformat, swiftlint, pre-commit
pre-commit install            # format, lint, generated-client and docs checks on commit
tuist install                 # resolve Swift packages
mise run ios:fetch-assets     # maintainers: the sign-in footage (see Media); skipped without access
tuist generate --no-open      # OpenSkateMap.xcworkspace
```

## Build and test

```sh
set -o pipefail
xcodebuild -workspace OpenSkateMap.xcworkspace -scheme OpenSkateMap \
  -destination 'platform=iOS Simulator,name=iPhone 17' test 2>&1 | xcsift -f toon -w
```

Build, install and launch:

```sh
mise run ios:run -- <launch arguments>     # on the booted simulator; SIMULATOR=<udid> when several are booted
mise run ios:install-device                # on the one reachable iPhone, cable or Wi-Fi (DEVICE=<udid> to choose), see below
```

`ios:install-device` needs no Apple Account in Xcode: it builds unsigned, downloads the personal team's
"OpenSkateMap Dev CLI" profile with `asc` (keychain profile "Ertem Personal") and signs with the certificate it
names. CI picks its simulator with `mise run -q ios:simulator-id`: an iPhone on the selected Xcode's iOS runtime.

Media: the sign-in footage (Romain Batard's, `Features/SignInKit/AGENTS.md`) isn't in this repo. `mise run
ios:fetch-assets` downloads it from the private R2 bucket `openskatemap-ios-assets` into `Features/SignInKit/Resources`
(gitignored). Use `cf auth login`, `bunx wrangler login` or `CLOUDFLARE_API_TOKEN`. The `ios:run`, `ios:install-device`,
`ios:speedflight` and `ios:release` tasks fetch it first. The last two require it. Without credentials, a fresh
checkout shows a dark sign-in screen.
The fetch checks cached files against `Features/SignInKit/Media.sha256` and downloads missing or changed
files from `<sha256>/<filename>` before replacing any local files.

`mise run ios:render-sign-in-loop` renders the phone and both iPad cuts and uploads them with Wrangler.
Pass `-- pad-landscape` to render only that cut. Commit the checksum file
after the uploads succeed. The previous keys remain available for older builds.

Every scheme's tests run in English (UK) (`testActionOptions` in `Tuist/ProjectDescriptionHelpers/Settings.swift`), so the dates and text they compare are the same whatever the simulator's language and region.

## Checks

`mise run ios:format` runs SwiftFormat, then `ios:format-pinlayout`, which orders every PinLayout chain the way its README's style guide does (the order never changes the layout); `-- --lint` only reports. `mise run ios:format-pinlayout -- --self-test` checks the ordering itself.

| Command | What it checks |
|---|---|
| `mise run ios:format` | SwiftFormat (`-- --lint` to check only) |
| `mise run ios:lint` | SwiftLint: the shared base (`ertembiyik/lint-config`, pinned in `.swiftlint.yml`, fetched on first run) and the repo's own custom rules; proves each repo rule still fires on `Lint/fixtures` |
| `mise run ios:generate-api -- --check` | The generated API client matches `APIClientKit/openapi.json` |
| `mise run ios:check-translations` | Every language in `appLanguages` has every English string, with the same format specifiers and plural variables |
| `mise run repo:verify-docs` | Doc module names, `CLAUDE.md` symlinks, and the root `AGENTS.md` index |
| `mise run repo:verify-modules` | The module graph: dependencies point down a tier, features never depend on features, every dependency is declared and used (same-tier service edges are listed) |

## CI

**iOS Gate** (`.github/workflows/ios.yml`) is the check `main` requires: the checks above (the API client one only when `openapi.json`, the generator config, `Sources/Generated` or `ios:generate-api` changed), then a build and the tests. A pull request runs only the tests its files can reach (`mise run ios:affected-tests [base] [head]` prints the selection): a module's change runs its tests and those of every module depending on it, a change only in its Tests runs its own, the app's files only build, and docs, agent skills, lint fixtures and tasks the build doesn't run skip the build. Any other path (Tuist, the xcconfigs, the workflow) runs every test, as pushes to `main` and manual runs always do. A manual run (`gh workflow run ios --ref <branch>`) also runs the API client check.

It builds through `.github/actions/build-and-test`, which restores DerivedData by a key that starts with the Xcode build, then its install (each runner image installs Xcode anew, with new file times), the Tuist manifests and `Package.resolved`, so one Xcode never builds on another's products. The Swift packages aren't cached: restoring them took as long as fetching, and RevenueCat comes from `purchases-ios-spm`, its mirror made for SwiftPM (52 MB of history instead of 1.1 GB). Pushes to `main` save DerivedData; a pull request saves it only when it found none, so pull requests never evict `main`'s. A fresh checkout gives every file a new inode and time, which would rebuild everything, so `mise run ios:ci-reuse-build` (CI only) stamps each file with a time derived from its content and has the build system ignore inode changes: only what changed rebuilds. The build runs under `env -i` with only what it needs: GitHub's per-run variables would reach every task as build settings and rebuild everything that uses a macro. The simulator starts booting in the background once the cache is restored and stamped, beside the build (booting it beside the restore slowed unpacking from under a minute to ten). It boots without its ~180 background services (Siri, Spotlight, photo analysis), which thrashed the runner for minutes after a stock boot: `.github/simulator-disabled-services.plist`, simslim's list, is copied to the host file `launchd_sim` reads its disable overrides from. A failed run keeps its test results as the `test-results-<job>` artifact.

## Acknowledgements

The Settings app shows every Swift package's licence (Settings → Apps → OpenSkateMap → Acknowledgements) from `OpenSkateMap/Resources/Settings.bundle`, which is generated and committed. After adding, removing or updating a package (`tuist install` first):

```sh
mise run ios:licenses    # needs swift-package-list: brew install swift-package-list
```

## API client

The backend repo owns the contract. After an API change there, with the backend checked out next to this repo:

```sh
mise run ios:pull-api-spec    # copies ../cloud/apps/api/openapi.json and regenerates the client
```

## Running without an Apple Account (DEBUG)

Sign in with Apple needs an Apple Account on the device and the App ID's capability. For QA and screenshots, DEBUG builds read these launch arguments (`OpenSkateMap/Sources/LaunchArgument.swift`):

| Argument | Effect |
|---|---|
| `-OSMPreviewAuth` | Apple, Google, the account API and agent connections answer from preview fakes and the session lives in memory: starts signed out, Apple, Google or any email code signs in as "Preview Skater" with no network |
| `-OSMPreviewSignedIn` | The same, but starts signed in |
| `-OSMResetOnboarding` | Forgets the introduction was seen, so it shows again |
| `-OSMAPIBaseURL <url>` | Every API call goes to `<url>` instead of production |
| `-OSMImagesBaseURL <url>` | Photo variants load from `<url>` instead of the photos domain (the seed photos' local server, `Features/OnboardingKit/Screenshots`) |
| `-OSMDebugToken <token>` | Starts signed in with that server session token, stored in the Keychain like a real sign-in; the foreground refresh loads the real account, and relaunches (offline too) keep it |
| `-OSMAnalytics YES` | Sends analytics to the production PostHog project; Debug builds send nothing without it |
| `-OSMConfetti` | Fires the celebration confetti from Contribute's Add a Spot card each time the tab appears, so it can be checked before the moments that earn it exist (read by ContributeKit) |

```sh
mise run ios:run -- -OSMPreviewSignedIn -OSMResetOnboarding
```

## A build for a phone that isn't here (Speedflight)

```sh
mise run ios:speedflight -- "<title>" "<what changed, what to test>" [screenshot.png …]
```

Cuts a signed ad hoc **Release** build (`com.ertembiyik.openskatemap`, the production API), uploads it to [speedflight.dev](https://speedflight.dev) and prints `Build page: <url>` last: that page installs it from Safari on any iPhone registered to the personal team (MD55Y22MQS), with every earlier build listed. It needs a committed, pushed HEAD and `.env.speedflight` (gitignored): `ASC_KEY_ID`/`ASC_ISSUER_ID`/`ASC_PRIVATE_KEY_PATH` (the personal team's key), `SPEEDFLIGHT_SECRET` (the upload key), `SPEEDFLIGHT_DEEP_LINK=openskatemap://` (the URL scheme the page opens the app with) and `SPEEDFLIGHT_AUTHOR`. The page link is the only key to install: share it privately; the secret never leaves the Mac and the `release` environment's secrets.

Without the Mac: Actions → **speedflight** → Run workflow (or `gh workflow run speedflight --ref <branch>`), with the same names as secrets of the `release` environment (Releases, below) and the `SPEEDFLIGHT_DEEP_LINK` variable; the link lands in the run's summary. Workflow dispatch needs the workflow on `main`. The runner signs with the fixed CI identity (`mise run ios:ci-keychain`, below). The global `speedflight` agent skill covers the rest, including adding a teammate's device.

## App icons

```sh
mise run ios:app-icons
```

The generator cuts Simple, Clear and Swirl from `Design/AppIcons/<key>.png` into Icon Composer files in
`OpenSkateMap/Resources`. It rounds RGB values to steps of six on the background, urethane and hub layers
while retaining the alpha channel. The background is hidden in tinted mode. iOS derives the other appearances.
The task checks that each default render stays above 40 dB PSNR against the source. It generates the light
and dark picker previews at 60 pt (@2x and @3x) to avoid speckled edges from downsampling at runtime.

Simple is the primary icon. Keep the generator, `ASSETCATALOG_COMPILER_ALTERNATE_APPICON_NAMES`
(`xcconfigs/Common.xcconfig`) and ProfileKit's `AppIcon` in sync. To check any appearance: `ictool <name>.icon --export-image --output-file out.png --platform iOS --rendition TintedDark --width 1024 --height 1024 --scale 1` (renditions: Default, Dark, ClearLight, ClearDark, TintedLight, TintedDark).

## Releases: a tag is a version

```sh
git tag v1.0.0 && git push origin v1.0.0   # Actions → release archives that commit and uploads it
mise run ios:release                       # the same from the Mac, with the tag checked out
```

A tag `vX.Y.Z` is the version people see (`MARKETING_VERSION`); the build number is the upload's UTC time (`YYYYMMDD.HHMM`), so every upload is newer than the last, and a version always names one commit. `ios:release` archives Release, exports for the App Store and uploads straight to App Store Connect (`destination: upload`), where the build shows in TestFlight once Apple has processed it; submitting for review stays a step in App Store Connect. Both `ios:release` and `ios:speedflight` then upload the archive's dSYMs to PostHog (`ios:upload-dsyms`), which symbolicates AnalyticsKit's MetricKit crash and hang reports with them; it uploads with hog to the project in `posthog.json`, logged in through the job's OIDC token on CI (`hog ci setup` trusts the `release` environment) or `hog auth login` on the Mac, where it only warns without a login. On the Mac it needs a clean tree, the tag pushed and `.env.speedflight`'s App Store Connect key. Other builds keep `1.0 (1)` from `xcconfigs/Common.xcconfig`.

**Secrets in CI.** The release and speedflight jobs run in the `release` environment, which holds `ASC_KEY_ID`, `ASC_ISSUER_ID`, `ASC_PRIVATE_KEY`, `CI_SIGNING_P12`, `CI_SIGNING_P12_PASSWORD`, `SPEEDFLIGHT_SECRET` and `CLOUDFLARE_API_TOKEN` (read access to the footage bucket's objects); the repository itself holds none.

**Signing in CI.** Archives sign with Apple Development and exports re-sign with Apple's cloud-managed distribution certificate through the App Store Connect key, so no distribution `.p12` exists. A runner has no development identity, so `ios:ci-keychain` imports the fixed one (certificate `46527CWCSP`, "Apple Development: Created via API", until 2027-10-15) from the `CI_SIGNING_P12` and `CI_SIGNING_P12_PASSWORD` secrets into a temporary keychain. Before it expires, make a new one the same way (`asc certificates create --certificate-type DEVELOPMENT --generate-csr …`, then a `.p12` with `/usr/bin/openssl`, whose format `security import` reads) and replace both secrets.

## Running against a local API with sample spots (DEBUG)

With the backend checked out next to this repo (`../cloud`, see its `AGENTS.md`):

```sh
cd ../cloud
bun run db:up                                         # local PostGIS (OrbStack)
DATABASE_URL=postgres://openskatemap:openskatemap@localhost:54330/openskatemap bun run db:migrate
bun run --filter @openskatemap/api seed:local         # London + Barcelona spots; prints an admin session token
bun run dev                                           # cf dev; note the port it prints
```

Then launch the app at that server, signed in with the printed token:

```sh
mise run ios:run -- -OSMAPIBaseURL http://localhost:<port> -OSMDebugToken <token>
```
