import Foundation

/// A launcher command as search sees it: its name and flags, plus `ref`, the app's own
/// command it stands for.
public struct SearchCommand<Ref> {
  public var ref: Ref
  public var id: String
  public var name: String
  /// Typing the name, a space and more offers it alone with the rest as its argument.
  public var takesArgument: Bool
  /// It gets a row running the query when nothing is named like it, like `define …`.
  public var fallback: Bool
  /// It matches by name; false for the web search, which shows only as the last row.
  public var listed: Bool

  public init(
    ref: Ref, id: String, name: String, takesArgument: Bool = false, fallback: Bool = false,
    listed: Bool = true
  ) {
    self.ref = ref
    self.id = id
    self.name = name
    self.takesArgument = takesArgument
    self.fallback = fallback
    self.listed = listed
  }
}

/// An app or a command with its argument: one launcher result.
public enum SearchItem<Ref> {
  case app(AppItem)
  case command(SearchCommand<Ref>, argument: String)

  /// The title: the app's or command's name, and the argument after it.
  public var name: String {
    switch self {
    case .app(let app): app.name
    case .command(let command, let argument):
      argument.isEmpty ? command.name : "\(command.name) \(argument)"
    }
  }

  /// What launch counts are kept under: the app's path, or `cmd:` and the command's id.
  public var key: String {
    switch self {
    case .app(let app): app.path
    case .command(let command, _): "cmd:\(command.id)"
    }
  }
}

/// What the launcher lists for a query, apart from rendering: which apps and commands, in
/// which order, and whether an inline or the web search row joins them.
public struct LauncherSearch<Ref> {
  public var apps: [AppItem]
  /// The available commands, the web search included.
  public var commands: [SearchCommand<Ref>]
  public var aliases: [Alias]
  /// Launch counts by `SearchItem.key`.
  public var scores: [String: Double]

  public init(
    apps: [AppItem], commands: [SearchCommand<Ref>], aliases: [Alias] = [],
    scores: [String: Double] = [:]
  ) {
    self.apps = apps
    self.commands = commands
    self.aliases = aliases
    self.scores = scores
  }

  /// The launcher's rows for a query, top to bottom: `inline` first, then `items`, then
  /// the web search row when `web`.
  public struct Results<Inline> {
    public var inline: Inline?
    public var items: [SearchItem<Ref>]
    public var web: Bool
  }

  /// The results for `query`. `inline` is asked only when the query names no alias and no
  /// command with an argument.
  public func results<Inline>(_ query: String, inline: () -> Inline?) -> Results<Inline> {
    let lower = query.trimmingCharacters(in: .whitespaces).lowercased()
    if lower.isEmpty { return Results(inline: nil, items: [], web: false) }
    // An alias puts what it stands for first, like Ghostty for `gh`.
    if let alias = Alias.expand(query, aliases).flatMap({ resolve($0, aliased: false) }) {
      let rest = rank(allItems, query).filter { $0.key != alias.key }
      return Results(inline: nil, items: [alias] + rest, web: false)
    }
    if let (command, argument) = commandWithArgument(query) {
      // Apps and commands named like the whole query, like Find My for `find my`, go first.
      let named = allItems.filter { $0.name.lowercased().hasPrefix(query.lowercased()) }
      return Results(
        inline: nil, items: rank(named, query) + [.command(command, argument: argument)],
        web: false)
    }
    let items = rank(allItems, query)
    if let match = inline() { return Results(inline: match, items: items, web: false) }
    // Other modes and the web only when nothing is named like the query: fuzzy hits like
    // Contacts for `cats` don't count. A leading `=` is always a calculation, so a
    // half-typed one like `=(1+2)*` gets no fallbacks either.
    guard !lower.hasPrefix("="), !items.contains(where: { $0.name.lowercased().hasPrefix(lower) })
    else { return Results(inline: nil, items: items, web: false) }
    return Results(inline: nil, items: items + fallbacks(query, listed: items), web: true)
  }

  /// The apps and commands named like `query`, best first.
  public func suggestions(_ query: String) -> [SearchItem<Ref>] {
    rank(allItems, query)
  }

  /// What an alias starting `target` stands for, else an app or command named exactly
  /// `target` (commands first), else a command that takes the rest as its argument, like
  /// `gh swift`. `aliased: false` leaves aliases out, as an alias's own target does.
  public func resolve(_ target: String, aliased: Bool = true) -> SearchItem<Ref>? {
    if aliased, let expanded = Alias.expand(target, aliases),
      let item = resolve(expanded, aliased: false)
    {
      return item
    }
    let lower = target.trimmingCharacters(in: .whitespaces).lowercased()
    if let command = commands.first(where: { $0.name.lowercased() == lower }) {
      return .command(command, argument: "")
    }
    if let app = apps.first(where: { $0.name.lowercased() == lower }) { return .app(app) }
    return commandWithArgument(target).map { .command($0, argument: $1) }
  }

  /// `define word` → the define command and "word". The longest matching name wins.
  public func commandWithArgument(_ query: String) -> (SearchCommand<Ref>, String)? {
    let lower = query.lowercased()
    let command = commands.filter {
      $0.takesArgument && lower.hasPrefix($0.name.lowercased() + " ")
    }.max { $0.name.count < $1.name.count }
    guard let command else { return nil }
    let argument = query.dropFirst(command.name.count + 1)
    return (command, argument.trimmingCharacters(in: .whitespaces))
  }

  /// Every app and every listed command, unranked.
  private var allItems: [SearchItem<Ref>] {
    apps.map(SearchItem.app)
      + commands.filter(\.listed).map { .command($0, argument: "") }
  }

  private func rank(_ items: [SearchItem<Ref>], _ query: String) -> [SearchItem<Ref>] {
    Ranker.rank(items, query: query, name: \.name) { scores[$0.key] ?? 0 }
  }

  /// `define query`, `find query` …: every fallback command not already listed.
  private func fallbacks(_ query: String, listed: [SearchItem<Ref>]) -> [SearchItem<Ref>] {
    let text = query.trimmingCharacters(in: .whitespaces)
    let shown = Set(listed.map(\.key))
    return commands.filter { $0.fallback && !shown.contains("cmd:\($0.id)") }
      .map { .command($0, argument: text) }
  }
}
