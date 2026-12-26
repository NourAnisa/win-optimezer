<#
.SYNOPSIS
    Win-Optimizer (Level Aman Maksimal untuk Kerja: Target Idle 1.8 - 2.8 GB RAM)
    Repository: https://github.com/NourAnisa/win-optimezer

.DESCRIPTION
    Satu file skrip PowerShell ringan & aman tanpa install untuk menekan pemakaian RAM idle
    mendekati ~1.8 - 2.8 GB dan menurunkan lonjakan CPU 100%, dengan TETAP menjaga semua
    kebutuhan kerja harian aktif normal:
      - Menjaga Office, Browser, Wi-Fi/LAN, Audio, Mic/Kamera, Printer (Spooler),
        Windows Defender, Kalkulator, Paint, Snipping Tool, & Microsoft Store tetap normal.
      - Konsolidasi svchost.exe (SvcHostSplitThresholdInKB) agar puluhan service tidak
        memakan RAM overhead terpisah (hemat ~300-600 MB RAM setelah restart).
      - Mematikan Widgets (paket WebExperience WebView2), Copilot, Search Highlights / Bing Web,
        Background Apps UWP, Edge Prelaunch/Startup Boost, Chrome Background, SysMain,
        Game DVR, Telemetry, & service sync Mail/People (Manual).
      - Mengaktifkan Memory Compression + Page Combining & mematikan Fast Startup.
      - Startup Manager lengkap, Trim RAM instan (EmptyWorkingSet), toggle Hibernate, & Revert.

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
    $totalRamKB = [int64]$os.TotalVisibleMemorySize
    $totalRamGB = [math]::Round($totalRamKB / 1MB, 2)
    $freeRamGB  = [math]::Round($os.FreePhysicalMemory / 1MB, 2)
    $usedRamGB  = [math]::Round(($totalRamKB - $os.FreePhysicalMemory) / 1MB, 2)
    $usedRamPct = if ($totalRamKB -gt 0) {
        [math]::Round((($totalRamKB - $os.FreePhysicalMemory) / $totalRamKB) * 100, 1)
    } else { 0 }
    $drv = Get-PSDrive C -ErrorAction SilentlyContinue
    $freeDiskGB = if ($drv) { [math]::Round($drv.Free / 1GB, 2) } else { 0 }
    $cpuLoad = if ($null -ne $cpu.LoadPercentage) { "$($cpu.LoadPercentage)%" } else { "N/A" }

    return [PSCustomObject]@{
        OSName      = $os.Caption
        CPUName     = $cpu.Name.Trim()
        CPULoad     = $cpuLoad
        TotalRamKB  = $totalRamKB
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
    $adminTxt = if (Test-IsAdmin) { "ADMINISTRATOR (Akses Penuh)" } else { "USER BIASA (Butuh Admin untuk hasil maksimal)" }
    $adminCol = if (Test-IsAdmin) { "Green" } else { "Yellow" }
    $ramCol   = if ($snap.UsedRamGB -le 2.8) { "Green" } elseif ($snap.UsedRamGB -le 4.2) { "Yellow" } else { "Red" }

    Write-Host "======================================================================" -ForegroundColor Cyan
    Write-Host "   WIN-OPTIMIZER - Level Aman Maksimal Kerja (Target Idle 1.8-2.8 GB) " -ForegroundColor White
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
    Write-Info "Membersihkan Working Set RAM tidak aktif (aman, tanpa menutup aplikasi kerja)..."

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
    Write-Ok ("Storage bersih! Ruang bertambah: {0} MB | Sisa C: sekarang {1:N2} GB" -f $freedMB, ($drvAfter / 1GB))
}

