extends Node
## Tester tools ("god mode"). Hidden from players:
##  * always on in debug builds (editor / debug export)
##  * release builds: tap the VAULT chip in the HUD 7 times quickly, or open the page with ?god=1
## The unlock is remembered in user://dev.cfg. Cheat switches are NOT saved: every session starts clean,
## and the save gets stats.cheated = true the first time any of them is used (so bug reports can tell).
## Every god action is written to the Trace log.

signal changed

const CFG := "user://dev.cfg"
const FLAGS := {
	"invincible": "อมตะ (ตัวถัง/ลูกเรือ/ทีมรบไม่ลด)",
	"one_hit": "ฆ่าศัตรูทีเดียวตาย",
	"free": "สร้าง/อัปเกรด/ซื้อฟรี",
	"inf_res": "ทรัพยากรเต็มตลอด",
	"no_events": "ปิดอีเว้นต์สุ่มบนถนน",
	"instant_build": "ก่อสร้าง/อัปเกรดเสร็จทันที",
}
const SPEEDS := [1.0, 2.0, 5.0, 10.0, 20.0]

var unlocked := false
var player_view := false     # MV-588: Settings shows what a player sees (no server / branch / GPU / full e-mail)
var flags := {}
var speed := 1.0
var overlay := false
var _taps: Array = []
var _layer: CanvasLayer
var _lbl: Label
var _ov_t := 0.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	# run after Game/Combat/Env so "invincible" refills whatever they took this frame (MV-41)
	process_priority = 1000
	var cfg := ConfigFile.new()
	if cfg.load(CFG) == OK:
		unlocked = bool(cfg.get_value("dev", "unlocked", false))
		overlay = bool(cfg.get_value("dev", "overlay", false))
	if OS.is_debug_build():
		unlocked = true
	if OS.has_feature("web"):
		var q = JavaScriptBridge.eval("(window.location.search || '') + (window.location.hash || '')", true)
		if q != null and str(q).contains("god"):
			unlocked = true
	_layer = CanvasLayer.new()
	_layer.layer = 90
	add_child(_layer)
	_lbl = Label.new()
	_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_lbl.add_theme_color_override("font_color", Color("98c050"))
	_lbl.add_theme_color_override("font_outline_color", Color.BLACK)
	_lbl.add_theme_constant_override("outline_size", 2)
	_layer.add_child(_lbl)
	_lbl.visible = false


func _save_cfg() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("dev", "unlocked", unlocked)
	cfg.set_value("dev", "overlay", overlay)
	cfg.save(CFG)


## the HUD forwards taps on the VAULT chip here
func secret_tap() -> void:
	if unlocked:
		return
	var now := Time.get_ticks_msec()
	# a finger tap arrives as a touch AND an emulated mouse click: count it once
	if not _taps.is_empty() and now - int(_taps[-1]) < 80:
		return
	_taps.append(now)
	while not _taps.is_empty() and now - int(_taps[0]) > 5000:
		_taps.pop_front()
	if _taps.size() >= 7:
		_taps.clear()
		unlock()
		Game.toast.emit("เปิดโหมดผู้ทดสอบแล้ว: ปุ่ม GOD อยู่ข้างปุ่มมุมมอง", "good")


func unlock() -> void:
	unlocked = true
	_save_cfg()
	Trace.rec("god", "tester mode unlocked")
	changed.emit()


func lock() -> void:
	for k in flags.keys():
		flags[k] = false
	Features.clear_overrides()
	set_speed(1.0)
	unlocked = false
	_save_cfg()
	changed.emit()


func on(flag: String) -> bool:
	return unlocked and bool(flags.get(flag, false))


func any_active() -> bool:
	if speed != 1.0 or Features.has_dev_overrides():
		return true
	for k in flags:
		if flags[k]:
			return true
	return false


func set_flag(flag: String, v: bool) -> void:
	flags[flag] = v
	act("flag %s = %s" % [flag, v])
	changed.emit()


func set_speed(x: float) -> void:
	speed = x
	Engine.time_scale = x
	if x != 1.0:
		act("speed x%s" % x)
	changed.emit()


## vehicle body rumble strength (MV-176): sets the fx.engine_shake override, < 0 = back to the build's value
func engine_shake(k: float) -> void:
	Trace.rec("god", "engine shake %.2f" % k)
	Features.set_override("tune", "fx.engine_shake", null if k < 0.0 else k)


## MV-723 free camera: one whole zoom step (+1 closer / -1 farther) around the middle of the view
func cam_zoom(dir: int) -> void:
	var m = get_tree().current_scene
	if m == null or not m.has_method("zoom_step"):
		return
	Trace.rec("god", "camera zoom %d" % dir)
	m.zoom_step(dir)


## MV-723: the FIT button: back to the AUTO framing
func cam_fit() -> void:
	var m = get_tree().current_scene
	if m == null or not m.has_method("camera_auto_fit"):
		return
	Trace.rec("god", "camera fit")
	m.camera_auto_fit()


## v3 crew contact shadow strength (MV-724): sets the crew_v3.shadow override, < 0 = back to the build's value
func crew_v3_shadow(k: float) -> void:
	Trace.rec("god", "crew v3 shadow %.2f" % k)
	Features.set_override("tune", "crew_v3.shadow", null if k < 0.0 else k)


## v3 crew brightness lift (MV-724): sets the crew_v3.lift override, < 0 = back to the build's value
func crew_v3_lift(k: float) -> void:
	Trace.rec("god", "crew v3 lift %.2f" % k)
	Features.set_override("tune", "crew_v3.lift", null if k < 0.0 else k)


## v3 crew outline softening (MV-745): sets the crew_v3.outline override, < 0 = back to the build's value
func crew_v3_outline(k: float) -> void:
	Trace.rec("god", "crew v3 outline %.2f" % k)
	Features.set_override("tune", "crew_v3.outline", null if k < 0.0 else k)


## v3 crew room grade strength (MV-724): sets the crew_v3.grade override, < 0 = back to the build's value
func crew_v3_grade(k: float) -> void:
	Trace.rec("god", "crew v3 grade %.2f" % k)
	Features.set_override("tune", "crew_v3.grade", null if k < 0.0 else k)


## MV-734: world-view crew size: true = full pixel size (sharp), false = 2/3 (drops every third row / column),
## null = back to the build's value. Returns how many world crew are now drawn at full size.
func crew_world_full(v: Variant) -> int:
	Trace.rec("god", "crew world full %s" % [v])
	Features.set_override("features", "crew_world_full", v)
	var m = get_tree().current_scene
	if m == null or m.get("vehicle") == null:
		return 0
	var n := 0
	for c in m.vehicle.v2_cells.values():
		for a in (c as RoomV3Cell).actors.values():
			n += 1 if (a as CrewV3Actor).full else 0
	return n


## MV-562: compare smoothness with the per-step / per-frame caches on and off
func perf_cache_switch(v: bool) -> void:
	feature_set("perf_cache", v)


## MV-562: web screen-pixel cap: c > 0 sets tune perf.dpr_cap, 0 = switch dpr_cap off, < 0 = back to the defaults
func dpr_cap_set(c: float) -> void:
	act("dpr cap %.2f" % c)
	Features.set_override("features", "dpr_cap", null if c < 0.0 else (c > 0.0))
	Features.set_override("tune", "perf.dpr_cap", c if c > 0.0 else null)


## "cap 2.00 · screen 3.00 · canvas 2.00" (web), the cap alone elsewhere
func dpr_info() -> String:
	var txt := "cap %s" % ("off" if Settings.dpr_cap() <= 0.0 else "%.2f" % Settings.dpr_cap())
	if OS.has_feature("web"):
		var scr = JavaScriptBridge.eval("window.mvScreenRatio ? window.mvScreenRatio() : 0", true)
		var cur = JavaScriptBridge.eval("window.devicePixelRatio", true)
		txt += " · screen %.2f · canvas %.2f" % [float(scr), float(cur)]
	return txt


## feel the screen shake at a given strength (MV-175): 6 = the biggest hit in the game (boss slam)
func shake_test(amount: float = 6.0) -> void:
	Trace.rec("god", "shake test %.1f" % amount)
	get_tree().call_group("shake", "shake", amount)


func set_overlay(v: bool) -> void:
	overlay = v
	_save_cfg()
	changed.emit()


## preview another screen on desktop (MV-148): the window takes a phone / tablet size. Not on web, where the
## browser owns the size. Read-only for the save (not cheated)
func window_preset(sz: Vector2i) -> void:
	Trace.rec("god", "window %dx%d" % [sz.x, sz.y])
	get_window().size = sz


## MV-569: exercise real activity hooks, rather than inserting invented history rows.
func activity_test() -> void:
	if not Features.on("activity_log"):
		return
	act("activity log test")
	Game.recruit_random()
	Loot.add_to_stash(Loot.roll_item("weapon", 6, 2, "hunting_rifle"))
	Game._add_res("scrap", 28.0)
	Game._add_res("food", 12.0)
	if not Game.s.dwellers.is_empty():
		Game.s.dwellers[0].happy = 18.0
	Activity.sample()
	Activity.flush_resources()
	Game.toast.emit("ทีมสำรวจกลับถึงรถอย่างปลอดภัย (ทดสอบกิจกรรม)", "good")


func activity_remote_test() -> void:
	if not Features.on("activity_cloud") or not Features.on("cloud_logs") or not bool(Settings.get_value("telemetry")):
		Game.toast.emit("เปิด activity_cloud / cloud_logs และอนุญาตส่ง log ก่อนทดสอบ", "warn")
		return
	act("activity remote test")
	Activity.record("event", "ทดสอบการส่งกิจกรรมไป Sentry จาก GOD MODE", "info", {"test": true}, "monitoring.test")
	var sent := await Telemetry.flush()
	Game.toast.emit("ส่งชุด log ถึงเซิร์ฟเวอร์เกมแล้ว (รอส่งต่อ Sentry)" if sent else "เก็บ log ทดสอบไว้ในคิวแล้ว · ยังส่งไม่สำเร็จ", "info")


## one line for GOD: real window, UI pixel scale S, world scale (art px -> screen px) and why
func view_info() -> String:
	var m = get_tree().current_scene
	if m == null or not m.has_method("target_ws"):
		return "-"
	var win := DisplayServer.window_get_size()
	var why := "ปกติ"
	if m.world_scale > m.pixel_scale:
		why = "ซูมเต็มจอแนวตั้ง"
	elif m.world_scale < m.pixel_scale:
		why = "มุมกว้าง"
	return "จอ %dx%d · UI x%d · โลก x%d (%s) · กล้อง %s" % [win.x, win.y, int(m.pixel_scale), int(m.world_scale), why, m.zoom_mode]


## every god action goes through here: logged + the save is marked as a test save
func act(what: String, data: Dictionary = {}) -> void:
	Trace.rec("god", what, data)
	if Game.started and not Game.s.is_empty():
		Game.s.stats["cheated"] = true


func _process(delta: float) -> void:
	_lbl.visible = unlocked and overlay and get_tree().get_nodes_in_group("modal_open").is_empty()
	if not unlocked or not Game.started or Game.s.is_empty():
		return
	if on("invincible"):
		Game.s.hull = Game.hull_max()
		for d in Game.s.dwellers:
			d.hp = maxf(float(d.hp), float(d.max_hp) * 0.999)
		for h in Combat.heroes:
			if not (h as Dictionary).is_empty():
				h.hp = h.max
	if on("inf_res"):
		for k in ["food", "water", "power", "scrap", "fuel", "crops", "meat"]:
			if Game.s.res.has(k):
				Game.s.res[k] = Game.cap(k)
	if on("no_events"):
		Game.s.event_t = maxf(float(Game.s.get("event_t", 0.0)), 30.0)
	if _lbl.visible:
		_ov_t -= delta / maxf(0.01, Engine.time_scale)
		if _ov_t <= 0.0:
			_ov_t = 0.5
			_update_overlay()


func _update_overlay() -> void:
	var on_flags := []
	for k in flags:
		if flags[k]:
			on_flags.append(k)
	var vp := _layer.get_viewport().get_visible_rect().size
	_lbl.text = "FPS %d/%d  x%s  draw %d  nodes %d\nsim %.2f+%.2f ms  wave %d  enemies %d  km %.2f  b%d L%d\nmem %.1f MB  %s" % [
		Engine.get_frames_per_second(), Engine.max_fps, speed, int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)),
		int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)), float(Game.sim_ms.world), float(Game.sim_ms.crew), Combat.wave(), Combat.enemies.size(),
		float(Game.s.km), int(Game.s.biome), int(Game.s.get("lap", 0)),
		Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0, " ".join(on_flags)]
	_lbl.add_theme_font_override("font", UIKit.font_pixel)
	_lbl.add_theme_font_size_override("font_size", UIKit.FP)
	_lbl.position = Vector2(4, floorf(vp.y * 0.42))


# ================================================================== actions (used by GodPanel + tests)
func legal_notice_preview() -> void:
	var hud := get_tree().get_first_node_in_group("legal_notice_hud") as HUD
	if hud != null:
		hud.open_legal(true)


func fast_forward(sec: float) -> void:
	act("fast forward %ds" % int(sec))
	var report := Game._offline_progress(sec)
	Game._emit_all(false)
	if Features.on("offline_summary"):
		Game.offline_summary_ready.emit(report)


func offline_summary_preview() -> void:
	act("offline summary preview")
	Game.offline_summary_ready.emit({"seconds": 14400.0, "away_seconds": 21600.0,
		"resources": {"scrap": 84.0, "food": -12.5, "water": -8.0, "power": 20.0, "fuel": -4.0, "crops": 16.0, "meat": 6.0},
		"items": {"stimpack": 2, "ammo": 5}, "gear": [], "km": 3.4,
		"built": ["ห้องครัว Lv.2"], "combat": {"kills": 42, "xp": 126}})


func set_tod(v: float) -> void:
	Game.s.tod = v
	act("time of day %.2f" % v)


## clear-weather preview of a biome at an exact simulation time (MV-548; used by the parallax v2 preview)
func background_preview(tod: float, biome: int = 0) -> void:
	goto_biome(biome)
	weather("clear")
	set_tod(tod)
	act("background preview", {"tod": tod, "biome": biome})
	changed.emit()


## MV-710: parallax v2 preview of the CURRENT biome at an exact simulation time (switch turned on).
func parallax_v2_preview(tod: float) -> void:
	feature_set("parallax_v2", true)
	background_preview(tod, int(Game.s.biome))


