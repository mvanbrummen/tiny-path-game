extends Node
# Renders the game on the real display and saves screenshots of three
# key moments: intro card, mid-walk gameplay, and the win overlay.
# Run with:  Godot --path . res://screenshot_scene.tscn

var main: Node

const SHOT_INTRO := "res://screenshots/01-intro.png"
const SHOT_WALK := "res://screenshots/02-gameplay.png"
const SHOT_WIN := "res://screenshots/03-win.png"

func _ready() -> void:
	var dir := DirAccess.open("res://")
	if not dir.dir_exists("screenshots"):
		dir.make_dir("screenshots")

	var ps: PackedScene = load("res://main.tscn")
	main = ps.instantiate()
	add_child(main)
	await _frames(3)

	# 1) Intro card
	await _capture(SHOT_INTRO)

	# 2) Gameplay: bridge both gaps, catch Pip mid-walk
	main.start_game()
	main.move_current(1)
	main.move_current(1)
	main.move_current(1)   # piece 1 -> x=7 over hole 1
	main.hard_drop()
	main.rotate_current(1) # piece 2 -> flat
	main.move_current(1)
	main.move_current(1)
	main.move_current(1)   # piece 2 -> x=18 over hole 2
	main.hard_drop()       # path complete -> ready -> walking

	var t := 0.0
	while main.walker["x"] < 170.0 and t < 30.0:
		await get_tree().process_frame
		t += get_process_delta_time()
	await _frames(2)
	await _capture(SHOT_WALK)

	# 3) Win: wait for the overlay + confetti
	t = 0.0
	while main.mode != "won" and t < 30.0:
		await get_tree().process_frame
		t += get_process_delta_time()
	t = 0.0
	while not main.end_overlay.visible and t < 3.0:
		await get_tree().process_frame
		t += get_process_delta_time()
	await _frames(10)  # let confetti fall a bit
	await _capture(SHOT_WIN)

	print("[shots] done")
	get_tree().quit(0)

func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame

func _capture(path: String) -> void:
	await _frames(2)
	var img := get_viewport().get_texture().get_image()
	var err := img.save_png(path)
	if err != OK:
		push_error("[shots] failed to save " + path + " err=" + str(err))
	else:
		print("[shots] saved ", path, " (", img.get_width(), "x", img.get_height(), ")")