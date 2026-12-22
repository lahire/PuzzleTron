extends Node

##Smoke tests
# Con AI:
	#Gemini hace tests para mi proyecto make no mistakes
var _failures: Array[String] = []


func _assert(cond: bool, msg: String) -> void:
	if not cond:
		_failures.append(msg)
		printerr("[FAIL] ", msg)
	else:
		print("[PASS] ", msg)


func _ready() -> void:
	SaveManager.auto_save_enabled = false
	GameState.reset_state()
	print("=== Puzzletron Smoke Test ===")
	_test_big_number()
	_test_draradech_meshes()
	_test_painting_library_no_repeat()
	await _test_main_scene_full_loop()
	_test_save_manager_roundtrip()

	if _failures.is_empty():
		print("=== ALL TESTS PASSED ===")
		get_tree().quit(0)
	else:
		printerr("=== FAILED: %d assertions ===" % _failures.size())
		get_tree().quit(1)


func _test_big_number() -> void:
	var a: BigNumber = BigNumber.from_parts(1.0, 20)
	var b: BigNumber = BigNumber.from_parts(2.5, 20)
	var sum: BigNumber = a.add(b)
	_assert(sum.exponent == 20 and absf(sum.mantissa - 3.5) < 0.001, "BigNumber 1e20 + 2.5e20 = 3.5e20")
	_assert(sum.format(2) == "3.50e20", "BigNumber scientific format >= 1e18")


func _test_draradech_meshes() -> void:
	var img := Image.create(64, 48, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.85, 0.2, 0.2))
	var rng := RandomNumberGenerator.new()
	rng.seed = 42

	var cols: int = 20
	var rows: int = 15
	var topo: Dictionary = JigsawGenerator.generate_topology(cols, rows, img, rng)
	var specs: Array[Dictionary] = topo["specs"]
	_assert(specs.size() == 300, "JigsawGenerator builds 300-piece topology cleanly")

	var rim := StandardMaterial3D.new()
	var meshes: Dictionary = JigsawMeshBuilder.build_puzzle_meshes(
		cols, rows, Vector2(0.68, 0.68), topo["h_edges"], topo["v_edges"], rim, rng
	)
	var all_valid: bool = (meshes.size() == 300)
	for k in meshes.keys():
		var m: ArrayMesh = meshes[k]
		if m == null or m.get_surface_count() != 2:
			all_valid = false
			break
		# Verify Godot 4 clockwise front-facing winding (+Y normal => (v1-v0).cross(v2-v0).y < 0)
		var arr: Array = m.surface_get_arrays(0)
		var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
		if idx.size() < 3:
			all_valid = false
			break
		var cross_y: float = (verts[idx[1]] - verts[idx[0]]).cross(verts[idx[2]] - verts[idx[0]]).y
		if cross_y >= 0.0:
			all_valid = false
			break
	_assert(all_valid, "Draradech Cubic Bezier MeshBuilder produces valid clockwise front-facing 2-surface 3D meshes for all 300 pieces")


func _test_painting_library_no_repeat() -> void:
	var lib := PaintingLibrary.new()
	add_child(lib)
	var count: int = lib.get_catalog_count()
	_assert(count >= 100, "Local painting library loaded >= 100 paintings (actual: %d)" % count)

	var seen: Dictionary = {}
	var repeated_within_10: bool = false
	for _i in range(10):
		var entry: Dictionary = lib.get_next_painting()
		var pid: String = str(entry["id"])
		if seen.has(pid):
			repeated_within_10 = true
		seen[pid] = true
	_assert(not repeated_within_10, "PaintingLibrary enforces 10-puzzle no-repeat rule")
	lib.free()


func _test_main_scene_full_loop() -> void:
	_assert(SfxSynth.muted == true, "Sound is disabled by default")
	var packed: PackedScene = load("res://scenes/main.tscn")
	_assert(packed != null, "Main scene loads cleanly")
	if packed == null:
		return
	var main_inst: Node = packed.instantiate()
	add_child(main_inst)
	var board: PuzzleBoard = main_inst.get_node("PuzzleBoard") as PuzzleBoard
	var cam: TableCamera = main_inst.get_node("TableCamera") as TableCamera
	var hud: HUD = main_inst.get_node("CanvasLayer/HUD") as HUD
	var agent_mgr: AgentManager = main_inst.get_node("AgentManager") as AgentManager
	await _test_box_and_reference_overlay(board, cam, hud)
	_test_flip_rotation_and_snap(board)
	_test_box_bottom_and_plates(board)
	_test_agents_and_automation(main_inst, board, hud, agent_mgr)
	_test_gallery_and_1000_board(main_inst, board)
	_test_table_clamping_sorter_and_vows(main_inst, board, hud, agent_mgr)
	_test_research_cosmetics_potlatch_and_hall(main_inst, board, hud, agent_mgr)
	main_inst.free()


