extends SceneTree
## create_scenes.gd — Generates main.tscn, physics_test.tscn, and house_level.tscn.
## Run with: godot --headless --script scripts/create_scenes.gd

func _init() -> void:
    print("Creating Doggonit scene files...")

    _create_physics_test_scene()
    _create_main_scene()
    _create_house_scene()

    print("Done. Quitting.")
    quit(0)


func _create_physics_test_scene() -> void:
    var root := Node2D.new()
    root.name = "PhysicsTestRoot"

    # --- Walls (StaticBody2D borders) ---
    var walls := _create_room_walls()
    root.add_child(walls)

    # --- Furniture (RigidBody2D test objects) ---
    var furniture_parent := Node2D.new()
    furniture_parent.name = "Furniture"
    root.add_child(furniture_parent)
    _create_furniture(furniture_parent)

    # --- Floor surface zones ---
    var floor_zones := _create_floor_zones()
    root.add_child(floor_zones)

    # --- Dog (player) ---
    var dog := _create_dog()
    root.add_child(dog)

    # --- Leash Controller ---
    var leash := _create_leash_controller()
    root.add_child(leash)

    # --- Camera ---
    var camera := Camera2D.new()
    camera.name = "GameCamera"
    camera.position = Vector2(640, 360)
    camera.zoom = Vector2(1.0, 1.0)
    camera.enabled = true
    root.add_child(camera)
    camera.make_current.call_deferred()

    # Camera effects (screen shake, hit-stop, zoom pulse)
    var cam_fx := Node.new()
    cam_fx.name = "CameraEffects"
    var fx_script: GDScript = load("res://scripts/camera_effects.gd")
    cam_fx.set_script(fx_script)
    camera.add_child(cam_fx)

    # --- UI overlay ---
    var ui := _create_ui()
    root.add_child(ui)

    # --- Attach scene script (external .gd file) ---
    var scene_script: GDScript = load("res://scripts/physics_test.gd")
    root.set_script(scene_script)

    # Set owner on all descendants so pack() serializes the full tree
    _set_owners_recursive(root, root)

    # Pack and save
    var packed := PackedScene.new()
    var err: Error = packed.pack(root)
    if err != OK:
        push_error("Failed to pack physics_test scene: " + str(err))
        root.free()
        return

    err = ResourceSaver.save(packed, "res://scenes/physics_test.tscn")
    if err != OK:
        push_error("Failed to save physics_test.tscn: " + str(err))
    else:
        print("  Saved scenes/physics_test.tscn")

    root.free()


func _create_main_scene() -> void:
    var root := Node2D.new()
    root.name = "Main"

    var script: GDScript = load("res://scripts/main_scene.gd")
    root.set_script(script)

    # Set owner so pack() serializes the tree
    _set_owners_recursive(root, root)

    var packed := PackedScene.new()
    var err: Error = packed.pack(root)
    if err != OK:
        push_error("Failed to pack main scene: " + str(err))
        root.free()
        return

    err = ResourceSaver.save(packed, "res://scenes/main.tscn")
    if err != OK:
        push_error("Failed to save main.tscn: " + str(err))
    else:
        print("  Saved scenes/main.tscn")

    root.free()


func _create_room_walls() -> Node2D:
    var parent := Node2D.new()
    parent.name = "Walls"

    var wall_thickness: float = 20.0
    var room_w: float = 1280.0
    var room_h: float = 720.0

    var wall_data: Array = [
        {"pos": Vector2(room_w / 2, wall_thickness / 2),      "size": Vector2(room_w, wall_thickness)},
        {"pos": Vector2(room_w / 2, room_h - wall_thickness / 2), "size": Vector2(room_w, wall_thickness)},
        {"pos": Vector2(wall_thickness / 2, room_h / 2),       "size": Vector2(wall_thickness, room_h)},
        {"pos": Vector2(room_w - wall_thickness / 2, room_h / 2), "size": Vector2(wall_thickness, room_h)},
    ]

    for w: Dictionary in wall_data:
        var body := StaticBody2D.new()
        var shape := CollisionShape2D.new()
        var rect := RectangleShape2D.new()
        rect.size = w["size"]
        shape.shape = rect
        shape.position = w["pos"]
        body.add_child(shape, true)
        parent.add_child(body)

    return parent


