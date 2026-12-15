---
paths:
  - "Packages/Core/**"
---
# Working in a Core package

Core holds what several features share: services and shared building blocks.

- **Never import a feature or name one.** A shared piece is configured by values (`Configuration`, a style enum), never by a flag named for a caller (`isProfile`, `inChat`). Its behaviour comes in through a delegate, a closure or a protocol ([Components § When to share code](../../dev/engineering/COMPONENTS.md#when-to-share-code)).
- **A service with side effects sits behind a protocol**, so features and tests can inject a stand-in.
- **No new `shared` instance for anything holding viewer state.** The composition root builds it once and injects it (`ViewerStoreGuardTests`).
- **A new shared piece gets a row** in [Components § Shared building blocks](../../dev/engineering/COMPONENTS.md#shared-building-blocks), and a RepoGuards scan when a hand-made copy would be easy to write.
- **What a Liquid Glass bubble shows is the bubble's own content**: a glass button's configuration image and title, or a glass view's `contentView`, never a container laid over or nested in it. A menu or morph moves only the glass and its own content ([Platform traps § Bars, tab bar and glass](../../dev/engineering/PLATFORM_TRAPS.md#bars-tab-bar-and-glass-ios-2627), #2928).
