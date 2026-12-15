class_name RunPanel
extends Control
## MV-787: run mode P1 screen (switch "run_mode", design MV-786). Full screen over the title / game. Shows one
## RunSim: top bar (resources), the ambulance with its three v3 rooms (or the node's art), the node map strip,
## what can be done now, the patients aboard and the run log. Opened from the title menu or GOD MODE.
## The structural parts are rebuilt only when the run's state changes (_sig); timers and bars update in place
## every frame (CLAUDE.md: never rebuild buttons every frame, taps die).

signal closed

const SHELL := "res://assets/vehicles/ambulance_v3/shell_f1.png"
const EV_DIR := "res://assets/events/v2/"
const SEV_COLOR := [UIKit.C_GREEN, UIKit.C_ORANGE, UIKit.C_RED]
const NODE_COLOR := {"patient": UIKit.C_GREEN, "event": UIKit.C_BLUE, "raid": UIKit.C_RED, "rest": UIKit.C_GOLD,
	"hospital": UIKit.C_WHITE, "boss": UIKit.C_RED, "start": UIKit.C_DIM}

var run: RunSim
var is_open := false
var fast := false
var _sig := ""
var _bg: ColorRect
var _scroll: ScrollContainer
var _body: VBoxContainer
var _res_box: HFlowContainer
var _scene: Control
var _map: Control
var _actions: VBoxContainer
var _patients: VBoxContainer
var _log: Label
var _drive_bar: ProgressBar
var _drive_label: Label
var _timer_bars := {}      # pid -> [ProgressBar, Label]


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	_bg = ColorRect.new()
	_bg.color = UIKit.C_BG
	_bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_bg)
	var m := MarginContainer.new()
	m.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right", "top", "bottom"]:
		m.add_theme_constant_override("margin_" + side, 6)
	add_child(m)
	var outer := UIKit.vbox(4)
	m.add_child(outer)
	var top := UIKit.hbox(4)
	outer.add_child(top)
	var title := UIKit.header("LAST AMBULANCE", Loc.t("โหมดรถพยาบาล (ทดลอง)"))
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(title)
	var x := UIKit.button("", "gray", "close")
	x.pressed.connect(close)
	top.add_child(x)
	_res_box = UIKit.flow(6)
	outer.add_child(_res_box)
	_scroll = UIKit.scroll()
	outer.add_child(_scroll)
	_body = UIKit.vbox(6)
	_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.add_child(_body)
	_scene = RunScene.new()
	_scene.panel = self
	_body.add_child(_scene)
	_map = RunMap.new()
	_map.panel = self
	_body.add_child(_map)
	_actions = UIKit.vbox(4)
	_body.add_child(_actions)
	_patients = UIKit.vbox(4)
	_body.add_child(_patients)
	_log = UIKit.wrap_label("", UIKit.FS_SMALL, UIKit.C_DIM)
	_body.add_child(_log)


func open(seed_value: int = 0) -> void:
	if run == null or run.over or seed_value != 0:
		run = RunSim.new(seed_value)
	is_open = true
	visible = true
	fast = false
	_sig = ""
	Trace.rec("run", "open", {"seed": run.run_seed})
	_rebuild()


func close() -> void:
	is_open = false
	visible = false
	closed.emit()


func new_run(seed_value: int = 0) -> void:
	run = RunSim.new(seed_value)
	_sig = ""
	_rebuild()


func _process(delta: float) -> void:
	if not is_open or run == null:
		return
	if run.phase == "drive":
		run.tick(delta * (3.0 if fast else 1.0))
	if _state_sig() != _sig:
		_rebuild()
	else:
		_update_live()
	_scene.queue_redraw()


## everything that changes which controls exist (not the ticking timers)
func _state_sig() -> String:
	var ps := []
	for p in run.patients:
		ps.append("%d:%d:%s:%s:%s:%s" % [int(p.pid), int(p.sev), p.cond, p.known, p.treating, p.healed])
	var os := []
	for p in run.offer:
		os.append(int(p.pid))
	return "%s|%d|%s|%s|%s|%s|%s|%d|%s" % [run.phase, run.cur, run.node_done, ps, os, run.res, run.rooms, run.log_lines.size(), run.over]


