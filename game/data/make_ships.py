"""Generates ships.json: the full 7-rate x 5-class ship table.

Run:  python game/data/make_ships.py
The shape of the numbers (rates VII..I, five roles, which stat each role trades
away) follows World of Sea Battle; the ships, names and values are our own.
Edit the tables here, not ships.json.
"""
import json, pathlib

RATES = [7, 6, 5, 4, 3, 2, 1]
#            VII   VI    V     IV    III   II    I
HP     = [   700, 1050, 1600, 2150, 2700, 3200, 3900]
SPEED  = [  12.6, 12.4, 12.2, 11.6, 10.8, 10.2,  9.6]   # world units / s at full sail
TURN   = [    46,   42,   38,   34,   30,   27,   24]   # degrees / s at full helm
ARMOR  = [     2,    3,    4,    5,    6,    7,    8]   # flat damage removed per ball
GUNS   = [     4,    6,    9,   12,   16,   20,   25]   # per side
RELOAD = [   5.0,  5.5,  6.0,  6.6,  7.2,  7.8,  8.4]
RANGE  = [    75,   80,   86,   92,   98,  104,  110]
BALL   = [    26,   27,   28,   30,   31,   32,   33]
CARGO  = [    20,   32,   48,   66,   88,  112,  140]
LENGTH = [    15,   19,   25,   31,   37,   43,   50]
COST   = [     0,  900, 2800, 7000,16000,34000,70000]
XP     = [     0,  150,  500, 1300, 3000, 6000,11000]   # captain XP that unlocks the rate

#             hp    speed turn  armor guns  reload range cargo length
CLASS = {
  "scout":   (0.80, 1.18, 1.22, 0.6,  0.75, 0.95,  0.95, 0.7,  0.95),
  "warship": (1.00, 1.00, 1.00, 1.0,  1.00, 1.00,  1.00, 1.0,  1.00),
  "trader":  (0.95, 1.02, 0.95, 0.7,  0.65, 1.10,  0.92, 2.4,  1.05),
  "heavy":   (1.38, 0.86, 0.78, 1.45, 1.15, 1.12,  0.98, 1.2,  1.06),
  "siege":   (0.85, 0.94, 1.10, 0.7,  0.50, 1.10,  0.95, 0.8,  0.95),
}
ABILITY = {"scout": "press_sail", "warship": "rapid_fire", "trader": "repair_crew",
           "heavy": "brace", "siege": "mortar"}

# (rate, class): id, name, hull type, rig per mast, gun decks, playable now, hull paint
# rig codes: s = square, f = fore-and-aft (gaff), l = lateen
SHIPS = {
 (7,"scout"):   ("kestrel",   "Kestrel",      "Cutter",            "f",    1, True,  "#2f6f73"),
 (7,"warship"): ("wayfarer",  "Wayfarer",     "Brigantine",        "sf",   1, True,  "#8a3b2c"),
 (7,"trader"):  ("marigold",  "Marigold",     "Hoy",               "fl",   1, True,  "#b9822f"),
 (6,"scout"):   ("sandpiper", "Sandpiper",    "Schooner",          "ff",   1, True,  "#33658a"),
 (6,"warship"): ("resolve",   "Resolve",      "Brig",              "ss",   1, True,  "#7a2e2e"),
 (6,"trader"):  ("harvest",   "Harvest Moon", "Fluyt",             "ssl",  1, True,  "#a06a2c"),
 (6,"heavy"):   ("bulwark",   "Bulwark",      "Snow",              "ss",   1, True,  "#3d4a3a"),
 (6,"siege"):   ("anvil",     "Anvil",        "Bomb Ketch",        "sl",   1, True,  "#4a4452"),
 (5,"scout"):   ("tempest",   "Tempest",      "Corvette",          "sss",  1, True,  "#274b69"),
 (5,"warship"): ("valiant",   "Valiant",      "Light Frigate",     "sss",  1, True,  "#8c2f2b"),
 (5,"trader"):  ("meridian",  "Meridian",     "Barque",            "ssf",  1, False, "#9a7434"),
 (5,"heavy"):   ("ironwood",  "Ironwood",     "Galleon",           "ssl",  2, False, "#54452f"),
 (5,"siege"):   ("thunderer", "Thunderhead",  "Xebec",             "lll",  1, False, "#5a4a63"),
 (4,"scout"):   ("gannet",    "Gannet",       "Sloop-of-War",      "sss",  1, False, "#2c5f7c"),
 (4,"warship"): ("dauntless", "Dauntless",    "Frigate",           "sss",  1, False, "#7d2a30"),
 (4,"trader"):  ("albatross", "Albatross",    "Clipper",           "sss",  1, False, "#2e4a3f"),
 (4,"heavy"):   ("oakheart",  "Oakheart",     "Heavy Frigate",     "sss",  2, False, "#4a4a35"),
 (4,"siege"):   ("hammerfall","Hammerfall",   "Bomb Vessel",       "ssl",  1, False, "#453c50"),
 (3,"scout"):   ("stormpetrel","Storm Petrel","Fast Frigate",      "sss",  1, False, "#1f4e66"),
 (3,"warship"): ("sovereigns","King's Ransom","Third Rate",        "sss",  2, False, "#7b5a22"),
 (3,"trader"):  ("esperance", "Esperance",    "Armed Indiaman",    "sss",  2, False, "#87602c"),
 (3,"heavy"):   ("citadel",   "Citadel",      "Heavy Third Rate",  "sss",  2, False, "#3c3f36"),
 (3,"siege"):   ("cinder",    "Cinder Queen", "Galleass",          "lll",  1, False, "#5b3340"),
 (2,"scout"):   ("whitesquall","White Squall","Razee",             "sss",  2, False, "#305a78"),
 (2,"warship"): ("indomitable","Indomitable", "Second Rate",       "sss",  3, False, "#6f2328"),
 (2,"trader"):  ("goldenreach","Golden Reach","Great Indiaman",    "sss",  2, False, "#94702a"),
 (2,"heavy"):   ("leviathan", "Leviathan",    "Heavy Second Rate", "sss",  3, False, "#2f3a35"),
 (2,"siege"):   ("doombell",  "Doombell",     "Mortar Galley",     "lll",  2, False, "#3f3550"),
 (1,"scout"):   ("horizon",   "Far Horizon",  "Great Frigate",     "ssss", 2, False, "#23506e"),
 (1,"warship"): ("majesty",   "Majesty",      "First Rate",        "sss",  3, False, "#7a1f26"),
 (1,"trader"):  ("treasure",  "Jade Emperor", "Treasure Ship",     "ssss", 2, False, "#8f2f22"),
 (1,"heavy"):   ("colossus",  "Colossus",     "Four-decker",       "sssl", 4, False, "#33302a"),
 (1,"siege"):   ("armageddon","Last Argument","Siege Galleon",     "sssl", 3, False, "#40303f"),
}

