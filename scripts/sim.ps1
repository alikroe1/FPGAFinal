# Compile every file in scripts/sources.txt with the Vivado simulator
# (xvhdl --2008), then elaborate and run each named test bench.
# Usage: powershell -File scripts/sim.ps1 game_state_sim ghost_sim
param([Parameter(Mandatory = $true, ValueFromRemainingArguments = $true)]
      [string[]]$Benches)
$root = Split-Path -Parent $PSScriptRoot
$bin  = "C:\Xilinx\2025.1\Vivado\bin"
$work = Join-Path $root "build\xsim"
New-Item -ItemType Directory -Force $work | Out-Null
Push-Location $work
try {
    $files = Get-Content (Join-Path $PSScriptRoot "sources.txt") |
        Where-Object { $_ -and -not $_.StartsWith("#") } |
        ForEach-Object { Join-Path $root $_.Trim() }
    & "$bin\xvhdl.bat" --2008 --work work --nolog @files 2>&1 | Tee-Object xvhdl.log | Select-String "ERROR"
    if ($LASTEXITCODE -ne 0) {
        Write-Host "FAILED: compile"; exit 1
    }
    $failed = @()
    foreach ($tb in $Benches) {
        & "$bin\xelab.bat" $tb -s "${tb}_snap" -debug off 2>&1 | Tee-Object "$tb.elab.log" | Select-String "ERROR"
        if ($LASTEXITCODE -ne 0) {
            $failed += $tb; continue
        }
        & "$bin\xsim.bat" "${tb}_snap" -R 2>&1 | Tee-Object "$tb.log" | Select-String "PASS|FAIL|Error:|CHECK FAILED|Failure" |
            Select-Object -First 30 | ForEach-Object { $_.Line }
        if (-not (Select-String -Path "$tb.log" -SimpleMatch "${tb}: PASS" -Quiet)) {
            $failed += $tb
        }
    }
    if ($failed.Count -gt 0) { Write-Host "FAILED: $($failed -join ', ')"; exit 1 }
    Write-Host "ALL PASS: $($Benches -join ', ')"
} finally { Pop-Location }