func _rebuild() -> void:
	_sig = _state_sig()
	_build_res()
	_build_actions()
	_build_patients()
	_log.text = "\n".join(PackedStringArray(run.log_lines.slice(maxi(0, run.log_lines.size() - 5))))
	_scene.custom_minimum_size = Vector2(0, 132)
	_map.custom_minimum_size = Vector2(0, 74)
	_map.queue_redraw()
	UIKit.touch_pass_all(_body)


func _update_live() -> void:
	if _drive_bar and is_instance_valid(_drive_bar):
		_drive_bar.value = run.drive_frac()
	for pid in _timer_bars:
		var p := run.patient(int(pid))
		var refs: Array = _timer_bars[pid]
		if p.is_empty() or not is_instance_valid(refs[0]):
			continue
		var c: Dictionary = RunSim.CONDS[p.cond]
		if p.treating:
			refs[0].value = clampf(float(p.treat_t) / maxf(0.1, float(c.treat)), 0.0, 1.0)
			refs[1].text = Loc.t("กำลังรักษา")
		elif not p.healed:
			refs[0].value = clampf(float(p.timer) / float(c.step), 0.0, 1.0)
			refs[1].text = Loc.t("แย่ลงใน %d วิ") % int(ceil(float(p.timer)))


# ------------------------------------------------------------------ parts
func _chip(icon: String, text: String, color: Color = UIKit.C_TEXT) -> HBoxContainer:
	var h := UIKit.hbox(2)
	h.add_child(UIKit.icon_rect(icon, 16))
	h.add_child(UIKit.label(text, UIKit.FS_SMALL, color))
	return h


func _build_res() -> void:
	for c in _res_box.get_children():
		c.queue_free()
	var r := run.res
	_res_box.add_child(_chip("hull", "%d" % int(r.hull), UIKit.C_RED if int(r.hull) < 35 else UIKit.C_TEXT))
	_res_box.add_child(_chip("fuel", str(int(r.fuel))))
	_res_box.add_child(_chip("scrap", str(int(r.scrap))))
	_res_box.add_child(_chip("food", str(int(r.food))))
	for s in RunSim.SUPPLIES:
		_res_box.add_child(_chip(RunSim.SUPPLIES[s].icon, str(int(r[s]))))
	_res_box.add_child(_chip("heal", Loc.t("รอด %d") % run.lives, UIKit.C_GREEN))
	_res_box.add_child(_chip("skull", str(run.lost), UIKit.C_DIM))


func _clear(box: Node) -> void:
	for c in box.get_children():
		box.remove_child(c)
		c.queue_free()


func _btn(text: String, icon: String, color: String, fn: Callable, enabled: bool = true) -> Button:
	var b := UIKit.button(text, color, icon)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.disabled = not enabled
	b.pressed.connect(func():
		fn.call()
		_rebuild())
	return b


