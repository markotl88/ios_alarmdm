import Combine
import SwiftUI
import UIKit
import UserNotifications
import FirebaseCore
import FirebaseMessaging

/// Where a push may send the browser.
///
/// A payload arrives from the network and is not a trusted source, so the app
/// opens what is on this list and nothing else - a `url` field must not be
/// able to point the phone at an arbitrary page.
private let pushLinkHosts = ["patreon.com", "www.patreon.com"]

/// The `url` field of a payload, when it is one of ours.
private func pushLink(in info: [AnyHashable: Any]) -> URL? {
    guard let string = info["url"] as? String,
          let url = URL(string: string),
          url.scheme == "https",
          let host = url.host?.lowercased(),
          pushLinkHosts.contains(host) else { return nil }
    return url
}

/// Owns permission, the APNs/FCM bridge, and both subscriptions. A notification
/// must never start playback: tapping an episode opens its show's episode list.
@MainActor
final class PushNotifications: NSObject, ObservableObject, MessagingDelegate, UNUserNotificationCenterDelegate {
    static let shared = PushNotifications()
    struct Destination: Identifiable {
        let id = UUID()
        let show: Show
    }
    @Published private(set) var announcements = UserDefaults.standard.bool(forKey: "push.announcements")
    @Published private(set) var episodes = UserDefaults.standard.bool(forKey: "push.episodes")
    @Published private(set) var denied = false
    @Published private(set) var busy = false
    @Published private(set) var failure: String?
    @Published var destination: Destination?

    #if DEBUG
    /// This device's FCM registration token, so a test push can be sent to
    /// this phone and nothing else. A topic reaches every install subscribed
    /// to it; `ios_dev_*` is only "just me" for as long as that happens to be
    /// true. Debug only - a release build has no reason to carry its own
    /// delivery address around in the UI.
    @Published private(set) var token: String?
    #endif
    private var allowed = false
    /// APNs has handed over a token. Nothing may ask FCM for one before
    /// that - see synchronize().
    private var hasAPNsToken = false
    private var syncing = false
    private var needsSync = false
    private var observer: NSObjectProtocol?
    private var flagChange: AnyCancellable?

    /// Whether this install is offered notifications at all - see FeatureFlags.
    ///
    /// Kept apart from what the person asked for, and deliberately not folded
    /// into it: a flag taken away has to unsubscribe and stop registering, but
    /// it must not forget that a switch was on. Handing the feature back should
    /// hand it back as it was, not as new. Hiding the section was never enough
    /// on its own - a subscription outlives the row that made it, and the one
    /// thing worse than no switch is notifications with no switch left to turn
    /// them off.
    private var offered: Bool { FeatureFlags.shared.push }
    private var wantsAnnouncements: Bool { announcements && offered }
    private var wantsEpisodes: Bool { episodes && offered }
    private var wantsPush: Bool { wantsAnnouncements || wantsEpisodes }

    /// Whether this install is believed to hold a topic subscription, as the
    /// last completed operation left it.
    ///
    /// Persisted, because taking a subscription down has to survive being
    /// interrupted. Written before subscribing and cleared only after a clean
    /// teardown: an unsubscribe that never ran is worth retrying, and a
    /// redundant one costs one request.
    private var subscribed: Bool {
        get { UserDefaults.standard.bool(forKey: "push.subscribed") }
        set { UserDefaults.standard.set(newValue, forKey: "push.subscribed") }
    }

    /// Something is subscribed that should not be, and it is this launch's job
    /// to undo it.
    ///
    /// The whole reason this exists: with the flag off, nothing wanted an APNs
    /// token, so nothing asked for one, so FCM had no token to unsubscribe
    /// with - and an interrupted teardown was never finished. The feature
    /// looked switched off and notifications kept arriving, with no switch
    /// left anywhere to turn them off.
    private var needsTeardown: Bool { subscribed && !(wantsPush && allowed) }

    private func topic(_ kind: String) -> String {
        #if DEBUG
        return "ios_dev_\(kind)"
        #else
        return "ios_\(kind)"
        #endif
    }

