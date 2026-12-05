import Testing
@testable import Maps

/// The tilted map's 3D level (#2747, `-mapbox-3d plain|landmarks|all`): what
/// comes up with the buildings while tilted, what goes once flat, and the
/// base's other keys, which no level touches.
struct MapboxThreeDLevelTests {
    typealias Level = MapboxBaseStyle.ThreeDLevel

    /// The keys the base set while tilted before #2747.
    static let developTiltedKeys: [String: MapboxBaseStyle.Value] = [
        "show3dObjects": .bool(true),
        "show3dTrees": .bool(false),
        "show3dLandmarks": .bool(false),
        "show3dFacades": .bool(false),
    ]

    @Test func noFlagOrPlainKeepsTodaysBuildingsAlone() {
        let unflagged = MapboxBaseStyle.launch(arguments: ["app"])
        let plain = MapboxBaseStyle.launch(arguments: ["app", "-mapbox-3d", "plain"])
        #expect(unflagged.threeD == .plain)
        #expect(plain == unflagged)
        #expect(unflagged.tiltObjects(shown: true) == Self.developTiltedKeys)
        #expect(MapboxBaseStyle.objects(shown: true, level: .plain) == Self.developTiltedKeys)
        #expect(unflagged.tiltObjects(shown: false) == ["show3dObjects": .bool(false)])
    }

    @Test func landmarksBringTheModelsAndTheTreesButNoFacades() {
        let style = MapboxBaseStyle.launch(arguments: ["app", "-mapbox-3d", "landmarks"])
        #expect(style.threeD == .landmarks)
        #expect(style.tiltObjects(shown: true) == [
            "show3dObjects": .bool(true),
            "show3dTrees": .bool(true),
            "show3dLandmarks": .bool(true),
            "show3dFacades": .bool(false),
        ])
    }

    @Test func allBringsTheFacadesToo() {
        let style = MapboxBaseStyle.launch(arguments: ["app", "-mapbox-3d", "all"])
        #expect(style.threeD == .all)
        #expect(style.tiltObjects(shown: true) == [
            "show3dObjects": .bool(true),
            "show3dTrees": .bool(true),
            "show3dLandmarks": .bool(true),
            "show3dFacades": .bool(true),
        ])
    }

    /// Flat again, the master switch takes every object away at every level,
    /// and the flat base itself never asks for one.
    @Test func flatTakesEveryObjectAwayAtEveryLevel() {
        for level in Level.allCases {
            #expect(MapboxBaseStyle.objects(shown: false, level: level) == ["show3dObjects": .bool(false)])
            let style = MapboxBaseStyle(threeD: level)
            #expect(style.configuration(dark: false)["show3dObjects"] == .bool(false))
            #expect(style.configuration(dark: true)["show3dObjects"] == .bool(false))
        }
    }

    /// A switch sets 3D keys only, one by one (`setTiltObjects`): the theme,
    /// the light and the hidden labels are never among them, and the base's
    /// configuration is the same at every level.
    @Test func theThemeTheLightAndTheHiddenLabelsSurviveEverySwitch() {
        let base = MapboxBaseStyle(theme: .monochrome, showsRoadLabels: false)
        for level in Level.allCases {
            var style = base
            style.threeD = level
            for dark in [false, true] {
                #expect(style.configuration(dark: dark) == base.configuration(dark: dark))
                let others = Set(style.configuration(dark: dark).keys).subtracting(["show3dObjects"])
                for shown in [false, true] {
                    let keys = Set(style.tiltObjects(shown: shown).keys)
                    #expect(keys.allSatisfy { $0.hasPrefix("show3d") })
                    #expect(keys.isDisjoint(with: others))
                }
            }
        }
    }

    @Test func anUnknownOrMissingLevelIsPlain() {
        #expect(MapboxBaseStyle.launch(arguments: ["app", "-mapbox-3d", "facades"]).threeD == .plain)
        #expect(MapboxBaseStyle.launch(arguments: ["app", "-mapbox-3d", "ALL"]).threeD == .plain)
        #expect(MapboxBaseStyle.launch(arguments: ["app", "-mapbox-3d"]).threeD == .plain)
        #expect(MapboxBaseStyle.launch(arguments: ["app", "-mapbox-3d", "-mock-auto-login"]).threeD == .plain)
        #expect(Level(argument: nil) == .plain)
    }

    /// The level is read with the base's other arguments, in any order.
    @Test func theLevelIsReadBesideTheThemeAndTheRoadLabels() {
        let style = MapboxBaseStyle.launch(
            arguments: ["app", "-mapbox-3d", "landmarks", "-mapbox-theme", "monochrome", "-mapbox-road-labels-off"]
        )
        #expect(style == MapboxBaseStyle(theme: .monochrome, showsRoadLabels: false, threeD: .landmarks))
    }
}
