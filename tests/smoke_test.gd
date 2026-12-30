extends Node

## Pruebas de humo (smoke tests)
var _failures: Array[String] = []
var _total_assertions: int = 0


func _assert(cond: bool, msg: String) -> void:
	_total_assertions += 1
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
	_test_infinite_gallery_and_remote_manifest()
	_test_economy_2_0()
	_test_offline_progress_unit()
	GameState.reset_state()
	await _test_main_scene_full_loop()
	await _test_tutorial_and_trackpad_ux()
	_test_save_manager_roundtrip()

	print("=== Total assertions: %d ===" % _total_assertions)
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
	_assert(sum.format(2) == "3.50e20", "BigNumber usa formato científico desde >= 1e18")


func _test_draradech_meshes() -> void:
	var img := Image.create(64, 48, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.85, 0.2, 0.2))
	var rng := RandomNumberGenerator.new()
	rng.seed = 42

	var cols: int = 20
	var rows: int = 15
	var topo: Dictionary = JigsawGenerator.generate_topology(cols, rows, img, rng)
	var specs: Array[Dictionary] = topo["specs"]
	_assert(specs.size() == 300, "JigsawGenerator genera topología de 300 piezas correctamente")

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
		# Verificar bobinado horario frontal en Godot 4 (normal +Y => (v1-v0).cross(v2-v0).y < 0)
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
	_assert(all_valid, "JigsawMeshBuilder de Bézier cúbico genera mallas 3D válidas de 2 superficies con caras frontales horarias para las 300 piezas")


func _test_painting_library_no_repeat() -> void:
	var lib := PaintingLibrary.new()
	add_child(lib)
	var count: int = lib.get_catalog_count()
	_assert(count >= 100, "La biblioteca local de pinturas cargó >= 100 cuadros (actual: %d)" % count)

	var seen: Dictionary = {}
	var repeated_within_10: bool = false
	for _i in range(10):
		var entry: Dictionary = lib.get_next_painting()
		var pid: String = str(entry["id"])
		if seen.has(pid):
			repeated_within_10 = true
		seen[pid] = true
	_assert(not repeated_within_10, "PaintingLibrary respeta la regla de no repetir en 10 puzles")
	lib.free()


func _test_main_scene_full_loop() -> void:
	_assert(SfxSynth.muted == true, "El sonido está desactivado por defecto")
	var packed: PackedScene = load("res://scenes/main.tscn")
	_assert(packed != null, "La escena principal carga correctamente")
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
	await _test_gallery_and_1000_board(main_inst, board)
	_test_table_clamping_sorter_and_vows(main_inst, board, hud, agent_mgr)
	_test_research_cosmetics_potlatch_and_hall(main_inst, board, hud, agent_mgr)
	_test_offline_progress_and_save_v3(main_inst, hud)
	_test_esc_menu_and_credits_modal(hud)
	main_inst.free()


func _test_box_and_reference_overlay(board: PuzzleBoard, cam: TableCamera, hud: HUD) -> void:
	var shop: ShopSidebar = hud.get_parent().get_node("ShopSidebar") as ShopSidebar
	_assert(board != null and board.pieces.size() == 50, "El puzle inicial empieza con 50 piezas (10x5)")
	_assert(board.puzzle_box != null and board.puzzle_box._cover_mat.albedo_texture != null, "La caja 3D del puzle muestra la ilustración de portada")
	_assert(not GameState.shop_unlocked and not shop._panel.visible and not shop._toggle_btn.visible, "La tienda permanece oculta hasta alcanzar el primer artículo asequible")
	_assert(not hud._auto_row.visible, "Los botones de automatización permanecen ocultos hasta comprar el primer asistente")

	var box_width_tier0: float = board.puzzle_box.box_size.x
	_assert(box_width_tier0 > 4.2 and box_width_tier0 < PuzzleBoard.TABLE_SIZE.x and board.puzzle_box.box_size.y < PuzzleBoard.TABLE_SIZE.y, "R1: PuzzleBox tiene área ampliada dentro de los límites de la mesa")
	_assert(board.puzzle_box.scale.is_equal_approx(Vector3.ONE), "R1: La escala de PuzzleBox se mantiene en Vector3.ONE")

	_assert(not hud.is_reference_overlay_visible(), "R2: La superposición de referencia inicia oculta")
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

	# El primer clic simple NO debe activar doble clic
	send_box_click.call(true, false)
	send_box_click.call(false, false)
	_assert(not hud.is_reference_overlay_visible(), "R2: Un clic simple en PuzzleBox no abre la superposición de referencia")

	# El segundo clic (doble clic) abre la superposición mientras la caja 3D queda fija
	send_box_click.call(true, true)
	send_box_click.call(false, false)
	_assert(hud.is_reference_overlay_visible(), "R2: Doble clic en PuzzleBox 3D abre la superposición flotante de referencia")
	_assert(hud._ref_texture_rect.texture == board.current_texture, "R2: La superposición flotante de referencia muestra la portada del puzle actual")
	_assert(board.puzzle_box.position.is_equal_approx(box_pos_before) and board.puzzle_box.scale.is_equal_approx(Vector3.ONE), "R2: PuzzleBox 3D permanece en su lugar y sin escalar tras doble clic")

	# El segundo doble clic oculta la superposición
	send_box_click.call(true, false)
	send_box_click.call(false, false)
	send_box_click.call(true, true)
	send_box_click.call(false, false)
	_assert(not hud.is_reference_overlay_visible(), "R2: El segundo doble clic oculta la superposición flotante de referencia")

	# El botón de cerrar y la tecla ESC también ocultan la superposición
	send_box_click.call(true, false)
	send_box_click.call(false, false)
	send_box_click.call(true, true)
	send_box_click.call(false, false)
	_assert(hud.is_reference_overlay_visible(), "R2: La superposición se vuelve a abrir con doble clic")
	hud._ref_close_btn.pressed.emit()
	_assert(not hud.is_reference_overlay_visible(), "R2: El botón cerrar oculta la superposición de referencia")

	hud.show_reference_overlay()
	var esc_ev := InputEventKey.new()
	esc_ev.keycode = KEY_ESCAPE
	esc_ev.pressed = true
	hud._unhandled_input(esc_ev)
	_assert(not hud.is_reference_overlay_visible(), "R2: La tecla ESC oculta la superposición de referencia")

	# Regresión R2: Arrastrar la caja >24px, volver al píxel inicial y hacer double_click inmediato NO debe abrir la superposición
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
	_assert(not hud.is_reference_overlay_visible(), "Regresión R2: Arrastrar, volver y double_click inmediato no abre la superposición de referencia")
	send_box_click.call(true, true)
	send_box_click.call(false, false)
	_assert(hud.is_reference_overlay_visible(), "Regresión R2: El siguiente doble clic tras arrastrar y volver sí abre la superposición de referencia")
	hud.hide_reference_overlay()
	_assert(not hud.is_reference_overlay_visible(), "Regresión R2: Cierra limpiamente la superposición de referencia tras la prueba de arrastre")


func _test_flip_rotation_and_snap(board: PuzzleBoard) -> void:
	# Probar volteo bidireccional (boca abajo -> boca arriba y vuelta a boca abajo)
	var p0: PuzzlePiece = board.get_piece_at(0, 0)
	p0.flip_instant_face_up()
	_assert(not p0.is_face_down, "La pieza queda boca arriba tras voltearla")
	p0.toggle_flip()
	p0._process(0.15) # Pasado el punto medio 0.5
	p0._process(0.15)
	_assert(p0.is_face_down, "toggle_flip por doble clic humano vuelve a poner la pieza suelta boca abajo")
	p0.flip_instant_face_up()

	# Probar rotación + auto-encaje: 180° mal NO encaja, 30° de desvío SÍ encaja
	var p1: PuzzlePiece = board.get_piece_at(1, 0)
	p1.flip_instant_face_up()
	p0.cluster.set_rotation_around_pivot(0.0, p0.position, true)
	p1.cluster.set_rotation_around_pivot(PI, p1.position, true) # 180° de desvío
	var expected_p1: Vector3 = p0.cluster.get_expected_world_pos_for(1, 0)
	board.move_cluster_to_world_pos(p1.cluster, p1, expected_p1)
	_assert(board.try_snap_cluster(p1.cluster, true) == 0, "Una pieza rotada 180° no encaja por error")

	p1.cluster.set_rotation_around_pivot(deg_to_rad(30.0), p1.position, true) # Dentro del margen de auto-encaje de +-50°
	var merges: int = board.try_snap_cluster(p1.cluster, true)
	_assert(merges == 1 and p0.cluster == p1.cluster and board.main_blob == p0.cluster, "Auto-encaje rota y une dentro de +-50° y establece main_blob")
	_assert(p0.neighbors.size() == 2 and p0.cluster.frontier_pieces.size() > 0, "La pieza de esquina almacena 2 vecinos y el grupo mantiene frontier_pieces no vacío")

	# Regresión de rotación rígida: rotar un grupo multipieza mantiene espaciado XZ y rotation.y sincronizados cada fotograma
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
	_assert(rigid_ok and absf(wrapf(blob_cl.rotation_rad - PI * 0.5, -PI, PI)) < 0.001, "La rotación rígida del grupo mantiene espaciado XZ y rotation.y sincronizados en cada fotograma intermedio")
	blob_cl.set_rotation_around_pivot(0.0, blob_cl.get_center_world_pos(), true)

	# Resaltado boca abajo y mezcla de piezas sin ordenar
	board.set_highlight_facedown(true)
	_assert(board.is_highlight_facedown_active(), "El resaltado de piezas boca abajo se activa correctamente")
	board.set_highlight_facedown(false)
	board.shuffle_unsorted_pieces()
	_assert(p0.cluster.size() == 2, "Mezclar piezas sin ordenar mantiene intacto el main_blob conectado")


