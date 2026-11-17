//
//  PlaybackEngine.swift
//  AlarmDM
//
//  Single source of truth for audio playback.
//
//  Both the SwiftUI app and the CarPlay scene drive this one object, so the
//  phone and the car always show the same thing and only one AVPlayer ever
//  exists. Owns the audio session, the Now Playing info and the remote
//  command centre.
//

import Foundation
import AVFoundation
import MediaPlayer
import Combine
import UIKit

// MARK: - What is playing

enum PlaybackSource: Equatable {
    case radio(url: URL)
    case podcast(Podcast)

    /// What is playing, rather than what is known about it.
    ///
    /// Two of these can hold the same audio and still be unequal: a Podcast
    /// carries a favourite flag, a downloaded file and how far it has been
    /// listened to, and every one of those changes while the episode plays.
    /// Comparing the whole value to decide whether something is already
    /// loaded answers "no" the moment any of it is written down - and the
    /// answer to that question decides between carrying on and starting the
    /// file again from the beginning.
    var contentId: String {
        switch self {
        case .radio(let url): return url.absoluteString
        case .podcast(let podcast): return podcast.id.uuidString
        }
    }

    func isSameContent(as other: PlaybackSource?) -> Bool {
        guard let other else { return false }
        return contentId == other.contentId
    }

    var title: String {
        switch self {
        case .radio: return String(localized: "Radio uživo")
        case .podcast(let podcast): return podcast.title
        }
    }

    var subtitle: String {
        switch self {
        case .radio: return "Daško i Mlađa"
        case .podcast(let podcast):
            return podcast.subtitle.isEmpty ? podcast.show.displayName : podcast.subtitle
        }
    }

    var artworkName: String {
        switch self {
        case .radio: return "img_radio"
        case .podcast(let podcast): return podcast.show.imageName
        }
    }

    var isLive: Bool {
        if case .radio = self { return true }
        return false
    }

    var podcast: Podcast? {
        if case .podcast(let podcast) = self { return podcast }
        return nil
    }
}

// MARK: - What the station says is playing

/// A track announced by the stream itself. Shoutcast/Icecast send one string,
/// almost always "Artist - Title", and HLS streams send the same thing as timed
/// metadata - so one parser covers both.
struct LiveTrack: Equatable {
    let artist: String?
    let title: String

    var display: String {
        guard let artist, !artist.isEmpty else { return title }
        return "\(artist) – \(title)"
    }

    /// The words an encoder sends when nobody filled the tags in: the name of
    /// the field instead of its value. "14 - artist" is a file number and a
    /// placeholder, not a song, and putting it on the screen as one is worse
    /// than showing nothing - the screen already says what is playing.
    private static let placeholders: Set<String> = [
        "artist", "title", "artist - title", "unknown", "unknown artist",
        "nepoznato", "n/a", "na", "-", "--",
    ]

    /// Returns nil for anything that is not worth showing: empty strings, a URL
    /// (some encoders send the stream address), the station name on its own,
    /// which says nothing the screen is not already saying, or an untagged
    /// track announced with the field names still in it.
    init?(raw: String) {
        let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty, cleaned.count < 200 else { return nil }
        guard !cleaned.lowercased().hasPrefix("http") else { return nil }

        let stationNames = ["daskoimladja", "dasko i mladja", "daško i mlađa", "radio"]
        if stationNames.contains(cleaned.lowercased()) { return nil }
        if LiveTrack.placeholders.contains(cleaned.lowercased()) { return nil }

        if let separator = cleaned.range(of: " - ") ?? cleaned.range(of: " – ") {
            let artist = String(cleaned[..<separator.lowerBound]).trimmingCharacters(in: .whitespaces)
            let title = String(cleaned[separator.upperBound...]).trimmingCharacters(in: .whitespaces)

            // Either half being a placeholder condemns the whole announcement:
            // whichever side the real value was meant to be on, it is not
            // there, and the half that is left is a number or a station name.
            if LiveTrack.placeholders.contains(artist.lowercased()) { return nil }
            if LiveTrack.placeholders.contains(title.lowercased()) { return nil }

            if !artist.isEmpty && !title.isEmpty {
                self.artist = artist
                self.title = title
                return
            }
        }

        self.artist = nil
        self.title = cleaned
    }
}

// MARK: - Engine

/// What the player screens actually need from the engine. It exists so the
/// view model can be driven by something that is not an AVPlayer: every rule
/// about swapping episodes, keeping positions and restoring state is decided
/// in the view model, and testing it against the real engine would mean
/// testing AVFoundation as well.
///
/// The engine itself is unchanged by this - it is the only thing that
/// implements it, and it implements it by already having these members.
protocol PlaybackEngineType: AnyObject {
    var source: PlaybackSource? { get }
    var hasContent: Bool { get }
    /// How long the open file says it is, and zero until it has opened - see
    /// PlayerViewModel.playbackProgress.
    var duration: TimeInterval { get }
    var isLive: Bool { get }
    var progress: Double { get }
    /// Where the player stands and whether it is going anywhere. Readable and
    /// not only observable, because somebody arriving late - the car
    /// connecting, a listen landing from another device - has to be able to
    /// ask rather than wait for the next announcement.
    var isPlaying: Bool { get }
    var isBuffering: Bool { get }
    var currentTime: TimeInterval { get }
    /// Somebody here has asked for something and the player has not settled
    /// into it yet. Not a reading of whether audio is coming out: between
    /// the asking and the answer the player reports neither playing nor
    /// buffering, and anything that moves the position on the strength of
    /// that gap lands on top of what was asked for.
    var hasRequestPending: Bool { get }

