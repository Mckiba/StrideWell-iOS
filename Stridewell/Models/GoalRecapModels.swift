//
//  GoalRecapModels.swift
//  Stridewell
//
//  Goal recap of a completed or ended training cycle (GET /cycles/:id/recap)
//  and the race result an athlete records for it (POST /cycles/:id/race-result).
//  Every distance is in metres, every time in seconds, every pace in s/km.
//

import Foundation

// MARK: - Recap

struct GoalRecap: Codable, Equatable {
    let cycle_id: String
    var cycle_status: String? = nil          // "completed" | "ended_early", nil from an older server
    let status: String                       // "pending" | "ready" | "failed"
    let goal_label: String?
    let goal_type: String?                   // "race" | "fitness" | "base_building" | "return_to_running"
    let start_date: String                   // "YYYY-MM-DD"
    let end_date: String                     // "YYYY-MM-DD"
    let completed_at: String?
    let race_result: String?                 // "detected" | "manual" | "pending" | "did_not_race"
    let did_not_race_reason: String?         // "postponed" | "skipped" | "dnf"
    let headline: String
    let message: String
    let stats: RecapStats?                   // nil until the first build finishes
    let narrative: RecapNarrative?           // nil while the result is pending or when writing it failed
    let seen_at: String?
    let dismissed_at: String?

    var isPending: Bool { status == "pending" }
    var isFailed: Bool { status == "failed" }
    var isRace: Bool { goal_type == "race" }
    /// The athlete ended or replaced the goal before it was done: numbers only,
    /// with no race result and no coach's review.
    var isEndedEarly: Bool { cycle_status == "ended_early" }
    var isResultPending: Bool { race_result == "pending" && !isEndedEarly }

    /// What the coach's review section shows.
    var reviewState: ReviewState {
        if let narrative { return .written(narrative) }
        if isResultPending { return .awaitingResult }
        if isPending { return .writing }
        return .unavailable
    }

    enum ReviewState: Equatable {
        case written(RecapNarrative)
        /// The coach writes the review once the race result is in.
        case awaitingResult
        /// The recap is being (re)built.
        case writing
        /// The review could not be written; the server's headline and message stand in.
        case unavailable
    }
}

// MARK: - Stats

struct RecapStats: Codable, Equatable {
    let goal: Goal
    let period: Period
    let volume: Volume
    let consistency: Consistency
    let long_runs: LongRuns
    let fitness: Fitness
    let adjustments: Adjustments

    struct Goal: Codable, Equatable {
        let label: String?
        let goal_type: String
        let race_date: String?
        let distance_m: Double?
        let goal_time_s: Int?
        let race_result: String?
        let did_not_race_reason: String?
        let finish_time_s: Int?
        let goal_met: Bool?
        let margin_s: Int?                   // goal time minus finish time; positive is under goal
        let avg_pace_s_per_km: Double?
        let goal_pace_s_per_km: Double?
        let splits: [Split]
        let negative_split: Bool?
    }

    struct Split: Codable, Equatable {
        let lap: Int
        let distance_m: Double
        let duration_s: Int
        let pace_s_per_km: Double
    }

    struct Period: Codable, Equatable {
        let start_date: String
        let end_date: String
        let weeks: Int
    }

    struct Volume: Codable, Equatable {
        let total_distance_m: Double
        let plan_distance_m: Double          // the figure on the home card and widget
        let extra_distance_m: Double
        let total_time_s: Int
        let runs: Int
        let elevation_gain_m: Double
        let weekly: [Week]
        let biggest_week: BiggestWeek?
    }

    struct Week: Codable, Equatable {
        let week_start: String
        let distance_m: Double
        let plan_distance_m: Double
    }

    struct BiggestWeek: Codable, Equatable {
        let week_start: String
        let distance_m: Double
    }

    struct Consistency: Codable, Equatable {
        let planned_sessions: Int
        let completed_sessions: Int
        let completion_rate: Double?
        let longest_streak: Int              // planned sessions completed in a row
        let weeks_on_target: Int
    }

    struct LongRuns: Codable, Equatable {
        let first_m: Double?
        let longest_m: Double?
    }

    struct Fitness: Codable, Equatable {
        let threshold_pace_start_s_per_km: Double?
        let threshold_pace_end_s_per_km: Double?
        let easy_pace_start_s_per_km: Double?
        let easy_pace_end_s_per_km: Double?
    }

    struct Adjustments: Codable, Equatable {
        let count: Int
        let by_trigger: [String: Int]
    }
}

// MARK: - Narrative

struct RecapNarrative: Codable, Equatable {
    let headline: String
    let summary: String
    let went_well: [String]
    let to_work_on: [String]
    let carry_forward: [String]
    let next_step_suggestion: NextStep

    struct NextStep: Codable, Equatable {
        let choice: String                   // "race" | "fitness" | "maintain"
        let reason: String
    }
}

// MARK: - Race Result

/// Why the athlete did not run the race.
enum DidNotRaceReason: String, CaseIterable, Identifiable {
    case postponed
    case skipped
    case dnf

    var id: String { rawValue }

    var label: String {
        switch self {
        case .postponed: return "Postponed"
        case .skipped:   return "Skipped it"
        case .dnf:       return "Didn't finish"
        }
    }
}

/// Body of POST /cycles/:id/race-result. Exactly one field is set; the encoder
/// leaves out the others.
struct RaceResultRequest: Encodable, Equatable {
    let run_id: String?
    let finish_time_s: Int?
    let did_not_race: String?

    private init(run_id: String? = nil, finish_time_s: Int? = nil, did_not_race: String? = nil) {
        self.run_id = run_id
        self.finish_time_s = finish_time_s
        self.did_not_race = did_not_race
    }

    static func run(_ id: String) -> RaceResultRequest { RaceResultRequest(run_id: id) }
    static func finishTime(_ seconds: Int) -> RaceResultRequest { RaceResultRequest(finish_time_s: seconds) }
    static func didNotRace(_ reason: DidNotRaceReason) -> RaceResultRequest {
        RaceResultRequest(did_not_race: reason.rawValue)
    }

    /// Finish times the server accepts: one minute to 48 hours.
    static let finishTimeRange = 60...172_800
}

struct RaceResultResponse: Codable, Equatable {
    let cycle_id: String
    let race_result: String
    let did_not_race_reason: String?
    let finish_time_s: Int?
    let goal_met: Bool?
    let recap_status: String
    let headline: String
    let message: String
}
