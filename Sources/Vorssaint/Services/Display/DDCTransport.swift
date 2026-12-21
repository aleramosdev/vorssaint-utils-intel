// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreGraphics
import Foundation
import IOKit
import IOKit.graphics
import IOKit.i2c

/// Intel and Hackintosh DDC/CI channel over IOKit's public `IOFramebuffer` +
/// `IOI2CInterface` pipeline. Subclasses `NSObject` so it drops seamlessly into
/// `BrightnessService`'s `CFTypeRef` service slots alongside Apple Silicon
/// `IOAVService` proxies, keeping pointer identity (`===`) intact.
final class FramebufferI2CChannel: NSObject, @unchecked Sendable {
    private let framebuffer: io_service_t
    private let lock = NSLock()
    private var preferredBusIndex: IOItemCount
    private let busCount: IOItemCount

    init?(framebuffer: io_service_t, busCount: IOItemCount, preferredBusIndex: IOItemCount = 0) {
        guard framebuffer != IO_OBJECT_NULL, busCount > 0 else { return nil }
        IOObjectRetain(framebuffer)
        self.framebuffer = framebuffer
        self.busCount = busCount
        self.preferredBusIndex = min(preferredBusIndex, busCount - 1)
        super.init()
    }

    deinit {
        IOObjectRelease(framebuffer)
    }

    /// Sends a DDC/CI write packet on the framebuffer's I2C bus.
    /// `bytes` is the checksummed payload produced by `BrightnessSupport.packet(payload:)`.
    func writeI2C(chipAddress: UInt32, dataAddress: UInt32, bytes: [UInt8]) -> IOReturn {
        var frame = DisplayStudioSupport.i2cWriteFrame(dataAddress: dataAddress, packet: bytes)
        let sendAddress = DisplayStudioSupport.i2cWriteAddress(chipAddress: chipAddress)
        return withActiveBus { connect in
            var result: IOReturn = kIOReturnError
            frame.withUnsafeMutableBytes { rawBuffer in
                guard let base = rawBuffer.baseAddress else { return }
                var request = IOI2CRequest()
                request.commFlags = 0
                request.sendAddress = sendAddress
                request.sendTransactionType = IOOptionBits(kIOI2CSimpleTransactionType)
                request.sendBuffer = vm_address_t(bitPattern: base)
                request.sendBytes = UInt32(rawBuffer.count)
                request.replyTransactionType = IOOptionBits(kIOI2CNoTransactionType)
                request.replyBytes = 0
                let kr = IOI2CSendRequest(connect, 0, &request)
                result = (kr == KERN_SUCCESS) ? request.result : kr
            }
            return result
        }
    }

    /// Reads a DDC/CI reply frame from the monitor's I2C bus.
    func readI2C(chipAddress: UInt32, buffer: inout [UInt8]) -> IOReturn {
        let replyAddress = DisplayStudioSupport.i2cReadAddress(chipAddress: chipAddress)
        return withActiveBus { connect in
            let types: [Int] = [kIOI2CDDCciReplyTransactionType, kIOI2CSimpleTransactionType]
            var lastResult: IOReturn = kIOReturnError
            for txType in types {
                for i in buffer.indices { buffer[i] = 0 }
                var result: IOReturn = kIOReturnError
                buffer.withUnsafeMutableBytes { rawBuffer in
                    guard let base = rawBuffer.baseAddress else { return }
                    var request = IOI2CRequest()
                    request.commFlags = 0
                    request.sendTransactionType = IOOptionBits(kIOI2CNoTransactionType)
                    request.sendBytes = 0
                    request.replyAddress = replyAddress
                    request.replyTransactionType = IOOptionBits(txType)
                    request.replyBuffer = vm_address_t(bitPattern: base)
                    request.replyBytes = UInt32(rawBuffer.count)
                    request.minReplyDelay = 10_000_000 // 10 ms minimum settle for Intel/AMD DP AUX
                    let kr = IOI2CSendRequest(connect, 0, &request)
                    result = (kr == KERN_SUCCESS) ? request.result : kr
                }
                if result == KERN_SUCCESS, Self.isValidDDCReply(buffer, chipAddress: chipAddress) {
                    return KERN_SUCCESS
                }
                lastResult = (result == KERN_SUCCESS) ? kIOReturnNotResponding : result
            }
            for i in buffer.indices { buffer[i] = 0 }
            return lastResult
        }
    }

