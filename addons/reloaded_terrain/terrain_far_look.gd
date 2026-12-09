@tool
extends Resource
class_name TerrainFarLook

## How one texture of the terrain looks from afar (TerrainFarLooks, the world assets' far looks): its
## ground drawn past far_start as far_texture (terrain3d_far.gdshader), and a forest's roof past its
## trees (a world's far canopy, baked with its far terrain). They were the biomes' layers' far ground
## and far canopy (gnd-biomes) - the look of the terrain, not of the plants growing (2026-12-09).

## The terrain's texture (Terrain3D's texture id) it is the look of
@export var texture_id: int = 0
## Past far_start [m from the camera] the texture turns into far_texture - itself without one -
## toned by far_tint, completely at far_end; far_end 0: no far look
@export var far_texture: Texture2D
@export var far_tint: Color = Color.WHITE
@export_range(0.0, 5000.0, 1.0, "or_greater") var far_start: float = 0.0
@export_range(0.0, 5000.0, 1.0, "or_greater") var far_end: float = 0.0
## A forest's roof past its trees, at the height of the trees growing on the texture: canopy_texture
## on a tile canopy_tile wide (the world assets' canopy generator); none without canopy
@export var canopy: bool = false
@export var canopy_texture: Texture2D
## The side of canopy_texture's tile [m] - gnd-biomes' far_canopy_tile default
@export_range(10.0, 1024.0, 1.0, "or_greater") var canopy_tile: float = 128.0
