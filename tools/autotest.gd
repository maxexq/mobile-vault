extends Node
## Dev-only smoke test (excluded from exports). Run:
##   godot --path . -- --autotest [--out=/abs/dir]
## Walks through every screen, fires events, fast-forwards the simulation, round-trips the save,
## takes screenshots, then quits. Errors show up in the console/log.

var main: Node
var out_dir := "user://autotest"
var n := 0
var _fails := 0
var _warlord_checks_completed := false
var _nextgen_crew_checks_completed := false

var _individual_auto_equip_checks_completed := false
var _squad_auto_pick_checks_completed := false
var _multi_salvage_checks_completed := false
var _gear_detail_checks_completed := false
var _event_progression_checks_completed := false
var _font_checks_completed := false
var _roaming_boss_checks_completed := false


func _activity_test() -> void:
	_legal_test_fixture()
	var original := Game.s.duplicate(true)
	var old_dev: Dictionary = Features.layers.dev.duplicate(true)
	var old_window := get_window().size
	Features.set_override("features", "activity_log", true)
	Tutorial.mark_tip("log")
	Game.s["activity_log"] = []
	Activity._start()
	var newcomer := Game.recruit_random()
	Activity._scan_crew()
	_check("activity: arrival names the new crew member", Activity.entries("crew").any(func(e): return str(e.text).contains(newcomer.name)))
	var item := Loot.roll_item("weapon", 6, 2, "hunting_rifle")
	Game.s.combat.auto_salvage = -1
	Loot.add_to_stash(item)
	_check("activity: real gear acquisition includes rarity and level", Activity.entries("loot").any(func(e): return e.data.base == "hunting_rifle" and not e.data.salvaged and str(e.text).contains("Lv.6")))
	Game.s.combat.auto_salvage = 5
	Loot.add_to_stash(Loot.roll_item("armor", 2, 0, "leather_jacket"))
	_check("activity: automatically salvaged gear is recorded", Activity.entries("loot").any(func(e): return e.data.get("salvaged", false)))
	Game.s.combat.auto_salvage = -1
	var d: Dictionary = Game.s.dwellers[0]
	d.happy = 18.0
	Activity.sample()
	var count := Activity.entries("crew").size()
	Activity.sample()
	_check("activity: stress logs once per transition", Activity.entries("crew").size() == count and Activity.stressed().has(d))
	d.happy = 75.0
	Activity.sample()
	_check("activity: recovery is recorded", Activity.entries("crew").size() == count + 1 and not Activity.stressed().has(d))
	Game.s.res.food = 0.0
	Activity.sample()
	_check("activity: shortages appear in warnings", Activity.entries("resources", true).any(func(e): return str(e.text).contains("อาหาร")))
	Activity._supplies = Activity.supplies()
	Game.s.res.scrap = float(Game.s.res.scrap) + 17.0
	Activity.flush_resources()
	_check("activity: resource totals aggregate actual net changes", Activity.entries("resources").any(func(e): return int(e.data.get("scrap", 0)) == 17))
	var json: Dictionary = JSON.parse_string(JSON.stringify(Game.s))
	Game.s = json
	_check("activity: history survives JSON save round-trip", Activity.entries().size() > 4 and Activity.entries("loot").size() == 2)
	var was_telemetry := bool(Settings.get_value("telemetry"))
	Settings.set_value("telemetry", true)
	Features.set_override("features", "activity_cloud", true)
	Features.set_override("features", "cloud_logs", true)
	Activity.record("event", "ทดสอบคิวกิจกรรม", "info", {"test": true}, "monitoring.test")
	var cloud_rows := Trace.filtered("activity")
	_check("activity: remote events use the existing telemetry queue", not cloud_rows.is_empty() and cloud_rows[-1].msg == "monitoring.test" and cloud_rows[-1].data.detail.test)
	var remote_count := cloud_rows.size()
	Settings.set_value("telemetry", false)
	Activity.record("event", "opted out")
	_check("activity: player opt-out stops new remote activity", Trace.filtered("activity").size() == remote_count)
	Settings.set_value("telemetry", true)
	Features.set_override("features", "activity_cloud", false)
	Activity.record("event", "remote disabled")
	_check("activity: remote switch off still keeps local history", Trace.filtered("activity").size() == remote_count and Activity.entries()[-1].text == "remote disabled")
	Settings.set_value("telemetry", was_telemetry)
	Features.set_override("features", "activity_log", false)
	var before := Activity.entries().size()
	Activity.record("event", "disabled")
	_check("activity: feature off preserves history and stops recording", Activity.entries().size() == before)
	Features.set_override("features", "activity_log", true)
	Features.set_override("tune", "activity.keep", 50)
	for i in 60:
		Activity.record("event", "ทดสอบลำดับ %d" % i)
	_check("activity: history is bounded and keeps the newest entry", Activity.entries().size() == 50 and Activity.entries()[-1].text == "ทดสอบลำดับ 59")
	Game.s = original.duplicate(true)
	Features.layers.dev = old_dev.duplicate(true)
	Features._save_dev()
	Features.changed.emit()
	Game.s["activity_log"] = []
	# Keep random road events and first-use tips out of the activity preview.
	Game.s.traveling = false
	Game.s.event_t = 99999.0
	for key in Tutorial.TIPS:
		Tutorial.mark_tip(key)
	main.hud.event_popup.close()
	main.hud.tip_card.dismiss()
	Activity._start()
	Dev.activity_test()
	main.hud.open_panel("log")
	var panel: LogPanel = main.hud.panels.log
	panel.tab = "activity"
	panel.refresh()
	get_window().size = Vector2i(405, 720)
	await wait(0.5)
	_check("activity: opens from Log with live resources and stress", panel.activity_feed.is_visible_in_tree() and panel.activity_feed._stress.text.contains(str(Game.s.dwellers[0].name)))
	await shot("activity_portrait")
	panel.activity_feed.select_filter("loot")
	await wait(0.2)
	_check("activity: category filter shows only gear", panel.activity_feed._rows.get_child_count() == Activity.entries("loot").size())
	await shot("activity_loot")
	panel.activity_feed.select_filter("")
	for i in 45:
		Activity.record("event", "รายการทดสอบการเลื่อน %d" % i)
	await wait(0.3)
	panel.activity_feed._scroll.scroll_vertical = 120
	await wait(0.1)
	var offset := panel.activity_feed._scroll.scroll_vertical
	Activity.record("event", "รายการใหม่ระหว่างอ่านย้อนหลัง")
	await wait(0.2)
	_check("activity: new entries do not move older history", offset > 0 and panel.activity_feed._scroll.scroll_vertical == offset and panel.activity_feed._new.visible)
	panel.activity_feed._new.pressed.emit()
	await wait(0.2)
	_check("activity: new-entry button returns to latest", panel.activity_feed._scroll.scroll_vertical == 0 and not panel.activity_feed._new.visible)
	# Leave a small readable set of real outcomes for the requested interactive preview.
	Game.s["activity_log"] = []
	Activity._start()
	Dev.activity_test()
	panel.activity_feed.select_filter("")
	get_window().size = Vector2i(1280, 720)
	await wait(0.5)
	_check("activity: landscape window stays inside viewport", panel.box.position.x >= 0 and panel.box.position.y >= 0 and panel.box.size.x <= panel.get_viewport_rect().size.x)
	await shot("activity_landscape")
	if "--activity-preview" in OS.get_cmdline_user_args():
		Game.s.traveling = false
		Dev.flags["no_events"] = true
		Game.s.event_t = 99999.0
		return
	panel.close()
	Game.s = original
	Features.layers.dev = old_dev
	Features._save_dev()
	Features.changed.emit()
	Activity._start()
	Game._emit_all(true)
	get_window().size = old_window
	await wait(0.2)


## MV-589: explicit non-binding consent fixture for the existing fake-network test groups.
func _legal_test_fixture() -> void:
	var d: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(LegalPolicy.PATH))
	d.status = "published"
	d.reviewed_for_publication = true
	d.effective_date = "2026-10-29"
	d.terms_version = "TEST-ONLY-terms-1"
	d.privacy_version = "TEST-ONLY-privacy-1"
	d.controller = {"name": "TEST ONLY — no actual operator", "email": "test@example.invalid", "contact_address": "TEST ONLY"}
	d.retention = {"account": "TEST ONLY", "diagnostics": "TEST ONLY", "analytics": "TEST ONLY", "backups": "TEST ONLY"}
	d.transfer_safeguards = "TEST ONLY — no real data transmission"
	LegalPolicy.document_override = d
	LegalPolicy.record_choices(true, true)


func _legal_notice_test() -> void:
	var original_game := Game.s.duplicate(true)
	var original_account := Account.a.duplicate(true)
	var original_save := Save.read()
	var prefs := Settings.v.duplicate(true)
	var override := LegalPolicy.document_override.duplicate(true)
	var features: Dictionary = Features.layers.dev.duplicate(true)
	var old_size := get_window().size
	var original_environment := BuildInfo._env
	var old_state := Cloud.state
	var old_meta := Cloud.meta.duplicate(true)
	var old_transport: Callable = Analytics.transport
	var old_keys := [Analytics.game_key, Analytics.secret_key, Analytics.proxy]
	var old_queue := Analytics.queue.duplicate(true)
	var was_started := Game.started
	var title_visible: bool = main.hud.title_screen.visible
	var panel: LegalPanel = main.hud.legal_panel
	var calls := []
	Analytics.transport = func(route, _body, _auth): calls.append(route); return 200
	Analytics.set_keys("legal-test", "", "/api/ga")
	Features.set_override("features", "legal_notice", true)
	LegalPolicy.document_override = {}
	Settings.set_value("legal_consent", {})
	Settings.set_value("telemetry", true) # simulate the old default opt-out preference
	Cloud.meta.log_notice = true
	Cloud.state = Cloud.State.OK
	_check("legal: provider fields intentionally blank and draft cannot bind", LegalPolicy.document().status == "draft" and LegalPolicy.document().controller.values().all(func(v): return str(v) == "") and not LegalPolicy.publication_ready())
	_check("legal: old telemetry flag and shown toast are not consent", not Telemetry.active() and not Analytics.allowed())
	Analytics.design("Test:BeforeConsent")
	Analytics.flush()
	_check("legal: no analytics queued or transmitted before choice", Analytics.queue.is_empty() and calls.is_empty())
	var receipt0 := JSON.stringify(LegalPolicy.receipt())
	main.hud.open_settings()
	main.hud.open_legal()
	await wait(0.4)
	_check("legal: reachable from title/settings as a draft", panel.is_open and panel.is_draft() and _find_text(panel, "ฉบับร่าง"))
	_check("legal: optional choices start unchecked", not panel.diagnostics_checked and not panel.analytics_checked)
	panel.section = "privacy"
	panel.refresh()
	_check("legal: complete privacy copy includes blank identity and retention", _find_text(panel, "[ชื่อผู้ให้บริการ") and _find_text(panel, "ระยะเวลาเก็บข้อมูล"))
	panel.section = "summary"
	panel.refresh()
	(panel._choices.analytics.control as ChoiceButton).pressed.emit()
	panel.accept_button.pressed.emit()
	await wait(0.2)
	_check("legal: draft interaction never saves consent or enables upload", not panel.is_open and JSON.stringify(LegalPolicy.receipt()) == receipt0 and calls.is_empty() and not Analytics.allowed())
	# A published fixture is strictly isolated and cannot contact a real service.
	_legal_test_fixture()
	var document := LegalPolicy.document_override.duplicate(true)
	Settings.set_value("legal_consent", {})
	Settings.set_value("telemetry", false)
	for environment in ["dev", "staging"]:
		BuildInfo._env = environment
		_check("legal: %s never automatically prompts" % environment, not LegalPolicy.needs_acceptance())
	for environment in ["uat", "prod"]:
		BuildInfo._env = environment
		_check("legal: %s requires acceptance for a complete published notice" % environment, LegalPolicy.needs_acceptance())
	BuildInfo._env = "uat"
	_check("legal: published fixture requires first acceptance", LegalPolicy.publication_ready() and LegalPolicy.needs_acceptance())
	# Earlier cloud tests may have left the title open with no local save.
	if not Game.s.has("rooms"):
		Game.setup_default_state()
	Game.s.saved_at = Cloud.now()
	Save.write(Account.envelope(Game.s))
	Game.started = false
	main.hud.title_screen.visible = true
	main.hud.title_screen.modulate = Color.WHITE
	main.hud.title_screen._go(false)
	await wait(0.3)
	_check("legal: first start is gated without destroying the save", panel.is_open and main.hud.title_screen.visible and not Game.started and Save.has_save())
	_check("legal: terms start unchecked and primary action disabled", not panel.terms_checked and panel.accept_button.disabled)
	panel.decline_button.pressed.emit()
	await wait(0.2)
	_check("legal: declining keeps title and grants no sharing", main.hud.title_screen.visible and not Game.started and not LegalPolicy.accepted())
	main.hud.title_screen._go(false)
	await wait(0.2)
	(panel._choices.terms.control as ChoiceButton).pressed.emit()
	_check("legal: accepting terms does not select optional purposes", not panel.accept_button.disabled and not panel.diagnostics_checked and not panel.analytics_checked)
	panel.accept_button.pressed.emit()
	await wait(0.7)
	_check("legal: mandatory terms can be accepted while both optional purposes stay off", LegalPolicy.accepted() and Game.started and not Telemetry.active() and not Analytics.allowed())
	var saved: Dictionary = JSON.parse_string(Save.read_key(Settings.KEY, Settings.FILE_PATH))
	_check("legal: receipt persists versions, time and explicit false choices", saved.legal_consent.terms_version == document.terms_version and float(saved.legal_consent.accepted_at) > 0.0 and saved.legal_consent.diagnostics == false and saved.legal_consent.analytics == false)
	Settings.apply_remote({"telemetry": true, "legal_consent": {"diagnostics": true, "analytics": true}})
	_check("legal: a remote/imported settings object cannot grant consent", not LegalPolicy.allows("diagnostics") and not LegalPolicy.allows("analytics"))
	Trace.rec("session", "legal test entry before granting diagnostics")
	LegalPolicy.record_choices(true, false)
	Cloud.state = Cloud.State.OK
	_check("legal: diagnostics choice is independent of analytics", Telemetry.active() and not Analytics.allowed())
	_check("legal: logs before grant are excluded from the upload cursor", not Telemetry.pending().any(func(e): return str(e.msg) == "legal test entry before granting diagnostics"))
	LegalPolicy.record_choices(false, true)
	Cloud.meta.log_notice = true
	Analytics.start_session()
	Analytics.design("Test:AfterConsent")
	_check("legal: analytics choice is independent of diagnostics", Analytics.allowed() and not Telemetry.active() and not Analytics.queue.is_empty() and calls.has("init"))
	var call_count := calls.size()
	LegalPolicy.withdraw_all()
	Analytics.flush()
	_check("legal: withdrawal immediately clears unsent queue and optional identifier", Analytics.queue.is_empty() and str(Analytics._meta.uid) == "" and calls.size() == call_count and not Telemetry.active())
	_check("legal: withdrawal preserves accepted service terms", LegalPolicy.accepted())
	LegalPolicy.record_choices(true, true)
	Settings.reset_defaults()
	_check("legal: resetting preferences withdraws sharing without erasing terms", LegalPolicy.accepted() and not LegalPolicy.allows("diagnostics") and not LegalPolicy.allows("analytics"))
	LegalPolicy.document_override.privacy_version = "TEST-ONLY-privacy-2"
	_check("legal: a new policy version cannot silently reuse old choices", LegalPolicy.needs_acceptance() and not Analytics.allowed() and not Telemetry.active())
	LegalPolicy.document_override = document
	LegalPolicy.withdraw_all()
	# Preview is non-binding, including keyboard/finger dismissal and scroll behaviour.
	Dev.legal_notice_preview()
	panel.section = "privacy"
	panel.refresh()
	for window_size in [Vector2i(405, 720), Vector2i(640, 360), Vector2i(1280, 720)]:
		get_window().size = window_size
		await wait(0.4)
		var bounds := Rect2(Vector2.ZERO, panel.get_viewport_rect().size)
		_check("legal: frame and sticky actions fit %s" % str(window_size), bounds.encloses(panel.box.get_global_rect()) and panel.box.get_global_rect().encloses(panel.accept_button.get_global_rect()))
		await shot("legal_privacy_%dx%d" % [window_size.x, window_size.y])
	var touch := Input.emulate_touch_from_mouse
	Input.emulate_touch_from_mouse = true
	var start := panel._scroll.get_global_rect().get_center()
	await _finger(70, start, true)
	await _fingers_drag([70], [start], [start - Vector2(0, 100)], 12)
	await _finger(70, start - Vector2(0, 100), false)
	await wait(0.3)
	_check("touch: long legal text scrolls and does not dismiss", panel._scroll.scroll_vertical > 30 and panel.is_open)
	var pos := (panel.accept_button if panel.is_draft() else panel.decline_button).get_global_rect().get_center()
	await _finger(71, pos, true)
	await _finger(71, pos, false)
	await wait(0.2)
	_check("touch: legal sticky action dismisses without a ghost finger", not panel.is_open and main._touches.is_empty())
	Input.emulate_touch_from_mouse = touch
	LegalPolicy.document_override = {}
	Dev.legal_notice_preview()
	get_window().size = Vector2i(405, 720)
	await wait(0.3)
	await shot("legal_summary_draft")
	var key := InputEventKey.new()
	key.keycode = KEY_ESCAPE
	key.pressed = true
	Input.parse_input_event(key)
	await wait(0.2)
	_check("legal: Escape only closes a draft", not panel.is_open and not LegalPolicy.accepted())
	Settings.v = prefs
	Settings.persist()
	LegalPolicy.document_override = override
	Features.layers.dev = features
	Features._save_dev()
	Features.changed.emit()
	Analytics.transport = old_transport
	Analytics.set_keys(old_keys[0], old_keys[1], old_keys[2])
	Analytics.queue = old_queue
	if original_save.is_empty():
		Save.wipe()
	else:
		Save.write(original_save)
	Game.s = original_game
	Account.a = original_account
	if not original_game.is_empty():
		Account.attach(Game.s)
	Cloud.state = old_state
	Cloud.meta = old_meta
	Game.started = was_started
	main.hud.title_screen.visible = title_visible
	BuildInfo._env = original_environment
	get_window().size = old_size
	await wait(0.2)


## MV-587: actual credited balances, reload-once receipt and responsive/touch dismissal.
func _offline_summary_test() -> void:
	var original := Game.s.duplicate(true)
	var account := Account.a.duplicate(true)
	var overrides: Dictionary = Features.layers.dev.duplicate(true)
	var old_size := get_window().size
	var panel: OfflineSummary = main.hud.offline_summary
	Game.set_process(false)
	Combat.set_process(false)
	Features.set_override("features", "offline_summary", true)
	Features.set_override("features", "anticheat", false)
	Game.new_game()
	_no_events()
	var before := (Game.s.res as Dictionary).duplicate()
	var life0 := float(Account.a.life.get("sim_sec", 0.0))
	var receipt := Game._offline_progress(61.5)
	_check("offline summary: fractional interval never over-simulates", is_equal_approx(float(Account.a.life.sim_sec) - life0, 61.5))
	_check("offline summary: scrap includes combat after storage cap", is_equal_approx(float(receipt.resources.scrap), float(Game.s.res.scrap) - float(before.scrap)) and int(receipt.combat.get("kills", 0)) > 0)
	_check("offline summary: every resource delta matches inventory", (Game.s.res as Dictionary).keys().all(func(k): return is_equal_approx(float(receipt.resources[k]), float(Game.s.res[k]) - float(before[k]))))
	Game.s.res.scrap = Game.cap("scrap")
	var full := Game._offline_progress(60.0)
	_check("offline summary: full storage does not promise discarded scrap", is_zero_approx(float(full.resources.scrap)))
	Game.s.squad = [-1, -1, -1]
	var empty := Game._offline_progress(31.0)
	_check("offline summary: no squad has no defence rewards", empty.combat.is_empty())
	# Test the actual continue/load entry point and its persisted timestamp.
	Game.new_game()
	Game.s.saved_at = Cloud.now() - 120.0
	Save.write(Account.envelope(Game.s))
	_check("offline summary: saved game loads", Game.load_game())
	_check("offline summary: welcome-back window opens automatically", panel.is_open and main.hud.any_modal_open() and float(panel.report.seconds) >= 119.0)
	var saved := Account.unwrap(Save.read())
	_check("offline summary: credited progress saved before receipt", Cloud.now() - float(saved.main.saved_at) < 2.0 and is_equal_approx(float(saved.main.res.scrap), float(Game.s.res.scrap)))
	var res0 := JSON.stringify(Game.s.res)
	panel.continue_button.pressed.emit()
	_check("offline summary: continue only dismisses, never grants again", not panel.is_open and JSON.stringify(Game.s.res) == res0)
	await wait(0.2)
	Game.load_game()
	_check("offline summary: immediate reload cannot repeat receipt or rewards", not panel.is_open and JSON.stringify(Game.s.res) == res0)
	Game.s.saved_at = Cloud.now() - float(Data.OFFLINE_CAP_SEC) - 3600.0
	Save.write(Account.envelope(Game.s))
	Game.load_game()
	_check("offline summary: long absence shows credited cap", panel.is_open and is_equal_approx(float(panel.report.seconds), float(Data.OFFLINE_CAP_SEC) * Modes.mul("offline")) and float(panel.report.away_seconds) > float(panel.report.seconds) and _find_text(panel, "คำนวณความคืบหน้าสูงสุด"))
	panel.close()
	await wait(0.2)
	Features.set_override("features", "offline_summary", false)
	Game.s.saved_at = Cloud.now() - 60.0
	Save.write(Account.envelope(Game.s))
	var life1 := float(Account.a.life.sim_sec)
	Game.load_game()
	_check("offline summary: switch off retains progress without window", not panel.is_open and float(Account.a.life.sim_sec) > life1 + 59.0)
	Features.set_override("features", "offline_summary", true)
	# GOD preview is display-only and demonstrates supplies, items, completed builds and cap.
	Dev.offline_summary_preview()
	panel.report.gear = [Loot.roll_item("weapon", 3, 2, "hunting_rifle")]
	panel.refresh()
	_check("offline summary: preview shows item, construction and gear", _find_text(panel, Data.item_name("stimpack")) and _find_text(panel, "ก่อสร้างเสร็จ") and _find_text(panel, "Lv.3"))
	var snapshot := JSON.stringify(Game.s.res)
	for viewport_size in [Vector2i(360, 640), Vector2i(640, 360), Vector2i(1280, 720)]:
		get_window().size = viewport_size
		await wait(0.4)
		var bounds := Rect2(Vector2.ZERO, panel.get_viewport_rect().size)
		_check("offline summary: window and sticky continue fit %s" % str(viewport_size), bounds.encloses(panel.box.get_global_rect()) and panel.box.get_global_rect().encloses(panel.continue_button.get_global_rect()))
		await shot("offline_summary_%dx%d" % [viewport_size.x, viewport_size.y])
	var pos := panel.continue_button.get_global_rect().get_center()
	# the economy keeps running while the window is up (resizes + screenshots above take ~1.5 s, long enough for a
	# production tick or a raid to change supplies): take the "no rewards granted again" snapshot right before the tap
	snapshot = JSON.stringify(Game.s.res)
	await _finger(0, pos, true)
	await _finger(0, pos, false)
	var res_after := JSON.stringify(Game.s.res)
	await wait(0.2)
	_check("offline summary: real finger dismisses and releases gesture", not panel.is_open and main._touches.is_empty())
	_check("offline summary: dismissing grants nothing again", res_after == snapshot)
	Dev.offline_summary_preview()
	var esc := InputEventKey.new()
	esc.keycode = KEY_ESCAPE
	esc.pressed = true
	Input.parse_input_event(esc)
	await wait(0.2)
	_check("offline summary: keyboard dismisses", not panel.is_open)
	await _offline_summary_touch_test()
	Game.s = original
	Account.a = account
	Account.attach(Game.s)
	Features.layers.dev = overrides
	Features._save_dev()
	Features.changed.emit()
	get_window().size = old_size
	Game.set_process(true)
	Combat.set_process(true)
	Game.save_game()
	Game._emit_all(true)
	await wait(0.2)


func _check(label: String, ok: bool) -> void:
	print("[autotest] %s %s" % ["PASS" if ok else "FAIL", label])
	if not ok:
		_fails += 1


## MV-729: data-driven loops (balance sims, per-crew/per-item sweeps) record each case with _fold and report one
## check per label from _fold_flush, so the count reflects rules, not loop size. Every case still runs; a failing
## label lists its failing cases on the next line.
var _folds := {}  # label -> [cases run, failing case names]

func _fold(label: String, ok: bool, case_name: String) -> void:
	if not _folds.has(label):
		_folds[label] = [0, []]
	_folds[label][0] += 1
	if not ok:
		_folds[label][1].append(case_name)


func _fold_flush() -> void:
	for label in _folds:
		var failed: Array = _folds[label][1]
		_check("%s (%d cases)" % [label, int(_folds[label][0])], failed.is_empty())
		if not failed.is_empty():
			print("[autotest]   failing cases (%d): %s" % [failed.size(), ", ".join(PackedStringArray(failed.slice(0, 24)))])
	_folds = {}


## prints the summary CI looks for and exits non-zero when a check failed (MV-110)
func _finish() -> void:
	print("[autotest] DONE fails=%d" % _fails)
	get_tree().quit(1 if _fails > 0 else 0)


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out_dir = a.substr(6)
	DirAccess.make_dir_recursive_absolute(out_dir)
	_run()


func shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	n += 1
	img.save_png("%s/%02d_%s.png" % [out_dir, n, name])
	print("[autotest] shot ", name)


func wait(t: float) -> void:
	await get_tree().create_timer(t).timeout


var _trace_start_env := false

func _run() -> void:
	# read at boot: the trace keeps only the last Trace.MAX entries, and a full run pushes "start" out before the env check
	_trace_start_env = Trace.entries.any(func(e): return str(e.msg) == "start" and str(e.get("data", {}).get("env", "")) == "dev")
	Save.wipe()
	# MV-721: the older tests were written for the 4-vehicle ladder (bus, train, 4-5 floor rig). Pin road_train off
	# in the build layer, under every dev override, so clear_overrides() keeps it; _road_train_test turns it on.
	var bl: Dictionary = Features.layers.build
	if not bl.has("features"):
		bl["features"] = {}
	bl.features["road_train"] = false
	# MV-767: the older gear / loot checks were written for the MV-473 tile and drops without set pieces; pin both new
	# switches off under the dev layer, _gear_sets_test turns them on for itself
	bl.features["gear_sets"] = false
	bl.features["gear_frame64"] = false
	# MV-778: the older crew / recruit checks were written for random recruits; _lore_crew_test turns the cast on itself
	bl.features["lore_crew"] = false
	if "--only=legal" not in OS.get_cmdline_user_args():
		_legal_test_fixture()
	# road events wait for an answer during the run (the scripted taps would otherwise start their clock and a random
	# event could time out in the middle of another test); _qte_test turns the clock on for itself (MV-134)
	Settings.set_value("event_timer", "off")
	# MV-604: the idle frame cap would halve the frames of every quiet test and move Engine.max_fps under the settings
	# checks; _battery_test turns it on for itself
	main.idle_cap_allowed = false
	# MV-715: the ambulance starts with 1 floor; the older checks assume the 2-floor van (slots 0-5), _world_v2_test
	# checks the real 1-floor start
	Game.test_van_floors = 2
	await wait(1.2)
	await shot("title")
	_check("audio: the lo-fi title music plays on the title screen", Sound.is_playing("title_lofi") or not Sound.bgm_on())
	_title_backdrop_test()
	main.hud.title_screen._settings_btn.pressed.emit()
	await wait(0.6)
	_check("settings: title menu button opens it", main.hud.settings_panel.is_open and main.hud.settings_panel.visible)
	await shot("title_settings")
	main.hud.settings_panel.close()
	await wait(0.3)
	main.hud.title_screen._go(true)
	await wait(2.5)
	_button_skin_contract_test()
	if "--only=offline_summary" in OS.get_cmdline_user_args():
		Tutorial.skip()
		await _offline_summary_test()
		_finish()
		return
	if "--only=god_fit" in OS.get_cmdline_user_args():
		Tutorial.skip()
		Dev.unlocked = true
		await _god_fit_test()
		main.hud.panels.god.close()
		_finish()
		return
	if "--only=settings_privacy" in OS.get_cmdline_user_args():
		Tutorial.skip()
		await _settings_privacy_test()
		_finish()
		return
	if "--only=privacy_backends" in OS.get_cmdline_user_args():
		Tutorial.skip()
		await _logs_test()
		await _analytics_test()
		await _outbox_test()
		await _activity_test()
		_finish()
		return
	if "--only=legal" in OS.get_cmdline_user_args():
		Tutorial.skip()
		if "--legal-empty-save" in OS.get_cmdline_user_args():
			Game.started = false
			Save.wipe()
		await _legal_notice_test()
		_finish()
		return
	if "--only=nextgen_crew" in OS.get_cmdline_user_args():
		Tutorial.skip()
		await _nextgen_crew_test()
		_check("nextgen crew: all checks completed", _nextgen_crew_checks_completed)
		_finish()
		return
	if "--only=event_progression" in OS.get_cmdline_user_args():
		Tutorial.skip()
		await _event_progression_test()
		_check("event progression: all checks completed", _event_progression_checks_completed)
		_finish()
		return
	if "--only=warlord" in OS.get_cmdline_user_args():
		Tutorial.skip()
		await _warlord_test()
		_check("warlord: all progression checks completed", _warlord_checks_completed)
		_finish()
		return
	if "--only=gear_detail" in OS.get_cmdline_user_args():
		Tutorial.skip()
		await _gear_detail_test()
		_check("gear detail: all checks completed", _gear_detail_checks_completed)
		_finish()
		return
	if "--only=multi_salvage" in OS.get_cmdline_user_args():
		Tutorial.skip()
		await _multi_salvage_test()
		_check("multi salvage: all checks completed", _multi_salvage_checks_completed)
		_finish()
		return
	if "--only=squad_auto_pick" in OS.get_cmdline_user_args():
		Tutorial.skip()
		await _squad_auto_pick_test()
		_check("squad auto pick: all checks completed", _squad_auto_pick_checks_completed)
		_finish()
		return
	if "--only=individual_auto_equip" in OS.get_cmdline_user_args():
		Tutorial.skip()
		await _individual_auto_equip_test()
		_check("individual gear: all checks completed", _individual_auto_equip_checks_completed)
		_finish()
		return
	if "--only=roaming_boss" in OS.get_cmdline_user_args():
		Tutorial.skip()
		await _roaming_boss_test()
		_check("roaming boss: all combat and economy checks completed", _roaming_boss_checks_completed)
		_finish()
		return
	if "--only=fonts" in OS.get_cmdline_user_args():
		Tutorial.skip()
		await _smooth_ui_text_test()
		_check("fonts: rendering and layout checks completed", _font_checks_completed)
		_finish()
		return
	if "--only=settings" in OS.get_cmdline_user_args():
		Tutorial.skip()
		# MV-779: the full run reaches the settings test at 1280x640; at the boot size (405x720, UI scale 1)
		# "defaults restored" can't tell the pixel scale apart
		get_window().size = Vector2i(1280, 640)
		await wait(0.6)
		await _settings_test()
		_finish()
		return
	if "--only=activity" in OS.get_cmdline_user_args():
		Tutorial.skip()
		await _activity_test()
		if "--activity-preview" in OS.get_cmdline_user_args():
			DisplayServer.window_set_title("Apocarlypse — Activity Log Preview (test save)")
			print("[autotest] ACTIVITY PREVIEW ready fails=%d" % _fails)
			return
		_finish()
		return
	if "--only=features" in OS.get_cmdline_user_args():
		Tutorial.skip()
		await _features_test()
		_finish()
		return
	if "--only=confirm" in OS.get_cmdline_user_args():
		Tutorial.skip()
		if "--confirm-ui-sequence" in OS.get_cmdline_user_args():
			get_window().size = Vector2i(1280, 640)
			await wait(0.6)
			await _touch_test()
			await _settings_test()
		await _confirm_actions_test()
		_finish()
		return
	if "--only=buttons" in OS.get_cmdline_user_args():
		Tutorial.skip()
		await _button_skin_menu_test()
		_finish()
		return
	if "--only=background" in OS.get_cmdline_user_args():
		Tutorial.skip()
		await _parallax_v2_test()
		_finish()
		return
	if "--only=weather_v2" in OS.get_cmdline_user_args():
		Tutorial.skip()
		await _weather_v2_test()
		_finish()
		return
	if "--only=parallax_v2" in OS.get_cmdline_user_args():
		Tutorial.skip()
		await _parallax_v2_test()
		_finish()
		return
	if "--only=event_art_v2" in OS.get_cmdline_user_args():
		Tutorial.skip()
		await _event_art_v2_test()
		_finish()
		return
	if "--only=landmarks_v2" in OS.get_cmdline_user_args():
		Tutorial.skip()
		await _landmarks_v2_test()
		_finish()
		return
	if "--only=exp_scene_v2" in OS.get_cmdline_user_args():
		Tutorial.skip()
		await _exp_scene_v2_test()
		_finish()
		return
	if "--only=enc_art_v2" in OS.get_cmdline_user_args():
		Tutorial.skip()
		await _enc_art_v2_test()
		_finish()
		return
	if "--only=ui_v5" in OS.get_cmdline_user_args():
		Tutorial.skip()
		await _ui_v5_test()
		_finish()
		return
	if "--only=rooms_v3" in OS.get_cmdline_user_args():
		Tutorial.skip()
		await _rooms_v3_test()
		_finish()
		return
	if "--only=pets_v3" in OS.get_cmdline_user_args():
		Tutorial.skip()
		await _pets_v3_test()
		_finish()
		return
	if "--only=crew_portraits_v3" in OS.get_cmdline_user_args():
		Tutorial.skip()
		await _crew_portraits_v3_test()
		_finish()
		return
	if "--only=crew_portrait_moods" in OS.get_cmdline_user_args():
		Tutorial.skip()
		await _crew_portrait_moods_test()
		_finish()
		return



	if "--only=vault_preview_v3" in OS.get_cmdline_user_args():
		Tutorial.skip()
		await _vault_preview_v3_test()
		_finish()
		return
	if "--only=world_v2" in OS.get_cmdline_user_args():
		Tutorial.skip()
		await _world_v2_test()
		_finish()
		return
	if "--only=bastion" in OS.get_cmdline_user_args():
		Tutorial.skip()
		await _bastion_test()
		_finish()
		return
	if "--only=decker" in OS.get_cmdline_user_args():
		Tutorial.skip()
		await _decker_test()
		_finish()
		return
	if "--only=ambulance_pup" in OS.get_cmdline_user_args():
		Tutorial.skip()
		await _ambulance_pup_test()
		_finish()
		return
	if "--only=road_train" in OS.get_cmdline_user_args():
		Tutorial.skip()
		await _road_train_test()
		_finish()
		return
	if "--only=vehicle_anim" in OS.get_cmdline_user_args():
		Tutorial.skip()
		await _vehicle_anim_test()
		_finish()
		return
	if "--only=mods_v3_only" in OS.get_cmdline_user_args():
		Tutorial.skip()
		await _mods_v3_only_test()
		_finish()
		return
	if "--only=ambulance_mods" in OS.get_cmdline_user_args():
		Tutorial.skip()
		await _ambulance_mods_test()
		_finish()
		return
	if "--only=ambulance_v3" in OS.get_cmdline_user_args():
		Tutorial.skip()
		await _ambulance_v3_test()
		_finish()
		return
	if "--only=icons" in OS.get_cmdline_user_args():
		Tutorial.skip()
		await _icon_art_test()
		await _icons_v2_test()
		_finish()
		return
	if "--only=free_cam" in OS.get_cmdline_user_args():
		Tutorial.skip()
		get_window().size = Vector2i(780, 1688)
		await wait(1.5)
		await _free_cam_test()
		get_window().size = Vector2i(1280, 640)
		await wait(1.2)
		await _free_cam_test()
		get_window().size = Vector2i(2560, 1440)
		await wait(1.2)
		await _free_cam_test()
		get_window().size = Vector2i(2532, 1170)      # iPhone 13 landscape at 3x (Parames's black box in the sky)
		await wait(1.2)
		await _free_cam_test()
		_finish()
		return
	if "--only=touch" in OS.get_cmdline_user_args():
		Tutorial.skip()
		# the full run reaches the touch test in this landscape window; at the default 405x720 the UI scale is 1,
		# so wide = normal = auto and the pinch checks have no zoom level to step to (MV-172)
		get_window().size = Vector2i(1280, 640)
		await wait(1.2)
		await _touch_test()
		_finish()
		return
	if "--only=large" in OS.get_cmdline_user_args():
		Tutorial.skip()
		await _large_room_test()
		_finish()
		return
	if "--only=ambience" in OS.get_cmdline_user_args():
		Tutorial.skip()
		await _ambience_test()
		_finish()
		return
	if "--only=version" in OS.get_cmdline_user_args():
		await _version_test()
		_finish()
		return
	if "--only=anticheat" in OS.get_cmdline_user_args():
		Tutorial.skip()
		await _anticheat_test()
		_finish()
		return
	if "--only=tips" in OS.get_cmdline_user_args():
		await _tips_test()
		_finish()
		return
	if "--only=checkpoint" in OS.get_cmdline_user_args():
		Tutorial.skip()
		_checkpoint_test()
		_finish()
		return
	if "--only=engine_bay" in OS.get_cmdline_user_args():
		Tutorial.skip()
		await _engine_bay_test()
		_finish()
		return
	if "--only=engine_art_v2" in OS.get_cmdline_user_args():
		Tutorial.skip()
		await _engine_art_v2_test()
		_finish()
		return
	if "--only=engine_rest" in OS.get_cmdline_user_args():
		Tutorial.skip()
		await _engine_rest_test()
		_finish()
		return
	if "--only=analytics" in OS.get_cmdline_user_args():
		Tutorial.skip()
		await _analytics_test()
		_finish()
		return
	if "--only=outbox" in OS.get_cmdline_user_args():
		Tutorial.skip()
		await _outbox_test()
		_finish()
		return
	if "--only=window_fit" in OS.get_cmdline_user_args():
		Tutorial.skip()
		await _window_fit_test()
		_finish()
		return
	if "--only=trait_cards" in OS.get_cmdline_user_args():
		Tutorial.skip()
		await _trait_cards_test()
		_finish()
		return
	if "--only=gear_slots" in OS.get_cmdline_user_args():
		Tutorial.skip()
		await _gear_slots_test()
		_finish()
		return
	if "--only=perf" in OS.get_cmdline_user_args():
		Tutorial.skip()
		await _perf_test()
		_finish()
		return
	if "--only=web_perf" in OS.get_cmdline_user_args():
		Tutorial.skip()
		await _web_perf_test()
		_finish()
		return
	if "--only=threat" in OS.get_cmdline_user_args():
		Tutorial.skip()
		await _threat_test()
		_finish()
		return
	if "--only=battery" in OS.get_cmdline_user_args():
		Tutorial.skip()
		await _battery_test()
		_finish()
		return
	if "--only=responsive" in OS.get_cmdline_user_args():
		Tutorial.skip()
		await _responsive_test()
		_finish()
		return
	if "--only=gear_sets" in OS.get_cmdline_user_args():
		Tutorial.skip()
		await _gear_sets_test()
		_finish()
		return
	if "--only=icons_v2" in OS.get_cmdline_user_args():
		Tutorial.skip()
		await _icons_v2_test()
		_finish()
		return
	if "--only=morale" in OS.get_cmdline_user_args():
		Tutorial.skip()
		await _morale_test()
		_finish()
		return
	if "--only=audio" in OS.get_cmdline_user_args():
		Tutorial.skip()
		await _audio_test()
		_finish()
		return
	if "--only=drive_help" in OS.get_cmdline_user_args():
		Tutorial.skip()
		await _drive_help_test()
		_finish()
		return
	if "--only=hull_repair" in OS.get_cmdline_user_args():
		Tutorial.skip()
		await _hull_repair_test()
		_finish()
		return
	if "--only=build_effects" in OS.get_cmdline_user_args():
		Tutorial.skip()
		await _build_effects_test()
		_finish()
		return
	if "--only=five_floors" in OS.get_cmdline_user_args():
		Tutorial.skip()
		await _five_floors_test()
		_finish()
		return
	if "--only=vault_upgrade" in OS.get_cmdline_user_args():
		Tutorial.skip()
		await _vault_upgrade_test()
		_finish()
		return
	if "--only=hull_warning" in OS.get_cmdline_user_args():
		Tutorial.skip()
		await _hull_warning_test()
		_finish()
		return
	if "--only=barks" in OS.get_cmdline_user_args():
		Tutorial.skip()
		await _barks_test()
		_finish()
		return
	if "--only=flee_guard" in OS.get_cmdline_user_args():
		Tutorial.skip()
		await _flee_guard_test()
		_finish()
		return
	if "--only=flagged" in OS.get_cmdline_user_args():
		Tutorial.skip()
		await _flagged_test()
		_finish()
		return
	if "--only=rooms_x" in OS.get_cmdline_user_args():
		Tutorial.skip()
		await _rooms_x_test()
		_finish()
		return
	if "--only=gunner_room" in OS.get_cmdline_user_args():
		Tutorial.skip()
		await _gunner_room_test()
		_finish()
		return
	if "--only=room_squad" in OS.get_cmdline_user_args():
		Tutorial.skip()
		await _room_squad_test()
		_finish()
		return
	if "--only=saloon" in OS.get_cmdline_user_args():
		Tutorial.skip()
		await _saloon_test()
		_finish()
		return
	if "--only=stat_view" in OS.get_cmdline_user_args():
		Tutorial.skip()
		await _stat_view_test()
		_finish()
		return
	if "--only=world_map" in OS.get_cmdline_user_args():
		Tutorial.skip()
		await _world_map_test()
		_finish()
		return
	if "--only=world_migrate" in OS.get_cmdline_user_args():
		Tutorial.skip()
		await _world_migrate_test()
		_finish()
		return
	if "--only=world_travel" in OS.get_cmdline_user_args():
		Tutorial.skip()
		await _world_travel_test()
		_finish()
		return
	if "--only=bp_cache" in OS.get_cmdline_user_args():
		Tutorial.skip()
		await _bp_cache_test()
		_finish()
		return
	if "--only=world_screen" in OS.get_cmdline_user_args():
		Tutorial.skip()
		await _world_screen_test()
		_finish()
		return
	if "--only=world_map_detail" in OS.get_cmdline_user_args():
		Tutorial.skip()
		await _world_map_detail_test()
		_finish()
		return
	if "--only=quarters_guard" in OS.get_cmdline_user_args():
		Tutorial.skip()
		await _quarters_guard_test()
		_finish()
		return
	if "--only=env_micro" in OS.get_cmdline_user_args():
		_env_micro_test()
		_finish()
		return
	if "--only=exterior_mods" in OS.get_cmdline_user_args():
		Tutorial.skip()
		# This visual fixture changes weather quickly; let ambience fade out before
		# shutdown instead of quitting the Dummy audio driver with active WAV loops.
		Features.set_override("features", "audio_ambience", false)
		await _exterior_mods_test()
		_finish()
		return
	if "--only=driver_cab" in OS.get_cmdline_user_args():
		Tutorial.skip()
		await _driver_cab_test()
		_finish()
		return
	if "--only=idle_motion" in OS.get_cmdline_user_args():
		Tutorial.skip()
		await _idle_motion_test()
		_finish()
		return
	if "--only=engine_detail" in OS.get_cmdline_user_args():
		Tutorial.skip()
		await _engine_detail_test()
		_finish()
		return
	if "--only=mod_detail" in OS.get_cmdline_user_args():
		Tutorial.skip()
		await _mod_detail_fine_test()
		_finish()
		return
	if "--only=cozy_roof" in OS.get_cmdline_user_args():
		Tutorial.skip()
		await _cozy_roof_test()
		_finish()
		return
	if "--only=vehicle_detail" in OS.get_cmdline_user_args():
		Tutorial.skip()
		await _vehicle_detail_test()
		_finish()
		return
	if "--only=boss_intro" in OS.get_cmdline_user_args():
		Tutorial.skip()
		await _boss_intro_test()
		_finish()
		return
	if "--only=bosses_v2" in OS.get_cmdline_user_args():
		Tutorial.skip()
		await _bosses_v2_test()
		_finish()
		return
	if "--only=enemies_v2" in OS.get_cmdline_user_args():
		Tutorial.skip()
		await _enemies_v2_test()
		_finish()
		return
	if "--only=enemy_size" in OS.get_cmdline_user_args():
		Tutorial.skip()
		await _enemy_size_test()
		_finish()
		return
	if "--only=pity" in OS.get_cmdline_user_args():
		Tutorial.skip()
		await _pity_test()
		_finish()
		return
	if "--only=raw_food" in OS.get_cmdline_user_args():
		Tutorial.skip()
		await _raw_food_test()
		_finish()
		return
	if "--only=scene_art" in OS.get_cmdline_user_args():
		Tutorial.skip()
		await _scene_art_test()
		_finish()
		return
	if "--only=qte" in OS.get_cmdline_user_args():
		Tutorial.skip()
		await _qte_test()
		_finish()
		return
	if "--only=creatures" in OS.get_cmdline_user_args():
		Tutorial.skip()
		await _creatures_test()
		_finish()
		return
	if "--only=english" in OS.get_cmdline_user_args():
		Tutorial.skip()
		await _english_test()
		_finish()
		return
	if "--only=env" in OS.get_cmdline_user_args():
		await _env_test()
		_finish()
		return
	if "--only=crew" in OS.get_cmdline_user_args():
		Tutorial.skip()
		await _crew_roster_test()
		_finish()
		return
	if "--only=run_mode" in OS.get_cmdline_user_args():
		Tutorial.skip()
		await _run_mode_test()
		_finish()
		return
	if "--only=lore_crew" in OS.get_cmdline_user_args():
		Tutorial.skip()
		await _lore_crew_test()
		_finish()
		return
	if "--only=shake" in OS.get_cmdline_user_args():
		Tutorial.skip()
		await _shake_test()
		await _engine_shake_test()
		_finish()
		return
	if "--only=announce" in OS.get_cmdline_user_args():
		Tutorial.skip()
		await _announce_test()
		_finish()
		return
	if "--only=thai" in OS.get_cmdline_user_args():
		_thai_terms_test()
		_finish()
		return
	await _tutorial_test()
	await shot("main_industrial_rain")
	Combat.reset_wave(6)
	Threat.force_raid()
	await wait(6.0)
	await shot("combat_wave")
	await wait(1.2)
	await shot("combat_wave_b")
	# give the squad a pile of loot so the gear screens have content
	for i in 14:
		Loot.add_to_stash(Loot.roll_random(6 + i, 50.0, i % 6))
	Game.s.items.components = 400
	Game.gear_changed.emit()
	Combat.reset_wave(10)
	await wait(8.0)
	await shot("combat_boss")
	main.hud.open_panel("squad")
	await wait(0.6)
	await shot("panel_squad")
	main.hud.panels.squad.tab = "vault"
	main.hud.panels.squad.refresh()
	await wait(0.4)
	await shot("panel_squad_vault")
	main.hud.panels.squad.close()
	await wait(0.4)
	main.hud.open_panel("inventory")
	await wait(0.6)
	await shot("loot_grid")
	main.hud.panels.inventory.detail_uid = int(Loot.stash()[-1].uid)
	main.hud.panels.inventory.refresh()
	await wait(0.4)
	await shot("loot_detail")
	main.hud.panels.inventory.tab = "forge"
	main.hud.panels.inventory.refresh()
	await wait(0.4)
	await shot("loot_forge")
	await _loot_tabs_test()
	main.hud.panels.inventory.close()
	await wait(0.4)
	main.hud.open_loot_pick("weapon", int(Game.s.squad[0]))
	await wait(0.6)
	await shot("loot_pick_weapon")
	main.hud.panels.inventory.close()
	await wait(0.4)
	# room close-up
	main.open_closeup(1)
	await wait(1.0)
	await shot("closeup_kitchen")
	main.hud.room_closeup.close()
	await wait(0.8)
	main.open_closeup(3)
	await wait(1.0)
	await shot("closeup_empty_build")
	main.hud.room_closeup.close()
	await wait(0.6)
	# build hydroponics via placement
	Game.s.res.scrap = 600.0
	main._enter_placement("hydroponics")
	await wait(0.5)
	await shot("placement_mode")
	Game.build_room(3, "hydroponics")
	main._exit_placement()
	await _construction_checks()
	# panels
	for k in ["dwellers", "build", "map", "solar"]:
		main.hud.open_panel(k)
		await wait(0.6)
		await shot("panel_" + k)
		main.hud.panels[k].close()
		await wait(0.3)
	main.hud.open_panel("dwellers")
	main.hud.panels.dwellers.manage(int(Game.s.squad[0]))
	await wait(0.5)
	await shot("dweller_manage")
	main.hud.panels.dwellers.close()
	await wait(0.4)
	# logbook + lore unlocks + idle chatter
	await _activity_test()
	Lore.unlock("signal")
	Lore.unlock("khaotang")
	main.hud.open_panel("log")
	main.hud.panels.log.tab = "world"
	main.hud.panels.log.refresh()
	await wait(0.5)
	await shot("panel_log")
	main.hud.panels.log.open_id = "ember_fall"
	main.hud.panels.log.refresh()
	await wait(2.5)
	await shot("log_reader")
	main.hud.panels.log.tab = "crew"
	main.hud.panels.log.open_id = ""
	main.hud.panels.log.refresh()
	await wait(0.4)
	await shot("log_crew")
	main.hud.panels.log.close()
	await wait(0.4)
	var acts: Array = main.vehicle.all_actors()
	if not acts.is_empty():
		main.chatter.say(acts[0], "ข้าวตังกัดรองเท้าฉันอีกแล้ว")
	await wait(0.6)
	await shot("chatter")
	for ev in ["bunker", "signal", "gambler"]:
		Game.trigger_event(ev)
		await wait(0.6)
		await shot("event_" + ev)
		main.hud.event_popup._resolve(0)
		await wait(0.3)
		await shot("event_" + ev + "_result")
		main.hud.event_popup.close()
		await wait(0.3)
	# craft something
	Game.start_craft(1, "cook_meal")
	main.open_closeup(1)
	await wait(1.0)
	await shot("closeup_crafting")
	main.hud.room_closeup.close()
	await wait(0.6)
	# event: wolves -> fight
	Game.trigger_event("wolves")
	await wait(0.6)
	await shot("event_wolves")
	main.hud.event_popup._choice = 0
	main.hud.event_popup._selected = [int(Game.s.dwellers[0].id)]
	main.hud.event_popup.refresh()
	await wait(0.3)
	await shot("event_defenders")
	main.hud.event_popup._resolve(0)
	await wait(0.4)
	await shot("event_result")
	main.hud.event_popup.close()
	Game.trigger_event("raiders")
	await wait(0.6)
	await shot("event_raiders")
	main.hud.event_popup._resolve(2)
	main.hud.event_popup.close()
	await wait(0.4)
	# biomes + weather + time of day
	var looks := [[1, "sandstorm", 0.45], [2, "storm", 0.78], [3, "acid_rain", 0.6], [4, "snow", 0.02], [5, "ashfall", 0.85], [0, "clear", 0.27]]
	for L in looks:
		Game.s.biome = L[0]
		Game.s.km = Data.biome_start_km(L[0]) + 0.5
		Game.s.vault_level = maxi(Game.s.vault_level, L[0] + 1)
		Game.s.tod = L[2]
		Game.biome_changed.emit(L[0], true)
		Game.force_weather(L[1])
		main.weather.light = Color.WHITE
		await wait(3.5)
		await shot("biome_%s_%s" % [Data.biome(L[0]).id, L[1]])
	# --- logic checks
	Game.s.biome = 0
	Game.s.vault_level = 1
	Game.s.km = Data.biome_start_km(1) - 0.01
	Game.s.res.power = 100.0
	Game.s.hull = 100.0
	Game.s.stall = 0.0
	Game.s.traveling = true
	Game.active_event = ""
	for i in 60:
		Game._simulate(1.0, true)
	Game.s.combat.boss_beaten = {}
	_check("checkpoint blocks (no boss kill)", Game.at_checkpoint() and Game.s.biome == 0)
	Game.s.combat.boss_beaten["0"] = true
	_check("checkpoint still blocks at vault Lv1", Game.at_checkpoint())
	Game.s.res.scrap = 900.0
	_check("frame upgrade", Game.upgrade_vault() and Game.s.vault_level == 2)
	for i in 30:
		Game._simulate(1.0, true)
	_check("enters desert after upgrade", Game.s.biome == 1)
	var new_slot: int = 4
	_check("new slot unlocked at Lv2", Game.is_slot_unlocked(new_slot) and Game.unlocked_slots().size() == Game.vault_rooms_at(2) + 1)
	var van_cells := 3 * (Game.floors_at(int(Game.s.vault_level)) if Features.on("five_floors") else 2)     # MV-563: grows with the Vault
	_check("first run is a camper van: %d cells" % van_cells, Game.tier() == "van" and Game.slot_count() == van_cells and Game.s.rooms.size() == van_cells)
	_check("build quarters", Game.build_room(new_slot, "quarters") and Game.pop_cap() == Data.BASE_POP_CAP)
	Dev.finish_construction()
	_check("quarters add beds once built", Game.pop_cap() == Data.BASE_POP_CAP + 4)
	# v4.6: the engine lives in the cab, so cell 0 behind it is a free room cell
	Game.s.res.scrap = 600.0
	_check("cell behind the cab is a room cell", Game.is_slot_unlocked(Data.ENGINE_SLOT) and Game.s.rooms[Data.ENGINE_SLOT].type != "engine")
	Meta.add_blueprint("bp_workshop")
	var ws := -1
	for sl in Game.unlocked_slots():
		if Game.s.rooms[sl].type == "empty":
			ws = sl
			break
	_check("build a workshop", ws >= 0 and Game.build_room(ws, "workshop"))
	Dev.finish_construction()
	for dw in Game.s.dwellers:
		if Game.squad_role(dw) < 0 and not Game.is_away(dw) and int(dw.room) != Data.CAB_SLOT:
			Game.assign(dw, ws)
			break
	_check("craft starts", Game.start_craft(ws, "patch_kit"))
	Game.s.hull = 50.0
	for i in 200:
		Game._simulate(1.0, true)
	_check("craft finished -> hull repaired", Game.s.rooms[ws].job.is_empty() and Game.s.hull >= 84.0)
	var d: Dictionary = Game.s.dwellers[1]
	Game.send_explore(d, 5)
	_check("explorer away", Game.is_away(d))
	d.away_until = Time.get_unix_time_from_system() - 1.0
	Game._simulate(1.0, true)
	_check("explorer returned", not Game.is_away(d))
	var rifle := Loot.roll_item("weapon", 5, 3, "assault_rifle")
	Loot.add_to_stash(rifle)
	Loot.equip_from_stash(int(rifle.uid), d)
	_check("equip gear", Loot.equipped_on(d, "weapon").get("uid", -1) == rifle.uid)
	Game.s.res.scrap = 999.0
	Game.s.items.components = 999
	_check("enhance +1", Loot.enhance(rifle) and int(rifle.plus) == 1)
	for i in 3:
		Loot.add_to_stash(Loot.roll_item("armor", 4, 1))
	_check("synthesize 3->1", Loot.synthesize(1).get("rar", -1) == 2)
	var sv := Loot.salvage_bulk(5)
	_check("salvage", int(sv.count) >= 1)
	# the explorer is back with the new assault rifle: put them on the gun so ranged / flying enemies die too
	Game.set_squad(0, int(d.id))
	Combat.rebuild_heroes()
	# a fixed wave of plain Lv1 desert mobs (a walker + a flyer). A real raid here is Lv21 with random elites and
	# mutants: this 2-hero squad wiped before its first kill in ~6% of rolls (17/300 seeds), MV-172
	Combat.debug_spawn([{"t": 0.3, "mob": "scorpion", "lvl": 1, "no_mutate": true},
		{"t": 0.8, "mob": "vulture", "lvl": 1, "no_mutate": true}], false)
	var kills0 := int(Game.s.combat.kills)
	for i in 600:
		Combat.tick(0.1)
	var killed := int(Game.s.combat.kills) - kills0
	_check("combat kills enemies (%d of 2)" % killed, killed == 2)
	var r := Game.resolve_event("trader", 2, [])
	_check("event resolve", r.ok)
	_check("6 hero gear slots", Loot.HERO_SLOTS.size() == 6 and Loot.HERO_SLOTS.has("backpack"))
	var pack := Loot.roll_item("backpack", 10, 2, "military_ruck")
	Loot.add_to_stash(pack)
	Loot.equip_from_stash(int(pack.uid), d)
	_check("backpack supply stat", float(Combat.hero_stats(d, 0).get("supply", 0.0)) > 0.0)
	_check("lore unlocked by event", Lore.is_unlocked("signal") and Lore.count_open() >= 5)
	_check("dialog line", Lore.pick_line(d, RandomNumberGenerator.new()) != "")
	_check("bio", str(Lore.bio(Game.s.dwellers[0]).text) != "")
	_check("6 biomes + bosses", Data.BIOMES.size() == 6 and Combat.BOSSES.size() == 6)
	print("[autotest] logic checks done: %d failed" % _fails)
	# fast-forward 30 minutes of idle simulation
	var t0 := Time.get_ticks_msec()
	for i in 180:
		Game._simulate(10.0, true)
	print("[autotest] 30min sim in %d ms; km=%.2f res=%s dwellers=%d" % [Time.get_ticks_msec() - t0, Game.s.km, Game.s.res, Game.s.dwellers.size()])
	# save round-trip
	Game.save_game()
	var before := JSON.stringify(Game.s)
	Game.load_game()
	print("[autotest] save roundtrip ok=", JSON.stringify(Game.s).length() > 100, " size=", before.length())
	# --- v3/v4 systems: mods on the vehicle, skill tree, hazards, synergy, weight, morale, pets, mutations, tiers
	Game.s.res.scrap = 99999.0
	Game.s.items.components = 9999
	Game.s.vault_level = 4
	for bp in ["bp_roof_turret", "bp_tracks", "bp_solar_covers", "bp_rad_shield", "bp_heater", "bp_engine_tune"]:
		Meta.add_blueprint(bp)
	var ok_all := true
	Features.set_override("features", "mods_v3_only", false)   # MV-774: every mod, whatever the vehicle art (own test)
	for id in ["spike_ram", "spike_ram", "spike_ram", "roof_turret", "roof_turret", "fuel_tanks", "fuel_tanks",
			"tracks", "armor_plates", "armor_plates", "solar_covers", "rad_shield", "rain_catcher", "heater",
			"suspension", "suspension", "offroad_wheels", "engine_tune"]:
		if Mods.enabled(id):      # MV-727: no roof turret with the room squad
			ok_all = Mods.install(id) and ok_all
	Mods.mods_changed.emit()
	_check("install exterior mods", ok_all and Mods.level("spike_ram") == 3 and Mods.level("tracks") == 1)
	Features.set_override("features", "mods_v3_only", null)
	_check("fuel cap grows with tanks", Env.fuel_cap() > 60.0)
	var sk: Dictionary = Game.s.dwellers[0]
	sk.lvl = 8
	_check("skill learn", Skills.learn(sk, "c1") and Skills.rank(sk, "c1") == 1)
	_check("traits rolled", Crew.traits(sk).size() >= 1)
	Game.s.biome = 4
	Game.s.tod = 0.9
	_check("tundra night needs heating fuel", Env.heating_fuel_pm() > 0.0)
	# room synergy: the cab engine next to quarters (cell 0 behind it) = noise; engine next to workshop = faster repairs
	var cell0_type: String = Game.s.rooms[Data.ENGINE_SLOT].type
	Game.s.rooms[Data.ENGINE_SLOT].type = "quarters"
	var noisy := Synergy.happy_mod(Data.ENGINE_SLOT)
	Game.s.rooms[Data.ENGINE_SLOT].type = "workshop"
	Meta.add_blueprint("bp_workshop")
	_check("synergy: engine noise next to quarters", noisy < 0.0)
	_check("synergy: engine + workshop repairs +15%", Synergy.repair_bonus() > 1.1)
	Game.s.rooms[Data.ENGINE_SLOT].type = cell0_type
	Game.s.rooms[1].type = "kitchen"
	# weight / drivetrain
	var w0 := Haul.weight()
	var es := -1
	for i in Game.s.rooms.size():
		if Game.s.rooms[i].type == "empty":
			es = i
	Game.s.rooms[es].type = "medical"
	_check("weight grows with rooms", es >= 0 and Haul.weight() > w0 and Haul.capacity() > float(Game.vehicle_def().engine))
	Game.s.rooms[es].type = "empty"
	# morale: strike then theft + desertion (the legacy rules, morale_v2 off; v2 is _morale_test)
	Features.set_override("features", "morale_v2", false)
	var grumpy := Game._add_dweller({"name": "ทดสอบหนี", "variant": "dw_raider_black", "str": 3, "int": 3, "agi": 3, "lvl": 1})
	grumpy.happy = 5.0
	for i in 12:
		Crew.morale_tick(grumpy, 10.0, false)
	_check("morale: strike when unhappy", grumpy.get("strike", false))
	var food0 := float(Game.s.res.food)
	for i in 20:
		Crew.morale_tick(grumpy, 10.0, false)
	Crew.flush_deserters()
	_check("morale: deserter steals and leaves", not Game.s.dwellers.has(grumpy) and float(Game.s.res.food) < food0)
	Features.set_override("features", "morale_v2", null)
	# pets live on the vehicle
	var adopt := Game.resolve_event("stray_cat", 0, [])
	_check("adopt a pet", adopt.ok and Game.has_pet("cat"))
	# blackout lighting
	Game.s.outage = {"1": 60.0}
	_check("short circuit darkens a room", Game.room_dark(1) and Game.outage_mult(1) < 1.0)
	# mutations + boss roster
	Game.s.biome = 3
	_check("mutation chance grows with distance", Combat.mutation_chance() > 0.15)
	var bosses := {}
	Features.set_override("features", "bosses_v2_only", false)     # the old roaming mutant rotation (MV-772 off)
	for w in [10, 20, 30, 40, 50, 60]:
		bosses[Combat.pick_wave_boss(w)] = true
	Features.set_override("features", "bosses_v2_only", null)
	_check("boss waves rotate through different bosses", bosses.size() >= 4)
	Game.s.biome = 0
	Game.s.tod = 0.4
	Game.s.weather = "clear"
	Game.weather_changed.emit("clear")
	Game.s.outage = {"2": 40.0}
	main.pan_x = 0.0
	Expedition.skip_site()
	_no_events()
	for k in main.hud.panels:
		if main.hud.panels[k].is_open:
			main.hud.panels[k].close()
	await wait(2.0)
	await shot("van_mods_pets_blackout")
	main.open_closeup(2)
	await wait(1.2)
	await shot("closeup_blackout_torches")
	main.hud.room_closeup.close()
	await wait(0.8)
	# an outage that outlived its room (smaller vehicle / room gone) ends quietly instead of crashing the tick
	Game.s.outage = {str(Game.s.rooms.size() + 3): 0.01}
	Game._tick_outages(0.02, false)      # tiny dt: no new random outage gets rolled
	_check("short circuit: an outage on a room that no longer exists just ends", (Game.s.outage as Dictionary).is_empty())
	Game.s.outage = {}
	main.hud.open_panel("garage")
	await wait(0.6)
	await shot("panel_garage_weight")
	main.hud.panels.garage.close()
	main.hud.open_skills(int(sk.id))
	await wait(0.6)
	await shot("panel_skills")
	main.hud.panels.skills.close()
	await wait(0.3)
	# boss fight: big HP bar + wide auto zoom
	_no_events()
	Combat.reset_wave(20)
	Threat.force_raid(1)
	await wait(5.0)
	await shot("boss_fight_bar")
	await wait(4.0)
	await shot("boss_fight_gore")
	Combat.reset_wave(1)
	# X-ray toggle: closed hull
	main.vehicle.set_xray(false)
	await wait(1.2)
	await shot("exterior_view")
	main.vehicle.set_xray(true)
	# expedition at the dead supermarket
	Expedition.arrive("market")
	await wait(2.6)
	main.hud.open_expedition("market")
	await wait(0.6)
	await shot("expedition_plan")
	# a defence squad member goes on the trip: a save loaded from JSON holds the squad ids as floats
	var guard := Game.dweller_by_id(int(Game.s.squad[0]))
	Game.s.squad = JSON.parse_string(JSON.stringify(Game.s.squad))
	_check("squad role survives JSON floats", not guard.is_empty() and Game.squad_role(guard) == 0)
	var team_ids := [int(guard.id)]
	for dd in Game.s.dwellers:
		if not Game.is_away(dd) and team_ids.size() < 2 and not team_ids.has(int(dd.id)):
			team_ids.append(int(dd.id))
	var ep: ExpeditionPanel = main.hud.panels.expedition
	ep.open_site("market")
	ep.picked = team_ids.duplicate()
	ep.refresh()
	await wait(0.3)
	_check("planner tags defence squad member", _find_text(ep, "อยู่ในทีมป้องกันรถ"))
	await shot("expedition_plan_squad_tag")
	var started := Expedition.start("market", team_ids, {"food": 10, "water": 10, "stimpack": 1, "ammo": 0, "antibiotics": 0})
	_check("expedition start (team of 2)", started and Expedition.active())
	Game.s.exp.erase("enc")     # keep this run deterministic; encounters are tested in _encounter_test()
	_check("defence slot freed on expedition", int(Game.s.squad[0]) == -1 and Game.squad_role(guard) < 0)
	var sub := {}
	for dd in Game.s.dwellers:
		if not Game.is_away(dd) and Game.squad_role(dd) < 0:
			sub = dd
			break
	if not sub.is_empty():
		Game.set_squad(0, int(sub.id))
	_check("new member fills freed slot", not sub.is_empty() and int(Game.s.squad[0]) == int(sub.id))
	Game.set_squad(0, int(guard.id))
	_check("away member can't rejoin squad", Game.squad_role(guard) < 0)
	main.hud.panels.expedition.close()
	await wait(2.2)
	await shot("expedition_walkout")
	# live helmet-cam feed in the expedition panel: a search beat, then a fight beat (the old feed; the v2 scene
	# has its own test, _exp_scene_v2_test)
	Features.set_override("features", "exp_scene_v2", false)
	var now_t := Time.get_unix_time_from_system()
	Game.s.exp.start = now_t - (7.0 + 2 * ExpeditionFeed.BEAT + 6.0)
	main.hud.open_expedition("market")
	await wait(1.2)
	var feed: ExpeditionFeed = main.hud.panels.expedition._feed
	_check("expedition feed built", feed != null and feed.member_status(0) != "")
	await shot("expedition_feed_search")
	var fb := -1
	for tries in 40:
		Game.s.exp.seed = 1000 + tries
		feed.setup()
		for b in range(1, 11):
			if feed.plan(b).fight:
				fb = b
				break
		if fb >= 0:
			break
	if fb >= 0:
		Game.s.exp.start = Time.get_unix_time_from_system() - (7.0 + fb * ExpeditionFeed.BEAT + float(feed.plan(fb).spawn) + 1.6)
		feed.setup()
	_check("expedition feed stages a fight", fb >= 0)
	await wait(0.2)
	await shot("expedition_feed_fight")
	await wait(2.2)
	await shot("expedition_feed_kill")
	_check("expedition log has entries", feed.log_lines(3).size() >= 2)
	for alt in ["stilt_town", "lab", "mine"]:
		Game.s.exp.site = alt
		feed.setup()
		await wait(0.5)
		await shot("expedition_feed_" + alt)
	Game.s.exp.site = "market"
	Game.s.exp.start = Time.get_unix_time_from_system() - 3.0
	feed.setup()
	await wait(0.6)
	await shot("expedition_feed_walkin")
	main.hud.panels.expedition.close()
	Features.set_override("features", "exp_scene_v2", true)
	await wait(0.4)
	await wait(4.0)
	Game.s.exp.start = float(Game.s.exp.start) - 99999.0
	Expedition.tick(false)
	_check("expedition finished", not Expedition.active())
	await wait(1.6)
	if main.hud.panels.expedition.is_open:
		main.hud.panels.expedition.close()
	Expedition.skip_site()
	await _encounter_test()
	await _enc_art_v2_test()
	await _landmarks_v2_test()
	await _exp_scene_v2_test()
	Features.set_override("features", "road_train", false)   # MV-721: this test covers the old 4-vehicle ladder
	# the prestige ladder: van -> bus -> rig -> train, with a story screen
	Meta.m().legacy = 9999
	Meta.add_blueprint("bp_bus")
	_check("research the armoured bus", Meta.buy("tier_bus") and Meta.best_tier() == "bus")
	main.hud.open_nextgen(false)
	await wait(1.5)
	await shot("nextgen_story")
	main.hud.panels.nextgen.close()
	Meta.next_generation([int(Game.s.dwellers[0].id)])
	_no_events()
	await wait(1.5)
	var bus_cells := 3 * (Game.floors_at(int(Game.s.vault_level)) if Features.on("five_floors") else 3)
	_check("gen 2 is a bus: %d cells" % bus_cells, Game.tier() == "bus" and Game.slot_count() == bus_cells and main.vehicle.room_views.size() == bus_cells)
	await shot("gen2_bus")
	Meta.add_blueprint("bp_rig")
	Meta.add_blueprint("bp_train")
	Meta.buy("tier_rig")
	Meta.buy("tier_train")
	Meta.next_generation([int(Game.s.dwellers[0].id)], "train")
	_no_events()
	await wait(1.0)
	Game.s.vault_level = 6
	Game.s.res.scrap = 9000.0
	Game.s.items.components = 9999
	Meta.add_blueprint("bp_trailer")
	var hitched := true
	for i in Data.MAX_TRAILERS:
		hitched = hitched and Mods.add_trailer()
	# Parames 2026-11-10: first patch = Data.MAX_TRAILERS (1) trailer / wagon; one more is refused
	_check("hitch wagons to the train up to the limit", hitched and not Mods.add_trailer()
		and Game.slot_count() == Game.main_slots() + Data.TRAILER_SLOTS * Data.MAX_TRAILERS)
	Game.vault_level_changed.emit(6)
	main.set_zoom_mode("wide")
	await wait(1.6)
	await shot("train_wagons_wide")
	main.set_zoom_mode("auto")
	Features.set_override("features", "road_train", null)
	# ---- tester console (god mode) + trace log
	_check("dev tools unlocked in debug builds", Dev.unlocked)
	# release builds: the hidden 7-tap unlock on the VAULT chip (real input events through the GUI)
	Dev.unlocked = false
	Dev.changed.emit()
	var chip: Control = main.hud.lvl_lbl.get_parent()
	var cpos := chip.get_global_rect().get_center()
	var cpos_win: Vector2 = chip.get_viewport().get_screen_transform() * chip.get_global_transform_with_canvas().origin + chip.size * 0.5 * chip.get_viewport().get_screen_transform().get_scale()
	for k in 7:
		for pressed in [true, false]:
			var ev := InputEventMouseButton.new()
			ev.button_index = MOUSE_BUTTON_LEFT
			ev.pressed = pressed
			ev.position = cpos_win
			ev.global_position = cpos_win
			Input.parse_input_event(ev)
			await get_tree().process_frame
		await wait(0.12)
	await wait(0.3)
	print("[autotest] chip at ", cpos, " window ", cpos_win, " unlocked=", Dev.unlocked)
	_check("secret 7-tap unlock on the VAULT chip", Dev.unlocked and main.hud._god_btn.visible)
	Dev.unlocked = true
	Dev.set_flag("free", true)
	var scrap_before := float(Game.s.res.scrap)
	var free_slot := -1
	for i in Game.s.rooms.size():
		if Game.is_slot_unlocked(i) and Game.s.rooms[i].type == "empty":
			free_slot = i
			break
	_check("god: free build", free_slot >= 0 and Game.build_room(free_slot, "kitchen") and is_equal_approx(float(Game.s.res.scrap), scrap_before))
	Dev.set_flag("free", false)
	Dev.set_tier("van")
	var tslots := Data.TRAILER_SLOTS * Data.MAX_TRAILERS
	_check("god: swap chassis keeps trailers", Game.tier() == "van" and Game.slot_count() == Game.main_slots() + tslots \
		and main.vehicle.room_views.size() == Game.main_slots() + tslots)
	Dev.set_tier("train")
	Dev.set_flag("invincible", true)
	Dev.set_hull(0.1)
	await wait(0.2)
	_check("god: invincible refills hull", float(Game.s.hull) >= Game.hull_max() - 0.01)
	Dev.spawn_boss("mech_spider")
	await wait(1.5)
	var gb := Combat.current_boss()
	_check("god: spawn a chosen boss", not gb.is_empty() and str(gb.name).contains(str(Combat.WAVE_BOSSES.mech_spider.th)))
	await shot("god_boss_spawned")
	Dev.set_flag("one_hit", true)
	for k in 20:
		if Combat.current_boss().is_empty():
			break
		await wait(0.5)
	_check("god: one-hit kills", Combat.current_boss().is_empty())
	Dev.set_flag("one_hit", false)
	Dev.set_flag("invincible", false)
	Dev.set_speed(5.0)
	_check("god: game speed", is_equal_approx(Engine.time_scale, 5.0))
	Dev.set_speed(1.0)
	var exported := Dev.export_save()
	_check("god: save export/import round-trip", Dev.import_save(exported) and Game.tier() == "train")
	_check("trace: god actions + boss logged", Trace.filtered("god").size() >= 8 and Trace.filtered("combat").size() >= 1)
	_check("trace: build logged", Trace.filtered("build").size() >= 1)
	_check("trace: save marked as cheated", Game.s.stats.get("cheated", false))
	Dev.set_overlay(true)
	main.hud.open_panel("god")
	await wait(0.6)
	await shot("god_panel_main")
	main.hud.panels.god.tab = "fight"
	main.hud.panels.god.refresh()
	await wait(0.4)
	await shot("god_panel_fight")
	main.hud.panels.god.tab = "log"
	main.hud.panels.god.refresh()
	await wait(0.4)
	await shot("god_panel_log")
	main.hud.panels.god.tab = "veh"
	main.hud.panels.god.refresh()
	await wait(0.4)
	await shot("god_panel_vehicle")
	await _god_fit_test()
	main.hud.panels.god.close()
	Dev.set_overlay(false)
	await _god_update_test()
	var this_session := Trace.entries.filter(func(e): return str(e.sid) == Trace.session)
	var errs := this_session.filter(func(e): return str(e.cat) == "error")
	print("[autotest] trace entries this session: %d, errors: %d" % [this_session.size(), errs.size()])
	for e in errs:
		print("[autotest] trace error: ", Trace.fmt_entry(e))
	print("[autotest] v3/v4 checks done: %d failed total" % _fails)
	# MV-779: --only=core = the boot + core gameplay walk above (tutorial, combat, build, expedition, prestige,
	# save round-trip, GOD panel) and nothing after it. CI runs it for game files no named group covers;
	# tools/ci_select.py reads this marker line, keep the text.
	if "--only=core" in OS.get_cmdline_user_args():
		_finish()
		return
	await _roof_deck_test()
	_share_preview_test()
	# portrait phone
	get_window().size = Vector2i(780, 1688)
	var zm0: String = main.zoom_mode
	main.set_zoom_mode("auto")
	await wait(1.5)
	await shot("portrait")
	await _portrait_fit_test()
	await _free_cam_test()
	get_window().size = Vector2i(2560, 1440)      # big desktop screen: the farthest free view is > 2000 art px wide
	await wait(1.2)
	await _free_cam_test()
	get_window().size = Vector2i(2532, 1170)      # landscape phone at 3x: the widest free view of all
	await wait(1.2)
	await _free_cam_test()
	get_window().size = Vector2i(780, 1688)
	await wait(1.2)
	main.set_zoom_mode("auto")
	main.open_closeup(2)
	await wait(1.0)
	await shot("portrait_closeup")
	main.hud.room_closeup.close()
	await wait(0.8)
	main.hud.open_panel("dwellers")
	await wait(0.6)
	await shot("portrait_dwellers")
	main.hud.panels.dwellers.close()
	await wait(0.4)
	Game.trigger_event("bridge")
	await wait(0.6)
	await shot("portrait_event")
	main.hud.event_popup._resolve(1)
	main.hud.event_popup.close()
	# back to a wide tablet/phone landscape
	main.set_zoom_mode(zm0)
	get_window().size = Vector2i(1280, 640)
	await wait(1.2)
	main.hud.open_panel("solar")
	await wait(0.6)
	await shot("wide_solar")
	main.hud.panels.solar.close()
	await wait(0.4)
	main.hud.open_panel("map")
	await wait(0.6)
	await shot("wide_map")
	main.hud.panels.map.close()
	await wait(0.4)
	await _engine_bay_test()
	await _engine_art_v2_test()
	await _touch_test()
	await _event_layout_test()
	await _event_art_v2_test()
	await _inspection_test()
	await _threat_test()
	await _settings_test()
	await _confirm_actions_test()
	_event_variety_test()
	await _cloud_test()
	await _cloud_account_test()
	await _legal_notice_test()
	await _logs_test()
	await _outbox_test()
	await _account_test()
	await _resume_test()
	await _offline_summary_test()
	await _large_room_test()
	await _ambience_test()
	await _features_test()
	await _modes_test()
	await _anticheat_test()
	await _version_test()
	await _env_test()
	await _english_test()
	await _shake_test()
	await _tips_test()
	await _qte_test()
	await _creatures_test()
	await _engine_shake_test()
	await _icon_art_test()
	await _icons_v2_test()
	await _gear_sets_test()
	await _run_mode_test()
	await _lore_crew_test()     # before the roster test: that one leaves the rig / max Vault state later tests use
	await _crew_roster_test()
	await _announce_test()
	await _scene_art_test()
	await _parallax_v2_test()
	await _weather_v2_test()
	await _rooms_v3_test()
	await _ui_v5_test()
	await _crew_portraits_v3_test()
	await _crew_portrait_moods_test()
	await _pets_v3_test()



	await _ambulance_v3_test()
	await _ambulance_mods_test()
	await _mods_v3_only_test()
	await _world_v2_test()
	await _vault_preview_v3_test()
	await _road_train_test()
	await _decker_test()
	await _bastion_test()
	await _ambulance_pup_test()
	await _vehicle_anim_test()
	await _raw_food_test()
	await _pity_test()
	await _boss_intro_test()
	await _enemy_size_test()
	await _enemies_v2_test()
	await _bosses_v2_test()
	await _vehicle_detail_test()
	await _cozy_roof_test()
	await _mod_detail_fine_test()
	await _engine_detail_test()
	await _idle_motion_test()
	await _driver_cab_test()
	await _exterior_mods_test()
	_env_micro_test()
	await _engine_rest_test()
	await _quarters_guard_test()
	await _world_screen_test()
	await _world_map_detail_test()
	await _world_travel_test()
	await _bp_cache_test()
	await _world_migrate_test()
	await _world_map_test()
	await _stat_view_test()
	await _rooms_x_test()
	await _saloon_test()
	await _gunner_room_test()
	await _room_squad_test()
	await _flagged_test()
	await _flee_guard_test()
	await _barks_test()
	await _hull_warning_test()
	await _vault_upgrade_test()
	await _five_floors_test()
	await _build_effects_test()
	await _drive_help_test()
	await _hull_repair_test()
	await _audio_test()
	await _morale_test()
	await _responsive_test()
	await _perf_test()
	await _web_perf_test()
	await _battery_test()
	await _window_fit_test()
	await _gear_slots_test()
	await _trait_cards_test()
	await _analytics_test()
	_checkpoint_test()
	_thai_terms_test()
	await _nextgen_crew_test()
	_check("nextgen crew: all checks completed", _nextgen_crew_checks_completed)
	await _event_progression_test()
	_check("event progression: all checks completed", _event_progression_checks_completed)
	await _warlord_test()
	_check("warlord: all progression checks completed", _warlord_checks_completed)

	await _individual_auto_equip_test()
	_check("individual gear: all checks completed", _individual_auto_equip_checks_completed)
	await _squad_auto_pick_test()
	_check("squad auto pick: all checks completed", _squad_auto_pick_checks_completed)
	await _multi_salvage_test()
	_check("multi salvage: all checks completed", _multi_salvage_checks_completed)
	await _gear_detail_test()
	_check("gear detail: all checks completed", _gear_detail_checks_completed)
	await _roaming_boss_test()
	_check("roaming boss: all combat and economy checks completed", _roaming_boss_checks_completed)
	await _smooth_ui_text_test()
	_check("fonts: rendering and layout checks completed", _font_checks_completed)
	_finish()


## god mode actions for the newer systems (tutorial, construction, builders, squad, forge, event deck,
## encounters, strangers, cloud, settings) + every tab renders
## MV-418: real controls retain the old geometry even though the nine-slice caps grow.
func _button_skin_contract_test() -> void:
	var fixture := Control.new()
	fixture.theme = UIKit.theme()
	fixture.visible = false
	add_child(fixture)
	var old_image := Image.create(10, 10, false, Image.FORMAT_RGBA8)
	old_image.fill(UIKit.C_BG2)
	var old_texture := ImageTexture.create_from_image(old_image)
	for key in ["green", "yellow", "gray", "blue", "red", "orange"]:
		var b := UIKit.button("สร้าง / Build", key, "hammer")
		fixture.add_child(b)
		var complete := true
		for state in UIKit.BUTTON_STATES:
			var style := b.get_theme_stylebox(state) as StyleBoxTexture
			var down: bool = state in ["pressed", "hover_pressed"]
			var expected: String = "btn_disabled" if state == "disabled" else str(UIKit.BTN_TEX[key]) + ("_pressed" if down else ("_hover" if state == "hover" else ""))
			complete = complete and style.texture.get_size() == Vector2(24, 24) and style.texture.resource_path.ends_with("/" + expected + ".png")
			complete = complete and style.texture_margin_left == 6 and style.texture_margin_top == 6 and style.texture_margin_right == 6 and style.texture_margin_bottom == 6
		_check("buttons: %s routes every state to its own family" % key, complete)
		for sample in ["+", "", "สร้าง / Build", "รายละเอียด / Details"]:
			b.text = sample
			var actual := b.get_combined_minimum_size()
			var saved := {}
			for state in UIKit.BUTTON_STATES:
				var style := b.get_theme_stylebox(state) as StyleBoxTexture
				saved[state] = style
				var legacy := style.duplicate() as StyleBoxTexture
				legacy.texture = old_texture
				legacy.set_texture_margin_all(3)
				b.add_theme_stylebox_override(state, legacy)
			_check("buttons: %s '%s' keeps the legacy minimum size" % [key, sample], actual == b.get_combined_minimum_size())
			for state in UIKit.BUTTON_STATES:
				b.add_theme_stylebox_override(state, saved[state])
		# Settings and toggled HUD controls restyle the same node without rebuilding it.
		UIKit.style_button(b, "yellow")
		UIKit.style_button(b, key)
		_check("buttons: restyled %s keeps its pressed and disabled faces" % key,
			b.get_theme_stylebox("pressed").texture == UIKit.button_style(key, "pressed").texture
			and b.get_theme_stylebox("disabled").texture == UIKit.ui_tex("btn_disabled"))
		b.free()
	var inherited := Button.new()
	fixture.add_child(inherited)
	_check("buttons: theme defaults and node overrides use the same pressed face", inherited.get_theme_stylebox("pressed").texture == UIKit.ui_tex("btn_pressed"))
	_check("buttons: pressed and disabled labels remain readable", inherited.get_theme_color("font_pressed_color") == UIKit.C_WHITE
		and inherited.get_theme_color("font_hover_pressed_color") == UIKit.C_WHITE and inherited.get_theme_color("font_disabled_color") == UIKit.C_DIM)
	var choice := ChoiceButton.new("สร้างห้องนี้ / Build this room", "BUILD", "120 scrap", "red")
	fixture.add_child(choice)
	choice.disabled = true
	_check("buttons: wrapped choices share the coloured pressed skin and remain disabled", choice.button.disabled
		and choice.button.get_theme_stylebox("pressed").texture == UIKit.ui_tex("btn_red_pressed"))
	fixture.free()


## Focused captures of the original menus; this does not replace the full touch checks.
func _button_skin_menu_test() -> void:
	var previous_lang: String = str(Settings.get_value("lang"))
	var previous_tips: bool = bool(Settings.get_value("tips"))
	var previous_size := DisplayServer.window_get_size()
	var previous_english = Features.layers.dev.get("features", {}).get("english")
	var previous_raids = Features.layers.dev.get("features", {}).get("raids")
	Settings.set_value("tips", false)
	Features.set_override("features", "english", true)
	Features.set_override("features", "raids", false)
	Game.s.res.scrap = 500.0
	for size_case in [[Vector2i(720, 1280), "portrait"], [Vector2i(1600, 1200), "landscape"]]:
		DisplayServer.window_set_size(size_case[0])
		await wait(0.6)
		_check("buttons: captures use the requested %s resolution" % size_case[1], DisplayServer.window_get_size() == size_case[0])
		for language in ["th", "en"]:
			Settings.set_value("lang", language)
			await wait(0.2)
			for key in ["build", "dwellers", "inventory", "settings"]:
				_no_events()
				if key == "settings": main.hud.open_settings("game")
				else: main.hud.open_panel(key)
				await wait(0.4)
				var panel: ModalPanel = main.hud.panels[key]
				var vp: Vector2 = main.hud.get_viewport_rect().size
				_check("buttons: %s/%s/%s keeps the original floating window" % [size_case[1], language, key], panel.box.size.x < vp.x and panel.box.size.y < vp.y)
				await shot("buttons_%s_%s_%s" % [size_case[1], language, key])
				panel.close()
				await wait(0.25)
	Features.set_override("features", "english", previous_english)
	Features.set_override("features", "raids", previous_raids)
	Settings.set_value("lang", previous_lang)
	Settings.set_value("tips", previous_tips)
	DisplayServer.window_set_size(previous_size)


## MV-586: no GOD MODE tab may be wider than the window (long feature names pushed the Features tab off screen)
func _god_fit_test() -> void:
	if not main.hud.panels.god.is_open:
		main.hud.open_panel("god")
		await wait(0.6)
	var god_wide := []
	var god_vp: Rect2 = main.get_viewport().get_visible_rect()
	for t in GodPanel.TABS:
		main.hud.panels.god.tab = t[0]
		main.hud.panels.god.refresh()
		await wait(0.2)
		var gl: VBoxContainer = main.hud.panels.god._list
		var box: Control = main.hud.panels.god.box
		var gw := gl.get_combined_minimum_size().x
		var sw := (gl.get_parent() as Control).size.x
		if gw > sw + 0.5 or not god_vp.grow(0.5).encloses(box.get_global_rect()):
			god_wide.append("%s (list %.0f / %.0f, box %s)" % [t[0], gw, sw, box.get_global_rect()])
		if t[0] == "feat":
			await shot("god_panel_features")
			var fk: String = Features.FEATURES.keys()[0]
			var was := Features.on(fk)
			var fb: Array = gl.get_children().filter(func(c): return c is ChoiceButton)
			if not fb.is_empty():
				(fb[0] as ChoiceButton).button.pressed.emit()
			_check("god: a wrapped feature button still toggles its switch", not fb.is_empty() and Features.on(fk) != was)
			Dev.feature_set(fk, was)
	_check("god: every tab fits the window (MV-586) %s" % [god_wide], god_wide.is_empty())


func _god_update_test() -> void:
	var god = main.hud.panels.god
	# tutorial: replay, jump to a step, skip
	Dev.tutorial_skip()
	Dev.tutorial_goto("crew")
	_check("god: tutorial jump to a step (reopens a finished one)", Tutorial.active() and Tutorial.step_id() == "crew")
	Dev.tutorial_skip()
	_check("god: tutorial skip", not Tutorial.active())
	Dev.tutorial_restart()
	_check("god: tutorial replay", Tutorial.active() and Tutorial.step_id() == "welcome")
	Dev.tutorial_skip()
	# builders + traits
	var b := Dev.spawn_builder("engineer")
	_check("god: spawn builder with a construction trait", Crew.is_builder(b) and Crew.has(b, "engineer") and str(b.variant).begins_with("dw_builder_"))
	Dev.toggle_builder(b)
	_check("god: builder role off", not Crew.is_builder(b) and not str(b.variant).begins_with("dw_builder_"))
	Dev.reroll_traits(b)
	_check("god: reroll traits", Crew.traits(b).size() >= 1)
	# construction: half then finish
	var slot := -1
	for i in Game.s.rooms.size():
		if Game.is_slot_unlocked(i) and Game.s.rooms[i].type == "empty" and not Game.is_constructing(i):
			slot = i
			break
	if slot < 0:
		Game.s.rooms.append({"type": "empty", "level": 1, "job": {}})
		slot = Game.s.rooms.size() - 1
	Game.s.res.scrap = Game.cap("scrap")
	var started := Game.build_room(slot, "kitchen")
	var left0 := float(Game.build_info(slot).get("left", 0.0))
	Dev.construction_progress(0.5)
	_check("god: construction +50%", started and Game.is_constructing(slot) and absf(float(Game.build_info(slot).left) - left0 * 0.5) < 0.01)
	Dev.construction_progress(1.0)
	_check("god: construction finish", not Game.is_constructing(slot) and Game.s.rooms[slot].type == "kitchen")
	# defence squad
	Dev.squad_clear()
	_check("god: squad clear", (Game.s.squad as Array).all(func(x): return int(x) < 0))
	Dev.squad_auto()
	var filled := (Game.s.squad as Array).filter(func(x): return int(x) >= 0).size()
	_check("god: squad auto fill", filled >= mini(Combat.slots_unlocked(), 1))
	Dev.drop_gear(2, 6)
	Dev.squad_gear()
	_check("god: gear max +", Dev.gear_max_plus() >= 0)
	# items & forge
	var stim := int(Game.s.items.get("stimpack", 0))
	Dev.items_all(10)
	_check("god: every item +10", int(Game.s.items.get("stimpack", 0)) == stim + 10 and int(Game.s.items.get("dried_meat", 0)) >= 10)
	Dev.stash_clear()
	Dev.forge_kit()
	_check("god: forge kit (3 of each rarity)", Loot.synth_candidates(0).size() >= 3 and Loot.synth_candidates(Loot.RARITY.size() - 2).size() >= 3)
	_check("god: forge kit can be forged", not Loot.synthesize(0).is_empty())
	Dev.stash_clear()
	_check("god: stash clear", Loot.stash().is_empty())
	# road event deck
	Dev.event_deck_reset()
	_check("god: event deck reset", not Game.s.has("ev_bag") and not Game.s.has("ev_recent"))
	Dev.event_draw()
	var drawn := Game.active_event
	_check("god: draw next event card", drawn != "" and (Game.s.ev_recent as Array).back() == drawn)
	Game.cancel_event()
	await wait(0.3)
	main.hud.event_popup.close()
	# strangers: every kind × grade
	Dev.stranger_clear()
	Dev.stranger("mimic", "very_rare")
	Dev.stranger("raider", "rare")
	var q := Inspection.queue()
	_check("god: stranger of a chosen kind and grade", q.size() == 2 and q[0].kind == "mimic" and q[0].grade == "very_rare" and q[1].kind == "raider")
	Dev.stranger("thief", "rare")
	_check("god: stranger queue cap respected", Inspection.queue().size() == Inspection.MAX_QUEUE)
	Dev.stranger_clear()
	_check("god: stranger queue clear", Inspection.queue().is_empty())
	# encounters without an expedition running
	if Expedition.active():
		Dev.finish_expedition()
		await wait(0.6)
		if main.hud.panels.expedition.is_open:
			main.hud.panels.expedition.report = {}
			main.hud.panels.expedition.close()
	Dev.recruit(3)
	Dev.encounter_anywhere("vault")
	_check("god: force an encounter with no trip running", Expedition.active() and Encounter.pending() and Encounter.current_id() == "vault")
	await wait(0.6)
	await shot("god_encounter_forced")
	main.hud.encounter_popup.close()
	Encounter.choose(Encounter.def("vault").choices.size() - 1, true)
	Dev.encounter_recent_clear()
	_check("god: encounter history clear", Encounter.recent().is_empty())
	Dev.finish_expedition()
	await wait(0.6)
	if main.hud.panels.expedition.is_open:
		main.hud.panels.expedition.report = {}
		main.hud.panels.expedition.close()
	# cloud is off in tests: actions must be harmless
	Dev.cloud_sync()
	Dev.cloud_force_upload()
	_check("god: cloud actions are no-ops when the cloud is off", not Cloud.enabled())
	var fps0 = Settings.get_value("fps")
	Settings.set_value("fps", 30)
	Dev.settings_reset()
	_check("god: settings reset to defaults", Settings.get_value("fps") == Settings.DEFAULTS.fps)
	if fps0 != Settings.DEFAULTS.fps:
		Settings.set_value("fps", fps0)
	# every tab renders without errors
	main.hud.open_panel("god")
	for t in god.TABS:
		god.tab = t[0]
		god.refresh()
		await wait(0.25)
		if t[0] in ["res", "crew", "world", "sys"]:
			await shot("god_tab_" + str(t[0]))
	god.tab = "sys"
	god.refresh()
	_check("god: system tab shows version + tutorial + cloud", _find_text(god, "บทสอนเล่น") and _find_text(god, "เซฟคลาวด์") and _find_text(god, BuildInfo.GAME_VERSION))
	god.close()


## event windows: Thai text + choice buttons stay inside the frame (wide + portrait), outcome flair
func _event_layout_test() -> void:
	var pop: EventPopup = main.hud.event_popup
	for win in [Vector2i(1280, 640), Vector2i(720, 1280)]:
		get_window().size = win
		await wait(0.8)
		var tag := "wide" if win.x > win.y else "tall"
		for ev in ["radstorm", "cultists", "survivor"]:
			Game.active_event = ""
			Game.trigger_event(ev)
			await wait(0.7)
			var r := pop.box.get_global_rect().grow(1.0)
			var bad := _outside(pop.body, r)
			_check("event layout %s/%s: all text inside the window %s" % [tag, ev, bad], bad.is_empty())
			var btns := _find_type(pop.body, "ChoiceButton")
			_check("event layout %s/%s: one tall-enough button per choice" % [tag, ev], btns.size() == (Data.EVENTS[ev].choices as Array).size() and btns.all(func(b): return b.size.y >= b.get_combined_minimum_size().y - 0.5))
			await shot("event_layout_%s_%s" % [tag, ev])
		Game.s.res.food = maxf(float(Game.s.res.food), 50.0)
		Game.s.res.water = maxf(float(Game.s.res.water), 50.0)
		pop._resolve(1)   # survivor: give supplies -> food/water rows + happier crew
		await wait(1.4)
		var labels := _find_type(pop.body, "Label").map(func(l): return str(l.text))
		_check("event outcome %s: stamp fits the choice (gave supplies)" % tag, labels.has("SHARED") and not labels.has("SURVIVED"))
		_check("event outcome %s: food loss row counts to -15" % tag, labels.has("-15"))
		_check("event outcome %s: crew happiness chips" % tag, labels.any(func(t): return t.ends_with(":)")))
		_check("event outcome %s: inside window" % tag, _outside(pop.body, pop.box.get_global_rect().grow(1.0)).is_empty())
		await shot("event_outcome_%s" % tag)
		pop.close()
		await wait(0.3)
	get_window().size = Vector2i(1280, 640)
	await wait(0.6)


## names of visible controls under n that poke out of rect r horizontally
func _outside(n: Node, r: Rect2) -> Array:
	var out := []
	for c in n.get_children():
		if c is Control and c.is_visible_in_tree():
			var g: Rect2 = c.get_global_rect()
			if (c is Label or c is ChoiceButton) and (g.position.x < r.position.x or g.end.x > r.end.x):
				out.append("%s(%s)" % [c.get_class(), str(c.text).left(12) if c is Label else "btn"])
			out.append_array(_outside(c, r))
	return out


func _find_type(n: Node, cls: String) -> Array:
	var out := []
	for c in n.get_children():
		if c.get_class() == cls or (c.get_script() and c.get_script().get_global_name() == cls):
			out.append(c)
		out.append_array(_find_type(c, cls))
	return out


## v4.3 construction: build time, builder crew + traits, upgrades, rush, offline, save round-trip
func _construction_checks() -> void:
	var started := []
	var finished := []
	var on_start := func(sl: int, kind: String): started.append([sl, kind])
	var on_finish := func(sl: int, kind: String): finished.append([sl, kind])
	Game.construction_started.connect(on_start)
	Game.construction_finished.connect(on_finish)
	_check("build: placement starts a site, not a finished room", Game.is_site(3) and Game.s.rooms[3].type == "hydroponics" and Game.build_progress(3) < 0.05)
	_check("build: a site has no workers / production yet", Game.room_workers(3).is_empty() and Game.room_rate_pm(3).is_empty())
	_check("build: placement time shown", Game.build_time("hydroponics") > 60.0 and Game.fmt_time(65.0) == "1M05S")
	# builders: one refugee with the builder role, one clumsy helper
	var bob := Game._add_dweller({"name": "ช่างทดสอบ", "variant": "dw_builder_brown", "str": 6, "role": "builder"})
	bob.traits = ["engineer"]
	var klutz := Game._add_dweller({"name": "มือใหม่", "variant": "dw_scav_red", "str": 4})
	klutz.traits = ["clumsy"]
	_check("crew: builder role doubles+ construction speed", Crew.build_mult(bob) >= 2.3 and Crew.is_builder(bob))
	_check("crew: clumsy builds slower than average", Crew.build_mult(klutz) < 1.0)
	var idle_sp := Game.build_speed(3)
	Game.assign(bob, 3)
	_check("build: assigning a builder speeds the site up", Game.build_speed(3) > idle_sp + 1.0 and Game.site_crew(3).has(bob))
	Game.assign(klutz, 3)
	_check("build: site holds at most ROOM_WORKERS builders", not Game.assign(Game.s.dwellers[0], 3))
	main.open_closeup(3)
	await wait(1.6)
	await shot("construction_site_start")
	for i in 30:
		Game._simulate(1.0, false)
	await wait(1.4)
	await shot("construction_site_mid")
	main.hud.room_closeup.close()
	await wait(0.8)
	await shot("construction_site_world")
	var guard := 0
	while Game.is_constructing(3) and guard < 400:
		Game._simulate(1.0, false)
		guard += 1
	_check("build: site finishes over time", not Game.is_constructing(3) and finished.has([3, "build"]))
	_check("build: finished room works with its crew", Game.room_workers(3).size() == 2 and not Game.room_rate_pm(3).is_empty())
	# upgrade: keeps working at the old level until done
	Game.s.res.scrap = 900.0
	_check("upgrade: starts as construction", Game.upgrade_room(3) and Game.is_constructing(3) and not Game.is_site(3) and int(Game.s.rooms[3].level) == 1)
	_check("upgrade: room keeps producing meanwhile", not Game.room_rate_pm(3).is_empty() and not Game.upgrade_room(3))
	main.open_closeup(3)
	await wait(1.2)
	await shot("construction_upgrade")
	main.hud.room_closeup.close()
	Game.s.items["components"] = 500
	var comps := int(Game.s.items.components)
	var rc := Game.rush_cost(3)
	_check("rush: components finish it now", rc > 0 and Game.rush_build(3) and int(Game.s.rooms[3].level) == 2 and int(Game.s.items.components) == comps - rc)
	_check("upgrade: finished signal", finished.has([3, "upgrade"]))
	# architect discount
	var base_cost := Game.build_cost("kitchen")
	bob.traits = ["architect"]
	_check("crew: architect cuts build cost 15%", Game.build_cost("kitchen") == int(round(float(Data.room_def("kitchen").cost) * 0.85)) and base_cost == int(Data.room_def("kitchen").cost))
	bob.traits = ["engineer"]
	# offline progress finishes sites + save round trip keeps a site
	var free := -1
	for i in Game.s.rooms.size():
		if Game.is_slot_unlocked(i) and Game.s.rooms[i].type == "empty":
			free = i
			break
	var raised := free < 0
	if free < 0:
		Game.s.vault_level = 2
		Game.vault_level_changed.emit(2)
		for i in Game.s.rooms.size():
			if Game.is_slot_unlocked(i) and Game.s.rooms[i].type == "empty":
				free = i
				break
	Game.s.res.scrap = 900.0
	_check("build: second site + started signal", free >= 0 and Game.build_room(free, "quarters") and started.has([free, "build"]))
	var cap0 := Game.pop_cap()
	var js: Dictionary = JSON.parse_string(JSON.stringify(Game.s))
	_check("save: site survives JSON round-trip", str((js.rooms[free] as Dictionary).build.kind) == "build")
	_check("build: unfinished quarters add no beds", cap0 == Game.pop_cap())
	Game._offline_progress(1800.0)
	_check("offline: site finished while away", not Game.is_constructing(free) and Game.pop_cap() > cap0)
	# test cleanup, not a player demolish (MV-420 would rightly refuse it: the crew needs these beds)
	Game.s.rooms[free] = {"type": "empty", "level": 1, "job": {}, "build": {}}
	for d in Game.s.dwellers:
		if int(d.room) == free:
			d.room = -1
	Game.rooms_changed.emit()
	if raised:
		Game.s.vault_level = 1
		Game.vault_level_changed.emit(1)
	# old saves: rooms without the build key, Ton becomes a builder
	var old_room := {"type": "kitchen", "level": 1, "job": {}}
	Game.s.rooms[1] = old_room
	var ton: Dictionary = {}
	for d in Game.s.dwellers:
		if str(d.get("lore", "")) == "ton":
			ton = d
	if not ton.is_empty():
		ton.erase("role")
	Game._migrate()
	_check("migrate: rooms get an empty build slot", (Game.s.rooms[1] as Dictionary).has("build") and not Game.is_constructing(1))
	_check("migrate: Ton is the vault's builder", ton.is_empty() or Crew.is_builder(ton))
	# recruits: some arrive as builders in hi-vis gear
	var builders := 0
	for i in 40:
		var r := Game.recruit_random()
		if Crew.is_builder(r):
			builders += 1
			if builders == 1:
				_check("recruit: builder wears the builder outfit", str(r.variant).begins_with("dw_builder_"))
		Game.s.dwellers.erase(r)
	_check("recruit: builder role appears (~25%)", builders >= 3 and builders <= 22)
	Game.construction_started.disconnect(on_start)
	Game.construction_finished.disconnect(on_finish)
	Game.dwellers_changed.emit()
	Game.rooms_changed.emit()


## keep random road events from popping over the v4 screenshots
## MV-588: players see version, build and Player ID only; server, branch, GPU, save path and full e-mail are for testers
func _settings_privacy_test() -> void:
	var sp = main.hud.settings_panel
	var keys := func() -> Array:
		var out := []
		for l in sp._list.find_children("*", "Label", true, false):
			out.append((l as Label).text)
		return out
	var was_unlocked := Dev.unlocked
	Dev.unlocked = true
	Dev.settings_player_view(false)
	main.hud.open_settings("about")
	await wait(0.4)
	var tester: Array = keys.call()
	_check("settings privacy: testers see every technical row", tester.has("ENV") and tester.has("GPU") and tester.has("ENGINE"))
	Dev.settings_player_view(true)
	sp.open_tab("about")
	await wait(0.4)
	var player: Array = keys.call()
	var hidden := ["ENV", "BRANCH", "BUILT", "ENGINE", "RENDER", "GPU", "SESSION", "SAVE FMT"].filter(func(k): return player.has(k))
	_check("settings privacy: a player sees only GAME / CHANNEL / BUILD (%s)" % [hidden], hidden.is_empty() and player.has("GAME") and player.has("BUILD"))
	var copy := BuildInfo.as_text(sp._extra_rows(), not sp.show_tech())
	_check("settings privacy: the bug-report copy has no server or branch", copy.contains("ENV: " + BuildInfo.env().to_upper() + "\n")
		and not copy.contains("server ") and not copy.contains("BRANCH:"))
	await shot("settings_about_player")
	sp.open_tab("data")
	await wait(0.4)
	_check("settings privacy: no save file path for a player", OS.has_feature("web") or not _find_text(sp, ProjectSettings.globalize_path(Save.FILE_PATH)))
	_check("settings privacy: e-mail is masked", Cloud.mask_email("makku.soba@gmail.com") == "ma***@gmail.com" and Cloud.mask_email("a@b.co") == "a***@b.co")
	Features.set_override("features", "settings_privacy", false)
	sp.open_tab("about")
	await wait(0.4)
	_check("settings privacy: switch off shows every row again", (keys.call() as Array).has("GPU"))
	Features.set_override("features", "settings_privacy", null)
	Dev.settings_player_view(false)
	sp.close()
	Dev.unlocked = was_unlocked
	await wait(0.2)


func _find_text(n: Node, s: String) -> bool:
	if n is Label and (n as Label).text.contains(s):
		return true
	for c in n.get_children():
		if _find_text(c, s):
			return true
	return false


func _no_events() -> void:
	Game.s.event_t = 1.0e9
	if Game.active_event != "":
		Game.active_event = ""
	if main.hud.event_popup.is_open:
		main.hud.event_popup.close()


## first-run tutorial: walk every step the way a player would, then start a clean run for the rest
func _tutorial_test() -> void:
	_check("tutorial starts on a new run", Tutorial.active() and Tutorial.step_id() == "welcome")
	await wait(1.5)
	await shot("tutorial_welcome")
	Tutorial.next()
	_check("tutorial: resources step", Tutorial.step_id() == "resources")
	await wait(1.5)
	await shot("tutorial_resources")
	Tutorial.next()
	_check("tutorial: waits for a room tap", Tutorial.step_id() == "tap_room")
	Tutorial.next()
	_check("tutorial: action steps ignore Next", Tutorial.step_id() == "tap_room")
	await wait(1.2)
	await shot("tutorial_tap_room")
	main.open_closeup(1)
	await wait(1.0)
	Tutorial.check()
	_check("tutorial: room close-up detected", Tutorial.step_id() == "closeup")
	await wait(1.2)
	await shot("tutorial_closeup")
	main.hud.room_closeup.close()
	await wait(0.8)
	Tutorial.check()
	_check("tutorial: build step + starter scrap", Tutorial.step_id() == "open_build" and float(Game.s.res.scrap) >= Tutorial.START_SCRAP)
	await wait(1.0)
	await shot("tutorial_open_build")
	main.hud.open_panel("build")
	await wait(0.6)
	Tutorial.check()
	_check("tutorial: build window detected", Tutorial.step_id() == "pick_room")
	await wait(1.2)
	await shot("tutorial_pick_room")
	main.hud.panels.build.close()
	await wait(0.3)
	Tutorial.check()
	_check("tutorial: closing the window steps back", Tutorial.step_id() == "open_build")
	main.hud.open_panel("build")
	await wait(0.4)
	Tutorial.check()
	main.hud.panels.build.close()
	main._enter_placement("quarters")
	await wait(0.5)
	Tutorial.check()
	_check("tutorial: placement detected", Tutorial.step_id() == "place_room")
	await wait(1.0)
	await shot("tutorial_place_room")
	var slot := Tutorial.free_slot()
	_check("tutorial: room built", slot >= 0 and Game.build_room(slot, "quarters"))
	main._exit_placement()
	Tutorial.check()
	if Tutorial.constructing_slot() >= 0:
		_check("tutorial: waits for construction", Tutorial.step_id() == "construct")
		await wait(1.0)
		await shot("tutorial_construct")
		for i in 400:
			if Tutorial.constructing_slot() < 0:
				break
			Game._simulate(5.0, false)
		Tutorial.check()
	_check("tutorial: crew step after the build", Tutorial.step_id() == "crew")
	await wait(1.0)
	await shot("tutorial_crew")
	main.hud.open_panel("dwellers")
	await wait(0.6)
	Tutorial.check()
	_check("tutorial: crew window detected", Tutorial.step_id() == "crew_info")
	await wait(1.5)
	await shot("tutorial_crew_info")
	Tutorial.next()
	main.hud.panels.dwellers.close()
	await wait(0.4)
	_check("tutorial: combat step", Tutorial.step_id() == "combat")
	await wait(1.8)
	await shot("tutorial_combat")
	Tutorial.next()
	_check("tutorial: travel step", Tutorial.step_id() == "travel")
	await wait(1.8)
	await shot("tutorial_travel")
	Tutorial.next()
	await wait(1.8)
	await shot("tutorial_done")
	Tutorial.next()
	_check("tutorial: completed", not Tutorial.active() and bool(Game.s.tutorial.done))
	Game.save_game()
	_check("tutorial: progress saved", bool(Account.account_of(Save.read()).get("tutorial", {}).get("done", false)))
	Tutorial.restart()
	_check("tutorial: replay from the logbook", Tutorial.active() and Tutorial.step() == 0)
	Tutorial.skip()
	_check("tutorial: skip", not Tutorial.active())
	# saves from before the tutorial existed never see it
	Game.s.erase("tutorial")
	Game.s.stats.km_total = 42.0
	Tutorial._on_game_started()
	_check("tutorial: old saves skip it", not Tutorial.active())
	# a clean run for the rest of the smoke test
	main._on_start(true)
	Tutorial.skip()
	await wait(1.5)


## MV-544: real boss deaths / eruptions, scope and rollback, and reproducible repair-economy fights.
func _roaming_boss_test() -> void:
	var saved_state := Game.s
	var saved_account := Account.a
	var saved_started := Game.started
	var saved_processing := Game.is_processing()
	var saved_layers := Features.layers.duplicate(true)
	var saved_settings := Settings.v.duplicate(true)
	var saved_flags := Dev.flags.duplicate(true)
	var saved_rng := []
	for generator in [Game.rng, Loot.rng, Combat.rng, Threat.rng]:
		saved_rng.append([generator, generator.seed, generator.state])
	var saved_runtime := []
	for entry in [[Combat, ["enemies", "heroes", "turret", "wave_active", "wave_is_boss", "wave_is_warlord", "spawn_queue", "gap_t", "wave_t", "warlord_cd", "_acc", "_next_id", "_kill_window", "_clock", "dps_meter", "_dmg_window", "sub", "sub_out", "tag_t"]],
		[Threat, ["phase", "phase_t", "raid_left", "_gap", "_roll_t", "_scav_t", "_blood", "_raid_kills", "_raid_time", "_raid_scrap", "_last_sign", "stats"]]]:
		var values := {}
		for key in entry[1]:
			var value: Variant = entry[0].get(key)
			values[key] = value.duplicate(true) if value is Array or value is Dictionary else value
		saved_runtime.append([entry[0], values])
	var disconnected := []
	for sig in Combat.get_signal_list():
		for connection in Combat.get_signal_connection_list(sig.name):
			if connection.callable.get_object() == main.combat_view:
				disconnected.append([sig.name, connection.callable])
				Combat.disconnect(sig.name, connection.callable)
	Game.set_process(false)
	Dev.flags = {}
	Features.layers.dev = {"features": {"road_events": false, "boss_intro": false, "hull_repair_v2": true, "warlord_progression": false}, "tune": {}}
	Features.layers.mode = {}
	Features.layers.remote = {}
	Settings.v["pacing"] = "classic"
	# Keep the old runtime's collections untouched while the fixture clears its own enemies.
	Combat.enemies = []
	Combat.heroes = []
	Combat.spawn_queue = []
	Combat.sub = {}
	Combat.sub_out = {}
	var bench = load("res://tools/roaming_boss_bench.gd").new()
	bench.prepare()
	for id in Combat.WAVE_BOSSES:
		Features.layers.dev.features["roaming_boss_balance"] = false
		var old: Dictionary = bench.spawn(id)
		Features.layers.dev.features.roaming_boss_balance = true
		var balanced: Dictionary = bench.spawn(id)
		_check("roaming boss: %s has less HP and damage at the same level" % id, float(balanced.max) > 0.0 and float(balanced.max) < float(old.max) and float(balanced.dmg) > 0.0 and float(balanced.dmg) < float(old.dmg))
	for id in Combat.BOSSES:
		Features.layers.dev.features.roaming_boss_balance = false
		var old: Dictionary = bench.spawn(id, 25, true)
		Features.layers.dev.features.roaming_boss_balance = true
		var unchanged: Dictionary = bench.spawn(id, 25, true)
		_check("roaming boss: checkpoint %s keeps its original stats and burst rules" % id, old.max == unchanged.max and old.dmg == unchanged.dmg and is_equal_approx(Combat.van_hit_damage(unchanged, 100.0, true), 100.0))
	for elite in [false, true]:
		Features.layers.dev.features.roaming_boss_balance = false
		Combat._clear_enemies()
		Combat._spawn({"mob": "scorpion", "lvl": 25, "elite": elite, "no_mutate": true})
		var old: Dictionary = Combat.enemies[0]
		Features.layers.dev.features.roaming_boss_balance = true
		Combat._clear_enemies()
		Combat._spawn({"mob": "scorpion", "lvl": 25, "elite": elite, "no_mutate": true})
		var unchanged: Dictionary = Combat.enemies[0]
		var defense := float(Combat.van_stats().def)
		var expected := 1000.0 * (1.0 - defense / (defense + Combat.def_k(25.0))) * Combat.hull_take()
		_check("roaming boss: normal/elite %s keeps its stats and uncapped armor calculation" % elite, old.max == unchanged.max and old.dmg == unchanged.dmg and is_equal_approx(Combat.van_hit_damage(unchanged, 1000.0), expected) and Combat.van_hit_damage(unchanged, 1000.0, true) == 1000.0)
	# The actual on-kill path used to destroy a full vehicle even after winning the fight.
	for enabled in [false, true]:
		bench.prepare()
		Features.layers.dev.features.roaming_boss_balance = enabled
		Game.s.van_gear.plating = null
		Game.s.hull = Game.hull_max()
		var before := float(Game.s.hull)
		var boss: Dictionary = bench.spawn("bloat_king")
		boss.x = Combat.MELEE_STOP
		boss.hp = 0.0
		Combat._on_kill(boss)
		var loss := before - float(Game.s.hull)
		_check("roaming boss: real explosion rollback %s" % enabled, loss > 0.0 and (loss <= before * 0.12 + 0.001 and Game.s.hull > 0.0 if enabled else Game.s.hull == 0.0))
		_check("roaming boss: kill still pays scrap and two Rare+ gear drops (%s)" % enabled, is_equal_approx(float(Game.s.res.scrap), 39.6) and Loot.stash().size() == 2 and Loot.stash().all(func(it): return int(it.rar) >= 2))
	bench.prepare()
	Features.layers.dev.features.roaming_boss_balance = true
	var boss: Dictionary = bench.spawn("bloat_king")
	boss.x = Combat.MELEE_STOP
	boss.dmg = 4.0                 # below the cap: measure defense, not the cap
	Combat.enemies = []
	Combat.heroes = []
	var plating: Dictionary = Game.s.van_gear.plating
	Game.s.van_gear.plating = null
	Game.s.hull = Game.hull_max()
	var before := float(Game.s.hull)
	Combat._explode(boss)
	var bare_loss := before - float(Game.s.hull)
	Game.s.van_gear.plating = plating
	Game.s.hull = Game.hull_max()
	before = float(Game.s.hull)
	Combat._explode(boss)
	_check("roaming boss: vehicle armor reduces a real special hit below the cap", before - float(Game.s.hull) > 0.0 and before - float(Game.s.hull) < bare_loss)
	Features.layers.dev.tune["boss.hull_hit_cap"] = 0.05
	Game.s.hull = Game.hull_max()
	before = float(Game.s.hull)
	boss.dmg = 10000.0
	Combat._explode(boss)
	_check("roaming boss: special-hit cap follows remote tuning", is_equal_approx(before - float(Game.s.hull), before * 0.05))
	Features.layers.dev.tune.erase("boss.hull_hit_cap")
	var worm: Dictionary = bench.spawn("drill_worm")
	worm.burrowed = true
	worm.burrow_t = 0.0
	Game.s.hull = Game.hull_max()
	before = float(Game.s.hull)
	Combat._tick_mechanics(0.1)
	_check("roaming boss: an actual worm eruption is armor-aware and bounded", before - float(Game.s.hull) > 0.0 and before - float(Game.s.hull) <= before * 0.12 + 0.001)
	# Same fixed level-20 Rare +0 squad versus Desert wave10 level25: no travel/event income.
	var legacy_repairs := 0.0
	var balanced_repairs := 0.0
	for id in bench.DESERT_BOSSES:
		for seed_value in [544, 545, 546]:
			var old: Dictionary = bench.fight(id, seed_value, false)
			var balanced: Dictionary = bench.fight(id, seed_value, true)
			print("[roaming-boss] ", JSON.stringify({"legacy": old, "balanced": balanced}))
			legacy_repairs += float(old.repair)
			balanced_repairs += float(balanced.repair)
			_check("roaming boss: %s seed%d clears before timeout with an intact vehicle" % [id, seed_value], balanced.killed and float(balanced.seconds) < Combat.WAVE_TIMEOUT and float(balanced.hull_min) > 0.0)
			_check("roaming boss: %s seed%d reward covers its paid hull repair" % [id, seed_value], float(balanced.scrap) >= float(balanced.repair))
			_check("roaming boss: %s seed%d shortens the fight" % [id, seed_value], float(balanced.seconds) <= float(old.seconds))
			await wait(0.02)
	_check("roaming boss: sampled repair bills fall by more than half", legacy_repairs > 0.0 and balanced_repairs < legacy_repairs * 0.5)
	Combat._clear_enemies()
	Game.s = saved_state
	Account.a = saved_account
	Game.started = saved_started
	Settings.v = saved_settings
	Dev.flags = saved_flags
	Features.layers = saved_layers
	for entry in saved_runtime:
		for key in entry[1]:
			entry[0].set(key, entry[1][key])
	for entry in saved_rng:
		entry[0].seed = entry[1]
		entry[0].state = entry[2]
	for connection in disconnected:
		Combat.connect(connection[0], connection[1])
	Features.changed.emit()
	Combat.heroes_changed.emit()
	Combat.wave_changed.emit()
	Threat.phase_changed.emit(Threat.phase)
	Game.set_process(saved_processing)
	_roaming_boss_checks_completed = true


## MV-543: recipes spend components at every tier, even with no scrap; resource ticks update affordability.
func _forge_cost_test(loot_ui: LootPanel) -> void:
	var saved_free: bool = Dev.flags.get("free", false)
	Dev.flags["free"] = false
	loot_ui.tab = "forge"
	for r in range(Loot.RARITY.size() - 1):
		var cost := 15 * (r + 1)
		Game.s.gear = [Loot.roll_item("weapon", 1, r), Loot.roll_item("armor", 1, r), Loot.roll_item("boots", 1, r)]
		Game.s.items["components"] = cost - 1
		Game.s.res.scrap = 999.0
		loot_ui.refresh()
		var before := JSON.stringify(Loot.stash())
		var button := loot_ui.find_child("Synthesize%d" % r, true, false) as Button
		_check("forge: tier %d requires components despite abundant scrap" % r, button.disabled)
		var denied := Loot.synthesize(r)
		_check("forge: tier %d insufficient components preserve items and currencies" % r, denied.is_empty() and JSON.stringify(Loot.stash()) == before and int(Game.s.items.components) == cost - 1 and float(Game.s.res.scrap) == 999.0)
		Game.s.items["components"] = cost
		Game.s.res.scrap = 0.0
		Game.resources_changed.emit()
		button = loot_ui.find_child("Synthesize%d" % r, true, false) as Button
		_check("forge: tier %d enables on a components tick with zero scrap" % r, not button.disabled)
		Game.s.res.scrap = 999.0
		Game.resources_changed.emit()
		_check("forge: tier %d scrap-only ticks keep the same button" % r, is_instance_valid(button) and button == loot_ui.find_child("Synthesize%d" % r, true, false) and not button.disabled)
		Game.s.res.scrap = 0.0
		Game.resources_changed.emit()
		var out := Loot.synthesize(r)
		_check("forge: tier %d spends exactly %d components and no scrap" % [r, cost], not out.is_empty() and int(out.rar) == r + 1 and Loot.stash().size() == 1 and int(Game.s.items.get("components", 0)) == 0 and float(Game.s.res.scrap) == 0.0)
	Game.s.gear = [Loot.roll_item("weapon", 1, 0), Loot.roll_item("armor", 1, 0), Loot.roll_item("boots", 1, 0)]
	Game.s.items.erase("components")
	Game.s.res.scrap = 999.0
	Game.resources_changed.emit()
	var before := JSON.stringify(Loot.stash())
	var denied := Loot.synthesize(0)
	_check("forge: missing components cannot fall back to scrap", denied.is_empty() and JSON.stringify(Loot.stash()) == before and not Game.s.items.has("components") and float(Game.s.res.scrap) == 999.0 and (loot_ui.find_child("Synthesize0", true, false) as Button).disabled)
	Dev.flags["free"] = saved_free
	loot_ui.tab = "gear"
	loot_ui.refresh()


## settings window: every option applies + persists, version info, save export / validate / reset
## MV-422: real UI entry points must leave state untouched until a named confirmation.
func _confirm_actions_test() -> void:
	var saved_state := Game.s
	var saved_account := Account.a
	var saved_store := Save.read()
	var saved_started := Game.started
	var saved_processing := Game.is_processing()
	var saved_title: bool = main.hud.title_screen.visible
	var saved_features: Dictionary = Features.layers.dev.duplicate(true)
	var saved_settings := Settings.v.duplicate(true)
	var saved_size := get_window().size
	Game.set_process(false)
	# Earlier integration checks deliberately leave stale squad IDs; use a fresh, isolated vehicle.
	Account.a = {}
	Game.setup_default_state()
	Account.attach(Game.s)
	Game.started = true
	main.hud.title_screen.visible = false
	Features.set_override("features", "confirm_actions", true)
	Features.set_override("features", "english", true)
	Settings.set_value("tips", false)
	_no_events()
	Tutorial.skip()
	Game._emit_all(true)
	var dialog: ConfirmPanel = main.hud.confirmation
	var room_ui: RoomCloseup = main.hud.room_closeup
	Game.s.rooms[1] = {"type": "kitchen", "level": 1, "job": {}, "build": {}}
	Game.s.rooms[2] = {"type": "empty", "level": 1, "job": {}, "build": {}}
	Game.s.res.scrap = 50.0
	main.open_closeup(1)
	await wait(0.5)
	var room_before: Dictionary = Game.s.rooms[1]
	var scrap_before := float(Game.s.res.scrap)
	(room_ui.find_child("DemolishButton", true, false) as Button).pressed.emit()
	_check("confirm: demolish click opens a modal without deleting or refunding", dialog.is_open and is_same(Game.s.rooms[1], room_before) and float(Game.s.res.scrap) == scrap_before)
	_check("confirm: Cancel has keyboard focus and the HUD treats it as modal", dialog.cancel_button.has_focus() and main.hud.any_modal_open())
	# Keyboard acceptance acts on Cancel, never on the destructive option by default.
	var enter := InputEventKey.new()
	enter.keycode = KEY_ENTER
	enter.pressed = true
	Input.parse_input_event(enter)
	await get_tree().process_frame
	enter = enter.duplicate()
	enter.pressed = false
	Input.parse_input_event(enter)
	await wait(0.1)
	_check("confirm: default Enter cancels and preserves the room", not dialog.is_open and is_same(Game.s.rooms[1], room_before))
	if dialog.is_open or not is_same(Game.s.rooms[1], room_before):
		var modals := []
		for n in get_tree().get_nodes_in_group("modal_open"):
			modals.append(str(n.get_path()))
		print("[confirm-failure] open=%s same_room=%s focus=%s modals=%s event=%s" % [dialog.is_open, is_same(Game.s.rooms[1], room_before),
			get_viewport().gui_get_focus_owner().get_path() if get_viewport().gui_get_focus_owner() else "none", modals, Game.active_event])
	room_ui._request_demolish()
	var escape := InputEventKey.new()
	escape.keycode = KEY_ESCAPE
	escape.pressed = true
	Input.parse_input_event(escape)
	await get_tree().process_frame
	escape = escape.duplicate()
	escape.pressed = false
	Input.parse_input_event(escape)
	_check("confirm: Escape cancels without a refund", not dialog.is_open and float(Game.s.res.scrap) == scrap_before)
	room_ui._request_demolish()
	await _finger(81, Vector2(1, 1), true)
	await _finger(81, Vector2(1, 1), false)
	await wait(0.1)
	_check("confirm: backdrop tap cancels without deleting", not dialog.is_open and is_same(Game.s.rooms[1], room_before))
	room_ui._request_demolish()
	await wait(0.1)
	var point := dialog.cancel_button.get_global_rect().get_center()
	await _finger(82, point, true)
	await wait(0.08)
	var hit := get_viewport().gui_get_hovered_control()
	_check("confirm: touch reaches Cancel (hit %s)" % (str(hit.get_path()) if hit else "none"), hit == dialog.cancel_button)
	await _finger(82, point, false)
	await wait(0.1)
	_check("confirm: touch Cancel preserves the target", not dialog.is_open and is_same(Game.s.rooms[1], room_before))
	room_ui._request_demolish()
	dialog.confirm_button.pressed.emit()
	dialog.confirm_button.pressed.emit()
	var refund := float(Data.room_def("kitchen").cost) * 0.5
	# an economy step can land between the click and this check on a slow machine (MV-113 runs it 20x a second), so
	# "once" = the change is one refund, not none and not two
	_check("confirm: accepting demolishes once and refunds once (scrap %.4f, expected %.4f)" % [float(Game.s.res.scrap), scrap_before + refund],
		Game.s.rooms[1].type == "empty" and absf(float(Game.s.res.scrap) - scrap_before - refund) < refund * 0.5)
	Game.s.rooms[1] = room_before
	room_ui.refresh()
	room_ui._request_demolish()
	Game.s.rooms[1] = room_before.duplicate(true)
	dialog.confirm_button.pressed.emit()
	_check("confirm: a replaced room cannot be deleted by a stale prompt", Game.s.rooms[1].type == "kitchen")
	room_ui._request_demolish()
	room_ui.close()
	dialog.confirm_button.pressed.emit()
	_check("confirm: closing the originating window invalidates the action", Game.s.rooms[1].type == "kitchen")
	await wait(0.2)
	Game.s.rooms[1] = {"type": "kitchen", "level": 1, "job": {}, "build": {"kind": "build", "left": 100.0, "total": 100.0}}
	main.open_closeup(1)
	await wait(0.2)
	(room_ui.find_child("CancelConstructionButton", true, false) as Button).pressed.emit()
	_check("confirm: construction cancellation waits for a decision", dialog.is_open and Game.is_site(1))
	dialog.close_btn.pressed.emit()
	_check("confirm: X cancels construction deletion", Game.is_site(1))
	room_ui._request_demolish()
	dialog.confirm_button.pressed.emit()
	_check("confirm: construction cancellation commits after confirmation", Game.s.rooms[1].type == "empty")
	Game.s.rooms[1] = {"type": "kitchen", "level": 1, "job": {}, "build": {}}
	Game.s.rooms[2] = {"type": "annex", "level": 1, "job": {}, "build": {}}
	room_ui.refresh()
	(room_ui.find_child("SplitButton", true, false) as Button).pressed.emit()
	dialog.close()
	_check("confirm: cancelling a split preserves the large room", Game.room_span(1) == 2)
	room_ui._request_split()
	dialog.confirm_button.pressed.emit()
	_check("confirm: accepting a split preserves both rooms and their level", Game.room_span(1) == 1 and Game.s.rooms[2].type == "kitchen" and int(Game.s.rooms[2].level) == 1)
	room_ui.close()
	await wait(0.2)
	var loot_ui: LootPanel = main.hud.panels.inventory
	var item := Loot.roll_item("weapon", 1, 0)
	Game.s.gear = [item]
	main.hud.open_panel("inventory")
	loot_ui.detail_uid = int(item.uid)
	loot_ui.refresh()
	(loot_ui.find_child("SalvageButton", true, false) as Button).pressed.emit()
	_check("confirm: single salvage names the item without removing it", dialog.is_open and dialog.message.text.contains(Loot.item_name(item)) and Loot.stash().size() == 1)
	dialog.cancel_button.pressed.emit()
	_check("confirm: cancelling single salvage preserves gear", Loot.stash().size() == 1)
	loot_ui._request_salvage(item)
	dialog.confirm_button.pressed.emit()
	_check("confirm: accepting single salvage removes that item", Loot.stash().is_empty())
	var first := Loot.roll_item("weapon", 1, 0)
	var locked := Loot.roll_item("armor", 1, 0)
	locked.lock = true
	Game.s.gear = [first, locked]
	loot_ui._request_bulk_salvage(0)
	dialog.cancel_button.pressed.emit()
	_check("confirm: cancelling bulk salvage preserves every item", Loot.stash().size() == 2 and Loot.stash().has(first))
	loot_ui._request_bulk_salvage(0)
	_check("confirm: bulk preview excludes locked gear", dialog.is_open and dialog.confirm_button.text.contains("1"))
	var later := Loot.roll_item("boots", 1, 0)
	Game.s.gear.append(later)
	dialog.confirm_button.pressed.emit()
	_check("confirm: bulk salvage preserves locked gear and drops arriving after the prompt", Loot.stash().size() == 2 and Loot.stash().has(locked) and Loot.stash().has(later))
	_forge_cost_test(loot_ui)
	Game.s.gear = [Loot.roll_item("weapon", 1, 0), Loot.roll_item("armor", 1, 0), Loot.roll_item("boots", 1, 0)]
	Game.s.res.scrap = 200.0
	Game.s.items["components"] = 45
	var saved_lang = Settings.get_value("lang")
	for lang in ["th", "en"]:
		Settings.set_value("lang", lang)
		loot_ui._request_synthesize(0)
		_check("confirm: %s synthesis preview names components" % lang, dialog.is_open and dialog.message.text.begins_with("ใช้ 15 ชิ้นส่วน" if lang == "th" else "Spend 15 components"))
		dialog.cancel_button.pressed.emit()
		_check("confirm: cancelling synthesis preserves all items and currencies", Loot.stash().size() == 3 and int(Game.s.items.components) == 45 and float(Game.s.res.scrap) == 200.0)
	Settings.set_value("lang", saved_lang)
	loot_ui._request_synthesize(0)
	_check("confirm: synthesis waits without consuming items or currencies", dialog.is_open and Loot.stash().size() == 3 and int(Game.s.items.components) == 45 and float(Game.s.res.scrap) == 200.0)
	Game.s.gear[0].lock = true
	dialog.confirm_button.pressed.emit()
	_check("confirm: locking an ingredient invalidates synthesis", Loot.stash().size() == 3 and int(Game.s.items.components) == 45 and float(Game.s.res.scrap) == 200.0)
	Game.s.gear[0].lock = false
	loot_ui._request_synthesize(0)
	dialog.confirm_button.pressed.emit()
	_check("confirm: synthesis consumes three ingredients and components, preserving scrap", Loot.stash().size() == 1 and int(Loot.stash()[0].rar) == 1 and int(Game.s.items.components) == 30 and float(Game.s.res.scrap) == 200.0)
	Game.s.gear = [Loot.roll_item("weapon", 1, 0), Loot.roll_item("armor", 1, 0), Loot.roll_item("boots", 1, 0)]
	loot_ui._request_synthesize(0)
	Game.s.items["components"] = 14
	Game.resources_changed.emit()
	dialog.confirm_button.pressed.emit()
	_check("confirm: losing components before acceptance preserves items and scrap", Loot.stash().size() == 3 and int(Game.s.items.components) == 14 and float(Game.s.res.scrap) == 200.0)
	Game.s.combat.auto_salvage = -1
	loot_ui._request_auto_salvage(1)
	dialog.close()
	_check("confirm: cancelling auto-salvage keeps it off", int(Game.s.combat.auto_salvage) == -1)
	loot_ui._request_auto_salvage(1)
	dialog.confirm_button.pressed.emit()
	_check("confirm: enabling auto-salvage requires acceptance", int(Game.s.combat.auto_salvage) == 1)
	loot_ui._request_auto_salvage(-1)
	_check("confirm: turning auto-salvage off is immediate", not dialog.is_open and int(Game.s.combat.auto_salvage) == -1)
	main.hud.open_settings("data")
	Game.save_game()
	var stored := JSON.stringify(Save.read())
	main.hud.settings_panel._on_reset_pressed()
	main.hud.settings_panel._on_reset_pressed()
	_check("confirm: repeated reset clicks still wait and preserve the saved game", dialog.is_open and JSON.stringify(Save.read()) == stored and Game.started)
	dialog.close()
	Settings._finish_import("not json")
	_check("confirm: invalid imported files never open a confirmation", not dialog.is_open)
	Settings._finish_import(stored)
	_check("confirm: a valid import waits before replacing the saved game", dialog.is_open and JSON.stringify(Save.read()) == stored)
	dialog.close()
	_check("confirm: cancelling import leaves the saved game byte-for-byte unchanged", JSON.stringify(Save.read()) == stored)
	main.hud.settings_panel.close()
	await wait(0.2)
	main.hud.title_screen.visible = true
	main.hud.title_screen.modulate.a = 1.0
	main.hud.title_screen._new_run()
	_check("confirm: NEW RUN waits when an existing save would be erased", dialog.is_open and JSON.stringify(Save.read()) == stored)
	dialog.close()
	_check("confirm: cancelling NEW RUN keeps the existing save", JSON.stringify(Save.read()) == stored and main.hud.title_screen.visible)
	main.hud.title_screen.visible = false
	main.hud.open_settings("data")
	# Long localized prompts remain inside the viewport, with both choices always reachable.
	for size in [Vector2i(360, 640), Vector2i(720, 1280), Vector2i(1600, 1200)]:
		get_window().size = size
		await wait(0.3)
		for language in ["th", "en"]:
			Settings.set_value("lang", language)
			main.hud.settings_panel._on_reset_pressed()
			await wait(0.1)
			var screen: Rect2 = main.hud.get_global_rect()
			_check("confirm: %s %s frame and both choices fit the screen" % [size, language], screen.encloses(dialog.box.get_global_rect()) and dialog.box.get_global_rect().encloses(dialog.cancel_button.get_global_rect()) and dialog.box.get_global_rect().encloses(dialog.confirm_button.get_global_rect()))
			await shot("confirm_%s_%dx%d" % [language, size.x, size.y])
			dialog.close()
	main.hud.settings_panel.close()
	await wait(0.2)
	var nextgen: NextGenPanel = main.hud.panels.nextgen
	main.hud.open_nextgen(false)
	nextgen.step = "crew"
	nextgen.refresh()
	var gen := Meta.generation()
	(nextgen.find_child("NextGenerationButton", true, false) as Button).pressed.emit()
	_check("confirm: next generation waits without replacing the vehicle", dialog.is_open and Meta.generation() == gen)
	dialog.close()
	_check("confirm: cancelling next generation retains its selection screen", nextgen.is_open and nextgen.step == "crew" and Meta.generation() == gen)
	nextgen.close()
	await wait(0.2)
	Inspection.queue().clear()
	Features.set_override("features", "strangers", true)   # MV-719: screening ships off
	var stranger := Inspection.queue_candidate("confirm-test", "rare", "human")
	main.hud.open_door()
	var door: InspectionPanel = main.hud.panels.door
	(door.find_child("RefuseStranger", true, false) as Button).pressed.emit()
	dialog.close()
	_check("confirm: cancelling stranger dismissal keeps them at the door", is_same(Inspection.current(), stranger))
	(door.find_child("ShootStranger", true, false) as Button).pressed.emit()
	dialog.close()
	_check("confirm: cancelling shooting leaves the visitor alive", is_same(Inspection.current(), stranger))
	door.close()
	Inspection.queue().clear()
	Features.set_override("features", "strangers", null)
	await wait(0.2)
	main.hud.open_panel("god")
	Dev.confirm_preview()
	_check("confirm: GOD MODE previews the actual dialog", dialog.is_open)
	dialog.close()
	var calls := [0]
	Features.set_override("features", "confirm_actions", false)
	ConfirmPanel.ask(main.hud.panels.god, "test", "test", "test", func(): calls[0] += 1)
	_check("confirm: feature off restores direct actions without leaving a modal", calls[0] == 1 and not dialog.is_open)
	main.hud.panels.god.close()
	await wait(0.2)
	if saved_store.is_empty():
		Save.wipe()
	else:
		Save.write(saved_store)
	Account.a = saved_account
	Game.s = saved_state
	Game.started = saved_started
	Game.set_process(saved_processing)
	for key in saved_settings:
		Settings.set_value(key, saved_settings[key])
	Features.layers.dev = saved_features
	Features.changed.emit()
	main.hud.title_screen.visible = saved_title
	Game._emit_all(true)
	get_window().size = saved_size
	await wait(0.3)


func _settings_test() -> void:
	get_window().size = Vector2i(720, 1280)
	await wait(1.2)
	Settings.reset_defaults()
	_check("settings: Music + SFX buses exist", AudioServer.get_bus_index("Music") > 0 and AudioServer.get_bus_index("SFX") > 0)
	# no send (or Master) = mixed into Master
	var sends := Settings.BUSES.filter(func(b): return AudioServer.get_bus_index(b) <= 0 or not str(AudioServer.get_bus_send(AudioServer.get_bus_index(b))) in ["", "Master"])
	_check("settings: every game bus mixes into Master (MV-560) %s" % [sends], sends.is_empty())
	var src := FileAccess.get_file_as_string("res://scripts/autoload/settings.gd")
	_check("settings: no set_bus_send call (MV-560: it silences the web build's samples)", src != "" and not src.contains("AudioServer.set_bus_send("))
	Settings.set_value("master", 0.3)
	Settings.set_value("sfx", 0.5)
	_check("settings: master volume applied", absf(AudioServer.get_bus_volume_linear(0) - 0.3) < 0.01)
	_check("settings: sfx volume applied", absf(AudioServer.get_bus_volume_linear(AudioServer.get_bus_index("SFX")) - 0.5) < 0.01)
	Settings.set_value("mute", true)
	_check("settings: mute", AudioServer.is_bus_mute(0))
	Settings.set_value("fps", 30)
	_check("settings: 30 fps cap", Engine.max_fps == 30)
	Settings.set_value("crt", false)
	_check("settings: CRT filter off", not main.crt.visible)
	Settings.set_value("fx_gpu", false)
	_check("settings: CPU particles", not FX.use_gpu)
	Settings.set_value("shake", false)
	main._shake = 0.0
	main.shake(6.0)
	_check("settings: screen shake off", main._shake == 0.0)
	Settings.set_value("gore", false)
	var n0: int = main.combat_view.get_child_count()
	main.combat_view._gore(Vector2(100, 200), 8, true)
	main.combat_view._splat(Vector2(100, 200))
	_check("settings: gore off spawns nothing", main.combat_view.get_child_count() == n0)
	var s0: float = main.pixel_scale
	Settings.set_value("ui_scale", "small")
	await wait(0.5)
	_check("settings: smaller pixel scale", main.pixel_scale == maxf(1.0, s0 - 1.0))
	Settings.set_value("zoom", "wide")
	_check("settings: camera default", main.zoom_mode == "wide")
	main.cycle_zoom()
	_check("settings: zoom button remembered", Settings.get_value("zoom") == main.zoom_mode)
	# persisted apart from the save: reload from storage
	Settings.v = Settings.DEFAULTS.duplicate()
	Settings._load()
	_check("settings: persisted", is_equal_approx(float(Settings.get_value("master")), 0.3) and int(Settings.get_value("fps")) == 30 and Settings.get_value("gore") == false)
	Settings.reset_defaults()
	await wait(0.5)
	_check("settings: defaults restored", main.crt.visible and FX.use_gpu and Engine.max_fps == 60 and main.pixel_scale == s0)
	# version details
	_check("about: Godot 4.7.2-stable", BuildInfo.godot_version() == "4.7.2-stable")
	_check("about: version rows", BuildInfo.rows().size() >= 8 and BuildInfo.as_text().contains("Apocarlypse: Mobile Vault v" + BuildInfo.GAME_VERSION))
	_check("about: trace uses the game version", Trace.VERSION == BuildInfo.GAME_VERSION)
	# the window, each tab
	main.hud.open_settings()
	await wait(0.6)
	await shot("settings_game")
	(main.hud.settings_panel._list.get_parent() as ScrollContainer).scroll_vertical = 400
	await wait(0.3)
	await shot("settings_game_b")
	Settings.set_value("master", 0.6)
	await wait(0.2)
	_check("settings: tab not rebuilt on change", (main.hud.settings_panel._list.get_parent() as ScrollContainer).scroll_vertical > 0)
	Settings.reset_defaults()
	main.hud.settings_panel.open_tab("data")
	await wait(0.4)
	await shot("settings_data")
	main.hud.settings_panel.open_tab("about")
	await wait(0.4)
	await shot("settings_about")
	await _settings_privacy_test()
	main.hud.open_settings("about")
	await wait(0.4)
	# save tools
	var path := Settings.export_save()
	_check("save: exported", path != "" and FileAccess.file_exists(path))
	var text := FileAccess.get_file_as_string(path)
	_check("save: export is a valid save", Settings.validate_save(text) == "")
	_check("save: junk rejected", Settings.validate_save("{\"hello\": 1}") != "" and Settings.validate_save("not json") != "")
	DirAccess.remove_absolute(path)
	main.hud.settings_panel._on_reset_pressed()
	_check("save: reset waits for confirmation", Save.has_save() and main.hud.confirmation.is_open)
	main.hud.confirmation.close()
	main.hud.settings_panel.close()
	await wait(0.3)
	Settings.reset_progress(false)
	_check("save: progress wiped", not Save.has_save() and not Game.started)
	# settings from the title menu
	main.hud.title_screen.modulate.a = 1.0
	main.hud.title_screen.visible = true
	main.hud.title_screen.refresh_buttons()
	main.hud.open_settings("about")
	await wait(0.6)
	await shot("settings_from_title")
	_check("settings: opens over the title menu", main.hud.settings_panel.visible and main.hud.settings_panel.get_index() > main.hud.title_screen.get_index())
	main.hud.settings_panel.close()


# ------------------------------------------------------------------ v4.4 expedition special encounters
func _enc_start(sup: Dictionary) -> bool:
	var ids := []
	for dd in Game.s.dwellers:
		if not Game.is_away(dd) and ids.size() < 2:
			ids.append(int(dd.id))
	Game.s.res.food = maxf(float(Game.s.res.food), 300.0)
	Game.s.res.water = maxf(float(Game.s.res.water), 300.0)
	Game.s.items["ammo"] = maxi(int(Game.s.items.get("ammo", 0)), 30)
	Game.s.items["stimpack"] = maxi(int(Game.s.items.get("stimpack", 0)), 5)
	var ok := Expedition.start("scav", ids, sup)
	if ok:
		Game.s.exp.erase("enc")
	return ok


func _enc_finish() -> Dictionary:
	var got := {}
	var cb := func(r): got.merge(r)
	Expedition.expedition_finished.connect(cb)
	# the save is JSON: ids/numbers come back as floats
	Game.s.exp = JSON.parse_string(JSON.stringify(Game.s.exp))
	Game.s.exp.start = float(Game.s.exp.start) - 99999.0
	Expedition.tick(false)
	Expedition.expedition_finished.disconnect(cb)
	await wait(0.6)
	if main.hud.panels.expedition.is_open:
		main.hud.panels.expedition.report = {}
		main.hud.panels.expedition.close()
	await wait(0.3)
	return got


func _encounter_test() -> void:
	var sup := {"food": 10, "water": 10, "stimpack": 1, "ammo": 10, "antibiotics": 0}
	_check("encounter: rare (under 30 percent per trip) even in the worst site", Encounter.chance_for("market") < 0.3 and Encounter.chance_for("helios") < 0.3 and Encounter.chance_for("market") > 0.05)
	Game.s["enc_recent"] = ["survivor", "vault", "floor"]
	var rep_bad := false
	for i in 200:
		if Encounter.pick(7) in ["survivor", "vault", "floor"]:
			rep_bad = true
	_check("encounter: never repeats one of the last 3", not rep_bad)
	var low_bad := false
	Game.s["enc_recent"] = []
	for i in 200:
		if Encounter.pick(1) in ["cry", "toxic"]:
			low_bad = true
	_check("encounter: dangerous ones stay out of easy sites", not low_bad)
	# 1) hidden survivor -> invite aboard: the refugee walks home with the team
	_check("encounter: expedition starts", _enc_start(sup))
	Encounter.trigger_now("survivor")
	await wait(0.8)
	_check("encounter: pops up while the team is out", Encounter.pending() and main.hud.encounter_popup.is_open)
	_check("encounter: remembered for anti-repeat", Encounter.recent().has("survivor"))
	await shot("encounter_survivor")
	main.hud.encounter_popup.close()
	main.hud._refresh_expedition()
	_check("encounter: HUD chip asks for orders", main.hud._exp_lbl.text.contains("จุดพิเศษ"))
	main.hud.panels.expedition.report = {}
	main.hud.open_expedition("scav")
	await wait(0.8)
	_check("encounter: expedition panel shows the radio button", main.hud.panels.expedition._enc_btn.visible)
	await shot("encounter_panel_button")
	main.hud.panels.expedition._enc_btn.pressed.emit()
	await wait(0.6)
	_check("encounter: radio button reopens the choice", main.hud.encounter_popup.is_open and not main.hud.panels.expedition.is_open)
	var pop0: int = Game.s.dwellers.size()
	var door0: int = Inspection.queue().size()
	var ch0: Dictionary = Encounter.def("survivor").choices[0]
	var room := Encounter.room_free()
	if room:
		main.hud.encounter_popup.choose(0)
		await wait(0.5)
		await shot("encounter_result")
		_check("encounter: invite resolves", not Encounter.pending() and int(Encounter.state().recruits) == 1)
	else:
		_check("encounter: invite blocked when bunks are full", Encounter.blocked(ch0) != "")
		main.hud.encounter_popup.choose(1)
		await wait(0.5)
		await shot("encounter_result")
		_check("encounter: share food spends packed supplies", int(Expedition.state().sup.food) == 0 and not Encounter.pending())
	await wait(1.4)
	var epop: EncounterPopup = main.hud.encounter_popup
	var etx: Array = _find_type(epop.body, "Label").map(func(l): return str(l.text))
	_check("encounter outcome: radio stamp", etx.has("MISSION SUCCESS") or etx.has("MISSION\nSUCCESS") or etx.has("MAYDAY"))
	_check("encounter outcome: haul/supply rows", _find_type(epop.body, "GridContainer").size() == 1 and (etx.has("+1") or etx.has("-10") or etx.any(func(t): return t.begins_with("-"))))
	_check("encounter outcome: inside window %s" % [_outside(epop.body, epop.box.get_global_rect().grow(1.0))], _outside(epop.body, epop.box.get_global_rect().grow(1.0)).is_empty())
	await shot("encounter_result_full")
	main.hud.encounter_popup.close()
	var r1 := await _enc_finish()
	_check("encounter: report carries the encounter", r1.has("enc") and str(r1.get("enc", {}).get("id", "")) == "survivor")
	var xp: ExpeditionPanel = main.hud.panels.expedition
	xp.report = r1
	xp.open()
	await wait(1.6)
	var rtx: Array = _find_type(xp.body, "Label").map(func(l): return str(l.text))
	_check("expedition report: stamp + crew chips", (rtx.has("MISSION SUCCESS") or rtx.has("MISSION\nSUCCESS") or rtx.has("FAILED") or rtx.has("LOST")) and rtx.has(">CREW"))
	_check("expedition report: gains + radio box", r1.has("gain") and rtx.has(">RADIO"))
	_check("expedition report: inside window", _outside(xp.body, xp.box.get_global_rect().grow(1.0)).is_empty())
	await shot("expedition_report")
	xp.report = {}
	xp.close()
	await wait(0.3)
	if room:
		# offer_recruit(.., 1.0) can send an exceptional refugee to the door for inspection instead (~15%)
		_check("encounter: refugee joined on return", Game.s.dwellers.size() == pop0 + 1 or Inspection.queue().size() == door0 + 1)
	# 2) buried safe -> pry it open: rare loot or an injury, plus extra time
	_check("encounter: second expedition starts", _enc_start(sup))
	Encounter.trigger_now("vault")
	await wait(0.6)
	var dur0 := float(Expedition.state().dur)
	var hp0 := 0.0
	for d in Expedition.team():
		hp0 += float(d.hp)
	var stash0: int = Loot.stash().size()
	Encounter.rng.seed = 7
	var res: Dictionary = Encounter.choose(0)
	var hp1 := 0.0
	for d in Expedition.team():
		hp1 += float(d.hp)
	_check("encounter: risky choice costs time", is_equal_approx(float(Expedition.state().dur), dur0 + 60.0))
	if res.ok:
		_check("encounter: pry success banks rare gear", int(Encounter.state().bonus.get("_gear_rare", 0)) == 1)
	else:
		_check("encounter: pry failure injures the explorer", hp1 < hp0)
	main.hud.encounter_popup.close()
	await _enc_finish()
	if res.ok:
		_check("encounter: rare gear delivered", Loot.stash().size() > stash0)
	# 3) toxic pharmacy: a choice the team didn't pack for is refused
	_check("encounter: third expedition starts", _enc_start(sup))
	Encounter.trigger_now("toxic")
	await wait(0.6)
	await shot("encounter_toxic")
	var dose: Dictionary = Encounter.def("toxic").choices[1]
	_check("encounter: needs antibiotics in the pack", Encounter.blocked(dose) != "")
	Encounter.choose(1)
	_check("encounter: refused choice keeps it open", Encounter.pending())
	main.hud.encounter_popup.close()
	# ...and nobody answers: the team plays it safe when it walks back
	var r3 := await _enc_finish()
	_check("encounter: unanswered -> team leaves it", str(r3.get("enc", {}).get("text", "")).begins_with("ทีมตัดสินใจเอง"))
	# 4) an encounter still scheduled when the trip ends never happens; old saves without one still finish
	_check("encounter: fourth expedition starts", _enc_start(sup))
	Encounter.roll("cry")
	Game.s.exp.enc.at = Time.get_unix_time_from_system() + 99999999.0
	var r4 := await _enc_finish()
	_check("encounter: scheduled-but-unreached is dropped", not r4.has("enc") and not Expedition.active())


## MV-750: landmarks v2 (switch landmarks_v2): 13 sites at 2x density, wider, ground fades out at both ends,
## per-site door; the site beside the convoy uses it and the switch swaps back to the old 100 px sprite
func _landmarks_v2_test() -> void:
	Features.set_override("features", "landmarks_v2", true)
	for id in Expedition.SITES:
		var key := str(Expedition.SITES[id].sprite)
		var ok := LandmarkArt.on(key)
		_fold("landmarks v2: every site has v2 art", ok, key)
		if not ok:
			continue
		var im: Image = LandmarkArt.texture(key).get_image()
		var w := im.get_width()
		var h := im.get_height()
		_fold("landmarks v2: 2x density and wider than the old 100 px (>= 140 art px)", LandmarkArt.scale(key) == 0.5 and LandmarkArt.size(key).x >= 140.0, key)
		var used := im.get_used_rect()
		_fold("landmarks v2: trimmed, bottom row is the ground", used == Rect2i(0, 0, w, h), key)
		# never cut by a frame: the outer columns hold only a low sliver of ground, not a straight cut wall
		var edge := 0
		for x in [0, w - 1]:
			var n := 0
			for y in h:
				if im.get_pixel(x, y).a > 0.5:
					n += 1
			edge = maxi(edge, n)
		_fold("landmarks v2: both ends fade out (outer columns < 15% opaque)", edge < int(h * 0.15), key)
		var door := LandmarkArt.door(key)
		_fold("landmarks v2: door inside the left 60% of the site", door > 4.0 and door < LandmarkArt.size(key).x * 0.6, key)
		var g := false
		var dx := int(door / LandmarkArt.scale(key))
		for y in range(h - int(h * 0.2), h):
			for x in range(maxi(0, dx - 12), mini(w, dx + 12)):
				if im.get_pixel(x, y).a > 0.5:
					g = true
		_fold("landmarks v2: the door stands in the bottom 20% of the site", g, key)
	_fold_flush()
	if Expedition.active():
		Dev.finish_expedition()
		await wait(0.4)
	Expedition.skip_site()
	await wait(0.2)
	Dev.arrive("hospital")
	await wait(2.6)
	var view: ExpeditionView = main.expedition_view
	_check("landmarks v2: site beside the convoy uses the v2 art at scale 0.5",
		view.site_spr.visible and view.site_spr.scale == Vector2(0.5, 0.5) and view.site_spr.texture.get_width() == int(LandmarkArt.cfg().sites.lm_hospital.w))
	_check("landmarks v2: site stands on the road shoulder", is_equal_approx(view.site_spr.position.y + LandmarkArt.size("lm_hospital").y, ExpeditionView.GROUND_Y + 2.0))
	_check("landmarks v2: team walks to the drawn door", is_equal_approx(view.door_x(), view.site_x() + LandmarkArt.door("lm_hospital")))
	_check("landmarks v2: panel thumbnail is a 128 px crop of the v2 art", LandmarkArt.thumb("lm_hospital").get_size() == Vector2(128, 128))
	for p in main.hud.panels.values():
		if p.is_open:
			p.close()
	Tutorial.skip()
	await wait(0.4)
	await shot("landmarks_v2_hospital")
	Dev.landmarks_v2(false)
	await wait(0.3)
	_check("landmarks v2: switch off -> old 100 px sprite, door x=30",
		view.site_spr.scale == Vector2.ONE and view.site_spr.texture.get_width() == 100 and is_equal_approx(view.door_x(), view.site_x() + 30.0))
	Dev.landmarks_v2(true)
	await wait(0.3)
	_check("landmarks v2: GOD toggle turns it back on", Features.on("landmarks_v2") and view.site_spr.scale == Vector2(0.5, 0.5))
	Expedition.skip_site()
	await wait(0.3)


## MV-758: the new expedition scene (switch exp_scene_v2): approved interiors + ambience + v3 crew expedition clips
func _exp_scene_v2_test() -> void:
	Features.set_override("features", "exp_scene_v2", true)
	_check("exp scene v2: switch on + art imported", ExpeditionFeedV2.ok())
	for k in ["hospital", "store", "bunker", "plant", "lab", "mine", "ruins"]:
		var sc := ExpeditionFeedV2.scene(k)
		var st: Texture2D = load(ExpeditionFeedV2.DIR + str(sc.get("file", "")))
		var am: Texture2D = load(ExpeditionFeedV2.DIR + str(sc.get("amb", {}).get("file", "")))
		_fold("exp scene v2: 1536x200 strip + ambience atlas <= 4096 + hotspot stops", st != null and st.get_size() == Vector2(1536, 200)
			and am != null and am.get_width() <= 4096 and am.get_height() <= 4096 and ExpeditionFeedV2.stops_of(sc).size() >= 3, k)
	_fold_flush()
	for cid in V3Art.crew_ids():
		var sf := V3Art.crew_frames(cid)
		var ok := true
		for c in ["gunwalk", "torchwalk", "search", "wall", "carrywalk", "shoot"]:
			ok = ok and sf.has_animation(c) and sf.get_frame_count(c) > 0
		var tw := V3Art.clip_info(cid, "torchwalk")
		_fold("exp scene v2: every v3 crew has the expedition clips + a lens point per torchwalk frame",
			ok and (tw.get("lens", []) as Array).size() == int(tw.get("n", -1)), cid)
	_fold_flush()
	_check("exp scene v2: high wall cabinet -> wall clip, floor crate -> search, door -> construct",
		ExpeditionFeedV2.clip_for({"action": "search", "rect": [250, 72, 38, 38]}) == "wall"
		and ExpeditionFeedV2.clip_for({"action": "search", "rect": [3, 122, 24, 26]}) == "search"
		and ExpeditionFeedV2.clip_for({"action": "force_door", "rect": [0, 80, 30, 70]}) == "construct")
	var sup := {"food": 10, "water": 10, "stimpack": 1, "ammo": 10, "antibiotics": 0}
	if not Expedition.active():
		_check("exp scene v2: expedition starts", _enc_start(sup))
	Game.s.exp.site = "hospital"
	Game.s.exp.dur = maxf(float(Game.s.exp.dur), 600.0)
	Game.s.exp.start = Time.get_unix_time_from_system() - 2.5
	main.hud.open_expedition("hospital")
	await wait(0.8)
	var feed = main.hud.panels.expedition._feed
	_check("exp scene v2: the panel shows the v2 scene", feed is ExpeditionFeedV2 and feed.size.y >= ExpeditionFeedV2.H)
	if not feed is ExpeditionFeedV2:
		main.hud.panels.expedition.close()
		return
	_check("exp scene v2: dark site -> leader walks in with the flashlight, beam from the lens",
		feed.member_clip(0) == "torchwalk" and feed.member_clip(1) == "gunwalk"
		and Rect2(feed._crew[0].position + Vector2(-32, -64), Vector2(64, 64)).has_point(feed.lens_point(0)))
	await shot("exp_scene_v2_walkin")
	var f0: int = feed.amb_frame()
	await wait(0.3)
	_check("exp scene v2: the ambience loop advances", feed.amb_frame() != f0)
	Game.s.exp.start = Time.get_unix_time_from_system() - (7.0 + 2 * ExpeditionFeedV2.BEAT2 + 9.0)
	feed.setup()
	await wait(0.4)
	var clips := ["search", "wall", "work", "construct", "gunwalk", "torchwalk", "carrywalk", "idle", "shoot"]
	_check("exp scene v2: the squad works the hotspots", feed.member_status(0) != "" and feed.member_clip(0) in clips and feed.member_clip(1) in clips)
	await shot("exp_scene_v2_search")
	var fb := -1
	for tries in 40:
		Game.s.exp.seed = 2000 + tries
		feed.setup()
		for b in range(1, 11):
			if feed.plan(b).fight and not bool(feed.plan(b).melee):
				fb = b
				break
		if fb >= 0:
			break
	_check("exp scene v2: stages a gunfight", fb >= 0)
	if fb >= 0:
		Game.s.exp.start = Time.get_unix_time_from_system() - (7.0 + fb * ExpeditionFeedV2.BEAT2 + float(feed.plan(fb).spawn) + 2.0)
		feed.setup()
		await wait(0.3)
		_check("exp scene v2: fighter shoots a v2 monster", feed.member_clip(int(feed.plan(fb).fighter)) == "shoot" and feed._mob.visible)
		await shot("exp_scene_v2_fight")
	Game.s.exp.site = "plant"
	Game.s.exp.start = Time.get_unix_time_from_system() - (float(Game.s.exp.dur) - 2.0)
	feed.setup()
	await wait(0.4)
	_check("exp scene v2: lit site, team carries the haul home", feed.member_clip(0) == "carrywalk" and feed._crew[0].flip_h)
	await shot("exp_scene_v2_walkout")
	for alt in ["store", "bunker", "lab", "mine", "ruins"]:
		Game.s.exp.site = {"store": "market", "bunker": "depot", "lab": "lab", "mine": "mine", "ruins": "stilt_town"}[alt]
		Game.s.exp.start = Time.get_unix_time_from_system() - (7.0 + 1 * ExpeditionFeedV2.BEAT2 + 9.0)
		feed.setup()
		await wait(0.4)
		await shot("exp_scene_v2_" + alt)
	main.hud.panels.expedition.close()
	Dev.exp_scene_v2(false)
	main.hud.open_expedition("hospital")
	await wait(0.4)
	_check("exp scene v2: switch off -> old feed", not main.hud.panels.expedition._feed is ExpeditionFeedV2)
	main.hud.panels.expedition.close()
	Dev.exp_scene_v2(true)
	_check("exp scene v2: GOD toggle turns it back on", Features.on("exp_scene_v2"))
	Game.s.exp.site = "scav"
	await _enc_finish()


## MV-766: engine menu art v2 (switch engine_art_v2): 112x80 still + 8-frame running loop per engine type
func _engine_art_v2_test() -> void:
	Features.set_override("features", "engine_art_v2", true)
	for id in EngineBay.TYPES:
		var st := EngineArt.still(id)
		var sh: Texture2D = load(EngineArt.DIR + "eng_" + id + "_run.png")
		_fold("engine art v2: every engine has a 112x80 still + 8-frame 896x80 loop",
			st != null and st.get_size() == Vector2(112, 80) and sh != null and sh.get_size() == Vector2(896, 80), id)
	_fold_flush()
	_check("engine art v2: frame cells", EngineArt.frame_rect(3) == Rect2(336, 0, 112, 80) and EngineArt.frame_rect(9) == Rect2(112, 0, 112, 80))
	var ep = main.hud.panels.engine
	ep.tab = "status"
	main.hud.open_panel("engine")
	await wait(0.5)
	var art: TextureRect = ep.find_child("EngineArt", true, false)
	_check("engine art v2: status shows the 112x80 loop", art != null and art.texture is AtlasTexture and art.texture.get_size() == Vector2(112, 80))
	if art != null and art.texture is AtlasTexture:
		var r0: Rect2 = (art.texture as AtlasTexture).region
		await wait(0.5)
		var r1: Rect2 = (art.texture as AtlasTexture).region
		if EngineArt.running():
			_check("engine art v2: the loop plays while driving", r1 != r0)
		else:
			_check("engine art v2: parked = still frame held", r1 == EngineArt.frame_rect(0))
	await shot("engine_art_v2_status")
	ep.tab = "engines"
	ep.refresh()
	await wait(0.4)
	var halves := 0
	for n in ep.find_children("*", "TextureRect", true, false):
		var tr := n as TextureRect
		if tr.custom_minimum_size == Vector2(56, 40) and tr.texture != null and tr.texture.get_size() == Vector2(112, 80) \
				and tr.stretch_mode == TextureRect.STRETCH_KEEP_ASPECT_CENTERED:
			halves += 1
	_check("engine art v2: swap list shows the stills at half size", halves >= 1)
	await shot("engine_art_v2_engines")
	ep.tab = "status"
	ep.close()
	Dev.engine_art_v2(false)
	_check("engine art v2: switch off -> old 56x40 art", not Features.on("engine_art_v2") and EngineArt.anim_texture("diesel4").get_size() == Vector2(56, 40))
	main.hud.open_panel("engine")
	await wait(0.4)
	var art_off: TextureRect = ep.find_child("EngineArt", true, false)
	_check("engine art v2: menu falls back to the old art", art_off != null and art_off.texture.get_size() == Vector2(56, 40) and Atlas.tex("eng_diesel4").get_size() == Vector2(56, 40))
	ep.close()
	Dev.engine_art_v2(true)
	_check("engine art v2: GOD toggle turns it back on", Features.on("engine_art_v2"))
	main.hud.open_panel("god")
	main.hud.panels.god.tab = "veh"
	main.hud.panels.god.refresh()
	await wait(0.3)
	_check("engine art v2: GOD row", _find_text(main.hud.panels.god, "MV-766 เมนูห้องเครื่อง"))
	main.hud.panels.god.close()
	await wait(0.2)


## MV-717: new 320x160 encounter art with the code flashlight (switch enc_art_v2)
func _enc_art_v2_test() -> void:
	Features.set_override("features", "enc_art_v2", true)
	var sizes_ok := true
	for id in Encounter.ENCOUNTERS:
		var img: String = Encounter.def(id).image
		var st := EncArt.still(img)
		var sh: Texture2D = load(EncArt.DIR + img + "_anim.png")
		if st == null or st.get_size() != Vector2(320, 160) or sh == null or sh.get_size() != Vector2(320 * 8, 160 * 6):
			sizes_ok = false
	_check("enc art v2: every encounter has a 320x160 still + 8x6 sheet", sizes_ok)
	_check("enc art v2: sweep plays once, then the hold part loops",
		EncArt.frame_at(0.0) == 0 and EncArt.frame_at(4.75) == 47 and EncArt.frame_at(4.8) == 18 and EncArt.frame_at(7.79) == 47 and EncArt.frame_at(7.8) == 18)
	_check("enc art v2: frame cells", EncArt.frame_rect(9) == Rect2(320, 160, 320, 160))
	var sup := {"food": 10, "water": 10, "stimpack": 1, "ammo": 10, "antibiotics": 0}
	if not Expedition.active():
		_check("enc art v2: expedition starts", _enc_start(sup))
	Encounter.trigger_now("cry")
	await wait(0.8)
	var pop = main.hud.encounter_popup
	_check("enc art v2: popup open", pop.is_open)
	var rect: TextureRect = pop.media.get_child(0)
	_check("enc art v2: popup shows the 320x160 animated art", rect.texture is AtlasTexture and rect.texture.get_size() == Vector2(320, 160))
	var r0: Rect2 = (rect.texture as AtlasTexture).region
	await wait(0.6)
	_check("enc art v2: the flashlight animation advances", (rect.texture as AtlasTexture).region != r0)
	await shot("enc_art_v2_cry")
	pop.close()
	Dev.enc_art_v2(false)
	_check("enc art v2: switch off -> old 160x80 art", not Features.on("enc_art_v2") and EncArt.anim_texture("enc_cry").get_size() == Vector2(160, 80))
	pop.show_encounter()
	await wait(0.4)
	_check("enc art v2: popup falls back to the old art", (pop.media.get_child(0) as TextureRect).texture.get_size() == Vector2(160, 80))
	pop.close()
	Dev.enc_art_v2(true)
	_check("enc art v2: GOD toggle turns it back on", Features.on("enc_art_v2"))
	pop.show_encounter()
	await wait(0.3)
	pop.choose(Encounter.def("cry").choices.size() - 1)
	await wait(0.4)
	_check("enc art v2: result shows the 320x160 still", (pop.media.get_child(0) as TextureRect).texture.get_size() == Vector2(320, 160))
	await shot("enc_art_v2_cry_result")
	pop.close()
	await _enc_finish()


## MV-730: road event art v2 (switch event_art_v2): 320x160 no-vehicle scenes + 80-frame story sheets
func _event_art_v2_test() -> void:
	Features.set_override("features", "event_art_v2", true)
	for id in Data.EVENTS:
		var img: String = Data.EVENTS[id].image
		var st := EventArt.still(img)
		var sh: Texture2D = load(EventArt.DIR + "ev_" + img + "_anim.png") if ResourceLoader.exists(EventArt.DIR + "ev_" + img + "_anim.png") else null
		_fold("event art v2: every road event has a 320x160 still + 10x8 story sheet", st != null and st.get_size() == Vector2(320, 160)
			and sh != null and sh.get_size() == Vector2(320 * 10, 160 * 8), id)
	_fold_flush()
	_check("event art v2: story plays, holds the last frame 1.6 s, then repeats",
		EventArt.frame_at(0.0) == 0 and EventArt.frame_at(1.05) == 10 and EventArt.frame_at(7.9) == 79 and EventArt.frame_at(9.45) == 79
		and EventArt.frame_at(EventArt.cycle() + 0.05) == 0)
	_check("event art v2: frame cells", EventArt.frame_rect(11) == Rect2(320, 160, 320, 160) and EventArt.frame_rect(79) == Rect2(2880, 1120, 320, 160))
	var pop = main.hud.event_popup
	if Game.active_event != "":
		Game.cancel_event()
	pop.close()
	await wait(0.2)
	Game.trigger_event("rogue_bot")
	await wait(0.8)
	_check("event art v2: popup open", pop.is_open)
	var rect: TextureRect = pop.media.get_child(0)
	_check("event art v2: popup shows the 320x160 story animation", rect.texture is AtlasTexture and rect.texture.get_size() == Vector2(320, 160))
	var r0: Rect2 = (rect.texture as AtlasTexture).region
	await wait(0.6)
	_check("event art v2: the story animation advances", (rect.texture as AtlasTexture).region != r0)
	await shot("event_art_v2_robot")
	pop.refresh()
	await wait(0.05)
	_check("event art v2: a rebuilt window keeps the story going (not back to frame 0)",
		((pop.media.get_child(0) as TextureRect).texture as AtlasTexture).region != EventArt.frame_rect(0))
	Dev.event_art_v2(false)
	pop.refresh()
	await wait(0.1)
	_check("event art v2: switch off -> old 160x80 art", not Features.on("event_art_v2") and (pop.media.get_child(0) as TextureRect).texture.get_size() == Vector2(160, 80))
	Dev.event_art_v2(true)
	_check("event art v2: GOD toggle turns it back on", Features.on("event_art_v2"))
	pop.refresh()
	await wait(0.1)
	var pick := 0     # a choice that needs no defenders, so the window really moves on to the result
	var chs: Array = Data.EVENTS["rogue_bot"].choices
	for i in chs.size():
		if str(chs[i].action) != "fight":
			pick = i
			break
	pop._resolve(pick)
	await wait(0.4)
	_check("event art v2: result shows the 320x160 outcome still", pop._outcome_ok != -1
		and not ((pop.media.get_child(0) as TextureRect).texture is AtlasTexture)
		and (pop.media.get_child(0) as TextureRect).texture.get_size() == Vector2(320, 160))
	await shot("event_art_v2_robot_result")
	pop.close()
	await wait(0.3)
	if Game.active_event != "":
		Game.cancel_event()


## random road events: shuffle bag per biome, no back-to-back repeats, survives a save round-trip
func _event_variety_test() -> void:
	var keep := {}
	for k in ["biome", "ev_bag", "ev_bag_biome", "ev_recent"]:
		if Game.s.has(k):
			keep[k] = Game.s[k]
	Game.s.biome = 0
	for k in ["ev_bag", "ev_bag_biome", "ev_recent"]:
		Game.s.erase(k)
	var pool: Array = Data.biome(0).events
	var first: Array = []
	for i in pool.size():
		first.append(Game.next_event_id())
	var all_once := true
	for e in pool:
		if first.count(e) != 1:
			all_once = false
	_check("events: one bag shows every biome event once", all_once and first.size() == pool.size())
	var seq: Array = first.duplicate()
	for i in 300:
		if i == 137:
			# mid-bag save/load: the bag and history come back from JSON and keep going
			var back: Dictionary = JSON.parse_string(JSON.stringify(Game.s))
			for k in ["ev_bag", "ev_bag_biome", "ev_recent"]:
				Game.s[k] = back[k]
		seq.append(Game.next_event_id())
	var gap_ok := true
	var min_gap := 999
	for i in seq.size():
		for j in range(maxi(0, i - Game.EVENT_NO_REPEAT), i):
			if seq[j] == seq[i]:
				gap_ok = false
		var prev := -1
		for j in range(i - 1, -1, -1):
			if seq[j] == seq[i]:
				prev = j
				break
		if prev >= 0:
			min_gap = mini(min_gap, i - prev)
	_check("events: no repeat within %d draws (min gap %d)" % [Game.EVENT_NO_REPEAT, min_gap], gap_ok)
	var counts := {}
	for e in seq:
		counts[e] = int(counts.get(e, 0)) + 1
	var lo := 9999
	var hi := 0
	for e in pool:
		lo = mini(lo, int(counts.get(e, 0)))
		hi = maxi(hi, int(counts.get(e, 0)))
	_check("events: even spread over %d draws (min %d / max %d)" % [seq.size(), lo, hi], hi - lo <= 2)
	var rounds_differ := false
	for r in range(1, seq.size() / pool.size()):
		if seq.slice(r * pool.size(), (r + 1) * pool.size()) != first:
			rounds_differ = true
	_check("events: order changes between rounds (not a fixed pattern)", rounds_differ)
	var recent: Array = Game.s.ev_recent.duplicate()
	Game.s.biome = 1
	var next := Game.next_event_id()
	_check("events: biome change keeps the no-repeat window", next != "" and not recent.has(next) and Data.biome(1).events.has(next))
	for k in ["ev_bag", "ev_bag_biome", "ev_recent"]:
		Game.s.erase(k)
	Game.s.merge(keep, true)
	var d: Dictionary = Game.s.dwellers[0]
	var lrng := RandomNumberGenerator.new()
	var lines: Array = []
	for i in 6:
		lines.append(Lore.pick_line(d, lrng))
	var dup := false
	for i in range(1, lines.size()):
		if lines[i] == lines[i - 1]:
			dup = true
	_check("chatter: no line said twice in a row", not dup and lines[0] != "")


## v4.4 strangers at the door: rare elite recruits, circumstantial tells, inspection points, the call,
## delayed secrets (infected / mimic / thief / raider), JSON round-trip, timeout, UI screenshots
func _inspection_test() -> void:
	for k in Dev.flags:
		Dev.flags[k] = false
	Game.s.erase("insp")
	# MV-719: screening ships switched off; these checks cover the system itself
	_check("inspect: strangers switch is off by default", not Features.on("strangers") and Features.source("features", "strangers") == "default")
	var n_off: int = Game.s.dwellers.size()
	var off_d := Game.offer_recruit("radio", 1000.0)
	_check("inspect: switch off = a sure elite boards straight away", not off_d.is_empty() and Game.s.dwellers.size() == n_off + 1
		and Inspection.queue().is_empty() and not Inspection.pending())
	if not off_d.is_empty():
		Game.s.dwellers.erase(off_d)
		Game.dwellers_changed.emit()
	Inspection.queue_candidate("test", "rare", "human")
	Inspection.tick(Inspection.WAIT_SEC + 1.0, false)
	_check("inspect: switch off = a waiting stranger stays hidden and keeps their place", not Inspection.pending()
		and not Inspection.halting() and Inspection.queue().size() == 1)
	Inspection.queue().clear()
	Features.set_override("features", "strangers", true)
	# rarity: ~6 % rare + ~1.5 % very rare of all recruit offers
	var rare := 0
	var vrare := 0
	for i in 20000:
		match Inspection.roll_grade():
			"rare": rare += 1
			"very_rare": vrare += 1
	_check("inspect: elite recruits are rare (%d rare / %d very rare of 20000)" % [rare, vrare],
		rare > 900 and rare < 1500 and vrare > 180 and vrare < 450)
	# every bad apple leaves at least one real clue; humans are mostly clean
	var clue_ok := true
	for kind in ["infected", "mimic", "thief", "raider"]:
		for i in 200:
			if Inspection._tell_count(kind, Inspection._roll_signs(kind)) < 1:
				clue_ok = false
	_check("inspect: impostors always show >= 1 tell", clue_ok)
	var flagged := 0
	for i in 400:
		var sg := Inspection._roll_signs("human")
		for chk in Inspection.CHECKS:
			if str(sg[chk]) != "normal":
				flagged += 1
				break
	_check("inspect: honest people sometimes look suspicious (%d/400)" % flagged, flagged > 40 and flagged < 300)
	# the recruit hook: an elite roll queues a stranger instead of boarding
	var n0: int = Game.s.dwellers.size()
	var r := Game.offer_recruit("test", 1000.0)
	_check("inspect: elite offer waits at the door", r.is_empty() and Inspection.pending() and Game.s.dwellers.size() == n0)
	Game.s.insp.queue.clear()
	var c := Inspection.queue_candidate("test", "very_rare", "mimic")
	_check("inspect: very rare stranger has a top stat + 3 good traits",
		int(c[str(c.best)]) >= 9 and (c.traits as Array).size() == 3 and (c.traits as Array).all(func(t): return not Crew.TRAITS[t].get("bad", false)))
	var pts := int(c.points)
	Inspection.check(c, "eyes")
	Inspection.check(c, "eyes")
	_check("inspect: a check costs one point, re-looking is free", int(c.points) == pts - 1 and c.seen.has("eyes"))
	for chk in Inspection.CHECKS:
		Inspection.check(c, chk)
	_check("inspect: can't check everything (points run out)", int(c.points) == 0 and c.seen.size() == pts and c.seen.size() < Inspection.CHECKS.size())
	# save round-trip: JSON turns ints into floats; the stranger must still work
	Inspection.queue_candidate("test", "rare", "thief")
	Game.s.insp = JSON.parse_string(JSON.stringify(Game.s.insp))
	var back := Inspection.queue()[1] as Dictionary
	var sg2 := Inspection.check(back, "story")
	_check("inspect: stranger survives a save round-trip", Inspection.queue().size() == 2 and sg2 != "" and int(back.points) == int(back.max_points) - 1)
	Inspection.queue_candidate("test", "rare", "human")
	_check("inspect: at most %d strangers wait" % Inspection.MAX_QUEUE, Inspection.queue().size() == Inspection.MAX_QUEUE)
	# open the door UI on the mimic and look at a detail
	main.hud.open_door()
	await wait(0.6)
	var panel: InspectionPanel = main.hud.panels.door
	_check("inspect: door panel opens", panel.is_open and _find_text(panel, str(Inspection.current().name)))
	panel._last_check = "eyes"
	panel.refresh()
	await wait(0.3)
	await shot("inspect_door")
	panel._guide = true
	panel.refresh()
	await wait(0.3)
	await shot("inspect_guide")
	panel.close()
	await wait(0.3)
	# turn away / shoot
	Game.s.insp.queue.clear()
	var h := Inspection.queue_candidate("test", "rare", "human")
	Game.s.dwellers[0].happy = 80.0
	var happy0 := 80.0
	var mem0 := (Game.s.get("memorial", []) as Array).size()
	Inspection.shoot(h)
	_check("inspect: shooting an innocent hurts morale + memorial", float(Game.s.dwellers[0].happy) <= happy0 - 19.0 and Game.s.memorial.size() == mem0 + 1)
	var th := Inspection.queue_candidate("test", "rare", "thief")
	var scrap0 := float(Game.s.res.scrap)
	Inspection.shoot(th)
	_check("inspect: shooting a thief recovers their loot", float(Game.s.res.scrap) > scrap0 and int(Game.s.insp.stats.caught) >= 1)
	var rf := Inspection.queue_candidate("test", "rare", "raider")
	_check("inspect: turning away clears the door", Inspection.refuse(rf) != "" and not Inspection.pending())
	# admitted impostors go off later
	while Game.s.dwellers.size() > Game.pop_cap() - 4:
		Game.s.dwellers.pop_back()
	for d in Game.s.dwellers:
		d.hp = d.max_hp
	var inf := Inspection.admit(Inspection.queue_candidate("test", "rare", "infected"))
	_check("inspect: admitted infected hides a secret", not inf.is_empty() and inf.has("secret") and not Crew.is_infected(inf))
	Inspection.tick(400.0, false)
	_check("inspect: infection breaks out later", Crew.is_infected(inf) and not inf.has("secret"))
	var food0 := float(Game.s.res.food)
	Game.s.res.food = maxf(food0, 100.0)
	food0 = float(Game.s.res.food)
	var thf := Inspection.admit(Inspection.queue_candidate("test", "rare", "thief"))
	thf.secret = JSON.parse_string(JSON.stringify(thf.secret))   # as loaded from a save
	Inspection.tick(400.0, false)
	_check("inspect: thief robs the larder and runs", not Game.s.dwellers.has(thf) and float(Game.s.res.food) < food0)
	var hull0 := float(Game.s.hull)
	var rd := Inspection.admit(Inspection.queue_candidate("test", "rare", "raider"))
	Inspection.tick(400.0, false)
	_check("inspect: raider mole sabotages the hull", not Game.s.dwellers.has(rd) and float(Game.s.hull) < hull0)
	var before: int = Game.s.dwellers.size()
	var mm := Inspection.admit(Inspection.queue_candidate("test", "rare", "mimic"))
	Inspection.tick(400.0, false)
	_check("inspect: mimic shows itself and leaves (maybe with a victim)", not Game.s.dwellers.has(mm) and Game.s.dwellers.size() <= before)
	var hm := Inspection.admit(Inspection.queue_candidate("test", "rare", "human"))
	Inspection.tick(400.0, false)
	_check("inspect: an honest elite just stays", Game.s.dwellers.has(hm) and not hm.has("secret") and int(hm.str) + int(hm["int"]) + int(hm.agi) >= 15)
	_check("inspect: revelations logged", (Game.s.get("insp_log", []) as Array).size() >= 4)
	# nobody answers -> they walk away
	Inspection.queue_candidate("test", "rare", "human")
	Inspection.tick(Inspection.WAIT_SEC + 1.0, false)
	_check("inspect: unanswered stranger leaves", not Inspection.pending())
	Features.set_override("features", "strangers", null)
	print("[autotest] inspection checks done: %d failed total" % _fails)
func _fake_run(gen: int) -> Dictionary:
	return {"rooms": [], "res": {}, "dwellers": [], "meta": {"gen": gen}, "saved_at": Cloud.now()}


func _local_gen() -> int:
	return int(Account.account_of(Save.read()).get("meta", {}).get("gen", -1))


## anti-cheat F0/F1 (MV-174): the offline catch-up is capped by the server's last accepted save, the account
## counts simulated seconds, a write refused for coming too soon stays queued, GOD tests stay read-only.
## The server side (0006_anticheat.sql) is tested on PostgreSQL by tools/test_error_spike.sh.
func _anticheat_test() -> void:
	Features.clear_overrides()
	var t := 2_000_000_000.0
	_check("anticheat: no server time = the save's own time", is_equal_approx(Game.offline_elapsed(t - 4 * 3600.0, t), 4 * 3600.0))
	_check("anticheat: saved_at moved back is capped by the server", is_equal_approx(Game.offline_elapsed(t - 4 * 3600.0, t, t - 600.0), 600.0))
	_check("anticheat: played offline since the last upload keeps its shorter time", is_equal_approx(Game.offline_elapsed(t - 300.0, t, t - 3 * 3600.0), 300.0))
	_check("anticheat: a save from the future gives nothing", Game.offline_elapsed(t + 50.0, t, t - 600.0) == 0.0)
	# the account counts simulated time, online and offline
	if not Game.started:
		main._on_start(true)
		await wait(0.5)
	Tutorial.skip()
	var sim0 := float(Account.a.get("life", {}).get("sim_sec", 0.0))
	Game._simulate(10.0, true)
	var sim1 := float(Account.a.life.get("sim_sec", 0.0))
	_check("anticheat: account counts simulated seconds (%.1f -> %.1f)" % [sim0, sim1], sim1 >= sim0 + 10.0 and sim1 < sim0 + 11.0)
	Game.save_game()
	_check("anticheat: sim_sec is in the saved account", float(Account.account_of(Save.read()).get("life", {}).get("sim_sec", 0.0)) >= sim1 - 0.01)
	# cloud: the server time of the last accepted save
	var keep := Save.read()
	var fake = load("res://tools/cloud_fake.gd").new()
	Cloud.session = {}
	Cloud.meta = {"rev": 0, "dirty": false, "wiped": false, "device_id": ""}
	Cloud.server_seen = 0.0
	Cloud._save_session()
	Cloud._save_meta()
	var was_started := Game.started
	Game.started = false        # the sync must not count as an open run (it would ask instead of pulling)
	await Cloud.start_for_test(fake)
	var uid := Cloud.user_id()
	_check("anticheat: upload remembers the server time", Cloud.state == Cloud.State.OK and is_equal_approx(Cloud.server_seen, fake.clock))
	fake.min_gap = 3.0
	var rl := Cloud.rate_limited
	Cloud.meta.dirty = true
	await Cloud.upload()
	_check("anticheat: too-soon write refused, kept for later", Cloud.rate_limited == rl + 1 and Cloud.meta.dirty and Cloud.state == Cloud.State.OK
		and int(fake.rows[uid].rev) == 1)
	fake.clock += 60.0
	await Cloud.upload()
	_check("anticheat: next round goes up", not Cloud.meta.dirty and int(fake.rows[uid].rev) == 2 and is_equal_approx(Cloud.server_seen, fake.clock))
	# a fresh boot reads updated_at of the cloud row
	fake.rows[uid].updated_at = fake.clock - 600.0
	Cloud.server_seen = 0.0
	await Cloud.sync()
	_check("anticheat: sync reads the server's last save time", is_equal_approx(Cloud.server_seen, fake.clock - 600.0))
	# loading a save whose saved_at was moved back 4 hours: only the 10 minutes the server saw count
	Game.started = was_started
	var d := Save.read()
	(d.main as Dictionary).saved_at = Cloud.now() - 4 * 3600.0
	Save.write(d)
	Game.load_game()
	var away := -1
	for i in range(Trace.entries.size() - 1, -1, -1):
		if str(Trace.entries[i].msg) == "loaded save":
			away = int(Trace.entries[i].data.away_sec)
			break
	_check("anticheat: edited saved_at gives only the server's 10 minutes (got %d s)" % away, away >= 590 and away <= 700)
	Features.set_override("features", "anticheat", false)
	_check("anticheat: switch off = the save's own time", int(Game.offline_elapsed(Cloud.now() - 4 * 3600.0, Cloud.now(), Cloud.server_seen if Features.on("anticheat") else 0.0)) == 4 * 3600)
	Features.set_override("features", "anticheat", null)
	# GOD tests: read-only, the save stays clean
	Game.s.stats.erase("cheated")
	var r: Dictionary = Dev.anticheat_time_test()
	_check("anticheat: GOD time test shows the cap", r.client > r.capped and r.capped < 900.0)
	var hit: int = await Dev.anticheat_rate_test()
	_check("anticheat: GOD rate test hits the limit", hit >= 1)
	_check("anticheat: GOD tests don't mark the save as cheated", not bool(Game.s.stats.get("cheated", false)))
	# back to a local-only game
	Save.write(keep)
	Cloud.transport = null
	Cloud.state = Cloud.State.OFF
	Cloud.url = ""
	Cloud.server_seen = 0.0
	Cloud.meta = {"rev": 0, "dirty": false, "wiped": false, "device_id": ""}
	Cloud._save_meta()


## persistent account (MV-159): v1 saves migrate, the account survives the next generation, no picker,
## difficulty is a setting, switch "persistent_account" off brings NEW RUN back
func _account_test() -> void:
	Features.clear_overrides()
	main._on_start(true)
	await wait(0.4)
	Tutorial.skip()
	# a v1 save: one run picked as peaceful / hard / fuel_scarce, generation 3 with perks and logbook entries
	var v1: Dictionary = Account.envelope(Game.s).main.duplicate(true)
	v1.meta = {"gen": 3, "legacy": 5, "perks": {"efficient": 2}, "blueprints": ["bp_bus"], "best_km": 40.0}
	v1.lore = ["signal"]
	v1.memorial = [{"name": "ทดสอบ", "lvl": 3, "cause": "test", "km": 1.0}]
	v1.tutorial = {"step": 0, "done": true}
	v1.mode = {"id": "peaceful", "diff": "hard", "mut": ["fuel_scarce"], "started_at": 1234.0}
	Game.started = false
	Save.write(v1)
	var toasts: Array = []
	var grab := func(t: String, _k: String): toasts.append(t)
	Game.toast.connect(grab)
	var ok := Game.load_game()
	Game.toast.disconnect(grab)
	_check("account: v1 save loads", ok and Game.started)
	_check("account: v1 run keeps generation, perks, blueprints, logbook", Meta.generation() == 3 and Meta.perk("efficient") == 2 and Meta.has_blueprint("bp_bus") and Lore.is_unlocked("signal"))
	_check("account: account data shared with the vehicle (same objects)", is_same(Game.s.meta, Account.a.meta) and is_same(Game.s.lore, Account.a.lore))
	_check("account: peaceful + mutators become standard, difficulty kept", Modes.id() == "standard" and Modes.diff() == "hard" and Modes.mutators().is_empty()
		and Features.on("raids") and Account.diff() == "hard" and str(Account.a.legacy_mode.id) == "peaceful")
	_check("account: one-time notice about the change", toasts.any(func(t): return str(t).contains("ไอดีถาวร")) and not Account.take_mode_notice())
	Game.save_game()
	var env := Save.read()
	_check("account: saved as envelope v2, account keys stored once", int(env.get("v", 0)) == 2 and int(env.account.meta.gen) == 3
		and not (env.main as Dictionary).has("meta") and not (env.main as Dictionary).has("lore") and (env.main as Dictionary).has("rooms"))
	# the next generation keeps the account
	Lore.unlock("helios")
	Meta.next_generation([int(Game.s.dwellers[0].id)])
	await wait(0.3)
	_check("account: next generation keeps logbook, memorial, tutorial", Meta.generation() == 4 and Lore.is_unlocked("signal") and Lore.is_unlocked("helios")
		and (Game.s.memorial as Array).size() == 1 and bool(Game.s.tutorial.done) and is_same(Game.s.lore, Account.a.lore))
	_check("account: next generation is standard at the account difficulty", Modes.id() == "standard" and Modes.diff() == "hard")
	# difficulty is a setting and survives a reload
	Account.set_diff("easy")
	Game.save_game()
	Game.started = false
	Game.load_game()
	_check("account: difficulty setting applies and is saved", Modes.diff() == "easy" and Account.diff() == "easy" and Meta.generation() == 4 and Lore.is_unlocked("helios"))
	main.hud.open_settings("game")
	await wait(0.4)
	await shot("account_settings_difficulty")
	main.hud.settings_panel.close()
	Account.set_diff("normal")
	Game.save_game()
	# title: no rules picker, no NEW RUN while there is a save
	var ts = main.hud.title_screen
	ts.refresh_buttons()
	_check("account: title has CONTINUE and no NEW RUN with a save", ts._continue.visible and not ts._new_btn.visible)
	Dev.feature_set("persistent_account", false)
	ts.refresh_buttons()
	_check("account: switch off shows NEW RUN", ts._new_btn.visible and ts._new_btn.text.contains("NEW RUN"))
	main._on_start(true)
	await wait(0.3)
	Tutorial.skip()
	_check("account: switch off NEW RUN starts over from nothing", Meta.generation() == 1 and not Lore.is_unlocked("helios"))
	Dev.feature_set("persistent_account", null)
	Save.wipe()
	ts.refresh_buttons()
	_check("account: a browser without a save gets START", ts._new_btn.visible and ts._new_btn.text.contains("START") and not ts._continue.visible)
	Game.save_game()


## a web page reload goes back into the saved game on its own, but waits for the cloud to answer and never
## skips a login or a save conflict (switch "resume_on_reload"; the reload itself is detected in JS)
func _resume_test() -> void:
	var ts = main.hud.title_screen
	var keep := {"url": Cloud.url, "state": Cloud.state, "need_login": Cloud.need_login, "chose": str(Cloud.meta.get("chose", ""))}
	_check("resume: off outside a web reload", not ts.auto_continue)
	Game.new_game()
	Game.s.stats["resume_mark"] = 1
	Game.save_game()
	Game.started = false
	ts.modulate.a = 1.0
	ts.visible = true
	ts.auto_continue = true
	Cloud.url = "https://test.invalid"
	Cloud.meta.chose = "guest"
	Cloud.state = Cloud.State.CONNECTING
	ts.try_auto_continue()
	_check("resume: waits while the cloud is connecting", ts.auto_continue and ts.visible)
	Cloud.state = Cloud.State.CONFLICT
	ts.try_auto_continue()
	_check("resume: never skips a save conflict", ts.auto_continue)
	Cloud.state = Cloud.State.OK
	Cloud.need_login = true
	ts.try_auto_continue()
	_check("resume: waits for the player to log in again", ts.auto_continue)
	Cloud.need_login = false
	ts.try_auto_continue()
	_check("resume: enters the game once nothing is pending", not ts.auto_continue)
	Cloud.url = keep.url
	Cloud.state = keep.state
	Cloud.need_login = keep.need_login
	Cloud.meta.chose = keep.chose
	await wait(0.6)
	_check("resume: the saved game is running", Game.started and not ts.visible and int(Game.s.stats.get("resume_mark", 0)) == 1)


## Supabase cloud save against tools/cloud_fake.gd (same rev rules as the SQL migration)
func _cloud_test() -> void:
	var fake = load("res://tools/cloud_fake.gd").new()
	_check("cloud: off without cloud_config.json in tests", not Cloud.enabled())
	Cloud.session = {}
	Cloud.meta = {"rev": 0, "dirty": false, "wiped": false, "device_id": ""}
	# stored too: a session left in user:// by an aborted run must not leak into this one
	Cloud._save_session()
	Cloud._save_meta()
	Save.write(_fake_run(3))      # a player who already has a local save when the cloud ships
	await Cloud.start_for_test(fake)
	var uid := Cloud.user_id()
	_check("cloud: anonymous sign-in", uid != "" and fake.calls.has("/auth/v1/signup"))
	_check("cloud: existing local save migrated as rev 1", fake.rows.has(uid) and int(fake.rows[uid].rev) == 1 and int(fake.rows[uid].data.meta.gen) == 3)
	_check("cloud: synced state", Cloud.state == Cloud.State.OK and not Cloud.meta.dirty and int(Cloud.meta.rev) == 1)
	_check("cloud: server clock drives now()", absf(Cloud.now() - fake.clock) < 5.0)
	_check("cloud: settings uploaded with the save", fake.rows[uid].settings.has("master"))
	# another device moved on: this one (not playing, nothing new here) takes it
	fake.write_from_other_device(uid, _fake_run(7), {"fps": 30})
	await Cloud.sync()
	_check("cloud: newer cloud save pulled", _local_gen() == 7 and int(Cloud.meta.rev) == 2 and not Cloud.meta.dirty)
	_check("cloud: settings from the cloud applied", int(Settings.get_value("fps")) == 30 and Engine.max_fps == 30)
	_check("cloud: CONTINUE shows after a pull", main.hud.title_screen._continue.visible)
	Settings.reset_defaults()
	# both changed: the player must choose
	Save.write(_fake_run(8))
	fake.write_from_other_device(uid, _fake_run(9))
	await Cloud.sync()
	_check("cloud: conflict detected", Cloud.state == Cloud.State.CONFLICT and int(Cloud.remote.rev) == 3)
	_check("cloud: local save kept during conflict", _local_gen() == 8)
	await wait(0.4)
	_check("cloud: conflict opens the save tab", main.hud.settings_panel.is_open and main.hud.settings_panel.tab == "data")
	await shot("cloud_conflict")
	await Cloud.use_local()
	_check("cloud: keep this device overwrites cloud", Cloud.state == Cloud.State.OK and int(fake.rows[uid].data.meta.gen) == 8 and int(Cloud.meta.rev) == 4)
	Save.write(_fake_run(11))
	fake.write_from_other_device(uid, _fake_run(10))
	await Cloud.sync()
	Cloud.use_cloud()
	_check("cloud: take cloud save", _local_gen() == 10 and Cloud.state == Cloud.State.OK and int(Cloud.meta.rev) == 5 and not Cloud.meta.dirty)
	await wait(0.3)
	await shot("cloud_synced")
	main.hud.settings_panel.close()
	# offline: the local save keeps working and goes up later
	fake.online = false
	Save.write(_fake_run(12))
	await Cloud.sync()
	_check("cloud: offline falls back to local", Cloud.state == Cloud.State.OFFLINE and _local_gen() == 12 and Cloud.meta.dirty)
	fake.online = true
	await Cloud.sync()
	_check("cloud: catches up when back online", Cloud.state == Cloud.State.OK and int(fake.rows[uid].data.meta.gen) == 12)
	# schema guard (0002): a tab still on an older build can't overwrite the account save
	_check("cloud: rows remember the save schema", int(fake.rows[uid].get("schema", 0)) == Cloud.SCHEMA)
	var old_write: Dictionary = await fake.handle(HTTPClient.METHOD_POST, "/rest/v1/rpc/rpc_save",
		PackedStringArray(["Authorization: Bearer " + str(Cloud.session.access_token)]),
		JSON.stringify({"p_base_rev": int(fake.rows[uid].rev), "p_data": {"rooms": []}, "p_settings": {}, "p_schema": 1, "p_device_id": "old", "p_force": true}))
	_check("cloud: an older build cannot overwrite a newer save", not bool(old_write.body.ok) and bool(old_write.body.get("old_client", false))
		and str(fake.rows[uid].device_id) != "old")
	# expired access token -> refresh token -> retried call
	fake.expire_tokens()
	Save.write(_fake_run(13))
	await Cloud.upload()
	_check("cloud: token refreshed", fake.calls.has("/auth/v1/token?grant_type=refresh_token") and int(fake.rows[uid].data.meta.gen) == 13 and Cloud.user_id() == uid)
	# an empty local save never blanks the cloud unless progress was reset on purpose
	Save.wipe()
	Cloud.meta.wiped = false
	await Cloud.upload()
	_check("cloud: lost local storage does not blank the cloud", int(fake.rows[uid].data.meta.gen) == 13)
	Cloud.meta.rev = 0
	await Cloud.sync()
	_check("cloud: cleared browser restores from cloud", _local_gen() == 13)
	Save.wipe()
	await Cloud.upload()
	_check("cloud: progress reset reaches the cloud", (fake.rows[uid].data as Dictionary).is_empty() and not Cloud.meta.wiped)
	# saved_at uses the server clock
	Game.setup_default_state()
	Game.started = true
	Game.save_game()
	_check("cloud: saved_at stamped with server time", absf(float(Account.vehicle_of(Save.read()).saved_at) - fake.clock) < 5.0)
	Game.started = false
	Save.wipe()
	Cloud.transport = null
	Cloud.state = Cloud.State.OFF
	Cloud.url = ""


## Regression: on the items/forge tab the panel rebuilt itself on every resources_changed (each
## frame), freeing the tab buttons before a tap's release, so the other tabs could not be tapped.
func _loot_tabs_test() -> void:
	var inv: LootPanel = main.hud.panels.inventory
	inv.move_to_front()  # road-event popups fired by the sim may sit on top during the run
	for from in ["items", "forge"]:
		inv.tab = from
		inv.refresh()
		await wait(0.2)
		var btns: Array = inv._tabs.get_children().filter(func(c): return c is Button)
		await wait(0.5)  # ~30 simulation frames of resources_changed
		var alive := btns.size() == 3
		for b in btns:
			alive = alive and is_instance_valid(b) and b.get_parent() == inv._tabs
		_check("loot tabs: %s tab keeps its tab buttons across resource ticks" % from, alive)
		if not alive:
			continue
		var target := "gear" if from == "items" else "items"
		# a real tap: touch-down now, release a few frames later (BaseButton fires on release)
		var btn: Button = btns[0] if target == "gear" else btns[1]
		var pos := btn.get_global_rect().get_center()
		var ev := InputEventMouseButton.new()
		ev.button_index = MOUSE_BUTTON_LEFT
		ev.position = pos
		ev.global_position = pos
		ev.pressed = true
		var mv := InputEventMouseMotion.new()
		mv.position = pos
		mv.global_position = pos
		get_viewport().push_input(mv, true)
		await wait(0.05)
		var hov := get_viewport().gui_get_hovered_control()
		_check("loot tabs: %s tab button is the control under the finger (got %s; button %s, window %s, open %s)" % [from, str(hov.get_path()) if hov else "none",
			btn.get_global_rect(), Rect2(inv.box.global_position, inv.box.size), inv.is_open],
			hov != null and (hov == btn or btn.is_ancestor_of(hov)))
		get_viewport().push_input(ev, true)
		await wait(0.15)
		var up: InputEventMouseButton = ev.duplicate()
		up.pressed = false
		get_viewport().push_input(up, true)
		await wait(0.2)
		_check("loot tabs: tap %s -> %s switches tab" % [from, target], inv.tab == target)
	# the item counts still follow the resources without a rebuild
	inv.tab = "items"
	inv.refresh()
	await wait(0.2)
	var lbl: Label = inv._amounts.get("scrap")
	Game.s.res.scrap = 123.0
	Game.resources_changed.emit()
	_check("loot tabs: items amounts update in place", is_instance_valid(lbl) and lbl == inv._amounts.get("scrap") and lbl.text.begins_with("123"))
	inv.tab = "gear"
	inv.refresh()


## v4.5 threat pacing: what draws enemies in, the quiet -> warning -> raid -> salvage cycle,
## rewards per hour vs the classic back-to-back waves, offline pay, classic toggle
func _threat_test() -> void:
	_no_events()
	_ensure_squad()     # earlier groups may have sent the squad away; the pacing check needs a crew fighting
	var pinned := _pin_squad()
	Settings.set_value("pacing", "threat")
	Combat.reset_wave(1)
	Threat.reset()
	Game.s.combat.threat = 0.0
	Game.s.weather = "clear"
	Game.s.tod = 0.5
	var day := Threat.rate_pm()
	_check("threat: builds up while travelling", day > 0.0)
	Game.s.tod = 0.0
	var night := Threat.rate_pm()
	_check("threat: night draws more enemies than day", night > day)
	Game.s.weather = "storm"
	_check("threat: a storm masks noise and light", Threat.rate_pm() < night)
	Game.s.weather = "clear"
	Game.s.tod = 0.5
	_check("threat: no raid roll below the floor", Threat.raid_chance() == 0.0)
	Game.s.combat.threat = 100.0
	_check("threat: full meter always raids", Threat.raid_chance() >= 1.0)
	Game.s.combat.threat = 0.0
	for i in 300:
		Combat.tick(0.1)
	_check("threat: quiet road has no enemies", not Combat.wave_active and Combat.enemies.is_empty() and Threat.phase == "quiet")
	main.hud._refresh_combat()
	_check("threat: HUD shows the quiet phase + meter", main.hud._wave_lbl.text == "QUIET" and main.hud._threat_bar.visible)
	await shot("threat_quiet")
	Threat.force_warning()
	_check("threat: warning phase before the raid", Threat.phase == "warning")
	main.hud._refresh_combat()
	await shot("threat_warning")
	var seen_salvage := false
	for i in 1800:
		Combat.tick(0.1)
		if Threat.phase == "salvage":
			seen_salvage = true
			break
	_check("threat: raid ends in salvage", seen_salvage)
	_check("threat: threat drops after the raid", Threat.threat() < 60.0)
	# ---- rewards per hour: classic vs threat, same squad / wave, farm mode, view detached
	var detached := []
	for sig in Combat.get_signal_list():
		for c in Combat.get_signal_connection_list(sig.name):
			if c.callable.get_object() is Node and (c.callable.get_object() as Node).is_inside_tree():
				detached.append([sig.name, c.callable, c.flags])
				Combat.disconnect(sig.name, c.callable)
	var push_was: bool = Game.s.combat.push
	Game.s.combat.push = false
	var res := {}
	for mode in ["classic", "threat"]:
		Settings.set_value("pacing", mode)
		Combat.reset_wave(8)
		Threat.reset()
		Game.s.combat.threat = 20.0
		Game.s.combat.fight_share = 0.3
		Combat.rebuild_heroes()
		var scrap0 := float(Game.s.res.scrap)
		Game.s.res.scrap = 0.0
		var k0 := int(Game.s.combat.kills)
		for k in Threat.stats:
			Threat.stats[k] = 0.0
		var fight := 0
		var raids := 0
		var was := false
		var steps := 36000   # 60 sim minutes
		for i in steps:
			Combat.tick(0.1)
			Game.s.res.scrap = minf(float(Game.s.res.scrap), 1.0e9)
			if Combat.wave_active:
				fight += 1
			if Threat.phase == "raid" and not was:
				raids += 1
			was = Threat.phase == "raid"
		res[mode] = {"scrap": float(Game.s.res.scrap), "kills": int(Game.s.combat.kills) - k0, "fight": float(fight) / steps, "raids": raids,
			"share": snappedf(Threat.fight_share(), 0.01), "mult": snappedf(Threat.reward_mult(), 0.01), "parts": Threat.stats.duplicate()}
		Game.s.res.scrap = scrap0
		print("[autotest] pacing %s: %s" % [mode, res[mode]])
	Game.s.combat.push = push_was
	for d in detached:
		Combat.connect(d[0], d[1], d[2])
	# combat scrap only: gear auto-salvage depends on how full the stash already was
	var earned := func(r: Dictionary) -> float:
		return float(r.parts.kill_scrap) + float(r.parts.salvage) + float(r.parts.scavenge)
	var ratio: float = earned.call(res.threat) / maxf(1.0, earned.call(res.classic))
	print("[autotest] threat/classic combat scrap per hour = %.2f" % ratio)
	_check("threat: fighting is a minority of the time (<60%)", float(res.threat.fight) < 0.6)
	# MV-727: the room squad shoots from range as soon as a mob spawns, so classic waves end sooner than with the old
	# deck heroes (0.83-0.85 before, ~0.81 now with the pinned starter squad): still almost all the time
	var classic_min := 0.75 if RearGunner.room_mode() else 0.8
	_check("threat: classic fights almost all the time (>%d%%)" % int(classic_min * 100), float(res.classic.fight) > classic_min)
	_check("threat: several raids per hour", int(res.threat.raids) >= 10)
	_check("threat: scrap per hour within 80-120% of classic", ratio >= 0.8 and ratio <= 1.2)
	# ---- offline pay follows the measured raids
	Settings.set_value("pacing", "threat")
	Game.s.combat.raid_kpm = 20.0
	Game.s.combat.fight_share = 0.25
	_check("threat: raid bonus = target / fight share", absf(Threat.reward_mult() - Threat.TARGET_PAY / 0.25) < 0.01)
	_check("threat: offline kpm = raid kpm x share x bonus", absf(Threat.offline_kpm(25.0) - 20.0 * Threat.TARGET_PAY) < 0.01)
	Game.s.combat.fight_share = 0.02
	_check("threat: raid bonus is capped", Threat.reward_mult() <= Threat.MULT_MAX)
	Game.s.combat.fight_share = 0.3
	Settings.set_value("pacing", "classic")
	_check("threat: classic offline unchanged", Threat.offline_kpm(25.0) == 25.0 and Threat.reward_mult() == 1.0)
	# ---- classic toggle: waves come back to back again
	Combat.reset_wave(1)
	for i in 40:
		Combat.tick(0.1)
	_check("threat: classic mode starts waves on its own", Combat.wave_active)
	main.hud._refresh_combat()
	_check("threat: meter hidden in classic", not main.hud._threat_bar.visible)
	Settings.set_value("pacing", "threat")
	Combat.reset_wave(1)
	Threat.reset()
	Dev.threat_set(90.0)
	_check("god: set threat", absf(Threat.threat() - 90.0) < 0.01)
	Dev.force_raid()
	_check("god: force a raid (warning first)", Threat.phase == "warning")
	Combat.reset_wave(1)
	Threat.reset()
	Game.s.combat.threat = 0.0
	_check("threat: save keeps the meter", Game.s.combat.has("threat") and Game.s.combat.has("raid_kpm") and Game.s.combat.has("fight_share"))
	_unpin_squad(pinned)
	print("[autotest] threat checks done: %d failed total" % _fails)


func _rate(slot: int, k: String) -> float:
	return float(Game.room_rate_pm(slot).get(k, 0.0))


## v4.4 large rooms: knock 2-3 same-type neighbours through into one room
func _large_room_test() -> void:
	get_window().size = Vector2i(1280, 640)
	Game.setup_default_state()
	Game.s.tier = "rig"
	Game.s.vault_level = Data.MAX_VAULT_LEVEL
	Game.fit_body()       # MV-563: grow the fresh 2-floor van body to this rig at Vault Lv6
	while Game.s.rooms.size() < Game.slot_count():
		Game.s.rooms.append({"type": "empty", "level": 1, "job": {}, "build": {}})
	for i in range(0, Game.s.rooms.size()):   # MV-716: the default layout now has the purifier in slot 0
		Game.s.rooms[i] = {"type": "empty", "level": 1, "job": {}, "build": {}}
	for i in [3, 4, 5]:
		Game.s.rooms[i] = {"type": "kitchen", "level": 1, "job": {}, "build": {}}
	Game.s.rooms[8] = {"type": "kitchen", "level": 1, "job": {}, "build": {}}
	Game.s.outage = {}
	Game.s.res.scrap = 8000.0
	Game.s.items["components"] = 300
	for d in Game.s.dwellers:
		d.room = -1
	var crew := []
	for i in 6:
		var d := Game._add_dweller({"name": "ทดสอบ%d" % i, "variant": "dw_chef_gray", "str": 5, "int": 5, "agi": 5})
		d.traits = []
		d.skills = {}
		d.happy = 70.0
		crew.append(d)
	Game.assign(crew[0], 3)
	Game.assign(crew[1], 3)
	Game.assign(crew[2], 4)
	Game.assign(crew[3], 4)
	Game.rooms_changed.emit()
	_check("large: same-type neighbour is a merge candidate", Game.merge_candidates(3) == [4])
	_check("large: rooms must touch", Game.merge_block(3, 5) != "")
	Game.s.rooms[5].type = "water"
	_check("large: different types can't merge", Game.merge_block(4, 5).contains("ชนิด") and Game.merge_block(5, 8) != "")
	Game.s.rooms[5].type = "kitchen"
	Game.s.rooms[4].level = 2
	_check("large: levels must match", Game.merge_block(3, 4).contains("เลเวล"))
	Game.s.rooms[4].level = 1
	_check("large: engine room never merges", Game.merge_block(0, 1) != "")
	var single := _rate(3, "food") + _rate(4, "food")
	var scrap0 := float(Game.s.res.scrap)
	var comp0 := int(Game.s.items.components)
	var cost := Game.merge_cost(3, 4)
	_check("large: merge costs scrap + components", int(cost.scrap) > 0 and int(cost.components) == Data.MERGE_COMPONENTS)
	_check("large: merge starts", Game.merge_rooms(4, 3))
	_check("large: paid", is_equal_approx(float(Game.s.res.scrap), scrap0 - float(cost.scrap)) and int(Game.s.items.components) == comp0 - int(cost.components))
	_check("large: right cell becomes an annex of the left", Game.is_annex(4) and Game.room_anchor(4) == 3 and Game.room_span(3) == 2)
	_check("large: crew moved to the anchor, 4 seats", Game.room_workers(3).size() == 4 and Game.room_capacity(3) == 4)
	print("[autotest] rates single %.3f merging %.3f" % [single, _rate(3, "food")])
	_check("large: still works during the knock-through (no bonus yet)", Game.is_merging(3) and absf(_rate(3, "food") - single) < 0.01 * single and not Game.is_site(3))
	var t0 := float(Game.build_info(3).left)
	Game._simulate(1.0, false)
	_check("large: knock-through progresses", float(Game.build_info(3).left) < t0)
	Game._finish_build(3, false)
	_check("large: 2-wide room +10%", absf(_rate(3, "food") - single * 1.10) < 0.01 * single and is_equal_approx(Game.room_scale(3), 2.2))
	_check("large: power use 90% per cell", is_equal_approx(Game.room_power_pm(3), float(Data.ROOMS.kitchen.power) * 2.0 * 0.9))
	Game.assign(crew[3], -1)
	Game.assign(crew[3], 4)
	_check("large: assigning to an annex cell goes to the anchor", int(crew[3].room) == 3)
	_check("large: seats are capped at 2 per cell", not Game.assign(crew[4], 4))
	main.vehicle.refresh_rooms()
	var rv3: RoomView = main.vehicle.room_views[3]
	_check("large: room view spans both cells", is_equal_approx(rv3.w, 138.0) and not main.vehicle.room_views[4].visible and rv3.seams.size() == 1)
	_check("large: wide art exists for this layout", Atlas.has(rv3.wide_key("kitchen")))
	_check("large: ladder shaft doesn't cut through a merged room (MV-146)", _shaft_free("kitchen"))
	# third cell
	_check("large: 2+1 merges into 3", Game.merge_candidates(5) == [3])
	Game.merge_rooms(5, 3)
	Game._finish_build(3, false)
	Game.assign(crew[4], 5)
	Game.assign(crew[5], 5)
	_check("large: 3-wide room, 6 seats, x3.75", Game.room_cells(5) == [3, 4, 5] and Game.room_capacity(3) == 6 and is_equal_approx(Game.room_scale(3), 3.75))
	_check("large: max 3 cells", Game.merge_block(3, 8) != "" and Game.merge_candidates(3).is_empty())
	_check("large: upgrade costs span x 80%", Game.upgrade_cost(4) == int(round(float(Data.ROOM_UPGRADE_COST[2]) * 3.0 * 0.8 * Crew.build_cost_mult())))
	_check("large: upgrade takes longer", Game.upgrade_time(2, 3) > Game.upgrade_time(2))
	Game.upgrade_room(5)
	Game._finish_build(3, false)
	_check("large: upgrade levels every cell", int(Game.s.rooms[3].level) == 2 and int(Game.s.rooms[5].level) == 2)
	# synergy: a 2-wide hydroponics above counts once
	Game.s.rooms[6] = {"type": "hydroponics", "level": 1, "job": {}, "build": {}}
	Game.s.rooms[7] = {"type": "annex", "level": 1, "job": {}, "build": {}}
	var hyd := Synergy.effects(3).filter(func(e): return str(e.type) == "hydroponics")
	_check("large: neighbouring large room counts once", hyd.size() == 1 and Synergy.neighbours(3).has(6) and not Synergy.neighbours(3).has(7))
	Game.s.rooms[6] = {"type": "empty", "level": 1, "job": {}, "build": {}}
	Game.s.rooms[7] = {"type": "empty", "level": 1, "job": {}, "build": {}}
	# quarters pop cap scales
	var pop0 := Game.pop_cap()
	Game.s.rooms[9] = {"type": "quarters", "level": 1, "job": {}, "build": {}}
	Game.s.rooms[10] = {"type": "annex", "level": 1, "job": {}, "build": {}}
	_check("large: 2-wide quarters house 2.2x", Game.pop_cap() - pop0 == 9)
	Game.s.rooms[9] = {"type": "empty", "level": 1, "job": {}, "build": {}}
	Game.s.rooms[10] = {"type": "empty", "level": 1, "job": {}, "build": {}}
	# save round-trip (ids/rooms come back as floats) + broken annex cleanup
	Game.s.rooms[6] = {"type": "annex", "level": 1, "job": {}, "build": {}}
	Game.s = JSON.parse_string(JSON.stringify(Game.s))
	Game._migrate()
	_check("large: survives a JSON round-trip", Game.room_span(3) == 3 and Game.room_workers(3).size() == 6 and is_equal_approx(Game.room_scale(4), 3.75))
	_check("large: orphan annex is cleared on load", str(Game.s.rooms[6].type) == "empty")
	Game.rooms_changed.emit()
	Game.dwellers_changed.emit()
	await wait(1.0)
	main.vehicle.peek(9999.0)
	await wait(0.8)
	await shot("large_room_vehicle")
	main.open_closeup(4)
	await wait(1.6)
	_check("large: close-up opens the whole room", main.hud.room_closeup.slot == 3)
	await shot("large_room_closeup")
	main.hud.room_closeup.close()
	await wait(0.6)
	get_window().size = Vector2i(780, 1688)
	await wait(1.2)
	main.open_closeup(3)
	await wait(1.6)
	await shot("large_room_portrait")
	main.hud.room_closeup.close()
	await wait(0.6)
	get_window().size = Vector2i(1280, 640)
	await wait(0.6)
	# split back + demolish
	_check("large: split gives 3 rooms back", Game.split_room(4) and Game.room_span(3) == 1 and str(Game.s.rooms[5].type) == "kitchen" and int(Game.s.rooms[5].level) == 2)
	_check("large: split shares the crew out", Game.room_workers(3).size() <= 2 and Game.room_workers(4).size() <= 2 and Game.room_workers(5).size() <= 2)
	Game.merge_rooms(3, 4)
	Game._finish_build(3, false)
	var sc := float(Game.s.res.scrap)
	Game.demolish_room(4)
	_check("large: demolish clears every cell", str(Game.s.rooms[3].type) == "empty" and str(Game.s.rooms[4].type) == "empty" and float(Game.s.res.scrap) > sc)
	Game.rooms_changed.emit()
	await wait(0.4)
	print("[autotest] large rooms done: %d failed total" % _fails)


## the old ladder art ran solid black outlines down both edges of the 10 px shaft gap; the boarded-over gap
## (steel post on the room wall) leaves those edge columns mostly wall colour
func _shaft_free(t: String) -> bool:
	var img := Atlas.sheet.get_image()
	for key in ["room_%s_x10" % t, "room_%s_x10_2" % t]:
		var r: Array = Atlas.regions[key]
		var dark := 0
		for col in [64, 73]:
			for y in range(8, 44):
				var p := img.get_pixel(int(r[0]) + col, int(r[1]) + y)
				if maxf(p.r, maxf(p.g, p.b)) < 40.0 / 255.0:
					dark += 1
		if dark >= 36:
			return false
	return true


## a wave that stays open for the whole check: one spawn queued far in the future, so neither the squad,
## the turret nor threat pacing can clear it (keeps the tag-in checks deterministic)
func _deck_hold_wave() -> void:
	Combat.debug_spawn([{"t": 999.0, "mob": "rad_rat", "lvl": 1}], false)


## roof rest deck (ดาดฟ้า): reserve seat, rest on the cot, tag-in for a fallen defender, cover bonuses
## link previews (Open Graph / Twitter card) live in the Web preset's html/head_include and need an
## absolute og:image URL; the 1200x630 PNG itself is web/og-image.png (tools/og_image.py).
func _share_preview_test() -> void:
	var cfg := ConfigFile.new()
	_check("share: export_presets.cfg loads", cfg.load("res://export_presets.cfg") == OK)
	var head: String = cfg.get_value("preset.0.options", "html/head_include", "")
	for tag in ["og:title", "og:description", "og:url", "og:image:width", "twitter:card", "theme-color", "name=\"description\""]:
		_check("share: head_include has " + tag, head.contains(tag))
	var m := RegEx.create_from_string("property=\"og:image\" content=\"([^\"]+)\"").search(head)
	var url: String = m.get_string(1) if m else ""
	_check("share: og:image is an absolute https URL", url.begins_with("https://") and url.ends_with("/og-image.png"))
	_check("share: twitter:image matches og:image", url != "" and head.contains("name=\"twitter:image\" content=\"%s\"" % url))
	var img := Image.load_from_file(ProjectSettings.globalize_path("res://web/og-image.png"))
	_check("share: og-image.png is 1200x630", img != null and img.get_size() == Vector2i(1200, 630))
	_check("share: og:title uses the game name", head.contains("property=\"og:title\" content=\"" + BuildInfo.GAME_NAME))
	_check("logo: pixel logo is 192x60", UIKit.LOGO.get_size() == Vector2(192, 60))
	_check("share: project name is the game name", ProjectSettings.get_setting("application/config/name") == BuildInfo.GAME_NAME)
	_check("share: favicon exported", cfg.get_value("preset.0.options", "html/export_icon", false))
	# boot card: the Web export uses the Apocarlypse shell (same page as the artifact), not Godot's loader
	var shell_path: String = cfg.get_value("preset.0.options", "html/custom_html_shell", "")
	_check("boot: Web preset uses tools/web_shell.html", shell_path == "res://tools/web_shell.html")
	var shell := FileAccess.get_file_as_string(shell_path) if shell_path != "" else ""
	for key in ["$GODOT_URL", "$GODOT_CONFIG", "$GODOT_HEAD_INCLUDE", "$GODOT_THREADS_ENABLED", "<!--BOOT_SHIM-->", "src=\"logo.png\""]:
		_check("boot: shell has " + key, shell.contains(key))
	_check("boot: no patch notes on the loading page during the test phase", not shell.contains("ชื่อใหม่") and not shell.contains("class=\"tips\""))
	_check("boot: random tips + driving scene", shell.contains("const TIPS = [") and shell.contains("id=\"scene\""))
	# MV-571: the shell sizes the canvas to its safe-area box (Godot's adaptive policy ignored the insets and could lag a
	# rotation on iOS, so touches landed away from the picture)
	_check("boot: the shell fits the canvas itself (resize policy None + fitCanvas every frame)",
		int(cfg.get_value("preset.0.options", "html/canvas_resize_policy", 2)) == 0 and shell.contains("function fitCanvas()") and shell.contains("requestAnimationFrame(fitLoop)"))
	for sprite in ["sky", "sun", "far", "mid", "near", "road", "bus", "walker"]:
		_check("boot: web/boot/%s.png exported" % sprite, FileAccess.file_exists("res://web/boot/%s.png" % sprite))
	_check("boot: shell version matches BuildInfo", shell.contains(">v%s · GODOT 4.7.2<" % BuildInfo.GAME_VERSION))
	var web_logo := Image.load_from_file(ProjectSettings.globalize_path("res://web/logo.png"))
	_check("boot: web/logo.png is the 192x60 pixel logo", web_logo != null and web_logo.get_size() == Vector2i(192, 60))


## MV-727: the roof deck reserve only exists with the roof squad (switch room_squad off for this group)
func _roof_deck_test() -> void:
	Dev.feature_set("room_squad", false)
	await _roof_deck_test_body()
	Dev.feature_set("room_squad", null)


func _roof_deck_test_body() -> void:
	_no_events()
	Game.s.mods.erase("roof_deck")
	Mods.mods_changed.emit()
	var free := []
	for d in Game.s.dwellers:
		if Game.squad_role(d) < 0 and not Game.is_away(d):
			free.append(d)
	# a gunner on duty (earlier checks may have sent the squad away)
	if int(Game.s.squad[0]) < 0 and free.size() > 1:
		Game.set_squad(0, int(free.pop_back().id))
	var cand: Dictionary = free[0] if not free.is_empty() else {}
	_check("deck: a free dweller to rest up there", not cand.is_empty())
	if cand.is_empty():
		return
	var rid := int(cand.id)
	Game.set_deck(rid)
	_check("deck: no reserve seat before the deck is built", Game.deck_dweller().is_empty() and Vehicle.deck_lift() == 0.0)
	Game.s.res.scrap = 5000.0
	Game.s.items.components = 500
	_check("deck: install Lv1", Mods.install("roof_deck") and Mods.level("roof_deck") == 1)
	_check("deck: roof crew stands on the planks", Vehicle.deck_lift() > 0.0 and CombatView.hero_view(0).y < CombatView.HERO_VIEW[0].y + CombatView.roof_shift)
	var room_before := int(cand.room)
	Game.set_deck(rid)
	_check("deck: reserve set, off their room", Game.is_deck(cand) and int(cand.room) == -1 and (room_before >= -1))
	_check("deck: reserve is not idle", not Game.idle_dwellers().has(cand))
	# JSON round-trip turns the id into a float
	Game.s.deck = JSON.parse_string(JSON.stringify([rid]))[0]
	_check("deck: float id after load still matches", Game.is_deck(cand))
	cand.hp = float(cand.max_hp) * 0.4
	# only the deck heal may move hp here: an infection, rads or starving left by earlier checks drain more than it heals
	cand.infection = 0.0
	cand.rads = 0.0
	Game.s.res.food = maxf(float(Game.s.res.food), 100.0)
	Game.s.res.water = maxf(float(Game.s.res.water), 100.0)
	var hp0 := float(cand.hp)
	for i in 10:
		Game._simulate(1.0, true)
	_check("deck: reserve heals while resting", float(cand.hp) > hp0)
	# --- tag-in during a wave
	Combat._end_subs()
	Combat.reset_wave(3)
	Combat.rebuild_heroes()
	_deck_hold_wave()
	var orig := int(Combat.heroes[0].did) if not Combat.heroes[0].is_empty() else -1
	_check("deck: gunner on duty", orig >= 0)
	if orig < 0:
		return
	Combat.heroes[0].alive = false
	Combat.heroes[0].hp = 0.0
	for i in int(Combat.DECK_TAG_DELAY[1] / Combat.STEP) + 5:
		Combat.tick(Combat.STEP)
		if not Combat.sub.is_empty():
			break
	_check("deck: reserve jumps in for the fallen gunner", Combat.sub.has(0) and int(Combat.heroes[0].did) == rid and Combat.heroes[0].alive)
	_check("deck: fallen gunner rests on the cot", int(Combat.sub_out.get(0, -1)) == orig)
	await wait(0.6)
	await shot("deck_tag_in")
	Combat._on_wave_cleared()
	_check("deck: wave over restores the line-up", Combat.sub.is_empty() and int(Combat.heroes[0].did) == orig and Combat.heroes[0].alive)
	# --- a pending reserve keeps the fight going even when everyone is down
	_deck_hold_wave()
	for i in 3:
		Combat.tick(Combat.STEP)
	for h in Combat.heroes:
		if not h.is_empty():
			h.alive = false
			h.hp = 0.0
	Combat.tick(Combat.STEP)
	_check("deck: no wipe while the reserve can still come down", Combat.wave_active)
	for i in int(Combat.DECK_TAG_DELAY[1] / Combat.STEP) + 5:
		Combat.tick(Combat.STEP)
		if not Combat.sub.is_empty():
			break
	_check("deck: reserve fights on alone", Combat._alive_count() == 1 and not Combat.sub.is_empty())
	Combat._end_subs()
	Combat.reset_wave(3)
	# --- cover bonuses for the roof crew
	var gd := Game.dweller_by_id(orig)
	var def1 := float(Combat.hero_stats(gd, 0).def)
	var rng1 := float(Combat.hero_stats(gd, 0).range)
	_check("deck: install Lv2 + Lv3", Mods.install("roof_deck") and Mods.install("roof_deck") and Mods.level("roof_deck") == 3)
	var st3 := Combat.hero_stats(gd, 0)
	_check("deck: sandbags + lookout buff the gunner", float(st3.def) > def1 * 1.1 and float(st3.range) > rng1 * 1.05)
	# same person as a rear bruiser: no roof cover
	_check("deck: rear bruiser gets no roof cover", float(Combat.hero_stats(gd, 1).regen) < float(st3.regen))
	# --- reserve XP from kills and offline
	var xp0 := float(cand.xp) + float(cand.lvl) * 1000.0
	Combat.offline_rewards(600.0)
	_check("deck: reserve learns while watching (offline)", float(cand.xp) + float(cand.lvl) * 1000.0 > xp0)
	# --- UI
	main.hud.panels.squad.tab = "squad"
	main.hud.open_panel("squad")
	await wait(0.6)
	_check("deck: squad panel shows the reserve card", _find_text(main.hud.panels.squad, "ROOF DECK RESERVE"))
	await shot("deck_squad_panel")
	main.hud.panels.squad.choosing = main.hud.panels.squad.DECK
	main.hud.panels.squad.refresh()
	await wait(0.4)
	await shot("deck_chooser")
	main.hud.panels.squad.close()
	await wait(0.4)
	await shot("deck_world_lv3")
	# --- leaving the deck by itself
	var free_slot := -1
	for i in Game.s.rooms.size():
		if Game.s.rooms[i].type != "empty" and Game.is_slot_unlocked(i) and not Game.is_site(i) and Game.room_workers(i).size() < Data.ROOM_WORKERS:
			free_slot = i
			break
	if free_slot >= 0:
		Game.assign(cand, free_slot)
		_check("deck: going to work takes them off the deck", not Game.is_deck(cand))
		Game.set_deck(rid)
	Game.set_squad(2 if Combat.slots_unlocked() > 2 else 0, rid)
	_check("deck: joining the squad takes them off the deck", Game.deck_dweller().is_empty())
	if Game.squad_role(cand) == 0 and orig >= 0:
		Game.set_squad(0, orig)
	print("[autotest] roof deck checks done: %d failed total" % _fails)


## Features: layers, per-event switches / weights / date windows, remote file rules, ?ff=, and every gate
## Guest -> link Google keeps the same account and save; second device: Google already taken -> switch
## (conflict between this device's guest run and the account's save) -> sign out back to a fresh guest
## wipe the local save the way a new browser starts (no "progress reset" flag for the cloud)
func _applying_wipe() -> void:
	Cloud._applying = true
	Save.wipe()
	Cloud._applying = false


func _cloud_account_test() -> void:
	var fake = load("res://tools/cloud_fake.gd").new()
	var opened: Array = []
	Cloud.navigate_hook = func(to: String): opened.append(to)
	Cloud.session = {}
	Cloud.meta = {"rev": 0, "dirty": false, "wiped": false, "device_id": "", "oauth": {}}
	Cloud.auth_error = ""
	Cloud._save_session()
	Cloud._save_meta()
	Save.write(_fake_run(20))
	await Cloud.start_for_test(fake)
	var guest := Cloud.user_id()
	_check("account: starts as guest", Cloud.is_guest() and guest != "" and Cloud.account_text().begins_with("Guest"))
	# MV-115: short public player id; the vectors match public.player_id() in 0003_player_id.sql
	_check("player id: base32 of the first 48 bits of the user id", Cloud.short_id("0f1e2d3c-4b5a-4987-8a6b-5c4d3e2f1a0b") == "0G3SQ-MSKUU"
		and Cloud.short_id("ffffffff-ffff-4fff-bfff-ffffffffffff") == "7ZZZZ-ZZZZZ" and Cloud.short_id("not-a-uuid") == "" and Cloud.short_id("") == "")
	var pid := Cloud.player_id()
	_check("player id: a guest has one", pid.length() == 11 and pid == Cloud.short_id(guest))
	var traced := func(e): return str(e.msg) == "player" and str(e.get("data", {}).get("pid", "")) == pid
	_check("player id: in the trace and its export", Trace.entries.any(traced) and Trace.export_text().contains(pid))
	_check("player id: the save carries it", str(Account.envelope({}).account.get("pid", "")) == pid)
	main.hud.settings_panel.open_tab("data")
	await wait(0.2)
	var sp_labels: Array = main.hud.settings_panel._list.find_children("*", "Label", true, false)
	var sp_buttons: Array = main.hud.settings_panel._list.find_children("*", "Button", true, false)
	_check("player id: Settings > เซฟ shows it with a copy button", sp_labels.any(func(l): return l.text == pid)
		and sp_buttons.any(func(b): return b.text.contains("คัดลอกไอดี")))
	await shot("player_id_settings")
	main.hud.settings_panel.close()
	_check("player id: GOD copy gives id + user id", Dev.player_id_copy() == "%s · %s" % [pid, guest])
	Features.set_override("features", "player_id", false)
	_check("player id: switch off hides it", Cloud.player_id() == "")
	Features.set_override("features", "player_id", null)
	Features.set_override("features", "google_login", false)
	_check("account: google_login switch hides Google", not Cloud.can_google())
	Features.set_override("features", "google_login", null)
	_check("account: Google available on a top-level page", Cloud.can_google())
	main.hud.title_screen.modulate.a = 1.0
	main.hud.title_screen.visible = true
	var ts = main.hud.title_screen
	ts._refresh_account()
	await wait(0.2)
	_check("account: first visit asks Guest or Gmail (two buttons, menu hidden)", ts._gate.visible and not ts._menu.visible
		and ts._gate.get_children().filter(func(c): return c is Button and c.visible and (c.text.contains("Guest") or c.text.contains("Gmail"))).size() == 2)
	await shot("account_choice")
	await Cloud.play_as_guest()
	await wait(0.2)
	_check("account: Guest -> menu, same guest, link Gmail offered", not ts._gate.visible and ts._menu.visible
		and Cloud.user_id() == guest and ts._account_btn.text.contains("Gmail") and not Cloud.needs_choice())
	await shot("account_title_guest")
	await Cloud.sign_in_google()
	_check("account: guest links Google (manual linking URL)", opened.size() == 1 and str(opened[0]).contains("link=" + guest) and str(Cloud.meta.oauth.get("mode", "")) == "link")
	_check("account: link request is a GET without a body", fake.calls.any(func(c): return str(c).begins_with("/auth/v1/user/identities/authorize")))
	# the page comes back from Google with the session in the fragment
	await Cloud._take_oauth_return(fake.google_return(opened[0], "parames@gmail.com"))
	await Cloud.sync()
	_check("account: linked, same user id", Cloud.user_id() == guest and not Cloud.is_guest() and Cloud.session.email == "parames@gmail.com")
	_check("player id: kept when the guest links Google", Cloud.player_id() == pid)
	_check("account: the guest save is now the Google save", int(fake.rows[guest].data.meta.gen) == 20 and Cloud.state == Cloud.State.OK and Cloud.meta.oauth.is_empty())
	_check("account: title shows the email", ts._account_btn.text.contains("parames@gmail.com") and not ts._gate.visible)
	# coming back later (new page load): the stored session is used, nobody is asked to log in again
	var calls_before: int = fake.calls.size()
	Cloud._load_session()
	Cloud._load_meta()
	Cloud._user_checked = false
	await Cloud.start_for_test(fake)
	_check("account: reopening keeps the Google session", Cloud.user_id() == guest and not Cloud.is_guest()
		and Cloud.state == Cloud.State.OK and not fake.calls.slice(calls_before).has("/auth/v1/signup"))
	# an hour later: the access token expired; two callers refresh at once (rotation must not end the session)
	fake.expire_tokens()
	Cloud.session.expires_at = 0.0
	var r1 = [null]
	var both := func(): r1[0] = await Cloud._ensure_session()
	both.call()
	var r2: bool = await Cloud._ensure_session()
	await wait(0.1)
	_check("account: expired token refreshes once for two callers, still Google", r1[0] == true and r2 and fake.refreshes == 1
		and Cloud.user_id() == guest and not Cloud.is_guest())
	# the server ends the session: ask to log in again, keep the save, no silent new guest
	fake.revoke(guest)
	Cloud.session.erase("access_token")
	var users_before: int = fake.accounts.size()
	await Cloud.sync()
	await wait(0.2)
	_check("account: refused Google session -> log in again, no new guest", Cloud.need_login and fake.accounts.size() == users_before
		and Cloud.needs_choice() and ts._gate.visible and ts._gate_err.text != "" and _local_gen() == 20)
	await shot("account_relogin")
	opened.clear()
	await Cloud.sign_in_google()
	_check("account: log in again signs in (not link)", opened.size() == 1 and str(opened[0]).contains("/auth/v1/authorize?provider=google"))
	await Cloud._take_oauth_return(fake.google_return(opened[0], "parames@gmail.com"))
	await Cloud.sync()
	_check("account: back on the same account, no conflict", Cloud.user_id() == guest and not Cloud.is_guest()
		and not Cloud.need_login and Cloud.state == Cloud.State.OK and not ts._gate.visible)
	# another browser: a new guest with its own run, then Google -> already linked to the first account
	Cloud.session = {}
	Cloud.meta = {"rev": 0, "dirty": false, "wiped": false, "device_id": "", "oauth": {}}
	Cloud._save_session()     # a new browser has nothing stored either
	Cloud._save_meta()
	Save.write(_fake_run(30))
	await Cloud.start_for_test(fake)
	var guest2 := Cloud.user_id()
	_check("account: second device is its own guest", guest2 != guest and Cloud.is_guest() and int(fake.rows[guest2].data.meta.gen) == 30)
	opened.clear()
	await Cloud.sign_in_google()
	await Cloud._take_oauth_return(fake.google_return(opened[0], "parames@gmail.com"))
	_check("account: Google already used -> told, nothing changed", Cloud.link_taken and Cloud.auth_error != "" and Cloud.user_id() == guest2)
	main.hud.open_settings("data")
	await wait(0.5)
	_check("account: settings offers switching to that account", _find_text(main.hud.settings_panel, "สลับไปบัญชี Google"))
	await shot("account_link_taken")
	opened.clear()
	await Cloud.switch_to_google()
	_check("account: switch signs in (not link)", opened.size() == 1 and str(opened[0]).contains("/auth/v1/authorize?provider=google") and str(opened[0]).contains("redirect_to="))
	await Cloud._take_oauth_return(fake.google_return(opened[0], "parames@gmail.com"))
	await Cloud.sync()
	_check("account: switched to the Google account", Cloud.user_id() == guest and not Cloud.is_guest())
	_check("account: both runs exist -> player picks", Cloud.state == Cloud.State.CONFLICT and _local_gen() == 30 and int(Cloud.remote.data.meta.gen) == 20)
	Cloud.use_cloud()
	_check("account: picked the account's save", _local_gen() == 20 and Cloud.state == Cloud.State.OK)
	await wait(0.3)
	await shot("account_google")
	# a new browser with no progress: Gmail signs straight in and loads the account's save
	Cloud.session = {}
	Cloud.meta = {"rev": 0, "dirty": false, "wiped": false, "device_id": "", "oauth": {}, "chose": ""}
	Cloud._save_session()
	Cloud._save_meta()
	_applying_wipe()
	await Cloud.start_for_test(fake)
	_check("account: fresh browser is asked to choose", Cloud.needs_choice() and not Save.has_save())
	opened.clear()
	await Cloud.sign_in_google()
	_check("account: fresh browser signs in (no link, so no 'already used')", opened.size() == 1 and str(opened[0]).contains("/auth/v1/authorize?provider=google"))
	await Cloud._take_oauth_return(fake.google_return(opened[0], "parames@gmail.com"))
	await Cloud.sync()
	_check("account: fresh browser gets the account's save", Cloud.user_id() == guest and _local_gen() == 20 and Cloud.state == Cloud.State.OK and not Cloud.needs_choice())
	# a cancelled / failed Google page
	await Cloud._take_oauth_return("error=access_denied&error_description=The+user+denied")
	_check("account: Google error shown", Cloud.auth_error.contains("The user denied") and Cloud.user_id() == guest)
	Cloud.auth_error = ""
	# sign out: upload first, then a fresh guest with an empty local save; the account keeps its save
	Save.write(_fake_run(21))
	var ok: bool = await Cloud.sign_out()
	_check("account: sign out uploads, then a new guest", ok and Cloud.is_guest() and Cloud.user_id() != guest and Cloud.user_id() != "")
	_check("account: signed-out device has no save, account keeps it", not Save.has_save() and int(fake.rows[guest].data.meta.gen) == 21)
	_check("account: after sign out the title asks again", Cloud.needs_choice())
	fake.online = false
	_check("account: guest cannot sign out", not await Cloud.sign_out())
	fake.online = true
	main.hud.settings_panel.close()
	Cloud.navigate_hook = Callable()
	Save.wipe()
	Cloud.transport = null
	Cloud.state = Cloud.State.OFF
	Cloud.url = ""
	Cloud.session = {}
	Cloud.status_changed.emit()


## MV-148: a portrait phone's AUTO camera fills the screen with the main body (whole-number scale, crisp pixels),
## trailers stay a swipe away, landscape and the switch keep the old framing. Window is 780x1688 (S = 2).
func _portrait_fit_test() -> void:
	Features.set_override("features", "free_cam", false)     # the named-mode ladder; free zoom has _free_cam_test
	await wait(0.3)
	var win := Vector2(DisplayServer.window_get_size())
	var trailers := Game.trailers()
	_check("view: portrait AUTO is not the wide convoy view (S %d, world %d, trailers %d)" % [main.pixel_scale, main.world_scale, trailers],
		main.world_scale >= main.pixel_scale and is_equal_approx(main.world_scale, main.target_ws()))
	_check("view: the main body fits the screen width", Vehicle.MAIN_W * main.world_scale <= win.x)
	# pinch / wheel walk the distinct zoom levels and can always get back to AUTO (fill the screen)
	if is_equal_approx(main._ws_for("auto"), main._ws_for("normal")):
		_check("view: zoom ladder here = wide, auto (%s)" % str(main.zoom_ladder()), main.zoom_ladder() == ["wide", "auto"])
	main.set_zoom_mode("normal")
	main.zoom_step(1)
	_check("view: zooming in from normal returns to auto", main.zoom_mode == "auto")
	main.zoom_step(-1)
	main.zoom_step(-1)
	_check("view: zooming out stops at the widest level", main.zoom_mode == main.zoom_ladder()[0] and main.world_scale < main.pixel_scale)
	var wheel := InputEventMouseButton.new()
	wheel.button_index = MOUSE_BUTTON_WHEEL_UP
	wheel.pressed = true
	main._unhandled_input(wheel)
	_check("view: mouse wheel up from wide -> auto (%s)" % main.zoom_mode, main.zoom_mode == "auto" and main.world_scale >= main.pixel_scale)
	await wait(0.4)
	if trailers > 0:
		_check("view: a swipe reaches the end of the convoy (pan %.0f)" % main.pan_right, main.pan_right > main.PAN_LIMIT)
	# smaller UI pixels (S - 1): now the world zooms in past S, through the rounded-up viewport
	Settings.set_value("ui_scale", "small")
	await wait(0.8)
	var ws: float = main.world_scale
	_check("view: zoomed in past the UI scale (S %d, world %d)" % [main.pixel_scale, ws], ws > main.pixel_scale)
	_check("view: every art pixel is exactly %d screen px" % int(ws),
		is_equal_approx(main.world_tex.size.x * main.pixel_scale, main.vp_size().x * ws)
		and is_equal_approx(main.world_tex.size.y * main.pixel_scale, main.vp_size().y * ws)
		and main.world_tex.size.x * main.pixel_scale >= win.x - 0.5)
	_check("view: still fits the main body", Vehicle.MAIN_W * ws <= win.x)
	var mid: Vector2 = Vector2(win.x * 0.5, win.y * 0.6) / main.pixel_scale
	_check("view: tap mapping round-trips at this zoom", main.world_to_screen(main.screen_to_world(mid)).distance_to(mid) < 0.6)
	await shot("portrait_fit_small_ui")
	Settings.set_value("ui_scale", "auto")
	await wait(0.6)
	# switch off: the old framing (wide when there are trailers)
	Features.set_override("features", "portrait_fit", false)
	await wait(0.6)
	_check("view: switch off -> old framing", main.world_scale == (main.pixel_scale - 1.0 if trailers > 0 else main.pixel_scale))
	Features.set_override("features", "portrait_fit", null)
	await wait(0.6)
	_check("view: GOD readout names the scales", Dev.view_info().contains("UI x%d" % int(main.pixel_scale)))
	Features.set_override("features", "free_cam", null)


## MV-723 free camera: pinch / wheel walk every whole scale (still crisp pixels) around the finger / cursor, drag pans both
## ways with no drift back, the FIT button returns to AUTO, a room close-up still works, switch off = the old ladder
func _free_cam_test() -> void:
	Features.set_override("features", "free_cam", true)
	if main.hud.room_closeup.is_open:
		main.hud.room_closeup.close()
	await wait(0.6)
	main.camera_auto_fit()
	await wait(0.6)
	var btn: Button = main.hud._fit_btn
	_check("free cam: FIT button shows, not lit at AUTO", btn.visible and not main.camera_moved() and not main.hud._fit_lit)
	var lo: float = main.free_min_ws()
	var hi: float = main.free_max_ws()
	_check("free cam: %d..%d is more levels than the old ladder %s" % [lo, hi, str(main.zoom_ladder())], hi - lo + 1.0 > main.zoom_ladder().size())
	for i in 12:
		main.zoom_step(-1)
	await wait(0.3)
	_check("free cam: zooming out stops at the farthest level (%d)" % main.world_scale, main.zoom_mode == "free" and is_equal_approx(main.world_scale, lo))
	await shot("free_cam_far")
	# the backdrop still covers the whole wide view: no clear-colour holes in the sky (the 64 px sky strip used to run
	# out on the right on big screens, Parames 2026-11-08)
	# ... also panned to either end of the road (Parames 2026-11-08: a black box on the right after dragging)
	# A pixel test missed it (the hole shows the dark clear colour only after the CRT pass), so check the strips the way
	# the GL renderer draws them: copies -(n/2)..(n - n/2) of repeat_size around the layer, against the visible rect.
	var holes := 0
	var gaps: Array[String] = []
	for side in [0.0, main.pan_right, -main.PAN_LIMIT, main.pan_right * 0.37, -main.PAN_LIMIT * 0.61]:
		main.pan_x = side
		main._clamp_pan()
		main._place_camera()
		await wait(0.1)
		var view: Rect2 = main.world_vp.get_canvas_transform().affine_inverse() * Rect2(Vector2.ZERO, main.vp_size())
		for px in main.background.find_children("*", "Parallax2D", true, false):
			var p2 := px as Parallax2D
			if not p2.is_visible_in_tree() or p2.repeat_size.x <= 0.0:
				continue
			var w := p2.repeat_size.x
			var left := p2.global_position.x - float(p2.repeat_times / 2) * w
			var right := p2.global_position.x + float(p2.repeat_times - p2.repeat_times / 2 + 1) * w
			if left > view.position.x + 0.5 or right < view.end.x - 0.5:
				holes += 1
				gaps.append("%s %d..%d vs %d..%d" % [p2.name, left, right, view.position.x, view.end.x])
	_check("free cam: every backdrop strip covers the farthest view, centre and across the pan range (%d gaps, view %d art px wide) %s" % [holes, main.vp_size().x, ", ".join(gaps.slice(0, 3))], holes == 0)
	if holes > 0:
		await shot("free_cam_sky_holes")
	main.pan_x = 0.0
	main._place_camera()
	await wait(0.15)
	# wheel in at a point: the world point under the cursor stays where it is
	var wr: Rect2 = main.hud.world_rect()
	var f: Vector2 = main.world_to_screen(main.vehicle.slot_global_rect(2).get_center()).round()      # on a room
	var p0: Vector2 = main.screen_to_world(f)
	var wheel := InputEventMouseButton.new()
	wheel.button_index = MOUSE_BUTTON_WHEEL_UP
	wheel.pressed = true
	wheel.position = f
	main._unhandled_input(wheel)
	await wait(0.3)
	_check("free cam: wheel up = one whole step closer (%d)" % main.world_scale, is_equal_approx(main.world_scale, lo + 1.0))
	var p1: Vector2 = main.screen_to_world(f)
	# across it stays exactly; up/down too unless the view hit its limit (the whole vehicle fits: road kept low)
	var y_lim: bool = is_equal_approx(main.pan_y, main._free_pan_y.x) or is_equal_approx(main.pan_y, main._free_pan_y.y)
	_check("free cam: the point under the cursor stays (%s -> %s)" % [p0, p1], absf(p0.x - p1.x) <= 1.0 and (absf(p0.y - p1.y) <= 1.0 or y_lim))
	# every step in is the next whole number, every art pixel exactly world_scale screen px
	var steps_ok := true
	var crisp := true
	var last: float = main.world_scale
	for i in 12:
		main.zoom_step(1)
		await get_tree().process_frame
		var ws: float = main.world_scale
		if ws != last and not is_equal_approx(ws, last + 1.0):
			steps_ok = false
		last = ws
		if ws != floorf(ws) or main.world_tex.size.x * main.pixel_scale < main.vp_size().x * ws - 0.5 * main.pixel_scale \
				and main.view_k < 1.0:
			crisp = false
	_check("free cam: one whole step at a time up to the closest (%d / %d)" % [last, hi], steps_ok and is_equal_approx(last, hi))
	_check("free cam: every level is a whole number of screen px per art px", crisp)
	await wait(0.3)
	await shot("free_cam_close")
	# drag: both axes, and it stays where it was left
	main.pan_x = 0.0
	main.pan_y = 0.0
	var a := wr.get_center()
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	press.position = a
	main._unhandled_input(press)
	var mv := InputEventMouseMotion.new()
	mv.button_mask = MOUSE_BUTTON_MASK_LEFT
	mv.position = a + Vector2(-40, 30)
	mv.relative = Vector2(-40, 30)
	main._unhandled_input(mv)
	var rel := press.duplicate()
	rel.pressed = false
	main._unhandled_input(rel)
	# the road follows the finger: 40 / 30 UI px = that x view_k world px (or up to the limit)
	_check("free cam: a drag pans across and up (%.1f, %.1f, k %.2f)" % [main.pan_x, main.pan_y, main.view_k],
		main.pan_x >= 40.0 * main.view_k - 1.0 and (main.pan_y >= 30.0 * main.view_k - 1.0 or is_equal_approx(main.pan_y, main._free_pan_y.y)))
	var px: float = main.pan_x
	main._last_input_t = 10.0
	await wait(0.5)
	_check("free cam: no drift back while free", is_equal_approx(main.pan_x, px))
	await wait(0.3)
	_check("free cam: FIT lights up when the view was moved by hand", main.hud._fit_lit)
	# a room close-up keeps its own framing and comes back to the free view
	main.open_closeup(2)
	await wait(1.0)
	_check("free cam: close-up opens at its own zoom", main._closeup_slot == 2 and main.camera.zoom.x >= 1.0)
	main.hud.room_closeup.close()
	await wait(0.8)
	_check("free cam: closing it returns to the free view", main.zoom_mode == "free" and is_equal_approx(main.world_scale, hi))
	# two fingers spreading: several whole steps in one gesture
	for i in 12:
		main.zoom_step(-1)
	await wait(0.3)
	var c: Vector2 = main.hud.world_rect().get_center()
	await _finger(20, c - Vector2(10, 0), true)
	await _finger(21, c + Vector2(10, 0), true)
	await _fingers_drag([20, 21], [c - Vector2(10, 0), c + Vector2(10, 0)], [c - Vector2(70, 0), c + Vector2(70, 0)], 16)
	await _finger(20, c - Vector2(70, 0), false)
	await _finger(21, c + Vector2(70, 0), false)
	_check("free cam: one pinch zooms several steps (%d -> %d)" % [lo, main.world_scale], main.world_scale >= lo + 2.0)
	_check("free cam: no fingers left after the pinch", main._touches.is_empty())
	# FIT: back to AUTO, centred
	btn.pressed.emit()
	await wait(0.5)
	_check("free cam: FIT -> AUTO framing, centred (%s, pan %.0f/%.0f)" % [main.zoom_mode, main.pan_x, main.pan_y],
		main.zoom_mode == "auto" and main.pan_x == 0.0 and main.pan_y == 0.0 and is_equal_approx(main.world_scale, main.target_ws()))
	await wait(0.4)
	# Main re-syncs the FIT button every 10th frame: on the big CI windows (software GL) 0.4 s can be fewer frames
	for i in 11:
		await get_tree().process_frame
	_check("free cam: FIT goes dark again", not main.hud._fit_lit)
	# GOD actions
	Dev.cam_zoom(1)
	_check("free cam: GOD zoom +1", main.zoom_mode == "free")
	Dev.cam_fit()
	_check("free cam: GOD FIT", main.zoom_mode == "auto")
	# switch off: the free view falls back to the saved mode and the button hides
	Dev.cam_zoom(-1)
	Features.set_override("features", "free_cam", false)
	await wait(0.5)
	_check("free cam: switch off -> saved mode (%s), no FIT button" % main.zoom_mode, main.zoom_mode in ["auto", "wide", "normal"] and not btn.visible)
	Features.set_override("features", "free_cam", null)
	main.camera_auto_fit()
	await wait(0.3)


## flush until the queue is empty (the full run has hundreds of trace entries by now); false if a batch fails
func _drain_logs() -> bool:
	for i in 50:
		if Telemetry.pending().is_empty():
			return true
		if not await Telemetry.flush():
			return false
	return Telemetry.pending().is_empty()


## MV-116: player logs go up in batches after the privacy notice, wait while offline, respect the opt-out and the
## switch, and a server without rpc_log never breaks the save sync
func _logs_test() -> void:
	_legal_test_fixture()
	var fake = load("res://tools/cloud_fake.gd").new()
	Cloud.session = {}
	Cloud.meta = {"rev": 0, "dirty": false, "wiped": false, "device_id": "", "oauth": {}, "chose": "guest"}
	Cloud._save_session()
	Cloud._save_meta()
	Settings.set_value("telemetry", true)
	await Cloud.start_for_test(fake)
	var uid := Cloud.user_id()
	_check("logs: cloud up and logging allowed", Cloud.state == Cloud.State.OK and Telemetry.active())
	Trace.rec("meta", "logs test first")
	Cloud.meta.log_notice = false     # _process shows it by itself when a run is open; start from "not shown"
	_check("logs: nothing sent before the privacy notice", not await Telemetry.flush() and fake.log_calls == 0)
	var was_started := Game.started
	Game.started = true
	Telemetry._notice()
	Game.started = was_started
	_check("logs: privacy notice shown once and remembered", bool(Cloud.meta.log_notice))
	_check("logs: first batch sent", await Telemetry.flush() and fake.log_calls == 1)
	_check("logs: the whole queue drains in batches", await _drain_logs())
	var first := func(e): return str(e.msg) == "logs test first" and str(e.sid) == Trace.session and str(e.version) == BuildInfo.GAME_VERSION
	_check("logs: entries arrive with session, category and version", fake.logs.get(uid, []).any(first))
	# by session id, not by time: this session's own "session start" entry is stamped to 0.01 s and can equal the
	# cursor start (Trace._t0 after a JSON round trip), which made a time comparison fail now and then (MV-172)
	var older: Array = fake.logs[uid].filter(func(e): return str(e.sid) != Trace.session)
	for e in older.slice(0, 5):
		print("[autotest] sent from another session (%s): %.3f %s %s" % [str(e.sid), float(e.t), str(e.cat), str(e.msg)])
	_check("logs: entries from before this session stay local", older.is_empty())
	_check("logs: queue empty after sending", Telemetry.pending().is_empty())
	var calls: int = fake.log_calls
	_check("logs: nothing new = no request", await Telemetry.flush() and fake.log_calls == calls)
	# offline: the entries wait in the trace and go up when the network is back
	fake.online = false
	for i in 3:
		Trace.rec("meta", "logs offline %d" % i)
	_check("logs: offline batch fails, entries kept, save sync untouched", not await Telemetry.flush() and Telemetry.pending().size() >= 3
		and Telemetry.last_error != "" and Cloud.state == Cloud.State.OK)
	fake.online = true
	var offl := func(e): return str(e.msg).begins_with("logs offline")
	_check("logs: back online, the queue goes up", await _drain_logs() and fake.logs[uid].filter(offl).size() == 3)
	# batches of 10: 25 entries need 3 requests, in order, none lost or doubled
	Features.set_override("tune", "logs.batch", 10.0)
	for i in 25:
		Trace.rec("meta", "logs batch %d" % i)
	calls = fake.log_calls
	await _drain_logs()
	var bat: Array = fake.logs[uid].filter(func(e): return str(e.msg).begins_with("logs batch"))
	var in_order := bat.size() == 25
	for i in bat.size():
		in_order = in_order and str(bat[i].msg) == "logs batch %d" % i
	_check("logs: batch size from tune, all 25 in order", fake.log_calls - calls >= 3 and in_order)
	Features.set_override("tune", "logs.batch", null)
	# a server without rpc_log (0004 not run): logs fail quietly, the save still syncs
	fake.no_rpc_log = true
	Trace.rec("meta", "logs no server")
	_check("logs: missing rpc_log keeps the cloud save OK", not await Telemetry.flush() and Cloud.state == Cloud.State.OK)
	fake.no_rpc_log = false
	_check("logs: sent once rpc_log exists", await _drain_logs() and fake.logs[uid].any(func(e): return str(e.msg) == "logs no server"))
	# opt-out and kill switch: nothing leaves the device
	Settings.set_value("telemetry", false)
	Trace.rec("meta", "logs opted out")
	calls = fake.log_calls
	_check("logs: player opt-out sends nothing", not Telemetry.active() and not await Telemetry.flush() and fake.log_calls == calls)
	Settings.set_value("telemetry", true)
	Features.set_override("features", "cloud_logs", false)
	_check("logs: switch off sends nothing", not Telemetry.active() and not await Telemetry.flush() and fake.log_calls == calls)
	Features.set_override("features", "cloud_logs", null)
	# GOD: a test error reaches the logs
	_check("logs: GOD test error is sent", await Dev.logs_test_error() and fake.logs[uid].any(func(e): return str(e.cat) == "error" and str(e.msg).contains("GOD test error")))
	# Settings > ตั้งค่า: the privacy toggle with its notice
	main.hud.settings_panel.open_tab("game")
	await wait(0.2)
	var privacy_buttons: Array = _find_type(main.hud.settings_panel, "Button")
	var notice_buttons := privacy_buttons.filter(func(b): return str(b.text) == "ข้อกำหนดและความเป็นส่วนตัว")
	_check("logs: Settings has notice and immediate withdrawal controls", not notice_buttons.is_empty() and privacy_buttons.any(func(b): return str(b.text) == "ปิดการส่งข้อมูลเสริมทั้งหมด"))
	if not notice_buttons.is_empty():
		notice_buttons[0].pressed.emit()
		await wait(0.2)
		main.hud.legal_panel.section = "privacy"
		main.hud.legal_panel.refresh()
		_check("logs: Settings opens the full notice about player identifiers", main.hud.legal_panel.is_open and _find_text(main.hud.legal_panel, "รหัสผู้เล่น"))
		main.hud.legal_panel.close()
		await wait(0.2)
	await shot("logs_privacy_settings")
	main.hud.settings_panel.close()
	Save.wipe()
	Cloud.transport = null
	Cloud.state = Cloud.State.OFF
	Cloud.url = ""
	Cloud.session = {}
	Cloud.status_changed.emit()


## MV-540: check real raster output and live updates, not only the configured enum values.
func _font_edge_counts(img: Image) -> Vector2i:
	var counts := Vector2i.ZERO
	for y in range(img.get_height()):
		for x in range(img.get_width()):
			var alpha := img.get_pixel(x, y).a
			if alpha > 0.01:
				counts.x += 1
				if alpha < 0.99:
					counts.y += 1
	return counts


func _smooth_ui_text_test() -> void:
	var old_override: Variant = Features.layers.dev.get("features", {}).get("smooth_ui_text")
	var chakra := UIKit.font_main as FontFile
	var bold := UIKit.font_bold as FontFile
	var silk := (UIKit.font_pixel as FontVariation).base_font as FontFile
	_check("fonts: main-window display-resolution oversampling enabled", bool(ProjectSettings.get_setting("gui/fonts/dynamic_fonts/use_oversampling")))
	var probe := SubViewport.new()
	probe.size = Vector2i(480, 110)
	probe.transparent_bg = true
	probe.oversampling = false
	probe.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(probe)
	var label := Label.new()
	label.text = "ลูกเรือ กำลังเดินทาง\nChakra Petch UI 123"
	label.position = Vector2(8, 8)
	label.add_theme_font_override("font", chakra)
	label.add_theme_font_size_override("font_size", 22)
	label.add_theme_color_override("font_color", Color.WHITE)
	probe.add_child(label)
	Dev.ui_text_preview(false)
	await wait(0.1)
	await RenderingServer.frame_post_draw
	var crisp_image := probe.get_texture().get_image()
	var crisp_edges := _font_edge_counts(crisp_image)
	crisp_image.save_png(out_dir + "/font_crisp.png")
	_check("fonts: rollback renders populated, binary-edged Chakra text", crisp_edges.x > 100 and crisp_edges.y == 0)
	Dev.ui_text_preview(true)
	await wait(0.1)
	await RenderingServer.frame_post_draw
	var smooth_image := probe.get_texture().get_image()
	var smooth_edges := _font_edge_counts(smooth_image)
	smooth_image.save_png(out_dir + "/font_smooth.png")
	_check("fonts: existing Label gains genuinely antialiased glyph edges live", smooth_edges.x > 100 and smooth_edges.y > 20)
	_check("fonts: both Chakra weights follow the feature and viewport scale", chakra.antialiasing == TextServer.FONT_ANTIALIASING_GRAY and bold.antialiasing == TextServer.FONT_ANTIALIASING_GRAY and chakra.oversampling == 0.0 and bold.oversampling == 0.0)
	_check("fonts: Thai fallback still shares the configured Bold face", (UIKit.font_pixel as FontVariation).fallbacks[0] == bold)
	_check("fonts: Silkscreen keeps native sampling and binary edges", silk.antialiasing == TextServer.FONT_ANTIALIASING_NONE and silk.subpixel_positioning == TextServer.SUBPIXEL_POSITIONING_DISABLED and silk.oversampling == 1.0)
	label.text = "PIXEL 123 + HP"
	label.add_theme_font_override("font", UIKit.font_pixel)
	label.add_theme_font_size_override("font_size", UIKit.FP)
	await wait(0.1)
	await RenderingServer.frame_post_draw
	var pixel_edges := _font_edge_counts(probe.get_texture().get_image())
	_check("fonts: pixel tags remain binary even with smooth UI enabled", pixel_edges.x > 20 and pixel_edges.y == 0)
	probe.queue_free()
	var old_size := get_window().size
	var old_lang: String = Settings.get_value("lang")
	var old_english: Variant = Features.layers.dev.get("features", {}).get("english")
	for screen_size: Vector2i in [Vector2i(720, 1280), Vector2i(1280, 720)]:
		get_window().size = screen_size
		await wait(0.4)
		for lang: String in ["th", "en"]:
			Dev.lang_set(lang)
			main.hud.settings_panel.open()
			await wait(0.2)
			await shot("smooth_fonts_%dx%d_%s" % [screen_size.x, screen_size.y, lang])
			_check("fonts: settings fit %s %s" % [screen_size, lang], main.hud.settings_panel.box.position.x >= 0.0 and main.hud.settings_panel.box.position.y >= 0.0 and main.hud.settings_panel.box.get_rect().end.x <= main.hud.size.x and main.hud.settings_panel.box.get_rect().end.y <= main.hud.size.y)
			main.hud.settings_panel.close()
	Settings.set_value("lang", old_lang)
	Features.set_override("features", "english", old_english)
	Loc.apply()
	get_window().size = old_size
	Features.set_override("features", "smooth_ui_text", old_override)
	await wait(0.2)
	_font_checks_completed = true


func _features_test() -> void:
	if not Game.started or main.hud.title_screen.visible:
		# the cloud checks leave the title screen up: start a fresh run so the gates act on a live game
		main.hud.title_screen._go(true)
		await wait(2.5)
		Tutorial.skip()
	Features.clear_overrides()
	Features.layers.remote = {}
	# switches that ship off on purpose: english until all three MV-151 PRs are in; seeded_world_map until the
	# world map screen ships (MV-500 phase 3: phases 1-2 change travel without a screen to drive it); map_blueprint_caches
	# (MV-546) rides on the world map, so it ships off with it
	var ships_off := ["english", "seeded_world_map", "map_blueprint_caches", "activity_cloud", "strangers", "bastion", "ui_v5", "run_mode"]  # strangers: door screening paused (MV-719); bastion: parked (MV-764); ui_v5: phase 1 of the MV-768 redesign; run_mode: P1 test of the new direction, staging only (MV-787)
	var all_on := true
	var pin: Dictionary = Features.layers.build.get("features", {})
	for k in ["road_train", "gear_sets", "gear_frame64", "lore_crew"]:
		pin.erase(k)                # the run's MV-721 / MV-767 test pins are not what ships
	for k in Features.FEATURES:
		all_on = all_on and (Features.on(k) != (k in ships_off))
	for k in ["road_train", "gear_sets", "gear_frame64", "lore_crew"]:
		pin[k] = false
	_check("features: every switch on by default (except %s, off)" % ", ".join(ships_off), all_on)
	_check("features: tune falls back to the code constant", Features.num("threat.rate_scale", Threat.RATE_SCALE) == Threat.RATE_SCALE)
	var base: Array = Data.biome(0).events
	_check("features: default event pool = the biome list", Features.event_pool(0, base) == base)
	# dates: Thai local time, a date-only "to" covers the whole day
	_check("features: parse_time reads UTC+7", Features.parse_time("2026-11-14", 7.0, false) == 1794614400.0 - 7 * 3600)
	_check("features: date-only end is 23:59:59", Features.parse_time("2026-11-16", 7.0, true) == Features.parse_time("2026-11-16 23:59:59", 7.0, false))
	_check("features: malformed date is refused", Features.parse_time("16/11/2026", 7.0, false) < 0.0)
	# per-event switch
	var keep := {}
	for k in ["biome", "ev_bag", "ev_bag_biome", "ev_recent"]:
		if Game.s.has(k):
			keep[k] = Game.s[k]
	Game.s.biome = 0
	for k in ["ev_bag", "ev_bag_biome", "ev_recent"]:
		Game.s.erase(k)
	Dev.event_set("raiders", false)
	var seen_raiders := false
	for i in 200:
		if Game.next_event_id() == "raiders":
			seen_raiders = true
	_check("features: an event switched off never comes up (200 draws)", not seen_raiders and Dev.any_active())
	Dev.event_set("raiders", null)
	# weight
	Features.set_override("events", "trader", {"weight": 3.0})
	_check("features: weight 3 = three cards per round", Game._weighted(base).count("trader") == 3 and Game._weighted(base).count("cache") == 1)
	Features.set_override("events", "trader", {"weight": 0.0})
	_check("features: weight 0 drops the event", not Features.event_pool(0, base).has("trader"))
	Features.set_override("events", "trader", null)
	# date window: the bunker (a mountain event) shows on every road during 14-16 Nov only
	Features.set_override("events", "bunker", {"biomes": ["*"], "from": "2026-11-14", "to": "2026-11-16"})
	Features.now_override = Features.parse_time("2026-11-16 23:30", 7.0, false)
	_check("features: windowed event joins every biome inside the window", Features.event_pool(0, base).has("bunker") and Features.event_pool(1, Data.biome(1).events).has("bunker"))
	Features.now_override = Features.parse_time("2026-11-17 00:01", 7.0, false)
	_check("features: windowed event leaves after the window", not Features.event_pool(0, base).has("bunker"))
	Features.now_override = Features.parse_time("2026-11-13 12:00", 7.0, false)
	_check("features: windowed event not there before the window", not Features.event_pool(0, base).has("bunker"))
	Features.now_override = 0.0
	Features.set_override("events", "bunker", null)
	Dev.feature_set("road_events", false)
	_check("features: road_events off empties the deck", Game.next_event_id() == "")
	Dev.feature_set("road_events", null)
	for k in ["ev_bag", "ev_bag_biome", "ev_recent"]:
		Game.s.erase(k)
	Game.s.merge(keep, true)
	# remote file rules
	_check("features: garbage remote is refused", not Features.apply_remote("nope") and Features.on("raids"))
	_check("features: remote for a newer game is refused", not Features.apply_remote({"min_game": "99.0", "features": {"raids": false}}) and Features.on("raids"))
	var ok := Features.apply_remote({"min_game": "1.0", "features": {"raids": false, "made_up": false}, "tune": {"threat.rate_scale": 999, "made.up": 1}, "events": {"no_such_event": {"on": false}, "cache": {"on": false}}})
	_check("features: remote applies known keys only", ok and not Features.on("raids") and not Features.event_cfg("cache").get("on", true)
		and not Features.layers.remote.get("features", {}).has("made_up") and not Features.layers.remote.get("events", {}).has("no_such_event"))
	_check("features: remote numbers are clamped", Features.num("threat.rate_scale", 1.0) == 10.0)
	_check("features: source() names the remote layer", Features.source("features", "raids") == "remote" and Features.source("features", "strangers") == "default")
	Dev.feature_set("raids", true)
	_check("features: tester override beats remote", Features.on("raids") and Features.source("features", "raids") == "dev")
	Dev.feature_set("raids", null)
	# raids off: a quiet road even at threat 90 (the checkpoint warlord is exempt, so step off the checkpoint)
	var km := float(Game.s.km)
	Game.s.km = maxf(0.0, km - 5.0) if Game.at_checkpoint() else km
	Threat._set_threat(90.0)
	var raided := false
	for i in 1200:
		if Threat.tick(0.1) or Threat.phase != "quiet":
			raided = true
	_check("features: raids off = no raid for 120 s at threat 90", not raided and Threat.threat() == 0.0)
	Game.s.km = km
	Features.layers.remote = {}
	Features.remote_status = "off"
	# ?ff= overrides
	Features.parse_overrides("raids:off,event.trader:off,tune.threat.roll_k:0.5,bogus:on")
	_check("features: ?ff= switches, events and tune", not Features.on("raids") and not Features.event_cfg("trader").get("on", true) and Features.num("threat.roll_k", 0.3) == 0.5)
	Features.clear_overrides()
	_check("features: clear_overrides restores defaults", Features.on("raids") and not Features.has_dev_overrides())
	# dev overrides persist in dev.cfg
	Dev.feature_set("large_rooms", false)
	Features.layers.dev = {}
	Features._load_dev()
	_check("features: tester override survives a reload", not Features.on("large_rooms"))
	_check("features: large_rooms off blocks knock-through", Game.merge_block(0, 1) == "ระบบรวมห้องปิดใช้งานชั่วคราว")
	Dev.feature_set("roof_deck", false)
	_check("features: roof_deck off hides the mod", not Mods.enabled("roof_deck") and not Mods.can_install("roof_deck") and Mods.enabled("armor_plates"))
	# strangers off: even a sure elite joins straight away
	Dev.feature_set("strangers", false)
	var q0 := Inspection.queue().size()
	var d := Game.offer_recruit("radio", 1000.0)
	_check("features: strangers off = no inspection queue", not d.is_empty() and Inspection.queue().size() == q0)
	if not d.is_empty():
		Game.s.dwellers.erase(d)
		Game.dwellers_changed.emit()
	# encounters off: a sure encounter chance still rolls nothing
	Dev.feature_set("encounters", false)
	Dev.tune_set("encounter.base_chance", 1.0)
	_check("features: tune feeds the encounter chance", is_equal_approx(Encounter.chance_for("scav"), 1.0 + Encounter.DANGER_CHANCE * float(Expedition.site_def("scav").danger)))
	if not Expedition.active():
		var ids := []
		for dw in Game.s.dwellers:
			if not Game.is_away(dw) and ids.size() < Expedition.min_team():
				ids.append(int(dw.id))
		Dev.feature_set("expeditions", false)
		_check("features: expeditions off refuses to start", not Expedition.start("scav", ids, {}) and not Expedition.active())
		Dev.feature_set("expeditions", null)
		if Expedition.start("scav", ids, {}):
			_check("features: encounters off = none scheduled", (Expedition.state().get("enc", {}) as Dictionary).is_empty())
			Dev.finish_expedition()
	# the tab renders
	main.hud.open_panel("god")
	main.hud.panels.god.tab = "feat"
	main.hud.panels.god.refresh()
	await wait(0.5)
	_check("features: GOD tab lists switches, events and tune", main.hud.panels.god._list.get_child_count() > 12)
	await shot("god_panel_features")
	main.hud.panels.god.close()
	_check("features: snapshot lists what is off", Features.snapshot().off.has("strangers"))
	Features.clear_overrides()
	_check("features: GOD hidden again clears nothing left on", Features.source("features", "strangers") == "default" and Features.on("encounters"))



## v4.6 engine bay: migration from the slot-0 engine room, heat / auto-rest / stall, jobs, engine fit + swap,
## noise -> threat calibration, the engine menu and its GOD actions
func _engine_bay_test() -> void:
	_no_events()
	var e := EngineBay.st()
	# --- migration of a v4.5 save (engine room on cell 0, three crew in it)
	var keep_room: Dictionary = Game.s.rooms[Data.ENGINE_SLOT].duplicate(true)
	var keep_cab: Dictionary = Game.s.cab.duplicate(true)
	var keep_rooms := {}
	for d in Game.s.dwellers:
		keep_rooms[int(d.id)] = int(d.room)
	var movers := []
	for d in Game.s.dwellers:
		if Game.squad_role(d) < 0 and not Game.is_away(d) and movers.size() < 3:
			movers.append(d)
	Game.s.erase("cab")
	Game.s.rooms[Data.ENGINE_SLOT] = {"type": "engine", "level": 3, "job": {}, "build": {}}
	for d in movers:
		d.room = Data.ENGINE_SLOT
	Game._migrate_cab()
	_check("engine mig: cell 0 freed", Game.s.rooms[Data.ENGINE_SLOT].type == "empty")
	_check("engine mig: cab keeps the room level", int(Game.s.cab.level) == 3 and EngineBay.level() == 3)
	_check("engine mig: two crew move into the cab", movers.size() < 2 or (int(movers[0].room) == Data.CAB_SLOT and int(movers[1].room) == Data.CAB_SLOT))
	_check("engine mig: the third goes idle", movers.size() < 3 or int(movers[2].room) == -1)
	_check("engine mig: cab capacity", Game.room_capacity(Data.CAB_SLOT) == Data.CAB_WORKERS and Game.has_room(Data.CAB_SLOT))
	Game.s.rooms[Data.ENGINE_SLOT] = keep_room
	Game.s.cab = keep_cab
	for d in Game.s.dwellers:
		d.room = keep_rooms.get(int(d.id), -1)
	Game.rooms_changed.emit()
	Game.dwellers_changed.emit()
	# --- calibration: the stock diesel makes the same noise as before v4.6
	EngineBay.uninstall()
	e.merge(EngineBay.default_state(), true)
	e.job = {}
	Game.s.stall = 0.0
	_check("engine: stock diesel4", EngineBay.type_id() == "diesel4" and EngineBay.mode() == "normal")
	_check("engine: diesel noise = old threat term", Haul.load_ratio() > 1.0 or is_equal_approx(EngineBay.noise_mult(), 1.0))
	EngineBay.set_mode("silent")
	_check("engine: silent refused for diesel", EngineBay.mode() == "normal")
	# --- fit + swap
	var turbine := Loot.roll_item("engine", 20, 2, "gas_turbine")
	var v8 := Loot.roll_item("engine", 5, 1, "rusty_v8")
	Loot.add_to_stash(turbine)
	Loot.add_to_stash(v8)
	_check("engine: a turbine is too big for the van", Game.tier() != "van" or not EngineBay.fits(turbine))
	if Game.tier() == "van":
		_check("engine: oversized install refused", not Loot.equip_from_stash(int(turbine.uid)) and EngineBay.type_id() == "diesel4")
	_check("engine: V8 installs", Loot.equip_from_stash(int(v8.uid)) and EngineBay.type_id() == "v8")
	_check("engine: V8 is faster and louder", EngineBay.speed_mult() > 1.0 and EngineBay.db() > 90.0)
	_check("engine: V8 burns more fuel", float(EngineBay.burn_pm().get("fuel", 0.0)) > Haul.fuel_pm())
	_check("engine: owned list shows both", EngineBay.owned_engines().size() >= 2)
	# --- heat: hard driving in the desert sun auto-rests, parking cools it back down
	EngineBay.set_mode("boost")
	e.heat = 40.0
	e.auto_rest = true
	e.rest_at = 110.0
	var mins := 0
	while not EngineBay.resting() and mins < 240:
		EngineBay.tick(60.0, 1.0, true, false)
		mins += 1
	_check("engine: boosting a V8 overheats -> auto-rest (%d min, settle %d C)" % [mins, int(EngineBay.settle_temp())], EngineBay.resting() and EngineBay.heat() >= 109.0)
	_check("engine: resting blocks travel", Game.blocked_reason().begins_with("พักเครื่อง"))
	mins = 0
	while EngineBay.resting() and mins < 240:
		EngineBay.tick(60.0, 1.0, false, false)
		mins += 1
	_check("engine: cools down and drives on (%d min)" % mins, not EngineBay.resting() and EngineBay.heat() <= EngineBay.RESUME_AT)
	# auto-rest off: it runs until it dies on its own and takes damage
	e.auto_rest = false
	e.heat = 100.0
	var c0 := EngineBay.cond()
	mins = 0
	while not EngineBay.resting() and mins < 240:
		EngineBay.tick(60.0, 1.0, true, false)
		mins += 1
	_check("engine: no auto-rest -> stalls at 120 C with damage", EngineBay.resting() and EngineBay.cond() <= c0 - 4.9)
	e.resting = false
	e.heat = 40.0
	e.auto_rest = true
	EngineBay.set_mode("normal")
	# stock-ish driving stays under the rest line, with the usual two mechanics in the cab (the run's earlier state
	# decided this before: an empty cab cools at 0.10/min and a V8 cruise settles ~120 C in the day, flaky on CI).
	# MV-728: weather, biome + time of day and the load came from earlier tests too (storm 108 C, clear sky 123 C), so
	# the check also pins a stock van: clear industrial noon, no trailers / mods / built rooms / scrap
	var keep := {"weather": Game.s.weather, "tod": Game.s.tod, "biome": Game.s.biome, "tier": Game.s.get("tier", "van"),
		"trailers": Game.s.get("trailers", 0), "mods": (Game.s.get("mods", {}) as Dictionary).duplicate(true), "scrap": Game.s.res.get("scrap", 0.0)}
	var keep_types := []
	for r in Game.s.rooms:
		keep_types.append(r.type)
	Game.s.weather = "clear"
	Game.s.tod = 0.5
	Game.s.biome = Data.BIOMES.map(func(b): return str(b.id)).find("industrial")
	Game.s.tier = "van"
	Game.s.trailers = 0
	Game.s.mods = {}
	Game.s.res.scrap = 0.0
	for r in Game.s.rooms:
		r.type = "empty"
	var cab_keep := {}
	for d in Game.s.dwellers:
		if cab_keep.size() < mini(2, Data.CAB_WORKERS) and Game.squad_role(d) < 0 and not Game.is_away(d):
			cab_keep[int(d.id)] = d.room
			d.room = Data.CAB_SLOT
	_check("engine: normal V8 cruise settles below auto-rest (%.1f C: ambient %.0f, heat in %.2f, cooling %.3f, load %.2f, cab %d)" % [EngineBay.settle_temp(), EngineBay.ambient(), EngineBay.heat_in(), EngineBay.cooling(), Haul.load_ratio(), EngineBay.crew().size()],
		EngineBay.settle_temp() < 110.0 and Haul.load_ratio() <= 1.0)
	for d in Game.s.dwellers:
		if cab_keep.has(int(d.id)):
			d.room = cab_keep[int(d.id)]
	Game.s.weather = keep.weather
	Game.s.tod = keep.tod
	Game.s.biome = keep.biome
	Game.s.tier = keep.tier
	Game.s.trailers = keep.trailers
	Game.s.mods = keep.mods
	Game.s.res.scrap = keep.scrap
	for k in Game.s.rooms.size():
		Game.s.rooms[k].type = keep_types[k]
	# --- jobs
	Game.s.res.scrap = maxf(500.0, float(Game.s.res.scrap))
	Game.s.res.fuel = maxf(50.0, float(Game.s.res.fuel))
	Game.s.res.water = maxf(50.0, float(Game.s.res.water))
	e.oil = 10.0
	_check("engine job: oil change starts", EngineBay.start_job("oil"))
	_check("engine job: oil change parks the vault", EngineBay.job_holds() and Game.blocked_reason() != "")
	_check("engine job: one at a time", EngineBay.job_block("coolant") != "")
	for i in 120:
		EngineBay._tick_job(1.0, false)
	_check("engine job: oil full", float(e.oil) >= 99.0 and (e.job as Dictionary).is_empty())
	e.cond = 50.0
	_check("engine job: tune", EngineBay.start_job("tune"))
	Dev.engine_finish_job()
	_check("engine job: tune +20%", EngineBay.cond() >= 69.0)
	# --- wear + breakdowns
	Dev.engine_breakdown()
	_check("engine: GOD breakdown stalls", float(Game.s.stall) > 0.0 and EngineBay.state_key() == "broken")
	Game.s.stall = 0.0
	Dev.engine_set("cond", 100.0)
	var n0 := Loot.stash().size()
	Dev.engines_all()
	_check("engine: GOD gives every engine", Loot.stash().size() >= n0 + 7)
	# --- the menu: tap the cab, every tab renders
	var cv: CabView = main.vehicle.cab_view
	_check("engine: cab room view exists", cv != null and cv.interior.texture != null)
	_check("engine: tap target inside the cab is the cab", cv != null and main.vehicle.slot_at(cv.global_position + cv.size * cv.global_scale * 0.5) == Data.CAB_SLOT)
	main.hud.open_panel("engine")
	await wait(0.6)
	_check("engine panel opens", main.hud.panels.engine.is_open)
	await shot("engine_status")
	for tb in ["engines", "jobs"]:
		main.hud.panels.engine.tab = tb
		main.hud.panels.engine.refresh()
		await wait(0.4)
		await shot("engine_" + tb)
	main.hud.panels.engine.tab = "status"
	main.hud.panels.engine.close()
	await wait(0.3)
	main.hud.open_panel("god")
	main.hud.panels.god.tab = "veh"
	main.hud.panels.god.refresh()
	await wait(0.4)
	_check("god: engine bay row", _find_text(main.hud.panels.god, "ห้องเครื่อง"))
	main.hud.panels.god.close()
	# MV-40: switch engine_bay off = the game before v4.6 (stock diesel numbers, nothing simulated, save kept)
	e.heat = 115.0
	e.cond = 20.0
	e.resting = true
	e.mode = "boost"
	Features.set_override("features", "engine_bay", false)
	_check("engine switch off: stock diesel numbers", EngineBay.type_id() == "diesel4" and EngineBay.mode() == "normal"
		and is_equal_approx(EngineBay.speed_mult(), 1.0) and is_equal_approx(EngineBay.tow_mult(), 1.0)
		and is_equal_approx(EngineBay.noise_mult(), 1.0) and is_equal_approx(EngineBay.weight(), 0.0))
	_check("engine switch off: no rest or job holds the vehicle", EngineBay.blocked_reason() == "" and not EngineBay.resting())
	EngineBay.tick(60.0, 1.0, true, false)
	_check("engine switch off: no heat / wear simulated", is_equal_approx(float(e.heat), 115.0) and is_equal_approx(float(e.cond), 20.0))
	Features.set_override("features", "engine_bay", null)
	_check("engine switch on again: the saved engine state is back", EngineBay.resting() and EngineBay.heat() >= 115.0 and EngineBay.mode() == "boost")
	Dev.engine_bay_switch(false)
	var off_ok := not EngineBay.on()
	Dev.engine_bay_switch(true)
	_check("engine switch: GOD button flips it", off_ok and EngineBay.on())
	Features.set_override("features", "engine_bay", null)
	# back to the stock engine for the rest of the run
	EngineBay.uninstall()
	e.merge(EngineBay.default_state(), true)
	e.job = {}


## MV-111: semver + release channel badge + changelog / release tooling
## MV-150: contextual tips: Sgt. Mark explains a system once, the first time its window opens
func _tips_test() -> void:
	Tutorial.skip()
	Settings.set_value("tips", true)
	Tutorial.reset_tips()
	var hud = main.hud
	hud.open_panel("map")
	await wait(0.4)
	_check("tips: first time the map opens, Sgt. Mark's tip shows", hud.tip_card.visible and hud.tip_card.key == "map"
		and hud.tip_card._text.text == Tutorial.tip_text("map") and hud.tip_card._text.text != "")
	await shot("tip_map")
	hud.tip_card.dismiss()
	hud.panels.map.close()
	await wait(0.2)
	hud.open_panel("map")
	await wait(0.4)
	_check("tips: shown once (seen after Got it)", Tutorial.tip_seen("map") and not hud.tip_card.visible)
	hud.panels.map.close()
	_check("tips: kept with the account (survive generations)", "tutorial" in Account.SHARED and (Game.s.tutorial.tips as Array).has("map"))
	Features.set_override("features", "expeditions", false)
	_check("tips: a switched-off system gets no tip", Tutorial.pending_tip(["expedition"]) == "")
	Features.set_override("features", "expeditions", null)
	_check("tips: an unseen, unlocked system does", Tutorial.pending_tip(["expedition"]) == "expedition")
	Settings.set_value("tips", false)
	_check("tips: player setting off -> none", Tutorial.pending_tip(["solar"]) == "")
	Settings.set_value("tips", true)
	Features.set_override("features", "tutorial_tips", false)
	_check("tips: switch off -> none", Tutorial.pending_tip(["solar"]) == "")
	Features.set_override("features", "tutorial_tips", null)
	Tutorial.restart()
	_check("tips: never on top of the first-run tutorial", Tutorial.pending_tip(["solar"]) == "")
	Tutorial.skip()
	Dev.tip_show("solar")
	await wait(0.4)
	_check("tips: GOD shows a tip again", hud.panels.solar.is_open and hud.tip_card.key == "solar")
	hud.tip_card.dismiss()
	hud.panels.solar.close()
	var all_th := true
	for k in Tutorial.TIPS:
		all_th = all_th and Loc.t(Tutorial.TIPS[k].text) != "" and str(Tutorial.TIPS[k].text).contains("ครับ")
	_check("tips: every tip is in Sgt. Mark's voice", all_th)
	await wait(0.2)


func _qte_index(id: String, action: String) -> int:
	var chs: Array = Data.EVENTS[id].choices
	for i in chs.size():
		if str(chs[i].action) == action:
			return i
	return -1


## MV-134: quick-time road events: a clock by danger, the crew's cautious pick on time-out, paused while idle
func _qte_test() -> void:
	_no_events()
	var ep = main.hud.event_popup
	if Game.active_event != "":
		Game.cancel_event()
		ep.close()
	Settings.set_value("event_timer", "normal")
	var d0 := Game.event_danger("cache")
	_check("qte: time by danger (cache %d -> %.1f s)" % [d0, Game.event_decide_sec("cache")],
		is_equal_approx(Game.event_decide_sec("cache"), clampf(30.0 / (1.0 + 0.5 * d0), 5.0, 30.0))
		and Game.event_decide_sec("raiders") < Game.event_decide_sec("cache"))
	var t0 := Game.event_decide_sec("radstorm")
	Settings.set_value("event_timer", "long")
	_check("qte: 'long' setting doubles it", is_equal_approx(Game.event_decide_sec("radstorm"), t0 * 2.0))
	Settings.set_value("event_timer", "off")
	_check("qte: 'off' setting = no timer", Game.event_decide_sec("radstorm") == 0.0)
	Settings.set_value("event_timer", "normal")
	Features.set_override("features", "event_timer", false)
	_check("qte: switch off = no timer", Game.event_decide_sec("radstorm") == 0.0)
	Features.set_override("features", "event_timer", null)
	_check("qte: time-out picks the cautious choice", Game.event_auto_choice("cache") == _qte_index("cache", "ignore")
		and Game.event_auto_choice("radstorm") == _qte_index("radstorm", "shelter") and Game.event_auto_choice("raiders") == _qte_index("raiders", "ram"))
	# through the real pop-up: a player who is there times out, an idle one doesn't
	Game.trigger_event("cache")
	await wait(0.3)
	_check("qte: the pop-up shows a clock", ep.is_open and ep.decide_left > 0.0 and ep._timer_bar != null)
	await shot("qte_event_timer")
	ep.since_input = 999.0
	var left: float = ep.decide_left
	await wait(0.5)
	_check("qte: idle player (no touch for 20 s) -> the clock waits", not ep.clock_running() and is_equal_approx(ep.decide_left, left) and Game.active_event == "cache")
	ep.since_input = 0.0
	ep.decide_left = 0.1
	await wait(0.4)
	_check("qte: time's up -> the crew drives on, the event ends", Game.active_event == ""
		and Trace.entries.any(func(e): return str(e.msg).begins_with("time out cache")))
	ep.close()
	await wait(0.2)
	# a fight picked for the commander goes out with the two strongest crew
	Game.trigger_event("raiders")
	await wait(0.3)
	ep._choice = _qte_index("raiders", "fight")
	ep._selected = []
	ep.since_input = 0.0
	ep.time_out()
	_check("qte: a fight on time-out sends the strongest crew", Game.active_event == "" and ep._selected.size() > 0
		and int(ep._selected[0]) == int(Game.auto_defenders()[0]))
	ep.close()
	await wait(0.2)
	Dev.event_quick_timeout()
	await wait(2.6)
	_check("qte: GOD 'time out in 2 s' button", Game.active_event == "")
	if ep.is_open:
		ep.close()
	Settings.set_value("event_timer", "off")      # back to waiting for the rest of the run
	await wait(0.2)


## MV-178: the nine redesigned creatures keep their exact atlas sizes / frame sets and show up in game (2x shots)
func _creatures_test() -> void:
	var sizes := {"pet_dog": [16, 11, 4], "pet_cat": [14, 11, 4], "pet_hen": [11, 11, 4], "en_wolf": [20, 13, 2],
		"en_spitter": [16, 20, 2], "en_brute": [20, 24, 2], "boss_wolf": [40, 26, 2], "boss_golem": [40, 44, 2],
		"boss_scorpion": [48, 28, 2]}
	var ok := true
	for id in sizes:
		for f in int(sizes[id][2]):
			var key := "%s_%d" % [id, f]
			var r = Atlas.regions.get(key)
			if r == null or int(r[2]) != int(sizes[id][0]) or int(r[3]) != int(sizes[id][1]):
				ok = false
				print("[autotest] creature frame wrong: %s %s" % [key, str(r)])
	_check("creatures: 24 redesigned frames at their exact native sizes", ok)
	var was_win := get_window().size
	var was_vault := int(Game.s.vault_level)
	# landscape at UI scale 2 (one art pixel = 2 screen pixels): the fight behind the vehicle is on screen
	get_window().size = Vector2i(1280, 640)
	Game.s.vault_level = maxi(was_vault, 3)          # the desert and forest warlords need their areas open
	_no_events()
	Dev.kill_enemies()
	Dev.clear_pets()
	await wait(0.3)
	for k in ["dog", "cat", "hen"]:
		Dev.add_pet(k)
	await wait(1.5)
	var npets: int = main.vehicle.pets_root.get_children().filter(func(n): return not n.is_queued_for_deletion()).size()
	_check("creatures: the three pets roam the vehicle (%d in the save, %d on screen)" % [Game.s.pets.size(), npets],
		Game.s.pets.size() == 3 and npets == 3)
	await shot("creatures_pets_2x")
	Combat.reset_wave(40)                              # tough enough that the squad doesn't drop them before the shot
	# one queue: Combat.debug_spawn replaces whatever was queued, so three Dev.spawn_mob calls leave only the last
	var q := []
	for i in 3:
		q.append({"t": 0.2 + i * 0.4, "mob": ["rad_wolf", "spitter", "brute"][i], "lvl": Combat.enemy_level(), "no_mutate": true})
	Combat.debug_spawn(q, false)
	await wait(1.8)
	var sprites := Combat.enemies.map(func(e): return str(e.sprite))
	_check("creatures: wolf, spitter and brute spawn (%s)" % ", ".join(sprites),
		sprites.has("en_wolf") and sprites.has("en_spitter") and sprites.has("en_brute"))
	await shot("creatures_enemies_2x")
	for b in [[0, "boss_golem"], [1, "boss_scorpion"], [2, "boss_wolf"]]:
		Dev.kill_enemies()
		Dev.goto_biome(int(b[0]))
		await wait(0.5)
		Dev.spawn_boss("warlord")
		await wait(2.5)
		_check("creatures: %s is the warlord of area %d (active %s, enemies %s)" % [b[1], int(b[0]) + 1, Combat.active(),
			str(Combat.enemies.map(func(e): return str(e.sprite)))], str(Combat.current_boss().get("sprite", "")) == b[1])
		await shot("creatures_%s_2x" % b[1])
	Dev.kill_enemies()
	Dev.clear_pets()
	Dev.goto_biome(0)
	Combat.reset_wave(1)
	Game.s.vault_level = was_vault
	get_window().size = was_win
	await wait(0.6)


## MV-175: screen shake at half strength by default, tunable, off in settings, same size on screen at any zoom
func _shake_test() -> void:
	var was: bool = bool(Settings.get_value("shake"))
	Settings.set_value("shake", true)
	main._shake = 0.0
	Dev.shake_test(6.0)
	_check("shake: half strength by default (%.2f)" % main._shake, is_equal_approx(main._shake, 3.0))
	main._shake = 0.0
	Features.set_override("tune", "fx.shake", 1.0)
	main.shake(6.0)
	_check("shake: tune fx.shake 1.0 = the old strength", is_equal_approx(main._shake, 6.0))
	Features.set_override("tune", "fx.shake", null)
	main._shake = 0.0
	Settings.set_value("shake", false)
	main.shake(6.0)
	_check("shake: off in settings = no shake", main._shake == 0.0)
	Settings.set_value("shake", true)
	main.shake(6.0)
	await get_tree().process_frame
	var lim: float = ceilf(main._shake * main.view_k + 0.5)
	_check("shake: camera offset scaled to the zoom (|%.0f| <= %.0f)" % [main.camera.offset.x, lim],
		absf(main.camera.offset.x) <= lim and absf(main.camera.offset.y) <= lim)
	Settings.set_value("shake", was)
	await wait(0.6)


## visible Label / Button texts under a node that still contain Thai
func _thai_left(root: Node) -> Array:
	var out := []
	for c in root.find_children("*", "Control", true, false):
		if not (c as Control).is_visible_in_tree():
			continue
		var t := ""
		if c is Label:
			t = (c as Label).text
		elif c is Button:
			t = (c as Button).text
		t = (c as Control).atr(t)      # what is drawn: .text keeps the key, auto_translate translates the drawing
		if t != "" and RegEx.create_from_string("[\\x{0E00}-\\x{0E7F}]").search(t) != null:
			out.append(t.replace("\n", " ").left(70))
	return out


## MV-151: English through TranslationServer; Thai stays the key and the fallback
func _english_test() -> void:
	# Thai is the source: with English loaded, Thai mode must stay Thai (the fallback locale must not be "en")
	_check("english: Thai mode shows Thai", TranslationServer.get_locale() == "th" and Loc.t("ตั้งค่า") == "ตั้งค่า"
		and str(ProjectSettings.get_setting("internationalization/locale/fallback")) == "th")
	Features.set_override("features", "english", true)
	Settings.set_value("lang", "en")
	await wait(0.2)
	_check("english: locale follows the setting", TranslationServer.get_locale() == "en" and Loc.lang() == "en")
	_check("english: Loc.t translates, with context", Loc.t("ตั้งค่า") == "Settings" and Loc.t("ว่าง", "slot") == "Empty" and Loc.t("ว่าง") == "Idle")
	_check("english: format templates keep their placeholders", Loc.t("รุ่นที่ %d · Vault %d · %.1f กม.") % [3, 4, 12.5] == "Generation 3 · Vault 4 · 12.5 km")
	_check("english: untranslated text stays Thai", Loc.t("ข้อความทดสอบที่ไม่มีคำแปล") == "ข้อความทดสอบที่ไม่มีคำแปล")
	var sp = main.hud.settings_panel
	for tab in ["game", "data", "about"]:
		sp.open_tab(tab)
		await wait(0.3)
		var left := _thai_left(sp)
		for t in left:
			print("[autotest] english: Thai left in settings/%s: %s" % [tab, t])
		_check("english: settings %s tab has no Thai left (%d)" % [tab, left.size()], left.is_empty())
		await shot("english_settings_" + tab)
	sp.close()
	await wait(0.2)
	var hud_left := _thai_left(main.hud)
	for t in hud_left:
		print("[autotest] english: Thai left in the HUD: %s" % t)
	await shot("english_hud")
	Features.set_override("features", "english", false)
	await wait(0.1)
	_check("english: switch off -> Thai even with English picked", TranslationServer.get_locale() == "th" and Loc.t("ตั้งค่า") == "ตั้งค่า")
	Features.set_override("features", "english", null)
	Dev.lang_set("en")
	_check("english: GOD language button turns English on", Loc.lang() == "en" and TranslationServer.get_locale() == "en")
	Dev.lang_set("th")
	Features.set_override("features", "english", null)
	_check("english: GOD back to Thai", Loc.lang() == "th" and TranslationServer.get_locale() == "th")
	await wait(0.1)


## MV-112: one build, the environment from the host name; only production hosts reach the production project
func _env_test() -> void:
	_check("env: production host is prod", BuildInfo.env_for_host("apocarlypse-mobile-vault.vercel.app") == "prod")
	_check("env: Vercel branch URLs", BuildInfo.env_for_host("apocarlypse-mobile-vault-git-staging-maxexq.vercel.app") == "staging"
		and BuildInfo.env_for_host("apocarlypse-mobile-vault-git-uat-maxexq.vercel.app") == "uat"
		and BuildInfo.env_for_host("apocarlypse-mobile-vault-git-main-maxexq.vercel.app") == "prod")
	_check("env: PR previews and unknown hosts are dev", BuildInfo.env_for_host("apocarlypse-mobile-vault-k2j3h4-maxexq.vercel.app") == "dev"
		and BuildInfo.env_for_host("apocarlypse-mobile-vault-git-mv-112-env-maxexq.vercel.app") == "dev"
		and BuildInfo.env_for_host("evil.example.com") == "dev")
	_check("env: Cloudflare Pages branch URLs (MV-499)", BuildInfo.env_for_host("apocarlypse-mobile-vault.pages.dev") == "prod"
		and BuildInfo.env_for_host("uat.apocarlypse-mobile-vault.pages.dev") == "uat"
		and BuildInfo.env_for_host("staging.apocarlypse-mobile-vault.pages.dev") == "staging"
		and BuildInfo.env_for_host("3f2a9c1b.apocarlypse-mobile-vault.pages.dev") == "dev"
		and BuildInfo.env_for_host("mv-499-cloudflare-pages.apocarlypse-mobile-vault.pages.dev") == "dev")
	_check("env: desktop / editor (tests) is dev, on the test project", BuildInfo.env() == "dev" and BuildInfo.cloud_project() == "test")
	var both := {"projects": {"prod": {"url": "https://p.supabase.co", "anon_key": "pk"}, "test": {"url": "https://t.supabase.co", "anon_key": "tk"}}}
	_check("env: per-project config picks its section", str(Cloud.pick_config(both, "prod").url) == "https://p.supabase.co"
		and str(Cloud.pick_config(both, "test").url) == "https://t.supabase.co")
	var flat := {"url": "https://p.supabase.co", "anon_key": "pk"}
	_check("env: a flat (production) config is never used outside prod", not Cloud.pick_config(flat, "prod").is_empty()
		and Cloud.pick_config(flat, "test").is_empty() and Cloud.pick_config({"projects": {"prod": {}}}, "test").is_empty())
	_check("env: remote config file per environment", Features.remote_files("prod") == ["features.json"]
		and Features.remote_files("staging") == ["features.staging.json", "features.json"])
	_check("env: About shows the environment", BuildInfo.rows().any(func(r): return str(r[0]) == "ENV" and str(r[1]).begins_with("DEV")))
	var tag := UIKit.env_tag()
	_check("env: DEV SERVER badge outside production", tag.visible and tag.text == "DEV SERVER")
	Dev.env_preview("prod")
	UIKit.refresh_env_tag(tag)
	_check("env: no badge in production (GOD preview)", not tag.visible)
	Dev.env_preview("")
	Features.set_override("features", "env_badge", false)
	UIKit.refresh_env_tag(tag)
	_check("env: switch env_badge hides it", not tag.visible)
	Features.set_override("features", "env_badge", null)
	tag.free()
	_check("env: trace session start records it", _trace_start_env)


func _version_test() -> void:
	var v := BuildInfo.GAME_VERSION
	var p := BuildInfo.parse_version(v)
	_check("version: GAME_VERSION is semver X.Y.Z[-alpha|beta|rc.N]", RegEx.create_from_string("^\\d+\\.\\d+\\.\\d+(-(alpha|beta|rc)\\.\\d+)?$").search(v) != null)
	_check("version: parse 4.7.0-beta.2", BuildInfo.parse_version("v4.7.0-beta.2") == {"major": 4, "minor": 7, "patch": 0, "pre": ["beta", "2"]})
	_check("version: short forms fill zeros", BuildInfo.ver_cmp("4.6", "4.6.0") == 0 and BuildInfo.ver_cmp("4.3", v) < 0)
	var order := ["4.6", "4.7.0-alpha.1", "4.7.0-alpha.2", "4.7.0-alpha.10", "4.7.0-beta.1", "4.7.0-rc.1", "4.7.0", "4.7.1", "4.10.0", "5.0.0-alpha.1"]
	var sorted_ok := true
	for i in order.size() - 1:
		sorted_ok = sorted_ok and BuildInfo.ver_cmp(order[i], order[i + 1]) < 0 and BuildInfo.ver_cmp(order[i + 1], order[i]) > 0
	_check("version: semver precedence (pre-release < release, numbers as numbers)", sorted_ok)
	_check("version: channel from the pre-release tag", BuildInfo.release_channel("4.7.0-alpha.1") == "alpha" and BuildInfo.release_channel("4.8.0-beta.3") == "beta"
		and BuildInfo.release_channel("4.8.0-rc.1") == "rc" and BuildInfo.release_channel("4.8.0") == "stable")
	_check("version: current channel %s" % BuildInfo.release_channel(), BuildInfo.release_channel() == ("stable" if p.pre.is_empty() else str(p.pre[0])))
	_check("version: About rows show the channel", BuildInfo.as_text().contains("CHANNEL: ") and BuildInfo.as_text().contains("BUILD: "))
	# the remote features.json version gate uses the same compare
	_check("version: remote min_game 4.3 accepted", Features._accepts({"min_game": "4.3"}))
	_check("version: remote for the stable release refused by its pre-release", Features._accepts({"min_game": "%d.%d.%d" % [p.major, p.minor, p.patch]}) == p.pre.is_empty())
	_check("version: remote max_game below us refused", not Features._accepts({"max_game": "4.6"}))
	# title screen badge: preview every channel through GOD, then the switch hides it
	Features.clear_overrides()
	var tag: Label = main.hud.title_screen._channel
	for ch in ["alpha", "beta", "rc"]:
		Dev.channel_preview(ch)
		_check("version: %s badge on the title" % ch, tag.visible and tag.text.begins_with(str(BuildInfo.CHANNELS[ch][0]) + " TEST"))
	Dev.channel_preview("stable")
	_check("version: no badge on a stable release", not tag.visible)
	Dev.channel_preview("alpha")
	Dev.feature_set("channel_badge", false)
	_check("version: channel_badge switch off hides it", not tag.visible)
	Features.clear_overrides()
	Dev.channel_preview("nope")
	_check("version: unknown preview falls back to the real channel", BuildInfo.channel_preview == "" and tag.visible == (BuildInfo.channel_badge() != ""))
	# GOD system tab: preview row
	var god = main.hud.panels.god
	main.hud.open_panel("god")
	god.tab = "sys"
	god.refresh()
	await wait(0.25)
	_check("version: GOD system tab has the channel preview row", _find_text(god, "ดูป้ายช่อง") and _find_text(god, "CHANNEL: "))
	god.close()
	# Settings > About: badge under the logo
	Dev.channel_preview("beta")
	main.hud.open_settings("about")
	await wait(0.4)
	var about_tag = main.hud.settings_panel.find_child("ChannelTag", true, false)
	_check("version: About shows the badge", about_tag is Label and about_tag.visible and about_tag.text.begins_with("BETA TEST"))
	await shot("about_channel_beta")
	main.hud.settings_panel.close()
	Dev.channel_preview("")
	# release tooling + changelog
	var log := FileAccess.get_file_as_string("res://CHANGELOG.md")
	_check("version: CHANGELOG.md has a section for %s" % v, log.contains("## [%s]" % v) and log.contains("## [Unreleased]"))
	_check("version: release workflow + tool present", FileAccess.file_exists("res://.github/workflows/release.yml") and FileAccess.file_exists("res://tools/release.py"))


## game modes: migration, the New Game picker, peaceful toll, multipliers, mutators, GOD switch, next generation
func _modes_test() -> void:
	Features.clear_overrides()
	Features.layers.remote = {}
	# a save from before game modes is a standard run
	Game.s.erase("mode")
	Game._migrate()
	Modes.apply()
	_check("modes: old save migrates to standard / normal", Modes.id() == "standard" and Modes.diff() == "normal" and Modes.mutators().is_empty())
	var all_one := true
	for k in Modes.MUL_KEYS:
		all_one = all_one and Modes.mul(k) == 1.0
	_check("modes: standard / normal changes no number", all_one and Modes.legacy_mult() == 1.0 and Features.layers.mode.get("features", {}).is_empty())
	_check("modes: make() drops unknown ids and combat mutators in peaceful",
		Modes.make("nope", "nope", ["horde", "fuel_scarce", "made_up"]) == {"id": "standard", "diff": "normal", "mut": ["fuel_scarce", "horde"]}
		and Modes.make("peaceful", "hard", ["horde", "glass_cannon", "lean_rations"]).mut == ["lean_rations"])
	# other rules on a vehicle: event vehicles / the balance bot start like this (players have no picker any more)
	Modes.pending = {"id": "peaceful", "diff": "hard", "mut": ["fuel_scarce", "horde"]}
	main._on_start(true)
	await wait(0.5)
	Tutorial.skip()
	_check("modes: pending rules start a run, cleaned (no combat mutator in peaceful)", Modes.id() == "peaceful" and Modes.diff() == "hard" and Modes.mutators() == ["fuel_scarce"]
		and Modes.pending.is_empty() and float(Game.s.mode.get("started_at", 0.0)) > 0.0)
	_check("modes: peaceful switches raids off through the mode layer", not Features.on("raids") and Features.source("features", "raids") == "mode")
	_check("modes: peaceful x hard x fuel = research x0.84", is_equal_approx(Modes.legacy_mult(), 0.5 * 1.4 * 1.2) and not Modes.ranked())
	# fuel mutator halves every gain, not spending
	Game.s.res.fuel = 10.0
	Game._add_res("fuel", 10.0)
	Game._add_res("fuel", -4.0)
	_check("modes: fuel_scarce halves fuel gains only", is_equal_approx(float(Game.s.res.fuel), 11.0))
	# peaceful checkpoint: no warlord, a scrap toll instead
	var need: int = int(Data.biome(int(Game.s.biome) + 1).req)
	Game.s.vault_level = maxi(int(Game.s.vault_level), need)
	Game.s.km = Game.biome_end_km()
	Game.s.res.scrap = float(Modes.toll()) - 1.0
	Modes.tick(0.0, false)
	_check("modes: peaceful checkpoint waits for the toll", Game.at_checkpoint() and Game.blocked_reason().contains("ค่าผ่านทาง") and not Combat.warlord_due())
	await shot("mode_peaceful_toll")
	Game.s.res.scrap = float(Modes.toll()) + 10.0
	var toll := Modes.toll()
	Modes.tick(0.0, false)
	var sc0 := float(Game.s.res.scrap)
	Modes.tick(60.0, false)
	_check("modes: peaceful squad scavenges cap / 30 per minute", Modes.salvage_pm() > 0.0 and is_equal_approx(float(Game.s.res.scrap) - sc0, Game.cap("scrap") / Modes.SALVAGE_MIN))
	Game.s.res.scrap = sc0
	_check("modes: toll paid opens the checkpoint", Combat.boss_beaten(int(Game.s.biome)) and not Game.at_checkpoint() and is_equal_approx(float(Game.s.res.scrap), 10.0) and toll > 0)
	# difficulty + mutators through GOD (marks the save)
	Dev.mode_set("standard", "hard", "fuel_scarce")
	_check("modes: GOD switch to standard / hard brings raids back", Modes.id() == "standard" and Features.on("raids") and Modes.mutators().is_empty() and not Modes.ranked())
	var q := {"mob": Combat.BIOME_MOBS.industrial[0], "lvl": 5, "no_mutate": true}
	Combat._spawn(q)
	var hard_hp := float(Combat.enemies[-1].max)
	var hard_dmg := float(Combat.enemies[-1].dmg)
	Dev.mode_set("", "normal")
	Combat._spawn(q)
	var norm_hp := float(Combat.enemies[-1].max)
	var norm_dmg := float(Combat.enemies[-1].dmg)
	Combat._clear_enemies()
	_check("modes: hard = enemy HP x1.35, damage x1.25", is_equal_approx(hard_hp, norm_hp * 1.35) and is_equal_approx(hard_dmg, norm_dmg * 1.25))
	var d: Dictionary = Game.s.dwellers[0]
	var st0 := Combat.hero_stats(d, 1)
	Dev.mode_set("", "", "glass_cannon")
	var st1 := Combat.hero_stats(d, 1)
	_check("modes: glass cannon = squad damage x2, HP x0.5", is_equal_approx(float(st1.dmg), float(st0.dmg) * 2.0) and is_equal_approx(float(st1.hp), float(st0.hp) * 0.5))
	Dev.mode_set("", "nightmare", "lean_rations")
	_check("modes: multipliers stack (nightmare x lean rations)", is_equal_approx(Modes.mul("eat"), 1.3 * 1.4) and Modes.mul("offline") == 0.5
		and is_equal_approx(Modes.legacy_mult(), 2.0 * (1.0 + 0.15 + 0.15)))
	Threat._set_threat(0.0)
	var r_night := Threat.rate_pm()
	Dev.mode_set("", "normal", "glass_cannon")
	Dev.mode_set("", "", "lean_rations")
	var r_norm := Threat.rate_pm()
	_check("modes: nightmare threat builds x1.5", r_norm > 0.0 and is_equal_approx(r_night, r_norm * 1.5))
	Dev.mode_set("", "", "lone_road")
	_check("modes: lone road switches expeditions / encounters / strangers off", not Features.on("expeditions") and not Features.on("encounters") and not Features.on("strangers"))
	Dev.feature_set("expeditions", true)
	_check("modes: a tester override still beats the mode", Features.on("expeditions") and Features.source("features", "expeditions") == "dev")
	Dev.feature_set("expeditions", null)
	# UI: GOD system tab and the settings row
	main.hud.open_panel("god")
	main.hud.panels.god.tab = "sys"
	main.hud.panels.god.refresh()
	await wait(0.4)
	await shot("god_sys_modes")
	main.hud.panels.god.close()
	main.hud.open_settings("game")
	await wait(0.4)
	_check("modes: settings shows the difficulty row", main.hud.settings_panel.is_open)
	await shot("settings_difficulty_row")
	main.hud.settings_panel.close()
	# the next generation is the account's main vehicle again: standard at the account's difficulty
	Account.a.settings.diff = "hard"
	Meta.next_generation([int(Game.s.dwellers[0].id)])
	await wait(0.5)
	_check("modes: next generation = standard at the account difficulty", Modes.id() == "standard" and Modes.diff() == "hard" and Modes.mutators().is_empty() and Features.on("expeditions"))
	Account.set_diff("normal")


## Thai wording (MV-93, docs/glossary_th.md): names players pick between are unique, the player is
## never called "Overseer" (the villain AI), and event buttons carry no English inside the Thai label
func _thai_terms_test() -> void:
	var names := {}
	var clash := []
	var sources := [Crew.TRAITS.values(), Skills.NODES.values(), Combat.ROLES]
	for list in sources:
		for e in list:
			for nm in [str(e.th), "en:" + str(e.en)]:
				if names.has(nm):
					clash.append(nm)
				names[nm] = true
	for r in Combat.ROLES:
		if names.has(str(r.skill)):
			clash.append(str(r.skill))
	_check("thai: trait / skill / role names are unique in Thai and English %s" % str(clash), clash.is_empty())
	var british := []
	for v in Data.VEHICLES.values() + Meta.PERKS.values():
		if str(v.get("en", "")).contains("ARMOUR"):
			british.append(v.en)
	_check("thai: English labels use one spelling (ARMORED) %s" % str(british), british.is_empty())
	var overseer := Tutorial.STEPS.filter(func(st): return str(st.get("text", "")).contains("Overseer"))
	_check("thai: tutorial never calls the player Overseer", overseer.is_empty())
	var mixed := []
	for id in Data.EVENTS:
		for ch in Data.EVENTS[id].choices:
			if str(ch.th).contains(" / ") or (str(ch.en) != "" and str(ch.th).contains(str(ch.en))):
				mixed.append(id)
	_check("thai: road event buttons are Thai only %s" % str(mixed), mixed.is_empty())
	var biomes := Data.BIOMES.map(func(b): return str(b.th))
	_check("thai: biome names match the logbook", biomes.has("ทะเลทรายแก้ว") and biomes.has("ทางหลวงน้ำแข็ง") and biomes.has("ซากนิคมอุตสาหกรรม"))
	# outcome wording follows the choice: no "survived" on a trade, no thankful survivor for a dog
	var generic := []
	for id in Data.EVENTS:
		for ch in Data.EVENTS[id].choices:
			if str(EventPopup.stamp_text(ch, true)[0]) == "DONE":
				generic.append("%s/%s" % [id, ch.action])
	_check("thai: every road event choice has its own outcome stamp %s" % str(generic), generic.is_empty())
	_check("thai: trade stamp is a deal, failed check is a miss", EventPopup.stamp_text({"action": "trade"}, true)[1] == "ตกลงกันได้"
		and EventPopup.stamp_text({"action": "check"}, false)[0] == "FAILED")
	Game.s.res.food = maxf(float(Game.s.res.food), 50.0)
	var dog := Game.resolve_event("stray_dog", 1, [])
	_check("thai: feeding the dog reads like a dog, not a survivor", dog.ok and not str(dog.text).contains("ผู้รอดชีวิต")
		and EventPopup.stamp_text(Data.EVENTS.stray_dog.choices[1], true)[0] == "GOOD BOY")


## title screen: the backdrop van drives (wheels turn, engine rumbles) and the menu window stays on screen
func _title_backdrop_test() -> void:
	var v: Node = main.vehicle
	var amb_rolls: bool = v.v2 and (not v.amb_on or v.amb.tyres.size() > 0)     # MV-726: the ambulance's own tyres
	_check("title: van wheels turn (world v2 ambulance: its own rolling tyres)", amb_rolls or (v.wheels.size() > 0 and v.wheels[0].is_playing()))
	# Half-pixel rumble randomly skips beats; test motion with a deterministic whole-pixel amplitude.
	# _engine_shake_test separately checks the default half strength and its distribution.
	var rumble_override = Features.layers.dev.get("tune", {}).get("fx.engine_shake")
	Features.set_override("tune", "fx.engine_shake", 1.0)
	var ys := {}
	for i in 30:
		await get_tree().process_frame
		ys[v.body.position.y] = true
	_check("title: engine rumble moves the body", ys.size() >= 2)
	Features.set_override("tune", "fx.engine_shake", rumble_override)
	var p: Control = main.hud.title_screen._panel
	var vp: Rect2 = main.hud.title_screen.get_viewport_rect()
	_check("title: menu window inside the screen", vp.encloses(p.get_rect()))
	main.hud.title_screen._account_btn.visible = true
	main.hud.title_screen._account_btn.text = "Guest · ล็อกอินด้วย Gmail เพื่อเล่นต่อข้ามเครื่องได้ทุกที่"
	await wait(0.2)
	_check("title: window re-fits after it grows", vp.encloses(p.get_rect()))
	main.hud.title_screen._refresh_account()


# ------------------------------------------------------------------ room ambience (MV-167)
## lamp light pools + micro animation: every room type has moving parts, the layer hides in a blackout,
## on building sites and wide rooms, follows its Features switch, and the GOD flicker reaches every lamp
## MV-176: the vehicle body rumble / road bumps at half strength by default, tunable, off in settings
func _engine_shake_test() -> void:
	var was: bool = bool(Settings.get_value("car_shake"))
	Settings.set_value("car_shake", true)
	Features.set_override("tune", "fx.engine_shake", null)
	_check("engine shake: half strength by default (%.2f)" % Vehicle.shake_scale(), is_equal_approx(Vehicle.shake_scale(), 0.5))
	Dev.engine_shake(1.0)
	_check("engine shake: tune fx.engine_shake 1.0 = the old strength", is_equal_approx(Vehicle.shake_scale(), 1.0))
	Dev.engine_shake(-1.0)
	_check("engine shake: Dev reset clears the override", Features.source("tune", "fx.engine_shake") != "dev")
	# a half pixel on the 1 px grid = a whole pixel half of the time
	var sum := 0.0
	for i in 4000:
		sum += Vehicle.px_amp(0.5)
	_check("engine shake: 0.5 px = 1 px half the time (avg %.3f)" % (sum / 4000.0), absf(sum / 4000.0 - 0.5) < 0.05)
	_check("engine shake: whole pixels stay whole", Vehicle.px_amp(1.0) == 1.0 and Vehicle.px_amp(2.0) == 2.0 and Vehicle.px_amp(0.0) == 0.0)
	Settings.set_value("car_shake", false)
	_check("engine shake: off in settings = 0", Vehicle.shake_scale() == 0.0)
	await wait(0.4)
	var moved := false
	for i in 40:
		await get_tree().process_frame
		moved = moved or main.vehicle.body.position.y != 0.0
	_check("engine shake: the body stays still when off in settings", not moved)
	Settings.set_value("car_shake", was)
	await wait(0.3)


## MV-170: 20 named crew: atlas regions + palette-clean frames, gated recruit path, save/load, rooms, GOD preview
func _icon_art_test() -> void:
	var names: Array[String] = []
	var sizes_ok := true
	for key in Atlas.regions:
		if str(key).begins_with("ic_"):
			var id := str(key).trim_prefix("ic_")
			names.append(id)
			var texture := Atlas.icon(id)
			sizes_ok = sizes_ok and texture.get_width() == 16 and texture.get_height() == 16
	_check("icons: all 92 native atlas regions remain 16x16", names.size() == 92 and sizes_ok)
	main.hud.open_panel("inventory")
	await wait(0.3)
	await shot("icons_inventory")
	main.hud.panels.inventory.close()
	await shot("icons_hud")


## MV-787: run mode P1 (switch run_mode): seeded node map, patients / TRIAGE-9 / treatment, raid + boss, bot balance,
## the screen from the title button and GOD MODE
func _run_mode_test() -> void:
	_no_events()
	var ts = main.hud.title_screen
	Features.set_override("features", "run_mode", false)
	main.hud.open_run(1)
	_check("run mode: switch off = no title button, open_run does nothing", not ts._run_btn.visible and not main.hud.run_panel.is_open)
	Features.set_override("features", "run_mode", true)
	_check("run mode: switch on = title button", ts._run_btn.visible)
	# map
	var a := RunSim.new(7)
	var b := RunSim.new(7)
	var ta := []
	var tb := []
	for id in a.nodes:
		ta.append(a.nodes[id].type)
	for id in b.nodes:
		tb.append(b.nodes[id].type)
	_check("run mode: a seed replays the same map", ta == tb and a.layers.size() == RunSim.LAYERS)
	for s in range(1, 31):
		var r := RunSim.new(s)
		var ok: bool = r.layers[0].size() == 1 and r.layers[0][0].type == "start" and r.layers[RunSim.LAYERS - 1].size() == 1 \
			and r.layers[RunSim.LAYERS - 1][0].type == "boss"
		_fold("run mode: map starts at one start node and ends at one boss", ok, "seed %d" % s)
		var reach := {}
		for id in r.nodes:
			for to in r.nodes[id].next:
				reach[int(to)] = true
				_fold("run mode: roads only go one layer forward", int(r.node(int(to)).layer) == int(r.nodes[id].layer) + 1, "seed %d" % s)
		var orphan := 0
		for id in r.nodes:
			if int(r.nodes[id].layer) > 0 and not reach.has(int(id)):
				orphan += 1
			if int(r.nodes[id].layer) < RunSim.LAYERS - 1 and (r.nodes[id].next as Array).is_empty():
				orphan += 1
		_fold("run mode: every node is reachable and leads on", orphan == 0, "seed %d" % s)
		_fold("run mode: a hospital right before the boss and one in the middle", r.layers[RunSim.LAYERS - 2].any(func(n): return n.type == "hospital")
			and (r.layers[4] + r.layers[5]).any(func(n): return n.type == "hospital"), "seed %d" % s)
	_fold_flush()
	# patients + TRIAGE-9
	var r := RunSim.new(11)
	r.phase = "node"
	r.offer = [r._new_patient(), r._new_patient(), r._new_patient()]
	r.offer[0].sev = 2
	r.offer[1].sev = 0
	r.offer[1].cond = "trauma"
	r.offer[2].sev = 1
	_check("run mode: TRIAGE-9 picks the best expected lives per supply (stable trauma, bandages aboard)", r.t9_pick() == int(r.offer[1].pid))
	var worst := int(r.offer[0].pid)
	var t0 := r.triage
	var c0 := r.conscience
	r.take(r.t9_pick())
	_check("run mode: following TRIAGE-9 counts as triage, not conscience", r.triage == t0 + 1 and r.conscience == c0)
	r.take(worst)
	_check("run mode: going against it moves Ren's conscience", r.conscience == c0 + 1)
	_check("run mode: beds = 1 + medical level (L1 = 2), a full ambulance takes nobody", r.beds() == 2 and r.free_beds() == 0 and not r.take(int(r.offer[0].pid)))
	_check("run mode: TRIAGE-9 would leave the critical one when full", r.t9_drop() == worst)
	# treatment
	var p := r.patient(int(r.patients[0].pid))
	var band := int(r.res.bandage)
	_check("run mode: treating uses the condition's supply", r.treat(int(p.pid)) and int(r.res.bandage) == band - 1 and p.treating)
	var crit := r.patient(worst)
	crit.cond = "trauma"
	crit.timer = 3.0
	crit.treating = false
	r.res.bandage = 0
	_check("run mode: no supply = cannot treat", not r.can_treat(crit))
	r.phase = "drive"
	r.target = int(r.layers[1][0].id)
	r.drive_t = 0.0
	r.tick(5.0)
	_check("run mode: a critical patient left untreated dies on the road", r.patient(worst).is_empty() and r.lost == 1)
	r.tick(RunSim.CONDS.trauma.treat)
	_check("run mode: treatment finishes while driving -> healed", r.patient(int(p.pid)).get("healed", false))
	r.tick(100.0)
	_check("run mode: the drive ends at the chosen node", r.phase == "node" and r.cur == int(r.layers[1][0].id))
	var fe := r._new_patient()
	fe.cond = "fever"
	fe.real = "radiation"
	r.patients.append(fe)
	_check("run mode: fever has no treatment until diagnosed", not r.can_treat(fe))
	r.diagnose(int(fe.pid))
	_check("run mode: diagnosis reveals the real cause", fe.cond == "radiation" and fe.known)
	# hospital
	r.nodes[r.cur].type = "hospital"
	var lv := r.lives
	_check("run mode: hospital takes the healed (+1 life each)", r.deliver() == 1 and r.lives == lv + 1)
	# raid + boss
	r.nodes[r.cur].type = "raid"
	r.node_done = false
	var hull := int(r.res.hull)
	var scrap := int(r.res.scrap)
	_check("run mode: fighting a raid costs hull, pays scrap", r.fight() and int(r.res.hull) < hull and int(r.res.scrap) > scrap and r.can_leave())
	var m0 := int(RunSim.meta().get("runs", 0))
	r.nodes[r.cur].type = "boss"
	r.node_done = false
	r.boss_hp = 100.0
	r.res.hull = 100
	var rounds := 0
	while not r.over and rounds < 50:
		r.boss_round()
		rounds += 1
	_check("run mode: the boss falls in a few rounds at full hull -> won, alive patients count", r.won and r.phase == "end" and rounds <= 12)
	_check("run mode: the finished run is added to Game.s.run_meta", int(RunSim.meta().get("runs", 0)) == m0 + 1)
	var dead := RunSim.new(3)
	dead.phase = "node"
	dead.nodes[dead.cur].type = "raid"
	dead.res.hull = 2
	dead.fight()
	_check("run mode: hull 0 ends the run as lost", dead.over and not dead.won and int(dead.res.hull) == 0)
	# bot balance
	var m1 := int(RunSim.meta().get("runs", 0))
	var bal := Dev.run_mode_balance(20)
	_check("run mode: GOD balance sims are not added to the player's totals", int(RunSim.meta().get("runs", 0)) == m1)
	print("[autotest] run mode balance: %s" % str(bal))
	_check("run mode: the bot finishes every run and wins some, not all (%d/20)" % int(bal.wins), int(bal.wins) >= 8 and int(bal.wins) <= 19)
	# screen
	main.hud.open_run(5)
	await wait(0.3)
	var rp = main.hud.run_panel
	_check("run mode: the screen opens on the map with one button per road", rp.is_open and rp.visible and rp.run.phase == "map"
		and _buttons_in(rp._actions).size() == rp.run.choices().size())
	await shot("run_map")
	_buttons_in(rp._actions)[0].pressed.emit()
	await wait(0.1)
	_check("run mode: a road button starts the drive", rp.run.phase == "drive")
	rp.fast = true
	await wait(0.5)
	await shot("run_drive")
	rp.run.tick(100.0)
	await wait(0.2)
	_check("run mode: arriving shows the stop", rp.run.phase == "node")
	await shot("run_node_" + str(rp.run.node(rp.run.cur).type))
	Dev.run_mode_autoplay(0)
	await wait(0.3)
	_check("run mode: GOD autoplay plays to the end screen", rp.run.over and rp.run.phase == "end")
	await shot("run_end")
	rp.close()
	await wait(0.1)
	_check("run mode: closing hides the screen", not rp.visible and not rp.is_open)
	# in-game entry: a reload resumes the save past the title screen, so settings carries the button too
	var sp = main.hud.settings_panel
	sp.open_tab("game")
	await wait(0.1)
	var entry = null
	for btn in _buttons_in(sp):
		if (btn as Button).text.contains("โหมดรถพยาบาล"):
			entry = btn
	_check("run mode: settings has the run button while in game", entry != null)
	if entry:
		entry.pressed.emit()
		await wait(0.2)
	_check("run mode: settings button opens the run and closes settings", rp.is_open and not sp.is_open)
	rp.close()
	await wait(0.1)
	_check("run mode: branch previews (env dev) read features.dev.json with the switch on",
		Features.remote_files("dev")[0] == "features.dev.json" and FileAccess.file_exists("res://web/features.dev.json")
		and bool(JSON.parse_string(FileAccess.get_file_as_string("res://web/features.dev.json")).features.get("run_mode", false)))
	Features.set_override("features", "run_mode", null)


func _buttons_in(n: Node) -> Array:
	var out := []
	for c in n.get_children():
		if c is Button and not (c as Button).disabled:
			out.append(c)
		out.append_array(_buttons_in(c))
	return out


## MV-778: every crew member is a fixed lore character (switch lore_crew)
func _lore_crew_test() -> void:
	Features.set_override("features", "lore_crew", true)
	Dev.lore_ren_start(-1)
	Game.setup_default_state()
	_no_events()
	var names := []
	for d in Game.s.dwellers:
		names.append(str(d.name))
	var want := []
	for k in ["loader", "gunner", "cab", "kitchen", "water"]:
		want.append(LoreCrew.name_of(LoreCrew.START[k]))
	want.append(LoreCrew.name_of("ren"))      # lore_crew.ren_start 1 (default): Ren is the 6th, in the cab
	_check("lore crew: new game = Fah, Tham, Bit, Auntie Wan, Clara + Dr. Ren %s" % str(names), names == want)
	var bit: Dictionary = Game.s.dwellers.filter(func(d): return str(d.get("lore", "")) == "bit")[0]
	_check("lore crew: Bit is the builder in the cab", Crew.is_builder(bit) and int(bit.room) == Data.CAB_SLOT)
	var ren: Dictionary = Game.s.dwellers.filter(func(d): return str(d.get("lore", "")) == "ren")[0]
	_check("lore crew: Dr. Ren drives his ambulance (cab)", int(ren.room) == Data.CAB_SLOT)
	var fah: Dictionary = Game.s.dwellers.filter(func(d): return str(d.get("lore", "")) == "fah")[0]
	var tham: Dictionary = Game.s.dwellers.filter(func(d): return str(d.get("lore", "")) == "tham")[0]
	_check("lore crew: Fah + Tham are the starting squad", (Game.s.squad as Array).has(int(fah.id)) and (Game.s.squad as Array).has(int(tham.id)))
	_check("lore crew: starting stats = the old five slots (Fah STR 7 lvl 3)", int(fah.str) == 7 and int(fah.lvl) == 3)
	for d in Game.s.dwellers:
		var k := str(d.lore)
		_fold("lore crew: start crew have their lore traits + face", d.traits == Crew.FIXED[k] and V3Art.crew_for(d) == k, k)
	_fold_flush()
	# recruits: the rest of the cast in story order, never twice, then nobody
	var got := []
	for i in 20:
		var d := Game.recruit_random()
		if d.is_empty():
			break
		got.append(str(d.lore))
	var order := []
	for id in LoreCrew.ORDER:
		if not LoreCrew.START.values().has(id) and id != "ren":
			order.append(id)
	_check("lore crew: recruits come in story order %s" % str(got), got == order)
	_check("lore crew: a full cast = no recruit (cast)", Game.offer_recruit("radio", 1000.0).is_empty() and Game.recruit_fail == "cast"
		and Game.recruit_fail_text().contains("ครบ"))
	_check("lore crew: nobody waits at the door with the cast on", Inspection.queue().is_empty())
	var ids := {}
	for d in Game.s.dwellers:
		ids[str(d.lore)] = int(ids.get(str(d.lore), 0)) + 1
	_check("lore crew: every character once (%d aboard)" % Game.s.dwellers.size(), ids.size() == Game.s.dwellers.size() and ids.size() == LoreCrew.CAST.size())
	for id in LoreCrew.CAST:
		var d := {"id": 1, "name": LoreCrew.name_of(id), "lore": id, "variant": LoreCrew.CAST[id].variant}
		_fold("lore crew: every character has a bio, lines, traits, v3 sheet + portrait", Lore.bio(d).role != "" and str(Lore.bio(d).text).length() > 40
			and (Lore.LINES_PERSONAL.has(id) or id == "clara") and Crew.FIXED.has(id) and V3Art.crew_for(d) == id
			and V3Art.crew_ids().has(id) and V3Art.portrait_tex(id) != null and Atlas.has(str(LoreCrew.CAST[id].variant)), id)
	_fold_flush()
	# the fallen come back only when everybody else is aboard
	var sorn: Dictionary = Game.s.dwellers.filter(func(d): return str(d.get("lore", "")) == "sorn")[0]
	var krai: Dictionary = Game.s.dwellers.filter(func(d): return str(d.get("lore", "")) == "krai")[0]
	Crew.kill(sorn, "ทดสอบระบบ")
	Game.s.dwellers.erase(krai)
	_check("lore crew: the living go first, the fallen last", LoreCrew.next_id() == "krai")
	Game.s.dwellers.append(krai)
	_check("lore crew: a fallen character returns when nobody else is left", LoreCrew.next_id() == "sorn")
	# Ren at the start: 0 = guide only, 1 = sixth crew member, 2 = in Clara's slot (Clara joins first)
	Dev.lore_ren_start(0)
	Game.setup_default_state()
	_check("lore crew: ren_start 0 = Ren is the guide, never a crew body", Game.s.dwellers.size() == 5 and not LoreCrew.aboard().has("ren")
		and not LoreCrew.ORDER.filter(func(i): return LoreCrew.is_cast(i)).has("ren"))
	Dev.lore_ren_start(1)
	Game.setup_default_state()
	_check("lore crew: ren_start 1 = Ren aboard as the 6th", Game.s.dwellers.size() == 6 and str(Game.s.dwellers[-1].lore) == "ren")
	Dev.lore_ren_start(2)
	Game.setup_default_state()
	var water: Array = Game.s.dwellers.filter(func(d): return str(d.lore) == "ren")
	_check("lore crew: ren_start 2 = Ren in Clara's slot, Clara joins first", Game.s.dwellers.size() == 5 and water.size() == 1
		and int(water[0].room) == Game._water_slot() and LoreCrew.next_id() == "clara")
	Dev.lore_ren_start(-1)
	# old saves: the old crew + random recruits become the cast once; stats, level and gear stay theirs
	Features.set_override("features", "lore_crew", false)
	Game.setup_default_state()
	_no_events()
	for i in 4:
		Game.recruit_random()
	var mark: Dictionary = Game.s.dwellers.filter(func(d): return str(d.get("lore", "")) == "mark")[0]
	var mark_gear: Dictionary = (mark.gear as Dictionary).duplicate()
	_check("lore crew: switch off = the old crew and random recruits", str(mark.name) == "จ่ามาร์ค" and LoreCrew.aboard().size() == 1)
	Features.set_override("features", "lore_crew", true)
	Game.s.erase("lore_crew")
	var n := LoreCrew.migrate()
	_check("lore crew: migrate renames the crew (%d)" % n, n == 8 and str(mark.name) == LoreCrew.name_of("fah") and int(mark.str) == 7
		and (mark.gear as Dictionary).size() == mark_gear.size() and V3Art.crew_for(mark) == "fah")
	_check("lore crew: migrate keeps one character per person", LoreCrew.aboard().size() == Game.s.dwellers.size())
	_check("lore crew: migrate runs once per save", LoreCrew.migrate() == 0 and int(Game.s.lore_crew) == 1)
	# GOD
	var before: int = Game.s.dwellers.size()
	var k := Dev.spawn_lore("pim")
	_check("lore crew: GOD boards a character directly", Game.s.dwellers.size() == before + 1 and str(k.name) == LoreCrew.name_of("pim"))
	_check("lore crew: GOD rename runs again", Dev.lore_migrate() >= 0)
	Features.set_override("features", "lore_crew", null)
	Game.setup_default_state()
	_no_events()



func _crew_roster_test() -> void:
	get_window().size = Vector2i(1280, 640)
	var ids: Array = Data.CREW_ROSTER.keys()
	var regs_ok := ids.size() == 20
	for id in ids:
		var r: Array = Atlas.regions.get("dw_crew_" + str(id), [])
		var p: Array = Atlas.regions.get("pt_dw_crew_" + str(id), [])
		regs_ok = regs_ok and r.size() == 4 and int(r[2]) == 280 and int(r[3]) == 20 and p.size() == 4 and int(p[2]) == 20 \
			and int(p[3]) == 20 and Atlas.dweller_variants.has("dw_crew_" + str(id))
	_check("crew roster: 20 strips 280x20 + 20 portraits 20x20 in the atlas", regs_ok)
	# every one of the 20 cells is drawn, alpha is binary, and standing poses keep the feet on the same baseline
	var img: Image = Atlas.sheet.get_image()
	if img.is_compressed():
		img.decompress()
	var empty := []
	var soft := []
	var off_floor := []
	var standing := [0, 1, 2, 3, 4, 5, 7, 8, 11, 12, 15, 16, 17, 18, 19]
	for id in ids:
		var r: Array = Atlas.regions["dw_crew_" + str(id)]
		for f in 20:
			var bottom := -1
			for y in 20:
				for x in 14:
					var a := img.get_pixel(int(r[0]) + f * 14 + x, int(r[1]) + y).a
					if a > 0.0:
						bottom = y
					if a > 0.0 and a < 1.0:
						soft.append("%s:%d" % [id, f])
			if bottom < 0:
				empty.append("%s:%d" % [id, f])
			elif f in standing and bottom != 19:
				off_floor.append("%s:%d" % [id, f])
	_check("crew roster: all 400 frames drawn %s" % str(empty.slice(0, 4)), empty.is_empty())
	_check("crew roster: binary alpha %s" % str(soft.slice(0, 4)), soft.is_empty())
	_check("crew roster: standing frames end on the actor baseline %s" % str(off_floor.slice(0, 4)), off_floor.is_empty())
	var sf := Atlas.dweller_frames("dw_crew_max")
	_check("crew roster: loader contract (hammer 3 + carry 2 frames, 14x20)", sf.get_frame_count("hammer") == 3 and sf.get_frame_count("carry") == 2
		and sf.get_frame_count("walk") == 4 and sf.get_frame_texture("idle", 0).get_size() == Vector2(14, 20))
	# recruit path: switch on + chance 1 -> named crew (never twice), switch off -> the old outfit x hair path
	Game.setup_default_state()
	_no_events()
	Features.set_override("features", "crew_roster_20", true)
	Dev.roster_chance(1.0)
	var named := 0
	var seen := {}
	var dup := false
	for i in 30:
		var d := Game.recruit_random()
		if Crew.is_roster(str(d.variant)):
			named += 1
			dup = dup or seen.has(d.variant)
			seen[d.variant] = true
			if str(d.name) != str(Data.CREW_ROSTER[str(d.variant).trim_prefix("dw_crew_")].name):
				dup = true
		elif str(d.role) != "builder" and named < Data.CREW_ROSTER.size():
			dup = true
	_check("crew roster: chance 1 = every non-builder recruit is named until all 20 are aboard (%d)" % named, named >= 12 and not dup)
	_check("crew roster: named recruits keep the professions (role/bio)", Lore.bio(Game.s.dwellers[-1]).role != "")
	Features.set_override("features", "crew_roster_20", false)
	var leaked := 0
	for i in 20:
		if Crew.is_roster(str(Game.recruit_random().variant)):
			leaked += 1
	_check("crew roster: switch off = old recruit path", leaked == 0)
	Dev.roster_chance(0.0)
	Features.set_override("features", "crew_roster_20", true)
	leaked = 0
	for i in 10:
		if Crew.is_roster(str(Game.recruit_random().variant)):
			leaked += 1
	_check("crew roster: tune crew.roster_chance 0 = none", leaked == 0)
	Dev.roster_chance(-1.0)
	_check("crew roster: tune back to the code default", is_equal_approx(Features.num("crew.roster_chance", Crew.ROSTER_CHANCE), Crew.ROSTER_CHANCE))
	# GOD: board every one directly, they survive a save/load with the switch off and still render
	Game.setup_default_state()
	_no_events()
	Dev.spawn_roster_all()
	var on_board: Array = Game.s.dwellers.filter(func(d): return Crew.is_roster(str(d.variant)))
	_check("crew roster: GOD boards all 20", on_board.size() == 20)
	var mae: Dictionary = on_board.filter(func(d): return str(d.variant) == "dw_crew_mae")[0]
	Dev.toggle_builder(mae)
	Dev.roster_chance(1.0)
	var gb := Dev.spawn_builder("")
	_check("crew roster: GOD builder keeps the hard hat with chance 1", str(gb.variant).begins_with("dw_builder_") and Crew.is_builder(gb))
	Dev.roster_chance(-1.0)
	_check("crew roster: builder toggle keeps the named look", str(mae.variant) == "dw_crew_mae" and Crew.is_builder(mae))
	Dev.toggle_builder(mae)
	Features.set_override("features", "crew_roster_20", false)
	Game.s.tier = "rig"
	Game.s.vault_level = Data.MAX_VAULT_LEVEL
	Game.fit_body()       # MV-563: the body follows tier / Vault only through fit_body
	var types := ["quarters", "kitchen", "hydroponics", "water", "workshop", "medical", "science", "radio", "armory", "refinery"]
	while Game.s.rooms.size() < Game.slot_count():
		Game.s.rooms.append({"type": "empty", "level": 1, "job": {}, "build": {}})
	for i in Game.s.rooms.size():
		Game.s.rooms[i] = {"type": types[i % types.size()], "level": 1, "job": {}, "build": {}}
	Game.s.res.power = 500.0
	Game.save_game()
	Game.load_game()
	Tutorial.skip()
	var kept: Array = Game.s.dwellers.filter(func(d): return Crew.is_roster(str(d.variant)))
	_check("crew roster: saved crew load back with the switch off", kept.size() == 20)
	var slot := 0
	for d in kept:
		if slot < Game.s.rooms.size() and Game.room_workers(slot).size() < Game.room_capacity(slot) and not Game.s.rooms[slot].type in ["empty", "annex"]:
			Game.assign(d, slot)
		slot = (slot + 1) % maxi(Game.s.rooms.size(), 1)
	Game.dwellers_changed.emit()
	Game.rooms_changed.emit()
	main.vehicle.refresh_rooms()
	await wait(3.5)
	var acting := 0
	var right_frames := true
	for d in kept:
		var a = main.vehicle.actor_for(int(d.id))
		if a != null:
			acting += 1
			right_frames = right_frames and a.spr.sprite_frames == Atlas.dweller_frames(str(d.variant))
	_check("crew roster: named crew walk/work in rooms with the switch off (%d)" % acting, acting >= 1 and right_frames)
	_check("crew roster: portraits resolve for the UI", kept.all(func(d): return Atlas.has("pt_" + str(d.variant))))
	await shot("crew_roster_rooms")
	main.hud.open_panel("dwellers")
	await wait(0.5)
	await shot("crew_roster_list")
	main.hud.panels.dwellers.close()
	Features.set_override("features", "crew_roster_20", null)
	# GOD: one board button per crew member, no animated sprite grid (MV-720)
	main.hud.open_panel("god")
	var god = main.hud.panels.god
	god.tab = "crew"
	god.refresh()
	await wait(0.3)
	var row: Node = god._list.find_child("RosterButtons", true, false)
	var btns := row.find_children("*", "Button", true, false).size() if row else 0
	_check("crew roster: GOD has a board button for all 20 (%d), no sprite grid" % btns, btns == 20 and god.find_children("*", "AnimatedSprite2D", true, false).is_empty())
	god.close()
	await wait(0.3)


func _ambience_test() -> void:
	get_window().size = Vector2i(1280, 640)
	Features.set_override("features", "room_ambience", null)
	Game.setup_default_state()
	Game.s.tier = "rig"
	Game.s.vault_level = Data.MAX_VAULT_LEVEL
	Game.fit_body()       # MV-563: the body follows tier / Vault only through fit_body (a fresh state is a 2-floor van)
	var types := ["medical", "quarters", "kitchen", "hydroponics", "water", "armory", "science", "radio", "engine", "refinery", "workshop", "empty"]
	while Game.s.rooms.size() < Game.slot_count():
		Game.s.rooms.append({"type": "empty", "level": 1, "job": {}, "build": {}})
	for i in Game.s.rooms.size():
		Game.s.rooms[i] = {"type": types[i % types.size()], "level": 1, "job": {}, "build": {}}
	Game.s.outage = {}
	Game.s.res.power = 500.0
	Game.s.tod = 0.9
	Game.rooms_changed.emit()
	main.vehicle.refresh_rooms()
	_no_events()
	await wait(0.5)
	var seen := {}
	var moving := true
	for rv in main.vehicle.room_views:
		var r: RoomView = rv
		if not r.visible or not Game.is_slot_unlocked(r.slot):
			continue
		var t: String = Game.s.rooms[r.slot].type
		seen[t] = r.ambience.visible and r.ambience.kind == t
		moving = moving and r.ambience.fx_count() >= (2 if t == "empty" else 3)
	_check("ambience: every room type lit (%d types)" % seen.size(), seen.size() == types.size() and not seen.values().has(false))
	_check("ambience: every room has moving parts", moving)
	var cv: CabView = main.vehicle.cab_view
	_check("ambience: cab engine bay has lamp + gauge + rockers", cv.ambience.visible and cv.ambience.kind.begins_with("cab_") and cv.ambience.fx_count() >= 5)
	var r0: RoomView = main.vehicle.room_views[2]
	var f0 := r0.ambience._frame
	await wait(0.3)
	_check("ambience: redraws while time runs", r0.ambience._frame != f0)
	_check("ambience: night makes the light pools stronger", not Game.is_night() or r0.ambience.night > 0.2)
	_check("god: lamps flicker reaches every lamp", Dev.lamps_flicker() >= Game.slot_count() and r0.ambience.flicker_left > 1.5)
	await wait(0.4)
	await shot("rooms_ambience_night")
	main.open_closeup(2)
	await wait(0.8)
	await shot("closeup_ambience_kitchen")
	main.hud.room_closeup.close()
	await wait(0.4)
	Game.s.outage = {"2": 60.0}
	await wait(0.2)
	_check("ambience: off in a blackout (torches only)", not r0.ambience.visible)
	Game.s.outage = {}
	await wait(0.2)
	_check("ambience: back when the power is", r0.ambience.visible)
	Features.set_override("features", "room_ambience", false)
	await wait(0.1)
	_check("ambience: Features switch hides it", not r0.ambience.visible and not cv.ambience.visible)
	Features.set_override("features", "room_ambience", null)
	await wait(0.1)
	_check("ambience: switch back on", r0.ambience.visible and cv.ambience.visible)
	Game.s.tod = 0.4


# ------------------------------------------------------------------ mobile touch
## design coords -> window coords, so Input.parse_input_event takes the same path as a real finger
## (Input emulates the mouse from the first finger, then the window's stretch transform applies)
func _win(p: Vector2) -> Vector2:
	return get_viewport().get_screen_transform() * p


func _finger(idx: int, p: Vector2, down: bool) -> void:
	var ev := InputEventScreenTouch.new()
	ev.index = idx
	ev.position = _win(p)
	ev.pressed = down
	Input.parse_input_event(ev)
	await get_tree().process_frame


## waits until a ScrollContainer's fling has stopped: the scroll offset unchanged for 5 frames in a row (max 5 s)
func _scroll_settled(sc: ScrollContainer) -> void:
	var still := 0
	var last := Vector2i(sc.scroll_horizontal, sc.scroll_vertical)
	var t0 := Time.get_ticks_msec()
	while still < 5 and Time.get_ticks_msec() - t0 < 5000:
		await get_tree().process_frame
		var now := Vector2i(sc.scroll_horizontal, sc.scroll_vertical)
		still = still + 1 if now == last else 0
		last = now


## moves fingers idx[i] from a[i] to b[i] together over `steps` frames
func _fingers_drag(idx: Array, a: Array, b: Array, steps: int = 10) -> void:
	for s in steps:
		for i in idx.size():
			var p0: Vector2 = (a[i] as Vector2).lerp(b[i], float(s) / steps)
			var p1: Vector2 = (a[i] as Vector2).lerp(b[i], float(s + 1) / steps)
			var ev := InputEventScreenDrag.new()
			ev.index = idx[i]
			ev.position = _win(p1)
			ev.relative = _win(p1) - _win(p0)
			Input.parse_input_event(ev)
		await get_tree().process_frame


## v4.6 mobile web touch fixes: a tap that opened a panel left a ghost finger behind (its release hit
## the modal check), so every later one-finger swipe was read as a pinch: no pan + the camera flipping
## normal/wide; pinch steps once per gesture; lists scroll by dragging a finger over their buttons.
func _touch_test() -> void:
	_no_events()
	for k in main.hud.panels:
		if main.hud.panels[k].is_open:
			main.hud.panels[k].close()
	if main.hud.room_closeup.is_open:
		main.hud.room_closeup.close()
	await wait(0.6)
	var zoom_was: String = main.zoom_mode
	Features.set_override("features", "free_cam", false)     # one pinch = one named mode here; MV-723 has _free_cam_test
	var toasts := []
	var on_toast := func(msg: String, _kind: String): if msg.begins_with("มุมกล้อง"): toasts.append(msg)
	Game.toast.connect(on_toast)
	main.set_zoom_mode("normal")
	var wr: Rect2 = main.hud.world_rect()
	var sky := wr.position + Vector2(wr.size.x * 0.5, 24.0)
	# 1) finger 7 lands on the world, a panel opens before it lifts (as when its tap opened one)
	await _finger(7, sky, true)
	main.hud.open_panel("map")
	await wait(0.2)
	await _finger(7, sky, false)
	main.hud.panels.map.close()
	await wait(0.5)
	_check("touch: a release under a panel leaves no ghost finger", main._touches.is_empty())
	# 2) the next finger gets a new id (iOS never reuses Touch.identifier) and swipes left
	toasts.clear()
	main.pan_x = 0.0
	await _finger(8, sky, true)
	await _fingers_drag([8], [sky], [sky + Vector2(-90, 0)])
	await _finger(8, sky + Vector2(-90, 0), false)
	_check("touch: one-finger swipe after a panel pans the camera (pan %.0f)" % main.pan_x, main.pan_x > 40.0)
	_check("touch: that swipe leaves the zoom alone", main.zoom_mode == "normal" and toasts.is_empty())
	# 3) pinch: closing two fingers -> wide once, however far they keep going; spreading -> normal
	var c := wr.get_center()
	toasts.clear()
	await _finger(10, c - Vector2(60, 0), true)
	await _finger(11, c + Vector2(60, 0), true)
	await _fingers_drag([10, 11], [c - Vector2(60, 0), c + Vector2(60, 0)], [c - Vector2(8, 0), c + Vector2(8, 0)], 16)
	await _finger(10, c - Vector2(8, 0), false)
	await _finger(11, c + Vector2(8, 0), false)
	_check("touch: pinch in -> wide view, one toast (%d)" % toasts.size(), main.world_scale < main.pixel_scale and toasts.size() == 1)
	await _finger(12, c - Vector2(10, 0), true)
	await _finger(13, c + Vector2(10, 0), true)
	await _fingers_drag([12, 13], [c - Vector2(10, 0), c + Vector2(10, 0)], [c - Vector2(80, 0), c + Vector2(80, 0)], 16)
	await _finger(12, c - Vector2(80, 0), false)
	await _finger(13, c + Vector2(80, 0), false)
	_check("touch: pinch out -> closer view again (%s)" % main.zoom_mode, main.world_scale >= main.pixel_scale and toasts.size() == 2)
	_check("touch: no fingers left after the pinches", main._touches.is_empty())
	Game.toast.disconnect(on_toast)
	Features.set_override("features", "free_cam", null)
	main.set_zoom_mode(zoom_was)
	await wait(0.3)
	# 4) lists: drag a finger that lands on a button -> the list scrolls, the button does not fire;
	# a plain tap still does. ScrollContainer only drags when DisplayServer reports a touchscreen,
	# which a desktop test run fakes with emulate_touch_from_mouse.
	var touch_was := Input.emulate_touch_from_mouse
	Input.emulate_touch_from_mouse = true
	Game.s.res.scrap = 900.0
	main.hud.open_panel("build")
	var bp: BuildPanel = main.hud.panels.build
	bp.move_to_front()
	await wait(0.6)
	var sc: ScrollContainer = _find_type(bp, "ScrollContainer")[0]
	var stops := []
	for n in _find_type(sc, "Button") + _find_type(sc, "PanelContainer"):
		if n.mouse_filter == Control.MOUSE_FILTER_STOP:
			stops.append(n.get_class())
	_check("touch: no button/card inside a list stops the finger %s" % str(stops), stops.is_empty())
	var builds: Array = bp._grid.get_children().map(func(card): return _find_type(card, "Button")).reduce(func(acc, a): return acc + a, [])
	builds = builds.filter(func(b): return not b.disabled and b.text == "สร้าง")
	var fired := [0]
	for b in builds:
		b.pressed.connect(func(): fired[0] += 1, CONNECT_ONE_SHOT)
	sc.scroll_vertical = 0
	await wait(0.2)
	var sr := sc.get_global_rect()
	var btn: Button = builds.filter(func(b): return sr.has_point(b.get_global_rect().get_center()))[0]
	var p0 := btn.get_global_rect().get_center()
	await _finger(20, p0, true)
	await _fingers_drag([20], [p0], [p0 - Vector2(0, 110)], 12)
	await _finger(20, p0 - Vector2(0, 110), false)
	await wait(0.5)
	_check("touch: finger drag over a list scrolls it (%d px)" % sc.scroll_vertical, sc.scroll_vertical > 40)
	_check("touch: the button under a scrolling finger does not fire", fired[0] == 0)
	# the fling keeps the list gliding for a time that depends on the frame rate (ScrollContainer measures the
	# finger speed per frame): pick the button only once it stands still, or the tap lands next to it (MV-172)
	await _scroll_settled(sc)
	btn = builds.filter(func(b): return sr.grow(-4).has_point(b.get_global_rect().get_center()))[0]
	var p1 := btn.get_global_rect().get_center()
	await _finger(21, p1, true)
	await wait(0.08)
	await _finger(21, p1, false)
	await wait(0.3)
	_check("touch: a tap on a button inside a list still fires it", fired[0] == 1)
	if main._placing != "":
		main._exit_placement()
	if bp.is_open:
		bp.close()
	Input.emulate_touch_from_mouse = touch_was
	await wait(0.3)
	await _legal_touch_smoke()
	await _offline_summary_touch_test()


func _legal_touch_smoke() -> void:
	Dev.legal_notice_preview()
	await wait(0.3)
	var panel: LegalPanel = main.hud.legal_panel
	var pos := (panel.accept_button if panel.is_draft() else panel.decline_button).get_global_rect().get_center()
	await _finger(72, pos, true)
	await _finger(72, pos, false)
	await wait(0.2)
	_check("touch: legal dialog close releases every finger", not panel.is_open and main._touches.is_empty())


func _offline_summary_touch_test() -> void:
	var overrides: Dictionary = Features.layers.dev.duplicate(true)
	var window_size := get_window().size
	var touch_was := Input.emulate_touch_from_mouse
	var panel: OfflineSummary = main.hud.offline_summary
	Features.set_override("features", "offline_summary", true)
	Input.emulate_touch_from_mouse = true
	get_window().size = Vector2i(640, 360)
	Game.offline_summary_ready.emit({"seconds": 600.0, "away_seconds": 600.0,
		"built": range(30).map(func(i): return "ห้องทดสอบ %d" % i)})
	await wait(0.5)
	var scroll: ScrollContainer = _find_type(panel, "ScrollContainer")[0]
	var start := scroll.get_global_rect().get_center()
	await _finger(60, start, true)
	await _fingers_drag([60], [start], [start - Vector2(0, 100)], 12)
	await _finger(60, start - Vector2(0, 100), false)
	await wait(0.3)
	_check("touch: offline receipt scrolls without dismissing", scroll.scroll_vertical > 30 and panel.is_open)
	var button_pos := panel.continue_button.get_global_rect().get_center()
	await _finger(61, button_pos, true)
	await _finger(61, button_pos, false)
	await wait(0.2)
	_check("touch: offline sticky continue works after scrolling", not panel.is_open and main._touches.is_empty())
	Input.emulate_touch_from_mouse = touch_was
	Features.layers.dev = overrides
	Features._save_dev()
	Features.changed.emit()
	get_window().size = window_size
	await wait(0.3)


## MV-188: announcement strip: features.json "announce" list (clean, window, once per browser), loops then hides,
## version.json newer build -> tappable update notice first in line, switch off hides it, GOD actions


## MV-188: announcement strip: features.json "announce" list (clean, window, once per browser), loops then hides,
## version.json newer build -> tappable update notice first in line, switch off hides it, GOD actions
func _announce_test() -> void:
	var m: Marquee = main.marquee
	Announce.queue.clear()
	if not m.msg.is_empty():
		m._stop()
	Features.set_override("tune", "announce.speed", 120.0)
	Features.set_override("tune", "announce.loops", null)
	_check("announce: 3 loops by default", Announce.loops_for({"loops": -1}) == 3)
	Features.apply_remote({"announce": [{"id": "t-hello", "text": "ทดสอบประกาศ hello", "loops": 2},
		{"id": "", "text": "no id"}, {"text": "missing id"}, {"id": "t-blank", "text": "  "},
		{"id": "t-future", "text": "later", "from": "2099-01-01"}, {"id": "t-past", "text": "old", "to": "2001-01-01"},
		{"id": "t-loops", "text": "x", "loops": 99}]}, 1.0)
	var ids := []
	for a in Features.announcements():
		ids.append(a.id)
	_check("announce: only valid messages inside their window (%s)" % str(ids), ids == ["t-hello", "t-loops"])
	_check("announce: loops clamped to 1-5", Features.layers.remote.announce.back().loops == 5)
	await get_tree().process_frame
	await get_tree().process_frame
	_check("announce: the strip shows the first message", m.visible and str(m.msg.get("id", "")) == "t-hello" and m._label.text == "ทดสอบประกาศ hello")
	_check("announce: shown id is remembered", Announce.seen.has("t-hello"))
	_check("announce: info message lets taps through", m._strip.mouse_filter == Control.MOUSE_FILTER_IGNORE)
	_check("announce: background matches NEWS height with a one-pixel bottom border",
		m._strip.size.y == m._tag.size.y + 1.0 and m._clip.size.y == m._tag.size.y and m._label.size.y == m._tag.size.y)
	_check("announce: Thai text fits inside the scrolling area", m._clip.size.y >= m._label.get_combined_minimum_size().y)
	var strip_style := m._strip.get_theme_stylebox("panel") as StyleBoxFlat
	_check("announce: resources show faintly through the background while text stays opaque",
		is_equal_approx(strip_style.bg_color.a, 0.70) and m._strip.modulate.a == 1.0 and m._label.modulate.a == 1.0)
	await wait(0.3)
	await shot("announce_marquee")
	_check("announce: text moves on whole pixels", m._label.position.x == roundf(m._label.position.x) and m._label.position.x < m._width())
	var loops := []
	var t := 0.0
	while str(m.msg.get("id", "")) == "t-hello" and t < 20.0:
		if not loops.has(m.loops_done):
			loops.append(m.loops_done)
		await get_tree().process_frame
		t += get_process_delta_time()
	_check("announce: scrolled 2 times then moved on (%s, %.1fs)" % [str(loops), t], loops == [0, 1] and t < 20.0)
	_check("announce: next message follows", str(m.msg.get("id", "")) == "t-loops")
	m._stop()
	await get_tree().process_frame
	Announce.collect()
	_check("announce: a seen message is not shown again", not Announce.has_id("t-hello") and Announce.queue.is_empty())
	# repeat_hours: shown again once that much time has passed since it was last shown
	var now_t := Time.get_unix_time_from_system()
	Announce.seen["t-rep"] = now_t - 2.0 * 3600.0
	_check("announce: repeat_hours cleaned + clamped", Features._clean({"announce": [{"id": "a", "text": "x", "repeat_hours": 9999}]}).announce[0].repeat_hours == 720.0)
	_check("announce: repeat_hours 6 not due after 2 h", not Announce.due({"id": "t-rep", "repeat_hours": 6.0}))
	_check("announce: repeat_hours 1 due after 2 h", Announce.due({"id": "t-rep", "repeat_hours": 1.0}))
	_check("announce: no repeat_hours = once", not Announce.due({"id": "t-rep"}) and Announce.due({"id": "never-seen"}))
	Announce.seen.erase("t-rep")
	_check("announce: shown time is remembered", float(Announce.seen.get("t-hello", 0.0)) > now_t - 60.0)
	# new deploy detection
	var stamp: Dictionary = BuildInfo.stamp().duplicate()
	BuildInfo._stamp["built"] = "2026-10-24T10:00:00Z"
	_check("announce: same or older build -> no notice", not Announce.check_version({"built": "2026-10-24T10:00:00Z"})
		and not Announce.check_version({"built": "2026-10-24T09:00:00Z"}) and not Announce.check_version("junk"))
	Announce.push("info on the strip", "")
	Announce.push("info waiting", "")
	_check("announce: newer build -> notice", Announce.check_version({"version": "4.7.0-alpha.9", "built": "2026-10-24T11:00:00Z"}))
	_check("announce: the same build is not queued twice", not Announce.check_version({"version": "4.7.0-alpha.9", "built": "2026-10-24T11:00:00Z"}))
	_check("announce: a message on the strip is not cut off", m._label.text == "info on the strip")
	m._stop()
	await get_tree().process_frame
	await get_tree().process_frame
	_check("announce: update notice jumps the queue", str(m.msg.get("kind", "")) == "update" and "4.7.0-alpha.9" in m._label.text and m._tag.text == "UPDATE")
	_check("announce: update notice is tappable", m._strip.mouse_filter == Control.MOUSE_FILTER_STOP)
	await wait(2.0)
	await shot("announce_update")
	var reloaded := [false]
	Announce.reload_hook = func(): reloaded[0] = true
	var tap := InputEventMouseButton.new()
	tap.button_index = MOUSE_BUTTON_LEFT
	tap.pressed = true
	m._on_strip_input(tap)
	_check("announce: tap on the update notice saves and reloads", reloaded[0])
	Announce.reload_hook = Callable()
	BuildInfo._stamp = stamp
	_check("announce: dev build (no stamp) never asks to reload", BuildInfo.stamp().get("built", "") != "" or not Announce.check_version({"built": "9999-01-01T00:00:00Z"}))
	# switch off hides the strip and holds the queue
	Dev.feature_set("announce", false)
	await get_tree().process_frame
	_check("announce: switch off hides the strip", not m.visible and m.msg.is_empty() and Announce.take().is_empty())
	Dev.feature_set("announce", null)
	await get_tree().process_frame
	await get_tree().process_frame
	_check("announce: switch on shows what waits", m.visible)
	m._stop()
	Announce.queue.clear()
	await get_tree().process_frame
	# GOD actions
	Dev.announce_test()
	Dev.announce_update_test()
	_check("announce: GOD test message + update notice queued", (m.visible and Announce.queue.size() == 1) or Announce.queue.size() == 2)
	Announce.seen["t-hello"] = 1.0
	Dev.announce_forget_seen()
	_check("announce: GOD forget seen", not Announce.seen.has("t-hello"))
	m._stop()
	Announce.queue.clear()
	m._stop()
	Announce.queue.clear()
	Features.clear_remote()
	Features.set_override("tune", "announce.speed", null)
	Announce.seen.clear()
	await get_tree().process_frame


## MV-189: the 49 approved V2 scene images (tools/art/v2, built by tools/art/v2_native.py) keep the art contract
## in the game itself: event/encounter art 160x80 and interiors 256x100, opaque; interiors repeat without a seam;
## the 13 landmark sprites keep a 100 px width, binary alpha, ground contact and something solid at the door x=30
func _scene_art_test() -> void:
	var ev_ok := true
	var ev_n := 0
	for f in DirAccess.get_files_at("res://assets/events"):
		if not f.ends_with(".png"):
			continue
		var im: Image = (load("res://assets/events/" + f) as Texture2D).get_image()
		ev_n += 1
		if im.get_size() != Vector2i(160, 80) or im.detect_alpha() != Image.ALPHA_NONE:
			ev_ok = false
			print("scene art: bad event image ", f, " ", im.get_size())
	_check("scene art: %d event/encounter images are opaque 160x80" % ev_n, ev_ok and ev_n == 29)
	var int_ok := true
	for k in ["bunker", "hospital", "lab", "mine", "plant", "ruins", "store"]:
		var im: Image = (load("res://assets/exp/exp_%s.png" % k) as Texture2D).get_image()
		if im.get_size() != Vector2i(256, 100) or im.detect_alpha() != Image.ALPHA_NONE:
			int_ok = false
			print("scene art: bad interior ", k)
			continue
		# the wrap from the last column to the first is no rougher than the room's own busy columns
		var steps: Array = []
		for x in 255:
			steps.append(_col_diff(im, x, x + 1))
		steps.sort()
		if _col_diff(im, 255, 0) > float(steps[int(steps.size() * 0.9)]) + 0.001:
			int_ok = false
			print("scene art: seam in interior ", k)
	_check("scene art: 7 interiors are opaque 256x100 and tile without a seam", int_ok)
	var sheet: Image = Atlas.sheet.get_image()
	var lm_ok := true
	for id in Expedition.SITES:
		var key := str(Expedition.SITES[id].sprite)
		var r: Array = Atlas.regions.get(key, [])
		if r.is_empty():
			lm_ok = false
			continue
		var im := sheet.get_region(Rect2i(int(r[0]), int(r[1]), int(r[2]), int(r[3])))
		var used := im.get_used_rect()
		var ground := used.end.y - 1
		var door := false
		for y in range(ground - 5, ground + 1):
			door = door or im.get_pixel(int(LandmarkArt.OLD_DOOR), y).a > 0.5
		var binary := true
		for y in range(0, im.get_height(), 2):
			for x in im.get_width():
				var a := im.get_pixel(x, y).a
				binary = binary and (a == 0.0 or a == 1.0)
		if im.get_width() != 100 or ground < im.get_height() - 2 or not door or not binary:
			lm_ok = false
			print("scene art: landmark ", key, " w=", im.get_width(), " ground=", ground, " door=", door, " binary=", binary)
	_check("scene art: every landmark sprite is 100 px wide, stands on the ground with its door at x=30", lm_ok and Expedition.SITES.size() >= 12)
	# in the real consumers (Sgt. Mark's tips off so they don't cover the art)
	var tips0: Variant = Settings.get_value("tips")
	Settings.set_value("tips", false)
	main.hud.tip_card.dismiss()
	Dev.event("raiders")
	await wait(0.8)
	await shot("scene_art_event_raiders")
	await wait(0.4)
	main.hud.event_popup.close()
	Game.cancel_event()
	await wait(0.3)
	var km0 := float(Game.s.km)
	var site0 := Expedition.at_site()
	Expedition.arrive("mall")
	await wait(2.6)
	var ev: ExpeditionView = main.expedition_view
	_check("scene art: the mall landmark rolls in at the stop", ev.site_spr != null and ev.site_spr.visible)
	await shot("scene_art_landmark_mall")
	await wait(0.4)
	main.hud.open_expedition("mall")
	await wait(0.6)
	await shot("scene_art_planner_mall")
	await wait(0.4)
	main.hud.panels.expedition.close()
	Settings.set_value("tips", tips0)
	Game.s["at_site"] = site0
	Game.s.km = km0
	Game.travel_changed.emit()
	await wait(0.3)


## MV-722: crew portraits use the approved v3 busts of the v3 person who plays them (switch crew_portraits_v3)
func _crew_portraits_v3_test() -> void:
	var overrides: Dictionary = Features.layers.dev.duplicate(true)
	var all_ok := true
	for cid in V3Art.CREW_IDS:
		var t := V3Art.portrait_tex(str(cid))
		all_ok = all_ok and t != null and t.get_size() == Vector2(64, 64)
	_check("portraits v3: all 11 characters have a 64x64 portrait", all_ok)
	var d: Dictionary = Game.s.dwellers[0]
	Features.set_override("features", "crew_portraits_v3", true)
	var small := UIKit.portrait(str(d.variant), false, d)
	var big := UIKit.portrait(str(d.variant), true, d)
	var tr_s := small.get_child(0) as TextureRect
	var tr_b := big.get_child(0) as TextureRect
	_check("portraits v3: on = the v3 bust of V3Art.crew_for(d), 32 px slot / 64 px big",
		str(small.get_meta("v3_crew", "")) == V3Art.crew_for(d) and tr_s.texture == V3Art.portrait_tex(V3Art.crew_for(d))
		and tr_s.custom_minimum_size == Vector2(32, 32) and tr_b.custom_minimum_size == Vector2(64, 64))
	_check("portraits v3: without the crew member (tutorial art) the old portrait stays",
		not UIKit.portrait("dw_army_brown", true).has_meta("v3_crew"))
	_check("portraits v3: Dev count = whole crew", Dev.crew_portraits_v3_count() == (Game.s.dwellers as Array).size())
	main.hud.open_panel("dwellers")
	main.hud.panels.dwellers.manage(int(d.id))
	await wait(0.5)
	var found := false
	for n in main.hud.panels.dwellers.find_children("*", "PanelContainer", true, false):
		if (n as Node).has_meta("v3_crew"):
			found = true
	_check("portraits v3: crew card shows the v3 portrait", found)
	await shot("crew_portraits_v3")
	main.hud.panels.dwellers.close()
	await wait(0.3)
	main.hud.open_panel("squad")
	await wait(0.5)
	await shot("crew_portraits_v3_squad")
	main.hud.panels.squad.close()
	await wait(0.3)
	Dev.crew_portraits_v3(false)
	var off := UIKit.portrait(str(d.variant), false, d)
	_check("portraits v3: off = old 20x20 portrait", not off.has_meta("v3_crew") and (off.get_child(0) as TextureRect).custom_minimum_size == Vector2(20, 20)
		and Dev.crew_portraits_v3_count() == 0)
	small.free()
	big.free()
	off.free()
	Features.layers.dev = overrides
	Features.changed.emit()
	await wait(0.2)


## MV-735: v3 portraits change face with the crew member's state (switch crew_portrait_moods)
func _crew_portrait_moods_test() -> void:
	var overrides: Dictionary = Features.layers.dev.duplicate(true)
	var keep: Array = Game.s.dwellers.duplicate(true)
	var art_ok := true
	for cid in V3Art.CREW_IDS:
		var n := V3Art.portrait_tex(str(cid))
		for m in V3Art.PORTRAIT_MOODS:
			var t := V3Art.portrait_tex(str(cid), m)
			art_ok = art_ok and t != null and t != n and t.get_size() == Vector2(64, 64)
	_check("portrait moods: all 11 characters have happy / stressed / injured 64x64 faces", art_ok)
	Features.set_override("features", "crew_portraits_v3", true)
	Features.set_override("features", "crew_portrait_moods", true)
	var size := (Game.s.dwellers as Array).size()
	for m in ["injured", "stressed", "happy", ""]:
		Dev.portrait_mood_preview(m)
		var same := true
		for d in Game.s.dwellers:
			same = same and UIKit.portrait_mood(d) == m and UIKit.portrait_v3(d) == V3Art.portrait_tex(V3Art.crew_for(d), m)
		_check("portrait moods: whole crew '%s' -> that face (%s)" % [m, Dev.portrait_mood_counts()], same and int(Dev.portrait_mood_counts()[m]) == size)
	var d: Dictionary = Game.s.dwellers[0]
	d.happy = 100.0
	d.hp = float(d.max_hp) * 0.1
	_check("portrait moods: low HP wins over high happiness", UIKit.portrait_mood(d) == "injured")
	d.hp = float(d.max_hp)
	d.happy = 90.0
	d.mood = "depressed"
	var dep := UIKit.portrait_mood(d)
	d.mood = ""
	_check("portrait moods: depressed shows stressed when morale v2 is on (%s)" % dep, dep == ("stressed" if Crew.v2() else "happy"))
	Dev.portrait_mood_preview("injured")
	main.hud.open_panel("dwellers")
	main.hud.panels.dwellers.manage(int(Game.s.dwellers[0].id))
	await wait(0.5)
	var card_ok := false
	for n in main.hud.panels.dwellers.find_children("*", "TextureRect", true, false):
		if (n as TextureRect).texture == V3Art.portrait_tex(V3Art.crew_for(Game.s.dwellers[0]), "injured"):
			card_ok = true
	_check("portrait moods: crew card shows the injured face", card_ok)
	await shot("crew_portrait_moods_injured")
	main.hud.panels.dwellers.close()
	await wait(0.3)
	# Dr. Ren's extra faces, scene faces (ctx) and the fallback for characters without them
	var extra_ok := true
	for m in V3Art.PORTRAIT_MOODS_EXTRA:
		extra_ok = extra_ok and V3Art.has_portrait_mood("ren", m) and V3Art.portrait_tex("ren", m).get_size() == Vector2(64, 64)
	_check("portrait moods: Dr. Ren has the 8 extra faces", extra_ok)
	Dev.portrait_mood_preview("")
	var other := ""
	for cid in V3Art.CREW_IDS:
		if not V3Art.has_portrait_mood(str(cid), "angry"):
			other = str(cid)
	_check("portrait moods: a face a character lacks falls back (angry -> stressed, surprised -> neutral)",
		other != "" and UIKit.mood_face(other, "angry") == "stressed" and UIKit.mood_face(other, "surprised") == ""
		and UIKit.mood_face("ren", "angry") == "angry")
	var dd: Dictionary = Game.s.dwellers[0]
	var cid0 := V3Art.crew_for(dd)
	_check("portrait moods: scene face 'thinking' (event choice) = that face or its fallback",
		UIKit.portrait_v3(dd, "thinking") == V3Art.portrait_tex(cid0, UIKit.mood_face(cid0, "thinking")))
	dd.hp = float(dd.max_hp) * 0.1
	_check("portrait moods: a hurt member keeps the injured face over a calm scene face",
		UIKit.portrait_v3(dd, "happy") == V3Art.portrait_tex(cid0, "injured"))
	dd.hp = float(dd.max_hp)
	dd.rads = 80.0
	_check("portrait moods: high radiation = sick face (stressed for those without it)",
		UIKit.portrait_mood(dd) == "sick" and UIKit.portrait_v3(dd) == V3Art.portrait_tex(cid0, UIKit.mood_face(cid0, "sick")))
	dd.rads = 0.0
	var chip := OutcomeKit.crew_chip(dd, [["-20 HP", UIKit.C_RED]], 0.0, "happy")
	var chip_ok := false
	for n in chip.find_children("*", "TextureRect", true, false):
		chip_ok = chip_ok or (n as TextureRect).texture == V3Art.portrait_tex(cid0, "injured")
	chip.free()
	_check("portrait moods: outcome chip with a red (hurt) tag shows the injured face", chip_ok)
	# tutorial / tip guide
	Features.set_override("features", "ren_guide", true)
	var gp := UIKit.guide_portrait("combat")
	UIKit.set_guide_mood(gp, Tutorial.guide_face("combat"))
	_check("ren guide: tutorial combat step = Dr. Ren angry, 64 px, named DR.REN",
		(gp.get_child(0) as TextureRect).texture == V3Art.portrait_tex("ren", "angry") and str(gp.get_meta("guide_mood", "")) == "angry"
		and (gp.get_child(0) as TextureRect).custom_minimum_size == Vector2(64, 64) and Tutorial.guide_name() == "DR.REN")
	var faces_ok := true
	for st in Tutorial.STEPS:
		faces_ok = faces_ok and (Tutorial.guide_face(str(st.id)) == "" or V3Art.has_portrait_mood("ren", Tutorial.guide_face(str(st.id))))
	for k in Tutorial.TIPS:
		faces_ok = faces_ok and V3Art.has_portrait_mood("ren", Tutorial.guide_face(str(k)))
	_check("ren guide: every tutorial step and tip has a Dr. Ren face", faces_ok)
	var poses_ok := true
	for m in V3Art.PORTRAIT_POSES:
		poses_ok = poses_ok and V3Art.has_portrait_mood("ren", m) and UIKit.mood_face("clara", m) == UIKit.mood_face("clara", "talking")
	_check("ren guide: Dr. Ren has the 4 explaining poses (others fall back to talking)", poses_ok)
	Dev.ren_guide_point(true)
	var fr := Rect2(100, 400, 64, 64)
	_check("ren guide point: target above = point_up, far above-left = point_left, beside right = point_right, below = face",
		Tutorial.guide_point("talking", Rect2(110, 40, 40, 20), true, fr) == "point_up"
		and Tutorial.guide_point("talking", Rect2(-300, 40, 40, 20), true, fr) == "point_left"
		and Tutorial.guide_point("thinking", Rect2(400, 410, 40, 40), true, fr) == "point_right"
		and Tutorial.guide_point("talking", Rect2(110, 600, 40, 40), true, fr) == "talking")
	var keep_ok := Tutorial.guide_point("angry", Rect2(110, 40, 40, 20), true, fr) == "angry" \
		and Tutorial.guide_point("talking", Rect2(), false, fr) == "talking"
	Dev.ren_guide_point(false)
	_check("ren guide point: angry face, no target or switch off keep the face",
		keep_ok and Tutorial.guide_point("talking", Rect2(110, 40, 40, 20), true, fr) == "talking")
	Dev.ren_guide_point(true)
	UIKit.set_guide_mood(gp, Tutorial.guide_face("skills"))
	_check("ren guide: skills tip = raised-finger pose", (gp.get_child(0) as TextureRect).texture == V3Art.portrait_tex("ren", "finger_up"))
	Dev.ren_guide(false)
	UIKit.set_guide_mood(gp, "angry")
	_check("ren guide: off = Sgt. Mark's 40 px portrait", not gp.has_meta("guide_mood") and Tutorial.guide_name() == "SGT.MARK"
		and (gp.get_child(0) as TextureRect).custom_minimum_size == Vector2(40, 40))
	gp.free()
	Dev.crew_portrait_moods(false)
	_check("portrait moods: switch off = neutral face", UIKit.portrait_mood(d) == "" and UIKit.portrait_v3(d) == V3Art.portrait_tex(V3Art.crew_for(d)))
	Game.s.dwellers = keep
	Features.layers.dev = overrides
	Features.changed.emit()
	Game.dwellers_changed.emit()
	await wait(0.2)


## MV-733: the approved realistic pets (MV-601) in the v3 room cells (switch pets_v3)
func _pets_v3_cells(cells: Dictionary) -> Array:
	var out := []
	for slot in cells:
		for a in (cells[slot] as RoomV3Cell).pets.values():
			out.append(a)
	return out


func _pets_v3_test() -> void:
	var old_window := get_window().size
	var old_state: Dictionary = Game.s.duplicate(true)
	var overrides: Dictionary = Features.layers.dev.duplicate(true)
	Features.set_override("features", "rooms_v3", true)
	Features.set_override("features", "rooms_v3_review", true)
	Features.set_override("features", "pets_v3", true)
	get_window().size = Vector2i(405, 720)
	var sheets_ok := true
	for b in PetsV3.breeds():
		var t := PetsV3.sheet(str(b))
		sheets_ok = sheets_ok and t != null and t.get_size() == Vector2(32 * (1 + int(PetsV3.info(b).walk.n)), 24)
	_check("pets v3: 9 approved breeds (3 dogs, 3 cats, 3 chickens), every sheet loads", PetsV3.ok() and PetsV3.breeds().size() == 9
		and PetsV3.breeds("dog").size() == 3 and PetsV3.breeds("cat").size() == 3 and PetsV3.breeds("hen").size() == 3 and sheets_ok)
	var any := {"kind": "cat", "name": "ทดสอบ"}
	_check("pets v3: story pets keep their look, other names a stable breed of their kind",
		PetsV3.breed_of({"kind": "dog", "name": "ข้าวตัง"}) == "dog_mutt" and PetsV3.breed_of({"kind": "cat", "name": "ส้มจี๊ด"}) == "cat_ginger"
		and PetsV3.breed_of({"kind": "hen", "name": "ไข่ดาว"}) == "hen_brown" and PetsV3.breed_of(any) == PetsV3.breed_of(any.duplicate())
		and PetsV3.breeds("cat").has(PetsV3.breed_of(any)) and PetsV3.breed_of({"kind": "dog", "name": "x", "breed": "dog_terrier"}) == "dog_terrier")
	var adopt_ok := true
	for ev in Data.EVENTS.values():
		for ch in ev.get("choices", []):
			if str(ch.get("action", "")) == "adopt":
				adopt_ok = adopt_ok and PetsV3.breeds(str(ch.pet.kind)).has(str(ch.pet.get("breed", "")))
	_check("pets v3: the adoption events name a v3 breed", adopt_ok)
	Dev.rooms_v3_showcase(2)
	Dev.clear_pets()
	Dev.add_pet("dog")
	Dev.add_pet("dog")
	_check("pets v3: GOD dog twice = two different dog breeds", Game.s.pets.size() == 2 and str(Game.s.pets[0].breed) != str(Game.s.pets[1].breed))
	Dev.clear_pets()
	PetsV3.reset()
	Dev.pets_v3_all()
	var breeds := {}
	for p in Game.s.pets:
		breeds[PetsV3.breed_of(p)] = true
	_check("pets v3: GOD all = one pet of each of the 9 breeds", Game.s.pets.size() == 9 and breeds.size() == 9)
	await wait(1.0)
	var panel: InteriorV3Panel = main.hud.panels.interior
	var actors := _pets_v3_cells(panel.cells)
	var one_room_each := actors.size() == 9
	var seen := {}
	var draw_ok := true
	for a in actors:
		var pa := a as PetV3Actor
		seen[pa.idx] = true
		draw_ok = draw_ok and pa.spr.scale == Vector2.ONE and pa.spr.texture == PetsV3.sheet(pa.breed) and pa.breed == PetsV3.breed_of(Game.s.pets[pa.idx])
	_check("pets v3: every pet is in exactly one v3 room of the interior, drawn 1:1 with its breed", one_room_each and seen.size() == 9 and draw_ok)
	var rooms_ok := true
	for i in Game.s.pets.size():
		rooms_ok = rooms_ok and PetsV3.rooms().has(PetsV3.slot_of(i))
	_check("pets v3: pets only stand in built rooms", rooms_ok and not PetsV3.rooms().is_empty())
	var start := {}
	for a in actors:
		start[a] = (a as PetV3Actor).position
	await wait(2.0)
	var moved := false
	for a in actors:
		if is_instance_valid(a) and (a as PetV3Actor).position.distance_to(start[a]) > 1.0:
			moved = true
	_check("pets v3: pets trot around their room", moved)
	await shot("pets_v3_interior")
	var v: Vehicle = main.vehicle
	if v.v2:
		_check("pets v3: the world v2 ambulance shows the same pets, old pets hidden", _pets_v3_cells(v.v2_cells).size() == 9 and not v.pets_root.visible)
	var rooms := PetsV3.rooms()
	var to := int(rooms[0]) if PetsV3.slot_of(0) != int(rooms[0]) else int(rooms[-1])
	PetsV3.put(0, to)
	await wait(1.2)
	var arrived := false
	for a in (panel.cells[to] as RoomV3Cell).pets.values():
		arrived = arrived or (a as PetV3Actor).idx == 0
	_check("pets v3: a pet that hops to another room shows up there", arrived and PetsV3.pets_in(to).any(func(p): return int(p.i) == 0))
	Dev.blackout(true)
	panel.refresh()
	await wait(0.2)
	var dim_ok := true
	for a in _pets_v3_cells(panel.cells):
		dim_ok = dim_ok and (a as PetV3Actor).spr.modulate == RoomV3Cell.DARK
	_check("pets v3: pets go dim in a power-out", dim_ok)
	Game.s.res.power = 50.0
	panel.refresh()
	Features.set_override("features", "pets_v3", false)
	await wait(1.2)
	_check("pets v3: switch off = no v3 pets in the cells", _pets_v3_cells(panel.cells).is_empty() and PetsV3.pets_in(to).is_empty())
	if v.v2:
		_check("pets v3: switch off brings back the old pets layer", v.pets_root.visible)
	panel.close()
	Features.layers.dev = overrides
	Features.changed.emit()
	Game.s = old_state
	PetsV3.reset()
	Game.rooms_changed.emit()
	Game.pets_changed.emit()
	get_window().size = old_window
	await wait(0.3)


## MV-768 UI v5 (switch ui_v5, portrait): a dock replaces the tool row, the top is two rows, v3 room pages sit under
## the road view, the dock windows open as bottom sheets that leave the dock tappable; landscape and the switch off
## keep the classic HUD
func _ui_v5_test() -> void:
	var hud: HUD = main.hud
	var old_window := get_window().size
	get_window().size = Vector2i(405, 720)
	await wait(0.3)
	Features.set_override("features", "rooms_v3", true)
	var on := Dev.ui_v5(true)
	await wait(0.4)
	_check("ui v5: switch on lays out the v5 HUD in portrait", on and hud.v5_active())
	_check("ui v5: dock shows 6 buttons, the old tool row hides", hud._dock.visible and hud._dock_buttons.size() == HUD.DOCK.size() and not hud._tools.visible)
	_check("ui v5: two top rows (info row hidden, crew chip in the resource row, vault chip in the route row)",
		not hud._info_row.visible and hud._pop_chip.get_parent() == hud._res_row and hud._vault_chip.get_parent() == hud._route_row)
	_check("ui v5: Log moves to the view bar", hud._log_btn.visible and hud._log_btn.is_visible_in_tree())
	var vp := hud.size
	var dock_r := Rect2(hud._dock.position, hud._dock.size)
	_check("ui v5: the dock spans the bottom of the screen", absf(dock_r.end.y - vp.y) <= 1.0 and absf(dock_r.size.x - vp.x) <= 1.0 and dock_r.size.y >= 48.0)
	_check("ui v5: tutorial points at the dock buttons", hud.tool_button("build") == hud._dock_buttons.build)
	var pg: RoomPager = hud.pager
	pg.refresh()
	await wait(0.3)
	_check("ui v5: room pages show every room as a v3 cell at 2x, above the travel bar",
		pg.visible and pg.slots.size() >= 1 and pg.cells.size() == pg.slots.size() and pg.world.scale == Vector2(2, 2)
		and pg.position.y + pg.size.y <= hud._bottom.position.y + 1.0)
	# MV-768 fix: the HUD hidden and shown again (game start, leaving a close-up) without a layout pass of its own
	hud._set_hud_visible(false)
	await wait(0.1)
	hud._set_hud_visible(true)
	await wait(0.2)
	_check("ui v5: the room pages take their place when the HUD shows again (game start)",
		pg.visible and pg.position.y + pg.size.y <= hud._bottom.position.y + 1.0 and hud.world_rect().end.y <= pg.position.y)
	var wr := hud.world_rect()
	_check("ui v5: the road view keeps the space above the room pages", wr.end.y <= pg.position.y and wr.size.y >= 100.0)
	pg.go(0, false)
	var s1 := Dev.ui_v5_page(1)
	_check("ui v5: GOD page turn shows the next room", pg.slots.size() < 2 or (pg.idx == 1 and s1 == int(pg.slots[1])))
	var s0 := Dev.ui_v5_page(-1)
	_check("ui v5: and back", pg.idx == 0 and s0 == int(pg.slots[0]))
	if pg.slots.size() >= 2:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_LEFT
		e.pressed = true
		e.position = Vector2(240, 90)
		pg._on_input(e)
		var mm := InputEventMouseMotion.new()
		mm.position = Vector2(120, 90)
		mm.button_mask = MOUSE_BUTTON_MASK_LEFT
		pg._on_input(mm)
		var r := InputEventMouseButton.new()
		r.button_index = MOUSE_BUTTON_LEFT
		r.pressed = false
		r.position = Vector2(120, 90)
		pg._on_input(r)
		await wait(0.3)
		_check("ui v5: a swipe to the left turns to the next room", pg.idx == 1 and is_equal_approx(pg.world.position.x, pg._target_x()))
	var on_cells := 0
	for i in pg.cells:
		if (pg.cells[i] as Node).process_mode != Node.PROCESS_MODE_DISABLED:
			on_cells += 1
	_check("ui v5: only the room on screen and its neighbours animate", on_cells <= 3 and on_cells >= 1)
	await shot("ui_v5_main")
	hud.open_panel("build")
	await wait(0.5)
	var bp: ModalPanel = hud.panels.build
	var br := Rect2(bp.box.position, bp.box.size)
	_check("ui v5: Build opens as a full-width bottom sheet standing on the dock",
		bp.is_sheet() and absf(br.end.y - (vp.y - HUD.DOCK_H)) <= 1.0 and absf(br.size.x - vp.x) <= 1.0 and br.position.y >= ModalPanel.sheet_top - 1.0)
	_check("ui v5: the dock stays tappable under a sheet", bp.size.y <= vp.y - HUD.DOCK_H + 1.0)
	_check("ui v5: the open window's dock button is lit", hud._dock_buttons.build.get_theme_stylebox("normal") == hud._dock_style_on)
	await shot("ui_v5_sheet_build")
	hud._on_dock("map")
	await wait(0.5)
	_check("ui v5: another dock button swaps the sheet", hud.panels.map.is_open and not bp.is_open)
	hud._on_dock("map")
	await wait(0.4)
	_check("ui v5: the same dock button closes its sheet", not hud.panels.map.is_open and hud._dock_buttons.map.get_theme_stylebox("normal") == hud._dock_style_off)
	hud.open_panel("dwellers")
	await wait(0.5)
	await shot("ui_v5_sheet_crew")
	hud.panels.dwellers.close()
	await wait(0.3)
	get_window().size = Vector2i(720, 405)
	await wait(0.5)
	_check("ui v5: landscape keeps the classic tool column", not hud.v5_active() and hud._tools.visible and not hud._dock.visible
		and not hud.pager.visible and ModalPanel.sheet_bottom == 0.0)
	get_window().size = Vector2i(405, 720)
	await wait(0.4)
	Dev.ui_v5(false)
	await wait(0.3)
	_check("ui v5: switch off brings the classic HUD back", not hud.v5_active() and hud._tools.visible and hud._info_row.visible
		and hud._pop_chip.get_parent() == hud._info_row and hud._vault_chip.get_parent() == hud._info_row and not hud.pager.visible
		and not hud._log_btn.visible and ModalPanel.sheet_bottom == 0.0)
	hud.open_panel("build")
	await wait(0.4)
	_check("ui v5: with the switch off windows are centred again", not bp.is_sheet() and bp.offset_bottom == 0.0)
	bp.close()
	Dev.ui_v5(null)
	Features.set_override("features", "rooms_v3", null)
	get_window().size = old_window
	await wait(0.3)


## MV-711: v3 rooms + ref v3 crew in the v3 interior view (switches rooms_v3 / rooms_v3_review)
func _rooms_v3_test() -> void:
	var old_window := get_window().size
	var old_state: Dictionary = Game.s.duplicate(true)
	var overrides: Dictionary = Features.layers.dev.duplicate(true)
	Features.set_override("features", "rooms_v3", true)
	Features.set_override("features", "rooms_v3_review", true)
	get_window().size = Vector2i(405, 720)
	_check("rooms v3: manifests load (10 game rooms + empty cell, 13 crew)", V3Art.ok() and V3Art.room_types().size() >= 10 and V3Art.crew_ids().size() == 13)
	var files_ok := true
	var hot_ok := true
	for t in V3Art.room_types():
		for lv in [1, 2, 3]:
			var d := V3Art.level(t, lv)
			var tex := V3Art.room_tex(t, str(d.get("file", "")))
			files_ok = files_ok and tex != null and tex.get_size() == V3Art.CELL
			if d.has("idle"):
				files_ok = files_ok and V3Art.room_tex(t, str(d.idle.file)) != null
			for h in d.get("hotspots", []):
				var r: Array = h.rect
				hot_ok = hot_ok and r.size() == 4 and Rect2(Vector2.ZERO, V3Art.CELL).encloses(Rect2(r[0], r[1], r[2], r[3]))
	_check("rooms v3: every level image is 144x96 and its idle sheet loads", files_ok)
	_check("rooms v3: hotspot rects stay inside the cell", hot_ok)
	# MV-757: quarters got an idle micro-animation; the grow room's centre window is cut out and has a rect
	var q_idle := true
	var win_ok := true
	for lv in [1, 2, 3]:
		q_idle = q_idle and V3Art.level("quarters", lv).has("idle")
		var gd := V3Art.level("hydroponics", lv)
		var wr: Array = gd.get("window", [])
		win_ok = win_ok and wr.size() == 4 and Rect2(Vector2.ZERO, V3Art.CELL).encloses(Rect2(wr[0], wr[1], wr[2], wr[3]))
		if win_ok:
			var img := V3Art.room_tex("hydroponics", str(gd.file)).get_image()
			var cut := 0
			for yy in int(wr[3]):
				for xx in int(wr[2]):
					cut += 1 if img.get_pixel(int(wr[0]) + xx, int(wr[1]) + yy).a < 0.5 else 0
			win_ok = win_ok and cut >= 20
	_check("rooms v3: quarters has an idle animation on every level", q_idle)
	_check("rooms v3: grow room window rect + see-through window pixels on L1-L3", win_ok)
	var wb := RoomWindowView.load_biome("industrial")
	_check("rooms v3: window view loads the biome sky + far + mid strips", wb.tex.size() == 2 + ParallaxV2Backdrop.SKY_NAMES.size() and wb.tex.far != null)
	_check("rooms v3: window sky follows the hour (night 0 / day 2)", int(RoomWindowView.sky_for(1.0)[0]) == 0 and int(RoomWindowView.sky_for(12.0)[0]) == 2 and float(RoomWindowView.sky_for(1.0)[1]) == 1.0)
	var crew_ok := true
	for cid in V3Art.crew_ids():
		var sf := V3Art.crew_frames(cid)
		crew_ok = crew_ok and sf.has_animation("idle") and sf.has_animation("walk") and sf.has_animation("work") and sf.get_frame_count("walk") >= 6
	_check("rooms v3: every v3 crew has idle / walk / work clips", crew_ok)
	Features.set_override("features", "rooms_v3_review", false)
	_check("rooms v3: In Review sets are used only with rooms_v3_review on", V3Art.has_room("kitchen") and not V3Art.has_room("water"))
	Features.set_override("features", "rooms_v3_review", true)
	var hud: HUD = main.hud
	_check("rooms v3: HUD button shows with the switch", hud._interior_btn.visible)
	var n := Dev.rooms_v3_showcase(2)
	await wait(0.6)
	var panel: InteriorV3Panel = hud.panels.interior
	_check("rooms v3: GOD showcase opens the interior with v3 rooms", panel.is_open and n >= 3 and panel.cells.size() == Game.slot_count())
	var v3_cells := 0
	var right_level := true
	var actors := 0
	var pos_ok := true
	for slot in panel.cells:
		var c: RoomV3Cell = panel.cells[slot]
		if c.kind == "v3":
			v3_cells += 1
			right_level = right_level and str(c.data.file).begins_with("L%d" % clampi(c.level, 1, 3))
		actors += c.actors.size()
		for a in c.actors.values():
			pos_ok = pos_ok and (a as CrewV3Actor).spr.scale.is_equal_approx(Vector2.ONE * V3Art.CREW_SCALE) and not (a as CrewV3Actor).full
	_check("rooms v3: cells draw the level image (L%d)" % 2, v3_cells >= 3 and right_level)
	_check("rooms v3: crew aboard appear as v3 actors at 2/3 scale", actors > 0 and pos_ok)
	await wait(2.5)
	var moved := false
	for slot in panel.cells:
		for a in (panel.cells[slot] as RoomV3Cell).actors.values():
			moved = moved or (a as CrewV3Actor).clip() in ["walk", "work", "carrywalk", "talk", "eat", "drink", "idle", "construct"]
	_check("rooms v3: crew play their clips", moved)
	var wslot := Dev.room_window_preview(0, 1)
	await wait(0.5)
	var wcell: RoomV3Cell = panel.cells.get(wslot)
	_check("rooms v3: GOD window preview = grow room cell with the biome behind its window",
		wcell != null and wcell.kind == "v3" and wcell.window_view.visible and wcell.window_view.biome == RoomWindowView.biome_now() and wcell.window_view.rect.size.x > 10)
	await shot("rooms_v3_window")
	Dev.room_window_bg(false)
	_check("rooms v3: room_window_bg off = flat window light", not RoomWindowView.on())
	Dev.room_window_bg(true)
	await shot("rooms_v3_interior")
	# MV-724: crisp room-toned pixel shadow (same width), lighter crew grade, GOD buttons drive both tunes
	var old_a := 1.0 - (1.0 - 0.43) * (1.0 - 0.25)   # the MV-711 draw_circle shadow
	_check("rooms v3: crew shadow is lighter than MV-711 but clearly there", CrewV3Actor.shadow_alpha() > 0.35 and CrewV3Actor.shadow_alpha() < old_a)
	var widest := 0
	for r in CrewV3Actor.SHADOW_ROWS:
		widest = maxi(widest, int(r[1]))
	_check("rooms v3: crew shadow keeps its width", widest == int(CrewV3Actor.SHADOW_W))
	Dev.crew_v3_shadow(0.0)
	var none_a := CrewV3Actor.shadow_alpha()
	Dev.crew_v3_shadow(-1.0)
	Dev.crew_v3_grade(1.0)
	var g_full := CrewV3Actor.grade_k()
	Dev.crew_v3_grade(-1.0)
	Dev.crew_v3_lift(1.0)
	var lift_off := CrewV3Actor.lift_k()
	Dev.crew_v3_lift(-1.0)
	_check("rooms v3: crew colours lifted toward v2 by default, GOD x1 turns it off", lift_off == 1.0 and CrewV3Actor.lift_k() > 1.0)
	# MV-745: crew a bit lighter (lift 1.75) with a softened outline; GOD 0 = the old black outline, reaches the shader
	Dev.crew_v3_outline(0.0)
	var ol_off := CrewV3Actor.outline_k()
	var mat_ok := true
	for slot in panel.cells:
		for a in (panel.cells[slot] as RoomV3Cell).actors.values():
			mat_ok = mat_ok and is_zero_approx(float((a as CrewV3Actor)._mat.get_shader_parameter("soft_outline")))
	Dev.crew_v3_outline(-1.0)
	for slot in panel.cells:
		for a in (panel.cells[slot] as RoomV3Cell).actors.values():
			mat_ok = mat_ok and is_equal_approx(float((a as CrewV3Actor)._mat.get_shader_parameter("soft_outline")), CrewV3Actor.OUTLINE)
	_check("rooms v3: crew lighter (lift %.2f) + soft outline %.2f by default, GOD outline buttons reach the shader (MV-745)"
		% [CrewV3Actor.lift_k(), CrewV3Actor.outline_k()], is_equal_approx(CrewV3Actor.lift_k(), 1.75) and ol_off == 0.0
		and is_equal_approx(CrewV3Actor.outline_k(), 0.35) and mat_ok)
	_check("rooms v3: GOD crew shadow / grade buttons", none_a == 0.0 and g_full == 1.0 and CrewV3Actor.grade_k() < 1.0
		and is_equal_approx(CrewV3Actor.shadow_k(), CrewV3Actor.SHADOW))
	var first := -1
	for slot in panel.cells:
		if (panel.cells[slot] as RoomV3Cell).kind == "v3" and not (panel.cells[slot] as RoomV3Cell).data.get("hotspots", []).is_empty():
			first = slot
			break
	if first >= 0:
		var c: RoomV3Cell = panel.cells[first]
		var h: Dictionary = c.data.hotspots[0]
		var r: Array = h.rect
		var hit := panel.tap(c.position + Vector2(float(r[0]) + float(r[2]) * 0.5, float(r[1]) + float(r[3]) * 0.5))
		_check("rooms v3: tapping a hotspot selects the room and names the object", hit == first and c.selected_id != "" and panel.info.text.contains("> "))
		_check("rooms v3: open-room button is ready", not panel.open_btn.disabled)
	Dev.blackout(true)
	panel.refresh()
	await wait(0.3)
	var dark_ok := true
	for slot in panel.cells:
		var c: RoomV3Cell = panel.cells[slot]
		if c.kind == "v3":
			dark_ok = dark_ok and c.dark and c.bg.modulate != Color.WHITE
	_check("rooms v3: power-out darkens the v3 rooms (emergency lamp lit)", dark_ok)
	await shot("rooms_v3_powerout")
	Game.s.res.power = 50.0
	panel.close()
	await wait(0.2)
	main.hud.open_panel("god")
	var god = main.hud.panels.god
	god.tab = "veh"
	god.refresh()
	await wait(0.2)
	var labels := {}
	for row in god._list.get_children():
		for control in row.get_children():
			if control is Button:
				labels[control.text] = true
	_check("rooms v3: GOD vehicle tab has the v3 buttons", labels.has("เปิดภายในรถ v3") and labels.has("โชว์ L3") and labels.has("ห้อง v3: เปิด") and labels.has("เงาอ่อน x0.5") and labels.has("ย้อม 0.5") and labels.has("สว่าง x1.5"))
	god.close()
	Features.set_override("features", "rooms_v3", false)
	_check("rooms v3: switch off hides the HUD button and refuses to open", not hud._interior_btn.visible and not hud.open_interior())
	Features.layers.dev = overrides
	Features.changed.emit()
	Game.s = old_state
	Game.rooms_changed.emit()
	get_window().size = old_window
	await wait(0.3)


func _parallax_v2_test() -> void:
	var old_window := get_window().size
	var old_state: Dictionary = Game.s.duplicate(true)
	var overrides: Dictionary = Features.layers.dev.duplicate(true)
	Features.set_override("features", "parallax_v2", true)
	Game.force_weather("clear")
	get_window().size = Vector2i(405, 720)
	var bg: Background = main.background
	var all_built := true
	var heights := true
	for i in Data.BIOMES.size():
		var id: String = Data.BIOMES[i].id
		var g: Dictionary = bg.groups[id]
		all_built = all_built and g.has("v2") and bg.backdrop_kind(id) == "v2"
		if not g.has("v2"):
			continue
		var v2: ParallaxV2Backdrop = g.v2
		for key in ["far", "mid", "near", "road"]:
			var e: Dictionary = v2.layers[key]
			var px: Parallax2D = e.node
			var sp := px.get_child(0) as Sprite2D
			var d: int = e.d
			# strips are drawn at 1x (far/mid) or 2x density (near/road) and repeat on their own shown width
			heights = heights and sp.scale == Vector2.ONE / d and is_equal_approx(px.repeat_size.x, sp.texture.get_width() / float(d))
			if key == "mid" or key == "near":
				heights = heights and sp.position.y + sp.texture.get_height() / float(d) >= Background.ROAD_Y
		heights = heights and v2._sky_textures.size() == 4 and v2._sheets.size() == 3
	_check("parallax v2: every biome builds the v2 backdrop and it wins over legacy/modern art", all_built)
	_check("parallax v2: 1x/2x layer density, repeat widths and land reaching the road", heights)
	for i in Data.BIOMES.size():
		var id: String = Data.BIOMES[i].id
		Game.s.biome = i
		bg._on_biome_changed(i, true)
		Game.s.tod = 0.5
		var v2: ParallaxV2Backdrop = bg.groups[id].v2
		await wait(0.5)
		_check("parallax v2: %s shows only the v2 layers" % id, v2.is_visible_in_tree() and not (bg.groups[id].legacy[0] as CanvasItem).visible)
		var nodes := v2.get_child_count()
		v2.set_process(false)
		v2.preview_offset(0.0)
		v2.road_speed = 100.0
		v2._process(1.0)
		var rates := true
		for key in v2.layers:
			var e: Dictionary = v2.layers[key]
			rates = rates and is_equal_approx(float(e.offset), fposmod(100.0 * float(e.speed), e.node.repeat_size.x))
		_check("parallax v2: %s road speed drives .08/.25/.60/1.0 scroll" % id, rates)
		v2.preview_offset(0.0)
		v2.road_speed = 0.0
		v2._process(1.0)
		var parked := true
		for key in v2.layers:
			parked = parked and is_zero_approx(float(v2.layers[key].offset))
		_check("parallax v2: %s parked land stays still" % id, parked)
		v2.preview_offset(9999999.0)
		var snapped := true
		for key in v2.layers:
			var px: Parallax2D = v2.layers[key].node
			snapped = snapped and px.scroll_offset.x == roundf(px.scroll_offset.x) and absf(px.scroll_offset.x) <= px.repeat_size.x
		_check("parallax v2: %s long travel wraps on whole pixels" % id, snapped)
		v2.preview_offset(0.0)
		v2.set_process(true)
		for entry in [[0.25, "dawn", 1, "low"], [0.5, "day", 2, "sun"], [0.75, "dusk", 3, "low"], [0.0, "night", 0, "moon"]]:
			Game.s.tod = float(entry[0])
			v2.update_clock()
			_check("parallax v2: %s %s sky + %s on the pixel grid" % [id, entry[1], entry[3]], v2.sky_state == int(entry[2]) and v2.celestial_kind == str(entry[3]) and v2.celestial_position == v2.celestial_position.round())
			if entry[1] == "day" or entry[1] == "night":
				await wait(2.5)
				await shot("parallax_v2_%s_%s" % [id, entry[1]])
		_check("parallax v2: %s animation spawns no nodes" % id, v2.get_child_count() == nodes)
	# world_2x: the world viewport renders 2 px per art px, coordinates stay in art px
	Features.set_override("features", "world_2x", true)
	# MV-729: pass through portrait first so the landscape size is a real resize and the world reframes (the
	# retired desert backdrop test used to leave the window in this state before this check)
	# a live boss or a trailer left by earlier groups switches "auto" zoom to wide (world scale 1 = no 2x render), so
	# pin the normal zoom for these checks and put the tester's mode back after
	var zoom_keep: String = main.zoom_mode
	main.zoom_mode = "normal"
	get_window().size = Vector2i(405, 720)
	await wait(0.5)
	get_window().size = Vector2i(1280, 640)
	await wait(0.6)
	var ws: float = main.world_scale
	var k2: int = main.render_k
	var probe := Vector2(123, 77)
	_check("world 2x: viewport renders %dx (world scale %d) with art-px coordinates" % [k2, int(ws)],
		ws >= 2.0 and k2 == 2 and Vector2(main.world_vp.size) == main.vp_size() * k2
		and (k2 == 1 or main.world_vp.size_2d_override == Vector2i(main.vp_size()))
		and main.world_to_screen(main.screen_to_world(probe)).distance_to(probe) < 0.01)
	await wait(2.0)
	await shot("parallax_v2_world_2x")
	var cam0: Vector2 = main.camera.position
	Dev.world_2x(false)
	await wait(0.3)
	_check("world 2x: switch off renders 1:1 and keeps the camera framing", main.render_k == 1 and main.world_vp.size_2d_override == Vector2i.ZERO
		and Vector2(main.world_vp.size) == main.vp_size() and main.camera.position.distance_to(cam0) < 1.0)
	Dev.world_2x(true)
	main.zoom_mode = zoom_keep
	main._apply_world_scale()
	await wait(0.3)
	var v2i: ParallaxV2Backdrop = bg.groups[Data.BIOMES[int(Game.s.biome)].id].v2
	Features.set_override("features", "parallax_v2", false)
	_check("parallax v2: switch off restores the previous backdrop", not v2i.visible and bg.backdrop_kind(v2i.biome) != "v2")
	Features.set_override("features", "parallax_v2", true)
	Dev.parallax_v2_preview(0.75)
	_check("parallax v2: GOD preview turns the switch on at the asked time", Features.on("parallax_v2") and is_equal_approx(float(Game.s.tod), 0.75))
	main.hud.open_panel("god")
	var god = main.hud.panels.god
	god.tab = "world"
	god.refresh()
	await wait(0.2)
	var labels := {}
	for row in god._list.get_children():
		for control in row.get_children():
			if control is Button:
				labels[control.text] = true
	_check("parallax v2: GOD world tab has the v2 previews and switch", labels.has("v2 เช้า") and labels.has("v2 คืน") and labels.has("ฉาก v2: เปิด") and labels.has("โลก 2x: เปิด"))
	god.close()
	Features.layers.dev = overrides
	Features.changed.emit()
	Game.s = old_state
	Game.force_weather(str(old_state.get("weather", "clear")))
	bg._on_biome_changed(int(Game.s.biome), true)
	get_window().size = old_window
	await wait(0.3)


## MV-770 Weather v2: picked art loads, every weather draws through WeatherV2 (screen layers + backdrop slots),
## old particles stay off, rain slant follows the road speed, lightning / debris / hero ash spawn, switch off = old
func _weather_v2_test() -> void:
	var old_window := get_window().size
	var old_state: Dictionary = Game.s.duplicate(true)
	var overrides: Dictionary = Features.layers.dev.duplicate(true)
	Features.set_override("features", "parallax_v2", true)
	Features.set_override("features", "weather_v2", true)
	get_window().size = Vector2i(405, 720)
	Dev.set_tod(0.5)
	var fx: WeatherFX = main.weather
	var v2: WeatherV2 = fx.v2
	var groups := ["lightning", "fog_banks", "fog_float", "snow_drifts", "ash_banks", "sand_walls", "sand_debris", "flakes",
		"hero_snow", "ash", "char", "oc_wisp", "oc_lo", "rays", "shadows"]
	for gname in groups:
		_fold("weather v2: every art sheet loads with its pieces", WeatherV2.sheet_count(gname) > 0, gname)
	_fold_flush()
	_check("weather v2: flakes come in 4 size classes, fog banks split for the wave shader",
		(WeatherV2._sheets.flakes.classes as Array).size() == 4 and (WeatherV2._fog_tex.banks as Array).size() == WeatherV2.sheet_count("fog_banks"))
	var bg: Background = main.background
	var back: ParallaxV2Backdrop = bg.groups[Data.BIOMES[int(Game.s.biome)].id].v2
	_check("weather v2: the backdrop has the 5 weather slots between its strips", back.wx_slots.size() == 5
		and back.wx_slots.sky.get_index() < back.layers.far.node.get_index() and back.wx_slots.far.get_index() < back.layers.mid.node.get_index()
		and back.wx_slots.mid.get_index() < back.layers.near.node.get_index() and back.wx_slots.ground.get_index() > back.layers.road.node.get_index())
	_check("weather v2: under layer sits below the haze, hero layer above it", v2.under.get_index() < fx.haze.get_index() and v2.get_index() > fx.haze.get_index())
	for w in Data.WEATHER:
		Game.force_weather(w)
		await wait(0.5)
		var old_off: bool = not (fx.rain.emitting or fx.acid.emitting or fx.snow.emitting or fx.ash.emitting or fx.sand.emitting or fx.fog.emitting)
		_fold("weather v2: each weather switches WeatherV2 and keeps the old particles off", v2.weather == w and v2.visible and old_off, w)
		await shot("weather_v2_" + w)
	_fold_flush()
	Game.force_weather("storm")
	await wait(0.1)
	for i in 40:
		v2.step(0.1, 0.0, v2.vw * Vector2.RIGHT + v2.vh * Vector2.DOWN, Color.WHITE, 0.0)
	var parked := v2.slant
	for i in 40:
		v2.step(0.1, 180.0, v2.vw * Vector2.RIGHT + v2.vh * Vector2.DOWN, Color.WHITE, 0.0)
	_check("weather v2: rain leans further when the vehicle drives faster", v2.slant > parked + 0.3)
	v2.strike()
	_check("weather v2: a storm strike picks a PixelLab bolt", not v2.bolt.is_empty())
	Game.force_weather("sandstorm")
	await wait(0.1)
	v2._deb_next = 0.0
	v2._step_debris(0.016)
	_check("weather v2: sandstorm sends flying debris now and then (max 2)", v2._deb_live.size() == 1)
	for i in 30:
		v2._deb_next = 0.0
		v2._step_debris(0.001)
	_check("weather v2: never more than 2 debris pieces at once", v2._deb_live.size() == 2)
	Game.force_weather("ashfall")
	await wait(0.1)
	v2._hch_next = 0.0
	v2._step_hero_ash(0.016)
	_check("weather v2: ashfall sends a burning scrap past the camera", v2._hch_live.size() == 1)
	Game.force_weather("rain")
	Features.set_override("features", "weather_v2", false)
	await wait(0.3)
	_check("weather v2: switch off brings the old particles back", fx.rain.emitting and not v2.visible and not WeatherV2.active())
	Dev.weather_v2_preview("snow")
	await wait(0.3)
	_check("weather v2: GOD preview turns the switch on with the asked weather", Features.on("weather_v2") and str(Game.s.weather) == "snow" and v2.weather == "snow")
	main.hud.open_panel("god")
	var god = main.hud.panels.god
	god.tab = "main"
	god.refresh()
	await wait(0.2)
	var found := false
	for row in god._list.get_children():
		for control in row.get_children():
			if control is Button and control.text == "อากาศ v2: เปิด":
				found = true
	_check("weather v2: GOD main tab has the on/off button", found)
	god.close()
	Features.layers.dev = overrides
	Features.changed.emit()
	Game.s = old_state
	Game.force_weather(str(old_state.get("weather", "clear")))
	get_window().size = old_window
	await wait(0.3)


func _col_diff(im: Image, a: int, b: int) -> float:
	var d := 0.0
	for y in im.get_height():
		var p := im.get_pixel(a, y)
		var q := im.get_pixel(b, y)
		d += absf(p.r - q.r) + absf(p.g - q.g) + absf(p.b - q.b)
	return d


## MV-247: raw food. Hydroponics grows crops, mutated animals drop meat, the kitchen cooks crops / meat + water
## into food (and stops when they run out or the pantry is full); recipes use sensible inputs; switch off = old game
## MV-378: a save load turns the biome into a float; the beaten warlord must still open the checkpoint
func _checkpoint_test() -> void:
	var keep := {"biome": Game.s.biome, "km": Game.s.km, "vault_level": Game.s.vault_level, "beaten": (Game.s.combat.boss_beaten as Dictionary).duplicate(), "warlord_cd": Combat.warlord_cd}
	# Earlier boss tests can leave a retry cooldown; this fixture models a fresh load.
	Combat.warlord_cd = 0.0
	Game.s.biome = 0.0     # as JSON.parse_string hands it back
	Game.s.km = Data.biome_start_km(1)
	Game.s.vault_level = maxi(int(Game.s.vault_level), int(Data.biome(1).req))
	Game.s.combat.boss_beaten = {}
	_check("checkpoint: warlord blocks the road after a load", Game.at_checkpoint() and Combat.warlord_due())
	Combat.wave_is_warlord = true
	Combat._on_wave_cleared()
	Combat.wave_is_warlord = false
	_check("checkpoint: killing the warlord opens it (no respawn)", Combat.boss_beaten(0) and not Game.at_checkpoint() and not Combat.warlord_due())
	Game.s.combat.boss_beaten = {"0.0": true}     # a save written before the fix
	Game.s.biome = 0.0
	Game._migrate()
	_check("checkpoint: old saves with \"0.0\" keys are repaired", Combat.boss_beaten(0) and typeof(Game.s.biome) == TYPE_INT and not Game.at_checkpoint())
	Game.s.biome = int(keep.biome)
	Game.s.km = float(keep.km)
	Game.s.vault_level = int(keep.vault_level)
	Game.s.combat.boss_beaten = keep.beaten
	Combat.warlord_cd = float(keep.warlord_cd)
	Combat.wave_changed.emit()


func _raw_food_test() -> void:
	var res0: Dictionary = (Game.s.res as Dictionary).duplicate()
	_check("raw food: the switch is on by default", Data.raw_food())
	_check("raw food: every save has crops and meat", Game.s.res.has("crops") and Game.s.res.has("meat"))
	var kitchen := -1
	for i in Game.s.rooms.size():
		if Game.room(i).type == "kitchen" and not Game.is_site(i):
			kitchen = i
			break
	_check("raw food: the start layout has a kitchen", kitchen >= 0)
	if Game.room_workers(kitchen).is_empty():
		for d in Game.s.dwellers:
			if not Game.is_away(d) and Game.squad_role(d) < 0 and int(d.room) != Data.CAB_SLOT:
				Game.assign(d, kitchen)
				break
	var rate := Game.room_rate_pm(kitchen)
	var ins := Game.room_inputs_pm(kitchen, rate)
	var f := float(rate.get("food", 0.0))
	_check("raw food: the kitchen cooks crops/meat + water (%.2f food uses %.2f raw, %.2f water)" % [f, float(ins.get("raw", 0.0)), float(ins.get("water", 0.0))],
		f > 0.0 and is_equal_approx(float(ins.get("raw", 0.0)), f / Data.COOK_YIELD) and is_equal_approx(float(ins.get("water", 0.0)), f * Data.COOK_WATER))
	Game.s.res.water = 100.0
	Game.s.res.food = 0.0
	Game.s.res.crops = 0.0
	Game.s.res.meat = 0.0
	_check("raw food: no crops or meat = the kitchen makes nothing", Game._input_frac(rate, ins, 1.0) == 0.0)
	Game.s.res.crops = 40.0
	Game.s.res.meat = 20.0
	_check("raw food: stocked = full output", is_equal_approx(Game._input_frac(rate, ins, 1.0), 1.0))
	Game._use_inputs(ins, 1.0, 1.0)
	var used_c := 40.0 - float(Game.s.res.crops)
	var used_m := 20.0 - float(Game.s.res.meat)
	_check("raw food: crops and meat are used in proportion to stock (%.2f / %.2f)" % [used_c, used_m],
		used_c > 0.0 and used_m > 0.0 and absf(used_c - 2.0 * used_m) < 0.01 and absf(used_c + used_m - float(ins.raw)) < 0.01)
	Game.s.res.food = Game.cap("food")
	_check("raw food: a full pantry stops cooking (nothing wasted)", Game._input_frac(rate, ins, 1.0) == 0.0)
	# the real tick, run twice from the same state: with crops the kitchen adds food, with none it adds nothing
	Game.s.res.food = 20.0
	Game.s.res.meat = 0.0
	var orig: Dictionary = Game.s      # both runs on copies; the live save object goes back untouched
	Game.s = orig.duplicate(true)
	Game.s.res.crops = 40.0
	Game._simulate(30.0, true)
	var food_fed := float(Game.s.res.food)
	Game.s = orig.duplicate(true)
	Game.s.res.crops = 0.0
	Game._simulate(30.0, true)
	var food_empty := float(Game.s.res.food)
	Game.s = orig
	_check("raw food: the tick cooks crops into food (%.1f with crops, %.1f without)" % [food_fed, food_empty], food_fed > food_empty + 1.0)
	_check("raw food: hydroponics grows crops (switch off: food)", Data.room_produce("hydroponics").has("crops") and not Data.room_produce("hydroponics").has("food"))
	# recipes
	var kr := Data.recipes("kitchen").map(func(r): return str(r.id))
	var cook: Dictionary = Data.recipes("kitchen").filter(func(r): return r.id == "cook_meal")[0]
	_check("raw food: kitchen recipes cook crops / grill meat, no scrap", kr.has("grill_meat") and cook.cost.has("crops") and not cook.cost.has("scrap"))
	var sr := Data.recipes("science").map(func(r): return str(r.id))
	_check("raw food: science grows lab meat instead of making scrap out of power", sr.has("lab_meat") and not sr.has("refine"))
	var no_scrap := true
	for room_type in ["kitchen", "hydroponics", "medical", "refinery"]:
		for rec in Data.recipes(room_type):
			if room_type != "refinery" or rec.id == "biofuel":
				no_scrap = no_scrap and not (rec.cost as Dictionary).has("scrap")
	_check("raw food: food, medicine and biofuel recipes no longer use scrap", no_scrap)
	# hunting: animals drop meat, people / machines don't
	Game.s.res.meat = 0.0
	Combat._on_kill({"id": -1, "mob": "rad_wolf", "lvl": 5, "boss": false, "warlord": false, "elite": false, "x": 300.0, "y": 150.0, "mech": [], "scale": 1.0, "tint": ""})
	var wolf_meat := float(Game.s.res.meat)
	Combat._on_kill({"id": -2, "mob": "scav_raider", "lvl": 5, "boss": false, "warlord": false, "elite": false, "x": 300.0, "y": 150.0, "mech": [], "scale": 1.0, "tint": ""})
	_check("raw food: a rad-wolf kill gives meat (%.2f), a raider none" % wolf_meat, wolf_meat > 0.1 and is_equal_approx(float(Game.s.res.meat), wolf_meat))
	# UI
	_check("raw food: HUD shows crops and meat", main.hud.res_labels.has("crops") and main.hud.res_labels.has("meat"))
	Game.s.res.crops = 0.0
	Game.s.res.meat = 0.0
	main.open_closeup(kitchen)
	await wait(1.0)
	_check("raw food: the kitchen close-up warns when crops and meat run out", _find_text(main.hud.room_closeup, "พืชผลและเนื้อหมด"))
	await shot("raw_food_kitchen_empty")
	main.hud.room_closeup.close()
	await wait(0.4)
	Game.s.res.crops = 60.0
	Game.s.res.meat = 30.0
	await wait(0.4)
	await shot("raw_food_hud")
	# switch off: the old game
	Features.set_override("features", "raw_food", false)
	_check("raw food off: kitchen recipes use scrap again", (Data.recipes("kitchen").filter(func(r): return r.id == "cook_meal")[0].cost as Dictionary).has("scrap") and not Data.recipes("kitchen").any(func(r): return r.id == "grill_meat"))
	_check("raw food off: the kitchen cooks without inputs", Game.room_inputs_pm(kitchen, rate).is_empty() and Data.room_produce("hydroponics").has("food"))
	var food0 := float(Game.s.res.food)
	Game.s.res.food = 0.0
	Game.give_rewards({"meat": 10, "crops": 5})
	_check("raw food off: crop / meat rewards arrive as food", is_equal_approx(float(Game.s.res.food), 15.0))
	Game.s.res.food = food0
	Features.set_override("features", "raw_food", null)
	Game.s.res = res0
	Game.resources_changed.emit()


## MV-47: loot pity: never more than N-1 random drops in a row without Epic+ / Legendary+, switch + tune +
## GOD actions, tester drops don't count, JSON floats in the counter, the gear panel line
func _pity_test() -> void:
	Dev.pity_reset()
	Features.set_override("tune", "loot.pity_epic", 5.0)
	Features.set_override("tune", "loot.pity_legend", 20.0)
	var run_e := 0
	var run_l := 0
	var worst_e := 0
	var worst_l := 0
	for i in 400:
		var r := Loot.drop_rarity(0.0, 0)
		run_e = 0 if r >= 3 else run_e + 1
		run_l = 0 if r >= 4 else run_l + 1
		worst_e = maxi(worst_e, run_e)
		worst_l = maxi(worst_l, run_l)
	_check("pity: at most 4 drops in a row without Epic+ (tune 5)", worst_e <= 4)
	_check("pity: at most 19 drops in a row without Legendary+ (tune 20)", worst_l <= 19)
	Dev.pity_next(4)
	_check("pity: GOD next drop is Legendary+", Loot.pity_left(4) == 1 and Loot.drop_rarity(0.0, 0) >= 4 and int(Loot.pity().legend) == 0)
	Loot.pity().epic = 3.0     # a save from JSON gives floats
	_check("pity: float counter from a save", Loot.pity_left(3) == 2)
	Dev.pity_next(3)
	var before := int(Loot.pity().epic)
	Dev.drop_gear(0, 3)
	_check("pity: GOD drops don't move the counter", int(Loot.pity().epic) == before)
	Features.set_override("features", "loot_pity", false)
	for i in 30:
		Loot.drop_rarity(0.0, 0)
	_check("pity: switch off = plain rolls, counter kept", int(Loot.pity().epic) == before)
	Features.set_override("features", "loot_pity", null)
	Dev.pity_reset()
	_check("pity: GOD reset", int(Loot.pity().epic) == 0 and int(Loot.pity().legend) == 0 and Loot.pity_left(3) == 5)
	var inv = main.hud.panels.inventory
	inv.tab = "gear"
	inv.pick_slot = ""
	inv.detail_uid = -1
	inv.open()
	await wait(0.3)
	var line = inv.find_child("PityLine", true, false)
	_check("pity: gear panel shows the guarantee", line != null and str(line.text).contains("5"))
	await shot("loot_pity")
	inv.close()
	Features.set_override("tune", "loot.pity_epic", null)
	Features.set_override("tune", "loot.pity_legend", null)
	_check("pity: default tune 40 / 150", Loot.pity_need(3) == 40 and Loot.pity_need(4) == 150)


## waits (up to max_s) until cond() is true
func _wait_for(cond: Callable, max_s: float) -> void:
	var t := 0.0
	while t < max_s and not cond.call():
		await wait(0.02)
		t += 0.02


## MV-517: monsters drawn bigger: whole-number scale per kind for every mob / boss sprite, boss > elite > normal,
## raiders from the crew sheet one step smaller, everything fits the fight zone, the GOD lineup on screen at its stop
## spots (hp bar + crown included), tune steps down when too big, switch off = the old size
func _enemy_size_test() -> void:
	var cv: CombatView = main.combat_view
	Features.set_override("features", "enemies_v2", false)    # MV-517 checks the old whole-number sprites
	Features.set_override("features", "bosses_v2", false)     # (old boss sprites too, MV-718)
	_no_events()
	Dev.kill_enemies()
	await wait(0.4)
	var dims := func(sprite: String) -> Vector2:
		if sprite.begins_with("dw_"):
			return Vector2(Atlas.DW_W, Atlas.DW_H)
		var r: Array = Atlas.regions[sprite + "_0"]
		return Vector2(float(r[2]), float(r[3]))
	var whole := true
	var grows := true
	var fits := true
	var people := true
	var max_elite := Vector2.ZERO
	var max_normal := Vector2.ZERO
	for id in Combat.MOBS:
		var sp: String = Combat.MOBS[id].sprite
		var d: Vector2 = dims.call(sp)
		var sn := CombatView.enemy_scale({"sprite": sp}, d.x, d.y)
		var se := CombatView.enemy_scale({"sprite": sp, "elite": true}, d.x, d.y)
		whole = whole and sn >= 1 and se >= 1
		grows = grows and se > sn
		fits = fits and d.x * se <= CombatView.FIGHT_W and d.y * se <= CombatView.FIGHT_H
		if sp.begins_with("dw_"):
			people = people and sn == 1 and se == 2
		else:
			people = people and sn == 2 and se == 3
		max_elite = max_elite.max(d * se)
		max_normal = max_normal.max(d * sn)
	var min_boss := Vector2(INF, INF)
	var boss_kinds := true
	for bd in Combat.BOSSES.values() + Combat.WAVE_BOSSES.values():
		var d: Vector2 = dims.call(str(bd.sprite))
		var sb := CombatView.enemy_scale({"sprite": bd.sprite, "boss": true}, d.x, d.y)
		var sw := CombatView.enemy_scale({"sprite": bd.sprite, "boss": true, "warlord": true}, d.x, d.y)
		whole = whole and sb >= 1 and sw >= sb
		fits = fits and d.x * sw <= CombatView.FIGHT_W and d.y * sw <= CombatView.FIGHT_H
		boss_kinds = boss_kinds and sb == 3 and sw == 3
		min_boss = min_boss.min(d * sb)
	_check("enemy size: whole-number scales, normal x2 / elite x3 / boss + warlord x3, raiders one step smaller", whole and people and boss_kinds)
	_check("enemy size: every elite bigger than the same mob as a normal", grows)
	_check("enemy size: smallest boss %s taller and wider than the biggest elite %s" % [min_boss, max_elite],
		min_boss.x > max_elite.x and min_boss.y > max_elite.y and max_elite.y > Atlas.DW_H)
	_check("enemy size: every kind fits the fight zone (%dx%d)" % [CombatView.FIGHT_W, CombatView.FIGHT_H], fits)
	# the GOD lineup: a normal, an elite and the boss, real enemies
	main.set_zoom_mode("auto")
	Dev.enemy_size_preview("lineup")
	await _wait_for(func(): return cv.enemy_nodes.size() >= 3, 4.0)
	await wait(0.6)
	var by_kind := {}
	for e in Combat.enemies:
		var node = cv.enemy_nodes.get(int(e.id))
		if node:
			by_kind[CombatView.size_kind(e)] = [e, node]
	_check("enemy size: GOD lineup spawns normal + elite + boss", by_kind.has("normal") and by_kind.has("elite") and by_kind.has("boss"))
	var sizes_ok := by_kind.size() == 3
	var on_screen := true
	var vp: Vector2 = main.vp_size()
	var view := Rect2(main.camera.get_screen_center_position() - vp * 0.5, vp)
	for k in by_kind:
		var e: Dictionary = by_kind[k][0]
		var node = by_kind[k][1]
		sizes_ok = sizes_ok and node.z_index == (4 if node.is_boss else 5) and node.spr.scale == Vector2(node.size, node.size) and node.size == {"normal": 2, "elite": 3, "boss": 3}[k]
		# where it ends up: its stop spot behind the truck, hp bar (+ crown for a boss) above the head
		var stop: Vector2 = node.place(CombatView.sim_to_view(Vector2(float(e.stop_x), float(e.y))))
		var r: Rect2 = node.sprite_rect()
		r.position += stop - node.position
		r = r.expand(r.position + Vector2(0, -(25.0 if node.is_boss else 6.0)))
		var g := Rect2(cv.to_global(r.position), r.size)
		var ok := view.encloses(g) and r.end.x <= CombatView.fight_right() + 0.5
		if not ok:
			print("[autotest] enemy size: %s at %s off the view %s" % [k, g, view])
		on_screen = on_screen and ok
	_check("enemy size: lineup drawn at x2 / x3 / x3", sizes_ok)
	_check("enemy size: lineup at its stop spots stays on screen (view %s)" % view, on_screen)
	await shot("enemy_size_lineup")
	# too big for the fight zone: a x4 boss steps down instead of hanging off the screen
	Features.set_override("tune", "enemy_size.boss", 4.0)
	var wide_boss := CombatView.enemy_scale({"sprite": "boss_scorpion", "boss": true}, 48.0, 28.0)
	Features.set_override("tune", "enemy_size.boss", null)
	Features.set_override("tune", "enemy_size.normal", 3.0)
	var tuned := CombatView.enemy_scale({"sprite": "en_rat"}, 16.0, 10.0)
	Features.set_override("tune", "enemy_size.normal", null)
	_check("enemy size: tune enemy_size.* (x4 boss steps down to %d, normal x%d)" % [wide_boss, tuned], wide_boss == 3 and tuned == 3)
	# switch off = the old size, road zombies included
	Dev.kill_enemies()
	await wait(0.4)
	Features.set_override("features", "enemy_size", false)
	Dev.enemy_size_preview("normal")
	await _wait_for(func(): return cv.enemy_nodes.size() >= 1, 3.0)
	var off_ok := cv.enemy_nodes.size() >= 1
	for node in cv.enemy_nodes.values():
		off_ok = off_ok and node.size == 1 and node.spr.scale == Vector2.ONE
	_check("enemy size: switch off = original size", off_ok and CombatView.enemy_scale({"boss": true}, 48.0, 48.0) == 1)
	Features.set_override("features", "enemy_size", null)
	Dev.kill_enemies()
	await wait(0.4)
	Features.set_override("features", "bosses_v2", null)
	Features.set_override("features", "enemies_v2", null)


## MV-387: boss / warlord / elite entrances: the HUD band with the name, drop-in + landing in the world, elites
## without a band, never takes taps, switch off, tune, GOD previews
func _boss_intro_test() -> void:
	var intro: BossIntro = main.hud.boss_intro
	var cv: CombatView = main.combat_view
	_no_events()
	Dev.kill_enemies()
	await wait(0.4)
	cv.last_entrance = ""
	Dev.spawn_boss("warlord")
	await _wait_for(func(): return cv.last_entrance != "", 3.0)
	var b := Combat.current_boss()
	var n = cv.enemy_nodes.get(int(b.get("id", -1)))
	_check("boss intro: warlord drops in from above", cv.last_entrance == "warlord" and n != null and float(n.drop) > 0.0)
	await wait(0.15)
	_check("boss intro: warlord WARNING band with its name (%s)" % intro._name.text, intro.visible and intro.kind == "warlord"
		and not b.is_empty() and intro._name.text.contains(str(b.name)))
	_check("boss intro: the band never takes taps", intro.mouse_filter == Control.MOUSE_FILTER_IGNORE
		and intro._name.mouse_filter == Control.MOUSE_FILTER_IGNORE and intro._title.mouse_filter == Control.MOUSE_FILTER_IGNORE)
	await shot("boss_intro_warlord")
	await wait(0.4)
	_check("boss intro: warlord landed", n != null and is_instance_valid(n) and float(n.drop) == 0.0)
	await shot("boss_intro_warlord_landed")
	await _wait_for(func(): return not intro.visible, 4.0)
	_check("boss intro: band goes away on its own", not intro.visible and intro.kind == "")
	# a mutant boss: the smaller band
	Dev.kill_enemies()
	await wait(0.4)
	cv.last_entrance = ""
	Dev.spawn_boss(str(Combat.WAVE_BOSSES.keys()[0]))
	await _wait_for(func(): return cv.last_entrance != "", 3.0)
	await wait(0.15)
	_check("boss intro: mutant boss gets the BOSS band", cv.last_entrance == "boss" and intro.visible and intro.kind == "boss")
	await shot("boss_intro_boss")
	await _wait_for(func(): return not intro.visible, 4.0)
	# elites: world cue only
	Dev.kill_enemies()
	await wait(0.4)
	cv.last_entrance = ""
	Dev.spawn_elites(1)
	await _wait_for(func(): return cv.last_entrance != "", 3.0)
	_check("boss intro: elite gets a glint, no band", cv.last_entrance == "elite" and not intro.visible)
	# switch off
	Dev.kill_enemies()
	await wait(0.4)
	Features.set_override("features", "boss_intro", false)
	cv.last_entrance = ""
	Dev.spawn_boss("warlord")
	await wait(1.2)
	_check("boss intro: switch off = no entrance", cv.last_entrance == "" and not intro.visible and not Combat.current_boss().is_empty())
	Features.set_override("features", "boss_intro", null)
	Dev.kill_enemies()
	await wait(0.4)
	# GOD previews + tune
	Features.set_override("tune", "boss_intro.time", 0.5)
	Dev.entrance_preview("warlord")
	_check("boss intro: GOD preview + tune boss_intro.time", intro.kind == "warlord" and is_equal_approx(intro._dur, 1.3) and cv.last_entrance == "warlord")
	Features.set_override("tune", "boss_intro.time", null)
	Dev.entrance_preview("elite")
	_check("boss intro: GOD elite preview", cv.last_entrance == "elite")
	await _wait_for(func(): return not intro.visible, 4.0)
	Dev.kill_enemies()
	await wait(0.4)


## MV-388 phase 1: wheel redraws keep their sizes / phases, the static shell details are in the atlas, leaf springs
## sit over every road wheel (main + trailers), give way to the coil-overs and the tracks, none on rails, switch off
## MV-462 cozy roof: the nine parts at their spec sizes, the roof parts / old roof follow the switch on every
## chassis, the deck art follows it at every level, and the roof deck keeps its stats
func _cozy_roof_test() -> void:
	var v: Vehicle = main.vehicle
	var sizes := {"prop_roof_water_tank": [32, 20], "prop_roof_satellite_dish": [16, 17], "prop_roof_planter_tray": [14, 17],
		"prop_roof_deck_frame": [76, 60], "prop_roof_patched_awning": [38, 22], "prop_roof_bench_blanket": [24, 7],
		"prop_roof_glass_windbreak": [22, 16], "prop_roof_caged_lamp": [6, 12], "prop_roof_water_can": [9, 14],
		"mod_roof_deck_cozy_1": [76, 60], "mod_roof_deck_cozy_2": [76, 60], "mod_roof_deck_cozy_3": [76, 60],
		"roof_legacy_van": [146, 38], "roof_legacy_bus": [146, 38], "roof_legacy_rig": [146, 38], "roof_legacy_train": [146, 38]}
	var ok := true
	for k in sizes:
		var r = Atlas.regions.get(k)
		if r == null or int(r[2]) != int(sizes[k][0]) or int(r[3]) != int(sizes[k][1]):
			ok = false
			print("[autotest] cozy roof sprite wrong: %s %s" % [k, str(r)])
	_check("cozy roof: 9 parts, 3 deck levels and 4 old-roof sprites at their sizes", ok)
	var was_mods: Dictionary = Game.s.mods.duplicate(true)
	var was_tier := Game.tier()
	var was_tr := Game.trailers()
	var cozy := ["prop_roof_planter_tray", "prop_roof_planter_tray", "prop_roof_water_tank", "prop_roof_satellite_dish"]
	Dev.set_trailers(0)
	for t in ["van", "bus", "rig", "train"]:
		Dev.set_tier(t)
		await wait(0.1)
		Dev.cozy_roof_switch(true)
		await wait(0.05)
		var on_parts := v.sprite_regions(true)
		on_parts.sort()
		var want := cozy.duplicate()
		want.sort()
		Dev.cozy_roof_switch(false)
		await wait(0.05)
		_check("cozy roof %s: switch on = tank, dish, 2 trays; off = the old roof (%s / %s)" % [t, str(on_parts), str(v.sprite_regions(true))],
			on_parts == want and v.sprite_regions(true) == ["roof_legacy_" + t])
	Dev.cozy_roof_switch(true)
	Dev.set_tier("rig")
	await wait(0.1)
	for lv in [1, 2, 3]:
		Dev.roof_deck_preview(lv)
		await wait(0.05)
		_check("cozy roof: deck Lv%d uses the cozy art" % lv, v.sprite_regions(false).has("mod_roof_deck_cozy_%d" % lv))
		if lv == 3:
			await shot("cozy_roof_rig_deck3")
		Dev.cozy_roof_switch(false)
		await wait(0.05)
		_check("cozy roof: switch off = the old deck Lv%d" % lv, v.sprite_regions(false).has("mod_roof_deck_%d" % lv)
			and not v.sprite_regions(false).has("mod_roof_deck_cozy_%d" % lv))
		Dev.cozy_roof_switch(true)
		await wait(0.05)
	_check("cozy roof: the deck keeps its height (lift %d)" % int(Vehicle.deck_lift()), Vehicle.deck_lift() == float(Vehicle.ROOF_DECK_H))
	Dev.roof_deck_preview(0)
	await wait(0.05)
	_check("cozy roof: no deck sprite at Lv0", not v.sprite_regions(false).any(func(r): return str(r).begins_with("mod_roof_deck")))
	await shot("cozy_roof_rig")
	Features.set_override("features", "cozy_roof", null)
	Game.s.mods = was_mods
	Mods.mods_changed.emit()
	Dev.set_tier(was_tier)
	Dev.set_trailers(was_tr)
	await wait(0.1)


func _exterior_mods_test() -> void:
	Features.set_override("features", "road_train", false)   # MV-721: this test covers the old 4-vehicle ladder
	var v: Vehicle = main.vehicle
	var m: ExteriorModMotion = v.mod_motion
	var state: Dictionary = Game.s.duplicate(true)
	var overrides: Dictionary = Features.layers.dev.duplicate(true)
	var saved_view := v.xray
	Features.set_override("features", "exterior_mod_ambience", true)
	Features.set_override("features", "cozy_roof", true)
	Features.set_override("features", "world_v2", false)   # the old van's mods (world v2 phase 1 hides them)
	Game.s.traveling = false
	Game.s.weather = "clear"
	m.set_process(false) # explicit phase steps below; no timing race against the renderer
	var contracts: Array = JSON.parse_string(FileAccess.get_file_as_string("res://tools/art/exterior_mods/contracts.json"))
	var cells := 0
	var sizes_ok := true
	for spec in contracts:
		for f in int(spec.frames.count):
			var key := str(spec.id) if int(spec.frames.count) == 1 else "%s_%d" % [spec.id, f]
			var r: Array = Atlas.regions.get(key, [])
			sizes_ok = sizes_ok and r.size() == 4 and int(r[2]) == int(spec.size[0]) and int(r[3]) == int(spec.size[1])
			cells += 1
	_check("exterior mods: 40 contracts / 110 exact-sized atlas cells", sizes_ok and contracts.size() == 40 and cells == 110)
	_check("exterior mods: atlas stays within the five-floor staging budget", Atlas.sheet.get_width() == 2048 and Atlas.sheet.get_height() <= 2816)
	var matrix_ok := true
	for tier in Data.TIER_ORDER:
		Dev.set_tier(tier)
		for trailers in Data.MAX_TRAILERS + 1:
			Dev.set_trailers(trailers)
			for lv in range(1, 4):
				for id in Mods.MODS:
					Game.s.mods[id] = mini(lv, int(Mods.MODS[id].max))
				Game.s.mods.tracks = 1 if lv == 3 else 0
				Mods.mods_changed.emit()
				var rail: bool = Data.VEHICLES[tier].rail
				var expected_rims: int = 0 if rail or lv == 1 else int(Data.VEHICLES[tier].wheels.size()) + trailers * 2
				if not rail and lv == 3: expected_rims -= int(Data.VEHICLES[tier].wheels.size()) - 1
				# wait for the rebuild (frame-paced, not a fixed 0.03 s: a slow CI frame failed it now and then)
				for _t in 20:
					await wait(0.03)
					if m.rims.size() == expected_rims and v.tracks.visible == (not rail and lv == 3):
						break
				matrix_ok = matrix_ok and m.rims.size() == expected_rims and v.tracks.visible == (not rail and lv == 3)
				var armor_cues := v.sprite_regions(false).count("prop_ext_armor_lv1")
				matrix_ok = matrix_ok and armor_cues == (2 if lv == 1 else 0)
				for xr in [false, true]:
					v.set_xray(xr)
					matrix_ok = matrix_ok and m.pool.size() == 12 and m.active_fx() == 0
				if trailers == 0 and lv == 2:
					await shot("exterior_mods_" + tier)
	_check("exterior mods: all chassis, 0-max trailers, all levels, cutaway/closed, rail/track/rim precedence", matrix_ok)
	var floors_ok := true
	for tier in Data.TIER_ORDER:
		Dev.set_tier(tier)
		Dev.set_trailers(0)
		for vault_level in [1, 2, 4, 6]:
			Dev.set_vault(vault_level)
			await wait(0.08)
			floors_ok = floors_ok and v.floors == Game.floors() and not m._roof.is_empty()
			floors_ok = floors_ok and m._roof.sprite.position == Vector2(200, v.roof_y() - 18)
			floors_ok = floors_ok and is_instance_valid(m._catcher) and m._catcher.position == Vector2(146, v.roof_y() - 36)
			# MV-567: the rear-wall vault turret hangs the same drop under the roof on every height (was fixed at 4 floors)
			floors_ok = floors_ok and main.combat_view.turret.position == Vehicle.TURRET_POS + Vector2(0, v.roof_y() - Vehicle.ROOF_Y)
			if vault_level == 6: await shot("exterior_mods_five_floors_" + tier)
	_check("exterior mods: roof bindings follow every chassis at Vault 1/2/4/6 up to five floors", floors_ok)
	Dev.set_tier("van")
	Dev.set_vault(1)
	await wait(0.1)
	var ghost_ok := v.preview_next_floor(0.5)
	var lifted_at: Vector2 = m._roof.sprite.position + Vector2(24, 7)
	_check("exterior mods: muzzle follows the lifted roof during next-floor preview", ghost_ok and m.roof_shot() == v.body.to_global(lifted_at))
	v._clear_floor_ghost()
	Dev.set_tier("rig")
	Dev.set_trailers(0)
	Game.s.mods.tracks = 0
	Game.s.mods.armor_plates = 3
	Mods.mods_changed.emit()
	v.set_xray(true)
	await wait(0.3)
	v._speed = 0.0
	m.rebuild()
	var baseline: Dictionary = Game.s.duplicate(true)
	var muzzle := m.roof_shot()
	m._tick(0.06)
	_check("exterior mods: real roof-shot hook starts 1px recoil at the visible muzzle", not m._roof.is_empty() and int(m._roof.frame) == 1
		and muzzle == v.body.to_global(Vector2(224, v.roof_y() - 11)))
	m._tick(0.3)
	_check("exterior mods: recoil returns to rest without queued shots", int(m._roof.frame) == 0 and float(m._roof.time) < 0.0)
	var phase: float = float(m._roof.time)
	m._notification(Node.NOTIFICATION_WM_WINDOW_FOCUS_OUT)
	m._process(2.0)
	_check("exterior mods: hidden application freezes cosmetic phase", float(m._roof.time) == phase)
	m._notification(Node.NOTIFICATION_WM_WINDOW_FOCUS_IN)
	# An offscreen owner retains both its delay and phase, with no catch-up jump on return.
	var turret: Sprite2D = m._roof.sprite
	var pos := turret.position
	turret.position += Vector2(10000, 0)
	m._roof.time = 0.05
	m._tick(0.1)
	_check("exterior mods: offscreen owner freezes phase", is_equal_approx(float(m._roof.time), 0.05))
	turret.position = pos
	for r in m.rims:
		r.wheel.pause()
		r.wheel.frame = 2
	m._tick(0.0)
	_check("exterior mods: rim phase samples tyre, including while parked", m.rims.size() == 3 and m.rims.all(func(r): return int(r.frame) == 2))
	m.rebuild()
	Game.s.weather = "acid_rain"
	_check("exterior mods: acid rain has no collection runoff or dry grit", not m.runoff_now() and not m.grit_now(true))
	Game.s.weather = "rain"
	_check("exterior mods: normal rain drains behind the receiving tank", m.runoff_now() and m.pool[0].sprite.get_parent() == m._water_root)
	Game.s.weather = "clear"
	m.rebuild()
	_check("exterior mods: parked tyre makes no grit", not m.grit_now(false))
	_check("exterior mods: driving dry tyre can make contact grit", m.grit_now(true))
	Features.set_override("tune", "mods.fx_cap", 1.0)
	m.grit_now(true) # changing a feature/tune rebuilds bindings and clears the earlier fixture
	m.roof_shot()
	_check("exterior mods: combat reclaims ambient capacity and stays within cap", m.active_fx() <= 1 and m.pool.any(func(p): return float(p.time) >= 0.0 and bool(p.combat)))
	m.rebuild()
	Game.s.weather = "rain"
	var had_runoff := m.runoff_now()
	m.roof_shot()
	_check("exterior mods: capped combat also reclaims the separate rain layer", had_runoff and m.active_fx() == 1 and float(m.pool[0].time) < 0.0
		and m.pool.any(func(p): return float(p.time) >= 0.0 and bool(p.combat)))
	Game.s.weather = "clear"
	Features.set_override("tune", "mods.fx_cap", null)
	m.rebuild()
	var plate := v.body.to_global(Vector2(250, 220))
	_check("exterior mods: real plate intersection accepts a contact, room hit rejects it", m.armor_hit(plate) and not m.armor_hit(v.body.to_global(Vector2(100, 220))))
	m.rebuild()
	m.preview("ram")
	m.preview("shot")
	m.preview("motion")
	_check("exterior mods: rendering hooks do not change simulation/save data", Game.s == baseline)
	var nodes := m.get_child_count()
	for i in 8: m.rebuild()
	_check("exterior mods: repeated rebuilds reuse the fixed transient pool", m.get_child_count() == nodes and m.pool.size() == 12 and m.active_fx() == 0)
	Dev.exterior_mod_switch(false)
	_check("exterior mods: feature off clears motion, rim overlays and transient FX", m.bindings.is_empty() and m.rims.is_empty() and m.active_fx() == 0 and not m.preview("shot"))
	Dev.exterior_mod_switch(true)
	Dev.mods_all(false)
	await wait(0.05)
	_check("exterior mods: uninstall leaves no old bindings or level cues", m.bindings.is_empty() and m.rims.is_empty() and m.active_fx() == 0
		and not v.sprite_regions(false).has("prop_ext_armor_lv1"))
	Game.s = state
	Features.layers.dev = overrides
	Features.changed.emit()
	v.rebuild()
	m.set_process(true)
	v.set_xray(saved_view)
	Game.weather_changed.emit(str(Game.s.weather))
	Features.set_override("features", "road_train", null)


## MV-566: finer exterior mod art (*_fine) swaps in with the switch and keeps every size / anchor
func _mod_detail_fine_test() -> void:
	var v: Vehicle = main.vehicle
	var bases := ["mod_spike_ram_1", "mod_spike_ram_2", "mod_spike_ram_3", "mod_roof_turret_1", "mod_roof_turret_2",
		"mod_roof_turret_3", "mod_shock_1", "mod_shock_2", "mod_shock_3", "mod_fuel_tank", "mod_tracks_0", "mod_tracks_1",
		"mod_tracks_2", "mod_tracks_3", "mod_armor_wall", "mod_solar_cover", "mod_rad_shield", "mod_rain_catcher", "mod_heater"]
	var ok := true
	for b in bases:
		var r0 = Atlas.regions.get(b)
		var r1 = Atlas.regions.get(b + "_fine")
		if r0 == null or r1 == null or int(r0[2]) != int(r1[2]) or int(r0[3]) != int(r1[3]):
			ok = false
			print("[autotest] fine mod sprite wrong: %s %s / %s" % [b, str(r0), str(r1)])
	_check("mod detail: 19 fine sprites at the size of their originals", ok)
	var was_mods: Dictionary = Game.s.mods.duplicate(true)
	var was_tier := Game.tier()
	var was_tr := Game.trailers()
	Features.set_override("features", "exterior_mod_ambience", true)
	Dev.set_trailers(0)
	for t in ["van", "rig"]:
		Dev.set_tier(t)
		Dev.mods_all(true)
		await wait(0.1)
		for on in [true, false]:
			Dev.mod_detail_fine_switch(on)
			await wait(0.05)
			var mods := v._mods_root.get_children().filter(func(m): return not m.is_queued_for_deletion() and m.has_meta("art"))
			var good := mods.size() > 0
			for m in mods:
				var art := str(m.get_meta("art"))
				var want := str(m.get_meta("region")) + ("_fine" if on and Atlas.has(str(m.get_meta("region")) + "_fine") else "")
				var at: AtlasTexture = m.texture
				if art != want or at.region.size != Atlas.tex(str(m.get_meta("region"))).region.size:
					good = false
			var fine_n := mods.filter(func(m): return str(m.get_meta("art")).ends_with("_fine")).size()
			_check("mod detail %s: switch %s = %d of %d mod sprites fine, tracks %s" % [t, "on" if on else "off", fine_n, mods.size(),
				"fine" if v.tracks.sprite_frames == Atlas.track_frames(true) else "old"],
				good and (fine_n > 0) == on and (v.tracks.sprite_frames == Atlas.track_frames(true)) == on)
			# MV-565 motion strips that replace a whole mod texture are cut from the same art
			var strips: Array = v.mod_motion.bindings.map(func(b): return str(b.prefix)).filter(func(p):
				return p.begins_with("anim_ext_turret") or p.begins_with("anim_ext_shock") or p.begins_with("anim_ext_heater_cap") or p.begins_with("anim_ext_catcher_hem"))
			_check("mod detail %s: switch %s = motion strips %s" % [t, "on" if on else "off", str(strips)],
				strips.size() > 0 and strips.all(func(p): return p.ends_with("_fine") == on))
			if on:
				await shot("mod_detail_fine_" + t)
	Features.set_override("features", "exterior_mod_ambience", null)
	Features.set_override("features", "mod_detail_fine", null)
	Game.s.mods = was_mods
	Mods.mods_changed.emit()
	Dev.set_tier(was_tier)
	Dev.set_trailers(was_tr)
	await wait(0.1)


func _vehicle_detail_test() -> void:
	var v: Vehicle = main.vehicle
	var sizes := {"wheel_0": [32, 32], "wheel_3": [32, 32], "bwheel_0": [32, 32], "bwheel_3": [32, 32], "rwheel_0": [20, 20],
		"rwheel_3": [20, 20], "decal_car_pillar_wear": [6, 52], "decal_car_weld_patch": [12, 8], "decal_car_tank_detail": [54, 12],
		"prop_car_leaf_spring": [32, 10], "decal_car_lamp_cage": [2, 6], "decal_train_bogie_detail": [44, 6]}
	var ok := true
	for k in sizes:
		var r = Atlas.regions.get(k)
		if r == null or int(r[2]) != int(sizes[k][0]) or int(r[3]) != int(sizes[k][1]):
			ok = false
			print("[autotest] detail sprite wrong: %s %s" % [k, str(r)])
	_check("vehicle detail: wheels + 6 detail sprites at their spec sizes", ok and Atlas.wheel_frames(false).get_frame_count("default") == 4
		and Atlas.rail_wheel_frames().get_frame_count("default") == 4)
	# MV-528: the van-reference fittings are their own sprites and are baked into the cut-away and closed shells
	var fit := {"decal_vehicle_pillar_joint": [[38, 204, "van bus rig"], [218, 148, "trailer wagon"]],
		"decal_vehicle_roof_seam": [[216, 148, "van"], [216, 92, "bus"], [216, 36, "rig train"], [206, 148, "trailer wagon"]],
		"decal_vehicle_fuel_cap": [[74, 274, "van bus rig"]], "decal_van_door_hardware": [[16, 185, "van"]],
		"decal_bus_service_vent": [[20, 182, "bus"]], "decal_rig_door_latch": [[26, 214, "rig"]],
		"decal_train_access_hinges": [[10, 118, "train"]]}
	var sheet: Image = Atlas.sheet.get_image()
	var baked := 0
	var fit_ok := true
	for k in fit:
		var fr = Atlas.regions.get(k)
		if fr == null:
			fit_ok = false
			continue
		var part := sheet.get_region(Rect2i(int(fr[0]), int(fr[1]), int(fr[2]), int(fr[3])))
		for at in fit[k]:
			for t in str(at[2]).split(" "):
				for pre in ["veh_", "ext_"]:
					var sr = Atlas.regions[pre + t]
					var got := sheet.get_region(Rect2i(int(sr[0]) + int(at[0]), int(sr[1]) + int(at[1]), int(fr[2]), int(fr[3])))
					if got.get_data() == part.get_data():
						baked += 1
					else:
						fit_ok = false
						print("[autotest] MV-528 fitting not baked: %s on %s%s" % [k, pre, t])
	_check("vehicle detail: 7 van-reference fittings baked into every shell (%d placements)" % baked, fit_ok and baked == 36)
	var was_mods: Dictionary = Game.s.mods.duplicate(true)
	var was_tier := Game.tier()
	var was_tr := Game.trailers()
	for id in ["suspension", "tracks"]:
		Game.s.mods[id] = 0
	var cab_crew: int = Game.s.dwellers.filter(func(d): return int(d.room) == Data.CAB_SLOT).size()
	Dev.set_tier("rig")
	Dev.set_trailers(0)
	await wait(0.2)
	_check("god: changing tier / trailers keeps the cab crew in the cab (%d)" % cab_crew,
		Game.s.dwellers.filter(func(d): return int(d.room) == Data.CAB_SLOT).size() == cab_crew)
	_check("vehicle detail: a leaf spring over each of the rig's 3 road wheels (%d)" % v.leaf_springs(), v.leaf_springs() == 3)
	Dev.set_trailers(1)
	await wait(0.2)
	_check("vehicle detail: + 2 on a trailer (%d)" % v.leaf_springs(), v.leaf_springs() == 5)
	await shot("vehicle_detail_rig")
	Game.s.mods["tracks"] = 1
	Mods.mods_changed.emit()
	await wait(0.1)
	_check("vehicle detail: tracks hide the rear springs (%d)" % v.leaf_springs(), v.leaf_springs() == 3)
	Game.s.mods["tracks"] = 0
	Game.s.mods["suspension"] = 1
	Mods.mods_changed.emit()
	await wait(0.1)
	_check("vehicle detail: coil-overs replace the main springs, trailer keeps its own (%d)" % v.leaf_springs(), v.leaf_springs() == 2)
	Game.s.mods["suspension"] = 0
	Mods.mods_changed.emit()
	Dev.vehicle_detail_switch(false)
	await wait(0.1)
	_check("vehicle detail: switch off = no springs", v.leaf_springs() == 0)
	Dev.vehicle_detail_switch(true)
	await wait(0.1)
	_check("vehicle detail: switch back on", v.leaf_springs() == 5)
	Dev.set_tier("train")
	await wait(0.2)
	_check("vehicle detail: none on the train or its wagons (%d)" % v.leaf_springs(), v.leaf_springs() == 0)
	await shot("vehicle_detail_train")
	Features.set_override("features", "vehicle_detail", null)
	Game.s.mods = was_mods
	Dev.set_tier(was_tier)
	Dev.set_trailers(was_tr)
	Mods.mods_changed.emit()
	await wait(0.2)


## MV-388 phase 2: engine-room block detail (healthy idle / run only), fan + hose (half speed parked, held when
## broken), hot-vent wisps replace the old steam (max 2), broken keeps the old smoke, every switch off
func _engine_detail_test() -> void:
	var ok := true
	for t in ["van", "bus", "rig", "train"]:
		ok = ok and Atlas.has("decal_engine_%s_block" % t)
	for k in ["prop_engine_fan_idle_3", "prop_engine_hose_idle_3", "fx_engine_heat_vent_5"]:
		ok = ok and Atlas.has(k)
	_check("engine detail: 4 block decals + fan / hose / vent strips in the atlas", ok)
	var was_tier := Game.tier()
	var was_trav: bool = Game.s.traveling
	var e := EngineBay.st()
	var was_heat := float(e.get("heat", 40.0))
	var was_cond := float(e.get("cond", 100.0))
	Dev.set_tier("rig")
	await wait(0.2)
	var cv: CabView = main.vehicle.cab_view
	Game.s.traveling = false
	Dev.engine_set("heat", 40.0)
	Dev.engine_set("cond", 100.0)
	await wait(0.4)
	_check("engine detail: parked healthy = idle, block detail on (%s)" % EngineBay.state_key(), EngineBay.state_key() == "idle" and cv._block.visible)
	_check("engine detail: fan + hose turn, the fan at half speed parked", cv.fan.visible and cv.fan.is_playing()
		and is_equal_approx(cv.fan.speed_scale, 0.5) and cv.hose.visible and cv.hose.is_playing())
	_check("engine detail: no steam or wisp on a healthy engine", not cv._steam.emitting and cv.vents_active() == 0)
	Dev.engine_set("heat", 115.0)
	await wait(0.4)
	_check("engine detail: hot = block detail off, wisps replace the old steam (%d)" % cv.vents_active(), EngineBay.state_key() == "hot"
		and not cv._block.visible and not cv._steam.emitting and cv.vents_active() >= 1)
	cv.vent_now()
	cv.vent_now()
	cv.vent_now()
	_check("engine detail: at most two wisps at once", cv.vents_active() == 2)
	await shot("engine_detail_hot")
	Dev.vehicle_ambience_switch(false)
	await wait(0.1)
	_check("engine detail: ambience off = old steam back, no fan / hose / wisps", cv._steam.emitting and not cv.fan.visible
		and not cv.hose.visible and cv.vents_active() == 0)
	Dev.vehicle_ambience_switch(true)
	Dev.engine_set("heat", 40.0)
	Dev.engine_set("cond", 0.0)
	await wait(0.4)
	_check("engine detail: broken = old dark smoke, fan held on frame 0, no detail (%s)" % EngineBay.state_key(), EngineBay.state_key() == "broken"
		and cv._steam.emitting and not cv.fan.is_playing() and cv.fan.frame == 0 and not cv._block.visible and cv.vents_active() == 0)
	Dev.engine_set("cond", 100.0)
	Features.set_override("features", "room_ambience", false)
	await wait(0.1)
	_check("engine detail: room_ambience off hides the fan and hose", not cv.fan.visible and not cv.hose.visible)
	Features.set_override("features", "room_ambience", null)
	Dev.vehicle_detail_switch(false)
	await wait(0.1)
	_check("engine detail: vehicle_detail off hides the block detail", not cv._block.visible)
	Features.set_override("features", "vehicle_detail", null)
	Features.set_override("features", "vehicle_ambience", null)
	Dev.engine_set("heat", was_heat)
	Dev.engine_set("cond", was_cond)
	Game.s.traveling = was_trav
	Dev.set_tier(was_tier)
	await wait(0.2)


## MV-388 phase 3: roof flag animates (frame 0 when off), rear chain follows the last deck, mudflap behind the
## rearmost road tyre (not under tracks, not on rails), exhaust puffs replace the smoke emitter (max 2, none when
## broken), roof drips only in rain / storm, switch off restores the old smoke
## MV-519: Viktor in every driving cab (baked) + the driver_cab micro-animation over the window
func _driver_cab_test() -> void:
	var v: Vehicle = main.vehicle
	var sizes := {"van": [23, 29], "bus": [13, 18], "rig": [17, 17], "train": [18, 14]}
	var ok := true
	for t in sizes:
		for k in ["decal_%s_driver_cockpit" % t, "decal_%s_driver_cockpit_idle_1" % t,
				"decal_%s_driver_cockpit_idle_2" % t, "decal_%s_driver_cockpit_idle_3" % t]:
			var r = Atlas.regions.get(k)
			if r == null or int(r[2]) != int(sizes[t][0]) or int(r[3]) != int(sizes[t][1]):
				ok = false
				print("[autotest] driver cab sprite wrong: %s %s" % [k, str(r)])
	_check("driver cab: 4 cab decals + 3 idle frames each at their spec sizes", ok)
	var was_tier := Game.tier()
	var was_tr := Game.trailers()
	var was_tod: float = float(Game.s.tod)
	Dev.set_trailers(0)
	Dev.driver_cab_switch(true)
	for t in ["van", "bus", "rig", "train"]:
		Dev.set_tier(t)
		# Same-tier previews do not rebuild, and an old idle timer can fire during this static check.
		v.rebuild()
		v._driver_t = 60.0 # manual actions below reset it; automatic motion is checked separately
		await wait(0.1)
		_check("driver cab %s: overlay sits on the baked window (%s)" % [t, str(v.driver_cab.position)],
			v.driver_cab.position == Vehicle.DRIVER_CAB[t] and not v.driver_cab.visible)
		var moves := {}
		for kind in ["blink", "lamp", "wheel"]:
			var started := Dev.driver_cab_preview(kind)
			moves[kind] = started and v.driver_cab.visible and int(v.driver_cab.get_meta("frame", 0)) == {"blink": 1, "lamp": 2, "wheel": 3}[kind] 				and v.driver_cab.texture == Atlas.tex("decal_%s_driver_cockpit_idle_%d" % [t, {"blink": 1, "lamp": 2, "wheel": 3}[kind]])
			if kind == "wheel":
				await shot("driver_cab_%s_wheel" % t)
			await wait(0.8)
			moves[kind] = moves[kind] and not v.driver_cab.visible
		_check("driver cab %s: blink / lamp / wheel each show their frame, then the baked look (%s)" % [t, str(moves)],
			not moves.values().has(false))
		for xr in [true, false]:
			v.set_xray(xr)
			for tod in [0.5, 0.0]:
				Game.s.tod = tod
				await wait(0.3)
				await shot("driver_cab_%s_%s_%s" % [t, "cutaway" if xr else "exterior", "day" if tod > 0.0 else "night"])
		v.set_xray(true)
	Game.s.tod = was_tod
	Features.set_override("tune", "vehicle.driver_gap", 1.5)
	var seen := false
	for i in 40:
		await wait(0.1)
		seen = seen or v.driver_cab.visible
	_check("driver cab: moves on its own every few seconds", seen)
	Features.set_override("tune", "vehicle.driver_gap", null)
	Dev.driver_cab_preview("wheel")
	Dev.driver_cab_switch(false)
	await wait(0.1)
	_check("driver cab: switch off = no overlay and no moves (the seated Viktor stays baked)", not v.driver_cab.visible
		and not Dev.driver_cab_preview("blink") and not v.driver_cab.visible)
	Features.set_override("features", "driver_cab", null)
	Dev.set_tier(was_tier)
	Dev.set_trailers(was_tr)
	await wait(0.1)


func _idle_motion_test() -> void:
	var v: Vehicle = main.vehicle
	var was_tier := Game.tier()
	var was_tr := Game.trailers()
	var was_mods: Dictionary = Game.s.mods.duplicate(true)
	var was_w := str(Game.s.get("weather", "clear"))
	Game.s.mods["tracks"] = 0
	Dev.set_tier("rig")
	Dev.set_trailers(0)
	Dev.engine_set("cond", 100.0)
	Dev.engine_set("heat", 40.0)
	await wait(0.3)
	_check("idle motion: the roof flag waves (shells no longer carry it)", v.flag.visible and v.flag.is_playing()
		and v.flag.position == Vehicle.FLAG_POS)
	_check("idle motion: chain on the rear deck (%s)" % str(v.chain.position), v.chain.visible and v.chain.position == Vector2(266, 263))
	_check("idle motion: mudflap behind the rig's rear tyre (%s)" % str(v.mudflap.position), v.mudflap.visible and v.mudflap.position == Vector2(238, 276))
	_check("idle motion: puffs replace the old smoke emitter", not v.smoke.emitting and v.exhaust_burning())
	v.puff_now()
	v.puff_now()
	v.puff_now()
	_check("idle motion: at most two exhaust puffs (%d)" % v.puffs_active(), v.puffs_active() == 2)
	await shot("idle_motion_rig")
	Game.s.mods["tracks"] = 1
	Mods.mods_changed.emit()
	await wait(0.1)
	_check("idle motion: tracks hide the mudflap", not v.mudflap.visible)
	Dev.set_trailers(1)
	await wait(0.2)
	_check("idle motion: with a trailer the chain and mudflap move to its rear (%s, %s)" % [str(v.chain.position), str(v.mudflap.position)],
		v.chain.position == Vector2(266 + 248, 263) and v.mudflap.visible and v.mudflap.position == Vector2(280 + 200, 276))
	Dev.engine_set("cond", 0.0)
	await wait(0.4)
	_check("idle motion: a broken engine makes no puffs", not v.exhaust_burning() and v.puffs_active() == 0)
	Dev.engine_set("cond", 100.0)
	Dev.weather("rain")
	await wait(0.1)
	_check("idle motion: rain runs off the roof", v.drip_now() or v.drip.visible)
	Dev.weather("acid_rain")
	await wait(0.1)
	_check("idle motion: no water drip in acid rain", not v.drip.visible)
	Dev.weather("clear")
	await wait(0.1)
	_check("idle motion: dry = no drip", not v.drip.visible)
	Features.set_override("features", "vehicle_ambience", false)
	await wait(0.2)
	_check("idle motion: switch off = old smoke back, flag still on frame 0, no chain / flap / puffs", v.smoke.emitting
		and v.flag.visible and not v.flag.is_playing() and v.flag.frame == 0 and not v.chain.visible and not v.mudflap.visible and v.puffs_active() == 0)
	Features.set_override("features", "vehicle_ambience", null)
	Dev.set_tier("train")
	Dev.set_trailers(0)
	await wait(0.2)
	_check("idle motion: no mudflap on the train", not v.mudflap.visible)
	Game.s.mods = was_mods
	Dev.set_tier(was_tier)
	Dev.set_trailers(was_tr)
	Dev.weather(was_w)
	Mods.mods_changed.emit()
	await wait(0.2)


## MV-388 phase 4: the eight environment micro sprites are in the atlas at their spec sizes (the living-background
## owner, MV-370 / MV-371, places them; nothing in the game uses them yet)
func _env_micro_test() -> void:
	var specs := {"prop_env_torn_ribbon": [16, 20, 4], "fx_env_puddle_ripple": [24, 6, 4], "prop_env_scrap_can": [16, 8, 4],
		"prop_env_grass_sway": [12, 12, 4], "prop_env_reed_sway": [12, 18, 4], "fx_env_snow_scud": [24, 8, 6],
		"prop_env_loose_cable": [12, 20, 4], "fx_env_swamp_bubble": [12, 8, 4]}
	var ok := true
	for id in specs:
		var sp: Array = specs[id]
		for i in int(sp[2]):
			var r = Atlas.regions.get("%s_%d" % [id, i])
			if r == null or int(r[2]) != int(sp[0]) or int(r[3]) != int(sp[1]):
				ok = false
				print("[autotest] env micro wrong: %s_%d %s" % [id, i, str(r)])
		if Atlas.regions.has("%s_%d" % [id, int(sp[2])]):
			ok = false
	_check("env micro: 8 environment strips in the atlas at their spec sizes and frame counts", ok)


## MV-419: the engine panel's park-to-rest works on a cool engine (it used to end on the next tick), the same button
## sets off again; a rest started hot still ends by itself once cooled
func _engine_rest_test() -> void:
	var e := EngineBay.st()
	var was_heat := float(e.get("heat", 40.0))
	Dev.engine_rest(false)
	Dev.engine_set("heat", 40.0)
	main.hud.open_panel("engine")
	var ep = main.hud.panels.engine
	ep.tab = "status"
	ep.refresh()
	await wait(0.2)
	var btn: Button = ep.find_child("RestButton", true, false)
	_check("engine rest: park button on a cool engine", btn != null and not btn.disabled and btn.text == Loc.t("จอดพักเครื่องตอนนี้"))
	btn.pressed.emit()
	for i in 20:
		EngineBay.tick(0.5, 0.5 / 60.0, false, false)
	await wait(0.2)
	_check("engine rest: a cool engine stays parked (was cancelled on the next tick)", EngineBay.resting()
		and EngineBay.blocked_reason() != "")
	btn = ep.find_child("RestButton", true, false)
	_check("engine rest: the same button now sets off again", btn != null and not btn.disabled and btn.text == Loc.t("ออกเดินทางต่อ"))
	await shot("engine_rest_resume")
	btn.pressed.emit()
	await wait(0.1)
	_check("engine rest: set off", not EngineBay.resting() and EngineBay.blocked_reason() == "")
	Dev.engine_set("heat", 105.0)
	EngineBay.rest_now()
	_check("engine rest: too hot to set off yet", not EngineBay.can_resume() and not EngineBay.resume_now() and EngineBay.resting())
	Dev.engine_set("heat", EngineBay.RESUME_AT - 5.0)
	EngineBay.tick(0.5, 0.5 / 60.0, false, false)
	_check("engine rest: a rest started hot ends by itself once cooled", not EngineBay.resting())
	ep.close()
	Dev.engine_set("heat", was_heat)
	await wait(0.1)


## MV-420: living quarters can't be torn down (or split) when the crew would outnumber the beds left
func _quarters_guard_test() -> void:
	var was_rooms: Array = Game.s.rooms.duplicate(true)
	var was_dw: Array = Game.s.dwellers.duplicate(true)
	# only one finished quarters (Lv2 = 8 beds) on board: pop cap = base 6 + 8
	var free := []
	for i in Game.s.rooms.size():
		if Game.s.rooms[i].type == "quarters":
			Game.s.rooms[i] = {"type": "empty", "level": 1, "job": {}, "build": {}}
		if Game.is_slot_unlocked(i) and Game.s.rooms[i].type == "empty" and not Game.is_annex(i):
			free.append(i)
	var q: int = free[0]
	var q2: int = free[free.size() - 1]
	Game.s.rooms[q] = {"type": "quarters", "level": 2, "job": {}, "build": {}}
	# exactly 8 crew: more than the base 6 beds, fewer than base + this room's 8 (restored afterwards)
	if Game.s.dwellers.size() > Data.BASE_POP_CAP + 2:
		Game.s.dwellers = Game.s.dwellers.slice(0, Data.BASE_POP_CAP + 2)
	while Game.s.dwellers.size() < Data.BASE_POP_CAP + 2:
		Game.recruit_random()
	Game.rooms_changed.emit()
	Game.dwellers_changed.emit()
	var n: int = Game.s.dwellers.size()
	_check("quarters guard: setup %d crew, %d beds" % [n, Game.pop_cap()], n > Data.BASE_POP_CAP and n <= Game.pop_cap())
	_check("quarters guard: tearing down the only quarters is refused (%d beds would be left)" % Game.beds_short(q),
		Game.beds_short(q) == Data.BASE_POP_CAP)
	Game.demolish_room(q)
	_check("quarters guard: demolish_room leaves it standing", Game.s.rooms[q].type == "quarters")
	main.open_closeup(q)
	await wait(0.8)
	var btn: Button = main.hud.room_closeup.find_child("DemolishButton", true, false)
	_check("quarters guard: the close-up's demolish button is disabled with the reason", btn != null and btn.disabled)
	await shot("quarters_guard")
	main.hud.room_closeup.close()
	await wait(0.4)
	_check("quarters guard: keeping every bed (a split that loses none) is fine", Game.beds_short(q, Game.room_beds(q)) == -1)
	Game.s.rooms[q2] = {"type": "quarters", "level": 2, "job": {}, "build": {}}
	_check("quarters guard: with a second quarters it may go", Game.beds_short(q) == -1)
	Game.demolish_room(q)
	_check("quarters guard: demolished once there are beds elsewhere", Game.s.rooms[q].type == "empty")
	var other := -1
	for i in Game.s.rooms.size():
		if Game.s.rooms[i].type == "kitchen":
			other = i
	_check("quarters guard: other rooms are never blocked", other >= 0 and Game.beds_short(other) == -1)
	Game.s.rooms = was_rooms
	Game.s.dwellers = was_dw
	Game.rooms_changed.emit()
	Game.dwellers_changed.emit()
	await wait(0.3)


## MV-423: GameAnalytics over the Collection API, with a fake transport (the autotest never calls the network):
## signing (the API's own test vector), consent + switches, the session, cleaned event ids, map progression, the
## error cap, batching and the resend rules
func _analytics_test() -> void:
	_legal_test_fixture()
	const SANDBOX_GK := "5c6bcb5402204249437fb5a7a80a4959"
	const SANDBOX_SK := "16813a12f718bc5c620f56944e1abc3ea13ccbac"
	_check("analytics: HMAC matches GameAnalytics' test vector",
		Analytics.hmac_auth('{"test": "test"}', SANDBOX_SK) == "slnR8CKJtKtFDaESSrqnqQeUvp5FaVV7d5XHxt50N5A=")
	_check("analytics: no network in test runs without a fake transport", not Analytics.active())
	var sent := []
	var codes := [201]
	Analytics.transport = func(route: String, body: String, auth: String) -> int:
		sent.append({"route": route, "body": body, "auth": auth})
		return int(codes.pop_front()) if not codes.is_empty() else 200
	Analytics.set_keys(SANDBOX_GK, SANDBOX_SK)
	Analytics.queue.clear()
	Analytics.errors_sent = 0
	Analytics._session_id = ""
	var was_tel: bool = bool(Settings.get_value("telemetry"))
	var was_notice: bool = bool(Cloud.meta.get("log_notice", false))
	Settings.set_value("telemetry", true)
	Cloud.meta.log_notice = true
	_check("analytics: active with keys, consent and the switch", Analytics.active() and Analytics.status() == "on")
	Analytics.start_session()
	_check("analytics: a session sends init and queues the user event", sent.size() == 1 and sent[0].route == "init"
		and Analytics.queue.size() == 1 and Analytics.queue[0].category == "user")
	var ev: Dictionary = Analytics.queue[0]
	var re := RegEx.create_from_string("^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$")
	_check("analytics: annotations (v2, uuid session, rest api v2, build)", int(ev.v) == 2 and re.search(str(ev.session_id)) != null
		and ev.sdk_version == "rest api v2" and ev.build == BuildInfo.GAME_VERSION and int(ev.session_num) >= 1)
	_check("analytics: ids keep only GameAnalytics' characters", Analytics.clean_id("RoadEvent:ปล้นรถ #1:a:b:c:d:e", 5) == "RoadEvent:______ _1:a:b:c")
	Analytics.design("Room:Built:kitchen")
	Analytics._on_biome(1, false)
	var cats := Analytics.queue.map(func(e): return str(e.get("event_id", e.category)))
	_check("analytics: design + map progression (%s)" % ", ".join(cats), cats.has("Room:Built:kitchen")
		and cats.has("Complete:Map:" + str(Data.biome(0).id)) and cats.has("Start:Map:" + str(Data.biome(1).id)))
	for i in 15:
		Analytics.error("error", "boom %d" % i)
	_check("analytics: at most 10 errors per launch", Analytics.queue.filter(func(e): return e.category == "error").size() == 10)
	var n := Analytics.queue.size()
	Analytics.flush()
	var last: Dictionary = sent[-1]
	var arr = JSON.parse_string(last.body)
	_check("analytics: one signed batch to /events", last.route == "events" and arr is Array and (arr as Array).size() == n
		and last.auth == Analytics.hmac_auth(last.body, SANDBOX_SK) and Analytics.queue.is_empty() and Analytics.sent_total >= n)
	codes.assign([413])
	Analytics.design("Test:Again")
	Analytics.flush()
	_check("analytics: 413 keeps the batch and halves the next one", Analytics.queue.size() == 1 and Analytics._batch_max == Analytics.BATCH_MAX / 2)
	codes.assign([400])
	Analytics.flush()
	_check("analytics: 400 drops it (never resend bad data)", Analytics.queue.is_empty() and Analytics.last_error.begins_with("400"))
	codes.assign([502])
	Analytics.design("Test:Down")
	Analytics.flush()
	_check("analytics: 502 / 5xx keeps the batch (signer or GameAnalytics down)", Analytics.queue.size() == 1 and Analytics.last_error == "server 502")
	codes.assign([200])
	Analytics.flush()
	# offline: nothing is lost, even across a reload
	codes.assign([0])
	Analytics.design("Offline:One")
	Analytics.design("Offline:Two")
	Analytics.flush()
	var stored = JSON.parse_string(Save.read_key(Analytics.QUEUE_KEY, Analytics.QUEUE_PATH))
	_check("analytics: offline = the batch stays queued and is saved in the browser", Analytics.queue.size() == 2
		and stored is Array and (stored as Array).size() == 2 and Analytics.last_error == "offline")
	Analytics.queue.clear()
	Analytics._load_queue()
	_check("analytics: a reload brings the saved queue back with whole numbers", Analytics.queue.size() == 2
		and typeof(Analytics.queue[0].client_ts) == TYPE_INT and typeof(Analytics.queue[0].session_num) == TYPE_INT
		and str(Analytics.queue[1].event_id) == "Offline:Two")
	Analytics.flush()
	stored = JSON.parse_string(Save.read_key(Analytics.QUEUE_KEY, Analytics.QUEUE_PATH))
	_check("analytics: back online they go up and leave the saved queue", Analytics.queue.is_empty() and stored is Array
		and (stored as Array).is_empty() and str(JSON.parse_string(sent[-1].body)[1].event_id) == "Offline:Two")
	# full queue: the oldest session goes first, as a whole
	var fill := []
	for i in Analytics.QUEUE_MAX - 50:
		fill.append({"category": "design", "event_id": "Old:%d" % i, "session_id": "old-session"})
	for i in 100:
		fill.append({"category": "design", "event_id": "New:%d" % i, "session_id": "new-session"})
	Analytics.queue = fill
	Analytics._trim()
	_check("analytics: over the cap the oldest session is dropped whole (%d left)" % Analytics.queue.size(),
		Analytics.queue.size() == 100 and str(Analytics.queue[0].session_id) == "new-session")
	Analytics.clear_queue()
	Analytics.end_session()
	_check("analytics: session_end with its length", JSON.parse_string(sent[-1].body)[0].category == "session_end"
		and int(JSON.parse_string(sent[-1].body)[0].length) >= 0)
	Analytics.queue = [{"category": "design", "event_id": "Waiting:One", "session_id": "x"}]
	Analytics._persist()
	Settings.set_value("telemetry", false)
	Analytics._process(0.1)
	Analytics.design("Test:OptedOut")
	_check("analytics: player opted out = nothing queued, the saved queue is cleared", Analytics.queue.is_empty()
		and Save.read_key(Analytics.QUEUE_KEY, Analytics.QUEUE_PATH) == "[]" and Analytics.status() == "player opted out")
	Settings.set_value("telemetry", true)
	Features.set_override("features", "game_analytics", false)
	Analytics.design("Test:SwitchOff")
	_check("analytics: switch off = nothing queued", Analytics.queue.is_empty())
	Features.set_override("features", "game_analytics", null)
	# MV-426: no secret in the build: unsigned, through the signing function on the game's own site
	Analytics.set_keys(SANDBOX_GK, "")
	Analytics.design("Test:Proxy")
	Analytics.flush()
	_check("analytics: without a secret the batch goes unsigned via /api/ga", Analytics.configured() and sent[-1].auth == ""
		and Analytics.mode() == "via /api/ga" and Analytics.queue.is_empty())
	Analytics.set_keys("", "")
	_check("analytics: no keys for this environment = off", not Analytics.active() and Analytics.status().begins_with("no keys"))
	Analytics.transport = Callable()
	Analytics.clear_queue()
	Analytics._batch_max = Analytics.BATCH_MAX
	Analytics._load_keys()
	Analytics._session_id = ""
	Analytics.queue.clear()
	Analytics.errors_sent = 0
	Settings.set_value("telemetry", was_tel)
	Cloud.meta.log_notice = was_notice


## MV-424: the server outbox: backoff with jitter and its cap, Retry-After, one request at a time by priority, and a
## held lane pausing Cloud's automatic retry / upload / last try on hide and the log batches (tools/cloud_fake.gd)
func _outbox_test() -> void:
	_legal_test_fixture()
	const L := "outbox-test"
	var SB := Outbox.SUPABASE
	Outbox.rng = func() -> float: return 0.0
	_check("outbox: first hold is half the base (jitter floor)", is_equal_approx(Outbox.backoff(1), Outbox.BASE_SEC * 0.5))
	Outbox.rng = func() -> float: return 1.0
	_check("outbox: doubles per failure", is_equal_approx(Outbox.backoff(3), Outbox.BASE_SEC * 4.0))
	_check("outbox: capped at max", is_equal_approx(Outbox.backoff(30), Outbox.MAX_SEC))
	Outbox.rng = Callable()
	var spread := {}
	for i in 20:
		spread[snappedf(Outbox.backoff(2), 0.01)] = true
	_check("outbox: jitter spreads the holds (%d different of 20)" % spread.size(), spread.size() >= 10
		and spread.keys().all(func(v): return v >= Outbox.BASE_SEC and v <= Outbox.BASE_SEC * 2.0))
	_check("outbox: Retry-After in seconds, a date is ignored", Outbox.retry_after(PackedStringArray(["Content-Type: x", "Retry-After: 120"])) == 120.0
		and Outbox.retry_after(PackedStringArray(["retry-after: Wed, 21 Oct 2026 07:28:00 GMT"])) == 0.0)
	Outbox.report(L, 503)
	_check("outbox: 503 holds the lane", not Outbox.open(L) and Outbox.hold_left(L) > 0.0 and int(Outbox.lane(L).fails) == 1)
	Outbox.report(L, 429, 400.0)
	_check("outbox: Retry-After wins when longer", Outbox.hold_left(L) > 390.0 and int(Outbox.lane(L).fails) == 2)
	Outbox.report(L, 404)
	_check("outbox: any other answer (404) clears it", Outbox.open(L) and int(Outbox.lane(L).fails) == 0)
	Outbox.report(L, 0)
	Features.set_override("features", "server_outbox", false)
	_check("outbox: switch off = never held", Outbox.open(L))
	Features.set_override("features", "server_outbox", null)
	Outbox.reset(L)
	# one request at a time; the waiting ones by priority
	var order := []
	await Outbox.acquire(L, Outbox.Prio.SAVE)
	var job := func(p: int, tag: String) -> void:
		await Outbox.acquire(L, p)
		order.append(tag)
		await get_tree().process_frame
		Outbox.release(L)
	job.call(Outbox.Prio.LOGS, "logs")
	job.call(Outbox.Prio.SAVE, "save")
	job.call(Outbox.Prio.AUTH, "auth")
	_check("outbox: a busy lane makes the others wait", order.is_empty() and (Outbox.lane(L).waiting as Array).size() == 3)
	Outbox.release(L)
	await wait(0.3)
	_check("outbox: then one at a time: sign-in, save, logs (%s)" % ", ".join(order), order == ["auth", "save", "logs"]
		and not Outbox.lane(L).busy and (Outbox.lane(L).waiting as Array).is_empty())
	# the real lane, against the fake server
	var fake = load("res://tools/cloud_fake.gd").new()
	Cloud.session = {}
	Cloud.meta = {"rev": 0, "dirty": false, "wiped": false, "device_id": "", "oauth": {}, "chose": "guest"}
	Cloud._save_session()
	Cloud._save_meta()
	Settings.set_value("telemetry", true)
	await Cloud.start_for_test(fake)
	Outbox.reset(SB)
	_check("outbox: cloud up, lane open", Cloud.state == Cloud.State.OK and Outbox.open(SB))
	fake.online = false
	Cloud.meta.dirty = true
	await Cloud.sync()
	_check("outbox: server gone = cloud offline and the lane held", Cloud.state == Cloud.State.OFFLINE and not Outbox.open(SB))
	fake.online = true
	var n: int = fake.calls.size()
	Cloud._t = 0.0
	Cloud._process(Cloud.RETRY_SEC * 2.0)
	await wait(0.2)
	_check("outbox: held = no automatic retry, even after 60 s", fake.calls.size() == n and Cloud.state == Cloud.State.OFFLINE)
	Outbox.lane(SB).hold_until = 0     # the hold ran out
	Cloud._process(Cloud.RETRY_SEC * 0.5 + 0.1)
	await wait(0.5)
	_check("outbox: hold over = it retries and recovers", fake.calls.size() > n and Cloud.state == Cloud.State.OK
		and int(Outbox.lane(SB).fails) == 0)
	# the save: no upload round and no last try on hide while held, but "sync now" still goes
	Cloud.meta.dirty = true
	Outbox.report(SB, 503)
	n = fake.calls.size()
	Cloud._process(Cloud.UPLOAD_SEC + 1.0)
	Cloud._on_flush()
	await wait(0.2)
	_check("outbox: held = no upload round, no last try on hide", fake.calls.size() == n)
	await Cloud.sync()
	_check("outbox: what the player asks for still goes and opens the lane", fake.calls.size() > n and Outbox.open(SB)
		and Cloud.state == Cloud.State.OK)
	# player logs wait in the trace while held
	Cloud.meta.log_notice = true
	Trace.rec("meta", "outbox log wait")
	Outbox.report(SB, 503)
	var lc: int = fake.log_calls
	Telemetry._t = 0.0
	Telemetry._process(Features.num("logs.flush_sec", Telemetry.FLUSH_SEC) + 1.0)
	Telemetry._on_hide()
	await wait(0.2)
	_check("outbox: held = log batches wait in the trace", fake.log_calls == lc and not Telemetry.pending().is_empty())
	Outbox.reset(SB)
	Telemetry._process(0.1)
	await wait(0.3)
	_check("outbox: open again = the batch goes", fake.log_calls > lc)
	Outbox.rng = Callable()
	Outbox._lanes.erase(L)
	Outbox.reset(SB)
	Save.wipe()

## MV-427: situational lines: every moment has lines in the right voice, the right person says them, cooldown / gap /
## bubble cap keep a fight readable, nothing over an event pop-up or with the switch off, "raid won" only after a raid
## nobody lost, and a badly hurt hero speaks up
func _barks_test() -> void:
	_no_events()
	if Game.active_event != "":
		Game.cancel_event()
		main.hud.event_popup.close()
	var ch: Chatter = main.chatter
	var rng := RandomNumberGenerator.new()
	rng.seed = 427
	var missing: Array = ch.BARK_RULES.keys().filter(func(k): return k != "weather" and (Lore.BARKS.get(k, []) as Array).is_empty())
	_check("barks: every moment has lines (%s)" % ", ".join(missing), missing.is_empty())
	var stray := []
	for bio in Lore.BARKS_PERSONAL:
		for k in Lore.BARKS_PERSONAL[bio]:
			if not Lore.BARKS.has(k):
				stray.append("%s.%s" % [bio, k])
	_check("barks: personal lines only for real moments (%s)" % ", ".join(stray), stray.is_empty() and Lore.BARKS_PERSONAL.keys().all(func(b): return Lore.BIOS.has(b)))
	var mark := {"name": "จ่ามาร์ค", "id": -99}
	var own := false
	for i in 30:
		own = own or (Lore.BARKS_PERSONAL.mark.raid_start as Array).has(Lore.pick_bark("raid_start", mark, rng))
	_check("barks: a named character uses their own voice", own and Lore.bio_key(mark) == "mark")
	_check("barks: weather change uses the weather lines", (Lore.LINES_WEATHER.rain as Array).has(Lore.pick_bark("weather:rain", {}, rng))
		and Lore.pick_bark("no_such_moment", {}, rng) == "")
	# live, through the real chatter layer
	var reset := func():
		ch._cool = {}
		ch._bark_gap = 0.0
		for b in ch._bubbles.duplicate():
			ch._free_bubble(b)
	reset.call()
	var cands: Array = ch._candidates()
	_check("barks: someone in view to talk (%d)" % cands.size(), not cands.is_empty())
	var who: Array = cands[0]
	_check("barks: the named person says it", ch.bark("hurt", int(who[0])) and ch._bubbles.size() == 1 and ch._bubbles[0].actor == who[1]
		and ch.last_bark.begins_with("hurt|"))
	ch._t = 999.0
	ch.bark("site", -1, "", true)
	_check("barks: a second line goes to someone else, the first stays", ch._bubbles.size() == (2 if cands.size() > 1 else 1)
		and ch._bubbles[0].actor == who[1])
	await wait(0.4)     # bubbles fade in / out over 0.15-0.2 s
	var r0 := Rect2((ch._bubbles[0].node as Node2D).position, ch._bubbles[0].size)
	_check("barks: two bubbles never cover each other", ch._bubbles.size() < 2
		or not r0.intersects(Rect2((ch._bubbles[1].node as Node2D).position, ch._bubbles[1].size)))
	await shot("barks_hurt")
	ch._t = 5.0
	ch._bark_gap = 0.0
	_check("barks: same moment again waits for the cooldown", not ch.bark("hurt", int(who[0])))
	ch._bark_gap = 0.0
	ch._cool = {}
	ch.bark("site")
	ch._bark_gap = 0.0
	ch.bark("built")
	ch._bark_gap = 0.0
	ch.bark("new_area")
	ch._bark_gap = 0.0
	ch.bark("level_up")
	_check("barks: never more than %d bubbles" % ch.BARK_MAX, ch._bubbles.size() <= ch.BARK_MAX)
	reset.call()
	_check("barks: a gap of %.1f s between any two" % ch.BARK_GAP, ch.bark("site") and not ch.bark("built"))
	reset.call()
	Game.active_event = "cache"
	_check("barks: quiet while an event pop-up is open", not ch.bark("site", -1, "", true))
	Game.active_event = ""
	Features.set_override("features", "barks", false)
	_check("barks: switch off = no barks", not ch.bark("site", -1, "", true))
	Features.set_override("features", "barks", null)
	# raid won only when nobody was wiped out
	reset.call()
	ch._on_phase("raid")
	reset.call()
	ch._on_phase("quiet")
	var won := ch.last_bark.begins_with("raid_won|")
	reset.call()
	ch.last_bark = ""
	ch._on_phase("raid")
	ch._on_wiped()
	reset.call()
	ch.last_bark = ""
	ch._on_phase("quiet")
	_check("barks: 'raid won' after a clean raid, not after a wipe", won and not ch.last_bark.begins_with("raid_won|"))
	# a badly hurt hero speaks up (the hit carries the hero's slot)
	reset.call()
	var keep_heroes: Array = Combat.heroes.duplicate(true)
	Combat.heroes = [{"slot": 0, "did": int(who[0]), "hp": 80.0, "max": 100.0, "alive": true}]
	ch.last_bark = ""
	ch._on_hit("hero", 0, 5.0, false)
	var calm := ch.last_bark == ""
	Combat.heroes[0].hp = 20.0
	ch._on_hit("hero", 0, 5.0, false)
	_check("barks: a hero below 35% HP says a hurt line, a scratch doesn't", calm and ch.last_bark.begins_with("hurt|"))
	Combat.heroes = keep_heroes
	# GOD
	reset.call()
	_check("barks: GOD 'say it now' works for every moment", Lore.BARKS.keys().all(func(k):
		ch._cool = {}
		ch._bark_gap = 0.0
		return Dev.bark(k) == k))
	reset.call()


## MV-243: "เร่งเครื่องหนี" is closed (with the reason) whenever the vehicle can't pull away, for every reason
## blocked_reason() knows; resolve_event refuses it, a time-out fights instead, and with nobody aboard the fight
## becomes "brace inside" so the event can always end
func _flee_guard_test() -> void:
	_no_events()
	var ep = main.hud.event_popup
	if Game.active_event != "":
		Game.cancel_event()
		ep.close()
	var keep := {"stall": float(Game.s.stall), "hull": float(Game.s.hull), "power": float(Game.s.res.power),
		"wrecked": Game.s.get("wrecked", false), "away": Game.s.dwellers.map(func(d): return float(d.away_until))}
	Game.s.stall = 0.0
	Game.s.hull = maxf(50.0, float(Game.s.hull))
	Game.s.res.power = maxf(50.0, float(Game.s.res.power))
	var fi := _qte_index("wolves", "flee")
	var fight := _qte_index("wolves", "fight")
	var flee: Dictionary = Data.EVENTS.wolves.choices[fi]
	_check("flee guard: free road = flee open (%s)" % Game.blocked_reason(), Game.drive_block() == "" and Game.choice_block(flee) == ""
		and Game.event_auto_choice("wolves") == fi)
	# every reason the vehicle can't move closes it, and a time-out picks the fight instead
	var cases := {
		"waiting out a stop": func(on: bool): Game.s.stall = 45.0 if on else 0.0,
		"no power": func(on: bool): Game.s.res.power = 0.0 if on else maxf(50.0, float(keep.power)),
		"hull broken": func(on: bool): Game.s.hull = 0.0 if on else maxf(50.0, float(keep.hull)),
		"engine resting": func(on: bool):
			EngineBay.st().resting = on
			EngineBay.st().rest_hold = false,
		"wrecked": func(on: bool): Game.s.wrecked = on,
	}
	for why in cases:
		cases[why].call(true)
		var blk := Game.choice_block(flee)
		_check("flee guard: %s -> flee closed (%s)" % [why, blk], blk.begins_with("รถออกตัวไม่ได้") and Game.drive_block() != ""
			and Game.event_auto_choice("wolves") == fight)
		cases[why].call(false)
	var site: String = Expedition.SITES.keys()[0]
	Expedition.arrive(site)
	_check("flee guard: parked at a site -> flee closed", Game.choice_block(flee) != "" and Expedition.at_site() == site)
	Expedition.skip_site()
	_check("flee guard: open again once it can drive", Game.choice_block(flee) == "" and Game.event_auto_choice("wolves") == fi)
	_check("flee guard: the stray dog's 'drive away' is no longer called flee", not Data.EVENTS.stray_dog.choices.any(func(c): return str(c.th) == "เร่งเครื่องหนี"))
	# the game refuses it, not only the button
	Game.s.stall = 45.0
	Game.trigger_event("wolves")
	await wait(0.3)
	var p0 := float(Game.s.res.power)
	var r: Dictionary = Game.resolve_event("wolves", fi, [])
	_check("flee guard: resolve refuses flee, the event stays, no power spent", not r.ok and str(r.text).begins_with("รถออกตัวไม่ได้")
		and Game.active_event == "wolves" and is_equal_approx(float(Game.s.res.power), p0))
	# the pop-up shows it closed with the reason
	ep.refresh()
	await wait(0.1)
	var btns: Array = ep.find_children("*", "", true, false).filter(func(n): return n is ChoiceButton)
	var texts: Array = ep.find_children("*", "Label", true, false).map(func(l): return str(l.text))
	_check("flee guard: pop-up button closed, reason shown", btns.size() == Data.EVENTS.wolves.choices.size() and bool(btns[fi].disabled)
		and not bool(btns[fight].disabled) and texts.any(func(t): return t.contains("รถออกตัวไม่ได้")))
	await shot("flee_guard_closed")
	# a time-out sends the crew to fight
	Settings.set_value("event_timer", "normal")
	ep.decide_total = 2.0
	ep.decide_left = 0.1
	ep.since_input = 0.0
	await wait(0.5)
	_check("flee guard: time-out fights instead of fleeing", Game.active_event == ""
		and Trace.entries.any(func(e): return str(e.msg).begins_with("time out wolves -> #%d fight" % fight)))
	ep.close()
	Settings.set_value("event_timer", "off")
	await wait(0.2)
	# nobody aboard: the fight is "brace inside", the hull takes it, the event ends
	for d in Game.s.dwellers:
		d.away_until = 9e9
	Game.s.hull = 100.0
	Game.trigger_event("wolves")
	await wait(0.3)
	ep._choice = fight
	ep.refresh()
	await wait(0.1)
	var brace: Array = ep.find_children("*", "Button", true, false).filter(func(b): return str(b.text).contains("ปิดประตูตั้งรับ"))
	_check("flee guard: nobody aboard -> 'brace' button, not a dead 'send team'", Game.nobody_aboard() and brace.size() == 1 and not brace[0].disabled)
	await shot("flee_guard_brace")
	r = Game.resolve_event("wolves", fight, [])
	_check("flee guard: bracing ends the event and costs hull", Game.active_event == "" and float(Game.s.hull) < 100.0
		and str(r.text).contains("ปิดประตูตั้งรับ"))
	ep.close()
	await wait(0.2)
	for i in Game.s.dwellers.size():
		Game.s.dwellers[i].away_until = keep.away[i]
	# switch off = the old behaviour
	Features.set_override("features", "flee_guard", false)
	Game.s.stall = 45.0
	_check("flee guard: switch off = flee always open", Game.choice_block(flee) == "" and Game.event_auto_choice("wolves") == fi)
	Features.set_override("features", "flee_guard", null)
	Game.s.stall = keep.stall
	Game.s.hull = keep.hull
	Game.s.res.power = keep.power
	Game.s.wrecked = keep.wrecked
	Game.dwellers_changed.emit()
	Game.travel_changed.emit()


## MV-244: a stranger who turns up while the vehicle drives flags it down: it parks, the door window opens by itself
## (once), "drive past" leaves them and lets it go, as does any other answer or them giving up; never when it was
## already parked, during offline catch-up, or with the switch off
func _flagged_test() -> void:
	_no_events()
	if main.hud.confirmation.is_open:
		main.hud.confirmation.close()     # an earlier group's confirmation would (rightly) keep the door window shut
	if Game.active_event != "":
		Game.cancel_event()
		main.hud.event_popup.close()
	for k in main.hud.panels:
		if main.hud.panels[k].is_open:
			main.hud.panels[k].close()
	Features.set_override("features", "strangers", true)   # MV-719: off by default
	var keep_q: Array = Inspection.queue().duplicate(true)
	var keep_trav: bool = bool(Game.s.traveling)
	var keep_stall := float(Game.s.stall)
	Inspection.queue().clear()
	Game.s.traveling = true
	Game.s.stall = 0.0
	Game.s.hull = maxf(50.0, float(Game.s.hull))
	Game.s.res.power = maxf(50.0, float(Game.s.res.power))
	_check("flagged: road clear to start (%s)" % Game.blocked_reason(), Game.blocked_reason() == "")
	var c := Inspection.queue_candidate("test", "rare", "human")
	_check("flagged: a stranger while driving flags it down", bool(c.get("halt", false)) and Inspection.halting()
		and Game.blocked_reason() == "จอดรับคนแปลกหน้า" and not Game.is_moving() and Game.speed_factor() == 0.0)
	await wait(0.6)
	var door = main.hud.panels.door
	_check("flagged: the door window opens by itself (modal %s, confirm %s, event %s, encounter %s, title %s)" % [main.hud.any_modal_open(),
		main.hud.confirmation.is_open, main.hud.event_popup.is_open, main.hud.encounter_popup.is_open, main.hud.title_screen.visible], door.is_open)
	var past: Array = door.find_children("*", "Button", true, false).filter(func(b): return str(b.text).contains("ขับผ่าน"))
	_check("flagged: the window offers 'drive past'", past.size() == 1)
	await shot("flagged_door")
	var passed0 := int(Inspection.st().stats.get("passed", 0))
	past[0].pressed.emit()
	await wait(0.2)
	_check("flagged: drive past asks first (MV-422 confirmation), nothing happens yet", main.hud.confirmation.is_open
		and Inspection.halting() and int(Inspection.st().stats.get("passed", 0)) == passed0)
	main.hud.confirmation.confirm_button.pressed.emit()
	await wait(0.2)
	_check("flagged: drive past leaves them and the vehicle goes", Inspection.queue().is_empty() and not Inspection.halting()
		and Game.blocked_reason() == "" and int(Inspection.st().stats.passed) == passed0 + 1)
	door.close()
	await wait(0.2)
	# closing the window doesn't make it pop up again for the same stranger
	c = Inspection.queue_candidate("test", "rare", "human")
	await wait(0.6)
	door.close()
	await wait(0.6)
	_check("flagged: opens once per stranger, not again after closing", not door.is_open and Inspection.halting())
	Inspection.refuse(c)
	_check("flagged: turning them away lets it go", not Inspection.halting() and Game.blocked_reason() == "")
	c = Inspection.queue_candidate("test", "rare", "human")
	c.wait = 0.01
	Inspection.tick(0.1, false)
	_check("flagged: giving up lets it go", Inspection.queue().is_empty() and not Inspection.halting())
	await wait(0.3)
	for k in main.hud.panels:
		if main.hud.panels[k].is_open:
			main.hud.panels[k].close()
	# no stop: already parked, offline catch-up, switch off
	Game.s.traveling = false
	c = Inspection.queue_candidate("test", "rare", "human")
	_check("flagged: already parked = just knocks", not bool(c.halt) and not Inspection.halting())
	Inspection.queue().clear()
	Game.s.traveling = true
	Game.sim_offline = true
	c = Inspection.queue_candidate("test", "rare", "human")
	Game.sim_offline = false
	_check("flagged: offline catch-up never parks the vehicle", not bool(c.halt) and Game.blocked_reason() == "")
	Inspection.queue().clear()
	Features.set_override("features", "stop_for_strangers", false)
	c = Inspection.queue_candidate("test", "rare", "human")
	_check("flagged: switch off = drives on as before", not bool(c.halt) and not Inspection.halting() and Game.blocked_reason() == "")
	Features.set_override("features", "stop_for_strangers", null)
	await wait(0.6)
	for k in main.hud.panels:
		if main.hud.panels[k].is_open:
			main.hud.panels[k].close()
	Inspection.queue().clear()
	for q in keep_q:
		Inspection.queue().append(q)
	Game.s.traveling = keep_trav
	Game.s.stall = keep_stall
	Features.set_override("features", "strangers", null)
	Inspection.queue_changed.emit()


## MV-429: room expansion foundation, with a stand-in room (radio art + the weld strip) since the foundation ships no
## real room: registry and build menu, saved namespace, jobs (pay once, pause dark / building, freeze when off, claim
## once, JSON float ids, demolition), and the shared RoomAnim (rest / active / dark / paused / hidden / switches / GOD)
func _rooms_x_test() -> void:
	_no_events()
	if Game.active_event != "":
		Game.cancel_event()
		main.hud.event_popup.close()
	var regs_ok := Data.buildable() == Data.BUILDABLE + RoomX.buildable()
	for t in RoomX.DEFS:
		regs_ok = regs_ok and Atlas.has(RoomX.art_key(t)) and not Data.BUILDABLE.has(t) and not Data.MERGEABLE.has(t)
		for sp in RoomX.anims(t):
			for f in int(sp.count):
				regs_ok = regs_ok and Atlas.has("%s_%d" % [sp.prefix, f])
	_check("rooms_x: every registered room (%d) has its art and strips, single-cell, after the original ten" % RoomX.DEFS.size(), regs_ok)
	var keep_res: Dictionary = Game.s.res.duplicate(true)
	var keep_rooms: Array = Game.s.rooms.duplicate(true)
	Game.s.erase("rx")
	var before: String = JSON.stringify(Game.s.res)
	RoomX.st()
	_check("rooms_x: an old save gets the namespace once, nothing else changes", Game.s.rx is Dictionary and int(Game.s.rx.v) == RoomX.VERSION
		and JSON.stringify(Game.s.res) == before and RoomX.jobs().is_empty())
	RoomX.extra["rx_test"] = {"th": "ห้องทดสอบ", "en": "TEST ROOM", "cost": 50, "unlock": 1, "stat": "int", "produce": {}, "power": 0.2,
		"effect_th": "ทดสอบ", "effect_en": "TEST", "recipes": [], "art": "room_radio",
		"anims": [{"prefix": "fx_weld", "count": 4, "fps": 8.0, "loop": true, "rest": 0, "x": 20, "y": 20, "active": "job"}]}
	_check("rooms_x: a registered room joins the build menu", Data.buildable().has("rx_test") and Data.room_def("rx_test").en == "TEST ROOM"
		and Data.room_art("rx_test") == "room_radio" and Data.room_art("kitchen") == "room_kitchen")
	Features.set_override("features", "rooms_expansion", false)
	_check("rooms_x: switch off = not offered", not Data.buildable().has("rx_test") and Data.buildable() == Data.BUILDABLE)
	Features.set_override("features", "rooms_expansion", null)
	# the full run reaches here with every slot built: free one single-cell room (all rooms are restored at the end)
	var has_empty := false
	for i in Game.s.rooms.size():
		has_empty = has_empty or (Game.is_slot_unlocked(i) and str(Game.s.rooms[i].type) == "empty" and not Game.is_annex(i))
	if not has_empty:
		for i in Game.s.rooms.size():
			if Game.is_slot_unlocked(i) and not Game.is_annex(i) and Game.room_cells(i).size() == 1 and str(Game.s.rooms[i].type) != "engine":
				Game.s.rooms[i] = {"type": "empty", "level": 1, "job": {}}
				break
	var slot := Dev.rx_build("rx_test")
	await wait(0.3)
	_check("rooms_x: built in an empty slot (%d)" % slot, slot >= 0 and str(Game.room(slot).type) == "rx_test" and not Game.is_constructing(slot))
	if slot < 0:
		RoomX.extra.erase("rx_test")
		Game.s.rooms = keep_rooms
		Game.rooms_changed.emit()
		return
	var rv = main.vehicle.room_views.filter(func(v): return v.slot == slot)[0]
	_check("rooms_x: the room shows its art and one animation strip", rv.anims.size() == 1 and rv.interior.texture == Atlas.tex("room_radio"))
	var anim: RoomAnim = rv.anims[0]
	await wait(0.4)
	_check("rooms_x: idle room holds the rest frame", anim.cur_frame == 0)
	# jobs: pay once, one per room
	Game.s.res.power = maxf(80.0, float(Game.s.res.power))
	Game.s.res.scrap = 100.0
	var j := RoomX.start_job(slot, "test", 10.0, {"scrap": 30})
	var again := RoomX.start_job(slot, "test", 10.0, {"scrap": 30})
	_check("rooms_x: a job starts and pays once; a second one is refused", not j.is_empty() and again.is_empty()
		and is_equal_approx(float(Game.s.res.scrap), 70.0) and RoomX.start_block(slot) != "")
	_check("rooms_x: no job in a room that isn't an expansion room", RoomX.start_job(0 if slot != 0 else 1, "x", 5.0).is_empty())
	RoomX.tick(4.0, false)
	_check("rooms_x: the clock runs", is_equal_approx(float(j.left), 6.0) and is_equal_approx(RoomX.progress(j), 0.4))
	await wait(0.6)
	_check("rooms_x: a busy room animates (frame %d)" % anim.cur_frame, anim.cur_frame != 0 or anim._t > 0.0)
	await shot("rooms_x_active")
	# dark room: paused, animation at rest
	var pw := float(Game.s.res.power)
	Game.s.res.power = 0.0
	var l0 := float(j.left)        # the real game clock keeps ticking jobs between checks: compare from here
	RoomX.tick(2.0, false)
	await wait(0.2)
	_check("rooms_x: a dark room pauses the job and the animation", is_equal_approx(float(j.left), l0) and RoomX.paused_why(j) == "dark" and anim.cur_frame == 0)
	Game.s.res.power = pw
	# switch off: frozen, no catch-up later
	Features.set_override("features", "rooms_expansion", false)
	l0 = float(j.left)
	RoomX.tick(3.0, false)
	await wait(0.2)
	_check("rooms_x: switch off freezes the job and holds the rest frame", is_equal_approx(float(j.left), l0) and anim.cur_frame == 0)
	Features.set_override("features", "rooms_expansion", null)
	_check("rooms_x: switched back on: no hidden catch-up", is_equal_approx(float(j.left), l0))
	Features.set_override("features", "room_ambience", false)
	await wait(0.3)
	_check("rooms_x: room_ambience off holds the rest frame", anim.cur_frame == 0)
	Features.set_override("features", "room_ambience", null)
	# paused game / hidden room: the animation clock stops
	await wait(0.3)
	var t0 := anim._t
	get_tree().paused = true
	await get_tree().create_timer(0.3, true).timeout
	var paused_ok := is_equal_approx(anim._t, t0)
	get_tree().paused = false
	rv.visible = false
	t0 = anim._t
	await wait(0.3)
	var hidden_ok := is_equal_approx(anim._t, t0)
	rv.visible = true
	_check("rooms_x: the animation clock stops while paused and while hidden", paused_ok and hidden_ok)
	# GOD preview + frame step
	Dev.rx_anim_preview("rest")
	await wait(0.2)
	var rest_ok := anim.cur_frame == 0
	Dev.rx_anim_preview("active")
	Dev.rx_anim_step()
	var f1 := anim.cur_frame
	Dev.rx_anim_step()
	_check("rooms_x: GOD rest / active preview and frame step", rest_ok and anim.cur_frame == (f1 + 1) % 4)
	Dev.rx_anim_preview("")
	# finish + claim exactly once, after a JSON round trip (ids come back as floats)
	RoomX.tick(10.0, false)
	_check("rooms_x: the job finishes and waits to be claimed", bool(j.done) and not bool(j.claimed) and RoomX.claim(int(j.id) + 999).is_empty())
	Game.s.rx = JSON.parse_string(JSON.stringify(Game.s.rx))
	var claimed := [0]
	var cb := func(_j): claimed[0] += 1
	RoomX.job_claimed.connect(cb)
	var c1 := RoomX.claim(int(j.id))
	var c2 := RoomX.claim(int(j.id))
	RoomX.job_claimed.disconnect(cb)
	_check("rooms_x: claimed once after a reload, a repeated tap gets nothing", not c1.is_empty() and c2.is_empty() and claimed[0] == 1
		and RoomX.job_in(slot).is_empty())
	# demolition drops a running job, no refund, no reward
	var j2 := RoomX.start_job(slot, "test", 30.0, {"scrap": 10})
	var scrap_after := float(Game.s.res.scrap)
	var dropped := [""]
	var dcb := func(_j, why): dropped[0] = why
	RoomX.job_dropped.connect(dcb)
	Game.s.rooms[slot] = {"type": "empty", "level": 1, "job": {}}
	Game.rooms_changed.emit()
	RoomX.tick(1.0, false)
	RoomX.job_dropped.disconnect(dcb)
	_check("rooms_x: demolishing the room drops its job (no refund)", not j2.is_empty() and RoomX.jobs().is_empty() and dropped[0] == "room gone"
		and is_equal_approx(float(Game.s.res.scrap), scrap_after))
	await wait(0.3)
	_check("rooms_x: the strip goes with the room", rv.anims.is_empty())
	RoomX.extra.erase("rx_test")
	Game.s.rooms = keep_rooms
	Game.s.res = keep_res
	Game.rooms_changed.emit()
	Game.resources_changed.emit()
	await wait(0.2)


## MV-430 Salvagers' Saloon (+ MV-440 background, MV-441 steam): art in the atlas, build, seat two diners and pay
## once, steam only while they eat (rest when dark / off), the cooldown shared by two Saloons, a diner moved away mid-
## meal gets nothing, everyone goes back to work, claim once after a JSON reload (happiness capped, one bond, the
## conversation), demolition sends the diners back without a reward, the close-up buttons and GOD.
func _saloon_test() -> void:
	_no_events()
	if Game.active_event != "":
		Game.cancel_event()
		main.hud.event_popup.close()
	var keep_res: Dictionary = Game.s.res.duplicate(true)
	var keep_rooms: Array = Game.s.rooms.duplicate(true)
	var keep_dw: Array = Game.s.dwellers.duplicate(true)
	var keep_squad: Array = (Game.s.get("squad", []) as Array).duplicate()
	var keep_rx = (Game.s.rx as Dictionary).duplicate(true) if Game.s.get("rx") is Dictionary else null
	# --- art: 64x52 background + four 6x8 steam frames in the spec palette, frame 0 empty
	var sheet: Image = Atlas.sheet.get_image()
	if sheet.is_compressed():
		sheet.decompress()
	var bg: Array = Atlas.regions.get("room_salvagers_saloon", [])
	_check("saloon: room_salvagers_saloon is 64x52 in the atlas", bg.size() == 4 and int(bg[2]) == 64 and int(bg[3]) == 52)
	var pal := [Color("3a3a3e"), Color("54544e"), Color("6e6450"), Color("908670")]
	var frames_ok := true
	var counts := []
	for f in 4:
		var r: Array = Atlas.regions.get("fx_room_saloon_steam_%d" % f, [])
		if r.size() != 4 or int(r[2]) != 6 or int(r[3]) != 8:
			frames_ok = false
			continue
		var n := 0
		for y in 8:
			for x in 6:
				var c := sheet.get_pixel(int(r[0]) + x, int(r[1]) + y)
				if c.a == 0.0:
					continue
				n += 1
				frames_ok = frames_ok and c.a == 1.0 and pal.any(func(p): return p.is_equal_approx(Color(c.r, c.g, c.b)))
		counts.append(n)
	_check("saloon: steam = 4 frames 6x8, binary alpha, spec palette, rest frame empty, others drawn %s" % [counts],
		frames_ok and counts.size() == 4 and counts[0] == 0 and counts[1] > 0 and counts[2] > 0 and counts[3] > 0)
	# --- registry / build menu / switch
	var def := Data.room_def(Saloon.TYPE)
	_check("saloon: registered (Lv.%d, %d scrap, %s)" % [int(def.get("unlock", 0)), int(def.get("cost", 0)), def.get("stat", "")],
		RoomX.is_rx(Saloon.TYPE) and int(def.unlock) == 2 and int(def.cost) == 180 and def.stat == "agi" and is_equal_approx(float(def.power), 0.25)
		and Data.buildable().has(Saloon.TYPE) and Data.room_art(Saloon.TYPE) == "room_salvagers_saloon")
	Features.set_override("features", "rooms_expansion", false)
	_check("saloon: rooms_expansion off = not in the build menu", not Data.buildable().has(Saloon.TYPE))
	Features.set_override("features", "rooms_expansion", null)
	# --- a room to work in, two Saloons in freed slots, three crew aboard
	var work := -1
	for i in Game.s.rooms.size():
		var t := str(Game.s.rooms[i].type)
		if work < 0 and Data.BUILDABLE.has(t) and t != "quarters" and Game.room_cells(i).size() == 1 and not Game.is_constructing(i):
			work = i
	for i in Game.s.rooms.size():
		if i != work and Game.is_slot_unlocked(i) and not Game.is_annex(i) and Game.room_cells(i).size() == 1 				and not str(Game.s.rooms[i].type) in ["engine", "empty", "quarters"]:
			Game.s.rooms[i] = {"type": "empty", "level": 1, "job": {}}
	for d in Game.s.dwellers:
		d.room = -1
	for i in (Game.s.get("squad", []) as Array).size():
		Game.s.squad[i] = -1
	while Game.s.dwellers.size() < 3:
		Game.recruit_random()
	Game.s.erase("rx")
	var a := Dev.rx_build(Saloon.TYPE)
	var b := Dev.rx_build(Saloon.TYPE)
	_check("saloon: two Saloons built (%d, %d), a room to work in (%d)" % [a, b, work], a >= 0 and b >= 0 and work >= 0)
	if a < 0 or b < 0 or work < 0:
		_saloon_restore(keep_res, keep_rooms, keep_dw, keep_squad, keep_rx)
		return
	var d1: Dictionary = Game.s.dwellers[0]
	var d2: Dictionary = Game.s.dwellers[1]
	var d3: Dictionary = Game.s.dwellers[2]
	for d in [d1, d2, d3]:
		d.away_until = 0.0
		d.erase("exp")
		d.strike = false
	d1.room = work
	d2.room = -1
	d3.room = work
	Game.rooms_changed.emit()
	Game.dwellers_changed.emit()
	await wait(0.4)
	var rv = main.vehicle.room_views.filter(func(v): return v.slot == a)[0]
	_check("saloon: the room shows its art and the steam strip at (22,19)", rv.interior.texture == Atlas.tex("room_salvagers_saloon")
		and rv.anims.size() == 1 and rv.anims[0].position == Vector2(22, 19) and rv.anims[0].prefix == "fx_room_saloon_steam")
	var steam: RoomAnim = rv.anims[0]
	_check("saloon: an empty Saloon holds the empty rest frame", steam.cur_frame == 0)
	# --- start: pay once, only the diners leave their work
	Game.s.res.power = maxf(80.0, float(Game.s.res.power))
	Game.s.res.food = 50.0
	Game.s.res.water = 50.0
	var id1 := int(d1.id)
	var id2 := int(d2.id)
	var id3 := int(d3.id)
	_check("saloon: nobody / three people / an unknown id can't start", Saloon.start_block(a, []) != "" and Saloon.start_block(a, [id1, id2, id3]) != ""
		and Saloon.start_block(a, [999999]) != "")
	var j := Saloon.start(a, [id1, id2, id2])
	var again := Saloon.start(a, [id1, id2])
	_check("saloon: a supper starts and pays 8 food + 4 water once; a second tap is refused", not j.is_empty() and again.is_empty()
		and is_equal_approx(float(Game.s.res.food), 42.0) and is_equal_approx(float(Game.s.res.water), 46.0) and Saloon.diners(j) == [id1, id2])
	_check("saloon: the diners sit in the Saloon, the third keeps working", int(d1.room) == a and int(d2.room) == a and int(d3.room) == work
		and Game.room_workers(work).has(d3) and not Game.room_workers(work).has(d1))
	_check("saloon: a diner can't sit at the other Saloon meanwhile", Saloon.start_block(b, [id1]) != "" and Saloon.diner_block(d1) != "")
	await wait(0.6)
	_check("saloon: steam moves while they eat (frame %d)" % steam.cur_frame, steam.cur_frame != 0 or steam._t > 0.0)
	await shot("saloon_supper")
	var pw := float(Game.s.res.power)
	Game.s.res.power = 0.0
	await wait(0.3)
	_check("saloon: a dark Saloon holds the steam at rest", steam.cur_frame == 0 and RoomX.paused_why(j) == "dark")
	Game.s.res.power = pw
	Features.set_override("features", "rooms_expansion", false)
	await wait(0.3)
	_check("saloon: switch off holds the steam at rest", steam.cur_frame == 0)
	Features.set_override("features", "rooms_expansion", null)
	# --- the meal ends: diners back to work, cooldown shared by both Saloons
	var happy0 := float(d1.happy)
	d2.happy = 97.0
	RoomX.tick(Saloon.duration() + 1.0, false)
	_check("saloon: the meal ends, the diners go back where they came from", bool(j.done) and int(d1.room) == work and int(d2.room) == -1)
	_check("saloon: no happiness before the claim", is_equal_approx(float(d1.happy), happy0))
	_check("saloon: both diners are on cooldown in every Saloon (%.0fs)" % Saloon.cd_left(id1), is_equal_approx(Saloon.cd_left(id1), Saloon.cooldown())
		and Saloon.start_block(b, [id1]) != "" and Saloon.start_block(b, [id2]) != "" and Saloon.start_block(b, [id3]) == "")
	_check("saloon: an unclaimed supper keeps the table", Saloon.start_block(a, [id3]) != "")
	# --- claim once after a reload (JSON floats)
	Game.s.rx = JSON.parse_string(JSON.stringify(Game.s.rx))
	j = RoomX.job(int(j.id))
	main.chatter.last_talk = []
	var l1 := Saloon.claim(int(j.id))
	var l2 := Saloon.claim(int(j.id))
	d1 = Game.dweller_by_id(id1)
	d2 = Game.dweller_by_id(id2)
	_check("saloon: claimed once: +8 happiness, capped at 100, one bond, a two-line talk", l1.size() == 2 and l2.is_empty()
		and is_equal_approx(float(d1.happy), minf(100.0, happy0 + 8.0)) and is_equal_approx(float(d2.happy), 100.0) and Saloon.bonds(id1, id2) == 1
		and main.chatter.last_talk.size() == 2 and int(main.chatter.last_talk[0][0]) == id1)
	# --- cooldown runs on the game clock, frozen while the switch is off
	Features.set_override("features", "rooms_expansion", false)
	var cd0 := Saloon.cd_left(id1)
	RoomX.tick(60.0, false)
	_check("saloon: cooldowns freeze with the switch off", is_equal_approx(Saloon.cd_left(id1), cd0))
	Features.set_override("features", "rooms_expansion", null)
	RoomX.tick(Saloon.cooldown() + 1.0, false)
	_check("saloon: the cooldown runs out", Saloon.cd_left(id1) == 0.0 and Saloon.diner_block(d1) == "")
	# --- stale diner: moved elsewhere mid-meal = no reward; the other one still eats
	var j2 := Saloon.start(a, [id1, id3])
	Game.assign(d3, work)
	RoomX.tick(Saloon.duration() + 1.0, false)
	var h3 := float(d3.happy)
	var l3 := Saloon.claim(int(j2.id))
	_check("saloon: someone moved away mid-meal gets nothing, the other diner eats alone", not j2.is_empty() and l3.size() == 1
		and int(l3[0][0]) == id1 and is_equal_approx(float(d3.happy), h3) and Saloon.cd_left(id3) == 0.0 and Saloon.bonds(id1, id3) == 0)
	# --- demolition mid-meal: diners back to work, no reward, no refund
	Dev.saloon_clear_cd()
	d1.room = work
	var food0 := float(Game.s.res.food)
	var j3 := Saloon.start(a, [id1])
	var paid := float(Game.s.res.food)
	var h1 := float(d1.happy)
	Game.demolish_room(a)
	RoomX.tick(1.0, false)
	_check("saloon: demolished mid-meal: the job is gone, the diner is back at work, no refund, no reward", not j3.is_empty() and paid < food0
		and RoomX.job(int(j3.id)).is_empty() and int(d1.room) == work and is_equal_approx(float(d1.happy), h1)
		and is_equal_approx(float(Game.s.res.food), paid))
	# --- close-up: pick two people, start, then claim with the real buttons
	a = Dev.rx_build(Saloon.TYPE)
	Dev.saloon_clear_cd()
	main.open_closeup(a)
	await wait(0.6)
	var cu: RoomCloseup = main.hud.room_closeup
	var pick: Button = cu.find_child("SupperPickButton", true, false)
	_check("saloon: the close-up offers the supper", pick != null and not pick.disabled)
	if pick:
		pick.pressed.emit()
		await wait(0.3)
	cu._diners = [id1, id2]
	cu.refresh()
	await wait(0.2)
	var go: Button = cu.find_child("SupperStartButton", true, false)
	_check("saloon: two diners picked, the start button is live", go != null and not go.disabled)
	await shot("saloon_pick")
	if go:
		go.pressed.emit()
		await wait(0.3)
	var j4 := Saloon.supper(a)
	_check("saloon: started from the close-up", not j4.is_empty() and cu.mode == "main" and Saloon.diners(j4).size() == 2)
	Dev.rx_finish_jobs()
	await wait(0.4)
	var claim_btn: Button = cu.find_child("SupperClaimButton", true, false)
	_check("saloon: a finished supper shows the claim button", claim_btn != null)
	if claim_btn:
		claim_btn.pressed.emit()
		await wait(0.3)
	_check("saloon: claimed from the close-up, bond 2 for the pair", Saloon.supper(a).is_empty() and Saloon.bonds(id1, id2) == 2)
	await shot("saloon_closeup")
	cu.close()
	await wait(0.3)
	# --- GOD
	Game.s["outage"] = {}       # a random short circuit (Game._tick_outages) on the Saloon would pause its job
	Dev.saloon_clear_cd()
	var gj := Dev.saloon_supper()
	Dev.rx_finish_jobs()
	RoomX.tick(0.1, false)
	Dev.saloon_claim_all()
	Game.s.rooms[a].level = 3
	_check("saloon: a Lv.3 Saloon serves supper 30%% faster (%.0fs)" % Saloon.duration(a), is_equal_approx(Saloon.duration(a), Saloon.duration() * 0.7)
		and is_equal_approx(Saloon.duration(), 90.0))
	_check("saloon: GOD starts, finishes and claims a supper", not gj.is_empty() and RoomX.jobs().is_empty() and int(Saloon.st().meals) >= 4)
	_saloon_restore(keep_res, keep_rooms, keep_dw, keep_squad, keep_rx)
	await wait(0.2)


## MV-716 rear gunner post: registered under its own switch, 64x52 art + flash strip, default rear room of a new game
## (switch off = the old layout), the crew on its gun shoot enemies in Combat (also in a power-out), RoomAnim "firing",
## the v3 set (L1-L3, man_gun stand, shoot clip) and the GOD action.
func _gunner_room_test() -> void:
	_no_events()
	if Game.active_event != "":
		Game.cancel_event()
		main.hud.event_popup.close()
	var keep: Dictionary = Game.s.duplicate(true)
	var T := RearGunner.TYPE
	Dev.feature_set("room_squad", false)    # MV-716 checks the post with the roof squad; MV-727 has its own test
	# --- registry + art
	var def := Data.room_def(T)
	_check("gunner_room: registered (Lv.%d, %s, %d scrap)" % [int(def.get("unlock", 0)), def.get("stat", ""), int(def.get("cost", 0))],
		RoomX.is_rx(T) and str(def.get("feature", "")) == "gunner_room" and Data.room_art(T) == "room_rear_gunner")
	var bg: Array = Atlas.regions.get("room_rear_gunner", [])
	_check("gunner_room: room_rear_gunner is 64x52 in the atlas", bg.size() == 4 and int(bg[2]) == 64 and int(bg[3]) == 52)
	var flash_ok := true
	for f in 4:
		var r: Array = Atlas.regions.get("fx_room_gunner_flash_%d" % f, [])
		flash_ok = flash_ok and r.size() == 4 and int(r[2]) == 6 and int(r[3]) == 5
	_check("gunner_room: muzzle flash strip = 4 frames 6x5", flash_ok)
	Dev.feature_set("gunner_room", true)
	_check("gunner_room: in the build menu while both switches are on", Data.buildable().has(T))
	Dev.feature_set("gunner_room", false)
	_check("gunner_room: switch off = not in the build menu", not Data.buildable().has(T))
	# --- default layout of a new game
	Dev.feature_set("gunner_room", null)
	Game.setup_default_state()
	var clara := {}
	for d in Game.s.dwellers:
		if str(d.get("lore", "")) == "clara":
			clara = d
	_check("gunner_room: a new game has it in the rear slot of the ground floor, purifier in front, Clara on water",
		str(Game.s.rooms[2].type) == T and str(Game.s.rooms[0].type) == "water" and str(Game.s.rooms[1].type) == "kitchen"
		and not clara.is_empty() and int(clara.room) == 0)
	Dev.feature_set("gunner_room", false)
	Game.setup_default_state()
	_check("gunner_room: switch off = the old starting layout", str(Game.s.rooms[2].type) == "water" and str(Game.s.rooms[0].type) == "empty")
	Dev.feature_set("gunner_room", null)
	Game.setup_default_state()
	Game.s.combat.threat = 0.0
	# --- the gun: nobody on it = no gun, a crew member = a gun with damage
	_check("gunner_room: an empty post has no gun", RearGunner.guns().is_empty() and RearGunner.dps() == 0.0)
	var gunner := {}
	for d in Game.s.dwellers:
		if Game.squad_role(d) < 0 and int(d.room) != Data.CAB_SLOT:
			gunner = d
			break
	_check("gunner_room: a crew member takes the gun", not gunner.is_empty() and Game.assign(gunner, 2))
	var g := RearGunner.guns()
	_check("gunner_room: one gun, %.1f dmg a shot" % (float(g[0].dmg) if g.size() > 0 else 0.0), g.size() == 1 and float(g[0].dmg) > 0.0 and RearGunner.dps() > 0.0)
	var lv1 := float(g[0].dmg) if g.size() > 0 else 0.0
	Game.s.rooms[2].level = 3
	_check("gunner_room: Lv.3 hits harder", RearGunner.guns().size() == 1 and float(RearGunner.guns()[0].dmg) > lv1 * 1.5)
	Game.s.rooms[2].level = 1
	# --- in a fight: no squad, no turret, only the post shoots
	Game.s.squad = [-1, -1, -1]
	Game.s.van_gear.turret = null
	Combat.rebuild_heroes()
	var shots := [0]
	var count := func(from_kind, _a, _b, _c, _d): if from_kind == "room_gun": shots[0] += 1
	Combat.shot.connect(count)
	var mobs: Array = Combat.BIOME_MOBS.get(Combat.biome_id(), Combat.BIOME_MOBS.industrial)
	Combat.debug_spawn([{"t": 0.0, "mob": mobs[0], "lvl": 1, "no_mutate": true}], false)
	var hurt := false
	var firing := false
	for i in 400:
		Combat.tick(0.1)
		firing = firing or RoomX.active(2, "firing")
		for e in Combat.enemies:
			if float(e.hp) < float(e.max):
				hurt = true
		if shots[0] >= 3 and hurt:
			break
	_check("gunner_room: the post shoots the chaser (%d shots)" % shots[0], shots[0] >= 1 and (hurt or Combat.enemies.is_empty()))
	_check("gunner_room: the muzzle flash plays while they fire", firing)
	await shot("gunner_room_fight")
	# a power-out doesn't stop a manual gun
	var before: int = shots[0]
	Game.s.outage[str(2)] = 30.0
	_check("gunner_room: the post is dark", Game.room_dark(2))
	Combat.debug_spawn([{"t": 0.0, "mob": mobs[0], "lvl": 1, "no_mutate": true}], false)
	for i in 400:
		Combat.tick(0.1)
		if shots[0] > before:
			break
	_check("gunner_room: still fires in a power-out", shots[0] > before)
	Dev.feature_set("gunner_room", false)
	_check("gunner_room: switch off = the gun is silent", RearGunner.guns().is_empty() and not RoomX.active(2, "firing"))
	Dev.feature_set("gunner_room", null)
	Combat.shot.disconnect(count)
	Combat._clear_enemies()
	# --- v3 set
	var lv_ok := true
	var stand_ok := true
	for lv in 3:
		var ld := V3Art.level(T, lv + 1)
		lv_ok = lv_ok and not ld.is_empty() and ld.has("idle")
		stand_ok = stand_ok and (ld.get("hotspots", []) as Array).any(func(h): return str(h.get("action", "")) == "man_gun" and (h as Dictionary).has("stand"))
	_check("gunner_room: v3 set L1-L3 with the idle overlay", V3Art.has_room(T) and lv_ok)
	_check("gunner_room: every level has a man_gun stand point", stand_ok)
	var sf := V3Art.crew_frames(V3Art.crew_ids()[0]) if not V3Art.crew_ids().is_empty() else null
	_check("gunner_room: the v3 crew have a shoot clip", sf != null and sf.has_animation("shoot"))
	# --- GOD
	var slot := Dev.gunner_demo(2)
	_check("gunner_room: GOD demo puts crew on the gun (slot %d)" % slot, slot >= 0 and RearGunner.gunners(slot).size() >= 1)
	Combat._clear_enemies()
	Dev.feature_set("room_squad", null)
	Game.s = keep
	Combat.rebuild_heroes()
	Game.rooms_changed.emit()
	Game.dwellers_changed.emit()
	Game.resources_changed.emit()


## MV-727: the defence squad is the crew of the rear gunner room (switch room_squad): no roof crew, turret or roof gun
func _room_squad_test() -> void:
	_no_events()
	if Game.active_event != "":
		Game.cancel_event()
		main.hud.event_popup.close()
	var keep: Dictionary = Game.s.duplicate(true)
	var T := RearGunner.TYPE
	Dev.feature_set("gunner_room", null)
	Dev.feature_set("room_squad", null)
	_check("room_squad: on in the config", Features.on("room_squad") and RearGunner.squad_on())
	Game.setup_default_state()
	Combat.rebuild_heroes()
	Game.s.combat.threat = 0.0
	var leo := {}
	for d in Game.s.dwellers:
		if str(d.get("lore", "")) == "leo":
			leo = d
	var post := RearGunner.post()
	_check("room_squad: a new game fights from the gunner room in the rear slot (slot %d)" % post, Combat.room_mode() and post == 2)
	_check("room_squad: Leo is its gunner and works in the room, Mark loads", not leo.is_empty() and Game.squad_role(leo) == 0 and int(leo.room) == post
		and int(Game.s.squad[1]) >= 0 and int(Game.dweller_by_id(int(Game.s.squad[1])).room) == post and int(Game.s.squad[2]) < 0)
	_check("room_squad: Vault Lv1 opens 2 slots, roles gunner / loader / spotter", Combat.slots_unlocked() == 2 and Game.room_capacity(post) == 2
		and Combat.role(0).id == "gunner" and Combat.role(1).id == "loader" and Combat.role(2).id == "spotter")
	_check("room_squad: no roof turret mod", not Mods.enabled("roof_turret"))
	# --- build rules: one room, rear slots only
	var floors := Game.floors()
	_check("room_squad: a second gunner room is refused", RearGunner.build_block(5 if floors > 1 else 0) != "" and not Game.build_room(0, T))
	var saved: Dictionary = Game.s.rooms[post].duplicate(true)
	Game.s.rooms[post] = {"type": "empty", "level": 1, "job": {}, "build": {}}
	_check("room_squad: front / middle slots refuse it", RearGunner.build_block(0) != "" and RearGunner.build_block(1) != "")
	_check("room_squad: any rear slot takes it", RearGunner.build_block(2) == "" and (floors < 2 or RearGunner.build_block(5) == ""))
	_check("room_squad: no room = the old roof squad", not Combat.room_mode())
	Game.s.rooms[post] = saved
	RearGunner.sync_squad()
	# --- the fight: one gun from the hatch, enemies hit the hull, nobody on the roof
	var kinds := {}
	var hits := {}
	var count := func(from_kind, _a, _b, _c, _d): kinds[from_kind] = int(kinds.get(from_kind, 0)) + 1
	var hcount := func(kind, _a, _b, _c): hits[kind] = int(hits.get(kind, 0)) + 1
	Combat.shot.connect(count)
	Combat.hit.connect(hcount)
	Combat.rebuild_heroes()
	var mobs: Array = Combat.BIOME_MOBS.get(Combat.biome_id(), Combat.BIOME_MOBS.industrial)
	var q := []
	for i in 4:
		q.append({"t": 0.2 * i, "mob": mobs[i % mobs.size()], "lvl": 3, "no_mutate": true})
	Combat.debug_spawn(q, false)
	for i in 600:
		Combat.tick(0.1)
		if int(kinds.get("room_gun", 0)) >= 5 and int(hits.get("van", 0)) >= 1:
			break
	_check("room_squad: the gunner fires out of the hatch (%d shots)" % int(kinds.get("room_gun", 0)), int(kinds.get("room_gun", 0)) >= 1)
	_check("room_squad: no roof hero / turret / roof gun shots", not kinds.has("hero") and not kinds.has("turret") and not kinds.has("roof"))
	_check("room_squad: enemies hit the hull, never the crew", not hits.has("hero") and not hits.has("dodge"))
	_check("room_squad: nobody stands on the roof", (main.combat_view.hero_nodes as Array).all(func(nd): return nd == null))
	await shot("room_squad_fight")
	Combat._clear_enemies()
	var g1 := RearGunner.gun_stats()
	_check("room_squad: the gun uses the gunner's gear + the mounted turret (%.1f dmg)" % float(g1.get("dmg", 0)),
		not g1.is_empty() and float(g1.dmg) > float(Combat.hero_stats(leo, 0).dmg))
	_check("room_squad: the loader shoots too", RearGunner.shooters().size() == 2 and Combat.squad_dps() > float(g1.dps))
	Game.set_squad(1, -1)
	var g0 := RearGunner.gun_stats()
	# --- full squad at Lv3
	var n := Dev.room_squad_full()
	var g3 := RearGunner.gun_stats()
	_check("room_squad: Vault Lv2 opens 3 slots and GOD fills them (%d)" % n, Combat.slots_unlocked() == 3 and n == 3)
	_check("room_squad: loader = faster, spotter = more crit and range, Lv3 room = harder", float(g3.aspd) > float(g0.aspd) and float(g3.crit) > float(g0.crit)
		and float(g3.range) > float(g0.range) and float(g3.dmg) > float(g0.dmg) * 1.5)
	var all_in := true
	for did in Game.s.squad:
		all_in = all_in and int(Game.dweller_by_id(int(did)).room) == post
	_check("room_squad: the whole squad works in the room", all_in and RearGunner.gunners(post).size() == 3)
	# --- leaving the room leaves the squad and the other way round
	var kitchen := -1
	for i in Game.s.rooms.size():
		if str(Game.s.rooms[i].type) == "kitchen":
			kitchen = i
	var spot := Game.dweller_by_id(int(Game.s.squad[2]))
	Game.assign(spot, kitchen)
	_check("room_squad: sent to the kitchen = off the squad", Game.squad_role(spot) < 0 and int(Game.s.squad[2]) < 0)
	var ld := Game.dweller_by_id(int(Game.s.squad[1]))
	Game.set_squad(1, -1)
	_check("room_squad: taken off the squad = out of the room", int(ld.room) != post)
	Game.assign(ld, post)
	_check("room_squad: put to work in the room = back on the squad", Game.squad_role(ld) >= 0)
	# --- switch off = the old roof squad
	Dev.feature_set("room_squad", false)
	Combat.rebuild_heroes()
	_check("room_squad: switch off = roof roles again", not Combat.room_mode() and Combat.role(1).id == "bruiser" and Mods.enabled("roof_turret"))
	Dev.feature_set("room_squad", null)
	Combat.shot.disconnect(count)
	Combat.hit.disconnect(hcount)
	Combat._clear_enemies()
	Game.s = keep
	Combat.rebuild_heroes()
	Game.rooms_changed.emit()
	Game.dwellers_changed.emit()
	Game.squad_changed.emit()
	Game.resources_changed.emit()


func _saloon_restore(res: Dictionary, rooms: Array, dw: Array, squad: Array, rx) -> void:
	Game.s.res = res
	Game.s.rooms = rooms
	Game.s.dwellers = dw
	if Game.s.has("squad"):
		Game.s.squad = squad
	if rx == null:
		Game.s.erase("rx")
	else:
		Game.s.rx = rx
	Game.rooms_changed.emit()
	Game.dwellers_changed.emit()
	Game.resources_changed.emit()


## MV-250: hull warning stages (50 / 25 / 10 %), hysteresis, one alert per worse stage, red frame + strip, the
## strip's repair button, shake only with the setting on, switch off = nothing
## MV-536: buses + settings, every stream loads (beds loop), biome / weather crossfade, thunder, effects from game
## signals and button taps, the switches off = silence, GOD previews
## MV-555: loops crossfade between two players on the default playback type (browser samples on the web), the Master
## limiter follows audio_clean, and switching it off falls back to the MV-536 stream loops
func _audio_clean_test() -> void:
	Features.set_override("features", "audio_clean", null)
	await wait(0.1)
	var bad := []
	for id in Sound.layers:
		var L: Dictionary = Sound.layers[id]
		if L.q == null or (L.p as AudioStreamPlayer).playback_type != AudioServer.PLAYBACK_TYPE_DEFAULT 				or (L.q as AudioStreamPlayer).playback_type != AudioServer.PLAYBACK_TYPE_DEFAULT:
			bad.append(id)
	_check("audio: clean loops use two players on the default (web sample) playback %s" % [bad], bad.is_empty() and Sound.layers.has("industrial"))
	_check("audio: the Master hard limiter is on", Sound.limiter_on())
	var L: Dictionary = Sound.layers["industrial"]
	var first: AudioStreamPlayer = L.p
	L.pos = Sound.cycle_sec("industrial") - 0.05
	await wait(0.2)
	_check("audio: at the end of a cycle the other player takes over and both share the tail",
		L.p != first and float(L.xf) >= 0.0 and (L.p as AudioStreamPlayer).playing and first.playing and float(L.pos) < 0.5)
	await wait(Sound.LOOP_TAIL + 0.3)
	_check("audio: after the tail only the new player runs and the bed still plays",
		float(L.xf) < 0.0 and not first.playing and (L.p as AudioStreamPlayer).playing and Sound.is_playing("industrial"))
	Features.set_override("features", "audio_clean", false)
	await wait(0.6)
	var stream_ok := Sound.layers.has("industrial") and Sound.layers["industrial"].q == null 		and (Sound.layers["industrial"].p as AudioStreamPlayer).playback_type == AudioServer.PLAYBACK_TYPE_STREAM 		and ((Sound.layers["industrial"].p as AudioStreamPlayer).stream as AudioStreamWAV).loop_mode == AudioStreamWAV.LOOP_FORWARD
	_check("audio: audio_clean off = MV-536 stream loops, limiter off", stream_ok and Sound.is_playing("industrial") and not Sound.limiter_on())
	Features.set_override("features", "audio_clean", null)
	await wait(0.6)
	_check("audio: audio_clean back on rebuilds the crossfading layers", Sound.layers.has("industrial") and Sound.layers["industrial"].q != null
		and Sound.is_playing("industrial") and Sound.limiter_on())


## MV-555: resources in, road event good / bad, expedition out / encounter / home / failed / haul
func _audio_cues_test() -> void:
	var grew := func(id: String, before: Dictionary): return int(Sound.played.get(id, 0)) > int(before.get(id, 0))
	# rooms keep floating +N during a full run, so the gap is long and cleared here: only these calls count
	Features.set_override("tune", "audio.res_gap", 30.0)
	Sound._last_at.erase("res_gain")
	var b := Sound.played.duplicate()
	Sound._on_floating_text(0, "+5", "food")
	Sound._on_floating_text(1, "+7", "water")
	_check("audio: a room's +N plays resources-in once, then waits audio.res_gap", int(Sound.played.get("res_gain", 0)) == int(b.get("res_gain", 0)) + 1)
	Sound._on_floating_text(2, "DONE", "hammer")
	_check("audio: a finished build is not a resource sound", int(Sound.played.get("res_gain", 0)) == int(b.get("res_gain", 0)) + 1)
	Sound._on_event_resolved("x", "fight", {"ok": true})
	Sound._on_event_resolved("x", "fight", {"ok": false})
	Sound._on_event_resolved("x", "ignore", {"ok": true})
	_check("audio: road event won = event_good, lost = event_bad", grew.call("event_good", b) and grew.call("event_bad", b)
		and int(Sound.played.get("event_good", 0)) == int(b.get("event_good", 0)) + 1)
	await wait(0.1)
	b = Sound.played.duplicate()
	Sound._on_expedition_started()
	Sound.cue("exp_encounter")
	Game.toast.emit("test", "good")
	await wait(0.1)
	_check("audio: expedition out + encounter cues play and keep the toast quiet", grew.call("exp_start", b) and grew.call("exp_encounter", b)
		and not grew.call("depart", b) and not grew.call("toast_good", b))
	b = Sound.played.duplicate()
	Sound._on_expedition_finished({"ok": true, "gain": {"food": 10}, "gear": 0})
	await wait(1.6)
	_check("audio: expedition home safe, then the haul is unpacked", grew.call("exp_home", b) and grew.call("exp_loot", b))
	b = Sound.played.duplicate()
	Sound._on_expedition_finished({"ok": false, "gain": {}, "gear": 0})
	await wait(1.6)
	_check("audio: a failed expedition plays exp_fail and no haul", grew.call("exp_fail", b) and not grew.call("exp_loot", b))
	Features.set_override("features", "audio_cues", false)
	await wait(0.1)
	b = Sound.played.duplicate()
	Sound._on_expedition_started()
	Sound._on_expedition_finished({"ok": true, "gain": {"food": 1}, "gear": 0})
	Sound._on_event_resolved("x", "fight", {"ok": true})
	await wait(0.1)
	_check("audio: audio_cues off = the MV-536 depart / return, no cues", grew.call("depart", b) and grew.call("return", b)
		and not grew.call("exp_start", b) and not grew.call("event_good", b))
	Features.set_override("features", "audio_cues", null)
	Features.set_override("tune", "audio.res_gap", null)
	b = Sound.played.duplicate()
	Dev.sound_preview("sound", "exp_loot")
	_check("audio: GOD plays a single cue", grew.call("exp_loot", b))


func _audio_test() -> void:
	_no_events()
	var keep_biome := int(Game.s.biome)
	var keep_weather := str(Game.s.weather)
	Features.set_override("tune", "audio.fade_sec", 0.3)
	for b in ["Music", "Ambience", "SFX", "UI"]:
		# no send = mixed into Master (MV-560: set_bus_send silenced the web build)
		_check("audio: bus %s exists and mixes into Master" % b, AudioServer.get_bus_index(b) > 0 and str(AudioServer.get_bus_send(AudioServer.get_bus_index(b))) in ["", "Master"])
	var keep_amb = Settings.get_value("ambience")
	var keep_ui = Settings.get_value("ui")
	Settings.set_value("ambience", 0.4)
	Settings.set_value("ui", 0.3)
	_check("audio: ambience / ui volume settings drive their buses", absf(AudioServer.get_bus_volume_linear(AudioServer.get_bus_index("Ambience")) - 0.4) < 0.01
		and absf(AudioServer.get_bus_volume_linear(AudioServer.get_bus_index("UI")) - 0.3) < 0.01)
	Settings.set_value("ambience", keep_amb)
	Settings.set_value("ui", keep_ui)
	var missing := []
	var not_looping := []
	for id in Sound.all_ids():
		var st := Sound.stream(id)
		if st == null:
			missing.append(id)
		elif Sound._is_loop(id):
			# MV-555: cycle + LOOP_TAIL, played once per turn; the fallback copy loops over the cycle alone
			var fb := Sound.loop_stream(id) as AudioStreamWAV
			if not st is AudioStreamWAV or (st as AudioStreamWAV).loop_mode != AudioStreamWAV.LOOP_DISABLED or fb == null 					or fb.loop_mode != AudioStreamWAV.LOOP_FORWARD or absf(float(fb.loop_end) / float(fb.mix_rate) - Sound.cycle_sec(id)) > 0.01 					or Sound.cycle_sec(id) < 3.0:
				not_looping.append(id)
	_check("audio: all %d sounds load %s" % [Sound.all_ids().size(), missing], missing.is_empty())
	_check("audio: every bed / weather / music file is a cycle + crossfade tail, the fallback loops the cycle %s" % [not_looping], not_looping.is_empty())
	_check("audio: unlocked on desktop (web waits for the first tap)", Sound.unlocked)
	# biome bed + engine
	Dev.goto_biome(0)
	await wait(0.8)
	_check("audio: industrial bed plays in biome 1", Sound.is_playing("industrial") and float(Sound.layer("industrial").cur) > 0.5)
	_check("audio: engine layer runs while the game runs", Sound.is_playing("engine") or Sound._engine_now() == "off")
	await _audio_clean_test()
	Dev.goto_biome(1)
	await wait(0.05)
	_check("audio: biome change crossfades (desert up, industrial down)", float(Sound.layer("desert").target) > 0.0 and float(Sound.layer("industrial").target) == 0.0)
	await wait(0.8)
	_check("audio: after the fade only the desert bed plays", Sound.is_playing("desert") and not Sound.is_playing("industrial"))
	# weather
	Game.force_weather("rain")
	await wait(0.8)
	_check("audio: rain layer plays", Sound.is_playing("rain") and float(Sound.layer("rain").cur) > 0.5)
	Game.force_weather("snow")
	await wait(0.05)
	_check("audio: weather change crossfades (snow up, rain down)", float(Sound.layer("snow").target) > 0.0 and float(Sound.layer("rain").target) == 0.0)
	await wait(0.8)
	_check("audio: after the fade rain is silent", not Sound.is_playing("rain") and Sound.is_playing("snow"))
	Game.force_weather("clear")
	await wait(0.8)
	var any_weather := false
	for w in Sound.WEATHER_SOUNDS:
		any_weather = any_weather or Sound.is_playing(w)
	_check("audio: clear sky = no weather layer", not any_weather)
	Game.force_weather("storm")
	Sound._thunder_in = 0.0
	var thunder := int(Sound.played.get("thunder_1", 0)) + int(Sound.played.get("thunder_2", 0))
	await wait(0.3)
	_check("audio: a storm rolls thunder", int(Sound.played.get("thunder_1", 0)) + int(Sound.played.get("thunder_2", 0)) > thunder)
	# effects from game signals and buttons. The game keeps running under the test: a live raid can have 3 van hits
	# already playing (PER_SOUND_MAX) or one inside the sfx gap, so start these four from quiet voices
	for p in Sound._sfx_pool + Sound._ui_pool:
		p.stop()
	for id in ["hit_metal", "build_done", "toast_good", "tap"]:
		Sound._last_at.erase(id)
	var before := Sound.played.duplicate()
	Combat.hit.emit("van", 0, 5.0, false)
	Game.construction_finished.emit(0, "build")
	Game.toast.emit("test", "good")
	var b := UIKit.button("tap", "gray")
	add_child(b)
	await wait(0.05)
	b.pressed.emit()
	b.queue_free()
	var grew := func(id): return int(Sound.played.get(id, 0)) > int(before.get(id, 0))
	_check("audio: van hit / room done / good toast / button tap make their sounds", grew.call("hit_metal") and grew.call("build_done") and grew.call("toast_good") and grew.call("tap"))
	await wait(0.1)
	_check("audio: the same effect is rate limited", Sound.sfx("loot", 0.0) and not Sound.sfx("loot", 0.0))
	# switches off = silence
	Features.set_override("features", "audio_ambience", false)
	Features.set_override("features", "audio_sfx", false)
	await wait(0.9)
	var any := false
	for id in Sound.layers:
		any = any or Sound.is_playing(id)
	_check("audio: audio_ambience off = every bed and weather layer silent", not any)
	await wait(0.1)
	_check("audio: audio_sfx off = no effect plays", not Sound.sfx("demolish") and not Sound.ui("tap"))
	Features.set_override("features", "audio_ambience", null)
	Features.set_override("features", "audio_sfx", null)
	# GOD previews
	Dev.sound_preview("weather", "acid_rain")
	await wait(0.8)
	_check("audio: GOD weather preview plays acid rain over the bed", Sound.is_playing("acid_rain") and Sound.is_playing(Sound.want_bed()))
	Dev.sound_preview("bed", "metro")
	await wait(0.8)
	_check("audio: GOD bed preview plays the metro bed alone", Sound.is_playing("metro") and not Sound.is_playing("acid_rain") and not Sound.is_playing("desert") and Sound.want_weather() == "")
	_check("audio: no title music during a run", float(Sound.layer("title_lofi").target) == 0.0)
	Dev.sound_preview("bgm")
	await wait(0.8)
	var bgm_bus := (Sound.layers["title_lofi"].p as AudioStreamPlayer).bus if Sound.layers.has("title_lofi") else &""
	_check("audio: GOD music preview plays the title BGM on the Music bus", Sound.is_playing("title_lofi") and bgm_bus == &"Music")
	Features.set_override("features", "audio_bgm", false)
	await wait(0.8)
	_check("audio: audio_bgm off = no music", not Sound.is_playing("title_lofi"))
	Features.set_override("features", "audio_bgm", null)
	var n_ui := int(Sound.played.get("confirm", 0))
	Dev.sound_preview("group", "ui")
	await wait(1.0)
	_check("audio: GOD effect group plays its sounds in turn", int(Sound.played.get("confirm", 0)) > n_ui)
	await _audio_cues_test()
	main.hud.open_panel("god")
	main.hud.panels.god.tab = "sound"
	main.hud.panels.god.refresh()
	await wait(0.4)
	await shot("god_sound")
	main.hud.panels.god.close()
	Dev.sound_preview("clear")
	# MV-538: on the industrial map in rain only rain is heard; a GOD weather preview (acid rain) ends with the panel
	# and a forgotten one times out
	Dev.goto_biome(0)
	Game.force_weather("rain")
	await wait(0.9)
	var stray := []
	for w in Sound.WEATHER_SOUNDS:
		if w != "rain" and (Sound.is_playing(w) or float(Sound.layer(w).cur) > 0.0):
			stray.append(w)
	_check("audio: a weather layer is silent unless its weather is active %s" % [stray], stray.is_empty() and Sound.is_playing("rain"))
	main.hud.open_panel("god")
	main.hud.panels.god.tab = "sound"
	main.hud.panels.god.refresh()
	await wait(0.3)
	Dev.sound_preview("weather", "acid_rain")
	await wait(0.8)
	_check("audio: GOD acid-rain preview plays while the panel is open", Sound.is_playing("acid_rain"))
	main.hud.panels.god.close()
	await wait(1.4)
	_check("audio: closing GOD ends the preview, acid rain is silent on the industrial map", Sound.preview.is_empty()
		and not Sound.is_playing("acid_rain") and Sound.is_playing("rain") and Sound.is_playing("industrial"))
	Dev.sound_preview("weather", "acid_rain")
	Sound.preview_left = 0.05
	await wait(1.2)
	_check("audio: a forgotten GOD preview times out", Sound.preview.is_empty() and not Sound.is_playing("acid_rain"))
	Features.set_override("tune", "audio.fade_sec", null)
	Dev.goto_biome(keep_biome)
	Game.force_weather(keep_weather)
	await wait(0.4)
	_check("audio: back to the game's own bed after the preview", Sound.preview.is_empty() and Sound.want_bed() == str(Data.biome(keep_biome).id))


## MV-542 (Parames's report): driving on the world map, the player leaves, the trip ends during the offline catch-up;
## back in the game the vehicle must say it arrived, Go must open the map (not just toggle park), a tap on STOPPED
## and Go into another blocker must say why, and the switch off keeps the old toggle
func _drive_help_test() -> void:
	_no_events()
	var hud: HUD = main.hud
	var keep_power := float(Game.s.res.power)
	var keep_travel := bool(Game.s.traveling)
	var toasts := []
	var grab := func(msg: String, _kind: String = ""): toasts.append(msg)
	Game.toast.connect(grab)
	Features.set_override("features", "seeded_world_map", true)
	WorldMap.ensure()
	WorldMap.reconcile()
	var dest := Dev.world_arrive_offline()
	await wait(0.3)
	var told := toasts.any(func(t): return str(t).contains("เลือกปลายทางใหม่บนแผนที่"))
	if Features.on("offline_summary"):
		told = hud.offline_summary.is_open and _find_text(hud.offline_summary, "เลือกปลายทางใหม่บนแผนที่")
	_check("drive help: the trip ended while away (%s), the away summary says so %s" % [dest, toasts.slice(-1)],
		dest.length() > 0 and not dest.begins_with("no") and dest != "map off" and not WorldMap.driving() and Game.needs_destination() and told)
	if hud.offline_summary.is_open:
		hud.offline_summary.close()
	await wait(0.2)
	_check("drive help: the Go button shows the map while a destination is needed", hud.go_btn.icon != null and hud.go_btn.icon == Atlas.icon("map"))
	hud.go_btn.pressed.emit()
	await wait(0.5)
	var mp: ModalPanel = hud.panels.map
	_check("drive help: Go opens the map instead of parking (open %s, still set to drive %s)" % [mp.is_open, Game.s.traveling], mp.is_open and Game.s.traveling)
	await shot("drive_help_map")
	mp.close()
	await wait(0.3)
	# another blocker (no power) with the map off: Go sets off and says why it can't
	Features.set_override("features", "seeded_world_map", false)
	Game.s.traveling = false
	Game.s.res.power = 0.0
	toasts.clear()
	hud.go_btn.pressed.emit()
	await wait(0.2)
	_check("drive help: Go into another blocker says why %s" % [toasts], Game.s.traveling and toasts.any(func(t): return str(t).begins_with(Loc.t("รถหยุดอยู่: "))))
	# switch off: the old toggle, nothing opens
	Features.set_override("features", "drive_help", false)
	Features.set_override("features", "seeded_world_map", true)
	var was := bool(Game.s.traveling)
	hud.go_btn.pressed.emit()
	await wait(0.3)
	_check("drive help: switch off = Go only toggles drive / park", bool(Game.s.traveling) != was and not hud.panels.map.is_open)
	Features.set_override("features", "drive_help", null)
	Features.set_override("features", "seeded_world_map", null)
	Game.toast.disconnect(grab)
	Game.s.res.power = keep_power
	Game.s.traveling = keep_travel
	Game.travel_changed.emit()


## MV-541: hull repair cost: the size curve, the crew discount and its cap, the partial repair, the switch off = the
## old flat 0.6 full repair, the build menu chunk button and the free regen next to the hull bar
func _hull_repair_test() -> void:
	var keep_hull := float(Game.s.hull)
	var keep_scrap := float(Game.s.res.scrap)
	var keep_rooms := {}
	for d in Game.s.dwellers:
		keep_rooms[int(d.id)] = d.room
	var hmax := Game.hull_max()
	# nobody in the engine room / workshops: no discount
	for d in Game.s.dwellers:
		if int(d.room) == Data.CAB_SLOT or str(Game.room(int(d.room)).get("type", "")) == "workshop":
			d.room = -1
	_check("hull repair: no crew = no discount", is_equal_approx(float(Game.repair_discount().total), 0.0))
	# the size curve: at the reference hull the full 0.6, a hull 300/140 times bigger pays 0.41
	Features.set_override("tune", "repair.ref_hull", hmax)
	var r_ref := Game.repair_rate()
	Features.set_override("tune", "repair.ref_hull", 50.0)    # the tune's lowest value: this hull is "bigger" than the reference
	var r_big := Game.repair_rate()
	var r_big_want := 0.6 * sqrt(50.0 / hmax)
	Features.set_override("tune", "repair.ref_hull", hmax * 2.0)
	var r_small := Game.repair_rate()
	Features.set_override("tune", "repair.ref_hull", null)
	_check("hull repair: bigger hull pays less per HP (ref %.3f, bigger %.3f = 0.6 x sqrt(ref / max) %.3f, smaller never above base %.3f)" % [r_ref, r_big, r_big_want, r_small],
		is_equal_approx(r_ref, 0.6) and absf(r_big - r_big_want) < 0.001 and r_big < 0.6 and is_equal_approx(r_small, 0.6))
	# crew discount: 2 in the engine room, one a Mechanic = 5+5+5 %; six Mechanics hit the 40 % cap
	var crew: Array = Game.s.dwellers.slice(0, 2)
	for d in crew:
		d.room = Data.CAB_SLOT
		d.erase("strike")
	var had_mech: bool = Crew.has(crew[0], "mechanic") or Crew.has(crew[1], "mechanic")
	var keep_tr: Array = Crew.traits(crew[0]).duplicate()
	if not had_mech:
		crew[0].traits = keep_tr + ["mechanic"]
	var dc: Dictionary = Game.repair_discount()
	_check("hull repair: 2 engine crew + a Mechanic = 15 %% or more (%s)" % [dc], float(dc.crew) == 0.10 and float(dc.mechanic) >= 0.05 and float(dc.total) >= 0.15)
	Features.set_override("tune", "repair.mechanic", 0.25)
	Features.set_override("tune", "repair.per_crew", 0.25)
	_check("hull repair: the discount stops at the cap (%.2f)" % float(Game.repair_discount().total), is_equal_approx(float(Game.repair_discount().total), 0.4))
	Features.set_override("tune", "repair.mechanic", null)
	Features.set_override("tune", "repair.per_crew", null)
	# partial repair: 25 % of the max hull, at the discounted rate
	Game.s.hull = hmax * 0.1
	Game.s.res.scrap = 5000.0
	var disc := float(Game.repair_discount().total)
	var want := int(ceil(hmax * 0.25 * Game.repair_rate() * (1.0 - disc)))
	var c25 := Game.repair_cost(0.25)
	var before := float(Game.s.res.scrap)
	var ok := Game.repair_hull(0.25)
	_check("hull repair: 25 %% chunk restores %.0f HP for %d scrap (expected %d)" % [hmax * 0.25, c25, want],
		ok and c25 == want and absf(float(Game.s.hull) - hmax * 0.35) < 0.5 and absf(before - float(Game.s.res.scrap) - c25) < 0.5)
	# the build menu: the chunk button and the regen / discount line; the HUD: +X/m next to the hull bar
	var hud: HUD = main.hud
	hud.open_panel("build")
	await wait(0.5)
	var bp = hud.panels.build
	var part_btn: Button = bp.find_child("RepairPart", true, false)
	var info: Label = bp.find_child("RepairInfo", true, false)
	_check("hull repair: build menu shows the 25 %% button and the free regen line (%s)" % [info.text if info else "none"],
		part_btn != null and part_btn.visible and info != null and info.visible and info.text.contains("HP"))
	await shot("hull_repair_build")
	bp.close()
	await wait(0.3)
	_check("hull repair: the hull bar shows the free repair rate (%s)" % hud.hull_regen_lbl.text,
		Game.hull_regen_pm() < 0.05 or (hud.hull_regen_lbl.visible and hud.hull_regen_lbl.text.begins_with("+")))
	# switch off: the old flat 0.6, always the full repair, no discount
	Features.set_override("features", "hull_repair_v2", false)
	Game.s.hull = hmax * 0.5
	var off_ok := is_equal_approx(Game.repair_rate(), 0.6) and is_equal_approx(float(Game.repair_discount().total), 0.0) 		and Game.repair_cost(0.25) == int(ceil(hmax * 0.5 * 0.6))
	hud.open_panel("build")
	await wait(0.4)
	off_ok = off_ok and not bp.find_child("RepairPart", true, false).visible
	bp.close()
	await wait(0.3)
	Features.set_override("features", "hull_repair_v2", null)
	_check("hull repair: switch off = 0.6 per HP, full repair only, no chunk button", off_ok)
	# put everything back
	crew[0].traits = keep_tr
	for d in Game.s.dwellers:
		if keep_rooms.has(int(d.id)):
			d.room = keep_rooms[int(d.id)]
	Game.s.hull = keep_hull
	Game.s.res.scrap = keep_scrap
	Game.dwellers_changed.emit()


## MV-563: the body grows with the Vault level: van 2, bus 3, rig 4, train 5 floors at Lv1, +1 floor at Lv2 / 4 / 6
## up to 5 (vehf<n>_ shells, cab and wheels where they were); the Vault card / GOD show the next floor at half
## opacity on the vehicle; the trailer rooms move with the body when it grows; switch off = as before
func _five_floors_test() -> void:
	Features.set_override("features", "road_train", false)   # MV-721: this test covers the old 4-vehicle ladder
	Features.set_override("features", "vault_preview_v3", false)   # MV-777: this test covers the half-opacity floor ghost
	_no_events()
	var keep_state: Dictionary = Game.s.duplicate(true)
	var v: Vehicle = main.vehicle
	Features.set_override("features", "five_floors", null)
	var want := {"van": [2, 3, 3, 4, 4, 5], "bus": [3, 4, 4, 5, 5, 5], "rig": [4, 5, 5, 5, 5, 5], "train": [5, 5, 5, 5, 5, 5]}
	var bad := []
	for tr in Data.TIER_ORDER:
		Game.s.tier = tr
		var got := []
		for lv in range(1, 7):
			got.append(Game.floors_at(lv))
		if got != want[tr]:
			bad.append("%s %s" % [tr, got])
		for n in range(int(Data.VEHICLES[tr].floors) + 1, 6):
			for kind in ["veh", "ext"]:
				var r = Atlas.regions.get("%sf%d_%s" % [kind, n, tr])
				if r == null or int(r[2]) != 280 or int(r[3]) != (356 if n == 5 else 300):
					bad.append("%sf%d_%s %s" % [kind, n, tr, r])
	_check("five floors: floors per vehicle and Vault level, and a shell for every grown body %s" % [bad], bad.is_empty())
	# a fresh van: 2 floors, every cell open; the card names the next floor and offers the preview
	Game.s = keep_state.duplicate(true)
	Dev.set_tier("van")
	Dev.set_vault(1)
	var unl_ok := Game.floors() == 2 and Game.slot_count() == 6 + 6 * Game.trailers() and Game.is_slot_unlocked(5) 		and Game.vault_rooms_at(1) == 5 and Game.vault_rooms_at(6) == 14 and Game.vault_banked_rooms() == 0
	_check("five floors: a van starts with 2 open floors, Lv6 = 14 rooms, nothing banked", unl_ok)
	var card := BuildPanel.vault_card_text(1, "", "")
	_check("five floors: the Vault card says the van grows to 3 floors (%s)" % card.left(60), card.contains(Loc.t("รถสูงขึ้นเป็น %d ชั้น (ห้อง +%d)") % [3, 3]))
	main.hud.open_panel("build")
	await wait(0.5)
	var bp = main.hud.panels.build
	var btn_on: bool = bp._floor_btn.visible
	await shot("five_floors_vault_card")
	bp._floor_btn.pressed.emit()
	await wait(0.6)
	var g := v.floor_ghost()
	_check("five floors: 'see new floor' closes the window and shows extf3_van at half opacity", btn_on and not bp.is_open and g != null 		and str(g.get_meta("region")) == "extf3_van" and is_equal_approx(g.modulate.a, 0.5) and is_equal_approx(v.top_y(), v.roof_y() - 40.0 - Vehicle.deck_lift() - 56.0))
	await shot("five_floors_van_preview")
	# upgrading grows the body; trailer rooms and their crew move behind it
	Game.s.res.scrap = 99999.0
	Game.upgrade_vault()
	await wait(0.5)
	var shell: Sprite2D = v._shells.get_child(0)
	# spare fuel drums: on the grown van they stay on the roof (they used to hang above the low cab)
	var keep_ft := int(Game.s.mods.get("fuel_tanks", 0))
	Game.s.mods["fuel_tanks"] = 3
	Mods.mods_changed.emit()
	await wait(0.3)
	var drums := v._mods_root.get_children().filter(func(m): return str(m.get_meta("region", "")) == "mod_fuel_tank" and not m.is_queued_for_deletion())
	_check("five floors: the grown van's 3 fuel drums sit on its roof (%s)" % [drums.map(func(m): return m.position)],
		drums.size() == 3 and drums.all(func(m): return m.position.y < v.roof_y()))
	Game.s.mods["fuel_tanks"] = keep_ft
	Mods.mods_changed.emit()
	_check("five floors: Vault Lv2 grows the van to 3 floors (vehf3_van, %d room views)" % v.room_views.size(),
		Game.floors() == 3 and str(shell.get_meta("region")) == "vehf3_van" and v.room_views.size() == Game.slot_count() and v.floor_ghost() == null)
	var old := {"tier": "train", "vault_level": 1, "trailers": 1, "body_slots": 12, "rooms": [], "dwellers": [{"room": 13}, {"room": 2}, {"room": Data.CAB_SLOT}]}
	for i in 18:
		old.rooms.append({"type": "trailer_mark" if i == 13 else "empty", "level": 1, "job": {}, "build": {}})
	var real: Dictionary = Game.s
	Game.s = old
	var moved := Game.fit_body()
	var lay_ok: bool = moved and Game.s.rooms.size() == 21 and str(Game.s.rooms[16].type) == "trailer_mark" 		and int(Game.s.dwellers[0].room) == 16 and int(Game.s.dwellers[1].room) == 2 and int(Game.s.dwellers[2].room) == Data.CAB_SLOT 		and int(Game.s.body_slots) == 15 and not Game.fit_body()
	Game.s = real
	_check("five floors: an old 4-floor train grows to 5 floors, trailer rooms and crew move with it", lay_ok)
	# every vehicle: its start body with the next floor previewed, then fully grown
	var tier_ok := true
	for tr in Data.TIER_ORDER:
		Dev.set_tier(tr)
		Dev.set_vault(1)
		await wait(0.4)
		var shown := v.preview_next_floor(30.0)
		tier_ok = tier_ok and shown == (tr != "train")
		await wait(0.3)
		await shot("five_floors_%s_lv1" % tr)
		Dev.set_vault(6)
		await wait(0.4)
		tier_ok = tier_ok and str(v._shells.get_child(0).get_meta("region")) == "vehf5_" + tr and is_equal_approx(v._shells.get_child(0).position.y, -56.0) 			and not v.preview_next_floor() and v.room_views.size() == Game.slot_count()
		await shot("five_floors_%s_lv6" % tr)
		if tr == "train":     # the drums ride on the roof, not half behind the nose
			Game.s.mods["fuel_tanks"] = 3
			Mods.mods_changed.emit()
			await wait(0.3)
			var td := v._mods_root.get_children().filter(func(m): return str(m.get_meta("region", "")) == "mod_fuel_tank" and not m.is_queued_for_deletion())
			tier_ok = tier_ok and td.size() == 3 and td.all(func(m): return m.position.y < v.roof_y())
			await shot("five_floors_train_drums")
			Game.s.mods["fuel_tanks"] = 0
			Mods.mods_changed.emit()
	_check("five floors: every vehicle previews its next floor at Lv1 (not the train) and reaches 5 floors at Lv6", tier_ok)
	Dev.five_floors(false)
	await wait(0.4)
	_check("five floors: switch off = the vehicle's own floors and shell (%d floors)" % Game.floors(),
		Game.floors() == int(Game.vehicle_def().floors) and str(v._shells.get_child(0).get_meta("region")) == "veh_" + Game.tier() 		and int(Game.s.body_slots) == Game.main_slots())
	Features.set_override("features", "five_floors", null)
	Game.s = keep_state
	Game.fit_body()
	Dev._vehicle_changed()
	await wait(0.3)
	Features.set_override("features", "road_train", null)
	Features.set_override("features", "vault_preview_v3", null)


## MV-545: the Vault upgrade never promises a room the vehicle has no space for, names the bigger vehicle, and every
## level gives max hull and production (a full vehicle's levels give more production instead); switch off = as before
## MV-557: both build lists (the Build window and an empty slot's list) say what each room does, wrap inside the
## window on phone portrait / landscape, still build on a tap, and the switch off brings back the old rows.
## an empty squad gets a gunner and a loader who are aboard and willing (a squad that is already there stays as it is;
## the room squad has no turret firing on its own, so an empty squad means nobody shoots)
func _ensure_squad() -> void:
	# MV-727: the squad shoots from the gunner room, so the room must exist (an earlier group may have rebuilt the
	# rear slot) and two shooters must be in it, or the pacing numbers depend on what earlier groups left behind
	if RearGunner.squad_on() and RearGunner.post() < 0 and Game.s.rooms.size() > RearGunner.DEFAULT_SLOT:
		Game.s.rooms[RearGunner.DEFAULT_SLOT] = {"type": RearGunner.TYPE, "level": 1, "job": {}, "build": {}}
		Game.rooms_changed.emit()
	for i in mini(2, Combat.slots_unlocked()):
		var cur := int(Game.s.squad[i])
		var who: Dictionary = Game.dweller_by_id(cur) if cur >= 0 else {}
		if not who.is_empty() and not Game.is_away(who):
			continue
		for d in Game.s.dwellers:
			if not Game.is_away(d) and Game.squad_role(d) < 0 and not Crew.refuses(d) and int(d.room) != Data.CAB_SLOT:
				Game.set_squad(i, int(d.id))
				break
	RearGunner.sync_squad()
	Combat.rebuild_heroes()
	print("[autotest] threat squad: room_mode=%s post=%d squad=%s dps=%.1f" % [RearGunner.room_mode(), RearGunner.post(),
		str(Game.s.squad), Combat.squad_dps()])


## MV-727: the pacing numbers depend on how strong the squad is, and earlier groups leave anything from a bare
## crew member to a +15 gear set in it. Give the two shooters the new-game Leo / Mark stats + starter gear and a
## Lv1 gunner room for the test, and put everything back afterwards.
func _pin_squad() -> Dictionary:
	var saved := {"squad": (Game.s.squad as Array).duplicate(), "crew": [], "room": {}, "turret": Game.s.van_gear.turret}
	Game.s.van_gear.turret = Loot.roll_item("turret", 1, 0, "mg_turret")     # the new-game turret part
	var p := RearGunner.post()
	if p >= 0:
		saved.room = {"slot": p, "level": Game.s.rooms[p].level}
		Game.s.rooms[p].level = 1
	var starter := [
		{"str": 4, "int": 3, "agi": 7, "lvl": 2, "gear": {"weapon": Loot.roll_item("weapon", 1, 0, "hunting_rifle")}},
		{"str": 7, "int": 3, "agi": 4, "lvl": 3, "gear": {"weapon": Loot.roll_item("weapon", 1, 0, "pipe_wrench"),
			"armor": Loot.roll_item("armor", 1, 0, "leather_jacket"), "helmet": Loot.roll_item("helmet", 1, 0, "hard_hat")}}]
	for i in 3:
		var d := Game.dweller_by_id(int(Game.s.squad[i]))
		if i >= starter.size() or d.is_empty():
			Game.s.squad[i] = -1
			continue
		var keep := {"id": int(d.id), "missing": []}
		var pin: Dictionary = starter[i].duplicate()
		pin.merge({"traits": [], "skills": {}, "infection": 0.0})    # no sharpshooter / skill tree / infection either
		for k in pin:
			if not d.has(k):
				keep.missing.append(k)
			else:
				keep[k] = d[k].duplicate(true) if (d[k] is Dictionary or d[k] is Array) else d[k]
			d[k] = pin[k]
		saved.crew.append(keep)
	# sync_squad pulls anyone else working in the gunner room into a free squad slot: send them out for the test
	saved["moved"] = []
	for d in Game.s.dwellers:
		if p >= 0 and int(d.room) == p and int(d.id) != int(Game.s.squad[0]) and int(d.id) != int(Game.s.squad[1]):
			saved.moved.append(int(d.id))
			d.room = -1
	RearGunner.sync_squad()
	Combat.rebuild_heroes()
	print("[autotest] threat squad pinned: squad=%s dps=%.1f" % [str(Game.s.squad), Combat.squad_dps()])
	return saved


func _unpin_squad(saved: Dictionary) -> void:
	for keep in saved.crew:
		var d := Game.dweller_by_id(int(keep.id))
		for k in keep:
			if k != "id" and k != "missing":
				d[k] = keep[k]
		for k in keep.missing:
			d.erase(k)
	if not (saved.room as Dictionary).is_empty():
		Game.s.rooms[int(saved.room.slot)].level = saved.room.level
		for id in saved.moved:
			Game.dweller_by_id(int(id)).room = int(saved.room.slot)
	Game.s.squad = saved.squad
	Game.s.van_gear.turret = saved.turret
	RearGunner.sync_squad()
	Combat.rebuild_heroes()


## rooms the empty-slot list offers for this slot (MV-727: the gunner room only in a free rear slot)
func _slot_buildable(slot: int) -> int:
	return Data.buildable().filter(func(t): return t != RearGunner.TYPE or RearGunner.build_block(slot) == "").size()


func _build_effects_test() -> void:
	_no_events()
	var hud: HUD = main.hud
	var saved_size := get_window().size
	var keep_scrap := float(Game.s.res.scrap)
	Game.s.res.scrap = Game.cap("scrap")
	var want := {}
	for t in Data.buildable():
		want[Data.room_effect(t)] = true
	_check("build effects: every buildable room has an effect line", not want.has("") and want.size() > 0)
	# no empty cell left (earlier groups fill the body): empty the last open cell of the body for this check
	# and put its room back afterwards (a room appended past the body has no view, MV-563)
	var made := -1
	var kept := {}
	if not Dev.build_list_preview("slot"):
		for i in range(Game.main_slots() - 1, 0, -1):
			if Game.is_slot_unlocked(i) and not Game.is_annex(i) and Game.room_cells(i).size() == 1:
				made = i
				break
		if made >= 0:
			kept = (Game.s.rooms[made] as Dictionary).duplicate(true)
			Game.s.rooms[made] = {"type": "empty", "level": 1, "job": {}, "build": {}}
			Game.rooms_changed.emit()
	hud.room_closeup.close()
	await wait(0.3)
	for size in [Vector2i(720, 1280), Vector2i(360, 640), Vector2i(1280, 640)]:
		get_window().size = size
		await wait(0.5)
		var screen: Rect2 = hud.get_global_rect()
		# the Build window
		Dev.build_list_preview("menu")
		await wait(0.6)
		var bp: BuildPanel = hud.panels.build
		var fx := bp._grid.find_children("Effect", "Label", true, false)
		var texts := fx.map(func(l): return l.text)
		var box: Rect2 = bp.box.get_global_rect()
		# rows below the fold scroll, so only the width has to fit
		var spill := fx.filter(func(l): return l.get_global_rect().position.x < box.position.x - 1.0 or l.get_global_rect().end.x > box.end.x + 1.0 or l.get_global_rect().size.x < 40.0)
		_check("build effects: %s Build window shows each room's effect (%d of %d), wrapped inside the window %s" % [size, fx.size(), Data.buildable().size(), spill.map(func(l): return l.text)],
			fx.size() == Data.buildable().size() and texts.all(func(x): return want.has(x)) and spill.is_empty() and screen.grow(1.0).encloses(box))
		await shot("build_effects_menu_%dx%d" % [size.x, size.y])
		bp.close()
		await wait(0.3)
		# the empty slot's list
		Dev.build_list_preview("slot")
		await wait(0.9)
		var cu: RoomCloseup = hud.room_closeup
		var cbs := cu._content.get_children().filter(func(n): return n is ChoiceButton and n.has_meta("room_type"))
		var bad := []
		var cbox: Rect2 = cu.box.get_global_rect()
		for cb in cbs:
			var l: Label = cb.find_child("Effect", true, false)
			if l == null or l.text != Data.room_effect(str(cb.get_meta("room_type"))):
				bad.append("%s no effect" % cb.get_meta("room_type"))
			elif _thumb_off(cb) != "":
				bad.append("%s preview %s" % [cb.get_meta("room_type"), _thumb_off(cb)])
			elif not cb.get_global_rect().grow(1.0).encloses(l.get_global_rect()) or cb.get_global_rect().position.x < cbox.position.x - 1.0 or cb.get_global_rect().end.x > cbox.end.x + 1.0:
				bad.append("%s spills" % cb.get_meta("room_type"))
		var slot_rooms := _slot_buildable(cu.slot)     # MV-727: the gunner room only shows in a free rear slot
		_check("build effects: %s empty-slot list shows each room's effect (%d of %d) inside its button %s" % [size, cbs.size(), slot_rooms, bad],
			cbs.size() == slot_rooms and bad.is_empty() and screen.grow(1.0).encloses(cbox))
		await shot("build_effects_slot_%dx%d" % [size.x, size.y])
		if size == Vector2i(720, 1280):
			# a tap on an affordable room still builds it in that slot
			var slot := cu.slot
			var ok_cb = cbs.filter(func(cb): return not cb.disabled)
			if ok_cb.is_empty():
				_check("build effects: an affordable room in the empty-slot list", false)
			else:
				var pick := str(ok_cb[0].get_meta("room_type"))   # the list rebuilds after the tap
				ok_cb[0].button.pressed.emit()
				await wait(0.3)
				_check("build effects: tapping a room in the empty-slot list builds it there (slot %d: %s, wanted %s)" % [slot, Game.s.rooms[slot].type if slot >= 0 else "-", pick],
					slot >= 0 and str(Game.s.rooms[slot].type) == pick)
				Game.demolish_room(slot)
				Game.s.res.scrap = Game.cap("scrap")
		cu.close()
		await wait(0.3)
	# switch off: the old rows, no effect lines
	Dev.build_room_effects(false)
	Dev.build_list_preview("menu")
	await wait(0.5)
	var off_menu: int = hud.panels.build._grid.find_children("Effect", "Label", true, false).size()
	hud.panels.build.close()
	await wait(0.3)
	Dev.build_list_preview("slot")
	await wait(0.6)
	var off_slot: int = hud.room_closeup._content.get_children().filter(func(n): return n is ChoiceButton).size()
	var old_rows: int = hud.room_closeup._content.get_children().filter(func(n): return n is Button).size()
	_check("build effects: switch off = no effect lines, the old plain rows (menu %d, slot %d, rows %d)" % [off_menu, off_slot, old_rows],
		off_menu == 0 and off_slot == 0 and old_rows == _slot_buildable(hud.room_closeup.slot))
	hud.room_closeup.close()
	await wait(0.3)
	Features.set_override("features", "build_room_effects", null)
	if made >= 0 and str(Game.s.rooms[made].type) == "empty":
		Game.s.rooms[made] = kept
		Game.rooms_changed.emit()
	Game.s.res.scrap = keep_scrap
	get_window().size = saved_size
	await wait(0.3)


## MV-557: "" when a ChoiceButton's framed room preview is flush left and as tall as the row (inside the frame inset)
func _thumb_off(cb: ChoiceButton) -> String:
	var th: Control = cb.find_child("ThumbFrame", true, false)
	if th == null or th.find_child("Thumb", true, false) == null:
		return "missing"
	var ins: float = ChoiceButton.THUMB_INSET * cb.get_global_transform().get_scale().y
	var row := cb.get_global_rect()
	var r := th.get_global_rect()
	if absf(r.position.x - row.position.x - ins) > 1.0 or absf(r.size.y - (row.size.y - ins * 2.0)) > 1.0:
		return "%s in %s" % [r, row]
	return ""


func _vault_upgrade_test() -> void:
	var keep_state: Dictionary = Game.s.duplicate(true)
	Features.set_override("features", "five_floors", false)     # MV-563: this checks the per-vehicle bodies
	var keep_tier := str(Game.s.get("tier", "van"))
	var keep_lv := int(Game.s.vault_level)
	var keep_scrap := float(Game.s.res.scrap)
	var keep_hull := float(Game.s.hull)
	var want := {"van": [3, 5, 5, 5, 5, 5], "bus": [3, 5, 6, 8, 8, 8], "rig": [3, 5, 6, 8, 10, 11]}
	var bad := []
	for t in want:
		Game.s.tier = t
		for lv in range(1, 7):
			if Game.vault_rooms_at(lv) != int(want[t][lv - 1]):
				bad.append("%s Lv%d rooms %d" % [t, lv, Game.vault_rooms_at(lv)])
			if lv < 6:
				var txt := BuildPanel.vault_card_text(lv, "", "")
				var gain := int(want[t][lv]) - int(want[t][lv - 1])
				var promises := txt.contains(Loc.t("ห้อง +%d") % 1) or txt.contains(Loc.t("ห้อง +%d") % 2)
				if (gain > 0) != promises or (gain > 0 and not txt.contains(Loc.t("ห้อง +%d") % gain)):
					bad.append("%s Lv%d card '%s'" % [t, lv, txt.left(60)])
	_check("vault upgrade: rooms per vehicle and level, and the card never promises a room it can't give %s" % [bad.slice(0, 3)], bad.is_empty())
	Game.s.tier = "van"
	var full_txt := BuildPanel.vault_card_text(3, "", "")
	_check("vault upgrade: a full van says so and names the bus (%s)" % full_txt.left(90),
		full_txt.contains(Loc.t("ห้องเต็มรถแล้ว (การผลิต +%d%% แทน)") % 10) and full_txt.contains(str(Data.VEHICLES.bus.th)))
	# bonuses: van at Lv6 = +75 hull, x1.65 production (5 levels x 5 % + 4 banked rooms x 10 %); a rig at Lv6 banks none
	Game.s.vault_level = 6
	var h_on := Game.hull_max()
	var p_on := Game.vault_prod_mult()
	var banked := Game.vault_banked_rooms()
	Features.set_override("features", "vault_upgrade_v2", false)
	var h_off := Game.hull_max()
	var p_off := Game.vault_prod_mult()
	Features.set_override("features", "vault_upgrade_v2", null)
	_check("vault upgrade: van Lv6 = +75 max hull, production x1.65 with 4 banked rooms (%.0f vs %.0f, x%.2f, %d banked)" % [h_on, h_off, p_on, banked],
		absf(h_on - h_off - 75.0) < 0.01 and absf(p_on - 1.65) < 0.001 and banked == 4 and is_equal_approx(p_off, 1.0))
	Game.s.tier = "rig"
	_check("vault upgrade: a rig at Lv6 banks no room, production x1.25 (%d, x%.2f)" % [Game.vault_banked_rooms(), Game.vault_prod_mult()],
		Game.vault_banked_rooms() == 0 and absf(Game.vault_prod_mult() - 1.25) < 0.001)
	# the bonus reaches real production
	Game.s.tier = keep_tier
	var slot := -1
	for i in Game.s.rooms.size():
		if Game.is_slot_unlocked(i) and Data.room_def(Game.s.rooms[i].type).has("produce") and not Game.room_workers(i).is_empty() 				and Dictionary(Game.room_rate_pm(i)).values().reduce(func(a, b): return a + float(b), 0.0) > 0.0:
			slot = i
			break
	var r_on := 0.0
	var r_off := 0.0
	if slot >= 0:
		r_on = Dictionary(Game.room_rate_pm(slot)).values().reduce(func(a, b): return a + float(b), 0.0)
		Features.set_override("features", "vault_upgrade_v2", false)
		r_off = Dictionary(Game.room_rate_pm(slot)).values().reduce(func(a, b): return a + float(b), 0.0)
		Features.set_override("features", "vault_upgrade_v2", null)
	_check("vault upgrade: room output follows the Vault bonus (slot %d: %.2f vs %.2f, x%.2f)" % [slot, r_on, r_off, Game.vault_prod_mult()],
		slot >= 0 and r_off > 0.0 and absf(r_on / r_off - Game.vault_prod_mult()) < 0.01)
	# the upgrade toast tells the truth on a full van
	Game.s.tier = "van"
	Game.s.vault_level = 2
	Game.s.res.scrap = 99999.0
	var toasts := []
	var grab := func(msg: String, _kind: String = ""): toasts.append(msg)
	Game.toast.connect(grab)
	Game.upgrade_vault()
	Game.toast.disconnect(grab)
	_check("vault upgrade: upgrading a full van says it gave production, not a room %s" % [toasts], toasts.any(func(t): return str(t).contains("ห้องเต็มรถแล้ว")))
	# the real build menu: new card on, the old "+1 room / new floor" card with the switch off
	Game.s.vault_level = 3
	main.hud.open_panel("build")
	await wait(0.5)
	var bp = main.hud.panels.build
	var on_card: String = bp._frame_info.text
	var on_title: String = bp._frame_title.text
	await shot("vault_upgrade_card")
	Features.set_override("features", "vault_upgrade_v2", false)
	bp.refresh()
	await wait(0.2)
	var off_card: String = bp._frame_info.text
	var off_title: String = bp._frame_title.text
	Features.set_override("features", "vault_upgrade_v2", null)
	bp.close()
	await wait(0.3)
	_check("vault upgrade: the build menu shows the honest card, switch off = the old one (%s | %s)" % [on_card.left(50), off_card.left(40)],
		on_card.contains("ห้องเต็มรถแล้ว") and not on_title.contains("เปิดชั้นใหม่") and off_card.contains(Loc.t("ห้อง +1").left(4)) and off_title.contains("เปิดชั้นใหม่"))
	Game.s.tier = keep_tier
	Game.s.vault_level = keep_lv
	Game.s.res.scrap = keep_scrap
	Features.set_override("features", "five_floors", null)
	Game.s = keep_state
	Game.rooms_changed.emit()
	Game.s.hull = minf(keep_hull, Game.hull_max())
	Game.rooms_changed.emit()
	Game.travel_changed.emit()


func _hull_warning_test() -> void:
	_no_events()
	if Game.active_event != "":
		Game.cancel_event()
		main.hud.event_popup.close()
	var ha: HullAlert = main.hud.hull_alert
	var keep_hull := float(Game.s.hull)
	var keep_scrap := float(Game.s.res.scrap)
	var keep_shake = Settings.get_value("shake")
	_check("hull warning: stage lines 50/25/10 with 5% hysteresis", HullAlert.stage_for(1.0, 0) == 0 and HullAlert.stage_for(0.5, 0) == 1
		and HullAlert.stage_for(0.3, 0) == 1 and HullAlert.stage_for(0.24, 1) == 2 and HullAlert.stage_for(0.09, 2) == 3
		and HullAlert.stage_for(0.28, 2) == 2 and HullAlert.stage_for(0.31, 2) == 1 and HullAlert.stage_for(0.56, 1) == 0)
	var got := []
	var cb := func(st): got.append(st)
	ha.alerted.connect(cb)
	Settings.set_value("shake", true)
	Dev.hull_warning_preview(0)
	await wait(0.3)
	_check("hull warning: full hull = no stage, no strip, no frame", ha.stage == 0 and not ha._strip.visible and ha.pulse_alpha() == 0.0)
	Dev.hull_warning_preview(1)
	await wait(0.3)
	_check("hull warning: under 50% warns once and shows the strip for a while", ha.stage == 1 and got == [1] and ha._strip.visible
		and ha.pulse_alpha() == 0.0)
	main._shake = 0.0
	Dev.hull_warning_preview(2)
	await wait(0.05)
	var shook: bool = main._shake > 0.0
	await wait(0.3)
	_check("hull warning: under 25% alerts again, shakes, red frame + strip stay", ha.stage == 2 and got == [1, 2] and shook and ha._strip.visible
		and ha.pulse_alpha() > 0.0)
	Game.s.hull = Game.hull_max() * 0.27
	await wait(0.3)
	Game.s.hull = Game.hull_max() * 0.24
	await wait(0.3)
	_check("hull warning: hovering on the 25% line doesn't alert again", ha.stage == 2 and got == [1, 2])
	Settings.set_value("shake", false)
	main._shake = 0.0
	Dev.hull_warning_preview(3)
	await wait(0.05)
	var still: bool = is_zero_approx(main._shake)
	await wait(0.3)
	_check("hull warning: the HUD hull bar follows the hull (%.2f)" % main.hud.hull_bar.value, is_equal_approx(main.hud.hull_bar.value, HullAlert.ratio()))
	_check("hull warning: the red frame covers the screen", ha._edge.size.is_equal_approx(main.hud.size) and ha.size.x > 0.0)
	_check("hull warning: under 10% is critical; no shake with the shake setting off", ha.stage == 3 and got == [1, 2, 3] and still
		and ha.pulse_alpha() > 0.0 and ha._lbl.text.contains("%d%%" % int(round(HullAlert.ratio() * 100.0))))
	await shot("hull_warning_critical")
	Game.s.res.scrap = 0.0
	await wait(0.2)
	_check("hull warning: the repair button needs the scrap", ha._fix.disabled)
	Game.s.res.scrap = 9999.0
	await wait(0.2)
	ha._fix.pressed.emit()
	await wait(0.3)
	# damage can tick between the repair and this check (acid rain, a raid, one economy step), so "full" is 99 %
	_check("hull warning: repair from the strip fills the hull and clears the warning (hull %.1f/%.1f, scrap %.0f, stage %d, weather %s)" % [
		float(Game.s.hull), Game.hull_max(), float(Game.s.res.scrap), ha.stage, str(Game.s.weather)],
		float(Game.s.hull) >= Game.hull_max() * 0.99 and ha.stage == 0 and not ha._strip.visible and float(Game.s.res.scrap) < 9999.0)
	Features.set_override("features", "hull_warning", false)
	Dev.hull_warning_preview(3)
	await wait(0.3)
	_check("hull warning: switch off = no alert, strip or frame", ha.stage == 0 and got == [1, 2, 3] and not ha._strip.visible and ha.pulse_alpha() == 0.0)
	Features.set_override("features", "hull_warning", null)
	ha.alerted.disconnect(cb)
	Settings.set_value("shake", keep_shake)
	Game.s.hull = keep_hull
	Game.s.res.scrap = keep_scrap
	await wait(0.3)


## MV-127 morale v2: Depressed (slower work, hysteresis) → Broken (no work, quarters, refuses orders, squad freed) →
## leaves only at night without stealing; recovery sends them back to their room; talk (best INT talker, gain, talker
## off work, pair cooldown, frozen with the switch off); the dossier talk button; switch off = old rules; GOD
func _morale_test() -> void:
	_no_events()
	if Game.active_event != "":
		Game.cancel_event()
		main.hud.event_popup.close()
	var keep_dw: Array = Game.s.dwellers.duplicate(true)
	var keep_rooms: Array = Game.s.rooms.duplicate(true)
	var keep_res: Dictionary = Game.s.res.duplicate(true)
	var keep_squad: Array = (Game.s.get("squad", []) as Array).duplicate()
	var keep_tod = Game.s.get("tod", 0.5)
	Features.set_override("features", "morale_v2", true)
	# a room to work in and finished quarters
	var work := -1
	var quarters := -1
	for i in Game.s.rooms.size():
		var t := str(Game.s.rooms[i].type)
		if t == "quarters" and quarters < 0 and not Game.is_site(i):
			quarters = i
		elif work < 0 and Data.BUILDABLE.has(t) and t != "quarters" and t != "engine" and Game.room_cells(i).size() == 1 and not Game.is_site(i):
			work = i
	if quarters < 0:
		for i in Game.s.rooms.size():
			if i != work and Game.is_slot_unlocked(i) and str(Game.s.rooms[i].type) == "empty" and not Game.is_annex(i):
				Game.s.rooms[i] = {"type": "quarters", "level": 1, "job": {}, "build": {}}
				quarters = i
				break
	_check("morale: setup (work %d, quarters %d)" % [work, quarters], work >= 0 and quarters >= 0)
	while Game.s.dwellers.size() < 3:
		Game.recruit_random()
	var sad: Dictionary = Game.s.dwellers[0]
	var pal: Dictionary = Game.s.dwellers[1]
	var pal2: Dictionary = Game.s.dwellers[2]
	for d in [sad, pal, pal2]:
		d.away_until = 0.0
		d.erase("exp")
		for k in ["mood", "mood_room", "talk_t", "strike", "strike_t", "desert_t", "desert_warn"]:
			d.erase(k)
		d.happy = 70.0
		d.room = -1
	for i in (Game.s.get("squad", []) as Array).size():
		Game.s.squad[i] = -1
	Game.s.erase("morale")
	sad.room = work
	pal.int = 9
	pal2.int = 3
	Game.rooms_changed.emit()
	# --- Depressed: slower, with a gap before it clears
	var full := Crew.room_mult(work)
	sad.happy = 30.0
	Crew.morale_tick(sad, 1.0, false)
	_check("morale: below 35 = Depressed, works at 70%", Crew.is_depressed(sad) and is_equal_approx(Crew.work_mult(sad), 0.7)
		and Crew.room_mult(work) < full and Game.room_workers(work).has(sad))
	sad.happy = 38.0
	Crew.morale_tick(sad, 1.0, false)
	var held: bool = Crew.is_depressed(sad)
	sad.happy = 43.0
	Crew.morale_tick(sad, 1.0, false)
	_check("morale: stays Depressed until 42, then clears", held and Crew.mood(sad) == "")
	# --- Broken after 90 s under 20: no work, into the quarters, squad freed, refuses orders
	Game.set_squad(0, int(sad.id))
	sad.happy = 10.0
	for i in 8:
		Crew.morale_tick(sad, 10.0, false)
	var not_yet: bool = not Crew.is_broken(sad)
	Crew.morale_tick(sad, 15.0, false)
	_check("morale: Broken only after 90 s under 20", not_yet and Crew.is_broken(sad) and bool(sad.strike))
	_check("morale: Broken = in the quarters, out of the squad, not working", int(sad.room) == quarters and Game.squad_role(sad) < 0
		and not Game.room_workers(quarters).has(sad))
	_check("morale: Broken refuses room / squad / Saloon orders", not Game.assign(sad, work) and int(sad.room) == quarters
		and (func(): Game.set_squad(0, int(sad.id)); return Game.squad_role(sad) < 0).call() and Saloon.diner_block(sad) != "")
	# --- leaves only at night, after the wait, without stealing
	Game.s.tod = 0.5
	var food0 := float(Game.s.res.food)
	for i in 30:
		Crew.morale_tick(sad, 10.0, false)
	Crew.flush_deserters()
	var day_stays: bool = Game.s.dwellers.has(sad) and bool(sad.get("desert_warn", false))
	var sad_copy := sad.duplicate(true)
	Game.s.tod = 0.0
	Crew.morale_tick(sad, 1.0, false)
	Crew.flush_deserters()
	_check("morale: a Broken crew member warned in the day leaves at night with nothing stolen", day_stays and not Game.s.dwellers.has(sad)
		and is_equal_approx(float(Game.s.res.food), food0))
	# bring them back for the rest
	Game.s.dwellers.append(sad_copy)
	sad = sad_copy
	Game.s.tod = 0.5
	# --- talk: best INT talker, gain, talker off work, pair cooldown
	pal.room = work
	sad.desert_t = 0.0
	_check("morale: the best talker is the highest INT one", int(Crew.best_talker(sad).id) == int(pal.id) and Crew.talk_block(sad) == "")
	var h0 := float(sad.happy)
	var gain: float = Crew.talk(int(sad.id))
	_check("morale: talking gives %.1f happiness (more with INT 9)" % gain, gain > 10.0 and is_equal_approx(float(sad.happy), h0 + gain))
	_check("morale: the talker is off work for a minute", Crew.busy(pal) and not Game.room_workers(work).has(pal))
	_check("morale: the same pair waits; someone else talks next", Crew.talker_block(pal, sad) != "" and not Crew.best_talker(sad).is_empty()
		and int(Crew.best_talker(sad).id) != int(pal.id))
	Features.set_override("features", "morale_v2", false)
	var t0 := float(pal.talk_t)
	Crew.morale_v2_global_tick(30.0)
	_check("morale: talk timers freeze with the switch off", is_equal_approx(float(pal.talk_t), t0))
	Features.set_override("features", "morale_v2", true)
	Crew.morale_v2_global_tick(61.0)
	_check("morale: the talker goes back to work after the talk", not Crew.busy(pal) and Game.room_workers(work).has(pal))
	# --- recovery: back to the room they had when it has a seat, idle when it is full
	for o in Game.s.dwellers:
		if o != sad and int(o.room) == work:
			o.room = -1
	sad.mood_room = work
	sad.happy = 31.0
	Crew.morale_tick(sad, 1.0, false)
	_check("morale: from 30 Broken ends: back to their old room, still Depressed", not Crew.is_broken(sad) and not bool(sad.strike)
		and int(sad.room) == work and Crew.is_depressed(sad))
	Dev.mood_force(sad, "broken")
	sad.mood_room = work
	pal.room = work
	pal2.room = work
	sad.happy = 31.0
	Crew.morale_tick(sad, 1.0, false)
	_check("morale: a full old room = they recover idle, nobody is pushed out", not Crew.is_broken(sad) and int(sad.room) == -1
		and int(pal.room) == work and int(pal2.room) == work)
	pal.room = -1
	pal2.room = -1
	# --- the dossier talk button
	Dev.talk_reset()
	Dev.mood_force(sad, "depressed")
	main.hud.open_panel("dwellers")
	(main.hud.panels.dwellers as DwellersPanel).manage(int(sad.id))
	await wait(0.4)
	var tb: Button = main.hud.panels.dwellers.find_child("TalkButton", true, false)
	_check("morale: the dossier shows the talk button", tb != null and not tb.disabled)
	await shot("morale_dossier")
	var h1 := float(sad.happy)
	if tb:
		tb.pressed.emit()
		await wait(0.3)
	_check("morale: talking from the dossier lifts them", float(sad.happy) > h1)
	main.hud.panels.dwellers.close()
	await wait(0.3)
	# --- switch off: the old strike rules, no mood
	Features.set_override("features", "morale_v2", false)
	_check("morale: switch off = no stages, no refusals", Crew.mood(sad) == "" and not Crew.refuses(sad) and is_equal_approx(Crew.work_mult(sad), 1.0))
	Features.set_override("features", "morale_v2", true)
	# --- GOD
	Dev.mood_force(sad, "broken")
	var gb: bool = Crew.is_broken(sad)
	Dev.mood_force(sad, "")
	_check("morale: GOD sets Broken and back to fine", gb and Crew.mood(sad) == "" and not bool(sad.get("strike", false)))
	Features.set_override("features", "morale_v2", null)
	Game.s.dwellers = keep_dw
	Game.s.rooms = keep_rooms
	Game.s.res = keep_res
	if Game.s.has("squad"):
		Game.s.squad = keep_squad
	Game.s.tod = keep_tod
	Game.s.erase("morale")
	Game.rooms_changed.emit()
	Game.dwellers_changed.emit()
	Game.squad_changed.emit()
	await wait(0.3)


## MV-266: every screen class (phones portrait / landscape, tablets, laptops, large screens): a sane whole-number UI
## scale, the HUD inside the screen without its bars overlapping, every window / popup inside the screen (centred
## ones in the middle at their real size, the close-up docked beside the room), screenshots of each class
const RESPONSIVE_SIZES := [Vector2i(360, 640), Vector2i(390, 844), Vector2i(412, 915), Vector2i(844, 390), Vector2i(768, 1024),
	Vector2i(1024, 768), Vector2i(1024, 1366), Vector2i(1280, 800), Vector2i(1366, 768), Vector2i(2560, 1440)]


func _inside(r: Rect2, vp: Vector2) -> bool:
	return r.position.x >= -0.5 and r.position.y >= -0.5 and r.end.x <= vp.x + 0.5 and r.end.y <= vp.y + 0.5


func _grect(c: Control) -> Rect2:
	return Rect2(c.global_position, c.size)


func _responsive_test() -> void:
	_no_events()
	if Game.active_event != "":
		Game.cancel_event()
		main.hud.event_popup.close()
	var keep := DisplayServer.window_get_size()
	var keep_tips = Settings.get_value("tips")
	Settings.set_value("tips", false)
	_check("responsive: scale rule (768x1024 -> 2, 1024x768 -> 2, 390x844 -> 1, 1170x2532 -> 3, 1920x1080 -> 3, 2560x1440 -> 4)",
		main.ui_scale_for(Vector2(768, 1024), Vector2(main.PORTRAIT_BASE)) == 2.0 and main.ui_scale_for(Vector2(1024, 768), Vector2(main.LANDSCAPE_BASE)) == 2.0
		and main.ui_scale_for(Vector2(390, 844), Vector2(main.PORTRAIT_BASE)) == 1.0 and main.ui_scale_for(Vector2(1170, 2532), Vector2(main.PORTRAIT_BASE)) == 3.0
		and main.ui_scale_for(Vector2(1920, 1080), Vector2(main.LANDSCAPE_BASE)) == 3.0 and main.ui_scale_for(Vector2(2560, 1440), Vector2(main.LANDSCAPE_BASE)) == 4.0)
	Features.set_override("features", "responsive_scale", false)
	_check("responsive: switch off = the old round-down (768x1024 -> 1)", main.ui_scale_for(Vector2(768, 1024), Vector2(main.PORTRAIT_BASE)) == 1.0)
	Features.set_override("features", "responsive_scale", null)
	var hud: HUD = main.hud
	var tested := 0
	# the window's own size first (always real), then every size class. Under xvfb without a window manager (CI) the
	# OS reports the new size but the viewport never follows: such a size is skipped (logged), not tested at a stale size
	for sz in [Vector2i.ZERO] + RESPONSIVE_SIZES:
		if sz != Vector2i.ZERO:
			DisplayServer.window_set_size(sz)
		await wait(0.8)
		var real: Vector2i = DisplayServer.window_get_size()
		var vp: Vector2 = hud.get_viewport_rect().size
		var tag := "%dx%d" % [real.x, real.y]
		if sz != Vector2i.ZERO and (absf(vp.x * main.pixel_scale - real.x) > main.pixel_scale or absf(vp.y * main.pixel_scale - real.y) > main.pixel_scale):
			print("[autotest] SKIP responsive %s: the window didn't really resize (design %s at %dx), no window manager?" % [tag, vp, int(main.pixel_scale)])
			continue
		tested += 1
		var base := Vector2(main.PORTRAIT_BASE if main.is_portrait() else main.LANDSCAPE_BASE)
		_check("responsive %s: whole scale %d, design %s at least %d%% of the base" % [tag, int(main.pixel_scale), vp, int(main.SCALE_MIN * 100)],
			main.pixel_scale == floorf(main.pixel_scale) and vp.x >= base.x * main.SCALE_MIN - 1.0 and vp.y >= base.y * main.SCALE_MIN - 1.0)
		var bars := [hud._top, hud._bottom, hud._tools, hud._combat_box, hud._view_box]
		var out := bars.filter(func(c): return c.visible and not _inside(_grect(c), vp))
		_check("responsive %s: HUD bars inside the screen" % tag, out.is_empty())
		var clash: bool = _grect(hud._bottom).intersects(_grect(hud._tools)) or (not main.is_portrait() and _grect(hud._top).intersects(_grect(hud._tools)))
		_check("responsive %s: the tool bar doesn't cover the top / route bars" % tag, not clash)
		await shot("responsive_%s_hud" % tag)
		var bad := []
		var off_mid := []
		for key in ["build", "map", "dwellers", "squad", "solar", "inventory", "log", "garage", "skills", "engine", "god", "settings"]:
			_no_events()
			if key == "settings":
				hud.open_settings("game")
			else:
				hud.open_panel(key)
			await wait(0.35)
			var p: ModalPanel = hud.panels[key]
			var r := _grect(p.box)
			if not _inside(r, vp):
				bad.append("%s %s" % [key, r])
			elif p.centered and absf(r.position.x - (vp.x - r.end.x)) > 1.5 and r.size.x < vp.x - 1.0:
				off_mid.append("%s %s" % [key, r])
			if key == "build":
				await shot("responsive_%s_build" % tag)
			p.close()
			await wait(0.2)
		# a loot grid built while the window was wide must not keep its columns on a narrower screen
		var loot: LootPanel = hud.panels.inventory
		if Game.s.get("stash", []).is_empty():
			Dev.forge_kit()          # a gear grid needs gear in the stash
		loot.tab = "gear"
		loot.filter = "all"
		loot.pick_slot = ""
		hud.open_panel("inventory")
		await wait(0.2)
		loot.box.custom_minimum_size.x = 900.0      # as if the grid was last built on a wide screen
		loot.box.size.x = 900.0
		loot.refresh()
		await wait(0.1)
		loot.close()
		await wait(0.2)
		hud.open_panel("inventory")
		await wait(0.3)
		if not _inside(_grect(loot.box), vp):
			bad.append("inventory after a wide grid %s" % _grect(loot.box))
		loot.close()
		await wait(0.2)
		_check("responsive %s: every window inside the screen %s" % [tag, bad], bad.is_empty())
		_check("responsive %s: centred windows sit in the middle at their real size %s" % [tag, off_mid], off_mid.is_empty())
		# a confirm on top, a road event, the room close-up docked beside the room
		ConfirmPanel.ask(hud, "ทดสอบ", "ทดสอบขนาดจอ", "ตกลง", func(): pass)
		await wait(0.35)
		var cp := get_tree().get_first_node_in_group("confirm_dialog") as ConfirmPanel
		var conf_ok: bool = cp != null and cp.is_open and _inside(_grect(cp.box), vp)
		if cp:
			cp.close()
		Game.trigger_event("stray_dog")
		await wait(0.5)
		var ev_ok: bool = _inside(_grect(hud.event_popup.box), vp)
		await shot("responsive_%s_event" % tag)
		Game.cancel_event()
		hud.event_popup.close()
		await wait(0.3)
		_check("responsive %s: confirm and event windows inside the screen" % tag, conf_ok and ev_ok)
		main.open_closeup(1)
		await wait(0.8)
		var cu: RoomCloseup = hud.room_closeup
		var cr := _grect(cu.box)
		var f := cu.focus_rect()
		var room := f       # landscape: the room fills the left focus area; portrait: a 80x52 room at zoom 2-3 in its middle
		if cu._portrait():
			var z := clampi(int(minf(f.size.x / 80.0, f.size.y / 52.0)), 2, 3)
			room = Rect2(f.get_center() - Vector2(40, 26) * z, Vector2(80, 52) * z)
		_check("responsive %s: the close-up is docked beside the room and inside the screen %s" % [tag, cr], _inside(cr, vp)
			and not cr.intersects(room.grow(-2.0)))
		await shot("responsive_%s_closeup" % tag)
		cu.close()
		await wait(0.5)
	_check("responsive: at least the window's own size was checked (%d sizes)" % tested, tested >= 1)
	Settings.set_value("tips", keep_tips)
	DisplayServer.window_set_size(keep)
	await wait(0.6)


## MV-113: frame-rate setting 30 / 60 / 120, the fixed-rate economy (alternating halves, no time lost, switch off =
## every frame), the Features fast path and the synergy cache give exactly the old answers, and a loose time budget
## for the economy in a heavy scene (CI renders in software, so only a big regression fails it)
func _perf_test() -> void:
	_no_events()
	if Game.active_event != "":
		Game.cancel_event()
		main.hud.event_popup.close()
	# --- frame-rate setting
	var fps0 = Settings.get_value("fps")
	Settings.set_value("fps", 120)
	var at120 := Engine.max_fps
	Settings.set_value("fps", 30)
	var at30 := Engine.max_fps
	Settings.apply_remote({"fps": 90})
	_check("perf: frame cap 120 / 30 apply, an unknown 90 falls back to 60", at120 == 120 and at30 == 30 and int(Settings.get_value("fps")) == 60
		and Engine.max_fps == 60)
	Settings.set_value("fps", fps0)
	# --- Features fast path == the old merged lookup (dev + session overrides included)
	Features.set_override("features", "barks", false)
	Features.set_override("tune", "fx.shake", 1.5)
	Features._session_dev = {"features": {"raids": false}, "tune": {"barks.cooldown": 30.0}}
	var mism := []
	for blk in ["features", "tune"]:
		var keys: Array = Features.FEATURES.keys() if blk == "features" else Features.TUNE.keys()
		for k in keys:
			var slow = null
			for l in Features.LAYERS:
				var b = Features._layer(l).get(blk, {})
				if b is Dictionary and b.has(k):
					slow = b[k]
			if Features._value(blk, k, null) != slow:
				mism.append("%s/%s" % [blk, k])
	_check("perf: feature switches and tunables read the same as before %s" % [mism], mism.is_empty() and not Features.on("raids")
		and is_equal_approx(Features.num("barks.cooldown", 12.0), 30.0) and not Features.on("barks"))
	Features._session_dev = {}
	Features.set_override("features", "barks", null)
	Features.set_override("tune", "fx.shake", null)
	# --- synergy cache == a fresh calculation, also right after a layout change without any signal
	var keep_rooms: Array = Game.s.rooms.duplicate(true)
	var stale := []
	for round in 2:
		for i in Game.s.rooms.size():
			if JSON.stringify(Synergy.effects(i)) != JSON.stringify(Synergy._effects(i)):
				stale.append("%d:%d" % [round, i])
		Game.s.rooms[Data.ENGINE_SLOT].type = "quarters" if str(Game.s.rooms[Data.ENGINE_SLOT].type) != "quarters" else "workshop"
	_check("perf: cached room synergies match a fresh calculation %s" % [stale], stale.is_empty())
	Game.s.rooms = keep_rooms
	Game.rooms_changed.emit()
	# --- fixed-rate economy: alternating halves, fewer steps than frames, no game time lost
	# A step resets the collected time, so slow frames may run one step every other frame.
	# Keep MV-719's observed-frame lower bound (with one step of slack), capped at 20 on faster runners.
	Features.set_override("features", "fixed_sim", true)
	Game._flush_sim()
	var w0: int = Game.sim_steps.world
	var c0: int = Game.sim_steps.crew
	var tod0 := float(Game.s.tod)
	var frames := 0
	var elapsed := 0.0
	var t0 := Time.get_ticks_usec()
	while Time.get_ticks_usec() - t0 < 1500000:
		await get_tree().process_frame
		frames += 1
		elapsed += get_process_delta_time() * Engine.time_scale
	var wn: int = Game.sim_steps.world - w0
	var cn: int = Game.sim_steps.crew - c0
	Game._flush_sim()
	var sim_sec := fposmod(float(Game.s.tod) - tod0, 1.0) * Data.DAY_LENGTH_SEC
	_check("perf: %d frames ran %d world + %d crew steps, alternating" % [frames, wn, cn], absi(wn - cn) <= 1 and wn + cn <= frames
		and wn + cn >= mini(frames / 2 - 1, 20))   # a step resets the timer: frames of 25-50 ms run one every other frame
	_check("perf: no game time lost (%.2f s simulated for %.2f s of frames)" % [sim_sec, elapsed], absf(sim_sec - elapsed) < 0.2)
	Features.set_override("features", "fixed_sim", false)
	w0 = Game.sim_steps.world
	frames = 0
	for i in 20:
		await get_tree().process_frame
		frames += 1
	_check("perf: switch off = the economy every frame (%d steps in %d frames)" % [Game.sim_steps.world - w0, frames],
		Game.sim_steps.world - w0 >= frames - 1)
	Features.set_override("features", "fixed_sim", null)
	# --- loose budget in a heavy scene (prints the numbers for the PR)
	var keep_dw: Array = Game.s.dwellers.duplicate(true)
	var keep_tier = Game.s.get("tier", "van")
	Dev.set_tier("rig")
	Dev.set_trailers(2)
	Dev.rooms_fill()
	Dev.spawn_roster_all()
	await wait(0.5)
	var t1 := Time.get_ticks_usec()
	for i in 60:
		Game._simulate(1.0 / 60.0, false)
	var per := float(Time.get_ticks_usec() - t1) / 60.0 / 1000.0
	print("[perf] heavy scene (%d crew, %d rooms): economy %.2f ms per full step, last halves %.2f + %.2f ms" % [Game.s.dwellers.size(),
		Game.s.rooms.size(), per, float(Game.sim_ms.world), float(Game.sim_ms.crew)])
	_check("perf: the economy in a heavy scene stays under the budget (%.2f ms per full step)" % per, per < 25.0)
	Dev.set_trailers(0)
	Dev.set_tier(str(keep_tier))
	Game.s.dwellers = keep_dw
	Game.s.rooms = keep_rooms
	Game.rooms_changed.emit()
	Game.dwellers_changed.emit()
	await wait(0.5)


## MV-562: smoother web build. Room production reads the crew-wide factors once per economy step and gives exactly
## the old numbers; the hull warning frame / HUD repair rate / background speed skip repeated per-frame work; the
## web canvas draws at most perf.dpr_cap screen pixels per CSS pixel (setting "render_res", switch dpr_cap)
func _web_perf_test() -> void:
	_no_events()
	if Game.active_event != "":
		Game.cancel_event()
		main.hud.event_popup.close()
	var keep_s: Dictionary = Game.s.duplicate(true)
	Dev.set_tier("rig")
	Dev.set_trailers(2)
	Dev.rooms_fill()
	Dev.spawn_roster_all()
	Dev.recruit(10)
	await wait(0.5)
	var slots := []
	for i in Game.s.rooms.size():
		if Game.s.rooms[i].type != "empty" and Game.is_slot_unlocked(i):
			slots.append(i)
	# --- the same production / craft numbers outside a step (fresh) and inside one (cached)
	var fresh := []
	for i in slots:
		fresh.append([Game.room_rate_pm(i), Game.craft_speed(i)])
	Game._prod_begin()
	var cached := []
	for i in slots:
		cached.append([Game.room_rate_pm(i), Game.craft_speed(i)])
	var filled: bool = not Game._prod_g.is_empty()
	Game._prod_end()
	var diff := []
	for n in slots.size():
		if JSON.stringify(fresh[n]) != JSON.stringify(cached[n]):
			diff.append(slots[n])
	_check("web perf: cached room production / craft speed match a fresh calculation (%d rooms, %d crew) %s" % [slots.size(),
		Game.s.dwellers.size(), diff], diff.is_empty() and filled and Game._prod_g.is_empty())
	Features.set_override("features", "perf_cache", false)
	Game._prod_begin()
	Game.room_rate_pm(int(slots[0]))
	_check("web perf: switch off = nothing kept between rooms", Game._prod_g.is_empty())
	Game._prod_end()
	# --- a whole world step on vs off from the same state and dice: the same resources
	var base: Dictionary = Game.s.duplicate(true)
	var out := {}
	var ms := {}
	for on in [true, false]:
		Features.set_override("features", "perf_cache", on)
		Game.s = base.duplicate(true)
		seed(562)
		var t0 := Time.get_ticks_usec()
		for k in 10:
			Game._sim_world(0.1, true)
		ms[on] = float(Time.get_ticks_usec() - t0) / 10000.0
		out[on] = JSON.stringify(Game.s.res)
	Features.set_override("features", "perf_cache", null)
	print("[perf] world step %d rooms %d crew: cache on %.2f ms, off %.2f ms" % [slots.size(), Game.s.dwellers.size(), ms[true], ms[false]])
	_check("web perf: a world step gives the same resources with the cache on and off", out[true] == out[false])
	# (timings are printed, not checked: CI machines are too noisy for a speed test)
	Game._prod_begin()
	var busy := -1
	for i in slots:
		if not Game.room_workers(i).is_empty():
			busy = i
			break
	var same_list := busy >= 0 and is_same(Game.room_workers(busy), Game.room_workers(busy))
	var same_span: bool = busy >= 0 and Game.room_span(busy) == Game.room_cells(busy).size() and Game._span_ix.has(busy)
	Game._prod_end()
	_check("web perf: inside a step who works where is sorted once and spans are kept (room %d)" % busy,
		same_list and same_span and Game._workers_ix.is_empty() and Game._span_ix.is_empty())
	Game.s = keep_s
	Game.rooms_changed.emit()
	Game.dwellers_changed.emit()
	await wait(0.5)
	# --- hull warning: the red frame redraws only while it pulses
	var ha: HullAlert = main.hud.hull_alert
	var hull0 := float(Game.s.hull)
	Game.s.hull = Game.hull_max()
	await wait(0.2)
	_check("web perf: no red frame redraw at full hull", not ha._edge_on and ha.pulse_alpha() == 0.0)
	Game.s.hull = Game.hull_max() * 0.08
	await wait(0.2)
	_check("web perf: the red frame pulses at a critical hull", ha._edge_on and ha.pulse_alpha() > 0.0)
	Game.s.hull = hull0
	await wait(0.2)
	# --- background speed follows the vehicle within a tenth of a second
	var bg = main.background
	_check("web perf: background reads the vehicle speed 10x a second", bg != null and bg.TARGET_SEC <= 0.1 and bg._target_t <= bg.TARGET_SEC)
	# --- web screen-pixel cap
	var rr0 = Settings.get_value("render_res")
	_check("web perf: screen cap 2 by default", rr0 == "saver" and is_equal_approx(Settings.dpr_cap(), 2.0))
	Settings.set_value("render_res", "full")
	var full_cap := Settings.dpr_cap()
	Settings.set_value("render_res", "saver")
	Dev.dpr_cap_set(1.5)
	var tuned := Settings.dpr_cap()
	Dev.dpr_cap_set(0.0)
	var off := Settings.dpr_cap()
	Dev.dpr_cap_set(-1.0)
	_check("web perf: setting full / tune 1.5 / switch off -> cap 0 / 1.5 / 0 (%s %s %s)" % [full_cap, tuned, off],
		full_cap == 0.0 and is_equal_approx(tuned, 1.5) and off == 0.0 and is_equal_approx(Settings.dpr_cap(), 2.0))
	Settings._merge({"render_res": "huge"})
	_check("web perf: an unknown render_res falls back to saver", Settings.get_value("render_res") == "saver")
	var shell := FileAccess.get_file_as_string("res://tools/web_shell.html")
	_check("web perf: the shell caps devicePixelRatio before the engine loads and reads the saved setting",
		shell.contains("window.mvSetDprCap = function") and shell.contains("saved.render_res === \"full\"")
		and shell.find("window.mvSetDprCap") < shell.find("<!--BOOT_SHIM-->"))
	Settings.set_value("render_res", rr0)



## MV-604 battery saver: the idle frame cap (only while nothing fast moves, never above the player's setting) and the
## close-up blur from a cached frame (live again whenever the camera moves)
func _battery_test() -> void:
	_no_events()
	var fps0 = Settings.get_value("fps")
	var keep_travel: bool = Game.s.traveling
	Settings.set_value("fps", 60)
	main.idle_cap_allowed = true
	Features.set_override("features", "idle_fps", true)
	Game.s.traveling = false
	Threat.reset()
	Combat._clear_enemies()  # MV-727: also empties spawn_queue, or a queued mob walks in during the wait
	await wait(1.6)          # the road brakes to a stop
	Combat._clear_enemies()
	main._last_input_t = 10.0
	await get_tree().process_frame
	await get_tree().process_frame
	_check("battery: parked, quiet, untouched = %d fps (road %.2f px/s, enemies %d, shake %.2f)" % [Engine.max_fps,
		main.background.current_speed_px(), Combat.enemies.size(), main._shake],
		main.is_calm() and Engine.max_fps == 30)
	main._last_input_t = 0.0
	await get_tree().process_frame
	_check("battery: a touch brings the player's 60 fps back at once", Engine.max_fps == 60)
	main._last_input_t = 10.0
	Game.s.traveling = true
	await wait(0.5)
	_check("battery: driving keeps the full frame rate", Game.is_moving() and not main.is_calm() and Engine.max_fps == 60)
	Game.s.traveling = false
	await wait(1.6)
	Dev.spawn_mob("rad_rat", 1)
	var t1 := Time.get_ticks_msec()
	while Combat.enemies.is_empty() and Time.get_ticks_msec() - t1 < 3000:
		await get_tree().process_frame
	main._last_input_t = 10.0
	await get_tree().process_frame
	_check("battery: enemies on screen keep the full frame rate (%d)" % Combat.enemies.size(), not Combat.enemies.is_empty()
		and not main.is_calm() and Engine.max_fps == 60)
	Threat.reset()
	Combat.enemies = []
	Settings.set_value("fps", 30)
	Features.set_override("tune", "perf.idle_fps", 45)
	await get_tree().process_frame
	_check("battery: the idle cap never raises a lower setting (30 stays 30)", Engine.max_fps == 30)
	Features.set_override("tune", "perf.idle_fps", null)
	Settings.set_value("fps", 60)
	Features.set_override("features", "idle_fps", false)
	await get_tree().process_frame
	_check("battery: switch off = the setting's 60 fps even when quiet", main.is_calm() and Engine.max_fps == 60)
	Features.set_override("features", "idle_fps", true)
	# --- close-up blur from a cached frame
	main.open_closeup(1)
	await wait(0.2)
	_check("battery: the blur is live while the camera zooms in", not main.blur_still and main.blur_rect.material == main.blur_mat)
	main.chatter.focus_slot = 9999            # nobody talks (a bubble on screen keeps the blur live); old ones fade
	var t0 := Time.get_ticks_msec()
	while not main.blur_still and Time.get_ticks_msec() - t0 < 6000:
		await get_tree().process_frame
	main.chatter.focus_slot = 1
	_check("battery: once still the close-up shows the cached blur", main.blur_still and main.blur_rect.material == main.blur_still_mat)
	await RenderingServer.frame_post_draw
	var frame: Image = main.world_vp.get_texture().get_image()
	var cache: Image = main._blur_tex.get_image()
	var sz: Vector2i = frame.get_size()
	var same := true
	for p in [Vector2i(1, 1), Vector2i(sz.x - 2, 1), Vector2i(1, sz.y - 2), Vector2i(sz.x - 2, sz.y - 2)]:
		if not frame.get_pixelv(p).is_equal_approx(cache.get_pixelv(p)):
			same = false
	_check("battery: the cached blur draws 1:1, not flipped (%s vs %s)" % [frame.get_size(), cache.get_size()], same and frame.get_size() == cache.get_size())
	await shot("closeup_blur_still")
	var cam0: Vector2 = main.camera.position
	main.camera.position += Vector2(1, 0)
	await get_tree().process_frame           # resumes before Main._process: give it one whole frame
	await get_tree().process_frame
	_check("battery: a camera move goes back to the live blur", not main.blur_still and main.blur_rect.material == main.blur_mat)
	main.camera.position = cam0
	Features.set_override("features", "blur_still", false)
	await wait(1.0)
	_check("battery: switch off = the live blur all the time", not main.blur_still)
	Features.set_override("features", "blur_still", null)
	main.hud.room_closeup.close()
	await wait(0.6)
	_check("battery: closing the close-up leaves the live material", not main.blur_still and main.blur_rect.material == main.blur_mat
		and not main.blur_rect.visible)
	Features.set_override("features", "idle_fps", null)
	main.idle_cap_allowed = false
	Settings.set_value("fps", fps0)
	Game.s.traveling = keep_travel

## MV-482: windows are as tall as their content (no empty space, up to the screen), a later change of content height
## slides there, and the room close-up shows the whole room with nothing over it, centred on portrait screens
func _window_fit_test() -> void:
	_no_events()
	if Game.active_event != "":
		Game.cancel_event()
		main.hud.event_popup.close()
	var hud: HUD = main.hud
	var vp: Vector2 = hud.get_viewport_rect().size
	var keep_tips = Settings.get_value("tips")
	Settings.set_value("tips", false)
	# --- every window: content height, clamped to the screen
	var off := []
	for key in ["build", "map", "dwellers", "squad", "solar", "inventory", "log", "garage", "skills", "engine", "settings"]:
		_no_events()
		if key == "settings":
			hud.open_settings("game")
		elif key == "skills":
			hud.open_skills(int(Game.s.dwellers[0].id))
		else:
			hud.open_panel(key)
		await wait(0.5)
		var p: ModalPanel = hud.panels[key]
		var want := clampf(p.natural_height(), minf(ModalPanel.MIN_H, p.max_height()), p.max_height())
		if p.fit_height and absf(p.box.size.y - floorf(want)) > 2.0:
			off.append("%s %.0f (content %.0f, max %.0f)" % [key, p.box.size.y, p.natural_height(), p.max_height()])
		if p.box.position.y < -0.5 or p.box.position.y + p.box.size.y > vp.y + 0.5:
			off.append("%s off screen" % key)
		p.close()
		await wait(0.25)
	_check("window fit: every window is as tall as its content, up to the screen %s" % [off], off.is_empty())
	Features.set_override("features", "window_fit", false)
	hud.open_panel("dwellers")
	await wait(0.5)
	var full_h: float = hud.panels.dwellers.box.size.y
	var full_max: float = hud.panels.dwellers.max_height()
	hud.panels.dwellers.close()
	await wait(0.25)
	Features.set_override("features", "window_fit", null)
	_check("window fit: switch off = the full height as before (%.0f of %.0f)" % [full_h, full_max], absf(full_h - full_max) <= 1.0)
	# --- the crew list grows: with window_still off (the MV-482 look) the window slides taller, then back
	Features.set_override("features", "window_still", false)
	var keep_dw: Array = Game.s.dwellers.duplicate(true)
	while Game.s.dwellers.size() > 2:
		Game.s.dwellers.pop_back()
	Game.dwellers_changed.emit()
	hud.open_panel("dwellers")
	await wait(0.6)
	var dp: ModalPanel = hud.panels.dwellers
	var h0 := dp.box.size.y
	for i in 3:
		Game.recruit_random()
	Game.dwellers_changed.emit()
	var seen_between := false
	for i in 12:
		await get_tree().process_frame
		if dp.box.size.y > h0 + 1.0 and dp.box.size.y < dp.fit_target() - 1.0:
			seen_between = true
	await wait(0.4)
	_check("window fit: more crew = the window slides taller (%.0f -> %.0f, in between seen %s)" % [h0, dp.box.size.y, seen_between],
		dp.box.size.y > h0 + 20.0 and absf(dp.box.size.y - dp.fit_target()) <= 2.0 and seen_between)
	Game.s.dwellers = keep_dw.duplicate(true)
	while Game.s.dwellers.size() > 2:
		Game.s.dwellers.pop_back()
	Game.dwellers_changed.emit()
	await wait(0.6)
	_check("window fit: fewer crew = it shrinks back (%.0f)" % dp.box.size.y, absf(dp.box.size.y - h0) <= 2.0)
	dp.close()
	await wait(0.3)
	# --- MV-537 window_still on (the default): the same change snaps, and the window's top edge stays put
	Features.set_override("features", "window_still", null)
	hud.open_panel("dwellers")
	await wait(0.6)
	var top0 := dp.box.position.y
	var h1 := dp.box.size.y
	for i in 3:
		Game.recruit_random()
	Game.dwellers_changed.emit()
	var slid := false
	var top_moved := 0.0
	for i in 12:
		await get_tree().process_frame
		if dp.box.size.y > h1 + 1.0 and dp.box.size.y < dp.fit_target() - 1.0:
			slid = true
		if dp.box.position.y + dp.box.size.y <= vp.y - 0.5:
			top_moved = maxf(top_moved, absf(dp.box.position.y - top0))
	await wait(0.3)
	_check("window still: more crew = taller at once, no slide, top edge stays (%.0f -> %.0f, top moved %.0f, slid %s)" % [h1, dp.box.size.y, top_moved, slid],
		dp.box.size.y > h1 + 20.0 and absf(dp.box.size.y - dp.fit_target()) <= 2.0 and not slid and top_moved <= 0.5
		and dp.box.position.y >= -0.5 and dp.box.position.y + dp.box.size.y <= vp.y + 0.5)
	dp.close()
	Game.s.dwellers = keep_dw
	Game.dwellers_changed.emit()
	await wait(0.3)
	# MV-537: a panel that rebuilds itself on a tab switch (the Loot panel calls _layout) keeps its tabs under the finger
	hud.open_panel("inventory")
	await wait(0.6)
	var lp: LootPanel = hud.panels.inventory
	var tab_y := []
	var moved_ok := true
	for t in ["gear", "items", "forge", "gear"]:
		lp.tab = t
		lp.refresh()
		await wait(0.4)
		var y := lp._tabs.get_global_rect().position.y
		# it may only move up when the taller tab would otherwise run off the bottom (then it sits on the edge)
		if not tab_y.is_empty() and absf(y - float(tab_y[-1])) > 0.5 and lp.box.position.y + lp.box.size.y < vp.y - 0.5:
			moved_ok = false
		tab_y.append(y)
	_check("window still: switching Loot tabs leaves the tab row where it was, unless it must stay on screen %s" % [tab_y],
		moved_ok and absf(float(tab_y[-1]) - float(tab_y[0])) <= 2.0)
	lp.close()
	await wait(0.3)
	# --- the room close-up: the whole room, nothing over it, centred on portrait
	var slot := -1
	for i in Game.s.rooms.size():
		if Game.is_slot_unlocked(i) and str(Game.s.rooms[i].type) != "empty" and Game.room_cells(i).size() == 1 and i != Data.CAB_SLOT:
			slot = i
			break
	main.open_closeup(slot)
	await wait(0.9)
	var cu: RoomCloseup = hud.room_closeup
	var r: Rect2 = main.vehicle.slot_global_rect(slot)
	var a: Vector2 = main.world_to_screen(r.position)
	var b: Vector2 = main.world_to_screen(r.end)
	var room := Rect2(a, b - a)
	var panel := Rect2(cu.box.position, cu.box.size)
	var top_bar: float = hud._top.position.y + hud._top.size.y
	_check("window fit: close-up hides the view buttons and the hull strip", not hud._view_box.visible and not hud.hull_alert._strip.visible)
	_check("window fit: the whole room is on screen, under the top bar, not under the panel (room %s, panel %s)" % [room, panel],
		room.position.y >= top_bar - 1.0 and room.position.x >= -1.0 and room.end.x <= vp.x + 1.0 and not room.grow(-1.0).intersects(panel))
	if cu._portrait():
		var f := cu.focus_rect()
		_check("window fit: portrait = the room centred above the panel (room %s, area %s)" % [room, f],
			absf(room.get_center().x - vp.x * 0.5) <= 2.0 and absf(room.get_center().y - f.get_center().y) <= 4.0)   # the vehicle bobs up to 3 px
	await shot("window_fit_closeup")
	# MV-537 (window_still on): switching to the shorter tab keeps the panel's height and the room where it was
	var cam0: Vector2 = main.camera.position
	var ph0 := cu.box.size.y
	cu.mode = "assign"
	cu.refresh()
	await wait(0.8)
	a = main.world_to_screen(r.position)
	b = main.world_to_screen(r.end)
	room = Rect2(a, b - a)
	panel = Rect2(cu.box.position, cu.box.size)
	_check("window still: a shorter close-up tab keeps the panel height and the room doesn't move (panel %.0f -> %.0f, camera moved %.1f)" % [ph0, cu.box.size.y, main.camera.position.distance_to(cam0)],
		absf(cu.box.size.y - ph0) <= 1.0 and main.camera.position.distance_to(cam0) <= 0.5 and not room.grow(-1.0).intersects(panel))
	await shot("window_fit_closeup_assign")
	# window_still off: the MV-482 look, the panel shrinks and the room glides to the middle of the new space
	cu.mode = "main"
	cu.refresh()
	await wait(0.5)
	Features.set_override("features", "window_still", false)
	cu.mode = "assign"
	cu.refresh()
	await wait(0.8)
	a = main.world_to_screen(r.position)
	b = main.world_to_screen(r.end)
	room = Rect2(a, b - a)
	panel = Rect2(cu.box.position, cu.box.size)
	_check("window fit: still off = a shorter panel and the room follows to the middle of the new space (room %s, panel %s)" % [room, panel],
		not room.grow(-1.0).intersects(panel) and (not cu._portrait() or absf(room.get_center().y - cu.focus_rect().get_center().y) <= 4.0))
	Features.set_override("features", "window_still", null)
	cu.close()
	await wait(0.6)
	# MV-571: portrait screens where the world fills with the main body (world scale above the UI scale, view_k < 1:
	# iPads, iPhone 12-15) drew the zoomed room too big, under the panel and off-centre
	var keep_win := get_window().size
	var filled := []           # whether the fill zoom is on depends on the truck's height, so at least one size must have it
	for win in [Vector2i(1536, 2048), Vector2i(1640, 2360)]:
		get_window().size = win
		await wait(0.6)
		main.open_closeup(slot)
		await wait(1.0)
		a = main.world_to_screen(r.position)
		b = main.world_to_screen(r.end)
		room = Rect2(a, b - a)
		panel = Rect2(cu.box.position, cu.box.size)
		var fr := cu.focus_rect()
		var tb: float = hud._top.position.y + hud._top.size.y
		_check("window fit: %s (view_k %.2f) the room fits its area above the panel, centred (room %s, area %s, panel %s)" % [win, main.view_k, room, fr, panel],
			room.position.y >= tb - 1.0 and not room.grow(-1.0).intersects(panel)
			and absf(room.get_center().x - fr.get_center().x) <= 2.0 and absf(room.get_center().y - fr.get_center().y) <= 4.0)
		if main.view_k < 1.0:
			filled.append(win)
		await shot("window_fit_closeup_%dx%d" % [win.x, win.y])
		cu.close()
		await wait(0.6)
	_check("window fit: those sizes covered a screen that fills with the main body %s" % [filled], not filled.is_empty())
	# MV-571: rotating with a finger still down: the old touch would turn the next one-finger swipe into a pinch
	get_window().size = Vector2i(720, 1280)
	await wait(0.4)
	main._touches[77] = Vector2(100, 300)
	main._pressing = true
	get_window().size = Vector2i(1280, 720)
	await wait(0.4)
	_check("window fit: rotating drops a gesture in flight (touches %s, pressing %s)" % [main._touches, main._pressing],
		main._touches.is_empty() and not main._pressing)
	var deferred := false
	for c in get_viewport().size_changed.get_connections():
		if c.callable == Callable(main, "_on_resize"):
			deferred = (int(c.flags) & CONNECT_DEFERRED) != 0
	_check("window fit: the UI scale follows a resize deferred (not inside the window's own resize update)", deferred)
	var full := Rect2(Vector2.ZERO, Vector2(get_window().size))
	var drawn := Rect2(get_window().get_final_transform().origin, Vector2(get_window().content_scale_size) * get_window().get_final_transform().get_scale())
	_check("window fit: after rotating, the game fills the window (drawn %s, window %s)" % [drawn, full],
		drawn.size.x >= full.size.x - main.pixel_scale and drawn.size.y >= full.size.y - main.pixel_scale)
	get_window().size = keep_win
	await wait(0.6)
	Settings.set_value("tips", keep_tips)


## MV-473 (MV-474..481): steel equipment slots and the six rarity light loops: atlas sprites (sizes, mask codes,
## empty item centre, bounded overscan, motion), the tile (frame per width, light only on filled items, old renderer
## with the switch off), presentations (aura moves, neon / still clip, still / paused / hidden hold), one shared
## phase, aura clearance in the stash and crew layouts, taps still work, GOD preview
func _gear_slots_test() -> void:
	_no_events()
	if Game.active_event != "":
		Game.cancel_event()
		main.hud.event_popup.close()
	var keep_tips = Settings.get_value("tips")
	Settings.set_value("tips", false)
	var sheet: Image = Atlas.sheet.get_image()
	if sheet.is_compressed():
		sheet.decompress()
	# --- atlas: frames per width, 16 masks per rarity per width
	var frames_ok := true
	for w in GearFx.WIDTHS:
		var r: Array = Atlas.regions.get("ui_gear_slot_frame" + ("" if w == 32 else "_%d" % w), [])
		frames_ok = frames_ok and r.size() == 4 and int(r[2]) == w and int(r[3]) == w
	_check("gear slots: a steel frame drawn for each width 28/30/32/36/40", frames_ok)
	var codes := [Color("26262a"), Color("54544e"), Color("9a9684")]
	var bad := []
	var moving := 0
	for rank in 6:
		for w in GearFx.WIDTHS:
			var cell: int = w + 24
			var first := PackedByteArray()
			var differs := false
			for p in 16:
				var key := GearFx.mask_key(rank, w, p)
				var r: Array = Atlas.regions.get(key, [])
				if r.size() != 4 or int(r[2]) != cell or int(r[3]) != cell:
					bad.append("%s size" % key)
					continue
				var img := sheet.get_region(Rect2i(int(r[0]), int(r[1]), cell, cell))
				var ic: int = 12 + (int(w) - 16) / 2
				for y in cell:
					for x in cell:
						var c := img.get_pixel(x, y)
						if c.a == 0.0:
							continue
						if c.a < 1.0 or not codes.any(func(k): return k.is_equal_approx(Color(c.r, c.g, c.b))):
							bad.append("%s colour" % key)
						elif x >= ic and x < ic + 16 and y >= ic and y < ic + 16:
							bad.append("%s item centre" % key)
						elif x < 12 - UIKit.GEAR_AURA or y < 12 - UIKit.GEAR_AURA or x >= 12 + w + UIKit.GEAR_AURA or y >= 12 + w + UIKit.GEAR_AURA:
							bad.append("%s overscan" % key)
				if p == 0:
					first = img.get_data()
				elif img.get_data() != first:
					differs = true
			if differs:
				moving += 1
	_check("gear slots: 480 light masks, three grey codes only, item centre empty, light within 6 px %s" % [bad.slice(0, 4)], bad.is_empty())
	_check("gear slots: every rarity's light moves at every width (%d / 30)" % moving, moving == 30)
	# --- the tile
	var hud: HUD = main.hud
	var item := Dev.gear_sample(4, "boots", 3, true)
	var t := UIKit.gear_tile(item, "boots", 36)
	var e := UIKit.gear_tile({}, "helmet", 28)
	var sb := t.get_theme_stylebox("normal") as StyleBoxTexture
	_check("gear slots: a filled tile = 36 px steel frame + one light; an empty one has none", sb != null and sb.texture == Atlas.tex("ui_gear_slot_frame_36")
		and t.custom_minimum_size == Vector2(36, 36) and t.find_children("*", "GearFx", true, false).size() == 1
		and e.find_children("*", "GearFx", true, false).is_empty() and e.get_child(0).material != null)
	t.free()
	e.free()
	Features.set_override("features", "gear_slot_style", false)
	var old := UIKit.gear_tile(item, "boots", 36)
	var osb := old.get_theme_stylebox("normal") as StyleBoxTexture
	_check("gear slots: style off = the old tile, no light", osb != null and osb.texture != Atlas.tex("ui_gear_slot_frame_36") and old.find_children("*", "GearFx", true, false).is_empty())
	old.free()
	Features.set_override("features", "gear_slot_style", null)
	# --- presentations on live tiles (GOD preview grid)
	hud.open_panel("god")
	var god = hud.panels.god
	god.tab = "icons"
	god.refresh()
	await wait(0.4)
	var fxs: Array = god.find_children("*", "GearFx", true, false)
	_check("gear slots: GOD shows every rarity at every width (%d lights)" % fxs.size(), fxs.size() >= 30)
	await shot("gear_slots_god_aura")
	var a: GearFx = fxs[fxs.size() - 1]
	var b: GearFx = fxs[0]
	var seen := {}
	for i in 20:
		await wait(0.05)
		seen[a.phase] = true
	_check("gear slots: aura moves through its phases (%d seen) and every tile shares one phase" % seen.size(), seen.size() >= 4 and a.phase == b.phase
		and not a.clip_contents)
	Dev.gear_preview("neon")
	await wait(0.2)
	_check("gear slots: neon = the same light clipped to the slot", a.clip_contents and a._tex.visible)
	await shot("gear_slots_god_neon")
	Features.set_override("features", "gear_slot_vfx", false)
	Dev.gear_preview("")
	await wait(0.4)
	var p0 := a.phase
	await wait(0.4)
	_check("gear slots: vfx off = a still rarity rim (phase %d, clipped)" % a.phase, a.phase == 0 and p0 == 0 and a.clip_contents and a._tex.visible)
	Features.set_override("features", "gear_slot_vfx", null)
	await wait(0.3)
	get_tree().paused = true
	var held := GearFx.current_phase()
	await get_tree().create_timer(0.4, true).timeout
	var paused_ok := GearFx.current_phase() == held
	get_tree().paused = false
	god.visible = false
	held = a.phase
	await wait(0.4)
	var hidden_ok := a.phase == held
	god.visible = true
	_check("gear slots: the light holds while paused and does no work while hidden", paused_ok and hidden_ok)
	Dev.gear_preview("base")
	await wait(0.2)
	_check("gear slots: GOD base = metal only", not a._tex.visible)
	Dev.gear_step()
	var s1 := GearFx.current_phase()
	Dev.gear_step()
	_check("gear slots: GOD frame step", GearFx.current_phase() == (s1 + 1) % 16)
	Dev.gear_preview("")
	god.close()
	await wait(0.3)
	# --- clearance and taps in the real stash and crew layouts
	if Loot.stash().size() < 8:
		Dev.forge_kit()
	var loot: LootPanel = hud.panels.inventory
	loot.tab = "gear"
	loot.filter = "all"
	loot.pick_slot = ""
	loot.detail_uid = -1
	hud.open_panel("inventory")
	await wait(0.5)
	var tiles: Array = loot.find_children("*", "Button", true, false).filter(func(x): return x.find_child("GearFx", false, false) != null)
	var clash := 0
	for i in tiles.size():
		for j in range(i + 1, tiles.size()):
			var ri := Rect2(tiles[i].global_position, tiles[i].size).grow(UIKit.GEAR_AURA)
			if ri.intersects(Rect2(tiles[j].global_position, tiles[j].size)):
				clash += 1
	_check("gear slots: in the stash no aura reaches another slot (%d tiles)" % tiles.size(), tiles.size() >= 5 and clash == 0)
	await shot("gear_slots_stash")
	if not tiles.is_empty():
		tiles[0].pressed.emit()
		await wait(0.3)
	_check("gear slots: tapping a slot still opens the item", loot.detail_uid >= 0)
	await shot("gear_slots_detail")
	loot.close()
	await wait(0.3)
	var crew: Dictionary = Game.s.dwellers[0]
	hud.open_panel("dwellers")
	(hud.panels.dwellers as DwellersPanel).manage(int(crew.id))
	await wait(0.5)
	var f28 := Atlas.tex("ui_gear_slot_frame_28")
	var ct: Array = hud.panels.dwellers.find_children("*", "Button", true, false).filter(func(x):
		var tsb = x.get_theme_stylebox("normal")
		return tsb is StyleBoxTexture and tsb.texture == f28)
	var caps_ok := true
	for tb in ct:
		var h: Control = tb.get_parent()
		if h is BoxContainer and h.get_child_count() > 1:
			var cap: Control = h.get_child(1)
			caps_ok = caps_ok and cap.global_position.x - (tb.global_position.x + tb.size.x) >= UIKit.GEAR_AURA - 0.5
	_check("gear slots: crew gear labels sit clear of the aura (%d slots)" % ct.size(), ct.size() == 6 and caps_ok)
	await shot("gear_slots_crew")
	hud.panels.dwellers.close()
	await wait(0.3)
	Settings.set_value("tips", keep_tips)


## MV-483 (MV-484..498): compact trait cards and their light. The frame, the 192 canonical masks (codes, content
## cutout, 4 px bound, motion), the in-game light == those masks at 160x58, real trait values (cost red, upside kept,
## warning mark), the untiered fallback, cards that grow with their text, the crew dossier (columns, clearance), the
## switch off = old chips, live / still / paused, the bounded cache, GOD preview
func _trait_cards_test() -> void:
	_no_events()
	if Game.active_event != "":
		Game.cancel_event()
		main.hud.event_popup.close()
	var keep_tips = Settings.get_value("tips")
	Settings.set_value("tips", false)
	var fr: Array = Atlas.regions.get("ui_trait_card_frame", [])
	_check("trait cards: the compact frame is 160x58 in the atlas", fr.size() == 4 and int(fr[2]) == 160 and int(fr[3]) == 58)
	# --- the canonical masks (reference sheet, not shipped) and the in-game port
	var sheet := Image.load_from_file(ProjectSettings.globalize_path("res://tools/art/trait_cards/fx_trait_masks.png"))
	var regions = JSON.parse_string(FileAccess.get_file_as_string("res://tools/art/trait_cards/fx_trait_masks.json"))
	_check("trait cards: 192 canonical light masks (12 profiles x 16)", sheet != null and regions is Dictionary and regions.size() == 192)
	if sheet == null or not (regions is Dictionary):
		return
	var codes := [Color("26262a"), Color("54544e"), Color("9a9684")]
	var bad := []
	var mismatch := []
	var moving := 0
	var names := ["common", "uncommon", "rare", "epic", "legendary", "mythic"]
	for neg in [false, true]:
		for rank in 6:
			var first := PackedByteArray()
			var differs := false
			for i in 16:
				var key := "fx_trait_%s_%s_%d" % ["tradeoff" if neg else "benefit", names[rank], i]
				var r: Array = regions[key]
				var img := sheet.get_region(Rect2i(int(r[0]), int(r[1]), 172, 70))
				var lit := TraitFx.light(neg, rank, i, 160, 58, false)
				for y in 70:
					for x in 172:
						var c := img.get_pixel(x, y)
						var want := TraitFx.level(float(lit.get(Vector2i(x, y), 0.0)))
						var got := 0
						if c.a > 0.0:
							for ci in codes.size():
								if codes[ci].is_equal_approx(Color(c.r, c.g, c.b)):
									got = ci + 1
							if got == 0:
								bad.append("%s colour" % key)
							elif x >= 10 and x < 162 and y >= 10 and y < 60:
								bad.append("%s content" % key)
							elif x < 2 or y < 2 or x >= 170 or y >= 68:
								bad.append("%s bound" % key)
						if got != want and mismatch.size() < 4:
							mismatch.append("%s %d,%d mask %d game %d" % [key, x, y, got, want])
				if i == 0:
					first = img.get_data()
				elif img.get_data() != first:
					differs = true
			if differs:
				moving += 1
	_check("trait cards: masks use only the three codes, never light the content, stay within 4 px %s" % [bad.slice(0, 3)], bad.is_empty())
	_check("trait cards: all 12 profiles move (%d)" % moving, moving == 12)
	_check("trait cards: the in-game light matches the approved masks pixel for pixel %s" % [mismatch], mismatch.is_empty())
	# --- real cards
	var cook := TraitCard.new()
	cook.size = Vector2(170, 60)
	add_child(cook)
	cook.setup("cook", -1)
	var glut := TraitCard.new()
	glut.size = Vector2(170, 60)
	add_child(glut)
	glut.setup("glutton", -1)
	await wait(0.2)
	var g_lbls: Array = glut.find_children("*", "Label", true, false).map(func(l): return l.text)
	_check("trait cards: untiered = no tier label; a benefit gets the accent only, a trade-off the still crimson edge",
		cook.find_child("Tier", true, false) == null and TraitFx.mode_for(false, cook.tier) == "accent" and TraitFx.mode_for(true, glut.tier) == "still")
	_check("trait cards: a trade-off shows the warning, its red cost and keeps its upside (%s)" % [g_lbls], glut.find_child("Warning", true, false) != null
		and g_lbls.has(Loc.t(TraitCard.COST.glutton)) and g_lbls.has(Loc.t(TraitCard.UPSIDE.glutton)))
	cook.queue_free()
	glut.queue_free()
	# --- MV-497 tiers: every trait classified, mythic kept free, trade-offs at most rare, the switch falls back
	var unlisted := Crew.TRAITS.keys().filter(func(t): return Crew.trait_tier(t) < 0 or Crew.trait_tier(t) > 4)
	var harsh := Crew.TRAITS.keys().filter(func(t): return Crew.TRAITS[t].get("bad", false) and Crew.trait_tier(t) > 2)
	_check("trait tiers: all %d traits classified common..legendary %s, trade-offs at most rare %s" % [Crew.TRAITS.size(), unlisted, harsh],
		unlisted.is_empty() and harsh.is_empty() and Crew.TRAIT_TIERS.size() == Crew.TRAITS.size())
	_check("trait tiers: architect and lucky legendary, cook uncommon, afraid of the dark the harshest trade-off",
		Crew.trait_tier("architect") == 4 and Crew.trait_tier("lucky") == 4 and Crew.trait_tier("cook") == 1
		and Crew.trait_tier("afraid_dark") == 2 and Crew.trait_tier("grumpy") == 0)
	var tiered := TraitCard.new()
	tiered.size = Vector2(170, 60)
	add_child(tiered)
	tiered.setup("cook")
	Dev.trait_tiers(false)
	var off_ok := Crew.trait_tier("cook") == -1 and Crew.trait_tier("architect") == -1
	Dev.trait_tiers(true)
	await wait(0.2)
	_check("trait tiers: a classified card shows its tier label and the tier light; switch off = untiered",
		tiered.find_child("Tier", true, false) != null and TraitFx.mode_for(false, tiered.tier) in ["anim", "still"] and off_ok)
	tiered.queue_free()
	Features.set_override("features", "trait_tiers", null)
	# --- MV-516 roll odds: seeded 4000 recruits land on the approved shares; off = every trait even; named crew fixed
	Crew.rng.seed = 51600
	var on_r := Dev.trait_roll_test(4000)
	var want := {"common": 47.7, "uncommon": 42.8, "rare": 25.9, "epic": 10.7, "legendary": 2.9, "bad": 22.6}
	var off_by := []
	for k in want:
		if absf(float(on_r[k]) - want[k]) > (1.5 if k == "legendary" else 3.0):
			off_by.append("%s %.1f" % [k, on_r[k]])
	_check("trait odds: weighted roll matches the approved shares %s" % [off_by], off_by.is_empty())
	_check("trait odds: legendary weight 1 vs common 10, a trade-off 5",
		Crew.trait_weight("architect") == 1.0 and Crew.trait_weight("quick_hands") == 10.0 and Crew.trait_weight("afraid_dark") == 5.0)
	Features.set_override("features", "trait_roll_weights", false)
	Crew.rng.seed = 51601
	var off_r := Dev.trait_roll_test(4000)
	var even := Crew.trait_weight("architect") == 1.0 and Crew.trait_weight("quick_hands") == 1.0
	Features.set_override("features", "trait_roll_weights", null)
	_check("trait odds: switch off = every trait equally likely (legendary %.1f%%, was 13.8%%)" % float(off_r.legendary),
		even and absf(float(off_r.legendary) - 13.8) < 3.0)
	var mark := {"lore": "mark"}
	Crew.roll_traits(mark)
	_check("trait odds: named crew keep their fixed traits (%s)" % [mark.traits], mark.traits == Crew.FIXED.mark)
	Crew.rng.randomize()
	var arch := TraitCard.new()
	arch.custom_minimum_size.x = 160
	add_child(arch)
	arch.setup("architect", 4)
	await wait(0.3)
	arch.size = arch.get_combined_minimum_size()
	await wait(0.2)
	_check("trait cards: a long description grows the card (%s) and its light follows (%s)" % [arch.size, arch.fx.size],
		arch.size.y > 58.0 and arch.fx.size == arch.size + Vector2(12, 12) and arch.find_child("Tier", true, false) != null
		and arch.fx.mouse_filter == Control.MOUSE_FILTER_IGNORE)
	var ph := {}
	for i in 12:
		await wait(0.06)
		ph[arch.fx.phase] = true
	_check("trait cards: a classified card's light moves (%d phases seen)" % ph.size(), ph.size() >= 4)
	get_tree().paused = true
	var held := TraitFx.current_phase()
	await get_tree().create_timer(0.4, true).timeout
	var paused_ok := TraitFx.current_phase() == held
	get_tree().paused = false
	Features.set_override("features", "trait_card_vfx", false)
	await wait(0.4)
	var still_ok := arch.fx.phase == 0
	Features.set_override("features", "trait_card_vfx", null)
	_check("trait cards: the light holds while paused, and stands still with trait_card_vfx off", paused_ok and still_ok)
	arch.queue_free()
	_check("trait cards: the light cache stays bounded (%d)" % TraitFx._cache.size(), TraitFx._cache.size() <= TraitFx.CACHE_MAX)
	# --- the crew dossier
	var hud: HUD = main.hud
	var crew: Dictionary = {}
	for d in Game.s.dwellers:
		if Crew.traits(d).size() >= 2:
			crew = d
			break
	if crew.is_empty():
		crew = Game.s.dwellers[0]
		crew["traits"] = ["cook", "glutton"]
	hud.open_panel("dwellers")
	(hud.panels.dwellers as DwellersPanel).manage(int(crew.id))
	await wait(0.6)
	var dp: ModalPanel = hud.panels.dwellers
	var cards: Array = dp.find_children("*", "TraitCard", true, false)
	var clash := 0
	for i in cards.size():
		for j in range(i + 1, cards.size()):
			if Rect2(cards[i].global_position, cards[i].size).grow(4).intersects(Rect2(cards[j].global_position, cards[j].size).grow(4)):
				clash += 1
	_check("trait cards: the dossier shows one card per trait, their light never meets (%d cards)" % cards.size(),
		cards.size() == Crew.traits(crew).size() and clash == 0)
	await shot("trait_cards_dossier")
	dp.close()
	await wait(0.3)
	Features.set_override("features", "trait_card_style", false)
	hud.open_panel("dwellers")
	(hud.panels.dwellers as DwellersPanel).manage(int(crew.id))
	await wait(0.5)
	_check("trait cards: style off = the old trait chips", dp.find_children("*", "TraitCard", true, false).is_empty())
	dp.close()
	await wait(0.3)
	Features.set_override("features", "trait_card_style", null)
	# --- GOD crew tab: the tiers toggle only, no card grid (MV-720)
	hud.open_panel("god")
	var god = hud.panels.god
	god.tab = "crew"
	god.refresh()
	await wait(0.3)
	_check("trait cards: GOD crew tab builds no trait card preview (MV-720)", god.find_children("*", "TraitCard", true, false).is_empty())
	god.close()
	await wait(0.3)
	Settings.set_value("tips", keep_tips)

## MV-518: crew stats easy to read: same order and colour everywhere, one bar segment per point, the best stat boxed in
## gold with "ถนัด" (none when all three tie), compact chips in list rows, what the best stat is good for, and what
## the equipment adds shown apart (gear never changes STR / AGI / INT)
func _stat_view_test() -> void:
	for k in main.hud.panels:
		if main.hud.panels[k].is_open:
			main.hud.panels[k].close()
	var d: Dictionary = Game.s.dwellers[0]
	var keep := {"str": d.str, "agi": d.agi, "int": d.int}
	d.str = 7
	d.agi = 4
	d["int"] = 5
	_check("stat view: best stat found (STR)", UIKit.best_stats(d) == ["str"] and UIKit.best_stats({"str": 5, "agi": 5, "int": 5}).is_empty()
		and UIKit.best_stats({"str": 6, "agi": 6, "int": 2}) == ["str", "agi"])
	var bars := UIKit.stat_bars(d)
	add_child(bars)
	var segs: Array = bars.find_children("Segments", "", true, false)
	var lit := 0
	for r in segs[0].get_children():
		lit += 1 if (r as ColorRect).color == UIKit.STAT_COLOR.str else 0
	_check("stat view: order STR AGI INT, one segment per point (STR 7 = %d lit)" % lit, segs.size() == 3 and segs[0].get_child_count() == 10 and lit == 7
		and bars.get_child(0).name == "BestStat_str" and bars.get_child(1).name == "Stat_agi" and bars.get_child(2).name == "Stat_int")
	_check("stat view: only the best stat is boxed in gold", bars.find_children("BestStat_*", "", true, false).size() == 1)
	bars.queue_free()
	var chips := UIKit.stat_chips(d)
	add_child(chips)
	_check("stat view: compact chips box the best one", chips.find_children("BestChip_*", "", true, false).size() == 1
		and chips.find_children("BestChip_str", "", true, false).size() == 1)
	chips.queue_free()
	_check("stat view: the best stat says which rooms it suits", UIKit.stat_rooms("str").size() > 0)
	# the crew window: list row and detail
	main.hud.open_panel("dwellers")
	await wait(0.3)
	var panel = main.hud.panels.dwellers
	_check("stat view: crew list rows show the chips", panel.find_children("StatChips", "", true, false).size() >= 1)
	await shot("stat_view_list")
	panel.manage(int(d.id))
	await wait(0.3)
	var gear: Array = panel.find_children("GearLine", "", true, false)
	var labels: Array = panel.find_children("*", "Label", true, false).map(func(l): return str(l.text))
	_check("stat view: detail has the bars, the best boxed, what it suits and the gear line", panel.find_children("BestStat_str", "", true, false).size() == 1
		and gear.size() == 1 and str(gear[0].text).begins_with("จากอุปกรณ์") and labels.any(func(t): return t.begins_with("ถนัด STR")))
	await shot("stat_view_detail")
	panel.close()
	d.str = keep.str
	d.agi = keep.agi
	d["int"] = keep.int
	await wait(0.2)


## MV-129 (MV-500 phase 1): the seeded world map is generated the same way from the same seed, holds all six regions
## (each bordering the next) and all 13 landmarks once, every stop is reachable at Vault 6 and only the first region at
## Vault 1, border roads carry the gate + warlord, routes are shortest and respect gates, a save round trip keeps it,
## opening never regenerates it, and the switch off makes no world
func _world_map_test() -> void:
	var keep = Game.s.get("world")
	var keep_pos := [int(Game.s.biome), str(Game.s.get("at_site", ""))]
	Game.s.erase("world")
	Game.s.biome = 0          # MV-514: a world made mid-run is placed in the run's biome; these checks start at the start
	Game.s["at_site"] = ""
	_check("world map: switch off (shipped default) = no world", not Features.on("seeded_world_map") and WorldMap.ensure().is_empty() and not Game.s.has("world"))
	Features.set_override("features", "seeded_world_map", true)
	var a := WorldMap.generate("ASH-271")
	var b := WorldMap.generate("ASH-271")
	var c := WorldMap.generate("RUN-042")
	_check("world map: same seed = same world, another seed = another", JSON.stringify(a) == JSON.stringify(b) and JSON.stringify(a.nodes) != JSON.stringify(c.nodes)
		and int(a.gen) == WorldMap.GEN_VERSION)
	var tight := []
	for sd in ["ASH-271", "RUN-042", "TRAVEL-1", "SCREEN-1", "TEST-515", "ZED-777", "OAK-123", "Q-9"]:
		var g := WorldMap.generate(sd)
		for i in (g.nodes as Array).size():
			for j in range(i + 1, (g.nodes as Array).size()):
				var s1: Dictionary = g.nodes[i]
				var s2: Dictionary = g.nodes[j]
				if absi(int(s1.x) - int(s2.x)) < 27 and absi(int(s1.y) - int(s2.y)) < 27:
					tight.append("%s %s/%s" % [sd, s1.id, s2.id])
	_check("world map: no two stops overlap on the map (%s)" % ", ".join(tight.slice(0, 4)), tight.is_empty())
	var w := WorldMap.create("ASH-271")
	_check("world map: six regions, each bordering the next on the 2 x 3 grid", (w.regions as Array).size() == 6 and range(1, 6).all(func(i):
		var p: Dictionary = w.regions[i - 1]
		var q: Dictionary = w.regions[i]
		return absi(int(p.x) - int(q.x)) + absi(int(p.y) - int(q.y)) < 200))
	var sites := (w.nodes as Array).filter(func(n): return n.has("site")).map(func(n): return str(n.site))
	var all_sites := Expedition.SITES.keys()
	_check("world map: all %d landmarks, each once, in its own biome (%d)" % [all_sites.size(), sites.size()], sites.size() == all_sites.size()
		and all_sites.all(func(id): return sites.count(id) == 1)
		and (w.nodes as Array).filter(func(n): return n.has("site")).all(func(n): return str(Data.biome(int(n.biome)).id) == str(Expedition.SITES[n.site].biome)))
	_check("world map: a start in the first region and an exit in the last", WorldMap.node("start").get("biome", -1) == 0
		and int(WorldMap.node("world_exit").get("biome", -1)) == 5 and str(w.at) == "start")
	var ids := (w.nodes as Array).map(func(n): return str(n.id))
	var uniq := {}
	for id in ids:
		uniq[id] = true
	_check("world map: stop and road ids are unique", uniq.size() == ids.size())
	var r6 := WorldMap.reachable("start", 6)
	var r1 := WorldMap.reachable("start", 1)
	_check("world map: every stop reachable at Vault 6 (%d/%d)" % [r6.size(), ids.size()], r6.size() == ids.size())
	_check("world map: Vault 1 reaches only the first region", r1.keys().all(func(id): return int(WorldMap.node(id).biome) == 0) and r1.size() >= 4)
	var borders := (w.edges as Array).filter(func(e): return int(WorldMap.node(e.a).biome) != int(WorldMap.node(e.c).biome))
	_check("world map: 5 border roads, each with the next region's Vault level and the warlord of the one it leaves", borders.size() == 5
		and borders.all(func(e):
			var hi := maxi(int(WorldMap.node(e.a).biome), int(WorldMap.node(e.c).biome))
			return int(e.gate) == int(Data.biome(hi).req) and int(e.boss) == hi - 1))
	var rt := WorldMap.route("start", "helios", 6)
	_check("world map: a route reaches the last region (%.1f km, %d stops)" % [float(rt.get("km", 0)), (rt.get("ids", []) as Array).size()], not rt.is_empty()
		and rt.ids[0] == "start" and rt.ids[-1] == "helios" and (rt.edges as Array).size() == (rt.ids as Array).size() - 1)
	_check("world map: gates hold (no route to the last region at Vault 3)", WorldMap.route("start", "helios", 3).is_empty())
	var direct := (w.edges as Array).filter(func(e): return str(e.a) == "market" or str(e.c) == "market")
	var one: Dictionary = direct[0]
	var other: String = str(one.c) if str(one.a) == "market" else str(one.a)
	_check("world map: neighbours route along their road", is_equal_approx(float(WorldMap.route("market", other, 6).km), float(one.km)))
	var km_total := 0.0
	for e in w.edges:
		km_total += float(e.km)
	_check("world map: roads have sensible lengths (%.1f km in all)" % km_total, (w.edges as Array).all(func(e): return float(e.km) >= 0.1 and float(e.km) < 30.0))
	# save round trip (JSON turns numbers into floats) and no regeneration on open
	Game.s.world = JSON.parse_string(JSON.stringify(Game.s.world))
	var rt2 := WorldMap.route("start", "helios", 6)
	_check("world map: still routes after a save round trip", not rt2.is_empty() and is_equal_approx(float(rt2.km), float(rt.km)))
	var snap := JSON.stringify(Game.s.world)
	WorldMap.ensure()
	Game.game_started.emit()
	_check("world map: opening / starting again never regenerates it", JSON.stringify(Game.s.world) == snap)
	_check("world map: GOD verify regenerates the same world from the saved seed", Dev.world_verify())
	Dev.world_new("XYZ-001")
	_check("world map: GOD new world changes the seed", str(WorldMap.world().seed) == "XYZ-001")
	Features.set_override("features", "seeded_world_map", null)
	Game.s.biome = keep_pos[0]
	Game.s["at_site"] = keep_pos[1]
	if keep == null:
		Game.s.erase("world")
	else:
		Game.s.world = keep


## MV-514 (MV-500 phase 4): old biome / km / lap saves move onto the world map by the fixed rule (entry stop /
## landmark / checkpoint) in every biome, keep everything they had (resources, crew, bosses, Vault, sites, expedition,
## km, lap), and running the migration again (or after a save round trip) changes nothing. A new lap = a new world;
## the switch flipped off / on keeps a mid-road trip; old-road progress into another biome re-places the vehicle; a
## world from a newer build is kept as it is (old road drives); map driving keeps s.km inside the biome.
func _world_migrate_test() -> void:
	_no_events()
	var snap: Dictionary = Game.s.duplicate(true)
	Features.set_override("features", "seeded_world_map", true)
	Features.set_override("features", "road_events", false)
	get_tree().paused = true
	Game.s.combat.boss_beaten = {"0": true}
	Game.s.vault_level = 2
	Game.s.lap = 0
	Game.s.sites_done = {}
	Game.s.stall = 0.0
	Game.s.traveling = true
	Game.s.hull = maxf(80.0, float(Game.s.hull))
	Game.s["exp"] = {}
	var keep := func() -> String:
		return JSON.stringify([Game.s.res, Game.s.items, Game.s.dwellers.map(func(d): return int(d.id)), Game.s.combat.boss_beaten,
			Game.s.vault_level, Game.s.sites_done, Game.s.exp, Game.s.get("at_site", ""), Game.s.km, Game.s.biome, Game.s.lap,
			Game.s.mods, Game.s.stats.km_total, Game.s.gear.size()])
	# old save in each of the six biomes: placed at the region's entry stop, nothing else touched
	var each := {}
	for b in Data.BIOMES.size():
		Dev.world_legacy("mid", b)
		var before: String = keep.call()
		var w := WorldMap.world()
		var n := WorldMap.node(WorldMap.here())
		var entry := WorldMap._entry_stop(w, b)
		var earlier := (w.nodes as Array).filter(func(x): return int(x.biome) < b and str(x.type) != "exit").all(func(x): return w.visited.has(str(x.id)))
		var once := JSON.stringify(Game.s.world)
		var again := WorldMap.reconcile()
		Game.s = JSON.parse_string(JSON.stringify(Game.s))     # save / load round trip (ints come back as floats)
		var after_load := WorldMap.reconcile()
		each[b] = int(n.biome) == b and str(w.at) == entry and (b == 0 or str(w.placed.rule) == "entry") and earlier \
			and again == "" and after_load == "" and JSON.stringify(Game.s.world) == JSON.stringify(JSON.parse_string(once)) and JSON.stringify(JSON.parse_string(keep.call())) == JSON.stringify(JSON.parse_string(before))
	_check("world migrate: an old save in each of the six biomes lands at that region's entry, twice = unchanged, round trip = unchanged (%s)" % str(each),
		not each.values().has(false))
	var mid_b := 2
	# parked at a landmark (with an expedition out): that landmark's stop, the expedition untouched
	var first: String = Expedition.biome_sites(mid_b)[0]
	Game.s["exp"] = {"site": first, "team": [], "sup": {}, "start": Time.get_unix_time_from_system(), "dur": 900.0, "log": [], "seed": 7}
	var exp_before := JSON.stringify(Game.s.exp)
	Dev.world_legacy("site", mid_b)
	_check("world migrate: parked at a landmark with a team out = at that landmark, expedition and stop untouched (%s)" % WorldMap.here(),
		str(WorldMap.node(WorldMap.here()).get("site", "")) == first and Expedition.at_site() == first and JSON.stringify(Game.s.exp) == exp_before
		and Expedition.active() and WorldMap.reconcile() == "")
	Game.s["exp"] = {}
	Game.s["at_site"] = ""
	# a landmark already explored this lap: visited on the map, nothing granted
	var res_before := JSON.stringify(Game.s.res)
	Dev.world_legacy("done", mid_b)
	var done_node := WorldMap._site_node(first)
	_check("world migrate: an explored landmark is visited on the map, no reward (%s)" % done_node, bool(WorldMap.world().visited.get(done_node, false))
		and Expedition.is_done(first) and JSON.stringify(Game.s.res) == res_before)
	# standing at the old checkpoint with the warlord alive: the border stop, and the border road still waits for him
	Game.s.combat.boss_beaten.erase(str(mid_b))
	Game.s.vault_level = int(Data.biome(mid_b + 1).req)
	Dev.world_legacy("checkpoint", mid_b)
	var w2 := WorldMap.world()
	var exit_stop := WorldMap._exit_stop(w2, mid_b)
	var over := WorldMap._entry_stop(w2, mid_b + 1)
	var drove := WorldMap.drive_to(over)
	_check("world migrate: at the old checkpoint = the border stop; the gate still waits for the warlord (%s -> %s)" % [exit_stop, over],
		str(w2.placed.rule) == "checkpoint" and str(w2.at) == exit_stop and drove and WorldMap.at_gate() and Game.at_checkpoint()
		and Game.blocked_reason().begins_with("ด่านตรวจ"))
	Game.s.combat.boss_beaten[str(mid_b)] = true
	WorldMap.cancel_trip()
	# a nonzero lap: a world for that lap
	Dev.world_legacy("lap", 1)
	_check("world migrate: a later lap gets a world of that lap (%d)" % int(WorldMap.world().lap), int(WorldMap.world().lap) == int(Game.s.lap)
		and int(WorldMap.node(WorldMap.here()).biome) == 1 and WorldMap.reconcile() == "")
	# a new save mid-road, the switch off and on again: the old road keeps s.km in the biome, the trip carries on
	Game.s.erase("world")
	Game.s.biome = 0
	Game.s.km = 0.0
	Game.s.lap = 0
	Game.s.vault_level = 1
	WorldMap.reconcile()
	var dest := ""
	for e in WorldMap.edges_of("start"):
		if int(e.boss) < 0:
			dest = str(e.c) if str(e.a) == "start" else str(e.a)
	var started := WorldMap.drive_to(dest)
	Game.s.res.power = 1000.0
	Game._simulate(5.0, false)
	var prog := float(WorldMap.trip().get("prog", 0.0))
	Game.s = JSON.parse_string(JSON.stringify(Game.s))
	Features.set_override("features", "seeded_world_map", false)
	var off_ok := not Game.map_mode() and not Game.at_checkpoint_spot() and float(Game.s.km) < Game.biome_end_km()
	Game.s.res.power = 1000.0
	Game._simulate(5.0, false)
	Features.set_override("features", "seeded_world_map", true)
	_check("world migrate: switch off mid-road = the old road drives in the same biome; on again = the same trip (%.2f km, %s)" % [prog, str(started)],
		prog > 0.0 and off_ok and int(Game.s.biome) == 0 and WorldMap.driving() and is_equal_approx(float(WorldMap.trip().prog), prog))
	# progress on the old road into the next biome while the switch was off: re-placed there, the stale trip dropped
	Features.set_override("features", "seeded_world_map", false)
	Game.s.biome = 1
	Game.s.km = Data.biome_start_km(1) + 1.0
	Features.set_override("features", "seeded_world_map", true)
	_check("world migrate: old-road progress into another biome re-places the vehicle (%s)" % WorldMap.here(),
		int(WorldMap.node(WorldMap.here()).biome) == 1 and not WorldMap.driving() and str(WorldMap.world().placed.rule) == "entry")
	# map driving keeps s.km inside the biome (so the old road never finds itself past the checkpoint)
	Game.s.km = Game.biome_end_km() - 0.05
	var cap_before := float(Game.s.km)
	var dest2 := ""
	for e in WorldMap.edges_of(WorldMap.here()):
		if int(e.boss) < 0:
			dest2 = str(e.c) if str(e.a) == WorldMap.here() else str(e.a)
	WorldMap.drive_to(dest2)
	Game.s.res.power = 1000.0
	Game._simulate(60.0, false)
	_check("world migrate: map driving never pushes s.km past the old checkpoint (%.2f)" % float(Game.s.km),
		WorldMap.driving() or str(WorldMap.world().at) == dest2)
	_check("world migrate: ... and s.km stays put at the cap (%.2f / %.2f)" % [float(Game.s.km), cap_before],
		is_equal_approx(float(Game.s.km), cap_before) and float(Game.s.km) < Game.biome_end_km())
	# a world from a newer build: kept byte for byte, the old road drives
	Game.s.world.v = 99
	var newer := JSON.stringify(Game.s.world)
	_check("world migrate: a newer world version is never overwritten; the old road drives", WorldMap.reconcile() == "unsupported"
		and JSON.stringify(Game.s.world) == newer and not Game.map_mode())
	# GOD new world mid-run lands in the current biome
	Game.s.world.v = 1
	Dev.world_new("MIG-002")
	_check("world migrate: a new world mid-run is placed in the current biome", str(WorldMap.world().seed) == "MIG-002"
		and int(WorldMap.node(WorldMap.here()).biome) == int(Game.s.biome))
	get_tree().paused = false
	Features.set_override("features", "seeded_world_map", null)
	Features.set_override("features", "road_events", null)
	Game.s = snap
	Game.travel_changed.emit()
	Game.dwellers_changed.emit()
	Game.resources_changed.emit()
	Game.biome_changed.emit(int(Game.s.biome), true)
	await wait(0.3)


## MV-130 (MV-500 phase 2): driving the world map. Driven straight through Game._simulate (the real travel step), with
## the clock of the real game frozen in between so only the test's steps move the vehicle.
func _world_travel_test() -> void:
	_no_events()
	if Game.active_event != "":
		Game.cancel_event()
		main.hud.event_popup.close()
	# the test drives hundreds of real simulation steps (crew, morale, offline catch-up, a lap): the whole save is
	# put back afterwards so later groups see exactly what they saw before
	var snap: Dictionary = Game.s.duplicate(true)
	var keep := {"world": Game.s.get("world"), "biome": int(Game.s.biome), "km": float(Game.s.km), "lap": int(Game.s.lap),
		"vault": int(Game.s.vault_level), "trav": bool(Game.s.traveling), "beaten": (Game.s.combat.get("boss_beaten", {}) as Dictionary).duplicate(),
		"done": (Game.s.get("sites_done", {}) as Dictionary).duplicate(), "site": str(Game.s.get("at_site", "")), "stall": float(Game.s.stall)}
	Features.set_override("features", "seeded_world_map", true)
	Features.set_override("features", "road_events", false)
	Game.s.erase("world")
	Game.s.biome = 0
	Game.s.lap = 0
	Game.s.km = 0.0
	Game.s.stall = 0.0
	Game.s.traveling = true
	Game.s.vault_level = 1
	Game.s["at_site"] = ""
	Game.s.combat.boss_beaten = {}
	Game.s.sites_done = {}
	Game.s.hull = maxf(80.0, float(Game.s.hull))
	Game.s.res.power = 1000.0
	WorldMap.create("TRAVEL-1")
	get_tree().paused = true          # the real clock stops; the test drives Game._simulate itself
	var drive := func(sec: float, offline: bool = false):
		var n := int(ceil(sec / 60.0))
		for i in n:
			Game.s.res.power = 1000.0
			Game._simulate(60.0, offline)
	_check("world travel: no destination = the vehicle waits", Game.blocked_reason() == "เลือกปลายทางบนแผนที่" and not Game.is_moving())
	# a destination two stops away inside the first region, with a landmark on the way
	var rt := WorldMap.route("start", "depot", 1)
	_check("world travel: a route inside the first region", not rt.is_empty() and (rt.ids as Array).size() >= 2)
	var km0 := float(Game.s.stats.km_total)
	_check("world travel: choosing a stop alone doesn't move it", not WorldMap.driving() and is_equal_approx(float(Game.s.stats.km_total), km0))
	_check("world travel: drive commits the route", WorldMap.drive_to("depot") and WorldMap.driving() and Game.is_moving())
	var parks := 0
	for guard in 150:
		drive.call(600.0)
		if Expedition.at_site() != "":
			parks += 1
			Expedition.skip_site()
		if not WorldMap.driving():
			break
	_check("world travel: arrives at the destination and parks there", str(WorldMap.world().at) == "depot" and not WorldMap.driving()
		and Game.blocked_reason() == "เลือกปลายทางบนแผนที่")
	_check("world travel: each landmark on the way parks the vehicle once (%d)" % parks, parks == (rt.ids as Array).filter(func(id): return WorldMap.node(id).has("site")).size())
	_check("world travel: distance = the route, nothing doubled (%.2f vs %.2f km)" % [float(Game.s.stats.km_total) - km0, float(rt.km)],
		absf(float(Game.s.stats.km_total) - km0 - float(rt.km)) < 0.05)
	# reload mid-road: no free distance
	var back := WorldMap.route("depot", "start", 1)
	WorldMap.drive_to("start")
	Game._simulate(5.0, false)
	var mid := float(WorldMap.trip().get("prog", 0.0))
	Game.s.world = JSON.parse_string(JSON.stringify(Game.s.world))
	km0 = float(Game.s.stats.km_total) - mid
	for guard in 150:
		drive.call(600.0)
		if Expedition.at_site() != "":
			Expedition.skip_site()
		if not WorldMap.driving():
			break
	_check("world travel: a reload mid-road carries on from the same spot (%.2f km)" % (float(Game.s.stats.km_total) - km0), mid > 0.0
		and str(WorldMap.world().at) == "start" and absf(float(Game.s.stats.km_total) - km0 - float(back.km)) < 0.05)
	# the checkpoint: Vault level, then the warlord, then into the next region
	var j1 := str(Data.biome(1).id) + "_junction"
	_check("world travel: the next region is out of reach below its Vault level", not WorldMap.drive_to(j1) and WorldMap.drive_block(j1) != "")
	Game.s.vault_level = 2
	var far: Dictionary = (WorldMap.world().nodes as Array).filter(func(n): return int(n.biome) == 1)[0]
	_check("world travel: Vault 2 can route into the next region", WorldMap.drive_to(str(far.id)))
	for guard in 150:
		drive.call(600.0)
		if Expedition.at_site() != "":
			Expedition.skip_site()
		if Game.at_checkpoint() or not WorldMap.driving():
			break
	_check("world travel: the vehicle waits at the border road for the warlord", Game.at_checkpoint() and Game.at_checkpoint_spot() and int(Game.s.biome) == 0
		and Combat._next_req() == 2 and not Game.is_moving())
	_check("world travel: the warlord is due at the checkpoint", Combat.warlord_due() or Combat.warlord_cd > 0.0)
	var entered := [-1]
	var cb := func(i, _inst): entered[0] = i
	Game.biome_changed.connect(cb)
	Game.s.combat.boss_beaten["0"] = true
	for guard in 150:
		drive.call(600.0)
		if Expedition.at_site() != "":
			Expedition.skip_site()
		if not WorldMap.driving():
			break
	Game.biome_changed.disconnect(cb)
	_check("world travel: warlord beaten = across the border, into the next biome", not Game.at_checkpoint() and int(Game.s.biome) == 1 and entered[0] == 1
		and str(WorldMap.world().at) == str(far.id))
	# offline follows the same road to the same place
	Game.s.vault_level = 6
	for b in 6:
		Game.s.combat.boss_beaten[str(b)] = true
	var dest := "helios"
	var rt2 := WorldMap.route(WorldMap.here(), dest, 6)
	WorldMap.drive_to(dest)
	km0 = float(Game.s.stats.km_total)
	for guard in 150:
		drive.call(600.0, true)
		if not WorldMap.driving():
			break
	_check("world travel: offline reaches the same stop by the same road (%.2f vs %.2f km)" % [float(Game.s.stats.km_total) - km0, float(rt2.km)],
		str(WorldMap.world().at) == dest and absf(float(Game.s.stats.km_total) - km0 - float(rt2.km)) < 0.05 and Expedition.at_site() == "")
	_check("world travel: offline drives past landmarks and marks them, as on the old road", rt2.ids.filter(func(id): return WorldMap.node(id).has("site") and id != dest)
		.all(func(id): return Expedition.is_done(str(WorldMap.node(id).site))))
	# a new destination mid-road finishes the road first
	var nb: Dictionary = WorldMap.edges_of(dest)[0]
	var other: String = str(nb.c) if str(nb.a) == dest else str(nb.a)
	WorldMap.drive_to(other)
	Game._simulate(5.0, false)
	var on_road := str(WorldMap.trip().edges[0])
	WorldMap.drive_to(dest)
	_check("world travel: changing the destination mid-road keeps the road under the wheels", str(WorldMap.trip().edges[0]) == on_road
		and float(WorldMap.trip().prog) > 0.0)
	for guard in 150:
		drive.call(600.0)
		if not WorldMap.driving():
			break
	# the exit: lap + 1 in a new world
	var seed0 := str(WorldMap.world().seed)
	WorldMap.drive_to("world_exit")
	for guard in 150:
		drive.call(600.0)
		if Expedition.at_site() != "":
			Expedition.skip_site()
		if int(Game.s.lap) == 1:
			break
	_check("world travel: the world exit = lap + 1 in a new world, back at the start", int(Game.s.lap) == 1 and str(WorldMap.world().seed) != seed0
		and int(WorldMap.world().lap) == 1 and str(WorldMap.world().at) == "start" and int(Game.s.biome) == 0)
	get_tree().paused = false
	Features.set_override("features", "seeded_world_map", null)
	Features.set_override("features", "road_events", null)
	Game.s = snap
	Game.travel_changed.emit()
	Game.dwellers_changed.emit()
	Game.resources_changed.emit()
	Game.biome_changed.emit(int(Game.s.biome), true)
	await wait(0.3)

## MV-546: random blueprint caches on the world map: none at the start, the first after bpcache.first_km driven on a
## reachable stop, the same stop after a reload / replay (seeded), a real finger tap on the cache stop + Drive and
## arriving grants a blueprint the account didn't own, driving through it picks it up too, the offline catch-up grants
## it and says so, every eligible one owned = a supply crate, the per-lap cap, switch off = no caches, GOD actions
func _bp_cache_test() -> void:
	_no_events()
	if Game.active_event != "":
		Game.cancel_event()
		main.hud.event_popup.close()
	for k in main.hud.panels:
		if main.hud.panels[k].is_open:
			main.hud.panels[k].close()
	var snap: Dictionary = Game.s.duplicate(true)
	# earlier groups can leave a landscape window and the map tip over the stops: a phone screen, tips seen
	var win0 := get_window().size
	get_window().size = Vector2i(720, 1280)
	for k in Tutorial.TIPS:
		Tutorial.mark_tip(k)
	Features.set_override("features", "seeded_world_map", true)
	Features.set_override("features", "map_blueprint_caches", true)
	Features.set_override("features", "road_events", false)
	Game.s.erase("world")
	Game.s.biome = 0
	Game.s.lap = 0
	Game.s.km = 0.0
	Game.s.stall = 0.0
	Game.s.traveling = false
	Game.s.vault_level = 1
	Game.s["at_site"] = ""
	Game.s.combat.boss_beaten = {}
	Game.s.sites_done = {}
	Game.s.hull = maxf(80.0, float(Game.s.hull))
	Game.s.res.power = 1000.0
	Meta.m().blueprints = []
	WorldMap.create("BPC-1")
	var w0: Dictionary = JSON.parse_string(JSON.stringify(Game.s.world))
	_check("bp cache: a new world starts without a cache", WorldMap.caches_on() and WorldMap.cache_at() == "")
	WorldMap._cache_drive(2.9)
	_check("bp cache: none before bpcache.first_km (3 km)", WorldMap.cache_at() == "")
	WorldMap._cache_drive(0.2)
	var at1 := WorldMap.cache_at()
	var n1 := WorldMap.node(at1)
	_check("bp cache: the first appears after 3 km on a reachable stop (%s)" % at1, at1 != "" and at1 != WorldMap.here()
		and not str(n1.get("type", "")) in ["start", "exit"] and WorldMap.reachable(WorldMap.here(), 1).has(at1)
		and int(Data.biome(int(n1.biome)).req) <= 1)
	Game.s.world = JSON.parse_string(JSON.stringify(Game.s.world))
	_check("bp cache: a save / reload keeps the same cache", WorldMap.cache_at() == at1)
	Game.s.world = JSON.parse_string(JSON.stringify(w0))
	WorldMap._cache_drive(3.1)
	_check("bp cache: replaying the same world gives the same stop (seeded, no reroll)", WorldMap.cache_at() == at1)
	var pool := WorldMap.cache_pool()
	_check("bp cache: Vault 1 pool = its region + one ahead, never bp_train (%s)" % ", ".join(pool.keys()), pool.has("bp_engine_tune")
		and pool.has("bp_refinery") and pool.has("bp_bus") and not pool.has("bp_tracks") and not pool.has("bp_train") and int(pool.bp_bus) == 1)
	# the map shows it; a REAL finger tap selects the cache stop, a finger tap on Drive sets off
	main.hud.open_panel("map")
	await wait(0.4)
	var mp = main.hud.panels.map
	var view: WorldMapView = mp.map_view
	var icon := view.get_node_or_null("BlueprintCache")
	_check("bp cache: the map shows the blueprint badge, pointer-transparent", icon != null and icon.visible and icon.mouse_filter == Control.MOUSE_FILTER_IGNORE)
	view.select("")
	view._center_on(Vector2(int(n1.x), int(n1.y)))
	await wait(0.1)
	var sb: Button = view.get_node("Stop_" + at1)
	var tp := sb.get_global_rect().get_center()
	await _finger(0, tp, true)
	await wait(0.1)
	await _finger(0, tp, false)
	await wait(0.2)
	_check("bp cache: a finger tap on the cache stop selects it and the strip says what it is (%s)" % mp._dest_title.text, view.selected == at1
		and mp._dest_title.text == Loc.t("กล่องพิมพ์เขียว (สุ่ม)") and not mp.drive_btn.disabled)
	await shot("bp_cache_selected")
	var dp: Vector2 = mp.drive_btn.get_global_rect().get_center()
	await _finger(0, dp, true)
	await wait(0.1)
	await _finger(0, dp, false)
	await wait(0.2)
	_check("bp cache: a finger tap on Drive heads for the cache", WorldMap.driving() and str(WorldMap.trip().dest) == at1 and bool(Game.s.traveling))
	mp.close()
	await wait(0.3)
	get_tree().paused = true
	var drive := func(offline: bool):
		for guard in 150:
			Game.s.res.power = 1000.0
			Game._simulate(60.0, offline)
			if Expedition.at_site() != "":
				Expedition.skip_site()
			if not WorldMap.driving():
				break
	drive.call(false)
	var got: Array = WorldMap.cache_state().got
	var bps: Array = Meta.m().blueprints
	_check("bp cache: arriving grants one blueprint the account didn't own, from the pool (%s)" % ", ".join(got), str(WorldMap.world().at) == at1
		and got.size() == 1 and bps.size() == 1 and pool.has(str(got[0])) and Meta.has_blueprint(str(got[0])) and WorldMap.cache_at() == "")
	# driving through the cache stop on the way somewhere else picks it up too
	var via := ""
	var dest := ""
	for n in WorldMap.world().nodes:
		var rt := WorldMap.route(WorldMap.here(), str(n.id), 1)
		if not rt.is_empty() and (rt.ids as Array).size() >= 3:
			via = str(rt.ids[1])
			dest = str(n.id)
			break
	WorldMap.cache_state().at = via
	WorldMap.drive_to(dest)
	drive.call(false)
	_check("bp cache: passing through the cache stop picks it up (%s on the way to %s)" % [via, dest], via != "" and str(WorldMap.world().at) == dest
		and (WorldMap.cache_state().got as Array).size() == 2 and (Meta.m().blueprints as Array).size() == 2 and WorldMap.cache_at() == "")
	# offline: the catch-up grants it and the away summary says so
	var at3 := Dev.bpcache_spawn()
	_check("bp cache: GOD spawns one now", at3 != "" and WorldMap.cache_at() == at3)
	WorldMap.drive_to(at3)
	Game.s.traveling = true
	var said := [""]
	var cb := func(msg, _kind):
		if str(msg).contains(Loc.t("เก็บกล่องพิมพ์เขียวระหว่างทาง")):
			said[0] = str(msg)
	Game.toast.connect(cb)
	var receipt := Game._offline_progress(3600.0)
	Game.toast.disconnect(cb)
	if Features.on("offline_summary"):
		main.hud.offline_summary.report = receipt
		main.hud.offline_summary.refresh()
		said[0] = ", ".join(receipt.caches)
		_check("bp cache: welcome-back window names the collected cache", said[0] != "" and _find_text(main.hud.offline_summary, said[0]))
	_check("bp cache: offline arrival grants it and the away summary says so (%s)" % said[0], (Meta.m().blueprints as Array).size() == 3
		and said[0] != "" and WorldMap.cache_at() == "" and WorldMap.offline_caches.is_empty())
	# every eligible blueprint owned: a supply crate instead
	for bp in WorldMap.BP_WEIGHT:
		Meta.add_blueprint(bp)
	_check("bp cache: GOD lists the pool (empty = supply)", WorldMap.cache_pool().is_empty() and Dev.bpcache_pool().contains("กล่องเสบียง"))
	Game.s.res.scrap = 0.0          # a full store (earlier groups) would swallow the crate
	var scrap0 := float(Game.s.res.scrap)
	var at4 := Dev.bpcache_spawn()
	WorldMap.drive_to(at4)
	drive.call(false)
	_check("bp cache: all owned = a supply crate with scrap (+%d)" % int(float(Game.s.res.scrap) - scrap0), str((WorldMap.cache_state().got as Array).back()) == "supply"
		and float(Game.s.res.scrap) >= scrap0 + 79.0 and not Meta.has_blueprint("bp_train"))
	# the per-lap cap and the switch
	WorldMap.cache_state().n = 3
	WorldMap._cache_drive(100.0)
	_check("bp cache: at most 3 per lap", WorldMap.cache_at() == "")
	Dev.bpcache_clear()
	_check("bp cache: GOD clear resets the counters", int(WorldMap.cache_state().n) == 0 and WorldMap.cache_at() == "")
	Features.set_override("features", "map_blueprint_caches", false)
	WorldMap._cache_drive(100.0)
	view.rebuild()
	_check("bp cache: switch off = no cache, no badge, nothing counted", WorldMap.cache_at() == "" and int(WorldMap.cache_state().n) == 0
		and view.get_node_or_null("BlueprintCache") == null and float(WorldMap.cache_state().km) == 0.0)
	Features.set_override("features", "map_blueprint_caches", true)
	WorldMap.cache_state().at = at1
	Features.set_override("features", "map_blueprint_caches", false)
	_check("bp cache: switch off hides a saved cache (kept in the save)", WorldMap.cache_at() == "" and str(WorldMap.cache_state().at) == at1)
	get_tree().paused = false
	Features.set_override("features", "seeded_world_map", null)
	Features.set_override("features", "map_blueprint_caches", null)
	Features.set_override("features", "road_events", null)
	Game.s = snap
	get_window().size = win0
	view.rebuild()
	Game.travel_changed.emit()
	Game.dwellers_changed.emit()
	Game.resources_changed.emit()
	Game.biome_changed.emit(int(Game.s.biome), true)
	await wait(0.3)

## MV-515 (MV-500 phase 3): the world map screen inside the map window: off = the old list; on = the map with one
## touch target per stop, the vehicle marker on top and pointer-transparent, a destination strip with distance / time
## and Drive (disabled with the reason for a locked stop), selecting never drives, dragging pans without selecting,
## and the window stays inside a phone screen
func _world_screen_test() -> void:
	_no_events()
	if Game.active_event != "":
		Game.cancel_event()
		main.hud.event_popup.close()
	for k in main.hud.panels:
		if main.hud.panels[k].is_open:
			main.hud.panels[k].close()
	var snap: Dictionary = Game.s.duplicate(true)
	var win := get_window().size
	main.hud.open_panel("map")
	await wait(0.3)
	var mp = main.hud.panels.map
	_check("world screen: switch off = the old route list, no map", not Features.on("seeded_world_map") and not mp.map_view.visible)
	mp.close()
	Game.s.vault_level = 1
	# reopening during the 0.1 s close fade used to hide the new window (fixed in ModalPanel.close)
	Game.s.traveling = false
	Dev.world_screen("SCREEN-1")
	await wait(0.4)
	var view: WorldMapView = mp.map_view
	var w := WorldMap.world()
	_check("world screen: the map shows, one touch target per stop", mp.is_open and mp.visible and view.is_visible_in_tree() and view.find_children("Stop_*", "Button", false, false).size() == (w.nodes as Array).size())
	var mk: Control = view.get_node("VehicleMarker")
	_check("world screen: the vehicle marker sits on top and never takes a tap", mk.get_index() == view.get_child_count() - 1 and mk.mouse_filter == Control.MOUSE_FILTER_IGNORE)
	var target := ""
	for n in w.nodes:
		if n.has("site") and int(n.biome) == 0 and str(n.id) != WorldMap.here():
			target = str(n.id)
			break
	# a REAL tap on the stop (press, a few frames, release through the viewport), as a finger / mouse does
	var sb: Button = view.get_node("Stop_" + target)
	var tp := sb.get_global_rect().get_center()
	var hov_ok := false
	for pressed in [true, false]:
		var mb := InputEventMouseButton.new()
		mb.button_index = MOUSE_BUTTON_LEFT
		mb.pressed = pressed
		mb.position = tp
		mb.global_position = tp
		if pressed:
			var mm := InputEventMouseMotion.new()
			mm.position = tp
			mm.global_position = tp
			get_viewport().push_input(mm, true)
			await wait(0.05)
			var hov := get_viewport().gui_get_hovered_control()
			hov_ok = hov == sb
		get_viewport().push_input(mb, true)
		await wait(0.12)
	_check("world screen: a real tap on a stop selects it (selected '%s', wanted '%s', stop under the finger %s)" % [view.selected, target, hov_ok],
		view.selected == target and hov_ok)
	# the same with a finger (screen touch through Input, which turns it into the emulated mouse like a phone does)
	var target2 := ""
	for n in w.nodes:
		if int(n.biome) == 0 and str(n.id) != WorldMap.here() and str(n.id) != target:
			target2 = str(n.id)
			break
	view.select("")
	var sb2: Button = view.get_node("Stop_" + target2)
	var tp2 := sb2.get_global_rect().get_center()
	await _finger(0, tp2, true)
	await wait(0.1)
	await _finger(0, tp2, false)
	await wait(0.1)
	_check("world screen: a finger tap on a stop selects it (selected '%s', wanted '%s')" % [view.selected, target2], view.selected == target2)
	# MV-568: the map, the destination strip and the notes scroll as one list; a finger drag that starts on the map
	# scrolls the window (the 360 px map used to leave the notes a ~96 px sliver that a drag on the map never moved)
	var msc := view.get_parent().get_parent() as ScrollContainer
	var one_list: bool = msc != null and mp._list.get_parent() == view.get_parent() and mp._strip.get_parent() == view.get_parent()
	var touch_was := Input.emulate_touch_from_mouse
	Input.emulate_touch_from_mouse = true
	var scrolled := 0
	var diag := ""
	var filler := Control.new()            # what the notes hold depends on earlier checks: always leave room to scroll
	filler.custom_minimum_size = Vector2(0, 300)
	if one_list:
		mp._list.add_child(filler)
		msc.scroll_vertical = 0
		await wait(0.3)
		var mr := msc.get_global_rect().intersection(view.get_global_rect())
		var d0 := mr.get_center()
		var mm0 := InputEventMouseMotion.new()
		mm0.position = d0
		mm0.global_position = d0
		get_viewport().push_input(mm0, true)
		await wait(0.05)
		var hov := get_viewport().gui_get_hovered_control()
		diag = "under=%s range=%d tip=%s" % [hov.get_path() if hov else "none", int(msc.get_v_scroll_bar().max_value - msc.get_v_scroll_bar().page),
			main.hud.tip_card.visible]
		await _finger(41, d0, true)
		await _fingers_drag([41], [d0], [d0 - Vector2(0, 160)], 12)
		await _finger(41, d0 - Vector2(0, 160), false)
		await _scroll_settled(msc)
		scrolled = msc.scroll_vertical
		msc.scroll_vertical = 0
		mp._list.remove_child(filler)
		await wait(0.2)
	filler.free()
	Input.emulate_touch_from_mouse = touch_was
	_check("world screen: map + strip + notes are one list; a finger drag on the map scrolls it (%d px, %s)" % [scrolled, diag],
		one_list and view.mouse_filter == Control.MOUSE_FILTER_PASS and scrolled > 20)
	# MV-542 (Parames, Safari, a continued game): the map window was built before the save loaded, so it had no stop
	# buttons for the save's world (which arrives without world_changed): the map drew but no stop could be tapped
	var keep_world: Dictionary = Game.s.world
	mp.close()
	await wait(0.3)
	Game.s.erase("world")
	view.rebuild()
	var none_before := view.find_children("Stop_*", "Button", false, false).is_empty()
	Game.s["world"] = keep_world          # the save brings its world, no signal
	main.hud.open_panel("map")
	await wait(0.4)
	var n_btn := view.find_children("Stop_*", "Button", false, false).size()
	view.select("")
	var sb4: Button = view.get_node_or_null("Stop_" + target2)
	if sb4:
		var p4 := sb4.get_global_rect().get_center()
		await _finger(0, p4, true)
		await wait(0.1)
		await _finger(0, p4, false)
		await wait(0.2)
	_check("world screen: a continued save's world gets its stop buttons when the map opens, and a tap selects (%d buttons, before none %s, selected '%s')" % [n_btn, none_before, view.selected],
		none_before and n_btn == (keep_world.nodes as Array).size() and view.selected == target2)
	view.select(target)
	await wait(0.2)
	var rt := view.route()
	_check("world screen: selecting a stop shows it in the strip with distance and time (%s)" % mp._dest_info.text, not rt.is_empty()
		and mp._dest_title.text == view.label_of(target) and mp._dest_info.text.contains("กม.") and not mp.drive_btn.disabled)
	_check("world screen: selecting alone never drives", not WorldMap.driving() and not bool(Game.s.traveling))
	await shot("world_screen_selected")
	mp.drive_btn.pressed.emit()
	await wait(0.2)
	_check("world screen: Drive commits the trip and sets off", WorldMap.driving() and str(WorldMap.trip().dest) == target and bool(Game.s.traveling))
	var far := ""
	for n in w.nodes:
		if int(n.biome) == 5:
			far = str(n.id)
	view.select(far)
	await wait(0.2)
	_check("world screen: a locked stop can't be driven to and says why (%s)" % mp._dest_note.text, mp.drive_btn.disabled and mp._dest_note.text.contains("Lv."))
	await shot("world_screen_locked")
	# a narrow phone: the map pans by drag, a drag never selects, the window stays on screen
	get_window().size = Vector2i(320, 568)
	await wait(0.5)
	var sel0 := view.selected
	var pan0 := view.pan
	var down := InputEventMouseButton.new()
	down.button_index = MOUSE_BUTTON_LEFT
	down.pressed = true
	down.position = Vector2(view.size.x * 0.5, 20)
	view._gui_input(down)
	var mv := InputEventMouseMotion.new()
	mv.position = down.position + Vector2(-40, 0)
	view._gui_input(mv)
	var up := InputEventMouseButton.new()
	up.button_index = MOUSE_BUTTON_LEFT
	up.pressed = false
	up.position = mv.position
	view._gui_input(up)
	_check("world screen: on a narrow phone a drag pans the map and selects nothing (pan %s -> %s)" % [pan0, view.pan],
		view.size.x < WorldMapView.MAP.x and view.pan != pan0 and view.selected == sel0)
	var vr := get_viewport().get_visible_rect()
	_check("world screen: the map window stays inside a 320x568 screen", mp.visible and vr.encloses(mp.box.get_global_rect().grow(-1)))
	await shot("world_screen_narrow")
	# a finger on a phone-sized screen: tap a visible stop of the first region
	var tgt3 := ""
	for n in w.nodes:
		if int(n.biome) == 0 and str(n.id) != WorldMap.here():
			var r3: Rect2 = (view.get_node("Stop_" + str(n.id)) as Control).get_global_rect()
			if view.get_global_rect().grow(-2).encloses(r3):
				tgt3 = str(n.id)
				break
	view.select("")
	var p3: Vector2 = (view.get_node("Stop_" + tgt3) as Control).get_global_rect().get_center() if tgt3 != "" else Vector2.ZERO
	await _finger(0, p3, true)
	await wait(0.1)
	await _finger(0, p3, false)
	await wait(0.2)
	_check("world screen: a finger tap selects a stop on a narrow phone too (%s -> %s)" % [tgt3, view.selected], tgt3 != "" and view.selected == tgt3)
	get_window().size = win
	await wait(0.4)
	mp.close()
	Features.set_override("features", "seeded_world_map", null)
	Game.s = snap
	Game.travel_changed.emit()
	Game.rooms_changed.emit()
	Game.dwellers_changed.emit()
	Game.resources_changed.emit()
	await wait(0.3)



## MV-556: the clearer world map: calm terrain, region borders, seeded per-biome props that never cover a road, a stop,
## a region name or each other, name plates; density tune and the switch off (the MV-501 look) both work.
func _world_map_detail_test() -> void:
	_no_events()
	if Game.active_event != "":
		Game.cancel_event()
		main.hud.event_popup.close()
	for k in main.hud.panels:
		if main.hud.panels[k].is_open:
			main.hud.panels[k].close()
	var snap: Dictionary = Game.s.duplicate(true)
	Game.s.vault_level = 3
	Game.s.traveling = false
	_check("map detail: the switch ships on", bool((Features.layers.default.get("features", {}) as Dictionary).get("world_map_detail", false)) and Features.on("world_map_detail"))
	var missing := []
	for b in ["industrial", "desert", "forest", "swamp", "tundra", "metro"]:
		if not Atlas.regions.has("ui_map_terrain_" + b):
			missing.append("ui_map_terrain_" + b)
		for k in WorldMapView.PROPS.get(b, []):
			if not Atlas.regions.has("ui_map_prop_" + str(k)):
				missing.append("ui_map_prop_" + str(k))
	_check("map detail: every terrain tile and prop is in the atlas (%s)" % [missing], missing.is_empty())
	Dev.world_map_look(true, 0.7)
	await wait(0.4)
	var mp = main.hud.panels.map
	var view: WorldMapView = mp.map_view
	var w := WorldMap.world()
	var props: Array = view.props()
	var per := {}
	var bad := []
	var rects := []
	for pr in props:
		var rc := Rect2(pr[1], Atlas.tex(pr[0]).get_size())
		var ri := view.region_at(rc.position)
		var rid := str(w.regions[ri].id) if ri >= 0 else "?"
		per[rid] = int(per.get(rid, 0)) + 1
		if not str(pr[0]).begins_with("ui_map_prop_" + rid + "_"):
			bad.append("%s off its biome" % pr[0])
		for q in [rc.position, rc.end - Vector2.ONE, Vector2(rc.end.x - 1, rc.position.y), Vector2(rc.position.x, rc.end.y - 1)]:
			if view.region_at(q) != ri:
				bad.append("%s straddles a border" % pr[0])
				break
		var c := rc.get_center()
		var rad := maxf(rc.size.x, rc.size.y) * 0.5
		for e in w.edges:
			var a: Vector2 = view._mp(WorldMap.node(str(e.a)))
			var b: Vector2 = view._mp(WorldMap.node(str(e.c)))
			if Geometry2D.get_closest_point_to_segment(c, a, b).distance_to(c) < rad + WorldMapView.ROAD_CLEAR:
				bad.append("%s on road %s" % [pr[0], e.id])
		for n in w.nodes:
			if view._mp(n).distance_to(c) < rad + WorldMapView.STOP_CLEAR:
				bad.append("%s on stop %s" % [pr[0], n.id])
		for pl in view.plates():
			if pl.intersects(rc):
				bad.append("%s on a region name" % pr[0])
		for o in rects:
			if o.intersects(rc):
				bad.append("%s overlaps another prop" % pr[0])
		rects.append(rc)
	_check("map detail: props never sit on a road, a stop, a name, a border or each other (%s)" % [bad.slice(0, 4)], bad.is_empty())
	var thin := []
	for r in w.regions:
		if int(per.get(str(r.id), 0)) < 4:
			thin.append("%s %d" % [r.id, int(per.get(str(r.id), 0))])
	_check("map detail: every region gets its own props (%d total, %s; thin %s)" % [props.size(), per, thin], thin.is_empty())
	var again := props.duplicate(true)
	view._layout_key = ""
	_check("map detail: the scatter is a pure function of the world seed", view.props() == again)
	await shot("world_map_detail")
	Dev.world_map_look(true, 0.0)
	await wait(0.2)
	_check("map detail: density 0 = no props, borders and plates stay", view.props().is_empty() and view.plates().size() == (w.regions as Array).size())
	Dev.world_map_look(true, 1.0)
	await wait(0.2)
	_check("map detail: a denser tune scatters more (%d > %d)" % [view.props().size(), again.size()], view.props().size() > again.size())
	Dev.world_map_look(false)
	await wait(0.3)
	_check("map detail: switch off = the MV-501 tiles, no props", not Features.on("world_map_detail") and view.props().is_empty() and mp.is_open)
	await shot("world_map_detail_off")
	mp.close()
	Features.set_override("features", "world_map_detail", null)
	Features.set_override("tune", "world_map.props", null)
	Features.set_override("features", "seeded_world_map", null)
	Game.s = snap
	Game.travel_changed.emit()
	Game.rooms_changed.emit()
	Game.dwellers_changed.emit()
	Game.resources_changed.emit()
	await wait(0.3)


## MV-550: checkpoint progression at Common +0 and with weapons only, all biomes and repeat laps.
func _warlord_test() -> void:
	var saved_state := Game.s
	var saved_account := Account.a
	var saved_started := Game.started
	var saved_processing := Game.is_processing()
	var saved_layers := Features.layers.duplicate(true)
	var saved_settings := Settings.v.duplicate(true)
	var saved_flags := Dev.flags.duplicate(true)
	var saved_rng := []
	for generator in [Game.rng, Loot.rng, Combat.rng, Threat.rng]:
		saved_rng.append([generator, generator.seed, generator.state])
	var saved_runtime := []
	for entry in [[Combat, ["enemies", "heroes", "turret", "wave_active", "wave_is_boss", "wave_is_warlord", "spawn_queue", "gap_t", "wave_t", "warlord_cd", "_acc", "_next_id", "_kill_window", "_clock", "dps_meter", "_dmg_window", "sub", "sub_out", "tag_t"]],
		[Threat, ["phase", "phase_t", "raid_left", "_gap", "_roll_t", "_scav_t", "_blood", "_raid_kills", "_raid_time", "_raid_scrap", "_last_sign", "stats"]]]:
		var values := {}
		for key in entry[1]:
			var value: Variant = entry[0].get(key)
			values[key] = value.duplicate(true) if value is Array or value is Dictionary else value
		saved_runtime.append([entry[0], values])
	var disconnected := []
	for sig in Combat.get_signal_list():
		for connection in Combat.get_signal_connection_list(sig.name):
			if connection.callable.get_object() == main.combat_view:
				disconnected.append([sig.name, connection.callable])
				Combat.disconnect(sig.name, connection.callable)
	Game.set_process(false)
	Dev.flags = {}
	Features.layers.dev = {"features": {"road_events": false, "boss_intro": false, "hull_repair_v2": true, "warlord_progression": true}, "tune": {}}
	Features.layers.mode = {}
	Features.layers.remote = {}
	Settings.v["pacing"] = "classic"
	# Keep the old runtime's collections untouched while the fixture clears its own enemies.
	Combat.enemies = []
	Combat.heroes = []
	Combat.spawn_queue = []
	Combat.sub = {}
	Combat.sub_out = {}
	var bench = load("res://tools/warlord_bench.gd").new()
	var records := []
	for lap in [0, 1, 3]:
		for biome in Data.BIOMES.size():
			for profile in ["common", "weapons_only", "two_weapons"]:
				for seed_value in [550, 551, 552]:
					var result: Dictionary = bench.fight(biome, lap, profile, seed_value, true)
					records.append(result)
					_fold("warlord: armed %s clears every biome/lap/seed" % profile, result.killed and result.gate_open and result.falls == 0 and float(result.hero_min) >= 0.5 and float(result.hull_min) >= float(result.hull_max) * 0.9 and float(result.seconds) < 60.0, "biome%d lap%d seed%d" % [biome, lap, seed_value])
					if not result.killed or result.falls > 0 or float(result.hero_min) < 0.5 or float(result.hull_min) < float(result.hull_max) * 0.9 or float(result.seconds) >= 60.0: print("[warlord-failure] ", JSON.stringify(result))
			await wait(0.01)
	_fold_flush()
	for biome in Data.BIOMES.size():
		var old: Dictionary = bench.fight(biome, 0, "common", 550, false)
		var balanced: Dictionary = bench.fight(biome, 0, "common", 550, true)
		print("[warlord-compare] ", JSON.stringify({"legacy": old, "balanced": balanced}))
		var unarmed: Dictionary = bench.fight(biome, 0, "unarmed", 550, true)
		print("[warlord-unarmed] ", JSON.stringify(unarmed))
		if biome >= 2:
			_check("warlord: unarmed does not auto-clear biome%d" % biome, not unarmed.killed and not unarmed.gate_open)
		else:
			_check("warlord: forgiving early boss is much slower unarmed biome%d" % biome, float(unarmed.seconds) > float(balanced.seconds) * 2.0)
	# Stats rollback, source-specific caps, scoped summons and reward identity.
	for biome in Data.BIOMES.size():
		bench.prepare(biome, 0, "common", 550)
		var id: String = Combat.biome_id()
		var lvl := Combat.warlord_level()
		var mob: Dictionary = Combat.MOBS[Combat.BOSSES[id].base]
		Features.layers.dev.features.warlord_progression = false
		Combat._spawn({"boss": "warlord", "lvl": lvl})
		var original: Dictionary = Combat.enemies[-1]
		_check("warlord: legacy HP/damage restored for " + id, is_equal_approx(float(original.max), float(mob.hp) * pow(Combat.HP_GROWTH, lvl - 1) * 26.0) and is_equal_approx(float(original.dmg), float(mob.dmg) * pow(Combat.DMG_GROWTH, lvl - 1) * 3.2))
		Features.layers.dev.features.warlord_progression = true
		Combat._spawn({"boss": "warlord", "lvl": lvl})
		var boss: Dictionary = Combat.enemies[-1]
		_check("warlord: reward level retained and gear growth used for " + id, int(boss.lvl) == lvl and is_equal_approx(float(boss.max), float(mob.hp) * pow(Loot.ILVL_GROWTH, Combat.biome_base_level() - 1) * 6.0))
		Game.s.gear = []
		Combat._on_kill(boss)
		_check("warlord: three Rare+ drops retain reward item level for " + id, Loot.stash().size() == 3 and Loot.stash().all(func(it): return int(it.rar) >= 2 and int(it.ilvl) == lvl))
	for q in [{"mob": "scorpion", "lvl": 49, "no_mutate": true}, {"mob": "scorpion", "lvl": 49, "no_mutate": true, "elite": true}, {"boss": "boss", "boss_id": "bloat_king", "lvl": 49}]:
		bench.prepare(1, 0, "common", 550)
		Features.layers.dev.features.warlord_progression = false
		Combat._spawn(q)
		var old: Dictionary = Combat.enemies[-1]
		var old_hit := Combat.van_hit_damage(old, 1000.0, true)
		Features.layers.dev.features.warlord_progression = true
		Combat._spawn(q)
		var unchanged: Dictionary = Combat.enemies[-1]
		_check("warlord: ordinary, elite and roaming rules unaffected " + str(q), old.max == unchanged.max and old.dmg == unchanged.dmg and is_equal_approx(old_hit, Combat.van_hit_damage(unchanged, 1000.0, true)))
	bench.prepare(2, 0, "weapons_only", 550)
	Features.layers.dev.features.warlord_progression = true
	Combat._spawn({"boss": "warlord", "lvl": Combat.warlord_level()})
	var parent: Dictionary = Combat.enemies[-1]
	parent.mech_t = 0.0
	Combat._tick_mechanics(0.1)
	_check("warlord: actual summon queue inherits checkpoint tag", Combat.spawn_queue.size() == 2 and Combat.spawn_queue.all(func(q): return bool(q.get("warlord_add", false))))
	Combat._spawn(Combat.spawn_queue[0])
	var add: Dictionary = Combat.enemies[-1]
	var add_base: Dictionary = Combat.MOBS[add.mob]
	_check("warlord: summons use gear growth and ordinary reward type", Combat.warlord_balanced(add) and not add.boss and not add.warlord and is_equal_approx(float(add.max), float(add_base.hp) * pow(Loot.ILVL_GROWTH, maxi(1, int(add.lvl) - Combat.WARLORD_OFFSET) - 1)))
	for source in [parent, add]:
		var h: Dictionary = Combat.heroes[1]
		h.hp = h.max
		h.alive = true
		h.st.dodge = 0.0
		Combat._damage_hero(1, 1.0e20, source)
		_check("warlord: boss and add cannot burst more than 2% hero HP", is_equal_approx(float(h.max) - float(h.hp), float(h.max) * 0.02))
		_check("warlord: boss and add cannot burst more than 1% hull", is_equal_approx(Combat.van_hit_damage(source, 1.0e20, true), Game.hull_max() * 0.01))
	Features.layers.dev.tune["warlord.hero_hit_cap"] = 0.01
	Combat.heroes[1].hp = Combat.heroes[1].max
	Combat._damage_hero(1, 1.0e20, parent)
	_check("warlord: hero cap follows remote tuning", is_equal_approx(float(Combat.heroes[1].max) - float(Combat.heroes[1].hp), float(Combat.heroes[1].max) * 0.01))
	Features.layers.dev.tune.erase("warlord.hero_hit_cap")
	Combat.heroes[1].hp = Combat.heroes[1].max
	Combat._damage_hero(1, 1.0e20, {})
	_check("warlord: an unrelated attacker is not granted checkpoint protection", not Combat.heroes[1].alive)
	Features.layers.dev.tune["warlord.hp"] = 3.0
	Combat._spawn({"boss": "warlord", "lvl": Combat.warlord_level()})
	_check("warlord: HP multiplier follows remote tuning", is_equal_approx(float(Combat.enemies[-1].max), float(parent.max) * 0.5))
	Features.layers.dev.tune.erase("warlord.hp")
	var output := FileAccess.open(out_dir + "/warlord-bench.json", FileAccess.WRITE)
	output.store_string(JSON.stringify(records, "\t"))
	output.close()
	Combat._clear_enemies()
	Game.s = saved_state
	Account.a = saved_account
	Game.started = saved_started
	Settings.v = saved_settings
	Dev.flags = saved_flags
	Features.layers = saved_layers
	for entry in saved_runtime:
		for key in entry[1]:
			entry[0].set(key, entry[1][key])
	for entry in saved_rng:
		entry[0].seed = entry[1]
		entry[0].state = entry[2]
	for connection in disconnected:
		Combat.connect(connection[0], connection[1])
	Features.changed.emit()
	Combat.heroes_changed.emit()
	Combat.wave_changed.emit()
	Threat.phase_changed.emit(Threat.phase)
	Game.set_process(saved_processing)
	_warlord_checks_completed = true

## MV-547: deterministic inventory fixtures; real taps prove the selected person's callback survives refresh.
func _auto_item(base_id: String, uid: int, ilvl: int = 1) -> Dictionary:
	return {"uid": uid, "base": base_id, "slot": Loot.BASES[base_id].slot, "rar": 0, "ilvl": ilvl, "plus": 0, "aff": [], "lock": false}


## MV-552: the item detail's stat table (switch off = the old text list), the +/- against the equipped weapon, what
## a swap loses, the equipped item's own view, the GOD demo, and a phone-size shot of both
func _gear_detail_test() -> void:
	var saved_state := Game.s
	var saved_layers := Features.layers.duplicate(true)
	var saved_size := get_window().size
	Settings.v.tips = false
	main.hud.tip_card.hide()
	var saved_processing := [Game.is_processing(), Combat.is_processing()]
	Game.set_process(false)
	Combat.set_process(false)
	Game.s = saved_state.duplicate(true)
	Features.layers.dev = {"features": {"gear_detail_v2": false}, "tune": {}}
	Features.layers.remote = {}
	Features.layers.mode = {}
	get_window().size = Vector2i(780, 1688)
	await wait(0.3)
	var d: Dictionary = Game.s.dwellers[0]
	var held := _auto_item("pipe_pistol", 9950, 5)
	held.rar = 1
	held.aff = [{"k": "crit", "v": 2.0}, {"k": "lifesteal", "v": 1.5}]
	d.gear = {"weapon": held}
	var rifle := _auto_item("hunting_rifle", 9951, 8)
	rifle.rar = 3
	rifle.plus = 2
	rifle.aff = [{"k": "dmg", "v": 6.0}, {"k": "crit", "v": 3.0}, {"k": "xp", "v": 5.0}]
	Game.s.gear = [rifle]
	var loot: LootPanel = main.hud.panels.inventory
	main.hud.open_panel("inventory")
	loot.open_pick("weapon", int(d.id))
	loot.detail_uid = 9951
	loot.refresh()
	await wait(0.25)
	_check("gear detail: switch off keeps the old text list", loot.find_child("StatTable", true, false) == null and loot.find_child("CompareBar", true, false) == null)
	await shot("gear_detail_old")
	Features.layers.dev.features.gear_detail_v2 = true
	loot.refresh()
	await wait(0.25)
	_check("gear detail: switch on shows the stat table and the compare strip", loot.find_child("StatTable", true, false) != null and loot.find_child("CompareBar", true, false) != null)
	var text := _gear_detail_text(loot)
	_check("gear detail: table shows the range gain over the pistol", text.contains("+80"))
	_check("gear detail: table shows the power change against the equipped weapon", text.contains("%+.0f%%" % loot._power_pct(rifle, held)))
	_check("gear detail: table lists the affix a swap would lose", text.contains("ดูดเลือด"))
	await shot("gear_detail_table")
	var rows := loot._stat_rows(rifle, held)
	var lost_ls := rows.filter(func(r): return r.key == "lifesteal")
	_check("gear detail: an affix only the equipped item has is a red loss", lost_ls.size() == 1 and lost_ls[0].lost and loot._diff_color(lost_ls[0]) == UIKit.C_RED)
	var crit := rows.filter(func(r): return r.key == "crit" and r.affix)
	_check("gear detail: a shared affix compares the enhanced values", crit.size() == 1 and absf(float(crit[0].diff) - (3.0 * 1.1 - 2.0)) < 0.001)
	_check("gear detail: rows without a compare target have no +/- text", loot._stat_rows(rifle, {}).all(func(r): return loot._diff_text(r) == ""))
	# equipped view: no compare strip
	loot.detail_uid = -1
	loot.detail_equipped = {"item": held, "did": int(d.id)}
	loot.refresh()
	_check("gear detail: the equipped item's own view has no compare strip", loot.find_child("CompareBar", true, false) == null and loot.find_child("StatTable", true, false) != null)
	main.hud.open_panel("god")
	var god: Node = main.hud.panels.god
	god.tab = "icons"
	god.refresh()
	_check("gear detail: GOD UI tab has the demo", god.find_child("GearDetailDemo", true, false) != null)
	god.close()
	Dev.gear_detail_demo()
	_check("gear detail: GOD demo opens a weapon next to the equipped one", loot.is_open and loot.pick_slot == "weapon" and loot.detail_uid >= 0 and loot.find_child("StatTable", true, false) != null)
	loot.close()
	await wait(0.2)
	Game.s = saved_state
	Features.layers = saved_layers
	get_window().size = saved_size
	Game.set_process(saved_processing[0])
	Combat.set_process(saved_processing[1])
	Features.changed.emit()
	_gear_detail_checks_completed = true


func _gear_detail_text(n: Node) -> String:
	var out := ""
	if n is Label:
		out += (n as Label).text + "
"
	for c in n.get_children():
		out += _gear_detail_text(c)
	return out


## MV-554: select mode in the stash grid ticks several items, the sticky bar totals them, one confirmation salvages
## exactly the ticked unlocked items (not later drops), locked gear can't be ticked, and the GOD demo opens it
func _multi_salvage_test() -> void:
	var saved_state := Game.s
	var saved_layers := Features.layers.duplicate(true)
	var saved_size := get_window().size
	Settings.v.tips = false
	main.hud.tip_card.hide()
	var saved_processing := [Game.is_processing(), Combat.is_processing()]
	Game.set_process(false)
	Combat.set_process(false)
	Game.s = saved_state.duplicate(true)
	Features.layers.dev = {"features": {"multi_salvage": false, "confirm_actions": true}, "tune": {}}
	Features.layers.remote = {}
	Features.layers.mode = {}
	get_window().size = Vector2i(780, 1688)
	await wait(0.3)
	var items: Array = []
	for i in 6:
		var it := _auto_item(["pipe_pistol", "pipe_wrench", "hunting_rifle"][i % 3], 9960 + i, 3 + i)
		it.rar = i % 3
		items.append(it)
	items[5].lock = true
	Game.s.gear = items.duplicate()
	Game.s.items["components"] = 0
	var loot: LootPanel = main.hud.panels.inventory
	var dialog: ConfirmPanel = main.hud.confirmation
	main.hud.open_panel("inventory")
	loot.tab = "gear"
	loot.filter = "all"
	loot.refresh()
	_check("multi salvage: switch off has no select button", loot.find_child("MultiSalvageToggle", true, false) == null)
	Features.layers.dev.features.multi_salvage = true
	loot.refresh()
	var toggle := loot.find_child("MultiSalvageToggle", true, false) as Button
	_check("multi salvage: switch on adds the select button to the stash grid", toggle != null and not loot._footer.visible)
	toggle.pressed.emit()
	_check("multi salvage: select mode shows the bar with nothing ticked", loot.salvage_pick and loot._footer.visible and (loot.find_child("MultiSalvageGo", true, false) as Button).disabled)
	# tap three real tiles; tapping one twice unticks it
	for uid in [9960, 9961, 9962, 9961, 9963]:
		var tile := _ms_tile(loot, uid)
		if tile:
			tile.pressed.emit()
	_check("multi salvage: tapping tiles ticks them instead of opening the item", loot.detail_uid < 0 and loot.salvage_sel.size() == 3 and loot.salvage_sel.has(9960) and not loot.salvage_sel.has(9961))
	_check("multi salvage: ticked tiles carry the red mark", _ms_marks(loot) == 3)
	_check("multi salvage: a locked tile can't be ticked", _ms_tile(loot, 9965) != null and _ms_tile(loot, 9965).disabled)
	var want := loot._salvage_total([items[0], items[2], items[3]])
	var total_label := loot.find_child("SalvageTotal", true, false) as Label
	_check("multi salvage: the bar counts the ticked items and what they give", total_label != null and total_label.text.contains("3") and total_label.text.contains(str(want.components)) and total_label.text.contains(str(want.scrap)))
	await wait(0.8)      # let the window finish opening before the shot
	await shot("multi_salvage_select")
	(loot.find_child("MultiSalvageGo", true, false) as Button).pressed.emit()
	_check("multi salvage: salvage asks once and names the count", dialog.is_open and dialog.confirm_button.text.contains("3") and Loot.stash().size() == 6)
	await shot("multi_salvage_confirm")
	dialog.cancel_button.pressed.emit()
	_check("multi salvage: cancelling keeps every item and the ticks", Loot.stash().size() == 6 and loot.salvage_sel.size() == 3)
	(loot.find_child("MultiSalvageGo", true, false) as Button).pressed.emit()
	var later := _auto_item("pipe_pistol", 9970, 1)
	Game.s.gear.append(later)
	dialog.confirm_button.pressed.emit()
	var left: Array = []
	for it in Loot.stash():
		left.append(int(it.uid))
	left.sort()
	_check("multi salvage: confirming salvages only the ticked items (%s)" % str(left), left == [9961, 9964, 9965, 9970])
	_check("multi salvage: the ticked items pay their components", int(Game.s.items.get("components", 0)) == int(want.components))
	_check("multi salvage: select mode stays on with the ticks cleared", loot.salvage_pick and loot.salvage_sel.is_empty())
	(loot.find_child("SalvageSelectAll", true, false) as Button).pressed.emit()
	_check("multi salvage: select all takes every unlocked item shown", loot.salvage_sel.size() == 3 and not loot.salvage_sel.has(9965))
	loot.filter = "weapon"
	loot.salvage_sel = {}
	loot.refresh()
	(loot.find_child("SalvageClear", true, false) as Button).pressed.emit()
	_check("multi salvage: clear empties the ticks", loot.salvage_sel.is_empty())
	loot.filter = "all"
	(loot._tabs.get_child(1) as Button).pressed.emit()
	_check("multi salvage: switching tab leaves select mode and hides the bar", not loot.salvage_pick and not loot._footer.visible)
	loot.close()
	main.hud.open_panel("god")
	var god: Node = main.hud.panels.god
	god.tab = "icons"
	god.refresh()
	_check("multi salvage: GOD UI tab has the demo", god.find_child("MultiSalvageDemo", true, false) != null)
	god.close()
	Game.s.gear = []
	Dev.multi_salvage_demo()
	await wait(0.2)
	_check("multi salvage: GOD demo opens select mode with items ticked", loot.is_open and loot.salvage_pick and loot.salvage_sel.size() == 3 and loot._footer.visible and Loot.stash().size() == 8)
	loot.close()
	await wait(0.2)
	Game.s = saved_state
	Features.layers = saved_layers
	get_window().size = saved_size
	Game.set_process(saved_processing[0])
	Combat.set_process(saved_processing[1])
	Features.changed.emit()
	_multi_salvage_checks_completed = true


## the stash grid tile of item uid (gear tiles in the grid are built in stash-sort order, so match by the uid bound
## to the tile's press through LootPanel's grid order)
func _ms_tile(loot: LootPanel, uid: int) -> Button:
	var grid: GridContainer = null
	for g in loot.find_children("*", "GridContainer", true, false):
		grid = g
	if grid == null:
		return null
	var shown := loot._filtered_stash()
	shown.sort_custom(func(a, b):
		if int(a.rar) != int(b.rar):
			return int(a.rar) > int(b.rar)
		return Loot.power_score(a) > Loot.power_score(b))
	for i in shown.size():
		if int(shown[i].uid) == uid and i < grid.get_child_count():
			return grid.get_child(i) as Button
	return null


func _ms_marks(loot: LootPanel) -> int:
	return loot.find_children("PickedMark", "", true, false).size()


## MV-727: its squad layout uses the roof deck reserve (switch room_squad off for this group)
func _individual_auto_equip_test() -> void:
	Dev.feature_set("room_squad", false)
	await _individual_auto_equip_test_body()
	Dev.feature_set("room_squad", null)


func _individual_auto_equip_test_body() -> void:
	var saved_state := Game.s
	var saved_layers := Features.layers.duplicate(true)
	var saved_settings := Settings.v.duplicate(true)
	var saved_size := get_window().size
	var saved_combat := [Combat.heroes, Combat.sub, Combat.sub_out, Combat.tag_t, Combat.rng.seed, Combat.rng.state]
	Combat.sub = {}
	Combat.sub_out = {}
	Settings.v.tips = false
	main.hud.tip_card.hide()
	var saved_processing := [Game.is_processing(), Combat.is_processing()]
	Game.set_process(false)
	Combat.set_process(false)
	Game.s = saved_state.duplicate(true)
	Features.layers.dev = {"features": {"individual_auto_equip": true, "english": true, "room_squad": false}, "tune": {}}
	Features.layers.remote = {}
	Features.layers.mode = {}
	var d: Dictionary = Game.s.dwellers[0]
	var other: Dictionary = Game.s.dwellers[1]
	var did := int(d.id)
	Game.s.squad = [did, -1, -1]
	Game.s.deck = -1
	d.gear = {}
	other.gear = {"weapon": _auto_item("hunting_rifle", 9900, 100)}
	var untouched_other := other.duplicate(true)
	var untouched_van: Dictionary = Game.s.van_gear.duplicate(true)
	var untouched_resources: Dictionary = Game.s.res.duplicate(true)
	var untouched_rooms: Array = Game.s.rooms.duplicate(true)
	var assignment := int(d.room)
	var bases := ["pipe_pistol", "leather_jacket", "hard_hat", "work_boots", "targeting_chip", "school_bag"]
	var returned := []
	var selected := []
	Game.s.gear = []
	for i in bases.size():
		var old := _auto_item(bases[i], 100 + i)
		var best := _auto_item(bases[i], 200 + i, 20)
		old.lock = true
		d.gear[old.slot] = old
		Game.s.gear.append(best)
		returned.append(old.duplicate(true))
		selected.append(int(best.uid))
	Game.s.gear.append(_auto_item("mg_turret", 300, 100))
	_check("individual gear: replaces all six slots", Loot.auto_equip_dweller(did) == 6)
	for i in bases.size():
		var equipped := Loot.equipped_on(d, Loot.HERO_SLOTS[i])
		_check("individual gear: correct best item in " + Loot.HERO_SLOTS[i], int(equipped.uid) == selected[i])
		_check("individual gear: old item and lock flag returned " + Loot.HERO_SLOTS[i], Loot.stash().has(returned[i]))
	_check("individual gear: no inventory duplication or loss", Loot.stash().size() == 7)
	_check("individual gear: no other crew, vehicle, room or resource changes", other == untouched_other and Game.s.van_gear == untouched_van and Game.s.res == untouched_resources and Game.s.rooms == untouched_rooms and int(d.room) == assignment and Game.s.squad == [did, -1, -1])
	var tie := Loot.equipped_on(d, "weapon").duplicate(true)
	tie.uid = 400
	Game.s.gear.append(tie)
	_check("individual gear: ties and downgrades leave equipment in place", Loot.auto_equip_dweller(did) == 0 and int(d.gear.weapon.uid) == 200)
	_check("individual gear: nonexistent survivor is a no-op", Loot.auto_equip_dweller(-999) == 0)
	# Same two weapons: gunner prefers range, bruiser prefers melee, ordinary crew use neutral score.
	for role in [0, 1, -1]:
		Game.s.squad = [-1, did, -1] if role == 1 else ([did, -1, -1] if role == 0 else [-1, -1, -1])
		d.gear = {}
		Game.s.gear = [_auto_item("pipe_pistol", 501), _auto_item("pipe_wrench", 502)]
		_check("individual gear: role %d equips once" % role, Loot.auto_equip_dweller(did) == 1)
		_check("individual gear: role %d chooses the expected weapon" % role, int(d.gear.weapon.uid) == (501 if role == 0 else 502))
	# Reloaded ids are floats; the role must still resolve to bruiser.
	Game.s.squad = [-1, did, -1]
	d.gear = {}
	Game.s.gear = [_auto_item("pipe_pistol", 601), _auto_item("pipe_wrench", 602)]
	Game.s = JSON.parse_string(JSON.stringify(Game.s))
	d = Game.dweller_by_id(did)
	_check("individual gear: JSON roundtrip retains role and uid matching", Loot.auto_equip_dweller(did) == 1 and int(d.gear.weapon.uid) == 602)
	Game.s.gear = []
	_check("individual gear: empty stash is a no-op", Loot.auto_equip_dweller(did) == 0)
	Features.layers.dev.features.individual_auto_equip = false
	d.gear = {}
	Game.s.gear = [_auto_item("pipe_wrench", 701)]
	var disabled_snapshot := Game.s.duplicate(true)
	_check("individual gear: switch disables model action", Loot.auto_equip_dweller(did) == 0 and Game.s == disabled_snapshot)
	main.hud.auto_equip_dweller(did)
	_check("individual gear: switch disables HUD action", Game.s == disabled_snapshot)
	_check("individual gear: whole-team AUTO still works with new switch off", Loot.auto_equip_squad() == 1 and int(d.gear.weapon.uid) == 701)
	var crew: DwellersPanel = main.hud.panels.dwellers
	var squad: SquadPanel = main.hud.panels.squad
	main.hud.open_panel("dwellers")
	crew.manage(did)
	_check("individual gear: switch hides Crew button", crew.find_child("AutoEquipDweller%d" % did, true, false) == null)
	crew.close()
	Features.layers.dev.features.individual_auto_equip = true
	Game.s.squad = [did, -1, -1]
	Game.s.mods.roof_deck = 1
	Game.s.deck = int(other.id)
	Game.dweller_by_id(int(other.id)).room = -1     # MV-727: a new game seats this one in the gunner room; the deck reserve rests off duty
	for language in ["th", "en"]:
		Settings.v.lang = language
		Loc.apply()
		for window_size in [Vector2i(360, 780), Vector2i(1280, 720)]:
			get_window().size = window_size
			await wait(0.3)
			for key in ["dwellers", "squad"]:
				d.gear = {}
				Game.s.gear = [_auto_item("pipe_pistol", 800)]
				main.hud.open_panel(key)
				if key == "dwellers": crew.manage(did)
				else:
					squad.tab = "squad"
					squad.choosing = -1
					squad.refresh()
				await wait(0.3)
				var panel: ModalPanel = main.hud.panels[key]
				var button := panel.find_child("AutoEquipDweller%d" % did, true, false) as Button
				_check("individual gear: %s/%s/%s button exists" % [key, language, window_size], button != null)
				if button:
					var ancestor := button.get_parent()
					while ancestor and not ancestor is ScrollContainer:
						ancestor = ancestor.get_parent()
					(ancestor as ScrollContainer).ensure_control_visible(button)
					await wait(0.2)
					_check("individual gear: button fits %s/%s/%s" % [key, language, window_size], button.size.x >= button.get_minimum_size().x and panel.box.size.x <= main.hud.get_viewport_rect().size.x)
					var ev := InputEventMouseButton.new()
					ev.button_index = MOUSE_BUTTON_LEFT
					ev.position = button.get_global_rect().get_center()
					ev.global_position = ev.position
					ev.pressed = true
					get_viewport().push_input(ev, true)
					await wait(0.1)
					ev.pressed = false
					get_viewport().push_input(ev, true)
					await wait(0.2)
					_check("individual gear: tap equips selected survivor %s/%s/%s" % [key, language, window_size], int(d.get("gear", {}).get("weapon", {}).get("uid", -1)) == 800)
					_check("individual gear: person stays selected after refresh", key != "dwellers" or crew.managing == did)
					if key == "squad":
						var reserve := squad.find_child("AutoEquipDweller%d" % int(other.id), true, false) as Button
						_check("individual gear: occupied reserve has its own action", reserve != null)
						if reserve:
							other = Game.dweller_by_id(int(other.id))
							other.gear = {}
							Game.s.gear = [_auto_item("pipe_wrench", 801)]
							reserve.pressed.emit()
							_check("individual gear: reserve targets reserve only", int(other.gear.weapon.uid) == 801 and int(d.gear.weapon.uid) == 800)
				await shot("individual_%s_%s_%dx%d" % [key, language, window_size.x, window_size.y])
				panel.close()
	# Restore test fixture state before other full-suite groups run.
	Game.s = saved_state
	Features.layers = saved_layers
	Settings.v = saved_settings
	Loc.apply()
	get_window().size = saved_size
	Game.set_process(saved_processing[0])
	Combat.set_process(saved_processing[1])
	Features.changed.emit()
	Combat.heroes = saved_combat[0]
	Combat.sub = saved_combat[1]
	Combat.sub_out = saved_combat[2]
	Combat.tag_t = saved_combat[3]
	Combat.rng.seed = saved_combat[4]
	Combat.rng.state = saved_combat[5]
	Combat.heroes_changed.emit()
	_individual_auto_equip_checks_completed = true


## MV-561: "จัดคนอัตโนมัติ" puts the best role stat in each unlocked slot and skips crew who can't join
func _squad_auto_pick_test() -> void:
	var saved_state := Game.s
	var saved_layers := Features.layers.duplicate(true)
	var saved_settings := Settings.v.duplicate(true)
	var saved_size := get_window().size
	var saved_combat := [Combat.heroes, Combat.sub, Combat.sub_out, Combat.tag_t]
	var saved_processing := [Game.is_processing(), Combat.is_processing()]
	Game.set_process(false)
	Combat.set_process(false)
	Combat.sub = {}
	Combat.sub_out = {}
	Settings.v.tips = false
	main.hud.tip_card.hide()
	Game.s = saved_state.duplicate(true)
	Features.layers.dev = {"features": {"squad_auto_pick": true, "roof_deck": true, "morale_v2": true, "english": true}, "tune": {}}
	Features.layers.remote = {}
	Features.layers.mode = {}
	var base: Dictionary = Game.s.dwellers[0].duplicate(true)
	# id, str, agi, int, what keeps them out
	var spec := [[9101, 9, 2, 2, ""], [9102, 3, 9, 2, ""], [9103, 2, 3, 9, ""], [9104, 15, 15, 15, "away"],
		[9105, 14, 1, 1, "sick"], [9106, 1, 14, 1, "hurt"], [9107, 1, 1, 14, "deck"], [9108, 13, 13, 1, "broken"], [9109, 4, 4, 4, ""]]
	var crew := []
	for c in spec:
		var d := base.duplicate(true)
		d.id = c[0]
		d.name = "T%d" % c[0]
		d.str = c[1]
		d.agi = c[2]
		d.int = c[3]
		d.lvl = 1
		d.room = -1
		d.away_until = 1.0e12 if c[4] == "away" else 0.0
		d.infection = 40.0 if c[4] == "sick" else 0.0
		d.max_hp = 100.0
		d.hp = 5.0 if c[4] == "hurt" else 100.0
		d.mood = Crew.MOOD_BROKEN if c[4] == "broken" else ""
		d.gear = {}
		crew.append(d)
	Game.s.dwellers = crew
	Game.s.mods.roof_deck = 1
	Game.s.deck = 9107
	Game.s.squad = [-1, -1, -1]
	Game.s.vault_level = 1
	var ids := func() -> Array: return [int(Game.s.squad[0]), int(Game.s.squad[1]), int(Game.s.squad[2])]
	_check("squad auto pick: vault Lv1 has two slots", Combat.slots_unlocked() == 2)
	_check("squad auto pick: fills only the unlocked slots", Combat.auto_pick_squad() == 2 and ids.call() == [9102, 9101, -1])
	Game.s.vault_level = 10
	_check("squad auto pick: medic slot gets the best INT", Combat.auto_pick_squad() == 1 and ids.call() == [9102, 9101, 9103])
	for skip in [9104, 9105, 9106, 9107, 9108]:
		_check("squad auto pick: busy %d skipped" % skip, not ids.call().has(skip))
	_check("squad auto pick: roof reserve kept", int(Game.s.deck) == 9107)
	_check("squad auto pick: a second press changes nothing", Combat.auto_pick_squad() == 0)
	# the weakest fit sitting in a slot is swapped out, ex-members go back to idle
	Game.set_squad(1, 9109)
	_check("squad auto pick: weaker member replaced", Combat.auto_pick_squad() == 1 and ids.call() == [9102, 9101, 9103] and int(Game.dweller_by_id(9109).room) == -1)
	# one survivor good at two roles: the mix with the highest total wins, not slot order
	Game.dweller_by_id(9109).agi = 10
	Game.dweller_by_id(9109).str = 20
	Combat.auto_pick_squad()
	_check("squad auto pick: best total over slot order", ids.call() == [9102, 9109, 9103])
	Game.dweller_by_id(9109).str = 4
	Game.dweller_by_id(9109).agi = 4
	# fewer free survivors than slots: the free ones still get the slot they fit best
	Game.s.squad = [-1, -1, -1]
	Game.s.dwellers = [Game.dweller_by_id(9101), Game.dweller_by_id(9105)]
	Combat.auto_pick_squad()
	_check("squad auto pick: one free survivor takes one slot", ids.call() == [-1, 9101, -1])
	# the UI part waits real frames, where a broken survivor can recover: leave them out
	Game.s.dwellers = crew.filter(func(d): return int(d.id) != 9108)
	var squad: SquadPanel = main.hud.panels.squad
	for language in ["th", "en"]:
		Settings.v.lang = language
		Loc.apply()
		for window_size in [Vector2i(360, 780), Vector2i(1280, 720)]:
			get_window().size = window_size
			Game.s.squad = [-1, 9109, -1]
			main.hud.open_panel("squad")
			squad.tab = "squad"
			squad.choosing = -1
			squad.refresh()
			await wait(0.3)
			var tag := "%s/%dx%d" % [language, window_size.x, window_size.y]
			var button := squad.find_child("AutoPickSquad", true, false) as Button
			_check("squad auto pick: button shown %s" % tag, button != null)
			_check("squad auto pick: old AUTO hidden %s" % tag, _visible_button(squad, "AUTO") == null)
			if button:
				_check("squad auto pick: label %s" % tag, button.text == ("จัดคนอัตโนมัติ" if language == "th" else "Auto-assign crew"))
				var vp: Rect2 = main.hud.get_viewport_rect()
				_check("squad auto pick: button fits %s" % tag, button.size.x >= button.get_minimum_size().x and button.get_global_rect().end.x <= vp.size.x and squad.box.size.x <= vp.size.x)
				var scroll := button.get_parent()
				while scroll and not scroll is ScrollContainer:
					scroll = scroll.get_parent()
				(scroll as ScrollContainer).ensure_control_visible(button)
				await wait(0.2)
				var ev := InputEventMouseButton.new()
				ev.button_index = MOUSE_BUTTON_LEFT
				ev.position = button.get_global_rect().get_center()
				ev.global_position = ev.position
				ev.pressed = true
				get_viewport().push_input(ev, true)
				await wait(0.1)
				ev.pressed = false
				get_viewport().push_input(ev, true)
				await wait(0.3)
				_check("squad auto pick: tap fills the squad %s" % tag, ids.call() == [9102, 9101, 9103])
			await shot("squad_auto_pick_%s_%dx%d" % [language, window_size.x, window_size.y])
			squad.close()
	Settings.v.lang = "th"
	Loc.apply()
	get_window().size = Vector2i(360, 780)
	# switch off: the model does nothing and the window shows the old whole-team gear AUTO again
	Features.layers.dev.features.squad_auto_pick = false
	Features.changed.emit()
	Game.s.squad = [-1, 9109, -1]
	_check("squad auto pick: switch off is a no-op", Combat.auto_pick_squad() == 0 and ids.call() == [-1, 9109, -1])
	main.hud.open_panel("squad")
	squad.tab = "squad"
	squad.refresh()
	await wait(0.3)
	_check("squad auto pick: switch off hides the new button", squad.find_child("AutoPickSquad", true, false) == null)
	var old_auto := _visible_button(squad, "AUTO")
	_check("squad auto pick: switch off brings back AUTO", old_auto != null)
	if old_auto:
		Game.dweller_by_id(9109).gear = {}
		Game.s.gear = [_auto_item("pipe_pistol", 961, 20)]
		old_auto.pressed.emit()
		_check("squad auto pick: old AUTO still equips gear", int(Game.dweller_by_id(9109).get("gear", {}).get("weapon", {}).get("uid", -1)) == 961 and ids.call() == [-1, 9109, -1])
	await shot("squad_auto_pick_off")
	squad.close()
	Game.s = saved_state
	Features.layers = saved_layers
	Settings.v = saved_settings
	Loc.apply()
	get_window().size = saved_size
	Game.set_process(saved_processing[0])
	Combat.set_process(saved_processing[1])
	Features.changed.emit()
	Combat.heroes = saved_combat[0]
	Combat.sub = saved_combat[1]
	Combat.sub_out = saved_combat[2]
	Combat.tag_t = saved_combat[3]
	Game.dwellers_changed.emit()
	Game.squad_changed.emit()
	_squad_auto_pick_checks_completed = true


func _visible_button(root: Node, text: String) -> Button:
	for b in root.find_children("*", "Button", true, false):
		if (b as Button).text == text and (b as Button).is_visible_in_tree():
			return b
	return null



## MV-553: progression requirements, safe outcomes, exact odds and real popup presentation.
func _event_progression_test() -> void:
	var saved_size := get_window().size
	var saved_event := Game.active_event
	var saved_closeup := Game.closeup_slot
	var saved_state := Game.s
	var saved_account := Account.a
	var saved_started := Game.started
	var saved_processing := Game.is_processing()
	var saved_layers := Features.layers.duplicate(true)
	var saved_settings := Settings.v.duplicate(true)
	var saved_flags := Dev.flags.duplicate(true)
	var saved_rng := []
	for generator in [Game.rng, Loot.rng, Combat.rng, Threat.rng]:
		saved_rng.append([generator, generator.seed, generator.state])
	var saved_runtime := []
	for entry in [[Combat, ["enemies", "heroes", "turret", "wave_active", "wave_is_boss", "wave_is_warlord", "spawn_queue", "gap_t", "wave_t", "warlord_cd", "_acc", "_next_id", "_kill_window", "_clock", "dps_meter", "_dmg_window", "sub", "sub_out", "tag_t"]],
		[Threat, ["phase", "phase_t", "raid_left", "_gap", "_roll_t", "_scav_t", "_blood", "_raid_kills", "_raid_time", "_raid_scrap", "_last_sign", "stats"]]]:
		var values := {}
		for key in entry[1]:
			var value: Variant = entry[0].get(key)
			values[key] = value.duplicate(true) if value is Array or value is Dictionary else value
		saved_runtime.append([entry[0], values])
	var disconnected := []
	for sig in Combat.get_signal_list():
		for connection in Combat.get_signal_connection_list(sig.name):
			if connection.callable.get_object() == main.combat_view:
				disconnected.append([sig.name, connection.callable])
				Combat.disconnect(sig.name, connection.callable)
	Game.set_process(false)
	Dev.flags = {}
	Features.layers.dev = {"features": {"road_events": false, "boss_intro": false, "hull_repair_v2": true, "warlord_progression": true, "event_progression": true, "event_timer": false, "english": true, "raids": false}, "tune": {}}
	Features.layers.mode = {}
	Features.layers.remote = {}
	Settings.v["pacing"] = "classic"
	# Keep the old runtime's collections untouched while the fixture clears its own enemies.
	Combat.enemies = []
	Combat.heroes = []
	Combat.spawn_queue = []
	Combat.sub = {}
	Combat.sub_out = {}
	var bench = load("res://tools/warlord_bench.gd").new()
	var minimum_chance := 1.0
	var armed_wins := 0
	var fights := 0
	var fight_ids := []
	var checks := []
	for id in Data.EVENTS:
		for ch in Data.EVENTS[id].choices:
			if ch.action == "fight": fight_ids.append(str(id))
			if ch.action == "check": checks.append([id, ch])
	for lap in [0, 1, 3]:
		for biome in Data.BIOMES.size():
			for id in fight_ids:
				for seed_value in [553, 554, 555]:
					bench.prepare(biome, lap, "two_weapons", seed_value)
					Game.started = false # exercise real resolution without writing fixture saves
					Game.s.vault_level = 6
					Game.s.hull = Game.hull_max()
					Game.s.items.ammo = 0
					Game.rng.seed = seed_value
					var defenders := Game.auto_defenders()
					var team_power := Game.armory_bonus()
					for did in defenders: team_power += Game.dweller_power(Game.dweller_by_id(int(did)))
					minimum_chance = minf(minimum_chance, clampf((1.25 - Game.event_fight_need(id) / team_power) / 0.5, 0.0, 1.0))
					var before := float(Game.s.hull)
					var outcome := Game.resolve_event(id, _qte_index(id, "fight"), defenders)
					fights += 1
					if outcome.ok: armed_wins += 1
					_fold("event progression: ordinary armed team wins %s" % id, outcome.ok and float(Game.s.hull) >= before * 0.88 and defenders.all(func(did): return float(Game.dweller_by_id(int(did)).hp) >= 5.0), "biome%d lap%d seed%d" % [biome, lap, seed_value])
			# A healthy ordinary unarmed team cannot trivialise advanced roadblocks.
			if biome >= 1 or lap > 0:
				bench.prepare(biome, lap, "unarmed", 553)
				Game.started = false
				Game.s.items.ammo = 0
				Game.s.hull = Game.hull_max()
				var hull := float(Game.s.hull)
				var failed := Game.resolve_event("raiders", _qte_index("raiders", "fight"), Game.auto_defenders())
				_fold("event progression: weak team loses safely", not failed.ok and float(Game.s.hull) >= hull * 0.88 and float(Game.s.hull) < hull, "biome%d lap%d" % [biome, lap])
			await wait(0.01)
	_fold_flush()
	print("[event-progression] ", JSON.stringify({"armed_wins": armed_wins, "fights": fights, "minimum_win_chance": minimum_chance}))
	_check("event progression: ordinary two-person teams retain at least 85% win chance", minimum_chance >= 0.85)
	# Exercise every real risky choice, not just the cap helpers, with frail unarmed crews late in a run.
	Features.layers.dev.features.flee_guard = false
	for id in Data.EVENTS:
		for choice_idx in Data.EVENTS[id].choices.size():
			var choice: Dictionary = Data.EVENTS[id].choices[choice_idx]
			if str(choice.action) not in ["fight", "flee", "ram", "push", "loot", "check"]: continue
			for seed_value in [553, 554, 555]:
				bench.prepare(5, 3, "unarmed", seed_value)
				Game.started = false
				Game.s.items.ammo = 0
				Game.s.hull = Game.hull_max()
				for survivor in Game.s.dwellers:
					survivor.str = 1
					survivor.agi = 1
					survivor.int = 1
					survivor.hp = survivor.max_hp
				Game.rng.seed = seed_value
				var before_hull := float(Game.s.hull)
				Game.resolve_event(id, choice_idx, Game.auto_defenders())
				var crew_safe: bool = Game.s.dwellers.all(func(survivor): return float(survivor.hp) >= float(survivor.max_hp) * 0.7 - 0.001 and float(survivor.rads) <= 20.0)
				_check("event progression: bounded actual %s/%s/%d" % [id, choice.action, seed_value], float(Game.s.hull) >= before_hull * 0.88 - 0.001 and float(Game.s.hull) <= before_hull and crew_safe)
	Features.layers.dev.features.erase("flee_guard")
	# Difficulty follows durable progress; previewing / selecting / equipping cannot move the goalpost.
	bench.prepare(0, 0, "two_weapons", 553)
	Game.started = false
	Game.s.vault_level = 1
	var early := Game.event_fight_need("raiders")
	Game.s.vault_level = 6
	var frame := Game.event_fight_need("raiders")
	Game.s.biome = 1
	var desert := Game.event_fight_need("raiders")
	Game.s.lap = 1
	var lap_need := Game.event_fight_need("raiders")
	_check("event progression: frame, biome and lap each raise fight requirement", early < frame and frame < desert and desert < lap_need)
	var rng_state := Game.rng.state
	for d in Game.s.dwellers:
		d.gear = {}
		d.hp = 5.0
	_check("event progression: gear/health/selection do not scale the requirement", Game.event_fight_need("raiders") == lap_need and Game.rng.state == rng_state)
	# Check targets, exact d10 odds and the actual result share one stat actor and one DC.
	for entry in checks:
		for biome in [0, 5]:
			for lap in [0, 3]:
				for seed_value in [553, 554, 555]:
					bench.prepare(biome, lap, "common", seed_value)
					Game.started = false
					var ch: Dictionary = entry[1]
					var stat: String = ch.stat
					for d in Game.s.dwellers: d[stat] = 10
					var actor := Game.event_check_actor(ch)
					var dc := Game.event_check_dc(ch)
					var successes := 0
					for roll_value in range(1, 11):
						if roll_value + int(actor[stat]) >= dc: successes += 1
					_fold("event progression: displayed check odds exact %s" % entry[0], Game.event_check_chance(ch) == successes * 10 and dc <= int(ch.dc) + 9, "biome%d lap%d seed%d" % [biome, lap, seed_value])
					var probe := RandomNumberGenerator.new()
					probe.seed = seed_value
					var expected := probe.randi_range(1, 10) + int(actor[stat]) >= dc
					Game.rng.seed = seed_value
					var outcome := Game.resolve_event(entry[0], _qte_index(entry[0], "check"), [])
					_fold("event progression: check resolution uses displayed target %s" % entry[0], outcome.ok == expected, "biome%d lap%d seed%d" % [biome, lap, seed_value])
	_fold_flush()
	bench.prepare(5, 3, "common", 553)
	Game.started = false
	var ch: Dictionary = Data.EVENTS.bunker.choices[0]
	for d in Game.s.dwellers: d.int = 4
	var low_chance := Game.event_check_chance(ch)
	Game.s.dwellers[0].int = 20
	_check("event progression: a specialist still improves success chance", Game.event_check_chance(ch) > low_chance and Game.event_check_chance(ch) == 100)
	Game.s.dwellers[0].away_until = 1.0e20
	_check("event progression: away specialists do not contribute", Game.event_check_chance(ch) == low_chance)
	# Risk ceilings apply to all event hull/crew damage, even after many laps; costs/items stay stable.
	Game.s.lap = 20
	Game.s.hull = Game.hull_max()
	var d: Dictionary = Game.s.dwellers[1]
	_check("event progression: late risk is bounded and nonnegative", Game.event_risk_scale() == 2.5 and is_equal_approx(Game.event_hull_loss(1.0e20), Game.hull_max() * 0.12) and is_equal_approx(Game.event_injury(d, 1.0e20), float(d.max_hp) * 0.3) and Game.event_hull_loss(-10.0) == 0.0)
	var base_cost: Dictionary = Data.EVENTS.trader.choices[0].cost.duplicate(true)
	var reward := Game._scale_reward({"scrap": 10, "components": 3, "_gear": 1})
	_check("event progression: rewards increase resources without multiplying item/gear counts", int(reward.scrap) > 10 and reward.components == 3 and reward._gear == 1 and Data.EVENTS.trader.choices[0].cost == base_cost)
	Features.layers.dev.tune["events.check_cap"] = 2.0
	_check("event progression: check ceiling is remotely tunable", Game.event_check_dc(ch) == int(ch.dc) + 5)
	Features.layers.dev.tune.erase("events.check_cap")
	Features.layers.dev.tune["events.hull_cap"] = 0.05
	_check("event progression: hull ceiling follows remote tuning", is_equal_approx(Game.event_hull_loss(1.0e20), Game.hull_max() * 0.05))
	Features.layers.dev.tune.erase("events.hull_cap")
	Features.layers.dev.features.event_progression = false
	_check("event progression: switch restores legacy fight and stat formulas", Game.event_fight_need("raiders") == 8.0 + Game.event_danger("raiders") * 6.0 and Game.event_check_dc(ch) == int(ch.dc) + 3 + int(Game.s.lap) * 2 and Game.event_hull_loss(999.0) == 999.0 and Game.event_injury(d, 999.0) == 999.0)
	var legacy := Game._scale_reward({"scrap": 10})
	_check("event progression: switch restores original resource reward formula", int(legacy.scrap) == int(10.0 * (1.0 + 0.35 * (Game.danger_level() - 1))))
	# Real popup controls at phone / desktop sizes in both languages, with progression on and off.
	Features.layers.dev.features.event_progression = true
	bench.prepare(1, 0, "two_weapons", 553)
	Game.started = false
	Settings.v.tips = false
	main.hud.tip_card.hide()
	var ep: EventPopup = main.hud.event_popup
	for language in ["th", "en"]:
		Settings.v.lang = language
		Loc.apply()
		for window_size in [Vector2i(360, 780), Vector2i(1280, 720)]:
			get_window().size = window_size
			await wait(0.2)
			ep.show_event("bunker")
			await wait(0.2)
			var source := Loc.t("ทดสอบ %s · เป้าหมาย %d · โอกาสสำเร็จ %d%%") % ["INT", Game.event_check_dc(ch), Game.event_check_chance(ch)]
			_check("event progression: popup shows exact check odds %s/%s" % [language, window_size], _find_text(ep, source))
			_check("event progression: popup fits viewport %s/%s" % [language, window_size], ep.box.size.x <= main.hud.get_viewport_rect().size.x)
			await shot("event_progression_check_%s_%dx%d" % [language, window_size.x, window_size.y])
			ep.close()
			ep.show_event("raiders")
			ep._choice = _qte_index("raiders", "fight")
			ep._selected = Game.auto_defenders()
			ep.refresh()
			await wait(0.2)
			var power := Game.armory_bonus()
			for did in ep._selected: power += Game.dweller_power(Game.dweller_by_id(int(did)))
			var line := Loc.t("พลังทีม %.0f vs อันตราย ~%.0f (ห้องอาวุธ +%.0f)") % [power, Game.event_fight_need("raiders"), Game.armory_bonus()]
			_check("event progression: defender screen shares fight requirement %s/%s" % [language, window_size], _find_text(ep, line))
			await shot("event_progression_fight_%s_%dx%d" % [language, window_size.x, window_size.y])
			ep.close()
	Features.layers.dev.features.event_progression = false
	ep.show_event("bunker")
	_check("event progression: switch hides new check subtitle", not _find_text(ep, "Success chance"))
	ep.close()
	Game.active_event = ""
	Combat._clear_enemies()
	Game.s = saved_state
	Account.a = saved_account
	Game.active_event = saved_event
	Game.closeup_slot = saved_closeup
	get_window().size = saved_size
	Game.started = saved_started
	Settings.v = saved_settings
	Dev.flags = saved_flags
	Features.layers = saved_layers
	Loc.apply()
	for entry in saved_runtime:
		for key in entry[1]:
			entry[0].set(key, entry[1][key])
	for entry in saved_rng:
		entry[0].seed = entry[1]
		entry[0].state = entry[2]
	for connection in disconnected:
		Combat.connect(connection[0], connection[1])
	Features.changed.emit()
	Combat.heroes_changed.emit()
	Combat.wave_changed.emit()
	Threat.phase_changed.emit(Threat.phase)
	Game.set_process(saved_processing)
	_event_progression_checks_completed = true


## MV-559: whole-roster transfer must retain invested progress, including JSON float IDs and every worn slot.
func _nextgen_crew_fixture(count: int) -> void:
	Game._acc_world = 0.0
	Game._acc_crew = 0.0
	Account.a = {}
	Game.s = {}
	Game.setup_default_state()
	Account.attach(Game.s)
	Game.s.dwellers.clear()
	Game.s.next_id = 101
	Game.s.tier = "train"
	while Game.s.rooms.size() < 12:
		Game.s.rooms.append({"type": "empty", "level": 1, "job": {}, "build": {}})
	Game.s.rooms[10].type = "medical"
	Game.s.vault_level = 6
	Game.s.res.scrap = 1200.0
	Game.s.items.components = 80
	Game.s.meta = {"gen": 3, "legacy": 40, "perks": {"veterans": 2, "training": 2, "efficient": 1}, "blueprints": ["bp_bus"], "best_km": 40.0}
	Account.collect(Game.s)
	for i in count:
		var d := Game._add_dweller({"name": "MV559 Crew %02d" % i, "lore": "crew-%d" % i, "variant": "dw_army_brown", "lvl": 12 + i, "str": 7, "int": 5, "agi": 6, "role": "builder"})
		d.xp = 17.5 + i
		d.skills = {"c1": 2, "s1": 1, "p1": 2}
		d.traits = ["mechanic", "tough"]
		d.custom_progress = {"medal": i}
		d.room = [Data.CAB_SLOT, 1, 2, 10][i % 4]
		d.away_until = 1000.0 if i % 3 == 0 else 0.0
		d["talk_t"] = 12.0
		d["mood_room"] = 10
		for slot in Loot.HERO_SLOTS:
			var item := Loot.roll_item(slot, 9, 2)
			item.plus = 3
			item.lock = true
			d.gear[slot] = item
	Game.s.gear = []
	for i in (Loot.STASH_CAP if count == 24 else 3):
		var item := Loot.roll_item("weapon", 4, 0)
		item.plus = 2
		item.lock = false # auto-salvage would consume these: transfer must bypass it
		Game.s.gear.append(item)
	for slot in Loot.VAN_SLOTS:
		Game.s.van_gear[slot] = Loot.roll_item(slot, 12, 2, "diesel_electric" if slot == "engine" else "")
	Game.s.mods = {"spike_ram": 2, "armor_plates": 1}
	Game.s.solar = {"panels": 3, "battery": 2, "tracking": true, "dirt": 0.2}
	Game.s.combat.auto_salvage = 5
	Game.s.next_id = 1 # even old/stale counters must not collide after transfer
	Game.s.next_uid = 1
	if count >= 5:
		Game.s.squad = [int(Game.s.dwellers[count - 1].id), int(Game.s.dwellers[count - 2].id), -1]
	else:
		Game.s.squad = [-1, -1, -1]
	Game.s.exp = {"site": "market", "ids": [101], "start": 1.0}
	Game.s.memorial.append({"name": "Already lost", "lvl": 4, "cause": "test", "km": 0.0})
	Game.active_event = ""
	Game.started = false
	_no_events()


func _nextgen_crew_test() -> void:
	var saved_state := Game.s
	var saved_account := Account.a
	var saved_started := Game.started
	var saved_processing := Game.is_processing()
	var saved_event := Game.active_event
	var saved_size := get_window().size
	var saved_settings := Settings.v.duplicate(true)
	var saved_layers := Features.layers.duplicate(true)
	var saved_flags := Dev.flags.duplicate(true)
	Game.set_process(false)
	Features.set_override("features", "nextgen_all_crew", true)
	Features.set_override("features", "english", true)
	Features.set_override("features", "confirm_actions", true)
	for count in [1, 5, 12, 24]:
		for forced in [false, true]:
			var ctx := "%d/%s" % [count, forced]
			_nextgen_crew_fixture(count)
			Game.s["wrecked"] = forced
			var old := Game.s
			var previous: Dictionary = Game.s.duplicate(true)
			Crew._deserters.append(Game.s.dwellers[0])
			Meta.next_generation([101.0, 101.0, -999.0], "van")
			_fold("nextgen crew: all people once, no extra volunteers", Game.s.dwellers.size() == count and Game.tier() == "van" and Meta.generation() == 4, ctx)
			_fold("nextgen crew: old roster data is untouched", old.dwellers == previous.dwellers, ctx)
			_fold("nextgen crew: vehicle jobs/route reset but shared account stays", Game.s.exp.is_empty() and int(Game.s.vault_level) == 1 and int(Game.s.biome) == 0 and int(Game.s.lap) == 0 and Game.s.memorial.size() == 1 and Meta.has_blueprint("bp_bus"), ctx)
			_fold("nextgen crew: existing resource carry rules", is_equal_approx(float(Game.s.res.scrap), 450.0) and int(Game.s.items.components) == 40, ctx)
			_fold("nextgen crew: obsolete research refunded once", int(Meta.m().legacy) == 76 and Meta.retired_research_refund() == 0 and Meta.refund_retired_research() == 0 and Meta.perk("efficient") == 1, ctx)
			_fold("nextgen crew: obsolete research cannot be bought", not Meta.can_buy("veterans", 9999) and not Meta.can_buy("training", 9999), ctx)
			var uids := {}
			for i in count:
				var d: Dictionary = Game.s.dwellers[i]
				var before: Dictionary = previous.dwellers[i]
				var same := int(d.id) == int(before.id)
				for key in ["name", "lore", "variant", "lvl", "xp", "str", "int", "agi", "skills", "traits", "role", "gear", "custom_progress"]:
					same = same and d[key] == before[key]
				_fold("nextgen crew: everyone keeps identity and full invested progress", same, "%s %s" % [ctx, d.name])
				_fold("nextgen crew: everyone returns from old duties safely", not Game.is_away(d) and not Crew.busy(d) and not d.has("mood_room") and (int(d.room) in [-1, Data.CAB_SLOT, 1, 2]), "%s %s" % [ctx, d.name])
				for slot in Loot.HERO_SLOTS:
					var uid := int(d.gear[slot].uid)
					_fold("nextgen crew: every worn item identity is unique", not uids.has(uid), "%s %s %s" % [ctx, d.name, slot])
					uids[uid] = true
			var gear_copy := true
			for i in previous.gear.size():
				gear_copy = gear_copy and Game.s.gear[i] == previous.gear[i]
			_fold("nextgen crew: all stash equipment and oversized engine retained", gear_copy and Game.s.gear.size() == previous.gear.size() + 1 and Game.s.gear[-1] == previous.van_gear.engine and Loot.van_equipped("engine").is_empty(), ctx)
			_fold("nextgen crew: vehicle gear identities retained without a free turret", Game.s.van_gear.turret == previous.van_gear.turret and Game.s.van_gear.plating == previous.van_gear.plating and Game.s.van_gear.spikes == previous.van_gear.spikes, ctx)
			_fold("nextgen crew: garage mods and solar equipment retained, new hull full", Game.s.mods == previous.mods and Game.s.solar == previous.solar and is_equal_approx(float(Game.s.hull), Game.hull_max()), ctx)
			var moved_items: Array = (Game.s.gear as Array).duplicate()
			moved_items.append_array((Game.s.van_gear as Dictionary).values())
			for item in moved_items:
				if item is Dictionary:
					var uid := int(item.uid)
					_fold("nextgen crew: every stash/vehicle UID unique and allocator safe", not uids.has(uid) and int(Game.s.next_uid) > uid, "%s uid %d" % [ctx, uid])
					uids[uid] = true
			if count == 24:
				_fold("nextgen crew: full stash never auto-salvages during transfer", Game.s.gear.size() == Loot.STASH_CAP + 1, ctx)

			_fold("nextgen crew: next survivor ID does not collide", int(Game.s.next_id) > int(Game.s.dwellers[count - 1].id), ctx)
			_fold("nextgen crew: pending old departure queue cleared", Crew._deserters.is_empty(), ctx)
			if count > Data.BASE_POP_CAP:
				_fold("nextgen crew: everyone transfers above the smaller vehicle bed cap", Game.s.dwellers.size() > Game.pop_cap(), ctx)
			if count >= 5:
				_fold("nextgen crew: defender assignments preserved by ID", Game.s.squad == previous.squad, ctx)
			# Serialization makes integer IDs floats. A second real transfer must keep the same crew and gear.
			var unpacked := Account.unwrap(JSON.parse_string(JSON.stringify(Account.envelope(Game.s))))
			Account.a = unpacked.account
			Game.s = unpacked.main
			Account.attach(Game.s)
			Meta.next_generation([], "van")
			_fold("nextgen crew: save round trip and repeat transfer keep everyone once", Game.s.dwellers.size() == count and int(Game.s.dwellers[0].id) == 101 and int(Game.s.dwellers[0].lvl) == 12 and int(Game.s.dwellers[0].skills.c1) == 2 and Game.s.dwellers[0].gear.size() == Loot.HERO_SLOTS.size() and Game.s.gear.size() == previous.gear.size() + 1 and int(Game.s.van_gear.turret.uid) == int(previous.van_gear.turret.uid), ctx)
			_fold("nextgen crew: save/repeat cannot refund again", int(Meta.m().legacy) == 76, ctx)
			Game.s.dwellers[0].gear.weapon.plus = 8
			_fold("nextgen crew: gear/skills are deep copies", int(old.dwellers[0].gear.weapon.plus) == 3, ctx)
	_fold_flush()
	_nextgen_crew_fixture(5)
	Meta.m().perks["tier_train"] = 1
	var fitted_engine: Dictionary = Game.s.van_gear.engine.duplicate(true)
	Meta.next_generation([], "train")
	_check("nextgen crew: fitting engine stays installed on larger vehicle", Game.s.van_gear.engine == fitted_engine and EngineBay.fits(Loot.van_equipped("engine")))
	Game.s.gear[0].plus = 7
	_check("nextgen crew: equipment still usable after transfer", Loot.equip_from_stash(int(Game.s.gear[0].uid), Game.s.dwellers[0]))
	_nextgen_crew_fixture(0)
	Meta.next_generation([], "van")
	_check("nextgen crew: empty wreck recovery still receives volunteers", Game.s.dwellers.size() == 3 and Game.room_workers(Data.CAB_SLOT).size() == 1 and Game.s.gear.size() == 4)
	# Refund only the paid ranks; opening research repeatedly or loading cannot mint points.
	for ranks in [[0, 0, 0], [1, 0, 6], [1, 1, 12], [2, 1, 24], [2, 2, 36]]:
		_nextgen_crew_fixture(5)
		Meta.m().perks.veterans = ranks[0]
		Meta.m().perks.training = ranks[1]
		_check("nextgen crew: exact research refund %s" % str(ranks), Meta.refund_retired_research() == ranks[2] and Meta.refund_retired_research() == 0 and int(Meta.m().legacy) == 40 + int(ranks[2]))
	_nextgen_crew_fixture(12)
	var panel: NextGenPanel = main.hud.panels.nextgen
	var dialog: ConfirmPanel = main.hud.confirmation
	for language in ["th", "en"]:
		Settings.set_value("lang", language)
		for size in [Vector2i(360, 780), Vector2i(1280, 720)]:
			get_window().size = size
			panel.open_retire(false)
			panel.step = "crew"
			panel.refresh()
			await wait(0.15)
			_check("nextgen crew: all-crew review %s/%s" % [language, size], panel.carry.size() == 12 and panel.title_lbl.text.contains("CREW 12"))
			await shot("nextgen_all_crew_%s_%dx%d" % [language, size.x, size.y])
			var current := Game.s
			panel._request_next_generation()
			await wait(0.1)
			_check("nextgen crew: confirmation and cancel retain all people", dialog.is_open and is_same(Game.s, current) and dialog.box.get_global_rect().encloses(dialog.confirm_button.get_global_rect()))
			await shot("nextgen_all_confirm_%s_%dx%d" % [language, size.x, size.y])
			dialog.close()
			panel.close()
	panel.open_retire(false)
	panel.step = "crew"
	panel.refresh()
	panel._request_next_generation()
	var gen := Meta.generation()
	Game._add_dweller({"name": "Joined during prompt", "lvl": 2})
	dialog.confirm_button.pressed.emit()
	_check("nextgen crew: changed live roster invalidates stale confirmation", Meta.generation() == gen and Game.s.dwellers.size() == 13)
	dialog.close()
	panel.close()
	# The final fractional simulation tick belongs to the old crew, not the new vehicle.
	_nextgen_crew_fixture(5)
	var tick_old := Game.s
	Game._acc_crew = 0.1
	Meta.next_generation([], "van")
	_check("nextgen crew: pending old simulation finishes before capturing XP", is_equal_approx(float(Game.s.dwellers[0].xp), float(tick_old.dwellers[0].xp)) and is_zero_approx(Game._acc_crew))
	_nextgen_crew_fixture(5)
	panel.open_retire(false)
	panel.step = "summary"
	panel.refresh()
	for button in panel.find_children("*", "Button", true, false):
		if button.text == Loc.t("ถัดไป: งานวิจัย"):
			button.pressed.emit()
			break
	_check("nextgen crew: entering research refunds paid ranks through UI", panel.step == "perks" and panel.refunded == 36 and Meta.perk("veterans") == 0 and Meta.perk("training") == 0)
	panel.step = "crew"
	panel.refresh()
	panel._request_next_generation()
	dialog.confirm_button.pressed.emit()
	_check("nextgen crew: confirmed UI transfers full team and closes review", Meta.generation() == 4 and Game.s.dwellers.size() == 5 and not panel.is_open and Game.s.dwellers[0].gear.size() == 6)
	# Rollback still has its original paid-cap/level and weapon-only future-transfer behavior.
	Features.set_override("features", "nextgen_all_crew", false)
	_nextgen_crew_fixture(5)
	_check("nextgen crew: rollback restores old research and no refund", Meta.carry_slots() == 4 and is_equal_approx(Meta.carry_level_keep(), 0.9) and Meta.refund_retired_research() == 0)
	Meta.next_generation([101.0], "van")
	_check("nextgen crew: rollback transfers only chosen crew plus volunteers", Game.s.dwellers.size() == 4 and int(Game.s.dwellers[3].lvl) == 11 and Game.s.dwellers[3].gear.size() == 1 and Game.s.dwellers[3].skills.is_empty() and Game.s.gear.is_empty() and Game.s.mods.is_empty())
	Dev.nextgen_crew_preview(true)
	_check("nextgen crew: GOD preview enables whole team", Meta.all_crew_on())
	Dev.nextgen_crew_preview(false)
	_check("nextgen crew: GOD preview restores old rules", not Meta.all_crew_on())
	Game.s = saved_state
	Account.a = saved_account
	Game.active_event = saved_event
	Game.started = saved_started
	get_window().size = saved_size
	Settings.v = saved_settings
	Features.layers = saved_layers
	Dev.flags = saved_flags
	Loc.apply()
	Game.game_started.emit()
	Game._emit_all(true)
	Game.set_process(saved_processing)
	_nextgen_crew_checks_completed = true


## MV-694 icons v2: every ic_* has a 32 px ic2_*, IconTex keeps 16x16 layout, mood icons, switch off = old set, GOD toggle
func _icons_v2_test() -> void:
	var was := Features.on("icons_v2")
	Dev.icons_v2(true)
	var ids: Array[String] = []
	for key in Atlas.regions:
		if str(key).begins_with("ic_"):
			ids.append(str(key).trim_prefix("ic_"))
	var all_v2 := true
	var sizes_ok := true
	for id in ids:
		var r: Array = Atlas.regions.get("ic2_" + id, [])
		all_v2 = all_v2 and r.size() == 4 and int(r[2]) == 32 and int(r[3]) == 32
		var t := Atlas.icon(id)
		sizes_ok = sizes_ok and t is IconTex and t.get_width() == 16 and t.get_height() == 16 and (t as IconTex).inner.get_width() == 32
	_check("icons v2: every ic_* (%d) has a 32x32 ic2_* redraw" % ids.size(), all_v2)
	_check("icons v2: Atlas.icon wraps it in IconTex reporting 16x16", sizes_ok)
	_check("icons v2: neutral + stressed + broken mood icons exist", Atlas.regions.has("ic2_neutral") and Atlas.regions.has("ic2_stressed") and Atlas.regions.has("ic2_broken"))
	var mood_ok := Atlas.mood_icon(80.0) == Atlas.icon("happy") and Atlas.mood_icon(60.0) == Atlas.icon("neutral") and Atlas.mood_icon(40.0) == Atlas.icon("sad") \
		and Atlas.mood_icon(25.0) == Atlas.icon("stressed") and Atlas.mood_icon(5.0) == Atlas.icon("broken") \
		and Atlas.mood_icon(60.0, "depressed") == Atlas.icon("stressed") and Atlas.mood_icon(60.0, "broken") == Atlas.icon("broken")
	_check("icons v2: mood icon follows happiness and morale stage", mood_ok)
	var b := UIKit.button("x", "green", "food")
	_check("icons v2: button icon keeps the 16 px slot", b.icon is IconTex and b.icon.get_width() == 16)
	b.free()
	Dev.icons_v2(false)
	_check("icons v2: switch off = old 16 px AtlasTexture", Atlas.icon("food") is AtlasTexture and Atlas.icon("food").get_width() == 16)
	_check("icons v2: switch off = neutral falls back to happy, stressed / broken to sad", Atlas.icon("neutral") == Atlas.icon("happy") and Atlas.mood_icon(60.0) == Atlas.icon("happy") and Atlas.icon("stressed") == Atlas.icon("sad") and Atlas.mood_icon(5.0) == Atlas.icon("sad"))
	Dev.icons_v2(was)


## MV-767: gear sets v1 (switch gear_sets) + the 64 px Vault hatch item frame (switch gear_frame64)
func _gear_sets_test() -> void:
	var saved_state := Game.s
	var saved_layers := Features.layers.duplicate(true)
	var saved_processing := [Game.is_processing(), Combat.is_processing()]
	Game.set_process(false)
	Combat.set_process(false)
	Game.s = saved_state.duplicate(true)
	Features.layers.dev = {"features": {"gear_sets": true, "gear_frame64": true, "gear_frame_simple": true}, "tune": {}}
	Features.layers.remote = {}
	Features.layers.mode = {}
	# --- data: 5 sets x 4 pieces, bases + icons
	for sid in GearSets.ORDER:
		var slots: Array = GearSets.SETS[sid].slots
		_fold("gear sets: every set has 4 pieces in 4 different hero slots", slots.size() == 4 and slots.all(func(x): return Loot.HERO_SLOTS.has(x)) and slots.duplicate().filter(func(x): return slots.count(x) == 1).size() == 4, sid)
		_fold("gear sets: every set has 3 bonus lines (2 / 3 / 4 pieces)", (GearSets.SETS[sid].bonus as Array).size() == 3, sid)
		for slot in slots:
			var bid := GearSets.base_id(sid, slot)
			var b: Dictionary = Loot.BASES.get(bid, {})
			_fold("gear sets: every piece is a Loot base of its slot and set", str(b.get("slot", "")) == slot and str(b.get("set", "")) == sid, bid)
			var t := GearSets.icon(sid + "_" + slot)
			_fold("gear sets: every piece has its 32 px icon (IconTex 16 slot)", t is IconTex and t.get_width() == 16 and (t as IconTex).inner.get_width() == 32, bid)
	_fold_flush()
	var icons_png: Texture2D = load(GearSets.ICONS_PNG)
	var frames_png: Texture2D = load(GearFrame64.FRAMES_PNG)
	_check("gear sets: icons.png 20 x 32 px and frames.png 16 x 96 by 7 rows load", icons_png != null and icons_png.get_size() == Vector2(640, 32) and frames_png != null and frames_png.get_size() == Vector2(GearFrame64.CELL * GearFrame64.N, GearFrame64.CELL * 7))
	var pool_ok := true
	for i in 300:
		pool_ok = pool_ok and GearSets.set_of(Loot.roll_item(Loot.HERO_SLOTS[i % 6], 1 + i % 30, i % 6)) == ""
	_check("gear sets: set pieces never come from the normal random pool", pool_ok)
	# --- bonuses
	var d: Dictionary = Game.s.dwellers[0]
	d.gear = {}
	var plain := Combat.hero_stats(d, 0)
	for slot in GearSets.SETS.hunter.slots:
		d.gear[slot] = Loot.roll_item(slot, 5, 0, GearSets.base_id("hunter", slot))
	_check("gear sets: counts / worn see 4 hunter pieces", GearSets.counts(d).get("hunter", 0) == 4 and GearSets.worn(d, "hunter") == 4 and GearSets.has(d, "hunter", 4))
	var hst := Combat.hero_stats(d, 0)
	var hunter_base := Combat.hero_stats(d, 0)
	Features.layers.dev.features.gear_sets = false
	var off := Combat.hero_stats(d, 0)
	_check("gear sets: switch off = no set bonus (worn 0, no flags)", GearSets.worn(d, "hunter") == 0 and not off.has("set_mark"))
	Features.layers.dev.features.gear_sets = true
	_check("gear sets: hunter 2 = +10 % damage", absf(float(hst.dmg) / float(off.dmg) - 1.10) < 0.001)
	_check("gear sets: hunter 3 = +6 crit, +20 crit damage", absf(float(hst.crit) - float(off.crit) - 6.0) < 0.01 and absf(float(hst.critd) - float(off.critd) - 20.0) < 0.01)
	_check("gear sets: hunter 4 = Mark flag", hst.get("set_mark", false) and hunter_base.get("set_mark", false))
	var h := {"st": hst, "shots": 0}
	var marks := 0
	for i in 10:
		marks += 1 if Combat._set_mark(h) else 0
	_check("gear sets: Mark makes every 5th attack a crit", marks == 2)
	d.gear = {}
	for slot in GearSets.SETS.bulwark.slots:
		d.gear[slot] = Loot.roll_item(slot, 5, 0, GearSets.base_id("bulwark", slot))
	var bst := Combat.hero_stats(d, 0)
	Features.layers.dev.features.gear_sets = false
	var boff := Combat.hero_stats(d, 0)
	Features.layers.dev.features.gear_sets = true
	_check("gear sets: bulwark 2 = +15 % HP, 3 = +8 DEF + reflect, 4 = Last stand", absf(float(bst.hp) / float(boff.hp) - 1.15) < 0.001 and float(bst.def) > float(boff.def) + 7.0 and float(bst.get("set_reflect", 0.0)) > 0.0 and bst.get("set_last_stand", false))
	var hero := {"st": bst, "hp": 100.0, "max": 100.0, "alive": true}
	var taken := Combat._set_on_hurt(0, hero, 80.0, {})
	_check("gear sets: Last stand shield (25 % max HP) soaks the blow that drops under 30 %, once a wave", hero.get("ls_used", false) and absf(taken - 55.0) < 0.01 and float(hero.shield) == 0.0)
	d.gear = {}
	for slot in GearSets.SETS.titan.slots:
		d.gear[slot] = Loot.roll_item(slot, 5, 0, GearSets.base_id("titan", slot))
	var tst := Combat.hero_stats(d, 0)
	var boss := {"boss": true, "hp": 1000.0}
	var m1 := Combat._set_hit_mult(tst, boss)
	for i in 30:
		Combat._set_hit_mult(tst, boss)
	_check("gear sets: titan +15 % on bosses, Armor break stacks to 15", absf(m1 - 1.15 * 1.01) < 0.001 and int(boss.armor_break) == 15 and absf(Combat._set_hit_mult({}, {"boss": true, "armor_break": 15}) - 1.15) < 0.001)
	_check("gear sets: titan off a boss = no bonus", Combat._set_hit_mult(tst, {"hp": 10.0}) == 1.0 and tst.get("set_slayer", false))
	d.gear = {}
	for slot in GearSets.SETS.tinker.slots:
		d.gear[slot] = Loot.roll_item(slot, 5, 0, GearSets.base_id("tinker", slot))
	d.erase("set_ot")
	_check("gear sets: tinker room +10 % / +3 room stat / craft x1.15", absf(GearSets.room_mult([d]) - 1.10) < 0.001 and GearSets.room_stat_bonus(d) == 3.0 and GearSets.craft_mult([d]) == 1.15)
	_check("gear sets: Overtime pays 1 minute of output per 5 minutes worked", GearSets.overtime_minutes([d], 299.0) == 0.0 and GearSets.overtime_minutes([d], 2.0) == 1.0 and GearSets.overtime_minutes([d], 600.0) == 2.0)
	d.gear = {}
	for slot in GearSets.SETS.scav.slots:
		d.gear[slot] = Loot.roll_item(slot, 5, 0, GearSets.base_id("scav", slot))
	_check("gear sets: scav 4 = Lucky haul team", GearSets.team_lucky([d]) and not GearSets.team_lucky([Game.s.dwellers[1] if Game.s.dwellers.size() > 1 else {}]))
	# --- drops, pity, parts, craft
	d.gear = {}
	Game.s.erase("set_pity")
	Features.layers.dev.tune = {"sets.drop_pct": 0.0, "sets.pity": 3.0}
	var r1 := GearSets.roll("kill", 5)
	var r2 := GearSets.roll("kill", 5)
	var r3 := GearSets.roll("boss", 5, 2)
	_check("gear sets: below the pity a 0 % roll gives nothing and counts", r1.is_empty() and r2.is_empty() and int(GearSets.pity().get("hunter", 0)) == 2)
	var r4 := GearSets.roll("kill", 5)
	_check("gear sets: the pity drop is a hunter piece and resets the counter", GearSets.set_of(r4) == "hunter" and int(GearSets.pity().hunter) == 0)
	_check("gear sets: boss drops are titan pieces, min rarity kept", r3.is_empty() or (GearSets.set_of(r3) == "titan" and int(r3.rar) >= 2))
	Features.layers.dev.tune = {"sets.drop_pct": 100.0}
	var src_ok := true
	for src in GearSets.SOURCE:
		src_ok = src_ok and GearSets.set_of(GearSets.roll(src, 5)) == GearSets.SOURCE[src]
	_check("gear sets: each source drops its own set", src_ok)
	Features.layers.dev.features.gear_sets = false
	_check("gear sets: switch off = no set drops", GearSets.roll("kill", 5).is_empty())
	Features.layers.dev.features.gear_sets = true
	Features.layers.dev.tune = {}
	Game.s.gear = [r4]
	Game.s.erase("set_parts")
	r4.lock = false
	Loot.salvage(int(r4.uid))
	_check("gear sets: salvaging a set piece gives set parts", GearSets.parts_of("hunter") == GearSets.salvage_parts(r4) and GearSets.salvage_parts(r4) >= 3)
	_check("gear sets: not enough parts = no craft", not GearSets.can_craft("hunter") and GearSets.craft_missing("hunter").is_empty())
	GearSets.parts()["hunter"] = GearSets.craft_cost()
	for dd in Game.s.dwellers:
		dd.gear = {}
	Game.s.gear = [Loot.roll_item("weapon", 3, 0, GearSets.base_id("hunter", "weapon"))]
	var crafted := GearSets.craft_missing("hunter")
	_check("gear sets: craft spends the parts on a missing piece", GearSets.set_of(crafted) == "hunter" and str(crafted.slot) != "weapon" and GearSets.parts_of("hunter") == 0 and Game.s.gear.size() == 2 and int(crafted.rar) >= 1)
	# --- 64 px frame tile
	var it := Loot.roll_item("weapon", 5, 4, GearSets.base_id("hunter", "weapon"))
	it.plus = 7
	it.lock = true
	var t := UIKit.gear_tile(it, "weapon", 32)
	var fr: GearFrame64 = t.find_child("GearFrame64", false, false)
	var badge: Label = t.find_child("PlusBadge", false, false)
	var ic: TextureRect = t.find_child("Icon", false, false)
	_check("frame64: tile = frame (rarity row) + 32 px icon in the porthole + red +N, no item level", fr != null and fr.rank == 4 and badge != null and badge.text == "+7" and ic != null and ic.texture is IconTex and ic.size == Vector2(16, 16) and not _has_label_text(t, str(int(it.ilvl))))
	_check("frame64: set piece carries its set colour emblem", fr != null and fr.set_col == GearSets.color("hunter"))
	t.free()
	var e := UIKit.gear_tile({}, "boots", 30)
	var efr: GearFrame64 = e.find_child("GearFrame64", false, false)
	_check("frame64: empty slot = lamps-off row, grey silhouette", efr != null and efr.rank == -1 and (e.find_child("Icon", false, false) as TextureRect).material != null)
	e.free()
	var plain_tile := UIKit.gear_tile(Loot.roll_item("armor", 5, 0, "leather_jacket"), "armor", 28)
	_check("frame64: a plain item has no set emblem", (plain_tile.find_child("GearFrame64", false, false) as GearFrame64).set_col.a == 0.0)
	plain_tile.free()
	# MV-773: the simple option B frame (switch gear_frame_simple, on by default) = one still cell per row, no clock
	var ss := GearFrame64.simple_sheet()
	_check("frame simple: frames_simple.png = 96 x 96 by 7 rows (rarity 0-5 + empty) loads", ss != null and ss.get_size() == Vector2(96, 96 * 7))
	var st := UIKit.gear_tile(it, "weapon", 32)
	var sfr: GearFrame64 = st.find_child("GearFrame64", false, false)
	_check("frame simple: switch on = simple sheet, still (no _process), set emblem kept", sfr != null and sfr.simple and not sfr.is_processing() and sfr.rank == 4 and sfr.set_col == GearSets.color("hunter"))
	st.free()
	Features.layers.dev.features.gear_frame_simple = false
	var vt := UIKit.gear_tile(it, "weapon", 32)
	var vfr: GearFrame64 = vt.find_child("GearFrame64", false, false)
	_check("frame simple: switch off = the animated Vault hatch sheet", vfr != null and not vfr.simple and vfr.is_processing())
	vt.free()
	Features.layers.dev.features.gear_frame_simple = true
	Features.layers.dev.features.gear_frame64 = false
	var old := UIKit.gear_tile(it, "weapon", 32)
	_check("frame64: switch off = the old tile (no GearFrame64), set icon still shown", old.find_child("GearFrame64", false, false) == null)
	old.free()
	Features.layers.dev.features.gear_frame64 = true
	# --- UI: crew card + item detail set panel
	var lead := Dev.gear_set_wear("hunter", 4)
	var lines := UIKit.set_bonus_lines(lead)
	_check("gear sets: crew card shows the worn set with its active lines", lines.get_child_count() >= 1 and lines.find_child("SetBonus_hunter", false, false) != null)
	lines.free()
	var loot: LootPanel = main.hud.panels.inventory
	main.hud.open_panel("inventory")
	loot.open_equipped(Loot.equipped_on(lead, "weapon"), int(lead.id))
	await wait(0.25)
	_check("gear sets: item detail of a set piece shows the set panel + craft button", loot.find_child("SetPanel", true, false) != null and loot.find_child("SetCraftButton", true, false) != null)
	await shot("gear_sets_detail")
	loot.close()
	Game.s = saved_state
	Features.layers = saved_layers
	Game.set_process(saved_processing[0])
	Combat.set_process(saved_processing[1])
	Game.gear_changed.emit()


func _has_label_text(n: Node, text: String) -> bool:
	for c in n.get_children():
		if c is Label and (c as Label).text == text:
			return true
	return false


## MV-715: the van's main body in the v3 interior is Dr. Ren's ambulance shell (switch ambulance_v3)
func _ambulance_v3_test() -> void:
	var old_window := get_window().size
	var old_state: Dictionary = Game.s.duplicate(true)
	var overrides: Dictionary = Features.layers.dev.duplicate(true)
	get_window().size = Vector2i(405, 720)
	var files_ok := true
	var holes_ok := true
	var spec: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(InteriorV3Panel.AMB_DIR + "shell.json"))
	for n in range(1, 6):
		var tex: Texture2D = load(InteriorV3Panel.AMB_DIR + "shell_f%d.png" % n)
		files_ok = files_ok and tex != null and tex.get_size() == Vector2(InteriorV3Panel.AMB_W, 240.0 + 112.0 * (n - 1))
		var cells: Array = spec.floors[str(n)].cells
		files_ok = files_ok and cells.size() == n * 3
		if tex != null:
			var img := tex.get_image()
			for c in cells:             # the window over a cell is see-through, the frame around it is not
				holes_ok = holes_ok and img.get_pixel(int(c.x) + 72, int(c.y) + 48).a < 0.1 and img.get_pixel(int(c.x) + 72, int(c.y) - 6).a > 0.9
	_check("ambulance v3: shells for 1-5 floors load at 638 wide with 3 cells per floor", files_ok)
	_check("ambulance v3: every cell window is cut out and the deck above it is solid", holes_ok)
	# MV-741 cleanup (tools/art/ambulance/cleanup.py): no see-through pockets in the cab, no stray specks, framed windows
	var clean_ok := true
	var frames_ok := true
	for n in [1, 3]:
		var img: Image = (load(InteriorV3Panel.AMB_DIR + "shell_f%d.png" % n) as Texture2D).get_image()
		img.decompress()
		img.convert(Image.FORMAT_RGBA8)
		var r := _amb_shell_flaws(img)
		clean_ok = clean_ok and r.x == 0 and r.y == 0
		for c in spec.floors[str(n)].cells:      # 1 px black lip right over the opening's top edge
			var lip := img.get_pixel(int(c.x) + 72, int(c.y) + 3)
			frames_ok = frames_ok and lip.a > 0.9 and lip.r < 0.1 and lip.g < 0.1
	_check("MV-741: the ambulance cab has no see-through holes and the shell has no stray pixels", clean_ok)
	_check("MV-741: every room window has a frame lip, so the rooms sit inside the body", frames_ok)
	var hud: HUD = main.hud
	var panel: InteriorV3Panel = hud.panels.interior
	var f := Dev.ambulance_v3_preview(3)
	await wait(0.6)
	_check("ambulance v3: GOD preview opens the van at 3 floors with the ambulance shell", f == 3 and panel.is_open and panel.amb() and panel.amb_shell.visible and panel.amb_shell.texture.get_size().y == 464.0)
	var pos_ok := panel.cells.size() == Game.slot_count()
	for slot in Game.main_slots():
		var c := Game.slot_cell(slot)
		var want := panel.amb_shell.position + Vector2(146.0 + 152.0 * c.x, 88.0 + 112.0 * (f - 1 - c.y))
		pos_ok = pos_ok and (panel.cells[slot] as RoomV3Cell).position.is_equal_approx(want)
	_check("ambulance v3: every room sits in its shell window (floor 0 at the bottom)", pos_ok)
	_check("ambulance v3: the shell draws over the cells", panel.amb_shell.get_index() == panel.world.get_child_count() - 1)
	var nose := panel.amb_shell.get_node_or_null("Nose") as Sprite2D
	_check("MV-731: the flat front's bumper + tow hook (nose.png) sits just in front of the shell, bottom aligned", nose != null and nose.visible
		and nose.position.x == -nose.texture.get_width() and nose.position.y + nose.texture.get_height() == panel.amb_shell.texture.get_height())
	await shot("ambulance_v3_f3")
	Dev.set_trailers(1)
	await wait(0.4)
	var tslot := Game.main_slots()
	var tc: RoomV3Cell = panel.cells.get(tslot)
	_check("ambulance v3: a trailer stands behind the ambulance", tc != null and tc.position.x > InteriorV3Panel.AMB_W and panel.world_size.x > InteriorV3Panel.AMB_W + 400.0)
	Dev.set_trailers(0)
	f = Dev.ambulance_v3_preview(5)
	await wait(0.4)
	_check("ambulance v3: 5 floors uses the 5-floor shell", f == 5 and panel.amb_shell.texture.get_size().y == 688.0 and panel.world_size.y == 688.0)
	await shot("ambulance_v3_f5")
	Dev.feature_set("ambulance_v3", false)
	panel.refresh()
	await wait(0.2)
	_check("ambulance v3: switch off goes back to the drawn steel frame", not panel.amb() and not panel.amb_shell.visible and (panel.cells[0] as RoomV3Cell).position.x == InteriorV3Panel.FRAME)
	panel.close()
	Features.layers.dev = overrides
	Features.changed.emit()
	Game.s = old_state
	Game.rooms_changed.emit()
	get_window().size = old_window
	await wait(0.3)


## MV-763: the approved ambulance exterior mods (switch ambulance_mods) on the world v2 ambulance and in the v3 interior
## MV-774: exterior mods with no v3 art on the vehicle drawn now are hidden from the garage (switch mods_v3_only)
func _mods_v3_only_test() -> void:
	var old_state: Dictionary = Game.s.duplicate(true)
	var overrides: Dictionary = Features.layers.dev.duplicate(true)
	# every mod listed as drawn really has art on that body
	var art := {"van": ShellMods.ids(AmbulanceMods.DIR), "bus": ShellMods.ids(DeckerMods.DIR) + ["solar_covers"],
		"rig": ShellMods.ids(RoadTrainMods.DIR) + ["suspension", "offroad_wheels"]}
	for t in ["van", "bus", "rig"]:
		for id in Mods.V3_ART[t]:
			_fold("mods_v3_only: every listed mod has v3 art on its vehicle", (art[t] as Array).has(id), "%s %s" % [t, id])
	_fold_flush()
	Dev.feature_set("ambulance_v3", true)
	var want := {"van": ["roof_deck", "tracks", "solar_covers", "rain_catcher"],
		"bus": ["roof_deck", "tracks", "rain_catcher", "suspension", "offroad_wheels"],
		"rig": ["roof_deck", "tracks", "rain_catcher"]}
	for t in ["van", "bus", "rig"]:
		match t:
			"van":
				Dev.world_v2_preview(1)
			"bus":
				Dev.feature_set("decker", true)
				Dev.decker_preview(2)
			"rig":
				Dev.road_train_world(2)
		await wait(0.2)
		var hidden := Dev.mods_v3_only(true)
		hidden.sort()
		var exp: Array = want[t].duplicate()
		exp.sort()
		_check("mods_v3_only: %s hides exactly the mods without v3 art" % t, Game.tier() == t and Vehicle.v2_wanted() and hidden == exp)
		var blocked := true
		for id in exp:
			blocked = blocked and not Mods.enabled(id) and not Mods.can_install(id)
		_check("mods_v3_only: %s hidden mods can't be installed" % t, blocked and Mods.enabled("spike_ram"))
		_check("mods_v3_only: %s switch off shows every mod again" % t, Dev.mods_v3_only(false).is_empty() and Mods.enabled("tracks"))
	_check("mods_v3_only: internal mods never hidden", Dev.mods_v3_only(true) is Array and Mods.has_v3_art("heater") and Mods.has_v3_art("engine_tune"))
	Features.layers.dev = overrides
	Features.changed.emit()
	Game.s = old_state
	Game.rooms_changed.emit()
	Mods.mods_changed.emit()
	await wait(0.3)


func _ambulance_mods_test() -> void:
	var old_state: Dictionary = Game.s.duplicate(true)
	var overrides: Dictionary = Features.layers.dev.duplicate(true)
	var D := AmbulanceMods.DIR
	# RULE (Parames): no part covers a wheel at any floor count (suspension + off-road tyres are the wheel parts)
	var spot: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(D + "anim.json")).floors
	for n in range(1, 6):
		var f: Dictionary = spot[str(n)]
		var r := float(f.wheel_r) + 1.0
		for id in ShellMods.ids(D):
			if id in ["suspension", "offroad_wheels"]:
				continue
			for lv in range(1, ShellMods.max_art(D, id) + 1):
				if id == "fuel_tanks" and lv > int(AmbulanceMods.FUEL_FIT[n]) or not (ShellMods.meta(D)[id] as Dictionary).has(str(lv)):
					continue                  # those tanks hang on the rear rack instead / the L3-only roof band
				var file := ShellMods.file(D, id, lv, n)
				var ok := ResourceLoader.exists(file)
				if ok:
					var img: Image = (load(file) as Texture2D).get_image()
					img.decompress()
					var p := ShellMods.pos(D, id, lv, n)
					for w in f.wheels:
						var c := Vector2(w[0], w[1]) - p
						for y in range(maxi(0, int(c.y - r)), mini(img.get_height(), int(c.y + r) + 1)):
							for x in range(maxi(0, int(c.x - r)), mini(img.get_width(), int(c.x + r) + 1)):
								if img.get_pixel(x, y).a > 0.1 and Vector2(x + 0.5, y + 0.5).distance_to(c) <= r:
									ok = false
				_fold("ambulance mods: no part covers a tyre at any floor count", ok, "%s L%d f%d" % [id, lv, n])
	_fold_flush()
	# Parames: no missing pixels: no see-through pinhole inside a part, no lone floating pixel, in every mod layer
	for fn in DirAccess.get_files_at(D + "mods"):
		if not fn.ends_with(".png") or fn.contains("_spin"):
			continue
		var img: Image = (load(D + "mods/" + fn) as Texture2D).get_image()
		img.decompress()
		var bad := 0
		for y in range(1, img.get_height() - 1):
			for x in range(1, img.get_width() - 1):
				var op := img.get_pixel(x, y).a > 0.1
				var n4 := int(img.get_pixel(x - 1, y).a > 0.1) + int(img.get_pixel(x + 1, y).a > 0.1) \
					+ int(img.get_pixel(x, y - 1).a > 0.1) + int(img.get_pixel(x, y + 1).a > 0.1)
				var n8 := n4 + int(img.get_pixel(x - 1, y - 1).a > 0.1) + int(img.get_pixel(x + 1, y - 1).a > 0.1) \
					+ int(img.get_pixel(x - 1, y + 1).a > 0.1) + int(img.get_pixel(x + 1, y + 1).a > 0.1)
				if (not op and n4 == 4) or (op and n8 == 0):
					bad += 1
		_fold("ambulance mods: no pinholes or lone pixels in any mod layer", bad == 0, "%s (%d px)" % [fn, bad])
	_fold_flush()
	Dev.feature_set("vehicle_anim", true)             # the spinning off-road tyres need it (an earlier run may have left it off)
	var gun := 0 if Combat.room_mode() else 1          # MV-727: no outside gun while the squad fights from the gunner room
	var none := Dev.ambulance_mods(0, 1)
	await wait(0.3)
	var v: Vehicle = get_tree().get_first_node_in_group("vehicle_fx")
	var drawn := Dev.ambulance_mods(3, 1)
	await wait(0.4)
	var root := v.v2_shell.get_node_or_null(ShellMods.NODE) as Node2D
	# ram, armor, armor roof band, lead, suspension, 3 fuel tanks (+ gun); the off-road tyres spin as AmbulanceMotion sprites
	_check("ambulance mods: none = bare ambulance, all max at 1 floor = %d parts (%d / %d)" % [6 + gun, none, drawn],
		none == 0 and drawn == 6 + gun and root != null and root.visible and root.get_node_or_null("offroad_wheels") == null
		and (root.get_node("fuel_tanks") as Sprite2D).texture.resource_path.ends_with("fuel_tanks_L3.png")
		and root.get_node_or_null("fuel_rack") == null
		and (root.get_node("rad_shield") as Sprite2D).texture.resource_path.ends_with("rad_shield_L2.png"))
	var lift := AmbulanceMods.wheel_r(3) - AmbulanceMods.STOCK_R
	var spin := AmbulanceMods.spin_frames(3)
	_check("ambulance mods: off-road L3 tyres spin on the road, the body rides %.1f px higher, Dr. Ren hides behind the lead" % lift,
		v.amb_on and spin.size() == 48 and not v.amb.tyres.is_empty() and v.amb.tyres[0].texture in spin
		and is_equal_approx(v.amb.lift, lift) and is_equal_approx(v.v2_root.position.y, -lift * Vehicle.V2_K)
		and (v.amb.driver == null or not v.amb.driver.visible))
	await shot("ambulance_mods_f1_L3")
	drawn = Dev.ambulance_mods(3, 3)
	await wait(0.4)
	root = v.v2_shell.get_node_or_null(ShellMods.NODE) as Node2D
	_check("ambulance mods: 3 floors = 1 tank under the body, 2 on the rear rack; body parts drop 2 floors, the gun stays on the roof",
		root != null and (root.get_node("fuel_tanks") as Sprite2D).texture.resource_path.ends_with("fuel_tanks_L1.png")
		and (root.get_node("fuel_rack") as Sprite2D).texture.resource_path.ends_with("fuel_rack_L2.png")
		and AmbulanceMods.pos("spike_ram", 3, 3).y - AmbulanceMods.pos("spike_ram", 3, 1).y == 224.0
		and AmbulanceMods.pos("roof_turret", 3, 3) == AmbulanceMods.pos("roof_turret", 3, 1)
		and (root.get_node("armor_plates") as Node2D).position == AmbulanceMods.pos("armor_plates", 3, 3))
	await shot("ambulance_mods_f3_L3")
	Dev.ambulance_mods(1, 2, true)
	await wait(0.5)
	var panel: InteriorV3Panel = main.hud.panels.interior
	var proot := panel.amb_shell.get_node_or_null(ShellMods.NODE) as Node2D
	_check("ambulance mods: the v3 interior draws the parts too, with still off-road tyres (no wheel animation there)",
		panel.is_open and proot != null and proot.visible and proot.get_node_or_null("offroad_wheels") != null
		and proot.get_node_or_null("spike_ram") != null)
	await shot("ambulance_mods_interior_f2_L1")
	panel.close()
	Dev.ambulance_mods(3, 2)
	Features.set_override("features", "ambulance_mods", false)
	Features.changed.emit()
	Mods.mods_changed.emit()
	await wait(0.3)
	root = v.v2_shell.get_node_or_null(ShellMods.NODE) as Node2D
	_check("ambulance mods: switch off = the bare ambulance on stock tyres at road height",
		(root == null or (not root.visible and root.get_child_count() == 0)) and v.amb.lift == 0.0
		and v.v2_root.position.y == 0.0 and (v.amb.driver == null or v.amb.driver.visible))
	Features.layers.dev = overrides
	Features.changed.emit()
	Game.s = old_state
	Game.rooms_changed.emit()
	Mods.mods_changed.emit()
	await wait(0.3)


## MV-741: (see-through pixels enclosed by the cab, opaque pixels with no opaque neighbour) in an ambulance shell.
## The cab is the front 146 px (up to the first window) of the bottom 144 rows; enclosed = not reachable from the image border through
## transparent pixels.
func _amb_shell_flaws(img: Image) -> Vector2i:
	var w := img.get_width()
	var h := img.get_height()
	var d := img.get_data()
	var seen := PackedByteArray()
	seen.resize(w * h)
	var stack := PackedInt32Array()
	for x in w:
		stack.append(x)
		stack.append((h - 1) * w + x)
	for y in h:
		stack.append(y * w)
		stack.append(y * w + w - 1)
	while not stack.is_empty():
		var i: int = stack[stack.size() - 1]
		stack.resize(stack.size() - 1)
		if seen[i] or d[i * 4 + 3] > 0:
			continue
		seen[i] = 1
		var x := i % w
		@warning_ignore("integer_division")
		var y := i / w
		if x > 0: stack.append(i - 1)
		if x < w - 1: stack.append(i + 1)
		if y > 0: stack.append(i - w)
		if y < h - 1: stack.append(i + w)
	var holes := 0
	for y in range(h - 144, h):
		for x in 146:              # up to the first room window (cells start at x 146)
			var i := y * w + x
			if d[i * 4 + 3] == 0 and not seen[i]:
				holes += 1
	var strays := 0
	var around := PackedInt32Array([-w - 1, -w, -w + 1, -1, 1, w - 1, w, w + 1])
	for y in range(1, h - 1):
		for x in range(1, w - 1):
			var i := y * w + x
			if d[i * 4 + 3] == 0:
				continue
			var lone := true
			for o in around:
				if d[(i + o) * 4 + 3] > 0:
					lone = false
					break
			if lone:
				strays += 1
	return Vector2i(holes, strays)


## MV-726: the world v2 ambulance moves: rolling tyres on the road, body on its springs, lights, flag
func _vehicle_anim_test() -> void:
	var old_state: Dictionary = Game.s.duplicate(true)
	var overrides: Dictionary = Features.layers.dev.duplicate(true)
	var v: Vehicle = main.vehicle
	Dev.feature_set("vehicle_anim", true)
	Dev.world_v2_preview(2)
	await wait(0.3)
	var spot := AmbulanceMotion.spot(2)
	_check("vehicle anim: anchors match every ambulance shell (tools/ambulance_anim.py)",
		AmbulanceMotion.ok(1) and AmbulanceMotion.ok(2) and AmbulanceMotion.ok(3) and AmbulanceMotion.ok(4) and AmbulanceMotion.ok(5))
	_check("vehicle anim: the ambulance gets its own tyres (one per axle of the 2-floor shell)", v.amb_on
		and v.amb.tyres.size() == (spot.wheels as Array).size() and v.amb.tyres.size() == 6)
	var img: Image = v.v2_shell.texture.get_image()
	var w0: Array = spot.wheels[1]
	var fr: Array = spot.flag
	_check("vehicle anim: tyres + flag cloth are cut out of the shell", img.get_pixel(int(w0[0]), int(w0[1])).a == 0.0
		and img.get_pixel(int(w0[0]) - 15, int(w0[1]) + 10).a == 0.0 and img.get_pixel(fr[0] + 5, fr[1] + fr[3] / 2).a == 0.0)
	Features.set_override("tune", "fx.engine_shake", 0.0)   # no random road bumps: the bump below is the only one
	v.debug_speed = 1.0
	await wait(1.6)
	var f1 := v.amb.spin_frame()
	var g1 := v.amb.flag_frame()
	await wait(0.13)
	_check("vehicle anim: driving rolls the tyres and waves the flag", f1 != v.amb.spin_frame() and g1 != v.amb.flag_frame())
	# MV-741: the lantern is cut out of the shell and swings from its bail while driving
	var lsw := 0.0
	for i in 30:
		await wait(0.05)
		lsw = maxf(lsw, absf(v.amb.lamp_angle))
	var lr: Array = spot.lantern_still
	_check("MV-741: the lantern hangs on its own sprite and swings while the vehicle moves", v.amb.lamp != null
		and img.get_pixel(int(lr[0]) + 4, int(lr[1]) + 8).a == 0.0 and lsw > 0.03 and absf(v.amb.lamp.rotation - v.amb.lamp_angle) < 0.001)
	# MV-741 micro anims: Dr. Ren drives, the roof plants lean into the headwind, the pipe puffs, the cells glint by day
	var pr: Array = spot.clips.potsL.rect
	var pot_frames := {}
	var puffed := false
	var glinted := false
	v.amb._glint_wait = 0.0
	for i in 16:
		await wait(0.05)
		puffed = puffed or not v.amb.puffs.is_empty()
		pot_frames[v.amb.clip_i.get("potsL", -1)] = true
		glinted = glinted or (v.amb.glint != null and v.amb.glint.visible)
	_check("MV-741: Dr. Ren drives the ambulance (driver.png 'drive' loop over the cab glass)", v.amb.driver != null
		and v.amb.driver_state == "drive" and (AmbulanceMotion.driver_frames().drive as Array).has(v.amb.driver.texture))
	_check("MV-741: the PixelLab roof clips (flag, both pot rows, birdhouses) are cut from the shell and the leaves sway",
		v.amb.clips.has("potsL") and v.amb.clips.has("potsR") and v.amb.clips.has("birds") and (spot.clips as Dictionary).has("flag")
		and img.get_pixel(int(pr[0]) + 10, int(pr[1]) + 20).a == 0.0 and pot_frames.size() >= 3)
	_check("MV-741: the copper pipe puffs smoke and the solar cells glint by day", puffed
		and (glinted or v._night > 0.6) and v.amb.glint != null)
	_check("vehicle anim: headlight lens + tail lamps on while driving", v.amb.lamp_alpha("head") > 0.2 and v.amb.lamp_alpha("tail0") > 0.1)
	var y_before: Array = v.amb.tyres.map(func(t): return t.global_position.y)
	v.amb.bump(90.0)
	await wait(0.03)
	var front_up: bool = v.amb.tyres[0].global_position.y < y_before[0]
	var rear_wait: bool = v.amb.tyres[-1].global_position.y == y_before[-1]
	await wait(5.6)
	_check("vehicle anim: a bump lifts the front tyre first, the rear ones later", front_up and rear_wait
		and v.amb.tyres.all(func(t): return t.position.y == float(t.get_meta("y0"))))
	await shot("vehicle_anim_drive")
	v.debug_speed = 0.0
	await wait(0.4)
	_check("vehicle anim: braking lights the brake lamps + the indicator signals the stop", v.amb.lamp_alpha("tail0") > 0.7
		and v.amb.signal_t >= 0.0)
	var marker_seen := false
	await wait(1.6)
	v.amb.force_beacon = true
	var bl := false
	var br := false
	for i in 30:
		await wait(0.04)
		bl = bl or v.amb.lamp_alpha("bar_l") > 0.5
		br = br or v.amb.lamp_alpha("bar_r") > 0.5
		marker_seen = marker_seen or v.amb.lamp_alpha("marker") > 0.5
	_check("vehicle anim: the raid light bar flashes left then right", bl and br)
	_check("vehicle anim: the amber marker blinks after pulling over", marker_seen)
	# MV-741: the roof lantern's PixelLab flame flickers over its glass and its glow follows the flame, day or night
	var fl_seen := {}
	var lit := true
	for i in 20:
		await wait(0.05)
		fl_seen[v.amb.flame_frame()] = true
		lit = lit and v.amb.lamp_alpha("lantern") > 0.05
	_check("MV-741: the lantern flame flickers (PixelLab frames over the glass) and always glows", v.amb.flame != null
		and v.amb.flame_frames.size() == (spot.lantern_frames as Array).size() and fl_seen.size() >= 3 and lit)
	await shot("vehicle_anim_beacon")
	var f2 := v.amb.spin_frame()
	await wait(0.3)
	_check("vehicle anim: parked tyres stand still", f2 == v.amb.spin_frame())
	_check("MV-741: parked, Dr. Ren idles at the wheel", v.amb.driver_state == "idle")
	v.amb.force_beacon = false
	v.debug_speed = -1.0
	_check("vehicle anim: GOD MODE actions drive it", Dev.vehicle_anim("fast") and v.debug_speed > 1.0 and Dev.vehicle_anim("park"))
	Dev.feature_set("vehicle_anim", false)
	await wait(0.3)
	_check("vehicle anim: switch off = the plain shell, no extra tyres", not v.amb_on and v.amb.tyres.is_empty()
		and v.v2_shell.texture is CompressedTexture2D and v.v2_root.position.x == 0.0)
	v.debug_speed = -1.0
	Features.layers.dev = overrides
	Features.changed.emit()
	Game.s = old_state
	Dev._vehicle_changed()
	await wait(0.3)


## MV-715 world v2 phase 1: the van on the road is the ambulance with v3 rooms + crew at half size
func _world_v2_test() -> void:
	var old_state: Dictionary = Game.s.duplicate(true)
	var overrides: Dictionary = Features.layers.dev.duplicate(true)
	var v: Vehicle = main.vehicle
	# the real start (Parames 2026-11-08): 1 floor, +1 at each Vault floor level; a used 2nd floor is never taken away
	Game.test_van_floors = 0
	Dev.set_tier("van")
	Features.set_override("features", "five_floors", true)
	_check("world v2: the ambulance starts with 1 floor and grows to 4 with the Vault", Game.floors_at(1) == 1 and Game.floors_at(6) == 4)
	Game.s.vault_level = 1
	Game.s.body_slots = 6
	while Game.s.rooms.size() < 6 + Data.TRAILER_SLOTS * Game.trailers():
		Game.s.rooms.append({"type": "empty", "level": 1, "job": {}, "build": {}})
	Game.s.rooms[4] = {"type": "kitchen", "level": 1, "job": {}, "build": {}}
	Game.fit_body(true)
	var kept := Game.floors() == 2 and str(Game.s.rooms[4].type) == "kitchen"
	for i in range(3, 6):
		Game.s.rooms[i] = {"type": "empty", "level": 1, "job": {}, "build": {}}
	for d in Game.s.dwellers:
		if int(d.room) >= 3 and int(d.room) < 6:
			d.room = -1
	Game.fit_body(true)
	_check("world v2: an old save keeps a used 2nd floor, an unused one folds away", kept and Game.floors() == 1)
	Game.test_van_floors = 2
	var f := Dev.world_v2_preview(2)
	await wait(0.4)
	_check("world v2: van becomes the ambulance (2 floors, half-size shell, old van wheels gone)", f == 2 and v.v2 and v.v2_root.visible
		and v.v2_root.scale == Vector2.ONE * Vehicle.V2_K and v.v2_shell.texture.get_size().y == 352.0 and v.wheels.is_empty())
	await wait(0.2)
	_check("world v2: no old-van leftovers (cab window frames, mudflap)", not v.driver_cab.visible and not v.mudflap.visible)
	_check("world v2: one v3 cell per main-body slot, old room views hidden", v.v2_cells.size() == Game.main_slots()
		and v.room_views.filter(func(rv): return v.v2_cells.has(rv.slot) and rv.visible).is_empty())
	var bottom := (v.v2_shell.position.y + v.v2_shell.texture.get_size().y) * Vehicle.V2_K
	_check("world v2: the ambulance stands on the road line", absf(bottom - (Vehicle.ROAD_Y + 1.0)) < 0.5)
	var taps := true
	for slot in Game.main_slots():
		if Game.is_annex(slot):
			continue
		var r := v.slot_global_rect(slot)
		taps = taps and v.slot_at(r.get_center()) == Game.room_anchor(slot)
		var c: RoomV3Cell = v.v2_cells[slot]
		taps = taps and (c.position * Vehicle.V2_K).is_equal_approx(v.slot_local_pos(slot))
	_check("world v2: taps hit the v3 rooms (slot rects = the 72x48 cells)", taps)
	Dev.rooms_v3_showcase(2)
	await wait(0.6)
	main.hud.panels.interior.close()
	await wait(1.5)
	var actors := 0
	var did := -1
	for c in v.v2_cells.values():
		actors += (c as RoomV3Cell).actors.size()
		for id in (c as RoomV3Cell).actors:
			did = int(id)
	_check("world v2: crew aboard walk in the v3 rooms", actors > 0)
	_check("world v2: actor_for answers with the v3 crew actor", did < 0 or v.actor_for(did) is CrewV3Actor)
	# MV-734: in the world a room pixel is one rendered pixel, so the crew are drawn at full pixel size there (2/3 lost
	# every third row / column); the interior view keeps 2/3; the shadow widens with them; GOD switches it
	var full_ok := actors > 0
	for c in v.v2_cells.values():
		for a in (c as RoomV3Cell).actors.values():
			var ca := a as CrewV3Actor
			full_ok = full_ok and ca.full and ca.spr.scale == Vector2.ONE * V3Art.CREW_SCALE_WORLD and ca.spr.offset == V3Art.FEET
	_check("world v2: crew drawn at full pixel size, 1 sprite px = 1 room px (MV-734)", full_ok)
	_check("world v2: crew shadow widens 1.5x with full-size crew, stays odd", CrewV3Actor._sw(15, 1.5) == 23 and CrewV3Actor._sw(15, 1.0) == 15)
	var n_off := Dev.crew_world_full(false)
	var off_ok := true
	for c in v.v2_cells.values():
		for a in (c as RoomV3Cell).actors.values():
			var ca := a as CrewV3Actor
			off_ok = off_ok and not ca.full and ca.spr.scale.is_equal_approx(Vector2.ONE * V3Art.CREW_SCALE)
	var n_on := Dev.crew_world_full(null)
	var now_actors := 0
	for c in v.v2_cells.values():
		now_actors += (c as RoomV3Cell).actors.size()
	_check("world v2: GOD crew size switch (off = 2/3, default = full pixel size)", n_off == 0 and off_ok and n_on > 0 and n_on == now_actors)
	await shot("world_v2_crew_full")
	await shot("world_v2_f2")
	f = Dev.world_v2_preview(5)
	await wait(0.4)
	_check("world v2: 5 floors use the 5-floor shell", f == 5 and v.v2_shell.texture.get_size().y == 688.0 and v.v2_cells.size() == 15)
	await shot("world_v2_f5")
	Dev.feature_set("world_v2", false)
	await wait(0.3)
	_check("world v2: switch off brings the old van back", not v.v2 and not v.v2_root.visible and not v.wheels.is_empty())
	Features.layers.dev = overrides
	Features.changed.emit()
	Game.s = old_state
	Dev._vehicle_changed()
	await wait(0.3)
## MV-777 (switch vault_preview_v3): "see new floor" on the world v2 ambulance shows the next Vault level's vehicle
## (its v3 shell for one more floor, the rooms in place, the new floor's empty cells pulsing), not a half-opacity floor
func _vault_preview_v3_test() -> void:
	var old_state: Dictionary = Game.s.duplicate(true)
	var overrides: Dictionary = Features.layers.dev.duplicate(true)
	var v: Vehicle = main.vehicle
	Game.test_van_floors = 0
	Dev.set_tier("van")
	Features.set_override("features", "five_floors", true)
	Features.set_override("features", "ambulance_v3", true)
	Features.set_override("features", "vault_preview_v3", null)
	Dev.world_v2_preview(1)
	Dev.set_vault(1)
	Dev._vehicle_changed()
	await wait(0.4)
	_check("vault preview v3: switch on by default", Features.on("vault_preview_v3"))
	var cell_y := {}
	for slot in v.v2_cells:
		cell_y[slot] = (v.v2_cells[slot] as Node2D).position
	var top0 := v.top_y()
	var start_ok := v.v2 and Game.floors() == 1 and v.v2_shell.texture.get_size().y == 240.0
	var cells0 := v.v2_cells.values().duplicate()
	var shown := v.preview_next_floor(30.0)
	await wait(0.3)
	var prev := v.v2_shell.get_node_or_null("NextFloorPreview")
	var same := v.v2_cells.size() == cell_y.size() and v.v2_cells.values() == cells0
	for slot in v.v2_cells:
		same = same and cell_y.has(slot) and (v.v2_cells[slot] as Node2D).position.is_equal_approx(cell_y[slot])
	var new_shell: Sprite2D = prev.get_node_or_null("NewShell") if prev != null else null
	_check("vault preview v3: Vault 1 -> 2 shows the 2-floor ambulance's roof + new floor, no half-opacity old-art ghost", start_ok and shown
		and v.v2_preview_n == 2 and v.floors == 1 and v.floor_ghost() == null and new_shell != null and new_shell.texture.get_size().y == 352.0)
	_check("vault preview v3: see-through (alpha %.2f) and the real shell's roof cropped away" % (prev.modulate.a if prev else -1.0),
		prev is CanvasGroup and prev.modulate.a > 0.3 and prev.modulate.a < 0.9 and v.v2_shell.region_enabled and v.v2_shell.region_rect.position.y == v.v2_roof_cut())
	_check("vault preview v3: rooms are not rebuilt (same cells, same place: no blink)", same)
	_check("vault preview v3: the new floor = 3 empty v3 cells, the camera fits the taller vehicle",
		prev.get_node("NewCells").get_child_count() == Data.ROOMS_PER_FLOOR and v.top_y() < top0 - 50.0)
	await shot("vault_preview_v3_f1_to_f2")
	v._clear_floor_ghost()
	await wait(0.2)
	_check("vault preview v3: the preview ends back on the 1-floor ambulance, rooms untouched", v.v2_preview_n == 0 and v.floors == 1
		and not v.v2_shell.region_enabled and v.v2_shell.offset == Vector2.ZERO and v.v2_cells.values() == cells0
		and (v.v2_shell.get_node_or_null("NextFloorPreview") == null or v.v2_shell.get_node("NextFloorPreview").is_queued_for_deletion()) and is_equal_approx(v.top_y(), top0))
	# the Vault card's button says "see new vehicle" and opens the preview
	main.hud.open_panel("build")
	await wait(0.5)
	var bp = main.hud.panels.build
	var label_ok: bool = bp._floor_btn.visible and bp._floor_btn.text == Loc.t("ดูรถคันใหม่")
	bp._floor_btn.pressed.emit()
	await wait(0.4)
	_check("vault preview v3: Vault card button 'see new vehicle' closes the window and shows the new vehicle", label_ok and not bp.is_open and v.v2_preview_n == 2)
	# a rebuild mid-preview (upgrade bought, switch flipped) drops it cleanly
	Dev.set_vault(2)
	Dev._vehicle_changed()
	await wait(0.3)
	_check("vault preview v3: buying the level mid-preview leaves the real 2-floor ambulance", v.v2_preview_n == 0 and Game.floors() == 2
		and v.floors == 2 and not v.v2_shell.region_enabled)
	Dev.set_vault(3)        # Vault 3 -> 4 adds the 3rd floor (Vault 2 -> 3 adds none)
	Dev._vehicle_changed()
	await wait(0.3)
	shown = v.preview_next_floor(30.0)
	await wait(0.3)
	_check("vault preview v3: Vault 3 -> 4 at 2 floors previews the 3-floor shell", shown and v.v2_preview_n == 3
		and (v.v2_shell.get_node("NextFloorPreview/NewShell") as Sprite2D).texture.get_size().y == 464.0)
	await shot("vault_preview_v3_f2_to_f3")
	v._clear_floor_ghost()
	# GOD switch off: the old half-opacity floor
	Dev.vault_preview_v3(false)
	await wait(0.2)
	shown = v.preview_next_floor(30.0)
	_check("vault preview v3: GOD switch off = old half-opacity floor ghost", shown and v.v2_preview_n == 0 and v.floor_ghost() != null)
	v._clear_floor_ghost()
	Features.layers.dev = overrides
	Features.changed.emit()
	Game.test_van_floors = 2
	Game.s = old_state
	Dev._vehicle_changed()
	await wait(0.3)


## MV-737 (switch ambulance_pup): the ambulance's trailers are the approved pup shell, in the v3 interior and on the
## road (world v2): every trailer cell in its own window, shells on the road line, tow plates riding on the unit in front
func _ambulance_pup_test() -> void:
	var old_state: Dictionary = Game.s.duplicate(true)
	var overrides: Dictionary = Features.layers.dev.duplicate(true)
	var v: Vehicle = main.vehicle
	var n := Dev.ambulance_pup_preview(2)
	await wait(0.4)
	var spec: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(InteriorV3Panel.PUP_DIR + "pup.json"))
	var tex_ok: bool = ResourceLoader.exists(InteriorV3Panel.PUP_DIR + "pup_f2.png") and int(spec.size[0]) == int(InteriorV3Panel.PUP_W) \
		and int(spec.size[1]) == int(InteriorV3Panel.PUP_H) and int(spec.rear) == int(InteriorV3Panel.PUP_REAR) and spec.cells.size() == Data.TRAILER_SLOTS
	_check("ambulance pup: the pup shell fits the trailer grid (3 rooms x 2 floors) and its pup.json", tex_ok)
	var road_ok: bool = n == Data.MAX_TRAILERS and Game.tier() == "van" and v.v2 and v.v2_pup_trailers() and not v.v2_rt_trailers() \
		and v.v2_tshells.size() == n and v.v2_cells.size() == Game.slot_count() and v.wheels.is_empty()
	for k in v.v2_tshells.size():
		var tsp: Sprite2D = v.v2_tshells[k]
		road_ok = road_ok and tsp.texture.resource_path.ends_with("ambulance_pup/pup_f2.png") \
			and absf((tsp.position.y + tsp.texture.get_size().y) * Vehicle.V2_K - (Vehicle.ROAD_Y + 1.0)) < 0.5 \
			and tsp.get_index() > v.v2_shell.get_index()          # the tow plate sits on the ambulance's rear
	road_ok = road_ok and is_equal_approx(v.unit_x(0), Vehicle.V2_X + InteriorV3Panel.PUP_X0 * Vehicle.V2_K) \
		and is_equal_approx(v.unit_x(1) - v.unit_x(0), InteriorV3Panel.PUP_STEP * Vehicle.V2_K) \
		and is_equal_approx(v.length(), v.unit_x(n - 1) + InteriorV3Panel.PUP_REAR * Vehicle.V2_K)
	for slot in range(Game.main_slots(), Game.slot_count()):
		var tc: RoomV3Cell = v.v2_cells[slot]
		road_ok = road_ok and tc.world_view
		var own: Sprite2D = v.v2_tshells[Game.slot_unit(slot)]
		var tlp := tc.position - own.position + Vector2(72, 48)
		_fold("ambulance pup: on the road each trailer cell sits in its pup window", own.texture.get_image().get_pixel(int(tlp.x), int(tlp.y)).a < 0.1
			and (tc.position * Vehicle.V2_K).is_equal_approx(v.slot_local_pos(slot)) and v.cell_size(slot) == Vehicle.V2_CELL, str(slot))
	_fold_flush()
	_check("ambulance pup: on the road the trailers are the pup shells on the road line, behind the ambulance, no old trailer art", road_ok)
	await shot("ambulance_pup_world")
	var panel: InteriorV3Panel = main.hud.panels.interior
	Dev.ambulance_pup_preview(2, true)
	await wait(0.4)
	var in_ok: bool = panel.amb() and panel.pup() and panel.pup_shells.size() == n
	for slot in range(Game.main_slots(), Game.slot_count()):
		var u := Game.slot_unit(slot)
		var c := Game.slot_cell(slot)
		var sp: Sprite2D = panel.pup_shells[u]
		var want := Vector2.ZERO
		for cc in spec.cells:
			if int(cc.floor) == c.y and int(cc.col) == c.x:
				want = sp.position + Vector2(float(cc.x), float(cc.y))
		var cell: RoomV3Cell = panel.cells[slot]
		in_ok = in_ok and not cell.world_view
		var lp := cell.position - sp.position + Vector2(72, 48)
		_fold("ambulance pup: in the v3 interior each trailer room sits in its pup window", cell.position.is_equal_approx(want)
			and sp.texture.get_image().get_pixel(int(lp.x), int(lp.y)).a < 0.1, str(slot))
	_fold_flush()
	in_ok = in_ok and absf(panel._unit_top(0) + InteriorV3Panel.PUP_H - panel._world_h()) < 0.5 \
		and absf(panel._unit_top(-1) + panel._amb_h() - panel._world_h()) < 0.5
	await shot("ambulance_pup_interior")
	panel.close()
	_check("ambulance pup: v3 interior draws the pups behind the ambulance, both on the road line", in_ok)
	Dev.feature_set("ambulance_pup", false)
	await wait(0.3)
	_check("ambulance pup: switch off brings back the old trailers", not v.v2_pup_trailers() and not panel.pup() and v.v2_tshells.is_empty())
	Features.layers.dev = overrides
	Features.changed.emit()
	Game.s = old_state
	Game.rooms_changed.emit()
	Dev._vehicle_changed()
	await wait(0.3)
## MV-721 (switch road_train): two vehicles only, the ambulance (van) and the road train (rig); bus / train saves
## drive the road train, the road train research needs no bus, the GOD chassis row and the next-generation list show 2
func _road_train_test() -> void:
	var old_state: Dictionary = Game.s.duplicate(true)
	var overrides: Dictionary = Features.layers.dev.duplicate(true)
	Features.set_override("features", "road_train", true)
	Features.set_override("features", "decker", false)     # MV-736: the Decker joins the ladder in _decker_test
	Features.set_override("features", "rt_start_trailer", false)   # MV-753 has its own check below; these cover 0 trailers
	_check("road train: the ladder is the ambulance and the road train", Game.tier_order() == ["van", "rig"])
	Game.s.tier = "bus"
	var bus_ok := Game.tier() == "rig"
	Game.s.tier = "train"
	_check("road train: bus and train saves drive the road train", bus_ok and Game.tier() == "rig")
	_check("road train: named ROAD TRAIN, the van is Dr. Ren's ambulance", str(Game.vehicle_def().en) == "ROAD TRAIN" and str(Game.vehicle_def_for("van").en) == Data.VAN_AMBULANCE.en)
	Game.s.tier = "van"
	var mm := Meta.m()
	mm.perks = {}
	mm.legacy = 999
	Meta.add_blueprint("bp_rig")
	_check("road train: bus / train research hidden, road train researchable without the bus", Meta.perk_hidden("tier_bus") and Meta.perk_hidden("tier_train") 		and not Meta.can_buy("tier_bus", 999) and Meta.buy("tier_rig") and Meta.best_tier() == "rig" and not Meta.tier_unlocked("bus"))
	var t := Dev.road_train_preview()
	await wait(0.3)
	_check("road train: GOD drives the road train in place", t == "rig" and Game.tier() == "rig" and main.vehicle.room_views.size() == Game.slot_count())
	Dev.set_tier("bus")
	_check("road train: GOD cannot pick a removed vehicle", Game.tier() == "rig")
	await shot("road_train_rig")
	# the body is the lead trailer: 2 decks at Vault 1, 3 from the first floor-gain level, never more
	Features.set_override("features", "five_floors", true)
	_check("road train: body decks 2 -> 3 with the Vault, never 4", Game.floors_at(1) == 2 and Game.floors_at(Data.FLOOR_GAIN_LEVELS[0]) == 3 and Game.floors_at(6) == 3)
	var old_window := get_window().size
	get_window().size = Vector2i(405, 720)
	var panel: InteriorV3Panel = main.hud.panels.interior
	var shells_ok := true
	for lv in [1, 6]:
		for trailers in [0, Data.MAX_TRAILERS]:
			Dev.set_vault(lv)
			Dev.set_trailers(trailers)
			Dev.rooms_v3_open()
			await wait(0.4)
			shells_ok = shells_ok and panel.rt() and panel.rt_shells.size() == 1 + trailers
			var spec: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(InteriorV3Panel.RT_DIR + "shell.json"))
			for slot in Game.slot_count():
				var unit := Game.slot_unit(slot)
				var c := Game.slot_cell(slot)
				var sp: Sprite2D = panel.rt_shells[unit + 1]
				var key := "body" if unit < 0 else "trailer"
				var fl := str(Game.floors() if unit < 0 else Data.TRAILER_SLOTS / Data.ROOMS_PER_FLOOR)
				var want := Vector2.ZERO
				for cc in spec[key][fl].cells:
					if int(cc.floor) == c.y and int(cc.col) == c.x:
						want = sp.position + Vector2(float(cc.x), float(cc.y))
				shells_ok = shells_ok and (panel.cells[slot] as RoomV3Cell).position.is_equal_approx(want)
				# the window over the cell is cut out
				var img := sp.texture.get_image()
				var lp := (panel.cells[slot] as RoomV3Cell).position - sp.position + Vector2(72, 48)
				shells_ok = shells_ok and img.get_pixel(int(lp.x), int(lp.y)).a < 0.1
			if lv == 6 and trailers == Data.MAX_TRAILERS:
				await shot("road_train_interior_v3")
			panel.close()
	_check("road train: v3 interior draws the B-double shells, every room in its window (2/3 decks, 0/max trailers)", shells_ok)
	get_window().size = old_window
	# on the road (world v2): the B-double body with v3 cells, standing on the road, taps on the cells
	var v: Vehicle = main.vehicle
	Dev.set_trailers(0)
	var wf := Dev.road_train_world(2)
	await wait(0.4)
	var bottom := (v.v2_shell.position.y + v.v2_shell.texture.get_size().y) * Vehicle.V2_K
	var world_ok := wf == 2 and v.v2 and v.v2_rt() and (v.v2_shell.texture.resource_path.ends_with("road_train_v3/body_f2.png") or v.amb_on) \
		and v.v2_cells.size() == Game.main_slots() and v.wheels.is_empty() and absf(bottom - (Vehicle.ROAD_Y + 1.0)) < 0.5 \
		and is_equal_approx(v.v2_extra(), Vehicle.V2_W_RT - Vehicle.MAIN_W)
	for slot in Game.main_slots():
		var cl := Game.slot_cell(slot)
		var img := v.v2_shell.texture.get_image()
		var wc: RoomV3Cell = v.v2_cells[slot]
		var lp := wc.position - v.v2_shell.position + Vector2(72, 48)
		world_ok = world_ok and img.get_pixel(int(lp.x), int(lp.y)).a < 0.1 \
			and (wc.position * Vehicle.V2_K).is_equal_approx(v.slot_local_pos(slot)) and cl.y < 2
	await shot("road_train_world_f2")
	wf = Dev.road_train_world(3)
	Dev.set_trailers(Data.MAX_TRAILERS)
	await wait(0.4)
	world_ok = world_ok and wf == 3 and v.v2 and v.v2_shell.texture.get_size().y == 492.0
	await shot("road_train_world_f3")
	_check("road train: on the road (world v2) the B-double body carries the v3 rooms, on the road line, 2/3 decks", world_ok)
	# MV-721: the trailers behind it are the 2D red container shells, nose on the unit in front, no old drawbar / wheels
	var tr_ok := v.v2_rt_trailers() and v.v2_tshells.size() == Data.MAX_TRAILERS and v.wheels.is_empty() and v.v2_cells.size() == Game.slot_count()
	for k in v.v2_tshells.size():
		var tsp: Sprite2D = v.v2_tshells[k]
		var tb := (tsp.position.y + tsp.texture.get_size().y) * Vehicle.V2_K
		tr_ok = tr_ok and absf(tb - (Vehicle.ROAD_Y + 1.0)) < 0.5
	tr_ok = tr_ok and is_equal_approx(v.unit_x(0), Vehicle.V2_X + Vehicle.V2_W_RT) and is_equal_approx(v.unit_x(1) - v.unit_x(0), Vehicle.V2_TW_RT)
	for slot in range(Game.main_slots(), Game.slot_count()):
		var tc: RoomV3Cell = v.v2_cells[slot]
		var own: Sprite2D = v.v2_tshells[v.v2_tshells.size() - 1 - Game.slot_unit(slot)]
		var tlp := tc.position - own.position + Vector2(72, 48)
		_fold("road train: trailer cell sits in its container window", own.texture.get_image().get_pixel(int(tlp.x), int(tlp.y)).a < 0.1
			and (tc.position * Vehicle.V2_K).is_equal_approx(v.slot_local_pos(slot)) and v.cell_size(slot) == Vehicle.V2_CELL, str(slot))
	_fold_flush()
	_check("road train: on the road the trailers are the container shells on the road line, no gap, no old trailer wheels", tr_ok)
	# MV-740: shell clean-up (no see-through pinholes, the cab glass back, the lead trailer's rear closed, a frame round
	# every room window) and micro animations (tyres, landing legs, shock absorbers, lamps) on every unit
	var rt_spec: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(InteriorV3Panel.RT_DIR + "shell.json"))
	var clean_ok := true
	var frame_ok := true
	for kind in ["body", "trailer"]:
		for d in [2, 3]:                                  # (the road train body has 2 or 3 decks, RT_DECKS)
			var img: Image = (load(InteriorV3Panel.RT_DIR + "%s_f%d.png" % [kind, d]) as Texture2D).get_image()
			img.decompress()
			var dy: int = img.get_height() - 380
			if kind == "body":
				clean_ok = clean_ok and img.get_pixel(140, 245 + dy).a > 0.9 and img.get_pixel(693, 150).a > 0.9 \
					and img.get_pixel(360, 368 + dy).a == 0.0
			for y in range(100, img.get_height() - 1):      # 1 px slits between two opaque pixels (side to side)
				for x in range(1, img.get_width() - 1):
					if img.get_pixel(x, y).a == 0.0 and img.get_pixel(x - 1, y).a > 0.0 and img.get_pixel(x + 1, y).a > 0.0:
						var in_win := false                         # (a tyre is cut out and drawn on its own)
						for wx in AmbulanceMotion.spot(d, AmbulanceMotion.RT_DIR, "" if kind == "body" else "trailer").wheels:
							in_win = in_win or Vector2(x + 0.5, y + 0.5).distance_to(Vector2(float(wx[0]), float(wx[1]))) <= 24.0
						for cc in rt_spec[kind][str(d)].cells:
							in_win = in_win or Rect2i(int(cc.x), int(cc.y), 144, 96).has_point(Vector2i(x, y))
						clean_ok = clean_ok and in_win
			for cc in rt_spec[kind][str(d)].cells:
				var cx := int(cc.x)
				var cy := int(cc.y)
				frame_ok = frame_ok and img.get_pixel(cx + 72, cy - 1).v < 0.06 and img.get_pixel(cx - 1, cy + 48).v < 0.06 \
					and img.get_pixel(cx + 72, cy).a > 0.3 and img.get_pixel(cx + 72, cy + 48).a < 0.1
	_check("road train: no see-through pinholes, cab glass filled, rear ladder cage closed, no far-side leg shadow (2/3 decks + trailers)", clean_ok)
	_check("road train: every room window has a frame (black edge outside, inner shadow lip, clear middle)", frame_ok)
	var rt_anim := Dev.road_train_anim("drive")
	await wait(0.8)
	var rsp0 := v.amb.spin_frame()
	await wait(0.4)
	var units_ok := rt_anim and v.amb_on and v.amb.dir == AmbulanceMotion.RT_DIR and v.amb.tyres.size() == 6 \
		and v.rt_units.size() == Data.MAX_TRAILERS and v.amb.legs.size() == 1
	for m in v.rt_units:
		units_ok = units_ok and m.unit.begins_with("trailer") and m.tyres.size() == 3 and m.legs.size() == 1
	_check("road train: GOD drives it with animated tyres on every unit (6 + 3 per trailer) and landing legs", units_ok)
	_check("road train: tyres roll, legs cranked up while driving, headlight on", rsp0 != v.amb.spin_frame()
		and v.amb.legs_down() == 0.0 and v.rt_units[0].legs_down() == 0.0 and v.amb.lamp_alpha("head") > 0.2)
	# MV-740: unbroken air lines: with one trailer the lead trailer's lines run on into its nose art (no code hoses, no caps);
	# 4 code hoses join container trailers (checked with 2 when Data.MAX_TRAILERS allows it)
	var cp: RtCouplings = v.rt_couplings
	var hoses_ok := cp != null and cp.visible and cp.caps.is_empty() and cp.hoses.size() == 4 * (Data.MAX_TRAILERS - 1)
	_check("road train: air lines run unbroken from the lead trailer into the trailer (no shock absorbers on the tyres)", hoses_ok
		and not "shocks" in v.amb)
	# MV-762: the approved road train exterior mods (switch road_train_mods): parts on the body + trailer shells through
	# ShellMods, heavy suspension behind the tyres and the off-road tyre strips through AmbulanceMotion
	var rtm_none := Dev.road_train_mods(0)
	await wait(0.2)
	var rtm_max := Dev.road_train_mods(3)
	await wait(0.4)
	var gun3 := 0 if Combat.room_mode() else 1         # MV-727: no outside gun while the squad fights from the gunner room
	var broot := v.v2_shell.get_node_or_null(ShellMods.NODE) as Node2D
	var tsh: Sprite2D = null if v.v2_tshells.is_empty() else v.v2_tshells[0] as Sprite2D
	var troot: Node2D = null if tsh == null else tsh.get_node_or_null(ShellMods.NODE) as Node2D
	_check("road train mods: none = bare rig, all max = %d parts on body + trailer (%d / %d)" % [8 + gun3, rtm_none, rtm_max],
		rtm_none == 0 and rtm_max == 8 + gun3 and broot != null and broot.visible and troot != null and troot.visible
		and (broot.get_node("heater") as Sprite2D).texture.resource_path.ends_with("heater_L2.png")
		and (broot.get_node("armor_rail") as Sprite2D).texture.resource_path.ends_with("armor_rail_L3.png")
		and (broot.get_node("spike_ram") as Sprite2D).texture.resource_path.ends_with("spike_ram_L3.png")
		and troot.has_node("solar_covers_t") and troot.has_node("roof_turret") == (gun3 == 1))
	var clr: Array = ShellMods.meta(RoadTrainMods.DIR).get("_clear_turret", [0, 0, 1, 1])
	var timg: Image = Image.create_empty(1, 1, false, Image.FORMAT_RGBA8) if tsh == null else tsh.texture.get_image()
	_check("road train mods: the rear turret replaces the trailer's roof tyres + cans (cleared), on the last trailer only",
		gun3 == 0 or (timg.get_width() > int(clr[0]) + 40 and timg.get_pixel(int(clr[0]) + 40, int(clr[1]) + 40).a == 0.0))
	var und_ok := v.amb.wheel_lv == 3 and v.amb.under_part != null and v.amb.under_part.get_parent() == v.amb.wells \
		and v.amb.under_part.texture.resource_path.ends_with("suspension_L3.png") and v.amb.wells.get_index() < v.amb.tyres[0].get_index() \
		and (v.amb.tyres[0].texture as AtlasTexture).atlas.resource_path.ends_with("offroad_wheels_spin_L3.png")
	for m in v.rt_units:
		und_ok = und_ok and m.wheel_lv == 3 and m.under_part != null and m.under_part.texture.resource_path.ends_with("suspension_t_L3.png")
	_check("road train mods: heavy suspension behind every tyre group (body + trailer) and off-road tyres roll at L3", und_ok)
	await shot("road_train_mods_max")
	var rd := RoadTrainMods.DIR
	_check("road train mods: cab / chassis parts move a deck with the body (1/2/3 decks), roof parts stay on the roof",
		ShellMods.pos(rd, "spike_ram", 1, 3).y - ShellMods.pos(rd, "spike_ram", 1, 2).y == 112.0
		and ShellMods.pos(rd, "spike_ram", 1, 2).y - ShellMods.pos(rd, "spike_ram", 1, 1).y == 112.0
		and ShellMods.pos(rd, "heater", 2, 3) == ShellMods.pos(rd, "heater", 2, 2)
		and ShellMods.pos(rd, "roof_turret", 3, 3) == ShellMods.pos(rd, "roof_turret", 3, 2))
	Features.set_override("features", "road_train_mods", false)
	Features.changed.emit()
	await wait(0.3)
	_check("road train mods: switch off = the bare rig with stock tyres", not broot.visible and broot.get_child_count() == 0
		and v.amb.wheel_lv == 0 and v.amb.under_part == null and (tsh == null or not tsh.has_meta(RoadTrainMods.TEX0)))
	Features.set_override("features", "road_train_mods", true)
	Dev.road_train_mods(0)
	Dev.road_train_anim("drive")
	await wait(0.8)
	# MV-740 round 3: a trailer with another behind it ends in a B-link beam (no plate / tow hook / lit tail lamps), the last
	# one keeps the truck rear end; the beam reaches the canvas edge on the nose beam's rows so the joint is one steel line.
	# Parames 2026-11-10: first patch = 1 trailer (Data.MAX_TRAILERS), so the B-link shells are checked as files only
	var last: AmbulanceMotion = v.rt_units[0]
	var link_ok: bool = last.unit == "trailer" and last.glows.has("tail0") and Data.MAX_TRAILERS == 1 \
		and InteriorV3Panel.rt_trailer_kind(0, 2, 2) == "trailer_link" and InteriorV3Panel.rt_trailer_kind(0, 1, 2) == "trailer"
	for dk in [2, 3]:
		var li: Image = (load(InteriorV3Panel.RT_DIR + "trailer_link_f%d.png" % dk) as Texture2D).get_image()
		var ti: Image = (load(InteriorV3Panel.RT_DIR + "trailer_f%d.png" % dk) as Texture2D).get_image()
		li.decompress()
		ti.decompress()
		var bdy := li.get_height() - 380
		link_ok = link_ok and li.get_size() == ti.get_size() and li.get_pixel(499, 350 + bdy).a > 0.9 \
			and ti.get_pixel(0, 350 + bdy).a > 0.9 and li.get_pixel(460, 331 + bdy).r < 0.7 \
			and ti.get_pixel(4, 150).a > 0.9 and ti.get_pixel(4, 290 + bdy).a > 0.9
	_check("road train: one trailer max (first patch) with tail lamps, B-link shells ready, the nose has a full front post", link_ok)
	await shot("road_train_anim_drive")
	Dev.road_train_anim("brake")
	await wait(3.6)
	_check("road train: stopped -> the landing legs crank down onto the road", v.amb.legs_down() == 1.0 and v.rt_units[0].legs_down() == 1.0
		and v.amb.legs[0].position.y == float(v.amb.legs[0].get_meta("y0")))
	await shot("road_train_anim_parked")
	Dev.road_train_anim("park")
	v.debug_speed = -1.0
	Dev.set_trailers(0)
	await wait(0.3)
	_check("road train: no trailer behind -> the lead trailer's air lines end in coupler heads", v.rt_couplings.visible
		and v.rt_couplings.caps.size() == 2 and v.rt_couplings.hoses.is_empty())
	# Parames 2026-11-10: an older save with 2 trailers folds into 1; the rooms of the removed trailer move into empty cells
	# that stay (crew with them), else their build cost comes back as scrap
	var keep_rooms: Array = Game.s.rooms.duplicate(true)
	var keep_dw2: Array = Game.s.dwellers.duplicate(true)
	Dev.set_trailers(1)
	var rtype := ""
	for k in Data.ROOMS:
		if int(Data.ROOMS[k].get("cost", 0)) > 0:
			rtype = str(k)
			break
	var base_n: int = Game.s.rooms.size()
	for i in Data.TRAILER_SLOTS:
		Game.s.rooms.append({"type": rtype if i == 0 else "empty", "level": 1, "job": {}})
	Game.s.trailers = 2
	if not Game.s.dwellers.is_empty():
		Game.s.dwellers[0].room = base_n
	var empty_before := 0
	for i in base_n:
		if i != Data.ENGINE_SLOT and str(Game.s.rooms[i].type) == "empty" and (Game.s.rooms[i].get("build", {}) as Dictionary).is_empty():
			empty_before += 1
	var tscrap0 := float(Game.s.res.get("scrap", 0.0))
	var folded := Game.fit_trailers()
	var moved_ok := true
	if empty_before > 0:
		moved_ok = Game.s.dwellers.is_empty() or str(Game.s.rooms[int(Game.s.dwellers[0].room)].type) == rtype
	else:
		moved_ok = float(Game.s.res.get("scrap", 0.0)) > tscrap0
	_check("road train: a 2-trailer save folds into 1 trailer, the removed trailer's room is rehomed (or refunded)", folded
		and int(Game.s.trailers) == 1 and Game.trailers() == 1 and Game.s.rooms.size() == Game.slot_count() and moved_ok)
	Game.s.rooms = keep_rooms
	Game.s.dwellers = keep_dw2
	Game.s.trailers = 0
	Dev._vehicle_changed()
	# MV-753 (switch rt_start_trailer, Parames 2026-11-10): the road train comes with its trailer, a loaded road train
	# save without one gets it (empty rooms), it can't be unhitched; the ambulance starts without one; off = buy it
	var st_keep: Dictionary = Game.s.duplicate(true)
	Dev.rt_start_trailer(true)
	var st_load: bool = (Game.trailers() == 1 and Game.s.rooms.size() == Game.slot_count()
		and str(Game.s.rooms[Game.slot_count() - 1].type) == "empty")
	Dev.set_trailers(0)
	var st_keep1: bool = Game.trailers() == 1
	Game.s = {"meta": st_keep.get("meta", {}), "tier": "rig"}
	Game.setup_default_state(true, false)
	var st_new: bool = Game.tier() == "rig" and Game.trailers() == 1 and Game.s.rooms.size() == Game.slot_count()
	Game.s = {"meta": st_keep.get("meta", {}), "tier": "van"}
	Game.setup_default_state(true, false)
	var st_van: bool = Game.trailers() == 0 and Game.min_trailers() == 0
	Game.s = st_keep
	Dev._vehicle_changed()
	_check("road train: comes with its trailer (new run + loaded save), can't unhitch it; the ambulance starts with none",
		st_load and st_keep1 and st_new and st_van)
	await shot("road_train_start_trailer")
	Dev.rt_start_trailer(false)
	Dev.set_trailers(0)
	_check("road train: start-trailer switch off -> the trailer is bought again (0 trailers allowed)", Game.trailers() == 0
		and Game.min_trailers() == 0)
	Features.set_override("features", "world_v2", false)
	Features.set_override("features", "road_train", false)
	_check("road train: switch off brings back the 4-vehicle ladder", Game.tier_order() == Data.TIER_ORDER and str(Game.vehicle_def().en) == "18-WHEELER RIG")
	# an old 5-floor rig save becomes the 3-deck road train: rooms on removed floors move into empty cells, else scrap back
	Dev.set_trailers(0)
	Dev.set_vault(6)
	Game.fit_body()
	var n5 := Game.main_slots()
	for i in range(1, n5):
		Game.s.rooms[i] = {"type": "kitchen" if i < 9 and i != 5 else "empty", "level": 1, "job": {}, "build": {}}
	Game.s.rooms[n5 - 1] = {"type": "kitchen", "level": 2, "job": {}, "build": {}}
	Game.s.rooms[n5 - 2] = {"type": "kitchen", "level": 1, "job": {}, "build": {}}
	Game.s.dwellers[0].room = n5 - 1
	var scrap0 := float(Game.s.res.scrap)
	Features.set_override("features", "road_train", true)
	Game.fit_body(true)      # the load path: keep_used never keeps more than the road train's 3 decks
	_check("road train: an old 5-floor rig keeps its rooms (moved into an empty cell, crew with it), the rest refunded", n5 == 15 and Game.main_slots() == 9 			and str(Game.s.rooms[5].type) == "kitchen" and int(Game.s.rooms[5].level) == 2 and int(Game.s.dwellers[0].room) == 5 			and is_equal_approx(float(Game.s.res.scrap), scrap0 + float(Data.ROOMS.kitchen.cost)))
	Features.layers.dev = overrides
	Features.changed.emit()
	Game.s = old_state
	Game.rooms_changed.emit()
	Dev._vehicle_changed()
	await wait(0.3)








## MV-736 (switch decker): the Decker double-decker bus is the third vehicle (id bus) between the ambulance and the road
## train, researched with tier_bus, starts with 2 decks and gets the scrap 3rd deck at the first floor-gain Vault level
func _decker_test() -> void:
	var old_state: Dictionary = Game.s.duplicate(true)
	var overrides: Dictionary = Features.layers.dev.duplicate(true)
	Features.set_override("features", "road_train", true)
	Features.set_override("features", "decker", true)
	Features.set_override("features", "bastion", false)     # MV-738: Bastion joins the ladder in _bastion_test
	_check("decker: the ladder is ambulance, Decker, road train", Game.tier_order() == ["van", "bus", "rig"])
	Game.s.tier = "bus"
	_check("decker: a bus save drives the Decker, named DECKER BUS", Game.tier() == "bus" and str(Game.vehicle_def().en) == "DECKER BUS")
	Game.s.tier = "van"
	var mm := Meta.m()
	mm.perks = {}
	mm.legacy = 999
	Meta.add_blueprint("bp_bus")
	_check("decker: researched with tier_bus (shown, no other vehicle first), unlocks the bus for the next generation",
		not Meta.perk_hidden("tier_bus") and str(Meta.perk_def("tier_bus").en) == "DECKER BUS" and Meta.buy("tier_bus") and Meta.tier_unlocked("bus") and Meta.best_tier() == "bus")
	Features.set_override("features", "five_floors", true)
	Game.s.tier = "bus"
	_check("decker: 2 decks at the start, 3 from the first floor-gain level, never more", Game.floors_at(1) == 2 and Game.floors_at(Data.FLOOR_GAIN_LEVELS[0]) == 3 and Game.floors_at(6) == 3)
	Game.s.tier = "van"
	var n := Dev.decker_preview(2, false)
	await wait(0.3)
	_check("decker: GOD drives the Decker with 2 decks (6 rooms) in place", n == 2 and Game.tier() == "bus" and Game.main_slots() == 6 and main.vehicle.room_views.size() == Game.slot_count())
	var old_window := get_window().size
	get_window().size = Vector2i(405, 720)
	var panel: InteriorV3Panel = main.hud.panels.interior
	var spec: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(InteriorV3Panel.DK_DIR + "shell.json"))
	var shells_ok := true
	for d in [2, 3]:
		Dev.decker_preview(d, false)
		Dev.rooms_v3_open()
		await wait(0.4)
		var tex := panel.amb_shell.texture
		var nose := panel.amb_shell.get_node_or_null("Nose") as Sprite2D
		_fold("decker: no ambulance nose in the interior", nose == null or not nose.visible, str(d))
		shells_ok = shells_ok and panel.dk() and panel.amb() and panel.amb_shell.visible and tex.get_size() == Vector2(InteriorV3Panel.DK_W, 232.0 + 112.0 * (d - 1))
		var img := tex.get_image()
		for slot in Game.main_slots():
			var c := Game.slot_cell(slot)
			var want := Vector2.ZERO
			for cc in spec.floors[str(d)].cells:
				if int(cc.floor) == c.y and int(cc.col) == c.x:
					want = panel.amb_shell.position + Vector2(float(cc.x), float(cc.y))
			var cp := (panel.cells[slot] as RoomV3Cell).position
			var lp := cp - panel.amb_shell.position + Vector2(72, 48)
			shells_ok = shells_ok and cp.is_equal_approx(want) and img.get_pixel(int(lp.x), int(lp.y)).a < 0.1
		await shot("decker_interior_f%d" % d)
		panel.close()
	_fold_flush()
	_check("decker: v3 interior draws the bus shell, every room in its window (2 and 3 decks)", shells_ok)
	get_window().size = old_window
	var v: Vehicle = main.vehicle
	var world_ok := true
	for d in [2, 3]:
		Dev.decker_preview(d)
		await wait(0.4)
		var nose := v.v2_shell.get_node_or_null("Nose") as Sprite2D
		_fold("decker: no ambulance nose on the road", nose == null or not nose.visible, str(d))
		var bottom := (v.v2_shell.position.y + v.v2_shell.texture.get_size().y) * Vehicle.V2_K
		world_ok = world_ok and v.v2 and v.v2_dk() and (v.v2_shell.texture.resource_path.ends_with("decker_v3/shell_f%d.png" % d) \
			or (v.amb_on and v.amb.dir == AmbulanceMotion.DK_DIR and v.amb.floors == d)) \
			and v.v2_cells.size() == Game.main_slots() and absf(bottom - (Vehicle.ROAD_Y + 1.0)) < 0.5 \
			and is_equal_approx(v.v2_extra(), Vehicle.V2_W_DK - Vehicle.MAIN_W)
		var img := v.v2_shell.texture.get_image()
		for slot in Game.main_slots():
			var wc: RoomV3Cell = v.v2_cells[slot]
			var lp := wc.position - v.v2_shell.position + Vector2(72, 48)
			world_ok = world_ok and img.get_pixel(int(lp.x), int(lp.y)).a < 0.1 and (wc.position * Vehicle.V2_K).is_equal_approx(v.slot_local_pos(slot))
		await shot("decker_world_f%d" % d)
	_fold_flush()
	_check("decker: on the road (world v2) the bus carries the v3 rooms on the road line, 2 and 3 decks", world_ok)
	# MV-739: shell clean-up (plate in front of the headlight, stray pixels under the chassis / around the tyres) and
	# a steel frame around every room window
	var clean_ok := true
	var frame_ok := true
	for d in [2, 3]:
		var img: Image = (load(InteriorV3Panel.DK_DIR + "shell_f%d.png" % d) as Texture2D).get_image()
		img.decompress()
		var dy: int = 112 * (int(d) - 2)
		for y in range(253, 276):
			for x in range(0, 9):
				clean_ok = clean_ok and img.get_pixel(x, y + dy).a == 0.0
		for y in range(331 + dy, img.get_height()):
			for x in img.get_width():
				var near := false
				for wx in [62.5, 452.5, 504.5]:
					near = near or Vector2(x + 0.5, y + 0.5).distance_to(Vector2(wx, 310.0 + dy)) <= 23.0
				clean_ok = clean_ok and (near or img.get_pixel(x, y).a == 0.0)
		var spec2: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(InteriorV3Panel.DK_DIR + "shell.json"))
		for cc in spec2.floors[str(d)].cells:
			var cx := int(cc.x)
			var cy := int(cc.y)
			frame_ok = frame_ok and img.get_pixel(cx + 72, cy - 1).v < 0.06 and img.get_pixel(cx - 1, cy + 48).v < 0.06 \
				and img.get_pixel(cx + 72, cy).a > 0.3 and img.get_pixel(cx + 72, cy + 48).a < 0.1
		for x in range(300, 480):             # roof rail band and the gap between the cables / chassis: see-through
			clean_ok = clean_ok and img.get_pixel(x, 30).is_equal_approx(Color8(46, 44, 48)) == false
		clean_ok = clean_ok and img.get_pixel(16, 264 + dy).get_luminance() > 0.7      # MV-739 PixelLab headlight lens
	_check("decker: no plate over the headlight, no stray pixels under the chassis / around the tyres (2 and 3 decks)", clean_ok)
	_check("decker: every room window has a frame (black edge outside, inner shadow lip, clear middle)", frame_ok)
	# MV-739: micro animations on the road (switch vehicle_anim): tyres roll with the speed, lights, flickering sign
	var anim_ok := Dev.decker_anim("drive")
	await wait(0.6)
	var sp0 := v.amb.spin_frame()
	var sign_seen := false
	for i in 10:
		await wait(0.1)
		sign_seen = sign_seen or v.amb.sign_alpha() > 0.1
	_check("decker: GOD drives the Decker with its own animated tyres (3 axles), its sign lit", anim_ok and v.amb_on
		and v.amb.dir == AmbulanceMotion.DK_DIR and v.amb.tyres.size() == 3 and sign_seen)
	_check("decker: tyres roll and the headlight / tail lamps are on while driving", sp0 != v.amb.spin_frame()
		and v.amb.lamp_alpha("head") > 0.2 and v.amb.lamp_alpha("tail0") > 0.1 and v.amb.flag == null)
	var sw_seen := {}
	for i in 12:
		await wait(0.08)
		sw_seen[v.amb.swing_frame()] = true
	_check("decker: the loose cables under the floor swing while driving (%d frames seen)" % sw_seen.size(),
		v.amb.swings.size() == 1 and sw_seen.size() >= 3)
	await shot("decker_anim_drive")
	# MV-744: the 9 DEPOT sign is a status board (switch decker_sign) + air horn / raid siren (switch decker_horn)
	var sign_ok := Dev.decker_sign("RAID!", "raid")
	await wait(0.3)
	_check("decker sign: GOD puts RAID! on the sign, the blank face covers 9 DEPOT, the baked glyphs stay dark",
		sign_ok and v.amb.sign_line() == "RAID!" and v.amb.tick_face.visible and not v.amb.sign_lit.visible
		and v.amb.tick_text.region_rect.size == Vector2(44, DeckerSign.GLYPH_H))
	await shot("decker_sign_raid")
	Dev.decker_sign("NEXT STOP: HOPE", "cheer")
	await wait(0.4)
	var rx0 := v.amb.tick_text.region_rect.position.x
	await wait(0.5)
	_check("decker sign: a line longer than the face scrolls (%.0f -> %.0f px)" % [rx0, v.amb.tick_text.region_rect.position.x],
		v.amb.sign_line() == "NEXT STOP: HOPE" and v.amb.tick_text.region_rect.position.x > rx0)
	var keep_res: Dictionary = (Game.s.res as Dictionary).duplicate()
	var keep_phase: String = Threat.phase
	Game.s.res.water = 0.0
	Threat.phase = "raid"
	var al := DeckerSign.alerts()
	_check("decker sign: alerts = raid first, then low water (%s)" % str(al), al.size() >= 2 and str(al[0][0]) == "RAID!"
		and str(al[0][1]) == "raid" and al.any(func(a): return str(a[0]) == "WATER LOW"))
	Threat.phase = keep_phase
	Game.s.res = keep_res
	_check("decker sign: font draws every character of the cheerful lines, 6 px per glyph",
		DeckerSign.CHEERS.all(func(t: String): return Array(t.split("")).all(func(c: String): return DeckerSign.FONT.has(c)))
		and DeckerSign.text_image("RAID!").get_width() == 29)
	var happy_on := Game.decker_sign_happy()
	Features.set_override("features", "decker_sign", false)
	var happy_off := Game.decker_sign_happy()
	Features.set_override("features", "decker_sign", true)
	_check("decker sign: lifts crew happiness a little (+%.0f), nothing with the switch off" % happy_on, happy_on > 0.0
		and happy_on <= 5.0 and happy_off == 0.0)
	_check("decker horn: air horn + raid siren are in the sound set, on for the Decker",
		"air_horn" in Sound.SFX and "bus_siren" in Sound.SFX and ResourceLoader.exists(Sound.SFX_DIR + "air_horn.wav")
		and ResourceLoader.exists(Sound.SFX_DIR + "bus_siren.wav") and Sound.decker_horn_on())
	# MV-760: the approved exterior mods drawn on the Decker (switch decker_mods), children of the shell sprite
	var mods_none := Dev.decker_mods(0)
	await wait(0.2)
	var mods_max := Dev.decker_mods(3)
	await wait(0.3)
	var mroot := v.v2_shell.get_node_or_null(ShellMods.NODE) as Node2D
	var gun := 0 if Combat.room_mode() else 1          # MV-727: no outside gun while the squad fights from the gunner room
	_check("decker mods: none = only the roof solar panels, all max = %d parts (%d / %d)" % [6 + gun, mods_none, mods_max],
		mods_none == 1 and mods_max == 6 + gun and mroot != null and mroot.visible
		and (mroot.get_node("heater") as Sprite2D).texture.resource_path.ends_with("heater_L2.png")
		and (mroot.get_node("solar") as Sprite2D).texture.resource_path.ends_with("solar_L3.png")
		and (mroot.get_node("rad_shield") as Sprite2D).texture.resource_path.ends_with("rad_shield_L2.png"))
	await shot("decker_mods_max")
	_check("decker mods: body parts move down one deck on 3 decks, roof parts stay on the roof, parts sit at their spot",
		DeckerMods.pos("spike_ram", 1, 3).y - DeckerMods.pos("spike_ram", 1, 2).y == 112.0
		and DeckerMods.pos("heater", 1, 3) == DeckerMods.pos("heater", 1, 2)
		and (mroot.get_node("spike_ram") as Node2D).position == DeckerMods.pos("spike_ram", 3, Game.floors()))
	Features.set_override("features", "decker_mods", false)
	Features.changed.emit()
	await wait(0.2)
	_check("decker mods: switch off = the bare bus", not mroot.visible and mroot.get_child_count() == 0)
	Features.set_override("features", "decker_mods", true)
	Dev.decker_mods(0)
	Dev.decker_anim("brake")
	await wait(1.6)
	_check("decker: braking to a stop lights the brake lamp", v.amb.lamp_alpha("tail0") > 0.7)
	Dev.decker_anim("park")
	await wait(0.4)
	v.debug_speed = -1.0
	Features.set_override("features", "decker", false)
	_check("decker: switch off = 2 vehicles again, a Decker save drives the road train, research hidden",
		Game.tier_order() == ["van", "rig"] and Game.tier() == "rig" and Meta.perk_hidden("tier_bus"))
	Features.layers.dev = overrides
	Features.changed.emit()
	Game.s = old_state
	Game.rooms_changed.emit()
	Dev._vehicle_changed()
	await wait(0.3)


## MV-738 (switch bastion): Bastion 42-B, the ex-army 8x8 command truck, is the other pick of the Decker's research:
## one tier_bus research unlocks both, the next generation picks one; 2 -> 3 decks like the Decker, heavier + more armour
func _bastion_test() -> void:
	var old_state: Dictionary = Game.s.duplicate(true)
	var overrides: Dictionary = Features.layers.dev.duplicate(true)
	Features.set_override("features", "road_train", true)
	Features.set_override("features", "decker", true)
	Features.set_override("features", "bastion", true)
	_check("bastion: the ladder is ambulance, Decker, Bastion, road train", Game.tier_order() == ["van", "bus", "bastion", "rig"])
	var dk := Game.vehicle_def_for("bus")
	var bs := Game.vehicle_def_for("bastion")
	_check("bastion: named BASTION 42-B, same decks as the Decker, heavier with much more hull",
		str(bs.en) == "BASTION 42-B" and int(bs.floors) == int(dk.floors) and float(bs.weight) > float(dk.weight) and float(bs.hull) >= float(dk.hull) + 80.0)
	Game.s.tier = "van"
	var mm := Meta.m()
	mm.perks = {}
	mm.legacy = 999
	Meta.add_blueprint("bp_bus")
	_check("bastion: not unlocked before the research", not Meta.tier_unlocked("bastion") and not Meta.tier_unlocked("bus"))
	_check("bastion: the one tier_bus research unlocks both picks, the Decker stays the default",
		str(Meta.perk_def("tier_bus").en) == "DECKER / BASTION" and Meta.buy("tier_bus") and Meta.tier_unlocked("bus") and Meta.tier_unlocked("bastion") and Meta.best_tier() == "bus")
	Features.set_override("features", "five_floors", true)
	Game.s.tier = "bastion"
	_check("bastion: 2 decks at the start, 3 from the first floor-gain level, never more", Game.tier() == "bastion" and Game.floors_at(1) == 2 and Game.floors_at(Data.FLOOR_GAIN_LEVELS[0]) == 3 and Game.floors_at(6) == 3)
	# next generation picks the Bastion
	Game.s.tier = "van"
	Meta.next_generation([], "bastion")
	await wait(0.3)
	_check("bastion: the next generation can pick the Bastion (2 decks, 6 rooms, its hull bonus)",
		Game.tier() == "bastion" and Game.main_slots() == 6 and Game.hull_max() >= 100.0 + float(bs.hull))
	var n := Dev.bastion_preview(2, false)
	await wait(0.3)
	_check("bastion: GOD drives Bastion with 2 decks in place", n == 2 and Game.tier() == "bastion" and main.vehicle.room_views.size() == Game.slot_count())
	var old_window := get_window().size
	get_window().size = Vector2i(405, 720)
	var panel: InteriorV3Panel = main.hud.panels.interior
	var spec: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(InteriorV3Panel.BS_DIR + "shell.json"))
	var shells_ok := true
	for d in [2, 3]:
		Dev.bastion_preview(d, false)
		Dev.rooms_v3_open()
		await wait(0.4)
		var tex := panel.amb_shell.texture
		shells_ok = shells_ok and panel.dk() and panel.amb_shell.visible and tex.resource_path.ends_with("bastion_v3/shell_f%d.png" % d) \
			and tex.get_size() == Vector2(InteriorV3Panel.DK_W, 232.0 + 112.0 * (d - 1))
		var img := tex.get_image()
		# MV-738 round 2 (tools/art/bastion/cleanup.py): the roof rail runs unbroken from the front end post to the rear
		# ladder (the old inpaint seam at x 499 cut it), and no PixelLab backdrop colour is left on the roof
		var rail := true
		var backdrop := 0
		for x in range(160, 600):
			rail = rail and img.get_pixel(x, 28).a > 0.5 and img.get_pixel(x, 29).a > 0.5
			for y in 36:
				if y >= 27 and y <= 31:
					continue   # the rail tube's dark underside is close to the backdrop colour by design
				var c := img.get_pixel(x, y)
				if c.a > 0.5 and absf(c.r8 - 46) + absf(c.g8 - 44) + absf(c.b8 - 48) <= 6:
					backdrop += 1
		_fold("bastion: roof rail unbroken to the ladder, no backdrop pockets on the roof", rail and backdrop == 0, "%d decks, %d backdrop px" % [d, backdrop])
		for slot in Game.main_slots():
			var c := Game.slot_cell(slot)
			var want := Vector2(-1, -1)
			for cc in spec.floors[str(d)].cells:
				if int(cc.floor) == c.y and int(cc.col) == c.x:
					want = panel.amb_shell.position + Vector2(float(cc.x), float(cc.y))
			var cp := (panel.cells[slot] as RoomV3Cell).position
			var lp := cp - panel.amb_shell.position + Vector2(72, 48)
			_fold("bastion: v3 interior room sits in its cut-out window", cp.is_equal_approx(want) and img.get_pixel(int(lp.x), int(lp.y)).a < 0.1, "%d decks slot %d" % [d, slot])
		await shot("bastion_interior_f%d" % d)
		panel.close()
	_fold_flush()
	_check("bastion: v3 interior draws the Bastion shell (2 and 3 decks)", shells_ok)
	get_window().size = old_window
	var v: Vehicle = main.vehicle
	var world_ok := true
	for d in [2, 3]:
		Dev.bastion_preview(d)
		await wait(0.4)
		var bottom := (v.v2_shell.position.y + v.v2_shell.texture.get_size().y) * Vehicle.V2_K
		world_ok = world_ok and v.v2 and v.v2_dk() and (v.v2_shell.texture.resource_path.ends_with("bastion_v3/shell_f%d.png" % d) \
			or (v.amb_on and v.amb.dir == AmbulanceMotion.BS_DIR and v.amb.floors == d)) \
			and v.v2_cells.size() == Game.main_slots() and absf(bottom - (Vehicle.ROAD_Y + 1.0)) < 0.5
		var img := v.v2_shell.texture.get_image()
		for slot in Game.main_slots():
			var wc: RoomV3Cell = v.v2_cells[slot]
			var lp := wc.position - v.v2_shell.position + Vector2(72, 48)
			world_ok = world_ok and img.get_pixel(int(lp.x), int(lp.y)).a < 0.1 and (wc.position * Vehicle.V2_K).is_equal_approx(v.slot_local_pos(slot))
		await shot("bastion_world_f%d" % d)
	_check("bastion: on the road (world v2) the truck carries the v3 rooms on the road line, 2 and 3 decks", world_ok)
	# MV-738 round 3 (cleanup.py + anim.py): no pinholes in the body, a frame round every room window, the solar array
	# on deck 2, and the micro animations on the road (4 tyres roll, headlamp / tail lamps, solar glint)
	var art_ok := true
	for d in [2, 3]:
		var img: Image = (load(InteriorV3Panel.BS_DIR + "shell_f%d.png" % d) as Texture2D).get_image()
		var dy: int = 112 * (int(d) - 2)
		for cc in (spec.floors[str(d)].cells as Array):
			var x0 := int(cc.x)
			var y0 := int(cc.y)
			_fold("bastion: every room window has a frame (black edge outside, clear middle)", img.get_pixel(x0 - 1, y0 + 40).get_luminance() < 0.08
				and img.get_pixel(x0 + 72, y0 - 1).get_luminance() < 0.08 and img.get_pixel(x0 + 72, y0 + 48).a < 0.1, "%d decks %d,%d" % [d, x0, y0])
		var solar := img.get_pixel(104, 56 + dy + 12)
		art_ok = art_ok and solar.a > 0.9 and solar.b > solar.r + 0.08 and img.get_pixel(41, 271 + dy - 1).get_luminance() > 0.7
		art_ok = art_ok and img.get_pixel(612, 277 + dy).a > 0.9 and img.get_pixel(232, 300 + dy).a > 0.9   # old hitch / chassis pinholes
	_fold_flush()
	_check("bastion: solar array on the box front at deck 2, code headlamp, hitch and chassis pinholes filled (2 and 3 decks)", art_ok)
	var anim_ok := Dev.bastion_anim("drive")
	await wait(0.6)
	var sp0 := v.amb.spin_frame()
	await wait(0.4)
	_check("bastion: GOD drives the Bastion with its own animated tyres (4), headlamp and tail lamp on", anim_ok and v.amb_on
		and v.amb.dir == AmbulanceMotion.BS_DIR and v.amb.tyres.size() == 4 and sp0 != v.amb.spin_frame()
		and v.amb.lamp_alpha("head") > 0.2 and v.amb.lamp_alpha("tail0") > 0.1 and v.amb.glint != null)
	await shot("bastion_anim_drive")
	Dev.bastion_anim("brake")
	await wait(0.3)
	Features.set_override("features", "bastion", false)
	_check("bastion: switch off = a Bastion save drives the Decker, ladder without it", Game.tier() == "bus" and not Game.tier_order().has("bastion"))
	Game.s.hull = 99999.0
	Game.clamp_parked_hull()
	_check("bastion: parked (switch off) = a Bastion save's hull is cut to the Decker's max on load (MV-764)", is_equal_approx(float(Game.s.hull), Game.hull_max()))
	Features.layers.dev = overrides
	Features.changed.emit()
	Game.s = old_state
	Game.rooms_changed.emit()
	Dev._vehicle_changed()
	await wait(0.3)


## MV-718: HD lore bosses replace the old biome bosses (names + art), walk / attack / strike clips
func _bosses_v2_test() -> void:
	var cv: CombatView = main.combat_view
	Features.set_override("features", "bosses_v2", true)
	_no_events()
	Dev.kill_enemies()
	await wait(0.4)
	var meta := BossesV2.meta()
	var sheets_ok := meta.size() == 6
	for b in Combat.BOSSES:
		var m: Dictionary = meta.get(b, {})
		sheets_ok = sheets_ok and not m.is_empty() and Combat.BOSSES_V2.has(b)
		if m.is_empty():
			continue
		var sf := BossesV2.frames(b)
		for clip in ["walk", "attack", "strike"]:
			sheets_ok = sheets_ok and sf.get_frame_count(clip) == int(m.frames[clip]) and sf.get_frame_count(clip) >= 6
			var t := sf.get_frame_texture(clip, 0)
			sheets_ok = sheets_ok and t != null and t.get_width() == int(m.fw) and t.get_height() == int(m.fh)
	_check("bosses v2: 6 biome bosses, each with walk + attack + strike sheets of the stated size", sheets_ok)
	var names_ok: bool = Combat.boss_def("industrial").th == "หัวหน้าคนงาน" and Combat.boss_def("metro").en == "WARDEN-9"
	names_ok = names_ok and Combat.boss_def("swamp").base == Combat.BOSSES.swamp.base and Combat.boss_def("acid_matron").en == "ACID MATRON"
	Features.set_override("features", "bosses_v2", false)
	names_ok = names_ok and Combat.boss_def("industrial").th == Combat.BOSSES.industrial.th and not Combat.boss_def("industrial").has("v2")
	Features.set_override("features", "bosses_v2", true)
	_check("bosses v2: new names over the same stats, wave mutants unchanged, switch off = old names", names_ok)
	# this biome's checkpoint boss walks in with the HD sheets at the crew pixel scale, inside the fight zone
	Dev.bosses_v2_preview("on")
	await _wait_for(func(): return not Combat.enemies.is_empty() and cv.enemy_nodes.has(int(Combat.enemies[0].id)), 5.0)
	var boss: CombatView.EnemyActor = null
	for e in Combat.enemies:
		if bool(e.boss):
			e.max = 1.0e9      # keep it alive for the screenshot
			e.hp = 1.0e9
			boss = cv.enemy_nodes.get(int(e.id))
	var k := BossesV2.scale()
	var node_ok := boss != null and boss.boss_v2 and boss.spr.scale == Vector2(k, k) and boss.spr.animation == "walk"
	_check("bosses v2: checkpoint boss drawn with the HD sheets at x%.2f" % k, node_ok)
	await wait(4.0)    # entrance + walk to its stop spot
	await shot("bosses_v2_" + Combat.biome_id())
	var zone_ok := boss != null and boss.sprite_rect().end.x <= CombatView.fight_right() + 1.0
	_check("bosses v2: the boss's back stays inside the fight zone", zone_ok)
	var atk_ok := boss != null
	if boss:
		boss.attack()
		atk_ok = boss.spr.animation == "attack" and not boss.spr.sprite_frames.get_animation_loop("attack")
		await boss.spr.animation_finished
		atk_ok = atk_ok and boss.spr.animation == "walk"
		Dev.tune_set("bosses_v2.fx", 0.0)
		boss.attack()
		atk_ok = atk_ok and boss.spr.animation == "strike"
		Dev.tune_set("bosses_v2.fx", null)
	_check("bosses v2: attack clip (with FX, or strike without FX by tune) plays once, then the walk loop", atk_ok)
	# switch off: the old sprite comes back
	Dev.kill_enemies()
	await wait(0.4)
	Dev.bosses_v2_preview("off")
	await _wait_for(func(): return not Combat.enemies.is_empty() and cv.enemy_nodes.has(int(Combat.enemies[0].id)), 5.0)
	var old_ok := true
	for e in Combat.enemies:
		if bool(e.boss):
			var n = cv.enemy_nodes.get(int(e.id))
			old_ok = n != null and not n.boss_v2 and str(e.boss_v2) == ""
	_check("bosses v2: switch off = old boss sprite", old_ok)
	Features.set_override("features", "bosses_v2", null)
	Dev.kill_enemies()
	await wait(0.4)
	await _bosses_v2_only_part()


## MV-772: boss waves bring only the 6 new biome bosses; switch off = the old roaming mutant rotation
func _bosses_v2_only_part() -> void:
	var cv: CombatView = main.combat_view
	var b0: int = int(Game.s.biome)
	var l0: int = int(Game.s.get("lap", 0))
	var only_ok := true
	var old_seen := {}
	for b in Data.BIOMES.size():
		Game.s.biome = b
		Game.s.lap = 1     # deep enough that every old mutant would be unlocked
		for w in range(10, 210, 10):
			Features.set_override("features", "bosses_v2_only", true)
			var id := Combat.pick_wave_boss(w)
			var d := Combat.boss_def(id)
			_fold("new bosses only: boss wave brings this biome's new boss", id == Combat.biome_id() and not Combat.WAVE_BOSSES.has(id) and str(d.get("v2", "")) == id, "biome %d wave %d -> %s" % [b, w, id])
			Features.set_override("features", "bosses_v2_only", false)
			var old := Combat.pick_wave_boss(w)
			if Combat.WAVE_BOSSES.has(old):
				old_seen[old] = true
	_fold_flush()
	_check("new bosses only: switch off = old mutant bosses rotate in again", old_seen.size() >= 4)
	Features.set_override("features", "bosses_v2", false)
	Features.set_override("features", "bosses_v2_only", true)
	_check("new bosses only: needs bosses_v2 (old art off = old rotation)", not Combat.new_bosses_only())
	Features.set_override("features", "bosses_v2", null)
	Features.set_override("features", "bosses_v2_only", null)
	_check("new bosses only: on by default", Combat.new_bosses_only())
	Game.s.biome = b0
	Game.s.lap = l0
	# GOD button: the next boss wave's boss walks in with the HD art
	Dev.new_bosses_only(true)
	await _wait_for(func(): return not Combat.enemies.is_empty() and cv.enemy_nodes.has(int(Combat.enemies[0].id)), 5.0)
	var god_ok := false
	for e in Combat.enemies:
		if bool(e.boss):
			god_ok = str(e.boss_v2) == Combat.biome_id() and not bool(e.warlord)
	_check("new bosses only: GOD button spawns this biome's new boss as a wave boss", god_ok)
	Features.set_override("features", "bosses_v2_only", null)
	Features.set_override("features", "bosses_v2", null)
	Dev.kill_enemies()
	await wait(0.4)


## MV-714: v2 enemies (crew-density sheets, move + attack clips, 3 per biome with one flyer)
func _enemies_v2_test() -> void:
	var cv: CombatView = main.combat_view
	Features.set_override("features", "enemies_v2", true)
	_no_events()
	Dev.kill_enemies()
	await wait(0.4)
	var meta := EnemiesV2.meta()
	var sheets_ok := meta.size() == 18
	for mob in meta:
		var m: Dictionary = meta[mob]
		var sf := EnemiesV2.frames(mob)
		for clip in ["walk", "attack"]:
			sheets_ok = sheets_ok and sf.get_frame_count(clip) == 8
			var t := sf.get_frame_texture(clip, 0)
			sheets_ok = sheets_ok and t != null and t.get_width() == int(m.fw) and t.get_height() == int(m.fh)
		sheets_ok = sheets_ok and Combat.MOBS.has(mob)
	_check("enemies v2: 18 mobs, each with 8-frame move + attack sheets of the stated size", sheets_ok)
	var roster_ok := true
	for b in Combat.BIOME_MOBS_V2:
		var kinds := {}
		var air := 0
		for mob in Combat.biome_mobs(b):
			if kinds.has(mob):
				continue
			var k: String = Combat.V2_KIND.get(mob, Combat.MOBS[mob].kind)
			kinds[mob] = k
			air += 1 if k == "air" else 0
		roster_ok = roster_ok and kinds.size() == 3 and air == 1
		for mob in kinds:
			roster_ok = roster_ok and meta.has(mob)
	_check("enemies v2: every biome roster = 3 v2 mobs with exactly 1 flyer", roster_ok)
	# walk this biome's three in, check they use the v2 sheets at the crew pixel scale
	Dev.enemies_v2_parade("biome")
	await _wait_for(func(): return cv.enemy_nodes.size() >= 3, 5.0)
	await wait(0.5)
	var nodes_ok := cv.enemy_nodes.size() >= 3
	var k := EnemiesV2.scale()
	var one: CombatView.EnemyActor = null
	for e in Combat.enemies:
		var n = cv.enemy_nodes.get(int(e.id))
		if n == null:
			continue
		nodes_ok = nodes_ok and n.v2 and n.spr.scale == Vector2(k, k) and n.spr.animation == "walk"
		nodes_ok = nodes_ok and (str(e.kind) == "air") == bool(EnemiesV2.info(str(e.mob)).air)
		one = n
	_check("enemies v2: biome parade drawn with v2 sheets at x%.2f, flyers in the air" % k, nodes_ok)
	for e in Combat.enemies:
		e.max = 1.0e9      # keep them alive for the screenshot
		e.hp = 1.0e9
	await wait(3.0)    # let them reach their stop spots behind the truck
	await shot("enemies_v2_biome")
	var atk_ok := one != null
	if one:
		one.attack()
		atk_ok = one.spr.animation == "attack" and not one.spr.sprite_frames.get_animation_loop("attack")
		await one.spr.animation_finished
		atk_ok = atk_ok and one.spr.animation == "walk"    # (it may attack again right after: real hits replay it)
	_check("enemies v2: attack clip plays once, then back to the move loop", atk_ok)
	# switch off = old roster + old sprites, bosses never use v2
	Dev.kill_enemies()
	await wait(0.4)
	Features.set_override("features", "enemies_v2", false)
	var off_ok := Combat.biome_mobs("tundra") == Combat.BIOME_MOBS.tundra
	off_ok = off_ok and not EnemiesV2.use_for({"mob": "rad_rat"})
	Features.set_override("features", "enemies_v2", true)
	off_ok = off_ok and not EnemiesV2.use_for({"mob": "scorpion", "boss": true}) and EnemiesV2.use_for({"mob": "scorpion"})
	_check("enemies v2: switch off = old roster/sprites, bosses keep their own art", off_ok)
	Features.set_override("features", "enemies_v2", null)
	Dev.kill_enemies()
	await wait(0.4)
