extends PanelContainer
## Zone inspection ledger (redesign of the original single-column panel).
## Reads one snapshot from ManagementAPI and lays it out as a fixed-header,
## scrolling ledger with a pinned footer:
##   header (tier, name, canopy/fertility)
##   body   (famine banner, land gauges, stockpile chips, workforce steppers,
##           blueprint rows, construction progress, standing buildings)
##   footer (peasants, work-through toggle in famine, primary Order/Establish)
## Job rows and blueprint rows are cloned from hidden templates under
## Templates/ so all styling stays in the scene; the script only sets text,
## textures, visibility and a few state colours. No game rules live here.

# ---------------------------------------------------------------- constants
## Food countdown bar: full bar = this many days of reserves (beyond it the
## bar stays full and the label still reports the exact day count).
const FOOD_BAR_MAX_DAYS: float = 15.0

## Blueprints the player can select and order.
const BLUEPRINT_PATHS: Array[String] = [
	"res://data/blueprints/tent.tres",
	"res://data/blueprints/forager_hut.tres",
	"res://data/blueprints/lumber_camp.tres",
	"res://data/blueprints/foremans_tent.tres",
	"res://data/blueprints/smithy.tres",
]

const BLUEPRINT_ICONS: Dictionary = {
	"tent": "res://assets/ui/icons/icon_tent.svg",
	"forager_hut": "res://assets/ui/icons/icon_leaf.svg",
	"lumber_camp": "res://assets/ui/icons/icon_timber.svg",
	"foremans_tent": "res://assets/ui/icons/icon_badge.svg",
	"smithy": "res://assets/ui/icons/icon_tools.svg",
}

## Job categories shown in the Workforce section (rows cloned from template).
const JOB_DEFS: Array[Dictionary] = [
	{"key": "woodcutter", "name": "Woodcutter", "sub": "Fells timber", "icon": "res://assets/ui/icons/icon_timber.svg"},
	{"key": "forager", "name": "Forager", "sub": "Berries & mushrooms", "icon": "res://assets/ui/icons/icon_leaf.svg"},
	{"key": "iron_miner", "name": "Iron Miner", "sub": "Digs iron ore", "icon": "res://assets/ui/icons/icon_iron.svg"},
	{"key": "make_tool", "name": "Toolmaker", "sub": "Iron ore → tools", "icon": "res://assets/ui/icons/icon_tools.svg"},
	{"key": "foreman", "name": "Foreman", "sub": "", "icon": "res://assets/ui/icons/icon_badge.svg"},
]

const JOB_NAMES: Dictionary = {
	"woodcutter": "Woodcutter",
	"forager": "Forager",
	"iron_miner": "Iron Miner",
	"make_tool": "Toolmaker",
	"foreman": "Foreman",
}

## API tier keys are enum names (CAMP, VILLAGE...); the badge shows player copy.
const TIER_NAMES: Dictionary = {
	"WILDERNESS": "Wilderness",
	"CAMP": "Work Camp",
	"FARM": "Farm",
	"MANOR": "Manor",
	"VILLAGE": "Village",
	"TOWN": "Town",
}

## Stockpile rows: API field -> trend key + label node names in the scene.
const STOCK_DEFS: Array[Dictionary] = [
	{"field": "timber_stock", "trend": "Timber", "value_node": "TimberValueLabel", "trend_node": "TimberTrendLabel"},
	{"field": "berry_stock", "trend": "Berries", "value_node": "BerriesValueLabel", "trend_node": "BerriesTrendLabel"},
	{"field": "mushroom_stock", "trend": "Mushrooms", "value_node": "MushroomsValueLabel", "trend_node": "MushroomsTrendLabel"},
	{"field": "iron_ore_stock", "trend": "Iron Ore", "value_node": "IronOreValueLabel", "trend_node": "IronOreTrendLabel"},
	{"field": "tools_stock", "trend": "Tools", "value_node": "ToolsValueLabel", "trend_node": "ToolsTrendLabel"},
]

const BUILDING_ICONS: Dictionary = {
	"Tent": "res://assets/ui/icons/icon_tent.svg",
	"Forager Hut": "res://assets/ui/icons/icon_leaf.svg",
	"Lumber Camp": "res://assets/ui/icons/icon_timber.svg",
	"Foreman's Tent": "res://assets/ui/icons/icon_badge.svg",
	"Smithy": "res://assets/ui/icons/icon_tools.svg",
}

const HAMMER_ICON: String = "res://assets/ui/icons/icon_hammer.svg"

