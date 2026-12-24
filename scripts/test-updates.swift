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
        precondition(offered?.notes.isEmpty == true)
        for empty: Any in [NSNull(), " \r\n", "## Install\nSetup\n## DMG SHA-256\nabcd"] {
            let noNotes = try release(["body":empty])
            precondition(noNotes?.notes.isEmpty == true)
        }
        let body = """
        [Download](https://example.com)
        Requires macOS 14.

        ## New in 0.22.10
        - Press **⌘F** to find text.
        - Read [details](https://example.com) in `Winvela`.
        - ![External image](https://example.com/image)

        ### Fixes
        Окна сеансов

        ## Install or upgrade
        Setup
        ## DMG SHA-256
        abcd
        """
        let notes = try release(["body":body.replacingOccurrences(of:"\n",with:"\r\n")])!.notes
        precondition(notes.map { $0.spans.map(\.text).joined() } ==
                     ["Press ⌘F to find text.", "Read details in Winvela.", "Fixes", "Окна сеансов"])
        precondition(notes[0].isItem && notes[0].spans[1].bold && notes[1].spans.contains(where: \.code) && notes[2].isHeading)
        precondition(WinvelaRelease.changes(in:"Simple release notes.").count == 1)
        precondition(WinvelaRelease.changes(in:"## Install\nA\n## Highlights\n- B\n\n[Guide](https://example.com)").count == 1)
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
        print("Verified inline notes, release ordering, channels, tags, download origin, architecture and digest")
    }
}
