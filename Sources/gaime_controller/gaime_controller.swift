import CoreFoundation
import Foundation
import IOKit.hid

private let gaimeVendorID: Int = 0x2e2c
private let gaimeProductID: Int = 0x0631
private let observationDuration: CFTimeInterval = 15
private let seizeTestDuration: TimeInterval = 5

private struct InputEventSummary {
    var count = 0
    var values = Set<Int>()
    var valuesTruncated = false
}

private final class InputObservation {
    private let lock = NSLock()
    private let startedAt = ProcessInfo.processInfo.systemUptime
    private var eventSummaries: [String: InputEventSummary] = [:]
    private var latestButtonValues: [String: Int] = [:]
    private var buttonTransitions: [String: [(time: TimeInterval, value: Int)]] = [:]

    func record(page: UInt32, usage: UInt32, reportID: UInt32, value: Int) {
        let key = "page=0x\(String(page, radix: 16)) usage=0x\(String(usage, radix: 16)) reportID=\(reportID)"
        let isButtonElement = page == 0x0D && (usage == 0x42 || usage == 0x32)
        var buttonTransition: (time: TimeInterval, value: Int)?

        lock.lock()
        var summary = eventSummaries[key, default: InputEventSummary()]
        let isFirstEvent = summary.count == 0
        summary.count += 1
        if !summary.values.contains(value) {
            if summary.values.count < 8 {
                summary.values.insert(value)
            } else {
                summary.valuesTruncated = true
            }
        }
        eventSummaries[key] = summary

        if isButtonElement && latestButtonValues[key] != value {
            latestButtonValues[key] = value
            let transition = (time: ProcessInfo.processInfo.systemUptime - startedAt, value: value)
            buttonTransitions[key, default: []].append(transition)
            buttonTransition = transition
        }
        lock.unlock()

        if isFirstEvent {
            print("First event: \(key) value=\(value)")
        }
        if let buttonTransition {
            print("Button transition +\(String(format: "%.3f", buttonTransition.time))s: \(key) value=\(buttonTransition.value)")
        }
    }

    func printSummary() {
        lock.lock()
        let summary = eventSummaries.sorted { $0.key < $1.key }
        let transitions = buttonTransitions.sorted { $0.key < $1.key }
        lock.unlock()

        print("Input event summary:")
        if summary.isEmpty {
            print("  (no input values received)")
        } else {
            for (key, eventSummary) in summary {
                var values = eventSummary.values.sorted().map(String.init).joined(separator: ", ")
                if eventSummary.valuesTruncated {
                    values += ", …"
                }
                print("  \(key): \(eventSummary.count) value(s); sample values: [\(values)]")
            }
        }

        if !transitions.isEmpty {
            print("Button value transitions:")
            for (key, events) in transitions {
                let values = events.map { "\(String(format: "%.3f", $0.time))s:\($0.value)" }
                    .joined(separator: " -> ")
                print("  \(key): \(values)")
            }
        }
    }
}

private let matchingDeviceCallback: IOHIDDeviceCallback = { _, result, _, _ in
    print("G’AIM’E target interface connected (IOReturn: \(result)).")
}

private let removalDeviceCallback: IOHIDDeviceCallback = { _, result, _, _ in
    print("G’AIM’E target interface disconnected (IOReturn: \(result)).")
}

private let inputValueCallback: IOHIDValueCallback = { context, result, _, value in
    guard result == kIOReturnSuccess else {
        print("Input callback failed (IOReturn: \(result)).")
        return
    }
    guard let context else { return }

    let element = IOHIDValueGetElement(value)
    let observation = Unmanaged<InputObservation>.fromOpaque(context).takeUnretainedValue()
    observation.record(
        page: IOHIDElementGetUsagePage(element),
        usage: IOHIDElementGetUsage(element),
        reportID: IOHIDElementGetReportID(element),
        value: Int(IOHIDValueGetIntegerValue(value))
    )
}

