//
//  VisualEffectView.swift
//  Marker
//
//  Created by Cillian on 13/07/2026.
//

import SwiftUI
import AppKit

// MARK: - Visual effect (frosted blur)

/// An `NSViewRepresentable` wrapping `NSVisualEffectView` for the "frosted" material style.
/// Provides the standard macOS translucency seen in apps like Bear, Obsidian, and Xcode.
struct VisualEffectView: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .hudWindow
    var blending: NSVisualEffectView.BlendingMode = .behindWindow
    var state: NSVisualEffectView.State = .active

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blending
        view.state = state
        view.isEmphasized = true
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {
        view.material = material
        view.blendingMode = blending
        view.state = state
    }
}

// MARK: - Glass effect (macOS 26+ NSGlassEffectView)

/// Wraps `NSGlassEffectView` for true liquid glass on macOS 26+.
/// On pre-26, falls back to a transparent view — the blur is provided by
/// `WindowBlur.applyGlassBlur(to:)` at the window level via the private
/// `CGSSetWindowBackgroundBlurRadius` CGS API.
@available(macOS 26.0, *)
private class GlassNSView: NSView {
    private let glassView = NSGlassEffectView()

    init(style: NSGlassEffectView.Style, tintOpacity: Double) {
        super.init(frame: .zero)
        glassView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(glassView)
        NSLayoutConstraint.activate([
            glassView.topAnchor.constraint(equalTo: topAnchor),
            glassView.leadingAnchor.constraint(equalTo: leadingAnchor),
            glassView.bottomAnchor.constraint(equalTo: bottomAnchor),
            glassView.trailingAnchor.constraint(equalTo: trailingAnchor),
        ])
        glassView.style = style
        glassView.cornerRadius = 16
        update(tintOpacity: tintOpacity)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func update(tintOpacity: Double) {
        // NOTE: NSGlassEffectView ties visibility to tintColor — without a
        // tint the glass morphing is invisible, but any non-zero tint on a
        // background color adds a white/gray cast. The slider is mapped to
        // a capped range (0.1–0.35) to keep the morphing visible while
        // minimising the white fog.
        //
        // alphaValue on the wrapper cannot be used for opacity control
        // because it breaks NSGlassEffectView's window-server compositing.
        //
        // Ghostty avoids this entirely by using CGSSetWindowBackgroundBlurRadius
        // (sentinel -1) as its primary path even on macOS 26+, skipping
        // NSGlassEffectView. That CGS API produces clear glass without
        // needing a tint. Future work: adopt the same approach.
        let tintAlpha = 0.1 + tintOpacity * 0.25
        glassView.tintColor = NSColor.windowBackgroundColor
            .withAlphaComponent(tintAlpha)
    }
}

// MARK: - Glass style (opaque to compile against pre-26 SDKs)

/// Opaque representation of `NSGlassEffectView.Style` so `GlassEffectView`
/// compiles against deployment targets older than macOS 26.
enum GlassStyle: Int {
    /// Clear liquid glass — minimal white fogging, closest to Ghostty's
    /// `macos-glass-clear`. The default for Marker.
    case clear = 0
    case regular = 1

    @available(macOS 26.0, *)
    var native: NSGlassEffectView.Style {
        switch self {
        case .clear: return .regular  // fallback: .clear may not exist in all 26.x SDKs
        case .regular: return .regular
        }
    }
}

/// SwiftUI representable for the macOS 26+ liquid glass effect.
///
/// Uses `NSGlassEffectView.Style.regular` with a subtle tint from
/// `windowBackgroundColor` to avoid the white fogging that
/// `controlBackgroundColor` produced.
///
/// The `tintOpacity` controls the tint alpha (scaled down):
///  - 0.0 = no tint, bare glass morphing (most see-through)
///  - 1.0 = strongest tint (least see-through)
struct GlassEffectView: NSViewRepresentable {
    var style: GlassStyle = .regular
    var tintOpacity: Double = 0.85

    func makeNSView(context: Context) -> NSView {
        if #available(macOS 26.0, *) {
            return GlassNSView(style: style.native, tintOpacity: tintOpacity)
        }
        // Pre-macOS 26: transparent placeholder — blur comes from
        // the CGS API applied at the window level.
        return NSView()
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        if #available(macOS 26.0, *) {
            guard let glass = nsView as? GlassNSView else { return }
            glass.update(tintOpacity: tintOpacity)
        }
    }
}

// MARK: - Window blur (private CGS API)

/// Matches Ghostty's use of `CGSSetWindowBackgroundBlurRadius` with sentinel
/// values for glass effects. This is a private CoreGraphics API shared by
/// Terminal.app, iTerm2, Ghostty, and most other macOS terminal emulators.
///
/// Used as a fallback on macOS < 26 where `NSGlassEffectView` is unavailable.
enum WindowBlur {
    /// Applies the macos-glass-regular blur to a window.
    static func applyGlassBlur(to window: NSWindow) {
        let radius: Int32 = -1  // Sentinel for macos-glass-regular
        setWindowBackgroundBlur(window: window, radius: radius)
    }

    private static let setBlur: (@convention(c) (Int, Int, Int32) -> Int32)? = {
        let handle = dlopen(nil, RTLD_NOLOAD)
        guard let sym = dlsym(handle, "CGSSetWindowBackgroundBlurRadius") else { return nil }
        return unsafeBitCast(sym, to: (@convention(c) (Int, Int, Int32) -> Int32).self)
    }()

    private static let defaultConnection: (@convention(c) () -> Int)? = {
        let handle = dlopen(nil, RTLD_NOLOAD)
        guard let sym = dlsym(handle, "CGSDefaultConnectionForThread") else { return nil }
        return unsafeBitCast(sym, to: (@convention(c) () -> Int).self)
    }()

    private static func setWindowBackgroundBlur(window: NSWindow, radius: Int32) {
        guard let setBlur, let defaultConnection else { return }
        let conn = defaultConnection()
        let winNum = window.windowNumber
        _ = setBlur(conn, winNum, radius)
    }
}

// MARK: - Window accessor

/// An `NSViewRepresentable` that provides access to the enclosing `NSWindow`.
/// Used to apply window-level properties from SwiftUI (titlebar, transparency).
struct WindowAccessor: NSViewRepresentable {
    var configure: (NSWindow?) -> Void

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async { configure(view.window) }
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {
        DispatchQueue.main.async { configure(view.window) }
    }
}
