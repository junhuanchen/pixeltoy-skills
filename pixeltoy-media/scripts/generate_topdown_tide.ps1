param(
    [string]$OutputCartridge = "pico-8/palette-wallpapers/topdown_tide_64_dynamic.p8",
    [string]$FrameDirectory = "docs/pico8-128-palette-comparison/topdown-tide-frames"
)

$ErrorActionPreference = "Stop"
Add-Type -AssemblyName System.Drawing
New-Item -ItemType Directory -Path $FrameDirectory -Force | Out-Null
$frameRoot = (Resolve-Path -LiteralPath $FrameDirectory).Path

$palette = @(
    @(3,18,48), @(4,31,70), @(5,48,92), @(5,68,116),
    @(4,91,139), @(3,117,158), @(8,145,174), @(25,174,190),
    @(73,202,205), @(132,225,218), @(195,243,232), @(247,255,246),
    @(91,143,151), @(121,164,163), @(159,190,177), @(198,211,186),
    @(122,91,77), @(157,116,91), @(190,145,105), @(218,174,121),
    @(238,198,143), @(248,219,169), @(255,235,196), @(255,245,218),
    @(68,80,91), @(86,100,105), @(112,124,119), @(146,143,124),
    @(39,104,119), @(54,132,141), @(101,184,176), @(229,239,219)
)

function New-Pixels([int]$width, [int]$height, [int]$fill = 255) {
    $pixels = [int[,]]::new($width, $height)
    if ($fill -ne 0) {
        for ($y = 0; $y -lt $height; $y++) {
            for ($x = 0; $x -lt $width; $x++) { $pixels[$x,$y] = $fill }
        }
    }
    return ,$pixels
}

function Convert-ToRle([int[,]]$pixels, [int]$width, [int]$height,
                       [bool]$preserveRows = $false) {
    $encoded = [System.Text.StringBuilder]::new()
    $size = $width * $height
    $pixel = 0
    while ($pixel -lt $size) {
        $x = $pixel % $width
        $y = [Math]::Floor($pixel / $width)
        $value = $pixels[$x,$y]
        $length = 1
        while ($pixel + $length -lt $size -and $length -lt 255 -and
               (-not $preserveRows -or $length -lt $width - $x)) {
            $next = $pixel + $length
            if ($pixels[($next % $width),([Math]::Floor($next / $width))] -ne $value) {
                break
            }
            $length++
        }
        [void]$encoded.Append($value.ToString("x2"))
        [void]$encoded.Append($length.ToString("x2"))
        $pixel += $length
    }
    return $encoded.ToString()
}

function Save-Frame([int[,]]$pixels, [string]$path) {
    $bitmap = [System.Drawing.Bitmap]::new(128,128)
    try {
        for ($y=0; $y -lt 128; $y++) {
            for ($x=0; $x -lt 128; $x++) {
                $c = $palette[$pixels[$x,$y]]
                $bitmap.SetPixel($x,$y,[System.Drawing.Color]::FromArgb($c[0],$c[1],$c[2]))
            }
        }
        $bitmap.Save($path,[System.Drawing.Imaging.ImageFormat]::Png)
    } finally { $bitmap.Dispose() }
}

function Composite([int[,]]$target, [int[,]]$layer, [int]$x0, [int]$y0,
                   [int]$width, [int]$height) {
    for ($y=0; $y -lt $height; $y++) {
        for ($x=0; $x -lt $width; $x++) {
            $color=$layer[$x,$y]
            if ($color -ne 255) {
                $screenX=$x0+$x; $screenY=$y0+$y
                if ($screenX -ge 0 -and $screenX -lt 128 -and
                    $screenY -ge 0 -and $screenY -lt 128) {
                    $target[$screenX,$screenY]=$color
                }
            }
        }
    }
}

