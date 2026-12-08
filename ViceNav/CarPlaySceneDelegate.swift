import UIKit
import CarPlay
import CoreLocation
import MapKit
import MapLibre
import GoogleMaps

protocol ViceCarPlayMapControlling: UIViewController {
    func recenterOnDriver()
    func toggleCameraPitch()
    func adjustZoom(delta: Double)
    func pan(direction: CPMapTemplate.PanDirection)
    func fitActiveRouteOverview()
}

final class CarPlaySceneDelegate: UIResponder, CPTemplateApplicationSceneDelegate {
    private var interfaceController: CPInterfaceController?
    private var carWindow: CPWindow?
    private var mapTemplate: CPMapTemplate?
    private var mapViewController: ViceCarPlayMapControlling?
    private var navigationSession: CPNavigationSession?

    func templateApplicationScene(
        _ templateApplicationScene: CPTemplateApplicationScene,
        didConnect interfaceController: CPInterfaceController,
        to window: CPWindow
    ) {
        self.interfaceController = interfaceController
        self.carWindow = window

        let mapVC: ViceCarPlayMapControlling = AppDelegate.hasConfiguredGoogleMapsKey
            ? ViceGoogleCarPlayMapViewController()
            : ViceCarPlayMapViewController()
        self.mapViewController = mapVC
        window.rootViewController = mapVC
        window.makeKeyAndVisible()

        let template = CPMapTemplate()
        template.mapDelegate = self
        template.guidanceBackgroundColor = UIColor(hex: "#0D0C16")

        let searchBtn = CPBarButton(title: "Search") { [weak self] _ in
            self?.presentCarPlaySearch()
        }
        let nearbyBtn = CPBarButton(title: "Places") { [weak self] _ in
            self?.presentNearbyCategories()
        }
        let recenterBtn = CPBarButton(title: "Follow") { [weak self] _ in
            self?.mapViewController?.recenterOnDriver()
        }
        let clearBtn = CPBarButton(title: "Clear") { [weak self] _ in
            self?.mapTemplate?.hideTripPreviews()
            NavigationEngine.shared.clearRoute()
        }

        template.leadingNavigationBarButtons = [searchBtn, nearbyBtn]
        template.trailingNavigationBarButtons = [recenterBtn, clearBtn]

        let panBtn = CPMapButton { [weak self] _ in
            self?.mapTemplate?.showPanningInterface(animated: true)
        }
        panBtn.image = UIImage(systemName: "hand.draw.fill")

        let zoomInBtn = CPMapButton { [weak self] _ in
            self?.mapViewController?.adjustZoom(delta: 1.0)
        }
        zoomInBtn.image = UIImage(systemName: "plus.magnifyingglass")

        let zoomOutBtn = CPMapButton { [weak self] _ in
            self?.mapViewController?.adjustZoom(delta: -1.0)
        }
        zoomOutBtn.image = UIImage(systemName: "minus.magnifyingglass")

        let tiltBtn = CPMapButton { [weak self] _ in
            self?.mapViewController?.toggleCameraPitch()
        }
        tiltBtn.image = UIImage(systemName: "cube.fill")

        template.mapButtons = [panBtn, zoomInBtn, zoomOutBtn, tiltBtn]

        self.mapTemplate = template
        interfaceController.setRootTemplate(template, animated: true, completion: nil)

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleTripPreviewReady),
            name: .viceTripPreviewReady,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleNavigationUpdate),
            name: .viceRouteDidUpdate,
            object: nil
        )
    }

    func templateApplicationScene(
        _ templateApplicationScene: CPTemplateApplicationScene,
        didDisconnect interfaceController: CPInterfaceController,
        from window: CPWindow
    ) {
        NotificationCenter.default.removeObserver(self)
        self.navigationSession?.finishTrip()
        self.navigationSession = nil
        self.carWindow = nil
        self.interfaceController = nil
    }

    private func presentCarPlaySearch() {
        let searchTemplate = CPSearchTemplate()
        searchTemplate.delegate = self
        interfaceController?.pushTemplate(searchTemplate, animated: true, completion: nil)
    }

    private func presentNearbyCategories() {
        let categories: [(String, String, String)] = [
            ("Gas Stations", "Stations-service à proximité", "Fuel station"),
            ("Parking", "Parkings publics", "Parking"),
            ("Coffee & Food", "Cafés et restauration rapide", "Coffee"),
            ("Supermarket", "Supermarchés", "Supermarket")
        ]
        let items: [CPListItem] = categories.map { title, detail, query in
            let item = CPListItem(text: title, detailText: detail)
            item.handler = { [weak self] _, completion in
                NavigationEngine.shared.searchPlaces(query: query) { found in
                    DispatchQueue.main.async {
                        self?.pushPlacesResultList(title: title, items: found)
                        completion()
                    }
                }
            }
            return item
        }
        let list = CPListTemplate(title: "Places Nearby", sections: [CPListSection(items: items)])
        interfaceController?.pushTemplate(list, animated: true, completion: nil)
    }

    private func pushPlacesResultList(title: String, items: [MKMapItem]) {
        let listItems: [CPListItem] = items.prefix(8).map { mapItem in
            let subtitle = [mapItem.placemark.thoroughfare, mapItem.placemark.locality]
                .compactMap { $0 }
                .joined(separator: ", ")
            let item = CPListItem(text: mapItem.name ?? title, detailText: subtitle)
            item.handler = { [weak self] _, completion in
                NavigationEngine.shared.calculateRoute(to: mapItem, previewOnly: true) { _ in
                    DispatchQueue.main.async {
                        self?.interfaceController?.popToRootTemplate(animated: true, completion: nil)
                        completion()
                    }
                }
            }
            return item
        }
        let section = CPListSection(items: listItems)
        let template = CPListTemplate(title: title, sections: [section])
        interfaceController?.pushTemplate(template, animated: true, completion: nil)
    }

    @objc private func handleTripPreviewReady() {
        DispatchQueue.main.async { [weak self] in
            guard let self = self,
                  let mapTemplate = self.mapTemplate,
                  let trip = NavigationEngine.shared.currentCarPlayTrip else { return }
            self.navigationSession?.finishTrip()
            self.navigationSession = nil
            let textConfig = CPTripPreviewTextConfiguration(
                startButtonTitle: "Go",
                additionalRoutesButtonTitle: "Routes",
                overviewButtonTitle: "Overview"
            )
            mapTemplate.showTripPreviews([trip], selectedTrip: trip, textConfiguration: textConfig)
            self.mapViewController?.fitActiveRouteOverview()
        }
    }

    @objc private func handleNavigationUpdate() {
        DispatchQueue.main.async { [weak self] in
            guard let self = self, let mapTemplate = self.mapTemplate else { return }
            guard let trip = NavigationEngine.shared.currentCarPlayTrip else {
                self.navigationSession?.finishTrip()
                self.navigationSession = nil
                mapTemplate.hideTripPreviews()
                return
            }

            if self.navigationSession == nil {
                mapTemplate.hideTripPreviews()
                let session = mapTemplate.startNavigationSession(for: trip)
                self.navigationSession = session
                self.mapViewController?.recenterOnDriver()
            }

            if let upcoming = NavigationEngine.shared.upcomingManeuver {
                self.navigationSession?.upcomingManeuvers = [upcoming]
                if let est = NavigationEngine.shared.stepTravelEstimates {
                    self.navigationSession?.updateEstimates(est, for: upcoming)
                }
            }
            if let tripEst = NavigationEngine.shared.tripTravelEstimates {
                mapTemplate.updateEstimates(tripEst, for: trip)
            }
        }
    }
}

