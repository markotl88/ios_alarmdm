//
//  PodcastService.swift
//  AlarmDM
//
//  Created by Marko Stajic on 29.07.2024.
//

import Foundation

enum APIRouter: String {
    case webshop = "https://daskoimladja.bigcartel.com/"
    case livestream = "http://172.105.250.193:8000/stream"
    case podcasts = "http://podcast.daskoimladja.com/feed.xml"
    case phoneNumber = "+38166442266"
    case bankAccount = "325-9300600398707-66"
    case firebasePodcasts = "https://us-central1-dasko-i-mladja.cloudfunctions.net/getPodcasts"
    case firebaseLivestream = "https://us-central1-dasko-i-mladja.cloudfunctions.net/getLivestreamUrl"
    case firebaseShows = "https://us-central1-dasko-i-mladja.cloudfunctions.net/getShows"
    case firebaseFlags = "https://us-central1-dasko-i-mladja.cloudfunctions.net/getFlags"

    var url: String {
        self.rawValue
    }
}

extension String {
    var formattedCreatedDate: Date? {
        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ss.SSSZ" // Format for ISO 8601 date with milliseconds
        dateFormatter.locale = Locale(identifier: "en_US_POSIX") // Use POSIX locale to ensure consistency
        dateFormatter.timeZone = TimeZone(secondsFromGMT: 0) // Use UTC timezone for "Z"
        return dateFormatter.date(from: self)
    }
}

extension Date {
    var iso8601String: String {
        let isoFormatter = ISO8601DateFormatter()
        isoFormatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds] // Ensure milliseconds are included
        return isoFormatter.string(from: self)
    }
}
protocol PodcastServiceProtocol {
    func getPodcasts(for show: String?, page: Int?, date: String?, isBefore: Bool?, completion: @escaping (Result<PaginationDataResponse<PodcastResponse>, Error>) -> Void)
    func downloadPodcasts(from url: URL, completion: @escaping (Result<URL, Error>) -> Void, progressHandler: @escaping (Double) -> Void)
    func getLivestream(completion: @escaping (Result<URL, Error>) -> Void)
    /// How many episodes there are of each show. See ShowCatalog.
    func getShows(completion: @escaping (Result<ShowCountsResponse, Error>) -> Void)
    /// Which features this install gets. See FeatureFlags.
    func getFlags(installId: String, completion: @escaping (Result<FeatureFlagsResponse, Error>) -> Void)
}

extension PodcastServiceProtocol {
    /// Defaulted so a stand-in in a test only has to implement what the test
    /// is about.
    func getShows(completion: @escaping (Result<ShowCountsResponse, Error>) -> Void) {
        completion(.failure(NetworkError.unknown))
    }

    func getFlags(installId: String, completion: @escaping (Result<FeatureFlagsResponse, Error>) -> Void) {
        completion(.failure(NetworkError.unknown))
    }
}

final class PodcastService: PodcastServiceProtocol {
    private let networkManager: NetworkManaging
    
    init(networkManager: NetworkManaging = NetworkManager()) {
        self.networkManager = networkManager
    }
    
    func getPodcasts(for show: String?, page: Int? = nil, date: String?, isBefore: Bool?, completion: @escaping (Result<PaginationDataResponse<PodcastResponse>, any Error>) -> Void) {
        
        let address = APIRouter.firebasePodcasts.url
        var components = URLComponents(string: address)
        
        var queryItems = [URLQueryItem]()
        if let show = show {
            queryItems.append(URLQueryItem(name: "show", value: show))
        }
        if let page = page {
            queryItems.append(URLQueryItem(name: "page", value: String(page)))
        }
        if let date = date {
            queryItems.append(URLQueryItem(name: "date", value: date))
        }
        if let isBefore = isBefore {
            queryItems.append(URLQueryItem(name: "is_before", value: String(isBefore)))
        }
        components?.queryItems = queryItems
        
        guard let url = components?.url else {
            completion(.failure(NetworkError.urlNotValid(url: address)))
            return
        }
        
        networkManager.get(url: url, headers: nil, completion: completion)
    }
    
    func downloadPodcasts(from url: URL, completion: @escaping (Result<URL, Error>) -> Void, progressHandler: @escaping (Double) -> Void) {
        networkManager.downloadFile(from: url, completion: completion, progressHandler: progressHandler)
    }
    
    func getShows(completion: @escaping (Result<ShowCountsResponse, Error>) -> Void) {
        let address = APIRouter.firebaseShows.url

        guard let url = URL(string: address) else {
            completion(.failure(NetworkError.urlNotValid(url: address)))
            return
        }

        networkManager.get(url: url, headers: nil, completion: completion)
    }

    func getFlags(installId: String, completion: @escaping (Result<FeatureFlagsResponse, Error>) -> Void) {
        let address = APIRouter.firebaseFlags.url

        guard var components = URLComponents(string: address) else {
            completion(.failure(NetworkError.urlNotValid(url: address)))
            return
        }
        components.queryItems = [URLQueryItem(name: "id", value: installId)]

        guard let url = components.url else {
            completion(.failure(NetworkError.urlNotValid(url: address)))
            return
        }

        networkManager.get(url: url, headers: nil, completion: completion)
    }

    // Fetch the Livestream URL from Firebase
    func getLivestream(completion: @escaping (Result<URL, Error>) -> Void) {
        // Assuming you have a Firebase Cloud Function setup to return the livestream URL
        let address = APIRouter.firebaseLivestream.url
        
        guard let url = URL(string: address) else {
            completion(.failure(NetworkError.urlNotValid(url: address)))
            return
        }
        
        networkManager.get(url: url, headers: nil) { (result: Result<LivestreamResponse, Error>) in
            switch result {
            case .success(let response):
                if let url = URL(string: response.url) {
                    completion(.success(url))
                } else {
                    completion(.failure(NetworkError.dataNotValid))
                }
            case .failure(let error):
                completion(.failure(error))
            }
        }
    }
}

// MARK: - PaginationData
struct PaginationDataResponse<T: Codable>: Codable {
    let page: Int?
    let pageSize: Int?
    let totalItems: Int
    let totalPages: Int?
    let podcasts: [T]
}

struct LivestreamResponse: Codable {
    let url: String
}

/// What the backend says this install may see.
///
/// Every feature is optional and absent means off: a build that does not know
/// a flag the server has started sending ignores it, and a build that knows
/// one the server has stopped sending treats it as off rather than as missing.
struct FeatureFlagsResponse: Codable {
    struct Flags: Codable {
        let push: Bool?
        let radio: Bool?
    }

    /// Which group the backend put this install in. Nothing in the app branches
    /// on it - it is here so a log line can say why a feature is on.
    let cohort: String?
    let flags: Flags
}

/// What getShows answers: every show key the feed produces, with how many
/// episodes are filed under it.
struct ShowCountsResponse: Codable {
    struct Entry: Codable {
        let showType: String
        let episodes: Int
    }

    let totalItems: Int
    let shows: [Entry]
}
