# raylib_ruby.rb — MRI/CRuby FFI layer using raylib-bindings gem
# Provides PascalCase API matching Spinel's raylib_adapter.o
# Loaded conditionally via the RUBY_ENGINE branch in raylib-spinel.rb
#
# With method_naming: :original, the gem defines PascalCase methods
# (BeginDrawing, ClearBackground, etc.) that match our adapter's signatures.
# We only add custom helpers here.

# --- Live reloading (MRI only) ---
# If the main program set $live_reload_game_lib / $live_reload_game_modules
# before requiring raylib-spinel, start a file watcher that loads changed
# game files and signals the main loop to reinitialize.
if $live_reload_game_lib
  require 'listen'
  require 'debug'

  $reload_requested = false
  $reload_mutex = Mutex.new

  listener = Listen.to($live_reload_game_lib) do |modified, added, _removed|
    (modified + added).each do |file|
      next unless $live_reload_game_modules.key?(file)

      mod_name = $live_reload_game_modules[file]
      begin
        load(file)
        $reload_mutex.synchronize do
          $reload_mod = mod_name
          $reload_requested = true
        end
        puts "[live-reload] reloaded #{mod_name} from #{File.basename(file)}"
      rescue StandardError => e
        warn "[live-reload] error reloading #{file}: #{e}"
      end
    end
  end

  listener.start
end

