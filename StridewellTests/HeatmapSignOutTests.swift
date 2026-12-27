//
//  HeatmapSignOutTests.swift
//  StridewellTests
//
//  The map behind the main screens must not outlive the account it was drawn for.
//

import CoreLocation
import XCTest
@testable import Stridewell

@MainActor
final class HeatmapSignOutTests: XCTestCase {

    private let firstUser = "heatmap-test-first"
    private let nextUser = "heatmap-test-next"
    private let location = CLLocationCoordinate2D(latitude: 47.61, longitude: -122.33)

    nonisolated private static let threeRuns =
        #"{"polylines":["_p~iF~ps|U_ulLnnqC_mqNvxq`@"],"run_count":3,"bounding_box":null}"#
    nonisolated private static let noRuns = #"{"polylines":[],"run_count":0,"bounding_box":null}"#

    override func setUp() {
        super.setUp()
        StubURLProtocol.reset()
        clearCache()
    }

    override func tearDown() {
        StubURLProtocol.reset()
        clearCache()
        super.tearDown()
    }

    /// Releasing a main-actor store inside a test aborts on the iOS 26.2
    /// simulator, so view models made here stay alive for the whole run.
    private static var keptViewModels: [HeatmapViewModel] = []

    private func makeViewModel(render: @escaping HeatmapViewModel.Renderer) -> HeatmapViewModel {
        let client = APIClient(
            tokenProvider: { nil },
            onUnauthorized: {},
            baseURL: URL(string: "http://stub.local")!,
            session: StubURLProtocol.makeSession()
        )
        let viewModel = HeatmapViewModel(apiClient: client, render: render)
        Self.keptViewModels.append(viewModel)
        return viewModel
    }

    private func clearCache() {
        HeatmapCache().clearAll(userId: firstUser)
        HeatmapCache().clearAll(userId: nextUser)
    }

    private func cachedImage(for userId: String) -> UIImage? {
        HeatmapCache().load(userId: userId, runCount: 3, hasLocation: true, isDark: false)
    }

    private func waitUntil(_ what: String, _ condition: () -> Bool) async throws {
        for _ in 0..<300 {
            if condition() { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTFail("Timed out waiting until \(what)")
    }

    private func settle() async throws {
        try await Task.sleep(for: .milliseconds(300))
    }

    // MARK: - Tests

    func testResetForgetsThePictureAndTheNextAccountLoadsItsOwn() async throws {
        StubURLProtocol.handler = { _ in .status(200, body: Self.threeRuns) }
        let viewModel = makeViewModel { _, _, _, _ in .testPicture }
        viewModel.load(userId: firstUser, userLocation: location)
        try await waitUntil("the first picture is ready") { viewModel.state.isReady }

        viewModel.reset()
        XCTAssertTrue(viewModel.state.isIdle, "Still \(viewModel.state)")

        StubURLProtocol.handler = { _ in .status(200, body: Self.noRuns) }
        viewModel.load(userId: nextUser, userLocation: location)
        try await waitUntil("the next account has loaded") { viewModel.state.isInsufficient }
    }

    func testPictureBeingDrawnAtSignOutIsDropped() async throws {
        StubURLProtocol.handler = { _ in .status(200, body: Self.threeRuns) }
        let gate = Gate()
        let viewModel = makeViewModel { _, _, _, _ in
            await gate.wait()
            return .testPicture
        }
        viewModel.load(userId: firstUser, userLocation: location)
        try await waitUntil("drawing has started") { gate.isWaiting }

        viewModel.reset()
        gate.open()
        try await settle()

        XCTAssertTrue(viewModel.state.isIdle, "Still \(viewModel.state)")
        XCTAssertNil(cachedImage(for: firstUser))
    }

    func testDrawingThatFailsAfterSignOutIsIgnored() async throws {
        StubURLProtocol.handler = { _ in .status(200, body: Self.threeRuns) }
        let gate = Gate()
        let viewModel = makeViewModel { _, _, _, _ in
            await gate.wait()
            throw HeatmapError.renderFailed
        }
        viewModel.load(userId: firstUser, userLocation: location)
        try await waitUntil("drawing has started") { gate.isWaiting }

        viewModel.reset()
        gate.open()
        try await settle()

        XCTAssertTrue(viewModel.state.isIdle, "Still \(viewModel.state)")
    }

    /// Several screens show the map, so a load can start while another is running.
    func testEveryLoadInFlightAtSignOutIsDropped() async throws {
        StubURLProtocol.handler = { _ in .delayed(0.1, .status(200, body: Self.threeRuns)) }
        let viewModel = makeViewModel { _, _, _, _ in .testPicture }
        viewModel.load(userId: firstUser, userLocation: location)
        viewModel.load(userId: firstUser, userLocation: location)
        try await waitUntil("a request is sent") { !StubURLProtocol.paths().isEmpty }

        viewModel.reset()
        try await settle()

        XCTAssertTrue(viewModel.state.isIdle, "Still \(viewModel.state)")
        XCTAssertNil(cachedImage(for: firstUser))
    }
}

// MARK: - Helpers

/// Holds a stubbed drawing until the test lets it finish.
@MainActor
private final class Gate {
    private var continuation: CheckedContinuation<Void, Never>?

    var isWaiting: Bool { continuation != nil }

    func wait() async {
        await withCheckedContinuation { continuation = $0 }
    }

    func open() {
        continuation?.resume()
        continuation = nil
    }
}

private extension HeatmapState {
    var isIdle: Bool { if case .idle = self { true } else { false } }
    var isReady: Bool { if case .ready = self { true } else { false } }
    var isInsufficient: Bool { if case .insufficient = self { true } else { false } }
}

private extension UIImage {
    static var testPicture: UIImage {
        UIGraphicsImageRenderer(size: CGSize(width: 4, height: 4)).image { context in
            UIColor.blue.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 4, height: 4))
        }
    }
}
