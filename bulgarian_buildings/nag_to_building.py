#!/usr/bin/env python3
"""Convert the Sofia Municipality (NAG) type project for panel block section 26-1113
(series Bs-69-Sf, 9 storeys) from its layered 1:100 AutoCAD vector PDF into the
WiFi_Simulation building JSON (same schema as the Swiss Dwellings buildings).

Source: https://nag.sofia.bg  -> obshtinski_tipovi_proekti/SANIRANE_SO_P-1/26-1113 A_26-1113.pdf
  page 15 = 26-A2.02 "План първи етаж" (ground floor, +0.00)
  page 16 = 26-A2.03 "План типов етаж" (typical floor, used for floors 2..9)
Usage: nag_to_building.py A_26-1113.pdf out.json
"""
import sys, json, math, collections
import pymupdf, shapely
from shapely.geometry import LineString, Polygon, box, Point
from shapely.ops import polygonize, unary_union

PT = 25.4 / 72 / 1000 * 100          # metres per PDF point at 1:100 (calibrated against the axis grid below)
STOREY = 2.80                          # +0.00, +2.80 ... +22.40 (facade drawings 26-A4.0x)
SLAB = 0.15
WALL_H = STOREY - 2 * SLAB   # ceiling sits cleanly under next storey's floor slab (matches Swiss Dwellings)
DOOR_H = 2.0
SILL, WIN_TOP = 0.9, 2.3
FLOORS = 9
AXIS_X = [0, 3.6, 7.2, 10.8, 14.4, 19.5, 20.7]   # axes 1..7
AXIS_Y = [0, 1.2, 6.3, 11.4, 12.6]               # axes Д, Г, В, Б, А (north to south)
WALL_LAYERS = ("A-Wall", "STENI", "A-Tptn")
MAX_WALL_WIDTH = 0.45
LOGGIA_EAST_TOP = -1.55   # east loggias (3.20 m2 + 2.96 m2) run from here to axis Б, read off 26-A2.03   # faces thinner than this are walls, anything wider is floor space


def layer_tail(d):
    return (d.get("layer") or "").split("|")[-1]


def usable(d):
    L = d.get("layer") or ""
    return not L.startswith("Frames") and "_Area|" not in L


class Page:
    def __init__(self, doc, number):
        self.pg = doc[number - 1]
        self.dr = [d for d in self.pg.get_drawings() if usable(d)]
        xs, ys = collections.Counter(), collections.Counter()
        for d in self.dr:
            if (d.get("layer") or "").endswith("A_Axis_1113|A-Axis") or (d.get("layer") or "") == "A_Axis_1113|A-Axis":
                for it in d["items"]:
                    a, b = it[1], it[2]
                    if abs(a.x - b.x) < 0.05: xs[round(a.x, 1)] += abs(a.y - b.y)
                    if abs(a.y - b.y) < 0.05: ys[round(a.y, 1)] += abs(a.x - b.x)
        ax = sorted(k for k, v in xs.items() if v > 300)
        ay = sorted(k for k, v in ys.items() if v > 500)
        assert len(ax) == 7 and len(ay) == 5, (ax, ay)
        # verify the 1:100 scale against every axis spacing
        for got, want in ((ax, AXIS_X), (ay, AXIS_Y)):
            for g, w in zip(got, want):
                assert abs((g - got[0]) * PT - w) < 0.03, (got, want)
        self.x0 = ax[0] + (ax[-1] - ax[0]) / 2
        self.y0 = ay[0] + (ay[-1] - ay[0]) / 2
        self.axes = (ax, ay)

    def m(self, p):
        return ((p.x - self.x0) * PT, (p.y - self.y0) * PT)

    def items(self, pred):
        for d in self.dr:
            if pred(d):
                yield d

    def lines(self, pred):
        out = []
        for d in self.items(pred):
            out += self.item_lines(d)
        return out

    def item_lines(self, d):
        out = []
        for it in d["items"]:
            k = it[0]
            if k == "l":
                pts = [it[1], it[2]]
            elif k == "c":
                pts = [it[1], it[4]]
            elif k == "re":
                r = it[1]; pts = [r.tl, r.tr, r.br, r.bl, r.tl]
            elif k == "qu":
                q = it[1]; pts = [q.ul, q.ur, q.lr, q.ll, q.ul]
            else:
                continue
            pts = [self.m(p) for p in pts]
            if len(pts) >= 2 and LineString(pts).length > 1e-4:
                out.append(LineString(pts))
        return out


