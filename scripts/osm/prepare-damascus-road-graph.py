#!/usr/bin/env python3
"""Build a directed OSM road graph for Supabase pgRouting import.

Costs are seconds based on OSM maxspeed or a conservative highway-class
fallback; they are not live traffic predictions. OSM turn restrictions are
not part of this candidate extract and must be imported separately.
"""
from __future__ import annotations
import argparse, hashlib, json, math, re
from pathlib import Path
from typing import Any

BBOX = (36.15, 33.42, 36.42, 33.62)
ALLOWED = {
    "motorway", "motorway_link", "trunk", "trunk_link", "primary", "primary_link",
    "secondary", "secondary_link", "tertiary", "tertiary_link", "unclassified",
    "residential", "living_street", "service", "road", "track",
}
DEFAULT_SPEED = {
    "motorway":80,"motorway_link":45,"trunk":65,"trunk_link":40,
    "primary":45,"primary_link":35,"secondary":40,"secondary_link":30,
    "tertiary":35,"tertiary_link":25,"unclassified":25,
    "residential":25,"living_street":10,"service":15,"road":20,"track":12,
}
MPH = re.compile(r"^\s*(\d+(?:\.\d+)?)\s*mph\s*$", re.I)
NUMBER = re.compile(r"^\s*(\d+(?:\.\d+)?)\s*(?:km/?h)?\s*$", re.I)

def clean(value: Any) -> str | None:
    if value is None: return None
    value = " ".join(str(value).strip().split())
    return value or None

def speed_kph(raw: Any, highway: str) -> float:
    if raw is not None:
        values=[]
        for item in str(raw).split(";"):
            item=item.strip()
            mph=MPH.match(item); num=NUMBER.match(item)
            if mph: values.append(float(mph.group(1))*1.609344)
            elif num: values.append(float(num.group(1)))
        if values: return max(5.0,min(130.0,min(values)))
    return float(DEFAULT_SPEED[highway])

def allowed_vehicle(props: dict[str,Any], highway: str) -> bool:
    if highway not in ALLOWED: return False
    if props.get("service") in {"emergency_access","driving_learning"}: return False
    # More-specific vehicle access overrides generic access.
    access=clean(props.get("motorcar")) or clean(props.get("motor_vehicle")) or clean(props.get("vehicle")) or clean(props.get("access"))
    if access in {"no","private","restricted","customers","permit","agricultural","forestry"}: return False
    if clean(props.get("oneway")) in {"reversible","alternating"}: return False
    return True

def graph_node_id(lon: float,lat: float) -> int:
    key=f"{lon:.7f},{lat:.7f}".encode("ascii")
    value=int.from_bytes(hashlib.sha256(key).digest()[:8],"big") & ((1<<63)-1)
    return value or 1

def distance_m(a: list[float],b: list[float]) -> float:
    lon1,lat1=math.radians(a[0]),math.radians(a[1])
    lon2,lat2=math.radians(b[0]),math.radians(b[1])
    dlon, dlat=lon2-lon1,lat2-lat1
    h=math.sin(dlat/2)**2+math.cos(lat1)*math.cos(lat2)*math.sin(dlon/2)**2
    return 6371008.8*2*math.asin(min(1.0,math.sqrt(h)))

def inside(p: list[float]) -> bool:
    w,s,e,n=BBOX
    return len(p)>=2 and w<=p[0]<=e and s<=p[1]<=n

