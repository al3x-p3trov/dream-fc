extends RefCounted
## Saves and loads the career state (season.gd's `state`) to user://.
## File: magic, version, raw size, checksum, then the zstd-compressed var_to_bytes data.
## The previous good save is kept as <path>.bak and used if the main file is damaged.
##
##   SaveGame.save_career(career.state)
##   var state := SaveGame.load_career()          # {} if there is no usable save
##   if not state.is_empty(): career = Season.from_state(state)

const DEFAULT_PATH := "user://career.sav"
const MAGIC := 0x44464331  # "DFC1"
const FORMAT := 1
const MAX_RAW := 256 * 1024 * 1024


static func save_career(state: Dictionary, path := DEFAULT_PATH) -> Error:
	var raw := var_to_bytes(state)
	var packed := raw.compress(FileAccess.COMPRESSION_ZSTD)
	var temp := path + ".tmp"
	var file := FileAccess.open(temp, FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	file.store_32(MAGIC)
	file.store_32(FORMAT)
	file.store_32(raw.size())
	file.store_32(hash(packed))
	file.store_buffer(packed)
	var error := file.get_error()
	file.close()
	if error != OK:
		return error
	# Only a readable old save may replace the backup.
	if FileAccess.file_exists(path) and not _read(path).is_empty():
		error = DirAccess.copy_absolute(path, path + ".bak")
		if error != OK:
			return error
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(path)
	return DirAccess.rename_absolute(temp, path)


## The saved state, falling back to the backup. {} when neither can be read.
static func load_career(path := DEFAULT_PATH) -> Dictionary:
	var state := _read(path)
	if state.is_empty():
		state = _read(path + ".bak")
	return state


static func has_save(path := DEFAULT_PATH) -> bool:
	return FileAccess.file_exists(path) or FileAccess.file_exists(path + ".bak")


static func delete_save(path := DEFAULT_PATH) -> void:
	for name in [path, path + ".bak", path + ".tmp"]:
		if FileAccess.file_exists(name):
			DirAccess.remove_absolute(name)


static func _read(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null or file.get_length() <= 16:
		return {}
	if file.get_32() != MAGIC or file.get_32() != FORMAT:
		return {}
	var size := file.get_32()
	var checksum := file.get_32()
	var packed := file.get_buffer(file.get_length() - 16)
	if size <= 0 or size > MAX_RAW or hash(packed) != checksum:
		return {}
	var raw := packed.decompress(size, FileAccess.COMPRESSION_ZSTD)
	if raw.size() != size:
		return {}
	var data = bytes_to_var(raw)
	return data if data is Dictionary else {}