func _create_furniture(parent: Node2D) -> void:
    var objects: Array = [
        {"name": "Crate1",    "pos": Vector2(300, 400), "size": Vector2(60, 60),  "mass": 5.0,  "color": Color.SADDLE_BROWN},
        {"name": "Crate2",    "pos": Vector2(400, 380), "size": Vector2(40, 40),  "mass": 3.0,  "color": Color.SIENNA},
        {"name": "Table",     "pos": Vector2(700, 450), "size": Vector2(120, 20), "mass": 15.0, "color": Color.WEB_GRAY},
        {"name": "Lamp",      "pos": Vector2(550, 300), "size": Vector2(15, 50),  "mass": 2.0,  "color": Color.GOLD},
        {"name": "Chair",     "pos": Vector2(850, 420), "size": Vector2(35, 35),  "mass": 8.0,  "color": Color.DARK_KHAKI},
        {"name": "Bookshelf", "pos": Vector2(100, 250), "size": Vector2(30, 100), "mass": 20.0, "color": Color(0.4, 0.2, 0.0)},
    ]

    for obj: Dictionary in objects:
        var body := RigidBody2D.new()
        body.name = obj["name"]
        body.position = obj["pos"]
        body.mass = obj["mass"]

        var shape := CollisionShape2D.new()
        var rect := RectangleShape2D.new()
        rect.size = obj["size"]
        shape.shape = rect
        body.add_child(shape, true)

        # Visual: colored rectangle via ImageTexture
        var sprite := Sprite2D.new()
        var img: Image = Image.create(int(obj["size"].x), int(obj["size"].y), false, Image.FORMAT_RGBA8)
        img.fill(obj["color"])
        var tex: ImageTexture = ImageTexture.create_from_image(img)
        sprite.texture = tex
        body.add_child(sprite, true)

        parent.add_child(body)

    print("  Created " + str(objects.size()) + " furniture objects")


func _create_floor_zones() -> Node2D:
    var parent := Node2D.new()
    parent.name = "FloorZones"

    # Slippery kitchen zone — bottom-left area (tile floor)
    var kitchen := _make_floor_zone("KitchenZone", Rect2(50, 450, 400, 250), "slippery")
    parent.add_child(kitchen)

    # Carpet zone — top-right area
    var carpet := _make_floor_zone("CarpetZone", Rect2(750, 50, 480, 300), "carpet")
    parent.add_child(carpet)

    print("  Created 2 floor surface zones (slippery kitchen, carpet)")
    return parent


func _make_floor_zone(zone_name: String, rect: Rect2, surface_type: String) -> Area2D:
    var area := Area2D.new()
    area.name = zone_name
    area.collision_layer = 2     # layer 2 — floor zones
    area.collision_mask = 0       # don't detect anything, only be detected

    var shape := CollisionShape2D.new()
    var rect_shape := RectangleShape2D.new()
    rect_shape.size = rect.size
    shape.shape = rect_shape
    shape.position = rect.position + rect.size * 0.5
    area.add_child(shape, true)

    area.set_meta("surface_type", surface_type)

    # Visual indicator: semi-transparent colored rect
    var color_rect := ColorRect.new()
    color_rect.size = rect.size
    color_rect.position = rect.position
    match surface_type:
        "slippery":
            color_rect.color = Color(0.3, 0.5, 1.0, 0.15)  # blue tint
        "carpet":
            color_rect.color = Color(0.8, 0.5, 0.3, 0.15)  # brown tint
        _:
            color_rect.color = Color(0.5, 0.5, 0.5, 0.1)
    area.add_child(color_rect, true)

    return area


