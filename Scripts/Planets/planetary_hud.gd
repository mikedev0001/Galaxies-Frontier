
extends CanvasLayer

# GALACTIC FRONTIER - PLANETARY SPACEPORT
# MARKET / EQUIPMENT PROCUREMENT / SHIP CONFIGURATION


# ==================================================
# NODE REFERENCES
# ==================================================

@onready var main_panel: PanelContainer = $MainPanel


# ==================================================
# COLORS
# ==================================================

const BG: Color = Color("#0B0919")
const PANEL: Color = Color("#100D24")
const PANEL_LIGHT: Color = Color("#272056")
const BORDER: Color = Color("#332B5C")

const PURPLE: Color = Color("#818CF8")
const WHITE: Color = Color("#E9E7FF")
const MUTED: Color = Color("#A5A0BE")
const AMBER: Color = Color("#F4BD62")
const GREEN: Color = Color("#63DDAA")
const RED: Color = Color("#FF776F")

const DISPLAY_FONT: Font = preload("res://Fonts/Exo_2/Exo2-VariableFont_wght.ttf")


# ==================================================
# MARKET CONFIGURATION
# ==================================================

@export_group("Market")

@export var repair_cost: int = 500

@export var rocket_launcher_price: int = 3500
@export var rocket_pack_price: int = 500
@export var rockets_per_pack: int = 5

@export var machine_gun_ammo_price: int = 250


# ==================================================
# UI REFERENCES
# ==================================================

var status_label: Label = null
var credits_label: Label = null

var product_container: VBoxContainer = null
var ship_preview: TextureRect = null
var installed_container: VBoxContainer = null
var integrity_bar: ProgressBar = null
var integrity_label: Label = null
var category_buttons: Dictionary = {}


# ==================================================
# MARKET STATE
# ==================================================

var current_category: String = "ENGINE SYSTEMS"
var current_player: Node2D = null


const CATEGORIES: Array[String] = [
	"ENGINE SYSTEMS",
	"WEAPON SYSTEMS",
	"POWER SYSTEMS",
	"TARGETING SYSTEMS",
	"SUPPLIES"
]


# ==================================================
# MARKET DATABASE
# ==================================================

const MARKET_ITEMS: Array[Dictionary] = [

	# ------------------------------------------
	# ENGINE SYSTEMS
	# ------------------------------------------

	{
		"id": "side_engines",
		"name": "TWIN SIDE ENGINES",
		"description": "Install two additional propulsion engines. Increases total thrust by 50%.",
		"price": 2500,
		"category": "ENGINE SYSTEMS",
		"type": "upgrade"
	},

	# ------------------------------------------
	# WEAPON SYSTEMS
	# ------------------------------------------

	{
		"id": "rocket_launcher",
		"name": "SINGLE ROCKET LAUNCHER",
		"description": "Install one rocket launcher on the right-side weapon mount.",
		"price": 3500,
		"category": "WEAPON SYSTEMS",
		"type": "rocket_launcher"
	},

	# ------------------------------------------
	# POWER SYSTEMS
	# ------------------------------------------

	{
		"id": "speed_boost",
		"name": "SPEED ENHANCEMENT",
		"description": "Unlock an enhanced ship speed system.",
		"price": 1800,
		"category": "POWER SYSTEMS",
		"type": "powerup"
	},

	{
		"id": "acceleration_boost",
		"name": "ACCELERATION ENHANCEMENT",
		"description": "Improve engine acceleration.",
		"price": 2000,
		"category": "POWER SYSTEMS",
		"type": "powerup"
	},

	{
		"id": "maneuverability_boost",
		"name": "MANEUVERABILITY SYSTEM",
		"description": "Improve ship rotation and handling.",
		"price": 2200,
		"category": "POWER SYSTEMS",
		"type": "powerup"
	},

	# ------------------------------------------
	# TARGETING SYSTEMS
	# ------------------------------------------

	{
		"id": "rocket_lock_on",
		"name": "ROCKET LOCK-ON SYSTEM",
		"description": "Unlock guided rocket targeting.",
		"price": 3000,
		"category": "TARGETING SYSTEMS",
		"type": "upgrade"
	},

	# ------------------------------------------
	# SUPPLIES
	# ------------------------------------------

	{
		"id": "ammunition",
		"name": "MACHINE GUN AMMUNITION",
		"description": "Purchase 100 additional rounds.",
		"price": 250,
		"category": "SUPPLIES",
		"type": "ammunition"
	},

	{
		"id": "rocket_pack",
		"name": "ROCKET AMMUNITION PACK",
		"description": "Purchase 5 additional rockets. Requires an installed launcher.",
		"price": 500,
		"category": "SUPPLIES",
		"type": "rocket_pack"
	},

	{
		"id": "repair_kits",
		"name": "SHIP REPAIR KIT",
		"description": "One emergency repair kit.",
		"price": 500,
		"category": "SUPPLIES",
		"type": "repair"
	}
]


