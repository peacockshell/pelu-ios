import SwiftUI
import UniformTypeIdentifiers

struct FileIcon: View {
    let url: URL
    let isDir: Bool
    var size: CGFloat = 17

    var body: some View {
        if isDir {
            Image(systemName: "folder.fill")
                .font(.system(size: size * 0.85))
                .foregroundStyle(Color(uiColor: UIColor(hex: 0x7FA7D6)))
                .frame(width: size + 4)
        } else {
            let b = fileBadge(url)
            Image(systemName: b.0)
                .font(.system(size: size * 0.8, weight: .medium))
                .foregroundStyle(Color(uiColor: b.1))
                .frame(width: size + 4)
        }
    }
}

// MARK: - Sidebar

struct FileRow: View {
    @ObservedObject var store: Store
    let node: FileNode

    var body: some View {
        let on = !node.isDir && store.active == node.url
        Group {
            if node.isDir {
                Label { Text(node.name) } icon: { FileIcon(url: node.url, isDir: true) }
            } else {
                Button {
                    store.open(node.url)
                } label: {
                    Label { Text(node.name).lineLimit(1) } icon: { FileIcon(url: node.url, isDir: false) }
                        .foregroundStyle(on ? Color.pAccent : Color.primary)
                        .fontWeight(on ? .semibold : .regular)
                }
            }
        }
        .contextMenu { FileMenu(store: store, url: node.url, isDir: node.isDir) }
    }
}

struct FileMenu: View {
    @ObservedObject var store: Store
    let url: URL
    let isDir: Bool

    var body: some View {
        if isDir {
            Button { store.newNote(in: url) } label: { Label("New Note Here", systemImage: "square.and.pencil") }
            Button { store.newFolderName = ""; store.newFolderParent = url } label: { Label("New Folder Here", systemImage: "folder.badge.plus") }
        } else {
            if let a = store.active, a != url {
                Button { store.compare(a, url) } label: { Label("Compare with Current", systemImage: "arrow.left.arrow.right") }
            }
            Button { store.duplicate(url) } label: { Label("Duplicate", systemImage: "plus.square.on.square") }
            ShareLink(item: url) { Label("Share", systemImage: "square.and.arrow.up") }
        }
        Button { store.startRename(url) } label: { Label("Rename", systemImage: "pencil") }
        Divider()
        Button(role: .destructive) { store.deleting = url } label: { Label("Delete", systemImage: "trash") }
    }
}

struct SidebarView: View {
    @ObservedObject var store: Store

    var body: some View {
        List {
            if store.searching {
                Section("Results") {
                    if store.hits.isEmpty {
                        Text("No matches").foregroundStyle(.secondary)
                    }
                    ForEach(store.hits) { h in
                        FileRow(store: store, node: FileNode(url: h.url, isDir: false, children: nil))
                        ForEach(h.lines) { l in
                            Button {
                                store.openAt(h.url, l.range)
                            } label: {
                                HStack(alignment: .firstTextBaseline, spacing: 8) {
                                    Text("\(l.line)")
                                        .font(.system(size: 11, design: .monospaced))
                                        .foregroundStyle(.tertiary)
                                        .frame(width: 30, alignment: .trailing)
                                    Text(l.text)
                                        .font(.system(size: 13))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                            }
                        }
                    }
                }
            } else {
                ForEach(store.roots, id: \.self) { root in
                    Section {
                        let nodes = store.tree[root] ?? []
                        if nodes.isEmpty {
                            Button { store.newNote(in: root) } label: { Label("New Note", systemImage: "plus") }
                                .foregroundStyle(.secondary)
                        }
                        OutlineGroup(nodes, children: \.children) { n in
                            FileRow(store: store, node: n)
                        }
                    } header: {
                        HStack {
                            Text(store.rootName(root))
                            Spacer()
                            Menu {
                                Button { store.newNote(in: root) } label: { Label("New Note", systemImage: "square.and.pencil") }
                                Button { store.newFolderName = ""; store.newFolderParent = root } label: { Label("New Folder", systemImage: "folder.badge.plus") }
                                if root != store.localFolder {
                                    Divider()
                                    Button(role: .destructive) { store.removeRoot(root) } label: { Label("Remove from Pelû", systemImage: "minus.circle") }
                                }
                            } label: {
                                Image(systemName: "ellipsis.circle")
                            }
                        }
                    }
                }
            }
        }
        .listStyle(.sidebar)
        .scrollContentBackground(.hidden)
        .background(Color.pSide)
        .searchable(text: $store.search, prompt: "Search files and text")
        .refreshable { store.refreshFromDisk() }
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                HStack(spacing: 6) {
                    Image("Mark").resizable().renderingMode(.template).scaledToFit().frame(height: 24)
                    Text("Pelû").font(.system(size: 22, weight: .semibold, design: .serif))
                }
            }
            ToolbarItemGroup(placement: .topBarTrailing) {
                Menu {
                    Button { store.newNote() } label: { Label("New Note", systemImage: "square.and.pencil") }
                    Button { store.showFolderPicker = true } label: { Label("Add Folder…", systemImage: "folder.badge.plus") }
                } label: {
                    Image(systemName: "plus")
                }
                Button { store.showSettings = true } label: { Image(systemName: "gearshape") }
            }
        }
    }
}

