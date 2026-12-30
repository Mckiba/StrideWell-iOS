//
//  RunFormat.swift
//  Stridewell
//
//  Wording and numbers for the recording screens and the lock screen.
//

import Foundation

struct RunFormat {
    let unit: UnitSystem

    static let missing = "--"

    var distanceUnit: String { unit == .metric ? "km" : "mi" }
    var distanceName: String { FormatUtils.distanceUnitName(unit) }
    var paceUnit: String { unit == .metric ? "/km" : "/mi" }
    var climbUnit: String { FormatUtils.elevationUnit(unit) }
    var lapName: String { unit == .metric ? "Km" : "Mile" }
    /// "mile" or "kilometer".
    var distanceWord: String { unit == .metric ? "kilometer" : "mile" }

    // MARK: - Numbers

    /// Two decimals, rounded down so a distance never shows before it is run.
    func distance(_ metres: Double) -> String {
        let hundredths = (FormatUtils.distanceValue(max(metres, 0), unit: unit) * 100 + 0.0001).rounded(.down)
        return String(format: "%.2f", hundredths / 100)
    }

    /// What is left, rounded up so it adds up with the distance above.
    private func distanceLeft(_ metres: Double) -> String {
        let hundredths = (FormatUtils.distanceValue(max(metres, 0), unit: unit) * 100 - 0.0001).rounded(.up)
        return String(format: "%.2f", max(hundredths, 0) / 100)
    }

    /// "6 miles", "6.2 miles", "1 mile".
    func distanceWords(_ metres: Double) -> String {
        let number = distanceShort(metres)
        return "\(number) \(distanceWord)\(number == "1" ? "" : "s")"
    }

    /// One decimal, or none for a whole number: "6", "6.2".
    func distanceShort(_ metres: Double) -> String {
        let tenths = (FormatUtils.distanceValue(metres, unit: unit) * 10).rounded() / 10
        return tenths == tenths.rounded() ? String(format: "%.0f", tenths) : String(format: "%.1f", tenths)
    }

    func time(_ seconds: Double) -> String {
        FormatUtils.raceTime(Int(max(seconds, 0)))
    }

    func pace(_ secondsPerKm: Double?) -> String {
        guard let secondsPerKm, secondsPerKm.isFinite, secondsPerKm < 3600 else { return Self.missing }
        return FormatUtils.paceClock(secondsPerKm, unit: unit)
    }

    func climb(_ metres: Double) -> String {
        "\(Int(FormatUtils.elevationValue(metres, unit: unit).rounded()))"
    }

    // MARK: - Stats

    func currentPace(_ metrics: RunMetrics) -> RunStat {
        RunStat(label: "Pace", value: pace(metrics.currentPace), unit: metrics.currentPace == nil ? "" : paceUnit)
    }

    func averagePace(_ metrics: RunMetrics) -> RunStat {
        RunStat(label: "Avg. Pace", value: pace(metrics.averagePace), unit: metrics.averagePace == nil ? "" : paceUnit)
    }

    func climbed(_ metrics: RunMetrics) -> RunStat? {
        metrics.gain.map { RunStat(label: "Climbed", value: climb($0), unit: climbUnit) }
    }

    func descended(_ metrics: RunMetrics) -> RunStat? {
        metrics.loss.map { RunStat(label: "Descended", value: climb($0), unit: climbUnit) }
    }

    func cadence(_ spm: Double?) -> RunStat? {
        spm.map { RunStat(label: "Cadence", value: "\(Int($0.rounded()))", unit: "spm") }
    }

    /// During a run: "--" while the athlete's sensor has nothing to say.
    func heartRate(_ metrics: RunMetrics, hasSensor: Bool) -> RunStat? {
        guard hasSensor || metrics.heartRate != nil else { return nil }
        return RunStat(label: "Heart Rate", value: metrics.heartRate.map(String.init) ?? Self.missing,
                       unit: metrics.heartRate == nil ? "" : "bpm")
    }

    func averageHeartRate(_ metrics: RunMetrics) -> RunStat? {
        metrics.averageHeartRate.map { RunStat(label: "Avg. HR", value: "\($0)", unit: "bpm") }
    }

    func maxHeartRate(_ metrics: RunMetrics) -> RunStat? {
        metrics.maxHeartRate.map { RunStat(label: "Max HR", value: "\($0)", unit: "bpm") }
    }

