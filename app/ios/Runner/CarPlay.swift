import CarPlay
import Flutter
import MapKit
import UIKit

/// CarPlay: the car screen shows the same 3D map as the phone, with Apple's
/// turn panel, buttons and lists on top.
///
/// Three parts talk through this bridge:
/// * the phone app (Dart, channel `cairo_nav/carplay`): position, route, turns,
///   saved places and search. All the thinking (GPS, map matching, routing)
///   stays there.
/// * the car-screen map: a second Flutter engine running `carMain` (Dart,
///   channel `cairo_nav/car`), drawn in the CarPlay window.
/// * the CarPlay templates: map buttons, Places and Search lists, and the
///   navigation session (next turn, distance, arrival time).
final class CarPlayBridge: NSObject {
  static let shared = CarPlayBridge()

  private var phone: FlutterMethodChannel?
  private var car: FlutterMethodChannel?
  private var carEngine: FlutterEngine?
  private weak var interface: CPInterfaceController?
  private var mapTemplate: CPMapTemplate?
  private var session: CPNavigationSession?
  private var trip: CPTrip?
  private var maneuver: CPManeuver?
  private var maneuverText = ""
  private var places: [[String: Any]] = []
  private var arabic = false

  /// Button and list text in the app's language (the phone app sends 'en' or 'ar').
  private func t(_ en: String) -> String {
    guard arabic else { return en }
    let ar: [String: String] = [
      "Places": "الأماكن", "Search": "بحث", "End": "إنهاء", "Move map": "تحريك الخريطة", "OK": "حسناً",
      "Open Cairo Nav on your iPhone": "افتح Cairo Nav على الآيفون",
      "The car screen follows the phone app": "شاشة السيارة تتبع تطبيق الهاتف",
      "No saved places yet": "لا توجد أماكن محفوظة بعد",
      "Save Home, Work and favourites in search on your iPhone": "احفظ المنزل والعمل والمفضلة من البحث على الآيفون",
    ]
    return ar[en] ?? en
  }

  // MARK: phone side

  func attachPhone(_ messenger: FlutterBinaryMessenger) {
    let ch = FlutterMethodChannel(name: "cairo_nav/carplay", binaryMessenger: messenger)
    ch.setMethodCallHandler { [weak self] call, result in
      self?.fromPhone(call)
      result(nil)
    }
    phone = ch
    if interface != nil { ch.invokeMethod("connected", arguments: true) }
  }

  private func fromPhone(_ call: FlutterMethodCall) {
    let a = call.arguments as? [String: Any] ?? [:]
    switch call.method {
    case "state", "theme":
      car?.invokeMethod(call.method, arguments: call.arguments)
    case "lang":
      arabic = (call.arguments as? String) == "ar"
      car?.invokeMethod("lang", arguments: call.arguments)
      setBarButtons(navigating: session != nil)
    case "route":
      car?.invokeMethod("route", arguments: call.arguments)
      startTrip(a)
    case "clearRoute":
      car?.invokeMethod("clearRoute", arguments: nil)
      endTrip()
    case "guidance":
      updateGuidance(a)
    case "alert":
      showAlert(title: a["title"] as? String ?? "", subtitle: a["subtitle"] as? String)
    case "places":
      places = call.arguments as? [[String: Any]] ?? []
    default:
      break
    }
  }

  // MARK: car-screen map (second Flutter engine)

  func carEngineForWindow() -> FlutterEngine {
    if let e = carEngine { return e }
    let e = FlutterEngine(name: "car", project: nil, allowHeadlessExecution: true)
    e.run(withEntrypoint: "carMain")
    GeneratedPluginRegistrant.register(with: e)
    let ch = FlutterMethodChannel(name: "cairo_nav/car", binaryMessenger: e.binaryMessenger)
    ch.setMethodCallHandler { [weak self] call, result in
      // the car map has started: the phone sends it the look and the route again
      if call.method == "ready" { self?.phone?.invokeMethod("carReady", arguments: nil) }
      result(nil)
    }
    car = ch
    carEngine = e
    return e
  }

  // MARK: CarPlay templates

  func connect(_ ic: CPInterfaceController) {
    interface = ic
    let t = CPMapTemplate()
    t.mapDelegate = self
    t.automaticallyHidesNavigationBar = false
    t.mapButtons = [
      mapButton("location.fill") { [weak self] in self?.car?.invokeMethod("recentre", arguments: nil) },
      mapButton("plus.magnifyingglass") { [weak self] in self?.car?.invokeMethod("zoom", arguments: 1) },
      mapButton("minus.magnifyingglass") { [weak self] in self?.car?.invokeMethod("zoom", arguments: -1) },
    ]
    mapTemplate = t
    setBarButtons(navigating: false)
    ic.setRootTemplate(t, animated: false, completion: nil)
    phone?.invokeMethod("connected", arguments: true)
  }

  func disconnect() {
    endTrip()
    interface = nil
    mapTemplate = nil
    phone?.invokeMethod("connected", arguments: false)
  }

