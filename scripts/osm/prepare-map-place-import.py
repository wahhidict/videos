#!/usr/bin/env python3
"""Normalize reviewed Damascus OSM place/address candidates for Supabase import.

Keeps only public geographic labels and address fields. Contact/operating
information is deliberately excluded. Output matches wasel_import_map_places.
"""
from __future__ import annotations
import argparse, json
from pathlib import Path
from typing import Any

def clean(value: Any) -> str | None:
    if value is None: return None
    value = " ".join(str(value).replace("\u200e", "").replace("\u202b", "").split())
    return value or None

def score(props: dict[str, Any], geometry: dict[str, Any]) -> tuple[int, int, int]:
    kind = geometry.get("type")
    return (
        int(bool(props.get("place")) and kind in ("Polygon", "MultiPolygon")),
        int(kind == "Point"),
        int(bool(props.get("name") or props.get("name:ar") or props.get("addr:housenumber"))),
    )

def collect(paths: list[Path]) -> dict[tuple[str, int], dict[str, Any]]:
    result: dict[tuple[str, int], dict[str, Any]] = {}
    codes = {"node": "N", "way": "W", "relation": "R"}
    for path in paths:
        payload = json.loads(path.read_text(encoding="utf-8"))
        for feature in payload.get("features", []):
            props = feature.get("properties") or {}
            geom = feature.get("geometry")
            kind = codes.get(str(props.get("@type", "")).lower())
            try: osm_id = int(props.get("@id"))
            except (TypeError, ValueError): continue
            if kind is None or osm_id <= 0 or not isinstance(geom, dict) or geom.get("type") not in ("Point", "LineString", "Polygon", "MultiPolygon"):
                continue
            key = (kind, osm_id)
            if key not in result:
                result[key] = {"properties": dict(props), "geometry": geom}
                continue
            old = result[key]["properties"]
            for k, v in props.items():
                if v not in (None, "") and old.get(k) in (None, ""): old[k] = v
            if score(props, geom) > score(old, result[key]["geometry"]):
                result[key]["geometry"] = geom
    return result

def normalize(kind: str, osm_id: int, props: dict[str, Any], geom: dict[str, Any]) -> dict[str, Any] | None:
    house = clean(props.get("addr:housenumber"))
    street = clean(props.get("addr:street"))
    suburb = clean(props.get("addr:suburb")) or clean(props.get("is_in:suburb"))
    district = clean(props.get("addr:district")) or clean(props.get("is_in:district"))
    city = clean(props.get("addr:city")) or clean(props.get("is_in:city")) or clean(props.get("addr:province"))
    postcode = clean(props.get("addr:postcode"))
    name, name_ar, name_en = clean(props.get("name")), clean(props.get("name:ar")), clean(props.get("name:en"))
    if not name_ar and name and any("\u0600" <= ch <= "\u06ff" for ch in name): name_ar = name
    if not name_en and name and not name_ar: name_en = name
    place_type = next((clean(props.get(k)) for k in ("place","amenity","shop","tourism","leisure","office","healthcare") if clean(props.get(k))), None)
    if not place_type: place_type = "address" if house or street or postcode else "feature"
    has_poi = any(clean(props.get(k)) for k in ("amenity","shop","tourism","leisure","office","healthcare"))
    if not (name or name_ar or name_en or house or has_poi or clean(props.get("place"))): return None
    safe = {
        "osm_type":kind,"osm_id":osm_id,"place_type":place_type,"name":name,
        "name_ar":name_ar,"name_en":name_en,"house_number":house,"street":street,
        "suburb":suburb,"district":district,"city":city,"postcode":postcode,
        "ref":clean(props.get("ref")),"amenity":clean(props.get("amenity")),
        "shop":clean(props.get("shop")),"tourism":clean(props.get("tourism")),
        "leisure":clean(props.get("leisure")),"office":clean(props.get("office")),
        "healthcare":clean(props.get("healthcare")),
    }
    safe = {k:v for k,v in safe.items() if v is not None}
    return {"type":"Feature","properties":safe,"geometry":geom}

def main() -> None:
    parser=argparse.ArgumentParser()
    parser.add_argument("--input-dir",required=True,type=Path)
    parser.add_argument("--output-dir",required=True,type=Path)
    parser.add_argument("--batch-size",type=int,default=250)
    args=parser.parse_args()
    if not 1 <= args.batch_size <= 500: raise SystemExit("batch-size must be between 1 and 500")
    names=("damascus-place-candidates.geojson","damascus-address-candidates.geojson")
    inputs=[args.input_dir/name for name in names]
    for path in inputs:
        if not path.is_file(): raise SystemExit(f"Missing OSM candidate input: {path}")
    merged=collect(inputs)
    features=[item for (kind,oid),entry in merged.items() if (item:=normalize(kind,oid,entry["properties"],entry["geometry"])) is not None]
    features.sort(key=lambda x:(x["properties"]["osm_type"],x["properties"]["osm_id"]))
    if len(features)<300: raise SystemExit(f"Unexpectedly small OSM import: {len(features)}")
    out=args.output_dir; batch_dir=out/"batches"; batch_dir.mkdir(parents=True,exist_ok=True)
    for old in batch_dir.glob("batch-*.json"): old.unlink()
    for i,start in enumerate(range(0,len(features),args.batch_size)):
        (batch_dir/f"batch-{i:04d}.json").write_text(json.dumps({"p_features":features[start:start+args.batch_size]},ensure_ascii=False,separators=(",",":")),encoding="utf-8")
    manifest={
        "source":"Geofabrik Syria OSM extract / Damascus candidates",
        "attribution":"© OpenStreetMap contributors","license":"ODbL",
        "input_files":list(names),
        "input_feature_count":sum(len(json.loads(p.read_text(encoding="utf-8")).get("features",[])) for p in inputs),
        "deduplicated_normalized_feature_count":len(features),
        "batch_size":args.batch_size,"batch_count":(len(features)+args.batch_size-1)//args.batch_size,
        "contact_fields_stripped":["phone","email","website","opening_hours","contact:*"],
    }
    (out/"manifest.json").write_text(json.dumps(manifest,ensure_ascii=False,indent=2),encoding="utf-8")
    print(json.dumps(manifest,ensure_ascii=False))
if __name__=="__main__": main()
