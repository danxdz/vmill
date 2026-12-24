<#
  Headless regression tests for TopSolid Tools Manager.
  - No TopSolid, no Pester: runs on Windows PowerShell 5.1 and PowerShell 7+.
  - Loads the REAL function definitions from ..\TopSolid-Tools-Manager.ps1 via the
    PowerShell AST (function definitions only; no UI code is executed).
  Exit code = number of failed tests.
#>
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
$mainScript = Join-Path $root 'TopSolid-Tools-Manager.ps1'

# Exclude only the explicitly reviewed write function from legacy read-only checks.
function Remove-TsmGuardedAddFunctionForTest {
    param([string]$Text)
    $tokens=$null;$errors=$null
    $tree=[System.Management.Automation.Language.Parser]::ParseInput($Text,[ref]$tokens,[ref]$errors)
    if($errors.Count){throw 'Pocket module parser error'}
    $f=@($tree.FindAll({param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -in @('Invoke-TsmVerifiedSingleAdd','Invoke-TsmVerifiedSingleMove')},$true))
    if($f.Count -ne 2){throw 'Expected guarded Add and Move functions'}
    foreach($fn in @($f|Sort-Object {$_.Extent.StartOffset} -Descending)){$Text=$Text.Remove($fn.Extent.StartOffset,$fn.Extent.EndOffset-$fn.Extent.StartOffset)}
    return $Text
}
# --- load function definitions only ---------------------------------------
$tokens = $null; $errs = $null
$ast = [System.Management.Automation.Language.Parser]::ParseFile($mainScript, [ref]$tokens, [ref]$errs)
if ($errs.Count -gt 0) { Write-Host "FAIL - $($errs.Count) parser error(s) in main script" -ForegroundColor Red; exit 1 }
$funcs = @($ast.EndBlock.Statements | Where-Object { $_ -is [System.Management.Automation.Language.FunctionDefinitionAst] })
foreach ($f in $funcs) { . ([scriptblock]::Create($f.Extent.Text)) }
# top-level state the functions expect
$script:AppVersion = '0.0.0-test'
$script:LogSiteCounts = @{}; $script:LogSiteLimit = 3; $script:LogPath = $null
$script:ManualToolLinks = @{}; $script:CurrentRows = @()
$script:PdmNameResolveCache = @{}; $script:PdmProjectsCache = $null; $script:PdmProjectsCacheTime = [datetime]::MinValue
$script:NcDetectedFormat = ''; $script:NcTempRoot = $null

# stand-in for the TopSolid PdmObjectId struct (only when the real DLL is not loaded)
if (-not ('TopSolid.Kernel.Automating.PdmObjectId' -as [type])) {
    Add-Type -TypeDefinition @'
namespace TopSolid.Kernel.Automating {
    public struct PdmObjectId {
        public long Id;
        public PdmObjectId(long id) { Id = id; }
        public bool IsEmpty { get { return Id == 0; } }
        public static PdmObjectId Empty { get { return new PdmObjectId(0); } }
    }
}
'@
}

# Portable workshop reports run against synthetic CAM data without TopSolid.
$gammeModule = Join-Path $root 'Modules\Gamme-Export.ps1'
$moduleTokens = $null; $moduleErrors = $null
[void][System.Management.Automation.Language.Parser]::ParseFile($gammeModule,[ref]$moduleTokens,[ref]$moduleErrors)
if ($moduleErrors.Count -gt 0) { Write-Host "FAIL - $($moduleErrors.Count) gamme module parser error(s)" -ForegroundColor Red; exit 1 }
. $gammeModule
$spreadsheetModule = Join-Path $root 'Modules\Spreadsheet-Export.ps1'
$sheetTokens = $null; $sheetErrors = $null
[void][System.Management.Automation.Language.Parser]::ParseFile($spreadsheetModule,[ref]$sheetTokens,[ref]$sheetErrors)
if ($sheetErrors.Count -gt 0) { Write-Host "FAIL - $($sheetErrors.Count) spreadsheet module parser error(s)" -ForegroundColor Red; exit 1 }
. $spreadsheetModule
# The workshop export functions live in a separate optional module. The app
# imports this module at startup; the headless tests must do the same before
# calling Get-TsmOperationCuttingSummary / Get-TsmOperationTemplateMap.
$templateExportModule = Join-Path $root 'Modules\Excel-Template-Export.ps1'
$templateTokens = $null; $templateErrors = $null
[void][System.Management.Automation.Language.Parser]::ParseFile($templateExportModule,[ref]$templateTokens,[ref]$templateErrors)
if ($templateErrors.Count -gt 0) { Write-Host 'FAIL - Excel template export module parser error(s)' -ForegroundColor Red; exit 1 }
. $templateExportModule
$busyModule = Join-Path $root 'Modules\Busy-Indicator.ps1'
$busyTokens = $null; $busyErrors = $null
[void][System.Management.Automation.Language.Parser]::ParseFile($busyModule,[ref]$busyTokens,[ref]$busyErrors)
if ($busyErrors.Count -gt 0) { Write-Host "FAIL - $($busyErrors.Count) busy indicator module parser error(s)" -ForegroundColor Red; exit 1 }
. $busyModule

$ncViewModule = Join-Path $root 'Modules\Nc-Viewer.ps1'
$ncViewTokens = $null; $ncViewErrors = $null
[void][System.Management.Automation.Language.Parser]::ParseFile($ncViewModule,[ref]$ncViewTokens,[ref]$ncViewErrors)
if ($ncViewErrors.Count -gt 0) { Write-Host "FAIL - $($ncViewErrors.Count) NC viewer parser error(s)" -ForegroundColor Red; exit 1 }
. $ncViewModule
$ncDockModule = Join-Path $root 'Modules\Nc-Docked-Editor.ps1'
$ncDockTokens=$null;$ncDockErrors=$null
[void][System.Management.Automation.Language.Parser]::ParseFile($ncDockModule,[ref]$ncDockTokens,[ref]$ncDockErrors)
if ($ncDockErrors.Count -gt 0) { Write-Host 'FAIL - docked NC editor parser error(s).' -ForegroundColor Red;exit 1 }
. $ncDockModule

# Pure PDM preview pagination and guards can be tested without live TopSolid.
$pdmPreviewModule = Join-Path $root 'Modules\Pdm-Explorer-Previews.ps1'
$pdmPreviewTokens = $null; $pdmPreviewErrors = $null
[void][System.Management.Automation.Language.Parser]::ParseFile($pdmPreviewModule,[ref]$pdmPreviewTokens,[ref]$pdmPreviewErrors)
if ($pdmPreviewErrors.Count -gt 0) { Write-Host 'FAIL - PDM Explorer preview module parser errors' -ForegroundColor Red; exit 1 }
. $pdmPreviewModule

$pocketModule = Join-Path $root 'Modules\Pocket-Setup.ps1'
. $pocketModule

# --- tiny harness ----------------------------------------------------------
$script:Pass = 0; $script:Fail = 0
function Test-Case([string]$Name, [scriptblock]$Body) {
    try { & $Body; $script:Pass++; Write-Host "  PASS  $Name" -ForegroundColor Green }
    catch { $script:Fail++; Write-Host "  FAIL  $Name" -ForegroundColor Red; Write-Host "        $($_.Exception.Message)" -ForegroundColor Red }
}
function Assert-Equal($Actual, $Expected, [string]$What = 'value') {
    if ($Actual -ne $Expected) { throw "$What : expected '$Expected' but got '$Actual'" }
}
function Assert-True([bool]$Cond, [string]$What) { if (-not $Cond) { throw "Assertion failed: $What" } }
function Assert-Throws([scriptblock]$Body, [string]$Pattern) {
    $msg = $null
    try { & $Body } catch { $msg = $_.Exception.Message }
    if ($null -eq $msg) { throw "Expected an exception matching '$Pattern' but none was thrown." }
    if ($msg -notmatch $Pattern) { throw "Exception '$msg' did not match '$Pattern'." }
}
function New-TsRow($Name, $Pn = '', $Mpn = '', $Cpn = '', $Occ = '', $Id = '1') {
    [pscustomobject]@{ Name=$Name; PartNumber=$Pn; ManufacturerPartNumber=$Mpn; ComplementaryPartNumber=$Cpn; ToolOccurrence=$Occ; PdmId=$Id }
}

Write-Host "`nPDM Explorer thumbnails / browsing safety" -ForegroundColor Cyan
Test-Case 'PDM gallery pages are capped and keep source order' {
    $data=@(1..55)
    Assert-Equal (@(Get-PdmExplorerPageRows $data 0 18).Count) 18 'first page bounded'
    Assert-Equal (@(Get-PdmExplorerPageRows $data 2 18).Count) 18 'last full page'
    Assert-Equal (@(Get-PdmExplorerPageRows $data 3 18).Count) 1 'final partial page'
    Assert-Equal (@(Get-PdmExplorerPageRows $data 4 18).Count) 0 'beyond last page'
    Assert-Equal (@(Get-PdmExplorerPageRows $data 0 18)[0]) 1 'stable first item'
    Assert-Equal (@(Get-PdmExplorerPageRows $data 1 18)[0]) 19 'stable second-page first item'
    Assert-Equal (@(Get-PdmExplorerPageRows $data 0 99).Count) 36 'hard cap for huge page request'
}
Test-Case 'PDM preview lookup uses validated native IDs and disposes bitmaps' {
    $source=[IO.File]::ReadAllText($pdmPreviewModule)
    Assert-True ($source.Contains('Resolve-RowPdmObjectId $Row $false')) 'native object guard before preview'
    Assert-True ($source.Contains('Test-IsPdmObjectId $id')) 'no display-name PDM lookup'
    Assert-True ($source.Contains('$sourceImage.Dispose()')) 'selected bitmap source disposed'
    Assert-True ($source.Contains('$old.Dispose()')) 'previous selected bitmap disposed'
    Assert-True ($source.Contains('$oldImages.Dispose()')) 'previous gallery images disposed'
}
Test-Case 'PDM gallery stays optional and filterable' {
    $app=[IO.File]::ReadAllText($mainScript)
    $mod=[IO.File]::ReadAllText($pdmPreviewModule)
    Assert-True ($app.Contains("'Gallery'") -and $app.Contains('$toolbar1.Controls.Add($script:PdmGalleryModeButton)')) 'gallery on compact toolbar'
    Assert-True ($app.Contains('Set-PdmExplorerSelectedPreview $selected')) 'selected document preview in pane'
    Assert-True ($app.Contains('Invalidate-PdmExplorerGallery')) 'search/filter invalidates old thumbnails'
    Assert-True ($mod.Contains('Get-PdmExplorerPageRows @($script:VisibleRows)')) 'gallery uses current filter only'
    Assert-True ($mod.Contains('Invoke-WithBusy')) 'gallery PDM scan uses existing busy indicator'
}

Write-Host "`nCatalog PDM safety / HTML report" -ForegroundColor Cyan
Test-Case 'catalog traversal rejects a display name before any TopSolid API conversion' {
    $script:CatalogExportWarnings = New-Object System.Collections.ArrayList
    try {
        $result = Get-PdmChildren 'assemblage DM4 1'
        Assert-Equal @($result.Documents).Count 0 'no unsafe document traversal'
        Assert-Equal @($result.Folders).Count 0 'no unsafe child traversal'
        Assert-True ($script:CatalogExportWarnings.Count -eq 1) 'invalid native identifier recorded'
        Assert-True (([string]$script:CatalogExportWarnings[0]).Contains('PdmObjectId')) 'report missing native ID instead of conversion error'
    } finally { $script:CatalogExportWarnings = $null }
}
Test-Case 'partial PDM catalog requires explicit operator approval' {
    $source = [IO.File]::ReadAllText($mainScript)
    Assert-True ($source.Contains('Incomplete catalog - explicit approval required')) 'partial catalog cannot silently export'
    Assert-True ($source.Contains('Get-NodeDocuments $node $true')) 'subtree is still traversable'
    Assert-True ($source.Contains('Normalize-CatalogRows @($Rows)')) 'catalog references validated before analysis'
}

Write-Host "`nSafe STEP shank fixation geometry" -ForegroundColor Cyan
Test-Case 'full-diameter machine-side shank beats longer narrow drill neck' {
    $candidates = @(
        [pscustomobject]@{DiameterMm=4.5;StartMm=29;EndMm=72;AxisDot=1.0},
        [pscustomobject]@{DiameterMm=6;StartMm=47;EndMm=74;AxisDot=0.999},
        [pscustomobject]@{DiameterMm=6;StartMm=3;EndMm=20;AxisDot=1.0}
    )
    $best = Select-ShankFixationSpan $candidates 6 29 74
    Assert-True ($null -ne $best) 'selected a verified full-diameter shank'
    Assert-Equal $best.DiameterMm 6 'correct machine-side shank diameter'
    Assert-Equal $best.StartMm 47 'holder plane at lower face of full shank'
}
Test-Case 'reject a neck and missing shank rather than return cutting length' {
    $neck = @([pscustomobject]@{DiameterMm=4.5;StartMm=29;EndMm=74;AxisDot=1.0})
    Assert-True ($null -eq (Select-ShankFixationSpan $neck 6 29 74)) 'wrong diameter cannot be used'
    $bad = @([pscustomobject]@{DiameterMm=6;StartMm=12;EndMm=60;AxisDot=0.6})
    Assert-True ($null -eq (Select-ShankFixationSpan $bad 6 29 74)) 'off-axis candidate cannot be used'
}
Test-Case 'expected shank diameter must be verified again before native build' {
    $source = [IO.File]::ReadAllText($mainScript)
    Assert-True ($source.Contains('-ExpectedShankDiameterMm $ShankDiameterMm')) 'revalidate user-edited diameter'
    Assert-True ($source.Contains('holder fixation was NOT created')) 'fail closed on uncertain geometry'
    Assert-True (-not $source.Contains('full-diameter shank start unavailable -> fallback to cutting length')) 'old neck fallback removed'
}
Test-Case 'branch search is explicit; live filter remains cheap' {
    $source = [IO.File]::ReadAllText($mainScript)
    Assert-True ($source.Contains('function Search-SelectedPdmBranch')) 'recursive PDM search function'
    Assert-True ($source.Contains('$btnSearchBranch.Add_Click')) 'search branch action available'
    Assert-True ($source.Contains('Get-NodeDocuments $node $true')) 'search descendants'
    Assert-True ($source.Contains('Add-FlowLabel $toolbar1 ''Filter loaded''')) 'filter scope label'
}
Test-Case 'empty NC Channel 2 collapses without deleting the 2_0 parser' {
    $source = [IO.File]::ReadAllText($mainScript)
    Assert-True ($source.Contains('$script:NcSplit.Panel2Collapsed = ($b.Count -eq 0)')) 'collapse only if zero rows'
    Assert-True ($source.Contains('2_0.MPF / 2000.MPF')) 'second channel remains available'
    Assert-True ($source.Contains('Parse-SiemensWpdChannelProgram')) 'WPD parser retained'
}

Write-Host "`nBusy indicator (headless state + lifecycle)" -ForegroundColor Cyan
Test-Case 'busy action resets after normal completion' {
    $script:BusyTestCount = 0
    Invoke-WithBusy 'Test operation' {
        Assert-True $script:UiBusyActive 'active inside action'
        $script:BusyTestCount++
        Set-UiBusyMessage 'Step 2 of 3'
    }
    Assert-Equal $script:BusyTestCount 1 'one action'
    Assert-True (-not $script:UiBusyActive) 'idle after success'
}
Test-Case 'busy action resets on exception' {
    Assert-Throws { Invoke-WithBusy 'Error operation' { throw 'test-failure-sentinel' } } 'test-failure-sentinel'
    Assert-True (-not $script:UiBusyActive) 'idle after exception'
}
Test-Case 'busy action rejects reentrant events' {
    $script:BusyTestCount = 0
    Invoke-WithBusy 'Outer' {
        $script:BusyTestCount++
        Invoke-WithBusy 'Reentrant' { $script:BusyTestCount += 100 }
        Assert-True $script:UiBusyActive 'outer remains active'
    }
    Assert-Equal $script:BusyTestCount 1 'reentry suppressed'
    Assert-True (-not $script:UiBusyActive) 'outer finished'
}

Write-Host "`nTool-key normalisation" -ForegroundColor Cyan
Test-Case 'PowerShell source avoids typographic quote delimiters (v9.18.3 regression)' {
    foreach ($relative in @('TopSolid-Tools-Manager.ps1','Test-Source.ps1','Tests\Run-Tests.ps1','Modules\Gamme-Export.ps1','Modules\Spreadsheet-Export.ps1','Modules\Busy-Indicator.ps1')) {
        $sourcePath = Join-Path $root $relative
        $sourceText = [IO.File]::ReadAllText($sourcePath)
        Assert-True (-not [regex]::IsMatch($sourceText,'[\u2018\u2019\u201c\u201d]')) ("PowerShell smart quote in " + $relative)
    }
}

Test-Case 'T12 / T="12" / t5 / T12A / empty' {
    Assert-Equal (Normalize-ToolKey 'T12') '12' 'T12'
    Assert-Equal (Normalize-ToolKey 'T="12"') '12' 'T="12"'
    Assert-Equal (Normalize-ToolKey ' t5 ') '5' 't5'
    Assert-Equal (Normalize-ToolKey 'T12A') '12A' 'T12A'
    Assert-Equal (Normalize-ToolKey '') '' 'empty'
}

Write-Host "`nNC tool <-> PDM matching" -ForegroundColor Cyan
Test-Case 'bare number in a name (a diameter) is only a WEAK hit' {
    $s = Get-TopSolidRowMatchScore (New-TsRow 'ENDMILL 12 MM') '12'
    Assert-True ($s -gt 0 -and $s -le 40) "score $s should be 1..40"
}
Test-Case 'explicit T12 token is a strong hit' {
    Assert-Equal (Get-TopSolidRowMatchScore (New-TsRow 'T12 ENDMILL') '12') 90 'T12 token'
}
Test-Case 'whole-field matches keep their weights' {
    Assert-Equal (Get-TopSolidRowMatchScore (New-TsRow 'T12') '12') 100 'name'
    Assert-Equal (Get-TopSolidRowMatchScore (New-TsRow 'x' '12') '12') 98 'part number'
}
Test-Case 'D12 / ER16 style tokens do not match tool 12' {
    Assert-Equal (Get-TopSolidRowMatchScore (New-TsRow 'ER16 D12') '12') 0 'D12'
}
Test-Case 'Find-TopSolidMatchForNc statuses' {
    $nc = [pscustomobject]@{ ActiveTool = '12'; Operation = '' }
    $script:ManualToolLinks = @{}
    $script:CurrentRows = @(New-TsRow 'ENDMILL 12 MM' -Id 'a')
    Assert-Equal (Find-TopSolidMatchForNc $nc).Status 'WEAK' 'weak'
    $script:CurrentRows = @(New-TsRow 'T12 ENDMILL' -Id 'a')
    Assert-Equal (Find-TopSolidMatchForNc $nc).Status 'MATCH' 'match'
    $script:CurrentRows = @(New-TsRow 'T12 A' -Id 'a'; New-TsRow 'T12 B' -Id 'b')
    Assert-Equal (Find-TopSolidMatchForNc $nc).Status 'MULTIPLE' 'multiple'
    $script:CurrentRows = @(New-TsRow 'DRILL 8' -Id 'a')
    Assert-Equal (Find-TopSolidMatchForNc $nc).Status 'NOT FOUND' 'not found'
    $script:ManualToolLinks = @{ '12' = 'a' }
    Assert-Equal (Find-TopSolidMatchForNc $nc).Status 'MANUAL' 'manual'
    $script:ManualToolLinks = @{}
    $script:CurrentRows = @()
    Assert-Equal (Find-TopSolidMatchForNc $nc).Status 'NO TS SET' 'no set'
    Assert-Equal (Find-TopSolidMatchForNc ([pscustomobject]@{ ActiveTool=''; Operation='' })).Status 'NO NC TOOL' 'no tool'
}

Write-Host "`nLogging" -ForegroundColor Cyan
Test-Case 'Write-SilentCatch throttles per source line and never throws' {
    $script:LogPath = Join-Path ([IO.Path]::GetTempPath()) ('tsm-test-' + [guid]::NewGuid().ToString('N') + '.log')
    $script:LogSiteCounts = @{}
    for ($i = 0; $i -lt 10; $i++) { try { throw 'boom' } catch { Write-SilentCatch $_ } }
    Write-SilentCatch $null
    Write-LogSummary
    $text = [IO.File]::ReadAllText($script:LogPath)
    Assert-Equal ([regex]::Matches($text, 'suppressed error \(origin').Count) 4 'logged entries (3 + the null record)'
    Assert-True ($text -match '10 occurrences') 'summary shows the 10 occurrences'
    Remove-Item -LiteralPath $script:LogPath -Force
    $script:LogPath = $null
}
Test-Case 'Write-Log is a no-op without a log path' { $script:LogPath = $null; Write-Log 'x' }

Write-Host "`nPDM id safety" -ForegroundColor Cyan
$script:IdNames = @{ 101 = 'BT40 - 10 - 120'; 102 = 'DUP'; 103 = 'DUP' }
$script:SearchCalls = 0
$script:Pdm = New-Object psobject
$script:Pdm | Add-Member ScriptMethod GetProjects { param($a, $b) , @([TopSolid.Kernel.Automating.PdmObjectId]::new(1)) }
$script:Pdm | Add-Member ScriptMethod GetName { param($id) $script:IdNames[[int]$id.Id] }
$script:Pdm | Add-Member ScriptMethod SearchDocumentByName {
    param($p, $n)
    $script:SearchCalls++
    $out = @(); foreach ($k in $script:IdNames.Keys) { if ($script:IdNames[$k] -eq $n) { $out += [TopSolid.Kernel.Automating.PdmObjectId]::new([long]$k) } }
    , $out
}
function New-IdRow($IdObject, $Name) { [pscustomobject]@{ IdObject = $IdObject; Name = $Name; PdmId = ''; Extension = '' } }

Test-Case 'New-DocumentRow rejects a string / number instead of a PdmObjectId' {
    $script:LogPath = Join-Path ([IO.Path]::GetTempPath()) ('tsm-test-' + [guid]::NewGuid().ToString('N') + '.log')
    Assert-True ($null -eq (New-DocumentRow 'BT40 - 10 - 120' 'p')) 'string must be rejected'
    Assert-True ($null -eq (New-DocumentRow 42 'p')) 'number must be rejected'
    Assert-True ($null -eq (New-DocumentRow $null 'p')) 'null must be rejected'
    Assert-True ([IO.File]::ReadAllText($script:LogPath) -match 'rejected a non-PdmObjectId') 'rejection is logged'
    Remove-Item -LiteralPath $script:LogPath -Force; $script:LogPath = $null
}
Test-Case 'New-DocumentRow accepts a real id and keeps it as IdObject' {
    $id = [TopSolid.Kernel.Automating.PdmObjectId]::new(101)
    $row = New-DocumentRow $id 'p'
    Assert-True ($null -ne $row) 'row created'
    Assert-Equal ([long]$row.IdObject.Id) 101 'IdObject'
    Assert-Equal $row.Name 'BT40 - 10 - 120' 'Name'
}
Test-Case 'resolver returns a valid id untouched' {
    $id = [TopSolid.Kernel.Automating.PdmObjectId]::new(101)
    $r = Resolve-RowPdmObjectId (New-IdRow $id 'whatever')
    Assert-Equal ([long]$r.Id) 101 'id'
}
Test-Case 'resolver repairs a leaked display name by unique exact match, then caches it' {
    $script:SearchCalls = 0; $script:PdmNameResolveCache = @{}
    $row = New-IdRow 'BT40 - 10 - 120' 'BT40 - 10 - 120'
    $r = Resolve-RowPdmObjectId $row
    Assert-Equal ([long]$r.Id) 101 'resolved id'
    Assert-True (Test-IsPdmObjectId $row.IdObject) 'row repaired'
    $calls = $script:SearchCalls
    [void](Resolve-RowPdmObjectId (New-IdRow 'BT40 - 10 - 120' 'BT40 - 10 - 120'))
    Assert-Equal $script:SearchCalls $calls 'second lookup must not search PDM again'
}
Test-Case 'resolver refuses ambiguous and unknown names (never guesses)' {
    $script:PdmNameResolveCache = @{}
    Assert-Throws { Resolve-RowPdmObjectId (New-IdRow 'DUP' 'DUP') } '2 exact matches'
    Assert-Throws { Resolve-RowPdmObjectId (New-IdRow 'NOPE' 'NOPE') } 'No valid TopSolid PdmObjectId'
    Assert-True ($null -eq (Resolve-RowPdmObjectId (New-IdRow 'NOPE' 'NOPE') $false)) 'soft-fail returns null'
}

Write-Host "`nSiemens WPD / NC / CTX parsers (the app's own self-tests, run headless)" -ForegroundColor Cyan
Test-Case 'WPD package: operations, T->1_3 link, INDEX.INI, folder auto-detect' { [void](Run-WpdPackageParserSelfTest) }
Test-Case 'WPD Channel 2 lunette uses MAG2 T1 and exposes Z positioning by default' {
    $tool1 = [pscustomobject]@{ToolNumber='1';Magazine=1;Name='TURNING CUTTER';TypeCode='500'}
    $supportTool = [pscustomobject]@{ToolNumber='1';Magazine=2;Name='LUENETTE';TypeCode='732'}
    $tools = @($tool1,$supportTool)
    Assert-Equal (Get-WpdToolDefinition $tools '1' '1').Name 'TURNING CUTTER' 'channel 1 magazine selection'
    Assert-Equal (Get-WpdToolDefinition $tools '1' '2').Name 'LUENETTE' 'channel 2 magazine selection'
    $tmp = Join-Path ([IO.Path]::GetTempPath()) ('tsm-lunette-' + [guid]::NewGuid().ToString('N') + '.MPF')
    $oldRows = $script:NcRows
    try {
        $fixture = @'
STEP_10:
;POSITIONNEMENT 2 LUNETTE
T1 D501
M6=69
M21=8
G0 Z=-100
M6=68
STEP_12: I_STEPA=12
WAITM(15,1,2)
STEP_20:
;POSITIONNEMENT LUNETTE
T1 D501
M6=69
M21=8
G0 Z=-43
M6=68
'@
        [IO.File]::WriteAllText($tmp, $fixture)
        $rows = @(Parse-SiemensWpdChannelProgram $tmp '2' $tools)
        Assert-Equal $rows.Count 2 'positioning events retained'
        Assert-True ([bool]$rows[0].IsSupport) 'auxiliary row classification'
        Assert-Equal $rows[0].NcToolName 'LUENETTE' 'MAG2 name preserved'
        Assert-Equal $rows[0].SupportKind 'Lunette' 'dedicated lunette role'
        Assert-Equal $rows[0].SupportPositionZ '-100' 'first Z position'
        Assert-Equal $rows[1].SupportPositionZ '-43' 'second Z position'
        Assert-True ($rows[0].Details.Contains('G0 Z=-100') -and $rows[0].Details.Contains('M21=8')) 'actual NC block preserved'
        $script:NcRows = $rows
        $shown2 = @(Get-NcRowsForChannel '2000' $false)
        $shown1 = @(Get-NcRowsForChannel '1000' $false)
        Assert-Equal $shown2.Count 2 'Channel 2 visible without advanced support checkbox'
        Assert-Equal $shown1.Count 0 'Channel 1 unaffected'
    } finally {
        $script:NcRows = $oldRows
        if (Test-Path -LiteralPath $tmp) { Remove-Item -LiteralPath $tmp -Force }
    }
}
Test-Case 'WPD auxiliary rows do not trigger cutting-tool matching in NC grid' {
    $src = [IO.File]::ReadAllText($mainScript)
    Assert-True ($src.Contains('Status=''SUPPORT'';Match=$null')) 'auxiliary rows receive SUPPORT status'
    Assert-True ($src.Contains('Channel 2 · Lunette / support')) 'channel role visible in NC heading'
    Assert-True ($src.Contains('no cutting-tool PDM match required')) 'no false PDM missing warning'
}

