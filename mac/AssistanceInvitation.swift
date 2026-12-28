import Foundation
import Darwin

// Treat an invitation as a short-lived secret. Never feed it to the saved-PC importer.
struct AssistanceInvitation:Identifiable {
    let id=UUID()
    enum Failure:Error, Equatable { case invalid, unsupported, expired, future, password }
    static let limit = 256 * 1024
    let sender:String
    let start:Date
    let end:Date
    let xml:String
    let passStub:String

    init(file:URL) throws {
        guard file.isFileURL, file.pathExtension.lowercased()=="msrcincident" else {throw Failure.invalid}
        let fd=open(file.path,O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard fd>=0 else {throw Failure.invalid}
        let file=FileHandle(fileDescriptor:fd,closeOnDealloc:true)
        defer { try? file.close() }
        var info=stat()
        guard fstat(fd,&info)==0,(info.st_mode & S_IFMT)==S_IFREG,
              (1...Self.limit).contains(Int(info.st_size)),
              let bytes=try file.read(upToCount:Self.limit+1),bytes.count==info.st_size else {throw Failure.invalid}
        try self.init(data:bytes)
    }
    func checkTime(now:Date=Date()) throws {
        guard now>=start else {throw Failure.future}
        guard now<end else {throw Failure.expired}
    }
    init(data:Data) throws {
        guard !data.isEmpty,data.count<=Self.limit else {throw Failure.invalid}
        let encoding:String.Encoding
        if data.starts(with:[0xff,0xfe]) || data.starts(with:[60,0]) {encoding = .utf16LittleEndian}
        else if data.starts(with:[0xfe,0xff]) || data.starts(with:[0,60]) {encoding = .utf16BigEndian}
        else {encoding = .utf8}
        guard var text=String(data:data,encoding:encoding),!text.contains("\0") else {throw Failure.invalid}
        if text.first=="\u{feff}" {text.removeFirst()}
        text=text.trimmingCharacters(in:.whitespacesAndNewlines)
        // Windows can label UTF-16 input as "Unicode". Decode once and remove the declaration.
        if text.hasPrefix("<?xml "),let mark=text.range(of:"?>"),text.distance(from:text.startIndex,to:mark.upperBound)<160 {
            text=String(text[mark.upperBound...])
        }
        guard !text.contains("<!"),!text.contains("<?") else {throw Failure.invalid}
        let reader=InvitationXML()
        let parser=XMLParser(data:Data(text.utf8))
        parser.shouldResolveExternalEntities=false
        parser.externalEntityResolvingPolicy = .never
        parser.delegate=reader
        guard parser.parse(),parser.parserError==nil,reader.done,let fields=reader.fields else {throw Failure.invalid}
        func number(_ key:String) throws -> UInt32 {
            guard let t=fields[key],t.utf8.allSatisfy({(48...57).contains($0)}),let n=UInt32(t),n>0 else {throw Failure.invalid}
            return n
        }
        guard let name=fields["USERNAME"],!name.isEmpty,name.utf8.count<=256,
              name.unicodeScalars.allSatisfy({!CharacterSet.controlCharacters.contains($0) && $0.properties.generalCategory != .format}),
              let stub=fields["PassStub"],(1...128).contains(stub.utf8.count),
              stub.utf8.allSatisfy({(33...126).contains($0) && $0 != 34 && $0 != 60 && $0 != 62}) else {throw Failure.invalid}
        sender=name
        passStub=stub
        let created=try number("DtStart"),duration=try number("DtLength")
        start=Date(timeIntervalSince1970:Double(created))
        end=start.addingTimeInterval(60*Double(duration))
        // Windows 11 can omit both legacy attributes for an LHTICKET-only invitation.
        // Reject explicit non-encrypted flags and ambiguous mixed envelopes without a flag.
        let legacyFlag=fields["RCTICKETENCRYPTED"]
        guard let ticket=fields["LHTICKET"],
              legacyFlag=="1" || (legacyFlag==nil && fields["RCTICKET"]==nil) else {throw Failure.unsupported}
        guard !ticket.isEmpty,ticket.utf8.count.isMultiple(of:32),ticket.utf8.allSatisfy({$0.isHex}) else {throw Failure.invalid}
        // Rebuild the envelope so the XML parser and FreeRDP's attribute reader agree.
        // Only the encrypted ticket supplies endpoints. No fallback to an unverified address.
        let clean=stub.replacingOccurrences(of:"&",with:"&amp;")
        xml="<UPLOADINFO TYPE=\"Escalated\"><UPLOADDATA LHTICKET=\"\(ticket)\" PassStub=\"\(clean)\" RCTICKETENCRYPTED=\"1\" DtStart=\"\(created)\" DtLength=\"\(duration)\" /></UPLOADINFO>"
    }
}

private extension UInt8 {
    var isHex:Bool {(48...57).contains(self) || (65...70).contains(self) || (97...102).contains(self)}
}

private final class InvitationXML:NSObject,XMLParserDelegate {
    var fields:[String:String]?
    var done=false
    var depth=0
    func parser(_ parser:XMLParser,didStartElement name:String,namespaceURI:String?,qualifiedName:String?,attributes attrs:[String:String]) {
        guard !done else {parser.abortParsing();return}
        switch (depth,name) {
        case (0,"UPLOADINFO") where attrs["TYPE"]=="Escalated":break
        case (1,"UPLOADDATA") where fields==nil:fields=attrs
        default:parser.abortParsing();return
        }
        depth+=1
    }
    func parser(_ parser:XMLParser,didEndElement name:String,namespaceURI:String?,qualifiedName:String?){
        depth-=1
        done=depth==0
    }
    func parser(_ parser:XMLParser,foundCharacters text:String){
        if !text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty {parser.abortParsing()}
    }
}

extension AssistanceInvitation {
    struct Endpoint:Hashable {
        let host:String
        let port:UInt16
        let transportSessionID:UInt32?
        var address:String {host.contains(":") ? "[\(host)]:\(port)" : "\(host):\(port)"}
        init?(_ host:String, _ port:UInt32, transportSessionID:UInt32?=nil) {
            guard let port=UInt16(exactly:port),port>0,!host.isEmpty,host.utf8.count<=255 else {return nil}
            if host.contains(":") {
                let p=host.split(separator:"%",omittingEmptySubsequences:false)
                var addr=in6_addr()
                guard p.count<=2,inet_pton(AF_INET6,String(p[0]),&addr)==1,
                    p.count==1 || UInt32(p[1]) != nil else {return nil}
            } else {
                let labels=host.split(separator:".",omittingEmptySubsequences:false)
                guard labels.allSatisfy({part in
                    (1...63).contains(part.utf8.count) && part.first != "-" && part.last != "-" &&
                    part.utf8.allSatisfy{ (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || $0==45 || $0==95 }
                }) else {return nil}
            }
            self.host=host
            self.port=port
            self.transportSessionID=transportSessionID
        }
    }

