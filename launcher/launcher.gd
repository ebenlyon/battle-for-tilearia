extends Control
## Battle for Tilearia launcher.
## Checks the latest GitHub release, updates itself, downloads and installs the
## newest game build, then starts the game.

const REPO := "ebenlyon/battle-for-tilearia"
const MANIFEST_URL := "https://github.com/" + REPO + "/releases/latest/download/latest.json"
const SITE_URL := "https://ebenlyon.github.io/battle-for-tilearia/"
const GAME_EXE := "BattleForTilearia.exe"

var launcher_version := "0.0.0"
var manifest: Dictionary = {}
var installed: Dictionary = {}

var http: HTTPRequest
var status_label: Label
var version_label: Label
var progress: ProgressBar
var notes: RichTextLabel
var play_button: Button
var retry_button: Button
var downloading := false
var last_error := ""


func _ready() -> void:
	launcher_version = FileAccess.get_file_as_string("res://version.txt").strip_edges()
	if launcher_version == "":
		launcher_version = "0.0.0"
	_build_ui()
	_cleanup_old_launcher()
	installed = _read_json(_installed_path())
	_refresh_version_label()
	http = HTTPRequest.new()
	http.use_threads = true
	http.max_redirects = 10
	http.timeout = 30.0
	http.download_chunk_size = 262144
	add_child(http)
	if "--check-only" in OS.get_cmdline_user_args():
		return
	_check_for_updates()


# ---------------------------------------------------------------- paths

func _install_root() -> String:
	return OS.get_user_data_dir().path_join("game")


func _installed_path() -> String:
	return OS.get_user_data_dir().path_join("installed.json")


func _game_exe_path() -> String:
	return _install_root().path_join(GAME_EXE)


func _is_exported() -> bool:
	return OS.has_feature("template")


# ---------------------------------------------------------------- UI

func _build_ui() -> void:
	var bg := ColorRect.new()
	bg.color = Color("15121b")
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	var left := ColorRect.new()
	left.color = Color(0.73, 0.64, 0.79, 0.18)
	left.position = Vector2(0, 0)
	left.size = Vector2(410, 6)
	add_child(left)
	var right := ColorRect.new()
	right.color = Color(0.36, 0.62, 0.23, 0.35)
	right.position = Vector2(410, 0)
	right.size = Vector2(410, 6)
	add_child(right)

	var title := Label.new()
	title.text = "BATTLE FOR TILEARIA"
	title.add_theme_font_size_override("font_size", 34)
	title.add_theme_color_override("font_color", Color("e7d6f7"))
	title.position = Vector2(32, 26)
	add_child(title)

	var sub := Label.new()
	sub.text = "The Lavender Queen  vs  The Briared Flowers"
	sub.add_theme_color_override("font_color", Color("b3a9c0"))
	sub.position = Vector2(34, 74)
	add_child(sub)

	notes = RichTextLabel.new()
	notes.position = Vector2(32, 110)
	notes.size = Vector2(756, 250)
	notes.bbcode_enabled = true
	notes.scroll_following = false
	notes.add_theme_color_override("default_color", Color("d9d0e3"))
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color("201b29")
	sb.set_corner_radius_all(10)
	sb.content_margin_left = 14
	sb.content_margin_right = 14
	sb.content_margin_top = 10
	sb.content_margin_bottom = 10
	notes.add_theme_stylebox_override("normal", sb)
	notes.text = "Checking for updates…"
	add_child(notes)

	status_label = Label.new()
	status_label.position = Vector2(32, 376)
	status_label.size = Vector2(756, 24)
	status_label.add_theme_color_override("font_color", Color("ece6f2"))
	add_child(status_label)

	progress = ProgressBar.new()
	progress.position = Vector2(32, 404)
	progress.size = Vector2(756, 18)
	progress.min_value = 0
	progress.max_value = 100
	progress.show_percentage = false
	add_child(progress)

	play_button = Button.new()
	play_button.text = "PLAY"
	play_button.position = Vector2(600, 440)
	play_button.size = Vector2(188, 52)
	play_button.add_theme_font_size_override("font_size", 22)
	play_button.disabled = true
	play_button.pressed.connect(_on_play)
	add_child(play_button)

	retry_button = Button.new()
	retry_button.text = "Check again"
	retry_button.position = Vector2(470, 448)
	retry_button.size = Vector2(118, 36)
	retry_button.visible = false
	retry_button.pressed.connect(func(): retry_button.visible = false; _check_for_updates())
	add_child(retry_button)

	var site := Button.new()
	site.text = "Website"
	site.position = Vector2(32, 448)
	site.size = Vector2(100, 36)
	site.pressed.connect(func(): OS.shell_open(SITE_URL))
	add_child(site)

	var folder := Button.new()
	folder.text = "Game folder"
	folder.position = Vector2(142, 448)
	folder.size = Vector2(110, 36)
	folder.pressed.connect(func():
		DirAccess.make_dir_recursive_absolute(_install_root())
		OS.shell_open(_install_root()))
	add_child(folder)

	version_label = Label.new()
	version_label.position = Vector2(264, 456)
	version_label.add_theme_color_override("font_color", Color("8e849c"))
	version_label.add_theme_font_size_override("font_size", 12)
	add_child(version_label)


