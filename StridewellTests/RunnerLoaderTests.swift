//
//  RunnerLoaderTests.swift
//  StridewellTests
//
//  The loading indicator's timing and drawing.
//

import SwiftUI
import XCTest
@testable import Stridewell

@MainActor
final class RunnerLoaderTests: XCTestCase {

    private func frame(_ elapsed: TimeInterval) -> (drawn: Double, opacity: Double) {
        RunnerLoader.frame(at: elapsed, drawTime: 5)
    }

    func testDrawsHoldsFadesAndStartsAgain() {
        XCTAssertEqual(frame(0).drawn, 0)
        XCTAssertEqual(frame(2.5).drawn, 0.5, accuracy: 0.001)
        XCTAssertEqual(frame(2.5).opacity, 1)
        XCTAssertEqual(frame(5.4).drawn, 1)
        XCTAssertEqual(frame(5.4).opacity, 1)
        XCTAssertEqual(frame(5.65).opacity, 0.5, accuracy: 0.001)
        XCTAssertEqual(frame(5.8 + 1).drawn, 0.2, accuracy: 0.001)
        XCTAssertEqual(frame(-1).drawn, 0)
    }

    func testTheRunnerFillsItsFrame() {
        let rect = CGRect(x: 10, y: 20, width: 200, height: 200 / RunnerShape.aspectRatio)
        let bounds = RunnerShape().path(in: rect).cgPath.boundingBoxOfPath
        XCTAssertEqual(bounds.minX, rect.minX, accuracy: 1)
        XCTAssertEqual(bounds.maxX, rect.maxX, accuracy: 1)
        XCTAssertEqual(bounds.minY, rect.minY, accuracy: 1)
        XCTAssertEqual(bounds.maxY, rect.maxY, accuracy: 1)
    }
}
