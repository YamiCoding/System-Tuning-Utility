# =====================================================================
# SCRIPT SELF-ELEVATION (RUN AS ADMINISTRATOR)
# =====================================================================
if (!([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]"Administrator")) {
    Start-Process PowerShell.exe -ArgumentList ("-NoProfile -ExecutionPolicy Bypass -File `"{0}`"" -f $PSCommandPath) -Verb RunAs
    Exit
}

$Host.UI.RawUI.WindowTitle = "System Tuning Utility by BreakerGx (Administrator)"
$Host.UI.RawUI.BackgroundColor = "Black"
$Host.PrivateData.ProgressBackgroundColor = "Black"
$Host.PrivateData.ProgressForegroundColor = "White"


# =====================================================================
# NATIVE REGISTRY HELPERS (FASTER THAN SPAWNING CMD FOR EVERY KEY)
# =====================================================================
function Set-RegDwordNative {
    param([string]$Path, [string]$Name, [long]$Value)
    try {
        if (!(Test-Path $Path)) { New-Item -Path $Path -Force -ErrorAction Stop | Out-Null }
        Set-ItemProperty -Path $Path -Name $Name -Value $Value -Type DWord -Force -ErrorAction Stop
    } catch {}
}

function Remove-RegValueNative {
    param([string]$Path, [string]$Name)
    try {
        if (Test-Path $Path) {
            Remove-ItemProperty -Path $Path -Name $Name -Force -ErrorAction SilentlyContinue
        }
    } catch {}
}

# =====================================================================
# NEW STANDALONE TWEAKS (28 - 30)
# =====================================================================
function Invoke-GameBarAndDvrTweaks {
    param([int]$Option, [switch]$Silent)
    if (-not $Silent) { Clear-Host }
    $gameConfig = "HKCU:\System\GameConfigStore"
    $dvrPath    = "HKCU:\Software\Microsoft\Windows\CurrentVersion\GameDVR"
    $appCapt    = "HKCU:\Software\Microsoft\Windows\CurrentVersion\AppCapture"

    if ($Option -eq 1) {
        Write-Host "Disabling Game Bar & GameDVR Background Capture..." -ForegroundColor Cyan
        Set-RegDwordNative -Path $gameConfig -Name "GameDVR_Enabled" -Value 0
        Set-RegDwordNative -Path $gameConfig -Name "GameDVR_FSEBehaviorMode" -Value 2
        Set-RegDwordNative -Path $dvrPath -Name "AppCaptureEnabled" -Value 0
        Set-RegDwordNative -Path $appCapt -Name "IsEnabled" -Value 0
        Write-Host " -> Game Bar & GameDVR capture overhead disabled." -ForegroundColor Green
    } else {
        Write-Host "Restoring Game Bar & GameDVR Defaults..." -ForegroundColor Yellow
        Set-RegDwordNative -Path $gameConfig -Name "GameDVR_Enabled" -Value 1
        Remove-RegValueNative -Path $gameConfig -Name "GameDVR_FSEBehaviorMode"
        Set-RegDwordNative -Path $dvrPath -Name "AppCaptureEnabled" -Value 1
        Set-RegDwordNative -Path $appCapt -Name "IsEnabled" -Value 1
        Write-Host " -> Defaults restored." -ForegroundColor Green
    }
    if (-not $Silent) { Pause }
}

function Invoke-NetworkSchedulingTweaks {
    param([int]$Option, [switch]$Silent)
    if (-not $Silent) { Clear-Host }
    $mmPath = "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile"
    if ($Option -eq 1) {
        Write-Host "Applying Low-Latency Network & Multimedia Scheduling..." -ForegroundColor Cyan
        Set-RegDwordNative -Path $mmPath -Name "NetworkThrottlingIndex" -Value 4294967295
        Set-RegDwordNative -Path $mmPath -Name "SystemResponsiveness" -Value 0
        Write-Host " -> Network throttling disabled (0xFFFFFFFF) & SystemResponsiveness set to 0." -ForegroundColor Green
    } else {
        Write-Host "Restoring Default Network & Multimedia Scheduling..." -ForegroundColor Yellow
        Set-RegDwordNative -Path $mmPath -Name "NetworkThrottlingIndex" -Value 10
        Set-RegDwordNative -Path $mmPath -Name "SystemResponsiveness" -Value 20
        Write-Host " -> Defaults restored." -ForegroundColor Green
    }
    if (-not $Silent) { Pause }
}

function Invoke-TuningBackupSnapshot {
    Clear-Host
    Write-Host "Exporting Registry Tuning Backup Snapshot..." -ForegroundColor Cyan
    $backupDir = Join-Path $env:USERPROFILE "Desktop\BreakerGx-Tuning-Backup"
    if (!(Test-Path $backupDir)) { New-Item -Path $backupDir -ItemType Directory -Force | Out-Null }
    $stamp = Get-Date -Format "yyyy-MM-dd_HH-mm"
    $outFile = Join-Path $backupDir "TuningBackup_$stamp.reg"
    cmd /c "reg export `"HKCU\Control Panel\Mouse`" `"$outFile.mouse.reg`" /y >nul 2>&1"
    cmd /c "reg export `"HKLM\SYSTEM\CurrentControlSet\Control\PriorityControl`" `"$outFile.prio.reg`" /y >nul 2>&1"
    cmd /c "reg export `"HKLM\SYSTEM\CurrentControlSet\Control\GraphicsDrivers`" `"$outFile.gfx.reg`" /y >nul 2>&1"
    Write-Host " -> Backup files saved to: $backupDir" -ForegroundColor Green
    Pause
}

# =====================================================================
# INDIVIDUAL MODULE FUNCTIONS
# =====================================================================

function Invoke-MsiMode {
    param([int]$State, [switch]$Silent)
    if (-not $Silent) { Clear-Host }
    Write-Host "Configuring GPU MSI Mode..." -ForegroundColor Cyan
    $gpuDevices = Get-PnpDevice -Class Display -ErrorAction SilentlyContinue
    foreach ($gpu in $gpuDevices) {
        $instanceID = $gpu.InstanceId
        $msiPath = "HKLM\SYSTEM\CurrentControlSet\Enum\$instanceID\Device Parameters\Interrupt Management\MessageSignaledInterruptProperties"
        reg add "$msiPath" /v "MSISupported" /t REG_DWORD /d "$State" /f | Out-Null
    }

    if (-not $Silent) {
        Write-Host "`nCurrent GPU MSI Configuration:" -ForegroundColor Cyan
        foreach ($gpu in $gpuDevices) {
            $instanceID = $gpu.InstanceId
            $regPath = "Registry::HKLM\SYSTEM\CurrentControlSet\Enum\$instanceID\Device Parameters\Interrupt Management\MessageSignaledInterruptProperties"
            try {
                $msiSupported = Get-ItemProperty -Path $regPath -Name "MSISupported" -ErrorAction Stop
                Write-Output "$instanceID"
                Write-Output "MSISupported: $($msiSupported.MSISupported)"
            } catch {
                Write-Output "$instanceID"
                Write-Output "MSISupported: Not found or error accessing registry."
            }
        }
        Write-Host "`nDone." -ForegroundColor Green
        Pause
    }
}

function Invoke-MpoOptimizations {
    param([bool]$Enable, [switch]$Silent)
    if (-not $Silent) { Clear-Host }
    if ($Enable) {
        Write-Host "Enabling MPO & Windowed Optimizations..." -ForegroundColor Cyan
        cmd /c "reg delete `"HKLM\SOFTWARE\Microsoft\Windows\Dwm`" /v `"OverlayTestMode`" /f >nul 2>&1"
        reg add "HKCU\Software\Microsoft\DirectX\UserGpuPreferences" /v "DirectXUserGlobalSettings" /t REG_SZ /d "VRROptimizeEnable=0;SwapEffectUpgradeEnable=1;" /f | Out-Null
    } else {
        Write-Host "Disabling MPO & Windowed Optimizations..." -ForegroundColor Yellow
        reg add "HKLM\SOFTWARE\Microsoft\Windows\Dwm" /v "OverlayTestMode" /t REG_DWORD /d "5" /f | Out-Null
        reg add "HKCU\Software\Microsoft\DirectX\UserGpuPreferences" /v "DirectXUserGlobalSettings" /t REG_SZ /d "VRROptimizeEnable=0;SwapEffectUpgradeEnable=0;" /f | Out-Null
    }
    if (-not $Silent) { Write-Host "Done." -ForegroundColor Green; Pause }
}

function Invoke-FlipQueue {
    param([int]$Option, [switch]$Silent)
    if (-not $Silent) { Clear-Host }
    if ($Option -eq 1) {
        Write-Host "Enabling Hardware Composed Independent Flip..." -ForegroundColor Cyan
        cmd /c "reg add `"HKLM\SYSTEM\CurrentControlSet\Control\GraphicsDrivers\Scheduler`" /v `"ForceFlipTrueImmediateMode`" /t REG_DWORD /d `"1`" /f >nul 2>&1"
    } else {
        Write-Host "Resetting to Hardware Independent Flip (Default)..." -ForegroundColor Yellow
        cmd /c "reg delete `"HKLM\SYSTEM\CurrentControlSet\Control\GraphicsDrivers\Scheduler`" /f >nul 2>&1"
    }
    if (-not $Silent) { Write-Host "Done." -ForegroundColor Green; Pause }
}

function Invoke-DevicePowerSavings {
    param([bool]$DisableSavings, [switch]$Silent)
    if (-not $Silent) { Clear-Host }
    $classes = @("ACPI", "HID", "PCI", "USB")

    if ($DisableSavings) {
        Write-Host "Disabling Device Power Savings & Wake (USB/PCI/HID/ACPI)..." -ForegroundColor Cyan
        Get-CimInstance -Namespace root\wmi -ClassName MSPower_DeviceEnable -ErrorAction SilentlyContinue | ForEach-Object {
            Set-CimInstance -InputObject $_ -Property @{Enable = $false} -ErrorAction SilentlyContinue
        }
        Get-CimInstance -Namespace root\wmi -ClassName MSPower_DeviceWakeEnable -ErrorAction SilentlyContinue | ForEach-Object {
            Set-CimInstance -InputObject $_ -Property @{Enable = $false} -ErrorAction SilentlyContinue
        }

        foreach ($target in $classes) {
            $deviceParamKeys = Get-ChildItem -Path "HKLM:\SYSTEM\CurrentControlSet\Enum\$target" -Recurse -ErrorAction SilentlyContinue | Where-Object { $_.PSChildName -eq "Device Parameters" }
            foreach ($key in $deviceParamKeys) {
                $regPath = $key.Name
                cmd /c "reg add `"$regPath`" /v `"EnhancedPowerManagementEnabled`" /t REG_DWORD /d `"0`" /f >nul 2>&1"
                cmd /c "reg add `"$regPath`" /v `"SelectiveSuspendEnabled`" /t REG_BINARY /d `"00`" /f >nul 2>&1"
                cmd /c "reg add `"$regPath`" /v `"SelectiveSuspendOn`" /t REG_DWORD /d `"0`" /f >nul 2>&1"
                cmd /c "reg add `"$regPath`" /v `"WaitWakeEnabled`" /t REG_DWORD /d `"0`" /f >nul 2>&1"
            }
            $wdfKeys = Get-ChildItem -Path "HKLM:\SYSTEM\CurrentControlSet\Enum\$target" -Recurse -ErrorAction SilentlyContinue | Where-Object { $_.PSChildName -eq "WDF" }
            foreach ($key in $wdfKeys) {
                $regPath = $key.Name
                cmd /c "reg add `"$regPath`" /v `"IdleInWorkingState`" /t REG_DWORD /d `"0`" /f >nul 2>&1"
            }
        }
    } else {
        Write-Host "Restoring default Device Power Savings..." -ForegroundColor Yellow
        foreach ($target in $classes) {
            $deviceParamKeys = Get-ChildItem -Path "HKLM:\SYSTEM\CurrentControlSet\Enum\$target" -Recurse -ErrorAction SilentlyContinue | Where-Object { $_.PSChildName -eq "Device Parameters" }
            foreach ($key in $deviceParamKeys) {
                $regPath = $key.Name
                cmd /c "reg delete `"$regPath`" /v `"EnhancedPowerManagementEnabled`" /f >nul 2>&1"
                cmd /c "reg delete `"$regPath`" /v `"SelectiveSuspendEnabled`" /f >nul 2>&1"
                cmd /c "reg delete `"$regPath`" /v `"SelectiveSuspendOn`" /f >nul 2>&1"
                cmd /c "reg delete `"$regPath`" /v `"WaitWakeEnabled`" /f >nul 2>&1"
            }
            $wdfKeys = Get-ChildItem -Path "HKLM:\SYSTEM\CurrentControlSet\Enum\$target" -Recurse -ErrorAction SilentlyContinue | Where-Object { $_.PSChildName -eq "WDF" }
            foreach ($key in $wdfKeys) {
                $regPath = $key.Name
                cmd /c "reg delete `"$regPath`" /v `"IdleInWorkingState`" /f >nul 2>&1"
            }
        }
    }
    if (-not $Silent) { Write-Host "Done." -ForegroundColor Green; Pause }
}

function Invoke-NetworkPowerSavings {
    param([bool]$DisableSavings, [switch]$Silent)
    if (-not $Silent) { Clear-Host }
    $basePath = "HKLM:\SYSTEM\CurrentControlSet\Control\Class\{4d36e972-e325-11ce-bfc1-08002be10318}"
    $adapterKeys = Get-ChildItem -Path $basePath -ErrorAction SilentlyContinue

    if ($DisableSavings) {
        Write-Host "Disabling Physical Network Adapter Power Savings..." -ForegroundColor Cyan
        foreach ($key in $adapterKeys) {
            if ($key.PSChildName -match '^\d{4}$') {
                $props = Get-ItemProperty -Path $key.PSPath -ErrorAction SilentlyContinue
                if ($props.DriverDesc -match "Xbox|Teredo|Virtual|WAN Miniport|Loopback|TAP|WireGuard|Tailscale") {
                    continue
                }
                $regPath = $key.Name
                cmd /c "reg add `"$regPath`" /v `"PnPCapabilities`" /t REG_DWORD /d `"24`" /f >nul 2>&1"
                cmd /c "reg add `"$regPath`" /v `"AdvancedEEE`" /t REG_SZ /d `"0`" /f >nul 2>&1"
                cmd /c "reg add `"$regPath`" /v `"*EEE`" /t REG_SZ /d `"0`" /f >nul 2>&1"
                cmd /c "reg add `"$regPath`" /v `"EEELinkAdvertisement`" /t REG_SZ /d `"0`" /f >nul 2>&1"
                cmd /c "reg add `"$regPath`" /v `"SipsEnabled`" /t REG_SZ /d `"0`" /f >nul 2>&1"
                cmd /c "reg add `"$regPath`" /v `"ULPMode`" /t REG_SZ /d `"0`" /f >nul 2>&1"
                cmd /c "reg add `"$regPath`" /v `"GigaLite`" /t REG_SZ /d `"0`" /f >nul 2>&1"
                cmd /c "reg add `"$regPath`" /v `"EnableGreenEthernet`" /t REG_SZ /d `"0`" /f >nul 2>&1"
                cmd /c "reg add `"$regPath`" /v `"PowerSavingMode`" /t REG_SZ /d `"0`" /f >nul 2>&1"
                cmd /c "reg add `"$regPath`" /v `"S5WakeOnLan`" /t REG_SZ /d `"0`" /f >nul 2>&1"
                cmd /c "reg add `"$regPath`" /v `"*WakeOnMagicPacket`" /t REG_SZ /d `"0`" /f >nul 2>&1"
                cmd /c "reg add `"$regPath`" /v `"*ModernStandbyWoLMagicPacket`" /t REG_SZ /d `"0`" /f >nul 2>&1"
                cmd /c "reg add `"$regPath`" /v `"WakeOnLink`" /t REG_SZ /d `"0`" /f >nul 2>&1"
            }
        }
    } else {
        Write-Host "Restoring Network Adapter Power Savings Defaults..." -ForegroundColor Yellow
        foreach ($key in $adapterKeys) {
            if ($key.PSChildName -match '^\d{4}$') {
                $regPath = $key.Name
                cmd /c "reg delete `"$regPath`" /v `"PnPCapabilities`" /f >nul 2>&1"
                cmd /c "reg delete `"$regPath`" /v `"AdvancedEEE`" /f >nul 2>&1"
                cmd /c "reg delete `"$regPath`" /v `"*EEE`" /f >nul 2>&1"
                cmd /c "reg delete `"$regPath`" /v `"EEELinkAdvertisement`" /f >nul 2>&1"
                cmd /c "reg delete `"$regPath`" /v `"SipsEnabled`" /f >nul 2>&1"
                cmd /c "reg delete `"$regPath`" /v `"ULPMode`" /f >nul 2>&1"
                cmd /c "reg delete `"$regPath`" /v `"GigaLite`" /f >nul 2>&1"
                cmd /c "reg delete `"$regPath`" /v `"EnableGreenEthernet`" /f >nul 2>&1"
                cmd /c "reg delete `"$regPath`" /v `"PowerSavingMode`" /f >nul 2>&1"
                cmd /c "reg delete `"$regPath`" /v `"S5WakeOnLan`" /f >nul 2>&1"
                cmd /c "reg delete `"$regPath`" /v `"*WakeOnMagicPacket`" /f >nul 2>&1"
                cmd /c "reg delete `"$regPath`" /v `"*ModernStandbyWoLMagicPacket`" /f >nul 2>&1"
                cmd /c "reg delete `"$regPath`" /v `"*WakeOnPattern`" /f >nul 2>&1"
                cmd /c "reg delete `"$regPath`" /v `"WakeOnLink`" /f >nul 2>&1"
            }
        }
    }
    if (-not $Silent) { Write-Host "Done." -ForegroundColor Green; Pause }
}

function Invoke-PowerPlanConfig {
    param([int]$Option, [switch]$Silent)
    if (-not $Silent) { Clear-Host }
    $planGuid = "99999999-9999-9999-9999-999999999999"

    if ($Option -eq 1) {
        Write-Host "Configuring Ultimate Power Scheme & Throttling Off..." -ForegroundColor Cyan
        cmd /c "powercfg /duplicatescheme e9a42b02-d5df-448d-aa00-03f14749eb61 $planGuid >nul 2>&1"
        cmd /c "powercfg /SETACTIVE $planGuid >nul 2>&1"

        $output = powercfg /L
        $powerPlans = @()
        foreach ($line in $output) {
            if ($line -match ':' -and !$line.Contains($planGuid)) {
                $parse = $line -split ':'
                $index = $parse[1].Trim().IndexOf('(')
                if ($index -gt 0) {
                    $powerPlans += $parse[1].Trim().Substring(0, $index).Trim()
                }
            }
        }
        foreach ($plan in $powerPlans) {
            cmd /c "powercfg /delete $plan 2>nul" | Out-Null
        }

        powercfg /hibernate off
        cmd /c "reg add `"HKLM\SYSTEM\CurrentControlSet\Control\Power`" /v `"HibernateEnabled`" /t REG_DWORD /d `"0`" /f >nul 2>&1"
        cmd /c "reg add `"HKLM\SYSTEM\CurrentControlSet\Control\Power`" /v `"HibernateEnabledDefault`" /t REG_DWORD /d `"0`" /f >nul 2>&1"
        cmd /c "reg add `"HKLM\Software\Microsoft\Windows\CurrentVersion\Explorer\FlyoutMenuSettings`" /v `"ShowLockOption`" /t REG_DWORD /d `"0`" /f >nul 2>&1"
        cmd /c "reg add `"HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\FlyoutMenuSettings`" /v `"ShowSleepOption`" /t REG_DWORD /d `"0`" /f >nul 2>&1"
        cmd /c "reg add `"HKLM\SYSTEM\CurrentControlSet\Control\Session Manager\Power`" /v `"HiberbootEnabled`" /t REG_DWORD /d `"0`" /f >nul 2>&1"
        cmd /c "reg add `"HKLM\SYSTEM\CurrentControlSet\Control\Power\PowerThrottling`" /v `"PowerThrottlingOff`" /t REG_DWORD /d `"1`" /f >nul 2>&1"

        $powerSettings = @(
            @("0012ee47-9041-4b5d-9b77-535fba8b1442", "6738e2c4-e8a5-4a42-b16a-e040e769756e", "0x00000000"),
            @("0d7dbae2-4294-402a-ba8e-26777e8488cd", "309dce9b-bef4-4119-9921-a851fb12f0f4", "001"),
            @("19cbb8fa-5279-450e-9fac-8a3d5fedd0c1", "12bbebe6-58d6-4636-95bb-3217ef867c1a", "000"),
            @("238c9fa8-0aad-41ed-83f4-97be242c8f20", "29f6c1db-86da-48c5-9fdb-f2b67b1f44da", "0x00000000"),
            @("238c9fa8-0aad-41ed-83f4-97be242c8f20", "94ac6d29-73ce-41a6-809f-6363ba21b47e", "000"),
            @("238c9fa8-0aad-41ed-83f4-97be242c8f20", "9d7815a6-7ee4-497e-8888-515a05f02364", "0x00000000"),
            @("238c9fa8-0aad-41ed-83f4-97be242c8f20", "bd3b718a-0680-4d9d-8ab2-e1d2b4ac806d", "000"),
            @("2a737441-1930-4402-8d77-b2bebba308a3", "0853a681-27c8-4100-a2fd-82013e970683", "0x00000000"),
            @("2a737441-1930-4402-8d77-b2bebba308a3", "48e6b7a6-50f5-4782-a5d4-53bb8f07e226", "000"),
            @("2a737441-1930-4402-8d77-b2bebba308a3", "d4e98f31-5ffe-4ce1-be31-1b38b384c009", "000"),
            @("4f971e89-eebd-4455-a8de-9e59040e7347", "a7066653-8d6c-40a8-910e-a1f54b84c7e5", "002"),
            @("501a4d13-42af-4429-9fd1-a8218c268e20", "ee12f906-d277-404b-b6da-e5fa1a576df5", "000"),
            @("54533251-82be-4824-96c1-47b60b740d00", "893dee8e-2bef-41e0-89c6-b55d0929964c", "0x00000064"),
            @("54533251-82be-4824-96c1-47b60b740d00", "94d3a615-a899-4ac5-ae2b-e4d8f634367f", "001"),
            @("54533251-82be-4824-96c1-47b60b740d00", "bc5038f7-23e0-4960-96da-33abaf5935ec", "0x00000064"),
            @("54533251-82be-4824-96c1-47b60b740d00", "0cc5b647-c1df-4637-891a-dec35c318583", "0x00000064"),
            @("54533251-82be-4824-96c1-47b60b740d00", "ea062031-0e34-4ff1-9b6d-eb1059334028", "0x00000064"),
            @("7516b95f-f776-4464-8c53-06167f40cc99", "3c0bc021-c8a8-4e07-a973-6b14cbcb2b7e", "600"),
            @("7516b95f-f776-4464-8c53-06167f40cc99", "aded5e82-b909-4619-9949-f5d71dac0bcb", "0x00000064"),
            @("7516b95f-f776-4464-8c53-06167f40cc99", "f1fbfde2-a960-4165-9f88-50667911ce96", "0x00000064"),
            @("7516b95f-f776-4464-8c53-06167f40cc99", "fbd9aa66-9553-4097-ba44-ed6e9d65eab8", "000"),
            @("9596fb26-9850-41fd-ac3e-f7c3c00afd4b", "10778347-1370-4ee0-8bbd-33bdacaade49", "001"),
            @("9596fb26-9850-41fd-ac3e-f7c3c00afd4b", "34c7b99f-9a6d-4b3c-8dc7-b6693b78cef4", "000"),
            @("44f3beca-a7c0-460e-9df2-bb8b99e0cba6", "3619c3f2-afb2-4afc-b0e9-e7fef372de36", "002"),
            @("c763b4ec-0e50-4b6b-9bed-2b92a6ee884e", "7ec1751b-60ed-4588-afb5-9819d3d77d90", "003"),
            @("f693fb01-e858-4f00-b20f-f30e12ac06d6", "191f65b5-d45c-4a4f-8aae-1ab8bfd980e6", "001"),
            @("e276e160-7cb0-43c6-b20b-73f5dce39954", "a1662ab2-9d34-4e53-ba8b-2639b9e20857", "003"),
            @("e73a048d-bf27-4f12-9731-8b2076e8891f", "5dbb7c9f-38e9-40d2-9749-4f8a0e9f640f", "000"),
            @("e73a048d-bf27-4f12-9731-8b2076e8891f", "637ea02f-bbcb-4015-8e2c-a1c7b9c0b546", "000"),
            @("e73a048d-bf27-4f12-9731-8b2076e8891f", "8183ba9a-e910-48da-8769-14ae6dc1170a", "0x00000000"),
            @("e73a048d-bf27-4f12-9731-8b2076e8891f", "9a66d8d7-4ff7-4ef9-b5a2-5a326ca2a469", "0x00000000"),
            @("e73a048d-bf27-4f12-9731-8b2076e8891f", "bcded951-187b-4d05-bccc-f7e51960c258", "000"),
            @("e73a048d-bf27-4f12-9731-8b2076e8891f", "d8742dcb-3e6a-4b3c-b3fe-374623cdcf06", "000"),
            @("e73a048d-bf27-4f12-9731-8b2076e8891f", "f3c5027d-cd16-4930-aa6b-90db844a8f00", "0x00000000"),
            @("de830923-a562-41af-a086-e3a2c6bad2da", "13d09884-f74e-474a-a852-b6bde8ad03a8", "0x00000064"),
            @("de830923-a562-41af-a086-e3a2c6bad2da", "e69653ca-cf7f-4f05-aa73-cb833fa90ad4", "0x00000000")
        )

        cmd /c "reg add `"HKLM\SYSTEM\CurrentControlSet\Control\Power\PowerSettings\2a737441-1930-4402-8d77-b2bebba308a3\0853a681-27c8-4100-a2fd-82013e970683`" /v `"Attributes`" /t REG_DWORD /d `"0`" /f >nul 2>&1"
        cmd /c "reg add `"HKLM\SYSTEM\CurrentControlSet\Control\Power\PowerSettings\2a737441-1930-4402-8d77-b2bebba308a3\d4e98f31-5ffe-4ce1-be31-1b38b384c009`" /v `"Attributes`" /t REG_DWORD /d `"0`" /f >nul 2>&1"
        cmd /c "reg add `"HKLM\SYSTEM\CurrentControlSet\Control\Power\PowerSettings\54533251-82be-4824-96c1-47b60b740d00\0cc5b647-c1df-4637-891a-dec35c318583`" /v `"Attributes`" /t REG_DWORD /d `"0`" /f >nul 2>&1"
        cmd /c "reg add `"HKLM\SYSTEM\CurrentControlSet\Control\Power\PowerSettings\54533251-82be-4824-96c1-47b60b740d00\ea062031-0e34-4ff1-9b6d-eb1059334028`" /v `"Attributes`" /t REG_DWORD /d `"0`" /f >nul 2>&1"

        foreach ($setting in $powerSettings) {
            powercfg /setacvalueindex $planGuid $setting[0] $setting[1] $setting[2] 2>$null
            powercfg /setdcvalueindex $planGuid $setting[0] $setting[1] $setting[2] 2>$null
        }

        powercfg /requestsoverride PROCESS "chrome.exe" DISPLAY SYSTEM AWAYMODE 2>$null
        powercfg /requestsoverride PROCESS "Discord.exe" DISPLAY SYSTEM AWAYMODE 2>$null
        powercfg /setdcvalueindex scheme_current sub_none consolelock 0 2>$null
        powercfg /setacvalueindex scheme_current sub_none consolelock 0 2>$null
    } else {
        Write-Host "Restoring Default Windows Power Schemes..." -ForegroundColor Yellow
        powercfg -restoredefaultschemes
        powercfg /requestsoverride PROCESS "chrome.exe" 2>$null
        powercfg /requestsoverride PROCESS "Discord.exe" 2>$null

        cmd /c "powercfg /hibernate on >nul 2>&1"
        cmd /c "reg delete `"HKLM\SYSTEM\CurrentControlSet\Control\Power`" /v `"HibernateEnabled`" /f >nul 2>&1"
        cmd /c "reg add `"HKLM\SYSTEM\CurrentControlSet\Control\Power`" /v `"HibernateEnabledDefault`" /t REG_DWORD /d `"1`" /f >nul 2>&1"
        cmd /c "reg delete `"HKLM\Software\Microsoft\Windows\CurrentVersion\Explorer\FlyoutMenuSettings`" /f >nul 2>&1"
        cmd /c "reg add `"HKLM\SYSTEM\CurrentControlSet\Control\Session Manager\Power`" /v `"HiberbootEnabled`" /t REG_DWORD /d `"1`" /f >nul 2>&1"
        cmd /c "reg delete `"HKLM\SYSTEM\CurrentControlSet\Control\Power\PowerThrottling`" /f >nul 2>&1"
        cmd /c "reg add `"HKLM\System\ControlSet001\Control\Power\PowerSettings\2a737441-1930-4402-8d77-b2bebba308a3\0853a681-27c8-4100-a2fd-82013e970683`" /v `"Attributes`" /t REG_DWORD /d `"1`" /f >nul 2>&1"
        cmd /c "reg add `"HKLM\System\ControlSet001\Control\Power\PowerSettings\2a737441-1930-4402-8d77-b2bebba308a3\d4e98f31-5ffe-4ce1-be31-1b38b384c009`" /v `"Attributes`" /t REG_DWORD /d `"1`" /f >nul 2>&1"
        cmd /c "reg add `"HKLM\System\ControlSet001\Control\Power\PowerSettings\54533251-82be-4824-96c1-47b60b740d00\0cc5b647-c1df-4637-891a-dec35c318583`" /v `"Attributes`" /t REG_DWORD /d `"1`" /f >nul 2>&1"
        cmd /c "reg add `"HKLM\System\ControlSet001\Control\Power\PowerSettings\54533251-82be-4824-96c1-47b60b740d00\ea062031-0e34-4ff1-9b6d-eb1059334028`" /v `"Attributes`" /t REG_DWORD /d `"1`" /f >nul 2>&1"
    }

    if (-not $Silent) {
        Start-Process powercfg.cpl
        Write-Host "Done." -ForegroundColor Green
        Pause
    }
}

