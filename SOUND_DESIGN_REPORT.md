# Chapter One sound design report

## Status

Chapter One has an event-to-asset map, runtime playback, pooled one-shots,
positional effects, looping ambience, music transitions, radio ducking, and a
temporary low-pass-filtered `ChapterRadio` bus. The campaign audio assets below
are **not present yet**. When a file is missing, playback returns false and
radio dialogue continues with subtitles; missing files are reported in the
Godot output.

The project currently contains:

| Existing file | Current use |
| --- | --- |
| `SFX/MainMenuBg.mp3` | Main-menu music only |
| `SFX/PassingButton.mp3` | Existing main-menu hover sound; also used by the Chapter One button |
| `SFX/PressingButton.mp3` | Existing main-menu press sound; also used by the Chapter One button |

No existing in-game weapon, engine, battle, or radio recordings were found, so
none are falsely presented as campaign assets.

## Mix and delivery targets

- One-shots: WAV, 48 kHz, 24-bit; mono for non-positional UI/radio cues, stereo
  only when the effect genuinely needs width.
- Music and voice: OGG Vorbis, 48 kHz stereo for music and mono or stereo voice
  as appropriate.
- Leave headroom; avoid clipping and excessive limiting. Balance against
  dialogue first, then music and effects.
- Deliver ambience and music as seamless loops where marked. Do not bake in
  dialogue ducking or radio filtering; the game handles those at runtime.
- Prompts below describe original sounds. Do not imitate a specific game,
  composer, actor, or existing recording.

## Required sound effects and music

All paths are relative to `res://`. Every row in this table is **missing**.
Durations are production targets, not hard playback limits.

