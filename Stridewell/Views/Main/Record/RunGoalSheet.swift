//
//  RunGoalSheet.swift
//  Stridewell
//
//  Sets a distance or a time to aim for before a run without a workout.
//

import SwiftUI

struct RunGoalSheet: View {

    let unit: UnitSystem
    let onSet: (RunGoal) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var kind: RunGoal.Kind
    /// In the athlete's unit.
    @State private var distance: Double
    @State private var minutes: Double

    init(kind: RunGoal.Kind, current: RunGoal?, unit: UnitSystem, onSet: @escaping (RunGoal) -> Void) {
        self.unit = unit
        self.onSet = onSet
        _kind = State(initialValue: kind)
        let distanceGoal = current.flatMap { $0.kind == .distance ? $0.value : nil }
        let timeGoal = current.flatMap { $0.kind == .time ? $0.value : nil }
        _distance = State(initialValue: distanceGoal.map { FormatUtils.distanceValue($0, unit: unit) }
            ?? (unit == .metric ? 5 : 3))
        _minutes = State(initialValue: timeGoal.map { $0 / 60 } ?? 30)
    }

    private var unitLength: Double { unit == .metric ? 1000 : 1609.344 }

    private var goal: RunGoal {
        kind == .distance
            ? RunGoal(kind: .distance, value: distance * unitLength)
            : RunGoal(kind: .time, value: minutes * 60)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 26) {
            HStack {
                Text("Set a goal")
                    .font(.sofiaSans(size: 26, weight: .bold))
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button("Cancel") { dismiss() }
                    .buttonStyle(RecordTextButtonStyle())
            }

            HStack(spacing: 4) {
                kindButton(.distance, "Distance")
                kindButton(.time, "Time")
            }
            .padding(4)
            .background(RecordColor.tile, in: RoundedRectangle(cornerRadius: 16))

            HStack {
                stepButton("minus", label: "Less", by: -1)
                Spacer()
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(value)
                        .font(.sofiaSans(size: 76, weight: .bold).monospacedDigit())
                        .contentTransition(.numericText())
                    Text(unitName)
                        .font(.sofiaSans(size: 24, weight: .semibold))
                        .foregroundStyle(RecordColor.label)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                Spacer()
                stepButton("plus", label: "More", by: 1)
            }
            .accessibilityElement(children: .contain)

            HStack(spacing: 8) {
                ForEach(quickPicks, id: \.label) { pick in
                    Button { set(pick.value) } label: {
                        Text(pick.label)
                            .font(.sofiaSans(size: 17, weight: .semibold))
                            .frame(maxWidth: .infinity, minHeight: 48)
                            .background(RecordColor.tile, in: RoundedRectangle(cornerRadius: 14))
                    }
                }
            }

            Text("We show how much is left as you run, and let you know when you get there.")
                .font(.sofiaSans(size: 16))
                .foregroundStyle(RecordColor.label)
                .fixedSize(horizontal: false, vertical: true)

            Button("Set Goal") {
                onSet(goal)
                dismiss()
            }
            .buttonStyle(RecordPillStyle())
        }
        .foregroundStyle(RecordColor.text)
        .padding(EdgeInsets(top: 28, leading: 24, bottom: 8, trailing: 24))
        .frame(maxHeight: .infinity, alignment: .top)
        .presentationDetents([.height(500)])
        .presentationDragIndicator(.visible)
        .presentationBackground(RecordColor.background)
        .presentationCornerRadius(36)
    }

    // MARK: - Pieces

    private func kindButton(_ kind: RunGoal.Kind, _ title: String) -> some View {
        let isOn = self.kind == kind
        return Button { self.kind = kind } label: {
            Text(title)
                .font(.sofiaSans(size: 17, weight: .bold))
                .foregroundStyle(isOn ? RecordColor.buttonText : RecordColor.text)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(isOn ? RecordColor.button : .clear, in: RoundedRectangle(cornerRadius: 12))
                .contentShape(Rectangle())
        }
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private func stepButton(_ symbol: String, label: String, by direction: Double) -> some View {
        Button {
            withAnimation(.snappy) {
                set(kind == .distance ? distance + direction * 0.5 : minutes + direction * 5)
            }
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 22, weight: .semibold))
                .frame(width: 60, height: 60)
                .background(RecordColor.grey, in: Circle())
        }
        .buttonRepeatBehavior(.enabled)
        .accessibilityLabel(label)
    }

    private func set(_ value: Double) {
        switch kind {
        case .distance: distance = min(max(value, 0.5), 200)
        case .time:     minutes = min(max(value, 5), 1440)
        }
    }

    private var value: String {
        kind == .distance ? String(format: "%.1f", distance) : String(format: "%.0f", minutes)
    }

    private var unitName: String {
        kind == .distance ? RunFormat(unit: unit).distanceUnit : "min"
    }

    private var quickPicks: [(label: String, value: Double)] {
        switch (kind, unit) {
        case (.time, _):              return [("20 min", 20), ("30 min", 30), ("45 min", 45), ("1 hr", 60)]
        case (.distance, .metric):    return [("3 km", 3), ("5 km", 5), ("10 km", 10), ("Half", 21.0975)]
        case (.distance, .imperial):  return [("3 mi", 3), ("5 mi", 5), ("10K", 6.21371), ("Half", 13.10938)]
        }
    }
}

#Preview("Distance") {
    Color.gray.sheet(isPresented: .constant(true)) {
        RunGoalSheet(kind: .distance, current: RunGoal(kind: .distance, value: 8046.72), unit: .imperial) { _ in }
    }
}

#Preview("Time") {
    Color.gray.sheet(isPresented: .constant(true)) {
        RunGoalSheet(kind: .time, current: nil, unit: .metric) { _ in }
    }
}