func _test_box_bottom_and_plates(board: PuzzleBoard) -> void:
	var main_inst: Node = board.get_parent()
	var hud: HUD = main_inst.get_node("CanvasLayer/HUD") as HUD
	var shop: ShopSidebar = main_inst.get_node("CanvasLayer/ShopSidebar") as ShopSidebar
	var box_width_tier0: float = board.puzzle_box.box_size.x

	# R3: La tapa (PuzzleBox) NO es bandeja; la base vacía (PuzzleBoxBottom) SÍ es la bandeja inicial gratuita
	_assert(GameState.get_upgrade_level(GameCatalog.UpgradeId.SORTING_PLATE) == 0 and board.plates.is_empty(), "R3: El juego inicia con 0 bandejas de clasificación compradas")
	var box_as_node: Node = board.puzzle_box
	_assert(not (box_as_node is SortingPlate), "R3: La tapa PuzzleBox NO es SortingPlate (el arte queda despejado)")
	_assert(board.puzzle_box_bottom != null and board.puzzle_box_bottom is SortingPlate, "R3: La base vacía PuzzleBoxBottom hereda de SortingPlate")
	_assert(board.puzzle_box_bottom.find_children("*", "Label3D", true, false).is_empty(), "R4: PuzzleBoxBottom tiene cero nodos Label3D")
	_assert(board.find_plate_for_drop(board.puzzle_box.position) == null, "R3: Soltar sobre la tapa PuzzleBox NO coloca la pieza en la tapa")
	_assert(board.find_plate_for_drop(board.puzzle_box_bottom.position) == board.puzzle_box_bottom, "R3: Soltar sobre PuzzleBoxBottom detecta la caja vacía como bandeja de clasificación")

	var p2: PuzzlePiece = board.get_piece_at(2, 0)
	p2.flip_instant_face_up()
	_assert(board.find_best_plate_for_hue(p2.hue_bucket) == board.puzzle_box_bottom, "R3: El Clasificador de Color apunta a PuzzleBoxBottom vacía con 0 bandejas compradas")
	var box_slot: Vector3 = board.puzzle_box_bottom.get_next_slot_world_pos()
	board.puzzle_box_bottom.add_piece(p2)
	p2.position.x = box_slot.x
	p2.position.z = box_slot.z
	p2.cluster.sync_origin_from_piece(p2)
	_assert(p2.current_plate == board.puzzle_box_bottom and p2.get_plate_bonus_active() and p2.base_y > PuzzleBoxBottom.FLOOR_THICKNESS, "R3: La pieza guardada en PuzzleBoxBottom recibe bono de bandeja y reposa en el fondo interior")
	_assert(board.puzzle_box_bottom.assigned_hue_bucket == -1, "R3: PuzzleBoxBottom mantiene cubo de matiz neutro comodín (-1)")

	p2.set_lifted(true)
	p2._process(1.0)
	_assert(p2.position.y > PuzzleBoxBottom.WALL_HEIGHT, "R3: La pieza elevada en PuzzleBoxBottom supera las paredes de la caja abierta")
	p2.set_lifted(false)
	p2._process(1.0)

	var p2_before_drag: Vector3 = p2.position
	var box_before_drag: Vector3 = board.puzzle_box_bottom.position
	board.puzzle_box_bottom.move_to_world_xz(box_before_drag.x + 1.5, box_before_drag.z + 1.0)
	var box_delta: Vector3 = board.puzzle_box_bottom.position - box_before_drag
	_assert(Vector2(p2.position.x - p2_before_drag.x, p2.position.z - p2_before_drag.z).distance_to(Vector2(box_delta.x, box_delta.z)) < 0.001, "R3: Arrastrar PuzzleBoxBottom mueve las piezas guardadas según el delta exacto")

	var frontier_match: Dictionary = board.find_frontier_match_for_cluster(board.main_blob, false, -1, null)
	_assert(not frontier_match.is_empty() and frontier_match["piece"] == p2 and bool(frontier_match["from_plate"]), "R3: La búsqueda de frontera del Auto-Cursor elige pieza de la caja vacía con bono from_plate")

	# Regresión R3: Encajar un vecino en pieza guardada en la base la desprende de la caja y conserva el espaciado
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
	_assert(snap_merges == 1 and pa.cluster == pb.cluster and pa.cluster.size() == 2, "Regresión R3: Un vecino encaja sobre una pieza guardada en la base de la caja")
	_assert(pa.current_plate == null and not (pa in board.puzzle_box_bottom.stored_pieces) and pa.base_y < 0.03, "Regresión R3: Absorber la pieza guardada la desprende de puzzle_box_bottom y la baja al base_y de la mesa")
	var pa_before_box_move: Vector3 = pa.position
	var pb_before_box_move: Vector3 = pb.position
	var expected_cluster_spacing: float = Vector2(pb_before_box_move.x - pa_before_box_move.x, pb_before_box_move.z - pa_before_box_move.z).length()
	board.puzzle_box_bottom.move_to_world_xz(board.puzzle_box_bottom.position.x + 2.0, board.puzzle_box_bottom.position.z + 1.5)
	var actual_cluster_spacing: float = Vector2(pb.position.x - pa.position.x, pb.position.z - pa.position.z).length()
	_assert(absf(actual_cluster_spacing - expected_cluster_spacing) < 0.001 and pa.position.distance_to(pa_before_box_move) < 0.001, "Regresión R3: Mover puzzle_box_bottom conserva el espaciado de piezas en el grupo unido")

	# Verificación de límites dinámicos R1 y reajuste al cambiar relación de aspecto
	board.puzzle_box.move_to_world_xz(999.0, 999.0)
	_assert(absf(board.puzzle_box.position.x) + board.puzzle_box.box_size.x * 0.5 <= PuzzleBoard.TABLE_SIZE.x * 0.5 and absf(board.puzzle_box.position.z) + board.puzzle_box.box_size.y * 0.5 <= PuzzleBoard.TABLE_SIZE.y * 0.5, "R1: PuzzleBox se limita dinámicamente dentro de los bordes de mesa 46x30")
	board.puzzle_box.update_cover(board.current_texture, 1.80, "50", "Wide Aspect")
	board.puzzle_box.move_to_world_xz(999.0, 999.0)
	board.puzzle_box.update_cover(board.current_texture, 0.85, "50", "Portrait Aspect")
	_assert(absf(board.puzzle_box.position.x) + board.puzzle_box.box_size.x * 0.5 <= PuzzleBoard.TABLE_SIZE.x * 0.5 and absf(board.puzzle_box.position.z) + board.puzzle_box.box_size.y * 0.5 <= PuzzleBoard.TABLE_SIZE.y * 0.5, "Regresión R1: PuzzleBox.update_cover() reajusta límites dentro de TABLE_SIZE al cambiar aspecto 1.80 -> 0.85")

	# Desbloqueo de tienda y precios de Economy 2.0 (Auto-Cursor = 15 Cr, Color Sorter = 25 Cr)
	_assert(absf(GameState.get_upgrade_cost(GameCatalog.UpgradeId.AUTO_CURSOR).to_float() - 15.0) < 0.01, "El primer Auto-Cursor cuesta 15 Cr")
	_assert(absf(GameState.get_upgrade_cost(GameCatalog.UpgradeId.COLOR_SORTER).to_float() - 25.0) < 0.01, "El primer Clasificador de Color cuesta 25 Cr")
	GameState.add_credits(BigNumber.from_float(5.0))
	_assert(GameState.shop_unlocked and shop._panel.visible, "La tienda se desbloquea y abre automáticamente al llegar a 15 Cr")

	# R4: La SortingPlate comprada tiene cero nodos Label3D
	GameState.add_credits(BigNumber.from_float(500.0))
	_assert(GameState.buy_upgrade(GameCatalog.UpgradeId.SORTING_PLATE), "R4: Se puede comprar la primera SortingPlate")
	_assert(board.plates.size() == 1, "R4: La bandeja comprada se añade a board.plates")
	_assert(board.plates[0].find_children("*", "Label3D", true, false).is_empty(), "R4: SortingPlate no contiene nodos Label3D")

	# No se puede saltar al nivel 1 antes de comprar licencia
	GameState.select_tier(1)
	_assert(GameState.current_tier_index == 0, "No se pueden seleccionar niveles bloqueados gratis")

	GameState.add_credits(BigNumber.from_float(12000.0))
	for _i in range(6):
		GameState.buy_upgrade(GameCatalog.UpgradeId.CURSOR_AGILITY)
	_assert(GameState.is_teleport_mode_active(), "El modo de teletransporte rápido se activa en Agilidad de Cursor Nv. 6")

	_assert(GameState.buy_next_tier_unlock(), "Se puede comprar la licencia del puzle Sobremesa 100 (2,500 Cr)")
	_assert(GameState.unlocked_tier_max == 1 and GameState.current_tier_index == 1 and board.pieces.size() == 50, "Comprar Sobremesa 100 encola el nivel para el siguiente puzle sin interrumpir el tablero de 50 piezas")
	_assert(hud._tier_lbl.text.begins_with("Next: " + str(GameCatalog.TIERS[1]["name"])), "El HUD muestra claramente que el siguiente tamaño de puzle está en cola")
	main_inst._start_next_painting()
	_assert(board.pieces.size() == 100 and GameState.active_tier_index == 1, "El siguiente puzle inicia con el tamaño encolado Sobremesa 100 (100 piezas)")
	_assert(board.puzzle_box_bottom.stored_pieces.is_empty(), "R3: Iniciar un nuevo puzle vacía las piezas guardadas en PuzzleBoxBottom")
	_assert(absf(board.puzzle_box.box_size.x - box_width_tier0) < 0.001, "R1: El ancho de PuzzleBox se mantiene idéntico entre niveles de puzle")
	_assert(hud._ref_texture_rect.texture == board.current_texture, "R2: La ilustración de la superposición de referencia se actualiza al cambiar de puzle/nivel")


