//
//  NextPlanModels.swift
//  Stridewell
//
//  The athlete's next plan, chosen after a goal ends ("What's next") or in
//  place of the active one ("Your goal"): the choice (POST /cycles/next), the
//  build it starts (GET /cycles/next/status) and its confirmation
//  (POST /cycles/next/confirm).
//

import Foundation

// MARK: - Choice

/// The three options offered once a goal is complete.
enum NextPlanChoice: String, CaseIterable, Identifiable {
    case race
    case fitness
    case maintain

    var id: String { rawValue }

    var title: String {
        switch self {
        case .race:     return "Train for a new race"
        case .fitness:  return "Keep building fitness"
        case .maintain: return "Recover and maintain"
        }
    }

    var subtitle: String {
        switch self {
        case .race:     return "Pick a distance and date. Your next plan starts from the fitness you just built."
        case .fitness:  return "An 8-week block to lock in this fitness, no race required."
        case .maintain: return "Easy running for now. Choose your next goal when you are ready."
        }
    }
}

// MARK: - Request

/// Body of POST /cycles/next. The encoder leaves out unset fields; the server
/// rejects keys that don't belong to the choice.
struct NextPlanRequest: Encodable, Equatable {
    let choice: String
    var race_date: String? = nil
    var race_distance_m: Double? = nil
    var goal_time_s: Int? = nil
    var race_name: String? = nil
    /// Set only when the active race moves to a new date or goal time.
    var same_race: Bool? = nil

    static let fitness = NextPlanRequest(choice: NextPlanChoice.fitness.rawValue)
    static let maintain = NextPlanRequest(choice: NextPlanChoice.maintain.rawValue)

    static func race(date: String, distanceM: Double, goalTimeS: Int?, name: String?) -> NextPlanRequest {
        NextPlanRequest(choice: NextPlanChoice.race.rawValue, race_date: date, race_distance_m: distanceM,
                        goal_time_s: goalTimeS, race_name: name)
    }

    /// The active race with a new date or goal time. The server keeps its name.
    /// Leaving out the goal time removes it.
    static func sameRace(date: String, distanceM: Double, goalTimeS: Int?) -> NextPlanRequest {
        NextPlanRequest(choice: NextPlanChoice.race.rawValue, race_date: date, race_distance_m: distanceM,
                        goal_time_s: goalTimeS, same_race: true)
    }
}

extension NextPlanRequest {

    /// The request a build was started with, from its status. Nil when the
    /// status doesn't say enough to send it again.
    init?(status: NextPlanStatus) {
        switch status.choice {
        case NextPlanChoice.fitness.rawValue:
            self = .fitness
        case NextPlanChoice.race.rawValue:
            guard let date = status.race_date, let distance = status.race_distance_m else { return nil }
            self = status.isSameRace
                ? .sameRace(date: date, distanceM: distance, goalTimeS: status.goal_time_s)
                : .race(date: date, distanceM: distance, goalTimeS: status.goal_time_s, name: status.race_name)
        default:
            return nil
        }
    }
}

/// 202 for race and fitness (`status: "building"`), 200 for maintain
/// (`status: "recorded"`, no request id).
struct NextPlanStartResponse: Codable, Equatable {
    let choice: String
    let request_id: String?
    let status: String
}

// MARK: - Status

/// The latest race or fitness build. `{ "status": "none" }` when there is none.
struct NextPlanStatus: Codable, Equatable {
    let status: String                   // "none" | "building" | "ready" | "failed" | "confirmed" | "superseded"
    let request_id: String?
    let choice: String?                  // "race" | "fitness"
    let plan_version_id: String?         // set when ready or confirmed
    let cycle_id: String?
    let created_at: String?              // server timestamp, "2026-12-21 10:00:00+00"
    // What was asked for. The race fields are nil for fitness.
    let same_race: Bool?
    let race_date: String?               // "YYYY-MM-DD"
    let race_distance_m: Double?
    let race_name: String?
    let goal_time_s: Int?

    init(status: String, request_id: String? = nil, choice: String? = nil,
         plan_version_id: String? = nil, cycle_id: String? = nil, created_at: String? = nil,
         same_race: Bool? = nil, race_date: String? = nil, race_distance_m: Double? = nil,
         race_name: String? = nil, goal_time_s: Int? = nil) {
        self.status = status
        self.request_id = request_id
        self.choice = choice
        self.plan_version_id = plan_version_id
        self.cycle_id = cycle_id
        self.created_at = created_at
        self.same_race = same_race
        self.race_date = race_date
        self.race_distance_m = race_distance_m
        self.race_name = race_name
        self.goal_time_s = goal_time_s
    }

