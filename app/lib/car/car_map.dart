import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:material_ui/material_ui.dart';

import '../geo/geo.dart';
import '../l10n/lang.dart';
import '../map/city_tiles.dart';
import '../map/map_layers.dart';
import '../nav/route_data.dart';

/// The map on the CarPlay screen (started by ios/Runner/CarPlay.swift as the
/// `carMain` entry point, in its own Flutter engine). It draws the same 3D map
/// as the phone and follows the car the phone app reports; Apple's templates
/// (turn panel, buttons, lists) are drawn on top by CarPlay itself.
class CarMapApp extends StatelessWidget {
  const CarMapApp({super.key});

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
    valueListenable: Lang.notifier,
    builder: (context, ar, _) => MaterialApp(
      debugShowCheckedModeBanner: false,
      locale: Locale(ar ? 'ar' : 'en'),
      supportedLocales: const [Locale('en'), Locale('ar')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: const CarMapScreen(),
    ),
  );
}

class CarMapScreen extends StatefulWidget {
  const CarMapScreen({super.key});

  @override
  State<CarMapScreen> createState() => _CarMapScreenState();
}

class _CarMapScreenState extends State<CarMapScreen> {
  static const _ch = MethodChannel('cairo_nav/car');
  static const _empty = {'type': 'FeatureCollection', 'features': <dynamic>[]};

  MapLibreMapController? _map;
  RouteData? _demo, _route;
  final _tiles = CityTiles();
  MapTheme _theme = MapTheme.night;
  bool _styleReady = false, _busy = false, _tilesBusy = false, _follow = true;
  LandmarkSet? _landmarks;
  SignSet? _signs;
  double? _lon, _lat;
  double _heading = 0, _height = 0, _speed = 0, _zoomDelta = 0;
  DateTime? _lastState;
  Timer? _frame;

  @override
  void initState() {
    super.initState();
    _ch.setMethodCallHandler(_onCall);
    _frame = Timer.periodic(const Duration(milliseconds: 100), (_) => _draw());
    _load();
  }

  Future<void> _load() async {
    _demo = RouteData.fromJson(jsonDecode(await rootBundle.loadString('assets/data/route.json')) as Map<String, dynamic>);
    await _tiles.init();
    if (mounted) setState(() {});
    try {
      await _ch.invokeMethod('ready');
    } catch (_) {}
  }

  @override
  void dispose() {
    _frame?.cancel();
    super.dispose();
  }

  Future<dynamic> _onCall(MethodCall call) async {
    final a = call.arguments;
    switch (call.method) {
      case 'state':
        final m = a as Map;
        _lon = (m['lon'] as num).toDouble();
        _lat = (m['lat'] as num).toDouble();
        _heading = (m['heading'] as num).toDouble();
        _height = (m['height'] as num).toDouble();
        _speed = (m['speed'] as num).toDouble();
        final first = _lastState == null || DateTime.now().difference(_lastState!).inSeconds > 5;
        _lastState = DateTime.now();
        if (first && mounted) setState(() {});
      case 'theme':
        final t = MapTheme.values.where((t) => t.name == a).firstOrNull;
        if (t != null && t != _theme) {
          _theme = t;
          _styleReady = false;
          await _map?.setStyle(baseStyle(t));
        }
      case 'route':
        final m = Map<String, dynamic>.from(a as Map);
        _route = RouteData.fromJson(m);
        _follow = true;
        if (_styleReady) await showRoute(_map!, _route!);
      case 'clearRoute':
        _route = null;
        await _clearRoute();
      case 'zoom':
        _zoomDelta = (_zoomDelta + (a as num)).clamp(-4.0, 2.0);
      case 'recentre':
        _follow = true;
        _zoomDelta = 0;
      case 'pan':
        await _pan(a as int);
      case 'lang':
        Lang.notifier.value = a == 'ar';
    }
    return null;
  }

  Future<void> _clearRoute() async {
    final c = _map;
    if (c == null || !_styleReady) return;
    for (final id in ['route-ground', 'route-ribbon', 'route-alts', 'route-traffic']) {
      await c.setGeoJsonSource(id, _empty);
    }
  }