# ==================================================
# READY
# ==================================================

func _ready() -> void:
	current_player = get_tree().get_first_node_in_group("player") as Node2D

	if not Economy.credits_changed.is_connected(_on_credits_changed):
		Economy.credits_changed.connect(_on_credits_changed)

	if not Economy.inventory_changed.is_connected(_on_market_inventory_changed):
		Economy.inventory_changed.connect(_on_market_inventory_changed)

	create_terminal()


# ==================================================
# UI CLEANUP
# ==================================================

func clear_interface() -> void:
	for child: Node in main_panel.get_children():
		main_panel.remove_child(child)
		child.queue_free()

	status_label = null
	credits_label = null
	product_container = null
	ship_preview = null
	installed_container = null
	integrity_bar = null
	integrity_label = null
	category_buttons.clear()


# ==================================================
# PANEL CONFIGURATION
# ==================================================

func configure_panel(width: float, height: float) -> void:
	clear_interface()

	var viewport_size: Vector2 = get_viewport().get_visible_rect().size

	var final_width: float = minf(
		width,
		maxf(viewport_size.x - 32.0, 200.0)
	)

	var final_height: float = minf(
		height,
		maxf(viewport_size.y - 32.0, 200.0)
	)

	main_panel.set_anchors_preset(Control.PRESET_CENTER)

	main_panel.offset_left = -final_width / 2.0
	main_panel.offset_right = final_width / 2.0

	main_panel.offset_top = -final_height / 2.0
	main_panel.offset_bottom = final_height / 2.0

	main_panel.custom_minimum_size = Vector2.ZERO

	var style: StyleBoxFlat = StyleBoxFlat.new()

	style.bg_color = BG
	style.border_color = BORDER

	style.set_border_width_all(1)
	style.set_corner_radius_all(4)

	style.content_margin_left = 12.0
	style.content_margin_right = 12.0
	style.content_margin_top = 10.0
	style.content_margin_bottom = 10.0

	main_panel.add_theme_stylebox_override("panel", style)


func configure_terminal_panel() -> void:
	clear_interface()

	var viewport_size: Vector2 = get_viewport().get_visible_rect().size

	var panel_width: float = minf(470.0, maxf(viewport_size.x * 0.42, 250.0))

	main_panel.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	main_panel.offset_left = -panel_width - 24.0
	main_panel.offset_right = -24.0
	main_panel.offset_top = 24.0
	main_panel.offset_bottom = viewport_size.y - 24.0

	main_panel.custom_minimum_size = Vector2.ZERO

	var style: StyleBoxFlat = StyleBoxFlat.new()

	style.bg_color = Color(BG, 0.96)
	style.border_color = BORDER
	style.border_width_left = 3
	style.border_width_top = 1
	style.border_width_right = 1
	style.border_width_bottom = 1
	style.content_margin_left = 22.0
	style.content_margin_right = 22.0
	style.content_margin_top = 20.0
	style.content_margin_bottom = 18.0

	main_panel.add_theme_stylebox_override("panel", style)


# ==================================================
# UI ELEMENT HELPERS
# ==================================================

func create_label(
	text_value: String,
	font_size: int,
	color: Color
) -> Label:
	var label: Label = Label.new()

	label.text = text_value
	label.add_theme_font_override("font", DISPLAY_FONT)

	label.add_theme_font_size_override(
		"font_size",
		font_size
	)

	label.add_theme_color_override(
		"font_color",
		color
	)

	return label


