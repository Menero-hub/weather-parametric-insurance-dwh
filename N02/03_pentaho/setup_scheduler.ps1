# ============================================================================
# IS237 - PJICO DWH (Nhom N02) - Lap lich Windows Task Scheduler cho Pentaho
# Chay bang PowerShell (Run as Administrator) sau khi cai Pentaho PDI 9.x
# ============================================================================
param(
    [string]$PdiHome = "C:\data-integration",
    [string]$JobDir  = "C:\Users\ADMIN\.gemini\antigravity\scratch\IS237_PJICO_DWH_N02\03_pentaho",
    [string]$LogDir  = "C:\staging\_logs"
)

New-Item -ItemType Directory -Force -Path $LogDir | Out-Null
$kitchen = Join-Path $PdiHome "Kitchen.bat"

# 1. J_EXTRACT_AWC: Moi gio, phut 10 (tai METAR 24h gan nhat cua VVCI)
$actAwc  = New-ScheduledTaskAction -Execute "cmd.exe" -Argument "/c `"$kitchen`" /file:`"$JobDir\J_EXTRACT_AWC.kjb`" /level:Basic >> `"$LogDir\awc.log`" 2>&1"
$trigAwc = New-ScheduledTaskTrigger -Once -At (Get-Date "00:10") -RepetitionInterval (New-TimeSpan -Hours 1) -RepetitionDuration ([TimeSpan]::MaxValue)
Register-ScheduledTask -TaskName "PJICO_N02_Extract_AWC_Hourly" -Action $actAwc -Trigger $trigAwc -Description "IS237 N02: Tai METAR AWC hang gio phut 10" -Force

# 2. J_MAIN: Moi ngay luc 05:00 (goi ETL1 -> ETL2)
$actMain  = New-ScheduledTaskAction -Execute "cmd.exe" -Argument "/c `"$kitchen`" /file:`"$JobDir\J_MAIN.kjb`" /level:Basic >> `"$LogDir\main.log`" 2>&1"
$trigMain = New-ScheduledTaskTrigger -Daily -At "05:00"
Register-ScheduledTask -TaskName "PJICO_N02_Main_Daily" -Action $actMain -Trigger $trigMain -Description "IS237 N02: Chay J_MAIN (ETL1 + ETL2) hang ngay 05:00" -Force

# 3. J_EXTRACT_REF: Hang thang ngay 01 luc 04:00 (danh muc tinh v1/v2 & hop dong)
$actRef  = New-ScheduledTaskAction -Execute "cmd.exe" -Argument "/c `"$kitchen`" /file:`"$JobDir\J_EXTRACT_REF.kjb`" /level:Basic >> `"$LogDir\ref.log`" 2>&1"
$trigRef = New-ScheduledTaskTrigger -Weekly -DaysOfWeek Sunday -At "04:00"
Register-ScheduledTask -TaskName "PJICO_N02_Extract_Ref_Monthly" -Action $actRef -Trigger $trigRef -Description "IS237 N02: Tai danh muc tinh va hop dong dinh ky" -Force

Write-Host "[OK] Da dang ky 3 tac vu Windows Task Scheduler cho PJICO_DWH (N02)." -ForegroundColor Green
