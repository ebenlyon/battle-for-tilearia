extends Node
## Loads res://data/config.json. A copy placed next to the game exe
## (config.json) overrides it, so values can be tuned without rebuilding.

var values: Dictionary = {}


func _ready() -> void:
	values = _load("res://data/config.json")
	var beside := OS.get_executable_path().get_base_dir().path_join("config.json")
	if OS.has_feature("template") and FileAccess.file_exists(beside):
		values.merge(_load(beside), true)


func _load(path: String) -> Dictionary:
	var p = JSON.parse_string(FileAccess.get_file_as_string(path))
	return p if typeof(p) == TYPE_DICTIONARY else {}


func f(key: String, default: float = 0.0) -> float:
	return float(values.get(key, default))


func b(key: String, default: bool = false) -> bool:
	return bool(values.get(key, default))