  /// CarPlay's arrow buttons: move the map a third of the screen that way.
  Future<void> _pan(int dir) async {
    final c = _map, cam = _map?.cameraPosition;
    if (c == null || cam == null) return;
    _follow = false;
    final step = 250 * math.pow(2, 17 - cam.zoom).toDouble();
    var dx = 0.0, dy = 0.0; // screen right / up
    if (dir & 1 != 0) dx -= step; // left
    if (dir & 2 != 0) dx += step; // right
    if (dir & 4 != 0) dy += step; // up
    if (dir & 8 != 0) dy -= step; // down
    final b = cam.bearing * math.pi / 180;
    final move = Vec(math.cos(b), -math.sin(b)) * dx + Vec(math.sin(b), math.cos(b)) * dy;
    final ll = Geo.toLonLat(Geo.toXY(cam.target.longitude, cam.target.latitude) + move);
    await c.animateCamera(CameraUpdate.newLatLng(LatLng(ll[1], ll[0])), duration: const Duration(milliseconds: 300));
    await _updateTiles(ll[0], ll[1]);
  }

  Future<void> _onStyleLoaded() async {
    final c = _map, demo = _demo;
    if (c == null || demo == null) return;
    final theme = _theme;
    try {
      await addCityLayers(c, demo, theme: theme);
    } catch (_) {
      return;
    }
    if (theme != _theme) return;
    _styleReady = true;
    _landmarks = null;
    _signs = null;
    _tiles.reset();
    if (_route != null) {
      await showRoute(c, _route!);
    } else {
      await _clearRoute();
    }
    if (_lon != null) await _updateTiles(_lon!, _lat!);
    try {
      _landmarks = await addLandmarkLayer(c);
      _signs = await addSignLayers(c, theme);
      final box = _tiles.shownBox;
      if (box != null) {
        await drawLandmarks(c, _landmarks!, box);
        await drawNamePlates(c, _signs!, box);
      }
    } catch (_) {}
  }

  Future<void> _updateTiles(double lon, double lat) async {
    final c = _map;
    if (c == null || !_styleReady || _tilesBusy || !_tiles.needsUpdate(lon, lat)) return;
    _tilesBusy = true;
    try {
      final t = await _tiles.around(lon, lat);
      await c.setGeoJsonSource('buildings', t['b']!);
      await c.setGeoJsonSource('roads-local', t['r']!);
      await c.setGeoJsonSource('areas', t['a']!);
      final box = _tiles.shownBox;
      if (box != null && _landmarks != null) await drawLandmarks(c, _landmarks!, box);
      if (box != null && _signs != null) await drawNamePlates(c, _signs!, box);
    } catch (_) {
      _tiles.reset();
    } finally {
      _tilesBusy = false;
    }
  }

  /// Car and camera, 10 times a second (the phone already smooths the car).
  Future<void> _draw() async {
    final c = _map, lon = _lon, lat = _lat;
    if (c == null || !_styleReady || lon == null || lat == null || _busy) return;
    _busy = true;
    try {
      await c.setGeoJsonSource('puck', puckGeoJson(lon, lat, _heading, _height, theme: _theme));
      if (_follow) {
        // CarPlay's turn panel covers the left side: keep the car right of centre, looking ahead
        final h = _heading * math.pi / 180;
        final fwd = Vec(math.sin(h), math.cos(h)), right = Vec(math.cos(h), -math.sin(h));
        final zoom = 17.2 - 1.6 * (_speed * 3.6 / 100).clamp(0.0, 1.0) + _zoomDelta;
        final scale = math.pow(2, 17 - zoom).toDouble();
        final t = Geo.toLonLat(Geo.toXY(lon, lat) + fwd * (45 * scale) - right * (35 * scale));
        await c.moveCamera(CameraUpdate.newCameraPosition(CameraPosition(target: LatLng(t[1], t[0]), zoom: zoom, tilt: 55, bearing: _heading)));
        await _updateTiles(lon, lat);
      }
    } catch (_) {
      // style reloading
    } finally {
      _busy = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final waiting = _lastState == null;
    return Scaffold(
      backgroundColor: Color(MapPalette.of(_theme).ui),
      body: Stack(
        children: [
          if (_demo != null)
            MapLibreMap(
              styleString: baseStyle(_theme),
              initialCameraPosition: const CameraPosition(target: LatLng(30.0725, 31.3460), zoom: 15.5, tilt: 50),
              compassEnabled: false,
              attributionButtonPosition: AttributionButtonPosition.bottomRight,
              trackCameraPosition: true,
              onMapCreated: (c) => _map = c,
              onStyleLoadedCallback: _onStyleLoaded,
            ),
          if (waiting)
            Center(
              child: Card(
                color: const Color(0xE617202A),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
                  child: Text(tr('Open Cairo Nav on your iPhone to start'), style: const TextStyle(color: Colors.white, fontSize: 18)),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
