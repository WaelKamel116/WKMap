import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import 'search.dart';

/// A place the driver keeps: Home, Work, or a favourite with its own name.
class SavedPlace {
  const SavedPlace(this.slot, this.label, this.place);

  /// 'home', 'work' or 'fav'.
  final String slot;

  /// What the driver calls it ("Home", "Gym", "Mum's") .
  final String label;
  final Place place;

  Map<String, dynamic> toJson() => {'s': slot, 'l': label, 'p': place.toJson()};
  static SavedPlace fromJson(Map<String, dynamic> j) =>
      SavedPlace(j['s'] as String, j['l'] as String, Place.fromJson(j['p'] as Map<String, dynamic>));
}

/// Home, Work and favourites, kept on the phone (saved_places.json).
class SavedPlaces {
  SavedPlaces({File? file}) : _fixedFile = file;
  final File? _fixedFile;

  List<SavedPlace> _all = [];
  bool _loaded = false;

  Future<File> _file() async => _fixedFile ?? File('${(await getApplicationDocumentsDirectory()).path}/saved_places.json');

  Future<List<SavedPlace>> all() async {
    if (!_loaded) {
      _loaded = true;
      try {
        final f = await _file();
        if (await f.exists()) {
          _all = [for (final j in jsonDecode(await f.readAsString()) as List) SavedPlace.fromJson(j as Map<String, dynamic>)];
        }
      } catch (_) {
        _all = [];
      }
    }
    return List.unmodifiable(_all);
  }

  Future<SavedPlace?> slot(String s) async {
    for (final p in await all()) {
      if (p.slot == s) return p;
    }
    return null;
  }

  Future<List<SavedPlace>> favourites() async => [for (final p in await all()) if (p.slot == 'fav') p];

  /// Home and Work replace the old one; a favourite replaces one with the same name.
  Future<void> save(String slot, Place place, {String? label}) async {
    await all();
    final name = label ?? (slot == 'home' ? 'Home' : slot == 'work' ? 'Work' : place.name);
    _all = [
      for (final p in _all)
        if (!(p.slot == slot && (slot != 'fav' || p.label.toLowerCase() == name.toLowerCase()))) p,
      SavedPlace(slot, name, Place(place.name, place.detail, place.lon, place.lat, kind: place.kind)),
    ];
    await _write();
  }

  Future<void> remove(SavedPlace s) async {
    await all();
    _all = [for (final p in _all) if (!(p.slot == s.slot && p.label == s.label)) p];
    await _write();
  }

  Future<void> _write() async {
    try {
      await (await _file()).writeAsString(jsonEncode([for (final p in _all) p.toJson()]));
    } catch (_) {}
  }
}