## MV-710: world rendered at 2x (parallax v2 near/road detail) on/off
func world_2x(on: bool) -> void:
	feature_set("world_2x", on)


func weather(w: String) -> void:
	Game.force_weather(w)
	act("weather " + w)


## MV-770: Weather v2 preview: switch weather_v2 on (or off to compare with the old particles) and force a weather
func weather_v2_preview(w: String, on: bool = true) -> void:
	feature_set("weather_v2", on)
	weather(w)


func res_set(k: String, v: float) -> void:
	if Game.s.res.has(k):
		Game.s.res[k] = clampf(v, 0.0, Game.cap(k))
	else:
		Game.s.items[k] = maxi(0, int(v))
	act("set %s = %d" % [k, int(v)])
	Game.resources_changed.emit()


## MV-247 raw food: "empty" (no crops / meat, little food: the kitchen stops), "stock" (100 of each),
## "hunt" (a wave of mutated animals that drop meat)
func raw_food(what: String) -> void:
	match what:
		"empty":
			for k in Data.RAW_KEYS:
				Game.s.res[k] = 0.0
			Game.s.res.food = minf(float(Game.s.res.food), 10.0)
		"stock":
			for k in Data.RAW_KEYS:
				Game.s.res[k] = minf(100.0, Game.cap(k))
		"hunt":
			var q := []
			var mobs := ["rad_wolf", "rad_rat", "scorpion", "mutant_ape", "yeti", "toxic_toad"]
			for i in mobs.size():
				q.append({"t": 0.3 + i * 0.5, "mob": mobs[i], "lvl": Combat.enemy_level()})
			Combat.debug_spawn(q, false)
	act("raw food " + what)
	Game.resources_changed.emit()


func res_all(full: bool) -> void:
	for k in Game.s.res:
		Game.s.res[k] = Game.cap(k) if full else 0.0
	if full:
		for k in ["components", "ammo", "stimpack", "radaway", "antibiotics"]:
			Game.s.items[k] = maxi(int(Game.s.items.get(k, 0)), 99)
	act("resources " + ("full" if full else "empty"))
	Game.resources_changed.emit()


func all_blueprints() -> void:
	for bp in Mods.BLUEPRINT_TH:
		Meta.add_blueprint(bp)
	act("all blueprints")
	Mods.mods_changed.emit()


func legacy_add(n: int) -> void:
	Meta.m().legacy = int(Meta.m().get("legacy", 0)) + n
	act("legacy +%d" % n)


## swap the chassis in place: keeps the rooms that still fit, trailers stay hitched
func set_tier(t: String) -> void:
	if not Game.tier_order().has(t) or t == Game.tier():
		return
	var old_main := Game.main_slots()
	Game.s.tier = t
	Game.relayout_body(old_main, Data.ROOMS_PER_FLOOR * Game.target_floors())
	Game.ensure_min_trailers()          # MV-753: the road train comes with its trailer
	act("tier " + t)
	_vehicle_changed()


func set_trailers(n: int) -> void:
	n = clampi(n, Game.min_trailers(), Data.MAX_TRAILERS)     # MV-753: the road train keeps its starting trailer
	var cur := Game.trailers()
	while cur < n:
		for i in Data.TRAILER_SLOTS:
			Game.s.rooms.append({"type": "empty", "level": 1, "job": {}})
		cur += 1
	while cur > n:
		var start: int = Game.s.rooms.size() - Data.TRAILER_SLOTS
		for d in Game.s.dwellers:
			if int(d.room) >= start and int(d.room) != Data.CAB_SLOT:
				d.room = -1
		Game.s.rooms = Game.s.rooms.slice(0, start)
		cur -= 1
	Game.s.trailers = n
	act("trailers %d" % n)
	_vehicle_changed()


func _vehicle_changed() -> void:
	Meta.generation_started.emit(Meta.generation())    # vehicle + combat view rebuild
	Mods.mods_changed.emit()
	Game.rooms_changed.emit()
	Game.dwellers_changed.emit()
	Game.travel_changed.emit()
	Game.vault_level_changed.emit(int(Game.s.vault_level))


func set_vault(n: int) -> void:
	Game.s.vault_level = clampi(n, 1, Data.MAX_VAULT_LEVEL)
	Game.fit_body()       # MV-563: the body follows the Vault level
	act("vault %d" % n)
	Game.vault_level_changed.emit(int(Game.s.vault_level))
	Game.rooms_changed.emit()
	Game.travel_changed.emit()


## MV-541: pay for a repair like the player does (part 1.0 = full, 0.25 = the chunk button)
func repair(part: float) -> void:
	var c := Game.repair_cost(part)
	var ok := Game.repair_hull(part)
	act("repair %d%% for %d scrap: %s" % [roundi(part * 100.0), c, "ok" if ok else "no"])


## MV-541: session override of the hull_repair_v2 switch
func hull_repair_v2(on: bool) -> void:
	Features.set_override("features", "hull_repair_v2", on)
	act("hull repair v2 %s" % ("on" if on else "off"))


## MV-563: session override of the five_floors switch (the body and its trailer rooms re-lay out at once)
func five_floors(on: bool) -> void:
	Features.set_override("features", "five_floors", on)
	act("five floors %s" % ("on" if on else "off"))
	_vehicle_changed()


## MV-563: show the floor the next Vault level adds, at half opacity on the vehicle (false = nothing to add)
func floor_preview(sec: float = 5.0) -> bool:
	var m = get_tree().current_scene
	if m == null or m.get("vehicle") == null:
		return false
	act("floor preview")
	return m.vehicle.preview_next_floor(sec)


## MV-777: session override of the vault_preview_v3 switch (next Vault level previewed as the new v3 vehicle)
func vault_preview_v3(on: bool) -> void:
	Features.set_override("features", "vault_preview_v3", on)
	act("vault preview v3 %s" % ("on" if on else "off"))


## MV-545: session override of the vault_upgrade_v2 switch
func vault_upgrade_v2(on: bool) -> void:
	Features.set_override("features", "vault_upgrade_v2", on)
	act("vault upgrade v2 %s" % ("on" if on else "off"))


## MV-557: session override of the build_room_effects switch (what each room does, in both build lists)
func build_room_effects(on: bool) -> void:
	Features.set_override("features", "build_room_effects", on)
	act("build room effects %s" % ("on" if on else "off"))


## MV-557: open a build list like the player does: "menu" = the Build window, "slot" = the list of the first empty
## slot (the slot tapped in the vehicle). Returns false when there is no empty slot to show.
func build_list_preview(where: String) -> bool:
	var m = get_tree().current_scene
	if m == null or m.get("hud") == null:
		return false
	act("build list preview: " + where)
	if where == "menu":
		m.hud.open_panel("build")
		return true
	for i in Game.s.rooms.size():
		if Game.is_slot_unlocked(i) and str(Game.s.rooms[i].type) == "empty" and not Game.is_constructing(i):
			m.open_closeup(i)
			return true
	return false


func set_hull(frac: float) -> void:
	Game.s.hull = Game.hull_max() * frac
	act("hull %d%%" % int(frac * 100))


## MV-250: drop the hull just under a warning line (1 = warn, 2 = danger, 3 = critical) so that stage's alert fires;
## 0 = full hull (clears the warning)
func hull_warning_preview(stage: int) -> void:
	set_hull(1.0 if stage <= 0 else maxf(0.01, HullAlert.line(stage) - 0.01))


# ------------------------------------------------------------------ engine bay (v4.6)
## the engine_bay Features switch for this tester (MV-40): off = stock diesel, no heat / wear / rests / jobs
## MV-766: new engine art in the engine menu (switch engine_art_v2); open the engine room to see it
func engine_art_v2(on: bool) -> void:
	feature_set("engine_art_v2", on)
	EngineBay._changed()


func engine_bay_switch(v: bool) -> void:
	feature_set("engine_bay", v)
	EngineBay._changed()


## MV-388: the vehicle_detail switch for this tester (leaf springs over the road wheels)
func vehicle_detail_switch(v: bool) -> void:
	feature_set("vehicle_detail", v)


## MV-565: exterior-mod motion toggle and real rendering hooks without combat/resource changes.
func exterior_mod_switch(v: bool) -> void:
	feature_set("exterior_mod_ambience", v)


func exterior_mod_preview(what: String) -> bool:
	act("exterior mod preview " + what)
	var v = get_tree().get_first_node_in_group("vehicle_fx")
	return v != null and v.mod_motion.preview(what)


## MV-566: the mod_detail_fine switch (finer exterior mod art; off = the old sprites)
func mod_detail_fine_switch(v: bool) -> void:
	feature_set("mod_detail_fine", v)


## MV-462: the cozy_roof switch (new water tank, dish, planter trays and rest-deck art; off = the old roof)
func cozy_roof_switch(v: bool) -> void:
	feature_set("cozy_roof", v)


## MV-462: show the roof rest deck at level 0..3 (0 = removed) to preview its art; a tester tool, no cost
func roof_deck_preview(lv: int) -> void:
	if not Game.s.has("mods"):
		Game.s["mods"] = {}
	Game.s.mods["roof_deck"] = clampi(lv, 0, int(Mods.MODS.roof_deck.max))
	act("roof deck preview Lv%d" % lv)
	Mods.mods_changed.emit()
	Game.resources_changed.emit()


## MV-519: the driver_cab switch (Viktor's small moves in the driving cab; the seated driver art stays)
func driver_cab_switch(v: bool) -> void:
	feature_set("driver_cab", v)


## MV-519: one driver move now: "blink", "lamp" (dash indicator flicker) or "wheel" (hand nudges the wheel)
func driver_cab_preview(kind: String) -> bool:
	var v = get_tree().get_first_node_in_group("vehicle_fx")
	act("driver cab " + kind)
	return v != null and v.driver_act(kind)


## MV-388: the vehicle_ambience switch (engine-room fan / hose / hot vent) and one hot-vent wisp now
func vehicle_ambience_switch(v: bool) -> void:
	feature_set("vehicle_ambience", v)


## MV-388 phase 3: one exhaust puff / roof drip / mudflap flutter now (drips need rain or a storm)
func vehicle_fx_preview(what: String) -> void:
	act("vehicle fx preview " + what)
	get_tree().call_group("vehicle_fx", what + "_now")


func vent_preview() -> void:
	act("engine vent preview")
	get_tree().call_group("cab_view", "vent_now")


func engine_set(key: String, v: float) -> void:
	var e := EngineBay.st()
	e[key] = v
	act("engine %s %d" % [key, int(v)])
	EngineBay._changed()


## one of every engine base into the stash (rare, ilvl 20)
func engines_all() -> void:
	for id in Loot.BASES:
		if str(Loot.BASES[id].get("slot", "")) == "engine":
			Loot.add_to_stash(Loot.roll_item("engine", 20, 2, id))
	act("engines all")
	Game.gear_changed.emit()


func engine_breakdown() -> void:
	EngineBay.st().cond = minf(EngineBay.cond(), EngineBay.BREAK_BELOW - 5.0)
	Game.s.stall = 45.0
	act("engine breakdown")
	EngineBay._changed()


func engine_rest(on: bool) -> void:
	EngineBay.st().resting = on
	EngineBay.st().rest_hold = false
	act("engine rest %s" % on)
	EngineBay._changed()


func engine_finish_job() -> void:
	var j: Dictionary = EngineBay.st().get("job", {})
	if not j.is_empty():
		j.left = 0.0
		EngineBay._tick_job(0.0, false)
	act("engine job done")


func mods_all(maxed: bool) -> void:
	if not Game.s.has("mods"):
		Game.s["mods"] = {}
	for id in Mods.MODS:
		Game.s.mods[id] = int(Mods.MODS[id].max) if maxed else 0
	act("mods " + ("max" if maxed else "none"))
	Mods.mods_changed.emit()
	Game.resources_changed.emit()


func rooms_fill() -> void:
	var types := []
	for k in Data.ROOMS:
		if not k in ["engine", "empty", "locked", "annex"]:
			types.append(k)
	var i := 0
	for slot in Game.s.rooms.size():
		if Game.is_slot_unlocked(slot) and Game.s.rooms[slot].type == "empty":
			Game.s.rooms[slot] = {"type": types[i % types.size()], "level": 1, "job": {}}
			i += 1
	act("fill rooms")
	Game.rooms_changed.emit()


# ------------------------------------------------------------------ MV-429 room expansion
## put an expansion room (finished, level 1) in the first empty slot; returns the slot or -1
func rx_build(t: String) -> int:
	if not RoomX.is_rx(t):
		return -1
	for slot in Game.s.rooms.size():
		if Game.is_slot_unlocked(slot) and str(Game.s.rooms[slot].type) == "empty" and not Game.is_annex(slot):
			Game.s.rooms[slot] = {"type": t, "level": 1, "job": {}}
			act("rx build %s" % t, {"slot": slot})
			Game.rooms_changed.emit()
			return slot
	Game.toast.emit("ไม่มีช่องว่างให้สร้าง", "warn")
	return -1


## every running expansion job finishes now (still waits to be claimed)
func rx_finish_jobs() -> void:
	for k in RoomX.jobs():
		RoomX.jobs()[k].left = 0.0
	act("rx finish jobs", {"n": RoomX.jobs().size()})


func rx_drop_jobs() -> void:
	for k in RoomX.jobs().keys():
		RoomX.drop(int(RoomX.jobs()[k].id), "god")
	act("rx drop jobs")


## every room animation: "" = live, "rest" = hold the rest frame, "active" = play as if the room were busy;
## read-only for the save (not cheated)
func rx_anim_preview(mode: String) -> void:
	RoomAnim.preview = mode
	RoomAnim.paused_preview = false
	Trace.rec("god", "rx anim preview %s" % mode)


## stop every room animation's clock and move them all one frame (read-only, not cheated)
func rx_anim_step() -> void:
	RoomAnim.paused_preview = true
	for a in get_tree().get_nodes_in_group("room_anim"):
		a.frame_step()
	Trace.rec("god", "rx anim step")


