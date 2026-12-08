import Foundation
import CoreLocation
import MapKit
import CarPlay
import AVFoundation

extension Notification.Name {
    static let viceTripPreviewReady = Notification.Name("ViceTripPreviewReady")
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

    private var candidateRoutes: [MKRoute] = []
    private var activeRoute: MKRoute?
    private var activeSteps: [MKRoute.Step] = []
    private var currentStepIndex: Int = 0
    private var destinationCoordinate: CLLocationCoordinate2D?
    private var isActiveGuidance = false

    private(set) var activeCoordinates: [CLLocationCoordinate2D] = []
    private(set) var currentCarPlayTrip: CPTrip?
    private(set) var upcomingManeuver: CPManeuver?
    private(set) var stepTravelEstimates: CPTravelEstimates?
    private(set) var tripTravelEstimates: CPTravelEstimates?
    private(set) var lastLocation: CLLocation?

    private override init() {
        super.init()
        locationManager.delegate = self
        locationManager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        locationManager.distanceFilter = 4
        locationManager.allowsBackgroundLocationUpdates = true
        self.lastLocation = locationManager.location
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

    func calculateRoute(
        query: String,
        previewOnly: Bool = false,
        completion: @escaping (Result<String, Error>) -> Void
    ) {
        searchPlaces(query: query) { [weak self] items in
            guard let destination = items.first else {
                completion(.failure(NSError(domain: "ViceNav", code: 404, userInfo: [
                    NSLocalizedDescriptionKey: "Destination not found"
                ])))
                return
            }
            self?.calculateRoute(to: destination, previewOnly: previewOnly, completion: completion)
        }
    }

    func calculateRoute(
        to destination: MKMapItem,
        previewOnly: Bool = false,
        completion: @escaping (Result<String, Error>) -> Void
    ) {
        let directionsRequest = MKDirections.Request()
        directionsRequest.source = MKMapItem.forCurrentLocation()
        directionsRequest.destination = destination
        directionsRequest.transportType = .automobile
        directionsRequest.requestsAlternateRoutes = true

        MKDirections(request: directionsRequest).calculate { [weak self] dirResponse, dirError in
            if let dirError = dirError {
                completion(.failure(dirError))
                return
            }
            guard let routes = dirResponse?.routes, let primary = routes.first else {
                completion(.failure(NSError(domain: "ViceNav", code: 404, userInfo: [
                    NSLocalizedDescriptionKey: "No driving route found"
                ])))
                return
            }
            let title = destination.name ?? "Destination"
            self?.applyRoutes(routes, selected: primary, destinationName: title, previewOnly: previewOnly)
            completion(.success(title))
        }
    }

    func selectPreviewChoice(_ choice: CPRouteChoice) {
        if let index = choice.userInfo as? Int, index >= 0, index < candidateRoutes.count {
            let route = candidateRoutes[index]
            applyActiveRouteGeometry(route, startGuidance: false)
            NotificationCenter.default.post(name: .viceRouteDidUpdate, object: nil)
        }
    }

    func confirmActiveTripChoice(_ choice: CPRouteChoice) {
        if let index = choice.userInfo as? Int, index >= 0, index < candidateRoutes.count {
            applyActiveRouteGeometry(candidateRoutes[index], startGuidance: true)
        } else if let route = activeRoute {
            applyActiveRouteGeometry(route, startGuidance: true)
        }
    }

    func clearRoute() {
        candidateRoutes = []
        activeRoute = nil
        activeSteps = []
        currentStepIndex = 0
        destinationCoordinate = nil
        isActiveGuidance = false
        activeCoordinates = []
        currentCarPlayTrip = nil
        upcomingManeuver = nil
        stepTravelEstimates = nil
        tripTravelEstimates = nil
        NotificationCenter.default.post(name: .viceRouteDidUpdate, object: nil)
    }

    private func applyRoutes(
        _ routes: [MKRoute],
        selected: MKRoute,
        destinationName: String,
        previewOnly: Bool
    ) {
        self.candidateRoutes = Array(routes.prefix(3))
        applyActiveRouteGeometry(selected, startGuidance: !previewOnly)

        let originItem = MKMapItem.forCurrentLocation()
        let destPlacemark = MKPlacemark(coordinate: activeCoordinates.last ?? CLLocationCoordinate2D())
        let destItem = MKMapItem(placemark: destPlacemark)
        destItem.name = destinationName

        let choices: [CPRouteChoice] = self.candidateRoutes.enumerated().map { index, route in
            let mins = max(1, Int(round(route.expectedTravelTime / 60.0)))
            let km = String(format: "%.1f km", route.distance / 1000.0)
            let choice = CPRouteChoice(
                summaryVariants: ["\(mins) min · \(km)"],
                additionalInformationVariants: [route.name.isEmpty ? "Vice GPS" : route.name],
                selectionSummaryVariants: [destinationName]
            )
            choice.userInfo = index
            return choice
        }

        self.currentCarPlayTrip = CPTrip(origin: originItem, destination: destItem, routeChoices: choices)
        if previewOnly {
            NotificationCenter.default.post(name: .viceTripPreviewReady, object: nil)
        }
        NotificationCenter.default.post(name: .viceRouteDidUpdate, object: nil)
    }

    private func applyActiveRouteGeometry(_ route: MKRoute, startGuidance: Bool) {
        self.activeRoute = route
        self.activeSteps = route.steps.filter { !$0.instructions.isEmpty || $0.distance > 0 }
        self.currentStepIndex = self.activeSteps.count > 1 ? 1 : 0
        self.isActiveGuidance = startGuidance

        let count = route.polyline.pointCount
        var coords = [CLLocationCoordinate2D](repeating: CLLocationCoordinate2D(), count: count)
        route.polyline.getCoordinates(&coords, range: NSRange(location: 0, length: count))
        self.activeCoordinates = coords
        self.destinationCoordinate = coords.last

        self.tripTravelEstimates = CPTravelEstimates(
            distanceRemaining: Measurement(value: route.distance, unit: UnitLength.meters),
            timeRemaining: route.expectedTravelTime
        )

        if let nextStep = activeSteps[safe: currentStepIndex] ?? route.steps.first {
            let maneuver = CPManeuver()
            maneuver.instructionVariants = [nextStep.instructions.isEmpty ? "Continue on route" : nextStep.instructions]
            let stepEst = CPTravelEstimates(
                distanceRemaining: Measurement(value: nextStep.distance, unit: UnitLength.meters),
                timeRemaining: route.expectedTravelTime
            )
            maneuver.initialTravelEstimates = stepEst
            self.upcomingManeuver = maneuver
            self.stepTravelEstimates = stepEst
            if startGuidance { speakInstruction(nextStep.instructions) }
        }
    }

    private func updateLiveGuidanceProgress(at location: CLLocation) {
        guard isActiveGuidance, let destCoord = destinationCoordinate else { return }
        let destLoc = CLLocation(latitude: destCoord.latitude, longitude: destCoord.longitude)
        let remainingToDest = location.distance(from: destLoc)

        if remainingToDest < 35 {
            speakInstruction("You have arrived at your destination.")
            clearRoute()
            return
        }

        let speed = max(6.0, location.speed > 1 ? location.speed : 11.0)
        self.tripTravelEstimates = CPTravelEstimates(
            distanceRemaining: Measurement(value: remainingToDest, unit: UnitLength.meters),
            timeRemaining: remainingToDest / speed
        )

        if let step = activeSteps[safe: currentStepIndex] {
            let stepCount = step.polyline.pointCount
            if stepCount > 0 {
                var endCoord = CLLocationCoordinate2D()
                step.polyline.getCoordinates(&endCoord, range: NSRange(location: stepCount - 1, length: 1))
                let stepEndLoc = CLLocation(latitude: endCoord.latitude, longitude: endCoord.longitude)
                let distToTurn = location.distance(from: stepEndLoc)

                if distToTurn < 28 && currentStepIndex + 1 < activeSteps.count {
                    currentStepIndex += 1
                    let upcoming = activeSteps[currentStepIndex]
                    let maneuver = CPManeuver()
                    maneuver.instructionVariants = [upcoming.instructions.isEmpty ? "Continue on route" : upcoming.instructions]
                    let est = CPTravelEstimates(
                        distanceRemaining: Measurement(value: upcoming.distance, unit: UnitLength.meters),
                        timeRemaining: upcoming.distance / speed
                    )
                    maneuver.initialTravelEstimates = est
                    self.upcomingManeuver = maneuver
                    self.stepTravelEstimates = est
                    speakInstruction(upcoming.instructions)
                } else {
                    self.stepTravelEstimates = CPTravelEstimates(
                        distanceRemaining: Measurement(value: distToTurn, unit: UnitLength.meters),
                        timeRemaining: distToTurn / speed
                    )
                }
            }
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

        updateLiveGuidanceProgress(at: location)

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

private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
