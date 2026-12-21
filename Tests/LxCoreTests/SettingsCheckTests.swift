import Testing

@testable import LxCore

@Suite struct SettingsCheckTests {
  let config = try! Config.parse(
    """
    launcher_hotkey = "opt+space"

    [quicklinks]
    gh = "https://github.com/search?q={query}"

    [hotkeys]
    "opt+t" = "Ghostty"

    [panel_hotkeys]
    "cmd+," = "lx settings"

    [aliases]
    gt = "Ghostty"
    """)

  func problem<T>(_ result: Result<T, SettingProblem>) -> String? {
    if case .failure(let problem) = result { return problem.message }
    return nil
  }

  @Test func quicklinkKeywords() throws {
    #expect(try SettingsCheck.quicklinkKeyword(" wiki ", in: config).get() == "wiki")
    #expect(problem(SettingsCheck.quicklinkKeyword(" ", in: config)) == "type a keyword")
    #expect(problem(SettingsCheck.quicklinkKeyword("a b", in: config)) == "a keyword is one word")
    #expect(
      problem(SettingsCheck.quicklinkKeyword("gh", in: config)) == "gh is already a quicklink")
    #expect(try SettingsCheck.quicklinkKeyword("gh", in: config, editing: "gh").get() == "gh")
    #expect(try SettingsCheck.quicklinkKeyword("gh", in: nil).get() == "gh")
  }

  @Test func aliasKeywordsClashInAnyCase() throws {
    #expect(try SettingsCheck.aliasKeyword("sf", in: config).get() == "sf")
    #expect(problem(SettingsCheck.aliasKeyword("a b", in: config)) == "an alias is one word")
    #expect(problem(SettingsCheck.aliasKeyword("GT", in: config)) == "GT is already an alias")
    #expect(try SettingsCheck.aliasKeyword("GT", in: config, editing: "gt").get() == "GT")
    #expect(problem(SettingsCheck.aliasKeyword("GH", in: config)) == "GH is already a quicklink")
    // Editing an alias does not let it take a quicklink's keyword.
    #expect(
      problem(SettingsCheck.aliasKeyword("gh", in: config, editing: "gh"))
        == "gh is already a quicklink")
  }

  @Test func hotkeys() throws {
    #expect(try SettingsCheck.hotkey("ctrl+opt+t", in: config).get().text == "ctrl+opt+t")
    #expect(
      problem(SettingsCheck.hotkey("", in: config))
        == "press the keys, or type them like opt+space")
    #expect(problem(SettingsCheck.hotkey("opt+", in: config)) == "not a hotkey yet: opt+")
  }

  @Test func hotkeysClashWithEveryOwner() throws {
    #expect(
      problem(SettingsCheck.hotkey(" opt+space ", in: config))
        == "⌥Space is already the launcher hotkey")
    #expect(
      problem(SettingsCheck.hotkey("opt+t", in: config)) == "⌥T is already the hotkey for Ghostty")
    #expect(
      problem(SettingsCheck.hotkey("cmd+,", in: config))
        == "⌘, is already the panel hotkey for lx settings")
    // The entry being edited may keep its keys, written either way.
    #expect(try SettingsCheck.hotkey("opt+t", in: config, except: "alt+t").get().text == "opt+t")
    #expect(try SettingsCheck.hotkey("opt+t", in: nil).get().text == "opt+t")
  }

  @Test func problemAfterAnEditLeavesTheFileAlone() {
    let file = ConfigFile("[quicklinks]\n")
    #expect(file.problem { $0.setEntry("quicklinks", "gh", "https://github.com") } == nil)
    #expect(file.problem { $0.set("search_url", .string("not a url")) } != nil)
    #expect(file.lines == ["[quicklinks]"])
  }
}
