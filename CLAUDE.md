@~/.claude/ios-engineering-constraints.md

# CLAUDE.md

Guidance for Claude Code in this repository. ShiftScheduler is an iOS app (SwiftUI, Redux-style, iOS 27) for managing work shifts, plus a macOS command-line tool built from the same sources.

## Build and test

Prefer the Xcode MCP tools for building and testing. The shell equivalents:

```bash
# App
xcodebuild -project ShiftScheduler.xcodeproj -scheme ShiftScheduler -destination 'platform=iOS Simulator,name=iPhone 18 Pro,OS=latest' build

# App tests
xcodebuild -project ShiftScheduler.xcodeproj -scheme ShiftScheduler -destination 'platform=iOS Simulator,name=iPhone 18 Pro,OS=latest' -only-testing:ShiftSchedulerTests test

# CLI and its tests
swift build
swift test
```

- Never report work as complete until both the app target and the test target compile. Test code can break while the app still builds.
- `Package.swift` compiles the app's `Models`, `Domain`, `Persistence`, `Repositories`, `Protocols`, `Services`, `Redux/Services` and `Redux/Errors` folders into the CLI. After changing any of them, run `swift build` too. Guard UIKit there with `#if canImport(UIKit)`.
- `scripts/assistant/run_evals.sh` calls the Claude API and costs money. Ask before running it.

## Querying the user's real shift data (CLI)

The `shift-scheduler` CLI reads the user's live schedule, shift types, locations
and change log. **For questions about their actual shifts** ("what am I working
Saturday?", "how many night shifts in December?", "when is my next day off?"),
run the CLI instead of guessing or reading source. Examples:

```bash
shift-scheduler schedule list --from today --to +60d --weekday sat --json
shift-scheduler today --json
shift-scheduler types list --json
```

- Installed at `~/bin/shift-scheduler`. If it is missing or stale, run
  `scripts/install_cli.sh` (builds the signed scheme and installs it).
- Run `shift-scheduler --help` or `shift-scheduler <command> --help` for syntax;
  the full manual, including the JSON/exit-code contract for agents, is
  `CLI_USAGE.md`.
- Always pass `--json` and parse that, not the table output.
- Reads (`schedule list`, `today`, `types list`, `locations list`, `log list`,
  `profile show`, `auth status`) are safe to run freely.
- Writes (`schedule add/edit/delete/switch`, `types`/`locations` add/edit/delete,
  `undo`, `redo`, `sync`, `log purge`, `profile set`) change the user's real
  calendar or data. Confirm with the user before running one. `delete` commands
  need `--force` when run non-interactively.
- Every write except `sync` takes `--dry-run`. It runs the same checks, writes
  nothing, and is safe to run freely. Use it to show the user exactly what a
  write would do before asking them to confirm.
- There is no filter beyond `--from`/`--to`/`--weekday`; do further filtering or
  counting on the JSON output.
- A plain `swift build` binary has no CloudKit entitlement, so `sync` only works
  from the signed build.

## Architecture

One-way flow: view → action → reducer → state, with side effects in middleware.

| Piece | Where | Rule |
|---|---|---|
| `Store` | `Redux/Core.swift` | Applies the reducer first, then runs all middleware concurrently |
| Reducers | `Redux/Reducer/` | Pure and synchronous. No I/O |
| Middleware | `Redux/Middleware/` | The only place for side effects. Dispatches a new action with the result |
| Services | `Redux/Services/` | Behind protocols, supplied by `ServiceContainer` |
| Domain logic | `Domain/`, `Models/` | Value types and pure functions |
| Persistence | `Persistence/` | Actor repositories writing JSON files, with CloudKit sync |

Paths are under `ShiftScheduler/`. Views read the store with `@Environment(\.reduxStore)`.

- **No singletons.** Don't add `.shared` instances or reach for global state. Add a service to `ServiceContainer` instead.
- **No TCA.** It was removed in October 2025. Don't use `@Dependency`, `@ObservableState` or `ReducerOf`, and ignore TCA guidance in older documents here.
- **No SwiftData.** Persistence is JSON files.
- **Deletions leave tombstones.** CloudKit can keep returning a deleted record, so deletes of shift types and locations go through `TombstoneLedger`. Don't bypass it.
- **No `DispatchQueue`.** Use `async`/`await`, `Task`, `withTaskGroup` and `@MainActor`.

## Tests

- Mock services live in the app target, in `Redux/Services/Mocks/` and `Services/Mocks/`. Tests reach them through `@testable import ShiftScheduler`. Other doubles and builders are in `ShiftSchedulerTests/Mocks/` and `ShiftSchedulerTests/Builders/`.
- Tests must never write to CloudKit or the real calendar. Inject a mock service, or a repository with a temporary directory and a test cloud store.
- Never check in a disabled test. Fix it or delete it.

## Text input

Every view with a text field must let the user dismiss the keyboard, or it can cover the Save and Delete buttons.

- Add `.dismissKeyboardOnTap()` to the view, including inside sheets.
- Add `.scrollDismissesKeyboard(.immediately)` to scrollable content.
- See `KEYBOARD_DISMISSAL_GUIDE.md` for examples.

## History

The 2025 migration log is in `docs/archive/redux-migration-log.md`. The `PHASE*`, `TCA_*` and `REDUX_*` documents in the repo root are also history, not instructions.