    var sourcePublisher: AnyPublisher<PlaybackSource?, Never> { get }
    var isPlayingPublisher: AnyPublisher<Bool, Never> { get }
    var isBufferingPublisher: AnyPublisher<Bool, Never> { get }
    var currentTimePublisher: AnyPublisher<TimeInterval, Never> { get }
    var durationPublisher: AnyPublisher<TimeInterval, Never> { get }
    var liveTrackPublisher: AnyPublisher<LiveTrack?, Never> { get }
    /// Every move made by a person, wherever the press came from: the
    /// scrubber, the skip buttons, the lock screen, the car. The engine is
    /// the one place all of them pass through, so it is the one place that
    /// can say so - see ListeningRecorder.noteMovedByHand.
    var movedByHandPublisher: AnyPublisher<TimeInterval, Never> { get }

    func play(_ source: PlaybackSource, startingAt position: TimeInterval?)
    func toggle()
    /// Stop the sound and keep everything else: what is open, where it stands,
    /// and the bar at the bottom. Unlike toggle(), it means one thing - a
    /// toggle reached while nothing is playing starts playing.
    func pause()
    func stop()
    func seek(to time: TimeInterval, completion: (() -> Void)?)
    /// Seeks, and calls back only if this very move is the one that lands.
    ///
    /// The ordinary completion is handed on to a newer seek on purpose: it
    /// carries "and then play", which somebody pressing a bookmark while an
    /// episode is still opening still means. This one carries "I have
    /// arrived", which is true only of the move that arrived - so a newer
    /// seek takes it off the board instead of inheriting it.
    ///
    /// A name of its own rather than another seek. As an overload it took
    /// every `seek(to: x) { ... }` in the engine away from the completion it
    /// was written for - a trailing closure prefers the parameter that is
    /// neither optional nor defaulted - and five calls quietly stopped
    /// carrying the intent to play.
    func seekReportingArrival(to time: TimeInterval, report: @escaping () -> Void)
    /// A seek somebody here asked for, as opposed to one adopted from
    /// another device.
    func moveByHand(to time: TimeInterval)
    func skip(by seconds: TimeInterval)
    func switchToLocalFile(_ fileURL: URL)
    /// The other direction: back onto the network, for when the file that
    /// was playing has been deleted underneath it.
    func switchToStream()
}

extension PlaybackEngineType {
    /// Most callers only want to move; a protocol requirement cannot carry a
    /// default argument, so the short form lives here.
    func seek(to time: TimeInterval) {
        seek(to: time, completion: nil)
    }
}

final class PlaybackEngine: NSObject, ObservableObject, PlaybackEngineType {

    static let shared = PlaybackEngine()

    // MARK: Published state

    @Published private(set) var source: PlaybackSource?
    @Published private(set) var isPlaying = false
    @Published private(set) var isBuffering = false
    @Published private(set) var currentTime: TimeInterval = 0
    @Published private(set) var duration: TimeInterval = 0
    @Published private(set) var lastErrorMessage: String?
    /// Only ever set during live radio, and only when the stream announces it.
    @Published private(set) var liveTrack: LiveTrack?

    // Publishers exposed explicitly: the stored properties are private(set), so
    // consumers observe through these instead of the synthesised $ projections.
    var sourcePublisher: AnyPublisher<PlaybackSource?, Never> { $source.eraseToAnyPublisher() }
    var isPlayingPublisher: AnyPublisher<Bool, Never> { $isPlaying.eraseToAnyPublisher() }
    var isBufferingPublisher: AnyPublisher<Bool, Never> { $isBuffering.eraseToAnyPublisher() }
    var currentTimePublisher: AnyPublisher<TimeInterval, Never> { $currentTime.eraseToAnyPublisher() }
    var durationPublisher: AnyPublisher<TimeInterval, Never> { $duration.eraseToAnyPublisher() }
    var liveTrackPublisher: AnyPublisher<LiveTrack?, Never> { $liveTrack.eraseToAnyPublisher() }
    var movedByHandPublisher: AnyPublisher<TimeInterval, Never> { movedByHand.eraseToAnyPublisher() }

    private let movedByHand = PassthroughSubject<TimeInterval, Never>()

    var hasContent: Bool { source != nil }
    var isLive: Bool { source?.isLive ?? false }

    var progress: Double {
        guard duration > 0, duration.isFinite else { return 0 }
        return min(max(currentTime / duration, 0), 1)
    }

    // MARK: Private state

