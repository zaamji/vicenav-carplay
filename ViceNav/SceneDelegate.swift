import UIKit
import CoreLocation
import MapKit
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
        window.rootViewController = UINavigationController(rootViewController: PhoneCompanionViewController())
        window.makeKeyAndVisible()
        self.window = window
    }
}

final class PhoneCompanionViewController: UIViewController, UISearchBarDelegate {
    private var mapView: GMSMapView?
    private var activePolylines: [GMSPolyline] = []
    private let searchBar = UISearchBar()
    private let statusLabel = UILabel()
    private let clearRouteButton = UIButton(type: .system)

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "ViceNav"
        view.backgroundColor = UIColor(hex: "#0D0C16")

        if AppDelegate.hasConfiguredGoogleMapsKey {
            let initialCoord = NavigationEngine.shared.lastLocation?.coordinate
                ?? CLLocationCoordinate2D(latitude: 25.7745, longitude: -80.1302)
            let camera = GMSCameraPosition(
                latitude: initialCoord.latitude,
                longitude: initialCoord.longitude,
                zoom: Float(16.6),
                bearing: 0,
                viewingAngle: 58
            )
            let options = GMSMapViewOptions()
            options.camera = camera
            options.frame = view.bounds

            let gmsMap = GMSMapView(options: options)
            gmsMap.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            gmsMap.isMyLocationEnabled = true
            gmsMap.isBuildingsEnabled = true
            if let styleURL = Bundle.main.url(forResource: "google_vice_style", withExtension: "json") {
                gmsMap.mapStyle = try? GMSMapStyle(contentsOfFileURL: styleURL)
            }
            view.addSubview(gmsMap)
            self.mapView = gmsMap
        } else {
            let notice = UILabel()
            notice.translatesAutoresizingMaskIntoConstraints = false
            notice.numberOfLines = 0
            notice.textAlignment = .center
            notice.font = .monospacedSystemFont(ofSize: 13, weight: .medium)
            notice.textColor = .white
            notice.text = "Set GMSApiKey in Info.plist (or GOOGLE_MAPS_IOS_API_KEY in GitHub Secrets) to load Google Maps tiles."
            view.addSubview(notice)
            NSLayoutConstraint.activate([
                notice.centerXAnchor.constraint(equalTo: view.centerXAnchor),
                notice.centerYAnchor.constraint(equalTo: view.centerYAnchor),
                notice.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 24),
                notice.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -24)
            ])
        }

        setupControls()

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(syncRouteLayer),
            name: .viceRouteDidUpdate,
            object: nil
        )
    }

    private func setupControls() {
        searchBar.delegate = self
        searchBar.placeholder = "Search destination for CarPlay..."
        searchBar.searchBarStyle = .minimal
        searchBar.translatesAutoresizingMaskIntoConstraints = false
        searchBar.backgroundColor = UIColor(hex: "#0D0C16").withAlphaComponent(0.92)
        searchBar.layer.cornerRadius = 10
        searchBar.searchTextField.textColor = .white
        view.addSubview(searchBar)

        statusLabel.translatesAutoresizingMaskIntoConstraints = false
        statusLabel.font = .monospacedSystemFont(ofSize: 12, weight: .semibold)
        statusLabel.textColor = UIColor(hex: "#FF3D8B")
        statusLabel.text = "Ready · Connect CarPlay to mirror Vice Google Map"
        view.addSubview(statusLabel)

        clearRouteButton.translatesAutoresizingMaskIntoConstraints = false
        var config = UIButton.Configuration.filled()
        config.title = "End Route"
        config.baseBackgroundColor = UIColor(hex: "#FF3D8B")
        config.baseForegroundColor = .white
        config.contentInsets = NSDirectionalEdgeInsets(top: 8, leading: 14, bottom: 8, trailing: 14)
        config.cornerStyle = .medium
        clearRouteButton.configuration = config
        clearRouteButton.isHidden = true
        clearRouteButton.addTarget(self, action: #selector(handleEndRoute), for: .touchUpInside)
        view.addSubview(clearRouteButton)

        NSLayoutConstraint.activate([
            searchBar.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 12),
            searchBar.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
            searchBar.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),

            statusLabel.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 18),
            statusLabel.trailingAnchor.constraint(lessThanOrEqualTo: clearRouteButton.leadingAnchor, constant: -12),
            statusLabel.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -16),

            clearRouteButton.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),
            clearRouteButton.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -12)
        ])
    }

    func searchBarSearchButtonClicked(_ searchBar: UISearchBar) {
        searchBar.resignFirstResponder()
        guard let query = searchBar.text, !query.isEmpty else { return }
        statusLabel.text = "Routing to \(query)..."
        NavigationEngine.shared.calculateRoute(query: query) { [weak self] result in
            DispatchQueue.main.async {
                switch result {
                case .success(let routeName):
                    self?.statusLabel.text = "Active route: \(routeName)"
                    self?.clearRouteButton.isHidden = false
                case .failure(let error):
                    self?.statusLabel.text = "Route error: \(error.localizedDescription)"
                }
            }
        }
    }

    @objc private func handleEndRoute() {
        NavigationEngine.shared.clearRoute()
        clearRouteButton.isHidden = true
        statusLabel.text = "Route cleared"
    }

    @objc private func syncRouteLayer() {
        guard let mapView = mapView else { return }
        activePolylines.forEach { $0.map = nil }
        activePolylines = ViceGoogleRouteOverlay.apply(
            to: mapView,
            coordinates: NavigationEngine.shared.activeCoordinates
        )
    }
}
