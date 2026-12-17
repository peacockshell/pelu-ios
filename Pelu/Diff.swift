import SwiftUI

enum DiffKind { case same, added, removed, changed }

struct DiffRow: Identifiable {
    let id: Int
    let kind: DiffKind
    let leftNo: Int?
    let left: String?
    let rightNo: Int?
    let right: String?
}

func inlineDiff(_ a: String, _ b: String) -> (AttributedString, AttributedString) {
    let ac = Array(a), bc = Array(b)
    var removed = Set<Int>(), inserted = Set<Int>()
    for c in bc.difference(from: ac) {
        switch c {
        case .remove(let o, _, _): removed.insert(o)
        case .insert(let o, _, _): inserted.insert(o)
        }
    }
    func build(_ chars: [Character], _ marks: Set<Int>, _ color: UIColor) -> AttributedString {
        var out = AttributedString()
        for (i, ch) in chars.enumerated() {
            var piece = AttributedString(String(ch))
            if marks.contains(i) { piece.backgroundColor = Color(uiColor: color) }
            out += piece
        }
        return out
    }
    return (build(ac, removed, UIColor(hex: 0xE5534B, alpha: 0.45)), build(bc, inserted, UIColor(hex: 0x2EA043, alpha: 0.45)))
}

final class DiffModel: ObservableObject, Identifiable {
    let id = UUID()
    let leftName: String
    let rightName: String
    let rows: [DiffRow]
    let added: Int
    let removed: Int
    let changed: Int
    @Published var onlyChanges = false

    init(leftName: String, rightName: String, left: String, right: String) {
        self.leftName = leftName
        self.rightName = rightName
        let a = left.components(separatedBy: "\n")
        let b = right.components(separatedBy: "\n")
        var rem = Set<Int>(), ins = Set<Int>()
        for c in b.difference(from: a) {
            switch c {
            case .remove(let o, _, _): rem.insert(o)
            case .insert(let o, _, _): ins.insert(o)
            }
        }
        var rows: [DiffRow] = []
        var i = 0, j = 0, n = 0, ad = 0, re = 0, ch = 0
        while i < a.count || j < b.count {
            if i < a.count, rem.contains(i), j < b.count, ins.contains(j) {
                rows.append(DiffRow(id: n, kind: .changed, leftNo: i + 1, left: a[i], rightNo: j + 1, right: b[j])); i += 1; j += 1; ch += 1
            } else if i < a.count, rem.contains(i) {
                rows.append(DiffRow(id: n, kind: .removed, leftNo: i + 1, left: a[i], rightNo: nil, right: nil)); i += 1; re += 1
            } else if j < b.count, ins.contains(j) {
                rows.append(DiffRow(id: n, kind: .added, leftNo: nil, left: nil, rightNo: j + 1, right: b[j])); j += 1; ad += 1
            } else if i < a.count, j < b.count {
                rows.append(DiffRow(id: n, kind: .same, leftNo: i + 1, left: a[i], rightNo: j + 1, right: b[j])); i += 1; j += 1
            } else if i < a.count {
                rows.append(DiffRow(id: n, kind: .removed, leftNo: i + 1, left: a[i], rightNo: nil, right: nil)); i += 1; re += 1
            } else {
                rows.append(DiffRow(id: n, kind: .added, leftNo: nil, left: nil, rightNo: j + 1, right: b[j])); j += 1; ad += 1
            }
            n += 1
        }
        self.rows = rows
        added = ad
        removed = re
        changed = ch
    }

    var visibleRows: [DiffRow] {
        guard onlyChanges else { return rows }
        var keep = Set<Int>()
        for (k, r) in rows.enumerated() where r.kind != .same {
            for x in max(0, k - 2)...min(rows.count - 1, k + 2) { keep.insert(x) }
        }
        return rows.enumerated().filter { keep.contains($0.offset) }.map { $0.element }
    }
}

struct DiffLine: View {
    let no: Int?
    let text: AttributedString
    let bg: Color
    let sign: String

    var body: some View {
        HStack(alignment: .top, spacing: 6) {
            Text(no.map { "\($0)" } ?? "")
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(.tertiary)
                .frame(width: 30, alignment: .trailing)
            Text(sign)
                .font(.system(size: 12, weight: .bold, design: .monospaced))
                .foregroundStyle(.secondary)
                .frame(width: 10)
            Text(text)
                .font(.custom("JetBrainsMono-Regular", size: 12))
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)
        }
        .padding(.vertical, 2)
        .padding(.horizontal, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(bg)
    }
}

struct DiffRowView: View {
    let row: DiffRow
    let wide: Bool

    var body: some View {
        let green = Color(uiColor: P.added)
        let red = Color(uiColor: P.removed)
        let gray = Color.primary.opacity(0.04)
        switch row.kind {
        case .same:
            pair(DiffLine(no: row.leftNo, text: AttributedString(row.left ?? ""), bg: .clear, sign: ""),
                 DiffLine(no: row.rightNo, text: AttributedString(row.right ?? ""), bg: .clear, sign: ""), same: true)
        case .removed:
            pair(DiffLine(no: row.leftNo, text: AttributedString(row.left ?? ""), bg: red, sign: "−"),
                 DiffLine(no: nil, text: AttributedString(""), bg: gray, sign: ""), hideRight: true)
        case .added:
            pair(DiffLine(no: nil, text: AttributedString(""), bg: gray, sign: ""),
                 DiffLine(no: row.rightNo, text: AttributedString(row.right ?? ""), bg: green, sign: "+"), hideLeft: true)
        case .changed:
            let p = inlineDiff(row.left ?? "", row.right ?? "")
            pair(DiffLine(no: row.leftNo, text: p.0, bg: red, sign: "−"),
                 DiffLine(no: row.rightNo, text: p.1, bg: green, sign: "+"))
        }
    }

    @ViewBuilder
    func pair(_ l: DiffLine, _ r: DiffLine, same: Bool = false, hideLeft: Bool = false, hideRight: Bool = false) -> some View {
        if wide {
            HStack(spacing: 1) { l; r }
        } else if same {
            l
        } else {
            VStack(spacing: 0) {
                if !hideLeft { l }
                if !hideRight { r }
            }
        }
    }
}

struct Pill: View {
    let text: String
    let color: Color

    var body: some View {
        Text(text)
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(color)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Capsule().fill(color.opacity(0.14)))
    }
}

struct DiffView: View {
    @ObservedObject var model: DiffModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var size

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                HStack(spacing: 6) {
                    if model.added + model.removed + model.changed == 0 {
                        Pill(text: "Identical", color: .secondary)
                    } else {
                        Pill(text: "+\(model.added)", color: Color(uiColor: UIColor(hex: 0x2EA043)))
                        Pill(text: "−\(model.removed)", color: Color(uiColor: UIColor(hex: 0xE5534B)))
                        Pill(text: "~\(model.changed)", color: Color(uiColor: UIColor(hex: 0xD29922)))
                    }
                    Spacer()
                    Toggle("Only changes", isOn: $model.onlyChanges)
                        .toggleStyle(.switch)
                        .controlSize(.small)
                        .fixedSize()
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                Divider()
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(model.visibleRows) { r in
                            DiffRowView(row: r, wide: size == .regular)
                        }
                    }
                }
            }
            .navigationTitle("\(model.leftName) ↔ \(model.rightName)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }
}