## MV-430 Saloon: seat up to two crew who can eat now at the first Saloon (one is built if there is none) and start a
## supper; food / water are topped up to pay for it. Returns the job ({} = couldn't).
func saloon_supper() -> Dictionary:
	var slot := -1
	for i in Game.s.rooms.size():
		if str(Game.s.rooms[i].type) == Saloon.TYPE and not Game.is_constructing(i) and RoomX.job_in(i).is_empty():
			slot = i
			break
	if slot < 0:
		slot = rx_build(Saloon.TYPE)
	if slot < 0:
		return {}
	var ids := []
	for d in Game.s.dwellers:
		if ids.size() < 2 and Saloon.diner_block(d) == "":
			ids.append(int(d.id))
	for k in Saloon.cost():
		Game.s.res[k] = maxf(float(Game.s.res[k]), float(Saloon.cost()[k]) + 1.0)
	act("saloon supper", {"slot": slot, "n": ids.size()})
	return Saloon.start(slot, ids)


## MV-716 rear gunner post: make sure one exists (the default rear slot first, else any empty slot), put up to two of
## the crew with the best AGI on its gun and send a few of this biome's mobs so they fire. Returns the room's slot.
func gunner_demo(mobs: int = 4) -> int:
	var slot := -1
	for i in Game.s.rooms.size():
		if str(Game.s.rooms[i].type) == RearGunner.TYPE and not Game.is_site(i):
			slot = i
			break
	if slot < 0 and Game.s.rooms.size() > RearGunner.DEFAULT_SLOT and str(Game.s.rooms[RearGunner.DEFAULT_SLOT].type) == "empty":
		Game.s.rooms[RearGunner.DEFAULT_SLOT] = {"type": RearGunner.TYPE, "level": 1, "job": {}, "build": {}}
		slot = RearGunner.DEFAULT_SLOT
	if slot < 0:
		for i in Game.s.rooms.size():     # MV-727: a gunner room only goes into a rear slot
			if Game.is_slot_unlocked(i) and str(Game.s.rooms[i].type) == "empty" and RearGunner.build_block(i) == "":
				Game.s.rooms[i] = {"type": RearGunner.TYPE, "level": 1, "job": {}, "build": {}}
				slot = i
				break
	if slot < 0:
		Game.toast.emit("ไม่มีช่องท้ายรถว่าง", "warn")
		return -1
	var pool := (Game.s.dwellers as Array).filter(func(d): return not Game.is_away(d) and Game.squad_role(d) < 0 and int(d.room) != slot)
	pool.sort_custom(func(a, b): return float(a.agi) > float(b.agi))
	var need := maxi(0, (RearGunner.roles_open() if RearGunner.squad_on() else 2) - RearGunner.gunners(slot).size())
	for d in pool.slice(0, need):
		Game.assign(d, slot)
	Game.rooms_changed.emit()
	if mobs > 0:
		var ids: Array = Combat.BIOME_MOBS.get(Combat.biome_id(), Combat.BIOME_MOBS.industrial)
		var q := []
		for i in mobs:
			q.append({"t": 0.2 + i * 0.6, "mob": ids[i % ids.size()], "lvl": Combat.enemy_level(), "no_mutate": true})
		Combat.debug_spawn(q, false)
	act("gunner demo", {"slot": slot, "gunners": RearGunner.gunners(slot).size(), "mobs": mobs})
	return slot


## MV-727: the room squad at full strength: gunner room Lv3 (built in a rear slot if missing) + gunner, loader, spotter
## picked by stats. Returns how many squad slots are filled.
func room_squad_full() -> int:
	feature_set("room_squad", true)
	var slot := RearGunner.post()
	if slot < 0:
		slot = gunner_demo(0)
	if slot < 0:
		return 0
	Game.s.rooms[slot].level = 3
	Game.s.rooms[slot].build = {}
	Game.s.vault_level = maxi(int(Game.s.vault_level), 2)      # the spotter slot opens at Mobile Vault Lv2
	Game.rooms_changed.emit()
	for i in 3:
		if int(Game.s.squad[i]) >= 0:
			continue
		var best := {}
		for d in Game.s.dwellers:
			if Game.is_away(d) or Game.squad_role(d) >= 0 or Crew.refuses(d):
				continue
			if best.is_empty() or Combat.role_fit(d, i) > Combat.role_fit(best, i):
				best = d
		if not best.is_empty():
			Game.set_squad(i, int(best.id))
	var n := 0
	for did in Game.s.squad:
		n += 1 if int(did) >= 0 else 0
	act("room squad full", {"slot": slot, "squad": Game.s.squad, "dps": Combat.squad_dps()})
	return n


## MV-727: flip between the room squad and the old roof squad (null = back to the config)
func room_squad_toggle() -> void:
	feature_set("room_squad", not Features.on("room_squad"))
	Combat.rebuild_heroes()
	Game.squad_changed.emit()
	Game.rooms_changed.emit()


## level the first rear gunner post up by one (1..3), done at once
func gunner_level_up() -> void:
	for i in Game.s.rooms.size():
		if str(Game.s.rooms[i].type) == RearGunner.TYPE:
			Game.s.rooms[i].level = mini(3, int(Game.s.rooms[i].level) + 1)
			Game.s.rooms[i].build = {}
			Game.rooms_changed.emit()
			act("gunner level", {"slot": i, "level": int(Game.s.rooms[i].level)})
			return


## every crew member may sit down to supper again right away
func saloon_clear_cd() -> void:
	(Saloon.st().cd as Dictionary).clear()
	act("saloon clear cooldowns")


## claim every finished supper (happiness, bond and the conversation)
func saloon_claim_all() -> void:
	for k in RoomX.jobs().keys():
		var j: Dictionary = RoomX.jobs()[k]
		if str(j.kind) == Saloon.KIND and bool(j.done):
			Saloon.claim(int(j.id))
	act("saloon claim all")


# ------------------------------------------------------------------ MV-473 equipment slots
## every gear tile's light: "" = follow the switches, "base" / "neon" / "aura" / "still" (read-only, not cheated)
func gear_preview(mode: String) -> void:
	GearFx.preview = mode
	GearFx.paused_preview = false
	Trace.rec("god", "gear preview %s" % mode)


## hold every light and move it one phase (read-only)
func gear_step() -> void:
	GearFx.frame_step()
	Trace.rec("god", "gear step %d" % GearFx.current_phase())


## a preview item that isn't in the stash (no uid used): rarity r in a slot, with +N and lock for showing the badges
func gear_sample(r: int, slot: String, plus: int = 0, lock: bool = false) -> Dictionary:
	var base := ""
	for k in Loot.BASES:
		if str(Loot.BASES[k].slot) == slot:
			base = str(k)
			break
	return {"uid": -1, "base": base, "slot": slot, "rar": r, "ilvl": 5 + r * 4, "plus": plus, "aff": [], "lock": lock}


# ------------------------------------------------------------------ MV-767 gear sets + 64 px frame
## the 64 px Vault hatch frame on / off for this session (switch gear_frame64)
func gear_frame64(on: bool) -> void:
	act("gear frame64 %s" % ("on" if on else "off"))
	Features.set_override("features", "gear_frame64", on)
	Features.changed.emit()


## MV-773: the simple option B frame / the Vault hatch for this session (switch gear_frame_simple)
func gear_frame_simple(on: bool) -> void:
	act("gear frame simple %s" % ("on" if on else "off"))
	Features.set_override("features", "gear_frame_simple", on)
	Features.changed.emit()


## put the 4 pieces of a set (rarity rar) in the stash
func gear_set_give(set_id: String, rar: int = 2) -> Array:
	act("gear set give %s" % set_id)
	var out := []
	if not GearSets.SETS.has(set_id):
		return out
	for slot in GearSets.SETS[set_id].slots:
		var it := Loot.roll_item(slot, maxi(1, Combat.enemy_level()), clampi(rar, 0, 5), GearSets.base_id(set_id, slot))
		Loot.stash().append(it)
		out.append(it)
	Game.gear_changed.emit()
	return out


## dress the squad lead (or the first crew member) in n pieces of a set, so its 2/3/4-piece bonuses show
func gear_set_wear(set_id: String, n: int = 4) -> Dictionary:
	act("gear set wear %s %d" % [set_id, n])
	var d := squad_lead()
	if d.is_empty() or not GearSets.SETS.has(set_id):
		return d
	var slots: Array = GearSets.SETS[set_id].slots
	for i in mini(n, slots.size()):
		var it := Loot.roll_item(slots[i], maxi(1, Combat.enemy_level()), 2, GearSets.base_id(set_id, slots[i]))
		Loot.stash().append(it)
		Loot.equip_from_stash(int(it.uid), d)
	Game.gear_changed.emit()
	return d


## +craft cost set parts of a set
func gear_set_parts(set_id: String) -> void:
	act("gear set parts %s" % set_id)
	GearSets.parts()[set_id] = GearSets.parts_of(set_id) + GearSets.craft_cost()
	Game.resources_changed.emit()


## the next drop of every source is a set piece (pity full)
func gear_set_pity() -> void:
	act("gear set pity")
	for sid in GearSets.ORDER:
		GearSets.pity()[sid] = int(Features.num("sets.pity", GearSets.PITY))


func squad_lead() -> Dictionary:
	for did in Game.s.get("squad", []):
		if int(did) >= 0 and not Game.dweller_by_id(int(did)).is_empty():
			return Game.dweller_by_id(int(did))
	return Game.s.dwellers[0] if not Game.s.get("dwellers", []).is_empty() else {}


## Raider Hunter 4 + Tinker 2 on the squad lead, then open the item detail of a worn hunter piece (set panel)
func gear_set_demo() -> void:
	act("gear set demo")
	var d := gear_set_wear("hunter", 4)
	if d.is_empty():
		return
	var tk: Array = GearSets.SETS.tinker.slots
	for slot in ["armor", "backpack"]:
		if tk.has(slot):
			var it := Loot.roll_item(slot, maxi(1, Combat.enemy_level()), 3, GearSets.base_id("tinker", slot))
			Loot.stash().append(it)
			Loot.equip_from_stash(int(it.uid), d)
	Game.gear_changed.emit()
	var hud = get_tree().current_scene.get("hud") if get_tree().current_scene else null
	if hud == null:
		return
	for k in hud.panels:
		if k != "inventory" and hud.panels[k].is_open:
			hud.panels[k].close()
	var inv: LootPanel = hud.panels.inventory
	inv.open_equipped(Loot.equipped_on(d, "weapon"), int(d.id))


# ------------------------------------------------------------------ MV-554 multi-salvage
## put 8 low-rarity items (one locked) in the stash and open the loot window in select mode with three ticked
func multi_salvage_demo() -> void:
	act("multi salvage demo")
	var hud = get_tree().current_scene.get("hud") if get_tree().current_scene else null
	if hud == null:
		return
	var lvl := maxi(1, int(Game.s.combat.get("wave", 1)) / 2)
	var made: Array = []
	for i in 8:
		var it := Loot.roll_random(lvl, 0.0, 0, 0.3, false)
		it.rar = mini(int(it.rar), 2)
		it.lock = i == 7
		if Loot.add_to_stash(it):
			made.append(it)
	for k in hud.panels:
		if k != "inventory" and hud.panels[k].is_open:
			hud.panels[k].close()
	var inv: LootPanel = hud.panels.inventory
	hud.open_panel("inventory")
	inv.tab = "gear"
	inv.filter = "all"
	inv.salvage_pick = true
	inv.salvage_sel = {}
	for it in made.slice(0, 3):
		inv.salvage_sel[int(it.uid)] = true
	inv.refresh()


# ------------------------------------------------------------------ MV-552 item detail stat table
## open the loot window on a stash weapon next to the squad lead's weapon, so the +/- column has something to show;
## gives an epic weapon (and a common one to hold) when there is none
func gear_detail_demo() -> void:
	act("gear detail demo")
	var hud = get_tree().current_scene.get("hud") if get_tree().current_scene else null
	if hud == null or Game.s.dwellers.is_empty():
		return
	var d: Dictionary = Game.s.dwellers[0]
	for did in Game.s.squad:
		if int(did) >= 0 and not Game.dweller_by_id(int(did)).is_empty():
			d = Game.dweller_by_id(int(did))
			break
	var lvl := maxi(1, int(Game.s.combat.get("wave", 1)) / 2)
	if Loot.equipped_on(d, "weapon").is_empty():
		var held := Loot.roll_item("weapon", lvl, 0)
		Loot.add_to_stash(held)
		Loot.equip_from_stash(int(held.uid), d)
	var pick := {}
	for it in Loot.stash():
		if it.slot == "weapon" and (pick.is_empty() or Loot.power_score(it) > Loot.power_score(pick)):
			pick = it
	if pick.is_empty():
		pick = Loot.roll_item("weapon", lvl + 2, 3)
		Loot.add_to_stash(pick)
	for k in hud.panels:
		if k != "inventory" and hud.panels[k].is_open:
			hud.panels[k].close()
	var inv: LootPanel = hud.panels.inventory
	inv.open_pick("weapon", int(d.id))
	inv.detail_uid = int(pick.uid)
	inv.refresh()


# ------------------------------------------------------------------ MV-483 / MV-497 trait cards
## MV-497: show the trait tiers or the untiered fallback (session override of the trait_tiers switch, read-only)
func trait_tiers(on: bool) -> void:
	Features.set_override("features", "trait_tiers", on)
	Trace.rec("god", "trait tiers %s" % ("on" if on else "off"))


# ------------------------------------------------------------------ MV-500 / MV-129 seeded world map
## a brand-new world for this run from a random seed (GOD only: in play a world is made once per run / lap)
func world_new(seed_text: String = "") -> void:
	var w := WorldMap.create(seed_text if seed_text != "" else WorldMap.random_seed())
	act("world new", {"seed": w.seed})


## MV-514: turn this run into an old (pre-map) save and migrate it: no world, the vehicle in biome b on the old road.
## kind: "mid" (half-way through the biome), "checkpoint" (at its end), "site" (parked at its first landmark),
## "done" (its first landmark already explored), "lap" (the same, one lap further). Returns what reconcile() did.
func world_legacy(kind: String, b: int) -> String:
	b = clampi(b, 0, Data.BIOMES.size() - 1)
	Game.s.erase("world")
	Game.s.biome = b
	Game.s["at_site"] = ""
	var start := Data.biome_start_km(b)
	var length := float(Data.biome(b).length)
	Game.s.km = start + length * 0.5
	var first: String = Expedition.biome_sites(b)[0] if not Expedition.biome_sites(b).is_empty() else ""
	match kind:
		"checkpoint":
			Game.s.km = start + length
		"site":
			if first != "":
				Game.s.km = Expedition.site_km(first)
				Game.s["at_site"] = first
		"done":
			if first != "":
				Expedition.mark_done(first)
		"lap":
			Game.s.lap = int(Game.s.lap) + 1
	var did := WorldMap.reconcile() if WorldMap.on() else "switch off"
	act("world legacy %s biome %d" % [kind, b], {"did": did, "at": WorldMap.world().get("at", "")})
	Game.travel_changed.emit()
	return did