func _test_box_and_reference_overlay(board: PuzzleBoard, cam: TableCamera, hud: HUD) -> void:
	var shop: ShopSidebar = hud.get_parent().get_node("ShopSidebar") as ShopSidebar
	_assert(board != null and board.pieces.size() == 50, "Initial puzzle starts at 50 pieces (10x5)")
	_assert(board.puzzle_box != null and board.puzzle_box._cover_mat.albedo_texture != null, "3D Puzzle Box displays cover artwork")
	_assert(not GameState.shop_unlocked and not shop._panel.visible and not shop._toggle_btn.visible, "Shop hidden until first affordable item")
	_assert(not hud._auto_row.visible, "Automation control buttons stay hidden until first automation helper is bought")

	var box_width_tier0: float = board.puzzle_box.box_size.x
	_assert(box_width_tier0 > 4.2 and box_width_tier0 < PuzzleBoard.TABLE_SIZE.x and board.puzzle_box.box_size.y < PuzzleBoard.TABLE_SIZE.y, "R1: PuzzleBox has enlarged footprint within table bounds")
	_assert(board.puzzle_box.scale.is_equal_approx(Vector3.ONE), "R1: PuzzleBox scale remains Vector3.ONE")

	_assert(not hud.is_reference_overlay_visible(), "R2: Reference overlay starts hidden")
	await get_tree().physics_frame
	await get_tree().physics_frame
	var box_pos_before: Vector3 = board.puzzle_box.position
	var box_screen: Vector2 = cam.unproject_position(board.puzzle_box.global_position + Vector3(0.0, PuzzleBox.BOX_HEIGHT, 0.0))

	var send_box_click := func(pressed_flag: bool, is_dbl: bool = false) -> void:
		var ev := InputEventMouseButton.new()
		ev.button_index = MOUSE_BUTTON_LEFT
		ev.pressed = pressed_flag
		ev.double_click = is_dbl
		ev.position = box_screen
		board._unhandled_input(ev)

	# First single click should NOT trigger double-click
	send_box_click.call(true, false)
	send_box_click.call(false, false)
	_assert(not hud.is_reference_overlay_visible(), "R2: Single click on PuzzleBox does not open reference overlay")

	# Second click (double-click) opens overlay while 3D box stays stationary
	send_box_click.call(true, true)
	send_box_click.call(false, false)
	_assert(hud.is_reference_overlay_visible(), "R2: Double-clicking 3D PuzzleBox opens floating reference overlay")
	_assert(hud._ref_texture_rect.texture == board.current_texture, "R2: Floating reference overlay displays current puzzle cover artwork")
	_assert(board.puzzle_box.position.is_equal_approx(box_pos_before) and board.puzzle_box.scale.is_equal_approx(Vector3.ONE), "R2: 3D PuzzleBox remains in place and unscaled on double-click")

	# Second double-click hides overlay
	send_box_click.call(true, false)
	send_box_click.call(false, false)
	send_box_click.call(true, true)
	send_box_click.call(false, false)
	_assert(not hud.is_reference_overlay_visible(), "R2: Second double-click hides floating reference overlay")

	# Close button & ESC key also hide overlay
	send_box_click.call(true, false)
	send_box_click.call(false, false)
	send_box_click.call(true, true)
	send_box_click.call(false, false)
	_assert(hud.is_reference_overlay_visible(), "R2: Overlay re-opens on double-click")
	hud._ref_close_btn.pressed.emit()
	_assert(not hud.is_reference_overlay_visible(), "R2: Close button hides reference overlay")

	hud.show_reference_overlay()
	var esc_ev := InputEventKey.new()
	esc_ev.keycode = KEY_ESCAPE
	esc_ev.pressed = true
	hud._unhandled_input(esc_ev)
	_assert(not hud.is_reference_overlay_visible(), "R2: ESC key hides reference overlay")

	# R2 regression: Dragging box >24px away, returning to start pixel, and immediate OS double_click must NOT open overlay
	var send_box_motion := func(screen_pt: Vector2) -> void:
		var mev := InputEventMouseMotion.new()
		mev.position = screen_pt
		mev.button_mask = MOUSE_BUTTON_MASK_LEFT
		board._unhandled_input(mev)

	send_box_click.call(true, false)
	send_box_motion.call(box_screen + Vector2(28.0, 0.0))
	send_box_motion.call(box_screen)
	send_box_click.call(false, false)
	send_box_click.call(true, true)
	send_box_click.call(false, false)
	_assert(not hud.is_reference_overlay_visible(), "R2 regression: Drag-return + immediate OS double_click does not open reference overlay")
	send_box_click.call(true, true)
	send_box_click.call(false, false)
	_assert(hud.is_reference_overlay_visible(), "R2 regression: Next double-click after drag-return opens reference overlay")
	hud.hide_reference_overlay()
	_assert(not hud.is_reference_overlay_visible(), "R2 regression: Cleanly closes reference overlay after drag-return check")


func _test_flip_rotation_and_snap(board: PuzzleBoard) -> void:
	# Test bidirectional flip (human can flip face-down -> face-up AND back face-down)
	var p0: PuzzlePiece = board.get_piece_at(0, 0)
	p0.flip_instant_face_up()
	_assert(not p0.is_face_down, "Piece starts face-up after flip")
	p0.toggle_flip()
	p0._process(0.15) # Past 0.5 midpoint
	p0._process(0.15)
	_assert(p0.is_face_down, "Human double-click toggle_flip flips loose piece back face-down")
	p0.flip_instant_face_up()

	# Test rotation + Auto-Aim snap: 180 deg wrong should NOT snap, 30 deg off SHOULD auto-aim snap!
	var p1: PuzzlePiece = board.get_piece_at(1, 0)
	p1.flip_instant_face_up()
	p0.cluster.set_rotation_around_pivot(0.0, p0.position, true)
	p1.cluster.set_rotation_around_pivot(PI, p1.position, true) # 180 deg off
	var expected_p1: Vector3 = p0.cluster.get_expected_world_pos_for(1, 0)
	board.move_cluster_to_world_pos(p1.cluster, p1, expected_p1)
	_assert(board.try_snap_cluster(p1.cluster, true) == 0, "Piece rotated 180 deg off does not falsely snap")

	p1.cluster.set_rotation_around_pivot(deg_to_rad(30.0), p1.position, true) # Within +-50 deg auto-aim!
	var merges: int = board.try_snap_cluster(p1.cluster, true)
	_assert(merges == 1 and p0.cluster == p1.cluster and board.main_blob == p0.cluster, "Auto-aim rotates & snaps within +-50 deg and establishes main_blob")
	_assert(p0.neighbors.size() == 2 and p0.cluster.frontier_pieces.size() > 0, "Corner piece caches 2 neighbors and cluster maintains non-empty frontier_pieces")

	# Rigid cluster rotation regression: rotating a multi-piece blob must keep XZ spacing & rotation.y in exact lockstep on every frame!
	var blob_cl: PuzzleCluster = p0.cluster
	var blob_pivot: Vector3 = blob_cl.get_center_world_pos()
	blob_cl.rotate_by(PI * 0.5, blob_pivot, false)
	var rigid_ok: bool = true
	for _frame in range(6):
		board._process(0.03)
		var expected_vec: Vector2 = Vector2(board.cell_world_size.x, 0.0).rotated(blob_cl.rotation_rad)
		var actual_vec := Vector2(p1.position.x - p0.position.x, p1.position.z - p0.position.z)
		if actual_vec.distance_to(expected_vec) > 0.001:
			rigid_ok = false
		if absf(wrapf(p0.rotation.y - (-blob_cl.rotation_rad), -PI, PI)) > 0.001:
			rigid_ok = false
		if absf(wrapf(p1.rotation.y - (-blob_cl.rotation_rad), -PI, PI)) > 0.001:
			rigid_ok = false
	blob_cl.snap_rotation_to_target()
	_assert(rigid_ok and absf(wrapf(blob_cl.rotation_rad - PI * 0.5, -PI, PI)) < 0.001, "Rigid cluster rotation keeps piece XZ spacing and rotation.y locked together on every intermediate frame")
	blob_cl.set_rotation_around_pivot(0.0, blob_cl.get_center_world_pos(), true)

	# Highlight face-down & shuffle unsorted
	board.set_highlight_facedown(true)
	_assert(board.is_highlight_facedown_active(), "Face-down highlight activates cleanly")
	board.set_highlight_facedown(false)
	board.shuffle_unsorted_pieces()
	_assert(p0.cluster.size() == 2, "Shuffle unsorted preserves connected main_blob intact")


