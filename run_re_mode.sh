#!/usr/bin/env bash
set -euo pipefail
exec /home/anton/.local/bin/godot --path /home/anton/Projects/WiFi_Simulation_re/godot_sim_updated/godot-sim-4 res://re_mode/re_game.tscn "$@"