## MV-514: run the migration again ("" = nothing to change: running it twice is a no-op)
func world_reconcile() -> String:
	var did := WorldMap.reconcile()
	act("world reconcile", {"did": did})
	Game.toast.emit("ย้ายเซฟ: %s" % (did if did != "" else "ตรงกันแล้ว ไม่มีอะไรเปลี่ยน"), "info")
	return did


## MV-130: drive the world map. dest = a stop id, "next" = the nearest landmark not done yet, "exit" = the world exit
func world_drive(dest: String) -> bool:
	if dest == "next":
		dest = ""
		var best := INF
		for n in WorldMap.world().get("nodes", []):
			if n.has("site") and not Expedition.is_done(str(n.site)):
				var rt := WorldMap.route(WorldMap.here(), str(n.id), int(Game.s.vault_level))
				if not rt.is_empty() and float(rt.km) < best and str(n.id) != WorldMap.here():
					best = float(rt.km)
					dest = str(n.id)
	elif dest == "exit":
		dest = "world_exit"
	var ok := dest != "" and WorldMap.drive_to(dest)
	Trace.rec("god", "world drive %s" % dest, {"ok": ok})
	if not ok:
		Game.toast.emit("ไปไม่ได้: %s" % (WorldMap.drive_block(dest) if dest != "" else "ไม่มีแลนด์มาร์กที่ยังไม่ไป"), "warn")
	return ok


## jump to just before the end of the current road (the next step arrives)
func world_finish_road() -> void:
	var t := WorldMap.trip()
	if t.is_empty():
		return
	t.prog = maxf(0.0, float(WorldMap.edge(str(t.edges[int(t.i)])).km) - 0.01)
	act("world finish road")


## MV-542: the reported case: drive to the nearest reachable stop, then the real "while you were away" catch-up
## (Game._offline_progress) long enough to arrive; the vehicle should say it arrived and Go should open the map
func world_arrive_offline() -> String:
	if not WorldMap.usable():
		return "map off"
	var here := WorldMap.here()
	var best := ""
	var best_km := INF
	for n in WorldMap.world().nodes:
		var id := str(n.id)
		if id == here or str(n.type) == "exit":
			continue
		var rt := WorldMap.route(here, id, int(Game.s.vault_level))
		if not rt.is_empty() and float(rt.km) < best_km:
			best_km = float(rt.km)
			best = id
	if best == "" or not WorldMap.drive_to(best):
		return "no destination"
	Game.s.traveling = true
	var report := Game._offline_progress(1800.0)
	act("world arrive offline at %s (%.1f km)" % [best, best_km])
	Game.travel_changed.emit()
	if Features.on("offline_summary"):
		Game.offline_summary_ready.emit(report)
	return best


## drive offline for this many minutes (the real offline catch-up step), to watch arrivals and blockers
func world_offline(minutes: float) -> void:
	var left := minutes * 60.0
	while left > 0.0:
		Game._simulate(minf(60.0, left), true)
		left -= 60.0
	act("world offline %d min" % int(minutes))
	Game.travel_changed.emit()


## MV-515: open the world map screen on a known test world (turns the switch on for this tester; GOD only)
func world_screen(seed_text: String = "TEST-515") -> void:
	Features.set_override("features", "seeded_world_map", true)
	if WorldMap.world().is_empty() or str(WorldMap.world().seed) != seed_text:
		WorldMap.create(seed_text)
	act("world screen %s" % seed_text)
	var hud = get_tree().current_scene.get("hud") if get_tree().current_scene else null
	if hud:
		hud.open_panel("map")


## MV-556: the detailed world map look on / off and its prop density (< 0 = keep), then show the map
func world_map_look(detail: bool, props: float = -1.0) -> void:
	Features.set_override("features", "world_map_detail", detail)
	if props >= 0.0:
		Features.set_override("tune", "world_map.props", props)
	act("world map look", {"detail": detail, "props": Features.num("world_map.props", 0.7)})
	world_screen(str(WorldMap.world().get("seed", "TEST-515")) if not WorldMap.world().is_empty() else "TEST-515")


func world_cancel() -> void:
	WorldMap.cancel_trip()
	Trace.rec("god", "world cancel trip")


# ------------------------------------------------------------------ MV-546 blueprint caches on the world map
## put a cache on the map now (ignores the km count and the per-lap cap; replaces an unclaimed one)
func bpcache_spawn() -> String:
	if not WorldMap.caches_on():
		Game.toast.emit("กล่องพิมพ์เขียวปิดอยู่ (ต้องเปิดแผนที่โลก + map_blueprint_caches)", "warn")
		return ""
	WorldMap.cache_state().at = ""
	WorldMap.spawn_cache()
	act("bpcache spawn", {"at": WorldMap.cache_at()})
	return WorldMap.cache_at()


## drive to the cache (the normal route)
func bpcache_drive() -> bool:
	var at := WorldMap.cache_at()
	var ok := at != "" and WorldMap.drive_to(at)
	if ok and not Game.s.traveling:
		Game.set_traveling(true)
	Trace.rec("god", "bpcache drive %s" % at, {"ok": ok})
	return ok


## the blueprints a cache can give now, with their weights (read-only)
func bpcache_pool() -> String:
	var pool := WorldMap.cache_pool()
	var parts := []
	for bp in pool:
		parts.append("%s ×%d" % [str(Mods.BLUEPRINT_TH.get(bp, bp)), int(pool[bp])])
	var txt := ", ".join(parts) if not parts.is_empty() else "ครบแล้ว: กล่องถัดไปเป็นกล่องเสบียง"
	Game.toast.emit("กล่องพิมพ์เขียวให้ได้: " + txt, "info")
	return txt


## remove the cache and reset this world's counters (the next one comes after bpcache.first_km again)
func bpcache_clear() -> void:
	var st := WorldMap.cache_state()
	if st.is_empty():
		return
	st.merge({"n": 0, "km": 0.0, "rolls": 0, "at": ""}, true)
	act("bpcache clear")
	WorldMap.world_changed.emit()


## regenerate from the saved seed and compare with the saved graph (nothing is replaced); read-only, not cheated
func world_verify() -> bool:
	var w := WorldMap.world()
	if w.is_empty():
		return false
	var again := WorldMap.generate(str(w.seed), int(w.lap))
	# both through JSON first: a loaded save holds floats (84.0) where a fresh world holds ints (84)
	var norm := func(x): return JSON.stringify(JSON.parse_string(JSON.stringify(x)))
	var same: bool = norm.call(again.nodes) == norm.call(w.nodes) and norm.call(again.edges) == norm.call(w.edges)
	Trace.rec("god", "world verify", {"seed": w.seed, "same": same})
	Game.toast.emit("seed %s สร้างซ้ำได้โลกเดิม" % w.seed if same else "seed %s สร้างซ้ำแล้วไม่ตรง!" % w.seed, "info" if same else "warn")
	return same


func finish_construction() -> void:
	for slot in Game.s.rooms.size():
		if Game.is_constructing(slot):
			Game._finish_build(slot, false)
	act("finish construction")


# ------------------------------------------------------------------ MV-711 v3 rooms + crew
## open the v3 interior (switch rooms_v3 turned on), scrolled to `slot` when given; false when the HUD isn't up
func rooms_v3_open(slot: int = -1) -> bool:
	feature_set("rooms_v3", true)
	var hud = get_tree().current_scene.get("hud") if get_tree().current_scene else null
	if hud == null:
		return false
	act("rooms v3 open", {"slot": slot})
	return hud.open_interior(slot)


## MV-715: the first vehicle (van) with `n` floors (1-5: the van starts with 1 and gets one at each Vault floor
## level, 5 = beyond its ladder, for the art; switch five_floors on), the ambulance shell switch on, then the v3 interior opens; returns the floors it has now
func ambulance_v3_preview(n: int) -> int:
	feature_set("ambulance_v3", true)
	_van_floors(n)
	act("ambulance v3 preview", {"floors": Game.floors()})
	_vehicle_changed()
	rooms_v3_open()
	return Game.floors()


## MV-715 world v2 phase 1: the van in the world as the ambulance with v3 rooms + crew, `n` floors (2-5); returns floors
func world_v2_preview(n: int) -> int:
	feature_set("world_v2", true)
	_van_floors(n)
	act("world v2 preview", {"floors": Game.floors()})
	_vehicle_changed()
	return Game.floors()


## MV-737: the ambulance with `n` pups (up to Data.MAX_TRAILERS) behind it on the road (world v2, switch ambulance_pup on); `interior` also
## opens the v3 interior. Returns how many trailers it has now.
func ambulance_pup_preview(n: int, interior: bool = false) -> int:
	feature_set("ambulance_v3", true)
	feature_set("world_v2", true)
	feature_set("ambulance_pup", true)
	if Game.tier() != "van":
		set_tier("van")
	_van_floors(maxi(Game.floors(), 1))
	set_trailers(clampi(n, 1, Data.MAX_TRAILERS))
	act("ambulance pup preview", {"trailers": Game.trailers()})
	_vehicle_changed()
	if interior:
		rooms_v3_open()
	return Game.trailers()


## MV-726 vehicle micro animations on the world v2 ambulance (switch vehicle_anim): "drive" (cruise speed),
## "fast", "brake" (slow down to a stop), "park" (engine off), "beacon" (raid light bar on/off), "bump" (one road
## bump: the tyres hop front to rear). Returns false when the ambulance animation is not up.
func vehicle_anim(mode: String) -> bool:
	var v: Vehicle = get_tree().get_first_node_in_group("vehicle_fx")
	if v == null:
		return false
	if not v.amb_on:
		feature_set("vehicle_anim", true)
		world_v2_preview(maxi(2, Game.floors()))
	if not v.amb_on:
		return false
	match mode:
		"drive":
			v.debug_speed = 1.0
		"fast":
			v.debug_speed = 1.8
		"brake":
			v.debug_speed = 0.0
		"park":
			v.debug_speed = -1.0
		"beacon":
			v.amb.force_beacon = not v.amb.force_beacon
		"bump":
			v.amb.bump(maxf(v._speed, 0.5) * AmbulanceMotion.ROAD_PX)
	act("vehicle anim", {"mode": mode})
	return true


func _van_floors(n: int) -> void:
	set_tier("van")
	Features.set_override("features", "five_floors", true)
	n = clampi(n, 1, Data.BODY_FLOORS)
	for lv in range(1, Data.MAX_VAULT_LEVEL + 1):
		if Game.floors_at(lv) >= n or lv == Data.MAX_VAULT_LEVEL:
			Game.s.vault_level = lv
			break
	var old_main := Game.main_slots()
	Game.s.body_slots = Data.ROOMS_PER_FLOOR * n      # 5 floors is past the van's own ladder (1 + 3 Vault floors)
	Game.relayout_body(old_main, Game.main_slots())


## MV-721: switch road_train on and drive the road train now (old rig slot); returns the tier in play
func road_train_preview() -> String:
	feature_set("road_train", true)
	set_tier("rig")
	Game.ensure_min_trailers()          # MV-753: already on the rig before the switch was on
	act("road train preview", {"tier": Game.tier()})
	_vehicle_changed()
	return Game.tier()


## MV-721: the road train on the road (world v2) with n body decks (2 or 3); returns the decks it got
func road_train_world(n: int) -> int:
	feature_set("road_train", true)
	feature_set("world_v2", true)
	set_tier("rig")
	Features.set_override("features", "five_floors", true)
	for lv in range(1, Data.MAX_VAULT_LEVEL + 1):
		if Game.floors_at(lv) >= clampi(n, 2, 3) or lv == Data.MAX_VAULT_LEVEL:
			Game.s.vault_level = lv
			break
	Game.fit_body()       # the body follows the Vault level, down as well as up
	act("road train world", {"floors": Game.floors()})
	_vehicle_changed()
	return Game.floors()


## MV-753: switch rt_start_trailer (the road train comes with its trailer) on/off; on a road train with no trailer the
## free one is hitched at once. Returns the trailers now.
func rt_start_trailer(on: bool) -> int:
	feature_set("rt_start_trailer", on)
	Game.ensure_min_trailers()
	act("road train start trailer", {"on": on, "trailers": Game.trailers()})
	_vehicle_changed()
	return Game.trailers()


## MV-740: the road train on the road (its decks now, else 2) with its micro animations; mode as vehicle_anim
## ("drive", "fast", "brake" = stop: the landing legs crank down, "park", "bump", "beacon")
func road_train_anim(mode := "drive") -> bool:
	feature_set("vehicle_anim", true)
	road_train_world(Game.floors() if Game.tier() == "rig" else 2)
	var v: Vehicle = get_tree().get_first_node_in_group("vehicle_fx")
	if v == null or not v.amb_on or not v.v2_rt():
		return false
	return vehicle_anim(mode)


## MV-736: switch decker on and drive the Decker double-decker bus with n decks (2 or 3); on_road = world v2 too.
## Returns the decks it got.
func decker_preview(n: int, on_road := true) -> int:
	feature_set("road_train", true)
	feature_set("decker", true)
	if on_road:
		feature_set("world_v2", true)
	set_tier("bus")
	Features.set_override("features", "five_floors", true)
	for lv in range(1, Data.MAX_VAULT_LEVEL + 1):
		if Game.floors_at(lv) >= clampi(n, 2, 3) or lv == Data.MAX_VAULT_LEVEL:
			Game.s.vault_level = lv
			break
	Game.fit_body()
	act("decker preview", {"floors": Game.floors()})
	_vehicle_changed()
	return Game.floors()


## MV-739: the Decker on the road with its micro animations (switch vehicle_anim): rolling tyres, suspension, lights,
## the flickering "9 DEPOT" sign and tail-pipe puffs; mode as vehicle_anim(). False when they are not up.
func decker_anim(mode := "drive") -> bool:
	feature_set("vehicle_anim", true)
	decker_preview(Game.floors() if Game.tier() == "bus" else 2)
	var v: Vehicle = get_tree().get_first_node_in_group("vehicle_fx")
	if v == null or not v.amb_on or not v.v2_dk():
		return false
	return vehicle_anim(mode)