func _test_box_bottom_and_plates(board: PuzzleBoard) -> void:
	var main_inst: Node = board.get_parent()
	var hud: HUD = main_inst.get_node("CanvasLayer/HUD") as HUD
	var shop: ShopSidebar = main_inst.get_node("CanvasLayer/ShopSidebar") as ShopSidebar
	var box_width_tier0: float = board.puzzle_box.box_size.x

	# R3: Box Cover (PuzzleBox) is NOT a sorting plate; Empty Box Bottom (PuzzleBoxBottom) IS the free starting sorting plate!
	_assert(GameState.get_upgrade_level("sorting_plate") == 0 and board.plates.is_empty(), "R3: Game starts with 0 purchased sorting plates")
	var box_as_node: Node = board.puzzle_box
	_assert(not (box_as_node is SortingPlate), "R3: PuzzleBox cover is NOT a SortingPlate (art stays unobstructed)")
	_assert(board.puzzle_box_bottom != null and board.puzzle_box_bottom is SortingPlate, "R3: PuzzleBoxBottom empty box inherits SortingPlate")
	_assert(board.puzzle_box_bottom.find_children("*", "Label3D", true, false).is_empty(), "R4: PuzzleBoxBottom has zero Label3D nodes")
	_assert(board.find_plate_for_drop(board.puzzle_box.position) == null, "R3: Dropping onto PuzzleBox cover does NOT plate onto cover")
	_assert(board.find_plate_for_drop(board.puzzle_box_bottom.position) == board.puzzle_box_bottom, "R3: Dropping onto PuzzleBoxBottom finds empty box as sorting plate")

	var p2: PuzzlePiece = board.get_piece_at(2, 0)
	p2.flip_instant_face_up()
	_assert(board.find_best_plate_for_hue(p2.hue_bucket) == board.puzzle_box_bottom, "R3: Color Sorter targets empty PuzzleBoxBottom at 0 purchased plates")
	var box_slot: Vector3 = board.puzzle_box_bottom.get_next_slot_world_pos()
	board.puzzle_box_bottom.add_piece(p2)
	p2.position.x = box_slot.x
	p2.position.z = box_slot.z
	p2.cluster.sync_origin_from_piece(p2)
	_assert(p2.current_plate == board.puzzle_box_bottom and p2.get_plate_bonus_active() and p2.base_y > PuzzleBoxBottom.FLOOR_THICKNESS, "R3: Piece stored in PuzzleBoxBottom gets plate bonus and sits on recessed interior floor")
	_assert(board.puzzle_box_bottom.assigned_hue_bucket == -1, "R3: PuzzleBoxBottom remains neutral catch-all hue bucket (-1)")

	p2.set_lifted(true)
	p2._process(1.0)
	_assert(p2.position.y > PuzzleBoxBottom.WALL_HEIGHT, "R3: Lifted piece in PuzzleBoxBottom clears open box walls")
	p2.set_lifted(false)
	p2._process(1.0)

	var p2_before_drag: Vector3 = p2.position
	var box_before_drag: Vector3 = board.puzzle_box_bottom.position
	board.puzzle_box_bottom.move_to_world_xz(box_before_drag.x + 1.5, box_before_drag.z + 1.0)
	var box_delta: Vector3 = board.puzzle_box_bottom.position - box_before_drag
	_assert(Vector2(p2.position.x - p2_before_drag.x, p2.position.z - p2_before_drag.z).distance_to(Vector2(box_delta.x, box_delta.z)) < 0.001, "R3: Dragging PuzzleBoxBottom moves stored pieces by exact delta")

	var frontier_match: Dictionary = board.find_frontier_match_for_cluster(board.main_blob, false, -1, null)
	_assert(not frontier_match.is_empty() and frontier_match["piece"] == p2 and bool(frontier_match["from_plate"]), "R3: Auto-Cursor frontier match picks empty-box piece with from_plate bonus")

	# R3 regression: Snapping neighbor onto box-bottom-stored keeper piece detaches keeper from box & preserves cluster spacing
	var pa: PuzzlePiece = board.get_piece_at(0, 2)
	var pb: PuzzlePiece = board.get_piece_at(1, 2)
	pa.flip_instant_face_up()
	pb.flip_instant_face_up()
	pa.cluster.set_rotation_around_pivot(0.0, pa.position, true)
	pb.cluster.set_rotation_around_pivot(0.0, pb.position, true)
	var pa_slot: Vector3 = board.puzzle_box_bottom.get_next_slot_world_pos()
	board.puzzle_box_bottom.add_piece(pa)
	pa.position.x = pa_slot.x
	pa.position.z = pa_slot.z
	pa.cluster.sync_origin_from_piece(pa)
	var expected_pb_pos: Vector3 = pa.cluster.get_expected_world_pos_for(1, 2)
	board.move_cluster_to_world_pos(pb.cluster, pb, expected_pb_pos)
	var snap_merges: int = board.try_snap_cluster(pb.cluster, true)
	_assert(snap_merges == 1 and pa.cluster == pb.cluster and pa.cluster.size() == 2, "R3 regression: Neighbor snaps onto box-bottom-stored keeper piece")
	_assert(pa.current_plate == null and not (pa in board.puzzle_box_bottom.stored_pieces) and pa.base_y < 0.03, "R3 regression: Absorbing keeper piece detaches from puzzle_box_bottom and drops to table base_y")
	var pa_before_box_move: Vector3 = pa.position
	var pb_before_box_move: Vector3 = pb.position
	var expected_cluster_spacing: float = Vector2(pb_before_box_move.x - pa_before_box_move.x, pb_before_box_move.z - pa_before_box_move.z).length()
	board.puzzle_box_bottom.move_to_world_xz(board.puzzle_box_bottom.position.x + 2.0, board.puzzle_box_bottom.position.z + 1.5)
	var actual_cluster_spacing: float = Vector2(pb.position.x - pa.position.x, pb.position.z - pa.position.z).length()
	_assert(absf(actual_cluster_spacing - expected_cluster_spacing) < 0.001 and pa.position.distance_to(pa_before_box_move) < 0.001, "R3 regression: Moving puzzle_box_bottom preserves snapped cluster piece spacing")

	# R1 dynamic bounds clamp check & aspect-switch re-clamp
	board.puzzle_box.move_to_world_xz(999.0, 999.0)
	_assert(absf(board.puzzle_box.position.x) + board.puzzle_box.box_size.x * 0.5 <= PuzzleBoard.TABLE_SIZE.x * 0.5 and absf(board.puzzle_box.position.z) + board.puzzle_box.box_size.y * 0.5 <= PuzzleBoard.TABLE_SIZE.y * 0.5, "R1: PuzzleBox clamps dynamically inside 46x30 tabletop bounds")
	board.puzzle_box.update_cover(board.current_texture, 1.80, "50", "Wide Aspect")
	board.puzzle_box.move_to_world_xz(999.0, 999.0)
	board.puzzle_box.update_cover(board.current_texture, 0.85, "50", "Portrait Aspect")
	_assert(absf(board.puzzle_box.position.x) + board.puzzle_box.box_size.x * 0.5 <= PuzzleBoard.TABLE_SIZE.x * 0.5 and absf(board.puzzle_box.position.z) + board.puzzle_box.box_size.y * 0.5 <= PuzzleBoard.TABLE_SIZE.y * 0.5, "R1 regression: PuzzleBox.update_cover() re-clamps strictly inside TABLE_SIZE on 1.80 -> 0.85 aspect switch")

	# Shop unlock + Economy pricing check (Auto-Cursor = 10 Cr first, Color Sorter = 15 Cr second)
	_assert(absf(GameState.get_upgrade_cost("auto_cursor").to_float() - 10.0) < 0.01, "First Auto-Cursor costs 10 Cr")
	_assert(absf(GameState.get_upgrade_cost("color_sorter").to_float() - 15.0) < 0.01, "First Color Sorter costs 15 Cr")
	_assert(GameState.shop_unlocked and shop._panel.visible, "Shop unlocks and opens automatically at 10 Cr (after 2 snaps)")

	# R4: Purchased SortingPlate has zero Label3D nodes
	GameState.add_credits(BigNumber.from_float(500.0))
	_assert(GameState.buy_upgrade("sorting_plate"), "R4: Can purchase first SortingPlate")
	_assert(board.plates.size() == 1, "R4: Purchased plate added to board.plates")
	_assert(board.plates[0].find_children("*", "Label3D", true, false).is_empty(), "R4: SortingPlate contains zero Label3D nodes")

	# Cannot jump to tier 1 before buying license
	GameState.select_tier(1)
	_assert(GameState.current_tier_index == 0, "Locked puzzle tiers cannot be selected for free")

	GameState.add_credits(BigNumber.from_float(2000.0))
	for _i in range(4):
		GameState.buy_upgrade("cursor_agility")
	_assert(GameState.is_teleport_mode_active(), "High-speed Blink-Teleport mode activates at Swift Wrist Lv. 4")

	_assert(GameState.buy_next_tier_unlock(), "Can buy Jóvenes 100 puzzle license (600 Cr)")
	_assert(GameState.unlocked_tier_max == 1 and GameState.current_tier_index == 1 and board.pieces.size() == 50, "Buying Folio 100 queues tier for next puzzle without interrupting current 50-piece board")
	_assert(hud._tier_lbl.text.begins_with("Next: Jóvenes 100"), "HUD clearly shows next puzzle size is queued")
	main_inst._start_next_painting()
	_assert(board.pieces.size() == 100 and GameState.active_tier_index == 1, "Next puzzle launches at queued Folio 100 size (100 pieces)")
	_assert(board.puzzle_box_bottom.stored_pieces.is_empty(), "R3: Starting a new puzzle clears stored pieces on PuzzleBoxBottom")
	_assert(absf(board.puzzle_box.box_size.x - box_width_tier0) < 0.001, "R1: PuzzleBox width stays identical across puzzle tiers")
	_assert(hud._ref_texture_rect.texture == board.current_texture, "R2: Reference overlay artwork updates on new puzzle/tier switch")


