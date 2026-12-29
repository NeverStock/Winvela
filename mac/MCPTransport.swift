import Foundation

struct AgentRequest: Decodable, Sendable {
    struct Args: Decodable, Sendable {
        var sessionId, profileId, frameId, text, key, action, path, direction, name: String?
        var x, y, toX, toY, steps, offset: Int?
    }
    let client, agent, name: String
    let pid: Int32
    let arguments: Args
    var identity: String { client + "-" + String(pid) + "-" + agent }
    var label: String { (agent.isEmpty ? "MCP" : agent) + " (PID " + String(pid) + ")" }
}

// Read and write on background queues. Only the main actor owns a pending
// request and decides whether it is still authorized. Reply closes the peer.
@MainActor
final class AgentCall {
    let request: AgentRequest
    let verifiedClient: AgentClient?
    private var socket: Int32
    private let deadline = ContinuousClock.now + .seconds(55)
    init(_ request: AgentRequest, _ fd: Int32, client: AgentClient? = nil) {
        self.request=request
        socket=fd
        verifiedClient=client
    }
    var pending: Bool {socket >= 0 && .now < deadline && vc_mcp_pending(socket)}
    func finish(_ data: [String:Any], image: String? = nil) {
        var content = [["type":"text","text":json(data)]]
        if let image {content.append(["type":"image","mimeType":"image/jpeg","data":image])}
        reply(["content":content, "structuredContent":data, "isError":false])
    }
    func reject(_ text: String) {
        reply(["content":[["type":"text","text":text]],"isError":true])
    }
    private func reply(_ response: [String:Any]) {
        guard socket >= 0 else {return}
        let fd = socket
        socket = -1
        DispatchQueue.global(qos:.userInitiated).async {vc_mcp_reply(fd,json(response))}
    }
    deinit {if socket >= 0 {Darwin.close(socket)}}
}

@MainActor
final class AgentTransport {
    private var reader: DispatchSourceRead?
    private var reading = 0
    private var epoch = UUID()

    func start(_ deliver: @escaping @MainActor (AgentCall)->Void) -> Bool {
        if reader != nil {return true}
        let fd = vc_mcp_open()
        guard fd >= 0 else {return false}
        let stamp=epoch
        let source=DispatchSource.makeReadSource(fileDescriptor:fd,queue:.main)
        source.setCancelHandler {vc_mcp_close(fd)}
        source.setEventHandler { [weak self] in
            guard let self,self.epoch==stamp else {return}
            let peer=vc_mcp_accept(fd)
            guard peer>=0 else {return}
            guard self.reading < 12 else {Darwin.close(peer);return}
            self.reading+=1
            DispatchQueue.global(qos:.userInitiated).async {
                let packet: AgentRequest? = {
                    guard let p=vc_mcp_read(peer) else {return nil}
                    defer {vc_release(p)}
                    return try? JSONDecoder().decode(AgentRequest.self, from:Data(bytes:p,count:strlen(p)))
                }()
                let client=packet.flatMap { AgentClient.verified(for:$0) }
                DispatchQueue.main.async {
                    self.reading-=1
                    guard let packet,self.epoch==stamp,vc_mcp_pending(peer) else {Darwin.close(peer);return}
                    deliver(AgentCall(packet,peer,client:client))
                }
            }
        }
        reader=source
        source.resume()
        return true
    }
    func close() {
        epoch=UUID()
        reader?.cancel()
        reader=nil
    }
}
