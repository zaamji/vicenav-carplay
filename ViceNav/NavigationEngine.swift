import Foundation
import CoreLocation
import MapKit
import CarPlay
import AVFoundation

extension Notification.Name {
    static let viceRouteDidUpdate = Notification.Name("ViceRouteDidUpdate")
    static let viceTelemetryDidUpdate = Notification.Name("ViceTelemetryDidUpdate")
}

final class NavigationEngine: NSObject, CLLocationManagerDelegate {
    static let shared = NavigationEngine()

    private let locationManager = CLLocationManager()
    private let geocoder = CLGeocoder()
    private let synthesizer = AVSpeechSynthesizer()
    private var lastGeocodeTime: Date = .distantPast
    private var currentStreet: String = "Locating..."

    private(set) var activeCoordinates: [CLLocationCoordinate2D] = []
    private(set) var currentCarPlayTrip: CPTrip?
    private(set) var upcomingManeuver: CPManeuver?
    private(set) var lastLocation: CLLocation?

    private override init() {
        super.init()
        locationManager.delegate = self
        locationManager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        locationManager.distanceFilter = 4
        locationManager.allowsBackgroundLocationUpdates = true
    }

    func requestPermissions() {
        locationManager.requestWhenInUseAuthorization()
        locationManager.startUpdatingLocation()
        locationManager.startUpdatingHeading()
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        if manager.authorizationStatus == .authorizedWhenInUse || manager.authorizationStatus == .authorizedAlways {
            manager.startUpdatingLocation()
            manager.startUpdatingHeading()
        }
    }

    func searchPlaces(query: String, completion: @escaping ([MKMapItem]) -> Void) {
        let searchRequest = MKLocalSearch.Request()
        searchRequest.naturalLanguageQuery = query
        if let loc = lastLocation ?? locationManager.location {
            searchRequest.region = MKCoordinateRegion(
                center: loc.coordinate,
                latitudinalMeters: 45000,
                longitudinalMeters: 45000
            )
        }
        MKLocalSearch(request: searchRequest).start { response, _ in
            completion(response?.mapItems ?? [])
        }
    }

    func calculateRoute(query: String, completion: @escaping (Result<String, Error>) -> Void) {
        searchPlaces(query: query) { [weak self] items in
            guard let destination = items.first else {
                completion(.failure(NSError(domain: "ViceNav", code: 404, userInfo: [
                    NSLocalizedDescriptionKey: "Destination not found"
                ])))
                return
            }
            self?.calculateRoute(to: destination, completion: completion)
        }
    }

    func calculateRoute(to destination: MKMapItem, completion: @escaping (Result<String, Error>) -> Void) {
        let directionsRequest = MKDirections.Request()
        directionsRequest.source = MKMapItem.forCurrentLocation()
        directionsRequest.destination = destination
        directionsRequest.transportType = .automobile

        MKDirections(request: directionsRequest).calculate { [weak self] dirResponse, dirError in
            if let dirError = dirError {
                completion(.failure(dirError))
                return
            }
            guard let route = dirResponse?.routes.first else {
                completion(.failure(NSError(domain: "ViceNav", code: 404, userInfo: [
                    NSLocalizedDescriptionKey: "No driving route found"
                ])))
                return
            }
            let title = destination.name ?? "Destination"
            self?.applyRoute(route, destinationName: title)
            completion(.success(title))
        }
    }

    func clearRoute() {
        activeCoordinates = []
        currentCarPlayTrip = nil
        upcomingManeuver = nil
        NotificationCenter.default.post(name: .viceRouteDidUpdate, object: nil)
    }

    private func applyRoute(_ route: MKRoute, destinationName: String) {
        let count = route.polyline.pointCount
        var coords = [CLLocationCoordinate2D](repeating: CLLocationCoordinate2D(), count: count)
        route.polyline.getCoordinates(&coords, range: NSRange(location: 0, length: count))
        self.activeCoordinates = coords

        let originItem = MKMapItem.forCurrentLocation()
        let destPlacemark = MKPlacemark(coordinate: coords.last ?? CLLocationCoordinate2D())
        let destItem = MKMapItem(placemark: destPlacemark)
        destItem.name = destinationName

        let travelTime = Measurement(value: route.expectedTravelTime, unit: UnitDuration.seconds)
        let distance = Measurement(value: route.distance, unit: UnitLength.meters)
        let estimate = CPTravelEstimates(distanceRemaining: distance, timeRemaining: travelTime)
        let choice = CPRouteChoice(
            summaryVariants: [route.name],
            additionalInformationVariants: ["Vice GPS Route"],
            selectionSummaryVariants: [destinationName]
        )
        choice.userInfo = estimate

        let trip = CPTrip(origin: originItem, destination: destItem, routeChoices: [choice])
        self.currentCarPlayTrip = trip

        if let nextStep = route.steps.dropFirst().first ?? route.steps.first {
            let maneuver = CPManeuver()
            maneuver.instructionVariants = [nextStep.instructions.isEmpty ? "Continue on route" : nextStep.instructions]
            maneuver.initialTravelEstimates = CPTravelEstimates(
                distanceRemaining: Measurement(value: nextStep.distance, unit: UnitLength.meters),
                timeRemaining: travelTime
            )
            self.upcomingManeuver = maneuver
            speakInstruction(nextStep.instructions)
        }

        NotificationCenter.default.post(name: .viceRouteDidUpdate, object: nil)
    }

    private func speakInstruction(_ text: String) {
        guard !text.isEmpty else { return }
        let utterance = AVSpeechUtterance(string: text)
        utterance.rate = 0.5
        synthesizer.speak(utterance)
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.last else { return }
        self.lastLocation = location
        let speed = max(0, location.speed)

        if Date().timeIntervalSince(lastGeocodeTime) > 8 {
            lastGeocodeTime = Date()
            geocoder.reverseGeocodeLocation(location) { [weak self] placemarks, _ in
                if let street = placemarks?.first?.thoroughfare {
                    self?.currentStreet = street
                }
            }
        }

        NotificationCenter.default.post(
            name: .viceTelemetryDidUpdate,
            object: nil,
            userInfo: [
                "speed": speed,
                "street": currentStreet,
                "lat": location.coordinate.latitude,
                "lng": location.coordinate.longitude,
                "course": location.course
            ]
        )
    }
}
