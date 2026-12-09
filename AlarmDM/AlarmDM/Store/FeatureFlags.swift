//
//  FeatureFlags.swift
//  AlarmDM
//
//  Which features this install gets, decided by the backend rather than by the
//  build.
//

import Combine
import Foundation
import UIKit

/// Two features that ship dark and are turned on per device: notifications and
/// the radio on the local network.
///
/// Not an experiment - nothing is randomised and nothing is measured. The
/// backend keeps a list of install ids (see getFlags) and this asks it what
/// this phone may see. That is what makes it possible to give notifications to
/// everybody later without another release, and to keep the radio to the one
/// person who owns one.
///
/// The id is a UUID this app makes up on first launch and keeps in
/// UserDefaults. Not the IDFA, not the device id, not the FCM token: nothing
/// that identifies a person or survives a reinstall, and nothing that is of
/// any use anywhere else.
///
/// Everything is off until the server says otherwise, and a failure to ask
/// leaves the last answer in place. A first launch with no network is
/// therefore the app exactly as it shipped, which is the right way round: a
/// feature nobody can see is a disappointment, a feature that appears and then
/// breaks is a bug report.
///
/// Not isolated to the main actor, so RadioCaster can ask whether the radio is
/// meant for this install without hopping - the same shape AppSettings has.
/// Everything published is written on main; `installId` never changes.
final class FeatureFlags: ObservableObject {

    static let shared = FeatureFlags()

    /// Notification settings are shown at all.
    @Published private(set) var push: Bool
    /// The radio section in settings, and the handover button in the player.
    @Published private(set) var radio: Bool
    /// Which group the backend says this install is in. Nothing branches on it;
    /// it is here so the hidden row in settings can show that enrolling worked.
    @Published private(set) var cohort: String?

    /// This install's anonymous id - what to put in the list to enroll a phone.
    let installId: String

    private let service: PodcastServiceProtocol
    private let defaults: UserDefaults
    private var observer: NSObjectProtocol?

    private enum Key {
        static let installId = "installId"
        static let push = "flag.push"
        static let radio = "flag.radio"
        static let cohort = "flag.cohort"
    }

    init(service: PodcastServiceProtocol = PodcastService(),
         defaults: UserDefaults = .standard) {
        self.service = service
        self.defaults = defaults

        if let existing = defaults.string(forKey: Key.installId) {
            installId = existing
        } else {
            installId = UUID().uuidString.lowercased()
            defaults.set(installId, forKey: Key.installId)
        }

        // Kept between launches, so a phone that has been told once does not
        // lose a feature every time it opens without a network.
        push = defaults.bool(forKey: Key.push)
        radio = defaults.bool(forKey: Key.radio)
        cohort = defaults.string(forKey: Key.cohort)
    }

    func start() {
        refresh()
        // Also on the way back in: enrolling a device should take effect
        // without having to kill the app, and this is the moment somebody
        // testing it will be looking at the screen.
        observer = NotificationCenter.default.addObserver(
            forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.refresh() }
    }

    func refresh() {
        service.getFlags(installId: installId) { [weak self] result in
            guard case .success(let response) = result else { return }
            DispatchQueue.main.async { self?.apply(response) }
        }
    }

    private func apply(_ response: FeatureFlagsResponse) {
        // An absent flag is off, not unchanged: a feature taken away on the
        // server has to go away on the phone too, or it can never be taken
        // back once given.
        let push = response.flags.push ?? false
        let radio = response.flags.radio ?? false

        defaults.set(push, forKey: Key.push)
        defaults.set(radio, forKey: Key.radio)
        // Only on a change: every return to the foreground asks again, and a
        // redraw of the settings list for an answer that said the same thing
        // is a redraw for nothing.
        if cohort != response.cohort {
            defaults.set(response.cohort, forKey: Key.cohort)
            cohort = response.cohort
        }

        guard push != self.push || radio != self.radio else { return }

        AppLog.write(.network, "flags: \(response.cohort ?? "?") push \(push), radio \(radio)")
        self.push = push
        self.radio = radio
    }
}
