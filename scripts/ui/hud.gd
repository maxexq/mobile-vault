class_name HUD
extends Control
## Main terminal overlay. Portrait (primary): resource strip + status row + route bar on top,
## combat chip under it, travel strip + 6 tool buttons at the bottom. Landscape: one top strip and a
## tool column on the right. Exposes world_rect() so the camera frames the truck in the free space.

signal build_placement_requested(room_type: String)
signal build_placement_cancelled
## MV-711: the v3 interior asked for the classic room close-up of a slot
signal closeup_requested(slot: int)
signal layout_changed

## MV-247: raw food chips, shown after food while the raw_food switch is on
const RAW_RES := [["crops", "seed", Color("a6d16a")], ["meat", "meat", Color("e08a7a")]]
const RES := [["power", "power", Color("ffdc8e")], ["water", "water", Color("8cfff6")], ["food", "food", Color("f0644a")], ["fuel", "fuel", Color("ff9a1a")], ["scrap", "scrap", Color("cad8d0")]]
## MV-768 UI v5 (switch ui_v5, portrait): the dock under the screen: big v2 icons + Thai captions, Log moves to
## a button on the view bar. [caption, icon, panel key]
const DOCK := [["สร้าง", "hammer", "build"], ["ลูกเรือ", "people", "dwellers"], ["ทีมยิง", "sword", "squad"],
	["รถ", "engine", "garage"], ["ของ", "chest", "inventory"], ["แผนที่", "map", "map"]]
const DOCK_H := 52.0
## a sheet leaves this much of the screen under the top bar in sight (the road view)
const SHEET_GAP := 64.0
const SHEET_KEYS := ["build", "dwellers", "squad", "garage", "inventory", "map", "log", "engine", "solar", "skills"]
const TOOLS := [["Build", "hammer", "build", "yellow"], ["Squad", "sword", "squad", "red"], ["Map", "map", "map", "green"],
	["Crew", "people", "dwellers", "green"], ["Loot", "chest", "inventory", "green"], ["Mods", "wrench", "garage", "blue"], ["Log", "book", "log", "blue"]]

var res_labels := {}
var res_bars := {}
var lvl_lbl: Label
var status_lbl: Label
var pop_lbl: Label
var happy_lbl: Label
var happy_icon: TextureRect
var weather_icon: TextureRect
var weather_lbl: Label
var tod_icon: TextureRect
var speed_lbl: Label
var dist_lbl: Label
var hull_bar: ProgressBar
var hull_regen_lbl: Label     # MV-541: "+X/m" free repair next to the hull bar
var go_btn: Button
var biome_lbl: Label
var toast_box: VBoxContainer
var hull_alert: HullAlert     # MV-250: red frame + strip before the hull breaks
var _hull_col := Color.TRANSPARENT
var _regen_ms := -100000     # MV-562: when the repair rate label was last worked out
var _regen_hurt := false
const REGEN_MS := 250
var banner: PanelContainer
var banner_lbl: Label
var biome_bar: BiomeBar

var panels := {}
var _top: VBoxContainer
var _res_row: HBoxContainer
var _info_row: HBoxContainer
var _route_row: HBoxContainer
var _bottom: VBoxContainer
var _travel: PanelContainer
var _tools: BoxContainer
var _tool_buttons := {}
var _dock: HBoxContainer          # MV-768 ui_v5 dock (portrait)
var _dock_buttons := {}
var _dock_style_off: StyleBoxFlat
var _dock_style_on: StyleBoxFlat
var _log_btn: Button              # MV-768: Log on the view bar while the dock is up
var pager: RoomPager              # MV-768: v3 room pages under the road view
var _v5 := false                  # the v5 layout is in use (switch on + portrait)
var _hud_shown := false
var _vault_chip: PanelContainer
var _pop_chip: PanelContainer
var _weather_chip: PanelContainer
var _status_chip: PanelContainer
var _combat_box: PanelContainer
var _portrait := true
var _closeup_on := false
var _wave_lbl: Label
var _wave_sub: Label
var _threat_bar: ProgressBar
var _push_btn: Button
var _boss_btn: Button
var _log_badge: Label
var _haz_box: HBoxContainer
var _haz_key := ""
var _exp_box: PanelContainer
var _exp_lbl: Label
var _exp_btn: Button
var _scav_btn: Button
var _door_box: PanelContainer
var _door_lbl: Label
var room_closeup: RoomCloseup
var event_popup: EventPopup
var encounter_popup: EncounterPopup
var title_screen: TitleScreen
var run_panel: RunPanel
var boss_bar: BossBar
var boss_intro: BossIntro
var _boss_was := false
var _view_box: HBoxContainer
var _xray_btn: Button
var _zoom_btn: Button
var _fit_btn: Button             # MV-723 free camera: back to the AUTO framing
var _fit_lit := false
var _god_btn: Button
var _interior_btn: Button
var tutorial_overlay: TutorialOverlay
var tip_card: TipCard
var settings_panel: SettingsPanel
var confirmation: ConfirmPanel
var legal_panel: LegalPanel
var _legal_start := -1
var offline_summary: OfflineSummary
var _settings_btn: Button
signal zoom_pressed
signal fit_pressed
signal xray_toggled(on: bool)


## MV-723: the FIT button shows with switch free_cam and lights up while the view is zoomed / panned by hand
func sync_fit_btn(moved: bool) -> void:
	var on := Features.on("free_cam")
	if _fit_btn.visible != on:
		_fit_btn.visible = on
	if moved != _fit_lit:
		_fit_lit = moved
		UIKit.style_button(_fit_btn, "yellow" if moved else "gray")


