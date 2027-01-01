extends Control

const UI_STYLE = preload("res://scripts/ui/ui_style.gd")
const SAFE_LAYOUT = preload("res://scripts/ui/safe_layout.gd")
const REWARD_CATALOG = preload("res://scripts/core/reward_catalog.gd")
const STARS = preload("res://assets/ui/icons/completion_stars.svg")
const TROPHY = preload("res://assets/ui/trophy.svg")
const CHECKMARK = preload("res://assets/ui/icons/checkmark.svg")

@onready var back_button: Button = $MainMargin/MainLayout/BackButton
@onready var title_label: Label = $MainMargin/MainLayout/Title
@onready var scroll: ScrollContainer = $MainMargin/MainLayout/RewardsScroll
@onready var summary: HBoxContainer = $MainMargin/MainLayout/RewardsScroll/Content/Summary
@onready var world_list: GridContainer = $MainMargin/MainLayout/RewardsScroll/Content/WorldList
@onready var achievement_list: GridContainer = $MainMargin/MainLayout/RewardsScroll/Content/AchievementList
@onready var trophies_title: Label = $MainMargin/MainLayout/RewardsScroll/Content/TrophiesTitle
@onready var achievements_title: Label = $MainMargin/MainLayout/RewardsScroll/Content/AchievementsTitle
@onready var status_label: Label = $MainMargin/MainLayout/Status

var summary_values: Dictionary = {}
var world_cards: Dictionary = {}
var achievement_cards: Dictionary = {}
const DAILY = preload("res://scripts/core/daily_challenge.gd")
const MODES = preload("res://resources/gameplay_modes.tres")
var mode_list: VBoxContainer
var _single_star: AtlasTexture


func _ready() -> void:
	SAFE_LAYOUT.bind(self, $MainMargin)
	$Background.color = UI_STYLE.BACKGROUND
	UI_STYLE.apply_secondary_button(back_button)
	back_button.pressed.connect(_on_back_pressed)
	for label in [title_label, trophies_title, achievements_title]:
		label.add_theme_color_override("font_color", UI_STYLE.TEXT_PRIMARY)
	status_label.add_theme_color_override("font_color", UI_STYLE.TEXT_SECONDARY)
	_single_star = AtlasTexture.new()
	_single_star.atlas = STARS
	_single_star.region = Rect2(0, 0, 80, 80)
	# Layout is driven by available width, not by the device's name.
	scroll.resized.connect(_fit_columns)
	mode_list = VBoxContainer.new()
	mode_list.name = "ModeAchievements"
	achievement_list.get_parent().add_child(mode_list)
	ProgressManager.progress_changed.connect(refresh)
	refresh()
	_fit_columns()
	UI_STYLE.apply_theme(self)


func _fit_columns() -> void:
	var columns := 2 if scroll.size.x >= 1400.0 else 1
	world_list.columns = columns
	achievement_list.columns = columns


