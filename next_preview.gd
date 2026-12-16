extends Control
# The 70x46 "next piece" preview box from the HTML side panel.

var shapes: Array = []
var config = null  # DROP_CONFIG entry or null

func _draw() -> void:
	# 2px border around the preview
	draw_rect(Rect2(Vector2.ZERO, size), Color.from_string("#211a2a", Color.MAGENTA))
	draw_set_transform(Vector2(2, 2), 0.0, Vector2.ONE)

	var cw := size.x - 4.0
	var ch := size.y - 4.0
	draw_rect(Rect2(Vector2.ZERO, Vector2(cw, ch)), Color.from_string("#211c2e", Color.MAGENTA))

	# dotted grid
	var dot := Color.from_string("#2c2437", Color.MAGENTA)
	var y := 3
	while y < int(ch):
		var x := 3
		while x < int(cw):
			draw_rect(Rect2(x, y, 1, 1), dot)
			x += 8
		y += 8

	if config == null:
		draw_rect(Rect2(25, 22, 20, 2), Color.from_string("#66516a", Color.MAGENTA))
		return

	var shape: Array = shapes[config["rotation"]]
	var max_x := 0
	var max_y := 0
	for cell in shape:
		max_x = maxi(max_x, cell.x)
		max_y = maxi(max_y, cell.y)

	var size_px := 10
	var w := (max_x + 1) * size_px
	var h := (max_y + 1) * size_px
	var offset_x := floori((cw - w) / 2.0)
	var offset_y := floori((ch - h) / 2.0)

	for cell in shape:
		var px: int = offset_x + cell.x * size_px
		var py: int = offset_y + cell.y * size_px
		draw_rect(Rect2(px, py, size_px, size_px), Color.from_string("#5b3840", Color.MAGENTA))
		draw_rect(Rect2(px + 1, py + 1, size_px - 2, size_px - 2), Color.from_string("#bd6c4b", Color.MAGENTA))
		draw_rect(Rect2(px + 2, py + 2, size_px - 4, 3), Color.from_string("#dda05c", Color.MAGENTA))
		draw_rect(Rect2(px + 2, py + size_px - 3, size_px - 4, 1), Color.from_string("#934b42", Color.MAGENTA))