Test-Case 'Classic 1000/2000 NC parser self-test' { [void](Run-NcParserSelfTests) }
Test-Case 'CTX transfer-setup self-test' { [void](Run-CtxSetupSelfTests) }

# Standalone native CTX Studio is sourced without TopSolid or external packages.
$studioModule=Join-Path $root 'Modules\Ctx-Transfer-Studio.ps1'
$studioTokens=$null;$studioErrors=$null
[void][System.Management.Automation.Language.Parser]::ParseFile($studioModule,[ref]$studioTokens,[ref]$studioErrors)
if($studioErrors.Count){Write-Host ('FAIL - CTX studio module parser: '+$studioErrors.Count) -ForegroundColor Red;exit 1}
. $studioModule
Write-Host "`nNative CTX studio / real WPD setup (headless)" -ForegroundColor Cyan
Test-Case 'what-if resolution uses raw WPD expressions, not HTML preset defaults' {
    $original=@'
I_R8[01]=20
I_R8[05]=42.9
I_R8[02]=110.8+41.5+I_R8[05]
I_R8[03]=7
I_R8[07]=14.5
I_R8[04]=49.5+114+I_R8[07]
I_R8[06]=3
I_R8[08]=22
I_R8[09]=-3
I_R8[11]=16.5
I_R8[14]=-14.5
I_R8[18]=0
I_R8[20]=I_R8[02]-I_R8[06]+I_R8[08]+I_R8[09]
I_R8[21]=I_R8[04]-I_R8[07]+I_R8[11]+I_R8[18]
ZMW_1=I_R8[20]
ZMW_3=I_R8[21]
'@
    $sourceSetup=Read-CtxTransferSetupText $original 'fixture/1_2.MPF'
    $whatIf=Get-CtxStudioWhatIfSetup $sourceSetup @{14=-12}
    Assert-Equal $whatIf.Mode 'ctx' 'formula family preserved'
    Assert-Equal $whatIf.Zmw1 211.2 'CTX ZMW_1 calculated from source'
    Assert-Equal $whatIf.Zmw3 180 'CTX ZMW_3 calculated from source'
    Assert-Equal $whatIf.Transfer -12 'what-if edits the pickup position'
    Assert-Equal $sourceSetup.Transfer -14.5 'source setup unchanged'
    Assert-Equal $sourceSetup.RawExpressions[14] '-14.5' 'original R8 expression remains immutable'
    $review=Get-CtxStudioReviewText $sourceSetup $whatIf @{14=-12}
    Assert-True ($review.Contains('WHAT-IF') -and $review.Contains('NOT A VERIFIED SIEMENS PROGRAM')) 'review safety banner'
    Assert-True (-not $review.Contains('M30') -and -not $review.Contains('STOPRE')) 'review is not machine execution code'
}
Test-Case 'a pickup position beyond the part length is valid and keeps ZMW unchanged' {
    $text="I_R8[2]=100`nI_R8[4]=120`nI_R8[8]=200`nI_R8[11]=60`nI_R8[14]={0} ;POSITION PRISE PIECE TRANSFERT`nI_R8[20]=I_R8[2]+I_R8[11]`nI_R8[21]=I_R8[4]+I_R8[11]-I_R8[14]`nZMW_1=I_R8[20]`nZMW_3=I_R8[21]"
    $far=Read-CtxTransferSetupText ($text -f '-75') 'far';$zero=Read-CtxTransferSetupText ($text -f '0') 'zero'
    Assert-Equal @($far.Warnings).Count 0 'no false grip or free-nose warning'
    Assert-Equal @($zero.Warnings).Count 0 'zero is a position'
    Assert-Equal $far.Zmw1 160 'ZMW_1';Assert-Equal $far.Zmw3 255 'ZMW_3 follows the source formula'
    $far.Source='a<b>.MPF'
    $html=New-CtxTransferHtml $far
    Assert-True ($html.Contains('Pickup position I_R8[14]') -and $html.Contains('-75 mm')) 'report names the position'
    Assert-True ($html.Contains('a&lt;b&gt;.MPF')) 'report text is encoded'
}
Test-Case 'no helper function is hidden by a built-in PowerShell alias' {
    # Aliases win over functions: "H $name" ran Get-History, not the HTML encoder.
    $aliases=@(Get-Alias | ForEach-Object {$_.Name})
    foreach($file in @($mainScript)+@(Get-ChildItem -LiteralPath (Join-Path $root 'Modules') -Filter '*.ps1' -File | ForEach-Object {$_.FullName})){
        $t=$null;$e=$null
        $tree=[System.Management.Automation.Language.Parser]::ParseFile($file,[ref]$t,[ref]$e)
        $hidden=@($tree.FindAll({param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst]},$true) | Where-Object {$aliases -contains $_.Name} | ForEach-Object {$_.Name})
        Assert-Equal ($hidden -join ', ') '' ([IO.Path]::GetFileName($file))
    }
}
Test-Case 'NC reader separates S1= from S and counts two-digit motion codes' {
    $file=Join-Path ([IO.Path]::GetTempPath()) 'L1010.SPF'
    try{
        [IO.File]::WriteAllText($file,"N10 T=`"DRILL8`"`nTC(1)`nG97 S1=2000 M1=3`nG96 S=180 M3`nG95 F0.12`nG01 X10 Z5`nG00 Z30`nG1 X0")
        $p=Parse-NcSubProgram $file @{}
        Assert-Equal $p.Spindle 'G97 S1=2000 -> G96 S=180' 'no invented S=1'
        Assert-Equal $p.MotionLines 3 'G01, G00 and G1'
    }finally{if(Test-Path -LiteralPath $file){Remove-Item -LiteralPath $file -Force}}
}
Test-Case 'WPD tool table reads the Q, L, R and H dimensions' {
    $file=Join-Path ([IO.Path]::GetTempPath()) ('tsm-1_3-'+[guid]::NewGuid().ToString('N')+'.MPF')
    try{
        [IO.File]::WriteAllText($file,"MAG=1`nPL=5 ID=`"FRAISE D10`" TYP=120`nSN=2 D=1 Q=35.5 L=120.25 R=5 H=1")
        $tool=@(Read-SiemensWpdToolTable $file)[0]
        Assert-Equal $tool.Q 35.5 'Q';Assert-Equal $tool.L 120.25 'L';Assert-Equal $tool.R 5 'R';Assert-Equal $tool.H 1 'H'
    }finally{if(Test-Path -LiteralPath $file){Remove-Item -LiteralPath $file -Force}}
}
Test-Case 'partial CTX input keeps missing parameters unresolved' {
    $setup=Read-CtxTransferSetupText "I_R8[14]=-4`r`nI_R8[20]=100" 'incomplete'
    $candidate=Get-CtxStudioWhatIfSetup $setup @{}
    $checks=@(Get-CtxStudioChecks $candidate) -join '; '
    Assert-True ($checks.Contains('MISSING') -and $checks.Contains('I_R8[11]')) 'missing finished length is reported'
    Assert-True ($null -eq $candidate.Finished) 'no preset finished length injected'
}
Test-Case 'native app opens loaded WPD CTX studio directly' {
    $src=[IO.File]::ReadAllText($mainScript)
    Assert-True ($src.Contains('Show-CtxTransferStudioFromNc $script:NcFolderBox.Text $form')) 'NC action uses live setup'
    Assert-True ($src.Contains('Modules\Ctx-Transfer-Studio.ps1')) 'native module loaded'
    $native=[IO.File]::ReadAllText($studioModule)
    Assert-True ($native.Contains('$script:NcPackage.Setup')) 'prefers parsed WPD state'
    Assert-True ($native.Contains('Draw-CtxStudioGeometry')) 'native WinForms diagram present'
    Assert-True (-not $native.Contains('WebBrowser') -and -not $native.Contains('Process.Start(')) 'no external browser dependency'
}


Test-Case 'CTX diagram respects real stock diameter and finished length proportions' {
    $short=Get-CtxStudioDiagramScale 41.8 80 350 80
    $long=Get-CtxStudioDiagramScale 227 46 350 80
    Assert-True ($null -ne $short -and $null -ne $long) 'dimensioned samples produce display spans'
    Assert-True ([Math]::Abs(($short.LengthPx/$short.DiameterPx)-0.5225) -lt 0.001) 'P607225 part is SHORT relative to stock diameter'
    Assert-True ([Math]::Abs(($long.LengthPx/$long.DiameterPx)-(227/46)) -lt 0.001) 'lunette sample is LONG relative to stock diameter'
    Assert-True ($long.LengthPx -le 350.01 -and $long.DiameterPx -le 80.01) 'long part fits the viewport without distorting its ratio'
    Assert-True ($null -eq (Get-CtxStudioDiagramScale 16.5 $null 350 80)) 'CTX without stock diameter is not pretended to scale'
    Assert-True ($null -eq (Get-CtxStudioDiagramScale 41.8 0 350 80)) 'zero diameter is not a valid physical scale'
}
Test-Case 'CTX studio displays stock diameter as a visual reference, never an inferred finished OD' {
    $native=[IO.File]::ReadAllText($studioModule)
    Assert-True ($native.Contains('Reference stock diameter (mm):')) 'stock diameter input'
    Assert-True ($native.Contains('ODs optional; source NC unchanged')) 'clearly distinct from finished part geometry'
    Assert-True ($native.Contains('STOCK DIAMETER UNKNOWN')) 'unknown CTX stock is schematic only'
    Assert-True ($native.Contains('Get-CtxStudioMachineMetrics $Setup.Finished $StockDiameterMm')) 'scaled finished length and stock reference diameter'
    Assert-True ($native.Contains('machine gap: NOT TO SCALE')) 'machine gaps never passed off as scaled'
}
Test-Case 'live edit preview copies overrides and never mutates source' {
    $committed=@{14=-11.9}
    $sample=Get-CtxStudioLiveOverride '-15,25' 14 $committed
    Assert-True ($sample.Valid -and [Math]::Abs($sample.Value - (-15.25)) -lt 0.00001) 'French decimal comma parses as a valid live edit'
    Assert-Equal $sample.Overrides[14] -15.25 'preview receives typed value'
    Assert-Equal $committed[14] -11.9 'committed state remains unchanged until CellEndEdit'
    $bad=Get-CtxStudioLiveOverride '-' 14 $committed
    Assert-True (-not $bad.Valid) 'incomplete typing does not enter computed data'
    $notFinite=Get-CtxStudioLiveOverride '1e999' 14 $committed
    Assert-True (-not $notFinite.Valid) 'nonfinite values are rejected'
}
Test-Case 'WinForms recalculates during TextChanged and preserves active editing cell' {
    $native=[IO.File]::ReadAllText($studioModule)
    Assert-True ($native.Contains('Add_EditingControlShowing') -and $native.Contains('Add_TextChanged($state.LiveHandler)')) 'per-keystroke editor event registered'
    Assert-True ($native.Contains('& $recalc $candidate.Overrides $true')) 'preview recalculation uses separate override copy'
    Assert-True ($native.Contains('if($KeepEditing -and $grid.CurrentCell -eq $row.Cells[''Value'']){continue}')) 'editing grid cell is not overwritten while typing'
    Assert-True ($native.Contains('Add_CellEndEdit') -and $native.Contains('$state.Overrides[$idx]=$number')) 'commit still occurs on edit completion'
    Assert-True ($native.Contains('Add_TextChanged({') -and $native.Contains('$diagram.Invalidate()')) 'reference stock diameter redraws on edit'
}
Test-Case 'reference stock drawing never presents the pickup position as a clamping length' {
    $native=[IO.File]::ReadAllText($studioModule)
    Assert-True ($native.Contains('CB clamping length is not in the setup file')) 'unknown clamping length is stated'
    foreach($file in @($studioModule,$mainScript,(Join-Path $root 'CTX-Transfer-Reader.html'),(Join-Path $root 'CTX-Transfer-Prototype.html'))){Assert-True (-not [regex]::IsMatch([IO.File]::ReadAllText($file),'(?i)\bgripW\b|d\.grip|\.Grip\b|FreeNose')) ('no derived grip in '+[IO.Path]::GetFileName($file))}
    Assert-True ($native.Contains('Draw-CtxStudioStockEnvelope')) 'reference stock cylinder receives a shaded envelope'
    Assert-True ($native.Contains('Stock envelope ONLY (not finished CAD profile)')) 'real geometry is not invented'
    Assert-True ($native.Contains('Get-CtxStudioMachineMetrics $Setup.Finished $StockDiameterMm')) 'real aspect ratio preserved in machine view'
}
Test-Case 'machine axial layout shares one stock/chuck outside diameter scale' {
    $m=Get-CtxStudioMachineMetrics 227 50 200 180 960 490
    Assert-True ($null -ne $m) 'dimensioned long part creates a machine-view geometry model'
    Assert-True ([Math]::Abs(($m.LengthPx/$m.StockDiameterPx)-(227/50)) -lt 0.00001) 'long part L/stock diameter is exact'
    Assert-True ([Math]::Abs(($m.BpDiameterPx/$m.StockDiameterPx)-(200/50)) -lt 0.00001) 'entered BP chuck OD shares the physical stock scale'
    Assert-True ([Math]::Abs(($m.CbDiameterPx/$m.StockDiameterPx)-(180/50)) -lt 0.00001) 'entered CB chuck OD shares the physical stock scale'
    Assert-True $m.ChuckDiameterKnown 'known external chuck diameters can be drawn to scale'
    $symbolic=Get-CtxStudioMachineMetrics 41.8 80 $null $null 960 490
    Assert-True (-not $symbolic.ChuckDiameterKnown) 'missing chuck OD is labelled schematic'
    Assert-True ([Math]::Abs(($symbolic.LengthPx/$symbolic.StockDiameterPx)-(41.8/80)) -lt 0.00001) 'short part L/D still exact'
}
Test-Case 'axial machine drawing uses documented dimensioned stock but no machine coordinates' {
    $native=[IO.File]::ReadAllText($studioModule)
    Assert-True ($native.Contains('Draw-CtxStudioMachineSpindle') -and $native.Contains('Draw-CtxStudioMachineJaws')) 'opposed chucks and jaws rendered'
    Assert-True ($native.Contains('($csFaceBefore-$jawW)') -and $native.Contains('($bpFace+$jawW)')) 'both jaw spans are the same symbol'
    Assert-True ($native.Contains('BP chuck OD:') -and $native.Contains('CB chuck OD:')) 'optional physical chuck diameter inputs'
    Assert-True ($native.Contains('Machine Z positions are not calculated') -or $native.Contains('machine Z positions are not calculated')) 'no fabricated positioning dimensions'
    Assert-True ($native.Contains('Add_TextChanged({& $recalc}')) 'optional chuck parameters update preview live'
    Assert-True (-not $native.Contains('PlaceholderText=')) 'uses Windows PowerShell 5.1 compatible WinForms controls'
}

Test-Case 'real-style CTX setup leaves commented optional face unresolved' {
    $inputText=@'
I_R8[01]=20
I_R8[05]=42.9
I_R8[02]=110.8+41.5+I_R8[05]
I_R8[03]=7
I_R8[07]=14.5
I_R8[04]=49.5+114+I_R8[07]
I_R8[06]=3
I_R8[08]=22
;I_R8[09]=-.15   ; intentionally inactive
I_R8[11]=16.5
I_R8[14]=-14.5
I_R8[18]=0
I_R8[20]=I_R8[02]-I_R8[06]+I_R8[08]
I_R8[21]=I_R8[04]-I_R8[07]+I_R8[11]+I_R8[18]
ZMW_1=I_R8[20]
ZMW_3=I_R8[21]
'@
    $setup=Read-CtxTransferSetupText $inputText 'ctx-optional-face'
    Assert-Equal $setup.Mode 'ctx' 'ZMW explicit 20/21 convention'
    Assert-True ([Math]::Abs([double]$setup.Zmw1 - 214.2) -lt 0.000001) 'actual computed first origin'
    Assert-Equal $setup.Zmw3 180 'computed counter origin'
    Assert-True (-not $setup.Values.ContainsKey(9)) 'commented I_R8[09] remains absent'
    $messages=@(Get-CtxStudioChecks $setup) -join ' | '
    Assert-True (-not $messages.Contains('MISSING - CTX parameter I_R8[9]')) 'optional face is not a false failure'
    Assert-Equal (Get-CtxVariableMeaning 5 'ctx') 'BP jaw length' 'CTX R8[05] is BP jaws'
}
Test-Case 'classic setup can use R8[20] for steady rest rather than ZMW' {
    $inputText=@'
I_R8[01]=20
I_R8[02]=152.3+55
I_R8[03]=10
I_R8[04]=122.4+I_R8[05]
I_R8[05]=47.8 ; CB jaws
I_R8[20]=10 ; steady-rest pressure
I_R8[06]=46
I_R8[19]=233-9.8
I_R8[18]=.11
I_R8[09]=227
I_R8[10]=0
I_R8[11]=3
I_R8[12]=3
I_R8[13]=I_R8[19]-I_R8[09]-I_R8[10]-I_R8[11]-I_R8[12]
I_R8[14]=-30.2
ZMW_1=I_R8[02]+I_R8[19]-I_R8[11]
ZMW_3=I_R8[04]+I_R8[09]+I_R8[14]+I_R8[18]
'@
    $setup=Read-CtxTransferSetupText $inputText 'classic-steady-rest'
    Assert-Equal $setup.Mode 'classic' 'R8[20] by itself must not imply CTX'
    Assert-Equal $setup.Zmw1 427.5 'classic direct ZMW_1 formula'
    Assert-True ([Math]::Abs([double]$setup.Zmw3 - 367.11) -lt 0.000001) 'classic direct ZMW_3 formula'
    Assert-Equal $setup.Values[20] 10 'steady rest pressure retained'
    Assert-True ([Math]::Abs([double]$setup.Values[13] - (-9.8)) -lt 0.000001) 'negative source safety value preserved'
    Assert-True (@($setup.Warnings | Where-Object {$_ -match 'negative'}).Count -eq 1) 'negative value flagged for review'
    Assert-Equal (Get-CtxVariableMeaning 5 'classic') 'CB jaw length' 'classic R8[05] CB jaws'
    Assert-Equal (Get-CtxVariableMeaning 11 'classic') 'Front stock allowance' 'classic R8[11] front stock'
    $native=[IO.File]::ReadAllText($studioModule)
    Assert-True ($native.Contains("$([char]36)grid.Columns.Add('Value','Value')")) 'variable grid does not label all machine values mm'
}
Test-Case 'classic source assignment comments do not imply active CTX formulas' {
    $setup=Read-CtxTransferSetupText "I_R8[05]=48.15`nI_R8[20]=10 ; pression lunette`nI_R8[09]=41.8`nI_R8[13]=16`nI_R8[14]=-11.9`n; ZMW_1=I_R8[20]" 'comments'
    Assert-Equal $setup.Mode 'classic' 'do not read formula family from comments'
    Assert-Equal (Get-CtxVariableMeaning 7 'classic') 'Cut-off entry diameter' 'classic R8[07] meaning'
}

Write-Host "`nCAM technology and PDM manufacturer provenance" -ForegroundColor Cyan
Test-Case 'Strategy compensation method and localized machining direction are extracted exactly' {
    $rows=@(
        [pscustomobject]@{Name='Méthode de compensation';SimpleName='CompensationMethod';FullName='CompensationMethod@Other|NCOperation';DisplayValue='Autre';InvariantValue=''},
        [pscustomobject]@{Name='Méthode de compensation';SimpleName='CompensationMethod';FullName='CompensationMethod@Strategy|NCOperation';DisplayValue='Corrigé';InvariantValue=''},
        [pscustomobject]@{Name='Sens d''usinage';SimpleName='MachiningDirection';FullName='MachiningDirection@Strategy|NCOperation';DisplayValue='Avalant';InvariantValue=''},
        [pscustomobject]@{Name='Diamètre de correction';SimpleName='CompensationDiameter';FullName='CompensationDiameter@Strategy|NCOperation';DisplayValue='=20,05mm';InvariantValue=''},
        [pscustomobject]@{Name='Envoi du code de compensation';SimpleName='UseCompensationCode';FullName='UseCompensationCode@Strategy|NCOperation';DisplayValue='True';InvariantValue=''},
        [pscustomobject]@{Name='Trajectoire sans ajout de raccord';SimpleName='WithoutExtraFillet';FullName='WithoutExtraFillet@Strategy|NCOperation';DisplayValue='True';InvariantValue=''}
    )
    $tech=Get-CamOperationTechnology $rows
    Assert-Equal $tech.MethodeCompensation 'Corrigé' 'Strategy has priority over unrelated method'
    Assert-Equal $tech.SensUsinage 'Avalant' 'localized machining sense'
    Assert-Equal $tech.DiametreCorrection '=20,05mm' 'raw correction diameter expression'
    Assert-Equal $tech.CodeCompensation 'Oui' 'localized compensation code option'
    Assert-Equal $tech.TrajectoireSansRaccord 'Oui' 'localized no-extra-fillet option'
    Assert-True ($tech.Sources -match 'CompensationMethod@Strategy') 'native field provenance retained'
}
Test-Case 'Unknown and ambiguous CAM technology values stay blank' {
    $empty=Get-CamOperationTechnology -Rows @()
    Assert-Equal $empty.MethodeCompensation '' 'missing must remain empty'
    $ambiguous=@(
        [pscustomobject]@{Name='Méthode de compensation';SimpleName='CompensationMethod';FullName='CompensationMethod@Strategy|NCOperation';DisplayValue='Corrected'},
        [pscustomobject]@{Name='Méthode de compensation';SimpleName='CompensationMethod';FullName='CompensationMethod@Strategy|NCOperation';DisplayValue='Other'}
    )
    $value=Get-CamOperationTechnology $ambiguous
    Assert-Equal $value.MethodeCompensation '' 'conflicting values must not be guessed'
}
Test-Case 'native TopSolid enum labels replace numeric compensation and direction codes' {
    # Fake the documented read-only CAM enum API; no version-specific 1/2 map.
    $provider=New-Object PSObject
    $provider | Add-Member -MemberType ScriptMethod -Name GetEnumTypeName -Value {
        param($parameterId)
        if($parameterId -eq 11){return 'Test.MachiningDirection'}
        if($parameterId -eq 22){return 'Test.CompensationMethod'}
        return ''
    }
    $provider | Add-Member -MemberType ScriptMethod -Name GetEnumValueNames -Value {
        param([string]$enumType,[bool]$localized)
        if(-not $localized){throw 'Must ask TopSolid for localized labels'}
        if($enumType -eq 'Test.MachiningDirection'){return @('Non défini','Opposition','Avalant')}
        if($enumType -eq 'Test.CompensationMethod'){return @('Aucune','Décalé','Corrigé')}
        return @()
    }
    $script:CamParameters=$provider;$script:CamEnumLabelsCache=@{}
    $rows=@(
        [pscustomobject]@{Name='Sens d''usinage';SimpleName='MachiningDirection';FullName='MachiningDirection@Strategy|NCOperation';DisplayValue='2';InvariantValue='2';ParameterId=11},
        [pscustomobject]@{Name='Méthode de compensation';SimpleName='CompensationMethod';FullName='CompensationMethod@Strategy|NCOperation';DisplayValue='2';InvariantValue='2';ParameterId=22},
        [pscustomobject]@{Name='Envoi du code de compensation';SimpleName='UseCompensationCode';FullName='UseCompensationCode@Strategy|NCOperation';DisplayValue='Faux';InvariantValue='False';ParameterId=33},
        [pscustomobject]@{Name='Diamètre de correction';SimpleName='CompensationDiameter';FullName='CompensationDiameter@Strategy|NCOperation';DisplayValue='Me.Diamètre de correction';InvariantValue='Me.Diamètre de correction';ParameterId=44}
    )
    try {
        $tech=Get-CamOperationTechnology $rows
        Assert-Equal $tech.SensUsinage 'Avalant' 'TopSolid enum localized direction'
        Assert-Equal $tech.MethodeCompensation 'Corrigé' 'TopSolid enum localized method'
        Assert-Equal $tech.CodeCompensation 'Non' 'localized false Boolean'
        Assert-Equal $tech.DiametreCorrection '—' 'unresolved expression is not a diameter'
        Assert-Equal $tech.RawValues.DiametreCorrection 'Me.Diamètre de correction' 'unmodified formula survives'
        Assert-True ($tech.Sources -match 'CompensationMethod@Strategy') 'parameter provenance recorded'
    } finally {$script:CamParameters=$null;$script:CamEnumLabelsCache=@{}}
}
Test-Case 'correction diameter uses native SmartReal length in SI and preserves the formula' {
    $provider=New-Object PSObject
    $provider | Add-Member -MemberType ScriptMethod -Name GetValue -Value {
        param($parameterId)
        return [pscustomobject]@{Type='Formula';UnitType='Length';Formula='Me.Diamètre de correction';Value=0.02005}
    }
    $script:CamParameters=$provider
    try {
        $row=[pscustomobject]@{Name='Diamètre de correction';SimpleName='CompensationDiameter';FullName='CompensationDiameter@Strategy|NCOperation';DisplayValue='Me.Diamètre de correction';InvariantValue='Me.Diamètre de correction';ParameterId=44;ParameterType='Real'}
        $tech=Get-CamOperationTechnology @($row)
        Assert-True ($tech.DiametreCorrection -match '^20[.,]05 mm$') 'native 0.02005 m rendered as 20.05 mm'
        Assert-Equal $tech.CorrectionReadback.Status 'Resolved' 'native numeric read succeeded'
        Assert-Equal $tech.RawValues.DiametreCorrection 'Me.Diamètre de correction' 'native expression preserved'
    } finally {$script:CamParameters=$null}
}
Test-Case 'turning compensation radius is read independently of diameter' {
    $provider=New-Object PSObject
    $provider | Add-Member -MemberType ScriptMethod -Name GetValue -Value {
        param($parameterId)
        return [pscustomobject]@{Type='Formula';UnitType='Length';Formula='Me.RayonCoin';Value=0.0002}
    }
    $script:CamParameters=$provider
    try {
        $row=[pscustomobject]@{Name='Rayon de correction';SimpleName='CompensationRadius';FullName='CompensationRadius@Geometry|NCOperation';DisplayValue='Me.RayonCoin';InvariantValue='0.0002';ParameterId=44;ParameterType='Real'}
        $tech=Get-CamOperationTechnology @($row)
        Assert-True ($tech.RayonCorrection -match '^0[.,]2 mm$') 'native radius in mm, not doubled'
        Assert-Equal $tech.DiametreCorrection '' 'radius is not diameter'
        Assert-Equal $tech.RadiusCorrectionReadback.Status 'Resolved' 'readback available'
    } finally {$script:CamParameters=$null}
}
Test-Case 'unknown SmartReal value or non-length dimension never becomes a diameter' {
    $provider=New-Object PSObject
    $provider | Add-Member -MemberType ScriptMethod -Name GetValue -Value {
        param($parameterId)
        if($parameterId -eq 5){return [pscustomobject]@{Type='Formula';UnitType='Length';Formula='Me.Diam';Value=$null}}
        return [pscustomobject]@{Type='Basic';UnitType='Angle';Formula='';Value=0.02}
    }
    $script:CamParameters=$provider
    try {
        foreach($id in @(5,6)){
            $row=[pscustomobject]@{Name='Diamètre de correction';SimpleName='CompensationDiameter';FullName='CompensationDiameter@Strategy|NCOperation';DisplayValue='Me.Diam';InvariantValue='Me.Diam';ParameterId=$id;ParameterType='Real'}
            $tech=Get-CamOperationTechnology @($row)
            Assert-Equal $tech.DiametreCorrection '—' 'no false numeric diameter for unresolved or wrong unit'
            if($id -eq 5){Assert-Equal $tech.CorrectionReadback.Status 'NotEvaluated' 'formula is not evaluated'}
            else{Assert-Equal $tech.CorrectionReadback.Status 'UnexpectedUnit' 'wrong unit fails closed'}
        }
    } finally {$script:CamParameters=$null}
}
Test-Case 'Bound compensation diameter uses documented GetValueBoundValue readback' {
    $provider=New-Object PSObject
    $provider | Add-Member -MemberType ScriptMethod -Name GetValueBoundValue -Value {
        param($parameterId)
        return [pscustomobject]@{Type='Basic';UnitType='Length';Formula='';Value=-0.02005}
    }
    $script:CamParameters=$provider
    try{
        $row=[pscustomobject]@{Name='Diamètre de correction';SimpleName='CompensationDiameter';FullName='CompensationDiameter@Strategy|NCOperation';DisplayValue='Me.Diamètre';InvariantValue='Me.Diamètre';ParameterId=9;ParameterType='Bound'}
        $tech=Get-CamOperationTechnology @($row)
        Assert-True ($tech.DiametreCorrection -match '^-20[.,]05 mm$') 'negative bound value retains sign'
    }finally{$script:CamParameters=$null}
}
Test-Case 'undocumented numeric enum values remain explicitly unverified' {
    $script:CamParameters=$null
    $r=[pscustomobject]@{Name='Méthode de compensation';SimpleName='CompensationMethod';FullName='CompensationMethod@Strategy|NCOperation';DisplayValue='1';InvariantValue='1';ParameterId=2}
    $tech=Get-CamOperationTechnology @($r)
    Assert-Equal $tech.MethodeCompensation 'Code 1 ?' 'numeric mode cannot be guessed'
    Assert-Equal $tech.RawValues.MethodeCompensation '1' 'native code kept'
}
Test-Case 'CAM Inspector is read-only, document-scoped and keeps original parameters' {
    $source=[IO.File]::ReadAllText($mainScript)
    $begin=$source.IndexOf('function Get-CamSelectedInspectorSnapshot {')
    $end=$source.IndexOf('function Export-CamSelectedInspectorSnapshot {',$begin)
    Assert-True ($begin -ge 0 -and $end -gt $begin) 'inspector source located'
    $body=$source.Substring($begin,$end-$begin)
    Assert-True ($body.Contains('Test-SameCamRow $row $script:CamInspectedRow')) 'inspected CAM identity required'
    Assert-True ($body.Contains('$script:CamCurrentOperations')) 'scoped operation list used'
    Assert-True ($body.Contains('$script:CamCurrentTools')) 'scoped operation-linked tool list used'
    Assert-True ($body.Contains('fullName=[string]$r.FullName')) 'all native operation parameter names kept'
    Assert-True (-not $body.Contains('GetTools(')) 'no mounted foreign tool inventory read'
    Assert-True (-not $body.Contains('SetValue(') -and -not $body.Contains('EndModification(')) 'no TopSolid mutation'
}
Test-Case 'Component manufacturer and reference keep own PDM identity' {
    $tool=[pscustomobject]@{ToolNumber='T8';PdmName='Montage';ComponentToolText=@'
COMPONENT: Plaquette VBMT | PDM 100
COMPONENT PART NUMBER: IN-123
COMPONENT MANUFACTURER: Sandvik
COMPONENT MANUFACTURER PN: VBMT-160404
COMPONENT: Porte-outil | PDM 200
COMPONENT MANUFACTURER: Seco
COMPONENT MANUFACTURER PN: SVJBR-2525
'@}
    $rows=@(Get-TsmComponentParameterRows $tool)
    Assert-Equal @($rows).Count 5 'raw component manufacturer rows'
    Assert-Equal (@($rows | Where-Object {$_.Composant -match 'Plaquette VBMT' -and $_.Parametre -eq 'MANUFACTURER PN'})[0].ValeurTopSolid) 'VBMT-160404' 'insert source'
    Assert-Equal (@($rows | Where-Object {$_.Composant -match 'Porte-outil' -and $_.Parametre -eq 'MANUFACTURER PN'})[0].ValeurTopSolid) 'SVJBR-2525' 'holder source'
}

Write-Host "`nSource guards" -ForegroundColor Cyan
$source = [IO.File]::ReadAllText($mainScript)
Test-Case 'no automatic-variable misuse: $matches is never assigned' {
    Assert-True (-not [regex]::IsMatch($source, '(?m)^\s*\$matches\s*=')) '$matches assigned as a plain variable'
}
Test-Case 'no unlogged empty catch blocks remain (except documented ones)' {
    $empties = @($ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.CatchClauseAst] -and $n.Body.Statements.Count -eq 0 -and $n.Body.Extent.Text -eq '{}' }, $true))
    Assert-Equal $empties.Count 0 'empty catch count'
}
Test-Case 'PdmObjectId is never built from text outside the guarded helpers' {
    $bad = [regex]::Matches($source, '(?i)New-Object\s+TopSolid\.Kernel\.Automating\.PdmObjectId[^\r\n]*(\$name|\$row\.Name|\$pdmRaw)')
    Assert-Equal $bad.Count 0 'unsafe construction'
}
Test-Case 'no operator is swallowed as a command parameter (e.g. "Func $x -split ..." / "Func $a -or Func $b")' {
    $ops = 'split','join','replace','match','notmatch','like','notlike','contains','notcontains','in','notin','is','isnot','as','and','or','not','f','csplit','isplit','ireplace','creplace'
    $cmds = @($ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.CommandAst] }, $true))
    $bad = @()
    foreach ($c in $cmds) {
        foreach ($el in $c.CommandElements) {
            if ($el -is [System.Management.Automation.Language.CommandParameterAst] -and ($ops -contains $el.ParameterName.ToLowerInvariant())) {
                $bad += ('line {0}: {1}' -f $c.Extent.StartLineNumber, $c.GetCommandName())
            }
        }
    }
    Assert-Equal $bad.Count 0 ('swallowed operators: ' + ($bad -join '; '))
}
Test-Case 'Read-NcFileText really splits into lines (4 call sites fixed in v9.17.7)' {
    $tmp = Join-Path ([IO.Path]::GetTempPath()) ('tsm-lines-' + [guid]::NewGuid().ToString('N') + '.mpf')
    $fixture = 'MAG=1', 'PL=1 ID="A"', 'PL=2 ID="B"', 'M30'
    [IO.File]::WriteAllText($tmp, ($fixture -join "`r`n"))
    $tools = @(Read-SiemensWpdToolTable $tmp)
    Remove-Item -LiteralPath $tmp -Force
    Assert-Equal $tools.Count 2 'tools parsed from a multi-line 1_3 table'
}
Test-Case 'single version source of truth' {
    Assert-True ($source -match "\`$script:AppVersion = '\d+\.\d+\.\d+'") 'AppVersion constant present'
    Assert-True (-not [regex]::IsMatch($source, "Text = 'TopSolid Tools Manager v\d")) 'no hard-coded version in window title'
}

