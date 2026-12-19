extends Node3D

const DATA_FOLDER = "res://server_data/"
const USERS_FILE = DATA_FOLDER + "users.db"
const PROJECTS_FILE = DATA_FOLDER + "projects.db"
const TICKET_FILE = DATA_FOLDER + "ticket.secret"
const TICKET_LIFE = 30
const SESSION_LIFE = 30 * 24 * 3600
const SESSION_FILE = "user://session.cfg"
const EMPTY_LIFE = 30
const KEY_FILE = DATA_FOLDER + "server.key"
const CERT_FILE = DATA_FOLDER + "server.crt"
const PORT = 9080
const SimHost = preload("res://rl/sim_host.gd")
const SimClient = preload("res://rl/sim_client.gd")
const CameraScript = preload("res://rl/rl_camera.gd")
var server_address = "127.0.0.1"
var python = "python" if OS.get_name() == "Windows" else "python3"
const ANALYZE_SCRIPT = "../../dataset_analysis/analyze.py"
const READY_FOLDER = DATA_FOLDER + "draw/ready/"
const READY_COUNT = 2
const FINE_STEP = 0.01              
const SEND_INTERVAL = 50
const SETTLE_DELAY = 200
const TURN_SPEED = 45.0              
const ORBIT_SPEED = 0.3             
const ZOOM_FACTOR = 0.85             
const ZOOM_MIN = 1.5                 
const ZOOM_MAX = 300.0
const PITCH_MIN = -89.0             
const PITCH_MAX = -5.0               

const COLORS = {
	"walls": Color(0.9, 0.9, 0.9), "railings": Color(0.3, 0.3, 0.3),
	"stairs_elevators": Color(0.6, 0.6, 0.65), "floors": Color(0.58, 0.40, 0.24),
	"ceilings": Color(0.8, 0.8, 0.75), "doors": Color(0.45, 0.28, 0.12), "windows": Color(0.2, 0.5, 1.0)}
const BOX_COLOR = Color(0.2, 0.7, 0.3)
const BOX_SELECTED = Color(1.0, 0.8, 0.1)
const BOX_LOCKED = Color(0.8, 0.3, 0.3)
const GHOST_OK = Color(0.2, 0.8, 0.3, 0.35) 
const GHOST_BAD = Color(0.9, 0.2, 0.2, 0.35) 


enum {SOLID, SLAB, DOOR}
const BLOCKING = {"walls": SOLID, "railings": SOLID, "windows": SOLID, "stairs_elevators": SOLID, "floors": SLAB, "ceilings": SLAB, "doors": DOOR}

#building
var data = {}                     
var obstacles = []                   #{type, kind, poly, holes, rect, y0, y1}
var levels = [0.0]                  

#boxes
var objects = {}                     #{size: Vector3, pos: Vector3, rot: float (radians, around Y), node, mat}
var next_id = 1
var selected = 0                     
var locks = {}
var dirty = false
var settled = true
var last_send = 0
var drag_mode = ""
var grab_offset = Vector3.ZERO
var placing = false                

#camera
var cam = CameraScript.new()

#scene
var building = Node3D.new()
var level_nodes = []
var ceilings = []
var floors = []
var boxes = Node3D.new()
var ghost = MeshInstance3D.new()     

#server
var building_bytes = PackedByteArray()
var building_size = 0
var db
var projects_db
var players = {}
var project = 0
var project_file = ""
var children = {}
var making = 0
var secret = PackedByteArray()
var sim_host = null
var sim_client = null

#interface
var status = Label.new()
var user_field = LineEdit.new()
var menu = Control.new()
var login_box = VBoxContainer.new()
var projects_box = VBoxContainer.new()
var project_list = VBoxContainer.new()
var new_box = VBoxContainer.new()
var title_field = LineEdit.new()
var user_list = VBoxContainer.new()
var main_ui = VBoxContainer.new()
var pass_field = LineEdit.new()
var login_request = PackedByteArray()
var login_error = ""
var enter_port = 0
var enter_tries = 0
var session_token = ""
var session_user = ""
var using_token = false
var scale_label = Label.new()
var floor_box = SpinBox.new()
var info = Label.new()
var size_boxes = []                 
var sim_agents = SpinBox.new()
var sim_label = Label.new()
var sim_pause = Button.new()


func _ready():
	if DisplayServer.get_name() == "headless" and not "--client" in OS.get_cmdline_user_args():
		start_server()
		return
	add_lights()
	add_child(building)
	add_child(boxes)
	ghost.mesh = BoxMesh.new()
	ghost.material_override = StandardMaterial3D.new()
	ghost.material_override.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ghost.visible = false
	add_child(ghost)
	add_child(cam)
	sim_client = SimClient.new()
	add_child(sim_client)
	sim_client.setup(self)
	sim_client.changed.connect(update_sim_ui)
	make_ui()
	multiplayer.auth_callback = login_answer
	multiplayer.peer_authenticating.connect(func(id): multiplayer.send_auth(id, login_request))
	multiplayer.connected_to_server.connect(func():
		enter_port = 0
		status.text = "Logged in as %s" % user_field.text.strip_edges())
	multiplayer.connection_failed.connect(could_not_connect)
	multiplayer.server_disconnected.connect(disconnected)
	scale_label.text = "Log in to load the building"
	update_info()
	if load_session():
		user_field.text = session_user
		join_with_token()


func start_server():
	set_process(false)
	Engine.max_fps = 60
	var port = PORT
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--project="):
			project = int(arg.get_slice("=", 1))
		elif arg.begins_with("--port="):
			port = int(arg.get_slice("=", 1))
	var error = open_projects()
	if error == "":
		error = open_users() if project == 0 else load_project_building()
	if error != "":
		say(error)
		get_tree().quit(1)
		return
	if project != 0:
		load_boxes()
		start_sim_host()
	secret = ticket_secret()
	var peer = ENetMultiplayerPeer.new()
	if peer.create_server(port) != OK:
		say("Could not listen on port %d" % port)
		get_tree().quit(1)
		return
	peer.host.dtls_server_setup(server_tls())
	multiplayer.auth_callback = check_login if project == 0 else check_ticket
	multiplayer.multiplayer_peer = peer
	multiplayer.peer_connected.connect(player_joined)
	multiplayer.peer_disconnected.connect(player_left)
	say("Server listening on port %d" % port)
	if project == 0:
		refill_ready()
	if project != 0:
		shut_down_when_empty()


func start_sim_host():
	sim_host = SimHost.new()
	var problem = sim_host.setup(self)
	if problem != "":
		say(problem)
		sim_host = null
		return
	add_child(sim_host)
	say("Agent simulations: workers report on local port %d" % sim_host.link_port)


