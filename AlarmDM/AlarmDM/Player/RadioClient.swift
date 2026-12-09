//
//  RadioClient.swift
//  AlarmDM
//
//  The FM Online Radio on the local network: an ESP32 that fetches a stream
//  itself. The app hands one over and the phone can then be locked, or put
//  down, or carried out of the flat - which is the whole point of it, and the
//  one thing AirPlay cannot do.
//
//  Info.plist, without which none of this works:
//
//    NSLocalNetworkUsageDescription
//        iOS 14 and later refuse the local network without it, and the refusal
//        looks exactly like the radio being switched off.
//
//    NSAppTransportSecurity / NSAllowsLocalNetworking = YES
//        The radio speaks http. It has no certificate and cannot have one.
//
//  Two types, kept together on purpose: the project lists its files by hand,
//  so a file of its own is a change to the project rather than to the code.
//  RadioClient is the wire; RadioCaster is what the app presses.
//

import Combine
import Foundation
import SwiftUI
import UIKit

// MARK: - The wire

/// A few requests to one box on the local network.
///
/// A value rather than an object: there is no connection to hold open, nothing
/// worth keeping between calls, and the address changes the moment somebody
/// types a different one into settings.
struct RadioClient: Sendable {

    /// What the radio says it is doing.
    struct Status: Decodable, Sendable {
        /// Index into the radio's own station list, or -1 when it is playing
        /// something the app sent it.
        let current: Int
        let custom: Bool
        let name: String
        let url: String
        /// ICY metadata from the stream - the song, usually. Often empty.
        let title: String
        let volume: Int
        let wifi: String
        let rssi: Int

        /// How far into the file it has got, and how long the file is. Both
        /// are zero for a live station, which has neither. Optional because a
        /// radio running older firmware does not send them at all, and a
        /// missing field must not make the whole reply unreadable.
        let pos: Int?
        let duration: Int?
    }

    private struct Acknowledgement: Decodable {
        let ok: Bool
        let error: String?
    }

    enum RadioError: LocalizedError {
        /// It answered, and said no.
        case rejected(String)
        /// It answered with something other than 200.
        case http(Int)
        /// It answered with something that is not the JSON we expect, which in
        /// practice means a router page, a captive portal, or another device
        /// altogether at that address.
        case unreadable

        var errorDescription: String? {
            switch self {
            case .rejected(let message):
                return message
            case .http(let code):
                return String(localized: "Radio je odgovorio greškom \(code).")
            case .unreadable:
                return String(localized: "Odgovor ne izgleda kao da dolazi od radija.")
            }
        }
    }

    /// What the field in settings is prefilled with. mDNS is fine on a home
    /// network and fails on plenty of others - guest networks, client
    /// isolation, some mesh setups - which is why an address can be typed in.
    static let defaultAddress = "fmradio.local"

    var baseURL = URL(string: "http://\(RadioClient.defaultAddress)")!

    /// Short on purpose. A radio that is switched off does not refuse the
    /// connection, it simply never answers, and the default minute is a minute
    /// of spinner for something that is never coming.
    var timeout: TimeInterval = 5

    var session: URLSession = .shared

    /// Hand a stream over. The radio fetches it from here on, starting at
    /// `position` seconds in - which it works out itself, from the bitrate it
    /// is decoding and where the audio data begins. An estimate made here,
    /// from the length the feed declares, would be wrong by however large the
    /// ID3 tag is and by however much a variable bitrate wanders.
    func play(streamURL: URL, name: String, startingAt position: TimeInterval = 0) async throws {
        var fields = ["url": streamURL.absoluteString, "name": name]
        if position >= 1 {
            fields["pos"] = String(Int(position))
        }
        try await post("api/playurl", fields)
    }

    /// Stop the sound without the radio forgetting where it is. Idempotent,
    /// and so is `resume`: a request over a network is the kind of thing that
    /// gets repeated, and a repeated toggle does the opposite of what was
    /// asked for.
    func pause() async throws {
        try await post("api/pause", [:])
    }

    func resume() async throws {
        try await post("api/resume", [:])
    }

    /// Play a station from the list stored on the radio. Zero-based.
    func playStation(at index: Int) async throws {
        try await post("api/play", ["i": String(index)])
    }

