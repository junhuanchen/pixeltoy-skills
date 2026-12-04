param(
    [string]$SourceImage = "docs/pico8-128-palette-comparison/night-64.png",
    [string]$StaticCartridge = "pico-8/palette-wallpapers/night_64.p8",
    [string]$OutputCartridge = "pico-8/palette-wallpapers/night_64_dynamic.p8",
    [string]$FrameDirectory = "docs/pico8-128-palette-comparison/night-micro-frames"
)

$ErrorActionPreference = "Stop"
Add-Type -AssemblyName System.Drawing

$sourcePath = (Resolve-Path -LiteralPath $SourceImage).Path
$staticPath = (Resolve-Path -LiteralPath $StaticCartridge).Path
New-Item -ItemType Directory -Path $FrameDirectory -Force | Out-Null
$frameRoot = (Resolve-Path -LiteralPath $FrameDirectory).Path

$staticText = Get-Content -Raw -LiteralPath $staticPath
$paletteBlock = [regex]::Match(
    $staticText, 'palette=\{([\s\S]*?)\n\}').Groups[1].Value
$palette = @([regex]::Matches($paletteBlock, '\{(\d+),(\d+),(\d+)\}') |
    ForEach-Object {
        [System.Drawing.Color]::FromArgb(
            [int]$_.Groups[1].Value,
            [int]$_.Groups[2].Value,
            [int]$_.Groups[3].Value)
    })
if ($palette.Count -ne 64) { throw "Expected a 64-colour source palette" }

$colorToIndex = [System.Collections.Generic.Dictionary[int,int]]::new()
for ($i = 0; $i -lt $palette.Count; $i++) {
    $colorToIndex[$palette[$i].ToArgb()] = $i
}

$bitmap = [System.Drawing.Bitmap]::FromFile($sourcePath)
try {
    if ($bitmap.Width -ne 128 -or $bitmap.Height -ne 128) {
        throw "Source image must be 128x128"
    }
    $base = [int[,]]::new(128, 128)
    for ($y = 0; $y -lt 128; $y++) {
        for ($x = 0; $x -lt 128; $x++) {
            $base[$x,$y] = $colorToIndex[$bitmap.GetPixel($x,$y).ToArgb()]
        }
    }
}
finally {
    $bitmap.Dispose()
}

function Copy-Pixels([int[,]]$source) {
    $copy = [int[,]]::new(128, 128)
    [Array]::Copy($source, $copy, $source.Length)
    return ,$copy
}

function Is-Highlight([int]$index) {
    return $index -in @(9,11,13,17,20,36,38)
}

function Test-ProtectedPixel([int]$x, [int]$y) {
    # Keep all hard silhouettes anchored. Motion passing behind these shapes is
    # much less distracting than moving the reeds, boat, or foreground rocks.
    if ($x -ge 89 -and $x -le 108 -and $y -ge 42 -and $y -le 66) {
        return $true
    }
    if ($x -le 31 -and $y -ge 54) { return $true }
    if ($y -ge 103 -and ($x -le 43 -or $x -ge 84)) { return $true }
    return $false
}