    func start() {
        #if DEBUG
        let configuration = "GoogleService-Info-Development"
        #else
        let configuration = "GoogleService-Info"
        #endif
        guard let path = Bundle.main.path(forResource: configuration, ofType: "plist"),
              let options = FirebaseOptions(contentsOfFile: path) else {
            preconditionFailure("Missing Firebase configuration")
        }
        FirebaseApp.configure(options: options)
        AppLog.write(.network, "push start: \(configuration), bundle \(Bundle.main.bundleIdentifier ?? "-")")
        Messaging.messaging().delegate = self
        UNUserNotificationCenter.current().delegate = self
        observer = NotificationCenter.default.addObserver(
            forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main
        ) { _ in Task { @MainActor in await self.refresh() } }
        // The flag arrives over the network, after this has already decided
        // once. Deciding again when it lands is what makes revoking it
        // actually unsubscribe, rather than at the next launch.
        flagChange = FeatureFlags.shared.$push
            .removeDuplicates()
            .dropFirst()
            .sink { _ in Task { @MainActor in await self.refresh() } }
        Task { await refresh() }
    }

    func refresh() async {
        let status = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
        allowed = status == .authorized || status == .provisional || status == .ephemeral
        denied = status == .denied
        // Every decision this makes, in one line. Silence used to be the
        // answer to three different questions - never asked, asked and
        // refused, asked and still waiting - and they want different fixes.
        AppLog.write(.network, "push refresh: authorization \(status.rawValue), offered \(offered), "
            + "announcements \(announcements), episodes \(episodes), subscribed \(subscribed) -> "
            + ((allowed && wantsPush) ? "registering with apns"
                : needsTeardown ? "registering with apns to unsubscribe" : "not registering"))

        // Also when the feature is off and a subscription is still out there:
        // the token is what an unsubscribe travels on. Registering is not
        // unregistering - nothing here touches the APNs registration other
        // subsystems, CloudKit among them, depend on.
        if (allowed && wantsPush) || needsTeardown {
            UIApplication.shared.registerForRemoteNotifications()
        }
        synchronize()
    }

