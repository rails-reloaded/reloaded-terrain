@tool
class_name WorldTerrainStreamer
extends Node

## The terrain of a world (WorldPack) around the camera: the Terrain3D region of a sector the world
## loads (ReloadedProWorld.sectors, sector_loaded) is read by the world's sector source
## (ReloadedProWorldSectorSource.sector_read_terrain()) off the main thread and put into the Terrain3D,
## the region of a sector it unloads taken out. The Terrain3D's window of regions
## (Terrain3DData.region_map_origin) follows the streaming camera (SceneryStreamingServer), so a world
## may be of any size - which the patched Terrain3D of reloaded-terrain allows
## (patches/terrain3d-region-window.patch). The Terrain3D is taken from reloaded-terrain's release
## (reloaded-terrain.zip).
## The regions are read on a thread of the streamer's own, not in a WorkerThreadPool task:
## ResourceLoader.load() in a task returned null for one region of Stary Sącz every time while
## flying over it, the same file read at once on the main thread or a thread of its own
## (2026-10-15, FINDINGS.md). A region whose file cannot be read is reported once and not read
## again while its sector stays loaded. A region comes in as it was read (not modified): what is
## changed of it afterwards is its owner's to save, when the region is about to go (region_unloading). The
## world is told which sectors the Terrain3D draws (ReloadedProWorld.far_terrain_set_covered()) - as
## a region comes in and before it goes - so its far terrain is drawn only past them.

## The region [param region] is about to be taken out of the Terrain3D, as the camera has left its
## sector - what was changed of it is saved now or lost. Not when the streaming closes (close()).
signal region_unloading(region: Terrain3DRegion)

@export var terrain: Terrain3D

var _world: ReloadedProWorld = null
## Region location -> the id of the loaded sector with terrain
var _wanted: Dictionary[Vector2i, String] = {}
## The thread reading regions; null while none is
var _reader: Thread = null
## Counts the closes: the regions read for a world closed are dropped when they land (_put_regions())
var _session: int = 0
## The regions whose file could not be read, not read again while their sectors stay loaded
var _unreadable: Dictionary[Vector2i, bool] = {}


## Streams the terrain of [param world] as [param description] (World.read_description())
## describes it, with the game's terrain atlas
func open(world: ReloadedProWorld, description: Dictionary) -> void:
    var terrain_description: Dictionary = description["terrain"]
    terrain.change_region_size(int(terrain_description["region_size"]))
    # the terrain's atlas, shared by the worlds: in a pack mounted before the world (World.mount())
    terrain.assets = load(terrain_description["assets"]) as Terrain3DAssets
    _world = world
    _world.sectors.sector_loaded.connect(_on_sector_loaded)
    _world.sectors.sector_unloaded.connect(_on_sector_unloaded)


## Stops streaming and takes the world's terrain out
func close() -> void:
    _world.sectors.sector_loaded.disconnect(_on_sector_loaded)
    _world.sectors.sector_unloaded.disconnect(_on_sector_unloaded)
    _wanted.clear()
    _unreadable.clear()
    if _reader:
        _reader.wait_to_finish()
        _reader = null
    _session += 1
    # a copy: the data's own list shrinks with every region taken out
    for location: Vector2i in terrain.data.get_region_locations().duplicate():
        _world.far_terrain_set_covered(_cell_of(location), false)
        terrain.data.unload_region(location, false)
    terrain.data.update_maps()
    _world = null


## How many regions are wanted - the loaded sectors' with terrain
func get_wanted_count() -> int:
    return _wanted.size()


## Whether regions are being read
func is_reading() -> bool:
    return _reader != null


func _on_sector_loaded(id: String) -> void:
    if not _world.sector_source.sector_has_terrain(id):
        return
    _wanted[_region_location(id)] = id
    stream()


func _on_sector_unloaded(id: String) -> void:
    _wanted.erase(_region_location(id))
    _unreadable.erase(_region_location(id))
    stream()