    private var player: AVPlayer?
    private var timeObserverToken: Any?
    private var timeControlObservation: NSKeyValueObservation?
    private var itemStatusObservation: NSKeyValueObservation?
    private var endObserver: NSObjectProtocol?
    /// Where to jump once the new item is ready. Seeking a stream that has not
    /// finished loading is quietly dropped, so the request waits here instead.
    private var pendingSeek: TimeInterval?
    /// Whether to start playing once that jump has landed. An episode opened
    /// at a position must not be heard from the beginning first, even for the
    /// half second it takes the seek to arrive.
    private var playAfterPendingSeek = false
    /// The pause count this pending play was asked for under.
    ///
    /// Taken when play() is called and not when the item becomes ready: the
    /// wait for a stream to open is where a pause is most likely to arrive,
    /// and the whole point is to notice one that landed in between.
    private var pendingPlayIntent = 0
    /// Raised while a seek is in flight. The periodic observer keeps reporting
    /// the old position until the seek lands, and letting that through drags
    /// the slider back to where it was before the gesture.
    private var isSeeking = false
    /// Distinguishes a seek that finished from one a newer seek replaced, so
    /// the older one cannot declare the newer one over.
    private var seekGeneration = 0
    // Retained after a failed seek so Play retries the intended position.
    private var seekTarget: TimeInterval?
    /// Raised when the player has been told to play and has not yet said
    /// anything back. Cleared by the first word it says, whatever that word
    /// is - a play that never takes effect has still been answered, and a
    /// flag that waits for a better answer would never come down.
    private var isStartingPlayback = false
    // A newer seek inherits the continuation, but may run it only on success.
    private var seekCompletions: [() -> Void] = []
    /// Dropped by the next seek rather than handed to it - see
    /// seek(to:reportingArrival:).
    private var arrivalReports: [() -> Void] = []
    /// Bumped every time somebody asks for the audio to stop.
    ///
    /// A seek that was told to start playing when it lands checks this on the
    /// way in. Over a stream the landing can be a second or more away, and a
    /// pause can arrive in between - from the lock screen, the car, or the
    /// player - and the completion would start the audio again under someone
    /// who had just stopped it.
    private var pauseGeneration = 0
    private var interruptionResumeIntent: Int?
    private var metadataOutput: AVPlayerItemMetadataOutput?
    /// How long a song announced by the station stands on its own.
    ///
    /// The station names a song when it starts and says nothing when the
    /// programme begins. With no end to it, the last song before eight stayed
    /// on the screen through the whole show - and went into every bookmark
    /// made during it as if that were what was playing. Ten minutes is longer
    /// than nearly every song and far shorter than a programme.
    static let liveTrackLifetime: TimeInterval = 10 * 60
    private var liveTrackExpiry: DispatchWorkItem?
    #if DEBUG
    private var lastBufferLog: Date = .distantPast
    #endif
    private var commandsConfigured = false
    private let fileService: FileServiceProtocol

    private init(fileService: FileServiceProtocol = FileService()) {
        self.fileService = fileService
        super.init()
        configureAudioSession()
        observeInterruptions()
        configureRemoteCommands()
    }

    #if DEBUG
    /// Controlled AVPlayer for engine regression tests, without remote handlers.
    init(testPlayer: AVPlayer, source: PlaybackSource) {
        self.fileService = FileService()
        super.init()
        self.player = testPlayer
        self.source = source
    }
    #endif

    // MARK: - Public API

    /// Starts playback of `source`. Re-selecting what is already loaded just
    /// resumes - unless what is loaded has failed, in which case there is
    /// nothing to resume and it is built again.
    ///
    /// A failed item used to take the shortcut too: resume() saw the failure
    /// and called play(), play() saw the same source with a player still
    /// attached and called resume(), and the two called each other until the
    /// stack ran out. A press on play after another app had taken the audio
    /// session was a crash rather than a recovery.
    func play(_ source: PlaybackSource, startingAt position: TimeInterval? = nil) {
        let isLoadedAndWell = player != nil && player?.currentItem?.status != .failed

        if source.isSameContent(as: self.source), isLoadedAndWell {
            if let position {
                // An explicit bookmark/seek keeps its exact target, even
                // inside the outro. Automatic replay belongs to resume().
                let intent = pauseGeneration
                seek(to: position) { [weak self] in
                    guard let self, intent == self.pauseGeneration else { return }
                    self.startPlaying()
                    self.updateNowPlayingPlaybackState()
                }
                movedByHand.send(max(0, position))
            } else {
                resume()
            }
            return
        }

        pendingSeek = position
        playAfterPendingSeek = position != nil
        pendingPlayIntent = pauseGeneration

        guard let url = resolveURL(for: source) else {
            lastErrorMessage = String(localized: "Nije moguće pronaći audio za \(source.title).")
            return
        }

        // Every episode that starts from somewhere, and where that was. An
        // episode reported as having started over leaves exactly one line
        // here, and it is the only place that can say who asked for it: a
        // carry-on row in the car, a bookmark, a restore, a rebuild after
        // another app took the session.
        AppLog.write(.player, "opening \(source.title) at \(Int(pendingSeek ?? 0))s")

        teardownPlayer()

        let item = AVPlayerItem(url: url)
        let player = AVPlayer(playerItem: item)
        player.automaticallyWaitsToMinimizeStalling = true

        self.player = player
        self.source = source
        // Where this is going, not zero. The item opens at nothing and the
        // seek arrives a moment later; for a downloaded file that moment is
        // too short to see, and for a stream it is long enough to watch the
        // scrubber fall to the start and climb back.
        self.currentTime = pendingSeek ?? 0
        self.duration = 0
        self.lastErrorMessage = nil
        setLiveTrack(nil)

        attachObservers(to: player, item: item)
        // Not when there is a position to go to first. The status observer
        // plays once the seek has landed; playing here as well let the
        // opening second of the file out of the speaker before the seek
        // arrived - the blip from the beginning that the observer's own
        // comment says is fixed, and was not.
        if pendingSeek == nil {
            startPlaying()
        }
        updateNowPlayingInfo()
    }

