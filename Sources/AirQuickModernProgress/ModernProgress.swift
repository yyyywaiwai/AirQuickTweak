import Foundation
import SwiftUI
import ObjectiveC.runtime
import MachO
import Darwin
import Sharing
import DeviceDiscoveryUI

private typealias Cancel = @convention(c) (UnsafeMutableRawPointer, UnsafeMutableRawPointer) -> Void
private final class Entry: NSObject { let generation = UUID() }
private let entries = NSMapTable<NSObject, NSMutableDictionary>.weakToStrongObjects()
private var cancelHandler: Cancel?

private func imageUUID(_ header: UnsafePointer<mach_header_64>) -> UUID? {
    guard header.pointee.magic == MH_MAGIC_64, header.pointee.ncmds < 4096, header.pointee.sizeofcmds < 1_048_576 else { return nil }
    let start = UnsafeRawPointer(header).advanced(by: MemoryLayout<mach_header_64>.size)
    var offset = 0
    for _ in 0..<header.pointee.ncmds {
        guard offset + MemoryLayout<load_command>.size <= header.pointee.sizeofcmds else { return nil }
        let command = start.advanced(by: offset).assumingMemoryBound(to: load_command.self).pointee
        guard command.cmdsize >= MemoryLayout<load_command>.size, offset + Int(command.cmdsize) <= header.pointee.sizeofcmds else { return nil }
        if command.cmd == LC_UUID, command.cmdsize >= MemoryLayout<uuid_command>.size {
            return UUID(uuid: start.advanced(by: offset).assumingMemoryBound(to: uuid_command.self).pointee.uuid)
        }
        offset += Int(command.cmdsize)
    }
    return nil
}

private func supportsImagePair() -> Bool {
    guard let main = _dyld_get_image_header(0),
          let sym = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "$s17DeviceDiscoveryUI07AirDropB4ViewVMn") else { return false }
    var info = Dl_info()
    guard dladdr(sym, &info) != 0, let base = info.dli_fbase else { return false }
    let a = imageUUID(UnsafeRawPointer(main).assumingMemoryBound(to: mach_header_64.self))
    let b = imageUUID(UnsafeRawPointer(base).assumingMemoryBound(to: mach_header_64.self))
    // shortcut: only these two observed arm64e image pairs are supported; expand after validating each build.
    return (a?.uuidString == "22376F1B-431F-3345-87D1-8983F65F5026" && b?.uuidString == "76FB17E1-32C6-39D2-BF02-24EDD4E363A7") ||
           (a?.uuidString == "A1E42FCB-5A6E-3AD6-8EB7-05480848B7B9" && b?.uuidString == "2152E9CC-040E-3DED-BF01-BB738F6AAB4E")
}

private func viewAddress(_ controller: NSObject) -> UnsafeRawPointer? {
#if !AQ_PROGRESS_TEST
    guard supportsImagePair(), let cls = object_getClass(controller),
          String(cString: class_getName(cls)) == "_TtC7AirDrop30AirDropDiscoveryViewController" else { return nil }
#else
    guard let cls = object_getClass(controller), String(cString: class_getName(cls)).hasSuffix("FixtureController") else { return nil }
#endif
    var clsToCheck: AnyClass? = cls
    var matching: [Ivar] = []
    while let current = clsToCheck {
        var count: UInt32 = 0
        if let list = class_copyIvarList(current, &count) {
            for i in 0..<Int(count) where ivar_getName(list[i]).map({ String(cString: $0) == "airDropDiscoveryView" }) == true { matching.append(list[i]) }
            free(list)
        }
        clsToCheck = class_getSuperclass(current)
    }
    guard matching.count == 1 else { return nil }
    let offset = ivar_getOffset(matching[0]), size = MemoryLayout<AirDropDiscoveryView>.size, total = class_getInstanceSize(cls)
    guard offset >= 0, size > 0, offset <= total, size <= total - offset,
          offset % MemoryLayout<AirDropDiscoveryView>.alignment == 0 else { return nil }
    return UnsafeRawPointer(Unmanaged.passUnretained(controller).toOpaque()).advanced(by: offset)
}

