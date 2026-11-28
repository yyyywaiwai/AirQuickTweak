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
  public init(_ kind: Kind, preview: Image, transferID: SFAirDrop.TransferIdentifier) { fatalError() }
}
public struct AirDropDiscoveryView {
  public func decorate(_ id: UUID, with decoration: _DDNodeDecoration) { fatalError() }
  public func addPendingDecoration(for id: UUID, with decoration: _DDNodeDecoration) { fatalError() }
}
