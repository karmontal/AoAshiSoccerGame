extends Node
## SahraPlay animated logo intro (~3 s, skippable). Set as the project's main scene;
## it plays the studio logo, then switches to `next_scene`.
## Everything is time-driven from `_t`, so the motion is easy to tweak in one place.

@export_file("*.tscn") var next_scene: String = ""
## true = SahraPlay Live look (pink + cyan live dot + LIVE badge) for TikTok LIVE games.
@export var live: bool = false

const NIGHT_TOP := Color("1A1435")
const NIGHT_BOTTOM := Color("100C22")
const PLAY_ACCENT := Color("FFB547")
const EMBER := Color("FF5A4E")
const STAR := Color("F4EFFF")
const LIVE_PINK := Color("FF3366")
const LIVE_CYAN := Color("3BE8E0")

const END_TIME := 3.0
## When the chime starts (its bell lands 0.4 s later, on the logo burst).
const CHIME_TIME := 0.15
## Played on the first of these buses that exists (never created at runtime).
const SOUND_BUSES: Array[String] = ["UI", "SFX", "Master"]
const EXIT_START := 2.4
## Live dot centre/radius inside glyph_*.png, in texture pixels (from the brand SVG).
const DOT_POS := Vector2(811.0, 107.0)
const DOT_R := 79.0
const DOT_RING := 26.0

const SHINE_SHADER := """
shader_type canvas_item;
uniform float progress = 0.0;
void fragment() {
	vec4 c = COLOR; // already texture * modulate in Godot 4
	float d = UV.x + UV.y * 0.55 - (progress * 2.3 - 0.5);
	float band = smoothstep(0.13, 0.0, abs(d));
	COLOR = vec4(mix(c.rgb, vec3(1.0), band * 0.75), c.a);
}
"""

var _t := 0.0
var _done := false
var _unit := 1080.0
var _accent := PLAY_ACCENT

var _bg: TextureRect
var _stage: Node2D
var _glow: Sprite2D
var _fx: Node2D
var _glyph: Sprite2D
var _shine: ShaderMaterial
var _dot: Node2D
var _wordmark: Sprite2D
var _badge: Sprite2D
var _sparks: Array = []
var _chime: AudioStreamPlayer
var _chimed := false


func _ready() -> void:
	# Headless runs (tests, CI imports) skip straight to the game.
	if DisplayServer.get_name() == "headless":
		_finish.call_deferred()
		return
	_accent = LIVE_PINK if live else PLAY_ACCENT
	_build()
	_layout()
	get_viewport().size_changed.connect(_layout)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var colors: Array = [_accent, STAR, LIVE_CYAN if live else EMBER]
	for i in 16:
		var a := TAU * float(i) / 16.0 + rng.randf_range(-0.15, 0.15)
		_sparks.append({"dir": Vector2.from_angle(a), "dist": rng.randf_range(0.34, 0.52),
				"size": rng.randf_range(0.006, 0.013), "color": colors[i % colors.size()]})
	_apply(0.0)


func _build() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 100
	add_child(layer)

	var grad := Gradient.new()
	grad.set_color(0, NIGHT_TOP)
	grad.set_color(1, NIGHT_BOTTOM)
	var bg_tex := GradientTexture2D.new()
	bg_tex.gradient = grad
	bg_tex.fill_from = Vector2(0.5, 0.0)
	bg_tex.fill_to = Vector2(0.5, 1.0)
	bg_tex.width = 8
	bg_tex.height = 256
	_bg = TextureRect.new()
	_bg.texture = bg_tex
	_bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_bg.stretch_mode = TextureRect.STRETCH_SCALE
	_bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(_bg)

	_stage = Node2D.new()
	_stage.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	layer.add_child(_stage)

	var glow_grad := Gradient.new()
	glow_grad.set_color(0, Color(_accent, 0.42))
	glow_grad.set_color(1, Color(_accent, 0.0))
	var glow_tex := GradientTexture2D.new()
	glow_tex.gradient = glow_grad
	glow_tex.fill = GradientTexture2D.FILL_RADIAL
	glow_tex.fill_from = Vector2(0.5, 0.5)
	glow_tex.fill_to = Vector2(1.0, 0.5)
	glow_tex.width = 256
	glow_tex.height = 256
	_glow = Sprite2D.new()
	_glow.texture = glow_tex
	_stage.add_child(_glow)

	_fx = Node2D.new()
	_fx.draw.connect(_draw_fx)
	_stage.add_child(_fx)

	var dir: String = get_script().resource_path.get_base_dir()
	_glyph = Sprite2D.new()
	_glyph.texture = load(dir + ("/glyph_live.png" if live else "/glyph_play.png"))
	var sh := Shader.new()
	sh.code = SHINE_SHADER
	_shine = ShaderMaterial.new()
	_shine.shader = sh
	_glyph.material = _shine
	_stage.add_child(_glyph)
	# Child of the glyph (shares its transform) but drawn without the shine shader.
	_dot = Node2D.new()
	_dot.draw.connect(_draw_dot)
	_glyph.add_child(_dot)

	_wordmark = Sprite2D.new()
	_wordmark.texture = load(dir + ("/wordmark_live.png" if live else "/wordmark_play.png"))
	_stage.add_child(_wordmark)

	_chime = AudioStreamPlayer.new()
	_chime.stream = load(dir + "/chime.wav")
	_chime.volume_db = -4.0
	for bus in SOUND_BUSES:
		if AudioServer.get_bus_index(bus) != -1:
			_chime.bus = bus
			break
	add_child(_chime)

	if live:
		_badge = Sprite2D.new()
		_badge.texture = load(dir + "/live_badge.png")
		_stage.add_child(_badge)


