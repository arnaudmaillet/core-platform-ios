#if DEBUG
import CoreLocation
import LaunchArguments
@preconcurrency import MapboxMaps
import UIKit

extension LaunchArgument {
    /// `-map-faces-synthetic <n>`: n extra faces around Paris and the world,
    /// with drawn pictures, for the budget at a known count (#2628).
    static let mapFacesSynthetic = LaunchArgument("-map-faces-synthetic")
    /// `-map-faces-run`: the unattended budget run — rest, pan, zoom reflow,
    /// globe turn, the globe ↔ Mercator switch — one `MAPFACES phase` line
    /// each (#2628).
    static let mapFacesRun = LaunchArgument("-map-faces-run")
    /// `-map-faces-sweep`: holds at a ladder of zooms over Paris, then turns
    /// the globe, each hold logged with its overlaps and its faces past the
    /// horizon — the captures' script (#2628).
    static let mapFacesSweep = LaunchArgument("-map-faces-sweep")
    /// `-map-faces-no-backdrop`: the faces draw an icon's disc opaque, no
    /// blur of the map behind — `-map-faces-run` with and without it gives
    /// the blur's cost (#2756).
    static let mapFacesNoBackdrop = LaunchArgument("-map-faces-no-backdrop")
}

/// The faces' instruments (#2628): synthetic faces, the scripted run and the
/// sweep. Their lines start with `MAPFACES`.
extension MapboxCanvas {
    static let facesParis = CLLocationCoordinate2D(latitude: 48.8566, longitude: 2.3522)

    func startFacesQAIfAsked() {
        if LaunchArgument.mapFacesNoBackdrop.isPassed() { faces.renderer.isBackdropEnabled = false }
        if let count = LaunchArgument.mapFacesSynthetic.intValue(), count > 0 {
            faces.addSynthetic(count: count, around: Self.facesParis)
        }
        if LaunchArgument.mapFacesRun.isPassed() {
            Task { @MainActor [weak self] in await self?.runFacesBudget() }
        } else if LaunchArgument.mapFacesSweep.isPassed() {
            Task { @MainActor [weak self] in await self?.runFacesSweep() }
        } else if LaunchArgument.mapTopThreeRun.isPassed() {
            Task { @MainActor [weak self] in await self?.runTopThreeQA() }
        }
    }

    func pause(_ seconds: Double) async {
        try? await Task.sleep(for: .milliseconds(Int(seconds * 1000)))
    }

    func camera(_ centre: CLLocationCoordinate2D, zoom: Double, _ motion: MapCameraMotion) {
        move(to: CameraOptions(center: centre, zoom: CGFloat(zoom), bearing: 0), motion: motion)
    }

    // MARK: - The budget run

    private func runFacesBudget() async {
        await pause(6)
        let paris = Self.facesParis
        camera(paris, zoom: 12, .instant)
        await pause(4)
        await phase("rest", seconds: 3) {}
        await phase("pan", seconds: 4.5) { [weak self] in
            let east = CLLocationCoordinate2D(latitude: paris.latitude, longitude: paris.longitude + 0.12)
            self?.camera(east, zoom: 12, .ease(duration: 2, curve: .easeInOut))
            await self?.pause(2.2)
            self?.camera(paris, zoom: 12, .ease(duration: 2, curve: .easeInOut))
        }
        await phase("zoom", seconds: 6.5) { [weak self] in
            for zoom in [13.0, 11.0, 12.5, 11.5] {
                self?.camera(paris, zoom: zoom, .ease(duration: 1.4, curve: .easeInOut))
                await self?.pause(1.6)
            }
        }
        camera(paris, zoom: 2, .fly(duration: 2))
        await pause(4)
        await phase("globe", seconds: 5) { [weak self] in
            let turned = CLLocationCoordinate2D(latitude: 30, longitude: 80)
            self?.camera(turned, zoom: 2, .ease(duration: 4.5, curve: .linear))
        }
        await phase("switch", seconds: 5) { [weak self] in
            self?.camera(paris, zoom: 8, .ease(duration: 4.5, curve: .easeInOut))
        }
        print("MAPFACES run done")
    }

    /// One phase: the stats reset, `body` run, the phase held `seconds`,
    /// then one line with its numbers and the peaks sampled at 10 Hz.
    func phase(_ name: String, seconds: Double, _ body: @escaping @MainActor () async -> Void) async {
        faces.renderer.stats.reset()
        var peakFaces = 0
        var peakDots = 0
        var peakMoving = 0
        let started = CACurrentMediaTime()
        let script = Task { @MainActor in await body() }
        while CACurrentMediaTime() - started < seconds {
            await pause(0.1)
            let counts = faces.model.counts
            peakFaces = max(peakFaces, counts.faces)
            peakDots = max(peakDots, counts.dots)
            peakMoving = max(peakMoving, counts.moving)
        }
        script.cancel()
        let stats = faces.renderer.stats.summary
        let counts = faces.model.counts
        print(String(
            format: """
            MAPFACES phase=%@ faces=%d dots=%d faces_peak=%d dots_peak=%d moving_peak=%d frames=%d \
            frame_p95_ms=%.2f cpu_ms_mean=%.3f cpu_ms_p95=%.3f gpu_ms_mean=%.2f gpu_ms_p95=%.2f \
            placement_ms_p95=%.2f zoom=%.2f%@
            """,
            name, counts.faces, counts.dots, peakFaces, peakDots, peakMoving, stats.frames, stats.frameP95,
            stats.cpuMean, stats.cpuP95, stats.gpuMean, stats.gpuP95, stats.placementP95,
            Double(map.cameraState.zoom), facesShapesColumn.map { " " + $0 } ?? ""
        ))
    }

