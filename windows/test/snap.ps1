# Takes a picture of the screen, and prints where Meow's violet button is (the lowest one in the box given), as "x y".
param([string]$File, [int]$Left = 0, [int]$Top = 0, [int]$Right = 0, [int]$Bottom = 0)
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
$b = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
$p = New-Object System.Drawing.Bitmap $b.Width, $b.Height
$g = [System.Drawing.Graphics]::FromImage($p)
$g.CopyFromScreen($b.Location, [System.Drawing.Point]::Empty, $b.Size)
$p.Save($File)
$area = [System.Windows.Forms.Screen]::PrimaryScreen.WorkingArea
"area $($area.X) $($area.Y) $($area.Right) $($area.Bottom)"
# (Is the list open: its dark panel reaches this far left of the strip.)
$c = $p.GetPixel($area.Right - 200, 158)
if ([Math]::Abs($c.R - 0x17) + [Math]::Abs($c.G - 0x14) + [Math]::Abs($c.B - 0x1F) -lt 9) { 'dark' }
# (Is the strip there: the pink of the paw at its top. The note that says Meow is hidden has none.)
$pink = 0
for ($x = $area.Right - 74; $x -lt $area.Right - 12; $x += 2) { for ($y = 160; $y -lt 200; $y += 2) { $c = $p.GetPixel($x, $y); if ($c.R -gt 240 -and [Math]::Abs($c.G - 0x93) -lt 12 -and [Math]::Abs($c.B - 0xAE) -lt 12) { $pink++ } } }
if ($pink -gt 20) { 'strip' }
for ($y = [Math]::Min($Bottom, $b.Height) - 1; $y -gt $Top; $y -= 6) {
  $run = 0
  for ($x = $Left; $x -lt [Math]::Min($Right, $b.Width); $x += 4) {
    $c = $p.GetPixel($x, $y)
    if ([Math]::Abs($c.R - 0x76) + [Math]::Abs($c.G - 0x56) + [Math]::Abs($c.B - 0xFA) -lt 12) { $run++ } else { $run = 0 }
    if ($run -eq 5) { "button $x $($y - 8)"; exit }
  }
}
