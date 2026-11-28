import Foundation
import SwiftUI
import Sharing
public struct _DDNodeDecoration {
    public enum Kind {
        case waiting(cancel: () -> Void)
        case failed(String)
        case transferring(isSending: Bool, progress: Double?, itemsDescription: String, totalBytes: Int?, bytesCopied: Int, timeRemainingInSeconds: Int, cancel: () -> Void)
        case declined, cancelled, sent
    }
    public let kind: Kind
    public let transferID: SFAirDrop.TransferIdentifier
    public init(_ kind: Kind, preview: Image, transferID: SFAirDrop.TransferIdentifier) { self.kind = kind; self.transferID = transferID }
}
public enum MockObservation {
    public static var cancelled = 0
    public static var calls: [(UUID, _DDNodeDecoration)] = []
}
public struct AirDropDiscoveryView {
    public let fixture: UInt8
    public init() { fixture = 1 }
    public func decorate(_ id: UUID, with decoration: _DDNodeDecoration) { MockObservation.calls.append((id, decoration)) }
    public func addPendingDecoration(for id: UUID, with decoration: _DDNodeDecoration) { fatalError("not expected") }
}

@_cdecl("AQModernCancelNative18") public func mockCancel(_ controller: UnsafeMutableRawPointer, _ endpoint: UnsafeMutableRawPointer) { MockObservation.cancelled += 1 }
