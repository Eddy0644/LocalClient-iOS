import Foundation
import notify

let suite = "GhostModeProbe.\(UUID().uuidString)"
let writer = UserDefaults(suiteName: suite)!
let reader = UserDefaults(suiteName: suite)!
let name = "org.telegram.localGhostMode.changed"
let queue = DispatchQueue(label: "org.telegram.GhostModeProbe")
let delivered = DispatchSemaphore(value: 0)
var tokens: [Int32] = []
print("initial", reader.dictionary(forKey: "policy") as Any)
for index in 0 ..< 2 {
    var token = NOTIFY_TOKEN_INVALID
    let status = notify_register_dispatch(name, &token, queue) { _ in
        print("received", index, "synchronize", reader.synchronize(), "value", reader.dictionary(forKey: "policy") as Any)
        delivered.signal()
    }
    tokens.append(token)
    print("register", index, "status", status, "token", token)
}
writer.set(["dontReadMessages": true, "dontReadStories": true], forKey: "policy")
print("writer synchronize", writer.synchronize())
print("post", notify_post(name))
for index in 0 ..< 2 {
    print("wait", index, delivered.wait(timeout: .now() + 2.0) == .success)
}
print("reader synchronize", reader.synchronize(), "value", reader.dictionary(forKey: "policy") as Any)
for token in tokens { print("cancel", notify_cancel(token)) }
writer.removePersistentDomain(forName: suite)
