import SwiftUI
import UIKit

struct LineHit: Identifiable, Hashable {
    let id = UUID()
    let line: Int
    let text: String
    let range: NSRange
}

struct FileHit: Identifiable {
    let url: URL
    let lines: [LineHit]
    var id: URL { url }
}

struct EditorStatus {
    var line = 1
    var col = 1
    var sel = 0
}

@MainActor
final class Store: ObservableObject {
    // Folders and files
    @Published var roots: [URL] = []
    @Published var tree: [URL: [FileNode]] = [:]
    @Published var tabs: [URL] = []
    @Published var active: URL?
    @Published var compactColumn: NavigationSplitViewColumn = .sidebar

    // Editor
    @Published var editorToken = 0
    @Published var highlightToken = 0
    @Published var saved = true
    @Published var status = EditorStatus()
    @Published var message: String?

    // Sidebar search
    @Published var search = "" { didSet { scheduleSearch() } }
    @Published var hits: [FileHit] = []

    // Find & replace in the open file
    @Published var findOpen = false
    @Published var findText = "" { didSet { refreshFind(jump: true) } }
    @Published var replaceText = ""
    @Published var findCase = false
    @Published var findRegex = false
    @Published var findRanges: [NSRange] = []
    @Published var findIndex = 0

    // Sheets
    @Published var renaming: URL?
    @Published var renameText = ""
    @Published var deleting: URL?
    @Published var diff: DiffModel?
    @Published var showSettings = false
    @Published var showFolderPicker = false
    @Published var newFolderParent: URL?
    @Published var newFolderName = ""

    // Settings
    @Published var fontSize: Double = UserDefaults.standard.object(forKey: "fontSize") as? Double ?? 14 {
        didSet { UserDefaults.standard.set(fontSize, forKey: "fontSize"); highlightToken += 1 }
    }
    @Published var lineNumbers: Bool = UserDefaults.standard.object(forKey: "lineNumbers") as? Bool ?? true {
        didSet { UserDefaults.standard.set(lineNumbers, forKey: "lineNumbers"); highlightToken += 1 }
    }
    @Published var indentUnit: String = UserDefaults.standard.string(forKey: "indentUnit") ?? "    " {
        didSet { UserDefaults.standard.set(indentUnit, forKey: "indentUnit") }
    }
    @Published var appearance: Int = UserDefaults.standard.integer(forKey: "appearance") {
        didSet { UserDefaults.standard.set(appearance, forKey: "appearance") }
    }
    @Published var langOverride: [String: String] = UserDefaults.standard.dictionary(forKey: "langOverride") as? [String: String] ?? [:]

    weak var textView: UITextView?
    var currentText = ""
    private var encodings: [URL: String.Encoding] = [:]
    private var positions: [String: Int] = UserDefaults.standard.dictionary(forKey: "positions") as? [String: Int] ?? [:]
    private var pending: String?
    private var work: DispatchWorkItem?
    private var searchWork: DispatchWorkItem?

    let localFolder: URL = {
        let d = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return d
    }()

    init() {
        restoreRoots()
        reload()
        let ud = UserDefaults.standard
        let saved = (ud.stringArray(forKey: "tabs") ?? []).map { URL(fileURLWithPath: $0) }
        tabs = saved.filter { FileManager.default.fileExists(atPath: $0.path) }
        if let a = ud.string(forKey: "active").map({ URL(fileURLWithPath: $0) }), tabs.contains(a), let t = loadText(a) {
            active = a
            currentText = t
            compactColumn = .detail
        }
    }

    // MARK: Folders

    private func restoreRoots() {
        var urls: [URL] = [localFolder]
        for data in UserDefaults.standard.array(forKey: "bookmarks") as? [Data] ?? [] {
            var stale = false
            if let u = try? URL(resolvingBookmarkData: data, bookmarkDataIsStale: &stale) {
                _ = u.startAccessingSecurityScopedResource()
                urls.append(u)
            }
        }
        roots = urls
    }

