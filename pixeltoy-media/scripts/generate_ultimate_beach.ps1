param(
    [string]$OutputCartridge = "pico-8/palette-wallpapers/ultimate_beach_64_dynamic.p8",
    [string]$FrameDirectory = "docs/pico8-128-palette-comparison/ultimate-beach-frames"
)

$ErrorActionPreference="Stop"
Add-Type -AssemblyName System.Drawing
New-Item -ItemType Directory -Path $FrameDirectory -Force | Out-Null
$frameRoot=(Resolve-Path -LiteralPath $FrameDirectory).Path

$palette=@(
 @(3,18,48),@(4,31,70),@(5,48,92),@(5,68,116),
 @(4,91,139),@(3,117,158),@(8,145,174),@(25,174,190),
 @(73,202,205),@(132,225,218),@(195,243,232),@(247,255,246),
 @(91,143,151),@(121,164,163),@(159,190,177),@(198,211,186),
 @(92,55,48),@(135,73,54),@(183,101,65),@(220,145,86),
 @(238,184,119),@(248,211,154),@(255,231,190),@(255,244,218),
 @(49,55,67),@(75,73,78),@(106,94,88),@(145,119,101),
 @(27,102,119),@(42,137,148),@(91,187,179),@(226,241,224),
 @(104,35,37),@(158,48,42),@(207,72,49),@(239,119,65),
 @(255,174,99),@(75,34,31),@(119,66,45),@(180,113,66),
 @(232,167,105),@(255,213,153),@(32,74,88),@(65,124,132),
 @(121,179,169),@(183,222,199),@(245,249,224),@(255,255,248),
 @(18,42,72),@(28,64,101),@(43,91,127),@(63,122,150),
 @(90,156,169),@(137,194,189),@(195,225,207),@(236,244,222),
 @(73,47,48),@(110,70,57),@(155,104,72),@(203,151,99),
 @(236,195,139),@(250,222,175),@(255,239,209),@(255,249,233)
)