    func calories(_ metrics: RunMetrics, weightKg: Double?) -> RunStat? {
        weightKg.map {
            RunStat(label: "Calories", value: "\(Calories.estimate(distance: metrics.distance, weightKg: $0))",
                    unit: "kcal")
        }
    }

    /// What is left to the target, or what was run past it.
    func remaining(_ progress: RunProgress?) -> RunStat? {
        guard let progress else { return nil }
        let label = progress.isReached ? "Extra" : "Remaining"
        let amount = abs(progress.remaining)
        switch progress.target.kind {
        case .distance:
            return RunStat(label: label, value: progress.isReached ? distance(amount) : distanceLeft(amount), unit: distanceUnit)
        case .time:
            return RunStat(label: label, value: time(amount.rounded(progress.isReached ? .down : .up)))
        }
    }

    /// The same, beside what is left of a route.
    func leftToGoal(_ progress: RunProgress?) -> RunStat? {
        guard let progress, let stat = remaining(progress) else { return nil }
        return progress.isReached ? stat : RunStat(label: "Left to goal", value: stat.value, unit: stat.unit)
    }

    /// Total time at a distance target, or total distance at a time target.
    /// Nothing to estimate once it is reached.
    func estimatedFinish(_ progress: RunProgress?) -> RunStat? {
        guard let progress, !progress.isReached else { return nil }
        guard let finish = progress.estimatedFinish else {
            return RunStat(label: "Est. finish", value: Self.missing)
        }
        switch progress.target.kind {
        case .distance: return RunStat(label: "Est. finish", value: time(finish))
        case .time:     return RunStat(label: "Est. finish", value: distance(finish), unit: distanceUnit)
        }
    }

    // MARK: - Routes

    /// "5.91 mi, 104 ft climb"
    func routeSummary(_ route: PlannedRoute) -> String {
        "\(distance(route.distance_m)) \(distanceUnit), \(climb(route.climb_m)) \(climbUnit) climb"
    }

    /// "53 min", "2 hr 6 min".
    func routeTime(_ route: PlannedRoute) -> String { minutesWords(route.duration_s) }

    func routeStats(_ route: PlannedRoute) -> [RunStat] {
        let minutes = Int((route.duration_s / 60).rounded())
        return [
            RunStat(label: "Distance", value: distance(route.distance_m), unit: distanceUnit),
            RunStat(label: "Climb", value: climb(route.climb_m), unit: climbUnit),
            minutes < 60 ? RunStat(label: "Est. time", value: "\(minutes)", unit: "min")
                : RunStat(label: "Est. time", value: String(format: "%d:%02d", minutes / 60, minutes % 60), unit: "hr")
        ]
    }

    /// "6-mile", "45-minute".
    func loopLength(_ target: RunGoal) -> String {
        switch target.kind {
        case .distance: return "\(distanceShort(target.value))-\(distanceWord)"
        case .time:     return "\(Int((target.value / 60).rounded()))-minute"
        }
    }

    func savedCount(_ count: Int) -> String { "\(count) saved route\(count == 1 ? "" : "s")" }