out = []
for (rate, cls), (id_, name, hull, rig, decks, playable, paint) in sorted(SHIPS.items(), key=lambda k: (-k[0][0], list(CLASS).index(k[0][1]))):
    i = RATES.index(rate); m = CLASS[cls]
    length = round(LENGTH[i] * m[8], 1)
    d = dict(id=id_, name=name, hull=hull, rate=rate, cls=cls, ability=ABILITY[cls],
      status="playable" if playable else "planned",
      hp=round(HP[i]*m[0]/10)*10, speed=round(SPEED[i]*m[1],1), turn=round(TURN[i]*m[2],1),
      armor=round(ARMOR[i]*m[3],1), guns=max(2, round(GUNS[i]*m[4])), reload=round(RELOAD[i]*m[5],1),
      range=round(RANGE[i]*m[6]), ball=BALL[i], cargo=round(CARGO[i]*m[7]),
      length=length, beam=round(length*(0.30 if cls in("heavy","trader") else 0.25),1),
      rig=rig, decks=decks, paint=paint, cost=COST[i] if rate==7 else round(COST[i]*(1.1 if cls=="heavy" else 1.0)), xp=XP[i])
    if cls == "siege":
        d["mortar"] = dict(damage=110+45*i, radius=9+i, min_range=45, range=150+8*i, reload=9.0)
    out.append(d)

here = pathlib.Path(__file__).parent
(here/"ships.json").write_text("[\n"+",\n".join("  "+json.dumps(s) for s in out)+"\n]\n", encoding="utf8", newline="\n")

md = ["# Ship roster", "", "Generated by `game/data/make_ships.py`; edit the tables there.", "",
 "Two axes, as in World of Sea Battle: **rate** (VII small -> I huge) is the level, **class** is the role within a rate.",
 "Heavy and siege hulls start at rate VI.", "",
 "| Class | Strength | Price paid | Ability (Shift) |", "|---|---|---|---|",
 "| Scout | speed, turning, points closer to the wind | thin hull, few guns | Press Sail: +45% speed for 6 s |",
 "| Warship | all-round broadside | no speciality | Rapid Fire: reload twice as fast for 8 s |",
 "| Trader | 2.4x hold | weak broadside | Repair Crew: restores 25% hull over 8 s |",
 "| Heavy | hull and armour | slow, wide turns | Brace: 60% less damage for 6 s |",
 "| Siege | long-range mortar at the cursor | half a broadside, minimum range | Mortar |", ""]
for st, title in (("playable", "## In the prototype"), ("planned", "## Planned")):
    md += [title, "", "| Rate | Class | Ship | Hull | HP | Speed | Turn | Armour | Guns/side | Range | Hold | Cost | Unlock XP |", "|"+"---|"*13]
    for s in out:
        if s["status"] == st:
            md.append(f"| {['','I','II','III','IV','V','VI','VII'][s['rate']]} | {s['cls'].title()} | {s['name']} | {s['hull']} | {s['hp']} | {s['speed']} | {s['turn']} | {s['armor']} | {s['guns']} | {s['range']} | {s['cargo']} | {s['cost']} | {s['xp']} |")
    md.append("")
md += ["To release a planned ship: flip its flag to `True` in `make_ships.py`, rerun it, and check the model in game.",
 "Hulls, masts and sails are generated from length, beam, rig and gun decks, so every row already has a model.", ""]
(here.parent.parent/"docs"/"SHIPS.md").write_text("\n".join(md), encoding="utf8", newline="\n")
print(len(out), "ships,", sum(s["status"]=="playable" for s in out), "playable")
