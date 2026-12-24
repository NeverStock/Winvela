// Offline fixtures only. Never contact GitHub from a regular build or CI test.
import Foundation

@main
struct UpdateFeedTests {
    static func main() throws {
        let hash = String(repeating: "a", count: 64)
        let name = "Winvela-0.22.10-macOS-arm64.dmg"
        let url = "https://github.com/NeverStock/Winvela/releases/download/v0.22.10/" + name
        let asset: [String:Any] = ["name":name, "browser_download_url":url, "state":"uploaded",
                                   "size":512, "digest":"sha256:" + hash]
        func release(_ changes: [String:Any] = [:], current: String = "0.22.9") throws -> WinvelaRelease? {
            var fixture: [String:Any] = ["tag_name":"v0.22.10", "assets":[asset], "draft":false, "prerelease":false]
            fixture.merge(changes) { _, new in new }
            return try WinvelaRelease.parse(JSONSerialization.data(withJSONObject: fixture), current: current)
        }
        let offered = try release()
        precondition(offered?.version == "0.22.10" && offered?.digest == hash && offered?.download.absoluteString == url)
        for current in ["0.22.10", "0.23.0", "1.0.0"] {
            let skipped = try release(current: current)
            precondition(skipped == nil)
        }
        for flag in ["draft", "prerelease"] {
            let skipped = try release([flag:true])
            precondition(skipped == nil)
        }
        func rejects(_ changes: [String:Any]) {
            do { _ = try release(changes); fatalError("Accepted invalid release metadata") }
            catch { }
        }
        for tag in ["", "v1.0", "v1.0.0-beta", "v00.22.10", "v0.22.10/../file"] { rejects(["tag_name":tag]) }
        rejects(["assets":[]])
        rejects(["assets":[asset,asset]])
        for (key,value) in [("digest","sha256:123"),("digest",String(repeating:"x",count:64)),
                            ("name","Winvela-0.22.10-macOS-x86_64.dmg"),
                            ("browser_download_url","https://example.com/" + name),("state","new")] {
            var changed = asset
            changed[key] = value
            rejects(["assets":[changed]])
        }
        print("Verified release ordering, channels, tags, download origin, architecture and digest")
    }
}
