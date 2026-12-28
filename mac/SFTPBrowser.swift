import AppKit

// The browser owns only presentation state. All operations use this session's
// existing, authenticated SFTP channel. No remote paths are passed to a shell.
@MainActor
final class SFTPBrowser: NSView, NSTableViewDataSource, NSTableViewDelegate, NSTextFieldDelegate {
    private struct Entry {
        let name: String
        let directory, file: Bool
        let size, modified: UInt64

        init?(_ row: [String:Any]) {
            guard let name = row["name"] as? String, SFTPBrowser.isComponent(name) else {return nil}
            self.name = name
            directory = row["dir"] as? Bool == true
            file = !directory && row["file"] as? Bool == true
            size = (row["size"] as? NSNumber)?.uint64Value ?? 0
            modified = (row["mtime"] as? NSNumber)?.uint64Value ?? 0
        }
    }

    private enum Operation {
        case idle, listing, choosing, transferring, canceling, closed
    }
    private let request: ([String:Any]) -> Void
    private var operation = Operation.idle
    private var chooser: NSOpenPanel?
    private weak var agentChooser:NSOpenPanel?
    private var path = ""
    private var entries = [Entry]()
    private var message = ""
    private var transferName = ""
    private var started: TimeInterval = 0
    private var lastProgress: TimeInterval = 0

    private let address = NSTextField()
    private let up = NSButton()
    private let refresh = NSButton()
    private let upload = NSButton()
    private let download = NSButton()
    private let table = NSTableView()
    private let scroll = NSScrollView()
    private let empty = NSTextField(labelWithString:"")
    private let spinner = NSProgressIndicator()
    private let status = NSTextField(labelWithString:"")
    private let metric = NSTextField(labelWithString:"")
    private let progress = NSProgressIndicator()
    private let cancel = NSButton()
    private let dates = DateFormatter()

    init(request:@escaping ([String:Any]) -> Void) {
        self.request = request
        super.init(frame:NSRect(x:0,y:0,width:800,height:500))
        build()
        localize()
        DispatchQueue.main.async { [weak self] in self?.list(".") }
    }
    required init?(coder:NSCoder) {fatalError()}

