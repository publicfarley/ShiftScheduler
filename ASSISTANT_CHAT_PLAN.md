# Shift Assistant — In-App Chat Powered by Apple Foundation Models

**Status:** Phases 0–5 implemented on `feat/shift-assistant` (2026-12-01), dates reworked 2026-12-02; phase 6 (CLI `ask`) not started · **Date:** 2026-12-01

## Goal

A chat screen where the user types things like *"what am I working Saturday?"*,
*"how many nights do I have in December?"*, or *"switch Friday to a day shift"*.
The on-device Apple Foundation Model (`SystemLanguageModel`) turns the request into
the same operations the `shift-scheduler` CLI runs. It answers reads directly.
Writes go to the user as a proposed change, and nothing happens until they tap
**Confirm**.

## What the docs say that affects this design

These come from the Xcode MCP documentation search and Apple's FoundationModels
skill guide:

| Fact | What it means here |
|---|---|
| The on-device model has a **4096-token context window per session**. Instructions, tool schemas, tool output, and every turn all count against it. | Keep the tool set small (4 tools) and tool output short. Recover from `contextSizeExceeded` by starting a fresh session. |
| On-device models are weak at reasoning: date arithmetic, counting, multi-step logic. | Code resolves dates and does the counting. The model only picks *which* tool to call and with *what* arguments. |
| A `@Generable` enum and `@Guide(.anyOf(...))` use **constrained decoding**, so the model can only produce valid values. | Dates come in as a typed `DayReference` enum. Shift-type names are restricted at runtime to the user's real types through a dynamic `parameters` schema. |
| **Untrusted content must never go in `Instructions`**, because the model trusts them more than the prompt. | Instructions are fixed text we write. Today's date and the user's text go in the **prompt**. |
| Changing `Instructions` invalidates the KV cache. Appending to the prompt or tool output is cheap. | Use fixed instructions and put per-turn context in the prompt. We don't need a `DynamicProfile` in v1. |
| Tools are `Sendable`, and `call(arguments:)` is `@concurrent` and can run concurrently. | Tools hold only `Sendable` service protocols and value snapshots. Shared mutable state lives in an `actor`. |
| Availability can change at runtime (`deviceNotEligible`, `appleIntelligenceNotEnabled`, `modelNotReady`). | Check it before every session, show a different UI for each reason, and re-check when the app comes to the foreground. |
| `LanguageModelError` replaces the deprecated `GenerationError` (27.0+). It is non-exhaustive. | Requires an iOS 27 deployment target (see Decision 1). Handle `.guardrailViolation`, `.refusal`, `.contextSizeExceeded`, `.unsupportedLanguageOrLocale`, `.rateLimited`, `.timeout`, and `default`. |
| Use `streamResponse` for UI. Each snapshot is cumulative. | Replace the in-progress message on every snapshot. Don't append to it. |
| Apple ships the **Foundation Models instrument** for token profiling, and the **Evaluations** framework for prompt tests. | Phase 5 uses both. Model output isn't deterministic, so it stays out of the unit test suite. |

## Architecture

```
ChatView ──action──▶ Store ──▶ AssistantReducer (pure: messages, pending change, status)
                         │
                         └──▶ AssistantMiddleware ──▶ AssistantService (actor, owns LanguageModelSession)
                                                         │  tools (Sendable)
                                                         ├─ getSchedule ──────┐
                                                         ├─ getShiftTypes ────┤  read through ServiceContainer
                                                         ├─ getChangeLog ─────┘  protocols (mock-data mode works)
                                                         └─ proposeChange ──▶ returns a PendingChange value (no side effect)
                                                                                 │
User taps Confirm ──▶ existing Redux actions (.schedule(.addShift / .performSwitchShift / .deleteShiftConfirmed / .undo / .redo))
                      ──▶ existing ScheduleMiddleware (audit log + undo stack + calendar)
```

### Why writes go through Redux and not through `CLIController`

