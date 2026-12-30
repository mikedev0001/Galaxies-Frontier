extends Node
class_name ChapterOneAudioDirector

@export var music_bus_name: StringName = &"Master"
@export var effects_bus_name: StringName = &"Master"
@export var dialogue_bus_name: StringName = &"ChapterRadio"
@export_range(-30.0, 0.0, 0.5) var music_volume_db: float = -10.0
@export_range(-30.0, 0.0, 0.5) var effects_volume_db: float = -3.0
@export_range(-30.0, 0.0, 0.5) var dialogue_volume_db: float = -2.0

const MAX_GLOBAL_PLAYERS: int = 10
const MAX_POSITIONAL_PLAYERS: int = 12

const AUDIO_ASSETS: Dictionary = {
	"chapter_space_ambience": "res://SFX/ChapterOne/chapter_space_ambience.wav",
	"battlefield_ambience": "res://SFX/ChapterOne/battlefield_ambience.wav",
	"flagship_ambience": "res://SFX/ChapterOne/flagship_ambience.wav",
	"player_engine_idle": "res://SFX/ChapterOne/player_engine_idle.wav",
	"player_engine_thrust": "res://SFX/ChapterOne/player_engine_thrust.wav",
	"player_boost": "res://SFX/ChapterOne/player_boost.wav",
	"player_engine_failure": "res://SFX/ChapterOne/player_engine_failure.wav",
	"player_galactic_shot": "res://SFX/ChapterOne/player_galactic_shot.wav",
	"enemy_fighter_shot": "res://SFX/ChapterOne/enemy_fighter_shot.wav",
	"enemy_laser_barrage": "res://SFX/ChapterOne/enemy_laser_barrage.wav",
	"missile_launch": "res://SFX/ChapterOne/missile_launch.wav",
	"missile_warning": "res://SFX/ChapterOne/missile_warning.wav",
	"capital_beam_charge": "res://SFX/ChapterOne/capital_beam_charge.wav",
	"capital_beam_fire": "res://SFX/ChapterOne/capital_beam_fire.wav",
	"fighter_explosion": "res://SFX/ChapterOne/fighter_explosion.wav",
	"ship_impact_heavy": "res://SFX/ChapterOne/ship_impact_heavy.wav",
	"electrical_sparks": "res://SFX/ChapterOne/electrical_sparks.wav",
	"radio_transmission_start": "res://SFX/ChapterOne/radio_transmission_start.wav",
	"radio_transmission_end": "res://SFX/ChapterOne/radio_transmission_end.wav",
	"radio_static_short": "res://SFX/ChapterOne/radio_static_short.wav",
	"radio_static_damaged": "res://SFX/ChapterOne/radio_static_damaged.wav",
	"mission_objective_appear": "res://SFX/ChapterOne/mission_objective_appear.wav",
	"mission_objective_complete": "res://SFX/ChapterOne/mission_objective_complete.wav",
	"mission_progress_update": "res://SFX/ChapterOne/mission_progress_update.wav",
	"critical_warning": "res://SFX/ChapterOne/critical_warning.wav",
	"objective_waypoint_beacon": "res://SFX/ChapterOne/objective_waypoint_beacon.wav",
	"spatial_anomaly_emergence": "res://SFX/ChapterOne/spatial_anomaly_emergence.wav",
	"spatial_anomaly_pull": "res://SFX/ChapterOne/spatial_anomaly_pull.wav",
	"spatial_anomaly_shutdown": "res://SFX/ChapterOne/spatial_anomaly_shutdown.wav",
	"chapter_intro_theme": "res://SFX/ChapterOne/Music/chapter_intro_theme.ogg",
	"battlefield_music": "res://SFX/ChapterOne/Music/battlefield_music.ogg",
	"flagship_reveal_music": "res://SFX/ChapterOne/Music/flagship_reveal_music.ogg",
	"escape_music": "res://SFX/ChapterOne/Music/escape_music.ogg",
	"chapter_ending_music": "res://SFX/ChapterOne/Music/chapter_ending_music.ogg"
}

const VOICE_ASSETS: Dictionary = {
	"opening_support_leader": "res://SFX/ChapterOne/Voices/voice_opening_support_leader.ogg",
	"opening_player": "res://SFX/ChapterOne/Voices/voice_opening_player.ogg",
	"opening_secret_agent": "res://SFX/ChapterOne/Voices/voice_opening_secret_agent.ogg",
	"flagship_tarik": "res://SFX/ChapterOne/Voices/voice_flagship_tarik.ogg",
	"flagship_secret_agent": "res://SFX/ChapterOne/Voices/voice_flagship_secret_agent.ogg",
	"flagship_tarik_panic": "res://SFX/ChapterOne/Voices/voice_flagship_tarik_panic.ogg",
	"flagship_player": "res://SFX/ChapterOne/Voices/voice_flagship_player.ogg"
}

