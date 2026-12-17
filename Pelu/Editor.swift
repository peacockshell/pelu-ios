import SwiftUI
import UIKit

/// Draws line numbers for the visible part of the text view.
final class GutterView: UIView {
    weak var textView: UITextView?
    var font: UIFont = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isUserInteractionEnabled = false
        contentMode = .redraw
    }

    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ rect: CGRect) {
        guard let tv = textView, let lm = tv.layoutManager as NSLayoutManager?, let tc = tv.textContainer as NSTextContainer? else { return }
        let ns = tv.text as NSString
        let inset = tv.textContainerInset
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: P.gutter]
        let visible = CGRect(x: 0, y: tv.contentOffset.y - inset.top, width: tv.bounds.width, height: tv.bounds.height)
        let glyphs = lm.glyphRange(forBoundingRect: visible, in: tc)
        let firstChar = lm.characterIndexForGlyph(at: glyphs.location)

        var line = 1
        var i = 0
        let limit = min(firstChar, ns.length)
        while i < limit {
            if ns.character(at: i) == 10 { line += 1 }
            i += 1
        }

        if ns.length == 0 {
            let s = "1" as NSString
            let size = s.size(withAttributes: attrs)
            s.draw(at: CGPoint(x: bounds.width - size.width - 6, y: inset.top - tv.contentOffset.y), withAttributes: attrs)
            return
        }

        lm.enumerateLineFragments(forGlyphRange: glyphs) { r, _, _, gr, _ in
            let cr = lm.characterRange(forGlyphRange: gr, actualGlyphRange: nil)
            let start = cr.location == 0 || ns.character(at: cr.location - 1) == 10
            guard start else { return }
            let s = "\(line)" as NSString
            let size = s.size(withAttributes: attrs)
            let y = r.minY + inset.top - tv.contentOffset.y + (r.height - size.height) / 2
            s.draw(at: CGPoint(x: self.bounds.width - size.width - 6, y: y), withAttributes: attrs)
            line += 1
        }
        let extra = lm.extraLineFragmentRect
        if !extra.isEmpty, ns.hasSuffix("\n") {
            let s = "\(line)" as NSString
            let size = s.size(withAttributes: attrs)
            s.draw(at: CGPoint(x: bounds.width - size.width - 6, y: extra.minY + inset.top - tv.contentOffset.y), withAttributes: attrs)
        }
    }
}

final class EditorBox: UIView {
    let textView: UITextView
    let gutter = GutterView()
    var gutterWidth: CGFloat = 36
    var showGutter = true { didSet { setNeedsLayout() } }

    override init(frame: CGRect) {
        textView = UITextView(usingTextLayoutManager: false)
        super.init(frame: frame)
        addSubview(textView)
        addSubview(gutter)
        gutter.textView = textView
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        let g = showGutter ? gutterWidth : 0
        gutter.isHidden = !showGutter
        gutter.frame = CGRect(x: 0, y: 0, width: g, height: bounds.height)
        textView.frame = CGRect(x: g, y: 0, width: bounds.width - g, height: bounds.height)
        gutter.setNeedsDisplay()
    }
}

struct EditorView: UIViewRepresentable {
    @ObservedObject var store: Store

    final class Coordinator: NSObject, UITextViewDelegate {
        let store: Store
        weak var box: EditorBox?
        var token = -1
        var hl = -1
        var work: DispatchWorkItem?

        init(_ s: Store) { store = s }

        func scrollViewDidScroll(_ scrollView: UIScrollView) {
            box?.gutter.setNeedsDisplay()
        }

        func textViewDidChange(_ tv: UITextView) {
            guard token == store.editorToken else { return }
            store.edited(tv.text)
            box?.gutter.setNeedsDisplay()
            scheduleHighlight(tv)
            if store.findOpen { store.refreshFind(jump: false) }
        }

        func textViewDidChangeSelection(_ tv: UITextView) {
            let ns = tv.text as NSString
            let loc = min(tv.selectedRange.location, ns.length)
            let before = ns.substring(to: loc)
            let line = before.components(separatedBy: "\n").count
            let col = (before as NSString).length - ((before as NSString).range(of: "\n", options: .backwards).location == NSNotFound ? 0 : (before as NSString).range(of: "\n", options: .backwards).location + 1) + 1
            let s = EditorStatus(line: line, col: col, sel: tv.selectedRange.length)
            if s.line != store.status.line || s.col != store.status.col || s.sel != store.status.sel {
                DispatchQueue.main.async { self.store.status = s }
            }
        }

        func textView(_ tv: UITextView, shouldChangeTextIn range: NSRange, replacementText text: String) -> Bool {
            guard text == "\n" else { return true }
            let ns = tv.text as NSString
            let lr = ns.lineRange(for: NSRange(location: range.location, length: 0))
            let before = ns.substring(with: NSRange(location: lr.location, length: range.location - lr.location))
            var indent = String(before.prefix { $0 == " " || $0 == "\t" })
            let t = before.trimmingCharacters(in: .whitespaces)
            if t.hasSuffix(":") || t.hasSuffix("{") || t.hasSuffix(" then") || t == "then" || t.hasSuffix(" do") || t == "do" || t == "else" {
                indent += store.indentUnit
            }
            if indent.isEmpty { return true }
            tv.insertText("\n" + indent)
            return false
        }