func _test_agents_and_automation(_main_inst: Node, board: PuzzleBoard, hud: HUD, agent_mgr: AgentManager) -> void:
	# Regresión R3: find_seed_piece() prefiere piezas sueltas fuera de bandeja y AutoCursor ISLAND + teletransporte saca semillas de puzzle_box_bottom
	GameState.add_credits(BigNumber.from_float(5000.0))
	_assert(GameState.buy_upgrade(GameCatalog.UpgradeId.AUTO_CURSOR) and GameState.buy_upgrade(GameCatalog.UpgradeId.AUTO_CURSOR), "Regresión R3: Se pueden comprar 2 AutoCursors (BORDER + ISLAND)")
	_assert(hud._auto_row.visible, "Los botones de control de automatización aparecen tras comprar el primer asistente")
	var island_cursor: AutoCursor = null
	for cur in agent_mgr.cursors:
		if cur.strategy == AutoCursor.Strategy.ISLAND:
			island_cursor = cur
			break
	_assert(island_cursor != null, "Regresión R3: Se generó el AutoCursor con Strategy.ISLAND")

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

	# Verificar que find_seed_piece prefiere pieza suelta fuera de bandeja cuando hay disponible
	var loose_a: PuzzlePiece = board.get_piece_at(6, 6)
	var loose_b: PuzzlePiece = board.get_piece_at(7, 6)
	loose_a.flip_instant_face_up()
	loose_b.flip_instant_face_up()
	var picked_seed: PuzzlePiece = board.find_seed_piece(false, -1)
	_assert(picked_seed != null and picked_seed.current_plate == null, "Regresión R3: find_seed_piece() prefiere candidatas sueltas fuera de bandeja antes que piezas en bandeja")
	loose_a.is_face_down = true
	loose_a._push_state_uniform()
	loose_b.is_face_down = true
	loose_b._push_state_uniform()

	# Ahora solo quedan boca arriba piezas guardadas en puzzle_box_bottom sobre ISLAND_ZONES[1]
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
	_assert(board.clusters.size() < board.pieces.size() and not multi_cluster_on_box and not island_still_on_plate, "Regresión R3: AutoCursor ISLAND + modo teletransporte construye fuera de puzzle_box_bottom sin grupos multipieza en stored_pieces")

	# Regresiones R3: SHAPE, BORDER e ISLAND (incluyendo interrupt_piece() a mitad de búsqueda) con puzzle_box_bottom solapando ancla/zona
	GameState.add_credits(BigNumber.from_float(1000000.0))
	_assert(GameState.buy_upgrade(GameCatalog.UpgradeId.AUTO_CURSOR), "Regresión R3: Se puede comprar el tercer AutoCursor (SHAPE)")
	var border_cursor: AutoCursor = null
	var shape_cursor: AutoCursor = null
	for cur in agent_mgr.cursors:
		if cur.strategy == AutoCursor.Strategy.BORDER:
			border_cursor = cur
		elif cur.strategy == AutoCursor.Strategy.SHAPE:
			shape_cursor = cur
	_assert(border_cursor != null and shape_cursor != null, "Regresión R3: Se generaron los AutoCursors BORDER y SHAPE")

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

	# 1) Strategy.SHAPE con puzzle_box_bottom solapando STARTER_ANCHOR
	setup_box_only.call(PuzzleBoard.STARTER_ANCHOR)
	shape_cursor._timer = 0.0
	for _step in range(25):
		shape_cursor._process(0.5)
	var shape_res: Dictionary = count_buried_in_box.call()
	_assert(board.clusters.size() < board.pieces.size() and int(shape_res["buried"]) == 0 and int(shape_res["multi_stored"]) == 0, "Regresión R3: Strategy.SHAPE + modo teletransporte saca semillas fuera de puzzle_box_bottom (enterradas=%d)" % int(shape_res["buried"]))

	# 2) Strategy.BORDER con puzzle_box_bottom solapando STARTER_ANCHOR
	setup_box_only.call(PuzzleBoard.STARTER_ANCHOR)
	border_cursor._timer = 0.0
	for _step in range(25):
		border_cursor._process(0.5)
	var border_res: Dictionary = count_buried_in_box.call()
	_assert(board.clusters.size() < board.pieces.size() and int(border_res["buried"]) == 0 and int(border_res["multi_stored"]) == 0, "Regresión R3: Strategy.BORDER + modo teletransporte inicia bordes fuera de puzzle_box_bottom sin solapar STARTER_ANCHOR (enterradas=%d)" % int(border_res["buried"]))

	# 3) Strategy.ISLAND + interrupt_piece() a mitad de búsqueda con puzzle_box_bottom solapando ISLAND_ZONES[zone_index]
	var island_zone_pos: Vector3 = board.get_island_zone_pos(island_cursor.island_zone_index)
	setup_box_only.call(island_zone_pos)
	var prev_agility: int = int(GameState.upgrade_levels.get(GameCatalog.UpgradeId.CURSOR_AGILITY, 6))
	GameState.upgrade_levels[GameCatalog.UpgradeId.CURSOR_AGILITY] = 0
	island_cursor._state = AutoCursor.State.IDLE
	island_cursor._idle_scan_cooldown = 0.0
	island_cursor._process(0.05)
	var seek_piece: PuzzlePiece = island_cursor._anchor_piece_in_moving
	_assert(seek_piece != null and island_cursor.my_island_cluster != null and island_cursor._state == AutoCursor.State.SEEKING, "Regresión R3: Strategy.ISLAND entra en SEEKING para una semilla guardada en la caja")
	island_cursor.interrupt_piece(seek_piece)
	_assert(island_cursor.my_island_cluster == null, "Regresión R3: interrupt_piece() a mitad de búsqueda limpia el singleton my_island_cluster")
	GameState.upgrade_levels[GameCatalog.UpgradeId.CURSOR_AGILITY] = prev_agility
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
	_assert(board.clusters.size() < board.pieces.size() and int(island_res["buried"]) == 0 and int(island_res["multi_stored"]) == 0 and not island_plated_after_interrupt, "Regresión R3: Strategy.ISLAND tras interrupt_piece() construye fuera de puzzle_box_bottom superpuesta (enterradas=%d)" % int(island_res["buried"]))

	# Regresión: ColorSorter en teletransporte sigue ordenando piezas en bandejas y AutoCursor prioriza piezas en bandeja
	_assert(GameState.buy_upgrade(GameCatalog.UpgradeId.COLOR_SORTER), "Se puede comprar ColorSorter para verificar teletransporte")
	var sorter: ColorSorter = agent_mgr.sorters[0]
	board.start_new_puzzle(board.current_image, 10, 5)
	for cur in agent_mgr.cursors:
		cur.reset_for_new_board()
	sorter.reset_for_new_board()
	var plated_before: int = board.puzzle_box_bottom.stored_pieces.size()
	sorter._timer = 0.0
	for _s in range(5):
		sorter._process(0.5)
	_assert(board.puzzle_box_bottom.stored_pieces.size() > plated_before or board.plates[0].stored_pieces.size() > 0, "ColorSorter en teletransporte mueve activamente piezas boca arriba a las bandejas")

	# Regresión: Pausar automatización y detener al faltar 1 pieza
	GameState.set_automation_paused(true)
	var before_paused_clusters: int = board.clusters.size()
	border_cursor._timer = 0.0
	border_cursor._process(1.0)
	_assert(board.clusters.size() == before_paused_clusters, "Pausar automatización impide que AutoCursor realice movimientos")
	GameState.set_automation_paused(false)

	# Unir hasta 2 grupos (falta 1 enlace) y verificar que detener en 1 restante frena a AutoCursor
	for p in board.pieces:
		p.flip_instant_face_up()
	var anchor_p: PuzzlePiece = board.get_piece_at(0, 0)
	anchor_p.cluster.set_rotation_around_pivot(PI * 0.5, anchor_p.position, true) # Iniciar vertical (90°)
	while board.clusters.size() > 2:
		var other_cl: PuzzleCluster = board.clusters[1] if board.clusters[0] == anchor_p.cluster else board.clusters[0]
		board.merge_clusters(anchor_p.cluster, other_cl, anchor_p.position, true)
	_assert(board.clusters.size() == 2, "Tablero reducido a 2 grupos (queda 1 pieza)")
	GameState.set_stop_at_one_left(true)
	border_cursor._timer = 0.0
	for _k in range(5):
		border_cursor._process(0.5)
	_assert(board.clusters.size() == 2, "Detener al quedar 1 detiene a AutoCursor cuando falta 1 pieza")
	GameState.set_stop_at_one_left(false)

	# Completar la última pieza y verificar que el puzle se alinea verticalmente (0°) aunque estuviera a 90°
	var final_cl: PuzzleCluster = board.clusters[1] if board.clusters[0] == anchor_p.cluster else board.clusters[0]
	var completed_cl: PuzzleCluster = board.merge_clusters(anchor_p.cluster, final_cl, anchor_p.position, true)
	_assert(absf(completed_cl.rotation_rad) < 0.001, "El puzle completado se autoalinea derecho (0°) hacia la pantalla")
	_assert(hud._progress_lbl.text.contains("% Complete"), "El HUD muestra '% Complete' en lugar de enlaces")


func _test_gallery_and_1000_board(main_inst: Node, board: PuzzleBoard) -> void:
	# Verificación de galería: resolver desbloquea el cuadro actual; rejugar desde Galería activa modo manual y carga el cuadro
	var solved_pid: String = GameState.current_painting_id
	_assert(not solved_pid.is_empty() and GameState.is_painting_solved(solved_pid), "Resolver un puzle lo desbloquea en la Galería")
	var gallery: GalleryModal = main_inst.get_node("CanvasLayer/GalleryModal") as GalleryModal
	_assert(gallery != null and not gallery.is_open(), "GalleryModal se monta correctamente e inicia cerrado")
	gallery.open_gallery()
	_assert(gallery.is_open() and gallery._grid.get_child_count() == GalleryModal.CARDS_PER_PAGE and main_inst.painting_library.get_catalog_count() >= 300, "GalleryModal pagina 48 tarjetas por página sobre el catálogo expandido (>= 300 obras)")
	_assert(gallery._total_pages > 1 and gallery._prev_btn.disabled and not gallery._next_btn.disabled, "GalleryModal habilita paginación cuando el catálogo supera 48 obras")
	gallery._next_btn.pressed.emit()
	await get_tree().process_frame
	_assert(gallery._current_page == 1 and gallery._grid.get_child_count() == GalleryModal.CARDS_PER_PAGE, "GalleryModal avanza a la página 2 manteniendo 48 tarjetas")
	GameState.set_automation_paused(false)
	gallery.replay_painting_requested.emit(solved_pid)
	_assert(GameState.automation_paused and GameState.current_painting_id == solved_pid, "Rejugar desde la Galería cambia a Modo Manual y carga el cuadro seleccionado")
	gallery.close_gallery()

	# Anclaje del jugador: al tocar main_blob, el imán central deja de atraerlo
	GameState.set_automation_paused(false)
	var pa_m: PuzzlePiece = board.get_piece_at(0, 0)
	var pb_m: PuzzlePiece = board.get_piece_at(1, 0)
	pa_m.flip_instant_face_up()
	pb_m.flip_instant_face_up()
	board.merge_clusters(pa_m.cluster, pb_m.cluster, pa_m.position, true)
	_assert(board.main_blob_player_anchored, "Cuando el jugador encaja en main_blob queda anclado en su posición elegida")
	board.main_blob.translate_xz(Vector3(8.0 - board.main_blob.get_center_world_pos().x, 0.0, 5.0 - board.main_blob.get_center_world_pos().z))
	var anchored_pos: Vector3 = board.main_blob.get_center_world_pos()
	board._process(0.5)
	_assert(board.main_blob.get_center_world_pos().distance_to(anchored_pos) < 0.001, "El imán central no devuelve main_blob anclado por el jugador hacia el centro")

	# Regresión: puzle de 1000 piezas (40x25) usa materiales frontal/trasero separados y reparte ~50/50 boca arriba/abajo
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
	_assert(board.pieces.size() == 1000 and fd_1k > 350 and fd_1k < 650 and front_mat_count == (1000 - fd_1k) and back_mat_count == fd_1k, "El puzle de 1000 piezas reparte ~50/50 boca arriba/abajo con materiales exactos (boca abajo: %d)" % fd_1k)