@_cdecl("AQModernRenderNative18")
public func AQModernRenderNative18(_ controllerRaw: UnsafeMutableRawPointer?, _ uuidRaw: UnsafeMutableRawPointer?, _ state: UInt,
                                   _ progress: Double, _ failureRaw: UnsafeMutableRawPointer?, _ debugRaw: UnsafeMutableRawPointer?) -> Bool {
    guard Thread.isMainThread, let controllerRaw, let uuidRaw, state <= 5,
          state != 1 || (progress.isFinite && (0...1).contains(progress)),
          cancelHandler != nil else { return false }
    let controllerObject = Unmanaged<AnyObject>.fromOpaque(controllerRaw).takeUnretainedValue()
    let uuidObject = Unmanaged<AnyObject>.fromOpaque(uuidRaw).takeUnretainedValue()
    guard let controller = controllerObject as? NSObject, let endpoint = uuidObject as? NSUUID,
          let address = viewAddress(controller) else { return false }
    var failure = "転送に失敗しました"
    if let failureRaw {
        guard let value = Unmanaged<AnyObject>.fromOpaque(failureRaw).takeUnretainedValue() as? NSString, value.length <= 4096 else { return false }
        failure = value as String
    }
    if let debugRaw {
        guard let value = Unmanaged<AnyObject>.fromOpaque(debugRaw).takeUnretainedValue() as? NSString, value.length <= 4096 else { return false }
    }
    let key = endpoint as UUID
    let active = entries.object(forKey: controller) ?? NSMutableDictionary()
    let entry: Entry
    if let existing = active[key] as? Entry { entry = existing }
    else { entry = Entry(); active[key] = entry; entries.setObject(active, forKey: controller) }
    let generation = entry.generation
    let cancelAction: () -> Void = { [weak controller] in
        let invoke = { [weak controller] in
            guard let controller, let current = entries.object(forKey: controller)?[key] as? Entry,
                  current.generation == generation, let cancelHandler else { return }
            cancelHandler(Unmanaged.passUnretained(controller).toOpaque(), Unmanaged.passUnretained(endpoint).toOpaque())
        }
        if Thread.isMainThread { invoke() } else { DispatchQueue.main.async(execute: invoke) }
    }
    let kind: _DDNodeDecoration.Kind
    switch state {
    case 0, 5: kind = .waiting(cancel: cancelAction)
    case 1: kind = .transferring(isSending: true, progress: progress, itemsDescription: "", totalBytes: nil, bytesCopied: 0, timeRemainingInSeconds: 0, cancel: cancelAction)
    case 2: kind = .sent
    case 3: kind = .cancelled
    default: kind = .failed(failure)
    }
    let decoration = _DDNodeDecoration(kind, preview: Image(systemName: "doc.fill"), transferID: SFAirDrop.TransferIdentifier(key))
    address.assumingMemoryBound(to: AirDropDiscoveryView.self).pointee.decorate(key, with: decoration)
    if state == 2 || state == 3 || state == 4 {
        active.removeObject(forKey: key)
        if active.count == 0 { entries.removeObject(forKey: controller) }
    }
    return true
}

@_cdecl("AQModernForgetNative18")
public func AQModernForgetNative18(_ controllerRaw: UnsafeMutableRawPointer?) {
    guard Thread.isMainThread, let controllerRaw,
          let controller = Unmanaged<AnyObject>.fromOpaque(controllerRaw).takeUnretainedValue() as? NSObject else { return }
    entries.removeObject(forKey: controller)
}

@_cdecl("AQModernSetCancelNative18")
public func AQModernSetCancelNative18(_ handler: (@convention(c) (UnsafeMutableRawPointer, UnsafeMutableRawPointer) -> Void)?) {
    guard Thread.isMainThread else { return }
    entries.removeAllObjects()
    cancelHandler = handler
}