func say(text):
	print(("[project %d] " % project if project != 0 else "") + text)


func open_users():
	DirAccess.make_dir_recursive_absolute(DATA_FOLDER)
	db = SQLite.new()
	db.path = USERS_FILE
	db.verbosity_level = SQLite.QUIET
	db.open_db()
	db.query("CREATE TABLE IF NOT EXISTS users (name TEXT PRIMARY KEY COLLATE NOCASE, salt TEXT NOT NULL, hash TEXT NOT NULL)")
	return ""


func open_projects():
	projects_db = SQLite.new()
	projects_db.path = PROJECTS_FILE
	projects_db.verbosity_level = SQLite.QUIET
	projects_db.open_db()
	projects_db.query("CREATE TABLE IF NOT EXISTS projects (id INTEGER PRIMARY KEY, name TEXT NOT NULL, building TEXT NOT NULL)")
	projects_db.query("CREATE TABLE IF NOT EXISTS members (project INTEGER NOT NULL, user TEXT NOT NULL COLLATE NOCASE, PRIMARY KEY (project, user))")
	return ""


func load_project_building():
	projects_db.query_with_bindings("SELECT building FROM projects WHERE id = ?", [project])
	project_file = projects_db.query_result[0].building.trim_suffix(".json")
	var path = DATA_FOLDER + "draw/" + project_file + ".json"
	var text = FileAccess.get_file_as_string(path)
	if text == "":
		return "Cannot open %s" % path
	building_bytes = text.to_utf8_buffer()
	building_size = building_bytes.size()
	building_bytes = building_bytes.compress(FileAccess.COMPRESSION_ZSTD)
	return load_building(text)


func is_member(project, name):
	projects_db.query_with_bindings("SELECT user FROM members WHERE project = ? AND user = ?", [project, name])
	return not projects_db.query_result.is_empty()


func ticket_secret():
	if not FileAccess.file_exists(TICKET_FILE):
		FileAccess.open(TICKET_FILE, FileAccess.WRITE).store_buffer(Crypto.new().generate_random_bytes(32))
	return FileAccess.get_file_as_bytes(TICKET_FILE)


func sign_text(text):
	return Crypto.new().hmac_digest(HashingContext.HASH_SHA256, secret, text.to_utf8_buffer()).hex_encode()


func make_session(name):
	var body = JSON.stringify({"name": name, "session": true, "expires": Time.get_unix_time_from_system() + SESSION_LIFE})
	return JSON.stringify({"body": body, "sig": sign_text(body)})


func session_name(token):
	if not token is String:
		return ""
	var ticket = JSON.parse_string(token)
	if not ticket is Dictionary or not ticket.get("body") is String or ticket.get("sig") != sign_text(ticket.body):
		return ""
	var body = JSON.parse_string(ticket.body)
	if not body is Dictionary or body.get("session") != true or not body.get("name") is String or not body.get("expires") is float:
		return ""
	if body.expires < Time.get_unix_time_from_system():
		return ""
	db.query_with_bindings("SELECT name FROM users WHERE name = ?", [body.name])
	return "" if db.query_result.is_empty() else db.query_result[0].name


func make_ticket(name, id):
	var body = JSON.stringify({"name": name, "project": id, "expires": Time.get_unix_time_from_system() + TICKET_LIFE})
	return JSON.stringify({"body": body, "sig": sign_text(body)})


func check_ticket(id, bytes):
	var ticket = JSON.parse_string(bytes.get_string_from_utf8())
	var answer = "Bad ticket"
	if ticket is Dictionary and ticket.get("body") is String and ticket.get("sig") == sign_text(ticket.body):
		var body = JSON.parse_string(ticket.body)
		if body.get("project") != project:
			answer = "This ticket is for another project"
		elif body.expires < Time.get_unix_time_from_system():
			answer = "The ticket expired, open the project again"
		else:
			answer = "ok"
			players[id] = body.name
	multiplayer.send_auth(id, answer.to_utf8_buffer())
	if answer == "ok":
		multiplayer.complete_auth(id)


func child_port(id):
	var child = children.get(id)
	if child != null and OS.is_process_running(child.pid):
		return child.port
	var used = []
	for c in children.values():
		if OS.is_process_running(c.pid):
			used.append(c.port)
	var port = PORT + 1
	while port in used:
		port += 1
	var args = ["--headless", "--path", ProjectSettings.globalize_path("res://"), "--", "--project=%d" % id, "--port=%d" % port]
	var pid = OS.create_process(OS.get_executable_path(), args)
	children[id] = {"pid": pid, "port": port}
	say("Started project %d on port %d" % [id, port])
	return port


func shut_down_when_empty():
	await get_tree().create_timer(EMPTY_LIFE).timeout
	if multiplayer.get_peers().is_empty():
		save_boxes()
		if sim_host != null:
			sim_host.stop_all()
		say("Nobody is here, shutting down")
		get_tree().quit()


func server_tls():
	if not FileAccess.file_exists(KEY_FILE) or not FileAccess.file_exists(CERT_FILE):
		var crypto = Crypto.new()
		var new_key = crypto.generate_rsa(2048)
		new_key.save(KEY_FILE)
		crypto.generate_self_signed_certificate(new_key, "CN=godot_sim").save(CERT_FILE)
	var key = CryptoKey.new()
	var cert = X509Certificate.new()
	key.load(KEY_FILE)
	cert.load(CERT_FILE)
	return TLSOptions.server(key, cert)


func check_login(id, bytes):
	var request = JSON.parse_string(bytes.get_string_from_utf8())
	var answer = login(request)
	if answer != "ok":
		multiplayer.send_auth(id, answer.to_utf8_buffer())
		return
	db.query_with_bindings("SELECT name FROM users WHERE name = ?", [request.name])
	players[id] = db.query_result[0].name
	multiplayer.send_auth(id, ("ok:" + make_session(players[id])).to_utf8_buffer())
	multiplayer.complete_auth(id)


func login(request):
	if request is Dictionary and request.get("mode") == "token":
		var name = session_name(request.get("token"))
		if name == "":
			return "Your saved login expired, please log in again"
		request.name = name
		return "ok"
	if not request is Dictionary or not request.get("name") is String or not request.get("password") is String:
		return "Bad login request"
	var name = request.name
	var password = request.password
	db.query_with_bindings("SELECT salt, hash FROM users WHERE name = ?", [name])
	var found = db.query_result
	if request.get("mode") == "register":
		if not found.is_empty():
			return "The username %s is taken" % name
		var salt = Crypto.new().generate_random_bytes(16).hex_encode()
		db.query_with_bindings("INSERT INTO users (name, salt, hash) VALUES (?, ?, ?)", [name, salt, hash_password(password, salt)])
		return "ok"
	if found.is_empty() or hash_password(password, found[0].salt) != found[0].hash:
		return "Wrong username or password"
	return "ok"