## MV-744: drive the Decker and put a line on its status sign (kind raid / warn / cheer); "" = a random cheerful line
func decker_sign(text: String = "", kind: String = "cheer") -> bool:
	feature_set("decker_sign", true)
	if not decker_anim("drive"):
		return false
	var v: Vehicle = get_tree().get_first_node_in_group("vehicle_fx")
	if v.amb.tick_text == null:
		return false
	v.amb.sign_say(text if text != "" else DeckerSign.CHEERS[randi() % DeckerSign.CHEERS.size()], kind)
	act("decker sign", {"text": text, "kind": kind})
	return true


## MV-760: drive the Decker (its decks now, else 2) with every exterior mod at art level lv (0 = none, 1-3; a mod with fewer
## levels shows its top one). Solar panels: L1 bare, L2 + shutters, L3 + 4 panels. Returns the parts drawn on the road view.
func decker_mods(lv: int) -> int:
	feature_set("decker_mods", true)
	decker_preview(Game.floors() if Game.tier() == "bus" else 2)
	if not Game.s.has("mods"):
		Game.s["mods"] = {}
	for id in ["spike_ram", "fuel_tanks", "armor_plates", "roof_turret", "rad_shield", "heater"]:
		Game.s.mods[id] = mini(lv, int(Mods.MODS[id].max))
	Game.s.mods["solar_covers"] = 1 if lv >= 2 else 0
	Game.s.solar.panels = 4 if lv >= 3 else maxi(1, mini(int(Game.s.solar.panels), 3))
	act("decker mods", {"level": lv})
	Mods.mods_changed.emit()
	Game.resources_changed.emit()
	var v: Vehicle = get_tree().get_first_node_in_group("vehicle_fx")
	if v == null or v.v2_shell == null:
		return 0
	var root := v.v2_shell.get_node_or_null(ShellMods.NODE)
	return root.get_child_count() if root != null and root.visible else 0


## MV-774: switch mods_v3_only on/off; returns the exterior mods the garage hides on the vehicle driven now
func mods_v3_only(on: bool) -> Array:
	feature_set("mods_v3_only", on)
	var hidden := []
	for id in Mods.MODS:
		if str(Mods.MODS[id].side) == "ext" and not Mods.has_v3_art(id):
			hidden.append(id)
	act("mods v3 only " + ("on" if on else "off"), {"hidden": hidden})
	Mods.mods_changed.emit()
	return hidden


## MV-763: drive Dr. Ren's ambulance (van, world v2) at `n` floors (-1 = its floors now, at least 1) with every approved
## exterior mod at level lv (0 = none, 1-3; rad shield tops out at 2): ram, roof gun, fuel tanks (+ rack), armor, lead,
## heavy suspension, off-road tyres. `interior` also opens the v3 interior. Returns the parts drawn on the road view.
func ambulance_mods(lv: int, n: int = -1, interior: bool = false) -> int:
	feature_set("ambulance_mods", true)
	feature_set("ambulance_v3", true)
	feature_set("world_v2", true)
	if Game.tier() != "van":
		set_tier("van")
	_van_floors(n if n > 0 else maxi(Game.floors(), 1))
	if not Game.s.has("mods"):
		Game.s["mods"] = {}
	for id in ["spike_ram", "roof_turret", "fuel_tanks", "armor_plates", "rad_shield", "suspension", "offroad_wheels"]:
		Game.s.mods[id] = mini(lv, int(Mods.MODS[id].max))
	act("ambulance mods", {"level": lv, "floors": Game.floors()})
	_vehicle_changed()
	Mods.mods_changed.emit()
	Game.resources_changed.emit()
	if interior:
		rooms_v3_open()
	var v: Vehicle = get_tree().get_first_node_in_group("vehicle_fx")
	if v == null or v.v2_shell == null:
		return 0
	var root := v.v2_shell.get_node_or_null(ShellMods.NODE)
	return root.get_child_count() if root != null and root.visible else 0
## MV-762: the road train on the road (its decks now, else 2) with its trailer and every exterior mod at art level lv
## (0 = none, 1-3; a mod with fewer levels shows its top one): ram, cab armour (+ side rail from L2), fuel tanks, solar
## shutters (from L1), lead, heater flue, rear roof turret, heavy suspension, off-road wheels. Returns the parts drawn on the
## shells (suspension and wheels are counted by the autotest on AmbulanceMotion).
func road_train_mods(lv: int) -> int:
	feature_set("road_train_mods", true)
	road_train_world(Game.floors() if Game.tier() == "rig" and Game.floors() >= 2 else 2)
	Game.ensure_min_trailers()
	if not Game.s.has("mods"):
		Game.s["mods"] = {}
	for id in ["spike_ram", "fuel_tanks", "armor_plates", "roof_turret", "rad_shield", "heater", "solar_covers",
			"suspension", "offroad_wheels"]:
		Game.s.mods[id] = mini(lv, int(Mods.MODS[id].max))
	act("road train mods", {"level": lv})
	Mods.mods_changed.emit()
	Game.resources_changed.emit()
	return RoadTrainMods.count(get_tree().get_first_node_in_group("vehicle_fx"))


## MV-744: play the Decker's air horn or raid siren (a preview: changes nothing in the run)
func decker_horn(id: String = "air_horn") -> void:
	sound_preview("sound", id)


## MV-736: the Decker (its decks now, else 2) in the v3 interior
func decker_interior() -> bool:
	decker_preview(Game.floors() if Game.tier() == "bus" else 2, false)
	return rooms_v3_open()


## MV-738 round 3: Bastion 42-B on the road with its micro animations (switch vehicle_anim): tyres, headlamp + beam,
## tail / marker, solar glint, hitch lines; mode as vehicle_anim ("drive", "brake", ...). False when they did not build.
func bastion_anim(mode := "drive") -> bool:
	feature_set("vehicle_anim", true)
	bastion_preview(Game.floors() if Game.tier() == "bastion" else 2)
	var v: Vehicle = get_tree().get_first_node_in_group("vehicle_fx")
	if v == null or not v.amb_on or v.amb.dir != AmbulanceMotion.BS_DIR:
		return false
	return vehicle_anim(mode)


## MV-738: switch bastion on and drive Bastion 42-B with n decks (2 or 3); on_road = world v2 too. Returns the decks.
func bastion_preview(n: int, on_road := true) -> int:
	feature_set("road_train", true)
	feature_set("decker", true)
	feature_set("bastion", true)
	if on_road:
		feature_set("world_v2", true)
	set_tier("bastion")
	Features.set_override("features", "five_floors", true)
	for lv in range(1, Data.MAX_VAULT_LEVEL + 1):
		if Game.floors_at(lv) >= clampi(n, 2, 3) or lv == Data.MAX_VAULT_LEVEL:
			Game.s.vault_level = lv
			break
	Game.fit_body()
	act("bastion preview", {"floors": Game.floors()})
	_vehicle_changed()
	return Game.floors()


## MV-738: Bastion 42-B (its decks now, else 2) in the v3 interior
func bastion_interior() -> bool:
	bastion_preview(Game.floors() if Game.tier() == "bastion" else 2, false)
	return rooms_v3_open()


## MV-768 UI v5 (switch ui_v5): true / false, null = back to the build's value. Lays the HUD out again at once;
## returns whether the v5 layout (dock + room pages + sheets) is up now (it needs a portrait screen)
func ui_v5(v: Variant) -> bool:
	act("ui v5", {"on": v})
	Features.set_override("features", "ui_v5", v)
	var m = get_tree().current_scene
	if m == null or m.get("hud") == null:
		return false
	m.hud._apply_layout()
	return m.hud.v5_active()


## MV-768: turn the v5 room pages by d (+1 = next room); returns the slot on screen, -1 without the pages
func ui_v5_page(d: int) -> int:
	var m = get_tree().current_scene
	if m == null or m.get("hud") == null or m.hud.pager == null or not m.hud.pager.visible:
		return -1
	var p: RoomPager = m.hud.pager
	p.refresh()
	p.go(p.idx + d, false)
	act("ui v5 page", {"step": d, "slot": p.current_slot()})
	return p.current_slot()


## showcase: every unlocked empty cell gets the next room type that has a v3 set, all rooms at level `lv`, then
## the v3 interior opens; returns how many rooms have v3 art now
func rooms_v3_showcase(lv: int) -> int:
	var types: Array = V3Art.room_types().keys()
	types.sort()
	var i := 0
	for slot in Game.s.rooms.size():
		if Game.is_slot_unlocked(slot) and str(Game.s.rooms[slot].type) == "empty" and not Game.is_annex(slot) and slot != Data.ENGINE_SLOT:
			Game.s.rooms[slot] = {"type": types[i % types.size()], "level": 1, "job": {}}
			i += 1
	var n := 0
	for r in Game.s.rooms:
		if str(r.type) != "empty" and str(r.type) != "annex":
			r.level = clampi(lv, 1, Data.ROOM_MAX_LEVEL)
		if V3Art.has_room(str(r.type)):
			n += 1
	act("rooms v3 showcase", {"level": lv, "v3_rooms": n})
	Game.rooms_changed.emit()
	rooms_v3_open()
	return n


## MV-757: the grow room's centre window looks out on biome `biome_i` (switch room_window_bg on): the first unlocked
## room cell becomes a grow room at level `lv`, then the v3 interior opens on it; returns the slot (-1 = none)
func room_window_preview(biome_i: int, lv: int = 1) -> int:
	feature_set("room_window_bg", true)
	feature_set("rooms_v3_review", true)
	goto_biome(biome_i)
	var at := -1
	for slot in Game.s.rooms.size():
		if Game.is_slot_unlocked(slot) and not Game.is_annex(slot) and slot != Data.ENGINE_SLOT and slot != Data.CAB_SLOT:
			Game.s.rooms[slot] = {"type": "hydroponics", "level": clampi(lv, 1, 3), "job": {}}
			at = slot
			break
	act("room window preview", {"biome": biome_i, "level": lv, "slot": at})
	Game.rooms_changed.emit()
	rooms_v3_open(at)
	return at


## MV-757: switch room_window_bg on/off (off = the flat window light the art had)
func room_window_bg(on: bool) -> void:
	feature_set("room_window_bg", on)
	Game.rooms_changed.emit()


# ------------------------------------------------------------------ MV-722 crew portraits v3
## switch crew_portraits_v3 on/off; panels open after this rebuild their portraits
func crew_portraits_v3(on: bool) -> void:
	feature_set("crew_portraits_v3", on)
	Game.dwellers_changed.emit()


## MV-735: switch crew_portrait_moods on/off (portraits follow happiness / morale / HP)
func crew_portrait_moods(on: bool) -> void:
	feature_set("crew_portrait_moods", on)
	Game.dwellers_changed.emit()


## MV-735: switch ren_guide on/off (Dr. Ren's faces as the tutorial / tip guide instead of Sgt. Mark)
func ren_guide(on: bool) -> void:
	feature_set("ren_guide", on)


## MV-735: switch ren_guide_point on/off (Dr. Ren points his hand at the tutorial target, raised finger on tips)
func ren_guide_point(on: bool) -> void:
	feature_set("ren_guide_point", on)


## MV-735: put the whole crew in the state that shows `mood` ("happy" / "stressed" / "injured" / "" = neutral)
## by setting HP and happiness (morale stage cleared), so every portrait can be checked in its panels
func portrait_mood_preview(mood: String) -> void:
	for d in Game.s.dwellers:
		var mx := float(d.max_hp)
		d.mood = ""
		match mood:
			"injured":
				d.hp = maxf(1.0, mx * Features.num("portrait.injured_hp", 0.4) * 0.5)
				d.happy = 60.0
			"stressed":
				d.hp = mx
				d.happy = maxf(0.0, Features.num("portrait.stressed_happy", 30.0) - 10.0)
			"happy":
				d.hp = mx
				d.happy = 100.0
			_:
				d.hp = mx
				d.happy = 60.0
	Trace.rec("god", "portrait mood preview %s" % (mood if mood != "" else "neutral"))
	Game.dwellers_changed.emit()


## MV-735: how many of the crew show each face right now {"": n, "happy": n, ...}
func portrait_mood_counts() -> Dictionary:
	var c := {"": 0, "happy": 0, "stressed": 0, "injured": 0}
	for d in Game.s.dwellers:
		var m := UIKit.portrait_mood(d)
		c[m] = int(c.get(m, 0)) + 1
	return c


## how many of the current crew show a v3 portrait right now
func crew_portraits_v3_count() -> int:
	var n := 0
	for d in Game.s.dwellers:
		if UIKit.portrait_v3(d) != null:
			n += 1
	return n


func rooms_max() -> void:
	for r in Game.s.rooms:
		if r.type != "empty":
			r.level = Data.ROOM_MAX_LEVEL
	act("rooms max level")
	Game.rooms_changed.emit()


## every room lamp (and the cab's) stutters for 2 s: check the lighting / micro animation layer
func lamps_flicker() -> int:
	var n := 0
	for a in get_tree().get_nodes_in_group(RoomAmbience.GROUP):
		(a as RoomAmbience).flicker(2.0)
		n += 1
	act("lamps flicker x%d" % n)
	return n


func blackout(all_rooms: bool) -> void:
	if all_rooms:
		Game.s.res.power = 0.0
	else:
		var built := []
		for slot in Game.s.rooms.size():
			if Game.s.rooms[slot].type != "empty":
				built.append(slot)
		if not built.is_empty():
			Game.s.outage[str(built[randi() % built.size()])] = 60.0
	act("blackout " + ("battery" if all_rooms else "short circuit"))
	Game.rooms_changed.emit()


func hazards(kind: String) -> void:
	match kind:
		"acid": Game.corrode(30.0)
		"solar": Game.damage_solar(0.5)
		"rads":
			for d in Game.s.dwellers:
				d.rads = float(d.rads) + 40.0
		"infect":
			for d in Game.s.dwellers:
				Crew.infect(d, 50.0)
	act("hazard " + kind)
	Game.dwellers_changed.emit()


# ---- crew
func recruit(n: int = 1) -> void:
	for i in n:
		Game.recruit_random()
	act("recruit %d" % n)
	Game.dwellers_changed.emit()


## MV-170: board one of the 20 named crew directly (no random roll; works with the switch off too)
func spawn_roster(id: String) -> Dictionary:
	if not Data.CREW_ROSTER.has(id):
		return {}
	var r: Dictionary = Data.CREW_ROSTER[id]
	var st := {"str": 3, "int": 3, "agi": 3}
	st[r.stat] = 6
	var d := Game._add_dweller({"name": r.name, "variant": "dw_crew_" + id, "str": st.str, "int": st.int, "agi": st.agi,
		"lvl": 1 + int(Game.s.get("lap", 0))})
	act("spawn crew " + id)
	Game.dwellers_changed.emit()
	return d