func _create_dog() -> CharacterBody2D:
    var dog := CharacterBody2D.new()
    dog.name = "Dog"
    dog.position = Vector2(640, 500)

    # Collision shape (circle)
    var shape := CollisionShape2D.new()
    var circle := CircleShape2D.new()
    circle.radius = 25.0
    shape.shape = circle
    dog.add_child(shape, true)

    # Visual (colored circle) — named "Sprite" so controller can find it
    var sprite := Sprite2D.new()
    sprite.name = "Sprite"
    var img: Image = Image.create(50, 50, false, Image.FORMAT_RGBA8)
    img.fill(Color.CHOCOLATE)
    var tex: ImageTexture = ImageTexture.create_from_image(img)
    sprite.texture = tex
    dog.add_child(sprite, true)

    # FloorDetector — Area2D child that detects FloorZones for surface friction
    var floor_detector := Area2D.new()
    floor_detector.name = "FloorDetector"
    floor_detector.collision_layer = 0      # don't collide with physics
    floor_detector.collision_mask = 2       # layer 2 for floor zones
    var fd_shape := CollisionShape2D.new()
    var fd_circle := CircleShape2D.new()
    fd_circle.radius = 28.0  # slightly larger than dog collider
    fd_shape.shape = fd_circle
    floor_detector.add_child(fd_shape, true)
    dog.add_child(floor_detector, true)

    # Attach DogController script (external file, NOT embedded)
    var script: GDScript = load("res://scripts/dog_controller.gd")
    dog.set_script(script)

    # Attach AbilitySystem as child node
    var ability_node := Node.new()
    ability_node.name = "AbilitySystem"
    var ability_script: GDScript = load("res://scripts/ability_system.gd")
    ability_node.set_script(ability_script)
    dog.add_child(ability_node)

    return dog


func _create_leash_controller() -> Node2D:
    var leash := Node2D.new()
    leash.name = "LeashController"

    var script: GDScript = load("res://scripts/leash_controller.gd")
    leash.set_script(script)

    return leash


func _create_owner_pursuer() -> CharacterBody2D:
    var owner := CharacterBody2D.new()
    owner.name = "Owner"
    owner.position = Vector2(640, 100)

    var script: GDScript = load("res://scripts/pursuer_owner.gd")
    owner.set_script(script)

    return owner


func _create_ui() -> CanvasLayer:
    var canvas := CanvasLayer.new()
    canvas.name = "UI"

    var fps_label := Label.new()
    fps_label.name = "FPSLabel"
    fps_label.position = Vector2(10, 10)
    fps_label.add_theme_color_override("font_color", Color.WHITE)
    fps_label.add_theme_font_size_override("font_size", 16)
    fps_label.text = "FPS: --"
    canvas.add_child(fps_label)

    var score_label := Label.new()
    score_label.name = "ScoreLabel"
    score_label.position = Vector2(1100, 10)
    score_label.add_theme_color_override("font_color", Color.WHITE)
    score_label.add_theme_font_size_override("font_size", 18)
    score_label.text = "Score: 0"
    canvas.add_child(score_label)

    var breed_label := Label.new()
    breed_label.name = "BreedLabel"
    breed_label.position = Vector2(10, 35)
    breed_label.add_theme_color_override("font_color", Color.WHITE)
    breed_label.add_theme_font_size_override("font_size", 14)
    breed_label.text = "Breed: Bulldog (press 1/2 to switch)"
    canvas.add_child(breed_label)

    var dodge_label := Label.new()
    dodge_label.name = "DodgeLabel"
    dodge_label.position = Vector2(10, 55)
    dodge_label.add_theme_color_override("font_color", Color(0.4, 0.8, 1.0))
    dodge_label.add_theme_font_size_override("font_size", 14)
    dodge_label.text = "Dodge: READY"
    canvas.add_child(dodge_label)

    var surface_label := Label.new()
    surface_label.name = "SurfaceLabel"
    surface_label.position = Vector2(10, 75)
    surface_label.add_theme_color_override("font_color", Color(0.7, 0.7, 0.7))
    surface_label.add_theme_font_size_override("font_size", 13)
    surface_label.text = "Surface: default"
    canvas.add_child(surface_label)

    var state_label := Label.new()
    state_label.name = "StateLabel"
    state_label.position = Vector2(10, 95)
    state_label.add_theme_color_override("font_color", Color(1.0, 0.6, 0.2))
    state_label.add_theme_font_size_override("font_size", 13)
    state_label.text = ""
    canvas.add_child(state_label)

    var ability_label := Label.new()
    ability_label.name = "AbilityLabel"
    ability_label.position = Vector2(10, 115)
    ability_label.add_theme_color_override("font_color", Color(1.0, 0.5, 0.8))
    ability_label.add_theme_font_size_override("font_size", 13)
    ability_label.text = "Ability: READY"
    canvas.add_child(ability_label)

    var tension_label := Label.new()
    tension_label.name = "TensionLabel"
    tension_label.position = Vector2(10, 135)
    tension_label.add_theme_color_override("font_color", Color(1.0, 0.4, 0.2))
    tension_label.add_theme_font_size_override("font_size", 16)
    tension_label.text = "Leash: --"
    canvas.add_child(tension_label)

    var leash_state_label := Label.new()
    leash_state_label.name = "LeashStateLabel"
    leash_state_label.position = Vector2(10, 155)
    leash_state_label.add_theme_color_override("font_color", Color(0.7, 0.7, 0.7))
    leash_state_label.add_theme_font_size_override("font_size", 12)
    leash_state_label.text = ""
    canvas.add_child(leash_state_label)

    var controls_label := Label.new()
    controls_label.name = "ControlsLabel"
    controls_label.position = Vector2(10, 690)
    controls_label.add_theme_color_override("font_color", Color(1, 1, 1, 0.5))
    controls_label.add_theme_font_size_override("font_size", 12)
    controls_label.text = "WASD/Arrows: Move | Shift: Dodge | E: Interact | Space: Ability | Esc: Pause | 1/2: Switch Breed"
    canvas.add_child(controls_label)

    # Vignette overlay (darkens screen edges proportionally to capture tension)
    var vignette := ColorRect.new()
    vignette.name = "Vignette"
    vignette.size = Vector2(1280, 720)
    vignette.color = Color(0, 0, 0, 0)  # starts fully transparent
    vignette.mouse_filter = Control.MOUSE_FILTER_IGNORE  # don't block clicks
    canvas.add_child(vignette)

    # Capture flash overlay (shown briefly when captured)
    var capture_flash := ColorRect.new()
    capture_flash.name = "CaptureFlash"
    capture_flash.size = Vector2(1280, 720)
    capture_flash.color = Color(1, 0, 0, 0)
    capture_flash.visible = false
    capture_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
    canvas.add_child(capture_flash)

    return canvas


