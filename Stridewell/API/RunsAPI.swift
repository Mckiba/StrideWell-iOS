//
//  RunsAPI.swift
//  Stridewell
//

import Foundation

extension APIClient {

    /// Fetch the N most recent runs. Defaults to 3. Used by HomeScreen.
    func recentRuns(limit: Int = 3) async -> ApiResult<RecentRunsResponse> {
        await get(path: "\(APIEndpoints.runsRecent)?limit=\(limit)")
    }

    /// Save a run recorded in the app. Sending the same run again returns the saved one.
    func recordRun(_ run: RecordedRunRequest) async -> ApiResult<RecordedRunResponse> {
        await post(path: APIEndpoints.runs, body: run)
    }

    /// Fetch all synced runs within the 7-day week starting on `monday`.
    /// Used by PlanScreen weekly overview card.
    func runsForWeek(monday: Date) async -> ApiResult<RecentRunsResponse> {
        let from = DateUtils.format(monday)
        let to   = DateUtils.format(Calendar.current.date(byAdding: .day, value: 6, to: monday)!)
        return await get(path: "\(APIEndpoints.runsRecent)?limit=14&date_from=\(from)&date_to=\(to)")
    }

    /// Fetch full run detail: metadata, splits (lap or computed), and stream arrays.
    func runDetail(runId: String) async -> ApiResult<RunDetailResponse> {
        await get(path: "\(APIEndpoints.runDetail)/\(runId)")
    }

    /// Send a saved recording to Strava, or try again after a failure.
    func uploadToStrava(runId: String) async -> ApiResult<StravaUploadResponse> {
        await request("POST", path: "\(APIEndpoints.runDetail)/\(runId)/strava-upload")
    }

    /// Paginated run list with optional server-side search and date filter.
    /// Used by AllActivitiesScreen.
    func activities(limit: Int, offset: Int, search: String, date: Date?) async -> ApiResult<RecentRunsResponse> {
        var path = "\(APIEndpoints.runsRecent)?limit=\(limit)&offset=\(offset)"
        if !search.isEmpty, let encoded = search.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) {
            path += "&search=\(encoded)"
        }
        if let date {
            path += "&date=\(DateUtils.format(date))"
        }
        return await get(path: path)
    }

    /// Paginated runs whose local start date is within `from`...`to` (inclusive),
    /// with plan days for plan-linked runs. Used by the Activities overview.
    func activities(from: Date, to: Date, limit: Int, offset: Int) async -> ApiResult<RecentRunsResponse> {
        let path = "\(APIEndpoints.runsRecent)?limit=\(limit)&offset=\(offset)"
            + "&date_from=\(DateUtils.format(from))&date_to=\(DateUtils.format(to))&include_plan_day=true"
        return await get(path: path)
    }

    /// Totals and chart buckets for one Activities period. `start` is ignored for `.all`.
    func runSummary(range: ActivityRange, start: Date?) async -> ApiResult<RunSummaryResponse> {
        var path = "\(APIEndpoints.runsSummary)?range=\(range.rawValue)"
        if let start, range != .all {
            path += "&start=\(DateUtils.format(start))"
        }
        return await get(path: path)
    }
}
