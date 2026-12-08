import UIKit
import CoreLocation
import MapKit
import MapLibre
import GoogleMaps

final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(
        _ scene: UIScene,
        willConnectTo session: UISceneSession,
        options connectionOptions: UIScene.ConnectionOptions
    ) {
        guard let windowScene = scene as? UIWindowScene else { return }
        let window = UIWindow(windowScene: windowScene)
        window.rootViewController = PhoneCompanionViewController()
        window.makeKeyAndVisible()
        self.window = window
    }
}

final class PhoneCompanionViewController: UIViewController, UISearchBarDelegate, UITableViewDataSource, UITableViewDelegate, MLNMapViewDelegate, GMSMapViewDelegate {
    private var mapLibreView: MLNMapView?
    private var googleMapView: GMSMapView?
    private var googlePolylines: [GMSPolyline] = []
    private var googleDestMarker: GMSMarker?
    private var mlDestAnnotation: MLNPointAnnotation?

    // Top turn maneuver banner (IMG_3108 style)
    private let turnBanner = UIView()
    private let turnIconView = UIImageView()
    private let turnDistanceLabel = UILabel()
    private let turnStreetLabel = UILabel()

    // Right-side floating circular controls (IMG_3107 / IMG_3108 style)
    private let toggle3DButton = UIButton(type: .system)
    private let recenterButton = UIButton(type: .system)
    private var isTilted = true

    // Bottom frosted dock ("Où aller ?" + live ETA + Stop)
    private let bottomDock = UIView()
    private let etaRow = UIView()
    private let etaArrivalLabel = UILabel()
    private let etaMinutesLabel = UILabel()
    private let etaDistanceLabel = UILabel()
    private let clearRouteButton = UIButton(type: .system)
    private let searchBar = UISearchBar()
    private let resultsTable = UITableView()
    private var dockBottomConstraint: NSLayoutConstraint?

    private var suggestions: [MKMapItem] = []
    private var searchTask: DispatchWorkItem?
    private var hasCenteredOnUser = false

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(hex: "#262238")

