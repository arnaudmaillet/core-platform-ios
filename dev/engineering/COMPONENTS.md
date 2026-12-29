# Components

How code is cut into pieces. **More files, each small and with one job, beat one large file welded to its feature.**

## One responsibility per type

- **A type does one thing**, and its name says which. If the honest description needs "and", it is two types.
- **A file holds one main type**, and its name is that type's name. Small private helpers of that type may stay in its file.
- **Split by responsibility, never into numbered parts**: one extension per protocol conformance in its own file, the layout in its own file, the data mapping in its own file. `ProfileViewController+Layout.swift` is a split; `ProfileViewController2.swift` is not.
- **A view draws, a view model decides.** A view model holds the screen's state and logic and stays free of UIKit when it can. A display model is what a row or a header shows, built from models outside the view.
- **Prefer composition to inheritance.** Build behaviour from small parts a type holds, not from a base class. Subclass UIKit's classes and the app's few base contracts (`StackScreen`), and nothing deeper.

## Sizes

| What | Should stay under | Must not pass |
|---|---|---|
| A source file | 500 lines | 1,000 lines |
| A type's body | 300 lines | |
| A function | 60 lines | |

- These are signals, not targets: a 400-line file with three jobs still needs a split.
- SwiftLint warns at 500 lines a file and 300 lines a type body (`.swiftlint.yml`). CI runs it on the changed files: an error on a line a pull request adds or modifies fails `build-test`, warnings don't (#2543).
- **On 2026-11-21, 64 source files pass 1,000 lines** (generated contracts aside). The largest is `SnapFeedViewController` at 5,382. None of them may grow. A change that touches one leaves it smaller or the same size, and moves what it adds into a new type. `FileSizeGuardTests` holds this: a new file past 1,000 lines fails, and so does a baseline file that grew. A file that got shorter lowers its baseline number in the same change.

## Splitting a large controller: collaborators with a host

A view controller that has grown to thousands of lines is split into **collaborators**, one per responsibility. The Snap feed's split (#2387) set the pattern: `SnapPagerDrive`, `SnapSoundPlayback`, `SnapCommentsCoordinator`, `SnapZoomDestination`, `SnapToolbarComposer`, `SnapCommentsDayBar`.

- **Each collaborator owns one responsibility** and the state that goes with it. A piece of state has one writer: `SnapToolbarComposer` is the only code that sets `toolbarItems`.
- **It sees its controller through a narrow protocol**, `<Collaborator>Host`, which lists only what it reads or calls. It never sees the whole controller.
- **It holds its host `unowned`**, since the controller owns it and outlives it. Closures it hands out capture `[weak self]`.
- **The controller creates it lazily** (`private(set) lazy var`) and forwards to it in one line where an outside protocol requires the controller itself to answer.
- **A test pins the forwarding** when the controller must answer for the collaborator (`SnapZoomForwardingTests` checks that every requirement is forwarded).

## Interfaces

A protocol is the seam that lets one side change without the other.

