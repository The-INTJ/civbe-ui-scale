<#
    CivBE-UIScale.ps1  --  Civilization: Beyond Earth UI scaler for 4K

    THE PROBLEM
      Beyond Earth's UI is fixed-pixel. It has no scaling lever of any kind
      (the exe exposes only UIManager::GetScreenSizeVal -- a query, not a
      scale). Every panel, button, icon and glyph is authored in literal
      pixels against a ~1080p canvas, so at 3840x2160 the entire interface
      renders at roughly half its intended physical size.

    THE FIX
      Rewrite the authored pixel geometry. Two modes:

        -Mode Fonts   Only font sizes. Safe, but panels stay small, so the
                      practical ceiling is ~1.5x before text overflows the
                      fixed-size containers.

        -Mode Full    Fonts AND container geometry (Size, Offset, Padding,
                      WrapWidth, ScrollBar Length, ...) across all UI XML,
                      plus the hardcoded layout calls in the Lua. Because
                      containers grow with the text, 2.0x is coherent here.

    WHAT IS DELIBERATELY NOT SCALED
      Texture-space values, which describe the source .dds rather than the
      screen. Scaling these corrupts sprite lookups:
        TextureOffset, StateOffsetIncrement, SliceCorner, SliceSize,
        SliceTextureSize, SliceStart, all *TexStart / cap-size attributes,
        and Lua's SetTextureOffsetVal / SetPercent.
      Assets\UI\FontIcons\FontIcons.xml is skipped wholesale: its Size=
      attribute is simultaneously the atlas source rect and the draw size,
      so doubling it would sample neighbouring icons. Inline text icons
      therefore stay 22px -- see KNOWN LIMITATIONS below.

    USAGE
        .\CivBE-UIScale.ps1                        # Full sweep at 2.0x
        .\CivBE-UIScale.ps1 -Scale 1.75            # gentler full sweep
        .\CivBE-UIScale.ps1 -Mode Fonts -Scale 1.5 # conservative, fonts only
        .\CivBE-UIScale.ps1 -Restore               # revert everything

    Re-running is always safe: every sweep is re-derived from the pristine
    backup taken on first run, never from already-patched files.

    KNOWN LIMITATIONS
      * Inline text icons (energy/science/culture glyphs inside sentences)
        stay 22px and will look small next to scaled text.
      * 9-slice panel borders keep their authored corner thickness, so
        frames read slightly thinner relative to the larger panels.
      * Panel background textures are upscaled by the engine and will be
        correspondingly softer.
#>

[CmdletBinding()]
param(
    [ValidateRange(1.0, 3.0)]
    [double] $Scale = 2.0,

    [ValidateSet('Full', 'Fonts')]
    [string] $Mode = 'Full',

    [switch] $Restore
)

$ErrorActionPreference = 'Stop'

$GameDir      = "C:\Program Files (x86)\Steam\steamapps\common\Sid Meier's Civilization Beyond Earth"
$UiDir        = Join-Path $GameDir 'Assets\UI'
$BackupDir    = Join-Path $PSScriptRoot 'backup-ui-pristine'
$OverrideDir  = Join-Path $GameDir 'Assets\UI\LanguageSpecific\en_US'
$OverrideFile = Join-Path $OverrideDir 'LanguageSpecificStyles.xml'

# Screen-space geometry. Safe to scale.
$ScalableAttrs = @(
    'Size', 'Offset', 'Padding', 'WrapWidth', 'LeadingOffset', 'FontSize',
    'TextOffset', 'TruncateWidth', 'StackPadding', 'SpaceForScroll',
    'ScrollThreshold', 'Length', 'StepSize', 'ButtonSize', 'CheckSize',
    'EndOffset', 'Gutter', 'SizePadding', 'AutoSizePadding', 'ReduceWidth'
)

# Lua layout setters taking literal pixel args. SetTextureOffsetVal and
# SetPercent are intentionally absent -- atlas coords and 0..1 fractions.
$LuaSetters2 = @('SetSizeVal', 'SetOffsetVal')
$LuaSetters1 = @('SetSizeX', 'SetSizeY', 'SetOffsetX', 'SetOffsetY', 'SetWrapWidth')

# Sprite atlas: Size= is both source rect and draw size. Never touch.
$SkipFiles = @('FontIcons.xml')