def wall_faces(page):
    lines = page.lines(lambda d: layer_tail(d) in WALL_LAYERS)
    noded = unary_union(lines)
    faces = list(polygonize(noded))
    walls, rooms = [], []
    for f in faces:
        if f.area < 1e-4:
            continue
        width = 2 * f.area / f.length
        (walls if width < MAX_WALL_WIDTH or f.area < 0.15 else rooms).append(f)
    return walls, rooms, lines


def clusters(geoms, gap):
    """Group geometries whose buffered shapes touch."""
    geoms = list(geoms)
    parent = list(range(len(geoms)))
    def find(i):
        while parent[i] != i:
            parent[i] = parent[parent[i]]; i = parent[i]
        return i
    tree = shapely.STRtree([g.buffer(gap) for g in geoms])
    for i, g in enumerate(geoms):
        for j in tree.query(g.buffer(gap)):
            a, b = find(i), find(int(j))
            if a != b: parent[a] = b
    groups = collections.defaultdict(list)
    for i in range(len(geoms)):
        groups[find(i)].append(i)
    return list(groups.values())


def axes_m(page):
    ax, ay = page.axes
    return [(x - page.x0) * PT for x in ax], [(y - page.y0) * PT for y in ay]


def footprint(page, notch_y=None):
    X, Y = axes_m(page)
    x1, x3, x4, x5, x7 = X[0], X[2], X[3], X[4], X[6]
    yD, yG, yB, yA = Y[0], Y[1], Y[3], Y[4]
    outline = Polygon([(x1, yD), (x5, yD), (x5, yG), (x7, yG), (x7, yB), (x5, yB), (x5, yA), (x1, yA)])
    if notch_y is not None:   # typical floors: the stair-core bay north of the landing window is open air
        outline = outline.difference(box(x3 + 0.13, yD - 1, x4 - 0.13, notch_y))
    return outline


def glazing(page):
    lines = page.lines(lambda d: layer_tail(d) in ("A-Glaz", "A-Glaz-Sill", "A-Sect-Glaz"))
    out = []
    for grp in clusters(lines, 0.06):
        segs = []
        for i in grp:
            (ax_, ay_), (bx_, by_) = lines[i].coords[0], lines[i].coords[-1]
            if (abs(ax_ - bx_) < 0.01 or abs(ay_ - by_) < 0.01) and lines[i].length > 0.15:
                segs.append(lines[i])
        if not segs:
            continue
        x0_, y0_, x1_, y1_ = unary_union(segs).bounds
        if max(x1_ - x0_, y1_ - y0_) < 0.4 or min(x1_ - x0_, y1_ - y0_) > 0.45:
            continue
        if x1_ - x0_ >= y1_ - y0_:
            yc = (y0_ + y1_) / 2; out.append(LineString([(x0_, yc), (x1_, yc)]))
        else:
            xc = (x0_ + x1_) / 2; out.append(LineString([(xc, y0_), (xc, y1_)]))
    return out


def doors(page):
    ds = [d for d in page.items(lambda d: layer_tail(d) == "A-Door" and not (d.get("layer") or "").startswith("A_Stairs"))]
    shapes = []
    for d in ds:
        r = d["rect"]
        shapes.append(box(r.x0, r.y0, r.x1, r.y1))
    result = []
    for grp in clusters(shapes, 0.8):
        leaf, arc = None, []
        for i in grp:
            for it in ds[i]["items"]:
                if it[0] == "qu":
                    q = it[1]
                    pts = [page.m(p) for p in (q.ul, q.ur, q.lr, q.ll)]
                    leaf = pts
                elif it[0] == "c":
                    arc += [page.m(p) for p in (it[1], it[4])]
                elif it[0] == "l":
                    arc += [page.m(p) for p in (it[1], it[2])]
        if leaf is None or not arc:
            continue
        e = [math.dist(leaf[0], leaf[1]), math.dist(leaf[1], leaf[2])]
        if e[0] >= e[1]:
            P = ((leaf[0][0] + leaf[3][0]) / 2, (leaf[0][1] + leaf[3][1]) / 2); Q = ((leaf[1][0] + leaf[2][0]) / 2, (leaf[1][1] + leaf[2][1]) / 2)
        else:
            P = ((leaf[0][0] + leaf[1][0]) / 2, (leaf[0][1] + leaf[1][1]) / 2); Q = ((leaf[3][0] + leaf[2][0]) / 2, (leaf[3][1] + leaf[2][1]) / 2)
        L = LineString([P, Q])
        E = max(arc, key=lambda a: L.distance(Point(a)))
        H = P if math.dist(E, P) < math.dist(E, Q) else Q
        w = math.dist(H, E)
        if 0.55 <= w <= 1.3:
            result.append(LineString([H, E]))
    return result