const COLOR_VALUE: Color = Color(0.902, 0.776, 0.518)
const COLOR_VALUE_LOW: Color = Color(0.859, 0.655, 0.282)
const COLOR_VALUE_DANGER: Color = Color(1.0, 0.541, 0.416)
const COLOR_TREND_UP: Color = Color(0.604, 0.718, 0.447)
const COLOR_TREND_DOWN: Color = Color(1.0, 0.541, 0.416)
const COLOR_TREND_FLAT: Color = Color(0.561, 0.506, 0.404)
const COLOR_FREE: Color = Color(0.604, 0.718, 0.447)
const COLOR_FORAGING: Color = Color(0.910, 0.702, 0.631)
const COLOR_COST_OK: Color = Color(0.141, 0.110, 0.075)
const COLOR_COST_OK_BORDER: Color = Color(0.353, 0.275, 0.157, 0.45)
const COLOR_COST_NO: Color = Color(0.224, 0.086, 0.063)
const COLOR_COST_NO_BORDER: Color = Color(0.486, 0.204, 0.137)
const COLOR_FOOD_FILL_GOLD: Color = Color(0.788, 0.635, 0.353)
const COLOR_FOOD_FILL_AMBER: Color = Color(0.859, 0.655, 0.282)
const COLOR_FOOD_FILL_RED: Color = Color(0.886, 0.408, 0.290)
const COLOR_WT_ON_FONT: Color = Color(1.0, 0.906, 0.690)
const COLOR_WT_OFF_FONT: Color = Color(1.0, 0.780, 0.714)
const COLOR_BTN_TEXT: Color = Color(0.110, 0.078, 0.035)
const COLOR_BTN_DISABLED: Color = Color(0.431, 0.376, 0.286)
const COLOR_STEP_ICON: Color = Color(0.749, 0.690, 0.580)
const COLOR_STEP_ICON_OFF: Color = Color(0.561, 0.506, 0.404, 0.35)

# ---------------------------------------------------------------- unique nodes
@onready var tier_label: Label = %TierLabel
@onready var famine_badge: PanelContainer = %FamineBadge
@onready var zone_id_label: Label = %ZoneIdLabel
@onready var close_button: Button = %CloseButton
@onready var node_name_label: Label = %NodeNameLabel
@onready var meta_label: Label = %MetaLabel
@onready var body_scroll: ScrollContainer = %BodyScroll
@onready var wild_section: VBoxContainer = %WildSection
@onready var famine_panel: PanelContainer = %FaminePanel
@onready var famine_title: Label = %FamineTitle
@onready var starving_label: Label = %StarvingLabel
@onready var famine_sub_label: Label = %FamineSubLabel
@onready var famine_bar_row: HBoxContainer = %FamineBarRow
@onready var famine_bar: ProgressBar = %FamineBar
@onready var famine_bar_label: Label = %FamineBarLabel
@onready var famine_explain_label: Label = %FamineExplainLabel
@onready var details_button: Button = %DetailsButton
@onready var land_title: Label = %LandTitle
@onready var canopy_bar: ProgressBar = %CanopyBar
@onready var canopy_value_label: Label = %CanopyValueLabel
@onready var org_row: HBoxContainer = %OrgRow
@onready var org_bar: ProgressBar = %OrgBar
@onready var org_value_label: Label = %OrgValueLabel
@onready var org_note_label: Label = %OrgNoteLabel
@onready var food_section: VBoxContainer = %FoodSection
@onready var food_bar: ProgressBar = %FoodBar
@onready var food_value_label: Label = %FoodValueLabel
@onready var food_note_label: Label = %FoodNoteLabel
@onready var timber_fert_row: HBoxContainer = %TimberFertRow
@onready var tf_bar: ProgressBar = %TFBar
@onready var tf_value_label: Label = %TFValueLabel
@onready var wild_note: Label = %WildNote
@onready var stores_section: VBoxContainer = %StoresSection
@onready var workforce_section: VBoxContainer = %WorkforceSection
@onready var workforce_title: Label = %WorkforceTitle
@onready var jobs_list: VBoxContainer = %JobsList
@onready var workforce_note_label: Label = %WorkforceNoteLabel
@onready var construction_section: VBoxContainer = %ConstructionSection
@onready var blueprints_list: VBoxContainer = %BlueprintsList
@onready var ip_header: Label = %IPHeader
@onready var ip_list: VBoxContainer = %InProgressList
@onready var standing_row: HBoxContainer = %StandingRow
@onready var standing_label: Label = %StandingLabel
@onready var inline_order_button: Button = %InlineOrderButton
@onready var peasants_box: HBoxContainer = %PeasantsBox
@onready var peasants_label: Label = %PeasantsLabel
@onready var free_label: Label = %FreeLabel
@onready var work_through_button: Button = %WorkThroughButton
@onready var order_button: Button = %OrderButton
@onready var establish_camp_button: Button = %EstablishCampButton