    /// What it is playing now. Also the cheapest way to ask whether it is
    /// there at all.
    func status() async throws -> Status {
        var request = URLRequest(url: baseURL.appending(path: "api/status"))
        request.timeoutInterval = timeout

        let (data, response) = try await session.data(for: request)
        try Self.check(response)

        do {
            return try JSONDecoder().decode(Status.self, from: data)
        } catch {
            throw RadioError.unreadable
        }
    }

    // MARK: Private

    private func post(_ path: String, _ fields: [String: String]) async throws {
        var request = URLRequest(url: baseURL.appending(path: path))
        request.httpMethod = "POST"
        request.timeoutInterval = timeout
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = Self.formEncode(fields).data(using: .utf8)

        let (data, response) = try await session.data(for: request)
        try Self.check(response)

        let acknowledgement: Acknowledgement
        do {
            acknowledgement = try JSONDecoder().decode(Acknowledgement.self, from: data)
        } catch {
            throw RadioError.unreadable
        }

        if !acknowledgement.ok {
            throw RadioError.rejected(acknowledgement.error
                ?? String(localized: "Radio je odbio zahtev."))
        }
    }

    /// Anything other than a 200 with a JSON body is usually not the radio
    /// answering at that address.
    private static func check(_ response: URLResponse) throws {
        guard let http = response as? HTTPURLResponse else { return }
        guard http.statusCode == 200 else { throw RadioError.http(http.statusCode) }
    }

    /// Strict percent encoding, by hand.
    ///
    /// `+`, `&`, `=` and `?` occur in stream URLs and all four are separators
    /// in a form body, so every one has to be escaped or the radio reads a
    /// truncated URL and plays nothing. `URLComponents.queryItems` leaves `+`
    /// alone, which is exactly the one that silently becomes a space on the
    /// other side.
    private static func formEncode(_ fields: [String: String]) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")

        return fields
            .map { key, value in
                "\(key)=\(value.addingPercentEncoding(withAllowedCharacters: allowed) ?? "")"
            }
            .joined(separator: "&")
    }
}

// MARK: - What the app presses

/// Sending what is playing to the radio, and saying so when it does not work.
///
/// Shared rather than owned by a screen: the press comes from the player on
/// one screen and from an episode's context menu on another, and the answer -
/// usually a failure worth reading - has to reach whoever is looking.
/// Not main-actor-isolated, deliberately. The press arrives from a SwiftUI
/// closure on one side and from PlayerViewModel - which is not isolated
/// either - on the other, and an isolated method would have to be awaited
/// from both, which neither of them can do. What actually needs the main
/// thread is the published state, and that is put there by hand below.
final class RadioCaster: ObservableObject {

    static let shared = RadioCaster()

    /// What the radio was last told to play, this session. Not a reading of
    /// the radio, which is on a network and can be unplugged without telling
    /// anyone, but enough for the button to show that the handover happened.
    @Published private(set) var sent: String?

    @Published private(set) var isSending = false

    /// A failure worth putting in front of someone. Set here, presented once
    /// by RootView, cleared when it is acknowledged. Written on the main
    /// thread: `send` is only ever reached from a press.
    ///
    /// Only failures. Success announces itself: the radio starts playing in
    /// the room and the phone goes quiet, and an alert saying so would be one
    /// more thing to dismiss every time.
    @Published var failure: String?

    private let settings: AppSettings
    private let engine: PlaybackEngineType
    private let episodes: PodcastRepository
    private let defaults: UserDefaults

    /// The handover outlives the app. An episode runs for hours and the radio
    /// goes on playing it whether or not anything here is open - so what was
    /// handed over is written down, and checked against the radio on the next
    /// launch. Not a preference, so not in AppSettings: it is where a listen
    /// currently is, the same kind of thing as the player's own restore slot.
    private enum Remembered {
        static let url = "radioHandedOverURL"
        static let episode = "radioHandedOverEpisode"
    }

    /// The episode the radio is playing on our behalf, while it still is.
    /// Only episodes: the live stream has no position to follow.
    private var following: Podcast?
    private var asking: Timer?
    private var unanswered = 0

    /// What the radio was last handed, of whatever kind. Kept past the end of
    /// following, because this is what decides whether playing something here
    /// is taking that very thing back - and because the button reads it to
    /// know which of its two jobs it has.
    @Published private(set) var handedOver: URL?

    private var cancellables = Set<AnyCancellable>()

