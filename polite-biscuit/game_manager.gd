extends Node3D

@export var _selection_range:float = 1.0
@export var _target_mesh_instance:MeshInstance3D
@export var _camera:Camera3D

var original_mesh: ArrayMesh
var selected_triangles: Array[int] = []

# Called when the node enters the scene tree for the first time.
func _ready():
	if not _camera:
		_camera = get_viewport().get_camera_3d()
		
		if _target_mesh_instance and _target_mesh_instance.mesh:
			original_mesh = _target_mesh_instance.mesh.duplicate()

func _input(event):
	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_LEFT:
			select_triangles_under_cursor()
		elif event.button_index == MOUSE_BUTTON_RIGHT:
			split_selected_triangles()

func select_triangles_under_cursor():
	if not _target_mesh_instance or not _camera:
		return
		
	var mouse_pos = get_viewport().get_mouse_position()
	var space_state = get_world_3d().direct_space_state
	
	var from = _camera.project_ray_origin(mouse_pos)
	var to = _camera.project_ray_normal(mouse_pos) * 1000.0
	
	var query = PhysicsRayQueryParameters3D.create(from,to)
	var result = space_state.intersect_ray(query)
	#result.collider == _target_mesh_instance
	if result:
		var hit_point = result.position
		print("HM!")
		find_triangles_in_range(hit_point)
		
func find_triangles_in_range(hit_point:Vector3):
	if not _target_mesh_instance.mesh is ArrayMesh:
		print("Mesh must be ArrayMesh for triangle manipulation")
		return
		
	var mesh = _target_mesh_instance.mesh as ArrayMesh
	var vertices = mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX] as PackedVector3Array
	var indices = mesh.surface_get_arrays(0)[Mesh.ARRAY_INDEX] as PackedInt32Array
	
	selected_triangles.clear()
	
	var local_hit_point = _target_mesh_instance.global_transform.inverse() * hit_point
	
	for i in range(0,indices.size(), 3):
		var v1 = vertices[indices[i]]
		var v2 = vertices[indices[i+1]]
		var v3 = vertices[indices[i+2]]
		
		var triangle_center = (v1 + v2 + v3) / 3
		if local_hit_point.distance_to(triangle_center) <= _selection_range:
			selected_triangles.append(i/3)
			
	print("Selected", selected_triangles.size(), " triangles")

func split_selected_triangles():
	if selected_triangles.is_empty() or not _target_mesh_instance.mesh is ArrayMesh:
		print("No triangles selected or invalid mesh")
		return
		
	var original_mesh_data = _target_mesh_instance.mesh as ArrayMesh
	var surface_arrays = original_mesh_data.surface_get_arrays(0)
	
	var vertices = surface_arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array
	var normals = surface_arrays[Mesh.ARRAY_NORMAL] as PackedVector3Array
	var uvs = surface_arrays[Mesh.ARRAY_TEX_UV] as PackedVector2Array
	var indices = surface_arrays[Mesh.ARRAY_INDEX] as PackedInt32Array

	var selected_vertices = PackedVector3Array()
	var selected_normals = PackedVector3Array()
	var selected_uvs = PackedVector2Array()
	var selected_indices = PackedInt32Array()

	var remaining_vertices = PackedVector3Array()
	var remaining_normals = PackedVector3Array()
	var remaining_uvs = PackedVector2Array()
	var remaining_indices = PackedInt32Array()

	var vertex_map_selected = {}
	var vertex_map_remaining = {}
	var selected_vertex_count = 0
	var remaining_vertex_count = 0
	
	for triangle_idx in range(indices.size() / 3):
		var is_selected = triangle_idx in selected_triangles
		var base_idx = triangle_idx * 3
		
		for i in range(3):
			var vertex_idx = indices[base_idx + i]
			var vertex:Vector3 = vertices[vertex_idx]
			var normal = normals[vertex_idx] if normals.size() > vertex_idx else Vector3.UP
			var uv = uvs[vertex_idx] if uvs.size() > vertex_idx else Vector2.ZERO
			
			if is_selected:
				if not vertex_map_selected.has(vertex_idx):
					vertex_map_selected[vertex_idx] = selected_vertex_count
					selected_vertices.append(vertex)
					selected_normals.append(normal)
					selected_uvs.append(uv)
					selected_vertex_count += 1
				selected_indices.append(vertex_map_selected[vertex_idx])
			else:
				if not vertex_map_remaining.has(vertex_idx):
					vertex_map_remaining[vertex_idx] = remaining_vertex_count
					remaining_vertices.append(vertex)
					remaining_normals.append(normal)
					remaining_uvs.append(uv)
					remaining_vertex_count += 1
				remaining_indices.append(vertex_map_remaining[vertex_idx])
	if selected_vertices.size() > 0:
		create_new_mesh_object(selected_vertices, selected_normals, selected_uvs, selected_indices, "_selected")
		
	if remaining_vertices.size() > 0:
		update_original_mesh(remaining_vertices, remaining_normals, remaining_uvs, remaining_indices)
	else:
		_target_mesh_instance.visible = false
		
func create_new_mesh_object(vertices:PackedVector3Array, normals:PackedVector3Array,uvs:PackedVector2Array,indices:PackedInt32Array,suffix:String):
		var new_mesh = ArrayMesh.new()
		var arrays = []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = vertices
		arrays[Mesh.ARRAY_NORMAL] = normals
		if uvs.size() > 0:
			arrays[Mesh.ARRAY_TEX_UV] = uvs
		arrays[Mesh.ARRAY_INDEX] = indices
		
		new_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		
		var new_mesh_instance = MeshInstance3D.new()
		new_mesh_instance.mesh = new_mesh
		new_mesh_instance.name = _target_mesh_instance.name + suffix
		
		new_mesh_instance.transform = _target_mesh_instance.transform
		if _target_mesh_instance.material_override:
			new_mesh_instance.material_override = _target_mesh_instance.material_override
			
		
		get_parent().add_child(new_mesh_instance)
		
		if _target_mesh_instance.get_parent() is RigidBody3D or _target_mesh_instance.get_parent() is StaticBody3D:
			add_physics_to_mesh(new_mesh_instance)
		
		print("Created new mesh object: ", new_mesh_instance.name)
		
func update_original_mesh(vertices:PackedVector3Array, normals:PackedVector3Array, uvs:PackedVector2Array, indices:PackedInt32Array):
	var new_mesh = ArrayMesh.new()
	var arrays = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	if uvs.size() > 0:
		arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices
	
	new_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	_target_mesh_instance.mesh = new_mesh
	
	_target_mesh_instance.position.y += 0.1

func add_physics_to_mesh(mesh_instance:MeshInstance3D):
	var static_body = StaticBody3D.new()
	var collision_shape = CollisionShape3D.new()
	collision_shape.shape = mesh_instance.mesh.create_convex_shape()
	
	static_body.add_child(collision_shape)
	mesh_instance.add_child(static_body)

func _draw_debug_info():
	if selected_triangles.size() > 0:
		print("Currently selected triangles: ", selected_triangles.size())
	
func reset_mesh():
	if original_mesh and _target_mesh_instance:
		_target_mesh_instance.mesh = original_mesh.duplicate()
		selected_triangles.clear()
		print("Mesh reset to original state")

func _process(delta):
	pass
