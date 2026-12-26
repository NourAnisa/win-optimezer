<#
.SYNOPSIS
    Win-Optimizer - Skrip All-in-One Ringan untuk Mempercepat & Membersihkan Laptop Windows 10/11
    Repository: https://github.com/NourAnisa/win-optimezer

.DESCRIPTION
    Satu file skrip PowerShell aman tanpa install untuk:
      - Mengatasi CPU & RAM 100% (mematikan service & telemetri boros tanpa mematikan Defender/Audio/Wi-Fi/Printer)
      - Membersihkan cache sistem, Temp, browser cache, CrashDumps, Delivery Optimization, & Recycle Bin
      - Mempercepat responsivitas UI (mengurangi animasi berat dengan tetap menjaga font tajam)
      - Menghapus bloatware aman bawaan Windows (tanpa menghapus Store, Xbox, Kalkulator, Foto)
      - Mengatur Power Plan & perbaikan sistem Windows (chkdsk / DISM / SFC)
      - Mengembalikan pengaturan default kapan saja (Restore Point + menu Revert)

.EXAMPLE
    # PowerShell (Run as Administrator):
    irm https://raw.githubusercontent.com/NourAnisa/win-optimezer/main/optimize.ps1 | iex

    # CMD (Run as Administrator):
    powershell -NoProfile -ExecutionPolicy Bypass -Command "irm https://raw.githubusercontent.com/NourAnisa/win-optimezer/main/optimize.ps1 | iex"
#>

$ErrorActionPreference = 'SilentlyContinue'