| `chapter_space_ambience` / `SFX/ChapterOne/chapter_space_ambience.wav` | Chapter opening; 45-90 s seamless loop; global | Sparse, deep-space bed with distant low-frequency movement and restrained high-end detail. **Prompt:** “Create an original seamless deep-space ambience for a serious science-fiction war drama: very quiet low-end hull-like resonance, distant airy shimmer, almost no identifiable machinery, no voices, no melody, no sharp transients; 60-second stereo loop, smooth loop point.” |
| `battlefield_ambience` / `SFX/ChapterOne/battlefield_ambience.wav` | Opening fleet, fighter missions, and retreat; 45-90 s loop; global | Distant, broad battle texture that leaves room for radio. **Prompt:** “Create an original seamless space-battle ambience heard from a fighter cockpit: far-off muted weapon bursts, soft distant impacts, low spacecraft rumble, restrained stereo movement, no foreground explosions, no voices or music; 60-second loop with a clean loop point.” |
| `flagship_ambience` / `SFX/ChapterOne/flagship_ambience.wav` | Mothership and armada reveal; 45-90 s loop; global | Enormous, oppressive mechanical presence without masking speech. **Prompt:** “Create an original seamless ambience for a colossal hostile mothership arriving with a fighter armada: slow sub-bass pressure, distant metal resonance, faint power-system harmonics, ominous but restrained, no alarms, no voices or melody; 60-second loop.” |
| `player_engine_idle` / `SFX/ChapterOne/player_engine_idle.wav` | Player controls enabled at idle; 4-8 s seamless loop; positional | Small fighter engine at low thrust. **Prompt:** “Create a compact original sci-fi fighter engine idle: stable low mechanical hum with subtle turbine texture, close and dry, no music or alarms; 6-second seamless mono loop.” |
| `player_engine_thrust` / `SFX/ChapterOne/player_engine_thrust.wav` | Player throttle above idle; 4-8 s seamless loop; positional | Engine rises above idle, designed to layer or switch cleanly. **Prompt:** “Create an original small spacecraft engine under steady thrust: focused mid-low turbine whine with gentle airflow, no pitch sweep that prevents looping, no music; 6-second seamless mono loop suitable for in-world positioning.” |
| `player_boost` / `SFX/ChapterOne/player_boost.wav` | Campaign-only X boost pressed; 0.8-1.5 s; positional | Brief propulsion surge with a decisive onset. **Prompt:** “Create an original short fighter boost burst: tight ignition transient, rising compressed engine rush, quick controlled tail, not an explosion, no voices; about 1.2 seconds, mono positional effect.” |
| `player_engine_failure` / `SFX/ChapterOne/player_engine_failure.wav` | Player systems fail near the anomaly; 2-4 s; positional | Engine spool-down and power instability. **Prompt:** “Create an original spacecraft engine failure for a cockpit viewpoint: engine pitch falls unevenly, electrical flutter and a short sputter, then near-silence; no explosion, no voice, 3 seconds, mono.” |
| `player_galactic_shot` / `SFX/ChapterOne/player_galactic_shot.wav` | Player machine-gun fire; 0.15-0.35 s; positional | Distinct readable player weapon report. **Prompt:** “Create an original energy-bolt shot from a small space fighter: crisp but not piercing attack, compact electrical body and short decay, distinct from enemy fire, no reverb tail; 0.25 seconds, mono.” |
| `enemy_fighter_shot` / `SFX/ChapterOne/enemy_fighter_shot.wav` | Varkon fighter fire; 0.15-0.4 s; positional | Sharper, more aggressive shot contrasting the player weapon. **Prompt:** “Create an original hostile fighter energy shot: hard narrow attack, slightly rough metallic-electronic tone, short decay, clearly distinct from a friendly weapon; 0.3 seconds, mono.” |
| `enemy_laser_barrage` / `SFX/ChapterOne/enemy_laser_barrage.wav` | Armada opens fire as the player begins the escape; 2-4 s; global | A broad distant volley that signals the fleet turning to retreat. **Prompt:** “Create an original distant capital-scale laser barrage: several heavy energy discharges with a wide but controlled stereo spread and distant impact tails, no speech or music; 3 seconds.” |
| `missile_launch` / `SFX/ChapterOne/missile_launch.wav` | Player rocket launch; 0.3-0.8 s; positional | Physical launch cue, not the missile impact. **Prompt:** “Create an original compact spacecraft missile launch: mechanical release click followed by a forceful short ignition whoosh, no explosion, no voices; 0.6 seconds, mono.” |
| `missile_warning` / `SFX/ChapterOne/missile_warning.wav` | Flagship locks on during the escape; 1-2 s; global | Urgent cockpit warning with a short, non-looping pattern. **Prompt:** “Create an original restrained cockpit missile-lock warning: two urgent electronic pulses with a slight rising tension, clear at low volume, no spoken words and no copyrighted alarm pattern; 1.5 seconds.” |
| `capital_beam_charge` / `SFX/ChapterOne/capital_beam_charge.wav` | Flagship weapon charge and final attack; 3-6 s; positional | Slow, escalating power buildup. **Prompt:** “Create an original massive capital-ship energy weapon charge: deep power-up resonance, layered rising harmonics, controlled build without a firing impact, ominous scale; 4.5 seconds, mono positional.” |
| `capital_beam_fire` / `SFX/ChapterOne/capital_beam_fire.wav` | Timed player hit and final attack; 1-2 s; positional | Heavy beam release and passing energy. **Prompt:** “Create an original colossal energy beam discharge: brief heavy onset, sustained powerful energy rush, short distant tail, no impact or explosion in this file; 1.5 seconds, mono.” |
| `fighter_explosion` / `SFX/ChapterOne/fighter_explosion.wav` | Each designated Varkon fighter destroyed; 0.5-1.2 s; positional | Compact fighter breakup, readable without overwhelming combat. **Prompt:** “Create an original small spacecraft breakup: fast pressure pop, brief metallic fragments and a soft energy sputter, restrained low end, no voices; 0.8 seconds, mono.” |
| `ship_impact_heavy` / `SFX/ChapterOne/ship_impact_heavy.wav` | Player is struck by the flagship at extraction; 0.7-1.5 s; positional | Cockpit-side hull impact, distinct from the beam. **Prompt:** “Create an original heavy spacecraft hull impact heard from inside a fighter: sharp structural thud, short metallic resonance, brief low-frequency shock, no glass or human screams; 1 second, mono.” |
| `electrical_sparks` / `SFX/ChapterOne/electrical_sparks.wav` | Player systems failure; 1-3 s; positional | Short electrical arcing with a clear end. **Prompt:** “Create an original damaged spacecraft electrical arc: irregular crackle, a few bright sparks, quick sputter and cutoff, no continuous looping hum or voices; 2 seconds, mono.” |
| `radio_transmission_start` / `SFX/ChapterOne/radio_transmission_start.wav` | Start of a radio line; 0.1-0.3 s; global | Subtle channel open tick. **Prompt:** “Create an original subtle radio channel-open cue: one soft relay click and a tiny filtered static breath, unobtrusive under dialogue, no musical tone; 0.2 seconds, mono.” |
| `radio_transmission_end` / `SFX/ChapterOne/radio_transmission_end.wav` | End of a radio line; 0.1-0.3 s; global | Soft channel close. **Prompt:** “Create an original subtle radio channel-close cue: one quiet relay tick with a short filtered tail, distinct from the opening cue, no musical tone; 0.2 seconds, mono.” |
| `radio_static_short` / `SFX/ChapterOne/radio_static_short.wav` | Selected clean transmissions; 0.2-0.6 s; global | Brief narrow-band radio interference. **Prompt:** “Create an original short, restrained radio static burst: narrow-band filtered crackle, slight dropout, no intelligible voices, no long hiss; 0.4 seconds, mono.” |
| `radio_static_damaged` / `SFX/ChapterOne/radio_static_damaged.wav` | Tarik's damaged-ship transmissions; 0.5-1.2 s; global | Rougher interference, still speech-safe. **Prompt:** “Create an original damaged-radio interference cue: brief uneven signal breakup, filtered crackle and a small dropout, keep the midrange clear for subtitles and voice, no words; 0.8 seconds, mono.” |
| `mission_objective_appear` / `SFX/ChapterOne/mission_objective_appear.wav` | New mission objective shown; 0.3-0.8 s; global | Clear but restrained mission-state cue. **Prompt:** “Create an original concise mission objective notification: two clean electronic tones with a low warm confirmation, professional and legible rather than playful, no voice; 0.5 seconds.” |
| `mission_objective_complete` / `SFX/ChapterOne/mission_objective_complete.wav` | Waypoint or mission objective completed; 0.4-0.9 s; global | Resolve the objective motif with a subtle positive cadence. **Prompt:** “Create an original objective-complete cue: short resolved electronic interval, confident but not celebratory, distinct from failure and progress cues, no voice; 0.7 seconds.” |
| `mission_progress_update` / `SFX/ChapterOne/mission_progress_update.wav` | Each designated fighter kill; 0.15-0.4 s; global | Small, low-fatigue confirmation. **Prompt:** “Create an original minimal mission-progress tick: one quiet crisp electronic confirmation with a short decay, designed to repeat five times without fatigue, no voice; 0.25 seconds.” |
| `critical_warning` / `SFX/ChapterOne/critical_warning.wav` | Player systems fail; 0.4-0.8 s; global | One clear urgent warning. **Prompt:** “Create an original single critical cockpit warning pulse: unmistakable and urgent, short enough not to mask dialogue, no recognizable alarm pattern or voice; 0.6 seconds.” |
| `objective_waypoint_beacon` / `SFX/ChapterOne/objective_waypoint_beacon.wav` | Active M1/M3 waypoint; 1-2 s seamless loop; positional | Soft directional beacon, audible near the objective. **Prompt:** “Create an original soft navigation beacon for a distant spacecraft waypoint: two low-fatigue tonal pulses with a short tail, no alarm quality, seamless 1.5-second mono loop.” |
| `spatial_anomaly_emergence` / `SFX/ChapterOne/spatial_anomaly_emergence.wav` | Ending anomaly emerges; 3-6 s; positional | Distorts the apparent environment without a conventional explosion. **Prompt:** “Create an original spatial anomaly emergence: space-like low-frequency bending, glassy spectral displacement and distant gravitational resonance, no explosion, voices, or melody; 4 seconds, mono positional.” |
| `spatial_anomaly_pull` / `SFX/ChapterOne/spatial_anomaly_pull.wav` | Ship is drawn toward the anomaly; 3-6 s; positional | Increasing pull and unstable engine harmonics. **Prompt:** “Create an original spacecraft being pulled toward a spatial anomaly: rising low-frequency suction, stretched engine harmonics and subtle phase instability, no impact or voice; 4 seconds, mono.” |
| `spatial_anomaly_shutdown` / `SFX/ChapterOne/spatial_anomaly_shutdown.wav` | Brief silence before Chapter One ends; 1-3 s; global | An abrupt, controlled collapse into silence. **Prompt:** “Create an original spatial anomaly shutdown: energy collapses inward with a short reversed-feeling tail and clean cutoff to silence, no impact, voice, or musical sting; 2 seconds.” |
| `chapter_intro_theme` / `SFX/ChapterOne/Music/chapter_intro_theme.ogg` | Opening narration; 45-90 s seamless loop; global | Sparse, restrained, slow-building space-war theme. **Prompt:** “Compose original cinematic science-fiction opening music for a fragile galactic balance collapsing into war: restrained low strings and distant synthetic texture, slow build, no choir, no vocals, no familiar franchise motifs; 60-second seamless loop.” |
| `battlefield_music` / `SFX/ChapterOne/Music/battlefield_music.ogg` | Opening skirmish and fighter missions; 60-120 s seamless loop; global | Tense forward motion that remains beneath cockpit dialogue. **Prompt:** “Compose original restrained space-combat underscore: measured pulse, low strings and subtle synthetic percussion, keep a clear midrange for radio dialogue, no vocals or recognizable existing motifs; 90-second seamless loop.” |
| `flagship_reveal_music` / `SFX/ChapterOne/Music/flagship_reveal_music.ogg` | Mothership and armada reveal; 45-90 s seamless loop; global | Slow reveal with weight and scale, not a heroic fanfare. **Prompt:** “Compose original ominous capital-ship reveal music: long low harmonic rise, sparse metallic texture and a sense of overwhelming scale, no jump-scare hit, vocals, or familiar motifs; 60-second seamless loop.” |
| `escape_music` / `SFX/ChapterOne/Music/escape_music.ogg` | Armada pursuit and extraction; 60-120 s seamless loop; global | Urgent but controlled escape momentum. **Prompt:** “Compose original urgent spacecraft escape underscore: steady escalating pulse, dark harmony and room for radio speech, avoid victory fanfare and avoid a fixed ending; 90-second seamless loop.” |
| `chapter_ending_music` / `SFX/ChapterOne/Music/chapter_ending_music.ogg` | Player failure and anomaly ending; 45-90 s seamless loop; global | Unresolved, disorienting ending bed. **Prompt:** “Compose original unresolved science-fiction chapter ending music: sparse sustained tones, unstable harmony and a quiet sense of discovery, no resolution, vocals, or recognizable franchise motifs; 60-second seamless loop.” |

