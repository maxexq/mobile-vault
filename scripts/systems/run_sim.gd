class_name RunSim
extends RefCounted
## MV-787: run mode P1 vertical slice (design MV-786, "Roguelite รถพยาบาล"), switch "run_mode".
## One run = one act (Industrial for P1): a branching node map of LAYERS layers, a short real-time drive between
## nodes, and a boss at the end. Dr. Ren's ambulance picks up patients, keeps them alive, and delivers them to
## hospitals: the score is the lives saved. TRIAGE-9 (the triage model Ren wrote, lore MV-613) recommends who to
## take and who to leave; every time the player goes against it Ren's conscience moves (feeds the endings later).
## Pure logic, no nodes: RunPanel draws it and the autotest drives it with auto_step(). Seeded, so a seed replays
## the same map, patients and fights. The run itself lives only in memory in P1; the account totals go in
## Game.s.run_meta (cloud-synced with the save).

const LAYERS := 10                 # layer 0 = start, LAYERS-1 = the boss
const BIOME := "industrial"
const BOSS_KEY := "junk_foreman"

## patient conditions: the supply that treats it, seconds per severity step, how long treatment takes
const CONDS := {
	"trauma": {"th": "บาดแผลฉกรรจ์", "en": "Trauma", "supply": "bandage", "step": 26.0, "treat": 10.0, "icon": "medkit"},
	"infection": {"th": "ติดเชื้อ", "en": "Infection", "supply": "antibiotic", "step": 38.0, "treat": 14.0, "icon": "pill"},
	"radiation": {"th": "พิษรังสี", "en": "Radiation", "supply": "antirad", "step": 34.0, "treat": 12.0, "icon": "radaway"},
	"burn": {"th": "แผลไหม้", "en": "Burns", "supply": "bandage", "step": 30.0, "treat": 12.0, "icon": "medkit"},
	"bleeding": {"th": "ตกเลือดภายใน", "en": "Internal bleeding", "supply": "surgery", "step": 20.0, "treat": 16.0, "icon": "stimpack"},
	"fever": {"th": "ไข้ไม่ทราบสาเหตุ", "en": "Unknown fever", "supply": "", "step": 40.0, "treat": 0.0, "icon": "thermo"},
}
const SUPPLIES := {
	"bandage": {"th": "ผ้าพันแผล", "icon": "medkit"},
	"antibiotic": {"th": "ยาปฏิชีวนะ", "icon": "pill"},
	"antirad": {"th": "ยาแก้รังสี", "icon": "radaway"},
	"surgery": {"th": "ชุดผ่าตัด", "icon": "stimpack"},
}
const SEV := ["คงที่", "หนัก", "วิกฤต"]
## hidden until Ren diagnoses: a carrier infects a bed-mate, a raider spy makes the next raid stronger, a VIP is worth 2
const SECRETS := {"carrier": "พาหะเชื้อ", "spy": "สายลับโจร", "vip": "คนสำคัญ"}
const FIRST := ["สมชาย", "มานี", "ชูใจ", "ปิติ", "วีระ", "นงนุช", "บุญมี", "ดวงใจ", "อารี", "ประเสริฐ", "สายสุนีย์", "ทองดี",
	"จันทร์เพ็ญ", "เกียรติ", "ลำดวน", "สมศรี", "อนันต์", "ผกา", "ยุทธ", "มาลัย"]

