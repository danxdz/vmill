$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $MyInvocation.MyCommand.Path
$file = Join-Path $root "TopSolid-Tools-Manager.ps1"

$tokens = $null
$errors = $null
[void][System.Management.Automation.Language.Parser]::ParseFile(
    $file,[ref]$tokens,[ref]$errors
)

Write-Host ""
Write-Host "TopSolid Tools Manager - Source Check" -ForegroundColor Cyan
Write-Host "File: $file"
Write-Host "Tokens: $($tokens.Count)"

if ($errors.Count -gt 0) {
    Write-Host "FAIL - $($errors.Count) parser error(s)." -ForegroundColor Red
    foreach ($e in $errors) {
        Write-Host ""
        Write-Host "$($e.Extent.StartLineNumber):$($e.Extent.StartColumnNumber) $($e.Message)" -ForegroundColor Red
        Write-Host $e.Extent.Text
    }
    exit 1
}

# PowerShell treats curly apostrophes / quotation marks as real string delimiters.
# Block them in source before they can corrupt subsequent HTML template strings.
$psSources = @(
    'TopSolid-Tools-Manager.ps1', 'Export-NativeToolMetadata.ps1', 'Test-Source.ps1', 'Tests\Run-Tests.ps1', 'Tests\Test-TypedPublishings.ps1', 'Tests\Test-OperationDrivenPoints.ps1', 'Modules\Operation-DrivenPoints.ps1',
    'Modules\Workshop-Documentation.ps1', 'Modules\Workshop-ExcelBridge.ps1', 'Restore-Workshop-Excel.ps1', 'Modules\Workshop-Mounting.ps1', 'Modules\Workshop-Cutting.ps1', 'Tests\Test-Workshop-Documentation.ps1', 'Tests\Test-CuttingPublications.ps1', 'Modules\Gamme-Export.ps1', 'Modules\Spreadsheet-Export.ps1', 'Modules\Native-ToolMetadata.ps1', 'Modules\Busy-Indicator.ps1',
    'Modules\Excel-Template-Export.ps1', 'Modules\Template-Picker.ps1',
    'Tests\Test-Excel-Templates.ps1',
    'Start-Tools-Manager.ps1', 'Modules\Pocket-Setup.ps1', 'Modules\Drafting-Control-UI.ps1', 'Modules\Drafting-Dimensions.ps1', 'Read-DraftingDimensions.ps1',
    'Modules\Nc-Viewer.ps1', 'Modules\Nc-Docked-Editor.ps1', 'Modules\Ctx-Transfer-Studio.ps1', 'Modules\Pdm-Explorer-Previews.ps1'
)
foreach ($relative in $psSources) {
    $sourcePath = Join-Path $root $relative
    if (-not (Test-Path -LiteralPath $sourcePath -PathType Leaf)) {
        Write-Host "FAIL - Missing PowerShell file: $relative" -ForegroundColor Red
        exit 25
    }
    $textToCheck = [IO.File]::ReadAllText($sourcePath)
    if ([regex]::IsMatch($textToCheck, '[\u2018\u2019\u201c\u201d]')) {
        Write-Host "FAIL - Typographic quote detected in $relative. Use straight quotes and doubled apostrophes inside single-quoted strings." -ForegroundColor Red
        exit 26
    }
    $moduleTokens = $null; $moduleErrors = $null
    [void][System.Management.Automation.Language.Parser]::ParseFile($sourcePath, [ref]$moduleTokens, [ref]$moduleErrors)
    if ($moduleErrors.Count -gt 0) {
        Write-Host "FAIL - $($moduleErrors.Count) PowerShell parser error(s) in $relative" -ForegroundColor Red
        foreach ($issue in @($moduleErrors | Select-Object -First 8)) {
            Write-Host ("{0}:{1} {2}" -f $issue.Extent.StartLineNumber,$issue.Extent.StartColumnNumber,$issue.Message) -ForegroundColor Red
        }
        exit 27
    }
}
Write-Host 'PASS - All required PowerShell files parsed; no typographic quote delimiters.' -ForegroundColor Green

# Compile the optional native progress UI with the actual Windows PowerShell
# compiler to catch C# problems before launching TopSolid (no live API needed).
try {
    Add-Type -AssemblyName System.Windows.Forms -ErrorAction Stop
    Add-Type -AssemblyName System.Drawing -ErrorAction Stop
    . (Join-Path $root 'Modules\Busy-Indicator.ps1')
    if (-not (Initialize-UiBusyEngine)) { throw 'Busy indicator C# compiler returned no usable type.' }
    Write-Host 'PASS - Native busy progress window compiles on this PC.' -ForegroundColor Green
} catch {
    Write-Host ('FAIL - Native busy indicator: ' + $_.Exception.Message) -ForegroundColor Red
    exit 28
}