func hash_password(password, salt):
	return Crypto.new().hmac_digest(HashingContext.HASH_SHA256, password.to_utf8_buffer(), salt.hex_decode()).hex_encode()


func player_joined(id):
	say("%s joined as player %d, %d connected" % [players[id], id, multiplayer.get_peers().size()])
	if project == 0:
		send_projects(id)
		return
	load_project.rpc_id(id, building_bytes, building_size)
	for box in objects:
		var o = objects[box]
		add_object.rpc_id(id, box, o.size, o.pos, o.rot, locks.get(box, 0))


func send_projects(id):
	projects_db.query_with_bindings("SELECT projects.id, projects.name FROM projects JOIN members ON members.project = projects.id WHERE members.user = ?", [players[id]])
	show_projects.rpc_id(id, projects_db.query_result)


@rpc("any_peer", "call_remote", "reliable", 1)
func request_users():
	var id = multiplayer.get_remote_sender_id()
	db.query_with_bindings("SELECT name FROM users WHERE name != ? ORDER BY name", [players[id]])
	show_users.rpc_id(id, db.query_result.map(func(row): return row.name))


@rpc("any_peer", "call_remote", "reliable", 1)
func create_project(title: String, members: Array):
	var id = multiplayer.get_remote_sender_id()
	var creator = players[id]
	if title.strip_edges().is_empty():
		return
	var file = Crypto.new().generate_random_bytes(8).hex_encode()
	var draw_path = DATA_FOLDER + "draw/" + file + ".json"
	DirAccess.make_dir_recursive_absolute(DATA_FOLDER + "boxes")
	var ready = ready_files()
	if ready.is_empty():
		say("%s is creating %s, no ready building, making one now" % [creator, title])
		var pid = make_building_file(draw_path)
		while OS.is_process_running(pid):
			await get_tree().create_timer(0.5).timeout
	else:
		DirAccess.rename_absolute(READY_FOLDER + ready[0], draw_path)
	refill_ready()
	if not FileAccess.file_exists(draw_path):
		say("Making a building for %s failed (%s %s)" % [title, python, ANALYZE_SCRIPT])
		if players.has(id):
			show_message.rpc_id(id, "Could not make a building for %s" % title)
		return
	FileAccess.open(DATA_FOLDER + "boxes/" + file + ".json", FileAccess.WRITE).store_string("[]")
	projects_db.query_with_bindings("INSERT INTO projects (name, building) VALUES (?, ?)", [title.strip_edges(), file])
	var new_id = projects_db.last_insert_rowid
	for user in [creator] + members:
		db.query_with_bindings("SELECT name FROM users WHERE name = ?", [str(user)])
		if not db.query_result.is_empty():
			projects_db.query_with_bindings("INSERT OR IGNORE INTO members (project, user) VALUES (?, ?)", [new_id, db.query_result[0].name])
	say("%s created project %d (%s)" % [creator, new_id, file])
	if players.has(id):
		send_projects(id)


func ready_files():
	return Array(DirAccess.get_files_at(READY_FOLDER)).filter(func(f): return f.ends_with(".json"))


func resolve_python() -> String:
	var rel = "../../.venv-analyze/Scripts/python.exe" if OS.get_name() == "Windows" else "../../.venv-analyze/bin/python3"
	var venv_py = ProjectSettings.globalize_path("res://").path_join(rel).simplify_path()
	return venv_py if FileAccess.file_exists(venv_py) else python


func make_building_file(path):
	var script = ProjectSettings.globalize_path("res://").path_join(ANALYZE_SCRIPT)
	return OS.create_process(resolve_python(), [script, ProjectSettings.globalize_path(path)])


func refill_ready():
	DirAccess.make_dir_recursive_absolute(READY_FOLDER)
	for i in READY_COUNT - ready_files().size() - making:
		make_ready()


func make_ready():
	making += 1
	var pid = make_building_file(READY_FOLDER + Crypto.new().generate_random_bytes(8).hex_encode() + ".json")
	while OS.is_process_running(pid):
		await get_tree().create_timer(0.5).timeout
	making -= 1


@rpc("authority", "call_remote", "reliable", 1)
func show_message(text):
	status.text = text


@rpc("authority", "call_remote", "reliable", 1)
func show_users(names):
	for child in user_list.get_children():
		child.queue_free()
	for user in names:
		var box = CheckBox.new()
		box.text = user
		box.focus_mode = Control.FOCUS_NONE
		user_list.add_child(box)
	show_screen("new")


func create_pressed():
	var members = []
	for box in user_list.get_children():
		if box.button_pressed:
			members.append(box.text)
	get_viewport().gui_release_focus()
	if title_field.text.strip_edges().is_empty():
		status.text = "Enter a project name"
		return
	create_project.rpc_id(1, title_field.text, members)
	status.text = "Creating %s, this can take a while ..." % title_field.text
	title_field.clear()
	show_screen("projects")


@rpc("any_peer", "call_remote", "reliable", 1)
func open_project(chosen: int):
	var id = multiplayer.get_remote_sender_id()
	if not is_member(chosen, players[id]):
		return
	var port = child_port(chosen)
	say("%s goes to project %d on port %d" % [players[id], chosen, port])
	enter_project.rpc_id(id, port, make_ticket(players[id], chosen))


@rpc("authority", "call_remote", "reliable", 1)
func enter_project(port, ticket):
	using_token = false
	login_request = ticket.to_utf8_buffer()
	enter_port = port
	enter_tries = 0
	switch_server.call_deferred(port)


func could_not_connect():
	if enter_port != 0 and login_error == "" and enter_tries < 20:
		enter_tries += 1
		await get_tree().create_timer(0.5).timeout
		if enter_port == 0:
			return
		switch_server(enter_port)
		return
	enter_port = 0
	status.text = login_error if login_error != "" else "Could not reach the server"
	show_screen("login")


func switch_server(port):
	var peer = ENetMultiplayerPeer.new()
	peer.create_client(server_address, port)
	peer.host.dtls_client_setup(server_address, TLSOptions.client_unsafe())
	multiplayer.multiplayer_peer = peer


@rpc("authority", "call_remote", "reliable", 1)
func show_projects(list):
	for child in project_list.get_children():
		child.queue_free()
	for entry in list:
		var button = Button.new()
		button.text = entry.name
		button.focus_mode = Control.FOCUS_NONE
		button.pressed.connect(func():
			status.text = "Loading %s ..." % entry.name
			open_project.rpc_id(1, entry.id))
		project_list.add_child(button)
	status.text = ""
	show_screen("projects")


