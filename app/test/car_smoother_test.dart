import 'dart:io';

import 'package:cairo_nav/geo/geo.dart';
import 'package:cairo_nav/nav/car_smoother.dart';
import 'package:cairo_nav/nav/saved_places.dart';
import 'package:cairo_nav/nav/search.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('the drawn car does not trail behind a moving car', () {
    final s = CarSmoother();
    var now = DateTime(2026, 11, 29, 8);
    s.clock = () => now;
    const v = 15.0; // m/s, driving north
    final t0 = now;
    double truth(DateTime t) => v * t.difference(t0).inMilliseconds / 1000;
    var worst = 0.0;
    for (var tick = 0; tick < 20 * 30; tick++) {
      now = t0.add(Duration(milliseconds: tick * 50));
      if (tick % 20 == 10) {
        // a fix arrives half a second after the GPS measured it
        final measured = now.subtract(const Duration(milliseconds: 500));
        s.addFix(Vec(0, truth(measured)), speed: v, gpsHeading: 0, deckHeight: 0, time: measured);
      }
      if (!s.ready) continue;
      s.step(0.05);
      if (tick > 20 * 5) {
        // where the car is now, plus the chip's own filtering delay the app makes up for
        final err = (s.pos!.y - (truth(now) + v * CarSmoother.lead)).abs();
        if (err > worst) worst = err;
      }
    }
    expect(worst, lessThan(1.0));
  });

  test('home, work and favourites are kept', () async {
    final dir = await Directory.systemTemp.createTemp('saved');
    final f = File('${dir.path}/saved.json');
    final a = SavedPlaces(file: f);
    await a.save('home', const Place('Building 12', 'Nasr City', 31.33, 30.07));
    await a.save('work', const Place('Office', '', 31.40, 30.03));
    await a.save('fav', const Place('Gold\'s Gym', '', 31.35, 30.06), label: 'Gym');
    await a.save('home', const Place('New flat', '', 31.45, 30.02)); // moving house replaces Home
    final b = SavedPlaces(file: f);
    expect((await b.slot('home'))!.place.name, 'New flat');
    expect((await b.slot('work'))!.place.lon, 31.40);
    expect((await b.favourites()).single.label, 'Gym');
    await b.remove((await b.favourites()).single);
    expect(await SavedPlaces(file: f).favourites(), isEmpty);
    await dir.delete(recursive: true);
  });
}