    func toggle() {
        guard player != nil else {
            if let source { play(source) }
            return
        }
        isPlaying ? pause() : resume()
    }

    func pause() {
        pauseGeneration += 1
        isStartingPlayback = false
        player?.pause()
        // Publish synchronously: progress must be saved before suspension.
        if pendingSeek == nil, seekTarget == nil,
           let time = player?.currentTime().seconds, time.isFinite, time > 0 {
            currentTime = time
        }
        isPlaying = false
        isBuffering = false
        updateNowPlayingInfo()
    }

    func resume() {
        // Another app taking the audio session can leave the item failed, and a
        // failed item cannot be told to carry on - there is nothing to carry on
        // with. It has to be built again, at the second it stopped on.
        let isBroken = player == nil || player?.currentItem?.status == .failed

        guard !isBroken else {
            guard let source else { return }
            let resumeAt: TimeInterval?
            if case .podcast(let podcast) = source {
                resumeAt = podcast.isAtVeryEnd(at: currentTime, duration: duration) ? 0 : currentTime
            } else {
                resumeAt = nil
            }
            play(source, startingAt: resumeAt)
            return
        }

        if pendingSeek != nil {
            playAfterPendingSeek = true
            pendingPlayIntent = pauseGeneration
            return
        }
        if let target = seekTarget {
            let intent = pauseGeneration
            seek(to: target) { [weak self] in
                guard let self, intent == self.pauseGeneration else { return }
                self.startPlaying()
                self.updateNowPlayingPlaybackState()
            }
            return
        }

        if case .podcast(let podcast) = source,
           podcast.isAtVeryEnd(at: currentTime, duration: duration) {
            let intent = pauseGeneration
            seek(to: 0) { [weak self] in
                guard let self, intent == self.pauseGeneration else { return }
                self.startPlaying()
                self.updateNowPlayingPlaybackState()
            }
            movedByHand.send(0)
        } else {
            startPlaying()
        }
        updateNowPlayingPlaybackState()
    }

    /// Starts the player, having claimed the audio session first.
    ///
    /// Every start goes through here, because the session has to be held at
    /// the moment the audio begins rather than at the moment somebody asked
    /// for it. Those are the same instant for a file that is already open and
    /// several seconds apart for a stream that has to be opened first, and in
    /// between the app can have been put in a pocket.
    ///
    /// The one that was missing is the one at the end of a rebuild: another
    /// app taking the session leaves the item failed, resume() builds it
    /// again, and the play that follows the seek claimed nothing. In the
    /// foreground it played anyway - the system grants a frontmost app a
    /// session it did not ask for - and then paused the moment the screen was
    /// locked, because that grant does not survive the app leaving the
    /// screen. From the lock screen play then did nothing at all, and only
    /// opening the app started the sound again: the one place the borrowed
    /// session works.
    private func startPlaying() {
        if !activateSession() {
            // Play anyway - a frontmost app is lent a session it could not
            // claim, and the sound does come out. What it will not do is
            // survive the app leaving the screen, which is the one thing
            // nothing on screen will say. So it is said here.
            AppLog.write(.player, "starting playback without the audio session - it will stop when the app leaves the screen")
        }
        isStartingPlayback = true
        player?.play()
    }

    /// Everything that counts as a request of this device's own, still in
    /// flight: an episode opening at a position, a seek on its way, a
    /// position kept for the next press after a seek failed, and a play that
    /// has been asked for and not yet reported.
    ///
    /// The gap this closes is a real one: a bookmark tapped here and a
    /// position arriving from another device a moment later, with the player
    /// in between reporting that it is doing nothing at all.
    var hasRequestPending: Bool {
        pendingSeek != nil || seekTarget != nil || isSeeking || isStartingPlayback
    }

    func stop() {
        teardownPlayer()
        pendingSeek = nil
        source = nil
        isPlaying = false
        isBuffering = false
        currentTime = 0
        duration = 0
        setLiveTrack(nil)
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        deactivateSession()
    }

    /// Continuations run only after the latest seek succeeds. A superseding
    /// seek inherits them; failure preserves the target for the next Play.
    func seek(to time: TimeInterval, completion: (() -> Void)? = nil) {
        seek(to: time, completion: completion, reportingArrival: nil)
    }

    func seekReportingArrival(to time: TimeInterval, report: @escaping () -> Void) {
        seek(to: time, completion: nil, reportingArrival: report)
    }