$dockedText = [IO.File]::ReadAllText((Join-Path $root 'Modules\Nc-Docked-Editor.ps1'))
if (-not $dockedText.Contains('Get-NcDockOperationSource') -or
    -not $dockedText.Contains('Show-NcDockOperation') -or
    -not $dockedText.Contains('Edit draft') -or
    -not $dockedText.Contains('source WPD directory')) {
    Write-Host 'FAIL - Docked NC editor or source-safety guards missing.' -ForegroundColor Red
    exit 31
}

# NC code viewing must never include a save/write control, and linking must validate PDM tool identity.
$ncViewerText = [IO.File]::ReadAllText((Join-Path $root 'Modules\Nc-Viewer.ps1'))
if (-not $ncViewerText.Contains('ReadOnly = $true') -or
    -not $ncViewerText.Contains('Start-NcViewerExternal') -or
    -not $ncViewerText.Contains('Get-NcViewerDefaultPath')) {
    Write-Host 'FAIL - Portable read-only NC viewer markers missing.' -ForegroundColor Red
    exit 29
}
if ($ncViewerText -match '(?im)\b(?:WriteAllText|WriteAllLines|SaveFileDialog|Set-Content|Out-File)\b') {
    Write-Host 'FAIL - NC viewer contains a prohibited file-write action.' -ForegroundColor Red
    exit 30
}

$source = [IO.File]::ReadAllText($file)
$required = @(
    'Build-Functional-Holder-From-Imported-Step',
    'Get-StepNamedPlacementNames',
    'Ensure-StepFramesFromSource',
    'CIP_SCHNEIDE',
    'GetAbsoluteXZPlane($DocumentId)',
    'CreateRevolvedSilhouette',
    'SmartSection3D(sketch)',
    'CollisionAnalysisRevolutionShape_1',
    'ToolingShank_1',
    'Resolve-CamPdmObjectId',
    'Normalize-ToolMm',
    'OverallLengthMm',
    'InitialDistance',
    'MinimalDistance',
    'MaximalDistance',
    'Get-CamOperationMetrics',
    'Set-CamOperationDrivers',
    'Edit feeds / speeds',
    'Manufacturing setup dossier',
    'Get-ShankFunctionFramePlan',
    'Get-ShankCylinderCandidates',
    'Select-ShankFixationSpan',
    'Search-SelectedPdmBranch',
    'Panel2Collapsed',
    'SHANK_MIN_AUTO',
    'Register-CurrentCamRow',
    'CamCurrentRow',
    'CAM-Setup.html',
    'Get-CamEditableDriverInfo',
    'Refresh-CamOperationAfterEdit',
    'Apply + verify read-back',
    'CamProjectCombo',
    "`$btnCamScan.Text='Open + scan'",
    'OpenProject($project)',
    'Source / traceability',
    'stale / unverified ops',
    'ParameterType=$ptype;IsReadOnly=$readOnly',
    'Get-CamWritableRealParameterRow',
    'New-CamSmartReal',
    'CamParameters.SetValue($target.ParameterId,$smart)',
    'UnitType]::ToothFeedRate',
    'tool changes in sequence',
    'API returned unchanged; read-back will verify',
    'CamProjectSearch',
    'Apply-CamProjectFilter',
    "`$btnCtxSetup.Text = 'Transfer setup'",
    'Show-CtxTransferStudioFromNc',
    'Read-CtxTransferSetupText',
    'Get-CtxSetupCandidates',
    'New-CtxTransferHtml',
    'I_R8\[(\d+)\]',
    'Show-ToolAssemblyBuilder',
    'Get-HolderCatalogRows',
    'Get-HolderCompatibility',
    'Get-AssemblyInclusionSlots',
    'CopySeveral($copyList,$dest)',
    'Assemblies.RedirectInclusion',
    'HOLDER_SLOT',
    'CUTTER_SLOT',
    'Verified redirected HOLDER and CUTTER definitions.',
    'Verified ToolingShank_1.ToolingSystemFrame',
    'Analyze-NcSource',
    'Read-SiemensWpdPackage',
    'Read-SiemensWpdToolTable',
    'Parse-SiemensWpdChannelProgram',
    '1_0.MPF / 1000.MPF',
    '2_0.MPF / 2000.MPF',
    'NC tool',
    'CAM tool',
    'Find-CamMatchForNc',
    'Run-WpdPackageParserSelfTest',
    'WPD operation parse incomplete',
    'WPD folder auto-detection failed.',
    'Resolve-RowPdmObjectId',
    'PdmObjectId(Int64 Id)',
    "ValidateSet('Primary','Collision','MachineShank')",
    'Holder primary.ToolingSystemFrame verification failed',
    'Expected machine-side'
)
$missing = @($required | Where-Object { -not $source.Contains($_) })
if ($missing.Count -gt 0) {
    Write-Host "FAIL - feature marker(s) missing: $($missing -join ', ')" -ForegroundColor Red
    exit 2
}

