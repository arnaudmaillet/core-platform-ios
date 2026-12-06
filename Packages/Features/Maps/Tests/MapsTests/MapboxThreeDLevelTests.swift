import Testing
@testable import Maps

/// The tilted map's 3D objects (#2747): the owner picked "landmarks" on the
/// device (2026-12-06) — the buildings, the landmarks' models and the trees
/// come up with the tilt, the facades stay off — and the `-mapbox-3d` flag
/// went. Flat, every object goes; the base's other keys are never touched.
struct MapboxThreeDLevelTests {
    @Test func tiltedTheBuildingsComeWithTheLandmarksAndTheTreesButNoFacades() {
        let style = MapboxBaseStyle.launch(arguments: ["app"])
        #expect(style.tiltObjects(shown: true) == [
            "show3dObjects": .bool(true),
            "show3dTrees": .bool(true),
            "show3dLandmarks": .bool(true),
            "show3dFacades": .bool(false),
        ])
    }

    @Test func flatEveryObjectGoes() {
        #expect(MapboxBaseStyle.launch(arguments: ["app"]).tiltObjects(shown: false) == ["show3dObjects": .bool(false)])
    }

    /// The old flag is ignored: the level is no longer a launch's choice.
    @Test func theOldFlagChangesNothing() {
        let flagged = MapboxBaseStyle.launch(arguments: ["app", "-mapbox-3d", "plain"])
        #expect(flagged == MapboxBaseStyle.launch(arguments: ["app"]))
    }

    /// The 3D keys never reach the theme, the light or the labels: a switch
    /// leaves those to the base's configuration.
    @Test func theObjectsTouchNoOtherKey() {
        let keys = Set(MapboxBaseStyle.objects(shown: true).keys)
        #expect(keys == ["show3dObjects", "show3dTrees", "show3dLandmarks", "show3dFacades"])
        let configuration = MapboxBaseStyle(theme: .monochrome, showsRoadLabels: false).configuration(dark: true)
        #expect(configuration["theme"] == .string("monochrome"))
        #expect(configuration["lightPreset"] == .string("night"))
        #expect(configuration["showRoadLabels"] == .bool(false))
    }
}
