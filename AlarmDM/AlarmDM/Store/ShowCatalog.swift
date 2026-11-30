//
//  ShowCatalog.swift
//  AlarmDM
//
//  Which shows exist, counted by the one thing that knows: the server.
//

import Combine
import Foundation

/// How many episodes there are of each show, and therefore which shows to put
/// in front of somebody.
///
/// The question looks like one the episode cache could answer, and it cannot.
/// That cache is whatever has been fetched - page one is the last hundred
/// episodes, six or seven shows out of sixteen - so reading it as a catalogue
/// hides FALIŠ, Čitanjac and Priče u magli behind the fact that they last
/// published a while ago. Worse, it hides them in the one list they can be
/// opened from, so nothing can ever fetch them and nothing repairs itself.
///
/// So the backend counts, and this holds the answer. Until there is one,
/// every show is listed: not knowing is not the same as knowing there is
/// nothing, and the whole point of this file is to stop the app confusing
/// the two.
final class ShowCatalog {

    static let shared = ShowCatalog()

    /// Episodes per show key. Nil until the server has answered on this
    /// device, which is also what a fresh install has.
    private(set) var counts: [String: Int]? {
        didSet { changed.send() }
    }

    /// Fires when the counts change, so a list already on screen can redraw.
    var didChange: AnyPublisher<Void, Never> { changed.eraseToAnyPublisher() }

    private let changed = PassthroughSubject<Void, Never>()
    private let service: PodcastServiceProtocol
    private let defaults: UserDefaults

    private static let storageKey = "showEpisodeCounts"

    init(service: PodcastServiceProtocol = PodcastService(),
         defaults: UserDefaults = .standard) {
        self.service = service
        self.defaults = defaults
        // Kept between launches: a phone opened in a tunnel still knows what
        // it knew yesterday, which is nearer the truth than listing
        // everything.
        counts = defaults.dictionary(forKey: Self.storageKey) as? [String: Int]
    }

    func start() {
        refresh()
    }

    func refresh() {
        service.getShows { [weak self] result in
            guard case .success(let response) = result else { return }

            var counted: [String: Int] = [:]
            for entry in response.shows where entry.episodes > 0 {
                counted[entry.showType] = entry.episodes
            }

            // An answer with nothing in it is not an answer - a feed that
            // failed to parse would empty the Shows tab on every device that
            // asked. Keeping the previous counts is the safer reading.
            guard !counted.isEmpty else { return }

            DispatchQueue.main.async {
                self?.defaults.set(counted, forKey: Self.storageKey)
                self?.counts = counted
            }
        }
    }

    /// Which of these shows have anything behind them. All of them while the
    /// answer is unknown.
    func shows(among shows: [Show]) -> [Show] {
        guard let counts else { return shows }
        return shows.filter { (counts[$0.rawValue] ?? 0) > 0 }
    }
}
