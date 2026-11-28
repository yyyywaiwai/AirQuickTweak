import Foundation
import Network
import Dispatch
import Darwin

print("fixture started pid=\(getpid())")
fflush(stdout)
if ProcessInfo.processInfo.environment["AQ_FIXTURE_STOP_FOR_DEBUG"] == "1" {
    raise(SIGSTOP)
}
print(AQAppFixtureOwnershipReport())

let queue = DispatchQueue(label: "airquick.app-endpoint-fixture")
let semaphore = DispatchSemaphore(value: 0)
var exitCode: Int32 = 1
let status = AQAppFixtureInstall()
guard status == 0 else { print("FAIL install \(status)"); exit(1) }
let browser = NWBrowser(for: .bonjourWithTXTRecord(type: "_aqappfixture._tcp", domain: nil), using: .tcp)
browser.browseResultsChangedHandler = { results, changes in
    for result in results {
        guard case let .opaque(endpoint) = result.endpoint,
              let actualUUID = AQAppFixtureCheckEndpoint(endpoint),
              actualUUID == "40123456-789A-4BCD-8EF0-123456789ABC",
              result.endpoint.txtRecord?["deviceRelationship"] == "2",
              case let .bonjour(txt) = result.metadata, txt["fixture"] == "result",
              changes.contains(where: { if case let .added(added) = $0 { return added == result }; return false }) else { continue }
        print("PASS application endpoint, \(actualUUID), separate endpoint/result TXT and added change")
        exitCode = 0
        semaphore.signal()
    }
}
browser.stateUpdateHandler = { state in
    switch state {
    case .ready:
        let status = AQAppFixtureInject()
        if status != 0 { print("FAIL inject \(status)"); semaphore.signal() }
    case .failed(let error): print("FAIL browser \(error)"); semaphore.signal()
    default: break
    }
}
browser.start(queue: queue)
if semaphore.wait(timeout: .now() + 15) == .timedOut { print("FAIL timeout or unexpected endpoint representation") }
browser.cancel()
exit(exitCode)