    func addFolder(_ url: URL) {
        guard url.startAccessingSecurityScopedResource() else { show("No access to this folder"); return }
        guard let data = try? url.bookmarkData() else { show("Could not remember this folder"); return }
        var list = UserDefaults.standard.array(forKey: "bookmarks") as? [Data] ?? []
        list.append(data)
        UserDefaults.standard.set(list, forKey: "bookmarks")
        if !roots.contains(url) { roots.append(url) }
        reload()
    }

    func removeRoot(_ url: URL) {
        guard url != localFolder, let i = roots.firstIndex(of: url) else { return }
        var list = UserDefaults.standard.array(forKey: "bookmarks") as? [Data] ?? []
        if i - 1 < list.count { list.remove(at: i - 1) }
        UserDefaults.standard.set(list, forKey: "bookmarks")
        roots.remove(at: i)
        url.stopAccessingSecurityScopedResource()
        tabs.removeAll { $0.path.hasPrefix(url.path) }
        if let a = active, a.path.hasPrefix(url.path) { active = tabs.first; reloadActive() }
        persist()
    }

    func rootName(_ url: URL) -> String {
        url == localFolder ? "On this iPhone" : url.lastPathComponent
    }

    func reload() {
        let rs = roots
        DispatchQueue.global(qos: .userInitiated).async {
            var t: [URL: [FileNode]] = [:]
            for r in rs { t[r] = scan(r) }
            DispatchQueue.main.async { self.tree = t }
        }
    }

    func refreshFromDisk() {
        reload()
        tabs.removeAll { !FileManager.default.fileExists(atPath: $0.path) }
        guard let a = active else { return }
        if !FileManager.default.fileExists(atPath: a.path) {
            active = tabs.first
            reloadActive()
        } else if pending == nil, let t = loadText(a), t != currentText {
            currentText = t
            editorToken += 1
        }
    }

    // MARK: Loading and saving

    func loadText(_ url: URL) -> String? {
        guard let d = coordinatedRead(url), let r = decodeText(d) else { return nil }
        encodings[url] = r.1
        return r.0
    }