func refresh() -> void:
	scroll.visible = REWARD_CATALOG.enabled()
	status_label.visible = not scroll.visible
	status_label.text = "" if scroll.visible else "Rewards are turned off."
	if not scroll.visible:
		return

	var previous_scroll := scroll.scroll_vertical
	_clear_children(summary)
	_clear_children(world_list)
	_clear_children(achievement_list)
	summary_values.clear()
	world_cards.clear()
	achievement_cards.clear()

	var achievements: Array[Dictionary] = ProgressManager.get_achievement_rows()
	_add_summary("stars", "Stars", str(ProgressManager.star_count()), _single_star)
	_add_summary("trophies", "Trophies", str(ProgressManager.trophy_count()), TROPHY)
	_add_summary("badges", "Badges", "%d/%d" % [ProgressManager.achievement_count(), achievements.size()], CHECKMARK)

	var worlds: Array[Dictionary] = ProgressManager.get_world_reward_rows()
	if worlds.is_empty():
		var empty := _label("New worlds are coming soon!", 32, UI_STYLE.TEXT_SECONDARY)
		world_list.add_child(empty)
	for row in worlds:
		var earned: bool = row["earned"]
		var archived: bool = row["archived"]
		var goal: int = row["goal"]
		var progress: int = row["progress"]
		var description := "Trophy collected!" if earned else "Complete this world to earn a trophy."
		var state := "Collected" if archived else "%d/%d levels" % [progress, goal]
		var card := _make_card(str(row["title"]), description, state, progress, goal, earned, TROPHY, Color("#F4DFAA"))
		world_list.add_child(card["panel"])
		world_cards[str(row["id"])] = card

	if achievements.is_empty():
		achievement_list.add_child(_label("More adventures are coming soon!", 32, UI_STYLE.TEXT_SECONDARY))
	for row in achievements:
		var earned: bool = row["earned"]
		var goal: int = row["goal"]
		var progress: int = row["progress"]
		var state := "Earned!" if earned else "%d/%d %s" % [progress, goal, str(row["metric"])]
		var icon: Texture2D = _single_star if row["metric"] == "levels" else TROPHY
		var card := _make_card(str(row["title"]), str(row["description"]), state, progress, goal, earned, icon, Color(str(row["accent"])))
		achievement_list.add_child(card["panel"])
		achievement_cards[str(row["id"])] = card

	_clear_children(mode_list)
	mode_list.add_child(_label("Game modes", 40, UI_STYLE.TEXT_PRIMARY))
	for id in MODES.IDS:
		var rules: Dictionary = MODES.rules(id)
		var data: Dictionary = ProgressManager.mode_results.get(id, {})
		var progress: int = data.get("levels", {}).size()
		var goal: int = rules["achievement_goal"]
		var earned: bool = data.get("badge_earned", false)
		if not rules["enabled"] and not earned:
			continue
		if goal <= 0 and progress == 0:
			continue
		var description := "%d distinct levels completed" % progress
		var state := "Master badge earned!" if earned else ("%d/%d for Master badge" % [mini(progress, goal), goal] if goal > 0 else "Played")
		var card := _make_card(str(rules["label"]), description, state, progress, maxi(1, goal), earned, CHECKMARK, Color("#F4DFAA"))
		mode_list.add_child(card["panel"])
	# Separate daily achievements from campaign totals.
	if (DAILY.CONFIG.enabled and DAILY.CONFIG.rewards_enabled) or not ProgressManager.daily_data["badges"].is_empty():
		mode_list.add_child(_label("Daily Challenges", 40, UI_STYLE.TEXT_PRIMARY))
		for daily_badge in DAILY.badge_rows(ProgressManager.daily_data, DAILY.today()):
			var earned: bool = daily_badge["earned"]
			if not DAILY.CONFIG.rewards_enabled and not earned:
				continue
			var goal: int = daily_badge["goal"]
			var progress: int = daily_badge["progress"]
			var description := "Complete %d daily challenges." % goal if daily_badge["metric"] == "days" else "Complete challenges on %d consecutive days." % goal
			var card := _make_card(daily_badge["title"], description, "Earned!" if earned else "%d/%d" % [progress, goal], progress, goal, earned, CHECKMARK, Color("#F4DFAA"))
			mode_list.add_child(card["panel"])
	# Preserve the user's position when live data is refreshed.
	scroll.set_deferred("scroll_vertical", previous_scroll)
	UI_STYLE.apply_theme(self)
	_fit_columns()


func _clear_children(parent: Node) -> void:
	for child in parent.get_children():
		parent.remove_child(child)
		child.queue_free()


func _panel_style(bg: Color, border: Color, radius: int, padding: float) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = bg
	style.border_color = border
	style.set_border_width_all(2)
	style.set_corner_radius_all(radius)
	style.content_margin_left = padding
	style.content_margin_right = padding
	style.content_margin_top = padding
	style.content_margin_bottom = padding
	return style


func _label(value: String, size_px: int, color: Color) -> Label:
	var label := Label.new()
	label.text = value
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("font_size", size_px)
	label.add_theme_color_override("font_color", color)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return label


