import Foundation

/// 界面文字：中文和英文写在一起，T("中文", "English")。加新文字时两种都要写。
/// 只给模型看的提示词、测试输出不用翻。
enum Lang {
    /// 设置里的 language：system 跟随系统，zh 或 en 固定
    static private(set) var en = read()
    /// 让系统图标里的字（比如提词器的「大」「小」）也跟着换
    static var locale: Locale { Locale(identifier: en ? "en" : "zh-Hans") }
    static func reload() { en = read() }
    private static func read() -> Bool {
        switch Pref.d.string(forKey: "language") {
        case "zh": false
        case "en": true
        default: !(Locale.preferredLanguages.first ?? "en").hasPrefix("zh")
        }
    }
}
func T(_ zh: @autoclosure () -> String, _ en: @autoclosure () -> String) -> String { Lang.en ? en() : zh() }