func _test_table_clamping_sorter_and_vows(main_inst: Node, board: PuzzleBoard, hud: HUD, agent_mgr: AgentManager) -> void:
	# --- VERIFICACIÓN FASE 2 Y REDISEÑO HOMO LUDENS ---
	var hall_mgr: HallManager = main_inst.get_node("HallManager") as HallManager
	_assert(hall_mgr != null, "Rediseño: HallManager montado en la escena principal")

	# 0. Patas 3D de mesa y sujeción estricta al tablero (evita piezas o volteadores fuera de 36x24)
	GameState.reset_state()
	board.apply_table_size()
	agent_mgr.sync_agents()
	_assert(board.table_furniture != null and board.table_furniture.legs.size() == 4, "Rediseño: La Mesa #1 tiene mobiliario de madera 3D real con 4 patas")

	board.start_new_puzzle(board.current_image, 10, 5)
	var half_t0: Vector2 = GameState.get_table_dimensions() * 0.5
	var all_pieces_on_table: bool = true
	for p in board.pieces:
		if absf(p.position.x) > half_t0.x - 0.5 or absf(p.position.z) > half_t0.y - 0.5:
			all_pieces_on_table = false
			break
	_assert(all_pieces_on_table, "Rediseño: Todas las piezas dispersadas aparecen estrictamente dentro de los bordes de la mesa 36x24")

	GameState.add_credits(BigNumber.from_float(500000.0))
	for _fi in range(12):
		GameState.buy_upgrade(GameCatalog.UpgradeId.PIECE_FLIPPER)
	var all_flippers_on_table: bool = (agent_mgr.flippers.size() == 12)
	for fl in agent_mgr.flippers:
		if absf(fl.position.x) > half_t0.x - 0.5 or absf(fl.position.z) > half_t0.y - 0.5:
			all_flippers_on_table = false
			break
	_assert(all_flippers_on_table, "Rediseño: Los 12 PieceFlippers se distribuyen dentro de la mesa 36x24 (sin caer al vacío)")

	# 0a-2. Regresión de ColorSorter en teletransporte y distribución adaptativa en 6 bandejas sobre cuadro sepia
	for _pi in range(6):
		GameState.buy_upgrade(GameCatalog.UpgradeId.SORTING_PLATE)
	GameState.buy_upgrade(GameCatalog.UpgradeId.COLOR_SORTER)
	for _ai in range(6):
		GameState.buy_upgrade(GameCatalog.UpgradeId.CURSOR_AGILITY)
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
	_assert(escaped_count == 0 and off_plate_stored == 0, "Regresión: ColorSorter en teletransporte mantiene todas las piezas ordenadas dentro de la mesa 36x24 y dentro de su bandeja (escapadas=%d, fuera=%d)" % [escaped_count, off_plate_stored])
	_assert(used_purchased_plates == 6 and unaligned_plated == 0, "Mejora: Agrupación adaptativa de paleta + ColorSorter llena LAS 6 bandejas compradas derechas incluso en un cuadro sepia (usadas=%d/6)" % used_purchased_plates)

	# 0b. Textos flotantes +Cr solo para humanos y lectura continua de Cr/s
	for ch in hud._popup_layer.get_children():
		ch.free()
	board.connection_made_at.emit(Vector3.ZERO, BigNumber.from_float(50.0), false)
	_assert(hud._popup_layer.get_child_count() == 0, "Rediseño: El encaje automático genera CERO popups flotantes de +Cr")
	board.connection_made_at.emit(Vector3.ZERO, BigNumber.from_float(50.0), true)
	_assert(hud._popup_layer.get_child_count() == 1, "Rediseño: El encaje humano genera un popup flotante de +Cr")
	GameState.add_credits(BigNumber.from_float(250.0), true)
	_assert(GameState.get_credits_per_sec().to_float() > 0.0, "Rediseño: El rastreador de Cr/s reporta correctamente los ingresos automatizados")

	# 0c. Votos Homo Ludens (Lienzo Ciego, Mano Pura, Manto Sombrío) y Sellos de Obra Maestra en Galería
	GameState.toggle_vow(GameCatalog.VowId.BLIND_CANVAS)
	GameState.toggle_vow(GameCatalog.VowId.PURE_HAND)
	GameState.toggle_vow(GameCatalog.VowId.SHADOW_SPREAD)
	GameState.set_painting_info("Vow Test Painting", "Vermeer", "Archive", "vow_test_painting")
	main_inst._build_board_for_current_tier(board.current_image)
	_assert(board.puzzle_box.is_blind_shrouded(), "Homo Ludens: El voto Lienzo Ciego cubre la ilustración de la tapa 3D")
	hud.show_reference_overlay()
	_assert(not hud.is_reference_overlay_visible(), "Homo Ludens: El voto Lienzo Ciego bloquea la vista previa flotante de referencia")
	_assert(GameState.automation_paused and GameState.is_vow_active_and_intact(GameCatalog.VowId.PURE_HAND), "Homo Ludens: El voto Mano Pura pausa la automatización en la Mesa #1")
	_assert(board.get_face_down_count() == board.pieces.size(), "Homo Ludens: El voto Manto Sombrío reparte el 100% de las piezas boca abajo")

	# Reactivar automatización a mitad del puzle rompe Mano Pura conservando Lienzo Ciego y Manto Sombrío intactos
	GameState.set_automation_paused(false)
	_assert(not GameState.is_vow_active_and_intact(GameCatalog.VowId.PURE_HAND) and GameState.get_intact_vow_count() == 2, "Homo Ludens: Reactivar asistentes a mitad del lienzo rompe el voto Mano Pura limpiamente")
	GameState.mark_puzzle_completed()
	_assert(GameState.get_painting_seals("vow_test_painting") == 2 and GameState.get_masterpiece_seal_count() >= 1, "Homo Ludens: Completar con votos intactos estampa Sellos de Obra Maestra permanentes en la Galería")
	# Limpiar votos seleccionados para las pruebas siguientes
	GameState.toggle_vow(GameCatalog.VowId.BLIND_CANVAS)
	GameState.toggle_vow(GameCatalog.VowId.PURE_HAND)
	GameState.toggle_vow(GameCatalog.VowId.SHADOW_SPREAD)


func _test_research_cosmetics_potlatch_and_hall(main_inst: Node, board: PuzzleBoard, hud: HUD, agent_mgr: AgentManager) -> void:
	var hall_mgr: HallManager = main_inst.get_node("HallManager") as HallManager

	# 1. Curva de precisión inicial e Investigación cronometrada (incluyendo Mesa Grande I/II y Volteo en Lote)
	GameState.reset_state()
	board.apply_table_size()
	_assert(absf(GameState.get_cursor_base_accuracy() - 0.22) < 0.001, "Fase 2: Los Auto-Cursores inician torpes con 22% de precisión base")
	_assert(GameState.get_table_dimensions().is_equal_approx(Vector2(36.0, 24.0)), "Fase 2: El tamaño inicial de mesa es 36x24 antes de investigar Mesa Grande")
	GameState.add_credits(BigNumber.from_float(1000000.0))

	_assert(GameState.start_research(GameCatalog.ResearchId.BORDER_INTUITION), "Fase 2: Se puede iniciar la investigación cronometrada Intuición de Bordes")
	GameState._process(20.0)
	_assert(GameState.has_research(GameCatalog.ResearchId.BORDER_INTUITION) and absf(GameState.get_cursor_base_accuracy() - 0.32) < 0.001, "Fase 2: Completar Intuición de Bordes sube la precisión al 32%")

	_assert(GameState.start_research(GameCatalog.ResearchId.TABLE_EXT_1), "Fase 2: Se puede iniciar la investigación Mesa Grande I")
	GameState._process(25.0)
	_assert(GameState.has_research(GameCatalog.ResearchId.TABLE_EXT_1) and GameState.get_table_dimensions().is_equal_approx(Vector2(46.0, 30.0)), "Fase 2: Mesa Grande I amplía la mesa a 46x30")
	_assert((board._table_mesh.mesh as PlaneMesh).size.is_equal_approx(Vector2(46.0, 30.0)), "Fase 2: La malla PlaneMesh 3D de FeltTable se redimensiona dinámicamente a 46x30")

	_assert(GameState.start_research(GameCatalog.ResearchId.TABLE_EXT_2), "Fase 2: Se puede iniciar la investigación Mesa Grande II")
	GameState._process(55.0)
	_assert(GameState.get_table_dimensions().is_equal_approx(Vector2(58.0, 38.0)), "Fase 2: Mesa Grande II amplía la mesa a 58x38")

	_assert(GameState.start_research(GameCatalog.ResearchId.BATCH_FLIPPING), "Fase 2: Se puede iniciar la investigación Volteo en Lote")
	GameState._process(40.0)
	_assert(GameState.get_flipper_batch_size() == 3, "Fase 2: Volteo en Lote aumenta a 3 el lote de PieceFlipper")

	# 2. Cosméticos (Tema del tapete + Paleta de aura de asistentes)
	_assert(GameState.buy_or_equip_table_theme(GameCatalog.ThemeId.CRIMSON_VELVET) and GameState.active_table_theme == GameCatalog.ThemeId.CRIMSON_VELVET, "Fase 2: Se puede comprar y equipar el tema de mesa Terciopelo Carmesí")
	var shader_center: Color = board._table_mat.get_shader_parameter("center_color")
	_assert(shader_center.is_equal_approx(GameState.TABLE_THEMES[GameCatalog.ThemeId.CRIMSON_VELVET]["center"]), "Fase 2: El shader de la mesa se actualiza inmediatamente al equipar cosmético")
	_assert(GameState.buy_or_equip_helper_palette(GameCatalog.PaletteId.GILDED) and GameState.active_helper_palette == GameCatalog.PaletteId.GILDED, "Fase 2: Se puede comprar y equipar la paleta de asistentes Latón Dorado")

	# 3. Gran Potlatch (Reencarnación con reinicio duro) y Árbol de habilidades permanente
	GameState.solved_paintings["test_masterpiece"] = {"solve_count": 1, "best_pieces": 1000, "masterpiece_seals": 3}
	GameState.active_tier_index = 5 # Gran 1000
	GameState.unlocked_tier_max = 5
	GameState.add_credits(BigNumber.from_float(5000000.0))
	GameState.mark_puzzle_completed()
	_assert(GameState.has_conquered_1000 and GameState.can_reincarnate(), "Fase 2: Conquistar el puzle de 1000 piezas desbloquea el Gran Potlatch")
	var ep_gained: int = GameState.perform_reincarnation()
	_assert(ep_gained >= 5 and GameState.reincarnation_count == 1 and GameState.epiphany == ep_gained, "Fase 2: El Gran Potlatch otorga Epifanía e incrementa el contador (%d Ep)" % ep_gained)
	_assert(GameState.credits.is_zero() and GameState.completed_research.is_empty() and GameState.unlocked_tier_max == 0, "Fase 2: El Gran Potlatch reinicia Créditos, Investigación y licencias de nivel")
	_assert(GameState.is_painting_solved("test_masterpiece") and GameState.get_painting_seals("test_masterpiece") == 3 and GameState.active_table_theme == GameCatalog.ThemeId.CRIMSON_VELVET and GameState.active_helper_palette == GameCatalog.PaletteId.GILDED, "Fase 2: Desbloqueos de Galería, Sellos de Obra Maestra y Cosméticos persisten tras el Potlatch")
	_assert(GameState.is_void_era_unlocked() and GameState.get_max_playable_tier_index() == GameCatalog.TIERS.size() - 1, "Fase 2: El primer Potlatch desbloquea el Acto II Grandes Ediciones hasta 1e20")
	_assert(not GameState.can_reincarnate(), "Regresión Ascenso: No se puede volver a ascender gratis con 0 créditos en la nueva partida")

	# Comprar habilidades permanentes de Prestigio y verificar que el segundo Potlatch genera Séquito Inicial y Bandejas Retenidas
	GameState.epiphany = 50
	_assert(GameState.buy_skill(GameCatalog.SkillId.STARTING_ENTOURAGE) and GameState.buy_skill(GameCatalog.SkillId.RETAINED_PLATES) and GameState.buy_skill(GameCatalog.SkillId.UPRIGHT_UNBOX), "Fase 2: Se pueden comprar habilidades permanentes de Epifanía")
	_assert(absf(GameState.get_face_down_ratio() - 0.35) < 0.001, "Fase 2: Desempaque Derecho Nv1 reduce la proporción boca abajo del 50% al 35%")
	GameState.add_credits(BigNumber.from_parts(1.0, 9))
	GameState.perform_reincarnation()
	_assert(GameState.get_upgrade_level(GameCatalog.UpgradeId.AUTO_CURSOR) == 1 and GameState.get_upgrade_level(GameCatalog.UpgradeId.SORTING_PLATE) == 1, "Fase 2: Séquito Inicial y Bandejas Retenidas se aplican inmediatamente tras el Potlatch")
	_assert(agent_mgr.cursors.size() == 1 and board.plates.size() == 1, "Fase 2: La escena 3D genera el cursor gratuito de Séquito Inicial y la Bandeja Retenida")

	# 4. Mesas de Salón de la comunidad (mesas de madera tamaño completo con 4 patas, cuadros distintos y Cr/s pasivos)
	GameState.add_credits(BigNumber.from_parts(1.0, 16))
	for _vt_i in range(15):
		GameState.buy_upgrade(GameCatalog.UpgradeId.HALL_TABLE)
	_assert(GameState.get_upgrade_level(GameCatalog.UpgradeId.HALL_TABLE) == 15 and hall_mgr.hall_tables.size() == 8, "Rediseño: Comprar 15 Mesas de Salón limita las mesas 3D visibles a 8")
	var hall_furniture_ok: bool = true
	var hall_distinct_ok: bool = true
	for ht in hall_mgr.hall_tables:
		if ht.furniture == null or ht.furniture.legs.size() != 4:
			hall_furniture_ok = false
		if not GameState.current_painting_id.is_empty() and ht.assigned_painting_id == GameState.current_painting_id:
			hall_distinct_ok = false
	_assert(hall_furniture_ok, "Rediseño: Cada Mesa de Salón es mobiliario de madera completo con 4 patas")
	_assert(hall_distinct_ok, "Rediseño: Las Mesas de Salón muestran cuadros distintos al de la Mesa #1")

	for _ds_i in range(14):
		GameState.buy_upgrade(GameCatalog.UpgradeId.GRAND_CHAPTERS)
	for _vc_i in range(6):
		GameState.buy_upgrade(GameCatalog.UpgradeId.GUILD_PATRONAGE)
	var v_tables_bn: BigNumber = GameState.get_virtual_hall_table_count()
	var hall_cps: BigNumber = GameState.get_hall_credits_per_sec()
	_assert(v_tables_bn.exponent >= 7 and hall_cps.exponent >= 9, "Rediseño: Grandes Capítulos + Mecenazgo del Gremio escalan los ingresos pasivos del Salón correctamente (%s Cr/s)" % hall_cps.format(1))

	var cr_before_hall: BigNumber = GameState.credits.duplicate_bn()
	for ch in hud._popup_layer.get_children():
		ch.free()
	hall_mgr._process(0.6)
	_assert(GameState.credits.compare(cr_before_hall) > 0 and hud._popup_layer.get_child_count() == 0, "Rediseño: Las Mesas de Salón generan Créditos/s pasivos sin spam de popups")

	# 5. Universo 1e20 lanza el cuadro COMPLETO sin recortes en 10x10 (100 piezas)
	var last_tier_idx: int = GameCatalog.TIERS.size() - 1
	GameState.unlocked_tier_max = last_tier_idx
	GameState.current_tier_index = last_tier_idx
	main_inst._build_board_for_current_tier(board.current_image)
	_assert(board.pieces.size() == 100 and board.cols == 10 and board.rows == 10, "Rediseño: Universo 1e20 se juega en 10x10 completo sin recorte de lienzo")
	_assert(board.puzzle_box._count_label.text.contains("1.00e20"), "Rediseño: PuzzleBox 3D muestra la gran escala real (1.00e20 PCS)")


