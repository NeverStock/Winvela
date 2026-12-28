import Foundation

@_silgen_name("wv_check_fixtures")
private func checkFixtures()->Int32

@_silgen_name("wv_example")
private func example(_ n:Int32,_ password:Int32)->UnsafePointer<CChar>

@main
struct TestInvitations {
    static func main() throws {
        precondition(checkFixtures()==0)
        typealias Invite=AssistanceInvitation
        let now=Date(timeIntervalSince1970:1_800_000_000)
        let xml="<UPLOADINFO TYPE=\"Escalated\"><UPLOADDATA USERNAME=\"Help &amp; Support\" LHTICKET=\"\(String(repeating:"0",count:32))\" PassStub=\"A&amp;B\" DtStart=\"1800000000\" DtLength=\"10\" RCTICKETENCRYPTED=\"1\" /></UPLOADINFO>"
        func fail(_ problem:Invite.Failure,line:Int=#line,_ work:() throws -> Void) {
            do {try work();fatalError("Unexpected success")} catch let error as Invite.Failure {
                precondition(error==problem,"Line \(line) expected \(problem), got \(error)")
            } catch {fatalError("Unexpected error")}
        }
        func invalid(_ t:String){fail(.invalid){_=try Invite(data:Data(t.utf8))}}
        for encoding in [String.Encoding.utf8,.utf16,.utf16LittleEndian,.utf16BigEndian] {
            let value=try Invite(data:("<?xml version=\"1.0\" encoding=\"Unicode\" ?>"+xml).data(using:encoding)!)
            precondition(value.sender=="Help & Support" && value.end.timeIntervalSince(value.start)==600)
            try value.checkTime(now:now)
            try value.checkTime(now:now.addingTimeInterval(599))
            fail(.future){try value.checkTime(now:now.addingTimeInterval(-1))}
            fail(.expired){try value.checkTime(now:now.addingTimeInterval(600))}
        }
        let directory=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:false)
        defer {try? FileManager.default.removeItem(at:directory)}
        let path=directory.appendingPathComponent("Invite.MSRCINCIDENT")
        try Data(xml.utf8).write(to:path)
        let read=try Invite(file:path)
        precondition(read.sender=="Help & Support")
        let symlink=directory.appendingPathComponent("Link.msrcIncident")
        try FileManager.default.createSymbolicLink(at:symlink,withDestinationURL:path)
        fail(.invalid){_=try Invite(file:symlink)}
        fail(.invalid){_=try Invite(file:directory.appendingPathComponent("File.rdp"))}
        invalid("<!DOCTYPE a [<!ENTITY b 'c'>]>"+xml)
        invalid(xml+xml)
        invalid(xml.replacingOccurrences(of:"DtLength",with:"Other"))
        invalid(xml.replacingOccurrences(of:"Help",with:"Help&#x202E;"))
        invalid(xml.replacingOccurrences(of:"PassStub",with:"XPassStub"))
        invalid(xml.replacingOccurrences(of:"</UPLOADINFO>",with:"<UPLOADDATA/></UPLOADINFO>"))
        invalid(xml.replacingOccurrences(of:"LHTICKET=\"",with:"LHTICKET=\"0"))
        invalid(xml+"\0")
        invalid(xml+String(repeating:" ",count:Invite.limit))
        for host in ["/tmp/channel","|123","ws://other","user@host","host:123","::%a","host\n", "path/other"] {
            precondition(Invite.Endpoint(host,5900)==nil)
        }
        let noFlag=xml.replacingOccurrences(of:" RCTICKETENCRYPTED=\"1\"",with:"")
        let modern=try Invite(data:Data(noFlag.utf8))
        let flagged=try Invite(data:Data(xml.utf8))
        precondition(modern.xml==flagged.xml && modern.passStub==flagged.passStub)
        for flag in ["0","2",""] {
            let bad=xml.replacingOccurrences(of:"RCTICKETENCRYPTED=\"1\"",with:"RCTICKETENCRYPTED=\"\(flag)\"")
            fail(.unsupported){_=try Invite(data:Data(bad.utf8))}
        }
        let mixed=noFlag.replacingOccurrences(of:"LHTICKET=",with:"RCTICKET=\"legacy\" LHTICKET=")
        fail(.unsupported){_=try Invite(data:Data(mixed.utf8))}
        invalid(noFlag.replacingOccurrences(of:"LHTICKET=\"",with:"LHTICKET=\"0"))
        invalid(noFlag.replacingOccurrences(of:"LHTICKET=\"",with:"LHTICKET=\"zzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzz"))
        let legacy=xml.replacingOccurrences(of:"LHTICKET",with:"RCTICKET")
        fail(.unsupported){_=try Invite(data:Data(legacy.utf8))}
        for i:Int32 in [1,2] {
            let sample=String(cString:example(i,0))
            let pwd=String(cString:example(i,1))
            let value=try Invite(data:Data(sample.utf8))
            fail(.expired){_=try value.inspect(password:pwd,now:value.end)}
            fail(.password){_=try value.inspect(password:"invalid-test-value",now:value.start)}
            let result=try value.inspect(password:pwd,now:value.start)
            precondition(!result.sessionID.isEmpty && !value.passStub.isEmpty && result.supportsViewing==(i==2))
            let endpoints=result.endpoints
            precondition(!endpoints.isEmpty && !value.xml.contains("RCTICKET=\""))
            precondition(endpoints.count==4 && result.fingerprint.hasPrefix(i==1 ? "SHA1:" : "SHA256:"))
            let current=sample.replacingOccurrences(of:#"\s+RCTICKET="[^"]*""#,with:"",options:.regularExpression)
                .replacingOccurrences(of:#" RCTICKETENCRYPTED="1""#,with:"")
            precondition(!current.contains("RCTICKET"))
            let modern=try Invite(data:Data(current.utf8))
            let actual=try modern.inspect(password:pwd,now:modern.start)
            precondition(modern.passStub==value.passStub && actual.sessionID==result.sessionID &&
                         actual.fingerprint==result.fingerprint && actual.endpoints==endpoints)
            print("OK encrypted example",i,"has",endpoints.count,"endpoints and expected hash type")
        }
        try exerciseAssistancePolicy()
        print("OK invitation formats, metadata, clock boundaries, disallowed input and credentials")
    }
}
