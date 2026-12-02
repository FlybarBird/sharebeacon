@preconcurrency import CoreServices
import Darwin
import Foundation

enum SnapshotFailure: Error {
    case unreadable
}

@MainActor
protocol FinderSidebarRepairing: Sendable {
    func restoreFavorite(for share: ShareConfiguration, at mountPoint: String?) -> Bool
}
@MainActor
struct FinderSidebarRepairer: FinderSidebarRepairing {
    func restoreFavorite(for share: ShareConfiguration, at mountPoint: String? = nil) -> Bool {
        let path = mountPoint ?? share.normalizedMountPoint
        let mountURL = URL(fileURLWithPath: path, isDirectory: true)
        return restoreFinderFavorite { target in
            restore(
                mountURL: mountURL,
                name: share.name,
                target: target
            )
        }
    }

    private func restore(
        mountURL: URL,
        name: String,
        target: FinderFavoriteTarget
    ) -> Bool {
        let listType: CFString
        let label: String
        switch target {
        case .volumes:
            listType = kLSSharedFileListFavoriteVolumes.takeUnretainedValue()
            label = "Favorite Volumes"
        case .items:
            listType = kLSSharedFileListFavoriteItems.takeUnretainedValue()
            label = "Favorites"
        }
        return restore(mountURL: mountURL, name: name, listType: listType, label: label)
    }

    private func restore(
        mountURL: URL,
        name: String,
        listType: CFString,
        label: String
    ) -> Bool {
        guard let list = LSSharedFileListCreate(nil, listType, nil)?.takeUnretainedValue() else {
            logError("Could not open Finder \(label) list.")
            return false
        }

        let mountPath = mountURL.standardizedFileURL.path
        guard case .success(let items) = snapshot(of: list, label: label) else {
            return false
        }

        let candidates = items.map { candidate(for: $0) }
        let plan = finderFavoritePlan(candidates: candidates, mountPath: mountPath)

        switch plan {
        case .removeDuplicates(let drop):
            for index in drop {
                let status = LSSharedFileListItemRemove(list, items[index])
                if status != noErr {
                    logError("Finder rejected removing a duplicate \(label) item (OSStatus \(status)).")
                }
            }
            return true

        case .insertNew:
            // Insert after the last real entry. `kLSSharedFileListItemLast`
            // reads like the natural anchor, but it is the pointer 0x2 and not
            // a CF object. Swift retains a CF parameter on the way in, so the
            // constant crashes the app with EXC_BAD_ACCESS at 0x2.
            guard let lastItem = items.last else {
                logError("Finder \(label) list has no valid insertion point.")
                return false
            }
            let inserted = LSSharedFileListInsertItemURL(
                list,
                lastItem,
                name as CFString,
                nil,
                mountURL as CFURL,
                nil,
                nil
            ) != nil
            if !inserted {
                logError("Finder rejected the \(label) insertion.")
            }
            return inserted
        }
    }

    private func snapshot(of list: LSSharedFileList, label: String) -> Result<[LSSharedFileListItem], SnapshotFailure> {
        var seed: UInt32 = 0
        guard let snapshot = LSSharedFileListCopySnapshot(list, &seed)?.takeUnretainedValue() else {
            logError("Could not read Finder \(label) list.")
            return .failure(.unreadable)
        }
        return .success(snapshot as! [Any] as! [LSSharedFileListItem])
    }

    private func candidate(for item: LSSharedFileListItem) -> FinderFavoriteCandidate {
        FinderFavoriteCandidate(resolvedPath: resolvedPath(of: item))
    }

    private func resolvedPath(of item: LSSharedFileListItem) -> String? {
        var error: Unmanaged<CFError>?
        let resolved = LSSharedFileListItemCopyResolvedURL(item, 0, &error)?
            .takeUnretainedValue() as URL?
        return resolved?.standardizedFileURL.path
    }
}

enum FinderAliasWriter {
    private enum CreationError: LocalizedError {
        case invalidName
        case invalidLocation
        case destinationExists(String)

        var errorDescription: String? {
            switch self {
            case .invalidName:
                "Enter a valid Finder alias name without slashes, colons, or control characters."
            case .invalidLocation:
                "Choose a folder on the file system for the Finder alias."
            case .destinationExists(let filename):
                "An item named “\(filename)” already exists in the selected folder."
            }
        }
    }

    static func createAlias(to mountPoint: URL, in directory: URL, named name: String) throws -> URL {
        let forbiddenCharacters = CharacterSet(charactersIn: "/:").union(.controlCharacters)
        guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              name != ".", name != "..",
              name.rangeOfCharacter(from: forbiddenCharacters) == nil else {
            throw CreationError.invalidName
        }
        guard mountPoint.isFileURL, directory.isFileURL else {
            throw CreationError.invalidLocation
        }

        let destination = directory.appendingPathComponent("\(name).alias", isDirectory: false)
        let bookmark = try mountPoint.bookmarkData(
            options: .suitableForBookmarkFile,
            includingResourceValuesForKeys: nil,
            relativeTo: nil
        )
        let stagingDirectory = directory.appendingPathComponent(
            ".sharebeacon-\(UUID().uuidString)",
            isDirectory: true
        )
        try FileManager.default.createDirectory(
            at: stagingDirectory,
            withIntermediateDirectories: false,
            attributes: [.posixPermissions: 0o700]
        )
        var stagedAlias = stagingDirectory.appendingPathComponent("shortcut.alias", isDirectory: false)
        defer {
            _ = unlink(stagedAlias.path)
            _ = rmdir(stagingDirectory.path)
        }
        try URL.writeBookmarkData(bookmark, to: stagedAlias)
        var finderAttributes = URLResourceValues()
        finderAttributes.hasHiddenExtension = true
        try? stagedAlias.setResourceValues(finderAttributes)

        // Publish the completed alias atomically without replacing any existing item.
        guard renamex_np(stagedAlias.path, destination.path, UInt32(RENAME_EXCL)) == 0 else {
            let code = errno
            if code == EEXIST {
                throw CreationError.destinationExists(destination.lastPathComponent)
            }
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(code), userInfo: [
                NSFilePathErrorKey: destination.path
            ])
        }
        return destination
    }
}
