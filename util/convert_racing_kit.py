"""Converts Kenney's Racing Kit into the mk_racing_kit mod.

usage: python util/convert_racing_kit.py <extracted kit> mods/mk_racing_kit

Writes the models, the textures and pieces.lua. Needs Pillow.

- Plain colors are merged into one palette texture, so most pieces are drawn in one go.
- Models are moved so that the anchor (the node that shows the model) is at the origin.
- Collisions are worked out from the geometry. A node only collides close to itself, so
  every piece comes with a list of cells to fill with invisible nodes.

Coordinates in here are those in the game: x to the right, y up, z forward, 1 unit is 1
node. The OBJ files have x the other way round, and Luanti flips it when loading them.
"""
import math
import os
import re
import shutil
import sys

from PIL import Image

LIFT = 0.025  # keeps the models from flickering with the ground they lie on
SOLID = "gggg"
TEXTURED = {"checkers": "mk_racing_checkers.png", "net": "mk_racing_net.png",
            "tankco": "mk_racing_tankco.png"}
PALETTE = "mk_racing_palette.png"
PALETTE_SIZE = 4  # colors per row
COLOR_SIZE = 8  # pixels

# Pieces centered on their pole or trunk
CENTERED = {"flag_checkers", "flag_checkers_small", "flag_green", "flag_red", "flag_tankco",
            "light_colored", "light_red", "light_red_double", "pylon", "tree_large", "tree_small"}
# Not in the way of cars
SOFT = {"flag_checkers", "flag_checkers_small", "flag_green", "flag_red", "flag_tankco",
        "light_colored", "light_red", "light_red_double", "pylon", "billboard_lower"}
# Roads that go up and down. True: solid down to the ground
SLOPED = {"road_ramp": True, "road_ramp_wall": True, "road_ramp_long": True,
          "road_ramp_long_wall": True, "road_ramp_long_curved": True,
          "road_ramp_long_curved_wall": True, "road_bump": True, "road_straight_bridge": True,
          "road_straight_bridge_mid": False, "road_straight_bridge_start": False, "ramp": True}


def snake(name):
    return re.sub(r"(?<!^)([A-Z])", r"_\1", name).lower()


def load(path):
    """Returns a list of (material, [(position, uv, normal), ...])"""
    v, vt, vn, faces, material = [], [], [], [], None
    with open(path) as file:
        for line in file:
            p = line.split()
            if not p:
                continue
            if p[0] == "v":
                v.append((-float(p[1]), float(p[2]), float(p[3])))
            elif p[0] == "vt":
                vt.append((float(p[1]), float(p[2])))
            elif p[0] == "vn":
                vn.append((-float(p[1]), float(p[2]), float(p[3])))
            elif p[0] == "usemtl":
                material = p[1]
            elif p[0] == "f":
                corners = [[int(i) - 1 for i in c.split("/")] for c in p[1:]]
                faces.append((material, [(v[a], vt[b], vn[c]) for a, b, c in corners]))
    return faces


def load_colors(directory):
    colors = {}
    for name in sorted(os.listdir(directory)):
        if name.endswith(".mtl"):
            material = None
            with open(os.path.join(directory, name)) as file:
                for line in file:
                    p = line.split()
                    if p and p[0] == "newmtl":
                        material = p[1]
                    elif p and p[0] == "Kd" and material not in TEXTURED:
                        colors[material] = tuple(round(float(c) * 255) for c in p[1:4])
    return colors


def height_at(faces, x, z):
    """Height and material of the highest surface at a point, or None"""
    best = None
    for material, corners in faces:
        (x1, y1, z1), (x2, y2, z2), (x3, y3, z3) = (c[0] for c in corners)
        d = (z2 - z3) * (x1 - x3) + (x3 - x2) * (z1 - z3)
        if abs(d) < 1e-9:
            continue
        a = ((z2 - z3) * (x - x3) + (x3 - x2) * (z - z3)) / d
        b = ((z3 - z1) * (x - x3) + (x1 - x3) * (z - z3)) / d
        if a >= -1e-6 and b >= -1e-6 and a + b <= 1 + 1e-6:
            y = a * y1 + b * y2 + (1 - a - b) * y3
            if best is None or y > best[0]:
                best = (y, material)
    return best


def bounds(faces):
    points = [c[0] for _, corners in faces for c in corners]
    return [(min(p[i] for p in points), max(p[i] for p in points)) for i in range(3)]


def cell_range(low, high):
    return range(math.floor(low + 0.05), math.ceil(high - 0.05))


def flat_cells(faces):
    """Roads on the ground: a low slab wherever there is asphalt or a curb"""
    (x0, x1), _, (z0, z1) = bounds(faces)
    cells = {}
    for x in cell_range(x0, x1):
        for z in cell_range(z0, z1):
            hit = height_at(faces, x + 0.5, z + 0.5)
            if hit and hit[1] != "grass":
                cells[x, 0, z] = "2222"
    return cells


