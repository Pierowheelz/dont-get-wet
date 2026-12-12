"""Specialist shopfronts and their window displays. Called by buildings.py."""
from math import cos, sin, pi
from kitlib import Builder
from retro import sphere


def pendants(b, xs):
    for x in xs:
        b.tube((x, 2.98, -1.1), (x, 2.32, -1.1), .012, "metal_dark")
        b.lathe([(.21, 2.24), (.19, 2.3), (.06, 2.39), (.04, 2.43)], x, -1.1, "trim_red")
        sphere(b, (x, 2.23, -1.1), .083, "lamp_bulb")


def umbrellas(b, x0, x1, rng):
    # Two tiers of opened samples, each with a brass crook and a timber pedestal.
    for i, colour in enumerate(("enamel_teal", "trim_red", "paint_yellow")):
        x, z = x0 + .72 + i * 1.16, -1.35
        y = 2.11 if i == 1 else 1.73
        b.lathe([(.43, 0), (.43, y - 1.02), (.46, y - .99), (.46, y - .94)], x, z, "wood_dark")
        b.tube((x, y - .8, z), (x, y + .08, z), .019, "brass")
        b.lathe([(.59, y - .22), (.46, y - .10), (.25, y - .024), (0, y)], x, z, colour, segs=10, smooth=False)
        b.lathe([(.6, y - .245), (.59, y - .216)], x, z, "trim_cream", segs=10)
        for k in range(8):
            p, q = k * pi / 8, (k + 1) * pi / 8
            b.tube((x + .103 * (cos(p)-1), y - .8 - .103*sin(p), z),
                   (x + .103 * (cos(q)-1), y - .8 - .103*sin(q), z), .021, "brass", segs=8)


def television(b, x0, x1, rng):
    # Rounded walnut cabinets, baked-in glass bezels and channel knobs.
    for i in range(4):
        x = x0 + .56 + i * .91
        b.box(x-.44, x+.44, 0, .66, -1.6, -.87, "wood_dark", .015)
        for k in range(2 if i != 2 else 1):
            y = .67 + k * .68
            b.box(x-.428, x+.428, y, y+.67, -1.55, -.88, "wood_boards", .045)
            b.box(x-.404, x+.31, y+.045, y+.62, -.91, -.842, "enamel_black", .03)
            b.box(x-.37, x+.275, y+.08, y+.585, -.86, -.78, "panel_glow", .035, segs=4)
            for h in (.43, .53):
                b.tube((x+.36, y+h, -.9), (x+.36, y+h, -.839), .04, "brass")
            for side in (-1, 1):
                b.tube((x, y+.67, -1.2), (x+side*.26, y+1, -1.2), .009, "chrome")


