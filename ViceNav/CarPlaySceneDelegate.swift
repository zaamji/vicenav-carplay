import UIKit
import CarPlay
import CoreLocation
import MapKit
import GoogleMaps

final class CarPlaySceneDelegate: UIResponder, CPTemplateApplicationSceneDelegate {
    private var interfaceController: CPInterfaceController?
    private var carWindow: CPWindow?
    private var mapTemplate: CPMapTemplate?
    private var mapViewController: ViceGoogleCarPlayMapViewController?
    private var navigationSession: CPNavigationSession?

    func templateApplicationScene(
        _ templateApplicationScene: CPTemplateApplicationScene,
        didConnect interfaceController: CPInterfaceController,
        to window: CPWindow
    ) {
        self.interfaceController = interfaceController
        self.carWindow = window

        let mapVC = ViceGoogleCarPlayMapViewController()
        self.mapViewController = mapVC
        window.rootViewController = mapVC
        window.makeKeyAndVisible()

        let template = CPMapTemplate()
        template.mapDelegate = self
        template.guidanceBackgroundColor = UIColor(hex: "#0D0C16")

        let searchBtn = CPBarButton(title: "Search") { [weak self] _ in
            self?.presentCarPlaySearch()
        }
        let tiltBtn = CPBarButton(title: "3D Tilt") { [weak self] _ in
            self?.mapViewController?.toggleCameraPitch()
        }
        let recenterBtn = CPBarButton(title: "Follow") { [weak self] _ in
            self?.mapViewController?.recenterOnDriver()
        }
        let endRouteBtn = CPBarButton(title: "Clear") { _ in
            NavigationEngine.shared.clearRoute()
        }

        template.leadingNavigationBarButtons = [searchBtn, tiltBtn]
        template.trailingNavigationBarButtons = [recenterBtn, endRouteBtn]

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

        template.mapButtons = [panBtn, zoomInBtn, zoomOutBtn]

        self.mapTemplate = template
        interfaceController.setRootTemplate(template, animated: true, completion: nil)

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

    @objc private func handleNavigationUpdate() {
        DispatchQueue.main.async { [weak self] in
            guard let self = self, let mapTemplate = self.mapTemplate else { return }
            self.navigationSession?.finishTrip()
            self.navigationSession = nil

            guard let trip = NavigationEngine.shared.currentCarPlayTrip else { return }
            let session = mapTemplate.startNavigationSession(for: trip)
            self.navigationSession = session
            if let upcoming = NavigationEngine.shared.upcomingManeuver {
                session.upcomingManeuvers = [upcoming]
            }
        }
    }
}

extension CarPlaySceneDelegate: CPMapTemplateDelegate {
    func mapTemplate(_ mapTemplate: CPMapTemplate, panWith direction: CPMapTemplate.PanDirection) {
        mapViewController?.pan(direction: direction)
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
            NavigationEngine.shared.calculateRoute(to: mapItem) { [weak self] _ in
                DispatchQueue.main.async {
                    self?.interfaceController?.popToRootTemplate(animated: true, completion: nil)
                    self?.mapViewController?.recenterOnDriver()
                    completionHandler()
                }
            }
        } else {
            completionHandler()
        }
    }
}

final class ViceGoogleCarPlayMapViewController: UIViewController {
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
            ?? CLLocationCoordinate2D(latitude: 25.7745, longitude: -80.1302)

        if AppDelegate.hasConfiguredGoogleMapsKey {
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
        } else {
            let notice = UILabel()
            notice.translatesAutoresizingMaskIntoConstraints = false
            notice.numberOfLines = 0
            notice.textAlignment = .center
            notice.font = .monospacedSystemFont(ofSize: 14, weight: .semibold)
            notice.textColor = .white
            notice.text = "Missing GMSApiKey in Info.plist.\nAdd GOOGLE_MAPS_IOS_API_KEY in GitHub Secrets."
            view.addSubview(notice)
            NSLayoutConstraint.activate([
                notice.centerXAnchor.constraint(equalTo: view.centerXAnchor),
                notice.centerYAnchor.constraint(equalTo: view.centerYAnchor),
                notice.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 24),
                notice.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -24)
            ])
        }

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

    func adjustZoom(delta: Float) {
        guard let mapView = mapView else { return }
        let current = mapView.camera
        let nextZoom = max(3.0, min(20.0, current.zoom + delta))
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

    @objc private func syncRouteLayer() {
        guard let mapView = mapView else { return }
        activePolylines.forEach { $0.map = nil }
        let coords = NavigationEngine.shared.activeCoordinates
        activePolylines = ViceGoogleRouteOverlay.apply(
            to: mapView,
            coordinates: coords
        )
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

        radarHUD.update(speed: displaySpeed, unit: "KM/H", streetName: street)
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
