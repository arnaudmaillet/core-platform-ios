#if DEBUG || LOAD_SUITE
import CoreLocation
import CoreModels
import CoreNavigation
import DesignSystem
import Instrumentation
import LaunchArguments
@preconcurrency import MapboxMaps
import UIKit

extension LaunchArgument {
    /// `-map-load-journey <minutes>`: plays the endurance journey (#3128).
    static let mapLoadJourney = LaunchArgument("-map-load-journey")
    /// `-map-load-crowd`: one lap over a full view, with `-maps-mock-posts`.
    static let mapLoadCrowd = LaunchArgument("-map-load-crowd")
    /// `-map-load-globe <minutes>`: turns the whole globe (#3238).
    static let mapLoadGlobe = LaunchArgument("-map-load-globe")
    /// `-map-load-label <name>`: the build's name, in the log and its file.
    static let mapLoadLabel = LaunchArgument("-map-load-label")
}

extension MapsViewController {
    /// Plays the journey asked for on the launch line. How to run it and read
    /// it: `dev/performance/README.md`.
    func startLoadRunIfAsked() {
        let trip: MapLoadTrip
        if LaunchArgument.mapLoadGlobe.isPassed() {
            trip = .globe(minutes: max(1, LaunchArgument.mapLoadGlobe.intValue() ?? 2))
        } else if LaunchArgument.mapLoadJourney.isPassed() {
            trip = .journey(minutes: max(1, LaunchArgument.mapLoadJourney.intValue() ?? 15))
        } else if LaunchArgument.mapLoadCrowd.isPassed() {
            trip = .crowd
        } else { return }
        guard let mapbox = canvas as? MapboxCanvas else { return }
        Task { @MainActor [weak self, weak mapbox] in
            // The launch's own work: the first tiles, pins and sheets.
            try? await Task.sleep(for: .seconds(10))
            guard let self, let mapbox else { return }
            let run = MapLoadRun(screen: self, canvas: mapbox)
            await run.play(trip)
        }
    }
}

/// What the run plays.
enum MapLoadTrip: Equatable {
    /// The endurance journey, a lap a minute.
    case journey(minutes: Int)
    /// One lap over a full view.
    case crowd
    /// The whole globe turned (#3238), a lap a minute.
    case globe(minutes: Int)

    var laps: Int {
        switch self {
        case .journey(let minutes), .globe(let minutes): minutes
        case .crowd: 1
        }
    }

    func steps(of lap: Int) -> [MapLoadJourney.Step] {
        switch self {
        case .journey: MapLoadJourney.lap(lap)
        case .crowd: MapLoadJourney.crowd
        case .globe: MapLoadJourney.globe
        }
    }
}

/// The endurance journey (#3128): plays `MapLoadJourney`'s laps, one a
/// minute, through the map's own gesture and opening paths, and logs a line a
/// minute (`MapLoadLine`), printed and kept in `Documents/map-endurance`.
@MainActor
final class MapLoadRun {
    private weak var screen: MapsViewController?
    private weak var canvas: MapboxCanvas?
    private let meter = MapLoadMeter()
    private let log = MapLoadLog()
    private var stillFPS: [MapLoadJourney.Still: Double] = [:]
    /// The renderer's numbers at the end of each move of the lap: its own
    /// window is the last few hundred frames, a still map's by the lap's end.
    private var moves: [MapFacesStats.Summary] = []
    private var drawn = 0
    private var opened = 0
    private var stuck = 0
    /// How long a lap lasts: one line a minute, whatever its steps took.
    private static let lapSeconds = 60.0

    init(screen: MapsViewController, canvas: MapboxCanvas) {
        self.screen = screen
        self.canvas = canvas
    }

    func play(_ trip: MapLoadTrip) async {
        // The phone must not sleep: the run is watched by nobody.
        let slept = UIApplication.shared.isIdleTimerDisabled
        UIApplication.shared.isIdleTimerDisabled = true
        defer { UIApplication.shared.isIdleTimerDisabled = slept }
        log.begin()
        for index in 0..<trip.laps {
            let started = CACurrentMediaTime()
            meter.beginLap()
            stillFPS = [:]
            moves = []
            drawn = 0
            let frames = canvas?.faces.frameCount ?? 0
            let walked = canvas?.faces.model.work.walked ?? 0
            let blurred = canvas?.faces.renderer.backdropEncodes ?? 0
            MapLoadBlock.take()
            for step in trip.steps(of: index) { await play(step) }
            if trip != .crowd { await wait(Self.lapSeconds - (CACurrentMediaTime() - started)) }
            var entry = line(minute: index + 1)
            if let faces = canvas?.faces, faces.frameCount > frames {
                entry.frames = faces.frameCount - frames
                entry.walked = (faces.model.work.walked - walked) / entry.frames
                entry.blurred = faces.renderer.backdropEncodes - blurred
            }
            log.write(entry)
        }
        log.end()
    }

