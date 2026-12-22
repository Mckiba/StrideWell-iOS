//
//  NextPlanModels.swift
//  Stridewell
//
//  The "What's next" choice after a completed goal (POST /cycles/next), the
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

    static let fitness = NextPlanRequest(choice: NextPlanChoice.fitness.rawValue)
    static let maintain = NextPlanRequest(choice: NextPlanChoice.maintain.rawValue)

    static func race(date: String, distanceM: Double, goalTimeS: Int?, name: String?) -> NextPlanRequest {
        NextPlanRequest(choice: NextPlanChoice.race.rawValue, race_date: date, race_distance_m: distanceM,
                        goal_time_s: goalTimeS, race_name: name)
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
    let created_at: String?

    init(status: String, request_id: String? = nil, choice: String? = nil,
         plan_version_id: String? = nil, cycle_id: String? = nil, created_at: String? = nil) {
        self.status = status
        self.request_id = request_id
        self.choice = choice
        self.plan_version_id = plan_version_id
        self.cycle_id = cycle_id
        self.created_at = created_at
    }

    var isBuilding: Bool { status == "building" }
    var isReady: Bool { status == "ready" && plan_version_id != nil }
    /// A build the athlete can come back to: still running, or waiting for confirmation.
    var isOpen: Bool { isBuilding || isReady }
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

    /// Race distances the form offers.
    static let standardDistances: [(label: String, meters: Double)] = [
        ("5K", 5000), ("10K", 10000), ("Half", 21097), ("Marathon", 42195),
    ]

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
        .race(date: DateUtils.format(date), distanceM: distanceM, goalTimeS: goalTimeS, name: trimmedName)
    }
}
