//
//  LegalLinks.swift
//  Stridewell
//

import Foundation

enum LegalLinks {

    static let terms = "https://scalloped-trail-216.notion.site/STRIDEWELL-TERMS-OF-SERVICE-33d06c0a85208020a9a2daa17a06a23b"
    static let privacy = "https://scalloped-trail-216.notion.site/STRIDEWELL-PRIVACY-POLICY-33d06c0a852080bb9b10c3c801483bf8"

    /// The agreement line under the sign-up buttons, as Markdown.
    static func notice(_ opening: String) -> String {
        "\(opening), you agree to our [Terms](\(terms)) and [Privacy Policy](\(privacy))"
    }
}