func _ready() -> void:
	theme = UIKit.theme()
	get_tree().node_added.connect(_on_node_added)
	UIKit.touch_pass_all.call_deferred(get_tree().root)
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build_top()
	_build_bottom()
	_build_dock()
	_build_combat_chip()
	boss_bar = BossBar.new()
	add_child(boss_bar)
	boss_intro = BossIntro.new()
	add_child(boss_intro)
	_view_box = UIKit.hbox(2)
	_log_btn = UIKit.button("", "gray", "book")
	_log_btn.name = "LogButtonV5"
	_log_btn.custom_minimum_size = Vector2(26, 22)
	_log_btn.tooltip_text = Loc.t("บันทึกกิจกรรม")
	_log_btn.pressed.connect(func(): open_panel("log"))
	_log_btn.visible = false
	_view_box.add_child(_log_btn)
	_xray_btn = UIKit.button("", "gray", "eye")
	_xray_btn.custom_minimum_size = Vector2(26, 22)
	_xray_btn.tooltip_text = Loc.t("สลับมุมมอง ผ่าซีก (X-RAY) / เปลือกนอก")
	_xray_btn.toggle_mode = true
	_xray_btn.button_pressed = true
	_xray_btn.toggled.connect(func(on: bool):
		UIKit.style_button(_xray_btn, "gray" if on else "yellow")
		xray_toggled.emit(on)
		show_toast(Loc.t("มุมมอง: ผ่าซีก X-RAY") if on else Loc.t("มุมมอง: เปลือกนอก (แตะตัวรถเพื่อส่องข้างใน)"), "info"))
	_view_box.add_child(_xray_btn)
	_zoom_btn = UIKit.button("", "gray", "zoom")
	_zoom_btn.custom_minimum_size = Vector2(26, 22)
	_zoom_btn.tooltip_text = Loc.t("ซูม: อัตโนมัติ / กว้าง / ปกติ")
	_zoom_btn.pressed.connect(func(): zoom_pressed.emit())
	_view_box.add_child(_zoom_btn)
	_fit_btn = UIKit.button("FIT", "gray")
	_fit_btn.name = "CamFitButton"
	_fit_btn.custom_minimum_size = Vector2(30, 22)
	_fit_btn.add_theme_font_override("font", UIKit.font_pixel)
	_fit_btn.add_theme_font_size_override("font_size", UIKit.FP)
	_fit_btn.tooltip_text = Loc.t("ปรับมุมกล้องอัตโนมัติ: จัดรถให้พอดีจอ (ซูม 2 นิ้ว / ล้อเมาส์ ลากเลื่อนได้อิสระ)")
	_fit_btn.pressed.connect(func(): fit_pressed.emit())
	_view_box.add_child(_fit_btn)
	sync_fit_btn(false)
	Features.changed.connect(func(): sync_fit_btn(_fit_lit))     # the switch shows / hides it at once
	_interior_btn = UIKit.button("v3", "gray")
	_interior_btn.name = "InteriorV3Button"
	_interior_btn.custom_minimum_size = Vector2(30, 22)
	_interior_btn.add_theme_font_override("font", UIKit.font_pixel)
	_interior_btn.add_theme_font_size_override("font_size", UIKit.FP)
	_interior_btn.tooltip_text = Loc.t("ภายในรถ: ห้องและลูกเรือชุดใหม่ v3")
	_interior_btn.pressed.connect(func(): open_interior())
	_view_box.add_child(_interior_btn)
	Features.changed.connect(_sync_interior_btn)
	_settings_btn = UIKit.button("", "gray", "gear")
	_settings_btn.custom_minimum_size = Vector2(26, 22)
	_settings_btn.tooltip_text = Loc.t("ตั้งค่า / ข้อมูลเวอร์ชัน")
	_settings_btn.pressed.connect(func(): open_settings())
	_view_box.add_child(_settings_btn)
	# tester console: only exists once Dev is unlocked (debug build, ?god=1, or 7 taps on the VAULT chip)
	_god_btn = UIKit.button("GOD", "gray")
	_god_btn.custom_minimum_size = Vector2(34, 22)
	_god_btn.add_theme_font_override("font", UIKit.font_pixel)
	_god_btn.add_theme_font_size_override("font_size", UIKit.FP)
	_god_btn.pressed.connect(func(): open_panel("god"))
	_view_box.add_child(_god_btn)
	Dev.changed.connect(_sync_god_btn)
	_sync_god_btn()
	add_child(_view_box)
	toast_box = UIKit.vbox(2)
	toast_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(toast_box)
	hull_alert = HullAlert.new()
	add_child(hull_alert)
	_build_banner()
	resized.connect(_apply_layout)

	room_closeup = RoomCloseup.new()
	add_child(room_closeup)
	for k in ["build", "map", "dwellers", "squad", "solar", "inventory", "log", "garage", "skills", "expedition", "nextgen", "god", "door", "engine", "interior"]:
		var p: ModalPanel
		match k:
			"build": p = BuildPanel.new()
			"map": p = MapPanel.new()
			"dwellers": p = DwellersPanel.new()
			"inventory": p = LootPanel.new()
			"squad": p = SquadPanel.new()
			"solar": p = SolarPanel.new()
			"log": p = LogPanel.new()
			"garage": p = GaragePanel.new()
			"skills": p = SkillPanel.new()
			"expedition": p = ExpeditionPanel.new()
			"nextgen": p = NextGenPanel.new()
			"god": p = GodPanel.new()
			"door": p = InspectionPanel.new()
			"engine": p = EnginePanel.new()
			"interior": p = InteriorV3Panel.new()
		add_child(p)
		panels[k] = p
	(panels.interior as InteriorV3Panel).room_requested.connect(func(s): closeup_requested.emit(s))
	for k in SHEET_KEYS:
		if panels.has(k):
			(panels[k] as ModalPanel).sheet = true
			(panels[k] as ModalPanel).closed.connect(_sync_dock)
	pager = RoomPager.new()
	pager.visible = false
	add_child(pager)
	move_child(pager, _bottom.get_index())
	pager.room_requested.connect(func(s): closeup_requested.emit(s))
	Features.changed.connect(_on_features_changed)
	_sync_interior_btn()
	(panels.build as BuildPanel).placement_requested.connect(func(t): build_placement_requested.emit(t))
	event_popup = EventPopup.new()
	add_child(event_popup)
	encounter_popup = EncounterPopup.new()
	add_child(encounter_popup)
	title_screen = TitleScreen.new()
	add_child(title_screen)
	# settings opens from the title menu too, so it sits above the title screen
	settings_panel = SettingsPanel.new()
	add_child(settings_panel)
	panels["settings"] = settings_panel
	title_screen.settings_requested.connect(open_settings)
	# MV-787: run mode (Last Ambulance) screen over the title / game
	run_panel = RunPanel.new()
	add_child(run_panel)
	title_screen.run_requested.connect(open_run)
	settings_panel.run_requested.connect(open_run)

	Game.resources_changed.connect(_refresh_res)
	Game.travel_changed.connect(_refresh_travel)
	Game.vault_level_changed.connect(func(_l): _refresh_res())
	Game.weather_changed.connect(func(_w): _refresh_weather())
	Game.biome_changed.connect(func(_i, _x): _refresh_travel())
	Game.toast.connect(show_toast)
	Game.event_triggered.connect(func(id): event_popup.show_event(id))
	Game.game_started.connect(func(): _set_hud_visible(true))
	Lore.unlocked.connect(func(_id): _refresh_log_badge())
	Expedition.site_reached.connect(func(id):
		if not any_modal_open():
			open_expedition(id))
	Expedition.expedition_finished.connect(func(_r):
		if encounter_popup.is_open:
			encounter_popup.close()
		if not any_modal_open():
			panels.expedition.open())
	Encounter.encounter_ready.connect(func(_id):
		if not any_modal_open():
			encounter_popup.show_encounter())
	Meta.wrecked.connect(func(): open_nextgen(true))
	Meta.generation_started.connect(func(_g):
		_refresh_res()
		_refresh_travel())
	_set_hud_visible(false)
	_apply_layout.call_deferred()
	# first-run guide sits above every window but lets taps through to them
	tutorial_overlay = TutorialOverlay.new()
	tutorial_overlay.hud = self
	add_child(tutorial_overlay)
	# contextual tips (MV-150): Sgt. Mark explains a system the first time its window opens
	tip_card = TipCard.new()
	tip_card.hud = self
	add_child(tip_card)
	confirmation = ConfirmPanel.new()
	add_child(confirmation)
	add_to_group("legal_notice_hud")
	legal_panel = LegalPanel.new()
	add_child(legal_panel)
	panels["legal"] = legal_panel
	title_screen.legal_requested.connect(_request_legal)
	legal_panel.closed.connect(func(): _legal_start = -1)
	legal_panel.approved.connect(func():
		var pending := _legal_start
		_legal_start = -1
		if pending >= 0:
			title_screen._go(pending == 1))
	_prompt_legal.call_deferred()
	offline_summary = OfflineSummary.new()
	add_child(offline_summary)
	panels["offline"] = offline_summary
	Game.offline_summary_ready.connect(_show_offline_summary)


