#!/usr/bin/env python3
"""Atomic Avenue plan: see docs/LEVEL_AUTHORING.md. Writes levels/atomic_avenue.json.

Department stores with glass canopies and gaps between them, under lighter rain than Telstar Parade,
so attention stays on the man under the yellow umbrella. He steps out of a doorway a little way in
and walks to the inn ahead of the walker, stopping at the big store windows. Keep him in frame,
don't come within his glance (hold stop to hang back), and hide your face when he looks round.
"""
from street import Street

s = Street("atomic_avenue", "Atomic Avenue",
           "Department stores and mirrored glass. Good for watching a man's reflection.",
           aesthetic="neon", neon=0.8, rain=[[0.0, 0.7], [0.5, 0.85], [1.0, 0.95]],
           wind=[[0.0, 0.04], [0.3, 0.1], [0.6, 0.16], [1.0, 0.14]],
           gusts=False, par_speed=1.08)


def seam(tag, w, floors):
    """A narrow wall seam between stores. The blank sign stops the retro kit painting a filler name on it."""
    s.lot(tag, w, "wall", "none", sign=" ", floors=floors)


def shop(tag, w, style, cover, sign=None, **kw):
    """Every signed shop on this street gets tube lettering, whichever kit era the builder picks."""
    s.lot(tag, w, style, cover, sign=sign, neon=bool(sign), **kw)


def store(tag, w, sign, color, floors=6, **kw):
    """A department store: a wide lit front under a glass canopy, the kind he stops to look into."""
    shop(tag, w, "shop_lit", "awning", sign=sign, color=color, floors=floors, awning_style="bubble", **kw)


# 1. Atom Plaza: continuous canopies, his doorway, the first short gaps
store("plaza", 6, "ATOMIC", "teal", floors=5)
shop("automat", 8, "shop_lit", "awning", sign="AUTOMAT", color="red", floors=6, awning_style="googie")
shop("lobby", 6, "doorway", "awning", sign="ATOM HOUSE", color="blue", floors=8, awning_style="marquee")
shop("milk", 5, "shop_lit", "awning", sign="MILK BAR", color="orange", floors=4, awning_style="googie")
seam("seam1", 2.9, 4)
shop("radio", 6, "shop_lit", "awning", sign="RADIO", color="red", floors=4, awning_style="googie")
shop("lot1", 3, "vacant", "none", floors=0)
shop("cosmo", 6, "shop_dark", "awning", sign="COSMOS", color="green", floors=4)
# 2. Halcyon's: the first department store window, then gaps between stores
store("halcyon", 8, "HALCYON'S", "teal", floors=7)
seam("alley1", 3, 6)
shop("jets", 6, "shop_lit", "awning", sign="JET TRAVEL", color="blue", floors=4)
shop("lot2", 4, "vacant", "none", floors=0)
shop("drug", 6, "shop_lit", "awning", sign="DRUGS", color="green", floors=4, awning_style="googie")
seam("pipe1", 1.5, 6)
store("meridian", 8, "MERIDIAN", "orange", floors=7)
shop("tickets", 5, "shop_lit", "awning", sign="TICKETS", color="red", floors=4)
# 3. Fission Street: open road, then the Kelvin & Co. arcade of windows
s.xing("fission", 7)
shop("bank", 8, "doorway", "awning", sign="SAVINGS", color="blue", floors=6, awning_style="marquee")
seam("pipe2", 5, 5)
store("kelvin", 8, "KELVIN & CO", "red", floors=7)
# 4. Isotope: the last window, wider gaps and a gutter before the inn
shop("lot11", 6, "vacant", "none", floors=0)
seam("alley4", 3, 5)
store("isotope_dept", 8, "ISOTOPE", "blue", floors=7)
seam("pipe3", 6, 6)
shop("pulsar", 5, "shop_lit", "awning", sign="PULSAR", color="orange", floors=5, awning_style="googie")
shop("lot14", 5, "vacant", "none", floors=0)
seam("pipe4", 1.2, 6)
shop("mall", 5, "shop_lit", "awning", sign="GIFTS", color="orange", floors=6, awning_style="bubble")
shop("inn", 8, "inn", "awning", sign="THE ATOMIC INN", color="teal", floors=7, awning_style="bubble")
shop("tower", 8, "shop_dark", "awning", sign="TOWER", color="blue", floors=9, awning_style="bubble")
s.door("inn")

s.courier(appear_x=s.mid("lobby"), door_x=s.end_x, stops=[
    (s.mid("halcyon"), 3.0),
    (s.mid("meridian"), 2.5),
    (s.mid("kelvin"), 3.0),
    (s.mid("isotope_dept"), 2.5),
])

s.feature("puddle", s.mid("lot1"), w=1.0)
s.feature("puddle", s.mid("lot2"), w=1.2)
s.feature("gutter", s.mid("pipe1"))
s.feature("puddle", s.start("fission") + 1.2, w=1.4)
# One warning and a rear splash in the crossing. The passenger comes later, on Skyway.
s.drive_by(s.end("fission") - 4.5, shot=False)
s.feature("puddle", s.end("fission") - 1.2, w=1.4, deep=True)
s.feature("puddle", s.mid("lot11"), w=1.2)
s.feature("gutter", s.mid("pipe2"))
s.feature("gutter", s.mid("pipe3"))
s.feature("puddle", s.mid("lot14"), w=1.2)
s.feature("gutter", s.mid("pipe4"))

for store_tag in ["plaza", "halcyon", "kelvin", "isotope_dept"]:
    s.prop("atom_sign", s.start(store_tag) + 1.3)
s.prop("vending_machine_a", s.start("automat") + 1.2)
s.prop("bench", s.mid("automat") + 1.5)
s.prop("trash_bags", s.mid("seam1"))
s.prop("chainlink_fence_4", s.mid("lot1"))
s.prop("newspaper_box_b", s.start("halcyon") + 0.8)
s.prop("crates", s.mid("alley1"))
s.prop("phone_booth", s.mid("jets"))
s.prop("lamp_post", s.mid("lot2"))
s.prop("street_sign", s.start("fission") - 0.6)
s.prop("hydrant", s.end("fission") + 0.8)
s.prop("trash_bags", s.start("pipe2") + 0.5)
s.prop("lamp_post", s.mid("lot11"))
s.prop("crates", s.start("alley4") + 0.5)
s.prop("parking_meter", s.start("pipe3") + 1.0)
s.prop("trash_can", s.end("lot14") - 1.5)
s.prop("bench", s.mid("mall") + 1.5)
s.prop("newspaper_box", s.end("inn") + 1.0)

s.set_piece("Atom Plaza", 0.0, s.end("cosmo"),
            "continuous canopies, then a man in a doorway steps out under a yellow umbrella: keep him in "
            "frame and hang back. Two short gaps between stores")
s.set_piece("Halcyon's", s.start("halcyon"), s.end("tickets"),
            "his first window stop: the walker has to stop well short of him (hold stop), then gaps "
            "between stores and a gutter, at his pace rather than the walker's")
s.set_piece("Fission Street", s.start("fission"), s.end("kelvin"),
            "a car overtakes in the crossing: tilt back for the splash, then stop short of Kelvin & Co.")
s.set_piece("Isotope", s.start("lot11"), s.end("inn"),
            "his last window stop, then wide gaps and a gutter before he goes into the inn")

s.write()