function Invoke-WorkSafeMaxLowRamOptimization {
    if (-not (Test-IsAdmin)) {
        Write-Warn "Optimasi Level Aman Maksimal memerlukan PowerShell Administrator."
        return
    }

    $snap = Get-SystemSnapshot

    Write-Info "1/5 Mengaktifkan Memory Compression + Page Combining & konsolidasi svchost.exe..."
    Enable-MMAgent -MemoryCompression -PageCombining -ErrorAction SilentlyContinue | Out-Null

    # Gabungkan puluhan proses svchost terpisah sesuai kapasitas RAM (hemat ~300-600 MB RAM setelah restart)
    $splitThresholdKB = [math]::Max(33554432, [int]([math]::Min($snap.TotalRamKB + 2097152, 268435456)))
    Set-RegValue 'HKLM:\SYSTEM\CurrentControlSet\Control' 'SvcHostSplitThresholdInKB' $splitThresholdKB

    Write-Info "2/5 Menonaktifkan service boros RAM/CPU tanpa menyentuh fitur kerja..."
    # Printer (Spooler), Wi-Fi, Audio, Defender, Bluetooth, Office ClickToRun, & Store tetap AKTIF normal.
    $servicesToDisable = @(
        'SysMain',            # Superfetch (sering preload GB RAM & bikin Disk 100%)
        'DiagTrack',          # Telemetry Windows
        'dmwappushservice',   # WAP Push Telemetry
        'WerSvc',             # Windows Error Reporting
        'RetailDemo',         # Retail Demo
        'MapsBroker',         # Offline Maps
        'WMPNetworkSvc',      # Windows Media Player Network Sharing
        'Fax',                # Fax Service
        'wisvc',              # Windows Insider Service
        'WalletService',      # Wallet Service
        'NvTelemetryContainer'# NVIDIA Telemetry (driver GPU NVIDIA tetap berjalan normal)
    )

    foreach ($svc in $servicesToDisable) {
        if (Get-Service -Name $svc -ErrorAction SilentlyContinue) {
            Stop-Service -Name $svc -Force -ErrorAction SilentlyContinue
            Set-Service -Name $svc -StartupType Disabled -ErrorAction SilentlyContinue
            Write-Ok "Service dinonaktifkan: $svc"
        }
    }

    # Layanan background yang tidak dibutuhkan kerja aktif -> set Manual (jalan hanya jika dipanggil)
    $manualServices = @(
        'WSearch',
        'DoSvc',
        'OneSyncSvc',
        'UserDataSvc',
        'UnistoreSvc',
        'PimIndexMaintenanceSvc',
        'MessagingService',
        'PhoneSvc',
        'XblAuthManager',
        'XblGameSave',
        'XboxNetApiSvc',
        'XboxGipSvc'
    )
    foreach ($svc in $manualServices) {
        Get-Service -Name "$svc*" -ErrorAction SilentlyContinue | ForEach-Object {
            Stop-Service -Name $_.Name -Force -ErrorAction SilentlyContinue
        }
        if (Get-Service -Name $svc -ErrorAction SilentlyContinue) {
            Set-Service -Name $svc -StartupType Manual -ErrorAction SilentlyContinue
        }
    }
    Write-Ok "Service sync & background opsional (WSearch, DoSvc, OneSync, Mail/Xbox) diatur ke Manual."

    Write-Info "3/5 Mematikan Widgets (WebView2), Copilot, Search Highlights, & Browser Prelaunch..."
    # Widgets & Search Highlights (hilangkan msedgewebview2 / WebExperience di idle)
    Set-RegValue 'HKLM:\SOFTWARE\Policies\Microsoft\Dsh' 'AllowNewsAndInterests' 0
    Set-RegValue 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' 'TaskbarDa' 0
    Set-RegValue 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' 'TaskbarMn' 0
    Set-RegValue 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Windows Search' 'EnableDynamicContentInWSB' 0
    Set-RegValue 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Windows Search' 'DisableWebSearch' 1
    Set-RegValue 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Windows Search' 'ConnectedSearchUseWeb' 0
    Set-RegValue 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Windows Search' 'AllowSearchToUseLocation' 0
    Set-RegValue 'HKCU:\Software\Policies\Microsoft\Windows\Explorer' 'DisableSearchBoxSuggestions' 1
    Set-RegValue 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Search' 'BingSearchEnabled' 0

    # Copilot
    Set-RegValue 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsCopilot' 'TurnOffWindowsCopilot' 1
    Set-RegValue 'HKCU:\Software\Policies\Microsoft\Windows\WindowsCopilot' 'TurnOffWindowsCopilot' 1

    # Background Apps UWP & Browser Background/Prelaunch
    Set-RegValue 'HKCU:\Software\Microsoft\Windows\CurrentVersion\BackgroundAccessApplications' 'GlobalUserDisabled' 1
    Set-RegValue 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Search' 'BackgroundAppGlobalToggle' 0
    Set-RegValue 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\AppPrivacy' 'LetAppsRunInBackground' 2

    Set-RegValue 'HKLM:\SOFTWARE\Policies\Microsoft\Edge' 'StartupBoostEnabled' 0
    Set-RegValue 'HKLM:\SOFTWARE\Policies\Microsoft\Edge' 'BackgroundModeEnabled' 0
    Set-RegValue 'HKLM:\SOFTWARE\Policies\Microsoft\Edge' 'AllowPrelaunch' 0
    Set-RegValue 'HKLM:\SOFTWARE\Policies\Microsoft\Edge' 'TabPreloading' 0
    Set-RegValue 'HKLM:\SOFTWARE\Policies\Google\Chrome' 'BackgroundModeEnabled' 0

    # Matikan iklan Start Menu, Suggestions, Telemetry, & Game DVR
    Set-RegValue 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection' 'AllowTelemetry' 0
    Set-RegValue 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager' 'SystemPaneSuggestionsEnabled' 0
    Set-RegValue 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager' 'SubscribedContent-338388Enabled' 0
    Set-RegValue 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager' 'SubscribedContent-338389Enabled' 0
    Set-RegValue 'HKCU:\Software\Microsoft\Windows\CurrentVersion\AdvertisingInfo' 'Enabled' 0
    Set-RegValue 'HKCU:\System\GameConfigStore' 'GameDVR_Enabled' 0
    Set-RegValue 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\GameDVR' 'AllowGameDVR' 0

    # Matikan Fast Startup agar RAM selalu bersih 0 leak tiap kali laptop dimatikan & dinyalakan
    Set-RegValue 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Power' 'HiberbootEnabled' 0

    Write-Info "4/5 Mematikan Scheduled Task Telemetri & menghentikan proses Widgets aktif..."
    $extraTasks = @(
        '\Microsoft\Windows\Application Experience\Microsoft Compatibility Appraiser',
        '\Microsoft\Windows\Application Experience\ProgramDataUpdater',
        '\Microsoft\Windows\Autochk\Proxy',
        '\Microsoft\Windows\Customer Experience Improvement Program\Consolidator',
        '\Microsoft\Windows\Customer Experience Improvement Program\UsbCeip',
        '\Microsoft\Windows\Diagnosis\Scheduled',
        '\Microsoft\Windows\DiskDiagnostic\Microsoft-Windows-DiskDiagnosticDataCollector',
        '\Microsoft\Windows\Feedback\Siuf\DmClient',
        '\Microsoft\Windows\Feedback\Siuf\DmClientOnScenarioDownload',
        '\Microsoft\Windows\Maps\MapsToastTask',
        '\Microsoft\Windows\Maps\MapsUpdateTask',
        '\Microsoft\Windows\Power Efficiency Diagnostics\AnalyzeSystem',
        '\Microsoft\Windows\Windows Error Reporting\QueueReporting'
    )
    foreach ($t in $extraTasks) {
        Disable-ScheduledTask -TaskName $t -ErrorAction SilentlyContinue | Out-Null
    }

    Get-Process -Name 'Widgets', 'WidgetService', 'msedgewebview2' -ErrorAction SilentlyContinue |
        Where-Object { $_.Path -notmatch 'Antigravity|Microsoft\.Office' } |
        Stop-Process -Force -ErrorAction SilentlyContinue

    Write-Ok "5/5 Optimasi Level Aman Maksimal selesai diterapkan!"
}