## every named crew member not on board yet
func spawn_roster_all() -> void:
	for id in Data.CREW_ROSTER:
		var on_board := false
		for d in Game.s.dwellers:
			on_board = on_board or str(d.variant) == "dw_crew_" + str(id)
		if not on_board:
			spawn_roster(str(id))


## MV-778: board one lore character directly (any of LoreCrew.CAST, even with the switch off or already aboard)
func spawn_lore(id: String) -> Dictionary:
	if not LoreCrew.CAST.has(id):
		return {}
	var d := LoreCrew.spawn(id, {"lvl": 1 + int(Game.s.get("lap", 0))})
	act("spawn lore " + id)
	Game.dwellers_changed.emit()
	return d


## MV-778: the next lore character joins the normal way (story order); {} when the cast is complete
func recruit_lore_next() -> Dictionary:
	var d := Game.recruit_random()
	act("recruit lore next: " + (str(d.name) if not d.is_empty() else "cast complete"))
	return d


## MV-778: rename the current crew into the cast again (as an old save gets on load)
func lore_migrate() -> int:
	var n := LoreCrew.migrate(true)
	act("lore migrate: %d renamed" % n)
	return n


## MV-778: Dr. Ren at the start (tune lore_crew.ren_start: 0 guide, 1 sixth crew, 2 replaces Clara; -1 = default)
func lore_ren_start(k: int) -> void:
	Trace.rec("god", "lore ren_start %d" % k)
	Features.set_override("tune", "lore_crew.ren_start", null if k < 0 else k)


## MV-787: run mode (Last Ambulance) for testers: switch it on and open the screen (seed 0 = random)
func run_mode_open(seed_value: int = 0) -> void:
	Trace.rec("god", "run mode open %d" % seed_value)
	if not Features.on("run_mode"):
		Features.set_override("features", "run_mode", true)
	var hud = get_tree().current_scene.get("hud") if get_tree().current_scene else null
	if hud:
		hud.open_run(seed_value)


## MV-787: play the open run to its end with the same bot the autotest uses; returns the finished RunSim
func run_mode_autoplay(seed_value: int = 0) -> RunSim:
	Trace.rec("god", "run mode autoplay %d" % seed_value)
	var hud = get_tree().current_scene.get("hud") if get_tree().current_scene else null
	var r: RunSim = hud.run_panel.run if hud and hud.run_panel.run and not hud.run_panel.run.over and seed_value == 0 else RunSim.new(seed_value)
	var guard := 0
	while r.auto_step() and guard < 3000:
		guard += 1
	if hud:
		hud.run_panel.run = r
		hud.run_panel._sig = ""
	return r


## MV-787: bot balance over n seeds -> {wins, lives, lost} (averages per run)
func run_mode_balance(n: int = 20) -> Dictionary:
	var wins := 0
	var lives := 0
	var lost := 0
	for s in range(1, n + 1):
		var r := RunSim.new(s)
		r.record = false
		var guard := 0
		while r.auto_step() and guard < 3000:
			guard += 1
		wins += 1 if r.won else 0
		lives += r.lives
		lost += r.lost
	return {"n": n, "wins": wins, "lives": float(lives) / n, "lost": float(lost) / n}


## tester override of crew.roster_chance (-1 = back to the default)
func roster_chance(k: float) -> void:
	Trace.rec("god", "roster chance %.2f" % k)
	Features.set_override("tune", "crew.roster_chance", null if k < 0.0 else k)


## a stranger at the door for inspection (grade "rare"/"very_rare", kind "" = random)
func stranger(kind: String = "", grade: String = "rare") -> void:
	if Inspection.queue_candidate("god", grade, kind).is_empty():
		Game.toast.emit("คิวหน้าประตูเต็ม (%d คน) — ล้างคิวก่อน" % Inspection.MAX_QUEUE, "warn")
		return
	act("stranger %s %s" % [grade, kind])
	if not Features.on("strangers"):
		Game.toast.emit("สวิตช์ strangers ปิดอยู่ — คนแปลกหน้าเข้าคิวแต่ไม่โผล่ เปิดในแท็บฟีเจอร์ก่อน", "warn")


func heal_all() -> void:
	for d in Game.s.dwellers:
		d.hp = d.max_hp
		d.rads = 0.0
		d.infection = 0.0
	for h in Combat.heroes:
		if not (h as Dictionary).is_empty():
			h.hp = h.max
			h.alive = true
	act("heal all")
	Game.dwellers_changed.emit()
	Combat.heroes_changed.emit()


func level_up(d: Dictionary, n: int) -> void:
	for i in n:
		Game.give_xp(d, Game.xp_needed(int(d.lvl)) + 1.0, ["str", "int", "agi"][i % 3], true)
	act("level up %s +%d" % [d.name, n])
	Game.dwellers_changed.emit()
	Combat.rebuild_heroes()


func set_happy(d: Dictionary, v: float) -> void:
	d.happy = v
	if v >= 50.0:
		d["strike"] = false
		d["strike_t"] = 0.0
		d["desert_t"] = 0.0
	act("happy %s = %d" % [d.name, int(v)])
	Game.dwellers_changed.emit()


func happy_all(v: float) -> void:
	for d in Game.s.dwellers:
		set_happy(d, v)


func force_strike(d: Dictionary) -> void:
	d.happy = 5.0
	d["strike"] = true
	d["strike_t"] = 90.0
	d["desert_t"] = 0.0
	act("strike " + str(d.name))
	Game.dwellers_changed.emit()
	Game.rooms_changed.emit()


## MV-127 morale v2: put a crew member in a mood stage now ("" = fine, "depressed", "broken"; "leaving" = Broken and
## leaves at the next night)
func mood_force(d: Dictionary, stage: String) -> void:
	if Crew.is_broken(d) and stage != "broken" and stage != "leaving":
		Crew._clear_broken(d, true)
	match stage:
		"":
			d.happy = 75.0
			d["mood"] = ""
			d["strike_t"] = 0.0
		"depressed":
			d.happy = 30.0
			d["mood"] = Crew.MOOD_DEPRESSED
			d["strike_t"] = 0.0
		"broken", "leaving":
			d.happy = 10.0
			if not Crew.is_broken(d):
				Crew._set_broken(d, true)
			if stage == "leaving":
				d["desert_t"] = Features.num("morale.leave_sec", 180.0)
				d["desert_warn"] = true
	act("mood %s = %s" % [d.name, stage])
	Game.dwellers_changed.emit()
	Game.rooms_changed.emit()


## every talk timer and pair cooldown ends now
func talk_reset() -> void:
	for d in Game.s.dwellers:
		d.erase("talk_t")
	if Game.s.get("morale") is Dictionary:
		(Game.s.morale as Dictionary)["talk_cd"] = {}
	act("talk reset")
	Game.rooms_changed.emit()


func desert_now(d: Dictionary) -> void:
	act("desert " + str(d.name))
	Crew.desert(d)


func kill(d: Dictionary) -> void:
	act("kill " + str(d.name))
	Crew.kill(d, "ทดสอบระบบ")
	Game.dwellers_changed.emit()


func add_pet(kind: String, breed: String = "") -> void:
	var names := {"dog": "ข้าวตัง", "cat": "ส้มจี๊ด", "hen": "ไข่ดาว"}
	if not Game.s.has("pets"):
		Game.s["pets"] = []
	var p := {"kind": kind, "name": names.get(kind, kind)}
	# MV-733: each tap gives the next v3 breed of that kind that is not on board yet (dog: mutt, shepherd, terrier ...)
	if breed == "":
		var have := []
		for q in Game.s.pets:
			have.append(PetsV3.breed_of(q))
		for b in PetsV3.breeds(kind):
			if not have.has(b):
				breed = b
				break
	if breed != "":
		p["breed"] = breed
		p["name"] = PET_NAMES.get(breed, p.name)
	Game.s.pets.append(p)
	act("pet " + kind + (" " + breed if breed != "" else ""))
	Game.pets_changed.emit()


## MV-733: names for the GOD pets, one per v3 breed
const PET_NAMES := {"dog_mutt": "ข้าวตัง", "dog_shepherd": "ทองแดง", "dog_terrier": "ขนุน", "cat_ginger": "ส้มจี๊ด",
	"cat_tabby": "ลายเมฆ", "cat_black": "ถ่านไฟ", "hen_brown": "ไข่ดาว", "hen_white": "ไข่ตุ๋น", "rooster": "จ่าเอก"}


## MV-733: one pet of every v3 breed (9) on board, then show them all at once
func pets_v3_all() -> void:
	if not Game.s.has("pets"):
		Game.s["pets"] = []
	var have := []
	for q in Game.s.pets:
		have.append(PetsV3.breed_of(q))
	for b in PetsV3.breeds():
		if not have.has(b):
			Game.s.pets.append({"kind": str(PetsV3.info(b).get("kind", "dog")), "name": PET_NAMES.get(b, b), "breed": b})
	act("pets v3 all")
	PetsV3.hop_all()
	Game.pets_changed.emit()


## MV-733: every pet picks a new room now
func pets_v3_hop() -> void:
	PetsV3.hop_all()
	act("pets v3 hop")


func clear_pets() -> void:
	Game.s.pets = []
	act("clear pets")
	Game.pets_changed.emit()


# ---- combat
func wave_set(w: int) -> void:
	Combat.reset_wave(w)
	act("wave %d" % w)


func force_raid() -> void:
	Threat.force_warning()
	act("force raid")


func threat_set(v: float) -> void:
	Game.s.combat.threat = v
	act("threat %d" % int(v))


func spawn_boss(id: String) -> void:
	var q := {"t": 0.3, "boss": "warlord" if id == "warlord" else "boss", "lvl": Combat.warlord_level() if id == "warlord" else Combat.enemy_level()}
	if id != "warlord":
		q["boss_id"] = id      # "warlord" has no boss_id: _spawn then takes this area's warlord (it used to fall back to the golem)
	Combat.debug_spawn([q], true)
	act("spawn boss " + id)


## MV-550: compare this biome checkpoint under the progression / legacy rules.
func warlord_preview(enabled: bool) -> void:
	feature_set("warlord_progression", enabled)
	spawn_boss("warlord")


func roaming_boss_preview(enabled: bool) -> void:
	feature_set("roaming_boss_balance", enabled)
	spawn_boss(Combat.pick_wave_boss(10) if Combat.new_bosses_only() else "bloat_king")


## MV-772: boss waves with only the 6 new bosses (switch bosses_v2_only) or the old roaming mutant rotation,
## then the next boss wave's boss walks in
func new_bosses_only(enabled: bool) -> void:
	if enabled:
		feature_set("bosses_v2", true)
	feature_set("bosses_v2_only", enabled)
	spawn_boss(Combat.pick_wave_boss(int(Combat.cs().get("wave", 1)) / 10 * 10 + 10))


func spawn_mob(id: String, n: int) -> void:
	var q := []
	for i in n:
		q.append({"t": 0.2 + i * 0.5, "mob": id, "lvl": Combat.enemy_level(), "no_mutate": true})
	Combat.debug_spawn(q, false)
	act("spawn %s x%d" % [id, n])


## MV-387: n elites of this biome's mobs (real enemies, so their entrance plays)
func spawn_elites(n: int) -> void:
	var mobs: Array = Combat.biome_mobs()
	var q := []
	for i in n:
		q.append({"t": 0.2 + i * 0.6, "mob": mobs[i % mobs.size()], "lvl": Combat.enemy_level(), "elite": true, "no_mutate": true})
	Combat.debug_spawn(q, false)
	act("spawn elites x%d" % n)


## MV-517: real enemies at their new size: "normal" / "elite" = one of this biome's mobs, "boss" = this biome's
## boss as a wave boss, "warlord" = the checkpoint warlord, "lineup" = a normal, an elite and the boss side by side
func enemy_size_preview(kind: String) -> void:
	var mobs: Array = Combat.biome_mobs()
	var mob: String = mobs[0]
	for m in mobs:
		if not str(Combat.MOBS[m].sprite).begins_with("dw_"):
			mob = m        # a monster, not a raider from the crew sheet
			break
	var lvl := Combat.enemy_level()
	var q := []
	if kind in ["normal", "lineup"]:
		q.append({"t": 0.2, "mob": mob, "lvl": lvl, "no_mutate": true})
	if kind in ["elite", "lineup"]:
		q.append({"t": 0.9, "mob": mob, "lvl": lvl, "elite": true, "no_mutate": true})
	if kind in ["boss", "lineup"]:
		q.append({"t": 1.6, "boss": "boss", "lvl": lvl})
	if kind == "warlord":
		q.append({"t": 0.3, "boss": "warlord", "lvl": Combat.warlord_level()})
	Combat.debug_spawn(q, kind in ["boss", "warlord", "lineup"])
	act("enemy size preview " + kind)


## MV-714: walk the v2 enemies in: "biome" = this biome's 3 v2 mobs, "all" = all 18 in waves of 3, "elite" = this
## biome's 3 as elites. Turns the enemies_v2 switch on for the run like any other GOD feature toggle.
func enemies_v2_parade(what: String) -> void:
	feature_set("enemies_v2", true)
	var mobs: Array = []
	if what == "all":
		mobs = EnemiesV2.meta().keys()
		mobs.sort()
	else:
		for m in Combat.biome_mobs():
			if not mobs.has(m):
				mobs.append(m)
	var q := []
	for i in mobs.size():
		q.append({"t": 0.2 + i * 0.7, "mob": mobs[i], "lvl": Combat.enemy_level(), "no_mutate": true, "elite": what == "elite"})
	Combat.debug_spawn(q, false)
	act("enemies v2 parade %s x%d" % [what, mobs.size()])


## MV-718: the HD lore bosses. "on" / "off" = bosses_v2 switch on or off, then this biome's checkpoint boss;
## "strike" = new boss whose attack plays without FX (tune bosses_v2.fx 0); "all" = all six walk in one after another.
func bosses_v2_preview(what: String) -> void:
	feature_set("bosses_v2", what != "off")
	tune_set("bosses_v2.fx", 0.0 if what == "strike" else null)
	var q := []
	if what == "all":
		var i := 0
		for b in Combat.BOSSES_V2:
			q.append({"t": 0.3 + i * 3.0, "boss": "boss", "boss_id": b, "lvl": Combat.enemy_level()})
			i += 1
	else:
		q.append({"t": 0.3, "boss": "warlord", "lvl": Combat.warlord_level()})
	Combat.debug_spawn(q, true)
	act("bosses v2 preview " + what)