func player_left(id):
	say("%s left, %d connected" % [players.get(id, "Player %d" % id), multiplayer.get_peers().size()])
	players.erase(id)
	if project == 0:
		return
	if sim_host != null:
		sim_host.stop(id, "player left")
	for box in locks.keys():
		if locks[box] == id:
			set_lock.rpc(box, 0, objects[box].pos, objects[box].rot)
	save_boxes()
	if multiplayer.get_peers().is_empty():
		shut_down_when_empty()


func boxes_file():
	return DATA_FOLDER + "boxes/" + project_file + ".json"


func load_boxes():
	if not FileAccess.file_exists(boxes_file()):
		return
	var json = JSON.new()
	if json.parse(FileAccess.get_file_as_string(boxes_file())) != OK or not json.data is Array:
		say("%s is broken or empty, starting without boxes" % boxes_file())
		return
	for b in json.data:
		add_box(int(b.id), Vector3(b.size[0], b.size[1], b.size[2]), Vector3(b.pos[0], b.pos[1], b.pos[2]), b.rot)
		next_id = max(next_id, int(b.id) + 1)
	say("Loaded %d boxes" % objects.size())


func save_boxes():
	var list = []
	for id in objects:
		var o = objects[id]
		list.append({"id": id, "size": [o.size.x, o.size.y, o.size.z], "pos": [o.pos.x, o.pos.y, o.pos.z], "rot": o.rot})
	DirAccess.make_dir_recursive_absolute(DATA_FOLDER + "boxes")
	FileAccess.open(boxes_file(), FileAccess.WRITE).store_string(JSON.stringify(list, "\t"))


func join(mode):
	get_viewport().gui_release_focus()
	var old = multiplayer.multiplayer_peer
	if old is ENetMultiplayerPeer and old.get_connection_status() != MultiplayerPeer.CONNECTION_DISCONNECTED:
		if old.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED:
			status.text = "Already logged in"
		return
	var name = user_field.text.strip_edges()
	if mode == "login" and pass_field.text.is_empty() and session_token != "" and name.to_lower() == session_user.to_lower():
		join_with_token()
		return
	if name.is_empty() or pass_field.text.is_empty():
		status.text = "Enter a username and a password"
		return
	login_request = JSON.stringify({"mode": mode, "name": name, "password": pass_field.text}).to_utf8_buffer()
	using_token = false
	connect_main()


func join_with_token():
	login_request = JSON.stringify({"mode": "token", "token": session_token}).to_utf8_buffer()
	using_token = true
	connect_main()


func connect_main():
	login_error = ""
	var peer = ENetMultiplayerPeer.new()
	peer.create_client(server_address, PORT)
	peer.host.dtls_client_setup(server_address, TLSOptions.client_unsafe())
	multiplayer.multiplayer_peer = peer
	status.text = "Connecting ..."


func login_answer(id, bytes):
	var answer = bytes.get_string_from_utf8()
	if answer.begins_with("ok:"):
		save_session(answer.substr(3))
	if answer == "ok" or answer.begins_with("ok:"):
		multiplayer.complete_auth(id)
	else:
		if using_token:
			forget_session()
		login_error = answer
		status.text = answer
		multiplayer.multiplayer_peer.close.call_deferred()


func disconnected():
	if enter_port != 0:
		return
	status.text = login_error if login_error != "" else "Server disconnected"
	unload()
	show_screen("login")


func load_session():
	var config = ConfigFile.new()
	if config.load(SESSION_FILE) != OK:
		return false
	session_token = config.get_value("session", "token", "")
	session_user = config.get_value("session", "name", "")
	return session_token != "" and session_user != ""


func save_session(token):
	var ticket = JSON.parse_string(token)
	var body = JSON.parse_string(ticket.body) if ticket is Dictionary and ticket.get("body") is String else null
	if not body is Dictionary or not body.get("name") is String:
		return
	session_token = token
	session_user = body.name
	user_field.text = session_user
	var config = ConfigFile.new()
	config.set_value("session", "name", session_user)
	config.set_value("session", "token", session_token)
	config.save(SESSION_FILE)


func forget_session():
	session_token = ""
	session_user = ""
	if FileAccess.file_exists(SESSION_FILE):
		DirAccess.remove_absolute(SESSION_FILE)


func drop_connection():
	var old = multiplayer.multiplayer_peer
	enter_port = 0
	if old is ENetMultiplayerPeer:
		old.close()
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()


func log_out():
	get_viewport().gui_release_focus()
	forget_session()
	drop_connection()
	unload()
	pass_field.clear()
	login_error = ""
	status.text = "Logged out"
	show_screen("login")


func back_to_projects():
	get_viewport().gui_release_focus()
	if session_token == "":
		log_out()
		return
	drop_connection()
	unload()
	for child in project_list.get_children():
		child.queue_free()
	status.text = "Loading projects ..."
	show_screen("projects")
	login_request = JSON.stringify({"mode": "token", "token": session_token}).to_utf8_buffer()
	using_token = true
	login_error = ""
	enter_port = PORT
	enter_tries = 0
	switch_server(PORT)


func show_screen(screen):
	menu.visible = screen != "main"
	login_box.visible = screen == "login"
	projects_box.visible = screen == "projects"
	new_box.visible = screen == "new"
	main_ui.visible = screen == "main"
	if sim_client != null:
		sim_client.set_view_active(screen == "main")
	if screen == "login":
		user_field.grab_focus()


func unload():
	stop_placing()
	selected = 0
	drag_mode = ""
	if sim_client != null:
		sim_client.clear()
	for id in objects.keys():
		remove_box(id)
	locks.clear()
	for child in building.get_children():
		child.queue_free()
	level_nodes.clear()
	ceilings.clear()
	floors.clear()
	obstacles.clear()
	levels = [0.0]
	data = {}
	scale_label.text = "Log in to load the building"


@rpc("authority", "call_remote", "reliable", 1)
func load_project(bytes, size):
	unload()
	var error = load_building(bytes.decompress(size, FileAccess.COMPRESSION_ZSTD).get_string_from_utf8())
	if error != "":
		scale_label.text = error
		return
	build_building()
	floor_box.max_value = levels.size()
	floor_box.set_value_no_signal(levels.size())
	show_floors(levels.size())
	scale_label.text = scale_text()
	place_camera()
	if sim_client != null:
		sim_client.on_building_loaded()
	scale_label.text = user_field.text.strip_edges() + "    " + scale_label.text
	show_screen("main")


func me():
	return multiplayer.get_unique_id()


