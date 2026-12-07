"""Cut roads, areas, signs and named places for a box out of an OpenStreetMap extract (.osm.pbf),
in the same JSON form as tools/fetch_area.py writes from Overpass, so build_area.py reads either.

Use it for large areas, where the public Overpass servers time out or refuse:
  curl -L -o raw/osm/egypt-latest.osm.pbf https://download.geofabrik.de/africa/egypt-latest.osm.pbf
  python tools/osm_extract.py raw/osm/egypt-latest.osm.pbf raw/cairo S W N E
Writes roads.json, areas.json, signs.json and pois.json (pip install osmium).
"""
import json
import sys

import osmium

src, out, S, W, N, E = sys.argv[1], sys.argv[2], *map(float, sys.argv[3:7])

ROAD = {"motorway", "trunk", "primary", "secondary", "tertiary", "unclassified", "residential", "living_street", "service",
        "motorway_link", "trunk_link", "primary_link", "secondary_link", "tertiary_link"}
AREA = {"leisure": {"garden", "park", "pitch", "stadium", "sports_centre", "playground", "recreation_ground", "swimming_pool"},
        "landuse": {"grass", "village_green", "recreation_ground", "meadow", "cemetery", "greenfield", "military", "construction",
                    "brownfield"},
        "amenity": {"parking"}, "natural": {"water", "sand"}}
SIGN_HW = {"stop", "give_way", "crossing", "speed_camera", "traffic_signals"}
POI_KEYS = ("amenity", "shop", "tourism", "leisure", "office", "healthcare", "building", "place", "landuse", "historic")


def inside(lon, lat): return S <= lat <= N and W <= lon <= E


def is_poi(t):
    return "name" in t and (any(k in t for k in POI_KEYS) or t.get("public_transport") == "station" or t.get("railway") == "station")


def is_area(t): return any(t.get(k) in v for k, v in AREA.items())


class H(osmium.SimpleHandler):
    def __init__(self):
        super().__init__()
        self.roads, self.areas, self.signs, self.pois = [], [], [], []

    def node(self, n):
        if not n.location.valid() or not inside(n.location.lon, n.location.lat) or not len(n.tags):
            return
        t = {k: v for k, v in n.tags}
        el = {"type": "node", "id": n.id, "lat": n.location.lat, "lon": n.location.lon, "tags": t}
        if t.get("highway") == "traffic_signals":
            self.roads.append(el)
        if t.get("highway") in SIGN_HW or "traffic_sign" in t or "enforcement" in t or "crossing" in t:
            self.signs.append(el)
        if is_poi(t):
            self.pois.append(el)

    def way(self, w):
        t = {k: v for k, v in w.tags}
        road, area, poi = t.get("highway") in ROAD, is_area(t), is_poi(t)
        if not (road or area or poi):
            return
        try:
            pts = [(n.ref, n.lon, n.lat) for n in w.nodes]
        except osmium.InvalidLocationError:
            pts = [(n.ref, n.lon, n.lat) for n in w.nodes if n.location.valid()]
        if len(pts) < 2 or not any(inside(x, y) for _, x, y in pts):
            return
        geom = [{"lat": y, "lon": x} for _, x, y in pts]
        if road:
            self.roads.append({"type": "way", "id": w.id, "nodes": [r for r, _, _ in pts], "geometry": geom, "tags": t})
        if area:
            self.areas.append({"type": "way", "id": w.id, "nodes": [r for r, _, _ in pts], "geometry": geom, "tags": t})
        if poi:
            xs, ys = [x for _, x, _ in pts], [y for _, _, y in pts]
            self.pois.append({"type": "way", "id": w.id, "center": {"lat": (min(ys) + max(ys)) / 2, "lon": (min(xs) + max(xs)) / 2},
                              "tags": t})

    def area(self, a):
        # named places mapped as multipolygon relations (big malls, universities, districts)
        if a.from_way():
            return
        t = {k: v for k, v in a.tags}
        if not is_poi(t):
            return
        xs, ys = [], []
        for ring in a.outer_rings():
            for n in ring:
                if n.location.valid():
                    xs.append(n.lon)
                    ys.append(n.lat)
        if not xs:
            return
        c = {"lat": (min(ys) + max(ys)) / 2, "lon": (min(xs) + max(xs)) / 2}
        if inside(c["lon"], c["lat"]):
            self.pois.append({"type": "relation", "id": a.orig_id(), "center": c, "tags": t})


h = H()
h.apply_file(src, locations=True, idx="flex_mem")
for name, els in (("roads.json", h.roads), ("areas.json", h.areas), ("signs.json", h.signs), ("pois.json", h.pois)):
    with open(f"{out}/{name}", "w", encoding="utf-8") as f:
        json.dump({"version": 0.6, "generator": "osm_extract.py", "elements": els}, f, ensure_ascii=False)
    print(name, len(els), "elements", flush=True)
