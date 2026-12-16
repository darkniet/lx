import Testing

@testable import LxCore

@Suite struct LauncherSearchTests {
  let search = LauncherSearch(
    apps: [
      AppItem(name: "Ghostty", path: "/Applications/Ghostty.app"),
      AppItem(name: "Find My", path: "/System/Applications/FindMy.app"),
      AppItem(name: "Contacts", path: "/System/Applications/Contacts.app"),
      AppItem(name: "Safari", path: "/Applications/Safari.app"),
    ],
    commands: [
      SearchCommand(
        ref: "define", id: "define", name: "define", takesArgument: true, fallback: true),
      SearchCommand(ref: "find", id: "find", name: "find", takesArgument: true, fallback: true),
      SearchCommand(ref: "gh", id: "ql-gh", name: "gh", takesArgument: true),
      SearchCommand(ref: "gh issues", id: "ql-ghi", name: "gh issues", takesArgument: true),
      SearchCommand(ref: "quit", id: "quit", name: "quit"),
      SearchCommand(
        ref: "web", id: "web", name: "search the web for", takesArgument: true, listed: false),
    ],
    aliases: [Alias(keyword: "gt", target: "Ghostty"), Alias(keyword: "d", target: "define")])

  func names(_ query: String, inline: String? = nil) -> [String] {
    let results = search.results(query) { inline }
    return (results.inline.map { ["inline \($0)"] } ?? []) + results.items.map(\.name)
      + (results.web ? ["web"] : [])
  }

  @Test func emptyQueryListsNothing() {
    #expect(names("  ", inline: "x").isEmpty)
  }

  @Test func aliasGoesFirstOnce() {
    let names = names("gt")
    #expect(names.first == "Ghostty")
    #expect(names.filter { $0 == "Ghostty" }.count == 1)
    #expect(self.names("d word") == ["define word"])
  }

  @Test func commandWithArgumentComesAfterNamedApps() {
    #expect(names("find my") == ["Find My", "find my"])
    #expect(names("gh swift") == ["gh swift"])
  }

  @Test func longestCommandNameWins() throws {
    let (command, argument) = try #require(search.commandWithArgument("gh issues  open "))
    #expect(command.ref == "gh issues")
    #expect(argument == "open")
    #expect(search.commandWithArgument("quit now") == nil)
    #expect(search.commandWithArgument("ghissues") == nil)
  }

  @Test func inlineGoesFirstAndSkipsFallbacks() {
    #expect(names("2+2", inline: "4") == ["inline 4"])
  }

  @Test func inlineIsNotAskedForAliasesOrArguments() {
    var asked = 0
    _ = search.results("gt") { () -> String? in
      asked += 1; return nil
    }
    _ = search.results("define x") { () -> String? in
      asked += 1; return nil
    }
    #expect(asked == 0)
  }

  @Test func fallbacksOnlyWhenNothingIsNamedLikeTheQuery() {
    // A fuzzy hit like Contacts for `cats` does not count as a name.
    #expect(names("cats") == ["Contacts", "define cats", "find cats", "web"])
    #expect(names("saf") == ["Safari"])
    // A listed fallback is not offered twice.
    #expect(names("defin") == ["define"])
  }

  @Test func leadingEqualsGetsNoFallbacks() {
    #expect(names("=(1+2)*").isEmpty)
  }

  @Test func webSearchIsNeverAHit() {
    #expect(!names("search the").contains("search the web for"))
    #expect(search.resolve("search the web for")?.name == "search the web for")
  }

  @Test func resolvesCommandsBeforeAppsThenArguments() {
    let both = LauncherSearch(
      apps: [AppItem(name: "Quit", path: "/q.app")],
      commands: [SearchCommand(ref: "quit", id: "quit", name: "quit")])
    #expect(both.resolve("QUIT")?.key == "cmd:quit")
    #expect(search.resolve(" safari ")?.key == "/Applications/Safari.app")
    #expect(search.resolve("gt")?.name == "Ghostty")
    #expect(search.resolve("gt", aliased: false) == nil)
    #expect(search.resolve("d hello")?.name == "define hello")
    #expect(search.resolve("nothing") == nil)
  }

  @Test func launchCountsBreakTies() {
    var search = LauncherSearch(
      apps: [AppItem(name: "Notes", path: "/n.app"), AppItem(name: "Notion", path: "/o.app")],
      commands: [SearchCommand<String>]())
    #expect(search.suggestions("no").map(\.name) == ["Notes", "Notion"])
    search.scores = ["/o.app": 20]
    #expect(search.suggestions("no").map(\.name) == ["Notion", "Notes"])
  }
}