# ---------------------------------------------------------------- templates
@onready var job_row_template: PanelContainer = $Templates/JobRowTemplate
@onready var off_land_row_template: PanelContainer = $Templates/OffLandRowTemplate
@onready var free_row_template: PanelContainer = $Templates/FreeRowTemplate
@onready var blueprint_row_template: PanelContainer = $Templates/BlueprintRowTemplate
@onready var blueprint_selected_probe: PanelContainer = $Templates/BlueprintSelectedProbe
@onready var wt_on_probe: PanelContainer = $Templates/WtOnStyleProbe
@onready var wt_on_hover_probe: PanelContainer = $Templates/WtOnHoverStyleProbe
@onready var ip_row_template: HBoxContainer = $Templates/InProgressRowTemplate

# ---------------------------------------------------------------- state
var _active_node_id: int = -1
var _blueprint_index: int = 0
var _blueprints: Array[BuildingData] = []
var _job_rows: Dictionary = {}
var _bp_rows: Array[Dictionary] = []
var _ip_rows: Array[Dictionary] = []
var _ip_signature: String = ""
var _stock_rows: Dictionary = {}
var _off_land_row: PanelContainer
var _free_row: PanelContainer
var _free_row_badge: Label
var _bp_style_normal: StyleBox
var _bp_style_selected: StyleBox
var _wt_style_off: StyleBox
var _wt_style_off_hover: StyleBox
var _wt_style_on: StyleBox
var _wt_style_on_hover: StyleBox
var _food_fill: StyleBoxFlat
var _famine_fill: StyleBoxFlat
var _wt_key_hint: String = "T"
var _order_key_hint: String = "B"
var _details_open: bool = false
var _last_timber: int = 0

# ---------------------------------------------------------------- lifecycle
func _ready() -> void:
	_bp_style_normal = blueprint_row_template.get_theme_stylebox("panel")
	_bp_style_selected = blueprint_selected_probe.get_theme_stylebox("panel")
	_wt_style_off = work_through_button.get_theme_stylebox("normal")
	_wt_style_off_hover = work_through_button.get_theme_stylebox("hover")
	_wt_style_on = wt_on_probe.get_theme_stylebox("panel")
	_wt_style_on_hover = wt_on_hover_probe.get_theme_stylebox("panel")
	_food_fill = (food_bar.get_theme_stylebox("fill") as StyleBoxFlat).duplicate() as StyleBoxFlat
	food_bar.add_theme_stylebox_override("fill", _food_fill)
	_famine_fill = (famine_bar.get_theme_stylebox("fill") as StyleBoxFlat).duplicate() as StyleBoxFlat
	famine_bar.add_theme_stylebox_override("fill", _famine_fill)

	_load_blueprints()
	_build_stock_rows()
	_build_job_rows()
	_build_famine_rows()
	_build_blueprint_rows()

	close_button.pressed.connect(_on_close_pressed)
	order_button.pressed.connect(_on_order_pressed)
	inline_order_button.pressed.connect(_on_order_pressed)
	establish_camp_button.pressed.connect(_on_establish_camp_pressed)
	work_through_button.pressed.connect(_on_work_through_pressed)
	details_button.pressed.connect(_on_details_pressed)

	# Live refresh: the panel follows stockpile growth on every day tick
	EventBus.day_ticked.connect(_on_day_ticked)
	# Keyboard blueprint cycling / ordering (C and B keys emit the requests)
	EventBus.ui.blueprint_cycle_requested.connect(_cycle_blueprint)
	EventBus.ui.blueprint_order_requested.connect(_on_order_pressed)

	_apply_key_hints()
	_refresh_blueprint_selection()

# ---------------------------------------------------------------- setup
## Finds a child inside a cloned template row (names are unique per row).
func _find(root_node: Node, node_name: String) -> Node:
	return root_node.find_child(node_name, true, false)

## Decorative icon child inside a composite button (built in the scene).
func _button_icon(button: Button) -> TextureRect:
	return button.find_child("Icon", true, false) as TextureRect

## Composes button labels from the key-binding config (single source of truth)
func _apply_key_hints() -> void:
	var bindings: KeyBindingSet = load("res://data/ui/keybindings.tres") as KeyBindingSet
	if bindings == null:
		return
	_wt_key_hint = bindings.get_display("work_through")
	_order_key_hint = bindings.get_display("order_building")
	establish_camp_button.text = "Establish Work Camp  (%s)" % bindings.get_display("establish_camp")
	close_button.tooltip_text = "Close  (%s)" % bindings.get_display("close_menu")
	_update_order_buttons()

func _load_blueprints() -> void:
	for path in BLUEPRINT_PATHS:
		if not ResourceLoader.exists(path):
			continue
		var bp: BuildingData = load(path) as BuildingData
		if bp != null:
			_blueprints.append(bp)

