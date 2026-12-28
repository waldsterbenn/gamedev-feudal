extends Control
class_name ZoneMapView

## World map overlay: projects the play area to 2D, draws one biome-coloured
## disc per zone and shows the selected zone's data in a side panel. Read-only
## view: reads ZoneNode data through ZoneAnchor3D nodes, communicates with the
## rest of the UI only via EventBus / UICoordinator.

const PADDING: float = 18.0
const HEADER_HEIGHT: float = 40.0
const INFO_WIDTH: float = 260.0
const PANEL_MAX_SIZE: Vector2 = Vector2(960.0, 620.0)
const MIN_MARKER_RADIUS: float = 8.0

const BIOME_COLORS: Dictionary = {
	"forest": Color(0.22, 0.55, 0.25),
	"meadow": Color(0.62, 0.68, 0.28),
	"fen": Color(0.25, 0.52, 0.56),
}
const DEFAULT_BIOME_COLOR: Color = Color(0.62, 0.68, 0.28)
const PANEL_BG: Color = Color(0.10, 0.08, 0.06, 0.96)
const PANEL_BORDER: Color = Color(0.45, 0.35, 0.2, 1.0)
const MAP_BG: Color = Color(0.08, 0.12, 0.08, 1.0)
const MAP_BORDER: Color = Color(0.45, 0.35, 0.2, 0.8)
const TEXT_COLOR: Color = Color(0.95, 0.92, 0.82, 1.0)
const MUTED_TEXT: Color = Color(0.72, 0.68, 0.56, 1.0)
const SELECTED_COLOR: Color = Color(1.0, 0.85, 0.35, 1.0)

var _anchors: Array = []
var _area_size: Vector2 = Vector2(320.0, 240.0)
var _zone_radius: float = 24.0
var _selected_zone_id: int = -1
var _hovered_zone_id: int = -1

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	EventBus.day_ticked.connect(_on_day_ticked)

func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		queue_redraw()

## Shows the map for the given ZoneAnchor3D-compatible nodes (anything with
## a `zone_node: ZoneNode` property and a global_position). `zone_radius`
## comes from ZoneAnchor3D.ZONE_RADIUS (passed in by UICoordinator).
func open_map(anchors: Array, area_size: Vector2, zone_radius: float = 24.0) -> void:
	_anchors = []
	for anchor in anchors:
		if anchor != null and anchor.get("zone_node") != null:
			_anchors.append(anchor)
	_anchors.sort_custom(_sort_anchors)
	_area_size = Vector2(maxf(area_size.x, 1.0), maxf(area_size.y, 1.0))
	_zone_radius = zone_radius
	_hovered_zone_id = -1
	if _selected_zone_id < 0 or not _has_zone(_selected_zone_id):
		_selected_zone_id = _zone_id_of(_anchors[0]) if not _anchors.is_empty() else -1
	visible = true
	queue_redraw()

func close_map() -> void:
	visible = false

func get_selected_zone_id() -> int:
	return _selected_zone_id

func get_selected_zone_node() -> ZoneNode:
	for anchor in _anchors:
		if _zone_id_of(anchor) == _selected_zone_id:
			return anchor.get("zone_node") as ZoneNode
	return null

func select_zone(zone_id: int) -> void:
	if not _has_zone(zone_id):
		return
	_selected_zone_id = zone_id
	queue_redraw()

## Selects the n-th zone in zone_id order (0-based). Returns false when out of range.
func select_zone_by_index(index: int) -> bool:
	if index < 0 or index >= _anchors.size():
		return false
	_selected_zone_id = _zone_id_of(_anchors[index])
	queue_redraw()
	return true

## Projection helper: world XZ (metres) -> local map pixels inside map_rect.
static func world_to_map_rect(world_xz: Vector2, area_size: Vector2, map_rect: Rect2) -> Vector2:
	var nx: float = world_xz.x / area_size.x
	var nz: float = world_xz.y / area_size.y
	return Vector2(map_rect.position.x + nx * map_rect.size.x, map_rect.position.y + nz * map_rect.size.y)

static func marker_radius_for(zone_radius: float, area_size: Vector2, map_rect: Rect2) -> float:
	return maxf(MIN_MARKER_RADIUS, zone_radius / area_size.x * map_rect.size.x)

func world_to_map(world_pos: Vector3) -> Vector2:
	return world_to_map_rect(Vector2(world_pos.x, world_pos.z), _area_size, _map_rect())