  private func mapButton(_ symbol: String, _ action: @escaping () -> Void) -> CPMapButton {
    let b = CPMapButton { _ in action() }
    b.image = UIImage(systemName: symbol)
    return b
  }

  private func setBarButtons(navigating: Bool) {
    guard let tpl = mapTemplate else { return }
    tpl.leadingNavigationBarButtons = [
      CPBarButton(title: t("Places")) { [weak self] _ in self?.showPlaces() },
      CPBarButton(title: t("Search")) { [weak self] _ in self?.showSearch() },
    ]
    tpl.trailingNavigationBarButtons = navigating
      ? [CPBarButton(title: t("End")) { [weak self] _ in self?.phone?.invokeMethod("end", arguments: nil) }]
      : [CPBarButton(title: t("Move map")) { [weak self] _ in self?.mapTemplate?.showPanningInterface(animated: true) }]
  }

  private func placeItem(_ p: [String: Any]) -> CPListItem {
    let item = CPListItem(text: p["name"] as? String, detailText: p["detail"] as? String,
                          image: UIImage(systemName: icon(p["kind"] as? String ?? "")))
    item.userInfo = p
    item.handler = { [weak self] _, done in
      self?.go(p)
      done()
    }
    return item
  }

  private func go(_ p: [String: Any]) {
    phone?.invokeMethod("planTo", arguments: p)
    interface?.popToRootTemplate(animated: true, completion: nil)
  }

  private func showPlaces() {
    var items: [CPListItem]
    if phone == nil {
      items = [CPListItem(text: t("Open Cairo Nav on your iPhone"), detailText: t("The car screen follows the phone app"))]
    } else if places.isEmpty {
      items = [CPListItem(text: t("No saved places yet"), detailText: t("Save Home, Work and favourites in search on your iPhone"))]
    } else {
      items = places.map(placeItem)
    }
    let list = CPListTemplate(title: t("Places"), sections: [CPListSection(items: items)])
    interface?.pushTemplate(list, animated: true, completion: nil)
  }

  private func showSearch() {
    let s = CPSearchTemplate()
    s.delegate = self
    interface?.pushTemplate(s, animated: true, completion: nil)
  }

  private func icon(_ kind: String) -> String {
    switch kind {
    case "home": return "house.fill"
    case "work": return "briefcase.fill"
    case "fav": return "star.fill"
    case "recent": return "clock"
    case "road": return "road.lanes"
    default: return "mappin.circle.fill"
    }
  }

  // MARK: navigation session (turn panel)

  private func startTrip(_ a: [String: Any]) {
    guard let t = mapTemplate, let lat = a["destLat"] as? Double, let lon = a["destLon"] as? Double else { return }
    endTrip()
    let dest = MKMapItem(placemark: MKPlacemark(coordinate: CLLocationCoordinate2D(latitude: lat, longitude: lon)))
    dest.name = a["dest"] as? String
    let choice = CPRouteChoice(summaryVariants: [a["summary"] as? String ?? ""], additionalInformationVariants: [],
                               selectionSummaryVariants: [])
    let trip = CPTrip(origin: MKMapItem.forCurrentLocation(), destination: dest, routeChoices: [choice])
    self.trip = trip
    session = t.startNavigationSession(for: trip)
    setBarButtons(navigating: true)
  }

  private func endTrip() {
    session?.finishTrip()
    session = nil
    trip = nil
    maneuver = nil
    maneuverText = ""
    setBarButtons(navigating: false)
  }

  private func updateGuidance(_ g: [String: Any]) {
    guard let s = session, let trip = trip else { return }
    let text = g["text"] as? String ?? ""
    let toTurn = Measurement(value: g["distance"] as? Double ?? 0, unit: UnitLength.meters)
    let turnEstimate = CPTravelEstimates(distanceRemaining: toTurn, timeRemaining: g["timeToTurn"] as? Double ?? 0)
    if text != maneuverText || maneuver == nil {
      let m = CPManeuver()
      m.instructionVariants = [text]
      m.symbolImage = UIImage(systemName: symbol(g["kind"] as? String ?? "")) ?? UIImage(systemName: "arrow.up")
      m.initialTravelEstimates = turnEstimate
      s.upcomingManeuvers = [m]
      maneuver = m
      maneuverText = text
    } else if let m = maneuver {
      s.updateEstimates(turnEstimate, for: m)
    }
    let left = CPTravelEstimates(distanceRemaining: Measurement(value: g["remainingM"] as? Double ?? 0, unit: UnitLength.meters),
                                 timeRemaining: g["remainingS"] as? Double ?? 0)
    mapTemplate?.update(left, for: trip, with: .default)
  }

  private func symbol(_ kind: String) -> String {
    switch kind {
    case "left", "sharp_left": return "arrow.turn.up.left"
    case "right", "sharp_right": return "arrow.turn.up.right"
    case "slight_left": return "arrow.up.left"
    case "slight_right", "ramp": return "arrow.up.right"
    case "uturn": return "arrow.uturn.down"
    case "roundabout": return "arrow.triangle.turn.up.right.circle"
    case "merge": return "arrow.merge"
    case "arrive": return "flag.checkered"
    default: return "arrow.up"
    }
  }

