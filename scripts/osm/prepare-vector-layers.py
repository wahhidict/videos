#!/usr/bin/env python3
"""Clip and normalize Damascus OSM candidate GeoJSON into vector-tile layers.

The OSM governorate relation is used only as a map-data clipping boundary.
It is never copied into WASEL service_zones or treated as a delivery polygon.
"""
from __future__ import annotations

import json
import sys
from pathlib import Path
from typing import Any

from shapely.geometry import mapping, shape
from shapely.validation import make_valid

ROOT = Path(sys.argv[1] if len(sys.argv) > 1 else "data/osm/damascus")
BOUNDARY_RELATION_ID = 7328462
EXPECTED_NAME_AR = "محافظة دمشق"


def load_collection(name: str) -> list[dict[str, Any]]:
    path = ROOT / name
    data = json.loads(path.read_text(encoding="utf-8"))
    return data.get("features", [])


def props_of(feature: dict[str, Any]) -> dict[str, Any]:
    return feature.get("properties") or {}


def first(props: dict[str, Any], *keys: str) -> Any:
    for key in keys:
        value = props.get(key)
        if value is not None and str(value).strip():
            return value
    return None


def normalize(feature: dict[str, Any], layer: str, clipped: Any) -> dict[str, Any] | None:
    props = props_of(feature)
    osm_type = props.get("@type")
    osm_id = props.get("@id")
    if osm_type is None or osm_id is None:
        return None

    common = {
        "osm_type": str(osm_type),
        "osm_id": int(osm_id),
        "name": first(props, "name:ar", "name", "name:en"),
        "name_ar": first(props, "name:ar", "official_name:ar"),
        "name_en": first(props, "name:en", "official_name:en"),
        "ref": first(props, "ref"),
    }

    if layer == "roads":
        if osm_type != "way" or props.get("highway") is None:
            return None
        if clipped.geom_type not in {"LineString", "MultiLineString"}:
            return None
        attrs = {
            **common,
            "highway": props.get("highway"),
            "oneway": props.get("oneway", "no"),
            "access": props.get("access"),
            "motor_vehicle": props.get("motor_vehicle"),
            "vehicle": props.get("vehicle"),
            "maxspeed": props.get("maxspeed"),
            "surface": props.get("surface"),
            "service": props.get("service"),
            "bridge": props.get("bridge"),
            "tunnel": props.get("tunnel"),
            "layer": props.get("layer"),
        }
    elif layer == "places":
        if clipped.geom_type not in {"Point", "MultiPoint", "LineString", "MultiLineString", "Polygon", "MultiPolygon"}:
            return None
        attrs = {
            **common,
            "place_type": first(props, "place", "boundary", "amenity", "shop", "tourism"),
            "admin_level": props.get("admin_level"),
        }
    elif layer == "addresses":
        if not any(str(k).startswith("addr:") for k in props):
            return None
        attrs = {
            **common,
            "house_number": props.get("addr:housenumber"),
            "street": props.get("addr:street"),
            "suburb": props.get("addr:suburb"),
            "district": props.get("addr:district"),
            "city": props.get("addr:city") or "دمشق",
            "postcode": props.get("addr:postcode"),
        }
    elif layer == "amenities":
        amenity = props.get("amenity")
        if not amenity:
            return None
        attrs = {
            **common,
            "amenity": amenity,
            "shop": props.get("shop"),
            "tourism": props.get("tourism"),
            "leisure": props.get("leisure"),
            "opening_hours": props.get("opening_hours"),
            "cuisine": props.get("cuisine"),
            "phone": props.get("phone"),
        }
    elif layer == "buildings":
        if props.get("building") is None or clipped.geom_type not in {"Polygon", "MultiPolygon"}:
            return None
        attrs = {
            **common,
            "building": props.get("building"),
            "building_levels": props.get("building:levels"),
            "building_material": props.get("building:material"),
            "roof_shape": props.get("roof:shape"),
        }
    elif layer == "landuse":
        if not any(props.get(key) is not None for key in ("landuse", "leisure", "natural")):
            return None
        if clipped.geom_type not in {"Polygon", "MultiPolygon"}:
            return None
        attrs = {
            **common,
            "landuse": props.get("landuse"),
            "leisure": props.get("leisure"),
            "natural": props.get("natural"),
        }
    elif layer == "water":
        if props.get("natural") != "water" and props.get("waterway") is None:
            return None
        if clipped.geom_type not in {"Polygon", "MultiPolygon", "LineString", "MultiLineString"}:
            return None
        attrs = {
            **common,
            "natural": props.get("natural"),
            "waterway": props.get("waterway"),
            "water": props.get("water"),
        }
    elif layer == "boundaries":
        if props.get("boundary") != "administrative":
            return None
        if clipped.geom_type not in {"Polygon", "MultiPolygon"}:
            return None
        attrs = {
            **common,
            "admin_level": props.get("admin_level"),
            "boundary": "administrative",
        }
    else:
        return None

    # Drop null properties to keep the vector archive compact.
    attrs = {key: value for key, value in attrs.items() if value is not None}
    return {
        "type": "Feature",
        "id": f"{osm_type}/{osm_id}",
        "properties": attrs,
        "geometry": mapping(clipped),
    }