func held_by_other(id):
	return locks.get(id, 0) not in [0, me()]


func valid(size, pos, rot):
	return size.clamp(Vector3.ONE * 0.05, Vector3.ONE * 20) == size and pos.is_finite() and is_finite(rot) and fits(size, pos, rot)


func holds(id):
	return objects.has(id) and locks.get(id, 0) == multiplayer.get_remote_sender_id()


func sync_box():
	if not objects.has(selected):
		return
	var o = objects[selected]
	var now = Time.get_ticks_msec()
	if dirty and now - last_send >= SEND_INTERVAL:
		request_move.rpc_id(1, selected, o.pos, o.rot)
		last_send = now
		dirty = false
		settled = false
	elif not dirty and not settled and now - last_send >= SETTLE_DELAY:
		request_settle.rpc_id(1, selected, o.pos, o.rot)
		settled = true


@rpc("any_peer", "call_remote", "reliable", 1)
func request_add(size: Vector3, pos: Vector3, rot: float):
	if not valid(size, pos, rot):
		return
	add_object.rpc(next_id, size, pos, rot, multiplayer.get_remote_sender_id())
	next_id += 1
	save_boxes()


@rpc("any_peer", "call_remote", "reliable", 1)
func request_lock(id: int):
	if objects.has(id):
		var holder = locks.get(id, 0)
		set_lock.rpc(id, multiplayer.get_remote_sender_id() if holder == 0 else holder, objects[id].pos, objects[id].rot)


@rpc("any_peer", "call_remote", "reliable", 1)
func release(id: int, pos: Vector3, rot: float):
	if holds(id):
		if valid(objects[id].size, pos, rot):
			place(id, pos, rot)
		set_lock.rpc(id, 0, objects[id].pos, objects[id].rot)
		save_boxes()


@rpc("any_peer", "call_remote", "unreliable_ordered", 1)
func request_move(id: int, pos: Vector3, rot: float):
	if holds(id) and valid(objects[id].size, pos, rot):
		set_box_fast.rpc(id, pos, rot)


@rpc("any_peer", "call_remote", "reliable", 1)
func request_settle(id: int, pos: Vector3, rot: float):
	if not holds(id):
		return
	if valid(objects[id].size, pos, rot):
		set_box.rpc(id, pos, rot)
	else:
		fix_box.rpc_id(multiplayer.get_remote_sender_id(), id, objects[id].pos, objects[id].rot)


@rpc("any_peer", "call_remote", "reliable", 1)
func request_remove(id: int):
	if holds(id):
		remove_object.rpc(id)
		save_boxes()


@rpc("authority", "call_local", "reliable", 1)
func add_object(id, size, pos, rot, holder):
	add_box(id, size, pos, rot)
	if holder != 0:
		locks[id] = holder
	color_box(id)
	if holder == me():
		select(id)


@rpc("authority", "call_local", "reliable", 1)
func set_lock(id, holder, pos, rot):
	if not objects.has(id):
		return
	if holder == 0:
		locks.erase(id)
	else:
		locks[id] = holder
	if holder != me():
		place(id, pos, rot)
	if held_by_other(id) and selected == id:
		selected = 0
		dirty = false
		settled = true
		drag_mode = ""
		update_info("Box %d is already taken by player %d" % [id, holder])
	color_box(id)


@rpc("authority", "call_local", "reliable", 1)
func set_box(id, pos, rot):
	if objects.has(id) and locks.get(id, 0) != me():
		place(id, pos, rot)


@rpc("authority", "call_local", "unreliable_ordered", 1)
func set_box_fast(id, pos, rot):
	if objects.has(id) and locks.get(id, 0) != me():
		place(id, pos, rot)


@rpc("authority", "call_remote", "reliable", 1)
func fix_box(id, pos, rot):
	if objects.has(id):
		place(id, pos, rot)
		update_info("Box %d was moved back: the server says it does not fit there" % id)


@rpc("authority", "call_local", "reliable", 1)
func remove_object(id):
	if objects.has(id):
		remove_box(id)


@rpc("any_peer", "call_remote", "reliable", 2)
func sim_start(options: Dictionary):
	if sim_host != null and players.has(multiplayer.get_remote_sender_id()):
		sim_host.start(multiplayer.get_remote_sender_id(), options)


@rpc("any_peer", "call_remote", "reliable", 2)
func sim_command(command: String, payload: Dictionary):
	if sim_host != null and players.has(multiplayer.get_remote_sender_id()):
		sim_host.command(multiplayer.get_remote_sender_id(), command, payload)


@rpc("authority", "call_remote", "reliable", 2)
func sim_event(info: Dictionary):
	if sim_client != null:
		sim_client.on_event(info)


@rpc("authority", "call_remote", "unreliable_ordered", 3)
func sim_frame(stats: Dictionary, agents: PackedFloat32Array):
	if sim_client != null:
		sim_client.on_frame(stats, agents)


func make_sim_ui(rows):
	var sim_row = HBoxContainer.new()
	rows.add_child(sim_row)
	var label = Label.new()
	label.text = "Agents"
	sim_row.add_child(label)
	sim_agents.min_value = 1
	sim_agents.max_value = 64
	sim_agents.step = 1
	sim_agents.value = 12
	sim_agents.custom_minimum_size.x = 80
	sim_row.add_child(sim_agents)
	sim_pause.text = "Pause"
	for action in [["Run on server", run_sim_pressed], ["Pause", toggle_sim_pause], ["Reset", func(): sim_client.command("reset")],
			["Stop", func(): sim_client.command("stop")]]:
		var button = sim_pause if action[0] == "Pause" else Button.new()
		button.text = action[0]
		button.focus_mode = Control.FOCUS_NONE
		button.pressed.connect(action[1])
		sim_row.add_child(button)
	rows.add_child(sim_label)
	update_sim_ui()


func run_sim_pressed():
	get_viewport().gui_release_focus()
	sim_agents.apply()
	sim_client.start({"agents": int(sim_agents.value), "drill": true})


func toggle_sim_pause():
	var paused = sim_client.stats.get("paused", false)
	sim_client.command("resume" if paused else "pause")


func update_sim_ui():
	if sim_client == null:
		return
	sim_label.text = sim_client.status_text()
	sim_pause.text = "Resume" if sim_client.stats.get("paused", false) else "Pause"


func add_lights():
	var light = DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-50, 30, 0)
	add_child(light)
	for rot in [Vector3(-50, 210, 0), Vector3(-30, 120, 0), Vector3(-30, -60, 0), Vector3(60, 0, 0)]:
		var fill = DirectionalLight3D.new()
		fill.rotation_degrees = rot
		fill.light_energy = 0.5
		add_child(fill)
	var env = Environment.new()
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(1, 1, 1)
	env.ambient_light_energy = 0.4
	var world_env = WorldEnvironment.new()
	world_env.environment = env
	add_child(world_env)