`CLIController` writes the change log and undo stack straight to persistence. The
app keeps `undoStack`/`redoStack` and the loaded shifts in `AppState`. If the
assistant wrote the way the CLI does, the Schedule and Today screens and the
undo buttons would go stale. The app's `ScheduleMiddleware` already does
`addShift`, `performSwitchShift`, `deleteShiftConfirmed`, `undo`, and `redo` with
an audit trail. A confirmed proposal just **dispatches those actions**, so we
don't add a new write path.

### Reusing the CLI abstractions

The *read and resolve* half of the CLI is what the assistant needs. It lives in
`Sources/ShiftSchedulerCLI`, which the app target doesn't compile. Phase 1
moves the pure parts into `ShiftScheduler/Domain/` (already compiled by both the
app and `Package.swift`):

- `ReferenceResolver`: the name/symbol/UUID matching in
  `CLIController.resolveShiftType`/`resolveLocation`, rewritten as pure functions
  over `[ShiftType]`/`[Location]` that return `Result<_, ResolutionError>`
  (unique, ambiguous with candidates, or not found).
- `DayReference` + resolver: the relative-date logic in `DateParsing.swift`
  (`today`, `+60d`) and `WeekdayFilter.swift`, as a pure function
  `(DayReference, today: Date, Calendar) -> Date`.
- `ScheduleDigest`: a compact text form of a range of shifts plus deterministic
  counts by shift type. It is the tool output the model reads, and the CLI's
  table output can reuse it.

The CLI is then refactored onto these with no behaviour change (green-green
refactor against `ShiftSchedulerCLITests`).

### Tools (4, kept small for the 4096-token budget)

| Tool | Arguments (`@Generable`) | Returns |
|---|---|---|
| `getSchedule` | `from: DayReference`, `to: DayReference`, `weekday: Weekday?` | `ScheduleDigest`: one line per day (`Sat Dec 5 · Night (N) 19:00–07:00 · General`) plus counts by type. Ranges are capped at 62 days; longer ranges return counts only. |
| `getShiftTypes` | none | One line per type: title, symbol, times, location. Locations are folded in, so there's no separate tool. |
| `getChangeLog` | `limit` (`.range(1...10)`) | The last N audit entries, one line each. |
| `proposeChange` | `kind: ChangeKind` (`add`/`switchType`/`delete`/`undo`/`redo`), `day: DayReference?`, `shiftType: String?` (dynamic `.anyOf(<user's type titles>)`), `reason: String?` | Validates and resolves to a `PendingChange` (or a clear error string such as "No shift on Fri Dec 4" or "Already a Day shift"). It posts the pending change to the store and tells the model *"Proposed; the user must confirm."* **It never writes.** |

`DayReference` is a `@Generable enum`: `today`, `tomorrow`, `yesterday`,
`next(Weekday)`, `this(Weekday)`, `inDays(Int)`, `date(year:month:day:)`. The model
picks a case and code works out the actual date.

`proposeChange` uses a runtime `parameters` schema, so `shiftType` can only be
one of the user's real shift types. This rules out made-up types. The schema is
rebuilt whenever a session starts.

### Session and context management

- `AssistantService` is an `actor` that owns one `LanguageModelSession`. It is
  created lazily after an availability check and torn down on `clear` or on
  `contextSizeExceeded`. When that happens it starts a new session and replays
  the user's last message once.