func _prompt_legal() -> void:
	if LegalPolicy.needs_acceptance() and title_screen.visible:
		open_legal()

func _request_legal(new_game: bool) -> void:
	_legal_start = 1 if new_game else 0
	legal_panel.open_notice()

func open_legal(preview: bool = false) -> void:
	_legal_start = -1
	if room_closeup.is_open:
		room_closeup.close()
	for key in panels:
		if panels[key].is_open and key != "legal":
			panels[key].close()
	legal_panel.open_notice(preview)


func _show_offline_summary(report: Dictionary) -> void:
	if not Features.on("offline_summary") or not Game.started:
		return
	offline_summary.report = report.duplicate(true)
	open_panel("offline")


func _set_hud_visible(v: bool) -> void:
	_hud_shown = v
	for c in [_top, _bottom, _combat_box, _tools, _view_box]:
		c.visible = v
	_sync_v5()
	if v:
		_refresh_res()
		_refresh_travel()
		_refresh_weather()
		_refresh_log_badge()
	layout_changed.emit()


# ------------------------------------------------------------------ building blocks
func _chip_box(line: Color = UIKit.C_LINE_DARK) -> PanelContainer:
	var p := PanelContainer.new()
	var sb := UIKit.card_style(Color(0.08, 0.075, 0.07, 0.92), line, 2)
	sb.content_margin_top = 1
	sb.content_margin_bottom = 1
	p.add_theme_stylebox_override("panel", sb)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return p


func _res_chip(key: String, icon: String, col: Color) -> PanelContainer:
	var p := _chip_box()
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var v := UIKit.vbox(1)
	p.add_child(v)
	var h := UIKit.hbox(2)
	h.add_child(UIKit.icon_rect(icon, 16))
	var l := UIKit.label("0", UIKit.FP, col, true)
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(l)
	v.add_child(h)
	var bar := UIKit.progress(col, 3)
	v.add_child(bar)
	res_labels[key] = l
	res_bars[key] = bar
	return p


func _build_top() -> void:
	_top = UIKit.vbox(2)
	_top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_top)
	_res_row = UIKit.hbox(2)
	_res_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_top.add_child(_res_row)
	for r in RES:
		_res_row.add_child(_res_chip(r[0], r[1], r[2]))
		if r[0] == "food" and Data.raw_food():
			for rr in RAW_RES:
				_res_row.add_child(_res_chip(rr[0], rr[1], rr[2]))
	_info_row = UIKit.hbox(2)
	_info_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_top.add_child(_info_row)
	# vault level
	var vb := _chip_box(UIKit.C_LINE_DIM)
	lvl_lbl = UIKit.label("VAULT 1", UIKit.FP, UIKit.C_GOLD, true)
	vb.add_child(lvl_lbl)
	_vault_chip = vb
	vb.mouse_filter = Control.MOUSE_FILTER_STOP
	vb.gui_input.connect(func(e: InputEvent):
		if (e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT) or (e is InputEventScreenTouch and e.pressed):
			Dev.secret_tap())
	_info_row.add_child(vb)
	# population / happiness
	var pc := _chip_box()
	var ph := UIKit.hbox(2)
	ph.add_child(UIKit.icon_rect("people", 16))
	pop_lbl = UIKit.label("0/0", UIKit.FP, UIKit.C_TEXT, true)
	pop_lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	ph.add_child(pop_lbl)
	happy_icon = UIKit.icon_rect("happy", 16)
	ph.add_child(happy_icon)
	happy_lbl = UIKit.label("0%", UIKit.FP, UIKit.C_GOLD, true)
	happy_lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	ph.add_child(happy_lbl)
	pc.add_child(ph)
	_pop_chip = pc
	_info_row.add_child(pc)
	# weather (tap -> solar system)
	var wb := _chip_box()
	wb.mouse_filter = Control.MOUSE_FILTER_STOP
	wb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var wh := UIKit.hbox(2)
	tod_icon = UIKit.icon_rect("sun", 16)
	wh.add_child(tod_icon)
	weather_icon = UIKit.icon_rect("rain", 16)
	wh.add_child(weather_icon)
	weather_lbl = UIKit.label("", UIKit.FS_SMALL, UIKit.C_TEXT)
	weather_lbl.clip_text = true
	weather_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	wh.add_child(weather_lbl)
	wb.add_child(wh)
	_weather_chip = wb
	wb.gui_input.connect(func(e: InputEvent):
		if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
			open_panel("solar"))
	_info_row.add_child(wb)
	# status
	var sb := _chip_box()
	_status_chip = sb
	status_lbl = UIKit.label("DRIVING", UIKit.FP, UIKit.C_ORANGE, true)
	sb.add_child(status_lbl)
	# MV-542: phones have no tooltips: a tap on STOPPED says why
	sb.mouse_filter = Control.MOUSE_FILTER_STOP
	sb.gui_input.connect(func(e: InputEvent):
		if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT and Features.on("drive_help"):
			var br := Game.blocked_reason()
			if br != "" and Game.s.traveling:
				Game.toast.emit(Loc.t("รถหยุดอยู่: ") + Loc.t(br), "info"))
	_info_row.add_child(sb)
	# route
	_route_row = UIKit.hbox(4)
	_route_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_top.add_child(_route_row)
	biome_lbl = UIKit.label("", UIKit.FS_SMALL, UIKit.C_GOLD)
	_route_row.add_child(biome_lbl)
	biome_bar = BiomeBar.new()
	biome_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	biome_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_route_row.add_child(biome_bar)
	_haz_box = UIKit.hbox(0)
	_haz_box.mouse_filter = Control.MOUSE_FILTER_STOP
	_haz_box.gui_input.connect(func(e: InputEvent):
		if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
			open_panel("map"))
	_route_row.add_child(_haz_box)