func _test_agents_and_automation(_main_inst: Node, board: PuzzleBoard, hud: HUD, agent_mgr: AgentManager) -> void:
	# R3 regression: find_seed_piece() prefers loose unplated pieces, and AutoCursor Strategy.ISLAND + Teleport Mode moves box-bottom seeds off puzzle_box_bottom
	GameState.add_credits(BigNumber.from_float(5000.0))
	_assert(GameState.buy_upgrade("auto_cursor") and GameState.buy_upgrade("auto_cursor"), "R3 regression: Can purchase 2 AutoCursors (BORDER + ISLAND)")
	_assert(hud._auto_row.visible, "Automation control buttons appear after buying first automation helper")
	var island_cursor: AutoCursor = null
	for cur in agent_mgr.cursors:
		if cur.strategy == AutoCursor.Strategy.ISLAND:
			island_cursor = cur
			break
	_assert(island_cursor != null, "R3 regression: Strategy.ISLAND AutoCursor spawned")

	for p in board.pieces:
		if not p.is_face_down:
			p.is_face_down = true
			p._push_state_uniform()
	var zone_target: Vector3 = board.get_island_zone_pos(island_cursor.island_zone_index)
	board.puzzle_box_bottom.move_to_world_xz(zone_target.x, zone_target.z)
	for r in range(4):
		for c in range(4):
			var bp: PuzzlePiece = board.get_piece_at(c, r)
			if bp != null:
				bp.flip_instant_face_up()
				var bslot: Vector3 = board.puzzle_box_bottom.get_next_slot_world_pos()
				board.puzzle_box_bottom.add_piece(bp)
				bp.position.x = bslot.x
				bp.position.z = bslot.z
				bp.cluster.sync_origin_from_piece(bp)

	# Verify find_seed_piece prefers unplated loose piece when available
	var loose_a: PuzzlePiece = board.get_piece_at(6, 6)
	var loose_b: PuzzlePiece = board.get_piece_at(7, 6)
	loose_a.flip_instant_face_up()
	loose_b.flip_instant_face_up()
	var picked_seed: PuzzlePiece = board.find_seed_piece(false, -1)
	_assert(picked_seed != null and picked_seed.current_plate == null, "R3 regression: find_seed_piece() prefers loose unplated candidates over plated pieces")
	loose_a.is_face_down = true
	loose_a._push_state_uniform()
	loose_b.is_face_down = true
	loose_b._push_state_uniform()

	# Now only puzzle_box_bottom-stored pieces are face-up, positioned right on ISLAND_ZONES[1]
	island_cursor._timer = 0.0
	for _step in range(25):
		island_cursor._process(0.5)

	var multi_cluster_on_box: bool = false
	for sp in board.puzzle_box_bottom.stored_pieces:
		if is_instance_valid(sp) and sp.cluster != null and sp.cluster.size() > 1:
			multi_cluster_on_box = true
			break
	var island_still_on_plate: bool = false
	if island_cursor.my_island_cluster != null:
		for ip in island_cursor.my_island_cluster.pieces:
			if ip.current_plate != null:
				island_still_on_plate = true
				break
	_assert(board.clusters.size() < board.pieces.size() and not multi_cluster_on_box and not island_still_on_plate, "R3 regression: AutoCursor ISLAND + Teleport Mode builds off puzzle_box_bottom with zero multi-piece clusters remaining in stored_pieces")

	# R3 Target-3 regressions: SHAPE, BORDER, and ISLAND (including interrupt_piece() mid-seek) with puzzle_box_bottom overlapping anchor/zone
	GameState.add_credits(BigNumber.from_float(50000.0))
	_assert(GameState.buy_upgrade("auto_cursor"), "R3 regression: Can purchase 3rd AutoCursor (SHAPE)")
	var border_cursor: AutoCursor = null
	var shape_cursor: AutoCursor = null
	for cur in agent_mgr.cursors:
		if cur.strategy == AutoCursor.Strategy.BORDER:
			border_cursor = cur
		elif cur.strategy == AutoCursor.Strategy.SHAPE:
			shape_cursor = cur
	_assert(border_cursor != null and shape_cursor != null, "R3 regression: BORDER and SHAPE AutoCursors spawned")

	var setup_box_only := func(box_pos: Vector3) -> void:
		board.start_new_puzzle(board.current_image, board.cols, board.rows)
		for cur in agent_mgr.cursors:
			cur.reset_for_new_board()
		for p in board.pieces:
			if not p.is_face_down:
				p.is_face_down = true
				p._push_state_uniform()
		board.puzzle_box_bottom.move_to_world_xz(box_pos.x, box_pos.z)
		for r in range(4):
			for c in range(4):
				var bp: PuzzlePiece = board.get_piece_at(c, r)
				if bp != null:
					bp.flip_instant_face_up()
					var bslot: Vector3 = board.puzzle_box_bottom.get_next_slot_world_pos()
					board.puzzle_box_bottom.add_piece(bp)
					bp.position.x = bslot.x
					bp.position.z = bslot.z
					bp.cluster.sync_origin_from_piece(bp)

	var count_buried_in_box := func() -> Dictionary:
		var buried: int = 0
		var multi_stored: int = 0
		for p in board.pieces:
			p._process(1.0)
			if not p.is_face_down and p.current_plate == null and p.position.y < PuzzleBoxBottom.WALL_HEIGHT and board.puzzle_box_bottom.contains_point_with_margin(p.position, 0.2):
				buried += 1
		for sp in board.puzzle_box_bottom.stored_pieces:
			if is_instance_valid(sp) and sp.cluster != null and sp.cluster.size() > 1:
				multi_stored += 1
		return {"buried": buried, "multi_stored": multi_stored}

	# 1) Strategy.SHAPE with puzzle_box_bottom overlapping STARTER_ANCHOR
	setup_box_only.call(PuzzleBoard.STARTER_ANCHOR)
	shape_cursor._timer = 0.0
	for _step in range(25):
		shape_cursor._process(0.5)
	var shape_res: Dictionary = count_buried_in_box.call()
	_assert(board.clusters.size() < board.pieces.size() and int(shape_res["buried"]) == 0 and int(shape_res["multi_stored"]) == 0, "R3 regression: Strategy.SHAPE + Teleport Mode offloads box seeds clear of puzzle_box_bottom (buried=0)")

	# 2) Strategy.BORDER with puzzle_box_bottom overlapping STARTER_ANCHOR
	setup_box_only.call(PuzzleBoard.STARTER_ANCHOR)
	border_cursor._timer = 0.0
	for _step in range(25):
		border_cursor._process(0.5)
	var border_res: Dictionary = count_buried_in_box.call()
	_assert(board.clusters.size() < board.pieces.size() and int(border_res["buried"]) == 0 and int(border_res["multi_stored"]) == 0, "R3 regression: Strategy.BORDER + Teleport Mode seeds border off puzzle_box_bottom clear of STARTER_ANCHOR overlap (buried=0)")

	# 3) Strategy.ISLAND + interrupt_piece() mid-seek with puzzle_box_bottom overlapping ISLAND_ZONES[zone_index]
	var island_zone_pos: Vector3 = board.get_island_zone_pos(island_cursor.island_zone_index)
	setup_box_only.call(island_zone_pos)
	var prev_agility: int = int(GameState.upgrade_levels.get("cursor_agility", 4))
	GameState.upgrade_levels["cursor_agility"] = 0
	island_cursor._state = AutoCursor.State.IDLE
	island_cursor._idle_scan_cooldown = 0.0
	island_cursor._process(0.05)
	var seek_piece: PuzzlePiece = island_cursor._anchor_piece_in_moving
	_assert(seek_piece != null and island_cursor.my_island_cluster != null and island_cursor._state == AutoCursor.State.SEEKING, "R3 regression: Strategy.ISLAND enters SEEKING for box-stored seed")
	island_cursor.interrupt_piece(seek_piece)
	_assert(island_cursor.my_island_cluster == null, "R3 regression: interrupt_piece() mid-seek clears singleton my_island_cluster")
	GameState.upgrade_levels["cursor_agility"] = prev_agility
	island_cursor._timer = 0.0
	for _step in range(25):
		island_cursor._process(0.5)
	var island_res: Dictionary = count_buried_in_box.call()
	var island_plated_after_interrupt: bool = false
	if island_cursor.my_island_cluster != null:
		for ip in island_cursor.my_island_cluster.pieces:
			if ip.current_plate != null:
				island_plated_after_interrupt = true
				break
	_assert(board.clusters.size() < board.pieces.size() and int(island_res["buried"]) == 0 and int(island_res["multi_stored"]) == 0 and not island_plated_after_interrupt, "R3 regression: Strategy.ISLAND after interrupt_piece() builds clear of overlapping puzzle_box_bottom (buried=0)")

	# Regression: Teleport ColorSorter still sorts loose pieces onto plates & AutoCursor prioritizes plated pieces over loose table pieces
	_assert(GameState.buy_upgrade("color_sorter"), "Can purchase ColorSorter for teleport verification")
	var sorter: ColorSorter = agent_mgr.sorters[0]
	board.start_new_puzzle(board.current_image, 10, 5)
	for cur in agent_mgr.cursors:
		cur.reset_for_new_board()
	sorter.reset_for_new_board()
	var plated_before: int = board.puzzle_box_bottom.stored_pieces.size()
	sorter._timer = 0.0
	for _s in range(5):
		sorter._process(0.5)
	_assert(board.puzzle_box_bottom.stored_pieces.size() > plated_before or board.plates[0].stored_pieces.size() > 0, "Teleport ColorSorter actively moves face-up pieces onto plates")

	# Regression: Stop Automation & Stop on 1 Left toggles
	GameState.set_automation_paused(true)
	var before_paused_clusters: int = board.clusters.size()
	border_cursor._timer = 0.0
	border_cursor._process(1.0)
	_assert(board.clusters.size() == before_paused_clusters, "Stop Automation prevents AutoCursor from making moves")
	GameState.set_automation_paused(false)

	# Build down to 2 clusters (1 link left) and verify Stop on 1 Left halts AutoCursor before finishing!
	for p in board.pieces:
		p.flip_instant_face_up()
	var anchor_p: PuzzlePiece = board.get_piece_at(0, 0)
	anchor_p.cluster.set_rotation_around_pivot(PI * 0.5, anchor_p.position, true) # Start vertical (90 deg)
	while board.clusters.size() > 2:
		var other_cl: PuzzleCluster = board.clusters[1] if board.clusters[0] == anchor_p.cluster else board.clusters[0]
		board.merge_clusters(anchor_p.cluster, other_cl, anchor_p.position, true)
	_assert(board.clusters.size() == 2, "Reduced board to 2 clusters (1 piece left)")
	GameState.set_stop_at_one_left(true)
	border_cursor._timer = 0.0
	for _k in range(5):
		border_cursor._process(0.5)
	_assert(board.clusters.size() == 2, "Stop on 1 Left halts AutoCursor with 1 piece remaining")
	GameState.set_stop_at_one_left(false)

	# Complete the final piece and verify completed puzzle auto-aligns upright (0 deg) even though it was vertical!
	var final_cl: PuzzleCluster = board.clusters[1] if board.clusters[0] == anchor_p.cluster else board.clusters[0]
	var completed_cl: PuzzleCluster = board.merge_clusters(anchor_p.cluster, final_cl, anchor_p.position, true)
	_assert(absf(completed_cl.rotation_rad) < 0.001, "Completed puzzle auto-aligns upright (0 deg) to the screen")
	_assert(hud._progress_lbl.text.contains("% Complete"), "HUD displays '% Complete' instead of Links")