## MV-387: play the warlord / boss / elite entrance without spawning anything (a stand-in enemy, id -1)
func entrance_preview(kind: String) -> void:
	var bd: Dictionary = Combat.boss_def(Combat.biome_id())
	var e := {"id": -1, "lvl": Combat.warlord_level() if kind == "warlord" else Combat.enemy_level(), "kind": "walk",
		"boss": kind != "elite", "warlord": kind == "warlord", "elite": kind == "elite",
		"name": ("บอสด่านตรวจ: " if kind == "warlord" else "") + str(bd.get("th", "?"))}
	Combat.entrance.emit(e)
	act("entrance preview " + kind)


## MV-536 sound previews: listening changes nothing in the run, so they are traced but don't mark the save cheated.
## kind: bed (a biome id) | weather (a Data.WEATHER id with a sound) | group (Sound.GROUPS) | bgm (the title music)
## | sound (one effect / cue by id, MV-555) | clear (back to the game)
func sound_preview(kind: String, id: String = "") -> void:
	Trace.rec("god", "sound preview %s %s" % [kind, id])
	match kind:
		"sound":
			if id in Sound.UI:
				Sound.ui(id)
			else:
				Sound.sfx(id, 0.0)
		"bed":
			Sound.preview_bed(id)
		"weather":
			Sound.preview_weather(id)
		"group":
			Sound.play_group(id)
		"bgm":
			Sound.preview_bgm()
		_:
			Sound.preview_clear()


func kill_enemies() -> void:
	for e in Combat.enemies:
		e.hp = 0.0
	act("kill all enemies")


func drop_gear(rar: int, n: int = 3) -> void:
	for i in n:
		var it := Loot.roll_random(Combat.enemy_level(), 0.0, rar, 0.3, false)
		Loot.add_to_stash(it)
	act("drop gear rarity %d x%d" % [rar, n])
	Game.gear_changed.emit()


## MV-47: the player's next random drop hits the Epic+ (3) / Legendary+ (4) guarantee
func pity_next(rar: int) -> void:
	Loot.pity()["legend" if rar >= 4 else "epic"] = Loot.pity_need(rar) - 1
	act("pity next %d" % rar)
	Game.gear_changed.emit()


func pity_reset() -> void:
	Loot.pity().merge({"epic": 0, "legend": 0}, true)
	act("pity reset")
	Game.gear_changed.emit()


# ---- world
func goto_biome(i: int) -> void:
	i = clampi(i, 0, Data.BIOMES.size() - 1)
	Game.s.biome = i
	Game.s.km = Data.biome_start_km(i) + 0.05
	Game.s.erase("at_site")
	Combat.reset_wave(1)
	act("goto biome %d" % i)
	Game.biome_changed.emit(i, false)
	Game.travel_changed.emit()


func goto_checkpoint() -> void:
	Game.s.km = Game.biome_end_km() - 0.01
	act("goto checkpoint")
	Game.travel_changed.emit()


func beat_warlord() -> void:
	Game.s.combat.boss_beaten[str(int(Game.s.biome))] = true
	act("mark warlord beaten")
	Game.travel_changed.emit()


func lap_add() -> void:
	Game.s.lap = int(Game.s.get("lap", 0)) + 1
	act("lap %d" % Game.s.lap)
	Game.travel_changed.emit()


func event(id: String) -> void:
	if Game.active_event != "":
		Game.cancel_event()
	act("event " + id)
	Game.trigger_event(id)


## MV-427: someone says the line for this moment now (skips the cooldown); "" = a random kind. Read-only (not cheated)
func bark(kind: String = "") -> String:
	var m = get_tree().current_scene
	if m == null or m.get("chatter") == null:
		return ""
	var kinds: Array = Lore.BARKS.keys()
	var k := kind if kind != "" else str(kinds[randi() % kinds.size()])
	var ok: bool = m.chatter.bark(k, -1, "", true)
	Trace.rec("god", "bark %s" % k, {"said": ok})
	return k if ok else ""


## MV-553: compare this progression stage with current / legacy road-event rules.
func event_progression_preview(enabled: bool) -> void:
	feature_set("event_progression", enabled)
	event("raiders")


func event_quick_timeout() -> void:
	var ids := Data.EVENTS.keys()
	event(str(ids[randi() % ids.size()]))
	var hud = get_tree().current_scene.get("hud") if get_tree().current_scene else null
	if hud and hud.event_popup.is_open:
		hud.event_popup.decide_total = maxf(hud.event_popup.decide_total, 2.0)
		hud.event_popup.decide_left = 2.0
		hud.event_popup.since_input = 0.0


## MV-243: wolves while the vehicle is held for 45 s (as after a detour or a breakdown): "เร่งเครื่องหนี" must be closed
## with the reason, and a time-out sends the crew to fight instead
func event_flee_stuck() -> void:
	Game.s.stall = 45.0
	event("wolves")


func arrive(site: String) -> void:
	if Expedition.active():
		return
	act("arrive " + site)
	Expedition.arrive(site)


func finish_expedition() -> void:
	if not Expedition.active():
		return
	act("finish expedition")
	Game.s.exp.start = float(Game.s.exp.start) - float(Game.s.exp.dur)
	Expedition.tick(false)


func encounter(id: String) -> void:
	if not Expedition.active():
		return
	act("encounter " + id)
	Encounter.trigger_now(id)
	changed.emit()


func force_wreck() -> void:
	act("force wreck")
	Game.s.hull = 0.0
	flags["invincible"] = false
	Game.s["wreck_t"] = Meta.WRECK_SEC - 3.0
	changed.emit()


# ---- save
func export_save() -> String:
	act("export save")
	Game.save_game()
	return JSON.stringify(Account.envelope(Game.s))


## turn the running account back into an old one-run save (v1, peaceful / hard / fuel_scarce) and load it,
## so testers can watch the account migration and its one-time notice
func account_v1_reload() -> void:
	act("account v1 reload")
	Game.save_game()
	var v1: Dictionary = Account.envelope(Game.s).main.duplicate(true)
	for k in Account.SHARED:
		var val = Account.a.get(k)
		if val is Dictionary or val is Array:
			v1[k] = val.duplicate(true)
	v1.mode = {"id": "peaceful", "diff": "hard", "mut": ["fuel_scarce"], "started_at": float(Account.a.get("created_at", 0.0))}
	Game.started = false
	Save.write(v1)
	if Game.load_game():
		_vehicle_changed()


func import_save(text: String) -> bool:
	var parsed = JSON.parse_string(text)
	if not (parsed is Dictionary) or not Account.vehicle_of(parsed).has("rooms"):
		return false
	Save.write(parsed)
	act("import save")
	Game.started = false
	var ok := Game.load_game()
	if ok:
		_vehicle_changed()
	return ok


# ---- tutorial
func tutorial_restart() -> void:
	act("tutorial restart")
	Tutorial.restart()


func tutorial_skip() -> void:
	act("tutorial skip")
	Tutorial.skip()


## jump straight to a step; reopens a finished tutorial first (Tutorial.goto only works while active)
func tutorial_goto(id: String) -> void:
	if Tutorial.index_of(id) < 0:
		return
	if not Tutorial.active():
		Tutorial.restart()
	act("tutorial goto " + id)
	Tutorial.goto(id)


## contextual tips (MV-150): forget which tips were seen; read-only for the save (not cheated)
func tips_reset() -> void:
	Trace.rec("god", "tips reset")
	Tutorial.reset_tips()


## show one tip now: forget it, then open its window (event / encounter tips show on the next pop-up)
func tip_show(k: String) -> void:
	Trace.rec("god", "tip show " + k)
	if not Game.s.is_empty() and Game.s.get("tutorial") is Dictionary:
		(Game.s.tutorial.get("tips", []) as Array).erase(k)
	var hud = get_tree().current_scene.get("hud") if get_tree().current_scene else null
	if hud and hud.panels.has(k) and k != "god":
		hud.open_panel(k)


# ---- construction & builders
## a refugee with the builder role (hard hat) and, optionally, one construction trait
func spawn_builder(build_trait: String = "") -> Dictionary:
	var d := Game.recruit_random()
	if Crew.is_roster(str(d.variant)):
		# a GOD builder always wears the hard hat: a named crew member rolled here becomes an ordinary builder
		d.variant = "dw_builder_%s" % Data.HAIRS[randi() % Data.HAIRS.size()]
		d.name = str(Data.TITLES.builder) + str(Data.FIRST_NAMES[randi() % Data.FIRST_NAMES.size()])
	_make_builder(d, true)
	if build_trait != "" and Crew.TRAITS.has(build_trait):
		var ts: Array = Crew.traits(d)
		if not ts.has(build_trait):
			if ts.size() >= 2:
				ts.pop_back()
			ts.append(build_trait)
	act("spawn builder %s %s" % [d.name, build_trait])
	Game.dwellers_changed.emit()
	return d


func _make_builder(d: Dictionary, on_: bool) -> void:
	d["role"] = "builder" if on_ else ""
	if Crew.is_roster(str(d.variant)):
		return      # MV-170 named crew keep their own look as builders
	var parts := str(d.variant).split("_")
	var hair := parts[-1] if parts.size() >= 3 else Data.HAIRS[0]
	if on_:
		d.variant = "dw_builder_%s" % hair
	elif str(d.variant).begins_with("dw_builder_"):
		var best := "str"
		for st in ["int", "agi"]:
			if int(d[st]) > int(d[best]):
				best = st
		d.variant = "dw_%s_%s" % [Data.OUTFIT_FOR_STAT[best][0], hair]


func toggle_builder(d: Dictionary) -> void:
	_make_builder(d, not Crew.is_builder(d))
	act("builder %s = %s" % [d.name, Crew.is_builder(d)])
	Game.dwellers_changed.emit()


## MV-516: roll n made-up recruits with the current trait odds (nobody is added) and keep the shares for GOD:
## % of recruits with at least one trait of each tier, and with a downside
var last_trait_roll := {}


func trait_roll_test(n: int = 1000) -> Dictionary:
	var has_tier := [0, 0, 0, 0, 0]
	var bad := 0
	for i in n:
		var d := {}
		Crew.roll_traits(d)
		var seen := {}
		for t in d.traits:
			if Crew.TRAITS[t].get("bad", false):
				seen["bad"] = true
			else:
				seen[clampi(int(Crew.TRAIT_TIERS.get(t, 0)), 0, 4)] = true
		for k in seen:
			if str(k) == "bad":
				bad += 1
			else:
				has_tier[int(k)] += 1
	last_trait_roll = {"n": n, "bad": 100.0 * bad / n}
	for i in 5:
		last_trait_roll[Crew.TIER_NAMES[i]] = 100.0 * has_tier[i] / n
	Trace.rec("god", "trait roll test %s" % [last_trait_roll])
	return last_trait_roll


## MV-537: windows slide with their content (on = window_still off, the MV-482 look) or stay still (the default); session override
func window_motion(on: bool) -> void:
	Features.set_override("features", "window_still", not on)
	Trace.rec("god", "window motion %s" % ("on" if on else "off"))



## MV-604 battery saver for this session: the idle frame cap and the cached close-up blur on or off (null = the
## shipped / remote value again)
func battery_saver(idle_fps, blur_still) -> void:
	Features.set_override("features", "idle_fps", idle_fps)
	Features.set_override("features", "blur_still", blur_still)
	Trace.rec("god", "battery saver idle_fps %s blur_still %s" % [idle_fps, blur_still])
	changed.emit()

func reroll_traits(d: Dictionary) -> void:
	d.erase("traits")
	Crew.roll_traits(d)
	act("reroll traits %s %s" % [d.name, d.traits])
	Game.dwellers_changed.emit()
	Combat.rebuild_heroes()


## work done on every running site, 0..1 of what is left (1.0 = finish now)
func construction_progress(frac: float) -> void:
	for slot in Game.s.rooms.size():
		if Game.is_constructing(slot):
			var b := Game.build_info(slot)
			b.left = float(b.left) * (1.0 - clampf(frac, 0.0, 1.0))
	act("construction progress %d%%" % int(frac * 100.0))
	if frac >= 1.0:
		finish_construction()
	Game.rooms_changed.emit()


func constructing_count() -> int:
	var n := 0
	for slot in Game.s.rooms.size():
		if Game.is_constructing(slot):
			n += 1
	return n


# ---- defence squad
## fills the open squad slots with the strongest idle survivors on board
func squad_auto() -> void:
	var cands := []
	for d in Game.s.dwellers:
		if not Game.is_away(d) and Game.squad_role(d) < 0:
			cands.append(d)
	cands.sort_custom(func(a, b): return Combat.hero_power(a) > Combat.hero_power(b))
	for role in mini(Combat.slots_unlocked(), (Game.s.squad as Array).size()):
		if int(Game.s.squad[role]) < 0 and not cands.is_empty():
			Game.set_squad(role, int(cands.pop_front().id))
	act("squad auto fill")
	Combat.rebuild_heroes()


## MV-561: the Squad window's "จัดคนอัตโนมัติ" (best role stat per slot, skips busy crew)
func squad_auto_pick() -> int:
	var n := Combat.auto_pick_squad()
	act("squad auto pick: %d changed" % n)
	return n


func squad_clear() -> void:
	for role in (Game.s.squad as Array).size():
		Game.set_squad(role, -1)
	act("squad clear")
	Combat.rebuild_heroes()


func squad_gear() -> int:
	var n := Loot.auto_equip_squad()
	act("squad auto equip %d" % n)
	Combat.rebuild_heroes()
	return n


func auto_equip_dweller(did: int) -> int:
	var n := Loot.auto_equip_dweller(did)
	act("auto equip survivor %d: %d items" % [did, n])
	return n


# ---- items & forge
func items_all(n: int) -> void:
	for k in Data.ITEMS:
		if str(Data.ITEMS[k].kind) in ["use", "mat"]:
			Game.s.items[k] = maxi(0, int(Game.s.items.get(k, 0)) + n)
	act("items +%d" % n)
	Game.resources_changed.emit()