func _layout() -> void:
	var size := get_viewport().get_visible_rect().size
	_unit = minf(size.x, size.y)
	_stage.position = size * 0.5


func _unhandled_input(event: InputEvent) -> void:
	var pressed := (event is InputEventKey or event is InputEventMouseButton \
			or event is InputEventScreenTouch or event is InputEventJoypadButton) and event.is_pressed()
	if pressed and _t < EXIT_START:
		_t = EXIT_START
		_chimed = true
		get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	if _done or _stage == null:
		return
	_t += delta
	if not _chimed and _t >= CHIME_TIME and _t < EXIT_START:
		_chimed = true
		_chime.play()
	_apply(_t)
	if _t >= END_TIME:
		_finish()


func _apply(t: float) -> void:
	var u := _unit
	# Glyph: pops in with overshoot and a small twist, then breathes.
	var gk := _seg(t, 0.15, 0.75)
	var glyph_w := 0.48 * u
	var gs := glyph_w / float(_glyph.texture.get_width())
	var breathe := 1.0 + 0.012 * sin(maxf(t - 0.75, 0.0) * 5.0)
	_glyph.scale = Vector2.ONE * gs * lerpf(0.25, 1.0, _back(gk)) * breathe
	_glyph.rotation = lerpf(-0.35, 0.0, _ease_out(gk))
	_glyph.modulate.a = clampf(gk * 3.0, 0.0, 1.0)
	_glyph.position = Vector2(0, -0.09 * u)
	_shine.set_shader_parameter("progress", _seg(t, 1.25, 1.85))

	# Soft glow behind the logo.
	_glow.position = _glyph.position
	_glow.scale = Vector2.ONE * (1.05 * u / 256.0) * (1.0 + 0.04 * sin(t * 3.0))
	_glow.modulate.a = _ease_out(_seg(t, 0.3, 0.9))

	# Wordmark (+ LIVE badge) rises in under the logo.
	var wk := _ease_out(_seg(t, 0.8, 1.25))
	var wm_w := 0.52 * u
	var ws := wm_w / float(_wordmark.texture.get_width())
	_wordmark.scale = Vector2.ONE * ws
	var wy := 0.26 * u + (1.0 - wk) * 0.05 * u
	_wordmark.modulate.a = wk
	if _badge:
		var bs := ws * 0.62
		var bw := _badge.texture.get_width() * bs
		var gap := 0.025 * u
		var total := wm_w + gap + bw
		_wordmark.position = Vector2(-total * 0.5 + wm_w * 0.5, wy)
		var bk := _seg(t, 1.15, 1.45)
		_badge.position = Vector2(total * 0.5 - bw * 0.5, 0.26 * u - 0.004 * u)
		_badge.scale = Vector2.ONE * bs * _back(bk)
		_badge.modulate.a = clampf(bk * 3.0, 0.0, 1.0)
	else:
		_wordmark.position = Vector2(0, wy)

	# Exit: everything fades and drifts slightly forward.
	var ek := _ease_in(_seg(t, EXIT_START, END_TIME - 0.1))
	_stage.modulate.a = 1.0 - ek
	_stage.scale = Vector2.ONE * (1.0 + 0.05 * ek)
	_fx.queue_redraw()
	_dot.queue_redraw()


func _draw_fx() -> void:
	var u := _unit
	var c := _glyph.position
	# Shock ring when the logo lands.
	var rk := _seg(_t, 0.55, 1.15)
	if rk > 0.0 and rk < 1.0:
		var r := lerpf(0.2, 0.62, _ease_out(rk)) * u
		_fx.draw_arc(c, r, 0.0, TAU, 96, Color(_accent, 0.55 * (1.0 - rk)), 0.012 * u * (1.0 - rk) + 1.0, true)
	# Sparks flying outwards.
	var sk := _seg(_t, 0.55, 1.35)
	if sk > 0.0 and sk < 1.0:
		for s in _sparks:
			var p: Vector2 = c + s["dir"] * lerpf(0.2, s["dist"], _ease_out(sk)) * u
			var col: Color = s["color"]
			_fx.draw_circle(p, s["size"] * u * (1.0 - sk * 0.7), Color(col, 1.0 - sk))


func _draw_dot() -> void:
	if not live:
		return
	# Drawn in the glyph's local (texture) space, centred on the sprite.
	var p := DOT_POS - _glyph.texture.get_size() * 0.5
	var dk := _seg(_t, 0.85, 1.1)
	if dk <= 0.0:
		return
	var s := _back(dk)
	for start in [1.1, 1.7]:
		var pk := _seg(_t, start, start + 0.6)
		if pk > 0.0 and pk < 1.0:
			_dot.draw_arc(p, DOT_R * lerpf(1.0, 2.6, _ease_out(pk)), 0.0, TAU, 48,
					Color(LIVE_CYAN, 0.8 * (1.0 - pk)), 10.0 * (1.0 - pk) + 2.0, true)
	_dot.draw_circle(p, (DOT_R + DOT_RING) * s, NIGHT_BOTTOM)
	_dot.draw_circle(p, DOT_R * s, LIVE_CYAN)


func _finish() -> void:
	if _done:
		return
	_done = true
	if next_scene != "":
		get_tree().change_scene_to_file(next_scene)


static func _seg(t: float, a: float, b: float) -> float:
	return clampf((t - a) / (b - a), 0.0, 1.0)


static func _ease_out(x: float) -> float:
	return 1.0 - pow(1.0 - x, 3.0)


static func _ease_in(x: float) -> float:
	return x * x * x


static func _back(x: float) -> float:
	var c1 := 1.9
	var c3 := c1 + 1.0
	return 1.0 + c3 * pow(x - 1.0, 3.0) + c1 * pow(x - 1.0, 2.0)