// MARK: - Tabs, find bar, status

struct TabStrip: View {
    @ObservedObject var store: Store

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    ForEach(store.tabs, id: \.self) { url in
                        let on = store.active == url
                        HStack(spacing: 4) {
                            Button {
                                store.close(url)
                            } label: {
                                Image(systemName: "xmark").font(.system(size: 10, weight: .bold)).frame(width: 24, height: 30)
                            }
                            .foregroundStyle(.secondary)
                            FileIcon(url: url, isDir: false, size: 14)
                            Text(url.deletingPathExtension().lastPathComponent).lineLimit(1).frame(maxWidth: 140)
                        }
                        .font(.system(size: 13.5, weight: on ? .medium : .regular))
                        .foregroundStyle(on ? Color.primary : Color.secondary)
                        .padding(.trailing, 10)
                        .padding(.leading, 2)
                        .background(RoundedRectangle(cornerRadius: 8).fill(on ? Color.pTabOn : Color.clear))
                        .shadow(color: .black.opacity(on ? 0.06 : 0), radius: 2, y: 1)
                        .contentShape(Rectangle())
                        .onTapGesture { store.open(url) }
                        .contextMenu { FileMenu(store: store, url: url, isDir: false) }
                        .id(url)
                    }
                    Button { store.newNote() } label: {
                        Image(systemName: "plus").frame(width: 32, height: 30)
                    }
                    .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
            }
            .onChange(of: store.active) { _, a in
                if let a { withAnimation { proxy.scrollTo(a, anchor: .center) } }
            }
        }
        .background(Color.pSide)
    }
}

struct FindBar: View {
    @ObservedObject var store: Store

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 8) {
                TextField("Find", text: $store.findText)
                    .textFieldStyle(.roundedBorder)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .submitLabel(.search)
                    .onSubmit { store.findStep(1) }
                Text(store.findRanges.isEmpty ? (store.findText.isEmpty ? "" : "0") : "\(store.findIndex + 1)/\(store.findRanges.count)")
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .frame(minWidth: 44)
                Button { store.findStep(-1) } label: { Image(systemName: "chevron.up") }
                Button { store.findStep(1) } label: { Image(systemName: "chevron.down") }
                Button { store.closeFind() } label: { Image(systemName: "xmark.circle.fill") }.foregroundStyle(.secondary)
            }
            HStack(spacing: 8) {
                TextField("Replace", text: $store.replaceText)
                    .textFieldStyle(.roundedBorder)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                Toggle("Aa", isOn: $store.findCase).toggleStyle(.button).onChange(of: store.findCase) { store.refreshFind(jump: false) }
                Toggle(".*", isOn: $store.findRegex).toggleStyle(.button).onChange(of: store.findRegex) { store.refreshFind(jump: false) }
                Button("Replace") { store.replaceOne() }
                Button("All") { store.replaceAll() }
            }
            .font(.system(size: 14))
        }
        .padding(10)
        .background(Color.pSide)
        .tint(.pAccent)
    }
}

struct StatusBar: View {
    @ObservedObject var store: Store

    var body: some View {
        HStack(spacing: 14) {
            Text("Ln \(store.status.line), Col \(store.status.col)")
            if store.status.sel > 0 { Text("\(store.status.sel) sel") }
            Spacer()
            Circle().fill(Color.green.opacity(store.saved ? 0.7 : 0.2)).frame(width: 6, height: 6)
            Menu {
                ForEach(Lang.allCases, id: \.self) { l in
                    Button(l.rawValue) { store.setLanguage(l) }
                }
            } label: {
                Text(store.language.rawValue)
            }
        }
        .font(.system(size: 11.5))
        .foregroundStyle(.secondary)
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .background(Color.pSide)
    }
}

struct EmptyState: View {
    @ObservedObject var store: Store

    var body: some View {
        VStack(spacing: 14) {
            Image("Mark").resizable().renderingMode(.template).scaledToFit().frame(height: 70).foregroundStyle(.tertiary)
            Text("No file open").foregroundStyle(.secondary)
            Button { store.newNote() } label: { Label("New Note", systemImage: "square.and.pencil") }
                .buttonStyle(.borderedProminent)
                .tint(.pAccent)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.pPaper)
    }
}

struct DetailView: View {
    @ObservedObject var store: Store