function Invoke-TimerResolution {
    param([int]$Option, [switch]$Silent)
    if (-not $Silent) { Clear-Host }
    if ($Option -eq 1) {
        Write-Host "Compiling & Starting Set Timer Resolution Service (STR)..." -ForegroundColor Cyan
        $csfile = @'
using System;
using System.Runtime.InteropServices;
using System.ServiceProcess;
using System.ComponentModel;
using System.Configuration.Install;
using System.Collections.Generic;
using System.Reflection;
using System.IO;
using System.Management;
using System.Threading;
using System.Diagnostics;
[assembly: AssemblyVersion("2.1")]
[assembly: AssemblyProduct("Set Timer Resolution service")]
namespace WindowsService
{
    class WindowsService : ServiceBase
    {
        public WindowsService()
        {
            this.ServiceName = "STR";
            this.EventLog.Log = "Application";
            this.CanStop = true;
            this.CanHandlePowerEvent = false;
            this.CanHandleSessionChangeEvent = false;
            this.CanPauseAndContinue = false;
            this.CanShutdown = false;
        }
        static void Main()
        {
            ServiceBase.Run(new WindowsService());
        }
        protected override void OnStart(string[] args)
        {
            base.OnStart(args);
            ReadProcessList();
            NtQueryTimerResolution(out this.MinimumResolution, out this.MaximumResolution, out this.DefaultResolution);
            if(null != this.EventLog)
                try { this.EventLog.WriteEntry(String.Format("Minimum={0}; Maximum={1}; Default={2}; Processes='{3}'", this.MinimumResolution, this.MaximumResolution, this.DefaultResolution, null != this.ProcessesNames ? String.Join("','", this.ProcessesNames) : "")); }
                catch {}
            if(null == this.ProcessesNames)
            {
                SetMaximumResolution();
                return;
            }
            if(0 == this.ProcessesNames.Count)
            {
                return;
            }
            this.ProcessStartDelegate = new OnProcessStart(this.ProcessStarted);
            try
            {
                String query = String.Format("SELECT * FROM __InstanceCreationEvent WITHIN 0.5 WHERE (TargetInstance isa \"Win32_Process\") AND (TargetInstance.Name=\"{0}\")", String.Join("\" OR TargetInstance.Name=\"", this.ProcessesNames));
                this.startWatch = new ManagementEventWatcher(query);
                this.startWatch.EventArrived += this.startWatch_EventArrived;
                this.startWatch.Start();
            }
            catch(Exception ee)
            {
                if(null != this.EventLog)
                    try { this.EventLog.WriteEntry(ee.ToString(), EventLogEntryType.Error); }
                    catch {}
            }
        }
        protected override void OnStop()
        {
            if(null != this.startWatch)
            {
                this.startWatch.Stop();
            }
            base.OnStop();
        }
        ManagementEventWatcher startWatch;
        void startWatch_EventArrived(object sender, EventArrivedEventArgs e) 
        {
            try
            {
                ManagementBaseObject process = (ManagementBaseObject)e.NewEvent.Properties["TargetInstance"].Value;
                UInt32 processId = (UInt32)process.Properties["ProcessId"].Value;
                this.ProcessStartDelegate.BeginInvoke(processId, null, null);
            } 
            catch(Exception ee) 
            {
                if(null != this.EventLog)
                    try { this.EventLog.WriteEntry(ee.ToString(), EventLogEntryType.Warning); }
                    catch {}
            }
        }
        [DllImport("kernel32.dll", SetLastError=true)]
        static extern Int32 WaitForSingleObject(IntPtr Handle, Int32 Milliseconds);
        [DllImport("kernel32.dll", SetLastError=true)]
        static extern IntPtr OpenProcess(UInt32 DesiredAccess, Int32 InheritHandle, UInt32 ProcessId);
        [DllImport("kernel32.dll", SetLastError=true)]
        static extern Int32 CloseHandle(IntPtr Handle);
        const UInt32 SYNCHRONIZE = 0x00100000;
        delegate void OnProcessStart(UInt32 processId);
        OnProcessStart ProcessStartDelegate = null;
        void ProcessStarted(UInt32 processId)
        {
            SetMaximumResolution();
            IntPtr processHandle = IntPtr.Zero;
            try
            {
                processHandle = OpenProcess(SYNCHRONIZE, 0, processId);
                if(processHandle != IntPtr.Zero)
                    WaitForSingleObject(processHandle, -1);
            } 
            catch(Exception ee) 
            {
                if(null != this.EventLog)
                    try { this.EventLog.WriteEntry(ee.ToString(), EventLogEntryType.Warning); }
                    catch {}
            }
            finally
            {
                if(processHandle != IntPtr.Zero)
                    CloseHandle(processHandle); 
            }
            SetDefaultResolution();
        }
        List<String> ProcessesNames = null;
        void ReadProcessList()
        {
            String iniFilePath = Assembly.GetExecutingAssembly().Location + ".ini";
            if(File.Exists(iniFilePath))
            {
                this.ProcessesNames = new List<String>();
                String[] iniFileLines = File.ReadAllLines(iniFilePath);
                foreach(var line in iniFileLines)
                {
                    String[] names = line.Split(new char[] {',', ' ', ';'} , StringSplitOptions.RemoveEmptyEntries);
                    foreach(var name in names)
                    {
                        String lwr_name = name.ToLower();
                        if(!lwr_name.EndsWith(".exe"))
                            lwr_name += ".exe";
                        if(!this.ProcessesNames.Contains(lwr_name))
                            this.ProcessesNames.Add(lwr_name);
                    }
                }
            }
        }
        [DllImport("ntdll.dll", SetLastError=true)]
        static extern int NtSetTimerResolution(uint DesiredResolution, bool SetResolution, out uint CurrentResolution);
        [DllImport("ntdll.dll", SetLastError=true)]
        static extern int NtQueryTimerResolution(out uint MinimumResolution, out uint MaximumResolution, out uint ActualResolution);
        uint DefaultResolution = 0;
        uint MinimumResolution = 0;
        uint MaximumResolution = 0;
        long processCounter = 0;
        void SetMaximumResolution()
        {
            long counter = Interlocked.Increment(ref this.processCounter);
            if(counter <= 1)
            {
                uint actual = 0;
                NtSetTimerResolution(this.MaximumResolution, true, out actual);
                if(null != this.EventLog)
                    try { this.EventLog.WriteEntry(String.Format("Actual resolution = {0}", actual)); }
                    catch {}
            }
        }
        void SetDefaultResolution()
        {
            long counter = Interlocked.Decrement(ref this.processCounter);
            if(counter < 1)
            {
                uint actual = 0;
                NtSetTimerResolution(this.DefaultResolution, true, out actual);
                if(null != this.EventLog)
                    try { this.EventLog.WriteEntry(String.Format("Actual resolution = {0}", actual)); }
                    catch {}
            }
        }
    }
    [RunInstaller(true)]
    public class WindowsServiceInstaller : Installer
    {
        public WindowsServiceInstaller()
        {
            ServiceProcessInstaller serviceProcessInstaller = new ServiceProcessInstaller();
            ServiceInstaller serviceInstaller = new ServiceInstaller();
            serviceProcessInstaller.Account = ServiceAccount.LocalSystem;
            serviceProcessInstaller.Username = null;
            serviceProcessInstaller.Password = null;
            serviceInstaller.DisplayName = "Set Timer Resolution Service";
            serviceInstaller.StartType = ServiceStartMode.Automatic;
            serviceInstaller.ServiceName = "STR";
            this.Installers.Add(serviceProcessInstaller);
            this.Installers.Add(serviceInstaller);
        }
    }
}
'@
        if (Get-Service -Name "STR" -ErrorAction SilentlyContinue) {
            Stop-Service -Name "STR" -Force -ErrorAction SilentlyContinue
            sc.exe delete "STR" | Out-Null
            Start-Sleep -Seconds 1
        }
        if (Get-Service -Name "Set Timer Resolution Service" -ErrorAction SilentlyContinue) {
            Stop-Service -Name "Set Timer Resolution Service" -Force -ErrorAction SilentlyContinue
            sc.exe delete "Set Timer Resolution Service" | Out-Null
            Start-Sleep -Seconds 1
        }

        Set-Content -Path "$env:SystemDrive\Windows\SetTimerResolutionService.cs" -Value $csfile -Force
        Start-Process -Wait "C:\Windows\Microsoft.NET\Framework64\v4.0.30319\csc.exe" -ArgumentList "-out:C:\Windows\SetTimerResolutionService.exe C:\Windows\SetTimerResolutionService.cs" -WindowStyle Hidden
        Remove-Item "$env:SystemDrive\Windows\SetTimerResolutionService.cs" -ErrorAction SilentlyContinue | Out-Null

        New-Service -Name "STR" -DisplayName "Set Timer Resolution Service" -BinaryPathName "$env:SystemDrive\Windows\SetTimerResolutionService.exe" -StartupType Automatic -ErrorAction SilentlyContinue | Out-Null
        Start-Service -Name "STR" -ErrorAction SilentlyContinue

        cmd /c "reg add `"HKLM\SYSTEM\CurrentControlSet\Control\Session Manager\kernel`" /v `"GlobalTimerResolutionRequests`" /t REG_DWORD /d `"1`" /f >nul 2>&1"
    } else {
        Write-Host "Removing Set Timer Resolution Service..." -ForegroundColor Yellow
        Stop-Service -Name "STR" -Force -ErrorAction SilentlyContinue
        sc.exe delete "STR" | Out-Null
        Stop-Service -Name "Set Timer Resolution Service" -Force -ErrorAction SilentlyContinue
        sc.exe delete "Set Timer Resolution Service" | Out-Null
        Remove-Item "$env:SystemDrive\Windows\SetTimerResolutionService.exe" -Force -ErrorAction SilentlyContinue | Out-Null
        cmd /c "reg delete `"HKLM\SYSTEM\CurrentControlSet\Control\Session Manager\kernel`" /v `"GlobalTimerResolutionRequests`" /f >nul 2>&1"
    }
    if (-not $Silent) {
        Start-Process taskmgr.exe
        Write-Host "Done." -ForegroundColor Green
        Pause
    }
}

function Invoke-ScriptSettings {
    param([bool]$Enable, [switch]$Silent)
    if (-not $Silent) { Clear-Host }
    if ($Enable) {
        Write-Host "Enabling PowerShell Scripts & Unblocking..." -ForegroundColor Cyan
        reg add "HKCR\Applications\powershell.exe\shell\open\command" /ve /t REG_SZ /d "C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe -NoLogo -ExecutionPolicy unrestricted -File `"%1`"" /f | Out-Null
        reg add "HKCU\SOFTWARE\Microsoft\PowerShell\1\ShellIds\Microsoft.PowerShell" /v "ExecutionPolicy" /t REG_SZ /d "Unrestricted" /f | Out-Null
        reg add "HKLM\SOFTWARE\Microsoft\PowerShell\1\ShellIds\Microsoft.PowerShell" /v "ExecutionPolicy" /t REG_SZ /d "Unrestricted" /f | Out-Null

        if ($PSScriptRoot) {
            Get-ChildItem -Path $PSScriptRoot -Recurse | Unblock-File -ErrorAction SilentlyContinue
        }
    } else {
        Write-Host "Disabling PowerShell Scripts (Restricted)..." -ForegroundColor Yellow
        reg delete "HKCR\Applications\powershell.exe" /f 2>$null | Out-Null
        reg delete "HKCR\ps1_auto_file" /f 2>$null | Out-Null
        reg add "HKCU\SOFTWARE\Microsoft\PowerShell\1\ShellIds\Microsoft.PowerShell" /v "ExecutionPolicy" /t REG_SZ /d "Restricted" /f | Out-Null
        reg add "HKLM\SOFTWARE\Microsoft\PowerShell\1\ShellIds\Microsoft.PowerShell" /v "ExecutionPolicy" /t REG_SZ /d "Restricted" /f | Out-Null
    }
    if (-not $Silent) { Write-Host "Done." -ForegroundColor Green; Pause }
}

function Invoke-PrioritySeparation {
    param([switch]$Silent)
    if (-not $Silent) { Clear-Host }
    Write-Host "Applying Win32PrioritySeparation = 0x26..." -ForegroundColor Cyan
    reg add "HKLM\SYSTEM\CurrentControlSet\Control\PriorityControl" /v "Win32PrioritySeparation" /t REG_DWORD /d 38 /f | Out-Null
    if (-not $Silent) { Write-Host "Done." -ForegroundColor Green; Pause }
}

# =====================================================================
# FUNCTION: 11. NVIDIA SETTINGS & PROFILE INSPECTOR
# =====================================================================
function Invoke-NvidiaSettings {
    param([int]$Option, [switch]$Silent)
    if (-not $Silent) { Clear-Host }

    $nvGpu = Get-CimInstance Win32_VideoController | Where-Object { $_.Name -like "*NVIDIA*" }
    if (!$nvGpu) {
        Write-Host "No NVIDIA Graphics Controller detected on this system. Skipping..." -ForegroundColor Yellow
        if (-not $Silent) { Pause }
        return
    }

    $drsPath = "C:\ProgramData\NVIDIA Corporation\Drs"
    if (Test-Path $drsPath) {
        Get-ChildItem -Path $drsPath -Recurse -ErrorAction SilentlyContinue | Unblock-File
    }

    if ($Option -eq 1) {
        Write-Host "Configuring Low-Latency NVIDIA Driver & Registry Tweaks..." -ForegroundColor Cyan
        
        cmd /c "reg add `"HKLM\SYSTEM\CurrentControlSet\Services\nvlddmkm\Parameters\Global\NVTweak`" /v `"NvCplPhysxAuto`" /t REG_DWORD /d `"0`" /f >nul 2>&1"
        cmd /c "reg add `"HKLM\SYSTEM\CurrentControlSet\Services\nvlddmkm\Parameters\Global\NVTweak`" /v `"NvDevToolsVisible`" /t REG_DWORD /d `"1`" /f >nul 2>&1"

        $subkeys = Get-ChildItem -Path "Registry::HKLM\SYSTEM\CurrentControlSet\Control\Class\{4d36e968-e325-11ce-bfc1-08002be10318}" -Force -ErrorAction SilentlyContinue
        foreach ($key in $subkeys) {
            if ($key.Name -notlike '*Configuration') {
                reg add "$($key.Name)" /v "RmProfilingAdminOnly" /t REG_DWORD /d "0" /f | Out-Null
            }
        }
        cmd /c "reg add `"HKLM\SYSTEM\CurrentControlSet\Services\nvlddmkm\Parameters\Global\NVTweak`" /v `"RmProfilingAdminOnly`" /t REG_DWORD /d `"0`" /f >nul 2>&1"
        cmd /c "reg add `"HKCU\Software\NVIDIA Corporation\NvTray`" /v `"StartOnLogin`" /t REG_DWORD /d `"0`" /f >nul 2>&1"
        cmd /c "reg add `"HKLM\SYSTEM\CurrentControlSet\Services\nvlddmkm\FTS`" /v `"EnableGR535`" /t REG_DWORD /d `"0`" /f >nul 2>&1"
        cmd /c "reg add `"HKLM\SYSTEM\ControlSet001\Services\nvlddmkm\Parameters\FTS`" /v `"EnableGR535`" /t REG_DWORD /d `"0`" /f >nul 2>&1"
        cmd /c "reg add `"HKLM\SYSTEM\CurrentControlSet\Services\nvlddmkm\Parameters\FTS`" /v `"EnableGR535`" /t REG_DWORD /d `"0`" /f >nul 2>&1"

        $inspDir = "$env:SystemDrive\Program Files (x86)\Nvidia Profile Inspector"
        $inspExe = "$inspDir\nvidiaProfileInspector.exe"
        if (!(Test-Path $inspExe)) {
            $inspExe = "$inspDir\Nvidia Profile Inspector.exe"
        }

        if (!(Test-Path $inspExe)) {
            Write-Host "Downloading NVIDIA Profile Inspector..." -ForegroundColor Cyan
            try {
                [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12 -bor [Net.SecurityProtocolType]::Tls13
                New-Item -Path $inspDir -ItemType Directory -Force -ErrorAction SilentlyContinue | Out-Null
                $zipPath = "$env:TEMP\nv_inspector.zip"
                Invoke-WebRequest "https://github.com/Orbmu2k/nvidiaProfileInspector/releases/latest/download/nvidiaProfileInspector.zip" -OutFile $zipPath -ErrorAction Stop
                Expand-Archive -Path $zipPath -DestinationPath $inspDir -Force
                Remove-Item $zipPath -Force -ErrorAction SilentlyContinue
                $inspExe = "$inspDir\nvidiaProfileInspector.exe"
            } catch {
                Write-Host "Notice: Profile Inspector could not be downloaded automatically: $_" -ForegroundColor Yellow
            }
        }

        if (Test-Path $inspExe) {
            Write-Host "Applying Base Profile settings via Profile Inspector..." -ForegroundColor Cyan
            $nipfile = @'
<?xml version="1.0" encoding="utf-16"?>
<ArrayOfProfile>
  <Profile>
    <ProfileName>Base Profile</ProfileName>
    <Executables />
    <Settings>
      <ProfileSetting>
        <SettingNameInfo>Maximum Pre-Rendered Frames</SettingNameInfo>
        <SettingID>8102046</SettingID>
        <SettingValue>1</SettingValue>
        <ValueType>Dword</ValueType>
      </ProfileSetting>
      <ProfileSetting>
        <SettingNameInfo>Preferred Refresh Rate</SettingNameInfo>
        <SettingID>6600001</SettingID>
        <SettingValue>1</SettingValue>
        <ValueType>Dword</ValueType>
      </ProfileSetting>
      <ProfileSetting>
        <SettingNameInfo>Ultra Low Latency - CPL State</SettingNameInfo>
        <SettingID>390467</SettingID>
        <SettingValue>2</SettingValue>
        <ValueType>Dword</ValueType>
      </ProfileSetting>
      <ProfileSetting>
        <SettingNameInfo>Power Management - Mode</SettingNameInfo>
        <SettingID>274197361</SettingID>
        <SettingValue>1</SettingValue>
        <ValueType>Dword</ValueType>
      </ProfileSetting>
      <ProfileSetting>
        <SettingNameInfo>Threaded Optimization</SettingNameInfo>
        <SettingID>549528094</SettingID>
        <SettingValue>1</SettingValue>
        <ValueType>Dword</ValueType>
      </ProfileSetting>
      <ProfileSetting>
        <SettingNameInfo>CUDA - Force P2 State</SettingNameInfo>
        <SettingID>1343646814</SettingID>
        <SettingValue>0</SettingValue>
        <ValueType>Dword</ValueType>
      </ProfileSetting>
      <ProfileSetting>
        <SettingNameInfo>Shader Cache - Cache Size</SettingNameInfo>
        <SettingID>11306135</SettingID>
        <SettingValue>4294967295</SettingValue>
        <ValueType>Dword</ValueType>
      </ProfileSetting>
    </Settings>
  </Profile>
</ArrayOfProfile>
'@
            Set-Content -Path "$env:TEMP\inspector.nip" -Value $nipfile -Force
            Start-Process -Wait $inspExe -ArgumentList "-silentImport -silent `"$env:TEMP\inspector.nip`"" -ErrorAction SilentlyContinue
        }

    } else {
        Write-Host "Reverting NVIDIA Tweaks to Default..." -ForegroundColor Yellow
        cmd /c "reg delete `"HKLM\SYSTEM\CurrentControlSet\Services\nvlddmkm\Parameters\Global\NVTweak`" /v `"NvCplPhysxAuto`" /f >nul 2>&1"
        cmd /c "reg delete `"HKLM\SYSTEM\CurrentControlSet\Services\nvlddmkm\Parameters\Global\NVTweak`" /v `"NvDevToolsVisible`" /f >nul 2>&1"

        $subkeys = Get-ChildItem -Path "Registry::HKLM\SYSTEM\CurrentControlSet\Control\Class\{4d36e968-e325-11ce-bfc1-08002be10318}" -Force -ErrorAction SilentlyContinue
        foreach ($key in $subkeys) {
            if ($key.Name -notlike '*Configuration') {
                cmd /c "reg delete `"$($key.Name)`" /v `"RmProfilingAdminOnly`" /f >nul 2>&1"
            }
        }
        cmd /c "reg delete `"HKLM\SYSTEM\CurrentControlSet\Services\nvlddmkm\Parameters\Global\NVTweak`" /v `"RmProfilingAdminOnly`" /f >nul 2>&1"
        cmd /c "reg delete `"HKCU\Software\NVIDIA Corporation\NvTray`" /f >nul 2>&1"
        cmd /c "reg add `"HKLM\SYSTEM\CurrentControlSet\Services\nvlddmkm\FTS`" /v `"EnableGR535`" /t REG_DWORD /d `"1`" /f >nul 2>&1"
        cmd /c "reg add `"HKLM\SYSTEM\ControlSet001\Services\nvlddmkm\Parameters\FTS`" /v `"EnableGR535`" /t REG_DWORD /d `"1`" /f >nul 2>&1"
        cmd /c "reg add `"HKLM\SYSTEM\CurrentControlSet\Services\nvlddmkm\Parameters\FTS`" /v `"EnableGR535`" /t REG_DWORD /d `"1`" /f >nul 2>&1"
    }

    if (-not $Silent) {
        $cplPath = "$env:ProgramFiles\NVIDIA Corporation\Control Panel Client\nvcplui.exe"
        if (Test-Path $cplPath) {
            Start-Process $cplPath -ErrorAction SilentlyContinue
        } else {
            Start-Process "shell:appsFolder\NVIDIACorp.NVIDIAControlPanel_56jybvy8sckqj!NVIDIACorp.NVIDIAControlPanel" -ErrorAction SilentlyContinue
        }
        Write-Host "Done." -ForegroundColor Green
        Pause
    }
}

# =====================================================================
# FUNCTION: 12. MMAGENT & MEMORY MANAGEMENT
# =====================================================================
function Invoke-MMAgentConfig {
    param([int]$Option, [switch]$Silent)
    if (-not $Silent) { Clear-Host }

    switch ($Option) {
        1 {
            Write-Host "Disabling Memory Management Overheads (SysMain & Prefetch)..." -ForegroundColor Cyan

            $pfKey = "HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Memory Management\PrefetchParameters"
            if (Test-Path $pfKey) {
                Set-ItemProperty -Path $pfKey -Name "EnablePrefetcher" -Value 0 -Type DWord -Force
                Set-ItemProperty -Path $pfKey -Name "EnableSuperfetch" -Value 0 -Type DWord -Force
            }

            Stop-Service -Name "SysMain" -Force -ErrorAction SilentlyContinue
            Set-Service -Name "SysMain" -StartupType Disabled -ErrorAction SilentlyContinue

            try { Disable-MMAgent -ApplicationLaunchPrefetching -ErrorAction Stop } catch {}
            try { Disable-MMAgent -ApplicationPreLaunch -ErrorAction Stop } catch {}
            try { Set-MMAgent -MaxOperationAPIFiles 1 -ErrorAction Stop } catch {}
            try { Disable-MMAgent -PageCombining -ErrorAction Stop } catch {}

            if (-not $Silent) { Write-Host "MMAgent & Prefetch Features: Successfully Disabled (Off)" -ForegroundColor Green; Pause }
        }
        2 {
            Write-Host "Restoring Memory Management Features to Windows Default..." -ForegroundColor Yellow

            $pfKey = "HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Memory Management\PrefetchParameters"
            if (Test-Path $pfKey) {
                Set-ItemProperty -Path $pfKey -Name "EnablePrefetcher" -Value 3 -Type DWord -Force
                Set-ItemProperty -Path $pfKey -Name "EnableSuperfetch" -Value 3 -Type DWord -Force
            }

            Set-Service -Name "SysMain" -StartupType Automatic -ErrorAction SilentlyContinue
            Start-Service -Name "SysMain" -ErrorAction SilentlyContinue

            try { Enable-MMAgent -ApplicationLaunchPrefetching -ErrorAction Stop } catch {}
            try { Enable-MMAgent -ApplicationPreLaunch -ErrorAction Stop } catch {}
            try { Set-MMAgent -MaxOperationAPIFiles 512 -ErrorAction Stop } catch {}
            try { Enable-MMAgent -MemoryCompression -ErrorAction Stop } catch {}
            try { Enable-MMAgent -OperationAPI -ErrorAction Stop } catch {}
            try { Disable-MMAgent -PageCombining -ErrorAction Stop } catch {}

            if (-not $Silent) { Write-Host "MMAgent Features: Restored to Default" -ForegroundColor Green; Pause }
        }
        3 {
            Write-Host "Checking Current Memory Management & MMAgent State:`n" -ForegroundColor Cyan
            
            $sysMain = Get-Service -Name "SysMain" -ErrorAction SilentlyContinue
            Write-Host "SysMain (Superfetch) Service: $($sysMain.Status) [Startup: $($sysMain.StartType)]" -ForegroundColor White

            $pfKey = "HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Memory Management\PrefetchParameters"
            $pfVal = (Get-ItemProperty -Path $pfKey -Name "EnablePrefetcher" -ErrorAction SilentlyContinue).EnablePrefetcher
            Write-Host "EnablePrefetcher Registry Value: $pfVal (0 = Disabled, 3 = Default)" -ForegroundColor White

            Write-Host "`nGet-MMAgent Output:" -ForegroundColor Cyan
            try {
                Get-MMAgent
            } catch {
                Write-Host "MMAgent querying is currently uninitialized or restricted by Windows." -ForegroundColor Yellow
            }

            Pause
        }
    }
}

