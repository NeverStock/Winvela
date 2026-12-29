import Foundation
import CryptoKit
import Security

// The stdio proxy's PID comes from the kernel. "clientInfo.name" is only a
// display label and cannot authenticate an application across launches.
struct AgentClient: Sendable {
    let identifier, team, executable: String

    private static func parent(_ pid: pid_t) -> pid_t? {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout.size(ofValue: info))
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size,
              info.pbi_uid == geteuid(), info.pbi_ppid > 1 else { return nil }
        return pid_t(info.pbi_ppid)
    }

    static func verified(for request: AgentRequest) -> AgentClient? {
        switch request.name {
        case "winvela_list_connections", "winvela_list_sessions",
             "winvela_request_connection", "winvela_request_control": break
        default: return nil
        }
        guard let pid = parent(request.pid) else { return nil }
        let attributes = [kSecGuestAttributePid as String: NSNumber(value: pid)] as CFDictionary
        let policy = "anchor apple generic and (certificate leaf[field.1.2.840.113635.100.6.1.13] exists or certificate leaf[field.1.2.840.113635.100.6.1.9] exists)"
        var requirement: SecRequirement?
        var code: SecCode?
        var signed: SecStaticCode?
        var info: CFDictionary?
        guard SecCodeCopyGuestWithAttributes(nil, attributes, [], &code) == errSecSuccess, let code,
              SecRequirementCreateWithString(policy as CFString, [], &requirement) == errSecSuccess, let requirement,
              SecCodeCheckValidity(code, [], requirement) == errSecSuccess,
              SecCodeCopyStaticCode(code, [], &signed) == errSecSuccess, let signed,
              SecCodeCopySigningInformation(signed, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess,
              let fields = info as? [String: Any],
              let team = fields[kSecCodeInfoTeamIdentifier as String] as? String, !team.isEmpty,
              let identifier = fields[kSecCodeInfoIdentifier as String] as? String, !identifier.isEmpty,
              let path = fields[kSecCodeInfoMainExecutable as String] as? URL, path.isFileURL,
              parent(request.pid) == pid else { return nil }
        return AgentClient(identifier: identifier, team: team, executable: path.resolvingSymlinksInPath().path)
    }
}

struct AgentPermission: Codable, Hashable {
    enum Action: String, Codable { case list, connect, control, assistance }
    let client: String
    let action: Action
    let scope: String

    static func digest(_ fields: [String]) -> String {
        SHA256.hash(data: Data(json(fields).utf8)).map { String(format: "%02x", $0) }.joined()
    }

    init(_ client: AgentClient, agent: String, action: Action, scope: String) {
        self.client = Self.digest([client.team, client.identifier, client.executable, agent])
        self.action = action
        self.scope = scope
    }
}
