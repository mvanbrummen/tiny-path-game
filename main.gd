extends Node2D
# =============================================================
# Tiny Paths - Level One
# Godot 4 port of the HTML5 game in ../ergo-test/
# Mechanics, timings and layout are ported 1:1 from game.js.
# =============================================================

# ---------- Game constants (game.js) ----------
const WIDTH := 480
const HEIGHT := 272
const TILE := 16
const COLS := 30
const ROWS := 17
const GROUND_Y := 11
const START_X := 2 * TILE
const GOAL_CENTER_X := 26 * TILE + 8
const WALK_STOP_X := GOAL_CENTER_X - 6
const GRAVITY_INTERVAL := 0.65
const SOFT_DROP_INTERVAL := 0.055
const LOCK_DELAY := 0.38
const MAX_DELTA := 0.05

const SHAPES := [
	[Vector2i(0, 0), Vector2i(1, 0), Vector2i(2, 0), Vector2i(1, 1)],
	[Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1), Vector2i(1, 2)],
	[Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1), Vector2i(2, 1)],
	[Vector2i(0, 0), Vector2i(0, 1), Vector2i(1, 1), Vector2i(0, 2)],
]

const HOLE_POSITIONS := [Vector2i(7, GROUND_Y), Vector2i(18, GROUND_Y)]

const DROP_CONFIG := [
	{"x": 4, "y": 0, "rotation": 0},
	{"x": 15, "y": 0, "rotation": 3},
]

# ---------- Page layout constants (style.css) ----------
const WIN_W := 1120
const WIN_H := 740
const CONTENT := Rect2(36, 118, 750, 425)  # 750/480 = 1.5625 exact scale
const PANEL_RECT := Rect2(812, 118, 276, 445)
const BADGE_RECT := Rect2(WIN_W - 32 - 160, 34, 160, 58)

# ---------- Game state (game.js) ----------
var locked_pieces: Array = []
var current_piece = null  # Dictionary {x, y, rotation} or null
var next_index := 0
var mode := "intro"  # intro | playing | ready | walking | failed | won
var drop_counter := 0.0
var lock_timer := 0.0
var ready_timer := 0.0
var failure_timer := 0.0
var elapsed := 0.0
var win_elapsed := 0.0
var particles: Array = []
var walker := {}
var held_down := false
var hole_cells := {}

# ---------- UI references ----------
var game_view: Control
var next_preview: Control
var piece_progress_label: Label
var status_label: Label
var start_overlay: ColorRect
var end_overlay: ColorRect
var end_icon_label: Label
var end_eyebrow_label: Label
var end_title_label: Label
var end_text_label: Label
var end_button: Button
var start_button: Button
var restart_button: Button

var _palette := {}

func _init() -> void:
	for hole in HOLE_POSITIONS:
		for cell in SHAPES[0]:
			hole_cells[Vector2i(hole.x + cell.x, hole.y + cell.y)] = true

func _ready() -> void:
	_build_ui()
	reset_game(false)

# ---------- Color helpers ----------
func _col(hex: String) -> Color:
	if not _palette.has(hex):
		_palette[hex] = Color.from_string(hex, Color.MAGENTA)
	return _palette[hex]

func _a(hex: String, alpha: float) -> Color:
	var c := _col(hex)
	c.a = alpha
	return c

# ---------- Piece helpers (game.js) ----------
func cells_for(piece: Dictionary, px := -9999, py := -9999, rot := -9999) -> Array:
	if px == -9999:
		px = piece["x"]
	if py == -9999:
		py = piece["y"]
	if rot == -9999:
		rot = piece["rotation"]
	var out: Array = []
	for cell in SHAPES[rot]:
		out.append(Vector2i(px + cell.x, py + cell.y))
	return out

func is_hole_cell(x: int, y: int) -> bool:
	return hole_cells.has(Vector2i(x, y))

func is_ground_cell(x: int, y: int) -> bool:
	return x >= 0 and x < COLS and y >= GROUND_Y and y < ROWS and not is_hole_cell(x, y)

func locked_piece_at(x: int, y: int) -> bool:
	for piece in locked_pieces:
		for cell in cells_for(piece):
			if cell.x == x and cell.y == y:
				return true
	return false

func is_solid_cell(x: int, y: int) -> bool:
	return is_ground_cell(x, y) or locked_piece_at(x, y)

func collides(piece: Dictionary, px: int, py: int, rot: int) -> bool:
	for cell in cells_for(piece, px, py, rot):
		if cell.x < 0 or cell.x >= COLS or cell.y >= ROWS:
			return true
		if cell.y >= 0 and is_solid_cell(cell.x, cell.y):
			return true
	return false

func surface_at_column(column: int) -> int:
	# Returns row*TILE of the first solid cell, or -1 (JS: null).
	if column < 0 or column >= COLS:
		return -1
	for row in ROWS:
		if is_solid_cell(column, row):
			return row * TILE
	return -1

func path_is_complete() -> bool:
	for column in range(2, 27):
		if surface_at_column(column) != GROUND_Y * TILE:
			return false
	return true

func ghost_y_for(piece: Dictionary) -> int:
	var gy: int = piece["y"]
	while not collides(piece, piece["x"], gy + 1, piece["rotation"]):
		gy += 1
	return gy

func _is_hole_filled(hole: Vector2i) -> bool:
	for cell in SHAPES[0]:
		if not locked_piece_at(hole.x + cell.x, hole.y + cell.y):
			return false
	return true