func load_building(text):                # will return an error if something went wrong
	var parsed = JSON.parse_string(text)
	if parsed == null:
		return "The server sent a broken building file"
	data = parsed
	for apt in data.apartments:
		for kind in BLOCKING:
			for piece in apt.get(kind, []):
				add_obstacle(kind, piece)
	find_levels()
	return ""


func plan(points):
	var pts = PackedVector2Array()
	for p in points:
		pts.append(Vector2(p[0], p[1]))
	return pts


func add_obstacle(kind, piece):
	var poly = plan(piece[0])
	if poly.size() < 3:
		return
	var rect = Rect2(poly[0], Vector2.ZERO)
	for p in poly:
		rect = rect.expand(p)
	var holes = []
	for hole in piece[3]:
		holes.append(plan(hole))
	obstacles.append({"type": BLOCKING[kind], "kind": kind, "poly": poly, "holes": holes, "rect": rect,
		"y0": piece[1], "y1": piece[1] + piece[2]})



func find_levels():
	var heights = []
	for o in obstacles:
		if o.kind == "floors":
			heights.append(o.y1)
	heights.sort()
	levels = []
	for h in heights:
		if levels.is_empty() or h > levels[-1] + 1.5:
			levels.append(h)
	if levels.is_empty():
		levels = [0.0]



func scale_text():
	var walls = []
	var doors = []
	for o in obstacles:
		if o.kind == "walls":
			walls.append(o.y1 - o.y0)
		elif o.kind == "doors":
			doors.append(o.y1 - o.y0)
	var parts = ["1 unit = 1 m", "%d floor(s)" % levels.size()]
	if levels.size() > 1:
		parts.append("floor to floor %.2f m" % (levels[1] - levels[0]))
	if not walls.is_empty():
		parts.append("tallest wall piece %.2f m" % walls.max())
	if not doors.is_empty():
		doors.sort()
		parts.append("typical door %.2f m" % doors[doors.size() / 2])
	return "Scale: " + ", ".join(parts)


func make_piece(piece):
	var shape = prism(piece[0], piece[1], piece[2])
	if piece[3].is_empty():
		return shape
	var combiner = CSGCombiner3D.new()          # piece with holes, cuts them out
	combiner.add_child(shape)
	for hole in piece[3]:
		var cut = prism(hole, piece[1] - 0.02, piece[2] + 0.04)
		cut.operation = CSGShape3D.OPERATION_SUBTRACTION
		combiner.add_child(cut)
	return combiner


func prism(points, elevation, height): #draws everything
	var c = CSGPolygon3D.new()
	c.polygon = plan(points)
	c.depth = height
	c.rotation_degrees.x = 90      
	c.position.y = elevation
	return c


func build_building():
	for i in levels.size():
		var level = Node3D.new()
		level_nodes.append(level)
		floors.append(Node3D.new())
		ceilings.append(Node3D.new())
		level.add_child(floors[i])
		level.add_child(ceilings[i])
		building.add_child(level)
	for kind in COLORS:
		var mat = StandardMaterial3D.new()
		mat.albedo_color = COLORS[kind]
		if kind == "windows":
			mat.albedo_color = Color(0.62, 0.82, 0.95, 0.3)
			mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		for apt in data.apartments:
			for piece in apt.get(kind, []):
				var node = make_piece(piece)
				node.material_override = mat
				if kind == "windows":
					node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				var i = level_of(piece[1] + piece[2]) if kind == "floors" else level_of(piece[1] + piece[2] / 2)
				var parent = ceilings[i] if kind == "ceilings" else floors[i] if kind == "floors" else level_nodes[i]
				parent.add_child(node)


func show_floors(value):
	get_viewport().gui_release_focus()
	for i in level_nodes.size():
		level_nodes[i].visible = i < value
		ceilings[i].visible = i < value - 1
	for id in objects:
		show_box(id)
	if objects.has(selected) and not objects[selected].node.visible:
		select(0)
	if placing:
		move_ghost(get_viewport().get_mouse_position())
	if sim_client != null:
		sim_client.on_main_floor_changed(int(value) - 1)
	update_info()


func show_box(id):
	var o = objects[id]
	o.node.visible = level_of(o.pos.y - o.size.y / 2) < floor_box.value



func box_y(size, level):                 # y of the box centre when it stands on that floor
	return levels[level] + size.y / 2


func level_of(bottom):                   # the floor at or just below height bottom
	var level = 0
	for i in levels.size():
		if levels[i] <= bottom + 0.01:
			level = i
	return level


func blocks_height(o, y0, y1):           
	if o.type == DOOR:                   
		return y1 > o.y1 + 0.02 and y0 < o.y1
	if o.type == SLAB:                   # a floor or ceiling only blocks a box poking up into it
		return o.y0 > y0 + 0.3 and o.y0 < y1 - 0.02      
	return y1 - 0.02 > o.y0 and y0 + 0.02 < o.y1


func polygon_area(poly):
	var a = 0.0
	for i in poly.size():
		a += poly[i].cross(poly[(i + 1) % poly.size()])
	return abs(a) / 2


func overlaps(box_poly, o):
	var parts = Geometry2D.intersect_polygons(box_poly, o.poly)
	for hole in o.holes:                 # inside a hole of the piece 
		var left = []
		for part in parts:
			left.append_array(Geometry2D.clip_polygons(part, hole))
		parts = left
	for part in parts:
		if polygon_area(part) > 0.0005:
			return true
	return false



func footprint(size, pos, rot):
	var half = Vector2(size.x, size.z) / 2 - Vector2(0.01, 0.01)   # may touch a wall
	var c = Vector2(pos.x, pos.z)
	var poly = PackedVector2Array()
	for corner in [Vector2(-half.x, -half.y), Vector2(half.x, -half.y), half, Vector2(-half.x, half.y)]:
		poly.append(c + corner.rotated(-rot))  
	return poly


func fits(size, pos, rot):
	var y0 = pos.y - size.y / 2
	var y1 = pos.y + size.y / 2
	if y0 < levels[0] - 0.01:            
		return false
	var box_poly = footprint(size, pos, rot)
	var rect = Rect2(box_poly[0], Vector2.ZERO)
	for p in box_poly:
		rect = rect.expand(p)
	for o in obstacles:
		if o.rect.intersects(rect) and blocks_height(o, y0, y1) and overlaps(box_poly, o):
			return false
	return true



