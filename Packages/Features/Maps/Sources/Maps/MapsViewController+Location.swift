import CoreLocation
import CoreModels
import CoreNavigation
import DesignSystem
import FeedInterface
import LocalStore
import MapsInterface
import MediaCore
import MediaPlayback
import PostGrid
import UIKit

// Location, guest mode §3.1 (#2388, out of the map's file)
extension MapsViewController {
    // MARK: - Location (guest mode §3.1)

    /// The card while nothing is open and location isn't allowed — the one
    /// thing that would open a country — and the bar's button (#3162).
    func updateLocationControls() {
        locationControls.apply(Self.locationControlsFace(
            permission: locator?.permission, guestLocked: isGuestLocked,
            hasNoOpenCountry: countryAccess?.hasNoOpenCountry
        ))
        applyLocationPermission()
    }

    /// The row's face. The guest without location's way out is the bar's
    /// "Allow location" (#1907, `GuestLocationOffering`): no card for them; a
    /// member with no open country keeps it. Pure, for tests.
    static func locationControlsFace(
        permission: LocationPermission?, guestLocked: Bool, hasNoOpenCountry: Bool?
    ) -> MapLocationControlsView.Face {
        guard let permission, permission != .allowed, !guestLocked, hasNoOpenCountry == true else { return .none }
        return .card(permission)
    }

    /// The bar's button, the card, the guest's "Allow location" or a second
    /// tap on Home (#3241): to where the person is (#3162). It asks in context — the only place location is
    /// ever asked for — or, once denied, opens Settings, the only place it
    /// can change.
    func locateTapped() {
        // One move of the map: the opening's, still on its way, gives way.
        mvp.ownAreaWait?.cancel()
        locateFlight.start()
    }

    func makeLocateFlight() -> MapLocateFlight {
        MapLocateFlight(actions: .init(
            permission: { [weak self] in self?.locator?.permission },
            place: { [weak self] in self?.placeToFlyTo },
            request: { [weak self] in self?.locator?.requestPermission() },
            openSettings: {
                guard let settings = URL(string: UIApplication.openSettingsURLString) else { return }
                UIApplication.shared.open(settings)
            },
            fly: { [weak self] place in self?.flyHere(place) },
            wait: { [weak self] waiting in self?.waitForPlace(waiting) }
        ))
    }

    /// Where the person is, once the map may go there: while countries are
    /// closed, not before the country is known to be theirs.
    private var placeToFlyTo: CLLocationCoordinate2D? {
        if let countryAccess, !countryAccess.opensEveryCountry, locator?.currentCountry == nil { return nil }
        return locator?.currentPlace
    }

    /// Centred in the free part of the map, at the edge zoom's City stop; a
    /// closed country still makes its offer.
    private func flyHere(_ place: CLLocationCoordinate2D) {
        if let countryAccess, let code = locator?.currentCountry, !countryAccess.isUnlocked(code) {
            showCountry(code)
            return
        }
        let frame = MapAuthorFlight.frame([place], size: view.bounds.size, insets: chromeInsets)
        // There, or on its way already: nothing starts again. On its way to a
        // post ("View"), it turns back, and that post is no longer waited for.
        let leavesAPost = mvp.postShowing.task != nil
        guard leavesAPost || !canvas.isTravelling, !MapLocateFlight.isThere(canvas.visibleRect, frame) else { return }
        mvp.postShowing.end()
        // The face heard till now is left behind: the rest looks again.
        (canvas as? MapboxCanvas)?.focusNav.viewerMoved()
        canvas.setVisibleRect(frame, motion: .travel)
    }

    /// Whether a viewer sees the locked guest showcase: a guest whose location
    /// is not allowed. Members are never locked, and neither is a map with no
    /// locator (`permission` nil): without the card there would be no way out.
    /// No one is while every country is open (#3097): a guest sees the whole
    /// map, and location only finds where they are. Pure, for tests.
    static func guestLocationLocked(
        isMember: Bool, permission: LocationPermission?, opensEveryCountry: Bool = false
    ) -> Bool {
        guard !isMember, !opensEveryCountry, let permission else { return false }
        return permission != .allowed
    }

    /// The map's interaction: only an open transition makes it inert. The
    /// guest without location moves it too since #1907, within the country
    /// band (`MapDepthClamp`). Pure, for tests.
    static func mapIsInteractive(inert: Bool, guestLocked: Bool) -> Bool {
        !inert
    }

    /// Re-reads the lock and applies it: the veil, the world view, the map's
    /// interaction and the pills. Unlocking fades the veil out
    /// and flies to where the viewer is once it is known.
    func updateGuestLock(animated: Bool) {
        let locked = Self.guestLocationLocked(
            isMember: isMember(), permission: locator?.permission,
            opensEveryCountry: countryAccess?.opensEveryCountry ?? false
        )
        // The ceiling, whatever else changed (#1907): a guest without location
        // roams the world at country level; everyone else is unlocked.
        depthClamp.ceiling = locked ? .country : .unlocked
        guard locked != isGuestLocked else { return }
        let wasLocked = isGuestLocked
        isGuestLocked = locked
        applyMapInteraction()
        // They filter posts the guest cannot see.
        filterBar.isHidden = locked
        if locked {
            pendingQuery?.cancel()
            needsWorldView = true
            frameWorldIfNeeded()
        }
        updateLocationControls()
        onGuestLocationOfferChange?(locked)
        // "Allow location" came before the name, or left it its room.
        showPlaceTitle()
        guard wasLocked, !locked else { return }
        // Unlocked: to where they are, as "Allow location" promised — asked
        // from the bar already, or allowed from Settings.
        if locator?.currentPlace == nil { scheduleQuery() }
        if !locateFlight.isPending { locateFlight.start() }
    }