    func set(_ kind: String, enabled: Bool) async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        failure = nil
        if enabled {
            do {
                let granted = try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
                guard granted else {
                    AppLog.write(.network, "push: permission refused")
                    await refresh()
                    return
                }
            } catch {
                failure = String(localized: "Dozvola za obaveštenja nije dostupna. Pokušaj ponovo.")
                return
            }
        }
        AppLog.write(.network, "push switch: \(kind) -> \(enabled)")
        if kind == "episodes" { episodes = enabled } else { announcements = enabled }
        UserDefaults.standard.set(episodes, forKey: "push.episodes")
        UserDefaults.standard.set(announcements, forKey: "push.announcements")
        await refresh()
    }

    func register(_ token: Data) {
        // Explicit mapping is required for SwiftUI when swizzling is disabled.
        Messaging.messaging().apnsToken = token
        hasAPNsToken = true
        AppLog.write(.network, "apns token received, \(token.count) bytes")
        // A teardown needs a token as much as a subscription does, so auto-init
        // stays on while there is one to finish.
        let needsToken = (wantsPush && allowed) || needsTeardown
        Messaging.messaging().isAutoInitEnabled = needsToken
        guard needsToken else { synchronize(); return }
        Messaging.messaging().token { token, error in
            Task { @MainActor in
                if let error { self.registrationFailed(error) } else { self.noteToken(token); self.synchronize() }
            }
        }
    }

    func registrationFailed(_ error: Error? = nil) {
        // Said out loud because the alternative - FCM declining to mint a
        // token - looks the same in the console whether APNs was a moment
        // late or is never going to answer at all.
        AppLog.write(.network, "apns registration failed: \(error?.localizedDescription ?? "-")")
        failure = String(localized: "Povezivanje za obaveštenja nije uspelo. Pokušaj ponovo.")
    }

    nonisolated func messaging(_ messaging: Messaging, didReceiveRegistrationToken fcmToken: String?) {
        guard fcmToken != nil else { return }
        Task { @MainActor in
            self.noteToken(fcmToken)
            self.synchronize()
        }
    }

    /// Where a test push has to be addressed to reach this phone and no other.
    /// Written to the log as well as held for the screen, because the log is
    /// the half that can be read off a device with no cable attached.
    private func noteToken(_ value: String?) {
        guard let value, !value.isEmpty else { return }
        AppLog.write(.network, "fcm token: \(value)")
        #if DEBUG
        token = value
        #endif
    }

    private func synchronize() {
        // Reading Messaging.fcmToken is itself a request for one, and FCM
        // refuses to mint a token before an APNs token has been set:
        //
        //     [FirebaseMessaging][I-FCM002022] Declining request for FCM
        //     Token since no APNS Token specified
        //
        // Harmless in itself - registration finishes a moment later and this
        // runs again - but it is the same line APNs never answering produces,
        // so leaving it in the log costs the one signal worth having.
        guard hasAPNsToken else { return }

        needsSync = true
        guard !syncing else { return }
        syncing = true
        Task {
            defer { syncing = false }
            while needsSync {
                needsSync = false
                guard Messaging.messaging().fcmToken != nil else { continue }

                // One reading of the intent for the whole pass, operations and
                // bookkeeping alike.
                //
                // A flag or a switch can change while a subscribe is in the
                // air, and that has to schedule another pass - not rewrite
                // what this one did with an intent it never acted on. Reading
                // it twice is how a pass that subscribed both topics came to
                // record that nothing was subscribed: the next pass then
                // failed to unsubscribe, found no marker to keep, and the
                // launch after that had no reason to ask for the token an
                // unsubscribe travels on. Two remote subscriptions, and
                // nothing anywhere that knew.
                let wanted = (announcements: wantsAnnouncements && allowed,
                              episodes: wantsEpisodes && allowed)
                let wantedAny = wanted.announcements || wanted.episodes

                do {
                    // Noted before the first subscribe rather than after the
                    // last: if this throws halfway, the next launch has to
                    // assume there is something to take down.
                    if wantedAny { subscribed = true }
                    // Serial operations ensure a quick on/off cannot leave an
                    // older subscribe completing after the user's unsubscribe.
                    for (kind, enabled) in [("announcements", wanted.announcements), ("episodes", wanted.episodes)] {
                        if enabled {
                            try await Messaging.messaging().subscribe(toTopic: topic(kind))
                        } else {
                            try await Messaging.messaging().unsubscribe(fromTopic: topic(kind))
                        }
                    }
                    // Cleared by the pass that actually unsubscribed both and
                    // threw nothing. A teardown that failed keeps the marker,
                    // so the next launch tries again.
                    subscribed = wantedAny
                    Messaging.messaging().isAutoInitEnabled = wantedAny
                    failure = nil
                } catch {
                    failure = String(localized: "Podešavanja obaveštenja nisu sačuvana na serveru. Pokušaj ponovo.")
                }
            }
        }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        let kind = notification.request.content.userInfo["kind"] as? String
        Task { @MainActor in
            // Both switches, and the flag over them: one that arrives after the
            // feature was taken away is not shown.
            let asked = kind == "episode" ? self.episodes : self.announcements
            completionHandler(asked && self.offered ? [.banner, .list, .sound] : [])
        }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse, withCompletionHandler completionHandler: @escaping () -> Void) {
        let info = response.notification.request.content.userInfo
        let showName = info["showType"] as? String
        let kind = info["kind"] as? String
        // Read out here: the payload itself has no business crossing into the
        // main-actor task.
        let link = pushLink(in: info)
        Task { @MainActor in
            if kind == "episode", let showName, let show = Show(rawValue: showName) {
                self.destination = Destination(show: show)
            } else if kind == "link", let link {
                // Patreon in the browser, where the user is likely already
                // signed in, rather than a web view the app has to own.
                UIApplication.shared.open(link)
            }
            completionHandler()
        }
    }
}

struct PushNotificationSettings: View {
    @ObservedObject private var push = PushNotifications.shared
    @Environment(\.openURL) private var openURL

    var body: some View {
        Section {
            Toggle("Najave i obaveštenja", isOn: Binding(get: { push.announcements }, set: { value in
                Task { await push.set("announcements", enabled: value) }
            }))
            Toggle("Nove epizode", isOn: Binding(get: { push.episodes }, set: { value in
                Task { await push.set("episodes", enabled: value) }
            }))
            if push.denied {
                Button("Otvori podešavanja obaveštenja") {
                    if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
                }
            }
            if let failure = push.failure {
                Text(failure).font(.footnote).foregroundStyle(.secondary)
                Button("Pokušaj ponovo") { Task { await push.refresh() } }
            }
            #if DEBUG
            // Firebase Console sends a test message to one registration token.
            // Reading it off the screen beats digging it out of the log, and
            // it only appears once a switch above has actually produced one.
            if let token = push.token {
                Button {
                    UIPasteboard.general.string = token
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: "Kopiraj FCM token")
                        Text(verbatim: String(token.prefix(18)) + "…")
                            .font(.footnote.monospaced())
                            .foregroundStyle(.secondary)
                    }
                }
            }
            #endif
        } header: {
            Text("Obaveštenja")
        } footer: {
            Text("Najave i obaveštenja ekipe možeš uključiti nezavisno od obaveštenja o novim epizodama. Nove epizode su podrazumevano isključene.")
        }
        .disabled(push.busy)
        .task { await push.refresh() }
    }
}
