## Test helper: calls `seen` at the end of every frame, once everything is where it will be drawn.
extends Node

var seen: Callable


func _process(delta: float) -> void:
	seen.call(delta)
