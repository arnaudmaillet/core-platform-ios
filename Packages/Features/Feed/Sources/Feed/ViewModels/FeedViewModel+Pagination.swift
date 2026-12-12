import PostSurfaces

extension FeedViewModel {
    /// What a render carries to the screen.
    public nonisolated struct RenderState: Sendable {
        public let phase: Phase
        public let items: [FeedItemDisplayModel]
        /// True while the backend reported a cold feed (cache warming); the UI
        /// shows a transient banner and the next refresh clears it.
        public let isColdRefreshing: Bool
        /// Where the next page stands as this render went out (#2855): what
        /// the full-screen feed's hold reads when a page lands or fails.
        public let pagination: Pagination
    }

    /// Where the feed's next page stands (#2855, design doc § 5): what the
    /// full-screen feed's hold past its last loaded post decides from
    /// (`SnapPaginationHold`).
    public nonisolated enum Pagination: Equatable, Sendable {
        /// More can be asked; nothing is on its way.
        case idle
        /// The next page (or the first) is on its way.
        case loading
        /// The last page asked failed: offered again, inline, never a toast.
        case failed
        /// The source has nothing after the last post loaded.
        case exhausted
    }
}
