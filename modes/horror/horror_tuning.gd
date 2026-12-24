class_name HorrorTuning
extends Resource

## Central tuning resource for the "Chase" horror mode.
## Every gameplay, pacing, visual-feedback, and audio-scaling number lives here.

@export_group("Objectives")
## Number of fuses players must find and insert into the exit generator.
@export var fuses_required := 3
## Maximum distance (m) from a player's hand to grab a fuse or insert into a socket.
@export var interact_range := 0.55
## Seconds a teammate must hold a hand near a downed player to revive them.
@export var revive_duration := 3.0
## Maximum distance (m) from a teammate's hand to a downed player's torso/head for revive.
@export var revive_range := 0.65
## Seconds of monster-catch immunity after being revived.
@export var revive_grace_duration := 3.0
## Seconds after going down in solo play before the round ends in a loss.
@export var solo_downed_delay := 2.4
## Seconds after winning before emitting finished(&"won") (after fade).
@export var win_exit_delay := 2.5

@export_group("Monster Movement")
## Calm period (s) at round start during which the monster stays Dormant.
@export var monster_calm_duration := 20.0
## Monster walk speed (m/s) while patrolling.
@export var monster_patrol_speed := 1.45
## Monster speed (m/s) while moving to investigate a noise or last known position.
@export var monster_investigate_speed := 2.05
## Monster chase speed (m/s) with 0 fuses inserted. Kept below player launch/sprint speed.
@export var monster_chase_speed := 2.6
## Monster speed (m/s) while sweeping an area in Search state.
@export var monster_search_speed := 1.65
## Monster retreat speed (m/s) after downing a player.
@export var monster_recover_speed := 2.4
## Extra speed (m/s) added to all active monster states per inserted fuse.
@export var monster_speed_per_fuse := 0.28
## Monster turn rate (rad/s) toward its movement direction or target.
@export var monster_turn_speed := 5.5
## Monster navigation path recalculation rate (Hz). Keep within 5-10 Hz for Quest 2.
@export var monster_path_update_hz := 7.0
## Distance (m) at which the monster considers a waypoint reached.
@export var monster_waypoint_reach := 0.65
## Seconds the monster pauses when arriving at a patrol point.
@export var monster_patrol_wait := 2.0
## Seconds the monster searches after losing sight/hearing of a player.
@export var monster_search_duration := 6.5
## Seconds the monster retreats after downing a player before resuming patrol.
@export var monster_recover_duration := 5.5
## Radius (m) around the monster center for catching an active player (not layer 1 collision).
@export var monster_catch_radius := 0.58
## Brief telegraph pause (s) when transitioning from non-chase into Chase before lunging.
@export var monster_alert_telegraph := 0.45

@export_group("Monster Senses")
## Half-angle (degrees) of the monster's forward vision cone.
@export var monster_vision_half_angle_deg := 52.0
## Base vision range (m) when the target's flashlight is OFF.
@export var monster_vision_range := 5.5
## Vision range (m) when the target's flashlight is ON (real risk/reward tradeoff).
@export var monster_vision_range_flashlight := 11.5
## Extra vision range (m) gained per inserted fuse.
@export var monster_vision_per_fuse := 0.8
## Minimum distance (m) at which the monster notices an unblocked player even from behind.
@export var monster_close_sense_radius := 1.35
## Extra time (s) the monster remembers a spotted target after LOS breaks.
@export var monster_memory_duration := 1.6
## Minimum player horizontal speed (m/s) that begins producing audible footstep/push noise.
@export var noise_speed_threshold := 2.2
## Hearing radius (m) of a fast sprint or medium push-off.
@export var noise_run_radius := 7.5
## Hearing radius (m) of a hard launch / fast landing.
@export var noise_launch_radius := 13.0
## Player speed (m/s) classified as a loud launch.
@export var noise_launch_speed := 4.8
## Minimum interval (s) between player noise emissions sent to the host.
@export var noise_emit_interval := 0.35
## Hearing radius (m) when a fuse is inserted (intentionally very loud / global alert).
@export var noise_fuse_insert_radius := 32.0
## Hearing radius (m) when a fuse is picked up.
@export var noise_fuse_pickup_radius := 6.0

