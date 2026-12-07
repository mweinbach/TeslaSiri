# Claude Instructions

This repository is an Xcode-based SwiftUI iOS app. Claude and all other agents must use Xcode MCP tools before CLI tools for project work.

The AGENTS.md is the primary source of instructions for all AI coding agents working in this repository. While the CLAUDE.md is the primary source for Claude, the AGENTS.md may be more up to date. Make sure you check it and update the CLAUDE.md with anything it is missing, and follow that.

## Highest Priority: Use Xcode MCP First

For anything inside the Xcode project, use:

- `XcodeGlob` for project file discovery.
- `XcodeRead` for reading source and plist files.
- `XcodeGrep` for searching project content.
- `XcodeUpdate` for literal replacements in existing project files.
- `XcodeRefreshCodeIssuesInFile` for quick Swift diagnostics when available.
- `BuildProject` for builds.

Do not use shell commands as the first choice for Xcode project files. Avoid `ls`, `find`, `grep`, `sed`, `cat`, direct filesystem edits, and raw `xcodebuild` unless the Xcode MCP tools are unavailable or the task is outside the Xcode project.

The Xcode MCP server only offers the tools that the installed Xcode's `xcrun mcpbridge` provides. As of December 2026 (Xcode 27.3 beta), it has build, test, diagnostics, documentation, preview, and string catalog tools but no `XcodeGlob`/`XcodeRead`/`XcodeGrep`/`XcodeUpdate`. When those are missing, use your own file tools for reads and edits and keep using MCP for builds, diagnostics, and documentation. `BuildProject` is incremental and doesn't repeat warnings from files it didn't recompile. To list every warning, run a clean `xcodebuild … build` into a scratch `-derivedDataPath`.

Allowed CLI uses:

- Git inspection and non-destructive Git setup.
- Root-level documentation and repo metadata files.
- Files not visible through Xcode MCP (or `swift test --package-path FleetKit` per `AGENTS.md` validation checklist, or creating brand-new files inside the local `FleetKit` SwiftPM package when `XcodeWrite` rejects SwiftPM folder insertion mode).
- Explicit user requests for terminal output.

When CLI fallback is necessary for project files, explain the reason.

## Project Summary

TeslaSiri (user-facing name **Wattie**) is a SwiftUI iOS 27.3+ app that connects to Tessie or Teslascope for Tesla vehicle data. It includes:

- Provider selection in Settings with separate Keychain-backed access tokens.
- Tessie and Teslascope response adapters into app-owned Fleet models, plus a sandbox (Live / Dry-Run / Demo Car) data client.
- Observable Fleet data store.
- Local cache hydration and refresh.
- Car-first Vehicle tab with a live RealityKit showroom, quick controls, and telemetry cards.
- Drive, route, 3D drive replay with Street View, drive places, charging, software update + release notes, tire pressure, telemetry, and 21-endpoint raw export flows (see `AGENTS.md` → Tessie transport).
- Home Screen, Lock Screen, and HomeView widgets plus Control Center controls with inline action feedback.
- SiriKit Car Commands (lock/unlock, lock status, charge, honk/flash) and Maps EV routing car list.
- Local notification payload handling and notification `appEntityIdentifiers` grounding; Tessie does not expose the old custom webhook-management API.
- FleetKit local Swift package (iOS/macOS 27.3): 20 Siri AI `@AppIntent(.tool)` tools (vehicle telemetry, control, cabin climate, release notes readout, drive search & drive inspection, driving/charging/battery health stats), `@AppEntity(.generable)` composite inputs, `SyncableEntity` + `IndexedEntity` models, interactive Siri snippets, Shortcuts actions, Spotlight indexing, the widget store, and shared keychain token bridge (see `AGENTS.md` → FleetKit and App Intents & `.agents/skills/siri-ai-tool-design/SKILL.md`).

## Key Files

