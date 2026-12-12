import XCTest
@testable import RunnerCore

final class AccessProviderTests: XCTestCase {
    private func version(_ major: Int, _ minor: Int, _ patch: Int = 0) -> OperatingSystemVersion {
        .init(majorVersion: major, minorVersion: minor, patchVersion: patch)
    }

    private func routes(_ path: String, _ os: OperatingSystemVersion, appGroup: Bool) -> [SandboxAccessRoute] {
        SandboxAccessRouter.routes(for: path, version: os, appGroupAvailable: appGroup)
    }

    func testWorseQueryStaysPreferredOnlyOnItsDocumentedPaths() {
        let os = version(26, 5)
        XCTAssertEqual(routes("/var/mobile/Containers/Data/Application/ABC/Documents", os, appGroup: true),
                       [.worseQuery, .hotd0gPhotos])
        XCTAssertEqual(routes("/var/mobile/Containers/Shared/AppGroup/GROUP/file", os, appGroup: true),
                       [.worseQuery, .hotd0gPhotos])
        // The parent directory is not in worse_query's documented list on iOS 26.
        XCTAssertEqual(routes("/var/mobile/Containers/Data/Application", os, appGroup: true),
                       [.hotd0gPhotos])
        XCTAssertEqual(routes("/var/mobile/Containers/Shared/AppGroup", os, appGroup: true),
                       [.hotd0gPhotos])
        // Media and Library are outside worse_query entirely.
        XCTAssertEqual(routes("/var/mobile/Media/DCIM", os, appGroup: true), [.hotd0gPhotos])
        XCTAssertEqual(routes("/var/mobile/Library/Preferences", os, appGroup: true), [.hotd0gInode])
    }

    func testAppGroupParentBecomesAvailableToWorseQueryOnIOS27() {
        XCTAssertEqual(routes("/var/mobile/Containers/Shared/AppGroup", version(27, 2), appGroup: true),
                       [.worseQuery, .hotd0gPhotos])
        XCTAssertEqual(routes("/var/mobile/Containers/Shared/AppGroup", version(26, 5), appGroup: true),
                       [.hotd0gPhotos])
    }

    func testSystemPathsAreWorseQueryOnlyAndIOS27Only() {
        let child = "/var/containers/Shared/SystemGroup/systemgroup.com.apple.mobilegestaltcache/Library/Caches"
        XCTAssertEqual(routes(child, version(27, 2), appGroup: true), [.worseQuery])
        XCTAssertEqual(routes(child, version(26, 5), appGroup: true), [])
        XCTAssertEqual(routes("/var/containers/Data/System/UUID", version(27, 2), appGroup: true),
                       [.worseQuery])
        XCTAssertEqual(routes("/var/containers/Data/System", version(27, 2), appGroup: true),
                       [.worseQuery])
        XCTAssertEqual(routes("/var/containers/Data/System/UUID", version(26, 5), appGroup: true), [])
        XCTAssertEqual(routes("/var/containers/Data/System", version(26, 5), appGroup: true), [])
        // The parent of SystemGroup is not in the documented list.
        XCTAssertEqual(routes("/var/containers/Shared/SystemGroup", version(27, 2), appGroup: true), [])
    }

    func testHotd0gIsUsedWhenWorseQueryCannotCoverTheVersion() {
        let os = version(27, 3)
        XCTAssertEqual(routes("/var/mobile/Media/DCIM", os, appGroup: true), [.hotd0gPhotos])
        XCTAssertEqual(routes("/private/var/mobile/Library/Preferences", os, appGroup: true), [.hotd0gInode])
        XCTAssertEqual(routes("/var/mobile/Containers/Data/Application/ABC", os, appGroup: true),
                       [.hotd0gPhotos])
        XCTAssertEqual(routes("/var/containers/Shared/SystemGroup", os, appGroup: true), [])
        // hotd0g's Photos route needs a path below Containers, not the root itself.
        XCTAssertEqual(routes("/var/mobile/Containers", os, appGroup: true), [])
    }

    func testMissingAppGroupFallsBackToHotd0g() {
        let os = version(26, 5)
        XCTAssertEqual(routes("/var/mobile/Media", os, appGroup: false), [.hotd0gPhotos])
        XCTAssertEqual(routes("/var/mobile/Containers/Data/Application/ABC", os, appGroup: false),
                       [.hotd0gPhotos])
        XCTAssertEqual(routes("/private/var/containers/Shared/SystemGroup", os, appGroup: false), [])
        XCTAssertEqual(routes("/var/mobile/Library", os, appGroup: false), [.hotd0gInode])
    }

    func testHotd0gRootsUsePathComponentsNotStringPrefixes() {
        let os = version(26, 5)
        XCTAssertTrue(AccessProviderCatalog.hotd0g.covers(path: "/var/mobile/Media", version: os))
        XCTAssertTrue(AccessProviderCatalog.hotd0g.covers(path: "/private/var/mobile/Media/DCIM/100APPLE", version: os))
        XCTAssertTrue(AccessProviderCatalog.hotd0g.covers(path: "/var/mobile/Library", version: os))
        XCTAssertFalse(AccessProviderCatalog.hotd0g.covers(path: "/var/mobile/MediaBackup", version: os))
        XCTAssertFalse(AccessProviderCatalog.hotd0g.covers(path: "/var/mobile/LibraryBackup", version: os))
        XCTAssertFalse(AccessProviderCatalog.hotd0g.covers(path: "/var/containers/Shared/SystemGroup", version: os))
        XCTAssertFalse(AccessProviderCatalog.hotd0g.covers(path: "/var/mobile/Containers", version: os))
        XCTAssertTrue(AccessProviderCatalog.hotd0g.covers(
            path: "/var/mobile/Containers/Data/Application/ABC", version: os))
    }

