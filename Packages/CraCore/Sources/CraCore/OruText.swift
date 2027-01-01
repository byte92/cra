/// Fork-only controls follow the running app language, including a language override.
public enum OruText {
    public static func pick(_ chinese: String, _ english: String) -> String {
        L10n.language.hasPrefix("zh") ? chinese : english
    }
}