func _test_gallery_and_1000_board(main_inst: Node, board: PuzzleBoard) -> void:
	# Gallery check: solving unlocks current painting; replaying from Gallery enters Manual Mode and loads that painting
	var solved_pid: String = GameState.current_painting_id
	_assert(not solved_pid.is_empty() and GameState.is_painting_solved(solved_pid), "Solving a puzzle unlocks it in the Gallery")
	var gallery: GalleryModal = main_inst.get_node("CanvasLayer/GalleryModal") as GalleryModal
	_assert(gallery != null and not gallery.is_open(), "GalleryModal mounts cleanly and starts closed")
	gallery.open_gallery()
	_assert(gallery.is_open() and gallery._grid.get_child_count() >= 100, "GalleryModal lists unlocked + hidden catalog cards")
	GameState.set_automation_paused(false)
	gallery.replay_painting_requested.emit(solved_pid)
	_assert(GameState.automation_paused and GameState.current_painting_id == solved_pid, "Replaying from Gallery switches to Manual Mode and loads selected painting")
	gallery.close_gallery()

	# Player-anchored main blob check: once player touches main_blob, center magnet stops pulling it!
	GameState.set_automation_paused(false)
	var pa_m: PuzzlePiece = board.get_piece_at(0, 0)
	var pb_m: PuzzlePiece = board.get_piece_at(1, 0)
	pa_m.flip_instant_face_up()
	pb_m.flip_instant_face_up()
	board.merge_clusters(pa_m.cluster, pb_m.cluster, pa_m.position, true)
	_assert(board.main_blob_player_anchored, "Player snapping into main_blob anchors it to player's chosen spot")
	board.main_blob.translate_xz(Vector3(8.0 - board.main_blob.get_center_world_pos().x, 0.0, 5.0 - board.main_blob.get_center_world_pos().z))
	var anchored_pos: Vector3 = board.main_blob.get_center_world_pos()
	board._process(0.5)
	_assert(board.main_blob.get_center_world_pos().distance_to(anchored_pos) < 0.001, "Center magnet does not pull player-anchored main_blob back to middle")

	# Regression: 1000-piece puzzle (40x25) uses separate front/back materials and spawns ~50/50 face-up vs face-down
	board.start_new_puzzle(board.current_image, 40, 25)
	var fd_1k: int = board.get_face_down_count()
	var front_mat_count: int = 0
	var back_mat_count: int = 0
	for p in board.pieces:
		var mat = p._mesh_instance.get_surface_override_material(0)
		if mat == board._shared_piece_mat:
			front_mat_count += 1
		elif mat == board._shared_back_mat:
			back_mat_count += 1
	_assert(board.pieces.size() == 1000 and fd_1k > 350 and fd_1k < 650 and front_mat_count == (1000 - fd_1k) and back_mat_count == fd_1k, "1000-piece puzzle spawns ~50/50 face-up/face-down with exact front/back materials (face-down: %d)" % fd_1k)


