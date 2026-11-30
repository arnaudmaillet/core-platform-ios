/// The round flag an empty country wears on the map: whether it wears one,
/// locked or open, and its rank.
struct CountryFlagChoice: Equatable, Sendable {
    /// Not unlocked by the account: darkened, a lock in its corner, and a tap
    /// offers it.
    let isLocked: Bool
    /// The country's place among the world's (1 = the busiest): what decides
    /// which of two colliding discs the map keeps.
    let rank: Int
}

/// Which countries wear the empty country's disc, and how: one rule for every
/// engine (`CountryLayer` on MapKit, `MapboxCountryFlags` on Mapbox, #2613).
struct CountryFlagRules {
    /// Every country's place by population, for the rank where there is no
    /// standing (the fleet, or a country the backend has not ranked).
    let populationRanks: [String: Int]
    /// The rank of a country neither ranked nor known: after every other.
    let lastRank: Int

    init(countries: [CountryAtlas.Country]) {
        populationRanks = Dictionary(
            uniqueKeysWithValues: countries
                .sorted { $0.population > $1.population }
                .enumerated()
                .map { ($1.code, $0 + 1) }
        )
        lastRank = countries.count
    }

    /// The disc `country` wears, or nil when a post marker stands for it
    /// (`countriesWithMarkers`), or when it HAS posts at all
    /// (`CountryAccess.hasPosts`).
    ///
    /// ⚠️ The disc says "nothing posted here", so it answers to the country's
    /// posts, not to the map's current query: the world framing's query does
    /// not bring every country's posts, and Brazil — posts and all — wore the
    /// empty disc there. A country with posts and no marker in view shows
    /// nothing until a marker stands for it.
    @MainActor
    func flag(
        for country: CountryAtlas.Country, access: (any CountryAccess)?, countriesWithMarkers: Set<String>
    ) -> CountryFlagChoice? {
        guard !countriesWithMarkers.contains(country.code) else { return nil }
        if let access, access.hasPosts(in: country.code) { return nil }
        let isLocked = access.map { !$0.isUnlocked(country.code) } ?? false
        let rank = access?.standing(of: country.code)?.rank ?? populationRanks[country.code] ?? lastRank
        return CountryFlagChoice(isLocked: isLocked, rank: rank)
    }
}