  private func showAlert(title: String, subtitle: String?) {
    guard let tpl = mapTemplate else { return }
    if tpl.currentNavigationAlert != nil { tpl.dismissNavigationAlert(animated: false) { _ in } }
    let alert = CPNavigationAlert(titleVariants: [title], subtitleVariants: subtitle.map { [$0] } ?? [], image: nil,
                                  primaryAction: CPAlertAction(title: t("OK"), style: .default) { _ in },
                                  secondaryAction: nil, duration: 8)
    tpl.present(navigationAlert: alert, animated: true)
  }
}

extension CarPlayBridge: CPMapTemplateDelegate {
  func mapTemplate(_ mapTemplate: CPMapTemplate, panWith direction: CPMapTemplate.PanDirection) {
    car?.invokeMethod("pan", arguments: Int(direction.rawValue))
  }

  func mapTemplateDidDismissPanningInterface(_ mapTemplate: CPMapTemplate) {
    car?.invokeMethod("recentre", arguments: nil)
  }
}

extension CarPlayBridge: CPSearchTemplateDelegate {
  func searchTemplate(_ searchTemplate: CPSearchTemplate, updatedSearchText searchText: String,
                      completionHandler: @escaping ([CPListItem]) -> Void) {
    guard let phone = phone, searchText.count >= 2 else {
      completionHandler([])
      return
    }
    phone.invokeMethod("search", arguments: searchText) { [weak self] r in
      let list = (r as? [[String: Any]]) ?? []
      completionHandler(list.compactMap { self?.placeItem($0) })
    }
  }

  func searchTemplate(_ searchTemplate: CPSearchTemplate, selectedResult item: CPListItem, completionHandler: @escaping () -> Void) {
    if let p = item.userInfo as? [String: Any] { go(p) }
    completionHandler()
  }
}

/// The CarPlay scene (declared in Info.plist): puts the car map in the CarPlay
/// window and the templates on top.
final class CarPlaySceneDelegate: UIResponder, CPTemplateApplicationSceneDelegate {
  var window: CPWindow?

  func templateApplicationScene(_ templateApplicationScene: CPTemplateApplicationScene,
                                didConnect interfaceController: CPInterfaceController, to window: CPWindow) {
    self.window = window
    let bridge = CarPlayBridge.shared
    CarFlutterViewController.patchFlutterViewScreen()
    let vc = CarFlutterViewController(engine: bridge.carEngineForWindow(), nibName: nil, bundle: nil)
    window.rootViewController = vc
    vc.view.frame = window.bounds
    vc.view.setNeedsLayout()
    bridge.connect(interfaceController)
  }

  func templateApplicationScene(_ templateApplicationScene: CPTemplateApplicationScene,
                                didDisconnect interfaceController: CPInterfaceController, from window: CPWindow) {
    CarPlayBridge.shared.disconnect()
    window.rootViewController = nil
    self.window = nil
  }
}

/// Flutter view controller for the CarPlay window.
///
/// Flutter finds its screen through `view.window.windowScene`, but the CarPlay
/// window belongs to a CPTemplateApplicationScene, which is not a window scene,
/// so Flutter sees no screen: pixel ratio 0, a 0 x 0 surface, and a blank car
/// screen. These overrides give Flutter the car screen instead (the selectors
/// are Flutter's own, so they replace its versions at run time).
final class CarFlutterViewController: FlutterViewController {
  /// Screen used for the pixel ratio and the surface size.
  @objc(flutterScreenIfViewLoaded)
  func carPlayScreen() -> UIScreen? {
    viewIfLoaded?.window?.screen
  }

  /// Only the CarPlay scene going to the background may pause the car map, not
  /// the phone's scene (otherwise locking the phone would freeze the car screen).
  @objc(shouldHandleSceneNotification:)
  func carPlayHandles(_ notification: NSNotification) -> Bool {
    notification.object is CPTemplateApplicationScene
  }

  override func viewDidLayoutSubviews() {
    super.viewDidLayoutSubviews()
    // the drawing layer took its scale from the missing scene too
    if let scale = view.window?.screen.scale, view.layer.contentsScale != scale {
      view.layer.contentsScale = scale
      view.layer.rasterizationScale = scale
    }
  }

  /// FlutterView also asks `window.windowScene.screen` for the layer's scale
  /// and colour range; fall back to the window's own screen when there is no
  /// window scene. Phone windows have one, so the phone app is unchanged.
  static func patchFlutterViewScreen() {
    // setting it again on a later connection is harmless
    guard let cls = NSClassFromString("FlutterView"),
          let m = class_getInstanceMethod(cls, NSSelectorFromString("screen")) else { return }
    let block: @convention(block) (UIView) -> UIScreen? = { v in v.window?.windowScene?.screen ?? v.window?.screen }
    method_setImplementation(m, imp_implementationWithBlock(block))
  }
}