## One record per zone, sorted by zone id: zone_id, name, biome, tier, pos (map px), radius.
func get_marker_records() -> Array[Dictionary]:
	var records: Array[Dictionary] = []
	var map_rect: Rect2 = _map_rect()
	var radius: float = _marker_radius()
	for anchor in _anchors:
		var node: ZoneNode = anchor.get("zone_node") as ZoneNode
		if node == null:
			continue
		var world_pos: Vector3 = (anchor as Node3D).global_position
		records.append({
			"zone_id": node.node_id,
			"name": node.node_name,
			"biome": node.biome_id,
			"tier": String(ZoneNode.SettlementTier.keys()[node.current_tier]),
			"pos": world_to_map_rect(Vector2(world_pos.x, world_pos.z), _area_size, map_rect),
			"radius": radius,
		})
	return records

## Zone id of the marker under a local position, or -1.
func pick_zone_at(local_pos: Vector2) -> int:
	var best_id: int = -1
	var best_distance: float = INF
	for record in get_marker_records():
		var center: Vector2 = record["pos"]
		var radius: float = record["radius"]
		var distance: float = center.distance_to(local_pos)
		if distance <= radius and distance < best_distance:
			best_distance = distance
			best_id = int(record["zone_id"])
	return best_id

## Data rows for the side panel for the currently selected zone.
func get_info_lines() -> PackedStringArray:
	var lines: PackedStringArray = PackedStringArray()
	var node: ZoneNode = get_selected_zone_node()
	if node == null:
		return lines
	lines.append("Name: %s" % node.node_name)
	lines.append("Biome: %s" % (node.biome_id if node.biome_id != "" else "meadow"))
	lines.append("Tier: %s" % String(ZoneNode.SettlementTier.keys()[node.current_tier]).capitalize())
	lines.append("Residents: %d" % node.local_workers.size())
	lines.append("Buildings: %d" % node.buildings.size())
	lines.append("Timber: %d" % int(node.stockpile.get("Timber", 0)))
	lines.append("Berries: %d" % int(node.stockpile.get("Berries", 0)))
	lines.append("Mushrooms: %d" % int(node.stockpile.get("Mushrooms", 0)))
	lines.append("Timber fertility: %.2f" % float(node.fertilities.get("Timber", 0.0)))
	lines.append("Cereals fertility: %.2f" % float(node.fertilities.get("Cereals", 0.0)))
	lines.append("Berries fertility: %.2f" % float(node.fertilities.get("Berries", 0.0)))
	lines.append("Mushrooms fertility: %.2f" % float(node.fertilities.get("Mushrooms", 0.0)))
	lines.append("Canopy: %d%%" % int(round(node.canopy_density * 100.0)))
	var status: String = "Stable"
	if node.famine_latched:
		status = "FAMINE"
	else:
		var food_days: int = node.get_food_days_remaining()
		if food_days >= 0:
			status = "Food: %d days left" % food_days
	lines.append("Status: %s" % status)
	return lines

func _on_day_ticked(_day: int) -> void:
	if visible:
		queue_redraw()

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		var motion := event as InputEventMouseMotion
		var hit: int = pick_zone_at(motion.position)
		if hit != _hovered_zone_id:
			_hovered_zone_id = hit
			queue_redraw()
	elif event is InputEventMouseButton:
		var button := event as InputEventMouseButton
		if button.pressed and button.button_index == MOUSE_BUTTON_LEFT:
			var hit: int = pick_zone_at(button.position)
			if hit != -1:
				select_zone(hit)
				accept_event()

func _sort_anchors(a: Node, b: Node) -> bool:
	return _zone_id_of(a) < _zone_id_of(b)

func _zone_id_of(anchor: Node) -> int:
	var node: ZoneNode = anchor.get("zone_node") as ZoneNode
	return node.node_id if node != null else -1

func _has_zone(zone_id: int) -> bool:
	for anchor in _anchors:
		if _zone_id_of(anchor) == zone_id:
			return true
	return false

func _panel_rect() -> Rect2:
	var w: float = clampf(size.x - PADDING * 2.0, 420.0, PANEL_MAX_SIZE.x)
	var h: float = clampf(size.y - PADDING * 2.0, 320.0, PANEL_MAX_SIZE.y)
	return Rect2(Vector2((size.x - w) * 0.5, (size.y - h) * 0.5), Vector2(w, h))

func _map_rect() -> Rect2:
	var panel: Rect2 = _panel_rect()
	var avail_w: float = panel.size.x - INFO_WIDTH - PADDING * 3.0
	var avail_h: float = panel.size.y - HEADER_HEIGHT - PADDING * 2.0 - 26.0
	var aspect: float = _area_size.x / _area_size.y
	var w: float = avail_w
	var h: float = w / aspect
	if h > avail_h:
		h = avail_h
		w = h * aspect
	var origin := Vector2(
		panel.position.x + PADDING + (avail_w - w) * 0.5,
		panel.position.y + HEADER_HEIGHT + PADDING + (avail_h - h) * 0.5)
	return Rect2(origin, Vector2(w, h))