$base = New-Pixels 128 128
for ($y=0; $y -lt 128; $y++) {
    for ($x=0; $x -lt 128; $x++) {
        $shore=48+[Math]::Round($x*0.22)+[Math]::Round(4*[Math]::Sin($x/16.0))
        $distance=$y-$shore
        if ($distance -lt -22) {
            $color=2+[Math]::Min(3,[Math]::Floor(($y+8)/13))
        } elseif ($distance -lt 0) {
            $color=6+[Math]::Min(3,[Math]::Floor(($distance+22)/7))
        } elseif ($distance -lt 13) {
            $color=13+[Math]::Min(2,[Math]::Floor($distance/5))
        } else {
            $color=20+[Math]::Min(3,[Math]::Floor(($distance-13)/16))
        }
        $base[$x,$y]=$color
    }
}
# Broad, directional water strokes follow the shoreline tangent instead of
# distributing uniform noise over the sea.
for ($y=5;$y -lt 67;$y+=6) {
    for ($x=(($y*5)%17);$x -lt 122;$x+=22) {
        $length=7+(($x+$y)%11)
        for ($i=0;$i -lt $length -and $x+$i -lt 128;$i++) {
            $strokeY=$y+[Math]::Round($i*0.18)
            $shore=48+[Math]::Round(($x+$i)*0.22)+[Math]::Round(4*[Math]::Sin(($x+$i)/16.0))
            if ($strokeY -lt $shore-3) {
                $base[($x+$i),$strokeY]=[Math]::Min(9,$base[($x+$i),$strokeY]+1)
            }
        }
    }
}
for ($y=75; $y -lt 126; $y+=6) {
    for ($x=(($y*7)%19); $x -lt 126; $x+=21) {
        $shore=48+[Math]::Round($x*0.22)+[Math]::Round(4*[Math]::Sin($x/16.0))
        if ($y -gt $shore+8) {
            $length=2+(($x+$y)%5)
            for ($i=0;$i -lt $length -and $x+$i -lt 128;$i++) {
                $base[($x+$i),$y]=if (($y/6)%2 -eq 0) { 19 } else { 22 }
            }
        }
    }
}
# Coral shell with highlight, body, underside, and cast shadow.
for ($y=100;$y -le 111;$y++) {
    for ($x=91;$x -le 104;$x++) {
        $dx=$x-98; $dy=$y-105
        if ($dx*$dx+$dy*$dy -le 38) { $base[$x,$y]=17 }
    }
}
for ($x=93;$x -le 102;$x+=3) { for ($y=99;$y -le 107;$y++) { $base[$x,$y]=18 } }
for ($x=94;$x -le 101;$x++) { $base[$x,100]=21 }
for ($x=96;$x -le 105;$x++) { $base[$x,112]=16 }

$specs=@(
    @{Name="wet"; X=0; Y=47; W=128; H=61},
    @{Name="wave"; X=0; Y=34; W=128; H=68},
    @{Name="foam"; X=0; Y=38; W=128; H=71}
)
$progress=@(0,2,4,6,9,12,15,14,11,8,4,1)
$allLayers=@()
$previewFrames=@()
for ($slot=0; $slot -lt 3; $slot++) { $allLayers += ,@() }

