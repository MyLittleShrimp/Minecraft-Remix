extends SceneTree
## Regression: a loose TNT crate dropped on the detonator must remain recoverable.
var checks := 0
var failures := 0
var level: Node
var room: TNTTransportRoom

func _initialize() -> void: run.call_deferred()

func ticks(count: int = 4) -> void:
    for i in count:
        await physics_frame
        await process_frame

func check(ok: bool, label: String) -> void:
    checks += 1
    if not ok: failures += 1
    print(("PASS " if ok else "FAIL ") + label)

func key() -> void:
    var event := InputEventKey.new()
    event.keycode = KEY_E
    event.pressed = true
    Input.parse_input_event(event)
    await ticks(2)
    event = event.duplicate()
    event.pressed = false
    Input.parse_input_event(event)
    await ticks(3)

func place(x: float, facing: int = 1) -> void:
    level.player.position = Vector2(x, 288)
    level.player.velocity = Vector2.ZERO
    level.player.facing = facing
    await ticks(6)

func capture(filename: String) -> void:
    if DisplayServer.get_name() == "headless": return
    var folder := OS.get_environment("REMIX_CAPTURE_DIR")
    if folder.is_empty(): return
    level.camera.reset_to_target()
    await ticks(3)
    await RenderingServer.frame_post_draw
    check(root.get_texture().get_image().save_png(folder.path_join(filename)) == OK, "capture " + filename)

func run() -> void:
    var settings: Node = root.get_node("ControlSettings")
    settings.mode = "keyboard"
    settings.rebuild()
    level = load("res://scenes/levels/transport_lab.tscn").instantiate()
    root.add_child(level)
    current_scene = level
    await ticks(8)
    room = level.course.bombs[1]
    for actor in level.targets: actor.set_physics_process(false)
    await place(room.source_point.x)
    await key()
    check(room.carried, "pickup at supply seat")
    await place(room.lever_x - 24)
    await key()
    check(not room.carried and not room.docked and absf(room.crate.position.x-room.lever_x)<1,
        "drop puts loose TNT directly on detonator")
    await capture("01-loose-tnt-on-switch.png")
    await key()
    check(room.carried and level.player.carrying_tool and room.fuse_left == 0,
        "E prioritizes nearby loose TNT over detonator")
    if OS.get_cmdline_user_args().has("--repro-only"):
        print("M4AJ1_REPRO checks=%d failures=%d" % [checks, failures])
        quit(int(failures > 0))
        return
    await capture("02-picked-up-from-switch.png")
    for side in [-1, 1]:
        room.recover_crate()
        await place(room.source_point.x)
        await key()
        await place(room.lever_x + side * 24, -side)
        await key()
        await key()
        check(room.carried and level.player.carrying_tool,
            "drop and recover from switch side %d" % side)
    check(room.bridge_latched and room.bridge.collision_layer == 1,
        "recovering TNT preserves the far-bank return bridge")

    # An actual mapped axis follows the same interaction priority, once per press.
    await place(room.lever_x - 24)
    await key()
    settings.mode = "gamepad"
    settings.device = 73
    settings.assign("aim_up", 0, settings.axis(4, 1))
    var pad := InputEventJoypadMotion.new()
    pad.device = 73
    pad.axis = 4
    pad.axis_value = 1
    level._unhandled_input(pad)
    check(room.carried, "mapped gamepad axis recovers overlapped TNT")
    level._unhandled_input(pad)
    check(room.carried, "holding axis does not immediately drop recovered TNT")
    var neutral := pad.duplicate()
    neutral.axis_value = 0
    settings.release_event(neutral)
    level._unhandled_input(pad)
    check(not room.carried, "release and press drops TNT once")
    settings.release_event(neutral)
    level._unhandled_input(pad)
    check(room.carried and room.fuse_left == 0, "next gamepad press picks TNT back up")
    settings.release_event(neutral)
    settings.mode = "keyboard"
    settings.rebuild()

    room.recover_crate()
    room.crate.position = Vector2(room.lever_x + 90, 276)
    await place(room.lever_x)
    await key()
    check(not room.carried and room.fuse_left == 0 and not room.active,
        "out-of-reach loose TNT cannot be remotely picked up or ignited")
    await place(room.crate.position.x)
    await key()
    await place(room.bomb_center().x - 24)
    await key()
    check(room.docked and not room.carried, "recovered crate still docks in socket")
    await place(room.lever_x)
    await key()
    check(room.fuse_left > 0 and not room.carried, "docked TNT ignites from lever")
    await place(room.bomb_center().x - 24)
    await key()
    check(room.fuse_left > 0 and room.docked and not room.carried,
        "lit TNT cannot be picked up at socket")
    await place(room.lever_x)
    await key()
    check(room.fuse_left == 0 and room.docked, "lever can still cancel a live fuse")
    await place(room.bomb_center().x - 24)
    await key()
    check(room.carried and not room.docked, "cancelled socket TNT can be recovered")
    await key()
    await place(room.lever_x)
    await key()
    await ticks(125)
    check(room.active and room.wall.collision_layer == 0 and room.bridge_latched,
        "re-docking and ignition still open exit and preserve bridge")
    var blasts := room.detonations
    await key()
    check(not room.carried and room.detonations == blasts,
        "completed mechanism does not create another carried crate")

    # Chapter six shares the crate component but has its own interaction handler.
    level.queue_free()
    await ticks()
    level = load("res://scenes/levels/fortress_route.tscn").instantiate()
    root.add_child(level)
    current_scene = level
    await ticks(12)
    room = level.course.furnace
    for actor in level.targets: actor.set_physics_process(false)
    await place(room.source_point.x)
    await key()
    check(room.carried, "fortress supply TNT can be picked up")
    await place(room.lever_x - 24)
    await key()
    check(not room.carried and absf(room.crate.position.x-room.lever_x)<1,
        "fortress TNT drops directly on detonator")
    await key()
    check(room.carried and room.fuse_left == 0, "fortress handler also prioritizes loose TNT")
    await place(room.bomb_center().x - 24)
    await key()
    await place(room.lever_x)
    await key()
    check(room.docked and room.fuse_left > 0, "fortress recovered TNT still docks and ignites")
    await key()
    check(room.docked and room.fuse_left == 0, "fortress lever still cancels ignition")
    print("M4AJ1_TNT_PRIORITY checks=%d failures=%d" % [checks, failures])
    quit(int(failures > 0))
