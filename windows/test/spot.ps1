# Finds something on the taskbar, among the icons behind its arrow, or in an open menu, by the start of its name: "at x y".
param([string]$Name)
Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes
$all = [System.Windows.Automation.Condition]::TrueCondition
$root = [System.Windows.Automation.AutomationElement]::RootElement
$seen = @()
foreach ($w in $root.FindAll('Children', $all)) {
  $class = $w.Current.ClassName; $drawn = $class -like 'Chrome_WidgetWin_*' # (Electron draws the menu itself)
  if (-not $drawn -and $class -notin 'Shell_TrayWnd', 'TopLevelWindowForOverflowXamlIsland', 'NotifyIconOverflowWindow', '#32768') { continue }
  foreach ($e in $w.FindAll('Descendants', $all)) {
    if ($drawn -and $e.Current.ControlType.ProgrammaticName -notin 'ControlType.MenuItem', 'ControlType.CheckBox') { continue }
    $n = "$($e.Current.Name)".Trim(); $r = $e.Current.BoundingRectangle
    if ($n) { $seen += "$($w.Current.ClassName)/$n" }
    if ($n -like "$Name*" -and $r.Width -gt 0 -and $r.Width -lt 500 -and -not [double]::IsInfinity($r.X)) { "at $([int]($r.X + $r.Width / 2)) $([int]($r.Y + $r.Height / 2))"; exit }
  }
}
"not found among: " + ($seen -join ' | ')
