import UIKit

enum Lang: String, CaseIterable {
    case plain = "Plain Text", bash = "Bash", yaml = "YAML", python = "Python", csv = "CSV"
}

func detectLang(_ url: URL?, _ text: String) -> Lang {
    switch url?.pathExtension.lowercased() ?? "" {
    case "sh", "bash", "ksh", "zsh", "command", "env": return .bash
    case "yml", "yaml": return .yaml
    case "py": return .python
    case "csv", "tsv": return .csv
    default: break
    }
    let head = String(text.prefix(3000))
    if head.hasPrefix("#!") {
        if head.contains("python") { return .python }
        if head.contains("sh") { return .bash }
    }
    if head.hasPrefix("---") { return .yaml }
    return .plain
}

struct Rule {
    let re: NSRegularExpression
    let group: Int
    let color: UIColor

    init(_ pattern: String, _ color: UIColor, group: Int = 0) {
        re = try! NSRegularExpression(pattern: pattern, options: [.anchorsMatchLines])
        self.group = group
        self.color = color
    }
}

let bashRules: [Rule] = [
    Rule("\\b(if|then|else|elif|fi|for|in|do|done|while|until|case|esac|function|return|exit|local|export|readonly|declare|set|unset|shift|break|continue)\\b", P.keyword),
    Rule("\\b(echo|printf|cd|source|read|test|grep|egrep|awk|sed|cat|ls|cp|mv|rm|mkdir|ssh|scp|sudo|su|systemctl|podman|journalctl|find|xargs|chmod|chown|tail|head|sort|uniq|wc|curl|wget|tar|kill|ps|df|du|date|sleep|tee|cut|tr|ln|touch|ansible|ansible-playbook|git|rsync|crontab|mount|ping|ip|hostname|whoami|id|env|which|true|false)\\b", P.command),
    Rule("(?<=\\s)--?[A-Za-z][\\w-]*", P.number),
    Rule("\\$\\{[^}]*\\}|\\$[A-Za-z_][A-Za-z0-9_]*|\\$[0-9@#?*!$-]", P.variable),
    Rule("\"(?:[^\"\\\\]|\\\\.)*\"|'[^']*'", P.string),
    Rule("(^|\\s)#.*$", P.comment),
]

let yamlRules: [Rule] = [
    Rule("^\\s*(-\\s+)?([A-Za-z0-9_.\\-/]+)\\s*:(?=\\s|$)", P.variable, group: 2),
    Rule("^\\s*(-)(?=\\s)", P.keyword, group: 1),
    Rule("\\b(true|false|yes|no|null|True|False|on|off)\\b", P.command),
    Rule("(?<=[:\\s])-?\\d+(\\.\\d+)?\\b", P.number),
    Rule("\\{\\{.*?\\}\\}|\\{%.*?%\\}", P.command),
    Rule("\"(?:[^\"\\\\]|\\\\.)*\"|'[^']*'", P.string),
    Rule("(^|\\s)#.*$", P.comment),
]

let pythonRules: [Rule] = [
    Rule("\\b(def|class|import|from|return|if|elif|else|for|while|in|not|and|or|try|except|finally|with|as|lambda|pass|break|continue|raise|yield|global|is)\\b", P.keyword),
    Rule("\\b(None|True|False|self|print|len|range|open|str|int|dict|list)\\b", P.command),
    Rule("\\b\\d+(\\.\\d+)?\\b", P.number),
    Rule("\"(?:[^\"\\\\]|\\\\.)*\"|'(?:[^'\\\\]|\\\\.)*'", P.string),
    Rule("#.*$", P.comment),
]

/// Colours the text and paints search marks. Only colours change, the text itself stays plain.
func highlight(_ storage: NSTextStorage, _ lang: Lang, marks: [NSRange] = [], current: NSRange? = nil) {
    let full = NSRange(location: 0, length: storage.length)
    storage.beginEditing()
    storage.removeAttribute(.backgroundColor, range: full)
    storage.addAttribute(.foregroundColor, value: P.ink, range: full)
    if storage.length < 400_000 {
        let text = storage.string
        let rules: [Rule]
        switch lang {
        case .bash: rules = bashRules
        case .yaml: rules = yamlRules
        case .python: rules = pythonRules
        case .plain, .csv: rules = []
        }
        for r in rules {
            for m in r.re.matches(in: text, range: full) {
                let range = m.range(at: r.group)
                if range.location != NSNotFound {
                    storage.addAttribute(.foregroundColor, value: r.color, range: range)
                }
            }
        }
        if lang == .csv { colorCSV(storage) }
    }
    for r in marks where NSMaxRange(r) <= storage.length {
        storage.addAttribute(.backgroundColor, value: P.word.withAlphaComponent(r == current ? 1 : 0.45), range: r)
    }
    storage.endEditing()
}

private func colorCSV(_ storage: NSTextStorage) {
    let ns = storage.string as NSString
    let first = ns.substring(to: min(ns.length, 2000))
    let delim: unichar = first.contains("\t") ? 9 : (first.filter { $0 == ";" }.count >= first.filter { $0 == "," }.count ? 59 : 44)
    let cols: [UIColor] = [P.variable, P.string, P.keyword, P.command, P.number, P.ink]
    var col = 0, start = 0, quoted = false
    for i in 0..<ns.length {
        let c = ns.character(at: i)
        if c == 34 { quoted.toggle() }
        if (c == delim && !quoted) || c == 10 {
            if i > start { storage.addAttribute(.foregroundColor, value: cols[col % cols.count], range: NSRange(location: start, length: i - start)) }
            if c == 10 { col = 0 } else { storage.addAttribute(.foregroundColor, value: P.comment, range: NSRange(location: i, length: 1)); col += 1 }
            start = i + 1
        }
    }
    if ns.length > start { storage.addAttribute(.foregroundColor, value: cols[col % cols.count], range: NSRange(location: start, length: ns.length - start)) }
}
