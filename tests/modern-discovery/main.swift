import Foundation
import Network
import Dispatch

let queue = DispatchQueue(label: "airquick.fixture.browser")
let semaphore = DispatchSemaphore(value: 0)
var resultCode: Int32 = 1
let status = AQInstallFixtureHook()
guard status == 0 else {
    print("FAIL install \(status)")
    exit(1)
}
let browser = NWBrowser(for: .bonjourWithTXTRecord(type: "_aqfixture._tcp", domain: nil), using: .tcp)
browser.browseResultsChangedHandler = { results, changes in
    print("fixture browser callback: \(results.count) result(s), \(changes.count) change(s)")
    for result in results {
        guard case let .service(name, type, domain, _) = result.endpoint,
              name == "airquick-fixture", type.trimmingCharacters(in: CharacterSet(charactersIn: ".")) == "_aqfixture._tcp",
              domain.trimmingCharacters(in: CharacterSet(charactersIn: ".")) == "local",
              case let .bonjour(txt) = result.metadata, txt["aqprobe"] == "ok" else { continue }
        guard changes.contains(where: { if case let .added(added) = $0 { return added == result }; return false }) else { continue }
        resultCode = 0
        print("PASS C browse result -> Swift NWBrowser.Result, TXT and added change")
        semaphore.signal()
    }
}
let otherBrowser = NWBrowser(for: .bonjourWithTXTRecord(type: "_aqother._tcp", domain: nil), using: .tcp)
otherBrowser.browseResultsChangedHandler = { _, _ in }
browser.stateUpdateHandler = { state in
    print("fixture browser state: \(state)")
    switch state {
    case .ready:
        let status = AQInjectFixtureResult()
        if status != 0 { print("FAIL inject \(status)"); semaphore.signal() }
    case .failed(let error):
        print("FAIL browser \(error)")
        semaphore.signal()
    default: break
    }
}
browser.start(queue: queue)
otherBrowser.start(queue: queue)
if semaphore.wait(timeout: .now() + 15) == .timedOut { print("FAIL timeout") }
browser.cancel()
otherBrowser.cancel()
exit(resultCode)