**A protocol is required:**
- at every boundary between modules (a feature's interface, a Core service seen by a feature);
- toward every service with side effects: the network, storage, caches, media playback, the clock, the system (permissions, haptics, audio session);
- wherever a test needs a stand-in;
- wherever two implementations exist or are planned (mock and real backend, two layouts of one surface).

**A protocol is not needed** for a value type, a private helper, or a concrete type used inside one module by one caller with nothing to replace in tests. Add the protocol the day a second implementation or a test needs it. A protocol with one conformer and no test double costs indirection for nothing.

**Shape:**
- **Small and named for the role**: `ProfileItemAccess`, `FeedRealtimeSubscribing`, `ToastAnchoring`. A capability reads as `-ing` or `-able`, a role as a noun. Never `…Protocol` or `I…`.
- **The consumer owns the protocol** when it is a seam for one consumer: the protocol lists what that consumer needs, and the provider conforms (`extension RealtimeClient: FeedRealtimeSubscribing {}`).
- **Compose small protocols** (`A & B`) rather than growing one large one.

## When to share code

This applies to all code, at every layer: views, view models, data, services, navigation, tests and scripts. Before writing a new piece, survey the similar and the neighbouring code ([Before you code § 3](BEFORE_YOU_CODE.md#3-look-at-the-similar-and-the-neighbouring-code)). Then:

- **The same concept under the same rules → one shared implementation.** Some examples:
  - A person's face in a bubble, a header and a row: one picture, one skeleton, the initials without a picture. One `AvatarView`.
  - Paging a list with a server token, in the inbox, the followers and the comments. One `TokenPager`.
  - Keeping fetched content within a budget and releasing it under pressure. One `CacheKit`.
  - A post liked on one screen and shown on another. One `EntityStore`.

  **A second use is the moment to extract.** Don't copy the first one.
- **A resemblance by coincidence → two implementations.** Two rows that share a height today, or two loaders that both retry three times, but that answer to different needs will change for different reasons. Factoring them welds those reasons together. Duplication is cheaper than the wrong abstraction.
- **A single use stays where it is used**, unless it is designed as a core service from the start (a design doc says so).
- **When unsure**, ask the question "if one changes, must the other change too?". Yes: share. No: keep apart.

**How to extract:**
1. **Put it in the lowest layer both users can see.**
   - Kit for models and pure logic (`TokenPager`, `TypedID`).
   - A Core package for a service or a shared domain surface (`CacheKit`, `EntityStore`, `ThreadKit`, `PostGrid`).
   - DesignSystem for a pure visual; MediaCore's `MediaUI` for anything that loads media.
   - TestSupport for a test helper.
2. **Put an interface in front of it** when it crosses a module boundary or does side effects ([Interfaces](#interfaces)). Its users depend on the interface, and the composition root injects the implementation.
3. **Configure it with values, not with its callers' names.** A `Configuration` or a style enum says what varies. A flag named for a caller (`isProfile`, `inChat`) is a leak: replace it with the property it actually changes (`size`, `pageSize`, `showsRing`).
4. **Inject behaviour.** What it works on comes in as a value. What it does goes out through a delegate, a closure or a protocol. The shared piece never imports a feature.
5. **Move the existing use onto it in the same pull request**, so there is never a period with two implementations.
6. **Guard it** when a hand-made copy is easy to write. A RepoGuards scan fails on the copy (`HandMadeAvatarGuardTests`, `ImageCachesOutsidePipelineGuardTests`, `LaunchArgumentReadGuardTests`).

## Shared building blocks

Look here before writing any of these. Add a row when you create a shared piece.

### Data, services and logic

| Concept | Shared piece | Where | Guard |
|---|---|---|---|
| Paging with a server token | `TokenPager` | CoreModels | |
| An entity's identifier | `TypedID` | CoreModels | |
| A post or profile shown on several screens | `EntityStore` | EntityStore | |
| A caption its author edits (#3109): shown everywhere at once, put back if refused; a surface drawing its own copy of the post reads each delivery through the edit | `EntityStore.editCaption` / `revertCaption`, `withCaptionEdit`, `PostCaptionEditShowing` | EntityStore, PostGrid | |
| A cache with budgets, trims and release rules | `ManagedCache`, `CacheCoordinator`, `CacheBudgets` | CacheKit | |
| A fetched image | `ImagePipeline` | MediaCore | `ImageCachesOutsidePipelineGuardTests`, `UnsizedImageDecodesGuardTests` |
| Observing a store's changes | `StoreChanges` | CoreStorage | `NotificationNameGuardTests` |
| A cache of the viewer's data | `ViewerScoped` | AuthInterface | `ViewerScopedGuardTests` |
| The author's drafts, of every kind, per profile and on this device: words and voices, and posts with media, whose folder holds the post, its files and its publish keys (#3106) | `PostDraftStore`, and `PostDraftStore.media` (`MediaDraftStore`, `MediaDraftWork`); a post in the making as it is stored: `StoredPost`, read with no view by `RestoredPost`, written by `DraftKeeper` (Upload) | CoreStorage; Upload | `ViewerStoreGuardTests`; `StoredPostEditsTests` |
| A post published behind the app: one at a time, as the profile it was made under, its progress, failure, Retry and Cancel (#3107); text and voice posts too | `PostOutbox`, over a `MediaDraftWork`, uploading through `BackgroundMediaUploadTransport`; what the server has of it and the videos made ready for it, kept from one try to the next (#3158): `PostFileMemory` over `PublishKeyring` and the stored copy; shown through `OutgoingPostsHandling` and `OutgoingPostsCard` | Upload; UploadInterface | |
| A handoff of a just-composed post | `ComposedPostChannel` | CoreModels | |
| The viewer's own new post on a surface that reads its posts from the server (#3108): shown at once, until that surface's own answer has held it | `JustPublishedPosts` | CoreStorage | `JustPublishedPostsTests` |
| One sound at a time (#3173): who holds the sound, who yields and when it resumes. A person's voice, take or media asks for it (`take`, `takeForMedia`); what plays follows it (`follow`) | `AudioFocus` | CoreModels | `AudioFocusTests`, `AudiblePlayerGuardTests` |
| Where the app stands, for all that plays (#3175): everything holds as it stops being active, and goes on after | `AppActivity`, fed by the one `AppActivityReader` (MediaPlayback) | CoreModels | `PlaybackActivityGuardTests` |
| A clip or a track that holds for a while: a set of reasons, resumed once none is left, its sound out in 0.1 s and back in 0.3 s | `SnapCellPlayback.Hold`, `SoundSheetTrackHolds` (Feed) over `VideoPlaybackController.hold` / `resume` and `FadingPause` | MediaPlayback | |
| A clip or a track that loops: no hole, a 25 ms fade each side of the seam (#3009) | `SeamlessLoop` (an `AVQueuePlayer` and a twin item) | MediaPlayback | |
| A post's place on the map: the author's five levels, the ceilings above them (under 18, City Level, Ghost Mode), what a server can hold, and the only point that may leave the device (#3100) | `PostPlaceChoice`, `PostPlacePrecision`, `PostPlaceRules`, `PostPlaceAreas`; every publish path goes through `PostPlaceGate` (Upload) | CoreModels | |
| Where a post being made stands on the map: the "On the map" row and its sheet, with the real map as preview, for every kind of post (#3102) | `PostPlaceChoosing` (MapsInterface), made by `PostPlaceChooserFactory` (Maps); the starting level is `PostPlaceDefaultStore` (CoreStorage) | MapsInterface | |
| Putting a file in the photo library: add-only access, all the copies or none (#3111) | `PhotoLibrarySaver` behind `PhotoLibrarySaving`; a post's media, with its author's credit and nothing of where it was shot, `MediaSaver` behind `MediaSaving` | MediaPlayback / `Saving` | |
| The one sound a post is set to, and which posts hold it in their file or name it (`audio_ref`) (#3113) | `PostSoundtrack` (Upload) over `PostSoundLink` | CoreModels | |
| "Save to Photos" on a post: which rows it offers, the save, its progress and its words (#3111) | `PostSaveOffer`, `PostMediaSaves` read from the window's trait (`PostMediaSavesTrait`, [ADR 0016](decisions/0016-app-wide-actions-through-a-trait.md)) | PostSurfaces / `Saving` | |
| Which city or country a map pin belongs to, how many posts it holds, and what the map names at each scale (#3103) | `MapPlaceBook`, `MapPlaceScale`; the number from `MapPlaceCounting` alone, never a count of the pins held | Maps | |
| Where the map's faces stand: one ring of four a city or a country, what a smaller place shows by its distance to a bigger one, the free zone round a ring (#3161) | `PlacementRings` (the plan) and its distances, `PlacementRingTuning`, the one place to tune them; the change of level is `MapFacesLevels` | Maps | `PlacementRingTests` |
| Rewriting a media host | `HostRewrite` | CoreModels | `SharedHelperGuardTests` |
| Notification observer tokens | `NotificationTokens` | CoreModels | `SharedHelperGuardTests` |
| A launch argument | `LaunchArgument` | LaunchArguments | `LaunchArgumentReadGuardTests` |
| How many of an object are alive: what must not pile up registers a source, and the tests, the endurance journey and the debug dashboard read the same counts (#3128). Debug, or Release with `LOAD_SUITE` | `LiveCensus`; how to run the load suite: [dev/performance](../performance/README.md) | CoreNavigation / `Instrumentation` | |
| Closing a screen | `StackArbiter`, `closeScreen()` | CoreNavigation, DesignSystem | `StackCloseGuardTests` |
| A hero's timing: every leg's curve and its duration each way, 0.3 s to open, 0.22 s to close whatever the source and any bounce included (#3130), the hand's velocity tilting its departure (#3005); a close's small bounce on its source, asked by the source, off by default (#3006) | `HeroTiming`; `ZoomTransitionSource.zoomLanding` (`HeroLanding`) | CoreNavigation / `Transitions` | |
| A hero landing's clock: on a view of the flight, never on the page or the screen it carries, so their own animations cannot end it (#3004) | `HeroPacer.pace(_:in:)`, first on every animator that lands through keyframes (the grab's landing, the tap-back) | CoreNavigation / `Transitions` | |
| A hero landing's hold: the card stays over its source until the source's own surface has DRAWN, not merely been handed a frame, asking a source it keeps for the hold (#3003) | `ZoomAnimator.holdCard`, asking through `ZoomLandingHoldSource`; a grid's or shelf's answer `GridVideoPlaybackCoordinator.isSurfaceRendering` (`isDrawingVisibly`) | CoreNavigation / `Transitions`, PostGrid | |
| How long one of the app's own animations takes, by role, never a number at the call site (#3140): feedback 0.12 s; an element or a surface 0.2 s in, 0.16 s out; the hero 0.22 s; what a finger lets go of, a spring. First moving frame to rest; never UIKit's own animations (bars, keyboard, menus, push), nor motion with a character of its own | `MotionPace`: a site through `animate(_:_:today:…)`, the default since 2026-12-27, off with `-motion-pace-off`; read by `SheetPace`, `HeroTiming`, `ReactionPace`, `AppearMotion` | DesignSystem | `MotionPaceGuardTests` |
| Presenting a sheet, and its pace: open, close and a change of detent (#3018; off with `-sheet-pace-off`) | `adoptSheet()`, `animateOnPace(_:)`, `SheetPace` | DesignSystem | `SheetPaceGuardTests` |
| The look of everything that takes part in a hero: the destination's ground, read once before the first frame and handed to the chrome replica and the bars; the participants are listed on the type (#3129) | `HeroGround`; `ZoomTransitionDestination.zoomGround`, `zoomWearGround(_:)`; glass UIKit makes late: `StretchedBarLabel.onJoinedWindow` | CoreNavigation / `Transitions` | `HeroGroundGuardTests` |
| Who takes a swipe: a screen's swipe table, the one order, the content under the finger | `SwipeTable` (`SwipeDeclaring`, `SwipeContentClaiming`), `SwipeResolver`, `SwipeContent.probe` over `DragContentWalk`, [ADR 0018](decisions/0018-one-swipe-table-and-resolver.md). Adopted by the shell (`TabSwitching.tabSwitchContext`), the tab roots, the drawer's drag back and UIKit's two pops (`NativePopGate`) since #2842, and by the thread, the place page, pushed profiles and their lists, the Shop and the wallet since #2843. `-swipe-trace` logs each resolution, `-swipe-overlay` shows the screen's table | CoreNavigation, DesignSystem | `ScreenPanGuardTests` |
| A pushed screen with tabs: → is the previous tab, then back; its pager waits for the stack's back swipes; a finger on the tab strip holds them off | `SwipeAnswer.previousTab(before:titles:)`, `PagerBackSwipeOrder`, `StackSwipePause` (#2843) | CoreNavigation | |
| One back policy on a stack built inside a sheet | `UINavigationController.adoptBackPolicy(rootPlace:)` over `NativePopGestureEnabler` (#2843) | CoreNavigation / `Transitions` | |
| A screen being left takes no gesture and no touch while the one coming in is driven | `LeavingScreenLock` (a token: cancels the gestures in flight, stops scrolls, shields new touches; released on every path, with a `viewDidAppear` safety net). Taken by `InteractivePushDriver` for every swipe push (#3042); no screen freezes anything itself | CoreNavigation | |
| Reply to a comment or a message by a leftward swipe | `CommentRowView+ReplySwipe` (`attachReplySwipe`, `onReply`; claimed through `SwipeContentClaiming` and `HorizontalDragClaiming`, ahead of a screen's stages and the tabs pager; Reply in the menus and VoiceOver). Attached by `CommentCell` and `ThreadRowCell` (#3043); hosts only set `onReply` | ThreadKit | |
| A tab root joins the swipe between the tabs | Its pager's `endPullTarget = makeTabSwitchPull()`; with no pager, `installTabSwitchSurface(holding:)`; the shell finds the neighbour (#2821, #2842) | CoreNavigation | |
| A control a drag must never leave: a touch begun on it is no pan's, swipe's or long press's above it until the finger lifts — the feed's pager, a screen's dismiss and edge pans (#3035) | `claimTouchesBegunHere()` (`TouchClaimRecognizer`); the map row's own claim is `MapRowTouchPriority` | DesignSystem | |
| What a press opens under the finger, still down: the touch taken from everything else that tracks it — the scrollers, the pagers, a sheet's drag, the back swipe, a screen's pull (#3215) — for as long as it lasts | `takeHeldTouch(for:)`, beside `claimTouchesBegunHere()` | DesignSystem | |
| Part of a view faded, the rest as it is: the lines of a text under the reaction rail, a button's symbol without its count (`AppIconButton.glyphOpacity`) (#3215) | `UIView.showPart(_:opacity:)` | DesignSystem | takes the layer's mask |
| What a screen stands on: content or media, and a sheet's ground | `GroundedScreen` (`ScreenGround`), applied by `ScreenGroundRule` where the screen joins its stack or window; a sheet paints `Surface.sheet(_:)` (#2901; the default in Dark Mode) | DesignSystem | `ScreenGroundGuardTests` |
| The end of a launch: the launch screen stays until the map's first whole frame, 1 s at most, then the map's own veil and loader; a camera move under it is made at once (#3196) | `LaunchCurtain`, `MapLaunchDrawing`, `MapLaunchArrival` | MediaCore, MapsInterface, Maps | |
| Loader timing | `LoaderGate` | DesignSystem | `LoaderTimerGuardTests` |
| A short count ("1.2k") | `CountFormatter` | DesignSystem | `SharedHelperGuardTests` |
| A time shown anywhere: a site declares its ROLE (`age` "5m" then a numeric date past a week, `spokenAge`, `clock`, `day` "Today"/"Monday"/"18 December", `date`, `dateTime`, and variants), the device's region decides the order, the separators and 12/24 h; the phrases around it ("Last used…", "until…") are the contract's; the minute clock keeps shown ages and day pills alive (#3028) | `TimeText` (`TimeRole`, `TimePhrase`, `TimeContext`), `MinuteClock` (`TimeTicking`), `TimeLabel` | DesignSystem | `TimeTextGuardTests` |
| Waiting in a test for main-actor work | `settle(looks:isolation:until:)` | TestSupport | `SharedHelperGuardTests` |
| Checking a hero's hand-offs: every source and card runs the same rules on its open and its closes (#3016) | `HeroConformance.check(_:)` on a `HeroAdopterFixture`, from the adopter's own test target; [how](TESTING.md#a-new-hero-runs-the-conformance-kit) | CoreNavigation / `TransitionsTestKit` | `TargetParityGuardTests` |
| An app-wide service views use only when touched | a custom trait set on the window (`ChannelEmbedActionsTrait`), [ADR 0016](decisions/0016-app-wide-actions-through-a-trait.md) | PostGrid | |

### Views

| Concept | Component | Where | Guard |
|---|---|---|---|
| A person's face | `AvatarView` | MediaCore / `MediaUI` | `HandMadeAvatarGuardTests` |
| A mark cut into an avatar (a friend's oval, a map face's round badge): its size, place, gap and round tips; a status ring round it | `AvatarMarkCut`: a UIKit path and a signed distance (the map shader copies it) from one set of numbers (#2756); the round mark shifted outward, `roundMark`/`roundCutPath` (#3046, the map faces' ONE badge); `ringPath(…, cut: true)`, the ring that embraces the face and the mark at its gap, the face unchanged (`MarkedRingGeometry`, #2915) | DesignSystem | |
| A round badge on a face's edge, bottom right, the face cut round it with rounded tips, both coming and going by one spring: the share sheet's check, the media page's Follow (#3151) | `BadgedFaceView` over `FaceBadgeCut`; each host hands its numbers (`Geometry`) | DesignSystem | |
| A comment over a media: a small face and white outlined letters, no ground (#3151). The danmaku's bubbles, the stream and "No comments yet" | `MediaCommentView`; what differs is its table, `MediaCommentRole`. The danmaku's flights and the stream's cuts stay their own engines | Feed | |
| Letters readable over any picture or map: an outline outside them and a light shadow, drawn once into the text's picture, wider under Increase Contrast (#2339, #2813, #3151) | `OutlinedText`, the only place its numbers exist; `OutlinedLabel` for a plain label | DesignSystem | |
| A picture cut to an avatar's shape with a thin line on its edge (the media page's sound cover, #3151) | `AvatarShapeOutline` | DesignSystem | |
| When an animated avatar plays, screen by screen | one table, `AvatarMotionPolicy`; a screen declares itself once with `traitOverrides.avatarMotionScreen`, never per avatar (#2454) | MediaCore / `MediaUI` | |
| A vertical list of people, queries or hashtags: the list declares its kind once (`people` 56/72, `shortcuts` 40/56/48), which gives the rows' density, the section and its header, no hairlines, the skeleton rows and the empty state's place; each row has one trailing slot (none, ✕, ↖, the relationship button, a request's answers, a glyph, a tick, busy, disclosure) and a host never writes its accessories (#2902) | `PersonListKind` (`rowRegistration`, `skeletonRegistration`, `headerRegistration`, `section`), `PersonListCell`, `PersonRowContent`, `PersonRowTrailing`, `PersonListHeaderView` | DesignSystem | `PersonListContractGuardTests` |
| Opening a person (a tap pushes their profile) | `PersonOpening` | MediaCore / `MediaUI` | `PersonOpeningGuardTests` |
| A friend's name: the owner's two people after it, never truncated, the name giving way; faded in or out (#2603). No face wears a mark | `FriendsNameLabel`, `PersonRelationMark`; an author's name is bound by `AuthorMarkBinding` | DesignSystem; PostSurfaces | `TextPostAuthorMarkTests.noAuthorNameWithoutTheFriendsBinding` |
| The post at the head of its comments: a text page, a media post's comments sheet, a text post just published (#2704, #3174) | `TextPageCardCell`, the post lists' own card (`PostGridListRowCell`), its media left out (`GalleryPost.withoutMedia`), its words cut at half the comments' room (`TextPagePostCap`). One component, no variant: the host wires its controls (`TextPageCaptionCard`) and says where they open (`postActionsScreen`) |
| Follow beside a post card's "…", in a list and over its comments alike (Follow, "✓ Following" then the fold) | `AuthorFollowButton` (in `PostAuthorBandView`); over media, no word: a "+" on the author's face (`SnapAuthorFollowBadge` in Feed, on `BadgedFaceView`, #3151): Follow its one state, no confirmation — it goes at once —, a hermetic touch; where the line under the name speaks the relation (the author line, a list's band) a request shows no button: the line says "Requested" (`AuthorContextLine.requested`, `AuthorFollowOffer.showsButton(wording:)`, the owner 2026-12-19) and the profile withdraws it; both share `AuthorFollowOffer` (words, VoiceOver); the caption line's Requested menu is `AuthorFollowConfirmation`'s, also the lists' fold; the word per host (`AuthorFollowOffer.Wording`: "Follow" where the line under the name says "Follows you"); a host with its own Follow turns the bands' off (`PostGridPage.offersAuthorFollow`) | PostGrid | |
| The line under a person's name: who they are to the viewer ("👥 Friends", "Follows you", "Requested", "@handle"), an age after it never cut, cross-faded on change (#3035, #3036); its words whole or absent where a host gives their room (`wholeWordsWidth`, the media page, #3157); the person pill's second line too (#3041) | `AuthorContextLine` (the one mapping, beside `FollowRelation`), `AuthorContextLineView` (also inside `PersonPill`), drawn by the binding through `AuthorContextDrawing` | CoreModels; MediaCore / `MediaUI` | |
| A remote picture | `MediaSlot`, `CoverSlot`, `ImageContentView` | MediaCore / `MediaUI` | `BareImageLoadGuardTests`, `DirectPipelineReadGuardTests` |
| The device's photos in a grid, 5, 3 or 1 per row by a pinch (#3163): two grids lined up on the pinched photo and cross-faded, never tiles flying from row to row | `MediaAlbumPageView`, `MediaGridZoomStage` over `MediaGridZoomModel`, `MediaGridGeometry`; a tile is `MediaPickerTileView` | Upload | |
| A banner | `HeroBannerView` through `HeroHeaderView` | HeroPage | `HandMadeBannerGuardTests` |
| A full-width picture melting into the page, with no halo: long, and slower and slower down to its foot, placed from the type that stands on it (#3210, every hero banner: a profile's, a place's) | `PageFadeView` over `PageFade` | DesignSystem | |
| A page with a hero header | HeroPage | HeroPage | `HeroPageArithmeticGuardTests` |
| A round control at the identity row's trailing end, on the bar's margin line, the name centred on it (the own profile's ✎, #2914); over a picture the identity row follows the same line | `HeroHeaderView.setTrailingCornerAccessory(_:side:)`, `marginLine(forWidth:)` (`HeroHeaderCornerSlot`) | HeroPage | |
| A card | `Surface.dressCard` | DesignSystem | `CardContractGuardTests` |
| The Drafts list, one for every kind of draft (#3106) | `PostDraftsViewController`, through `TextPostScreenBuilding.makeDraftsScreen` | Feed | |
| A toast | `Feedback` | DesignSystem | `ToastGuardTests` |
| A window over the app's: never the key window, touches pass through beside what it draws, the status bar left to the app | `PassThroughWindow`, `PassThroughRootController` | DesignSystem | `AppWindowGuardTests` |
| A sample toast or local notification, to try one on a screen (DEBUG: the debug button, Local Push, `-toast-demo`, #3223) | `DebugDemo`, `DebugDemoPlayer` | DebugTools | `DebugToolsGuardTests` |
| A loading state | `AppLoaderView`, `AppRefreshControl`, skeleton rows | DesignSystem | `StockSpinnerGuardTests`, `LoadingTextGuardTests` |
| A button | `AppButton`, `AppIconButton` | DesignSystem | |
| A page selector over a pager: the glass strip (a bar, a toolbar, an accessory) and, on a hero page's header at rest, a row with no glass; tabs that are a glyph with the selected one's title unfolding with the pages (#2953) | `PagedTabBar`, `UnderlineTabRow`, `SelectorTab`, kept in step by `HeroPageSelector` | DesignSystem, HeroPage | |
| A glyph and a title read as a link, no insets (a profile's website): square-cornered, so the corner never cuts the glyph (#2876) | `UIButton.Configuration.inlineLink(symbol:ink:)` | DesignSystem | `InlineLinkConfigurationTests` |
| A button with no background and no insets, whose glyph or word reaches its edges: square-cornered, for the same reason (#2884) | `UIButton.Configuration.bare()` | DesignSystem | `InlineLinkConfigurationTests` |
| A glyph the app owns | `AppSymbol`, `LikesSymbol`, `SaveStar`; a search field's magnifier: `SearchFieldStyle`; Share alone in a round bubble: `ShareBubbleGlyph` (its size, #2581) | DesignSystem | `OwnedSymbolGuardTests`, `SymbolContractGuardTests` |
| A glyph ALONE in a container (a bar's bubble, a round button, a badge, a selector's cell): centred for the eye by the one table, never nudged on a screen; beside a word or at a row's end it keeps its edge (#3165) | `OpticalCentre`; a bar item: `BarItems.icon` / `BarItems.glyph`; a configured button: `UIButton.Configuration.setGlyphAlone(_:)`; Auto Layout: `UIImage.standingAlone()`; a view laid by frames: `UIImageView.centreAlone(in:)` | DesignSystem | `OpticalCentreTests`, `BarContractGuardTests` |
| An icon that plays the owner's animation when it is tapped, or when a swipe is let go on its tab (#3179): never on a page's, a cell's or the server's own change; a second tap turns an on/off icon round and starts a plain one again from zero (#3221); at rest it is today's symbol. Only where the icon stays on screen after the tap | `AppIconButton.animate(_:role:)`; another button: `AnimatedButtonIcon`; a bar item: `UIBarButtonItem.animate(_:traits:)` for a plain icon, `AnimatedBarIcon` for one that is on or off; a tab: `AnimatedTabIcon`; a glyph a view draws itself (a selector's tab, `StretchedBarLabel.animate(_:)`): `AnimatedGlyphIcon`. The drawings: `dev/symbols/animated` | DesignSystem | `AnimatedIconGuardTests` |
| A colour | `Palette` | DesignSystem | `RawHueGuardTests` |
| Filling in a form (#3185): a rounded card 48 pt high at least, a code 56, or a list's own row; the prefix, the helper, the error and the count on the typed words' line. One line, several (grows, then scrolls) or a code (monospaced, centred, filled from Messages, Paste). The error takes the helper's place, is said once by VoiceOver and leaves with the first correction; a paste over the limit is refused whole, or lets in what fits (`longPaste`). A screen declares what differs and styles nothing | `FormField` (`FormField.Configuration`); its page, never leaving the field under the keyboard: `FormScrollView`; what a screen writes over it starts on `FormField.textInset` | DesignSystem / `FormField` | `FormFieldGuardTests` |
| Writing a comment or a message: not a form | `CommentsInputBar` with its `ComposerConfiguration` (below) | ThreadKit | `FormFieldGuardTests` |
| Searching: not a form, Apple's field with the owner's magnifier | `UISearchController`, `UISearchTextField`, `SearchFieldStyle` | DesignSystem | |
| An input's placeholder: its ink by the ground it stands on, a page (the secondary grey) or media (the label's ink at 70 %); a search bar keeps the system's (#3136) | `PlaceholderInk.color(on:)`; a text field: `setPlaceholder(_:on:)` | DesignSystem | `PlaceholderInkGuardTests` |
| A font | the scaled type scale | DesignSystem | `ScaledFontGuardTests` |
| A haptic | the haptic roles | DesignSystem | `HapticsGuardTests` |
| A stake's receipt (the "+N", the "−N", the refusal's shake) | `StakeReceipt` | DesignSystem | `SharedHelperGuardTests` |
| Staking likes with an undo toast (the gate, the wallet's verdict, the burst, its toast, the undo, the commit); while the economy is paused, the default (#3094, #3095), the same session likes for free: the composition root hands every surface `ClassicLikeStore` in the wallet's place; one like per viewer (#3084; with `-economy`, only under `-reaction-toggle`): a tap gives it, a second takes it back, inside the undo window (the burst's undo) or after it (the committed like queued for the server's take-back, behind its stake, in the like outbox; none on the fleet yet, backend#1012, where it stays) | `StakeSession`, through `StakeControl` and `StakeTotalShowing`, [ADR 0017](decisions/0017-one-stake-session.md); the economy's one switch `Economy.isOn` (LaunchArguments), read by `AppContainer+Likes`; the one-per-viewer rule's one read `ReactionToggle`; the free likes `ClassicLikeStore` (their mock server in `App/Composition/MockBackend`, none on the fleet yet, backend#1013, where a tap says likes aren't available yet); the take-back `WalletStaking.takeBackStake`, `LikeOutbox.recordTakeBack`, sent by `LikeOutboxSender` through `LikeTakingBack` (Feed; the mock's in `App/Composition/MockBackend`) | PostGrid; CoreStorage; Feed | `SharedHelperGuardTests` |
| A post's reactions on a long press of ♥ (#3077, epic #3075): Telegram's rail right over the ♥'s row, the post left as it is (#3215: nothing of it moves, blurs or dims; only a caption or the lines of a text right under the rail fade); a tap reacts and closes, a tap outside only closes. The rail is the screen's width, one row that scrolls sideways: ❤️ (the page's like: its count, the viewer's like as its tint, the ♥'s own tap, `ReactionRailItem.isLike`), every emote counted at least once, most counted first, then the fillers. A drag the way the arrow points, or its tap, grows the rail into the library in step with the finger: the emote keyboard's own panel, the rail's row its first row, up where it fits over the row, else down over the comments, its foot pushing the ♥ and its count down in a capsule on the card's trailing edge (`ReactionCarriedView`, a double of the row's own button, `PostGridListRowCell.makeLikeTwin`, set with it and shown in its place); the arrow, one glass bubble, rides the library's corner and folds over on the way, and folds it back; a drag the other way goes through the rail to the post. Closed from the library, it folds back and leaves in one movement (`foldAway`). While it is up nothing else of the page answers a finger, and it never outlives its page (`ReactionPageWatch`). Every movement on one spring at the sheet pace (`ReactionPace`: 0.2 s open, 0.16 s closed) | `ReactionRailOverlay` (`+Drag`, `+Panel`), told where it opens by its `Source`; where everything stands, one pure rule: `RailPlacement`; the one share and its spring `ReactionPace`, `ReactionPresence`, `ReactionMotion`; the drag's line `ReactionDrag`; the growth `ReactionPanelGrowth`; `ReactionRailView` (`ReactionRailLayout`, `ReactionRailUnfurl`), the arrow `ReactionArrowView`, the card `ReactionPanelCard`; its data behind `PostReactionSource` (Feed; `SimulatedPostReactions` until a reactions backend). One per viewer under `-reaction-toggle` (#3084): a tap on the viewer's own emote takes it back, a reaction posts no comment (`ReactionRailOverlay.togglesReactions`, `PostReactionSource.toggleReaction`) | EmoteKit; Feed | |
| The emote panel outside a keyboard (no field: no delete key, no `:query`): the keyboard's own sections, tiles and section bar, cut as a host says, with a first section of the host's; its section icons at their own size in a row that scrolls (`EmoteSectionStrip`, #3215) | `EmotePickerView(engine:embedding:)`, `EmotePanelEmbedding` (#3078) | EmoteKit | |
| The author's own limited, age-restricted or removed post (#3112): the words (`PostStanding`), the label that opens the decision, a tile's mark. Written for the viewer's own posts only (`OwnPostStandings`), since the server tells every reader | `PostStandingLabel`, `PostStandingShowing`, `PostStandingOpening` | PostGrid, EntityStore | `PostStandingLeakTests` |
| A comment or message input — one look on every host (#2913), a bubble, the field, a bubble (#3160): the avatar where comments are written or "+" and its menu in a conversation, the glass field with its emote button inside, then the microphone (hold it, or tap it to record hands-free) that is the send from the first character and of a locked take, one bar item that UIKit morphs (`TrailingBubbleBar`); the avatar or "+" into the bin and the field's words into a take change the same way (`ContentMorphBar`), except where the field itself moves; WHILE WRITING, one glass block of two lines on every host (#3160): the words over the avatar or the attachments one by one (up to three, "+" beyond), the emotes, the microphone or the send, all of it the field's own content, folded to one line by a voice take; a quick comment over a post, with its accessory row (the reaction rail, there while you write too), which IS the bar's field risen on the keys (#3170): one field, fixed to the keyboard guide, where a take held from the bar is recorded too, in its place | `CommentsInputBar`, `CommentsInputBar+Block`, `ComposerBlockEnd`; over a post `QuickComposer`; the field it rises from is a `LentField` (`BarItems.field`) | ThreadKit; DesignSystem | |
| A bar's bottom edge over a list (a composer over a conversation, a text page, the comments sheet): UIKit's soft scroll edge, the bar its pocket, never a hand-built frost band (#2743) | `SoftBottomEdge`; a screen's foot with no bar: `BottomEdgeBlurView` | DesignSystem | |
| How far up the blur at a screen's foot reaches: the status band's height by default, or behind a view of the screen plus a margin, tracking it (the map's people row, #2947); the stack applies it alongside the push and the pop | `BottomEdgeDeclaring` (`ScreenBottomEdge`), applied by `ChevronBackNavigationController` through `BottomEdgeBlurView.follow(_:alongside:)` | DesignSystem | `BottomEdgeGuardTests` |
| Recording a voice take in a composer, and the microphone's Settings alert | `VoiceComposer`, `offersMicrophoneSettings(from:message:)` | ThreadKit | |
| A conversation's runs (#3029): one face and one `Name · hour` per run of one person's messages, the others tight under it at the text's edge; a post's comments are never grouped | `ThreadRunPosition`, applied by `ThreadRowCell.setRun`; worked out from the message list, never from cells (`ConversationRuns`, Chat) | ThreadKit | |

