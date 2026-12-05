extends Node
## Autoload: save (user://save.json) per DESIGN-fa.md §4.5, economy, garage, upgrades.

const SAVE_PATH = "user://save.json"
const FA_DIGITS = ["۰","۱","۲","۳","۴","۵","۶","۷","۸","۹"]
# DESIGN §3.2: id, name, price(coins), top km/h, 0-100 time s, handling bar, brake bar
const CARS = [
	{"id":"pars","name":"سدان کلاسیک «پارس»","price":0,"top":160.0,"t100":10.5,"handling":5,"brake":5,"models":["res://assets/cars/sedan_car_quaternius.glb","res://assets/cars/pars.glb"]},
	{"id":"kara","name":"وانت «کارا»","price":8000,"top":150.0,"t100":11.5,"handling":4,"brake":6,"models":["res://assets/cars/pickup_truck_quaternius.glb","res://assets/cars/kara.glb"]},
	{"id":"raad","name":"ماسل «رعد»","price":25000,"top":210.0,"t100":6.8,"handling":5,"brake":5,"models":["res://assets/cars/car_concept_khronos.glb","res://assets/cars/raad.glb"]},
	{"id":"shahin","name":"اسپرت «شاهین»","price":60000,"top":260.0,"t100":4.5,"handling":8,"brake":8,"models":["res://assets/cars/sports_car_quaternius.glb","res://assets/cars/hatchback_kaylousberg.glb","res://assets/cars/shahin.glb"]},
]
# DESIGN §2.4: 8 paints, free
const PAINTS = [
	{"name":"قرمز غروب","color":Color("C1272D")},
	{"name":"سفید شنی","color":Color("EDE6D6")},
	{"name":"سرمه‌ای شب","color":Color("1D3557")},
	{"name":"مشکی براق","color":Color("111111")},
	{"name":"زرد تاکسی","color":Color("F2B705")},
	{"name":"سبز زیتونی","color":Color("5A7247")},
	{"name":"آبی آسمانی","color":Color("3E7CB1")},
	{"name":"بنفش غروب","color":Color("6C3483")},
]
const UPGRADE_MAX = 5
const UPGRADE_COSTS = [800, 1500, 2500, 4000, 6500]  # DESIGN §3.3 cost to REACH level 1..5

var cash: int = 5000
var total_distance: float = 0.0
var total_near_miss: int = 0
var owned: Array = ["pars"]
var selected_car: int = 0
var selected_mode: String = "endless"
var paint_idx: Dictionary = {}
var upgrades: Dictionary = {}
var best_distance: float = 0.0
var settings: Dictionary = {"music_on":false,"music_vol":50,"ambient_on":true,"ambient_vol":30,"engine_on":true,"engine_vol":50,"sfx_on":true,"tilt_on":false,"quality":"medium","vibration_on":true}
# legacy alias used by menu sound toggle
var sound_on: bool = false

func _ready() -> void:
	load_save()

static func fa_num(v) -> String:
	var s = str(v)
	var out = ""
	for ch in s:
		if ch >= "0" and ch <= "9":
			out += FA_DIGITS[int(ch)]
		elif ch == ",":
			out += "٬"
		else:
			out += ch
	return out

static func fa_money(v: int) -> String:
	var s = str(absi(v))
	var grouped = ""
	while s.length() > 3:
		grouped = "٬" + s.substr(s.length()-3) + grouped
		s = s.substr(0, s.length()-3)
	return fa_num(s + grouped) + " سکه"

func car_paint(car_id: String) -> int:
	return int(paint_idx.get(car_id, 0))

func car_upgrades(car_id: String) -> Dictionary:
	if not upgrades.has(car_id):
		upgrades[car_id] = {"engine":0,"handling":0,"brake":0}
	return upgrades[car_id]

func upgrade_cost(level: int) -> int:
	if level >= UPGRADE_MAX: return -1
	return UPGRADE_COSTS[level]

## DESIGN §3.3/§9: engine +3% top & -3% t100 per level; handling +4%/lvl; brake +6%/lvl
func effective_stats(car: Dictionary) -> Dictionary:
	var u = car_upgrades(car["id"])
	var el = int(u["engine"]); var hl = int(u["handling"]); var bl = int(u["brake"])
	var t100 = float(car["t100"]) * (1.0 - 0.03 * el)
	return {
		"top": float(car["top"]) * (1.0 + 0.03 * el),
		"a_max": 27.78 / maxf(t100, 0.5),
		"t100": t100,
		"handling_bar": int(car["handling"]),
		"brake_bar": int(car["brake"]),
		"yaw_rate": 35.0 * (0.8 + 0.04 * int(car["handling"])) * (1.0 + 0.04 * hl),
		"brake_decel": 7.0 * (0.7 + 0.03 * int(car["brake"])) * (1.0 + 0.06 * bl),
		"handling_mult": 1.0 + 0.04 * hl,
	}

func save_game() -> void:
	var cars_data = {}
	for c in CARS:
		cars_data[c["id"]] = {"owned": owned.has(c["id"]), "color": car_paint(c["id"]), "upgrades": car_upgrades(c["id"])}
	var data = {"version":1,"cash":cash,"selected_car":CARS[selected_car]["id"],"selected_mode":selected_mode,
		"best_distance_endless":best_distance,"total_distance":total_distance,"total_near_miss":total_near_miss,
		"cars":cars_data,"settings":settings,"sound_on":sound_on}
	var f = FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if f: f.store_string(JSON.stringify(data))

func load_save() -> void:
	if not FileAccess.file_exists(SAVE_PATH): return
	var f = FileAccess.open(SAVE_PATH, FileAccess.READ)
	if not f: return
	var parsed = JSON.parse_string(f.get_as_text())
	if typeof(parsed) != TYPE_DICTIONARY:
		DirAccess.rename_absolute(ProjectSettings.globalize_path(SAVE_PATH), ProjectSettings.globalize_path(SAVE_PATH) + ".bak")
		return
	cash = int(parsed.get("cash", cash))
	total_distance = float(parsed.get("total_distance", 0.0))
	total_near_miss = int(parsed.get("total_near_miss", 0))
	best_distance = float(parsed.get("best_distance_endless", parsed.get("best_distance", 0.0)))
	selected_mode = str(parsed.get("selected_mode", "endless"))
	sound_on = bool(parsed.get("sound_on", false))
	if parsed.has("settings"):
		for k in parsed["settings"]: settings[k] = parsed["settings"][k]
	if parsed.has("cars"):
		owned.clear()
		for i in CARS.size():
			var cd = parsed["cars"].get(CARS[i]["id"], null)
			if cd != null:
				if bool(cd.get("owned", false)): owned.append(CARS[i]["id"])
				paint_idx[CARS[i]["id"]] = int(cd.get("color", 0))
				upgrades[CARS[i]["id"]] = cd.get("upgrades", {"engine":0,"handling":0,"brake":0})
			if str(parsed.get("selected_car","pars")) == CARS[i]["id"]:
				selected_car = i
	elif parsed.has("owned"):
		owned = parsed["owned"]
		selected_car = int(parsed.get("selected_car", 0))
		paint_idx = parsed.get("paint_idx", {})
		upgrades = parsed.get("upgrades", {})
	if owned.is_empty(): owned = ["pars"]
