extends RefCounted

var layers := []
var obs_size := 0
var source := ""
var error := ""


func load_file(path: String) -> bool:
	source = path
	if not FileAccess.file_exists(path):
		error = "no policy file at %s" % path
		return false
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not parsed is Dictionary or not parsed.has("layers"):
		error = "policy file %s is not a policy export" % path
		return false
	layers.clear()
	for layer in parsed.layers:
		var weights = []
		for row in layer.weight:
			weights.append(PackedFloat32Array(row))
		layers.append({"weight": weights, "bias": PackedFloat32Array(layer.bias), "activation": layer.get("activation", "")})
	obs_size = int(parsed.get("obs_size", 0))
	return true


func act(obs: Array) -> Array:
	var x = PackedFloat32Array(obs)
	for layer in layers:
		var out = PackedFloat32Array()
		out.resize(layer.bias.size())
		for i in layer.bias.size():
			var row: PackedFloat32Array = layer.weight[i]
			var sum = layer.bias[i]
			for j in row.size():
				sum += row[j] * x[j]
			out[i] = tanh(sum) if layer.activation == "tanh" else max(sum, 0.0) if layer.activation == "relu" else sum
		x = out
	var result = []
	for v in x:
		result.append(clamp(v, -1.0, 1.0))
	return result