func _test_table_clamping_sorter_and_vows(main_inst: Node, board: PuzzleBoard, hud: HUD, agent_mgr: AgentManager) -> void:
	# --- PHASE 2 & HOMO LUDENS REDESIGN VERIFICATION ---
	var hall_mgr: HallManager = main_inst.get_node("HallManager") as HallManager
	_assert(hall_mgr != null, "Redesign: HallManager mounted in Main scene")

	# 0. Crafted 3D Table Legs & Strict Tabletop Clamping (fixes pieces/flippers spilling off 36x24 edge)
	GameState.reset_state()
	board.apply_table_size()
	agent_mgr.sync_agents()
	_assert(board.table_furniture != null and board.table_furniture.legs.size() == 4, "Redesign: Table #1 has real crafted 3D wooden table furniture with 4 legs")

	board.start_new_puzzle(board.current_image, 10, 5)
	var half_t0: Vector2 = GameState.get_table_dimensions() * 0.5
	var all_pieces_on_table: bool = true
	for p in board.pieces:
		if absf(p.position.x) > half_t0.x - 0.5 or absf(p.position.z) > half_t0.y - 0.5:
			all_pieces_on_table = false
			break
	_assert(all_pieces_on_table, "Redesign: All dispersed pieces spawn strictly inside 36x24 tabletop rails")

	GameState.add_credits(BigNumber.from_float(500000.0))
	for _fi in range(12):
		GameState.buy_upgrade("piece_flipper")
	var all_flippers_on_table: bool = (agent_mgr.flippers.size() == 12)
	for fl in agent_mgr.flippers:
		if absf(fl.position.x) > half_t0.x - 0.5 or absf(fl.position.z) > half_t0.y - 0.5:
			all_flippers_on_table = false
			break
	_assert(all_flippers_on_table, "Redesign: All 12 PieceFlippers wrap neatly inside 36x24 tabletop bounds (zero void spill)")

	# 0a-2. ColorSorter Teleport void-fling regression & Adaptive 6-Plate distribution on muted sepia painting!
	for _pi in range(6):
		GameState.buy_upgrade("sorting_plate")
	GameState.buy_upgrade("color_sorter")
	for _ai in range(4):
		GameState.buy_upgrade("cursor_agility")
	var sepia_img := Image.create(60, 45, false, Image.FORMAT_RGBA8)
	for sy in range(45):
		for sx in range(60):
			var v: float = lerpf(0.16, 0.72, float(sx + sy) / 104.0)
			sepia_img.set_pixel(sx, sy, Color(v * 0.95, v * 0.78, v * 0.56, 1.0))
	board.start_new_puzzle(sepia_img, 20, 15)
	var test_sorter: ColorSorter = agent_mgr.sorters[0]
	test_sorter.reset_for_new_board()
	for idx_f in range(100):
		board.pieces[idx_f].flip_instant_face_up()
	for _st in range(90):
		test_sorter._timer = 0.0
		test_sorter._process(0.1)

	var escaped_count: int = 0
	var off_plate_stored: int = 0
	var unaligned_plated: int = 0
	for p in board.pieces:
		if absf(p.position.x) > half_t0.x - 0.25 or absf(p.position.z) > half_t0.y - 0.25:
			escaped_count += 1
		if p.current_plate != null:
			if not p.current_plate.contains_world_point(p.position):
				off_plate_stored += 1
			if p.cluster != null and absf(p.cluster.rotation_rad) > 0.001:
				unaligned_plated += 1
	var used_purchased_plates: int = 0
	for pl in board.plates:
		if pl.stored_pieces.size() > 0:
			used_purchased_plates += 1
	_assert(escaped_count == 0 and off_plate_stored == 0, "Regression: Teleport ColorSorter keeps all sorted pieces strictly inside 36x24 table and inside their Sorting Plate (escaped=%d, off_plate=%d)" % [escaped_count, off_plate_stored])
	_assert(used_purchased_plates == 6 and unaligned_plated == 0, "Rework: Adaptive palette clustering + ColorSorter fills ALL 6 purchased Sorting Plates upright even on a sepia painting (used=%d/6)" % used_purchased_plates)

	# 0b. Human-only floating +Cr popups & rolling Cr/s readout
	for ch in hud._popup_layer.get_children():
		ch.free()
	board.connection_made_at.emit(Vector3.ZERO, BigNumber.from_float(50.0), false)
	_assert(hud._popup_layer.get_child_count() == 0, "Redesign: Automation piece snap spawns ZERO floating +Cr popups")
	board.connection_made_at.emit(Vector3.ZERO, BigNumber.from_float(50.0), true)
	_assert(hud._popup_layer.get_child_count() == 1, "Redesign: Human piece snap spawns floating +Cr popup")
	GameState.add_credits(BigNumber.from_float(250.0), true)
	_assert(GameState.get_credits_per_sec().to_float() > 0.0, "Redesign: Rolling Cr/s tracker reports automated income cleanly")

	# 0c. Homo Ludens Play-Vows (Blind Canvas, Pure Hand, Shadowed Spread) & Gallery Master-Piece Seals
	GameState.toggle_vow("blind_canvas")
	GameState.toggle_vow("pure_hand")
	GameState.toggle_vow("shadow_spread")
	GameState.set_painting_info("Vow Test Painting", "Vermeer", "Archive", "vow_test_painting")
	main_inst._build_board_for_current_tier(board.current_image)
	_assert(board.puzzle_box.is_blind_shrouded(), "Homo Ludens: Blind Canvas vow shrouds 3D box lid artwork")
	hud.show_reference_overlay()
	_assert(not hud.is_reference_overlay_visible(), "Homo Ludens: Blind Canvas vow blocks floating reference preview")
	_assert(GameState.automation_paused and GameState.is_vow_active_and_intact("pure_hand"), "Homo Ludens: Pure Hand vow pauses automation on Table #1")
	_assert(board.get_face_down_count() == board.pieces.size(), "Homo Ludens: Shadowed Spread vow deals 100% of pieces face-down")

	# Re-enabling automation mid-puzzle forfeits Pure Hand cleanly while keeping Blind Canvas & Shadowed Spread intact
	GameState.set_automation_paused(false)
	_assert(not GameState.is_vow_active_and_intact("pure_hand") and GameState.get_intact_vow_count() == 2, "Homo Ludens: Re-enabling helpers mid-canvas breaks Pure Hand vow cleanly")
	GameState.mark_puzzle_completed()
	_assert(GameState.get_painting_seals("vow_test_painting") == 2 and GameState.get_masterpiece_seal_count() >= 1, "Homo Ludens: Completing under intact vows stamps permanent Gallery Master-Piece Seals")
	# Clear selected vows for subsequent checks
	GameState.toggle_vow("blind_canvas")
	GameState.toggle_vow("pure_hand")
	GameState.toggle_vow("shadow_spread")


