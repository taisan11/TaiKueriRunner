import Foundation

/// A concrete acquisition path. Providers can have more than one route: hotd0g
/// reaches the container tree through PhotosFileProvider and Library through
/// the LocalStorage inode namespace.
enum SandboxAccessRoute: Sendable, Equatable {
    case worseQuery
    case hotd0gPhotos
    case hotd0gInode

    var provider: AccessProviderID {
        switch self {
        case .worseQuery: .worseQuery
        case .hotd0gPhotos, .hotd0gInode: .hotd0g
        }
    }
}

/// Chooses which providers may be attempted for a path. worse_query is always
/// first so the existing route stays primary; hotd0g only runs when worse_query
/// cannot be used for the OS version or its attempt fails.
enum SandboxAccessRouter {
    static func routes(for path: String,
                       version: OperatingSystemVersion,
                       appGroupAvailable: Bool) -> [SandboxAccessRoute] {
        let normalized = AccessProviderPath.normalized(path)
        var routes: [SandboxAccessRoute] = []

        let worseQuery = AccessProviderCatalog.worseQuery
        if appGroupAvailable, worseQuery.supports(version: version),
           worseQuery.covers(path: path, version: version) {
            routes.append(.worseQuery)
        }

        let hotd0g = AccessProviderCatalog.hotd0g
        guard hotd0g.supports(version: version),
              hotd0g.covers(path: path, version: version) else { return routes }
        if isUnder(normalized, "/private/var/mobile/Library") {
            routes.append(.hotd0gInode)
        } else if isUnder(normalized, "/private/var/mobile/Containers")
                    || isUnder(normalized, "/private/var/mobile/Media") {
            routes.append(.hotd0gPhotos)
        }
        return routes
    }

    static func supports(path: String,
                         version: OperatingSystemVersion,
                         appGroupAvailable: Bool) -> Bool {
        !routes(for: path, version: version, appGroupAvailable: appGroupAvailable).isEmpty
    }

    private static func isUnder(_ path: String, _ root: String) -> Bool {
        path == root || path.hasPrefix(root + "/")
    }
}
