#!/usr/bin/env python3
"""Filter Osmium's exported boundary candidates to named administrative polygons.

Osmium export includes referenced member objects as well as relations. This
filter keeps only polygonal administrative features with a stable OSM relation
identity so reviewers do not mistake member ways/nodes for city boundaries.
"""
from __future__ import annotations

import json
import sys
from pathlib import Path


def main() -> int:
    if len(sys.argv) != 3:
        raise SystemExit("usage: filter-boundaries.py INPUT.geojson OUTPUT.geojson")

    source = Path(sys.argv[1])
    target = Path(sys.argv[2])
    document = json.loads(source.read_text(encoding="utf-8"))
    features = document.get("features", [])
    selected = []

    for feature in features:
        properties = feature.get("properties") or {}
        geometry = feature.get("geometry") or {}
        osm_type = properties.get("@type") or properties.get("type")
        osm_id = properties.get("@id") or properties.get("id")
        is_relation = osm_type == "relation" and osm_id is not None
        is_polygon = geometry.get("type") in {"Polygon", "MultiPolygon"}
        if properties.get("boundary") == "administrative" and is_relation and is_polygon:
            selected.append(feature)

    if not selected:
        raise SystemExit(
            "No relation-only administrative polygons found; verify Osmium "
            "export --add-unique-id=type_id output before reviewing boundaries."
        )

    output = {
        "type": "FeatureCollection",
        "name": "Damascus administrative boundary candidates",
        "metadata": {
            "source": "OpenStreetMap contributors",
            "selection": "boundary=administrative; relation identity; polygon geometry",
            "review_only": True,
        },
        "features": selected,
    }
    target.write_text(
        json.dumps(output, ensure_ascii=False, separators=(",", ":")) + "\n",
        encoding="utf-8",
    )
    print(f"Selected {len(selected)} administrative relation polygons")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