func _build_bottom() -> void:
	_bottom = UIKit.vbox(2)
	_bottom.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_bottom)
	_travel = _chip_box(UIKit.C_LINE_DIM)
	_travel.mouse_filter = Control.MOUSE_FILTER_STOP
	var th := UIKit.hbox(4)
	_travel.add_child(th)
	go_btn = UIKit.button("", "green", "pause")
	go_btn.custom_minimum_size = Vector2(26, 22)
	go_btn.pressed.connect(_on_go)
	th.add_child(go_btn)
	_scav_btn = UIKit.button("", "yellow", "explore")
	_scav_btn.custom_minimum_size = Vector2(26, 22)
	_scav_btn.tooltip_text = Loc.t("ส่งทีมสำรวจรอบๆ")
	_scav_btn.pressed.connect(func(): open_expedition("scav"))
	th.add_child(_scav_btn)
	var tv := UIKit.vbox(1)
	tv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	th.add_child(tv)
	var r1 := UIKit.hbox(6)
	speed_lbl = UIKit.label("0 KM/H", UIKit.FP, UIKit.C_TEXT, true)
	r1.add_child(speed_lbl)
	dist_lbl = UIKit.label("0.0 KM", UIKit.FP, UIKit.C_DIM, true)
	r1.add_child(dist_lbl)
	tv.add_child(r1)
	var hh := UIKit.hbox(3)
	hh.add_child(UIKit.label("HULL", UIKit.FP, UIKit.C_DIM, true))
	hull_bar = UIKit.progress(UIKit.C_GREEN, 4)
	hull_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hull_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hh.add_child(hull_bar)
	hull_regen_lbl = UIKit.label("", UIKit.FP, UIKit.C_GREEN, true)
	hull_regen_lbl.name = "HullRegen"
	hull_regen_lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hull_regen_lbl.visible = false
	hh.add_child(hull_regen_lbl)
	tv.add_child(hh)
	_exp_box = _chip_box(UIKit.C_GOLD)
	_exp_box.mouse_filter = Control.MOUSE_FILTER_STOP
	var eh := UIKit.hbox(4)
	_exp_box.add_child(eh)
	eh.add_child(UIKit.icon_rect("explore", 16))
	_exp_lbl = UIKit.label("", UIKit.FS_SMALL, UIKit.C_GOLD)
	_exp_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_exp_lbl.clip_text = true
	eh.add_child(_exp_lbl)
	_exp_btn = UIKit.button(Loc.t("เปิด", "open"), "yellow")
	_exp_btn.custom_minimum_size = Vector2(40, 20)
	_exp_btn.pressed.connect(func():
		if Encounter.pending():
			open_encounter()
		elif Expedition.active():
			panels.expedition.open()
		elif Expedition.at_site() != "":
			open_expedition(Expedition.at_site()))
	eh.add_child(_exp_btn)
	_exp_box.visible = false
	# v4.4 a stranger knocking: blinking red strip above the travel bar until someone answers the door
	_door_box = _chip_box(UIKit.C_RED)
	_door_box.mouse_filter = Control.MOUSE_FILTER_STOP
	var dh := UIKit.hbox(4)
	_door_box.add_child(dh)
	dh.add_child(UIKit.icon_rect("people", 16))
	_door_lbl = UIKit.label("", UIKit.FS_SMALL, UIKit.C_RED)
	_door_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_door_lbl.clip_text = true
	dh.add_child(_door_lbl)
	var door_btn := UIKit.button(Loc.t("ตรวจ"), "red", "eye")
	door_btn.custom_minimum_size = Vector2(48, 20)
	door_btn.pressed.connect(open_door)
	dh.add_child(door_btn)
	_door_box.visible = false
	_bottom.add_child(_door_box)
	_bottom.add_child(_exp_box)
	_bottom.add_child(_travel)
	_tools = BoxContainer.new()
	_tools.add_theme_constant_override("separation", 2)
	add_child(_tools)
	for t in TOOLS:
		var b := UIKit.tool_button(t[0], t[1], t[3])
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var key: String = t[2]
		b.pressed.connect(func(): open_panel(key))
		_tools.add_child(b)
		_tool_buttons[key] = b
	_log_badge = UIKit.label("NEW", UIKit.FP, UIKit.C_GOLD, true)
	_log_badge.add_theme_constant_override("outline_size", 2)
	_log_badge.add_theme_color_override("font_outline_color", Color.BLACK)
	_log_badge.position = Vector2(2, -2)
	_log_badge.visible = false
	(_tool_buttons.log as Button).add_child(_log_badge)


## MV-768 UI v5: the dock (portrait, switch ui_v5): one flat steel socket per window, the open one lit amber
func _build_dock() -> void:
	_dock = UIKit.hbox(0)
	_dock.name = "DockV5"
	_dock.visible = false
	add_child(_dock)
	_dock_style_off = UIKit.card_style(Color(0.05, 0.047, 0.043, 0.98), UIKit.C_LINE_DARK, 0)
	_dock_style_on = UIKit.card_style(Color(0.16, 0.12, 0.07, 0.98), UIKit.C_GOLD, 0)
	_dock_style_on.border_width_left = 0
	_dock_style_on.border_width_right = 0
	_dock_style_on.border_width_bottom = 0
	_dock_style_on.border_width_top = 2
	for t in DOCK:
		var key: String = t[2]
		var b := Button.new()
		b.name = "Dock_" + key
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(40, DOCK_H)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var v := VBoxContainer.new()
		v.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		v.alignment = BoxContainer.ALIGNMENT_CENTER
		v.add_theme_constant_override("separation", 1)
		v.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var ic := UIKit.icon_rect(t[1], 32)
		ic.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		ic.mouse_filter = Control.MOUSE_FILTER_IGNORE
		v.add_child(ic)
		var l := UIKit.label(Loc.t(t[0]), UIKit.FS_SMALL, UIKit.C_DIM)
		l.name = "Caption"
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		v.add_child(l)
		b.add_child(v)
		b.pressed.connect(func(): _on_dock(key))
		_dock.add_child(b)
		_dock_buttons[key] = b
	_sync_dock()


## a dock button toggles its window (another open window closes, as with the old tool buttons)
func _on_dock(key: String) -> void:
	UIKit.pop(_dock_buttons[key])
	if panels.has(key) and panels[key].is_open:
		panels[key].close()
	else:
		open_panel(key)
	_sync_dock()


func _sync_dock() -> void:
	if _dock == null:
		return
	for key in _dock_buttons:
		var on: bool = panels.has(key) and panels[key].is_open
		var b: Button = _dock_buttons[key]
		for st in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
			b.add_theme_stylebox_override(st, _dock_style_on if on else _dock_style_off)
		b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
		var cap := b.find_child("Caption", true, false) as Label
		if cap:
			cap.add_theme_color_override("font_color", UIKit.C_GOLD if on else UIKit.C_DIM)


## MV-768 UI v5: the HUD lays itself out again only when the ui_v5 switch itself flips (any other switch leaves the
## layout and the camera fit alone, as before)
func _on_features_changed() -> void:
	var vp := size if size.x > 0 else get_viewport_rect().size
	if (Features.on("ui_v5") and vp.y >= vp.x) != _v5:
		_apply_layout.call_deferred()


## the tool button for a window: the dock's while the v5 dock is up, else the old one (tutorial pointer)
func tool_button(key: String) -> Control:
	if _v5 and _dock_buttons.has(key):
		return _dock_buttons[key]
	return _tool_buttons.get(key)


## the v5 rows are only used in portrait with the switch on
func v5_active() -> bool:
	return _v5