@export_group("Director Pacing")
## Minimum seconds between major scares (door slam, distant bang, light blackout pulse).
@export var director_min_major_scare_gap := 14.0
## Base interval (s) between director ticks checking for ambient cues or fake-outs.
@export var director_check_interval := 2.5
## Tension buildup duration (s) for one wave before peaking.
@export var director_buildup_duration := 26.0
## Tension peak duration (s).
@export var director_peak_duration := 10.0
## Tension relief duration (s) after a peak.
@export var director_relief_duration := 16.0
## Seconds of ducked ambience right before a major scare.
@export var director_pre_scare_duck_duration := 0.65
## Ambience volume attenuation (dB) during pre-scare silence.
@export var director_duck_db := -18.0
## Maximum idle time (s) with no cue before forcing a subtle directional fake-out.
@export var director_no_dead_moment_timeout := 11.0
## Distance range (m) from a player for placing directional fake-out sounds.
@export var director_fakeout_min_dist := 5.0
@export var director_fakeout_max_dist := 11.5
## Baseline tension added per inserted fuse (0..1 scale).
@export var director_tension_per_fuse := 0.22

@export_group("Lighting & Comfort")
## Distance (m) where monster proximity starts subtly flickering the player's flashlight.
@export var flashlight_flicker_start_dist := 7.0
## Distance (m) where flashlight flicker reaches max depth.
@export var flashlight_flicker_max_dist := 1.8
## Flashlight flicker rate cap (Hz). Kept <= 3.0 Hz for VR comfort.
@export var flashlight_flicker_max_hz := 2.8
## Lowest energy multiplier during flashlight flicker (never fully unusable for long).
@export var flashlight_flicker_min_factor := 0.22
## Maximum ambient room light flicker rate (Hz). Kept <= 3.0 Hz for VR comfort.
@export var room_flicker_max_hz := 2.6
## Slow emergency red pulse frequency (Hz) after generator starts.
@export var emergency_pulse_hz := 0.75
## Fade duration (s) when downed.
@export var downed_fade_duration := 0.45
## Target darkness alpha when downed (leaves dim silhouette so teammates can be seen).
@export var downed_fade_alpha := 0.86
## Fade duration (s) when revived.
@export var revive_fade_duration := 0.6
## Fade duration (s) at win/loss ending.
@export var end_fade_duration := 1.1
## Distance (m) the sliding exit door rises when powered.
@export var exit_door_open_height := 2.05
## Speed (m/s) of the sliding exit door.
@export var exit_door_open_speed := 1.15
## Distance (m) where the proximity dread vignette begins creeping in.
@export var vignette_start_dist := 11.5
## Distance (m) where the proximity vignette reaches maximum intensity.
@export var vignette_max_dist := 1.6
## Maximum opacity of the proximity vignette overlay.
@export var vignette_max_alpha := 0.86
## Maximum pulse frequency (Hz) of the vignette edge tint. Kept <= 3.0 Hz for VR comfort.
@export var vignette_pulse_max_hz := 2.2
## Strength of the edge static/grain interference when monster is close.
@export var vignette_grain_strength := 0.16
## Extra vignette intensity added while the monster is actively in Chase state.
@export var vignette_chase_boost := 0.22

@export_group("Blast Doors")
## Max hand distance (m) to press a blast door wall button.
@export var blast_door_button_range := 0.65
## Speed (m/s) when a blast door opens upward.
@export var blast_door_open_speed := 1.9
## Speed (m/s) when a blast door slams shut downward.
@export var blast_door_close_speed := 3.6
## Height (m) a blast door slides up when open.
@export var blast_door_open_height := 2.02
## Minimum cooldown (s) between button toggles on the same blast door.
@export var blast_door_cooldown := 0.6
## Seconds a monster pounds a closed blast door before forcing it open.
@export var blast_door_monster_breach_time := 2.2
## Hearing radius (m) of a blast door slamming shut (monster can hear it!).
@export var noise_blast_door_radius := 14.0

@export_group("Audio")
## Distance (m) where heartbeat starts becoming audible.
@export var heartbeat_start_dist := 13.0
## Distance (m) where heartbeat reaches maximum intensity and rate.
@export var heartbeat_max_dist := 1.8
## Base heartbeat volume (dB) at max intensity.
@export var heartbeat_max_db := -4.0
## Base heartbeat volume (dB) when fading in.
@export var heartbeat_min_db := -28.0
## Monster footstep interval (s) at patrol speed; scales inversely with speed.
@export var monster_step_interval_base := 0.72
## Max audible distance (m) for monster breathing (always audible before reaching player).
@export var monster_breath_max_dist := 20.0
## Max audible distance (m) for monster footsteps.
@export var monster_step_max_dist := 24.0
## Minimum delay (s) between subtle ambient haunted facility sounds (creaks/groans/distant knocks).
@export var ambient_cue_min_interval := 6.5
## Maximum delay (s) between subtle ambient haunted facility sounds.
@export var ambient_cue_max_interval := 14.0
## Size of pooled one-shot AudioStreamPlayer3D nodes.
@export var audio_pool_size := 14
