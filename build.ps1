$ErrorActionPreference = 'Stop'
Push-Location $PSScriptRoot
try {
    uv run --locked pyinstaller --noconfirm --clean --onefile --windowed --name BandLink `
        --icon icons/icon.ico --add-data "icons:icons" --exclude-module tkinter tools/desktop.py
    if ($LASTEXITCODE -ne 0) { throw 'Windows build failed' }
    Get-Item -LiteralPath ./dist/BandLink.exe
} finally {
    Pop-Location
}
