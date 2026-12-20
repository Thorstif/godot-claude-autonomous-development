extends GutTest
## Example unit test: core classes are plain objects, so tests need no scene.


func test_spend_within_budget_reduces_points() -> void:
	var pool := ExamplePool.new(4)
	assert_true(pool.spend(3))
	assert_eq(pool.current, 1)


func test_spend_over_budget_is_rejected_and_changes_nothing() -> void:
	var pool := ExamplePool.new(2)
	assert_false(pool.spend(3))
	assert_eq(pool.current, 2)


func test_refill_restores_maximum() -> void:
	var pool := ExamplePool.new(5)
	pool.spend(5)
	pool.refill()
	assert_eq(pool.current, 5)


func test_spend_emits_changed_with_new_values() -> void:
	var pool := ExamplePool.new(4)
	watch_signals(pool)
	pool.spend(1)
	assert_signal_emitted_with_parameters(pool, "changed", [3, 4])