func _create_walker() -> Dictionary:
	return {"x": float(START_X), "y": float(GROUND_Y * TILE), "animation": 0.0}

# ---------- Status / hint (game.js) ----------
func _set_status(message: String) -> void:
	if status_label != null and status_label.text != message:
		status_label.text = message

func update_hint() -> void:
	if mode != "playing" or current_piece == null:
		return
	var matching_hole := false
	var nearby_hole := false
	for hole in HOLE_POSITIONS:
		if hole.x == current_piece["x"]:
			matching_hole = true
		if absi(hole.x - current_piece["x"]) <= 2:
			nearby_hole = true
	if matching_hole:
		if current_piece["rotation"] == 0:
			_set_status("Lined up! Press Space to hard drop.")
		else:
			_set_status("Over the gap. Rotate until the top is flat.")
	elif nearby_hole:
		_set_status("Close. Line the ghost up with the dark gap.")
	else:
		_set_status("Move the falling T over a dark gap.")

# ---------- Particles (game.js) ----------
func spawn_placement_particles(x: float, y: float) -> void:
	var colors := ["#ffe093", "#a9d28d", "#f4eee0", "#e6a15d"]
	for index in 16:
		particles.push_back({
			"x": x, "y": y,
			"vx": (randf() - 0.5) * 55.0,
			"vy": -15.0 - randf() * 40.0,
			"gravity": 75.0,
			"life": 0.55 + randf() * 0.45,
			"size": 2 if randf() > 0.5 else 1,
			"color": _col(colors[index % colors.size()]),
		})

func spawn_confetti() -> void:
	var colors := ["#f6c85f", "#e56b5d", "#a9d28d", "#8bcbc0", "#fff2c7"]
	for index in 80:
		particles.push_back({
			"x": GOAL_CENTER_X + (randf() - 0.5) * 70.0,
			"y": 120.0 + randf() * 20.0,
			"vx": (randf() - 0.5) * 130.0,
			"vy": -35.0 - randf() * 100.0,
			"gravity": 105.0,
			"life": 1.8 + randf() * 1.8,
			"size": 1 + int(floor(randf() * 3.0)),
			"color": _col(colors[index % colors.size()]),
		})

func _update_particles(delta: float) -> void:
	var kept: Array = []
	for p in particles:
		p["life"] -= delta
		p["vy"] += p["gravity"] * delta
		p["x"] += p["vx"] * delta
		p["y"] += p["vy"] * delta
		if p["life"] > 0.0 and p["y"] < HEIGHT + 8.0:
			kept.append(p)
	particles = kept

# ---------- Piece flow (game.js) ----------
func spawn_next_piece() -> void:
	if next_index >= DROP_CONFIG.size():
		current_piece = null
		evaluate_path()
		return
	var config: Dictionary = DROP_CONFIG[next_index]
	current_piece = {"x": config["x"], "y": config["y"], "rotation": config["rotation"]}
	next_index += 1
	drop_counter = 0.0
	lock_timer = 0.0
	if collides(current_piece, current_piece["x"], current_piece["y"], current_piece["rotation"]):
		fail_level("The stack reached the top. Press R to try again.")
		return
	update_hint()
	_update_panel()

func lock_piece() -> void:
	if current_piece == null:
		return
	var cells := cells_for(current_piece)
	var center_x := 0.0
	var center_y := 0.0
	for cell in cells:
		center_x += cell.x * TILE + TILE / 2.0
		center_y += cell.y * TILE + TILE / 2.0
	center_x /= cells.size()
	center_y /= cells.size()

	locked_pieces.push_back(current_piece.duplicate())
	current_piece = null
	spawn_placement_particles(center_x, center_y)

	if next_index < DROP_CONFIG.size():
		spawn_next_piece()
	else:
		evaluate_path()

	_update_panel()

func hard_drop() -> void:
	if mode != "playing" or current_piece == null:
		return
	while not collides(current_piece, current_piece["x"], current_piece["y"] + 1, current_piece["rotation"]):
		current_piece["y"] += 1
	lock_piece()

func step_down() -> void:
	if mode != "playing" or current_piece == null:
		return
	if not collides(current_piece, current_piece["x"], current_piece["y"] + 1, current_piece["rotation"]):
		current_piece["y"] += 1
		drop_counter = 0.0
		lock_timer = 0.0
	else:
		lock_timer = maxf(lock_timer, LOCK_DELAY * 0.6)

func move_current(direction: int) -> void:
	if mode != "playing" or current_piece == null:
		return
	if not collides(current_piece, current_piece["x"] + direction, current_piece["y"], current_piece["rotation"]):
		current_piece["x"] += direction
		lock_timer = 0.0
		update_hint()

func rotate_current(direction: int = 1) -> void:
	if mode != "playing" or current_piece == null:
		return
	var next_rotation: int = (current_piece["rotation"] + direction + SHAPES.size()) % SHAPES.size()
	var kicks := [
		[0, 0], [-1, 0], [1, 0], [-2, 0], [2, 0],
		[0, -1], [-1, -1], [1, -1],
	]
	for kick in kicks:
		var kx: int = kick[0]
		var ky: int = kick[1]
		if not collides(current_piece, current_piece["x"] + kx, current_piece["y"] + ky, next_rotation):
			current_piece["x"] += kx
			current_piece["y"] += ky
			current_piece["rotation"] = next_rotation
			lock_timer = 0.0
			update_hint()
			return

