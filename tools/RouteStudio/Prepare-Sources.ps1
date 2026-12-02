$ErrorActionPreference = 'Stop'
Set-Location $PSScriptRoot
if (-not (Test-Path 'local-data')) { New-Item -ItemType Directory 'local-data' | Out-Null }
$m = Get-Content SOURCE-MANIFEST.json -Raw | ConvertFrom-Json
$names = @{quests='quests.json';npcs='npcs.lua';zones='zones.json';terrainGraph='terrain.lua'}
foreach ($key in @('quests','npcs','zones','terrainGraph')) {
    $s = $m.$key
    $out = Join-Path 'local-data' $names[$key]
    if (Test-Path $out) { throw "Refusing overwrite: $out. Move existing snapshots before rerunning." }
    py -3 data_intake.py fetch --repo $s.repo --blob $s.blob --out $out
    if ($LASTEXITCODE -ne 0) { throw "Failed to acquire $key" }
}
py -3 world_import.py area-map --zones local-data/zones.json --out local-data/area-map.json
if ($LASTEXITCODE -ne 0) { throw 'Area map failed' }
py -3 data_intake.py npcs --source local-data/npcs.lua --area-map local-data/area-map.json --out local-data/npc-candidates.json
if ($LASTEXITCODE -ne 0) { throw 'NPC import failed' }
py -3 data_intake.py feasibility --db local-data/quests.json --out local-data/quest-feasibility.json
if ($LASTEXITCODE -ne 0) { throw 'Quest feasibility failed' }
py -3 world_import.py terrain-inventory --source local-data/terrain.lua --out local-data/terrain-coverage.json
if ($LASTEXITCODE -ne 0) { throw 'Terrain inventory failed' }
Write-Host 'Source snapshots acquired. Review area-map coverage, service candidates and terrain gaps before building routes.'
