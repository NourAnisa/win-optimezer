<#
.SYNOPSIS
    Win-Optimizer (Work-Safe Ultra-Light Edition)
    Repository: https://github.com/NourAnisa/win-optimezer

.DESCRIPTION
    Satu file skrip PowerShell ringan untuk menurunkan pemakaian RAM idle (target <= 3 GB)
    dan CPU agar laptop kencang kembali, tetapi TETAP AMAN 100% untuk kerja harian:
      - Menjaga Office, Browser, Wi-Fi, Audio, Mic/Kamera, Printer, Windows Defender,
        Kalkulator, Paint, Snipping Tool, & Microsoft Store tetap berjalan normal.
      - Mematikan Widgets (WebView2), Copilot, Bing Web Search di Start Menu, Background UWP,
        Edge/Chrome Background Boost, Telemetry, SysMain, & Game DVR (hemat 1-3 GB RAM).
      - Mengaktifkan Memory Compression + Page Combining bawaan Windows & mematikan Fast Startup
        agar RAM selalu bersih setiap laptop dinyalakan.
      - Menyediakan Startup Manager interaktif & Trim RAM instan tanpa aplikasi background.

.EXAMPLE
    # PowerShell / Terminal (Run as administrator):
    irm https://raw.githubusercontent.com/NourAnisa/win-optimezer/main/optimize.ps1 | iex

    # CMD (Run as administrator):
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
    $usedRamGB  = [math]::Round(($os.TotalVisibleMemorySize - $os.FreePhysicalMemory) / 1MB, 2)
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
        UsedRamGB   = $usedRamGB
        UsedRamPct  = $usedRamPct
        FreeDiskGB  = $freeDiskGB
    }
}

function Show-Header {
    Clear-Host
    $snap = Get-SystemSnapshot
    $adminTxt = if (Test-IsAdmin) { "ADMINISTRATOR (Akses Penuh)" } else { "USER BIASA (Butuh Admin untuk hasil <= 3 GB)" }
    $adminCol = if (Test-IsAdmin) { "Green" } else { "Yellow" }
    $ramCol   = if ($snap.UsedRamGB -le 3.2) { "Green" } elseif ($snap.UsedRamGB -le 5.0) { "Yellow" } else { "Red" }

    Write-Host "======================================================================" -ForegroundColor Cyan
    Write-Host "     WIN-OPTIMIZER - Mode Kerja Ultra-Ringan (Target Idle <= 3 GB)    " -ForegroundColor White
    Write-Host "======================================================================" -ForegroundColor Cyan
    Write-Host (" Mode      : {0}" -f $adminTxt) -ForegroundColor $adminCol
    Write-Host (" Sistem    : {0}" -f $snap.OSName)
    Write-Host (" Prosesor  : {0} (CPU: {1})" -f $snap.CPUName, $snap.CPULoad)
    Write-Host (" RAM       : Terpakai {0} GB / {1} GB ({2}%)" -f $snap.UsedRamGB, $snap.TotalRamGB, $snap.UsedRamPct) -ForegroundColor $ramCol
    Write-Host (" Disk C:   : Sisa kosong {0} GB" -f $snap.FreeDiskGB)
    Write-Host "======================================================================" -ForegroundColor Cyan
    Write-Host ""
}