Write-Host "`nPortable workshop report / PDM safety" -ForegroundColor Cyan
Test-Case 'New-DocumentRow refuses an unrelated object (not only text/numbers)' {
    Assert-Equal (New-DocumentRow ([pscustomobject]@{Id=12;Name='fake'}) 'project/path') $null 'unsafe object'
    Assert-Equal (New-DocumentRow 'Tool Name' 'project/path') $null 'unsafe string'
}
Test-Case 'explicit OP10/OP20 phase grouping, no guessed phase from L1000' {
    Assert-Equal (Get-GammePhase ([pscustomobject]@{Program='OP10';CamDocument='CAM';Description='Roughing'})) 'OP10' 'OP10'
    Assert-Equal (Get-GammePhase ([pscustomobject]@{Program='L1000';CamDocument='CAM OP20';Description='Finishing'})) 'OP20' 'OP20'
    Assert-Equal (Get-GammePhase ([pscustomobject]@{Program='L1000';CamDocument='CAM';Description='Roughing'})) 'Programme : L1000' 'no inferred OP number'
}
Test-Case 'ambiguous T number never reuses the wrong tool thumbnail' {
    $t1=[pscustomobject]@{ ToolNumber='12';PdmId='a';PdmName='Cutter A' }
    $t2=[pscustomobject]@{ ToolNumber='12';PdmId='b';PdmName='Cutter B' }
    Assert-Equal (Get-GammeMatchingToolIndex ([pscustomobject]@{ ToolNumber='12';ToolPdmId='';ToolPdm='' }) @($t1,$t2)) -1 'ambiguous T'
    Assert-Equal (Get-GammeMatchingToolIndex ([pscustomobject]@{ ToolNumber='12';ToolPdmId='b';ToolPdm='Cutter B' }) @($t1,$t2)) 1 'PDM ID wins'
    Assert-Equal (Get-GammeMatchingToolIndex ([pscustomobject]@{ ToolNumber='12';ToolPdmId='other';ToolPdm='Cutter A' }) @($t1,$t2)) -1 'unknown PDM ID cannot fall back to T'
}
Test-Case 'gamme + tool list export is offline, escapes HTML, and links existing thumbnails' {
    $out=Join-Path ([IO.Path]::GetTempPath()) ('tsm-gamme-' + [guid]::NewGuid().ToString('N'))
    try {
        [void](New-Item -ItemType Directory -Path (Join-Path $out 'thumbs') -Force)
        [IO.File]::WriteAllBytes((Join-Path $out 'thumbs/tool-001.png'),[byte[]]@(137,80,78,71))
        $tool=[pscustomobject]@{ ToolNumber='12';PdmId='abc';PdmName='Cutter <A>';ToolType='End mill';DiameterMm=12;CutLengthMm=25;ShankMm=12;ToolingSystem='HSK';OperationCount=2;Programs='OP10, OP20';PartNumber='ref-12' }
        $op1=[pscustomobject]@{ Program='OP10';CamDocument='CAM';Description='Roughing <part>';Index=1;Part='Part';WCS='G54';ToolPdmId='abc';ToolPdm='Cutter <A>';ToolNumber='12';ToolDiameter=12;Vc=120;RPM=3200;Vf=620;Fz=0.05;Ap=2;Ae=6;Coolant='On';UpToDate=$true }
        $op2=$op1.PSObject.Copy();$op2.Program='OP20';$op2.Index=2;$op2.Description='Finishing';$op2.WCS='G55'
        $data=[pscustomobject]@{ Project='Demo <unsafe>';Machines=@('Hermle');Parts=@('Part');Tools=@($tool);Operations=@($op1,$op2) }
        $result=New-PortableCamGamme -Data $data -OutputRoot $out
        Assert-Equal $result.Phases 2 'phase count'
        Assert-Equal $result.Operations 2 'operation count'
        foreach($fn in @('Gamme-Usinage.html','Liste-Outils.html','gamme-operations.csv','gamme-tools.csv')) {
            Assert-True (Test-Path -LiteralPath (Join-Path $out $fn)) "export $fn"
        }
        $html=[IO.File]::ReadAllText((Join-Path $out 'Gamme-Usinage.html'))
        Assert-True ($html.Contains('OP10') -and $html.Contains('OP20')) 'OP10 and OP20'
        Assert-True ($html.Contains('Demo &lt;unsafe&gt;') -and $html.Contains('Roughing &lt;part&gt;')) 'HTML escaping'
        Assert-True ($html.Contains('thumbs/tool-001.png')) 'existing preview used'
        Assert-Equal @((Import-Csv -LiteralPath (Join-Path $out 'gamme-operations.csv'))).Count 2 'CSV operations'
    } finally {
        if (Test-Path -LiteralPath $out) { Remove-Item -LiteralPath $out -Recurse -Force }
    }
}

Test-Case 'compact OP20 report groups multiple WCS under a single phase heading' {
    $out=Join-Path ([IO.Path]::GetTempPath()) ('tsm-compact-' + [guid]::NewGuid().ToString('N'))
    try {
        [void](New-Item -ItemType Directory -Path (Join-Path $out 'thumbs') -Force)
        [IO.File]::WriteAllBytes((Join-Path $out 'thumbs/tool-001.png'),[byte[]]@(137,80,78,71))
        $tool=[pscustomobject]@{ToolNumber='10';PdmId='tool1';PdmName='Foret & fraise';ToolType='Twist Drill';DiameterMm=12;CutLengthMm=25;ShankMm=16;ToolingSystem='VDI 40';Manufacturer='Brand';ManufacturerPartNumber='REF 123';PartNumber='PART-X';OperationCount=3;Programs='OP20'}
        $ops=@()
        foreach ($i in 1..3) {
            $ops += [pscustomobject]@{ Program='Programme1';CamDocument='OP20_foo';Description=('[{0}: Usinage par le flanc Répétition 2 - {1}]' -f $i,$i);Index=$i;Part='Pièce';WCS=('Posage '+($i+4));ToolPdmId='tool1';ToolPdm='Foret & fraise';ToolNumber='10';ToolDiameter=12;Vc=150;RPM=3979;Vf=$null;Fz=$null;Ap=0;Ae=0;Coolant='On';UpToDate=$true;Passes=1 }
        }
        $result=New-PortableCamGamme -Data ([pscustomobject]@{Project='Projet & Usine';Machines=@('CNC');Parts=@('P');Tools=@($tool);Operations=$ops}) -OutputRoot $out
        Assert-Equal $result.Phases 1 'one OP20 phase'
        Assert-Equal $result.Operations 3 '3 operations'
        $html=[IO.File]::ReadAllText((Join-Path $out 'Gamme-Usinage.html'))
        $toolHtml=[IO.File]::ReadAllText((Join-Path $out 'Liste-Outils.html'))
        Assert-Equal ([regex]::Matches($html,'<h2>OP20</h2>').Count) 1 'no duplicated OP20 heading'
        Assert-Equal ([regex]::Matches($html,'class="wcs-band"').Count) 3 'three WCS bands'
        Assert-True ($html.Contains('Origine / WCS Posage 5') -and $html.Contains('Origine / WCS Posage 7')) 'three separate setups'
        Assert-Equal (Get-GammeShortDescription '[1: Usinage par le flanc Répétition 2 - 1]') 'Usinage par le flanc Répétition 2 - 1' 'native label prefix removed'
        # Check the VISIBLE operation cell, not its full original tooltip.
        # HTML encoders are allowed to represent accented letters using entities.
        # Verify the rendered VISIBLE cell rather than its encoded bytes or tooltip.
        $visible = [regex]::Match($html,'(?s)<td class="num"><b>1</b></td><td class="opname"[^>]*><b>(.*?)</b>')
        Assert-True $visible.Success 'first visible operation cell exists'
        Assert-Equal ([System.Net.WebUtility]::HtmlDecode($visible.Groups[1].Value)) 'Usinage par le flanc Répétition 2 - 1' 'operation number not duplicated in visible name'
        Assert-True ($html.Contains('Projet &amp; Usine') -and $html.Contains('Foret &amp; fraise')) 'safe html'
        Assert-True ($toolHtml.Contains('class="tool-grid"') -and $toolHtml.Contains('Brand') -and $toolHtml.Contains('REF 123')) 'tool card with reference'
        Assert-True ($toolHtml.Contains('thumbs/tool-001.png') -and $toolHtml.Contains('tool-table-block')) 'thumb and table both present'
        Assert-Equal @((Import-Csv -LiteralPath (Join-Path $out 'gamme-operations.csv'))).Count 3 'full operation CSV retained'
    } finally { if (Test-Path -LiteralPath $out) { Remove-Item -LiteralPath $out -Recurse -Force } }
}
Test-Case 'CAM reports preserve operation calls across WCS revisits and order tools by first use' {
    $out = Join-Path ([IO.Path]::GetTempPath()) ('tsm-sequence-' + [guid]::NewGuid().ToString('N'))
    try {
        [void](New-Item -ItemType Directory -Path $out -Force)
        [void](New-Item -ItemType Directory -Path (Join-Path $out 'thumbs') -Force)
        [IO.File]::WriteAllBytes((Join-Path $out 'thumbs/tool-004.png'),[byte[]]@(137,80,78,71))
        # Deliberately T-sorted input; FIRST USE is T9, T2, then T7; T1 never used.
        $tools = @(
            [pscustomobject]@{ToolNumber='1';PdmId='p1';PdmName='Never used';OperationCount=0},
            [pscustomobject]@{ToolNumber='2';PdmId='p2';PdmName='Second tool';OperationCount=1},
            [pscustomobject]@{ToolNumber='7';PdmId='p7';PdmName='Third tool';OperationCount=1},
            [pscustomobject]@{ToolNumber='9';PdmId='p9';PdmName='First tool';OperationCount=2}
        )
        $ops = @(
            [pscustomobject]@{CamDocument='OP10_cam';Program='P1';Index=30;Description='SEQ_FIRST';Name='first';ToolNumber='9';ToolPdmId='p9';ToolPdm='First tool';WCS='G54';UpToDate=$true},
            [pscustomobject]@{CamDocument='OP10_cam';Program='P1';Index=10;Description='SEQ_SECOND';Name='second';ToolNumber='2';ToolPdmId='p2';ToolPdm='Second tool';WCS='G55';UpToDate=$true},
            [pscustomobject]@{CamDocument='OP10_cam';Program='P1';Index=40;Description='SEQ_THIRD';Name='third';ToolNumber='9';ToolPdmId='p9';ToolPdm='First tool';WCS='G54';UpToDate=$true},
            [pscustomobject]@{CamDocument='OP10_cam';Program='P1';Index=20;Description='SEQ_FOURTH';Name='fourth';ToolNumber='7';ToolPdmId='p7';ToolPdm='Third tool';WCS='G54';UpToDate=$true}
        )
        $data=[pscustomobject]@{Project='Sequence test';Machines=@();Parts=@();Documents=@();Tools=$tools;Operations=$ops}
        [void](New-PortableCamGamme -Data $data -OutputRoot $out)
        $html=[IO.File]::ReadAllText((Join-Path $out 'Gamme-Usinage.html'))
        $gallery=[IO.File]::ReadAllText((Join-Path $out 'Liste-Outils.html'))
        Assert-Equal ([regex]::Matches($html,'class="wcs-band"').Count) 3 'G54/G55/G54 blocks not regrouped'
        Assert-True ($html.IndexOf('SEQ_FIRST') -lt $html.IndexOf('SEQ_SECOND') -and $html.IndexOf('SEQ_SECOND') -lt $html.IndexOf('SEQ_THIRD') -and $html.IndexOf('SEQ_THIRD') -lt $html.IndexOf('SEQ_FOURTH')) 'CAM execution listing order, not numeric Index'
        $positions = @('T9','T2','T7','T1') | ForEach-Object { $gallery.IndexOf('data-tool-card data-tool-number="' + $_ + '"') }
        Assert-True ($positions[0] -ge 0 -and $positions[0] -lt $positions[1] -and $positions[1] -lt $positions[2] -and $positions[2] -lt $positions[3]) 'tools first use then unmatched'
        $firstCardEnd = $gallery.IndexOf('</article>', $positions[0])
        Assert-True ($gallery.Substring($positions[0], $firstCardEnd - $positions[0]).Contains('thumbs/tool-004.png')) 'first-used T9 keeps original PDM thumbnail index'
        $operationRows = @(Import-Csv -LiteralPath (Join-Path $out 'gamme-operations.csv'))
        Assert-Equal (($operationRows | ForEach-Object { $_.OrdreExport }) -join ',') '1,2,3,4' 'gamme operation ordinals'
        Assert-Equal (($operationRows | ForEach-Object { $_.T }) -join ',') '9,2,9,7' 'gamme operation T sequence'
        $toolRows = @(Import-Csv -LiteralPath (Join-Path $out 'gamme-tools.csv'))
        Assert-Equal (($toolRows | ForEach-Object { $_.T }) -join ',') '9,2,7,1' 'gamme tools first use sequence'
        Assert-Equal (($toolRows | ForEach-Object { $_.PremierAppel }) -join ',') '1,2,4,' 'unmatched tool rank left empty'
        [void](New-TsmStructuredCamExports -Data $data -OutputRoot $out)
        $spreadsheetOperations = @(Import-Csv -LiteralPath (Join-Path $out 'topsolid-operations.csv') -Delimiter ';')
        $spreadsheetTools = @(Import-Csv -LiteralPath (Join-Path $out 'topsolid-outils.csv') -Delimiter ';')
        Assert-Equal (($spreadsheetOperations | ForEach-Object { $_.OrdreExport }) -join ',') '1,2,3,4' 'structured operation ordinals'
        Assert-Equal (($spreadsheetTools | ForEach-Object { $_.T }) -join ',') '1,2,7,9' 'structured tool numeric order'
        Assert-Equal (($spreadsheetTools | ForEach-Object { $_.PremierAppel }) -join ',') ',2,4,1' 'structured first-use rank preserved with numeric order'
    } finally { if (Test-Path -LiteralPath $out) { Remove-Item -LiteralPath $out -Recurse -Force } }
}
Test-Case 'phase runs keep interleaved programs in original order' {
    $ops = @(
        [pscustomobject]@{CamDocument='OP10';Program='P1';WCS='G54'},
        [pscustomobject]@{CamDocument='OP20';Program='P2';WCS='G55'},
        [pscustomobject]@{CamDocument='OP10';Program='P1';WCS='G54'}
    )
    $runs = @(Get-GammePhaseRuns -Operations $ops)
    Assert-Equal $runs.Count 3 'three contiguous program runs'
    Assert-Equal (($runs | ForEach-Object { $_.Name }) -join ',') 'OP10,OP20,OP10' 'interleaved program order'
    # Same OP phase in consecutive CAM documents still gets one header, but
    # WCS runs remain split by CAM/program even if the WCS names match.
    $adjacent = @(
        [pscustomobject]@{CamDocument='OP20_A';Program='P1';WCS='G54'},
        [pscustomobject]@{CamDocument='OP20_B';Program='P2';WCS='G54'}
    )
    $adjacentPhaseRuns = @(Get-GammePhaseRuns -Operations $adjacent)
    $adjacentWcsRuns = @(Get-GammeWcsRuns -Operations $adjacent)
    Assert-Equal $adjacentPhaseRuns.Count 1 'single OP20 heading across adjacent CAM documents'
    Assert-Equal $adjacentWcsRuns.Count 2 'distinct program/Doc WCS runs'
}

Test-Case 'compact operation labels preserve the full name in data' {
    Assert-Equal (Get-GammeShortDescription '[12: Surfaçage 2]') 'Surfaçage 2' 'display only'
    Assert-Equal (Get-GammeShortDescription 'Roughing operation') 'Roughing operation' 'no unwanted truncation'
}

Write-Host "`nTool gallery / duplicate UI controls" -ForegroundColor Cyan
Test-Case 'missing dimensions do not produce dangling units or fake numbers' {
    Assert-Equal (Format-GammeToolSpec 'Ø' $null 'mm') '' 'null size'
    Assert-Equal (Format-GammeToolSpec 'Lc' '' 'mm') '' 'empty size'
    Assert-True ((Format-GammeToolSpec 'Ø' 12 'mm').Contains('<strong>12 mm</strong>')) 'real diameter'
    Assert-True ((Format-GammeToolSpec 'Ø' 0 'mm').Contains('<strong>0 mm</strong>')) 'real zero remains'
    Assert-True ((Format-GammeToolSpec 'Name' '<unsafe>').Contains('&lt;unsafe&gt;')) 'escaped field'
}
Test-Case 'offline cards and table use exclusive views' {
    $out=Join-Path ([IO.Path]::GetTempPath()) ('tsm-gallery-' + [guid]::NewGuid().ToString('N'))
    try {
        [void](New-Item -ItemType Directory -Path $out -Force)
        $one=[pscustomobject]@{ ToolNumber='T9';PdmId='123';PdmName='Tourner <&>';ToolType='Tournage';
            DiameterMm=$null;CutLengthMm=$null;ShankMm=$null;ToolingSystem='VDI';Manufacturer='';
            ManufacturerPartNumber='';PartNumber='';OperationCount=1;Programs='OP20' }
        [void](New-PortableCamGamme -Data ([pscustomobject]@{Project='Demo';Machines=@();Parts=@();Tools=@($one);Operations=@()}) -OutputRoot $out)
        $html=[IO.File]::ReadAllText((Join-Path $out 'Liste-Outils.html'))
        Assert-True ($html.Contains('id="tools-cards"') -and $html.Contains('id="tools-table" class="tool-table-block is-hidden"')) 'single visible view initially'
        Assert-True ($html.Contains('id="show-cards"') -and $html.Contains('id="show-table"') -and $html.Contains('id="tools-search"')) 'view controls'
        Assert-True ($html.Contains('data-missing-ref="true"') -and $html.Contains('Sans référence')) 'missing reference identified'
        Assert-True ($html.Contains('Tourner &lt;&amp;&gt;')) 'HTML escaped'
        Assert-True (-not $html.Contains('> mm</strong>')) 'no missing numeric units'
        Assert-True (-not $html.Contains('Afficher / masquer le tableau complet')) 'obsolete toggle removed'
        Assert-True (-not $html.Contains('http://') -and -not $html.Contains('https://')) 'offline document'
    } finally { if (Test-Path -LiteralPath $out) { Remove-Item -LiteralPath $out -Recurse -Force } }
}
Test-Case 'redundant toolbar shortcuts removed without affecting inspector actions' {
    $mainSource=[IO.File]::ReadAllText($mainScript)
    Assert-True (-not $mainSource.Contains('$btnGoNc = New-Object') -and -not $mainSource.Contains('$btnSelfTest = New-Object')) 'duplicate shortcuts removed'
    Assert-True ($mainSource.Contains('Open PDM in CAM') -and $mainSource.Contains('CAM details')) 'PDM and CAM contexts labelled distinctly'
    Assert-True ($mainSource.Contains('$btnCamInspect.Add_Click(') -and $mainSource.Contains('$btnTestQuick.Add_Click(')) 'actual actions retained'
}