    /// A build that was just started with `request`.
    init(building request: NextPlanRequest, requestId: String) {
        self.init(status: "building", request_id: requestId, choice: request.choice,
                  same_race: request.same_race, race_date: request.race_date,
                  race_distance_m: request.race_distance_m, race_name: request.race_name,
                  goal_time_s: request.goal_time_s)
    }

    /// The active race with a new date or goal time, rather than a new goal.
    var isSameRace: Bool { same_race == true }

    var isBuilding: Bool { status == "building" }
    var isReady: Bool { status == "ready" && plan_version_id != nil }
    /// A build the athlete can come back to: still running, or waiting for confirmation.
    var isOpen: Bool { isBuilding || isReady }

    /// A failed build from the last few days that can be sent again as it was.
    /// Older ones are left alone: the server reports the latest build forever.
    func isRecentFailure(now: Date = Date()) -> Bool {
        guard status == "failed", NextPlanRequest(status: self) != nil,
              let created = created_at.flatMap({ DateUtils.parseServerTimestamp($0) }) else { return false }
        return now.timeIntervalSince(created) < 3 * 24 * 3600
    }
}

struct NextPlanConfirmResponse: Codable, Equatable {
    let status: String
    let cycle_id: String
    let plan_version_id: String
}

// MARK: - Race Goal

/// The race goal form: distance, date, target time and race name.
struct RaceGoalDraft: Equatable {

    var distanceM: Double = 21_097
    var date: Date = Calendar.current.date(byAdding: .day, value: 84, to: Date()) ?? Date()
    /// Target finish time in seconds. Nil for no target.
    var goalTimeS: Int? = nil
    var name: String = ""
    /// The race being trained for: only its date and goal time can change.
    var isSameRace = false
    /// The distance of the race being trained for is known, so it can't change.
    var isDistanceFixed = false

    /// Race distances the form offers.
    static let standardDistances: [(label: String, meters: Double)] = [
        ("5K", 5000), ("10K", 10000), ("Half", 21097), ("Marathon", 42195),
    ]

    /// "Half", "Marathon", or the distance itself for any other race. The goal
    /// holds the exact distance, such as 21097.5 for a half.
    func distanceName(unit: UnitSystem) -> String {
        Self.standardDistance(near: distanceM)?.label ?? FormatUtils.distance(distanceM, unit: unit)
    }

    static func standardDistance(near meters: Double) -> (label: String, meters: Double)? {
        standardDistances.first { abs($0.meters - meters) / $0.meters < 0.02 }
    }

    /// Target times the server accepts: ten minutes to 48 hours.
    static let goalTimeRange = 600...172_800
    /// Longest race name the server accepts.
    static let maxNameLength = 100
    /// How far ahead a race can be.
    static let maxLeadDays = 365

    /// Earliest and latest race dates, as the server counts them from the
    /// athlete's local today.
    static func dateRange(today: Date = Date(), calendar: Calendar = .current) -> ClosedRange<Date> {
        let start = calendar.startOfDay(for: today)
        let first = calendar.date(byAdding: .day, value: 1, to: start) ?? start
        let last = calendar.date(byAdding: .day, value: maxLeadDays, to: start) ?? first
        return first...last
    }

    /// Why the form can't be sent yet, or nil when it can.
    func validationError(today: Date = Date(), calendar: Calendar = .current) -> String? {
        let day = calendar.startOfDay(for: date)
        let range = Self.dateRange(today: today, calendar: calendar)
        if day < range.lowerBound { return "Pick a race date after today." }
        if day > range.upperBound { return "Pick a race date within the next year." }
        if let goalTimeS, !Self.goalTimeRange.contains(goalTimeS) {
            return "Enter a target time of at least 10 minutes, or clear it."
        }
        return nil
    }

    var trimmedName: String? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : String(trimmed.prefix(Self.maxNameLength))
    }

    var request: NextPlanRequest {
        isSameRace
            ? .sameRace(date: DateUtils.format(date), distanceM: distanceM, goalTimeS: goalTimeS)
            : .race(date: DateUtils.format(date), distanceM: distanceM, goalTimeS: goalTimeS, name: trimmedName)
    }
}