## 3 items of every rarity below the top one, so every forge recipe can be tried at once
func forge_kit() -> void:
	# straight into the stash: roll_random's rarity is only a floor, and auto-salvage would eat the low ones
	var slots: Array = Loot.HERO_SLOTS + Loot.VAN_SLOTS
	for r in Loot.RARITY.size() - 1:
		for i in 3:
			if Loot.stash().size() < Loot.STASH_CAP:
				Loot.stash().append(Loot.roll_item(slots[randi() % slots.size()], Combat.enemy_level(), r))
	Game.s.res.scrap = maxf(float(Game.s.res.scrap), minf(Game.cap("scrap"), 500.0))
	Game.s.items["components"] = maxi(int(Game.s.items.get("components", 0)), 200)
	act("forge kit")
	Game.resources_changed.emit()
	Game.gear_changed.emit()


## every equipped item (squad + vehicle) to its rarity's max +level
func gear_max_plus() -> int:
	var n := 0
	var all := []
	for d in Game.s.dwellers:
		for slot in Loot.HERO_SLOTS:
			all.append(Loot.equipped_on(d, slot))
	for slot in Loot.VAN_SLOTS:
		all.append(Loot.van_equipped(slot))
	for it in all:
		if not (it as Dictionary).is_empty() and Loot.can_enhance(it):
			it.plus = int(Loot.rarity(int(it.rar)).max_plus)
			n += 1
	act("gear max plus %d" % n)
	Game.gear_changed.emit()
	Combat.rebuild_heroes()
	return n


func stash_clear() -> void:
	Loot.stash().clear()
	act("stash clear")
	Game.gear_changed.emit()


# ---- road event deck
func event_deck_reset() -> void:
	Game.s.erase("ev_bag")
	Game.s.erase("ev_bag_biome")
	Game.s.erase("ev_recent")
	act("event deck reset")


## draw the next card from the shuffle bag (the same path the road uses)
func event_draw() -> void:
	if Game.active_event != "":
		Game.cancel_event()
	var id := Game.next_event_id()
	act("event draw " + id)
	if id != "":
		Game.trigger_event(id)


# ---- expedition encounters
func encounter_recent_clear() -> void:
	Game.s.erase("enc_recent")
	act("encounter history clear")


## no trip running: send a free scavenging team first, then put the encounter on it
func encounter_anywhere(id: String) -> void:
	if not Expedition.active():
		var ids := []
		for d in Game.s.dwellers:
			if not Game.is_away(d) and ids.size() < Expedition.min_team():
				ids.append(int(d.id))
		if not Expedition.start("scav", ids, {}):
			Game.toast.emit("ส่งทีมสำรวจไม่ได้ (ลูกเรือไม่พอ)", "warn")
			return
		act("quick expedition for encounter")
	encounter(id)


## MV-730: new 320x160 road event art with the story animation (switch event_art_v2); open any event to see it
func event_art_v2(on: bool) -> void:
	feature_set("event_art_v2", on)
	act("road event art v2 " + ("on" if on else "off"))


## MV-758: the new expedition scene (approved interiors + v3 crew expedition clips, switch exp_scene_v2); open the
## expedition panel while a team is out to see it
func exp_scene_v2(on: bool) -> void:
	feature_set("exp_scene_v2", on)
	act("expedition scene v2 " + ("on" if on else "off"))


## MV-717: new 320x160 encounter art with the code flashlight (switch enc_art_v2); open an encounter to see it
func enc_art_v2(on: bool) -> void:
	feature_set("enc_art_v2", on)
	act("encounter art v2 " + ("on" if on else "off"))


## MV-750: new 2x-density landmark art for the 13 expedition sites (switch landmarks_v2); arrive at a site to see it
func landmarks_v2(on: bool) -> void:
	feature_set("landmarks_v2", on)
	act("landmarks v2 " + ("on" if on else "off"))


# ---- strangers
func stranger_clear() -> void:
	Inspection.queue().clear()
	act("stranger queue clear")
	Inspection.queue_changed.emit()


# ---- cloud save
func cloud_sync() -> void:
	act("cloud sync")
	Cloud.sync()


func cloud_force_upload() -> void:
	act("cloud force upload")
	if Game.started:
		Game.save_game()
	Cloud.upload(true)


## forget the sign-in and the sync bookkeeping, as if this browser had never synced (cloud row stays)
func cloud_forget() -> void:
	Cloud.session = {}
	Cloud._save_session()
	Cloud.meta.rev = 0
	Cloud.meta.dirty = Save.has_save()
	Cloud.meta.wiped = false
	Cloud._save_meta()
	act("cloud forget link")
	Cloud.sync()


## MV-423: GameAnalytics: one test design event now, and send the queue; read-only for the save (not cheated)
func ga_test_event() -> void:
	Trace.rec("god", "gameanalytics test event", {"queued": Analytics.queue.size()})
	Analytics.design("Test:GodMode")
	Analytics.flush()


## player logs (MV-116): send the queued trace entries now; read-only for the save (not cheated)
func logs_flush() -> bool:
	Trace.rec("god", "logs flush", {"queued": Telemetry.pending().size()})
	var ok: bool = await Telemetry.flush()
	Game.toast.emit("ส่ง log แล้ว" if ok else "ส่ง log ไม่ได้: " + (Telemetry.last_error if Telemetry.last_error != "" else "ยังไม่พร้อม"), "info" if ok else "warn")
	return ok


## a fake error entry, sent straight away: checks that errors reach the logs table and the dashboard views
func logs_test_error() -> bool:
	Trace.rec("error", "GOD test error (ignore)", {"kind": "test"})
	return await logs_flush()


## server outbox (MV-424): pretend the server answered 503, so the lane is held for its next backoff step (press again
## to climb the steps); read-only for the save (not cheated)
func outbox_fail() -> void:
	Outbox.report(Outbox.SUPABASE, 503)
	Trace.rec("god", "outbox fake 503", {"fails": Outbox.lane(Outbox.SUPABASE).fails})
	Game.toast.emit("พักการส่งขึ้นเซิร์ฟเวอร์ %d วิ (ล้มเหลวติดกัน %d ครั้ง)" % [ceili(Outbox.hold_left(Outbox.SUPABASE)),
		int(Outbox.lane(Outbox.SUPABASE).fails)], "info")


## lift the hold now: the automatic save / log rounds go on their next tick
func outbox_open() -> void:
	Outbox.reset(Outbox.SUPABASE)
	Trace.rec("god", "outbox open")
	Game.toast.emit("เปิดคิวเซิร์ฟเวอร์แล้ว", "info")


## MV-174: what the offline catch-up would give if saved_at had been moved back 4 hours, with and without the
## server cap. Read-only (nothing in the save changes), so the save is not marked as cheated. {client, capped}
func anticheat_time_test() -> Dictionary:
	var now := Cloud.now()
	var faked := float(Game.s.get("saved_at", now)) - 4 * 3600.0
	var r := {"client": Game.offline_elapsed(faked, now), "capped": Game.offline_elapsed(faked, now, Cloud.server_seen if Features.on("anticheat") else 0.0)}
	Trace.rec("god", "anticheat time test", r)
	Game.toast.emit("แก้ saved_at ย้อน 4 ชม.: ได้ %d นาที ถ้าไม่มีกันโกง · ได้ %d นาที เมื่อเทียบเวลาเซิร์ฟเวอร์%s" % [int(r.client / 60.0), int(r.capped / 60.0),
		"" if Cloud.server_seen > 0.0 else " (คลาวด์ยังไม่ตอบ จึงยังจำกัดไม่ได้)"], "info")
	return r


## MV-174: two uploads back to back; the server should refuse the second (too soon) and the save stays queued.
## Read-only for the save.
func anticheat_rate_test() -> int:
	Trace.rec("god", "anticheat rate test")
	var before := Cloud.rate_limited
	Cloud.meta.dirty = true
	await Cloud.upload()
	Cloud.meta.dirty = true
	await Cloud.upload()
	var hit := Cloud.rate_limited - before
	Game.toast.emit("เซิร์ฟเวอร์ปฏิเสธการเซฟที่ถี่เกิน %d ครั้ง%s" % [hit, "" if hit > 0 else " (ยังไม่ได้รัน 0006_anticheat.sql?)"], "info" if hit > 0 else "warn")
	return hit


## copy "player id · full auth user id" for support lookups (MV-115); read-only, so the save stays ranked
func player_id_copy() -> String:
	var t := "%s · %s" % [Cloud.player_id() if Cloud.player_id() != "" else "-", Cloud.user_id() if Cloud.user_id() != "" else "-"]
	DisplayServer.clipboard_set(t)
	Trace.rec("god", "copy player id", {"pid": Cloud.player_id()})
	Game.toast.emit("คัดลอกแล้ว: " + t, "info")
	return t


## save, then reload the page like a player pressing refresh (checks resume_on_reload + staying logged in)
func reload_page() -> void:
	act("reload page")
	Game.save_game()
	if OS.has_feature("web"):
		JavaScriptBridge.eval("location.reload()", true)
	else:
		Game.toast.emit("รีเฟรชหน้าได้เฉพาะบนเว็บ", "info")


func settings_reset() -> void:
	act("settings reset")
	Settings.reset_defaults()


# ---- game modes (Game.s.mode; switching mid-run marks the save as cheated = never ranked)
func mode_set(id: String = "", diff: String = "", toggle_mut: String = "") -> void:
	var cur: Dictionary = Modes.m()
	var mu: Array = (cur.get("mut", []) as Array).duplicate()
	if toggle_mut != "":
		if mu.has(toggle_mut):
			mu.erase(toggle_mut)
		else:
			mu.append(toggle_mut)
	act("mode %s / %s / %s" % [id, diff, toggle_mut])
	Modes.set_mode({"id": id if id != "" else Modes.id(), "diff": diff if diff != "" else Modes.diff(), "mut": mu})
	Game.toast.emit("โหมด: " + Modes.label(), "info")


## peaceful: jump to the checkpoint with the toll in hand
func mode_toll_test() -> void:
	act("mode toll test")
	Game.s.km = Game.biome_end_km()
	Game.s.res.scrap = float(Modes.toll()) + 10.0
	Game.travel_changed.emit()


## MV-694: switch the 32 px PixelLab icon set (icons_v2) on / off for this tester
func icons_v2(on: bool) -> void:
	act("icons v2 %s" % ("on" if on else "off"))
	Features.set_override("features", "icons_v2", on)
	Features.changed.emit()


# ---- version channel (MV-111)
## preview another channel's ALPHA/BETA/RC badge on the title + About ("" = the real channel); not saved
func channel_preview(ch: String) -> void:
	act("channel preview %s" % (ch if ch != "" else "off"))
	BuildInfo.channel_preview = ch if BuildInfo.CHANNELS.has(ch) else ""
	Features.changed.emit()


## MV-588: preview Settings > Save / About as a player sees them (testers normally get every technical row)
func settings_player_view(on: bool) -> void:
	act("settings player view %s" % ("on" if on else "off"))
	player_view = on
	Features.changed.emit()


## switch the language for testing (MV-151): English also turns the "english" switch on for this tester
func lang_set(l: String) -> void:
	Trace.rec("god", "language %s" % l)
	if l == "en":
		Features.set_override("features", "english", true)
	Settings.set_value("lang", l)
	Loc.apply()


## show another environment's badge (MV-112); the servers in use never change ("" = the real one)
func env_preview(e: String) -> void:
	Trace.rec("god", "env preview %s" % (e if e != "" else "off"))
	BuildInfo.env_preview = e if BuildInfo.ENVS.has(e) else ""
	Features.changed.emit()


## MV-540: compare normal UI text rendering with the original pixel-edge text.
func ui_text_preview(smooth: bool) -> void:
	feature_set("smooth_ui_text", smooth)


# ---- feature switches (Features layer "dev": kept in user://dev.cfg until reset or GOD is hidden)
func feature_set(key: String, v: Variant) -> void:
	act("feature %s = %s" % [key, v])
	Features.set_override("features", key, v)


func event_set(id: String, v: Variant) -> void:
	act("event %s on = %s" % [id, v])
	if v == null:
		Features.set_override("events", id, null)
	else:
		Features.set_event_on(id, bool(v))


func tune_set(key: String, v: Variant) -> void:
	act("tune %s = %s" % [key, v])
	Features.set_override("tune", key, v)


func features_reset() -> void:
	act("features reset overrides")
	Features.clear_overrides()


func features_refetch() -> void:
	act("features refetch remote")
	Features.fetch_remote()


# ---- announcement strip (MV-188)
## put a test message on the top strip (not remembered as seen, so it can be shown again)
func announce_test(text: String = "") -> void:
	Trace.rec("god", "announce test")
	Announce.push(text if text != "" else "ประกาศทดสอบ: ปิดปรับปรุงเซิร์ฟเวอร์ 22:00-22:30 น. เซฟของทุกคนปลอดภัย ขอบคุณที่เล่น Apocarlypse!")


## the "new version" notice as a player would see it after a deploy (tap = save + reload the page)
func announce_update_test() -> void:
	Trace.rec("god", "announce update notice")
	Announce.push_update(BuildInfo.GAME_VERSION)


## fetch features.json + version.json now (web) instead of waiting for announce.poll_min
func announce_poll() -> void:
	Trace.rec("god", "announce poll")
	Announce.poll()


## forget which messages this browser has seen, so the features.json ones show again
func announce_forget_seen() -> void:
	Trace.rec("god", "announce forget seen")
	Announce.seen.clear()
	Save.write_key(Announce.SEEN_KEY, Announce.SEEN_PATH, "{}")
	Announce.collect()


## MV-422: demonstrate the real confirmation UI without deleting anything.
func confirm_preview() -> void:
	Trace.rec("god", "confirmation preview")
	var panel := get_tree().get_first_node_in_group("confirm_dialog") as ConfirmPanel
	if panel == null:
		return
	panel.request(panel.get_parent() as Control, Loc.t("ทดสอบหน้าต่างยืนยัน"), Loc.t("นี่คือตัวอย่างเท่านั้น ยืนยันแล้วจะแสดงข้อความ ไม่มีข้อมูลถูกลบ"), Loc.t("ยืนยันตัวอย่าง"), func(): Game.toast.emit(Loc.t("ยืนยันตัวอย่างแล้ว ไม่มีข้อมูลถูกลบ"), "good"))


## MV-559: preview the whole-team transition or its rollback without replacing the current vehicle.
func nextgen_crew_preview(enabled: bool) -> void:
	Features.set_override("features", "nextgen_all_crew", enabled)
	act("next generation whole crew", {"enabled": enabled, "crew": Meta.carry_slots()})
	changed.emit()