## MV-768: show the v5 or the classic set of bars, and move the status chips between the old info row and the
## v5 rows (resource row gets crew / mood, route row gets vault / weather / status)
func _sync_v5() -> void:
	if _top == null or _dock == null or pager == null or _log_btn == null:
		return
	var vp := size if size.x > 0 else get_viewport_rect().size
	var v5 := Features.on("ui_v5") and vp.y >= vp.x
	if v5 != _v5:
		_v5 = v5
		var moves := [[_pop_chip, _res_row], [_vault_chip, _route_row], [_weather_chip, _route_row], [_status_chip, _route_row]] if v5 \
			else [[_vault_chip, _info_row], [_pop_chip, _info_row], [_weather_chip, _info_row], [_status_chip, _info_row]]
		for m in moves:
			var c: Control = m[0]
			c.get_parent().remove_child(c)
			(m[1] as Control).add_child(c)
		if v5:
			_route_row.move_child(_vault_chip, 0)
		_weather_chip.size_flags_horizontal = Control.SIZE_SHRINK_END if v5 else Control.SIZE_EXPAND_FILL
		weather_lbl.visible = not v5
		_pop_chip.size_flags_horizontal = Control.SIZE_SHRINK_END
	var bars := _hud_shown and not _closeup_on
	_info_row.visible = not v5 and not _closeup_on
	_tools.visible = bars and not v5
	_dock.visible = bars and v5
	_log_btn.visible = v5
	if _log_badge != null:
		UIKit.style_button(_log_btn, "yellow" if _log_badge.visible else "gray")
	var pager_was := pager.visible
	pager.visible = bars and v5 and Features.on("rooms_v3") and V3Art.ok()
	# the HUD shows itself (game start) or leaves a close-up without a layout pass: make room for the pager now, or
	# it stays parked under the dock and the road view keeps the whole height
	if pager.visible != pager_was:
		_apply_layout.call_deferred()
	# a hidden pager keeps no room animating (its cells process on their own otherwise)
	pager.process_mode = Node.PROCESS_MODE_INHERIT if pager.visible else Node.PROCESS_MODE_DISABLED
	ModalPanel.sheet_bottom = DOCK_H if v5 and _hud_shown else 0.0


func _build_combat_chip() -> void:
	_combat_box = _chip_box(Color("9c2426"))
	_combat_box.mouse_filter = Control.MOUSE_FILTER_STOP
	var h := UIKit.hbox(3)
	_combat_box.add_child(h)
	h.add_child(UIKit.icon_rect("sword", 16))
	var v := UIKit.vbox(0)
	_wave_lbl = UIKit.label("WAVE 1", UIKit.FP, UIKit.C_TEXT, true)
	v.add_child(_wave_lbl)
	_wave_sub = UIKit.label("", UIKit.FP, UIKit.C_DIM, true)
	v.add_child(_wave_sub)
	_threat_bar = UIKit.progress(UIKit.C_GREEN, 3)
	v.add_child(_threat_bar)
	h.add_child(v)
	_push_btn = UIKit.button("", "yellow")
	_push_btn.custom_minimum_size = Vector2(38, 20)
	_push_btn.add_theme_font_override("font", UIKit.font_pixel)
	_push_btn.add_theme_font_size_override("font_size", UIKit.FP)
	_push_btn.pressed.connect(func(): Combat.set_push(not bool(Game.s.combat.push)))
	h.add_child(_push_btn)
	_boss_btn = UIKit.button("", "red", "crown")
	_boss_btn.custom_minimum_size = Vector2(24, 20)
	_boss_btn.tooltip_text = Loc.t("ท้าบอสด่านตรวจ")
	_boss_btn.pressed.connect(Combat.challenge_warlord)
	_boss_btn.visible = false
	h.add_child(_boss_btn)
	add_child(_combat_box)
	Combat.wave_changed.connect(_refresh_combat)
	Threat.phase_changed.connect(func(_p): _refresh_combat())


func _build_banner() -> void:
	banner = PanelContainer.new()
	banner.add_theme_stylebox_override("panel", UIKit.card_style(Color(0.12, 0.08, 0.03, 0.95), UIKit.C_GOLD, 4))
	var h := UIKit.hbox(4)
	banner.add_child(h)
	banner_lbl = UIKit.label("", UIKit.FS_SMALL, UIKit.C_GOLD)
	banner_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	banner_lbl.custom_minimum_size.x = 200
	h.add_child(banner_lbl)
	var cancel := UIKit.button(Loc.t("ยกเลิก"), "gray", "close")
	cancel.pressed.connect(func(): build_placement_cancelled.emit())
	h.add_child(cancel)
	banner.visible = false
	add_child(banner)


# ------------------------------------------------------------------ layout
const M := 4


func _apply_layout() -> void:
	if _top == null:
		return
	var vp := size
	_portrait = vp.y >= vp.x
	_sync_v5()
	if _portrait:
		_top.position = Vector2(M, M)
		_top.size = Vector2(vp.x - M * 2, 0)
		_top.custom_minimum_size.x = vp.x - M * 2
		_route_row.visible = true
		_tools.vertical = false
		_tools.custom_minimum_size = Vector2(vp.x - M * 2, 40)
		_tools.size = Vector2(vp.x - M * 2, 40)
		_tools.position = Vector2(M, vp.y - 40 - M)
		_bottom.custom_minimum_size.x = vp.x - M * 2
		_bottom.size = Vector2(vp.x - M * 2, 0)
		_bottom.reset_size()
		_bottom.position = Vector2(M, _tools.position.y - _bottom.size.y - 2)
		_top.reset_size()
		_pin_right(_combat_box, M, _top.position.y + _top.size.y + 2)
		_view_box.position = Vector2(M, _top.position.y + _top.size.y + 2)
		boss_bar.position = Vector2(M, _top.position.y + _top.size.y + 28)
		boss_bar.size = Vector2(vp.x - M * 2, 32)
		if _v5:
			# MV-768: dock at the very bottom, travel bar on it, the room pages above that, the road view in between
			_dock.position = Vector2(0, vp.y - DOCK_H)
			_dock.size = Vector2(vp.x, DOCK_H)
			_bottom.position = Vector2(M, _dock.position.y - _bottom.size.y - 2)
			var py := _bottom.position.y - (RoomPager.H if pager.visible else 0.0)
			pager.position = Vector2(0, py - 2)
			pager.size = Vector2(vp.x, RoomPager.H)
			ModalPanel.sheet_top = _top.position.y + _top.size.y + SHEET_GAP
	else:
		_top.position = Vector2(M, M)
		_top.custom_minimum_size.x = vp.x - 52 - M * 2
		_top.size = Vector2(vp.x - 52 - M * 2, 0)
		_route_row.visible = true
		_tools.vertical = true
		_tools.custom_minimum_size = Vector2(44, vp.y - M * 2)
		_tools.size = Vector2(44, vp.y - M * 2)
		_tools.position = Vector2(vp.x - 44 - M, M)
		_bottom.custom_minimum_size.x = 200
		_bottom.reset_size()
		_bottom.position = Vector2(M, vp.y - _bottom.size.y - M)
		_top.reset_size()
		_pin_right(_combat_box, 52 + M, _top.position.y + _top.size.y + 2)
		_view_box.position = Vector2(M, _top.position.y + _top.size.y + 2)
		boss_bar.position = Vector2(M + 60, _top.position.y + _top.size.y + 2)
		boss_bar.size = Vector2(vp.x - 52 - M * 2 - 160, 32)
	# MV-768: open dock windows follow a switch / rotation between bottom sheet and centred window
	for k in SHEET_KEYS:
		if panels.has(k) and panels[k].is_open and ((panels[k] as ModalPanel).is_sheet() or panels[k].offset_bottom != 0.0):
			(panels[k] as ModalPanel)._layout()
	hull_alert.place(M, _bottom.position.y, (vp.x - M * 2) if _portrait else minf(360.0, vp.x - 52 - M * 2))
	# below the boss bar and the toasts that stack under it, in the open sky
	boss_intro.band_y = roundf(maxf(boss_bar.position.y + BossBar.H + 14.0, vp.y * 0.36))
	_place_toasts()
	if banner.visible:
		show_banner(banner_lbl.text)
	layout_changed.emit()


