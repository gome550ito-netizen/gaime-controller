import CoreFoundation
import Foundation
import IOKit.hid

private let gaimeVendorID: Int = 0x2e2c
private let gaimeProductID: Int = 0x0631
private let observationDuration: CFTimeInterval = 15

private let inputValueCallback: IOHIDValueCallback = { _, result, _, value in
    guard result == kIOReturnSuccess else {
        print("Input callback failed (IOReturn: \(result)).")
        return
    }

    let element = IOHIDValueGetElement(value)
    let page = IOHIDElementGetUsagePage(element)
    let usage = IOHIDElementGetUsage(element)
    let reportID = IOHIDElementGetReportID(element)
    let integerValue = IOHIDValueGetIntegerValue(value)
    print(
        "Input: page=0x\(String(page, radix: 16)) " +
        "usage=0x\(String(usage, radix: 16)) reportID=\(reportID) " +
        "value=\(integerValue)"
    )
}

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
        let runLoopMode = CFRunLoopMode.defaultMode!
        var openedDevices: [IOHIDDevice] = []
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
            printElements(of: device)

            let result = IOHIDDeviceOpen(device, IOOptionBits(kIOHIDOptionsTypeNone))
            guard result == kIOReturnSuccess else {
                print("  Open:        failed (IOReturn: \(result))")
                continue
            }

            print("  Open:        succeeded (non-exclusive)")
            openedDevices.append(device)
            IOHIDDeviceRegisterInputValueCallback(device, inputValueCallback, nil)
            IOHIDDeviceScheduleWithRunLoop(device, CFRunLoopGetCurrent(), runLoopMode.rawValue)
        }

        guard !openedDevices.isEmpty else {
            print("No interfaces could be opened; input observation skipped.")
            return
        }

        print("\nObserving input values for \(Int(observationDuration)) seconds. Move/trigger the G’AIM’E now.")
        CFRunLoopRunInMode(runLoopMode, observationDuration, false)

        for device in openedDevices {
            IOHIDDeviceUnscheduleFromRunLoop(device, CFRunLoopGetCurrent(), runLoopMode.rawValue)
            IOHIDDeviceClose(device, IOOptionBits(kIOHIDOptionsTypeNone))
        }
        print("Input observation finished; all opened interfaces were closed.")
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

    private static func printElements(of device: IOHIDDevice) {
        guard let copiedElements = IOHIDDeviceCopyMatchingElements(
            device,
            nil,
            IOOptionBits(kIOHIDOptionsTypeNone)
        ), let elements = copiedElements as? [IOHIDElement] else {
            print("  Elements:    (unavailable)")
            return
        }

        print("  Elements (\(elements.count)): ")
        for element in elements {
            let page = IOHIDElementGetUsagePage(element)
            let usage = IOHIDElementGetUsage(element)
            let reportID = IOHIDElementGetReportID(element)
            let reportSize = IOHIDElementGetReportSize(element)
            let reportCount = IOHIDElementGetReportCount(element)
            let logicalMin = IOHIDElementGetLogicalMin(element)
            let logicalMax = IOHIDElementGetLogicalMax(element)
            print(
                "    type=\(IOHIDElementGetType(element)) " +
                "page=0x\(String(page, radix: 16)) usage=0x\(String(usage, radix: 16)) " +
                "reportID=\(reportID) size=\(reportSize) count=\(reportCount) " +
                "logical=\(logicalMin)...\(logicalMax)"
            )
        }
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
