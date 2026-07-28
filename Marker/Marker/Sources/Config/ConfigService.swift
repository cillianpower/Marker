//
//  ConfigService.swift
//  Marker
//
//  Created by Cillian on 17/07/2026.
//

import Foundation
import Combine
import OSLog

private let configLog = OSLog(subsystem: "com.marker.app", category: "config")

/// Reads Marker's optional TOML config file and surfaces simple boolean toggles.
///
/// Location (first one that exists wins):
///   1. `~/Library/Application Support/Marker/config.toml`
///   2. `~/.config/marker/config.toml`
///
/// Only a small, well-defined set of keys is parsed (a deliberately minimal
/// TOML reader — not a full parser). Unknown keys are ignored. If the file is
/// absent or malformed, every toggle falls back to its default, so the app
/// behaves identically to before this feature existed.
///
/// Thread safety: `init()` is fast (no I/O).  Call `reload()` to read the
/// config file; it performs I/O on a background queue and publishes updated
/// values on the main actor.  There is no file-watching source — avoiding
/// sandboxed `O_EVTONLY` hangs that can deadlock scene creation.
final class ConfigService: ObservableObject {
    /// Require a confirmation prompt before closing a tab whose file lives
    /// outside the sidebar's root directory (externally-opened / "orphan" tab).
    /// Default: `true`. Disable via `require_external_tab_close_prompt = false`
    /// in the config file.
    @Published var requireExternalTabClosePrompt: Bool = true

    /// How externally-opened files (double-clicked .md from Finder, etc.) are
    /// opened. `true` → new tab in the current window (seamless); `false` →
    /// new window. Default: `true`. Config key:
    /// `open_external_files_in_new_tab`.
    @Published var openExternalFilesInNewTab: Bool = true

    // MARK: - Init

    /// Creates the service with default values (no I/O).
    /// Call `reload()` to read the config file asynchronously.
    init() {
        // Schedule an async load — config values are read on a background
        // queue and @Published updates are dispatched to the main actor.
        // This avoids blocking the main thread (and the Settings scene
        // creation path) with synchronous sandboxed file I/O.
        reload()
    }

    // MARK: - Location resolution

    /// Returns the first existing config file URL, or nil if none is present.
    private func configURL() -> URL? {
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser
        let candidates = [
            home.appendingPathComponent("Library/Application Support/Marker/config.toml"),
            home.appendingPathComponent(".config/marker/config.toml"),
        ]
        return candidates.first { fm.fileExists(atPath: $0.path) }
    }

    // MARK: - Parsing

    /// Reload the config file asynchronously, updating published toggles.
    ///
    /// I/O is performed off the main thread.  `@Published` property writes
    /// are dispatched back to the main actor to satisfy SwiftUI's
    /// requirement that ObservableObject mutations happen on the main thread.
    func reload() {
        // Capture the URL (fast, in-memory) so the background closure
        // doesn't race with filesystem changes.
        guard let url = configURL() else {
            os_log(.debug, log: configLog, "no config file found — using defaults")
            return
        }
        let urlPath = url.path

        DispatchQueue.global(qos: .utility).async { [weak self] in
            guard let raw = try? String(contentsOfFile: urlPath, encoding: .utf8) else {
                os_log(.error, log: configLog, "failed to read config at %{public}s", urlPath)
                return
            }
            let values = Self.parseTOML(raw)
            os_log(.debug, log: configLog, "parsed config: %{public}s", values.description)

            let promptValue = values["require_external_tab_close_prompt"].flatMap({ Self.bool(from: $0) })
            let openTabValue = values["open_external_files_in_new_tab"].flatMap({ Self.bool(from: $0) })

            DispatchQueue.main.async {
                guard let self else { return }
                if let v = promptValue {
                    self.requireExternalTabClosePrompt = v
                    UserDefaults.standard.set(v, forKey: "config_require_external_tab_close_prompt")
                }
                if let v = openTabValue {
                    self.openExternalFilesInNewTab = v
                    UserDefaults.standard.set(v, forKey: "config_open_external_files_in_new_tab")
                }
            }
        }
    }

    /// Minimal TOML parser: handles top-level `key = value` boolean/string/int
    /// entries only (no sections, no arrays). Good enough for Marker's toggles.
    private static func parseTOML(_ text: String) -> [String: String] {
        var result: [String: String] = [:]
        for line in text.split(separator: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            // Skip blanks and comments.
            guard !trimmed.isEmpty, !trimmed.hasPrefix("#"), !trimmed.hasPrefix("//") else { continue }
            // Skip section headers like [editor].
            if trimmed.hasPrefix("[") { continue }
            guard let eq = trimmed.firstIndex(of: "=") else { continue }
            let key = trimmed[..<eq].trimmingCharacters(in: .whitespaces)
            let value = trimmed[trimmed.index(after: eq)...].trimmingCharacters(in: .whitespaces)
            guard !key.isEmpty else { continue }
            result[key] = String(value)
        }
        return result
    }

    /// Parse a TOML boolean / numeric-as-boolean into a Swift Bool.
    private static func bool(from value: String) -> Bool? {
        let normalized = value.lowercased()
            .trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
        switch normalized {
        case "true", "yes", "1", "on": return true
        case "false", "no", "0", "off": return false
        default: return nil
        }
    }
}