func _build_actions() -> void:
	_clear(_actions)
	_drive_bar = null
	var n := run.node(run.cur)
	var info := UIKit.label("", UIKit.FS, UIKit.C_GOLD)
	_actions.add_child(info)
	match run.phase:
		"map":
			info.text = Loc.t("องก์ 1 · เขตอุตสาหกรรม · จุดที่ %d/%d · เลือกเส้นทาง") % [run.layer() + 1, RunSim.LAYERS]
			for c in run.choices():
				var t := str(c.type)
				var b := _btn(Loc.t(str(RunSim.NODES[t].th)), str(RunSim.NODES[t].icon), "red" if t in ["raid", "boss"] else "green", func(): run.go(int(c.id)))
				_actions.add_child(b)
			_actions.add_child(UIKit.wrap_label(Loc.t("ทุกเส้นทางใช้น้ำมัน 1 · ระหว่างขับ ผู้ป่วยที่ยังไม่ได้รักษาจะแย่ลงเรื่อยๆ"), UIKit.FS_SMALL, UIKit.C_DIM))
		"drive":
			var to := run.node(run.target)
			info.text = Loc.t("กำลังขับไป: ") + Loc.t(str(RunSim.NODES[str(to.type)].th))
			_drive_bar = UIKit.progress(UIKit.C_GOLD, 6)
			_drive_bar.value = run.drive_frac()
			_actions.add_child(_drive_bar)
			_actions.add_child(_btn(Loc.t("เร่งความเร็ว x3: ") + (Loc.t("เปิด") if fast else Loc.t("ปิด")), "play", "yellow" if fast else "gray", func(): fast = not fast))
		"node":
			info.text = Loc.t(str(RunSim.NODES[str(n.type)].th))
			_node_actions(str(n.type))
			if run.can_leave():
				_actions.add_child(_btn(Loc.t("ออกเดินทางต่อ"), "map", "green", func(): run.leave_node()))
		"end":
			info.text = Loc.t("ถึง Last Light แล้ว!") if run.won else Loc.t("การเดินทางจบลงกลางทาง")
			info.add_theme_color_override("font_color", UIKit.C_GREEN if run.won else UIKit.C_RED)
			_actions.add_child(UIKit.wrap_label(Loc.t("ชีวิตที่รอด %d · เสียชีวิตบนรถ %d · ทำตาม TRIAGE-9 %d ครั้ง · ฝืนเครื่อง %d ครั้ง") % [run.lives, run.lost, run.triage, run.conscience], UIKit.FS, UIKit.C_TEXT))
			var m := RunSim.meta()
			if not m.is_empty():
				_actions.add_child(UIKit.wrap_label(Loc.t("รวมทุกรอบ: เล่น %d · ชนะ %d · ชีวิตที่รอด %d · ดีที่สุด %d") % [int(m.get("runs", 0)), int(m.get("wins", 0)), int(m.get("lives", 0)), int(m.get("best", 0))], UIKit.FS_SMALL, UIKit.C_DIM))
			_actions.add_child(_btn(Loc.t("ออกรถอีกครั้ง"), "play", "green", func(): new_run()))
			_actions.add_child(_btn(Loc.t("กลับเมนู"), "close", "gray", close))