func _build_stock_rows() -> void:
	for def in STOCK_DEFS:
		_stock_rows[String(def["field"])] = {
			"trend_key": String(def["trend"]),
			"value": _find(self, String(def["value_node"])) as Label,
			"trend": _find(self, String(def["trend_node"])) as Label,
		}

func _build_job_rows() -> void:
	for def in JOB_DEFS:
		var key: String = String(def["key"])
		var row: PanelContainer = job_row_template.duplicate() as PanelContainer
		row.name = "Job_" + key
		jobs_list.add_child(row)
		var icon: TextureRect = _find(row, "Icon") as TextureRect
		icon.texture = load(String(def["icon"])) as Texture2D
		(_find(row, "Name") as Label).text = String(def["name"])
		(_find(row, "Sub") as Label).text = String(def["sub"])
		var minus_button: Button = _find(row, "Minus") as Button
		var plus_button: Button = _find(row, "Plus") as Button
		var count_label: Label = _find(row, "Count") as Label
		minus_button.pressed.connect(_on_step_pressed.bind(key, -1))
		plus_button.pressed.connect(_on_step_pressed.bind(key, 1))
		_job_rows[key] = {
			"row": row,
			"sub": _find(row, "Sub") as Label,
			"count": count_label,
			"minus": minus_button,
			"plus": plus_button,
			"minus_icon": _button_icon(minus_button),
			"plus_icon": _button_icon(plus_button),
		}

func _build_famine_rows() -> void:
	_off_land_row = off_land_row_template.duplicate() as PanelContainer
	_off_land_row.name = "OffLandRow"
	_off_land_row.visible = false
	jobs_list.add_child(_off_land_row)
	_free_row = free_row_template.duplicate() as PanelContainer
	_free_row.name = "FreeWorkersRow"
	_free_row.visible = false
	jobs_list.add_child(_free_row)
	_free_row_badge = _find(_free_row, "BadgeLabel") as Label

func _build_blueprint_rows() -> void:
	for i in _blueprints.size():
		var bp: BuildingData = _blueprints[i]
		var row: PanelContainer = blueprint_row_template.duplicate() as PanelContainer
		row.name = "Blueprint_%d" % i
		blueprints_list.add_child(row)
		var icon: TextureRect = _find(row, "Icon") as TextureRect
		icon.texture = load(_blueprint_icon(bp)) as Texture2D
		(_find(row, "Name") as Label).text = bp.display_name
		(_find(row, "Gives") as Label).text = _blueprint_gives_text(bp)
		var cost_panel: PanelContainer = _find(row, "Cost") as PanelContainer
		var cost_style: StyleBoxFlat = (cost_panel.get_theme_stylebox("panel") as StyleBoxFlat).duplicate() as StyleBoxFlat
		cost_panel.add_theme_stylebox_override("panel", cost_style)
		var amount_label: Label = _find(row, "Amount") as Label
		amount_label.text = str(int(bp.build_cost.get("Timber", 0)))
		var cost_icon: TextureRect = _find(row, "CostIcon") as TextureRect
		var row_button: Button = _find(row, "RowButton") as Button
		row_button.pressed.connect(_on_blueprint_pressed.bind(i))
		_bp_rows.append({
			"panel": row,
			"cost_style": cost_style,
			"cost_label": amount_label,
			"cost_icon": cost_icon,
		})

func _blueprint_icon(bp: BuildingData) -> String:
	return String(BLUEPRINT_ICONS.get(bp.building_id, HAMMER_ICON))

## Player-facing summary of what a blueprint adds: housing or job slots.
func _blueprint_gives_text(bp: BuildingData) -> String:
	var parts: PackedStringArray = []
	if bp.housing_capacity > 0:
		parts.append("+%d residents" % bp.housing_capacity)
	var job_types: Array[String] = []
	if bp.job_type != "" and bp.job_type != "housing":
		job_types.append(bp.job_type)
	for extra in bp.extra_job_types:
		if not job_types.has(extra):
			job_types.append(extra)
	for job_type in job_types:
		parts.append("+%d %s" % [bp.max_jobs, String(JOB_NAMES.get(job_type, job_type.capitalize()))])
	return " · ".join(parts)

# ---------------------------------------------------------------- public API
func open_inspection_window(node_id: int) -> void:
	EventBus.ui.debug("open_inspection_window node_id=" + str(node_id))
	_active_node_id = node_id
	_details_open = false
	_refresh_blueprint_selection()
	_refresh_display_metrics()
	body_scroll.scroll_vertical = 0