def sloped_cells(faces, name):
    """Roads that change height only along z. Every cell has 4 steps of 1/16 node."""
    (x0, x1), _, (z0, z1) = bounds(faces)
    middle = (x0 + x1) / 2 + 0.013
    cells = {}
    xs = cell_range(x0, x1)
    for z in cell_range(z0, z1):
        heights = []
        for i in range(4):
            at = min(z + (i + 0.5) / 4, z1 - 0.01)
            heights.append(round((height_at(faces, middle, at)[0] + LIFT) * 16))
        top = (max(heights) - 1) // 16
        guarded = name.startswith("road") and name != "road_bump" and min(heights) > 10
        for x in xs:
            for y in range(0 if SLOPED[name] else top, top + 1):
                shape = "".join("0123456789abcdefg"[max(0, min(16, h - y * 16))]
                                for h in heights)
                if shape != "0000":
                    cells[x, y, z] = shape
            # an invisible wall, so cars do not fall off
            if guarded and x in (xs[0], xs[-1]):
                cells[x, top, z] = "guard"
                cells[x, top + 1, z] = "guard"
    return cells


def solid_cells(faces):
    """Everything else: full nodes wherever there is something upright, or a roof"""
    (x0, x1), _, (z0, z1) = bounds(faces)
    middle = ((x0 + x1) / 2, (z0 + z1) / 2)
    boxes = {}
    for _, corners in faces:
        p = [c[0] for c in corners]
        size = max(math.dist(p[0], p[1]), math.dist(p[1], p[2]), math.dist(p[0], p[2]))
        n = max(1, math.ceil(size / 0.2))
        for i in range(n + 1):
            for j in range(n + 1 - i):
                a, b = i / n, j / n
                q = [a * p[0][k] + b * p[1][k] + (1 - a - b) * p[2][k] for k in range(3)]
                # Sides on the edge of a cell belong to the inner one, as do roofs
                cell = (math.floor(q[0] - math.copysign(0.03, q[0] - middle[0])),
                        math.floor(q[1] - 0.02),
                        math.floor(q[2] - math.copysign(0.03, q[2] - middle[1])))
                box = boxes.setdefault(cell, [list(q), list(q)])
                for k in range(3):
                    box[0][k] = min(box[0][k], q[k])
                    box[1][k] = max(box[1][k], q[k])
    cells = {}
    for cell, (low, high) in boxes.items():
        dx, dy, dz = (high[k] - low[k] for k in range(3))
        upright = dy >= 0.3 and max(dx, dz) >= 0.15
        roof = cell[1] > 0 and dx >= 0.4 and dz >= 0.4
        if cell[1] >= 0 and (upright or roof):
            cells[cell] = SOLID
    return cells


def merge(cells):
    """Turns {(x, y, z): shape} into boxes (x1, y1, z1, x2, y2, z2, shape)"""
    left = dict(cells)
    boxes = []
    for start in sorted(cells, key=lambda c: (c[1], c[2], c[0])):
        if start not in left:
            continue
        shape = left[start]
        end = list(start)
        for axis in (0, 2, 1):
            while True:
                new = list(end)
                new[axis] += 1
                low = list(start)
                low[axis] = new[axis]
                layer = [(x, y, z) for x in range(low[0], new[0] + 1)
                         for y in range(low[1], new[1] + 1) for z in range(low[2], new[2] + 1)]
                if any(left.get(c) != shape for c in layer):
                    break
                end = new
        for x in range(start[0], end[0] + 1):
            for y in range(start[1], end[1] + 1):
                for z in range(start[2], end[2] + 1):
                    del left[x, y, z]
        boxes.append((*start, *end, shape))
    return boxes


def write_obj(path, name, faces, anchor, uvs):
    lists = {"v": {}, "vt": {}, "vn": {}}

    def index(kind, values):
        text = " ".join(("%.4f" % (v + 0.0)).rstrip("0").rstrip(".") for v in values)
        text = re.sub(r"(^| )-0(?= |$)", r"\g<1>0", text)
        return lists[kind].setdefault(text, len(lists[kind]) + 1)

    groups = {}
    for material, corners in faces:
        group = material if material in TEXTURED else "palette"
        out = []
        for position, uv, normal in corners:
            x, y, z = position
            out.append("%d/%d/%d" % (
                index("v", (-(x - anchor[0] - 0.5), y - anchor[1] - 0.5 + LIFT, z - anchor[2] - 0.5)),
                index("vt", uv if group != "palette" else uvs[material]),
                index("vn", (-normal[0], normal[1], normal[2]))))
        groups.setdefault(group, []).append("f " + " ".join(out))
    order = sorted(groups, key=lambda g: (g != "palette", g))
    with open(path, "w", newline="\n") as file:
        file.write("# Racing Kit by Kenney (www.kenney.nl), CC0\no %s\n" % name)
        for kind in ("v", "vt", "vn"):
            for text in lists[kind]:
                file.write("%s %s\n" % (kind, text))
        for group in order:
            file.write("g %s\nusemtl %s\n%s\n" % (group, group, "\n".join(groups[group])))
    return [TEXTURED.get(group, PALETTE) for group in order]