function New-MicroFrame([int]$frame) {
    $pixels = Copy-Pixels $base
    $tau = [Math]::PI * 2.0
    $time = $tau * $frame / 6.0

    # Move groups of existing bright brush pixels rather than resampling whole
    # rows. The delayed displacement makes the two foam bands roll shoreward,
    # while keeping the underlying 64-colour painting visually registered.
    for ($y = 72; $y -le 98; $y++) {
        for ($x = 3; $x -le 124; $x++) {
            $index = $base[$x,$y]
            if ((Is-Highlight $index) -and (($x * 11 + $y * 7) % 3 -eq 0)) {
                $band = if ($y -le 84) { 2 } else { 3 }
                $delay = if ($band -eq 2) { 0.45 } else { 1.1 }
                $amplitude = if ($band -eq 2) { 2.0 } else { 4.0 }
                $surge = [int][Math]::Round($amplitude * [Math]::Sin($time - $delay))
                $drift = [int][Math]::Round([Math]::Sin($time + ($y * 0.35)))
                $targetX = [Math]::Max(2, [Math]::Min(125, $x + $drift))
                $targetY = [Math]::Max(69, [Math]::Min(102, $y + $surge))
                if (-not (Test-ProtectedPixel $x $targetY)) {
                    $pixels[$x,$y] = $base[$x,[Math]::Max(47,$y - 1)]
                    $pixels[$targetX,$targetY] = $index
                }
            }
        }
    }

    # The moon path breathes in both axes, but only selected highlights move so
    # that it remains a broken reflection rather than a rigid vertical object.
    for ($y = 48; $y -le 110; $y++) {
        for ($x = 43; $x -le 84; $x++) {
            $index = $base[$x,$y]
            if ((Is-Highlight $index) -and (($x * 7 + $y * 13) % 3 -eq 0)) {
                $dx = [int][Math]::Round(2.0 * [Math]::Sin($time + ($y * 0.29)))
                $dy = [int][Math]::Round(2.0 * [Math]::Sin($time - 1.45))
                $targetX = [Math]::Max(41, [Math]::Min(86, $x + $dx))
                $targetY = [Math]::Max(47, [Math]::Min(112, $y + $dy))
                $pixels[$x,$y] = $base[[Math]::Max(0,$x - 1),$y]
                $pixels[$targetX,$targetY] = $index
            }
        }
    }

    return ,$pixels
}

function Convert-DeltaToRle([int[,]]$pixels) {
    $encoded = [System.Text.StringBuilder]::new()
    for ($y = 47; $y -le 112; $y++) {
        $x = 0
        while ($x -lt 128) {
            $value = if ($pixels[$x,$y] -eq $base[$x,$y]) {
                255
            } else {
                $pixels[$x,$y]
            }
            $length = 1
            while ($x + $length -lt 128 -and $length -lt 255) {
                $next = if ($pixels[($x + $length),$y] -eq
                    $base[($x + $length),$y]) { 255 } else {
                    $pixels[($x + $length),$y]
                }
                if ($next -ne $value) { break }
                $length++
            }
            [void]$encoded.Append($value.ToString("x2"))
            [void]$encoded.Append($length.ToString("x2"))
            $x += $length
        }
    }
    return $encoded.ToString()
}

function Convert-LayerToRle(
    [int[,]]$pixels, [int[,]]$clean, [int]$layer,
    [int]$x0, [int]$y0, [int]$width, [int]$height) {
    $encoded = [System.Text.StringBuilder]::new()
    $size = $width * $height
    $pixel = 0
    while ($pixel -lt $size) {
        $localX = $pixel % $width
        $localY = [Math]::Floor($pixel / $width)
        $x = $x0 + $localX
        $y = $y0 + $localY
        $owner = if ($x -ge 41 -and $x -le 86) { 2 }
            elseif ($y -le 85) { 0 } else { 1 }
        $value = if ($owner -eq $layer -and
            $pixels[$x,$y] -ne $clean[$x,$y]) {
            $pixels[$x,$y]
        } else { 255 }
        $length = 1
        while ($pixel + $length -lt $size -and $length -lt 255) {
            $nextPixel = $pixel + $length
            $nextX = $x0 + ($nextPixel % $width)
            $nextY = $y0 + [Math]::Floor($nextPixel / $width)
            $nextOwner = if ($nextX -ge 41 -and $nextX -le 86) { 2 }
                elseif ($nextY -le 85) { 0 } else { 1 }
            $next = if ($nextOwner -eq $layer -and
                $pixels[$nextX,$nextY] -ne $clean[$nextX,$nextY]) {
                $pixels[$nextX,$nextY]
            } else { 255 }
            if ($next -ne $value) { break }
            $length++
        }
        [void]$encoded.Append($value.ToString("x2"))
        [void]$encoded.Append($length.ToString("x2"))
        $pixel += $length
    }
    return $encoded.ToString()
}

function Save-Frame([int[,]]$pixels, [string]$path) {
    $frameBitmap = [System.Drawing.Bitmap]::new(128, 128)
    try {
        for ($y = 0; $y -lt 128; $y++) {
            for ($x = 0; $x -lt 128; $x++) {
                $frameBitmap.SetPixel($x, $y, $palette[$pixels[$x,$y]])
            }
        }
        $frameBitmap.Save($path, [System.Drawing.Imaging.ImageFormat]::Png)
    }
    finally {
        $frameBitmap.Dispose()
    }
}

