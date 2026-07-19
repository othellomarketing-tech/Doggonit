extends Node
## BreedManager — Data-driven breed configuration loader (autoload).
##
## Loads breed profiles from data/breeds/breeds.json and provides
## lookup by breed ID. New breeds are added by appending to the JSON file —
## no code changes required.
## Autoloaded: available globally as BreedManager.

## Container for a single breed's runtime data.
class BreedData:
    var id: String = ""
    var name: String = ""
    var display_name: String = ""
    var description: String = ""
    var mass: float = 10.0
    var acceleration: float = 600.0
    var max_speed: float = 400.0
    var turn_radius: float = 40.0
    var knockback_multiplier: float = 1.0
    var friction: float = 0.2
    var linear_damp: float = 0.3
    var angular_damp: float = 1.0
    var bounce: float = 0.3
    var dodge_force: float = 800.0
    var dodge_duration: float = 0.2
    var dodge_cooldown: float = 1.5
    var stability: float = 0.5
    var passive_ability: String = ""
    var active_ability: String = ""
    var leash_escape_bonus: float = 0.0
    var bulldoze_duration: float = 0.5
    var bulldoze_cooldown: float = 3.0
    var bulldoze_knockback_mult: float = 3.0
    var zoomies_duration: float = 0.8
    var zoomies_cooldown: float = 2.0
    var zoomies_speed_mult: float = 1.5
    var zoomies_wobble_hz: float = 8.0
    var sprite_scale: float = 1.0
    var sprite_sheet: String = ""
    var color: String = "#FFFFFF"
    var trail_color: String = "#FFFFFF"
    var tier: int = 1
    var unlock_condition: String = "default"

    func _init(dict: Dictionary) -> void:
        id = dict.get("id", "")
        name = dict.get("name", "")
        display_name = dict.get("displayName", name)
        description = dict.get("description", "")

        var phys: Dictionary = dict.get("physics", {})
        mass = float(phys.get("mass", 10.0))
        acceleration = float(phys.get("acceleration", 600.0))
        max_speed = float(phys.get("maxSpeed", 400.0))
        turn_radius = float(phys.get("turnRadius", 40.0))
        knockback_multiplier = float(phys.get("knockbackMultiplier", 1.0))
        friction = float(phys.get("friction", 0.2))
        linear_damp = float(phys.get("linearDamp", 0.3))
        angular_damp = float(phys.get("angularDamp", 1.0))
        bounce = float(phys.get("bounce", 0.3))
        dodge_force = float(phys.get("dodgeForce", 800.0))
        dodge_duration = float(phys.get("dodgeDuration", 0.2))
        dodge_cooldown = float(phys.get("dodgeCooldown", 1.5))
        stability = float(phys.get("stability", 0.5))
        leash_escape_bonus = float(phys.get("leash_escape_bonus", 0.0))
        bulldoze_duration = float(phys.get("bulldoze_duration", 0.5))
        bulldoze_cooldown = float(phys.get("bulldoze_cooldown", 3.0))
        bulldoze_knockback_mult = float(phys.get("bulldoze_knockback_mult", 3.0))
        zoomies_duration = float(phys.get("zoomies_duration", 0.8))
        zoomies_cooldown = float(phys.get("zoomies_cooldown", 2.0))
        zoomies_speed_mult = float(phys.get("zoomies_speed_mult", 1.5))
        zoomies_wobble_hz = float(phys.get("zoomies_wobble_hz", 8.0))

        var abil: Dictionary = dict.get("abilities", {})
        passive_ability = str(abil.get("passive", ""))
        active_ability = str(abil.get("active", ""))

        var vis: Dictionary = dict.get("visual", {})
        sprite_scale = float(vis.get("spriteScale", 1.0))
        sprite_sheet = str(vis.get("spriteSheet", ""))
        color = str(vis.get("color", "#FFFFFF"))
        trail_color = str(vis.get("trailColor", "#FFFFFF"))

        var meta: Dictionary = dict.get("meta", {})
        tier = int(meta.get("tier", 1))
        unlock_condition = str(meta.get("unlockCondition", "default"))


## All loaded breed profiles, keyed by breed ID.
var _breeds: Dictionary = {}

## Path to the breeds JSON data file.
const BREEDS_PATH := "res://data/breeds/breeds.json"


func _ready() -> void:
    _load_breeds()


func _load_breeds() -> void:
    var file := FileAccess.open(BREEDS_PATH, FileAccess.READ)
    if file == null:
        push_error("BreedManager: Could not open breeds file at " + BREEDS_PATH)
        return

    var json_text: String = file.get_as_text()
    file.close()

    var json := JSON.new()
    var error := json.parse(json_text)
    if error != OK:
        push_error("BreedManager: JSON parse error at line " + str(json.get_error_line()) + ": " + str(json.get_error_message()))
        return

    var data: Variant = json.get_data()
    if not data is Dictionary:
        push_error("BreedManager: Expected a Dictionary, got " + str(typeof(data)))
        return

    var breed_array: Array = (data as Dictionary).get("breeds", [])
    for entry: Variant in breed_array:
        if not entry is Dictionary:
            continue
        var breed := BreedData.new(entry as Dictionary)
        _breeds[breed.id] = breed

    print("BreedManager: Loaded " + str(_breeds.size()) + " breeds — " + str(", ".join(_breeds.keys())))


## Returns a BreedData for the given breed ID, or null if not found.
func get_breed(breed_id: String) -> BreedData:
    return _breeds.get(breed_id, null)


## Returns an array of all loaded breed IDs.
func get_all_breed_ids() -> Array[String]:
    var ids: Array[String] = []
    for key: String in _breeds.keys():
        ids.append(key)
    return ids


## Returns true if a breed with the given ID exists.
func has_breed(breed_id: String) -> bool:
    return _breeds.has(breed_id)
