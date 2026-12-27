import Foundation
#if canImport(CoreLocation)
import CoreLocation
#endif
#if canImport(SharedKernel)
import SharedKernel
#endif
#if canImport(CoachDomain)
import CoachDomain
#endif











enum HomePlace {
    static let savedKey = "homeArrival.saved"
    static let onKey = "homeArrival.enabled"
    static let latitudeKey = "homeArrival.latitude"
    static let longitudeKey = "homeArrival.longitude"
    static let accuracyKey = "homeArrival.accuracy"


    static let maxAccuracyMeters = 100.0

    static let missingPermissionText = "Konum izni yok; eve geliş hatırlatması çalışmaz."
    static let reducedAccuracyText = "Hassas Konum kapalı: Ayarlar › Ayumi › Konum › Hassas Konum'u aç."

    struct Place: Equatable {
        let latitude: Double
        let longitude: Double

        let accuracy: Double
    }

    static var saved: Place? {
        let d = UserDefaults.standard
        guard d.bool(forKey: savedKey) else { return nil }
        let place = Place(latitude: d.double(forKey: latitudeKey), longitude: d.double(forKey: longitudeKey),
                          accuracy: d.double(forKey: accuracyKey))
        guard (-90...90).contains(place.latitude), (-180...180).contains(place.longitude) else { return nil }
        return place
    }


    static var isOn: Bool { (UserDefaults.standard.object(forKey: onKey) as? Bool) ?? true }

    static func save(_ place: Place) {
        let d = UserDefaults.standard
        d.set(place.latitude, forKey: latitudeKey)
        d.set(place.longitude, forKey: longitudeKey)
        d.set(place.accuracy, forKey: accuracyKey)
        d.set(true, forKey: savedKey)
    }



    @MainActor static func locationProblem() -> String? {
        #if canImport(CoreLocation) && os(iOS)
        let manager = CLLocationManager()
        switch manager.authorizationStatus {
        case .authorizedWhenInUse, .authorizedAlways:
            return manager.accuracyAuthorization == .reducedAccuracy ? reducedAccuracyText : nil
        default:
            return missingPermissionText
        }
        #else
        return missingPermissionText
        #endif
    }

    static func remove() {
        let d = UserDefaults.standard
        for key in [latitudeKey, longitudeKey, accuracyKey] { d.removeObject(forKey: key) }
        d.set(false, forKey: savedKey)
    }
}

#if canImport(CoreLocation)



@MainActor
final class HomePlaceFinder: NSObject, CLLocationManagerDelegate {
    enum Outcome: Equatable {
        case found(HomePlace.Place)

        case weak(accuracy: Double)

        case reducedAccuracy
        case denied
        case failed
    }

    private let manager = CLLocationManager()
    private var continuation: CheckedContinuation<Outcome, Never>?
    private var requested = false

    private var attempt = 0

    func findOnce() async -> Outcome {
        guard continuation == nil else { return .failed }
        attempt += 1
        requested = false
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyNearestTenMeters
        return await withCheckedContinuation { (c: CheckedContinuation<Outcome, Never>) in
            self.continuation = c
            self.handle(self.manager.authorizationStatus)
        }
    }

    private func handle(_ status: CLAuthorizationStatus) {
        guard continuation != nil else { return }
        switch status {
        case .notDetermined:
            manager.requestWhenInUseAuthorization()
        case .denied, .restricted:
            finish(.denied)
        default:
            guard !requested else { return }
            guard manager.accuracyAuthorization != .reducedAccuracy else {
                finish(.reducedAccuracy)
                return
            }
            requested = true
            manager.requestLocation()
            let current = attempt
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 30_000_000_000)
                guard let self, self.attempt == current else { return }
                self.finish(.failed)
            }
        }
    }

    private func finish(_ outcome: Outcome) {
        guard let c = continuation else { return }
        continuation = nil
        c.resume(returning: outcome)
    }

    private func received(latitude: Double, longitude: Double, accuracy: Double) {
        guard accuracy >= 0,
              CLLocationCoordinate2DIsValid(CLLocationCoordinate2D(latitude: latitude, longitude: longitude)) else {
            finish(.failed)
            return
        }
        if manager.accuracyAuthorization == .reducedAccuracy {
            finish(.reducedAccuracy)
        } else if accuracy > HomePlace.maxAccuracyMeters {
            finish(.weak(accuracy: accuracy))
        } else {
            finish(.found(HomePlace.Place(latitude: latitude, longitude: longitude, accuracy: accuracy)))
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor [weak self] in self?.handle(status) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let last = locations.last else { return }
        let latitude = last.coordinate.latitude
        let longitude = last.coordinate.longitude
        let accuracy = last.horizontalAccuracy
        Task { @MainActor [weak self] in self?.received(latitude: latitude, longitude: longitude, accuracy: accuracy) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        let denied = (error as? CLError)?.code == .denied
        Task { @MainActor [weak self] in self?.finish(denied ? .denied : .failed) }
    }
}
#endif