    /// Bumped whenever access to the radio changes.
    ///
    /// The getter below checks the flag when it hands out a client, which is
    /// the moment an operation starts - and an operation is a request, an
    /// await, and then a decision made on the answer. Access can go away in
    /// the middle of that, and the Task is holding its own client by then. So
    /// everything that waits reads this before it acts: an answer from before
    /// a revocation moves nothing, and switching the flag off and straight
    /// back on does not revive whatever was in the air in between.
    private var access = 0
    private var sending: Task<Void, Never>?
    private var takingBack: Task<Void, Never>?
    private var polling: Task<Void, Never>?

    /// Whether an operation that began at `generation` may still act. Read on
    /// the main queue, which is the only place `access` changes.
    private func mayContinue(_ generation: Int) -> Bool {
        generation == access && FeatureFlags.shared.radio
    }

    init(settings: AppSettings = .shared,
         engine: PlaybackEngineType = PlaybackEngine.shared,
         episodes: PodcastRepository = .shared,
         defaults: UserDefaults = .standard) {
        self.settings = settings
        self.engine = engine
        self.episodes = episodes
        self.defaults = defaults

        // Handing an episode over is usually followed by putting the phone
        // down, and a timer in a suspended app does not fire - so the first
        // thing that happens on coming back is asking the radio where it got
        // to. Observed here rather than on a screen: the listening has to be
        // written down whether or not anyone is looking at the app.
        NotificationCenter.default.addObserver(
            forName: UIApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.askWhereItGot()
        }

        // Playing here again is the other half of the handover, and until now
        // only the first half existed: the phone took it back and the radio
        // carried on, two copies of the same show a second apart in one room.
        engine.isPlayingPublisher
            .removeDuplicates()
            .filter { $0 }
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.takeBackIfItIsOurs() }
            .store(in: &cancellables)