        let startCoord = NavigationEngine.shared.lastLocation?.coordinate
            ?? CLLocationCoordinate2D(latitude: 48.8566, longitude: 2.3522)
        if NavigationEngine.shared.lastLocation != nil {
            hasCenteredOnUser = true
        }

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
            gmsMap.delegate = self
            gmsMap.isMyLocationEnabled = true
            gmsMap.isBuildingsEnabled = true
            if let styleURL = Bundle.main.url(forResource: "google_vice_style", withExtension: "json") {
                gmsMap.mapStyle = try? GMSMapStyle(contentsOfFileURL: styleURL)
            }
            view.addSubview(gmsMap)
            self.googleMapView = gmsMap
        } else {
            setupMapLibre(initialCoord: startCoord)
        }

        setupFloatingHUD()

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(syncRouteLayer),
            name: .viceRouteDidUpdate,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleTelemetry(_:)),
            name: .viceTelemetryDidUpdate,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleKeyboardWillChange(_:)),
            name: UIResponder.keyboardWillChangeFrameNotification,
            object: nil
        )
    }

    private func setupMapLibre(initialCoord: CLLocationCoordinate2D) {
        let styleURL = Bundle.main.url(forResource: "vice_style", withExtension: "json")
        let mlMap = MLNMapView(frame: view.bounds, styleURL: styleURL)
        mlMap.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        mlMap.delegate = self
        mlMap.showsUserLocation = true
        mlMap.userTrackingMode = .followWithCourse
        mlMap.compassView.isHidden = true
        mlMap.logoView.isHidden = true
        mlMap.attributionButton.isHidden = true
        mlMap.setCenter(initialCoord, zoomLevel: 16.6, animated: false)
        let cam = mlMap.camera
        cam.pitch = 58
        mlMap.setCamera(cam, animated: false)

        let tap = UITapGestureRecognizer(target: self, action: #selector(handleMapTap(_:)))
        mlMap.addGestureRecognizer(tap)

        view.addSubview(mlMap)
        self.mapLibreView = mlMap
    }

    private func setupFloatingHUD() {
        let hudColor = UIColor(hex: "#0D0C16").withAlphaComponent(0.90)
        let strokeColor = UIColor.white.withAlphaComponent(0.14).cgColor

        // Top Maneuver Card (shown when routing)
        turnBanner.translatesAutoresizingMaskIntoConstraints = false
        turnBanner.backgroundColor = hudColor
        turnBanner.layer.cornerRadius = 18
        turnBanner.layer.borderWidth = 1
        turnBanner.layer.borderColor = strokeColor
        turnBanner.isHidden = true
        view.addSubview(turnBanner)

        turnIconView.translatesAutoresizingMaskIntoConstraints = false
        turnIconView.image = UIImage(systemName: "arrow.turn.up.right")
        turnIconView.tintColor = .white
        turnIconView.contentMode = .scaleAspectFit
        turnBanner.addSubview(turnIconView)

        turnDistanceLabel.translatesAutoresizingMaskIntoConstraints = false
        turnDistanceLabel.font = .monospacedDigitSystemFont(ofSize: 13, weight: .semibold)
        turnDistanceLabel.textColor = UIColor.white.withAlphaComponent(0.75)
        turnBanner.addSubview(turnDistanceLabel)

        turnStreetLabel.translatesAutoresizingMaskIntoConstraints = false
        turnStreetLabel.font = .systemFont(ofSize: 18, weight: .bold)
        turnStreetLabel.textColor = .white
        turnStreetLabel.lineBreakMode = .byTruncatingTail
        turnBanner.addSubview(turnStreetLabel)

        // Right-side Circular 3D & Recenter Buttons
        var btn3DCfg = UIButton.Configuration.filled()
        btn3DCfg.title = isTilted ? "3D" : "2D"
        btn3DCfg.baseBackgroundColor = hudColor
        btn3DCfg.baseForegroundColor = .white
        btn3DCfg.cornerStyle = .capsule
        btn3DCfg.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
            var out = incoming
            out.font = UIFont.systemFont(ofSize: 13, weight: .bold)
            return out
        }
        toggle3DButton.translatesAutoresizingMaskIntoConstraints = false
        toggle3DButton.configuration = btn3DCfg
        toggle3DButton.layer.borderWidth = 1
        toggle3DButton.layer.borderColor = strokeColor
        toggle3DButton.layer.cornerRadius = 22
        toggle3DButton.addTarget(self, action: #selector(handleToggle3D), for: .touchUpInside)
        view.addSubview(toggle3DButton)

        var recenterCfg = UIButton.Configuration.filled()
        recenterCfg.image = UIImage(systemName: "location.fill")
        recenterCfg.baseBackgroundColor = hudColor
        recenterCfg.baseForegroundColor = .white
        recenterCfg.cornerStyle = .capsule
        recenterButton.translatesAutoresizingMaskIntoConstraints = false
        recenterButton.configuration = recenterCfg
        recenterButton.layer.borderWidth = 1
        recenterButton.layer.borderColor = strokeColor
        recenterButton.layer.cornerRadius = 22
        recenterButton.addTarget(self, action: #selector(handleRecenter), for: .touchUpInside)
        view.addSubview(recenterButton)

        // Autocomplete Dropdown Table (anchors above bottomDock)
        resultsTable.translatesAutoresizingMaskIntoConstraints = false
        resultsTable.dataSource = self
        resultsTable.delegate = self
        resultsTable.backgroundColor = UIColor(hex: "#0D0C16").withAlphaComponent(0.96)
        resultsTable.layer.cornerRadius = 16
        resultsTable.layer.borderWidth = 1
        resultsTable.layer.borderColor = strokeColor
        resultsTable.separatorColor = UIColor.white.withAlphaComponent(0.1)
        resultsTable.isHidden = true
        view.addSubview(resultsTable)

        // Bottom Frosted Dock ("Où aller ?" + live ETA)
        bottomDock.translatesAutoresizingMaskIntoConstraints = false
        bottomDock.backgroundColor = hudColor
        bottomDock.layer.cornerRadius = 22
        bottomDock.layer.borderWidth = 1
        bottomDock.layer.borderColor = strokeColor
        view.addSubview(bottomDock)

        etaRow.translatesAutoresizingMaskIntoConstraints = false
        etaRow.isHidden = true

        etaArrivalLabel.translatesAutoresizingMaskIntoConstraints = false
        etaArrivalLabel.font = .monospacedDigitSystemFont(ofSize: 18, weight: .bold)
        etaArrivalLabel.textColor = .white

        etaMinutesLabel.translatesAutoresizingMaskIntoConstraints = false
        etaMinutesLabel.font = .monospacedDigitSystemFont(ofSize: 13, weight: .semibold)
        etaMinutesLabel.textColor = UIColor.white.withAlphaComponent(0.8)

        etaDistanceLabel.translatesAutoresizingMaskIntoConstraints = false
        etaDistanceLabel.font = .monospacedDigitSystemFont(ofSize: 13, weight: .semibold)
        etaDistanceLabel.textColor = UIColor.white.withAlphaComponent(0.8)

        var clearCfg = UIButton.Configuration.filled()
        clearCfg.title = "Stop"
        clearCfg.baseBackgroundColor = UIColor(hex: "#FF3D8B")
        clearCfg.baseForegroundColor = .white
        clearCfg.contentInsets = NSDirectionalEdgeInsets(top: 5, leading: 12, bottom: 5, trailing: 12)
        clearCfg.cornerStyle = .capsule
        clearRouteButton.translatesAutoresizingMaskIntoConstraints = false
        clearRouteButton.configuration = clearCfg
        clearRouteButton.addTarget(self, action: #selector(handleEndRoute), for: .touchUpInside)

        etaRow.addSubview(etaArrivalLabel)
        etaRow.addSubview(etaMinutesLabel)
        etaRow.addSubview(etaDistanceLabel)
        etaRow.addSubview(clearRouteButton)

        searchBar.delegate = self
        searchBar.placeholder = "Où aller ?"
        searchBar.searchBarStyle = .minimal
        searchBar.translatesAutoresizingMaskIntoConstraints = false
        searchBar.searchTextField.backgroundColor = UIColor.white.withAlphaComponent(0.08)
        searchBar.searchTextField.textColor = .white
        searchBar.searchTextField.leftView?.tintColor = UIColor.white.withAlphaComponent(0.75)
        searchBar.searchTextField.attributedPlaceholder = NSAttributedString(
            string: "Où aller ?",
            attributes: [.foregroundColor: UIColor.white.withAlphaComponent(0.65)]
        )

        let dockStack = UIStackView(arrangedSubviews: [etaRow, searchBar])
        dockStack.translatesAutoresizingMaskIntoConstraints = false
        dockStack.axis = .vertical
        dockStack.spacing = 4
        bottomDock.addSubview(dockStack)

        let bottomConstraint = bottomDock.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -10)
        self.dockBottomConstraint = bottomConstraint

        NSLayoutConstraint.activate([
            turnBanner.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 10),
            turnBanner.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 14),
            turnBanner.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -14),
            turnBanner.heightAnchor.constraint(greaterThanOrEqualToConstant: 64),

            turnIconView.leadingAnchor.constraint(equalTo: turnBanner.leadingAnchor, constant: 16),
            turnIconView.centerYAnchor.constraint(equalTo: turnBanner.centerYAnchor),
            turnIconView.widthAnchor.constraint(equalToConstant: 26),
            turnIconView.heightAnchor.constraint(equalToConstant: 26),

            turnDistanceLabel.topAnchor.constraint(equalTo: turnBanner.topAnchor, constant: 11),
            turnDistanceLabel.leadingAnchor.constraint(equalTo: turnIconView.trailingAnchor, constant: 14),
            turnDistanceLabel.trailingAnchor.constraint(equalTo: turnBanner.trailingAnchor, constant: -14),

            turnStreetLabel.topAnchor.constraint(equalTo: turnDistanceLabel.bottomAnchor, constant: 2),
            turnStreetLabel.leadingAnchor.constraint(equalTo: turnDistanceLabel.leadingAnchor),
            turnStreetLabel.trailingAnchor.constraint(equalTo: turnBanner.trailingAnchor, constant: -14),
            turnStreetLabel.bottomAnchor.constraint(equalTo: turnBanner.bottomAnchor, constant: -11),

            recenterButton.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -14),
            recenterButton.bottomAnchor.constraint(equalTo: bottomDock.topAnchor, constant: -14),
            recenterButton.widthAnchor.constraint(equalToConstant: 44),
            recenterButton.heightAnchor.constraint(equalToConstant: 44),

            toggle3DButton.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -14),
            toggle3DButton.bottomAnchor.constraint(equalTo: recenterButton.topAnchor, constant: -10),
            toggle3DButton.widthAnchor.constraint(equalToConstant: 44),
            toggle3DButton.heightAnchor.constraint(equalToConstant: 44),

            resultsTable.bottomAnchor.constraint(equalTo: bottomDock.topAnchor, constant: -8),
            resultsTable.leadingAnchor.constraint(equalTo: bottomDock.leadingAnchor),
            resultsTable.trailingAnchor.constraint(equalTo: bottomDock.trailingAnchor),
            resultsTable.heightAnchor.constraint(lessThanOrEqualToConstant: 230),

            bottomDock.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 14),
            bottomDock.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -14),
            bottomConstraint,

            dockStack.topAnchor.constraint(equalTo: bottomDock.topAnchor, constant: 6),
            dockStack.bottomAnchor.constraint(equalTo: bottomDock.bottomAnchor, constant: -6),
            dockStack.leadingAnchor.constraint(equalTo: bottomDock.leadingAnchor, constant: 8),
            dockStack.trailingAnchor.constraint(equalTo: bottomDock.trailingAnchor, constant: -8),

            etaRow.heightAnchor.constraint(equalToConstant: 38),

            etaArrivalLabel.leadingAnchor.constraint(equalTo: etaRow.leadingAnchor, constant: 8),
            etaArrivalLabel.centerYAnchor.constraint(equalTo: etaRow.centerYAnchor),

            etaMinutesLabel.leadingAnchor.constraint(equalTo: etaArrivalLabel.trailingAnchor, constant: 12),
            etaMinutesLabel.centerYAnchor.constraint(equalTo: etaRow.centerYAnchor),

            etaDistanceLabel.leadingAnchor.constraint(equalTo: etaMinutesLabel.trailingAnchor, constant: 10),
            etaDistanceLabel.centerYAnchor.constraint(equalTo: etaRow.centerYAnchor),

            clearRouteButton.trailingAnchor.constraint(equalTo: etaRow.trailingAnchor, constant: -4),
            clearRouteButton.centerYAnchor.constraint(equalTo: etaRow.centerYAnchor),

            searchBar.heightAnchor.constraint(equalToConstant: 48)
        ])
    }

    @objc private func handleKeyboardWillChange(_ notification: Notification) {
        guard let userInfo = notification.userInfo,
              let endFrame = userInfo[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect else { return }
        let isHidden = endFrame.origin.y >= UIScreen.main.bounds.height - 20
        let bottomPad: CGFloat = isHidden ? -10 : -(endFrame.height - view.safeAreaInsets.bottom + 8)
        dockBottomConstraint?.constant = bottomPad
        UIView.animate(withDuration: 0.25) {
            self.view.layoutIfNeeded()
        }
    }

    func searchBar(_ searchBar: UISearchBar, textDidChange searchText: String) {
        searchTask?.cancel()
        let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.count < 2 {
            suggestions = []
            resultsTable.isHidden = true
            resultsTable.reloadData()
            return
        }
        let work = DispatchWorkItem { [weak self] in
            NavigationEngine.shared.searchPlaces(query: trimmed) { items in
                DispatchQueue.main.async {
                    self?.suggestions = Array(items.prefix(6))
                    self?.resultsTable.isHidden = (self?.suggestions.isEmpty ?? true)
                    self?.resultsTable.reloadData()
                }
            }
        }
        searchTask = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: work)
    }

    func searchBarSearchButtonClicked(_ searchBar: UISearchBar) {
        searchBar.resignFirstResponder()
        guard let query = searchBar.text, !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        resultsTable.isHidden = true
        NavigationEngine.shared.calculateRoute(query: query) { [weak self] result in
            DispatchQueue.main.async {
                if case .success(let routeName) = result {
                    self?.turnStreetLabel.text = routeName
                    self?.turnBanner.isHidden = false
                    self?.etaRow.isHidden = false
                }
            }
        }
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        suggestions.count
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "PlaceCell")
            ?? UITableViewCell(style: .subtitle, reuseIdentifier: "PlaceCell")
        let item = suggestions[indexPath.row]
        cell.backgroundColor = .clear
        cell.textLabel?.textColor = .white
        cell.textLabel?.font = .systemFont(ofSize: 14, weight: .semibold)
        cell.textLabel?.text = item.name ?? "Destination"
        cell.detailTextLabel?.textColor = UIColor.lightGray
        cell.detailTextLabel?.font = .systemFont(ofSize: 12)
        cell.detailTextLabel?.text = [item.placemark.thoroughfare, item.placemark.locality]
            .compactMap { $0 }
            .joined(separator: ", ")
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let item = suggestions[indexPath.row]
        searchBar.resignFirstResponder()
        searchBar.text = item.name
        resultsTable.isHidden = true
        routeToMapItem(item)
    }

    @objc private func handleMapTap(_ gesture: UITapGestureRecognizer) {
        if searchBar.isFirstResponder {
            searchBar.resignFirstResponder()
        }
        guard resultsTable.isHidden else {
            resultsTable.isHidden = true
            return
        }
        guard let mlMap = mapLibreView else { return }
        let point = gesture.location(in: mlMap)
        let coord = mlMap.convert(point, toCoordinateFrom: mlMap)
        routeToCoordinate(coord)
    }

    func mapView(_ mapView: GMSMapView, didTapAt coordinate: CLLocationCoordinate2D) {
        if searchBar.isFirstResponder {
            searchBar.resignFirstResponder()
        }
        if !resultsTable.isHidden {
            resultsTable.isHidden = true
            return
        }
        routeToCoordinate(coordinate)
    }
    private func routeToCoordinate(_ coord: CLLocationCoordinate2D) {
        let item = MKMapItem(placemark: MKPlacemark(coordinate: coord))
        item.name = String(format: "%.4f, %.4f", coord.latitude, coord.longitude)
        routeToMapItem(item)
    }

    private func routeToMapItem(_ item: MKMapItem) {
        NavigationEngine.shared.calculateRoute(to: item, previewOnly: false) { [weak self] result in
            DispatchQueue.main.async {
                if case .success(let routeName) = result {
                    self?.turnStreetLabel.text = routeName
                    self?.turnBanner.isHidden = false
                    self?.etaRow.isHidden = false
                }
            }
        }
    }

    @objc private func handleToggle3D() {
        isTilted.toggle()
        toggle3DButton.configuration?.title = isTilted ? "3D" : "2D"
        let nextPitch: CGFloat = isTilted ? 58 : 0
        if let mlMap = mapLibreView {
            let cam = mlMap.camera
            cam.pitch = nextPitch
            mlMap.setCamera(cam, animated: true)
        }
        if let gmsMap = googleMapView {
            let current = gmsMap.camera
            let updated = GMSCameraPosition(
                latitude: current.target.latitude,
                longitude: current.target.longitude,
                zoom: current.zoom,
                bearing: current.bearing,
                viewingAngle: Double(nextPitch)
            )
            gmsMap.animate(to: updated)
        }    }

    @objc private func handleRecenter() {
        if let mlMap = mapLibreView {
            mlMap.userTrackingMode = .followWithCourse
            let cam = mlMap.camera
            cam.pitch = isTilted ? 58 : 0
            mlMap.setCamera(cam, animated: true)
        }
        if let gmsMap = googleMapView, let loc = NavigationEngine.shared.lastLocation?.coordinate {
            let cam = GMSCameraPosition(
                latitude: loc.latitude,
                longitude: loc.longitude,
                zoom: Float(16.6),
                bearing: gmsMap.camera.bearing,
                viewingAngle: isTilted ? 58 : 0
            )
            gmsMap.animate(to: cam)
        }    }

    @objc private func handleEndRoute() {
        NavigationEngine.shared.clearRoute()
        turnBanner.isHidden = true
        etaRow.isHidden = true
        searchBar.text = nil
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

    @objc private func handleTelemetry(_ notification: Notification) {
        if !hasCenteredOnUser,
           let lat = notification.userInfo?["lat"] as? Double,
           let lng = notification.userInfo?["lng"] as? Double {
            hasCenteredOnUser = true
            let coord = CLLocationCoordinate2D(latitude: lat, longitude: lng)
            mapLibreView?.setCenter(coord, zoomLevel: 16.6, animated: false)
            if let gmsMap = googleMapView {
                let cam = GMSCameraPosition(
                    latitude: coord.latitude,
                    longitude: coord.longitude,
                    zoom: Float(16.6),
                    bearing: 0,
                    viewingAngle: 58
                )
                gmsMap.moveCamera(GMSCameraUpdate.setCamera(cam))
            }        }

        let remSec = notification.userInfo?["remainingSeconds"] as? Double ?? 0
        let remMeters = notification.userInfo?["remainingMeters"] as? Double ?? 0
        let maneuverText = notification.userInfo?["maneuverText"] as? String ?? ""
        let maneuverDist = notification.userInfo?["maneuverDistanceMeters"] as? Double ?? 0

        if remSec > 0 && remMeters > 0 {
            turnBanner.isHidden = false
            etaRow.isHidden = false
            turnDistanceLabel.text = "\(max(10, Int(round(maneuverDist)))) m"
            turnStreetLabel.text = maneuverText.isEmpty ? "Continue" : maneuverText

            let formatter = DateFormatter()
            formatter.dateFormat = "HH:mm"
            etaArrivalLabel.text = formatter.string(from: Date().addingTimeInterval(remSec))
            etaMinutesLabel.text = "\(max(1, Int(round(remSec / 60.0)))) min"
            etaDistanceLabel.text = String(format: "%.1f km", remMeters / 1000.0).replacingOccurrences(of: ".", with: ",")
        } else if NavigationEngine.shared.activeCoordinates.isEmpty {
            turnBanner.isHidden = true
            etaRow.isHidden = true
        }
    }

    @objc private func syncRouteLayer() {
        let coords = NavigationEngine.shared.activeCoordinates
        if let mlMap = mapLibreView, let style = mlMap.style {
            ViceRouteOverlay.apply(to: style, coordinates: coords)
            if let existing = mlDestAnnotation {
                mlMap.removeAnnotation(existing)
                mlDestAnnotation = nil
            }
            if let endCoord = coords.last {
                let point = MLNPointAnnotation()
                point.coordinate = endCoord
                mlMap.addAnnotation(point)
                mlDestAnnotation = point
            }
        }
        if let gmsMap = googleMapView {
            googlePolylines.forEach { $0.map = nil }
            googlePolylines = ViceGoogleRouteOverlay.apply(to: gmsMap, coordinates: coords)
            googleDestMarker?.map = nil
            if let endCoord = coords.last {
                let marker = GMSMarker(position: endCoord)
                marker.icon = VicePlayerArrowRenderer.destinationImage(
                    accentColor: UIColor(hex: "#FF3D8B"),
                    routeColor: UIColor(hex: "#00F0FF")
                )
                marker.groundAnchor = CGPoint(x: 0.5, y: 0.85)
                marker.map = gmsMap
                googleDestMarker = marker
            } else {
                googleDestMarker = nil
            }
        }    }
}