func create_button(
	text_value: String,
	color: Color = PURPLE,
	height: float = 46.0
) -> Button:
	var button: Button = Button.new()

	button.text = text_value

	button.custom_minimum_size = Vector2(0.0, height)
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT

	button.add_theme_font_size_override("font_size", 12)

	button.add_theme_color_override("font_color", WHITE)
	button.add_theme_color_override("font_hover_color", color)
	button.add_theme_color_override("font_pressed_color", color)
	button.add_theme_color_override("font_focus_color", color)
	button.add_theme_font_override("font", DISPLAY_FONT)

	var normal: StyleBoxFlat = StyleBoxFlat.new()

	normal.bg_color = PANEL
	normal.border_color = BORDER
	normal.border_width_left = 2
	normal.border_width_top = 1
	normal.border_width_right = 1
	normal.border_width_bottom = 1
	normal.content_margin_left = 16.0
	normal.content_margin_right = 16.0
	normal.content_margin_top = 8.0
	normal.content_margin_bottom = 8.0

	var hover: StyleBoxFlat = StyleBoxFlat.new()

	hover.bg_color = PANEL_LIGHT
	hover.border_color = color

	hover.border_width_left = 3
	hover.border_width_top = 1
	hover.border_width_right = 1
	hover.border_width_bottom = 1
	hover.content_margin_left = 16.0
	hover.content_margin_right = 16.0
	hover.content_margin_top = 8.0
	hover.content_margin_bottom = 8.0

	var pressed: StyleBoxFlat = StyleBoxFlat.new()

	pressed.bg_color = Color("#392F72")
	pressed.border_color = color

	pressed.border_width_left = 3
	pressed.border_width_top = 1
	pressed.border_width_right = 1
	pressed.border_width_bottom = 1
	pressed.content_margin_left = 16.0
	pressed.content_margin_right = 16.0
	pressed.content_margin_top = 8.0
	pressed.content_margin_bottom = 8.0

	button.add_theme_stylebox_override("normal", normal)
	button.add_theme_stylebox_override("hover", hover)
	button.add_theme_stylebox_override("pressed", pressed)
	button.add_theme_stylebox_override("focus", hover)

	return button


func create_separator(parent: Control) -> void:
	var separator: HSeparator = HSeparator.new()

	separator.add_theme_color_override(
		"separator",
		BORDER
	)

	parent.add_child(separator)


func create_section_title(
	parent: Control,
	text_value: String
) -> void:
	parent.add_child(
		create_label(text_value, 11, PURPLE)
	)


# ==================================================
# ECONOMY SIGNALS
# ==================================================

func _on_credits_changed(amount: int) -> void:
	if is_instance_valid(credits_label):
		credits_label.text = str(amount) + " CR"


func _on_market_inventory_changed() -> void:
	if is_instance_valid(installed_container):
		refresh_installed_systems()

	if is_instance_valid(product_container):
		refresh_products()


func set_status(message: String, color: Color) -> void:
	if is_instance_valid(status_label):
		status_label.text = message

		status_label.add_theme_color_override(
			"font_color",
			color
		)


# ==================================================
# LEFT-SIDE PLANET TERMINAL
# ==================================================