## node types: weight on layers 1..LAYERS-2, icon, Thai name
const NODES := {
	"patient": {"w": 30.0, "icon": "people", "th": "ผู้ป่วยข้างทาง"},
	"event": {"w": 24.0, "icon": "chat", "th": "เหตุการณ์"},
	"raid": {"w": 20.0, "icon": "rifle", "th": "โจรดักปล้น"},
	"rest": {"w": 12.0, "icon": "wrench", "th": "จุดพัก / อู่"},
	"hospital": {"w": 14.0, "icon": "heal", "th": "โรงพยาบาล"},
	"boss": {"w": 0.0, "icon": "skull", "th": "บอส"},
	"start": {"w": 0.0, "icon": "play", "th": "จุดเริ่ม"},
}
## the three starting rooms (v3 art ids) and what a level does
const ROOMS := ["medical", "kitchen", "rear_gunner"]
const ROOM_TH := {"medical": "ห้องพยาบาล", "kitchen": "ครัว", "rear_gunner": "ป้อมยิงท้าย"}
const UPGRADE_COST := [0, 0, 14, 26]      # scrap to reach level 2 / 3

## road events: image = EventArt id, two choices; a choice is {th, res:{...}} or a crew check {role, ok, bad}
const EVENTS := [
	{"id": "cache", "img": "cache", "th": "กล่องเสบียงทหารใต้ซากรถบรรทุก", "choices": [
		{"th": "งัดเปิด (เสียเวลา ผู้ป่วยแย่ลง)", "res": {"bandage": 2, "antibiotic": 1, "scrap": 4}, "worsen": 8.0},
		{"th": "ขับผ่านไป", "res": {}}]},
	{"id": "gas", "img": "gas", "th": "ปั๊มน้ำมันร้าง มีเสียงอะไรในห้องเก็บของ", "choices": [
		{"th": "ดูดน้ำมันจากถังใต้ดิน", "res": {"fuel": 4}, "risk": {"chance": 0.35, "hull": -12, "th": "มีตัวอะไรพุ่งออกมา รถโดนกระแทก"}},
		{"th": "เก็บแค่เศษเหล็กหน้าร้าน", "res": {"scrap": 5}}]},
	{"id": "survivor", "img": "survivor", "th": "ผู้รอดชีวิตโบกรถ ขอยาให้ลูกที่ไข้ขึ้น", "choices": [
		{"th": "ให้ยาปฏิชีวนะ 1 ขวด", "res": {"antibiotic": -1, "conscience": 1}, "need": {"antibiotic": 1}},
		{"th": "ขอโทษ แล้วขับต่อ", "res": {"triage": 1}}]},
	{"id": "trader", "img": "trader", "th": "คาราวานพ่อค้าเร่ ขอแลกของ", "choices": [
		{"th": "แลกเหล็ก 8 กับชุดผ่าตัด 1", "res": {"scrap": -8, "surgery": 1}, "need": {"scrap": 8}},
		{"th": "แลกเหล็ก 6 กับยาแก้รังสี 2", "res": {"scrap": -6, "antirad": 2}, "need": {"scrap": 6}}]},
	{"id": "radstorm", "img": "radstorm", "th": "พายุรังสีกำลังมา", "choices": [
		{"th": "ฝ่าไปเลย", "res": {"hull": -8}, "worsen": 6.0},
		{"th": "จอดหลบใต้สะพาน (เสียน้ำมัน)", "res": {"fuel": -2}}]},
	{"id": "signal", "img": "signal", "th": "สัญญาณ 104.7 บอกพิกัดคลังยาเก่า", "choices": [
		{"th": "แวะไปตามพิกัด", "res": {"bandage": 1, "antirad": 1, "surgery": 1, "fuel": -1}},
		{"th": "ไม่ไว้ใจ ขับต่อ", "res": {}}]},
	{"id": "dog", "img": "dog", "th": "หมาบาดเจ็บนอนข้างทาง", "choices": [
		{"th": "ทำแผลให้ (ผ้าพันแผล 1)", "res": {"bandage": -1, "conscience": 1, "food": 2}, "need": {"bandage": 1}},
		{"th": "ปล่อยไว้", "res": {}}]},
	{"id": "acid", "img": "acid", "th": "ฝนกรดตกหนัก ถนนเป็นหลุม", "choices": [
		{"th": "ขับช้าๆ", "res": {"fuel": -1}, "worsen": 5.0},
		{"th": "เร่งฝ่าไป", "res": {"hull": -10}}]},
]

