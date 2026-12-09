# ============================================================================
# IS237 - PJICO DWH (Nhom N02) - Khoi tao cay thu muc C:\staging
# ============================================================================
param(
    [string]$StagingRoot = "C:\staging",
    [string]$SampleDir   = "$PSScriptRoot\..\04_staging_mau"
)

$ErrorActionPreference = "Stop"
$sources = @("om", "awc", "iem", "np", "hopdong", "danhmuc")
$subs    = @("inbox", "processed", "duplicate", "error")

New-Item -ItemType Directory -Force -Path "$StagingRoot\_config" | Out-Null
foreach ($s in $sources) {
    foreach ($sub in $subs) {
        New-Item -ItemType Directory -Force -Path "$StagingRoot\$s\$sub" | Out-Null
    }
}

# Chep tep cau hinh locations.csv va province_abbr.csv
if (Test-Path "$SampleDir\locations.csv") {
    Copy-Item "$SampleDir\locations.csv" "$StagingRoot\_config\locations.csv" -Force
}
if (Test-Path "$SampleDir\province_abbr.csv") {
    Copy-Item "$SampleDir\province_abbr.csv" "$StagingRoot\_config\province_abbr.csv" -Force
}

Write-Host "[OK] Da khoi tao cay thu muc persistent staging tai $StagingRoot" -ForegroundColor Green
