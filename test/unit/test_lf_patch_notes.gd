extends GutTest
## LiveforgePatchNotes reacts to Liveforge.flag_changed, filters by feature list, and caps toasts.

const PatchNotes := preload("res://addons/liveforge/runtime/lf_patch_notes.gd")


func _make(features := PackedStringArray()) -> Node:
	var pn: Node = PatchNotes.new()
	pn.features = features
	pn.max_visible = 2
	add_child_autofree(pn)
	return pn


func _text_of(pn: Node, i: int) -> String:
	return (pn.get_child(i).get_child(0) as Label).text


func test_announces_value_changes_with_labels() -> void:
	var pn := _make()
	pn.labels = {"boss_speed": "Boss speed"}
	Liveforge.flag_changed.emit("boss_speed", 140, 110.0)
	assert_eq(pn.get_child_count(), 1)
	assert_eq(_text_of(pn, 0), "Patch: Boss speed 140 → 110")


func test_filters_to_listed_features() -> void:
	var pn := _make(PackedStringArray(["boss_speed"]))
	Liveforge.flag_changed.emit("player_speed", 1, 2)
	assert_eq(pn.get_child_count(), 0)


func test_caps_visible_toasts() -> void:
	var pn := _make()
	for i in 4:
		pn.show_toast("toast %d" % i)
	assert_eq(pn.get_child_count(), 2)
	assert_eq(_text_of(pn, 1), "toast 3", "keeps the newest")
