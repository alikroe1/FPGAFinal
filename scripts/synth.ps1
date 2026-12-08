# Runs scripts/synth.tcl in Vivado batch mode and prints the RESULT line.
# Usage: powershell -File scripts/synth.ps1 [bit]
param([string]$Bit = "")
$root = Split-Path -Parent $PSScriptRoot
New-Item -ItemType Directory -Force (Join-Path $root "build") | Out-Null
Push-Location (Join-Path $root "build")
try {
    $tclArgs = @()
    if ($Bit -eq "bit") { $tclArgs = @("-tclargs", "bit") }
    & "C:\Xilinx\2025.1\Vivado\bin\vivado.bat" -mode batch -nojournal `
        -log vivado.log -source (Join-Path $PSScriptRoot "synth.tcl") @tclArgs |
        Select-String "RESULT:|ERROR" | ForEach-Object { $_.Line }
} finally { Pop-Location }