## Required voice recordings

All seven voice files are **missing**. Captions do not depend on these files:
each line displays for its configured duration when the voice is unavailable.
Record each line as a separate clean take, with no baked-in radio effect; the
game applies filtering and ducking.

| Voice ID / file | Speaker direction and configured line |
| --- | --- |
| `opening_support_leader` / `SFX/ChapterOne/Voices/voice_opening_support_leader.ogg` | Support squad leader, urgent and breathless but intelligible. “Everyone, watch out! Varkon forces are attempting to break through the defensive line... Damn it, we need immediate support!” |
| `opening_player` / `SFX/ChapterOne/Voices/voice_opening_player.ogg` | Player squadron leader, calm and decisive. “This is the support squadron leader. We've reached your position. The support team is now moving to cover the front!” |
| `opening_secret_agent` / `SFX/ChapterOne/Voices/voice_opening_secret_agent.ogg` | Secret agent, clipped command delivery. “Keep the fighters away from the battleship! Don't let them cross!” |
| `flagship_tarik` / `SFX/ChapterOne/Voices/voice_flagship_tarik.ogg` | Tarik, stunned and fearful. “The mothership is surrounded! My radar is filled with Varkon fighters!” |
| `flagship_secret_agent` / `SFX/ChapterOne/Voices/voice_flagship_secret_agent.ogg` | Secret agent, controlled emergency command. “That's their mothership, with an entire armada behind it. Break off and run for extraction!” |
| `flagship_tarik_panic` / `SFX/ChapterOne/Voices/voice_flagship_tarik_panic.ogg` | Tarik, panic rising, not shouting over the words. “They're coming right for us! We can't take on that many ships!” |
| `flagship_player` / `SFX/ChapterOne/Voices/voice_flagship_player.ogg` | Player squadron leader, urgent but steady. “All ships, fall back to the extraction point. Boost and keep moving!” |