func _test_research_cosmetics_potlatch_and_hall(main_inst: Node, board: PuzzleBoard, hud: HUD, agent_mgr: AgentManager) -> void:
	var hall_mgr: HallManager = main_inst.get_node("HallManager") as HallManager

	# 1. Dumb-to-smart accuracy curve & Timed Research (including Larger Table I/II & Batch Flipping)
	GameState.reset_state()
	board.apply_table_size()
	_assert(absf(GameState.get_cursor_base_accuracy() - 0.22) < 0.001, "Phase 2: Auto-Cursors start clumsy at 22% base accuracy")
	_assert(GameState.get_table_dimensions().is_equal_approx(Vector2(36.0, 24.0)), "Phase 2: Starting table size is 36x24 before Larger Table research")
	GameState.add_credits(BigNumber.from_float(50000.0))

	_assert(GameState.start_research("border_intuition"), "Phase 2: Can start Border Intuition timed research")
	GameState._process(20.0)
	_assert(GameState.has_research("border_intuition") and absf(GameState.get_cursor_base_accuracy() - 0.32) < 0.001, "Phase 2: Completing Border Intuition raises accuracy to 32%")

	_assert(GameState.start_research("table_ext_1"), "Phase 2: Can start Larger Table I research")
	GameState._process(25.0)
	_assert(GameState.has_research("table_ext_1") and GameState.get_table_dimensions().is_equal_approx(Vector2(46.0, 30.0)), "Phase 2: Larger Table I expands table to 46x30")
	_assert((board._table_mesh.mesh as PlaneMesh).size.is_equal_approx(Vector2(46.0, 30.0)), "Phase 2: 3D FeltTable PlaneMesh resizes dynamically to 46x30")

	_assert(GameState.start_research("table_ext_2"), "Phase 2: Can start Larger Table II research")
	GameState._process(55.0)
	_assert(GameState.get_table_dimensions().is_equal_approx(Vector2(58.0, 38.0)), "Phase 2: Larger Table II expands table to 58x38")

	_assert(GameState.start_research("batch_flipping"), "Phase 2: Can start Batch Flipping research")
	GameState._process(40.0)
	_assert(GameState.get_flipper_batch_size() == 3, "Phase 2: Batch Flipping increases PieceFlipper batch size to 3")

	# 2. Cosmetics (Table Felt Theme + Helper Aura Palette)
	_assert(GameState.buy_or_equip_table_theme("crimson_velvet") and GameState.active_table_theme == "crimson_velvet", "Phase 2: Can buy & equip Crimson Velvet table theme")
	var shader_center: Color = board._table_mat.get_shader_parameter("center_color")
	_assert(shader_center.is_equal_approx(GameState.TABLE_THEMES["crimson_velvet"]["center"]), "Phase 2: Table shader updates immediately on cosmetic equip")
	_assert(GameState.buy_or_equip_helper_palette("gilded") and GameState.active_helper_palette == "gilded", "Phase 2: Can buy & equip Gilded Brass helper palette")

	# 3. Grand Potlatch (Hard-Reset Reincarnation) & Permanent Skill Tree
	GameState.solved_paintings["test_masterpiece"] = {"solve_count": 1, "best_pieces": 1000, "masterpiece_seals": 3}
	GameState.active_tier_index = 5 # Grand 1000
	GameState.unlocked_tier_max = 5
	GameState.add_credits(BigNumber.from_float(5000000.0))
	GameState.mark_puzzle_completed()
	_assert(GameState.has_conquered_1000 and GameState.can_reincarnate(), "Phase 2: Conquering 1,000-piece puzzle unlocks Grand Potlatch")
	var ep_gained: int = GameState.perform_reincarnation()
	_assert(ep_gained >= 5 and GameState.reincarnation_count == 1 and GameState.epiphany == ep_gained, "Phase 2: Grand Potlatch awards Epiphany and increments count (%d Ep)" % ep_gained)
	_assert(GameState.credits.is_zero() and GameState.completed_research.is_empty() and GameState.unlocked_tier_max == 0, "Phase 2: Grand Potlatch hard-resets Credits, Research & tier licenses")
	_assert(GameState.is_painting_solved("test_masterpiece") and GameState.get_painting_seals("test_masterpiece") == 3 and GameState.active_table_theme == "crimson_velvet" and GameState.active_helper_palette == "gilded", "Phase 2: Gallery unlocks, Master-Piece Seals, and Cosmetics persist across Potlatch")
	_assert(GameState.is_void_era_unlocked() and GameState.get_max_playable_tier_index() == 9, "Phase 2: First Potlatch unlocks Act II Grand Editions up to 1e20")

	# Buy permanent Prestige Skills & verify second Potlatch spawns free Starting Entourage + Retained Trays!
	GameState.epiphany = 50
	_assert(GameState.buy_skill("starting_entourage") and GameState.buy_skill("retained_plates") and GameState.buy_skill("upright_unbox"), "Phase 2: Can purchase permanent Epiphany skills")
	_assert(absf(GameState.get_face_down_ratio() - 0.35) < 0.001, "Phase 2: Upright Unbox Lv1 lowers face-down ratio from 50% to 35%")
	GameState.add_credits(BigNumber.from_float(1000000.0))
	GameState.perform_reincarnation()
	_assert(GameState.get_upgrade_level("auto_cursor") == 1 and GameState.get_upgrade_level("sorting_plate") == 1, "Phase 2: Starting Entourage & Retained Trays apply immediately after Potlatch")
	_assert(agent_mgr.cursors.size() == 1 and board.plates.size() == 1, "Phase 2: 3D scene spawns free Starting Entourage cursor and Retained Tray")

	# 4. Play-Community Hall Tables (full-sized wooden tables with 4 legs, distinct Gallery paintings, passive Cr/s)
	GameState.add_credits(BigNumber.from_parts(1.0, 22))
	for _vt_i in range(15):
		GameState.buy_upgrade("void_table")
	_assert(GameState.get_upgrade_level("void_table") == 15 and hall_mgr.hall_tables.size() == 8, "Redesign: Buying 15 Hall Tables caps visible 3D full-sized tables at 8")
	var hall_furniture_ok: bool = true
	var hall_distinct_ok: bool = true
	for ht in hall_mgr.hall_tables:
		if ht.furniture == null or ht.furniture.legs.size() != 4:
			hall_furniture_ok = false
		if not GameState.current_painting_id.is_empty() and ht.assigned_painting_id == GameState.current_painting_id:
			hall_distinct_ok = false
	_assert(hall_furniture_ok, "Redesign: Every Hall Table is full-sized crafted wooden furniture with 4 legs")
	_assert(hall_distinct_ok, "Redesign: Hall Tables display different paintings from Table #1")

	for _ds_i in range(14):
		GameState.buy_upgrade("dimensional_stack")
	for _vc_i in range(6):
		GameState.buy_upgrade("void_conductor")
	var v_tables_bn: BigNumber = GameState.get_virtual_hall_table_count()
	var hall_cps: BigNumber = GameState.get_hall_credits_per_sec()
	_assert(v_tables_bn.exponent >= 15 and hall_cps.exponent >= 18, "Redesign: Grand Chapters + Guild Patronage scale passive Hall income cleanly (%s Cr/s)" % hall_cps.format(1))

	var cr_before_hall: BigNumber = GameState.credits.duplicate_bn()
	for ch in hud._popup_layer.get_children():
		ch.free()
	hall_mgr._process(0.6)
	_assert(GameState.credits.compare(cr_before_hall) > 0 and hud._popup_layer.get_child_count() == 0, "Redesign: Hall Tables generate passive Credits/sec with zero popup spam")

	# 5. Exorbitant Opus 1e20 launches FULL uncropped painting as crisp 10x10 (100 pcs) with no Meta Canvas zoom crop!
	GameState.unlocked_tier_max = 9
	GameState.current_tier_index = 9
	main_inst._build_board_for_current_tier(board.current_image)
	_assert(board.pieces.size() == 100 and board.cols == 10 and board.rows == 10, "Redesign: Exorbitant Opus 1e20 plays as crisp 10x10 full uncropped painting (no Meta Canvas crop)")
	_assert(board.puzzle_box._count_label.text.contains("1.00e20"), "Redesign: 3D PuzzleBox shows true grand scale (1.00e20 PCS)")


