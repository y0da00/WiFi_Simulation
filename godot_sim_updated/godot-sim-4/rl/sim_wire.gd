extends RefCounted

const MAX_MESSAGE = 8 * 1024 * 1024
const AGENT_STRIDE = 13
const FRAME_SECONDS = 0.05
const MSG_REMOVE_AGENT = "remove_agent"
const MSG_HAZARD_QUAKE = "hazard_quake"
const MSG_HAZARD_FLOOD = "hazard_flood"
const MSG_HAZARD_BOMB = "hazard_bomb"
const MSG_HAZARD_THREAT = "hazard_threat"
const MSG_HAZARD_CLEAR = "hazard_clear"
const HAZARD_MESSAGES = [MSG_HAZARD_QUAKE, MSG_HAZARD_FLOOD, MSG_HAZARD_BOMB, MSG_HAZARD_THREAT, MSG_HAZARD_CLEAR]

const FLAG_SPRINTING = 1
const FLAG_EXHAUSTED = 2
const FLAG_FALLEN = 4
const FLAG_SLOW = 8
const FLAG_ON_STAIR = 16
const FLAG_EVACUATED = 32
const FLAG_RETIRED = 64
const FLAG_DORMANT = 128

const STATE_MOVING = 0
const STATE_IDLE = 1
const STATE_RUNNING = 2
const STATE_EXHAUSTED = 3
const STATE_STUMBLED = 4
const STATE_EVACUATED = 5
const STATE_OUT = 6
const STATE_DORMANT = 7
const STATE_NAMES = ["walk", "idle", "run", "exhausted", "stumbled", "evacuated", "out", "dormant"]

const I_SLOT = 0
const I_X = 1
const I_Y = 2
const I_Z = 3
const I_YAW = 4
const I_FLOOR = 5
const I_SPEED = 6
const I_STAMINA = 7
const I_STATE = 8
const I_FLAGS = 9
const I_KNOWLEDGE = 10
const I_WALK = 11
const I_OBJECT_RAY = 12

var buffer := PackedByteArray()
var broken := false


static func pack(message: Dictionary) -> PackedByteArray:
	var body = var_to_bytes(message)
	var out = PackedByteArray()
	out.resize(4)
	out.encode_u32(0, body.size())
	out.append_array(body)
	return out


static func send(stream: StreamPeerTCP, message: Dictionary) -> bool:
	if stream == null or stream.get_status() != StreamPeerTCP.STATUS_CONNECTED:
		return false
	return stream.put_data(pack(message)) == OK


func feed(stream: StreamPeerTCP) -> Array:
	var messages = []
	if stream == null or broken:
		return messages
	var available = stream.get_available_bytes()
	if available > 0:
		var got = stream.get_partial_data(available)
		if got[0] == OK:
			buffer.append_array(got[1])
	while buffer.size() >= 4:
		var size = buffer.decode_u32(0)
		if size > MAX_MESSAGE:
			broken = true
			buffer.clear()
			break
		if buffer.size() < 4 + size:
			break
		var value = bytes_to_var(buffer.slice(4, 4 + size))
		buffer = buffer.slice(4 + size)
		if value is Dictionary:
			messages.append(value)
	return messages