func create_terminal() -> void:
	configure_terminal_panel()

	var root: VBoxContainer = VBoxContainer.new()
	root.name = "PlanetCommandDeck"
	root.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_theme_constant_override("separation", 11)
	main_panel.add_child(root)

	var heading := HBoxContainer.new()
	heading.add_theme_constant_override("separation", 10)
	root.add_child(heading)

	var title_stack := VBoxContainer.new()
	title_stack.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_stack.add_theme_constant_override("separation", 3)
	title_stack.add_child(create_label("PLANETARY PORT", 18, WHITE))
	title_stack.add_child(create_label("LANDING SERVICES  /  HANGAR H", 9, PURPLE))
	heading.add_child(title_stack)

	var balance_style := StyleBoxFlat.new()
	balance_style.bg_color = PANEL_LIGHT
	balance_style.border_color = BORDER
	balance_style.border_width_left = 3
	balance_style.border_width_top = 1
	balance_style.border_width_right = 1
	balance_style.border_width_bottom = 1
	balance_style.content_margin_left = 10.0
	balance_style.content_margin_right = 10.0
	balance_style.content_margin_top = 6.0
	balance_style.content_margin_bottom = 6.0

	var balance_panel := PanelContainer.new()
	balance_panel.add_theme_stylebox_override("panel", balance_style)
	heading.add_child(balance_panel)

	var balance_stack := VBoxContainer.new()
	balance_stack.add_theme_constant_override("separation", 1)
	balance_stack.add_child(create_label("AVAILABLE CREDITS", 8, MUTED))
	credits_label = create_label(str(Economy.credits) + " CR", 13, AMBER)
	balance_stack.add_child(credits_label)
	balance_panel.add_child(balance_stack)

	create_separator(root)

	var location_panel := PanelContainer.new()
	var location_style := StyleBoxFlat.new()
	location_style.bg_color = PANEL
	location_style.border_color = BORDER
	location_style.set_border_width_all(1)
	location_style.content_margin_left = 12.0
	location_style.content_margin_right = 12.0
	location_style.content_margin_top = 12.0
	location_style.content_margin_bottom = 12.0
	location_panel.add_theme_stylebox_override("panel", location_style)
	root.add_child(location_panel)

	var location_content := VBoxContainer.new()
	location_content.add_theme_constant_override("separation", 8)
	location_panel.add_child(location_content)

	var arrival_row := HBoxContainer.new()
	arrival_row.add_theme_constant_override("separation", 12)
	location_content.add_child(arrival_row)

	var landing_mark := PanelContainer.new()
	landing_mark.custom_minimum_size = Vector2(74.0, 74.0)
	var mark_style := StyleBoxFlat.new()
	mark_style.bg_color = PANEL_LIGHT
	mark_style.border_color = PURPLE
	mark_style.set_border_width_all(1)
	landing_mark.add_theme_stylebox_override("panel", mark_style)
	arrival_row.add_child(landing_mark)

	var hangar_icon := TextureRect.new()
	hangar_icon.name = "LandingMark"
	hangar_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	hangar_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	hangar_icon.custom_minimum_size = Vector2(60.0, 60.0)
	hangar_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var landing_pad := get_parent().get_node_or_null("LandingPad/H") as Sprite2D
	if is_instance_valid(landing_pad):
		hangar_icon.texture = landing_pad.texture
	landing_mark.add_child(hangar_icon)

	var identity := VBoxContainer.new()
	identity.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	identity.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	identity.add_theme_constant_override("separation", 3)
	arrival_row.add_child(identity)
	identity.add_child(create_label("YOU ARE LANDED AT", 9, MUTED))
	var planet_name_label := create_label(_get_planet_display_name(), 19, WHITE)
	planet_name_label.name = "PlanetName"
	planet_name_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	identity.add_child(planet_name_label)
	identity.add_child(create_label("LOCAL PORT  /  HANGAR H", 9, PURPLE))

	create_separator(location_content)

	var description := create_label(_get_planet_description(), 10, WHITE)
	description.name = "PlanetDescription"
	description.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	location_content.add_child(description)

	var hull_card := PanelContainer.new()
	var hull_style := StyleBoxFlat.new()
	hull_style.bg_color = BG
	hull_style.border_color = BORDER
	hull_style.set_border_width_all(1)
	hull_style.content_margin_left = 10.0
	hull_style.content_margin_right = 10.0
	hull_style.content_margin_top = 8.0
	hull_style.content_margin_bottom = 8.0
	hull_card.add_theme_stylebox_override("panel", hull_style)
	location_content.add_child(hull_card)

	var hull_content := VBoxContainer.new()
	hull_content.add_theme_constant_override("separation", 5)
	hull_card.add_child(hull_content)

	var hull_header := HBoxContainer.new()
	hull_content.add_child(hull_header)
	hull_header.add_child(create_label("SHIP INTEGRITY", 10, MUTED))
	var hull_spacer := Control.new()
	hull_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hull_header.add_child(hull_spacer)
	integrity_label = create_label("--", 11, WHITE)
	integrity_label.name = "IntegrityLabel"
	hull_header.add_child(integrity_label)

	integrity_bar = ProgressBar.new()
	integrity_bar.name = "IntegrityBar"
	integrity_bar.custom_minimum_size = Vector2(0.0, 12.0)
	integrity_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	integrity_bar.show_percentage = false
	integrity_bar.add_theme_stylebox_override("background", _make_meter_style(PANEL_LIGHT))
	integrity_bar.add_theme_stylebox_override("fill", _make_meter_style(PURPLE))
	hull_content.add_child(integrity_bar)
	_refresh_integrity_display()

	var services := VBoxContainer.new()
	services.add_theme_constant_override("separation", 8)
	root.add_child(services)
	services.add_child(create_label("HANGAR SERVICES", 11, WHITE))
	create_separator(services)

	var repair_button := create_button(
		"REPAIR HULL    /    %d CR" % repair_cost,
		PURPLE,
		44.0
	)
	repair_button.name = "RepairButton"
	services.add_child(repair_button)
	repair_button.pressed.connect(_on_repair_pressed)

	var market_button := create_button(
		"OPEN PLANETARY MARKET",
		PURPLE,
		44.0
	)
	market_button.name = "MarketButton"
	services.add_child(market_button)
	market_button.pressed.connect(create_market)

	status_label = create_label("LANDING SERVICES ONLINE", 9, GREEN)
	status_label.name = "ServiceStatus"
	services.add_child(status_label)

	var footer_spacer := Control.new()
	footer_spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(footer_spacer)

	create_separator(root)
	var leave_button := create_button("DEPART PLANET", RED, 44.0)
	leave_button.name = "DepartButton"
	root.add_child(leave_button)
	leave_button.pressed.connect(_on_leave_pressed)
	var footer := create_label("PLANETARY TRANSIT NETWORK  /  CONNECTED", 8, MUTED)
	footer.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	root.add_child(footer)


func _get_planet_display_name() -> String:
	var planetary_system := get_parent()
	if is_instance_valid(planetary_system) and "planet_display_name" in planetary_system:
		var display_name: String = str(planetary_system.get("planet_display_name"))
		if not display_name.is_empty():
			return display_name
	return "PLANETARY OUTPOST"


