//
//  Tab.swift
//  Marker
//
//  Created by Cillian on 09/07/2026.
//

import Foundation
import Combine
import OSLog

private let saveLog = OSLog(subsystem: "com.marker.app", category: "save")

/// A single open document tab.
final class Tab: ObservableObject, Identifiable {
    let id: String
    let documentId: String
    var path: String?
    @Published var title: String
    @Published var text: String
    @Published var isDirty: Bool = false
    @Published var frontMatter: FrontMatter?
    @Published var tags: [String] = []

    /// The current filename on disk (last path component), or "Untitled"
    /// when no path is set. Unlike `title`, this is never derived from
    /// front matter — it always reflects the filesystem name.
    var filename: String {
        if let path {
            return URL(fileURLWithPath: path).lastPathComponent
        }
        return "Untitled"
    }

    /// `true` when this tab was opened from outside the sidebar's root
    /// directory (e.g. double-clicked in Finder, dragged from outside, or
    /// opened via a system "Open With"). Such tabs are not shown in the
    /// file-tree sidebar and rely on their own per-file security scope rather
    /// than the directory's scoped bookmark.
    let isExternal: Bool

    /// For externally-opened files, the original URL handed to us by the
    /// system. macOS grants this URL a security scope that lets us read/write
    /// it in place even under App Sandbox. `nil` for files inside the sidebar
    /// root (those use the directory's scoped bookmark instead).
    private let securityScopedFileURL: URL?

    private var savedText: String

    convenience init(path: String?) {
        self.init(path: path, isExternal: false, securityScopedFileURL: nil)
    }

    /// Open a file by URL that lives outside the sidebar root (system-opened).
    /// The URL is assumed to already be security-scoped by the system (as
    /// passed to `onOpenURL` / drag-and-drop). We start its scope immediately
    /// so the file can be read/written in place.
    /// - Parameter url: The file URL to open.
    convenience init(externalURL url: URL) {
        self.init(path: url.path, isExternal: true, securityScopedFileURL: url)
    }

    private init(path: String?, isExternal: Bool, securityScopedFileURL: URL?) {
        let uuid = UUID().uuidString
        self.id = uuid
        self.documentId = uuid
        self.path = path
        self.isExternal = isExternal
        self.securityScopedFileURL = securityScopedFileURL

        // For external files, activate the security scope before touching disk.
        let scopeActive = securityScopedFileURL?.startAccessingSecurityScopedResource() ?? false
        if isExternal, !scopeActive {
            os_log(.error, log: saveLog, "external tab: failed to start security scope for %{public}s",
                   securityScopedFileURL?.path ?? "nil")
        }

        let loaded: String
        if let path = path, let data = try? String(contentsOfFile: path, encoding: .utf8) {
            loaded = data
        } else {
            loaded = ""
        }
        self.text = loaded
        self.savedText = loaded
        // Parse front matter and tags; use local variable for title so we
        // don't access self before all stored properties are initialised.
        let fm = FrontMatterParser.parse(from: loaded)
        self.frontMatter = fm
        self.tags = TagParser.parseTags(from: loaded)
        if let fmTitle = fm?.title, !fmTitle.isEmpty {
            self.title = fmTitle
        } else {
            self.title = path
                .flatMap { URL(fileURLWithPath: $0).lastPathComponent }
                ?? "Untitled"
        }
    }

    /// Call after the binding reports a change to mark the tab dirty.
    func markEdited() {
        if text != savedText {
            isDirty = true
        }
    }

    /// Replace this tab's contents with a different file (reuses the tab).
    /// Clears dirty state and loads the new file from disk.
    func replaceContents(withFileAt newPath: String) {
        let resolved = (newPath as NSString).standardizingPath
        path = resolved
        if let data = try? String(contentsOfFile: resolved, encoding: .utf8) {
            text = data
        } else {
            text = ""
        }
        savedText = text
        isDirty = false
        frontMatter = FrontMatterParser.parse(from: text)
        tags = TagParser.parseTags(from: text)
        // Prefer front-matter title over filename
        if let fmTitle = frontMatter?.title, !fmTitle.isEmpty {
            title = fmTitle
        } else {
            title = URL(fileURLWithPath: resolved).lastPathComponent
        }
    }

