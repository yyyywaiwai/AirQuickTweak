import Foundation

private final class LifecycleMockP2P: AQP2PTransporting {
    var onDevices: (([RemoteDeviceInfo]) -> Void)?
    var onTransfer: (([String: Any]) -> Void)?
    var onBeginPublication: ((String) -> Bool)?
    var starts = 0, stops = 0, cancels = 0, responses = 0, refreshes = 0
    func startReceiving() { starts += 1 }
    func stopReceiving() { stops += 1 }
    func refreshLocalIdentity() { refreshes += 1 }
    func startDiscovery() {}
    func stopDiscovery() {}
    func send(to device: String, content: AQOutgoingContent, identifier: String) {}
    func cancelOutgoing(_ identifier: String) {}
    func cancelIncoming(_ identifier: String) {
        cancels += 1
        onTransfer?(["id": identifier, "direction": "incoming", "state": "cancelled"])
    }
    func respond(to identifier: String, accept: Bool, destination: URL?) { if accept { responses += 1 } }
}
@objc(AQP2PLifecycleFixture) final class AQP2PLifecycleFixture: NSObject {
    private static let p2p = LifecycleMockP2P()
    private static let bridgeInstance = AQNearbyBridge(testP2P: p2p)
    @objc static func bridge() -> AQNearbyBridge { bridgeInstance }
    @objc static func starts() -> Int { p2p.starts }
    @objc static func stops() -> Int { p2p.stops }
    @objc static func refreshes() -> Int { p2p.refreshes }
    @objc static func cancels() -> Int { p2p.cancels }
    @objc static func responses() -> Int { p2p.responses }
    @objc static func consent(_ id: String) {
        p2p.onTransfer?(["id": id, "direction": "incoming", "state": "consent", "pin": "1234", "deviceName": "Android", "kind": "files", "files": [["name": "fixture.txt", "size": 1, "mimeType": "text/plain"]], "textDescription": ""])
    }
    @objc static func begin(_ id: String) -> Bool { p2p.onBeginPublication?(id) ?? false }
    @objc static func finish(_ id: String) {
        p2p.onTransfer?(["id": id, "direction": "incoming", "state": "finished", "urls": [URL(fileURLWithPath: "/tmp/fixture.txt")]])
    }
}