function New-Pixels([int]$w,[int]$h,[int]$fill=255) {
    $p=[int[,]]::new($w,$h)
    for ($y=0;$y -lt $h;$y++) { for ($x=0;$x -lt $w;$x++) { $p[$x,$y]=$fill } }
    return ,$p
}
function To-Rle([int[,]]$p,[int]$w,[int]$h,[bool]$rows=$false) {
    $s=[Text.StringBuilder]::new(); $i=0; $size=$w*$h
    while ($i -lt $size) {
        $x=$i%$w; $y=[Math]::Floor($i/$w); $v=$p[$x,$y]; $n=1
        while ($i+$n -lt $size -and $n -lt 255 -and (-not $rows -or $n -lt $w-$x)) {
            $j=$i+$n
            if ($p[($j%$w),[Math]::Floor($j/$w)] -ne $v) { break }
            $n++
        }
        [void]$s.Append($v.ToString('x2')); [void]$s.Append($n.ToString('x2')); $i+=$n
    }
    $s.ToString()
}
function To-DeltaRle([int[,]]$previous,[int[,]]$current,[int]$w,[int]$h) {
    $s=[Text.StringBuilder]::new(); $i=0; $size=$w*$h
    while ($i -lt $size) {
        $x=$i%$w; $y=[Math]::Floor($i/$w)
        $now=$current[$x,$y]; $before=$previous[$x,$y]
        if ($now -eq $before) { $i++; continue }
        $command=if ($now -eq 255) { 254 } else { $now }
        $n=1
        while ($i+$n -lt $size -and $n -lt 255) {
            $j=$i+$n; $jx=$j%$w; $jy=[Math]::Floor($j/$w)
            $nextNow=$current[$jx,$jy]; $nextBefore=$previous[$jx,$jy]
            if ($nextNow -eq $nextBefore) { break }
            $nextCommand=if ($nextNow -eq 255) { 254 } else { $nextNow }
            if ($nextCommand -ne $command) { break }
            $n++
        }
        [void]$s.Append($i.ToString('x4')); [void]$s.Append($command.ToString('x2'))
        [void]$s.Append($n.ToString('x2')); $i+=$n
    }
    $s.ToString()
}
function Composite([int[,]]$dst,[int[,]]$src,[int]$x0,[int]$y0,[int]$w,[int]$h) {
    for ($y=0;$y -lt $h;$y++) { for ($x=0;$x -lt $w;$x++) {
        $c=$src[$x,$y]
        if ($c -ne 255) { $dst[($x0+$x),($y0+$y)]=$c }
    }}
}
function Save-Frame([int[,]]$p,[string]$path) {
    $b=[Drawing.Bitmap]::new(128,128)
    try {
        for ($y=0;$y -lt 128;$y++) { for ($x=0;$x -lt 128;$x++) {
            $c=$palette[$p[$x,$y]]
            $b.SetPixel($x,$y,[Drawing.Color]::FromArgb($c[0],$c[1],$c[2]))
        }}
        $b.Save($path,[Drawing.Imaging.ImageFormat]::Png)
    } finally { $b.Dispose() }
}
function Put([int[,]]$p,[int]$x,[int]$y,[int]$c) {
    if ($x -ge 0 -and $x -lt $p.GetLength(0) -and $y -ge 0 -and $y -lt $p.GetLength(1)) { $p[$x,$y]=$c }
}
function Add-Chunks($list,[string]$s,[string]$indent) {
    for ($i=0;$i -lt $s.Length;$i+=192) {
        $n=[Math]::Min(192,$s.Length-$i); $comma=if ($i+$n -lt $s.Length) {','} else {''}
        $list.Add($indent+'"'+$s.Substring($i,$n)+'"'+$comma)
    }
}
function FullRle-Bytes([string]$encoded) {
    $bytes=[Collections.Generic.List[byte]]::new()
    for ($i=0;$i+3 -lt $encoded.Length;$i+=4) {
        $bytes.Add([Convert]::ToByte($encoded.Substring($i,2),16))
        $bytes.Add([Convert]::ToByte($encoded.Substring($i+2,2),16))
    }
    $bytes.ToArray()
}
function DeltaRle-Bytes([string]$encoded) {
    $bytes=[Collections.Generic.List[byte]]::new()
    for ($i=0;$i+7 -lt $encoded.Length;$i+=8) {
        $offset=[Convert]::ToUInt16($encoded.Substring($i,4),16)
        $bytes.Add([byte]($offset -band 255)); $bytes.Add([byte]($offset -shr 8))
        $bytes.Add([Convert]::ToByte($encoded.Substring($i+4,2),16))
        $bytes.Add([Convert]::ToByte($encoded.Substring($i+6,2),16))
    }
    $bytes.ToArray()
}
function Add-RomBytes($rom,[byte[]]$bytes) {
    $entry=@{Address=$rom.Count; Length=$bytes.Length}
    foreach ($value in $bytes) { $rom.Add($value) }
    $entry
}

function Shore([int]$x) { 46+[Math]::Round($x*.20)+[Math]::Round(3*[Math]::Sin(($x+8)/17.0)) }

$base=New-Pixels 128 128 0
for ($y=0;$y -lt 128;$y++) { for ($x=0;$x -lt 128;$x++) {
    $d=$y-(Shore $x)
    if ($d -lt -28) { $base[$x,$y]=1+[Math]::Min(3,[Math]::Floor(($y+4)/12)) }
    elseif ($d -lt -12) { $base[$x,$y]=4+[Math]::Min(3,[Math]::Floor(($d+28)/5)) }
    elseif ($d -lt 0) { $base[$x,$y]=7+[Math]::Min(2,[Math]::Floor(($d+12)/4)) }
    elseif ($d -lt 10) { $base[$x,$y]=13+[Math]::Min(2,[Math]::Floor($d/4)) }
    else { $base[$x,$y]=20+[Math]::Min(3,[Math]::Floor(($d-10)/22)) }
}}
# Water texture: short strokes grow brighter and wider toward shore.
for ($y=6;$y -lt 61;$y+=5) {
    for ($x=(($y*7)%19);$x -lt 126;$x+=17) {
        $shore=Shore $x
        if ($y -lt $shore-2) {
            $len=3+[Math]::Floor(($y+8)/18)+(($x+$y)%5)
            $c=[Math]::Min(9,$base[$x,$y]+1)
            for ($i=0;$i -lt $len -and $x+$i -lt 128;$i++) { Put $base ($x+$i) ($y+[Math]::Floor($i/7)) $c }
        }
    }
}
# Layered sand grain, tiny pits, and damp glints.
for ($y=72;$y -lt 126;$y+=5) {
    for ($x=(($y*11)%23);$x -lt 126;$x+=19) {
        if ($y -gt (Shore $x)+8) {
            $c=if ((($x+$y)/5)%3 -eq 0) { 19 } else { 22 }
            for ($i=0;$i -lt 2+(($x+$y)%4);$i++) { Put $base ($x+$i) $y $c }
        }
    }
}
# Complete scallop shell at lower-left: shadow, fan body, ribs, lip.
for ($x=18;$x -le 34;$x++) { Put $base $x 111 16 }
for ($y=96;$y -le 108;$y++) { for ($x=18;$x -le 34;$x++) {
    $dx=($x-26)/9.0; $dy=($y-106)/11.0
    if ($dx*$dx+$dy*$dy -le 1) { $base[$x,$y]=39+[Math]::Min(2,[Math]::Floor(($y-96)/5)) }
}}
for ($x=20;$x -le 32;$x+=3) { for ($y=99;$y -le 107;$y++) { Put $base $x $y 36 } }
for ($x=20;$x -le 32;$x++) { Put $base $x 107 38 }
Put $base 23 98 41; Put $base 26 97 41