func _marker_radius() -> float:
	return marker_radius_for(_zone_radius, _area_size, _map_rect())

func _draw() -> void:
	var font: Font = ThemeDB.fallback_font
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.0, 0.0, 0.0, 0.55))
	var panel: Rect2 = _panel_rect()
	draw_rect(panel, PANEL_BG)
	draw_rect(panel, PANEL_BORDER, false, 2.0)
	var map_rect: Rect2 = _map_rect()

	var header := Vector2(panel.position.x + PADDING, panel.position.y + 28.0)
	draw_string(font, header, "WORLD MAP — %d × %d m" % [int(_area_size.x), int(_area_size.y)], HORIZONTAL_ALIGNMENT_LEFT, -1.0, 20, TEXT_COLOR)
	draw_string(font, header, "Click a zone  ·  1-9 select  ·  Enter inspect  ·  Esc close", HORIZONTAL_ALIGNMENT_RIGHT, panel.size.x - PADDING * 2.0, 13, MUTED_TEXT)

	draw_rect(map_rect, MAP_BG)
	draw_rect(map_rect, MAP_BORDER, false, 2.0)
	var radius: float = _marker_radius()
	for record in get_marker_records():
		var center: Vector2 = record["pos"]
		var zone_id: int = int(record["zone_id"])
		var biome_color: Color = BIOME_COLORS.get(String(record["biome"]), DEFAULT_BIOME_COLOR)
		draw_circle(center, radius, Color(biome_color.r, biome_color.g, biome_color.b, 0.35))
		draw_circle(center, radius, biome_color.lightened(0.25), false, 1.5)
		if zone_id == _hovered_zone_id and zone_id != _selected_zone_id:
			draw_arc(center, radius + 3.0, 0.0, TAU, 48, TEXT_COLOR, 2.0, true)
		if zone_id == _selected_zone_id:
			draw_arc(center, radius + 3.0, 0.0, TAU, 48, SELECTED_COLOR, 3.0, true)
		_draw_zone_label(font, center, radius, record)

	_draw_biome_legend(font, map_rect)
	_draw_info_panel(font, panel, map_rect)

func _draw_zone_label(font: Font, center: Vector2, radius: float, record: Dictionary) -> void:
	var words: PackedStringArray = String(record["name"]).split(" ", false)
	var line1: String = words[0] if words.size() > 0 else String(record["name"])
	var line2: String = " ".join(words.slice(1)) if words.size() > 1 else ""
	var box_left: float = center.x - radius
	var box_width: float = radius * 2.0
	draw_string(font, Vector2(box_left, center.y - 4.0), line1, HORIZONTAL_ALIGNMENT_CENTER, box_width, 13, TEXT_COLOR)
	if line2 != "":
		draw_string(font, Vector2(box_left, center.y + 11.0), line2, HORIZONTAL_ALIGNMENT_CENTER, box_width, 13, TEXT_COLOR)
	draw_string(font, Vector2(box_left, center.y + 27.0), "#%d" % int(record["zone_id"]), HORIZONTAL_ALIGNMENT_CENTER, box_width, 11, MUTED_TEXT)

func _draw_biome_legend(font: Font, map_rect: Rect2) -> void:
	var x: float = map_rect.position.x + 10.0
	var y: float = map_rect.end.y + 22.0
	for biome_id in ["forest", "meadow", "fen"]:
		var biome_color: Color = BIOME_COLORS.get(biome_id, DEFAULT_BIOME_COLOR)
		draw_circle(Vector2(x + 6.0, y - 5.0), 6.0, Color(biome_color.r, biome_color.g, biome_color.b, 0.75))
		draw_string(font, Vector2(x + 18.0, y), String(biome_id).capitalize(), HORIZONTAL_ALIGNMENT_LEFT, -1.0, 13, MUTED_TEXT)
		x += 96.0

func _draw_info_panel(font: Font, panel: Rect2, map_rect: Rect2) -> void:
	var x: float = map_rect.end.x + PADDING
	var y: float = map_rect.position.y
	draw_string(font, Vector2(x, y + 14.0), "ZONE DETAILS", HORIZONTAL_ALIGNMENT_LEFT, -1.0, 16, SELECTED_COLOR)
	y += 40.0
	for line in get_info_lines():
		if y > panel.end.y - PADDING:
			break
		draw_string(font, Vector2(x, y), line, HORIZONTAL_ALIGNMENT_LEFT, panel.end.x - x - PADDING, 14, TEXT_COLOR)
		y += 21.0