## Optional additions

These are not referenced by the current event map and are not needed to play
the chapter:

| Optional asset | Suggested use and prompt |
| --- | --- |
| `SFX/ChapterOne/wingman_acknowledgement.wav` | Optional short friendly-radio acknowledgement. **Prompt:** “Create an original soft two-tone acknowledgement for a friendly fighter radio, no speech, no alarm character, 0.4 seconds, mono.” |
| `SFX/ChapterOne/distant_debris_field.wav` | Optional additional late-battle ambience layer. **Prompt:** “Create an original very distant field of slow metallic debris and faint hull resonance in space, no explosions or voices, 30-second seamless stereo loop.” |

## Runtime event handling

- `ChapterOneAudioDirector` maps event IDs to the paths above, uses pooled
  global and positional one-shots, tracks loops, reports missing files once,
  and stops campaign playback when the scene exits.
- The temporary `ChapterRadio` bus applies a 4.2 kHz low-pass filter and routes
  to `Master`; it is removed on scene exit. Radio dialogue ducks music by 8 dB.
- The chapter-entry menu button reuses the existing menu hover/press sounds.
  The existing menu background track does not play during the campaign.
- Current implementation expects the listed filenames exactly. Import assets
  in Godot and verify every event at its actual trigger before balancing the
  final mix.
