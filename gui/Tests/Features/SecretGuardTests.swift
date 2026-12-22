import SwiftUI

func testSecretGuard() {
    turnOn("SecretGuard")
    let key = "AKIA" + "ABCDEFGHIJKLMNOP", gh = "ghp_" + String(repeating: "a1B2", count: 9)
    expect(Secrets.find("use \(key) and \(gh)").map(\.kind) == ["AWS access key", "GitHub token"], "finds both")
    expect(Secrets.find("postgres://bob:hunter22@db/x").first?.text == "bob:hunter22", "a password in a link")
    expect(Secrets.find("password: Tr0ub4dor&3").count == 1, "a labelled password")
    for t in ["the token: refresh it on login", "rename api_key: string to apiKey", "commit 3f2a9c1d8e7b6a5f4e3d2c1b0a9f8e7d6c5b4a39", "sk-learn is fine", "https://example.com/a:b"] {
        expect(Secrets.find(t).isEmpty, "not a secret: \(t) \(Secrets.find(t))")
    }
    let store = Store()
    let (k, kh) = openCall(store, makeRequest(session: "k"))
    k.select(0, k.otherIndex(0)); k.q[0].other = "use -----BEGIN RSA PRIVATE KEY-----\nabcd"; k.q[0].note = "thanks"
    store.respond(k, k.answerResponse())
    Secrets.remove(k, k.lab(Secrets.self).ask!.found)
    store.respond(k, k.answerResponse())
    expect(received(kh)?.answers?[twoQuestions[0].question] == "use [private key removed]", "a key cut off before its end can be taken out too")
    let (c, hook) = openCall(store)
    c.select(0, 1)
    c.q[0].note = "the key is \(key), use it"
    store.respond(c, c.answerResponse())
    expect(received(hook) == nil && c.lab(Secrets.self).ask != nil, "held")
    shot("secret", RootView(store: store))
    Secrets.remove(c, c.lab(Secrets.self).ask!.found)
    store.respond(c, c.answerResponse())
    expect(received(hook)?.annotations?[twoQuestions[0].question]?["notes"] == "the key is [aws access key removed], use it", "goes out without the key")
}