## Recursively sets owner on all descendants so PackedScene.pack() serializes them.
func _set_owners_recursive(node: Node, owner_node: Node) -> void:
    for child: Node in node.get_children():
        child.owner = owner_node
        _set_owners_recursive(child, owner_node)


# =============================================================================
# House Level Scene Generation
# =============================================================================

## Reads house.json and builds a multi-room house level with interior walls,
## floor surface zones, dog spawn, camera, and UI.
func _create_house_scene() -> void:
    var house_path := "res://data/levels/house.json"
    if not FileAccess.file_exists(house_path):
        push_error("House data file not found: " + house_path)
        return

    var file := FileAccess.open(house_path, FileAccess.READ)
    if file == null:
        push_error("Failed to open house data: " + house_path)
        return

    var json_text := file.get_as_text()
    file.close()

    var house_data: Dictionary = JSON.parse_string(json_text)
    if house_data == null:
        push_error("Failed to parse house JSON")
        return

    var root := Node2D.new()
    root.name = "HouseLevel"

    # --- Outer walls (scene borders, 1280×720) ---
    var outer_walls := _create_room_walls()
    root.add_child(outer_walls)

    # --- Interior walls (between rooms, breakable where specified) ---
    var interior_walls := _create_house_interior_walls(house_data)
    root.add_child(interior_walls)

    # --- Floor surface zones per room ---
    var floor_zones := _create_house_floor_zones(house_data)
    root.add_child(floor_zones)

    # --- Destructible furniture ---
    var furniture_parent := _create_destructible_furniture()
    root.add_child(furniture_parent)

    # --- Dog at house spawn point ---
    var dog := _create_dog()
    var spawn: Dictionary = house_data["spawnPoints"]["dog"]
    dog.position = Vector2(spawn["x"], spawn["y"])
    root.add_child(dog)

    # --- Leash Controller ---
    var leash := _create_leash_controller()
    root.add_child(leash)

    # --- Owner Pursuer ---
    var owner := _create_owner_pursuer()
    root.add_child(owner)

    # --- Camera ---
    var camera := Camera2D.new()
    camera.name = "GameCamera"
    camera.position = Vector2(640, 360)
    camera.zoom = Vector2(1.0, 1.0)
    camera.enabled = true
    root.add_child(camera)
    camera.make_current.call_deferred()

    # Camera effects (screen shake, hit-stop, zoom pulse)
    var cam_fx := Node.new()
    cam_fx.name = "CameraEffects"
    var fx_script: GDScript = load("res://scripts/camera_effects.gd")
    cam_fx.set_script(fx_script)
    camera.add_child(cam_fx)

    # --- UI overlay ---
    var ui := _create_ui()
    root.add_child(ui)

    # --- Attach scene script ---
    var scene_script: GDScript = load("res://scripts/physics_test.gd")
    root.set_script(scene_script)

    # Set owner on all descendants so pack() serializes the full tree
    _set_owners_recursive(root, root)

    # Pack and save
    var packed := PackedScene.new()
    var err: Error = packed.pack(root)
    if err != OK:
        push_error("Failed to pack house_level scene: " + str(err))
        root.free()
        return

    err = ResourceSaver.save(packed, "res://scenes/house_level.tscn")
    if err != OK:
        push_error("Failed to save house_level.tscn: " + str(err))
    else:
        print("  Saved scenes/house_level.tscn")

    root.free()