    private func seek(to time: TimeInterval,
                      completion: (() -> Void)?,
                      reportingArrival: (() -> Void)?) {
        // Whatever was waiting to hear that it had arrived is not going to:
        // this move replaces the one it belonged to. Cleared before anything
        // can return early, so a refused seek takes it with it.
        arrivalReports.removeAll()

        guard !isLive, let player else {
            completion?()
            return
        }

        guard time.isFinite else { return }
        seekTarget = max(0, time)
        if let completion { seekCompletions.append(completion) }
        if let reportingArrival { arrivalReports.append(reportingArrival) }
        if pendingSeek != nil {
            pendingSeek = max(0, time)
            currentTime = max(0, time)
            return
        }
        let target = CMTime(seconds: max(0, time), preferredTimescale: 600)
        // A second either way rather than an exact frame. Zero tolerance makes
        // AVPlayer land precisely, which over a stream means waiting for data
        // that has not arrived - going back is instant because it is already
        // buffered, going forward stalls or is dropped. A second is nothing in
        // a three hour show, and it is the difference between a scrubber that
        // works and one that works sometimes.
        let tolerance = CMTime(seconds: 1, preferredTimescale: 600)

        // Shown straight away. Waiting for the seek to land leaves the slider
        // sitting where it was for as long as the network takes.
        currentTime = max(0, time)

        seekGeneration += 1
        let generation = seekGeneration
        isSeeking = true

        // Which player this seek belongs to. Two different questions hang on
        // it, and answering both with the generation counter is what left an
        // episode loaded and silent: a seek superseded by a newer one on the
        // same player is stale, but a seek whose player has since been torn
        // down is gone.
        let seekingPlayer = player

        player.seek(to: target, toleranceBefore: tolerance, toleranceAfter: tolerance) { [weak self, weak seekingPlayer] finished in
            // AVFoundation calls this on a queue of its own choosing, and
            // everything below is main-thread state.
            DispatchQueue.main.async {
                // The player is gone - stopped, or swapped for the downloaded
                // file. Nothing it was asked to do afterwards applies.
                guard let self, let seekingPlayer, self.player === seekingPlayer else { return }

                guard generation == self.seekGeneration else { return }
                self.isSeeking = false
                let continuations = self.seekCompletions
                self.seekCompletions.removeAll()
                guard finished else {
                    // Do not expose the old/zero player position or start there.
                    self.player?.pause()
                    self.isPlaying = false
                    self.isBuffering = false
                    self.updateNowPlayingInfo()
                    AppLog.write(.player, "seek failed at target \(target.seconds); preserving position for retry")
                    return
                }
                self.seekTarget = nil
                let arrivals = self.arrivalReports
                self.arrivalReports.removeAll()
                self.updateNowPlayingInfo()
                // Intent first. If one of these starts playing, whatever the
                // arrival reports were going to do about a position finds a
                // player that is listening, and leaves it alone.
                continuations.forEach { $0() }
                arrivals.forEach { $0() }
            }
        }
    }

    func skip(by seconds: TimeInterval) {
        guard !isLive else { return }
        moveByHand(to: currentTime + seconds)
    }

    /// Fifteen seconds from a button, a drag of the scrubber, the same from
    /// the lock screen or the car: all of them somebody here deciding where
    /// to be, and all of them announced as such.
    func moveByHand(to time: TimeInterval) {
        guard !isLive else { return }
        seek(to: time)
        movedByHand.send(max(0, time))
    }

    /// Swaps a streaming podcast for its freshly downloaded file without losing position.
    func switchToLocalFile(_ fileURL: URL) {
        guard currentItemURL != fileURL else { return }
        reopenEpisode(at: fileURL)
    }

    /// Puts a playing episode back on the network.
    ///
    /// For when its file has gone while it was playing from it. AVPlayer does
    /// not find that out until it needs to read past what it already holds,
    /// so the audio runs on to the end of the buffer and then simply stops,
    /// with a failed item and nothing on screen to say why. It would come
    /// back on the next press of play - resume rebuilds a failed item, and
    /// resolveURL checks the file system and falls through to the stream -
    /// but the listen has already been interrupted by then.
    ///
    /// Whether it is on the network already is a question about the player,
    /// not about the `Podcast` in `source`: that value was captured when the
    /// listen began and still says `fileUrl == nil` after a download was
    /// handed over mid-listen. Asking the item that is actually loaded is the
    /// only way to get an answer that survives a swap.
    func switchToStream() {
        guard case .podcast(let podcast) = source,
              let url = URL(string: podcast.podcastUrl),
              currentItemURL != url else { return }
        reopenEpisode(at: url)
    }

    /// Where the loaded item is reading from, file or network.
    private var currentItemURL: URL? {
        (player?.currentItem?.asset as? AVURLAsset)?.url
    }

    /// Builds the episode that is loaded again from somewhere else: the same
    /// second, and playing if it was playing.
    private func reopenEpisode(at url: URL) {
        guard let source, case .podcast = source, player != nil else { return }
        let resumeAt = currentTime
        // Buffering counts as playing here. A download that finishes while
        // the stream is still filling its buffer finds `isPlaying == false`
        // and `timeControlStatus == .waitingToPlayAtSpecifiedRate`, and
        // reading only the first would hand the file over paused - which is
        // exactly the moment the handover is most likely to happen.
        let wasPlaying = isPlaying || isBuffering

        teardownPlayer()

        let item = AVPlayerItem(url: url)
        let player = AVPlayer(playerItem: item)
        self.player = player
        attachObservers(to: player, item: item)

        // What was true when the swap started, and whether it still is. The
        // swap happens mid-listen, so a pause during the handover is ordinary
        // rather than exotic.
        let intent = pauseGeneration

        seek(to: resumeAt) { [weak self, weak player] in
            guard let self, let player, self.player === player else { return }
            if wasPlaying, intent == self.pauseGeneration {
                self.startPlaying()
            }
            self.updateNowPlayingInfo()
        }
    }