    /// The whole world, without animation — on the first frame, so a locked
    /// map never flashes Paris first.
    func frameWorldIfNeeded() {
        guard needsWorldView, isGuestLocked, mapView.bounds.width > 0 else { return }
        needsWorldView = false
        canvas.setVisibleRect(.world, animated: false)
    }

    @objc func currentCountryChanged() {
        updateGuestLock(animated: true)
        updateLocationControls()
        // The country left behind closes again (decision 10): it no longer
        // stands selected as if it were open — unless its offer is up.
        if let selected = countryLayer.selectedCode, selected != locator?.currentCountry,
           countryAccess?.isUnlocked(selected) == false, presentedViewController == nil {
            countryLayer.select(nil)
        }
        locateFlight.update()
    }

    /// The device's first position (#3162): the arrow waiting for it goes.
    @objc func currentPlaceBecameKnown() {
        locateFlight.update()
    }

    /// The arrow waits for the first position; past `takingLonger` the wait
    /// ends and the viewer is told (the item's `LoadingClock`).
    private func waitForPlace(_ waiting: Bool) {
        locateItem.setWaiting(waiting) { [weak self] in
            guard let self else { return }
            locateFlight.cancel()
            Feedback.failure(Self.noFixMessage, from: self)
        }
    }

    static let noFixMessage = "Couldn't find where you are. Try again."

    /// Whether `pin`'s post is OPEN to the viewer: its country is unlocked (or
    /// there is nothing locked at all). A pin just offshore is its coast's
    /// (`CountryAtlas.territory(of:)`); one on the open sea is open; one in a
    /// disputed area opens once any of the area's neighbours is unlocked
    /// (#2772).
    ///
    /// A post in a locked country is still on the map — its country's markers
    /// wear its busiest posts, darkened under a lock — but it never opens.
    func isInUnlockedCountry(_ pin: MapPin) -> Bool {
        guard let countryAccess else { return true }
        return territory(of: pin).isOpen { countryAccess.isUnlocked($0) }
    }

    /// The country `pin`'s post stands in (ISO alpha-2), "" at sea or in a
    /// disputed area.
    func countryCode(of pin: MapPin) -> String {
        territory(of: pin).countryCode
    }

    /// Where `pin`'s post stands. Cached per post: the point-in-polygon walk
    /// is the expensive half of the question, and a reconcile asks it of
    /// every pin.
    func territory(of pin: MapPin) -> PostTerritory {
        if let cached = pinTerritories[pin.postID] { return cached }
        let coordinate = CLLocationCoordinate2D(latitude: pin.latitude, longitude: pin.longitude)
        let territory = CountryAtlas.shared.territory(of: coordinate)
        pinTerritories[pin.postID] = territory
        return territory
    }

    /// What `annotation`'s marker wears around its face: the lock of a
    /// locked country — see `MapMarkerDress`. A marker is a post and speaks
    /// for no place: the place dress (a city's or a country's flag border
    /// and badge) went with the hierarchy band (#2689), and its drawing
    /// after it (#2699).
    func dress(for annotation: any MapMarker) -> MapMarkerDress {
        guard let pin = (annotation as? MapAnnotation)?.pin else { return .neutral }
        return MapMarkerDress(isLocked: !isInUnlockedCountry(pin))
    }

    /// What a tap on a marker does: open its posts, or — for a locked
    /// country's — offer the country, or — for a locked disputed area's —
    /// nothing: no country to offer without picking a side (#2772). Pure, so
    /// the routing is pinned without a live map.
    enum MarkerTap: Equatable {
        case open
        case offer(countryCode: String)
        case closed
    }

    static func markerTap(for dress: MapMarkerDress, countryCode: String) -> MarkerTap {
        guard dress.isLocked else { return .open }
        return countryCode.isEmpty ? .closed : .offer(countryCode: countryCode)
    }

    func configureFilterBar() {
        barsStack.axis = .vertical
        barsStack.spacing = Spacing.xs
        barsStack.clipsToBounds = false
        view.addSubview(barsStack)
        barsStack.translatesAutoresizingMaskIntoConstraints = false
        // Pinned to the view's RAW bottom with a constant this screen owns, not to
        // `safeAreaLayoutGuide.bottomAnchor`. The safe area animates through a pop
        // — measured here climbing 34 -> 64 -> 76.33 before settling at 83 — and
        // anything tied to it rides that animation and then corrects, which showed
        // up as the bars landing at 741.67 and snapping to 735.00. `syncBarsPosition`
        // tracks the safe area only while nothing is flying, so the constant in
        // force during a gesture is always a resting measurement. The resting
        // geometry is unchanged: the safe-area bottom still sits above the floating
        // tab bar, which is what rests the pills directly over it.
        barsBottomConstraint = barsStack.bottomAnchor.constraint(
            equalTo: view.bottomAnchor, constant: -Spacing.sm
        )
        NSLayoutConstraint.activate([
            barsStack.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            barsStack.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            barsBottomConstraint,
            filterBar.heightAnchor.constraint(equalToConstant: MapFilterBarView.barHeight)
        ])
        barsStack.addArrangedSubview(locationControls)
        barsStack.addArrangedSubview(filterBar)
        locationControls.onTap = { [weak self] _ in self?.locateTapped() }
        configureRow()
    }
}
