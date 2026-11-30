# physac_ffi.rb — physac bindings for Spinel AOT.
#
# physac is compiled into lib/physac_adapter.o + lib/physac_impl.o and linked
# into the physics scene. PhysicsBody is an opaque pointer; body creation takes
# raw floats (Vector2 by value). Loaded by `require "raylib-spinel/physac"`.
# Under CRuby the raylib-bindings gem already binds physac.

module Raylib
  ffi_lib "raylib"
  # No flags of our own: this TU includes no raylib-family header, and the
  # carried C gets its include paths from [native] pkg_config in spin.toml.
  # The (empty) line stays because the generators anchor their splice on a
  # `ffi_cflags "..."` line being present (tools/generate_physac.py).
  ffi_cflags ""

# ====== generated: complete physac API surface ======
  ffi_func :InitPhysics, [], :void
  ffi_func :UpdatePhysics, [], :void
  ffi_func :ResetPhysics, [], :void
  ffi_func :ClosePhysics, [], :void
  ffi_func :SetPhysicsTimeStep, [:double], :void
  ffi_func :SetPhysicsGravity, [:float, :float], :void
  ffi_func :rl_PhysicsShatter, [:ptr, :ptr, :float], :void
  ffi_func :rl_SetPhysicsBodyRotation, [:ptr, :float], :void
  ffi_func :GetPhysicsBodiesCount, [], :int
  ffi_func :GetPhysicsShapeType, [:int], :int
  ffi_func :GetPhysicsShapeVerticesCount, [:int], :int

  ffi_func :rl_InitPhysics, [], :ptr
  ffi_func :rl_UpdatePhysics1, [], :void
  ffi_func :rl_ResetPhysics, [], :void
  ffi_func :rl_ClosePhysics, [], :void
  ffi_func :rl_SetPhysicsGravity, %i[float float], :void
  ffi_func :rl_SetPhysicsTimeStep, [:double], :void
  ffi_func :rl_CreatePhysicsBodyCircle, %i[float float float float], :ptr
  ffi_func :rl_CreatePhysicsBodyRectangle, %i[float float float float float], :ptr
  ffi_func :rl_CreatePhysicsBodyPolygon, %i[float float float int float], :ptr
  ffi_func :rl_DestroyPhysicsBody, [:ptr], :void
  ffi_func :rl_PhysicsAddForce, %i[ptr float float], :void
  ffi_func :rl_PhysicsAddTorque, %i[ptr float], :void
  ffi_func :rl_GetPhysicsBody, [:int], :ptr
  ffi_func :rl_GetPhysicsBodiesCount, [], :int
  ffi_func :rl_GetPhysicsShapeType, [:int], :int
  ffi_func :rl_GetPhysicsShapeVerticesCount, [:int], :int
  ffi_func :rl_GetPhysicsShapeVertex, %i[ptr int ptr], :void
  ffi_func :rl_PhysicsBodySetEnabled, %i[ptr int], :void
  ffi_func :rl_PhysicsBodyGetEnabled, [:ptr], :int
  ffi_func :rl_PhysicsBodyGetPosY, [:ptr], :float
  ffi_func :rl_PhysicsBodyGetPosX, [:ptr], :float
  ffi_func :rl_PhysicsBodyData_position_addr, [:ptr], :long
  ffi_func :rl_PhysicsBodyData_velocity_addr, [:ptr], :long
  ffi_func :rl_PhysicsBodyData_force_addr, [:ptr], :long
  ffi_func :rl_PhysicsBodyData_id, [:ptr], :int
  ffi_func :rl_PhysicsBodyData_enabled, [:ptr], :int
  ffi_func :rl_PhysicsBodyData_isGrounded, [:ptr], :int
  ffi_func :rl_PhysicsBodyData_orient, [:ptr], :double
  ffi_func :rl_PhysicsBodyData_mass, [:ptr], :double

  def self.InitPhysics = Raylib.rl_InitPhysics
  def self.UpdatePhysics = Raylib.rl_UpdatePhysics1
  def self.ResetPhysics = Raylib.rl_ResetPhysics
  def self.ClosePhysics = Raylib.rl_ClosePhysics
  def self.SetPhysicsGravity(x, y) = Raylib.rl_SetPhysicsGravity(x, y)
  def self.SetPhysicsTimeStep(delta) = Raylib.rl_SetPhysicsTimeStep(delta)
  def self.CreatePhysicsBodyCircle(pos, radius, density) = Raylib.rl_CreatePhysicsBodyCircle(pos.x, pos.y, radius, density)
  def self.CreatePhysicsBodyRectangle(pos, width, height, density) = Raylib.rl_CreatePhysicsBodyRectangle(pos.x, pos.y, width, height, density)
  def self.CreatePhysicsBodyPolygon(pos, radius, sides, density) = Raylib.rl_CreatePhysicsBodyPolygon(pos.x, pos.y, radius, sides, density)
  def self.PhysicsAddForce(body, force) = Raylib.rl_PhysicsAddForce(body, force.x, force.y)
  def self.PhysicsAddTorque(body, amount) = Raylib.rl_PhysicsAddTorque(body, amount)
  def self.GetPhysicsBody(index) = Raylib.rl_GetPhysicsBody(index)
  def self.GetPhysicsBodiesCount = Raylib.rl_GetPhysicsBodiesCount
  def self.GetPhysicsShapeType(index) = Raylib.rl_GetPhysicsShapeType(index)
  def self.GetPhysicsShapeVerticesCount(index) = Raylib.rl_GetPhysicsShapeVerticesCount(index)
  # gem shape: returns the vertex (a Vector2)
  def self.GetPhysicsShapeVertex(body, vertex)
    out = Vector2.new
    Raylib.rl_GetPhysicsShapeVertex(body, vertex, out)
    out
  end
  def self.PhysicsBodySetEnabled(body, enabled) = Raylib.rl_PhysicsBodySetEnabled(body, enabled)
  def self.PhysicsBodyGetEnabled(body) = Raylib.rl_PhysicsBodyGetEnabled(body)
  def self.PhysicsBodyGetPosY(body) = Raylib.rl_PhysicsBodyGetPosY(body)
  def self.PhysicsBodyGetPosX(body) = Raylib.rl_PhysicsBodyGetPosX(body)

  PHYSICS_CIRCLE = 0
  PHYSICS_POLYGON = 1

    # ====== generated: wrappers + constants ======
    def self.PhysicsShatter(body, position, force)
      Raylib.rl_PhysicsShatter(body, position, force)
    end
    def self.SetPhysicsBodyRotation(body, radians)
      Raylib.rl_SetPhysicsBodyRotation(body, radians)
    end
    PHYSAC_MAX_BODIES = 64
    PHYSAC_MAX_MANIFOLDS = 4096
    PHYSAC_MAX_VERTICES = 24
    PHYSAC_DEFAULT_CIRCLE_VERTICES = 24
    PHYSAC_COLLISION_ITERATIONS = 100
    PHYSAC_PENETRATION_ALLOWANCE = 0.05
    PHYSAC_PENETRATION_CORRECTION = 0.4
    PHYSAC_PI = 3.141592653589793

    # ====== generated: wrappers + constants ======

  # ====== generated: snake_case aliases (MRI gem naming) ======
  class << self
    alias_method :init_physics, :InitPhysics
    alias_method :update_physics, :UpdatePhysics
    alias_method :reset_physics, :ResetPhysics
    alias_method :close_physics, :ClosePhysics
    alias_method :set_physics_time_step, :SetPhysicsTimeStep
    alias_method :set_physics_gravity, :SetPhysicsGravity
    alias_method :create_physics_body_circle, :CreatePhysicsBodyCircle
    alias_method :create_physics_body_rectangle, :CreatePhysicsBodyRectangle
    alias_method :create_physics_body_polygon, :CreatePhysicsBodyPolygon
    alias_method :destroy_physics_body, :DestroyPhysicsBody
    alias_method :physics_add_force, :PhysicsAddForce
    alias_method :physics_add_torque, :PhysicsAddTorque
    alias_method :physics_shatter, :PhysicsShatter
    alias_method :set_physics_body_rotation, :SetPhysicsBodyRotation
    alias_method :get_physics_body, :GetPhysicsBody
    alias_method :get_physics_bodies_count, :GetPhysicsBodiesCount
    alias_method :get_physics_shape_type, :GetPhysicsShapeType
    alias_method :get_physics_shape_vertices_count, :GetPhysicsShapeVerticesCount
    alias_method :get_physics_shape_vertex, :GetPhysicsShapeVertex
  end
end