func add_box(id, size, pos, rot):
	var node = MeshInstance3D.new()
	node.mesh = BoxMesh.new()
	node.mesh.size = size
	var mat = StandardMaterial3D.new()
	node.material_override = mat
	node.position = pos
	node.rotation.y = rot
	boxes.add_child(node)
	objects[id] = {"size": size, "pos": pos, "rot": rot, "node": node, "mat": mat}
	show_box(id)


func remove_box(id):
	objects[id].node.queue_free()
	objects.erase(id)
	locks.erase(id)
	if selected == id:
		selected = 0
		drag_mode = ""
	update_info()


func move_box(id, pos):
	objects[id].pos = pos
	objects[id].node.position = pos
	show_box(id)
	dirty = true
	update_info()


func place(id, pos, rot):
	objects[id].pos = pos
	objects[id].rot = rot
	objects[id].node.position = pos
	objects[id].node.rotation.y = rot
	show_box(id)
	update_info()


func select(id):
	if id == selected:
		return
	var old = selected
	selected = id
	if objects.has(old):
		release.rpc_id(1, old, objects[old].pos, objects[old].rot)
		dirty = false
		settled = true
		color_box(old)
	if objects.has(id):
		request_lock.rpc_id(1, id)
		color_box(id)
	update_info()


func color_box(id):
	objects[id].mat.albedo_color = BOX_SELECTED if id == selected else BOX_LOCKED if held_by_other(id) else BOX_COLOR


func update_info(message = ""):
	if message != "":
		info.text = message
	elif placing:
		info.text = "Click where the new box should go on floor %d    Hold R: turn it    Esc: cancel" % floor_box.value
	elif not objects.has(selected):
		info.text = "Click a box to select it"
	else:
		var o = objects[selected]
		var bottom = o.pos.y - o.size.y / 2
		var level = level_of(bottom)
		info.text = "Box %d: %.2f x %.2f x %.2f m, floor %d of %d, %.2f m above it, turned %d°    W/S: floor    Shift+W/S: 1 cm    R: turn    Delete: remove" % [
			selected, o.size.x, o.size.y, o.size.z, level + 1, levels.size(), max(bottom - levels[level], 0.0),
			posmod(roundi(rad_to_deg(o.rot)), 360)]


#moves box along all levels
func change_floor(dir):
	var o = objects[selected]
	var level = level_of(o.pos.y - o.size.y / 2) + dir
	if level < 0 or level >= floor_box.value:
		return
	var pos = Vector3(o.pos.x, box_y(o.size, level), o.pos.z)
	if fits(o.size, pos, o.rot):
		move_box(selected, pos)
	else:
		update_info("Box %d does not fit on floor %d at this spot: drag it somewhere else first" % [selected, level + 1])


#small 1cm step limited to the current level
func nudge(dir):
	var o = objects[selected]
	var bottom = o.pos.y - o.size.y / 2
	var new_bottom = max(bottom + dir * FINE_STEP, levels[level_of(bottom)])
	if is_equal_approx(new_bottom, bottom):
		update_info("Box %d already stands on the floor" % selected)
		return
	var pos = Vector3(o.pos.x, new_bottom + o.size.y / 2, o.pos.z)
	if fits(o.size, pos, o.rot):
		move_box(selected, pos)
	else:
		update_info("Box %d cannot go %s here: something is in the way" % [selected, "higher" if dir > 0 else "lower"])


# box rotation (TODO: rot in both directions)
func turn(delta):
	var step = deg_to_rad(TURN_SPEED) * delta * (-1.0 if Input.is_key_pressed(KEY_SHIFT) else 1.0)
	if placing:
		ghost.rotation.y += step
		move_ghost(get_viewport().get_mouse_position())
	elif objects.has(selected):
		var o = objects[selected]
		if fits(o.size, o.pos, o.rot + step):
			o.rot += step
			o.node.rotation.y = o.rot
			dirty = true
			update_info()
		else:
			update_info("Box %d cannot turn further here: it would hit something" % selected)



#box selection with mouse
func box_under_mouse(mouse):            
	var from = cam.project_ray_origin(mouse)
	var dir = cam.project_ray_normal(mouse)
	var best = 0
	var best_dist = INF
	for id in objects:
		var o = objects[id]
		if not o.node.visible:
			continue
		var local_from = (from - o.pos).rotated(Vector3.UP, -o.rot)
		var hit = AABB(-o.size / 2, o.size).intersects_ray(local_from, dir.rotated(Vector3.UP, -o.rot))
		if hit != null and local_from.distance_to(hit) < best_dist:
			best = id
			best_dist = local_from.distance_to(hit)
	return best

#where the mouse ray crosses the horizontal plane at height y
func mouse_on_plane(mouse, y):           
	return Plane(Vector3.UP, y).intersects_ray(cam.project_ray_origin(mouse), cam.project_ray_normal(mouse))


#drag the object, when hitting and obstacle it moves only when the mouse is free again
func drag_to(mouse):
	var o = objects[selected]
	var here = o.pos
	var p = mouse_on_plane(mouse, here.y)
	if p == null:
		return
	var want = Vector3(p.x + grab_offset.x, here.y, p.z + grab_offset.z)
	for pos in [want, Vector3(want.x, here.y, here.z), Vector3(here.x, here.y, want.z)]:
		if pos != here and fits(o.size, pos, o.rot):
			move_box(selected, pos)
			return


func add_box_pressed():
	get_viewport().gui_release_focus()
	for box in size_boxes:
		box.apply()
	ghost.mesh.size = Vector3(size_boxes[0].value, size_boxes[1].value, size_boxes[2].value)
	placing = true
	update_info()


func stop_placing():
	placing = false
	ghost.visible = false
	update_info()

#on the highest shown floor, under the mouse
func placing_position(mouse):     
	var top = levels[int(floor_box.value) - 1]
	var p = mouse_on_plane(mouse, top)
	return null if p == null else Vector3(p.x, top + ghost.mesh.size.y / 2, p.z)


func move_ghost(mouse):
	var pos = placing_position(mouse)
	ghost.visible = pos != null
	if pos != null:
		ghost.position = pos
		ghost.material_override.albedo_color = GHOST_OK if fits(ghost.mesh.size, pos, ghost.rotation.y) else GHOST_BAD


func place_box(mouse):
	var pos = placing_position(mouse)
	if pos == null or not fits(ghost.mesh.size, pos, ghost.rotation.y):
		return                           
	stop_placing()
	request_add.rpc_id(1, ghost.mesh.size, pos, ghost.rotation.y)


func building_area() -> Rect2:
	var area = Rect2(-5, -5, 10, 10) if obstacles.is_empty() else obstacles[0].rect
	for o in obstacles:
		area = area.merge(o.rect)
	return area


