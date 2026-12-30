//
//  PlaceSearch.swift
//  Stridewell
//
//  Looks up parks, neighbourhoods and streets by name with Mapbox, whose maps
//  the results are shown on.
//

import CoreLocation
import Foundation

struct FoundPlace: Equatable, Identifiable {
    let id: String
    let name: String
    /// "Seattle, Washington".
    let area: String?
    let coordinate: CLLocationCoordinate2D

    static func == (lhs: FoundPlace, rhs: FoundPlace) -> Bool { lhs.id == rhs.id }
}

struct PlaceSearch {

    private static let endpoint = URL(string: "https://api.mapbox.com/search/searchbox/v1/forward")!

    var token = Config.mapboxPublicToken
    var session = URLSession.shared

    /// Nil when the search did not work.
    func places(named text: String, near coordinate: CLLocationCoordinate2D?) async -> [FoundPlace]? {
        var items = [
            URLQueryItem(name: "q", value: text),
            URLQueryItem(name: "auto_complete", value: "true"),
            URLQueryItem(name: "country", value: "US"),
            URLQueryItem(name: "language", value: "en"),
            URLQueryItem(name: "limit", value: "8")
        ]
        if let coordinate {
            // About a kilometre: enough to put nearby places first.
            items.append(URLQueryItem(name: "proximity", value: String(
                format: "%.2f,%.2f", locale: Locale(identifier: "en_US_POSIX"), coordinate.longitude, coordinate.latitude
            )))
        }
        items.append(URLQueryItem(name: "access_token", value: token))
        guard let (data, response) = try? await session.data(from: Self.endpoint.appending(queryItems: items)),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let answer = try? JSONDecoder().decode(Answer.self, from: data) else { return nil }
        return answer.features.compactMap(\.place)
    }

    // MARK: - Answer

    private struct Answer: Decodable {
        let features: [Feature]
    }

    private struct Feature: Decodable {
        struct Properties: Decodable {
            struct Coordinates: Decodable {
                let latitude: Double
                let longitude: Double
            }

            struct Context: Decodable {
                struct Name: Decodable {
                    let name: String?
                }

                let place: Name?
                let region: Name?
            }

            let name: String
            let mapbox_id: String
            let coordinates: Coordinates
            let context: Context?
        }

        let properties: Properties

        var place: FoundPlace? {
            let area = [properties.context?.place?.name, properties.context?.region?.name]
                .compactMap { $0 }
                .filter { $0 != properties.name }
            return FoundPlace(
                id: properties.mapbox_id,
                name: properties.name,
                area: area.isEmpty ? nil : area.joined(separator: ", "),
                coordinate: CLLocationCoordinate2D(latitude: properties.coordinates.latitude,
                                                   longitude: properties.coordinates.longitude)
            )
        }
    }
}