Write-Host "`nClean production-facing UI (static regression guards)" -ForegroundColor Cyan
Test-Case 'CAM workshop has two fixed grouped rows and one status footer' {
    $app=[IO.File]::ReadAllText($mainScript)
    Assert-True ($app.Contains('$tabLibrary.Text = ''Tools & STEP''') -and $app.Contains('$tabCam.Text = ''CAM Operations''')) 'short tab labels'
    Assert-True ($app.Contains('$script:Status = $script:UiBusyLabel')) 'one status footer'
    Assert-True (-not $app.Contains('$statusPanel = New-Object')) 'duplicate footer absent'
    Assert-True ($app.Contains('Set-TsmAdvancedRow $libraryLayout $toolbar2 1 $false')) 'library still compact'
    Assert-True ($app.Contains('Set-TsmAdvancedRow $ncLayout $ncBar2 1 $false')) 'NC still compact'
    Assert-True ($app.Contains('$camLayout.Controls.Add($camBarAdvanced,0,1)')) 'CAM grouped second row always available'
    Assert-True ($app.Contains('$lblProjectActions.Text=''PROJECT''') -and $app.Contains('$lblCamActions.Text=''CAM''')) 'project and CAM groups labelled'
    Assert-True (-not $app.Contains('$btnMoreCam.Add_Click(')) 'no CAM more toggle'
}
Test-Case 'expert CAM functions remain reachable without crowding main toolbar' {
    $app=[IO.File]::ReadAllText($mainScript)
    foreach ($eventName in @('btnAnalyzeAll','btnExportList','btnExportDetails','btnExportPkg','btnCopyId',
        'btnNcPackage','btnCtxSetup','btnSyncHtml','btnSyncCsv','btnLink','btnUnlink',
        'btnCamExportAll','btnCamOpen','btnCamInspect','btnCamEdit','btnCamAdvanced',
        'btnStepBuilder','btnAssemblyBuilder','btnCatalog')) {
        Assert-Equal ([regex]::Matches($app,[regex]::Escape('$' + $eventName + '.Add_Click(')).Count) 1 ('one handler for ' + $eventName)
    }
    Assert-True ($app.Contains('$toolbar1.Controls.Remove($action)') -and $app.Contains('$toolbar2.Controls.Add($action)')) 'library expert actions preserved'
    Assert-True ($app.Contains('$script:CamOpsGrid.ContextMenuStrip=$script:CamOpsMenu')) 'feed/speed editor via operation context menu'
    Assert-True ($app.Contains('$testBar.Controls.Add($btnCamAdvanced)')) 'CAM API available under Diagnostics'
    foreach ($hidden in @('btnCamExportAll','btnCamInspect','btnCamEdit')) {
        Assert-True (-not $app.Contains('$camBar.Controls.Add($'+$hidden+')')) ('not on toolbar: '+$hidden)
    }
}
Test-Case 'top-level named functions have one definition' {
    $named=@($ast.EndBlock.Statements | Where-Object { $_ -is [System.Management.Automation.Language.FunctionDefinitionAst] } | ForEach-Object { $_.Name.ToLowerInvariant() })
    Assert-Equal @($named | Select-Object -Unique).Count $named.Count 'unique top-level functions (local scoped helpers are fine)'
}
Test-Case 'compact Library exposes single browse, build, export, and preview actions' {
    $app=[IO.File]::ReadAllText($mainScript)
    Assert-True ($app.Contains('$toolbar1.Controls.Add($script:PdmGalleryModeButton)')) 'gallery button in primary row'
    Assert-True ($app.Contains('foreach ($action in @($btnStepBuilder,$btnCatalog))')) 'only primary STEP and catalog actions'
    Assert-True ($app.Contains('foreach ($action in @($script:AutoAnalyze,$script:Recursive))')) 'advanced settings outside main row'
    Assert-True ($app.Contains("@('btnLoad','Load folder')")) 'clear load-folder label'
    Assert-True ($app.Contains("@('btnAnalyzeVisible','Analyze shown')")) 'analyze distinct from loading'
    Assert-True ($app.Contains('$script:WorkflowHelp.SetToolTip($btnSearchBranch')) 'explicit recursive-search hint'
    Assert-True ($app.Contains('$toolbar1.Controls.SetChildIndex($btnMoreLibrary,7)') -and $app.Contains('$toolbar1.Controls.SetChildIndex($script:PdmGalleryModeButton,8)')) 'More and Gallery remain visible at high DPI'
}
Test-Case 'CAM and NC secondary actions keep real handlers and selected-only report' {
    $app=[IO.File]::ReadAllText($mainScript)
    Assert-True ($app.Contains('foreach ($action in @($btnCamProjects,$btnCamOpen))')) 'project actions grouped'
    Assert-True ($app.Contains('foreach ($action in @($btnCamRefresh,$btnCamVerify,$btnCamCollisions))')) 'CAM actions grouped'
    Assert-True ($app.Contains('$btnCamScan.Text=''Open + scan''') -and $app.Contains('$btnCamExport.Text=''Quick Excel (no Studio)...''') -and $app.Contains('$btnWorkshopDoc.Text=''Workshop Studio...''')) 'clear primary actions'
    Assert-True ($app.Contains('$workshopNative.Add_Click({Export-TsmWorkshopDocumentation})') -and $app.Contains('$camBar.Controls.Add($btnWorkshopDoc)')) 'Workshop Studio dossier action wired'
    Assert-True ($app.Contains('Get-TsmExcelWorkbookInventory $script:CamTemplatesFolder')) 'scan actual .xlsx folder'
    Assert-True ($app.Contains('Export-SelectedCamExcelReport')) 'one selected-CAM Excel report action wired'
    Assert-True ($app.Contains("@('Insert','Plaquette'") -and $app.Contains("@('Holder','Porte-outil'")) 'turning columns visible in Tools tab'
    Assert-True ($app.Contains('Export-SelectedCamProcess')) 'legacy selected process export preserved'
    Assert-True (-not $app.Contains('$camBar.Controls.Add($btnCamExportAll)')) 'whole project export removed from UI'
    Assert-True ($app.Contains('$btnNcView.Add_Click(') -and $app.Contains('$btnCtxSetup.Add_Click(')) 'NC preserved'
    foreach($action in @('btnCamProjects','btnCamScan','btnCamExport','btnCamOpen','btnCamRefresh','btnCamVerify','btnCamCollisions','btnNcScan','btnNcView','btnCtxSetup','btnCatalog','btnStepBuilder')) {
        Assert-Equal ([regex]::Matches($app,[regex]::Escape('$'+$action+'.Add_Click(')).Count) 1 ('one handler for '+$action)
    }
}
Test-Case 'built in WinForms grids are styled without external packages' {
    $app = [IO.File]::ReadAllText($mainScript)
    Assert-True ($app.Contains('function Set-TsmGridAppearance')) 'shared grid helper'
    Assert-True ($app.Contains('Set-TsmGridAppearance $workGrid')) 'helper is applied'
    Assert-True (-not $app.Contains('Install-Module ') -and -not $app.Contains('Import-Module MaterialSkin')) 'no UI package installation'
}

Write-Host "`nStructured TopSolid function / spreadsheet export" -ForegroundColor Cyan
$sampleToolFunctions = @'
FUNCTION: Système de fixation outil <ToolingShank_1>
  internal   : Fonction fournie 2
  occurrence : ToolingShank_1
  definition : Tooling Shank
  def PDM    : Système de fixation outil
  def PDM ID : 50_6a3bf5c3-631c-47a7-b281-ea0d9b6d7875&655361_502
    Function Use                   Enumeration    = Fournie
    ToolingSystemFrame             Frame          = <empty>
    ToolingSystemName              Text           = VDI
    ToolingSystemSize              Real           = 40 mm
FUNCTION: Foret hélicoïdal <Cutter_1>
  internal   : Provided Function 2
  occurrence : Cutter_1
  definition : Twist Drill
  def PDM    : Foret hélicoïdal
  def PDM ID : 50_6a3bf5c3-631c-47a7-b281-ea0d9b6d7875&655361_503
    CuttingToolMaterialCategory    Enumeration    = Carbure revêtu
    NumberOfToolTeeth              Integer        = 2
    FluteLength                    Real           = 12 mm
    TipAngle                       Real           = 2,443 rad / 140 deg
    CuttingDiameter                Real           = 2,12 mm
FUNCTION: Compensation outil <ToolOffset_1>
  occurrence : ToolOffset_1
  definition : Tool Offset
    Offset2d                       Real           = 0 mm
    OffsetDescription              Text           = Tip
FUNCTION: Compensation outil <ToolOffset_2>
  occurrence : ToolOffset_2
  definition : Tool Offset
    Offset2d                       Real           = 1,06 mm
    OffsetDescription              Text           = Top
'@
$structuredTool = [pscustomobject]@{
    ToolNumber='T3';PdmId='123';PdmName='Foret 2,12';Name='T3';MountedName='T3'
    PartNumber='REF-5';Manufacturer='ACME';ManufacturerPartNumber='MFR-2.12';Role='Cutter';ToolType='Twist Drill'
    DiameterMm=2.12;CutLengthMm=12;RadiusMm=$null;Teeth=2;ShankMm=6;ToolingSystem='VDI'
    Description='Foret';PdmParameterText='';PdmFunctionText=$sampleToolFunctions;AssemblyText=''
    OperationCount=1;Programs='OP10';CamDocuments='CAM';PdmIdObject=$null
}
Test-Case 'TopSolid functions retain original occurrences, IDs and all provided values' {
    $rows = @(Get-TsmFunctionRows $structuredTool)
    Assert-Equal (Get-TsmFunctionValue $rows 'ToolingSystemName') 'VDI' 'system'
    Assert-Equal (Get-TsmFunctionNumber $rows 'ToolingSystemSize') 40 'VDI size'
    Assert-Equal (Get-TsmFunctionNumber $rows 'TipAngle') 140 'angle in degrees'
    Assert-Equal (Get-TsmFunctionValue $rows 'CuttingToolMaterialCategory') 'Carbure revêtu' 'coating'
    Assert-Equal (Get-TsmToolOffset $rows 'Tip') 0 'tip offset'
    Assert-Equal (Get-TsmToolOffset $rows 'Top') 1.06 'top offset'
    Assert-True (@($rows | Where-Object { $_.Parametre -eq 'CuttingDiameter' -and $_.ValeurTopSolid -eq '2,12 mm' }).Count -eq 1) 'raw diameter retained'
    Assert-True (@($rows | Where-Object { $_.DefinitionPdmId -like '*655361_503' -and $_.Occurrence -eq 'Cutter_1' }).Count -gt 0) 'function definition PDM ID'
}
Test-Case 'turning insert, holder and orientation parameters retain source values' {
    $functions=@'
FUNCTION: External Turning Tool
  occurrence : Cutter_1
  definition : External Turning Tool
    ApproachAngle                 Real           = 1,658 rad / 95 deg
    LeftHand                      Boolean        = False
COMPONENT: CNMG 120408 | PDM 007
FUNCTION: Cutting Insert
  occurrence : Insert_1
  definition : Cutting Insert
    InsertDesignation             Text           = CNMG 120408
    NoseRadius                    Real           = 0,8 mm
    InsertThickness               Real           = 4,76 mm
'@
    $turnTool=[pscustomobject]@{
        ToolNumber='T12';PdmName='External Turning Tool';ToolType='External Turning Tool'
        PdmFunctionText=$functions;ComponentToolText=''
        PdmParameterText='';CamParameterText='HolderReference = PCLNR 2525 M12'
    }
    $rows=@(Get-TsmFunctionRows $turnTool)
    $turn=Get-TsmTurningValues $turnTool $rows
    Assert-Equal $turn.Plaquette 'CNMG 120408' 'insert designation'
    Assert-Equal $turn.RayonBec '0,8 mm' 'TopSolid nose radius, no guessed conversion'
    Assert-Equal $turn.AngleAttaque '1,658 rad / 95 deg' 'TopSolid approach angle'
    Assert-Equal $turn.EpaisseurPlaquette '4,76 mm' 'insert thickness'
    Assert-Equal $turn.PorteOutil 'PCLNR 2525 M12' 'holder reference from CAM occurrence'
    Assert-True (@($rows | Where-Object { $_.Composant -like '*CNMG*' -and $_.Parametre -eq 'InsertDesignation' }).Count -eq 1) 'component provenance preserved'
    Assert-Equal $turn.CorrecteurX '' 'missing X offset is not guessed'
    Assert-True ($turn.SourcesTournage -match 'NoseRadius') 'source audit available'
    Assert-Equal @(Get-TsmComponentParameterRows $turnTool).Count 0 'no invented component plain parameters'
}
Test-Case 'French turning labels are read without inventing dimensions' {
    $rows=@(
      [pscustomobject]@{Parametre='Rayon de bec';ValeurTopSolid='0,4 mm';Fonction='Outil de tournage';Composant='Insert_1'},
      [pscustomobject]@{Parametre='Angle de dépouille';ValeurTopSolid='7 deg';Fonction='Plaquette';Composant='Insert_1'},
      [pscustomobject]@{Parametre='Référence plaquette';ValeurTopSolid='VBMT 160404';Fonction='Plaquette';Composant='Insert_1'}
    )
    $tool=[pscustomobject]@{PdmParameterText='';CamParameterText='';ComponentToolText=''}
    $value=Get-TsmTurningValues $tool $rows
    Assert-Equal $value.RayonBec '0,4 mm' 'nose radius from localized TopSolid name'
    Assert-Equal $value.AngleDepouille '7 deg' 'clearance angle from localized name'
    Assert-Equal $value.Plaquette 'VBMT 160404' 'insert part code from localized name'
    Assert-Equal $value.CorrecteurZ '' 'no fabricated offset'
}
Test-Case 'CSV neutralizes spreadsheet formulas in supplier free text' {
    $out=Join-Path ([IO.Path]::GetTempPath()) ('tsm-safe-' + [guid]::NewGuid().ToString('N') + '.csv')
    try {
        $row = [pscustomobject][ordered]@{ Fabricant='=HYPERLINK("http://evil")';Reference='@bad';DiameterMm=2.12 }
        [void](Export-TsmStructuredCsv -Rows @($row) -Path $out)
        $r=@(Import-Csv -LiteralPath $out -Delimiter ';')[0]
        Assert-True $r.Fabricant.StartsWith("'=") 'formula protected'
        Assert-True $r.Reference.StartsWith("'@") 'at-sign protected'
        Assert-Equal $r.DiameterMm '2.12' 'machine-readable number'
    } finally { if (Test-Path -LiteralPath $out) { Remove-Item -LiteralPath $out -Force } }
}
Test-Case 'CAM structured XLSX/CSV exports include matched refs and stable sheets' {
    $out = Join-Path ([IO.Path]::GetTempPath()) ('tsm-sheet-' + [guid]::NewGuid().ToString('N'))
    try {
        [void](New-Item -ItemType Directory -Path $out -Force)
        $op = [pscustomobject]@{
            CamDocument='CAM';Program='OP10';Index=1;Name='Drill';Description='Forage';Part='Piece';WCS='G54'
            ToolNumber='T3';ToolPdm='Foret 2,12';ToolPdmId='123';ToolType='Twist Drill';ToolDiameter=2.12
            Vc=100;RPM=15000;Vf=600;Fz=0.02;Ap=3;Ae=2;Passes=1;Coolant='On';UpToDate=$true;Stock='OK'
            SensUsinage='Avalant';MethodeCompensation='Corrigé';DiametreCorrection='=20,05mm';CodeCompensation='True';TrajectoireSansRaccord='True';TechnologieSources='CompensationMethod@Strategy|NCOperation'
            Parameters='Cycle = G81'
        }
        $data=[pscustomobject]@{ Project='Demo';Documents=@();Tools=@($structuredTool);Operations=@($op) }
        $result=New-TsmStructuredCamExports -Data $data -OutputRoot $out
        Assert-Equal $result.FunctionParameters 13 'function parameters count'
        Assert-Equal @($result.Files).Count 9 'eight CSVs and one XLSX'
        $toolsCsv=@(Import-Csv -LiteralPath (Join-Path $out 'topsolid-outils.csv') -Delimiter ';')
        Assert-Equal $toolsCsv[0].Fabricant 'ACME' 'brand'
        Assert-Equal $toolsCsv[0].ReferenceFabricant 'MFR-2.12' 'reference'
        Assert-Equal $toolsCsv[0].OffsetTopMm '1.06' 'offset'
        $opsCsv=@(Import-Csv -LiteralPath (Join-Path $out 'topsolid-operations.csv') -Delimiter ';')
        Assert-Equal $opsCsv[0].Reference 'REF-5' 'matched tool reference'
        Assert-Equal $opsCsv[0].MethodeCompensation 'Corrigé' 'operation compensation method'
        Assert-Equal $opsCsv[0].DiametreCorrection "'=20,05mm" 'correction expression retained'
        Assert-Equal $opsCsv[0].SensUsinage 'Avalant' 'machining sense'
        $path=Join-Path $out 'TopSolid-CAM-Donnees.xlsx'
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        $zip=[IO.Compression.ZipFile]::OpenRead($path)
        try {
            Assert-True ($null -ne $zip.GetEntry('xl/worksheets/sheet8.xml')) 'eight worksheets'
            $stream=$zip.GetEntry('xl/workbook.xml').Open();$reader=New-Object IO.StreamReader($stream)
            try { $book=[xml]$reader.ReadToEnd();Assert-Equal @($book.workbook.sheets.sheet).Count 8 'workbook sheets' }
            finally { $reader.Dispose();$stream.Dispose() }
        } finally { $zip.Dispose() }
    } finally { if (Test-Path -LiteralPath $out) { Remove-Item -LiteralPath $out -Recurse -Force } }
}


Test-Case 'CAM XLSX embeds the same native PDM tool picture in Tools and Operations' {
    $out = Join-Path ([IO.Path]::GetTempPath()) ('tsm-image-xlsx-' + [guid]::NewGuid().ToString('N'))
    try {
        [void](New-Item -ItemType Directory -Path (Join-Path $out 'thumbs') -Force)
        # A valid 1x1 PNG is sufficient to exercise the XLSX image/drawing relationships.
        $pixel = [Convert]::FromBase64String('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+/hAAAAABJRU5ErkJggg==')
        [IO.File]::WriteAllBytes((Join-Path $out 'thumbs/tool-001.png'), $pixel)
        $op = [pscustomobject]@{
            CamDocument='CAM';Program='OP10';Index=1;Name='Drilling';Description='Drilling';Part='Part';WCS='G54'
            ToolNumber='T3';ToolPdm='Foret 2,12';ToolPdmId='123';ToolType='Drill';ToolDiameter=2.12
        }
        # Identical T number but different/unknown PDM ID MUST NOT inherit the picture.
        $wrong = [pscustomobject]@{
            CamDocument='CAM';Program='OP10';Index=2;Name='Unknown tool';Description='Unknown';Part='Part';WCS='G54'
            ToolNumber='T3';ToolPdm='Foret 2,12';ToolPdmId='NO_MATCH';ToolType='Drill';ToolDiameter=2.12
        }
        $data = [pscustomobject]@{Project='Picture test';Documents=@();Tools=@($structuredTool);Operations=@($op,$wrong)}
        [void](New-TsmStructuredCamExports -Data $data -OutputRoot $out)
        $operationCsv = @(Import-Csv -LiteralPath (Join-Path $out 'topsolid-operations.csv') -Delimiter ';')
        Assert-Equal $operationCsv[0].ApercuOutil 'thumbs/tool-001.png' 'matched PDM preview exported'
        Assert-Equal $operationCsv[1].ApercuOutil '' 'unknown PDM ID never receives a guessed image'
        $workbookPath = Join-Path $out 'TopSolid-CAM-Donnees.xlsx'
        $zip = [System.IO.Compression.ZipFile]::OpenRead($workbookPath)
        try {
            Assert-True ($null -ne $zip.GetEntry('xl/media/image1.png')) 'native PNG packaged inside workbook'
            Assert-True ($null -ne $zip.GetEntry('xl/drawings/drawing1.xml')) 'Operations drawing exists'
            Assert-True ($null -ne $zip.GetEntry('xl/drawings/drawing2.xml')) 'Outils drawing exists'
            Assert-True ($null -ne $zip.GetEntry('xl/worksheets/_rels/sheet1.xml.rels')) 'Operations worksheet relationship exists'
            Assert-True ($null -ne $zip.GetEntry('xl/worksheets/_rels/sheet2.xml.rels')) 'Outils worksheet relationship exists'
            Assert-True ($null -eq $zip.GetEntry('xl/media/image2.png')) 'same PNG deduplicated across both sheets'
            $stream=$zip.GetEntry('xl/drawings/drawing1.xml').Open();$reader=New-Object IO.StreamReader($stream)
            try {
                $drawingXml=$reader.ReadToEnd()
                Assert-Equal ([regex]::Matches($drawingXml,'<xdr:pic>').Count) 1 'only the matched operation gets a picture'
            } finally { $reader.Dispose();$stream.Dispose() }
            $stream=$zip.GetEntry('xl/drawings/drawing2.xml').Open();$reader=New-Object IO.StreamReader($stream)
            try { Assert-Equal ([regex]::Matches($reader.ReadToEnd(),'<xdr:pic>').Count) 1 'tool picture embedded' }
            finally { $reader.Dispose();$stream.Dispose() }
        } finally { $zip.Dispose() }
    } finally { if (Test-Path -LiteralPath $out) { Remove-Item -LiteralPath $out -Recurse -Force } }
}
Test-Case 'CAM XLSX ignores incomplete thumbnail data' {
    $out = Join-Path ([IO.Path]::GetTempPath()) ('tsm-no-image-' + [guid]::NewGuid().ToString('N'))
    try {
        [void](New-Item -ItemType Directory -Path (Join-Path $out 'thumbs') -Force)
        [IO.File]::WriteAllBytes((Join-Path $out 'thumbs/tool-001.png'), [byte[]]@(137,80,78,71))
        Assert-True ($null -eq (Get-TsmPngPixelDimensions (Join-Path $out 'thumbs/tool-001.png'))) 'truncated PNG rejected'
        $data = [pscustomobject]@{Project='Picture test';Documents=@();Tools=@($structuredTool);Operations=@()}
        [void](New-TsmStructuredCamExports -Data $data -OutputRoot $out)
        $zip = [System.IO.Compression.ZipFile]::OpenRead((Join-Path $out 'TopSolid-CAM-Donnees.xlsx'))
        try { Assert-True ($null -eq $zip.GetEntry('xl/drawings/drawing2.xml')) 'broken image not embedded' }
        finally { $zip.Dispose() }
    } finally { if (Test-Path -LiteralPath $out) { Remove-Item -LiteralPath $out -Recurse -Force } }
}

Write-Host "`nNC code viewer and manual linking" -ForegroundColor Cyan
Test-Case 'NC viewer preserves program paths and de-duplicates channel choices' {
    $rootTest = Join-Path ([IO.Path]::GetTempPath()) ('tsm-ncviewer-' + [guid]::NewGuid().ToString('N'))
    try {
        [void](New-Item -ItemType Directory -Path $rootTest -Force)
        $p1=Join-Path $rootTest '1_0.MPF';$p2=Join-Path $rootTest '2_0.MPF';$tool=Join-Path $rootTest '1_3.MPF'
        [IO.File]::WriteAllText($p1,'N10 T=3');[IO.File]::WriteAllText($p2,'N20 T=4');[IO.File]::WriteAllText($tool,'TOOL TABLE')
        $pkg=[pscustomobject]@{Channel1File=$p1;Channel2File=$p2;SetupFile='';ToolFile=$tool;AdaptFile='';IndexFile=''}
        $rows=@([pscustomobject]@{File=$p1},[pscustomobject]@{File=$p2})
        $files=@(Get-NcViewerFiles -Package $pkg -Rows $rows -PreferredPath $p2)
        Assert-Equal $files.Count 3 'distinct source files'
        Assert-Equal $files[0].Path $p2 'selected source first'
        Assert-Equal (Get-NcViewerDefaultPath ([pscustomobject]@{ Nc=[pscustomobject]@{File=$p2} }) $pkg) $p2 'operation file preferred'
        Assert-Equal (Get-NcViewerDefaultPath $null $pkg) $p1 'channel one fallback'
        Assert-Equal (Read-NcFileText $p1) 'N10 T=3' 'real original file content'
    } finally { if (Test-Path -LiteralPath $rootTest) { Remove-Item -LiteralPath $rootTest -Recurse -Force } }
}
Test-Case 'NC linking rejects CAM documents but accepts real PDM tool' {
    $bad=Resolve-NcLinkCandidate ([pscustomobject]@{ Name='OP10.TopMillTurn';IsTool=$false;PdmId='CAM-DOC' }) 'Library'
    Assert-True (-not $bad.Valid) 'CAM documents cannot be linked as cutting tools'
    Assert-True ($bad.Reason -match 'CAM/document') 'actionable explanation'
    $good=Resolve-NcLinkCandidate ([pscustomobject]@{ Name='FR_12';IsTool=$true;PdmId='50_1234' }) 'Library'
    Assert-True $good.Valid 'actual library tool accepted'
    Assert-Equal $good.PdmId '50_1234' 'exact library id preserved'
}
Test-Case 'NC linking supports CAM Tools selection without falsely accepting missing ID' {
    $good=Resolve-NcLinkCandidate ([pscustomobject]@{ PdmName='TR_25';PdmId='50_4567' }) 'CAM'
    Assert-True $good.Valid 'CAM tool selection accepted'
    Assert-Equal $good.Name 'TR_25' 'label from CAM tool source'
    $bad=Resolve-NcLinkCandidate ([pscustomobject]@{PdmName='Broken';PdmId=''}) 'CAM'
    Assert-True (-not $bad.Valid) 'missing reference rejected'
}
Test-Case 'NC viewer source stays read-only, and operation double-click resolves source path' {
    $mainText=[IO.File]::ReadAllText($mainScript)
    $viewerText=[IO.File]::ReadAllText($ncViewModule)
    Assert-True ($viewerText.Contains('ReadOnly = $true')) 'read-only rich text box'
    Assert-True ($viewerText.Contains('Get-NcViewerDefaultPath')) 'program source path resolution'
    Assert-True ($viewerText.Contains('GetFirstCharIndexFromLine')) 'line number/goto support'
    Assert-True ($viewerText.Contains('External editor (copy)...') -and $viewerText.Contains('Select your preferred editor executable')) 'external editor choice'
    Assert-True ($mainText.Contains("'NC code'") -and $mainText.Contains('$btnNcView.Add_Click(')) 'open source control in NC tab'
    Assert-True ($mainText.Contains('Show-SelectedNcOperationDetails')) 'old operation details remain available'
}

