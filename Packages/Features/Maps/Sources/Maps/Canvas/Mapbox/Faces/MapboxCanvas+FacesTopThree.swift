import CoreLocation
import LaunchArguments
@preconcurrency import MapboxMaps
import UIKit

// The top three on the canvas (#2637, the owner's experiment after #2607 step
// 10; the packed faces' own behaviour since #2645, the owner, 2026-12-01): the
// three most popular posts in view, picked when the map rests, drawn as bigger
// graded discs by the faces (`MapFacesScene+TopThree`), the videos among them
// animating their sprite sheets in the shader. No featured view and no player
// stand over the faces (#2645; the featured pick went with #2688). Taps,
// VoiceOver and the hero read the layout model, as for any face.

extension MapboxCanvas {
    /// Where the pick looks, and whose centre it leans to: the free map
    /// (#2766) — the map view less the room the screen's chrome takes (the
    /// top bar, the row and the locate row above it, the side margins,
    /// `topThreeChrome`). Without it (a canvas on its own), its safe area.
    var topThreeViewport: CGRect {
        mapView.bounds.inset(by: topThreeChrome?() ?? mapView.safeAreaInsets)
    }

    /// The three are picked again once the map has rested a moment
    /// (`MapRestPick.settleDelay`).
    func scheduleTopThreePick() {
        topThreeRest.schedule { [weak self] in self?.pickTopThree() }
    }

    /// What the pick knows of the posts changed (their authors landed): the
    /// three are picked again, at rest and with no finger down.
    func topThreeFactsChanged() {
        guard movers == 0, !fingerWatch.isDown, !topThreeRest.isPending else { return }
        scheduleTopThreePick()
    }

    /// The pick (`PlacementTopThree.pick`) over the faces placed in view in
    /// the resting layout — posts only (a synthetic face has no post). Never
    /// while the map moves or a finger is down (#2939): the finger's lift
    /// picks again.
    func pickTopThree() {
        guard MapFingerWatch.mayPick(movers: movers, fingers: fingerWatch.fingers),
              let candidates = faces.topThreeCandidates(camera: map.cameraState) else { return }
        let posts = topThreePosts(candidates)
        let viewport = topThreeViewport
        let current = faces.topIDs
        // The posts heard in the last two visits stay out while others are
        // in view, the heard post first (#2938).
        let heard = visitHeardFaces(posts)
        var picked = PlacementTopThree.pick(posts, viewport: viewport, current: current, heard: heard)
        picked = ledBySound(picked, among: posts, viewport: viewport, heard: heard)
        // The focused post first, while a post is heard: drawn in the
        // resting layout or only thanks to its boost (⚠️ the resting layout
        // leaves the boost out: a focus a neighbour hides there lost its
        // place, and the halo went back to the old face, the owner
        // 2026-12-09), else the face hiding it.
        let navigator = focusNav
        // No post chosen yet (the opening, a new visit), or none heard at
        // rest: the one on the reticle, or none — never the largest face off
        // it (#3067).
        navigator.pickAtRest()
        if !navigator.mode.isFree,
           let focus = shownFocus(drawn: Set(posts.map(\.id)).union(focusCandidates().map(\.id))) {
            picked = MapFocusOrder.three(focus: focus, ranked: picked)
            if focus != navigator.focusID { navigator.follow(focus) }
        }
        // A lead or a focus put first keeps the three fair (#2939).
        picked = PlacementTopThree.settled(
            picked, candidates: posts, viewport: viewport, current: current, heard: heard
        )
        if Self.logsTopThree { topThreeScores = PlacementTopThree.scoring(posts, in: viewport) }
        // Decided: a pick coming back to a three it left, nothing having
        // changed, leaves the three as they are (the owner 2026-12-15).
        #if DEBUG
        let wanted = picked
        #endif
        picked = topThreeLatch.settle(picked, current: faces.topIDs, data: faces.indexVersion)
        #if DEBUG
        debugOverlay?.topThreePicked(
            posts: posts, viewport: viewport, wanted: wanted, shown: picked, before: current, data: faces.indexVersion
        )
        #endif
        let changed = faces.setTopThree(picked)
        if changed { accessibility.setNeedsRebuild() }
        // The heard face grows away from the screen's edge: the free map it
        // keeps a margin inside (#2811).
        faces.freeArea = viewport
        guard changed else { return }
        refreshHeardCover()
        placeNamesFocusChanged()
        onTopThreeChange?()
        if Self.logsTopThree { print("MAPFACES top3 pick \(topThreeLine())") }
    }

