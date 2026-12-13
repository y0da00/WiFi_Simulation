extends RefCounted

const START_DISTANCE = 2.5
const DISTANCE_STEP = 1.5
const MIN_SPAWN_FRACTION = 0.5
const WINDOW = 40
const MIN_EPISODES = 24
const PROMOTE_AT = 0.75
const DEMOTE_AT = 0.25
const MAX_LEVELS = 16

var enabled := true
var step := DISTANCE_STEP
var level := 0
var max_level := 0
var results := []
var since_change := 0
var total_episodes := 0
var total_successes := 0


func setup(longest_distance: float, use_curriculum: bool) -> void:
	enabled = use_curriculum
	step = max(DISTANCE_STEP, (longest_distance - START_DISTANCE) / MAX_LEVELS)
	max_level = max(int(ceil((longest_distance - START_DISTANCE) / step)), 0) + 1
	level = 0 if enabled else max_level


func rescale(longest_distance: float) -> void:
	var fraction = float(level) / max(max_level, 1)
	var was_max = level >= max_level
	step = max(DISTANCE_STEP, (longest_distance - START_DISTANCE) / MAX_LEVELS)
	max_level = max(int(ceil((longest_distance - START_DISTANCE) / step)), 0) + 1
	if not enabled or was_max:
		level = max_level
	else:
		level = clampi(int(round(fraction * max_level)), 0, max_level)


func spawn_limit() -> float:
	if level >= max_level:
		return INF
	return START_DISTANCE + step * level


func spawn_minimum() -> float:
	if level == 0:
		return 0.5
	if level >= max_level:
		return 0.0
	return (START_DISTANCE + step * (level - 1)) * MIN_SPAWN_FRACTION


func record(success: bool) -> void:
	total_episodes += 1
	if success:
		total_successes += 1
	results.append(1.0 if success else 0.0)
	if results.size() > WINDOW:
		results.pop_front()
	since_change += 1
	if not enabled or since_change < MIN_EPISODES:
		return
	var rate = success_rate()
	if rate >= PROMOTE_AT and level < max_level:
		change_level(level + 1)
	elif rate <= DEMOTE_AT and level > 0:
		change_level(level - 1)


func change_level(value: int) -> void:
	level = value
	since_change = 0
	results.clear()


func success_rate() -> float:
	if results.is_empty():
		return 0.0
	var sum = 0.0
	for r in results:
		sum += r
	return sum / results.size()


func describe() -> String:
	if not enabled:
		return "off (spawn anywhere)"
	var limit = spawn_limit()
	return "%d/%d  spawn <= %s" % [level, max_level, "any" if limit == INF else "%.1f m" % limit]