for ($frame=0; $frame -lt 12; $frame++) {
    $advance=$progress[$frame]
    # Build one smoothed tide boundary for every animated layer.  Keeping the
    # geometry shared prevents the wash, breaker, and foam from opening gaps.
    $shoreLine=[int[]]::new(128)
    $crestLine=[int[]]::new(128)
    $foamEndLine=[int[]]::new(128)
    for ($x=0; $x -lt 128; $x++) {
        $variation=[Math]::Round(3*[Math]::Sin($x/34.0+$frame*0.35)+
            1.5*[Math]::Sin($x/57.0-$frame*0.2))
        $localAdvance=[Math]::Max(0,[Math]::Min(20,$advance+$variation))
        $shoreLine[$x]=48+[Math]::Round($x*0.22)+[Math]::Round(4*[Math]::Sin($x/16.0))
        $crestLine[$x]=$shoreLine[$x]+$localAdvance-3+
            [Math]::Round(2*[Math]::Sin($x/31.0+$frame*0.4))
    }
    # Weighted smoothing also limits adjacent-column steps to a single pixel.
    for ($pass=0; $pass -lt 2; $pass++) {
        $smoothed=[int[]]$crestLine.Clone()
        for ($x=1; $x -lt 127; $x++) {
            $smoothed[$x]=[Math]::Round(($crestLine[$x-1]+2*$crestLine[$x]+$crestLine[$x+1])/4.0)
        }
        for ($x=1; $x -lt 128; $x++) {
            $smoothed[$x]=[Math]::Max($smoothed[$x-1]-1,[Math]::Min($smoothed[$x-1]+1,$smoothed[$x]))
        }
        $crestLine=$smoothed
    }
    for ($x=0; $x -lt 128; $x++) {
        $foamDepth=17+[Math]::Round(2*[Math]::Sin($x/46.0+$frame*0.2))
        $foamEndLine[$x]=$crestLine[$x]+$foamDepth
    }

    $wet=New-Pixels 128 61 255
    for ($x=0; $x -lt 128; $x++) {
        $washStart=[Math]::Min($shoreLine[$x],$crestLine[$x]-2)
        $washEnd=$foamEndLine[$x]+5
        for ($screenY=$washStart;$screenY -le $washEnd -and $screenY -lt 108;$screenY++) {
            $localY=$screenY-47
            if ($localY -lt 0 -or $localY -ge 61) { continue }
            $distance=$screenY-$foamEndLine[$x]
            if ($distance -le 0) { $wet[$x,$localY]=9 }
            elseif ($distance -le 2) { $wet[$x,$localY]=14 }
            elseif ($distance -le 4) { $wet[$x,$localY]=15 }
            else { $wet[$x,$localY]=20 }
        }
    }

    $wave=New-Pixels 128 68 255
    for ($x=0; $x -lt 128; $x++) {
        $thickness=7+[Math]::Round(2*[Math]::Sin($x/43.0-$frame*0.25))
        for ($depth=-2; $depth -le $thickness; $depth++) {
            $localY=$crestLine[$x]-$depth-34
            if ($localY -ge 0 -and $localY -lt 68) {
                $wave[$x,$localY]=if ($depth -le 0) { 10 } elseif ($depth -le 3) { 9 } elseif ($depth -le 5) { 8 } else { 29 }
            }
        }
        # A thinner, slower front remains behind the breaking wave.
        $far=$shoreLine[$x]-24+($frame%4)+[Math]::Round(2*[Math]::Sin($x/39.0-$frame*0.3))
        for ($depth=0;$depth -le 1;$depth++) {
            $localY=$far-$depth-34
            if ($localY -ge 0 -and $localY -lt 68) { $wave[$x,$localY]=if ($depth -eq 0) { 8 } else { 7 } }
        }
    }

    $foam=New-Pixels 128 71 255
    for ($x=0; $x -lt 128; $x++) {
        $foamDepth=$foamEndLine[$x]-$crestLine[$x]
        for ($distance=0;$distance -le $foamDepth;$distance++) {
            $localY=$crestLine[$x]+$distance-38
            if ($localY -lt 0 -or $localY -ge 71) { continue }
            $foam[$x,$localY]=if ($distance -le 3) { 11 } elseif ($distance -le 11) { 10 } else { 9 }
        }
    }

    $layers=@($wet,$wave,$foam)
    for ($slot=0; $slot -lt 3; $slot++) {
        $spec=$specs[$slot]
        $allLayers[$slot] += Convert-ToRle $layers[$slot] $spec.W $spec.H
    }

    $preview=New-Pixels 128 128
    [Array]::Copy($base,$preview,$base.Length)
    for ($slot=0; $slot -lt 3; $slot++) {
        $spec=$specs[$slot]
        Composite $preview $layers[$slot] $spec.X $spec.Y $spec.W $spec.H
    }
    Save-Frame $preview (Join-Path $frameRoot ("frame_{0:d2}.png" -f $frame))
    $previewFrames += ,$preview
}

