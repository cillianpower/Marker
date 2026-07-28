//
//  FileExplorerService.swift
//  Marker
//
//  Created by Cillian on 09/07/2026.
//

import Foundation
import Combine
import OSLog

private let fileExplorerLog = OSLog(subsystem: "com.marker.app", category: "file-explorer")

// MARK: - Tree model

/// A node in the sidebar file tree. Directories have children; files don't.
struct FileNode: Identifiable, Hashable {
    let id: String
    let url: URL
    let name: String
    let isDirectory: Bool
    let modificationDate: Date?
    let creationDate: Date?
    var children: [FileNode]?

    /// Display name with .md / .markdown extension stripped.
    /// Non-markdown extensions (e.g. .txt) are kept.
    var displayName: String {
        let ext = url.pathExtension.lowercased()
        if isDirectory { return name }
        if ext == "md" || ext == "markdown" {
            return url.deletingPathExtension().lastPathComponent
        }
        return name
    }

    init(url: URL, isDirectory: Bool, modificationDate: Date?, creationDate: Date?, children: [FileNode]?) {
        self.id = url.path
        self.url = url
        self.name = url.lastPathComponent
        self.isDirectory = isDirectory
        self.modificationDate = modificationDate
        self.creationDate = creationDate
        self.children = children
    }

    static func == (lhs: FileNode, rhs: FileNode) -> Bool {
        lhs.id == rhs.id
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}

// MARK: - Sort options

enum SortOption: String, CaseIterable {
    case name = "Name"
    case dateModified = "Date Modified"
    case dateCreated = "Date Created"
}

// MARK: - Service

/// Watches a directory and publishes a tree of markdown/text files.
final class FileExplorerService: ObservableObject {
    /// The root directory being browsed.
    @Published var rootURL: URL?
    /// Recursive tree of markdown/text files, directories with children.
    @Published var tree: [FileNode] = []
    /// Sort order for the file tree.
    @Published var sortOption: SortOption = .name {
        didSet {
            guard let root = rootURL else { return }
            let newTree = buildFileTree(at: root)
            DispatchQueue.main.async {
                self.tree = newTree
            }
        }
    }

    /// Session state persistence (bookmarks, tabs, etc.).
    /// Injected from the app-level owner to maintain a single instance.
    var sessionState: SessionStateService?

    /// The root directory URL that has a security scope active.
    /// Exposed so `SavePipeline` can assert the scope at write time.
    private(set) var scopedURL: URL?
    /// Tracks extra `startAccessingSecurityScopedResource` calls so we can
    /// balance them correctly in `stopAccessIfNeeded`.
    private var extraScopeReferences: Int = 0
    private var fileDescriptor: Int32?
    private var dispatchSource: DispatchSourceFileSystemObject?

    deinit {
        stopWatching()
        stopAccessIfNeeded()
    }

    /// Set a new root directory to browse. The URL may be security-scoped on macOS.
    func openDirectory(_ url: URL) {
        stopWatching()
        stopAccessIfNeeded()

        // Start the security scope on the ORIGINAL URL (comes from NSOpenPanel
        // or resolved bookmark — only these carry security-scoped data).
        let scopeStarted = url.startAccessingSecurityScopedResource()
        if !scopeStarted {
            os_log(.error, log: fileExplorerLog, "openDirectory: startAccessingSecurityScopedResource FAILED for %{public}s", url.path)
        } else {
            os_log(.debug, log: fileExplorerLog, "openDirectory: security scope started for %{public}s", url.path)
        }

        // Keep the ORIGINAL URL as the scoped URL — it carries the
        // security-scope data from NSOpenPanel or bookmark resolution.
        // Only standardizedFileURL would lose the scope.
        scopedURL = url

        // Use the standardized URL for path-based operations so the path
        // matches the standardized paths stored in Tab.path.
        // The sandbox tracks access at the inode level, so the scope
        // started on the original URL covers operations on the
        // standardized path (same inode).
        let standardURL = url.standardizedFileURL
        rootURL = standardURL

        // Persist the bookmark so we can restore this directory on next launch.
        sessionState?.saveDirectoryBookmark(for: url)

        // Build the tree synchronously.
        let newTree = buildFileTree(at: standardURL)
        DispatchQueue.main.async {
            self.tree = newTree
        }

        startWatching(standardURL)
    }