## anchor to the top-right corner and grow to the left, so changing text never pushes it off-screen
func _pin_right(c: Control, right: float, top: float) -> void:
	c.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	c.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	c.offset_right = -right
	c.offset_left = -right
	c.offset_top = top
	c.offset_bottom = top


## the part of the screen the world camera should frame (design px)
func world_rect() -> Rect2:
	var vp := size if size.x > 0 else get_viewport_rect().size
	if not Game.started or not _top.visible:
		return Rect2(Vector2(0, 0), vp - Vector2(0, 150))
	if vp.y >= vp.x:
		var top := _combat_box.position.y + _combat_box.size.y + 2
		var bottom := _bottom.position.y - 2
		if _v5 and pager.visible:
			bottom = pager.position.y - 2
		return Rect2(0, top, vp.x, bottom - top)
	return Rect2(0, 0, vp.x - 52, vp.y - 2)


func _place_toasts() -> void:
	toast_box.reset_size()
	var y := _top.position.y + _top.size.y + 26 if _top.visible else 40.0
	if boss_bar.visible:
		y = maxf(y, boss_bar.position.y + boss_bar.H + 4.0)
	if _closeup_on:
		y = size.y - toast_box.size.y - 8
	toast_box.position = Vector2(floorf((size.x - toast_box.size.x) * 0.5), floorf(y))


func show_banner(text: String) -> void:
	banner_lbl.text = text
	banner.visible = text != ""
	if banner.visible:
		banner_lbl.custom_minimum_size.x = minf(240.0, size.x - 110)
		banner.reset_size()
		var y := _bottom.position.y - banner.size.y - 4 if _portrait else size.y - banner.size.y - 40
		banner.position = Vector2(floorf((size.x - banner.size.x) * 0.5), floorf(y))


# ------------------------------------------------------------------ refresh
var _combat_t := 0.0


func _process(d: float) -> void:
	if not Game.started:
		return
	_update_hull_bar()
	_combat_t -= d
	if _combat_t <= 0.0:
		_combat_t = 0.5
		_refresh_combat()
		if boss_bar.visible != _boss_was:
			_boss_was = boss_bar.visible
			_place_toasts()
		speed_lbl.text = "%d KM/H" % int(round(Game.speed_kmh()))
		var stage_km: float = float(Game.s.km) - Data.biome_start_km(Game.s.biome)
		dist_lbl.text = "%.1f/%d KM" % [stage_km, int(Data.biome(Game.s.biome).length)]
		tod_icon.texture = Atlas.icon("moon" if Game.is_night() else "sun")
		_refresh_status()
		_refresh_hazards()
		_refresh_expedition()
		_refresh_door()


## MV-250: the hull bar follows every hit (it used to move only on travel events, so combat damage didn't show);
## the fill style changes only with its colour, and blinks while the hull warning is CRITICAL
func _update_hull_bar() -> void:
	if Game.s.is_empty():
		return
	var hp := clampf(float(Game.s.hull) / maxf(1.0, Game.hull_max()), 0.0, 1.0)
	if not is_equal_approx(hull_bar.value, hp):
		hull_bar.value = hp
	var col: Color = UIKit.C_GREEN if hp > 0.5 else (UIKit.C_GOLD if hp > 0.25 else UIKit.C_RED)
	if col != _hull_col:
		_hull_col = col
		var fill := StyleBoxFlat.new()
		fill.bg_color = col
		hull_bar.add_theme_stylebox_override("fill", fill)
	var blink := hull_alert.stage >= HullAlert.CRITICAL and int(Time.get_ticks_msec() / 400) % 2 == 1
	hull_bar.modulate.a = 0.35 if blink else 1.0
	# MV-541: the free repair rate while the hull is below full (updated in place, never rebuilt).
	# MV-562 (perf_cache): it walks every engine/workshop crew member, so 4 times a second is enough
	var now := Time.get_ticks_msec()
	if Features.on("perf_cache") and now - _regen_ms < REGEN_MS and (hp < 1.0) == _regen_hurt:
		return
	_regen_ms = now
	_regen_hurt = hp < 1.0
	var rg := Game.hull_regen_pm() if Features.on("hull_repair_v2") and hp < 1.0 else 0.0
	hull_regen_lbl.visible = rg >= 0.05
	if hull_regen_lbl.visible:
		var rt := "+%.1f/m" % rg
		if hull_regen_lbl.text != rt:
			hull_regen_lbl.text = rt


func _refresh_res() -> void:
	if Game.s.is_empty():
		return
	for k in res_labels:
		var v: float = Game.s.res[k]
		var c: float = Game.cap(k)
		# seven chips (raw food on) leave no room for "/cap": the bar under each one shows how full it is
		res_labels[k].text = "%s/%s" % [UIKit.fmt(v), UIKit.fmt(c)] if res_labels.size() <= RES.size() else UIKit.fmt(v)
		res_bars[k].value = v / c
		res_labels[k].modulate = Color(1, 0.4, 0.4) if v < c * 0.1 else Color.WHITE
	lvl_lbl.text = "VAULT %d" % int(Game.s.vault_level)
	pop_lbl.text = "%d/%d" % [Game.s.dwellers.size(), Game.pop_cap()]
	var h := Game.avg_happiness()
	happy_lbl.text = "%d%%" % int(h)
	# MV-694: happy / sad / stressed / broken by the morale thresholds (old icons: happy / sad)
	happy_icon.texture = Atlas.mood_icon(h)


func _refresh_travel() -> void:
	if Game.s.is_empty():
		return
	var b := Data.biome(Game.s.biome)
	biome_lbl.text = b.th + ((Loc.t(" ·รอบ%d") % (int(Game.s.lap) + 1)) if int(Game.s.lap) > 0 else "")
	_update_hull_bar()
	# MV-542: waiting for a destination: the button shows the map (it opens it)
	go_btn.icon = Atlas.icon("map" if Features.on("drive_help") and Game.needs_destination() else ("pause" if Game.s.traveling else "play"))
	UIKit.style_button(go_btn, "gray" if Game.s.traveling else "green")
	_refresh_status()


func _refresh_status() -> void:
	var txt := "DRIVING"
	var col := UIKit.C_ORANGE
	var br := Game.blocked_reason()
	if Game.active_event != "":
		txt = "DANGER!"
		col = UIKit.C_RED
	elif Game.closeup_slot >= 0:
		txt = "MANAGE"
		col = UIKit.C_BLUE
	elif not Game.s.traveling:
		txt = "PARKED"
		col = UIKit.C_DIM
	elif br != "":
		txt = "STOPPED"
		col = UIKit.C_RED
	if status_lbl.text != txt:
		status_lbl.text = txt
		status_lbl.add_theme_color_override("font_color", col)
	status_lbl.tooltip_text = br