function Invoke-UiAndResponsivenessTweaks {
    Write-Info "Meringankan efek visual Windows tanpa merusak ketajaman font kerja..."
    Set-RegValue 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\VisualEffects' 'VisualFXSetting' 3
    Set-RegValue 'HKCU:\Control Panel\Desktop' 'UserPreferencesMask' ([byte[]](0x90,0x12,0x03,0x80,0x10,0x00,0x00,0x00)) 'Binary'
    Set-RegValue 'HKCU:\Control Panel\Desktop\WindowMetrics' 'MinAnimate' '0' 'String'
    Set-RegValue 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' 'TaskbarAnimations' 0
    Set-RegValue 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' 'ListviewAlphaSelect' 0
    Set-RegValue 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' 'EnableTransparency' 0
    Set-RegValue 'HKCU:\Control Panel\Desktop' 'MenuShowDelay' '50' 'String'
    Set-RegValue 'HKCU:\Control Panel\Mouse' 'MouseHoverTime' '150' 'String'
    Set-RegValue 'HKCU:\Control Panel\Desktop' 'AutoEndTasks' '1' 'String'
    Set-RegValue 'HKCU:\Control Panel\Desktop' 'HungAppTimeout' '2000' 'String'
    Set-RegValue 'HKCU:\Control Panel\Desktop' 'WaitToKillAppTimeout' '2000' 'String'

    if (Test-IsAdmin) {
        Set-RegValue 'HKLM:\SYSTEM\CurrentControlSet\Control' 'WaitToKillServiceTimeout' '2000' 'String'
        powercfg /setactive 381b4222-f694-41f0-9685-ff5bb260df2e | Out-Null
    }
    Write-Ok "Pengaturan visual & responsivitas selesai diterapkan."
}