    private static func isValidDDCReply(_ buffer: [UInt8], chipAddress: UInt32) -> Bool {
        guard buffer.count >= 4 else { return false }
        let hasNonZero = buffer.contains { $0 != 0 }
        let hasNonFF = buffer.contains { $0 != 0xFF }
        guard hasNonZero && hasNonFF else { return false }
        let expectedSource = UInt8(truncatingIfNeeded: DisplayStudioSupport.i2cWriteAddress(chipAddress: chipAddress))
        return buffer[0] == expectedSource && (buffer[1] & 0x80) != 0
    }

    /// Tries the preferred bus first; if it fails and the framebuffer exposes
    /// multiple I2C buses (common on discrete AMD GPUs / Hackintosh ports),
    /// scans the remaining buses and latches the first one that responds.
    private func withActiveBus(_ body: (IOI2CConnectRef) -> IOReturn) -> IOReturn {
        let startBus = lock.withLock { preferredBusIndex }
        var busOrder: [IOItemCount] = [startBus]
        if busCount > 1 {
            for bus in 0..<busCount where bus != startBus {
                busOrder.append(bus)
            }
        }
        var lastError: IOReturn = kIOReturnUnsupported
        for bus in busOrder {
            var interface: io_service_t = IO_OBJECT_NULL
            guard IOFBCopyI2CInterfaceForBus(framebuffer, bus, &interface) == KERN_SUCCESS,
                  interface != IO_OBJECT_NULL else { continue }
            defer { IOObjectRelease(interface) }

            var connect: IOI2CConnectRef?
            guard IOI2CInterfaceOpen(interface, 0, &connect) == KERN_SUCCESS,
                  let connect else { continue }
            defer { _ = IOI2CInterfaceClose(connect, 0) }

            let status = body(connect)
            if status == KERN_SUCCESS {
                lock.withLock { preferredBusIndex = bus }
                return KERN_SUCCESS
            }
            lastError = status
        }
        return lastError
    }
}

/// Unified DDC/CI transport layer supporting both Apple Silicon (`IOAVService`)
/// and Intel / Hackintosh (`IOFramebuffer` + `IOI2CInterface`) displays.
enum DDCTransport {
    struct Endpoint {
        var identity: BrightnessSupport.ServiceIdentity
        var service: CFTypeRef
        var registryEntryID: UInt64?
        var chipAddress: UInt32
        var isIntelI2C: Bool
    }

    struct VCPValue: Equatable, Sendable {
        let current: UInt16
        let maximum: UInt16

        var normalized: Double {
            BrightnessSupport.normalized(current: current, maximum: maximum)
        }
    }

    private static let busTableLock = NSLock()
    private static var busLocks: [CGDirectDisplayID: NSLock] = [:]
    private static var commandEnds: [CGDirectDisplayID: UInt64] = [:]

    private static func busLock(for displayID: CGDirectDisplayID) -> NSLock {
        busTableLock.withLock {
            if let existing = busLocks[displayID] { return existing }
            let lock = NSLock()
            busLocks[displayID] = lock
            return lock
        }
    }

    /// Serializes all DDC/CI bus transactions per display across both
    /// `BrightnessService` and `DisplayStudioService` and enforces the
    /// MCCS/DDC 50ms inter-command pacing window.
    static func withSerializedBus<T>(for displayID: CGDirectDisplayID, work: () -> T) -> T {
        let lock = busLock(for: displayID)
        lock.lock()
        defer {
            let finished = DispatchTime.now().uptimeNanoseconds / 1_000
            busTableLock.withLock { commandEnds[displayID] = finished }
            lock.unlock()
        }
        let now = DispatchTime.now().uptimeNanoseconds / 1_000
        let last = busTableLock.withLock { commandEnds[displayID] }
        let delay = BrightnessSupport.ddcCommandDelay(nowMicroseconds: now, lastCommandEndMicroseconds: last)
        if delay > 0 { usleep(delay) }
        return work()
    }

    static func resetPacing(for displayID: CGDirectDisplayID? = nil) {
        busTableLock.withLock {
            if let displayID {
                commandEnds.removeValue(forKey: displayID)
            } else {
                commandEnds.removeAll()
            }
        }
    }

    /// True on Intel/Hackintosh (`x86_64`) where `IOFramebuffer` + `IOI2CInterface`
    /// handles DDC/CI, and also available as a fallback when `IOAVService` is absent.
    static var intelI2CAvailable: Bool {
        #if arch(x86_64)
        return true
        #else
        return false
        #endif
    }

