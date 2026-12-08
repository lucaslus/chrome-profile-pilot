import Foundation

/// Chrome creates and registers the new profile itself; never edit Local State.
public struct NewProfileRequest: Sendable {
    public static let signInURL = URL(string: "https://accounts.google.com/ServiceLogin")!
    public let directory: String

    public init() {
        directory = "ProfileHop-\(UUID().uuidString.lowercased())"
    }

    public var arguments: [String] {
        ["--profile-directory=\(directory)", "--new-window", Self.signInURL.absoluteString]
    }
}