if ($source.Contains('New-Object Drawing.Point(18,$y+4)') -or $source.Contains('New-Object Drawing.Point(420,$y+4)')) {
    Write-Host 'FAIL - ambiguous dynamic Drawing.Point constructor remains in CAM editor.' -ForegroundColor Red
    exit 3
}

if ($source.Contains('$script:CamParameters.SetRealValue(') -or [regex]::IsMatch($source,'CamParameters\.SetValue\([^,]+,\s*\[double\]')) {
    Write-Host 'FAIL - obsolete/unsafe CAM parameter write API remains.' -ForegroundColor Red
    exit 4
}

if (-not $source.Contains('$script:CamProjectSearch.Add_TextChanged')) {
    Write-Host 'FAIL - searchable CAM project selector is missing.' -ForegroundColor Red
    exit 5
}
if (-not $source.Contains("ZipFile]::OpenRead") -or -not $source.Contains("I_R8\[(\d+)\]")) {
    Write-Host 'FAIL - CTX/Siemens ZIP setup reader markers are missing.' -ForegroundColor Red
    exit 6
}

if ($source.Contains('Holder build blocked') -or $source.Contains('Holder TopPkg blocked')) {
    Write-Host 'FAIL - stale holder-blocked UI marker remains.' -ForegroundColor Red
    exit 7
}

# Regression guard for the v9.13 CAM crash: a document-name string must never be
# passed directly into the PdmObjectId(Int64) constructor. Only Resolve-CamPdmObjectId
# is allowed to construct one after an explicit numeric TryParse.
$unsafePdm = [regex]::Matches($source, '(?i)(?:New-Object\s+TopSolid\.Kernel\.Automating\.PdmObjectId|PdmObjectId\]::new)[^\r\n]*(?:\$pdmRaw|\$PdmCandidate)')
if ($unsafePdm.Count -gt 0) {
    Write-Host 'FAIL - unsafe CAM PDM-id coercion marker found.' -ForegroundColor Red
    exit 8
}


if ($source.Contains('ToolingShank_1.ToolingSystemFrame is not linked to MCS.')) {
    Write-Host 'FAIL - stale hard-coded MCS shank verifier remains.' -ForegroundColor Red
    exit 9
}
if (-not $source.Contains('$script:Assemblies.RedirectInclusion($slots.Holder.Operation,$holderDoc)') -or
    -not $source.Contains('$script:Assemblies.RedirectInclusion($slots.Cutter.Operation,$cutterDoc)')) {
    Write-Host 'FAIL - assembly RedirectInclusion sequence is missing.' -ForegroundColor Red
    exit 10
}
if (-not $source.Contains('Get-DocumentPdmKey') -or -not $source.Contains('Assembly verification failed: holder slot')) {
    Write-Host 'FAIL - assembly post-redirect verification is missing.' -ForegroundColor Red
    exit 11
}
if (-not $source.Contains('GROUP_BEGIN') -or -not $source.Contains('PL=') -or -not $source.Contains('1_3_ADAP.MPF')) {
    Write-Host 'FAIL - Siemens WPD role/parser markers are missing.' -ForegroundColor Red
    exit 12
}
if (-not $source.Contains('Find-CamMatchForNc') -or -not $source.Contains('CAM tools:')) {
    Write-Host 'FAIL - NC to selected TopSolid CAM synchronization markers are missing.' -ForegroundColor Red
    exit 13
}

