# Bulgarian panel block (NAG type project 26-1113)

Opt-in extra building for the evacuation simulator. It lives in its own folders and is not used
unless you ask for it, so the Swiss Dwellings flow (dataset_analysis/analyze.py, server_data/draw,
the ready-building queue and rl_world's POOL_ALL) is unchanged.

* Building file: godot_sim_updated/godot-sim-4/buildings_bg/nag_26-1113.json
* Converter:     bulgarian_buildings/nag_to_building.py (this folder)

## Source
Sofia Municipality, Направление "Архитектура и градоустройство" (NAG), public type projects for
large-panel blocks (ЕПЖС): series Бс-69-Сф, section 26-1113, architecture album A_26-1113.pdf
https://nag.sofia.bg/FileBrowser/File?path=esoft%2Fobshtinski_tipovi_proekti%2FSANIRANE_SO_P-1%2F26-1113_Delivery_pdf%2F01_A_pdf%2FA_26-1113.pdf
The PDF is an AutoCAD export at 1:100 that keeps the CAD layers (A-Wall, A-Door, A-Glaz, A-Strs ...).
Page 15 (26-A2.02) is the ground floor, page 16 (26-A2.03) the typical floor.

## What the converter does
* reads only the wall, door, glazing and stair layers (dimensions, text, hatches, furniture, title block are ignored)
* scale: 1 pt = 3.528 cm (1:100), checked against the 3.60 / 5.10 / 1.20 m axis grid on every page
* walls: wall outlines are noded and polygonized, faces thinner than 0.45 m are walls
* envelope: 0.27 m wall on the axis outline (20.70 x 12.60 m); glazed loggias get a 0.9 m parapet + glazing
* doors: door leaf + swing arc -> opening from the hinge to the closed position; wall cut with a 2.0 m opening
* 9 storeys, 2.80 m apart (+0.00 ... +22.40, from the facade drawings); floor 1 from page 15, floors 2-9 from page 16
* exit: the stair-core entrance door on the north facade (axis Д), floor 1
* stairs: each storey of the dog-leg stair is one flight in the west lane (one stair piece per storey,
  like the Swiss Dwellings buildings); elevator shaft is a solid block

Simplifications: the entrance half-level (about -1.4 m) and the basement are not modelled; the entrance
vestibule is at +0.00. Balcony door/window openings between rooms and loggias are left open.

## Use it
    cd godot_sim_updated/godot-sim-4
    godot --path . res://rl/rl_building.tscn -- --standalone --buildings=res://buildings_bg/nag_26-1113.json --multifloor=auto

## Rebuild it
    python3 -m pip install pymupdf shapely
    python3 nag_to_building.py A_26-1113.pdf ../godot_sim_updated/godot-sim-4/buildings_bg/nag_26-1113.json