Test-Case 'docked NC source ranges follow physical GROUP_BEGIN even with duplicate names' {
    $dir = Join-Path ([IO.Path]::GetTempPath()) ('tsm-ncdock-'+[guid]::NewGuid().ToString('N'))
    try {
        [void](New-Item -ItemType Directory -Force -Path $dir)
        $path=Join-Path $dir '1_0.MPF'
        $txt=@('N5 STEP_0:', 'N10 GROUP_BEGIN(0,"DUP OP",1,0)', 'N20 T1 D101', 'N30 GROUP_END(0,0)',
               'N40 STEP_1:', 'N50 GROUP_BEGIN(0,"DUP OP",1,0)', 'N60 T2 D102', 'N70 G1 X10 F200', 'N80 GROUP_END(0,0)') -join "`r`n"
        [IO.File]::WriteAllText($path,$txt)
        $rows=@(Parse-SiemensWpdChannelProgram $path '1' @())
        Assert-Equal $rows.Count 2 'two operations preserved'
        Assert-Equal $rows[0].SourceStartLine 2 'first source start'
        Assert-Equal $rows[0].SourceEndLine 4 'first source end'
        Assert-Equal $rows[1].SourceStartLine 6 'second source start'
        Assert-Equal $rows[1].SourceEndLine 9 'second source end'
        $first=Get-NcDockOperationSource $rows[0]
        $second=Get-NcDockOperationSource $rows[1]
        Assert-True $first.Verified 'first range is source verified'
        Assert-True $second.Verified 'second range is source verified'
        Assert-True ($first.Text.Contains('T1 D101') -and -not $first.Text.Contains('T2 D102')) 'first block isolated'
        Assert-True ($second.Text.Contains('T2 D102') -and -not $second.Text.Contains('T1 D101')) 'second block isolated'
    } finally { if(Test-Path -LiteralPath $dir){Remove-Item -LiteralPath $dir -Recurse -Force} }
}
Test-Case 'Operation details button and double click share a single docked action' {
    $source=[IO.File]::ReadAllText($mainScript)
    Assert-True ($source.Contains('$btnNcDetails.Add_Click({') -and $source.Contains('Show-SelectedNcOperationDetails')) 'button calls common action'
    $click=[regex]::Match($source,'(?s)\$ncDouble = \{(?<body>.*?)\$script:NcGrid1000.Add_CellDoubleClick')
    Assert-True $click.Success 'double click handler present'
    Assert-True ($click.Groups['body'].Value.Contains('Show-SelectedNcOperationDetails')) 'double click calls identical action'
    Assert-True ($source.Contains('Initialize-NcDockEditor $ncWorkspace.Panel2')) 'right dock created'
    Assert-True ($source.Contains('$ncSplit.Orientation = ''Horizontal''' )) 'two NC channels stacked vertically'
}
Test-Case 'NC source stays protected while a draft is editable and exported only as txt' {
    $mod=[IO.File]::ReadAllText($ncDockModule)
    Assert-True ($mod.Contains('NcDockDrafts') -and $mod.Contains('Edit draft')) 'draft state'
    Assert-True ($mod.Contains('$dlg.Filter=''Text review (*.txt)|*.txt''' )) 'text-only format'
    Assert-True ($mod.Contains('source WPD directory')) 'cannot export inside source folder'
    Assert-True (-not $mod.Contains('Set-Content -Path $s.Source.Path')) 'no source MPF writes'
    $source=[IO.File]::ReadAllText($mainScript)
    Assert-True ($source.Contains('SourceStartLine') -and $source.Contains('SourceEndLine')) 'physical line provenance retained'
}

Write-Host "`nSTEP type and CAM release safeguards" -ForegroundColor Cyan
Test-Case 'supplier drill folder wins over legacy mill fallback' {
    Assert-Equal (Get-StepSuggestedTypeFromText 'C:\Bkp P\TOPSOLID\TOOLS STEP\Forets\B105A04500\B105A04500_LWM.stp' 'Cutting tool') 'Twist Drill' 'Forets folder'
    Assert-Equal (Get-StepSuggestedTypeFromText 'C:\supplier\M308.0012.02A_00.stp' 'Cutting tool') '' 'unknown STEP requires operator classification'
    Assert-Equal (Get-StepSuggestedTypeFromText 'C:\Forets\center_drill.step' 'Cutting tool') 'Spotting Drill' 'explicit center type wins'
}
Test-Case 'STEP tool type is read inside one name, file name before folders' {
    Assert-Equal (Get-StepSuggestedTypeFromText 'C:\Surface\catalog\EndMill_D10.stp' 'Cutting tool') 'Side Mill' 'Surface folder is not a face mill'
    Assert-Equal (Get-StepSuggestedTypeFromText 'C:\Interface\cut slot\M10.stp' 'Cutting tool') '' 'letters inside words are not evidence'
    Assert-Equal (Get-StepSuggestedTypeFromText 'D:\Taps\Face mill 63.stp' 'Cutting tool') 'Face Mill' 'file name wins over folder'
    Assert-Equal (Get-StepSuggestedTypeFromText 'D:\STEP\unknown.stp' 'Tool holder') 'Tooling Holder' 'holder default'
    Assert-Equal (Get-StepSuggestedTypeFromText 'D:\STEP\HSKA63-ER32.stp' 'Tool holder') 'Cylindrical Tooling Holder' 'holder interface'
}
Test-Case 'words containing mil are not milling tools' {
    foreach($case in @(@('Vis M8','\Famille\Visserie'),@('Bride similaire','\Montages'),@('Carter','\Clients\Emile'),@('Marquage MIL-STD-130','\Notes'))){
        $m=Get-InferredToolMetadata ([pscustomobject]@{Name=$case[0];Path=$case[1];Description=''})
        Assert-True (-not $m.IsTool) ($case -join ' ')
    }
    foreach($name in @('MILL_D10','EndMill 12','MILLBN 6','Fraise 2 tailles','MIL10')){
        Assert-Equal (Get-InferredToolMetadata ([pscustomobject]@{Name=$name;Path='\X';Description=''})).ToolType 'Milling Tool' $name
    }
}
Test-Case 'named STEP frames are restored in metres for millimetre and inch files' {
    $file=Join-Path ([IO.Path]::GetTempPath()) ('tsm-frames-'+[guid]::NewGuid().ToString('N')+'.stp')
    $geometry="#10=CARTESIAN_POINT('',(1.,-2.5,40.));`n#11=DIRECTION('',(0.,0.,1.));`n#12=DIRECTION('',(1.,0.,0.));`n#13=AXIS2_PLACEMENT_3D('MCS',#10,#11,#12);`n#14=AXIS2_PLACEMENT_3D('CIP',#10,#11,#12);`n#15=AXIS2_PLACEMENT_3D('',#10,#11,#12);"
    $mm="#1=(LENGTH_UNIT()NAMED_UNIT(*)SI_UNIT(.MILLI.,.METRE.));`n#5=(NAMED_UNIT(*)PLANE_ANGLE_UNIT()SI_UNIT(`$,.RADIAN.));"
    $context="#9=(GEOMETRIC_REPRESENTATION_CONTEXT(3)GLOBAL_UNIT_ASSIGNED_CONTEXT(({0},#5))REPRESENTATION_CONTEXT('',''));"
    try{
        [IO.File]::WriteAllText($file,($mm,($context -f '#1'),$geometry -join "`n"))
        $f=Get-StepNamedPlacements $file
        Assert-Equal $f.Count 2 'only the named CIP and MCS frames'
        Assert-True ([Math]::Abs($f['MCS'].Origin[2]-0.04) -lt 1e-12 -and [Math]::Abs($f['MCS'].Origin[1]+0.0025) -lt 1e-12) 'millimetres to metres'
        Assert-Equal ($f['CIP'].DirX -join ',') '1,0,0' 'X direction'
        # An inch file still contains millimetres as the base of its conversion.
        $inch=$mm,"#2=LENGTH_MEASURE_WITH_UNIT(LENGTH_MEASURE(25.4),#1);","#3=(CONVERSION_BASED_UNIT('INCH',#2)LENGTH_UNIT()NAMED_UNIT(#4));",($context -f '#3'),$geometry -join "`n"
        [IO.File]::WriteAllText($file,$inch)
        Assert-True ([Math]::Abs((Get-StepNamedPlacements $file)['MCS'].Origin[2]-1.016) -lt 1e-9) 'inches to metres'
        [IO.File]::WriteAllText($file,$geometry)
        Assert-Equal (Get-StepNamedPlacements $file).Count 0 'no unit, no guessed frame'
        [IO.File]::WriteAllText($file,($mm,($context -f '#1'),$geometry,"#20=CARTESIAN_POINT('',(0.,0.,99.));","#21=AXIS2_PLACEMENT_3D('MCS',#20,#11,#12);" -join "`n"))
        $f=Get-StepNamedPlacements $file
        Assert-True (-not $f.ContainsKey('MCS') -and $f.ContainsKey('CIP')) 'conflicting MCS is not chosen'
    }finally{if(Test-Path -LiteralPath $file){Remove-Item -LiteralPath $file -Force}}
    Assert-Equal (Get-StepLengthFactor ([IO.File]::ReadAllText((Join-Path $root 'Tests\Colored-Assembly.step')))) 0.001 'real STEP file units'
}
Test-Case 'a failed library analysis can be tried again' {
    $row=[pscustomobject]@{Analyzed=$true;AnalyzeError='TopSolid command active';Name='x';Path='';Description='';ToolType='';ToolTypeSource='';Role='';IsTool=$false;IdObject=$null}
    $old=$script:Documents
    try{
        $script:TsmRetry=0
        function Resolve-RowPdmObjectId {param($Row,$Throw) $script:TsmRetry++;throw 'still busy'}
        Analyze-DocumentRow $row
        Assert-Equal $script:TsmRetry 1 'failed row is analysed again'
        Assert-Equal $row.AnalyzeError 'still busy' 'new error kept'
        $row.AnalyzeError='';Analyze-DocumentRow $row
        Assert-Equal $script:TsmRetry 1 'successful row is not analysed twice'
    }finally{$script:Documents=$old}
}
Test-Case 'setup/environment operations are not mislabeled as machining failures' {
    $env=[pscustomobject]@{Name='[1: Activation de l''environnement]';Description='[1: Activation de l''environnement]';ToolNumber='';WCS='';Vc=$null;RPM=$null;Vf=$null;UpToDate='False'}
    $cut=[pscustomobject]@{Name='[2: Perçage]';Description='[2: Perçage]';ToolNumber='';WCS='';Vc=$null;RPM=$null;Vf=$null;UpToDate='False'}
    Assert-True (Test-CamNonCuttingOperation $env) 'environment setup exempt'
    Assert-True (-not (Test-CamNonCuttingOperation $cut)) 'real cutting operations keep warnings'
}
Test-Case 'collision status never presents cached zero as verified safety' {
    $rows=@(
      [pscustomobject]@{Name='HasClashes';FullName='HasClashes';DisplayValue='0';InvariantValue='0'},
      [pscustomobject]@{Name='CalculateClashPoints';FullName='CalculateClashPoints';DisplayValue='11';InvariantValue='11'}
    )
    $op=[pscustomobject]@{Index=2;Description='Perçage';Name='Drill';ParameterRows=$rows}
    $report=Get-CamCollisionStatusReport -Operations @($op)
    Assert-True ($report.Contains('not a freshly executed simulation') -or $report.Contains('Not a freshly executed simulation')) 'explicitly not verified'
    Assert-True ($report.Contains('HasClashes: 0')) 'stored status is shown'
    Assert-True ($report.Contains('ClashPoints: not available')) 'unknown clash data does not get invented'
}
Test-Case 'explicit CAM mutation and native verify are separate opt-in actions' {
    $source=[IO.File]::ReadAllText($mainScript)
    Assert-True ($source.Contains('RefreshOperations($begin,$end)')) 'native CAM recalc call'
    Assert-True ($source.Contains('$verify.OpenAll($dirtyDoc)')) 'native Verify command'
    Assert-True ($source.Contains('$btnCamCollisions.Add_Click(')) 'stored collision data UI action'
    Assert-True ($source.Contains('will NOT save it automatically')) 'confirmation / no automatic save'
    Assert-True ($source.Contains('$stepDragDrop = {')) 'main STEP drop dialog route'
    Assert-True ($source.Contains('Show-StepBuilder $path')) 'initial file passed to STEP dialog'
}

Write-Host "`nCAM selection isolation / tool provenance" -ForegroundColor Cyan
Test-Case 'two turning assemblies with the same T remain separate; mounted-only tools are absent' {
    $turnA=[pscustomobject]@{ElementKey='CAM-Tool-11';ToolNumber='1';PdmId='101';PdmName='Gorge';Name='Assembly A'}
    $turnB=[pscustomobject]@{ElementKey='CAM-Tool-29';ToolNumber='1';PdmId='102';PdmName='Fraise';Name='Assembly B'}
    $foreign=[pscustomobject]@{ElementKey='CAM-Tool-99';ToolNumber='3';PdmId='999';PdmName='Other CAM'}
    $ops=@(
        [pscustomobject]@{Index=1;ToolInfo=$turnA},
        [pscustomobject]@{Index=2;ToolInfo=$turnB},
        [pscustomobject]@{Index=3;ToolInfo=$turnA},
        [pscustomobject]@{Index=4;ToolInfo=$null}
    )
    $tools=@(Get-CamOperationLinkedTools -Operations $ops)
    Assert-Equal $tools.Count 2 'two unique operation-linked assemblies (not all mounted tools)'
    Assert-Equal $tools[0].PdmId '101' 'first exact TopSolid assembly'
    Assert-Equal $tools[1].PdmId '102' 'second exact TopSolid assembly'
    Assert-True (@($tools | Where-Object { $_.PdmId -eq $foreign.PdmId }).Count -eq 0) 'unlinked foreign tool excluded'
    Assert-True ($tools[0].Used -and $tools[1].Used) 'both tools proven by operations'
}
Test-Case 'CAM identity cannot fall back to identical names when PDM IDs differ' {
    $a=[pscustomobject]@{PdmId='123';Name='OP10';Path='Same\Path'}
    $b=[pscustomobject]@{PdmId='456';Name='OP10';Path='Same\Path'}
    Assert-True (-not (Test-SameCamRow $a $b)) 'different CAM identities stay separate'
    Assert-True (Test-SameCamRow $a ([pscustomobject]@{PdmId='123';Name='different';Path='new'})) 'matching PDM identifies CAM'
}
Test-Case 'exact native tool element is required before a preview or operation link' {
    $tools=@(
        [pscustomobject]@{ElementKey='EL-1';CamPdmId='C1';PdmId='P1';ToolNumber='1';PdmName='Old T1'},
        [pscustomobject]@{ElementKey='EL-2';CamPdmId='C1';PdmId='P2';ToolNumber='1';PdmName='Correct T1'},
        [pscustomobject]@{ElementKey='EL-2';CamPdmId='C2';PdmId='P3';ToolNumber='1';PdmName='Other CAM'}
    )
    $op=[pscustomobject]@{ToolElementKey='EL-2';CamPdmId='C1';ToolPdmId='P1';ToolNumber='1';ToolPdm='Old T1'}
    Assert-Equal (Get-GammeMatchingToolIndex $op $tools) 1 'native CAM+element wins over stale PDM and shared T'
    $op.ToolElementKey='EL-NOT-FOUND'
    Assert-Equal (Get-GammeMatchingToolIndex $op $tools) -1 'missing native element must not fall back to T or PDM'
    $op.ToolElementKey='EL-2';$op.CamPdmId='C9'
    Assert-Equal (Get-GammeMatchingToolIndex $op $tools) -1 'same native ID from wrong CAM excluded'
}
Test-Case 'selected CAM export never accepts a previously inspected CAM snapshot' {
    $app=[IO.File]::ReadAllText($mainScript)
    $start=$app.IndexOf('function Get-CamDocumentSnapshot {')
    $end=$app.IndexOf('function Test-SameCamRow {',$start)
    Assert-True ($start -ge 0 -and $end -gt $start) 'snapshot function located'
    $body=$app.Substring($start,$end-$start)
    Assert-True ($body.Contains('Test-SameCamRow $Row $script:CamInspectedRow')) 'cache tied to inspected document'
    Assert-True (-not $body.Contains('CamDocuments.GetTools($doc,$false)')) 'mounted machine inventory never becomes snapshot tools'
    Assert-True ($body.Contains('Get-CamOperationLinkedTools -Operations @($operations)')) 'tools from actual CAM operations'
    Assert-True ($app.Contains('CAM identity changed during export. No workbook generated.')) 'export checks source identity'
    Assert-True ($app.Contains('Clear-CamInspectedState')) 'stale state invalidation exists'
    Assert-True (-not $app.Contains('Register-CurrentCamRow $preferred $true')) 'old CAM not re-added to new project scan'
}

Write-Host "`nTool pocket setup (read-only compare)" -ForegroundColor Cyan
Test-Case 'copy to empty CAM proposes adds without changing destination-only tools' {
    $src=[pscustomobject]@{machine='B500';pockets=@(
      [pscustomobject]@{carrier='Turret A';pocket='P1';toolCount=1;toolPdmId='ID-1';toolName='Turning R0.8'},
      [pscustomobject]@{carrier='Turret A';pocket='P2';toolCount=1;toolPdmId='ID-2';toolName='Milling D12'})}
    $dst=[pscustomobject]@{machine='B500';pockets=@(
      [pscustomobject]@{carrier='Turret A';pocket='P1';toolCount=0;toolPdmId='';toolName=''},
      [pscustomobject]@{carrier='Turret A';pocket='P2';toolCount=0;toolPdmId='';toolName=''},
      [pscustomobject]@{carrier='Turret A';pocket='P3';toolCount=1;toolPdmId='ID-3';toolName='Existing'})}
    $result=@(Compare-TsmPocketSetups $src $dst)
    Assert-Equal (@($result|Where-Object Action -eq 'Add').Count) 2 'two empty pocket additions'
    Assert-Equal (@($result|Where-Object { $_.Action -eq 'Keep' -and $_.TargetPdmId -eq 'ID-3' }).Count) 1 'existing unrelated destination pocket preserved'
}
Test-Case 'existing CAM sync refuses pocket replacement and double mounting' {
    $src=[pscustomobject]@{machine='B500';pockets=@(
      [pscustomobject]@{carrier='Turret A';pocket='P1';toolCount=1;toolPdmId='ID-1';toolName='T1'},
      [pscustomobject]@{carrier='Turret A';pocket='P2';toolCount=1;toolPdmId='ID-2';toolName='T2'})}
    $dst=[pscustomobject]@{machine='B500';pockets=@(
      [pscustomobject]@{carrier='Turret A';pocket='P1';toolCount=1;toolPdmId='ID-9';toolName='Other'},
      [pscustomobject]@{carrier='Turret A';pocket='P2';toolCount=0;toolPdmId='';toolName=''},
      [pscustomobject]@{carrier='Turret A';pocket='P3';toolCount=1;toolPdmId='ID-2';toolName='T2'})}
    $result=@(Compare-TsmPocketSetups $src $dst)
    Assert-Equal (@($result|Where-Object Action -eq 'Conflict').Count) 2 'occupied and duplicate conflicts'
    Assert-Equal (@($result|Where-Object Action -eq 'Add').Count) 0 'no unsafe adds'
}
Test-Case 'refuse different machines, ambiguous pocket names and unknown source PDM' {
    $src=[pscustomobject]@{machine='B500';pockets=@([pscustomobject]@{carrier='Turret A';pocket='P1';toolCount=1;toolPdmId='';toolName='Unknown'})}
    $dst=[pscustomobject]@{machine='DMU';pockets=@([pscustomobject]@{carrier='Turret A';pocket='P1';toolCount=0;toolPdmId='';toolName=''})}
    Assert-Throws { Compare-TsmPocketSetups $src $dst } 'Machine mismatch'
    $dst.machine='B500'
    Assert-Equal (@(Compare-TsmPocketSetups $src $dst | Where-Object Action -eq 'Blocked').Count) 1 'unverified PDM blocked'
    $src.pockets=@($src.pockets)+@($src.pockets)
    Assert-Throws { Compare-TsmPocketSetups $src $dst } 'Duplicate'
}
Test-Case 'pocket write API is absent from the feature prototype' {
    $text=[IO.File]::ReadAllText($pocketModule)
    Assert-True (-not [regex]::IsMatch((Remove-TsmGuardedAddFunctionForTest $text), '(?m)^\s*\$[^#\r\n]*\.(?:LoadToolInPocket|SetToolInPocket)\(')) 'no live pocket writes'
    Assert-True ($text.Contains("'tsm-tool-pocket-setup-v1'")) 'portable versioned setup snapshot'
}

Write-Host "`nPocket queued additions (preview only)" -ForegroundColor Cyan
Test-Case 'one selected or all empty pockets become an unapplied transfer plan' {
    $src=[pscustomobject]@{machine='B500';cam='RUNNING';camPdmId='CAM-1';pockets=@(
        [pscustomobject]@{carrier='Turret A';pocket='P1';toolCount=1;toolPdmId='TOOL-1';toolName='T1 R0.8'},
        [pscustomobject]@{carrier='Turret A';pocket='P2';toolCount=1;toolPdmId='TOOL-2';toolName='T2 R0.4'},
        [pscustomobject]@{carrier='Turret A';pocket='P3';toolCount=1;toolPdmId='TOOL-3';toolName='T3'})}
    $dst=[pscustomobject]@{machine='B500';cam='NEXT';camPdmId='CAM-2';pockets=@(
        [pscustomobject]@{carrier='Turret A';pocket='P1';toolCount=0;toolPdmId='';toolName=''},
        [pscustomobject]@{carrier='Turret A';pocket='P2';toolCount=0;toolPdmId='';toolName=''},
        [pscustomobject]@{carrier='Turret A';pocket='P3';toolCount=1;toolPdmId='OTHER';toolName='Other'})}
    $rows=@(Compare-TsmPocketSetups $src $dst)
    $one=New-TsmPocketTransferPlan -Source $src -Target $dst -Rows $rows -SelectedSlots @('TURRET A / P1')
    Assert-Equal @($one.additions).Count 1 'one pocket selected'
    Assert-Equal $one.status 'PREVIEW_NOT_APPLIED' 'not a live TopSolid modification'
    $two=New-TsmPocketTransferPlan -Source $src -Target $dst -Rows $rows -SelectedSlots @('TURRET A / P1','TURRET A / P2','TURRET A / P2')
    Assert-Equal @($two.additions).Count 2 'multiple choices deduplicated'
    Assert-Equal $two.targetCamPdmId 'CAM-2' 'target identity preserved'
    Assert-Throws { New-TsmPocketTransferPlan -Source $src -Target $dst -Rows $rows -SelectedSlots @('TURRET A / P3') } 'not eligible'
    Assert-Throws { New-TsmPocketTransferPlan -Source $src -Target $dst -Rows $rows -SelectedSlots @('NONEXISTENT') } 'Unknown'
    $dst.camPdmId='CAM-1'
    Assert-Throws { New-TsmPocketTransferPlan -Source $src -Target $dst -Rows $rows -SelectedSlots @('TURRET A / P1') } 'different'
}
Test-Case 'pocket UI provides checkbox multi-select and never writes to live TopSolid' {
    $text=[IO.File]::ReadAllText($pocketModule)
    foreach($required in @('DataGridViewCheckBoxColumn','Queue one','Queue selected','Queue all proposals','PREVIEW_NOT_APPLIED','Start-UiBusy')) {
        Assert-True ($text.Contains($required)) ('missing pocket selection or progress: '+$required)
    }
    Assert-True (-not [regex]::IsMatch((Remove-TsmGuardedAddFunctionForTest $text), '(?m)^\s*\$[^#\r\n]*\.(?:LoadToolInPocket|SetToolInPocket)\(')) 'no direct pocket writes'
}

Write-Host "`nIndependent cross-project master / destination (preview)" -ForegroundColor Cyan
Test-Case 'cross-project copy plan preserves both PDM source/destination project identities' {
    $src=[pscustomobject]@{machine='B500';project='Archive Projects';cam='Master CAM';camPdmId='CAM-X';pockets=@(
        [pscustomobject]@{carrier='Turret';pocket='P1';toolCount=1;toolPdmId='TOOL-A';toolName='A'})}
    $dst=[pscustomobject]@{machine='B500';project='Current Production';cam='New CAM';camPdmId='CAM-Y';pockets=@(
        [pscustomobject]@{carrier='Turret';pocket='P1';toolCount=0;toolPdmId='';toolName=''})}
    $rows=@(Compare-TsmPocketSetups $src $dst)
    $plan=New-TsmPocketTransferPlan -Source $src -Target $dst -Rows $rows -SelectedSlots @('TURRET / P1')
    Assert-Equal $plan.sourceProject 'Archive Projects' 'master project'
    Assert-Equal $plan.targetProject 'Current Production' 'destination project'
    Assert-Equal $plan.sourceCamPdmId 'CAM-X' 'master PDM identity'
    Assert-Equal $plan.targetCamPdmId 'CAM-Y' 'destination PDM identity'
    Assert-Equal $plan.status 'PREVIEW_NOT_APPLIED' 'preview only'
    $dst.machine='Other machine'
    Assert-Throws { Compare-TsmPocketSetups $src $dst } 'Machine mismatch'
}
Test-Case 'Tool Setup browsing uses independent PDM projects without touching main CAM grid' {
    $text=[IO.File]::ReadAllText($pocketModule)
    foreach($required in @('Get-TsmPocketProjectChoices','Get-TsmPocketProjectCams','Find-TsmPocketProjectChoice',
        'GetProjects($true,$false)','Add-RecursiveDocuments', 'MASTER / SOURCE','DESTINATION CAM',
        'Use CAM tab selection','Reverse direction','Load saved master','Refresh CAM lists')) {
        Assert-True ($text.Contains($required)) ('missing cross-project capability: '+$required)
    }
    Assert-True (-not $text.Contains('$script:CamRows')) 'not reading or changing current-project-only CAM list'
    Assert-True (-not $text.Contains('OpenProject(')) 'no implicit project switching while browsing'
    Assert-True (-not [regex]::IsMatch((Remove-TsmGuardedAddFunctionForTest $text), '(?m)^\s*\$[^#\r\n]*\.(?:LoadToolInPocket|SetToolInPocket)\(')) 'no live pocket writes'
}

Write-Host "`nTool Setup independent project/CAM find fields" -ForegroundColor Cyan
Test-Case 'project and CAM search matches case-insensitively and searches CAM paths' {
    $items=@(
        [pscustomobject]@{Name='P500385';Path='';ProjectKey='P-1'},
        [pscustomobject]@{Name='NAS B500 V2';Path='B500\3 phase';ProjectKey='P-2'},
        [pscustomobject]@{Name='P610812';Path='';ProjectKey='P-3'}
    )
    $matchesOne=@(Get-TsmPocketSearchChoices $items 'p500')
    Assert-Equal $matchesOne.Count 1 'project find returns only matching project'
    Assert-Equal $matchesOne[0].Name 'P500385' 'project find correct value'
    $matchesCam=@(Get-TsmPocketSearchChoices $items '3 PHASE')
    Assert-Equal $matchesCam.Count 1 'CAM find searches path without PDM scan'
    Assert-Equal $matchesCam[0].Name 'NAS B500 V2' 'CAM path match'
    $all=@(Get-TsmPocketSearchChoices $items '')
    Assert-Equal $all.Count 3 'cleared find restores all items'
    $none=@(Get-TsmPocketSearchChoices $items 'not-present')
    Assert-Equal $none.Count 0 'no match does not pick an unrelated project'
}
Test-Case 'both master and destination have independent find without project switching or live writes' {
    $mod=[IO.File]::ReadAllText($pocketModule)
    foreach($term in @('$sourceProjectFind.Add_TextChanged','$targetProjectFind.Add_TextChanged',
        '$sourceCamFind.Add_TextChanged','$targetCamFind.Add_TextChanged',
        'Get-TsmPocketSearchChoices $choices $query','Get-TsmPocketSearchChoices $allCams $query',
        '$window.Tag.Rows=@();$grid.Rows.Clear();& $resetQueue',
        "'Project / CAM'")) {
        Assert-True ($mod.Contains($term)) ('missing project/CAM filter guard: '+$term)
    }
    # Search text handlers can only use in-memory inventories; the sole PDM
    # scan remains inside the existing project-selection code path.
    $start=$mod.IndexOf('    # Search is local and instant:')
    $end=$mod.IndexOf('    $renderRows={',$start)
    Assert-True ($start -ge 0 -and $end -gt $start) 'search-only handler block is isolated'
    $block=$mod.Substring($start,$end-$start)
    Assert-True (-not $block.Contains('Get-TsmPocketProjectCams')) 'search text must not enumerate PDM CAM documents'
    Assert-True (-not $mod.Contains('OpenProject(')) 'project filters do not open PDM project'
    Assert-True (-not [regex]::IsMatch((Remove-TsmGuardedAddFunctionForTest $mod), '(?m)^\s*\$[^#\r\n]*\.(?:LoadToolInPocket|SetToolInPocket)\(')) 'no live tool pocket writes'
}

