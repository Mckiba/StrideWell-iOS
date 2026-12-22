//
//  PhaseNameTests.swift
//  StridewellTests
//
//  The names of plan phases, and the title they give the week card.
//

import XCTest
@testable import Stridewell

@MainActor
final class PhaseNameTests: XCTestCase {

    func testKnownPhases() {
        let names = [
            "base": "Base building",
            "build": "Build phase",
            "peak": "Peak phase",
            "taper": "Taper",
            "return_to_running": "Return to running",
            "general_fitness": "General fitness",
            "recovery": "Recovery",
        ]
        for (label, name) in names {
            XCTAssertEqual(FormatUtils.phaseName(label), name)
            XCTAssertEqual(FormatUtils.phaseName(label.uppercased()), name)
        }
        XCTAssertEqual(FormatUtils.phaseName("Recovery"), "Recovery")
    }

    func testOtherPhasesAreTidiedUp() {
        XCTAssertEqual(FormatUtils.phaseName("race_week"), "Race week")
        XCTAssertEqual(FormatUtils.phaseName("base_building"), "Base building")
        XCTAssertEqual(FormatUtils.phaseName("5K sharpening"), "5K sharpening")
    }

    func testNoPhase() {
        XCTAssertNil(FormatUtils.phaseName(nil))
        XCTAssertNil(FormatUtils.phaseName(""))
        XCTAssertNil(FormatUtils.phaseName(" "))
    }

    func testWeekCardTitle() {
        func title(_ phase: String?) -> String {
            WeekOverviewCard(phaseLabel: phase, days: [], weekRuns: [], monday: Date(), unit: .metric).title
        }
        XCTAssertEqual(title("base"), "Base building")
        XCTAssertEqual(title("Recovery"), "Recovery")
        XCTAssertEqual(title(nil), "Overview")
        XCTAssertEqual(title(""), "Overview")
    }
}
