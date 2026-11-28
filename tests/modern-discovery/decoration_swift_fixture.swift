import Foundation
public enum _DDEndpointDecoration {
    public struct Action {
        public var title: String
        public var operation: (Any?) async throws -> ()
        public init(_ title: String, operation: @escaping (Any?) async throws -> ()) {
            self.title = title; self.operation = operation
        }
    }
    case none(debugIdentifier: String?)
    case sent(debugIdentifier: String?)
    case failed(String, String?)
    case request(String, String, Action, Action?, () -> (), String?)
    case sending(Double?, String?)
    case waiting(debugIdentifier: String?)
    case declined(debugIdentifier: String?)
    case cancelled(debugIdentifier: String?)
}
public final class _DDDevicePickerViewController_iOS: NSObject {
    @objc public weak var parentViewController: NSObject?
    @objc public var childViewControllers: [NSObject] { [] }
    public var seen = 0
    public var progress = 0.0
    public func decorate(_ id: UUID, with value: _DDEndpointDecoration) {
        guard id.uuidString == "00112233-4455-6677-8899-AABBCCDDEEFF" else { return }
        switch value {
        case .waiting(debugIdentifier: nil): seen |= 1
        case .sending(let p?, nil): seen |= 2; progress = p
        case .sent(debugIdentifier: nil): seen |= 4
        case .cancelled(debugIdentifier: nil): seen |= 8
        case .failed("", nil): seen |= 16
        case .failed("転送できませんでした", "診断用"): seen |= 32
        case .failed("Transfer failed with a long message", nil): seen |= 64
        case .waiting(debugIdentifier: "診断用"): seen |= 128
        default: break
        }
    }
}
@_cdecl("aq_fixture_picker") public func fixturePicker() -> UnsafeMutableRawPointer {
    Unmanaged.passRetained(_DDDevicePickerViewController_iOS()).toOpaque()
}
@_cdecl("aq_fixture_verify") public func fixtureVerify(_ p: UnsafeMutableRawPointer) -> Bool {
    let picker = Unmanaged<_DDDevicePickerViewController_iOS>.fromOpaque(p).takeRetainedValue()
    return picker.seen == 255 && picker.progress == 0.25
}