## Creates interior wall segments between rooms based on the house layout.
## Kitchen east wall (x=420, breakable) — doorway at y=500–580.
## Living room west wall (x=500, breakable) — doorway at y=400–440 (hallway overlap).
## Living room south wall (y=440, breakable) — solid wall, no doorway.
func _create_house_interior_walls(house_data: Dictionary) -> Node2D:
    var parent := Node2D.new()
    parent.name = "InteriorWalls"

    var wall_thickness: float = 20.0
    var breakable_color := Color(0.75, 0.75, 0.75, 1.0)   # lighter — breakable
    var solid_color := Color(0.45, 0.45, 0.45, 1.0)        # darker — solid

    # --- Kitchen east wall: x=420, y=400–680, breakable ---
    # Upper segment above door gap
    _add_wall_segment(parent, Vector2(420, 400), Vector2(420, 500),
            wall_thickness, true, breakable_color, "kitchen_east_top")
    # Lower segment below door gap
    _add_wall_segment(parent, Vector2(420, 580), Vector2(420, 680),
            wall_thickness, true, breakable_color, "kitchen_east_bottom")

    # --- Living room west wall: x=500, y=40–440, breakable ---
    # Upper segment: y=40 down to hallway start at y=400
    _add_wall_segment(parent, Vector2(500, 40), Vector2(500, 400),
            wall_thickness, true, breakable_color, "living_west_upper")
    # Door gap between y=400–440 (40 px, full hallway/living overlap)
    # No wall segment there — open doorway into hallway.

    # --- Living room south wall: y=440, x=500–1240, breakable, no door ---
    _add_wall_segment(parent, Vector2(500, 440), Vector2(1240, 440),
            wall_thickness, true, breakable_color, "living_south")

    print("  Created interior walls: kitchen east, living west, living south")
    return parent

## Creates a single wall segment as a StaticBody2D with collision and visual.
## Handles both horizontal and vertical walls automatically.
func _add_wall_segment(parent: Node2D, from: Vector2, to: Vector2,
        thickness: float, breakable: bool, color: Color, seg_name: String) -> void:
    var body := StaticBody2D.new()
    body.name = seg_name
    if breakable:
        body.set_meta("breakable", true)

    # Determine orientation and dimensions
    var is_horizontal: bool = abs(from.y - to.y) < 0.1
    var center: Vector2
    var size: Vector2

    if is_horizontal:
        size = Vector2(abs(to.x - from.x), thickness)
        center = Vector2((from.x + to.x) / 2.0, from.y)
    else:
        size = Vector2(thickness, abs(to.y - from.y))
        center = Vector2(from.x, (from.y + to.y) / 2.0)

    # Collision shape
    var shape := CollisionShape2D.new()
    var rect := RectangleShape2D.new()
    rect.size = size
    shape.shape = rect
    shape.position = center
    body.add_child(shape, true)

    # Visual (colored rectangle)
    var color_rect := ColorRect.new()
    color_rect.size = size
    color_rect.position = center - size * 0.5
    color_rect.color = color
    body.add_child(color_rect, true)

    parent.add_child(body)