    struct Details {
        let endpoints:[Endpoint]
        let fingerprint:String
        let sessionID:String
        var supportsViewing:Bool { !fingerprint.hasPrefix("SHA1:") }
    }

    func inspect(password:String,now:Date=Date()) throws -> Details {
        try checkTime(now:now)
        guard (1...128).contains(password.utf8.count), !password.contains("\0") else {throw Failure.password}
        let reader=ConnectionXML()
        let success=vk_invitation(xml,password,Unmanaged.passUnretained(reader).toOpaque()){ pointer,text,count in
            guard let pointer,let text else {return 0}
            let reader=Unmanaged<ConnectionXML>.fromOpaque(pointer).takeUnretainedValue()
            let data=Data(bytesNoCopy:UnsafeMutableRawPointer(mutating:text),count:count,deallocator:.none)
            return reader.read(data) ? 1 : -1
        }
        guard success != 0 else {throw Failure.password}
        guard success==1, let details=reader.details else {throw Failure.unsupported}
        return details
    }
}

// MS-RAI 2.2.2. Read only the TCP listeners and the expected public key hash.
// A displayed hash is an expectation from the invitation, never proof of a live peer.
private final class ConnectionXML:NSObject,XMLParserDelegate {
    private var stack=[String]()
    private var pin:String?
    private var sessionID:String?
    private var tcp=false
    private var transportSessionID:UInt32?
    private var endpoints=[AssistanceInvitation.Endpoint]()
    private var valid=true
    var details:AssistanceInvitation.Details? {
        guard valid,let pin,let sessionID,!endpoints.isEmpty,stack.isEmpty else {return nil}
        return .init(endpoints:endpoints, fingerprint:pin,sessionID:sessionID)
    }
    func read(_ data:Data)->Bool {
        guard data.range(of:Data("<!".utf8))==nil,!data.contains(0) else {return false}
        // WinPR may leave the final block padding in the decoded UTF-16
        // connection string. Accept only complete repeated padding pairs.
        guard var decoded=String(data:data,encoding:.utf8) else {return false}
        if let v=decoded.unicodeScalars.last?.value, v%257==0, (2...16).contains(v/257), (v/257)%2==0 {
            let count=Int(v/257)/2
            guard decoded.utf16.count.isMultiple(of:8),
                  decoded.unicodeScalars.suffix(count).allSatisfy({$0.value==v}) else {return false}
            decoded.unicodeScalars.removeLast(count)
        }
        let parser=XMLParser(data:Data(decoded.utf8))
        parser.shouldResolveExternalEntities=false
        parser.externalEntityResolvingPolicy = .never
        parser.delegate=self
        return parser.parse() && parser.parserError==nil && valid
    }
    func parser(_ parser:XMLParser,didStartElement name:String,namespaceURI:String?,qualifiedName:String?,attributes attrs:[String:String]) {
        func reject(){valid=false;parser.abortParsing()}
        switch (stack.last,name) {
        case (nil,"E"),("E","C"):break
        case ("E","A"):
            guard pin==nil,let id=attrs["ID"],(1...512).contains(id.utf8.count),
                  id.utf8.allSatisfy({(33...126).contains($0)}) else {return reject()}
            sessionID=id
            let label=attrs["KH2"] ?? ("sha1:"+(attrs["KH"] ?? ""))
            let pair=label.split(separator:":",omittingEmptySubsequences:false)
            guard pair.count==2, let length=["sha1":20,"sha256":32,"sha384":48,"sha512":64][pair[0].lowercased()],
                  (attrs["KH2"]==nil || length != 20),
                  let digest=Data(base64Encoded:String(pair[1])),digest.count==length else {return reject()}
            pin=pair[0].uppercased()+":"+digest.base64EncodedString()
        case ("C","T"):
            tcp=attrs["ID"]=="1"
            transportSessionID=nil
            if tcp,let sid=attrs["SID"] {
                guard sid.utf8.allSatisfy({(48...57).contains($0)}),let value=UInt32(sid) else {return reject()}
                transportSessionID=value
            }
        case ("T","L"):
            guard endpoints.count<128 else {return reject()}
            if tcp,let host=attrs["N"],let p=attrs["P"],let port=UInt32(p),
               let endpoint=AssistanceInvitation.Endpoint(host,port,transportSessionID:transportSessionID),!endpoints.contains(endpoint) {
                endpoints.append(endpoint)
            }
        default: return reject()
        }
        stack.append(name)
    }
    func parser(_ parser:XMLParser,didEndElement name:String,namespaceURI:String?,qualifiedName:String?){
        if stack.popLast() != name {valid=false;parser.abortParsing()}
    }
}