def main() -> None:
    boundary_features = load_collection("damascus-admin-boundary-review.geojson")
    boundary_feature = next(
        (
            feature for feature in boundary_features
            if int(props_of(feature).get("@id", -1)) == BOUNDARY_RELATION_ID
            and props_of(feature).get("@type") == "relation"
            and props_of(feature).get("admin_level") == "4"
            and first(props_of(feature), "name:ar", "name") == EXPECTED_NAME_AR
        ),
        None,
    )
    if boundary_feature is None:
        raise SystemExit("Expected Damascus Governorate relation 7328462 not found; refusing to clip.")
    boundary = make_valid(shape(boundary_feature["geometry"]))
    if boundary.is_empty or not boundary.is_valid or boundary.geom_type not in {"Polygon", "MultiPolygon"}:
        raise SystemExit("Damascus Governorate candidate geometry is invalid; refusing to build tiles.")

    layers = {
        "roads": "damascus-road-candidates.geojson",
        "places": "damascus-place-candidates.geojson",
        "addresses": "damascus-address-candidates.geojson",
        "amenities": "damascus-amenity-candidates.geojson",
        "buildings": "damascus-building-candidates.geojson",
        "landuse": "damascus-landuse-candidates.geojson",
        "water": "damascus-water-candidates.geojson",
        "boundaries": "damascus-admin-boundary-review.geojson",
    }
    manifest: dict[str, Any] = {
        "source": "OpenStreetMap contributors",
        "license": "ODbL 1.0; attribution required",
        "clipping_boundary": {
            "osm_type": "relation",
            "osm_id": BOUNDARY_RELATION_ID,
            "name": EXPECTED_NAME_AR,
            "admin_level": 4,
            "purpose": "map-data clipping only; not WASEL delivery coverage",
            "bounds": list(boundary.bounds),
        },
        "layers": {},
    }

    for layer, filename in layers.items():
        output = []
        for feature in load_collection(filename):
            try:
                geom = shape(feature.get("geometry"))
                if geom.is_empty:
                    continue
                clipped = make_valid(geom).intersection(boundary)
                if clipped.is_empty:
                    continue
                normalized = normalize(feature, layer, clipped)
                if normalized is not None:
                    output.append(normalized)
            except Exception:
                # A single malformed feature must not corrupt the whole import.
                continue

        output_path = ROOT / f"tile-{layer}.geojson"
        output_path.write_text(
            json.dumps({"type": "FeatureCollection", "features": output}, ensure_ascii=False, separators=(",", ":")) + "\n",
            encoding="utf-8",
        )
        manifest["layers"][layer] = {"features": len(output), "file": output_path.name, "bytes": output_path.stat().st_size}

    (ROOT / "tile-build-manifest.json").write_text(
        json.dumps(manifest, ensure_ascii=False, indent=2) + "\n",
        encoding="utf-8",
    )
    for layer, info in manifest["layers"].items():
        print(f"{layer}: {info['features']} features ({info['bytes']} bytes)")
    print("Map clipping completed. Delivery coverage was not changed.")


if __name__ == "__main__":
    main()
