"""Download OpenStreetMap data for an area from Overpass (with retries).

Usage: python tools/fetch_area.py raw/cfc  S W N E [--only roads.json,pois.json] [--grid 4]
Writes roads.json, areas.json, buildings.json, signs.json and pois.json into the folder.
--grid N splits the box into N x N pieces (Overpass refuses very large boxes) and merges
them, keeping each OSM element once.
"""
import json
import sys
import time
import urllib.parse
import urllib.request

out, s, w, n, e = sys.argv[1], *map(float, sys.argv[2:6])
only = sys.argv[sys.argv.index("--only") + 1].split(",") if "--only" in sys.argv else None
grid = int(sys.argv[sys.argv.index("--grid") + 1]) if "--grid" in sys.argv else 1


def queries(bbox): return {
    "roads.json": f"""[out:json][timeout:180];
(way["highway"~"^(motorway|trunk|primary|secondary|tertiary|unclassified|residential|living_street|service|motorway_link|trunk_link|primary_link|secondary_link|tertiary_link)$"]({bbox});
 node["highway"="traffic_signals"]({bbox}););
out geom;""",
    "areas.json": f"""[out:json][timeout:180];
(way["leisure"~"^(garden|park|pitch|stadium|sports_centre|playground|recreation_ground)$"]({bbox});
 way["landuse"~"^(grass|village_green|recreation_ground|meadow|cemetery|greenfield|military|construction|brownfield)$"]({bbox});
 way["amenity"="parking"]({bbox});
 way["natural"~"^(water|sand)$"]({bbox});
 way["leisure"="swimming_pool"]({bbox}););
out geom;""",
    "buildings.json": f"""[out:json][timeout:240];
(way["building"]({bbox}); relation["building"]({bbox}););
out geom;""",
    # road signs and markings mapped as points: stop, give way, crossings, speed cameras, sign codes
    "signs.json": f"""[out:json][timeout:180];
(node["highway"~"^(stop|give_way|crossing|speed_camera|traffic_signals)$"]({bbox});
 node["traffic_sign"]({bbox});
 node["enforcement"]({bbox});
 node["crossing"]({bbox}););
out;""",
    # named places for the search box (OSM has English and Arabic names: name, name:en, name:ar)
    "pois.json": f"""[out:json][timeout:240];
(nwr["name"]["amenity"]({bbox}); nwr["name"]["shop"]({bbox}); nwr["name"]["tourism"]({bbox});
 nwr["name"]["leisure"]({bbox}); nwr["name"]["office"]({bbox}); nwr["name"]["healthcare"]({bbox});
 nwr["name"]["building"]({bbox}); nwr["name"]["place"]({bbox}); nwr["name"]["landuse"]({bbox});
 nwr["name"]["historic"]({bbox}); nwr["name"]["public_transport"="station"]({bbox}); nwr["name"]["railway"="station"]({bbox}););
out tags center;""",
}
SERVERS = ["https://overpass-api.de/api/interpreter", "https://overpass.kumi.systems/api/interpreter"]



def fetch(name, q):
    for attempt in range(8):
        url = SERVERS[attempt % len(SERVERS)]
        try:
            req = urllib.request.Request(url, data=urllib.parse.urlencode({"data": q}).encode(),
                                         headers={"User-Agent": "map-demo-builder/1.0"})
            with urllib.request.urlopen(req, timeout=300) as r:
                data = json.loads(r.read().decode("utf-8"))
            if "remark" in data and "error" in data["remark"].lower():
                raise RuntimeError(data["remark"])
            return data
        except Exception as ex:
            print(name, "attempt", attempt + 1, "failed:", str(ex)[:100], flush=True)
            time.sleep(10 + attempt * 10)
    sys.exit(f"could not download {name}")


boxes = [(s + (n - s) * i / grid, w + (e - w) * j / grid, s + (n - s) * (i + 1) / grid, w + (e - w) * (j + 1) / grid)
         for i in range(grid) for j in range(grid)]
for name in queries("0,0,0,0"):
    if only and name not in only:
        continue
    merged, seen = None, set()
    for k, b in enumerate(boxes):
        data = fetch(name, queries(",".join(f"{v:.5f}" for v in b))[name])
        if merged is None:
            merged = {kk: v for kk, v in data.items() if kk != "elements"}
            merged["elements"] = []
        for el in data["elements"]:
            key = (el["type"], el["id"])
            if key not in seen:
                seen.add(key)
                merged["elements"].append(el)
        if grid > 1:
            print(f"  {name} piece {k + 1}/{len(boxes)}: {len(merged['elements'])} so far", flush=True)
            time.sleep(3)
    with open(f"{out}/{name}", "w", encoding="utf-8") as f:
        json.dump(merged, f, ensure_ascii=False)
    print(name, len(merged["elements"]), "elements", flush=True)
