import CoreGraphics
import Foundation

/// A second display for tests, made with private CoreGraphics classes that are looked up by name. Never
/// ships. It disappears when this object does.
final class VirtualDisplay: @unchecked Sendable {
    let id: CGDirectDisplayID
    private let display: NSObject

    /// `width` and `height` are points; a `retina` display has twice as many pixels each way.
    init?(width: Int, height: Int, retina: Bool, serial: Int = 1) {
        // Without a pool of its own, the display lives until some thread happens to drain one.
        guard let display = autoreleasepool(invoking: { Self.make(width: width, height: height, retina: retina, serial: serial) }) else { return nil }
        self.display = display
        id = (display.value(forKey: "displayID") as? NSNumber)?.uint32Value ?? 0
        guard id != 0 else { return nil }
    }

    private static func make(width: Int, height: Int, retina: Bool, serial: Int) -> NSObject? {
        guard let descriptorClass = NSClassFromString("CGVirtualDisplayDescriptor") as? NSObject.Type,
              let settingsClass = NSClassFromString("CGVirtualDisplaySettings") as? NSObject.Type,
              let modeClass = NSClassFromString("CGVirtualDisplayMode"), let displayClass = NSClassFromString("CGVirtualDisplay") else { return nil }
        let scale = retina ? 2 : 1
        let descriptor = descriptorClass.init()
        for (key, value) in ["name": "test-\(serial)", "queue": DispatchQueue.main, "maxPixelsWide": width * scale, "maxPixelsHigh": height * scale,
                             "sizeInMillimeters": NSValue(size: CGSize(width: 300, height: 200)), "productID": 0x1234, "vendorID": 0x3456, "serialNum": serial] as [String: Any] {
            descriptor.setValue(value, forKey: key)
        }
        typealias ModeInit = @convention(c) (AnyObject, Selector, UInt32, UInt32, Double) -> Unmanaged<NSObject>?
        typealias DisplayInit = @convention(c) (AnyObject, Selector, NSObject) -> Unmanaged<NSObject>?
        let modeSelector = NSSelectorFromString("initWithWidth:height:refreshRate:"), displaySelector = NSSelectorFromString("initWithDescriptor:")
        guard let modeInit = class_getMethodImplementation(modeClass, modeSelector), let displayInit = class_getMethodImplementation(displayClass, displaySelector),
              let rawMode = class_createInstance(modeClass, 0) as? NSObject, let rawDisplay = class_createInstance(displayClass, 0) as? NSObject,
              let mode = unsafeBitCast(modeInit, to: ModeInit.self)(rawMode, modeSelector, UInt32(width), UInt32(height), 60)?.takeUnretainedValue(),
              let display = unsafeBitCast(displayInit, to: DisplayInit.self)(rawDisplay, displaySelector, descriptor)?.takeUnretainedValue() else { return nil }
        let settings = settingsClass.init()
        settings.setValue(retina ? 1 : 0, forKey: "hiDPI")
        settings.setValue([mode], forKey: "modes")
        _ = display.perform(NSSelectorFromString("applySettings:"), with: settings)
        return display
    }

    /// Places the display at global top-left points.
    func move(x: Int32, y: Int32) {
        var config: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&config) == .success else { return }
        CGConfigureDisplayOrigin(config, id, x, y)
        CGCompleteDisplayConfiguration(config, .forSession)
    }
}