# =====================================================================
# FUNCTION: 13. HAGS, NVMe CACHE & SERVICES
# =====================================================================
function Invoke-HagsNvmeAndServices {
    param([int]$Option, [switch]$Silent)
    if (-not $Silent) { Clear-Host }

    if ($Option -eq 1) {
        Write-Host "[1/3] Enabling Hardware-Accelerated GPU Scheduling (HAGS)..." -ForegroundColor Cyan
        try {
            $gfxPath = "HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers"
            if (!(Test-Path $gfxPath)) { New-Item -Path $gfxPath -Force | Out-Null }
            Set-ItemProperty -Path $gfxPath -Name "HwSchMode" -Value 2 -Type DWord -Force
            Write-Host " -> HAGS enabled (HwSchMode = 2)." -ForegroundColor Green
        } catch {
            Write-Host " -> Error enabling HAGS: $_" -ForegroundColor Red
        }

        Write-Host "[2/3] Configuring NVMe Write Caching & Buffer Flushing..." -ForegroundColor Cyan
        $nvmeDevices = Get-PnpDevice -Class DiskDrive -ErrorAction SilentlyContinue | Where-Object { $_.InstanceId -match "NVME|SCSI\\DISK&VEN_NVME" -or $_.FriendlyName -match "NVMe" }
        if (!$nvmeDevices) {
            Write-Host " -> No NVMe drives detected via PnP." -ForegroundColor Yellow
        }
        foreach ($disk in $nvmeDevices) {
            try {
                $regSubKey = "SYSTEM\CurrentControlSet\Enum\$($disk.InstanceId)\Device Parameters\Disk"
                $diskParamPath = "HKLM:\$regSubKey"

                $key = [Microsoft.Win32.Registry]::LocalMachine.CreateSubKey($regSubKey, [Microsoft.Win32.RegistryKeyPermissionCheck]::ReadWriteSubTree)
                $acl = $key.GetAccessControl()
                $rule = New-Object System.Security.AccessControl.RegistryAccessRule("Administrators", "FullControl", "ContainerInherit,ObjectInherit", "None", "Allow")
                $acl.SetAccessRule($rule)
                $key.SetAccessControl($acl)
                $key.Close()

                Set-ItemProperty -Path $diskParamPath -Name "UserWriteCacheSetting" -Value 1 -Type DWord -Force
                Set-ItemProperty -Path $diskParamPath -Name "CacheIsPowerProtected" -Value 1 -Type DWord -Force
                Write-Host " -> Applied to: $($disk.FriendlyName)" -ForegroundColor Green
            } catch {
                Write-Host " -> Failed on $($disk.FriendlyName): $_" -ForegroundColor Red
            }
        }

        Write-Host "[3/3] Configuring Windows Services (Preserving BITS & Xbox Services)..." -ForegroundColor Cyan
        sc.exe config BITS start= delayed-auto | Out-Null
        sc.exe config TermService start= demand | Out-Null
        sc.exe stop SysMain | Out-Null
        sc.exe config SysMain start= disabled | Out-Null
        $xboxServices = @("XblAuthManager", "XblGameSave", "XboxNetApiSvc", "XboxGipSvc", "GamingServices", "GamingServicesNet")
        foreach ($svc in $xboxServices) {
            if (Get-Service -Name $svc -ErrorAction SilentlyContinue) {
                sc.exe config $svc start= demand | Out-Null
            }
        }
        Write-Host " -> Services updated safely (BITS & Xbox services preserved, SysMain disabled)." -ForegroundColor Green
    } else {
        Write-Host "Restoring HAGS, NVMe Cache & Services Defaults..." -ForegroundColor Yellow
        $nvmeDevices = Get-PnpDevice -Class DiskDrive -ErrorAction SilentlyContinue | Where-Object { $_.InstanceId -match "NVME|SCSI\\DISK&VEN_NVME" -or $_.FriendlyName -match "NVMe" }
        foreach ($disk in $nvmeDevices) {
            $diskParamPath = "HKLM:\SYSTEM\CurrentControlSet\Enum\$($disk.InstanceId)\Device Parameters\Disk"
            Remove-ItemProperty -Path $diskParamPath -Name "CacheIsPowerProtected" -ErrorAction SilentlyContinue
        }
        sc.exe config BITS start= delayed-auto | Out-Null
        sc.exe config SysMain start= auto | Out-Null
        sc.exe start SysMain | Out-Null
        Write-Host " -> Defaults restored." -ForegroundColor Green
    }

    if (-not $Silent) { Write-Host "`nDone." -ForegroundColor Green; Pause }
}

# =====================================================================
# FUNCTION: 14. INPUT QUEUE SIZE & TCP LOW-LATENCY
# =====================================================================
function Invoke-InputQueueAndTcpTweaks {
    param([int]$Option, [switch]$Silent)
    if (-not $Silent) { Clear-Host }

    if ($Option -eq 1) {
        if (-not $Silent) { Write-Host "[1/2] Optimizing Mouse & Keyboard DataQueueSize & Raw Input..." -ForegroundColor Cyan }
        $mouPath = "HKLM:\SYSTEM\CurrentControlSet\Services\mouclass\Parameters"
        $kbdPath = "HKLM:\SYSTEM\CurrentControlSet\Services\kbdclass\Parameters"
        if (!(Test-Path $mouPath)) { New-Item -Path $mouPath -Force -ErrorAction SilentlyContinue | Out-Null }
        if (!(Test-Path $kbdPath)) { New-Item -Path $kbdPath -Force -ErrorAction SilentlyContinue | Out-Null }
        Set-ItemProperty -Path $mouPath -Name "MouseDataQueueSize" -Value 32 -Type DWord -Force -ErrorAction SilentlyContinue
        Set-ItemProperty -Path $kbdPath -Name "KeyboardDataQueueSize" -Value 32 -Type DWord -Force -ErrorAction SilentlyContinue

        Set-ItemProperty -Path "HKCU:\Control Panel\Mouse" -Name "MouseSpeed" -Value "0" -Type String -Force -ErrorAction SilentlyContinue
        Set-ItemProperty -Path "HKCU:\Control Panel\Mouse" -Name "MouseThreshold1" -Value "0" -Type String -Force -ErrorAction SilentlyContinue
        Set-ItemProperty -Path "HKCU:\Control Panel\Mouse" -Name "MouseThreshold2" -Value "0" -Type String -Force -ErrorAction SilentlyContinue

        if (-not $Silent) { Write-Host "[2/2] Disabling Nagle's Algorithm (TCP NoDelay) & RSC on Active Adapters..." -ForegroundColor Cyan }
        $interfacesPath = "HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip\Parameters\Interfaces"
        Get-ChildItem -Path $interfacesPath -ErrorAction SilentlyContinue | ForEach-Object {
            Set-ItemProperty -Path $_.PSPath -Name "TcpAckFrequency" -Value 1 -Type DWord -Force -ErrorAction SilentlyContinue
            Set-ItemProperty -Path $_.PSPath -Name "TCPNoDelay" -Value 1 -Type DWord -Force -ErrorAction SilentlyContinue
            Set-ItemProperty -Path $_.PSPath -Name "TcpDelAckTicks" -Value 0 -Type DWord -Force -ErrorAction SilentlyContinue
        }
        Disable-NetAdapterRsc -Name "*" -ErrorAction SilentlyContinue | Out-Null

        if (-not $Silent) { Write-Host " -> Input Queue Size & TCP Low-Latency Applied." -ForegroundColor Green; Pause }
    } else {
        if (-not $Silent) { Write-Host "Restoring Input Queue & TCP Defaults..." -ForegroundColor Yellow }
        Remove-ItemProperty -Path "HKLM:\SYSTEM\CurrentControlSet\Services\mouclass\Parameters" -Name "MouseDataQueueSize" -ErrorAction SilentlyContinue
        Remove-ItemProperty -Path "HKLM:\SYSTEM\CurrentControlSet\Services\kbdclass\Parameters" -Name "KeyboardDataQueueSize" -ErrorAction SilentlyContinue

        $interfacesPath = "HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip\Parameters\Interfaces"
        Get-ChildItem -Path $interfacesPath -ErrorAction SilentlyContinue | ForEach-Object {
            Remove-ItemProperty -Path $_.PSPath -Name "TcpAckFrequency" -ErrorAction SilentlyContinue
            Remove-ItemProperty -Path $_.PSPath -Name "TCPNoDelay" -ErrorAction SilentlyContinue
            Remove-ItemProperty -Path $_.PSPath -Name "TcpDelAckTicks" -ErrorAction SilentlyContinue
        }
        Enable-NetAdapterRsc -Name "*" -ErrorAction SilentlyContinue | Out-Null
        if (-not $Silent) { Write-Host " -> Defaults Restored." -ForegroundColor Green; Pause }
    }
}

# =====================================================================
# FUNCTION: 15. PAUSE WINDOWS UPDATES FOR 365 DAYS (SILENT)
# =====================================================================
function Invoke-PauseWindowsUpdates {
    param([int]$Option, [switch]$Silent)
    $uxPath = "HKLM:\SOFTWARE\Microsoft\WindowsUpdate\UX\Settings"
    if (!(Test-Path $uxPath)) { New-Item -Path $uxPath -Force -ErrorAction SilentlyContinue | Out-Null }

    if ($Option -eq 1) {
        $pause = (Get-Date).AddDays(365).ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ssZ")
        $today = (Get-Date).ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ssZ")

        Set-ItemProperty -Path $uxPath -Name "PauseUpdatesExpiryTime" -Value $pause -Force -ErrorAction SilentlyContinue | Out-Null
        Set-ItemProperty -Path $uxPath -Name "PauseFeatureUpdatesEndTime" -Value $pause -Force -ErrorAction SilentlyContinue | Out-Null
        Set-ItemProperty -Path $uxPath -Name "PauseFeatureUpdatesStartTime" -Value $today -Force -ErrorAction SilentlyContinue | Out-Null
        Set-ItemProperty -Path $uxPath -Name "PauseQualityUpdatesEndTime" -Value $pause -Force -ErrorAction SilentlyContinue | Out-Null
        Set-ItemProperty -Path $uxPath -Name "PauseQualityUpdatesStartTime" -Value $today -Force -ErrorAction SilentlyContinue | Out-Null
        Set-ItemProperty -Path $uxPath -Name "PauseUpdatesStartTime" -Value $today -Force -ErrorAction SilentlyContinue | Out-Null
    } else {
        $props = @(
            "PauseUpdatesExpiryTime",
            "PauseFeatureUpdatesEndTime",
            "PauseFeatureUpdatesStartTime",
            "PauseQualityUpdatesEndTime",
            "PauseQualityUpdatesStartTime",
            "PauseUpdatesStartTime"
        )
        foreach ($p in $props) {
            Remove-ItemProperty -Path $uxPath -Name $p -ErrorAction SilentlyContinue
        }
    }
}

# =====================================================================
# FUNCTION: 16. PCIe & POWER THROTTLING (STANDALONE)
# =====================================================================
function Invoke-HardwareAndPolicyTweaks {
    param([int]$Option, [switch]$Silent)
    if (-not $Silent) { Clear-Host }

    if ($Option -eq 1) {
        Write-Host "[1/2] Applying PCIe Registry Tweaks..." -ForegroundColor Cyan
        try {
            $pciParamsPath = "HKLM:\SYSTEM\CurrentControlSet\Services\pci\Parameters"
            if (!(Test-Path $pciParamsPath)) { New-Item -Path $pciParamsPath -Force | Out-Null }
            Set-ItemProperty -Path $pciParamsPath -Name "EnableASPM" -Value 0 -Type DWord -Force
            Set-ItemProperty -Path $pciParamsPath -Name "MaximumPayloadSize" -Value 512 -Type DWord -Force

            $pnpPciPath = "HKLM:\SYSTEM\CurrentControlSet\Control\PnP\Pci"
            if (!(Test-Path $pnpPciPath)) { New-Item -Path $pnpPciPath -Force | Out-Null }
            Set-ItemProperty -Path $pnpPciPath -Name "InterruptSteeringDisabled" -Value 1 -Type DWord -Force
            Write-Host " -> PCIe tweaks applied." -ForegroundColor Green
        } catch {
            Write-Host " -> Error in Step 1: $_" -ForegroundColor Red
        }

        Write-Host "[2/2] Applying Power Throttling & Background App Settings..." -ForegroundColor Cyan
        try {
            Remove-Item -Path "HKLM:\SOFTWARE\Policies\Microsoft\Windows\AppPrivacy" -Recurse -Force -ErrorAction SilentlyContinue
            Remove-Item -Path "HKCU:\SOFTWARE\Policies\Microsoft\Windows\AppPrivacy" -Recurse -Force -ErrorAction SilentlyContinue
            Remove-Item -Path "HKLM:\SOFTWARE\Policies\Microsoft\Power\PowerThrottling" -Recurse -Force -ErrorAction SilentlyContinue

            $ctrlPower = "HKLM:\SYSTEM\CurrentControlSet\Control\Power\PowerThrottling"
            if (!(Test-Path $ctrlPower)) { New-Item -Path $ctrlPower -Force | Out-Null }
            Set-ItemProperty -Path $ctrlPower -Name "PowerThrottlingOff" -Value 1 -Type DWord -Force

            $bgAppsPath = "HKCU:\Software\Microsoft\Windows\CurrentVersion\BackgroundAccessApplications"
            if (!(Test-Path $bgAppsPath)) { New-Item -Path $bgAppsPath -Force | Out-Null }
            Set-ItemProperty -Path $bgAppsPath -Name "GlobalUserDisabled" -Value 1 -Type DWord -Force

            $searchBgPath = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Search"
            if (!(Test-Path $searchBgPath)) { New-Item -Path $searchBgPath -Force | Out-Null }
            Set-ItemProperty -Path $searchBgPath -Name "BackgroundAppGlobalToggle" -Value 0 -Type DWord -Force

            Write-Host " -> Power Throttling & Background App settings applied." -ForegroundColor Green
        } catch {
            Write-Host " -> Error in Step 2: $_" -ForegroundColor Red
        }
    } else {
        Write-Host "Reverting PCIe & Power Throttling to Defaults..." -ForegroundColor Yellow
        Remove-ItemProperty -Path "HKLM:\SYSTEM\CurrentControlSet\Services\pci\Parameters" -Name "EnableASPM" -ErrorAction SilentlyContinue
        Remove-ItemProperty -Path "HKLM:\SYSTEM\CurrentControlSet\Services\pci\Parameters" -Name "MaximumPayloadSize" -ErrorAction SilentlyContinue
        Remove-ItemProperty -Path "HKLM:\SYSTEM\CurrentControlSet\Control\PnP\Pci" -Name "InterruptSteeringDisabled" -ErrorAction SilentlyContinue
        Remove-ItemProperty -Path "HKLM:\SYSTEM\CurrentControlSet\Control\Power\PowerThrottling" -Recurse -Force -ErrorAction SilentlyContinue

        Set-ItemProperty -Path "HKCU:\Software\Microsoft\Windows\CurrentVersion\BackgroundAccessApplications" -Name "GlobalUserDisabled" -Value 0 -Type DWord -Force -ErrorAction SilentlyContinue
        Set-ItemProperty -Path "HKCU:\Software\Microsoft\Windows\CurrentVersion\Search" -Name "BackgroundAppGlobalToggle" -Value 1 -Type DWord -Force -ErrorAction SilentlyContinue
        Write-Host " -> Defaults restored." -ForegroundColor Green
    }

    if (-not $Silent) { Write-Host "`nDone." -ForegroundColor Green; Pause }
}

