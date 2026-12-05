import UIKit

/// Colors for code: comments, strings, numbers, keywords.
/// ponytail: one generic tokenizer and one keyword set for all languages. Bundle highlight.js or tree-sitter if a language looks wrong.
enum Highlighter {
    private static let hash: Set<String> = ["python", "py", "sh", "bash", "zsh", "shell", "fish", "ruby", "rb", "yaml", "yml", "toml", "r", "perl", "makefile", "dockerfile", "ini", "elixir"]
    private static let dash: Set<String> = ["sql", "lua", "haskell"]
    private static let markup: Set<String> = ["html", "xml", "svg"]
    private static let keywords: Set<String> = Set("""
    let var func return if else for while in switch case default break continue struct class enum protocol extension import guard
    private public internal static final self nil true false try catch throw throws async await init override where as is do repeat defer
    const function new this typeof instanceof null undefined export from extends implements interface type yield delete void
    def elif lambda None True False pass with not and or except finally raise global del assert print
    fn impl pub mut use mod match trait crate ref move loop unsafe dyn
    package go chan select range map defer fallthrough
    int float double char bool boolean string long short unsigned signed auto namespace using template typename virtual
    abstract synchronized volatile transient native super throws instanceof val fun object when companion data sealed
    then fi done esac echo exit local end begin unless module require elsif
    select insert update delete create table drop alter join left right inner outer on group by order having limit values into set
    """.split(whereSeparator: { $0 == " " || $0 == "\n" }).map(String.init))

    private static var cache: [String: NSRegularExpression] = [:]

    static func tokens(_ code: String, language: String?) -> [(range: NSRange, color: UIColor)] {
        guard let lang = language?.lowercased(), !lang.isEmpty, !["text", "txt", "plain", "plaintext"].contains(lang) else { return [] }
        let comment = hash.contains(lang) ? "#[^\\n]*" : dash.contains(lang) ? "--[^\\n]*" : markup.contains(lang) ? "<!--[\\s\\S]*?-->" : "//[^\\n]*|/\\*[\\s\\S]*?\\*/"
        let word = markup.contains(lang) ? "</?[A-Za-z][A-Za-z0-9:-]*|/?>" : "\\b[A-Za-z_][A-Za-z0-9_]*\\b"
        let pattern = "(\(comment))|(\"(?:\\\\.|[^\"\\\\\\n])*\"|'(?:\\\\.|[^'\\\\\\n])*'|`[^`\\n]*`)|(\\b\\d[\\d_.xXa-fA-F]*\\b)|(\(word))"
        let re = cache[pattern] ?? (try! NSRegularExpression(pattern: pattern))
        cache[pattern] = re
        let ns = code as NSString
        var out: [(NSRange, UIColor)] = []
        re.enumerateMatches(in: code, range: NSRange(location: 0, length: ns.length)) { m, _, _ in
            guard let m else { return }
            if m.range(at: 1).location != NSNotFound { out.append((m.range, Look.color(.comment))) }
            else if m.range(at: 2).location != NSNotFound { out.append((m.range, Look.color(.string))) }
            else if m.range(at: 3).location != NSNotFound { out.append((m.range, Look.color(.number))) }
            else {
                let w = ns.substring(with: m.range)
                if markup.contains(lang) || keywords.contains(lang == "sql" ? w.lowercased() : w) { out.append((m.range, Look.color(.keyword))) }
            }
        }
        return out
    }
}