        // Losing the flag has to stop what is already in motion. Everything
        // else goes through `client` and simply stops answering, but a timer
        // started before the flag went away would go on firing, and a player
        // already on screen observes this object and not the flags - so it
        // would keep a button that can no longer do anything. The handover
        // itself is left on the books: the radio is still playing what it was
        // given, and this is not the way to silence it.
        FeatureFlags.shared.$radio
            .removeDuplicates()
            .dropFirst()
            .filter { !$0 }
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self else { return }
                AppLog.write(.radio, "the radio is no longer this install's, stopping")
                self.access += 1
                self.sending?.cancel()
                self.takingBack?.cancel()
                self.polling?.cancel()
                self.isSending = false
                self.objectWillChange.send()
                self.stopFollowing()
            }
            .store(in: &cancellables)
    }

    /// Whether to show anything about a radio at all: this install has to be
    /// one the backend says the radio is for, and there has to be an address
    /// to send to.
    ///
    /// There is one of these radios in the world. Everybody else gets a
    /// button whose only possible outcome is an error, which is worse than no
    /// button - so the flag is checked here rather than at each of the three
    /// places that draw a control, and nothing can be reached past it.
    var isConfigured: Bool { client != nil }

    /// Accepts `fmradio.local`, `192.168.1.81` and `http://192.168.1.81:8080`
    /// alike, because all three are what somebody types.
    static func url(from address: String) -> URL? {
        let trimmed = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let text = trimmed.contains("://") ? trimmed : "http://\(trimmed)"
        guard let url = URL(string: text), let host = url.host, !host.isEmpty else { return nil }
        return url
    }

    private var client: RadioClient? {
        // The flag here rather than at each caller: sending, checking, taking
        // back and asking where it got to all come through this, so one line
        // stops every one of them the moment access goes away - a timer that
        // was already running included.
        guard FeatureFlags.shared.radio,
              let url = Self.url(from: settings.radioAddress) else { return nil }
        var client = RadioClient()
        client.baseURL = url
        return client
    }

    func send(_ podcast: Podcast) {
        send(.podcast(podcast))
    }

    /// Pick up a handover left running by an earlier launch.
    ///
    /// Called once at startup, from the app delegate rather than from a
    /// screen: an episode handed to the radio goes on playing while the app is
    /// closed, and how far it got has to be written down whether or not
    /// anybody opens the player afterwards.
    ///
    /// Nothing is believed until the radio confirms it. It may have been
    /// switched off, switched to one of its own stations, handed something
    /// else by another phone, or be on a network this one cannot reach.
    func start() {
        guard let remembered = defaults.string(forKey: Remembered.url),
              let url = URL(string: remembered),
              isConfigured,
              let client else {
            forgetHandover()
            return
        }

        Task { [weak self] in
            guard let status = try? await client.status(),
                  status.custom,
                  status.url == url.absoluteString else {
                DispatchQueue.main.async { self?.forgetHandover() }
                return
            }
            DispatchQueue.main.async { self?.resumeFollowing(url, status: status) }
        }
    }

    private func resumeFollowing(_ url: URL, status: RadioClient.Status) {
        let episode = defaults.string(forKey: Remembered.episode)
            .flatMap(UUID.init(uuidString:))
            .flatMap { episodes.podcast(with: $0) }

        AppLog.write(.radio, "the radio is still playing \(status.name), following it again")

        handedOver = url
        sent = status.name

        // The live stream, which has no position - or an episode this device
        // has never cached, which there is nothing to write a position onto.
        guard let episode else { return }
        follow(.podcast(episode), at: url)
        note(status, for: episode, sentTo: url)
    }

    /// Whether this very thing is what the radio is playing. Asked by the
    /// player, so its button knows which of its two jobs it has: a handover
    /// made from a list leaves the radio holding something the open player may
    /// know nothing about, and offering to bring that back from here would
    /// swap the episode under somebody's thumb.
    func holds(_ source: PlaybackSource) -> Bool {
        guard let handed = handedOver else { return false }
        return Self.stream(for: source) == handed
    }

    /// Hand the current audio to the radio.
    ///
    /// An episode starts at its beginning: the radio fetches the file itself
    /// and has nowhere to be told where to start, so a listen handed over
    /// halfway begins again. Where the listen got to is still written down
    /// here, because pausing is what records it.
    func send(_ source: PlaybackSource) {
        guard let client else {
            failure = String(localized: "Adresa radija nije podešena.")
            return
        }
        guard let stream = Self.stream(for: source) else {
            failure = String(localized: "Ova epizoda nema adresu koju radio može da otvori.")
            return
        }

        let name = source.title
        let position = startPosition(for: source)
        let generation = access
        isSending = true

        sending?.cancel()
        sending = Task { [weak self] in
            do {
                try await client.play(streamURL: stream, name: name, startingAt: position)
                AppLog.write(.radio, "sent \(name) to \(client.baseURL.absoluteString)")
                DispatchQueue.main.async {
                    // A handover that landed after access went away must not
                    // pause what is playing here or start a timer: as far as
                    // this install is concerned the radio no longer exists.
                    guard let self, self.mayContinue(generation) else { return }
                    self.sent = name
                    self.isSending = false
                    // A handover, not a second copy: the same show a second
                    // apart in one room is worse than either alone. Paused
                    // rather than stopped, so the bar stays and it can be
                    // taken back.
                    self.pauseHere()
                    self.follow(source, at: stream)
                }
            } catch {
                AppLog.write(.radio, "sending \(name) to \(client.baseURL.absoluteString) failed: \(error.localizedDescription)")
                DispatchQueue.main.async {
                    guard let self, self.mayContinue(generation) else { return }
                    self.failure = error.localizedDescription
                    self.isSending = false
                }
            }
        }
    }

    /// Whether the address answers, for the button in settings. Returns what
    /// the radio calls itself, so a reply from the wrong device on the network
    /// is recognisable as one.
    func check() async -> Result<RadioClient.Status, Error> {
        guard let client else {
            return .failure(RadioClient.RadioError.rejected(
                String(localized: "Adresa radija nije podešena.")))
        }
        do {
            return .success(try await client.status())
        } catch {
            return .failure(error)
        }
    }

    /// Where the handover should pick up.
    ///
    /// What the engine stands at beats what is written down: the record is
    /// updated when playback pauses, so until then it is however many seconds
    /// behind. For an episode sent from a list, which nothing here is
    /// playing, the stored resume position is all there is - and it is nil
    /// for an episode never started or already finished, which both mean the
    /// beginning.
    private func startPosition(for source: PlaybackSource) -> TimeInterval {
        guard case .podcast(let podcast) = source else { return 0 }

        if let open = engine.source?.podcast, open.id == podcast.id, engine.currentTime > 1 {
            return engine.currentTime
        }
        return podcast.resumePosition ?? 0
    }

    // MARK: - Following what the radio does with it

    /// Ask every so often how far the radio has got, and write it down as if
    /// the listening had happened here - which, as far as anyone in the room
    /// is concerned, it did. It goes into the same row the player writes, so
    /// it reaches the other devices through iCloud and the episode resumes in
    /// the right place wherever it is opened next.
    private func follow(_ source: PlaybackSource, at url: URL) {
        // A handover that was in flight when access went away lands here, and
        // would otherwise start a timer the revocation came too early to stop.
        guard FeatureFlags.shared.radio else { return }

        handedOver = url
        defaults.set(url.absoluteString, forKey: Remembered.url)
        defaults.set(source.podcast?.id.uuidString, forKey: Remembered.episode)

        guard case .podcast(let podcast) = source else {
            // The live stream has no position, so there is nothing to ask
            // about - but it is still what the radio was handed.
            stopFollowing()
            return
        }

        following = podcast
        unanswered = 0

        asking?.invalidate()
        // Twenty seconds: close enough that nothing worth keeping is lost if
        // the radio is switched off, and far enough apart to be nothing on a
        // local network.
        asking = Timer.scheduledTimer(withTimeInterval: 20, repeats: true) { [weak self] _ in
            self?.askWhereItGot()
        }
    }

    /// Stops asking. Deliberately leaves `handedOver` alone: the radio is
    /// still playing what it was given, and taking it back has to keep
    /// working after the asking has stopped.
    private func stopFollowing() {
        asking?.invalidate()
        asking = nil
        following = nil
        unanswered = 0
    }

    /// Playing here what the radio was handed is taking it back, so the radio
    /// is told to stop. Anything else playing here is a different listen and
    /// the radio keeps what it has - somebody may be hearing it in the next
    /// room, and silencing that would be the rudest possible reading of
    /// pressing play on a phone.
    private func takeBackIfItIsOurs() {
        guard let handed = handedOver,
              let here = engine.source,
              Self.stream(for: here) == handed else { return }

        AppLog.write(.radio, "playing here again, asking the radio to stop")
        takeBack(resumingHere: false)
    }

    /// Bring it back to the phone. The radio stops, and what it was playing
    /// carries on here from where the radio got to.
    ///
    /// Always playing, whether or not the radio was paused when the button was
    /// pressed. The button means "the sound comes back to me", the same way
    /// choosing a speaker in AirPlay means the sound goes there - and handing
    /// something back silently looks like the button did nothing.
    func takeBack() {
        takeBack(resumingHere: true)
    }

    /// `resumingHere` is false when playback here has already started - the
    /// person pressed play, which is what brought us here - and all that is
    /// left to do is stop the radio and land on the second it reached.
    private func takeBack(resumingHere: Bool) {
        guard let url = handedOver, let client else { return }
        let episode = following

        // Cleared first and synchronously: starting playback below publishes
        // straight back into takeBackIfItIsOurs, and a handover still on the
        // books would send it round again.
        forgetHandover()
        let generation = access
        isSending = true

        takingBack?.cancel()
        takingBack = Task { [weak self] in
            // Asked for now rather than read from the row: the recorded
            // position lags by up to one asking interval, and coming back
            // twenty seconds behind is the kind of small wrongness nobody can
            // explain afterwards.
            let position = await Self.positionOnTheRadio(client, handedTo: url)

            // Access can go away while that answer is on its way, and the next
            // line is a command to the radio. Cancellation is what carries the
            // revocation into a Task already holding its own client.
            guard !Task.isCancelled else { return }

            do {
                try await client.pause()
            } catch {
                AppLog.write(.radio, "the radio would not stop: \(error.localizedDescription)")
            }

            DispatchQueue.main.async {
                guard let self, self.mayContinue(generation) else { return }
                self.isSending = false
                self.carryOnHere(episode, at: position, url: url, fromTheStart: resumingHere)
            }
        }
    }

    private static func positionOnTheRadio(_ client: RadioClient, handedTo url: URL) async -> TimeInterval? {
        guard let status = try? await client.status(),
              status.custom,
              status.url == url.absoluteString,
              let seconds = status.pos,
              seconds > 0 else { return nil }
        return TimeInterval(seconds)
    }

    private func carryOnHere(_ episode: Podcast?,
                             at position: TimeInterval?,
                             url: URL,
                             fromTheStart: Bool) {
        guard let episode else {
            // The live stream: nowhere to land, it is wherever it is now.
            if fromTheStart { engine.play(.radio(url: url), startingAt: nil) }
            return
        }

        if fromTheStart {
            engine.play(.podcast(episode), startingAt: position ?? episode.resumePosition)
        } else if let position {
            // Already playing, from wherever it was paused when it was handed
            // over. moveByHand because a person did listen to those minutes -
            // they were just coming out of a different box.
            engine.moveByHand(to: position)
        }

        if let position {
            episodes.recordProgress(
                position: position,
                hasFinished: episode.hasReachedEnd(at: position),
                for: episode.id
            )
        }
    }

    private func forgetHandover() {
        handedOver = nil
        sent = nil
        defaults.removeObject(forKey: Remembered.url)
        defaults.removeObject(forKey: Remembered.episode)
        stopFollowing()
    }

    private func askWhereItGot() {
        guard let episode = following, let url = handedOver, let client else { return }

        // Playing the SAME thing here means the phone has taken it back and
        // its own recorder owns the position: two writers for one episode is
        // how a listen ends up jumping backwards. Playing something else is a
        // different listen in a different place - headphones here, the radio
        // in the next room - and what the radio is doing goes on being written
        // down. takeBackIfItIsOurs normally gets there first; this is what
        // holds if it ever does not.
        if let here = engine.source,
           Self.stream(for: here) == url,
           engine.isPlaying || engine.isBuffering {
            AppLog.write(.radio, "playing the same thing here, no longer following the radio")
            stopFollowing()
            return
        }

        let generation = access
        polling?.cancel()
        polling = Task { [weak self] in
            do {
                let status = try await client.status()
                guard !Task.isCancelled else { return }
                DispatchQueue.main.async {
                    // A position answered before access went away is not ours
                    // to write down afterwards.
                    guard let self, self.mayContinue(generation) else { return }
                    self.note(status, for: episode, sentTo: url)
                }
            } catch {
                guard !Task.isCancelled else { return }
                DispatchQueue.main.async {
                    guard let self, self.mayContinue(generation) else { return }
                    self.noteNoAnswer(error)
                }
            }
        }
    }

    private func note(_ status: RadioClient.Status, for episode: Podcast, sentTo url: URL) {
        unanswered = 0

        // It has moved on - a station from its own list, or something sent to
        // it from elsewhere. Not ours to write down any more.
        guard status.custom, status.url == url.absoluteString else {
            AppLog.write(.radio, "radio moved on to \(status.name), no longer following")
            forgetHandover()
            return
        }

        // Nothing to write: a live stream has no position, and firmware older
        // than this feature sends no field at all.
        guard let seconds = status.pos, seconds > 0 else { return }

        let position = TimeInterval(seconds)
        let length = status.duration.flatMap { $0 > 0 ? TimeInterval($0) : nil }
        episodes.recordProgress(
            position: position,
            hasFinished: episode.hasReachedEnd(at: position, duration: length),
            for: episode.id
        )
        AppLog.write(.radio, "radio is \(seconds)s into \(episode.title)")
    }

    /// Unplugged, carried out of range, or the network went. Three in a row is
    /// a minute of silence, which is long enough to stop asking.
    private func noteNoAnswer(_ error: Error) {
        unanswered += 1
        AppLog.write(.radio, "radio did not answer (\(unanswered)): \(error.localizedDescription)")
        if unanswered >= 3 { stopFollowing() }
    }

    /// Pause, unconditionally, rather than toggling on isPlaying.
    ///
    /// toggle() is not a pause: reached while the engine reports anything
    /// other than playing - mid-buffer, between the asking and the answer -
    /// it starts playing instead, and the handover then leaves both the phone
    /// and the radio going. pause() on an engine that is already quiet does
    /// nothing, which is the behaviour this wants.
    private func pauseHere() {
        AppLog.write(.radio, "pausing here, engine was playing: \(engine.isPlaying)")
        engine.pause()
    }

    /// What the radio can fetch for itself. A downloaded episode is a file on
    /// this device and means nothing over there, so what goes across is the
    /// address it was downloaded from - the radio has the same internet this
    /// phone does.
    private static func stream(for source: PlaybackSource) -> URL? {
        switch source {
        case .radio(let url):
            return url
        case .podcast(let podcast):
            return URL(string: podcast.podcastUrl)
        }
    }
}