var _music_player: AudioStreamPlayer
var _voice_player: AudioStreamPlayer
var _global_players: Array[AudioStreamPlayer] = []
var _positional_players: Array[AudioStreamPlayer2D] = []
var _loop_players: Dictionary = {}
var _looping_events: Dictionary = {}
var _warned_buses: Dictionary = {}
var _current_music_event: String = ""
var _music_loops: bool = false
var _music_ducked: bool = false
var _master_bus_index: int = -1
var _master_was_muted: bool = false
var _master_mute_state_saved: bool = false
var _radio_bus_created: bool = false


func _ready() -> void:
	_ensure_radio_bus()
	_report_missing_assets()
	_master_bus_index = AudioServer.get_bus_index("Master")
	if _master_bus_index >= 0:
		_master_was_muted = AudioServer.is_bus_mute(_master_bus_index)
		_master_mute_state_saved = true

	_music_player = AudioStreamPlayer.new()
	_music_player.name = "ChapterMusic"
	add_child(_music_player)
	_music_player.finished.connect(_on_music_finished)
	_route_player(_music_player, music_bus_name)

	_voice_player = AudioStreamPlayer.new()
	_voice_player.name = "RadioVoice"
	add_child(_voice_player)
	_route_player(_voice_player, dialogue_bus_name)


func play_music(event_id: String, loop: bool = true) -> bool:
	if _current_music_event == event_id and _music_player.playing:
		return true
	stop_music()
	var stream: AudioStream = _load_event_stream(event_id)
	if stream == null:
		return false
	_music_player.stream = stream
	_music_player.volume_db = music_volume_db
	_music_player.bus = str(music_bus_name)
	_current_music_event = event_id
	_music_loops = loop
	_music_player.play()
	return true


func stop_music() -> void:
	if is_instance_valid(_music_player):
		_music_player.stop()
	_current_music_event = ""
	_music_loops = false


func play_event(event_id: String, world_position: Vector2 = Vector2.INF) -> bool:
	var stream: AudioStream = _load_event_stream(event_id)
	if stream == null:
		return false

	if world_position != Vector2.INF:
		var positional_player: AudioStreamPlayer2D = _get_positional_player()
		positional_player.stream = stream
		positional_player.global_position = world_position
		positional_player.volume_db = effects_volume_db
		_route_player(positional_player, effects_bus_name)
		positional_player.play()
	else:
		var global_player: AudioStreamPlayer = _get_global_player()
		global_player.stream = stream
		global_player.volume_db = effects_volume_db
		_route_player(global_player, effects_bus_name)
		global_player.play()
	return true


func start_loop(event_id: String, world_position: Vector2 = Vector2.INF) -> bool:
	var existing: Node = _loop_players.get(event_id) as Node
	if is_instance_valid(existing) and existing.get("playing"):
		return true

	var stream: AudioStream = _load_event_stream(event_id)
	if stream == null:
		return false

	var loop_player: Node
	if is_instance_valid(existing):
		loop_player = existing
	elif world_position != Vector2.INF:
		var positional_player := AudioStreamPlayer2D.new()
		positional_player.name = "Loop_" + event_id
		add_child(positional_player)
		loop_player = positional_player
		positional_player.finished.connect(_restart_loop.bind(event_id))
	else:
		var global_player := AudioStreamPlayer.new()
		global_player.name = "Loop_" + event_id
		add_child(global_player)
		loop_player = global_player
		global_player.finished.connect(_restart_loop.bind(event_id))
		_loop_players[event_id] = loop_player
		_looping_events[event_id] = true

	loop_player.set("stream", stream)
	loop_player.set("volume_db", effects_volume_db)
	_route_player(loop_player, effects_bus_name)
	if loop_player is AudioStreamPlayer2D:
		(loop_player as AudioStreamPlayer2D).global_position = world_position
	_loop_players[event_id] = loop_player
	_looping_events[event_id] = true
	loop_player.call("play")
	return true


func stop_loop(event_id: String) -> void:
	_looping_events.erase(event_id)
	var loop_player: Node = _loop_players.get(event_id) as Node
	if is_instance_valid(loop_player):
		loop_player.call("stop")


func update_loop_position(event_id: String, world_position: Vector2) -> void:
	var loop_player: Node = _loop_players.get(event_id) as Node
	if loop_player is AudioStreamPlayer2D:
		(loop_player as AudioStreamPlayer2D).global_position = world_position


func play_voice(voice_id: String) -> AudioStreamPlayer:
	if not VOICE_ASSETS.has(voice_id):
		push_warning("CHAPTER AUDIO: Unknown voice identifier: " + voice_id)
		return null
	var path: String = str(VOICE_ASSETS[voice_id])
	var stream: AudioStream = _load_stream(path, voice_id)
	if stream == null:
		return null
	_voice_player.stop()
	_voice_player.stream = stream
	_voice_player.volume_db = dialogue_volume_db
	_route_player(_voice_player, dialogue_bus_name)
	_voice_player.play()
	return _voice_player


func stop_voice() -> void:
	if is_instance_valid(_voice_player):
		_voice_player.stop()


