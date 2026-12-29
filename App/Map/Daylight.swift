import CoreLocation
import Foundation

/// Indique s'il fait jour à un endroit donné, d'après la position du soleil (sans réseau).
enum Daylight {
    static func isDay(at coordinate: CLLocationCoordinate2D, date: Date) -> Bool {
        // -3° : la carte s'assombrit un peu après le coucher du soleil.
        sunElevation(at: coordinate, date: date) > -3
    }

    /// Hauteur du soleil en degrés, précise à une fraction de degré près.
    static func sunElevation(at coordinate: CLLocationCoordinate2D, date: Date) -> Double {
        let rad = Double.pi / 180
        let days = date.timeIntervalSince1970 / 86_400 - 10_957.5 // depuis le 1er janvier 2000 à midi UTC
        let anomaly = (357.529 + 0.98560028 * days) * rad
        let mean = 280.459 + 0.98564736 * days
        let longitude = (mean + 1.915 * sin(anomaly) + 0.020 * sin(2 * anomaly)) * rad
        let tilt = 23.439 * rad
        let declination = asin(sin(tilt) * sin(longitude))
        let ascension = atan2(cos(tilt) * sin(longitude), cos(longitude))
        let sidereal = (280.46062 + 360.98564737 * days + coordinate.longitude) * rad
        let hour = sidereal - ascension
        let latitude = coordinate.latitude * rad
        return asin(sin(latitude) * sin(declination) + cos(latitude) * cos(declination) * cos(hour)) / rad
    }
}
