import FirebaseCore
import WatchKit

class ExtensionDelegate: NSObject, WKExtensionDelegate {
    func applicationDidFinishLaunching() {
        // Multiwarden: Firebase (Bitwarden's Crashlytics project) is never started, so this
        // used to be `FirebaseApp.configure()` in release builds.
    }
}