func _refresh_hazards() -> void:
	var a := Env.active()
	var key := str(a)
	if key == _haz_key:
		return
	_haz_key = key
	for c in _haz_box.get_children():
		c.queue_free()
	for h in a:
		var ic := UIKit.icon_rect(Env.HAZARDS[h].icon, 16)
		ic.tooltip_text = "%s Lv%d" % [Env.HAZARDS[h].th, int(a[h])]
		ic.mouse_filter = Control.MOUSE_FILTER_PASS
		_haz_box.add_child(ic)


func _refresh_expedition() -> void:
	var show := Expedition.active() or Expedition.at_site() != ""
	if _exp_box.visible != show:
		_exp_box.visible = show
		_apply_layout.call_deferred()
	_scav_btn.disabled = Expedition.active() or Game.s.get("wrecked", false)
	if Expedition.active():
		var tl := Expedition.time_left()
		_exp_lbl.text = Loc.t("ทีมสำรวจ %s · %d:%02d") % [Expedition.site_def(str(Expedition.state().site)).th, int(tl) / 60, int(tl) % 60]
		_exp_btn.text = Loc.t("ดู")
		if Encounter.pending():
			_exp_lbl.text = Loc.t("จุดพิเศษ! ทีมรอคำสั่ง · %d:%02d") % [int(tl) / 60, int(tl) % 60]
			_exp_btn.text = Loc.t("สั่งการ")
	elif Expedition.at_site() != "":
		_exp_lbl.text = Loc.t("พบ %s!") % Expedition.site_def(Expedition.at_site()).th
		_exp_btn.text = Loc.t("สำรวจ")
	if float(Game.s.get("wreck_t", 0.0)) > 0.0 and float(Game.s.hull) <= 0.0:
		status_lbl.text = "WRECK %d" % int(Meta.wreck_time_left())
		status_lbl.add_theme_color_override("font_color", UIKit.C_RED)


func _refresh_door() -> void:
	var show := Inspection.pending()
	if _door_box.visible != show:
		_door_box.visible = show
		_apply_layout.call_deferred()
	if show:
		var c := Inspection.current()
		_door_lbl.text = Loc.t("มีคนเคาะประตู! %s [%s] · %s") % [c.name, Inspection.GRADES[c.grade].th, Game.fmt_time(float(c.wait))]
		_door_box.modulate.a = 1.0 if int(Time.get_ticks_msec() / 500) % 2 == 0 else 0.75
		# MV-244: someone flagged the vehicle down: it parks, and the door window opens once nothing else is showing
		# (marked on the stranger, not by cid: the cid counter starts again with a new run)
		if Inspection.halting() and bool(c.get("halt", false)) and not bool(c.get("auto_shown", false)) and not any_modal_open():
			c["auto_shown"] = true
			open_door()


func open_door() -> void:
	if not Game.started:
		return
	for k in panels:
		if panels[k].is_open:
			panels[k].close()
	(panels.door as InspectionPanel).open_door()


func open_expedition(site_id: String) -> void:
	if not Game.started:
		return
	for k in panels:
		if panels[k].is_open:
			panels[k].close()
	if Expedition.active():
		panels.expedition.open()
	else:
		(panels.expedition as ExpeditionPanel).open_site(site_id)


func open_encounter() -> void:
	if not Encounter.pending():
		return
	for k in panels:
		if panels[k].is_open:
			panels[k].close()
	encounter_popup.show_encounter()


func open_nextgen(forced: bool) -> void:
	for k in panels:
		if panels[k].is_open and k != "nextgen":
			panels[k].close()
	if room_closeup.is_open:
		room_closeup.close()
	(panels.nextgen as NextGenPanel).open_retire(forced)


func open_skills(did: int) -> void:
	(panels.skills as SkillPanel).open_for(did)


func _refresh_weather() -> void:
	if Game.s.is_empty():
		return
	var w := Game.weather_def()
	weather_icon.texture = Atlas.icon(w.icon)
	weather_lbl.text = w.th


func _refresh_log_badge() -> void:
	if Game.s.is_empty():
		return
	var seen := int(Game.s.get("lore_seen", 0))
	_log_badge.visible = Lore.count_open() > seen
	if _log_btn != null and _log_btn.visible:
		UIKit.style_button(_log_btn, "yellow" if _log_badge.visible else "gray")


# ------------------------------------------------------------------ toasts & panels
var _last_toast := ""
var _last_toast_t := 0


func show_toast(text: String, kind: String = "info") -> void:
	var now := Time.get_ticks_msec()
	if text == _last_toast and now - _last_toast_t < 6000:
		return
	_last_toast = text
	_last_toast_t = now
	var col: Color = {"good": UIKit.C_GREEN, "warn": UIKit.C_ORANGE, "biome": UIKit.C_GOLD, "bad": UIKit.C_RED}.get(kind, UIKit.C_LINE)
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", UIKit.card_style(Color(0.08, 0.075, 0.07, 0.94), col, 3))
	var l := UIKit.label(text, UIKit.FS_SMALL, col.lightened(0.35))
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size.x = minf(320.0, size.x - 24)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	p.add_child(l)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	toast_box.add_child(p)
	while toast_box.get_child_count() > 3:
		var old := toast_box.get_child(0)
		toast_box.remove_child(old)
		old.queue_free()
	p.modulate.a = 0.0
	var tw := p.create_tween()
	tw.tween_property(p, "modulate:a", 1.0, 0.15)
	tw.tween_interval(3.2 if kind != "biome" else 5.0)
	tw.tween_property(p, "modulate:a", 0.0, 0.4)
	tw.tween_callback(p.queue_free)
	_place_toasts.call_deferred()


func _refresh_combat() -> void:
	if Game.s.is_empty() or _wave_lbl == null:
		return
	var w := Combat.wave()
	var boss := Combat.wave_is_warlord
	_wave_lbl.text = ("WARLORD!" if boss else ("BOSS W%d" % w if Combat.is_boss_wave(w) else "WAVE %d" % w))
	_wave_lbl.add_theme_color_override("font_color", UIKit.C_RED if boss or Combat.is_boss_wave(w) else UIKit.C_TEXT)
	var lv := Combat.warlord_level() if boss else Combat.enemy_level()
	_wave_sub.text = "LV%d DPS%d" % [lv, int(Combat.dps_meter)]
	_refresh_threat(boss)
	var push := bool(Game.s.combat.push)
	_push_btn.text = "PUSH" if push else "FARM"
	UIKit.style_button(_push_btn, "yellow" if push else "blue")
	_push_btn.tooltip_text = Loc.t("PUSH = ชนะแล้วขึ้นเวฟถัดไป · FARM = วนเวฟเดิมเก็บของ")
	var show_boss := Game.at_checkpoint() and not Combat.boss_beaten(int(Game.s.biome)) and not Combat.wave_is_warlord and not Modes.peaceful()
	if _boss_btn.visible != show_boss:
		_boss_btn.visible = show_boss
		_apply_layout.call_deferred()