    func edited(_ text: String) {
        pending = text
        currentText = text
        if saved { saved = false }
        work?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.flush() }
        work = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: w)
    }

    func flush() {
        work?.cancel()
        guard let url = active, let text = pending else { return }
        pending = nil
        let enc = encodings[url] ?? .utf8
        do {
            try coordinatedWrite(text.data(using: enc) ?? Data(text.utf8), to: url)
        } catch {
            show("Could not save \(url.lastPathComponent)")
        }
        if !saved { saved = true }
    }

    func savePosition() {
        guard let a = active, let tv = textView else { return }
        positions[a.path] = tv.selectedRange.location
    }

    func position(_ url: URL) -> Int { positions[url.path] ?? 0 }

    func persist() {
        let ud = UserDefaults.standard
        ud.set(tabs.map(\.path), forKey: "tabs")
        ud.set(active?.path, forKey: "active")
        ud.set(positions, forKey: "positions")
        ud.set(langOverride, forKey: "langOverride")
    }

    // MARK: Tabs

    func open(_ url: URL) {
        if active == url { compactColumn = .detail; return }
        savePosition()
        flush()
        guard let t = loadText(url) else { show("This file is not text and can't be opened here."); return }
        if !tabs.contains(url) { tabs.append(url) }
        currentText = t
        active = url
        closeFind()
        editorToken += 1
        compactColumn = .detail
        persist()
    }

    func close(_ url: URL) {
        if active == url { savePosition(); flush() }
        let i = tabs.firstIndex(of: url) ?? 0
        tabs.removeAll { $0 == url }
        if active == url {
            active = tabs.isEmpty ? nil : tabs[min(i, tabs.count - 1)]
            reloadActive()
        }
        persist()
    }

    private func reloadActive() {
        currentText = active.flatMap { loadText($0) } ?? ""
        editorToken += 1
    }

    // MARK: Files

    func targetFolder() -> URL {
        if let a = active, roots.contains(where: { a.path.hasPrefix($0.path) }) { return a.deletingLastPathComponent() }
        return roots.first ?? localFolder
    }

    func newNote(in dir: URL? = nil) {
        let folder = dir ?? targetFolder()
        var url = folder.appendingPathComponent("Untitled.txt")
        var i = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = folder.appendingPathComponent("Untitled \(i).txt")
            i += 1
        }
        do {
            try coordinatedWrite(Data(), to: url)
        } catch {
            show("Could not create a note here.")
            return
        }
        reload()
        open(url)
        startRename(url)
    }

    func createFolder() {
        guard let parent = newFolderParent else { return }
        let name = newFolderName.trimmingCharacters(in: .whitespaces)
        newFolderParent = nil
        guard !name.isEmpty else { return }
        do {
            try FileManager.default.createDirectory(at: parent.appendingPathComponent(name), withIntermediateDirectories: false)
        } catch {
            show("Could not create the folder.")
        }
        reload()
    }

    func startRename(_ url: URL) {
        renameText = url.lastPathComponent
        renaming = url
    }

    func commitRename() {
        guard let url = renaming else { return }
        renaming = nil
        var name = renameText.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty, name != url.lastPathComponent, !name.contains("/") else { return }
        var isDir: ObjCBool = false
        FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir)
        if !isDir.boolValue, (name as NSString).pathExtension.isEmpty, !url.pathExtension.isEmpty { name += "." + url.pathExtension }
        let dest = url.deletingLastPathComponent().appendingPathComponent(name)
        if FileManager.default.fileExists(atPath: dest.path) { show("“\(name)” already exists."); return }
        if let a = active, a.path.hasPrefix(url.path) { flush() }
        var err: NSError?
        var moveErr: Error?
        NSFileCoordinator().coordinate(writingItemAt: url, options: .forMoving, writingItemAt: dest, options: .forReplacing, error: &err) { from, to in
            do { try FileManager.default.moveItem(at: from, to: to) } catch { moveErr = error }
        }
        if err != nil || moveErr != nil { show("Could not rename."); return }
        tabs = tabs.map { remap($0, url, dest) }
        if let a = active { active = remap(a, url, dest) }
        if let t = active, let enc = encodings[url] { encodings[t] = enc }
        reload()
        persist()
    }

    private func remap(_ u: URL, _ from: URL, _ to: URL) -> URL {
        if u == from { return to }
        if u.path.hasPrefix(from.path + "/") { return URL(fileURLWithPath: to.path + u.path.dropFirst(from.path.count)) }
        return u
    }

    func duplicate(_ url: URL) {
        if active == url { flush() }
        let dir = url.deletingLastPathComponent()
        let ext = url.pathExtension
        let base = url.deletingPathExtension().lastPathComponent
        var n = 1
        func make(_ n: Int) -> URL {
            let b = n == 1 ? "\(base) copy" : "\(base) copy \(n)"
            return dir.appendingPathComponent(ext.isEmpty ? b : b + "." + ext)
        }
        var dest = make(n)
        while FileManager.default.fileExists(atPath: dest.path) { n += 1; dest = make(n) }
        do {
            try FileManager.default.copyItem(at: url, to: dest)
        } catch {
            show("Could not duplicate.")
            return
        }
        reload()
        open(dest)
    }

    func delete(_ url: URL) {
        deleting = nil
        for t in tabs where t.path.hasPrefix(url.path) { close(t) }
        var err: NSError?
        var delErr: Error?
        NSFileCoordinator().coordinate(writingItemAt: url, options: .forDeleting, error: &err) { u in
            do { try FileManager.default.removeItem(at: u) } catch { delErr = error }
        }
        if err != nil || delErr != nil { show("Could not delete.") }
        reload()
    }

    // MARK: Language

    var language: Lang {
        if let a = active, let raw = langOverride[a.path], let l = Lang(rawValue: raw) { return l }
        return detectLang(active, currentText)
    }

    func setLanguage(_ l: Lang) {
        guard let a = active else { return }
        langOverride[a.path] = l.rawValue
        persist()
        highlightToken += 1
    }

    // MARK: Sidebar search

    var searching: Bool { search.trimmingCharacters(in: .whitespaces).count >= 2 }

    func scheduleSearch() {
        searchWork?.cancel()
        let q = search.trimmingCharacters(in: .whitespaces)
        guard q.count >= 2 else { hits = []; return }
        flush()
        let files = roots.flatMap { allFiles(tree[$0] ?? []) }
        let w = DispatchWorkItem { [weak self] in
            var out: [FileHit] = []
            for u in files where out.count < 200 {
                let nameHit = u.lastPathComponent.range(of: q, options: .caseInsensitive) != nil
                var lines: [LineHit] = []
                if let d = try? Data(contentsOf: u), d.count < 2_000_000, let text = decodeText(d)?.0 {
                    let ns = text as NSString
                    var no = 0
                    ns.enumerateSubstrings(in: NSRange(location: 0, length: ns.length), options: [.byLines]) { sub, r, _, stop in
                        no += 1
                        guard let sub, let hit = sub.range(of: q, options: .caseInsensitive) else { return }
                        let off = NSRange(hit, in: sub)
                        lines.append(LineHit(line: no, text: sub.trimmingCharacters(in: .whitespaces),
                                             range: NSRange(location: r.location + off.location, length: off.length)))
                        if lines.count >= 5 { stop.pointee = true }
                    }
                }
                if nameHit || !lines.isEmpty { out.append(FileHit(url: u, lines: lines)) }
            }
            DispatchQueue.main.async {
                guard let self, self.search.trimmingCharacters(in: .whitespaces) == q else { return }
                self.hits = out
            }
        }
        searchWork = w
        DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + 0.25, execute: w)
    }

    var pendingSelect: NSRange?

    func openAt(_ url: URL, _ range: NSRange) {
        if active == url {
            textView?.selectedRange = range
            textView?.scrollRangeToVisible(range)
            compactColumn = .detail
        } else {
            pendingSelect = range
            open(url)
        }
    }

    // MARK: Find & replace

    func openFind() {
        findOpen = true
        if let tv = textView, tv.selectedRange.length > 0, tv.selectedRange.length < 200 {
            let s = (tv.text as NSString).substring(with: tv.selectedRange)
            if !s.contains("\n") { findText = s }
        }
        refreshFind(jump: false)
    }

    func closeFind() {
        guard findOpen else { return }
        findOpen = false
        findRanges = []
        highlightToken += 1
    }

    func refreshFind(jump: Bool) {
        guard findOpen, !findText.isEmpty else {
            if !findRanges.isEmpty { findRanges = []; highlightToken += 1 }
            return
        }
        let text = textView?.text ?? currentText
        let ns = text as NSString
        var out: [NSRange] = []
        if findRegex {
            if let re = try? NSRegularExpression(pattern: findText, options: findCase ? [] : [.caseInsensitive]) {
                out = re.matches(in: text, range: NSRange(location: 0, length: ns.length)).map(\.range).filter { $0.length > 0 }
            }
        } else {
            var r = NSRange(location: 0, length: ns.length)
            while out.count < 5000 {
                let f = ns.range(of: findText, options: findCase ? [] : [.caseInsensitive], range: r)
                if f.location == NSNotFound { break }
                out.append(f)
                r = NSRange(location: NSMaxRange(f), length: ns.length - NSMaxRange(f))
            }
        }
        findRanges = out
        if jump, !out.isEmpty {
            let cur = textView?.selectedRange.location ?? 0
            findIndex = out.firstIndex { $0.location >= cur } ?? 0
            select()
        } else if findIndex >= out.count {
            findIndex = 0
        }
        highlightToken += 1
    }

    func findStep(_ d: Int) {
        guard !findRanges.isEmpty else { return }
        findIndex = (findIndex + d + findRanges.count) % findRanges.count
        select()
        highlightToken += 1
    }

    private func select() {
        guard let tv = textView, findIndex < findRanges.count else { return }
        let r = findRanges[findIndex]
        tv.selectedRange = r
        tv.scrollRangeToVisible(r)
    }

    func replaceOne() {
        guard let tv = textView, findIndex < findRanges.count else { return }
        let r = findRanges[findIndex]
        guard let start = tv.position(from: tv.beginningOfDocument, offset: r.location),
              let end = tv.position(from: start, offset: r.length),
              let tr = tv.textRange(from: start, to: end) else { return }
        var rep = replaceText
        if findRegex, let re = try? NSRegularExpression(pattern: findText, options: findCase ? [] : [.caseInsensitive]),
           let m = re.firstMatch(in: tv.text, range: r) {
            rep = re.replacementString(for: m, in: tv.text, offset: 0, template: replaceText)
        }
        tv.replace(tr, withText: rep)
        refreshFind(jump: false)
        if !findRanges.isEmpty { select() }
    }

    func replaceAll() {
        guard let tv = textView, !findRanges.isEmpty else { return }
        let ns = tv.text as NSString
        let full = NSRange(location: 0, length: ns.length)
        let out: String
        if findRegex, let re = try? NSRegularExpression(pattern: findText, options: findCase ? [] : [.caseInsensitive]) {
            out = re.stringByReplacingMatches(in: tv.text, range: full, withTemplate: replaceText)
        } else {
            out = ns.replacingOccurrences(of: findText, with: replaceText, options: findCase ? [] : [.caseInsensitive], range: full)
        }
        let n = findRanges.count
        if let tr = tv.textRange(from: tv.beginningOfDocument, to: tv.endOfDocument) { tv.replace(tr, withText: out) }
        refreshFind(jump: false)
        show("Replaced \(n)")
    }

    // MARK: Text tools

    func textTool(_ name: String) {
        guard let tv = textView else { return }
        let ns = tv.text as NSString
        var r = tv.selectedRange
        if r.length == 0 { r = NSRange(location: 0, length: ns.length) } else { r = ns.lineRange(for: r) }
        var s = ns.substring(with: r)
        let trailing = s.hasSuffix("\n")
        if trailing { s.removeLast() }
        var lines = s.components(separatedBy: "\n")
        switch name {
        case "sort": lines.sort { $0.localizedStandardCompare($1) == .orderedAscending }
        case "sortDesc": lines.sort { $0.localizedStandardCompare($1) == .orderedDescending }
        case "unique": var seen = Set<String>(); lines = lines.filter { seen.insert($0).inserted }
        case "empty": lines = lines.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        case "trim": lines = lines.map { $0.trimmingCharacters(in: .whitespaces) }
        case "upper": lines = lines.map { $0.uppercased() }
        case "lower": lines = lines.map { $0.lowercased() }
        case "comment":
            let all = lines.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }.allSatisfy { $0.trimmingCharacters(in: .whitespaces).hasPrefix("#") }
            lines = lines.map { l in
                if l.trimmingCharacters(in: .whitespaces).isEmpty { return l }
                let ind = String(l.prefix { $0 == " " || $0 == "\t" })
                let rest = String(l.dropFirst(ind.count))
                if all { return ind + (rest.hasPrefix("# ") ? String(rest.dropFirst(2)) : String(rest.dropFirst())) }
                return ind + "# " + rest
            }
        default: break
        }
        let out = lines.joined(separator: "\n") + (trailing ? "\n" : "")
        guard let a = tv.position(from: tv.beginningOfDocument, offset: r.location),
              let b = tv.position(from: a, offset: r.length),
              let tr = tv.textRange(from: a, to: b) else { return }
        tv.replace(tr, withText: out)
        tv.selectedRange = NSRange(location: r.location, length: (out as NSString).length)
    }

    func copyAll() {
        UIPasteboard.general.string = textView?.text ?? currentText
        show("Copied")
    }

    // MARK: Compare

    func compare(_ a: URL, _ b: URL) {
        flush()
        let left = loadText(a) ?? ""
        let right = loadText(b) ?? ""
        diff = DiffModel(leftName: a.lastPathComponent, rightName: b.lastPathComponent, left: left, right: right)
    }

    // MARK: Messages

    func show(_ text: String) {
        message = text
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
            if self?.message == text { self?.message = nil }
        }
    }
}