func evaluate_path() -> void:
	current_piece = null
	if path_is_complete():
		mode = "ready"
		ready_timer = 0.8
		_set_status("Both gaps bridged. Pip is ready!")
	else:
		fail_level("The pieces are down, but the path is not flat. Press R to retry.")
	_update_panel()

func fail_level(message: String) -> void:
	current_piece = null
	mode = "failed"
	failure_timer = 0.0
	_set_status(message)
	_update_panel()

func start_walking() -> void:
	mode = "walking"
	_set_status("Pip is on the move\u2026")

func complete_level() -> void:
	mode = "won"
	win_elapsed = 0.0
	walker["x"] = WALK_STOP_X
	_set_status("Pip made it home!")
	spawn_confetti()

func _show_end_overlay(won: bool) -> void:
	end_icon_label.text = "\u2605" if won else "\u21bb"
	end_eyebrow_label.text = "Level complete" if won else "Try another stack"
	end_title_label.text = "Path complete!" if won else "Path blocked"
	end_text_label.text = ("Pip made it home. Nicely bridged." if won
		else "Pip needs a flat path from left to right. Move and rotate the Ts into the gaps.")
	end_button.text = "WALK IT AGAIN" if won else "TRY AGAIN"
	end_overlay.visible = true

func reset_game(start_immediately: bool = true) -> void:
	locked_pieces.clear()
	current_piece = null
	next_index = 0
	drop_counter = 0.0
	lock_timer = 0.0
	ready_timer = 0.0
	failure_timer = 0.0
	win_elapsed = 0.0
	particles.clear()
	walker = _create_walker()
	held_down = false
	end_overlay.visible = false
	start_overlay.visible = not start_immediately
	mode = "playing" if start_immediately else "intro"
	spawn_next_piece()
	if not start_immediately:
		_set_status("Press start when you're ready.")
	_update_panel()

func start_game() -> void:
	if mode != "intro":
		return
	mode = "playing"
	start_overlay.visible = false
	drop_counter = 0.0
	lock_timer = 0.0
	update_hint()
	_update_panel()

func _update_panel() -> void:
	if piece_progress_label == null:
		return
	piece_progress_label.text = "%d / %d" % [mini(next_index, DROP_CONFIG.size()), DROP_CONFIG.size()]
	if next_preview != null:
		next_preview.config = DROP_CONFIG[next_index] if next_index < DROP_CONFIG.size() else null

# ---------- Per-frame update (game.js update()) ----------
func _process(delta: float) -> void:
	delta = minf(delta, MAX_DELTA)
	elapsed += delta
	_update_particles(delta)

	if mode == "playing" and current_piece != null:
		drop_counter += delta
		var interval := SOFT_DROP_INTERVAL if held_down else GRAVITY_INTERVAL
		if drop_counter >= interval:
			drop_counter = 0.0
			if not collides(current_piece, current_piece["x"], current_piece["y"] + 1, current_piece["rotation"]):
				current_piece["y"] += 1
				lock_timer = 0.0
		if current_piece != null and collides(current_piece, current_piece["x"], current_piece["y"] + 1, current_piece["rotation"]):
			lock_timer += delta
			if lock_timer >= LOCK_DELAY:
				lock_piece()
		else:
			lock_timer = 0.0

	if mode == "ready":
		ready_timer -= delta
		if ready_timer <= 0.0:
			start_walking()

	if mode == "walking":
		walker["x"] += 42.0 * delta
		walker["animation"] += delta
		var column := int(floor((walker["x"] + 6.0) / TILE))
		var surface := surface_at_column(column)
		if surface != -1:
			walker["y"] = surface
		if walker["x"] >= WALK_STOP_X:
			complete_level()

	if mode == "failed":
		failure_timer += delta
		if failure_timer > 0.45 and not end_overlay.visible:
			_show_end_overlay(false)

	if mode == "won":
		win_elapsed += delta
		walker["animation"] += delta
		if win_elapsed > 0.85 and not end_overlay.visible:
			_show_end_overlay(true)

	queue_redraw()
	if game_view != null:
		game_view.queue_redraw()

# ---------- Input (game.js keydown/keyup) ----------
func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey:
		if event.pressed:
			_key_pressed(event)
		elif event.keycode == KEY_DOWN:
			held_down = false

func _key_pressed(ev: InputEventKey) -> void:
	var kc: int = ev.keycode
	var is_game_key := kc == KEY_LEFT or kc == KEY_RIGHT or kc == KEY_DOWN \
		or kc == KEY_UP or kc == KEY_SPACE or kc == KEY_X or kc == KEY_Z

	if kc == KEY_R:
		reset_game(true)
		return

	if mode == "intro":
		if is_game_key or kc == KEY_ENTER:
			start_game()
		return

	if mode == "failed" or mode == "won":
		if kc == KEY_ENTER or kc == KEY_SPACE:
			reset_game(true)
		return

	if mode != "playing":
		return

	match kc:
		KEY_LEFT:
			move_current(-1)
		KEY_RIGHT:
			move_current(1)
		KEY_DOWN:
			if not held_down and not ev.echo:
				step_down()
			held_down = true
		KEY_UP, KEY_X:
			if not ev.echo:
				rotate_current(1)
		KEY_Z:
			if not ev.echo:
				rotate_current(-1)
		KEY_SPACE:
			if not ev.echo:
				hard_drop()

# =============================================================
# UI construction (mirrors index.html / style.css layout)
# =============================================================