    /// The candidates that are posts, scored by their likes — not the
    /// layer's order, whose million for an open post drowned them (#2939) —
    /// with what the screen knows of their author and age.
    private func topThreePosts(_ candidates: [PlacementTopThree.Candidate]) -> [PlacementTopThree.Candidate] {
        candidates.compactMap { candidate in
            guard let pin = (store.entry(candidate.id)?.marker as? MapAnnotation)?.pin else { return nil }
            var post = PlacementTopThree.Candidate(
                id: candidate.id, priority: PlacementPriority(rank: .rest, score: Double(pin.likeCount)),
                centre: candidate.centre
            )
            post.facts = topThreeFacts?(pin.postID) ?? PlacementTopThree.Facts()
            post.tier = candidate.tier
            return post
        }
    }

    /// The three with the best post that has a sound first (the owner
    /// 2026-12-09: the sound always plays from the largest face, so the
    /// viewer knows where it comes from) — the most popular with a sound;
    /// the other two as they were ranked. None with a sound: as ranked, and
    /// nothing plays.
    private func ledBySound(
        _ ranked: [String], among candidates: [PlacementTopThree.Candidate], viewport: CGRect, heard: [String: Date]
    ) -> [String] {
        guard let hasSound = postHasSound else { return ranked }
        let sounding = candidates.filter { candidate in
            (store.entry(candidate.id)?.marker as? MapAnnotation).map { hasSound($0.pin.postID) } ?? false
        }
        let current = faces.topIDs.first
        let lead = PlacementTopThree.pick(
            sounding, viewport: viewport, current: current.map { [$0] } ?? [], heard: heard
        ).first
        return PlacementTopThree.led(by: lead, ranked, candidates: candidates)
    }

    /// The halo face's sharp cover and the next ones (#2811): the first of
    /// the three, when its post is a media, loads its cover at the heard
    /// size; the other two are fetched ahead.
    func refreshHeardCover() {
        let media: (String) -> URL? = { [store] id in
            guard let pin = (store.entry(id)?.marker as? MapAnnotation)?.pin, !pin.isText else { return nil }
            return pin.thumbnailURL
        }
        let tops = faces.topIDs
        let first = tops.first.flatMap { id in media(id).map { (id: id, url: $0) } }
        heardCovers.update(first: first, ahead: tops.dropFirst().compactMap(media)) { [weak faces] id, buffer in
            faces?.setStill(buffer, for: id)
        }
    }

    /// The three by rank, as faces of posts (#2769): a group's face, or a
    /// face with no post, is left out.
    var topThreeTops: [MapHeardFace.Top] {
        faces.topIDs.compactMap { id in
            guard let pin = (store.entry(id)?.marker as? MapAnnotation)?.pin else { return nil }
            return MapHeardFace.Top(faceID: id, postID: pin.postID)
        }
    }

    /// The colour the faces' rim is drawn in now (#2773): white on the light
    /// map, near-black on the dark one (`MapFacesRenderer.rim(dark:)`). The
    /// hero's twin wears it, so the ring that leaves the map is the one the
    /// face wore — never one resolved from the flight's own traits.
    var faceRimColor: UIColor { Self.color(ofRim: faces.renderer.rimColor) }

    /// A rim's `SIMD4` as a colour, opaque.
    static func color(ofRim rim: SIMD4<Float>) -> UIColor {
        UIColor(red: CGFloat(rim.x), green: CGFloat(rim.y), blue: CGFloat(rim.z), alpha: 1)
    }

    /// Whether the heard face may play by the canvas: the map in a window,
    /// the app active (`facesSheetsMayPlay`).
    var heardFaceMayPlay: Bool { facesSheetsMayPlay && UIApplication.shared.applicationState == .active }

    // MARK: - Instruments

