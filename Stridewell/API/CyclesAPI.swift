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

    // MARK: - What's Next

    /// Records the athlete's choice after a completed goal. Race and fitness start
    /// a plan build (202); maintain is only recorded (200). 400 for an invalid body
    /// or race date, 409 off the recovery cycle or while a build runs, 503 when the
    /// build could not be queued.
    func requestNextPlan(_ request: NextPlanRequest) async -> ApiResult<NextPlanStartResponse> {
        await post(path: APIEndpoints.cyclesNext, body: request)
    }

    /// The latest race or fitness build.
    func nextPlanStatus() async -> ApiResult<NextPlanStatus> {
        await get(path: APIEndpoints.cyclesNextStatus)
    }

    /// Starts the ready plan: activates its goal and makes it the current plan.
    /// 400 for another version than the ready one, 404 without a request, 409 when
    /// the plan is not ready or the athlete is no longer recovering.
    func confirmNextPlan(planVersionId: String) async -> ApiResult<NextPlanConfirmResponse> {
        await post(path: APIEndpoints.cyclesNextConfirm, body: ConfirmNextPlanRequest(plan_version_id: planVersionId))
    }
}

private struct ConfirmNextPlanRequest: Encodable {
    let plan_version_id: String
}