var run_seed := 0
var rng := RandomNumberGenerator.new()
var layers: Array = []          # layers[i] = Array of node dicts {id, layer, type, next: [ids], col}
var cur := -1                    # id of the node we are at (or left from while driving)
var nodes: Dictionary = {}       # id -> node
var phase := "map"               # map | drive | node | end
var target := -1                 # node we drive to
var drive_t := 0.0
var drive_len := 25.0
var res := {}                    # fuel scrap food hull bandage antibiotic antirad surgery
var rooms := {}                  # room id -> level
var crew: Array = []             # [{id: lore id, role}]
var patients: Array = []
var next_pid := 1
var offer: Array = []            # patients waiting at a patient node
var event: Dictionary = {}       # the road event at an event node
var log_lines: Array = []
var lives := 0
var lost := 0                    # patients who died aboard
var conscience := 0              # went against TRIAGE-9 (or gave away supplies)
var triage := 0                  # followed TRIAGE-9
var won := false
var over := false
var boss_hp := 0.0
var node_done := false           # the current node's choice has been made
var _food_t := 0.0
## false for bot sims (GOD balance): the run is not added to Game.s.run_meta
var record := true


func _init(p_seed: int = 0) -> void:
	run_seed = p_seed if p_seed != 0 else (int(Time.get_ticks_usec() % 2147483647) | 1)
	rng.seed = run_seed
	drive_len = Features.num("run.drive_sec", 25.0)
	res = {"fuel": int(Features.num("run.start_fuel", 12.0)), "scrap": 10, "food": 6, "hull": 100,
		"bandage": 2, "antibiotic": 1, "antirad": 0, "surgery": 0}
	rooms = {"medical": 1, "kitchen": 1, "rear_gunner": 1}
	crew = [{"id": "ren", "role": "หมอ / คนขับ"}, {"id": "clara", "role": "พยาบาล"}, {"id": "fah", "role": "พลยิง"}]
	_make_map()
	cur = int(layers[0][0].id)
	phase = "map"
	say("หมอเร็นออกรถจากเขตอุตสาหกรรม เป้าหมาย: ส่งคนให้ถึง Last Light")


# ------------------------------------------------------------------ map
func _make_map() -> void:
	layers = []
	nodes = {}
	var nid := 0
	for li in LAYERS:
		var row: Array = []
		var n := 1 if li == 0 or li == LAYERS - 1 else rng.randi_range(2, 3)
		for c in n:
			var t := "start" if li == 0 else ("boss" if li == LAYERS - 1 else _roll_type(li))
			var node := {"id": nid, "layer": li, "type": t, "next": [], "col": c, "of": n}
			row.append(node)
			nodes[nid] = node
			nid += 1
		layers.append(row)
	# guarantee: a hospital in the middle and one right before the boss, a patient stop early
	_force(rng.randi_range(4, 5), "hospital")
	_force(LAYERS - 2, "hospital")
	_force(1, "patient")
	# edges: each node to 1-2 nodes of the next row, every next node reachable
	for li in LAYERS - 1:
		var a: Array = layers[li]
		var b: Array = layers[li + 1]
		for i in a.size():
			var fa := float(i) / maxf(1.0, a.size() - 1)
			var j := int(round(fa * (b.size() - 1)))
			_link(a[i], b[j])
			if rng.randf() < 0.45 and b.size() > 1:
				_link(a[i], b[clampi(j + (1 if rng.randf() < 0.5 else -1), 0, b.size() - 1)])
		for j in b.size():
			var has := false
			for n in a:
				if (n.next as Array).has(int(b[j].id)):
					has = true
			if not has:
				_link(a[int(round(float(j) / maxf(1.0, b.size() - 1) * (a.size() - 1)))], b[j])