func _get_planet_description() -> String:
	var planetary_system := get_parent()
	if is_instance_valid(planetary_system) and "planet_description" in planetary_system:
		var description: String = str(planetary_system.get("planet_description"))
		if not description.is_empty():
			return description
	return "Surface services are available at this landing site."


func _make_meter_style(fill_color: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill_color
	style.set_corner_radius_all(3)
	return style


func _refresh_integrity_display() -> void:
	if not is_instance_valid(integrity_bar) or not is_instance_valid(integrity_label):
		return

	if not is_instance_valid(current_player):
		current_player = get_tree().get_first_node_in_group("player") as Node2D

	if not is_instance_valid(current_player):
		integrity_bar.value = 0.0
		integrity_label.text = "NO SHIP LINK"
		return

	if not current_player.has_method("repair_ship"):
		integrity_bar.value = 0.0
		integrity_label.text = "NO HULL DATA"
		return

	var maximum_health := float(current_player.get("maximum_health"))
	var current_health := float(current_player.get("current_health"))
	if maximum_health <= 0.0:
		integrity_bar.value = 0.0
		integrity_label.text = "NO HULL DATA"
		return

	var integrity := clampf(current_health / maximum_health, 0.0, 1.0)
	integrity_bar.value = integrity * 100.0
	integrity_label.text = "%d%% HULL" % roundi(integrity * 100.0)
	var integrity_color := GREEN
	if integrity < 0.35:
		integrity_color = RED
	elif integrity < 0.7:
		integrity_color = AMBER
	integrity_bar.add_theme_stylebox_override("fill", _make_meter_style(integrity_color))
	integrity_label.add_theme_color_override("font_color", integrity_color)


# ==================================================
# MARKET SCREEN
# ==================================================

func create_market() -> void:
	configure_panel(1180.0, 660.0)

	if not is_instance_valid(current_player):
		current_player = get_tree().get_first_node_in_group("player") as Node2D

	var root: VBoxContainer = VBoxContainer.new()
	root.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_theme_constant_override("separation", 10)
	root.name = "MarketRoot"
	main_panel.add_child(root)

	var header: HBoxContainer = HBoxContainer.new()
	root.add_child(header)

	var header_left: VBoxContainer = VBoxContainer.new()
	header_left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(header_left)
	header_left.add_child(create_label("SURFACE TRADE DEPOT", 20, WHITE))
	header_left.add_child(create_label("HANGAR H  /  WEAPONS, UPGRADES & FLIGHT SUPPLIES", 9, PURPLE))

	var balance_box: PanelContainer = PanelContainer.new()
	var balance_style := StyleBoxFlat.new()
	balance_style.bg_color = PANEL_LIGHT
	balance_style.border_color = BORDER
	balance_style.border_width_left = 3
	balance_style.border_width_top = 1
	balance_style.border_width_right = 1
	balance_style.border_width_bottom = 1
	balance_style.content_margin_left = 12.0
	balance_style.content_margin_right = 12.0
	balance_style.content_margin_top = 6.0
	balance_style.content_margin_bottom = 6.0
	balance_box.add_theme_stylebox_override("panel", balance_style)
	header.add_child(balance_box)

	var balance_content := VBoxContainer.new()
	balance_content.add_child(create_label("CREDITS", 8, MUTED))
	credits_label = create_label(str(Economy.credits) + " CR", 15, AMBER)
	balance_content.add_child(credits_label)
	balance_box.add_child(balance_content)

	var market_back := create_button("BACK TO PORT", RED, 42.0)
	market_back.name = "BackToPortButton"
	market_back.custom_minimum_size.x = 150.0
	header.add_child(market_back)
	market_back.pressed.connect(create_terminal)

	create_separator(root)

	var main_layout: HBoxContainer = HBoxContainer.new()
	main_layout.size_flags_vertical = Control.SIZE_EXPAND_FILL
	main_layout.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	main_layout.add_theme_constant_override("separation", 12)
	root.add_child(main_layout)

	var category_rail := VBoxContainer.new()
	category_rail.name = "CategoryRail"
	category_rail.custom_minimum_size.x = 205.0
	category_rail.add_theme_constant_override("separation", 8)
	main_layout.add_child(category_rail)
	category_rail.add_child(create_label("PORT CATALOG", 11, PURPLE))
	category_rail.add_child(create_label("Browse by system", 9, MUTED))
	create_separator(category_rail)

	for category: String in CATEGORIES:
		var category_button := create_button(category, PURPLE, 44.0)
		category_button.toggle_mode = true
		category_button.button_pressed = category == current_category
		category_button.add_theme_font_size_override("font_size", 10)
		category_buttons[category] = category_button
		category_rail.add_child(category_button)
		category_button.pressed.connect(_on_category_selected.bind(category))

	var rail_spacer := Control.new()
	rail_spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	category_rail.add_child(rail_spacer)
	create_separator(category_rail)
	category_rail.add_child(create_label("PLANETARY PORT", 8, MUTED))
	category_rail.add_child(create_label("LOCAL STOCK  /  ONLINE", 8, GREEN))

	var catalog_side := VBoxContainer.new()
	catalog_side.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	catalog_side.size_flags_stretch_ratio = 1.35
	catalog_side.add_theme_constant_override("separation", 8)
	main_layout.add_child(catalog_side)
	catalog_side.add_child(create_label("AVAILABLE STOCK", 12, WHITE))

	var catalog_scroll := ScrollContainer.new()
	catalog_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	catalog_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	catalog_side.add_child(catalog_scroll)

	product_container = VBoxContainer.new()
	product_container.name = "ProductContainer"
	product_container.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	product_container.add_theme_constant_override("separation", 10)
	catalog_scroll.add_child(product_container)

	var ship_side := VBoxContainer.new()
	ship_side.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ship_side.size_flags_stretch_ratio = 0.9
	ship_side.custom_minimum_size.x = 245.0
	ship_side.add_theme_constant_override("separation", 8)
	main_layout.add_child(ship_side)
	ship_side.add_child(create_label("YOUR HANGAR", 12, WHITE))

	var preview_panel: PanelContainer = PanelContainer.new()
	preview_panel.custom_minimum_size.y = 185.0
	var preview_style: StyleBoxFlat = StyleBoxFlat.new()
	preview_style.bg_color = PANEL
	preview_style.border_color = BORDER
	preview_style.set_border_width_all(1)
	preview_panel.add_theme_stylebox_override("panel", preview_style)
	ship_side.add_child(preview_panel)

	var preview_layout := VBoxContainer.new()
	preview_layout.add_theme_constant_override("separation", 6)
	preview_panel.add_child(preview_layout)
	var preview_caption := create_label("DOCKED VESSEL", 9, PURPLE)
	preview_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	preview_layout.add_child(preview_caption)
	ship_preview = TextureRect.new()
	ship_preview.custom_minimum_size = Vector2(0.0, 130.0)
	ship_preview.size_flags_vertical = Control.SIZE_EXPAND_FILL
	ship_preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	ship_preview.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	preview_layout.add_child(ship_preview)
	load_ship_preview()

	create_separator(ship_side)
	ship_side.add_child(create_label("INSTALLED SYSTEMS", 10, PURPLE))
	installed_container = VBoxContainer.new()
	installed_container.add_theme_constant_override("separation", 6)
	ship_side.add_child(installed_container)
	refresh_installed_systems()

	create_separator(root)
	var footer: HBoxContainer = HBoxContainer.new()
	root.add_child(footer)
	status_label = create_label("MARKET CONNECTION ESTABLISHED", 9, GREEN)
	status_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	footer.add_child(status_label)
	footer.add_child(create_label("HANGAR H  /  PLANETARY TRADE", 8, MUTED))
	refresh_products()


# ==================================================
# SHIP PREVIEW
# ==================================================

func load_ship_preview() -> void:
	if not is_instance_valid(ship_preview):
		return

	if not is_instance_valid(current_player):
		current_player = get_tree().get_first_node_in_group("player") as Node2D

	if not is_instance_valid(current_player):
		return

	var ship_body: Sprite2D = current_player.get_node_or_null(
		"ShipBody"
	) as Sprite2D

	if ship_body != null:
		ship_preview.texture = ship_body.texture


# ==================================================
# INSTALLED SYSTEMS
# ==================================================

func refresh_installed_systems() -> void:
	if not is_instance_valid(installed_container):
		return

	for child: Node in installed_container.get_children():
		child.queue_free()

	var systems: Array[Dictionary] = [
		{
			"id": "side_engines",
			"name": "TWIN SIDE ENGINES"
		},
		{
			"id": "rocket_launcher",
			"name": "ROCKET LAUNCHER"
		},
		{
			"id": "rocket_lock_on",
			"name": "ROCKET LOCK-ON"
		}
	]

	for system: Dictionary in systems:
		var system_id: String = str(system["id"])
		var installed: bool = false

		if system_id == "rocket_launcher":
			installed = Economy.has_rocket_launcher()
		else:
			installed = Economy.has_upgrade(system_id)

		var row: HBoxContainer = HBoxContainer.new()

		installed_container.add_child(row)

		row.add_child(
			create_label(
				"●",
				10,
				GREEN if installed else MUTED
			)
		)

		var name_label: Label = create_label(
			str(system["name"]),
			9,
			WHITE if installed else MUTED
		)

		name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL

		row.add_child(name_label)

		row.add_child(
			create_label(
				"INSTALLED" if installed else "NOT OWNED",
				8,
				GREEN if installed else MUTED
			)
		)

	# ------------------------------------------
	# ROCKET AMMUNITION DISPLAY
	# ------------------------------------------

	if Economy.has_rocket_launcher():
		installed_container.add_child(
			create_label(
				"ROCKET AMMUNITION: %d / %d" % [
					Economy.rockets,
					Economy.maximum_rockets
				],
				9,
				AMBER
			)
		)

	# ------------------------------------------
	# POWERUPS
	# ------------------------------------------

	for powerup: String in Economy.purchased_powerups:
		installed_container.add_child(
			create_label(
				"●  " + powerup.to_upper(),
				9,
				GREEN
			)
		)


# ==================================================
# CATEGORY SELECTION
# ==================================================

func _on_category_selected(category: String) -> void:
	current_category = category
	for category_name: Variant in category_buttons:
		var button := category_buttons[category_name] as Button
		button.set_pressed_no_signal(str(category_name) == category)
	refresh_products()


# ==================================================
# PRODUCT CATALOG
# ==================================================

func refresh_products() -> void:
	if not is_instance_valid(product_container):
		return

	for child: Node in product_container.get_children():
		product_container.remove_child(child)
		child.queue_free()

	for item: Dictionary in MARKET_ITEMS:
		if str(item["category"]) == current_category:
			create_product_card(item)

	if product_container.get_child_count() == 0:
		product_container.add_child(
			create_label(
				"NO PRODUCTS AVAILABLE",
				11,
				MUTED
			)
		)


# ==================================================
# PRODUCT OWNERSHIP
# ==================================================

func is_item_owned(item: Dictionary) -> bool:
	var item_id: String = str(item["id"])
	var item_type: String = str(item["type"])

	if item_type == "rocket_launcher":
		return Economy.has_rocket_launcher()

	if item_type == "upgrade":
		return Economy.has_upgrade(item_id)

	if item_type == "powerup":
		return Economy.purchased_powerups.has(item_id)

	return false


# ==================================================
# PRODUCT CARD
# ==================================================

func create_product_card(item: Dictionary) -> void:
	var card: PanelContainer = PanelContainer.new()
	card.custom_minimum_size.y = 126.0
	var style := StyleBoxFlat.new()
	style.bg_color = PANEL
	style.border_color = Color("#493F7D")
	style.set_border_width_all(1)
	style.border_width_left = 3
	style.content_margin_left = 12.0
	style.content_margin_right = 12.0
	style.content_margin_top = 10.0
	style.content_margin_bottom = 10.0
	card.add_theme_stylebox_override("panel", style)
	product_container.add_child(card)

	var card_layout := VBoxContainer.new()
	card_layout.add_theme_constant_override("separation", 6)
	card.add_child(card_layout)

	var top := HBoxContainer.new()
	card_layout.add_child(top)

	var item_name := create_label(str(item["name"]), 12, WHITE)
	item_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(item_name)

	var price := create_label("%s CR" % str(item["price"]), 11, AMBER)
	top.add_child(price)

	var description := create_label(str(item["description"]), 10, MUTED)
	description.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	card_layout.add_child(description)

	var purchase_button := create_button("ACQUIRE EQUIPMENT", PURPLE, 34.0)
	card_layout.add_child(purchase_button)
	var item_id: String = str(item["id"])
	purchase_button.pressed.connect(_on_buy_pressed.bind(item_id))

	if is_item_owned(item):
		purchase_button.text = "ALREADY INSTALLED"
		purchase_button.disabled = true
		purchase_button.add_theme_color_override("font_disabled_color", GREEN)
		return

	if item_id == "rocket_pack":
		if not Economy.has_rocket_launcher():
			purchase_button.text = "INSTALL A ROCKET LAUNCHER FIRST"
			purchase_button.disabled = true
		elif Economy.rockets + rockets_per_pack > Economy.maximum_rockets:
			purchase_button.text = "ROCKET STORAGE FULL"
			purchase_button.disabled = true
		else:
			purchase_button.text = "LOAD 5 ROCKETS"
	elif item_id == "rocket_launcher":
		purchase_button.text = "INSTALL LAUNCHER"
	elif item_id == "ammunition":
		if Economy.ammunition >= Economy.maximum_ammunition:
			purchase_button.text = "AMMUNITION STORAGE FULL"
			purchase_button.disabled = true


# ==================================================
# PURCHASE HANDLING
# ==================================================

func _on_buy_pressed(item_id: String) -> void:
	var selected_item: Dictionary = {}

	for item: Dictionary in MARKET_ITEMS:
		if str(item["id"]) == item_id:
			selected_item = item
			break

	if selected_item.is_empty():
		return

	if is_item_owned(selected_item):
		set_status(
			"EQUIPMENT ALREADY OWNED",
			AMBER
		)
		return

	var price: int = int(selected_item["price"])
	var item_type: String = str(selected_item["type"])

	# ==================================================
	# ROCKET LAUNCHER PURCHASE
	# ==================================================

	if item_type == "rocket_launcher":
		if Economy.has_rocket_launcher():
			set_status(
				"ROCKET LAUNCHER ALREADY INSTALLED",
				AMBER
			)
			return

		if Economy.purchase_rocket_launcher():
			set_status(
				"ROCKET LAUNCHER PURCHASED",
				GREEN
			)

			return

		if Economy.credits < price:
			set_status(
				"INSUFFICIENT CREDITS",
				RED
			)
		else:
			set_status(
				"LAUNCHER PURCHASE FAILED",
				RED
			)

		return

	# ==================================================
	# ROCKET AMMUNITION PURCHASE
	# ==================================================

	if item_type == "rocket_pack":
		if not Economy.has_rocket_launcher():
			set_status(
				"PURCHASE A ROCKET LAUNCHER FIRST",
				RED
			)
			return

		if Economy.rockets + rockets_per_pack > Economy.maximum_rockets:
			set_status(
				"ROCKET STORAGE FULL",
				RED
			)
			return

		# The Economy purchase function uses the configured pack price.
		# Keep the two prices synchronized.
		if rocket_pack_price != Economy.ROCKET_PACK_PRICE:
			push_warning(
				"MARKET: Rocket pack price differs from Economy price."
			)

		if Economy.purchase_rocket_pack():
			set_status(
				"5 ROCKETS PURCHASED // AMMUNITION LOADED",
				GREEN
			)
			return

		if Economy.credits < Economy.ROCKET_PACK_PRICE:
			set_status(
				"INSUFFICIENT CREDITS",
				RED
			)
		else:
			set_status(
				"ROCKET PURCHASE FAILED",
				RED
			)

		return

	# ==================================================
	# EXISTING PURCHASES
	# ==================================================

	if item_type == "ammunition":
		if Economy.ammunition >= Economy.maximum_ammunition:
			set_status(
				"AMMUNITION STORAGE FULL",
				RED
			)
			return

	if not Economy.try_spend_credits(price):
		set_status(
			"INSUFFICIENT CREDITS",
			RED
		)
		return

	match item_type:

		"upgrade":
			Economy.unlock_upgrade(item_id)

		"powerup":
			Economy.add_powerup(item_id)

		"ammunition":
			var added: int = Economy.add_ammunition(100)

			if added <= 0:
				Economy.add_credits(price)

				set_status(
					"PURCHASE FAILED",
					RED
				)
				return

		"repair":
			Economy.add_repair_kits(1)

	set_status(
		"TRANSACTION COMPLETE // ITEM ACQUIRED",
		GREEN
	)


# ==================================================
# SHIP REPAIR
# ==================================================

func _on_repair_pressed() -> void:
	if not is_instance_valid(current_player):
		current_player = get_tree().get_first_node_in_group("player") as Node2D

	if not is_instance_valid(current_player):
		set_status(
			"PLAYER SHIP NOT FOUND",
			RED
		)
		return

	if not current_player.has_method("repair_ship"):
		set_status(
			"SHIP REPAIR SYSTEM UNAVAILABLE",
			RED
		)
		return

	var current_health: float = float(
		current_player.get("current_health")
	)

	var maximum_health: float = float(
		current_player.get("maximum_health")
	)

	if current_health >= maximum_health:
		set_status(
			"SHIP ALREADY AT FULL INTEGRITY",
			GREEN
		)
		return

	if not Economy.try_spend_credits(repair_cost):
		set_status(
			"INSUFFICIENT CREDITS",
			RED
		)
		return

	var missing_health: float = maximum_health - current_health

	current_player.call(
		"repair_ship",
		missing_health
	)
	_refresh_integrity_display()

	set_status(
		"SHIP REPAIRED // HULL INTEGRITY RESTORED",
		GREEN
	)


# ==================================================
# LEAVE PLANET
# ==================================================

func _on_leave_pressed() -> void:
	var planetary_system: Node = get_parent()

	if planetary_system.has_method("leave_planet"):
		planetary_system.call("leave_planet")
