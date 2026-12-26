extends RefCounted

const WEIGHTS = {
	"progress": 1.0,
	"time": -0.01,
	"sprint": -0.02,
	"sprint_waste": -0.04,
	"sprint_smart": 0.015,
	"pinned": -0.25,
	"fire_damage": -1.5,
	"fire_proximity": -0.08,
	"smoke_exposure": -0.04,
	"wall": -0.05,
	"agent_contact": -0.03,
	"idle": -0.05,
	"cell_revisit": -0.02,
	"novel_cell": 0.015,
	"cycle": -0.15,
	"turn_jerk": -0.03,
	"door_repeat": -1.0,
	"room_revisit": -0.5,
	"dead_end_room": -0.75,
	"room_novelty_bonus": 0.25,
	"dead_end_linger_pen": -0.04,
	"stumble": -1.0,
	"floor_down": 2.0,
	"exit": 10.0,
	"timeout": -2.0,
	"off_floor": -10.0,
}

const EVENT_TERMS = ["floor_down", "door_repeat", "room_revisit", "dead_end_room", "cycle", "stumble", "pinned", "fire_damage", "exit", "timeout", "off_floor"]

var episode_terms := {}
var episode_counts := {}
var last_episode_terms := {}
var lifetime_counts := {}
var recent_events := []


func _init() -> void:
	for term in WEIGHTS:
		lifetime_counts[term] = 0
	reset()


func reset() -> void:
	if not episode_terms.is_empty():
		last_episode_terms = episode_terms.duplicate()
	for term in WEIGHTS:
		episode_terms[term] = 0.0
		episode_counts[term] = 0


func add(term: String, amount := 1.0) -> float:
	if not WEIGHTS.has(term):
		return 0.0
	var value: float = WEIGHTS[term] * amount
	episode_terms[term] += value
	episode_counts[term] += 1
	lifetime_counts[term] += 1
	if term in EVENT_TERMS:
		recent_events.push_front("%s %+.2f" % [term, value])
		if recent_events.size() > 6:
			recent_events.pop_back()
	return value


func total() -> float:
	var sum := 0.0
	for term in episode_terms:
		sum += episode_terms[term]
	return sum
