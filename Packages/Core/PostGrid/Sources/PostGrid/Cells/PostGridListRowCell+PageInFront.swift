extension PostGridListRowCell {
    /// The page of a collection the viewer has in front of them; the first,
    /// for a card with one piece of media.
    public var pageInFront: Int { showsCarousel ? carousel?.currentPage ?? 0 : 0 }
}
