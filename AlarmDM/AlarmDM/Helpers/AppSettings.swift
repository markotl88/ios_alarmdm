//
//  AppSettings.swift
//  AlarmDM
//
//  The few preferences that change how the app behaves. Anything cosmetic
//  belongs in the view that draws it.
//

import SwiftUI

final class AppSettings: ObservableObject {

    static let shared = AppSettings()

    private enum Key {
        static let showsPlayedEpisodes = "showsPlayedEpisodes"
        static let downloadsOverWiFiOnly = "downloadsOverWiFiOnly"
        static let suppressesUsageStatistics = "suppressesUsageStatistics"
        static let radioAddress = "radioAddress"
        static let showsInstallId = "showsInstallId"
    }

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var showsPlayedEpisodes: Bool {
        get { defaults.bool(forKey: Key.showsPlayedEpisodes) }
        set {
            objectWillChange.send()
            defaults.set(newValue, forKey: Key.showsPlayedEpisodes)
        }
    }

    var showsPlayedEpisodesBinding: Binding<Bool> {
        Binding(get: { self.showsPlayedEpisodes }, set: { self.showsPlayedEpisodes = $0 })
    }

    /// On by default. An hour of radio is a few megabytes; a back catalogue of
    /// episodes on a metered plan is real money - and the person who finds out
    /// afterwards is the one who paid for it. `object(forKey:)` rather than
    /// `bool(forKey:)`: an unset key has to read as true, not as false.
    var downloadsOverWiFiOnly: Bool {
        get { defaults.object(forKey: Key.downloadsOverWiFiOnly) as? Bool ?? true }
        set {
            objectWillChange.send()
            defaults.set(newValue, forKey: Key.downloadsOverWiFiOnly)
        }
    }

    var downloadsOverWiFiOnlyBinding: Binding<Bool> {
        Binding(
            get: { self.downloadsOverWiFiOnly },
            set: { self.downloadsOverWiFiOnly = $0 }
        )
    }

    /// Off by default, which means the counts are sent: they carry no
    /// identifier and describe nobody, and asking everyone to opt in to a
    /// count of button presses buys a worse answer and an extra screen. The
    /// switch is there for whoever would rather send nothing at all.
    var suppressesUsageStatistics: Bool {
        get { defaults.bool(forKey: Key.suppressesUsageStatistics) }
        set {
            objectWillChange.send()
            defaults.set(newValue, forKey: Key.suppressesUsageStatistics)
        }
    }

    var suppressesUsageStatisticsBinding: Binding<Bool> {
        Binding(
            get: { self.suppressesUsageStatistics },
            set: { self.suppressesUsageStatistics = $0 }
        )
    }

    /// Where the FM Online Radio answers - a hostname or an IP address.
    ///
    /// Empty by default, and empty means the app shows nothing about a radio
    /// at all. Almost nobody has one, and a button whose only possible
    /// outcome is an error is worse than no button. Typing an address is what
    /// turns the feature on; the field is prefilled with the name the radio
    /// announces itself under.
    var radioAddress: String {
        get { defaults.string(forKey: Key.radioAddress) ?? "" }
        set {
            objectWillChange.send()
            defaults.set(newValue, forKey: Key.radioAddress)
        }
    }

    var radioAddressBinding: Binding<String> {
        Binding(get: { self.radioAddress }, set: { self.radioAddress = $0 })
    }

    /// Whether this install's id is shown. Off until somebody goes looking for
    /// it - see the version row in SettingsView.
    ///
    /// All it reveals is a UUID, which is useless to whoever reads it: it does
    /// something only once it is in the list on the backend. It used to reveal
    /// the radio as well, and no longer does - the radio is one person's own
    /// hardware, and a gesture anybody can perform is not a way to keep it
    /// that way. Stays on once found, so it survives a restart.
    var showsInstallId: Bool {
        get { defaults.bool(forKey: Key.showsInstallId) }
        set {
            objectWillChange.send()
            defaults.set(newValue, forKey: Key.showsInstallId)
        }
    }
}
