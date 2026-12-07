import Cocoa
import CoreLocation
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  private let macLocation = MacLocation()

  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    self.contentViewController = flutterViewController
    self.setContentSize(NSSize(width: 420, height: 880))
    self.center()

    let channel = FlutterMethodChannel(
      name: "agritech/location",
      binaryMessenger: flutterViewController.engine.binaryMessenger)
    channel.setMethodCallHandler { [weak self] call, result in
      DispatchQueue.main.async {
        guard call.method == "current" else {
          result(FlutterMethodNotImplemented)
          return
        }
        self?.macLocation.current(result)
      }
    }

    RegisterGeneratedPlugins(registry: flutterViewController)

    super.awakeFromNib()
  }
}

class MacLocation: NSObject, CLLocationManagerDelegate {
  private let manager = CLLocationManager()
  private var result: FlutterResult?
  private var timer: Timer?
  private var ticks = 0

  func current(_ result: @escaping FlutterResult) {
    if self.result != nil {
      result(FlutterError(code: "busy", message: "", details: nil))
      return
    }
    self.result = result
    ticks = 0
    manager.delegate = self
    manager.desiredAccuracy = kCLLocationAccuracyKilometer
    manager.activityType = .other

    let status = currentStatus()
    if status == .notDetermined {
      manager.requestAlwaysAuthorization()
      return
    }
    if !isAllowed(status) {
      finish(FlutterError(code: "denied", message: "", details: nil))
      return
    }
    start()
  }

  private func currentStatus() -> CLAuthorizationStatus {
    if #available(macOS 11.0, *) {
      return manager.authorizationStatus
    }
    return CLLocationManager.authorizationStatus()
  }

  private func isAllowed(_ status: CLAuthorizationStatus) -> Bool {
    status != .denied && status != .restricted && status != .notDetermined
  }

  private func start() {
    if deliverIfCached() { return }
    if timer != nil { return }
    manager.distanceFilter = kCLDistanceFilterNone
    manager.pausesLocationUpdatesAutomatically = false
    let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
      guard let self else { return }
      if self.deliverIfCached() { return }
      self.ticks += 1
      if self.ticks >= 45 {
        self.finish(FlutterError(code: "timeout", message: "", details: nil))
      }
    }
    self.timer = timer
    RunLoop.main.add(timer, forMode: .common)
    manager.startUpdatingLocation()
  }

  private func deliverIfCached() -> Bool {
    guard result != nil,
          let location = manager.location,
          location.horizontalAccuracy >= 0,
          abs(location.timestamp.timeIntervalSinceNow) < 60 * 60 * 12 else { return false }
    finish([
      "latitude": location.coordinate.latitude,
      "longitude": location.coordinate.longitude,
    ])
    return true
  }

  func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
    guard result != nil else { return }
    let status = manager.authorizationStatus
    if isAllowed(status) {
      start()
    } else if status == .denied || status == .restricted {
      finish(FlutterError(code: "denied", message: "", details: nil))
    }
  }

  func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
    guard let location = locations.last, location.horizontalAccuracy >= 0 else { return }
    finish([
      "latitude": location.coordinate.latitude,
      "longitude": location.coordinate.longitude,
    ])
  }

  func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
    let code = (error as NSError).code
    if code == CLError.locationUnknown.rawValue || code == CLError.deferredFailed.rawValue { return }
    if code == CLError.denied.rawValue {
      finish(FlutterError(code: "denied", message: "", details: nil))
    }
  }

  private func finish(_ value: Any) {
    manager.stopUpdatingLocation()
    timer?.invalidate()
    timer = nil
    let pending = result
    result = nil
    pending?(value)
  }
}