func _test_save_manager_roundtrip() -> void:
	var test_path: String = "user://test_puzzletron_save.json"
	SaveManager.delete_save(test_path)

	GameState.reset_state()
	GameState.add_credits(BigNumber.from_parts(4.25, 14))
	GameState.upgrade_levels[GameCatalog.UpgradeId.AUTO_CURSOR] = 7
	GameState.upgrade_levels[GameCatalog.UpgradeId.HALL_TABLE] = 9
	GameState.upgrade_levels[GameCatalog.UpgradeId.GRAND_CHAPTERS] = 5
	GameState.completed_research[GameCatalog.ResearchId.BORDER_INTUITION] = true
	GameState.completed_research[GameCatalog.ResearchId.TABLE_EXT_1] = true
	GameState.has_conquered_1000 = true
	GameState.reincarnation_count = 2
	GameState.epiphany = 33
	GameState.prestige_skills[GameCatalog.SkillId.GALLERY_MASTERY] = 3
	GameState.solved_paintings["mona_test"] = {"solve_count": 4, "best_pieces": 1000, "masterpiece_seals": 2}
	GameState.selected_vows[GameCatalog.VowId.BLIND_CANVAS] = true
	GameState.owned_table_themes[GameCatalog.ThemeId.ROYAL_AMETHYST] = true
	GameState.active_table_theme = GameCatalog.ThemeId.ROYAL_AMETHYST
	GameState.owned_helper_palettes[GameCatalog.PaletteId.ASTRAL_CYAN] = true
	GameState.active_helper_palette = GameCatalog.PaletteId.ASTRAL_CYAN

	GameState.tutorial_completed = true
	GameState.play_mode = GameState.PlayMode.FULL_IDLE
	GameState.current_painting_id = "mona_test"
	GameState.total_pieces_connected = 250
	GameState.unlocked_achievements[GameCatalog.AchievementId.FIRST_CLICK] = true
	GameState.unlocked_achievements[GameCatalog.AchievementId.PIECES_100] = true
	var serialized_v3: Dictionary = SaveManager.serialize_state()
	_assert(int(serialized_v3.get("version", 0)) == 3 and int(serialized_v3.get("last_saved_unix", 0)) > 0, "Save v3: serialize_state() escribe version=3 y last_saved_unix válido")
	_assert(SaveManager.save_game(test_path), "Fase 2: SaveManager escribe el guardado JSON correctamente")
	GameState.reset_state()
	_assert(GameState.credits.is_zero() and GameState.reincarnation_count == 0 and not GameState.tutorial_completed, "Fase 2: Reset limpia el estado antes de verificar la carga")
	_assert(SaveManager.load_game(test_path), "Fase 2: SaveManager carga el guardado JSON correctamente")

	_assert(GameState.credits.exponent == 14 and absf(GameState.credits.mantissa - 4.25) < 0.01, "Fase 2: Guardar/Cargar preserva Créditos BigNumber (4.25e14)")
	_assert(GameState.get_upgrade_level(GameCatalog.UpgradeId.AUTO_CURSOR) == 7 and GameState.get_upgrade_level(GameCatalog.UpgradeId.HALL_TABLE) == 9 and GameState.get_upgrade_level(GameCatalog.UpgradeId.GRAND_CHAPTERS) == 5, "Fase 2: Guardar/Cargar preserva niveles de Tienda y Mesas de Salón")
	_assert(GameState.has_research(GameCatalog.ResearchId.BORDER_INTUITION) and GameState.has_research(GameCatalog.ResearchId.TABLE_EXT_1), "Fase 2: Guardar/Cargar preserva Investigaciones completadas")
	_assert(GameState.reincarnation_count == 2 and GameState.epiphany == 33 and GameState.get_skill_level(GameCatalog.SkillId.GALLERY_MASTERY) == 3, "Fase 2: Guardar/Cargar preserva Potlatch, Epifanía y Habilidades de Prestigio")
	_assert(GameState.is_painting_solved("mona_test") and GameState.get_painting_seals("mona_test") == 2 and GameState.is_vow_selected(GameCatalog.VowId.BLIND_CANVAS) and GameState.active_table_theme == GameCatalog.ThemeId.ROYAL_AMETHYST and GameState.active_helper_palette == GameCatalog.PaletteId.ASTRAL_CYAN, "Fase 2: Guardar/Cargar preserva Galería, Sellos de Obra Maestra, Votos y Cosméticos")
	_assert(GameState.tutorial_completed, "UX: Guardar/Cargar preserva el estado tutorial_completed")
	_assert(GameState.play_mode == GameState.PlayMode.FULL_IDLE, "Fase 3D: Guardar/Cargar preserva el modo de juego (Manual / Hybrid / Full Idle)")
	_assert(GameState.current_painting_id == "mona_test" and GameState.total_pieces_connected == 250 and GameState.is_achievement_unlocked(GameCatalog.AchievementId.PIECES_100), "Fase 3: Guardar/Cargar preserva el cuadro actual, piezas conectadas y logros desbloqueados")

	SaveManager.delete_save(test_path)