$specs=@(
 @{Name='far';X=0;Y=15;W=128;H=47},
 @{Name='wash';X=0;Y=38;W=128;H=70},
 @{Name='surf';X=0;Y=32;W=128;H=76},
 @{Name='crab';X=65;Y=78;W=61;H=45},
 @{Name='shell';X=14;Y=91;W=25;H=24}
)
$frames=@(); for ($i=0;$i -lt $specs.Count;$i++) { $frames+=,@() }
$crestFrames=@(); $endFrames=@(); $primaryPreviews=@()
$previews=@()
$travel=@(0,2,6,11,17,20,19,16,11,7,3,1)
# Authored lobe positions and strengths break the parallel contour look.  The
# arrays loop with the tide rather than introducing non-repeatable randomness.
$lobeX1=@(18,22,27,34,42,51,61,70,61,47,33,23)
$lobeA1=@(1,2,3,5,7,8,7,6,5,3,2,1)
$lobeX2=@(101,96,90,84,78,72,68,74,82,90,97,102)
$lobeA2=@(2,3,4,6,5,7,8,6,4,3,2,2)

for ($f=0;$f -lt 12;$f++) {
    $shoreLine=[int[]]::new(128); $crest=[int[]]::new(128); $end=[int[]]::new(128)
    for ($x=0;$x -lt 128;$x++) {
        $shoreLine[$x]=Shore $x
        $bulge=2.2*[Math]::Sin($x/22.0+$f*.38)+1.1*[Math]::Sin($x/9.5-$f*.22)
        $bulge+=$lobeA1[$f]*[Math]::Exp(-[Math]::Pow(($x-$lobeX1[$f])/15.0,2))
        $bulge-=$lobeA2[$f]*.55*[Math]::Exp(-[Math]::Pow(($x-$lobeX2[$f])/18.0,2))
        $crest[$x]=$shoreLine[$x]+$travel[$f]-4+[Math]::Round($bulge)
    }
    for ($pass=0;$pass -lt 2;$pass++) {
        $q=[int[]]$crest.Clone()
        for ($x=1;$x -lt 127;$x++) { $q[$x]=[Math]::Round(($crest[$x-1]+2*$crest[$x]+$crest[$x+1])/4.0) }
        $crest=$q
    }
    for ($x=0;$x -lt 128;$x++) {
        $depthShape=2*[Math]::Sin($x/29.0+$f*.14)+
            2.5*[Math]::Exp(-[Math]::Pow(($x-$lobeX1[$f])/20.0,2))
        $end[$x]=$crest[$x]+13+[Math]::Round($depthShape)
    }
    $crestFrames+=,[int[]]$crest.Clone(); $endFrames+=,[int[]]$end.Clone()

    $far=New-Pixels 128 47
    for ($x=0;$x -lt 128;$x++) {
        $fy=$shoreLine[$x]-19+[Math]::Round(1.4*[Math]::Sin($x/19.0-$f*.60))
        for ($d=0;$d -lt 3;$d++) {
            $c=if ($d -eq 0) { 31 } elseif ($d -eq 1) { 8 } else { 7 }
            Put $far $x ($fy-$d-15) $c
        }
    }

    $wash=New-Pixels 128 70
    for ($x=0;$x -lt 128;$x++) {
        for ($y=[Math]::Min($shoreLine[$x],$crest[$x]-3);$y -le $end[$x]+7;$y++) {
            $d=$y-$end[$x]
            $c=if ($d -le 0) { 9 } elseif ($d -le 2) { 14 } elseif ($d -le 5) { 15 } else { 20 }
            Put $wash $x ($y-38) $c
        }
    }

    $surf=New-Pixels 128 76
    for ($x=0;$x -lt 128;$x++) {
        $back=7+[Math]::Round(2*[Math]::Sin($x/18.0-$f*.42))
        for ($d=1;$d -le $back;$d++) {
            $c=if ($d -le 2) { 44 } elseif ($d -le 4) { 8 } else { 29 }
            Put $surf $x ($crest[$x]-$d-32) $c
        }
        $foamDepth=$end[$x]-$crest[$x]
        for ($d=0;$d -le $foamDepth;$d++) {
            # Crown varies locally; the pale body stays connected underneath.
            $c=if ($d -le 2+(($x+$f)%7 -eq 0)) { 47 } elseif ($d -le 7) { 46 } elseif ($d -le 11) { 45 } else { 44 }
            Put $surf $x ($crest[$x]+$d-32) $c
        }
    }
    # A few coherent highlights and residual foam strokes add detail without
    # exploding the source-size limit like per-pixel noise does.
    for ($seed=0;$seed -lt 9;$seed++) {
        $x=4+(($seed*29+$f*5)%118); $age=($f+$seed*3)%12
        $y=$crest[$x]+4+(($seed+$f)%6)
        $len=2+(($seed+$age)%4)
        $strokeColor=if ($age -lt 7) { 47 } else { 45 }
        for ($i=0;$i -lt $len;$i++) { Put $surf ($x+$i) ($y-32) $strokeColor }
        if ($age -ge 7) {
            $ry=$end[$x]+2+($age-7)
            for ($i=0;$i -lt [Math]::Max(1,$len-2);$i++) { Put $surf ($x+$i) ($ry-32) 45 }
        }
    }

    $crab=New-Pixels 61 45
    # As the tide closes in, the crab scuttles down-right, then cautiously returns.
    $danger=[Math]::Max(0,$travel[$f]-8)
    $cx=35+[Math]::Round($danger*.65); $cy=20+[Math]::Round($danger*.42)
    if ($f -ge 8) { $cx+=($f%2); $cy+=($f%3 -eq 0) }
    $legPhase=$f%4
    # cast shadow
    for ($x=$cx-10;$x -le $cx+11;$x++) { Put $crab $x ($cy+10) 26 }
    # eight articulated legs
    for ($side=-1;$side -le 1;$side+=2) { for ($pair=0;$pair -lt 4;$pair++) {
        $sx=$cx+$side*(7+$pair); $sy=$cy+2+$pair*2
        $kick=if (($pair+$legPhase)%2 -eq 0) { 2 } else { 0 }
        Put $crab $sx $sy 33; Put $crab ($sx+$side) ($sy+1) 34
        Put $crab ($sx+$side*(2+$kick)) ($sy+2) 32
    }}
    # claws and arms
    for ($side=-1;$side -le 1;$side+=2) {
        Put $crab ($cx+$side*8) ($cy-2) 34; Put $crab ($cx+$side*10) ($cy-4) 35
        Put $crab ($cx+$side*11) ($cy-5) 36; Put $crab ($cx+$side*9) ($cy-6) 33
    }
    # oval shell with shaded underside and highlight
    for ($y=$cy-5;$y -le $cy+6;$y++) { for ($x=$cx-8;$x -le $cx+8;$x++) {
        $dx=($x-$cx)/8.5; $dy=($y-$cy)/6.0
        if ($dx*$dx+$dy*$dy -le 1) {
            $c=if ($y -gt $cy+3) { 32 } elseif ($x -lt $cx-3) { 33 } else { 34 }
            Put $crab $x $y $c
        }
    }}
    for ($x=$cx-4;$x -le $cx+4;$x++) { Put $crab $x ($cy-4) 35 }
    # eye stalks and eyes
    Put $crab ($cx-4) ($cy-7) 34; Put $crab ($cx+4) ($cy-7) 34
    Put $crab ($cx-4) ($cy-8) 0; Put $crab ($cx+4) ($cy-8) 0
    Put $crab ($cx-3) ($cy-2) 41

    $shell=New-Pixels 25 24
    # The shell stays anchored.  Its lip breathes by one pixel while a sparse,
    # deterministic glint travels across the ribs and loops cleanly.
    $open=if ($f -in @(3,4,5,9)) { 1 } else { 0 }
    for ($x=6;$x -le 18;$x++) { Put $shell $x (16+$open) 38 }
    if ($open -eq 1) { for ($x=8;$x -le 16;$x++) { Put $shell $x 16 16 } }
    $glintRib=6+(($f*5)%13)
    Put $shell $glintRib 8 41; Put $shell $glintRib 9 36
    if ($f -in @(2,7,10)) {
        $dropX=4+(($f*7)%17); $dropY=4+(($f*3)%5)
        Put $shell $dropX $dropY 47
        Put $shell ($dropX+1) $dropY 45
    }

    $layers=@($far,$wash,$surf,$crab,$shell)
    for ($slot=0;$slot -lt $layers.Count;$slot++) {
        $s=$specs[$slot]; $frames[$slot]+=,(To-Rle $layers[$slot] $s.W $s.H)
    }
    $preview=New-Pixels 128 128
    [Array]::Copy($base,$preview,$base.Length)
    for ($slot=0;$slot -lt $layers.Count;$slot++) { $s=$specs[$slot]; Composite $preview $layers[$slot] $s.X $s.Y $s.W $s.H }
    $primaryPreviews+=,$preview
}

