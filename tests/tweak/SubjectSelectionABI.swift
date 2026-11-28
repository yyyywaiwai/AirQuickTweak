import Foundation
import Combine
@_silgen_name("AQTestInstallSubject") func install()
@_silgen_name("AQTestSendSubject") func send(_ subject: UnsafeMutableRawPointer, _ value: UnsafeRawPointer)
install()
let subject = PassthroughSubject<UUID, Error>()
var received: [UUID] = []
let subscription = subject.sink(receiveCompletion: { _ in }, receiveValue: { received.append($0) })
var native = UUID()
withUnsafePointer(to: &native) { send(Unmanaged.passUnretained(subject).toOpaque(), $0) }
assert(received == [native])
var owned = UUID(uuidString: "40123456-789A-4BCD-8EF0-123456789ABC")!
withUnsafePointer(to: &owned) { send(Unmanaged.passUnretained(subject).toOpaque(), $0) }
assert(received == [native])
let ints = PassthroughSubject<UInt8, Error>()
var intReceived: UInt8 = 0
let intSubscription = ints.sink(receiveCompletion: { _ in }, receiveValue: { intReceived = $0 })
var small: UInt8 = 7
withUnsafePointer(to: &small) { send(Unmanaged.passUnretained(ints).toOpaque(), $0) }
assert(intReceived == 7)
assert(AQCopyUUIDSubjectValue(nil, nil) == nil)
print("PASS public Combine generic send ABI, native pass-through, owned selection, unrelated one-byte payload")