## Creates floor surface zones from the house room data.
## One Area2D per room, positioned at the room's bounds with its surface type.
func _create_house_floor_zones(house_data: Dictionary) -> Node2D:
    var parent := Node2D.new()
    parent.name = "FloorZones"

    var rooms: Array = house_data["rooms"]
    for room: Dictionary in rooms:
        var b: Dictionary = room["bounds"]
        var rect := Rect2(b["x"], b["y"], b["w"], b["h"])
        var surface: String = room.get("surface", "default")
        var zone_name: String = room["id"] + "_zone"
        var zone := _make_floor_zone(zone_name, rect, surface)
        parent.add_child(zone)

    print("  Created " + str(rooms.size()) + " room floor zones")
    return parent


# =============================================================================
# Destructible Furniture Factory
# =============================================================================

## Loads furniture JSON configs and spawns destructible furniture instances
## into the house scene: couch (living room), table (kitchen), lamp (hallway),
## plus generic crates scattered around.
func _create_destructible_furniture() -> Node2D:
    var furniture_parent := Node2D.new()
    furniture_parent.name = "Furniture"

    # Furniture registry: [position, json_path, script_path]
    var furniture_specs: Array[Dictionary] = [
        {
            "pos": Vector2(750, 350),
            "json": "res://data/furniture/couch.json",
            "script": "res://scripts/furniture/couch.gd",
        },
        {
            "pos": Vector2(200, 550),
            "json": "res://data/furniture/table.json",
            "script": "res://scripts/furniture/table.gd",
        },
        {
            "pos": Vector2(460, 500),
            "json": "res://data/furniture/lamp.json",
            "script": "res://scripts/furniture/lamp.gd",
        },
    ]

    for spec: Dictionary in furniture_specs:
        var json_path: String = spec["json"]
        var script_path: String = spec["script"]

        if not FileAccess.file_exists(json_path):
            push_error("Furniture JSON not found: " + json_path)
            continue

        var file := FileAccess.open(json_path, FileAccess.READ)
        if file == null:
            push_error("Failed to open furniture JSON: " + json_path)
            continue

        var config: Dictionary = JSON.parse_string(file.get_as_text())
        file.close()

        if config == null:
            push_error("Failed to parse furniture JSON: " + json_path)
            continue

        # Load the furniture script and instantiate
        var furniture_script: GDScript = load(script_path)
        var furniture: RigidBody2D = furniture_script.new()
        furniture.position = spec["pos"]

        # Initialize from JSON config (sets mass, durability, visuals, etc.)
        if furniture.has_method("initialize"):
            furniture.initialize(config)

        furniture_parent.add_child(furniture)
        print("  Spawned " + str(config.get("type", "?")) + " at " + str(spec["pos"]))

    # Generic crates scattered around (simple RigidBody2D, not destructible)
    var crate_specs: Array[Dictionary] = [
        {"pos": Vector2(300, 420), "size": Vector2(50, 50), "mass": 5.0, "color": Color.SADDLE_BROWN},
        {"pos": Vector2(650, 250), "size": Vector2(45, 45), "mass": 4.0, "color": Color.SIENNA},
        {"pos": Vector2(900, 200), "size": Vector2(40, 40), "mass": 3.5, "color": Color(0.6, 0.4, 0.2)},
        {"pos": Vector2(150, 500), "size": Vector2(35, 35), "mass": 3.0, "color": Color(0.55, 0.35, 0.1)},
    ]

    for crate: Dictionary in crate_specs:
        var body := RigidBody2D.new()
        body.name = "Crate"
        body.position = crate["pos"]
        body.mass = crate["mass"]

        var shape := CollisionShape2D.new()
        var rect := RectangleShape2D.new()
        rect.size = crate["size"]
        shape.shape = rect
        body.add_child(shape, true)

        var sprite := Sprite2D.new()
        var img: Image = Image.create(int(crate["size"].x), int(crate["size"].y), false, Image.FORMAT_RGBA8)
        img.fill(crate["color"])
        sprite.texture = ImageTexture.create_from_image(img)
        body.add_child(sprite, true)

        furniture_parent.add_child(body)

    print("  Spawned " + str(crate_specs.size()) + " generic crates")
    return furniture_parent