    private func line(minute: Int) -> MapLoadLine {
        func mean(_ value: (MapFacesStats.Summary) -> Double) -> Double {
            moves.isEmpty ? 0 : moves.map(value).reduce(0, +) / Double(moves.count)
        }
        func worst(_ value: (MapFacesStats.Summary) -> Double) -> Double { moves.map(value).max() ?? 0 }
        let posts = MapLoadBlock.take()
        return MapLoadLine(
            minute: minute, movingFPS: meter.moving.fps, movingWorst: meter.moving.worstHundredth,
            movingHitch: meter.moving.hitch, postsBlock: posts.worst, postsCame: posts.came,
            mainThread: meter.mainThread, cpu: DebugSystemStats.cpuPercent() ?? 0,
            gpuMean: mean(\.gpuMean), gpuP95: worst(\.gpuP95), facesMean: mean(\.cpuMean), facesP95: worst(\.cpuP95),
            placementP95: worst(\.placementP95), drawn: drawn, walked: 0, frames: 0, blurred: 0,
            stillClipFPS: stillFPS[.clip] ?? -1, stillQuietFPS: stillFPS[.quiet] ?? -1,
            stillCalmFPS: stillFPS[.calm] ?? -1, memory: DebugSystemStats.footprintMB() ?? 0,
            memoryPeak: DebugSystemStats.peakFootprintMB() ?? 0,
            thermal: ProcessInfo.processInfo.thermalState.rawValue,
            lowPower: ProcessInfo.processInfo.isLowPowerModeEnabled, opened: opened, stuck: stuck,
            counts: LiveCensus.counts()
        )
    }

    private func wait(_ seconds: Double) async {
        guard seconds > 0 else { return }
        try? await Task.sleep(for: .milliseconds(Int(seconds * 1000)))
    }

    /// Waits for `condition`, `seconds` at most. False: it never came.
    private func wait(upTo seconds: Double, until condition: () -> Bool) async -> Bool {
        let end = CACurrentMediaTime() + seconds
        while !condition() {
            guard CACurrentMediaTime() < end else { return false }
            await wait(0.1)
        }
        return true
    }

    // MARK: - The steps

    private func play(_ step: MapLoadJourney.Step) async {
        switch step {
        case .drag(let offset, let seconds):
            await move(.pan, seconds: seconds) { canvas, share in
                let centre = CGPoint(x: canvas.mapView.bounds.midX, y: canvas.mapView.bounds.midY)
                let to = CGPoint(x: centre.x + offset.dx * share, y: centre.y + offset.dy * share)
                canvas.map.setCamera(to: canvas.map.dragCameraOptions(from: centre, to: to))
            }
        case .zoom(let delta, let seconds):
            await move(.pinch, seconds: seconds) { canvas, share in
                canvas.map.setCamera(to: CameraOptions(zoom: canvas.map.cameraState.zoom + CGFloat(delta) * share))
            }
        case .still(let still, let seconds): await rest(still, seconds: seconds)
        case .open(let seconds): await open(seconds: seconds)
        case .visit(let city, let zoom):
            canvas?.move(to: CameraOptions(center: city, zoom: CGFloat(zoom), bearing: 0), motion: .instant)
        case .settle(let seconds): await wait(seconds)
        }
    }

    /// A gesture, as Mapbox reports one: the map freed at its start, the
    /// camera stepped each frame by its share of the way, a rest at its end.
    private func move(
        _ gesture: GestureType, seconds: Double, step: @escaping @MainActor (MapboxCanvas, CGFloat) -> Void
    ) async {
        guard let canvas else { return }
        // A finger on the map: decoration moves again.
        IdleCalm.set(false)
        let gestures: GestureManager = canvas.mapView.gestures
        let stats = canvas.faces.renderer.stats
        stats.reset()
        canvas.gestureManager(gestures, didBegin: gesture)
        var done = 0.0
        meter.beginMove { [weak canvas] interval in
            guard let canvas, done < seconds else { return }
            let part = min(interval, seconds - done)
            done += part
            step(canvas, CGFloat(part / seconds))
        }
        _ = await wait(upTo: seconds * 4) { done >= seconds - 0.001 }
        meter.endMove()
        moves.append(stats.summary)
        drawn = max(drawn, canvas.faces.renderer.drawnInstances)
        canvas.gestureManager(gestures, didEnd: gesture, willAnimate: false)
    }

