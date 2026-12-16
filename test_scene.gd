extends Node
# Headless smoke/logic test: drives the game through a full win
# sequence and a full fail sequence, then exits with 0 or 1.

var main: Node

func _ready() -> void:
	var ps: PackedScene = load("res://main.tscn")
	main = ps.instantiate()
	add_child(main)
	await get_tree().process_frame
	await get_tree().process_frame
	_win_test()

func _fail(message: String) -> void:
	push_error("[test] FAIL: " + message)
	get_tree().quit(1)

func _win_test() -> void:
	print("[test] initial mode: ", main.mode)
	if main.mode != "intro":
		_fail("expected intro, got " + str(main.mode))
	if not main.start_overlay.visible:
		_fail("start overlay should be visible in intro")

	main.start_game()
	if main.mode != "playing":
		_fail("expected playing after start")

	# Piece 1: spawns at x=4, rot 0. Move right 3 to x=7 (over hole 1), hard drop.
	for i in 3:
		main.move_current(1)
	if main.current_piece["x"] != 7:
		_fail("piece 1 should be at x=7, got " + str(main.current_piece["x"]))
	main.hard_drop()
	print("[test] piece 1 locked. mode=", main.mode, " next_index=", main.next_index)
	if main.next_index != 2 or main.mode != "playing":
		_fail("expected piece 2 spawned and playing")

	# Piece 2: spawns at x=15, rot 3. Rotate once -> rot 0, move to x=18, hard drop.
	main.rotate_current(1)
	if main.current_piece["rotation"] != 0:
		_fail("piece 2 should be rot 0 after one rotation")
	for i in 3:
		main.move_current(1)
	if main.current_piece["x"] != 18:
		_fail("piece 2 should be at x=18, got " + str(main.current_piece["x"]))
	main.hard_drop()
	print("[test] piece 2 locked. mode=", main.mode)
	if main.mode != "ready":
		_fail("expected ready after both pieces, got " + str(main.mode))

	# ready (0.8s) -> walking (~9.2s at 42px/s) -> won
	var elapsed := 0.0
	while main.mode != "won" and elapsed < 30.0:
		await get_tree().process_frame
		elapsed += get_process_delta_time()
	print("[test] final mode=", main.mode, " walker.x=", main.walker["x"])
	if main.mode != "won":
		_fail("expected won, got " + str(main.mode))
	# Overlay appears 0.85s after the win.
	var tw := 0.0
	while not main.end_overlay.visible and tw < 3.0:
		await get_tree().process_frame
		tw += get_process_delta_time()
	if not main.end_overlay.visible:
		_fail("end overlay should be visible after win")

	# Fail test: restart, drop both pieces away from the holes.
	main.reset_game(true)
	if main.mode != "playing" or main.start_overlay.visible:
		_fail("reset should go straight to playing")
	main.hard_drop()  # piece 1 lands on flat ground at x=4
	main.hard_drop()  # piece 2 lands on flat ground at x=15
	if main.mode != "failed":
		_fail("expected failed with bad placement, got " + str(main.mode))
	var t := 0.0
	while not main.end_overlay.visible and t < 5.0:
		await get_tree().process_frame
		t += get_process_delta_time()
	if not main.end_overlay.visible:
		_fail("fail overlay should appear after 0.45s")

	print("[test] PASS: win + fail sequences both work")
	get_tree().quit(0)