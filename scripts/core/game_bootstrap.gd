class_name GameBootstrap
extends RefCounted
## Сборка нового мира: данные -> генерация планеты -> симуляция.
## Единая точка входа для main-сцены, тестов и будущего сетевого сервера.


static func create_world(seed_value: int = -1, data: GameData = null) -> WorldState:
	var d: GameData = data if data != null else GameData.get_instance()
	var s: int = seed_value if seed_value >= 0 else d.default_seed()
	var world: WorldState = WorldState.new()
	world.planet = PlanetGenerator.generate(s, d)
	world.rng = DetRng.new(s ^ 0x5A5A5A5A)
	world.tick = 0
	return world


static func create_simulation(world: WorldState, data: GameData = null) -> Simulation:
	var d: GameData = data if data != null else GameData.get_instance()
	return Simulation.new(world, d)
