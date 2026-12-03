#if DEBUG
import Foundation

/// Counts what a region change actually DOES to the annotation set.
///
/// The pan/zoom cost survived every elimination: it is not the animation (the
/// still arm measures marginally worse), and it is not the clustering
/// arithmetic (rebuilding at `-O` moved nothing, though the same loop is 160x
/// faster in isolation). What is left is the engine's own region work — which
/// nothing here can reach — and population churn, which nothing here could
/// MEASURE. That is what this closes.
///
/// The split that matters is `bound` vs `skipped`. A `configure` call that hits
/// its idempotence guard costs nothing, so counting configure calls would say
/// "hundreds of rebinds per settle" about a path that mostly returns on its
/// first line — the same lie `sheets=N` told when it counted assignment instead
/// of motion.
@MainActor
enum MapChurnCounters {
    /// `reconcileMarkers()` entries.
    static var reconciles = 0
    /// Markers handed to `addMarkers`.
    static var added = 0
    /// Markers that left `displayed` and were handed to `removeMarkers`.
    static var departed = 0
    /// `configure` calls that passed the idempotence guard and did real work.
    static var bound = 0
    /// `configure` calls that returned at the guard — free.
    static var skipped = 0

    /// Reconciles by CALL SITE. Which trigger fired decides what can be
    /// collapsed: two reconciles per region change are only redundant if they
    /// are the SAME trigger twice, and "the settle re-laid out for a new zoom"
    /// plus "the query returned new pins" are two different jobs that merely
    /// happen close together.
    static var fromSettle = 0
    static var fromDiff = 0
    static var fromFlush = 0
    /// Settle reconciles the pure-pan throttle deferred.
    static var settleThrottled = 0
    /// Reconciles whose pin set was unchanged since the previous one — the only
    /// ones a coalescer could actually drop for free.
    static var withUnchangedPins = 0

    /// Total main-thread microseconds spent inside `reconcileMarkers()`.
    ///
    /// The count of reconciles says how often the main thread is interrupted;
    /// only the DURATION says whether that interruption is a dropped frame. A
    /// reconcile is synchronous on the main thread, so every millisecond here
    /// is a millisecond CoreAnimation is not committing.
    static var reconcileMicros = 0
    /// The single worst reconcile in the interval, in microseconds.
    static var reconcileWorstMicros = 0

    static func recordReconcile(micros: Int) {
        reconcileMicros += micros
        reconcileWorstMicros = max(reconcileWorstMicros, micros)
    }

    /// Deltas since the previous read, then rearms. The HUD samples ~1/s, so a
    /// reading is "per second", and the sweep fires a region change every 1.4s.
    static func drain() -> Reading {
        defer {
            reconciles = 0; added = 0; departed = 0; bound = 0; skipped = 0
            reconcileMicros = 0; reconcileWorstMicros = 0
            fromSettle = 0; fromDiff = 0; fromFlush = 0; withUnchangedPins = 0; settleThrottled = 0
        }
        return Reading(reconciles: reconciles, added: added, departed: departed, bound: bound, skipped: skipped)
    }

    /// One `drain()`: the counts since the previous read.
    struct Reading {
        let reconciles: Int
        let added: Int
        let departed: Int
        let bound: Int
        let skipped: Int
    }
}
#endif
