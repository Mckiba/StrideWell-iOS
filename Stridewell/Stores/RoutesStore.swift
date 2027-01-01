//
//  RoutesStore.swift
//  Stridewell
//
//  Routes to choose from: what the last search found, and the athlete's saved
//  routes, which are also kept on the phone.
//

import CoreLocation
import Foundation

@Observable
final class RoutesStore {

    struct Visit: Equatable {
        let wish: RouteWish
        let origin: RouteOrigin
    }

    enum Search: Equatable {
        case idle
        case searching
        case found([PlannedRoute])
        /// Too little distance is left to get back, so this is the shortest way.
        case shortestWayBack(PlannedRoute)
        /// Nothing this long starts here.
        case none
        /// With where suggested routes do work, when the backend says so.
        case outsideMap(String?)
        /// Nil when the backend could not be reached.
        case failed(String?)

        /// False for a search that didn't work, which is worth another try.
        var isAnswered: Bool {
            switch self {
            case .idle, .searching, .failed: return false
            default:                         return true
            }
        }

        var routes: [PlannedRoute] {
            switch self {
            case .found(let routes):          return routes
            case .shortestWayBack(let route): return [route]
            default:                          return []
            }
        }
    }

    private(set) var search = Search.idle
    /// What the last search was for, and when it began.
    private(set) var request: SuggestRoutesRequest?
    private(set) var searchedAt: Date?
    /// The Routes page as it was left, so coming back finds the same list.
    @ObservationIgnored var lastVisit: Visit?
    /// The terrain and surface it used, which the workout can choose.
    private(set) var terrain: RouteTerrain?
    private(set) var surface: RouteSurface?

    /// Newest first.
    private(set) var saved: [PlannedRoute] = []
    /// False until the saved routes are known, from the phone or the backend.
    private(set) var hasLoadedSaved = false
    private(set) var couldNotLoadSaved = false

    @ObservationIgnored private let files: RouteFiles
    @ObservationIgnored private var userId: String?
    /// Counts the routes saved and removed here.
    @ObservationIgnored private var changes = 0

    /// The backend stops a search after 90 seconds.
    private static let patience = 120.0

    init(files: RouteFiles = RouteFiles()) {
        self.files = files
    }

    func isSaved(_ route: PlannedRoute) -> Bool { saved.contains { $0.id == route.id } }

    /// The saved copy, which carries the athlete's own name for it.
    func named(_ route: PlannedRoute) -> PlannedRoute { saved.first { $0.id == route.id } ?? route }

    // MARK: - Suggestions

    /// Runs until there is an answer. Cancelling it leaves the search unanswered.
    func suggest(_ request: SuggestRoutesRequest, apiClient: APIClient, wait: Duration = .milliseconds(700)) async {
        self.request = request
        search = .searching
        searchedAt = Date()
        terrain = request.terrain ?? terrain
        surface = request.surface ?? surface

        var answer = await apiClient.suggestRoutes(request)
        let deadline = Date().addingTimeInterval(Self.patience)
        var misses = 0
        while !Task.isCancelled, self.request == request {
            switch answer {
            case .success(let suggestions):
                misses = 0
                if let terrain = suggestions.terrain { self.terrain = terrain }
                if let surface = suggestions.surface { self.surface = surface }
                if suggestions.status != .pending {
                    search = Self.result(suggestions)
                    return
                }
                guard Date() < deadline else {
                    search = .failed(nil)
                    return
                }
                try? await Task.sleep(for: wait)
                guard !Task.isCancelled else { return }
                answer = await poll(suggestions.id, previous: suggestions, misses: &misses, apiClient: apiClient)
            case .failure(let status, let message):
                search = .failed(status == 400 ? message : nil)
                return
            }
        }
    }