$frames = @()
$changedCounts = @()
for ($frame = 0; $frame -lt 6; $frame++) {
    $pixels = New-MicroFrame $frame
    $frames += ,$pixels
    $changed = 0
    for ($y = 0; $y -lt 128; $y++) {
        for ($x = 0; $x -lt 128; $x++) {
            if ($pixels[$x,$y] -ne $base[$x,$y]) { $changed++ }
        }
    }
    $changedCounts += $changed
    Save-Frame $pixels (Join-Path $frameRoot ("source_{0:d2}.png" -f $frame))
}

for ($i = 0; $i -lt $frames.Count; $i++) {
    Save-Frame $frames[$i] (Join-Path $frameRoot ("preview_{0:d2}.png" -f $i))
}

$animated = [bool[,]]::new(128, 128)
foreach ($pixels in $frames) {
    for ($y = 47; $y -le 112; $y++) {
        for ($x = 0; $x -lt 128; $x++) {
            if ($pixels[$x,$y] -ne $base[$x,$y]) { $animated[$x,$y] = $true }
        }
    }
}
$clean = Copy-Pixels $base
for ($y = 47; $y -le 112; $y++) {
    for ($x = 0; $x -lt 128; $x++) {
        if (-not $animated[$x,$y]) { continue }
        $replacement = $base[$x,[Math]::Max(47,$y - 1)]
        for ($distance = 1; $distance -le 4; $distance++) {
            $candidate = $x - $distance
            if ($candidate -ge 0 -and -not $animated[$candidate,$y]) {
                $replacement = $base[$candidate,$y]
                break
            }
        }
        $clean[$x,$y] = $replacement
    }
}
$erasePatch = Convert-DeltaToRle $clean
$layerSpecs = @(
    @{ X=0; Y=69; W=128; H=17 },
    @{ X=0; Y=86; W=128; H=17 },
    @{ X=41; Y=47; W=46; H=66 }
)
$layerFrames = @()
for ($layer = 0; $layer -lt $layerSpecs.Count; $layer++) {
    $spec = $layerSpecs[$layer]
    $encodedFrames = @()
    foreach ($pixels in $frames) {
        $encodedFrames += Convert-LayerToRle $pixels $clean $layer `
            $spec.X $spec.Y $spec.W $spec.H
    }
    $layerFrames += ,$encodedFrames
}

$dataMatch = [regex]::Match($staticText, 'data=\{[\s\S]*?\n\}')
$prefix = $staticText.Substring(0, $dataMatch.Index + $dataMatch.Length)
$prefix = $prefix.Replace(
    '-- generated palette wallpaper: night-64',
    '-- moonlit tide: three independent Palette64 animation layers')
$prefix = $prefix.Replace(
    '-- pixeltoy: exact palette64  other PICO-8 environments: 16-colour fallback',
    '-- pixeltoy: layered palette64 animation  other PICO-8 environments: static fallback')
$prefix = $prefix.Replace(
    'has_p64=type(p64clear)=="function" and type(p64pal)=="function"',
    'has_p64=type(p64clear)=="function" and type(p64pal)=="function"' +
    "`nhas_patch=has_p64 and type(p64patch)==`"function`"" +
    "`nhas_anim=has_patch and type(p64anim_set)==`"function`"" +
    " and type(p64anim_clear)==`"function`"")

$lua = [System.Collections.Generic.List[string]]::new()
$lua.Add($prefix.TrimEnd())
$lua.Add("")
function Add-StringChunks($list, [string]$encoded, [string]$indent) {
    for ($offset = 0; $offset -lt $encoded.Length; $offset += 128) {
        $length = [Math]::Min(128, $encoded.Length - $offset)
        $comma = if ($offset + $length -lt $encoded.Length) { "," } else { "" }
        $list.Add($indent + '"' + $encoded.Substring($offset,$length) + '"' + $comma)
    }
}
$lua.Add("erase_data={")
Add-StringChunks $lua $erasePatch " "
$lua.Add("}")
$lua.Add("layers={")
for ($layer = 0; $layer -lt $layerSpecs.Count; $layer++) {
    $spec = $layerSpecs[$layer]
    $lua.Add(" {x=$($spec.X),y=$($spec.Y),w=$($spec.W),h=$($spec.H),frames={")
    for ($frame = 0; $frame -lt 6; $frame++) {
        $lua.Add("  {")
        Add-StringChunks $lua $layerFrames[$layer][$frame] "   "
        $comma = if ($frame -lt 5) { "," } else { "" }
        $lua.Add("  }$comma")
    }
    $comma = if ($layer -lt 2) { "," } else { "" }
    $lua.Add(" }}$comma")
}
$lua.Add("}")
$lua.Add("frames={}")
$lua.Add("")
$lua.Add("function _init()")
$lua.Add(" p64clear()")
$lua.Add(" if has_p64 then")
$lua.Add("  for i=1,#palette do")
$lua.Add("   local c=palette[i]")
$lua.Add("   p64pal(i-1,c[1],c[2],c[3])")
$lua.Add("  end")
$lua.Add(" end")
$lua.Add(" if has_patch then")
$lua.Add("  packed=`"`"")
$lua.Add("  for s in all(data) do packed..=s end")
$lua.Add("  patches={}")
$lua.Add("  for frame in all(frames) do")
$lua.Add("   local patch=`"`"")
$lua.Add("   for s in all(frame) do patch..=s end")
$lua.Add("   add(patches,patch)")
$lua.Add("  end")
$lua.Add("  p64patch(0,0,128,128,packed)")
$lua.Add("  if has_anim then")
$lua.Add("   local erase=`"`"")
$lua.Add("   for s in all(erase_data) do erase..=s end")
$lua.Add("   p64patch(0,47,128,66,erase)")
$lua.Add("   for layer in all(layers) do")
$lua.Add("    for i=1,#layer.frames do")
$lua.Add("     local layer_frame=`"`"")
$lua.Add("     for s in all(layer.frames[i]) do layer_frame..=s end")
$lua.Add("     layer.frames[i]=layer_frame")
$lua.Add("    end")
$lua.Add("   end")
$lua.Add("  end")
$lua.Add(" else")
$lua.Add("  local x=0 local y=0")
$lua.Add("  for s in all(data) do")
$lua.Add("   for i=1,#s,4 do")
$lua.Add('    local c=tonum("0x"..sub(s,i,i+1))')
$lua.Add('    local n=tonum("0x"..sub(s,i+2,i+3))')
$lua.Add("    p64line(x,y,x+n-1,y,c)")
$lua.Add("    x+=n")
$lua.Add("    if x>=128 then x=0 y+=1 end")
$lua.Add("   end")
$lua.Add("  end")
$lua.Add(" end")
$lua.Add(" anim_t=0")
$lua.Add(" last_frame=0")
$lua.Add("end")
$lua.Add("")
$lua.Add("function _update60()")
$lua.Add(" if has_anim then anim_t+=1 end")
$lua.Add("end")
$lua.Add("")
$lua.Add("function _draw()")
$lua.Add(" if not has_anim then return end")
$lua.Add(" local frame=1+(flr(anim_t/10)%6)")
$lua.Add(" if frame==last_frame then return end")
$lua.Add(" last_frame=frame")
$lua.Add(" for slot=0,2 do")
$lua.Add("  local layer=layers[slot+1]")
$lua.Add("  p64anim_set(slot,layer.x,layer.y,layer.w,layer.h,layer.frames[frame])")
$lua.Add(" end")
$lua.Add("end")
$lua.Add("")
$lua.Add("__gfx__")
$lua.Add("0" * 128)

[System.IO.File]::WriteAllText(
    $OutputCartridge, ($lua -join "`n") + "`n",
    [System.Text.Encoding]::ASCII)

[pscustomobject]@{
    Output = $OutputCartridge
    FrameChanges = ($changedCounts -join ",")
    LayerBytes = (($layerFrames | ForEach-Object {
        $_ | ForEach-Object Length }) | Measure-Object -Sum).Sum
    CartridgeBytes = (Get-Item -LiteralPath $OutputCartridge).Length
} | Format-List