extension CarPlaySceneDelegate: CPMapTemplateDelegate {
    func mapTemplate(_ mapTemplate: CPMapTemplate, panWith direction: CPMapTemplate.PanDirection) {
        mapViewController?.pan(direction: direction)
    }

    func mapTemplate(_ mapTemplate: CPMapTemplate, selectedPreviewFor trip: CPTrip, using routeChoice: CPRouteChoice) {
        NavigationEngine.shared.selectPreviewChoice(routeChoice)
        mapViewController?.fitActiveRouteOverview()
    }

    func mapTemplate(_ mapTemplate: CPMapTemplate, startedTrip trip: CPTrip, using routeChoice: CPRouteChoice) {
        NavigationEngine.shared.confirmActiveTripChoice(routeChoice)
        mapTemplate.hideTripPreviews()
        self.navigationSession?.finishTrip()
        let session = mapTemplate.startNavigationSession(for: trip)
        self.navigationSession = session
        if let upcoming = NavigationEngine.shared.upcomingManeuver {
            session.upcomingManeuvers = [upcoming]
        }
        mapViewController?.recenterOnDriver()
    }
}

extension CarPlaySceneDelegate: CPSearchTemplateDelegate {
    func searchTemplate(
        _ searchTemplate: CPSearchTemplate,
        updatedSearchText searchText: String,
        completionHandler: @escaping ([CPListItem]) -> Void
    ) {
        let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2 else {
            completionHandler([])
            return
        }
        NavigationEngine.shared.searchPlaces(query: trimmed) { items in
            let listItems = items.prefix(8).map { mapItem -> CPListItem in
                let subtitle = [mapItem.placemark.thoroughfare, mapItem.placemark.locality]
                    .compactMap { $0 }
                    .joined(separator: ", ")
                let item = CPListItem(text: mapItem.name ?? trimmed, detailText: subtitle)
                item.userInfo = mapItem
                return item
            }
            DispatchQueue.main.async {
                completionHandler(listItems)
            }
        }
    }