# ---------------------------------------------------------------- refresh
## Queries ManagementAPI and populates every display field in place (never
## rebuilds rows on a refresh, so the scroll position survives day ticks).
func _refresh_display_metrics() -> void:
	var api: Variant = ServiceLocator.get_management_service()
	if not api:
		return
	var data: Dictionary = api.get_node_inspection_data(_active_node_id)
	if data.is_empty():
		return

	var is_wilderness: bool = bool(data["is_camp_creatable"])
	var latched: bool = bool(data.get("famine_latched", false))
	var worker_count: int = int(data.get("worker_count", 0))
	var jobs: Dictionary = data["job_assignments"]
	var caps: Dictionary = data["job_caps"]

	# --- header
	node_name_label.text = String(data["node_name"])
	var tier_key: String = String(data["tier_name"])
	tier_label.text = String(TIER_NAMES.get(tier_key, tier_key.capitalize())).to_upper()
	zone_id_label.text = "Zone %d" % int(data["node_id"])
	var canopy_pct: float = float(data["canopy"]) * 100.0
	canopy_bar.value = canopy_pct
	canopy_value_label.text = "%d%%" % roundi(canopy_pct)
	meta_label.text = "Canopy %d%% · Timber fertility %.2f" % [roundi(canopy_pct), float(data["timber_fertility"])]
	famine_badge.visible = latched

	# --- organization gauge
	var org: int = int(data.get("camp_organization", 0))
	var org_bonus: int = int(data.get("org_bonus_pct", 0))
	org_bar.value = float(org)
	org_value_label.text = "%d/100" % org
	var foreman_assigned: int = int(jobs["foreman"]["assigned"])
	if foreman_assigned > 0:
		org_note_label.text = "Foreman holds it steady · +%d%% yields" % org_bonus
	else:
		org_note_label.text = "No foreman — decays daily"

	# --- food countdown (shown only while starvation is pending or latched)
	var food_days: int = int(data.get("food_days", -1))
	var show_food: bool = not is_wilderness and (food_days >= 0 or latched)
	food_section.visible = show_food
	if show_food:
		var days: int = maxi(food_days, 0)
		food_bar.value = minf(float(days), FOOD_BAR_MAX_DAYS)
		food_value_label.text = "%d %s" % [days, "day" if days == 1 else "days"]
		if latched:
			food_value_label.add_theme_color_override("font_color", COLOR_VALUE_DANGER)
			food_note_label.text = "Reserves exhausted — foragers repay the debt first."
			_food_fill.bg_color = COLOR_FOOD_FILL_RED
		elif food_days <= 3:
			food_value_label.add_theme_color_override("font_color", COLOR_VALUE_LOW)
			food_note_label.text = "Running out at the current burn — post foragers or ration."
			_food_fill.bg_color = COLOR_FOOD_FILL_AMBER
		else:
			food_value_label.add_theme_color_override("font_color", COLOR_VALUE)
			food_note_label.text = "until starvation at the current burn rate."
			_food_fill.bg_color = COLOR_FOOD_FILL_GOLD

	# --- stockpile rows: value + per-day trend
	var trends: Dictionary = data.get("stock_trends", {})
	for field_key in _stock_rows.keys():
		var stock_row: Dictionary = _stock_rows[field_key]
		(stock_row["value"] as Label).text = str(int(data.get(String(field_key), 0)))
		var trend_label: Label = stock_row["trend"] as Label
		var delta: int = int(trends.get(String(stock_row["trend_key"]), 0))
		if delta > 0:
			trend_label.text = "+%d" % delta
			trend_label.add_theme_color_override("font_color", COLOR_TREND_UP)
		elif delta < 0:
			trend_label.text = "-%d" % absi(delta)
			trend_label.add_theme_color_override("font_color", COLOR_TREND_DOWN)
		else:
			trend_label.text = "0"
			trend_label.add_theme_color_override("font_color", COLOR_TREND_FLAT)

	# --- workforce: one stepper row per built role, off-land row in famine.
	# The stepper edits the posted target (what the API accepts immediately);
	# "assigned" settles on the next day tick, so the row mirrors the target.
	var posted_total: int = 0
	for job_key in JOB_NAMES.keys():
		posted_total += int(jobs[String(job_key)]["target"])
	var free_workers: int = maxi(0, worker_count - posted_total)
	workforce_title.text = "WORKFORCE" if latched else "WORKFORCE · %d PEASANTS" % worker_count
	_off_land_row.visible = latched
	if latched:
		for def in JOB_DEFS:
			(_job_rows[String(def["key"])]["row"] as Control).visible = false
		(_find(_off_land_row, "BadgeLabel") as Label).text = "%d / %d" % [int(data.get("famine", 0)), worker_count]
		_free_row.visible = false
		workforce_note_label.visible = true
		workforce_note_label.text = "Postings are locked during famine — they resume when it lifts."
	else:
		var hidden_roles: PackedStringArray = []
		for def in JOB_DEFS:
			var key: String = String(def["key"])
			var row_data: Dictionary = _job_rows[key]
			var row_control: Control = row_data["row"] as Control
			var cap: int = int(caps.get(key, 0))
			var posted: int = int(jobs[key]["target"])
			row_control.visible = cap > 0
			if cap <= 0:
				hidden_roles.append(String(def["name"]))
				continue
			(row_data["count"] as Label).text = "%d/%d" % [posted, cap]
			if key == "foreman":
				(row_data["sub"] as Label).text = "+%d%% yields" % org_bonus
			var can_remove: bool = posted > 0
			var can_add: bool = posted < cap and free_workers > 0
			(row_data["minus"] as Button).disabled = not can_remove
			(row_data["plus"] as Button).disabled = not can_add
			(row_data["minus_icon"] as TextureRect).modulate = COLOR_STEP_ICON if can_remove else COLOR_STEP_ICON_OFF
			(row_data["plus_icon"] as TextureRect).modulate = COLOR_STEP_ICON if can_add else COLOR_STEP_ICON_OFF
		_free_row.visible = true
		_free_row_badge.text = "%d free" % free_workers
		if hidden_roles.size() > 0:
			workforce_note_label.visible = true
			workforce_note_label.text = "No workplace yet for %s." % ", ".join(hidden_roles)
		else:
			workforce_note_label.visible = false

	# --- construction: blueprint affordability, progress rows, standing list
	_last_timber = int(data["timber_stock"])
	for i in _bp_rows.size():
		var bp: BuildingData = _blueprints[i]
		_set_row_affordable(_bp_rows[i], _last_timber >= int(bp.build_cost.get("Timber", 0)))
	_update_order_buttons()

	var buildings: Array = data["buildings"]
	var in_progress: Array[Dictionary] = []
	var sig_parts: PackedStringArray = []
	for entry in buildings:
		var building: Dictionary = entry
		if bool(building["completed"]):
			continue
		in_progress.append(building)
		sig_parts.append("%s:%d" % [String(building["name"]), int(building["total"])])
	var signature: String = "|".join(sig_parts)
	if signature != _ip_signature:
		_rebuild_progress_rows(in_progress)
		_ip_signature = signature
	else:
		_update_progress_rows(in_progress)
	ip_header.visible = in_progress.size() > 0
	ip_list.visible = in_progress.size() > 0
	_refresh_standing(buildings)

	# --- famine banner
	var starving: int = int(data.get("starving", 0))
	var has_status: bool = latched or starving > 0
	famine_panel.visible = has_status
	famine_title.visible = latched
	famine_sub_label.visible = latched
	famine_bar_row.visible = latched
	details_button.visible = latched
	famine_explain_label.visible = latched and _details_open
	details_button.text = "Hide details" if _details_open else "What is happening?"
	if latched:
		var deficit: int = int(data.get("famine_deficit", 0))
		var banked: int = int(data.get("famine_banked", 0))
		var needed: int = maxi(1, int(data.get("famine_needed", 1)))
		starving_label.text = "%d living off the land" % int(data.get("famine", 0))
		famine_sub_label.text = "Workplaces unmanned · ration debt %d · Organization draining daily" % deficit
		famine_bar.max_value = float(needed)
		famine_bar.value = clampf(float(banked), 0.0, float(needed))
		famine_bar_label.text = "%d / %d banked" % [banked, needed]
		famine_explain_label.text = "Workplaces unmanned, construction paused (except work-through). " \
			+ "The camp owes %d rations — foraging repays the debt first, then banks toward %d rations (%d/%d banked). " % [deficit, needed, banked - deficit, needed] \
			+ "Only a clean ledger + full pantry ends the famine. Camp Organization drains daily."
	else:
		starving_label.text = "⚠ %d starving — assign foragers!" % starving

	# --- footer: peasants, work-through (famine), primary action
	peasants_box.visible = not is_wilderness
	peasants_label.text = "%d peasants" % worker_count
	if latched:
		free_label.text = "· foraging"
		free_label.add_theme_color_override("font_color", COLOR_FORAGING)
		free_label.visible = true
	else:
		free_label.text = "· %d free" % free_workers
		free_label.add_theme_color_override("font_color", COLOR_FREE)
		free_label.visible = free_workers > 0
	work_through_button.visible = latched
	var work_through_on: bool = bool(data.get("work_through_famine", false))
	work_through_button.text = "Work through starvation: %s  (%s)" % ["ON" if work_through_on else "OFF", _wt_key_hint]
	_style_work_through(work_through_on)
	order_button.visible = not is_wilderness and not latched
	inline_order_button.visible = not is_wilderness and latched
	establish_camp_button.visible = is_wilderness

	# --- section visibility: wilderness shows the survey, camp shows the rest
	wild_section.visible = is_wilderness
	wild_note.visible = is_wilderness
	timber_fert_row.visible = is_wilderness
	land_title.visible = not is_wilderness
	stores_section.visible = not is_wilderness
	workforce_section.visible = not is_wilderness
	construction_section.visible = not is_wilderness
	org_row.visible = not is_wilderness
	org_note_label.visible = not is_wilderness
	if is_wilderness:
		var fertility: float = float(data.get("timber_fertility", 0.0))
		tf_bar.value = fertility * 100.0
		tf_value_label.text = "%.2f" % fertility