    /// "Created on December 21, 2026"
    func savedOn(_ route: PlannedRoute) -> String? {
        guard let text = route.created_at,
              let date = try? Date(text, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: text.contains("."))) else { return nil }
        return "Created on \(date.formatted(.dateTime.month(.wide).day().year()))"
    }

    /// "The shortest way back is 3.1 miles, 0.5 more than you have left"
    func shortestWayBack(_ metres: Double, left: Double?) -> String {
        let way = "The shortest way back is \(distanceWords(metres))"
        guard let left, metres > left else { return way }
        let extra = distanceShort(metres - left)
        return Double(extra) == 0 ? way : "\(way), \(extra) more than you have left"
    }

    /// "161 to 234 ft"
    func heights(_ elevation: [Double]) -> String? {
        guard let low = elevation.min(), let high = elevation.max() else { return nil }
        return "\(climb(low)) to \(climb(high)) \(climbUnit)"
    }

    /// "187 ft at 1.24 mi".
    func height(on line: RouteLine, at along: Double) -> String? {
        line.elevation(at: along).map { "\(climb($0)) \(climbUnit) at \(distance(along)) \(distanceUnit)" }
    }

    func leftOnRoute(_ progress: RouteProgress) -> RunStat {
        RunStat(label: "Left on route", value: distanceLeft(progress.left), unit: distanceUnit)
    }

    func climbLeft(_ progress: RouteProgress) -> RunStat {
        RunStat(label: "Climb left", value: climb(progress.climbLeft), unit: climbUnit)
    }

    /// Total time at the end of the route, at the average pace so far.
    func routeFinish(_ progress: RouteProgress, _ metrics: RunMetrics) -> RunStat {
        RunStat(label: "Est. finish", value: metrics.averagePace.map { time(metrics.moving + $0 * progress.left / 1000) }
            ?? Self.missing)
    }

    /// "190 ft" near by, "0.4 mi" further away.
    func away(_ metres: Double) -> String {
        guard metres >= (unit == .metric ? 1000 : 160.9344) else {
            let amount = FormatUtils.elevationValue(metres, unit: unit) / 10
            return "\(Int(amount.rounded()) * 10) \(climbUnit)"
        }
        let far = FormatUtils.distanceValue(metres, unit: unit)
        return "\(String(format: far < 10 ? "%.1f" : "%.0f", far)) \(distanceUnit)"
    }

    /// "0.1 mi to the start, straight ahead"
    func toStart(_ distance: Double, direction: Double, heading: Double?) -> String {
        "\(away(distance)) to the start, \(Self.way(direction, heading: heading))"
    }

    /// From where the athlete is heading, or by compass before they move.
    static func way(_ direction: Double, heading: Double?) -> String {
        guard let heading else {
            let names = ["north", "northeast", "east", "southeast", "south", "southwest", "west", "northwest"]
            return "to the \(names[Int((direction / 45).rounded()) % 8])"
        }
        let turn = (direction - heading + 540).truncatingRemainder(dividingBy: 360) - 180
        switch turn {
        case -30...30:  return "straight ahead"
        case 30...140:  return "to your right"
        case -140 ... -30: return "to your left"
        default:        return "behind you"
        }
    }

    /// "You're 190 ft from Woodland Park Loop."
    func offRoute(_ distance: Double, from route: String) -> String {
        "You're \(away(distance)) from \(route)."
    }

    // MARK: - The athlete's own page

    func name(_ field: RunField) -> String {
        switch field {
        case .pace:            return "Pace"
        case .averagePace:     return "Avg. Pace"
        case .lapPace:         return "This \(lapName)"
        case .lastLapPace:     return "Last \(lapName)"
        case .distance:        return "Distance"
        case .time:            return "Time"
        case .remaining:       return "Remaining"
        case .estimatedFinish: return "Est. finish"
        case .heartRate:       return "Heart Rate"
        case .cadence:         return "Cadence"
        case .climbed:         return "Climbed"
        case .descended:       return "Descended"
        case .calories:        return "Calories"
        case .timeOfDay:       return "Time of day"
        }
    }

    /// Shows "--" while the number is not known, so the page keeps its shape.
    func stat(_ field: RunField, _ metrics: RunMetrics, _ progress: RunProgress?, weightKg: Double?,
              now: Date = Date()) -> RunStat {
        let stat: RunStat?
        switch field {
        case .pace:            stat = currentPace(metrics)
        case .averagePace:     stat = averagePace(metrics)
        case .lapPace:         stat = metrics.lapPace.map { RunStat(label: name(field), value: pace($0), unit: paceUnit) }
        case .lastLapPace:     stat = metrics.lastLapPace.map { RunStat(label: name(field), value: pace($0), unit: paceUnit) }
        case .distance:        stat = RunStat(label: name(field), value: distance(metrics.distance), unit: distanceUnit)
        case .time:            stat = RunStat(label: name(field), value: time(metrics.moving))
        case .remaining:       stat = remaining(progress)
        case .estimatedFinish: stat = estimatedFinish(progress)
        case .heartRate:       stat = heartRate(metrics, hasSensor: true)
        case .cadence:         stat = cadence(metrics.cadence)
        case .climbed:         stat = climbed(metrics)
        case .descended:       stat = descended(metrics)
        case .calories:        stat = calories(metrics, weightKg: weightKg)
        case .timeOfDay:       stat = RunStat(label: name(field), value: now.formatted(date: .omitted, time: .shortened))
        }
        return stat ?? RunStat(label: name(field), value: Self.missing)
    }

    // MARK: - Pace against the plan

    func adviceText(_ advice: PaceCoach.Advice?) -> String {
        switch advice {
        case .onPace:       return "On pace"
        case .easeOff:      return "Ease off"
        case .pickItUp:     return "Pick it up"
        case .slower, nil:  return "Planned pace"
        }
    }

    /// "8:50 to 9:20 /mi"
    func paceTarget(_ target: PaceTarget) -> String {
        "\(paceRangeShort(.init(min: target.fastest, max: target.slowest))) \(paceUnit)"
    }

    // MARK: - Words

    /// "30 min", "1 hr" or "1 hr 30 min". A bare "30m" could be read as metres.
    private func minutesWords(_ seconds: Double) -> String {
        let minutes = Int((seconds / 60).rounded())
        let hours = minutes >= 60 ? "\(minutes / 60) hr" : nil
        let rest = minutes % 60 > 0 || hours == nil ? "\(minutes % 60) min" : nil
        return [hours, rest].compactMap { $0 }.joined(separator: " ")
    }

    func goalValue(_ goal: RunGoal) -> String {
        switch goal.kind {
        case .distance: return "\(distanceShort(goal.value)) \(distanceUnit)"
        case .time:     return minutesWords(goal.value)
        }
    }

    /// "Easy Run, 6 miles", or "Easy Run, 45 min" when only a time is planned.
    func workoutTitle(_ workout: RunWorkout) -> String {
        if let distance = workout.distance, distance > 0 { return "\(workout.label), \(distanceWords(distance))" }
        if let duration = workout.duration, duration > 0 {
            return "\(workout.label), \(minutesWords(duration))"
        }
        return workout.label
    }

    /// "8:50 to 9:20 per mile"
    func paceRange(_ range: RunWorkout.PaceRange) -> String {
        "\(paceRangeShort(range)) per \(distanceWord)"
    }

    func paceRangeShort(_ range: RunWorkout.PaceRange) -> String {
        let fast = pace(range.min), slow = pace(range.max)
        return fast == slow ? fast : "\(fast) to \(slow)"
    }

    /// How the run compares with the workout, and whether it was all done.
    func verdict(_ workout: RunWorkout, _ metrics: RunMetrics) -> (isDone: Bool, text: String) {
        if let distance = workout.distance, distance > 0 {
            let short = distance - metrics.distance
            // GPS alone can be this far out.
            if short > distance * 0.02 { return (false, "\(distanceLeft(short)) \(distanceUnit) short of the plan.") }
            return (true, "Full distance\(paceVerdict(workout, metrics)).")
        }
        if let duration = workout.duration, duration > 0 {
            let short = duration - metrics.moving
            if short > duration * 0.02 { return (false, "\(time(short.rounded(.up))) short of the plan.") }
            return (true, "Full time\(paceVerdict(workout, metrics)).")
        }
        return (true, "Workout done\(paceVerdict(workout, metrics)).")
    }

    private func paceVerdict(_ workout: RunWorkout, _ metrics: RunMetrics) -> String {
        guard let range = workout.paceRange, let pace = metrics.averagePace else { return "" }
        let ran = pace.rounded()
        let isRange = range.min < range.max
        if ran < range.min.rounded(.down) { return isRange ? ", faster than your pace range" : ", faster than planned" }
        if ran > range.max.rounded(.up) { return isRange ? ", slower than your pace range" : ", slower than planned" }
        return isRange ? ", inside your pace range" : ", at the planned pace"
    }

    /// The same for a goal set by hand.
    func verdict(_ goal: RunGoal, _ metrics: RunMetrics) -> (isDone: Bool, text: String) {
        let progress = RunProgress(target: goal, metrics: metrics)
        if progress.isReached { return (true, "You reached \(goalValue(goal)).") }
        switch goal.kind {
        case .distance: return (false, "\(distanceLeft(progress.remaining)) \(distanceUnit) short of \(goalValue(goal)).")
        case .time:     return (false, "\(time(progress.remaining.rounded(.up))) short of \(goalValue(goal)).")
        }
    }

    func targetReached(_ target: RunGoal) -> String {
        switch target.kind {
        case .distance: return "\(distanceWords(target.value)) done"
        case .time:     return "\(minutesWords(target.value)) done"
        }
    }
}