- `TeslaSiri/ContentView.swift`: `@main` App entry point only; wires shared services into `AppRootView`.
- `TeslaSiri/UI/AppRootView.swift`: TabView shell (`AppTab`: Vehicle, Drives, Diagnostics, Settings) and shared auth/diagnostics state; handles `wattie://vehicle?vin=` deep links and `Open*Intent` routing.
- `TeslaSiri/UI/Dashboard/`: Vehicle tab (`DashboardView`, `VehicleControlDashboard.swift` with `VehicleHeroStage` and `VehicleQuickActionBar`, `VehicleTelemetryCards.swift`, `SoftwareUpdateCard`, `AppIntentDiscoveryCard`, `SignInBanner`) and DEBUG previews (`DashboardSignedInPreviews.swift`).
- `TeslaSiri/UI/Vehicle3D/`: Live RealityKit vehicle stage (`VehicleStage`, `VehicleStageView`, `VehicleShowroomStage` Dashboard hero, `DriveReplayStage` on Drives, `VehicleRoadScene` FSD-style driving scene, `VehicleModelSpec` Tessie → build mapping). See `AGENTS.md` → Architecture Notes.
- `TeslaSiri/UI/Drives/DrivePlacesIndex.swift`, `DrivePlace.swift`, `DrivePlacesStrip.swift`: on-device index of drive destinations grouped into named places (Apple Maps POIs, Tessie saved names, detected Home), with search and place filtering on the Drives tab. See `AGENTS.md` → Architecture Notes.
- `TeslaVehicleKit/`: Vendored local package: the TeslaVehicleKit RealityKit loader plus the bundled `TeslaVehicleFleet` vehicle assets (about 225 MB).
- `TeslaSiri/UI/Vehicle3D/VehicleStillCache.swift`: Caches matching parked and charging renders for the showroom until RealityKit draws. `TeslaSiri/UI/Dashboard/VehicleHeroArtwork.swift` is a neutral fallback, never a stock car.
- `TeslaSiri/UI/Drives/`: Drives tab: drive picker, route map, 3D replay and Street View, session summary, scrubber, metric tiles.
- `TeslaSiri/UI/Diagnostics/`: Provider backend diagnostics (`BackendSection`), normalized data, Spotlight debugging, sandbox / Demo Car controls (`SandboxDebugSection`), Siri verification runner (`DemoSiriVerificationRunner`, which exercises all 20 Siri tools against the Demo Car), notification webhooks, account.
- `TeslaSiri/UI/ProviderSettingsView.swift`: Settings tab (provider picker, sign-in / Disconnect, sandbox status, link to Widgets & Controls).
- `TeslaSiri/UI/Widgets/`: `Components/VehicleWidgetPanel.swift` (compiled into the app and widget extension) and the app-only `WidgetGalleryView`.
- `TeslaSiri/UI/Shared/AppTheme.swift`: Shared showroom palette, `.appSurface()`, `.readableContentWidth()`, `RelativeTimeText`; see `AGENTS.md` → Design system and the "showroom noir" color discipline.
- `TeslaSiri/UI/Shared/`: Reusable building blocks (`DashboardCard`, `CardContainer`, `StatusBadge`, `DuoAdaptiveLayout` for iPhone Duo posture and split layouts, `PreviewData`, formatters, geocoder actor, `DiagnosticMonospacedValue`).
- `TeslaSiri/FleetAPI/FleetAPIClient.swift`: Tessie API client and normalized compatibility surface (Tessie only).
- `TeslaSiri/FleetAPI/TeslascopeFleetDataClient.swift`: Teslascope data client; both providers conform to `FleetDataLoading.swift`.
- `TeslaSiri/FleetAPI/FleetSandboxDataClient.swift`: Dry-Run / Demo Car client.
- `TeslaSiri/FleetAPI/TessieAPIModels.swift`: Tessie DTO adapters.
- `TeslaSiri/FleetAPI/FleetAPIModels.swift`: Data models.
- `TeslaSiri/FleetAPI/FleetDataStore.swift`: Observable app data state (`FleetDataStore+Preview.swift` provides `previewLoaded()`).
- `TeslaSiri/FleetAPI/FleetDataCache.swift`: Cache layer.
- `TeslaSiri/FleetAPI/FleetRawDataExporter.swift`: Diagnostics raw JSON export.
- `TeslaSiri/FleetAPI/FleetAccessTokenKeychain.swift`: Keychain token storage.
- `TeslaSiri/FleetAPI/FleetDeviceIdentity.swift`: Device identity.
- `TeslaSiri/FleetAPI/FleetNotifications.swift`: Local notifications and legacy webhook payload decoding.
- `TeslaSiri/FleetAPI/FleetProviderTokenStore.swift`: provider-specific token persistence and extension mirroring.
- `TeslaSiri/Info.plist`: App metadata and background task settings.
- `FleetKit/Sources/FleetKit/`: `@AppIntent(.tool)` App Intents, `SyncableEntity` + `IndexedEntity` entities, `FleetSiriAITypes.swift` (`@AppEntity(.generable)` inputs & `VehicleCommandResultEntity`), `VehicleChargingState.swift` and `SoftwareUpdateStatus.swift` (`AppEnum`s for states with a fixed set of values; see `AGENTS.md` → Siri AI Tool Design), `SiriAIWorkflowIntents.swift`, `FleetStatsAndDriveDetailIntents.swift`, `ChargeDetailsIntent.swift`, `VehicleInfoIntent.swift` (multi-topic Get Vehicle Info), `ComfortControlIntents.swift` (seat/steering wheel heat, charging amps), `UnlockOrOpenCarIntent.swift` and `LocateCarIntent.swift` (the authenticated tools for opening the car and for its location; see `AGENTS.md` → Lock Screen policy), `CarControlStepRunner.swift` (the one sequential executor for multi-step car control; see `AGENTS.md` → Background work), `SiriInteractiveSnippetIntents.swift` (interactive snippets), `OpenEntityIntents.swift`, `Teslascope*.swift` (Teslascope transport), `FleetWidgetStore.swift` / `FleetWidgetSnapshot.swift` / `FleetWidgetActionIntent.swift` (widget data and action feedback), `FleetSandboxStore.swift`, `FleetStatsEntities.swift`, `FleetKitStatsModels.swift`, `FleetIntentClient`, snippet views (`FleetKitPackage`). The full file map is in `AGENTS.md` → Layout.
- `TeslaSiri/Skills.skillsbundle/Skills/`: Siri-read workflow `SKILL.md` skills (`vehicle-control`, `driving-and-energy-insights`, `overnight-security-check`, `prepare-trip`, `software-update-advisor`), compiled by Xcode into `Metadata.appintents/Skills.skillsc`. Refer to tools by title, never Swift type names. Never put skills in FleetKit resources (Siri doesn't read them) or as loose `.md` under `TeslaSiri/`.
- `.agents/skills/siri-ai-tool-design/SKILL.md`: Workspace coding-agent skill for Siri AI tool, generable entity, grounding, confirmation, and skill conventions. `.agents/skills/siri-evaluations/SKILL.md` covers the SiriEvaluations scenarios in `TeslaSiriSiriTests/`.
- `.agents/skills/{ios-design-taste,liquid-glass-hig,swiftui-liquid-glass,liquid-glass-animations,ipados-adaptive-layout,ios-design-review}/SKILL.md`: Workspace coding-agent skills for iOS 27 / iPadOS 27 UX craft, Liquid Glass HIG, SwiftUI implementation, 120Hz animations, adaptive layouts, and UI design review.
- `FleetKit/Sources/FleetKit/FleetKitLog.swift`: OSLog loggers (subsystem `com.maxweinbach.TeslaSiri`) + `FleetIntentLog` perform tracker; see `AGENTS.md` → Logging (FleetKitLog) for conventions and the device-debug `ENABLE_DEBUG_DYLIB` note.
- `TeslaSiri/AppIntents/`: `FleetTokenBridge`, `TeslaSiriShortcuts` (8 of 10 `AppShortcut` slots used, including `StartClimateIntent` for warm up/cool down with flexible matching; other controls route to the Control Car tool or SiriKit Car Commands), `FleetIntentDonations` (intent donations and `CarSiriVoicePhrase` user activities), `SiriCarCommandsSetup`, `BatteryReminderManager`.
- `TeslaSiriAppIntents/`: thin ExtensionKit App Intents host: `@main` plus an empty `AppIntentsPackage` conformance (FleetKit is statically linked, so no `includedPackages`).
- `Widget Extension/`: `TeslaSiri WidgetExtension` target. `VehicleWidgets.swift` has the four widgets (overview, charging, climate, security) and `VehicleControls.swift` the three Control Center controls (lock, climate, charging). See `AGENTS.md` → Widgets and controls.
- `TeslaSiriCarIntents/`: SiriKit Intents extension for Apple's built-in car commands (lock/unlock, lock status, charge and range, honk/flash) and Maps EV routing (List Cars). Logic is in `FleetKit/Sources/FleetKit/SiriCarCommands.swift`; the app registers car names and requests Siri permission in `TeslaSiri/AppIntents/SiriCarCommandsSetup.swift`. Every intent in `IntentsSupported` must have localized phrases in `TeslaSiri/<lang>.lproj/AppIntentVocabulary.plist` for every supported language (`en`, `es`). See `AGENTS.md` → SiriKit Car Commands and Maps EV routing.
- `TeslaSiriSiriTests/`: out-of-process UI test target. `WattieAppIntentsTests` (AppIntentsTesting) checks the registered tools, skills, and entities; `TeslaSiriSiriTests` runs SiriEvaluations routing scenarios behind `#if canImport(SiriEvaluations)`. Update both when tools, skills, or entities change. See `AGENTS.md` → Siri UI tests.
- **Localization (`en` + `es`)**: String Catalogs live in `TeslaSiri/{Localizable,AppShortcuts,InfoPlist}.xcstrings`, `Widget Extension/{Localizable,InfoPlist}.xcstrings`, `TeslaSiriCarIntents/{Localizable,InfoPlist}.xcstrings`, `TeslaSiriAppIntents/{Localizable,InfoPlist}.xcstrings`, and `FleetKit/Sources/FleetKit/Resources/Localizable.xcstrings`. Static `FleetKit` App Intents metadata keys are mirrored into host-target `Localizable.xcstrings` (`extractionState: "manual"`, `generatesSymbol: false`) so `Metadata.appintents` resolves them in Spanish. See `AGENTS.md` → Localization.

## Worktree Safety

Other agents may be editing files at the same time. Always inspect current status before making changes. Do not revert, overwrite, or clean up changes you did not make.

If source files are dirty from another task, leave them alone unless the user asked you to work on those exact files.

## Style

- Follow existing SwiftUI structure and naming.
- Prefer Swift concurrency over Combine.
- Avoid force unwraps.
- Keep UI changes scoped and consistent with the existing dashboard and its "showroom noir" color discipline (`AGENTS.md` → Architecture Notes).
- Keep documentation precise and current with the code.
- Do not add unrelated abstractions or broad refactors.

## Validation

Use Xcode validation tools. For Swift changes, run fast diagnostics (`XcodeRefreshCodeIssuesInFile`), `swift test --package-path FleetKit` when touching `FleetKit`, and `BuildProject` when practical. After changing Siri tools, entities, or skills, run `xcrun sirimetadataanalyzer <built TeslaSiri.app>` (and `--language es`); the baseline is 0 findings. Then update and run `TeslaSiriSiriTests`. For docs-only changes, verify file content and Git status.