# Base font sizes exactly as authored in Assets\UI\Styles.xml (lines 1844-1859).
$BodyFont  = 'n023014t.ttf'
$TitleFont = 'p0_bgt45.ttf'
$BaseStyles = [ordered]@{
    'FontNormal14' = 12; 'FontNormal15' = 13; 'FontNormal16' = 14; 'FontNormal17' = 15
    'FontNormal18' = 16; 'FontNormal20' = 18; 'FontNormal22' = 20; 'FontNormal23' = 21
    'FontNormal24' = 22; 'FontNormal25' = 23; 'FontNormal26' = 24; 'FontNormal28' = 26
    'FontNormal36' = 36
}

# --------------------------------------------------------------- helpers

function Assert-GameClosed {
    if (Get-Process -Name 'CivilizationBE_DX11', 'CivilizationBE_Mantle' -ErrorAction SilentlyContinue) {
        throw 'Beyond Earth is running. Close it first -- the UI is parsed once at startup.'
    }
}

function Write-Utf8NoBom([string] $Path, [string] $Text) {
    [System.IO.File]::WriteAllText($Path, $Text, (New-Object System.Text.UTF8Encoding($false)))
}

# Scales every numeric token in an attribute value, leaving keywords
# (parent, Full, ...) intact. "parent-40,505" -> "parent-80,1010".
function Convert-ValueString([string] $Value) {
    return [regex]::Replace($Value, '-?\d+(?:\.\d+)?', {
        param($m)
        $scaled = [double]$m.Value * $script:__scale
        if ($m.Value.Contains('.')) {
            return ([math]::Round($scaled, 2)).ToString([System.Globalization.CultureInfo]::InvariantCulture)
        }
        return [string][int][math]::Round($scaled, [System.MidpointRounding]::AwayFromZero)
    })
}

function Save-Pristine {
    if (Test-Path $BackupDir) { return }
    Write-Host '  taking pristine backup of Assets\UI ...' -ForegroundColor DarkGray
    New-Item -ItemType Directory -Path $BackupDir -Force | Out-Null
    Copy-Item -Path (Join-Path $UiDir '*') -Destination $BackupDir -Recurse -Force
    $n = (Get-ChildItem $BackupDir -Recurse -File).Count
    Write-Host "  backed up $n files" -ForegroundColor DarkGray
}

function Restore-All {
    if (-not (Test-Path $BackupDir)) { throw "No backup found at $BackupDir -- nothing to restore." }
    Write-Host 'Reverting to stock UI ...' -ForegroundColor Cyan
    Copy-Item -Path (Join-Path $BackupDir '*') -Destination $UiDir -Recurse -Force
    if (Test-Path $OverrideFile) { Remove-Item $OverrideFile -Force }
    Write-Host 'Stock UI restored.' -ForegroundColor Green
}

function New-OverrideStylesheet {
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.AppendLine('<?xml version="1.0" encoding="utf-8"?>')
    [void]$sb.AppendLine('<StyleSheet>')
    [void]$sb.AppendLine('')
    [void]$sb.AppendLine("  <!-- UI scale ${script:__scale}x. Generated by CivBE-UIScale.ps1. -->")
    [void]$sb.AppendLine('  <!-- Delete this file to restore stock font sizes.        -->')
    [void]$sb.AppendLine('')
    foreach ($name in $BaseStyles.Keys) {
        $px = [int][math]::Round($BaseStyles[$name] * $script:__scale)
        [void]$sb.AppendLine(('  <{0} Font="{1}" FontSize="{2}"/>' -f $name, $BodyFont, $px))
    }
    [void]$sb.AppendLine('')
    [void]$sb.AppendLine(('  <FontTitle Font="{0}" FontSize="{1}"/>' -f $TitleFont, [int][math]::Round(18 * $script:__scale)))
    [void]$sb.AppendLine('')
    [void]$sb.AppendLine('</StyleSheet>')
    return $sb.ToString()
}

