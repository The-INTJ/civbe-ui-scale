<#
    Set-CivBEDisplay.ps1  --  one-command switch between the 4K and 1080p rigs.

        .\Set-CivBEDisplay.ps1 -Display 4k       # 2x UI sweep  + 3840x2160
        .\Set-CivBEDisplay.ps1 -Display 1080p    # stock UI     + 1920x1080
        .\Set-CivBEDisplay.ps1 -Status           # what's applied right now

    Both directions are idempotent and can be run in any order. "1080p" restores
    the stock UI byte-for-byte from the pristine backup, because stock IS the
    1080p-correct layout -- there is nothing to scale on that panel.

    -SkipResolution leaves GraphicsSettings.ini alone if you'd rather set the
    resolution from the in-game Options menu.

    See README.md for why any of this is necessary.
#>

[CmdletBinding(DefaultParameterSetName = 'Set')]
param(
    [Parameter(ParameterSetName = 'Set', Mandatory = $true)]
    [ValidateSet('4k', '1080p')]
    [string] $Display,

    [Parameter(ParameterSetName = 'Set')]
    [ValidateRange(1.0, 3.0)]
    [double] $Scale = 2.0,

    [Parameter(ParameterSetName = 'Set')]
    [switch] $SkipResolution,

    [Parameter(ParameterSetName = 'Status', Mandatory = $true)]
    [switch] $Status
)

$ErrorActionPreference = 'Stop'

$Scaler       = Join-Path $PSScriptRoot 'CivBE-UIScale.ps1'
$GameDir      = "C:\Program Files (x86)\Steam\steamapps\common\Sid Meier's Civilization Beyond Earth"
$OverrideFile = Join-Path $GameDir 'Assets\UI\LanguageSpecific\en_US\LanguageSpecificStyles.xml'
$GfxIni       = Join-Path $env:USERPROFILE 'OneDrive\Documents\My Games\Sid Meier''s Civilization Beyond Earth\GraphicsSettings.ini'

function Get-AppliedScale {
    if (-not (Test-Path $OverrideFile)) { return $null }
    $m = [regex]::Match([System.IO.File]::ReadAllText($OverrideFile), 'UI scale ([\d.]+)x')
    if ($m.Success) { return [double]$m.Groups[1].Value }
    return 'unknown'
}

function Get-IniResolution {
    if (-not (Test-Path $GfxIni)) { return 'GraphicsSettings.ini not found' }
    $t = [System.IO.File]::ReadAllText($GfxIni)
    $x = [regex]::Match($t, '(?m)^\s*WindowResX\s*=\s*(\d+)')
    $y = [regex]::Match($t, '(?m)^\s*WindowResY\s*=\s*(\d+)')
    if ($x.Success -and $y.Success) { return "$($x.Groups[1].Value)x$($y.Groups[1].Value)" }
    return 'unreadable'
}

function Set-IniResolution([int] $W, [int] $H) {
    if (-not (Test-Path $GfxIni)) {
        Write-Host '  ! GraphicsSettings.ini not found -- set the resolution in-game instead.' -ForegroundColor Yellow
        return
    }
    $t = [System.IO.File]::ReadAllText($GfxIni)
    $t = [regex]::Replace($t, '(?m)^(\s*WindowResX\s*=\s*)\d+', "`${1}$W")
    $t = [regex]::Replace($t, '(?m)^(\s*WindowResY\s*=\s*)\d+', "`${1}$H")
    [System.IO.File]::WriteAllText($GfxIni, $t, (New-Object System.Text.UTF8Encoding($false)))
    Write-Host "  resolution set to ${W}x${H}" -ForegroundColor DarkGray
}

# ------------------------------------------------------------------ main

if ($Status) {
    $applied = Get-AppliedScale
    Write-Host ''
    if ($null -eq $applied) {
        Write-Host '  UI          : stock (1080p layout)' -ForegroundColor Green
    } else {
        Write-Host "  UI          : scaled ${applied}x" -ForegroundColor Green
    }
    Write-Host "  Game res    : $(Get-IniResolution)"
    Write-Host "  Backup      : $(if (Test-Path (Join-Path $PSScriptRoot 'backup-ui-pristine')) { 'present' } else { 'MISSING' })"
    Write-Host ''
    return
}

if (-not (Test-Path $Scaler)) { throw "Scaler not found: $Scaler" }

Write-Host ''
switch ($Display) {
    '4k' {
        Write-Host "Switching to 4K (UI ${Scale}x)" -ForegroundColor Cyan
        & $Scaler -Scale $Scale -Mode Full
        if (-not $SkipResolution) { Set-IniResolution 3840 2160 }
    }
    '1080p' {
        Write-Host 'Switching to 1080p (stock UI)' -ForegroundColor Cyan
        & $Scaler -Restore
        if (-not $SkipResolution) { Set-IniResolution 1920 1080 }
    }
}
Write-Host ''
& $PSCommandPath -Status