    func testWorseQueryRulesMirrorTheUpstreamList() {
        let ios26 = version(26, 5)
        let ios27 = version(27, 2)
        let worse = AccessProviderCatalog.worseQuery

        XCTAssertTrue(worse.covers(path: "/var/mobile/Containers/Data/Application/ABC", version: ios26))
        XCTAssertTrue(worse.covers(path: "/var/mobile/Containers/Data/InternalDaemon/ABC", version: ios26))
        XCTAssertTrue(worse.covers(path: "/var/mobile/Containers/Data/PluginKitPlugin/ABC", version: ios26))
        XCTAssertTrue(worse.covers(path: "/var/mobile/Containers/Shared/AppGroup/GROUP", version: ios26))

        XCTAssertFalse(worse.covers(path: "/var/mobile/Containers/Data/Application", version: ios26))
        XCTAssertFalse(worse.covers(path: "/var/mobile/Containers/Shared/AppGroup", version: ios26))
        XCTAssertTrue(worse.covers(path: "/var/mobile/Containers/Shared/AppGroup", version: ios27))

        XCTAssertTrue(worse.covers(path: "/var/containers/Data/System/UUID", version: ios27))
        XCTAssertTrue(worse.covers(path: "/var/containers/Data/System", version: ios27))
        XCTAssertTrue(worse.covers(path: "/var/containers/Shared/SystemGroup/UUID", version: ios27))
        XCTAssertFalse(worse.covers(path: "/var/containers/Data/System/UUID", version: ios26))
        XCTAssertFalse(worse.covers(path: "/var/containers/Data/System", version: ios26))
        XCTAssertFalse(worse.covers(path: "/var/containers/Shared/SystemGroup/UUID", version: ios26))
        XCTAssertFalse(worse.covers(path: "/var/containers/Shared/SystemGroup", version: ios27))

        XCTAssertFalse(worse.covers(path: "/var/mobile/Media/DCIM", version: ios26))
        XCTAssertFalse(worse.covers(path: "/var/mobile/Library/Preferences", version: ios26))
        XCTAssertFalse(worse.covers(path: "/var/mobile/Containers/Data/ApplicationX", version: ios26))
    }

    func testVersionWindowsDoNotOverclaim() {
        let worse = AccessProviderCatalog.worseQuery
        XCTAssertTrue(worse.supports(version: version(26, 0)))
        XCTAssertTrue(worse.supports(version: version(26, 7, 2)))
        XCTAssertFalse(worse.supports(version: version(26, 7, 3)))
        XCTAssertFalse(worse.supports(version: version(26, 8)))
        XCTAssertTrue(worse.supports(version: version(27, 2, 1)))
        XCTAssertFalse(worse.supports(version: version(27, 2, 2)))
        XCTAssertFalse(worse.supports(version: version(27, 3)))

        let hotd0g = AccessProviderCatalog.hotd0g
        XCTAssertTrue(hotd0g.supports(version: version(15, 0)))
        XCTAssertTrue(hotd0g.supports(version: version(26, 8)))
        XCTAssertTrue(hotd0g.supports(version: version(27, 3)))
        XCTAssertFalse(hotd0g.supports(version: version(27, 4)))
        XCTAssertFalse(hotd0g.supports(version: version(28, 0)))
    }

    func testAccessSupportIsTheUnionOfProviders() {
        XCTAssertTrue(RuntimeSupport.isAccessSupported(version(26, 0), appGroupAvailable: false))
        XCTAssertTrue(RuntimeSupport.isAccessSupported(version(27, 3), appGroupAvailable: false))
        XCTAssertFalse(RuntimeSupport.isAccessSupported(version(28, 0), appGroupAvailable: true))
        XCTAssertTrue(RuntimeSupport.isReportedSupported(version(27, 2, 1)))
        XCTAssertFalse(RuntimeSupport.isReportedSupported(version(27, 3)))
    }

    func testCatalogOrderIsThePreferenceOrder() {
        XCTAssertEqual(AccessProviderCatalog.all.map(\.id), [.worseQuery, .hotd0g])
        XCTAssertEqual(AccessProviderCatalog.available(version: version(27, 3), appGroupAvailable: false).map(\.id),
                       [.hotd0g])
        XCTAssertEqual(AccessProviderCatalog.available(version: version(26, 5), appGroupAvailable: true).map(\.id),
                       [.worseQuery, .hotd0g])
    }

    func testProviderSummaryNoLongerClaimsEveryPath() {
        XCTAssertFalse(AccessProviderCatalog.worseQuery.rootSummary.contains("すべてのパス"))
        XCTAssertTrue(AccessProviderCatalog.worseQuery.rootSummary.contains("Application/*"))
        XCTAssertTrue(AccessProviderCatalog.worseQuery.rootSummary.contains("SystemGroup/*"))
    }
}