func _node_actions(t: String) -> void:
	match t:
		"patient":
			if run.offer.is_empty():
				_actions.add_child(UIKit.wrap_label(Loc.t("ไม่มีใครรออยู่แล้ว"), UIKit.FS_SMALL, UIKit.C_DIM))
			var pick := run.t9_pick()
			for p in run.offer:
				_actions.add_child(_patient_card(p, true, int(p.pid) == pick))
			if run.free_beds() <= 0 and not run.offer.is_empty():
				var drop := run.patient(run.t9_drop())
				_actions.add_child(UIKit.wrap_label(Loc.t("เตียงเต็ม · TRIAGE-9 แนะนำให้ทิ้ง %s ไว้เพื่อรับคนใหม่") % str(drop.get("name", "-")), UIKit.FS_SMALL, UIKit.C_ORANGE))
		"event":
			_actions.add_child(UIKit.wrap_label(Loc.t(str(run.event.th)), UIKit.FS, UIKit.C_TEXT))
			if not run.node_done:
				for i in (run.event.choices as Array).size():
					var k: int = i
					_actions.add_child(_btn(Loc.t(str(run.event.choices[i].th)), "chat", "green" if k == 0 else "gray", func(): run.pick_event(k), run.event_ok(k)))
		"raid":
			_actions.add_child(UIKit.wrap_label(Loc.t("กำลังยิงของเรา %d · โจร ~%d") % [int(run.gun_power()), int(run.raid_power())], UIKit.FS_SMALL, UIKit.C_DIM))
			if not run.node_done:
				_actions.add_child(_btn(Loc.t("ยิงสู้ (ได้เหล็ก)"), "rifle", "red", func(): run.fight()))
				_actions.add_child(_btn(Loc.t("เหยียบหนี (น้ำมัน -2)"), "flee", "yellow", func(): run.flee()))
		"boss":
			_actions.add_child(UIKit.wrap_label(Loc.t("Junk Foreman · พลังชีวิต %d%%") % int(run.boss_hp), UIKit.FS, UIKit.C_RED))
			_actions.add_child(_btn(Loc.t("ยิงใส่บอส"), "rifle", "red", func(): run.boss_round()))
		"rest":
			if not run.node_done:
				_actions.add_child(_btn(Loc.t("ซ่อมตัวถัง +30 (เหล็ก 6)"), "wrench", "green", func(): run.repair(), int(run.res.scrap) >= 6 and int(run.res.hull) < 100))
				for r in RunSim.ROOMS:
					var room: String = r
					var c := run.upgrade_cost(room)
					if c > 0:
						_actions.add_child(_btn(Loc.t("อัป%s เป็น L%d (เหล็ก %d)") % [Loc.t(RunSim.ROOM_TH[room]), int(run.rooms[room]) + 1, c], "up", "yellow", func(): run.upgrade(room), int(run.res.scrap) >= c))
			else:
				_actions.add_child(UIKit.wrap_label(Loc.t("ช่างทำงานเสร็จแล้ว"), UIKit.FS_SMALL, UIKit.C_DIM))
		"hospital":
			var healed := run.patients.filter(func(p): return p.healed).size()
			_actions.add_child(_btn(Loc.t("ส่งผู้ป่วยที่หายแล้ว (%d คน)") % healed, "heal", "green", func(): run.deliver(), healed > 0))
			var shop := UIKit.flow(3)
			for s in RunSim.SUPPLIES:
				var sid: String = s
				var b := UIKit.button(Loc.t(str(RunSim.SUPPLIES[s].th)) + " (5)", "gray", str(RunSim.SUPPLIES[s].icon))
				b.disabled = int(run.res.scrap) < 5
				b.pressed.connect(func():
					run.buy(sid)
					_rebuild())
				shop.add_child(b)
			_actions.add_child(UIKit.label(Loc.t("แลกเหล็กเป็นเวชภัณฑ์"), UIKit.FS_SMALL, UIKit.C_DIM))
			_actions.add_child(shop)


func _build_patients() -> void:
	_clear(_patients)
	_timer_bars = {}
	_patients.add_child(UIKit.header("PATIENTS", Loc.t("ผู้ป่วยบนรถ %d/%d เตียง") % [run.patients.size(), run.beds()]))
	if run.patients.is_empty():
		_patients.add_child(UIKit.wrap_label(Loc.t("ยังไม่มีผู้ป่วย"), UIKit.FS_SMALL, UIKit.C_DIM))
	for p in run.patients:
		_patients.add_child(_patient_card(p, false, false))


