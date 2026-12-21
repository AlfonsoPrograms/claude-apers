class_name VoiceTuning
extends Resource

@export_group("Capture")
## Sent sample rate (Hz). 16000 is enough for speech.
@export var sample_rate := 16000
## Frame length (ms). Shorter is lower latency but more packets.
@export var frame_ms := 20
## Frame loudness (RMS, 0..1) that opens the noise gate.
@export var gate_open_rms := 0.012
## Loudness below which the gate starts closing.
@export var gate_close_rms := 0.008
## Frames the gate stays open after speech ends (20 ms each).
@export var hangover_frames := 12
## Microphone boost. Raise it if people sound too quiet or the gate never opens.
@export var input_gain := 1.0

@export_group("Playback")
## Frames buffered before playback starts (20 ms each). Higher hides jitter but adds delay.
@export var jitter_frames := 3
## Maximum queued frames before old ones are dropped to catch up.
@export var max_queue_frames := 10
## Distance (m) at which voice is at reference volume. Players are gorilla sized, so keep this modest.
@export var unit_size := 2.5
## Distance (m) beyond which voice is silent.
@export var max_distance := 30.0
@export var volume_db := 0.0

@export_group("Debug")
@export var print_stats := false