func place_camera():
	cam.set_home(building_area(), levels[-1])
	cam.reset_view()


func make_ui():
	var ui = CanvasLayer.new()
	add_child(ui)
	var rows = main_ui
	rows.position = Vector2(10, 10)
	ui.add_child(rows)
	var session_row = HBoxContainer.new()
	rows.add_child(session_row)
	for action in [["Back to projects", back_to_projects], ["Log out", log_out]]:
		var button = Button.new()
		button.text = action[0]
		button.focus_mode = Control.FOCUS_NONE
		button.pressed.connect(action[1])
		session_row.add_child(button)
	rows.add_child(scale_label)

	var floor_row = HBoxContainer.new()
	rows.add_child(floor_row)
	var floor_label = Label.new()
	floor_label.text = "Floors shown"
	floor_row.add_child(floor_label)
	floor_box.min_value = 1
	floor_box.step = 1
	floor_box.custom_minimum_size.x = 80
	floor_box.value_changed.connect(show_floors)
	floor_row.add_child(floor_box)

	var add_row = HBoxContainer.new()
	rows.add_child(add_row)
	for axis in ["Width (X)", "Height (Y)", "Depth (Z)"]:
		var label = Label.new()
		label.text = axis
		add_row.add_child(label)
		var box = SpinBox.new()
		box.min_value = 0.05
		box.max_value = 20
		box.step = 0.01
		box.value = 1
		box.suffix = "m"
		box.custom_minimum_size.x = 100
		add_row.add_child(box)
		size_boxes.append(box)
	var add_button = Button.new()
	add_button.text = "Add box"
	add_button.focus_mode = Control.FOCUS_NONE
	add_button.pressed.connect(add_box_pressed)
	add_row.add_child(add_button)

	rows.add_child(info)
	make_sim_ui(rows)

	menu.set_anchors_preset(Control.PRESET_FULL_RECT)
	ui.add_child(menu)
	var background = ColorRect.new()
	background.color = Color(0.13, 0.15, 0.19)
	background.set_anchors_preset(Control.PRESET_FULL_RECT)
	menu.add_child(background)
	var center = CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	menu.add_child(center)
	var column = VBoxContainer.new()
	column.custom_minimum_size.x = 260
	center.add_child(column)

	column.add_child(login_box)
	user_field.placeholder_text = "Username"
	user_field.text_submitted.connect(func(_text): pass_field.grab_focus())
	login_box.add_child(user_field)
	pass_field.placeholder_text = "Password"
	pass_field.secret = true
	pass_field.text_submitted.connect(func(_text): join("login"))
	login_box.add_child(pass_field)
	var buttons = HBoxContainer.new()
	login_box.add_child(buttons)
	for mode in ["login", "register"]:
		var button = Button.new()
		button.text = mode.capitalize()
		button.focus_mode = Control.FOCUS_NONE
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.pressed.connect(join.bind(mode))
		buttons.add_child(button)

	column.add_child(projects_box)
	projects_box.add_child(project_list)
	var add_project = Button.new()
	add_project.text = "Add project"
	add_project.focus_mode = Control.FOCUS_NONE
	add_project.pressed.connect(func(): request_users.rpc_id(1))
	projects_box.add_child(add_project)
	var log_out_button = Button.new()
	log_out_button.text = "Log out"
	log_out_button.focus_mode = Control.FOCUS_NONE
	log_out_button.pressed.connect(log_out)
	projects_box.add_child(log_out_button)

	column.add_child(new_box)
	title_field.placeholder_text = "Project name"
	new_box.add_child(title_field)
	var scroll = ScrollContainer.new()
	scroll.custom_minimum_size.y = 200
	user_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(user_list)
	new_box.add_child(scroll)
	var new_buttons = HBoxContainer.new()
	new_box.add_child(new_buttons)
	for action in [["Create", create_pressed], ["Back", show_screen.bind("projects")]]:
		var button = Button.new()
		button.text = action[0]
		button.focus_mode = Control.FOCUS_NONE
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.pressed.connect(action[1])
		new_buttons.add_child(button)

	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(status)
	show_screen("login")

#input
func _unhandled_input(event):
	if menu.visible:
		return
	if placing and handle_placing(event):
		return
	if event is InputEventMouseButton:
		match event.button_index:
			MOUSE_BUTTON_LEFT:
				get_viewport().gui_release_focus()
				if event.pressed and sim_client != null and sim_client.is_placing_agent():
					sim_client.handle_input(event)
					return
				var id = box_under_mouse(event.position) if event.pressed else 0
				if id != 0 and held_by_other(id):
					update_info("Box %d is being moved by player %d" % [id, locks[id]])
				elif id != 0:
					select(id)
					var p = mouse_on_plane(event.position, objects[id].pos.y)
					grab_offset = objects[id].pos - p if p != null else Vector3.ZERO
					drag_mode = "box"
				elif event.pressed:
					select(0)
					if sim_client != null:
						sim_client.handle_input(event)
				else:
					drag_mode = ""
				return
			MOUSE_BUTTON_MIDDLE:
				if sim_client != null:
					sim_client.handle_input(event)
				return
	elif event is InputEventMouseMotion:
		if drag_mode == "box":
			drag_to(event.position)
	elif event is InputEventKey and event.pressed:
		if get_viewport().gui_get_focus_owner() != null:
			return
		if event.physical_keycode in [KEY_W, KEY_S] and objects.has(selected):
			var dir = 1 if event.physical_keycode == KEY_W else -1
			if event.shift_pressed:
				nudge(dir)                   # holding the keys repeats the small step
			elif not event.echo:
				change_floor(dir)            # one floor per press
			return
		if event.keycode == KEY_DELETE and objects.has(selected):
			request_remove.rpc_id(1, selected)
			return
		if event.keycode == KEY_R and (placing or objects.has(selected)):
			return
		if event.keycode == KEY_C and not event.echo and not ceilings.is_empty():
			var on = not ceilings[0].visible
			for c in ceilings:
				c.visible = on
			return
		if sim_client != null:
			sim_client.handle_input(event)


func handle_placing(event):
	if event is InputEventMouseMotion:
		move_ghost(event.position)
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		get_viewport().gui_release_focus()
		place_box(event.position)
		return true
	elif event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		stop_placing()
		return true
	return false


func _process(delta):
	sync_box()
	if sim_client != null and sim_client.running():
		update_sim_ui()
	cam.block_ws = objects.has(selected)
	if get_viewport().gui_get_focus_owner() != null:     # typing in a field
		return
	if Input.is_physical_key_pressed(KEY_R) and (placing or objects.has(selected)):
		turn(delta)
