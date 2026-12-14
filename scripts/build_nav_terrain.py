#!/usr/bin/env python3
"""
Build QuestPad's compact 8-yard 3D Navmesh Terrain Data (NavTerrainEK.lua,
NavTerrainKal.lua) and repair disconnected/cliff-jumping links in NavRoadData.lua.

Data Source (GPL-3.0-or-later):
  - cjber/shortest-path-forever (Nav/Nav0, Nav/Nav1, Nav/Nav2991)
  - TrinityCore Recast/Detour navmesh baked from WoW: Forever 1.60.1
"""

import base64
import glob
import heapq
import math
import os
import re
import sys
import zlib
from collections import defaultdict

REPO = "/home/greg/projects/wow-addons/QuestPad"
SPF = "/home/greg/.gemini/antigravity-cli/brain/8982d567-61b6-4c9e-b503-d03a5c7242ad/scratch/spf"

ALPHA = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
B64 = {ord(c): i for i, c in enumerate(ALPHA)}
TILE = 1600.0 / 3.0
# Direction bit order matches PathGrid.lua: +x, -x, +y, -y, +x+y, +x-y, -x+y, -x-y
DIRS = [
    (1, 0, 1.0),
    (-1, 0, 1.0),
    (0, 1, 1.0),
    (0, -1, 1.0),
    (1, 1, 1.41421356),
    (1, -1, 1.41421356),
    (-1, 1, 1.41421356),
    (-1, -1, 1.41421356),
]


def b64_num(s, i, w):
    if w == 1:
        return B64[s[i]]
    v = B64[s[i]] * 64 + B64[s[i + 1]]
    return v if w == 2 else v * 64 + B64[s[i + 2]]


def decode_tile_with_floors(grid_s, floor_s, C=67):
    """Decode one 67x67 ADT tile (vals + directed 8-bit moves) and merge
    tunnel-under-rock (base val==0) and dry-bridge-over-water (base val==2, floor val==1)."""
    count = B64[grid_s[0]]
    palette = [b64_num(grid_s, 1 + e * 2, 2) for e in range(count)]
    i = 1 + count * 2
    n = len(grid_s)
    vals = bytearray()
    moves = bytearray()
    vc, mc = 0, 0
    while i < n:
        sym = B64[grid_s[i]]
        i += 1
        if sym >= 48:
            rep = sym - 47
            vals.extend(bytes([vc]) * rep)
            moves.extend(bytes([mc]) * rep)
        else:
            if sym == 47:
                code = b64_num(grid_s, i, 2)
                i += 2
            else:
                code = palette[sym]
            vc, mc = code >> 8, code & 255
            vals.append(vc)
            moves.append(mc)

    assert len(vals) == C * C, f"Unexpected grid length {len(vals)}"

    if floor_s:
        fcount = b64_num(floor_s, 0, 3)
        pos = 3
        lc = 0
        promoted = set()
        floor_recs = []
        for _ in range(fcount):
            sym = B64[floor_s[pos]]
            pos += 1
            if sym < 63:
                lc += sym
            else:
                lc += 63 + b64_num(floor_s, pos, 3)
                pos += 3
            fval = B64[floor_s[pos]]
            fmask = b64_num(floor_s, pos + 3, 2) & 255
            pos += 5
            if lc < C * C:
                floor_recs.append((lc, fval, fmask))

        for lc2, fval, fmask in floor_recs:
            if fval == 0:
                continue
            if vals[lc2] == 0 or (vals[lc2] == 2 and fval == 1):
                vals[lc2] = fval
                moves[lc2] |= fmask
                promoted.add(lc2)

        bcount = b64_num(floor_s, pos, 3)
        pos += 3
        blc = 0
        for _ in range(bcount):
            sym = B64[floor_s[pos]]
            pos += 1
            if sym < 63:
                blc += sym
            else:
                blc += 63 + b64_num(floor_s, pos, 3)
                pos += 3
            bmask = b64_num(floor_s, pos, 2) & 255
            pos += 2
            if blc < C * C and vals[blc] > 0:
                bx, by = blc // C, blc % C
                for d in range(8):
                    if bmask & (1 << d):
                        tx, ty = bx + DIRS[d][0], by + DIRS[d][1]
                        if tx < 0 or ty < 0 or tx >= C or ty >= C or (tx * C + ty) in promoted:
                            moves[blc] |= (1 << d)

        for lc2, fval, fmask in floor_recs:
            if lc2 not in promoted and vals[lc2] > 0 and fval > 0:
                bx, by = lc2 // C, lc2 % C
                for d in range(8):
                    if fmask & (1 << d):
                        tx, ty = bx + DIRS[d][0], by + DIRS[d][1]
                        if tx < 0 or ty < 0 or tx >= C or ty >= C or (tx * C + ty) in promoted:
                            moves[lc2] |= (1 << d)

    # Zero out moves on blocked cells for maximum compressibility & safety
    for idx in range(C * C):
        if vals[idx] == 0:
            moves[idx] = 0

    return vals, moves