    /// Persist the current text to disk and clear dirty flag.
    /// Returns `false` if the tab has no path (untitled) — the caller should
    /// prompt for a save location via NSSavePanel and call `save(to:)` instead.
    /// - Parameter securityScopedRoot: root directory URL with an active security
    ///   scope, passed to SavePipeline to assert at write time. Ignored for
    /// externally-opened tabs, which carry their own per-file scope.
    func save(securityScopedRoot: URL? = nil) throws -> Bool {
        guard let path = path else {
            os_log(.debug, log: saveLog, "save: no path — untitled tab")
            return false
        }
        os_log(.debug, log: saveLog, "save: writing %{public}s (%d chars, preview: %{public}s)",
               path, text.count, String(text.prefix(60)))
        // Externally-opened files use their own per-file security scope rather
        // than the sidebar directory's scope.
        let scopeURL = isExternal ? securityScopedFileURL : securityScopedRoot
        try SavePipeline.write(text, to: URL(fileURLWithPath: path), securityScopedRoot: scopeURL)
        savedText = text
        isDirty = false
        reparseMetadata()
        os_log(.debug, log: saveLog, "save: completed %{public}s", path)
        return true
    }

    /// Save the current text to a specific file URL and update the tab's path.
    /// - Parameter securityScopedRoot: root directory URL with an active security
    ///   scope, passed to SavePipeline to assert at write time. Ignored for
    /// externally-opened tabs, which carry their own per-file scope.
    func save(to url: URL, securityScopedRoot: URL? = nil) throws {
        os_log(.debug, log: saveLog, "save(to:): %{public}s (%d chars, preview: %{public}s)",
               url.path, text.count, String(text.prefix(60)))
        let scopeURL = isExternal ? securityScopedFileURL : securityScopedRoot
        try SavePipeline.write(text, to: url, securityScopedRoot: scopeURL)
        path = url.path
        savedText = text
        isDirty = false
        reparseMetadata()
        os_log(.debug, log: saveLog, "save(to:): completed %{public}s", url.path)
    }

    /// Rename the file on disk to `newName` and update this tab's path.
    /// The tab's `title` is also updated to match the new filename (unless
    /// a front-matter title is present, in which case `reparseMetadata()`
    /// preserves it).
    /// - Parameters:
    ///   - newName: The new filename (including extension, e.g. "notes.md").
    ///   - securityScopedRoot: Root directory URL with an active security
    ///     scope. Ignored for externally-opened tabs.
    func renameFile(to newName: String, securityScopedRoot: URL? = nil) throws {
        guard let oldPath = path else {
            os_log(.error, log: saveLog, "renameFile: no path — cannot rename untitled tab")
            throw RenameError.noPath
        }
        let oldURL = URL(fileURLWithPath: oldPath)
        let newURL = oldURL.deletingLastPathComponent().appendingPathComponent(newName)

        // Externally-opened files use their own per-file security scope.
        let scopeURL = isExternal ? securityScopedFileURL : securityScopedRoot
        let scopeWasStarted = scopeURL?.startAccessingSecurityScopedResource() ?? false
        defer {
            if scopeWasStarted {
                scopeURL?.stopAccessingSecurityScopedResource()
            }
        }

        os_log(.debug, log: saveLog, "renameFile: %{public}s → %{public}s", oldPath, newURL.path)
        try FileManager.default.moveItem(at: oldURL, to: newURL)

        path = newURL.path
        reparseMetadata()
        os_log(.debug, log: saveLog, "renameFile: completed → %{public}s", newURL.path)
    }

    /// Reload from disk, discarding in-memory edits.
    func reload() throws {
        guard let path = path else { return }
        let loaded = try String(contentsOfFile: path, encoding: .utf8)
        text = loaded
        savedText = loaded
        isDirty = false
        reparseMetadata()
    }

    // MARK: - Metadata

    /// Re-parse front matter and tags from the current text and update
    /// the display title if a front-matter title is present.
    private func reparseMetadata() {
        frontMatter = FrontMatterParser.parse(from: text)
        tags = TagParser.parseTags(from: text)
        if let fmTitle = frontMatter?.title, !fmTitle.isEmpty {
            title = fmTitle
        } else if let path {
            title = URL(fileURLWithPath: path).lastPathComponent
        } else {
            title = "Untitled"
        }
    }

    // MARK: - Errors

    enum RenameError: Error, CustomStringConvertible, LocalizedError {
        case noPath
        var description: String { "Cannot rename — no file path (untitled tab)" }
        var errorDescription: String? { description }
    }

    // MARK: - Security scope lifecycle

    /// Release the per-file security scope when the tab is discarded.
    /// Balances the `startAccessingSecurityScopedResource()` performed in the
    /// designated initializer for externally-opened files.
    deinit {
        if isExternal, let url = securityScopedFileURL {
            url.stopAccessingSecurityScopedResource()
            os_log(.debug, log: saveLog, "deinit: stopped security scope for %{public}s", url.path)
        }
    }
}