$detailSpecs=@(
 @{Name='water';X=0;Y=0;W=128;H=80},
 @{Name='foam';X=0;Y=32;W=128;H=62},
 @{Name='actor';X=65;Y=78;W=61;H=45}
)
$detailPixels=@(); for ($slot=0;$slot -lt 3;$slot++) { $detailPixels+=,@() }
for ($step=0;$step -lt 24;$step++) {
    $key=[Math]::Floor($step/2); $crest=$crestFrames[$key]; $end=$endFrames[$key]
    $water=New-Pixels 128 80
    for ($seed=0;$seed -lt 9;$seed++) {
        $mx=3+(($seed*31+$step*4)%120); $my=7+(($seed*13+$step*2)%41)
        $mlen=2+(($seed+$step)%5); $mc=if (($seed+$step)%3 -eq 0) { 31 } else { 8 }
        for ($i=0;$i -lt $mlen;$i++) { Put $water ($mx+$i) $my $mc }
    }
    $foamDetail=New-Pixels 128 62
    for ($seed=0;$seed -lt 6;$seed++) {
        $mx=5+(($seed*43+$step*5)%117); $age=($step+$seed*7)%24
        $my=$end[$mx]+1+($age%6); $len=1+(($seed+$age)%5)
        $color=if ($age -lt 11) { 47 } elseif ($age -lt 18) { 46 } else { 45 }
        for ($i=0;$i -lt $len;$i++) { Put $foamDetail ($mx+$i) ($my-32) $color }
    }
    $actor=New-Pixels 61 45
    $danger=[Math]::Max(0,$travel[$key]-8)
    $cx=35+[Math]::Round($danger*.65); $cy=20+[Math]::Round($danger*.42)
    if ($key -ge 8) { $cx+=($key%2); $cy+=($key%3 -eq 0) }
    if (($step%12) -notin @(4,5)) {
        Put $actor ($cx-4) ($cy-8) 47; Put $actor ($cx+4) ($cy-8) 47
    }
    Put $actor ($cx-5+(($step/3)%3)) ($cy-4) 36
    if ($step%8 -eq 0) { Put $actor ($cx+10) ($cy-5) 41 }

    $details=@($water,$foamDetail,$actor)
    for ($slot=0;$slot -lt 3;$slot++) { $detailPixels[$slot]+=,$details[$slot] }
    $preview=New-Pixels 128 128; [Array]::Copy($primaryPreviews[$key],$preview,$preview.Length)
    for ($slot=0;$slot -lt 3;$slot++) { $s=$detailSpecs[$slot]; Composite $preview $details[$slot] $s.X $s.Y $s.W $s.H }
    Save-Frame $preview (Join-Path $frameRoot ('frame_{0:d2}.png' -f $step)); $previews+=,$preview
}