func _test_tutorial_and_trackpad_ux() -> void:
	GameState.reset_state()
	var main_scene: PackedScene = load("res://scenes/main.tscn")
	var main_inst: Node = main_scene.instantiate()
	add_child(main_inst)
	await get_tree().process_frame
	await get_tree().process_frame

	var board: PuzzleBoard = main_inst.get_node("PuzzleBoard")
	var hud: HUD = main_inst.get_node("CanvasLayer/HUD")
	var tut: TutorialOverlay = hud.tutorial_overlay

	_assert(tut != null and tut.is_card_visible() and tut.current_step == TutorialOverlay.Step.DRAG_PIECE, "UX: El tutorial arranca visible en el Paso 1 (arrastrar pieza) en una partida nueva")
	_assert(tut._card.size.y < 240.0, "UX: La tarjeta del tutorial mantiene altura compacta sin estirarse verticalmente")

	# 1. Presionar R mientras se apunta/arrastra una pieza la rota 45° horario
	var p: PuzzlePiece = board.pieces[0]
	p.flip_instant_face_up()
	p.cluster.place_singleton_at(p, Vector3(14.0, 0.035, 9.0), 0.0)
	board._hovered_piece = p
	var key_r := InputEventKey.new()
	key_r.keycode = KEY_R
	key_r.pressed = true
	board._handle_key_input(key_r)
	_assert(absf(wrapf(p.cluster.target_rotation_rad - PuzzleBoard.ROTATE_STEP_RAD, -PI, PI)) < 0.001, "UX: Presionar la tecla R rota la pieza 45° horario")

	# 2. Soltar una pieza rotada sobre la base de la caja conserva su rotación (sin resetear a 0°)
	p.cluster.place_singleton_at(p, board.puzzle_box_bottom.position, PI * 0.5)
	board._begin_drag_cluster(p, Vector2(100.0, 100.0))
	board._piece_drag_moved = true
	p.cluster.place_singleton_at(p, board.puzzle_box_bottom.position, PI * 0.5)
	board._end_drag_cluster()
	_assert(p.current_plate == board.puzzle_box_bottom and absf(wrapf(p.cluster.rotation_rad - PI * 0.5, -PI, PI)) < 0.001, "UX: Soltar una pieza rotada en la base de la caja conserva su rotación")

	# 3. Progresión completa del tutorial paso a paso (incluyendo 0/3 -> 3/3 flips reales) hasta desbloquear la tienda
	board.player_dragged_piece.emit()
	_assert(tut.current_step == TutorialOverlay.Step.ROTATE_PIECE, "UX: Arrastrar una pieza avanza el tutorial al Paso 2 (rotar)")
	board.player_rotated_piece.emit()
	_assert(tut.current_step == TutorialOverlay.Step.FLIP_PIECE and tut._progress_lbl.visible and tut._progress_lbl.text == "0/3 pieces flipped", "UX: Rotar una pieza avanza al Paso 3 mostrando '0/3 pieces flipped'")
	var flipped_ok: bool = board.pieces[1].toggle_flip()
	_assert(flipped_ok, "UX: toggle_flip() devuelve true al iniciar la animación de volteo")
	board.player_flipped_piece.emit()
	board.player_flipped_piece.emit()
	_assert(tut.current_step == TutorialOverlay.Step.FLIP_PIECE and tut._progress_lbl.text == "2/3 pieces flipped", "UX: Voltear 2 piezas actualiza el progreso a '2/3 pieces flipped'")
	board.player_flipped_piece.emit()
	_assert(tut.current_step == TutorialOverlay.Step.BOX_AND_TRAY, "UX: Voltear 3 piezas avanza el tutorial al Paso 4 (caja y bandeja)")
	board.player_dropped_piece_in_plate.emit()
	_assert(tut.current_step == TutorialOverlay.Step.WAITING_FOR_SHOP and not tut.is_card_visible(), "UX: Tras el Paso 4 el tutorial espera en silencio a desbloquear la tienda")
	GameState.add_credits(BigNumber.from_float(15.0))
	_assert(tut.current_step == TutorialOverlay.Step.AUTOMATION_OPEN and tut.is_card_visible(), "UX: Al desbloquear la tienda aparece el mensaje de automatización")
	tut._on_next_pressed()
	_assert(tut.current_step == TutorialOverlay.Step.WAITING_FOR_HELPER and not tut.is_card_visible(), "UX: Tras 'Got it' el tutorial espera en silencio a que se contrate el primer asistente")
	GameState.buy_upgrade(GameCatalog.UpgradeId.AUTO_CURSOR)
	_assert(tut.current_step == TutorialOverlay.Step.PLAY_MODES and tut.is_card_visible(), "UX: Contratar el primer asistente muestra la tarjeta de Play Modes (Manual / Hybrid / Full Idle)")
	GameState.set_play_mode(GameState.PlayMode.MANUAL)
	_assert(tut._play_mode_tried and tut._progress_lbl.text.contains("Mode switched"), "UX: Cambiar de modo durante el tutorial confirma visualmente la acción")
	GameState.set_play_mode(GameState.PlayMode.HYBRID)
	tut._on_next_pressed()
	_assert(GameState.tutorial_completed and not tut.is_card_visible(), "UX: Cerrar el paso de Play Modes marca tutorial_completed y oculta el overlay")

	# 4. Blink solo se activa por velocidad (CURSOR_AGILITY >= 6), NO por comprar 10+ ayudantes
	GameState.upgrade_levels[GameCatalog.UpgradeId.CURSOR_AGILITY] = 0
	GameState.upgrade_levels[GameCatalog.UpgradeId.AUTO_CURSOR] = 15
	_assert(not GameState.is_teleport_mode_active(), "Regresión Blink: Comprar 15 Mano Fantasma sin velocidad no activa Blink")
	GameState.upgrade_levels[GameCatalog.UpgradeId.CURSOR_AGILITY] = 6
	_assert(GameState.is_teleport_mode_active(), "Regresión Blink: Subir velocidad (Muñeca Firme Nv. 6) activa Blink correctamente")

	# 5. En modo Blink, PieceFlipper excluye piezas ya volteándose para que 12 flippers no se traben en la misma pieza
	var agent_mgr: AgentManager = main_inst.get_node("AgentManager")
	GameState.upgrade_levels[GameCatalog.UpgradeId.PIECE_FLIPPER] = 6
	agent_mgr.sync_agents()
	var fd_pieces: Array[PuzzlePiece] = []
	for pc in board.pieces:
		if pc.is_face_down:
			fd_pieces.append(pc)
	var before_flipping: int = 0
	for fl in agent_mgr.flippers:
		fl._timer = 0.0
		fl._process(0.05)
	for pc in fd_pieces:
		if pc.is_flipping() or not pc.is_face_down:
			before_flipping += 1
	_assert(before_flipping >= mini(6, fd_pieces.size()), "Regresión Blink: Múltiples PieceFlippers en modo Blink se reparten en piezas boca abajo distintas (iniciadas=%d)" % before_flipping)

	# 6. Botón 'ENTER THE PUZZLEVERSE! ->' es clickeable al vencer 1000 piezas y abre la pestaña Ascend
	var shop: ShopSidebar = main_inst.get_node("CanvasLayer/ShopSidebar")
	GameState.unlocked_tier_max = 5
	GameState.has_conquered_1000 = true
	GameState.add_credits(BigNumber.from_parts(1.0, 6))
	shop.refresh_all()
	_assert(not shop._tier_buy_btn.disabled and shop._tier_buy_btn.text.contains("PUZZLEVERSE"), "UX: El botón 'ENTER THE PUZZLEVERSE!' queda habilitado al vencer 1,000 piezas")
	shop._on_buy_tier_pressed()
	_assert(shop._active_tab == "skills", "UX: Hacer clic en 'ENTER THE PUZZLEVERSE!' abre directamente la pestaña Ascend")

	# 7. Fase 3: Compra en bloque (10x / Max), asistentes sin límite con tope visual 3D, mejoras instantáneas y logros + buff pasivo
	GameState.reset_state()
	GameState.add_credits(BigNumber.from_parts(1.0, 12))
	var bought_10: int = GameState.buy_upgrade_bulk(GameCatalog.UpgradeId.AUTO_CURSOR, 10)
	_assert(bought_10 == 10 and GameState.get_upgrade_level(GameCatalog.UpgradeId.AUTO_CURSOR) == 10, "Fase 3: buy_upgrade_bulk(10) compra 10 Mano Fantasma en un clic")
	var bought_more: int = GameState.buy_upgrade_bulk(GameCatalog.UpgradeId.AUTO_CURSOR, 25)
	_assert(bought_more == 25 and not GameState.is_upgrade_maxed(GameCatalog.UpgradeId.AUTO_CURSOR), "Fase 3: Mano Fantasma no tiene límite artificial de nivel (owned=35)")
	agent_mgr.sync_agents()
	_assert(agent_mgr.cursors.size() == AgentManager.MAX_VISIBLE_CURSORS, "Fase 3: AgentManager limita las manos 3D físicas a 24 para cuidar el FPS")
	_assert(GameState.start_research(GameCatalog.ResearchId.BORDER_INTUITION) and GameState.has_research(GameCatalog.ResearchId.BORDER_INTUITION), "Fase 3: Las mejoras de hitos se desbloquean al instante sin barra de espera")
	_assert(GameState.is_achievement_unlocked(GameCatalog.AchievementId.FIRST_HELPER) and GameState.is_achievement_unlocked(GameCatalog.AchievementId.HANDS_10) and GameState.is_achievement_unlocked(GameCatalog.AchievementId.FIRST_UPGRADE), "Fase 3: Los logros se desbloquean automáticamente al cumplir hitos")
	_assert(GameState.get_achievement_credit_multiplier() > 1.0 and GameState.get_achievement_speed_multiplier() > 1.0, "Fase 3: Los logros desbloqueados otorgan buff pasivo global de Créditos y velocidad")
	_assert(hud._ach_toast_box.get_child_count() > 0, "Fase 3: Desbloquear logros muestra tarjetas de notificación no bloqueantes en el HUD")
	var all_icons_ok: bool = UiTheme.get_texture("panel_wood_frame.png") != null
	var trophy_tex: Texture2D = UiTheme.get_texture("icon_trophy.png")
	for uid in GameCatalog.UPGRADE_ORDER:
		var utex: Texture2D = UiTheme.get_upgrade_icon(uid)
		if utex == null or utex == trophy_tex:
			all_icons_ok = false
			break
	_assert(all_icons_ok, "Fase 3B: UiTheme carga las texturas 9-slice y los 10 íconos 64x64 propios de cada mejora en assets/ui/")
	_assert(absf(GameState.get_hand_milestone_multiplier() - 2.0) < 0.001, "Fase 3B (P6): Alcanzar 25+ Mano Fantasma otorga el multiplicador de hito 2x")
	_assert(hud._ticker_lbl != null and not hud._ticker_lbl.text.is_empty(), "Fase 3B (P4): El HUD muestra la franja de frases ambientales (flavor ticker)")
	for ci in range(10):
		GameState.solved_paintings["col_test_%d" % ci] = {"solve_count": 1, "best_pieces": 50, "masterpiece_seals": 0}
	_assert(absf(GameState.get_gallery_collection_bonus_multiplier() - 1.15) < 0.001, "Fase 3B (P7): Completar 10 pinturas activa el bono de colección +15% en Galería")
	# Verificar ritual Hold-to-Ascend de 1s + flash de portal + rumble de cámara
	GameState.has_conquered_1000 = true
	GameState.reincarnation_count = 0
	shop._select_tab("skills")
	shop._on_ascend_button_down()
	shop._process(1.05)
	_assert(GameState.reincarnation_count == 1 and hud._portal_flash.visible, "Fase 3B (P5): Mantener 1s 'Hold to Ascend' ejecuta el Ascenso y dispara el destello de portal")

	# 8. Fase 3C: Nombres cortos de tiers, manos 3D + Ascended Blink y niebla progresiva Void -> Warp + modo Cozy
	_assert(GameCatalog.TIERS.size() == 14 and GameCatalog.TIERS[0]["name"] == "Mini 50" and GameCatalog.TIERS[GameCatalog.TIERS.size() - 1]["name"] == "Universo 1e20", "Fase 3C: Los nombres de tiers usan la convención corta de retail (Mini 50 -> Universo 1e20, 14 tiers)")
	var fog: VoidFog = main_inst.get_node("VoidFog") as VoidFog
	_assert(fog != null and fog.visible and absf(fog.get_warp_stage() - 0.25) < 0.001, "Fase 3C (P9): Tras 1 Ascenso la niebla del vacío aparece en fase Bruma (0.25)")
	GameState.reincarnation_count = 6
	fog.refresh_fog_state()
	_assert(absf(fog.get_warp_stage() - 1.0) < 0.001, "Fase 3C (P9): Con 6+ Ascensos la niebla evoluciona a fase Warp (1.0)")
	GameState.set_cozy_fog_enabled(true)
	_assert(absf(float(fog._mat.get_shader_parameter("speed_scale")) - 0.25) < 0.001, "Fase 3C (P9): El modo Cozy reduce velocidad y opacidad de la niebla")
	GameState.upgrade_levels[GameCatalog.UpgradeId.AUTO_CURSOR] = 1
	GameState.upgrade_levels[GameCatalog.UpgradeId.CURSOR_AGILITY] = 6
	agent_mgr.sync_agents()
	var c0: AutoCursor = agent_mgr.cursors[0]
	c0._process(0.05)
	_assert(c0._is_ascended_visual and c0._ascended_aura.visible, "Fase 3C (P8): En modo Blink las manos 3D ascienden con aura psíquica")

	# 9. Fase 3D: Auto por defecto, Modo Hybrid (pieza dorada, 4-6 secciones, Frenzy Dorado, aviso YOUR TURN y selector de 3 modos)
	GameState.reset_state()
	_assert(GameState.play_mode == GameState.PlayMode.FULL_IDLE, "Fase 3D: El modo por defecto al iniciar es Auto (FULL_IDLE)")
	GameState.active_tier_index = 0
	board.start_new_puzzle(board.current_image, 10, 5)
	var ks_pieces: Array[PuzzlePiece] = []
	for qp in board.pieces:
		if qp.is_keystone:
			ks_pieces.append(qp)
	_assert(ks_pieces.size() == 1 and ks_pieces[0].golden_glow < 0.01, "Fase 3D: En modo Auto no brilla ninguna pieza dorada hasta activar Hybrid")
	GameState.set_play_mode(GameState.PlayMode.HYBRID)
	_assert(ks_pieces[0].golden_glow > 0.5, "Fase 3D: Al pasar a modo Hybrid la pieza final se enciende en oro brillante")
	hud.show_human_turn_banner("YOUR TURN — Place the glowing gold piece!")
	_assert(hud._turn_banner.visible, "Fase 3D: El aviso dorado YOUR TURN se muestra cuando Hybrid espera al jugador")
	var ks_p: PuzzlePiece = ks_pieces[0]
	var ks_nb: PuzzlePiece = board.get_neighbors(ks_p)[0]
	ks_nb.flip_instant_face_up()
	var bot_match_hybrid: Dictionary = board.find_frontier_match_for_cluster(ks_nb.cluster)
	var bot_touched_ks: bool = (not bot_match_hybrid.is_empty() and bot_match_hybrid["piece"] == ks_p)
	_assert(not bot_touched_ks, "Fase 3D: En modo Hybrid los bots nunca tocan la pieza final dorada")
	var cr_before_ks: BigNumber = GameState.credits.duplicate_bn()
	board.merge_clusters(ks_nb.cluster, ks_p.cluster, ks_p.position, true)
	_assert(not ks_p.is_keystone and GameState.is_frenzy_active() and hud._frenzy_lbl.visible, "Fase 3D: Encastrar la pieza dorada manualmente activa Golden Frenzy (20s) y muestra la insignia en el HUD")
	_assert(GameState.credits.sub(cr_before_ks).gte(GameState.get_piece_credit_value()), "Fase 3D: Encastrar la pieza dorada otorga un bono instantáneo grande (10x base)")

	# Macro-Bags 2x2 en XL-Grip 300 y 3x2 en Club 750
	GameState.active_tier_index = 2
	board.start_new_puzzle(board.current_image, 20, 15)
	_assert(board.is_macro_bag_mode() and board._bag_target_counts.size() == 4, "Fase 3D: XL-Grip 300 divide el tablero en 4 secciones (2x2)")
	var seam_a: PuzzlePiece = board.get_piece_at(9, 0)
	var seam_b: PuzzlePiece = board.get_piece_at(10, 0)
	seam_a.flip_instant_face_up()
	seam_b.flip_instant_face_up()
	_assert(seam_a.bag_id != seam_b.bag_id, "Fase 3D: Piezas vecinas en el límite de cuadrante pertenecen a distintos bag_id")
	var seam_match_hybrid: Dictionary = board.find_frontier_match_for_cluster(seam_a.cluster)
	var crossed_seam: bool = (not seam_match_hybrid.is_empty() and seam_match_hybrid["piece"].bag_id != seam_a.bag_id)
	_assert(not crossed_seam, "Fase 3D: En modo Hybrid los bots respetan las costuras entre secciones")
	GameState.set_play_mode(GameState.PlayMode.FULL_IDLE)
	_assert(not GameState.is_hybrid_human_gate_active() and not GameState.automation_paused and not hud._turn_banner.visible, "Fase 3D: El modo Auto desactiva el bloqueo humano y oculta el aviso YOUR TURN")
	GameState.set_play_mode(GameState.PlayMode.MANUAL)
	_assert(GameState.automation_paused, "Fase 3D: El modo Manual pausa toda la automatización")
	GameState.set_play_mode(GameState.PlayMode.FULL_IDLE)

	main_inst.queue_free()
	await get_tree().process_frame