    private func build() {
        let background = NSVisualEffectView()
        background.material = .windowBackground
        background.blendingMode = .withinWindow
        for (button, icon, action) in [
            (up,"arrow.up",#selector(parentFolder)),
            (refresh,"arrow.clockwise",#selector(reloadFolder)),
            (upload,"arrow.up.doc",#selector(chooseUpload)),
            (download,"arrow.down.doc",#selector(chooseDownload))
        ] {
            button.bezelStyle = .rounded
            button.image = NSImage(systemSymbolName:icon,accessibilityDescription:nil)
            button.target = self
            button.action = action
            button.imagePosition = .imageOnly
            button.setContentCompressionResistancePriority(.required,for:.horizontal)
        }
        address.bezelStyle = .roundedBezel
        address.font = .monospacedSystemFont(ofSize:12,weight:.regular)
        address.lineBreakMode = .byTruncatingHead
        address.setContentCompressionResistancePriority(.defaultLow,for:.horizontal)
        address.setContentHuggingPriority(.defaultLow,for:.horizontal)
        address.delegate = self
        address.target = self
        address.action = #selector(goToFolder)
        (address.cell as? NSTextFieldCell)?.sendsActionOnEndEditing = false
        let toolbar = NSStackView(views:[up,refresh,address,upload,download])
        toolbar.spacing = 7
        toolbar.alignment = .centerY

        table.style = .inset
        table.rowSizeStyle = .medium
        table.usesAlternatingRowBackgroundColors = true
        table.allowsColumnReordering = false
        table.columnAutoresizingStyle = .firstColumnOnlyAutoresizingStyle
        table.allowsMultipleSelection = true
        for (key, width) in [("name",310), ("sftpSize",110), ("sftpModified",170)] {
            let column = NSTableColumn(identifier:NSUserInterfaceItemIdentifier(key))
            column.minWidth = key=="name" ? 130:84
            column.width = CGFloat(width)
            column.resizingMask = key=="name" ? [.autoresizingMask,.userResizingMask] : [.userResizingMask]
            column.sortDescriptorPrototype = NSSortDescriptor(key:key,ascending:key=="name")
            table.addTableColumn(column)
        }
        table.sortDescriptors = [NSSortDescriptor(key:"name",ascending:true)]
        table.target = self
        table.doubleAction = #selector(openEntry)
        table.dataSource = self
        table.delegate = self
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = true
        empty.textColor = .secondaryLabelColor
        empty.font = .systemFont(ofSize:14,weight:.medium)
        empty.isHidden = true

        spinner.style = .spinning
        spinner.controlSize = .small
        spinner.isDisplayedWhenStopped = false
        status.font = .systemFont(ofSize:12)
        status.lineBreakMode = .byTruncatingMiddle
        status.setContentHuggingPriority(.defaultLow,for:.horizontal)
        status.setContentCompressionResistancePriority(.defaultLow,for:.horizontal)
        metric.font = .monospacedDigitSystemFont(ofSize:11,weight:.regular)
        metric.textColor = .secondaryLabelColor
        metric.lineBreakMode = .byTruncatingTail
        progress.style = .bar
        progress.controlSize = .small
        progress.maxValue = 1
        cancel.bezelStyle = .rounded
        cancel.target = self
        cancel.action = #selector(cancelTransfer)
        let footer = NSStackView(views:[spinner,status,progress,metric,cancel])
        footer.spacing = 10
        footer.alignment = .centerY
        let top = NSBox(), bottom = NSBox()
        top.boxType = .separator
        bottom.boxType = .separator
        for view in [background,toolbar,top,scroll,empty,bottom,footer] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        for item in [background,top,scroll,bottom,toolbar,footer] as [NSView] {
            let inset:CGFloat = (item===toolbar || item===footer) ? 14:0
            item.leadingAnchor.constraint(equalTo:leadingAnchor,constant:inset).isActive = true
            item.trailingAnchor.constraint(equalTo:trailingAnchor,constant:-inset).isActive = true
        }
        NSLayoutConstraint.activate([
            background.topAnchor.constraint(equalTo:topAnchor),
            background.bottomAnchor.constraint(equalTo:bottomAnchor),
            toolbar.topAnchor.constraint(equalTo:topAnchor),
            toolbar.heightAnchor.constraint(equalToConstant:48),
            top.topAnchor.constraint(equalTo:toolbar.bottomAnchor),
            scroll.topAnchor.constraint(equalTo:top.bottomAnchor),
            scroll.bottomAnchor.constraint(equalTo:bottom.topAnchor),
            empty.centerXAnchor.constraint(equalTo:scroll.centerXAnchor),
            empty.centerYAnchor.constraint(equalTo:scroll.centerYAnchor),
            bottom.bottomAnchor.constraint(equalTo:footer.topAnchor),
            footer.heightAnchor.constraint(equalToConstant:38),
            footer.bottomAnchor.constraint(equalTo:bottomAnchor),
            progress.widthAnchor.constraint(equalToConstant:126)
        ])
    }

    override func layout() {
        super.layout()
        let position:NSControl.ImagePosition = bounds.width >= 730 ? .imageLeading:.imageOnly
        if upload.imagePosition != position {
            upload.imagePosition = position
            download.imagePosition = position
        }
    }

    func localize() {
        for (button,key) in [(up,"sftpParent"),(refresh,"sftpRefresh"),(upload,"sftpUpload"),
                             (download,"sftpDownload"),(cancel,"cancel")] {
            let label = L(key)
            button.toolTip = label
            button.setAccessibilityLabel(label)
            if button !== up && button !== refresh {button.title = label}
        }
        dates.locale = Locale(identifier:Language.shared.code)
        dates.dateStyle = .medium
        dates.timeStyle = .short
        address.placeholderString = L("folder")
        address.setAccessibilityLabel(L("folder"))
        empty.stringValue = L("sftpEmpty")
        for column in table.tableColumns {column.title = L(column.identifier.rawValue)}
        table.reloadData()
        updateControls()
    }

    func focus() {
        if operation != .closed && address.currentEditor() == nil {window?.makeFirstResponder(table)}
    }

    func finish() {
        operation = .closed
        chooser?.cancel(nil)
        chooser = nil
        spinner.stopAnimation(nil)
        progress.stopAnimation(nil)
    }

    private var selected: [Entry] {
        table.selectedRowIndexes.compactMap { entries.indices.contains($0) ? entries[$0] : nil }
    }

    private func selectionLabel(_ items:[Entry]) -> String {
        if items.count == 1 {return items[0].name}
        return items.isEmpty ? "SFTP" : L("sftpSelected", String(items.count))
    }

    private func updateControls() {
        let idle = operation == .idle
        let transferring = operation == .transferring || operation == .canceling
        let selection = idle ? selected : []
        up.isEnabled = idle && !path.isEmpty && path != "/"
        refresh.isEnabled = idle
        address.isEnabled = idle
        upload.isEnabled = idle && !path.isEmpty
        download.isEnabled = !selection.isEmpty && selection.allSatisfy { $0.file || $0.directory }
        cancel.isEnabled = operation == .transferring
        cancel.isHidden = !transferring
        progress.isHidden = !transferring
        metric.isHidden = !transferring
        empty.isHidden = !entries.isEmpty || path.isEmpty || !idle || message.hasPrefix("error.")
        if operation == .listing {spinner.startAnimation(nil)} else {spinner.stopAnimation(nil)}
        status.textColor = message.hasPrefix("error.") ? .systemOrange:.secondaryLabelColor
        if transferring {status.stringValue = transferName.isEmpty ? L("sftpScanning"):transferName}
        else if !message.isEmpty {status.stringValue = L(message)}
        else {status.stringValue = selectionLabel(selection)}
        status.toolTip = status.stringValue
    }

    private nonisolated static func isComponent(_ name:String) -> Bool {
        !name.isEmpty && name != "." && name != ".." &&
            !name.utf8.contains(47) && !name.utf8.contains(92) && !name.utf8.contains(0)
    }

    private func remote(_ component:String) -> String {
        path.hasSuffix("/") ? path+component : path+"/"+component
    }

    private func list(_ target:String, keeping notice:String = "") {
        guard operation == .idle, !target.isEmpty else {return}
        message = notice
        operation = .listing
        address.stringValue = target
        updateControls()
        request(["action":"list","path":target])
    }

    @objc private func parentFolder() {
        if up.isEnabled {list(remote(".."))}
    }
    @objc private func reloadFolder() {list(path.isEmpty ? ".":path)}
    func control(_ control:NSControl, textView:NSTextView, doCommandBy command:Selector) -> Bool {
        guard control === address, command == #selector(NSResponder.insertNewline(_:)) else {return false}
        goToFolder()
        return true
    }

    func controlTextDidEndEditing(_ notification:Notification) {
        // An unsubmitted path must never look like the current upload destination.
        if operation == .idle {address.stringValue = path}
    }

    @objc private func goToFolder() {
        let value = address.stringValue
        if value.isEmpty {address.stringValue = path; return}
        list(value.hasPrefix("/") || path.isEmpty ? value:remote(value))
        window?.makeFirstResponder(table)
    }
    @objc private func openEntry() {
        guard operation == .idle else {return}
        let items = selected
        if items.count == 1 && items[0].directory {list(remote(items[0].name))}
        else {chooseDownload()}
    }

    override func performKeyEquivalent(with event:NSEvent) -> Bool {
        guard operation == .idle, window?.firstResponder === table else {
            return super.performKeyEquivalent(with:event)
        }
        let flags = event.modifierFlags.intersection([.command,.option,.control,.shift])
        switch (flags,event.keyCode) {
        case (.command,126): parentFolder()
        case (.command,15): reloadFolder()
        case (.command,125), ([],36), ([],76): openEntry()
        default: return super.performKeyEquivalent(with:event)
        }
        return true
    }

    @objc private func chooseUpload() {choose([])}
    @objc private func chooseDownload() {
        if download.isEnabled {choose(selected)}
    }

    // Choosing a folder for a download avoids the system's Replace prompt.
    // The worker also opens the destination exclusively to close any race.
    private func choose(_ downloads:[Entry]) {
        guard operation == .idle, !path.isEmpty, let window else {return}
        let downloading = !downloads.isEmpty
        let panel = NSOpenPanel()
        chooser = panel
        operation = .choosing
        updateControls()
        panel.canChooseFiles = !downloading
        panel.canChooseDirectories = true
        panel.canCreateDirectories = downloading
        panel.allowsMultipleSelection = !downloading
        panel.resolvesAliases = false
        panel.prompt = L(downloading ? "sftpDownload":"sftpUpload")
        panel.message = downloading ? selectionLabel(downloads) : path
        panel.beginSheetModal(for:window) { [weak self,weak panel] result in
            guard let self, self.operation == .choosing, let panel, self.chooser === panel else {return}
            self.chooser = nil
            self.operation = .idle
            guard result == .OK, !panel.urls.isEmpty else {
                self.updateControls()
                return
            }
            self.transfer(downloads, urls:panel.urls)
        }
    }

    // Freeze the selection for this operation. Recursion, file checks and
    // destination conflict detection run on the worker, never the UI thread.
    private func transfer(_ downloads:[Entry], urls:[URL]) {
        guard operation == .idle, !path.isEmpty, !urls.isEmpty, urls.allSatisfy(\.isFileURL) else {return}
        let downloading = !downloads.isEmpty
        var pairs = [[String:String]]()
        if downloading {
            guard urls.count == 1,
                  let flags = try? urls[0].resourceValues(forKeys:[.isDirectoryKey,.isAliasFileKey,.isSymbolicLinkKey]),
                  flags.isDirectory == true, flags.isAliasFile != true, flags.isSymbolicLink != true else {
                fail("error.sftp")
                return
            }
            for entry in downloads {
                guard entry.directory || entry.file else {fail("error.sftpLink");return}
                let local = urls[0].appendingPathComponent(entry.name,isDirectory:false)
                pairs.append(["remote":remote(entry.name),"local":local.path])
            }
        } else {
            for url in urls {
                let name = url.lastPathComponent
                guard Self.isComponent(name) else {fail("error.sftp");return}
                pairs.append(["remote":remote(name),"local":url.path])
            }
        }
        operation = .transferring
        message = ""
        transferName = ""
        started = 0
        lastProgress = 0
        metric.stringValue = ""
        metric.toolTip = nil
        progress.doubleValue = 0
        progress.isIndeterminate = true
        progress.startAnimation(nil)
        updateControls()
        request(["action":downloading ? "download":"upload","items":pairs])
    }

    @objc private func cancelTransfer() {
        guard operation == .transferring else {return}
        operation = .canceling
        updateControls()
        request(["action":"cancel"])
    }

    private func fail(_ key:String) {
        operation = .idle
        message = key
        address.stringValue = path
        progress.stopAnimation(nil)
        updateControls()
    }

    func receive(_ event:[String:Any]) {
        guard operation != .closed else {return}
        switch event["event"] as? String {
        case "list":
            guard operation == .listing else {return}
            guard let directory = event["path"] as? String, !directory.isEmpty,
                  let rows = event["items"] as? [[String:Any]] else {fail("error.sftp");return}
            let previous = path == directory ? selected : []
            path = directory
            address.stringValue = path
            address.toolTip = path
            entries = rows.compactMap(Entry.init)
            sortEntries(keeping:previous)
            if previous.isEmpty && !entries.isEmpty {table.scrollRowToVisible(0)}
            operation = .idle
            updateControls()
        case "scanning":
            guard operation == .transferring else {return}
            transferName = ""
            updateControls()
        case "progress":
            guard operation == .transferring || operation == .canceling,
                  let done = (event["done"] as? NSNumber)?.uint64Value,
                  let total = (event["total"] as? NSNumber)?.uint64Value else {return}
            let now = ProcessInfo.processInfo.systemUptime
            guard done >= total || now-lastProgress >= 0.15 else {return}
            if started == 0 {started = now}
            lastProgress = now
            if let name = event["name"] as? String, !name.isEmpty,
               let index = event["index"] as? Int, let count = event["count"] as? Int {
                transferName = count > 1 ? "\(index)/\(count)   \(name)" : name
                status.stringValue = transferName
                status.toolTip = transferName
            }
            if total > 0 {
                progress.isIndeterminate = false
                progress.doubleValue = min(1,Double(done)/Double(total))
            }
            let elapsed = now-started
            var detail = bytes(done) + " / " + bytes(total)
            if elapsed > 0.4 && done > 0 {
                let rate = UInt64(min(Double(done)/elapsed,Double(Int64.max)))
                detail += "    " + L("filesRate",bytes(rate))
                if total > done && rate > 0 {
                    let left = total-done
                    let seconds = left/rate + (left%rate == 0 ? 0:1)
                    let eta = (seconds >= 3600 ? "\(seconds/3600):":"") +
                        String(format:"%02d:%02d",Int(seconds/60%60),Int(seconds%60))
                    detail += "    " + L("filesETA",eta)
                }
            }
            metric.stringValue = detail
            metric.toolTip = detail
            progress.setAccessibilityValueDescription(detail)
        case "done":
            guard operation == .transferring || operation == .canceling else {return}
            operation = .idle
            progress.stopAnimation(nil)
            list(path,keeping:"sftpDone")
        case "error":
            // A previous top-level item may already be visible on the server.
            let reload = operation == .transferring || operation == .canceling
            fail(event["message"] as? String ?? "error.sftp")
            if reload {list(path,keeping:message)}
        default: return
        }
    }

    private func bytes(_ count:UInt64) -> String {
        ByteCountFormatStyle(style:.file,allowedUnits:.all,spellsOutZero:false,
                             locale:Locale(identifier:Language.shared.code)).format(Int64(clamping:count))
    }

    func numberOfRows(in tableView:NSTableView) -> Int {entries.count}
    func tableViewSelectionDidChange(_ notification:Notification) {
        if operation == .idle {message = "";updateControls()}
    }
    func tableView(_ tableView:NSTableView, sortDescriptorsDidChange oldDescriptors:[NSSortDescriptor]) {
        sortEntries(keeping:selected)
    }

    private func sortEntries(keeping selection:[Entry]) {
        // Preserve exact UTF-8 names even on servers where two normalization
        // forms are different files.
        let names = Set(selection.map { Data($0.name.utf8) })
        let sort = table.sortDescriptors.first
        entries.sort { lhs, rhs in
            if lhs.directory != rhs.directory {return lhs.directory}
            let ascending = sort?.ascending ?? true
            let (a,b) = ascending ? (lhs,rhs):(rhs,lhs)
            switch sort?.key {
            case "sftpSize" where a.size != b.size: return a.size < b.size
            case "sftpModified" where a.modified != b.modified: return a.modified < b.modified
            default: return a.name.localizedStandardCompare(b.name) == .orderedAscending
            }
        }
        table.deselectAll(nil)
        table.reloadData()
        if !names.isEmpty {
            let rows = entries.indices.filter { names.contains(Data(entries[$0].name.utf8)) }
            table.selectRowIndexes(IndexSet(rows),byExtendingSelection:false)
        }
    }

    func tableView(_ tableView:NSTableView, viewFor column:NSTableColumn?, row:Int) -> NSView? {
        guard let key = column?.identifier, entries.indices.contains(row) else {return nil}
        let item = entries[row]
        let cell:NSTableCellView
        if let reusable = tableView.makeView(withIdentifier:key,owner:self) as? NSTableCellView {
            cell = reusable
        } else {
            cell = NSTableCellView()
            cell.identifier = key
            let text = NSTextField(labelWithString:"")
            text.font = .systemFont(ofSize:key.rawValue == "name" ? 13:12)
            text.lineBreakMode = .byTruncatingMiddle
            text.translatesAutoresizingMaskIntoConstraints = false
            text.setContentCompressionResistancePriority(.defaultLow,for:.horizontal)
            cell.addSubview(text)
            cell.textField = text
            let isName = key.rawValue=="name"
            NSLayoutConstraint.activate([
                text.centerYAnchor.constraint(equalTo:cell.centerYAnchor),
                text.leadingAnchor.constraint(equalTo:cell.leadingAnchor,constant:isName ? 28:3),
                text.trailingAnchor.constraint(equalTo:cell.trailingAnchor,constant:-3)
            ])
            if isName {
                let icon = NSImageView()
                icon.imageScaling = .scaleProportionallyUpOrDown
                icon.translatesAutoresizingMaskIntoConstraints = false
                cell.addSubview(icon)
                cell.imageView = icon
                NSLayoutConstraint.activate([
                    icon.centerYAnchor.constraint(equalTo:cell.centerYAnchor),
                    icon.leadingAnchor.constraint(equalTo:cell.leadingAnchor,constant:3),
                    icon.widthAnchor.constraint(equalToConstant:18),
                    icon.heightAnchor.constraint(equalToConstant:18)
                ])
            } else {text.textColor = .secondaryLabelColor}
        }
        switch key.rawValue {
        case "name":
            cell.textField?.stringValue = item.name
            cell.toolTip = item.name
            let icon = item.directory ? "folder.fill":(item.file ? "doc":"link")
            cell.imageView?.image = NSImage(systemSymbolName:icon,accessibilityDescription:nil)
            cell.imageView?.contentTintColor = item.directory ? .systemBlue:.secondaryLabelColor
        case "sftpModified":
            cell.textField?.stringValue = item.modified==0 ? "—" :
                dates.string(from:Date(timeIntervalSince1970:TimeInterval(item.modified)))
        default:
            cell.textField?.stringValue = item.file ? bytes(item.size):"—"
        }
        return cell
    }
}

#if PREVIEW
extension SFTPBrowser {
    var previewNames:[String] { entries.map(\.name) }
    var previewPath:String? {operation == .idle ? path:nil}
    func previewOpen(_ name:String) {
        if let index=entries.firstIndex(where:{$0.name==name && $0.directory}) {
            table.selectRowIndexes(IndexSet(integer:index),byExtendingSelection:false)
            openEntry()
        }
    }
    func previewUpload(_ urls:[URL]) { transfer([],urls:urls) }
    func previewSelect(_ names:[String]) -> Bool {
        let indexes=entries.indices.filter { names.contains(entries[$0].name) }
        table.selectRowIndexes(IndexSet(indexes),byExtendingSelection:false)
        table.sortDescriptors=[NSSortDescriptor(key:"name",ascending:false)]
        return table.allowsMultipleSelection && download.isEnabled && Set(selected.map(\.name)) == Set(names)
    }
    func previewDownload(_ folder:URL) {
        if download.isEnabled { transfer(selected, urls:[folder]) }
    }
}
#endif

extension SFTPBrowser {
    // MCP uses the same authenticated channel, sort order, selection checks
    // and user-driven Mac file picker as the graphical browser.
    func agentList(offset:Int)->[String:Any] {
        let first=min(max(0,offset),entries.count)
        let page=entries.dropFirst(first).prefix(100).map { e -> [String:Any] in
            ["name":e.name,"type":e.directory ? "directory":e.file ? "file":"other","bytes":e.size,"modified":e.modified]
        }
        return ["state":String(describing:operation),"path":path,"entries":page,"offset":first,
                "count":entries.count,"failed":message.hasPrefix("error.")]
    }
    func agentOpen(_ folder:String)->Bool {
        guard operation == .idle,!folder.isEmpty else {return false}
        list(folder.hasPrefix("/") || path.isEmpty ? folder:remote(folder))
        return true
    }
    func agentTransfer(download name:String?)->Bool {
        guard operation == .idle,!path.isEmpty,window?.attachedSheet==nil,window != nil else {return false}
        if let name {
            guard let file=entries.first(where:{$0.name.utf8.elementsEqual(name.utf8)}),file.file || file.directory else {return false}
            choose([file])
        } else {choose([])}
        agentChooser=chooser
        return operation == .choosing
    }
    func endAgentSelection() {
        if let agentChooser,chooser===agentChooser,operation == .choosing {agentChooser.cancel(nil)}
        agentChooser=nil
    }
}