def stair_core(page):
    """Flights from the A-Strs layer: two 1.1 m lanes split by the handrail line."""
    lines = page.lines(lambda d: layer_tail(d) == "A-Strs")
    treads = [l for l in lines if abs(l.coords[0][1] - l.coords[-1][1]) < 1e-3 and l.length > 0.7]
    xs0 = min(min(l.coords[0][0], l.coords[-1][0]) for l in treads)
    xs1 = max(max(l.coords[0][0], l.coords[-1][0]) for l in treads)
    ys = sorted(l.coords[0][1] for l in treads)
    rail = [l for l in lines if abs(l.coords[0][0] - l.coords[-1][0]) < 1e-3 and l.length > 1.5]
    xm = sorted(rail, key=lambda l: -l.length)[0].coords[0][0] if rail else (xs0 + xs1) / 2
    return dict(x0=xs0, xm=xm, x1=xs1, yn=ys[0], ys=ys[-1])


def oriented_rect(line, half_width):
    (x0, y0), (x1, y1) = line.coords[0], line.coords[-1]
    L = math.dist((x0, y0), (x1, y1)); ux, uy = (x1 - x0) / L, (y1 - y0) / L
    vx, vy = -uy * half_width, ux * half_width
    return Polygon([(x0 + vx, y0 + vy), (x1 + vx, y1 + vy), (x1 - vx, y1 - vy), (x0 - vx, y0 - vy)])


def ring(p):
    return [[round(x, 4), round(y, 4)] for x, y in list(p.coords)[:-1]]


def entries(geom, elevation, height):
    out = []
    for g in shapely.get_parts(geom):
        if g.geom_type == "Polygon":
            g = shapely.make_valid(g.simplify(0.003))
            for p in shapely.get_parts(g):
                if p.geom_type == "Polygon" and p.area > 2e-3:
                    out.append([ring(p.exterior), round(elevation, 4), round(height, 4), [ring(h) for h in p.interiors]])
        elif g.geom_type in ("MultiPolygon", "GeometryCollection"):
            out += entries(g, elevation, height)
    return out


def plan_floor(page, ground):
    walls, rooms, _ = wall_faces(page)
    core = stair_core(page)
    X, Y = axes_m(page)
    glz = glazing(page)
    notch = None
    if not ground:
        # the landing window line north of the flights marks the typical-floor envelope at the stair core
        cand = [g for g in glz if X[2] < g.centroid.x < X[3] and g.centroid.y < core["yn"] and g.length > 2]
        notch = max(c.centroid.y for c in cand)
    fp = footprint(page, notch)
    env = fp.buffer(0.135, join_style="mitre").difference(fp.buffer(-0.135, join_style="mitre"))
    inner = [w for w in walls if w.intersects(fp.buffer(0.3))]
    solid = unary_union(inner + [env])
    # elevator shaft = enclosed face east of the flights inside the stair core
    # Elevator shaft: the walled box east of the flights (its inside is only drawn as machine linework)
    shaft = [f for f in rooms + walls if abs(f.bounds[0] - core["x1"]) < 0.12 and f.bounds[2] - f.bounds[0] > 1.0 and f.bounds[3] - f.bounds[1] > 1.5]
    elevator = box(*max(shaft, key=lambda f: f.envelope.area).bounds) if shaft else None
    # Glazed loggias ("остъклена лоджия", 26-A2.02/03): their outer edge on the envelope is a parapet + glazing
    t = 0.14
    loggias = [LineString([(X[0] + t, Y[0]), (X[1] - 0.07, Y[0])]), LineString([(X[3] + 0.07, Y[0]), (X[4] - t, Y[0])]),
               LineString([(X[0] + t, Y[4]), (X[1] - 0.07, Y[4])]), LineString([(X[3] + 0.07, Y[4]), (X[4] - t, Y[4])]),
               LineString([(X[6], LOGGIA_EAST_TOP), (X[6], Y[3] - t)])]
    dl = doors(page)
    entrance = None
    if ground:
        # Entrance (26-A2.02 / facade 26-A4.01 "входна врата"): door in the north stair-core wall, axis Д
        y = Y[0]
        entrance = LineString([(X[2] + 0.30, y), (X[2] + 2.25, y)])
        side = LineString([(X[2] + 2.25, y), (X[3] - 0.15, y)])
        glz = [g for g in glz if not (X[2] < g.centroid.x < X[3] and g.centroid.y < Y[0] + 0.6)] + [side]
        dl = dl + [entrance]
    glz = [g for g in glz if g.distance(fp) < 0.2 and not any(g.distance(d) < 0.05 for d in dl)
           and not any(g.distance(l) < 0.3 and abs(g.coords[0][0] - g.coords[-1][0]) - abs(l.coords[0][0] - l.coords[-1][0]) < 0.6 * g.length and ((abs(g.coords[0][1] - g.coords[-1][1]) < 0.01) == (abs(l.coords[0][1] - l.coords[-1][1]) < 0.01)) for l in loggias)] + loggias
    return dict(fp=fp, solid=solid, doors=dl, windows=glz, core=core, elevator=elevator, entrance=entrance, notch=notch)


