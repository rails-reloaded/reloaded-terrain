@tool
extends Resource
class_name TerrainFarLooks

## The far looks of the terrain's textures (TerrainFarLook a texture), a file of the world assets
## (common_terrain/far_looks.tres): the Terrain3D's material draws them (material_apply(),
## terrain3d_far.gdshader), a world's far canopy is baked of them.

const SHADER: Shader = preload("./terrain3d_far.gdshader")
## The shader's arrays' size: Terrain3D's textures
const TEXTURES: int = 32
## The shader's far_albedo_1 .. far_albedo_4
const ALBEDO_SLOTS: int = 4
## The far textures' tile: 1 / so many metres (the shader's far_albedo_uv_scale, left at its default)
const FAR_ALBEDO_UV_SCALE: float = 0.1

@export var looks: Array[TerrainFarLook] = []


## The look of the texture `texture_id`; null when it has none
func look_of(texture_id: int) -> TerrainFarLook:
    for look: TerrainFarLook in looks:
        if look.texture_id == texture_id:
            return look
    return null


## The Terrain3D's `material` drawn with the far looks: its shader terrain3d_far.gdshader, every
## texture's entries written - a far texture in one of the shader's ALBEDO_SLOTS (one shared by the
## looks showing it), its own albedo toned when they are taken
func material_apply(material: Terrain3DMaterial) -> void:
    material.shader_override = SHADER
    material.shader_override_enabled = true
    # Terrain3DMaterial takes only the parameters it has listed from its shader (its _active_params,
    # made by _get_property_list) and drops the others without a word: listed after the shader is set
    material.get_property_list()
    var ranges: PackedVector2Array = PackedVector2Array()
    ranges.resize(TEXTURES)
    var tints: PackedVector3Array = PackedVector3Array()
    tints.resize(TEXTURES)
    var slots: PackedInt32Array = PackedInt32Array()
    slots.resize(TEXTURES)
    var albedos: Array[Texture2D] = []
    for look: TerrainFarLook in looks:
        ranges[look.texture_id] = Vector2(look.far_start, maxf(look.far_end, look.far_start + 1.0)) \
                if look.far_end > 0.0 else Vector2.ZERO
        # the shader's array takes no source_color hint
        var linear: Color = look.far_tint.srgb_to_linear()
        tints[look.texture_id] = Vector3(linear.r, linear.g, linear.b)
        if not look.far_texture:
            continue
        if not look.far_texture in albedos and albedos.size() < ALBEDO_SLOTS:
            albedos.append(look.far_texture)
        if look.far_texture in albedos:
            slots[look.texture_id] = albedos.find(look.far_texture) + 1
        else:
            push_warning("Terrain far looks: no far albedo slot left for texture %d, its own is toned" % look.texture_id)
    material.set_shader_param("far_range", ranges)
    material.set_shader_param("far_tint", tints)
    material.set_shader_param("far_albedo_slot", slots)
    for slot: int in ALBEDO_SLOTS:
        material.set_shader_param("far_albedo_%d" % (slot + 1), albedos[slot] if slot < albedos.size() else null)