- Instructions (fixed, trusted, short): role (*"You are the scheduling assistant
  inside Shift Scheduler…"*), when to use each tool, "never state a shift you did
  not get from a tool", "for any change call `proposeChange`; never claim a change
  was made", and "answer in one or two sentences".
- Each prompt starts with `Today is Tuesday, December 1, 2026.` followed by the
  user's text.
- Responses are streamed to the UI. The Swift `Task` is cancelled when the user
  sends again, clears the chat, or leaves the screen.
- The transcript isn't saved in v1 (see Decision 4). The visible message list is
  `AssistantState`; the model transcript is a detail of the actor.

### Redux slice

- `AssistantState`: `availability`, `messages: [ChatMessage]`, `streamingText`,
  `isResponding`, `pendingChange: PendingChange?`, `error: AssistantError?`.
- `AssistantAction`: `onAppear`, `availabilityChecked`, `send(String)`,
  `responseStreamed(String)`, `responseCompleted`, `responseFailed`,
  `changeProposed(PendingChange)`, `confirmChange`, `cancelChange`, `clear`.
- The reducer is pure. `confirmChange` maps `PendingChange` to the existing
  `.schedule(...)` action, the middleware dispatches it, and the result
  ("Switched Fri Dec 4 to Day ✓", or the error) is added to the chat as a
  system message.
- `AssistantServiceProtocol` goes into `ServiceContainer` with a live and a mock
  implementation, so mock-data mode and tests both work.

### UI

- Entry point: a `sparkles` toolbar button on Today and Schedule that opens the
  chat as a sheet (`.presentationDetents([.medium, .large])`), so the calendar
  stays visible behind it. On iPad at regular width it opens as an `.inspector`
  beside the Schedule calendar. The button is hidden when
  `availability == .unavailable(.deviceNotEligible)`. A tab was ruled out because
  the app already has 7 tabs and an 8th would land in iPhone's "More" overflow.
- The chat view has a message list, a streaming bubble, an input bar, and
  suggestion chips for an empty chat ("Next day off?", "This week", "Nights in
  December"). It follows the `ios-flat-design` skill.
- **Confirmation card** for a `PendingChange`: before → after (symbol, title,
  date) with **Confirm** / **Cancel**. Delete uses destructive styling.
- Unavailable states: *Turn on Apple Intelligence* (deep-links to Settings), *Model
  downloading, try again shortly*, *Language not supported*.
- Keyboard: `.scrollDismissesKeyboard(.immediately)` + `.dismissKeyboardOnTap()`
  (per CLAUDE.md). Adaptive width on iPad (`ipados-adaptive-apps`).

## Phases

**Phase 0: Decisions** (below) + bump the deployment target if approved.

**Phase 1: Shared command core** (refactor, CLI behaviour unchanged)
- Move `ReferenceResolver`, `DayReference` resolution, and `ScheduleDigest` into
  `ShiftScheduler/Domain/`, and point the CLI at them.
- Tests: pure unit tests, zero mocks (ambiguous/unique/not-found resolution;
  each `DayReference` case across month/year boundaries with a fixed `today`;
  digest counts). Existing CLI tests stay green.

**Phase 2: Assistant tools** (red-green-refactor)
- `AssistantTools/`: 4 tools over service protocols. `proposeChange`
  validation is a pure function `(ChangeKind, resolved day, shifts, types) ->
  Result<PendingChange, ProposalError>`.
- Tests: call `tool.call(arguments:)` directly against `MockCalendarService` /
  `MockPersistenceService` with fixed dates. No model involved.

**Phase 3: Service, Redux slice, middleware**
- `AssistantService` actor (availability, session lifecycle, streaming, error
  mapping) behind `AssistantServiceProtocol`.
- `AssistantState`/`AssistantAction`/reducer/`AssistantMiddleware`, wired into
  `AppState`, `AppReducer`, and the store's middleware list.
- Tests: reducer state transitions; middleware with a scripted mock assistant
  service. Check that confirm dispatches the right `.schedule` action and that
  cancel dispatches nothing.

**Phase 4: Chat UI**
- `Views/Assistant/`: `AssistantView`, `ChatBubble`, `PendingChangeCard`,
  `AssistantUnavailableView`, plus the toolbar button, sheet and iPad inspector. Check iPhone and iPad simulators,
  including Mock Data Mode.

**Phase 5: Prompt quality**
- An Evaluations suite of about 40 utterances, each with the tool call and arguments
  we expect ("what am I working saturday" → `getSchedule(next(.saturday), next(.saturday))`;
  "swap friday to nights" → `proposeChange(switchType, next(.friday), "Night")`;
  plus off-topic and adversarial inputs). Run it on a device after each model
  or OS update.
- Profile token use with the Foundation Models instrument, then trim
  instructions, guides, and digest format until a typical 6-turn chat fits
  comfortably.

**Phase 6 (optional): `shift-scheduler ask "<question>"`**
- Runs the same assistant core from the CLI on macOS 27 so prompts can be
  improved quickly without the simulator. Needs `Package.swift` platform
  `.macOS(.v27)` and FoundationModels; writes still require `--yes` or an
  interactive confirm.

## Decisions (settled 2026-12-01)

1. **Deployment target raised to iOS 27.** Matches the "latest production iOS only"
   constraint and unlocks `LanguageModelError`, dynamic tool schemas, and `DynamicProfile`.
2. **Entry point:** a sparkles toolbar button that opens a sheet on iPhone and an
   inspector on iPad. No new tab.
3. **v1 write scope:** add, switch and delete shifts, plus undo/redo. Shift types
   and locations are read-only in chat.
4. **Chat history:** ephemeral, cleared on relaunch.
5. **Confirmation:** every write needs a tap on Confirm.

## Risks

- **Model accuracy on dates and intents.** Mitigated by typed `DayReference`,
  `.anyOf` shift types, code-side resolution and counting, the confirmation step,
  and the Phase 5 evaluations.
- **Context exhaustion in long chats.** Mitigated by compact digests and capped
  ranges, plus automatic session reset on `contextSizeExceeded`.
- **Device coverage.** Apple Intelligence-capable devices only. The rest of the
  app is unaffected, and the tab hides on ineligible devices.
- **Guardrail false positives** on harmless scheduling text (e.g. "sick"). The
  instructions name the domain to lower over-blocking, and the UI shows a friendly
  retry message on `.guardrailViolation` / `.refusal`.

## Implementation notes (2026-12-01)

What changed from the plan after testing with the real on-device model in the simulator:

- **Five tools, not four.** Undo and redo moved to their own `proposeUndo` tool. In
  `proposeChange`, `day` and `shiftType` are now required: when they were optional,
  the model sent `{"kind": "switchType"}` with nothing else, so the tool drafted nothing.
- **Days are the user's own words (2026-12-02).** The first build had the model fill
  structured day and range enums (`today`, `upcoming(weekday:)`, `date(...)`,
  `thisWeek`, …). The evaluation showed that 5 of 9 drafted changes landed on the
  wrong day: the model fell back to the first cases (`today`, `tomorrow`, a range
  between two days). Now `getSchedule` takes `days` and `proposeChange` takes `day`
  as strings copied from the user ("saturday", "December 20", "next 2 weeks"), and
  `DatePhrase` in `Domain/` turns them into dates. The CLI's `--from`/`--to` also
  accept these phrases. Results over three runs each, 40 requests:

  | | Tools all pass | Dates correct |
  |---|---|---|
  | Structured day enums (before) | 67.5–72.5% | not measured (5 of 9 changes on the wrong day) |
  | User's words + `DatePhrase` (after) | 97.5–100% | 100% |

  Remaining occasional miss: "undo that" / "redo it" sometimes reads the change log
  instead of calling `proposeUndo`, so no card appears and the user has to ask again.
- **Tool output says plainly when nothing was drafted** ("NOTHING was drafted and
  there is no card to confirm"). The instructions also say to call the tool straight
  away rather than ask the user to confirm in chat. Before this change the model
  claimed a change was ready when it wasn't, and asked for a typed "yes" before drafting.
- **Today refresh.** After a confirmed change the middleware dispatches
  `.today(.loadShifts)`, because the schedule feature only reloads Schedule.
- **Return sends** in the multi-line input field.
- **Evaluations** live in `ShiftSchedulerTests/Assistant/AssistantEvaluations.swift`
  and run only with `RUN_ASSISTANT_EVALS=1` in the test runner's environment, e.g.
  `TEST_RUNNER_RUN_ASSISTANT_EVALS=1 xcodebuild test … -only-testing:ShiftSchedulerTests/AssistantEvaluationTests`.
  Besides which tools were called, a "Dates Correct" metric checks that the tool
  output names the expected day or range. A failing run lists each miss in its
  failure message; the full per-sample report is the `.xcevalresult` attachment in
  the result bundle. Don't run it while using the assistant in a simulator: the
  on-device model serves one request at a time.