$detailFirst=@(); $detailDeltas=@()
for ($slot=0;$slot -lt 3;$slot++) {
    $s=$detailSpecs[$slot]; $detailFirst+=,(To-Rle $detailPixels[$slot][0] $s.W $s.H)
    $slotDeltas=@()
    for ($step=0;$step -lt 24;$step++) {
        $slotDeltas+=,(To-DeltaRle $detailPixels[$slot][(($step+23)%24)] $detailPixels[$slot][$step] $s.W $s.H)
    }
    $detailDeltas+=,$slotDeltas
}

# Standard PICO-8 GFX (8 KB) and MAP (4 KB) ROM hold the largest binary
# streams.  Music and SFX ROM remain untouched for the later audio extension.
$rom=[Collections.Generic.List[byte]]::new()
$romFrames=@{}; $romSlots=@(2,4)
foreach ($slot in $romSlots) {
    $entries=@()
    for ($f=0;$f -lt 12;$f++) {
        $entries+=,(Add-RomBytes $rom (FullRle-Bytes $frames[$slot][$f]))
    }
    $romFrames[$slot]=$entries
}
if ($rom.Count -gt 0x3000) {
    throw "Animation ROM uses $($rom.Count) bytes; GFX+MAP capacity is 12288."
}
while ($rom.Count -lt 0x3000) { $rom.Add(0) }

