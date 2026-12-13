import BitwardenKit
import BitwardenShared

/// A factory to create `ErrorReporter` instances.
enum ErrorReporterFactory {
    // MARK: Static Functions

    /// Creates the default error reporter.
    static func makeDefaultErrorReporter() -> ErrorReporter {
        // Multiwarden: never send crash reports to Bitwarden's Crashlytics project; errors are
        // only logged on the device, in every build.
        OSLogErrorReporter()
    }
}
