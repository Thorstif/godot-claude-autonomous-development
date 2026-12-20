class_name ExamplePool
extends RefCounted
## Example of the core-layer pattern from CLAUDE.md: pure rules, no nodes, fully unit-testable.
## A spendable pool (action points, mana, stamina). Rename it into something real or delete it.

signal changed(current: int, maximum: int)

var maximum: int
var current: int


func _init(max_points: int = 6) -> void:
	maximum = max_points
	current = max_points


func can_afford(cost: int) -> bool:
	return cost >= 0 and cost <= current


## Returns false and changes nothing if the cost can't be paid.
func spend(cost: int) -> bool:
	if not can_afford(cost):
		return false
	current -= cost
	changed.emit(current, maximum)
	return true


func refill() -> void:
	current = maximum
	changed.emit(current, maximum)