$baseRle=To-Rle $base 128 128 $true
$lua=[Collections.Generic.List[string]]::new()
$lua.Add('pico-8 cartridge // http://www.pico-8.com'); $lua.Add('version 42'); $lua.Add('__lua__')
$lua.Add('-- ultimate beach: palette64 layered surf and wave-avoiding crab')
$lua.Add('has_p64=type(p64clear)=="function" and type(p64pal)=="function"')
$lua.Add('has_patch=has_p64 and type(p64patch)=="function"')
$lua.Add('has_rom=type(p64anim_rom_set)=="function" and type(p64anim_rom_delta)=="function"')
$lua.Add('has_anim=has_patch and has_rom and type(p64anim_set)=="function" and type(p64anim_clear)=="function"')
$lua.Add('has_delta=has_anim and type(p64anim_delta)=="function"')
$lua.Add('fallback={1,1,1,1,12,12,12,6,6,6,7,7,13,13,13,6,5,5,4,4,15,15,15,7,5,5,6,13,3,3,6,7,8,8,8,9,9,5,4,4,15,15,3,3,6,7,7,7,1,1,1,12,12,6,7,7,5,5,4,15,15,7,7,7}')
$lua.Add('palette={'); foreach ($c in $palette) { $lua.Add(" {$($c[0]),$($c[1]),$($c[2])},") }; $lua.Add('}')
$lua.Add('if not has_p64 then function p64clear() cls(0) end function p64pal() end function p64line(x0,y0,x1,y1,c) line(x0,y0,x1,y1,fallback[c+1]) end end')
$lua.Add('base_data={'); Add-Chunks $lua $baseRle ' '; $lua.Add('}')
$lua.Add('layers={')
for ($slot=0;$slot -lt $specs.Count;$slot++) {
    $s=$specs[$slot]
    if ($romFrames.ContainsKey($slot)) {
        $lua.Add(" {x=$($s.X),y=$($s.Y),w=$($s.W),h=$($s.H),rom=true,frames={")
        for ($f=0;$f -lt 12;$f++) {
            $entry=$romFrames[$slot][$f]
            $lua.Add("  {a=$($entry.Address),n=$($entry.Length)}"+$(if ($f -lt 11) {','} else {''}))
        }
    } else {
        $lua.Add(" {x=$($s.X),y=$($s.Y),w=$($s.W),h=$($s.H),frames={")
        for ($f=0;$f -lt 12;$f++) { $lua.Add('  {'); Add-Chunks $lua $frames[$slot][$f] '   '; $lua.Add($(if ($f -lt 11) {'  },'} else {'  }'})) }
    }
    $lua.Add($(if ($slot -lt $specs.Count-1) {' }},'} else {' }}'}))
}
$lua.Add('}')
$lua.Add('details={')
for ($slot=0;$slot -lt 3;$slot++) {
    $s=$detailSpecs[$slot]
    $lua.Add(" {x=$($s.X),y=$($s.Y),w=$($s.W),h=$($s.H),first={")
    Add-Chunks $lua $detailFirst[$slot] '  '; $lua.Add(' },deltas={')
    for ($step=0;$step -lt 24;$step++) {
        $lua.Add('  {'); Add-Chunks $lua $detailDeltas[$slot][$step] '   '
        $lua.Add($(if ($step -lt 23) {'  },'} else {'  }'}))
    }
    $lua.Add($(if ($slot -lt 2) {' }},'} else {' }}'}))
}
$lua.Add('}')
$lua.Add('function join(p) local s="" for v in all(p) do s..=v end return s end')
$lua.Add('function fallback_crab() ovalfill(91,92,107,104,8) line(90,97,84,102,8) line(108,97,114,102,8) line(94,103,88,108,8) line(104,103,110,108,8) circfill(87,91,3,9) circfill(111,91,3,9) pset(95,91,0) pset(103,91,0) end')
$lua.Add('function _init() p64clear() if has_p64 then for i=1,#palette do local c=palette[i] p64pal(i-1,c[1],c[2],c[3]) end end if has_patch then p64patch(0,0,128,128,join(base_data)) if has_anim then for l in all(layers) do if not l.rom then for i=1,#l.frames do l.frames[i]=join(l.frames[i]) end end end if has_delta then for d in all(details) do d.first=join(d.first) for i=1,#d.deltas do d.deltas[i]=join(d.deltas[i]) end end end end else local x=0 local y=0 for s in all(base_data) do for i=1,#s,4 do local c=tonum("0x"..sub(s,i,i+1)) local n=tonum("0x"..sub(s,i+2,i+3)) p64line(x,y,x+n-1,y,c) x+=n if x>=128 then x=0 y+=1 end end end fallback_crab() end t=0 last=0 detail_last=0 end')
$lua.Add('function _update60() if has_anim then t+=1 end end')
$lua.Add('function _draw() if not has_anim then return end local frame=1+(flr(t/12)%12) local half=flr(t/6)%2 if frame!=last then last=frame for slot=0,4 do local l=layers[slot+1] if l.rom then local r=l.frames[frame] p64anim_rom_set(slot,l.x,l.y,l.w,l.h,r.a,r.n) else p64anim_set(slot,l.x,l.y,l.w,l.h,l.frames[frame]) end end end if has_delta then local df=1+(flr(t/6)%24) if detail_last==0 then for i=1,3 do local d=details[i] p64anim_set(i+4,d.x,d.y,d.w,d.h,d.first) end detail_last=1 end while detail_last!=df do detail_last=1+(detail_last%24) for i=1,3 do p64anim_delta(i+4,details[i].deltas[detail_last]) end end end if type(p64anim_move)=="function" then local c=layers[4] p64anim_move(3,c.x+half,c.y) end end')
$lua.Add('__gfx__')
$luaText=($lua -join "`n")+"`n"
$luaMarker=$luaText.IndexOf("__gfx__`n")
$luaBytes=[Text.Encoding]::ASCII.GetByteCount($luaText.Substring(0,$luaMarker))
if ($luaBytes -gt 60000) {
    throw "Generated Lua section is $luaBytes bytes; refusing to exceed the 60000-byte safety limit."
}
$cartText=[Text.StringBuilder]::new($luaText)
for ($row=0;$row -lt 128;$row++) {
    for ($column=0;$column -lt 64;$column++) {
        $value=$rom[$row*64+$column]
        [void]$cartText.Append(($value -band 15).ToString('x1'))
        [void]$cartText.Append(($value -shr 4).ToString('x1'))
    }
    [void]$cartText.Append("`n")
}
[void]$cartText.Append("__map__`n")
for ($row=0;$row -lt 32;$row++) {
    for ($column=0;$column -lt 128;$column++) {
        [void]$cartText.Append($rom[0x2000+$row*128+$column].ToString('x2'))
    }
    [void]$cartText.Append("`n")
}
[IO.File]::WriteAllText($OutputCartridge,$cartText.ToString(),[Text.Encoding]::ASCII)

[pscustomobject]@{
 Output=$OutputCartridge; BaseBytes=$baseRle.Length
 LayerBytes=(($frames|ForEach-Object { $_|ForEach-Object Length })|Measure-Object -Sum).Sum
 DetailFirstBytes=(($detailFirst|ForEach-Object Length)|Measure-Object -Sum).Sum
 DetailDeltaBytes=(($detailDeltas|ForEach-Object { $_|ForEach-Object Length })|Measure-Object -Sum).Sum
 RomUsedBytes=($romFrames.Values | ForEach-Object { $_ | ForEach-Object Length } | Measure-Object -Sum).Sum +
     0
 LuaBytes=$luaBytes; CartridgeBytes=(Get-Item -LiteralPath $OutputCartridge).Length
} | Format-List