    /// Whether the top three's lines are printed.
    static let logsTopThree = LaunchArgument.mapTopThreeRun.isPassed() || LaunchArgument.mapIconHudLog.isPassed()

    /// The three as the HUD prints them: `id:post:rank:diameter:animates`,
    /// then its shape (#2648): `c` a circle, `s` a square — `p` or `l` after
    /// it for its media's portrait or landscape (#2785), with its size now,
    /// `=WxH`; then, logged, its score and centre factor at the last pick
    /// (#2766): `score@factor`.
    func topThreeLine() -> String {
        let entries = faces.topThreeSummary.map { entry in
            let post = store.entry(entry.id).flatMap { ($0.marker as? MapAnnotation)?.pin }
            let line = String(
                format: "%@:%@:%d:%.0f:%d", entry.id, post?.postID.rawValue ?? "-", entry.rank, entry.diameter,
                entry.animates ? 1 : 0
            )
            let scored = topThreeScores[entry.id].map { String(format: ":%.1f@%.2f", $0.score, $0.factor) } ?? ""
            let shaped = entry.aspect == .square ? "" : entry.aspect.code
                + String(format: "=%.0fx%.0f", entry.size.width, entry.size.height)
            return line + ":" + entry.shape.code + shaped + scored
        }
        return entries.isEmpty ? "none" : entries.joined(separator: ",")
    }

    /// The HUD's top-three columns: the three, the frames a second drawn
    /// only for their sheets, and those frames' GPU ms. Nil without the
    /// packed faces.
    var topThreeColumns: String? {
        let stats = faces.renderer.stats.summary
        return String(
            format: "top3=%@ sheet_fps=%.1f sheet_gpu_ms=%.2f sheet_gpu_ms_p95=%.2f sheet_rows=%d %@",
            topThreeLine(), stats.sheetFPS, stats.sheetGPUMean, stats.sheetGPUP95, faces.renderer.sheets.uploadedRows,
            heardColumn
        )
    }

    /// The frame `marker`'s face froze on as it stopped being heard (#2950),
    /// if it shows one: the picture its hero's card flies, both ways.
    func frozenStill(for marker: any MapMarker) -> UIImage? {
        guard let id = store.entry(for: marker)?.id, let still = faces.heardPicture.frozen[id] else { return nil }
        return UIImage(cgImage: still.image)
    }

    /// The heard face as the HUD and the lines print it (#2769):
    /// `heard=<face>:<live>:<frames>`, `heard=-` with none.
    var heardColumn: String {
        guard let id = faces.heardID else { return "heard=-" }
        return "heard=\(id):\(faces.heardIsLive ? 1 : 0):\(faces.renderer.live.frameCount)"
    }

    #if DEBUG
    // The scripted run and its lines: QA instruments (`MapboxCanvas+FacesQA`
    // starts the run), Debug only.

