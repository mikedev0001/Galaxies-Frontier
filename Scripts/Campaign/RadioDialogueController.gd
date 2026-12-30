extends Node
class_name RadioDialogueController

signal transmission_started(speaker_id: String, subtitle: String)
signal transmission_finished(speaker_id: String)

var hud: ChapterOneHUD
var audio: ChapterOneAudioDirector

var _sequence_active: bool = false
var _cancelled: bool = false
var _pending_sequences: Array = []
var _next_sequence_order: int = 0


func play_sequence(transmissions: Array[Dictionary]) -> void:
	if transmissions.is_empty():
		return
	var sequence: Array[Dictionary] = transmissions.duplicate(true)
	var sequence_priority: int = 0
	for transmission: Dictionary in sequence:
		sequence_priority = maxi(sequence_priority, int(transmission.get("priority", 0)))
	_pending_sequences.append({
		"priority": sequence_priority,
		"order": _next_sequence_order,
		"transmissions": sequence
	})
	_next_sequence_order += 1
	_pending_sequences.sort_custom(
		func(left: Dictionary, right: Dictionary) -> bool:
			var left_priority: int = int(left["priority"])
			var right_priority: int = int(right["priority"])
			if left_priority == right_priority:
				return int(left["order"]) < int(right["order"])
			return left_priority > right_priority
	)
	if _sequence_active:
		return

	_sequence_active = true
	_cancelled = false
	while not _pending_sequences.is_empty() and not _cancelled:
		var entry: Dictionary = _pending_sequences.pop_front()
		var next_sequence: Array = entry["transmissions"]
		for transmission: Dictionary in next_sequence:
			if _cancelled:
				break
			await _play_line(transmission)
	_sequence_active = false


func cancel_sequence() -> void:
	_cancelled = true
	_pending_sequences.clear()
	if is_instance_valid(audio):
		audio.stop_voice()
		audio.set_dialogue_ducking(false)
	if is_instance_valid(hud):
		hud.clear_radio()


func _play_line(transmission: Dictionary) -> void:
	var speaker_id: String = str(transmission.get("speaker_id", "UNKNOWN"))
	var subtitle: String = str(transmission.get("subtitle", ""))
	var voice_id: String = str(transmission.get("voice_id", ""))
	var duration: float = maxf(float(transmission.get("duration", 3.0)), 0.25)
	var start_sound: bool = bool(transmission.get("start_sound", true))
	var static_event: String = str(transmission.get("static_event", ""))
	var delay_after: float = maxf(float(transmission.get("delay_after", 0.25)), 0.0)

	if is_instance_valid(audio):
		audio.set_dialogue_ducking(true)
		if start_sound:
			audio.play_event("radio_transmission_start")
		if not static_event.is_empty():
			audio.play_event(static_event)

	if is_instance_valid(hud):
		hud.show_radio(speaker_id, subtitle, bool(transmission.get("damaged_signal", false)))
	transmission_started.emit(speaker_id, subtitle)

	var voice_player: AudioStreamPlayer
	if is_instance_valid(audio) and not voice_id.is_empty():
		voice_player = audio.play_voice(voice_id)
	if is_instance_valid(voice_player):
		var stream_length: float = voice_player.stream.get_length()
		if stream_length > 0.0:
			duration = stream_length
		await voice_player.finished
	else:
		await get_tree().create_timer(duration).timeout

	if _cancelled:
		return

	if is_instance_valid(hud):
		hud.clear_radio()
	if is_instance_valid(audio):
		audio.play_event("radio_transmission_end")
		audio.set_dialogue_ducking(false)
	transmission_finished.emit(speaker_id)
	if delay_after > 0.0:
		await get_tree().create_timer(delay_after).timeout