Write-Host "`nTurret multi-tool stations and pocket filters" -ForegroundColor Cyan
Test-Case 'two tools at one turret station are both retained and matched by PDM multiset' {
    $src=[pscustomobject]@{machine='B500';camPdmId='CAM-1';pockets=@(
        [pscustomobject]@{carrier='Turret';carrierKind='toolholder';pocket='P12';toolCount=2;tools=@(
            [pscustomobject]@{toolPdmId='ID-A';toolName='Turning R0.8'},
            [pscustomobject]@{toolPdmId='ID-B';toolName='Drill D5'})})}
    $dst=[pscustomobject]@{machine='B500';camPdmId='CAM-2';pockets=@(
        [pscustomobject]@{carrier='Turret';carrierKind='toolholder';pocket='P12';toolCount=2;tools=@(
            [pscustomobject]@{toolPdmId='ID-B';toolName='Drill D5'},
            [pscustomobject]@{toolPdmId='ID-A';toolName='Turning R0.8'})})}
    $rows=@(Compare-TsmPocketSetups $src $dst)
    Assert-Equal $rows.Count 1 'one physical station'
    Assert-Equal $rows[0].Action 'Review' 'same tool identities, but physical sub-position unverified'
    Assert-Equal $rows[0].SourceCount 2 'both source tools retained'
    Assert-True ($rows[0].SourceTool -match 'Turning R0.8' -and $rows[0].SourceTool -match 'Drill D5') 'both names shown'
    $dst.pockets[0].tools[1].toolPdmId='OTHER'
    $rows=@(Compare-TsmPocketSetups $src $dst)
    Assert-Equal $rows[0].Action 'Conflict' 'different second tool is not silently matched'
    $dst.pockets[0].toolCount=0;$dst.pockets[0].tools=@()
    $rows=@(Compare-TsmPocketSetups $src $dst)
    Assert-Equal $rows[0].Action 'Blocked' 'multi-station addition requires real sub-pocket mapping'
    Assert-Throws { New-TsmPocketTransferPlan -Source $src -Target $dst -Rows $rows -SelectedSlots @('TURRET / P12') } 'not eligible'
}
Test-Case 'multi-tool pocket with an unverified PDM identity cannot be reported as a match' {
    $src=[pscustomobject]@{machine='B500';pockets=@([pscustomobject]@{carrier='Turret';pocket='P12';toolCount=2;tools=@(
        [pscustomobject]@{toolPdmId='ID-A';toolName='Known'},[pscustomobject]@{toolPdmId='';toolName='Unknown'})})}
    $dst=[pscustomobject]@{machine='B500';pockets=@([pscustomobject]@{carrier='Turret';pocket='P12';toolCount=2;tools=@(
        [pscustomobject]@{toolPdmId='ID-A';toolName='Known'},[pscustomobject]@{toolPdmId='';toolName='Unknown'})})}
    $r=@(Compare-TsmPocketSetups $src $dst)
    Assert-True ($r[0].Action -ne 'Match') 'unknown identities never verified as matching'
}
Test-Case 'filter hides empty-on-both and virtual pockets but preserves multi-tool turret matches' {
    $all=@(
        [pscustomobject]@{Slot='TURRET / P12';SourceTool='Turning R0.8';TargetTool='Turning R0.8';SourceCount=2;TargetCount=2;IsVirtual=$false;IsTurret=$true;Action='Match';Reason='Same tools'},
        [pscustomobject]@{Slot='TURRET / P13';SourceTool='';TargetTool='';SourceCount=0;TargetCount=0;IsVirtual=$false;IsTurret=$true;Action='Keep';Reason='Empty'},
        [pscustomobject]@{Slot='MAGASIN VIRTUEL / POT 99';SourceTool='Test';TargetTool='';SourceCount=1;TargetCount=0;IsVirtual=$true;IsTurret=$false;Action='Add';Reason='Virtual'},
        [pscustomobject]@{Slot='MAGAZINE / P1';SourceTool='Drill';TargetTool='';SourceCount=1;TargetCount=0;IsVirtual=$false;IsTurret=$false;Action='Add';Reason='Physical magazine'})
    $visible=@($all|Where-Object { Test-TsmPocketComparisonVisible $_ '' $true $true $false })
    Assert-Equal $visible.Count 2 'physical occupied only'
    Assert-True (Test-TsmPocketComparisonVisible $all[0] 'r0.8' $true $true $true) 'search by tool case insensitive'
    Assert-True (-not (Test-TsmPocketComparisonVisible $all[3] '' $true $true $true)) 'turret only excludes physical magazine'
    Assert-True (Test-TsmPocketComparisonVisible $all[2] '' $true $false $false) 'virtual is available for diagnostics'
}
Test-Case 'pocket GUI has find, empty/virtual/turret filters and visible-only queue-all' {
    $mod=[IO.File]::ReadAllText($pocketModule)
    foreach($required in @('Get-TsmPocketToolEntries','Format-TsmPocketToolSummary',
        'Test-TsmPocketComparisonVisible','Find:','Hide empty on both','Virtual magazine',
        '$showTurret.Add_CheckedChanged','$showMagazine.Add_CheckedChanged','$showVirtual.Add_CheckedChanged','Queue all proposals (visible)','$grid.Rows|Where-Object')) {
        Assert-True ($mod.Contains($required)) ('missing pocket feature: '+$required)
    }
    Assert-True (-not [regex]::IsMatch((Remove-TsmGuardedAddFunctionForTest $mod), '(?m)^\s*\$[^#\r\n]*\.(?:LoadToolInPocket|SetToolInPocket)\(')) 'live writes disabled'
}

Test-Case 'CAM inspection displays progress and refuses partial results' {
    $app=[IO.File]::ReadAllText($mainScript)
    Assert-True ($app.Contains("Start-UiBusy ('Opening CAM: '")) 'busy indicator on CAM open'
    Assert-True ($app.Contains('Reading CAM operation {0}/{1}')) 'per-operation progress counter'
    Assert-True ($app.Contains('incomplete data must not be exported')) 'fail closed on scan exception'
    Assert-True ($app.Contains('finally {') -or $app.Contains('finally{')) 'busy finally cleanup'
}

Write-Host "`nNative CAM cutting feeds (read-only)" -ForegroundColor Cyan
Test-Case 'main feed values never come from FzLocked or chip-breaker parameters' {
    function FeedRow([string]$name,[string]$context,[string]$display) {
        [pscustomobject]@{SimpleName=$name;FullName=($name+'@'+$context+'|NCOperation');Name=$name;DisplayValue=$display;InvariantValue='';Normalized=(Normalize-CamParameterName ($name+'@'+$context+'|NCOperation'))}
    }
    $rows=@(
      (FeedRow 'FzLocked' 'CuttingConditions' 'Faux'),
      (FeedRow 'ChipBreakerFeedrate' 'ChipBreaker' '0mm/tr'),
      (FeedRow 'FeedrateMax' 'CuttingConditions' '50000mm/min'),
      (FeedRow 'Feedrate' 'CuttingConditions' '3315,728mm/min'),
      (FeedRow 'Feedrate' 'CuttingConditions|ComplementOperation' '0mm/min'),
      (FeedRow 'ToolFeedrate' 'CuttingConditions' '2,5mm/tr'),
      (FeedRow 'ToothFeedrate' 'CuttingConditions' '0,5mm/dent'),
      (FeedRow 'SpindleRate' 'CuttingConditions|Part' '0tr/min'),
      (FeedRow 'SpindleRate' 'CuttingConditions|Tool' '1326,291192tr/min'),
      (FeedRow 'CuttingSpeed' 'CuttingConditions' '50m/min')
    )
    $feed=Get-CamOperationMetrics $rows $null
    Assert-Equal $feed.Vf 3315.7 'native Vf in mm/min'
    Assert-Equal $feed.F 2.5 'native feed per revolution (NOT mm/tooth)'
    Assert-Equal $feed.Fz 0.5 'native feed per tooth (NOT FzLocked)'
    Assert-Equal $feed.RPM 1326 'native tool spindle RPM wins over guessed Vc/diameter RPM'
    Assert-Equal $feed.Vc 50 'native cutting speed'
}
Test-Case 'turning feed is mm/tr and must not appear as fz' {
    $rows=@(
      [pscustomobject]@{SimpleName='ToolFeedrate';FullName='ToolFeedrate@CuttingConditions|NCOperation';DisplayValue='0,2mm/tr'},
      [pscustomobject]@{SimpleName='ToothFeedrate';FullName='ToothFeedrate@CuttingConditions|NCOperation';DisplayValue='0mm/dent'},
      [pscustomobject]@{SimpleName='Feedrate';FullName='Feedrate@CuttingConditions|NCOperation';DisplayValue='10,186mm/min'},
      [pscustomobject]@{SimpleName='SpindleRate';FullName='SpindleRate@CuttingConditions|Part|NCOperation';DisplayValue='50,929582tr/min'},
      [pscustomobject]@{SimpleName='SpindleRate';FullName='SpindleRate@CuttingConditions|Tool|NCOperation';DisplayValue='0tr/min'}
    )
    $feed=Get-CamOperationMetrics $rows $null
    Assert-Equal $feed.F 0.2 'turning F in mm/revolution'
    Assert-True ($null -eq $feed.Fz) 'zero tooth feed must not falsely show 0.2'
    Assert-Equal $feed.Vf 10.2 'native feed speed kept separate from feed per revolution'
    Assert-True ($null -eq $feed.RPM) 'constant-surface-speed turning spindle RPM is not invented'
}
Test-Case 'numbers are never taken out of a TopSolid formula' {
    Assert-True ($null -eq (ConvertTo-CamNumber 'Me.LongueurOutil*0,1')) 'formula is not a number'
    Assert-True ($null -eq (ConvertTo-CamNumber '10mm+2mm')) 'expression is not a number'
    Assert-Equal (ConvertTo-CamNumber '1 200,5 mm/min') 1200.5 'grouped thousands'
    Assert-Equal (ConvertTo-CamNumber ('12'+[char]0x202F+'000 tr/min')) 12000 'narrow no-break space group'
    Assert-Equal (ConvertTo-CamNumber '1E-05') 1E-05 'native exponent'
    Assert-Equal (ConvertTo-CamNumber 12.5) 12.5 'plain numeric value'
    $row={param($d,$i,$t='Real') [pscustomobject]@{DisplayValue=$d;InvariantValue=$i;ParameterType=$t}}
    Assert-Equal (Get-CamLengthMm (& $row 'Me.LongueurOutil*0,1' '0.0035')) 3.5 'formula uses the native SI value'
    Assert-Equal (Get-CamLengthMm (& $row '0,5' '0.0005')) 0.5 'unitless display uses the native SI value'
    Assert-Equal (Get-CamLengthMm (& $row '12mm' '0.012')) 12 'displayed millimetres'
    Assert-True ($null -eq (Get-CamLengthMm (& $row '0,5' ''))) 'length without any unit is not guessed'
    Assert-True ($null -eq (Get-CamFeedMmMin (& $row '100%' '1' 'FeedRate'))) 'percentage is not mm/min'
}
Test-Case 'Ap and Ae use the exact native parameter on captured OP1 operations' {
    $capture=[IO.File]::ReadAllText((Join-Path $root 'Tests\Fixtures\OperationPointGeometry-live.json')) | ConvertFrom-Json
    $checked=0
    foreach($op in $capture.operations){
        $rows=@($op.offset_parameter_evidence | ForEach-Object {[pscustomobject]@{ParameterId=$_.full_name;Name=$_.label;SimpleName=$_.name;FullName=$_.full_name;DisplayValue=$_.display;InvariantValue=$_.invariant;ParameterType=$_.type;IsReadOnly=$false;Normalized=(Normalize-CamParameterName ($_.full_name+' '+$_.label))}})
        $native=@($rows | Where-Object {$_.SimpleName -eq 'MaximalAxialDepthOfCut'})
        if(-not $native.Count){continue}
        $checked++
        Assert-Equal (Get-CamOperationMetrics $rows $null).Ap ([Math]::Round([double]::Parse($native[0].InvariantValue,[Globalization.CultureInfo]::InvariantCulture)*1000,3)) 'Ap from MaximalAxialDepthOfCut'
        Assert-Equal (Get-CamWritableRealParameterRow $rows 'Ap').SimpleName 'MaximalAxialDepthOfCut' 'never FinalAxialDepthOfCut'
    }
    Assert-True ($checked -ge 3) 'captured drilling operations were checked'
}
Test-Case 'Ap, Ae and passes ignore finishing depths, formulas and tool-life settings' {
    # Names and expressions as TopSolid 7.20 returns them for chamfering and contouring.
    $row={param($full,$d,$i,$t='Real') [pscustomobject]@{SimpleName=($full -split '@')[0];FullName=$full;DisplayValue=$d;InvariantValue=$i;ParameterType=$t;Normalized=(Normalize-CamParameterName $full)}}
    $rows=@(
      (& $row 'CutsNumber@ToolLifetimeTuningPrimitive|NCOperation' '0' '0' 'Integer'),
      (& $row 'FinalAxialDepthOfCut@Strategy|NCOperation' '0mm' '0'),
      (& $row 'FinalRadialDepthOfCut@Strategy|NCOperation' 'Me.DiamètreHautOutil*0,05' '0.0016'),
      (& $row 'MaximalAxialDepthOfCut@Strategy|NCOperation' '2mm' '0.002'),
      (& $row 'MaximalRadialDepthOfCut@Contouring|Strategy|NCOperation' '(Me.DiamètreBasOutil-2*Me.RayonCoinBasOutil)*0,25' '0.00775'),
      (& $row 'NumberOfPasses@Strategy|NCOperation' '1' '1' 'Integer'),
      (& $row 'RadialNumberOfDepthOfCut@Strategy|NCOperation' '4' '4' 'Integer'))
    $m=Get-CamOperationMetrics $rows $null
    Assert-Equal $m.Ap 2 'maximum axial depth, not the finishing depth'
    Assert-Equal $m.Ae 7.75 'native value of the formula, neither 50 nor -2000'
    Assert-Equal $m.Passes 1 'pass count, not the tool-life cut count'
    Assert-True ($null -eq (Get-CamPassCount @($rows[0]))) 'tool-life setting alone gives no pass count'
}
function New-CamEditFixture {
    if(-not ('TopSolid.Kernel.Automating.SmartReal' -as [type])){
        Add-Type -TypeDefinition 'namespace TopSolid.Kernel.Automating { public enum UnitType { None, Length, Velocity, ToothFeedRate } public class SmartReal { public UnitType UnitType; public double Value; public SmartReal(UnitType unit,double value){UnitType=unit;Value=value;} } }'
    }
    $f=[pscustomobject]@{Log=(New-Object System.Collections.ArrayList);Values=@{};Live=@(11,22,33);Current=0;Ignore=$false;Events=(New-Object System.Collections.ArrayList)}
    $f | Add-Member ScriptMethod Row {param($name,$context,$display,$type) [pscustomobject]@{ParameterId=$name;Name=$name;SimpleName=$name;FullName=($name+'@'+$context+'|NCOperation');DisplayValue=$display;InvariantValue='';ParameterType=$type;IsReadOnly=$false;Normalized=(Normalize-CamParameterName ($name+'@'+$context))}}
    return $f
}
Test-Case 'CAM edit writes only the exact driver of the scanned operation, then waits for a manual save' {
    $f=New-CamEditFixture
    $rows=@(
      $f.Row('AxialNumberOfDepthOfCut','Strategy','3','Integer'),$f.Row('RadialDepthOfCut','Strategy','6mm','Real'),
      $f.Row('FinalAxialDepthOfCut','Strategy','0mm','Real'),$f.Row('AxialDepthOfCut','Strategy','1,5mm','Real'),
      $f.Row('FeedrateMax','CuttingConditions','9000mm/min','Real'),$f.Row('ToothFeedrate','CuttingConditions','0,05mm/dent','Real'),
      $f.Row('Feedrate','CuttingConditions','1200mm/min','Real'))
    $m=Get-CamOperationMetrics $rows $null
    Assert-Equal $m.Ap 1.5 'not the pass count, not the radial depth'
    Assert-Equal $m.Ae 6 'radial depth'
    $old=@($script:Documents,$script:Application,$script:CamOperations,$script:CamParameters)
    try{
        function To-CamExId {param($Id) $f.Current=$Id.Id;$Id}
        function Get-CamOperationParameterRows {param($ExId) $rows}
        $script:Documents=[pscustomobject]@{}
        $script:Documents | Add-Member ScriptMethod GetDocument {param($d) [pscustomobject]@{IsEmpty=$false}}
        $script:Documents | Add-Member ScriptMethod Open {param($d)}
        $script:Documents | Add-Member ScriptMethod EnsureIsDirty {param($d)}
        $script:Documents | Add-Member ScriptMethod Save {param($d) [void]$f.Events.Add('save')}
        $script:Application=[pscustomobject]@{}
        $script:Application | Add-Member ScriptMethod StartModification {param($n,$g) $true}
        $script:Application | Add-Member ScriptMethod EndModification {param($ok,$g) [void]$f.Events.Add($(if($ok){'commit'}else{'rollback'}))}
        $script:CamOperations=[pscustomobject]@{}
        $script:CamOperations | Add-Member ScriptMethod GetOperations {param($d) @($f.Live | ForEach-Object {[pscustomobject]@{Id=$_}})}
        $script:CamParameters=[pscustomobject]@{}
        $script:CamParameters | Add-Member ScriptMethod SetValue {param($id,$v) [void]$f.Log.Add(('{0}:{1}={2}' -f $f.Current,$id,$v.Value.ToString([Globalization.CultureInfo]::InvariantCulture)));if(-not $f.Ignore){$f.Values[$id]=$v.Value};$true}
        $script:CamParameters | Add-Member ScriptMethod GetValue {param($id) [pscustomobject]@{Value=$(if($f.Values.ContainsKey($id)){$f.Values[$id]}else{0.123})}}
        $cam=[pscustomobject]@{Name='CAM';IdObject=1}
        $op=[pscustomobject]@{Index=2;Element=[pscustomobject]@{Id=22};ToolDiameter=10}
        [void](Set-CamOperationDrivers $cam $op @{Ap=2.0;Vf=600.0})
        Assert-Equal (@($f.Log) -join ';') '22:Feedrate=0.01;22:AxialDepthOfCut=0.002' 'exact parameters'
        Assert-Equal (@($f.Events) -join ';') 'commit' 'committed once, never saved'
        # Somebody inserts an operation at the top: position 2 is now another one.
        $f.Live=@(99,11,22,33);$f.Log.Clear();$f.Events.Clear()
        [void](Set-CamOperationDrivers $cam $op @{Ae=4.0})
        Assert-Equal (@($f.Log) -join ';') '22:RadialDepthOfCut=0.004' 'same operation after reordering'
        $f.Live=@(99,11,33);$f.Log.Clear();$f.Events.Clear()
        Assert-Throws {Set-CamOperationDrivers $cam $op @{Ae=4.0}} 'no longer in the CAM'
        Assert-Equal $f.Log.Count 0 'deleted operation writes nothing'
        Assert-Equal (@($f.Events) -join ';') 'rollback' 'deleted operation rolls back'
        $f.Live=@(11,22,33);$f.Ignore=$true;$f.Values.Clear();$f.Events.Clear()
        Assert-Throws {Set-CamOperationDrivers $cam $op @{Ap=2.5}} 'read-back differs'
        Assert-Equal (@($f.Events) -join ';') 'rollback' 'failed read-back rolls back'
        # Two parameters of the same name: refuse instead of choosing one.
        $rows+=$f.Row('AxialDepthOfCut','Finishing','0,3mm','Real')
        Assert-Throws {Set-CamOperationDrivers $cam $op @{Ap=2.0}} 'not directly writable'
        Assert-True ($null -eq (Get-CamOperationMetrics $rows $null).Ap) 'conflicting values are not displayed as one'
    }finally{$script:Documents,$script:Application,$script:CamOperations,$script:CamParameters=$old}
}
Test-Case 'by-reference TopSolid calls always pass a reference' {
    foreach($file in @(Get-ChildItem -LiteralPath $root -Filter '*.ps1' -File)+@(Get-ChildItem -LiteralPath (Join-Path $root 'Modules') -Filter '*.ps1' -File)){
        $text=[IO.File]::ReadAllText($file.FullName)
        Assert-Equal ([regex]::Matches($text,'\.(?:EnsureIsDirty|Open)\(\$(?!stream|path)').Count) 0 ($file.Name+' calls without [ref]')
    }
}
Test-Case 'workshop export retains all three different feed units' {
    $row=[pscustomobject]@{VfMmMin=3315.7;FMmRev=2.5;FzMm=0.5}
    $summary=Get-TsmOperationCuttingSummary $row
    Assert-True ($summary.Contains('Vf: 3315.7 mm/min')) 'Vf visible'
    Assert-True ($summary.Contains('F: 2.5 mm/tr')) 'feed per revolution visible'
    Assert-True ($summary.Contains('fz: 0.5 mm/dent')) 'feed per tooth visible'
    $map=Get-TsmOperationTemplateMap $row
    Assert-Equal $map['operation.f_mm_rev'] 2.5 'template explicit F mapping'
}

Write-Host "`nDual tool stations: CAM inventory cross-check" -ForegroundColor Cyan
Test-Case 'two T1 native tool instances with SAME PDM do not collapse into one pocket' {
    $src=[pscustomobject]@{
        machine='B500';cam='Source';camPdmId='CAM-S';inventoryCoverage='Complete'
        pockets=@([pscustomobject]@{carrier='Tourelle';carrierKind='toolholder';pocket='T1-P1';toolCount=1;tools=@(
            [pscustomobject]@{toolPdmId='TOOL-R08';toolName='R0.8';nativeToolKey='1981'})})
        unlocatedTools=@()
    }
    $inventory=@(
        [pscustomobject]@{nativeToolKey='1981';toolPdmId='TOOL-R08';toolName='R0.8';toolNumber='1'},
        [pscustomobject]@{nativeToolKey='1982';toolPdmId='TOOL-R08';toolName='R0.8';toolNumber='1'}
    )
    $missing=@(Get-TsmPocketUnlocatedTools -Setup $src -CamTools $inventory)
    Assert-Equal $missing.Count 1 'second native instance is preserved despite the same PDM'
    Assert-Equal $missing[0].nativeToolKey '1982' 'second native tool identity survives'
    $src.unlocatedTools=$missing
    $dst=[pscustomobject]@{
        machine='B500';cam='Target';camPdmId='CAM-T';inventoryCoverage='Complete'
        pockets=@([pscustomobject]@{carrier='Tourelle';carrierKind='toolholder';pocket='T1-P1';toolCount=0;tools=@()})
        unlocatedTools=@()
    }
    $rows=@(Compare-TsmPocketSetups $src $dst)
    Assert-Equal (@($rows|Where-Object Action -eq 'Review').Count) 1 'one unlocated tool is shown for review'
    $unlocated=@($rows|Where-Object { $_.Slot -like 'UNLOCATED*' })
    Assert-Equal $unlocated.Count 1 'unlocated row displayed'
    Assert-Equal $unlocated[0].DisplaySlot 'T1 ?' 'T hint is in pocket column'
    Assert-Equal $unlocated[0].SourceTool 'R0.8' 'tool column has name only'
    Assert-True (Test-TsmPocketComparisonVisible $unlocated[0] '' $true $true $true) 'unlocated rows survive turret-only and hide-empty filters'
    Assert-Throws { New-TsmPocketTransferPlan -Source $src -Target $dst -Rows $rows -SelectedSlots @($unlocated[0].Slot) } 'not eligible'
}
Test-Case 'destination with unlocated tool cannot queue any automatic addition' {
    $src=[pscustomobject]@{machine='B500';camPdmId='CAM-1';pockets=@(
        [pscustomobject]@{carrier='Turret';pocket='P1';toolCount=1;toolPdmId='TOOL-A';toolName='A'})}
    $dst=[pscustomobject]@{machine='B500';camPdmId='CAM-2';inventoryCoverage='Complete';pockets=@(
        [pscustomobject]@{carrier='Turret';pocket='P1';toolCount=0;toolPdmId='';toolName=''})
        unlocatedTools=@([pscustomobject]@{toolPdmId='TOOL-B';toolName='Other T1';nativeToolKey='2022'})}
    $rows=@(Compare-TsmPocketSetups $src $dst)
    Assert-Throws { New-TsmPocketTransferPlan -Source $src -Target $dst -Rows $rows -SelectedSlots @('TURRET / P1') } 'unlocated'
    $dst.unlocatedTools=@();$dst.inventoryCoverage='Partial'
    Assert-Throws { New-TsmPocketTransferPlan -Source $src -Target $dst -Rows $rows -SelectedSlots @('TURRET / P1') } 'incomplete'
}
Test-Case 'pocket native inventory cross-check never writes or infers T/P mapping' {
    $mod=[IO.File]::ReadAllText($pocketModule)
    foreach($term in @('Get-TsmPocketUnlocatedTools','Get-TsmPocketUnlocatedReviewRows',
        'GetTools($doc,[bool]$usedOnly)','tool instance(s) have NO verified pocket',
        'individual mounting positions')) {
        Assert-True ($mod.Contains($term)) ('pocket reconciliation missing '+$term)
    }
    Assert-True (-not [regex]::IsMatch((Remove-TsmGuardedAddFunctionForTest $mod),'\.SetToolInPocket\(')) 'no move writes outside guarded function'
    $scan=$mod.Substring($mod.IndexOf('function Get-TsmPocketLiveSetup'),$mod.IndexOf('function Save-TsmPocketSetup')-$mod.IndexOf('function Get-TsmPocketLiveSetup'))
    Assert-True (-not [regex]::IsMatch($scan,'\.(?:LoadToolInPocket|SetToolInPocket)\(')) 'scanner remains read-only'
}