func _refresh_version_label() -> void:
	var gv: String = installed.get("version", "none")
	version_label.text = "Launcher %s  ·  Game %s" % [launcher_version, gv]


func _set_status(t: String) -> void:
	status_label.text = t


func _process(_delta: float) -> void:
	if downloading and http != null:
		var total := http.get_body_size()
		var got := http.get_downloaded_bytes()
		if total > 0:
			progress.value = 100.0 * got / total
			_set_status("Downloading… %.1f / %.1f MB" % [got / 1048576.0, total / 1048576.0])


# ---------------------------------------------------------------- update flow

func _check_for_updates() -> void:
	_set_status("Checking for updates…")
	progress.value = 0
	var res = await _fetch_text(MANIFEST_URL)
	if res == null:
		_offline("Couldn't reach GitHub.")
		return
	var parsed = JSON.parse_string(res)
	if typeof(parsed) != TYPE_DICTIONARY:
		_offline("The update information was unreadable.")
		return
	manifest = parsed
	notes.text = "[b]Version %s[/b]\n\n%s" % [manifest.get("version", "?"), manifest.get("notes", "")]

	# 1. Update the launcher itself first.
	var lv: String = manifest.get("launcher_version", launcher_version)
	if _is_exported() and _version_newer(lv, launcher_version) and manifest.has("launcher_url"):
		await _self_update(manifest["launcher_url"], manifest.get("launcher_sha256", ""))
		return

	# 2. Update the game.
	var want: String = manifest.get("version", "")
	var have: String = installed.get("version", "")
	if want != "" and (want != have or not FileAccess.file_exists(_game_exe_path())):
		var ok := await _install_game(manifest["game_url"], manifest.get("game_sha256", ""), want)
		if not ok:
			_offline("The download failed: %s." % last_error)
			return
	_ready_to_play()


func _offline(reason: String) -> void:
	retry_button.visible = true
	if FileAccess.file_exists(_game_exe_path()):
		_set_status(reason + " You can still play version %s." % installed.get("version", "?"))
		play_button.disabled = false
	else:
		_set_status(reason + " Check your connection and try again.")
		play_button.disabled = true


func _ready_to_play() -> void:
	progress.value = 100
	_set_status("Up to date. Ready to play.")
	play_button.disabled = false
	_refresh_version_label()


func _install_game(url: String, sha: String, version: String) -> bool:
	DirAccess.make_dir_recursive_absolute(OS.get_user_data_dir())
	var zip_path := OS.get_user_data_dir().path_join("download.zip")
	var ok := false
	for attempt in 3:
		ok = await _download(url, zip_path)
		if ok:
			break
		_set_status("%s Retrying (%d of 3)…" % [last_error, attempt + 2])
		await get_tree().create_timer(2.0).timeout
	if not ok:
		return false
	if sha != "" and FileAccess.get_sha256(zip_path) != sha:
		last_error = "the file arrived damaged"
		return false
	_set_status("Installing version %s…" % version)
	await get_tree().process_frame
	var tmp_dir := OS.get_user_data_dir().path_join("game_new")
	_remove_dir(tmp_dir)
	if not _unzip(zip_path, tmp_dir):
		last_error = "couldn't unpack it"
		return false
	var old_dir := OS.get_user_data_dir().path_join("game_old")
	_remove_dir(old_dir)
	if DirAccess.dir_exists_absolute(_install_root()):
		if DirAccess.rename_absolute(_install_root(), old_dir) != OK:
			last_error = "the old version is still in use. Close the game and press Retry"
			return false
	if DirAccess.rename_absolute(tmp_dir, _install_root()) != OK:
		last_error = "couldn't move the new version into place"
		return false
	_remove_dir(old_dir)
	DirAccess.remove_absolute(zip_path)
	installed = {"version": version}
	var f := FileAccess.open(_installed_path(), FileAccess.WRITE)
	f.store_string(JSON.stringify(installed))
	f.close()
	return true