func _icon(texture: Texture2D, minimum: Vector2) -> TextureRect:
	var icon := TextureRect.new()
	icon.texture = texture
	icon.custom_minimum_size = minimum
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return icon


func _add_summary(key: String, heading: String, value: String, texture: Texture2D) -> void:
	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.add_theme_stylebox_override("panel", _panel_style(Color("#FFFCF4"), Color("#D8D0C2"), 24, 16))
	summary.add_child(panel)
	var stack := VBoxContainer.new()
	stack.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stack.add_theme_constant_override("separation", 4)
	panel.add_child(stack)
	var icon := _icon(texture, Vector2(80, 80))
	icon.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	stack.add_child(icon)
	var number := _label(value, 50, UI_STYLE.TEXT_PRIMARY)
	number.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	stack.add_child(number)
	var caption := _label(heading, 31, UI_STYLE.TEXT_SECONDARY)
	caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	stack.add_child(caption)
	summary_values[key] = number


func _make_card(title: String, description: String, state: String, progress: int, goal: int, earned: bool, texture: Texture2D, accent: Color) -> Dictionary:
	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.custom_minimum_size.y = 204
	panel.add_theme_stylebox_override("panel", _panel_style(Color("#FFFCF4"), Color("#C5D4B9") if earned else Color("#D8D0C2"), 26, 22))
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 22)
	panel.add_child(row)
	var medal := PanelContainer.new()
	medal.custom_minimum_size = Vector2(130, 130)
	medal.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	medal.mouse_filter = Control.MOUSE_FILTER_IGNORE
	medal.add_theme_stylebox_override("panel", _panel_style(accent if earned else Color("#E9E4D9"), Color("#D8D0C2"), 65, 16))
	row.add_child(medal)
	var icon := _icon(texture, Vector2(88, 88))
	if not earned:
		icon.modulate = Color(0.72, 0.72, 0.72, 0.75)
	medal.add_child(icon)
	var details := VBoxContainer.new()
	details.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	details.alignment = BoxContainer.ALIGNMENT_CENTER
	details.mouse_filter = Control.MOUSE_FILTER_IGNORE
	details.add_theme_constant_override("separation", 6)
	row.add_child(details)
	var heading := _label(title, 39, UI_STYLE.TEXT_PRIMARY)
	details.add_child(heading)
	var explanation := _label(description, 29, UI_STYLE.TEXT_SECONDARY)
	details.add_child(explanation)
	var state_label := _label(state, 29, Color("#57764A") if earned else UI_STYLE.TEXT_SECONDARY)
	details.add_child(state_label)
	var bar := ProgressBar.new()
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.custom_minimum_size.y = 14
	bar.show_percentage = false
	bar.min_value = 0
	bar.max_value = maxi(goal, 1)
	bar.value = clampi(progress, 0, maxi(goal, 1))
	bar.visible = goal > 0
	var track := StyleBoxFlat.new()
	track.bg_color = Color("#E4DED2")
	track.set_corner_radius_all(7)
	var fill := StyleBoxFlat.new()
	fill.bg_color = UI_STYLE.PRIMARY
	fill.set_corner_radius_all(7)
	bar.add_theme_stylebox_override("background", track)
	bar.add_theme_stylebox_override("fill", fill)
	details.add_child(bar)
	panel.accessibility_name = "%s. %s. %s" % [title, description, state]
	return {"panel": panel, "earned": earned, "progress": progress, "goal": goal, "title_label": heading, "state_label": state_label, "bar": bar}


func _on_back_pressed() -> void:
	if NavigationManager.is_navigating() or back_button.disabled:
		return
	back_button.disabled = true
	var accepted := NavigationManager.go_back() if NavigationManager.can_go_back() else NavigationManager.navigate_to_root(NavigationManager.SCREEN_HOME)
	if not accepted:
		back_button.disabled = false
		status_label.text = "Couldn't go back. Try again!"
		status_label.show()