def pack_tile_payload(vals, moves, C=67):
    """Pack a 67x67 tile as:
      - bytes 0..4488   (4489 bytes): directed 8-bit moves mask (0 = blocked/unwalkable)
      - bytes 4489..5050 (562 bytes): 1-bit-per-cell water bitset (LSB-first)
    Compressed with zlib level 9 and base64-encoded for native WoW C_EncodingUtil."""
    n = C * C
    wlen = (n + 7) // 8
    wbits = bytearray(wlen)
    for idx in range(n):
        if vals[idx] == 2 and moves[idx] != 0:
            wbits[idx >> 3] |= (1 << (idx & 7))
    raw = bytes(moves) + bytes(wbits)
    comp = zlib.compress(raw, 9)
    return base64.b64encode(comp).decode("ascii")


class NavMap:
    def __init__(self, mid):
        self.mid = mid
        with open(os.path.join(SPF, f"Nav/Nav{mid}.lua")) as f:
            msrc = f.read()
        for k in ("cx0", "cy0", "nx", "ny", "cells"):
            setattr(self, k, int(re.search(rf"\b{k}\s*=\s*(-?\d+)", msrc).group(1)))
        self.x0 = self.cx0 * TILE
        self.y0 = self.cy0 * TILE
        self.cs = TILE / self.cells
        self.pgrid = {}
        self.pfloor = {}
        for fn in sorted(glob.glob(os.path.join(SPF, f"Nav/Nav{mid}_*.lua"))):
            with open(fn) as f:
                src = f.read()
            for m in re.finditer(r"packed\.(grid|floor)\[(\d+)\]\s*=\s*\{([^}]+)\}", src):
                target = self.pgrid if m.group(1) == "grid" else self.pfloor
                target[int(m.group(2))] = re.findall(r'"([^"]+)"', m.group(3))
        self.cache = {}

    def decode_all_packed(self):
        out = {}
        for k in sorted(self.pgrid.keys()):
            gs = b"".join(zlib.decompress(base64.b64decode(b)) for b in self.pgrid[k])
            fs = (
                b"".join(zlib.decompress(base64.b64decode(b)) for b in self.pfloor[k])
                if k in self.pfloor
                else None
            )
            vals, moves = decode_tile_with_floors(gs, fs, self.cells)
            self.cache[k] = (vals, moves)
            out[k] = pack_tile_payload(vals, moves, self.cells)
        return out

    def get_g(self, gx, gy):
        C = self.cells
        cx, cy = gx // C, gy // C
        if cx < 0 or cy < 0 or cx >= self.nx or cy >= self.ny:
            return 0, 0
        k = cx * self.ny + cy + 1
        if k not in self.cache:
            if k not in self.pgrid:
                self.cache[k] = None
            else:
                gs = b"".join(zlib.decompress(base64.b64decode(b)) for b in self.pgrid[k])
                fs = (
                    b"".join(zlib.decompress(base64.b64decode(b)) for b in self.pfloor[k])
                    if k in self.pfloor
                    else None
                )
                self.cache[k] = decode_tile_with_floors(gs, fs, C)
        tile = self.cache[k]
        if not tile:
            return 0, 0
        idx = (gx % C) * C + (gy % C)
        return tile[0][idx], tile[1][idx]

    def snap(self, gx, gy):
        v, m = self.get_g(gx, gy)
        if v > 0 and m > 0:
            return gx, gy
        for r in range(1, 5):
            for dx in range(-r, r + 1):
                for dy in range(-r, r + 1):
                    v2, m2 = self.get_g(gx + dx, gy + dy)
                    if v2 > 0 and m2 > 0:
                        return gx + dx, gy + dy
        return gx, gy

    def find_path(self, sx, sy, tx, ty, max_exp=120000):
        sgx, sgy = self.snap(int((sx - self.x0) // self.cs), int((sy - self.y0) // self.cs))
        tgx, tgy = self.snap(int((tx - self.x0) // self.cs), int((ty - self.y0) // self.cs))
        g = {(sgx, sgy): 0.0}
        par = {}
        h = [(math.hypot(tgx - sgx, tgy - sgy), sgx, sgy)]
        closed = set()
        while h and len(closed) < max_exp:
            _, ux, uy = heapq.heappop(h)
            if abs(ux - tgx) <= 1 and abs(uy - tgy) <= 1:
                path = []
                cur = (ux, uy)
                while cur in par:
                    path.append(cur)
                    cur = par[cur]
                path.append((sgx, sgy))
                path.reverse()
                pts = [
                    (round(self.x0 + (gx + 0.5) * self.cs), round(self.y0 + (gy + 0.5) * self.cs))
                    for gx, gy in path
                ]
                return pts, g[(ux, uy)] * self.cs
            if (ux, uy) in closed:
                continue
            closed.add((ux, uy))
            uv, um = self.get_g(ux, uy)
            if uv == 0 or um == 0:
                continue
            gu = g[(ux, uy)]
            for bit, (dx, dy, sc) in enumerate(DIRS):
                if um & (1 << bit):
                    vx, vy = ux + dx, uy + dy
                    if (vx, vy) in closed:
                        continue
                    vv, _ = self.get_g(vx, vy)
                    if vv == 0:
                        continue
                    ng = gu + sc * (3.0 if vv == 2 else 1.0)
                    if (vx, vy) not in g or ng < g[(vx, vy)]:
                        g[(vx, vy)] = ng
                        par[(vx, vy)] = (ux, uy)
                        heapq.heappush(h, (ng + math.hypot(tgx - vx, tgy - vy), vx, vy))
        return None, 0.0


def simplify_polyline(pts, step_yd=32.0):
    """Subsample a dense 8-yd navmesh path to clean ~32-yd road vertices (preserving bends)."""
    if not pts or len(pts) <= 2:
        return pts or []
    out = [pts[0]]
    last_dir = None
    for i in range(1, len(pts) - 1):
        px, py = out[-1]
        cx, cy = pts[i]
        nx, ny = pts[i + 1]
        d = math.hypot(cx - px, cy - py)
        vx1, vy1 = cx - px, cy - py
        vx2, vy2 = nx - cx, ny - cy
        l1 = math.hypot(vx1, vy1)
        l2 = math.hypot(vx2, vy2)
        bent = False
        if l1 > 1 and l2 > 1:
            dot = (vx1 * vx2 + vy1 * vy2) / (l1 * l2)
            if dot < 0.90 and d >= 16.0:
                bent = True
        if d >= step_yd or bent:
            out.append((cx, cy))
    if math.hypot(pts[-1][0] - out[-1][0], pts[-1][1] - out[-1][1]) >= 8.0:
        out.append(pts[-1])
    else:
        out[-1] = pts[-1]
    return out


def write_terrain_lua(out_path, title, maps_info):
    lines = [
        "--------------------------------------------------------------------------------",
        f"-- {title}",
        "-- Full 67x67 (~8 yd) 3D Recast/Detour directed walkability & cliff masks",
        "-- Derived from cjber/shortest-path-forever (GPL-3.0-or-later) & TrinityCore",
        "-- (GPL-2.0) baked from WoW: Forever 1.60.1. Generated by scripts/build_nav_terrain.py.",
        "-- Format per ADT tile: Base64(Zlib(moves[4489 bytes] .. waterBitset[562 bytes]))",
        "-- Licensed under GNU General Public License v3.0 or later (see LICENSE).",
        "--------------------------------------------------------------------------------",
        "local _, ns = ...",
        "",
        "ns.NavTerrainData = ns.NavTerrainData or {}",
        "",
    ]
    for nm, packed in maps_info:
        lines.append(f"ns.NavTerrainData[{nm.mid}] = {{")
        lines.append(f"\tcx0 = {nm.cx0}, cy0 = {nm.cy0}, nx = {nm.nx}, ny = {nm.ny}, cells = {nm.cells},")
        lines.append("\ttiles = {")
        for k in sorted(packed.keys()):
            lines.append(f'\t\t[{k}] = "{packed[k]}",')
        lines.append("\t},")
        lines.append("}")
        lines.append("")
    with open(out_path, "w") as f:
        f.write("\n".join(lines))
    sz = os.path.getsize(out_path)
    print(f"Wrote {out_path} ({sz / 1024:.1f} KB)")


def repair_road_data(ek_nav, kal_nav):
    road_path = os.path.join(REPO, "NavRoadData.lua")
    with open(road_path) as f:
        rsrc = f.read()

    def parse_cont(cid):
        pat = rf"\[{cid}\]\s*=\s*\{{(.*?)(?:\n\t\}},\n|\n\t\}}\n)"
        block = re.search(pat, rsrc, re.S).group(1)
        nodes = [
            (int(x), int(y))
            for x, y in re.findall(
                r"(-?\d+)\s+(-?\d+)",
                re.search(r"nodes\s*=\s*\{(.*?)\},", block, re.S).group(1),
            )
        ]
        edges = [
            [int(a) - 1, int(b) - 1, int(d), int(k)]
            for a, b, d, k in re.findall(
                r"(\d+)\s+(\d+)\s+(\d+)\s+(\d+)",
                re.search(r"edges\s*=\s*\{(.*?)\},", block, re.S).group(1),
            )
        ]
        return nodes, edges

    # Confirmed sheer-cliff CONN jumps to delete (not tunnels/bridges/piers)
    DELETE_CONN = {
        0: {
            frozenset([(-6197, -597), (-5942, -442)]),   # Dun Morogh <-> Searing Gorge sheer wall
            frozenset([(-9150, -2949), (-8983, -3029)]), # Redridge sheer cliff
            frozenset([(-5181, 617), (-5163, 932)]),     # Dun Morogh / Gnomeregan sheer cliff
            frozenset([(-11513, 711), (-11189, 829)]),   # Duskwood <-> Westfall sheer ridge
        },
        1: {
            frozenset([(336, 1069), (139, 1326)]),       # Desolace Nijel's Point sheer cliff
        },
    }

    # Major disconnected zone bridges to trace via real 3D navmesh (or verified tunnel/elevator)
    BRIDGES = {
        0: [
            # Western Hinterlands <-> Eastern Hinterlands
            ("nav", (273, -2165), (105, -2726)),
            # Eastern Hinterlands <-> Revantusk Village
            ("nav", (-620, -4069), (-635, -4720)),
            # WPL <-> Hearthglen
            ("nav", (2892, -811), (2930, -1357)),
            # Hinterlands <-> North Hinterlands
            ("nav", (192, -2803), (1006, -2512)),
            # Badlands road <-> Kargath <-> Searing Gorge (Thorium Pt) <-> Blackrock/Burning Steppes
            ("nav", (-6060, -2955), (-6634, -2180)),
            ("nav", (-6634, -2180), (-6553, -1168)),
            ("nav", (-6553, -1168), (-7178, -929)),
        ],
        1: [
            # Barrens Great Lift (top <-> canyon floor elevator)
            ("direct", (-4509, -1854), (-4680, -1840)),
            # Thousand Needles spine: Thalanaar <-> Great Lift base <-> Shimmering Flats <-> Gadgetzan
            ("nav", (-4492, -776), (-4680, -1840)),
            ("nav", (-4680, -1840), (-6050, -3800)),
            ("nav", (-6050, -3800), (-7151, -3413)),
            # Freewind Post elevator <-> Thousand Needles canyon floor right below it
            ("direct", (-5408, -2414), (-5330, -2460)),
            ("nav", (-5330, -2460), (-5310, -2560)),
            # Un'Goro Crater <-> Marshal's Refuge <-> Silithus (Cenarion Hold)
            ("nav", (-6455, -2725), (-6114, -1143)),
            ("nav", (-6114, -1143), (-6762, 772)),
            # Barrens <-> Sun Rock Retreat <-> Stonetalon Peak & Desolace
            ("nav", (340, -1800), (967, 1040)),
            ("nav", (967, 1040), (2681, 1462)),
            ("nav", (-30, 1516), (967, 1040)),
            # Timbermaw Hold 3-way cave tunnel (Felwood <-> Moonglade <-> Winterspring)
            ("tunnel", [(6883, -2307), (7030, -2335), (7150, -2340), (7270, -2280), (7374, -2202)]),
            ("tunnel", [(7150, -2340), (7040, -2430), (6930, -2475), (6843, -2493)]),
        ],
    }

    repaired = {}
    for cid, nm in [(0, ek_nav), (1, kal_nav)]:
        nodes, edges = parse_cont(cid)
        kept_edges = []
        removed = 0
        rerouted = 0

        def find_closest_node(x, y, max_r=120.0):
            best_i, best_d = -1, max_r
            for idx, (nx, ny) in enumerate(nodes):
                d = math.hypot(nx - x, ny - y)
                if d < best_d:
                    best_d = d
                    best_i = idx
            return best_i, best_d

        def add_chain(pts, edge_kind=1):
            if not pts or len(pts) < 2:
                return
            prev_idx = -1
            for pi, (x, y) in enumerate(pts):
                # Snap endpoints to existing road nodes within 80 yd, interior points within 24 yd
                snap_r = 95.0 if (pi == 0 or pi == len(pts) - 1) else 22.0
                idx, d = find_closest_node(x, y, snap_r)
                if idx < 0:
                    idx = len(nodes)
                    nodes.append((int(round(x)), int(round(y))))
                if prev_idx >= 0 and prev_idx != idx:
                    dist = max(1, int(round(math.hypot(nodes[idx][0] - nodes[prev_idx][0], nodes[idx][1] - nodes[prev_idx][1]))))
                    kept_edges.append([prev_idx, idx, dist, edge_kind])
                prev_idx = idx

        # 1) Filter / reroute existing edges
        for a, b, d, k in edges:
            if k == 2:
                pair = frozenset([nodes[a], nodes[b]])
                if pair in DELETE_CONN[cid]:
                    removed += 1
                    continue
                # If a CONN edge >= 160 yd has a clean two-way walkable path that detours > 1.55x around a hill/ridge,
                # replace the straight jump with the actual walkable curve!
                if d >= 160:
                    ax, ay = nodes[a]
                    bx, by = nodes[b]
                    p_fwd, d_fwd = nm.find_path(ax, ay, bx, by, max_exp=3500)
                    p_rev, d_rev = nm.find_path(bx, by, ax, ay, max_exp=3500)
                    if p_fwd and p_rev and d_fwd > d * 1.55 and d_rev > d * 1.55 and d_fwd < 950:
                        simp = simplify_polyline(p_fwd, 30.0)
                        simp[0] = (ax, ay)
                        simp[-1] = (bx, by)
                        add_chain(simp, edge_kind=1)
                        rerouted += 1
                        continue
            kept_edges.append([a, b, d, k])

        # 2) Add navmesh-traced inter-zone bridges
        added_bridges = 0
        for bspec in BRIDGES[cid]:
            btype = bspec[0]
            if btype == "nav":
                _, p1, p2 = bspec
                pts, dist = nm.find_path(p1[0], p1[1], p2[0], p2[1], max_exp=120000)
                if pts:
                    simp = simplify_polyline(pts, 36.0)
                    add_chain(simp, edge_kind=1)
                    added_bridges += 1
                    print(f"  [cont {cid}] Bridged {p1} -> {p2}: {dist:.0f}yd ({len(simp)} nodes)")
                else:
                    print(f"  [cont {cid}] WARNING: Failed to trace bridge {p1} -> {p2}")
            elif btype == "direct":
                _, p1, p2 = bspec
                add_chain([p1, p2], edge_kind=2)
                added_bridges += 1
            elif btype == "tunnel":
                _, pts = bspec
                add_chain(pts, edge_kind=1)
                added_bridges += 1

        # Deduplicate edges
        seen = set()
        dedup_edges = []
        for a, b, d, k in kept_edges:
            if a == b:
                continue
            key = (min(a, b), max(a, b))
            if key in seen:
                continue
            seen.add(key)
            dedup_edges.append((a, b, d, k))

        # Check resulting components
        adj = defaultdict(list)
        for a, b, d, k in dedup_edges:
            adj[a].append(b)
            adj[b].append(a)
        vis = set()
        comps = []
        for i in range(len(nodes)):
            if i not in vis:
                q = [i]
                vis.add(i)
                for u in q:
                    for v in adj[u]:
                        if v not in vis:
                            vis.add(v)
                            q.append(v)
                comps.append(len(q))
        comps.sort(reverse=True)
        print(
            f"[cont {cid}] Repaired: nodes={len(nodes)}, edges={len(dedup_edges)} "
            f"(removed={removed}, rerouted={rerouted}, bridges={added_bridges}) | top comps={comps[:8]}"
        )
        repaired[cid] = (nodes, dedup_edges)

    # Write clean NavRoadData.lua
    out = [
        "--------------------------------------------------------------------------------",
        "-- QuestPad Azeroth Road Graph (Eastern Kingdoms & Kalimdor)",
        "-- Derived from cjber/shortest-path-forever (GPL-3.0-or-later):",
        "--   - Data/RoadCells.lua (ADT road texture coverage, Blizzard client 1.60.1)",
        "--   - tools/RoadTrails.lua (Polestar 3D capital city trails by Fitz, GPL-3.0-or-later)",
        "--   - Nav/Nav0 & Nav/Nav1 (TrinityCore 3D navmesh, cliff-edge cleanup & zone-pass bridges)",
        "-- Capital cities (Stormwind, Ironforge, Undercity, Orgrimmar, Thunder Bluff,",
        "-- Darnassus) use 3D height-validated street graphs so GPS never cuts through walls!",
        "-- Original copyright (c) Cillian Berragan (cjber) & Fitz (fitzforge/polestar).",
        "-- Licensed under GNU General Public License v3.0 or later (see LICENSE).",
        "--------------------------------------------------------------------------------",
        "local _, ns = ...",
        "",
        "ns.NavRoadData = {",
    ]
    for cid in (0, 1):
        nodes, edges = repaired[cid]
        out.append(f"\t[{cid}] = {{")
        out.append("\t\tnodes = {")
        chunk = []
        for i, (x, y) in enumerate(nodes):
            chunk.append(f"{x} {y} ")
            if len(chunk) >= 240:
                out.append('\t\t\t"' + "".join(chunk) + '",')
                chunk = []
        if chunk:
            out.append('\t\t\t"' + "".join(chunk) + '",')
        out.append("\t\t},")
        out.append("\t\tedges = {")
        chunk = []
        for a, b, d, k in edges:
            chunk.append(f"{a + 1} {b + 1} {d} {k} ")
            if len(chunk) >= 200:
                out.append('\t\t\t"' + "".join(chunk) + '",')
                chunk = []
        if chunk:
            out.append('\t\t\t"' + "".join(chunk) + '",')
        out.append("\t\t},")
        out.append("\t},")
    out.append("}")
    out.append("")
    with open(road_path, "w") as f:
        f.write("\n".join(out))
    print(f"Wrote repaired {road_path} ({os.path.getsize(road_path) / 1024:.1f} KB)")


def main():
    print("Loading & packing Eastern Kingdoms (0)...")
    ek = NavMap(0)
    ek_packed = ek.decode_all_packed()
    write_terrain_lua(
        os.path.join(REPO, "NavTerrainEK.lua"),
        "QuestPad 3D Navmesh Terrain Grid — Eastern Kingdoms (Map 0)",
        [(ek, ek_packed)],
    )

    print("Loading & packing Kalimdor (1) & Zephras Isle (2991)...")
    kal = NavMap(1)
    kal_packed = kal.decode_all_packed()
    zeph = NavMap(2991)
    zeph_packed = zeph.decode_all_packed()
    write_terrain_lua(
        os.path.join(REPO, "NavTerrainKal.lua"),
        "QuestPad 3D Navmesh Terrain Grid — Kalimdor (Map 1) & Zephras Isle (Map 2991)",
        [(kal, kal_packed), (zeph, zeph_packed)],
    )

    print("Repairing NavRoadData.lua using real 3D navmesh...")
    repair_road_data(ek, kal)
    print("Done!")


if __name__ == "__main__":
    main()
