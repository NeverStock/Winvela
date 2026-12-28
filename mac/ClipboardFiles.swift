import AppKit

// The Rust adapter maps this local tag to the peer's actual registered format ID.
let fileListFormat:UInt32 = 0xc001

@MainActor
final class ClipboardFiles {
    private var panel:NSVisualEffectView?
    private let title=NSTextField(wrappingLabelWithString:"")
    private let progress=NSProgressIndicator()
    private let cancel=NSButton()
    private let rate=NSTextField(labelWithString:"")
    private let eta=NSTextField(labelWithString:"")
    private lazy var metrics=NSStackView(views:[rate,NSView(),eta])
    private var lastDisplay:TimeInterval=0
    private var dismiss:DispatchWorkItem?
    private var lastState:Int32=0
    var receiving=false
    var offering=false
    var busy:Bool {receiving || offering}
    private var retained:(folder:URL,change:Int,original:[String])?
    private var action:(()->Void)?

    init(){
        // Remove abandoned, expired staging directories after a crash or quit.
        #if !PREVIEW
        let tmp=FileManager.default.temporaryDirectory
        DispatchQueue.global(qos:.utility).async {
            let fm=FileManager.default
            guard let dirs=try? fm.contentsOfDirectory(at:tmp,includingPropertiesForKeys:nil) else{return}
            for dir in dirs where dir.lastPathComponent.range(of:"^Winvela-Clipboard-[0-9a-f]{32}$",options:.regularExpression) != nil {
                if let v=try? dir.resourceValues(forKeys:[.isDirectoryKey,.isSymbolicLinkKey,.contentModificationDateKey]),
                   v.isDirectory==true,v.isSymbolicLink==false,
                   let date=v.contentModificationDate,date.timeIntervalSinceNow < -86400 {
                    try? fm.removeItem(at:dir)
                }
            }
        }
        #endif
    }

    func expire(_ board:NSPasteboard){
        guard let old=retained,old.change != board.changeCount else{return}
        retained=nil
        // Finder may still be pasting to a slow volume when the clipboard changes.
        DispatchQueue.global(qos:.utility).asyncAfter(deadline:.now()+900){
            try? FileManager.default.removeItem(at:old.folder)
        }
    }

    func selection(_ board:NSPasteboard)->Data? {
        guard let items=board.pasteboardItems,!items.isEmpty else{return nil}
        var names=[String]()
        for item in items {
            guard let value=item.string(forType:.fileURL),let url=URL(string:value),url.isFileURL,
                  (url.host ?? "").isEmpty || url.host=="localhost",url.path.hasPrefix("/") else{return nil}
            names.append(url.path)
        }
        // NSURL uses decomposed Unicode in file paths. Relay the original
        // Windows spelling only for the same, unchanged pasteboard selection.
        if let retained,retained.change==board.changeCount,retained.original==names {
            names=retained.original
        }
        return try? JSONEncoder().encode(names)
    }

    func receive(_ data:Data,_ canvas:Canvas,_ board:NSPasteboard,change:Int)->Bool {
        receiving=false
        guard let names=try? JSONDecoder().decode([String].self,from:data),let first=names.first else{return false}
        let folder=URL(fileURLWithPath:first).deletingLastPathComponent()
        let urls=names.map{NSURL(fileURLWithPath:$0)}
        guard board.changeCount==change else{
            DispatchQueue.global(qos:.utility).async{try? FileManager.default.removeItem(at:folder)}
            return false
        }
        board.clearContents()
        expire(board)
        let ok=board.writeObjects(urls)
        retained=(folder,ok ? board.changeCount : -1,names)
        show(canvas,L(ok ? "filesReady":"filesFailed"))
        return ok
    }

    func clear(){
        receiving=false
        offering=false
        lastState=0
        hide()
    }

    // Display bytes in the selected UI language, using decimal units like Finder.
    private func byteString(_ amount:UInt64)->String {
        let locale=Locale(identifier:Language.shared.code)
        let style=ByteCountFormatStyle(style:.file,allowedUnits:.all,spellsOutZero:false,locale:locale)
        return style.format(Int64(clamping:amount))
    }
    static func remaining(_ p:FileProgress)->String {
        guard p.speed>0, p.total>p.done else{return "—"}
        let left=p.total-p.done
        let seconds=left/p.speed+(left%p.speed>0 ? 1:0)
        let minutes=String(format:"%02d",Int(seconds/60%60))
        let tail=String(format:"%02d",Int(seconds%60))
        return (seconds>=3600 ? "\(seconds/3600):":"")+minutes+":"+tail
    }

