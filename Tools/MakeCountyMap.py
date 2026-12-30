#!/usr/bin/env python3
"""Build counties.bin, an optional WSMAP layer 4 for the radar's US county outlines.

python3 Tools/MakeCountyMap.py [--source counties.geojson] [--output counties.bin]

Uses the Census county polygons mirrored in Plotly's datasets repository, pinned to
its file's last-changing commit. These are reference boundaries for orientation,
not current administrative/legal boundaries. The committed binary works offline.
Shares the base map's extent, quantization and projection. Shared edges are encoded
once, then joined into polylines to keep both the file and rendering work small.
"""
import argparse
import json
import struct
import urllib.request
from pathlib import Path

from MakeRadarMap import WEST, SOUTH, STEP, clip_line, geometries, quantise

SOURCE = ('https://raw.githubusercontent.com/plotly/datasets/'
          '95672208c26b44a6e32363b17a35b8caa1b5d2ef/geojson-counties-fips.json')


def county_paths(collection):
    edges = set()
    for ring in geometries(collection, 'polygon'):
        for run in clip_line(ring):
            points = quantise(run)
            for a, b in zip(points, points[1:]):
                if a != b:
                    edges.add(tuple(sorted((a, b))))

    adjacency = {}
    for a, b in edges:
        adjacency.setdefault(a, set()).add(b)
        adjacency.setdefault(b, set()).add(a)

    def walk(a, b):
        path = [a]
        while True:
            edges.remove(tuple(sorted((a, b))))
            path.append(b)
            neighbours = adjacency[b]
            if len(neighbours) != 2:
                return path
            following = next(p for p in sorted(neighbours) if p != a)
            a, b = b, following
            if tuple(sorted((a, b))) not in edges:
                return path

    paths = []
    for a in sorted(adjacency):
        if len(adjacency[a]) != 2:
            for b in sorted(adjacency[a]):
                if tuple(sorted((a, b))) in edges:
                    paths.append(walk(a, b))
    while edges:
        paths.append(walk(*min(edges)))
    return paths


def encode(paths):
    data = bytearray(b'WSMAP\x01')
    data += struct.pack('<fffBBI', WEST, SOUTH, STEP, 1, 4, len(paths))
    for path in paths:
        data += struct.pack('<I', len(path))
        for x, y in path:
            data += struct.pack('<HH', x, y)
    return data


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--source', type=Path)
    parser.add_argument('--output', type=Path, default=Path(__file__).resolve().parent.parent /
                        'Packages/WeatherStarCore/Sources/WeatherStarResources/Assets/Maps/counties.bin')
    args = parser.parse_args()
    if args.source:
        collection = json.loads(args.source.read_text())
    else:
        with urllib.request.urlopen(SOURCE, timeout=120) as response:
            collection = json.load(response)
    paths = county_paths(collection)
    args.output.parent.mkdir(parents=True, exist_ok=True)
    data = encode(paths)
    args.output.write_bytes(data)
    print(f'{len(paths)} paths; wrote {len(data)} bytes to {args.output}')


if __name__ == '__main__':
    main()
