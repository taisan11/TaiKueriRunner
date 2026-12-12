import Foundation
#if SWIFT_PACKAGE
import NativeBridge
#endif

/// Thin Swift wrapper around the vendored hotd0g shim. The shim consumes the
/// sandbox extension in-process, so the returned handle is a sentinel and the
/// grant stays active until the process exits.
///
/// The Library route builds a path→inode map by sweeping up to 1.2M inodes on
/// first use. Expect a multi-second pause and a sizable allocation before the
/// first `/private/var/mobile/Library` grant resolves.
enum Hotd0gAccess {
    enum Route: Sendable {
        case photos
        case inode
    }

    static func acquire(path: String, route: Route) throws -> Int64 {
        #if os(iOS)
        let raw = switch route {
        case .photos: hd_photos_grant(path)
        case .inode: hd_fid_grant(path)
        }
        let result = (raw as? [String: Any]) ?? [:]
        guard result["ok"] as? Bool == true else {
            let reason = result["error"] as? String
                ?? result["detail"] as? String
                ?? result["stage"] as? String
                ?? "unknown"
            throw RunnerError(localized: "hotd0gでアクセス権を取得できませんでした（\(reason)）。")
        }
        return 0
        #else
        throw RunnerError(localized: "hotd0gはiOS実機でのみ利用できます。")
        #endif
    }
}