    /// Nothing moves: the map's own frames are counted once its springs have
    /// settled.
    private func rest(_ still: MapLoadJourney.Still, seconds: Double) async {
        guard let canvas, let screen else { return }
        switch still {
        case .clip: await bring(screen.loadFace(near: canvas, moving: true))
        case .quiet: await bring(screen.loadFace(near: canvas, moving: false))
        case .calm: IdleCalm.set(true)
        }
        await wait(1.5)
        let frames = canvas.faces.frameCount, started = CACurrentMediaTime()
        await wait(seconds)
        stillFPS[still] = Double(canvas.faces.frameCount - frames) / (CACurrentMediaTime() - started)
    }

    private func bring(_ id: String?) async {
        guard let id, let canvas else { return }
        var arrived = false
        canvas.bringOntoReticle(id) { arrived = true }
        _ = await wait(upTo: 2) { arrived }
    }

    /// The face nearest the reticle opens as a tap opens it, stays, closes.
    private func open(seconds: Double) async {
        guard let screen, let canvas, screen.openGate.canOpen else { return }
        guard let id = screen.loadFace(near: canvas, moving: nil), let entry = canvas.store.entry(id) else { return }
        IdleCalm.set(false)
        screen.openAnnotation(entry.marker, thumbnail: entry.view.card.imageView.image)
        let landed = await wait(upTo: 5) { [weak screen] in
            guard let screen, let navigation = screen.navigationController else { return true }
            return navigation.topViewController !== screen && navigation.transitionCoordinator == nil
        }
        await wait(seconds)
        opened += 1
        if let top = screen.navigationController?.topViewController, top !== screen { top.closeScreen() }
        let home = await wait(upTo: 8) { [weak screen] in
            guard let screen else { return true }
            return screen.openGate.canOpen && screen.navigationController?.topViewController === screen
        }
        if !landed || !home { stuck += 1 }
    }
}

extension MapsViewController {
    /// The post face nearest the reticle: with a clip heard (`moving`), with
    /// no moving picture, or any (nil).
    func loadFace(near canvas: MapboxCanvas, moving: Bool?) -> String? {
        let spot = canvas.focusSpot
        return canvas.focusCandidates().filter { candidate in
            guard let pin = (canvas.store.entry(candidate.id)?.marker as? MapAnnotation)?.pin else { return false }
            return moving == nil || (heardSound(pin.postID) == .clip) == moving
        }.min { hypot($0.centre.x - spot.x, $0.centre.y - spot.y) < hypot($1.centre.x - spot.x, $1.centre.y - spot.y) }?
            .id
    }
}

/// The journey's log: JSON lines, on the console and in a file.
@MainActor
final class MapLoadLog {
    private var file: FileHandle?
    /// What a line starts with on the console, for the script to find.
    static let mark = "[map-load] "

    func begin() {
        let label = LaunchArgument.mapLoadLabel.value() ?? "build"
        let stamp = ISO8601DateFormatter().string(from: Date())
        let folder = URL.documentsDirectory.appendingPathComponent("map-endurance", isDirectory: true)
        let name = "\(label)-\(stamp.replacingOccurrences(of: ":", with: "")).jsonl"
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let url = folder.appendingPathComponent(name)
            try Data().write(to: url)
            file = try FileHandle(forWritingTo: url)
        } catch {
            print("\(Self.mark)no file: \(error)")
        }
        write(MapLoadHeader(
            label: label, device: Self.model, system: UIDevice.current.systemVersion, build: Self.build,
            startedAt: stamp, arguments: Array(ProcessInfo.processInfo.arguments.dropFirst())
        ))
    }

    func write(_ line: some Encodable) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        guard let data = try? encoder.encode(line) else { return }
        // stdout is a pipe on a device: without the flush, nothing shows.
        print(Self.mark + String(decoding: data, as: UTF8.self))
        fflush(stdout)
        try? file?.write(contentsOf: data + Data("\n".utf8))
    }

    func end() {
        print("\(Self.mark)done")
        fflush(stdout)
        try? file?.close()
        file = nil
    }

    private static var build: String {
        #if DEBUG
        "Debug"
        #else
        "Release"
        #endif
    }

    /// The device's model identifier, "iPhone18,2".
    private static var model: String {
        var info = utsname()
        uname(&info)
        return withUnsafeBytes(of: &info.machine) { bytes in
            String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self)
        }
    }
}
#endif