# ---------------------------------------------------------------- state paint
func _set_row_affordable(row_data: Dictionary, affordable: bool) -> void:
	var cost_style: StyleBoxFlat = row_data["cost_style"] as StyleBoxFlat
	var cost_label: Label = row_data["cost_label"] as Label
	var cost_icon: TextureRect = row_data["cost_icon"] as TextureRect
	if affordable:
		cost_style.bg_color = COLOR_COST_OK
		cost_style.border_color = COLOR_COST_OK_BORDER
		cost_label.add_theme_color_override("font_color", COLOR_VALUE)
		cost_icon.modulate = COLOR_VALUE
	else:
		cost_style.bg_color = COLOR_COST_NO
		cost_style.border_color = COLOR_COST_NO_BORDER
		cost_label.add_theme_color_override("font_color", COLOR_VALUE_DANGER)
		cost_icon.modulate = COLOR_VALUE_DANGER

func _style_work_through(enabled: bool) -> void:
	if enabled:
		work_through_button.add_theme_stylebox_override("normal", _wt_style_on)
		work_through_button.add_theme_stylebox_override("hover", _wt_style_on_hover)
		work_through_button.add_theme_color_override("font_color", COLOR_WT_ON_FONT)
		work_through_button.add_theme_color_override("font_hover_color", COLOR_WT_ON_FONT)
		_button_icon(work_through_button).modulate = COLOR_WT_ON_FONT
	else:
		work_through_button.add_theme_stylebox_override("normal", _wt_style_off)
		work_through_button.add_theme_stylebox_override("hover", _wt_style_off_hover)
		work_through_button.add_theme_color_override("font_color", COLOR_WT_OFF_FONT)
		work_through_button.add_theme_color_override("font_hover_color", COLOR_WT_OFF_FONT)
		_button_icon(work_through_button).modulate = COLOR_WT_OFF_FONT

