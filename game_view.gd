extends Control
# Draws the 480x272 game scene (scaled up) inside the game frame.
# All actual drawing lives in main.gd's draw_game().

var game: Node = null

func _draw() -> void:
	if game != null:
		game.draw_game(self)