import SwiftUI
import AppKit

/// File actions share one implementation in the floating and full-size windows.
struct StationBrowser: View {
    @ObservedObject var finder: StationFinder
    var small = false
    private let home = FileManager.default.homeDirectoryForCurrentUser
    private var places: [(String, String, URL)] {
        [("收件夹", "tray", finder.inbox),
         ("桌面", "menubar.dock.rectangle", home.appendingPathComponent("Desktop")),
         ("下载", "arrow.down.circle", home.appendingPathComponent("Downloads")),
         ("文稿", "doc", home.appendingPathComponent("Documents")),
         ("主目录", "house", home)]
    }
    private var path: [URL] {
        var list = [finder.directory]
        while let directory = list.last, directory.path != "/", directory.path != home.path, directory.path != finder.inbox.path {
            let parent = directory.deletingLastPathComponent()
            if parent.path == directory.path { break }
            list.append(parent)
        }
        return list.reversed()
    }
    private func title(_ file: URL) -> String {
        if file.path == finder.inbox.path { return "收件夹" }
        return places.first { $0.2.path == file.path }?.0 ?? file.lastPathComponent
    }
    private func tool(_ name: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).frame(width: 23, height: 23).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel(name).help(name)
    }
    @ViewBuilder private var shortcuts: some View {
        ForEach(places, id: \.2) { label, icon, url in
            Button { finder.go(url) } label: {
                Label(label, systemImage: icon)
                    .foregroundStyle(finder.directory.path == url.path ? Color.accentColor : Color.primary)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 9).padding(.vertical, 7)
                    .background(Color.accentColor.opacity(finder.directory.path == url.path ? 0.14 : 0),
                                in: RoundedRectangle(cornerRadius: 7)).contentShape(Rectangle())
            }.buttonStyle(.plain).help(url.path)
        }
    }
    private var nav: some View {
        HStack(spacing: small ? 4 : 8) {
            tool("后退", "chevron.left", action: finder.back).disabled(!finder.canBack)
            tool("前进", "chevron.right", action: finder.forward).disabled(!finder.canForward)
            tool("上一级", "arrow.up", action: finder.up).disabled(finder.directory.path == "/")
            Menu {
                ForEach(path.reversed(), id: \.self) { url in
                    Button(title(url)) { finder.go(url) }
                }
                Divider()
                ForEach(places, id: \.2) { label, icon, url in
                    Button { finder.go(url) } label: { Label(label, systemImage: icon) }
                }
                Divider()
                Button("打开文件夹…", action: finder.chooseFolder)
            } label: {
                Label(title(finder.directory), systemImage: "folder.fill").lineLimit(1).truncationMode(.middle)
            }.help(finder.directory.path).frame(maxWidth: .infinity)
            tool("打开文件夹…", "folder", action: finder.chooseFolder)
            tool("新建文件夹", "folder.badge.plus") { finder.nameDialog() }
            tool("刷新", "arrow.clockwise") { finder.go(finder.directory) }
            if !small { search.frame(width: 180) }
        }
    }
    private var search: some View {
        HStack(spacing: 5) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("搜索当前文件夹", text: $finder.search).textFieldStyle(.plain)
            if !finder.search.isEmpty {
                Button { finder.search = "" } label: { Image(systemName: "xmark.circle.fill") }.buttonStyle(.plain)
            }
        }.padding(.horizontal, 8).frame(height: 25).background(.quaternary, in: RoundedRectangle(cornerRadius: 7))
    }
    private var sorting: some View {
        Menu {
            Picker("排序", selection: $finder.sort) {
                ForEach(StationFinder.Sort.allCases, id: \.self) { order in Text(order.rawValue).tag(order) }
            }.pickerStyle(.inline)
            Toggle("反向排列", isOn: $finder.reversed)
            Toggle("显示隐藏文件", isOn: $finder.hidden)
        } label: {
            Label(finder.sort.rawValue, systemImage: "arrow.up.arrow.down")
        }.fixedSize()
    }
    private var receive: some View {
        Button { finder.receive(.general, isDrop: false) } label: {
            Label("粘贴", systemImage: "doc.on.clipboard")
        }.help("将复制的文件或图片保存到当前文件夹  ⌘V")
    }
    private var actions: some View {
        let picked = finder.picked
        return HStack(spacing: small ? 6 : 10) {
            Button { finder.add(picked) } label: { Label("加入暂存", systemImage: "tray.and.arrow.down") }
                .disabled(picked.isEmpty)
            tool("复制文件  ⌘C", "doc.on.doc") { finder.copy(picked) }.disabled(picked.isEmpty)
            Button { finder.move(picked) } label: { Label("移动", systemImage: "folder") }
                .disabled(picked.isEmpty).help("选择目标文件夹，移动所选原件")
            tool("原件移入废纸篓  ⌘⌫", "trash") { finder.trash(picked) }.disabled(picked.isEmpty)
            Spacer(minLength: 0)
            if !small {
                Text(picked.isEmpty ? "\(finder.visible.count) 项" : "选中 \(picked.count) 项")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Menu {
                Button("打开") { if let row = picked.first { finder.open(row) } }.disabled(picked.count != 1)
                Button("快速查看") { if let row = picked.first { finder.preview(row) } }.disabled(picked.count != 1)
                Button("重命名…") { finder.nameDialog(picked.first) }.disabled(picked.count != 1)
                Button("复制路径") { finder.copy(picked, paths: true) }.disabled(picked.isEmpty)
                Button("在访达中显示") { NSWorkspace.shared.activateFileViewerSelecting(picked.map(\.url)) }
                    .disabled(picked.isEmpty)
                Divider()
                Button("全选") { finder.selection = Set(finder.visible.map(\.id)) }
                Button("打开文件夹…", action: finder.chooseFolder)
            } label: { Image(systemName: "ellipsis.circle") }.fixedSize().help("更多文件操作")
        }
    }
    var body: some View {
        HStack(spacing: 12) {
            if !small {
                VStack(alignment: .leading, spacing: 4) {
                    Text("常用位置").font(.caption.weight(.medium)).foregroundStyle(.secondary)
                        .padding(.leading, 9).padding(.bottom, 3)
                    shortcuts
                    Divider().padding(.vertical, 5)
                    Button { finder.chooseFolder() } label: { Label("打开其他…", systemImage: "folder") }
                        .buttonStyle(.plain).padding(.leading, 9)
                    Spacer()
                }.padding(8).frame(width: 125).background(.quaternary.opacity(0.55), in: RoundedRectangle(cornerRadius: 11))
            }
            VStack(spacing: small ? 7 : 10) {
                nav
                HStack(spacing: 7) {
                    if small { search }
                    else {
                        HStack(spacing: 6) {
                            ForEach(path.suffix(4), id: \.self) { url in
                                if url != path.suffix(4).first { Image(systemName: "chevron.right").font(.caption2) }
                                Button(title(url)) { finder.go(url) }.buttonStyle(.plain)
                                    .lineLimit(1).truncationMode(.middle).help(url.path)
                            }
                        }.font(.callout).foregroundStyle(.secondary)
                        Spacer(minLength: 0)
                    }
                    sorting
                    receive.fixedSize()
                }.controlSize(.small)
                if finder.deniedWeChatFile != nil {
                    StationCacheBar(recovery: finder.cacheRecovery)
                } else if finder.inInbox {
                    StationInboxStrip(finder: finder)
                }
                ZStack {
                    StationDirectoryTable(finder: finder, small: small)
                    if finder.rows.isEmpty || (!finder.search.isEmpty && finder.visible.isEmpty) {
                        VStack(spacing: 8) {
                            if finder.loading { ProgressView().controlSize(.small) }
                            else {
                                Image(systemName: finder.search.isEmpty ? "folder" : "magnifyingglass")
                                    .font(.system(size: 31)).foregroundStyle(Color.accentColor)
                                Text(finder.search.isEmpty ? "把文件拖到这里" : "没有匹配的文件").font(.headline)
                                if finder.search.isEmpty {
                                    Text("拖入会复制到当前文件夹，原件保留。").font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }.allowsHitTesting(false)
                    }
                }.clipShape(RoundedRectangle(cornerRadius: 9))
                    .overlay { RoundedRectangle(cornerRadius: 9).strokeBorder(.secondary.opacity(0.18)).allowsHitTesting(false) }
                actions
                Text(finder.status.isEmpty ? "文件就绪后可直接拖出，也可以加入暂存。" : finder.status)
                    .lineLimit(2).font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
                    .help(finder.status)
            }
        }.onAppear { finder.resume() }.onDisappear { finder.stop() }
    }
}

/// NSTableView supplies Finder-style marquee/Shift/Command selection, native
/// scrolling, type selection, file pasteboard writers and keyboard focus.
struct StationDirectoryTable: NSViewRepresentable {
    @ObservedObject var finder: StationFinder
    let small: Bool
    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        let table = Table(frame: scroll.bounds)
        table.controller = finder
        table.rowHeight = small ? 32 : 34
        table.style = .fullWidth
        table.intercellSpacing = NSSize(width: 8, height: 1)
        table.allowsMultipleSelection = true
        table.allowsEmptySelection = true
        table.usesAlternatingRowBackgroundColors = true
        table.columnAutoresizingStyle = .firstColumnOnlyAutoresizingStyle
        let columns = small ? [("名称", 250), ("大小", 81)] : [("名称", 280), ("修改日期", 135), ("种类", 72), ("大小", 85)]
        for (index, pair) in columns.enumerated() {
            let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(pair.0))
            column.title = pair.0
            column.minWidth = index == 0 ? 95 : 52
            column.width = CGFloat(pair.1)
            if index > 0 { column.resizingMask = [.userResizingMask] }
            table.addTableColumn(column)
        }
        table.dataSource = table
        table.delegate = table
        table.target = table
        table.doubleAction = #selector(Table.openDouble)
        table.setDraggingSourceOperationMask([.copy, .delete], forLocal: false)
        table.setDraggingSourceOperationMask([.copy, .move, .delete], forLocal: true)
        table.registerForDraggedTypes(Station.dropTypes)
        scroll.documentView = table
        return scroll
    }
    func updateNSView(_ view: NSScrollView, context: Context) {
        guard let table = view.documentView as? Table else { return }
        table.apply(finder.visible, selection: finder.selection)
    }
    final class Table: NSTableView, NSTableViewDataSource, NSTableViewDelegate, StationOutbound {
        weak var controller: StationFinder?
        private var rows = [StationItem]()
        private var dragged = [StationItem]()
        private var applying = false
        private var selected: [StationItem] { selectedRowIndexes.compactMap { rows.indices.contains($0) ? rows[$0] : nil } }
        private static let date: DateFormatter = {
            let f = DateFormatter()
            f.dateFormat = "yyyy/MM/dd HH:mm"
            return f
        }()
        override var mouseDownCanMoveWindow: Bool { false }
        override var needsPanelToBecomeKey: Bool { true }

        override func mouseDown(with event: NSEvent) {
            // The floating NSPanel does not activate the app. Give the table
            // focus before it begins tracking an already-selected filename.
            if window?.firstResponder !== self { window?.makeFirstResponder(self) }
            super.mouseDown(with: event)
        }

        // Authorize the entire selected batch before creating any pasteboard
        // writers. An unreadable row must not turn a drag into a partial move.
        override func canDragRows(with indexes: IndexSet, at point: NSPoint) -> Bool {
            !indexes.isEmpty && indexes.allSatisfy { index in
                rows.indices.contains(index) && FileManager.default.isReadableFile(atPath: rows[index].url.path)
            }
        }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        func apply(_ current: [StationItem], selection: Set<UUID>) {
            applying = true
            defer { applying = false }
            if rows != current {
                rows = current
                reloadData()
            }
            let indexes = IndexSet(rows.indices.filter { selection.contains(rows[$0].id) })
            if indexes != selectedRowIndexes { selectRowIndexes(indexes, byExtendingSelection: false) }
        }
        func numberOfRows(in tableView: NSTableView) -> Int { rows.count }
        func tableViewSelectionDidChange(_ note: Notification) {
            if !applying { controller?.selection = Set(selected.map(\.id)) }
        }
        func tableView(_ tableView: NSTableView, typeSelectStringFor tableColumn: NSTableColumn?, row: Int) -> String? {
            rows[row].shown
        }
        func tableView(_ tableView: NSTableView, didClick column: NSTableColumn) {
            guard let sort = StationFinder.Sort(rawValue: column.title), let controller else { return }
            if controller.sort == sort { controller.reversed.toggle() }
            else { controller.sort = sort; controller.reversed = false }
        }
        func tableView(_ tableView: NSTableView, viewFor column: NSTableColumn?, row: Int) -> NSView? {
            guard let column else { return nil }
            let item = rows[row]
            let cell = (makeView(withIdentifier: column.identifier, owner: self) as? NSTableCellView) ?? NSTableCellView()
            let name = column.title == "名称"
            if cell.textField == nil {
                cell.identifier = column.identifier
                let field = NSTextField(labelWithString: "")
                field.lineBreakMode = .byTruncatingMiddle
                field.maximumNumberOfLines = 1
                field.translatesAutoresizingMaskIntoConstraints = false
                field.font = NSFont.systemFont(ofSize: name ? 13 : 12)
                field.textColor = name ? .labelColor : .secondaryLabelColor
                cell.addSubview(field)
                cell.textField = field
                NSLayoutConstraint.activate([
                    field.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: name ? 32 : 0),
                    field.trailingAnchor.constraint(equalTo: cell.trailingAnchor),
                    field.centerYAnchor.constraint(equalTo: cell.centerYAnchor)
                ])
                if name {
                    let image = NSImageView()
                    cell.addSubview(image)
                    cell.imageView = image
                    image.translatesAutoresizingMaskIntoConstraints = false
                    NSLayoutConstraint.activate([
                        image.widthAnchor.constraint(equalToConstant: 24), image.heightAnchor.constraint(equalToConstant: 24),
                        image.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 3),
                        image.centerYAnchor.constraint(equalTo: cell.centerYAnchor)
                    ])
                }
            }
            switch column.title {
            case "名称":
                cell.textField?.stringValue = item.shown
                cell.imageView?.image = NSWorkspace.shared.icon(forFile: item.url.path)
                cell.toolTip = item.url.path
            case "修改日期": cell.textField?.stringValue = item.modified.map(Self.date.string(from:)) ?? "—"
            case "种类": cell.textField?.stringValue = item.suffix
            default: cell.textField?.stringValue = item.directory ? "—" : item.sizeText
            }
            return cell
        }
        @objc func openDouble() {
            guard rows.indices.contains(clickedRow) else { return }
            controller?.open(rows[clickedRow])
        }
        override func menu(for event: NSEvent) -> NSMenu? {
            guard let controller else { return nil }
            let index = row(at: convert(event.locationInWindow, from: nil))
            if index < 0 { deselectAll(nil) }
            else if !selectedRowIndexes.contains(index) { selectRowIndexes([index], byExtendingSelection: false) }
            let menu = NSMenu()
            let entries = selected
            func action(_ title: String, _ block: @escaping () -> Void) {
                let item = Action(title: title, action: #selector(Action.fire), keyEquivalent: "")
                item.block = block
                item.target = item
                menu.addItem(item)
            }
            if let entry = entries.first {
                if entries.count == 1 {
                    action("打开") { controller.open(entry) }
                    action("快速查看") { controller.preview(entry) }
                    action("重命名…") { controller.nameDialog(entry) }
                }
                action("加入暂存") { controller.add(entries) }
                action("复制") { controller.copy(entries) }
                action("复制路径") { controller.copy(entries, paths: true) }
                action("移动到…") { controller.move(entries) }
                action("在访达中显示") { NSWorkspace.shared.activateFileViewerSelecting(entries.map(\.url)) }
                menu.addItem(.separator())
                action("移入废纸篓…") { controller.trash(entries) }
                menu.addItem(.separator())
            }
            action("新建文件夹…") { controller.nameDialog() }
            action("粘贴到当前文件夹") { controller.receive(.general, isDrop: false) }
            return menu
        }
        private final class Action: NSMenuItem {
            var block: (() -> Void)?
            @objc func fire() { block?() }
        }
        override func performKeyEquivalent(with event: NSEvent) -> Bool {
            if window?.firstResponder === self && shortcut(event) { return true }
            return super.performKeyEquivalent(with: event)
        }
        override func keyDown(with event: NSEvent) {
            if !shortcut(event) { super.keyDown(with: event) }
        }
        private func shortcut(_ event: NSEvent) -> Bool {
            guard let controller, window?.attachedSheet == nil else { return false }
            let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
            let key = event.charactersIgnoringModifiers?.lowercased()
            if flags == [.command, .shift], key == "n" { if !event.isARepeat { controller.nameDialog() }; return true }
            if flags == .command {
                if key == "a" { selectAll(nil); return true }
                if key == "c" { if !selected.isEmpty { controller.copy(selected) }; return true }
                if key == "v" { if !event.isARepeat { controller.receive(.general, isDrop: false) }; return true }
                if key == "[" { controller.back(); return true }
                if key == "]" { controller.forward(); return true }
                if event.keyCode == 126 { controller.up(); return true }
                if [51,117].contains(event.keyCode) {
                    if !event.isARepeat, !selected.isEmpty { controller.trash(selected) }
                    return true
                }
                if (key == "o" || event.keyCode == 125), selected.count == 1 { controller.open(selected[0]); return true }
            }
            if flags.isEmpty, selected.count == 1 {
                if event.keyCode == 49 { controller.preview(selected[0]); return true }
                if event.keyCode == 36 { if !event.isARepeat { controller.nameDialog(selected[0]) }; return true }
            }
            return false
        }
        func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> NSPasteboardWriting? {
            let item = rows[row]
            return FileManager.default.isReadableFile(atPath: item.url.path) ? item.url as NSURL : nil
        }
        func tableView(_ tableView: NSTableView, draggingSession session: NSDraggingSession,
                       willBeginAt screenPoint: NSPoint, forRowIndexes indexes: IndexSet) {
            dragged = indexes.compactMap { rows.indices.contains($0) ? rows[$0] : nil }
        }
        func tableView(_ tableView: NSTableView, draggingSession session: NSDraggingSession,
                       endedAt screenPoint: NSPoint, operation: NSDragOperation) {
            let files = dragged
            dragged = []
            if operation == .delete {
                DispatchQueue.main.async { [weak controller] in controller?.trash(files) }
            }
        }
        func tableView(_ tableView: NSTableView, validateDrop info: NSDraggingInfo, proposedRow row: Int,
                       proposedDropOperation operation: NSTableView.DropOperation) -> NSDragOperation {
            let local = (info.draggingSource as? Table) === self
            let mask = info.draggingSourceOperationMask
            let folder = operation == .on && rows.indices.contains(row) && rows[row].directory
                && (try? rows[row].url.resourceValues(forKeys: [.isPackageKey]).isPackage) == false
            if local {
                guard folder, !dragged.isEmpty, !dragged.contains(rows[row]) else { return [] }
                if mask.contains(.move) { return .move }
                return mask.contains(.copy) ? .copy : []
            }
            if !folder { tableView.setDropRow(-1, dropOperation: .on) }
            if mask.contains(.copy) { return .copy }
            if mask.contains(.generic) { return .generic }
            return mask.contains(.link) ? .link : []
        }
        func tableView(_ tableView: NSTableView, acceptDrop info: NSDraggingInfo, row: Int,
                       dropOperation: NSTableView.DropOperation) -> Bool {
            guard let controller else { return false }
            let child = dropOperation == .on && rows.indices.contains(row) && rows[row].directory ? rows[row] : nil
            if (info.draggingSource as? Table) === self {
                guard let child, !dragged.contains(child), let destination = controller.child(child) else { return false }
                if info.draggingSourceOperationMask.contains(.move) {
                    return controller.relocate(dragged, to: destination.folder)
                }
            }
            return controller.receive(info.draggingPasteboard, isDrop: true, into: child, sender: info)
        }
    }
}