    func searchTemplate(
        _ searchTemplate: CPSearchTemplate,
        selectedResult item: CPListItem,
        completionHandler: @escaping () -> Void
    ) {
        if let mapItem = item.userInfo as? MKMapItem {
            NavigationEngine.shared.calculateRoute(to: mapItem, previewOnly: true) { [weak self] _ in
                DispatchQueue.main.async {
                    self?.interfaceController?.popToRootTemplate(animated: true, completion: nil)
                    completionHandler()
                }
            }
        } else {
            completionHandler()
        }
    }
}

final class ViceCarPlayMapViewController: UIViewController, MLNMapViewDelegate, ViceCarPlayMapControlling {
    private var mapView: MLNMapView!
    private var radarHUD: ViceRadarHUDView!
    private var destinationAnnotation: MLNPointAnnotation?
    private var isTilted = true
    private var hasCenteredOnUser = false

    override func viewDidLoad() {
        super.viewDidLoad()

        let styleURL = Bundle.main.url(forResource: "vice_style", withExtension: "json")
        mapView = MLNMapView(frame: view.bounds, styleURL: styleURL)
        mapView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        mapView.delegate = self
        mapView.showsUserLocation = true
        mapView.userTrackingMode = .followWithCourse
        mapView.compassView.isHidden = true
        mapView.logoView.isHidden = true
        mapView.attributionButton.isHidden = true

        if let initialCoord = NavigationEngine.shared.lastLocation?.coordinate {
            hasCenteredOnUser = true
            mapView.setCenter(initialCoord, zoomLevel: 16.6, animated: false)
        } else {
            mapView.setCenter(CLLocationCoordinate2D(latitude: 48.8566, longitude: 2.3522), zoomLevel: 16.6, animated: false)
        }

        let camera = mapView.camera
        camera.pitch = 58
        mapView.setCamera(camera, animated: false)

        view.addSubview(mapView)

        radarHUD = ViceRadarHUDView(frame: view.bounds)
        radarHUD.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(radarHUD)

        NSLayoutConstraint.activate([
            radarHUD.topAnchor.constraint(equalTo: view.topAnchor),
            radarHUD.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            radarHUD.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            radarHUD.trailingAnchor.constraint(equalTo: view.trailingAnchor)
        ])

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(updateTelemetry(_:)),
            name: .viceTelemetryDidUpdate,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(syncRouteLayer),
            name: .viceRouteDidUpdate,
            object: nil
        )
    }

    func recenterOnDriver() {
        mapView.userTrackingMode = .followWithCourse
        let camera = mapView.camera
        camera.pitch = isTilted ? 58 : 0
        mapView.setCamera(camera, animated: true)
    }

    func toggleCameraPitch() {
        isTilted.toggle()
        let camera = mapView.camera
        camera.pitch = isTilted ? 58 : 0
        mapView.setCamera(camera, animated: true)
    }

    func adjustZoom(delta: Double) {
        let nextZoom = max(3.0, min(20.0, mapView.zoomLevel + delta))
        mapView.setZoomLevel(nextZoom, animated: true)
    }

    func pan(direction: CPMapTemplate.PanDirection) {
        mapView.userTrackingMode = .none
        var offset = CGPoint.zero
        let step: CGFloat = 110
        if direction.contains(.left) { offset.x = -step }
        if direction.contains(.right) { offset.x = step }
        if direction.contains(.up) { offset.y = -step }
        if direction.contains(.down) { offset.y = step }

        let centerPoint = CGPoint(x: mapView.bounds.midX + offset.x, y: mapView.bounds.midY + offset.y)
        let coord = mapView.convert(centerPoint, toCoordinateFrom: mapView)
        mapView.setCenter(coord, animated: true)
    }

    func fitActiveRouteOverview() {
        let coords = NavigationEngine.shared.activeCoordinates
        guard coords.count >= 2 else { return }
        mapView.userTrackingMode = .none
        var mutable = coords
        let polyline = MLNPolyline(coordinates: &mutable, count: UInt(mutable.count))
        let padding = UIEdgeInsets(top: 48, left: 48, bottom: 48, right: 48)
        mapView.setVisibleCoordinates(&mutable, count: UInt(mutable.count), edgePadding: padding, animated: true)
        _ = polyline
    }

    func mapView(_ mapView: MLNMapView, didFinishLoading style: MLNStyle) {
        syncRouteLayer()
    }

    func mapView(_ mapView: MLNMapView, viewFor annotation: MLNAnnotation) -> MLNAnnotationView? {
        if annotation is MLNUserLocation {
            return VicePlayerPuckView(
                reuseIdentifier: "VicePlayerPuck",
                arrowColor: UIColor(hex: "#00F0FF"),
                accentColor: UIColor(hex: "#FF3D8B")
            )
        }
        return ViceDestinationAnnotationView(
            reuseIdentifier: "ViceDestinationBlip",
            accentColor: UIColor(hex: "#FF3D8B"),
            routeColor: UIColor(hex: "#00F0FF")
        )
    }

    @objc private func syncRouteLayer() {
        guard let style = mapView.style else { return }
        let coords = NavigationEngine.shared.activeCoordinates
        ViceRouteOverlay.apply(to: style, coordinates: coords)
        if let existingDest = destinationAnnotation {
            mapView.removeAnnotation(existingDest)
            destinationAnnotation = nil
        }
        if let endCoord = coords.last {
            let point = MLNPointAnnotation()
            point.coordinate = endCoord
            point.title = "Destination"
            mapView.addAnnotation(point)
            destinationAnnotation = point
        }
    }

    @objc private func updateTelemetry(_ notification: Notification) {
        guard let speedMps = notification.userInfo?["speed"] as? Double,
              let street = notification.userInfo?["street"] as? String else { return }

        if !hasCenteredOnUser,
           let lat = notification.userInfo?["lat"] as? Double,
           let lng = notification.userInfo?["lng"] as? Double {
            hasCenteredOnUser = true
            mapView.setCenter(CLLocationCoordinate2D(latitude: lat, longitude: lng), zoomLevel: 16.6, animated: false)
            mapView.userTrackingMode = .followWithCourse
        }

        let displaySpeed: Int
        if "KM/H" == "MPH" {
            displaySpeed = max(0, Int(round(speedMps * 2.23694)))
        } else {
            displaySpeed = max(0, Int(round(speedMps * 3.6)))
        }

        let remSec = notification.userInfo?["remainingSeconds"] as? Double
        let remMeters = notification.userInfo?["remainingMeters"] as? Double
        radarHUD.update(
            speed: displaySpeed,
            unit: "KM/H",
            streetName: street,
            remainingSeconds: remSec,
            remainingMeters: remMeters
        )

        if mapView.userTrackingMode == .followWithCourse {
            let targetZoom: Double = speedMps > 20 ? 15.2 : 16.6
            mapView.setZoomLevel(targetZoom, animated: true)
        }
    }
}

