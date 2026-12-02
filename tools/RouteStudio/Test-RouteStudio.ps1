$ErrorActionPreference = 'Stop'
Set-Location $PSScriptRoot
$env:PYTHONUTF8 = "1"
$env:PYTHONPATH = "$PSScriptRoot\tools"
py -3 -m unittest discover -s tests -v
if ($LASTEXITCODE -ne 0) { throw 'Python tests failed' }
py -3 -c "import tkinter as tk; r=tk.Tk(); r.title('Route Studio smoke test'); r.update(); r.destroy(); print('Tk window created and destroyed')"
if ($LASTEXITCODE -ne 0) { throw 'Tk startup failed' }
Write-Host 'Python and Tk smoke tests passed on this machine. Start RouteStudio.bat to verify interaction and layout.'