    // MARK: - The sweep

    private func runFacesSweep() async {
        await pause(6)
        let paris = Self.facesParis
        for zoom in [9.0, 10.5, 12.0, 13.5, 15.0] {
            camera(paris, zoom: zoom, .ease(duration: 1, curve: .easeInOut))
            await pause(3.5)
            logSweep("zoom")
            // Held a moment more: the captures' screenshot lands on this camera.
            await pause(1)
        }
        camera(paris, zoom: 1.6, .fly(duration: 2))
        await pause(4)
        for longitude in [2.0, 60.0, 120.0, -170.0, -90.0] {
            camera(CLLocationCoordinate2D(latitude: 25, longitude: longitude), zoom: 1.6,
                   .ease(duration: 1.2, curve: .easeInOut))
            await pause(3.5)
            logSweep("globe")
            await pause(1)
        }
        print("MAPFACES sweep done")
    }

    /// One hold: the faces drawn, the pairs of faces that overlap (from the
    /// layout model), and the faces drawn past the horizon.
    private func logSweep(_ kind: String) {
        guard let frame = faces.freshFrame(map.cameraState) else {
            print("MAPFACES sweep=\(kind) stale")
            return
        }
        let slots = faces.model.slots { frame.screenPoint($0) }
        let overlaps = MapFacesQA.overlaps(slots.filter { !$0.isDot })
        let pastHorizon = faces.model.records.values.filter { record in
            faces.model.isDrawn(record) && frame.project(record.anchor).visibility < 0.01
                && frame.phase > 0 && record.tier != nil
        }.count
        let onScreen = slots.filter { mapView.bounds.contains($0.centre) }
        print(String(
            format: """
            MAPFACES sweep=%@ zoom=%.2f lng=%.1f phase=%.2f faces=%d dots=%d on_screen=%d overlaps=%d \
            past_horizon_drawn=%d covered=%d%@
            """,
            kind, frame.zoom, frame.longitude, frame.phase, slots.count { !$0.isDot }, slots.count { $0.isDot },
            onScreen.count, overlaps, pastHorizon, MapFacesQA.coveredCentres(slots),
            facesShapesColumn.map { " " + $0 } ?? ""
        ))
    }
}

/// Pure checks the instruments and the tests share.
enum MapFacesQA {
    /// A synthetic face's picture: a hue and its number (debug art).
    static func swatch(hue: Double, label: String, side: Int) -> CGImage? {
        MapFacePicture.square(side: side) { context, rect in
            context.setFillColor(UIColor(hue: hue, saturation: 0.55, brightness: 0.85, alpha: 1).cgColor)
            context.fill(rect)
            MapFacePicture.write(label, in: rect, context: context)
        }
    }

    /// How many pairs of faces overlap by more than a hundredth of a point:
    /// as circles, or as rounded squares where shaped (#2648).
    static func overlaps(_ faces: [MapFaceSlot]) -> Int {
        var count = 0
        for (index, lhs) in faces.enumerated() {
            for rhs in faces[(index + 1)...] {
                if lhs.isCircle && rhs.isCircle {
                    let distance = Double(hypot(lhs.centre.x - rhs.centre.x, lhs.centre.y - rhs.centre.y))
                    if distance < lhs.radius + rhs.radius - 0.01 { count += 1 }
                } else if lhs.overlap(with: rhs) > 0.01 {
                    count += 1
                }
            }
        }
        return count
    }

    /// How many face and dot centres lie inside another face's outline: the
    /// placement's rule is none (#2629, #2637; squares as squares, #2648).
    static func coveredCentres(_ slots: [MapFaceSlot]) -> Int {
        var count = 0
        for face in slots where !face.isDot {
            count += slots.count { $0.id != face.id && face.contains($0.centre) }
        }
        return count
    }
}

extension MapFacesScene {
    /// `count` synthetic faces: three in four near `centre` (a dense city),
    /// the rest over the world, each with a picture of its own.
    func addSynthetic(count: Int, around centre: CLLocationCoordinate2D) {
        var generator = MapFacesSeededGenerator(seed: 2628)
        for number in 0..<count {
            let id = "qa:\(number)"
            let local = number % 4 != 3
            let coordinate = local
                ? CLLocationCoordinate2D(
                    latitude: centre.latitude + (generator.unit() - 0.5) * 0.24,
                    longitude: centre.longitude + (generator.unit() - 0.5) * 0.36
                )
                : CLLocationCoordinate2D(
                    latitude: (generator.unit() - 0.5) * 140, longitude: (generator.unit() - 0.5) * 360
                )
            addSynthetic(id: id, coordinate: coordinate, likes: Double(count - number), number: number)
        }
    }
}

/// A seeded generator (SplitMix64), so every synthetic run places the same
/// faces.
struct MapFacesSeededGenerator {
    private var state: UInt64

    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var mixed = state
        mixed = (mixed ^ (mixed >> 30)) &* 0xBF58_476D_1CE4_E5B9
        mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB
        return mixed ^ (mixed >> 31)
    }

    /// A double in 0..<1.
    mutating func unit() -> Double { Double(next() >> 11) / Double(1 << 53) }
}
#endif