    // MARK: - URL resolution

    private func resolveURL(for source: PlaybackSource) -> URL? {
        switch source {
        case .radio(let url):
            return url
        case .podcast(let podcast):
            if let fileName = podcast.fileUrl,
               case .success(let localURL) = fileService.getFile(with: fileName) {
                return localURL
            }
            return URL(string: podcast.podcastUrl)
        }
    }

    // MARK: - Player observation

    private func attachObservers(to player: AVPlayer, item: AVPlayerItem) {
        timeControlObservation = player.observe(\.timeControlStatus, options: [.initial, .new]) { [weak self] player, _ in
            DispatchQueue.main.async {
                guard let self, self.player === player else { return }
                // It has answered, whatever the answer.
                self.isStartingPlayback = false
                self.isPlaying = player.timeControlStatus == .playing
                self.isBuffering = player.timeControlStatus == .waitingToPlayAtSpecifiedRate
                self.updateNowPlayingPlaybackState()
            }
        }

        itemStatusObservation = item.observe(\.status, options: [.new]) { [weak self] item, _ in
            DispatchQueue.main.async {
                guard let self, self.player?.currentItem === item else { return }
                if item.status == .failed {
                    self.lastErrorMessage = item.error?.localizedDescription ?? String(localized: "Reprodukcija nije uspela.")
                    AppLog.write(.player, "item failed at \(self.currentTime): \(item.error?.localizedDescription ?? "-")")
                }
                if let itemDuration = self.player?.currentItem?.duration,
                   itemDuration.isNumeric, !itemDuration.isIndefinite {
                    self.duration = itemDuration.seconds
                    self.updateNowPlayingInfo()
                }
                if item.status == .readyToPlay, let target = self.pendingSeek {
                    self.pendingSeek = nil
                    let resumeAfterwards = self.playAfterPendingSeek
                    let intent = self.pendingPlayIntent
                    self.playAfterPendingSeek = false

                    self.seek(to: target) { [weak self] in
                        guard let self else { return }
                        // Only now. Playing first and seeking afterwards is
                        // what let the opening seconds of an episode out of
                        // the speaker before it jumped to where it was left.
                        guard resumeAfterwards else { return }
                        // And only if nobody has pressed pause since it was
                        // asked for. Opening a stream is the longest wait in
                        // here, which makes it the likeliest place for one to
                        // arrive - from the lock screen, or a phone call.
                        guard intent == self.pauseGeneration else { return }
                        self.startPlaying()
                        self.updateNowPlayingPlaybackState()
                    }
                }
            }
        }

        let interval = CMTime(seconds: 0.5, preferredTimescale: 600)
        timeObserverToken = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self, weak player] time in
            guard let self, let player, self.player === player else { return }
            // Duration still updates: only the position is stale mid-seek.
            //
            // A non-finite time is not a position of zero, it is no position at
            // all - what a player reports once its item has failed or been torn
            // down. Writing it as zero threw away the one number needed to carry
            // on from where the interruption happened.
            if !self.isSeeking, self.pendingSeek == nil, self.seekTarget == nil,
               time.seconds.isFinite {
                self.currentTime = time.seconds
            }
            #if DEBUG
            self.logBuffer()
            #endif
            if let itemDuration = self.player?.currentItem?.duration,
               itemDuration.isNumeric, !itemDuration.isIndefinite {
                self.duration = itemDuration.seconds
            }
        }

        // What the station announces about the current track. Costs nothing when
        // the stream carries no metadata - the delegate simply never fires.
        let metadataOutput = AVPlayerItemMetadataOutput(identifiers: nil)
        metadataOutput.setDelegate(self, queue: .main)
        item.add(metadataOutput)
        self.metadataOutput = metadataOutput

        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            // Publish the final position before the pause writes progress.
            self.currentTime = self.duration
            self.isPlaying = false
            self.isBuffering = false
            self.updateNowPlayingPlaybackState()
        }
    }

    #if DEBUG
    /// How much of the current item the player is actually holding. On live
    /// radio it answers whether rewinding is possible at all and how large a
    /// recording window would have to be; on an episode it answers how far
    /// ahead the file has been fetched, which is how long playback can carry
    /// on with the network gone.
    ///
    /// Reads only - no player, no session, nothing that could collide with a
    /// source change.
    private func logBuffer() {
        guard let item = player?.currentItem else { return }
        guard Date().timeIntervalSince(lastBufferLog) > 5 else { return }
        lastBufferLog = Date()

        let seekable = item.seekableTimeRanges
            .map(\.timeRangeValue)
            .filter { $0.duration.seconds.isFinite }

        let seekableText = seekable
            .map { String(format: "%.0f…%.0f (%.0fs)", $0.start.seconds, $0.end.seconds, $0.duration.seconds) }
            .joined(separator: ", ")

        let loadedSeconds = item.loadedTimeRanges
            .map(\.timeRangeValue.duration.seconds)
            .filter { $0.isFinite }
            .reduce(0, +)

        AppLog.write(.player, String(format: "%@ buffer - seekable: [%@] loaded: %.1fs at %.1f",
                          isLive ? "live" : "file",
                          seekableText.isEmpty ? "none" : seekableText,
                          loadedSeconds,
                          currentTime))
    }
    #endif

    private func teardownPlayer() {
        // Invalidate completions already queued by AVFoundation, even if no
        // subsequent seek occurs (stop or switching to live radio).
        seekGeneration += 1
        seekTarget = nil
        seekCompletions.removeAll()
        arrivalReports.removeAll()
        isStartingPlayback = false
        if let token = timeObserverToken {
            player?.removeTimeObserver(token)
            timeObserverToken = nil
        }
        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
            self.endObserver = nil
        }
        if let metadataOutput {
            player?.currentItem?.remove(metadataOutput)
            self.metadataOutput = nil
        }
        isSeeking = false
        timeControlObservation?.invalidate()
        timeControlObservation = nil
        itemStatusObservation?.invalidate()
        itemStatusObservation = nil
        player?.pause()
        player = nil
    }

    // MARK: - Audio session

    // AVAudioSession is an iOS idea. A Catalyst build has no single session to
    // claim, no category to declare and nothing to be interrupted by - the
    // system mixes applications itself. So the three calls that matter are
    // wrapped here rather than guarded at each of their call sites, and in a
    // Catalyst build they simply do nothing.
    //
    // Which is not the same as "on the Mac". This target is not Catalyst -
    // TARGETED_DEVICE_FAMILY is 1,2 - so what runs on a Mac is the iPhone
    // binary under Designed for iPad, where this condition is false and every
    // line below runs exactly as it does on a phone. Whatever the session
    // does there, it is not skipped.

    private func configureAudioSession() {
        #if !targetEnvironment(macCatalyst)
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio, options: [])
        } catch {
            AppLog.write(.player, "Audio session category failed: \(error.localizedDescription)")
        }
        #endif
    }

    /// Claims the session, and says again what it is for when the claim is
    /// refused.
    ///
    /// A refusal is not rare: it is what comes back while another application
    /// still holds the session it was interrupted by, and the app carries the
    /// consequence silently until the next time the screen locks. Declaring
    /// the category again is what re-establishes the claim - it is the one
    /// call that tells the system this app plays audio, and a session that
    /// has been through an interruption sometimes needs telling twice.
    @discardableResult
    private func activateSession() -> Bool {
        #if targetEnvironment(macCatalyst)
        return true
        #else
        do {
            try AVAudioSession.sharedInstance().setActive(true)
            return true
        } catch {
            AppLog.write(.player, "Audio session activation failed: \(error.localizedDescription) - declaring the category again")
            configureAudioSession()
            do {
                try AVAudioSession.sharedInstance().setActive(true)
                return true
            } catch {
                AppLog.write(.player, "Audio session activation failed twice: \(error.localizedDescription)")
                return false
            }
        }
        #endif
    }

    private func deactivateSession() {
        #if !targetEnvironment(macCatalyst)
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        #endif
    }

    private func observeInterruptions() {
        #if !targetEnvironment(macCatalyst)
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleInterruption(_:)),
            name: AVAudioSession.interruptionNotification,
            object: AVAudioSession.sharedInstance()
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleRouteChange(_:)),
            name: AVAudioSession.routeChangeNotification,
            object: AVAudioSession.sharedInstance()
        )
        #endif
    }

    #if !targetEnvironment(macCatalyst)
    @objc func handleRouteChange(_ notification: Notification) {
        guard let raw = notification.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
              let reason = AVAudioSession.RouteChangeReason(rawValue: raw) else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self, self.hasContent else { return }
            AppLog.write(.player, "audio route changed (\(raw)) at \(self.currentTime)")
            if reason == .oldDeviceUnavailable {
                // Keep the episode and Now Playing metadata. Do not deactivate
                // the session or start sound on the speaker after unplugging.
                self.pause()
            }
        }
    }

    @objc func handleInterruption(_ notification: Notification) {
        guard let info = notification.userInfo,
              let rawType = info[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: rawType) else { return }

        let options = (info[AVAudioSessionInterruptionOptionKey] as? UInt)
            .map(AVAudioSession.InterruptionOptions.init(rawValue:))

        // This arrives on whichever thread the audio system happens to be on.
        // Stopping the player from there is safe; the generation counter that
        // carries the intent to play is not, and it is the one thing every
        // resume after this is decided by. A turn of the runloop costs
        // nothing here - the system has already silenced us.
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }

            AppLog.write(.player, "interruption \(type == .began ? "began" : "ended") at \(self.currentTime), item: \(String(describing: self.player?.currentItem?.status.rawValue))")

            switch type {
            case .began:
                let shouldResume = self.isPlaying || self.isBuffering ||
                    (self.player?.rate ?? 0) != 0 ||
                    self.playAfterPendingSeek && self.pendingSeek != nil &&
                    self.pendingPlayIntent == self.pauseGeneration
                self.pause()
                self.interruptionResumeIntent = shouldResume ? self.pauseGeneration : nil
            case .ended:
                // Nothing is claimed here when the system does not ask for
                // the listen back: taking the session at the end of every
                // interruption would cut off whatever the other application
                // started playing in the meantime. resume() claims it, and
                // says so when it cannot.
                let intent = self.interruptionResumeIntent
                self.interruptionResumeIntent = nil
                if options?.contains(.shouldResume) == true,
                   intent == self.pauseGeneration {
                    self.resume()
                }
            @unknown default:
                break
            }
        }
    }
    #endif

    // MARK: - Now Playing / remote commands

    private func configureRemoteCommands() {
        guard !commandsConfigured else { return }
        commandsConfigured = true

        let centre = MPRemoteCommandCenter.shared()

        centre.playCommand.addTarget { [weak self] _ in
            self?.resume()
            return .success
        }
        centre.pauseCommand.addTarget { [weak self] _ in
            self?.pause()
            return .success
        }
        centre.togglePlayPauseCommand.addTarget { [weak self] _ in
            self?.toggle()
            return .success
        }

        centre.skipForwardCommand.preferredIntervals = [15]
        centre.skipForwardCommand.addTarget { [weak self] _ in
            guard let self, !self.isLive else { return .commandFailed }
            self.skip(by: 15)
            return .success
        }

        centre.skipBackwardCommand.preferredIntervals = [15]
        centre.skipBackwardCommand.addTarget { [weak self] _ in
            guard let self, !self.isLive else { return .commandFailed }
            self.skip(by: -15)
            return .success
        }

        centre.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let self, !self.isLive,
                  let event = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            self.moveByHand(to: event.positionTime)
            return .success
        }
    }

    private func updateRemoteCommandAvailability() {
        let centre = MPRemoteCommandCenter.shared()
        let seekable = !isLive && hasContent
        centre.skipForwardCommand.isEnabled = seekable
        centre.skipBackwardCommand.isEnabled = seekable
        centre.changePlaybackPositionCommand.isEnabled = seekable
        centre.playCommand.isEnabled = hasContent
        centre.pauseCommand.isEnabled = hasContent
        centre.togglePlayPauseCommand.isEnabled = hasContent
    }

    private func updateNowPlayingInfo() {
        guard let source else {
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            return
        }

        // While live, the lock screen and the car should show the song rather
        // than "Radio uživo", which they already know from the live badge.
        let displayTitle = source.isLive ? (liveTrack?.title ?? source.title) : source.title
        let displayArtist: String
        if source.isLive, let liveTrack {
            displayArtist = liveTrack.artist ?? source.subtitle
        } else {
            displayArtist = source.subtitle
        }

        var info: [String: Any] = [
            MPMediaItemPropertyTitle: displayTitle,
            MPMediaItemPropertyArtist: displayArtist,
            MPNowPlayingInfoPropertyIsLiveStream: source.isLive,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: currentTime,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0
        ]

        if !source.isLive, duration > 0, duration.isFinite {
            info[MPMediaItemPropertyPlaybackDuration] = duration
        }

        if let image = UIImage(named: source.artworkName) {
            info[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
        }

        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        updateRemoteCommandAvailability()
    }

    private func updateNowPlayingPlaybackState() {
        guard var info = MPNowPlayingInfoCenter.default().nowPlayingInfo else {
            updateNowPlayingInfo()
            return
        }
        info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = currentTime
        info[MPNowPlayingInfoPropertyPlaybackRate] = isPlaying ? 1.0 : 0.0
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        updateRemoteCommandAvailability()
    }
}

