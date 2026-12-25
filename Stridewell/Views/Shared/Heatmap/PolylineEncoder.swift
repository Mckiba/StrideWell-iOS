import CoreLocation

/// Encodes coordinates as a Google polyline string (precision 5), the format
/// `PolylineDecoder` reads.
nonisolated enum PolylineEncoder {

    static func encode(_ coordinates: [CLLocationCoordinate2D]) -> String {
        var result = ""
        var lastLat = 0
        var lastLng = 0
        for coordinate in coordinates {
            let lat = Int((coordinate.latitude * 1e5).rounded())
            let lng = Int((coordinate.longitude * 1e5).rounded())
            append(lat - lastLat, to: &result)
            append(lng - lastLng, to: &result)
            lastLat = lat
            lastLng = lng
        }
        return result
    }

    private static func append(_ delta: Int, to result: inout String) {
        var value = delta < 0 ? ~(delta << 1) : delta << 1
        while value >= 0x20 {
            result.unicodeScalars.append(UnicodeScalar(UInt8((0x20 | (value & 0x1F)) + 63)))
            value >>= 5
        }
        result.unicodeScalars.append(UnicodeScalar(UInt8(value + 63)))
    }
}
