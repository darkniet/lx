/// Lays out the single-line text from Dictionary Services for reading in the panel.
public enum Definition {
  static let sections: Set<String> = [
    "ANTONYMS", "DERIVATIVES", "ORIGIN", "PHRASES", "PHRASAL", "USAGE", "WORD", "SYNONYMS",
  ]

  /// Words a first sense number follows, as in `noun 1`.
  static let partsOfSpeech: Set<String> = [
    "noun", "verb", "adjective", "adverb", "pronoun", "preposition", "conjunction",
    "exclamation", "determiner", "predeterminer", "abbreviation", "symbol", "prefix", "suffix",
    "plural", "contraction",
  ]

  /// Puts numbered senses and all-caps section labels (ORIGIN, PHRASES …) on their own lines.
  public static func format(_ raw: String) -> String {
    var out = ""
    var next = 1
    var previous: String?
    for token in raw.split(separator: " ", omittingEmptySubsequences: true) {
      let word = String(token)
      defer { previous = word }
      // A sense number follows a part of speech or the end of a sentence, so a number in
      // the text, like "equal to 2 pints", stays where it is.
      if let n = Int(word), n == next || (n == 1 && next > 1), startsSense(after: previous) {
        out += "\n\n\(n). "
        next = n + 1
        continue
      }
      if sections.contains(word) {
        out += "\n\n\(word) "
        continue
      }
      if !out.isEmpty && !out.hasSuffix(" ") && !out.hasSuffix("\n") { out += " " }
      out += word
    }
    return out
  }

  private static func startsSense(after previous: String?) -> Bool {
    guard let previous, let last = previous.last else { return true }
    return ".:;)|".contains(last) || partsOfSpeech.contains(previous.lowercased())
  }
}
