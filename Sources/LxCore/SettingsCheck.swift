import Foundation

/// Why a value typed into a settings editor cannot be saved, worded for the row that says so.
public struct SettingProblem: Error, Equatable, Sendable {
  public var message: String

  public init(_ message: String) { self.message = message }
}

/// The checks behind the settings editors, run as you type, before anything is written.
/// `config` is the file as it is now; nil when it cannot be read, which skips clash checks.
public enum SettingsCheck {
  /// A quicklink keyword: one word, not another quicklink's. `editing` is the keyword of the
  /// quicklink being changed, which may keep its own.
  public static func quicklinkKeyword(
    _ text: String, in config: Config?, editing old: String? = nil
  ) -> Result<String, SettingProblem> {
    let keyword = text.trimmingCharacters(in: .whitespaces)
    if keyword.isEmpty { return .failure(SettingProblem("type a keyword")) }
    if keyword.contains(" ") { return .failure(SettingProblem("a keyword is one word")) }
    if keyword != old, config?.quicklinks.contains(where: { $0.keyword == keyword }) == true {
      return .failure(SettingProblem("\(keyword) is already a quicklink"))
    }
    return .success(keyword)
  }

  /// An alias keyword: one word, neither another alias nor a quicklink, in any case.
  /// `editing` is the keyword of the alias being changed, which may keep its own.
  public static func aliasKeyword(
    _ text: String, in config: Config?, editing old: String? = nil
  ) -> Result<String, SettingProblem> {
    let keyword = text.trimmingCharacters(in: .whitespaces)
    if keyword.isEmpty { return .failure(SettingProblem("type a keyword")) }
    if keyword.contains(" ") { return .failure(SettingProblem("an alias is one word")) }
    let lower = keyword.lowercased()
    if lower != old?.lowercased(),
      config?.aliases.contains(where: { $0.keyword.lowercased() == lower }) == true
    {
      return .failure(SettingProblem("\(keyword) is already an alias"))
    }
    if config?.quicklinks.contains(where: { $0.keyword.lowercased() == lower }) == true {
      return .failure(SettingProblem("\(keyword) is already a quicklink"))
    }
    return .success(keyword)
  }

  /// A hotkey, typed like `opt+space` or recorded, that nothing else in lx uses. `except`
  /// is the keys of the entry being changed, which may keep them.
  public static func hotkey(
    _ text: String, in config: Config?, except: String? = nil
  ) -> Result<Hotkey, SettingProblem> {
    let value = text.trimmingCharacters(in: .whitespaces)
    if value.isEmpty {
      return .failure(SettingProblem("press the keys, or type them like opt+space"))
    }
    guard let hotkey = try? Hotkey.parse(value) else {
      return .failure(SettingProblem("not a hotkey yet: \(value)"))
    }
    if let config, let owner = owner(of: hotkey, in: config, except: except) {
      return .failure(SettingProblem("\(hotkey.symbols) is already \(owner)"))
    }
    return .success(hotkey)
  }

  /// What in `config` already uses `hotkey`, apart from the entry whose keys are `except`.
  public static func owner(of hotkey: Hotkey, in config: Config, except: String?) -> String? {
    let skip = except.flatMap { try? Hotkey.parse($0) }
    var owners = [(config.launcherHotkey, "the launcher hotkey")]
    owners += config.hotkeys.map { ($0.keys, "the hotkey for \($0.target)") }
    owners += config.panelHotkeys.map { ($0.keys, "the panel hotkey for \($0.target)") }
    return owners.first { keys, _ in
      let other = try? Hotkey.parse(keys)
      return other == hotkey && other != skip
    }?.1
  }
}

extension ConfigFile {
  /// Why the file would not parse after `edit`, or nil when it would; the file is unchanged.
  public func problem(after edit: (inout ConfigFile) -> Void) -> String? {
    var file = self
    edit(&file)
    do {
      _ = try file.parse()
    } catch {
      return (error as? ConfigError)?.message ?? String(describing: error)
    }
    return nil
  }
}