func _test_infinite_gallery_and_remote_manifest() -> void:
	GameState.reset_state()
	var lib := PaintingLibrary.new()
	add_child(lib)
	var local_count: int = lib.get_local_catalog_count()
	var remote_count: int = lib.get_remote_catalog_count()
	_assert(local_count == 153 and remote_count >= 150, "Infinite Gallery: Catálogo carga 153 obras locales y >= 150 remotas (actual: %d local + %d remotas)" % [local_count, remote_count])

	var local_ids: Array[String] = []
	var remote_valid: bool = (remote_count > 0)
	var metadata_clean: bool = true
	for entry in lib.get_catalog_entries():
		var pid: String = str(entry.get("id", "")).strip_edges()
		for mkey in ["title", "artist", "date", "credit"]:
			var mval: String = str(entry.get(mkey, ""))
			if mval.to_lower().contains("qs:") or mval.contains("Unknown authorUnknown author") or mval.contains("Unknown sourceUnknown source"):
				metadata_clean = false
				break
		if bool(entry.get("is_remote", false)):
			var lic: String = str(entry.get("license", "")).strip_edges()
			var artist: String = str(entry.get("artist", "")).strip_edges()
			var title: String = str(entry.get("title", "")).strip_edges()
			var source: String = str(entry.get("source", "")).strip_edges()
			var commons_url: String = str(entry.get("commons_url", "")).strip_edges()
			var image_url: String = str(entry.get("image_url", "")).strip_edges()
			if (
				not lib._is_strict_public_domain(lic)
				or artist.is_empty()
				or title.is_empty()
				or source.is_empty()
				or commons_url.is_empty()
				or not image_url.begins_with("https://upload.wikimedia.org/")
			):
				remote_valid = false
				break
		else:
			local_ids.append(pid)

	_assert(remote_valid, "Manifiesto Remoto: Las %d entradas cumplen licencia estricta PD/CC0, metadatos completos y URL https://upload.wikimedia.org/" % remote_count)
	_assert(
		metadata_clean
		and PaintingLibrary.clean_wikimedia_metadata("between 1400 and 1433date QS:P,+1450-00-00T00:00:00Z/7") == "between 1400 and 1433"
		and PaintingLibrary.clean_wikimedia_metadata("Unknown authorUnknown author") == "Unknown author"
		and PaintingLibrary.clean_wikimedia_metadata("Portrait title QS:P1476,en:\"Portrait\"") == "Portrait",
		"Wikimedia Metadata: Sin fugas QuickStatements (QS:) ni duplicados {{Unknown}} en todo el catálogo"
	)

	# Bug 152/153: marcar 152 de 153 obras locales como resueltas debe elegir de inmediato la 1 restante
	for i in range(local_ids.size() - 1):
		GameState.solved_paintings[local_ids[i]] = {"solve_count": 1, "best_pieces": 50, "masterpiece_seals": 0}
	lib._recent_ids.clear()
	var remaining_id: String = local_ids[local_ids.size() - 1]
	var picked: Dictionary = lib.get_next_painting()
	_assert(str(picked.get("id", "")) == remaining_id and not bool(picked.get("is_remote", false)), "Unsolved-First (152/153): get_next_painting() elige inmediatamente el único cuadro local sin resolver")

	lib.free()
	GameState.reset_state()


func _test_economy_2_0() -> void:
	GameState.reset_state()
	_assert(GameCatalog.TIERS.size() == 14 and GameCatalog.TIERS[0]["name"] == "Mini 50" and GameCatalog.TIERS[13]["name"] == "Universo 1e20", "Economy 2.0: Curva maratón de 14 tiers (Mini 50 -> Universo 1e20)")

	GameState.reincarnation_count = 1
	_assert(GameState.get_next_ascension_credit_threshold().exponent == 9, "Economy 2.0: El 2° Ascenso exige 1e9 créditos acumulados")
	GameState.reincarnation_count = 2
	_assert(GameState.get_next_ascension_credit_threshold().exponent == 11, "Economy 2.0: El 3° Ascenso exige 1e11 créditos acumulados")
	GameState.reset_state()

	# Nuevas mejoras: APP_BENCH, CURATOR_LOUPE, NIGHT_SHIFT
	_assert(not GameState.is_upgrade_visible(GameCatalog.UpgradeId.NIGHT_SHIFT), "Economy 2.0: Turno Nocturno (NIGHT_SHIFT) permanece oculto antes del primer Ascenso")
	GameState.add_credits(BigNumber.from_float(5000.0))
	_assert(GameState.buy_upgrade(GameCatalog.UpgradeId.APP_BENCH) and GameState.get_bench_credits_per_sec().to_float() > 0.0, "Economy 2.0: Mesa de Aprendiz (APP_BENCH) se puede comprar y genera Cr/s pasivos > 0")
	var cr_before_bench: BigNumber = GameState.credits.duplicate_bn()
	GameState._process(1.1)
	_assert(GameState.credits.compare(cr_before_bench) > 0, "Economy 2.0: Mesa de Aprendiz (APP_BENCH) acredita ingresos pasivos en _process()")

	GameState.add_credits(BigNumber.from_float(100000.0))
	var comp_before_loupe: BigNumber = GameState.get_completion_bonus()
	_assert(GameState.buy_upgrade(GameCatalog.UpgradeId.CURATOR_LOUPE) and GameState.get_completion_bonus().compare(comp_before_loupe) > 0, "Economy 2.0: Lupa de Curador (CURATOR_LOUPE) aumenta el bono de completar cuadros")

	# Nuevas investigaciones: FRENZY_MASTERY, GALLERY_CURATION, CHRONO_ARCHIVE, HYPER_SYNERGY
	GameState.add_credits(BigNumber.from_parts(1.0, 14))
	_assert(absf(GameState.get_frenzy_duration_sec() - 20.0) < 0.01, "Economy 2.0: Duración base del Frenesí Dorado es 20s")
	_assert(GameState.start_research(GameCatalog.ResearchId.FRENZY_MASTERY) and absf(GameState.get_frenzy_duration_sec() - 30.0) < 0.01, "Economy 2.0: Ritmo Dorado (FRENZY_MASTERY) extiende Frenesí Dorado a 30s")
	GameState.trigger_golden_frenzy()
	_assert(absf(GameState.frenzy_remaining - 30.0) < 0.01, "Economy 2.0: trigger_golden_frenzy() aplica los 30s tras investigar FRENZY_MASTERY")
	GameState.frenzy_remaining = 0.0

	for gi in range(10):
		GameState.solved_paintings["eco2_gal_%d" % gi] = {"solve_count": 1, "best_pieces": 50, "masterpiece_seals": 0}
	var gal_mult_before: float = GameState.get_gallery_credit_multiplier()
	_assert(GameState.start_research(GameCatalog.ResearchId.GALLERY_CURATION) and GameState.get_gallery_credit_multiplier() > gal_mult_before, "Economy 2.0: Curaduría Fina (GALLERY_CURATION) incrementa el multiplicador de Galería")

	var max_off_base: int = GameState.get_max_offline_seconds()
	_assert(max_off_base == 8 * 3600 and GameState.start_research(GameCatalog.ResearchId.CHRONO_ARCHIVE) and GameState.get_max_offline_seconds() == 12 * 3600, "Economy 2.0: Archivo Nocturno (CHRONO_ARCHIVE) amplía el tope offline de 8h a 12h")

	GameState.reincarnation_count = 1
	_assert(GameState.is_upgrade_visible(GameCatalog.UpgradeId.NIGHT_SHIFT) and GameState.buy_upgrade(GameCatalog.UpgradeId.NIGHT_SHIFT), "Economy 2.0: Turno Nocturno (NIGHT_SHIFT) se desbloquea tras Ascender y se puede comprar")
	_assert(absf(GameState.get_offline_efficiency() - 0.33) < 0.001, "Economy 2.0: Turno Nocturno Nv. 1 sube la eficiencia offline de 25% a 33%")

	GameState.buy_upgrade(GameCatalog.UpgradeId.HALL_TABLE)
	GameState.start_research(GameCatalog.ResearchId.BORDER_INTUITION)
	GameState.start_research(GameCatalog.ResearchId.COLOR_CLUSTERING)
	GameState.start_research(GameCatalog.ResearchId.SHAPE_SILHOUETTES)
	GameState.start_research(GameCatalog.ResearchId.MULTI_LINK_SYNERGY)
	var piece_val_before_hyper: BigNumber = GameState.get_piece_credit_value()
	_assert(GameState.start_research(GameCatalog.ResearchId.HYPER_SYNERGY) and GameState.get_piece_credit_value().compare(piece_val_before_hyper) > 0, "Economy 2.0: Sinergia Cósmica (HYPER_SYNERGY) potencia el valor de pieza según Mesas del Salón")

	# Nuevas habilidades de prestigio: OFFLINE_VAULT y ASCENDED_MOMENTUM
	GameState.epiphany = 50
	_assert(GameState.buy_skill(GameCatalog.SkillId.OFFLINE_VAULT) and GameState.get_max_offline_seconds() == 16 * 3600 and absf(GameState.get_offline_efficiency() - 0.38) < 0.001, "Economy 2.0: Bóveda del Sueño (OFFLINE_VAULT) suma +4h de tope y +5% de eficiencia offline")
	var spd_before_mom: float = GameState.get_agent_speed_multiplier()
	GameState.active_tier_index = 0
	var cr_t0_before_mom: BigNumber = GameState.get_piece_credit_value()
	GameState.active_tier_index = 4
	var cr_t4_before_mom: BigNumber = GameState.get_piece_credit_value()
	_assert(GameState.buy_skill(GameCatalog.SkillId.ASCENDED_MOMENTUM) and absf(GameState.get_agent_speed_multiplier() / spd_before_mom - 1.20) < 0.001, "Economy 2.0: Impulso de Ascenso (ASCENDED_MOMENTUM) suma +20% de velocidad a los asistentes")
	GameState.active_tier_index = 0
	var cr_t0_after_mom: BigNumber = GameState.get_piece_credit_value()
	GameState.active_tier_index = 4
	var cr_t4_after_mom: BigNumber = GameState.get_piece_credit_value()
	_assert(cr_t0_after_mom.compare(cr_t0_before_mom) > 0 and cr_t4_after_mom.compare(cr_t4_before_mom) == 0, "Economy 2.0: ASCENDED_MOMENTUM duplica créditos en Mini 50 -> Finde 500 y no en Club 750")

	# Tope suave en Agilidad de Cursor por encima de Nv. 15 (+5% lineal en lugar de +14%)
	GameState.reset_state()
	GameState.upgrade_levels[GameCatalog.UpgradeId.CURSOR_AGILITY] = 15
	var spd_lv15: float = GameState.get_agent_speed_multiplier()
	GameState.upgrade_levels[GameCatalog.UpgradeId.CURSOR_AGILITY] = 16
	var spd_lv16: float = GameState.get_agent_speed_multiplier()
	_assert(absf(spd_lv16 / spd_lv15 - 1.05) < 0.001, "Economy 2.0: Muñeca Firme aplica escalado suave (+5% por nivel) desde Nv. 15")
	GameState.reset_state()


