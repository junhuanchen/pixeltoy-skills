param(
    [string]$SourceDirectory = "docs/pico8-128-palette-comparison",
    [string]$OutputDirectory = "pico-8/palette-wallpapers"
)

$ErrorActionPreference = "Stop"
Add-Type -AssemblyName System.Drawing

$picoPalette = @(
    @(0,0,0), @(29,43,83), @(126,37,83), @(0,135,81),
    @(171,82,54), @(95,87,79), @(194,195,199), @(255,241,232),
    @(255,0,77), @(255,163,0), @(255,236,39), @(0,228,54),
    @(41,173,255), @(131,118,156), @(255,119,168), @(255,204,170)
)

function Get-NearestPicoColor([System.Drawing.Color]$color) {
    $best = 0
    $bestDistance = [double]::PositiveInfinity
    for ($i = 0; $i -lt $picoPalette.Count; $i++) {
        $dr = $color.R - $picoPalette[$i][0]
        $dg = $color.G - $picoPalette[$i][1]
        $db = $color.B - $picoPalette[$i][2]
        $distance = 3 * $dr * $dr + 4 * $dg * $dg + 2 * $db * $db
        if ($distance -lt $bestDistance) {
            $bestDistance = $distance
            $best = $i
        }
    }
    return $best
}

function Convert-PngToP8([System.IO.FileInfo]$source, [string]$destination) {
    $bitmap = [System.Drawing.Bitmap]::FromFile($source.FullName)
    try {
        if ($bitmap.Width -ne 128 -or $bitmap.Height -ne 128) {
            throw "$($source.Name) must be exactly 128x128"
        }

        $colors = [System.Collections.Generic.List[System.Drawing.Color]]::new()
        $indices = [System.Collections.Generic.Dictionary[int,int]]::new()
        $pixels = [int[,]]::new(128, 128)
        for ($y = 0; $y -lt 128; $y++) {
            for ($x = 0; $x -lt 128; $x++) {
                $color = $bitmap.GetPixel($x, $y)
                $key = $color.ToArgb()
                if (-not $indices.ContainsKey($key)) {
                    if ($colors.Count -ge 64) {
                        throw "$($source.Name) contains more than 64 colours"
                    }
                    $indices[$key] = $colors.Count
                    $colors.Add($color)
                }
                $pixels[$x,$y] = $indices[$key]
            }
        }

        $encoded = [System.Text.StringBuilder]::new()
        for ($y = 0; $y -lt 128; $y++) {
            $x = 0
            while ($x -lt 128) {
                $colorIndex = $pixels[$x,$y]
                $length = 1
                while ($x + $length -lt 128 -and
                       $pixels[($x + $length),$y] -eq $colorIndex -and
                       $length -lt 255) {
                    $length++
                }
                [void]$encoded.Append($colorIndex.ToString("x2"))
                [void]$encoded.Append($length.ToString("x2"))
                $x += $length
            }
        }

        $lines = [System.Collections.Generic.List[string]]::new()
        $lines.Add("pico-8 cartridge // http://www.pico-8.com")
        $lines.Add("version 42")
        $lines.Add("__lua__")
        $lines.Add("-- generated palette wallpaper: $($source.BaseName)")
        $lines.Add("-- pixeltoy: exact palette64  other PICO-8 environments: 16-colour fallback")
        $lines.Add("")
        $lines.Add('has_p64=type(p64clear)=="function" and type(p64pal)=="function"')

        $fallback = for ($i = 0; $i -lt $colors.Count; $i++) {
            Get-NearestPicoColor $colors[$i]
        }
        $lines.Add("fallback={" + ($fallback -join ",") + "}")
        $lines.Add("palette={")
        for ($i = 0; $i -lt $colors.Count; $i++) {
            $c = $colors[$i]
            $comma = if ($i -lt $colors.Count - 1) { "," } else { "" }
            $lines.Add(" {$($c.R),$($c.G),$($c.B)}$comma")
        }
        $lines.Add("}")
        $lines.Add("")
        $lines.Add("if not has_p64 then")
        $lines.Add(" function p64clear() cls(0) end")
        $lines.Add(" function p64pal() end")
        $lines.Add(" function p64line(x0,y0,x1,y1,c)")
        $lines.Add("  line(x0,y0,x1,y1,fallback[c+1])")
        $lines.Add(" end")
        $lines.Add("end")
        $lines.Add("")
        $lines.Add("data={")
        $data = $encoded.ToString()
        for ($offset = 0; $offset -lt $data.Length; $offset += 128) {
            $length = [Math]::Min(128, $data.Length - $offset)
            $comma = if ($offset + $length -lt $data.Length) { "," } else { "" }
            $lines.Add(' "' + $data.Substring($offset, $length) + '"' + $comma)
        }
        $lines.Add("}")
        $lines.Add("")
        $lines.Add("function _init()")
        $lines.Add(" p64clear()")
        $lines.Add(" if has_p64 then")
        $lines.Add("  for i=1,#palette do")
        $lines.Add("   local c=palette[i]")
        $lines.Add("   p64pal(i-1,c[1],c[2],c[3])")
        $lines.Add("  end")
        $lines.Add(" end")
        $lines.Add(" local x=0 local y=0")
        $lines.Add(" for s in all(data) do")
        $lines.Add("  for i=1,#s,4 do")
        $lines.Add('   local c=tonum("0x"..sub(s,i,i+1))')
        $lines.Add('   local n=tonum("0x"..sub(s,i+2,i+3))')
        $lines.Add("   p64line(x,y,x+n-1,y,c)")
        $lines.Add("   x+=n")
        $lines.Add("   if x>=128 then x=0 y+=1 end")
        $lines.Add("  end")
        $lines.Add(" end")
        $lines.Add("end")
        $lines.Add("")
        $lines.Add("function _draw() end")
        $lines.Add("")
        $lines.Add("__gfx__")
        $lines.Add(("0" * 128))

        [System.IO.File]::WriteAllText(
            $destination, ($lines -join "`n") + "`n",
            [System.Text.Encoding]::ASCII)
        return [pscustomobject]@{
            Source = $source.Name
            Output = [System.IO.Path]::GetFileName($destination)
            Colors = $colors.Count
            Runs = $encoded.Length / 4
            Bytes = (Get-Item -LiteralPath $destination).Length
        }
    }
    finally {
        $bitmap.Dispose()
    }
}

$sourceRoot = (Resolve-Path -LiteralPath $SourceDirectory).Path
New-Item -ItemType Directory -Path $OutputDirectory -Force | Out-Null
$outputRoot = (Resolve-Path -LiteralPath $OutputDirectory).Path

$results = foreach ($source in Get-ChildItem -LiteralPath $sourceRoot -Filter "*.png" | Sort-Object Name) {
    $name = $source.BaseName.Replace("-", "_") + ".p8"
    Convert-PngToP8 $source (Join-Path $outputRoot $name)
}
$results | Format-Table -AutoSize