Write-Host "`nPocket grid visual order (no inferred T/P mapping)" -ForegroundColor Cyan
Test-Case 'native T order does not derive station from physical POT or D correction' {
    $rows=@(
        [pscustomobject]@{Slot='ELEMENT DE MACHINE 6 / POT 104';DisplaySlot='T5 | ELEMENT DE MACHINE 6 / POT 104';SourceTool='Drill';TargetTool=''},
        [pscustomobject]@{Slot='ELEMENT DE MACHINE 6 / POT 109';DisplaySlot='T10 | ELEMENT DE MACHINE 6 / POT 109';SourceTool='R0.2';TargetTool=''},
        [pscustomobject]@{Slot='CAM LOGICAL / TOURELLE / T2-P2';DisplaySlot='TOURELLE / T2-P2';SourceTool='B';TargetTool=''},
        [pscustomobject]@{Slot='ELEMENT DE MACHINE 6 / POT 101';SourceTool='Unknown position';TargetTool=''},
        [pscustomobject]@{Slot='CAM LOGICAL / TOURELLE / T1-P1';DisplaySlot='TOURELLE / T1-P1';SourceTool='A';TargetTool=''}
    )
    $sorted=@($rows | Sort-Object { Get-TsmPocketDisplaySortKey $_ })
    Assert-Equal $sorted[0].DisplaySlot 'TOURELLE / T1-P1' 'T1 first'
    Assert-Equal $sorted[1].DisplaySlot 'TOURELLE / T2-P2' 'T2 next'
    Assert-Equal $sorted[2].Slot 'ELEMENT DE MACHINE 6 / POT 104' 'T5 uses native Pot label, not physical POT 104 arithmetic'
    Assert-Equal $sorted[3].Slot 'ELEMENT DE MACHINE 6 / POT 109' 'T10 after T5'
    Assert-Equal $sorted[4].Slot 'ELEMENT DE MACHINE 6 / POT 101' 'raw unassociated physical POT does not imply T1'
}
Test-Case 'multi-position turret tools sort T1-P1, T1-P2, T2-P1 without merging' {
    $rows=@(
        [pscustomobject]@{Slot='TOURELLE / T2-P1';SourceTool='B';TargetTool=''},
        [pscustomobject]@{Slot='TOURELLE / T1-P2';SourceTool='A2';TargetTool=''},
        [pscustomobject]@{Slot='TOURELLE / T1-P1';SourceTool='A1';TargetTool=''},
        [pscustomobject]@{Slot='UNLOCATED / SOURCE #3';SourceTool='T1 - other instance';TargetTool=''}
    )
    $sorted=@($rows | Sort-Object { Get-TsmPocketDisplaySortKey $_ })
    $actualOrder=@($sorted | ForEach-Object { [string]$_.Slot }) -join ' | '
    Assert-Equal $actualOrder 'TOURELLE / T1-P1 | TOURELLE / T1-P2 | UNLOCATED / SOURCE #3 | TOURELLE / T2-P1' 'T/P order is natural, unlocated tool retained'
    Assert-Equal @($sorted).Count 4 'sorting does not remove either T1 instance'
}
Test-Case 'display sorting is not used for transfers or native-pocket association' {
    $mod=[IO.File]::ReadAllText($pocketModule)
    Assert-True ($mod.Contains('Sort-Object { Get-TsmPocketDisplaySortKey $_ }')) 'grid render uses natural station order'
    $comparison=$mod.Substring(0,$mod.IndexOf('function Get-TsmPocketDisplaySortKey'))
    Assert-True (-not $comparison.Contains('Get-TsmPocketDisplaySortKey')) 'pocket comparison does not call display sorter'
    $planStart=$mod.IndexOf('function New-TsmPocketTransferPlan')
    $planEnd=$mod.IndexOf('function Save-TsmPocketTransferPlan')
    $plan=$mod.Substring($planStart,$planEnd-$planStart)
    Assert-True (-not $plan.Contains('Get-TsmPocketDisplaySortKey')) 'transfer plan does not call display sorter'
    Assert-True (-not [regex]::IsMatch((Remove-TsmGuardedAddFunctionForTest $mod),'\.SetToolInPocket\(')) 'no move writes outside guarded function'
    $scan=$mod.Substring($mod.IndexOf('function Get-TsmPocketLiveSetup'),$mod.IndexOf('function Save-TsmPocketSetup')-$mod.IndexOf('function Get-TsmPocketLiveSetup'))
    Assert-True (-not [regex]::IsMatch($scan,'\.(?:LoadToolInPocket|SetToolInPocket)\(')) 'scanner remains read-only'
}
Write-Host "`nNative CAM Pot (logical preview, no inferred physical assignment)" -ForegroundColor Cyan
Test-Case 'read exact native Pot and carrier, reject D or ambiguous values' {
    $p=Get-TsmPocketNativePosition "Pot = T1 - P2`r`nElementMontageOutil = Tourelle`r`nPorteOutil = Tourelle"
    Assert-Equal $p.Position 'T1-P2' 'explicit dual position'
    Assert-Equal $p.Carrier 'TOURELLE' 'explicit carrier'
    $p=Get-TsmPocketNativePosition "Pot = T5`nElementMontageOutil = Tourelle"
    Assert-Equal $p.Position 'T5' 'plain native station'
    Assert-True ($null -eq (Get-TsmPocketNativePosition "Pot = D101`nElementMontageOutil = Tourelle")) 'D is not a pocket'
    Assert-True ($null -eq (Get-TsmPocketNativePosition "Pot = POT 101`nElementMontageOutil = Tourelle")) 'raw pocket name is not a T position'
    Assert-True ($null -eq (Get-TsmPocketNativePosition "Pot = T1-P1`nPot = T1-P2`nElementMontageOutil = Tourelle")) 'ambiguous values refused'
    Assert-True ($null -eq (Get-TsmPocketNativePosition 'Pot = T1-P1')) 'carrier required'
}
Test-Case 'B500 dual tools from Inspector pattern pair by native Pot and remain non-actionable' {
    # Reduced, anonymized fixture from both v9.19.31 Inspector files.
    $src=[pscustomobject]@{machine='B500';camPdmId='S';inventoryCoverage='Complete';pockets=@([pscustomobject]@{carrier='Machine';pocket='POT 104';toolCount=0});unlocatedTools=@()}
    $dst=[pscustomobject]@{machine='B500';camPdmId='D';inventoryCoverage='Complete';pockets=@([pscustomobject]@{carrier='Machine';pocket='POT 104';toolCount=0});unlocatedTools=@()}
    $source=@();$target=@()
    foreach($r in @(@('T1 - P1','2017','1743','R08-MS','R08-MS'),@('T1 - P2','2065','48764','R08-MS','R08-P'),@('T2 - P1','2174','1840','R04-MS','R04-MS'),@('T2 - P2','2222','49069','R04-MS','R04-P'))){
        $p=Get-TsmPocketNativePosition ('Pot = '+$r[0]+"`nElementMontageOutil = Tourelle")
        $source += [pscustomobject]@{nativeToolKey=$r[1];logicalPosition=$p.Position;logicalCarrier=$p.Carrier;toolName=$r[3];toolPdmId=$r[3]}
        $target += [pscustomobject]@{nativeToolKey=$r[2];logicalPosition=$p.Position;logicalCarrier=$p.Carrier;toolName=$r[4];toolPdmId=$r[4]}
    }
    $src.unlocatedTools=@(Get-TsmPocketUnlocatedTools $src $source)
    $dst.unlocatedTools=@(Get-TsmPocketUnlocatedTools $dst $target)
    $rows=@(Compare-TsmPocketSetups $src $dst | Where-Object {$_.Slot -like 'CAM LOGICAL*'} | Sort-Object {Get-TsmPocketDisplaySortKey $_})
    Assert-Equal $rows.Count 4 'four native positions, not eight unlocated rows'
    Assert-Equal ($rows.Action -join ',') 'Match,Conflict,Match,Conflict' 'logical identity matches independent of physical verification'
    Assert-Equal $rows[1].SourceNativeToolKey '2065' 'second source tool retained'
    Assert-Equal $rows[1].TargetNativeToolKey '48764' 'correct second destination tool'
    Assert-True (-not $rows[0].PhysicalPocketVerified) 'logical evidence is not physical ownership'
    Assert-Throws {New-TsmPocketTransferPlan $src $dst $rows @($rows[0].Slot)} 'unlocated'
    $src.unlocatedTools+= [pscustomobject]@{nativeToolKey='9999';logicalPosition='T1-P1';logicalCarrier='TOURELLE';toolName='Duplicate';toolPdmId='OTHER'}
    $ambiguous=@(Compare-TsmPocketSetups $src $dst)
    Assert-Equal (@($ambiguous|Where-Object {$_.Slot -like 'UNLOCATED*'}).Count) 3 'duplicate logical position remains three individual review rows'
}
Write-Host "`nCompact Tool Sync and independent carrier filters" -ForegroundColor Cyan
Test-Case 'compact position labels retain real key and do not duplicate the tool name' {
    $slot=[pscustomobject]@{carrier='Element machine 6';carrierKind='toolholder';pocket='POT 109';toolCount=1;tools=@([pscustomobject]@{nativeToolKey='A';toolPdmId='ID';toolName='TR_20_INT_R0.2';logicalPosition='T10';logicalCarrier='TOURELLE'})}
    $src=[pscustomobject]@{machine='B500';camPdmId='S';pockets=@($slot)}
    $dst=[pscustomobject]@{machine='B500';camPdmId='D';pockets=@([pscustomobject]@{carrier='Element machine 6';carrierKind='toolholder';pocket='POT 109';toolCount=0})}
    $r=@(Compare-TsmPocketSetups $src $dst)[0]
    Assert-Equal $r.DisplaySlot 'T10' 'native T position only'
    Assert-Equal $r.SourceTool 'TR_20_INT_R0.2' 'name only'
    Assert-Equal $r.Slot 'ELEMENT MACHINE 6 / POT 109' 'native key retained'
    $plan=New-TsmPocketTransferPlan $src $dst @($r) @($r.Slot)
    Assert-Equal $plan.additions[0].pocket $r.Slot 'plan uses internal key, not compact label'
    Assert-Equal (Get-TsmPocketCompactLabel $slot @() 'Turret') 'POT 109' 'no invented T number for empty pocket'
}
Test-Case 'carrier checkboxes independently include turret, physical and virtual magazine' {
    $slots=@(
        [pscustomobject]@{carrier='Tourelle';carrierKind='toolholder';pocket='T1-P1';toolCount=1;toolPdmId='A';toolName='A'},
        [pscustomobject]@{carrier='Magazine';carrierKind='magazine';pocket='POT 2';toolCount=1;toolPdmId='B';toolName='B'},
        [pscustomobject]@{carrier='TopSolidVirtualMagazine';carrierKind='magazine';pocket='POT 3';toolCount=1;toolPdmId='C';toolName='C'},
        [pscustomobject]@{carrier='Magasin virtuel';carrierKind='magazine';pocket='POT 4';toolCount=0}
    )
    $src=[pscustomobject]@{machine='B500';camPdmId='S';pockets=$slots}
    $dst=[pscustomobject]@{machine='B500';camPdmId='D';pockets=@($slots | ForEach-Object {[pscustomobject]@{carrier=$_.carrier;carrierKind=$_.carrierKind;pocket=$_.pocket;toolCount=0}})}
    $rows=@(Compare-TsmPocketSetups $src $dst)
    Assert-Equal (@($rows|Where-Object {Test-TsmPocketComparisonVisible $_ '' $true $true $false $false $false}).Count) 2 'default hides virtual and empty'
    Assert-Equal (@($rows|Where-Object {Test-TsmPocketComparisonVisible $_ '' $true $false $false $true $true}).Count) 1 'virtual independently visible'
    Assert-Equal (@($rows|Where-Object {Test-TsmPocketComparisonVisible $_ '' $false $false $false $true $true}).Count) 2 'virtual empty visible when requested'
    Assert-Equal (@($rows|Where-Object {Test-TsmPocketComparisonVisible $_ '' $true $true $false $true $false}).Count) 1 'turret only'
    Assert-Equal (@($rows|Where-Object {Test-TsmPocketComparisonVisible $_ '' $true $true $false $false $true}).Count) 1 'physical magazine only'
    $v=@($rows|Where-Object {$_.IsVirtual -and $_.SourceCount -eq 1})[0]
    Assert-Equal $v.Action 'Review' 'virtual pocket diagnostic only'
    Assert-Throws {New-TsmPocketTransferPlan $src $dst $rows @($v.Slot)} 'not eligible'
    $v.Action='Add'
    Assert-Throws {New-TsmPocketTransferPlan $src $dst $rows @($v.Slot)} 'not eligible'
}
Test-Case 'virtual-only native tool remains unresolved for physical planning but does not duplicate display' {
    $slot=[pscustomobject]@{carrier='VirtualMagazine';carrierKind='virtual';pocket='POT 1';toolCount=1;tools=@([pscustomobject]@{nativeToolKey='V1';toolPdmId='X';toolName='X'})}
    $setup=[pscustomobject]@{pockets=@($slot);unlocatedTools=@()}
    $setup.unlocatedTools=@(Get-TsmPocketUnlocatedTools $setup @([pscustomobject]@{nativeToolKey='V1';toolPdmId='X';toolName='X'}))
    Assert-Equal $setup.unlocatedTools.Count 1 'physical safety guard retained'
    Assert-Equal (@(Get-TsmPocketUnlocatedReviewRows $setup $setup).Count) 0 'virtual row not duplicated as unknown'
}
Write-Host "`nMaster tool identity and synchronization draft" -ForegroundColor Cyan
Test-Case 'native occurrence evidence recovers exact PDM IDs and stickout from both inspector fixtures' {
    $fixture=Get-Content -LiteralPath (Join-Path $PSScriptRoot 'Pocket-Identity-Fixture.json') -Raw | ConvertFrom-Json
    $a=@{};$b=@{}
    foreach($t in $fixture.master){$a[$t.position]=Get-TsmPocketOccurrenceEvidence $t.camParameters}
    foreach($t in $fixture.target){$b[$t.position]=Get-TsmPocketOccurrenceEvidence $t.camParameters}
    Assert-Equal $a['T10'].identityOrigin 'Native all-versions PDM' 'readback provenance'
    Assert-Equal $a['T10'].toolPdmId $b['T10'].toolPdmId 'same PDM, even without typed object'
    Assert-Equal (Get-TsmPocketIdentityComparison $a['T10'] $b['T10']).Action 'Adjust' '8 mm mounting difference'
    Assert-True ([Math]::Abs($a['T10'].stickoutMm-$b['T10'].stickoutMm-8) -lt 0.001) 'actual measured delta'
    Assert-Equal (Get-TsmPocketIdentityComparison $a['T12'] $b['T12']).Action 'Match' 'T12'
    Assert-Equal (Get-TsmPocketIdentityComparison $a['T17'] $b['T17']).Action 'Match' 'T17'
    Assert-Equal (Get-TsmPocketIdentityComparison $a['T1-P2'] $b['T1-P2']).Action 'Conflict' 'different insert assembly'
    Assert-Equal $a['T9'].toolPdmId $b['T14'].toolPdmId 'same tool at another station'
    Assert-True (-not $b.ContainsKey('T11')) 'used-tool inspector is not a mounted inventory'
    $bad=Get-TsmPocketOccurrenceEvidence ($fixture.master[0].camParameters) '19_WRONG&7_1'
    Assert-Equal $bad.toolPdmId '' 'conflicting identifiers fail closed'
}
Test-Case 'single destination tool remains an array and compares by native PDM rather than name' {
    $a=[pscustomobject]@{carrier='Turret';pocket='P1';toolCount=1;tools=@([pscustomobject]@{toolPdmId='ID';toolName='Master';stickoutMm=38})}
    $b=[pscustomobject]@{carrier='Turret';pocket='P1';toolCount=1;tools=@([pscustomobject]@{toolPdmId='ID';toolName='Target';stickoutMm=30})}
    $src=[pscustomobject]@{machine='B500';camPdmId='S';pockets=@($a)}
    $dst=[pscustomobject]@{machine='B500';camPdmId='D';pockets=@($b)}
    $row=@(Compare-TsmPocketSetups $src $dst)[0]
    Assert-Equal $row.Action 'Adjust' 'not false PDM conflict'
    Assert-Equal $row.Proposal 'Adjust mounting' 'mounting intent'
    $b.tools[0].stickoutMm=38
    Assert-Equal (@(Compare-TsmPocketSetups $src $dst)[0]).Action 'Match' 'same tool'
    $b.tools[0].toolPdmId='';$b.tools[0].toolName='Master'
    Assert-Equal (@(Compare-TsmPocketSetups $src $dst)[0]).Action 'Review' 'name alone does not prove identity'
}
Test-Case 'draft permits planning adds and moves but verified-add guard stays in place' {
    $src=[pscustomobject]@{machine='B500';camPdmId='S';pockets=@(
        [pscustomobject]@{carrier='Turret';pocket='P1';toolCount=1;toolPdmId='A';toolName='A'},
        [pscustomobject]@{carrier='Turret';pocket='P2';toolCount=1;toolPdmId='B';toolName='B'},
        [pscustomobject]@{carrier='Turret';pocket='P3';toolCount=1;toolPdmId='C';toolName='C'})}
    $dst=[pscustomobject]@{machine='B500';camPdmId='D';inventoryCoverage='Partial';unlocatedTools=@();pockets=@(
        [pscustomobject]@{carrier='Turret';pocket='P1';toolCount=0},
        [pscustomobject]@{carrier='Turret';pocket='P2';toolCount=1;toolPdmId='C';toolName='C'},
        [pscustomobject]@{carrier='Turret';pocket='P3';toolCount=1;toolPdmId='B';toolName='B'})}
    $rows=@(Compare-TsmPocketSetups $src $dst)
    Assert-Equal $rows[0].Proposal 'Add' 'empty pocket intent'
    Assert-Equal $rows[1].Proposal 'Move / reassign' 'unique existing instance elsewhere'
    Assert-Equal $rows[1].MoveFrom 'TURRET / P3' 'native location retained'
    $plan=New-TsmPocketMasterDraft $src $dst $rows @($rows[0].Slot,$rows[1].Slot)
    Assert-Equal $plan.status 'DRAFT_NOT_APPLIED' 'non-executable preview'
    Assert-Equal $plan.changes.Count 2 'selected changes preserved'
    Assert-Throws {New-TsmPocketTransferPlan $src $dst $rows @($rows[0].Slot)} 'incomplete'
    $src.pockets[0].toolPdmId='B'
    $rows=@(Compare-TsmPocketSetups $src $dst)
    Assert-True ($rows[0].Proposal -ne 'Move / reassign') 'repeated PDM in master is not a unique move'
}
Test-Case 'inventory diagnostic preserves both CAMs and native owner trace without applying' {
    $src=[pscustomobject]@{camPdmId='S';camInventory=@([pscustomobject]@{nativeToolKey='11';ownerTrace=@([pscustomobject]@{nativeKey='22';isPocket=$true})})}
    $dst=[pscustomobject]@{camPdmId='D';pockets=@([pscustomobject]@{nativePocketKey='33';toolCount=0})}
    $diag=New-TsmPocketInventoryDiagnostic $src $dst @([pscustomobject]@{Action='Add'})
    Assert-Equal $diag.status 'READ_ONLY_NOT_APPLIED' 'read-only status'
    Assert-Equal $diag.source.camInventory[0].ownerTrace[0].nativeKey '22' 'native owner'
    Assert-Equal $diag.destination.pockets[0].nativePocketKey '33' 'native pocket'
    Assert-Equal $diag.comparison[0].Action 'Add' 'comparison'
    Assert-Throws {New-TsmPocketInventoryDiagnostic $src $src @()} 'distinct'
}

Write-Host "`nGuarded single Add (no live TopSolid)" -ForegroundColor Cyan
Test-Case 'only guarded Add and Move can write native pockets' {
    $text=[IO.File]::ReadAllText($pocketModule)
    Assert-Equal ([regex]::Matches($text,'\.LoadToolInPocket\(').Count) 1 'one load call'
    $outside=Remove-TsmGuardedAddFunctionForTest $text
    Assert-True (-not [regex]::IsMatch($outside,'\.(?:LoadToolInPocket|SetToolInPocket)\(')) 'no write outside guarded add'
    Assert-Equal ([regex]::Matches($text,'\.SetToolInPocket\(').Count) 1 'one guarded move call, no replacement'
    foreach($marker in @('StartModification','EndModification($false,$false)','Get-TsmAddOperationLinks','Get-TsmAddPocketFingerprint','Get-TsmVerifiedAddCandidate')){
        Assert-True ($text.Contains($marker)) ('required guard '+$marker)
    }
}
Test-Case 'mounted stick-out mismatch requires adjustment and exact final readback' {
    Assert-True (Test-TsmAddStickoutMatches 37 37) 'already matches'
    Assert-True (-not (Test-TsmAddStickoutMatches 30 37)) 'initial mismatch'
    Assert-True (-not (Test-TsmAddStickoutMatches $null 37)) 'missing readback'
    Assert-True (-not (Test-TsmAddStickoutMatches ([double]::NaN) 37)) 'invalid readback'
    $master=[pscustomobject]@{toolPdmId='A';precisePdmId='AR';logicalPosition='T5';logicalCarrier='TOURELLE'}
    Assert-TsmAddLoadedIdentity $master $master
    $wrong=[pscustomobject]@{toolPdmId='A';precisePdmId='BR';logicalPosition='T5';logicalCarrier='TOURELLE'}
    Assert-Throws {Assert-TsmAddLoadedIdentity $wrong $master} 'revision'
    $text=[IO.File]::ReadAllText($pocketModule)
    $load=$text.IndexOf('$loaded=@($api.LoadToolInPocket(')
    $adjust=$text.IndexOf('Assert-TsmAddStickoutSupported $e.stickoutMm $candidate.Tool.stickoutMm')
    $readback=$text.IndexOf('$e=Get-TsmPocketLiveEvidence $after[0]')
    $commit=$text.IndexOf('$script:Application.EndModification($true,$true)',$load)
    Assert-True ($load -ge 0 -and $load -lt $readback -and $readback -lt $adjust -and $adjust -lt $commit) 'load then readback then verify then commit'
    Assert-True ($text.Contains('$script:CamParameters.IsReadOnly($id)')) 'read-only check'
    Assert-TsmAddStickoutSupported 37 37
    Assert-Throws {Assert-TsmAddStickoutSupported 30 38} 'articulation'
    Assert-True (-not $text.Contains('function Set-TsmAddMountedStickout')) 'no calculated stick-out setter'
    Assert-True ($text.Contains('tsm-mounted-articulation-diagnostic-v1')) 'mounting export schema'
}
Test-Case 'native mounting angles preserve zero, 180 and distinct turret occurrences' {
    $fixture=Get-Content -LiteralPath (Join-Path $PSScriptRoot 'Pocket-Mounting-Angles-Fixture.json') -Raw | ConvertFrom-Json
    Assert-Equal @($fixture).Count 15 'all master instances'
    foreach($row in $fixture){
        $e=Get-TsmPocketOccurrenceEvidence $row.camParameters
        Assert-Equal $e.logicalPosition $row.position 'native position'
        foreach($field in @('indexationDeg','orientationDeg','inclinationDeg')){Assert-True (Test-TsmMountAngleMatches $e.$field $row.$field) ('native '+$field)}
    }
    Assert-True (Test-TsmMountAngleMatches -180 180) 'equivalent half turn'
    Assert-True (-not (Test-TsmMountAngleMatches 0 180)) 'wrong indexing'
    Assert-True (-not (Test-TsmMountAngleMatches $null 0)) 'unknown is not zero'
    Assert-Equal (Get-TsmPocketAngleDegrees @('-12,5°')) -12.5 'decimal comma'
    Assert-True ($null -eq (Get-TsmPocketAngleDegrees @('0°','180°'))) 'ambiguous angle'
    $a=[pscustomobject]@{toolPdmId='A';precisePdmId='A1';stickoutMm=37;indexationDeg=180;orientationDeg=0;inclinationDeg=0}
    $b=[pscustomobject]@{toolPdmId='A';precisePdmId='A1';stickoutMm=37;indexationDeg=0;orientationDeg=0;inclinationDeg=0}
    Assert-Equal (Get-TsmPocketIdentityComparison $a $b).Action 'Adjust' 'same tool different index'
    $b.indexationDeg=180
    Assert-Equal (Get-TsmPocketIdentityComparison $a $b).Action 'Match' 'same index'
    $text=[IO.File]::ReadAllText($pocketModule)
    $adjust=$text.IndexOf('try{Set-TsmAddMountedAngle $actual[0]')
    $readback=$text.IndexOf('$e=Get-TsmPocketLiveEvidence $after[0]')
    $commit=$text.IndexOf('$script:Application.EndModification($true,$true)',$readback)
    Assert-True ($adjust -ge 0 -and $adjust -lt $readback -and $readback -lt $commit) 'adjust and reread before commit'
    Assert-True ($text.Contains('($DesiredDegrees*[Math]::PI/180.0)')) 'SI radian conversion'
}
Test-Case 'real B500 fixture preserves unresolved-tool safety gate' {
    $f=Get-Content -LiteralPath (Join-Path $PSScriptRoot 'Pocket-Add-Inventory-Fixture.json') -Raw | ConvertFrom-Json
    $rows=@(Compare-TsmPocketSetups $f.source $f.destination)
    $adds=@($rows|Where-Object {$_.Action -eq 'Add'}|ForEach-Object {$_.DisplaySlot}|Sort-Object)
    Assert-Equal ($adds -join ',') 'T13,T5,T6' 'three observed candidate additions'
    Assert-Equal @($f.destination.unlocatedTools).Count 6 'six unlocated instances'
    $r=@($rows|Where-Object {$_.DisplaySlot -eq 'T5'})[0]
    Assert-Throws {Get-TsmVerifiedAddCandidate $f.source $f.destination $rows $r.Slot} 'unlocated'
}
Test-Case 'verified single Add rejects incomplete or ambiguous inventory and keeps native IDs separate' {
    $tool=[pscustomobject]@{nativeToolKey='11';toolPdmId='A';toolName='A';logicalPosition='T5';logicalCarrier='TOURELLE';precisePdmId='A_REV';stickoutMm=37;indexationDeg=180;orientationDeg=0;inclinationDeg=0}
    $sp=[pscustomobject]@{carrier='Turret';carrierKind='toolholder';pocket='Pot 104';nativePocketKey='613';nativeCarrierKey='431';toolCount=1;toolPdmId='A';toolName='A';tools=@($tool);pocketAmbiguous=$false}
    $tp=[pscustomobject]@{carrier='Turret';carrierKind='toolholder';pocket='Pot 104';nativePocketKey='645';nativeCarrierKey='440';toolCount=0;toolPdmId='';toolName='';tools=@();pocketAmbiguous=$false}
    $src=[pscustomobject]@{machine='B500';camPdmId='S';inventoryCoverage='Complete';inventoryReadFailures=@();virtualInventoryStatus='Enumerated';pockets=@($sp);camInventory=@($tool);unlocatedTools=@()}
    $dst=[pscustomobject]@{machine='B500';camPdmId='D';inventoryCoverage='Complete';inventoryReadFailures=@();virtualInventoryStatus='Enumerated';pockets=@($tp);camInventory=@();unlocatedTools=@()}
    $rows=@(Compare-TsmPocketSetups $src $dst)
    $c=Get-TsmVerifiedAddCandidate $src $dst $rows $rows[0].Slot
    Assert-Equal $c.SourcePocket.nativePocketKey '613' 'master key'
    Assert-Equal $c.TargetPocket.nativePocketKey '645' 'destination key'
    $tool.indexationDeg=$null
    Assert-Throws {Get-TsmVerifiedAddCandidate $src $dst $rows $rows[0].Slot} 'mounting angle unavailable'
    $tool.indexationDeg=180
    $dst.virtualInventoryStatus='Partial'
    Assert-Throws {Get-TsmVerifiedAddCandidate $src $dst $rows $rows[0].Slot} 'Incomplete'
    $dst.virtualInventoryStatus='Enumerated';$tp.nativeCarrierKey=''
    Assert-Throws {Get-TsmVerifiedAddCandidate $src $dst $rows $rows[0].Slot} 'physical pocket'
    $tp.nativeCarrierKey='440'
    # Distinct native destination occurrence of the same PDM, in another slot.
    $existing=[pscustomobject]@{nativeToolKey='99';toolPdmId='A';precisePdmId='A_REV';logicalPosition='T6';logicalCarrier='TOURELLE'}
    $dst.camInventory=@($existing)
    Assert-Throws {Get-TsmVerifiedAddCandidate $src $dst $rows $rows[0].Slot} 'Existing destination PDM instance'
    # Exercise the logical-position gate independently, using a different PDM.
    $existing.toolPdmId='B';$existing.precisePdmId='B_REV';$existing.logicalPosition='T5'
    Assert-Throws {Get-TsmVerifiedAddCandidate $src $dst $rows $rows[0].Slot} 'logical position'
    $dst.camInventory=@()
    Assert-Equal (Get-TsmVerifiedAddCandidate $src $dst $rows $rows[0].Slot).Tool.nativeToolKey '11' 'safe candidate still accepted'
}

