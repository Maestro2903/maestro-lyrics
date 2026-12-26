import AppKit

/// Places a window into a private WindowServer "space" pinned at an absolute
/// level, which is what allows an overlay to remain visible over the macOS
/// lock screen. Uses SkyLight (a private framework) resolved at runtime via
/// dlsym, so a missing symbol degrades to "normal window" instead of crashing.
final class SkyLightOperator {
    static let shared = SkyLightOperator()

    // Absolute space levels (WindowServer).
    //
    // These must NOT be guessed. Of the level constants SkyLight defines, only
    // `kSLSSpaceAbsoluteLevelNotificationCenterAtScreenLock` is exported as a
    // readable symbol - it is the level Notification Center uses to draw over
    // the lock screen, which is exactly what an overlay needs. It is read at
    // runtime so a macOS update that changes the value is picked up; the
    // literal is only a last-resort fallback.
    enum AbsoluteLevel {
        case normal
        case screenLock
    }

    private func levelValue(_ level: AbsoluteLevel) -> Int32 {
        switch level {
        case .normal:
            return 0
        case .screenLock:
            if let handle, let sym = dlsym(handle, "kSLSSpaceAbsoluteLevelNotificationCenterAtScreenLock") {
                return sym.assumingMemoryBound(to: Int32.self).pointee
            }
            return 400
        }
    }

    private typealias MainConnectionIDFn = @convention(c) () -> Int32
    private typealias SpaceCreateFn = @convention(c) (Int32, Int32, CFDictionary?) -> UInt64
    private typealias SpaceSetAbsoluteLevelFn = @convention(c) (Int32, UInt64, Int32) -> Void
    private typealias SpaceAddWindowsFn = @convention(c) (Int32, UInt64, CFArray, Int32) -> Void
    private typealias ShowSpacesFn = @convention(c) (Int32, CFArray) -> Void
    private typealias SpaceDestroyFn = @convention(c) (Int32, UInt64) -> Void

    private var handle: UnsafeMutableRawPointer?
    private var connection: Int32 = 0
    private var space: UInt64 = 0

    /// True when the private API is available and a space was created.
    private(set) var isActive = false

    private init() {
        handle = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/Versions/A/SkyLight",
                        RTLD_NOW)
        if handle == nil { Log.line("skylight: unavailable, lock-screen overlay disabled") }
    }

    private func fn<T>(_ name: String, as type: T.Type) -> T? {
        guard let handle, let sym = dlsym(handle, name) else { return nil }
        return unsafeBitCast(sym, to: type)
    }

    /// Create the elevated space (once) and move `window` into it.
    @discardableResult
    func elevate(_ window: NSWindow, to level: AbsoluteLevel) -> Bool {
        guard let mainConn = fn("SLSMainConnectionID", as: MainConnectionIDFn.self),
              let spaceCreate = fn("SLSSpaceCreate", as: SpaceCreateFn.self),
              let setLevel = fn("SLSSpaceSetAbsoluteLevel", as: SpaceSetAbsoluteLevelFn.self),
              let addWindows = fn("SLSSpaceAddWindowsAndRemoveFromSpaces", as: SpaceAddWindowsFn.self),
              let showSpaces = fn("SLSShowSpaces", as: ShowSpacesFn.self)
        else {
            Log.line("skylight: required symbols missing")
            return false
        }

        if connection == 0 { connection = mainConn() }
        if space == 0 {
            space = spaceCreate(connection, 1, nil)
            guard space != 0 else { Log.line("skylight: space creation failed"); return false }
            let value = levelValue(level)
            setLevel(connection, space, value)
            showSpaces(connection, [space] as CFArray)
            Log.line("skylight: space \(space) at absolute level \(value)")
        }

        let wid = UInt64(window.windowNumber)
        guard wid != 0 else { return false }
        addWindows(connection, space, [wid] as CFArray, 7)
        isActive = true
        return true
    }

    func teardown() {
        guard space != 0, connection != 0,
              let destroy = fn("SLSSpaceDestroy", as: SpaceDestroyFn.self) else { return }
        destroy(connection, space)
        space = 0
        isActive = false
    }
}