func _patient_card(p: Dictionary, offered: bool, t9: bool) -> PanelContainer:
	var card := UIKit.panel(UIKit.C_BG2, UIKit.C_GOLD if t9 else UIKit.C_LINE_DARK)
	var v := UIKit.vbox(2)
	card.add_child(v)
	var c: Dictionary = RunSim.CONDS[p.cond]
	var top := UIKit.hbox(4)
	v.add_child(top)
	top.add_child(UIKit.icon_rect(str(c.icon), 16))
	var nm := UIKit.label("%s (%d)" % [p.name, int(p.age)], UIKit.FS, UIKit.C_TEXT)
	nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(nm)
	if p.healed:
		top.add_child(UIKit.label(Loc.t("หายแล้ว"), UIKit.FS_SMALL, UIKit.C_GREEN))
	else:
		top.add_child(UIKit.label(Loc.t(RunSim.SEV[int(p.sev)]), UIKit.FS_SMALL, SEV_COLOR[int(p.sev)]))
	var line := Loc.t(str(c.th))
	if str(c.supply) != "":
		line += " · " + Loc.t("ใช้") + Loc.t(str(RunSim.SUPPLIES[c.supply].th))
	else:
		line += " · " + Loc.t("ต้องตรวจก่อน")
	if p.known and str(p.secret) != "":
		line += " · " + Loc.t(str(RunSim.SECRETS[p.secret]))
	elif not p.known:
		line += " · " + Loc.t("ยังไม่ได้ตรวจ")
	v.add_child(UIKit.label(line, UIKit.FS_SMALL, UIKit.C_DIM))
	if t9:
		v.add_child(UIKit.label(Loc.t("TRIAGE-9: รับคนนี้ (คุ้มที่สุดตามตัวเลข)"), UIKit.FS_SMALL, UIKit.C_GOLD))
	if not p.healed:
		var bar := UIKit.progress(UIKit.C_BLUE if p.treating else SEV_COLOR[int(p.sev)], 4)
		v.add_child(bar)
		var tl := UIKit.label("", UIKit.FS_SMALL, UIKit.C_DIM)
		v.add_child(tl)
		if not offered:
			_timer_bars[int(p.pid)] = [bar, tl]
		else:
			bar.value = float(p.timer) / float(c.step)
			tl.text = Loc.t("แย่ลงใน %d วิ") % int(ceil(float(p.timer)))
	var row := UIKit.flow(3)
	v.add_child(row)
	var pid := int(p.pid)
	if offered:
		var take := UIKit.button(Loc.t("รับขึ้นรถ"), "green", "people")
		take.disabled = run.free_beds() <= 0
		take.pressed.connect(func():
			run.take(pid)
			_rebuild())
		row.add_child(take)
		return card
	var acts := []
	if not p.known:
		acts.append([Loc.t("ตรวจ"), "eye", "blue", func(): run.diagnose(pid), true])
	if not p.healed and not p.treating:
		acts.append([Loc.t("รักษา"), str(c.icon), "green", func(): run.treat(pid), run.can_treat(p)])
		acts.append([Loc.t("ประคอง"), "food", "gray", func(): run.stabilize(pid), int(run.res.food) > 0])
	if run.phase == "node":
		acts.append([Loc.t("ทิ้งไว้"), "flee", "red", func(): run.leave(pid), true])
	for a in acts:
		var b := UIKit.button(a[0], a[2], a[1])
		b.disabled = not a[4]
		var fn: Callable = a[3]
		b.pressed.connect(func():
			fn.call()
			_rebuild())
		row.add_child(b)
	return card