## The Terrain3D brought to the regions wanted: the ones no longer wanted taken out, the window
## moved to the camera when a region to come lies out of it, and the ones to come read. While
## regions are being read, they are put in first and the regions wanted looked at again then
func stream() -> void:
    if _reader:
        return
    var data: Terrain3DData = terrain.data
    var leaving: Array[Vector2i] = []
    for location: Vector2i in data.get_region_locations():
        if not _wanted.has(location):
            leaving.append(location)
    var coming: Array[Vector2i] = []
    for location: Vector2i in _wanted:
        if not data.has_region(location) and not _unreadable.has(location):
            coming.append(location)
    # the window: REGION_MAP_SIZE regions a side, its origin in its middle
    var outside: Callable = func(location: Vector2i, origin: Vector2i) -> bool:
        var offset: Vector2i = location - origin + Vector2i.ONE * (Terrain3DData.REGION_MAP_SIZE / 2)
        return offset.x < 0 or offset.y < 0 or offset.x >= Terrain3DData.REGION_MAP_SIZE \
                or offset.y >= Terrain3DData.REGION_MAP_SIZE
    var origin: Vector2i = data.get_region_map_origin()
    if coming.any(outside.bind(origin)):
        var camera: Vector3 = SceneryStreamingServer.streaming_get_camera_position()
        origin = Vector2i(floori(camera.x / ReloadedProWorld.SECTOR_SIZE),
                floori(camera.z / ReloadedProWorld.SECTOR_SIZE))
        for location: Vector2i in data.get_region_locations():
            if outside.call(location, origin) and not location in leaving:
                leaving.append(location)
    for location: Vector2i in leaving:
        region_unloading.emit(data.get_region(location))
        _world.far_terrain_set_covered(_cell_of(location), false)
        data.unload_region(location, false)
    if leaving:
        data.update_maps()
    if not origin == data.get_region_map_origin():
        # every region left in it lies within it: the move cannot fail
        data.set_region_map_origin(origin)
    # a region still out of the window around the camera waits for the camera to come nearer
    var reading: Dictionary[Vector2i, String] = {}
    for location: Vector2i in coming:
        if not outside.call(location, origin):
            reading[location] = _wanted[location]
    if reading:
        _reader = Thread.new()
        _reader.start(_read_regions.bind(reading, _session))


## The region of the sector [param id]: its location is the square's corner - X runs west, so the
## corner is the region's largest X
func _region_location(id: String) -> Vector2i:
    var corner: Vector3 = ReloadedProWorld.sector_corner(_world.origin, ReloadedProWorldSector.cell_of(id))
    return Vector2i(roundi(corner.x / ReloadedProWorld.SECTOR_SIZE) - 1,
            roundi(corner.z / ReloadedProWorld.SECTOR_SIZE))


## The square (ReloadedProWorldSector.get_cell()) of the region at [param location] -
## _region_location() turned round: the square the region's middle is in
func _cell_of(location: Vector2i) -> Vector2i:
    var middle: Vector2 = (Vector2(location) + Vector2.ONE / 2.0) * ReloadedProWorld.SECTOR_SIZE
    return ReloadedProWorld.cell_at(_world.origin, Vector3(middle.x, 0.0, middle.y))


## Reads the regions of the sector ids [param ids] (location -> id) - on the reader thread - and hands
## them, and the locations of the ones it could not read, to the main thread. [param session] is the
## streaming's session the regions were asked for in (close() ends it)
func _read_regions(ids: Dictionary[Vector2i, String], session: int) -> void:
    var regions: Array[Terrain3DRegion] = []
    var unreadable: Array[Vector2i] = []
    for location: Vector2i in ids:
        var region: Terrain3DRegion = _world.sector_source.sector_read_terrain(ids[location]) as Terrain3DRegion
        if not region:
            unreadable.append(location)
            continue
        region.set_location(location)
        regions.append(region)
    _put_regions.call_deferred(regions, unreadable, session)


## The regions read put into the Terrain3D - the ones still wanted - its maps rebuilt once, the
## ones not read reported; then the regions wanted looked at again. Nothing of a session closed: the
## call was deferred to the main thread, and a world closed (and maybe another opened) since it was
## made - its regions are the closed world's, and the reader it would wait for is not the one of now
func _put_regions(regions: Array[Terrain3DRegion], unreadable: Array[Vector2i], session: int) -> void:
    if session != _session:
        return
    _reader.wait_to_finish()
    _reader = null
    for location: Vector2i in unreadable:
        push_error("World terrain: cannot read the region %s (%s)" % [location, _wanted.get(location, "")])
        _unreadable[location] = true
    for region: Terrain3DRegion in regions:
        if _wanted.has(region.location):
            terrain.data.add_region(region, false)
            # as read: modified only by what edits it
            region.set_modified(false)
            _world.far_terrain_set_covered(_cell_of(region.location), true)
    terrain.data.update_maps()
    stream()
