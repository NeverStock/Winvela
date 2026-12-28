// Research harness only. This file is never linked into the app.
// Exercise a reference permission model independently of the MS-RA transport.
import CryptoKit
import Foundation

private struct AssistancePolicy {
    enum Access {case waitingForView,watching,requested,controlling,closed}
    private(set) var access:Access = .waitingForView
    private var generation:UInt64=0

    init?(expected:String,serverPublicKeyBlob:Data) {
        guard !serverPublicKeyBlob.isEmpty else {return nil}
        let parts=expected.split(separator:":",omittingEmptySubsequences:false)
        guard parts.count==2,let digest=Data(base64Encoded:String(parts[1])) else {return nil}
        let matches:Bool
        switch parts[0].lowercased() {
        case "sha256":matches=SHA256.hash(data:serverPublicKeyBlob)==digest
        case "sha384":matches=SHA384.hash(data:serverPublicKeyBlob)==digest
        case "sha512":matches=SHA512.hash(data:serverPublicKeyBlob)==digest
        default:return nil
        }
        guard matches else {return nil}
    }
    mutating func viewGranted(){
        if access == .waitingForView {access = .watching}
    }
    mutating func requestControl()->Bool {
        guard access == .watching else {return false}
        access = .requested
        return true
    }
    // Names from MS-RA 3.15.5 after the transport decodes a channel 71 command.
    mutating func command(_ name:String){
        guard access == .requested || access == .controlling else {return}
        switch name {
        case "ACCEPTRC":
            if access == .requested {access = .controlling}
        case "REJECTRC","DENIEDRC","DENIEDRC ","TAKECONTROL","ESCRC":
            release()
        default: close()
        }
    }
    mutating func release(){
        guard access == .controlling || access == .requested else {return}
        access = .watching
        generation+=1
    }
    mutating func close(){access = .closed}
    var inputToken:UInt64? {access == .controlling ? generation : nil}
    func canSend(_ token:UInt64)->Bool {inputToken==token}
}

func exerciseAssistancePolicy() throws {
    let blob=Data("synthetic public key blob".utf8)
    let pin="sha256:"+Data(SHA256.hash(data:blob)).base64EncodedString()
    precondition(AssistancePolicy(expected:pin,serverPublicKeyBlob:blob+Data([1]))==nil)
    precondition(AssistancePolicy(expected:"",serverPublicKeyBlob:blob)==nil)
    precondition(AssistancePolicy(expected:"sha1:invalid",serverPublicKeyBlob:blob)==nil)
    for response in ["REJECTRC","DENIEDRC","DENIEDRC ","TAKECONTROL","ESCRC"] {
        var p=AssistancePolicy(expected:pin,serverPublicKeyBlob:blob)!
        precondition(!p.requestControl())
        p.command("ACCEPTRC")
        precondition(p.inputToken==nil)
        p.viewGranted()
        p.command("ACCEPTRC")
        precondition(p.inputToken==nil && p.requestControl() && !p.requestControl())
        p.command(response)
        p.command("ACCEPTRC")
        precondition(p.inputToken==nil && p.requestControl())
        p.command("ACCEPTRC")
        let first=p.inputToken!
        precondition(p.canSend(first))
        p.command(response)
        precondition(!p.canSend(first) && p.requestControl())
        p.command("ACCEPTRC")
        precondition(p.inputToken != nil && !p.canSend(first))
        p.release()
        precondition(p.inputToken==nil)
        p.close()
        p.viewGranted()
        precondition(!p.requestControl() && p.inputToken==nil)
    }
    print("OK synthetic server-key matching, consent, refusal, revocation, queued input and disconnect")
}