if ($source.Contains('$btnNcZip') -or $source.Contains('$script:NcFolderBox2')) {
    Write-Host 'FAIL - NC tab workflow regression: ZIP/two-folder controls must not replace the original single-folder workflow.' -ForegroundColor Red
    exit 14
}
if (-not $source.Contains('return @(Analyze-NcFolder $root)') -or -not $source.Contains('Read-SiemensWpdPackage $wpd')) {
    Write-Host 'FAIL - additive NC format detection is missing classic or WPD parser path.' -ForegroundColor Red
    exit 15
}
if (-not $source.Contains('[System.Windows.Forms.SizeType]::Absolute,58')) {
    Write-Host 'FAIL - NC first toolbar DPI/clipping regression guard is missing.' -ForegroundColor Red
    exit 16
}
if ($source.Contains('[void]$ids.Add($r.IdObject)')) {
    Write-Host 'FAIL - unsafe raw Row.IdObject -> List[PdmObjectId] TopPkg conversion remains.' -ForegroundColor Red
    exit 20
}
if (-not $source.Contains('Resolve-RowPdmObjectId $r $true')) {
    Write-Host 'FAIL - TopPkg export does not resolve/validate PDM object IDs.' -ForegroundColor Red
    exit 21
}
if (-not $source.Contains('$primary.DisplayType ''MachineShank'' $Logger')) {
    Write-Host 'FAIL - holder ToolingShank is not bound through the machine-side role.' -ForegroundColor Red
    exit 22
}


if (-not $source.Contains('function Normalize-CatalogRows') -or
    -not $source.Contains('$Rows = @(Normalize-CatalogRows @($Rows))')) {
    Write-Host 'FAIL - catalog export does not normalize PDM IDs before analysis.' -ForegroundColor Red
    exit 23
}
if (-not $source.Contains('Rows poisoned by the old name->Int64 failure')) {
    Write-Host 'FAIL - catalog poisoned-row reanalysis guard is missing.' -ForegroundColor Red
    exit 24
}
# Production UI guard: the main status is shared and advanced actions are only hidden,
# never deleted. These cheap checks run before any live TopSolid connection.
foreach ($marker in @('$script:Status = $script:UiBusyLabel',
    'Set-TsmAdvancedRow $libraryLayout $toolbar2 1 $false',
    'Set-TsmAdvancedRow $ncLayout $ncBar2 1 $false',
    '$camLayout.Controls.Add($camBarAdvanced,0,1)',
    '$btnMoreLibrary.Add_Click(', '$btnMoreNc.Add_Click(',
    '$script:CamOpsGrid.ContextMenuStrip=$script:CamOpsMenu',
    'Get-TsmExcelWorkbookInventory $script:CamTemplatesFolder')) {
    if (-not $source.Contains($marker)) {
        Write-Host ('FAIL - Missing production UI marker: ' + $marker) -ForegroundColor Red
        exit 31
    }
}
# STEP/CAM enhancements are opt-in: protect the code paths from silent removal.
foreach ($feature in @('function Test-CamNonCuttingOperation',
    'function Invoke-CamRefreshSelected', 'function Invoke-CamNativeVerify',
    'function Get-CamCollisionStatusReport', '$stepDragDrop = {',
    '$btnCamRefresh.Add_Click(', '$btnCamVerify.Add_Click(', '$btnCamCollisions.Add_Click(')) {
    if (-not $source.Contains($feature)) {
        Write-Host ('FAIL - Required CAM/STEP feature absent: ' + $feature) -ForegroundColor Red
        exit 32
    }
}
Write-Host 'PASS - PowerShell syntax + feature markers are valid.' -ForegroundColor Green

# Behavioural tests (headless; loads the real functions from the script)
$tests = Join-Path $root 'Tests\Run-Tests.ps1'
if (Test-Path $tests) {
    $hostExe = [Diagnostics.Process]::GetCurrentProcess().Path
    & $hostExe -NoProfile -ExecutionPolicy Bypass -File $tests
    if ($LASTEXITCODE -ne 0) {
        Write-Host "FAIL - $LASTEXITCODE behavioural test(s) failed." -ForegroundColor Red
        exit 30
    }
    & $hostExe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $root 'Tests\Test-NativeToolMetadata.ps1')
    if ($LASTEXITCODE -ne 0) { exit 33 }
    & $hostExe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $root 'Tests\Test-TypedPublishings.ps1')
    if ($LASTEXITCODE -ne 0) { exit 34 }
    & $hostExe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $root 'Tests\Test-OperationDrivenPoints.ps1')
    if ($LASTEXITCODE -ne 0) { exit 35 }
    Write-Host 'PASS - behavioural tests.' -ForegroundColor Green
}
exit 0