    // MARK: - Tree building

    /// Recursively build a tree of markdown/text files starting at `url`.
    /// - Parameter depth: Current recursion depth (used to cap at 8 levels).
    private func buildFileTree(at url: URL, depth: Int = 0) -> [FileNode] {
        guard depth < 8 else { return [] }

        let contents: [URL]
        do {
            contents = try FileManager.default.contentsOfDirectory(
                at: url,
                includingPropertiesForKeys: [
                    .isDirectoryKey, .isRegularFileKey,
                    .contentModificationDateKey, .creationDateKey
                ],
                options: [.skipsHiddenFiles]
            )
        } catch {
            return []
        }

        // Split into directories and files, sort each group, then put
        // directories first.
        var dirs: [URL] = []
        var files: [URL] = []
        for itemURL in contents {
            let isDir = (try? itemURL.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
            if isDir { dirs.append(itemURL) } else { files.append(itemURL) }
        }

        let sortByName: (URL, URL) -> Bool = { lhs, rhs in
            lhs.lastPathComponent.localizedCaseInsensitiveCompare(rhs.lastPathComponent) == .orderedAscending
        }
        let sortByDateMod: (URL, URL) -> Bool = { lhs, rhs in
            let lhsDate = (try? lhs.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            let rhsDate = (try? rhs.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            return lhsDate > rhsDate
        }
        let sortByDateCreate: (URL, URL) -> Bool = { lhs, rhs in
            let lhsDate = (try? lhs.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast
            let rhsDate = (try? rhs.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast
            return lhsDate > rhsDate
        }

        let comparator: (URL, URL) -> Bool = {
            switch sortOption {
            case .name: return sortByName
            case .dateModified: return sortByDateMod
            case .dateCreated: return sortByDateCreate
            }
        }()

        dirs.sort(by: comparator)
        files.sort(by: comparator)
        let sorted = dirs + files

        return sorted.compactMap { itemURL in
            guard let values = try? itemURL.resourceValues(forKeys: [.isDirectoryKey, .isRegularFileKey]),
                  let isDir = values.isDirectory
            else { return nil }

            let modDate = values.contentModificationDate
            let createDate = values.creationDate

            if isDir {
                // Skip packages and bundle directories
                guard !isPackageURL(itemURL) else { return nil }
                let children = buildFileTree(at: itemURL, depth: depth + 1)
                // Prune empty directories
                guard !children.isEmpty else { return nil }
                return FileNode(url: itemURL, isDirectory: true, modificationDate: modDate, creationDate: createDate, children: children)
            } else {
                guard values.isRegularFile == true else { return nil }
                let ext = itemURL.pathExtension.lowercased()
                guard ext == "md" || ext == "txt" || ext == "markdown" else { return nil }
                return FileNode(url: itemURL, isDirectory: false, modificationDate: modDate, creationDate: createDate, children: nil)
            }
        }
    }

    /// Check whether a URL points to a file-system package (e.g. .rtfd, .playground).
    private func isPackageURL(_ url: URL) -> Bool {
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue else {
            return false
        }
        // Check the package bit via NSURL
        let resourceKey = URLResourceKey.isPackageKey
        guard let values = try? url.resourceValues(forKeys: [resourceKey]),
              let isPkg = values.isPackage
        else { return false }
        return isPkg
    }

    // MARK: - File operations

    /// Create an empty .md file inside the given directory URL and refresh the tree.
    /// Create an empty .md file inside the given directory URL and refresh the tree.
    /// Returns the created file URL so callers can open it immediately.
    @discardableResult
    func createFile(named name: String, in directoryURL: URL) -> URL? {
        let filename = name.hasSuffix(".md") ? name : "\(name).md"
        let fileURL = directoryURL.appendingPathComponent(filename)
        do {
            try "".write(to: fileURL, atomically: true, encoding: .utf8)
            refreshTree()
            return fileURL
        } catch {
            os_log(.error, log: fileExplorerLog, "createFile failed: %{public}s", error.localizedDescription)
            return nil
        }
    }

    /// Move the given file or directory to the Trash and refresh the tree.
    func deleteItem(at url: URL) {
        do {
            try FileManager.default.trashItem(at: url, resultingItemURL: nil)
            refreshTree()
        } catch {
            os_log(.error, log: fileExplorerLog, "deleteItem failed: %{public}s", error.localizedDescription)
        }
    }

    /// Rename the given file or directory and refresh the tree.
    func renameItem(at url: URL, to newName: String) {
        let parent = url.deletingLastPathComponent()
        let newURL = parent.appendingPathComponent(newName)
        do {
            try FileManager.default.moveItem(at: url, to: newURL)
            refreshTree()
        } catch {
            os_log(.error, log: fileExplorerLog, "renameItem failed: %{public}s", error.localizedDescription)
        }
    }

    /// Rebuild the tree from the current root URL.
    private func refreshTree() {
        guard let root = rootURL else { return }
        let newTree = buildFileTree(at: root)
        DispatchQueue.main.async {
            self.tree = newTree
        }
    }

    // MARK: - File system watching

    private func startWatching(_ url: URL) {
        let fd = open(url.path, O_EVTONLY)
        guard fd >= 0 else {
            return
        }
        fileDescriptor = fd

        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd,
            eventMask: [.write, .rename, .delete],
            queue: DispatchQueue.global(qos: .utility)
        )
        dispatchSource = source

        source.setEventHandler { [weak self] in
            guard let self else { return }
            let newTree = self.buildFileTree(at: url)
            DispatchQueue.main.async {
                self.tree = newTree
            }
        }
        source.setCancelHandler {
            close(fd)
        }
        source.resume()
    }

    private func stopWatching() {
        dispatchSource?.cancel()
        dispatchSource = nil
        fileDescriptor = nil
    }

    /// Release the security scope for the current root directory (if any),
    /// balancing any active `startAccessingSecurityScopedResource` calls.
    /// Public so owners can release a scope obtained independently (e.g. one
    /// started by `SessionStateService.loadDirectoryBookmark()`) before
    /// re-acquiring a fresh scope.
    func stopAccess() {
        stopAccessIfNeeded()
    }

    /// Ensure the security scope for the root directory is active.
    /// Safe to call multiple times — each call increments an internal
    /// reference count. Call `releaseSecurityScope()` to balance.
    func retainSecurityScope() {
        guard let url = scopedURL else {
            os_log(.error, log: fileExplorerLog, "retainSecurityScope: scopedURL is nil")
            return
        }
        let ok = url.startAccessingSecurityScopedResource()
        if ok {
            extraScopeReferences += 1
            os_log(.debug, log: fileExplorerLog, "retainSecurityScope: scope retained (count=%d)", extraScopeReferences)
        } else {
            os_log(.error, log: fileExplorerLog, "retainSecurityScope: startAccessingSecurityScopedResource FAILED")
        }
    }

    /// Release one retained security scope reference.
    /// Must be balanced with a prior `retainSecurityScope()` call.
    func releaseSecurityScope() {
        guard extraScopeReferences > 0 else {
            os_log(.debug, log: fileExplorerLog, "releaseSecurityScope: no extra references to release")
            return
        }
        extraScopeReferences -= 1
        scopedURL?.stopAccessingSecurityScopedResource()
        os_log(.debug, log: fileExplorerLog, "releaseSecurityScope: scope released (count=%d)", extraScopeReferences)
    }

    private func stopAccessIfNeeded() {
        // Balance any extra scope references first
        while extraScopeReferences > 0 {
            extraScopeReferences -= 1
            scopedURL?.stopAccessingSecurityScopedResource()
        }
        if let url = scopedURL {
            url.stopAccessingSecurityScopedResource()
            scopedURL = nil
        }
    }
}