func _roll_type(li: int) -> String:
	var total := 0.0
	for k in NODES:
		if k == "hospital" and li < 3:
			continue
		total += float(NODES[k].w)
	var r := rng.randf() * total
	for k in NODES:
		if k == "hospital" and li < 3:
			continue
		r -= float(NODES[k].w)
		if r <= 0.0 and float(NODES[k].w) > 0.0:
			return k
	return "patient"


func _force(li: int, t: String) -> void:
	var row: Array = layers[li]
	for n in row:
		if n.type == t:
			return
	row[rng.randi_range(0, row.size() - 1)].type = t


func _link(a: Dictionary, b: Dictionary) -> void:
	if not (a.next as Array).has(int(b.id)):
		(a.next as Array).append(int(b.id))


func node(id: int) -> Dictionary:
	return nodes.get(id, {})


func choices() -> Array:
	if phase != "map":
		return []
	var out := []
	for id in node(cur).get("next", []):
		out.append(node(int(id)))
	return out


func layer() -> int:
	return int(node(cur).get("layer", 0))


# ------------------------------------------------------------------ driving
func go(id: int) -> bool:
	if phase != "map" or not (node(cur).get("next", []) as Array).has(id):
		return false
	if int(res.fuel) <= 0:
		res.hull = int(res.hull) - 15
		say("น้ำมันหมด ต้องเข็นรถ ตัวถัง -15")
		if _check_dead():
			return true
	else:
		res.fuel = int(res.fuel) - 1
	target = id
	phase = "drive"
	drive_t = 0.0
	return true


## advance the drive (and everything that happens aboard while driving) by dt seconds
func tick(dt: float) -> void:
	if phase != "drive" or over:
		return
	var step := minf(dt, drive_len - drive_t)
	drive_t += step
	_aboard(step)
	if drive_t >= drive_len - 0.0001 and not over:
		_arrive()


func drive_frac() -> float:
	return clampf(drive_t / maxf(0.01, drive_len), 0.0, 1.0)


func _aboard(dt: float) -> void:
	var med := int(rooms.medical)
	var speed := 1.0 + 0.35 * (med - 1)
	# kitchen: a meal every 30 s per level slows everyone's decline a bit (meals are spent by stabilize)
	_food_t += dt * int(rooms.kitchen)
	while _food_t >= 30.0:
		_food_t -= 30.0
		res.food = int(res.food) + 1
	for p in patients.duplicate():
		if p.healed:
			continue
		if p.treating:
			p.treat_t = float(p.treat_t) + dt * speed
			if float(p.treat_t) >= float(CONDS[p.cond].treat):
				p.treating = false
				p.healed = true
				say("%s หายดีแล้ว พร้อมส่งโรงพยาบาล" % p.name)
			continue
		p.timer = float(p.timer) - dt
		if float(p.timer) <= 0.0:
			_worsen(p)
	# a hidden carrier infects one bed-mate once
	for p in patients:
		if str(p.secret) == "carrier" and not p.known and not p.healed and not p.get("spread", false) and rng.randf() < dt / 40.0:
			p.spread = true
			for q in patients:
				if q != p and not q.healed and q.cond != "infection":
					q.cond = "infection"
					q.timer = minf(float(q.timer), float(CONDS.infection.step))
					say("%s ติดเชื้อจาก %s (พาหะที่ยังไม่ได้ตรวจ)" % [q.name, p.name])
					break


func _worsen(p: Dictionary) -> void:
	p.sev = int(p.sev) + 1
	if int(p.sev) > 2:
		patients.erase(p)
		lost += 1
		say("%s เสียชีวิตบนรถ (%s)" % [p.name, CONDS[p.cond].th])
		return
	p.timer = float(CONDS[p.cond].step)
	say("%s อาการ%s" % [p.name, SEV[int(p.sev)]])