@main
struct gaime_controller {
    static func main() {
        let observationLabel = CommandLine.arguments.dropFirst().first ?? "unspecified"
        if observationLabel == "hotplug-check" {
            runHotplugCheck()
            return
        }

        let observation = InputObservation()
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

        if observationLabel == "seize-5s" {
            runSeizeTest(on: devices)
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
            IOHIDDeviceRegisterInputValueCallback(
                device,
                inputValueCallback,
                Unmanaged.passUnretained(observation).toOpaque()
            )
            IOHIDDeviceScheduleWithRunLoop(device, CFRunLoopGetCurrent(), runLoopMode.rawValue)
        }

        guard !openedDevices.isEmpty else {
            print("No interfaces could be opened; input observation skipped.")
            return
        }

        print("\nObservation: \(observationLabel)")
        print("For \(Int(observationDuration)) seconds, perform only the action named above.")
        CFRunLoopRunInMode(runLoopMode, observationDuration, false)

        for device in openedDevices {
            IOHIDDeviceUnscheduleFromRunLoop(device, CFRunLoopGetCurrent(), runLoopMode.rawValue)
            IOHIDDeviceClose(device, IOOptionBits(kIOHIDOptionsTypeNone))
        }
        observation.printSummary()
        print("Input observation finished; all opened interfaces were closed.")
    }

    private static func runHotplugCheck() {
        let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        let matching: [String: Any] = [
            kIOHIDVendorIDKey as String: gaimeVendorID,
            kIOHIDProductIDKey as String: gaimeProductID,
            kIOHIDPrimaryUsagePageKey as String: 0x0D,
            kIOHIDPrimaryUsageKey as String: 0x04,
        ]
        let runLoopMode = CFRunLoopMode.defaultMode!

        IOHIDManagerSetDeviceMatching(manager, NSDictionary(dictionary: matching) as CFDictionary)
        IOHIDManagerRegisterDeviceMatchingCallback(manager, matchingDeviceCallback, nil)
        IOHIDManagerRegisterDeviceRemovalCallback(manager, removalDeviceCallback, nil)
        IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetCurrent(), runLoopMode.rawValue)

        let result = IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone))
        guard result == kIOReturnSuccess else {
            IOHIDManagerUnscheduleFromRunLoop(manager, CFRunLoopGetCurrent(), runLoopMode.rawValue)
            print("Filtered IOHIDManager open failed (IOReturn: \(result)); no device was seized.")
            return
        }
        defer {
            IOHIDManagerUnscheduleFromRunLoop(manager, CFRunLoopGetCurrent(), runLoopMode.rawValue)
            let closeResult = IOHIDManagerClose(manager, IOOptionBits(kIOHIDOptionsTypeNone))
            print("Filtered IOHIDManager closed (IOReturn: \(closeResult)).")
        }

        let devices = (IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice>) ?? []
        print("Filtered manager opened non-exclusively; currently matching interface count: \(devices.count).")
        print("Watching connect/disconnect callbacks for 15 seconds; no input suppression is active.")
        CFRunLoopRunInMode(runLoopMode, 15, false)
    }

    private static func runSeizeTest(on devices: Set<IOHIDDevice>) {
        let targets = devices.filter {
            Int(property(kIOHIDPrimaryUsagePageKey, from: $0)) == 0x0D &&
                Int(property(kIOHIDPrimaryUsageKey, from: $0)) == 0x04
        }

        guard targets.count == 1, let target = targets.first else {
            print("Expected exactly one G’AIM’E interface with Usage Page 0x0D / Usage 0x04; found \(targets.count). No device was opened.")
            return
        }

        print("Target: G’AIM’E Usage Page 0x0D / Usage 0x04")
        print("Registry ID: \(registryID(of: target))")
        print("Attempting a 5-second exclusive seize of this interface only.")

        let result = IOHIDDeviceOpen(target, IOOptionBits(kIOHIDOptionsTypeSeizeDevice))
        guard result == kIOReturnSuccess else {
            print("Seize failed (IOReturn: \(result)); no timed block was started.")
            return
        }

        defer {
            let closeResult = IOHIDDeviceClose(target, IOOptionBits(kIOHIDOptionsTypeNone))
            print("Target interface closed (IOReturn: \(closeResult)).")
        }

        print("Seize succeeded. The target G’AIM’E interface is exclusive for 5 seconds.")
        Thread.sleep(forTimeInterval: seizeTestDuration)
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