function Test-IsAdmin {
    $id = [Security.Principal.WindowsIdentity]::GetCurrent()
    $pr = New-Object Security.Principal.WindowsPrincipal($id)
    return $pr.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Write-Info([string]$msg) { Write-Host "[*] $msg" -ForegroundColor Cyan }
function Write-Ok([string]$msg)   { Write-Host "[OK] $msg" -ForegroundColor Green }
function Write-Warn([string]$msg) { Write-Host "[!] $msg" -ForegroundColor Yellow }

function Set-RegValue([string]$Path, [string]$Name, $Value, [string]$Type = 'DWord') {
    if (-not (Test-Path $Path)) {
        New-Item -Path $Path -Force | Out-Null
    }
    New-ItemProperty -Path $Path -Name $Name -Value $Value -PropertyType $Type -Force | Out-Null
}

function Get-SystemSnapshot {
    $os = Get-CimInstance Win32_OperatingSystem
    $cpu = Get-CimInstance Win32_Processor | Select-Object -First 1
    $totalRamGB = [math]::Round($os.TotalVisibleMemorySize / 1MB, 2)
    $freeRamGB  = [math]::Round($os.FreePhysicalMemory / 1MB, 2)
    $usedRamPct = if ($os.TotalVisibleMemorySize -gt 0) {
        [math]::Round((($os.TotalVisibleMemorySize - $os.FreePhysicalMemory) / $os.TotalVisibleMemorySize) * 100, 1)
    } else { 0 }
    $drv = Get-PSDrive C -ErrorAction SilentlyContinue
    $freeDiskGB = if ($drv) { [math]::Round($drv.Free / 1GB, 2) } else { 0 }
    $cpuLoad = if ($null -ne $cpu.LoadPercentage) { "$($cpu.LoadPercentage)%" } else { "N/A" }

    return [PSCustomObject]@{
        OSName      = $os.Caption
        CPUName     = $cpu.Name.Trim()
        CPULoad     = $cpuLoad
        TotalRamGB  = $totalRamGB
        FreeRamGB   = $freeRamGB
        UsedRamPct  = $usedRamPct
        FreeDiskGB  = $freeDiskGB
    }
}

function Show-Header {
    Clear-Host
    $snap = Get-SystemSnapshot
    $adminTxt = if (Test-IsAdmin) { "ADMINISTRATOR (Akses Penuh)" } else { "USER BIASA (Beberapa fitur butuh Admin)" }
    $adminCol = if (Test-IsAdmin) { "Green" } else { "Yellow" }

    Write-Host "================================================================" -ForegroundColor Cyan
    Write-Host "           WIN-OPTIMIZER (NourAnisa/win-optimezer)              " -ForegroundColor White
    Write-Host "================================================================" -ForegroundColor Cyan
    Write-Host (" Mode      : {0}" -f $adminTxt) -ForegroundColor $adminCol
    Write-Host (" Sistem    : {0}" -f $snap.OSName)
    Write-Host (" Prosesor  : {0} (Beban saat ini: {1})" -f $snap.CPUName, $snap.CPULoad)
    Write-Host (" RAM       : Terpakai {0}% (Sisa bebas {1} GB / {2} GB)" -f $snap.UsedRamPct, $snap.FreeRamGB, $snap.TotalRamGB)
    Write-Host (" Disk C:   : Sisa kosong {0} GB" -f $snap.FreeDiskGB)
    Write-Host "================================================================" -ForegroundColor Cyan
    Write-Host ""
}

function Show-TopProcesses {
    Write-Info "10 Proses dengan pemakaian RAM & CPU terbesar saat ini:"
    Get-Process | Sort-Object WorkingSet64 -Descending | Select-Object -First 10 `
        ProcessName, Id,
        @{N='RAM_MB'; E={[math]::Round($_.WorkingSet64 / 1MB, 1)}},
        @{N='CPU_s';  E={[math]::Round($_.CPU, 1)}} | Format-Table -AutoSize
}

function New-SafeRestorePoint {
    if (-not (Test-IsAdmin)) { return }
    Write-Info "Mencoba membuat System Restore Point (jika aktif)..."
    Enable-ComputerRestore -Drive "$env:SystemDrive\" | Out-Null
    Checkpoint-Computer -Description "Win-Optimizer Backup" -RestorePointType "MODIFY_SETTINGS" | Out-Null
}

function Invoke-StorageCleanup {
    $drvBefore = (Get-PSDrive C).Free
    Write-Info "Membersihkan cache sementara, browser cache, dump, & Recycle Bin..."

    $userCachePaths = @(
        "$env:TEMP\*",
        "$env:LOCALAPPDATA\Temp\*",
        "$env:LOCALAPPDATA\CrashDumps\*",
        "$env:LOCALAPPDATA\D3DSCache\*",
        "$env:LOCALAPPDATA\NVIDIA\DXCache\*",
        "$env:LOCALAPPDATA\NVIDIA\GLCache\*",
        "$env:LOCALAPPDATA\AMD\DxCache\*",
        "$env:LOCALAPPDATA\pip\cache\*",
        "$env:LOCALAPPDATA\npm-cache\*",
        "$env:LOCALAPPDATA\Microsoft\Windows\INetCache\*",
        "$env:LOCALAPPDATA\Microsoft\Windows\Explorer\thumbcache_*.db",
        "$env:LOCALAPPDATA\Google\Chrome\User Data\Default\Cache\*",
        "$env:LOCALAPPDATA\Google\Chrome\User Data\Default\Code Cache\*",
        "$env:LOCALAPPDATA\Microsoft\Edge\User Data\Default\Cache\*",
        "$env:LOCALAPPDATA\Microsoft\Edge\User Data\Default\Code Cache\*",
        "$env:LOCALAPPDATA\BraveSoftware\Brave-Browser\User Data\Default\Cache\*",
        "$env:LOCALAPPDATA\Thorium\User Data\Default\Cache\*",
        "$env:LOCALAPPDATA\Thorium\User Data\Default\Code Cache\*"
    )

    foreach ($p in $userCachePaths) {
        Remove-Item -Path $p -Recurse -Force -ErrorAction SilentlyContinue
    }

    if (Test-IsAdmin) {
        $sysPaths = @(
            "$env:SystemRoot\Temp\*",
            "$env:SystemRoot\Prefetch\*",
            "$env:SystemRoot\Logs\CBS\*.log",
            "$env:ProgramData\Microsoft\Windows\WER\ReportQueue\*",
            "$env:ProgramData\Microsoft\Windows\WER\ReportArchive\*"
        )
        foreach ($p in $sysPaths) {
            Remove-Item -Path $p -Recurse -Force -ErrorAction SilentlyContinue
        }

        # Bersihkan cache Delivery Optimization & Windows Update Download lama dengan aman
        Stop-Service -Name wuauserv, bits, dosvc -Force -ErrorAction SilentlyContinue
        Remove-Item -Path "$env:SystemRoot\SoftwareDistribution\Download\*" -Recurse -Force -ErrorAction SilentlyContinue
        Remove-Item -Path "$env:SystemRoot\SoftwareDistribution\DeliveryOptimization\Cache\*" -Recurse -Force -ErrorAction SilentlyContinue
        Start-Service -Name wuauserv -ErrorAction SilentlyContinue
    } else {
        Write-Warn "Lewati pembersihan cache sistem Windows Update (butuh Administrator)."
    }

    Clear-RecycleBin -DriveLetter C -Force -ErrorAction SilentlyContinue

    $drvAfter = (Get-PSDrive C).Free
    $freedMB = [math]::Round(($drvAfter - $drvBefore) / 1MB, 1)
    Write-Ok ("Pembersihan selesai! Ruang bertambah: {0} MB | Sisa C: sekarang {1:N2} GB" -f $freedMB, ($drvAfter / 1GB))
}

function Invoke-ServiceAndRamOptimization {
    if (-not (Test-IsAdmin)) {
        Write-Warn "Optimasi Service & sistem memerlukan PowerShell Administrator."
        return
    }

    Write-Info "Menghentikan & menonaktifkan service pemakan CPU/RAM/Disk yang aman dimatikan..."
    $servicesToDisable = @(
        'SysMain',          # Superfetch (sering bikin Disk/RAM 100%)
        'DiagTrack',        # Connected User Experiences and Telemetry
        'dmwappushservice', # WAP Push Telemetry
        'RetailDemo',       # Retail Demo Service
        'MapsBroker',       # Downloaded Maps Manager
        'WMPNetworkSvc',    # Windows Media Player Network Sharing
        'XblAuthManager',   # Xbox Live Auth (bila main game tetap jalan lewat GamingServices)
        'Fax'               # Layanan Fax lama
    )

    foreach ($svc in $servicesToDisable) {
        $s = Get-Service -Name $svc -ErrorAction SilentlyContinue
        if ($s) {
            Stop-Service -Name $svc -Force -ErrorAction SilentlyContinue
            Set-Service -Name $svc -StartupType Disabled -ErrorAction SilentlyContinue
            Write-Ok "Service dinonaktifkan: $svc"
        }
    }

    # Matikan Windows Search indexing berat hanya jika sangat membebani (set ke Manual agar bisa jalan bila perlu)
    if (Get-Service -Name 'WSearch' -ErrorAction SilentlyContinue) {
        Stop-Service -Name 'WSearch' -Force -ErrorAction SilentlyContinue
        Set-Service -Name 'WSearch' -StartupType Manual -ErrorAction SilentlyContinue
        Write-Ok "Windows Search (WSearch) diatur ke Manual"
    }

    Write-Info "Menonaktifkan aplikasi background UWP, Edge Startup Boost, & Telemetry..."
    # Matikan Background Apps agar aplikasi Store tidak jalan terus di belakang layar
    Set-RegValue 'HKCU:\Software\Microsoft\Windows\CurrentVersion\BackgroundAccessApplications' 'GlobalUserDisabled' 1
    Set-RegValue 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Search' 'BackgroundAppGlobalToggle' 0
    Set-RegValue 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\AppPrivacy' 'LetAppsRunInBackground' 2

    # Matikan Edge Startup Boost & background mode saat browser ditutup
    Set-RegValue 'HKLM:\SOFTWARE\Policies\Microsoft\Edge' 'StartupBoostEnabled' 0
    Set-RegValue 'HKLM:\SOFTWARE\Policies\Microsoft\Edge' 'BackgroundModeEnabled' 0

    # Matikan Chrome background mode
    Set-RegValue 'HKLM:\SOFTWARE\Policies\Google\Chrome' 'BackgroundModeEnabled' 0

    # Matikan iklan / rekomendasi Start Menu & Telemetry Windows
    Set-RegValue 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection' 'AllowTelemetry' 0
    Set-RegValue 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager' 'SystemPaneSuggestionsEnabled' 0
    Set-RegValue 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager' 'SubscribedContent-338388Enabled' 0
    Set-RegValue 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager' 'SubscribedContent-338389Enabled' 0
    Set-RegValue 'HKCU:\Software\Microsoft\Windows\CurrentVersion\AdvertisingInfo' 'Enabled' 0

    # Matikan Game DVR / background recording (mengurangi beban GPU & RAM saat gaming)
    Set-RegValue 'HKCU:\System\GameConfigStore' 'GameDVR_Enabled' 0
    Set-RegValue 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\GameDVR' 'AllowGameDVR' 0

    # Kosongkan daftar task Diagnostic/Customer Experience Telemetry
    $telemetryTasks = @(
        '\Microsoft\Windows\Application Experience\Microsoft Compatibility Appraiser',
        '\Microsoft\Windows\Application Experience\ProgramDataUpdater',
        '\Microsoft\Windows\Customer Experience Improvement Program\Consolidator',
        '\Microsoft\Windows\Customer Experience Improvement Program\UsbCeip',
        '\Microsoft\Windows\DiskDiagnostic\Microsoft-Windows-DiskDiagnosticDataCollector'
    )
    foreach ($t in $telemetryTasks) {
        Disable-ScheduledTask -TaskName $t -ErrorAction SilentlyContinue | Out-Null
    }

    Write-Ok "Optimasi service & pengurangan beban background RAM/CPU selesai."
}

function Invoke-UiAndResponsivenessTweaks {
    Write-Info "Menerapkan UI ringan (mematikan efek animasi lambat tanpa merusak ketajaman font)..."
    # Mode VisualFX custom: matikan animasi lambat tapi jaga font halus (FontSmoothing=2) & thumbnail
    Set-RegValue 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\VisualEffects' 'VisualFXSetting' 3
    Set-RegValue 'HKCU:\Control Panel\Desktop' 'UserPreferencesMask' ([byte[]](0x90,0x12,0x03,0x80,0x10,0x00,0x00,0x00)) 'Binary'
    Set-RegValue 'HKCU:\Control Panel\Desktop\WindowMetrics' 'MinAnimate' '0' 'String'
    Set-RegValue 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' 'TaskbarAnimations' 0
    Set-RegValue 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' 'ListviewAlphaSelect' 0
    Set-RegValue 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' 'EnableTransparency' 0

    # Percepat respon menu klik kanan & hover
    Set-RegValue 'HKCU:\Control Panel\Desktop' 'MenuShowDelay' '50' 'String'
    Set-RegValue 'HKCU:\Control Panel\Mouse' 'MouseHoverTime' '150' 'String'

    # Kurangi timeout shutdown agar laptop mati lebih cepat
    if (Test-IsAdmin) {
        Set-RegValue 'HKLM:\SYSTEM\CurrentControlSet\Control' 'WaitToKillServiceTimeout' '2000' 'String'
        # Pastikan skema daya Balanced aktif & optimal untuk laptop
        powercfg /setactive 381b4222-f694-41f0-9685-ff5bb260df2e | Out-Null
    }

    Write-Ok "Pengaturan visual & responsivitas selesai diterapkan."
}

function Invoke-SafeBloatwareRemoval {
    if (-not (Test-IsAdmin)) {
        Write-Warn "Hapus bloatware sistem memerlukan PowerShell Administrator."
        return
    }
    Write-Info "Menghapus bloatware bawaan Windows yang aman (Store, Xbox, Kalkulator, & Foto TIDAK disentuh)..."
    $bloatList = @(
        'Microsoft.BingNews',
        'Microsoft.BingWeather',
        'Microsoft.BingSearch',
        'Microsoft.GetHelp',
        'Microsoft.Getstarted',
        'Microsoft.MicrosoftOfficeHub',
        'Microsoft.MicrosoftSolitaireCollection',
        'Microsoft.People',
        'Microsoft.PowerAutomateDesktop',
        'Microsoft.Todos',
        'Microsoft.WindowsFeedbackHub',
        'Microsoft.ZuneMusic',
        'Microsoft.ZuneVideo',
        'Clipchamp.Clipchamp',
        'MicrosoftCorporationII.QuickAssist',
        'MicrosoftTeams'
    )
    $removed = 0
    foreach ($app in $bloatList) {
        $pkg = Get-AppxPackage -Name "*$app*" -ErrorAction SilentlyContinue
        if ($pkg) {
            $pkg | Remove-AppxPackage -ErrorAction SilentlyContinue
            Get-AppxProvisionedPackage -Online | Where-Object { $_.DisplayName -like "*$app*" } |
                Remove-AppxProvisionedPackage -Online -ErrorAction SilentlyContinue | Out-Null
            $removed++
            Write-Ok "Dihapus: $app"
        }
    }
    if ($removed -eq 0) {
        Write-Ok "Laptop sudah bersih dari bloatware target."
    }
}

function Invoke-SystemHealthRepair {
    if (-not (Test-IsAdmin)) {
        Write-Warn "Perbaikan sistem (DISM / SFC / CHKDSK) wajib dijalankan sebagai Administrator."
        return
    }
    Write-Info "Memeriksa integritas SSD/Disk (chkdsk C: /scan)..."
    chkdsk C: /scan
    Write-Info "Memperbaiki image Windows (DISM RestoreHealth)..."
    DISM /Online /Cleanup-Image /RestoreHealth
    Write-Info "Memverifikasi & memperbaiki file sistem Windows (sfc /scannow)..."
    sfc /scannow
    Write-Ok "Pemeriksaan dan perbaikan file sistem selesai."
}

function Invoke-RestoreDefaults {
    if (-not (Test-IsAdmin)) {
        Write-Warn "Mengembalikan pengaturan sistem memerlukan PowerShell Administrator."
        return
    }
    Write-Info "Mengembalikan service, animasi, & aplikasi background ke default Windows..."
    foreach ($svc in @('SysMain', 'WSearch')) {
        if (Get-Service -Name $svc -ErrorAction SilentlyContinue) {
            Set-Service -Name $svc -StartupType Automatic -ErrorAction SilentlyContinue
            Start-Service -Name $svc -ErrorAction SilentlyContinue
        }
    }
    Set-RegValue 'HKCU:\Software\Microsoft\Windows\CurrentVersion\BackgroundAccessApplications' 'GlobalUserDisabled' 0
    Set-RegValue 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\AppPrivacy' 'LetAppsRunInBackground' 0
    Remove-ItemProperty -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Edge' -Name 'StartupBoostEnabled','BackgroundModeEnabled' -ErrorAction SilentlyContinue
    Remove-ItemProperty -Path 'HKLM:\SOFTWARE\Policies\Google\Chrome' -Name 'BackgroundModeEnabled' -ErrorAction SilentlyContinue
    Set-RegValue 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\VisualEffects' 'VisualFXSetting' 0
    Set-RegValue 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' 'EnableTransparency' 1
    Set-RegValue 'HKCU:\Control Panel\Desktop\WindowMetrics' 'MinAnimate' '1' 'String'
    Write-Ok "Pengaturan default Windows telah dipulihkan. Restart laptop bila perlu."
}

function Invoke-AllSafeOptimizations {
    New-SafeRestorePoint
    Invoke-StorageCleanup
    Invoke-ServiceAndRamOptimization
    Invoke-UiAndResponsivenessTweaks
    Invoke-SafeBloatwareRemoval
    Write-Host ""
    Write-Ok "SEMUA OPTIMASI AMAN SELESAI!"
    Write-Info "Disarankan restart Explorer atau restart laptop agar seluruh efek RAM/CPU terasa maksimal."
}

# Jalankan otomatis jika dipanggil dengan WINOPT_AUTO=1 (tanpa prompt menu)
if ($env:WINOPT_AUTO -eq '1') {
    Show-Header
    Invoke-AllSafeOptimizations
    return
}

# Auto-tawarkan elevasi Administrator bila dijalankan tanpa Admin secara interaktif
if (-not (Test-IsAdmin) -and [Environment]::UserInteractive -and $env:WINOPT_SKIP_ELEVATE -ne '1') {
    Show-Header
    Write-Warn "Skrip berjalan tanpa hak Administrator. Banyak optimasi CPU/RAM butuh Admin."
    $ans = Read-Host "Buka ulang jendela PowerShell Administrator sekarang? (Y/n)"
    if ($ans -eq '' -or $ans -match '^[Yy]') {
        $cmd = "irm 'https://raw.githubusercontent.com/NourAnisa/win-optimezer/main/optimize.ps1' | iex"
        Start-Process powershell -ArgumentList "-NoProfile -ExecutionPolicy Bypass -NoExit -Command `"$cmd`"" -Verb RunAs
        return
    }
}