    /// `-map-top-three-run`: over the mock's Paris posts at zoom 13
    /// (`-map-top-three-zoom`) — a rest
    /// (the pick), a 12 pt pan (the three stay), a held rest (the sheets'
    /// budget), a pan across posts (a new pick), back — each rest logged
    /// with the three, the centres their discs cover, the sheets' frames a
    /// second and GPU ms.
    func runTopThreeQA() async {
        await pause(6)
        let given = LaunchArgument.mapTopThreeAt.value()?.split(separator: ",").compactMap { Double($0) }
        let start = given.flatMap { $0.count == 2 ? CLLocationCoordinate2D(latitude: $0[0], longitude: $0[1]) : nil }
            ?? CLLocationCoordinate2D(latitude: 48.857, longitude: 2.340)
        let east = CLLocationCoordinate2D(latitude: 48.848, longitude: 2.372)
        let steps: [(String, CLLocationCoordinate2D, MapCameraMotion, Double)] = [
            ("rest", start, .instant, 5),
            ("small-pan", CLLocationCoordinate2D(latitude: start.latitude, longitude: start.longitude + 0.0008),
             .ease(duration: 0.4, curve: .easeInOut), 3),
            ("budget", CLLocationCoordinate2D(latitude: start.latitude, longitude: start.longitude + 0.0008),
             .instant, 6),
            ("re-pick", east, .ease(duration: 1.5, curve: .easeInOut), 4),
            ("back", start, .ease(duration: 1, curve: .easeInOut), 4),
        ]
        let zoom = LaunchArgument.mapTopThreeZoom.value().flatMap { Double($0) } ?? 13
        for (name, centre, motion, hold) in steps {
            print("MAPFACES top3-run step=\(name) frame=\(faces.frameCount)")
            camera(centre, zoom: zoom, motion)
            if name == "budget" {
                await pause(1)
                faces.renderer.stats.reset()
                await pause(hold - 1)
            } else {
                await pause(hold)
            }
            logTopThree(name)
            // `heard`: the heard face's rank (#2769), wherever it stands.
            let heardRank = faces.heardID.flatMap { faces.topIDs.firstIndex(of: $0) }.map { $0 + 1 }
            let rank = LaunchArgument.mapTopThreeOpen.value() == "heard"
                ? heardRank ?? 1 : LaunchArgument.mapTopThreeOpen.intValue() ?? 1
            if name == "rest", LaunchArgument.mapTopThreeOpen.isPassed(), case let tops = faces.topIDs,
               tops.indices.contains(rank - 1), let entry = store.entry(tops[rank - 1]) {
                print("MAPFACES top3-run open id=\(entry.id) rank=\(rank) frame=\(faces.frameCount)")
                selectMarker(entry.marker)
                await pause(10)
                break
            }
        }
        print("MAPFACES top3-run done")
    }

    /// At a rest: the three, how many face centres their discs cover, the
    /// faces drawn, and the sheets' numbers.
    func logTopThree(_ step: String) {
        guard let slots = faces.slots(camera: map.cameraState) else { return }
        let tops = slots.filter { faces.topIDs.contains($0.id) }
        var covered = 0
        for top in tops {
            // Inside its outline: a disc, or a rounded square (#2648).
            covered += slots.count { $0.id != top.id && top.contains($0.centre) }
        }
        let stats = faces.renderer.stats.summary
        let format = "MAPFACES top3 step=%@ ids=%@ faces=%d covered=%d covered_all=%d overlaps=%d sheet_fps=%.1f "
            .appending("sheet_gpu_ms=%.2f sheet_gpu_ms_p95=%.2f frame_p95_ms=%.2f moving=%d %@%@")
        print(String(
            format: format, step, topThreeLine(), slots.count { !$0.isDot }, covered, MapFacesQA.coveredCentres(slots),
            MapFacesQA.overlaps(slots.filter { !$0.isDot }), stats.sheetFPS, stats.sheetGPUMean, stats.sheetGPUP95,
            stats.frameP95, faces.model.active.count, heardColumn, facesShapesColumn.map { " " + $0 } ?? ""
        ))
    }
    #endif
}

extension LaunchArgument {
    /// `-map-top-three-run`: the top three's scripted run (#2637) — rest,
    /// small pan, the sheets' budget, a re-pick, back — `MAPFACES top3` at
    /// each rest. `-map-top-three-at <lat>,<lng>` moves its start.
    static let mapTopThreeRun = LaunchArgument("-map-top-three-run")
    /// With `-map-top-three-run`: `<lat>,<lng>`, where the run starts instead
    /// of the mock's Paris posts.
    static let mapTopThreeAt = LaunchArgument("-map-top-three-at")
    /// With `-map-top-three-run`: `[rank]`, after the first rest the post of
    /// that rank (1, the biggest disc, by default) is opened (its hero);
    /// `heard`, the heard face's (#2769).
    /// Pair it with `-maps-demo-grab` for the way back.
    static let mapTopThreeOpen = LaunchArgument("-map-top-three-open")
    /// With `-map-top-three-run`: `<zoom>`, the run's zoom (13 by default).
    static let mapTopThreeZoom = LaunchArgument("-map-top-three-zoom")
    /// QA: every face among the three animates a sheet — a photo or a text
    /// post a clip's — for the budget with three sheets (#2637).
    static let mapTopThreeSheetsQA = LaunchArgument("-map-top-three-sheets-qa")
}
