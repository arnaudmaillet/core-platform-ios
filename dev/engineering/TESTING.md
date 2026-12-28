# Testing

What each layer tests, and where. What runs locally and what runs in CI is in [`CLAUDE.md`](../../CLAUDE.md).

## Frameworks

- **Package tests use Swift Testing** (`import Testing`, `@Test`, `#expect`). Every package test does today; keep it that way.
- **UI tests** live in `UITests/` (the `core-platform-iosUITests` target) and use XCTest. They host on the mock app.

## What each layer tests

| Layer | Tests | Example |
|---|---|---|
| Models, display models, formatters | Pure functions: input → output, no UIKit | a count formats as "1.2k" |
| View models | State changes driven through their protocols' stand-ins | a failed load shows the error state and keeps the cached page |
| Data (repositories, stores, caches) | Behaviour against a stand-in transport or store: paging, merging, eviction, viewer change | a viewer change empties every `ViewerScoped` cache |
| Views and controllers | Layout and contracts that a regression would break silently, in a hosted window when UIKit needs one | the toolbar has one writer |
| Whole flows | UI tests, through the mock app | a guest signs up by code and their like lands |
| The repository's rules | RepoGuards scans | no hand-made avatar |

- **Test behaviour, not implementation.** A test names what the viewer or the caller sees. A refactor that keeps behaviour keeps the tests green.
- **A bug fix starts with a test that fails** without the fix, when the bug can be reproduced in a test.
- **A new rule that a scan can check** joins RepoGuards ([Architecture § Guards](ARCHITECTURE.md#guards)).

## Stand-ins and helpers

- **Stand-ins come through the protocols** the code depends on ([Components § Interfaces](COMPONENTS.md#interfaces)). Mocking a concrete type is a sign that the seam is missing.
- **Shared test helpers live in `Packages/Tools/TestSupport`**: `settle(looks:isolation:until:)` waits for main-actor work to settle instead of sleeping; `TypedInput` types in a form's input as a finger would.
- **Fixtures** for the mock backend live in `CoreNetworkingMocks`. A test that needs its own data builds it in the test, not in a shared global.
- **No shared mutable global between tests.** A fake keyboard, a clock or a singleton left set by one suite turns another suite red only when CI is slow. Reset what you set, or inject it.

## A new hero runs the conformance kit

A source of a hero (`ZoomTransitionSource`, or a `SnapFeedHeroOrigin` of a new shape) or a new flight card runs `TransitionsTestKit` in its own package's tests (#3016). The kit opens and closes it with the production flight and checks the hand-offs on each leg (`HeroRule`): what shows at take-off, how long the card holds the landing, who outlives the session, what fades after the card, a surface that stalls, a present that ends early.

1. Link the kit to the **test target only**: `.product(name: "TransitionsTestKit", package: "CoreNavigation")`. It does not build in Release, and `TargetParityGuardTests` keeps it out of every other target.
2. Describe the adopter in a `HeroAdopterFixture`: the flat colour of its still, how to build its source, a live surface if its card can fly one, and whether its landing makes the card wait. The source reads its landing from `stage.landingIsShown`. A screen's own objects go in `stage.ownedByScreen`; what only the open reader keeps goes in `stage.ownedBySession`.
3. Run it and state both answers:

   ```swift
   let report = await HeroConformance.check(adopter)
   #expect(report.violations.isEmpty, "\(report.violations)")
   #expect(report.knownGaps == [])
   ```

- **`violations`** are the adopter's to fix. **`knownGaps`** (`HeroKnownGap`) are the core's own, left as they are until their fix is decided: the test names the ones its adopter meets, so the fix turns it red and its list shrinks.
- **`skipped`** says which rules had nothing to check. A rule skipped by mistake means the fixture leaves out something the adopter does.
- **The kit reads what the views draw, not what the screen shows.** Nothing decodes in a test host: "has drawn" is said by the fixture. A flash is still judged on a device.

Models: `HeroConformanceTests` (a stub, and one bad adopter per rule), `HeroConformanceFeedTests`, `HeroConformanceMapsTests`, `HeroConformanceChatTests`.

## Timing

- **Never wait a fixed time.** Wait for the condition (`settle`, an expectation on the state). A fixed sleep is slow when it is long and flaky when it is short.
- **Bound a wait by a budget of looks, never by a clock deadline.** A starved runner freezes the process past any deadline; a budget of looks stretches with it. Assert the wait's result.
- **Wait for an event, not a passing state.** A state that ends on its own (a short animation, a play loop) can be missed entirely; count the event. Await a low-priority fill's landing instead of polling it.
- **A test that is flaky is a bug.** Open an issue with the run that failed, and fix it or quarantine it with the issue's number. Don't rerun it until it passes and move on.

## Traps

[Test traps](TEST_TRAPS.md) lists what has turned tests red or kept them falsely green here. The ones to know before writing a test:

- **A red that repeats with the same values on CI is a leak between suites**: a global, a fake keyboard notification, a shared clock. Inject it, or lock it across suites (`.ownsToastClock`, `.exclusiveMediaWork`).
- **Focus a real field only after `raisesNoKeyboard()`**: CI shows the full system keyboard in every window.
- **Keep a view model a helper returns alive** to the end of the test.
- **CI compiles with Xcode 26** and never compiles `UITests/`. Never name a local like the function its initializer calls (`let page = page()`).
- **Assert on the output of the function under test**, not on a pipeline that repeats its job.