# =====================================================================
# FUNCTION: 17. REALTEK PCIe GbE DRIVER MANAGER (NO POWER SAVING)
# =====================================================================
function Invoke-RealtekLanDriver {
    Clear-Host
    Write-Host "==========================================================" -ForegroundColor Cyan
    Write-Host "   REALTEK PCIe GbE / 2.5GbE DRIVER (NO POWER SAVING)      " -ForegroundColor Cyan
    Write-Host "==========================================================" -ForegroundColor Cyan

    $rtkAdapter = Get-CimInstance Win32_PnPSignedDriver -ErrorAction SilentlyContinue | Where-Object {
        $_.DeviceClass -eq "NET" -and ($_.DeviceName -like "*Realtek*GbE*" -or $_.DeviceName -like "*Realtek*2.5GbE*" -or $_.DeviceName -like "*Realtek Gaming*")
    }

    if ($rtkAdapter) {
        foreach ($nic in $rtkAdapter) {
            Write-Host "Detected Adapter : $($nic.DeviceName)" -ForegroundColor Green
            Write-Host "Installed Version: $($nic.DriverVersion) ($($nic.DriverDate.ToString('yyyy-MM-dd')))" -ForegroundColor White
        }
    } else {
        Write-Host "No Realtek PCIe GbE / 2.5GbE adapter detected on this system." -ForegroundColor Yellow
    }

    Write-Host "----------------------------------------------------------" -ForegroundColor DarkGray
    Write-Host "Latest Official 'Not Support Power Saving' Versions:" -ForegroundColor Cyan
    Write-Host " - Win10/Win11 Auto Installation Program (NDIS)         : v10.80.20"
    Write-Host " - Win11 Auto Installation Program (NetAdapterCx)       : v11.031.20"
    Write-Host "----------------------------------------------------------" -ForegroundColor DarkGray
    Write-Host " 1. Auto-Install from Script Folder / Downloads (Silent setup.exe /s)"
    Write-Host " 2. Install from Custom ZIP or Folder Path"
    Write-Host " 3. Open Official Realtek Download Page in Browser"
    Write-Host " B. Back to Main Menu`n"

    $sub = Read-Host "Choice (1-3 or B)"
    switch ($sub.ToUpper()) {
        "1" {
            $searchDirs = @($PSScriptRoot, "$env:USERPROFILE\Downloads") | Where-Object { $_ -and (Test-Path $_) }
            $foundZip = $null
            $foundSetup = $null

            foreach ($dir in $searchDirs) {
                $zipMatch = Get-ChildItem -Path $dir -Filter "*Install_Win*.zip" -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First 1
                if ($zipMatch) { $foundZip = $zipMatch.FullName; break }

                $exeMatch = Get-ChildItem -Path $dir -Recurse -Depth 2 -Filter "setup.exe" -ErrorAction SilentlyContinue | Where-Object { $_.DirectoryName -match "Install_Win|Realtek" } | Select-Object -First 1
                if ($exeMatch) { $foundSetup = $exeMatch.FullName; break }
            }

            if ($foundZip) {
                Write-Host "Found archive: $foundZip" -ForegroundColor Green
                $extractDir = "$env:TEMP\Realtek_LAN_Driver_Extract"
                if (Test-Path $extractDir) { Remove-Item $extractDir -Recurse -Force -ErrorAction SilentlyContinue }
                Expand-Archive -Path $foundZip -DestinationPath $extractDir -Force
                $setupExe = Get-ChildItem -Path $extractDir -Recurse -Filter "setup.exe" | Select-Object -First 1
                if ($setupExe) {
                    Write-Host "Installing Realtek Driver silently (setup.exe /s)..." -ForegroundColor Cyan
                    Start-Process -FilePath $setupExe.FullName -ArgumentList "/s" -Wait
                    Write-Host "Driver installation completed!" -ForegroundColor Green
                } else {
                    Write-Host "setup.exe was not found inside the ZIP archive." -ForegroundColor Red
                }
            } elseif ($foundSetup) {
                Write-Host "Found installer: $foundSetup" -ForegroundColor Green
                Write-Host "Installing Realtek Driver silently (setup.exe /s)..." -ForegroundColor Cyan
                Start-Process -FilePath $foundSetup -ArgumentList "/s" -Wait
                Write-Host "Driver installation completed!" -ForegroundColor Green
            } else {
                Write-Host "No Realtek LAN installer (.zip or setup.exe) found in Script Folder or Downloads." -ForegroundColor Yellow
                Write-Host "Use Option 3 to download the package from Realtek first." -ForegroundColor DarkGray
            }
            Pause
        }
        "2" {
            $customPath = (Read-Host "Enter full path to Realtek .zip file or extracted folder").Trim('"')
            if (Test-Path $customPath) {
                if ($customPath -like "*.zip") {
                    $extractDir = "$env:TEMP\Realtek_LAN_Driver_Extract"
                    if (Test-Path $extractDir) { Remove-Item $extractDir -Recurse -Force -ErrorAction SilentlyContinue }
                    Expand-Archive -Path $customPath -DestinationPath $extractDir -Force
                    $setupExe = Get-ChildItem -Path $extractDir -Recurse -Filter "setup.exe" | Select-Object -First 1
                } else {
                    $setupExe = Get-ChildItem -Path $customPath -Recurse -Filter "setup.exe" | Select-Object -First 1
                }

                if ($setupExe) {
                    Write-Host "Installing Realtek Driver silently (setup.exe /s)..." -ForegroundColor Cyan
                    Start-Process -FilePath $setupExe.FullName -ArgumentList "/s" -Wait
                    Write-Host "Driver installation completed!" -ForegroundColor Green
                } else {
                    Write-Host "setup.exe was not found at the specified path." -ForegroundColor Red
                }
            } else {
                Write-Host "Invalid path specified." -ForegroundColor Red
            }
            Pause
        }
        "3" {
            Write-Host "Opening Realtek PCIe GbE Family Controller download page..." -ForegroundColor Cyan
            Start-Process "https://www.realtek.com/Download/List?cate_id=584"
            Write-Host "Tip: Download either 'Not Support Power Saving' package (NDIS or NetAdapterCx), save it to Downloads, and run Option 1." -ForegroundColor Yellow
            Pause
        }
    }
}

# =====================================================================
# FUNCTION: 19. BIOS CHECK, DIAGNOSTICS, INFO & RESTART TO BIOS
# =====================================================================
function Write-LabeledStatus {
    param(
        [string]$Label,
        [string]$Value,
        [ConsoleColor]$DefaultColor = [ConsoleColor]::White
    )
    Write-Host (" {0,-22} : " -f $Label) -ForegroundColor $DefaultColor -NoNewline

    $tokens = $Value -split '(\bEnabled\b|\bDisabled\b|\bNot Detected\b)'
    foreach ($tok in $tokens) {
        if ([string]::IsNullOrEmpty($tok)) { continue }
        if ($tok -eq "Enabled") {
            Write-Host $tok -ForegroundColor Green -NoNewline
        } elseif ($tok -eq "Disabled" -or $tok -eq "Not Detected") {
            Write-Host $tok -ForegroundColor Red -NoNewline
        } else {
            Write-Host $tok -ForegroundColor $DefaultColor -NoNewline
        }
    }
    Write-Host ""
}

function Show-BiosTuningInfo {
    Clear-Host
    Write-Host "==================================================================" -ForegroundColor Cyan
    Write-Host "                  BIOS & SYSTEM TUNING INFO                       " -ForegroundColor Cyan
    Write-Host "==================================================================" -ForegroundColor Cyan
    Write-Host "UPDATE BIOS & OPTIMIZE SETTINGS`n" -ForegroundColor White

    Write-Host "INTEL CPU" -ForegroundColor Cyan
    Write-Host "- ENABLE ram profile (XMP DOCP EXPO)"
    Write-Host "- DISABLE c-state (K CHIPS ONLY)"
    Write-Host "- ENABLE resizable bar (REBAR C.A.M)`n"

    Write-Host "AMD CPU" -ForegroundColor Cyan
    Write-Host "- ENABLE ram profile (XMP DOCP EXPO)"
    Write-Host "- ENABLE precision boost overdrive (PBO)"
    Write-Host "- ENABLE resizable bar (REBAR C.A.M)`n"

    Write-Host "DISABLE unused features (BT/WIFI/IGPU/ETC)`n" -ForegroundColor Yellow

    Write-Host "DISABLE driver installer software" -ForegroundColor Yellow
    Write-Host "- Asus armory crate"
    Write-Host "- MSI driver utility"
    Write-Host "- Gigabyte update utility"
    Write-Host "- Asrock motherboard utility`n"

    Write-Host "MAX pump and set fans to performance`n" -ForegroundColor Green

    Write-Host "ENABLE for anticheat games" -ForegroundColor Magenta
    Write-Host "- TPM"
    Write-Host "- Secure boot`n"
    Write-Host "==================================================================" -ForegroundColor Cyan
    Pause
}

function Invoke-BiosCheckAndRestart {
    while ($true) {
        Clear-Host
        Write-Host "==================================================================" -ForegroundColor Cyan
        Write-Host "                BIOS CHECK, SECURITY & OS DIAGNOSTICS             " -ForegroundColor Cyan
        Write-Host "==================================================================" -ForegroundColor Cyan

        # 1. BIOS Version & Date / Board Info / CPU Cores & RAM Speed
        $biosInfo = Get-CimInstance Win32_BIOS -ErrorAction SilentlyContinue
        $boardInfo = Get-CimInstance Win32_BaseBoard -ErrorAction SilentlyContinue
        $cpuInfo = Get-CimInstance Win32_Processor -ErrorAction SilentlyContinue | Select-Object -First 1
        $memModules = Get-CimInstance Win32_PhysicalMemory -ErrorAction SilentlyContinue

        $biosVer = if ($biosInfo.SMBIOSBIOSVersion) { $biosInfo.SMBIOSBIOSVersion } else { "Unknown" }
        $biosDateStr = if ($biosInfo.ReleaseDate) { $biosInfo.ReleaseDate.ToString("yyyy-MM-dd") } else { "Unknown" }
        $boardProd = if ($boardInfo.Product) { $boardInfo.Product } else { "Unknown" }

        $cpuName = if ($cpuInfo.Name) { $cpuInfo.Name.Trim() } else { "Unknown CPU" }
        $physCores = if ($cpuInfo.NumberOfCores) { $cpuInfo.NumberOfCores } else { "?" }
        $logProcs = if ($cpuInfo.NumberOfLogicalProcessors) { $cpuInfo.NumberOfLogicalProcessors } else { "?" }
        $cpuDisplay = "{0} ({1} Cores / {2} Threads)" -f $cpuName, $physCores, $logProcs

        $ramDisplay = "Unknown"
        if ($memModules) {
            $totalGb = [Math]::Round((($memModules | Measure-Object -Property Capacity -Sum).Sum / 1GB), 1)
            $speeds = $memModules | ForEach-Object {
                if ($_.ConfiguredClockSpeed -and $_.ConfiguredClockSpeed -gt 0) { $_.ConfiguredClockSpeed }
                elseif ($_.Speed -and $_.Speed -gt 0) { $_.Speed }
            } | Select-Object -Unique
            $speedText = if ($speeds) { ($speeds -join " / ") + " MT/s" } else { "Unknown Speed" }
            $ramDisplay = "{0} GB @ {1}" -f $totalGb, $speedText
        }

        # 2. OS Edition, Build & Display Version (e.g., Windows 11 26H2)
        $cv = Get-ItemProperty -Path "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion" -ErrorAction SilentlyContinue
        $osName = if ($cv.ProductName) { $cv.ProductName } else { (Get-CimInstance Win32_OperatingSystem -ErrorAction SilentlyContinue).Caption }
        if ($osName -like "*Windows 10*" -and [int]$cv.CurrentBuildNumber -ge 22000) {
            $osName = $osName -replace "Windows 10", "Windows 11"
        }
        $dispVer = if ($cv.DisplayVersion) { $cv.DisplayVersion } else { "" }
        $buildNum = if ($cv.CurrentBuildNumber) { "$($cv.CurrentBuildNumber).$($cv.UBR)" } else { "" }
        $osFullDisplay = ("{0} {1} (Build {2})" -f $osName.Trim(), $dispVer.Trim(), $buildNum.Trim()).Trim()

        # 3. OS Boot Mode (UEFI Boot vs CSM / Legacy) & Status
        $bootModeStatus = "Unknown"
        try {
            $bcdout = bcdedit /enum "{current}" 2>$null
            if ($bcdout -match "path\s+.*winload\.efi") {
                $bootModeStatus = "UEFI BOOT (Enabled)"
            } elseif ($bcdout -match "path\s+.*winload\.exe") {
                $bootModeStatus = "CSM / Legacy BIOS (Enabled - UEFI Not Active)"
            } else {
                $fwType = (Get-ItemProperty -Path "HKLM:\SYSTEM\CurrentControlSet\Control\SystemStartOptions" -ErrorAction SilentlyContinue).SystemStartOptions
                if ($fwType -match "UEFI") { $bootModeStatus = "UEFI BOOT (Enabled)" }
                else { $bootModeStatus = "CSM / Legacy Check Required" }
            }
        } catch {
            $bootModeStatus = "Unknown"
        }

        # 4. Secure Boot Status
        $sbStatus = "Disabled / Not Enabled"
        try {
            $sbEnabled = Confirm-SecureBootUEFI -ErrorAction Stop
            $sbStatus = if ($sbEnabled) { "Enabled (Active)" } else { "Disabled (Off)" }
        } catch {
            $sbReg = (Get-ItemProperty -Path "HKLM:\SYSTEM\CurrentControlSet\Control\SecureBoot\State" -Name "UEFISecureBootEnabled" -ErrorAction SilentlyContinue).UEFISecureBootEnabled
            if ($sbReg -eq 1) { $sbStatus = "Enabled (Active)" }
            elseif ($sbReg -eq 0) { $sbStatus = "Disabled (Off)" }
            else { $sbStatus = "Disabled / Unsupported in Current Mode" }
        }

        # 5. TPM Status (Present & Enabled/Ready)
        $tpmStatus = "Not Detected / Disabled"
        try {
            $tpm = Get-Tpm -ErrorAction Stop
            if ($tpm.TpmPresent) {
                $tpmState = @()
                $tpmState += "Present"
                $tpmState += $(if ($tpm.TpmEnabled) { "Enabled" } else { "Disabled" })
                $tpmState += $(if ($tpm.TpmActivated) { "Activated" } else { "Not Activated" })
                $tpmState += $(if ($tpm.TpmReady) { "Ready" } else { "Not Ready" })
                $tpmStatus = ($tpmState -join " | ")
            }
        } catch {
            $tpmWmi = Get-CimInstance -Namespace "root\CIMV2\Security\MicrosoftTpm" -ClassName Win32_Tpm -ErrorAction SilentlyContinue
            if ($tpmWmi) {
                $tpmStatus = ("Present | Enabled: {0} | Activated: {1}" -f $tpmWmi.IsEnabled_InitialValue, $tpmWmi.IsActivated_InitialValue)
            }
        }

        # 6. HVCI (Memory Integrity) Status
        $hvciStatus = "Disabled / Off"
        try {
            $dg = Get-CimInstance -ClassName Win32_DeviceGuard -Namespace "root\Microsoft\Windows\DeviceGuard" -ErrorAction SilentlyContinue
            $hvciReg = (Get-ItemProperty -Path "HKLM:\SYSTEM\CurrentControlSet\Control\DeviceGuard\Scenarios\HypervisorEnforcedCodeIntegrity" -Name "Enabled" -ErrorAction SilentlyContinue).Enabled
            if ($dg -and ($dg.SecurityServicesRunning -contains 2)) {
                $hvciStatus = "Enabled (Running)"
            } elseif ($hvciReg -eq 1) {
                $hvciStatus = "Enabled (Configured)"
            } elseif ($hvciReg -eq 0) {
                $hvciStatus = "Disabled (Off)"
            }
        } catch {}

        Write-Host (" Motherboard / BIOS Ver : {0} | BIOS: {1} ({2})" -f $boardProd, $biosVer, $biosDateStr) -ForegroundColor White
        Write-Host (" CPU & Core Count       : {0}" -f $cpuDisplay) -ForegroundColor White
        Write-Host (" Memory (RAM) Speed     : {0}" -f $ramDisplay) -ForegroundColor White
        Write-Host (" Operating System       : {0}" -f $osFullDisplay) -ForegroundColor Cyan
        Write-LabeledStatus -Label "OS Boot Mode" -Value $bootModeStatus -DefaultColor White
        Write-LabeledStatus -Label "TPM Status" -Value $tpmStatus -DefaultColor White
        Write-LabeledStatus -Label "Secure Boot Status" -Value $sbStatus -DefaultColor White
        Write-LabeledStatus -Label "HVCI (Memory Integrity)" -Value $hvciStatus -DefaultColor White
        Write-Host "------------------------------------------------------------------" -ForegroundColor DarkGray
        Write-Host " [I]  Info (BIOS Update & Optimization Guide)" -ForegroundColor Cyan
        Write-Host " [R]  Restart Directly to BIOS (UEFI Firmware)" -ForegroundColor Red
        Write-Host " [B]  Back to Main Menu" -ForegroundColor White
        Write-Host "==================================================================" -ForegroundColor Cyan

        $act = (Read-Host "Select option (I, R, or B)").Trim().ToUpper()
        switch ($act) {
            "B" { return }
            "I" { Show-BiosTuningInfo }
            "R" {
                cmd /c "reg add `"HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion\PasswordLess\Device`" /v `"DevicePasswordLessBuildVersion`" /t REG_DWORD /d `"0`" /f >nul 2>&1"
                Write-Host "Restarting to BIOS..." -ForegroundColor Red
                Start-Sleep -Seconds 1
                cmd /c C:\Windows\System32\shutdown.exe /r /fw /t 0
                return
            }
            default {
                Write-Host "Invalid choice." -ForegroundColor Red
                Start-Sleep -Seconds 1
            }
        }
    }
}

# =====================================================================
# FUNCTION: 19. STATUS CHECK (CURRENT TWEAK STATE)
# =====================================================================
function Invoke-StatusCheck {
    Clear-Host
    Write-Host "==========================================================" -ForegroundColor Cyan
    Write-Host "           CURRENT SYSTEM TUNING STATUS CHECK             " -ForegroundColor Cyan
    Write-Host "==========================================================" -ForegroundColor Cyan

    # 1. GPU MSI Mode
    $gpuDevices = Get-PnpDevice -Class Display -ErrorAction SilentlyContinue
    foreach ($gpu in $gpuDevices) {
        $regPath = "Registry::HKLM\SYSTEM\CurrentControlSet\Enum\$($gpu.InstanceId)\Device Parameters\Interrupt Management\MessageSignaledInterruptProperties"
        $msiVal = (Get-ItemProperty -Path $regPath -Name "MSISupported" -ErrorAction SilentlyContinue).MSISupported
        Write-Host ("GPU MSI Mode ({0}): {1}" -f $gpu.FriendlyName, $(if ($msiVal -eq 1) { "Enabled (1)" } else { "Default/Off ($msiVal)" })) -ForegroundColor White
    }

    # 2. HAGS
    $hagsVal = (Get-ItemProperty -Path "HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers" -Name "HwSchMode" -ErrorAction SilentlyContinue).HwSchMode
    Write-Host ("HAGS (HwSchMode)           : {0}" -f $(if ($hagsVal -eq 2) { "Enabled (2)" } else { "Default/Off ($hagsVal)" })) -ForegroundColor White

    # 3. Win32PrioritySeparation
    $prioVal = (Get-ItemProperty -Path "HKLM:\SYSTEM\CurrentControlSet\Control\PriorityControl" -Name "Win32PrioritySeparation" -ErrorAction SilentlyContinue).Win32PrioritySeparation
    Write-Host ("Win32PrioritySeparation    : 0x{0:X} ({0})" -f $prioVal) -ForegroundColor White

    # 4. Active Power Plan
    $activePlan = (powercfg /getactivescheme) -replace 'Power Scheme GUID:\s*', ''
    Write-Host "Active Power Plan          : $activePlan" -ForegroundColor White

    # 5. Timer Resolution Service (STR)
    $strSvc = Get-Service -Name "STR" -ErrorAction SilentlyContinue
    Write-Host ("STR Timer Service          : {0}" -f $(if ($strSvc) { "$($strSvc.Status) [$($strSvc.StartType)]" } else { "Not Installed" })) -ForegroundColor White

    # 6. SysMain
    $sysMain = Get-Service -Name "SysMain" -ErrorAction SilentlyContinue
    Write-Host ("SysMain (Superfetch)       : {0}" -f $(if ($sysMain) { "$($sysMain.Status) [$($sysMain.StartType)]" } else { "Not Found" })) -ForegroundColor White

    # 7. BITS & Xbox Gaming Services
    $bitsSvc = Get-Service -Name "BITS" -ErrorAction SilentlyContinue
    $gsSvc = Get-Service -Name "GamingServices" -ErrorAction SilentlyContinue
    Write-Host ("BITS Service               : {0}" -f $(if ($bitsSvc) { "$($bitsSvc.Status) [$($bitsSvc.StartType)]" } else { "Not Found" })) -ForegroundColor White
    Write-Host ("Xbox GamingServices        : {0}" -f $(if ($gsSvc) { "$($gsSvc.Status) [$($gsSvc.StartType)]" } else { "Not Installed" })) -ForegroundColor White

    # 8. Input Queue Size
    $mouQ = (Get-ItemProperty -Path "HKLM:\SYSTEM\CurrentControlSet\Services\mouclass\Parameters" -Name "MouseDataQueueSize" -ErrorAction SilentlyContinue).MouseDataQueueSize
    $kbdQ = (Get-ItemProperty -Path "HKLM:\SYSTEM\CurrentControlSet\Services\kbdclass\Parameters" -Name "KeyboardDataQueueSize" -ErrorAction SilentlyContinue).KeyboardDataQueueSize
    Write-Host ("Input Queue (Mouse / Kbd)  : {0} / {1}" -f $(if ($mouQ) { $mouQ } else { "Default" }), $(if ($kbdQ) { $kbdQ } else { "Default" })) -ForegroundColor White

    # 9. Windows Updates Pause
    $pauseExp = (Get-ItemProperty -Path "HKLM:\SOFTWARE\Microsoft\WindowsUpdate\UX\Settings" -Name "PauseUpdatesExpiryTime" -ErrorAction SilentlyContinue).PauseUpdatesExpiryTime
    Write-Host ("Windows Updates Paused     : {0}" -f $(if ($pauseExp) { "Yes (Until $pauseExp)" } else { "No (Active)" })) -ForegroundColor White

    # 10. NVIDIA DisableDynamicPstate & DisableASyncPstates
    $nvClassPath = "Registry::HKLM\SYSTEM\CurrentControlSet\Control\Class\{4d36e968-e325-11ce-bfc1-08002be10318}"
    $nvSubkeys = Get-ChildItem -Path $nvClassPath -Force -ErrorAction SilentlyContinue | Where-Object { $_.Name -notlike '*Configuration' }
    $dynVals = @()
    $asyncVals = @()
    foreach ($k in $nvSubkeys) {
        $props = Get-ItemProperty -Path $k.PSPath -ErrorAction SilentlyContinue
        if ($null -ne $props.DisableDynamicPstate) { $dynVals += "$($k.PSChildName)=$($props.DisableDynamicPstate)" }
        if ($null -ne $props.DisableASyncPstates)  { $asyncVals += "$($k.PSChildName)=$($props.DisableASyncPstates)" }
    }
    Write-Host ("DisableDynamicPstate       : {0}" -f $(if ($dynVals.Count -gt 0) { $dynVals -join ", " } else { "Not Set (Default)" })) -ForegroundColor White
    Write-Host ("DisableASyncPstates        : {0}" -f $(if ($asyncVals.Count -gt 0) { $asyncVals -join ", " } else { "Not Set (Default)" })) -ForegroundColor White

    Write-Host "==========================================================" -ForegroundColor Cyan
    Pause
}



