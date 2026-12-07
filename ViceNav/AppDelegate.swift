import UIKit
import CarPlay
import GoogleMaps

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
    static private(set) var hasConfiguredGoogleMapsKey = false

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
    ) -> Bool {
        if let apiKey = Bundle.main.object(forInfoDictionaryKey: "GMSApiKey") as? String,
           !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           apiKey != "YOUR_IOS_GOOGLE_MAPS_API_KEY" {
            GMSServices.provideAPIKey(apiKey)
            GMSServices.addInternalUsageAttributionID("gmp_mcp_codeassist_v1_aistudio")
            Self.hasConfiguredGoogleMapsKey = true
        }
        NavigationEngine.shared.requestPermissions()
        return true
    }

    func application(
        _ application: UIApplication,
        configurationForConnecting connectingSceneSession: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        if connectingSceneSession.role == .carTemplateApplication {
            let config = UISceneConfiguration(
                name: "CarPlayScene",
                sessionRole: connectingSceneSession.role
            )
            config.delegateClass = CarPlaySceneDelegate.self
            return config
        }

        let config = UISceneConfiguration(
            name: "PhoneScene",
            sessionRole: connectingSceneSession.role
        )
        config.delegateClass = SceneDelegate.self
        return config
    }
}
