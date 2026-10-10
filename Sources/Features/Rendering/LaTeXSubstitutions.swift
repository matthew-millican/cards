/// Everyday LaTeX commands that SwiftMath does not know, and what they are drawn as instead. Only what is drawn is
/// changed: the card's text keeps the command as it was written.
enum LaTeXSubstitutions {
    private static let standIns: [String: String] = [
        "dots": "\\ldots", "dotsc": "\\ldots",
        "dotsb": "\\cdots", "dotsm": "\\cdots",
        "implies": "\\Rightarrow",
        "varnothing": "\\emptyset",
        "dfrac": "\\frac", "tfrac": "\\frac",
        "boldsymbol": "\\mathbf",
        "operatorname": "\\mathrm",
        "lvert": "|", "rvert": "|",
        "lVert": "\\|", "rVert": "\\|",
    ]

    /// The formula with each command in the table swapped for its stand-in. A command is matched as a whole word.
    static func drawable(_ latex: String) -> String {
        // Either a line break (`\\`), skipped so the letters after it are not read as a command, or a command.
        let commandOrLineBreak = #/\\\\|\\([A-Za-z]+)/#
        return latex.replacing(commandOrLineBreak) { match in
            guard let name = match.1, let standIn = standIns[String(name)] else { return String(match.0) }
            return standIn
        }
    }
}
