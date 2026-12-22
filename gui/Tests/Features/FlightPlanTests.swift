import SwiftUI

func testFlightPlan() {
    turnOn("FlightPlan")
    let store = Store()
    let (c, _) = openCall(store, makeRequest(cwd: live ? FileManager.default.currentDirectoryPath : "/tmp"))
    let st = c.lab(Flights.self)
    c.select(0, 1)
    if !live { OneShot.fake = { _ in ["steps": ["Remove the Redis client.", "Add a map with a lock.", "Run the store tests."], "files": ["store.rb", "config/cache.yml"], "size": "small", "undo": "Easy: revert one commit.", "surprise": "Everyone signed in now is signed out."] } }
    st.plan(c, 0)
    wait(110) { st.busy == nil }
    expect(st.error == nil, "no error: \(st.error ?? "")")
    if live { print("  LIVE", st.plans.values.first.map { "\($0)" } ?? "none"); return }
    expect(st.plans[st.key(c, 0)] != nil, "a plan for this answer")
    shot("flight", RootView(store: store))
    c.select(0, 0)
    expect(st.plans[st.key(c, 0)] == nil, "another answer does not show the old plan")
    c.select(0, 1)
    expect(st.plans[st.key(c, 0)] != nil, "going back shows it again")
    c.q[0].note = "keep the API"
    expect(st.plans[st.key(c, 0)] == nil, "a new note needs a new plan")
}