def main() -> None:
    parser=argparse.ArgumentParser()
    parser.add_argument("--input-geojson",required=True,type=Path)
    parser.add_argument("--output-dir",required=True,type=Path)
    parser.add_argument("--batch-size",type=int,default=500)
    args=parser.parse_args()
    if not 1<=args.batch_size<=500: raise SystemExit("batch-size must be between 1 and 500")
    source=json.loads(args.input_geojson.read_text(encoding="utf-8"))
    edges=[]
    stats={"candidate_features":len(source.get("features",[])),"accepted_ways":0,"excluded_ways":0,"outside_bbox_segments":0,"long_or_degenerate_segments":0}
    for feature in source.get("features",[]):
        props=feature.get("properties") or {}; geom=feature.get("geometry") or {}
        if props.get("@type")!="way" or geom.get("type")!="LineString": continue
        highway=clean(props.get("highway"))
        if not highway or not allowed_vehicle(props,highway):
            stats["excluded_ways"]+=1; continue
        try: way_id=int(props.get("@id"))
        except (TypeError,ValueError):
            stats["excluded_ways"]+=1; continue
        coords=geom.get("coordinates") or []
        if len(coords)<2:
            stats["excluded_ways"]+=1; continue
        speed=speed_kph(props.get("maxspeed"),highway)
        metres_per_second=speed*1000/3600
        oneway=clean(props.get("oneway"))
        forward_only=oneway in {"yes","1","true"} or (oneway is None and clean(props.get("junction"))=="roundabout")
        reverse_only=oneway in {"-1","reverse"}
        road_name=clean(props.get("name:ar")) or clean(props.get("name"))
        for index,(a,b) in enumerate(zip(coords,coords[1:])):
            if not inside(a) or not inside(b):
                stats["outside_bbox_segments"]+=1; continue
            metres=distance_m(a,b)
            if metres<1 or metres>1000:
                stats["long_or_degenerate_segments"]+=1; continue
            seconds=metres/metres_per_second
            cost=-1.0 if reverse_only else seconds
            reverse_cost=-1.0 if forward_only else seconds
            if reverse_only: reverse_cost=seconds
            edges.append({
                "type":"Feature",
                "properties":{
                    "osm_way_id":way_id,"segment_no":index,
                    "source":graph_node_id(a[0],a[1]),"target":graph_node_id(b[0],b[1]),
                    "cost":round(cost,3),"reverse_cost":round(reverse_cost,3),
                    "highway":highway,"road_name":road_name,"maxspeed_kph":round(speed,2),
                },
                "geometry":{"type":"LineString","coordinates":[[a[0],a[1]],[b[0],b[1]]]},
            })
        stats["accepted_ways"]+=1

    # Assert stable IDs do not collide for distinct quantized coordinates.
    seen={}
    for edge in edges:
        for point,key in ((edge["geometry"]["coordinates"][0],edge["properties"]["source"]),
                          (edge["geometry"]["coordinates"][1],edge["properties"]["target"])):
            coord=(round(point[0],7),round(point[1],7))
            old=seen.setdefault(key,coord)
            if old!=coord: raise SystemExit(f"graph node ID collision: {key}")
    stats["edge_count"]=len(edges)
    if len(edges)<10000: raise SystemExit(f"unexpectedly small graph: {len(edges)} segments")

    out=args.output_dir; batch_dir=out/"batches"; batch_dir.mkdir(parents=True,exist_ok=True)
    for old in batch_dir.glob("batch-*.json"): old.unlink()
    batch_count=0
    for start in range(0,len(edges),args.batch_size):
        batch=edges[start:start+args.batch_size]
        (batch_dir/f"batch-{batch_count:04d}.json").write_text(
            json.dumps({"p_edges":batch},separators=(",",":")),encoding="utf-8")
        batch_count+=1
    manifest={
        "source":"Geofabrik Syria OSM extract / Damascus road candidates",
        "attribution":"© OpenStreetMap contributors","license":"ODbL",
        "bbox":list(BBOX),
        "edge_cost_unit":"seconds at OSM maxspeed or conservative road-class fallback; no live traffic",
        "turn_restrictions_imported":False,
        "graph_direction":"OSM way direction and oneway tags preserved as directed costs",
        "statistics":stats,"batch_size":args.batch_size,"batch_count":batch_count,
    }
    (out/"manifest.json").write_text(json.dumps(manifest,ensure_ascii=False,indent=2),encoding="utf-8")
    print(json.dumps(manifest,ensure_ascii=False))
if __name__=="__main__": main()