func _self_update(url: String, sha: String) -> void:
	_set_status("Updating the launcher…")
	var exe := OS.get_executable_path()
	var new_path := exe + ".new"
	var ok := await _download(url, new_path)
	if not ok or (sha != "" and FileAccess.get_sha256(new_path) != sha):
		DirAccess.remove_absolute(new_path)
		_set_status("Launcher update failed. Continuing with this version.")
		# Skip the launcher update this time and still update the game.
		manifest.erase("launcher_url")
		launcher_version = manifest.get("launcher_version", launcher_version)
		_check_for_updates()
		return
	var old_path := exe + ".old"
	DirAccess.remove_absolute(old_path)
	# Windows lets a running .exe be renamed but not overwritten.
	DirAccess.rename_absolute(exe, old_path)
	DirAccess.rename_absolute(new_path, exe)
	OS.create_process(exe, [])
	get_tree().quit()


func _cleanup_old_launcher() -> void:
	if _is_exported():
		var old_path := OS.get_executable_path() + ".old"
		if FileAccess.file_exists(old_path):
			DirAccess.remove_absolute(old_path)


func _on_play() -> void:
	var exe := _game_exe_path()
	if not FileAccess.file_exists(exe):
		_set_status("The game isn't installed yet.")
		return
	var pid := OS.create_process(exe, [])
	if pid <= 0:
		_set_status("Couldn't start the game.")
		return
	_set_status("Starting the game…")
	await get_tree().create_timer(1.5).timeout
	get_tree().quit()


# ---------------------------------------------------------------- helpers

func _fetch_text(url: String):
	http.timeout = 30.0
	http.download_file = ""
	var err := http.request(url, ["User-Agent: TileariaLauncher", "Cache-Control: no-cache"])
	if err != OK:
		return null
	var result: Array = await http.request_completed
	if result[0] != HTTPRequest.RESULT_SUCCESS or result[1] != 200:
		return null
	return (result[3] as PackedByteArray).get_string_from_utf8()


## Downloads a big file. There is no overall time limit, so slow connections still finish.
func _download(url: String, path: String) -> bool:
	DirAccess.remove_absolute(path)
	http.timeout = 0.0
	http.download_file = path
	downloading = true
	var err := http.request(url, ["User-Agent: TileariaLauncher"])
	if err != OK:
		downloading = false
		http.download_file = ""
		last_error = "couldn't start the download (error %d)" % err
		return false
	var result: Array = await http.request_completed
	downloading = false
	http.download_file = ""
	if result[0] != HTTPRequest.RESULT_SUCCESS:
		last_error = _result_text(result[0])
		return false
	if result[1] != 200:
		last_error = "GitHub answered with code %d" % result[1]
		return false
	return true


func _result_text(r: int) -> String:
	match r:
		HTTPRequest.RESULT_CANT_CONNECT, HTTPRequest.RESULT_CANT_RESOLVE, HTTPRequest.RESULT_CONNECTION_ERROR:
			return "couldn't connect to GitHub"
		HTTPRequest.RESULT_TLS_HANDSHAKE_ERROR:
			return "a secure connection to GitHub failed"
		HTTPRequest.RESULT_TIMEOUT:
			return "the connection timed out"
		HTTPRequest.RESULT_DOWNLOAD_FILE_CANT_OPEN, HTTPRequest.RESULT_DOWNLOAD_FILE_WRITE_ERROR:
			return "couldn't save the file (is the disk full, or is the game still open?)"
		HTTPRequest.RESULT_BODY_SIZE_LIMIT_EXCEEDED:
			return "the file was too large"
		HTTPRequest.RESULT_REDIRECT_LIMIT_REACHED:
			return "too many redirects"
	return "network error %d" % r


func _unzip(zip_path: String, dest: String) -> bool:
	var zip := ZIPReader.new()
	if zip.open(zip_path) != OK:
		return false
	DirAccess.make_dir_recursive_absolute(dest)
	for name in zip.get_files():
		var out := dest.path_join(name)
		if name.ends_with("/"):
			DirAccess.make_dir_recursive_absolute(out)
			continue
		DirAccess.make_dir_recursive_absolute(out.get_base_dir())
		var f := FileAccess.open(out, FileAccess.WRITE)
		if f == null:
			zip.close()
			return false
		f.store_buffer(zip.read_file(name))
		f.close()
	zip.close()
	return true


func _remove_dir(path: String) -> void:
	if not DirAccess.dir_exists_absolute(path):
		return
	var d := DirAccess.open(path)
	if d == null:
		return
	for sub in d.get_directories():
		_remove_dir(path.path_join(sub))
	for file in d.get_files():
		DirAccess.remove_absolute(path.path_join(file))
	DirAccess.remove_absolute(path)


func _read_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var p = JSON.parse_string(FileAccess.get_file_as_string(path))
	return p if typeof(p) == TYPE_DICTIONARY else {}


func _version_newer(a: String, b: String) -> bool:
	var pa := a.split(".")
	var pb := b.split(".")
	for i in range(max(pa.size(), pb.size())):
		var x := int(pa[i]) if i < pa.size() else 0
		var y := int(pb[i]) if i < pb.size() else 0
		if x != y:
			return x > y
	return false