for ($stage=0; $stage -lt 12; $stage++) {
    Save-Frame $previewFrames[$stage] `
        (Join-Path $frameRoot ("preview_{0:d2}.png" -f $stage))
}

function Add-Chunks($list,[string]$encoded,[string]$indent) {
    for ($offset=0; $offset -lt $encoded.Length; $offset+=192) {
        $length=[Math]::Min(192,$encoded.Length-$offset)
        $comma=if ($offset+$length -lt $encoded.Length) {","} else {""}
        $list.Add($indent+'"'+$encoded.Substring($offset,$length)+'"'+$comma)
    }
}

$baseRle=Convert-ToRle $base 128 128 $true
$lua=[System.Collections.Generic.List[string]]::new()
$lua.Add('pico-8 cartridge // http://www.pico-8.com')
$lua.Add('version 42')
$lua.Add('__lua__')
$lua.Add('-- top-down tide: three continuous palette64 surf layers')
$lua.Add('has_p64=type(p64clear)=="function" and type(p64pal)=="function"')
$lua.Add('has_patch=has_p64 and type(p64patch)=="function"')
$lua.Add('has_anim=has_patch and type(p64anim_set)=="function" and type(p64anim_clear)=="function"')
$lua.Add('fallback={1,1,1,1,12,12,12,6,6,6,7,7,13,13,13,6,5,5,4,4,15,15,15,7,5,5,6,13,3,3,6,7}')
$lua.Add('palette={')
foreach ($c in $palette) { $lua.Add(" {$($c[0]),$($c[1]),$($c[2])},") }
$lua.Add('}')
$lua.Add('if not has_p64 then')
$lua.Add(' function p64clear() cls(0) end')
$lua.Add(' function p64pal() end')
$lua.Add(' function p64line(x0,y0,x1,y1,c) line(x0,y0,x1,y1,fallback[c+1]) end')
$lua.Add('end')
$lua.Add('base_data={')
Add-Chunks $lua $baseRle ' '
$lua.Add('}')
$lua.Add('layers={')
for ($slot=0; $slot -lt 3; $slot++) {
    $s=$specs[$slot]
    $lua.Add(" {x=$($s.X),y=$($s.Y),w=$($s.W),h=$($s.H),frames={")
    for ($frame=0; $frame -lt $allLayers[$slot].Count; $frame++) {
        $lua.Add('  {')
        Add-Chunks $lua $allLayers[$slot][$frame] '   '
        $lua.Add($(if ($frame -lt $allLayers[$slot].Count-1) {'  },'} else {'  }'}))
    }
    $lua.Add($(if ($slot -lt 2) {' }},'} else {' }}'}))
}
$lua.Add('}')
$lua.Add('function join(parts) local s="" for p in all(parts) do s..=p end return s end')
$lua.Add('function _init()')
$lua.Add(' p64clear()')
$lua.Add(' if has_p64 then for i=1,#palette do local c=palette[i] p64pal(i-1,c[1],c[2],c[3]) end end')
$lua.Add(' if has_patch then p64patch(0,0,128,128,join(base_data))')
$lua.Add('  if has_anim then for l in all(layers) do for i=1,#l.frames do l.frames[i]=join(l.frames[i]) end end end')
$lua.Add(' else local x=0 local y=0 for s in all(base_data) do for i=1,#s,4 do local c=tonum("0x"..sub(s,i,i+1)) local n=tonum("0x"..sub(s,i+2,i+3)) p64line(x,y,x+n-1,y,c) x+=n if x>=128 then x=0 y+=1 end end end end')
$lua.Add(' t=0 last=0')
$lua.Add('end')
$lua.Add('function _update60() if has_anim then t+=1 end end')
$lua.Add('function _draw()')
$lua.Add(' if not has_anim then return end')
$lua.Add(' local stage=1+(flr(t/6)%12) local frame=stage')
$lua.Add(' if stage==last then return end last=stage')
$lua.Add(' for slot=0,2 do local l=layers[slot+1] p64anim_set(slot,l.x,l.y,l.w,l.h,l.frames[frame]) end')
$lua.Add('end')
$lua.Add('__gfx__')
$lua.Add('0'*128)
[System.IO.File]::WriteAllText($OutputCartridge,($lua -join "`n")+"`n",[System.Text.Encoding]::ASCII)

[pscustomobject]@{
    Output=$OutputCartridge
    BaseBytes=$baseRle.Length
    LayerBytes=(($allLayers | ForEach-Object { $_ | ForEach-Object Length }) | Measure-Object -Sum).Sum
    LayerBreakdown=(($allLayers | ForEach-Object {
        (($_ | ForEach-Object Length) | Measure-Object -Sum).Sum
    }) -join ',')
    CartridgeBytes=(Get-Item -LiteralPath $OutputCartridge).Length
} | Format-List