    func update(_ state:Int32,_ p:FileProgress,_ canvas:Canvas,cancel:@escaping ()->Void) {
        if state<0 {
            clear()
            let key:String
            switch state {
                case -2: key="filesBlocked"
                case -3: key="filesLimit"
                case -4: key="filesHuge"
                default: key="filesFailed"
            }
            show(canvas,L(key))
        } else if state>0 {
            receiving=state==1
            let now=ProcessInfo.processInfo.systemUptime
            guard state != lastState || now-lastDisplay>=0.17 else{return}
            lastDisplay=now
            action=cancel
            let preparing=state==102 || p.total==0
            let label=L(state==102 ? "filesPreparing":state==103 ? "filesSending":"filesCopying")
            let fraction=preparing ? 0:min(1,Double(p.done)/Double(p.total))
            show(canvas,label,preparing ? -1:fraction*100)
            metrics.isHidden=preparing
            if !preparing {
                rate.stringValue=p.speed==0 ? "—":L("filesRate",byteString(p.speed))
                eta.stringValue=L("filesETA",Self.remaining(p))
                progress.toolTip=byteString(p.done)+" / "+byteString(p.total)
                progress.setAccessibilityValueDescription(progress.toolTip)
            }
        } else if lastState>0 {
            receiving=false
            hide()
        }
        lastState=state
    }

    func hide(){
        dismiss?.cancel()
        dismiss=nil
        panel?.removeFromSuperview()
        panel=nil
        action=nil
    }

    @objc private func stop(){ action?() }
    #if PREVIEW
    var speedVisible:Bool {panel != nil && !metrics.isHidden && rate.stringValue != "—" && !rate.stringValue.isEmpty && !eta.stringValue.contains("—") && eta.stringValue.contains(":") && !rate.stringValue.contains("filesRate")}
    func cancelFromProgress(){ cancel.performClick(nil) }
    #endif

    func show(_ canvas:Canvas,_ message:String,_ percent:Double?=nil){
        dismiss?.cancel()
        if panel==nil {
            let box=NSVisualEffectView()
            box.material = .hudWindow
            box.state = .active
            box.blendingMode = .withinWindow
            box.wantsLayer=true
            box.layer?.cornerRadius=14
            box.layer?.masksToBounds=true
            title.font = .systemFont(ofSize:13,weight:.medium)
            title.alignment = .center
            title.preferredMaxLayoutWidth=312
            progress.style = .bar
            progress.controlSize = .small
            progress.maxValue=100
            cancel.image=NSImage(systemSymbolName:"xmark.circle.fill",accessibilityDescription:L("cancel"))
            cancel.bezelStyle = .regularSquare
            cancel.isBordered=false
            cancel.target=self
            cancel.action=#selector(stop)
            cancel.toolTip=L("cancel")
            for field in [rate,eta] {
                field.font = .monospacedDigitSystemFont(ofSize:12,weight:.regular)
                field.lineBreakMode = .byTruncatingTail
                field.textColor = .secondaryLabelColor
            }
            metrics.alignment = .firstBaseline
            metrics.spacing=6
            let stack=NSStackView(views:[title,progress,metrics])
            stack.orientation = .vertical
            stack.alignment = .centerX
            stack.spacing=8
            let row=NSStackView(views:[stack,cancel])
            row.spacing=12
            row.alignment = .centerY
            box.addSubview(row)
            canvas.addSubview(box)
            row.translatesAutoresizingMaskIntoConstraints=false
            box.translatesAutoresizingMaskIntoConstraints=false
            NSLayoutConstraint.activate([
                box.centerXAnchor.constraint(equalTo:canvas.centerXAnchor),
                box.bottomAnchor.constraint(equalTo:canvas.bottomAnchor,constant:-52),
                row.leadingAnchor.constraint(equalTo:box.leadingAnchor,constant:18),
                row.trailingAnchor.constraint(equalTo:box.trailingAnchor,constant:-18),
                row.topAnchor.constraint(equalTo:box.topAnchor,constant:12),
                row.bottomAnchor.constraint(equalTo:box.bottomAnchor,constant:-12),
                progress.widthAnchor.constraint(equalToConstant:282),
                metrics.widthAnchor.constraint(equalTo:progress.widthAnchor),
                title.widthAnchor.constraint(lessThanOrEqualToConstant:312)
            ])
            panel=box
        }
        title.stringValue=message
        cancel.isHidden=percent==nil
        progress.isHidden=percent==nil
        metrics.isHidden=(percent ?? -1)<0
        if let p=percent {
            progress.isIndeterminate=p<0
            if p<0 {progress.startAnimation(nil)}
            else {progress.stopAnimation(nil);progress.doubleValue=p}
        } else {
            action=nil
            progress.stopAnimation(nil)
            lastState=0
            let task=DispatchWorkItem{[weak self] in self?.hide()}
            dismiss=task
            DispatchQueue.main.asyncAfter(deadline:.now()+3.5,execute:task)
        }
    }
}
