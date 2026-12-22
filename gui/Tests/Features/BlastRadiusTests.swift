import SwiftUI

func testBlastRadius() {
    turnOn("BlastRadius")
    let q = Question(question: "Rename `runLocalNow` or keep the session_store name?", header: "Name", multiSelect: false, options: [
        option("Rename", "Touches App/LabTools.swift and OneShot."), option("Keep", "Nothing changes in GitHub e.g. today.")])
    let names = Usage.names(q)
    expect(names == ["runLocalNow", "session_store", "App/LabTools.swift", "OneShot", "GitHub"], "names: \(names)")
    let store = Store()
    let (c, _) = openCall(store, makeRequest([q], cwd: FileManager.default.currentDirectoryPath))
    let st = c.lab(Usage.self)
    st.load(c, 0)
    wait(20) { st.found[0] != nil }
    let u = st.found[0]?.first
    expect((u?.hits ?? 0) >= 5 && (u?.files.count ?? 0) >= 2, "counts real uses: \(u?.hits ?? 0)")
    expect(st.found[0]?.first { $0.name == "App/LabTools.swift" }?.isFile == true, "a path is recognised as a file")
    shot("usage", UsagePanel(st: st, i: 0), CGSize(width: 520, height: 420))
    let (d, _) = openCall(store, makeRequest([q], session: "z", cwd: "/"))
    let sd = d.lab(Usage.self)
    sd.load(d, 0)
    wait(5) { sd.error != nil }
    expect(sd.error != nil, "says so outside a repository")
}