enum ViceRouteOverlay {
    static let sourceID = "vice-route-source"
    static let casingLayerID = "vice-route-casing"
    static let lineLayerID = "vice-route-line"

    static func apply(to style: MLNStyle, coordinates: [CLLocationCoordinate2D]) {
        if let existingCasing = style.layer(withIdentifier: casingLayerID) {
            style.removeLayer(existingCasing)
        }
        if let existingLine = style.layer(withIdentifier: lineLayerID) {
            style.removeLayer(existingLine)
        }
        if let existingSource = style.source(withIdentifier: sourceID) {
            style.removeSource(existingSource)
        }
        guard coordinates.count >= 2 else { return }

        var coords = coordinates
        let polyline = MLNPolylineFeature(coordinates: &coords, count: UInt(coords.count))
        let source = MLNShapeSource(identifier: sourceID, shape: polyline, options: nil)
        style.addSource(source)

        let casing = MLNLineStyleLayer(identifier: casingLayerID, source: source)
        casing.lineColor = NSExpression(forConstantValue: UIColor(hex: "#FF2E88"))
        casing.lineWidth = NSExpression(forConstantValue: 11)
        casing.lineCap = NSExpression(forConstantValue: "round")
        casing.lineJoin = NSExpression(forConstantValue: "round")
        style.addLayer(casing)

        let line = MLNLineStyleLayer(identifier: lineLayerID, source: source)
        line.lineColor = NSExpression(forConstantValue: UIColor(hex: "#00F0FF"))
        line.lineWidth = NSExpression(forConstantValue: 6.5)
        line.lineCap = NSExpression(forConstantValue: "round")
        line.lineJoin = NSExpression(forConstantValue: "round")
        style.addLayer(line)
    }
}

