import Foundation

@testable import BitwardenShared

extension MultiwardenSettings {
    /// Settings with the default values, stored separately from every other instance.
    static func fixture() -> MultiwardenSettings {
        MultiwardenSettings(userDefaults: UserDefaults(suiteName: "multiwarden-test-\(UUID().uuidString)")!)
    }
}
