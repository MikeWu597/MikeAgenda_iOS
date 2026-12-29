import CoreLocation
import Foundation
import ImageIO

/// Keep the camera's capture time and the nearest fix together, even if the
/// user spends several minutes reviewing the picture before accepting it.
nonisolated struct CheckInCapture {
    let time: Date
    let location: CLLocation?

    init(metadata: [String: Any]?, samples: [CLLocation], confirmedAt: Date) {
        let exif = metadata?[kCGImagePropertyExifDictionary as String] as? [String: Any]
        let tiff = metadata?[kCGImagePropertyTIFFDictionary as String] as? [String: Any]
        let dateText = exif?[kCGImagePropertyExifDateTimeOriginal as String] as? String
            ?? tiff?[kCGImagePropertyTIFFDateTime as String] as? String
        let offset = exif?["OffsetTimeOriginal"] as? String
        let cameraTime = dateText.flatMap { value in
            if let offset, let date = AgendaDate.formatter("yyyy:MM:dd HH:mm:ssXXXXX").date(from: value + offset) {
                return date
            }
            return AgendaDate.formatter("yyyy:MM:dd HH:mm:ss").date(from: value)
        }
        let shutter = cameraTime ?? confirmedAt
        time = shutter
        func age(_ fix: CLLocation) -> TimeInterval { abs(fix.timestamp.timeIntervalSince(shutter)) }
        location = samples.filter {
            $0.horizontalAccuracy >= 0 && CLLocationCoordinate2DIsValid($0.coordinate) && age($0) <= 30
        }.min {
            let lhs = age($0), rhs = age($1)
            return lhs != rhs ? lhs < rhs : $0.horizontalAccuracy < $1.horizontalAccuracy
        }
    }
}
