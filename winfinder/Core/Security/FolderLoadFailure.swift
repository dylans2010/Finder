import Foundation

/// Why a folder could not be listed, classified so the UI can offer the right recovery.
nonisolated enum FolderLoadFailure: Equatable, Sendable {
    /// macOS privacy protection (TCC) refused access; the user can grant it.
    case privacyDenied
    /// Ordinary file permissions (owner/mode/ACL) refuse access; privacy settings will not help.
    case permissionDenied
    case notFound
    /// The volume holding the folder stopped responding or was disconnected.
    case volumeUnavailable
    case other(String)

    init(error: Error) {
        let nsError = error as NSError
        let posixCode: Int? = nsError.domain == NSPOSIXErrorDomain
            ? nsError.code
            : (nsError.userInfo[NSUnderlyingErrorKey] as? NSError).flatMap { $0.domain == NSPOSIXErrorDomain ? $0.code : nil }
        switch posixCode.map(Int32.init) {
        case EPERM: self = .privacyDenied       // "Operation not permitted": the privacy system said no
        case EACCES: self = .permissionDenied   // "Permission denied": file permissions said no
        case ENOENT, ENOTDIR: self = .notFound
        case EIO, ENXIO, ENODEV, ETIMEDOUT, ESTALE, ENETDOWN, ENETUNREACH, EHOSTDOWN, EHOSTUNREACH, ENOTCONN:
            self = .volumeUnavailable
        default:
            if nsError.domain == NSCocoaErrorDomain {
                switch nsError.code {
                case NSFileReadNoPermissionError: self = .permissionDenied; return
                case NSFileReadNoSuchFileError, NSFileNoSuchFileError: self = .notFound; return
                default: break
                }
            }
            self = .other(error.localizedDescription)
        }
    }

    var title: String {
        switch self {
        case .privacyDenied: String(localized: "Access Not Allowed")
        case .permissionDenied: String(localized: "Permission Denied")
        case .notFound: String(localized: "Folder Not Found")
        case .volumeUnavailable: String(localized: "Volume Unavailable")
        case .other: String(localized: "Folder Unavailable")
        }
    }

    var explanation: String {
        switch self {
        case .privacyDenied:
            String(localized: "macOS is protecting this folder. Grant Win Finder access to it, or allow access in System Settings.")
        case .permissionDenied:
            String(localized: "Your user account doesn’t have permission to view this folder’s contents.")
        case .notFound:
            String(localized: "This folder no longer exists. It may have been moved or deleted.")
        case .volumeUnavailable:
            String(localized: "The disk or server holding this folder isn’t responding. Check that it is connected.")
        case .other(let message):
            message
        }
    }
}