    /// Low-level write dispatch supporting both `FramebufferI2CChannel` (Intel)
    /// and `IOAVService` (Apple Silicon).
    static func writeRaw(service: CFTypeRef,
                         chipAddress: UInt32,
                         dataAddress: UInt32,
                         bytes: inout [UInt8]) -> IOReturn {
        if let intelChannel = service as? FramebufferI2CChannel {
            return intelChannel.writeI2C(chipAddress: chipAddress,
                                         dataAddress: dataAddress,
                                         bytes: bytes)
        }
        guard let write = BrightnessBridge.avWriteI2C else { return kIOReturnUnsupported }
        return write(service, chipAddress, dataAddress, &bytes, UInt32(bytes.count))
    }

    /// Low-level read dispatch supporting both `FramebufferI2CChannel` (Intel)
    /// and `IOAVService` (Apple Silicon).
    static func readRaw(service: CFTypeRef,
                        chipAddress: UInt32,
                        buffer: inout [UInt8]) -> IOReturn {
        if let intelChannel = service as? FramebufferI2CChannel {
            return intelChannel.readI2C(chipAddress: chipAddress, buffer: &buffer)
        }
        guard let read = BrightnessBridge.avReadI2C else { return kIOReturnUnsupported }
        return read(service, chipAddress, 0, &buffer, UInt32(buffer.count))
    }

    /// Discovers external monitors attached to Intel / AMD / Hackintosh
    /// `IOFramebuffer` entries exposing I2C DDC buses.
    static func discoverIntelExternalEndpoints(startingOrdinal: Int = 0) -> [Endpoint] {
        var iterator: io_iterator_t = IO_OBJECT_NULL
        guard let matching = IOServiceMatching("IOFramebuffer"),
              IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) == KERN_SUCCESS else {
            return []
        }
        defer { IOObjectRelease(iterator) }

        var results: [Endpoint] = []
        var ordinal = startingOrdinal

        while true {
            let framebuffer = IOIteratorNext(iterator)
            guard framebuffer != IO_OBJECT_NULL else { break }
            defer { IOObjectRelease(framebuffer) }

            var busCount: IOItemCount = 0
            guard IOFBGetI2CInterfaceCount(framebuffer, &busCount) == KERN_SUCCESS,
                  busCount > 0 else { continue }

            guard let rawInfo = IODisplayCreateInfoDictionary(
                framebuffer,
                IOOptionBits(kIODisplayOnlyPreferredName)
            )?.takeRetainedValue() as NSDictionary? else { continue }

            // Skip built-in laptop panels (controlled via DisplayServices/backlight).
            if (rawInfo["IODisplayIsBuiltIn"] as? NSNumber)?.boolValue == true
                || (rawInfo["DisplayIsBuiltIn"] as? NSNumber)?.boolValue == true {
                continue
            }
            if hasBuiltInBacklightChild(framebuffer) {
                continue
            }

            let vendorID = (rawInfo[kDisplayVendorID] as? NSNumber)?.int64Value
            let productID = (rawInfo[kDisplayProductID] as? NSNumber)?.int64Value
            // Skip disconnected or empty framebuffers.
            if (vendorID ?? 0) == 0 && (productID ?? 0) == 0 {
                continue
            }

            let serialNumber = (rawInfo[kDisplaySerialNumber] as? NSNumber)?.int64Value ?? 0
            let week = (rawInfo[kDisplayWeekOfManufacture] as? NSNumber)?.int64Value
            let year = (rawInfo[kDisplayYearOfManufacture] as? NSNumber)?.int64Value
            let horizontal = (rawInfo[kDisplayHorizontalImageSize] as? NSNumber)?.int64Value
            let vertical = (rawInfo[kDisplayVerticalImageSize] as? NSNumber)?.int64Value

            var productName = ""
            if let names = rawInfo["DisplayProductName"] as? [String: String] {
                productName = names["en_US"] ?? names.first?.value ?? ""
            }

            var location = rawInfo[kIODisplayLocationKey] as? String ?? ""
            if location.isEmpty {
                var pathBuffer = [CChar](repeating: 0, count: 512)
                if IORegistryEntryGetPath(framebuffer, kIOServicePlane, &pathBuffer) == KERN_SUCCESS {
                    location = String(cString: pathBuffer)
                }
            }

            guard let channel = FramebufferI2CChannel(framebuffer: framebuffer, busCount: busCount) else {
                continue
            }

            ordinal += 1
            var identity = BrightnessSupport.ServiceIdentity()
            identity.ordinal = ordinal
            identity.edidUUID = DisplayStudioSupport.synthesizedEDIDUUID(
                vendorID: vendorID,
                productID: productID,
                weekOfManufacture: week,
                yearOfManufacture: year,
                horizontalImageSizeMM: horizontal,
                verticalImageSizeMM: vertical
            )
            identity.ioDisplayLocation = location
            identity.productName = productName
            identity.serialNumber = serialNumber

            var entryID: UInt64 = 0
            let hasEntryID = IORegistryEntryGetRegistryEntryID(framebuffer, &entryID) == KERN_SUCCESS

            results.append(Endpoint(
                identity: identity,
                service: channel,
                registryEntryID: hasEntryID ? entryID : nil,
                chipAddress: BrightnessSupport.chipAddress,
                isIntelI2C: true
            ))
        }