def main():
    kit, mod = sys.argv[1:]
    source = os.path.join(kit, "Models", "OBJ format")
    models, textures = os.path.join(mod, "models"), os.path.join(mod, "textures")
    os.makedirs(models, exist_ok=True)
    os.makedirs(textures, exist_ok=True)

    colors = load_colors(source)
    palette = Image.new("RGB", (PALETTE_SIZE * COLOR_SIZE,) * 2)
    uvs = {}
    for i, (material, color) in enumerate(sorted(colors.items())):
        x, y = i % PALETTE_SIZE, i // PALETTE_SIZE
        palette.paste(color, (x * COLOR_SIZE, y * COLOR_SIZE,
                              (x + 1) * COLOR_SIZE, (y + 1) * COLOR_SIZE))
        uvs[material] = ((x + 0.5) / PALETTE_SIZE, 1 - (y + 0.5) / PALETTE_SIZE)
    palette.save(os.path.join(textures, PALETTE), optimize=True)
    for material, texture in TEXTURED.items():
        shutil.copyfile(os.path.join(source, "Textures", material + ".png"),
                        os.path.join(textures, texture))

    lines = ["-- Made by util/convert_racing_kit.py, do not edit", "return {"]
    for file_name in sorted(os.listdir(source)):
        if not file_name.endswith(".obj"):
            continue
        original = file_name[:-4]
        name = snake(original)
        faces = load(os.path.join(source, file_name))

        shift = 0.5 if name in CENTERED else 0
        if name == "road_start":
            shift = -1.3  # its origin is at the post instead of the road
        faces = [(m, [((p[0] + shift, p[1], p[2] + (shift if name in CENTERED else 0)), t, n)
                      for p, t, n in corners]) for m, corners in faces]

        is_road = name.startswith("road")
        is_border = "border" in name
        if name in SLOPED:
            cells = sloped_cells(faces, name)
        elif name in SOFT or name == "grass":
            cells = {}
        elif name.startswith("tree"):
            cells = {(0, y, 0): SOLID for y in range(4)}
        elif is_road:
            cells = flat_cells(faces)
            if name == "road_start":
                gate = [f for f in faces if max(c[0][1] for c in f[1]) > 0.3]
                cells.update(solid_cells(gate))
        else:
            cells = solid_cells(faces)

        # Pieces can be in the same place, like a corner and its border, but only one of
        # their anchors can. So they have different heights.
        (x0, x1), _, (z0, z1) = bounds(faces)
        anchor = [0, 0, 0]
        if name in ("road_straight_bridge_mid", "road_straight_bridge_start"):
            anchor[1] = 5  # there can be another road below
        elif is_border:
            anchor[1] = 2 if name.endswith("inner") else 1
        elif name.startswith("overhead"):
            anchor[1] = 2
        elif name.startswith(("rail", "fence", "barrier")):
            anchor[1] = 3

        # The area that is taken, in squares of 5x5 nodes
        squares = set()
        if is_road and not is_border:
            for x in range(math.floor(x0 + 0.4) * 2, math.ceil(x1 - 0.4) * 2):
                for z in range(math.floor(z0) * 2, math.ceil(z1) * 2):
                    px, pz = x / 2 + 0.25, z / 2 + 0.25
                    if height_at(faces, px, pz):
                        squares.add((math.floor(px / 5), math.floor(pz / 5)))

        tiles = write_obj(os.path.join(models, "mk_racing_%s.obj" % name), name, faces, anchor, uvs)
        icon = Image.open(os.path.join(kit, "Isometric", original + "_NE.png")).convert("RGBA")
        icon = icon.crop(icon.getbbox())
        icon.thumbnail((64, 64), Image.LANCZOS)
        square = Image.new("RGBA", (64, 64))
        square.paste(icon, ((64 - icon.width) // 2, (64 - icon.height) // 2))
        square.quantize(32, method=Image.Quantize.FASTOCTREE).save(
            os.path.join(textures, "mk_racing_inv_%s.png" % name), optimize=True)

        lines.append("    %s = {" % name)
        lines.append("        tiles = {%s}," % ", ".join('"%s"' % t for t in tiles))
        lines.append("        anchor = {%d, %d, %d}," % tuple(anchor))
        lines.append("        size = {%d, %d}," % (round(x1 - max(0, x0)), round(z1 - max(0, z0))))
        if squares:
            lines.append("        squares = {")
            for x in sorted({s[0] for s in squares}):
                lines.append("            %s," % ", ".join(
                    "{%d, %d}" % s for s in sorted(squares) if s[0] == x))
            lines.append("        },")
        if cells:
            lines.append("        cells = {")
            for box in merge(cells):
                lines.append('            {%d, %d, %d, %d, %d, %d, "%s"},' % box)
            lines.append("        },")
        lines.append("    },")
    lines.append("}")
    with open(os.path.join(mod, "pieces.lua"), "w", newline="\n") as file:
        file.write("\n".join(lines) + "\n")


if __name__ == "__main__":
    main()
