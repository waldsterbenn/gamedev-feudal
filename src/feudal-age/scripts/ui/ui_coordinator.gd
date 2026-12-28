extends CanvasLayer
class_name UICoordinator

enum UIState { HUD_ONLY, INSPECTING_NODE, MODAL_MENU, MAP_VIEW }
var current_ui_state: UIState = UIState.HUD_ONLY

@onready var zone_menu: Control = $ZoneInspectionMenu
@onready var options_menu: Control = $OptionsMenu
@onready var zone_map: ZoneMapView = $ZoneMapView
@onready var hud_message: Label = %HUDMessage
@onready var hud_instructions: Label = $HUDInstructions
@onready var contextual_hints: ContextualKeyHints = $ContextualKeyHints

## Group for camera controllers that capture the mouse on click (free look).
const FREELOOK_GROUP: StringName = &"freelook_controllers"

var _message_clear_timer: Timer
## Mirrors EventBus.ui.management_mode_changed — the mouse-mode rule below
## keeps the cursor usable while the management overlay is up.
var _management_active: bool = false

func _ready() -> void:
	EventBus.ui.zone_selected.connect(_on_zone_selected)
	EventBus.ui.zone_deselected.connect(close_menus)
	EventBus.ui.map_view_toggled.connect(_on_map_view_toggled)
	EventBus.ui.management_mode_changed.connect(_on_management_mode_changed)
	EventBus.ui.message_logged.connect(_on_message_logged)
	# Contextual hint component owns WHICH hints are shown (per UI state);
	# this coordinator only renders them into the shared label.
	contextual_hints.hints_changed.connect(_render_hints)
	_render_hints()
	# One-shot timer hides the toast a while after each message (slow fade
	# per playtest feedback: 4 s was too quick to read action texts; 15 s
	# after v4 playtest still felt rushed — Timer-driven, not tick-driven)
	_message_clear_timer = Timer.new()
	_message_clear_timer.one_shot = true
	_message_clear_timer.wait_time = 15.0
	_message_clear_timer.timeout.connect(func(): hud_message.text = "")
	add_child(_message_clear_timer)
	change_ui_state(UIState.HUD_ONLY)

## Renders the contextual hint lines into the HUD label
func _render_hints() -> void:
	if hud_instructions:
		hud_instructions.text = "\n".join(contextual_hints.get_hint_lines())

func _on_message_logged(message: String, level: String) -> void:
	if hud_message == null:
		return
	hud_message.text = message
	hud_message.modulate = Color(1.0, 0.75, 0.4) if level == "warn" else Color(1, 1, 1)
	_message_clear_timer.start()

## Esc closes the inspection panel / map (keyboard-only players cannot click)
func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		var bindings: KeyBindingSet = load("res://data/ui/keybindings.tres")
		if bindings == null:
			return
		if current_ui_state == UIState.MAP_VIEW:
			if event.keycode == bindings.get_key("inspect_zone"):
				inspect_selected_map_zone()
				get_viewport().set_input_as_handled()
			elif event.keycode == bindings.get_key("close_menu"):
				EventBus.ui.map_view_toggled.emit(false)
				get_viewport().set_input_as_handled()
			else:
				for i in 9:
					if event.keycode == KEY_1 + i:
						zone_map.select_zone_by_index(i)
						get_viewport().set_input_as_handled()
						break
			return
		if event.keycode == bindings.get_key("close_menu") and current_ui_state == UIState.INSPECTING_NODE:
			EventBus.ui.debug("Esc pressed — closing inspection")
			# Decoupled close path (PR #67 pattern): emit the signal so ALL
			# subscribers react (panel hide + contextual hints state), not
			# just this coordinator. Direct close_menus() calls would leave
			# the hints component stuck in INSPECTING_NODE.
			EventBus.ui.zone_deselected.emit()
			get_viewport().set_input_as_handled()

func _on_zone_selected(zone_node: ZoneNode) -> void:
	if zone_node != null:
		inspect_zone(zone_node.node_id)

## Authoritative state machine — resets all panels then shows what's needed
func change_ui_state(new_state: UIState) -> void:
	current_ui_state = new_state

	zone_menu.hide()
	options_menu.hide()
	zone_map.hide()

	match current_ui_state:
		UIState.HUD_ONLY:
			pass
		UIState.INSPECTING_NODE:
			zone_menu.show()
		UIState.MODAL_MENU:
			options_menu.show()
		UIState.MAP_VIEW:
			zone_map.show()

	_apply_mouse_mode()

## The cursor must never be captured (free look) while the management
## overlay or any of its panels/map is on screen — only plain play has a
## captured mouse. Turning management mode off closes the open UI first, so
## leaving management mode returns straight to normal play (no panel left on
## screen with a vanished cursor).
func _apply_mouse_mode() -> void:
	var ui_owns_mouse: bool = _management_active or current_ui_state != UIState.HUD_ONLY
	if ui_owns_mouse:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	# The player camera controller captures the mouse on ANY click for
	# free-look (addon ThirdPersonControler3D._input, before GUI input runs).
	# Suppress that while management owns the screen — otherwise every click,
	# even on a panel row, hides the cursor and starts rotating the camera.
	# Normal play gets it back so click-to-look still works there.
	for controller in get_tree().get_nodes_in_group(FREELOOK_GROUP):
		if controller.get("Handle_Mouse_Capture") != null:
			controller.set("Handle_Mouse_Capture", not ui_owns_mouse)

func inspect_zone(node_id: int) -> void:
	change_ui_state(UIState.INSPECTING_NODE)
	zone_menu.open_inspection_window(node_id)

func close_menus() -> void:
	change_ui_state(UIState.HUD_ONLY)

func _on_map_view_toggled(is_open: bool) -> void:
	if is_open:
		open_zone_map()
	else:
		close_menus()

## Opens the world map for all zone anchors with the initializer's area size.
func open_zone_map() -> void:
	var area_size: Vector2 = Vector2(320.0, 240.0)
	var initializer: Node = get_node_or_null("../WorldInitializer")
	if initializer != null:
		area_size = Vector2(float(initializer.get("area_width")), float(initializer.get("area_height")))
	change_ui_state(UIState.MAP_VIEW)
	zone_map.open_map(get_tree().get_nodes_in_group("zone_anchors"), area_size, ZoneAnchor3D.ZONE_RADIUS)

## Opens the inspection panel for the zone selected on the map (Enter).
func inspect_selected_map_zone() -> void:
	var node: ZoneNode = zone_map.get_selected_zone_node()
	if node != null:
		EventBus.ui.zone_selected.emit(node)

func _on_management_mode_changed(active: bool) -> void:
	_management_active = active
	if not active:
		# Use the decoupled close paths so contextual hints and the map/keyboard
		# selector also leave their overlay state.
		match current_ui_state:
			UIState.INSPECTING_NODE:
				EventBus.ui.zone_deselected.emit()
			UIState.MAP_VIEW:
				EventBus.ui.map_view_toggled.emit(false)
			UIState.MODAL_MENU:
				close_menus()
	_apply_mouse_mode()