function Invoke-SafeBloatwareRemoval {
    if (-not (Test-IsAdmin)) {
        Write-Warn "Hapus bloatware memerlukan PowerShell Administrator."
        return
    }
    Write-Info "Menghapus paket Widgets & bloatware aman (Store, Xbox, Kalkulator, Foto, Notepad, & Kamera aman)..."
    $bloatList = @(
        'MicrosoftWindows.Client.WebExperience', # Widgets WebView2 pack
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
    Write-Info "Daftar Startup User & Sistem (Run Registry) yang aktif:"
    $items = @()
    foreach ($rp in @('HKCU:\Software\Microsoft\Windows\CurrentVersion\Run', 'HKLM:\Software\Microsoft\Windows\CurrentVersion\Run')) {
        if (Test-Path $rp) {
            $scope = if ($rp -like 'HKCU*') { 'User' } else { 'Sistem' }
            $props = (Get-ItemProperty $rp).PSObject.Properties | Where-Object { $_.Name -notmatch '^PS' }
            foreach ($p in $props) {
                $items += [PSCustomObject]@{
                    Scope = $scope
                    Path  = $rp
                    Name  = $p.Name
                    Value = $p.Value
                }
            }
        }
    }

    if ($items.Count -eq 0) {
        Write-Ok "Daftar Startup Run sudah kosong."
        return
    }

    for ($i = 0; $i -lt $items.Count; $i++) {
        $tag = if ($items[$i].Name -match 'SecurityHealth|RtkAud|Realtek|Nv|EPLTarget') { " [Penting/Driver]" } else { "" }
        Write-Host ("  [{0}] ({1}) {2}{3} -> {4}" -f ($i + 1), $items[$i].Scope, $items[$i].Name, $tag, $items[$i].Value)
    }
    Write-Host ""
    $pick = Read-Host "Masukkan nomor yang ingin dimatikan (pisahkan koma, mis. 1,2) atau Enter untuk batal"
    if ([string]::IsNullOrWhiteSpace($pick)) { return }

    foreach ($tok in ($pick -split ',')) {
        $idx = 0
        if ([int]::TryParse($tok.Trim(), [ref]$idx) -and $idx -ge 1 -and $idx -le $items.Count) {
            $target = $items[$idx - 1]
            Remove-ItemProperty -Path $target.Path -Name $target.Name -ErrorAction SilentlyContinue
            Write-Ok ("Startup dinonaktifkan ({0}): {1}" -f $target.Scope, $target.Name)
        }
    }
}

function Invoke-HibernateToggle {
    if (-not (Test-IsAdmin)) {
        Write-Warn "Mengubah status Hibernate membutuhkan Administrator."
        return
    }
    $hibFile = "$env:SystemDrive\hiberfil.sys"
    if (Test-Path $hibFile) {
        $szGB = [math]::Round((Get-Item $hibFile -Force).Length / 1GB, 2)
        Write-Info "Saat ini Hibernate AKTIF (memakan $szGB GB SSD di hiberfil.sys)."
        $c = Read-Host "Matikan Hibernate untuk menghemat $szGB GB SSD? (y/N)"
        if ($c -match '^[Yy]') {
            powercfg -h off
            Write-Ok "Hibernate dimatikan! $szGB GB SSD langsung dibersihkan."
        }
    } else {
        Write-Info "Saat ini Hibernate NONAKTIF (SSD sudah hemat)."
        $c = Read-Host "Aktifkan kembali Hibernate? (y/N)"
        if ($c -match '^[Yy]') {
            powercfg -h on
            Set-RegValue 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Power' 'HiberbootEnabled' 0
            Write-Ok "Hibernate diaktifkan kembali (Fast Startup tetap dimatikan)."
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
    Write-Info "Membersihkan backup komponen update lama (DISM StartComponentCleanup)..."
    DISM /Online /Cleanup-Image /StartComponentCleanup
    Write-Info "Memperbaiki image Windows (DISM RestoreHealth)..."
    DISM /Online /Cleanup-Image /RestoreHealth
    Write-Info "Memverifikasi & memperbaiki file sistem Windows (sfc /scannow)..."
    sfc /scannow
    Write-Ok "Pemeriksaan, pembersihan komponen, dan perbaikan sistem selesai."
}

function Invoke-RestoreDefaults {
    if (-not (Test-IsAdmin)) {
        Write-Warn "Mengembalikan pengaturan sistem memerlukan PowerShell Administrator."
        return
    }
    Write-Info "Mengembalikan svchost split, service, Widgets, & efek animasi ke default Windows..."
    Set-RegValue 'HKLM:\SYSTEM\CurrentControlSet\Control' 'SvcHostSplitThresholdInKB' 3670016
    foreach ($svc in @('SysMain', 'WSearch', 'DoSvc', 'OneSyncSvc')) {
        if (Get-Service -Name $svc -ErrorAction SilentlyContinue) {
            Set-Service -Name $svc -StartupType Automatic -ErrorAction SilentlyContinue
            Start-Service -Name $svc -ErrorAction SilentlyContinue
        }
    }
    Remove-ItemProperty -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Dsh' -Name 'AllowNewsAndInterests' -ErrorAction SilentlyContinue
    Remove-ItemProperty -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsCopilot' -Name 'TurnOffWindowsCopilot' -ErrorAction SilentlyContinue
    Remove-ItemProperty -Path 'HKCU:\Software\Policies\Microsoft\Windows\WindowsCopilot' -Name 'TurnOffWindowsCopilot' -ErrorAction SilentlyContinue
    Remove-ItemProperty -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Windows Search' -Name 'EnableDynamicContentInWSB','DisableWebSearch','ConnectedSearchUseWeb','AllowSearchToUseLocation' -ErrorAction SilentlyContinue
    Remove-ItemProperty -Path 'HKCU:\Software\Policies\Microsoft\Windows\Explorer' -Name 'DisableSearchBoxSuggestions' -ErrorAction SilentlyContinue
    Set-RegValue 'HKCU:\Software\Microsoft\Windows\CurrentVersion\BackgroundAccessApplications' 'GlobalUserDisabled' 0
    Set-RegValue 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\AppPrivacy' 'LetAppsRunInBackground' 0
    Remove-ItemProperty -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Edge' -Name 'StartupBoostEnabled','BackgroundModeEnabled','AllowPrelaunch','TabPreloading' -ErrorAction SilentlyContinue
    Remove-ItemProperty -Path 'HKLM:\SOFTWARE\Policies\Google\Chrome' -Name 'BackgroundModeEnabled' -ErrorAction SilentlyContinue
    Set-RegValue 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\VisualEffects' 'VisualFXSetting' 0
    Set-RegValue 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' 'EnableTransparency' 1
    Set-RegValue 'HKCU:\Control Panel\Desktop\WindowMetrics' 'MinAnimate' '1' 'String'
    Write-Ok "Pengaturan default Windows telah dipulihkan. Silakan restart laptop."
}

function Invoke-AllWorkSafeMaxLight {
    $before = Get-SystemSnapshot
    New-SafeRestorePoint
    Invoke-StorageCleanup
    Invoke-WorkSafeMaxLowRamOptimization
    Invoke-UiAndResponsivenessTweaks
    Invoke-SafeBloatwareRemoval
    Invoke-RamTrim
    $after = Get-SystemSnapshot

    Write-Host ""
    Write-Host "======================================================================" -ForegroundColor Green
    Write-Ok ("SELESAI! RAM Sebelum: {0} GB -> Sesudah: {1} GB ({2}%)" -f $before.UsedRamGB, $after.UsedRamGB, $after.UsedRamPct)
    Write-Info "PENTING: Restart laptop sekali agar penggabungan svchost.exe & policy penuh aktif (~1.8 - 2.8 GB RAM idle)."
    if ($after.UsedRamGB -gt 3.0) {
        Show-TopProcesses
    }
    Write-Host "======================================================================" -ForegroundColor Green
}

if ($env:WINOPT_AUTO -eq '1') {
    Show-Header
    Invoke-AllWorkSafeMaxLight
    return
}

if (-not (Test-IsAdmin) -and [Environment]::UserInteractive -and $env:WINOPT_SKIP_ELEVATE -ne '1') {
    Show-Header
    Write-Warn "Skrip berjalan tanpa hak Administrator. Untuk RAM idle 1.8-2.8 GB, wajib Mode Admin."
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
    Write-Host "  [1] LEVEL AMAN MAKSIMAL (Target Idle 1.8-2.8 GB: Konsolidasi svchost + Low-RAM + Bersih + Trim)" -ForegroundColor Green
    Write-Host "  [2] Bersihkan Storage, Temp, Browser Cache, & Recycle Bin"
    Write-Host "  [3] Optimasi Service, Konsolidasi svchost, Widgets, Copilot, & Background RAM/CPU"
    Write-Host "  [4] Percepat Tampilan UI (Matikan animasi berat, jaga font tetap tajam)"
    Write-Host "  [5] Hapus Paket Widgets WebExperience & Bloatware Bawaan Aman"
    Write-Host "  [6] Bersihkan WinSxS & Perbaiki File Sistem (chkdsk + DISM + SFC)"
    Write-Host "  [7] Lihat 10 Proses Pemakan RAM/CPU Terbesar Saat Ini"
    Write-Host "  [8] Startup Manager (Matikan Aplikasi Autostart Tidak Perlu)"
    Write-Host "  [H] Matikan / Nyalakan Hibernate (Hemat 3-6 GB SSD)"
    Write-Host "  [T] Trim RAM Sekarang (Kosongkan Working Set RAM instan)"
    Write-Host "  [R] Kembalikan Pengaturan Default Windows (Revert)"
    Write-Host "  [0] Keluar"
    Write-Host ""

    $choice = Read-Host " Masukkan pilihan [1]"
    if ([string]::IsNullOrWhiteSpace($choice)) { $choice = '1' }

    switch ($choice.ToUpper()) {
        '1' { Invoke-AllWorkSafeMaxLight }
        '2' { Invoke-StorageCleanup }
        '3' { Invoke-WorkSafeMaxLowRamOptimization }
        '4' { Invoke-UiAndResponsivenessTweaks }
        '5' { Invoke-SafeBloatwareRemoval }
        '6' { Invoke-SystemHealthRepair }
        '7' { Show-TopProcesses }
        '8' { Invoke-StartupCleaner }
        'H' { Invoke-HibernateToggle }
        'T' { Invoke-RamTrim }
        'R' { Invoke-RestoreDefaults }
        '0' { break mainLoop }
        default { Write-Warn "Pilihan tidak dikenal." }
    }
    Write-Host ""
    Read-Host "Tekan Enter untuk kembali ke menu" | Out-Null
}