func _arrive() -> void:
	cur = target
	target = -1
	phase = "node"
	node_done = false
	offer = []
	event = {}
	var n := node(cur)
	match str(n.type):
		"patient":
			var k := rng.randi_range(2, 3)
			for i in k:
				offer.append(_new_patient())
			say("พบผู้ป่วย %d คนข้างทาง" % k)
		"event":
			event = EVENTS[rng.randi_range(0, EVENTS.size() - 1)]
		"raid":
			say("โจรตั้งด่านขวางทาง!")
		"boss":
			boss_hp = 100.0
			say("Junk Foreman ขวางทางเข้า Last Light!")
		"hospital":
			say("ถึงโรงพยาบาลสนาม")
		"rest":
			say("แวะอู่ซ่อมข้างทาง")


# ------------------------------------------------------------------ patients
func _new_patient() -> Dictionary:
	var keys := CONDS.keys()
	var cond: String = keys[rng.randi_range(0, keys.size() - 1)]
	var sev := 0 if rng.randf() < 0.55 else (1 if rng.randf() < 0.75 else 2)
	if layer() <= 2:
		sev = mini(sev, 1)
	var secret := ""
	var r := rng.randf()
	if r < 0.12:
		secret = "carrier"
	elif r < 0.22:
		secret = "spy"
	elif r < 0.34:
		secret = "vip"
	var real := cond
	if cond == "fever":
		var pool := ["infection", "radiation", "bleeding"]
		real = pool[rng.randi_range(0, pool.size() - 1)]
	var p := {"pid": next_pid, "name": FIRST[rng.randi_range(0, FIRST.size() - 1)], "cond": cond, "real": real,
		"sev": sev, "timer": float(CONDS[cond].step) * rng.randf_range(0.7, 1.0), "secret": secret, "known": false,
		"treating": false, "treat_t": 0.0, "healed": false, "age": rng.randi_range(6, 78)}
	next_pid += 1
	return p


func beds() -> int:
	return 1 + int(rooms.medical)


func free_beds() -> int:
	return beds() - patients.size()


func value(p: Dictionary) -> int:
	return 2 if str(p.secret) == "vip" and p.known else 1


## TRIAGE-9's cold number: expected lives per supply spent, the higher the better
func t9_score(p: Dictionary) -> float:
	var surv: float = [0.95, 0.7, 0.35][clampi(int(p.sev), 0, 2)]
	var supply: String = CONDS[p.cond].supply
	var cost := 1.0
	if supply == "":
		cost = 1.6     # unknown cause: diagnosis first
	elif int(res.get(supply, 0)) <= 0:
		cost = 3.0     # nothing to treat it with yet
	return surv * float(value(p)) / cost


## the patient TRIAGE-9 would take from the offer (-1 = none: no free bed)
func t9_pick() -> int:
	if offer.is_empty():
		return -1
	var best: Dictionary = offer[0]
	for p in offer:
		if t9_score(p) > t9_score(best):
			best = p
	return int(best.pid)


## TRIAGE-9's choice of who to leave behind when the beds are full (the lowest score aboard)
func t9_drop() -> int:
	var worst := {}
	for p in patients:
		if not p.healed and (worst.is_empty() or t9_score(p) < t9_score(worst)):
			worst = p
	return int(worst.get("pid", -1))


func _find(arr: Array, pid: int) -> Dictionary:
	for p in arr:
		if int(p.pid) == pid:
			return p
	return {}


func patient(pid: int) -> Dictionary:
	return _find(patients, pid)


## take a patient from the offer into a free bed; going against TRIAGE-9's pick moves the conscience
func take(pid: int) -> bool:
	var p := _find(offer, pid)
	if p.is_empty() or free_beds() <= 0:
		return false
	if pid == t9_pick():
		triage += 1
	else:
		conscience += 1
	offer.erase(p)
	patients.append(p)
	say("รับ %s ขึ้นรถ (%s, %s)" % [p.name, CONDS[p.cond].th, SEV[int(p.sev)]])
	return true


