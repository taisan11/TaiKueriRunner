import Foundation

/// Comparable OS version. `OperatingSystemVersion` has no ordering of its own.
struct AccessVersion: Comparable, Sendable, CustomStringConvertible {
    let major: Int
    let minor: Int
    let patch: Int

    init(_ version: OperatingSystemVersion) {
        major = version.majorVersion
        minor = version.minorVersion
        patch = version.patchVersion
    }

    init(major: Int, minor: Int, patch: Int) {
        self.major = major
        self.minor = minor
        self.patch = patch
    }

    static func < (lhs: AccessVersion, rhs: AccessVersion) -> Bool {
        (lhs.major, lhs.minor, lhs.patch) < (rhs.major, rhs.minor, rhs.patch)
    }

    var description: String { "\(major).\(minor).\(patch)" }
}

/// An inclusive OS window a provider is reported to support.
struct AccessVersionWindow: Sendable, Equatable {
    let lower: AccessVersion
    let upper: AccessVersion
    let label: String

    init(_ lower: AccessVersion, _ upper: AccessVersion, label: String) {
        self.lower = lower
        self.upper = upper
        self.label = label
    }

    func contains(_ version: AccessVersion) -> Bool {
        lower <= version && version <= upper
    }
}

enum AccessProviderID: String, CaseIterable, Sendable {
    case worseQuery = "worse_query"
    case hotd0g

    var displayName: String { rawValue }
}

/// One directory rule. `includesRoot` is false when only children are reachable
/// (the upstream project documents e.g. `Application/*`, not `Application`).
struct AccessPathRule: Sendable, Equatable {
    let root: String
    let includesRoot: Bool
    /// Extra restriction on top of the provider's own version windows.
    let windows: [AccessVersionWindow]?
    let label: String

    func covers(normalizedPath: String, version: AccessVersion) -> Bool {
        if let windows, !windows.contains(where: { $0.contains(version) }) { return false }
        if includesRoot, normalizedPath == root { return true }
        return normalizedPath.hasPrefix(root + "/")
    }
}

/// Static capability data so the UI can show what each provider can reach without
/// attempting an acquisition. This is metadata only: a path is still attempted only
/// after an actual permission denial.
struct AccessProviderCapabilities: Identifiable, Sendable, Equatable {
    let id: AccessProviderID
    let windows: [AccessVersionWindow]
    let rules: [AccessPathRule]
    let requiresAppGroup: Bool
    let releasesGrants: Bool

    var displayName: String { id.displayName }

    var versionSummary: String { windows.map(\.label).joined(separator: " / ") }

    var rootSummary: String { rules.map(\.label).joined(separator: " / ") }

    func supports(version: OperatingSystemVersion) -> Bool {
        let value = AccessVersion(version)
        return windows.contains { $0.contains(value) }
    }

    func covers(path: String, version: OperatingSystemVersion) -> Bool {
        let normalized = AccessProviderPath.normalized(path)
        let value = AccessVersion(version)
        return rules.contains { $0.covers(normalizedPath: normalized, version: value) }
    }
}

enum AccessProviderPath {
    /// `/var/...` and `/private/var/...` name the same volume on iOS. The app mostly
    /// uses the short spelling while hotd0g reports the long one.
    static func normalized(_ path: String) -> String {
        if path == "/var" { return "/private/var" }
        if path.hasPrefix("/var/") { return "/private" + path }
        return path
    }
}

enum AccessProviderCatalog {
    /// Ordered by preference. Every consumer must try providers in this order so
    /// worse_query stays the primary route on paths it actually supports.
    static let all: [AccessProviderCapabilities] = [worseQuery, hotd0g]

    private static let ios27 = AccessVersionWindow(
        AccessVersion(major: 27, minor: 0, patch: 0),
        AccessVersion(major: 27, minor: 3, patch: 99),
        label: "27"
    )

    /// Mirrors forcequitOS/worse_query's documented list. The parent directory is
    /// not reachable unless the README lists it (AppGroup on iOS 27).
    static let worseQuery = AccessProviderCapabilities(
        id: .worseQuery,
        windows: [
            .init(AccessVersion(major: 26, minor: 0, patch: 0),
                  AccessVersion(major: 26, minor: 7, patch: 2),
                  label: "26.0–26.7.2"),
            .init(AccessVersion(major: 27, minor: 0, patch: 0),
                  AccessVersion(major: 27, minor: 2, patch: 1),
                  label: "27.0–27.2.1")
        ],
        rules: [
            .init(root: "/private/var/mobile/Containers/Data/Application",
                  includesRoot: false, windows: nil, label: "Application/*"),
            .init(root: "/private/var/mobile/Containers/Data/InternalDaemon",
                  includesRoot: false, windows: nil, label: "InternalDaemon/*"),
            .init(root: "/private/var/mobile/Containers/Data/PluginKitPlugin",
                  includesRoot: false, windows: nil, label: "PluginKitPlugin/*"),
            .init(root: "/private/var/mobile/Containers/Shared/AppGroup",
                  includesRoot: false, windows: nil, label: "AppGroup/*"),
            .init(root: "/private/var/mobile/Containers/Shared/AppGroup",
                  includesRoot: true, windows: [ios27], label: "AppGroup (27, parent)"),
            .init(root: "/private/var/containers/Data/System",
                  includesRoot: true, windows: [ios27], label: "System (27)"),
            .init(root: "/private/var/containers/Shared/SystemGroup",
                  includesRoot: false, windows: [ios27], label: "SystemGroup/* (27)")
        ],
        requiresAppGroup: true,
        releasesGrants: true
    )

    /// hotd0g reaches the container tree through PhotosFileProvider (children of
    /// Containers only), Media through PhotosFileProvider, and Library through
    /// the LocalStorage inode namespace.
    static let hotd0g = AccessProviderCapabilities(
        id: .hotd0g,
        windows: [
            .init(AccessVersion(major: 15, minor: 0, patch: 0),
                  AccessVersion(major: 27, minor: 3, patch: 99),
                  label: "15.0–27.3")
        ],
        rules: [
            .init(root: "/private/var/mobile/Containers",
                  includesRoot: false, windows: nil, label: "Containers/*"),
            .init(root: "/private/var/mobile/Media",
                  includesRoot: true, windows: nil, label: "Media"),
            .init(root: "/private/var/mobile/Library",
                  includesRoot: true, windows: nil, label: "Library")
        ],
        requiresAppGroup: false,
        releasesGrants: false
    )

    static func provider(_ id: AccessProviderID) -> AccessProviderCapabilities {
        switch id {
        case .worseQuery: worseQuery
        case .hotd0g: hotd0g
        }
    }

    static func available(version: OperatingSystemVersion,
                          appGroupAvailable: Bool) -> [AccessProviderCapabilities] {
        all.filter { provider in
            provider.supports(version: version) && (!provider.requiresAppGroup || appGroupAvailable)
        }
    }

    static func isAvailable(version: OperatingSystemVersion,
                            appGroupAvailable: Bool) -> Bool {
        !available(version: version, appGroupAvailable: appGroupAvailable).isEmpty
    }
}