func _refresh_standing(buildings: Array) -> void:
	var order: Array[String] = []
	var counts: Dictionary = {}
	for entry in buildings:
		var building: Dictionary = entry
		if not bool(building["completed"]):
			continue
		var building_name: String = String(building["name"])
		if not counts.has(building_name):
			counts[building_name] = 0
			order.append(building_name)
		counts[building_name] = int(counts[building_name]) + 1
	if order.is_empty():
		standing_row.visible = false
		return
	var parts: PackedStringArray = []
	for building_name in order:
		var n: int = int(counts[building_name])
		if n == 1:
			parts.append(building_name)
		else:
			parts.append("%s ×%d" % [building_name, n])
	standing_label.text = "Standing: " + " · ".join(parts)
	standing_row.visible = true

func _rebuild_progress_rows(in_progress: Array[Dictionary]) -> void:
	# Keep the reader's place: detaching children collapses the scroll range
	# for a frame, so remember the offset and re-apply it after re-adding.
	var keep_scroll: int = body_scroll.scroll_vertical
	for child in ip_list.get_children():
		ip_list.remove_child(child)
		child.queue_free()
	_ip_rows.clear()
	for i in in_progress.size():
		var building: Dictionary = in_progress[i]
		var row: HBoxContainer = ip_row_template.duplicate() as HBoxContainer
		row.name = "Progress_%d" % i
		ip_list.add_child(row)
		var icon: TextureRect = _find(row, "Icon") as TextureRect
		icon.texture = load(String(BUILDING_ICONS.get(String(building["name"]), HAMMER_ICON))) as Texture2D
		(_find(row, "Name") as Label).text = String(building["name"])
		_ip_rows.append({
			"bar": _find(row, "Bar") as ProgressBar,
			"amount": _find(row, "Amount") as Label,
		})
	_update_progress_rows(in_progress)
	body_scroll.scroll_vertical = keep_scroll

func _update_progress_rows(in_progress: Array[Dictionary]) -> void:
	for i in mini(_ip_rows.size(), in_progress.size()):
		var building: Dictionary = in_progress[i]
		var total: float = maxf(1.0, float(building["total"]))
		var progress: float = float(building["progress"])
		var row_data: Dictionary = _ip_rows[i]
		(row_data["bar"] as ProgressBar).value = clampf(progress / total * 100.0, 0.0, 100.0)
		(row_data["amount"] as Label).text = "%d/%d" % [int(progress), int(total)]

