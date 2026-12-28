//
//  RunCues.swift
//  Stridewell
//
//  Decides what is said during a run: each mile or kilometre, halfway, the
//  target, and a pace that is off the plan.
//

import Foundation

struct RunCues {

    /// Seconds of running between two remarks about the pace.
    private static let paceGap = 240.0

    private var laps: Int
    private var hasSaidHalfway: Bool
    private var hasSaidTarget: Bool
    private var paceSaidAt: Double?

    /// Starts after what a run has behind it already.
    init(laps: Int = 0, progress: RunProgress? = nil) {
        self.laps = laps
        hasSaidHalfway = (progress?.fraction ?? 0) >= 0.5
        hasSaidTarget = progress?.isReached == true
    }

    /// What to say now, or nil. Things that happen together make one remark.
    mutating func next(session: RunSession, laps: [RunLap], metrics: RunMetrics, progress: RunProgress?,
                       advice: PaceCoach.Advice?) -> String? {
        let format = RunFormat(session)
        var words: [String] = []

        let lap = laps.count > self.laps ? laps.last : nil
        self.laps = laps.count
        let reached = !hasSaidTarget && progress?.isReached == true ? progress?.target : nil

        if let reached {
            hasSaidTarget = true
            hasSaidHalfway = true
            switch reached.kind {
            case .distance: words += ["\(format.distanceWords(reached.value)) done", format.spokenTime(metrics.moving)]
            case .time:     words += ["\(format.spokenTime(reached.value)) done", format.distanceWords(metrics.distance)]
            }
        } else if lap != nil {
            words += [format.distanceWords(Double(laps.count) * session.lapLength), format.spokenTime(metrics.moving)]
        }
        if let lap, laps.count > 1 {
            words.append("Last \(format.distanceWord), \(format.spokenTime(lap.moving))")
        }
        if !hasSaidHalfway, let progress, progress.fraction >= 0.5 {
            hasSaidHalfway = true
            let half = progress.target.value / 2
            words += ["Halfway", "\(progress.target.kind == .distance ? format.distanceWords(half) : format.spokenTime(half)) to go"]
        }
        if let target = session.paceTarget, let remark = format.spokenAdvice(advice, target),
           metrics.moving - (paceSaidAt ?? -.infinity) >= Self.paceGap {
            paceSaidAt = metrics.moving
            words.append(remark)
        }
        return words.isEmpty ? nil : words.joined(separator: ". ") + "."
    }
}

// MARK: - Spoken numbers

extension RunFormat {

    /// In the unit the run's laps are measured in.
    init(_ session: RunSession) {
        self.init(unit: session.lapLength == 1000 ? .metric : .imperial)
    }

    /// "1 hour 2 minutes 5 seconds", without the parts that are zero.
    func spokenTime(_ seconds: Double) -> String {
        let total = Int(max(seconds, 0))
        let parts = [(total / 3600, "hour"), (total / 60 % 60, "minute"), (total % 60, "second")]
            .filter { $0.0 > 0 }
            .map { "\($0.0) \($0.1)\($0.0 == 1 ? "" : "s")" }
        return parts.isEmpty ? "0 seconds" : parts.joined(separator: " ")
    }

    /// Nil when the pace is fine.
    fileprivate func spokenAdvice(_ advice: PaceCoach.Advice?, _ target: PaceTarget) -> String? {
        let start: String
        switch advice {
        case .easeOff:  start = "Ease off"
        case .pickItUp: start = "Pick it up"
        default:        return nil
        }
        let perUnit = unit == .metric ? target.fastest : target.fastest * 1.609344
        let pace = "\(spokenTime(perUnit.rounded())) a \(distanceWord)"
        return target.isRace ? "\(start). Your goal pace is \(pace)" : "\(start). Aim for \(pace), or slower"
    }
}
