import CoreFoundation
import Foundation
import IOKit.hid

private let gaimeVendorID: Int = 0x2e2c
private let gaimeProductID: Int = 0x0631

@main
struct gaime_controller {
    static func main() {
        let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        let matching: [String: Any] = [
            kIOHIDVendorIDKey as String: gaimeVendorID,
            kIOHIDProductIDKey as String: gaimeProductID,
        ]

        IOHIDManagerSetDeviceMatching(manager, NSDictionary(dictionary: matching) as CFDictionary)


        guard let deviceSet = IOHIDManagerCopyDevices(manager) else {
            print("No matching G’AIM’E HID interfaces found.")
            return
        }

        let devices = deviceSet as! Set<IOHIDDevice>
        guard !devices.isEmpty else {
            print("No matching G’AIM’E HID interfaces found.")
            return
        }

        print("Found \(devices.count) matching G’AIM’E HID interface(s):")
        for (index, device) in devices.enumerated() {
            print("\nInterface \(index + 1)")
            print("  Product:     \(property(kIOHIDProductKey, from: device))")
            print("  Vendor ID:   \(property(kIOHIDVendorIDKey, from: device))")
            print("  Product ID:  \(property(kIOHIDProductIDKey, from: device))")
            print("  Usage Page:  \(property(kIOHIDPrimaryUsagePageKey, from: device))")
            print("  Usage:       \(property(kIOHIDPrimaryUsageKey, from: device))")
            print("  Transport:   \(property(kIOHIDTransportKey, from: device))")
            print("  Location ID: \(property(kIOHIDLocationIDKey, from: device))")
            print("  Registry ID: \(registryID(of: device))")
        }
    }

    private static func property(_ key: String, from device: IOHIDDevice) -> String {
        let cfKey = key.withCString {
            CFStringCreateWithCString(kCFAllocatorDefault, $0, CFStringBuiltInEncodings.UTF8.rawValue)
        }
        guard let cfKey,
              let value = IOHIDDeviceGetProperty(device, cfKey)
        else {
            return "(unavailable)"
        }
        return String(describing: value)
    }

    private static func registryID(of device: IOHIDDevice) -> String {
        var identifier: UInt64 = 0
        let result = IORegistryEntryGetRegistryEntryID(IOHIDDeviceGetService(device), &identifier)
        guard result == kIOReturnSuccess else {
            return "(unavailable)"
        }
        return "0x\(String(identifier, radix: 16))"
    }
}
