//
//  CyclesAPI.swift
//  Stridewell
//

import Foundation

extension APIClient {

    /// The goal recap of a completed cycle. 404 when the cycle has no recap.
    func goalRecap(cycleId: String) async -> ApiResult<GoalRecap> {
        await get(path: "\(APIEndpoints.cycles)/\(cycleId)/recap")
    }

    /// Records that the athlete opened the recap. 204.
    func markRecapSeen(cycleId: String) async -> ApiResult<EmptyResponse> {
        await request("POST", path: "\(APIEndpoints.cycles)/\(cycleId)/recap/seen")
    }

    /// Hides the goal widget on the home screen. 204.
    func dismissRecap(cycleId: String) async -> ApiResult<EmptyResponse> {
        await request("POST", path: "\(APIEndpoints.cycles)/\(cycleId)/recap/dismiss")
    }

    /// Records the race result of a race cycle whose result is pending, then
    /// rebuilds its recap. 409 once a result is recorded, 422 for an unknown run.
    func recordRaceResult(cycleId: String, _ result: RaceResultRequest) async -> ApiResult<RaceResultResponse> {
        await post(path: "\(APIEndpoints.cycles)/\(cycleId)/race-result", body: result)
    }
}