    /// One lost answer doesn't end a search that takes half a minute.
    private func poll(_ id: String, previous: RouteSuggestions, misses: inout Int,
                      apiClient: APIClient) async -> ApiResult<RouteSuggestions> {
        let answer = await apiClient.routeSuggestions(id: id)
        guard case .failure(0, _) = answer, misses < 4 else { return answer }
        misses += 1
        try? await Task.sleep(for: .seconds(1))
        return await poll(id, previous: previous, misses: &misses, apiClient: apiClient)
    }

    private static func result(_ suggestions: RouteSuggestions) -> Search {
        let routes = suggestions.routes.map { PlannedRoute($0) }
        switch suggestions.status {
        case .found where !routes.isEmpty: return .found(routes)
        case .shortestWayBack:             return routes.first.map { .shortestWayBack($0) } ?? .none
        case .outsideMap:                  return .outsideMap(suggestions.message)
        case .found, .none:                return .none
        case .failed, .replaced, .pending: return .failed(nil)
        }
    }

    func clearSearch() {
        search = .idle
        request = nil
        lastVisit = nil
        terrain = nil
        surface = nil
    }

    // MARK: - Saved routes

    /// Shows the phone's copy at once, then the backend's.
    func loadSaved(userId: String?, apiClient: APIClient) async {
        guard let userId else { return }
        if self.userId != userId {
            self.userId = userId
            let kept = files.routes(for: userId)
            saved = kept ?? []
            hasLoadedSaved = kept != nil
        }
        couldNotLoadSaved = false
        var answer: ApiResult<SavedRoutesResponse>
        var changesBefore: Int
        repeat {
            // A list from before a save or a removal would undo it, so ask again.
            changesBefore = changes
            answer = await apiClient.savedRoutes()
            guard self.userId == userId else { return }
        } while changes != changesBefore
        if case .success(let response) = answer { setSaved(response.routes) } else { couldNotLoadSaved = true }
    }

    /// Returns what went wrong, or nil once the route is saved.
    func save(_ route: PlannedRoute, apiClient: APIClient) async -> String? {
        let userId = userId
        switch await apiClient.saveRoute(route) {
        case .success(let response):
            guard self.userId == userId else { return nil }
            changes += 1
            setSaved([response.route] + saved.filter { $0.id != response.route.id })
            return nil
        case .failure(let status, let message):
            return status == 0 ? "Check your connection and try again." : message
        }
    }

    func remove(_ route: PlannedRoute, apiClient: APIClient) async -> Bool {
        let userId = userId
        switch await apiClient.deleteRoute(id: route.id) {
        case .success, .failure(404, _):
            guard self.userId == userId else { return true }
            changes += 1
            setSaved(saved.filter { $0.id != route.id })
            return true
        case .failure:
            return false
        }
    }

    private func setSaved(_ routes: [PlannedRoute]) {
        saved = routes
        hasLoadedSaved = true
        if let userId { files.save(routes, for: userId) }
    }

    /// Signing out takes the phone's copy with it.
    func reset(userId: String?) {
        clearSearch()
        saved = []
        hasLoadedSaved = false
        couldNotLoadSaved = false
        self.userId = nil
        if let userId { files.remove(for: userId) }
    }
}

// MARK: - Files

/// The phone's copy of the saved routes, for when there is no connection.
nonisolated struct RouteFiles: Sendable {

    let directory: URL

    init(directory: URL = URL.applicationSupportDirectory.appending(path: "Routes")) {
        self.directory = directory
    }

    func routes(for userId: String) -> [PlannedRoute]? {
        try? JSONDecoder().decode([PlannedRoute].self, from: Data(contentsOf: file(userId)))
    }

    func save(_ routes: [PlannedRoute], for userId: String) {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? JSONEncoder().encode(routes).write(
            to: file(userId), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication]
        )
    }

    func remove(for userId: String) {
        try? FileManager.default.removeItem(at: file(userId))
    }

    private func file(_ userId: String) -> URL { directory.appending(path: "\(userId).json") }
}