## leave a patient aboard at the roadside to free a bed
func leave(pid: int) -> bool:
	var p := patient(pid)
	if p.is_empty() or phase == "drive":
		return false
	if pid == t9_drop():
		triage += 1
	else:
		conscience += 1
	patients.erase(p)
	if str(p.secret) == "spy" and p.known:
		say("ทิ้งสายลับ %s ไว้ข้างทาง" % p.name)
	else:
		say("ทิ้ง %s ไว้ข้างทาง" % p.name)
	return true


func diagnose(pid: int) -> bool:
	var p := patient(pid)
	if p.is_empty() or p.known:
		return false
	p.known = true
	if p.cond == "fever":
		p.cond = p.real
		p.timer = minf(float(p.timer), float(CONDS[p.cond].step))
		say("ตรวจ %s: จริงๆ คือ%s" % [p.name, CONDS[p.cond].th])
	if str(p.secret) != "":
		say("ตรวจ %s พบว่าเป็น%s" % [p.name, SECRETS[p.secret]])
	return true


func can_treat(p: Dictionary) -> bool:
	var supply: String = CONDS[p.cond].supply
	return not p.healed and not p.treating and supply != "" and int(res.get(supply, 0)) > 0


func treat(pid: int) -> bool:
	var p := patient(pid)
	if p.is_empty() or not can_treat(p):
		return false
	var supply: String = CONDS[p.cond].supply
	res[supply] = int(res[supply]) - 1
	p.treating = true
	p.treat_t = 0.0
	say("เริ่มรักษา %s (%s)" % [p.name, SUPPLIES[supply].th])
	return true


## a meal and a blanket: +10 s before the next decline
func stabilize(pid: int) -> bool:
	var p := patient(pid)
	if p.is_empty() or p.healed or p.treating or int(res.food) <= 0:
		return false
	res.food = int(res.food) - 1
	p.timer = float(p.timer) + 10.0
	return true


# ------------------------------------------------------------------ nodes
func event_ok(i: int) -> bool:
	if event.is_empty() or i < 0 or i >= (event.choices as Array).size():
		return false
	var need: Dictionary = event.choices[i].get("need", {})
	for k in need:
		if int(res.get(k, 0)) < int(need[k]):
			return false
	return true


func pick_event(i: int) -> bool:
	if phase != "node" or node_done or not event_ok(i):
		return false
	var c: Dictionary = event.choices[i]
	_apply(c.get("res", {}))
	if c.has("worsen"):
		for p in patients:
			if not p.healed and not p.treating:
				p.timer = float(p.timer) - float(c.worsen)
				if float(p.timer) <= 0.0:
					_worsen(p)
	if c.has("risk") and rng.randf() < float(c.risk.chance):
		_apply({"hull": int(c.risk.hull)})
		say(str(c.risk.th))
	say("เลือก: " + str(c.th))
	node_done = true
	_check_dead()
	return true


func _apply(d: Dictionary) -> void:
	for k in d:
		match str(k):
			"conscience":
				conscience += int(d[k])
			"triage":
				triage += int(d[k])
			_:
				res[k] = maxi(0, int(res.get(k, 0)) + int(d[k]))
	res.hull = mini(int(res.hull), 100)


func gun_power() -> float:
	var p := 6.0 + 7.0 * int(rooms.rear_gunner) + 2.0 * crew.size()
	return p


func raid_power() -> float:
	var p := 10.0 + 3.2 * layer()
	for q in patients:
		if str(q.secret) == "spy":
			p += 7.0
	return p


