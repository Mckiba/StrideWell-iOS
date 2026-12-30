//
//  LegalLinksTests.swift
//  StridewellTests
//

import XCTest
@testable import Stridewell

final class LegalLinksTests: XCTestCase {

    func testNoticeLinksToOurOwnPages() throws {
        let notice = try AttributedString(markdown: LegalLinks.notice("By creating an account"))

        XCTAssertEqual(
            String(notice.characters),
            "By creating an account, you agree to our Terms and Privacy Policy"
        )
        let links = notice.runs.compactMap { run in
            run.link.map { (String(notice[run.range].characters), $0.absoluteString) }
        }
        XCTAssertEqual(links.map(\.0), ["Terms", "Privacy Policy"])
        XCTAssertEqual(links.map(\.1), [LegalLinks.terms, LegalLinks.privacy])
        XCTAssertTrue(links.allSatisfy { $0.1.hasPrefix("https://scalloped-trail-216.notion.site/") })
    }
}