// MARK: - Stream metadata

extension PlaybackEngine: AVPlayerItemMetadataOutputPushDelegate {

    func metadataOutput(_ output: AVPlayerItemMetadataOutput,
                        didOutputTimedMetadataGroups groups: [AVTimedMetadataGroup],
                        from track: AVPlayerItemTrack?) {
        guard isLive else { return }

        // Written as a plain loop on purpose. The same thing as a chain of
        // flatMap/filter/compactMap made the type checker give up on this
        // expression - AVMetadataItem's overloads leave it too much to infer.
        var announced: LiveTrack?
        var sawAnyItem = false

        for group in groups {
            for item in group.items {
                sawAnyItem = true
                guard isTitleMetadata(item), let raw = item.stringValue else { continue }
                #if DEBUG
                AppLog.write(.player, "stream announced: \(raw)")
                #endif
                if let track = LiveTrack(raw: raw) {
                    announced = track
                }
            }
        }

        // An empty announcement between songs should clear the label rather than
        // leave the previous track sitting there as if it were still playing.
        guard announced != nil || sawAnyItem else { return }
        guard announced != liveTrack else { return }

        setLiveTrack(announced)
        updateNowPlayingInfo()
    }

    /// One announcement, and an end to it - see liveTrackLifetime.
    private func setLiveTrack(_ track: LiveTrack?) {
        liveTrackExpiry?.cancel()
        liveTrackExpiry = nil
        liveTrack = track
        guard track != nil else { return }

        let expiry = DispatchWorkItem { [weak self] in
            guard let self, self.isLive else { return }
            #if DEBUG
            AppLog.write(.player, "the station has announced nothing for \(Int(PlaybackEngine.liveTrackLifetime / 60)) minutes - clearing the track")
            #endif
            self.liveTrack = nil
            self.updateNowPlayingInfo()
        }
        liveTrackExpiry = expiry
        DispatchQueue.main.asyncAfter(deadline: .now() + PlaybackEngine.liveTrackLifetime, execute: expiry)
    }

    private func isTitleMetadata(_ item: AVMetadataItem) -> Bool {
        if let identifier = item.identifier {
            if identifier == .icyMetadataStreamTitle { return true }
            if identifier == .commonIdentifierTitle { return true }
        }
        return item.commonKey == .commonKeyTitle
    }
}