## threat pacing: between raids the chip shows the phase and the threat meter instead of the wave
func _refresh_threat(boss: bool) -> void:
	var on := not Threat.classic()
	_threat_bar.visible = on
	if not on:
		_combat_box.tooltip_text = ""
		return
	var t := Threat.threat()
	_threat_bar.value = t / 100.0
	var col := UIKit.C_GREEN if t < 40.0 else (UIKit.C_GOLD if t < 70.0 else UIKit.C_RED)
	(_threat_bar.get_theme_stylebox("fill") as StyleBoxFlat).bg_color = col
	if not Combat.wave_active and not boss:
		match Threat.phase:
			"warning":
				_wave_lbl.text = "INCOMING!"
				_wave_lbl.add_theme_color_override("font_color", UIKit.C_GOLD)
			"salvage":
				_wave_lbl.text = "SALVAGE"
				_wave_lbl.add_theme_color_override("font_color", UIKit.C_ORANGE)
			_:
				_wave_lbl.text = "QUIET"
				_wave_lbl.add_theme_color_override("font_color", UIKit.C_GREEN)
		_wave_sub.text = "THREAT %d%% +%d/M" % [int(t), int(round(Threat.rate_pm()))]
	var p := Threat.rate_parts()
	var names := {"biome": Loc.t("พื้นที่"), "engine": Loc.t("เสียงเครื่องยนต์"), "parked": Loc.t("จอดนิ่ง (กลิ่น)"), "night": Loc.t("กลางคืน"),
		"rooms": Loc.t("เสียง/แสงจากห้อง"), "cargo": Loc.t("ของบรรทุกเต็ม"), "blood": Loc.t("กลิ่นเลือด")}
	var lines := [Loc.t("ภัยคุกคาม %d%% · %s") % [int(t), Threat.PHASE_TH.get(Threat.phase, "")]]
	for k in names:
		if float(p[k]) >= 0.05:
			lines.append(Loc.t("+%.1f/นาที %s") % [float(p[k]), names[k]])
	if float(p.mask) < 1.0:
		lines.append(Loc.t("×%.2f สภาพอากาศช่วยพรางตัว") % float(p.mask))
	_combat_box.tooltip_text = "\n".join(lines)


## while the camera is zoomed into a room only the resource strip stays on screen
func set_closeup_mode(on: bool) -> void:
	if not Game.started:
		return
	# MV-482: the view buttons too: they sat on the zoomed room's corner
	for c in [_info_row, _route_row, _combat_box, _bottom, _tools, _view_box]:
		c.visible = not on
	_top.reset_size()
	_closeup_on = on
	_sync_v5()
	_place_toasts()


## MV-547: shared person action and feedback for Crew / Squad / roof reserve.
func auto_equip_button(did: int) -> Button:
	var button := UIKit.button(Loc.t("สวมอุปกรณ์อัตโนมัติ"), "green", "up")
	button.name = "AutoEquipDweller%d" % did
	button.tooltip_text = Loc.t("เลือกอุปกรณ์ที่ดีกว่าจากคลังให้เฉพาะคนนี้")
	button.pressed.connect(func(): auto_equip_dweller(did))
	return button


func auto_equip_dweller(did: int) -> void:
	if not Features.on("individual_auto_equip"):
		return
	var d := Game.dweller_by_id(did)
	if d.is_empty():
		return
	var n := Loot.auto_equip_dweller(did)
	Game.toast.emit(Loc.t("%s: เปลี่ยนอุปกรณ์ %d ชิ้น") % [d.name, n] if n > 0 else Loc.t("%s: ไม่มีอุปกรณ์ที่ดีกว่าในคลัง") % d.name, "good" if n > 0 else "info")


func open_loot_pick(slot: String, did: int) -> void:
	(panels.inventory as LootPanel).open_pick(slot, did)


func open_loot_equipped(item: Dictionary, did: int) -> void:
	(panels.inventory as LootPanel).open_equipped(item, did)


## MV-542: Go / pause. Waiting for a destination on the world map: open the map instead of parking (the button
## used to toggle drive / park and do nothing visible); set off into another blocker: say what it is
func _on_go() -> void:
	if not Features.on("drive_help"):
		Game.set_traveling(not Game.s.traveling)
		return
	if Game.needs_destination():
		open_panel("map")
		return
	Game.set_traveling(not Game.s.traveling)
	if Game.needs_destination():
		open_panel("map")
	elif Game.s.traveling and Game.blocked_reason() != "":
		Game.toast.emit(Loc.t("รถหยุดอยู่: ") + Loc.t(Game.blocked_reason()), "info")


func open_panel(key: String) -> void:
	if not Game.started:
		return
	if room_closeup.is_open:
		room_closeup.close()
	for k in panels:
		if k != key and panels[k].is_open:
			panels[k].close()
	panels[key].open()
	_sync_dock()
	if key == "log":
		Game.s["lore_seen"] = Lore.count_open()
		_refresh_log_badge()


## works before a run has started (title menu), unlike open_panel()
## MV-787: open the run mode screen (title button / GOD MODE); seed 0 = keep an unfinished run or start a new one
func open_run(seed_value: int = 0) -> void:
	if not Features.on("run_mode"):
		return
	run_panel.open(seed_value)


func open_settings(tab: String = "game") -> void:
	if room_closeup.is_open:
		room_closeup.close()
	for k in panels:
		if k != "settings" and panels[k].is_open:
			panels[k].close()
	settings_panel.open_tab(tab)


## finger drag-scroll inside every ScrollContainer (UIKit.touch_pass); checked again next frame for
## controls that set their own mouse_filter in _ready
func _on_node_added(n: Node) -> void:
	if n is Control:
		UIKit.touch_pass(n)
		_touch_pass_later.call_deferred(n)


func _touch_pass_later(n) -> void:
	if is_instance_valid(n) and n.is_inside_tree():
		UIKit.touch_pass(n)


func any_modal_open() -> bool:
	if confirmation != null and confirmation.is_open:
		return true
	for k in panels:
		if panels[k].is_open:
			return true
	if run_panel != null and run_panel.is_open:
		return true
	return event_popup.is_open or encounter_popup.is_open or title_screen.visible


func _sync_interior_btn() -> void:
	if _interior_btn != null:
		_interior_btn.visible = Features.on("rooms_v3") and V3Art.ok()


## MV-711: the v3 interior (switch rooms_v3), optionally scrolled to a slot
func open_interior(slot: int = -1) -> bool:
	if not Features.on("rooms_v3") or not V3Art.ok():
		return false
	(panels.interior as InteriorV3Panel).open_at(slot)
	return true


func _sync_god_btn() -> void:
	_god_btn.visible = Dev.unlocked
	UIKit.style_button(_god_btn, "red" if Dev.any_active() else "gray")


func _unhandled_key_input(e: InputEvent) -> void:
	if confirmation.is_open:
		return
	if Dev.unlocked and e is InputEventKey and e.pressed and not e.echo and (e.keycode == KEY_F1 or e.keycode == KEY_QUOTELEFT):
		if panels.god.is_open:
			panels.god.close()
		else:
			open_panel("god")