## Highlights the selected blueprint row and refreshes both Order buttons
func _refresh_blueprint_selection() -> void:
	for i in _bp_rows.size():
		var row_panel: PanelContainer = _bp_rows[i]["panel"] as PanelContainer
		if i == _blueprint_index:
			row_panel.add_theme_stylebox_override("panel", _bp_style_selected)
		else:
			row_panel.add_theme_stylebox_override("panel", _bp_style_normal)
	_update_order_buttons()

func _update_order_buttons() -> void:
	var bp: BuildingData = _selected_blueprint()
	if bp == null:
		order_button.text = "No blueprints"
		inline_order_button.text = "No blueprints"
		order_button.disabled = true
		inline_order_button.disabled = true
		return
	var order_text: String = "Order %s  (%s)" % [bp.display_name, _order_key_hint]
	order_button.text = order_text
	inline_order_button.text = order_text
	# Orders are always allowed: the API pays what is in stock and builders
	# gather the shortfall while construction is queued. The cost chip turns
	# red to flag the shortfall; the tooltip explains what will happen.
	var shortfall: int = maxi(0, int(bp.build_cost.get("Timber", 0)) - _last_timber)
	order_button.disabled = false
	inline_order_button.disabled = false
	_button_icon(order_button).modulate = COLOR_BTN_TEXT
	_button_icon(inline_order_button).modulate = COLOR_BTN_TEXT
	if shortfall > 0:
		var tip: String = "Missing %d timber — order now and builders will gather it  (%s)" % [shortfall, _order_key_hint]
		order_button.tooltip_text = tip
		inline_order_button.tooltip_text = tip
	else:
		var tip_ok: String = "Start construction now  (%s)" % _order_key_hint
		order_button.tooltip_text = tip_ok
		inline_order_button.tooltip_text = tip_ok

func _selected_blueprint() -> BuildingData:
	if _blueprints.is_empty():
		return null
	return _blueprints[_blueprint_index % _blueprints.size()]

# ---------------------------------------------------------------- input / actions
func _on_step_pressed(job_key: String, delta: int) -> void:
	EventBus.ui.debug("Adjust job %s %+d pressed (node=%d)" % [job_key, delta, _active_node_id])
	var api: Variant = ServiceLocator.get_management_service()
	if api:
		var ok: bool = api.adjust_job_target(_active_node_id, job_key, delta)
		EventBus.ui.debug("Adjust job %s result: %s" % [job_key, str(ok)])
		_refresh_display_metrics()

func _on_blueprint_pressed(index: int) -> void:
	_blueprint_index = index
	var bp: BuildingData = _selected_blueprint()
	if bp:
		EventBus.ui.debug("Blueprint selected: " + bp.display_name)
	_refresh_blueprint_selection()

func _cycle_blueprint() -> void:
	if _blueprints.is_empty():
		return
	_blueprint_index = (_blueprint_index + 1) % _blueprints.size()
	var bp: BuildingData = _selected_blueprint()
	if bp:
		EventBus.ui.debug("Blueprint selection cycled to " + bp.display_name)
	_refresh_blueprint_selection()

func _on_order_pressed() -> void:
	if _active_node_id == -1:
		EventBus.ui.message_logged.emit("Open a zone inspection first (press 1-9, then Enter).", "warn")
		return
	var api: Variant = ServiceLocator.get_management_service()
	if not api:
		return
	var blueprint: BuildingData = _selected_blueprint()
	if blueprint == null:
		EventBus.ui.message_logged.emit("No blueprints available yet.", "warn")
		return
	EventBus.ui.debug("Attempted to order building (node=" + str(_active_node_id) + ")")
	var ok: bool = api.order_building(_active_node_id, blueprint)
	if ok:
		EventBus.ui.debug("Building order succeeded")
		_refresh_display_metrics()

func _on_establish_camp_pressed() -> void:
	EventBus.ui.debug("Establish Camp pressed (node=" + " " + str(_active_node_id) + " " + ")")
	var api: Variant = ServiceLocator.get_management_service()
	if api:
		api.establish_camp(_active_node_id)
		_refresh_display_metrics()

func _on_work_through_pressed() -> void:
	var api: Variant = ServiceLocator.get_management_service()
	if api and _active_node_id != -1:
		var data: Dictionary = api.get_node_inspection_data(_active_node_id)
		api.toggle_work_through_famine(_active_node_id, not bool(data.get("work_through_famine", false)))
		_refresh_display_metrics()

func _on_details_pressed() -> void:
	_details_open = not _details_open
	_refresh_display_metrics()

func _on_close_pressed() -> void:
	EventBus.ui.zone_deselected.emit()

## Live-refresh while the panel is visible on each day tick
func _on_day_ticked(_day: int) -> void:
	if _active_node_id != -1 and visible:
		_refresh_display_metrics()