def bouquets(b, x0, x1, rng):
    for i in range(6):
        x, z = x0 + .32 + (i % 3) * .56, -.61 - (i // 3) * .71
        y = .55 if i < 3 else .96
        b.box(x-.27, x+.27, 0, y, z-.27, z+.27, "wood_dark", .012)
        b.lathe([(.13, y), (.2, y+.32), (.21, y+.35)], x, z, "enamel_cream")
        for k in range(11):
            a = k * 2.4
            p = (x+cos(a)*.24, y+rng.uniform(.5, .89), z+sin(a)*.23)
            b.tube((x, y+.29, z), p, .019, "trim_green", segs=5)
            sphere(b, p, rng.uniform(.063, .094), ("paint_yellow", "enamel_coral", "trim_white", "trim_red")[i % 4], 6)
    pendants(b, [1.12, 2.9])


def shelves(b, x0, x1, rng):
    for shelf in range(4):
        y = .56 + shelf * .41
        b.box(x0+.05, x1-.05, y-.05, y, -2.62, -2.13, "wood_dark", .01)
        x = x0 + .11
        while x < x1 - .4:
            mat = rng.choice(["trim_cream", "trim_green", "enamel_teal", "trim_red", "paint_yellow"])
            h, w = rng.uniform(.17, .35), rng.uniform(.1, .18)
            for i in range(rng.randint(2, 4)):
                if x+w > x1-.1:
                    break
                b.box(x, x+w, y, y+h, -2.42, -2.18, mat, .007)
                x += w+.014
            x += .08
    b.box(x0+.2, x1-1.42, 0, .93, -1.45, -.95, "wood_dark", .02)
    b.box(x0+.15, x1-1.37, .93, .99, -1.5, -.9, "trim_cream", .015)
    pendants(b, [x0+.7, x1-1.84])


def barber(bk, b):
    # Three stations against the old plaster. The last chair is tucked into the
    # shadows, with just one pendant still burning over the middle station.
    b.box(.34, 4.66, .02, 1.02, -2.69, -2.46, "wood_boards")
    b.box(.34, 4.66, 1.02, 1.09, -2.69, -2.26, "wood_dark", .014)
    for x in (1.1, 2.5, 3.9):
        bk.frame_ring(b, x-.49, x+.49, 1.13, 2.29, -2.68, -2.58, .065, "wood_dark")
        b.rect_z(x-.43, x+.43, 1.19, 2.23, -2.64, "aluminium")
        for i, mat in enumerate(("metal_green", "enamel_cream", "brass", "trim_green")):
            bx = x + (i - 1.5) * .12 + b.rng.uniform(-.012, .012)
            h = b.rng.uniform(.105, .24)
            b.lathe([(.044, 1.09), (.044, 1.09+h), (.021, 1.12+h), (.021, 1.16+h)],
                    bx, -2.39, mat, segs=8)
        b.tube((x, 2.95, -1.72), (x, 2.11, -1.72), .009, "metal_dark")
        b.lathe([(.19, 2.08), (.17, 2.14), (.049, 2.23), (.049, 2.27)], x, -1.72, "metal_green")
        sphere(b, (x, 2.07, -1.72), .067, "lamp_bulb" if x == 2.5 else "metal_dark")

    # One warped Venetian blind, missing a slat. Keep the other pane clear.
    for i in range(13):
        if i != 9:
            bk.box_rot(b, 1.08, 2.32-i*.069, -.29, 1.46, .043, .083,
                       -.004*i if i != 11 else -.091, "wood_boards")
    for x in (.53, 1.61):
        b.tube((x, 2.36, -.25), (x, 1.51 - .05*x, -.25), .008, "trim_cream")
    bk.poster(b, .65, .99, -.215, .43, .64, 2, -.065)
    bk.poster(b, 4.03, 1.51, -1.14, .36, .49, 5, .09)


def cinema(bk, b, w):
    # Velvet curtains, a central box office and gold-framed film posters.
    for i in range(48):
        x = .38 + i * .154
        b.tube((x, .03, -1.98), (x, 2.85, -1.98), .094, "trim_red", segs=10)
    for i, x in enumerate((.97, 2.21, 5.79, 7.03)):
        b.box(x-.53, x+.53, .53, 2.33, -.83, -.73, "brass", .025)
        b.box(x-.48, x+.48, .58, 2.28, -.74, -.705, "trim_cream")
        bk.poster(b, x, 1.43, -.69, .86, 1.57, [2, 4, 3, 5][i])
        b.box(x-.47, x+.47, 2.34, 2.39, -.82, -.60, "lamp_bulb")
    b.box(3.14, 4.86, 0, 1.04, -1.42, -.58, "trim_red", .06)
    for k in range(10):
        x = 3.24 + k*.17
        b.tube((x, .09, -.56), (x, 1.02, -.56), .017, "brass")
    for h in (1.03, 2.34):
        b.box(3.03, 4.97, h, h+.085, -1.5, -.48, "brass", .025)
    for x in (3.23, 4.77):
        b.tube((x, 1.05, -.64), (x, 2.37, -.64), .035, "brass")
    for y in (3.16, 3.84):
        for i in range(38):
            sphere(b, (.47 + i*.19, y, .118), .038, "lamp_bulb")
    b.marker("omni_lamp", (4, 2, -.31))


def build(bk):
    # Tags select the furnished shop independently of the frontage width.
    for tag, w, back, furn, trim in [
        ("cinema", 8, "interior_dark", None, "trim_red"),
        ("umbrella", 6, "interior_warm", umbrellas, "trim_green"),
        ("television", 6, "interior_cool", television, "trim_dark"),
        ("florist", 4, "interior_warm", bouquets, "trim_green"),
        ("retail", 6, "interior_warm", shelves, "trim_cream"),
        ("barber", 5, "plaster_ochre", bk.furn_barber, "metal_green"),
        ("lobby", 8, "interior_hotel", None, "brass"),
        ("diner", 6, "interior_diner", bk.furn_diner, "trim_red"),
    ]:
        mid = "display_" + tag
        b = Builder(mid)
        sign = bk.ground_frame(b, w, "brick_brown", trim, [(.3, w-.3, 0, 2.95)])
        bk.shopfront(b, .3, w-.3, True, back, trim, "terrazzo", furniture=furn,
                     side_mat="plaster" if tag == "barber" else None,
                     door="center" if tag in ("cinema", "lobby") else "right", dado="wood_dark")
        if tag == "cinema":
            cinema(bk, b, w)
        elif tag == "barber":
            barber(bk, b)
            for y in (.88, 2.12):
                b.tube((.24, y, 0), (.24, y, .33), .044, "brass")
                b.tube((.24, y-.09, .33), (.24, y+.09, .33), .164, "chrome")
            b.tube((.24, .95, .33), (.24, 2.05, .33), .13, "panel_glow", segs=24)
            sphere(b, (.24, 2.26, .33), .13, "lamp_bulb")
        elif tag == "diner":
            pendants(b, [1.1, 2.5, 3.9])
            for x in (1.36, 1.67):
                b.lathe([(.12, 1.08), (.09, 1.14), (.13, 1.18), (.13, 1.49), (.05, 1.55)], x, -1.81, "chrome")
                sphere(b, (x, 1.57, -1.81), .035, "enamel_black")
            for x in (2.55, 3.49):
                b.box(x-.4, x+.4, .6, 1.26, -1.15, -.96, "trim_red", .07)
                b.box(x-.42, x+.42, .47, .68, -1.58, -.98, "trim_red", .06)
        elif tag == "lobby":
            b.box(.55, 2.86, 0, 1.13, -1.88, -.95, "wood_dark", .045)
            b.box(.49, 2.92, 1.13, 1.2, -1.94, -.89, "brass", .02)
            pendants(b, [1.7, 6.3])
        bk.export(b, mid)
        bk.register(mid, "ground", w, bk.GH, "display", ["lit", tag], sign_rect=list(sign),
                    aesthetics=bk.AESTHETICS_60S + ["neon"])
