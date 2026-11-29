import 'dart:io';

import 'package:flutter/services.dart';

import '../nav/route_data.dart';

/// Phone side of CarPlay (ios/Runner/CarPlay.swift): sends the car screen the
/// car's position, the route, the next turn and alerts; receives destinations
/// picked on the car screen. Does nothing on Android or with no car connected.
class CarLink {
  CarLink._();
  static final instance = CarLink._();

  static const _ch = MethodChannel('cairo_nav/carplay');

  /// A CarPlay screen is connected.
  bool connected = false;

  /// Called when a CarPlay screen connects or its map starts: send it everything again.
  void Function()? onConnected;

  /// A destination picked on the car screen ({name, detail, lon, lat, kind}).
  void Function(Map<String, dynamic> place)? onPlanTo;

  /// "End" pressed on the car screen.
  void Function()? onEnd;

  /// Search typed on the car screen: results as {name, detail, lon, lat, kind}.
  Future<List<Map<String, dynamic>>> Function(String text)? onSearch;

  DateTime _lastState = DateTime(2000);

  void init() {
    if (!Platform.isIOS) return;
    _ch.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'connected':
          connected = call.arguments == true;
          if (connected) onConnected?.call();
        case 'carReady':
          connected = true;
          onConnected?.call();
        case 'planTo':
          onPlanTo?.call(Map<String, dynamic>.from(call.arguments as Map));
        case 'end':
          onEnd?.call();
        case 'search':
          return await onSearch?.call(call.arguments as String) ?? const <Map<String, dynamic>>[];
      }
      return null;
    });
  }

  Future<void> _send(String method, [Object? args]) async {
    if (!connected) return;
    try {
      await _ch.invokeMethod(method, args);
    } catch (_) {
      // no CarPlay support in this build
    }
  }

  /// The drawn car, about 10 times a second.
  void state({required double lon, required double lat, required double heading, required double height, required double speed}) {
    final now = DateTime.now();
    if (!connected || now.difference(_lastState).inMilliseconds < 90) return;
    _lastState = now;
    _send('state', {'lon': lon, 'lat': lat, 'heading': heading, 'height': height, 'speed': speed});
  }

  void theme(String name) => _send('theme', name);

  /// 'en' or 'ar': CarPlay buttons and lists, and the car map's messages.
  void lang(String code) => _send('lang', code);

  void route(RouteData r, {required String dest, required double destLon, required double destLat, required String summary}) =>
      _send('route', {
        'coords': r.coords,
        'elev': r.elev,
        'cum': r.cum,
        'distance': r.distance,
        'dest': dest,
        'destLon': destLon,
        'destLat': destLat,
        'summary': summary,
      });

  void clearRoute() => _send('clearRoute');

  /// Next turn and what is left of the trip.
  void guidance({
    required String text,
    required String kind,
    required double distance,
    required double timeToTurn,
    required double remainingM,
    required double remainingS,
  }) =>
      _send('guidance', {
        'text': text,
        'kind': kind,
        'distance': distance,
        'timeToTurn': timeToTurn,
        'remainingM': remainingM,
        'remainingS': remainingS,
      });

  void alert(String title, [String? subtitle]) => _send('alert', {'title': title, 'subtitle': subtitle});

  /// Home, Work, favourites and recent places for the car's Places list.
  void places(List<Map<String, dynamic>> list) => _send('places', list);
}