# ------------------------------------------------------------------ drawing
## the ambulance with its three v3 rooms while driving / on the map, the node's art at a stop (TextureRects, the
## road is drawn)
class RunScene extends Control:
	var panel: RunPanel
	var _t := 0.0
	var _art: TextureRect
	var _car: Control
	var _rooms: Array = []
	var _lv: Array = []
	var _art_key := ""

	func _ready() -> void:
		texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		clip_contents = true
		_art = TextureRect.new()
		_art.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		_art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		_art.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(_art)
		_car = Control.new()
		_car.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_car.size = Vector2(319, 120)
		add_child(_car)
		for col in 3:
			var tr := TextureRect.new()
			tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			tr.stretch_mode = TextureRect.STRETCH_SCALE
			tr.position = Vector2((146.0 + 152.0 * col) * 0.5, 44.0)
			tr.size = Vector2(72, 48)
			tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
			_car.add_child(tr)
			_rooms.append(tr)
		var shell := TextureRect.new()
		shell.texture = load(RunPanel.SHELL)
		shell.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		shell.stretch_mode = TextureRect.STRETCH_SCALE
		shell.size = Vector2(319, 120)
		shell.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_car.add_child(shell)
		for col in 3:
			var l := UIKit.label("", UIKit.FP, UIKit.C_GOLD, true)
			l.position = Vector2((146.0 + 152.0 * col) * 0.5 + 2, 44.0)
			_car.add_child(l)
			_lv.append(l)

	func _process(delta: float) -> void:
		_t += delta
		var run := panel.run
		if run == null:
			return
		var art := _node_art(run)
		_art.visible = art != null
		_car.visible = art == null
		if art != null:
			_art.texture = art
			return
		for col in 3:
			var room: String = RunSim.ROOMS[col]
			var lv := int(run.rooms.get(room, 1))
			var d := V3Art.level(room, lv)
			(_rooms[col] as TextureRect).texture = V3Art.room_tex(room, str(d.get("file", "L1.png"))) if not d.is_empty() else null
			(_lv[col] as Label).text = "L%d" % lv
		var driving := run.phase == "drive"
		var bob := (1.0 if int(_t * 6.0) % 2 == 0 else 0.0) if driving else 0.0
		_car.position = Vector2(floorf((size.x - 319.0) * 0.5), floorf(size.y - 130.0) + bob)

	func _draw() -> void:
		draw_rect(Rect2(Vector2.ZERO, size), Color("0d0c0e"))
		var run := panel.run
		if run == null or _art.visible:
			return
		var driving := run.phase == "drive"
		draw_rect(Rect2(0, size.y - 12, size.x, 12), Color("24201e"))
		var off := fmod(_t * (120.0 if driving else 0.0), 24.0)
		for i in int(size.x / 24.0) + 2:
			draw_rect(Rect2(i * 24.0 - off, size.y - 6, 12, 2), Color("5c4e40"))

	func _node_art(run: RunSim) -> Texture2D:
		if run.phase != "node":
			return null
		var t := str(run.node(run.cur).type)
		var img := ""
		match t:
			"patient":
				img = "enc_wounded"
			"event":
				img = "ev_" + str(run.event.get("img", "cache"))
			"raid":
				img = "ev_raiders"
			"hospital":
				img = "enc_survivor"
			"boss":
				var tex = load("res://assets/bosses_v2/junk_foreman_walk.png")
				if tex == null:
					return null
				var at := AtlasTexture.new()
				at.atlas = tex
				at.region = Rect2(248 * (int(_t * 8.0) % 8), 0, 248, 252)
				return at
			_:
				return null
		if img != _art_key:
			_art_key = img
		var p := RunPanel.EV_DIR + img + ".png"
		return load(p) if ResourceLoader.exists(p) else null


## the act's node map: columns = layers left to right, lines = roads, the current node ringed
class RunMap extends Control:
	var panel: RunPanel

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST

	func _pos(n: Dictionary) -> Vector2:
		var cols := float(RunSim.LAYERS)
		var x := 10.0 + (size.x - 20.0) * float(n.layer) / (cols - 1.0)
		var of := float(n.of)
		var y := size.y * 0.5 if of <= 1.0 else 12.0 + (size.y - 24.0) * float(n.col) / (of - 1.0)
		return Vector2(x, y)

	func _draw() -> void:
		var run := panel.run
		if run == null:
			return
		draw_rect(Rect2(Vector2.ZERO, size), Color("161418"))
		var here := run.node(run.cur)
		for id in run.nodes:
			var n: Dictionary = run.nodes[id]
			for to in n.next:
				var hot: bool = int(n.id) == run.cur and run.phase == "map"
				draw_line(_pos(n), _pos(run.node(int(to))), UIKit.C_GOLD if hot else UIKit.C_LINE_DARK, 1.0)
		for id in run.nodes:
			var n: Dictionary = run.nodes[id]
			var p := _pos(n)
			var past := int(n.layer) < int(here.get("layer", 0))
			var col: Color = RunPanel.NODE_COLOR.get(str(n.type), UIKit.C_DIM)
			if past:
				col = col.darkened(0.6)
			var ic := Atlas.icon(str(RunSim.NODES[str(n.type)].icon))
			if ic:
				draw_rect(Rect2(p - Vector2(9, 9), Vector2(18, 18)), Color("0d0c0e"))
				draw_texture_rect(ic, Rect2(p - Vector2(8, 8), Vector2(16, 16)), false, Color(1, 1, 1, 0.45 if past else 1.0))
				draw_rect(Rect2(p - Vector2(9, 9), Vector2(18, 18)), col, false, 1.0)
			if int(n.id) == run.cur or int(n.id) == run.target:
				draw_rect(Rect2(p - Vector2(11, 11), Vector2(22, 22)), UIKit.C_WHITE, false, 1.0)