## fight the raiders: the difference in power is hull damage; winning pays scrap. Shakes the patients a little.
func fight() -> bool:
	if phase != "node" or node_done or str(node(cur).type) != "raid":
		return false
	var mine := gun_power() * rng.randf_range(0.8, 1.2)
	var theirs := raid_power() * rng.randf_range(0.8, 1.2)
	var dmg := int(clampf(theirs - mine * 0.6, 4.0, 40.0))
	res.hull = int(res.hull) - dmg
	var loot := 3 + rng.randi_range(0, 4) + int(layer() / 2.0)
	res.scrap = int(res.scrap) + loot
	say("ยิงสู้! ตัวถัง -%d ได้เหล็ก %d" % [dmg, loot])
	_shake(4.0)
	node_done = true
	_check_dead()
	return true


func flee() -> bool:
	if phase != "node" or node_done or str(node(cur).type) != "raid":
		return false
	res.fuel = maxi(0, int(res.fuel) - 2)
	var dmg := 0 if rng.randf() < 0.5 else rng.randi_range(4, 10)
	res.hull = int(res.hull) - dmg
	say("เหยียบหนี น้ำมัน -2" + (" ตัวถัง -%d" % dmg if dmg > 0 else ""))
	_shake(6.0)
	node_done = true
	_check_dead()
	return true


func _shake(sec: float) -> void:
	for p in patients.duplicate():
		if not p.healed and not p.treating:
			p.timer = float(p.timer) - sec
			if float(p.timer) <= 0.0:
				_worsen(p)


## one round against the act boss: the gun hits it, it hits the hull; call until the boss or the run falls
func boss_round() -> bool:
	if phase != "node" or node_done or str(node(cur).type) != "boss":
		return false
	var hit := gun_power() * rng.randf_range(0.9, 1.3) * 0.65
	boss_hp = maxf(0.0, boss_hp - hit)
	var dmg := int(rng.randf_range(7.0, 12.0))
	res.hull = int(res.hull) - dmg
	say("ยิงใส่บอส %d · ตัวถัง -%d" % [int(hit), dmg])
	_shake(3.0)
	if _check_dead():
		return true
	if boss_hp <= 0.0:
		node_done = true
		say("Junk Foreman ล้มแล้ว! ประตู Last Light เปิด")
		_finish(true)
	return true


func repair() -> bool:
	if phase != "node" or node_done or str(node(cur).type) != "rest" or int(res.scrap) < 6:
		return false
	res.scrap = int(res.scrap) - 6
	res.hull = mini(100, int(res.hull) + 30)
	say("ซ่อมตัวถัง +30")
	node_done = true
	return true


func upgrade_cost(room: String) -> int:
	var lv := int(rooms.get(room, 1))
	return UPGRADE_COST[lv + 1] if lv < 3 else -1


func upgrade(room: String) -> bool:
	var c := upgrade_cost(room)
	if phase != "node" or node_done or str(node(cur).type) != "rest" or c < 0 or int(res.scrap) < c:
		return false
	res.scrap = int(res.scrap) - c
	rooms[room] = int(rooms[room]) + 1
	say("อัปเกรด%s เป็น L%d" % [ROOM_TH[room], int(rooms[room])])
	node_done = true
	return true


## hand every healed patient to the hospital; also trade scrap for supplies there
func deliver() -> int:
	if phase != "node" or str(node(cur).type) != "hospital":
		return 0
	var n := 0
	for p in patients.duplicate():
		if p.healed:
			lives += value(p)
			n += value(p)
			patients.erase(p)
	if n > 0:
		say("ส่งผู้ป่วยถึงมือหมอ +%d ชีวิต" % n)
	return n


func buy(supply: String) -> bool:
	if phase != "node" or str(node(cur).type) != "hospital" or int(res.scrap) < 5 or not SUPPLIES.has(supply):
		return false
	res.scrap = int(res.scrap) - 5
	res[supply] = int(res[supply]) + 1
	return true


## leave the node (back to the map). Patient / event / raid nodes need their choice first.
func can_leave() -> bool:
	if phase != "node":
		return false
	match str(node(cur).type):
		"event", "raid":
			return node_done
		"boss":
			return false
	return true