func _test_save_manager_roundtrip() -> void:
	var test_path: String = "user://test_puzzletron_save.json"
	SaveManager.delete_save(test_path)

	GameState.reset_state()
	GameState.add_credits(BigNumber.from_parts(4.25, 14))
	GameState.upgrade_levels["auto_cursor"] = 7
	GameState.upgrade_levels["void_table"] = 9
	GameState.upgrade_levels["dimensional_stack"] = 5
	GameState.completed_research["border_intuition"] = true
	GameState.completed_research["table_ext_1"] = true
	GameState.has_conquered_1000 = true
	GameState.reincarnation_count = 2
	GameState.epiphany = 33
	GameState.prestige_skills["gallery_mastery"] = 3
	GameState.solved_paintings["mona_test"] = {"solve_count": 4, "best_pieces": 1000, "masterpiece_seals": 2}
	GameState.selected_vows["blind_canvas"] = true
	GameState.owned_table_themes["royal_amethyst"] = true
	GameState.active_table_theme = "royal_amethyst"
	GameState.owned_helper_palettes["astral_cyan"] = true
	GameState.active_helper_palette = "astral_cyan"

	_assert(SaveManager.save_game(test_path), "Phase 2: SaveManager writes JSON save cleanly")
	GameState.reset_state()
	_assert(GameState.credits.is_zero() and GameState.reincarnation_count == 0, "Phase 2: Reset clears state prior to load verification")
	_assert(SaveManager.load_game(test_path), "Phase 2: SaveManager loads JSON save cleanly")

	_assert(GameState.credits.exponent == 14 and absf(GameState.credits.mantissa - 4.25) < 0.01, "Phase 2: Save/Load preserves BigNumber Credits (4.25e14)")
	_assert(GameState.get_upgrade_level("auto_cursor") == 7 and GameState.get_upgrade_level("void_table") == 9 and GameState.get_upgrade_level("dimensional_stack") == 5, "Phase 2: Save/Load preserves Shop & Hall Table levels")
	_assert(GameState.has_research("border_intuition") and GameState.has_research("table_ext_1"), "Phase 2: Save/Load preserves completed Research")
	_assert(GameState.reincarnation_count == 2 and GameState.epiphany == 33 and GameState.get_skill_level("gallery_mastery") == 3, "Phase 2: Save/Load preserves Potlatch, Epiphany & Prestige Skills")
	_assert(GameState.is_painting_solved("mona_test") and GameState.get_painting_seals("mona_test") == 2 and GameState.is_vow_selected("blind_canvas") and GameState.active_table_theme == "royal_amethyst" and GameState.active_helper_palette == "astral_cyan", "Phase 2: Save/Load preserves Gallery, Master-Piece Seals, Play-Vows & Cosmetics")

	SaveManager.delete_save(test_path)