        return results
    }

    private static func hasBuiltInBacklightChild(_ framebuffer: io_service_t) -> Bool {
        var childIterator: io_iterator_t = IO_OBJECT_NULL
        guard IORegistryEntryCreateIterator(
            framebuffer,
            kIOServicePlane,
            IOOptionBits(kIORegistryIterateRecursively),
            &childIterator
        ) == KERN_SUCCESS else { return false }
        defer { IOObjectRelease(childIterator) }

        while true {
            let child = IOIteratorNext(childIterator)
            guard child != IO_OBJECT_NULL else { break }
            defer { IOObjectRelease(child) }
            if IOObjectConformsTo(child, "AppleBacklightDisplay") != 0 {
                return true
            }
        }
        return false
    }

    /// Discovers all external DDC endpoints across both Apple Silicon
    /// (`DCPAVServiceProxy`) and Intel / Hackintosh (`IOFramebuffer` I2C).
    static func discoverAllExternalEndpoints() -> [Endpoint] {
        let avEndpoints = discoverAppleSiliconEndpoints()
        if !avEndpoints.isEmpty {
            return avEndpoints
        }
        return discoverIntelExternalEndpoints(startingOrdinal: 0)
    }

    private static func discoverAppleSiliconEndpoints() -> [Endpoint] {
        guard let createWithService = BrightnessBridge.createWithService else { return [] }
        var results: [Endpoint] = []
        let root = IORegistryGetRootEntry(kIOMainPortDefault)
        defer { IOObjectRelease(root) }
        var iterator = io_iterator_t()
        guard IORegistryEntryCreateIterator(
            root,
            kIOServicePlane,
            IOOptionBits(kIORegistryIterateRecursively),
            &iterator
        ) == KERN_SUCCESS else { return [] }
        defer { IOObjectRelease(iterator) }

        var pending = BrightnessSupport.ServiceIdentity()
        var ordinal = 0
        while true {
            let entry = IOIteratorNext(iterator)
            guard entry != IO_OBJECT_NULL else { break }
            defer { IOObjectRelease(entry) }
            var nameBuffer = [CChar](repeating: 0, count: 128)
            guard IORegistryEntryGetName(entry, &nameBuffer) == KERN_SUCCESS else { continue }
            let name = String(cString: nameBuffer)

            if name.contains("AppleCLCD2") || name.contains("IOMobileFramebufferShim") {
                ordinal += 1
                pending = BrightnessSupport.ServiceIdentity()
                pending.ordinal = ordinal
                if let uuid = registryProperty(entry, "EDID UUID") as? String {
                    pending.edidUUID = uuid
                }
                var path = [CChar](repeating: 0, count: 512)
                if IORegistryEntryGetPath(entry, kIOServicePlane, &path) == KERN_SUCCESS {
                    pending.ioDisplayLocation = String(cString: path)
                }
                if let attributes = registryProperty(entry, "DisplayAttributes") as? NSDictionary,
                   let product = attributes["ProductAttributes"] as? NSDictionary {
                    pending.productName = product["ProductName"] as? String ?? ""
                    pending.serialNumber = (product["SerialNumber"] as? NSNumber)?.int64Value ?? 0
                }
            } else if name == "DCPAVServiceProxy" {
                guard let location = registryProperty(entry, "Location") as? String,
                      location == "External",
                      let service = createWithService(kCFAllocatorDefault, entry)?.takeRetainedValue()
                else { continue }
                var entryID: UInt64 = 0
                let hasID = IORegistryEntryGetRegistryEntryID(entry, &entryID) == KERN_SUCCESS
                let epicClass = ancestorProperty(entry, "EPICProviderClass") as? String
                results.append(Endpoint(
                    identity: pending,
                    service: service,
                    registryEntryID: hasID ? entryID : nil,
                    chipAddress: BrightnessSupport.ddcChipAddress(epicProviderClass: epicClass),
                    isIntelI2C: false
                ))
            }
        }
        return results
    }

    private static func ancestorProperty(_ entry: io_service_t, _ key: String) -> AnyObject? {
        IORegistryEntrySearchCFProperty(
            entry,
            kIOServicePlane,
            key as CFString,
            kCFAllocatorDefault,
            IOOptionBits(kIORegistryIterateRecursively | kIORegistryIterateParents)
        )
    }

    private static func registryProperty(_ entry: io_service_t, _ key: String) -> AnyObject? {
        IORegistryEntryCreateCFProperty(
            entry,
            key as CFString,
            kCFAllocatorDefault,
            IOOptionBits(kIORegistryIterateRecursively)
        )?.takeRetainedValue()
    }

    // MARK: - High-Level Paced VCP Read/Write

    /// Reads an arbitrary MCCS 2.2 VCP code from a resolved endpoint.
    static func readVCP(_ code: DisplayStudioSupport.VCPCode,
                        displayID: CGDirectDisplayID,
                        endpoint: Endpoint,
                        attempts: Int = 3) -> VCPValue? {
        readRawVCP(code: code.rawValue, displayID: displayID, endpoint: endpoint, attempts: attempts)
    }

    /// Reads any arbitrary raw hex VCP code (`0x00`..`0xFF`) from the monitor.
    static func readRawVCP(code: UInt8,
                           displayID: CGDirectDisplayID,
                           endpoint: Endpoint,
                           attempts: Int = 3) -> VCPValue? {
        withSerializedBus(for: displayID) {
            var request = BrightnessSupport.readRequestPacket(code: code)
            for attempt in 0..<max(1, attempts) {
                var writeOK = false
                for _ in 0..<BrightnessSupport.writeCycles {
                    usleep(BrightnessSupport.writePauseMicroseconds)
                    if writeRaw(service: endpoint.service,
                                chipAddress: endpoint.chipAddress,
                                dataAddress: BrightnessSupport.dataAddress,
                                bytes: &request) == KERN_SUCCESS {
                        writeOK = true
                    }
                }
                usleep(BrightnessSupport.readPauseMicroseconds)
                var reply = [UInt8](repeating: 0, count: BrightnessSupport.replyLength)
                if writeOK,
                   readRaw(service: endpoint.service, chipAddress: endpoint.chipAddress, buffer: &reply) == KERN_SUCCESS,
                   let parsed = BrightnessSupport.parseReply(reply, code: code) {
                    return VCPValue(current: parsed.current, maximum: parsed.maximum)
                }
                if attempt + 1 < attempts {
                    usleep(BrightnessSupport.retryPauseMicroseconds)
                }
            }
            return nil
        }
    }

    /// Writes an arbitrary MCCS 2.2 VCP code to a resolved endpoint.
    @discardableResult
    static func writeVCP(_ code: DisplayStudioSupport.VCPCode,
                         value: UInt16,
                         displayID: CGDirectDisplayID,
                         endpoint: Endpoint,
                         retries: Int = 2) -> Bool {
        writeRawVCP(code: code.rawValue, value: value, displayID: displayID, endpoint: endpoint, retries: retries)
    }

    /// Writes any arbitrary raw hex VCP code (`0x00`..`0xFF`) + 16-bit value.
    @discardableResult
    static func writeRawVCP(code: UInt8,
                            value: UInt16,
                            displayID: CGDirectDisplayID,
                            endpoint: Endpoint,
                            retries: Int = 2) -> Bool {
        withSerializedBus(for: displayID) {
            var packet = BrightnessSupport.writePacket(code: code, value: value)
            var succeeded = false
            for attempt in 0...max(0, retries) {
                for _ in 0..<BrightnessSupport.writeCycles {
                    usleep(BrightnessSupport.writePauseMicroseconds)
                    let ok = writeRaw(service: endpoint.service,
                                      chipAddress: endpoint.chipAddress,
                                      dataAddress: BrightnessSupport.dataAddress,
                                      bytes: &packet) == KERN_SUCCESS
                    succeeded = ok || succeeded
                }
                if succeeded { return true }
                if attempt < retries {
                    usleep(BrightnessSupport.retryPauseMicroseconds)
                }
            }
            return succeeded
        }
    }
}