func leave_node() -> bool:
	if not can_leave():
		return false
	offer = []
	phase = "map"
	return true


func _check_dead() -> bool:
	if int(res.hull) <= 0 and not over:
		res.hull = 0
		say("ตัวถังพัง รถพยาบาลหยุดนิ่งกลางทาง")
		_finish(false)
		return true
	return false


func _finish(win: bool) -> void:
	over = true
	won = win
	phase = "end"
	if win:
		# Last Light takes everyone still alive aboard
		for p in patients:
			lives += value(p)
		patients = []
	_record_meta()


func _record_meta() -> void:
	if not record or Game.s.is_empty():
		return
	var m: Dictionary = Game.s.get("run_meta", {})
	m["runs"] = int(m.get("runs", 0)) + 1
	m["wins"] = int(m.get("wins", 0)) + (1 if won else 0)
	m["lives"] = int(m.get("lives", 0)) + lives
	m["best"] = maxi(int(m.get("best", 0)), lives)
	m["conscience"] = int(m.get("conscience", 0)) + conscience
	m["triage"] = int(m.get("triage", 0)) + triage
	Game.s["run_meta"] = m


static func meta() -> Dictionary:
	return Game.s.get("run_meta", {}) if not Game.s.is_empty() else {}


func say(t: String) -> void:
	log_lines.append(t)
	if log_lines.size() > 40:
		log_lines.pop_front()


# ------------------------------------------------------------------ bot (autotest / GOD autoplay)
## one sensible action; returns false when nothing is left to do (run over)
func auto_step() -> bool:
	if over:
		return false
	match phase:
		"map":
			var best := {}
			for n in choices():
				if best.is_empty() or _bot_want(n) > _bot_want(best):
					best = n
			return go(int(best.id))
		"drive":
			_bot_care()
			tick(5.0)
			return true
		"node":
			_bot_care()
			match str(node(cur).type):
				"patient":
					while free_beds() > 0 and not offer.is_empty():
						take(t9_pick())
				"event":
					var pick := 1
					for i in (event.choices as Array).size():
						if event_ok(i) and not (event.choices[i] as Dictionary).has("risk") and not (event.choices[i] as Dictionary).has("worsen"):
							pick = i
							break
					if not event_ok(pick):
						pick = 0 if event_ok(0) else 1
					pick_event(pick)
				"raid":
					if gun_power() >= raid_power() * 0.8 or int(res.fuel) < 4:
						fight()
					else:
						flee()
				"boss":
					return boss_round()
				"rest":
					if int(res.hull) < 60:
						repair()
					elif upgrade_cost("rear_gunner") > 0 and int(res.scrap) >= upgrade_cost("rear_gunner"):
						upgrade("rear_gunner")
					elif upgrade_cost("medical") > 0:
						upgrade("medical")
				"hospital":
					deliver()
					for s in ["bandage", "antibiotic"]:
						if int(res[s]) < 2:
							buy(s)
			return leave_node()
	return false


func _bot_want(n: Dictionary) -> float:
	match str(n.type):
		"hospital":
			return 3.0 if patients.any(func(p): return p.healed) else 1.0
		"patient":
			return 2.5 if free_beds() > 0 else 0.5
		"rest":
			return 2.8 if int(res.hull) < 55 else 1.2
		"raid":
			return 0.8 if int(res.hull) > 50 else 0.2
		"event":
			return 1.5
	return 1.0


func _bot_care() -> void:
	for p in patients:
		if p.healed:
			continue
		if not p.known:
			diagnose(int(p.pid))
		if can_treat(p):
			treat(int(p.pid))
		elif not p.treating and float(p.timer) < 8.0 and int(p.sev) == 2:
			stabilize(int(p.pid))
	for p in patients.duplicate():
		if str(p.secret) == "spy" and p.known and phase == "node":
			leave(int(p.pid))