def level_pieces(F, e, top, hole_below, hole_here, idx):
    solid = F["solid"]
    cuts_d = [oriented_rect(d, 0.4) for d in F["doors"]]
    cuts_w = [oriented_rect(w, 0.4) for w in F["windows"]]
    carved = solid.difference(unary_union(cuts_d + cuts_w)) if (cuts_d or cuts_w) else solid
    if F["elevator"] is not None:
        carved = carved.difference(F["elevator"])
    walls = entries(carved, e, WALL_H)
    for c in cuts_d:
        walls += entries(solid.intersection(c), e + DOOR_H, WALL_H - DOOR_H)
    for c in cuts_w:
        part = solid.intersection(c)
        walls += entries(part, e, SILL) + entries(part, e + WIN_TOP, WALL_H - WIN_TOP)
    door_p = [entries(oriented_rect(d, 0.03), e, DOOR_H)[0] for d in F["doors"]]
    win_p = [entries(oriented_rect(w, 0.03), e + SILL, WIN_TOP - SILL)[0] for w in F["windows"]]
    slab = F["fp"].buffer(0.135, join_style="mitre")
    floors = entries(slab.difference(hole_below) if hole_below is not None else slab, e - SLAB, SLAB)
    ceilings = entries(slab.difference(hole_here) if hole_here is not None else slab, e + WALL_H, SLAB)
    apt = {"apartment_id": "nag-26-1113-floor-%d" % (idx + 1), "walls": walls, "railings": [], "doors": door_p,
           "windows": win_p, "stairs_elevators": [], "stairs": [], "landings": [],
           "elevators": entries(F["elevator"], e, WALL_H) if F["elevator"] is not None else [],
           "floors": floors, "ceilings": ceilings}
    return apt


def flight(core, e):
    """One storey of the dog-leg stair as a single straight flight in the west lane (Swiss Dwellings convention:
    one stair piece per storey, z0 = this level, z1 = next level)."""
    x0, xm, yn, ys = core["x0"], core["xm"], core["yn"], core["ys"]
    outline = Polygon([(xm, yn), (x0, yn), (x0, ys), (xm, ys)])
    piece = {"low": [[round(xm, 4), round(ys, 4)], [round(x0, 4), round(ys, 4)]],
             "high": [[round(x0, 4), round(yn, 4)], [round(xm, 4), round(yn, 4)]],
             "z0": round(e, 4), "z1": round(e + STOREY, 4), "base": round(e, 4),
             "outline": ring(outline.exterior), "clip": False}
    return piece, outline


def convert(pdf, floors=FLOORS):
    doc = pymupdf.open(pdf)
    ground = plan_floor(Page(doc, 15), True)
    typical = plan_floor(Page(doc, 16), False)
    # both plans share the axis grid, so they line up after axis-based alignment
    core = typical["core"]
    apts = []
    for i in range(floors):
        e = i * STOREY
        F = ground if i == 0 else typical
        piece, outline = flight(core, e)
        here = outline if i < floors - 1 else None
        below = flight(core, e - STOREY)[1] if i > 0 else None
        apt = level_pieces(F, e, i == floors - 1, below, here, i)
        if i < floors - 1:
            apt["stairs"].append(piece)
            apt["stairs_elevators"] += entries(outline, e, WALL_H)
        apts.append(apt)
    return {"building_id": 261113, "source": "Sofia Municipality NAG type project, section 26-1113 (Bs-69-Sf), A_26-1113.pdf pages 15-16, 1:100",
            "apartments": apts}, ground, typical


if __name__ == "__main__":
    b, g, t = convert(sys.argv[1])
    with open(sys.argv[2], "w") as f:
        json.dump(b, f)
    n = collections.Counter()
    for a in b["apartments"]:
        for k, v in a.items():
            if isinstance(v, list): n[k] += len(v)
    print(dict(n))
