class_name Inventory
extends CanvasLayer
## What the player carries: three slots, shown plainly at the foot of the screen (not part of the
## world; design specification section 2.2.3).

const SLOTS := 3

var items: Array[String] = ["", "", ""]
var _labels: Array[Label] = []


func _ready() -> void:
	var row := HBoxContainer.new()
	row.anchor_left = 0.5
	row.anchor_right = 0.5
	row.anchor_top = 1.0
	row.anchor_bottom = 1.0
	row.offset_left = -270.0
	row.offset_right = 270.0
	row.offset_top = -52.0
	row.offset_bottom = -16.0
	row.add_theme_constant_override("separation", 12)
	add_child(row)
	for i in SLOTS:
		var panel := PanelContainer.new()
		panel.custom_minimum_size = Vector2(172.0, 36.0)
		var label := Label.new()
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		panel.add_child(label)
		row.add_child(panel)
		_labels.append(label)
	_show()


func add(item: String) -> bool:
	var slot := items.find("")
	if slot < 0:
		return false
	items[slot] = item
	_show()
	return true


func remove(item: String) -> void:
	var slot := items.find(item)
	if slot >= 0:
		items[slot] = ""
		_show()


func _show() -> void:
	for i in _labels.size():
		_labels[i].text = "DISK PACK " + items[i] if items[i] != "" else "-"
