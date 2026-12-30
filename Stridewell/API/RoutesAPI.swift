//
//  RoutesAPI.swift
//  Stridewell
//

import Foundation

extension APIClient {

    /// Starts a search. `routeSuggestions` has its result later.
    func suggestRoutes(_ request: SuggestRoutesRequest) async -> ApiResult<RouteSuggestions> {
        await post(path: APIEndpoints.routesSuggest, body: request)
    }

    func routeSuggestions(id: String) async -> ApiResult<RouteSuggestions> {
        await get(path: "\(APIEndpoints.routesSuggest)/\(id)")
    }

    func savedRoutes() async -> ApiResult<SavedRoutesResponse> {
        await get(path: APIEndpoints.routes)
    }

    func saveRoute(_ route: PlannedRoute) async -> ApiResult<SavedRouteResponse> {
        await post(path: APIEndpoints.routes, body: SaveRouteRequest(route))
    }

    func deleteRoute(id: String) async -> ApiResult<EmptyResponse> {
        await request("DELETE", path: "\(APIEndpoints.routes)/\(id)")
    }
}
