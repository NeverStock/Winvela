import Foundation
import CryptoKit
import Security

// Prepare the replacement away from the running copy. Only the quit handler installs it.
final class StagedUpdate {
    let release: WinvelaRelease
    let destination: URL
    let candidate: URL
    private let original: String
    private let directory: URL
    private let requirements: [(String, SecRequirement)]

    private static let service = "Contents/XPCServices/local.winvela.rdp.access.xpc"
    private static let flags = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSCheckNestedCode | kSecCSStrictValidate)
    enum Failure: Error { case image, signature, version, location, swap }

    private init(_ release: WinvelaRelease, destination: URL, original: String, directory: URL) throws {
        self.release = release
        self.destination = destination
        self.original = original
        self.directory = directory
        candidate = directory.appendingPathComponent("Winvela.app")
        // Pin both identities to this installation, never to a value from the feed.
        requirements = try ["", Self.service].map { relative in
            let code = try Self.code(at: destination.appendingPathComponent(relative))
            var rule: SecRequirement?
            guard SecCodeCopyDesignatedRequirement(code, [], &rule) == errSecSuccess,
                  let rule else { throw Failure.signature }
            return (relative, rule)
        }
    }
    deinit { try? FileManager.default.removeItem(at: directory) }

    private static func code(at url: URL) throws -> SecStaticCode {
        var code: SecStaticCode?
        guard SecStaticCodeCreateWithPath(url as CFURL, [], &code) == errSecSuccess, let code else {
            throw Failure.signature
        }
        return code
    }

    private func validate(_ url: URL, version: String) throws {
        let contents = url.appendingPathComponent("Contents")
        guard url.resolvingSymlinksInPath().path == url.standardizedFileURL.path,
              contents.resolvingSymlinksInPath().path == contents.standardizedFileURL.path else {
            throw Failure.location
        }
        for (relative, rule) in requirements {
            let code = try Self.code(at: url.appendingPathComponent(relative))
            guard SecStaticCodeCheckValidity(code, Self.flags, rule) == errSecSuccess else {
                throw Failure.signature
            }
        }
        let data = try Data(contentsOf: contents.appendingPathComponent("Info.plist"))
        guard let info = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String:Any],
              info["CFBundleIdentifier"] as? String == "local.winvela.rdp",
              info["CFBundleShortVersionString"] as? String == version,
              let minimum = info["LSMinimumSystemVersion"] as? String,
              let required = WinvelaRelease.Version(minimum.split(separator: ".").count == 2 ? minimum + ".0" : minimum),
              let system = WinvelaRelease.Version(Self.systemVersion), system >= required else {
            throw Failure.version
        }
    }

    private static var systemVersion: String {
        let os = ProcessInfo.processInfo.operatingSystemVersion
        return "\(os.majorVersion).\(os.minorVersion).\(os.patchVersion)"
    }

    private static func diskImage(_ arguments: [String]) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/hdiutil")
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw Failure.image }
    }

    static func prepare(_ release: WinvelaRelease, for destination: URL, current: String) async throws -> StagedUpdate {
        let fm = FileManager.default
        guard let old = WinvelaRelease.Version(current), let new = WinvelaRelease.Version(release.version),
              new > old, destination.lastPathComponent == "Winvela.app",
              fm.isWritableFile(atPath: destination.path) else { throw Failure.location }
        let folder = try fm.url(for: .itemReplacementDirectory, in: .userDomainMask,
                                appropriateFor: destination, create: true).resolvingSymlinksInPath()
        let update: StagedUpdate
        do {
            update = try StagedUpdate(release, destination: destination, original: current, directory: folder)
        } catch {
            try? fm.removeItem(at: folder)
            throw error
        }
        try update.validate(destination, version: current)
        let (download, response) = try await WinvelaRelease.session.download(from: release.download)
        defer { try? fm.removeItem(at: download) }
        guard (response as? HTTPURLResponse)?.statusCode == 200,
              try download.resourceValues(forKeys: [.fileSizeKey]).fileSize == release.size else { throw Failure.image }
        let hash = SHA256.hash(data: try Data(contentsOf: download, options: .mappedIfSafe))
        guard hash.map({ String(format: "%02x", $0) }).joined() == release.digest else { throw Failure.image }
        try Task.checkCancellation()
        let image = folder.appendingPathComponent("Update.dmg")
        try fm.moveItem(at: download, to: image)
        let mount = folder.appendingPathComponent("Volume")
        try fm.createDirectory(at: mount, withIntermediateDirectories: false)
        try diskImage(["attach", "-readonly", "-nobrowse", "-noautoopen", "-mountpoint", mount.path, image.path])
        do {
            let source = mount.appendingPathComponent("Winvela.app")
            try update.validate(source, version: release.version)
            try fm.copyItem(at: source, to: update.candidate)
        } catch {
            try? diskImage(["detach", mount.path])
            throw error
        }
        try diskImage(["detach", mount.path])
        try fm.removeItem(at: image)
        try Task.checkCancellation()
        try update.validate(update.candidate, version: release.version)
        return update
    }

    func install() throws {
        // Reject changed files, a stale update or an intervening manual upgrade.
        try validate(destination, version: original)
        try validate(candidate, version: release.version)
        let live = destination.appendingPathComponent("Contents").path
        let next = candidate.appendingPathComponent("Contents").path
        // Preserve the app directory and Dock bookmark. No partial copy or privilege prompt.
        guard renamex_np(live, next, UInt32(RENAME_SWAP)) == 0 else { throw Failure.swap }
    }
}
