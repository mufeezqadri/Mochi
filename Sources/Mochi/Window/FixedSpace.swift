import AppKit

/// A window-server space of its own, above every desktop, for windows that
/// must not move when the user switches desktops.
///
/// `.canJoinAllSpaces` + `.stationary` keep a window on every desktop, but
/// during the switch animation macOS still slides it out with the old desktop
/// and back in with the new one. A window in this space takes no part in the
/// animation, so the notch stays exactly where the camera housing is.
///
/// This uses SkyLight's private space calls (as other notch apps do). They are
/// looked up at run time, so if a future macOS removes them nothing breaks:
/// `isAvailable` is false and the windows keep their normal behaviour.
@MainActor
final class FixedSpace {
    private typealias DefaultConnection = @convention(c) () -> Int32
    private typealias SpaceCreate = @convention(c) (Int32, Int, CFDictionary?) -> UInt64
    private typealias SpaceSetLevel = @convention(c) (Int32, UInt64, Int32) -> Int32
    private typealias SpacesCall = @convention(c) (Int32, CFArray) -> Int32
    private typealias WindowsSpacesCall = @convention(c) (Int32, CFArray, CFArray) -> Int32
    private typealias SpaceDestroy = @convention(c) (Int32, UInt64) -> Int32

    private struct API {
        let connection: DefaultConnection
        let create: SpaceCreate
        let setLevel: SpaceSetLevel
        let show: SpacesCall
        let hide: SpacesCall
        let add: WindowsSpacesCall
        let remove: WindowsSpacesCall
        let destroy: SpaceDestroy

        static let shared: API? = {
            let paths = [
                "/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight",
                "/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics",
            ]
            for path in paths {
                guard let handle = dlopen(path, RTLD_LAZY) else { continue }
                func load<T>(_ name: String, as _: T.Type) -> T? {
                    dlsym(handle, name).map { unsafeBitCast($0, to: T.self) }
                }
                if let connection = load("_CGSDefaultConnection", as: DefaultConnection.self),
                   let create = load("CGSSpaceCreate", as: SpaceCreate.self),
                   let setLevel = load("CGSSpaceSetAbsoluteLevel", as: SpaceSetLevel.self),
                   let show = load("CGSShowSpaces", as: SpacesCall.self),
                   let hide = load("CGSHideSpaces", as: SpacesCall.self),
                   let add = load("CGSAddWindowsToSpaces", as: WindowsSpacesCall.self),
                   let remove = load("CGSRemoveWindowsFromSpaces", as: WindowsSpacesCall.self),
                   let destroy = load("CGSSpaceDestroy", as: SpaceDestroy.self) {
                    return API(connection: connection, create: create, setLevel: setLevel, show: show,
                               hide: hide, add: add, remove: remove, destroy: destroy)
                }
            }
            return nil
        }()
    }

    private let api: API?
    private let space: UInt64
    private var windowNumbers: Set<Int> = []

    /// Above every desktop and full-screen app.
    init(level: Int32 = Int32.max) {
        api = API.shared
        guard let api else { space = 0; return }
        let connection = api.connection()
        space = api.create(connection, 1, nil)
        guard space != 0 else { return }
        _ = api.setLevel(connection, space, level)
        _ = api.show(connection, [NSNumber(value: space)] as CFArray)
    }

    var isAvailable: Bool { api != nil && space != 0 }

    /// Puts `window` in the space (no-op when unavailable or already there).
    func add(_ window: NSWindow) {
        guard let api, space != 0, window.windowNumber > 0,
              windowNumbers.insert(window.windowNumber).inserted else { return }
        _ = api.add(api.connection(), [NSNumber(value: window.windowNumber)] as CFArray,
                    [NSNumber(value: space)] as CFArray)
    }

    func remove(_ window: NSWindow) {
        guard let api, space != 0, windowNumbers.remove(window.windowNumber) != nil else { return }
        _ = api.remove(api.connection(), [NSNumber(value: window.windowNumber)] as CFArray,
                       [NSNumber(value: space)] as CFArray)
    }

    deinit {
        guard let api, space != 0 else { return }
        let connection = api.connection()
        _ = api.hide(connection, [NSNumber(value: space)] as CFArray)
        _ = api.destroy(connection, space)
    }
}