        func scheduleHighlight(_ tv: UITextView) {
            work?.cancel()
            let w = DispatchWorkItem { [weak self, weak tv] in
                guard let self, let tv else { return }
                self.applyHighlight(tv)
            }
            work = w
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2, execute: w)
        }

        func applyHighlight(_ tv: UITextView) {
            let sel = tv.selectedRange
            let cur = store.findIndex < store.findRanges.count ? store.findRanges[store.findIndex] : nil
            highlight(tv.textStorage, store.language, marks: store.findRanges, current: cur)
            tv.selectedRange = sel
            tv.typingAttributes = [.font: editorFont(CGFloat(store.fontSize)), .foregroundColor: P.ink]
        }

        @objc func insertTab() { box?.textView.insertText(store.indentUnit) }
        @objc func outdent() { outdentLines() }
        @objc func undo() { box?.textView.undoManager?.undo() }
        @objc func redo() { box?.textView.undoManager?.redo() }
        @objc func find() { DispatchQueue.main.async { self.store.openFind() } }
        @objc func done() { box?.textView.resignFirstResponder() }
        @objc func insertChar(_ sender: UIBarButtonItem) { if let t = sender.title { box?.textView.insertText(t) } }

        func outdentLines() {
            guard let tv = box?.textView else { return }
            let ns = tv.text as NSString
            let r = ns.lineRange(for: tv.selectedRange)
            var s = ns.substring(with: r)
            let trailing = s.hasSuffix("\n")
            if trailing { s.removeLast() }
            let unit = store.indentUnit
            let out = s.components(separatedBy: "\n").map { l -> String in
                if l.hasPrefix(unit) { return String(l.dropFirst(unit.count)) }
                if l.hasPrefix("\t") { return String(l.dropFirst()) }
                return String(l.drop { $0 == " " })
            }.joined(separator: "\n") + (trailing ? "\n" : "")
            guard let a = tv.position(from: tv.beginningOfDocument, offset: r.location),
                  let b = tv.position(from: a, offset: r.length),
                  let tr = tv.textRange(from: a, to: b) else { return }
            tv.replace(tr, withText: out)
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(store) }

    func makeUIView(context: Context) -> EditorBox {
        let box = EditorBox()
        let tv = box.textView
        tv.delegate = context.coordinator
        tv.backgroundColor = P.paper
        box.backgroundColor = P.paper
        tv.autocorrectionType = .no
        tv.autocapitalizationType = .none
        tv.spellCheckingType = .no
        tv.smartQuotesType = .no
        tv.smartDashesType = .no
        tv.smartInsertDeleteType = .no
        tv.keyboardDismissMode = .interactive
        tv.alwaysBounceVertical = true
        tv.textContainerInset = UIEdgeInsets(top: 12, left: 4, bottom: 40, right: 8)
        tv.tintColor = P.accent
        tv.dataDetectorTypes = []
        tv.inputAccessoryView = accessory(context.coordinator)
        context.coordinator.box = box
        return box
    }

    func accessory(_ c: Coordinator) -> UIToolbar {
        let bar = UIToolbar(frame: CGRect(x: 0, y: 0, width: 320, height: 44))
        func icon(_ name: String, _ sel: Selector) -> UIBarButtonItem {
            UIBarButtonItem(image: UIImage(systemName: name), style: .plain, target: c, action: sel)
        }
        func char(_ s: String) -> UIBarButtonItem {
            UIBarButtonItem(title: s, style: .plain, target: c, action: #selector(Coordinator.insertChar(_:)))
        }
        let space = UIBarButtonItem.flexibleSpace()
        bar.items = [icon("arrow.right.to.line", #selector(Coordinator.insertTab)),
                     icon("arrow.left.to.line", #selector(Coordinator.outdent)),
                     char("$"), char("|"), char("/"), char("-"), char("~"), char("#"),
                     space,
                     icon("arrow.uturn.backward", #selector(Coordinator.undo)),
                     icon("arrow.uturn.forward", #selector(Coordinator.redo)),
                     icon("magnifyingglass", #selector(Coordinator.find)),
                     icon("keyboard.chevron.compact.down", #selector(Coordinator.done))]
        bar.tintColor = P.accent
        bar.sizeToFit()
        return bar
    }

    func updateUIView(_ box: EditorBox, context: Context) {
        let tv = box.textView
        let c = context.coordinator
        store.textView = tv
        let font = editorFont(CGFloat(store.fontSize))
        box.showGutter = store.lineNumbers
        box.gutter.font = .monospacedDigitSystemFont(ofSize: max(9, CGFloat(store.fontSize) - 3), weight: .regular)
        box.gutterWidth = max(30, CGFloat(store.fontSize) * 2.6)

        if c.token != store.editorToken {
            c.token = store.editorToken
            tv.font = font
            tv.text = store.currentText
            tv.undoManager?.removeAllActions()
            c.applyHighlight(tv)
            var sel = NSRange(location: 0, length: 0)
            if let p = store.pendingSelect {
                sel = p
                store.pendingSelect = nil
            } else if let a = store.active {
                sel = NSRange(location: min(store.position(a), (tv.text as NSString).length), length: 0)
            }
            tv.selectedRange = sel
            DispatchQueue.main.async {
                tv.scrollRangeToVisible(sel)
                box.gutter.setNeedsDisplay()
            }
            c.hl = store.highlightToken
        } else if c.hl != store.highlightToken {
            c.hl = store.highlightToken
            if tv.font != font { tv.font = font }
            c.applyHighlight(tv)
            box.setNeedsLayout()
        }
    }
}
