import AppKit

// Ownership follows the live session, so returning to the library or moving a
// window keeps the terminal scrollback and any in-flight SFTP transfer.
@MainActor
final class SSHWorkspace {
    let id:UInt64
    private unowned let model:Model
    private(set) var console:SSHConsole?
    private(set) var files:SFTPBrowser?
    var view:NSView { if let console {return console};return files! }

    init(_ session:Connection, model:Model) {
        let id=session.id
        self.id=id
        self.model=model
        if session.kind == .ssh {
            console=SSHConsole(send:{[weak model] bytes in
                guard let model,!bytes.isEmpty else{return false}
                let accepted=bytes.withUnsafeBytes {raw in
                    vc_ssh_input(model.core,id,raw.bindMemory(to:UInt8.self).baseAddress,raw.count)
                }
                if !accepted {NSSound.beep()}
                return accepted
            },resize:{[weak model] cols,rows in
                if let model {vc_ssh_resize(model.core,id,UInt32(cols),UInt32(rows))}
            })
        } else {
            files=SFTPBrowser{[weak self] args in
                guard let self else{return}
                var request=args
                request["op"]="sftp"
                request["id"]=id
                if let error=self.model.call(request).error {
                    self.files?.receive(["event":"error","message":error])
                }
            }
        }
    }
    func focus() {
        console?.focus()
        files?.focus()
    }
    func drain() {
        // Yield to user input between batches, even during sustained output.
        for _ in 0..<8 {
            var count=0
            guard let ptr=vc_ssh_output(model.core,id,&count) else{return}
            let bytes=Data(bytes:ptr,count:count)
            vc_ssh_free(ptr,count)
            if let console {
                console.receive(bytes)
            } else if let event=try? JSONSerialization.jsonObject(with:bytes) as? [String:Any] {
                files?.receive(event)
            }
        }
        wakeUI()
    }
    func finish() {
        view.removeFromSuperview()
        console?.finish()
        files?.finish()
    }
}
