//
//  OpenRequestService.swift
//  Marker
//
//  Created by Cillian on 17/07/2026.
//

import Foundation
import Combine
import OSLog

private let openRequestLog = OSLog(subsystem: "com.marker.app", category: "open-request")

/// Buffers file URLs the system asks Marker to open (a double-click in Finder
/// or an "Open With" invocation) and exposes them to the active window's
/// `ContentView`.
///
/// `onOpenURL` on a `Scene` can fire before the window's view has wired up its
/// observers (especially at launch), so we queue requests here at the app level
/// and let the content view drain the queue when it is ready.
final class OpenRequestService: ObservableObject {
    /// Pending external file URLs awaiting opening in a tab/window.
    @Published private(set) var pendingURLs: [URL] = []

    /// Enqueue a URL delivered by the system.
    /// De-duplicates exact duplicates that may arrive from multiple handlers.
    /// - Parameter url: The file URL the system wants opened.
    func enqueue(_ url: URL) {
        os_log(.debug, log: openRequestLog, "enqueue open request: %{public}s", url.path)
        // Drop an already-queued identical URL.
        guard !pendingURLs.contains(where: { $0 == url }) else { return }
        pendingURLs.append(url)
    }

    /// Remove a specific URL after it has been opened.
    func consume(_ url: URL) {
        if let idx = pendingURLs.firstIndex(where: { $0 == url }) {
            pendingURLs.remove(at: idx)
        }
    }
}