func set_dialogue_ducking(enabled: bool) -> void:
	_music_ducked = enabled
	if is_instance_valid(_music_player) and _music_player.playing:
		_music_player.volume_db = music_volume_db - (8.0 if enabled else 0.0)


func set_music_volume(value_db: float) -> void:
	music_volume_db = clampf(value_db, -30.0, 0.0)
	if is_instance_valid(_music_player) and _music_player.playing:
		_music_player.volume_db = music_volume_db - (8.0 if _music_ducked else 0.0)


func set_effects_volume(value_db: float) -> void:
	effects_volume_db = clampf(value_db, -30.0, 0.0)


func stop_all_audio() -> void:
	stop_music()
	stop_voice()
	for player: AudioStreamPlayer in _global_players:
		player.stop()
	for player: AudioStreamPlayer2D in _positional_players:
		player.stop()
	for event_id: String in _looping_events.keys():
		stop_loop(event_id)


func silence_master_output() -> void:
	if _master_bus_index >= 0:
		AudioServer.set_bus_mute(_master_bus_index, true)


func _load_event_stream(event_id: String) -> AudioStream:
	if not AUDIO_ASSETS.has(event_id):
		push_warning("CHAPTER AUDIO: Unknown sound event: " + event_id)
		return null
	return _load_stream(str(AUDIO_ASSETS[event_id]), event_id)


func _load_stream(path: String, event_id: String) -> AudioStream:
	if not ResourceLoader.exists(path, "AudioStream"):
		return null
	var resource: Resource = load(path)
	if not resource is AudioStream:
		push_error("CHAPTER AUDIO: Resource is not an AudioStream: " + path)
		return null
	return resource as AudioStream


func _get_global_player() -> AudioStreamPlayer:
	for player: AudioStreamPlayer in _global_players:
		if not player.playing:
			return player
	if _global_players.size() >= MAX_GLOBAL_PLAYERS:
		var recycled: AudioStreamPlayer = _global_players.pop_front()
		recycled.stop()
		return recycled
	var player := AudioStreamPlayer.new()
	player.name = "EffectPlayer_%d" % _global_players.size()
	add_child(player)
	_global_players.append(player)
	return player


func _get_positional_player() -> AudioStreamPlayer2D:
	for player: AudioStreamPlayer2D in _positional_players:
		if not player.playing:
			return player
	if _positional_players.size() >= MAX_POSITIONAL_PLAYERS:
		var recycled: AudioStreamPlayer2D = _positional_players.pop_front()
		recycled.stop()
		return recycled
	var player := AudioStreamPlayer2D.new()
	player.name = "PositionalEffect_%d" % _positional_players.size()
	add_child(player)
	_positional_players.append(player)
	return player


func _route_player(player: Node, requested_bus: StringName) -> void:
	var requested_name: String = str(requested_bus)
	if AudioServer.get_bus_index(requested_name) >= 0:
		player.set("bus", requested_name)
		return
	if not _warned_buses.has(requested_name):
		_warned_buses[requested_name] = true
		push_warning("CHAPTER AUDIO: Bus '%s' is unavailable; routing to Master." % requested_name)
	player.set("bus", "Master")


func _ensure_radio_bus() -> void:
	if AudioServer.get_bus_index(str(dialogue_bus_name)) >= 0:
		return
	var bus_index: int = AudioServer.get_bus_count()
	AudioServer.add_bus(bus_index)
	AudioServer.set_bus_name(bus_index, str(dialogue_bus_name))
	AudioServer.set_bus_send(bus_index, "Master")
	var radio_filter := AudioEffectLowPassFilter.new()
	radio_filter.cutoff_hz = 4200.0
	AudioServer.add_bus_effect(bus_index, radio_filter)
	_radio_bus_created = true


func _report_missing_assets() -> void:
	var missing_count: int = 0
	for asset_path: Variant in AUDIO_ASSETS.values():
		if not ResourceLoader.exists(str(asset_path), "AudioStream"):
			missing_count += 1
	for asset_path: Variant in VOICE_ASSETS.values():
		if not ResourceLoader.exists(str(asset_path), "AudioStream"):
			missing_count += 1
	if missing_count > 0:
		var message: String = (
			"CHAPTER AUDIO: %d campaign sound/music/voice assets are missing. "
			+ "See SOUND_DESIGN_REPORT.md; subtitles remain available."
		) % missing_count
		push_warning(message)


func _restart_loop(event_id: String) -> void:
	if not _looping_events.has(event_id):
		return
	var player: Node = _loop_players.get(event_id) as Node
	if is_instance_valid(player):
		player.call("play")


func _on_music_finished() -> void:
	if _music_loops and not _current_music_event.is_empty():
		_music_player.play()


func _exit_tree() -> void:
	stop_all_audio()
	if _master_mute_state_saved and _master_bus_index >= 0:
		AudioServer.set_bus_mute(_master_bus_index, _master_was_muted)
	if _radio_bus_created:
		var radio_bus_index: int = AudioServer.get_bus_index(str(dialogue_bus_name))
		if radio_bus_index >= 0:
			AudioServer.remove_bus(radio_bus_index)