    var body: some View {
        VStack(spacing: 0) {
            if !store.tabs.isEmpty { TabStrip(store: store) }
            if store.findOpen { FindBar(store: store) }
            Divider()
            if store.active != nil {
                EditorView(store: store)
            } else {
                EmptyState(store: store)
            }
            Divider()
            if store.active != nil { StatusBar(store: store) }
        }
        .background(Color.pPaper)
        .navigationTitle(store.active?.lastPathComponent ?? "")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let a = store.active {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button { store.findOpen ? store.closeFind() : store.openFind() } label: { Image(systemName: "magnifyingglass") }
                    Menu {
                        Section("Text") {
                            Button("Sort A → Z") { store.textTool("sort") }
                            Button("Sort Z → A") { store.textTool("sortDesc") }
                            Button("Remove Duplicate Lines") { store.textTool("unique") }
                            Button("Remove Empty Lines") { store.textTool("empty") }
                            Button("Trim Spaces") { store.textTool("trim") }
                            Button("UPPERCASE") { store.textTool("upper") }
                            Button("lowercase") { store.textTool("lower") }
                            Button("Toggle # Comment") { store.textTool("comment") }
                        }
                        Section {
                            Button { store.copyAll() } label: { Label("Copy Entire File", systemImage: "doc.on.doc") }
                            Menu {
                                ForEach(store.tabs.filter { $0 != a }, id: \.self) { u in
                                    Button(u.lastPathComponent) { store.compare(a, u) }
                                }
                            } label: { Label("Compare with Tab", systemImage: "arrow.left.arrow.right") }
                            Button { store.startRename(a) } label: { Label("Rename", systemImage: "pencil") }
                            Button { store.duplicate(a) } label: { Label("Duplicate", systemImage: "plus.square.on.square") }
                            ShareLink(item: a) { Label("Share", systemImage: "square.and.arrow.up") }
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                }
            }
        }
    }
}

// MARK: - Settings

struct SettingsView: View {
    @ObservedObject var store: Store
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section("Appearance") {
                    Picker("Theme", selection: $store.appearance) {
                        Text("System").tag(0)
                        Text("Sand (light)").tag(1)
                        Text("Night (dark)").tag(2)
                    }
                    Stepper("Font size: \(Int(store.fontSize)) pt", value: $store.fontSize, in: 10...24)
                    Toggle("Line numbers", isOn: $store.lineNumbers)
                }
                Section("Editing") {
                    Picker("Indentation", selection: $store.indentUnit) {
                        Text("2 spaces").tag("  ")
                        Text("4 spaces").tag("    ")
                        Text("Tabs").tag("\t")
                    }
                }
                Section {
                    ForEach(store.roots, id: \.self) { r in
                        Label(store.rootName(r), systemImage: r == store.localFolder ? "iphone" : "folder")
                    }
                    .onDelete { idx in idx.map { store.roots[$0] }.forEach { store.removeRoot($0) } }
                    Button { store.showSettings = false; store.showFolderPicker = true } label: { Label("Add Folder…", systemImage: "folder.badge.plus") }
                } header: {
                    Text("Folders")
                } footer: {
                    Text("Add your iCloud Drive folder (for example “Pelu Notes”) to see the same files as on your Mac.")
                }
                Section {
                    LabeledContent("Version", value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .tint(.pAccent)
    }
}

// MARK: - Root

struct ContentView: View {
    @ObservedObject var store: Store
    @Environment(\.scenePhase) private var phase

    var body: some View {
        NavigationSplitView(preferredCompactColumn: $store.compactColumn) {
            SidebarView(store: store)
        } detail: {
            DetailView(store: store)
        }
        .tint(.pAccent)
        .preferredColorScheme(store.appearance == 1 ? .light : store.appearance == 2 ? .dark : nil)
        .overlay(alignment: .bottom) {
            if let m = store.message {
                Text(m)
                    .font(.system(size: 14, weight: .medium))
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(.thinMaterial, in: Capsule())
                    .padding(.bottom, 60)
                    .transition(.opacity)
            }
        }
        .fileImporter(isPresented: $store.showFolderPicker, allowedContentTypes: [.folder]) { result in
            if case .success(let url) = result { store.addFolder(url) }
        }
        .sheet(isPresented: $store.showSettings) { SettingsView(store: store) }
        .sheet(item: $store.diff) { m in DiffView(model: m) }
        .alert("Rename", isPresented: Binding(get: { store.renaming != nil }, set: { if !$0 { store.renaming = nil } })) {
            TextField("Name", text: $store.renameText)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
            Button("Rename") { store.commitRename() }
            Button("Cancel", role: .cancel) { store.renaming = nil }
        }
        .alert("New Folder", isPresented: Binding(get: { store.newFolderParent != nil }, set: { if !$0 { store.newFolderParent = nil } })) {
            TextField("Name", text: $store.newFolderName)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
            Button("Create") { store.createFolder() }
            Button("Cancel", role: .cancel) { store.newFolderParent = nil }
        }
        .confirmationDialog("Delete \(store.deleting?.lastPathComponent ?? "")?",
                            isPresented: Binding(get: { store.deleting != nil }, set: { if !$0 { store.deleting = nil } }),
                            titleVisibility: .visible) {
            Button("Delete", role: .destructive) { if let d = store.deleting { store.delete(d) } }
        } message: {
            Text("This can't be undone.")
        }
        .onChange(of: phase) { _, p in
            if p == .active { store.refreshFromDisk() }
            if p != .active { store.savePosition(); store.flush(); store.persist() }
        }
    }
}
