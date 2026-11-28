import Foundation
import ObjectiveC.runtime
import Darwin
import DeviceDiscoveryUI

class FixtureController: NSObject { let airDropDiscoveryView = AirDropDiscoveryView() }
@_silgen_name("AQModernRenderNative18") func render(_ controller: UnsafeMutableRawPointer?, _ endpoint: UnsafeMutableRawPointer?, _ state: UInt, _ progress: Double, _ failure: UnsafeMutableRawPointer?, _ debug: UnsafeMutableRawPointer?) -> Bool
func raw(_ obj: AnyObject) -> UnsafeMutableRawPointer { Unmanaged.passUnretained(obj).toOpaque() }
let controller = FixtureController(), endpoint = NSUUID()
let badController = NSObject(), badEndpoint = NSString(string: "not uuid")
func call(_ state: UInt, _ progress: Double = 0, _ failure: NSString? = nil) -> Bool {
    render(raw(controller), raw(endpoint), state, progress, failure.map(raw), nil)
}
assert(!render(nil, raw(endpoint), 0, 0, nil, nil))
assert(!render(raw(badController), raw(endpoint), 0, 0, nil, nil))
assert(!render(raw(controller), raw(badEndpoint), 0, 0, nil, nil))
assert(!call(6))
assert(!call(1, .nan))
assert(!call(1, -0.1))
assert(!call(1, 1.1))
assert(MockObservation.calls.isEmpty)
assert(!call(0))
AQModernSetCancelNative18(mockCancel)
assert(call(0))
guard case let .waiting(firstCancel) = MockObservation.calls.last!.1.kind else { fatalError("waiting") }
firstCancel(); assert(MockObservation.cancelled == 1)
assert(call(1, 0.25))
let firstTransfer = MockObservation.calls.last!.1.transferID.id
if case let .transferring(sending, value, _, _, _, _, action) = MockObservation.calls.last!.1.kind {
    assert(sending && value == 0.25); action(); assert(MockObservation.cancelled == 2)
} else { fatalError("sending") }
assert(call(1, 0.75))
assert(MockObservation.calls.last!.1.transferID.id == firstTransfer)
assert(call(2))
firstCancel(); assert(MockObservation.cancelled == 2)
assert(call(0)); firstCancel(); assert(MockObservation.cancelled == 2)
guard case let .waiting(secondCancel) = MockObservation.calls.last!.1.kind else { fatalError("waiting again") }
secondCancel(); assert(MockObservation.cancelled == 3)
let cancelledFromBackground = DispatchSemaphore(value: 0)
DispatchQueue.global().async { secondCancel(); cancelledFromBackground.signal() }
assert(cancelledFromBackground.wait(timeout: .now() + 5) == .success)
RunLoop.main.run(until: Date().addingTimeInterval(0.1))
assert(MockObservation.cancelled == 4)
let queuedStale = DispatchSemaphore(value: 0)
DispatchQueue.global().async { secondCancel(); queuedStale.signal() }
assert(queuedStale.wait(timeout: .now() + 5) == .success)
assert(call(4, 0, "失敗"))
RunLoop.main.run(until: Date().addingTimeInterval(0.1))
assert(MockObservation.cancelled == 4)
if case let .failed(message) = MockObservation.calls.last!.1.kind { assert(message == "失敗") } else { fatalError("failed") }
assert(call(3))
assert(call(0))
guard case let .waiting(beforeForget) = MockObservation.calls.last!.1.kind else { fatalError("waiting before forget") }
AQModernForgetNative18(raw(controller))
assert(call(0))
beforeForget(); assert(MockObservation.cancelled == 4)
guard case let .waiting(afterForget) = MockObservation.calls.last!.1.kind else { fatalError("waiting after forget") }
afterForget(); assert(MockObservation.cancelled == 5)
AQModernForgetNative18(raw(controller)); AQModernForgetNative18(nil)
AQModernSetCancelNative18(nil)
assert(!call(0))
AQModernSetCancelNative18(mockCancel)
weak var releasedController: FixtureController?
autoreleasepool {
    let temporary = FixtureController()
    releasedController = temporary
    assert(render(raw(temporary), raw(endpoint), 0, 0, nil, nil))
}
assert(releasedController == nil)
let sem = DispatchSemaphore(value: 0)
DispatchQueue.global().async { assert(!call(0)); sem.signal() }
assert(sem.wait(timeout: .now() + 5) == .success)
print("modern progress host fixture PASS")
