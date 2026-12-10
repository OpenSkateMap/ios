# OnboardingKit

**Purpose:** The introduction: what OpenSkateMap is, the spots around you, your shots, your agent and notifications, one step at a time. Shown full screen once per device after the first sign-in, and again from Profile's Replay Introduction. Our own module; unrelated to the third-party OnBoardingKit package.
**Tier:** Feature
**Project deps:** `ComponentKit` (`SpotRowView`, the capsules, settings tiles), `LocationKit`, `LibraryMatchKit` (Find My Shots), `NotificationsKit`, `SpotModelKit` and `SQLiteKit` (the closest spots from the local index) (packages: `FactoryKit`, PinLayout, `SQLiteData`; tests: `CustomDump`)
**Public Factory keys:** `onboardingStore` (`.singleton`; in-memory on test and preview)
**Entry points:**
- `OnboardingViewController.presentIfNeeded(over:store:)` — `MainTabBarController` on its first appearance: full screen until finished or skipped. `make(store:)` is the same screen from the first step, whatever was answered before: what the app binds ProfileKit's `introductionScreen` to.
- `OnboardingModel` — `@MainActor @Observable`, one `Phase` enum: `.welcome`, `.location(LocationStep)` (`.notAsked`, `.locating`, `.located` with the spots in `closestSpots`, `.denied`, `.unavailable`), `.shots(canAsk:)`, `.agent`, `.notifications(canAsk:)`, `.finished`. One function per step's action: `next()`, `allowLocation()` (LocationKit's `currentLocation()`, which prompts only the first time; already allowed, the step opens on the spots), `findMyShots()` (LibraryMatchKit's `findMyShots()`, the scan left running; moves on once access is answered), `turnOnNotifications()` (NotificationsKit's `requestPermission()`; ends once the prompt is answered, without waiting for the push token), `finish()` (Skip or the last step: marks it seen). `canAsk` is false once iOS has answered (or From Your Photos is off), and the step then only says Continue, or Start Skating on the last.
- `OnboardingModel.offersAgentStep` — the one switch for Your Agent (the MCP server's link, `mcpServerURL`, with Copy and where to paste it in Claude). Off until the server is live; flip it to show the step.
- `ClosestSpotsRequest` — the three nearest spots within about 55 km, demolished ones left out (SpotModelKit's `SpotIndex.nearest`), observed, so spots a first sync brings in still appear.
- `OnboardingPageView` — a step's layout: a large rounded bold title, an optional secondary line, the items, a primary capsule and an optional Not Now at the bottom, held to the readable width on iPad. The items fade in once the page has slid in: 350 ms, then one every 140 ms, each rising 8 pt (fade only with Reduce Motion); items added later (spots arriving) stagger in the same way.
- `FeatureRowView` (a settings tile, a rounded headline and a line, read as one) and `ServerLinkView` (the link on a gray card with Copy under it, left to right in every language; Copy says Copied for 2 s with the success haptic).
- `OnboardingStore` — the seen flag (`onboarding.welcome.seen.v4` in the standard defaults; v4 is the step introduction). `.live(defaults:)`, `.inMemory(seen:)`. The DEBUG `-OSMResetOnboarding` clears it.

**Ownership map:** seen flag → `OnboardingStore`; the current step → `OnboardingModel.phase`; the closest spots → SQLite, read through `ClosestSpotsRequest`; permissions → iOS (read through LocationKit, LibraryMatchKit and NotificationsKit, never copied).

## Rules

- Each permission is asked only from its step's button; Not Now and Skip move on, and the flow goes on whatever the answer (HIG: explain why before asking). Nothing else in the app asks for notifications at launch.
- Skip sits top trailing on every step; VoiceOver's Escape is Skip. Pages slide in from the trailing edge (move and fade, 0.35 s; crossfade with Reduce Motion). No swipe paging, no progress dots.
- Copy says "we", uses Title Case for titles and buttons and sentence case for lines under them, and no em dashes. Distances follow the phone's units (`Measurement`, `.road`).
- Bump the seen key's version only when the introduction changes enough to show again.

## Seed photos for screenshots

For any screenshot of the app with spots (App Store shots, review pages). Ertem's bar: every spot in a shot has a real-looking photo (no glyph tiles, no test uploads), and nothing personal on screen.

- **Photos.** `Screenshots/photos/` holds photorealistic photos generated with Codex's built-in image generation (no third-party photos: we have no rights to them): `seed-<spot>.jpg` covers for every Barcelona spot of the local seed (`photos.tsv` lists each with its size and ThumbHash) and `library-forum-*.jpg` for New Spot's Photo Library. To use them: `bun run seed:local` in `cloud/apps/api`, then `Screenshots/seed-photos.sh` (gives the spots their covers in the local Postgres container), `python3 Screenshots/serve-photos.py` (answers the app's variant URLs from `photos/` on :8788), and `xcrun simctl addmedia <udid> Screenshots/photos/library-forum-*.jpg`. Take down any local test spot in Barcelona first (`status = 'removed'`), so only seeded spots show. A new seed spot needs its photo too: generate it with the same brief (an unretouched phone photo, eye level, no text, logos or faces) and add a `photos.tsv` row.
- **The simulator.** iPhone 17 Pro, status bar overridden to 9:41 and full battery (`xcrun simctl status_bar`), the simulated location away from the shot (no blue dot), the app installed fresh and launched with `-OSMAPIBaseURL http://localhost:<api port> -OSMImagesBaseURL http://localhost:8788 -OSMDebugToken <seed token>`. Each screen is taken twice, with `xcrun simctl ui <udid> appearance light`, then `dark`.