final class ViceGoogleCarPlayMapViewController: UIViewController, ViceCarPlayMapControlling {
    private var mapView: GMSMapView?
    private var radarHUD: ViceRadarHUDView!
    private var activePolylines: [GMSPolyline] = []
    private var playerMarker: GMSMarker?
    private var destinationMarker: GMSMarker?
    private var isTilted = true
    private var isFollowing = true

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(hex: "#0D0C16")

        let startCoord = NavigationEngine.shared.lastLocation?.coordinate
            ?? CLLocationCoordinate2D(latitude: 48.8566, longitude: 2.3522)

        let camera = GMSCameraPosition(
            latitude: startCoord.latitude,
            longitude: startCoord.longitude,
            zoom: Float(16.6),
            bearing: 0,
            viewingAngle: 58
        )
        let options = GMSMapViewOptions()
        options.camera = camera
        options.frame = view.bounds

        let gmsMap = GMSMapView(options: options)
        gmsMap.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        gmsMap.isBuildingsEnabled = true
        gmsMap.settings.compassButton = false
        gmsMap.settings.myLocationButton = false

        if let styleURL = Bundle.main.url(forResource: "google_vice_style", withExtension: "json") {
            gmsMap.mapStyle = try? GMSMapStyle(contentsOfFileURL: styleURL)
        }
        view.addSubview(gmsMap)
        self.mapView = gmsMap

        let marker = GMSMarker(position: startCoord)
        marker.icon = VicePlayerArrowRenderer.image(
            arrowColor: UIColor(hex: "#00F0FF"),
            accentColor: UIColor(hex: "#FF3D8B")
        )
        marker.groundAnchor = CGPoint(x: 0.5, y: 0.5)
        marker.isFlat = true
        marker.map = gmsMap
        self.playerMarker = marker

        radarHUD = ViceRadarHUDView(frame: view.bounds)
        radarHUD.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(radarHUD)