:mainLoop while ($true) {
    Show-Header
    Write-Host " Pilih menu optimasi:" -ForegroundColor White
    Write-Host "  [1] OPTIMASI PENUH AMAN (Rekomendasi 1-Klik: Bersih + Service + UI + Bloatware)" -ForegroundColor Green
    Write-Host "  [2] Bersihkan Storage, Temp, Browser Cache, & Recycle Bin"
    Write-Host "  [3] Atasi CPU & RAM 100% (Matikan Service & Background Boros)"
    Write-Host "  [4] Percepat Tampilan & Responsivitas UI (Kurangi animasi lag)"
    Write-Host "  [5] Hapus Bloatware Bawaan Windows yang Tidak Terpakai"
    Write-Host "  [6] Cek Kesehatan Disk & Perbaiki File Windows (chkdsk + DISM + SFC)"
    Write-Host "  [7] Lihat 10 Proses Pemakan RAM/CPU Terbesar Saat Ini"
    Write-Host "  [R] Kembalikan Pengaturan Default Windows (Revert)"
    Write-Host "  [0] Keluar"
    Write-Host ""

    $choice = Read-Host " Masukkan pilihan [1]"
    if ([string]::IsNullOrWhiteSpace($choice)) { $choice = '1' }

    switch ($choice.ToUpper()) {
        '1' { Invoke-AllSafeOptimizations }
        '2' { Invoke-StorageCleanup }
        '3' { Invoke-ServiceAndRamOptimization }
        '4' { Invoke-UiAndResponsivenessTweaks }
        '5' { Invoke-SafeBloatwareRemoval }
        '6' { Invoke-SystemHealthRepair }
        '7' { Show-TopProcesses }
        'R' { Invoke-RestoreDefaults }
        '0' { break mainLoop }
        default { Write-Warn "Pilihan tidak dikenal." }
    }
    Write-Host ""
    Read-Host "Tekan Enter untuk kembali ke menu" | Out-Null
}
