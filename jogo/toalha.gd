class_name Toalha
extends Control
## Barra de toalha xadrez de churrasco: a mesa onde o velório acontece.

const LADO := 14.0


func _ready() -> void:
	custom_minimum_size.y = LADO * 2
	mouse_filter = MOUSE_FILTER_IGNORE
	resized.connect(queue_redraw)


func _draw() -> void:
	var vermelho := Color("c8352b")
	draw_rect(Rect2(Vector2.ZERO, size), Color("fbf1dc"))
	for c in range(0, int(size.x / LADO) + 1, 2):
		draw_rect(Rect2(c * LADO, 0, LADO, size.y), Color(vermelho, 0.55))
	draw_rect(Rect2(0, 0, size.x, LADO), Color(vermelho, 0.55))