function Show-TopProcesses {
    Write-Info "10 Proses dengan pemakaian RAM & CPU terbesar saat ini:"
    Get-Process | Sort-Object WorkingSet64 -Descending | Select-Object -First 10 `
        ProcessName, Id,
        @{N='RAM_MB'; E={[math]::Round($_.WorkingSet64 / 1MB, 1)}},
        @{N='CPU_s';  E={[math]::Round($_.CPU, 1)}} | Format-Table -AutoSize
}

function Invoke-RamTrim {
    $before = (Get-SystemSnapshot).UsedRamGB
    Write-Info "Membersihkan Working Set RAM yang tidak aktif (aman, tanpa mematikan aplikasi kerja)..."

    if (-not ('WinOptMem.NativeMethods' -as [type])) {
        $sig = @'
        [DllImport("psapi.dll")]
        public static extern bool EmptyWorkingSet(IntPtr hProcess);
'@
        Add-Type -MemberDefinition $sig -Name NativeMethods -Namespace WinOptMem -ErrorAction SilentlyContinue | Out-Null
    }

    if ('WinOptMem.NativeMethods' -as [type]) {
        foreach ($proc in (Get-Process -ErrorAction SilentlyContinue)) {
            if ($proc.Handle -and $proc.Handle -ne [IntPtr]::Zero) {
                [WinOptMem.NativeMethods]::EmptyWorkingSet($proc.Handle) | Out-Null
            }
        }
    }
    [System.GC]::Collect()
    Start-Sleep -Milliseconds 700
    $afterSnap = Get-SystemSnapshot
    $saved = [math]::Round(($before - $afterSnap.UsedRamGB), 2)
    if ($saved -gt 0) {
        Write-Ok ("Trim RAM selesai! Turun {0} GB -> Terpakai sekarang: {1} GB / {2} GB" -f $saved, $afterSnap.UsedRamGB, $afterSnap.TotalRamGB)
    } else {
        Write-Ok ("Trim RAM selesai! Terpakai sekarang: {0} GB / {1} GB" -f $afterSnap.UsedRamGB, $afterSnap.TotalRamGB)
    }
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
    Write-Ok ("Storage bersih! Ruang bertambah: {0} MB | Sisa C: {1:N2} GB" -f $freedMB, ($drvAfter / 1GB))
}

function Invoke-WorkSafeLowRamOptimization {
    if (-not (Test-IsAdmin)) {
        Write-Warn "Optimasi RAM <= 3 GB memerlukan PowerShell Administrator."
        return
    }

    Write-Info "Mengaktifkan Memory Compression & Page Combining bawaan Windows..."
    Enable-MMAgent -MemoryCompression -PageCombining -ErrorAction SilentlyContinue | Out-Null

    Write-Info "Menonaktifkan service pemakan RAM/CPU yang TIDAK dibutuhkan kerja harian..."
    # Catatan: Printer (Spooler), Wi-Fi, Audio, Defender, Bluetooth, & Store tetap AKTIF normal.
    $servicesToDisable = @(
        'SysMain',          # Superfetch: sering memakan 500 MB - 2 GB RAM preload & bikin Disk 100%
        'DiagTrack',        # Telemetry Windows
        'dmwappushservice', # WAP Push Telemetry
        'WerSvc',           # Windows Error Reporting Service
        'RetailDemo',       # Demo toko
        'MapsBroker',       # Offline Maps background
        'WMPNetworkSvc',    # Media Player Network Sharing
        'Fax',              # Layanan Fax
        'wisvc',            # Windows Insider Service
        'WalletService'     # Wallet Service
    )

    foreach ($svc in $servicesToDisable) {
        if (Get-Service -Name $svc -ErrorAction SilentlyContinue) {
            Stop-Service -Name $svc -Force -ErrorAction SilentlyContinue
            Set-Service -Name $svc -StartupType Disabled -ErrorAction SilentlyContinue
            Write-Ok "Service dinonaktifkan: $svc"
        }
    }

    # Layanan berat tapi kadang dipakai fitur opsional -> set ke Manual (hanya jalan kalau dibuka)
    foreach ($svc in @('WSearch', 'DoSvc', 'XblAuthManager', 'XblGameSave', 'XboxNetApiSvc', 'XboxGipSvc')) {
        if (Get-Service -Name $svc -ErrorAction SilentlyContinue) {
            Stop-Service -Name $svc -Force -ErrorAction SilentlyContinue
            Set-Service -Name $svc -StartupType Manual -ErrorAction SilentlyContinue
        }
    }
    Write-Ok "Service opsional (WSearch, DoSvc, Xbox background) diatur ke Manual."

    Write-Info "Mematikan Widgets, Copilot, Bing Start Search, & Background UWP (hemat ~500-1200 MB RAM)..."
    # Widgets / News & Interests (WebView2 ini memakan ~300-500 MB RAM saat idle)
    Set-RegValue 'HKLM:\SOFTWARE\Policies\Microsoft\Dsh' 'AllowNewsAndInterests' 0
    Set-RegValue 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' 'TaskbarDa' 0
    Set-RegValue 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' 'TaskbarMn' 0

    # Copilot & Search Bing Web Suggestions (memangkas RAM SearchHost & EdgeWebView2)
    Set-RegValue 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsCopilot' 'TurnOffWindowsCopilot' 1
    Set-RegValue 'HKCU:\Software\Policies\Microsoft\Windows\WindowsCopilot' 'TurnOffWindowsCopilot' 1
    Set-RegValue 'HKCU:\Software\Policies\Microsoft\Windows\Explorer' 'DisableSearchBoxSuggestions' 1
    Set-RegValue 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Search' 'BingSearchEnabled' 0

    # Matikan Background Apps UWP (Store tetap bisa dibuka manual untuk kerja/download)
    Set-RegValue 'HKCU:\Software\Microsoft\Windows\CurrentVersion\BackgroundAccessApplications' 'GlobalUserDisabled' 1
    Set-RegValue 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Search' 'BackgroundAppGlobalToggle' 0
    Set-RegValue 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\AppPrivacy' 'LetAppsRunInBackground' 2

    # Matikan Edge Startup Boost & Chrome/Edge Background Mode (browser hemat RAM saat ditutup)
    Set-RegValue 'HKLM:\SOFTWARE\Policies\Microsoft\Edge' 'StartupBoostEnabled' 0
    Set-RegValue 'HKLM:\SOFTWARE\Policies\Microsoft\Edge' 'BackgroundModeEnabled' 0
    Set-RegValue 'HKLM:\SOFTWARE\Policies\Google\Chrome' 'BackgroundModeEnabled' 0

    # Matikan iklan Start Menu, Suggestions, & Telemetry
    Set-RegValue 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection' 'AllowTelemetry' 0
    Set-RegValue 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager' 'SystemPaneSuggestionsEnabled' 0
    Set-RegValue 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager' 'SubscribedContent-338388Enabled' 0
    Set-RegValue 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager' 'SubscribedContent-338389Enabled' 0
    Set-RegValue 'HKCU:\Software\Microsoft\Windows\CurrentVersion\AdvertisingInfo' 'Enabled' 0

    # Matikan Game DVR background recording (Win+Alt+G tetap tidak jalan diam-diam)
    Set-RegValue 'HKCU:\System\GameConfigStore' 'GameDVR_Enabled' 0
    Set-RegValue 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\GameDVR' 'AllowGameDVR' 0

    # Matikan Fast Startup agar RAM benar-benar bersih setiap laptop dimatikan & dinyalakan
    Set-RegValue 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Power' 'HiberbootEnabled' 0

    # Matikan proses widget/webview pengganggu yang mungkin masih berjalan sekarang
    Get-Process -Name 'Widgets', 'WidgetService', 'msedgewebview2' -ErrorAction SilentlyContinue |
        Where-Object { $_.Path -notmatch 'Antigravity|Microsoft\.Office' } |
        Stop-Process -Force -ErrorAction SilentlyContinue

    # Matikan scheduled task Telemetry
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

    Write-Ok "Optimasi Low-RAM selesai! (Office, Browser, Printer, Wi-Fi, Audio, & Defender tetap aman)."
}

function Invoke-UiAndResponsivenessTweaks {
    Write-Info "Meringankan efek visual Windows tanpa merusak ketajaman teks untuk kerja..."
    Set-RegValue 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\VisualEffects' 'VisualFXSetting' 3
    Set-RegValue 'HKCU:\Control Panel\Desktop' 'UserPreferencesMask' ([byte[]](0x90,0x12,0x03,0x80,0x10,0x00,0x00,0x00)) 'Binary'
    Set-RegValue 'HKCU:\Control Panel\Desktop\WindowMetrics' 'MinAnimate' '0' 'String'
    Set-RegValue 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' 'TaskbarAnimations' 0
    Set-RegValue 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' 'ListviewAlphaSelect' 0
    Set-RegValue 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' 'EnableTransparency' 0
    Set-RegValue 'HKCU:\Control Panel\Desktop' 'MenuShowDelay' '50' 'String'
    Set-RegValue 'HKCU:\Control Panel\Mouse' 'MouseHoverTime' '150' 'String'

    if (Test-IsAdmin) {
        Set-RegValue 'HKLM:\SYSTEM\CurrentControlSet\Control' 'WaitToKillServiceTimeout' '2000' 'String'
        powercfg /setactive 381b4222-f694-41f0-9685-ff5bb260df2e | Out-Null
    }
    Write-Ok "Tampilan UI ringan & responsif selesai diterapkan."
}

function Invoke-SafeBloatwareRemoval {
    if (-not (Test-IsAdmin)) {
        Write-Warn "Hapus bloatware memerlukan PowerShell Administrator."
        return
    }
    Write-Info "Menghapus aplikasi bawaan bloatware (Office, Store, Kalkulator, Foto, Notepad, & Kamera TIDAK disentuh)..."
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
        'MicrosoftTeams',
        'Microsoft.549981C3F5F10' # Cortana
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
        Write-Ok "Tidak ada bloatware target tersisa."
    }
}

function Invoke-StartupCleaner {
    Write-Info "Daftar Startup User (HKCU Run) yang aktif saat ini:"
    $runPath = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
    if (-not (Test-Path $runPath)) {
        Write-Ok "Tidak ada item Startup user."
        return
    }
    $props = (Get-ItemProperty $runPath).PSObject.Properties | Where-Object { $_.Name -notmatch '^PS' }
    if (-not $props) {
        Write-Ok "Startup user sudah kosong."
        return
    }

    $list = @($props)
    for ($i = 0; $i -lt $list.Count; $i++) {
        Write-Host ("  [{0}] {1} -> {2}" -f ($i + 1), $list[$i].Name, $list[$i].Value)
    }
    Write-Host ""
    $pick = Read-Host "Masukkan nomor yang ingin dimatikan (pisahkan koma, mis. 1,2) atau Enter untuk batal"
    if ([string]::IsNullOrWhiteSpace($pick)) { return }

    foreach ($tok in ($pick -split ',')) {
        $idx = 0
        if ([int]::TryParse($tok.Trim(), [ref]$idx) -and $idx -ge 1 -and $idx -le $list.Count) {
            $name = $list[$idx - 1].Name
            Remove-ItemProperty -Path $runPath -Name $name -ErrorAction SilentlyContinue
            Write-Ok "Startup dinonaktifkan: $name"
        }
    }
}

function Invoke-SystemHealthRepair {
    if (-not (Test-IsAdmin)) {
        Write-Warn "Perbaikan sistem (DISM / SFC / CHKDSK) wajib dijalankan sebagai Administrator."
        return
    }
    Write-Info "Memeriksa integritas disk (chkdsk C: /scan)..."
    chkdsk C: /scan
    Write-Info "Memperbaiki image Windows (DISM RestoreHealth)..."
    DISM /Online /Cleanup-Image /RestoreHealth
    Write-Info "Memverifikasi & memperbaiki file sistem Windows (sfc /scannow)..."
    sfc /scannow
    Write-Ok "Pemeriksaan dan perbaikan sistem selesai."
}

function Invoke-RestoreDefaults {
    if (-not (Test-IsAdmin)) {
        Write-Warn "Mengembalikan pengaturan sistem memerlukan PowerShell Administrator."
        return
    }
    Write-Info "Mengembalikan service, Widgets, & efek animasi ke default Windows..."
    foreach ($svc in @('SysMain', 'WSearch')) {
        if (Get-Service -Name $svc -ErrorAction SilentlyContinue) {
            Set-Service -Name $svc -StartupType Automatic -ErrorAction SilentlyContinue
            Start-Service -Name $svc -ErrorAction SilentlyContinue
        }
    }
    Remove-ItemProperty -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Dsh' -Name 'AllowNewsAndInterests' -ErrorAction SilentlyContinue
    Remove-ItemProperty -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsCopilot' -Name 'TurnOffWindowsCopilot' -ErrorAction SilentlyContinue
    Remove-ItemProperty -Path 'HKCU:\Software\Policies\Microsoft\Windows\WindowsCopilot' -Name 'TurnOffWindowsCopilot' -ErrorAction SilentlyContinue
    Remove-ItemProperty -Path 'HKCU:\Software\Policies\Microsoft\Windows\Explorer' -Name 'DisableSearchBoxSuggestions' -ErrorAction SilentlyContinue
    Set-RegValue 'HKCU:\Software\Microsoft\Windows\CurrentVersion\BackgroundAccessApplications' 'GlobalUserDisabled' 0
    Set-RegValue 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\AppPrivacy' 'LetAppsRunInBackground' 0
    Remove-ItemProperty -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Edge' -Name 'StartupBoostEnabled','BackgroundModeEnabled' -ErrorAction SilentlyContinue
    Remove-ItemProperty -Path 'HKLM:\SOFTWARE\Policies\Google\Chrome' -Name 'BackgroundModeEnabled' -ErrorAction SilentlyContinue
    Set-RegValue 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\VisualEffects' 'VisualFXSetting' 0
    Set-RegValue 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' 'EnableTransparency' 1
    Set-RegValue 'HKCU:\Control Panel\Desktop\WindowMetrics' 'MinAnimate' '1' 'String'
    Write-Ok "Pengaturan default Windows telah dipulihkan. Silakan restart laptop."
}

function Invoke-AllWorkSafeUltraLight {
    $before = Get-SystemSnapshot
    New-SafeRestorePoint
    Invoke-StorageCleanup
    Invoke-WorkSafeLowRamOptimization
    Invoke-UiAndResponsivenessTweaks
    Invoke-SafeBloatwareRemoval
    Invoke-RamTrim
    $after = Get-SystemSnapshot

    Write-Host ""
    Write-Host "======================================================================" -ForegroundColor Green
    Write-Ok ("SELESAI! RAM Sebelum: {0} GB -> Sesudah: {1} GB ({2}%)" -f $before.UsedRamGB, $after.UsedRamGB, $after.UsedRamPct)
    if ($after.UsedRamGB -gt 3.0) {
        Write-Warn "RAM saat ini masih di atas 3.0 GB karena ada aplikasi kerja/browser/game yang sedang terbuka."
        Write-Info "Tutup tab browser atau launcher yang tidak dipakai & restart laptop untuk lihat RAM idle sebenarnya."
        Show-TopProcesses
    } else {
        Write-Ok "Target RAM ringan (<= 3 GB) TERCAPAI & siap dipakai kerja!"
    }
    Write-Host "======================================================================" -ForegroundColor Green
}

if ($env:WINOPT_AUTO -eq '1') {
    Show-Header
    Invoke-AllWorkSafeUltraLight
    return
}

if (-not (Test-IsAdmin) -and [Environment]::UserInteractive -and $env:WINOPT_SKIP_ELEVATE -ne '1') {
    Show-Header
    Write-Warn "Skrip berjalan tanpa hak Administrator. Untuk RAM idle <= 3 GB, wajib Mode Admin."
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
    Write-Host "  [1] MODE ULTRA-RINGAN AMAN KERJA (Target Idle <= 3 GB: Bersih + Low-RAM + UI + Trim)" -ForegroundColor Green
    Write-Host "  [2] Bersihkan Storage, Temp, Browser Cache, & Recycle Bin"
    Write-Host "  [3] Matikan Service, Widgets, Copilot, & Background Pemakan RAM/CPU"
    Write-Host "  [4] Percepat Tampilan UI (Matikan animasi berat, jaga font tetap tajam)"
    Write-Host "  [5] Hapus Bloatware Bawaan Windows (Office, Store, Foto, Kalkulator tetap aman)"
    Write-Host "  [6] Cek Kesehatan Disk & Perbaiki File Sistem (chkdsk + DISM + SFC)"
    Write-Host "  [7] Lihat 10 Proses Pemakan RAM/CPU Terbesar Saat Ini"
    Write-Host "  [8] Kelola & Matikan Startup Aplikasi yang Tidak Diperlukan"
    Write-Host "  [T] Trim RAM Sekarang (Kosongkan Working Set RAM instan)"
    Write-Host "  [R] Kembalikan Pengaturan Default Windows (Revert)"
    Write-Host "  [0] Keluar"
    Write-Host ""

    $choice = Read-Host " Masukkan pilihan [1]"
    if ([string]::IsNullOrWhiteSpace($choice)) { $choice = '1' }

    switch ($choice.ToUpper()) {
        '1' { Invoke-AllWorkSafeUltraLight }
        '2' { Invoke-StorageCleanup }
        '3' { Invoke-WorkSafeLowRamOptimization }
        '4' { Invoke-UiAndResponsivenessTweaks }
        '5' { Invoke-SafeBloatwareRemoval }
        '6' { Invoke-SystemHealthRepair }
        '7' { Show-TopProcesses }
        '8' { Invoke-StartupCleaner }
        'T' { Invoke-RamTrim }
        'R' { Invoke-RestoreDefaults }
        '0' { break mainLoop }
        default { Write-Warn "Pilihan tidak dikenal." }
    }
    Write-Host ""
    Read-Host "Tekan Enter untuk kembali ke menu" | Out-Null
}