module Raylib
  # Require the raylib-bindings gem's raylib.rb by absolute path. A plain
  # `require "raylib"` is ambiguous: RubyGems resolves it to the gem literally
  # named "raylib" (if installed) instead of this gem, whose only entry point
  # is also lib/raylib.rb. Requiring by full path sidesteps gem-name resolution
  # so `ruby --yjit main.rb` works without bundle exec.
  raylib_bindings_root = Gem::Specification.find_by_name('raylib-bindings').full_gem_path
  require File.join(raylib_bindings_root, 'lib', 'raylib')

  shared_lib_path = raylib_bindings_root + '/lib/'

  case RUBY_PLATFORM
  when /mswin|msys|mingw|cygwin/
    Raylib.load_lib(shared_lib_path + 'libraylib.dll',
                    raygui_libpath: shared_lib_path + 'raygui.dll',
                    physac_libpath: shared_lib_path + 'physac.dll',
                    method_naming: :original)
  when /darwin/
    arch = RUBY_PLATFORM.split('-')[0]
    Raylib.load_lib(shared_lib_path + "libraylib.#{arch}.dylib",
                    raygui_libpath: shared_lib_path + "raygui.#{arch}.dylib",
                    physac_libpath: shared_lib_path + "physac.#{arch}.dylib",
                    method_naming: :original)
  when /linux/
    arch = RUBY_PLATFORM.split('-')[0]
    Raylib.load_lib(shared_lib_path + "libraylib.#{arch}.so",
                    raygui_libpath: shared_lib_path + "raygui.#{arch}.so",
                    physac_libpath: shared_lib_path + "physac.#{arch}.so",
                    method_naming: :original)
  else
    raise "Unknown OS: #{RUBY_PLATFORM}"
  end

  # ---- load guard ----
  # load_lib warns (it does not raise) when the native library cannot be
  # opened. Without this guard the first symptom of a missing libOpenGL /
  # X11 runtime is the NameError at the UpdateCamera alias far below, which
  # names neither the library nor the reason.
  unless Raylib.respond_to?(:InitWindow)
    raise "raylib-spinel: raylib-bindings' libraylib did not attach (its " \
          "load_lib printed the reason just above — typically a missing " \
          "libOpenGL.so.0 / X11 runtime for the gem's prebuilt binary)"
  end

  # ---- DrawTextInt (custom — adapter has rl_DrawTextInt, gem doesn't) ----
  def self.DrawTextInt(prefix, value, x, y, size, color)
    DrawText("#{prefix}#{value}", x, y, size, color)
  end

  # ---- SaveRenderTextureImage ----
  # AOT twin in raylib_ffi.rb. Saves a render texture's canvas (y-flipped back
  # to top-down) to path. Lives here so the gem-only image.pointer call is
  # never compiled by Spinel.
  def self.SaveRenderTextureImage(target, path)
    image = LoadImageFromTexture(target.texture)
    ImageFlipVertical(image.pointer)
    ExportImage(image, path)
    UnloadImage(image)
  end

  # ---- raygui helpers as module functions ----
  # The gem's value-returning helpers (RGuiCheckBox, RGuiSlider, RGuiListView,
  # ... in raygui_helper.rb) are module *instance* methods, available to code
  # that does `include Raylib`. Scenes call them as Raylib.RGuiX like every
  # other binding, so mirror the whole instance surface onto the module.
  # Methods defined directly on the singleton (the snake_case aliases, the
  # Vector2/Color factories, ...) take precedence over the included ones.
  singleton_class.include(Raylib)

  # ---- FilePathList#path (mirror of the Spinel-side helper) ----
  # The gem's FilePathList stores a char** in `paths`; expose the same
  # per-entry reader the Spinel adapter provides, so directory scenes can
  # write files.path(i) on both engines.
  class FilePathList
    def path(index)
      return '' if index < 0 || index >= count

      ptr = paths.get_pointer(index * FFI.type_size(:pointer))
      return '' if ptr.null?

      ptr.read_string
    end
  end

  class ModelAnimations
    def cleanup
      Raylib.UnloadModelAnimations(@anim_ptrs, @anims.length)
    end
  end

  # ---- UpdateCamera ----
  # The gem binds raylib's UpdateCamera(Camera*, int) and expects a raw
  # pointer; Spinel passes the native Camera object straight to the same
  # shim. Accept the Camera object (an FFI::Struct / Camera3D) here and hand
  # FFI its pointer so game code is identical on both backends.
  class << self
    alias __binding_UpdateCamera UpdateCamera
    def UpdateCamera(camera, mode)
      __binding_UpdateCamera(camera.pointer, mode)
    end
  end

  # ---- Vector3 helper (mirror of the Color.new override above) ----
  # Under Spinel, Vector3.new(x,y,z) lowers to the native rl_Vector3_new.
  # Under MRI, Vector3 is an FFI::Struct whose positional-arg new is treated
  # as a layout array, so accept the 3-float x/y/z form to match Spinel.
  class Vector3
    class << self
      def new(*args)
        if args.length == 3
          allocate.tap { |v| v.set(*args) }
        else
          super
        end
      end
    end
  end

  # ---- Color helper ----
  # Under Spinel, Color.new(r,g,b,a) lowers to the native rl_Color_new. Under
  # MRI, Raylib::Color is an FFI::Struct whose default .new treats positional
  # args as a layout array, so accept the 4-int RGBA form to match Spinel.
  class Color
    class << self
      def new(*args)
        if args.length == 4
          allocate.tap { |c| c.set(*args) }
        else
          super
        end
      end

      # Color factories — same logic as the Spinel side in raylib_ffi.rb.
      def from_u8(r = 0, g = 0, b = 0, a = 255)
        Color.new(r, g, b, a)
      end

      def from_u32(rgba = 255)
        Color.new(
          (rgba >> 24) & 0xFF,
          (rgba >> 16) & 0xFF,
          (rgba >> 8) & 0xFF,
          rgba & 0xFF
        )
      end
    end
  end

  # ---- PI ----
  # raylib-bindings defines no PI; Spinel's raylib_ffi.rb does. Mirror it so
  # game code can use Raylib::PI on both backends.
  PI = 3.141592653589793

  # ---- Positional factories (Vector2/Vector4/Matrix) ----
  # Twins of the Spinel-side helpers in raylib_ffi.rb. The gem's native ctors
  # are no-arg out-params too; .new(x, y) would treat the args as an FFI
  # layout description, so construction goes through these factories on both
  # backends (Spinel inlines Klass.new for native structs and cannot honor a
  # .new override).
  def self.Vector2(x, y)
    Vector2.allocate.tap { |v| v.set(x, y) }
  end

  def self.Vector4(x, y, z, w)
    Vector4.allocate.tap { |v| v.set(x, y, z, w) }
  end

  def self.Matrix(values)
    Matrix.allocate.tap do |m|
      m.m0 = values[0]
      m.m4 = values[1]
      m.m8 = values[2]
      m.m12 = values[3]
      m.m1 = values[4]
      m.m5 = values[5]
      m.m9 = values[6]
      m.m13 = values[7]
      m.m2 = values[8]
      m.m6 = values[9]
      m.m10 = values[10]
      m.m14 = values[11]
      m.m3 = values[12]
      m.m7 = values[13]
      m.m11 = values[14]
      m.m15 = values[15]
    end
  end

  # ---- LoadFontAtlas (custom — the Spinel adapter builds the font in C) ----
  # LoadFontData + GenImageFontAtlas + texture, mirroring rl_LoadFontAtlas_ptr
  # (used by the SDF text scene for custom glyph ranges / packing).
  def self.LoadFontAtlas(path, font_size, load_glyph_count, atlas_glyph_count,
                         padding, pack_method, font_type)
    size_buf = FFI::MemoryPointer.new(:int, 1)
    data = LoadFileData(path, size_buf)
    loaded_buf = FFI::MemoryPointer.new(:int, 1)
    glyphs = LoadFontData(data, size_buf.read_int32, font_size, nil,
                          load_glyph_count, font_type, loaded_buf)
    recs_buf = FFI::MemoryPointer.new(:pointer, 1)
    atlas = GenImageFontAtlas(glyphs, recs_buf, atlas_glyph_count, font_size,
                              padding, pack_method)
    font = Font.new
    font[:baseSize] = font_size
    font[:glyphCount] = atlas_glyph_count
    font[:glyphPadding] = padding
    font[:texture] = LoadTextureFromImage(atlas)
    font[:recs] = recs_buf.get_pointer(0)
    font[:glyphs] = glyphs
    UnloadImage(atlas)
    UnloadFileData(data)
    font
  end

  # ---- camera component helpers (mirror of the Spinel-side wrappers) ----
  # Scenes read camera.position.x etc. through these because Spinel's
  # polymorphic field dispatch cannot resolve Camera#position once physac's
  # PhysicsBodyData#position is in the translation unit (the require "raylib"
  # entry loads it).
  # ---- font glyph metrics (mirror of the Spinel-side wrappers) ----
  # ---- gamepad name (mirror of the Spinel :str wrapper) ----
  # The gem binds GetGamepadName as :pointer; scenes want the device name.
  def self.GamepadName(gamepad)
    ptr = GetGamepadName(gamepad)
    ptr.nil? ? '' : ptr.read_string
  end

  def self.MultMatrixf(matrix)
    rlMultMatrixf(matrix)
  end

  def self.RenderTextureTexture(target)
    target.texture
  end

  def self.BoundingBoxMin(box) = box.min
  def self.BoundingBoxMax(box) = box.max

  def self.FilePathListPath(list, index)
    list.path(index)
  end

  def self.TransformTranslation(xform) = xform.t

  def self.FontTexture(font)
    font.texture
  end

  def self.FontGlyphAdvanceX(font, index)
    GlyphInfo.new(font.glyphs + index * GlyphInfo.size).advanceX
  end

  def self.FontGlyphRecWidth(font, index)
    Rectangle.new(font.recs + index * Rectangle.size).width
  end

  def self.CameraPositionX(camera) = camera.position.x
  def self.CameraPositionY(camera) = camera.position.y
  def self.CameraPositionZ(camera) = camera.position.z
  def self.CameraTargetX(camera) = camera.target.x
  def self.CameraTargetY(camera) = camera.target.y
  def self.CameraTargetZ(camera) = camera.target.z

  # ---- rlgl: the Spinel side exposes it as `Rlgl`, the gem on Raylib ----
  # Scenes write Rlgl.rlBegin(RL_TRIANGLES) etc. The alias is installed at the
  # bottom of this file (top level) so the constant resolves like on Spinel.

  # ---- physac struct helpers (mirror of the Spinel physac shims) ----
  # physac.h makes PhysicsBody opaque; the Spinel side exposes these two field
  # helpers. Mirror them over the gem's PhysicsBodyData layout.
  def self.PhysicsBodySetEnabled(body, enabled)
    PhysicsBodyData.new(body)[:enabled] = enabled ? true : false
  end

  def self.PhysicsBodyGetPosY(body)
    PhysicsBodyData.new(body)[:position].y
  end

  # ---- File text pointer helpers (mirror of the Spinel adapter) ----
  # LoadFileText hands back a heap buffer owned by raylib; reading it into a
  # Ruby String and freeing must go through the same pointer, so the *Ptr pair
  # (and PtrToString) is the portable spelling.
  def self.LoadFileTextPtr(file_name)
    LoadFileText(file_name)
  end

  def self.PtrToString(ptr)
    ptr.read_string
  end

  def self.UnloadFileTextPtr(ptr)
    UnloadFileText(ptr)
  end

  # ---- DrawTexturePacked (custom — the Spinel adapter unpacks the tint) ----
  # Draw a sprite with a packed 0xRRGGBBAA tint. Tints are per-bunny random, so
  # the Color is reused and its channels rewritten instead of being allocated
  # (or memoised) per sprite.
  DRAW_TEXTURE_COLOR = Color.new(0, 0, 0, 255)

  def self.DrawTexturePacked(texture, x, y, rgba)
    c = DRAW_TEXTURE_COLOR
    c.r = (rgba >> 24) & 0xFF
    c.g = (rgba >> 16) & 0xFF
    c.b = (rgba >> 8) & 0xFF
    c.a = rgba & 0xFF
    DrawTexture(texture, x, y, c)
  end

  # ---- DrawPixelsPacked (custom — the Spinel adapter batches the pool) ----
  # Draw `count` 1x1 pixels from parallel pools: x/y floats and packed
  # 0xRRGGBBAA colours. The AOT twin emits the whole pool in one immediate-mode
  # rlBegin/rlEnd; here each pixel is a normal DrawPixel and the (tiny) palette
  # is memoised so no Color is allocated in the loop.
  DRAW_PIXEL_COLORS = {}

  def self.DrawPixelsPacked(xs, ys, colors, count)
    i = 0
    while i < count
      rgba = colors[i]
      c = DRAW_PIXEL_COLORS[rgba]
      if c.nil?
        c = Color.new((rgba >> 24) & 0xFF, (rgba >> 16) & 0xFF,
                      (rgba >> 8) & 0xFF, rgba & 0xFF)
        DRAW_PIXEL_COLORS[rgba] = c
      end
      DrawPixel(xs[i].to_i, ys[i].to_i, c)
      i += 1
    end
  end

  # ---- Model mesh/skeleton helpers (mirror of the Spinel ModelRef) ----
  # The gem's helper surface has material/material_count/bone_count; scenes
  # also index meshes. Its bone_count/bone_info/bind_pose_transform still read
  # the raylib 5 field layout (Model[:boneCount]), but this gem's own Model
  # struct keeps the skeleton under Model[:skeleton] -- so those three are
  # overridden here with the layout the gem actually binds.
  class Model
    # The Spinel views answer #pointer with themselves (a :ptr slot hands C
    # their struct address; see raylib_handles.rb). Mirror that: a scene that
    # keeps `native = model.pointer` and then reads fields off the native
    # surface would otherwise get FFI's raw MemoryPointer here, which has no
    # field accessors. Passing the struct where a pointer is wanted still works
    # (FFI converts it), so the change is compatible.
    def pointer = self

    def mesh(index = 0)
      Mesh.new(self[:meshes] + index * FFI::NativeType::POINTER.size)
    end

    def mesh_count
      self[:meshCount]
    end

    def bone_count
      self[:skeleton][:boneCount]
    end

    # The Spinel Model view keeps a synthetic boneCount (the adapter reads it
    # out of the embedded skeleton), because raylib moved the field there in
    # 5.0 while scenes/gem code still spell it on the model. Mirror it, field
    # index included (:boneCount is not a layout member here).
    def boneCount = self[:skeleton][:boneCount]

    def boneCount=(v)
      self[:skeleton][:boneCount] = v
    end

    def [](key)
      key == :boneCount ? boneCount : super
    end

    def []=(key, value)
      key == :boneCount ? self.boneCount = value : super
    end

    def bone_info(index)
      BoneInfo.new(self[:skeleton][:bones] + index * BoneInfo.size)
    end

    def bind_pose_transform(index)
      Transform.new(self[:skeleton][:bindPose] + index * Transform.size)
    end
  end

  # gem helper name the Spinel ModelSkeleton view also answers
  class ModelSkeleton
    def bone_count = boneCount
  end

  # ---- INLINE struct-array writers (mirror of the Spinel boxed-pointer writers) ----
  # The gem's FFI structs cannot assign an INLINE array member at all: its
  # generated writers (`def projection=(v) self[:projection] = v end`) end in
  # FFI::StructLayout::Array#put, which raises
  #   NotImplementedError: cannot set array field
  # (measured on raylib-bindings 0.8.4). The Spinel adapter implements the same
  # writers as a memcpy from the boxed pointer (rl_VrStereoConfig_set_projection
  # & co in raylib_adapter.c), so a scene that installs a block of matrices,
  # floats or ints keeps one spelling on both engines. Mirror that here: copy
  # byte_size bytes from the source pointer into the field's inline storage.
  # Element-index writes (`device.lensDistortionValues[0] = 0.22`) need none of
  # this -- they work through the gem's InlineArray already (core_vr_simulator).
  module InlineArrayWriter
    private

    # `source` is whatever a pointer-typed value arrives as: the gem's
    # MemAlloc returns FFI::Pointer, an FFI::MemoryPointer is one too, and a
    # bare address (Integer) is accepted like the adapter's rl_p_unbox does.
    # The gem's own InlineArray (the field read back) answers to_ptr, which is
    # what `field = field` hands over.
    def write_inline_array(field, source, byte_size)
      src = case source
            when FFI::Pointer then source
            when Integer then FFI::Pointer.new(source)
            else source.to_ptr
            end
      (pointer + self.class.offset_of(field)).put_bytes(0, src.read_bytes(byte_size))
    end

    # The adapter's char-array writers are snprintf(field, sizeof field, "%s"):
    # copy at most byte_size-1 bytes and NUL-terminate.
    def write_inline_string(field, value, byte_size)
      raw = value.to_s.b
      raw = raw.byteslice(0, byte_size - 1) if raw.bytesize >= byte_size
      padded = raw + ("\0" * (byte_size - raw.bytesize))
      (pointer + self.class.offset_of(field)).put_bytes(0, padded)
    end
  end

  class VrStereoConfig
    include InlineArrayWriter

    def projection=(v) write_inline_array(:projection, v, Matrix.size * 2) end

    def viewOffset=(v) write_inline_array(:viewOffset, v, Matrix.size * 2) end

    def leftLensCenter=(v) write_inline_array(:leftLensCenter, v, 2 * FFI.type_size(:float)) end

    def rightLensCenter=(v) write_inline_array(:rightLensCenter, v, 2 * FFI.type_size(:float)) end

    def leftScreenCenter=(v) write_inline_array(:leftScreenCenter, v, 2 * FFI.type_size(:float)) end

    def rightScreenCenter=(v)
      write_inline_array(:rightScreenCenter, v, 2 * FFI.type_size(:float))
    end

    def scale=(v) write_inline_array(:scale, v, 2 * FFI.type_size(:float)) end

    def scaleIn=(v) write_inline_array(:scaleIn, v, 2 * FFI.type_size(:float)) end
  end

  class VrDeviceInfo
    include InlineArrayWriter

    def lensDistortionValues=(v)
      write_inline_array(:lensDistortionValues, v, 4 * FFI.type_size(:float))
    end

    def chromaAbCorrection=(v)
      write_inline_array(:chromaAbCorrection, v, 4 * FFI.type_size(:float))
    end
  end

  class AutomationEvent
    include InlineArrayWriter

    def params=(v) write_inline_array(:params, v, 4 * FFI.type_size(:int)) end
  end

  class Material
    include InlineArrayWriter

    def params=(v) write_inline_array(:params, v, 4 * FFI.type_size(:float)) end
  end

  class MaterialMap
    # Spinel's MaterialMap.new(address, owner) wraps raylib memory
    # (native_new [:any, :any] -> rl_MaterialMap_view_any). FFI's Struct#new
    # only takes an FFI::Pointer -- an Integer is read as an anonymous layout
    # spec, which is the "unable to resolve type ''" TypeError -- and the owner
    # is a Spinel lifetime hint with no FFI equivalent (the view points into
    # the Material's own map array, which the caller keeps alive). Accept both
    # shapes, so `MaterialMap.new(map_ptr.address, material)` is portable.
    class << self
      alias __binding_new new

      def new(*args)
        return __binding_new(*args) unless args.length == 2

        address = args[0]
        __binding_new(address.is_a?(FFI::Pointer) ? address : FFI::Pointer.new(address))
      end
    end
  end

  class BoneInfo
    include InlineArrayWriter

    def name=(v) write_inline_string(:name, v, 32) end
  end

  class ModelAnimation
    include InlineArrayWriter

    def name=(v) write_inline_string(:name, v, 32) end
  end

  # ---- Rectangle factory (mirror of the Spinel-side helper) ----
  # raylib_ffi.rb defines Raylib::Rectangle(x, y, w, h) next to the Vector2/4
  # factories; scenes write Raylib::Rectangle(...) in places, so provide the
  # same call shape here (the gem's own factory is Rectangle.create).
  def self.Rectangle(x, y, width, height)
    Rectangle.create(x, y, width, height)
  end

  # ---- shader uniform writers (twins of the Spinel rl_SetShaderValue* shims) ----
  # AOT declares these over raylib_adapter.c with plain float arguments
  # (raylib_ffi.rb); the gem only binds SetShaderValue(shader, loc, void*, type),
  # so pack the values into one scratch buffer and hand FFI the pointer. Scene
  # code sees the same 4/5/6/7-argument shapes on both engines.
  SHADER_VALUE_BUF = FFI::MemoryPointer.new(:float, 4)

  def self.rl_SetShaderValueFloat(shader, loc, value, type)
    SHADER_VALUE_BUF.put_float32(0, value.to_f)
    SetShaderValue(shader, loc, SHADER_VALUE_BUF, type)
  end

  def self.rl_SetShaderValueVec2(shader, loc, x, y, type)
    SHADER_VALUE_BUF.put_float32(0, x.to_f)
    SHADER_VALUE_BUF.put_float32(4, y.to_f)
    SetShaderValue(shader, loc, SHADER_VALUE_BUF, type)
  end

  def self.rl_SetShaderValueVec3(shader, loc, x, y, z, type)
    SHADER_VALUE_BUF.put_float32(0, x.to_f)
    SHADER_VALUE_BUF.put_float32(4, y.to_f)
    SHADER_VALUE_BUF.put_float32(8, z.to_f)
    SetShaderValue(shader, loc, SHADER_VALUE_BUF, type)
  end

  def self.rl_SetShaderValueVec4(shader, loc, x, y, z, w, type)
    SHADER_VALUE_BUF.put_float32(0, x.to_f)
    SHADER_VALUE_BUF.put_float32(4, y.to_f)
    SHADER_VALUE_BUF.put_float32(8, z.to_f)
    SHADER_VALUE_BUF.put_float32(12, w.to_f)
    SetShaderValue(shader, loc, SHADER_VALUE_BUF, type)
  end

  # ---- snake_case aliases (MRI gem :snake_case naming) ----
  # The *_ffi.rb files carry static alias blocks for Spinel; derive the same
  # names at runtime here so gem-style snake_case code runs identically under
  # CRuby. Conversion mirrors raylib_main.rb's entries loop.
  class << self
    Raylib.singleton_methods.each do |m|
      s = m.to_s.gsub(/([A-Z]+)([A-Z0-9][a-z])/, '\1_\2')
           .gsub(/([a-z\d])([A-Z0-9])/, '\1_\2')
           .downcase
      s = s.gsub('vector_3', 'vector3_') if s.include?('vector_3')
      s = s.gsub('vector_2', 'vector2_') if s.include?('vector_2')
      s = s.chop if s.end_with?('_')
      next if s == m.to_s || Raylib.respond_to?(s)

      alias_method s, m
      # The gem's snake mode attaches names as module *and* instance methods
      # (attach_function + module_function); mirror that so `include Raylib` +
      # bare snake calls work like on the Spinel side.
      Raylib.send(:define_method, s) { |*args| Raylib.send(m, *args) }
    end
  end
end

# rlgl compat: the Spinel build exposes the immediate-mode API (and its RL_*
# constants) as a top-level `Rlgl` module; the gem binds the same functions on
# Raylib. Alias the constant so scene code keeps one spelling.
Object.const_set(:Rlgl, Raylib) unless Object.const_defined?(:Rlgl)
