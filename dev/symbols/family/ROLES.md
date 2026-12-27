# Outline or fill, by role: the inventory (#2777)

The rule is in `SymbolRole` (DesignSystem, `AppSymbol+Role.swift`). A glyph's role comes from where it is drawn, not from the symbol:

| Role | At rest | When on |
|---|---|---|
| **control** (chrome, plain ground) | outline | fill |
| **mark** (a label, a badge, a status, a toast, an empty page's picture) | fill | — |
| **overMedia** (a picture or a video under it) | fill | fill, the state in colour |
| **primary** (the screen's main action, prominent) | fill | — |

**How to read this:** every site that drew a family glyph on 2026-12-07, file and line as they stood on `develop` `99850fb31`, with its role. The last column is before → after. "=" means unchanged. Menus (`UIMenu`, context menus) are controls at rest: they hand the outline, and every one does. Debug screens are listed last and are not held to the rule.

**The owner's exception (2026-12-13, #2894)**, written in the rule itself (`SymbolRole`):
- ~~**The emote is always filled**~~: **ended on 2026-12-19 (#3034, the owner).** The emote follows role 1 again: every emote or sticker button and tab draws `core.emote`, the outline, at rest (the comment and message bars, over media too, the emote keyboard's toggle, the picker's smileys tab, the media editor's Stickers category and its "Add sticker"). No site passes `isOn`; the toggle shows the keyboard glyph while the panel is up. `AppSymbol.alwaysFilled` is gone with it.
- **The inbox's ✎ compose is the outline** (against role 4, a primary button's fill): `MessagesInboxViewController.composeSymbol` is `core.compose`. Every other compose keeps its role (the channel's Share pill stays filled).
- **The guest's Sign in door is the outline** (the owner, 2026-12-18, #3013, against role 4 and reversing #2894's fill for this button): `CreateBarItem.signInSymbol` is `core.login`, asked of the role API as the control's shape at rest. Every other primary keeps its fill.
- **The map's location button is always the outline** (the owner, 2026-12-27, #2958): `MapLocateBarItem` draws `core.location` whether location is allowed or not. A tap flies the map; it turns nothing on.

**Kept as they are, against the letter of the rule:**
- **Chevrons stay outlines everywhere.** They are arrows, and their fills read heavy. This covers the pull-to-go-back pill, the lock capsule's hint, the column's way back, the comments preview's tab and the disclosures. The table rows' arrows stay the system's.
- **A read-only like count stays an outline:** a card's like readout, and the like count under a caption. It shows a control's state, and a filled heart there would read as "liked".
- **The voice composer's paused take** keeps the filled mic on its disc: it is the composer's main control.
- **The capture screen's timer** stayed an outline beside the system's outline glyphs of its strip, until #2957: the strip is the owner's now, every glyph filled over the camera's picture, the timer with them.
- **The selector tabs** (the emote picker, the media editor's tools) show their selection by tint or capsule, as their system siblings do.
- **Two status glyphs keep an on/off face** (#2958): the wallet's streak flame and Two-Step Sign-In's shield are marks, but read their state as a control's: the outline off, the fill on. The wallet history's avatar frame takes the dashed ring's fill (its inset disc, the system's `circle.dashed.inset.filled`) beside the other rows' outlines, so it is not read as Other.

## Full-screen post (the media page's column is over the video; the black bar under it is chrome)
| Site | Glyph | Role | Before → after |
|---|---|---|---|
| SnapShortcutRailView.swift:903 → SnapActionColumn.likeConfiguration (ThreadKit:231) | ♥ like pill | overMedia | outline at rest → **fill in the ink at rest**, pink fill when staked (`LikesSymbol.likeImage(overMedia:)`) |
| SnapColumnSaveButton.swift:51 | ☆ save | overMedia | outline at rest → **fill at rest**, gold when saved (`SaveStar.image(overMedia:)`) |
| SnapSoundBubble.swift:199 (ShareBubbleGlyph) | ↗ share bubble | overMedia | outline → **fill** (`glyphRole = .overMedia`, set by `SnapChromeActionColumn` on a media page) |
| SnapCommentPlaceholderView.swift:35 | 💬 "Add a comment…" | overMedia | outline → **fill** |
| MediaCommentView.swift (`.glyph`, "No comments yet") | 💬 comments prompt | mark | outline → **fill**, on the initials' plate since #3151 |
| SnapAuthorFollowBadge.swift | ＋ Follow on the author's face | control | = (#3151) |
| SnapShortcutRailView.swift:879 | chevron down (♥ pill's way back) | overMedia | = (chevrons stay outlines) |
| SnapCommentsPreview.swift:174 | chevron left/right | overMedia | = (chevrons) |
| SnapCommentsPreview.swift:113, SnapBrowseStripView.swift:83 | ▶ | overMedia | = (fill only) |
| SoundSheetHeaderView.swift:57, :321 | ▶ / ❚❚ on the cover | overMedia | = (fill only) |
| SnapToolbarComposer.swift:221, SnapFooterToolbar.swift:73 | ☆ on the black bar | control | = outline, gold fill when saved |
| SnapFeedViewController.swift:766 | back chevron | control | = |
| SnapPostActions.swift:169 | unfollow chip | control | = |
| ThreadKit SnapSoundBubble.swift:233 | way back chevrons | control | = |

## Feed, cards, grids (PostGrid, PostSurfaces)
| Site | Glyph | Role | Before → after |
|---|---|---|---|
| PostGridCells.swift:530, PostGridListRowCell+Actions.swift:178 | card like chip | control | = outline, pink fill when staked |
| PostLikeReadoutView.swift:61, :117 | like readout | mark (read-only) | = (kept: it shows a control's state) |
| PostGridListRowCell+Hero.swift:290 | ActionSymbol tokens | control | = |
| PostCardMenu.swift:124–132 | copy, link, select text, edit, bin, clear history, unfollow | menu | = outline |
| PausedClipMarkView.swift:34, PostHistoryRowCell.swift:881 | ▶ | overMedia | = |
| PostHistoryRowCell.swift:894 | voice mark on a thumbnail | overMedia | = fill (`micFill` → `mic.image(role: .overMedia)`) |
| PostEmbedView.swift:456 | channel badge on the embed's photo | overMedia | = fill (→ role API) |
| PostEmbedView.swift:480 | channel glyph by the title | mark | = fill (→ role API) |
| PostEmbeds.swift:105 | deleted channel | mark | outline → **fill** |
| PostEmbeds.swift:106, :113 | private channel lock, channel megaphone | mark | = fill (→ role API) |
| PostEmbeds.swift:107 (`unavailableSymbol(.blocked)`) | blocked channel card | mark | `nosign` → **core.empty.fill** (#2894, the owner's choice 2026-12-13) |
| DiscoverViewAllFooterView.swift:105, ShelfViewAllCell.swift:27 | chevron | control | = |
| PostGridPageView.swift:3374 | empty grid's picture | mark | outline → **fill** |
| PostMenuRows.swift:77 | "Text copied" toast | mark | outline → **fill** (toasts) |
| PushedScreenHeader.swift:70 | Search | control | = |

## Text page and comments (Feed, ThreadKit)
| Site | Glyph | Role | Before → after |
|---|---|---|---|
| CommentStream.swift:1279, :1280 | copy, select text | menu | = |
| CommentStream.swift:1481, :1490 | chevrons | control | = |
| PostDetailViewController+StreamValues.swift:75 | draft's empty page | mark | outline → **fill** |
| PostDetailViewController.swift:725, SnapUnavailableBlock.swift:56, SnapFeedViewController+EmptyStatus.swift:10, SnapFeedViewController.swift:2481 (toast) | "This post isn't available" | mark | `eye.slash` → **core.empty.fill** (#2894, the owner's choice 2026-12-13) |
| SnapMediaCardView.swift:603 | "Couldn't load this photo" | mark | `photo` → **core.empty.fill** (#2894); the conversation's full-screen viewer keeps its `exclamationmark.triangle` (an error, not an empty frame) |
| CommentsInputBar.swift:1403 | the audience's Public | control | `globe` → **core.globe** (#2894) |
| TextPostComposerViewController.swift:447 | the audience menu's Public | menu | `globe` → **core.globe** (#2894) |
| PostDetailViewController.swift:1085 | "Copied" toast | mark | = fill (→ role API) |
| PostDetailVoiceComments.swift:55, TextPostComposerViewController.swift:181 | voice hint toast | mark | outline → **fill** (toasts) |
| PostDetailWayBackBubble.swift:57 | chevrons | control | = |
| TextPostComposerViewController.swift:904 | ☆ in the bar | control | = |
| CommentRowView.swift:402 | like count under a caption | mark (read-only) | = (kept) |
| CommentRowView.swift:1270, :1273 | replies chevrons | control | = |
| LikesHeartView.swift:91 | comment row's like | control | = outline ↔ fill (→ role API) |
| CommentsInputBar.swift:403 | hold-to-record bin / mic on its disc | primary | = fill (→ role API) |
| CommentsInputBar.swift:1178 | delete take | control | = |
| CommentsInputBar.swift:1263 | Send | primary | = fill (→ role API) |
| CommentsInputBar.swift:1264 | emote | control | outline → **fill** (the owner's exception, #2894) → **outline** (#3034) |
| CommentsInputBar.swift:2871 | rail pin | control | = outline ↔ fill (→ role API) |
| CommentsInputBar.swift:2874 | rail way back | control | = |
| QuickComposer+Accessory.swift (`viewCommentsSymbol`) | the quick composer's View comments, with its count | control | words → **`core.comment.open` outline** (the owner's `commentaire-ouvrir`, #3008): a control that opens a sheet, outline at rest |

## Messages (Chat, ThreadKit)
| Site | Glyph | Role | Before → after |
|---|---|---|---|
| MessagesInboxViewController.swift:79 | ✎ compose, prominent | primary | outline → **fill** (#2777) → **outline** (the owner's exception, #2894) |
| ChannelCreationViewController.swift:45 | Share channel pill, prominent | primary | outline → **fill** (the menu row keeps the outline) |
| ConversationThreadViewController.swift:92, :106 | pin in the bar | control | = outline ↔ fill (→ role API) |
| ConversationThreadViewController.swift:119 | return to latest | control | = |
| ConversationThreadViewController.swift:885 | gallery in the composer | control | = |
| ConversationThreadViewController.swift:949 | mute bell | control | = |
| ConversationThreadViewController.swift:996, :1021, :1029 | toasts (copied, muted) | mark | = fill (→ role API) |
| ConversationThreadViewController.swift:1812–1822 | copy, select text, bin | menu | = |
| ConversationThreadViewController.swift:2201 | empty conversation | mark | outline → **fill** |
| ConversationThreadViewController.swift:2667 | voice hint toast | mark | outline → **fill** (toasts) |
| ConversationThreadViewController+SharedPost.swift:42 | Copy Link | menu | = |
| ConversationThreadViewController+SharedPost.swift:61 | "Link copied" toast | mark | outline → **fill** (toasts) |
| ConversationListViewController.swift:158, :175 | mute toasts | mark | = fill (→ role API) |
| ConversationListViewController.swift:447 | no conversations yet | mark | outline → **fill** |
| ConversationListViewController.swift:547, :566 | unpin / pin, bin | menu | = |
| ConversationRowView.swift:42, :43, :48 | muted, pinned, channel badges | mark | = fill (→ role API) |
| NewMessageViewController.swift:188 | New channel row's face | mark | = fill (→ role API) |
| NewMessageViewController.swift:283, :295 | search prompts | mark | outline → **fill** |
| GroupMemberPickerViewController.swift:179 | no results | mark | outline → **fill** |
| GroupInfoViewController.swift:98 | visibility | menu | = |
| GroupInfoViewController.swift:98, ChannelInfoViewController.swift:99 | visibility's Public | menu | `globe` → **core.globe** (#2894); a private channel keeps `hand.raised` |
| GroupInfoViewController.swift:118, ChannelInfoViewController.swift:115, ConversationListViewController.swift:560 | Leave Group, Leave Channel | menu | `rectangle.portrait.and.arrow.right` → **core.logout** (#2894, the owner's choice 2026-12-13) |
| ThreadSharedPostView.swift:629 | blocked channel card in a conversation | mark | `nosign` → **core.empty.fill** (#2894) |
| InboxSearchResultsViewController.swift:178 | recent search row | control | = |
| InboxSearchResultsViewController.swift:243, :263 | search prompts | mark | outline → **fill** |
| HiddenRequestsRowView.swift:48, ChannelLinkRowView.swift:35 | chevron | control | = |
| ChannelInfoViewModel.swift:230 | channel's megaphone by its title | mark | = fill (→ role API) |
| ChannelInfoViewModel.swift:266 | Invite People row | control | = |
| MessageRequestsViewController.swift:490, SuggestionsViewController.swift:298, :303 | menus | menu | = |
| MessagesTabCoordinator.swift:60 | guest's Messages page | mark | outline → **fill** |
| ThreadMediaView.swift:59, ThreadSharedPostView.swift:392 | ▶ | overMedia | = |
| ThreadSharedPostView.swift:380 | friends mark on the cover's chip | overMedia | = fill (→ role API) |
| ThreadSharedPostView.swift:458 | mic beside a voice's length | mark | outline → **fill** |
| VoiceComposerViews.swift:59, :75, :77, :241 | ▶ / ❚❚ | control | = (fill only) |
| VoiceComposerViews.swift:60 | Send voice | primary | = fill (→ role API) |
| VoiceComposerViews.swift:231 | paused take's mic | primary | = fill (kept, → role API) |
| VoiceComposerViews.swift:432, :468 | the lock capsule's padlock | mark | = fill (→ role API) |
| VoiceComposerViews.swift:433 | lock capsule hint | mark | = (chevrons) |

## Profile
| Site | Glyph | Role | Before → after |
|---|---|---|---|
| ProfileTab.swift:140, :146, :148, :157 | empty tabs (media, saved, reactions, channels) | mark | outline → **fill** |
| ProfileTab.swift:154 | empty History | mark | `clock.arrow.circlepath` → **core.activity.fill** (#2894) |
| ProfileGalleryPagerView.swift:227 | restricted page | mark | outline → **fill** |
| ProfileRelationshipListViewController.swift:269 | restricted list | mark | outline → **fill** |
| ProfileRelationshipsViewModel.swift:456, ProfileRelationActions.swift:279 | toasts | mark | outline → **fill** (toasts) |
| ProfileGalleryFeed.swift:147 | "Post deleted" toast | mark | = fill (→ role API) |
| EditProfileViewController.swift:154 | privacy row | control | = |
| EditProfileViewController.swift:175 | locked banner's lock | mark | = fill (→ role API) |
| ProfileChannelCell.swift:28 | create a channel | control | = |
| ProfileChannelCell.swift:29, :149 | private lock, channel megaphone | mark | = fill (→ role API) |
| ProfileMenuBuilder.swift:67–95 | unfollow, link, QR, clear history | menu | = |
| ProfileNavigationBarComposer.swift:139, :168 | ✎ (kept quiet by the owner), ⚙ | control | = |
| ProfileRelationToolbar.swift:199, :238 | Message, QR | control | = |
| VideoBannerPickerViewController.swift:183 | ▶ on a cover | overMedia | = |
| ProfileTabCoordinator.swift:66 | guest's settings tab | tab bar | = (exception) |

## Maps and places
| Site | Glyph | Role | Before → after |
|---|---|---|---|
| MapEdgeZoomRulerView.swift:335 (MapEdgeZoomScale.swift:36–41) | world, country, city, street on the ruler's label | mark | outline → **fill** |
| MapFacesPicture.swift:212, :231 | ▶, lock on a face | overMedia | = fill (→ role API) |
| PinCardView.swift:358 | lock over the veiled picture | overMedia | = fill (→ role API) |
| MapMarkerDecorations.swift:68 | lock badge | mark | = fill (→ role API) |
| MapRowCell.swift:309 | friends dome | mark | = fill (→ role API) |
| PinTextFaceView.swift:77, :80 | voice, channel badges | mark | = fill (→ role API) |
| ShopStorefrontViewController.swift:941 | chevron | control | = |
| HomeTabCoordinator.swift:50 | Search | control | = |
| PlaceProfileViewController.swift:153 | QR bubble | control | = |

## Create and upload
| Site | Glyph | Role | Before → after |
|---|---|---|---|
| CaptureViewController.swift:597 | library button over the camera | overMedia | outline → **fill** |
| MediaOverlayTrashView.swift:19 | drop bin over the picture | overMedia | outline → **fill** |
| CaptureShutterView.swift:329, :359 | record lock over the preview | overMedia | = fill (→ role API) |
| CaptureControls.swift:237 | camera denied | mark | = fill (→ role API) |
| CaptureOptions.swift:150 | timer | overMedia | = (kept, see above) → **fill** (#2957, with the strip) |
| LoginFlowCoordinator.swift:646 | "Create Account" page's picture | mark | `person.crop.circle.badge.plus` → **core.signup.fill** (#2894) |
| MediaAlbumPageView.swift:244, MediaDraftsViewController.swift:28, MediaPickerViewController.swift:633, PendingScreenViewController.swift:33 | empty pages | mark | outline → **fill** |
| MediaPickerViewController.swift:619 | no access | mark | = fill (→ role API) |
| MediaPlaybackFlashView.swift:82, MediaTimelineTrackView+Collapsed.swift:221 | ▶ / ❚❚ | overMedia / control | = |
| MediaEditorOverlayMode.swift:59, MediaEditorViewController.swift:128 | Add sticker, the Stickers category | control | outline → **fill** (the emote, #2894) → **outline** (#3034) |
| MediaEditorOverlayMode.swift:53, MediaTransitionCatalog.swift:21, :76, MediaSoundtrackToolsView.swift:43 | tools | control | = |
| MediaEffectsToolsView.swift:46 | brightness | control | `sun.max` → **core.display** (#2894); the dip to white keeps `sun.max.fill` (a transition, not the display) |
| MediaAccessNoticeView.swift:147, :150, MediaOverlayToolsView.swift:127 | menus | menu | = |
| CreateBarItem.swift:77 (`signInSymbol`) | guest's Sign in, prominent | primary | outline → **fill**: the owner's door in fill, role 4 (the owner's choice, 2026-12-13, #2894) → **outline** (the owner's exception, 2026-12-18, #3013) |
| CreateBarItem.swift:103, CreateDestination.swift:37–40 | Create and its menu | control / menu | = |
| SoundPillView.swift:68 | sound pill's plus | control | = |

## Notifications
| Site | Glyph | Role | Before → after |
|---|---|---|---|
| NotificationsBell.swift:92, :101 | the bar's bell, badged when unread | control | = |
| NotificationCell.swift:355, :356, :362 | kind glyph on a disc | mark | = fill (→ role API) |
| NotificationCell.swift:359 | supervision started | mark | `figure.2.and.child.holdinghands` → **core.family.fill** (#2894) |
| NotificationsViewController.swift:366 | empty state | mark | outline → **fill** |
| NotificationsViewController+Mute.swift:121 | mute timer menu button | control | = |
| NotificationsViewController+Mute.swift:173, +Select.swift:134, :159 | toasts | mark | = fill (→ role API) |
| NotificationShowMoreCell.swift:9 | chevron | control | = |
| MuteMenu.swift:57, :61 | mute / unmute | menu | = |

## Search and share
| Site | Glyph | Role | Before → after |
|---|---|---|---|
| SearchPeoplePage.swift:307, SearchViewController.swift:900, :972 | empty and no-results pictures | mark | outline → **fill** |
| ExploreDisplayModel.swift:157, SearchMapAction.swift:45, SeeMoreCell.swift:34 | row glyphs | control | = |
| ShareSheetViewController.swift:537 | Share, prominent | primary | outline → **fill** |
| ShareSheetViewController.swift:539, ShareTargetsView.swift:187 | Copy Link chip, search disc | control | = |
| PostSharing.swift:65, ShareSheetViewController+Actions.swift:50 | toasts | mark | outline → **fill** (toasts) |

## Settings
| Site | Glyph | Role | Before → after |
|---|---|---|---|
| SettingsCatalog (every root row), SettingsViewController (Save Battery), SecuritySettings (Security Checkup), PrivacySection (Activity and Discovery), AppPreferences (App Language), StorageSettings (In Use), SettingsLinks (Help Center, Legal Notice) | the owner's Settings glyphs (#2894) | control | system → **the owner's outline** (the Emojis row keeps the emote's outline) |
| AccountStatusViewController.swift:91 | "No restrictions" status | mark | `checkmark.shield` → **core.shield.check.fill** (#2894) |
| SecuritySettingsViewController (Two-Step Sign-In row), SecurityCheckupViewController (two-factor item) | two-step sign-in | control | `lock.shield` → **core.shield.check** (#2894, the owner's choice 2026-12-13) |
| SecuritySettingsViewController (Passkeys row), PasskeysViewController (a passkey's row), MethodSelectionViewController (sign in with a passkey) | passkey | control | `person.badge.key` → **core.key** (#2894); a staff passkey keeps `person.badge.shield.checkmark` |
| SecuritySettingsViewController (a session's Log Out swipe, Log Out of All Devices) | log out | control | none → **core.logout** (#2894): the swipe's glyph on its red, the row's in the row's red; the Settings page's Log Out row stays words only, as Switch Profile beside it (iOS) |
| SettingsLinksViewController (Privacy Policy, Terms of Service) | links | control | `hand.raised` → **core.lock**, `doc.text` → **core.legal** (#2894) |
| AppearancePickerView (AppearancePreference) | System, Light, Dark | mark | `circle.lefthalf.filled` = (System: both modes; a second sun beside Light's read as the same choice), `sun.max.fill` → **core.display.fill** (Light, as Dark's `moon.fill`), `moon.fill` = (#2894) |
| Every settings row's icon (ActivityDiscovery :145 :148, AppPreferences :328, DataTransparency :132–134, FamilyAndTeens :197 :199, NotificationSettings :280–296 :520 :525, PrivacySection :191 :227 :268 :269, SecurityCheckup :96, SecuritySettings :421, SettingsCatalog :92 :97 :99, Storage :105, YourActivity :193) | row icons | control | = |
| TwoStepViewController.swift:774, :974 | copy buttons | control | = |
| TwoStepViewController.swift:868, :1009 | "Copied" toasts | mark | = fill (→ role API) |
| ActivityDiscoveryViewController.swift:336, SupervisionInviteViewController.swift:236 | toasts | mark | outline → **fill** (toasts) |
| PasteButton.swift:12 | Paste | control | = |
| AuthFormBar.swift:18 | the sign-in form's `?` | control | `questionmark` → **core.help** (#2894) |
| WalletSheetViewController.swift:548 | the wallet sheet's `?` | control | `questionmark` → **core.help** (#2894) |
| AppLock.swift:143 | the lock screen's lock | mark | = fill (→ role API) |

## Shared components
| Site | Glyph | Role | Before → after |
|---|---|---|---|
| ToastView.swift:1364, :1636 (`markGlyph`) | every toast's glyph | mark | the caller's half → **fill** |
| FriendsNameLabel.swift:265 | friends after a name | mark | = fill (→ role API) |
| PullToGoBackIndicator.swift:67 | chevrons | mark | = (chevrons) |
| SectionTitleView.swift:263, BackIndicatorStyle.swift:37, SearchFieldStyle.swift:20 | chevron, back, search field | control | = |
| AppIconButton.swift:420 | compares the liked heart's name | — | = (exception) |
| HeroHeaderView.swift:225, :1782 | name chevron, website link | control | = |
| VoiceMarkView.swift:39 | voice mark | mark | = fill (→ role API) |
| VoiceView.swift:680, :1119, :1120 | ▶ / ❚❚ | control | = (fill only) |
| EmoteComposing.swift:36, EmoteKeyboard.swift:180 | smileys tab, toggle | control | outline → **fill** (the emote, #2894) → **outline** (#3034) |
| EmotePickerView.swift:130 | search | control | = |
| TabGlyph.swift, the tab bar | tabs | tab bar | = (exception) |

## Debug (not held to the rule)
AppButtonCatalogViewController, AppButtonGalleryViewController, DebugDashboardTools, LensLab, TopFadeLab, DebugInterfaceTools, MainTabCoordinator+QA: unchanged.
