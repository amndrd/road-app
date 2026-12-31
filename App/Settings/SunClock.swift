import CoreLocation
import Foundation

/// Fait-il jour ici ? Calculé sur l'iPhone, sans rien demander à un serveur.
enum SunClock {
    /// Hauteur du soleil au lever et au coucher : son bord supérieur touche l'horizon, réfraction comprise.
    private static let horizon = -0.833

    static func isDay(at date: Date, _ place: CLLocationCoordinate2D) -> Bool { elevation(at: date, place) > horizon }

    /// Hauteur du soleil en degrés, à une fraction de degré près (formules simplifiées de l'almanach astronomique).
    static func elevation(at date: Date, _ place: CLLocationCoordinate2D) -> Double {
        let radians = Double.pi / 180
        let days = date.timeIntervalSince1970 / 86_400 + 2_440_587.5 - 2_451_545
        let anomaly = (357.529 + 0.98560028 * days) * radians
        let longitude = (280.459 + 0.98564736 * days + 1.915 * sin(anomaly) + 0.020 * sin(2 * anomaly)) * radians
        let tilt = (23.439 - 0.00000036 * days) * radians
        let declination = asin(sin(tilt) * sin(longitude))
        let ascension = atan2(cos(tilt) * sin(longitude), cos(longitude))
        let siderealDegrees = 280.46061837 + 360.98564736629 * days + place.longitude
        let hourAngle = siderealDegrees.truncatingRemainder(dividingBy: 360) * radians - ascension
        let latitude = place.latitude * radians
        return asin(sin(latitude) * sin(declination) + cos(latitude) * cos(declination) * cos(hourAngle)) / radians
    }

    /// Sans position connue, le fuseau horaire donne une idée suffisante de l'endroit.
    static func guess(from zone: TimeZone = .current, at date: Date = Date()) -> CLLocationCoordinate2D {
        let offset = Double(zone.secondsFromGMT(for: date)) - zone.daylightSavingTimeOffset(for: date)
        return CLLocationCoordinate2D(latitude: 45, longitude: min(max(offset / 240, -180), 180))
    }
}