Test-Case 'joint diagnostic targets actual driving elements and preserves no-write boundary' {
    Assert-True (Test-TsmMountJointCandidateName 'Pilotage de liaison 21') 'joint driving'
    Assert-True (Test-TsmMountJointCandidateName 'Glissière 2 <8157>') 'slider'
    Assert-True (-not (Test-TsmMountJointCandidateName 'Gestion des règles de mouvements de liaison machine')) 'not a joint driver'
    $text=[IO.File]::ReadAllText($pocketModule)
    foreach($required in @('GetTypeFullName($Element)','GetProperties($Element)','GetPropertyRealValue($Element,$name)','GetPropertyRealUnit($Element,$name','GetParent($Element)','jointElementEvidence=$joints')){Assert-True ($text.Contains($required)) $required}
    Assert-True (-not $text.Contains('function Set-TsmAddMountedStickout')) 'no calculated stick-out writer'
}

# Native ElementId is a document-scoped value identity. PSCustomObject
# wrappers do not implement that equality contract on Windows PowerShell.
# Test-only type; never loaded by the production application.
if (-not ('Tsm.Tests.NativeElement' -as [type])) {
    Add-Type -TypeDefinition @'
namespace Tsm.Tests {
    public struct NativeElement : System.IEquatable<NativeElement> {
        public string Id { get; private set; }
        public string DocumentId { get; private set; }
        public string Type { get; private set; }
        public bool IsEmpty { get { return string.IsNullOrEmpty(Id); } }
        public NativeElement(string documentId, string id, string type) : this() {
            DocumentId = documentId; Id = id; Type = type;
        }
        public bool Equals(NativeElement other) {
            return string.Equals(Id, other.Id, System.StringComparison.Ordinal)
                && string.Equals(DocumentId, other.DocumentId, System.StringComparison.Ordinal);
        }
        public override bool Equals(object other) {
            return other is NativeElement && Equals((NativeElement)other);
        }
        public override int GetHashCode() {
            return (DocumentId ?? "").GetHashCode() ^ (Id ?? "").GetHashCode();
        }
    }
}
'@
}
Write-Host "`nMounted editor handoff (no live TopSolid)" -ForegroundColor Cyan
Test-Case 'editor candidate requires exact single destination occurrence and native identity' {
    $tool=[pscustomobject]@{nativeToolKey='42';toolPdmId='A';precisePdmId='A_0_2';logicalPosition='T10';logicalCarrier='TOURELLE'}
    $target=[pscustomobject]@{inventoryCoverage='Complete';camInventory=@($tool)}
    $row=[pscustomobject]@{IsVirtual=$false;TargetCount=1;TargetNativeToolKey='42';TargetPdmId='A'}
    Assert-Equal (Get-TsmEditorCandidate $target $row).nativeToolKey '42' 'exact native occurrence'
    $row.TargetPdmId='B';Assert-Throws {Get-TsmEditorCandidate $target $row} 'identity'
    $row.TargetPdmId='A';$row.IsVirtual=$true;Assert-Throws {Get-TsmEditorCandidate $target $row} 'non-virtual'
    $row.IsVirtual=$false;$target.inventoryCoverage='Partial';Assert-Throws {Get-TsmEditorCandidate $target $row} 'incomplete'
    $target.inventoryCoverage='Complete';$target.camInventory=@($tool,$tool);Assert-Throws {Get-TsmEditorCandidate $target $row} 'not unique'
}
Test-Case 'BETA magazine Add and spindle editor use native pocket evidence without invented T numbers' {
    $f=Get-Content -LiteralPath (Join-Path $PSScriptRoot 'Pocket-Beta-Inventory-Fixture.json') -Raw | ConvertFrom-Json
    $rows=@(Compare-TsmPocketSetups $f.source $f.destination)
    $adds=@($rows|Where-Object {$_.Action -eq 'Add'})
    Assert-Equal $adds.Count 2 'two magazine additions'
    foreach($r in $adds){
        $c=Get-TsmVerifiedAddCandidate $f.source $f.destination $rows $r.Slot
        Assert-Equal $c.TargetPocket.carrierKind 'magazine' 'physical magazine'
        Assert-Throws {Get-TsmEditorCandidate $f.destination $r} 'non-virtual'
    }
    $r=@($rows|Where-Object {$_.TargetNativeToolKey -eq '1019'})[0]
    $e=Get-TsmEditorCandidate $f.destination $r
    Assert-Equal $e.PhysicalPocket.nativePocketKey '442' 'verified spindle pocket'
    $f.destination.pockets|Where-Object {$_.nativePocketKey -eq '442'}|ForEach-Object {$_.pocketAmbiguous=$true}
    Assert-Throws {Get-TsmEditorCandidate $f.destination $r} 'not verified'
    $f.destination.unlocatedTools=@([pscustomobject]@{nativeToolKey='999'})
    Assert-Throws {Get-TsmVerifiedAddCandidate $f.source $f.destination $rows $adds[0].Slot} 'unlocated'
}
Test-Case 'editor selection rejects absent or conflicting tool and operation' {
    $op=[Tsm.Tests.NativeElement]::new('D','10','Creation')
    $tool=[Tsm.Tests.NativeElement]::new('D','42','Tool')
    $wrong=[Tsm.Tests.NativeElement]::new('D','43','Tool')
    $sameOp=[Tsm.Tests.NativeElement]::new('D','10','Creation')
    $sameTool=[Tsm.Tests.NativeElement]::new('D','42','Tool')
    $foreignOp=[Tsm.Tests.NativeElement]::new('S','10','Creation')
    $foreignTool=[Tsm.Tests.NativeElement]::new('S','42','Tool')
    Assert-True (Test-TsmEditorSelection $sameOp $null $op $tool) 'exact operation'
    Assert-True (Test-TsmEditorSelection $null $sameTool $op $tool) 'exact entity'
    Assert-True (Test-TsmEditorSelection $sameOp $sameTool $op $tool) 'both exact'
    Assert-True (-not (Test-TsmEditorSelection $foreignOp $null $op $tool)) 'same operation ID in foreign CAM rejected'
    Assert-True (-not (Test-TsmEditorSelection $null $foreignTool $op $tool)) 'same tool ID in foreign CAM rejected'
    Assert-True (-not (Test-TsmEditorSelection $op $wrong $op $tool)) 'conflicting entity'
    Assert-True (-not (Test-TsmEditorSelection $wrong $tool $op $tool)) 'conflicting operation'
    Assert-True (-not (Test-TsmEditorSelection $null $null $op $tool)) 'no selection'
}
Test-Case 'native editor only invokes command after repeated preflight; UI probe has no setter' {
    $text=[IO.File]::ReadAllText($pocketModule)
    Assert-Equal ([regex]::Matches($text,'\.InvokeCommand\(').Count) 2 'editor and native manager invocation'
    $start=$text.IndexOf('$btnEditMounted.Add_Click(');$invoke=$text.IndexOf('$script:Application.InvokeCommand($command)')
    $block=$text.Substring($start,$invoke-$start)
    Assert-Equal ([regex]::Matches($block,'Get-TsmEditorPreflight').Count) 2 'two preflight checks'
    Assert-True ($block.Contains('Confirm editor experiment')) 'confirmation required'
    Assert-True (-not [regex]::IsMatch($block,'\.(?:SetFocus|SelectSelection|SendKeys|SetRangeValue)\(')) 'editor remains manual'
    $probe=$text.Substring($text.IndexOf('function Get-TsmEditorUiEvidence'),$text.IndexOf('function Open-TsmNativeToolManager')-$text.IndexOf('function Get-TsmEditorUiEvidence'))
    Assert-True (-not [regex]::IsMatch($probe,'\.(?:SetValue|Invoke|Select|SetFocus)\(')) 'read-only UIA'
}

Test-Case 'editor probe scopes readback to a unique visible Components dialog' {
    $text=[IO.File]::ReadAllText($pocketModule)
    $start=$text.IndexOf('function Get-TsmEditorUiEvidence');$end=$text.IndexOf('function Show-TsmPocketSetup')
    $probe=$text.Substring($start,$end-$start)
    Assert-True ($probe.Contains('$dialogs.Count -eq 1') -and $probe.Contains('RawViewWalker')) 'unique dialog before raw traversal'
    Assert-True ($probe.Contains('labeledBy') -and $probe.Contains('valueReadOnly') -and $probe.Contains('bounds')) 'field evidence'
    Assert-True ($probe.Contains('no field values captured') -and $probe.Contains('$truncated=$true')) 'fail closed and bounded'
}

Write-Host "`nLarge pocket inventory (preview capacity)" -ForegroundColor Cyan
Test-Case 'large inventory comparison retains all slots and preserves old automatic Add envelope' {
    $pockets=@(1..1100 | ForEach-Object {[pscustomobject]@{carrier='Magasin virtuel';carrierKind='virtual';pocket=('Pot '+$_);toolCount=0;tools=@()}})
    $pockets+=@([pscustomobject]@{carrier='Magazine';carrierKind='magazine';pocket='Pot 1';toolCount=0;tools=@()})
    $src=[pscustomobject]@{machine='DMU';camPdmId='S';pockets=$pockets}
    $dst=[pscustomobject]@{machine='DMU';camPdmId='D';pockets=$pockets}
    $size=Get-TsmPocketInventorySize $pockets
    Assert-Equal $size.Virtual 1100 'virtual count'
    Assert-Equal $size.Physical 1 'physical count'
    Assert-Equal $size.Total 1101 'total count'
    Assert-TsmPocketReadCapacity $pockets 'DMU'
    Assert-True (-not (Test-TsmPocketAutomaticAddCapacity $src $dst)) 'old Add limit retained'
    $rows=@(Compare-TsmPocketSetups $src $dst)
    Assert-Equal $rows.Count 1101 'no truncation'
    Assert-Equal (@($rows|Where-Object {$_.IsVirtual}).Count) 1100 'virtual records retained'
}
Test-Case 'read-only and automatic Add capacity boundaries are independent' {
    Assert-True (Test-TsmPocketInventoryCapacity ([pscustomobject]@{Physical=4096;Total=16384})) 'read boundary'
    Assert-True (-not (Test-TsmPocketInventoryCapacity ([pscustomobject]@{Physical=4097;Total=4097}))) 'physical overflow'
    Assert-True (-not (Test-TsmPocketInventoryCapacity ([pscustomobject]@{Physical=0;Total=16385}))) 'total overflow'
    Assert-True (-not (Test-TsmPocketInventoryCapacity ([pscustomobject]@{Physical=0;Total=0}))) 'empty inventory'
    Assert-True (Test-TsmPocketInventoryCapacity ([pscustomobject]@{Physical=256;Total=1024}) $true) 'Add boundary'
    Assert-True (-not (Test-TsmPocketInventoryCapacity ([pscustomobject]@{Physical=257;Total=257}) $true)) 'Add physical overflow'
    Assert-True (-not (Test-TsmPocketInventoryCapacity ([pscustomobject]@{Physical=1;Total=1025}) $true)) 'Add total overflow'
    $text=[IO.File]::ReadAllText($pocketModule)
    Assert-True ($text.Contains('Assert-TsmPocketReadCapacity @($found.ToArray())')) 'live read guard'
    Assert-True ($text.Contains("Assert-TsmPocketReadCapacity @(`$data.pockets) 'Saved setup'")) 'saved read guard'
    Assert-True ($text.Contains('if(-not (Test-TsmPocketAutomaticAddCapacity $Source $Target)){throw')) 'execution gate'
}

Write-Host "`nFaster guarded Add and native editor ownership" -ForegroundColor Cyan
Test-Case 'busy indicator catches InvalidOperationException only (ObjectDisposedException is derived)' {
    $text=[IO.File]::ReadAllText($busyModule)
    Assert-True (-not $text.Contains('catch (ObjectDisposedException)')) 'unreachable catch removed'
    Assert-Equal ([regex]::Matches($text,'catch \(InvalidOperationException\)').Count) 2 'both disposal guards retained'
}
Test-Case 'native index rejects duplicate and foreign IDs; fingerprint enumerates document once' {
    $oldElements=$script:Elements
    try {
        $doc='D';$other='S'
        $a=[pscustomobject]@{Id='1';IsEmpty=$false;DocumentId=$doc}
        $b=[pscustomobject]@{Id='2';IsEmpty=$false;DocumentId=$doc}
        $dup=[pscustomobject]@{Id='2';IsEmpty=$false;DocumentId=$doc}
        $foreign=[pscustomobject]@{Id='3';IsEmpty=$false;DocumentId=$other}
        $mock=[pscustomobject]@{Records=@($a,$b,$dup,$foreign);Calls=0}
        $mock|Add-Member ScriptMethod GetElements {param($document) $this.Calls++;return $this.Records}
        $script:Elements=$mock
        $index=New-TsmNativeElementIndex $doc
        Assert-Equal (Get-TsmIndexedNativeElement $index '1').Id '1' 'exact local ID'
        Assert-Throws {Get-TsmIndexedNativeElement $index '2'} 'uniquely'
        Assert-Throws {Get-TsmIndexedNativeElement $index '3'} 'uniquely'
        $mock.Records=@($a,$b);$mock.Calls=0
        $api=[pscustomobject]@{Calls=0}
        $api|Add-Member ScriptMethod IsPocket {param($element) return $true}
        $api|Add-Member ScriptMethod GetTool {param($element) $this.Calls++;return @()}
        $setup=[pscustomobject]@{pockets=@([pscustomobject]@{nativePocketKey='1'},[pscustomobject]@{nativePocketKey='2'})}
        $null=Get-TsmAddPocketFingerprint $doc $setup $api
        Assert-Equal $mock.Calls 1 'one enumeration per phase'
        Assert-Equal $api.Calls 2 'still checks every pocket'
        $null=Get-TsmAddPocketFingerprint $doc $setup $api
        Assert-Equal $mock.Calls 2 'no stale index across phases'
    }finally{$script:Elements=$oldElements}
}
Test-Case 'reverse editor ownership requires exact local tool constituent' {
    $oldElements=$script:Elements
    try {
        $doc='D';$type='TopSolid.Cam.NC.Kernel.DB.Tools.Operations.NCToolEntityCreation'
        $op=[Tsm.Tests.NativeElement]::new($doc,'10',$type)
        $child=[Tsm.Tests.NativeElement]::new($doc,'11','Positioning')
        $tool=[Tsm.Tests.NativeElement]::new($doc,'42','Tool')
        $sameTool=[Tsm.Tests.NativeElement]::new($doc,'42','Tool')
        $wrong=[Tsm.Tests.NativeElement]::new($doc,'43','Tool')
        $foreign=[Tsm.Tests.NativeElement]::new('S','10',$type)
        $foreignTool=[Tsm.Tests.NativeElement]::new('S','42','Tool')
        $mock=[pscustomobject]@{Edges=@{'10'=@($child);'11'=@($sameTool)}}
        $mock|Add-Member ScriptMethod GetTypeFullName {param($e) return $e.Type}
        $mock|Add-Member ScriptMethod GetConstituents {param($e) return $this.Edges[[string]$e.Id]}
        $mock|Add-Member ScriptMethod GetParent {param($e) return $null}
        $mock|Add-Member ScriptMethod GetOwner {param($e) return $null}
        $script:Elements=$mock
        Assert-True (Test-TsmEditorCreationContainsTool $op $tool $doc) 'exact nested occurrence'
        Assert-True (-not (Test-TsmEditorCreationContainsTool $op $wrong $doc)) 'different occurrence rejected'
        Assert-True (-not (Test-TsmEditorCreationContainsTool $foreign $tool $doc)) 'foreign CAM rejected'
        Assert-True (-not (Test-TsmEditorCreationContainsTool $op $foreignTool $doc)) 'foreign tool with same ID rejected'
        $mock.Edges['11']=@($foreignTool)
        Assert-True (-not (Test-TsmEditorCreationContainsTool $op $tool $doc)) 'foreign constituent with same ID rejected'
        $mock.Edges['11']=@($sameTool)
        Assert-Equal (Get-TsmEditorCreationOperation $tool $doc $op).Id '10' 'reverse fallback'
        Assert-Throws {Get-TsmEditorCreationOperation $wrong $doc $op} 'No command invoked'
    }finally{$script:Elements=$oldElements}
}

Test-Case 'native manager handoff checks active CAM and leaves clipboard and edits to operator' {
    $text=[IO.File]::ReadAllText($pocketModule)
    $start=$text.IndexOf('function Open-TsmNativeToolManager');$end=$text.IndexOf('function Get-TsmNativeTransferUnlocated')
    $block=$text.Substring($start,$end-$start)
    Assert-True ($block.IndexOf('Get-TsmEditorLiveDocument') -lt $block.IndexOf('.InvokeCommand(')) 'verify active CAM before command'
    Assert-True ($block.Contains('ToolManagerCommand')) 'native manager command from trace'
    Assert-True (-not [regex]::IsMatch($block,'SendKeys|SetValue|LoadToolInPocket|StartModification')) 'no synthetic input or write'
    Assert-True ($text.Contains("'Tool match'")) 'display only identity match'
    $a=[pscustomobject]@{toolPdmId='A';precisePdmId='A1';stickoutMm=16;indexationDeg=0;orientationDeg=0;inclinationDeg=0}
    $r=Get-TsmPocketIdentityComparison $a $a
    Assert-True ($r.Reason.Contains('Actual joint distances and offsets NOT verified')) 'equal computed lengths are not joint proof'
}


Write-Host "`nNative mounted copy / move (no live TopSolid)" -ForegroundColor Cyan
Test-Case 'BETA native copy selects both verified empty magazine stations' {
    $f=Get-Content -LiteralPath (Join-Path $PSScriptRoot 'Pocket-Beta-Inventory-Fixture.json') -Raw | ConvertFrom-Json
    $rows=@(Compare-TsmPocketSetups $f.source $f.destination)
    $slots=@($rows|Where-Object {$_.Proposal -eq 'Add'}|ForEach-Object {$_.Slot})
    $c=@(Get-TsmNativeCopyCandidates $f.source $f.destination $rows $slots)
    Assert-Equal $c.Count 2 'two physical additions'
    Assert-True ($c[0].TargetPocket.nativePocketKey -ne '') 'native destination identity'
    $f.destination.unlocatedTools=@([pscustomobject]@{nativeToolKey='999'})
    Assert-Throws {Get-TsmNativeCopyCandidates $f.source $f.destination $rows $slots} 'unlocated'
    $f.destination.unlocatedTools=@()
    $occupied=$c[0].TargetPocket;$occupied.toolCount=1
    Assert-Throws {Get-TsmNativeCopyCandidates $f.source $f.destination $rows $slots} 'empty destination'
}
Test-Case 'native move only allows unique tool into empty same-carrier pocket' {
    $f=Get-Content -LiteralPath (Join-Path $PSScriptRoot 'Pocket-Beta-Inventory-Fixture.json') -Raw | ConvertFrom-Json
    $a=@($f.source.pockets|Where-Object {$_.pocket -eq 'stazione 54'})[0]
    $from=@($f.destination.pockets|Where-Object {$_.pocket -eq 'stazione 56'})[0]
    $from.tools=@($a.tools|ForEach-Object {$_|ConvertTo-Json -Depth 10|ConvertFrom-Json});$from.tools[0].nativeToolKey='90001';$from.toolCount=1;$from.toolPdmId=$a.toolPdmId;$from.toolName=$a.toolName
    $rows=@(Compare-TsmPocketSetups $f.source $f.destination);$slot=Get-TsmPocketSlotKey $a
    $c=Get-TsmVerifiedMoveCandidate $f.source $f.destination $rows $slot
    Assert-Equal $c.OldPocket.pocket 'stazione 56' 'existing tool moved'
    Assert-Equal $c.Tool.nativeToolKey '90001' 'existing occurrence retained'
    $from.tools[0].stickoutMm=999
    Assert-Throws {Get-TsmVerifiedMoveCandidate $f.source $f.destination $rows $slot} 'mounting adjustment'
}
Test-Case 'native transfer distinguishes proven virtual occurrences from unknown physical occupants' {
    $f=Get-Content -LiteralPath (Join-Path $PSScriptRoot 'Pocket-Beta-Inventory-Fixture.json') -Raw | ConvertFrom-Json
    $v=@($f.destination.pockets|Where-Object {$_.carrierKind -eq 'virtual'})[0]
    $tool=[pscustomobject]@{nativeToolKey='99901';toolPdmId='VIRTUAL-X';precisePdmId='VIRTUAL-X-1';toolName='Virtual tool';logicalPosition='';logicalCarrier=''}
    $v.tools=@($tool);$v.toolCount=1;$v.toolPdmId=$tool.toolPdmId;$v.toolName=$tool.toolName
    $f.destination.unlocatedTools=@($tool)
    $f.destination.camInventory+=@($tool)
    Assert-Equal (@(Get-TsmNativeTransferUnlocated $f.destination).Count) 0 'exact virtual occurrence is not unknown'
    $rows=@(Compare-TsmPocketSetups $f.source $f.destination)
    $slots=@($rows|Where-Object {$_.Proposal -eq 'Add'}|ForEach-Object {$_.Slot})
    Assert-Equal (@(Get-TsmNativeCopyCandidates $f.source $f.destination $rows $slots).Count) 2 'unrelated virtual occurrence does not block physical copy'
    Assert-Throws {Get-TsmVerifiedAddCandidate $f.source $f.destination $rows $slots[0]} 'unlocated'
    $tool.logicalPosition='T1-P2'
    Assert-Throws {Assert-TsmNativeTransferInventory $f.destination 'Destination' 'Move'} 'T1-P2'
    $tool.logicalPosition='';$v.pocketAmbiguous=$true
    Assert-Throws {Assert-TsmNativeTransferInventory $f.destination 'Destination' 'Move'} 'unlocated'
    $v.pocketAmbiguous=$false
    $other=@($f.destination.pockets|Where-Object {$_.carrierKind -eq 'virtual'})[1]
    $other.tools=@($tool);$other.toolCount=1
    Assert-Throws {Assert-TsmNativeTransferInventory $f.destination 'Destination' 'Move'} 'unlocated'
    $other.tools=@();$other.toolCount=0
    $f.destination.virtualInventoryStatus='Partial'
    Assert-Throws {Assert-TsmNativeTransferInventory $f.destination 'Destination' 'Move'} 'incomplete inventory'
}
Test-Case 'B500 physical unknowns still block transfer with exact CAM side and positions' {
    $f=Get-Content -LiteralPath (Join-Path $PSScriptRoot 'Pocket-Add-Inventory-Fixture.json') -Raw | ConvertFrom-Json
    Assert-Throws {Assert-TsmNativeTransferInventory $f.source 'Master' 'Native copy'} '4 unlocated'
    Assert-Throws {Assert-TsmNativeTransferInventory $f.destination 'Destination' 'Move'} '6 unlocated'
}
Test-Case 'B500 verified single station copy survives unrelated master double tools only' {
    $f=Get-Content -LiteralPath (Join-Path $PSScriptRoot 'Pocket-Add-Inventory-Fixture.json') -Raw | ConvertFrom-Json
    $p=@($f.source.pockets|Where-Object {$_.carrierKind -eq 'toolholder' -and $_.pocket -eq 'Pot 104'})[0]
    $slot=Get-TsmPocketSlotKey $p
    $rows=@(Compare-TsmPocketSetups $f.source $f.destination)
    Assert-Throws {Get-TsmNativeCopyCandidates $f.source $f.destination $rows @($slot)} 'Destination CAM.*6 unlocated'
    # Model an otherwise identical test destination without unresolved tools.
    $keys=@($f.destination.unlocatedTools|ForEach-Object {$_.nativeToolKey})
    $f.destination.camInventory=@($f.destination.camInventory|Where-Object {$_.nativeToolKey -notin $keys})
    $f.destination.mountedAndUsedCount=$f.destination.camInventory.Count
    $f.destination.unlocatedTools=@()
    $rows=@(Compare-TsmPocketSetups $f.source $f.destination)
    $c=@(Get-TsmNativeCopyCandidates $f.source $f.destination $rows @($slot))
    Assert-Equal $c.Count 1 'unrelated T1/T2 unresolved positions do not prevent T5'
    Assert-Equal $c[0].Tool.logicalPosition 'T5' 'exact logical station retained'
    Assert-Equal (@(Get-TsmNativeTransferTools $f.source).Count) $f.source.mountedAndUsedCount 'grid census includes unresolved instances'
    Assert-Throws {Get-TsmVerifiedMoveCandidate $f.source $f.destination $rows $slot} 'For an Add'
    $finger=Get-TsmNativeCopyFingerprint $f.source
    $f.source.unlocatedTools[0].logicalPosition='T5-P1'
    Assert-True ((Get-TsmNativeCopyFingerprint $f.source) -cne $finger) 'unresolved position changes invalidate snapshot'
    Assert-Throws {Get-TsmNativeCopyCandidates $f.source $f.destination $rows @($slot)} 'T5-P1'
    $f.source.unlocatedTools[0].logicalPosition='T1-P1'
    $f.source.unlocatedTools[0].toolName=$p.tools[0].toolName
    Assert-Throws {Get-TsmNativeCopyCandidates $f.source $f.destination $rows @($slot)} 'Duplicate master designation'
    $f.source.unlocatedTools[0].toolName='TOOL-8'
    $f.source.unlocatedTools[0].logicalPosition=''
    Assert-Throws {Get-TsmNativeCopyCandidates $f.source $f.destination $rows @($slot)} 'unlocated'
    $f.source.unlocatedTools[0].logicalPosition='T1-P1'
    $f.source.inventoryCoverage='Partial'
    Assert-Throws {Get-TsmNativeCopyCandidates $f.source $f.destination $rows @($slot)} 'incomplete inventory'
}
Test-Case 'native copy input and move write remain in guarded functions' {
    $text=[IO.File]::ReadAllText($pocketModule)
    Assert-Equal ([regex]::Matches($text,'SendKeys\]::SendWait\(').Count) 1 'one guarded keyboard dispatch'
    $a=$text.IndexOf('function Send-TsmNativeManagerKey');$b=$text.IndexOf('function Invoke-TsmNativeCopyStage')
    $block=$text.Substring($a,$b-$a)
    foreach($m in @('Get-TsmEditorLiveDocument','ActiveCommandFullName','GetForegroundWindow','FocusedElement','SelectionToggles')){Assert-True ($block.Contains($m)) ('key guard '+$m)}
    Assert-True ($text.Contains('GetClipboardSequenceNumber') -and $text.Contains('Test-TsmNativePasteResult')) 'clipboard and readback'
    Assert-Equal ([regex]::Matches($text,'\.SetToolInPocket\(').Count) 1 'only single guarded native move'
}

Write-Host ("`n{0} passed, {1} failed" -f $script:Pass, $script:Fail) -ForegroundColor $(if ($script:Fail) { 'Red' } else { 'Green' })
exit $script:Fail
