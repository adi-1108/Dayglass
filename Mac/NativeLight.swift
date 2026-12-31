import CoreGraphics
import Foundation

/// Apple exposes these controls through private frameworks. Resolve each
/// capability at runtime so unsupported panels and future macOS versions can
/// fall back without an unresolved symbol preventing Dayglass from launching.
@MainActor final class NativeLight {
    private typealias Capability = @convention(c) (CGDirectDisplayID) -> Bool
    private typealias GetLight = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias SetLight = @convention(c) (CGDirectDisplayID, Float) -> Int32
    private typealias GetAuto = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<UInt8>) -> Int32
    private typealias SetAuto = @convention(c) (CGDirectDisplayID, UInt8) -> Int32
    private typealias Property = @convention(c) (AnyObject, Selector, NSString, UInt64) -> Unmanaged<AnyObject>?

    // Keep the framework handles alive for the lifetime of the process.
    private static let services = dlopen(
        "/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_LAZY | RTLD_LOCAL)

    private static func resolve<T>(_ name: String, as type: T.Type) -> T? {
        guard let services, let pointer = dlsym(services, name) else { return nil }
        return unsafeBitCast(pointer, to: type)
    }

    private static let canAdjust = resolve("DisplayServicesCanChangeBrightness", as: Capability.self)
    private static let getLight = resolve("DisplayServicesGetBrightness", as: GetLight.self)
    private static let setLight = resolve("DisplayServicesSetBrightness", as: SetLight.self)
    private static let hasAuto = resolve("DisplayServicesHasAmbientLightCompensation", as: Capability.self)
    private static let getAuto = resolve("DisplayServicesAmbientLightCompensationEnabled", as: GetAuto.self)
    private static let setAuto = resolve("DisplayServicesEnableAmbientLightCompensation", as: SetAuto.self)
    private static let clientClass: NSObject.Type? = {
        guard
            dlopen("/System/Library/PrivateFrameworks/CoreBrightness.framework/CoreBrightness", RTLD_LAZY | RTLD_LOCAL)
                != nil
        else { return nil }
        return NSClassFromString("BrightnessSystemClient") as? NSObject.Type
    }()

    private lazy var client = Self.clientClass?.init()
    private let unavailable = NativeError(message: "This display doesn’t support that brightness control.")

    private struct NativeError: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    func read(_ key: String, id: CGDirectDisplayID) throws -> String {
        guard id != 0, CGDisplayIsOnline(id) != 0 else { throw unavailable }
        switch key {
        case "brightness":
            var level = Float.nan
            guard Self.canAdjust?(id) == true, Self.setLight != nil, Self.getLight?(id, &level) == 0,
                (0...1).contains(level)
            else { throw unavailable }
            return String(level)
        case "autoBrightness":
            var automatic = UInt8.max
            guard Self.hasAuto?(id) == true, Self.setAuto != nil, Self.getAuto?(id, &automatic) == 0, automatic <= 1
            else { throw unavailable }
            return automatic == 1 ? "on" : "off"
        case "brightnessNits":
            // Ask for physical nits directly. Nominal white and the nonlinear
            // user-facing slider cannot give the panel's current luminance.
            let selector = NSSelectorFromString("copyPropertyForKey:andDisplay:")
            guard Self.canAdjust?(id) == true, let client, client.responds(to: selector),
                let method = client.method(for: selector)
            else { throw unavailable }
            let copyProperty = unsafeBitCast(method, to: Property.self)
            let result = copyProperty(client, selector, "NitsPhysical", UInt64(id))?.takeRetainedValue()
            guard let nits = (result as? NSNumber)?.doubleValue, nits.isFinite, nits > 0 else { throw unavailable }
            return String(nits)
        default: throw unavailable
        }
    }

    func write(_ key: String, value: String, id: CGDirectDisplayID) throws {
        guard id != 0, CGDisplayIsOnline(id) != 0 else { throw unavailable }
        let status: Int32
        switch key {
        case "brightness":
            guard let level = Float(value), (0.05...1).contains(level), Self.canAdjust?(id) == true,
                let set = Self.setLight
            else { throw unavailable }
            status = set(id, level)
        case "autoBrightness":
            guard value == "on" || value == "off", Self.hasAuto?(id) == true, let set = Self.setAuto
            else { throw unavailable }
            status = set(id, value == "on" ? 1 : 0)
        default: throw unavailable
        }
        guard status == 0 else { throw NativeError(message: "macOS refused the brightness change (\(status)).") }
    }
}