func _make_label(text: String, font_size: int, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", color)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l

func _make_separator() -> ColorRect:
	var s := ColorRect.new()
	s.color = _col("#4b3d54")
	s.custom_minimum_size = Vector2(0, 2)
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return s

func _make_button(text: String, bg: String, fg: String, font_size: int, shadow_px: int) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", font_size)
	b.add_theme_color_override("font_color", _col(fg))
	b.add_theme_color_override("font_hover_color", _col(fg))
	b.add_theme_color_override("font_pressed_color", _col(fg))
	var sb := StyleBoxFlat.new()
	sb.bg_color = _col(bg)
	sb.set_border_width_all(2)
	sb.border_color = _col("#17131f")
	sb.shadow_color = _col("#17131f")
	sb.shadow_size = shadow_px
	sb.content_margin_left = 10.0
	sb.content_margin_right = 10.0
	sb.content_margin_top = 8.0
	sb.content_margin_bottom = 8.0
	b.add_theme_stylebox_override("normal", sb)
	var sb_hover := sb.duplicate()
	sb_hover.bg_color = _col(bg).lightened(0.08)
	b.add_theme_stylebox_override("hover", sb_hover)
	var sb_press := sb.duplicate()
	sb_press.bg_color = _col(bg).darkened(0.08)
	sb_press.shadow_size = 1
	b.add_theme_stylebox_override("pressed", sb_press)
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	return b

func _control_row(keys_text: String, action_text: String) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var keys := _make_label(keys_text, 10, _col("#fff2c7"))
	row.add_child(keys)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(spacer)
	var action := _make_label(action_text, 10, _col("#c7b8b0"))
	row.add_child(action)
	return row

func _build_ui() -> void:
	_build_topbar()
	_build_game_frame()
	_build_side_panel()
	_build_overlays()
	_build_help_and_footer()

func _build_topbar() -> void:
	var eyebrow := _make_label("A TINY PUZZLE WALK", 11, _col("#f6c85f"))
	eyebrow.position = Vector2(32, 30)
	add_child(eyebrow)

	var title_shadow := _make_label("Tiny Paths", 40, _col("#120f19"))
	title_shadow.position = Vector2(35, 47)
	add_child(title_shadow)
	var title := _make_label("Tiny Paths", 40, _col("#fff2c7"))
	title.position = Vector2(32, 44)
	add_child(title)

	var badge := PanelContainer.new()
	badge.position = BADGE_RECT.position
	badge.size = BADGE_RECT.size
	var bsb := StyleBoxFlat.new()
	bsb.bg_color = _col("#30283e")
	bsb.set_border_width_all(2)
	bsb.border_color = _col("#66516a")
	bsb.content_margin_left = 15.0
	bsb.content_margin_right = 15.0
	bsb.content_margin_top = 11.0
	bsb.content_margin_bottom = 11.0
	badge.add_theme_stylebox_override("panel", bsb)
	add_child(badge)
	var bvb := VBoxContainer.new()
	bvb.alignment = BoxContainer.ALIGNMENT_CENTER
	badge.add_child(bvb)
	var bl1 := _make_label("LEVEL 01", 11, _col("#f6c85f"))
	bl1.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	bvb.add_child(bl1)
	var bl2 := _make_label("First Steps", 14, _col("#fff2c7"))
	bl2.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	bvb.add_child(bl2)

func _build_game_frame() -> void:
	# Clipping container for the scaled 480x272 game view.
	var frame_clip := Control.new()
	frame_clip.position = CONTENT.position
	frame_clip.size = CONTENT.size
	frame_clip.clip_contents = true
	frame_clip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(frame_clip)

	game_view = Control.new()
	game_view.scale = Vector2(CONTENT.size.x / float(WIDTH), CONTENT.size.y / float(HEIGHT))
	game_view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	game_view.set_script(load("res://game_view.gd"))
	game_view.game = self
	frame_clip.add_child(game_view)

func _build_side_panel() -> void:
	var box := VBoxContainer.new()
	box.position = PANEL_RECT.position + Vector2(18, 16)
	box.size = Vector2(PANEL_RECT.size.x - 36, PANEL_RECT.size.y - 32)
	box.add_theme_constant_override("separation", 10)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(box)

	var job_label := _make_label("THE JOB", 11, _col("#f6c85f"))
	box.add_child(job_label)
	var job_title := _make_label("Bridge the gaps", 19, _col("#fff2c7"))
	box.add_child(job_title)
	var job_desc := _make_label("Drop two T pieces into the dark gaps. Flat tops make Pip's path.", 12, _col("#c7b8b0"))
	job_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	job_desc.custom_minimum_size = Vector2(box.size.x, 0)
	box.add_child(job_desc)

	box.add_child(_make_separator())

	var stats := HBoxContainer.new()
	stats.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stats.add_theme_constant_override("separation", 14)
	box.add_child(stats)

	var stats_left := VBoxContainer.new()
	stats_left.add_child(_make_label("PIECE", 9, _col("#f6c85f")))
	piece_progress_label = _make_label("1 / 2", 23, _col("#fff2c7"))
	stats_left.add_child(piece_progress_label)
	stats.add_child(stats_left)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stats.add_child(spacer)

	var stats_right := VBoxContainer.new()
	stats_right.custom_minimum_size = Vector2(74, 0)
	var next_label := _make_label("NEXT", 9, _col("#f6c85f"))
	next_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	stats_right.add_child(next_label)
	next_preview = Control.new()
	next_preview.set_script(load("res://next_preview.gd"))
	next_preview.shapes = SHAPES
	next_preview.custom_minimum_size = Vector2(74, 50)
	stats_right.add_child(next_preview)
	stats.add_child(stats_right)

	box.add_child(_make_separator())

	box.add_child(_make_label("CONTROLS", 11, _col("#f6c85f")))
	box.add_child(_control_row("\u2190 / \u2192", "Move"))
	box.add_child(_control_row("\u2191 / X", "Rotate"))
	box.add_child(_control_row("\u2193", "Soft drop"))
	box.add_child(_control_row("Space", "Hard drop"))

	restart_button = _make_button("Restart level  R", "#493b52", "#fff2c7", 11, 3)
	restart_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	restart_button.pressed.connect(_on_restart_pressed)
	box.add_child(restart_button)

	var status_box := PanelContainer.new()
	status_box.custom_minimum_size = Vector2(0, 48)
	var ssb := StyleBoxFlat.new()
	ssb.bg_color = _col("#292233")
	ssb.border_width_left = 3
	ssb.border_color = _col("#766073")
	ssb.content_margin_left = 10.0
	ssb.content_margin_right = 10.0
	ssb.content_margin_top = 10.0
	ssb.content_margin_bottom = 10.0
	status_box.add_theme_stylebox_override("panel", ssb)
	status_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(status_box)
	status_label = _make_label("Press start when you're ready.", 11, _col("#c7b8b0"))
	status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	status_box.add_child(status_label)

func _make_card() -> PanelContainer:
	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(340, 0)
	var csb := StyleBoxFlat.new()
	csb.bg_color = _col("#fff2c7")
	csb.set_border_width_all(4)
	csb.border_color = _col("#30243a")
	csb.content_margin_left = 23.0
	csb.content_margin_right = 23.0
	csb.content_margin_top = 23.0
	csb.content_margin_bottom = 23.0
	card.add_theme_stylebox_override("panel", csb)
	return card

func _build_overlays() -> void:
	# Start overlay
	start_overlay = ColorRect.new()
	start_overlay.position = CONTENT.position - Vector2(4, 4)
	start_overlay.size = CONTENT.size + Vector2(8, 8)
	start_overlay.color = _a("#1b1422", 0.78)
	add_child(start_overlay)

	var start_center := CenterContainer.new()
	start_center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	start_overlay.add_child(start_center)
	var start_card := _make_card()
	start_center.add_child(start_card)
	var svb := VBoxContainer.new()
	svb.add_theme_constant_override("separation", 10)
	start_card.add_child(svb)

	var s_eyebrow := _make_label("LEVEL 01 \u00b7 FIRST STEPS", 11, _col("#9a5b40"))
	s_eyebrow.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	svb.add_child(s_eyebrow)
	var s_title := _make_label("Ready to drop?", 23, _col("#30243a"))
	s_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	svb.add_child(s_title)
	var s_body := _make_label("Two Ts will fall, one at a time. Fill both gaps to make Pip a path.", 12, _col("#30243a"))
	s_body.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	s_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	s_body.custom_minimum_size = Vector2(294, 0)
	svb.add_child(s_body)
	var s_small := _make_label("or press an arrow key", 9, _col("#755d66"))
	s_small.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	svb.add_child(s_small)
	start_button = _make_button("START LEVEL", "#f6c85f", "#2a2130", 12, 4)
	start_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	start_button.pressed.connect(start_game)
	svb.add_child(start_button)

	# End overlay
	end_overlay = ColorRect.new()
	end_overlay.position = CONTENT.position - Vector2(4, 4)
	end_overlay.size = CONTENT.size + Vector2(8, 8)
	end_overlay.color = _a("#1b1422", 0.78)
	end_overlay.visible = false
	add_child(end_overlay)

	var end_center := CenterContainer.new()
	end_center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	end_overlay.add_child(end_center)
	var end_card := _make_card()
	end_center.add_child(end_card)
	var evb := VBoxContainer.new()
	evb.add_theme_constant_override("separation", 10)
	end_card.add_child(evb)

	end_icon_label = _make_label("\u2605", 35, _col("#d78543"))
	end_icon_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	evb.add_child(end_icon_label)
	end_eyebrow_label = _make_label("Level complete", 11, _col("#9a5b40"))
	end_eyebrow_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	evb.add_child(end_eyebrow_label)
	end_title_label = _make_label("Path complete!", 23, _col("#30243a"))
	end_title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	evb.add_child(end_title_label)
	end_text_label = _make_label("Pip made it home. Nicely bridged.", 12, _col("#30243a"))
	end_text_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	end_text_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	end_text_label.custom_minimum_size = Vector2(294, 0)
	evb.add_child(end_text_label)
	end_button = _make_button("WALK IT AGAIN", "#f6c85f", "#2a2130", 12, 4)
	end_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	end_button.pressed.connect(_on_restart_pressed)
	evb.add_child(end_button)

func _on_restart_pressed() -> void:
	reset_game(true)

func _build_help_and_footer() -> void:
	var help := _make_label("\u2190\u2192 move    \u2193 soft drop    \u2191 rotate    Space hard drop    R restart", 10, _col("#c7b8b0"))
	help.position = Vector2(CONTENT.position.x, CONTENT.end.y + 14)
	add_child(help)

	var footer := _make_label("Pip's rule:  every gap is a puzzle, not a problem.", 10, _col("#857589"))
	footer.position = Vector2(0, WIN_H - 34)
	footer.size = Vector2(WIN_W, 20)
	footer.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(footer)

# =============================================================
# Rendering - page chrome (game.js drawBackground etc.)
# =============================================================

func _rect(c: CanvasItem, x: float, y: float, w: float, h: float, hex: String) -> void:
	c.draw_rect(Rect2(roundi(x), roundi(y), w, h), _col(hex))

func _rect_a(c: CanvasItem, x: float, y: float, w: float, h: float, hex: String, alpha: float) -> void:
	c.draw_rect(Rect2(roundi(x), roundi(y), w, h), _a(hex, alpha))

func _poly(c: CanvasItem, pts: Array, hex: String) -> void:
	var arr := PackedVector2Array()
	for p in pts:
		arr.append(Vector2(p[0], p[1]))
	c.draw_colored_polygon(arr, _col(hex))

func _poly_v(c: CanvasItem, pts: Array, hex: String) -> void:
	c.draw_colored_polygon(PackedVector2Array(pts), _col(hex))

func _draw() -> void:
	# Page background: --night with an 8px grid overlay.
	draw_rect(Rect2(0, 0, WIN_W, WIN_H), _col("#211c2e"))
	var grid := Color(1, 1, 1, 0.018)
	var gx := 0
	while gx <= WIN_W:
		draw_line(Vector2(gx, 0), Vector2(gx, WIN_H), grid, 1.0)
		gx += 8
	var gy := 0
	while gy <= WIN_H:
		draw_line(Vector2(0, gy), Vector2(WIN_W, gy), grid, 1.0)
		gy += 8

	# Game frame: shadow 8px, ring 3px #66516a, border 4px #17131f.
	var border := CONTENT.grow(4)
	var ring := CONTENT.grow(7)
	draw_rect(Rect2(border.position + Vector2(8, 8), border.size), _col("#120f19"))
	draw_rect(ring, _col("#66516a"))
	draw_rect(border, _col("#17131f"))

	# Level badge shadow (4px 4px 0 #17131f).
	draw_rect(Rect2(BADGE_RECT.position + Vector2(4, 4), BADGE_RECT.size), _col("#17131f"))

	# Side panel: shadow 6px, border 3px #17131f, bg #30283e.
	draw_rect(Rect2(PANEL_RECT.position + Vector2(6, 6), PANEL_RECT.size), _col("#17131f"))
	draw_rect(PANEL_RECT, _col("#17131f"))
	draw_rect(PANEL_RECT.grow(-3), _col("#30283e"))

func _cloud(c: CanvasItem, x: float, y: float) -> void:
	_rect(c, x + 6, y, 18, 4, "#eef3d4")
	_rect(c, x, y + 4, 36, 7, "#eef3d4")
	_rect(c, x + 5, y + 11, 28, 3, "#d4e3c3")
	_rect(c, x + 24, y - 3, 8, 4, "#eef3d4")

func _pine(c: CanvasItem, x: float, base: float, height: float, hex: String) -> void:
	var levels := int(floor(height / 5.0))
	_rect(c, x - 1, base - 5, 3, 6, "#57463e")
	for level in levels:
		var width := 5.0 + level * 3.0
		_rect(c, x - floori(width / 2.0), base - height + level * 5.0, width, 6, hex)

func _draw_background(c: CanvasItem) -> void:
	_rect(c, 0, 0, WIDTH, HEIGHT, "#8bcbc0")
	_rect(c, 0, 78, WIDTH, 56, "#a5d5b5")
	_rect(c, 0, 128, WIDTH, 48, "#c5dda0")

	# Sun
	_rect(c, 38, 26, 20, 4, "#ffe6a0")
	_rect(c, 32, 30, 32, 16, "#ffe6a0")
	_rect(c, 36, 46, 24, 4, "#ffe6a0")
	_rect(c, 38, 30, 20, 14, "#fff0b2")

	# Drifting clouds
	var first_cloud_x := fmod(elapsed * 2.0 + 80.0, float(WIDTH + 100)) - 60.0
	var second_cloud_x := fmod(elapsed * 1.3 + 310.0, float(WIDTH + 120)) - 60.0
	_cloud(c, first_cloud_x, 40)
	_cloud(c, second_cloud_x, 68)
	_cloud(c, 178, 24)

	# Mountain ranges
	_poly(c, [
		[0, 176], [0, 148], [28, 119], [53, 137], [84, 103],
		[121, 136], [151, 116], [190, 143], [226, 109], [272, 138],
		[311, 112], [351, 139], [390, 117], [433, 138], [480, 116],
		[480, 176],
	], "#79a486")
	_poly(c, [
		[0, 176], [0, 158], [43, 134], [78, 151], [125, 126],
		[168, 153], [214, 131], [257, 154], [307, 129], [350, 151],
		[398, 133], [440, 151], [480, 137], [480, 176],
	], "#5f8d71")

	_pine(c, 46, 176, 26, "#46745f")
	_pine(c, 135, 176, 21, "#46745f")
	_pine(c, 256, 176, 28, "#46745f")
	_pine(c, 359, 176, 23, "#46745f")
	_pine(c, 469, 176, 28, "#46745f")

func _draw_hole_backing(c: CanvasItem) -> void:
	for hole_raw in HOLE_POSITIONS:
		var hole: Vector2i = hole_raw
		var x: int = hole.x * TILE
		var y: int = hole.y * TILE
		_rect(c, x, y, TILE * 3, TILE * 2, "#342b39")
		_rect(c, x + 7, y + 24, 6, 3, "#453342")
		_rect(c, x + 33, y + 18, 5, 2, "#453342")
		_rect(c, x + 20, y + 29, 4, 2, "#241e2b")

func _draw_ground_tile(c: CanvasItem, column: int, row: int) -> void:
	var x := column * TILE
	var y := row * TILE
	var top := row == GROUND_Y

	_rect(c, x, y, TILE, TILE, "#81503e" if top else "#734337")

	if top:
		_rect(c, x, y, TILE, 4, "#4e7746")
		_rect(c, x, y, TILE, 1, "#91b85a")
		_rect(c, x + 2, y + 2, 5, 2, "#6c974d")
		if (column * 5 + 2) % 7 == 0:
			_rect(c, x + 11, y - 2, 1, 3, "#4e7746")
			_rect(c, x + 12, y - 3, 1, 3, "#6c974d")
		if column == 4 or column == 23:
			_rect(c, x + 6, y - 3, 1, 3, "#4e7746")
			_rect(c, x + 5, y - 4, 3, 2, "#fff0b2")
			_rect(c, x + 6, y - 5, 1, 1, "#e5a15d")
	else:
		var stone := (column * 11 + row * 7) % 9
		_rect(c, x + 2 + stone, y + 4, 3, 2, "#8b5943")
		_rect(c, x + 10 - (stone % 4), y + 11, 2, 2, "#5d3833")
		if (column + row) % 3 == 0:
			_rect(c, x + 4, y + 7, 1, 2, "#946048")
			_rect(c, x + 12, y + 3, 1, 2, "#5d3833")

	if is_hole_cell(column + 1, row):
		_rect(c, x + 14, y, 2, TILE, "#54342f")
	if is_hole_cell(column - 1, row):
		_rect(c, x, y, 2, TILE, "#54342f")
	if is_hole_cell(column, row - 1):
		_rect(c, x, y, TILE, 2, "#54342f")

func _draw_ground(c: CanvasItem) -> void:
	_draw_hole_backing(c)
	for row in range(GROUND_Y, ROWS):
		for column in COLS:
			if is_ground_cell(column, row):
				_draw_ground_tile(c, column, row)

func _draw_house(c: CanvasItem) -> void:
	var x := 398
	var y := 132
	var smoke_offset := int(floor(elapsed * 4.0)) % 12

	_rect_a(c, x + 50, y - 18 - smoke_offset, 5, 5, "#eef3d4", 0.38)
	_rect_a(c, x + 54, y - 27 - smoke_offset, 4, 4, "#eef3d4", 0.38)

	_rect(c, x + 46, y - 10, 9, 20, "#603a43")
	_rect(c, x + 47, y - 10, 6, 3, "#8d5149")

	_rect(c, x - 6, y + 15, 74, 5, "#50313d")
	_rect(c, x + 1, y + 10, 61, 6, "#703c46")
	_rect(c, x + 9, y + 5, 45, 6, "#85464a")
	_rect(c, x + 17, y + 1, 29, 5, "#99524c")
	_rect(c, x + 24, y - 3, 15, 5, "#99524c")

	_rect(c, x + 4, y + 19, 55, 25, "#5a3940")
	_rect(c, x + 7, y + 19, 49, 22, "#e3b46e")
	_rect(c, x + 7, y + 38, 49, 3, "#bd7d57")

	_rect(c, 414, 151, 18, 25, "#54333d")
	_rect(c, 416, 148, 14, 3, "#54333d")
	_rect(c, 417, 153, 12, 23, "#72434a")
	_rect(c, 427, 164, 2, 2, "#f6c85f")

	_rect(c, 402, 151, 10, 12, "#54333d")
	_rect(c, 404, 153, 6, 8, "#86c3b5")
	_rect(c, 406, 153, 2, 8, "#54333d")
	_rect(c, 404, 156, 6, 2, "#54333d")

	_rect(c, 441, 151, 10, 12, "#54333d")
	_rect(c, 443, 153, 6, 8, "#86c3b5")
	_rect(c, 445, 153, 2, 8, "#54333d")
	_rect(c, 443, 156, 6, 2, "#54333d")

	# Flag pole + waving flag (gold when won)
	_rect(c, 429, 107, 2, 22, "#50313d")
	var wave := int(round(sin(elapsed * 6.0)))
	_poly_v(c, [
		Vector2(431, 108), Vector2(443, 109.0 + wave), Vector2(431, 115),
	], "#f6c85f" if mode == "won" else "#e9eee0")

	_rect(c, 391, 174, 72, 3, "#4f6643")

func _draw_start_sign(c: CanvasItem) -> void:
	_rect(c, 14, 155, 3, 21, "#604039")
	_rect(c, 6, 151, 24, 12, "#604039")
	_rect(c, 8, 153, 20, 8, "#c18452")
	_rect(c, 20, 156, 5, 2, "#fff0b2")
	_rect(c, 23, 154, 2, 2, "#fff0b2")
	_rect(c, 23, 158, 2, 2, "#fff0b2")

func _draw_hole_hints(c: CanvasItem) -> void:
	if mode != "playing" and mode != "intro":
		return
	for hole_raw in HOLE_POSITIONS:
		var hole: Vector2i = hole_raw
		if _is_hole_filled(hole):
			continue
		var bob := int(round(sin(elapsed * 4.0) * 2.0))
		var x: int = hole.x * TILE + 23
		var y := 157 + bob
		_rect_a(c, x, y, 3, 4, "#fff2c7", 0.75)
		_rect_a(c, x - 3, y - 3, 3, 3, "#fff2c7", 0.75)
		_rect_a(c, x + 3, y - 3, 3, 3, "#fff2c7", 0.75)

func _draw_piece_block(c: CanvasItem, column: int, row: int) -> void:
	var x := column * TILE
	var y := row * TILE
	_rect(c, x, y, TILE, TILE, "#5b3840")
	_rect(c, x + 1, y + 1, 14, 14, "#bd6c4b")
	_rect(c, x + 2, y + 2, 12, 4, "#dda05c")
	_rect(c, x + 2, y + 12, 12, 2, "#934b42")
	_rect(c, x + 3, y + 7, 2, 2, "#77403c")
	_rect(c, x + 11, y + 8, 2, 2, "#e6ad62")
	if not is_solid_cell(column, row - 1):
		_rect(c, x, y, TILE, 4, "#4e7746")
		_rect(c, x, y, TILE, 1, "#91b85a")
		_rect(c, x + 2, y + 2, 7, 2, "#6c974d")

func _draw_ghost_block(c: CanvasItem, column: int, row: int) -> void:
	var x := column * TILE
	var y := row * TILE
	_rect_a(c, x + 1, y + 1, 14, 14, "#e9edba", 0.38)
	_rect_a(c, x + 3, y + 3, 10, 10, "#9eb982", 0.38)
	_rect_a(c, x + 4, y + 4, 8, 2, "#d8e7ad", 0.38)

func _draw_locked_pieces(c: CanvasItem) -> void:
	for piece in locked_pieces:
		for cell in cells_for(piece):
			_draw_piece_block(c, cell.x, cell.y)

func _draw_current_piece(c: CanvasItem) -> void:
	if current_piece == null:
		return
	if mode == "playing":
		var ghost_y := ghost_y_for(current_piece)
		if ghost_y != current_piece["y"]:
			for cell in cells_for(current_piece, current_piece["x"], ghost_y, current_piece["rotation"]):
				_draw_ghost_block(c, cell.x, cell.y)
	for cell in cells_for(current_piece):
		_draw_piece_block(c, cell.x, cell.y)

func _draw_walker(c: CanvasItem) -> void:
	var walking := mode == "walking"
	var celebrating := mode == "won"
	var frame := int(floor(walker["animation"] * 9.0)) % 4
	var bob := 0
	if walking:
		bob = [0, -1, 0, 0][frame]
	var hop := 0
	if celebrating:
		hop = -int(round(abs(sin(win_elapsed * 6.0)) * 3.0))
	var x := int(round(walker["x"]))
	var foot_y := int(round(walker["y"]))
	var y := foot_y + bob + hop

	_rect_a(c, x - 1, foot_y - 1, 13, 2, "#26342f", 0.24)

	# Feet
	if walking and frame % 2 == 0:
		_rect(c, x, y - 3, 4, 3, "#3a303b")
		_rect(c, x + 7, y - 2, 4, 2, "#3a303b")
	elif walking:
		_rect(c, x + 2, y - 2, 4, 2, "#3a303b")
		_rect(c, x + 7, y - 3, 3, 3, "#3a303b")
	else:
		_rect(c, x + 2, y - 3, 3, 3, "#3a303b")
		_rect(c, x + 7, y - 3, 3, 3, "#3a303b")

	# Body
	_rect(c, x + 1, y - 10, 9, 8, "#355746")
	_rect(c, x + 2, y - 10, 7, 7, "#568458")
	_rect(c, x + 2, y - 5, 8, 2, "#d6a153")
	_rect(c, x + 5, y - 5, 2, 2, "#fff0b2")

	# Head + hat
	_rect(c, x + 3, y - 15, 7, 5, "#e8ad7a")
	_rect(c, x + 4, y - 16, 7, 4, "#35517a")
	_rect(c, x + 1, y - 15, 4, 5, "#35517a")
	_rect(c, x + 8, y - 17, 3, 3, "#496b91")
	_rect(c, x + 2, y - 12, 2, 3, "#2c4269")
	_rect(c, x + 10, y - 13, 2, 2, "#e8ad7a")
	_rect(c, x + 8, y - 14, 1, 1, "#30243a")

	# Arms
	if celebrating:
		_rect(c, x - 1, y - 17, 2, 6, "#e8ad7a")
		_rect(c, x + 10, y - 18, 2, 7, "#e8ad7a")
		_rect(c, x - 2, y - 18, 3, 2, "#e8ad7a")
		_rect(c, x + 10, y - 19, 3, 2, "#e8ad7a")
	elif walking and frame < 2:
		_rect(c, x - 1, y - 9, 3, 2, "#e8ad7a")
		_rect(c, x + 10, y - 8, 2, 4, "#e8ad7a")
	else:
		_rect(c, x, y - 8, 2, 4, "#e8ad7a")
		_rect(c, x + 10, y - 10, 2, 4, "#e8ad7a")

func _draw_particles(c: CanvasItem) -> void:
	for p in particles:
		var col: Color = p["color"]
		col.a = minf(1.0, p["life"] * 2.0)
		c.draw_rect(Rect2(roundi(p["x"]), roundi(p["y"]), p["size"], p["size"]), col)

# Public entry point called by game_view.gd each frame.
func draw_game(c: CanvasItem) -> void:
	_draw_background(c)
	_draw_ground(c)
	_draw_start_sign(c)
	_draw_house(c)
	_draw_hole_hints(c)
	_draw_locked_pieces(c)
	_draw_current_piece(c)
	_draw_walker(c)
	_draw_particles(c)