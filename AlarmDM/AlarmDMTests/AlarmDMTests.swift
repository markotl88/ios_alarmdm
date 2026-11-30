//
//  AlarmDMTests.swift
//  AlarmDMTests
//
//  Created by Marko Stajic on 29.07.2024.
//

import Combine
import XCTest
@testable import AlarmDM

final class AlarmDMTests: XCTestCase {

    func testDefaultNetworkSessionUsesConfiguredTimeouts() {
        let manager = NetworkManager()
        defer { manager.session.invalidateAndCancel() }
        XCTAssertEqual(manager.session.configuration.timeoutIntervalForRequest, 15)
        XCTAssertEqual(manager.session.configuration.timeoutIntervalForResource, 180)
    }

    func testInjectedNetworkSessionKeepsItsConfiguration() {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 7
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }
        let manager = NetworkManager(session: session)
        XCTAssertTrue(manager.session === session)
        XCTAssertEqual(manager.session.configuration.timeoutIntervalForRequest, 7)
    }

    override func setUpWithError() throws {
        // Put setup code here. This method is called before the invocation of each test method in the class.
    }

    override func tearDownWithError() throws {
        // Put teardown code here. This method is called after the invocation of each test method in the class.
    }

    func testExample() throws {
        // This is an example of a functional test case.
        // Use XCTAssert and related functions to verify your tests produce the correct results.
        // Any test you write for XCTest can be annotated as throws and async.
        // Mark your test throws to produce an unexpected failure when your test encounters an uncaught error.
        // Mark your test async to allow awaiting for asynchronous code to complete. Check the results with assertions afterwards.
    }

    func testPerformanceExample() throws {
        // This is an example of a performance test case.
        self.measure {
            // Put the code you want to measure the time of here.
        }
    }

}


/// The Shows tab lists what exists, which is a question only the server can
/// answer. These are here because the first attempt answered it from the
/// episode cache, and the cache is page one of a paginated feed: every show
/// that had not published in the last hundred episodes disappeared from the
/// one list it could be opened from.
final class ShowCatalogTests: XCTestCase {

    private var defaults: UserDefaults!
    private var suite: String!

    override func setUp() {
        super.setUp()
        suite = "ShowCatalogTests-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suite)
        super.tearDown()
    }

    func testEveryShowIsListedUntilTheServerHasAnswered() {
        let catalog = ShowCatalog(service: FakeShowService(answer: nil), defaults: defaults)

        XCTAssertEqual(catalog.shows(among: Show.listed), Show.listed)
    }

    func testOnlyShowsTheServerCountedAreListed() {
        let service = FakeShowService(answer: ShowCountsResponse(
            totalItems: 12,
            shows: [
                .init(showType: Show.alarmSaDaskomIMladjom.rawValue, episodes: 10),
                // Not in the last hundred episodes, and still a show with
                // eight of them behind it.
                .init(showType: Show.falis.rawValue, episodes: 8),
            ]
        ))
        let catalog = ShowCatalog(service: service, defaults: defaults)
        catalog.refresh()

        let listed = waitForCounts(catalog)
        XCTAssertTrue(listed.contains(.alarmSaDaskomIMladjom))
        XCTAssertTrue(listed.contains(.falis), "a show nobody has fetched is still a show")
        XCTAssertFalse(listed.contains(.citanjac), "and one the server does not count is not")
    }

    func testAnEmptyAnswerIsNotTakenAsAnAnswer() {
        let catalog = ShowCatalog(service: FakeShowService(answer: ShowCountsResponse(totalItems: 0, shows: [])),
                                  defaults: defaults)
        catalog.refresh()
        flush()

        // A feed that failed to parse would otherwise empty the Shows tab on
        // every device that asked.
        XCTAssertEqual(catalog.shows(among: Show.listed), Show.listed)
    }

    func testAnArrivingAnswerIsAnnounced() {
        // What CarPlay leans on: a list already drawn has to be told, because
        // the answer usually lands just after the car connects. The wiring in
        // CarPlaySceneDelegate is not exercised here - this is the signal it
        // subscribes to.
        let service = FakeShowService(answer: ShowCountsResponse(
            totalItems: 8,
            shows: [.init(showType: Show.falis.rawValue, episodes: 8)]
        ))
        let catalog = ShowCatalog(service: service, defaults: defaults)

        let announced = expectation(description: "counts changed")
        let subscription = catalog.didChange.sink { announced.fulfill() }
        defer { subscription.cancel() }

        catalog.refresh()
        wait(for: [announced], timeout: 1)
        XCTAssertEqual(catalog.shows(among: Show.listed), [.falis])
    }

    func testCountsSurviveALaunchWithNoNetwork() {
        let service = FakeShowService(answer: ShowCountsResponse(
            totalItems: 8,
            shows: [.init(showType: Show.falis.rawValue, episodes: 8)]
        ))
        let first = ShowCatalog(service: service, defaults: defaults)
        first.refresh()
        _ = waitForCounts(first)

        let next = ShowCatalog(service: FakeShowService(answer: nil), defaults: defaults)
        XCTAssertEqual(next.shows(among: Show.listed), [.falis])
    }

    // MARK: - Helpers

    /// The answer is published on the main queue, so give it a runloop.
    private func waitForCounts(_ catalog: ShowCatalog) -> [Show] {
        flush()
        return catalog.shows(among: Show.listed)
    }

    private func flush() {
        let drained = expectation(description: "main queue")
        DispatchQueue.main.async { drained.fulfill() }
        wait(for: [drained], timeout: 1)
    }
}

private final class FakeShowService: PodcastServiceProtocol {

    private let answer: ShowCountsResponse?

    init(answer: ShowCountsResponse?) {
        self.answer = answer
    }

    func getShows(completion: @escaping (Result<ShowCountsResponse, Error>) -> Void) {
        if let answer {
            completion(.success(answer))
        } else {
            completion(.failure(NetworkError.unknown))
        }
    }

    // Not what these tests are about.
    func getPodcasts(for show: String?, page: Int?, date: String?, isBefore: Bool?,
                     completion: @escaping (Result<PaginationDataResponse<PodcastResponse>, Error>) -> Void) {}
    func downloadPodcasts(from url: URL, completion: @escaping (Result<URL, Error>) -> Void,
                          progressHandler: @escaping (Double) -> Void) {}
    func getLivestream(completion: @escaping (Result<URL, Error>) -> Void) {}
}
