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
    private let searchBar = UISearchBar()
    private let resultsTable = UITableView()
    private let bottomCard = UIView()
    private let statusLabel = UILabel()
    private let recenterButton = UIButton(type: .system)
    private let clearRouteButton = UIButton(type: .system)
    private var suggestions: [MKMapItem] = []
    private var searchTask: DispatchWorkItem?
    private var hasCenteredOnUser = false

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(hex: "#0D0C16")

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
        searchBar.delegate = self
        searchBar.placeholder = "Destination pour CarPlay (ou toucher la carte)..."
        searchBar.searchBarStyle = .minimal
        searchBar.translatesAutoresizingMaskIntoConstraints = false
        searchBar.backgroundColor = UIColor(hex: "#0D0C16").withAlphaComponent(0.94)
        searchBar.layer.cornerRadius = 14
        searchBar.layer.borderWidth = 1.5
        searchBar.layer.borderColor = UIColor(hex: "#FF3D8B").withAlphaComponent(0.7).cgColor
        searchBar.searchTextField.textColor = .white
        searchBar.searchTextField.attributedPlaceholder = NSAttributedString(
            string: "Destination pour CarPlay (ou toucher la carte)...",
            attributes: [.foregroundColor: UIColor.lightGray]
        )
        view.addSubview(searchBar)

        resultsTable.translatesAutoresizingMaskIntoConstraints = false
        resultsTable.dataSource = self
        resultsTable.delegate = self
        resultsTable.backgroundColor = UIColor(hex: "#0D0C16").withAlphaComponent(0.96)
        resultsTable.layer.cornerRadius = 12
        resultsTable.layer.borderWidth = 1
        resultsTable.layer.borderColor = UIColor(hex: "#FF3D8B").withAlphaComponent(0.45).cgColor
        resultsTable.separatorColor = UIColor.white.withAlphaComponent(0.12)
        resultsTable.isHidden = true
        view.addSubview(resultsTable)

        var recenterCfg = UIButton.Configuration.filled()
        recenterCfg.image = UIImage(systemName: "location.fill")
        recenterCfg.baseBackgroundColor = UIColor(hex: "#0D0C16").withAlphaComponent(0.92)
        recenterCfg.baseForegroundColor = UIColor(hex: "#00F0FF")
        recenterCfg.cornerStyle = .capsule
        recenterButton.translatesAutoresizingMaskIntoConstraints = false
        recenterButton.configuration = recenterCfg
        recenterButton.layer.borderWidth = 1.5
        recenterButton.layer.borderColor = UIColor(hex: "#00F0FF").withAlphaComponent(0.6).cgColor
        recenterButton.layer.cornerRadius = 22
        recenterButton.addTarget(self, action: #selector(handleRecenter), for: .touchUpInside)
        view.addSubview(recenterButton)

        bottomCard.translatesAutoresizingMaskIntoConstraints = false
        bottomCard.backgroundColor = UIColor(hex: "#0D0C16").withAlphaComponent(0.94)
        bottomCard.layer.cornerRadius = 14
        bottomCard.layer.borderWidth = 1.5
        bottomCard.layer.borderColor = UIColor(hex: "#FF3D8B").withAlphaComponent(0.6).cgColor
        view.addSubview(bottomCard)

        statusLabel.translatesAutoresizingMaskIntoConstraints = false
        statusLabel.font = .systemFont(ofSize: 13, weight: .semibold)
        statusLabel.textColor = .white
        statusLabel.numberOfLines = 2
        statusLabel.text = "CarPlay prêt · Touchez la carte ou recherchez une destination"
        bottomCard.addSubview(statusLabel)

        var clearCfg = UIButton.Configuration.filled()
        clearCfg.title = "Stop"
        clearCfg.baseBackgroundColor = UIColor(hex: "#FF3D8B")
        clearCfg.baseForegroundColor = .white
        clearCfg.contentInsets = NSDirectionalEdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 12)
        clearCfg.cornerStyle = .medium
        clearRouteButton.translatesAutoresizingMaskIntoConstraints = false
        clearRouteButton.configuration = clearCfg
        clearRouteButton.isHidden = true
        clearRouteButton.addTarget(self, action: #selector(handleEndRoute), for: .touchUpInside)
        bottomCard.addSubview(clearRouteButton)

        NSLayoutConstraint.activate([
            searchBar.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 10),
            searchBar.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 14),
            searchBar.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -14),

            resultsTable.topAnchor.constraint(equalTo: searchBar.bottomAnchor, constant: 6),
            resultsTable.leadingAnchor.constraint(equalTo: searchBar.leadingAnchor),
            resultsTable.trailingAnchor.constraint(equalTo: searchBar.trailingAnchor),
            resultsTable.heightAnchor.constraint(lessThanOrEqualToConstant: 240),

            recenterButton.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -14),
            recenterButton.bottomAnchor.constraint(equalTo: bottomCard.topAnchor, constant: -12),
            recenterButton.widthAnchor.constraint(equalToConstant: 44),
            recenterButton.heightAnchor.constraint(equalToConstant: 44),

            bottomCard.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 14),
            bottomCard.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -14),
            bottomCard.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -10),

            statusLabel.topAnchor.constraint(equalTo: bottomCard.topAnchor, constant: 12),
            statusLabel.bottomAnchor.constraint(equalTo: bottomCard.bottomAnchor, constant: -12),
            statusLabel.leadingAnchor.constraint(equalTo: bottomCard.leadingAnchor, constant: 14),
            statusLabel.trailingAnchor.constraint(lessThanOrEqualTo: clearRouteButton.leadingAnchor, constant: -10),

            clearRouteButton.centerYAnchor.constraint(equalTo: bottomCard.centerYAnchor),
            clearRouteButton.trailingAnchor.constraint(equalTo: bottomCard.trailingAnchor, constant: -12)
        ])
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
        statusLabel.text = "Calcul itinéraire vers \(query)..."
        NavigationEngine.shared.calculateRoute(query: query) { [weak self] result in
            DispatchQueue.main.async {
                switch result {
                case .success(let routeName):
                    self?.statusLabel.text = "Vers \(routeName) · Synchronisé sur CarPlay"
                    self?.clearRouteButton.isHidden = false
                case .failure(let error):
                    self?.statusLabel.text = "Erreur : \(error.localizedDescription)"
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
        guard resultsTable.isHidden else {
            resultsTable.isHidden = true
            searchBar.resignFirstResponder()
            return
        }
        guard let mlMap = mapLibreView else { return }
        let point = gesture.location(in: mlMap)
        let coord = mlMap.convert(point, toCoordinateFrom: mlMap)
        routeToCoordinate(coord)
    }

    func mapView(_ mapView: GMSMapView, didTapAt coordinate: CLLocationCoordinate2D) {
        if !resultsTable.isHidden {
            resultsTable.isHidden = true
            searchBar.resignFirstResponder()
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
        statusLabel.text = "Calcul vers \(item.name ?? "Destination")..."
        NavigationEngine.shared.calculateRoute(to: item, previewOnly: false) { [weak self] result in
            DispatchQueue.main.async {
                switch result {
                case .success(let routeName):
                    self?.statusLabel.text = "Vers \(routeName) · Envoyé vers CarPlay"
                    self?.clearRouteButton.isHidden = false
                case .failure(let error):
                    self?.statusLabel.text = "Erreur : \(error.localizedDescription)"
                }
            }
        }
    }

    @objc private func handleRecenter() {
        if let mlMap = mapLibreView {
            mlMap.userTrackingMode = .followWithCourse
            let cam = mlMap.camera
            cam.pitch = 58
            mlMap.setCamera(cam, animated: true)
        }
        if let gmsMap = googleMapView, let loc = NavigationEngine.shared.lastLocation?.coordinate {
            let cam = GMSCameraPosition(
                latitude: loc.latitude,
                longitude: loc.longitude,
                zoom: Float(16.6),
                bearing: gmsMap.camera.bearing,
                viewingAngle: 58
            )
            gmsMap.animate(to: cam)
        }    }

    @objc private func handleEndRoute() {
        NavigationEngine.shared.clearRoute()
        clearRouteButton.isHidden = true
        statusLabel.text = "CarPlay prêt · Touchez la carte ou recherchez une destination"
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
        guard !hasCenteredOnUser,
              let lat = notification.userInfo?["lat"] as? Double,
              let lng = notification.userInfo?["lng"] as? Double else { return }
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
        }    }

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