# =====================================================================
# FUNCTION: 25. TELEMETRY & DIAGNOSTIC TASKS TOGGLE (STANDALONE)
# =====================================================================
function Invoke-TelemetryToggle {
    param([int]$Option)
    Clear-Host

    $ceipTasks = @(
        "\Microsoft\Windows\Application Experience\Microsoft Compatibility Appraiser",
        "\Microsoft\Windows\Application Experience\ProgramDataUpdater",
        "\Microsoft\Windows\Autochk\Proxy",
        "\Microsoft\Windows\Customer Experience Improvement Program\Consolidator",
        "\Microsoft\Windows\Customer Experience Improvement Program\UsbCeip",
        "\Microsoft\Windows\DiskDiagnostic\Microsoft-Windows-DiskDiagnosticDataCollector"
    )

    if ($Option -eq 1) {
        Write-Host "Disabling Windows Telemetry & Diagnostic Scheduled Tasks..." -ForegroundColor Cyan
        cmd /c "reg add `"HKLM\SOFTWARE\Policies\Microsoft\Windows\DataCollection`" /v `"AllowTelemetry`" /t REG_DWORD /d `"0`" /f >nul 2>&1"
        foreach ($t in $ceipTasks) {
            $parts = $t.TrimStart('\').Split('\')
            $taskName = $parts[-1]
            $taskPath = "\" + ($parts[0..($parts.Length-2)] -join '\') + "\"
            Disable-ScheduledTask -TaskName $taskName -TaskPath $taskPath -ErrorAction SilentlyContinue | Out-Null
        }
        Write-Host " -> Telemetry policy & scheduled tasks updated." -ForegroundColor Green
    } else {
        Write-Host "Restoring Windows Telemetry & Diagnostic Scheduled Tasks..." -ForegroundColor Yellow
        cmd /c "reg delete `"HKLM\SOFTWARE\Policies\Microsoft\Windows\DataCollection`" /v `"AllowTelemetry`" /f >nul 2>&1"
        foreach ($t in $ceipTasks) {
            $parts = $t.TrimStart('\').Split('\')
            $taskName = $parts[-1]
            $taskPath = "\" + ($parts[0..($parts.Length-2)] -join '\') + "\"
            Enable-ScheduledTask -TaskName $taskName -TaskPath $taskPath -ErrorAction SilentlyContinue | Out-Null
        }
        Write-Host " -> Telemetry defaults restored." -ForegroundColor Green
    }
    Pause
}

# =====================================================================
# FUNCTION: 26. NVMe TRIM & STORAGE HEALTH CHECK (STANDALONE)
# =====================================================================
function Invoke-NvmeTrimAndHealth {
    Clear-Host
    Write-Host "Running NVMe / SSD TRIM Optimization & Storage Health Check..." -ForegroundColor Cyan

    Get-PhysicalDisk -ErrorAction SilentlyContinue | Format-Table FriendlyName, MediaType, BusType, HealthStatus, OperationalStatus, Size -AutoSize

    Write-Host "Optimizing SSD/NVMe Volumes (ReTrim)..." -ForegroundColor Cyan
    Optimize-Volume -DriveLetter C -ReTrim -Verbose -ErrorAction SilentlyContinue
    Write-Host "`n -> Storage optimization completed." -ForegroundColor Green
    Pause
}

# =====================================================================
# FUNCTION: 27. FULL SAFE REVERT (1-16, 21, 23 DEFAULTS)
# =====================================================================
function Invoke-FullSafeRevert {
    Clear-Host
    Write-Host "==========================================================" -ForegroundColor Yellow
    Write-Host "     RESTORING EXTENDED TUNING OPTIONS TO WINDOWS DEFAULT   " -ForegroundColor Yellow
    Write-Host "==========================================================" -ForegroundColor Yellow

    Invoke-MsiMode -State 0 -Silent
    Invoke-MpoOptimizations -Enable $true -Silent
    Invoke-FlipQueue -Option 2 -Silent
    Invoke-DevicePowerSavings -DisableSavings $false -Silent
    Invoke-NetworkPowerSavings -DisableSavings $false -Silent
    Invoke-PowerPlanConfig -Option 2 -Silent
    Invoke-TimerResolution -Option 2 -Silent
    Invoke-ScriptSettings -Enable $false -Silent
    Invoke-NvidiaSettings -Option 2 -Silent
    Invoke-MMAgentConfig -Option 2 -Silent
    Invoke-HagsNvmeAndServices -Option 2 -Silent
    Invoke-InputQueueAndTcpTweaks -Option 2 -Silent
    Invoke-PauseWindowsUpdates -Option 2 -Silent
    Invoke-HardwareAndPolicyTweaks -Option 2 -Silent

    cmd /c "bcdedit /deletevalue useplatformclock >nul 2>&1"
    cmd /c "bcdedit /deletevalue disabledynamictick >nul 2>&1"
    cmd /c "bcdedit /deletevalue tscsyncpolicy >nul 2>&1"

    Set-ItemProperty -Path "HKCU:\Control Panel\Desktop" -Name "MenuShowDelay" -Value "400" -Type String -Force -ErrorAction SilentlyContinue
    Set-ItemProperty -Path "HKCU:\Control Panel\Desktop\WindowMetrics" -Name "MinAnimate" -Value "1" -Type String -Force -ErrorAction SilentlyContinue
    Set-ItemProperty -Path "HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced" -Name "TaskbarAnimations" -Value 1 -Type DWord -Force -ErrorAction SilentlyContinue

    Write-Host "`nExtended tuning defaults restored. A reboot is recommended." -ForegroundColor Green
    Pause
}

# =====================================================================
# FUNCTION: 20. SHADER CACHE & TEMP CLEANUP (STANDALONE)
# =====================================================================
function Invoke-ShaderCacheCleanup {
    Clear-Host
    Write-Host "Cleaning GPU Shader Caches & Temporary Files..." -ForegroundColor Cyan

    $cachePaths = @(
        "$env:LOCALAPPDATA\NVIDIA\DXCache",
        "$env:LOCALAPPDATA\NVIDIA\GLCache",
        "$env:LOCALAPPDATA\D3DSCache",
        "$env:TEMP"
    )

    foreach ($p in $cachePaths) {
        if (Test-Path $p) {
            try {
                Get-ChildItem -Path $p -Force -ErrorAction SilentlyContinue | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
                Write-Host " -> Cleaned: $p" -ForegroundColor Green
            } catch {
                Write-Host " -> Skipped locked files in: $p" -ForegroundColor Yellow
            }
        }
    }

    Write-Host "`nDone. Shader cache & temp cleanup completed." -ForegroundColor Green
    Pause
}

# =====================================================================
# FUNCTION: 21. BCDEDIT CLOCK & TIMER POLICY (STANDALONE)
# =====================================================================
function Invoke-BcdClockTweaks {
    param([int]$Option)
    Clear-Host

    if ($Option -eq 1) {
        Write-Host "Applying Low-Overhead BCD Timer Settings (useplatformclock no / disabledynamictick yes)..." -ForegroundColor Cyan
        cmd /c "bcdedit /deletevalue useplatformclock >nul 2>&1"
        cmd /c "bcdedit /set disabledynamictick yes >nul 2>&1"
        cmd /c "bcdedit /set tscsyncpolicy Enhanced >nul 2>&1"
        Write-Host " -> BCD timer settings applied. Reboot required to take effect." -ForegroundColor Green
    } else {
        Write-Host "Restoring Default BCD Timer Settings..." -ForegroundColor Yellow
        cmd /c "bcdedit /deletevalue useplatformclock >nul 2>&1"
        cmd /c "bcdedit /deletevalue disabledynamictick >nul 2>&1"
        cmd /c "bcdedit /deletevalue tscsyncpolicy >nul 2>&1"
        Write-Host " -> BCD defaults restored. Reboot required to take effect." -ForegroundColor Green
    }
    Pause
}

# =====================================================================
# FUNCTION: 22. DNS & NETWORK STACK REFRESH (STANDALONE)
# =====================================================================
function Invoke-NetworkStackRefresh {
    Clear-Host
    Write-Host "Refreshing DNS Cache, ARP Table & Network Resolvers..." -ForegroundColor Cyan
    cmd /c "ipconfig /flushdns >nul 2>&1"
    cmd /c "arp -d * >nul 2>&1"
    cmd /c "nbtstat -R >nul 2>&1"
    cmd /c "nbtstat -RR >nul 2>&1"
    Write-Host " -> DNS cache & resolver tables refreshed." -ForegroundColor Green
    Pause
}

# =====================================================================
# FUNCTION: 23. VISUAL & EXPLORER RESPONSIVENESS TWEAKS (STANDALONE)
# =====================================================================
function Invoke-VisualResponsiveness {
    param([int]$Option)
    Clear-Host

    if ($Option -eq 1) {
        Write-Host "Applying Fast Menu & Animation Responsiveness..." -ForegroundColor Cyan
        Set-ItemProperty -Path "HKCU:\Control Panel\Desktop" -Name "MenuShowDelay" -Value "0" -Type String -Force -ErrorAction SilentlyContinue
        Set-ItemProperty -Path "HKCU:\Control Panel\Desktop\WindowMetrics" -Name "MinAnimate" -Value "0" -Type String -Force -ErrorAction SilentlyContinue
        Set-ItemProperty -Path "HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced" -Name "TaskbarAnimations" -Value 0 -Type DWord -Force -ErrorAction SilentlyContinue
        Write-Host " -> Explorer animation delays minimized." -ForegroundColor Green
    } else {
        Write-Host "Restoring Default Explorer Animations..." -ForegroundColor Yellow
        Set-ItemProperty -Path "HKCU:\Control Panel\Desktop" -Name "MenuShowDelay" -Value "400" -Type String -Force -ErrorAction SilentlyContinue
        Set-ItemProperty -Path "HKCU:\Control Panel\Desktop\WindowMetrics" -Name "MinAnimate" -Value "1" -Type String -Force -ErrorAction SilentlyContinue
        Set-ItemProperty -Path "HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced" -Name "TaskbarAnimations" -Value 1 -Type DWord -Force -ErrorAction SilentlyContinue
        Write-Host " -> Defaults restored." -ForegroundColor Green
    }
    Pause
}

# =====================================================================
# FUNCTION: 24. REVERT CORE TWEAKS (1 TO 15 SAFE RESTORE)
# =====================================================================
function Invoke-RevertCoreTweaks {
    Clear-Host
    Write-Host "==========================================================" -ForegroundColor Yellow
    Write-Host "        RESTORING DEFAULT WINDOWS SETTINGS (1 TO 15)      " -ForegroundColor Yellow
    Write-Host "==========================================================" -ForegroundColor Yellow

    Invoke-MsiMode -State 0 -Silent
    Invoke-MpoOptimizations -Enable $true -Silent
    Invoke-FlipQueue -Option 2 -Silent
    Invoke-DevicePowerSavings -DisableSavings $false -Silent
    Invoke-NetworkPowerSavings -DisableSavings $false -Silent
    Invoke-PowerPlanConfig -Option 2 -Silent
    Invoke-TimerResolution -Option 2 -Silent
    Invoke-ScriptSettings -Enable $false -Silent
    Invoke-NvidiaSettings -Option 2 -Silent
    Invoke-MMAgentConfig -Option 2 -Silent
    Invoke-HagsNvmeAndServices -Option 2 -Silent
    Invoke-InputQueueAndTcpTweaks -Option 2 -Silent
    Invoke-PauseWindowsUpdates -Option 2 -Silent
    Invoke-GameBarAndDvrTweaks -Option 2 -Silent
    Invoke-NetworkSchedulingTweaks -Option 2 -Silent

    Write-Host "`nCore tweaks (1 to 16) reverted to defaults. Restart advised." -ForegroundColor Green
    Pause
}



# =====================================================================
# SEPARATE MENU: EXTRA TWEAKS PACK (NON-DUPLICATE FROM SCREENSHOTS)
# =====================================================================
function Invoke-ExtraTweaksPackMenu {
    while ($true) {
        Clear-Host
        Write-Host "==================================================================" -ForegroundColor Magenta
        Write-Host "           EXTRA TWEAKS PACK (STANDALONE SUB-MENU)                " -ForegroundColor Magenta
        Write-Host "==================================================================" -ForegroundColor Magenta
        Write-Host " [A] / [ALL]  Apply ALL Extra Tweaks in This Menu (1 - 10)" -ForegroundColor Green
        Write-Host "------------------------------------------------------------------" -ForegroundColor DarkGray
        Write-Host " [Performance, Input & Memory]" -ForegroundColor Cyan
        Write-Host "  1. Optimize Multimedia Scheduler (MMCSS)"
        Write-Host "  2. Optimize Keyboard Repeat Rate & Delay"
        Write-Host "  3. Consolidate Service Hosts (SvcHost Split RAM)"
        Write-Host "  4. Disable Accessibility Keyboard Hotkeys (Sticky/Filter)"
        Write-Host "  5. Lift WebDAV 50 MB File Limit (to 4 GB)"
        Write-Host "------------------------------------------------------------------" -ForegroundColor DarkGray
        Write-Host " [Privacy, Telemetry & Bloatware]" -ForegroundColor Cyan
        Write-Host "  7. Privacy, Telemetry & Bloatware Pack (All-in-One)"
        Write-Host "------------------------------------------------------------------" -ForegroundColor DarkGray
        Write-Host " [UI, Explorer & Start Menu]" -ForegroundColor Cyan
        Write-Host "  8. Speed Up Explorer & Disable Visual Effects"
        Write-Host "  9. Disable M365 Settings Ads & Hide Start Recommended"
        Write-Host " 10. Disable Maps Auto-Update & SpyNet Auto-Sample"
        Write-Host "------------------------------------------------------------------" -ForegroundColor DarkGray
        Write-Host " [R]  Revert All Extra Tweaks in This Menu to Default" -ForegroundColor Yellow
        Write-Host " [B]  Back to Main Menu" -ForegroundColor White
        Write-Host "==================================================================" -ForegroundColor Magenta

        $subChoice = Read-Host "Select option (A / ALL, 1-10, R, or B)"
        switch ($subChoice.ToUpper()) {
            "B" { return }
            { $_ -in @("A", "ALL", "0") } {
                Clear-Host
                Write-Host "Applying All Extra Tweaks (1-10)..." -ForegroundColor Green
                for ($k = 1; $k -le 16; $k++) {
                    Invoke-ExtraTweaksAction -Id $k -Silent
                }
                Write-Host "`nAll Extra Tweaks (1-10) applied successfully!" -ForegroundColor Green
                Pause
            }
            "R" {
                Clear-Host
                Write-Host "Reverting All Extra Tweaks (1-10) to Windows Defaults..." -ForegroundColor Yellow
                for ($k = 1; $k -le 16; $k++) {
                    Invoke-ExtraTweaksAction -Id $k -Revert -Silent
                }
                Write-Host "`nAll Extra Tweaks reverted to defaults!" -ForegroundColor Green
                Pause
            }
            default {
                $num = 0
                if ([int]::TryParse($subChoice, [ref]$num) -and $num -ge 1 -and $num -le 10) {
                    Clear-Host
                    Write-Host "1. Apply Option #$num"
                    Write-Host "2. Revert Option #$num to Default"
                    $act = Read-Host "Choice (1-2)"
                    if ($act -in @("1", "2")) {
                        $isRev = ($act -eq "2")
                        if ($num -eq 7) {
                            for ($pid = 7; $pid -le 13; $pid++) {
                                Invoke-ExtraTweaksAction -Id $pid -Revert:$isRev -Silent
                            }
                            Write-Host ("Done (" + $(if ($isRev) { "Reverted" } else { "Applied" }) + ").") -ForegroundColor Green
                            Pause
                        } elseif ($num -eq 8) {
                            Invoke-ExtraTweaksAction -Id 14 -Revert:$isRev
                        } elseif ($num -eq 9) {
                            Invoke-ExtraTweaksAction -Id 15 -Revert:$isRev
                        } elseif ($num -eq 10) {
                            Invoke-ExtraTweaksAction -Id 16 -Revert:$isRev
                        } else {
                            Invoke-ExtraTweaksAction -Id $num -Revert:$isRev
                        }
                    }
                } else {
                    Write-Host "Invalid choice." -ForegroundColor Red
                    Start-Sleep -Seconds 1
                }
            }
        }
    }
}


function Invoke-ExtraTweaksAction {
    param([int]$Id, [switch]$Revert, [switch]$Silent)

    switch ($Id) {
        1 {
            # Optimize Multimedia Scheduler (MMCSS)
            $mmPath = "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile"
            $gamePath = "$mmPath\Tasks\Games"
            if (-not $Revert) {
                Set-ItemProperty -Path $mmPath -Name "NetworkThrottlingIndex" -Value 0xffffffff -Type DWord -Force -ErrorAction SilentlyContinue
                Set-ItemProperty -Path $mmPath -Name "SystemResponsiveness" -Value 10 -Type DWord -Force -ErrorAction SilentlyContinue
                if (!(Test-Path $gamePath)) { New-Item -Path $gamePath -Force -ErrorAction SilentlyContinue | Out-Null }
                Set-ItemProperty -Path $gamePath -Name "GPU Priority" -Value 8 -Type DWord -Force -ErrorAction SilentlyContinue
                Set-ItemProperty -Path $gamePath -Name "Priority" -Value 6 -Type DWord -Force -ErrorAction SilentlyContinue
                Set-ItemProperty -Path $gamePath -Name "Scheduling Category" -Value "High" -Type String -Force -ErrorAction SilentlyContinue
                Set-ItemProperty -Path $gamePath -Name "SFIO Priority" -Value "High" -Type String -Force -ErrorAction SilentlyContinue
            } else {
                Set-ItemProperty -Path $mmPath -Name "NetworkThrottlingIndex" -Value 10 -Type DWord -Force -ErrorAction SilentlyContinue
                Set-ItemProperty -Path $mmPath -Name "SystemResponsiveness" -Value 20 -Type DWord -Force -ErrorAction SilentlyContinue
                if (Test-Path $gamePath) {
                    Set-ItemProperty -Path $gamePath -Name "Priority" -Value 2 -Type DWord -Force -ErrorAction SilentlyContinue
                    Set-ItemProperty -Path $gamePath -Name "Scheduling Category" -Value "Medium" -Type String -Force -ErrorAction SilentlyContinue
                }
            }
        }
        2 {
            # Optimize Keyboard Repeat
            $kbd = "HKCU:\Control Panel\Keyboard"
            if (-not $Revert) {
                Set-ItemProperty -Path $kbd -Name "KeyboardDelay" -Value "0" -Type String -Force -ErrorAction SilentlyContinue
                Set-ItemProperty -Path $kbd -Name "KeyboardSpeed" -Value "31" -Type String -Force -ErrorAction SilentlyContinue
            } else {
                Set-ItemProperty -Path $kbd -Name "KeyboardDelay" -Value "1" -Type String -Force -ErrorAction SilentlyContinue
                Set-ItemProperty -Path $kbd -Name "KeyboardSpeed" -Value "31" -Type String -Force -ErrorAction SilentlyContinue
            }
        }
        3 {
            # Consolidate Service Hosts
            $ctrl = "HKLM:\SYSTEM\CurrentControlSet\Control"
            if (-not $Revert) {
                $ramKB = [math]::Round((Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory / 1KB)
                Set-ItemProperty -Path $ctrl -Name "SvcHostSplitThresholdInKB" -Value $ramKB -Type DWord -Force -ErrorAction SilentlyContinue
            } else {
                Set-ItemProperty -Path $ctrl -Name "SvcHostSplitThresholdInKB" -Value 3670016 -Type DWord -Force -ErrorAction SilentlyContinue
            }
        }
        4 {
            # Disable Accessibility Keyboard Hotkeys
            if (-not $Revert) {
                Set-ItemProperty -Path "HKCU:\Control Panel\Accessibility\StickyKeys" -Name "Flags" -Value "506" -Type String -Force -ErrorAction SilentlyContinue
                Set-ItemProperty -Path "HKCU:\Control Panel\Accessibility\Keyboard Response" -Name "Flags" -Value "122" -Type String -Force -ErrorAction SilentlyContinue
                Set-ItemProperty -Path "HKCU:\Control Panel\Accessibility\ToggleKeys" -Name "Flags" -Value "58" -Type String -Force -ErrorAction SilentlyContinue
            } else {
                Set-ItemProperty -Path "HKCU:\Control Panel\Accessibility\StickyKeys" -Name "Flags" -Value "510" -Type String -Force -ErrorAction SilentlyContinue
                Set-ItemProperty -Path "HKCU:\Control Panel\Accessibility\Keyboard Response" -Name "Flags" -Value "126" -Type String -Force -ErrorAction SilentlyContinue
                Set-ItemProperty -Path "HKCU:\Control Panel\Accessibility\ToggleKeys" -Name "Flags" -Value "62" -Type String -Force -ErrorAction SilentlyContinue
            }
        }
        5 {
            # Lift WebDAV 50 MB limit -> 4 GB
            $webcl = "HKLM:\SYSTEM\CurrentControlSet\Services\WebClient\Parameters"
            if (Test-Path $webcl) {
                if (-not $Revert) {
                    Set-ItemProperty -Path $webcl -Name "FileSizeLimitInBytes" -Value 0xffffffff -Type DWord -Force -ErrorAction SilentlyContinue
                } else {
                    Set-ItemProperty -Path $webcl -Name "FileSizeLimitInBytes" -Value 50000000 -Type DWord -Force -ErrorAction SilentlyContinue
                }
            }
        }
        6 {
            # Disable NVIDIA Dynamic & Async P-States
            $classPath = "Registry::HKLM\SYSTEM\CurrentControlSet\Control\Class\{4d36e968-e325-11ce-bfc1-08002be10318}"
            $subkeys = Get-ChildItem -Path $classPath -Force -ErrorAction SilentlyContinue
            foreach ($key in $subkeys) {
                if ($key.Name -notlike '*Configuration') {
                    if (-not $Revert) {
                        reg add "$($key.Name)" /v "DisableDynamicPstate" /t REG_DWORD /d "1" /f | Out-Null
                        reg add "$($key.Name)" /v "DisableASyncPstates" /t REG_DWORD /d "1" /f | Out-Null
                    } else {
                        reg delete "$($key.Name)" /v "DisableDynamicPstate" /f 2>$null | Out-Null
                        reg delete "$($key.Name)" /v "DisableASyncPstates" /f 2>$null | Out-Null
                    }
                }
            }
        }
        7 {
            # Disable Ads, Cloud Content & Block Preinstalled Bloatware
            $cdm = "HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager"
            $cloudPol = "HKLM:\SOFTWARE\Policies\Microsoft\Windows\CloudContent"
            if (-not $Revert) {
                if (!(Test-Path $cloudPol)) { New-Item -Path $cloudPol -Force -ErrorAction SilentlyContinue | Out-Null }
                Set-ItemProperty -Path $cloudPol -Name "DisableWindowsConsumerFeatures" -Value 1 -Type DWord -Force -ErrorAction SilentlyContinue
                Set-ItemProperty -Path $cloudPol -Name "DisableSoftLanding" -Value 1 -Type DWord -Force -ErrorAction SilentlyContinue
                if (Test-Path $cdm) {
                    $vals = @("SilentInstalledAppsEnabled","PreInstalledAppsEnabled","PreInstalledAppsEverEnabled","OemPreInstalledAppsEnabled","ContentDeliveryAllowed","SubscribedContent-338388Enabled","SubscribedContent-338389Enabled","SubscribedContent-338393Enabled","SubscribedContent-353694Enabled","SubscribedContent-353696Enabled","SystemPaneSuggestionsEnabled","SoftLandingEnabled")
                    foreach ($v in $vals) { Set-ItemProperty -Path $cdm -Name $v -Value 0 -Type DWord -Force -ErrorAction SilentlyContinue }
                }
            } else {
                Remove-ItemProperty -Path $cloudPol -Name "DisableWindowsConsumerFeatures" -ErrorAction SilentlyContinue
                Remove-ItemProperty -Path $cloudPol -Name "DisableSoftLanding" -ErrorAction SilentlyContinue
                if (Test-Path $cdm) {
                    $vals = @("SilentInstalledAppsEnabled","PreInstalledAppsEnabled","ContentDeliveryAllowed","SystemPaneSuggestionsEnabled","SoftLandingEnabled")
                    foreach ($v in $vals) { Set-ItemProperty -Path $cdm -Name $v -Value 1 -Type DWord -Force -ErrorAction SilentlyContinue }
                }
            }
        }
        8 {
            # Disable News & Interests / Widgets
            $dsh = "HKLM:\SOFTWARE\Policies\Microsoft\Dsh"
            $feeds = "HKLM:\SOFTWARE\Policies\Microsoft\Windows\Windows Feeds"
            if (-not $Revert) {
                if (!(Test-Path $dsh)) { New-Item -Path $dsh -Force -ErrorAction SilentlyContinue | Out-Null }
                if (!(Test-Path $feeds)) { New-Item -Path $feeds -Force -ErrorAction SilentlyContinue | Out-Null }
                Set-ItemProperty -Path $dsh -Name "AllowNewsAndInterests" -Value 0 -Type DWord -Force -ErrorAction SilentlyContinue
                Set-ItemProperty -Path $feeds -Name "EnableFeeds" -Value 0 -Type DWord -Force -ErrorAction SilentlyContinue
            } else {
                Remove-ItemProperty -Path $dsh -Name "AllowNewsAndInterests" -ErrorAction SilentlyContinue
                Remove-ItemProperty -Path $feeds -Name "EnableFeeds" -ErrorAction SilentlyContinue
            }
        }
        9 {
            # Disable Activity History, Location & Find My Device
            $sysPol = "HKLM:\SOFTWARE\Policies\Microsoft\Windows\System"
            $locPol = "HKLM:\SOFTWARE\Policies\Microsoft\Windows\LocationAndSensors"
            $fmdPol = "HKLM:\SOFTWARE\Policies\Microsoft\FindMyDevice"
            if (-not $Revert) {
                foreach ($p in @($sysPol, $locPol, $fmdPol)) { if (!(Test-Path $p)) { New-Item -Path $p -Force -ErrorAction SilentlyContinue | Out-Null } }
                Set-ItemProperty -Path $sysPol -Name "EnableActivityFeed" -Value 0 -Type DWord -Force -ErrorAction SilentlyContinue
                Set-ItemProperty -Path $sysPol -Name "PublishUserActivities" -Value 0 -Type DWord -Force -ErrorAction SilentlyContinue
                Set-ItemProperty -Path $sysPol -Name "UploadUserActivities" -Value 0 -Type DWord -Force -ErrorAction SilentlyContinue
                Set-ItemProperty -Path $locPol -Name "DisableLocation" -Value 1 -Type DWord -Force -ErrorAction SilentlyContinue
                Set-ItemProperty -Path $fmdPol -Name "AllowFindMyDevice" -Value 0 -Type DWord -Force -ErrorAction SilentlyContinue
            } else {
                Remove-ItemProperty -Path $sysPol -Name "EnableActivityFeed" -ErrorAction SilentlyContinue
                Remove-ItemProperty -Path $sysPol -Name "PublishUserActivities" -ErrorAction SilentlyContinue
                Remove-ItemProperty -Path $sysPol -Name "UploadUserActivities" -ErrorAction SilentlyContinue
                Remove-ItemProperty -Path $locPol -Name "DisableLocation" -ErrorAction SilentlyContinue
                Remove-ItemProperty -Path $fmdPol -Name "AllowFindMyDevice" -ErrorAction SilentlyContinue
            }
        }
        10 {
            # Disable Delivery Optimization (P2P)
            $doPol = "HKLM:\SOFTWARE\Policies\Microsoft\Windows\DeliveryOptimization"
            if (-not $Revert) {
                if (!(Test-Path $doPol)) { New-Item -Path $doPol -Force -ErrorAction SilentlyContinue | Out-Null }
                Set-ItemProperty -Path $doPol -Name "DODownloadMode" -Value 0 -Type DWord -Force -ErrorAction SilentlyContinue
            } else {
                Remove-ItemProperty -Path $doPol -Name "DODownloadMode" -ErrorAction SilentlyContinue
            }
        }
        11 {
            # Disable Error Reporting & Background AutoLoggers
            $werPol = "HKLM:\SOFTWARE\Policies\Microsoft\Windows\Windows Error Reporting"
            $autoLoggers = @("Diagtrack-Listener", "SQMLogger")
            if (-not $Revert) {
                if (!(Test-Path $werPol)) { New-Item -Path $werPol -Force -ErrorAction SilentlyContinue | Out-Null }
                Set-ItemProperty -Path $werPol -Name "Disabled" -Value 1 -Type DWord -Force -ErrorAction SilentlyContinue
                Stop-Service -Name "WerSvc" -Force -ErrorAction SilentlyContinue
                Set-Service -Name "WerSvc" -StartupType Disabled -ErrorAction SilentlyContinue
                foreach ($al in $autoLoggers) {
                    $alPath = "HKLM:\SYSTEM\CurrentControlSet\Control\WMI\Autologger\$al"
                    if (Test-Path $alPath) { Set-ItemProperty -Path $alPath -Name "Start" -Value 0 -Type DWord -Force -ErrorAction SilentlyContinue }
                }
            } else {
                Remove-ItemProperty -Path $werPol -Name "Disabled" -ErrorAction SilentlyContinue
                Set-Service -Name "WerSvc" -StartupType Manual -ErrorAction SilentlyContinue
                foreach ($al in $autoLoggers) {
                    $alPath = "HKLM:\SYSTEM\CurrentControlSet\Control\WMI\Autologger\$al"
                    if (Test-Path $alPath) { Set-ItemProperty -Path $alPath -Name "Start" -Value 1 -Type DWord -Force -ErrorAction SilentlyContinue }
                }
            }
        }
        12 {
            # Disable Cortana, Web Search & Windows Copilot
            $searchPol = "HKLM:\SOFTWARE\Policies\Microsoft\Windows\Windows Search"
            $copPol = "HKCU:\Software\Policies\Microsoft\Windows\WindowsCopilot"
            $userSearch = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Search"
            if (-not $Revert) {
                if (!(Test-Path $searchPol)) { New-Item -Path $searchPol -Force -ErrorAction SilentlyContinue | Out-Null }
                if (!(Test-Path $copPol)) { New-Item -Path $copPol -Force -ErrorAction SilentlyContinue | Out-Null }
                Set-ItemProperty -Path $searchPol -Name "AllowCortana" -Value 0 -Type DWord -Force -ErrorAction SilentlyContinue
                Set-ItemProperty -Path $searchPol -Name "DisableWebSearch" -Value 1 -Type DWord -Force -ErrorAction SilentlyContinue
                Set-ItemProperty -Path $searchPol -Name "ConnectedSearchUseWeb" -Value 0 -Type DWord -Force -ErrorAction SilentlyContinue
                Set-ItemProperty -Path $userSearch -Name "BingSearchEnabled" -Value 0 -Type DWord -Force -ErrorAction SilentlyContinue
                Set-ItemProperty -Path $copPol -Name "TurnOffWindowsCopilot" -Value 1 -Type DWord -Force -ErrorAction SilentlyContinue
            } else {
                Remove-ItemProperty -Path $searchPol -Name "AllowCortana" -ErrorAction SilentlyContinue
                Remove-ItemProperty -Path $searchPol -Name "DisableWebSearch" -ErrorAction SilentlyContinue
                Remove-ItemProperty -Path $searchPol -Name "ConnectedSearchUseWeb" -ErrorAction SilentlyContinue
                Set-ItemProperty -Path $userSearch -Name "BingSearchEnabled" -Value 1 -Type DWord -Force -ErrorAction SilentlyContinue
                Remove-ItemProperty -Path $copPol -Name "TurnOffWindowsCopilot" -ErrorAction SilentlyContinue
            }
        }
        13 {
            # Optimize Non-Essential System Services (Preserving Xbox & NVIDIA App)
            $safeServices = @("DiagTrack", "dmwappushservice", "MapsBroker", "RetailDemo", "Fax", "wisvc")
            if (-not $Revert) {
                foreach ($svc in $safeServices) {
                    if (Get-Service -Name $svc -ErrorAction SilentlyContinue) {
                        Stop-Service -Name $svc -Force -ErrorAction SilentlyContinue
                        Set-Service -Name $svc -StartupType Disabled -ErrorAction SilentlyContinue
                    }
                }
            } else {
                foreach ($svc in $safeServices) {
                    if (Get-Service -Name $svc -ErrorAction SilentlyContinue) {
                        Set-Service -Name $svc -StartupType Manual -ErrorAction SilentlyContinue
                    }
                }
            }
        }
        14 {
            # Speed Up Explorer & Disable Visual Effects
            $desk = "HKCU:\Control Panel\Desktop"
            $expAdv = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced"
            $expSer = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Serialize"
            $pers = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize"
            $fx = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\VisualEffects"
            if (-not $Revert) {
                if (!(Test-Path $expSer)) { New-Item -Path $expSer -Force -ErrorAction SilentlyContinue | Out-Null }
                if (!(Test-Path $fx)) { New-Item -Path $fx -Force -ErrorAction SilentlyContinue | Out-Null }
                Set-ItemProperty -Path $expSer -Name "StartupDelayInMSec" -Value 0 -Type DWord -Force -ErrorAction SilentlyContinue
                Set-ItemProperty -Path $desk -Name "MenuShowDelay" -Value "0" -Type String -Force -ErrorAction SilentlyContinue
                Set-ItemProperty -Path $fx -Name "VisualFXSetting" -Value 2 -Type DWord -Force -ErrorAction SilentlyContinue
                Set-ItemProperty -Path $expAdv -Name "TaskbarAnimations" -Value 0 -Type DWord -Force -ErrorAction SilentlyContinue
                Set-ItemProperty -Path $expAdv -Name "ListviewShadow" -Value 0 -Type DWord -Force -ErrorAction SilentlyContinue
                if (Test-Path $pers) { Set-ItemProperty -Path $pers -Name "EnableTransparency" -Value 0 -Type DWord -Force -ErrorAction SilentlyContinue }
            } else {
                Remove-ItemProperty -Path $expSer -Name "StartupDelayInMSec" -ErrorAction SilentlyContinue
                Set-ItemProperty -Path $desk -Name "MenuShowDelay" -Value "400" -Type String -Force -ErrorAction SilentlyContinue
                Set-ItemProperty -Path $fx -Name "VisualFXSetting" -Value 0 -Type DWord -Force -ErrorAction SilentlyContinue
                Set-ItemProperty -Path $expAdv -Name "TaskbarAnimations" -Value 1 -Type DWord -Force -ErrorAction SilentlyContinue
                Set-ItemProperty -Path $expAdv -Name "ListviewShadow" -Value 1 -Type DWord -Force -ErrorAction SilentlyContinue
                if (Test-Path $pers) { Set-ItemProperty -Path $pers -Name "EnableTransparency" -Value 1 -Type DWord -Force -ErrorAction SilentlyContinue }
            }
        }
        15 {
            # Disable M365 Settings Ads & Hide Start Recommended
            $expPol = "HKLM:\SOFTWARE\Policies\Microsoft\Windows\Explorer"
            $cdm = "HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager"
            if (-not $Revert) {
                if (!(Test-Path $expPol)) { New-Item -Path $expPol -Force -ErrorAction SilentlyContinue | Out-Null }
                Set-ItemProperty -Path $expPol -Name "HideRecommendedSection" -Value 1 -Type DWord -Force -ErrorAction SilentlyContinue
                if (Test-Path $cdm) {
                    Set-ItemProperty -Path $cdm -Name "SubscribedContent-338393Enabled" -Value 0 -Type DWord -Force -ErrorAction SilentlyContinue
                    Set-ItemProperty -Path $cdm -Name "SubscribedContent-353694Enabled" -Value 0 -Type DWord -Force -ErrorAction SilentlyContinue
                }
            } else {
                Remove-ItemProperty -Path $expPol -Name "HideRecommendedSection" -ErrorAction SilentlyContinue
                if (Test-Path $cdm) {
                    Set-ItemProperty -Path $cdm -Name "SubscribedContent-338393Enabled" -Value 1 -Type DWord -Force -ErrorAction SilentlyContinue
                    Set-ItemProperty -Path $cdm -Name "SubscribedContent-353694Enabled" -Value 1 -Type DWord -Force -ErrorAction SilentlyContinue
                }
            }
        }
        16 {
            # Disable Maps Auto-Update & SpyNet Auto-Sample
            $mapsPol = "HKLM:\SOFTWARE\Policies\Microsoft\Windows\Maps"
            $spyPol  = "HKLM:\SOFTWARE\Policies\Microsoft\Windows Defender\Spynet"
            if (-not $Revert) {
                Set-RegDwordNative -Path $mapsPol -Name "AutoDownloadAndUpdateMaps" -Value 0
                Set-RegDwordNative -Path $spyPol -Name "SubmitSamplesConsent" -Value 2
            } else {
                Remove-RegValueNative -Path $mapsPol -Name "AutoDownloadAndUpdateMaps"
                Remove-RegValueNative -Path $spyPol -Name "SubmitSamplesConsent"
            }
        }
    }

    if (-not $Silent) {
        Write-Host ("Done (" + $(if ($Revert) { "Reverted" } else { "Applied" }) + ").") -ForegroundColor Green
        Pause
    }
}

# =====================================================================
# IMPROVED FUNCTION: AMD RADEON ADRENALIN SETTINGS (ON / DEFAULT)
# =====================================================================
function Invoke-AmdSettings {
    param([int]$Option, [switch]$Silent)
    if (-not $Silent) { Clear-Host }

    $amdGpu = Get-CimInstance Win32_VideoController -ErrorAction SilentlyContinue | Where-Object { $_.Name -match "AMD|Radeon" }
    if (-not $amdGpu) {
        Write-Host "No AMD Radeon Graphics Controller detected on this system. Skipping..." -ForegroundColor Yellow
        if (-not $Silent) { Pause }
        return
    }

    $amdClassPath = "HKLM:\System\ControlSet001\Control\Class\{4d36e968-e325-11ce-bfc1-08002be10318}"

    if ($Option -eq 1) {
        Write-Host "Applying Improved AMD Radeon Adrenalin Settings..." -ForegroundColor Cyan

        foreach ($sub in @(
            "HKCU:\Software\AMD\CN",
            "HKCU:\Software\AMD\AIM",
            "HKCU:\Software\AMD\DVR",
            "HKCU:\Software\AMD\CN\CustomResolutions",
            "HKCU:\Software\AMD\CN\DisplayOverride",
            "HKCU:\Software\AMD\CN\Notification",
            "HKCU:\Software\AMD\CN\FreeSync",
            "HKCU:\Software\AMD\CN\OverlayNotification",
            "HKCU:\Software\AMD\CN\VirtualSuperResolution"
        )) {
            if (!(Test-Path $sub)) { New-Item -Path $sub -Force -ErrorAction SilentlyContinue | Out-Null }
        }

        Set-ItemProperty -Path "HKCU:\Software\AMD\CN" -Name "AutoUpdate" -Value 0 -Type DWord -Force -ErrorAction SilentlyContinue
        Set-ItemProperty -Path "HKCU:\Software\AMD\AIM" -Name "LaunchBugTool" -Value 0 -Type DWord -Force -ErrorAction SilentlyContinue
        Set-ItemProperty -Path "HKCU:\Software\AMD\DVR" -Name "HotkeysDisabled" -Value 1 -Type DWord -Force -ErrorAction SilentlyContinue
        Set-ItemProperty -Path "HKCU:\Software\AMD\CN" -Name "SystemTray" -Value "false" -Type String -Force -ErrorAction SilentlyContinue
        Set-ItemProperty -Path "HKCU:\Software\AMD\DVR" -Name "ShowRSOverlay" -Value "false" -Type String -Force -ErrorAction SilentlyContinue
        Set-ItemProperty -Path "HKCU:\Software\AMD\CN" -Name "RSXBrowserUnavailable" -Value "true" -Type String -Force -ErrorAction SilentlyContinue
        Set-ItemProperty -Path "HKCU:\Software\AMD\CN" -Name "AllowWebContent" -Value "false" -Type String -Force -ErrorAction SilentlyContinue
        Set-ItemProperty -Path "HKCU:\Software\AMD\CN" -Name "CN_Hide_Toast_Notification" -Value "true" -Type String -Force -ErrorAction SilentlyContinue
        Set-ItemProperty -Path "HKCU:\Software\AMD\CN" -Name "AnimationEffect" -Value "false" -Type String -Force -ErrorAction SilentlyContinue
        Set-ItemProperty -Path "HKCU:\Software\AMD\CN" -Name "WizardProfile" -Value "PROFILE_CUSTOM" -Type String -Force -ErrorAction SilentlyContinue

        Set-ItemProperty -Path "HKCU:\Software\AMD\CN\CustomResolutions" -Name "EulaAccepted" -Value "true" -Type String -Force -ErrorAction SilentlyContinue
        Set-ItemProperty -Path "HKCU:\Software\AMD\CN\DisplayOverride" -Name "EulaAccepted" -Value "true" -Type String -Force -ErrorAction SilentlyContinue
        Set-ItemProperty -Path "HKCU:\Software\AMD\CN\FreeSync" -Name "AlreadyNotified" -Value 1 -Type DWord -Force -ErrorAction SilentlyContinue
        Set-ItemProperty -Path "HKCU:\Software\AMD\CN\OverlayNotification" -Name "AlreadyNotified" -Value 1 -Type DWord -Force -ErrorAction SilentlyContinue
        Set-ItemProperty -Path "HKCU:\Software\AMD\CN\VirtualSuperResolution" -Name "AlreadyNotified" -Value 1 -Type DWord -Force -ErrorAction SilentlyContinue

        $adapterKeys = Get-ChildItem -Path $amdClassPath -ErrorAction SilentlyContinue | Where-Object { $_.PSChildName -match '^\d{4}$' }
        foreach ($key in $adapterKeys) {
            Set-ItemProperty -Path $key.PSPath -Name "KMD_DeLagEnabled" -Value 1 -Type DWord -Force -ErrorAction SilentlyContinue
            Set-ItemProperty -Path $key.PSPath -Name "IsAutoDefault" -Value ([byte[]]@(0,0,0,0)) -Type Binary -Force -ErrorAction SilentlyContinue
            Set-ItemProperty -Path $key.PSPath -Name "IsComponentControl" -Value ([byte[]]@(0x0f,0,0,0)) -Type Binary -Force -ErrorAction SilentlyContinue
        }

        $allSub = Get-ChildItem -Path $amdClassPath -Recurse -ErrorAction SilentlyContinue
        foreach ($key in ($allSub | Where-Object { $_.PSChildName -eq "UMD" })) {
            Set-ItemProperty -Path $key.PSPath -Name "VSyncControl" -Value ([byte[]]@(0x30,0x00)) -Type Binary -Force -ErrorAction SilentlyContinue
            Set-ItemProperty -Path $key.PSPath -Name "TFQ" -Value ([byte[]]@(0x32,0x00)) -Type Binary -Force -ErrorAction SilentlyContinue
            Set-ItemProperty -Path $key.PSPath -Name "Tessellation" -Value ([byte[]]@(0x31,0x00)) -Type Binary -Force -ErrorAction SilentlyContinue
            Set-ItemProperty -Path $key.PSPath -Name "Tessellation_OPTION" -Value ([byte[]]@(0x32,0x00)) -Type Binary -Force -ErrorAction SilentlyContinue
        }

        foreach ($key in ($allSub | Where-Object { $_.PSChildName -eq "power_v1" })) {
            Set-ItemProperty -Path $key.PSPath -Name "abmlevel" -Value ([byte[]]@(0,0,0,0)) -Type Binary -Force -ErrorAction SilentlyContinue
        }

        Write-Host " -> AMD Radeon settings applied cleanly." -ForegroundColor Green
    } else {
        Write-Host "Restoring AMD Radeon Settings to Default..." -ForegroundColor Yellow

        Remove-ItemProperty -Path "HKCU:\Software\AMD\CN" -Name "AutoUpdate" -ErrorAction SilentlyContinue
        Set-ItemProperty -Path "HKCU:\Software\AMD\AIM" -Name "LaunchBugTool" -Value 1 -Type DWord -Force -ErrorAction SilentlyContinue
        Remove-ItemProperty -Path "HKCU:\Software\AMD\DVR" -Name "HotkeysDisabled" -ErrorAction SilentlyContinue
        Remove-ItemProperty -Path "HKCU:\Software\AMD\CN" -Name "SystemTray" -ErrorAction SilentlyContinue
        Remove-ItemProperty -Path "HKCU:\Software\AMD\DVR" -Name "ShowRSOverlay" -ErrorAction SilentlyContinue
        Remove-ItemProperty -Path "HKCU:\Software\AMD\CN" -Name "RSXBrowserUnavailable" -ErrorAction SilentlyContinue
        Remove-ItemProperty -Path "HKCU:\Software\AMD\CN" -Name "AllowWebContent" -ErrorAction SilentlyContinue
        Remove-ItemProperty -Path "HKCU:\Software\AMD\CN" -Name "CN_Hide_Toast_Notification" -ErrorAction SilentlyContinue
        Remove-ItemProperty -Path "HKCU:\Software\AMD\CN" -Name "AnimationEffect" -ErrorAction SilentlyContinue
        Remove-ItemProperty -Path "HKCU:\Software\AMD\CN" -Name "WizardProfile" -ErrorAction SilentlyContinue

        Remove-Item -Path "HKCU:\Software\AMD\CN\CustomResolutions" -Recurse -Force -ErrorAction SilentlyContinue
        Remove-Item -Path "HKCU:\Software\AMD\CN\DisplayOverride" -Recurse -Force -ErrorAction SilentlyContinue
        Remove-Item -Path "HKCU:\Software\AMD\CN\Notification" -Recurse -Force -ErrorAction SilentlyContinue
        Remove-Item -Path "HKCU:\Software\AMD\CN\FreeSync" -Recurse -Force -ErrorAction SilentlyContinue
        Remove-Item -Path "HKCU:\Software\AMD\CN\OverlayNotification" -Recurse -Force -ErrorAction SilentlyContinue
        Remove-Item -Path "HKCU:\Software\AMD\CN\VirtualSuperResolution" -Recurse -Force -ErrorAction SilentlyContinue

        $adapterKeys = Get-ChildItem -Path $amdClassPath -ErrorAction SilentlyContinue | Where-Object { $_.PSChildName -match '^\d{4}$' }
        foreach ($key in $adapterKeys) {
            Set-ItemProperty -Path $key.PSPath -Name "KMD_DeLagEnabled" -Value 0 -Type DWord -Force -ErrorAction SilentlyContinue
            Set-ItemProperty -Path $key.PSPath -Name "IsAutoDefault" -Value 1 -Type DWord -Force -ErrorAction SilentlyContinue
            Set-ItemProperty -Path $key.PSPath -Name "IsComponentControl" -Value ([byte[]]@(0,0,0,0)) -Type Binary -Force -ErrorAction SilentlyContinue
        }

        $allSub = Get-ChildItem -Path $amdClassPath -Recurse -ErrorAction SilentlyContinue
        foreach ($key in ($allSub | Where-Object { $_.PSChildName -eq "UMD" })) {
            Set-ItemProperty -Path $key.PSPath -Name "VSyncControl" -Value ([byte[]]@(0x31,0x00,0x00,0x00)) -Type Binary -Force -ErrorAction SilentlyContinue
            Remove-ItemProperty -Path $key.PSPath -Name "TFQ" -ErrorAction SilentlyContinue
            Set-ItemProperty -Path $key.PSPath -Name "Tessellation" -Value ([byte[]]@(0x36,0x00,0x34,0x00,0x00,0x00)) -Type Binary -Force -ErrorAction SilentlyContinue
            Set-ItemProperty -Path $key.PSPath -Name "Tessellation_OPTION" -Value ([byte[]]@(0x30,0x00,0x00,0x00)) -Type Binary -Force -ErrorAction SilentlyContinue
        }

        foreach ($key in ($allSub | Where-Object { $_.PSChildName -eq "power_v1" })) {
            Remove-ItemProperty -Path $key.PSPath -Name "abmlevel" -ErrorAction SilentlyContinue
        }

        Write-Host " -> AMD Radeon defaults restored." -ForegroundColor Green
    }

    if (-not $Silent) { Write-Host "`nDone." -ForegroundColor Green; Pause }
}

# =====================================================================
# DEDICATED TAB: GPU VENDOR SETTINGS (AMD & NVIDIA - OUTSIDE ALL)
# =====================================================================
function Invoke-GpuVendorTabMenu {
    while ($true) {
        Clear-Host
        Write-Host "==================================================================" -ForegroundColor Yellow
        Write-Host "         GPU VENDOR SETTINGS TAB (AMD & NVIDIA - OUTSIDE ALL)     " -ForegroundColor Yellow
        Write-Host "==================================================================" -ForegroundColor Yellow
        Write-Host " [1]  AMD Radeon Settings (On / Default)" -ForegroundColor Cyan
        Write-Host " [2]  NVIDIA Settings & Profile Inspector (On / Default)" -ForegroundColor Green
        Write-Host " [3]  Disable NVIDIA Dynamic & Async P-States (On / Default)" -ForegroundColor Yellow
        Write-Host "------------------------------------------------------------------" -ForegroundColor DarkGray
        Write-Host " [B]  Back to Main Menu" -ForegroundColor White
        Write-Host "==================================================================" -ForegroundColor Yellow

        $gChoice = Read-Host "Select GPU option (1-3 or B)"
        switch ($gChoice.ToUpper()) {
            "B" { return }
            "1" {
                Clear-Host
                Write-Host "AMD Radeon Settings:"
                Write-Host "1. On (Recommended)"
                Write-Host "2. Default"
                $sub = Read-Host "Choice (1-2)"
                if ($sub -in @("1", "2")) { Invoke-AmdSettings -Option ([int]$sub) }
            }
            "2" {
                Clear-Host
                Write-Host "NVIDIA Settings:"
                Write-Host "1. On (Recommended)"
                Write-Host "2. Default"
                $sub = Read-Host "Choice (1-2)"
                if ($sub -in @("1", "2")) { Invoke-NvidiaSettings -Option ([int]$sub) }
            }
            "3" {
                Clear-Host
                Write-Host "Disable NVIDIA Dynamic & Async P-States:"
                Write-Host "1. Disable Dynamic & Async P-States (On)"
                Write-Host "2. Restore P-States (Default)"
                $sub = Read-Host "Choice (1-2)"
                if ($sub -in @("1", "2")) {
                    $isRev = ($sub -eq "2")
                    Invoke-ExtraTweaksAction -Id 6 -Revert:$isRev
                }
            }
            default {
                Write-Host "Invalid choice." -ForegroundColor Red
                Start-Sleep -Seconds 1
            }
        }
    }
}


# =====================================================================
# UNIFIED COMMANDS: UA (ALL + E + AMD ONLY) & UN (ALL + E + NVIDIA ONLY)
# =====================================================================
function Invoke-UnifiedAmdAll {
    Clear-Host
    Write-Host "==================================================================" -ForegroundColor Cyan
    Write-Host "   RUNNING UA: ALL RECOMMENDED (1-16) + EXTRA PACK (E) + AMD     " -ForegroundColor Cyan
    Write-Host "==================================================================" -ForegroundColor Cyan

    Invoke-MsiMode -State 1 -Silent
    Invoke-MpoOptimizations -Enable $true -Silent
    Invoke-FlipQueue -Option 1 -Silent
    Invoke-DevicePowerSavings -DisableSavings $true -Silent
    Invoke-NetworkPowerSavings -DisableSavings $true -Silent
    Invoke-PowerPlanConfig -Option 1 -Silent
    Invoke-TimerResolution -Option 1 -Silent
    Invoke-ScriptSettings -Enable $true -Silent
    Invoke-PrioritySeparation -Silent
    Invoke-MMAgentConfig -Option 1 -Silent
    Invoke-HagsNvmeAndServices -Option 1 -Silent
    Invoke-InputQueueAndTcpTweaks -Option 1 -Silent
    Invoke-PauseWindowsUpdates -Option 1 -Silent
    Invoke-GameBarAndDvrTweaks -Option 1 -Silent
    Invoke-NetworkSchedulingTweaks -Option 1 -Silent

    for ($k = 1; $k -le 16; $k++) {
        if ($k -ne 6) { Invoke-ExtraTweaksAction -Id $k -Silent }
    }

    Invoke-AmdSettings -Option 1 -Silent

    Write-Host "`nUA completed: Core (1-16), Extra Tweaks Pack (E), and AMD Adrenalin applied!" -ForegroundColor Green
    Pause
}

function Invoke-UnifiedNvidiaAll {
    Clear-Host
    Write-Host "==================================================================" -ForegroundColor Green
    Write-Host "   RUNNING UN: ALL RECOMMENDED (1-16) + EXTRA PACK (E) + NVIDIA  " -ForegroundColor Green
    Write-Host "==================================================================" -ForegroundColor Green

    Invoke-MsiMode -State 1 -Silent
    Invoke-MpoOptimizations -Enable $true -Silent
    Invoke-FlipQueue -Option 1 -Silent
    Invoke-DevicePowerSavings -DisableSavings $true -Silent
    Invoke-NetworkPowerSavings -DisableSavings $true -Silent
    Invoke-PowerPlanConfig -Option 1 -Silent
    Invoke-TimerResolution -Option 1 -Silent
    Invoke-ScriptSettings -Enable $true -Silent
    Invoke-PrioritySeparation -Silent
    Invoke-MMAgentConfig -Option 1 -Silent
    Invoke-HagsNvmeAndServices -Option 1 -Silent
    Invoke-InputQueueAndTcpTweaks -Option 1 -Silent
    Invoke-PauseWindowsUpdates -Option 1 -Silent
    Invoke-GameBarAndDvrTweaks -Option 1 -Silent
    Invoke-NetworkSchedulingTweaks -Option 1 -Silent

    for ($k = 1; $k -le 16; $k++) {
        if ($k -ne 6) { Invoke-ExtraTweaksAction -Id $k -Silent }
    }

    Invoke-NvidiaSettings -Option 1 -Silent
    Invoke-ExtraTweaksAction -Id 6 -Silent

    Write-Host "`nUN completed: Core (1-16), Extra Tweaks Pack (E), and NVIDIA settings applied!" -ForegroundColor Green
    Pause
}

# =====================================================================
# UNIFIED MENU [S]: SYSTEM TUNING AND BIOS CHECK
# =====================================================================
function Invoke-SystemTuningAndBiosCheck {
    while ($true) {
        Clear-Host
        Write-Host "==================================================================" -ForegroundColor Cyan
        Write-Host "              SYSTEM TUNING AND BIOS CHECK ([S])                  " -ForegroundColor Cyan
        Write-Host "==================================================================" -ForegroundColor Cyan

        # --- PART A: SYSTEM TUNING STATUS CHECK ---
        Write-Host " [System Tuning Status]" -ForegroundColor Green
        $gpuDevices = Get-PnpDevice -Class Display -ErrorAction SilentlyContinue
        foreach ($gpu in $gpuDevices) {
            $regPath = "Registry::HKLM\SYSTEM\CurrentControlSet\Enum\$($gpu.InstanceId)\Device Parameters\Interrupt Management\MessageSignaledInterruptProperties"
            $msiVal = (Get-ItemProperty -Path $regPath -Name "MSISupported" -ErrorAction SilentlyContinue).MSISupported
            $msiStr = if ($msiVal -eq 1) { "Enabled (1)" } else { "Disabled/Default ($msiVal)" }
            Write-LabeledStatus -Label ("MSI Mode ({0})" -f $gpu.FriendlyName) -Value $msiStr -DefaultColor White
        }

        $hagsVal = (Get-ItemProperty -Path "HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers" -Name "HwSchMode" -ErrorAction SilentlyContinue).HwSchMode
        $hagsStr = if ($hagsVal -eq 2) { "Enabled (2)" } else { "Disabled/Default ($hagsVal)" }
        Write-LabeledStatus -Label "HAGS (HwSchMode)" -Value $hagsStr -DefaultColor White

        $prioVal = (Get-ItemProperty -Path "HKLM:\SYSTEM\CurrentControlSet\Control\PriorityControl" -Name "Win32PrioritySeparation" -ErrorAction SilentlyContinue).Win32PrioritySeparation
        Write-Host (" {0,-22} : 0x{1:X} ({1})" -f "Win32PrioritySep", $prioVal) -ForegroundColor White

        $activePlan = (powercfg /getactivescheme) -replace 'Power Scheme GUID:\s*', ''
        Write-Host (" {0,-22} : {1}" -f "Active Power Plan", $activePlan) -ForegroundColor White

        $strSvc = Get-Service -Name "STR" -ErrorAction SilentlyContinue
        $strStr = if ($strSvc) { "$($strSvc.Status) [$($strSvc.StartType)]" } else { "Not Installed" }
        Write-Host (" {0,-22} : {1}" -f "STR Timer Service", $strStr) -ForegroundColor White

        $sysMain = Get-Service -Name "SysMain" -ErrorAction SilentlyContinue
        $sysStr = if ($sysMain) { "$($sysMain.Status) [$($sysMain.StartType)]" } else { "Not Found" }
        Write-Host (" {0,-22} : {1}" -f "SysMain (Superfetch)", $sysStr) -ForegroundColor White

        $bitsSvc = Get-Service -Name "BITS" -ErrorAction SilentlyContinue
        $gsSvc = Get-Service -Name "GamingServices" -ErrorAction SilentlyContinue
        Write-Host (" {0,-22} : {1}" -f "BITS Service", $(if ($bitsSvc) { "$($bitsSvc.Status) [$($bitsSvc.StartType)]" } else { "Not Found" })) -ForegroundColor White
        Write-Host (" {0,-22} : {1}" -f "Xbox GamingServices", $(if ($gsSvc) { "$($gsSvc.Status) [$($gsSvc.StartType)]" } else { "Not Installed" })) -ForegroundColor White

        $mouQ = (Get-ItemProperty -Path "HKLM:\SYSTEM\CurrentControlSet\Services\mouclass\Parameters" -Name "MouseDataQueueSize" -ErrorAction SilentlyContinue).MouseDataQueueSize
        $kbdQ = (Get-ItemProperty -Path "HKLM:\SYSTEM\CurrentControlSet\Services\kbdclass\Parameters" -Name "KeyboardDataQueueSize" -ErrorAction SilentlyContinue).KeyboardDataQueueSize
        Write-Host (" {0,-22} : {1} / {2}" -f "Input Queue (M/K)", $(if ($mouQ) { $mouQ } else { "Default" }), $(if ($kbdQ) { $kbdQ } else { "Default" })) -ForegroundColor White

        $pauseExp = (Get-ItemProperty -Path "HKLM:\SOFTWARE\Microsoft\WindowsUpdate\UX\Settings" -Name "PauseUpdatesExpiryTime" -ErrorAction SilentlyContinue).PauseUpdatesExpiryTime
        Write-Host (" {0,-22} : {1}" -f "Windows Updates", $(if ($pauseExp) { "Paused (Until $pauseExp)" } else { "Active" })) -ForegroundColor White

        $nvClassPath = "Registry::HKLM\SYSTEM\CurrentControlSet\Control\Class\{4d36e968-e325-11ce-bfc1-08002be10318}"
        $nvSubkeys = Get-ChildItem -Path $nvClassPath -Force -ErrorAction SilentlyContinue | Where-Object { $_.Name -notlike '*Configuration' }
        $dynVals = @()
        $asyncVals = @()
        foreach ($k in $nvSubkeys) {
            $props = Get-ItemProperty -Path $k.PSPath -ErrorAction SilentlyContinue
            if ($null -ne $props.DisableDynamicPstate) { $dynVals += "$($k.PSChildName)=$($props.DisableDynamicPstate)" }
            if ($null -ne $props.DisableASyncPstates)  { $asyncVals += "$($k.PSChildName)=$($props.DisableASyncPstates)" }
        }
        Write-Host (" {0,-22} : {1}" -f "DisableDynamicPstate", $(if ($dynVals.Count -gt 0) { $dynVals -join ", " } else { "Not Set (Default)" })) -ForegroundColor White
        Write-Host (" {0,-22} : {1}" -f "DisableASyncPstates", $(if ($asyncVals.Count -gt 0) { $asyncVals -join ", " } else { "Not Set (Default)" })) -ForegroundColor White

        Write-Host "------------------------------------------------------------------" -ForegroundColor DarkGray

        # --- PART B: BIOS CHECK, SECURITY & OS DIAGNOSTICS ---
        Write-Host " [BIOS, Security & OS Diagnostics]" -ForegroundColor Yellow

        $biosInfo = Get-CimInstance Win32_BIOS -ErrorAction SilentlyContinue
        $boardInfo = Get-CimInstance Win32_BaseBoard -ErrorAction SilentlyContinue

        # Detect Chipset Type & Chipset Driver Version (AMD B550/X570/A520/B650/X670/X870 & Intel / System / PCI devices)
        $chipsetType = "Unknown"
        $chipsetDriverVer = "Unknown"

        $boardText = "{0} {1} {2}" -f $boardInfo.Manufacturer, $boardInfo.Product, $biosInfo.SMBIOSBIOSVersion
        if ($boardText -match "(X870E|X870|B850|B840|X670E|X670|B650E|B650|A620|X570S|X570|B550|A520|B450|X470|Z890|B860|H810|Z790|B760|H770|Z690|B660|H670|H610|Z590|B560|H510|Z490|B460|H410)") {
            $chipsetType = $matches[1].ToUpper()
        }

        $allSignedDrv = Get-CimInstance Win32_PnPSignedDriver -ErrorAction SilentlyContinue
        if ($allSignedDrv) {
            $csCand = $allSignedDrv | Where-Object {
                ($_.DeviceName -match "AMD.*(Chipset|PCI|GPIO|SMBus|PSP|USB|SATA|AHCI)" -or
                 $_.DeviceName -match "Intel.*(Chipset|PCI|Management Engine|Serial IO|SMBus|LPC|SPI)" -or
                 $_.DeviceName -match "PCI Express Root Complex|SM Bus Controller|System Management Bus") -and
                $_.DriverVersion
            }

            if ($chipsetType -eq "Unknown" -and $csCand) {
                $firstName = ($csCand | Select-Object -First 1).DeviceName
                if ($firstName -match "(X870E|X870|B850|B840|X670E|X670|B650E|B650|A620|X570S|X570|B550|A520|B450|X470|Z890|B860|H810|Z790|B760|H770|Z690|B660|H670|H610|Z590|B560|H510|Z490|B460|H410)") {
                    $chipsetType = $matches[1].ToUpper()
                } elseif ($firstName -match "AMD") {
                    $chipsetType = "AMD Chipset"
                } elseif ($firstName -match "Intel") {
                    $chipsetType = "Intel Chipset"
                }
            }

            if ($csCand) {
                $latestDrv = $csCand | Sort-Object {
                    try { [version]$_.DriverVersion } catch { [version]"0.0.0.0" }
                } -Descending | Select-Object -First 1
                if ($latestDrv -and $latestDrv.DriverVersion) {
                    $chipsetDriverVer = $latestDrv.DriverVersion.Trim()
                }
            }
        }
        $chipsetDisplay = "{0} (Driver: {1})" -f $chipsetType, $chipsetDriverVer
        $cpuInfo = Get-CimInstance Win32_Processor -ErrorAction SilentlyContinue | Select-Object -First 1
        $memModules = Get-CimInstance Win32_PhysicalMemory -ErrorAction SilentlyContinue
        $gpuControllers = Get-CimInstance Win32_VideoController -ErrorAction SilentlyContinue
        $gpuDrivers = Get-CimInstance Win32_PnPSignedDriver -ErrorAction SilentlyContinue | Where-Object { $_.DeviceClass -eq "Display" }

        $gpuSummaryList = @()
        if ($gpuControllers) {
            foreach ($vc in $gpuControllers) {
                $gName = if ($vc.Name) { $vc.Name.Trim() } else { "Unknown GPU" }
                $drvVer = if ($vc.DriverVersion) { $vc.DriverVersion.Trim() } else { "" }
                if (-not $drvVer -and $gpuDrivers) {
                    $matched = $gpuDrivers | Where-Object { $_.DeviceName -eq $vc.Name } | Select-Object -First 1
                    if ($matched -and $matched.DriverVersion) { $drvVer = $matched.DriverVersion.Trim() }
                }

                # Convert Windows WDDM driver build suffix (e.g., 32.0.16.1742 -> 617.42)
                $displayVer = if ($drvVer) { $drvVer } else { "Unknown" }
                if ($drvVer -and $drvVer -match '^\d+\.\d+\.\d+\.\d+$') {
                    $parts = $drvVer.Split('.')
                    if ($parts.Length -eq 4 -and $parts[3].Length -ge 3) {
                        $tail = $parts[3]
                        $rawMajor = [int]$tail.Substring(0, $tail.Length - 2)
                        $minorPart = $tail.Substring($tail.Length - 2)
                        if ($gName -match "NVIDIA" -and $rawMajor -lt 100) {
                            $rawMajor = $rawMajor + 600
                        }
                        if ($gName -match "NVIDIA") {
                            $displayVer = "{0}.{1} ({2})" -f $rawMajor, $minorPart, $drvVer
                        } else {
                            $displayVer = "{0}.{1} ({2})" -f $rawMajor, $minorPart, $drvVer
                        }
                    }
                }
                $gpuSummaryList += ("{0} (Driver: {1})" -f $gName, $displayVer)
            }
        }
        $gpuDisplay = if ($gpuSummaryList.Count -gt 0) { $gpuSummaryList -join " | " } else { "Unknown GPU" }

        $biosVer = if ($biosInfo.SMBIOSBIOSVersion) { $biosInfo.SMBIOSBIOSVersion } else { "Unknown" }
        $biosDateStr = if ($biosInfo.ReleaseDate) { $biosInfo.ReleaseDate.ToString("yyyy-MM-dd") } else { "Unknown" }
        $boardProd = if ($boardInfo.Product) { $boardInfo.Product } else { "Unknown" }

        $cpuName = if ($cpuInfo.Name) { $cpuInfo.Name.Trim() } else { "Unknown CPU" }
        $physCores = if ($cpuInfo.NumberOfCores) { $cpuInfo.NumberOfCores } else { "?" }
        $logProcs = if ($cpuInfo.NumberOfLogicalProcessors) { $cpuInfo.NumberOfLogicalProcessors } else { "?" }
        $cpuDisplay = "{0} ({1} Cores / {2} Threads)" -f $cpuName, $physCores, $logProcs

        $ramDisplay = "Unknown"
        if ($memModules) {
            $totalGb = [Math]::Round((($memModules | Measure-Object -Property Capacity -Sum).Sum / 1GB), 1)
            $speeds = $memModules | ForEach-Object {
                if ($_.ConfiguredClockSpeed -and $_.ConfiguredClockSpeed -gt 0) { $_.ConfiguredClockSpeed }
                elseif ($_.Speed -and $_.Speed -gt 0) { $_.Speed }
            } | Select-Object -Unique
            $speedText = if ($speeds) { ($speeds -join " / ") + " MT/s" } else { "Unknown Speed" }
            $ramDisplay = "{0} GB @ {1}" -f $totalGb, $speedText
        }

        $cv = Get-ItemProperty -Path "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion" -ErrorAction SilentlyContinue
        $osName = if ($cv.ProductName) { $cv.ProductName } else { (Get-CimInstance Win32_OperatingSystem -ErrorAction SilentlyContinue).Caption }
        if ($osName -like "*Windows 10*" -and [int]$cv.CurrentBuildNumber -ge 22000) {
            $osName = $osName -replace "Windows 10", "Windows 11"
        }
        $dispVer = if ($cv.DisplayVersion) { $cv.DisplayVersion } else { "" }
        $buildNum = if ($cv.CurrentBuildNumber) { "$($cv.CurrentBuildNumber).$($cv.UBR)" } else { "" }
        $osFullDisplay = ("{0} {1} (Build {2})" -f $osName.Trim(), $dispVer.Trim(), $buildNum.Trim()).Trim()

        $bootModeStatus = "Unknown"
        try {
            $bcdout = bcdedit /enum "{current}" 2>$null
            if ($bcdout -match "path\s+.*winload\.efi") {
                $bootModeStatus = "UEFI BOOT (Enabled)"
            } elseif ($bcdout -match "path\s+.*winload\.exe") {
                $bootModeStatus = "CSM / Legacy BIOS (Enabled - UEFI Not Active)"
            } else {
                $fwType = (Get-ItemProperty -Path "HKLM:\SYSTEM\CurrentControlSet\Control\SystemStartOptions" -ErrorAction SilentlyContinue).SystemStartOptions
                if ($fwType -match "UEFI") { $bootModeStatus = "UEFI BOOT (Enabled)" }
                else { $bootModeStatus = "CSM / Legacy Check Required" }
            }
        } catch {
            $bootModeStatus = "Unknown"
        }

        $sbStatus = "Disabled / Not Enabled"
        try {
            $sbEnabled = Confirm-SecureBootUEFI -ErrorAction Stop
            $sbStatus = if ($sbEnabled) { "Enabled (Active)" } else { "Disabled (Off)" }
        } catch {
            $sbReg = (Get-ItemProperty -Path "HKLM:\SYSTEM\CurrentControlSet\Control\SecureBoot\State" -Name "UEFISecureBootEnabled" -ErrorAction SilentlyContinue).UEFISecureBootEnabled
            if ($sbReg -eq 1) { $sbStatus = "Enabled (Active)" }
            elseif ($sbReg -eq 0) { $sbStatus = "Disabled (Off)" }
            else { $sbStatus = "Disabled / Unsupported in Current Mode" }
        }

        $tpmStatus = "Not Detected / Disabled"
        try {
            $tpm = Get-Tpm -ErrorAction Stop
            if ($tpm.TpmPresent) {
                $tpmState = @()
                $tpmState += "Present"
                $tpmState += $(if ($tpm.TpmEnabled) { "Enabled" } else { "Disabled" })
                $tpmState += $(if ($tpm.TpmActivated) { "Activated" } else { "Not Activated" })
                $tpmState += $(if ($tpm.TpmReady) { "Ready" } else { "Not Ready" })
                $tpmStatus = ($tpmState -join " | ")
            }
        } catch {
            $tpmWmi = Get-CimInstance -Namespace "root\CIMV2\Security\MicrosoftTpm" -ClassName Win32_Tpm -ErrorAction SilentlyContinue
            if ($tpmWmi) {
                $tpmStatus = ("Present | Enabled: {0} | Activated: {1}" -f $tpmWmi.IsEnabled_InitialValue, $tpmWmi.IsActivated_InitialValue)
            }
        }

        $hvciStatus = "Disabled / Off"
        try {
            $dg = Get-CimInstance -ClassName Win32_DeviceGuard -Namespace "root\Microsoft\Windows\DeviceGuard" -ErrorAction SilentlyContinue
            $hvciReg = (Get-ItemProperty -Path "HKLM:\SYSTEM\CurrentControlSet\Control\DeviceGuard\Scenarios\HypervisorEnforcedCodeIntegrity" -Name "Enabled" -ErrorAction SilentlyContinue).Enabled
            if ($dg -and ($dg.SecurityServicesRunning -contains 2)) {
                $hvciStatus = "Enabled (Running)"
            } elseif ($hvciReg -eq 1) {
                $hvciStatus = "Enabled (Configured)"
            } elseif ($hvciReg -eq 0) {
                $hvciStatus = "Disabled (Off)"
            }
        } catch {}

        Write-Host (" {0,-22} : {1} | BIOS: {2} ({3})" -f "Motherboard / BIOS", $boardProd, $biosVer, $biosDateStr) -ForegroundColor White
        Write-Host (" {0,-22} : {1}" -f "Chipset & Driver", $chipsetDisplay) -ForegroundColor White
        Write-Host (" {0,-22} : {1}" -f "GPU & Driver Ver", $gpuDisplay) -ForegroundColor White
        Write-Host (" {0,-22} : {1}" -f "CPU & Core Count", $cpuDisplay) -ForegroundColor White
        Write-Host (" {0,-22} : {1}" -f "Memory (RAM) Speed", $ramDisplay) -ForegroundColor White
        Write-Host (" {0,-22} : {1}" -f "Operating System", $osFullDisplay) -ForegroundColor Cyan
        Write-LabeledStatus -Label "OS Boot Mode" -Value $bootModeStatus -DefaultColor White
        Write-LabeledStatus -Label "TPM Status" -Value $tpmStatus -DefaultColor White
        Write-LabeledStatus -Label "Secure Boot Status" -Value $sbStatus -DefaultColor White
        Write-LabeledStatus -Label "HVCI (Memory Integrity)" -Value $hvciStatus -DefaultColor White

        Write-Host "------------------------------------------------------------------" -ForegroundColor DarkGray
        Write-Host " [I]  Info (BIOS Update & Optimization Guide)" -ForegroundColor Cyan
        Write-Host " [R]  Restart Directly to BIOS (UEFI Firmware)" -ForegroundColor Red
        Write-Host " [B]  Back to Main Menu" -ForegroundColor White
        Write-Host "==================================================================" -ForegroundColor Cyan

        $act = (Read-Host "Select option (I, R, or B)").Trim().ToUpper()
        switch ($act) {
            "B" { return }
            "I" { Show-BiosTuningInfo }
            "R" {
                cmd /c "reg add `"HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion\PasswordLess\Device`" /v `"DevicePasswordLessBuildVersion`" /t REG_DWORD /d `"0`" /f >nul 2>&1"
                Write-Host "Restarting to BIOS..." -ForegroundColor Red
                Start-Sleep -Seconds 1
                cmd /c C:\Windows\System32\shutdown.exe /r /fw /t 0
                return
            }
            default {
                Write-Host "Invalid choice." -ForegroundColor Red
                Start-Sleep -Seconds 1
            }
        }
    }
}

# =====================================================================
# APPLY ALL RECOMMENDED TWEAKS (1 TO 15)
# =====================================================================
function Invoke-AllRecommended {
    Clear-Host
    Write-Host "==================================================================" -ForegroundColor Green
    Write-Host "         APPLYING ALL RECOMMENDED TWEAKS (1 TO 15)              " -ForegroundColor Green
    Write-Host "==================================================================" -ForegroundColor Green

    Invoke-MsiMode -State 1 -Silent
    Invoke-MpoOptimizations -Enable $true -Silent
    Invoke-FlipQueue -Option 1 -Silent
    Invoke-DevicePowerSavings -DisableSavings $true -Silent
    Invoke-NetworkPowerSavings -DisableSavings $true -Silent
    Invoke-PowerPlanConfig -Option 1 -Silent
    Invoke-TimerResolution -Option 1 -Silent
    Invoke-ScriptSettings -Enable $true -Silent
    Invoke-PrioritySeparation -Silent
    Invoke-MMAgentConfig -Option 1 -Silent
    Invoke-HagsNvmeAndServices -Option 1 -Silent
    Invoke-InputQueueAndTcpTweaks -Option 1 -Silent
    Invoke-PauseWindowsUpdates -Option 1 -Silent
    Invoke-GameBarAndDvrTweaks -Option 1 -Silent
    Invoke-NetworkSchedulingTweaks -Option 1 -Silent

    Write-Host "`nAll recommended tweaks (1-16) applied successfully!" -ForegroundColor Green
    Write-Host "Restart is recommended for full effect." -ForegroundColor Yellow
    Pause
}

# =====================================================================
# FUNCTION: 28. FIX NVIDIA APP (WpnService, WpnUserService, UserServiceFlags)
# =====================================================================
function Invoke-WpnRepairEngine {
    param([switch]$CheckOnly)

    $root = 'HKLM:\SYSTEM\CurrentControlSet\Services'
    $groups = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Svchost'
    $bin = [Environment]::SystemDirectory
    $names = @('WpnService', 'WpnUserService')
    $rebootRequired = $false

    function Read-WpnVal($path, $key) {
        if (Test-Path -LiteralPath $path) { (Get-Item -LiteralPath $path).GetValue($key, $null) }
    }

    function Write-WpnSetting($path, $key, $value, $kind) {
        $old = Read-WpnVal $path $key
        if ($null -eq $old -or "$old" -ne "$value" -or (Get-Item -LiteralPath $path).GetValueKind($key).ToString() -ne $kind) {
            New-ItemProperty -LiteralPath $path -Name $key -Value $value -PropertyType $kind -Force | Out-Null
            Write-Host "Updated $path / $key" -ForegroundColor Green
        }
    }

    function Invoke-WpnSc {
        & "$bin\sc.exe" @args | Out-Null
        if ($LASTEXITCODE -ne 0) { throw "Service configuration failed ($LASTEXITCODE)." }
    }

    function Get-WpnPlan($name) {
        $p = "$root\$name"
        $user = $name -eq 'WpnUserService'
        if ($user) { $group = 'UnistackSvcGroup'; $type = 96; $mode = 'usershare'; $dep = 'StateRepository'; $suffix = '' }
        else { $group = 'netsvcs'; $type = 32; $mode = 'share'; $dep = 'RpcSs'; $suffix = ' -p' }
        $image = '%SystemRoot%\System32\svchost.exe -k ' + $group + $suffix
        $dll = "%SystemRoot%\System32\$name.dll"
        $actual = Read-WpnVal $p 'ImagePath'
        $library = Read-WpnVal "$p\Parameters" 'ServiceDll'
        $currentType = Read-WpnVal $p 'Type'
        $groupList = @(Read-WpnVal $groups $group)
        $missing = !(Test-Path -LiteralPath $p)
        $partial = (!$missing -and (!$actual -or !$library -or !$currentType))
        [pscustomobject]@{
            Name = $name; Path = $p; Group = $group; Mode = $mode; Type = $type; Dep = $dep; Image = $image; Dll = $dll
            Missing = $missing; Partial = $partial; InGroup = ($groupList -contains $name); Start = (Read-WpnVal $p 'Start')
            Flags = (Read-WpnVal $p 'UserServiceFlags'); Actual = $actual; Library = $library; CurrentType = $currentType
        }
    }

    function Test-WpnPlan($item) {
        $name = $item.Name
        $file = "$bin\$name.dll"
        if (!(Test-Path -LiteralPath $file)) { throw "Missing $file. Run DISM /Online /Cleanup-Image /RestoreHealth then sfc /scannow and reboot." }
        if ($item.Actual -and $item.Actual.Replace('"', '') -notin @([Environment]::ExpandEnvironmentVariables($item.Image), "$bin\svchost.exe -k $($item.Group)", "$bin\svchost.exe -k $($item.Group) -p")) {
            throw "Unexpected host configuration for $name. Repair stopped."
        }
        if (($item.Library -and $item.Library -ne $file) -or ($item.CurrentType -and $item.CurrentType -ne $item.Type)) { throw "Unexpected DLL or service type for $name." }
        if ($item.Missing -or $item.Partial -or !$item.InGroup) {
            $build = [Environment]::OSVersion.Version.Build
            if ($build -notin @(26100, 26200, 26300)) { throw "Reconstruction not validated for build $build. Use Windows Update repair." }
            if (!(Read-WpnVal $groups $item.Group)) { throw "Missing host group $($item.Group). Use Windows Update repair." }
            if (!(Test-Path "$root\$($item.Dep)")) { throw "Missing dependency $($item.Dep). Use Windows Update repair." }
            $sig = Get-AuthenticodeSignature -FilePath $file
            if ($sig.Status -ne 'Valid' -or $sig.SignerCertificate.Subject -notmatch 'O=Microsoft Corporation') { throw "Cannot verify Microsoft signature for $file." }
        }
    }

    function Save-WpnSettings($plans) {
        $folder = Join-Path $env:LOCALAPPDATA ("WpnRepair\" + [guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $folder -Force | Out-Null
        Write-Host "Backup saved to: $folder" -ForegroundColor Cyan
        foreach ($item in $plans) {
            $name = $item.Name
            if (!$item.Missing) {
                & "$bin\reg.exe" export "HKLM\SYSTEM\CurrentControlSet\Services\$name" "$folder\$name.reg" /y | Out-Null
                if ($LASTEXITCODE -ne 0) { throw "Backup failed for $name. No changes made." }
            }
        }
        $plans | ConvertTo-Json | Set-Content "$folder\before.json" -Encoding UTF8
        Get-ItemProperty $groups | Select-Object netsvcs, UnistackSvcGroup | Export-Clixml "$folder\groups.xml"
    }

    function Repair-WpnDefinition($item, [ref]$rebootRef) {
        $name = $item.Name
        $p = $item.Path
        $user = $name -eq 'WpnUserService'
        if ($item.Missing) {
            Invoke-WpnSc create $name type= $item.Mode start= disabled error= ignore binPath= $item.Image depend= $item.Dep
            $rebootRef.Value = $true
        }
        if ($item.Missing -or $item.Partial) {
            $rebootRef.Value = $true
            if (!(Test-Path "$p\Parameters")) { New-Item "$p\Parameters" | Out-Null }
            Write-WpnSetting "$p\Parameters" 'ServiceDll' $item.Dll 'ExpandString'
            Write-WpnSetting "$p\Parameters" 'ServiceDllUnloadOnStop' 1 'DWord'
            Write-WpnSetting $p 'Type' $item.Type 'DWord'
            Write-WpnSetting $p 'ImagePath' $item.Image 'ExpandString'
            Write-WpnSetting $p 'DisplayName' ("@" + $item.Dll + ",-1") 'String'
            Write-WpnSetting $p 'Description' ("@" + $item.Dll + ",-2") 'String'
            Write-WpnSetting $p 'ErrorControl' 0 'DWord'
            Write-WpnSetting $p 'ServiceSidType' 1 'DWord'
            Write-WpnSetting $p 'ObjectName' 'LocalSystem' 'String'
            Write-WpnSetting $p 'DependOnService' ([string[]]@($item.Dep)) 'MultiString'
            $privs = @('SeImpersonatePrivilege', 'SeCreateGlobalPrivilege')
            if (!$user) { $privs += @('SeChangeNotifyPrivilege', 'SeTcbPrivilege') }
            Write-WpnSetting $p 'RequiredPrivileges' ([string[]]$privs) 'MultiString'
        }
        if (!$item.InGroup) {
            $list = @(Read-WpnVal $groups $item.Group)
            if ($list -notcontains $name) {
                New-ItemProperty $groups -Name $item.Group -Value ([string[]]($list + $name)) -PropertyType MultiString -Force | Out-Null
            }
            $rebootRef.Value = $true
        }
        if ($user) { Write-WpnSetting $p 'UserServiceFlags' 3 'DWord' }
        if ($item.Partial -or $user) { Write-WpnSetting $p 'Start' 2 'DWord' }
        if (!$item.Partial -and !$user -and ($item.Missing -or $item.Start -ne 2 -or (Get-Service $name).StartType -ne 'Automatic')) {
            Set-Service -Name $name -StartupType Automatic
        }
        $after = Get-WpnPlan $name
        if ($after.Partial -or $after.Missing -or !$after.InGroup -or $after.Start -ne 2 -or ($user -and $after.Flags -ne 3)) {
            throw "Verification failed for $name."
        }
    }

    function Show-WpnStatus {
        Write-Host "`n[Active Services Status]" -ForegroundColor Cyan
        $svcs = Get-Service -Name 'WpnService', 'WpnUserService_*' -ErrorAction SilentlyContinue
        if ($svcs) {
            $svcs | Format-Table Name, Status, StartType -AutoSize | Out-Host
        } else {
            Write-Host "No active WpnService / WpnUserService_* instances found." -ForegroundColor Yellow
        }
        $uStart = Read-WpnVal "$root\WpnUserService" 'Start'
        $uFlags = Read-WpnVal "$root\WpnUserService" 'UserServiceFlags'
        Write-Host "User template (WpnUserService): Start=$uStart | UserServiceFlags=$uFlags (Expected: Start=2, Flags=3)" -ForegroundColor White
    }

    try {
        if (!$CheckOnly) {
            if (![Environment]::Is64BitProcess) { throw '64-bit PowerShell process required.' }
            if ([Environment]::OSVersion.Version.Build -lt 22000 -or (Read-WpnVal 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion' 'InstallationType') -ne 'Client') {
                throw 'Windows 11 client required.'
            }
        }

        $plans = @(foreach ($name in $names) { Get-WpnPlan $name })
        Write-Host "[Service Registry & Svchost Group Check]" -ForegroundColor Cyan
        $plans | Format-Table Name, Start, Flags, Missing, Partial, InGroup -AutoSize | Out-Host

        if ($CheckOnly) {
            Show-WpnStatus
            return
        }

        foreach ($item in $plans) { Test-WpnPlan $item }

        $ready = @(Get-Service 'WpnUserService_*' -ErrorAction SilentlyContinue)
        if (!($plans | Where-Object { $_.Missing -or $_.Partial -or !$_.InGroup -or $_.Start -ne 2 }) -and
            $plans[1].Flags -eq 3 -and
            $ready.Count -eq 1 -and
            $ready[0].Status -eq 'Running' -and
            $ready[0].StartType -eq 'Automatic' -and
            (Get-Service 'WpnService').Status -eq 'Running' -and
            (Get-Service 'WpnService').StartType -eq 'Automatic') {
            Show-WpnStatus
            Write-Host "`nAlready healthy. No changes needed." -ForegroundColor Green
            return
        }

        Save-WpnSettings $plans
        foreach ($item in $plans) { Repair-WpnDefinition $item ([ref]$rebootRequired) }

        if (!$rebootRequired) {
            if ((Get-Service 'WpnService').Status -ne 'Running') { Start-Service 'WpnService' }
            $instances = @(Get-Service 'WpnUserService_*' -ErrorAction SilentlyContinue)
            if ($instances.Count -eq 1 -and $instances[0].Status -eq 'Stopped' -and $instances[0].StartType -ne 'Disabled') {
                try {
                    Start-Service -Name $instances[0].Name
                } catch {
                    Write-Warning $_.Exception.Message
                    $rebootRequired = $true
                }
            }
        }

        Show-WpnStatus
        $instances = @(Get-Service 'WpnUserService_*' -ErrorAction SilentlyContinue)
        if ($rebootRequired -or $instances.Count -ne 1 -or $instances[0].Status -ne 'Running' -or $instances[0].StartType -ne 'Automatic' -or (Get-Service 'WpnService').Status -ne 'Running') {
            Write-Host "`nRESTART Windows, sign in, then try NVIDIA App. Run Check Only to verify." -ForegroundColor Yellow
            return
        }
        Write-Host "`nBoth notification services are running. Close and reopen NVIDIA App." -ForegroundColor Green
    } catch {
        Write-Host "`nERROR: $($_.Exception.Message)" -ForegroundColor Red
    }
}

function Invoke-FixNvidiaApp {
    while ($true) {
        Clear-Host
        Write-Host "==================================================================" -ForegroundColor Cyan
        Write-Host "         FIX NVIDIA APP (WpnService & WpnUserService)             " -ForegroundColor Cyan
        Write-Host "==================================================================" -ForegroundColor Cyan
        Write-Host " 1. Repair & Start (WpnService, WpnUserService, UserServiceFlags)" -ForegroundColor Green
        Write-Host " 2. Check Only (Inspect Services, WpnUserService_*, Flags)" -ForegroundColor Yellow
        Write-Host " B. Back to Main Menu`n" -ForegroundColor White

        $sub = (Read-Host "Choice (1-2 or B)").Trim().ToUpper()
        switch ($sub) {
            "B" { return }
            "1" {
                Clear-Host
                Write-Host "Running WPN Notification Services Repair..." -ForegroundColor Cyan
                Invoke-WpnRepairEngine
                Write-Host ""
                Pause
            }
            "2" {
                Clear-Host
                Write-Host "Checking WPN Notification Services Status..." -ForegroundColor Cyan
                Invoke-WpnRepairEngine -CheckOnly
                Write-Host ""
                Pause
            }
            default {
                Write-Host "Invalid choice." -ForegroundColor Red
                Start-Sleep -Seconds 1
            }
        }
    }
}

# =====================================================================
# ORGANIZED MAIN MENU LOOP
# =====================================================================
while ($true) {
    Clear-Host
    Write-Host "==================================================================" -ForegroundColor Cyan
    Write-Host "             SYSTEM TUNING UTILITY by BreakerGx                 " -ForegroundColor Cyan
    Write-Host "==================================================================" -ForegroundColor Cyan
    Write-Host " [A]  APPLY ALL RECOMMENDED TWEAKS (1 - 16)" -ForegroundColor Green
    Write-Host " [UA] UNIFIED ALL + EXTRA PACK [E] + ONLY AMD ADRENALIN [G]" -ForegroundColor Cyan
    Write-Host " [UN] UNIFIED ALL + EXTRA PACK [E] + ONLY NVIDIA [G]" -ForegroundColor Green
    Write-Host " [G]  GPU VENDOR TAB (AMD Adrenalin & NVIDIA - Outside ALL)" -ForegroundColor Yellow
    Write-Host " [E]  EXTRA TWEAKS PACK (Separate Menu)" -ForegroundColor Magenta
    Write-Host " [S]  System Tuning and Bios check" -ForegroundColor Cyan
    Write-Host "------------------------------------------------------------------" -ForegroundColor DarkGray
    Write-Host " [Core System & Latency (1-16 - Included in A)]" -ForegroundColor Cyan
    Write-Host "  1. GPU MSI Mode                       2. MPO & Windowed Opts"
    Write-Host "  3. Hardware Flip Queue                4. Advanced Graphics Settings"
    Write-Host "  5. Device Power & Wake (USB/PCI)      6. Network Power Savings"
    Write-Host "  7. Ultimate Power Plan                8. Timer Resolution Service (STR)"
    Write-Host "  9. PowerShell Script Policy          10. Win32 Priority Separation (0x26)"
    Write-Host " 11. MMAgent (Prefetch/Compression)    12. HAGS, NVMe Cache & Services"
    Write-Host " 13. Input Queue & TCP Low-Latency     14. Pause Windows Updates (365d)"
    Write-Host " 15. Game Bar & DVR Capture Off        16. Network Throttling & Resp (0)"
    Write-Host "------------------------------------------------------------------" -ForegroundColor DarkGray
    Write-Host " [Standalone Tweaks & Drivers]" -ForegroundColor Yellow
    Write-Host " 17. PCIe & Power Throttling           18. Realtek LAN Driver"
    Write-Host " 19. BCDEDIT Timer Policy              20. Visual & Explorer Speed"
    Write-Host "------------------------------------------------------------------" -ForegroundColor DarkGray
    Write-Host " [Cleanup & Restore]" -ForegroundColor Magenta
    Write-Host " 21. Clean Shader Cache & Temp         22. Flush DNS & Network Refresh"
    Write-Host " 23. NVMe TRIM & Storage Health        24. Telemetry Toggle"
    Write-Host " 25. Revert Core Tweaks (1-16)         26. Full Safe Revert (All Tweaks)"
    Write-Host " 27. Export Tuning Registry Backup     28. Fix NVIDIA App (DesktopNotification)"
    Write-Host "------------------------------------------------------------------" -ForegroundColor DarkGray
    Write-Host " [Q]  Exit" -ForegroundColor Red
    Write-Host "==================================================================" -ForegroundColor Cyan

    $selection = Read-Host "Select option (A, UA, UN, G, E, S, 1-28, or Q)"
    switch ($selection.ToUpper()) {
        { $_ -in @("A", "ALL") } { Invoke-AllRecommended }
        "UA" { Invoke-UnifiedAmdAll }
        "UN" { Invoke-UnifiedNvidiaAll }
        "G"  { Invoke-GpuVendorTabMenu }
        "E"  { Invoke-ExtraTweaksPackMenu }
        "S"  { Invoke-SystemTuningAndBiosCheck }
        "0"  { Invoke-AllRecommended }
        "1"  {
            Clear-Host
            Write-Host "1. MSI Mode: On (Recommended)"
            Write-Host "2. MSI Mode: Off (Default)"
            $sub = Read-Host "Choice (1-2)"
            if ($sub -eq "1") { Invoke-MsiMode -State 1 }
            elseif ($sub -eq "2") { Invoke-MsiMode -State 0 }
        }
        "2"  {
            Clear-Host
            Write-Host "1. MPO & Windowed Optimizations: On"
            Write-Host "2. MPO & Windowed Optimizations: Off"
            $sub = Read-Host "Choice (1-2)"
            if ($sub -eq "1") { Invoke-MpoOptimizations -Enable $true }
            elseif ($sub -eq "2") { Invoke-MpoOptimizations -Enable $false }
        }
        "3"  {
            Clear-Host
            Write-Host "1. Hardware Composed Independent Flip"
            Write-Host "2. Hardware Independent Flip (Default)"
            $sub = Read-Host "Choice (1-2)"
            if ($sub -in @("1", "2")) { Invoke-FlipQueue -Option ([int]$sub) }
        }
        "4"  { Start-Process "ms-settings:display-advancedgraphics" }
        "5"  {
            Clear-Host
            Write-Host "1. Device Power & Wake: Off (Recommended)"
            Write-Host "2. Device Power & Wake: Default"
            $sub = Read-Host "Choice (1-2)"
            if ($sub -eq "1") { Invoke-DevicePowerSavings -DisableSavings $true }
            elseif ($sub -eq "2") { Invoke-DevicePowerSavings -DisableSavings $false }
        }
        "6"  {
            Clear-Host
            Write-Host "1. Network Power Savings: Off (Recommended)"
            Write-Host "2. Network Power Savings: Default"
            $sub = Read-Host "Choice (1-2)"
            if ($sub -eq "1") { Invoke-NetworkPowerSavings -DisableSavings $true }
            elseif ($sub -eq "2") { Invoke-NetworkPowerSavings -DisableSavings $false }
        }
        "7"  {
            Clear-Host
            Write-Host "1. Ultimate Power Plan: On (Recommended)"
            Write-Host "2. Restore Power Plans: Default"
            $sub = Read-Host "Choice (1-2)"
            if ($sub -in @("1", "2")) { Invoke-PowerPlanConfig -Option ([int]$sub) }
        }
        "8"  {
            Clear-Host
            Write-Host "1. Timer Resolution Service (STR): On"
            Write-Host "2. Timer Resolution Service (STR): Off"
            $sub = Read-Host "Choice (1-2)"
            if ($sub -in @("1", "2")) { Invoke-TimerResolution -Option ([int]$sub) }
        }
        "9"  {
            Clear-Host
            Write-Host "1. Enable PowerShell Scripts & Unblock"
            Write-Host "2. Restricted Policy (Default)"
            $sub = Read-Host "Choice (1-2)"
            if ($sub -eq "1") { Invoke-ScriptSettings -Enable $true }
            elseif ($sub -eq "2") { Invoke-ScriptSettings -Enable $false }
        }
        "10" { Invoke-PrioritySeparation }
        "11" {
            Clear-Host
            Write-Host "1. MMAgent: Off (Recommended)"
            Write-Host "2. MMAgent: Default"
            Write-Host "3. Check Current Status"
            $sub = Read-Host "Choice (1-3)"
            if ($sub -in @("1", "2", "3")) { Invoke-MMAgentConfig -Option ([int]$sub) }
        }
        "12" {
            Clear-Host
            Write-Host "1. Apply HAGS, NVMe Cache & Services"
            Write-Host "2. Restore Defaults"
            $sub = Read-Host "Choice (1-2)"
            if ($sub -in @("1", "2")) { Invoke-HagsNvmeAndServices -Option ([int]$sub) }
        }
        "13" {
            Clear-Host
            Write-Host "1. Apply Input Queue & TCP Low-Latency"
            Write-Host "2. Restore Defaults"
            $sub = Read-Host "Choice (1-2)"
            if ($sub -in @("1", "2")) { Invoke-InputQueueAndTcpTweaks -Option ([int]$sub) }
        }
        "14" { Invoke-PauseWindowsUpdates -Option 1 }
        "15" {
            Clear-Host
            Write-Host "1. Game Bar & DVR: Off (Recommended)"
            Write-Host "2. Game Bar & DVR: Default"
            $sub = Read-Host "Choice (1-2)"
            if ($sub -in @("1", "2")) { Invoke-GameBarAndDvrTweaks -Option ([int]$sub) }
        }
        "16" {
            Clear-Host
            Write-Host "1. Apply Low-Latency Network Scheduling"
            Write-Host "2. Restore Default Scheduling"
            $sub = Read-Host "Choice (1-2)"
            if ($sub -in @("1", "2")) { Invoke-NetworkSchedulingTweaks -Option ([int]$sub) }
        }
        "17" {
            Clear-Host
            Write-Host "1. Apply PCIe & Power Throttling"
            Write-Host "2. Restore Defaults"
            $sub = Read-Host "Choice (1-2)"
            if ($sub -in @("1", "2")) { Invoke-HardwareAndPolicyTweaks -Option ([int]$sub) }
        }
        "18" { Invoke-RealtekLanDriver }
        "19" {
            Clear-Host
            Write-Host "1. Apply Low-Overhead BCD Timer"
            Write-Host "2. Restore BCD Defaults"
            $sub = Read-Host "Choice (1-2)"
            if ($sub -in @("1", "2")) { Invoke-BcdClockTweaks -Option ([int]$sub) }
        }
        "20" {
            Clear-Host
            Write-Host "1. Fast / Low-Delay Animations"
            Write-Host "2. Restore Default Animations"
            $sub = Read-Host "Choice (1-2)"
            if ($sub -in @("1", "2")) { Invoke-VisualResponsiveness -Option ([int]$sub) }
        }
        "21" { Invoke-ShaderCacheCleanup }
        "22" { Invoke-NetworkStackRefresh }
        "23" { Invoke-NvmeTrimAndHealth }
        "24" {
            Clear-Host
            Write-Host "1. Disable Telemetry & CEIP Tasks"
            Write-Host "2. Restore Telemetry Defaults"
            $sub = Read-Host "Choice (1-2)"
            if ($sub -in @("1", "2")) { Invoke-TelemetryToggle -Option ([int]$sub) }
        }
        "25" { Invoke-RevertCoreTweaks }
        "26" { Invoke-FullSafeRevert }
        "27" { Invoke-TuningBackupSnapshot }
        "28" { Invoke-FixNvidiaApp }
        "Q"  { exit }
        default {
            Write-Host "Invalid option. Press Enter to continue..." -ForegroundColor Red
            Read-Host | Out-Null
        }
    }
}