        NSLayoutConstraint.activate([
            radarHUD.topAnchor.constraint(equalTo: view.topAnchor),
            radarHUD.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            radarHUD.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            radarHUD.trailingAnchor.constraint(equalTo: view.trailingAnchor)
        ])

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(updateTelemetry(_:)),
            name: .viceTelemetryDidUpdate,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(syncRouteLayer),
            name: .viceRouteDidUpdate,
            object: nil
        )
    }

    func recenterOnDriver() {
        isFollowing = true
        guard let mapView = mapView else { return }
        if let coord = playerMarker?.position {
            let camera = GMSCameraPosition(
                latitude: coord.latitude,
                longitude: coord.longitude,
                zoom: Float(16.6),
                bearing: playerMarker?.rotation ?? 0,
                viewingAngle: isTilted ? 58 : 0
            )
            mapView.animate(to: camera)
        }
    }

    func toggleCameraPitch() {
        isTilted.toggle()
        guard let mapView = mapView else { return }
        let current = mapView.camera
        let updated = GMSCameraPosition(
            latitude: current.target.latitude,
            longitude: current.target.longitude,
            zoom: current.zoom,
            bearing: current.bearing,
            viewingAngle: isTilted ? 58 : 0
        )
        mapView.animate(to: updated)
    }

    func adjustZoom(delta: Double) {
        guard let mapView = mapView else { return }
        let current = mapView.camera
        let nextZoom = max(3.0, min(20.0, current.zoom + Float(delta)))
        let updated = GMSCameraPosition(
            latitude: current.target.latitude,
            longitude: current.target.longitude,
            zoom: nextZoom,
            bearing: current.bearing,
            viewingAngle: current.viewingAngle
        )
        mapView.animate(to: updated)
    }

    func pan(direction: CPMapTemplate.PanDirection) {
        isFollowing = false
        guard let mapView = mapView else { return }
        var dx: CGFloat = 0
        var dy: CGFloat = 0
        if direction.contains(.left) { dx = -120 }
        if direction.contains(.right) { dx = 120 }
        if direction.contains(.up) { dy = -120 }
        if direction.contains(.down) { dy = 120 }
        mapView.animate(with: GMSCameraUpdate.scrollBy(x: dx, y: dy))
    }

    func fitActiveRouteOverview() {
        let coords = NavigationEngine.shared.activeCoordinates
        guard let mapView = mapView, coords.count >= 2 else { return }
        isFollowing = false
        var bounds = GMSCoordinateBounds()
        coords.forEach { bounds = bounds.includingCoordinate($0) }
        mapView.animate(with: GMSCameraUpdate.fit(bounds, withPadding: 64))
    }

    @objc private func syncRouteLayer() {
        guard let mapView = mapView else { return }
        activePolylines.forEach { $0.map = nil }
        let coords = NavigationEngine.shared.activeCoordinates
        activePolylines = ViceGoogleRouteOverlay.apply(to: mapView, coordinates: coords)
        destinationMarker?.map = nil
        if let endCoord = coords.last {
            let dest = GMSMarker(position: endCoord)
            dest.icon = VicePlayerArrowRenderer.destinationImage(
                accentColor: UIColor(hex: "#FF3D8B"),
                routeColor: UIColor(hex: "#00F0FF")
            )
            dest.groundAnchor = CGPoint(x: 0.5, y: 0.85)
            dest.zIndex = 20
            dest.map = mapView
            destinationMarker = dest
        } else {
            destinationMarker = nil
        }
    }

    @objc private func updateTelemetry(_ notification: Notification) {
        guard let speedMps = notification.userInfo?["speed"] as? Double,
              let street = notification.userInfo?["street"] as? String else { return }

        if let mapView = mapView,
           let lat = notification.userInfo?["lat"] as? Double,
           let lng = notification.userInfo?["lng"] as? Double {
            let coord = CLLocationCoordinate2D(latitude: lat, longitude: lng)
            let course = max(0, notification.userInfo?["course"] as? Double ?? 0)
            playerMarker?.position = coord
            playerMarker?.rotation = course

            if isFollowing {
                let targetZoom: Float = speedMps > 20 ? Float(15.2) : Float(16.6)
                let camera = GMSCameraPosition(
                    latitude: coord.latitude,
                    longitude: coord.longitude,
                    zoom: targetZoom,
                    bearing: course,
                    viewingAngle: isTilted ? 58 : 0
                )
                mapView.animate(to: camera)
            }
        }

        let displaySpeed: Int
        if "KM/H" == "MPH" {
            displaySpeed = max(0, Int(round(speedMps * 2.23694)))
        } else {
            displaySpeed = max(0, Int(round(speedMps * 3.6)))
        }

        let remSec = notification.userInfo?["remainingSeconds"] as? Double
        let remMeters = notification.userInfo?["remainingMeters"] as? Double
        radarHUD.update(
            speed: displaySpeed,
            unit: "KM/H",
            streetName: street,
            remainingSeconds: remSec,
            remainingMeters: remMeters
        )
    }
}

enum ViceGoogleRouteOverlay {
    static func apply(to mapView: GMSMapView, coordinates: [CLLocationCoordinate2D]) -> [GMSPolyline] {
        guard coordinates.count >= 2 else { return [] }
        let path = GMSMutablePath()
        coordinates.forEach { path.add($0) }

        let casing = GMSPolyline(path: path)
        casing.strokeColor = UIColor(hex: "#FF2E88")
        casing.strokeWidth = 12
        casing.zIndex = 10
        casing.map = mapView

        let line = GMSPolyline(path: path)
        line.strokeColor = UIColor(hex: "#00F0FF")
        line.strokeWidth = 6.5
        line.zIndex = 11
        line.map = mapView

        return [casing, line]
    }
}
