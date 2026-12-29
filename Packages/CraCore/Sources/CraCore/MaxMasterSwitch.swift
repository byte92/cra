import Foundation

/// The button beside "Enable Max" in Arc's Max pane. Arc keeps no switch of its own for it: the title follows how many
/// of the features are on ("Turn Off Max" with all of them, "Turn On All" with some, "Turn On Max" with none) and a
/// press sets every feature the same way.
public enum MaxMasterSwitch {
    /// Match the switches shown in the pane. The ChatGPT website shortcut participates
    /// in the original Apple controls but never grants access to a custom endpoint.
    public static func features(in settings: AppSettings, profile: MaxRemoteProfile) -> [Bool] {
        let grants = profile.features
        var states = MaxRemoteFeature.allCases.map {
            settings[keyPath: $0.setting] && (!profile.isRemote || grants.contains($0))
        }
        if !profile.isRemote { states.append(settings.chatGPTInCommandBar) }
        return states
    }

    public static func title(_ features: [Bool]) -> String {
        if !features.isEmpty, features.allSatisfy({ $0 }) { return L10n.tr("Turn Off Max") }
        return features.contains(true) ? L10n.tr("Turn On All") : L10n.tr("Turn On Max")
    }

    /// What every feature becomes when the button is pressed.
    public static func pressTurnsOn(_ features: [Bool]) -> Bool {
        features.isEmpty || !features.allSatisfy { $0 }
    }

    /// Arc fills the button in blue except when it turns Max off.
    public static func isEmphasised(_ features: [Bool]) -> Bool { pressTurnsOn(features) }

    /// What the "Enable Max" row says under its name: nothing while Apple Intelligence runs, otherwise why the button and
    /// every switch below it stay greyed. The reason stood only under the card's features, below the window's bottom
    /// edge, so the switches just looked broken (#1964).
    public static func reason(_ status: AppleIntelligenceStatus) -> String? {
        status == .available ? nil : status.explanation
    }

    /// The line under the features card: where Max runs while it can. A reason it can't is said once, at the top.
    public static func footnote(_ status: AppleIntelligenceStatus) -> String? {
        status == .available ? status.explanation : nil
    }
}