function Invoke-XmlSweep([bool] $GeometryToo) {
    $attrs = if ($GeometryToo) { $ScalableAttrs } else { @('FontSize') }
    # (?<![\w-]) stops "Offset" matching inside "TextureOffset"/"StateOffsetIncrement".
    $pattern = '(?<![\w-])(' + ($attrs -join '|') + ')="([^"]*)"'
    $rx = New-Object System.Text.RegularExpressions.Regex($pattern)

    $filesChanged = 0; $valuesChanged = 0
    foreach ($src in Get-ChildItem $BackupDir -Recurse -File -Include *.xml) {
        if ($SkipFiles -contains $src.Name) { continue }
        $rel  = $src.FullName.Substring($BackupDir.Length).TrimStart('\')
        $dest = Join-Path $UiDir $rel
        $text = [System.IO.File]::ReadAllText($src.FullName)

        $local = 0
        $out = $rx.Replace($text, {
            param($m)
            $new = Convert-ValueString $m.Groups[2].Value
            if ($new -ne $m.Groups[2].Value) { $script:__hits++ }
            return $m.Groups[1].Value + '="' + $new + '"'
        })

        if ($out -ne $text) {
            Write-Utf8NoBom $dest $out
            $filesChanged++
        }
    }
    return @($filesChanged, $script:__hits)
}

function Invoke-LuaSweep {
    $filesChanged = 0
    foreach ($src in Get-ChildItem $BackupDir -Recurse -File -Include *.lua) {
        $rel  = $src.FullName.Substring($BackupDir.Length).TrimStart('\')
        $dest = Join-Path $UiDir $rel
        $text = [System.IO.File]::ReadAllText($src.FullName)
        $out  = $text

        foreach ($fn in $LuaSetters2) {
            $out = [regex]::Replace($out, "(?<!\w)($fn)\s*\(\s*(-?\d+(?:\.\d+)?)\s*,\s*(-?\d+(?:\.\d+)?)\s*\)", {
                param($m)
                $script:__luahits++
                $a = Convert-ValueString $m.Groups[2].Value
                $b = Convert-ValueString $m.Groups[3].Value
                return $m.Groups[1].Value + '(' + $a + ', ' + $b + ')'
            })
        }
        foreach ($fn in $LuaSetters1) {
            $out = [regex]::Replace($out, "(?<!\w)($fn)\s*\(\s*(-?\d+(?:\.\d+)?)\s*\)", {
                param($m)
                $script:__luahits++
                $a = Convert-ValueString $m.Groups[2].Value
                return $m.Groups[1].Value + '(' + $a + ')'
            })
        }

        if ($out -ne $text) { Write-Utf8NoBom $dest $out; $filesChanged++ }
    }
    return $filesChanged
}

# ------------------------------------------------------------------ main

if (-not (Test-Path $GameDir)) { throw "Game folder not found: $GameDir" }
Assert-GameClosed

if ($Restore) { Restore-All; return }

$script:__scale   = $Scale
$script:__hits    = 0
$script:__luahits = 0

Write-Host ''
Write-Host "Beyond Earth UI scaler  --  mode=$Mode  scale=${Scale}x" -ForegroundColor Cyan
Write-Host ''

Save-Pristine

# Always reset to pristine so re-runs compose from stock, not from patched output.
Copy-Item -Path (Join-Path $BackupDir '*') -Destination $UiDir -Recurse -Force

$geom = ($Mode -eq 'Full')
$res  = Invoke-XmlSweep $geom
Write-Host ("  xml    {0,4} files, {1,6} values scaled" -f $res[0], $res[1]) -ForegroundColor DarkGray

if ($geom) {
    $luaFiles = Invoke-LuaSweep
    Write-Host ("  lua    {0,4} files, {1,6} layout calls scaled" -f $luaFiles, $script:__luahits) -ForegroundColor DarkGray
}

if (-not (Test-Path $OverrideDir)) { New-Item -ItemType Directory -Path $OverrideDir -Force | Out-Null }
Write-Utf8NoBom $OverrideFile (New-OverrideStylesheet)
Write-Host '  fonts  LanguageSpecificStyles.xml written (en_US override)' -ForegroundColor DarkGray

Write-Host ''
Write-Host 'Font sizes:' -ForegroundColor Cyan
foreach ($name in $BaseStyles.Keys) {
    Write-Host ("  {0,-14} {1,3}px -> {2,3}px" -f $name, $BaseStyles[$name], [int][math]::Round($BaseStyles[$name] * $Scale))
}
Write-Host ''
Write-Host 'Done. Set the game to 3840x2160 in Options > Video, then restart it.' -ForegroundColor Green
Write-Host ''
Write-Host 'Dial back:  .\CivBE-UIScale.ps1 -Scale 1.75' -ForegroundColor DarkGray
Write-Host 'Revert:     .\CivBE-UIScale.ps1 -Restore' -ForegroundColor DarkGray
Write-Host ''
