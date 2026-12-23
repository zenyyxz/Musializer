import Foundation
import Observation
import SwiftUI

enum AccentTheme: String, CaseIterable, Identifiable, Sendable {
    case rose = "Rose"
    case ocean = "Ocean"
    case emerald = "Emerald"
    case violet = "Violet"
    case amber = "Amber"
    case mono = "Minimal"

    var id: String { rawValue }

    var color: Color {
        switch self {
        case .rose: return Color(red: 0.98, green: 0.24, blue: 0.36)
        case .ocean: return Color(red: 0.14, green: 0.58, blue: 0.98)
        case .emerald: return Color(red: 0.18, green: 0.80, blue: 0.44)
        case .violet: return Color(red: 0.62, green: 0.36, blue: 0.98)
        case .amber: return Color(red: 0.98, green: 0.64, blue: 0.14)
        case .mono: return Color(red: 0.92, green: 0.92, blue: 0.95)
        }
    }
}

enum VisualizerStyle: String, CaseIterable, Identifiable, Sendable {
    case mirror = "Cava Center"
    case bottom = "Classic Bars"
    case hidden = "Hidden"

    var id: String { rawValue }
}

enum AppearancePreference: String, CaseIterable, Identifiable, Sendable {
    case system = "System"
    case dark = "Dark"
    case light = "Light"

    var id: String { rawValue }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .dark: return .dark
        case .light: return .light
        }
    }
}

enum EQPreset: String, CaseIterable, Identifiable, Sendable {
    case flat = "Flat"
    case bassBoost = "Bass Boost"
    case lateNight = "Late Night"
    case vocal = "Vocal"
    case electronic = "Electronic"
    case rock = "Rock"
    case custom = "Custom"

    var id: String { rawValue }

    /// 5-band gains in dB: [60 Hz, 230 Hz, 910 Hz, 3.6 kHz, 12 kHz]
    var gains: [Float] {
        switch self {
        case .flat:       return [0, 0, 0, 0, 0]
        case .bassBoost:  return [6.5, 4.0, 0.0, -0.5, 0.5]
        case .lateNight:  return [3.5, 1.5, -1.5, 1.0, -2.5]
        case .vocal:      return [-2.0, 0.5, 4.5, 3.5, -1.0]
        case .electronic: return [5.5, 2.5, -1.0, 2.5, 5.0]
        case .rock:       return [4.5, 2.0, -1.5, 3.0, 4.0]
        case .custom:     return [0, 0, 0, 0, 0]
        }
    }
}

@MainActor
@Observable
final class AppSettings {
    var accentTheme: AccentTheme {
        didSet { defaults.set(accentTheme.rawValue, forKey: Keys.accentTheme) }
    }

    var matchArtworkAccent: Bool {
        didSet { defaults.set(matchArtworkAccent, forKey: Keys.matchArtworkAccent) }
    }

    var appearance: AppearancePreference {
        didSet { defaults.set(appearance.rawValue, forKey: Keys.appearance) }
    }

    var visualizerStyle: VisualizerStyle {
        didSet { defaults.set(visualizerStyle.rawValue, forKey: Keys.visualizerStyle) }
    }

    var visualizerSensitivity: Double {
        didSet { defaults.set(visualizerSensitivity, forKey: Keys.visualizerSensitivity) }
    }

    var visualizerBarCount: Int {
        didSet { defaults.set(visualizerBarCount, forKey: Keys.visualizerBarCount) }
    }

    var crossfadeDuration: Double {
        didSet { defaults.set(crossfadeDuration, forKey: Keys.crossfadeDuration) }
    }

    var eqPreset: EQPreset {
        didSet {
            defaults.set(eqPreset.rawValue, forKey: Keys.eqPreset)
            if eqPreset != .custom {
                eqGains = eqPreset.gains
            }
        }
    }

    /// 5-band gains in dB: [60 Hz, 230 Hz, 910 Hz, 3.6 kHz, 12 kHz]
    var eqGains: [Float] {
        didSet { defaults.set(eqGains, forKey: Keys.eqGains) }
    }

    var autoFetchLyricsOnline: Bool {
        didSet { defaults.set(autoFetchLyricsOnline, forKey: Keys.autoFetchLyricsOnline) }
    }

    var hapticsEnabled: Bool {
        didSet { defaults.set(hapticsEnabled, forKey: Keys.hapticsEnabled) }
    }

    var showMiniPlayerProgress: Bool {
        didSet { defaults.set(showMiniPlayerProgress, forKey: Keys.showMiniPlayerProgress) }
    }

    private let defaults = UserDefaults.standard

    private enum Keys {
        static let accentTheme = "settings.accentTheme"
        static let matchArtworkAccent = "settings.matchArtworkAccent"
        static let appearance = "settings.appearance"
        static let visualizerStyle = "settings.visualizerStyle"
        static let visualizerSensitivity = "settings.visualizerSensitivity"
        static let visualizerBarCount = "settings.visualizerBarCount"
        static let crossfadeDuration = "settings.crossfadeDuration"
        static let eqPreset = "settings.eqPreset"
        static let eqGains = "settings.eqGains"
        static let autoFetchLyricsOnline = "settings.autoFetchLyricsOnline"
        static let hapticsEnabled = "settings.hapticsEnabled"
        static let showMiniPlayerProgress = "settings.showMiniPlayerProgress"
    }

    init() {
        let d = UserDefaults.standard
        self.accentTheme = AccentTheme(rawValue: d.string(forKey: Keys.accentTheme) ?? "") ?? .rose
        self.matchArtworkAccent = (d.object(forKey: Keys.matchArtworkAccent) as? Bool) ?? true
        self.appearance = AppearancePreference(rawValue: d.string(forKey: Keys.appearance) ?? "") ?? .system
        self.visualizerStyle = VisualizerStyle(rawValue: d.string(forKey: Keys.visualizerStyle) ?? "") ?? .mirror
        self.visualizerSensitivity = (d.object(forKey: Keys.visualizerSensitivity) as? Double) ?? 1.0
        self.visualizerBarCount = (d.object(forKey: Keys.visualizerBarCount) as? Int) ?? 28
        self.crossfadeDuration = (d.object(forKey: Keys.crossfadeDuration) as? Double) ?? 0.0
        let preset = EQPreset(rawValue: d.string(forKey: Keys.eqPreset) ?? "") ?? .flat
        self.eqPreset = preset
        if let savedGains = d.array(forKey: Keys.eqGains) as? [Float], savedGains.count == 5 {
            self.eqGains = savedGains
        } else if let savedDoubles = d.array(forKey: Keys.eqGains) as? [Double], savedDoubles.count == 5 {
            self.eqGains = savedDoubles.map { Float($0) }
        } else {
            self.eqGains = preset.gains
        }
        self.autoFetchLyricsOnline = (d.object(forKey: Keys.autoFetchLyricsOnline) as? Bool) ?? true
        self.hapticsEnabled = (d.object(forKey: Keys.hapticsEnabled) as? Bool) ?? true
        self.showMiniPlayerProgress = (d.object(forKey: Keys.showMiniPlayerProgress) as? Bool) ?? true
    }

    func resetDefaults() {
        accentTheme = .rose
        matchArtworkAccent = true
        appearance = .system
        visualizerStyle = .mirror
        visualizerSensitivity = 1.0
        visualizerBarCount = 28
        crossfadeDuration = 0.0
        eqPreset = .flat
        eqGains = EQPreset.flat.gains
        autoFetchLyricsOnline = true
        hapticsEnabled = true
        showMiniPlayerProgress = true
    }
}