func _test_offline_progress_unit() -> void:
	GameState.reset_state()
	GameState.add_credits(BigNumber.from_float(5000.0))
	GameState.buy_upgrade(GameCatalog.UpgradeId.APP_BENCH)
	var passive_cps: float = GameState.get_total_passive_credits_per_sec().to_float()
	_assert(absf(passive_cps - 18.0) < 0.01, "Progreso Offline: Ingreso pasivo base con APP_BENCH Nv. 1 es 18.0 Cr/s")

	var res_30: Dictionary = GameState.calculate_offline_earnings(30)
	_assert(res_30["credits"].is_zero(), "Progreso Offline: Menos de 60 segundos (30s) otorga 0 Cr")

	var res_1h: Dictionary = GameState.calculate_offline_earnings(3600)
	var expected_1h: float = floor(passive_cps * 3600.0 * 0.25)
	_assert(res_1h["capped_sec"] == 3600 and absf(res_1h["credits"].to_float() - expected_1h) < 1.0, "Progreso Offline: 3600s calcula los créditos exactos al 25%% (%d Cr)" % int(expected_1h))

	var res_cap_base: Dictionary = GameState.calculate_offline_earnings(999999)
	_assert(res_cap_base["capped_sec"] == 8 * 3600, "Progreso Offline: 999999s se limita al tope base de 8h (28800s)")

	GameState.epiphany = 20
	GameState.buy_skill(GameCatalog.SkillId.OFFLINE_VAULT)
	GameState.add_credits(BigNumber.from_float(30000000.0))
	GameState.start_research(GameCatalog.ResearchId.CHRONO_ARCHIVE)
	var res_cap_expanded: Dictionary = GameState.calculate_offline_earnings(999999)
	_assert(GameState.get_max_offline_seconds() == 16 * 3600 and res_cap_expanded["capped_sec"] == 16 * 3600, "Progreso Offline: OFFLINE_VAULT + CHRONO_ARCHIVE amplían el límite a 16h (57600s)")
	GameState.reset_state()


func _test_offline_progress_and_save_v3(_main_inst: Node, hud: HUD) -> void:
	var test_offline_path: String = "user://test_offline_v3_save.json"
	var test_v2_path: String = "user://test_legacy_v2_save.json"
	SaveManager.delete_save(test_offline_path)
	SaveManager.delete_save(test_v2_path)

	# 1. Flujo completo de Progreso Offline al cargar Save v3 con +3600s
	GameState.reset_state()
	GameState.add_credits(BigNumber.from_float(5000.0))
	GameState.buy_upgrade(GameCatalog.UpgradeId.APP_BENCH)
	var save_dict: Dictionary = SaveManager.serialize_state()
	var saved_unix: int = int(save_dict.get("last_saved_unix", 0))
	var f_off := FileAccess.open(test_offline_path, FileAccess.WRITE)
	f_off.store_string(JSON.stringify(save_dict, "\t"))
	f_off.close()

	var offline_state := {"emitted": false, "earned_pos": false}
	var on_offline := func(summary: Dictionary) -> void:
		offline_state["emitted"] = true
		var bn: BigNumber = summary.get("credits", BigNumber.zero())
		offline_state["earned_pos"] = not bn.is_zero()
	SaveManager.offline_progress_awarded.connect(on_offline)

	GameState.reset_state()
	var loaded_v3: bool = SaveManager.load_game(test_offline_path, saved_unix + 3600)
	SaveManager.offline_progress_awarded.disconnect(on_offline)
	_assert(loaded_v3 and bool(offline_state["emitted"]) and bool(offline_state["earned_pos"]), "Progreso Offline: SaveManager.load_game(+3600s) emite offline_progress_awarded con créditos > 0")
	_assert(hud.is_offline_modal_visible() and GameState.is_achievement_unlocked(GameCatalog.AchievementId.OFFLINE_RETURN), "Progreso Offline: Abre el modal de bienvenida offline y desbloquea OFFLINE_RETURN")
	if hud._offline_modal != null:
		hud._offline_modal.visible = false

	# 1b. Clock-skew (now < saved_unix) y last_saved_unix <= 0 no otorgan progreso offline
	var skew_state := {"emitted": false}
	var on_skew := func(_s: Dictionary) -> void:
		skew_state["emitted"] = true
	SaveManager.offline_progress_awarded.connect(on_skew)
	GameState.reset_state()
	var loaded_skew: bool = SaveManager.load_game(test_offline_path, saved_unix - 500)
	var cr_after_skew: BigNumber = GameState.credits.duplicate_bn()
	SaveManager.offline_progress_awarded.disconnect(on_skew)
	_assert(loaded_skew and not bool(skew_state["emitted"]) and cr_after_skew.compare(BigNumber.from_float(3500.0)) == 0, "Progreso Offline: Clock-skew negativo (now < last_saved_unix) no acredita progreso offline")
	SaveManager.delete_save(test_offline_path)

	# 1c. JSON corrupto o con tipos nulos/inválidos no crashea SaveManager.load_game()
	var test_corrupt_path: String = "user://test_corrupt_save.json"
	var f_bad := FileAccess.open(test_corrupt_path, FileAccess.WRITE)
	f_bad.store_string("{not valid json")
	f_bad.close()
	_assert(not SaveManager.load_game(test_corrupt_path), "Save Seguridad: JSON sintácticamente corrupto devuelve false sin crashear")
	var f_nulls := FileAccess.open(test_corrupt_path, FileAccess.WRITE)
	f_nulls.store_string(JSON.stringify({"version": 3, "last_saved_unix": null, "credits_m": null, "credits_e": "bad", "puzzles_solved": -5, "upgrade_levels": {"auto_cursor": null}}))
	f_nulls.close()
	_assert(SaveManager.load_game(test_corrupt_path) and GameState.credits.is_zero() and GameState.puzzles_solved == 0, "Save Seguridad: Campos null/inválidos en Save v3 se sanean sin errores ni valores negativos")
	SaveManager.delete_save(test_corrupt_path)

	# 2. Reset limpio de guardado legado v2 -> v3
	var f_v2 := FileAccess.open(test_v2_path, FileAccess.WRITE)
	f_v2.store_string(JSON.stringify({"version": 2, "credits_m": 5.0, "credits_e": 6}))
	f_v2.close()

	var reset_state_flag := {"emitted": false}
	var on_legacy_reset := func() -> void:
		reset_state_flag["emitted"] = true
	SaveManager.legacy_save_reset_occurred.connect(on_legacy_reset)

	GameState.add_credits(BigNumber.from_float(1234.0))
	var loaded_v2: bool = SaveManager.load_game(test_v2_path)
	SaveManager.legacy_save_reset_occurred.disconnect(on_legacy_reset)
	_assert(not loaded_v2 and bool(reset_state_flag["emitted"]) and GameState.credits.is_zero(), "Save v3 Reset Legado: Cargar save v2 reinicia GameState y emite legacy_save_reset_occurred")
	_assert(hud.is_reset_modal_visible(), "Save v3 Reset Legado: Muestra el modal informativo de Economy 2.0 en el HUD")
	if hud._reset_modal != null:
		hud._reset_modal.visible = false
	SaveManager.delete_save(test_v2_path)


func _test_esc_menu_and_credits_modal(hud: HUD) -> void:
	GameState.active_puzzle_vows.clear()
	hud.close_esc_menu()
	hud.close_credits_modal()
	hud.hide_reference_overlay()

	hud.open_esc_menu()
	_assert(hud.is_menu_modal_visible(), "Menú Esc: hud.open_esc_menu() abre el menú principal")
	hud.open_credits_modal()
	_assert(hud.is_credits_modal_visible(), "Créditos: hud.open_credits_modal() abre el modal de créditos y fuentes de arte")
	hud.show_reference_overlay()
	_assert(hud.is_reference_overlay_visible(), "Prioridad ESC: El visor de referencia está visible encima de Créditos y Menú Esc")

	var send_esc := func() -> void:
		var ev := InputEventKey.new()
		ev.keycode = KEY_ESCAPE
		ev.pressed = true
		ev.echo = false
		hud._unhandled_input(ev)

	send_esc.call()
	_assert(not hud.is_reference_overlay_visible() and hud.is_credits_modal_visible() and hud.is_menu_modal_visible(), "Prioridad ESC (1/4): ESC cierra primero el visor de referencia")
	send_esc.call()
	_assert(not hud.is_credits_modal_visible() and hud.is_menu_modal_visible(), "Prioridad ESC (2/4): El siguiente ESC cierra el modal de Créditos")
	send_esc.call()
	_assert(not hud.is_menu_modal_visible(), "Prioridad ESC (3/4): El siguiente ESC cierra el Menú Esc")
	send_esc.call()
	_assert(hud.is_menu_modal_visible(), "Prioridad ESC (4/4): ESC sin modales abiertos vuelve a abrir el Menú Esc limpiamente")
	hud.close_esc_menu()
