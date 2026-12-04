# Route progression tools (3.5 dev)

Generators for the 3.5 reference data, and their checks:

- `generate_reference.py`, `generate_points.py` → `GuideReference.lua`, `GuidePointReference.lua`
- `generate_map_dimensions.py` → `GuideMapDimensions.lua`
- `generate_route_metrics.py`, `gathering_routes.py` → `GuideRouteMetrics.lua`, `GuideGatheringMetrics.lua`
- `compress_terrain.py` → the compressed `AetherGuide_Terrain0*/` data
- `crafting_plan.py`, `crafting_plan_v2.py` → the `/ag recipeplan` model

The tests in `tests/route_progression/` need Lua 5.4 and are separate from
`tests/run_all.sh` (Lua 5.1, the game's version), which covers the same engine.
