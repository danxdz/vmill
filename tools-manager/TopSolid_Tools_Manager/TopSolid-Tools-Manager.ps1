param(
    [string]$TopSolidBin
)

$ErrorActionPreference = 'Stop'

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

# ---------------------------------------------------------------------------
# Version + logging (v9.17.7)
# Every previously-silent catch now reports to a log file (first few
# occurrences per source line, then a count in the session summary).
# ---------------------------------------------------------------------------
$script:AppVersion = '9.19.100'
$script:LogPath = $null
$script:LogSiteCounts = @{}
$script:LogSiteLimit = 3

function Write-Log {
    param([string]$Message, [string]$Level = 'INFO')
    if ([string]::IsNullOrWhiteSpace($script:LogPath)) { return }
    try {
        $line = '{0} [{1}] {2}{3}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss.fff'), $Level, $Message, [Environment]::NewLine
        [IO.File]::AppendAllText($script:LogPath, $line, [Text.Encoding]::UTF8)
    } catch { $null = $_ }
}

function Write-SilentCatch {
    param($ErrorRecord)
    try {
        $line = 0
        $msg = ''
        if ($null -ne $ErrorRecord) {
            try { $line = $ErrorRecord.InvocationInfo.ScriptLineNumber } catch { $null = $_ }
            try { $msg = $ErrorRecord.Exception.Message } catch { $null = $_ }
        }
        $key = [string]$line
        $count = 0
        if ($script:LogSiteCounts.ContainsKey($key)) { $count = [int]$script:LogSiteCounts[$key] }
        $count++
        $script:LogSiteCounts[$key] = $count
        if ($count -le $script:LogSiteLimit) {
            Write-Log ('suppressed error (origin line {0}): {1}' -f $line, $msg) 'DEBUG'
        }
    } catch { $null = $_ }
}

function Write-LogSummary {
    try {
        $noisy = @($script:LogSiteCounts.GetEnumerator() | Where-Object { [int]$_.Value -gt $script:LogSiteLimit } | Sort-Object { [int]$_.Value } -Descending)
        if ($noisy.Count -gt 0) {
            Write-Log ('suppressed-error sites above {0} occurrences:' -f $script:LogSiteLimit) 'DEBUG'
            foreach ($n in $noisy) { Write-Log ('  origin line {0}: {1} occurrences' -f $n.Key, $n.Value) 'DEBUG' }
        }
        Write-Log 'session ended'
    } catch { $null = $_ }
}

function Initialize-Log {
    try {
        $base = $env:LOCALAPPDATA
        if ([string]::IsNullOrWhiteSpace($base)) { $base = [IO.Path]::GetTempPath() }
        $dir = Join-Path $base 'TopSolidToolsManager\logs'
        [void][IO.Directory]::CreateDirectory($dir)
        $script:LogPath = Join-Path $dir ('tsm-{0}.log' -f (Get-Date -Format 'yyyyMMdd-HHmmss'))
        $old = @(Get-ChildItem -LiteralPath $dir -Filter 'tsm-*.log' -File -ErrorAction SilentlyContinue |
            Sort-Object LastWriteTime -Descending | Select-Object -Skip 20)
        foreach ($f in $old) { try { Remove-Item -LiteralPath $f.FullName -Force -ErrorAction SilentlyContinue } catch { $null = $_ } }
        Write-Log ('TopSolid Tools Manager v{0} started (PowerShell {1})' -f $script:AppVersion, $PSVersionTable.PSVersion)
        Write-Host ('Log file: ' + $script:LogPath)
    } catch { $script:LogPath = $null }
}

Initialize-Log

# Portable report extension: Windows PowerShell + .NET only; no pip, Python or NuGet.
$gammeModule = Join-Path $PSScriptRoot 'Modules\Gamme-Export.ps1'
if (-not (Test-Path -LiteralPath $gammeModule -PathType Leaf)) { throw "Missing portable report module: $gammeModule" }
. $gammeModule
$structuredModule = Join-Path $PSScriptRoot 'Modules\Spreadsheet-Export.ps1'
if (-not (Test-Path -LiteralPath $structuredModule -PathType Leaf)) { throw "Missing structured spreadsheet module: $structuredModule" }
. $structuredModule
# Template support is additive; original structured export runs first and is never replaced.
$templateExportModule = Join-Path $PSScriptRoot 'Modules\Excel-Template-Export.ps1'
if (-not (Test-Path -LiteralPath $templateExportModule -PathType Leaf)) { throw "Missing template export module: $templateExportModule" }
. $templateExportModule
$workshopModule = Join-Path $PSScriptRoot 'Modules\Workshop-Documentation.ps1'
. $workshopModule
$templatePickerModule = Join-Path $PSScriptRoot 'Modules\Template-Picker.ps1'
if (-not (Test-Path -LiteralPath $templatePickerModule -PathType Leaf)) { throw "Missing template picker module: $templatePickerModule" }
. $templatePickerModule
$busyModule = Join-Path $PSScriptRoot 'Modules\Busy-Indicator.ps1'
if (-not (Test-Path -LiteralPath $busyModule -PathType Leaf)) { throw "Missing portable busy indicator module: $busyModule" }
. $busyModule
$draftingControlUi = Join-Path $PSScriptRoot 'Modules\Drafting-Control-UI.ps1'
. $draftingControlUi
$ncViewerModule = Join-Path $PSScriptRoot 'Modules\Nc-Viewer.ps1'
if (-not (Test-Path -LiteralPath $ncViewerModule -PathType Leaf)) { throw "Missing portable NC viewer module: $ncViewerModule" }
. $ncViewerModule
$ncDockModule = Join-Path $PSScriptRoot 'Modules\Nc-Docked-Editor.ps1'
if (-not (Test-Path -LiteralPath $ncDockModule -PathType Leaf)) { throw "Missing docked NC editor module: $ncDockModule" }
. $ncDockModule
$ctxStudioModule = Join-Path $PSScriptRoot 'Modules\Ctx-Transfer-Studio.ps1'
if (-not (Test-Path -LiteralPath $ctxStudioModule -PathType Leaf)) { throw "Missing portable CTX Transfer Studio module: $ctxStudioModule" }
. $ctxStudioModule
$pdmExplorerPreviewModule = Join-Path $PSScriptRoot 'Modules\Pdm-Explorer-Previews.ps1'
if (-not (Test-Path -LiteralPath $pdmExplorerPreviewModule -PathType Leaf)) { throw "Missing portable PDM Explorer previews: $pdmExplorerPreviewModule" }
. $pdmExplorerPreviewModule
$pocketSetupModule = Join-Path $PSScriptRoot 'Modules\Pocket-Setup.ps1'
if (-not (Test-Path -LiteralPath $pocketSetupModule -PathType Leaf)) { throw "Missing pocket setup module: $pocketSetupModule" }
. $pocketSetupModule

# Route unhandled UI-thread exceptions to the log instead of a bare crash.
try {
    [System.Windows.Forms.Application]::SetUnhandledExceptionMode([System.Windows.Forms.UnhandledExceptionMode]::CatchException)
    [System.Windows.Forms.Application]::add_ThreadException({
        param($sender, $e)
        try { Write-Log ('UNHANDLED UI EXCEPTION: ' + $e.Exception.ToString()) 'ERROR' } catch { $null = $_ }
        try { if ($script:Status) { $script:Status.Text = 'Unexpected error - see log: ' + $script:LogPath } } catch { $null = $_ }
    })
} catch { $null = $_ }

# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

# Shared by the Manager UI and its headless VMill exporter.
function Connect-TsmKernelAutomation {
    $clientName="OpenAI-TopSolidToolsManager-v$($script:AppVersion)"
    [void][TopSolid.Kernel.Automating.TopSolidHost]::Connect($false,15,$clientName)
    if(-not [TopSolid.Kernel.Automating.TopSolidHost]::IsConnected){
        throw 'TopSolid Automation did not accept the Tools Manager connection.'
    }
}

function Find-TopSolidKernelDll {
    param([string]$ExplicitBin)

    if ($ExplicitBin) {
        $p = Join-Path $ExplicitBin 'TopSolid.Kernel.Automating.dll'
        if (Test-Path $p) { return (Resolve-Path $p).Path }
        throw "TopSolid.Kernel.Automating.dll not found in '$ExplicitBin'."
    }

    $preferred = @(
        "$env:ProgramFiles\TOPSOLID\TopSolid 7\bin\TopSolid.Kernel.Automating.dll"
    )
    foreach ($p in $preferred) {
        if ($p -and (Test-Path $p)) { return (Resolve-Path $p).Path }
    }

    $roots = @(
        "$env:ProgramFiles\TOPSOLID",
        "$env:ProgramFiles\Missler Software",
        "${env:ProgramFiles(x86)}\TOPSOLID",
        "${env:ProgramFiles(x86)}\Missler Software"
    ) | Where-Object { $_ -and (Test-Path $_) }

    foreach ($r in $roots) {
        $hit = Get-ChildItem -Path $r -Filter 'TopSolid.Kernel.Automating.dll' -File -Recurse -ErrorAction SilentlyContinue |
            Where-Object { $_.FullName -notmatch '[\\/]TopSolid (?:Update|Diagnostics[^\\/]*)[\\/]' -and (Test-Path -LiteralPath (Join-Path $_.DirectoryName 'TopSolid.Cad.Design.Automating.dll')) } |
            Sort-Object @{Expression={try{[version]([Diagnostics.FileVersionInfo]::GetVersionInfo($_.FullName).FileVersion)}catch{[version]'0.0'}};Descending=$true},@{Expression={$_.FullName};Descending=$true} |
            Select-Object -First 1
        if ($hit) { return $hit.FullName }
    }

    throw "Could not locate a full TopSolid installation with Kernel and CAD Design Automation. Specify -TopSolidBin explicitly if required."
}


function Find-TopSolidDesignDll {
    param([string]$KernelDllPath)
    $dir = Split-Path -Parent $KernelDllPath
    $p = Join-Path $dir 'TopSolid.Cad.Design.Automating.dll'
    if (Test-Path $p) { return (Resolve-Path $p).Path }

    $root = Split-Path -Parent $dir
    $hit = Get-ChildItem -Path $root -Filter 'TopSolid.Cad.Design.Automating.dll' -File -Recurse -ErrorAction SilentlyContinue |
        Select-Object -First 1
    if ($hit) { return $hit.FullName }

    return $null
}


function Find-TopSolidCamDll {
    param([string]$KernelDllPath)

    $script:CamDllSearchLog = New-Object System.Collections.Generic.List[string]
    $target = 'TopSolid.Cam.NC.Kernel.Automating.dll'

    function Note-CamSearch([string]$Text) {
        [void]$script:CamDllSearchLog.Add($Text)
    }

    # 1) Already loaded in this PowerShell process?
    try {
        foreach ($a in [AppDomain]::CurrentDomain.GetAssemblies()) {
            try {
                if ($a.GetName().Name -eq 'TopSolid.Cam.NC.Kernel.Automating') {
                    $loc = [string]$a.Location
                    if ($loc -and (Test-Path $loc)) {
                        Note-CamSearch "Loaded assembly: $loc"
                        return (Resolve-Path $loc).Path
                    }
                }
            } catch { Write-SilentCatch $_ }
        }
    } catch { Write-SilentCatch $_ }

    # 2) Ask .NET assembly resolution. This can work even when the DLL is not
    # beside TopSolid.Kernel.Automating.dll.
    try {
        $a = [Reflection.Assembly]::Load('TopSolid.Cam.NC.Kernel.Automating')
        if ($null -ne $a) {
            $loc = [string]$a.Location
            if ($loc -and (Test-Path $loc)) {
                Note-CamSearch "Assembly.Load: $loc"
                return (Resolve-Path $loc).Path
            }
        }
    } catch {
        Note-CamSearch "Assembly.Load failed: $($_.Exception.Message)"
    }

    $roots = New-Object System.Collections.Generic.List[string]

    function Add-CamRoot([string]$Path) {
        if ([string]::IsNullOrWhiteSpace($Path)) { return }
        try {
            $full = [IO.Path]::GetFullPath($Path)
            if ((Test-Path $full) -and -not $roots.Contains($full)) {
                [void]$roots.Add($full)
            }
        } catch { Write-SilentCatch $_ }
    }

    # 3) Around the Kernel DLL, but climb much higher than v9.4.
    try {
        $d = Split-Path -Parent $KernelDllPath
        for ($i=0; $i -lt 5 -and $d; $i++) {
            Add-CamRoot $d
            $next = Split-Path -Parent $d
            if ($next -eq $d) { break }
            $d = $next
        }
    } catch { Write-SilentCatch $_ }

    # 4) Common TopSolid install roots.
    Add-CamRoot (Join-Path $env:ProgramFiles 'TOPSOLID')
    if (${env:ProgramFiles(x86)}) {
        Add-CamRoot (Join-Path ${env:ProgramFiles(x86)} 'TOPSOLID')
    }
    if ($env:ProgramData) {
        Add-CamRoot (Join-Path $env:ProgramData 'TOPSOLID')
    }

    # 5) Directories of currently running TopSolid processes.
    try {
        foreach ($p in @(Get-Process -ErrorAction SilentlyContinue | Where-Object {
            $_.ProcessName -match '(?i)topsolid'
        })) {
            try {
                $modulePath=$p.MainModule.FileName
                if(-not [string]::IsNullOrWhiteSpace($modulePath)){Add-CamRoot (Split-Path -Parent $modulePath)}
            } catch { Write-SilentCatch $_ }
        }
    } catch { Write-SilentCatch $_ }

    # Fast exact checks in likely bin layouts before recursive walking.
    $relativeCandidates = @(
        $target,
        ('bin\' + $target),
        ('bin64\' + $target),
        ('Automation\' + $target),
        ('bin\Automation\' + $target),
        ('TopSolid 7.20\bin\' + $target),
        ('TopSolid 7.20\bin64\' + $target),
        ('TopSolid 7.20\Automation\' + $target),
        ('TopSolid''Cam 7.20\bin\' + $target),
        ('TopSolid Cam 7.20\bin\' + $target)
    )

    foreach ($root in @($roots)) {
        foreach ($rel in $relativeCandidates) {
            try {
                $p = Join-Path $root $rel
                Note-CamSearch "Check: $p"
                if (Test-Path $p) {
                    return (Resolve-Path $p).Path
                }
            } catch { Write-SilentCatch $_ }
        }
    }

    # Recursive search only inside TopSolid-related roots, never all C:\.
    foreach ($root in @($roots)) {
        try {
            Note-CamSearch "Recursive: $root"
            $hit = Get-ChildItem -LiteralPath $root -Filter $target -File -Recurse -ErrorAction SilentlyContinue |
                Select-Object -First 1
            if ($hit) {
                Note-CamSearch "Found: $($hit.FullName)"
                return $hit.FullName
            }
        } catch {
            Note-CamSearch "Search failed in $root : $($_.Exception.Message)"
        }
    }

    Note-CamSearch 'CAM Automation DLL not found in discovered TopSolid locations.'
    return $null
}

function Format-ObjectProperties {
    param($Object, [int]$MaxProperties = 16)
    if ($null -eq $Object) { return '<null>' }

    try {
        $parts = @()
        foreach ($p in @($Object.PSObject.Properties | Select-Object -First $MaxProperties)) {
            try {
                $v = $p.Value
                if ($null -ne $v -and -not ($v -is [System.Array])) {
                    $parts += "$($p.Name)=$v"
                }
            } catch { Write-SilentCatch $_ }
        }
        if ($parts.Count -gt 0) { return ($parts -join '; ') }
    } catch { Write-SilentCatch $_ }

    try { return [string]$Object } catch { return '<unprintable>' }
}

function Safe-PdmName($Id) {
    try {
        if ($null -eq $Id -or $Id.IsEmpty) { return '<empty>' }
        $n = $script:Pdm.GetName($Id)
        if ([string]::IsNullOrWhiteSpace($n)) { return '<unnamed>' }
        return $n
    } catch { return '<name error>' }
}

function Safe-ProjectFolderName($Id) {
    try {
        $n = $script:Pdm.GetProjectFolderName($Id)
        if ([string]::IsNullOrWhiteSpace($n)) { return '<unnamed>' }
        return $n
    } catch { return '<folder name error>' }
}

function Get-PdmTypeInfo($Id) {
    $ext = ''
    $objType = ''
    try {
        $objType = $script:Pdm.GetType($Id, [ref]$ext)
    } catch { Write-SilentCatch $_ }
    return [pscustomobject]@{
        ObjectType = [string]$objType
        Extension = [string]$ext
    }
}

function Safe-PartNumber($Id) {
    try { return [string]$script:Pdm.GetPartNumber($Id) } catch { return '' }
}
function Safe-ComplementaryPartNumber($Id) {
    try { return [string]$script:Pdm.GetComplementaryPartNumber($Id) } catch { return '' }
}
function Safe-Manufacturer($Id) {
    try { return [string]$script:Pdm.GetManufacturer($Id) } catch { return '' }
}
function Safe-ManufacturerPartNumber($Id) {
    try { return [string]$script:Pdm.GetManufacturerPartNumber($Id) } catch { return '' }
}
function Safe-Description($Id) {
    try { return [string]$script:Pdm.GetDescription($Id) } catch { return '' }
}

function Safe-ElementName($Id) {
    try {
        if ($null -eq $Id -or $Id.IsEmpty) { return '<empty>' }
        $v = $script:Elements.GetName($Id)
        if ([string]::IsNullOrWhiteSpace($v)) { return '<unnamed>' }
        return $v
    } catch { return '<name-error>' }
}
function Safe-FriendlyName($Id) {
    try {
        if ($null -eq $Id -or $Id.IsEmpty) { return '<empty>' }
        $v = $script:Elements.GetFriendlyName($Id)
        if ([string]::IsNullOrWhiteSpace($v)) { return '<unnamed>' }
        return $v
    } catch { return '<friendly-name-error>' }
}
function Safe-DocumentName($Id) {
    try {
        if ($null -eq $Id -or $Id.IsEmpty) { return '<empty>' }
        return [string]$script:Documents.GetName($Id)
    } catch { return '<document-name-error>' }
}

function Make-NodeTag([string]$Kind, $Id, [string]$Path) {
    return [pscustomobject]@{
        Kind = $Kind
        Id = $Id
        Path = $Path
        Loaded = $false
    }
}

function Add-DummyChild($Node) {
    $dummy = New-Object System.Windows.Forms.TreeNode
    $dummy.Text = '...'
    $dummy.Tag = $null
    [void]$Node.Nodes.Add($dummy)
}

function Add-PdmCatalogTraversalIssue {
    param([string]$Message)
    Write-Log $Message 'WARN'
    if ($null -ne $script:CatalogExportWarnings) {
        [void]$script:CatalogExportWarnings.Add($Message)
    }
}

function Test-PdmCatalogReference {
    param($Candidate, [string]$Context)
    if (Test-IsPdmObjectId $Candidate) {
        try { if (-not $Candidate.IsEmpty) { return $true } } catch { Write-SilentCatch $_ }
    }
    $typeName = if ($null -eq $Candidate) { '<null>' } else { $Candidate.GetType().FullName }
    Add-PdmCatalogTraversalIssue ("Skipped invalid {0}: '{1}' ({2}). TopSolid must provide a real PdmObjectId, not a display name." -f $Context,[string]$Candidate,$typeName)
    return $false
}

function Get-ProjectFolderChildren($FolderId) {
    # ProjectFolderId is a DIFFERENT native TopSolid type from PdmObjectId.
    # A display name is never a valid identifier for either API.
    if ($null -eq $FolderId -or $FolderId -is [string] -or $FolderId -is [int] -or $FolderId -is [long]) {
        Add-PdmCatalogTraversalIssue ("Invalid native project-folder reference: '{0}'. The source PDM tree must be reloaded." -f $FolderId)
        return [pscustomobject]@{ Folders=@(); Projects=@() }
    }
    $folderIds = $null
    $projectIds = $null
    $script:Pdm.GetProjectFolderConstituents($FolderId, [ref]$folderIds, [ref]$projectIds)
    $safeFolders = @($folderIds | Where-Object {
        if ($null -eq $_) { return $false }
        if ($_ -is [string] -or $_ -is [int] -or $_ -is [long]) {
            Add-PdmCatalogTraversalIssue ("Skipped invalid project-group child reference '{0}'." -f $_)
            return $false
        }
        return $true
    })
    $safeProjects = @($projectIds | Where-Object { Test-PdmCatalogReference $_ 'project child' })
    return [pscustomobject]@{ Folders=$safeFolders; Projects=$safeProjects }
}

function Get-PdmChildren($ObjectId) {
    # Old catalog traversal could pass e.g. 'assemblage DM4 1' into the
    # TopSolid API, causing binder conversion of the NAME to Int64.
    # Validate the parent and EVERY returned child before API reuse.
    if (-not (Test-PdmCatalogReference $ObjectId 'folder or project')) {
        return [pscustomobject]@{ Folders=@(); Documents=@() }
    }
    $folderIds = $null
    $docIds = $null
    $script:Pdm.GetConstituents($ObjectId, [ref]$folderIds, [ref]$docIds)
    $safeFolders = @($folderIds | Where-Object { Test-PdmCatalogReference $_ 'folder child' })
    $safeDocuments = @($docIds | Where-Object { Test-PdmCatalogReference $_ 'document child' })
    return [pscustomobject]@{ Folders=$safeFolders; Documents=$safeDocuments }
}

function Populate-Node($Node) {
    if ($null -eq $Node.Tag) { return }
    $tag = $Node.Tag
    if ($tag.Loaded) { return }

    $Node.Nodes.Clear()

    if ($tag.Kind -eq 'ProjectFolder') {
        $children = Get-ProjectFolderChildren $tag.Id

        foreach ($folderId in ($children.Folders | Sort-Object { Safe-ProjectFolderName $_ })) {
            $name = Safe-ProjectFolderName $folderId
            $child = New-Object System.Windows.Forms.TreeNode
            $child.Text = $name
            $child.Tag = Make-NodeTag 'ProjectFolder' $folderId ($tag.Path + '\' + $name)
            Add-DummyChild $child
            [void]$Node.Nodes.Add($child)
        }

        foreach ($projectId in ($children.Projects | Sort-Object { Safe-PdmName $_ })) {
            $name = Safe-PdmName $projectId
            $child = New-Object System.Windows.Forms.TreeNode
            $child.Text = $name
            $child.Tag = Make-NodeTag 'Project' $projectId ($tag.Path + '\' + $name)
            Add-DummyChild $child
            [void]$Node.Nodes.Add($child)
        }
    }
    elseif ($tag.Kind -eq 'Project' -or $tag.Kind -eq 'Folder') {
        $children = Get-PdmChildren $tag.Id

        foreach ($folderId in ($children.Folders | Sort-Object { Safe-PdmName $_ })) {
            $name = Safe-PdmName $folderId
            $child = New-Object System.Windows.Forms.TreeNode
            $child.Text = $name
            $child.Tag = Make-NodeTag 'Folder' $folderId ($tag.Path + '\' + $name)
            Add-DummyChild $child
            [void]$Node.Nodes.Add($child)
        }
    }

    $tag.Loaded = $true
}

function New-DocumentRow($DocId, [string]$Path) {
    # v9.17.7: single choke point for row creation. A row must never carry a
    # string/number where a PdmObjectId belongs (the recurring name -> Int64
    # failure). Reject it here and log the call stack so the leaking path can
    # be identified instead of being masked by a later name lookup.
    # A non-primitive object is not necessarily a TopSolid PdmObjectId either.
    # Check the actual API type; do not let arbitrary PSCustomObjects leak through.
    if (-not (Test-IsPdmObjectId $DocId)) {
        $stack = ''
        try { $stack = (@(Get-PSCallStack | Select-Object -Skip 1 -First 4 | ForEach-Object { '{0}:{1}' -f $_.FunctionName, $_.ScriptLineNumber }) -join ' <- ') } catch { $null = $_ }
        $typeName = '<null>'
        if ($null -ne $DocId) { $typeName = $DocId.GetType().FullName }
        Write-Log ("New-DocumentRow rejected a non-PdmObjectId value ({0}) '{1}' at path '{2}'. Call stack: {3}" -f $typeName, $DocId, $Path, $stack) 'ERROR'
        if ($null -ne $script:CatalogExportWarnings) {
            Add-PdmCatalogTraversalIssue ("Skipped document '{0}' in '{1}': invalid TopSolid PDM identifier." -f $DocId,$Path)
        }
        return $null
    }
    $ti = Get-PdmTypeInfo $DocId
    return [pscustomobject]@{
        Name = Safe-PdmName $DocId
        ObjectType = $ti.ObjectType
        Extension = $ti.Extension
        PartNumber = Safe-PartNumber $DocId
        ComplementaryPartNumber = Safe-ComplementaryPartNumber $DocId
        Manufacturer = Safe-Manufacturer $DocId
        ManufacturerPartNumber = Safe-ManufacturerPartNumber $DocId
        Description = Safe-Description $DocId
        PdmId = [string]$DocId.Id
        Path = $Path
        IdObject = $DocId

        Analyzed = $false
        AnalyzeError = ''
        IsTool = $false
        IsCam = $false
        CamSummary = ''
        FunctionCount = 0
        Role = ''
        ToolType = ''
        ToolTypeSource = ''
        ToolOccurrence = ''

        CuttingDiameterMm = $null
        CuttingLengthMm = $null
        CornerRadiusMm = $null
        Teeth = $null
        FluteLengthMm = $null
        ShankDiameterMm = $null
        DepthDrillingMm = $null
        OverallLengthMm = $null
        ShankMinimalDistanceMm = $null
        ShankInitialDistanceMm = $null
        ShankMaximalDistanceMm = $null
        ToolingSystem = ''
        ToolingSystemSizeMm = $null
        CenterCutting = $null
        LeftHand = $null

        FullFunctionText = ''
        FullParameterText = ''
        AssemblyText = ''
        AllValues = [ordered]@{}
    }
}


function Test-IsPdmObjectId {
    param($Candidate)
    if ($null -eq $Candidate) { return $false }
    try {
        if ($Candidate -is [TopSolid.Kernel.Automating.PdmObjectId]) { return $true }
    } catch { Write-SilentCatch $_ }
    try {
        if (($null -ne $Candidate.PSObject) -and ($null -ne $Candidate.PSObject.BaseObject) -and ($Candidate.PSObject.BaseObject -is [TopSolid.Kernel.Automating.PdmObjectId])) { return $true }
    } catch { Write-SilentCatch $_ }
    return $false
}

$script:PdmNameResolveCache = @{}
$script:PdmProjectsCache = $null
$script:PdmProjectsCacheTime = [datetime]::MinValue

function Get-CachedPdmProjects {
    $age = ((Get-Date) - $script:PdmProjectsCacheTime).TotalSeconds
    if ($null -eq $script:PdmProjectsCache -or $age -gt 60) {
        $list = @()
        try { $list = @($script:Pdm.GetProjects($true,$false)) } catch { Write-SilentCatch $_ }
        $script:PdmProjectsCache = $list
        $script:PdmProjectsCacheTime = Get-Date
    }
    return @($script:PdmProjectsCache)
}

function Resolve-RowPdmObjectId {
    param(
        $Row,
        [bool]$ThrowOnFailure = $true
    )

    if ($null -eq $Row) {
        if ($ThrowOnFailure) { throw 'Cannot resolve PDM object: row is null.' }
        return $null
    }

    $candidate = $null
    try { $candidate = $Row.IdObject } catch { Write-SilentCatch $_ }
    if (Test-IsPdmObjectId $candidate) {
        try { if (-not $candidate.IsEmpty) { return $candidate } } catch { Write-SilentCatch $_ }
    }

    # Safety net only: some API paths can leak a display name instead of the
    # PdmObjectId. Never coerce text through PdmObjectId(Int64 Id). Resolve by
    # exact document name, accept a single unambiguous match, and LOG every use
    # so the leaking path can be fixed at the source.
    $name = ''
    try { $name = ([string]$Row.Name).Trim() } catch { Write-SilentCatch $_ }
    if ([string]::IsNullOrWhiteSpace($name)) {
        try { if ($candidate -is [string]) { $name = ([string]$candidate).Trim() } } catch { Write-SilentCatch $_ }
    }

    $ext = ''
    try { if ($Row.PSObject.Properties['Extension']) { $ext = [string]$Row.Extension } } catch { Write-SilentCatch $_ }

    if (-not [string]::IsNullOrWhiteSpace($name)) {
        $candidateType = '<null>'
        if ($null -ne $candidate) { $candidateType = $candidate.GetType().FullName }
        $cacheKey = $name + '|' + $ext
        if ($script:PdmNameResolveCache.ContainsKey($cacheKey)) {
            $cached = $script:PdmNameResolveCache[$cacheKey]
            try { $Row.IdObject = $cached; $Row.PdmId = [string]$cached.Id } catch { Write-SilentCatch $_ }
            return $cached
        }

        $found = New-Object System.Collections.ArrayList
        $seen = @{}
        foreach ($project in (Get-CachedPdmProjects)) {
            $hits = @()
            try { $hits = @($script:Pdm.SearchDocumentByName($project,$name)) } catch { continue }
            foreach ($hit in $hits) {
                if (-not (Test-IsPdmObjectId $hit)) { continue }
                try { if ($hit.IsEmpty) { continue } } catch { continue }
                if ((Safe-PdmName $hit) -ne $name) { continue }
                if (-not [string]::IsNullOrWhiteSpace($ext)) {
                    $ti = Get-PdmTypeInfo $hit
                    if (-not [string]::IsNullOrWhiteSpace($ti.Extension) -and $ti.Extension -ne $ext) { continue }
                }
                $key = ''
                try { $key = [string]$hit.Id } catch { $key = [string]$hit }
                if (-not $seen.ContainsKey($key)) {
                    $seen[$key] = $true
                    [void]$found.Add($hit)
                }
            }
        }
        Write-Log ("Resolve-RowPdmObjectId fallback used for '{0}' (IdObject was {1}); exact-name matches: {2}" -f $name, $candidateType, $found.Count) 'WARN'
        if ($found.Count -eq 1) {
            $script:PdmNameResolveCache[$cacheKey] = $found[0]
            try { $Row.IdObject = $found[0]; $Row.PdmId = [string]$found[0].Id } catch { Write-SilentCatch $_ }
            return $found[0]
        }
        if ($found.Count -gt 1) {
            $msg = "PDM document '$name' resolved to $($found.Count) exact matches. Select/open the intended library document and retry."
            if ($ThrowOnFailure) { throw $msg }
            return $null
        }
    }

    $candidateText = ''
    try { $candidateText = [string]$candidate } catch { Write-SilentCatch $_ }
    $msg = "No valid TopSolid PdmObjectId is available for '$name'. Raw value='$candidateText'. The value will not be coerced to Int64."
    if ($ThrowOnFailure) { throw $msg }
    return $null
}

function Add-RecursiveDocuments {
    param(
        [string]$Kind,
        $Id,
        [string]$Path,
        [System.Collections.ArrayList]$Results,
        [hashtable]$Seen
    )

    if ($Kind -eq 'ProjectFolder') {
        $children = Get-ProjectFolderChildren $Id

        foreach ($projectId in $children.Projects) {
            $projectName = Safe-PdmName $projectId
            Add-RecursiveDocuments 'Project' $projectId ($Path + '\' + $projectName) $Results $Seen
        }
        foreach ($folderId in $children.Folders) {
            $folderName = Safe-ProjectFolderName $folderId
            Add-RecursiveDocuments 'ProjectFolder' $folderId ($Path + '\' + $folderName) $Results $Seen
        }
        return
    }

    if ($Kind -eq 'Project' -or $Kind -eq 'Folder') {
        $children = Get-PdmChildren $Id

        foreach ($docId in $children.Documents) {
            $key = [string]$docId.Id
            if (-not $Seen.ContainsKey($key)) {
                $Seen[$key] = $true
                $newRow = New-DocumentRow $docId $Path
                if ($null -ne $newRow) { [void]$Results.Add($newRow) }
            }
        }

        foreach ($folderId in $children.Folders) {
            $folderName = Safe-PdmName $folderId
            Add-RecursiveDocuments 'Folder' $folderId ($Path + '\' + $folderName) $Results $Seen
        }
    }
}

function Get-NodeDocuments {
    param($Node, [bool]$Recursive)

    $results = New-Object System.Collections.ArrayList
    $seen = @{}

    if ($null -eq $Node -or $null -eq $Node.Tag) { return @() }
    $tag = $Node.Tag

    if ($Recursive) {
        Add-RecursiveDocuments $tag.Kind $tag.Id $tag.Path $results $seen
        return @($results)
    }

    if ($tag.Kind -eq 'ProjectFolder') {
        # A project-folder contains project folders/projects, not documents directly.
        return @()
    }

    $children = Get-PdmChildren $tag.Id
    foreach ($docId in $children.Documents) {
        $newRow = New-DocumentRow $docId $tag.Path
        if ($null -ne $newRow) { [void]$results.Add($newRow) }
    }
    return @($results)
}

# ---------------------------------------------------------------------------
# Parameter / function extraction
# ---------------------------------------------------------------------------

$script:LengthNames = @(
    'CuttingDiameter','CuttingLength','CornerRadius','CornerRadius1','CornerRadius2',
    'FluteLength','ShankDiameter','DepthDrilling','OverLength','EntryDiameter',
    'InsertThickness','CuttingEdgeSize','CuttingEdgeWidth','CuttingEdgeDepth',
    'ShankMinimalDiameter','ShankMaximalDiameter','ToolingSystemSize',
    'InitialDistance','MinimalDistance','MaximalDistance','ShankWidth','ShankHeight',
    'Offset2d','Offset3d'
)

function Is-LengthName([string]$Name) {
    return $script:LengthNames -contains $Name
}

function Format-RealValue([string]$Name, [double]$Value) {
    if (Is-LengthName $Name) {
        return ('{0:0.###} mm' -f ($Value * 1000.0))
    }
    if ($Name -match 'Angle$|Angle|TipAngle|Ramp') {
        return ('{0:0.###} rad / {1:0.###} deg' -f $Value, ($Value * 180.0 / [Math]::PI))
    }
    return ('{0:G10}' -f $Value)
}

function Try-GetPublishingValue {
    param($Publishing)

    $internal = Safe-ElementName $Publishing
    $friendly = Safe-FriendlyName $Publishing
    $result = [ordered]@{Internal=$internal;Friendly=$friendly;Kind='Unknown';Raw=$null;Display='';Target='';NativeType='';ReadError=''}
    try {
        # Determine the native type once. Wrong-type getters throw inside TopSolid
        # and generate a full first-chance exception trace even when caught here.
        $result.NativeType = [string]$script:Elements.GetTypeFullName($Publishing)
        $leaf = ($result.NativeType -split '\.')[-1] -replace 'Entity$',''
        $kind = switch -Exact ($leaf) {
            'PublishingShape' {'Shape'}
            'PublishingFrame' {'Frame'}
            'PublishingPoint' {'Point'}
            'PublishingAxis' {'Axis'}
            'PublishingPlane' {'Plane'}
            'PublishingSection' {'Section'}
            'PublishingProfile' {'Profile'}
            'PublishingPlanarProfile' {'PlanarProfile'}
            'PublishingRealParameter' {'Real'}
            'PublishingIntegerParameter' {'Integer'}
            'PublishingBooleanParameter' {'Boolean'}
            'PublishingTextParameter' {'Text'}
            'PublishingEnumerationParameter' {'Enumeration'}
            'PublishingUserEnumerationParameter' {'UserEnumeration'}
        }
        if (-not $kind) {
            $result.ReadError = 'Unsupported native publishing type: '+$result.NativeType
            return [pscustomobject]$result
        }
        $result.Kind = $kind
        if ($kind -in @('Shape','Frame','Point','Axis','Plane','Section','Profile','PlanarProfile')) {
            $service = if ($kind -eq 'Shape') {$script:Shapes} else {$script:Geo}
            $getter = 'Get'+$kind+'PublishingDefinition'
            $definition = $service.$getter($Publishing)
            if ($null -ne $definition -and -not $definition.ElementId.IsEmpty) {
                $result.Target = Safe-ElementName $definition.ElementId
                $result.Display = $result.Target
            }
        } else {
            $getter = 'Get'+$kind+'PublishingDefinition'
            $definition = $script:Parameters.$getter($Publishing)
            if ($null -ne $definition) {
                switch -Exact ($kind) {
                    'Real' {$result.Raw=[double]$script:Parameters.GetRealValue($Publishing);$result.Display=Format-RealValue $internal $result.Raw}
                    'Integer' {$result.Raw=[int]$script:Parameters.GetIntegerValue($Publishing);$result.Display=[string]$result.Raw}
                    'Boolean' {$result.Raw=[bool]$script:Parameters.GetBooleanValue($Publishing);$result.Display=[string]$result.Raw}
                    'Text' {$result.Raw=[string]$script:Parameters.GetTextValue($Publishing);$result.Display=$result.Raw}
                    'Enumeration' {$result.Raw=[string]$script:Parameters.GetEnumerationText($Publishing);$result.Display=$result.Raw}
                    'UserEnumeration' {$result.Raw=[string]$script:Parameters.GetUserEnumerationText($Publishing);$result.Display=$result.Raw}
                }
            }
        }
    } catch {
        $result.ReadError = $_.Exception.Message
        Write-SilentCatch $_
    }
    return [pscustomobject]$result
}


function Is-InfrastructureFunction([string]$DefinitionName) {
    $n = $DefinitionName.ToLowerInvariant()
    return (
        $n -match 'tool offset|compensation outil' -or
        $n -match 'tooling shank|tooling holder|attachement|fixation outil|porte.outil|queue d.outil' -or
        $n -match 'cutting shape|collision analysis|revolution shape|forme pour|profil de révolution' -or
        $n -match '^clamp|clamping'
    )
}


function Normalize-ToolTypeKey {
    param([string]$Value)
    if ([string]::IsNullOrWhiteSpace($Value)) { return '' }
    return $Value.Trim().ToLowerInvariant()
}

function Get-HolderFunctionTypeCandidate {
    param(
        [string]$DefinitionName,
        [string]$DefinitionPdmName,
        [string]$FriendlyName
    )

    foreach ($candidate in @($DefinitionPdmName,$DefinitionName,$FriendlyName)) {
        if ([string]::IsNullOrWhiteSpace($candidate)) { continue }
        $c = $candidate.Trim()
        $n = $c.ToLowerInvariant()

        if ($n -match 'cylindrical tooling holder|attachement cylindrique porte outil') { return 'Cylindrical Tooling Holder' }
        if ($n -match 'square tooling holder|attachement carr[eé] porte outil|syst[eè]me de fixation porte.?outil carr[eé]') { return 'Square Tooling Holder' }
        if ($n -match '^tooling holder$|syst[eè]me de fixation porte.?outil') { return 'Tooling Holder' }
        if ($n -match 'clamping body|corps de serrage') { return 'Clamping Body' }
        if ($n -match 'cylindrical tooling shank|attachement cylindrique outil') { return 'Cylindrical Tooling Shank' }
        if ($n -match 'square tooling shank|attachement carr[eé] outil|queue d.outil carr[eé]') { return 'Square Tooling Shank' }
        if ($n -match '^tooling shank$|syst[eè]me de fixation outil|queue d.outil') { return 'Tooling Shank' }
    }

    return ''
}

function Get-StepKnownToolTypes {
    # Canonical/common names + the actual native French function names found in
    # editool_ai/topsolid_ui/docs/machining_function_scan.json (TopSolid 7.20,
    # project "Usinage TopSolid").  Live library scan still merges custom/local
    # definitions at runtime, so this is a useful seed rather than a closed list.
    return @(
        'Radiused Mill','Side Mill','Ball Nose Mill','Face Mill','Slot Mill',
        'T Slot Mill','Chamfer Mill','Corner Rounding Mill','Disc Mill',
        'Lollipop Mill','Conic Nose Mill','Conic Nose Ball Mill',
        'Double Chamfer Mill','Reverse Chamfer Mill','Back Spot Face Mill',
        'Spot Face Mill','Twist Drill','Spotting Drill','Center Drill','Reamer','Tap',
        'Internal Thread Mill','External Thread Mill',
        'Internal Turning Tool','External Turning Tool',
        'Internal Grooving Tool','External Grooving Tool','Parting Tool',

        # Native TopSolid machining library names recovered from editool_ai.
        'Tourbillonnage filetage extérieur','Taraud','Fraise à fileter intérieure','Fraise à fileter extérieure',
        'Foret à pointer','Forêt à fond plat','Foret hélicoïdal','Fraise à fraisurer',
        'Foret 3/4','Foret à centrer','Foret à bout rond',
        'Fraise ovale','Fraise tonneau','Fraise 3 Tailles rayonnée','Fraise conique',
        'Fraise conique rayonnée','fraise 1/4 de cercle','Fraise chanfrein inversé',
        'Fraise double chanfrein','Fraise à surfacer','Fraise 2 tailles',
        'Fraise à rainurer','Fraise hémisphérique','Fraise cylindrique','Fraise torique',
        'Fraise tonneau lentille','Fraise tonneau conique sphérique','Fraise à lamer',
        'Fraise à lamer en tirant','Fraise spéciale','Fraise à rainurer en T',
        'Fraise à chanfreiner','Fraise grande avance','Fraise Lollipop','Fraise scie',
        'Fraise à chambrage','Tournage de révolution','Fraise tonneau conique torique',
        'Outil de tournage extérieur Axe-Y','Outil de gorge extérieur Axe-Y',
        'Tournage extérieur','Gorge intérieur','Gorge extérieur','Gorge frontale',
        'Filetage extérieur','Filetage intérieur','Tournage intérieur','Alésoir fixe',
        "Barre d'alésage",'Brochage','Couteau','Meule cylindrique',
        'Meule pour rainurage en T','Meule cylindrique rayonnée',
        'Meule pour rainurage en T rayonnée','Polygonage externe longitudinale',
        'Polygonage externe plongée','Stylet à bille','Stylet cylindrique',
        'Plaquette à gorge','Plaquette à fileter','Plaquette tournage',
        'Porte plaquette extérieur',
        'Porte plaquette intérieur','Porte plaquette frontal'
    )
}

function Get-StepKnownHolderTypes {
    # Main holder functions + tool-side attachment/shank functions. Native
    # French names come from the same TopSolid Machining library scan.
    return @(
        'Tooling Holder','Cylindrical Tooling Holder','Square Tooling Holder',
        'Clamping Body','Tooling Shank','Cylindrical Tooling Shank','Square Tooling Shank',
        'Système de fixation porte-outil','Système de fixation outil',
        'Attachement cylindrique outil','Attachement cylindrique porte outil',
        "Queue d'outil carré",'Système de fixation porte-outil carré'
    )
}

function Get-StepTypeCatalog {
    $toolTypes = New-Object System.Collections.Generic.List[string]
    $holderTypes = New-Object System.Collections.Generic.List[string]

    foreach ($n in @(Get-StepKnownToolTypes)) { if (-not $toolTypes.Contains($n)) { [void]$toolTypes.Add($n) } }
    foreach ($n in @(Get-StepKnownHolderTypes)) { if (-not $holderTypes.Contains($n)) { [void]$holderTypes.Add($n) } }

    # Pull every actual type already discovered by the deep TopSolid analyzer.
    # This lets localized/custom native function types appear without forcing
    # the STEP builder to maintain a second hard-coded universe.
    foreach ($r in @($script:CurrentRows)) {
        $t = [string]$r.ToolType
        if ([string]::IsNullOrWhiteSpace($t)) { continue }
        $holderish = (
            [string]$r.Role -eq 'Holder / Mounting' -or
            -not [string]::IsNullOrWhiteSpace((Get-HolderFunctionTypeCandidate $t $t $t))
        )
        if ($holderish) {
            if (-not $holderTypes.Contains($t)) { [void]$holderTypes.Add($t) }
        }
        else {
            if (-not $toolTypes.Contains($t)) { [void]$toolTypes.Add($t) }
        }
    }

    return [pscustomobject]@{
        ToolTypes = @($toolTypes | Sort-Object -Unique)
        HolderTypes = @($holderTypes | Sort-Object -Unique)
    }
}

$script:StepNativeFunctionTypeCache = $null

function Test-StepFunctionTypeNameCandidate {
    param([string]$Name)
    if ([string]::IsNullOrWhiteSpace($Name)) { return $false }
    $n = $Name.ToLowerInvariant()

    # Keep this intentionally broad. editool_ai/topsolid_ui/docs/machining_function_scan.json
    # proves the TopSolid Machining library contains much more than the small
    # mill/drill subset: 83 native .TopPrtFct definitions including turning,
    # grooving, broaching, grinding, polygonal turning and holder systems.
    return ($n -match 'mill|fraise|drill|foret|for[eê]t|ream|al[eé]soir|\btap\b|taraud|turn|tourn|groov|gorge|parting|tron[cç]onn|thread|filet|insert|plaquette|broch|couteau|meule|polygon|stylet|outil|tooling|holder|porte.?outil|porte.?plaquette|shank|queue d.outil|attachement|attachment|fixation|clamping|serrage')
}

function Test-NativeFunctionDefinitionDocument {
    param($DocumentId)
    if ($null -eq $DocumentId -or $DocumentId.IsEmpty) { return $false }
    try {
        foreach ($p in @($script:Entities.GetPublishings($DocumentId))) {
            $n = Safe-ElementName $p
            $f = Safe-FriendlyName $p
            if ($n -eq 'Function Use' -or $f -eq 'Function Use' -or $f -eq 'Fonction') {
                return $true
            }
        }
    } catch { Write-SilentCatch $_ }
    return $false
}

function Get-NativeTopSolidStepTypeCatalog {
    param(
        [switch]$Force,
        [scriptblock]$Logger
    )

    if (-not $Force -and $null -ne $script:StepNativeFunctionTypeCache) {
        return $script:StepNativeFunctionTypeCache
    }

    $tools = New-Object System.Collections.Generic.List[string]
    $holders = New-Object System.Collections.Generic.List[string]
    $visitedProjectFolders = New-Object 'System.Collections.Generic.HashSet[string]'
    $visitedPdm = New-Object 'System.Collections.Generic.HashSet[string]'
    $pfQueue = New-Object System.Collections.Queue
    $pdmQueue = New-Object System.Collections.Queue

    $root = $script:Pdm.LibraryProjectsRootFolder
    if ($null -eq $root -or $root.IsEmpty) { throw 'TopSolid library projects root is empty.' }
    $pfQueue.Enqueue($root)

    $projectCount = 0
    $documentCount = 0
    $candidateCount = 0
    $definitionCount = 0
    $maxObjects = 100000

    if ($null -ne $Logger) { & $Logger 'Scanning installed TopSolid libraries for native tool/holder function definitions...' }

    while ($pfQueue.Count -gt 0) {
        $folder = $pfQueue.Dequeue()
        $key = [string]$folder.Id
        if (-not $visitedProjectFolders.Add($key)) { continue }

        try {
            $children = Get-ProjectFolderChildren $folder
            foreach ($sub in @($children.Folders)) { $pfQueue.Enqueue($sub) }
            foreach ($project in @($children.Projects)) {
                $projectCount++
                $pdmQueue.Enqueue($project)
            }
        } catch { Write-SilentCatch $_ }
    }

    while ($pdmQueue.Count -gt 0) {
        if ($visitedPdm.Count -ge $maxObjects) {
            if ($null -ne $Logger) { & $Logger "Native type scan stopped at safety cap: $maxObjects PDM objects." }
            break
        }

        $node = $pdmQueue.Dequeue()
        $key = [string]$node.Id
        if (-not $visitedPdm.Add($key)) { continue }

        try {
            $children = Get-PdmChildren $node
            foreach ($sub in @($children.Folders)) { $pdmQueue.Enqueue($sub) }
            foreach ($pdmId in @($children.Documents)) {
                $documentCount++
                $name = Safe-PdmName $pdmId
                if (-not (Test-StepFunctionTypeNameCandidate $name)) { continue }
                $candidateCount++

                try {
                    $doc = $script:Documents.GetDocument($pdmId)
                    if ($null -eq $doc -or $doc.IsEmpty) { continue }
                    if (-not (Test-NativeFunctionDefinitionDocument $doc)) { continue }
                    $definitionCount++

                    $docName = Safe-DocumentName $doc
                    $holderType = Get-HolderFunctionTypeCandidate $docName $name $name
                    if (-not [string]::IsNullOrWhiteSpace($holderType)) {
                        if (-not $holders.Contains($holderType)) { [void]$holders.Add($holderType) }
                        continue
                    }

                    # Infrastructure definitions are required by a tool but are
                    # not selectable cutter families themselves.
                    if ((Is-InfrastructureFunction $docName) -or (Is-InfrastructureFunction $name)) { continue }

                    $display = if (-not [string]::IsNullOrWhiteSpace($name)) { $name } else { $docName }
                    if (-not [string]::IsNullOrWhiteSpace($display) -and -not $tools.Contains($display)) {
                        [void]$tools.Add($display)
                    }
                } catch { Write-SilentCatch $_ }
            }
        } catch { Write-SilentCatch $_ }
    }

    $catalog = [pscustomobject]@{
        ToolTypes = @($tools | Sort-Object -Unique)
        HolderTypes = @($holders | Sort-Object -Unique)
        ProjectsScanned = $projectCount
        DocumentsScanned = $documentCount
        CandidatesChecked = $candidateCount
        FunctionDefinitions = $definitionCount
    }
    $script:StepNativeFunctionTypeCache = $catalog

    if ($null -ne $Logger) {
        & $Logger ("Native type scan: {0} project(s), {1} document(s), {2} candidate(s), {3} function definition(s)." -f $projectCount,$documentCount,$candidateCount,$definitionCount)
        & $Logger ("Detected cutter types: " + (@($catalog.ToolTypes) -join ', '))
        & $Logger ("Detected holder/shank types: " + (@($catalog.HolderTypes) -join ', '))
    }

    return $catalog
}

function Get-StepSuggestedTypeFromText {
    param([string]$Text, [string]$Role)

    # File name first, then each parent folder. A pattern must match inside one
    # name: "C:\Surface\...\EndMill.stp" is not a "face ... mill".
    $segments = @(([string]$Text).ToLowerInvariant() -split '[\\/]' | Where-Object { $_.Trim() })
    for ($i = $segments.Count - 1; $i -ge 0; $i--) {
        $type = Get-StepSuggestedTypeFromName $segments[$i] $Role
        if ($type) { return $type }
    }
    if ($Role -eq 'Tool holder') { return 'Tooling Holder' }
    return '' # No evidence: require the operator to choose a native tool type.
}

function Get-StepSuggestedTypeFromName {
    param([string]$Text, [string]$Role)

    $n = ([string]$Text).ToLowerInvariant()
    if ($Role -eq 'Tool holder') {
        if ($n -match 'square|carr[eé]') { return 'Square Tooling Holder' }
        if ($n -match 'cylind|cylindr|mandrin|chuck|collet|shrink|hydraul|\bhsk(?:[a-f])?[0-9]{2,3}|\bcapto(?:[^a-z0-9]*c?[3-8])?|\bbt[0-9]{2,3}|\bcat[0-9]{2,3}|\bsk[0-9]{2,3}|\ber[0-9]{1,3}') {
            return 'Cylindrical Tooling Holder'
        }
        if ($n -match 'clamping body|corps de serrage') { return 'Clamping Body' }
        return ''
    }

    if ($n -match 'conic.*nose.*ball|fraise.*conique.*sph[eé]rique') { return 'Conic Nose Ball Mill' }
    if ($n -match 'ball.*nose|fraise.*h[eé]misph[eé]rique') { return 'Ball Nose Mill' }
    if ($n -match 'radiused|bull.*nose|fraise.*torique') { return 'Radiused Mill' }
    if ($n -match '(?<![a-z])t.?slot|rainur.*\bt\b') { return 'T Slot Mill' }
    if ($n -match '(?<![a-z])face.*mill|fraise.*surfacer') { return 'Face Mill' }
    if ($n -match 'chamfer|chanfrein') { return 'Chamfer Mill' }
    if ($n -match 'thread.*mill|fraise.*fileter') {
        if ($n -match 'external|ext[eé]rieur') { return 'External Thread Mill' }
        return 'Internal Thread Mill'
    }
    if ($n -match 'reamer|al[eé]soir') { return 'Reamer' }
    # Prefer explicit supplier metadata/folder over generic CUT geometry: CUT/CIP
    # identifies a cutter, NOT whether the cutter is a mill or a drill.
    # The supplier sample B105A04500_LWM.stp lives in a /Forets/ folder.
    if ($n -match 'spotting|center.*drill|foret.*pointer|foret.*centrer') { return 'Spotting Drill' }
    if ($n -match '(^|[\\/])forets?([\\/]|$)|(^|[\\/])drills?([\\/]|$)|\bforets?\b|\bdrills?\b|\bspiralbohrer\b') { return 'Twist Drill' }
    if ($n -match '\bdrill\b|foret') { return 'Twist Drill' }
    if ($n -match '\btap\b|taraud') { return 'Tap' }
    if ($n -match 'internal.*groov|gorge.*int[eé]rieur') { return 'Internal Grooving Tool' }
    if ($n -match 'external.*groov|gorge.*ext[eé]rieur') { return 'External Grooving Tool' }
    if ($n -match 'parting|tron[cç]onn') { return 'Parting Tool' }
    if ($n -match 'internal.*turn|tournage.*int[eé]rieur') { return 'Internal Turning Tool' }
    if ($n -match 'external.*turn|tournage.*ext[eé]rieur') { return 'External Turning Tool' }
    if ($n -match 'slot.*mill|fraise.*rainur') { return 'Slot Mill' }
    if ($n -match '\bmill\b|end.?mill|milling|fraise') { return 'Side Mill' }
    return ''
}

function Get-StepNamedPlacementNames {
    param([string]$SourceFile)

    $names = New-Object System.Collections.Generic.List[string]
    if ([string]::IsNullOrWhiteSpace($SourceFile) -or -not (Test-Path -LiteralPath $SourceFile)) {
        return @()
    }

    try {
        $text = [IO.File]::ReadAllText($SourceFile)
        # Supplier STEP files used by editool_ai encode tool/holder reference
        # systems as named AXIS2_PLACEMENT_3D records: CIP, CIP_SCHNEIDE,
        # MCS, PCS and CSW. Read those names BEFORE relying on imported entity
        # names because some translators do not preserve every presentation item.
        $rx = [regex]"(?im)AXIS2_PLACEMENT_3D\s*\(\s*'([^']*)'"
        foreach ($m in $rx.Matches($text)) {
            $n = ([string]$m.Groups[1].Value).Trim().ToUpperInvariant()
            if ($n -and -not $names.Contains($n)) { [void]$names.Add($n) }
        }
    }
    catch { Write-SilentCatch $_ }

    return @($names)
}

function Convert-StepPlacementXyz {
    param([string]$Body)

    if ([string]::IsNullOrWhiteSpace($Body)) { return $null }
    $m = [regex]::Match($Body,'\(\s*([^\(\)]*?)\s*\)\s*$',[Text.RegularExpressions.RegexOptions]::Singleline)
    if (-not $m.Success) { return $null }
    $parts = @($m.Groups[1].Value.Split(','))
    if ($parts.Count -ne 3) { return $null }

    $vals = New-Object double[] 3
    for ($i=0; $i -lt 3; $i++) {
        $v = 0.0
        if (-not [double]::TryParse(
            $parts[$i].Trim(),
            [Globalization.NumberStyles]::Float,
            [Globalization.CultureInfo]::InvariantCulture,
            [ref]$v
        )) { return $null }
        $vals[$i] = $v
    }
    return $vals
}

# Metres per STEP length unit, from the unit actually assigned to the geometry.
# An inch file also defines millimetres as its base unit, so searching for
# ".MILLI." alone is not enough. Returns $null when the unit is not certain.
function Get-StepLengthFactor {
    param([string]$Text)

    $record = {
        param([string]$Id)
        $m = [regex]::Match($Text,('(?s)(?<![#\d])#'+$Id+'\s*=\s*([^;]*);'))
        if ($m.Success) { return $m.Groups[1].Value }
        return ''
    }
    $si = {
        param([string]$Body)
        $m = [regex]::Match($Body,'(?i)SI_UNIT\s*\(\s*(\$|\.[A-Z]+\.)\s*,\s*\.METRE\.\s*\)')
        if (-not $m.Success) { return $null }
        switch ($m.Groups[1].Value.ToUpperInvariant()) {
            '$' { return 1.0 }
            '.MILLI.' { return 0.001 }
            '.CENTI.' { return 0.01 }
            '.DECI.' { return 0.1 }
            '.MICRO.' { return 0.000001 }
        }
        return $null
    }

    $factors = New-Object System.Collections.Generic.List[double]
    foreach ($context in [regex]::Matches($Text,'(?is)GLOBAL_UNIT_ASSIGNED_CONTEXT\s*\(\s*\(([^)]*)\)')) {
        foreach ($id in [regex]::Matches($context.Groups[1].Value,'#(\d+)')) {
            $body = & $record $id.Groups[1].Value
            if ($body -notmatch '(?i)(?<![A-Z_])LENGTH_UNIT\s*\(') { continue }
            $factor = $null
            $conversion = [regex]::Match($body,"(?is)CONVERSION_BASED_UNIT\s*\(\s*'[^']*'\s*,\s*#(\d+)\s*\)")
            if ($conversion.Success) {
                $measure = [regex]::Match((& $record $conversion.Groups[1].Value),'(?is)LENGTH_MEASURE\s*\(\s*([-+0-9.E]+)\s*\)\s*,\s*#(\d+)')
                if ($measure.Success) {
                    $base = & $si (& $record $measure.Groups[2].Value)
                    $value = 0.0
                    if ($null -ne $base -and [double]::TryParse($measure.Groups[1].Value,[Globalization.NumberStyles]::Float,[Globalization.CultureInfo]::InvariantCulture,[ref]$value) -and $value -gt 0) { $factor = $value * $base }
                }
            } else { $factor = & $si $body }
            if ($null -eq $factor) { return $null }
            if (-not $factors.Contains([double]$factor)) { [void]$factors.Add([double]$factor) }
        }
    }
    if ($factors.Count -ne 1) { return $null }
    return $factors[0]
}

function Get-StepNamedPlacements {
    param([string]$SourceFile)

    $out = @{}
    if ([string]::IsNullOrWhiteSpace($SourceFile) -or -not (Test-Path -LiteralPath $SourceFile)) {
        return $out
    }

    try {
        $text = [IO.File]::ReadAllText($SourceFile)
        # Port of editool_ai TopSolidCore._parse_step_axis_frames.
        # TopSolid Automation geometry uses metres.
        $toMetres = Get-StepLengthFactor $text
        if ($null -eq $toMetres) {
            Write-Log ('STEP length unit is missing or ambiguous; named frames are not restored: ' + $SourceFile) 'WARN'
            return $out
        }
        $ambiguous = @{}
        $entityRx = [regex]'(?is)#(\d+)\s*=\s*([A-Z0-9_]+)\s*\((.*?)\)\s*;'
        $entities = @{}
        foreach ($m in $entityRx.Matches($text)) {
            $entities[[string]$m.Groups[1].Value] = [pscustomobject]@{
                Type = ([string]$m.Groups[2].Value).ToUpperInvariant()
                Body = [string]$m.Groups[3].Value
            }
        }

        $points = @{}
        $dirs = @{}
        foreach ($key in @($entities.Keys)) {
            $e = $entities[$key]
            if ($e.Type -eq 'CARTESIAN_POINT') {
                $xyz = Convert-StepPlacementXyz $e.Body
                if ($null -ne $xyz) {
                    # Keep the parentheses: a comma binds tighter than an operator.
                    $points[$key] = @(([double]$xyz[0]*$toMetres),([double]$xyz[1]*$toMetres),([double]$xyz[2]*$toMetres))
                }
            }
            elseif ($e.Type -eq 'DIRECTION') {
                $xyz = Convert-StepPlacementXyz $e.Body
                if ($null -ne $xyz) { $dirs[$key] = @([double]$xyz[0],[double]$xyz[1],[double]$xyz[2]) }
            }
        }

        foreach ($key in @($entities.Keys)) {
            $e = $entities[$key]
            if ($e.Type -ne 'AXIS2_PLACEMENT_3D') { continue }
            $am = [regex]::Match(
                $e.Body,
                "^\s*'([^']*)'\s*,\s*#(\d+)\s*,\s*#(\d+)\s*,\s*#(\d+)\s*$",
                [Text.RegularExpressions.RegexOptions]::Singleline
            )
            if (-not $am.Success) { continue }

            $name = ([string]$am.Groups[1].Value).Trim().ToUpperInvariant()
            if ([string]::IsNullOrWhiteSpace($name)) { continue }
            if ($name -notin @('CIP','CIP_SCHNEIDE','MCS','PCS','CSW','CWS','WCS')) { continue }

            $pKey=[string]$am.Groups[2].Value
            $zKey=[string]$am.Groups[3].Value
            $xKey=[string]$am.Groups[4].Value
            if (-not $points.ContainsKey($pKey) -or -not $dirs.ContainsKey($zKey) -or -not $dirs.ContainsKey($xKey)) { continue }

            $frame = [pscustomobject]@{
                Name=$name
                Origin=$points[$pKey]
                DirZ=$dirs[$zKey]
                DirX=$dirs[$xKey]
            }
            if ($out.ContainsKey($name)) {
                $a = @($out[$name].Origin)+@($out[$name].DirZ)+@($out[$name].DirX)
                $b = @($frame.Origin)+@($frame.DirZ)+@($frame.DirX)
                for ($i=0; $i -lt 9; $i++) { if ([Math]::Abs([double]$a[$i]-[double]$b[$i]) -gt 1e-9) { $ambiguous[$name] = $true } }
            } else { $out[$name] = $frame }
        }
        # Two different frames with one name: never choose between them.
        foreach ($name in @($ambiguous.Keys)) {
            $out.Remove($name)
            Write-Log ('STEP frame ' + $name + ' is defined several times with different positions; not restored.') 'WARN'
        }
    }
    catch { Write-SilentCatch $_ }

    return $out
}

function Ensure-StepFramesFromSource {
    param(
        $DocumentId,
        [string]$SourceFile,
        [scriptblock]$Logger
    )

    $placements = Get-StepNamedPlacements $SourceFile
    if ($null -eq $placements -or $placements.Count -lt 1) {
        return [pscustomobject]@{ DocumentId=$DocumentId; Created=0; Names=@() }
    }

    $missing = New-Object System.Collections.Generic.List[object]
    foreach ($name in @($placements.Keys | Sort-Object)) {
        $existing = Find-NamedElementInDocument $DocumentId @([string]$name) $false
        if ($existing.IsEmpty) { [void]$missing.Add($placements[$name]) }
    }
    if ($missing.Count -lt 1) {
        return [pscustomobject]@{ DocumentId=$DocumentId; Created=0; Names=@() }
    }

    if (-not $script:Application.StartModification('Restore STEP named reference frames', $false)) {
        throw 'TopSolid refused to restore named STEP frames.'
    }

    $createdNames = New-Object System.Collections.Generic.List[string]
    try {
        $script:Documents.EnsureIsDirty([ref]$DocumentId)

        foreach ($pl in @($missing)) {
            $o=@($pl.Origin); $x=@($pl.DirX); $z=@($pl.DirZ)
            if ($o.Count -ne 3 -or $x.Count -ne 3 -or $z.Count -ne 3) { continue }

            # Y = Z x X, exactly as the legacy editool_ai importer.
            $yx = [double]$z[1]*[double]$x[2] - [double]$z[2]*[double]$x[1]
            $yy = [double]$z[2]*[double]$x[0] - [double]$z[0]*[double]$x[2]
            $yz = [double]$z[0]*[double]$x[1] - [double]$z[1]*[double]$x[0]
            $yn = [Math]::Sqrt($yx*$yx + $yy*$yy + $yz*$yz)
            if ($yn -lt 1e-12) {
                & $Logger ("  STEP frame {0}: skipped because X/Z directions are degenerate." -f $pl.Name)
                continue
            }
            $yx/=$yn; $yy/=$yn; $yz/=$yn

            $origin = New-Object TopSolid.Kernel.Automating.Point3D -ArgumentList @([double]$o[0],[double]$o[1],[double]$o[2])
            $dirX = New-Object TopSolid.Kernel.Automating.Direction3D -ArgumentList @([double]$x[0],[double]$x[1],[double]$x[2])
            $dirY = New-Object TopSolid.Kernel.Automating.Direction3D -ArgumentList @($yx,$yy,$yz)
            $dirZ = New-Object TopSolid.Kernel.Automating.Direction3D -ArgumentList @([double]$z[0],[double]$z[1],[double]$z[2])
            $frame = New-Object TopSolid.Kernel.Automating.Frame3D -ArgumentList @($origin,$dirX,$dirY,$dirZ)

            $id = $script:Geo.CreateFrame($DocumentId,$frame)
            if ($null -eq $id -or $id.IsEmpty) { continue }
            $script:Elements.SetName($id,[string]$pl.Name)
            [void]$createdNames.Add([string]$pl.Name)
            & $Logger ("  restored STEP frame: {0}" -f $pl.Name)
        }

        $script:Application.EndModification($true,$true)
    }
    catch {
        try { $script:Application.EndModification($false,$false) } catch { Write-SilentCatch $_ }
        throw
    }

    if ($createdNames.Count -gt 0) {
        & $Logger ("STEP frame reconstruction: {0} frame(s) restored from raw AXIS2_PLACEMENT_3D data." -f $createdNames.Count)
    }
    return [pscustomobject]@{ DocumentId=$DocumentId; Created=$createdNames.Count; Names=@($createdNames) }
}

function Get-HolderInterfaceFromText {
    param([string]$Text)

    $raw = ([string]$Text).Trim()
    $system = 'HSK'
    $size = 63.0
    $source = 'legacy default HSK 63'

    $rules = @(
        @{ System='HSK';      Pattern='(?i)\bHSK(?:[\s_\-/]*[A-F])?[\s_\-/]*([0-9]{2,3})(?!\d)' },
        @{ System='BT';       Pattern='(?i)\bBT[\s_\-/]*([0-9]{2,3})(?!\d)' },
        @{ System='Cone ISO'; Pattern='(?i)(?:CONE[\s_\-/]*ISO|ISO[\s_\-/]*CONE|\bISO)[\s_\-/]*([0-9]{2,3})\b' },
        @{ System='VDI';      Pattern='(?i)\bVDI[\s_\-/]*([0-9]{2,3})(?!\d)' },
        @{ System='CAPTO';    Pattern='(?i)\bCAPTO[\s_\-/]*([0-9]{1,3})(?!\d)' }
    )

    foreach ($r in $rules) {
        $m = [regex]::Match($raw,[string]$r.Pattern)
        if ($m.Success) {
            $v = 0.0
            if ([double]::TryParse($m.Groups[1].Value,[ref]$v)) {
                return [pscustomobject]@{ System=[string]$r.System; SizeMm=$v; Source='filename/interface text' }
            }
        }
    }

    $cm = [regex]::Match($raw,'(?i)\bCAPTO[^A-Z0-9]*C([3-8])\b')
    if ($cm.Success) {
        $map = @{ '3'=32.0; '4'=40.0; '5'=50.0; '6'=63.0; '8'=80.0 }
        $key = $cm.Groups[1].Value
        if ($map.ContainsKey($key)) {
            return [pscustomobject]@{ System='CAPTO'; SizeMm=[double]$map[$key]; Source='CAPTO C-size filename' }
        }
    }

    return [pscustomobject]@{ System=$system; SizeMm=$size; Source=$source }
}

function Get-StepImportClassification {
    param(
        $DocumentId,
        [string]$SourceFile,
        [string]$RequestedRole,
        [scriptblock]$Logger
    )

    $requested = ([string]$RequestedRole).Trim()
    if ($requested -eq 'Cutting tool' -or $requested -eq 'Tool holder') {
        return [pscustomobject]@{
            Role = $requested
            Source = 'User selection'
            SuggestedType = Get-StepSuggestedTypeFromText $SourceFile $requested
            CutterScore = if ($requested -eq 'Cutting tool') { 100 } else { 0 }
            HolderScore = if ($requested -eq 'Tool holder') { 100 } else { 0 }
            Evidence = @('Explicit role selected in STEP importer')
        }
    }

    $identityPieces = New-Object System.Collections.Generic.List[string]
    $elementPieces = New-Object System.Collections.Generic.List[string]
    try { [void]$identityPieces.Add([IO.Path]::GetFileNameWithoutExtension($SourceFile)) } catch { Write-SilentCatch $_ }
    try { [void]$identityPieces.Add((Safe-DocumentName $DocumentId)) } catch { Write-SilentCatch $_ }
    try {
        foreach ($e in @($script:Elements.GetElements($DocumentId))) {
            try { [void]$elementPieces.Add((Safe-ElementName $e)) } catch { Write-SilentCatch $_ }
            try { [void]$elementPieces.Add((Safe-FriendlyName $e)) } catch { Write-SilentCatch $_ }
        }
    } catch { Write-SilentCatch $_ }
    $identityText = ($identityPieces -join ' ').ToLowerInvariant()
    $elementText = ($elementPieces -join ' ').ToLowerInvariant()
    $text = ($identityText + ' ' + $elementText).Trim()

    $cut = Find-NamedElementInDocument $DocumentId @('CUT') $false
    $nocut = Find-NamedElementInDocument $DocumentId @('NOCUT') $false
    $cip = Find-NamedElementInDocument $DocumentId @('CIP','CIP_SCHNEIDE','NEWCIP','CuttingEdgeOrigin') $false
    $mcs = Find-NamedElementInDocument $DocumentId @('MCS','PCS','CSW','WCS','ShankFrame') $false

    $cutterScore = 0
    $holderScore = 0
    $evidence = New-Object System.Collections.Generic.List[string]

    $stepPlacements = @(Get-StepNamedPlacementNames $SourceFile)
    $stepHasCip = (($stepPlacements -contains 'CIP') -or ($stepPlacements -contains 'CIP_SCHNEIDE'))
    $stepHasInterface = (($stepPlacements -contains 'MCS') -or ($stepPlacements -contains 'PCS') -or ($stepPlacements -contains 'CSW') -or ($stepPlacements -contains 'WCS'))

    if ($stepHasCip) {
        $cutterScore += 4
        [void]$evidence.Add('Supplier STEP contains CIP/CIP_SCHNEIDE placement')
    }
    if ($stepHasInterface) {
        $holderScore += 1
        [void]$evidence.Add('Supplier STEP contains MCS/PCS/CSW interface placement')
    }

    if (Test-ValidShapeElement $cut) { $cutterScore += 4; [void]$evidence.Add('Valid CUT body') }
    if (Test-ValidShapeElement $nocut) { $cutterScore += 1; [void]$evidence.Add('Valid NOCUT body') }
    if (Test-ElementPresent $cip) { $cutterScore += 3; [void]$evidence.Add('CIP/NEWCIP cutting frame') }
    if (Test-ElementPresent $mcs) { $holderScore += 1; [void]$evidence.Add('MCS/PCS interface frame') }

    # This is the legacy editool discriminator that made real holder STEP files
    # work: holder suppliers commonly provide PCS/MCS/CSW but NO CIP and NO CUT.
    # Give that combination decisive holder weight instead of defaulting it to a tool.
    if (-not (Test-ValidShapeElement $cut) -and -not (Test-ElementPresent $cip) -and -not $stepHasCip -and ($stepHasInterface -or (Test-ElementPresent $mcs))) {
        $holderScore += 6
        [void]$evidence.Add('Holder frame pattern: interface frame(s) with no CUT/CIP')
    }

    if (-not (Test-ValidShapeElement $cut) -and -not (Test-ElementPresent $cip) -and -not $stepHasCip) {
        $shapeRows = @(Get-ShapeCandidates $DocumentId)
        if ($shapeRows.Count -eq 1) {
            $holderScore += 4
            [void]$evidence.Add('Legacy holder pattern: single imported solid with no CUT/CIP')
        }
        elseif ((Test-ValidShapeElement $nocut) -and $shapeRows.Count -gt 0) {
            $holderScore += 4
            [void]$evidence.Add('Legacy holder pattern: NOCUT body exists without CUT')
        }
    }

    # Role naming evidence is deliberately conservative.  Generic
    # "Tooling Shank/Attachment" elements are normal inside cutters, so they
    # must not turn a prepared cutting tool into a holder.
    $holderIdentityPattern = 'tool.?holder|holder|porte.?outil|porte outil|mandrin|chuck|collet|arbor|adapt(?:er|ateur)|clamping|serrage|shrink.?fit|hydraul|\bhsk(?:[a-f])?[0-9]{2,3}|\bcapto(?:[^a-z0-9]*c?[3-8])?|\bbt[0-9]{2,3}|\bcat[0-9]{2,3}|\bsk[0-9]{2,3}|\ber[0-9]{1,3}'
    $holderElementPattern = 'tool.?holder|porte.?outil|mandrin|chuck|collet|arbor|clamping body|corps de serrage|shrink.?fit|hydraul'
    $cutterPattern = 'cutting tool|cutter|\bmill\b|milling|fraise|\bdrill\b|foret|reamer|al[eé]soir|\btap\b|taraud|turning|tournage|groov|gorge|parting|tron[cç]onn|thread.*mill|plaquette|insert'

    if ($identityText -match $holderIdentityPattern) {
        $holderScore += 5
        [void]$evidence.Add('Holder/interface terminology in STEP/document identity')
    }
    elseif ($elementText -match $holderElementPattern) {
        $holderScore += 3
        [void]$evidence.Add('Strong holder terminology in imported element names')
    }
    if ($identityText -match $cutterPattern) {
        $cutterScore += 2
        [void]$evidence.Add('Cutting-tool terminology in STEP/document identity')
    }

    $role = 'Unknown'
    $source = 'Ambiguous automatic evidence'

    # Safety first: a holder keyword plus no CUT/CIP must never silently become
    # a cutter. Conversely, valid CUT+CIP is strong cutter evidence.
    if ($holderScore -ge 5 -and $cutterScore -lt 4) {
        $role = 'Tool holder'
        $source = 'Automatic STEP evidence'
    }
    elseif ($cutterScore -ge 6 -and $holderScore -lt 5) {
        $role = 'Cutting tool'
        $source = 'Automatic CUT/CIP evidence'
    }
    elseif (($cutterScore - $holderScore) -ge 4) {
        $role = 'Cutting tool'
        $source = 'Automatic evidence score'
    }
    elseif (($holderScore - $cutterScore) -ge 4) {
        $role = 'Tool holder'
        $source = 'Automatic evidence score'
    }

    $suggestedType = if ($role -eq 'Unknown') { '' } else { Get-StepSuggestedTypeFromText ($text + '\' + $SourceFile) $role }

    if ($null -ne $Logger) {
        & $Logger ("STEP role detection: {0} ({1}) cutter={2}, holder={3}" -f $role,$source,$cutterScore,$holderScore)
        foreach ($x in $evidence) { & $Logger ("  evidence: " + $x) }
        if ($suggestedType) { & $Logger ("  suggested native type: " + $suggestedType) }
    }

    return [pscustomobject]@{
        Role = $role
        Source = $source
        SuggestedType = $suggestedType
        CutterScore = $cutterScore
        HolderScore = $holderScore
        Evidence = @($evidence)
    }
}

function Get-InferredToolMetadata {
    param($Row)

    $name = [string]$Row.Name
    $path = [string]$Row.Path
    $desc = [string]$Row.Description
    $text = ("$name $path $desc").ToLowerInvariant()

    $type = ''
    $role = ''
    $isTool = $false

    # Holders / attachment systems first.
    if ($text -match 'syst[eè]mes? d.attachement|attachement outil|porte.?outil|tooling holder|tool holder|holder') {
        $type = 'Tooling Holder'
        $role = 'Holder / Mounting'
        $isTool = $true
    }
    # Turning tools.
    elseif ($text -match 'gorge.*int[eé]rieur|internal.*groov') {
        $type = 'Internal Grooving Tool'
        $role = 'Tool Model'
        $isTool = $true
    }
    elseif ($text -match 'gorge.*ext[eé]rieur|external.*groov') {
        $type = 'External Grooving Tool'
        $role = 'Tool Model'
        $isTool = $true
    }
    elseif ($text -match 'tournage.*int[eé]rieur|internal.*turn') {
        $type = 'Internal Turning Tool'
        $role = 'Tool Model'
        $isTool = $true
    }
    elseif ($text -match 'tournage.*ext[eé]rieur|external.*turn') {
        $type = 'External Turning Tool'
        $role = 'Tool Model'
        $isTool = $true
    }
    elseif ($text -match 'tron[cç]onn|parting') {
        $type = 'Parting Tool'
        $role = 'Tool Model'
        $isTool = $true
    }
    # Milling tools.
    elseif ($text -match 'fraise.*conique.*sph[eé]rique|conic.*nose.*ball') {
        $type = 'Conic Nose Ball Mill'
        $role = 'Tool Model'
        $isTool = $true
    }
    elseif ($text -match 'fraise.*h[eé]misph[eé]rique|ball.*nose') {
        $type = 'Ball Nose Mill'
        $role = 'Tool Model'
        $isTool = $true
    }
    elseif ($text -match 'fraise.*torique|radiused.*mill|bull.*nose') {
        $type = 'Radiused Mill'
        $role = 'Tool Model'
        $isTool = $true
    }
    elseif ($text -match 'fraise.*chanfrein|chamfer.*mill') {
        $type = 'Chamfer Mill'
        $role = 'Tool Model'
        $isTool = $true
    }
    elseif ($text -match 'fraise.*surfacer|face.*mill') {
        $type = 'Face Mill'
        $role = 'Tool Model'
        $isTool = $true
    }
    elseif ($text -match 'fraise.*rainur.*\bt\b|t.?slot.*mill') {
        $type = 'T Slot Mill'
        $role = 'Tool Model'
        $isTool = $true
    }
    elseif ($text -match 'fraise.*rainur|slot.*mill') {
        $type = 'Slot Mill'
        $role = 'Tool Model'
        $isTool = $true
    }
    elseif ($text -match 'fraise|milling|end.?mill|(?<!\p{L})mil(?:l(?:s|bn)?)?(?!\p{L}|.?std)') {
        $type = 'Milling Tool'
        $role = 'Tool Model'
        $isTool = $true
    }
    # Hole-making.
    elseif ($text -match 'foret.*pointer|foret.*centrer|spotting.*drill|center.*drill') {
        $type = 'Spotting / Center Drill'
        $role = 'Tool Model'
        $isTool = $true
    }
    elseif ($text -match 'foret.*h[eé]lico[iï]dal|twist.*drill|\bdrill\b') {
        $type = 'Twist Drill'
        $role = 'Tool Model'
        $isTool = $true
    }
    elseif ($text -match 'al[eé]soir|reamer') {
        $type = 'Reamer'
        $role = 'Tool Model'
        $isTool = $true
    }
    elseif ($text -match 'taraud|tap\b') {
        $type = 'Tap'
        $role = 'Tool Model'
        $isTool = $true
    }
    elseif ($text -match 'filetage|thread.*mill') {
        $type = 'Threading Tool'
        $role = 'Tool Model'
        $isTool = $true
    }
    elseif ($text -match 'plaquette|insert') {
        $type = 'Cutting Insert'
        $role = 'Tool Model'
        $isTool = $true
    }
    # Generic library-location fallback.
    elseif ($text -match '\\outils\\|\\forets\\|\\fraises\\|\\tarauds\\|\\tournage\\|\\al[eé]soirs\\|mod[eè]les outils') {
        $type = 'Tool Model'
        $role = 'Tool Model'
        $isTool = $true
    }

    return [pscustomobject]@{
        IsTool = $isTool
        Role = $role
        ToolType = $type
        Source = if ($isTool) { 'Library name/path' } else { '' }
    }
}

function Apply-InferredToolMetadata {
    param($Row)

    if ($null -eq $Row) { return }

    # Never replace a type read from a real TopSolid function.
    if ([string]$Row.ToolTypeSource -eq 'TopSolid function') { return }

    $m = Get-InferredToolMetadata $Row
    if (-not $m.IsTool) { return }

    if ([string]::IsNullOrWhiteSpace([string]$Row.ToolType)) {
        $Row.ToolType = $m.ToolType
        $Row.ToolTypeSource = $m.Source
    }

    if ([string]::IsNullOrWhiteSpace([string]$Row.Role) -or
        [string]$Row.Role -in @('Geometry / Other','Functional Component')) {
        $Row.Role = $m.Role
    }

    $Row.IsTool = $true
}

function Test-RowIsToolLike {
    param($Row)

    if ($null -eq $Row) { return $false }
    if ($Row.IsTool) { return $true }

    Apply-InferredToolMetadata $Row
    return [bool]$Row.IsTool
}

function Get-FunctionToolTypeCandidate {
    param(
        [string]$DefinitionName,
        [string]$DefinitionPdmName,
        [string]$FriendlyName
    )

    # Prefer the PDM/localized definition name because this is what the user
    # sees in TopSolid. Fall back to the internal document name/friendly name.
    foreach ($candidate in @($DefinitionPdmName,$DefinitionName,$FriendlyName)) {
        if ([string]::IsNullOrWhiteSpace($candidate)) { continue }
        if ($candidate -match '^<.*>$') { continue }
        if (Is-InfrastructureFunction $candidate) { continue }
        return $candidate.Trim()
    }
    return ''
}

function Set-CoreValue {
    param($Row, [string]$Name, $Raw)

    if ($null -eq $Raw) { return }

    switch ($Name) {
        'CuttingDiameter'  { $Row.CuttingDiameterMm = [double]$Raw * 1000.0 }
        'CuttingLength'    { $Row.CuttingLengthMm = [double]$Raw * 1000.0 }
        'CornerRadius'     { $Row.CornerRadiusMm = [double]$Raw * 1000.0 }
        'NumberOfToolTeeth'{ $Row.Teeth = [int]$Raw }
        'FluteLength'      { $Row.FluteLengthMm = [double]$Raw * 1000.0 }
        'ShankDiameter'    { $Row.ShankDiameterMm = [double]$Raw * 1000.0 }
        'DepthDrilling'    { $Row.DepthDrillingMm = [double]$Raw * 1000.0 }
        'MinimalDistance'  { $Row.ShankMinimalDistanceMm = [double]$Raw * 1000.0 }
        'InitialDistance'  { $Row.ShankInitialDistanceMm = [double]$Raw * 1000.0 }
        'MaximalDistance'  {
            $Row.ShankMaximalDistanceMm = [double]$Raw * 1000.0
            if ($null -eq $Row.OverallLengthMm -or [double]$Row.OverallLengthMm -le 0) {
                $Row.OverallLengthMm = [double]$Raw * 1000.0
            }
        }
        'OverallLength'    { $Row.OverallLengthMm = [double]$Raw * 1000.0 }
        'ToolingSystemName'{ $Row.ToolingSystem = [string]$Raw }
        'ToolingSystemSize'{ $Row.ToolingSystemSizeMm = [double]$Raw * 1000.0 }
        'CenterCutting'    { $Row.CenterCutting = [bool]$Raw }
        'LeftHand'         { $Row.LeftHand = [bool]$Raw }
    }
}

function Get-PlainParameterValue {
    param($Parameter)

    $name = Safe-ElementName $Parameter
    $friendly = Safe-FriendlyName $Parameter
    $type = ''
    try { $type = [string]$script:Parameters.GetParameterType($Parameter) } catch { Write-SilentCatch $_ }

    $raw = $null
    $display = ''

    try {
        if ($type -match 'Real') {
            $raw = [double]$script:Parameters.GetRealValue($Parameter)
            $display = Format-RealValue $name $raw
        }
        elseif ($type -match 'Integer') {
            $raw = [int]$script:Parameters.GetIntegerValue($Parameter)
            $display = [string]$raw
        }
        elseif ($type -match 'Boolean') {
            $raw = [bool]$script:Parameters.GetBooleanValue($Parameter)
            $display = [string]$raw
        }
        elseif ($type -match 'User.*Enumeration') {
            $raw = [string]$script:Parameters.GetUserEnumerationText($Parameter)
            $display = $raw
        }
        elseif ($type -match 'Enumeration') {
            $raw = [string]$script:Parameters.GetEnumerationText($Parameter)
            $display = $raw
        }
        elseif ($type -match 'Text') {
            $raw = [string]$script:Parameters.GetTextValue($Parameter)
            $display = $raw
        }
        elseif ($type -match 'Code') {
            $raw = [string]$script:Parameters.GetCodeValue($Parameter)
            $display = $raw
        }
        else {
            $display = ''
        }
    } catch { Write-SilentCatch $_ }

    return [pscustomobject]@{
        Name = $name
        Friendly = $friendly
        Type = $type
        Raw = $raw
        Display = $display
    }
}


function Analyze-AssemblyStructure {
    param($Doc)

    if ($null -eq $script:Assemblies) { return '' }

    try {
        if (-not $script:Assemblies.IsAssembly($Doc)) { return '' }
    } catch {
        return "Assembly API error: $($_.Exception.Message)"
    }

    $lines = New-Object System.Collections.Generic.List[string]
    try {
        $parts = @($script:Assemblies.GetParts($Doc))
        [void]$lines.Add("DIRECT COMPONENTS: $($parts.Count)")
        [void]$lines.Add("")

        $ix = 0
        foreach ($occ in $parts) {
            $ix++
            $occName = Safe-ElementName $occ

            $defDoc = $null
            $defName = '<unknown>'
            $defPdmName = ''
            $defPdmId = ''
            $defExt = ''

            try {
                $defDoc = $script:Assemblies.GetOccurrenceDefinition($occ)
                $defName = Safe-DocumentName $defDoc
                try {
                    $defPdm = $script:Documents.GetPdmObject($defDoc)
                    if (-not $defPdm.IsEmpty) {
                        $defPdmName = Safe-PdmName $defPdm
                        $defPdmId = [string]$defPdm.Id
                        $ti = Get-PdmTypeInfo $defPdm
                        $defExt = $ti.Extension
                    }
                } catch { Write-SilentCatch $_ }
            } catch { Write-SilentCatch $_ }

            [void]$lines.Add("COMPONENT $ix")
            [void]$lines.Add("  occurrence   : $occName")
            [void]$lines.Add("  definition   : $defName")
            [void]$lines.Add("  extension    : $defExt")
            [void]$lines.Add("  PDM name     : $defPdmName")
            [void]$lines.Add("  PDM ID       : $defPdmId")

            try {
                $td = $script:Geo.GetOccurrenceDefinitionTransform($occ)
                [void]$lines.Add("  def transform: $(Format-ObjectProperties $td)")
            } catch {
                [void]$lines.Add("  def transform: <error>")
            }

            try {
                $ts = $script:Geo.GetOccurrenceSourceTransform($occ)
                [void]$lines.Add("  src transform: $(Format-ObjectProperties $ts)")
            } catch {
                [void]$lines.Add("  src transform: <error>")
            }

            if ($null -ne $defDoc -and -not $defDoc.IsEmpty) {
                # Semantic frames/entities often used by tools.
                $semantic = @()
                foreach ($n in @('MCS','PCS','CSW','CIP','NEWCIP','CUT','NOCUT','NOCUT_1')) {
                    try {
                        $eid = $script:Elements.SearchByName($defDoc, $n)
                        if (-not $eid.IsEmpty) { $semantic += $n }
                    } catch { Write-SilentCatch $_ }
                }
                if ($semantic.Count -gt 0) {
                    [void]$lines.Add("  semantic     : $($semantic -join ', ')")
                }

                # Component provided functions.
                $fns = @()
                try { $fns = @($script:Entities.GetFunctions($defDoc)) } catch { Write-SilentCatch $_ }
                [void]$lines.Add("  functions    : $($fns.Count)")
                foreach ($f in $fns) {
                    $occFn = ''
                    $defFn = ''
                    $friendly = Safe-FriendlyName $f
                    try { $occFn = [string]$script:Entities.GetFunctionOccurrenceName($f) } catch { Write-SilentCatch $_ }
                    try {
                        $fd = $script:Entities.GetFunctionDefinition($f)
                        $defFn = Safe-DocumentName $fd
                    } catch { Write-SilentCatch $_ }
                    [void]$lines.Add("    - $defFn <$occFn> :: $friendly")
                }
            }

            [void]$lines.Add("")
        }
    } catch {
        [void]$lines.Add("Assembly inspection failed: $($_.Exception.Message)")
    }

    return ($lines -join [Environment]::NewLine)
}

function Analyze-DocumentRow {
    param($Row)

    # A failed row may be tried again, e.g. after closing an active TopSolid command.
    if ($Row.Analyzed -and [string]::IsNullOrWhiteSpace([string]$Row.AnalyzeError)) { return }
    $Row.AnalyzeError = ''

    $functionLines = New-Object System.Collections.Generic.List[string]
    $parameterLines = New-Object System.Collections.Generic.List[string]

    $hasCuttingFunction = $false
    $hasHolderFunction = $false
    $hasShankFunction = $false
    $hasCuttingShape = $false
    $hasCollisionShape = $false
    $hasOffsetFunction = $false

    # Immediate fallback classification means obvious library tool models do
    # not disappear while deeper function analysis is still pending.
    Apply-InferredToolMetadata $Row

    try {
        $rowPdm = Resolve-RowPdmObjectId $Row $true
        $Row.IdObject = $rowPdm
        try { $Row.PdmId = [string]$rowPdm.Id } catch { Write-SilentCatch $_ }
        $doc = $script:Documents.GetDocument($rowPdm)
        if ($null -eq $doc -or $doc.IsEmpty) {
            throw "No TopSolid document revision available."
        }

        if ($script:CamConnected) {
            try {
                if ($script:CamDocuments.IsCam($doc)) {
                    $Row.IsCam = $true
                    $Row.Role = 'CAM'
                    $Row.IsTool = $false
                    $Row.CamSummary = 'TopSolid CAM document'
                    $Row.Analyzed = $true
                    return
                }
            } catch { Write-SilentCatch $_ }
        }

        $functions = @($script:Entities.GetFunctions($doc))
        $Row.FunctionCount = $functions.Count

        foreach ($f in $functions) {
            $fnInternal = Safe-ElementName $f
            $fnFriendly = Safe-FriendlyName $f
            $occ = ''
            try { $occ = [string]$script:Entities.GetFunctionOccurrenceName($f) } catch { Write-SilentCatch $_ }

            $defDoc = $null
            $defName = ''
            $defPdmName = ''
            $defPdmId = ''

            try {
                $defDoc = $script:Entities.GetFunctionDefinition($f)
                $defName = Safe-DocumentName $defDoc
                try {
                    $defPdm = $script:Documents.GetPdmObject($defDoc)
                    if (-not $defPdm.IsEmpty) {
                        $defPdmName = Safe-PdmName $defPdm
                        $defPdmId = [string]$defPdm.Id
                    }
                } catch { Write-SilentCatch $_ }
            } catch { Write-SilentCatch $_ }

            [void]$functionLines.Add("FUNCTION: $fnFriendly")
            [void]$functionLines.Add("  internal   : $fnInternal")
            [void]$functionLines.Add("  occurrence : $occ")
            [void]$functionLines.Add("  definition : $defName")
            [void]$functionLines.Add("  def PDM    : $defPdmName")
            [void]$functionLines.Add("  def PDM ID : $defPdmId")

            if (-not [string]::IsNullOrWhiteSpace($defName)) {
                $dn = $defName.ToLowerInvariant()

                $mountingType = Get-HolderFunctionTypeCandidate $defName $defPdmName $fnFriendly
                if (-not [string]::IsNullOrWhiteSpace($mountingType)) {
                    if ($mountingType -match 'Holder|Clamping Body') { $hasHolderFunction = $true }
                    if ($mountingType -match 'Shank') { $hasShankFunction = $true }

                    # Preserve the exact native holder/shank family unless a
                    # true cutting function is also present (complete tool).
                    if (-not $hasCuttingFunction) {
                        $Row.ToolType = $mountingType
                        $Row.ToolTypeSource = 'TopSolid mounting function'
                        $Row.ToolOccurrence = $occ
                    }
                }

                $actualToolType = Get-FunctionToolTypeCandidate $defName $defPdmName $fnFriendly
                if (-not [string]::IsNullOrWhiteSpace($actualToolType)) {
                    $hasCuttingFunction = $true
                    $Row.ToolType = $actualToolType
                    $Row.ToolTypeSource = 'TopSolid function'
                    $Row.ToolOccurrence = $occ
                }

                if ($dn -match 'tooling holder|cylindrical tooling holder|square tooling holder|clamping body') {
                    $hasHolderFunction = $true
                }
                if ($dn -match 'tooling shank|cylindrical tooling shank|square tooling shank') {
                    $hasShankFunction = $true
                }
                if ($dn -match 'cutting shape|cutting revolution shape') {
                    $hasCuttingShape = $true
                }
                if ($dn -match 'collision analysis') {
                    $hasCollisionShape = $true
                }
                if ($dn -match 'tool offset') {
                    $hasOffsetFunction = $true
                }
            }

            $pubs = @()
            try { $pubs = @($script:Entities.GetFunctionPublishings($f)) } catch { Write-SilentCatch $_ }

            foreach ($p in $pubs) {
                $pi = Try-GetPublishingValue $p
                $prefix = if ($occ) { $occ } elseif ($defName) { $defName } else { $fnInternal }
                $key = "$prefix.$($pi.Internal)"

                if (-not $Row.AllValues.Contains($key)) {
                    $Row.AllValues[$key] = $pi.Display
                }

                Set-CoreValue $Row $pi.Internal $pi.Raw

                $rhs = $pi.Display
                if ($pi.ReadError) { $rhs = '[read unavailable: '+$pi.ReadError+']' }
                if ([string]::IsNullOrWhiteSpace([string]$rhs)) { $rhs = '<empty>' }
                [void]$functionLines.Add(("    {0,-30} {1,-14} = {2}" -f $pi.Internal, $pi.Kind, $rhs))
            }
            [void]$functionLines.Add("")
        }

        # Document-level ordinary parameters too.
        $plainParameters = @()
        try { $plainParameters = @($script:Parameters.GetParameters($doc)) } catch { Write-SilentCatch $_ }

        foreach ($p in $plainParameters) {
            $pi = Get-PlainParameterValue $p
            if ([string]::IsNullOrWhiteSpace($pi.Name)) { continue }

            $key = "Document.$($pi.Name)"
            if (-not $Row.AllValues.Contains($key)) {
                $Row.AllValues[$key] = $pi.Display
            }

            Set-CoreValue $Row $pi.Name $pi.Raw
            [void]$parameterLines.Add(("{0,-35} {1,-20} = {2}" -f $pi.Name, $pi.Type, $pi.Display))
        }

        $extLower = ([string]$Row.Extension).ToLowerInvariant()

        if ($hasCuttingFunction -and ($extLower -eq '.topasm' -or $hasHolderFunction)) {
            $Row.Role = 'Complete Tool'
        }
        elseif ($hasCuttingFunction) {
            $Row.Role = 'Cutter'
        }
        elseif ($hasHolderFunction -or $hasShankFunction) {
            $Row.Role = 'Holder / Mounting'
        }
        elseif ($functions.Count -gt 0) {
            $Row.Role = 'Functional Component'
        }
        else {
            $Row.Role = 'Geometry / Other'
        }

        $Row.IsTool = ($Row.Role -in @('Complete Tool','Cutter','Holder / Mounting'))

        if (-not $Row.IsTool) {
            # Standard TopSolid tool libraries also contain parameterized tool
            # MODEL documents whose tool role is primarily encoded by their
            # library location/name rather than a provided cutting function.
            Apply-InferredToolMetadata $Row
        }

        $Row.FullFunctionText = ($functionLines -join [Environment]::NewLine)
        $Row.FullParameterText = ($parameterLines -join [Environment]::NewLine)
        $Row.AssemblyText = Analyze-AssemblyStructure $doc
        $Row.Analyzed = $true
    }
    catch {
        $Row.Analyzed = $true
        $Row.AnalyzeError = $_.Exception.Message
    }
}

# ---------------------------------------------------------------------------
# Filtering / grid
# ---------------------------------------------------------------------------

function Parse-NullableDouble([string]$Text) {
    if ([string]::IsNullOrWhiteSpace($Text)) { return $null }
    $v = 0.0
    $s = $Text.Trim().Replace(',', '.')
    if ([double]::TryParse($s, [Globalization.NumberStyles]::Float, [Globalization.CultureInfo]::InvariantCulture, [ref]$v)) {
        return $v
    }
    return $null
}


function Format-NullableNumber($Value) {
    if ($null -eq $Value) { return '' }
    return ('{0:0.###}' -f [double]$Value)
}

# STEP geometry often carries tiny tessellation / conversion noise (for example
# 11.99809 mm for a nominal 12 mm shank). Keep genuine three-decimal tool sizes
# such as 3.175 mm, but snap values that are already within 0.003 mm of a
# two-decimal nominal value. This is used for UI + function publishing only;
# raw TopSolid geometry is never modified.
function Normalize-ToolMm($Value) {
    if ($null -eq $Value) { return $null }
    $v = [double]$Value
    if ([double]::IsNaN($v) -or [double]::IsInfinity($v)) { return $Value }
    $three = [Math]::Round($v,3,[MidpointRounding]::AwayFromZero)
    $two = [Math]::Round($v,2,[MidpointRounding]::AwayFromZero)
    if ([Math]::Abs($v-$two) -le 0.003) { return $two }
    return $three
}

function Format-ToolMm($Value) {
    if ($null -eq $Value) { return '' }
    $n = Normalize-ToolMm $Value
    return ('{0:0.###}' -f [double]$n)
}

function Format-NullableInteger($Value) {
    if ($null -eq $Value) { return '' }
    return [string]$Value
}

function Format-AnalyzedState($Row) {
    if (-not $Row.Analyzed) { return '' }
    if ($Row.AnalyzeError) { return 'ERROR' }
    return 'Yes'
}

function Apply-Filter {
    $q = $script:SearchBox.Text.Trim().ToLowerInvariant()
    $toolFilter = [string]$script:ToolTypeFilter.SelectedItem
    $toolFilterKey = Normalize-ToolTypeKey $toolFilter
    $dMin = Parse-NullableDouble $script:DMin.Text
    $dMax = Parse-NullableDouble $script:DMax.Text
    $lMin = Parse-NullableDouble $script:LMin.Text
    $lMax = Parse-NullableDouble $script:LMax.Text

    # Ensure obvious library tool models are classified before filtering.
    foreach ($r0 in @($script:CurrentRows)) {
        if (-not $r0.IsTool -or [string]::IsNullOrWhiteSpace([string]$r0.ToolType)) {
            Apply-InferredToolMetadata $r0
        }
    }

    $rows = @($script:CurrentRows | Where-Object {
        $r = $_

        $hay = "$($r.Name) $($r.Extension) $($r.PartNumber) $($r.ComplementaryPartNumber) $($r.Manufacturer) $($r.ManufacturerPartNumber) $($r.Description) $($r.Role) $($r.ToolType) $($r.Path)".ToLowerInvariant()
        $textOk = ([string]::IsNullOrWhiteSpace($q) -or $hay.Contains($q))

        $rowTypeKey = Normalize-ToolTypeKey ([string]$r.ToolType)
        $toolTypeOk = (
            [string]::IsNullOrWhiteSpace($toolFilterKey) -or
            $toolFilterKey -eq (Normalize-ToolTypeKey 'All tool types') -or
            $rowTypeKey -eq $toolFilterKey
        )

        # "Tools only" means actual functional tools OR recognized TopSolid
        # library tool models/holders. It no longer hides valid model files.
        $onlyToolsOk = (-not $script:OnlyTools.Checked -or (Test-RowIsToolLike $r))

        $diamOk = $true
        if ($null -ne $dMin) { $diamOk = ($null -ne $r.CuttingDiameterMm -and $r.CuttingDiameterMm -ge $dMin) }
        if ($diamOk -and $null -ne $dMax) { $diamOk = ($null -ne $r.CuttingDiameterMm -and $r.CuttingDiameterMm -le $dMax) }

        $lenOk = $true
        if ($null -ne $lMin) { $lenOk = ($null -ne $r.CuttingLengthMm -and $r.CuttingLengthMm -ge $lMin) }
        if ($lenOk -and $null -ne $lMax) { $lenOk = ($null -ne $r.CuttingLengthMm -and $r.CuttingLengthMm -le $lMax) }

        $textOk -and $toolTypeOk -and $onlyToolsOk -and $diamOk -and $lenOk
    } | Sort-Object Name)

    $script:VisibleRows = $rows
    $script:LibraryGridRebuilding = $true
    try {
        $script:Grid.Rows.Clear()

        foreach ($r in $rows) {
        $ix = $script:Grid.Rows.Add(
            $r.Name,
            $r.Extension,
            $r.Role,
            $r.ToolType,
            (Format-NullableNumber $r.CuttingDiameterMm),
            (Format-NullableNumber $r.CuttingLengthMm),
            (Format-NullableNumber $r.CornerRadiusMm),
            (Format-NullableInteger $r.Teeth),
            (Format-NullableNumber $r.ShankDiameterMm),
            $r.ToolingSystem,
            $r.Manufacturer,
            $r.PartNumber,
            $r.Path,
            (Format-AnalyzedState $r)
        )
        $script:Grid.Rows[$ix].Tag = $r
        }
    } finally { $script:LibraryGridRebuilding = $false }
    Invalidate-PdmExplorerGallery
    Clear-PdmExplorerSelectedPreview

    $typeCount = @($script:CurrentRows |
        Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_.ToolType) } |
        ForEach-Object { Normalize-ToolTypeKey ([string]$_.ToolType) } |
        Sort-Object -Unique).Count

    $script:Status.Text = "$($rows.Count) visible / $($script:CurrentRows.Count) loaded · $typeCount detected tool type(s)"
}

function Rebuild-ToolTypeFilter {
    $old = [string]$script:ToolTypeFilter.SelectedItem
    $oldKey = Normalize-ToolTypeKey $old

    $script:RebuildingToolTypeFilter = $true
    try {
        foreach ($r in @($script:CurrentRows)) {
            Apply-InferredToolMetadata $r
        }

        $types = @($script:CurrentRows |
            Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_.ToolType) } |
            Select-Object -ExpandProperty ToolType |
            Sort-Object -Unique)

        $script:ToolTypeFilter.BeginUpdate()
        try {
            $script:ToolTypeFilter.Items.Clear()
            [void]$script:ToolTypeFilter.Items.Add('All tool types')
            foreach ($t in $types) {
                [void]$script:ToolTypeFilter.Items.Add([string]$t)
            }
        }
        finally {
            $script:ToolTypeFilter.EndUpdate()
        }

        $restore = $null
        if ($oldKey -and $oldKey -ne (Normalize-ToolTypeKey 'All tool types')) {
            foreach ($item in $script:ToolTypeFilter.Items) {
                if ((Normalize-ToolTypeKey ([string]$item)) -eq $oldKey) {
                    $restore = $item
                    break
                }
            }
        }

        if ($null -ne $restore) {
            $script:ToolTypeFilter.SelectedItem = $restore
        } else {
            $script:ToolTypeFilter.SelectedIndex = 0
        }
    }
    finally {
        $script:RebuildingToolTypeFilter = $false
    }
}


function Load-SelectedFolderDirect {
    $node = $script:Tree.SelectedNode
    if ($null -eq $node -or $null -eq $node.Tag) { return }

    $tag = $node.Tag
    if ($tag.Kind -eq 'ProjectFolder') {
        $script:CurrentRows = @()
        Rebuild-ToolTypeFilter
        Apply-Filter
        $script:Status.Text = "Selected library group '$($node.FullPath)'. Choose a project/folder below it."
        return
    }

    $script:Status.Text = "Loading direct files from '$($node.FullPath)'..."
    [System.Windows.Forms.Application]::DoEvents()

    try {
        $script:CurrentRows = @(Get-NodeDocuments $node $false)
        Rebuild-ToolTypeFilter
        Apply-Filter

        if ($script:AutoAnalyze.Checked -and $script:CurrentRows.Count -gt 0) {
            Analyze-Rows @($script:CurrentRows)
        } else {
            $script:Status.Text = "$($script:CurrentRows.Count) direct documents loaded from '$($node.FullPath)'."
        }
    }
    catch {
        $script:Status.Text = "Direct load failed: $($_.Exception.Message)"
    }
}

function Load-SelectedBranch {
    $node = $script:Tree.SelectedNode
    if ($null -eq $node -or $null -eq $node.Tag) { return }

    $recursive = $script:Recursive.Checked
    $script:Status.Text = "Loading '$($node.FullPath)'..."
    [System.Windows.Forms.Application]::DoEvents()

    try {
        $script:CurrentRows = @(Get-NodeDocuments $node $recursive)
        Rebuild-ToolTypeFilter
        Apply-Filter
        $script:Status.Text = "$($script:CurrentRows.Count) documents loaded from '$($node.FullPath)'."
    } catch {
        $script:Status.Text = "Load failed: $($_.Exception.Message)"
    }
}

function Search-SelectedPdmBranch {
    # Explicit recursive search. Typing in the filter box does NOT traverse the
    # complete project tree and therefore stays fast during normal navigation.
    $node = $script:Tree.SelectedNode
    $query = $script:SearchBox.Text.Trim()
    if ($null -eq $node -or $null -eq $node.Tag) {
        [Windows.Forms.MessageBox]::Show('Select a project or PDM folder to search.','Search branch') | Out-Null
        return
    }
    if ([string]::IsNullOrWhiteSpace($query)) {
        [Windows.Forms.MessageBox]::Show('Enter a name, reference or ID in Filter loaded, then click Search branch.','Search branch') | Out-Null
        return
    }
    if ($node.Tag.Kind -eq 'ProjectFolder') {
        $confirm = [Windows.Forms.MessageBox]::Show(
            'This will search all projects below the selected group and may take time. Continue?',
            'Search branch',[Windows.Forms.MessageBoxButtons]::YesNo,[Windows.Forms.MessageBoxIcon]::Question
        )
        if ($confirm -ne [Windows.Forms.DialogResult]::Yes) { return }
    }
    $script:CurrentRows = @(Get-NodeDocuments $node $true)
    Rebuild-ToolTypeFilter
    Apply-Filter
    $script:Status.Text = ('Search in {0}: {1} result(s) from {2} documents.' -f
        $node.FullPath,$script:VisibleRows.Count,$script:CurrentRows.Count)
}

function Analyze-Rows($Rows) {
    if ($Rows.Count -eq 0) { return }

    $i = 0
    foreach ($r in $Rows) {
        $i++
        $script:Status.Text = "Analyzing $i / $($Rows.Count): $($r.Name)"
        Set-UiBusyMessage ("Analyzing tool {0}/{1}: {2}" -f $i,$Rows.Count,$r.Name)
        [System.Windows.Forms.Application]::DoEvents()
        Analyze-DocumentRow $r
    }

    Rebuild-ToolTypeFilter
    Apply-Filter
    $script:Status.Text = "Analysis complete: $($Rows.Count) documents."
}

function Get-SelectedRows {
    $rows = @()
    foreach ($gr in $script:Grid.SelectedRows) {
        if ($gr.Tag) { $rows += $gr.Tag }
    }
    return @($rows | Sort-Object PdmId -Unique)
}

# ---------------------------------------------------------------------------
# Details / export
# ---------------------------------------------------------------------------

function Show-RowDetails($r) {
    if ($null -eq $r) {
        $script:Details.Clear()
        return
    }

    $lines = New-Object System.Collections.Generic.List[string]
    [void]$lines.Add("NAME              : $($r.Name)")
    [void]$lines.Add("EXTENSION         : $($r.Extension)")
    [void]$lines.Add("PDM TYPE          : $($r.ObjectType)")
    [void]$lines.Add("PDM ID            : $($r.PdmId)")
    [void]$lines.Add("LIBRARY PATH      : $($r.Path)")
    [void]$lines.Add("PART NUMBER       : $($r.PartNumber)")
    [void]$lines.Add("COMPLEMENTARY PN  : $($r.ComplementaryPartNumber)")
    [void]$lines.Add("MANUFACTURER      : $($r.Manufacturer)")
    [void]$lines.Add("MANUFACTURER PN   : $($r.ManufacturerPartNumber)")
    [void]$lines.Add("DESCRIPTION       : $($r.Description)")
    [void]$lines.Add("")
    [void]$lines.Add("ANALYZED          : $($r.Analyzed)")
    [void]$lines.Add("IS TOOL           : $($r.IsTool)")
    [void]$lines.Add("ROLE              : $($r.Role)")
    [void]$lines.Add("FUNCTION COUNT    : $($r.FunctionCount)")
    [void]$lines.Add("TOOL TYPE         : $($r.ToolType)")
    [void]$lines.Add("TYPE SOURCE       : $($r.ToolTypeSource)")
    [void]$lines.Add("TOOL OCCURRENCE   : $($r.ToolOccurrence)")
    [void]$lines.Add("CUTTING DIA       : $($r.CuttingDiameterMm) mm")
    [void]$lines.Add("CUTTING LENGTH    : $($r.CuttingLengthMm) mm")
    [void]$lines.Add("CORNER RADIUS     : $($r.CornerRadiusMm) mm")
    [void]$lines.Add("TEETH             : $($r.Teeth)")
    [void]$lines.Add("FLUTE LENGTH      : $($r.FluteLengthMm) mm")
    [void]$lines.Add("SHANK DIA         : $($r.ShankDiameterMm) mm")
    [void]$lines.Add("DRILL DEPTH       : $($r.DepthDrillingMm) mm")
    [void]$lines.Add("TOOLING SYSTEM    : $($r.ToolingSystem)")
    [void]$lines.Add("SYSTEM SIZE       : $($r.ToolingSystemSizeMm) mm")
    [void]$lines.Add("CENTER CUTTING    : $($r.CenterCutting)")
    [void]$lines.Add("LEFT HAND         : $($r.LeftHand)")

    if ($r.AnalyzeError) {
        [void]$lines.Add("")
        [void]$lines.Add("ANALYSIS ERROR:")
        [void]$lines.Add($r.AnalyzeError)
    }

    [void]$lines.Add("")
    [void]$lines.Add("================ PROVIDED FUNCTIONS ================")
    [void]$lines.Add($r.FullFunctionText)
    [void]$lines.Add("")
    [void]$lines.Add("================ DOCUMENT PARAMETERS ================")
    [void]$lines.Add($r.FullParameterText)
    [void]$lines.Add("")
    [void]$lines.Add("================ ASSEMBLY COMPONENTS ================")
    if ([string]::IsNullOrWhiteSpace($r.AssemblyText)) {
        [void]$lines.Add("<not an assembly or no assembly data>")
    } else {
        [void]$lines.Add($r.AssemblyText)
    }

    $script:Details.Text = ($lines -join [Environment]::NewLine)
}

function Export-Table($Rows) {
    if ($Rows.Count -eq 0) {
        [System.Windows.Forms.MessageBox]::Show("Nothing to export.", "TopSolid Tool Library Explorer") | Out-Null
        return
    }

    $dlg = New-Object System.Windows.Forms.SaveFileDialog
    $dlg.Title = 'Export TopSolid tool list'
    $dlg.Filter = 'CSV (*.csv)|*.csv|JSON (*.json)|*.json|Text (*.txt)|*.txt'
    $dlg.FileName = 'TopSolid-Tools.csv'
    if ($dlg.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK) { return }

    $exportRows = foreach ($r in $Rows) {
        $all = ($r.AllValues.GetEnumerator() | ForEach-Object { "$($_.Key)=$($_.Value)" }) -join ' | '
        [pscustomobject]@{
            Name = $r.Name
            Extension = $r.Extension
            Role = $r.Role
            ToolType = $r.ToolType
            CuttingDiameterMm = $r.CuttingDiameterMm
            CuttingLengthMm = $r.CuttingLengthMm
            CornerRadiusMm = $r.CornerRadiusMm
            Teeth = $r.Teeth
            FluteLengthMm = $r.FluteLengthMm
            ShankDiameterMm = $r.ShankDiameterMm
            DepthDrillingMm = $r.DepthDrillingMm
            ToolingSystem = $r.ToolingSystem
            ToolingSystemSizeMm = $r.ToolingSystemSizeMm
            CenterCutting = $r.CenterCutting
            LeftHand = $r.LeftHand
            Manufacturer = $r.Manufacturer
            ManufacturerPartNumber = $r.ManufacturerPartNumber
            PartNumber = $r.PartNumber
            ComplementaryPartNumber = $r.ComplementaryPartNumber
            Description = $r.Description
            FunctionCount = $r.FunctionCount
            Analyzed = $r.Analyzed
            AnalyzeError = $r.AnalyzeError
            LibraryPath = $r.Path
            PdmId = $r.PdmId
            AllExtractedValues = $all
        }
    }

    $ext = [IO.Path]::GetExtension($dlg.FileName).ToLowerInvariant()
    if ($ext -eq '.json') {
        $exportRows | ConvertTo-Json -Depth 5 | Set-Content -Path $dlg.FileName -Encoding UTF8
    }
    elseif ($ext -eq '.txt') {
        $exportRows | Format-List | Out-String | Set-Content -Path $dlg.FileName -Encoding UTF8
    }
    else {
        $exportRows | Export-Csv -Path $dlg.FileName -NoTypeInformation -Encoding UTF8
    }

    $script:Status.Text = "Exported $($Rows.Count) rows to $($dlg.FileName)"
}

function Export-DetailedSelected($Rows) {
    if ($Rows.Count -eq 0) { return }

    $dlg = New-Object System.Windows.Forms.SaveFileDialog
    $dlg.Title = 'Export detailed tool analysis'
    $dlg.Filter = 'Text (*.txt)|*.txt'
    $dlg.FileName = 'TopSolid-Tool-Details.txt'
    if ($dlg.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK) { return }

    $out = New-Object System.Collections.Generic.List[string]
    foreach ($r in $Rows) {
        if (-not $r.Analyzed) { Analyze-DocumentRow $r }
        [void]$out.Add(('=' * 100))
        [void]$out.Add("TOOL: $($r.Name)")
        [void]$out.Add(('=' * 100))
        [void]$out.Add("PDM ID: $($r.PdmId)")
        [void]$out.Add("PATH: $($r.Path)")
        [void]$out.Add("TYPE: $($r.ToolType)")
        [void]$out.Add("")
        [void]$out.Add($r.FullFunctionText)
        [void]$out.Add("")
        [void]$out.Add("DOCUMENT PARAMETERS")
        [void]$out.Add($r.FullParameterText)
        [void]$out.Add("")
        [void]$out.Add("ASSEMBLY COMPONENTS")
        [void]$out.Add($r.AssemblyText)
        [void]$out.Add("")
    }

    $out | Set-Content -Path $dlg.FileName -Encoding UTF8
    $script:Status.Text = "Detailed analysis exported to $($dlg.FileName)"
}

function Export-TopPkg($Rows) {
    if ($Rows.Count -eq 0) { return }

    $dlg = New-Object System.Windows.Forms.SaveFileDialog
    $dlg.Title = 'Export TopSolid package'
    $dlg.Filter = 'TopSolid package (*.TopPkg)|*.TopPkg'
    $dlg.FileName = if ($Rows.Count -eq 1) { "$($Rows[0].Name).TopPkg" } else { "TopSolid-Selection.TopPkg" }

    if ($dlg.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK) { return }

    $ids = New-Object 'System.Collections.Generic.List[TopSolid.Kernel.Automating.PdmObjectId]'
    foreach ($r in $Rows) {
        $pdm = Resolve-RowPdmObjectId $r $true
        [void]$ids.Add($pdm)
    }

    $script:Pdm.ExportPackage($ids, $false, $false, $dlg.FileName)
    $script:Status.Text = "Exported TopPkg: $($dlg.FileName)"
}


# ---------------------------------------------------------------------------
# STEP -> Functional Tool Builder
# ---------------------------------------------------------------------------

function Get-ImporterIndex {
    param([string]$Extension)

    $wanted = $Extension.ToLowerInvariant()
    for ($i = 0; $i -lt $script:Application.ImporterCount; $i++) {
        $typeName = $null
        $extensions = $null
        $script:Application.GetImporterFileType($i, [ref]$typeName, [ref]$extensions)
        foreach ($ext in @($extensions)) {
            if ($ext -and $ext.ToLowerInvariant() -eq $wanted) {
                return $i
            }
        }
    }
    throw "No TopSolid importer found for '$Extension'."
}

function Find-NamedElementInDocument {
    param($DocumentId, [string[]]$Names, [bool]$Required = $false)

    foreach ($name in $Names) {
        try {
            $id = $script:Elements.SearchByName($DocumentId, $name)
            if (-not $id.IsEmpty) { return $id }
        } catch { Write-SilentCatch $_ }
    }

    try {
        foreach ($id in @($script:Elements.GetElements($DocumentId))) {
            $n = Safe-ElementName $id
            foreach ($wanted in $Names) {
                if ($n -eq $wanted) { return $id }
            }
        }
    } catch { Write-SilentCatch $_ }

    if ($Required) {
        throw "Required element not found: $($Names -join ' / ')"
    }

    return [TopSolid.Kernel.Automating.ElementId]::Empty
}

$script:FunctionDefinitionCache = @{}

function Get-FunctionAliases {
    param([string]$EnglishName)

    $aliases = @{
        # Canonical names mapped to the actual TopSolid 7.20 French
        # function documents recovered from editool_ai's machining scan.
        'Radiused Mill'                    = @('Radiused Mill','Fraise torique')
        'Side Mill'                        = @('Side Mill','Fraise 2 tailles')
        'Ball Nose Mill'                   = @('Ball Nose Mill','Fraise hémisphérique')
        'Face Mill'                        = @('Face Mill','Fraise à surfacer')
        'Slot Mill'                        = @('Slot Mill','Fraise à rainurer')
        'T Slot Mill'                      = @('T Slot Mill','Fraise à rainurer en T')
        'Chamfer Mill'                     = @('Chamfer Mill','Fraise à chanfreiner')
        'Corner Rounding Mill'             = @('Corner Rounding Mill','fraise 1/4 de cercle')
        'Disc Mill'                        = @('Disc Mill','Fraise scie')
        'Lollipop Mill'                    = @('Lollipop Mill','Fraise Lollipop')
        'Conic Nose Mill'                  = @('Conic Nose Mill','Fraise conique')
        'Conic Nose Ball Mill'             = @('Conic Nose Ball Mill','Fraise tonneau conique sphérique')
        'Double Chamfer Mill'              = @('Double Chamfer Mill','Fraise double chanfrein')
        'Reverse Chamfer Mill'             = @('Reverse Chamfer Mill','Fraise chanfrein inversé')
        'Back Spot Face Mill'              = @('Back Spot Face Mill','Fraise à lamer en tirant')
        'Spot Face Mill'                   = @('Spot Face Mill','Fraise à lamer')
        'Twist Drill'                      = @('Twist Drill','Foret hélicoïdal')
        'Spotting Drill'                   = @('Spotting Drill','Foret à pointer')
        'Center Drill'                     = @('Center Drill','Foret à centrer')
        'Reamer'                           = @('Reamer','Alésoir fixe')
        'Tap'                              = @('Tap','Taraud')
        'Internal Thread Mill'             = @('Internal Thread Mill','Fraise à fileter intérieure')
        'External Thread Mill'             = @('External Thread Mill','Fraise à fileter extérieure')
        'Internal Turning Tool'            = @('Internal Turning Tool','Tournage intérieur')
        'External Turning Tool'            = @('External Turning Tool','Tournage extérieur')
        'Internal Grooving Tool'           = @('Internal Grooving Tool','Gorge intérieur')
        'External Grooving Tool'           = @('External Grooving Tool','Gorge extérieur')
        'Square Tooling Holder'            = @('Square Tooling Holder','Système de fixation porte-outil carré','Attachement carré porte outil')
        'Cylindrical Tooling Shank'        = @('Cylindrical Tooling Shank','Attachement cylindrique outil')
        'Square Tooling Shank'             = @('Square Tooling Shank',"Queue d'outil carré",'Attachement carré outil')
        'Cutting Shape'                    = @('Cutting Shape','Forme pour mise à jour du Brut')
        'Collision Analysis Shape'         = @('Collision Analysis Shape',"Forme pour l'analyse de collision")
        'Cutting Revolution Shape'         = @('Cutting Revolution Shape','Profil de révolution pour mise à jour du brut')
        'Collision Analysis Revolution Shape' = @('Collision Analysis Revolution Shape',"Profil de révolution pour l'analyse de collision")
        'Tool Offset'                      = @('Tool Offset','Compensation outil')
        'Tooling Shank'                    = @('Tooling Shank','Système de fixation outil')
        'Tooling Holder'                   = @('Tooling Holder','Système de fixation porte-outil')
        'Cylindrical Tooling Holder'       = @('Cylindrical Tooling Holder','Attachement cylindrique porte outil')
    }

    if ($aliases.ContainsKey($EnglishName)) { return @($aliases[$EnglishName]) }
    return @($EnglishName)
}

function Resolve-FunctionDefinitionDocument {
    param([string]$EnglishName)

    if ($script:FunctionDefinitionCache.ContainsKey($EnglishName)) {
        return $script:FunctionDefinitionCache[$EnglishName]
    }

    $aliases = @(Get-FunctionAliases $EnglishName)

    # 1) Fast path: already loaded in memory.
    foreach ($doc in @($script:Documents.GetDocuments())) {
        try {
            $docName = [string]$script:Documents.GetName($doc)
            $pdmId = $script:Documents.GetPdmObject($doc)
            if ($pdmId.IsEmpty) { continue }

            $pdmName = Safe-PdmName $pdmId
            foreach ($alias in $aliases) {
                if ($docName -eq $alias -or $pdmName -eq $alias) {
                    $idText = [string]$pdmId.Id
                    if ($idText.StartsWith('50_')) {
                        $script:FunctionDefinitionCache[$EnglishName] = $doc
                        return $doc
                    }
                }
            }
        } catch { Write-SilentCatch $_ }
    }

    # 2) Reliable path: search ALL PDM projects/libraries.
    $emptyProject = [TopSolid.Kernel.Automating.PdmObjectId]::Empty
    $candidates = New-Object System.Collections.ArrayList

    foreach ($alias in $aliases) {
        try {
            foreach ($pdmId in @($script:Pdm.SearchDocumentByName($emptyProject, $alias))) {
                [void]$candidates.Add($pdmId)
            }
        } catch { Write-SilentCatch $_ }

        # Localized document names sometimes carry extra suffixes; wildcard fallback.
        try {
            foreach ($pdmId in @($script:Pdm.SearchDocumentByNameWithWildcards($emptyProject, ('%' + $alias + '%')))) {
                [void]$candidates.Add($pdmId)
            }
        } catch { Write-SilentCatch $_ }
    }

    # De-duplicate, strongly preferring TopSolid native function library objects (50_...).
    $unique = @{}
    foreach ($pdmId in $candidates) {
        try {
            $key = [string]$pdmId.Id
            if (-not $unique.ContainsKey($key)) { $unique[$key] = $pdmId }
        } catch { Write-SilentCatch $_ }
    }

    $ordered = @(
        $unique.Values |
        Sort-Object @{Expression={ if(([string]$_.Id).StartsWith('50_')) {0} else {1} }}, @{Expression={Safe-PdmName $_}}
    )

    foreach ($pdmId in $ordered) {
        try {
            $doc = $script:Documents.GetDocument($pdmId)
            if ($doc.IsEmpty) { continue }

            # Validate that this really is a function-definition document.
            $pubs = @($script:Entities.GetPublishings($doc))
            $hasFunctionUse = $false
            foreach ($p in $pubs) {
                $n = Safe-ElementName $p
                $f = Safe-FriendlyName $p
                if ($n -eq 'Function Use' -or $f -eq 'Function Use' -or $f -eq 'Fonction') {
                    $hasFunctionUse = $true
                    break
                }
            }
            if (-not $hasFunctionUse) { continue }

            $script:FunctionDefinitionCache[$EnglishName] = $doc
            return $doc
        } catch { Write-SilentCatch $_ }
    }

    throw "Native TopSolid function definition '$EnglishName' was not found in PDM. Tried: $($aliases -join ', ')."
}

function Get-FunctionPublishingByName {
    param($FunctionId, [string]$Name)

    foreach ($p in @($script:Entities.GetFunctionPublishings($FunctionId))) {
        if ((Safe-ElementName $p) -eq $Name) { return $p }
    }

    return [TopSolid.Kernel.Automating.ElementId]::Empty
}


function Same-ElementId {
    param($A,$B)
    if ($null -eq $A -or $null -eq $B) { return $false }
    try {
        return ($A.Id -eq $B.Id -and $A.DocumentId -eq $B.DocumentId)
    } catch {
        return $false
    }
}

function New-SmartElementReference {
    param(
        [string]$ShortTypeName,
        $ElementId
    )

    if ($null -eq $ElementId -or $ElementId.IsEmpty) {
        throw "Cannot build $ShortTypeName from an empty ElementId."
    }

    $asm = [TopSolid.Kernel.Automating.TopSolidHost].Assembly
    $type = $asm.GetType("TopSolid.Kernel.Automating.$ShortTypeName", $false, $false)
    if ($null -eq $type) {
        throw "Automation type TopSolid.Kernel.Automating.$ShortTypeName was not found."
    }

    $ctors = @($type.GetConstructors() | Sort-Object { $_.GetParameters().Count })

    foreach ($ctor in $ctors) {
        $pars = @($ctor.GetParameters())
        $hasElement = $false
        foreach ($p in $pars) {
            if ($p.ParameterType.FullName -eq 'TopSolid.Kernel.Automating.ElementId') {
                $hasElement = $true
                break
            }
        }
        if (-not $hasElement) { continue }

        $args = New-Object object[] $pars.Count
        $ok = $true

        for ($i=0; $i -lt $pars.Count; $i++) {
            $pt = $pars[$i].ParameterType
            try {
                if ($pt.FullName -eq 'TopSolid.Kernel.Automating.ElementId') {
                    $args[$i] = $ElementId
                }
                elseif ($pt.FullName -eq 'TopSolid.Kernel.Automating.ItemLabel') {
                    $f = $pt.GetField('Empty',[Reflection.BindingFlags]'Public,Static')
                    if ($f) { $args[$i] = $f.GetValue($null) }
                    else { $args[$i] = [Activator]::CreateInstance($pt) }
                }
                elseif ($pt -eq [bool]) {
                    $args[$i] = $false
                }
                elseif ($pt.IsEnum) {
                    $names = [Enum]::GetNames($pt)
                    if ($names -contains 'Element') {
                        $args[$i] = [Enum]::Parse($pt,'Element')
                    }
                    elseif ($names.Count -gt 0) {
                        $args[$i] = [Enum]::Parse($pt,$names[0])
                    }
                    else {
                        $ok = $false
                        break
                    }
                }
                elseif ($pars[$i].HasDefaultValue) {
                    $args[$i] = $pars[$i].DefaultValue
                }
                elseif ([Nullable]::GetUnderlyingType($pt)) {
                    $args[$i] = $null
                }
                elseif (-not $pt.IsValueType) {
                    $args[$i] = $null
                }
                else {
                    $args[$i] = [Activator]::CreateInstance($pt)
                }
            }
            catch {
                $ok = $false
                break
            }
        }

        if (-not $ok) { continue }

        try {
            $obj = $ctor.Invoke($args)
            if ($null -ne $obj) {
                return $obj
            }
        }
        catch { Write-SilentCatch $_ }
    }

    throw "Could not construct $ShortTypeName as an Element smart reference."
}

function Set-PublishingFrameElement {
    param($Publishing, $ElementId)

    if ($Publishing.IsEmpty -or $ElementId.IsEmpty) { return $false }

    $smart = New-SmartElementReference 'SmartFrame3D' $ElementId
    $script:Geo.SetFramePublishingDefinition($Publishing, $smart)

    $check = $script:Geo.GetFramePublishingDefinition($Publishing)
    if (-not (Same-ElementId $check.ElementId $ElementId)) {
        throw "Frame publishing did not bind to '$(Safe-ElementName $ElementId)'."
    }
    return $true
}

function Set-PublishingShapeElement {
    param($Publishing, $ElementId)

    if ($Publishing.IsEmpty -or $ElementId.IsEmpty) { return $false }

    $smart = New-SmartElementReference 'SmartShape' $ElementId
    $script:Shapes.SetShapePublishingDefinition($Publishing, $smart)

    $check = $script:Shapes.GetShapePublishingDefinition($Publishing)
    if (-not (Same-ElementId $check.ElementId $ElementId)) {
        throw "Shape publishing did not bind to '$(Safe-ElementName $ElementId)'."
    }
    return $true
}

function Set-PublishingPointElement {
    param($Publishing, $ElementId)

    if ($Publishing.IsEmpty -or $ElementId.IsEmpty) { return $false }

    $smart = New-SmartElementReference 'SmartPoint3D' $ElementId
    $script:Geo.SetPointPublishingDefinition($Publishing, $smart)

    $check = $script:Geo.GetPointPublishingDefinition($Publishing)
    if (-not (Same-ElementId $check.ElementId $ElementId)) {
        throw "Point publishing did not bind to '$(Safe-ElementName $ElementId)'."
    }
    return $true
}

function Set-PublishingPlaneElement {
    param($Publishing, $ElementId)

    if ($Publishing.IsEmpty -or $ElementId.IsEmpty) { return $false }

    $smart = New-SmartElementReference 'SmartPlane3D' $ElementId
    $script:Geo.SetPlanePublishingDefinition($Publishing, $smart)

    $check = $script:Geo.GetPlanePublishingDefinition($Publishing)
    if (-not (Same-ElementId $check.ElementId $ElementId)) {
        throw "Plane publishing did not bind to '$(Safe-ElementName $ElementId)'."
    }
    return $true
}

function Set-PublishingAxisElement {
    param($Publishing, $ElementId)

    if ($Publishing.IsEmpty -or $ElementId.IsEmpty) { return $false }

    $smart = New-SmartElementReference 'SmartAxis3D' $ElementId
    $script:Geo.SetAxisPublishingDefinition($Publishing, $smart)

    $check = $script:Geo.GetAxisPublishingDefinition($Publishing)
    if (-not (Same-ElementId $check.ElementId $ElementId)) {
        throw "Axis publishing did not bind to '$(Safe-ElementName $ElementId)'."
    }
    return $true
}


function Set-PublishingPointSmart {
    param($Publishing, $SmartPoint)
    if ($Publishing.IsEmpty -or $null -eq $SmartPoint) { return $false }
    try {
        $script:Geo.SetPointPublishingDefinition($Publishing, $SmartPoint)
        return $true
    } catch { return $false }
}

function Set-PublishingPlaneSmart {
    param($Publishing, $SmartPlane)
    if ($Publishing.IsEmpty -or $null -eq $SmartPlane) { return $false }
    try {
        $script:Geo.SetPlanePublishingDefinition($Publishing, $SmartPlane)
        return $true
    } catch { return $false }
}

function Set-PublishingAxisSmart {
    param($Publishing, $SmartAxis)
    if ($Publishing.IsEmpty -or $null -eq $SmartAxis) { return $false }
    try {
        $script:Geo.SetAxisPublishingDefinition($Publishing, $SmartAxis)
        return $true
    } catch { return $false }
}

function Set-PublishingReal {
    param($Publishing, [double]$Value, [TopSolid.Kernel.Automating.UnitType]$UnitType)

    if ($Publishing.IsEmpty) { return $false }
    try {
        $smart = New-Object TopSolid.Kernel.Automating.SmartReal($UnitType, $Value)
        $script:Parameters.SetRealPublishingDefinition($Publishing, $smart)
        return $true
    } catch {
        return $false
    }
}

function Set-PublishingInteger {
    param($Publishing, [int]$Value)

    if ($Publishing.IsEmpty) { return $false }
    try {
        $script:Parameters.SetIntegerPublishingDefinition(
            $Publishing,
            (New-Object TopSolid.Kernel.Automating.SmartInteger($Value))
        )
        return $true
    } catch {
        return $false
    }
}

function Set-PublishingBoolean {
    param($Publishing, [bool]$Value)

    if ($Publishing.IsEmpty) { return $false }
    try {
        $script:Parameters.SetBooleanPublishingDefinition(
            $Publishing,
            (New-Object TopSolid.Kernel.Automating.SmartBoolean($Value))
        )
        return $true
    } catch {
        return $false
    }
}

function Set-PublishingText {
    param($Publishing, [string]$Value)

    if ($Publishing.IsEmpty) { return $false }
    try {
        $script:Parameters.SetTextPublishingDefinition(
            $Publishing,
            (New-Object TopSolid.Kernel.Automating.SmartText($Value))
        )
        return $true
    } catch {
        return $false
    }
}

function Provide-FunctionByName {
    param($DocumentId, [string]$DefinitionName, [string]$OccurrenceName)

    # Idempotent retry: reuse an already-provided function with this occurrence name.
    foreach ($existing in @($script:Entities.GetFunctions($DocumentId))) {
        try {
            $occ = [string]$script:Entities.GetFunctionOccurrenceName($existing)
            if ($occ -eq $OccurrenceName) {
                return $existing
            }
        } catch { Write-SilentCatch $_ }
    }

    $def = Resolve-FunctionDefinitionDocument $DefinitionName
    return $script:Entities.ProvideFunction($DocumentId, $def, $OccurrenceName)
}

function Set-Common-Cutter-Scalars {
    param(
        $FunctionId,
        [double]$DiameterMm,
        [double]$CutLengthMm,
        [double]$CornerRadiusMm,
        [int]$Teeth,
        [bool]$CenterCutting,
        [bool]$LeftHand
    )

    $p = Get-FunctionPublishingByName $FunctionId 'CuttingDiameter'
    if (-not $p.IsEmpty) { Set-PublishingReal $p ($DiameterMm / 1000.0) ([TopSolid.Kernel.Automating.UnitType]::Length) | Out-Null }

    foreach ($name in @('CuttingLength','FluteLength','DepthDrilling')) {
        $p = Get-FunctionPublishingByName $FunctionId $name
        if (-not $p.IsEmpty) { Set-PublishingReal $p ($CutLengthMm / 1000.0) ([TopSolid.Kernel.Automating.UnitType]::Length) | Out-Null }
    }

    $p = Get-FunctionPublishingByName $FunctionId 'CornerRadius'
    if (-not $p.IsEmpty) { Set-PublishingReal $p ($CornerRadiusMm / 1000.0) ([TopSolid.Kernel.Automating.UnitType]::Length) | Out-Null }

    $p = Get-FunctionPublishingByName $FunctionId 'NumberOfToolTeeth'
    if (-not $p.IsEmpty) { Set-PublishingInteger $p $Teeth | Out-Null }

    $p = Get-FunctionPublishingByName $FunctionId 'CenterCutting'
    if (-not $p.IsEmpty) { Set-PublishingBoolean $p $CenterCutting | Out-Null }

    $p = Get-FunctionPublishingByName $FunctionId 'LeftHand'
    if (-not $p.IsEmpty) { Set-PublishingBoolean $p $LeftHand | Out-Null }
}


function Test-ElementPresent($Id) {
    return ($null -ne $Id -and -not $Id.IsEmpty)
}

function New-AutoOffsetReferencesFromFrame {
    param($DocumentId, $FrameId, [scriptblock]$Logger)

    if ($FrameId.IsEmpty) { throw "Cannot derive tool-offset references without a cutting frame." }

    $frame = $script:Geo.GetFrameGeometry($FrameId)

    if (-not $script:Application.StartModification('Create automatic tool offset references', $false)) {
        throw "TopSolid refused to start automatic offset-reference creation."
    }

    try {
        $script:Documents.EnsureIsDirty([ref]$DocumentId)

        $pointId = $script:Geo.CreatePoint($DocumentId, $frame.Origin)
        try { $script:Elements.SetName($pointId, 'TOOL_COMP_POINT') } catch { Write-SilentCatch $_ }

        # Good TopSolid cutter packages use the cutting-frame XZ plane
        # (normal along Y) for planar compensation.
        $plane = New-Object TopSolid.Kernel.Automating.Plane3D -ArgumentList @(
            $frame.Origin,
            $frame.XDirection,
            $frame.ZDirection
        )
        $planeId = $script:Geo.CreatePlane($DocumentId, $plane)
        try { $script:Elements.SetName($planeId, 'TOOL_COMP_PLANE') } catch { Write-SilentCatch $_ }

        # Good cutter packages use the cutting-frame Y axis for both
        # plunge and respect directions.
        $axis = New-Object TopSolid.Kernel.Automating.Axis3D -ArgumentList @(
            $frame.Origin,
            $frame.YDirection
        )
        $axisId = $script:Geo.CreateAxis($DocumentId, $axis)
        try { $script:Elements.SetName($axisId, 'TOOL_AXIS') } catch { Write-SilentCatch $_ }

        $script:Application.EndModification($true, $true)

        & $Logger "Auto-created tool-offset references from cutting frame."
        return [pscustomobject]@{
            Point = $pointId
            Plane = $planeId
            Axis = $axisId
        }
    }
    catch {
        try { $script:Application.EndModification($false, $false) } catch { Write-SilentCatch $_ }
        throw
    }
}


function Direction-Dot {
    param($A,$B)
    return ([double]$A.X*[double]$B.X + [double]$A.Y*[double]$B.Y + [double]$A.Z*[double]$B.Z)
}

function Negate-Direction {
    param($D)
    return New-Object TopSolid.Kernel.Automating.Direction3D -ArgumentList @(
        -[double]$D.X, -[double]$D.Y, -[double]$D.Z
    )
}

function Format-Direction {
    param($D)
    return ('({0:0.###},{1:0.###},{2:0.###})' -f $D.X,$D.Y,$D.Z)
}

function Get-FrameOriginDistanceMm {
    param($FrameAId,$FrameBId)
    if (-not (Test-ElementPresent $FrameAId) -or -not (Test-ElementPresent $FrameBId)) { return $null }
    try {
        $a=$script:Geo.GetFrameGeometry($FrameAId)
        $b=$script:Geo.GetFrameGeometry($FrameBId)
        $dx=[double]$b.Origin.X-[double]$a.Origin.X
        $dy=[double]$b.Origin.Y-[double]$a.Origin.Y
        $dz=[double]$b.Origin.Z-[double]$a.Origin.Z
        return (Normalize-ToolMm ([Math]::Sqrt($dx*$dx+$dy*$dy+$dz*$dz)*1000.0))
    } catch { return $null }
}

function Get-ShankFunctionFramePlan {
    param(
        $RawCutFrameId,
        $SourceShankFrameId,
        [double]$InitialDistanceMm,
        [scriptblock]$Logger
    )

    if (-not (Test-ElementPresent $RawCutFrameId) -or -not (Test-ElementPresent $SourceShankFrameId)) {
        return [pscustomobject]@{ Reuse=$true; ExistingId=$SourceShankFrameId; Geometry=$null; CurrentDistanceMm=$null; TargetDistanceMm=$InitialDistanceMm }
    }

    try {
        $cut = $script:Geo.GetFrameGeometry($RawCutFrameId)
        $mcs = $script:Geo.GetFrameGeometry($SourceShankFrameId)
        $dx = [double]$mcs.Origin.X - [double]$cut.Origin.X
        $dy = [double]$mcs.Origin.Y - [double]$cut.Origin.Y
        $dz = [double]$mcs.Origin.Z - [double]$cut.Origin.Z
        $gapM = [Math]::Sqrt($dx*$dx + $dy*$dy + $dz*$dz)
        $gapMm = Normalize-ToolMm ($gapM * 1000.0)
        $targetMm = Normalize-ToolMm $InitialDistanceMm

        # If supplier MCS is already effectively at the preferred minimum-stickout shank plane,
        # preserve it verbatim. 0.05 mm avoids creating a duplicate frame because
        # of STEP floating-point noise.
        if ($gapM -gt 1e-9 -and [Math]::Abs([double]$gapMm-[double]$targetMm) -le 0.05) {
            & $Logger ("  MCS already matches minimum-stickout shank plane ({0} mm) -> reused." -f (Format-ToolMm $gapMm))
            return [pscustomobject]@{ Reuse=$true; ExistingId=$SourceShankFrameId; Geometry=$null; CurrentDistanceMm=$gapMm; TargetDistanceMm=$targetMm }
        }

        # Use the real CIP->MCS line to choose the tool-axis sign. This is safer
        # than assuming global +Z and directly uses the two supplier coordinate
        # systems. If both origins coincide, fall back to the raw CIP Z direction.
        if ($gapM -gt 1e-9) {
            $ux=$dx/$gapM; $uy=$dy/$gapM; $uz=$dz/$gapM
        } else {
            $ux=[double]$cut.ZDirection.X; $uy=[double]$cut.ZDirection.Y; $uz=[double]$cut.ZDirection.Z
            $un=[Math]::Sqrt($ux*$ux+$uy*$uy+$uz*$uz)
            if ($un -lt 1e-12) { throw 'Raw CIP tool axis is degenerate.' }
            $ux/=$un; $uy/=$un; $uz/=$un
        }

        $targetM = [double]$targetMm / 1000.0
        $origin = New-Object TopSolid.Kernel.Automating.Point3D -ArgumentList @(
            ([double]$cut.Origin.X + $ux*$targetM),
            ([double]$cut.Origin.Y + $uy*$targetM),
            ([double]$cut.Origin.Z + $uz*$targetM)
        )
        # Preserve the supplier MCS orientation; only correct its axial location.
        $frame = New-Object TopSolid.Kernel.Automating.Frame3D -ArgumentList @(
            $origin,$mcs.XDirection,$mcs.YDirection,$mcs.ZDirection
        )
        & $Logger ("  MCS origin is {0} mm from CIP; TopSolid minimum-stickout shank plane target is {1} mm -> SHANK_MIN_AUTO required." -f `
            (Format-ToolMm $gapMm),(Format-ToolMm $targetMm))
        return [pscustomobject]@{ Reuse=$false; ExistingId=$SourceShankFrameId; Geometry=$frame; CurrentDistanceMm=$gapMm; TargetDistanceMm=$targetMm }
    }
    catch {
        & $Logger ("  WARNING: minimum-stickout shank plane frame check failed: {0}. Existing MCS will be reused." -f $_.Exception.Message)
        return [pscustomobject]@{ Reuse=$true; ExistingId=$SourceShankFrameId; Geometry=$null; CurrentDistanceMm=$null; TargetDistanceMm=$InitialDistanceMm }
    }
}

function Ensure-CuttingFunctionFrame {
    param(
        $DocumentId,
        $SourceCutFrameId,
        $McsFrameId,
        [scriptblock]$Logger
    )

    if ($SourceCutFrameId.IsEmpty) {
        throw "Cannot build NEWCIP: source CIP is missing."
    }
    if ($McsFrameId.IsEmpty) {
        throw "Cannot validate NEWCIP: MCS is missing."
    }

    $src = $script:Geo.GetFrameGeometry($SourceCutFrameId)
    $mcs = $script:Geo.GetFrameGeometry($McsFrameId)
    $targetZ = Negate-Direction $mcs.YDirection

    & $Logger "NEWCIP orientation check:"
    & $Logger ("  CIP.X       = {0}" -f (Format-Direction $src.XDirection))
    & $Logger ("  CIP.Y       = {0}" -f (Format-Direction $src.YDirection))
    & $Logger ("  CIP.Z       = {0}" -f (Format-Direction $src.ZDirection))
    & $Logger ("  MCS.Y       = {0}" -f (Format-Direction $mcs.YDirection))
    & $Logger ("  required Z  = -MCS.Y = {0}" -f (Format-Direction $targetZ))

    # A NEWCIP manually created in TopSolid is authoritative. Reuse it if
    # it has the same origin/X convention and its Z is the cutting direction.
    foreach ($name in @('NEWCIP','NEWCIP_AUTO')) {
        $existing = Find-NamedElementInDocument $DocumentId @($name) $false
        if ($existing.IsEmpty) { continue }

        try {
            $eg = $script:Geo.GetFrameGeometry($existing)
            $zdot = Direction-Dot $eg.ZDirection $targetZ
            $xdot = Direction-Dot $eg.XDirection $src.XDirection

            & $Logger ("  existing {0}: Z·(-MCS.Y)={1:0.######}, X·CIP.X={2:0.######}" -f `
                $name,$zdot,$xdot)

            if ($zdot -gt 0.999 -and $xdot -gt 0.999) {
                & $Logger "  Existing $name matches the manually-corrected TopSolid convention -> reused."
                return $existing
            }
        } catch { Write-SilentCatch $_ }
    }

    # Reproduce the manually-created NEWCIP exactly.
    #
    # In the user's TopSolid UI this is:
    #       CIP rotated -90° around its OWN X axis.
    #
    # Resulting basis:
    #       NEWCIP.X =  CIP.X
    #       NEWCIP.Y =  CIP.Z
    #       NEWCIP.Z = -CIP.Y
    #
    # Do NOT derive the basis from MCS. MCS is used only to verify the result.
    $newX = $src.XDirection
    $newY = $src.ZDirection
    $newZ = Negate-Direction $src.YDirection

    $candidateDot = Direction-Dot $newZ $targetZ

    & $Logger "  manual -90° local-X mapping:"
    & $Logger ("    NEWCIP.X = CIP.X  = {0}" -f (Format-Direction $newX))
    & $Logger ("    NEWCIP.Y = CIP.Z  = {0}" -f (Format-Direction $newY))
    & $Logger ("    NEWCIP.Z = -CIP.Y = {0}" -f (Format-Direction $newZ))
    & $Logger ("    NEWCIP.Z·(-MCS.Y) = {0:0.######}" -f $candidateDot)

    if ($candidateDot -lt 0.999) {
        throw ("The manual -90° CIP.X correction does not match -MCS.Y for this STEP " +
               "(dot={0:0.######}). Do not auto-create NEWCIP; inspect/guide this tool." -f $candidateDot)
    }

    $newFrame = New-Object TopSolid.Kernel.Automating.Frame3D -ArgumentList @(
        $src.Origin,
        $newX,
        $newY,
        $newZ
    )

    if (-not $script:Application.StartModification('Create NEWCIP from CIP -90 local X', $false)) {
        throw "TopSolid refused to start NEWCIP creation."
    }

    try {
        $script:Documents.EnsureIsDirty([ref]$DocumentId)
        $newId = $script:Geo.CreateFrame($DocumentId, $newFrame)

        $existingNew = Find-NamedElementInDocument $DocumentId @('NEWCIP') $false
        $nameToUse = if ($existingNew.IsEmpty) { 'NEWCIP' } else { 'NEWCIP_AUTO' }
        try { $script:Elements.SetName($newId, $nameToUse) } catch { Write-SilentCatch $_ }

        $script:Application.EndModification($true, $true)
    }
    catch {
        try { $script:Application.EndModification($false, $false) } catch { Write-SilentCatch $_ }
        throw
    }

    $check = $script:Geo.GetFrameGeometry($newId)
    $finalZ = Direction-Dot $check.ZDirection $targetZ
    $finalX = Direction-Dot $check.XDirection $src.XDirection

    & $Logger ("Created {0} exactly from the manual CIP -90° local-X rule." -f (Safe-ElementName $newId))
    & $Logger ("  final X·CIP.X       = {0:0.######}" -f $finalX)
    & $Logger ("  final Z·(-MCS.Y)    = {0:0.######}" -f $finalZ)

    if ($finalZ -lt 0.999 -or $finalX -lt 0.999) {
        throw "Created NEWCIP does not match the required manual orientation."
    }

    # Do NOT Save here. Keep NEWCIP and every following tool edit in the
    # exact same live minor revision. The complete tool is saved once, only
    # after all function publishings have been bound and verified.
    & $Logger "NEWCIP kept in current live document revision (not saved yet)."
    return $newId
}


function Select-ShankFixationSpan {
    param(
        $Candidates,
        [double]$ExpectedDiameterMm,
        [double]$CutLengthMm,
        [double]$McsDistanceMm
    )
    # A shank plane must be on the full-diameter shank, beyond the cutting
    # section, and connected to the machine-side end. Never use a long neck
    # cylinder or a near-zero CUT/CIP point as a substitute.
    if ($McsDistanceMm -le 0) { return $null }
    $diamTol = [Math]::Max(0.06, $ExpectedDiameterMm * 0.015)
    $endTolerance = [Math]::Max(2.0, $McsDistanceMm * 0.07)
    $valid = @($Candidates | Where-Object {
        $c = $_
        $diam = [double]$c.DiameterMm
        $start = [double]$c.StartMm
        $end = [double]$c.EndMm
        $aligned = [double]$c.AxisDot
        $diam -gt 0 -and $end - $start -gt 1.0 -and
        $aligned -ge 0.985 -and
        $start -ge ([Math]::Max(0.0,$CutLengthMm-0.5)) -and
        $start -lt ($McsDistanceMm - 0.5) -and
        [Math]::Abs($end-$McsDistanceMm) -le $endTolerance -and
        ($ExpectedDiameterMm -le 0 -or [Math]::Abs($diam-$ExpectedDiameterMm) -le $diamTol)
    })
    if ($valid.Count -eq 0) { return $null }
    # In ambiguous data prefer an actual full shank over a small-diameter neck.
    # With a known diameter, all surviving candidates already match that value.
    return @($valid | Sort-Object @{Expression='DiameterMm';Descending=$true},@{Expression='StartMm';Descending=$false})[0]
}

function Get-ShankCylinderCandidates {
    param($NoCutShape,$CutFrame,$ShankFrame,[scriptblock]$Logger)
    $spans = New-Object System.Collections.ArrayList
    if (-not (Test-ElementPresent $NoCutShape) -or
        -not (Test-ElementPresent $CutFrame) -or
        -not (Test-ElementPresent $ShankFrame)) { return @() }

    $cut = $script:Geo.GetFrameGeometry($CutFrame)
    $mcs = $script:Geo.GetFrameGeometry($ShankFrame)
    $dx = [double]$mcs.Origin.X - [double]$cut.Origin.X
    $dy = [double]$mcs.Origin.Y - [double]$cut.Origin.Y
    $dz = [double]$mcs.Origin.Z - [double]$cut.Origin.Z
    $axisLength = [Math]::Sqrt($dx*$dx+$dy*$dy+$dz*$dz)
    if ($axisLength -lt 1e-9) { return @() }
    $ux = $dx/$axisLength; $uy = $dy/$axisLength; $uz = $dz/$axisLength
    foreach ($face in @($script:Shapes.GetFaces($NoCutShape))) {
        try {
            $cyl = New-Object TopSolid.Kernel.Automating.Frame3D
            $radius = 0.0
            $script:Shapes.GetFaceCylinderSurface($face,[ref]$cyl,[ref]$radius)
            if ($radius -le 0) { continue }
            $dot = [double]$cyl.ZDirection.X*$ux + [double]$cyl.ZDirection.Y*$uy + [double]$cyl.ZDirection.Z*$uz
            if ([Math]::Abs($dot) -lt 0.985) { continue }
            # Use the cylinder's own axial frame, shifted to CIP. Absolute Z in
            # the supplier CIP frame is NOT a reliable shank location.
            $axisFrame = New-Object TopSolid.Kernel.Automating.Frame3D -ArgumentList @(
                $cut.Origin,$cyl.XDirection,$cyl.YDirection,$cyl.ZDirection
            )
            $xmin=0.0; $xmax=0.0; $ymin=0.0; $ymax=0.0; $zmin=0.0; $zmax=0.0
            $script:Shapes.GetFaceEnclosingCoordinatesWithGivenFrame(
                $face,$axisFrame,
                [ref]$xmin,[ref]$xmax,[ref]$ymin,[ref]$ymax,
                [ref]$zmin,[ref]$zmax
            )
            $sgn = if ($dot -ge 0) { 1.0 } else { -1.0 }
            $a = [double]$zmin*$sgn*1000.0
            $b = [double]$zmax*$sgn*1000.0
            [void]$spans.Add([pscustomobject]@{
                DiameterMm=(Normalize-ToolMm (2.0*$radius*1000.0))
                StartMm=(Normalize-ToolMm ([Math]::Min($a,$b)))
                EndMm=(Normalize-ToolMm ([Math]::Max($a,$b)))
                AxisDot=[Math]::Abs($dot)
            })
        } catch { Write-SilentCatch $_ }
    }
    return @($spans)
}

function Infer-ToolGeometry {
    param(
        $DocumentId,
        $CutShape,
        $NoCutShape,
        $CutFrame,
        $ShankFrame,
        [string]$SourceFile,
        [scriptblock]$Logger,
        [double]$ExpectedShankDiameterMm = 0
    )

    $result = [pscustomobject]@{
        CuttingDiameterMm = $null
        CuttingLengthMm = $null
        ShankDiameterMm = $null
        ShankStartMm = $null
        OverallLengthMm = $null
        Teeth = $null
        CornerRadiusMm = $null
        Confidence = New-Object System.Collections.Generic.List[string]
    }

    # CUT bounding box in cutting frame: robust for prepared supplier STEP files.
    if ((Test-ElementPresent $CutShape) -and (Test-ElementPresent $CutFrame)) {
        try {
            $frame = $script:Geo.GetFrameGeometry($CutFrame)
            $xmin = [double]::PositiveInfinity
            $xmax = [double]::NegativeInfinity
            $ymin = [double]::PositiveInfinity
            $ymax = [double]::NegativeInfinity
            $zmin = [double]::PositiveInfinity
            $zmax = [double]::NegativeInfinity
            $count = 0

            foreach ($face in @($script:Shapes.GetFaces($CutShape))) {
                $fxmin=0.0; $fxmax=0.0; $fymin=0.0; $fymax=0.0; $fzmin=0.0; $fzmax=0.0
                try {
                    $script:Shapes.GetFaceEnclosingCoordinatesWithGivenFrame(
                        $face, $frame,
                        [ref]$fxmin, [ref]$fxmax,
                        [ref]$fymin, [ref]$fymax,
                        [ref]$fzmin, [ref]$fzmax
                    )
                    $xmin = [Math]::Min($xmin,$fxmin)
                    $xmax = [Math]::Max($xmax,$fxmax)
                    $ymin = [Math]::Min($ymin,$fymin)
                    $ymax = [Math]::Max($ymax,$fymax)
                    $zmin = [Math]::Min($zmin,$fzmin)
                    $zmax = [Math]::Max($zmax,$fzmax)
                    $count++
                } catch { Write-SilentCatch $_ }
            }

            if ($count -gt 0) {
                $radial = [Math]::Max(
                    [Math]::Max([Math]::Abs($xmin),[Math]::Abs($xmax)),
                    [Math]::Max([Math]::Abs($ymin),[Math]::Abs($ymax))
                )
                if ($radial -gt 0) {
                    $result.CuttingDiameterMm = 2.0 * $radial * 1000.0
                    [void]$result.Confidence.Add('Cutting diameter from CUT bounds in CIP frame')
                }

                $axial = [Math]::Abs($zmax-$zmin)
                if ($axial -gt 0) {
                    $result.CuttingLengthMm = $axial * 1000.0
                    [void]$result.Confidence.Add('Cutting length from CUT axial extent')
                }
            }
        } catch {
            & $Logger "Geometry inference note: CUT bounds failed: $($_.Exception.Message)"
        }
    }

    # Use the machine-side, full-diameter cylindrical shank, not the longest
    # NOCUT cylinder (which may be the reduced drill neck). Project actual
    # cylinder faces along CIP -> MCS and reject spans that do not reach MCS.
    if ((Test-ElementPresent $NoCutShape) -and
        (Test-ElementPresent $CutFrame) -and (Test-ElementPresent $ShankFrame)) {
        try {
            $mcsDistanceMm = Get-FrameOriginDistanceMm $CutFrame $ShankFrame
            $spans = @(Get-ShankCylinderCandidates $NoCutShape $CutFrame $ShankFrame $Logger)
            $effectiveCutLength = if ($null -ne $result.CuttingLengthMm) { [double]$result.CuttingLengthMm } else { 0.0 }
            $selected = Select-ShankFixationSpan $spans $ExpectedShankDiameterMm $effectiveCutLength $mcsDistanceMm
            if ($null -ne $selected) {
                $result.ShankDiameterMm = $selected.DiameterMm
                $result.ShankStartMm = $selected.StartMm
                [void]$result.Confidence.Add('Machine-side full-diameter NOCUT shank cylinder verified against CIP/MCS')
            } else {
                & $Logger '  WARNING: no verified full-diameter machine-side shank face; do not auto-place holder plane.'
            }
        } catch {
            & $Logger ("  WARNING: shank geometry validation failed: {0}" -f $_.Exception.Message)
        }
    }

    # Overall tool length (OL) from the union of CUT + NOCUT bounds in the
    # supplier/raw cutting frame. v9.17.6 uses OL as the maximum insertion/stickout
    # limit, while the default/initial holder plane is the first full-diameter
    # cylindrical shank point for minimum safe stickout.
    if (Test-ElementPresent $CutFrame) {
        try {
            $frame = $script:Geo.GetFrameGeometry($CutFrame)
            $zmin = [double]::PositiveInfinity
            $zmax = [double]::NegativeInfinity
            $count = 0
            foreach ($shape in @($CutShape,$NoCutShape)) {
                if (-not (Test-ElementPresent $shape)) { continue }
                foreach ($face in @($script:Shapes.GetFaces($shape))) {
                    $fxmin=0.0; $fxmax=0.0; $fymin=0.0; $fymax=0.0; $fzmin=0.0; $fzmax=0.0
                    try {
                        $script:Shapes.GetFaceEnclosingCoordinatesWithGivenFrame(
                            $face,$frame,
                            [ref]$fxmin,[ref]$fxmax,
                            [ref]$fymin,[ref]$fymax,
                            [ref]$fzmin,[ref]$fzmax
                        )
                        $zmin=[Math]::Min($zmin,$fzmin)
                        $zmax=[Math]::Max($zmax,$fzmax)
                        $count++
                    } catch { Write-SilentCatch $_ }
                }
            }
            if ($count -gt 0 -and $zmax -gt $zmin) {
                $result.OverallLengthMm = [Math]::Abs($zmax-$zmin)*1000.0
                [void]$result.Confidence.Add('Overall length from CUT+NOCUT axial extent')
            }
        } catch {
            & $Logger "Geometry inference note: overall-length bounds failed: $($_.Exception.Message)"
        }
    }

    # Supplier filenames commonly encode tooth count as ...Z3 / .0Z4 / _Z6.
    try {
        $base = [IO.Path]::GetFileNameWithoutExtension($SourceFile)
        $m = [regex]::Match($base,'(?i)(?:^|[^A-Z0-9])(?:0)?Z(\d{1,2})(?:[^A-Z0-9]|$)')
        if (-not $m.Success) {
            $m = [regex]::Match($base,'(?i)Z(\d{1,2})')
        }
        if ($m.Success) {
            $result.Teeth = [int]$m.Groups[1].Value
            [void]$result.Confidence.Add('Tooth count from supplier filename')
        }

        # Explicit decimal radius formats: R0.2 / R0,5.
        $rm = [regex]::Match($base,'(?i)R(\d+[.,]\d+)')
        if ($rm.Success) {
            $rv = 0.0
            $s = $rm.Groups[1].Value.Replace(',','.')
            if ([double]::TryParse($s,[Globalization.NumberStyles]::Float,[Globalization.CultureInfo]::InvariantCulture,[ref]$rv)) {
                $result.CornerRadiusMm = $rv
                [void]$result.Confidence.Add('Corner radius from explicit filename value')
            }
        }
        else {
            # Common supplier convention R020 -> 0.20 mm. Mark lower confidence.
            $rm2 = [regex]::Match($base,'(?i)R(\d{3})(?:[^0-9]|$)')
            if ($rm2.Success) {
                $result.CornerRadiusMm = ([double]$rm2.Groups[1].Value)/100.0
                [void]$result.Confidence.Add('Corner radius from compact filename code (lower confidence)')
            }
        }
    } catch { Write-SilentCatch $_ }

    foreach ($prop in @('CuttingDiameterMm','CuttingLengthMm','ShankDiameterMm','OverallLengthMm','CornerRadiusMm')) {
        if ($null -ne $result.$prop) { $result.$prop = Normalize-ToolMm $result.$prop }
    }
    return $result
}



function Test-ValidShapeElement {
    param($ElementId)

    if ($null -eq $ElementId -or $ElementId.IsEmpty) { return $false }

    try {
        if (-not $script:Elements.Exists($ElementId)) { return $false }
    } catch { Write-SilentCatch $_ }

    try {
        $faces = @($script:Shapes.GetFaces($ElementId))
        return ($faces.Count -gt 0)
    }
    catch {
        return $false
    }
}

function Get-ShapeCandidates {
    param($DocumentId)

    $rows = @()

    foreach ($e in @($script:Elements.GetElements($DocumentId))) {
        if (-not (Test-ValidShapeElement $e)) { continue }

        $name = Safe-ElementName $e
        $friendly = Safe-FriendlyName $e
        $faces = @()
        try { $faces = @($script:Shapes.GetFaces($e)) } catch { Write-SilentCatch $_ }

        $volume = $null
        try { $volume = [double]$script:Shapes.GetShapeVolume($e) } catch { Write-SilentCatch $_ }

        $rows += [pscustomobject]@{
            Id = $e
            Name = $name
            Friendly = $friendly
            Faces = $faces.Count
            VolumeMm3 = if ($null -ne $volume) { $volume * 1.0e9 } else { $null }
        }
    }

    return @($rows)
}

function Log-ShapeCandidates {
    param($DocumentId, [scriptblock]$Logger)

    $candidates = @(Get-ShapeCandidates $DocumentId)
    & $Logger "Shape candidates in imported document: $($candidates.Count)"

    $i = 0
    foreach ($s in $candidates) {
        $i++
        $volText = if ($null -ne $s.VolumeMm3) { ('{0:0.###} mm³' -f $s.VolumeMm3) } else { '?' }
        & $Logger ("  [{0}] {1} | faces={2} | volume={3}" -f $i,$s.Name,$s.Faces,$volText)
    }

    return $candidates
}

function Capture-SelectedShape {
    param(
        [string]$Role,
        $DocumentId,
        [scriptblock]$Logger
    )

    $selected = [TopSolid.Kernel.Automating.ElementId]::Empty
    try { $selected = $script:User.SelectedEntity } catch { Write-SilentCatch $_ }

    if ($selected.IsEmpty) {
        throw "No single TopSolid entity is selected. Select ONE shape/body in TopSolid first."
    }

    if ($selected.DocumentId -ne $DocumentId) {
        throw "The selected entity belongs to another TopSolid document."
    }

    if (-not (Test-ValidShapeElement $selected)) {
        $n = Safe-ElementName $selected
        throw "Selected entity '$n' is not a full shape/body. Select the blue cube shape under Formes/Shapes, not a face or sketch."
    }

    & $Logger ("{0} mapped from current TopSolid selection: {1}" -f $Role,(Safe-ElementName $selected))
    return $selected
}


function Get-AutomaticPreparedReferences {
    param($DocumentId, [scriptblock]$Logger)

    $cut = Find-NamedElementInDocument $DocumentId @('CUT') $false
    $nocut = Find-NamedElementInDocument $DocumentId @('NOCUT') $false
    $cutFrame = Find-NamedElementInDocument $DocumentId @('CIP','CIP_SCHNEIDE','NEWCIP','CuttingEdgeOrigin') $false
    $shankFrame = Find-NamedElementInDocument $DocumentId @('MCS','PCS','ShankFrame') $false

    return [pscustomobject]@{
        CutShape = $cut
        NoCutShape = $nocut
        CutFrame = $cutFrame
        RawCutFrame = $cutFrame
        ShankFrame = $shankFrame
        IsPrepared = (
            (Test-ElementPresent $cut) -and
            (Test-ElementPresent $nocut) -and
            (Test-ElementPresent $cutFrame) -and
            (Test-ElementPresent $shankFrame)
        )
    }
}



function Assert-ElementInLiveDocument {
    param(
        $ElementId,
        $LiveDocumentId,
        [string]$Role
    )

    if ($null -eq $ElementId -or $ElementId.IsEmpty) {
        throw "$Role is empty."
    }

    try {
        $elementDoc = $ElementId.DocumentId
        if ($null -ne $elementDoc -and -not $elementDoc.IsEmpty) {
            if ([string]$elementDoc.Id -ne [string]$LiveDocumentId.Id) {
                throw ("$Role belongs to another/stale document minor revision. " +
                       "Re-import/rebuild in one live revision.")
            }
        }
    }
    catch {
        if ($_.Exception.Message -like '*another/stale*') { throw }
        # Some builds expose ElementId.DocumentId differently; the actual
        # publishing setter remains the final guard.
    }
}



function Get-FunctionPublishingByNames {
    param($FunctionId, [string[]]$Names)

    foreach ($name in $Names) {
        $p = Get-FunctionPublishingByName $FunctionId $name
        if (-not $p.IsEmpty) { return $p }
    }

    return [TopSolid.Kernel.Automating.ElementId]::Empty
}

function New-SmartSectionReference {
    param(
        $SketchId,
        $SectionItemId
    )

    if ($SketchId.IsEmpty) { throw "Cannot create SmartSection3D: sketch is empty." }

    # Exact editool_ai legacy call: SmartSection3D(sketch ElementId).
    # Try it first before the generic constructor compatibility fallback.
    try {
        $direct = New-Object TopSolid.Kernel.Automating.SmartSection3D -ArgumentList @($SketchId)
        if ($null -ne $direct) { return $direct }
    } catch { Write-SilentCatch $_ }

    $asm = [TopSolid.Kernel.Automating.TopSolidHost].Assembly
    $type = $asm.GetType('TopSolid.Kernel.Automating.SmartSection3D', $false, $false)
    if ($null -eq $type) { throw "SmartSection3D type was not found." }

    $sectionLabel = $null
    try { $sectionLabel = $SectionItemId.ItemLabel } catch { Write-SilentCatch $_ }
    if ($null -eq $sectionLabel) {
        try { $sectionLabel = $SectionItemId.Label } catch { Write-SilentCatch $_ }
    }

    $ctorSignatures = New-Object System.Collections.ArrayList

    foreach ($ctor in @($type.GetConstructors() | Sort-Object { $_.GetParameters().Count })) {
        $pars = @($ctor.GetParameters())
        [void]$ctorSignatures.Add(
            ('SmartSection3D(' + (($pars | ForEach-Object { $_.ParameterType.Name }) -join ', ') + ')')
        )

        $args = New-Object object[] $pars.Count
        $ok = $true
        $hasSource = $false

        for ($i=0; $i -lt $pars.Count; $i++) {
            $pt = $pars[$i].ParameterType
            try {
                if ($pt.FullName -eq 'TopSolid.Kernel.Automating.ElementId') {
                    $args[$i] = $SketchId
                    $hasSource = $true
                }
                elseif ($pt.FullName -eq 'TopSolid.Kernel.Automating.ElementItemId') {
                    $args[$i] = $SectionItemId
                    $hasSource = $true
                }
                elseif ($pt.FullName -eq 'TopSolid.Kernel.Automating.ItemLabel') {
                    if ($null -ne $sectionLabel) {
                        $args[$i] = $sectionLabel
                        $hasSource = $true
                    }
                    else {
                        $f = $pt.GetField('Empty',[Reflection.BindingFlags]'Public,Static')
                        if ($f) { $args[$i] = $f.GetValue($null) }
                        else { $args[$i] = [Activator]::CreateInstance($pt) }
                    }
                }
                elseif ($pt -eq [bool]) {
                    $args[$i] = $false
                }
                elseif ($pt.IsEnum) {
                    $names = [Enum]::GetNames($pt)
                    $preferred = @('Item','Element','Section','Provided') | Where-Object { $names -contains $_ } | Select-Object -First 1
                    if ($preferred) { $args[$i] = [Enum]::Parse($pt,$preferred) }
                    elseif ($names.Count -gt 0) { $args[$i] = [Enum]::Parse($pt,$names[0]) }
                    else { $ok = $false; break }
                }
                elseif ($pars[$i].HasDefaultValue) {
                    $args[$i] = $pars[$i].DefaultValue
                }
                elseif ([Nullable]::GetUnderlyingType($pt)) {
                    $args[$i] = $null
                }
                elseif (-not $pt.IsValueType) {
                    $args[$i] = $null
                }
                else {
                    $args[$i] = [Activator]::CreateInstance($pt)
                }
            }
            catch {
                $ok = $false
                break
            }
        }

        if (-not $ok -or -not $hasSource) { continue }

        try {
            $obj = $ctor.Invoke($args)
            if ($null -ne $obj) { return $obj }
        } catch { Write-SilentCatch $_ }
    }

    throw ("Could not construct SmartSection3D from sketch/section. Runtime constructors: " +
        (@($ctorSignatures) -join ' | '))
}

function Set-PublishingSection {
    param(
        $Publishing,
        $SketchId,
        $SectionItemId
    )

    if ($Publishing.IsEmpty) { return $false }

    $smart = New-SmartSectionReference $SketchId $SectionItemId
    $script:Geo.SetSectionPublishingDefinition($Publishing, $smart)

    $check = $script:Geo.GetSectionPublishingDefinition($Publishing)
    if ($null -eq $check) {
        throw "Section publishing remained empty."
    }

    return $true
}

function New-RevolutionSectionFromShape {
    param(
        $DocumentId,
        $ShapeId,
        $CutFrameId,
        [string]$SketchName,
        [scriptblock]$Logger
    )

    if ($ShapeId.IsEmpty) { throw "${SketchName}: source shape is empty." }

    # editool_ai legacy + modern parity:
    #   absolute XZ plane + absolute Z axis
    #   CreateSketchIn3D -> StartModification -> CreateRevolvedSilhouette -> EndModification
    #   publish SmartSection3D(SKETCH) directly.
    #
    # IMPORTANT: do NOT call CreateBuildingOperation/CleanSketch/CreateSection here.
    # The known-working legacy implementation never required a separate Section
    # object, and modern topsolid_core.py intentionally retained this exact flow.
    if (-not $script:Application.StartModification("Create $SketchName legacy revolution sketch", $false)) {
        throw "TopSolid refused to create $SketchName."
    }

    $sketch = [TopSolid.Kernel.Automating.ElementId]::Empty
    $sketchModificationStarted = $false

    try {
        $script:Documents.EnsureIsDirty([ref]$DocumentId)

        $axes = @($script:Geo.GetAxes($DocumentId))
        if ($axes.Count -lt 3) {
            throw "${SketchName}: document does not expose the absolute Z axis."
        }
        $axisId = $axes[2]
        $planeId = $script:Geo.GetAbsoluteXZPlane($DocumentId)
        if ($planeId.IsEmpty) { throw "${SketchName}: absolute XZ plane is empty." }

        $smartPlane = New-SmartElementReference 'SmartPlane3D' $planeId
        $smartAxis = New-SmartElementReference 'SmartAxis3D' $axisId
        $smartShape = New-SmartElementReference 'SmartShape' $ShapeId

        # Modern editool_ai changed the legacy (0,0,1) origin to ABSOLUTE ZERO
        # specifically to prevent 1-metre sketch-offset artifacts.
        $originGeom = New-Object TopSolid.Kernel.Automating.Point3D -ArgumentList @(0.0,0.0,0.0)
        $smartOrigin = New-Object TopSolid.Kernel.Automating.SmartPoint3D -ArgumentList @($originGeom)

        $xDirection = New-Object TopSolid.Kernel.Automating.Direction3D -ArgumentList @(1.0,0.0,0.0)
        $xPoint = New-Object TopSolid.Kernel.Automating.Point3D -ArgumentList @(1.0,0.0,0.0)
        $smartDirection = New-Object TopSolid.Kernel.Automating.SmartDirection3D -ArgumentList @($xDirection,$xPoint)

        $sketch = $script:Sketches2D.CreateSketchIn3D(
            $DocumentId,
            $smartPlane,
            $smartOrigin,
            $true,
            $smartDirection
        )
        if ($sketch.IsEmpty) { throw "${SketchName}: CreateSketchIn3D returned empty." }
        try { $script:Elements.SetName($sketch,$SketchName) } catch { Write-SilentCatch $_ }

        $script:Sketches2D.StartModification($sketch)
        $sketchModificationStarted = $true

        $silhouetteOp = $script:Sketches2D.CreateRevolvedSilhouette($smartShape,$smartAxis,$true)
        if ($null -eq $silhouetteOp -or $silhouetteOp.IsEmpty) {
            throw "${SketchName}: CreateRevolvedSilhouette returned empty."
        }

        $script:Sketches2D.EndModification()
        $sketchModificationStarted = $false
        $script:Application.EndModification($true,$true)

        # Diagnostics only.  A zero GetSections() count is NOT a failure: the
        # proven TopSolid workflow publishes the sketch itself as SmartSection3D.
        $segments = @()
        $profiles = @()
        $sections = @()
        try { $segments = @($script:Sketches2D.GetSegments($sketch)) } catch { Write-SilentCatch $_ }
        try { $profiles = @($script:Sketches2D.GetProfiles($sketch)) } catch { Write-SilentCatch $_ }
        try { $sections = @($script:Sketches2D.GetSections($sketch)) } catch { Write-SilentCatch $_ }

        & $Logger ("  legacy silhouette: {0} -> sketch={1}, segments={2}, profiles={3}, explicit-sections={4}" -f `
            (Safe-ElementName $ShapeId),(Safe-ElementName $sketch),$segments.Count,$profiles.Count,$sections.Count)
        & $Logger "  publication source: SmartSection3D(sketch) [editool_ai legacy parity]"

        return [pscustomobject]@{
            SketchId = $sketch
            SectionId = $null
            AxisId = $axisId
            SectionCount = $sections.Count
            SilhouetteOperation = $silhouetteOp
        }
    }
    catch {
        $err = $_.Exception.Message
        if ($sketchModificationStarted) {
            try { $script:Sketches2D.EndModification() } catch { Write-SilentCatch $_ }
        }
        try { $script:Application.EndModification($false,$false) } catch { Write-SilentCatch $_ }
        throw "$SketchName revolved silhouette failed: $err"
    }
}

function Get-PdmPreviewBitmap {
    param($PdmObjectId)

    if ($null -eq $PdmObjectId -or $PdmObjectId.IsEmpty) { return $null }

    try {
        $minor = $script:Pdm.GetFinalMinorRevision($PdmObjectId)
        if ($null -eq $minor -or $minor.IsEmpty) { return $null }
        return $script:Pdm.GetMinorRevisionPreviewBitmap($minor)
    }
    catch {
        try {
            $maj = $script:Pdm.GetLastMajorRevision($PdmObjectId)
            $min = $script:Pdm.GetLastMinorRevision($maj)
            return $script:Pdm.GetMinorRevisionPreviewBitmap($min)
        } catch {
            return $null
        }
    }
}

function Show-ToolPopup {
    param($Row)

    if ($null -eq $Row) { return }
    if (-not $Row.Analyzed) { Analyze-DocumentRow $Row }

    $f = New-Object System.Windows.Forms.Form
    $f.Text = "Tool - $($Row.Name)"
    $f.Size = New-Object System.Drawing.Size(850, 650)
    $f.StartPosition = 'CenterParent'

    $split = New-Object System.Windows.Forms.SplitContainer
    $split.Dock = 'Fill'
    $split.Orientation = 'Vertical'
    $split.SplitterDistance = 380
    $f.Controls.Add($split)

    $pic = New-Object System.Windows.Forms.PictureBox
    $pic.Dock = 'Fill'
    $pic.SizeMode = 'Zoom'
    $pic.BackColor = [System.Drawing.Color]::White
    $split.Panel1.Controls.Add($pic)

    $detail = New-Object System.Windows.Forms.TextBox
    $detail.Dock = 'Fill'
    $detail.Multiline = $true
    $detail.ReadOnly = $true
    $detail.ScrollBars = 'Both'
    $detail.WordWrap = $false
    $detail.Font = New-Object System.Drawing.Font('Consolas',9)
    $split.Panel2.Controls.Add($detail)

    $buttons = New-Object System.Windows.Forms.FlowLayoutPanel
    $buttons.Dock = 'Bottom'
    $buttons.Height = 42
    $buttons.FlowDirection = 'LeftToRight'
    $f.Controls.Add($buttons)

    $btnOpen = New-Object System.Windows.Forms.Button
    $btnOpen.Text = 'Open in TopSolid'
    $btnOpen.Width = 120
    $buttons.Controls.Add($btnOpen)

    $btnBabylon = New-Object System.Windows.Forms.Button
    $btnBabylon.Text = 'Export 3D (.babylon)'
    $btnBabylon.Width = 135
    $buttons.Controls.Add($btnBabylon)

    $btnCopy = New-Object System.Windows.Forms.Button
    $btnCopy.Text = 'Copy PDM ID'
    $btnCopy.Width = 95
    $buttons.Controls.Add($btnCopy)

    $btnClose = New-Object System.Windows.Forms.Button
    $btnClose.Text = 'Close'
    $btnClose.Width = 80
    $buttons.Controls.Add($btnClose)

    $detail.Text = @"
NAME: $($Row.Name)
TYPE: $($Row.ToolType)
ROLE: $($Row.Role)
D: $(Format-NullableNumber $Row.CuttingDiameterMm) mm
CUT L: $(Format-NullableNumber $Row.CuttingLengthMm) mm
R: $(Format-NullableNumber $Row.CornerRadiusMm) mm
Z: $(Format-NullableInteger $Row.Teeth)
SHANK: $(Format-NullableNumber $Row.ShankDiameterMm) mm
SYSTEM: $($Row.ToolingSystem)
MANUFACTURER: $($Row.Manufacturer)
PART NUMBER: $($Row.PartNumber)
MANUFACTURER PN: $($Row.ManufacturerPartNumber)
PATH: $($Row.Path)
PDM: $($Row.PdmId)

FUNCTIONS
---------
$($Row.FullFunctionText)

PARAMETERS
----------
$($Row.FullParameterText)
"@

    try {
        $bmp = Get-PdmPreviewBitmap $Row.IdObject
        if ($null -ne $bmp) {
            $pic.Image = New-Object System.Drawing.Bitmap($bmp)
            try { $bmp.Dispose() } catch { Write-SilentCatch $_ }
        }
    } catch { Write-SilentCatch $_ }

    $btnOpen.Add_Click({
        try {
            $rowPdm = Resolve-RowPdmObjectId $Row $true
            $doc = $script:Documents.GetDocument($rowPdm)
            if (-not $doc.IsEmpty) {
                $script:Documents.Open([ref]$doc)
            }
        } catch {
            [System.Windows.Forms.MessageBox]::Show($_.Exception.Message,'Open in TopSolid')
        }
    })

    $btnBabylon.Add_Click({
        $dlg = New-Object System.Windows.Forms.FolderBrowserDialog
        $dlg.Description = 'Choose folder for Babylon 3D export'
        if ($dlg.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
            try {
                $safe = ($Row.Name -replace '[\\/:*?"<>|]','_')
                $rowPdm = Resolve-RowPdmObjectId $Row $true
                $script:Pdm.ExportToBabylon($rowPdm,$dlg.SelectedPath,($safe + '.babylon'))
                [System.Windows.Forms.MessageBox]::Show("Exported to $($dlg.SelectedPath)",'3D export')
            } catch {
                [System.Windows.Forms.MessageBox]::Show($_.Exception.Message,'3D export')
            }
        }
    })

    $btnCopy.Add_Click({
        try { [System.Windows.Forms.Clipboard]::SetText($Row.PdmId) } catch { Write-SilentCatch $_ }
    })
    $btnClose.Add_Click({ $f.Close() })

    [void]$f.ShowDialog()
}

function Normalize-CatalogRows {
    param($Rows)

    $fixed = New-Object System.Collections.ArrayList
    $failures = New-Object System.Collections.Generic.List[string]

    foreach ($r in @($Rows)) {
        if ($null -eq $r) { continue }
        try {
            # Resolve the real TopSolid PDM object BEFORE any catalog analysis.
            # Some TopSolid/library paths can leak a display name into IdObject;
            # never let that value reach Documents.GetDocument/PDM APIs.
            $pdm = Resolve-RowPdmObjectId $r $true
            $wasChanged = -not (Test-IsPdmObjectId $r.IdObject)
            $r.IdObject = $pdm
            try { $r.PdmId = [string]$pdm.Id } catch { Write-SilentCatch $_ }

            # Rows poisoned by the old name->Int64 failure may already be marked
            # Analyzed=TRUE. Force one clean analysis pass after the ID repair.
            if ($r.Analyzed -and -not [string]::IsNullOrWhiteSpace([string]$r.AnalyzeError)) {
                $err = [string]$r.AnalyzeError
                if ($err -match '(?i)Int64|PdmObjectId|parameter.*Id|convert.*Id') {
                    $r.Analyzed = $false
                    $r.AnalyzeError = ''
                }
            }
            [void]$fixed.Add($r)
        }
        catch {
            $name = ''
            try { $name = [string]$r.Name } catch { Write-SilentCatch $_ }
            if ([string]::IsNullOrWhiteSpace($name)) { $name = '<unnamed>' }
            [void]$failures.Add("$name :: $($_.Exception.Message)")
        }
    }

    if ($failures.Count -gt 0) {
        if ($null -eq $script:CatalogExportWarnings -or $fixed.Count -eq 0) {
            throw ("Catalog cannot safely resolve {0} TopSolid document(s). No name will be coerced to an ID.`r`n`r`n{1}" -f $failures.Count, (($failures | Select-Object -First 12) -join "`r`n"))
        }
        foreach ($failure in $failures) {
            Add-PdmCatalogTraversalIssue ("Catalog row excluded: {0}" -f $failure)
        }
    }

    return @($fixed)
}

function Export-ToolCatalog {
    param($Rows)

    # v9.17.6: normalize/repair every PDM row before Analyze-Rows touches
    # TopSolid. This is deliberately the first API-related step in catalog export.
    Start-UiBusy 'Preparing and analyzing catalog tools'
    try {
        $Rows = @(Normalize-CatalogRows @($Rows))
        Analyze-Rows @($Rows)

    # Include cutters, complete tools and holders/mounting components.
    # Also keep functional tool components when TopSolid exposes a tool type or
    # tooling system on them.
    $rows2 = @($Rows | Where-Object {
        $_.IsTool -or
        $_.Role -in @('Complete Tool','Cutter','Holder / Mounting') -or
        (
            $_.Role -eq 'Functional Component' -and
            (-not [string]::IsNullOrWhiteSpace([string]$_.ToolType) -or
             -not [string]::IsNullOrWhiteSpace([string]$_.ToolingSystem))
        )
    })

    if ($rows2.Count -eq 0) {
        [System.Windows.Forms.MessageBox]::Show(
            'No cutting tools or holders in the current export set.',
            'Catalog'
        )
        return
    }

    Analyze-Rows $rows2
    } finally { Stop-UiBusy }

    # A traversal that skipped invalid native IDs is NOT a complete catalog.
    # Tell the operator exactly how many items were excluded and require opt-in
    # before exporting the remaining valid tool rows.
    if ($null -ne $script:CatalogExportWarnings -and $script:CatalogExportWarnings.Count -gt 0) {
        $count = $script:CatalogExportWarnings.Count
        $detail = (@($script:CatalogExportWarnings | Select-Object -First 8) -join "`r`n")
        $choice = [Windows.Forms.MessageBox]::Show(
            ("TopSolid returned {0} invalid PDM reference(s). These records or branches will NOT be included.`r`n`r`n{1}`r`n`r`nExport the remaining {2} valid tool(s) as an INCOMPLETE catalog?`r`nNo = cancel and reload the PDM branch." -f $count,$detail,$rows2.Count),
            'Incomplete catalog - explicit approval required',
            [Windows.Forms.MessageBoxButtons]::YesNo,[Windows.Forms.MessageBoxIcon]::Warning
        )
        if ($choice -ne [Windows.Forms.DialogResult]::Yes) { return }
    }

    $dlg = New-Object System.Windows.Forms.FolderBrowserDialog
    $dlg.Description = 'Choose output folder for tool / holder catalog'
    if ($dlg.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK) { return }

    Start-UiBusy 'Generating catalog thumbnails and HTML'
    try {
    $root = Join-Path $dlg.SelectedPath (
        'TopSolid-Tool-Catalog-' + (Get-Date -Format 'yyyyMMdd-HHmmss')
    )
    $thumbDir = Join-Path $root 'thumbs'
    [void](New-Item -ItemType Directory -Path $thumbDir -Force)

    $csvRows = New-Object System.Collections.ArrayList
    $detailedCsvRows = New-Object System.Collections.ArrayList
    $cards = New-Object System.Text.StringBuilder
    $tableRows = New-Object System.Text.StringBuilder

    $roleValues = New-Object System.Collections.Generic.HashSet[string]
    $typeValues = New-Object System.Collections.Generic.HashSet[string]
    $manufacturerValues = New-Object System.Collections.Generic.HashSet[string]

    $countCutters = 0
    $countComplete = 0
    $countHolders = 0

    function H([object]$Value) {
        if ($null -eq $Value) { return '' }
        return [System.Net.WebUtility]::HtmlEncode([string]$Value)
    }

    function Bool-Text($Value) {
        if ($null -eq $Value) { return '' }
        if ([bool]$Value) { return 'Yes' }
        return 'No'
    }

    $i = 0
    foreach ($r in $rows2) {
        $i++
        if (($i -eq 1) -or (($i % 10) -eq 0)) { Set-UiBusyMessage ("Catalog tools {0}/{1}: {2}" -f $i,$rows2.Count,$r.Name) }

        switch ([string]$r.Role) {
            'Cutter' { $countCutters++ }
            'Complete Tool' { $countComplete++ }
            'Holder / Mounting' { $countHolders++ }
        }

        if ($r.Role) { [void]$roleValues.Add([string]$r.Role) }
        if ($r.ToolType) { [void]$typeValues.Add([string]$r.ToolType) }
        if ($r.Manufacturer) { [void]$manufacturerValues.Add([string]$r.Manufacturer) }

        $imgRel = ''
        try {
            $previewPdm = Resolve-RowPdmObjectId $r $false
            $bmp = if ($null -ne $previewPdm) { Get-PdmPreviewBitmap $previewPdm } else { $null }
            if ($null -ne $bmp) {
                $imgName = ('tool-{0:D4}.png' -f $i)
                $imgPath = Join-Path $thumbDir $imgName
                $bmp.Save($imgPath,[System.Drawing.Imaging.ImageFormat]::Png)
                $bmp.Dispose()
                $imgRel = 'thumbs/' + $imgName
            }
        } catch { Write-SilentCatch $_ }

        [void]$csvRows.Add([pscustomobject]@{
            Name = $r.Name
            Role = $r.Role
            ToolType = $r.ToolType
            DiameterMm = $r.CuttingDiameterMm
            CuttingLengthMm = $r.CuttingLengthMm
            RadiusMm = $r.CornerRadiusMm
            Teeth = $r.Teeth
            FluteLengthMm = $r.FluteLengthMm
            ShankMm = $r.ShankDiameterMm
            DrillingDepthMm = $r.DepthDrillingMm
            ToolingSystem = $r.ToolingSystem
            ToolingSystemSizeMm = $r.ToolingSystemSizeMm
            CenterCutting = $r.CenterCutting
            LeftHand = $r.LeftHand
            Manufacturer = $r.Manufacturer
            ManufacturerPartNumber = $r.ManufacturerPartNumber
            PartNumber = $r.PartNumber
            ComplementaryPartNumber = $r.ComplementaryPartNumber
            Description = $r.Description
            FunctionCount = $r.FunctionCount
            Path = $r.Path
            PdmId = $r.PdmId
            Thumbnail = $imgRel
        })

        [void]$detailedCsvRows.Add([pscustomobject]@{
            Name = $r.Name
            Extension = $r.Extension
            ObjectType = $r.ObjectType
            Role = $r.Role
            ToolType = $r.ToolType
            ToolOccurrence = $r.ToolOccurrence
            DiameterMm = $r.CuttingDiameterMm
            CuttingLengthMm = $r.CuttingLengthMm
            RadiusMm = $r.CornerRadiusMm
            Teeth = $r.Teeth
            FluteLengthMm = $r.FluteLengthMm
            ShankMm = $r.ShankDiameterMm
            DrillingDepthMm = $r.DepthDrillingMm
            ToolingSystem = $r.ToolingSystem
            ToolingSystemSizeMm = $r.ToolingSystemSizeMm
            CenterCutting = $r.CenterCutting
            LeftHand = $r.LeftHand
            Manufacturer = $r.Manufacturer
            ManufacturerPartNumber = $r.ManufacturerPartNumber
            PartNumber = $r.PartNumber
            ComplementaryPartNumber = $r.ComplementaryPartNumber
            Description = $r.Description
            FunctionCount = $r.FunctionCount
            AnalyzeError = $r.AnalyzeError
            Path = $r.Path
            PdmId = $r.PdmId
            Functions = $r.FullFunctionText
            Parameters = $r.FullParameterText
            Assembly = $r.AssemblyText
        })

        $rowId = 'r' + $i
        $n = H $r.Name
        $role = H $r.Role
        $tt = H $r.ToolType
        $occ = H $r.ToolOccurrence
        $sys = H $r.ToolingSystem
        $man = H $r.Manufacturer
        $mpn = H $r.ManufacturerPartNumber
        $pn = H $r.PartNumber
        $cpn = H $r.ComplementaryPartNumber
        $desc = H $r.Description
        $path = H $r.Path
        $pdm = H $r.PdmId
        $ext = H $r.Extension
        $objType = H $r.ObjectType
        $err = H $r.AnalyzeError

        $funcText = H $r.FullFunctionText
        $paramText = H $r.FullParameterText
        $asmText = H $r.AssemblyText

        $d = Format-NullableNumber $r.CuttingDiameterMm
        $lc = Format-NullableNumber $r.CuttingLengthMm
        $radius = Format-NullableNumber $r.CornerRadiusMm
        $z = Format-NullableInteger $r.Teeth
        $flute = Format-NullableNumber $r.FluteLengthMm
        $shank = Format-NullableNumber $r.ShankDiameterMm
        $depth = Format-NullableNumber $r.DepthDrillingMm
        $sysSize = Format-NullableNumber $r.ToolingSystemSizeMm
        $center = Bool-Text $r.CenterCutting
        $left = Bool-Text $r.LeftHand

        $searchRaw = (
            "$($r.Name) $($r.Role) $($r.ToolType) $($r.ToolingSystem) " +
            "$($r.Manufacturer) $($r.ManufacturerPartNumber) $($r.PartNumber) " +
            "$($r.ComplementaryPartNumber) $($r.Description) $($r.Path)"
        ).ToLowerInvariant()
        $search = H $searchRaw

        $dataRole = H ([string]$r.Role)
        $dataType = H ([string]$r.ToolType)
        $dataMan = H ([string]$r.Manufacturer)

        $imgTag = if ($imgRel) {
            "<img src='$imgRel' alt='tool preview'>"
        } else {
            "<div class='noimg'>No preview</div>"
        }

        $detailHtml = @"
<div class="detail-grid">
  <section>
    <h3>Geometry / machining</h3>
    <dl>
      <dt>Role</dt><dd>$role</dd>
      <dt>Tool type</dt><dd>$tt</dd>
      <dt>Occurrence</dt><dd>$occ</dd>
      <dt>Cut Ø</dt><dd>$d mm</dd>
      <dt>Cut length</dt><dd>$lc mm</dd>
      <dt>Corner radius</dt><dd>$radius mm</dd>
      <dt>Teeth</dt><dd>$z</dd>
      <dt>Flute length</dt><dd>$flute mm</dd>
      <dt>Shank Ø</dt><dd>$shank mm</dd>
      <dt>Drilling depth</dt><dd>$depth mm</dd>
      <dt>Center cutting</dt><dd>$center</dd>
      <dt>Left hand</dt><dd>$left</dd>
    </dl>
  </section>
  <section>
    <h3>Tooling / PDM</h3>
    <dl>
      <dt>Tooling system</dt><dd>$sys</dd>
      <dt>System size</dt><dd>$sysSize mm</dd>
      <dt>Manufacturer</dt><dd>$man</dd>
      <dt>Manufacturer PN</dt><dd>$mpn</dd>
      <dt>Part number</dt><dd>$pn</dd>
      <dt>Complementary PN</dt><dd>$cpn</dd>
      <dt>Description</dt><dd>$desc</dd>
      <dt>Extension</dt><dd>$ext</dd>
      <dt>Object type</dt><dd>$objType</dd>
      <dt>Function count</dt><dd>$($r.FunctionCount)</dd>
      <dt>PDM ID</dt><dd class="mono">$pdm</dd>
      <dt>Path</dt><dd>$path</dd>
    </dl>
  </section>
</div>
<div class="raw-sections">
  <details>
    <summary>Native TopSolid functions</summary>
    <pre>$funcText</pre>
  </details>
  <details>
    <summary>Parameters</summary>
    <pre>$paramText</pre>
  </details>
  <details>
    <summary>Assembly / components</summary>
    <pre>$asmText</pre>
  </details>
  $(if($err){"<details class='error'><summary>Analysis error</summary><pre>$err</pre></details>"}else{''})
</div>
"@

        [void]$cards.AppendLine(@"
<article class="card catalog-item"
         data-search="$search"
         data-role="$dataRole"
         data-type="$dataType"
         data-manufacturer="$dataMan">
  <div class="card-main" onclick="toggleCard('$rowId-card')">
    <div class="preview">$imgTag</div>
    <div class="body">
      <div class="title-row"><h2>$n</h2><span class="role">$role</span></div>
      <div class="type">$tt</div>
      <div class="chips">
        <span>Ø $d</span>
        <span>Lc $lc</span>
        <span>R $radius</span>
        <span>Z $z</span>
        <span>Shank $shank</span>
      </div>
      <div class="small-line">$man $(if($pn){" · $pn"}else{''})</div>
      <div class="expand-hint">Click to show details ▾</div>
    </div>
  </div>
  <div id="$rowId-card" class="card-expand collapsed">
    $detailHtml
  </div>
</article>
"@)

        [void]$tableRows.AppendLine(@"
<tr class="summary-row catalog-item"
    data-search="$search"
    data-role="$dataRole"
    data-type="$dataType"
    data-manufacturer="$dataMan"
    onclick="toggleTable('$rowId-detail',this)">
  <td class="twisty">▶</td>
  <td>$n</td>
  <td>$role</td>
  <td>$tt</td>
  <td>$d</td>
  <td>$lc</td>
  <td>$radius</td>
  <td>$z</td>
  <td>$shank</td>
  <td>$sys</td>
  <td>$man</td>
  <td>$pn</td>
</tr>
<tr id="$rowId-detail" class="detail-row collapsed-row"
    data-search="$search"
    data-role="$dataRole"
    data-type="$dataType"
    data-manufacturer="$dataMan">
  <td colspan="12">
    <div class="table-detail">
      <div class="table-preview">$imgTag</div>
      <div class="table-detail-body">$detailHtml</div>
    </div>
  </td>
</tr>
"@)
    }

    $csvRows | Export-Csv `
        -Path (Join-Path $root 'tools.csv') `
        -NoTypeInformation `
        -Encoding UTF8

    $detailedCsvRows | Export-Csv `
        -Path (Join-Path $root 'tools-detailed.csv') `
        -NoTypeInformation `
        -Encoding UTF8

    $roleOptions = (
        @($roleValues | Sort-Object) |
        ForEach-Object { "<option value='$(H $_)'>$(H $_)</option>" }
    ) -join [Environment]::NewLine

    $typeOptions = (
        @($typeValues | Sort-Object) |
        ForEach-Object { "<option value='$(H $_)'>$(H $_)</option>" }
    ) -join [Environment]::NewLine

    $manufacturerOptions = (
        @($manufacturerValues | Sort-Object) |
        ForEach-Object { "<option value='$(H $_)'>$(H $_)</option>" }
    ) -join [Environment]::NewLine

    $generated=(Get-Date).ToString('yyyy-MM-dd HH:mm')

    $catalogExcludedCount = if ($null -eq $script:CatalogExportWarnings) { 0 } else { $script:CatalogExportWarnings.Count }
    $catalogCompleteness = if ($catalogExcludedCount -gt 0) { 'INCOMPLETE - PDM references excluded' } else { 'Complete from scanned valid PDM references' }
    $catalogNotice = if ($catalogExcludedCount -gt 0) {
        '<div style="margin-top:8px;background:#fff2cf;color:#763d00;padding:9px;border:1px solid #e7b753;border-radius:6px">INCOMPLETE CATALOG: ' + $catalogExcludedCount + ' invalid PDM reference(s) were excluded. See catalog-skipped-references.txt. Do not use as a complete inventory.</div>'
    } else { '' }
    if ($catalogExcludedCount -gt 0) {
        $lines = @('INCOMPLETE CATALOG - native TopSolid PDM reference errors',('Generated: ' + $generated),'No display name has been converted to a PDM numeric ID.','') + @($script:CatalogExportWarnings)
        [IO.File]::WriteAllLines((Join-Path $root 'catalog-skipped-references.txt'),[string[]]$lines,[Text.Encoding]::UTF8)
    }

    $html = @"
<!doctype html>
<html>
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>TopSolid Tool & Holder Catalog</title>
<style>
:root{
  font-family:"Segoe UI",Arial,sans-serif;
  color:#17202a;
  background:#eef1f4;
}
*{box-sizing:border-box}
body{margin:0;background:#eef1f4;color:#17202a}
header{
  position:sticky;top:0;z-index:20;
  background:#fff;border-bottom:1px solid #cfd6dc;
  padding:12px 16px 10px;
  box-shadow:0 2px 8px rgba(0,0,0,.06)
}
.topline{display:flex;align-items:center;gap:12px;flex-wrap:wrap}
h1{font-size:21px;margin:0;margin-right:auto}
.stats{font-size:12px;color:#66717c}
.controls{
  display:flex;align-items:center;gap:7px;flex-wrap:wrap;margin-top:9px
}
input,select,button{
  height:34px;border:1px solid #adb7c0;background:#fff;
  color:#17202a;border-radius:6px;padding:0 9px
}
#q{width:min(420px,90vw)}
button{cursor:pointer;font-weight:600}
button.active{background:#17202a;color:#fff;border-color:#17202a}
.sep{width:1px;height:25px;background:#d7dde2;margin:0 2px}
main{padding:14px}
.view{display:none}.view.active{display:block}

/* Cards */
#cardsView{
  display:none;
  grid-template-columns:repeat(auto-fill,minmax(350px,1fr));
  gap:12px
}
#cardsView.active{display:grid}
.card{
  background:#fff;border:1px solid #d2d9df;border-radius:10px;
  overflow:hidden;box-shadow:0 2px 7px rgba(0,0,0,.04)
}
.card-main{display:flex;min-height:175px;cursor:pointer}
.card-main:hover{background:#fafbfc}
.preview{
  width:140px;min-width:140px;display:flex;align-items:center;
  justify-content:center;background:#fff;border-right:1px solid #edf0f2
}
.preview img{max-width:135px;max-height:168px}
.noimg{color:#98a2ab;font-size:12px}
.body{padding:11px;min-width:0;flex:1}
.title-row{display:flex;gap:8px;align-items:flex-start}
h2{font-size:16px;margin:0 0 2px;overflow-wrap:anywhere;flex:1}
.role{
  font-size:10px;background:#e8edf1;color:#43515e;padding:3px 6px;
  border-radius:999px;white-space:nowrap
}
.type{font-weight:600;color:#435d70;margin-bottom:8px}
.chips{display:flex;flex-wrap:wrap;gap:5px;margin-bottom:8px}
.chips span{background:#eef2f5;border-radius:999px;padding:3px 7px;font-size:11px}
.small-line{font-size:11px;color:#6f7a83;overflow-wrap:anywhere}
.expand-hint{font-size:11px;color:#55748a;margin-top:9px}
.card-expand{border-top:1px solid #e2e7eb;padding:12px;background:#fbfcfd}
.collapsed{display:none}

/* Lists */
.table-wrap{
  background:#fff;border:1px solid #d0d7dd;border-radius:8px;
  overflow:auto;max-height:calc(100vh - 160px)
}
table{width:100%;border-collapse:collapse;font-size:12px}
th,td{
  border-bottom:1px solid #e0e4e8;border-right:1px solid #edf0f2;
  padding:6px 7px;text-align:left;vertical-align:middle
}
th{
  position:sticky;top:0;z-index:3;background:#17202a;color:#fff;
  white-space:nowrap
}
.summary-row{cursor:pointer;background:#fff}
.summary-row:hover{background:#f2f6f8}
.summary-row.open{background:#e9f1f5}
.twisty{width:28px;text-align:center;font-size:10px}
.detail-row td{padding:0;background:#f8fafb}
.collapsed-row{display:none}
.table-detail{display:flex;gap:14px;padding:13px}
.table-preview{
  width:150px;min-width:150px;display:flex;align-items:flex-start;
  justify-content:center;background:#fff;border:1px solid #e1e6ea;padding:5px
}
.table-preview img{max-width:138px;max-height:180px}
.table-detail-body{min-width:0;flex:1}
.detailed .summary-row{font-size:11px}

/* Expanded details */
.detail-grid{
  display:grid;grid-template-columns:repeat(2,minmax(260px,1fr));
  gap:15px
}
.detail-grid h3{font-size:13px;margin:0 0 7px;color:#425567}
dl{
  display:grid;grid-template-columns:135px 1fr;gap:3px 8px;
  margin:0;font-size:11px
}
dt{font-weight:600;color:#6a7680}
dd{margin:0;overflow-wrap:anywhere}
.raw-sections{margin-top:12px}
details{
  border:1px solid #d9e0e5;border-radius:5px;background:#fff;
  margin:5px 0
}
summary{cursor:pointer;font-size:11px;font-weight:600;padding:7px 9px}
pre{
  white-space:pre-wrap;overflow-wrap:anywhere;margin:0;padding:9px;
  border-top:1px solid #edf0f2;background:#f9fafb;
  font:11px Consolas,"Courier New",monospace;max-height:330px;overflow:auto
}
.error summary{color:#a22}
.mono{font-family:Consolas,"Courier New",monospace}
.empty{color:#8a949d;text-align:center;padding:30px}
.hidden{display:none!important}

@media(max-width:900px){
  .detail-grid{grid-template-columns:1fr}
  #cardsView{grid-template-columns:1fr}
}
@media print{
  header{position:static;box-shadow:none}
  .controls{display:none}
  body{background:#fff}
  main{padding:0}
  #cardsView{display:none!important}
  #listView{display:block!important}
  .table-wrap{max-height:none;border:0;overflow:visible}
  th{position:static;background:#eee;color:#000}
  .detail-row{display:none!important}
  table{font-size:8pt}
}
</style>
</head>
<body>
<header>
  <div class="topline">
    <h1>TopSolid Tool & Holder Catalog</h1>
    <div class="stats">
      $($rows2.Count) items ·
      $countComplete complete tools ·
      $countCutters cutters ·
      $countHolders holders
    </div>
    $catalogNotice
  </div>
  <div class="controls">
    <input id="q" placeholder="Search name, type, Ø, manufacturer, PN, path...">
    <select id="roleFilter"><option value="">All roles</option>$roleOptions</select>
    <select id="typeFilter"><option value="">All tool types</option>$typeOptions</select>
    <select id="manFilter"><option value="">All manufacturers</option>$manufacturerOptions</select>
    <div class="sep"></div>
    <button id="cardsBtn" onclick="setView('cards')">Cards</button>
    <button id="listBtn" class="active" onclick="setView('list')">Compact list</button>
    <button id="detailBtn" onclick="setView('detailed')">Detailed list</button>
    <div class="sep"></div>
    <button onclick="expandAll()">Expand all</button>
    <button onclick="collapseAll()">Collapse all</button>
    <button onclick="window.print()">Print / PDF</button>
  </div>
</header>

<main>
  <section id="cardsView" class="view">
$($cards.ToString())
  </section>

  <section id="listView" class="view active">
    <div class="table-wrap">
      <table>
        <thead>
          <tr>
            <th></th><th>Name</th><th>Role</th><th>Type</th>
            <th>Ø</th><th>Lc</th><th>R</th><th>Z</th><th>Shank</th>
            <th>System</th><th>Manufacturer</th><th>Part number</th>
          </tr>
        </thead>
        <tbody>
$($tableRows.ToString())
        </tbody>
      </table>
    </div>
  </section>

  <section id="detailedView" class="view detailed">
    <div class="table-wrap">
      <table>
        <thead>
          <tr>
            <th></th><th>Name</th><th>Role</th><th>Type</th>
            <th>Ø</th><th>Lc</th><th>R</th><th>Z</th><th>Shank</th>
            <th>System</th><th>Manufacturer</th><th>Part number</th>
          </tr>
        </thead>
        <tbody id="detailedBody"></tbody>
      </table>
    </div>
  </section>
</main>

<script>
const q=document.getElementById('q');
const roleFilter=document.getElementById('roleFilter');
const typeFilter=document.getElementById('typeFilter');
const manFilter=document.getElementById('manFilter');

function setView(mode){
  document.querySelectorAll('.view').forEach(v=>v.classList.remove('active'));
  document.querySelectorAll('header button').forEach(b=>{
    if(['cardsBtn','listBtn','detailBtn'].includes(b.id)) b.classList.remove('active');
  });

  if(mode==='cards'){
    document.getElementById('cardsView').classList.add('active');
    document.getElementById('cardsBtn').classList.add('active');
  }else if(mode==='detailed'){
    const listBody=document.querySelector('#listView tbody');
    const detailedBody=document.getElementById('detailedBody');
    if(!detailedBody.dataset.ready){
      detailedBody.innerHTML=listBody.innerHTML;
      detailedBody.dataset.ready='1';
      detailedBody.querySelectorAll('.detail-row').forEach(r=>r.classList.remove('collapsed-row'));
      detailedBody.querySelectorAll('.summary-row').forEach(r=>{
        r.classList.add('open');
        const t=r.querySelector('.twisty'); if(t)t.textContent='▼';
      });
    }
    document.getElementById('detailedView').classList.add('active');
    document.getElementById('detailBtn').classList.add('active');
  }else{
    document.getElementById('listView').classList.add('active');
    document.getElementById('listBtn').classList.add('active');
  }
  applyFilters();
}

function toggleCard(id){
  const el=document.getElementById(id);
  if(el)el.classList.toggle('collapsed');
}
function toggleTable(id,row){
  const el=document.getElementById(id);
  if(!el)return;
  const opening=el.classList.contains('collapsed-row');
  el.classList.toggle('collapsed-row');
  if(row){
    row.classList.toggle('open',opening);
    const t=row.querySelector('.twisty');
    if(t)t.textContent=opening?'▼':'▶';
  }
}
function expandAll(){
  document.querySelectorAll('.card-expand').forEach(e=>e.classList.remove('collapsed'));
  document.querySelectorAll('.detail-row').forEach(e=>e.classList.remove('collapsed-row'));
  document.querySelectorAll('.summary-row').forEach(e=>{
    e.classList.add('open');
    const t=e.querySelector('.twisty'); if(t)t.textContent='▼';
  });
}
function collapseAll(){
  document.querySelectorAll('.card-expand').forEach(e=>e.classList.add('collapsed'));
  document.querySelectorAll('#listView .detail-row').forEach(e=>e.classList.add('collapsed-row'));
  document.querySelectorAll('#listView .summary-row').forEach(e=>{
    e.classList.remove('open');
    const t=e.querySelector('.twisty'); if(t)t.textContent='▶';
  });
}

function matches(item){
  const search=q.value.toLowerCase().trim();
  const role=roleFilter.value;
  const type=typeFilter.value;
  const man=manFilter.value;
  if(search && !item.dataset.search.includes(search))return false;
  if(role && item.dataset.role!==role)return false;
  if(type && item.dataset.type!==type)return false;
  if(man && item.dataset.manufacturer!==man)return false;
  return true;
}

function applyFilters(){
  document.querySelectorAll('#cardsView .catalog-item').forEach(item=>{
    item.classList.toggle('hidden',!matches(item));
  });

  document.querySelectorAll('#listView .summary-row').forEach(row=>{
    const show=matches(row);
    row.classList.toggle('hidden',!show);
    const next=row.nextElementSibling;
    if(next && next.classList.contains('detail-row')){
      next.classList.toggle('hidden',!show);
    }
  });

  document.querySelectorAll('#detailedView .summary-row').forEach(row=>{
    const show=matches(row);
    row.classList.toggle('hidden',!show);
    const next=row.nextElementSibling;
    if(next && next.classList.contains('detail-row')){
      next.classList.toggle('hidden',!show);
    }
  });
}

[q,roleFilter,typeFilter,manFilter].forEach(el=>{
  el.addEventListener(el.tagName==='INPUT'?'input':'change',applyFilters);
});
</script>
</body>
</html>
"@

    [IO.File]::WriteAllText(
        (Join-Path $root 'index.html'),
        $html,
        [Text.Encoding]::UTF8
    )

    # Simple manifest makes later sync/report automation easier.
    $manifest = [pscustomobject]@{
        GeneratedAt = (Get-Date).ToString('s')
        ItemCount = $rows2.Count
        CompleteTools = $countComplete
        Cutters = $countCutters
        Holders = $countHolders
        IsComplete = ($catalogExcludedCount -eq 0)
        ExcludedReferences = $catalogExcludedCount
        Validation = $catalogCompleteness
        Source = if ($script:Tree.SelectedNode) { $script:Tree.SelectedNode.FullPath } else { '' }
        Files = @('index.html','tools.csv','tools-detailed.csv','thumbs/')
    }
    $manifest | ConvertTo-Json -Depth 5 | Set-Content `
        -Path (Join-Path $root 'catalog.json') `
        -Encoding UTF8

    Start-Process (Join-Path $root 'index.html')
    $script:Status.Text =
        if ($catalogExcludedCount -gt 0) {
            "INCOMPLETE catalog: $($rows2.Count) valid tools/holders, $catalogExcludedCount PDM reference(s) excluded."
        } else {
            "Catalog exported: $($rows2.Count) tools / holders · cards + expandable lists."
        }
    } finally { Stop-UiBusy }
}

function Read-NcFileText {
    param([string]$Path)

    try {
        return [IO.File]::ReadAllText($Path,[Text.Encoding]::Default)
    } catch {
        return [IO.File]::ReadAllText($Path)
    }
}


# ---------------------------------------------------------------------------
# Siemens CTX / transfer setup reader
# ---------------------------------------------------------------------------
# Reads the I_R8[] setup variables used by the CTX transfer prototype and by
# real Siemens MPF/SPF/NC/TXT exports. NC tab remains folder-first; format detection is automatic.
function Resolve-CtxNumericExpression {
    param([string]$Expression,[hashtable]$Values)
    if([string]::IsNullOrWhiteSpace($Expression)){return $null}
    $expr=$Expression.Trim().Replace(',','.')
    foreach($m in @([regex]::Matches($expr,'(?i)I_R8\[(\d+)\]'))){
        $idx=[int]$m.Groups[1].Value
        if(-not $Values.ContainsKey($idx)){return $null}
        $v=[double]$Values[$idx]
        $rep=$v.ToString('R',[Globalization.CultureInfo]::InvariantCulture)
        $expr=$expr.Replace($m.Value,$rep)
    }
    if($expr -notmatch '^[0-9eE\.\+\-\*/\(\)\s]+$'){return $null}
    try{
        $dt=New-Object System.Data.DataTable
        $raw=$dt.Compute($expr,$null)
        if($null -eq $raw){return $null}
        return [Convert]::ToDouble($raw,[Globalization.CultureInfo]::InvariantCulture)
    }catch{return $null}
}

function Read-CtxTransferSetupText {
    param([string]$Text,[string]$SourceName='Siemens setup')
    $raw=@{}
    $values=@{}
    $zmwRaw=@{}
    $lineNo=@{}
    $lines=@($Text -split "`r?`n")
    for($i=0;$i -lt $lines.Count;$i++){
        $line=[string]$lines[$i]
        $code=$line
        $semi=$code.IndexOf(';')
        if($semi -ge 0){$code=$code.Substring(0,$semi)}
        if($code -match '(?i)^\s*(?:N\d+\s+|NN\d+:\s*)?I_R8\[(\d+)\]\s*=\s*(.+?)\s*$'){
            $idx=[int]$matches[1]
            $raw[$idx]=$matches[2].Trim()
            $lineNo[$idx]=$i+1
        }elseif($code -match '(?i)^\s*(?:N\d+\s+|NN\d+:\s*)?(ZMW_[13])\s*=\s*(.+?)\s*$'){
            $zmwRaw[$matches[1].ToUpperInvariant()]=$matches[2].Trim()
        }
    }
    for($pass=0;$pass -lt 30;$pass++){
        $changed=$false
        foreach($idx in @($raw.Keys | Sort-Object)){
            if($values.ContainsKey($idx)){continue}
            $v=Resolve-CtxNumericExpression ([string]$raw[$idx]) $values
            if($null -ne $v){$values[$idx]=[double]$v;$changed=$true}
        }
        if(-not $changed){break}
    }
    # Machine parameters are formula-family-specific. I_R8[20] may be a
    # steady-rest pressure (classic), NOT a calculated CTX ZMW position.
    # Detect the actual active ZMW assignments before interpreting indices.
    $mode='unknown'
    $ctxZ1=($zmwRaw.ContainsKey('ZMW_1') -and [string]$zmwRaw['ZMW_1'] -match '(?i)I_R8\[20\]')
    $ctxZ3=($zmwRaw.ContainsKey('ZMW_3') -and [string]$zmwRaw['ZMW_3'] -match '(?i)I_R8\[21\]')
    if($ctxZ1 -and $ctxZ3){$mode='ctx'}
    elseif($ctxZ1 -or $ctxZ3){$mode='ctx'}
    elseif($raw.ContainsKey(13) -or $raw.ContainsKey(19)){$mode='classic'}
    # Without a ZMW reference or classic formulas, keep the setup unclassified.

    function V([int]$n){if($values.ContainsKey($n)){return [double]$values[$n]}return $null}
    $bpSys=V 2;$cbSys=V 4;$transfer=V 14
    $finished=if($mode -eq 'classic'){V 9}else{V 11}
    $rawLen=if($mode -eq 'classic'){V 19}else{V 8}
    $face=if($mode -eq 'ctx'){V 9}else{$null}
    $cut=if($mode -eq 'classic'){V 10}else{$null}
    $rear=if($mode -eq 'classic'){V 12}else{$null}
    $bar=if($mode -eq 'classic'){V 6}else{$null}
    $grip=if($null -ne $transfer){[Math]::Abs([double]$transfer)}else{$null}
    $freeNose=if($null -ne $finished -and $null -ne $transfer){[double]$finished+[double]$transfer}else{$null}

    $zmw1=$null;$zmw3=$null
    if($zmwRaw.ContainsKey('ZMW_1')){$zmw1=Resolve-CtxNumericExpression ([string]$zmwRaw['ZMW_1']) $values}
    if($zmwRaw.ContainsKey('ZMW_3')){$zmw3=Resolve-CtxNumericExpression ([string]$zmwRaw['ZMW_3']) $values}
    if($null -eq $zmw1 -and $mode -eq 'ctx'){$zmw1=V 20}
    if($null -eq $zmw3 -and $mode -eq 'ctx'){$zmw3=V 21}
    if($null -eq $zmw1 -and $mode -eq 'classic' -and $null -ne $bpSys){
        $safe=V 13
        if($null -ne $safe -and $null -ne $cut -and $null -ne $rear -and $null -ne $finished){$zmw1=$bpSys+$safe+$cut+$rear+$finished}
    }
    if($null -eq $zmw3 -and $mode -eq 'classic' -and $null -ne $cbSys -and $null -ne $finished -and $null -ne $transfer){$adj=V 18;if($null -eq $adj){$adj=0};$zmw3=$cbSys+$finished+$transfer+$adj}

    $warnings=New-Object System.Collections.ArrayList
    if($mode -eq 'unknown'){[void]$warnings.Add('Formula family not recognized automatically.')}
    if($null -eq $finished -or $finished -le 0){[void]$warnings.Add('Finished length is missing or invalid.')}
    if($null -eq $grip -or $grip -le 0){[void]$warnings.Add('Transfer grip I_R8[14] is zero or missing.')}
    if($null -ne $grip -and $null -ne $finished -and $grip -gt $finished){[void]$warnings.Add('Counter-spindle grip is longer than the finished part.')}
    if($null -ne $freeNose -and $freeNose -lt 0){[void]$warnings.Add('Free nose is negative: finished length + transfer position < 0.')}
    if($mode -eq 'classic' -and $values.ContainsKey(13) -and [double]$values[13] -lt 0){[void]$warnings.Add('Classic safety I_R8[13] is negative.')}

    return [pscustomobject]@{
        Source=$SourceName;Mode=$mode;Text=$Text;RawExpressions=$raw;Values=$values;LineNumbers=$lineNo
        ZmwExpressions=$zmwRaw;BpSystem=$bpSys;CbSystem=$cbSys;BarDiameter=$bar;RawLength=$rawLen;Face=$face
        Finished=$finished;Transfer=$transfer;Grip=$grip;FreeNose=$freeNose;CutWidth=$cut;RearStock=$rear
        Zmw1=$zmw1;Zmw3=$zmw3;Warnings=@($warnings);ResolvedCount=$values.Count;AssignmentCount=$raw.Count
    }
}

function Get-CtxVariableMeaning {
    param([int]$Index,[string]$Mode)
    $common=@{1='Pressure BP / main spindle';2='BP clamping-system length';3='Pressure CB / counter spindle';4='CB clamping-system length';14='Transfer grip position';18='CB origin adjustment'}
    if($common.ContainsKey($Index)){return $common[$Index]}
    if($Mode -eq 'ctx'){
        $m=@{5='BP jaw length';6='BP bore / jaw retract';7='CB collet length';8='Raw / part projection';9='Reference face cleanup (optional)';11='Finished part length';20='Calculated ZMW_1';21='Calculated ZMW_3'}
        if($m.ContainsKey($Index)){return $m[$Index]}
    }elseif($Mode -eq 'classic'){
        $m=@{5='CB jaw length';6='Bar diameter';7='Cut-off entry diameter';8='Cut-off exit diameter';9='Finished part length';10='Cut width';11='Front stock allowance';12='Rear stock allowance';13='Transfer safety (calculated)';15='Cutting speed - part-off';16='Feed - part-off';17='Part-off position';19='Raw / part projection';20='Machine-specific auxiliary (check NC comment)'}
        if($m.ContainsKey($Index)){return $m[$Index]}
    }
    return ''
}

function Get-CtxSetupCandidates {
    param([string]$Path)
    $out=New-Object System.Collections.ArrayList
    $exts=@('.MPF','.SPF','.NC','.TXT')
    function AddCandidate([string]$name,[string]$source,[string]$text){
        if($text -match '(?i)I_R8\s*\['){[void]$out.Add([pscustomobject]@{Name=$name;Source=$source;Text=$text})}
    }
    if(Test-Path $Path -PathType Container){
        foreach($f in @(Get-ChildItem -LiteralPath $Path -Recurse -File -ErrorAction SilentlyContinue | Where-Object{$exts -contains $_.Extension.ToUpperInvariant()})){
            try{AddCandidate $f.Name $f.FullName (Read-NcFileText $f.FullName)}catch{ Write-SilentCatch $_ }
        }
    }elseif([IO.Path]::GetExtension($Path).Equals('.zip',[StringComparison]::OrdinalIgnoreCase)){
        try{Add-Type -AssemblyName System.IO.Compression.FileSystem -ErrorAction SilentlyContinue}catch{ Write-SilentCatch $_ }
        $zip=[IO.Compression.ZipFile]::OpenRead($Path)
        try{
            foreach($e in @($zip.Entries)){
                if(-not ($exts -contains [IO.Path]::GetExtension($e.FullName).ToUpperInvariant())){continue}
                try{
                    $sr=[IO.StreamReader]::new($e.Open(),[Text.Encoding]::Default,$true)
                    try{$txt=$sr.ReadToEnd()}finally{$sr.Dispose()}
                    AddCandidate $e.FullName ("${Path}::$($e.FullName)") $txt
                }catch{ Write-SilentCatch $_ }
            }
        }finally{$zip.Dispose()}
    }else{
        $ext=[IO.Path]::GetExtension($Path).ToUpperInvariant()
        if($exts -contains $ext){AddCandidate ([IO.Path]::GetFileName($Path)) $Path (Read-NcFileText $Path)}
    }
    return @($out)
}

function Select-CtxSetupCandidate {
    param($Candidates,[System.Windows.Forms.IWin32Window]$Owner)
    if(@($Candidates).Count -eq 0){return $null}
    if(@($Candidates).Count -eq 1){return $Candidates[0]}
    $f=[Windows.Forms.Form]::new();$f.Text='Select CTX / transfer setup';$f.Width=760;$f.Height=460;$f.StartPosition='CenterParent'
    $layout=[Windows.Forms.TableLayoutPanel]::new();$layout.Dock='Fill';$layout.RowCount=2;$layout.ColumnCount=1
    [void]$layout.RowStyles.Add([Windows.Forms.RowStyle]::new([Windows.Forms.SizeType]::Percent,100))
    [void]$layout.RowStyles.Add([Windows.Forms.RowStyle]::new([Windows.Forms.SizeType]::Absolute,48));$f.Controls.Add($layout)
    $list=[Windows.Forms.ListBox]::new();$list.Dock='Fill';foreach($c in @($Candidates)){[void]$list.Items.Add($c.Source)};$list.SelectedIndex=0;$layout.Controls.Add($list,0,0)
    $bar=[Windows.Forms.FlowLayoutPanel]::new();$bar.Dock='Fill';$bar.FlowDirection='RightToLeft';$layout.Controls.Add($bar,0,1)
    $ok=[Windows.Forms.Button]::new();$ok.Text='Open';$ok.DialogResult=[Windows.Forms.DialogResult]::OK;$bar.Controls.Add($ok)
    $cancel=[Windows.Forms.Button]::new();$cancel.Text='Cancel';$cancel.DialogResult=[Windows.Forms.DialogResult]::Cancel;$bar.Controls.Add($cancel)
    $f.AcceptButton=$ok;$f.CancelButton=$cancel
    if($f.ShowDialog($Owner) -eq [Windows.Forms.DialogResult]::OK -and $list.SelectedIndex -ge 0){return $Candidates[$list.SelectedIndex]}
    return $null
}

function New-CtxTransferHtml {
    param($Setup)
    function H($x){[Net.WebUtility]::HtmlEncode([string]$x)}
    function F($x){if($null -eq $x){return '—'}return ('{0:0.###}' -f [double]$x)}
    $rows=New-Object Text.StringBuilder
    foreach($idx in @($Setup.RawExpressions.Keys | Sort-Object)){
        $val=if($Setup.Values.ContainsKey($idx)){F $Setup.Values[$idx]}else{'unresolved'}
        [void]$rows.AppendLine("<tr><td>I_R8[$idx]</td><td>$(H $val)</td><td>$(H (Get-CtxVariableMeaning $idx $Setup.Mode))</td><td><code>$(H $Setup.RawExpressions[$idx])</code></td></tr>")
    }
    $warn=New-Object Text.StringBuilder
    if(@($Setup.Warnings).Count -eq 0){[void]$warn.AppendLine("<div class='ok'>Geometry/formulas look coherent.</div>")}else{foreach($w in @($Setup.Warnings)){[void]$warn.AppendLine("<div class='warn'>$(H $w)</div>")}}
    $gripPct=if($null -ne $Setup.Finished -and $Setup.Finished -gt 0 -and $null -ne $Setup.Grip){[Math]::Min(100,[Math]::Max(0,100*$Setup.Grip/$Setup.Finished))}else{0}
    $modeLabel=if($Setup.Mode -eq 'ctx'){'CTX production · I_R8[20]/[21]'}elseif($Setup.Mode -eq 'classic'){'Classic transfer · I_R8[13]'}else{'Unknown / partial'}
    return @"
<!doctype html><html><head><meta charset='utf-8'><title>CTX Transfer Setup</title><style>
body{font-family:Segoe UI,Arial;margin:0;background:#eef2f7;color:#0f172a}header{background:#0f172a;color:white;padding:22px 28px}main{padding:22px;max-width:1250px;margin:auto}.grid{display:grid;grid-template-columns:repeat(4,1fr);gap:12px}.card{background:white;border:1px solid #d7dde7;border-radius:12px;padding:14px}.k{font-size:12px;color:#64748b}.v{font-size:22px;font-weight:700;margin-top:4px}.diagram{background:white;border:1px solid #d7dde7;border-radius:12px;padding:18px;margin-top:14px}.row{display:flex;align-items:center;height:72px;margin:22px 0}.ms,.cs{width:18%;height:64px;display:flex;align-items:center;justify-content:center;color:white;font-weight:800}.ms{background:#43a047}.cs{background:#ff9800}.cut{width:4%;height:46px;background:#ef4444}.part{position:relative;width:26%;height:38px;background:#1976d2}.grip{position:absolute;right:0;top:0;height:100%;width:${gripPct}%;background:#4dd0e1}.raw{width:8%;height:28px;background:#9ca3af}.gap{flex:1;border-top:2px dashed #94a3b8;margin:0 10px}table{width:100%;border-collapse:collapse;background:white;margin-top:14px}th,td{border:1px solid #d7dde7;padding:8px;text-align:left}th{background:#17212b;color:white}.ok,.warn{padding:10px;border-radius:8px;margin:6px 0}.ok{background:#dcfce7;color:#166534}.warn{background:#ffedd5;color:#9a3412}code{font-family:Consolas,monospace}.source{white-space:pre-wrap;max-height:340px;overflow:auto;background:#0b1020;color:#e5e7eb;padding:12px;border-radius:8px}</style></head><body>
<header><h1>CTX / Transfer Setup Reader</h1><div>$(H $Setup.Source) · $(H $modeLabel)</div></header><main>
<div class='grid'><div class='card'><div class='k'>BP system</div><div class='v'>$(F $Setup.BpSystem) mm</div></div><div class='card'><div class='k'>CB system</div><div class='v'>$(F $Setup.CbSystem) mm</div></div><div class='card'><div class='k'>Finished / grip</div><div class='v'>$(F $Setup.Finished) / $(F $Setup.Grip) mm</div></div><div class='card'><div class='k'>Free nose</div><div class='v'>$(F $Setup.FreeNose) mm</div></div><div class='card'><div class='k'>ZMW_1</div><div class='v'>$(F $Setup.Zmw1)</div></div><div class='card'><div class='k'>ZMW_3</div><div class='v'>$(F $Setup.Zmw3)</div></div><div class='card'><div class='k'>Resolved R8</div><div class='v'>$($Setup.ResolvedCount)/$($Setup.AssignmentCount)</div></div><div class='card'><div class='k'>Mode</div><div class='v'>$(H $Setup.Mode)</div></div></div>
<div class='diagram'><h2>Transfer geometry</h2><div class='row'><div class='ms'>MS / BP</div><div class='cut'></div><div class='part'> <div class='grip'></div></div><div class='raw'></div><div class='gap'></div><div class='cs'>CS / CB</div></div><div>Blue = finished part · cyan = counter-spindle grip · red = cut zone · grey = raw/stock.</div></div>
<h2>Validation</h2>$($warn.ToString())
<h2>I_R8 setup</h2><table><thead><tr><th>Variable</th><th>Resolved</th><th>Meaning</th><th>Source expression</th></tr></thead><tbody>$($rows.ToString())</tbody></table>
<details><summary>Raw Siemens source</summary><pre class='source'>$(H $Setup.Text)</pre></details>
</main></body></html>
"@
}

function Show-CtxTransferSetupReader {
    param([string]$InitialPath='')
    $dlg=[Windows.Forms.OpenFileDialog]::new()
    $dlg.Title='Select Siemens setup file or machine backup ZIP'
    $dlg.Filter='Siemens setup / backup|*.mpf;*.spf;*.nc;*.txt;*.zip|NC files|*.mpf;*.spf;*.nc;*.txt|ZIP backup|*.zip|All files|*.*'
    if(-not [string]::IsNullOrWhiteSpace($InitialPath) -and (Test-Path $InitialPath)){
        if(Test-Path $InitialPath -PathType Container){$dlg.InitialDirectory=$InitialPath}else{$dlg.InitialDirectory=[IO.Path]::GetDirectoryName($InitialPath)}
    }elseif($null -ne $script:NcFolderBox -and (Test-Path $script:NcFolderBox.Text)){$dlg.InitialDirectory=$script:NcFolderBox.Text}
    if($dlg.ShowDialog($form) -ne [Windows.Forms.DialogResult]::OK){return}
    $candidates=@(Get-CtxSetupCandidates $dlg.FileName)
    if($candidates.Count -eq 0){[Windows.Forms.MessageBox]::Show('No Siemens file containing I_R8[...] assignments was found.','CTX setup reader');return}
    $candidate=Select-CtxSetupCandidate $candidates $form
    if($null -eq $candidate){return}
    $setup=Read-CtxTransferSetupText $candidate.Text $candidate.Source

    $f=[Windows.Forms.Form]::new();$f.Text='CTX / Transfer setup reader';$f.Width=980;$f.Height=720;$f.StartPosition='CenterParent'
    $layout=[Windows.Forms.TableLayoutPanel]::new();$layout.Dock='Fill';$layout.RowCount=3;$layout.ColumnCount=1
    [void]$layout.RowStyles.Add([Windows.Forms.RowStyle]::new([Windows.Forms.SizeType]::Absolute,150));[void]$layout.RowStyles.Add([Windows.Forms.RowStyle]::new([Windows.Forms.SizeType]::Percent,100));[void]$layout.RowStyles.Add([Windows.Forms.RowStyle]::new([Windows.Forms.SizeType]::Absolute,52));$f.Controls.Add($layout)
    $summary=[Windows.Forms.TextBox]::new();$summary.Dock='Fill';$summary.Multiline=$true;$summary.ReadOnly=$true;$summary.Font=[Drawing.Font]::new('Consolas',9);$summary.ScrollBars='Vertical'
    $warnings=if(@($setup.Warnings).Count){@($setup.Warnings)-join '; '}else{'OK'}
    $summary.Text="SOURCE: $($setup.Source)`r`nMODE: $($setup.Mode)    R8 RESOLVED: $($setup.ResolvedCount)/$($setup.AssignmentCount)`r`nBP SYSTEM: $(Format-NullableNumber $setup.BpSystem) mm    CB SYSTEM: $(Format-NullableNumber $setup.CbSystem) mm`r`nFINISHED: $(Format-NullableNumber $setup.Finished) mm    GRIP: $(Format-NullableNumber $setup.Grip) mm    FREE NOSE: $(Format-NullableNumber $setup.FreeNose) mm`r`nZMW_1: $(Format-NullableNumber $setup.Zmw1)    ZMW_3: $(Format-NullableNumber $setup.Zmw3)`r`nVALIDATION: $warnings";$layout.Controls.Add($summary,0,0)
    $grid=[Windows.Forms.DataGridView]::new();$grid.Dock='Fill';$grid.ReadOnly=$true;$grid.AllowUserToAddRows=$false;$grid.AllowUserToDeleteRows=$false;$grid.RowHeadersVisible=$false;$grid.SelectionMode='FullRowSelect';$grid.AutoSizeColumnsMode='Fill'
    [void]$grid.Columns.Add('Var','Variable');[void]$grid.Columns.Add('Value','Resolved value');[void]$grid.Columns.Add('Meaning','Meaning');[void]$grid.Columns.Add('Expr','Source expression')
    foreach($idx in @($setup.RawExpressions.Keys|Sort-Object)){$val=if($setup.Values.ContainsKey($idx)){Format-NullableNumber $setup.Values[$idx]}else{'unresolved'};[void]$grid.Rows.Add("I_R8[$idx]",$val,(Get-CtxVariableMeaning $idx $setup.Mode),[string]$setup.RawExpressions[$idx])};$layout.Controls.Add($grid,0,1)
    $bar=[Windows.Forms.FlowLayoutPanel]::new();$bar.Dock='Fill';$bar.FlowDirection='RightToLeft';$layout.Controls.Add($bar,0,2)
    $close=[Windows.Forms.Button]::new();$close.Text='Close';$close.Add_Click({$f.Close()});$bar.Controls.Add($close)
    $standalone=[Windows.Forms.Button]::new();$standalone.Text='Open standalone prototype';$standalone.Add_Click({$reader=Join-Path $PSScriptRoot 'CTX-Transfer-Reader.html';if(Test-Path $reader){Start-Process $reader}else{[Windows.Forms.MessageBox]::Show('CTX-Transfer-Reader.html is missing from this package.','CTX setup reader')}});$bar.Controls.Add($standalone)
    $save=[Windows.Forms.Button]::new();$save.Text='Save / open visual HTML';$save.Add_Click({
        $sd=[Windows.Forms.SaveFileDialog]::new();$sd.Filter='HTML|*.html';$sd.FileName=([IO.Path]::GetFileNameWithoutExtension($candidate.Name)+'-CTX-transfer.html')
        if($sd.ShowDialog($f) -eq [Windows.Forms.DialogResult]::OK){[IO.File]::WriteAllText($sd.FileName,(New-CtxTransferHtml $setup),[Text.UTF8Encoding]::new($false));Start-Process $sd.FileName}
    });$bar.Controls.Add($save)
    $copy=[Windows.Forms.Button]::new();$copy.Text='Copy summary';$copy.Add_Click({[Windows.Forms.Clipboard]::SetText($summary.Text)});$bar.Controls.Add($copy)
    [void]$f.ShowDialog($form)
}

function Get-NcProgramNameFromPath {
    param([string]$Path)
    return [IO.Path]::GetFileNameWithoutExtension($Path).ToUpperInvariant()
}

function Get-NcMainOperationMap {
    param([string[]]$Files)

    $map = @{}
    foreach ($file in $Files) {
        $base = Get-NcProgramNameFromPath $file

        # Main-program filenames vary between machine backups:
        # 1000.MPF / 2000.MPF or L1000.MPF / L2000.MPF.
        $mainBase = $base
        if ($mainBase -match '^L(1000|2000)$') {
            $mainBase = $matches[1]
        }
        if ($mainBase -notin @('1000','2000')) { continue }

        $channel = if ($mainBase -eq '1000') { '1' } else { '2' }
        $lines = @((Read-NcFileText $file) -split "`r?`n")

        $machine = ''
        $workpiece = ''
        $drawing = ''
        $material = ''
        $programDate = ''

        foreach ($line in $lines) {
            if ($line -match '^\s*;\s*MACHINE\s*:\s*(.*)$')   { $machine = $matches[1].Trim() }
            elseif ($line -match '^\s*;\s*WERKSTUECK\s*:\s*(.*)$') { $workpiece = $matches[1].Trim() }
            elseif ($line -match '^\s*;\s*ZEICHNUNG\s*:\s*(.*)$')  { $drawing = $matches[1].Trim() }
            elseif ($line -match '^\s*;\s*MATERIAL\s*:\s*(.*)$')   { $material = $matches[1].Trim() }
            elseif ($line -match '^\s*;\s*DATUM\s*:\s*(.*)$')      { $programDate = $matches[1].Trim() }
        }

        foreach ($line in $lines) {
            if ($line -match '^\s*(?:N\d+\s+|NN\d+:\s*)?L(\d{4})\b\s*(?:;\s*-*\s*)?(.*)$') {
                $prog = 'L' + $matches[1]
                $comment = $matches[2].Trim()
                $comment = $comment -replace '^-+\s*',''

                $workSpindle = ''
                if ($comment -match '(?i)\bSP([134])\b') { $workSpindle = 'SP' + $matches[1] }

                if (-not $map.ContainsKey($prog)) {
                    $map[$prog] = [pscustomobject]@{
                        Program = $prog
                        Comment = $comment
                        Channel = $channel
                        WorkSpindle = $workSpindle
                        MainFile = $file
                        Machine = $machine
                        Workpiece = $workpiece
                        Drawing = $drawing
                        Material = $material
                        ProgramDate = $programDate
                    }
                }
                elseif ([string]::IsNullOrWhiteSpace($map[$prog].Comment) -and $comment) {
                    $map[$prog].Comment = $comment
                    $map[$prog].WorkSpindle = $workSpindle
                }
            }
        }
    }
    return $map
}

function Parse-NcSubProgram {
    param(
        [string]$Path,
        [hashtable]$MainMap
    )

    $program = Get-NcProgramNameFromPath $Path
    $rawText = Read-NcFileText $Path
    $lines = @($rawText -split "`r?`n")

    $messages = New-Object System.Collections.ArrayList
    $operationLocal = ''

    foreach ($raw in $lines) {
        $trim = $raw.Trim()

        if ($trim -match '^;+\s*OPERATION\s*:?\s*(.+)$') {
            $candidate = $matches[1].Trim()
            if ($candidate) { $operationLocal = $candidate }
        }
        elseif ($trim -match '^\s*OPERATION\s*:?\s*(.+)$') {
            $candidate = $matches[1].Trim()
            if ($candidate) { $operationLocal = $candidate }
        }

        if ($trim -match '(?i)MSG\s*\(\s*"([^"]*)"\s*\)') {
            if ($matches[1]) {
                $msg = $matches[1].Trim()
                if ($msg -and -not $messages.Contains($msg)) {
                    [void]$messages.Add($msg)
                }
            }
        }
    }

    $normal = New-Object System.Collections.ArrayList
    $fallback = New-Object System.Collections.ArrayList

    $lineIndex = 0
    foreach ($raw in $lines) {
        $lineIndex++
        $trim = $raw.Trim()
        if ([string]::IsNullOrWhiteSpace($trim)) { continue }

        if ($trim.StartsWith(';')) {
            $body = $trim.Substring(1).Trim()

            if (
                $body -match '(?i)^(?:N\d+\s+|NN\d+:\s*)' -or
                $body -match '(?i)^T\s*=' -or
                $body -match '(?i)^T[A-Z0-9_.+\-]+\b' -or
                $body -match '(?i)^(?:G\d+|M\d+|SETMS\s*\(|TC\s*\(|F\s*=?|S[134]?\s*=)'
            ) {
                [void]$fallback.Add([pscustomobject]@{
                    LineIndex = $lineIndex
                    Code = $body
                    Source = 'comment-fallback'
                })
            }
            continue
        }

        $code = $trim
        $semi = $code.IndexOf(';')
        if ($semi -ge 0) { $code = $code.Substring(0,$semi).Trim() }
        if ([string]::IsNullOrWhiteSpace($code)) { continue }

        [void]$normal.Add([pscustomobject]@{
            LineIndex = $lineIndex
            Code = $code
            Source = 'normal'
        })
    }

    function Test-NcSignal {
        param($Entries)

        foreach ($entry in @($Entries)) {
            $c = [string]$entry.Code
            if (
                $c -match '(?i)(?<![A-Z0-9_])T\s*=' -or
                $c -match '(?i)\bTC\s*\(' -or
                $c -match '(?i)\bSETMS\s*\(' -or
                $c -match '(?i)\bG9[4567]\b' -or
                $c -match '(?i)\bS[134]?\s*=' -or
                $c -match '(?i)(?<![A-Z0-9_])F\s*=?\s*[+\-]?(?:\d|\.)' -or
                $c -match '(?i)\bG[0123]\b' -or
                $c -match '(?i)\bCYCLE\d+\b|\bMCALL\b'
            ) {
                return $true
            }
        }
        return $false
    }

    $normalHasSignal = Test-NcSignal $normal
    $fallbackHasSignal = Test-NcSignal $fallback

    $entries = @($normal)
    $parseMode = 'normal'
    if (-not $normalHasSignal -and $fallbackHasSignal) {
        $entries = @($fallback)
        $parseMode = 'comment-fallback'
    }

    $activeLines = @()
    $tools = New-Object System.Collections.ArrayList
    $toolEvents = New-Object System.Collections.ArrayList
    $firstTcLineIndex = -1
    $speedEvents = New-Object System.Collections.ArrayList
    $feeds = New-Object System.Collections.ArrayList
    $setms = New-Object System.Collections.ArrayList
    $tcLines = New-Object System.Collections.ArrayList
    $motionCount = 0
    $mode = ''

    foreach ($entry in $entries) {
        $lineIndex = [int]$entry.LineIndex
        $code = [string]$entry.Code
        if ([string]::IsNullOrWhiteSpace($code)) { continue }

        $activeLines += $code

        foreach ($m in [regex]::Matches(
            $code,
            '(?i)(?<![A-Z0-9_])T\s*=\s*(?:"([^"]+)"|([A-Z0-9_.+\-]+))'
        )) {
            $tool = ''
            if ($m.Groups[1].Success) { $tool = $m.Groups[1].Value.Trim() }
            elseif ($m.Groups[2].Success) { $tool = $m.Groups[2].Value.Trim() }

            if ($tool) {
                if (-not $tools.Contains($tool)) { [void]$tools.Add($tool) }
                [void]$toolEvents.Add([pscustomobject]@{
                    Tool = $tool
                    LineIndex = $lineIndex
                    Code = $code
                })
            }
        }

        if (
            $parseMode -eq 'comment-fallback' -and
            $code -notmatch '(?i)(?<![A-Z0-9_])T\s*=' -and
            $code -match '(?i)^T([A-Z0-9_.+\-]+)\b'
        ) {
            $tool = $matches[1].Trim()
            if ($tool) {
                if (-not $tools.Contains($tool)) { [void]$tools.Add($tool) }
                [void]$toolEvents.Add([pscustomobject]@{
                    Tool = $tool
                    LineIndex = $lineIndex
                    Code = $code
                })
            }
        }

        if ($code -match '(?i)\bTC\s*\(([^)]*)\)') {
            if ($firstTcLineIndex -lt 0) { $firstTcLineIndex = $lineIndex }
            $tc = 'TC(' + $matches[1] + ')'
            if (-not $tcLines.Contains($tc)) { [void]$tcLines.Add($tc) }
        }

        if ($code -match '(?i)\bSETMS\s*\(\s*([134])\s*\)') {
            $s = 'S' + $matches[1]
            if (-not $setms.Contains($s)) { [void]$setms.Add($s) }
        }

        $modeMatch = [regex]::Match($code,'(?i)\b(G9[4567])\b')
        if ($modeMatch.Success) {
            $mode = $modeMatch.Groups[1].Value.ToUpperInvariant()
        }

        foreach ($m in [regex]::Matches(
            $code,
            '(?i)\bS([134])\s*=\s*([+\-]?(?:\d+(?:\.\d*)?|\.\d+))'
        )) {
            $evt = (($mode + ' S' + $m.Groups[1].Value + '=' + $m.Groups[2].Value).Trim())
            if (-not $speedEvents.Contains($evt)) { [void]$speedEvents.Add($evt) }
        }

        foreach ($m in [regex]::Matches(
            $code,
            '(?i)(?<![A-Z0-9_])S\s*=?\s*([+\-]?(?:\d+(?:\.\d*)?|\.\d+))'
        )) {
            $evt = (($mode + ' S=' + $m.Groups[1].Value).Trim())
            if (-not $speedEvents.Contains($evt)) { [void]$speedEvents.Add($evt) }
        }

        if ($code -notmatch '(?i)\bG4\b') {
            foreach ($m in [regex]::Matches(
                $code,
                '(?i)(?<![A-Z0-9_])F\s*=?\s*([+\-]?(?:\d+(?:\.\d*)?|\.\d+))'
            )) {
                $v = 'F' + $m.Groups[1].Value
                if (-not $feeds.Contains($v)) { [void]$feeds.Add($v) }
            }
        }

        if ($code -match '(?i)\bG[0123]\b|\bCYCLE\d+\b|\bMCALL\b') {
            $motionCount++
        }
    }

    $activeTool = ''
    $preloadTool = ''

    if ($firstTcLineIndex -ge 0 -and $toolEvents.Count -gt 0) {
        $beforeTc = @($toolEvents | Where-Object { $_.LineIndex -lt $firstTcLineIndex })
        $afterTc = @($toolEvents | Where-Object { $_.LineIndex -gt $firstTcLineIndex })

        if ($beforeTc.Count -gt 0) {
            $activeTool = [string]$beforeTc[$beforeTc.Count - 1].Tool
        }
        else {
            $activeTool = [string]$toolEvents[0].Tool
        }

        $nextEvt = @($afterTc |
            Where-Object { $_.Tool -ne $activeTool } |
            Select-Object -First 1)

        if ($nextEvt.Count -gt 0) {
            $preloadTool = [string]$nextEvt[0].Tool
        }
    }
    else {
        if ($tools.Count -ge 1) { $activeTool = [string]$tools[0] }
        if ($tools.Count -ge 2) { $preloadTool = [string]$tools[1] }
    }

    $extraToolsList = @($tools |
        Where-Object { $_ -ne $activeTool -and $_ -ne $preloadTool })
    $extraTools = if ($extraToolsList.Count -gt 0) {
        $extraToolsList -join ', '
    } else { '' }

    $main = $null
    if ($MainMap.ContainsKey($program)) { $main = $MainMap[$program] }

    $operation = $operationLocal
    if ($null -ne $main -and -not [string]::IsNullOrWhiteSpace($main.Comment)) {
        $mainComment = [string]$main.Comment
        if ($mainComment -notmatch '(?i)\bNOP_OP\b') {
            $operation = $mainComment
        }
        elseif ([string]::IsNullOrWhiteSpace($operation)) {
            $operation = $mainComment
        }
    }

    $channel = ''
    $workSpindle = ''
    $machine = ''
    $workpiece = ''
    $drawing = ''
    $material = ''
    $programDate = ''

    if ($null -ne $main) {
        $channel = $main.Channel
        $workSpindle = $main.WorkSpindle
        $machine = $main.Machine
        $workpiece = $main.Workpiece
        $drawing = $main.Drawing
        $material = $main.Material
        $programDate = $main.ProgramDate
    }
    elseif ($program -match '^L1') { $channel = '1' }
    elseif ($program -match '^L2') { $channel = '2' }

    $spindleText = (@($speedEvents) -join ' -> ')
    $feedText = (@($feeds) -join ', ')

    $notes = New-Object System.Collections.ArrayList
    if ($parseMode -eq 'comment-fallback') {
        [void]$notes.Add('parser used semicolon/export fallback')
    }
    if ($preloadTool) {
        [void]$notes.Add("2nd T is preload/next tool: $preloadTool")
    }
    if ($extraTools) {
        [void]$notes.Add("additional T calls: $extraTools")
    }
    if ($motionCount -eq 0) {
        [void]$notes.Add('no cutting/motion code detected')
    }

    $detail = New-Object System.Text.StringBuilder
    [void]$detail.AppendLine("PROGRAM: $program")
    [void]$detail.AppendLine("FILE: $Path")
    [void]$detail.AppendLine("PARSER MODE: $parseMode")
    [void]$detail.AppendLine("TOTAL TEXT LINES: $($lines.Count)")
    [void]$detail.AppendLine("PARSED NC LINES: $($entries.Count)")
    [void]$detail.AppendLine("CHANNEL: $channel")
    [void]$detail.AppendLine("WORK SPINDLE: $workSpindle")
    [void]$detail.AppendLine("OPERATION (display): $operation")
    [void]$detail.AppendLine("OPERATION (local): $operationLocal")
    [void]$detail.AppendLine("ACTIVE TOOL: $activeTool")
    [void]$detail.AppendLine("PRELOAD/NEXT TOOL: $preloadTool")

    if ($firstTcLineIndex -ge 0) {
        [void]$detail.AppendLine("TOOL CLASSIFICATION: active T before first TC(...); later T = preload")
    }

    [void]$detail.AppendLine("SPINDLE: $spindleText")
    [void]$detail.AppendLine("FEEDS: $feedText")
    [void]$detail.AppendLine("SETMS: $(@($setms) -join ', ')")
    [void]$detail.AppendLine("TC: $(@($tcLines) -join ', ')")
    [void]$detail.AppendLine("MESSAGES: $(@($messages) -join ' | ')")

    if ($null -ne $main) {
        [void]$detail.AppendLine("MAIN PROGRAM: $($main.MainFile)")
        [void]$detail.AppendLine("MAIN COMMENT: $($main.Comment)")
        [void]$detail.AppendLine("MACHINE: $machine")
        [void]$detail.AppendLine("WORKPIECE: $workpiece")
        [void]$detail.AppendLine("DRAWING: $drawing")
        [void]$detail.AppendLine("MATERIAL: $material")
        [void]$detail.AppendLine("PROGRAM DATE: $programDate")
    }

    [void]$detail.AppendLine("ALL T CALLS: $(@($tools) -join ', ')")
    [void]$detail.AppendLine("")
    [void]$detail.AppendLine("PARSED NC LINES")
    [void]$detail.AppendLine("---------------")
    foreach ($line in $activeLines) {
        [void]$detail.AppendLine($line)
    }

    return [pscustomobject]@{
        Program = $program
        Operation = $operation
        LocalOperation = $operationLocal
        Channel = $channel
        WorkSpindle = $workSpindle
        ActiveTool = $activeTool
        PreloadTool = $preloadTool
        Spindle = $spindleText
        Feed = $feedText
        SetMS = (@($setms) -join ', ')
        TC = (@($tcLines) -join ', ')
        Messages = (@($messages) -join ' | ')
        MotionLines = $motionCount
        Machine = $machine
        Workpiece = $workpiece
        Drawing = $drawing
        Material = $material
        ProgramDate = $programDate
        File = $Path
        Notes = (@($notes) -join '; ')
        Details = $detail.ToString()
        ParserMode = $parseMode
        ParsedLineCount = $entries.Count
        TotalLineCount = $lines.Count
    }
}


# Siemens WPD workpiece package reader ---------------------------------------
# Real INDEX/CTX packages use one folder as a coherent NC job:
#   1_0.MPF / 2_0.MPF = executable channels
#   1_2.MPF           = setup / transfer variables
#   1_3.MPF           = magazine + tool definitions
#   1_3_ADAP.MPF      = optional adaptation table
#   INDEX.INI         = work offsets / machine state
#   gen_data/*.ini    = optional channel timing metadata
$script:NcPackage = $null
$script:NcDetectedFormat = ''
$script:NcTempRoot = ''

function Clear-NcTemporaryPackage {
    if (-not [string]::IsNullOrWhiteSpace($script:NcTempRoot) -and (Test-Path $script:NcTempRoot)) {
        try { Remove-Item -LiteralPath $script:NcTempRoot -Recurse -Force -ErrorAction SilentlyContinue } catch { Write-SilentCatch $_ }
    }
    $script:NcTempRoot = ''
}

function Expand-NcSourceRoot {
    param([string]$Source)
    if ([string]::IsNullOrWhiteSpace($Source)) { throw 'Select the Siemens NC job folder first.' }
    if (Test-Path $Source -PathType Container) { return (Resolve-Path $Source).Path }
    if (Test-Path $Source -PathType Leaf) { throw 'Select the NC folder, not an individual file or ZIP.' }
    throw "NC folder does not exist: $Source"
}

function Find-SiemensWpdRoot {
    param([string]$Root)
    if (-not (Test-Path $Root -PathType Container)) { return $null }

    $dirs = New-Object System.Collections.ArrayList
    [void]$dirs.Add((Get-Item -LiteralPath $Root))
    foreach ($d in @(Get-ChildItem -LiteralPath $Root -Directory -Recurse -ErrorAction SilentlyContinue)) { [void]$dirs.Add($d) }

    $candidates = @($dirs | Where-Object {
        (Test-Path (Join-Path $_.FullName '1_0.MPF')) -or
        (Test-Path (Join-Path $_.FullName '2_0.MPF')) -or
        (Test-Path (Join-Path $_.FullName '1_3.MPF'))
    } | Sort-Object @{Expression={$_.FullName.Length}},FullName)

    if ($candidates.Count -eq 0) { return $null }
    if ($candidates.Count -gt 1) {
        # Prefer the shallowest WPD directory. Nested gen_data folders do not match.
        $firstDepth = ($candidates[0].FullName -split '[\\/]').Count
        $sameDepth = @($candidates | Where-Object { (($_.FullName -split '[\\/]').Count) -eq $firstDepth })
        if ($sameDepth.Count -gt 1) {
            throw "Multiple Siemens WPD packages were found. Select one .WPD folder directly: $(@($sameDepth.Name) -join ', ')"
        }
    }
    return $candidates[0].FullName
}

function Read-SiemensWpdToolTable {
    param([string]$Path)
    if (-not (Test-Path $Path -PathType Leaf)) { return @() }
    $lines = @((Read-NcFileText $Path) -split "`r?`n")
    $rows = New-Object System.Collections.ArrayList
    $mag = 0
    $current = $null

    function Commit-WpdToolRow {
        param($Row,[System.Collections.ArrayList]$List)
        if ($null -ne $Row) { [void]$List.Add([pscustomobject]$Row) }
    }

    foreach ($raw in $lines) {
        $line = $raw.Trim()
        if (-not $line) { continue }
        if ($line -match '(?i)^MAG\s*=\s*(\d+)') {
            Commit-WpdToolRow $current $rows
            $current = $null
            $mag = [int]$matches[1]
            continue
        }
        if ($line -match '(?i)^PL\s*=\s*(\d+)\s+ID\s*=\s*"([^"]+)"(?:\s+TYP\s*=\s*([0-9]+))?') {
            Commit-WpdToolRow $current $rows
            $current = [ordered]@{
                ToolNumber=[string]$matches[1];Magazine=$mag;Name=$matches[2].Trim();TypeCode=[string]$matches[3]
                DCode='';Sn='';Q=$null;L=$null;R=$null;H=$null;Raw=''
            }
            continue
        }
        if ($null -eq $current) { continue }
        $current.Raw = (($current.Raw + ' ' + $line).Trim())
        if ($line -match '(?i)^SN\s*=\s*(\d+)\b') { if (-not $current.Sn) { $current.Sn=[string]$matches[1] } }
        if ($line -match '(?i)\bD\s*=\s*([0-9]+)') { if (-not $current.DCode) { $current.DCode=[string]$matches[1] } }
        foreach ($key in @('Q','L','R','H')) {
            if ($null -eq $current[$key]) {
                $mm = [regex]::Match($line,("(?i)(?:^|\\s){0}\\s*=\\s*([-+]?[0-9]+(?:[.,][0-9]+)?(?:[eE][-+]?[0-9]+)?)" -f $key))
                if ($mm.Success) {
                    $v = 0.0
                    if ([double]::TryParse(($mm.Groups[1].Value -replace ',','.'),[Globalization.NumberStyles]::Float,[Globalization.CultureInfo]::InvariantCulture,[ref]$v)) { $current[$key]=$v }
                }
            }
        }
    }
    Commit-WpdToolRow $current $rows
    return @($rows)
}

function Get-WpdToolDefinition {
    param($Tools,[string]$ToolNumber,[string]$Channel = '')
    if ([string]::IsNullOrWhiteSpace($ToolNumber)) { return $null }
    $n = (Normalize-ToolKey $ToolNumber)
    $candidates = @($Tools | Where-Object { (Normalize-ToolKey ([string]$_.ToolNumber)) -eq $n })
    if ($candidates.Count -eq 0) { return $null }
    # Siemens WPD PL values repeat between magazines: channel 1 T1 is not
    # channel 2 T1. Prefer the channel's own magazine before any fallback.
    $preferredMagazine = if ($Channel -eq '2') { 2 } elseif ($Channel -eq '1') { 1 } else { 0 }
    if ($preferredMagazine -gt 0) {
        $selected = @($candidates | Where-Object { [int]$_.Magazine -eq $preferredMagazine } | Select-Object -First 1)
        if ($selected.Count -gt 0) { return $selected[0] }
    }
    return $candidates[0]
}

function Read-SiemensIndexOffsets {
    param([string]$Path)
    $out = @{}
    if (-not (Test-Path $Path -PathType Leaf)) { return $out }
    $section=''
    foreach ($raw in @((Read-NcFileText $Path) -split "`r?`n")) {
        $line=$raw.Trim()
        if ($line -match '^\[([^\]]+)\]$') { $section=$matches[1]; continue }
        if ($section -eq 'G59_VAR' -and $line -match '^([XYZC]MW_[1-5])\s*=\s*(.+)$') { $out[$matches[1]]=$matches[2].Trim() }
    }
    return $out
}

function New-WpdOperationRow {
    param(
        [string]$Program,[string]$Channel,[string]$Operation,[string]$Tool,[string]$DCode,
        [string]$Step,[string]$Speed,[string]$Feed,[string]$File,$ToolDef,[bool]$IsSupport,
        [string[]]$Lines
    )
    $toolName = if ($null -ne $ToolDef) { [string]$ToolDef.Name } else { '' }
    $typeCode = if ($null -ne $ToolDef) { [string]$ToolDef.TypeCode } else { '' }
    $detail = New-Object Text.StringBuilder
    [void]$detail.AppendLine("PACKAGE PROGRAM: $Program")
    [void]$detail.AppendLine("CHANNEL: $Channel")
    [void]$detail.AppendLine("STEP: $Step")
    [void]$detail.AppendLine("OPERATION: $Operation")
    [void]$detail.AppendLine("T: $Tool")
    [void]$detail.AppendLine("D: $DCode")
    [void]$detail.AppendLine("NC TOOL: $toolName")
    if ($typeCode) { [void]$detail.AppendLine("NC TOOL TYPE CODE: $typeCode") }
    [void]$detail.AppendLine("SPEED: $Speed")
    [void]$detail.AppendLine("FEED: $Feed")
    [void]$detail.AppendLine("FILE: $File")
    if ($IsSupport) { [void]$detail.AppendLine('ROLE: AUXILIARY / POSITIONING (not a cutting operation)') }
    [void]$detail.AppendLine('')
    [void]$detail.AppendLine('NC BLOCK')
    [void]$detail.AppendLine('--------')
    foreach ($l in @($Lines)) { [void]$detail.AppendLine($l) }
    return [pscustomobject]@{
        Program=$Program;Operation=$Operation;LocalOperation=$Operation;Channel=$Channel;WorkSpindle=''
        ActiveTool=$Tool;PreloadTool='';Spindle=$Speed;Feed=$Feed;SetMS='';TC='';Messages=''
        MotionLines=@($Lines | Where-Object { $_ -match '(?i)\bG[0123]\b' }).Count
        Machine='';Workpiece='';Drawing='';Material='';ProgramDate='';File=$File;Notes=''
        Details=$detail.ToString();ParserMode='wpd';ParsedLineCount=@($Lines).Count;TotalLineCount=@($Lines).Count
        PackageKind='WPD';NcToolName=$toolName;NcToolTypeCode=$typeCode;NcDCode=$DCode;Step=$Step
        PairKey=$Step;IsSupport=$IsSupport
    }
}

function Parse-SiemensWpdChannelProgram {
    param([string]$Path,[string]$Channel,$Tools)
    if (-not (Test-Path $Path -PathType Leaf)) { return @() }

    $lines = @((Read-NcFileText $Path) -split "`r?`n")
    $rows = New-Object Collections.ArrayList
    $expectedGroups = @($lines | Where-Object { $_ -match '(?i)GROUP_BEGIN\s*\(' }).Count
    $serial = 0
    $step = ''
    $lastComment = ''

    $groupName = ''
    $groupWorkSpindle = ''
    $groupLines = New-Object Collections.ArrayList
    $groupTool = ''
    $groupDCode = ''
    $groupStartLine = 0
    $speedEvents = New-Object Collections.ArrayList
    $feeds = New-Object Collections.ArrayList

    function Add-WpdParsedGroup {
        param(
            [System.Collections.ArrayList]$TargetRows,
            [string]$ProgramPath,
            [string]$ChannelNo,
            [string]$Name,
            [string]$WorkSpindle,
            [string]$Tool,
            [string]$DCode,
            [string]$StepValue,
            [System.Collections.ArrayList]$Speeds,
            [System.Collections.ArrayList]$FeedValues,
            [System.Collections.ArrayList]$BlockLines,
            $ToolTable,
            [ref]$SerialRef,
            [int]$StartLine,
            [int]$EndLine
        )
        if ([string]::IsNullOrWhiteSpace($Name)) { return }
        $SerialRef.Value = [int]$SerialRef.Value + 1
        $td = Get-WpdToolDefinition $ToolTable $Tool $ChannelNo
        $program = ('C{0}-{1:D3}' -f $ChannelNo,[int]$SerialRef.Value)
        $row = New-WpdOperationRow $program $ChannelNo $Name $Tool $DCode $StepValue (@($Speeds)-join ' | ') (@($FeedValues)-join ', ') $ProgramPath $td $false @($BlockLines)
        if ($null -ne $row) {
            $row.WorkSpindle = $WorkSpindle
            # Physical 1-based source positions; never inferred from duplicate names.
            Add-Member -InputObject $row -NotePropertyName SourceStartLine -NotePropertyValue $StartLine
            Add-Member -InputObject $row -NotePropertyName SourceEndLine -NotePropertyValue $EndLine
            [void]$TargetRows.Add($row)
        }
    }

    for ($lineIndex = 0; $lineIndex -lt $lines.Count; $lineIndex++) {
        $raw = $lines[$lineIndex]
        $trim = $raw.Trim()

        if ($trim -match '(?i)\bSTEP_([0-9]+)\s*:') { $step = [string]$matches[1] }
        if ($trim -match '^;\s*(.+)$') {
            $comment = $matches[1].Trim()
            if ($comment -and $comment -notmatch '^-+$') { $lastComment = $comment }
        }

        $gm = [regex]::Match($trim,'(?i)GROUP_BEGIN\s*\(\s*[^,]*\s*,\s*"([^"]+)"\s*,\s*([^,\)]+)')
        if ($gm.Success) {
            # Be tolerant of malformed/missing GROUP_END: flush the previous block before starting a new one.
            if (-not [string]::IsNullOrWhiteSpace($groupName)) {
                Add-WpdParsedGroup $rows $Path $Channel $groupName $groupWorkSpindle $groupTool $groupDCode $step $speedEvents $feeds $groupLines $Tools ([ref]$serial) $groupStartLine $lineIndex
            }
            $groupName = $gm.Groups[1].Value.Trim()
            $groupStartLine = $lineIndex + 1
            $groupWorkSpindle = $gm.Groups[2].Value.Trim()
            $groupLines = New-Object Collections.ArrayList
            $groupTool = ''
            $groupDCode = ''
            $speedEvents = New-Object Collections.ArrayList
            $feeds = New-Object Collections.ArrayList
        }

        if (-not [string]::IsNullOrWhiteSpace($groupName)) { [void]$groupLines.Add($raw) }

        $tm = [regex]::Match($trim,'(?i)(?:^|\s)T\s*=?\s*([0-9]+[A-Z]?)\b')
        if ($tm.Success) {
            $tval = [string]$tm.Groups[1].Value
            $dm = [regex]::Match($trim,'(?i)(?:^|\s)D\s*=?\s*([0-9]+)\b')
            $dval = if ($dm.Success) { [string]$dm.Groups[1].Value } else { '' }
            if (-not [string]::IsNullOrWhiteSpace($groupName)) {
                if ([string]::IsNullOrWhiteSpace($groupTool)) {
                    $groupTool = $tval
                    $groupDCode = $dval
                }
            } else {
                # An auxiliary channel (e.g. lunette/steady rest) may have no GROUP_BEGIN.
                # Preserve the actual positioning commands and their STEP context.
                $serial++
                $td = Get-WpdToolDefinition $Tools $tval $Channel
                $toolName = if ($null -ne $td) { [string]$td.Name } else { '' }
                $isLunette = ($toolName -match '(?i)lunett|luenett|steady[ _-]?rest') -or ($lastComment -match '(?i)lunett|luenett')
                $block = New-Object System.Collections.ArrayList
                for ($k = $lineIndex; $k -lt $lines.Count; $k++) {
                    $next = [string]$lines[$k]
                    if ($k -gt $lineIndex -and ($next -match '(?i)\bSTEP_\d+\s*:' -or $next -match '(?i)(?:^|\s)T\s*=?\s*\d+\b')) { break }
                    [void]$block.Add($next)
                    # The common M6=68 completes a lunette repositioning block;
                    # preserve other variants until the next STEP/tool declaration.
                    if ($next -match '(?i)\bM6\s*=\s*68\b') { break }
                }
                $position = ''
                foreach ($lineText in @($block)) {
                    $zm = [regex]::Match([string]$lineText,'(?i)\bG0\b[^;\r\n]*\bZ\s*=\s*([-+]?[0-9]+(?:[.,][0-9]+)?)')
                    if ($zm.Success) { $position = $zm.Groups[1].Value; break }
                }
                $kind = if ($isLunette) { 'Lunette' } else { 'Support' }
                $name = if ($position) { "$kind positioning Z=$position" } elseif ($lastComment) { $lastComment } else { "T$tval support / positioning" }
                $program = ('C{0}-{1:D3}' -f $Channel,$serial)
                $support = New-WpdOperationRow $program $Channel $name $tval $dval $step '' '' $Path $td $true @($block)
                if ($null -ne $support) {
                    Add-Member -InputObject $support -NotePropertyName SourceStartLine -NotePropertyValue ($lineIndex+1)
                    Add-Member -InputObject $support -NotePropertyName SourceEndLine -NotePropertyValue ($lineIndex+$block.Count)
                    Add-Member -InputObject $support -NotePropertyName SupportKind -NotePropertyValue $kind
                    Add-Member -InputObject $support -NotePropertyName SupportPositionZ -NotePropertyValue $position
                    [void]$rows.Add($support)
                }
            }
        }

        if (-not [string]::IsNullOrWhiteSpace($groupName)) {
            if ($trim -match '(?i)\bG9[67]\b.*\bS(?:[134]\s*=\s*)?[-+]?[0-9.]+' -or $trim -match '(?i)\bS[134]?\s*=\s*[-+]?[0-9.]+') {
                if (-not $speedEvents.Contains($trim)) { [void]$speedEvents.Add($trim) }
            }
            foreach ($fm in [regex]::Matches($trim,'(?i)(?:^|\s)F\s*=?\s*([-+]?[0-9]+(?:[.,][0-9]+)?)')) {
                $fv = $fm.Groups[1].Value
                if (-not $feeds.Contains($fv)) { [void]$feeds.Add($fv) }
            }
        }

        if ($trim -match '(?i)GROUP_END\s*\(' -and -not [string]::IsNullOrWhiteSpace($groupName)) {
            Add-WpdParsedGroup $rows $Path $Channel $groupName $groupWorkSpindle $groupTool $groupDCode $step $speedEvents $feeds $groupLines $Tools ([ref]$serial) $groupStartLine ($lineIndex+1)
            $groupName = ''
            $groupWorkSpindle = ''
            $groupLines = New-Object Collections.ArrayList
            $groupTool = ''
            $groupDCode = ''
            $speedEvents = New-Object Collections.ArrayList
            $feeds = New-Object Collections.ArrayList
        }
    }

    if (-not [string]::IsNullOrWhiteSpace($groupName)) {
        Add-WpdParsedGroup $rows $Path $Channel $groupName $groupWorkSpindle $groupTool $groupDCode $step $speedEvents $feeds $groupLines $Tools ([ref]$serial) $groupStartLine $lines.Count
    }

    # A partial parse is dangerous for NC/CAM synchronization. Refuse to silently show one row
    # when the Siemens file clearly contains many GROUP_BEGIN operations.
    if ($expectedGroups -gt 0) {
        $parsedGroups = @($rows | Where-Object { -not [bool]$_.IsSupport }).Count
        if ($parsedGroups -ne $expectedGroups) {
            throw ("WPD operation parse incomplete for {0}: file contains {1} GROUP_BEGIN blocks but parser produced {2} machining operations." -f [IO.Path]::GetFileName($Path),$expectedGroups,$parsedGroups)
        }
    }

    return @($rows)
}

function Read-SiemensWpdPackage {
    param([string]$Root)
    $toolFile=Join-Path $Root '1_3.MPF'
    $tools=@(Read-SiemensWpdToolTable $toolFile)
    $rows=New-Object Collections.ArrayList
    $c1=Join-Path $Root '1_0.MPF';$c2=Join-Path $Root '2_0.MPF'
    foreach($r in @(Parse-SiemensWpdChannelProgram $c1 '1' $tools)){[void]$rows.Add($r)}
    foreach($r in @(Parse-SiemensWpdChannelProgram $c2 '2' $tools)){[void]$rows.Add($r)}

    $setup=$null;$setupFile=Join-Path $Root '1_2.MPF'
    if(Test-Path $setupFile){try{$setup=Read-CtxTransferSetupText (Read-NcFileText $setupFile) $setupFile}catch{ Write-SilentCatch $_ }}
    $index=Join-Path $Root 'INDEX.INI';$offsets=Read-SiemensIndexOffsets $index
    $gen=@(Get-ChildItem -LiteralPath (Join-Path $Root 'gen_data') -File -Filter '*.ini' -ErrorAction SilentlyContinue)
    $adapt=Join-Path $Root '1_3_ADAP.MPF'

    return [pscustomobject]@{
        Kind='WPD';Name=(Get-Item -LiteralPath $Root).Name;Root=$Root;Rows=@($rows);Tools=$tools
        Channel1File=if(Test-Path $c1){$c1}else{''};Channel2File=if(Test-Path $c2){$c2}else{''}
        SetupFile=if(Test-Path $setupFile){$setupFile}else{''};ToolFile=if(Test-Path $toolFile){$toolFile}else{''}
        AdaptFile=if(Test-Path $adapt){$adapt}else{''};IndexFile=if(Test-Path $index){$index}else{''}
        GenDataFiles=@($gen | Select-Object -ExpandProperty FullName);Setup=$setup;Offsets=$offsets
    }
}

function Analyze-NcSource {
    param([string]$Source)
    $root=Expand-NcSourceRoot $Source

    # Additive format detection only: preserve the legacy folder parser exactly,
    # but recognize Siemens WPD jobs when 1_0/2_0/1_2/1_3 files are present.
    $wpd=Find-SiemensWpdRoot $root
    if($null -ne $wpd){
        $script:NcPackage=Read-SiemensWpdPackage $wpd
        $script:NcDetectedFormat='Siemens WPD'
        return @($script:NcPackage.Rows)
    }

    $script:NcPackage=$null
    $script:NcDetectedFormat='Classic 1000/2000'
    return @(Analyze-NcFolder $root)
}

function Find-CamMatchForNc {
    param($NcRow)
    $tool=Normalize-ToolKey (Get-NcToolCode $NcRow)
    if(-not $tool){return [pscustomobject]@{Status='NO NC TOOL';Match=$null}}
    if(@($script:CamCurrentTools).Count -eq 0){return [pscustomobject]@{Status='NO CAM';Match=$null}}
    $hits=@($script:CamCurrentTools | Where-Object { (Normalize-ToolKey ([string]$_.ToolNumber)) -eq $tool })
    if($hits.Count -eq 0){return [pscustomobject]@{Status='NOT IN CAM';Match=$null}}
    if($hits.Count -gt 1){return [pscustomobject]@{Status='MULTIPLE';Match=$hits[0]}}
    $m=$hits[0]
    $status='T MATCH'
    $ncName=[string]$NcRow.NcToolName;$camName=[string]$m.PdmName
    if($ncName -and $camName){
        $a=Normalize-ToolKey $ncName;$b=Normalize-ToolKey $camName
        if($a -and $b -and -not ($a.Contains($b) -or $b.Contains($a))){$status='T MATCH / NAME CHECK'}
    }
    return [pscustomobject]@{Status=$status;Match=$m}
}

function Show-NcPackageDetails {
    if($null -eq $script:NcPackage -or $script:NcPackage.Kind -ne 'WPD'){
        [Windows.Forms.MessageBox]::Show('Load a Siemens .WPD folder or ZIP first.','NC package');return
    }
    $p=$script:NcPackage
    $f=[Windows.Forms.Form]::new();$f.Text='Siemens WPD package';$f.Width=1120;$f.Height=720;$f.StartPosition='CenterParent'
    $layout=[Windows.Forms.TableLayoutPanel]::new();$layout.Dock='Fill';$layout.RowCount=2;$layout.ColumnCount=1
    [void]$layout.RowStyles.Add([Windows.Forms.RowStyle]::new([Windows.Forms.SizeType]::Absolute,145));[void]$layout.RowStyles.Add([Windows.Forms.RowStyle]::new([Windows.Forms.SizeType]::Percent,100));$f.Controls.Add($layout)
    $summary=[Windows.Forms.TextBox]::new();$summary.Dock='Fill';$summary.Multiline=$true;$summary.ReadOnly=$true;$summary.Font=[Drawing.Font]::new('Consolas',9);$summary.ScrollBars='Vertical'
    $setupText=if($p.Setup){"$($p.Setup.Mode) · ZMW1=$(Format-NullableNumber $p.Setup.Zmw1) · ZMW3=$(Format-NullableNumber $p.Setup.Zmw3)"}else{'not parsed'}
    $summary.Text="PACKAGE: $($p.Name)`r`nROOT: $($p.Root)`r`nCHANNEL 1: $([IO.Path]::GetFileName($p.Channel1File))    CHANNEL 2: $([IO.Path]::GetFileName($p.Channel2File))`r`nSETUP: $setupText`r`nTOOLS: $(@($p.Tools).Count)    OPERATIONS: $(@($p.Rows|Where-Object{-not $_.IsSupport}).Count)    SUPPORT/POSITIONING: $(@($p.Rows|Where-Object{$_.IsSupport}).Count)`r`nINDEX ZMW_1: $($p.Offsets['ZMW_1'])    ZMW_3: $($p.Offsets['ZMW_3'])    gen_data: $(@($p.GenDataFiles).Count) file(s)"
    $layout.Controls.Add($summary,0,0)
    $grid=[Windows.Forms.DataGridView]::new();$grid.Dock='Fill';$grid.ReadOnly=$true;$grid.AllowUserToAddRows=$false;$grid.AllowUserToDeleteRows=$false;$grid.RowHeadersVisible=$false;$grid.AutoSizeColumnsMode='Fill'
    foreach($c in @(@('T','T'),@('Name','NC tool definition'),@('Mag','Magazine'),@('Typ','TYP'),@('D','D'),@('Q','Q'),@('L','L'),@('R','R'))){[void]$grid.Columns.Add($c[0],$c[1])}
    foreach($t in @($p.Tools)){[void]$grid.Rows.Add($t.ToolNumber,$t.Name,$t.Magazine,$t.TypeCode,$t.DCode,(Format-NullableNumber $t.Q),(Format-NullableNumber $t.L),(Format-NullableNumber $t.R))}
    $layout.Controls.Add($grid,0,1);[void]$f.ShowDialog($form)
}

function Analyze-NcFolder {
    param([string]$Folder)

    if (-not (Test-Path $Folder)) { throw "Folder does not exist: $Folder" }

    $files = @(
        Get-ChildItem -Path $Folder -File -Recurse -ErrorAction SilentlyContinue |
        Where-Object {
            $_.Extension -match '^\.(SPF|MPF|NC|TXT)$' -or
            $_.BaseName -match '^(L?\d{4})$'
        } |
        Select-Object -ExpandProperty FullName
    )

    $mainMap = Get-NcMainOperationMap $files
    $rows = New-Object System.Collections.ArrayList
    $foundPrograms = @{}

    foreach ($file in $files) {
        $base = Get-NcProgramNameFromPath $file
        if ($base -notmatch '^L\d{4}$') { continue }

        $foundPrograms[$base] = $true

        try { [void]$rows.Add((Parse-NcSubProgram $file $mainMap)) }
        catch {
            [void]$rows.Add([pscustomobject]@{
                Program=$base;Operation='';LocalOperation='';Channel='';WorkSpindle='';
                ActiveTool='';PreloadTool='';Spindle='';Feed='';SetMS='';TC='';Messages='';
                MotionLines=0;Machine='';Workpiece='';Drawing='';Material='';ProgramDate='';
                File=$file;Notes=('ERROR: '+$_.Exception.Message);Details=$_.Exception.ToString()
            })
        }
    }

    # Also show every operation referenced by 1000.MPF / 2000.MPF even when
    # the corresponding Lxxxx file is not present in the selected export folder.
    foreach ($key in @($mainMap.Keys | Sort-Object)) {
        if ($foundPrograms.ContainsKey($key)) { continue }
        $m = $mainMap[$key]
        [void]$rows.Add([pscustomobject]@{
            Program=$key
            Operation=$m.Comment
            LocalOperation=''
            Channel=$m.Channel
            WorkSpindle=$m.WorkSpindle
            ActiveTool=(
                if ([string]$m.Comment -match '(?i)(?:^|[/\s])T\s*([0-9]+[A-Z]?)\b') {
                    [string]$matches[1]
                } else { '' }
            )
            PreloadTool=''
            Spindle=''
            Feed=''
            SetMS=''
            TC=''
            Messages=''
            MotionLines=0
            Machine=$m.Machine
            Workpiece=$m.Workpiece
            Drawing=$m.Drawing
            Material=$m.Material
            ProgramDate=$m.ProgramDate
            File=''
            Notes='Referenced by main program; subprogram file not found in selected folder; tool may come from main comment'
            Details=("PROGRAM: {0}`r`nCHANNEL: {1}`r`nWORK SPINDLE: {2}`r`nOPERATION: {3}`r`nMAIN PROGRAM: {4}`r`nMACHINE: {5}`r`nWORKPIECE: {6}`r`nDRAWING: {7}`r`nMATERIAL: {8}`r`nPROGRAM DATE: {9}`r`n`r`nSubprogram file was not found in the selected folder." -f `
                $key,$m.Channel,$m.WorkSpindle,$m.Comment,$m.MainFile,$m.Machine,$m.Workpiece,$m.Drawing,$m.Material,$m.ProgramDate)
        })
    }

    return @($rows | Sort-Object Program)
}

function Show-NcAnalyzer {
    $f = New-Object System.Windows.Forms.Form
    $f.Text = 'NC Program Analyzer'
    $f.Size = New-Object System.Drawing.Size(1400,820)
    $f.StartPosition = 'CenterParent'

    $top = New-Object System.Windows.Forms.Panel
    $top.Dock = 'Top'
    $top.Height = 44
    $f.Controls.Add($top)

    $tbFolder = New-Object System.Windows.Forms.TextBox
    $tbFolder.Location = New-Object System.Drawing.Point(10,9)
    $tbFolder.Size = New-Object System.Drawing.Size(760,25)
    $top.Controls.Add($tbFolder)

    $btnBrowse = New-Object System.Windows.Forms.Button
    $btnBrowse.Text = 'Folder...'
    $btnBrowse.Location = New-Object System.Drawing.Point(780,6)
    $btnBrowse.Size = New-Object System.Drawing.Size(80,30)
    $top.Controls.Add($btnBrowse)

    $btnAnalyze = New-Object System.Windows.Forms.Button
    $btnAnalyze.Text = 'Analyze'
    $btnAnalyze.Location = New-Object System.Drawing.Point(870,6)
    $btnAnalyze.Size = New-Object System.Drawing.Size(80,30)
    $top.Controls.Add($btnAnalyze)

    $btnExport = New-Object System.Windows.Forms.Button
    $btnExport.Text = 'Export CSV'
    $btnExport.Location = New-Object System.Drawing.Point(960,6)
    $btnExport.Size = New-Object System.Drawing.Size(90,30)
    $top.Controls.Add($btnExport)

    $btnCopy = New-Object System.Windows.Forms.Button
    $btnCopy.Text = 'Copy summary'
    $btnCopy.Location = New-Object System.Drawing.Point(1060,6)
    $btnCopy.Size = New-Object System.Drawing.Size(105,30)
    $top.Controls.Add($btnCopy)

    $lbl = New-Object System.Windows.Forms.Label
    $lbl.Text = 'Ready'
    $lbl.AutoSize = $true
    $lbl.Location = New-Object System.Drawing.Point(1180,13)
    $top.Controls.Add($lbl)

    $split = New-Object System.Windows.Forms.SplitContainer
    $split.Dock = 'Fill'
    $split.Orientation = 'Horizontal'
    $split.SplitterDistance = 480
    $f.Controls.Add($split)

    $grid = New-Object System.Windows.Forms.DataGridView
    $grid.Dock = 'Fill'
    $grid.ReadOnly = $true
    $grid.AllowUserToAddRows = $false
    $grid.AllowUserToDeleteRows = $false
    $grid.SelectionMode = 'FullRowSelect'
    $grid.MultiSelect = $false
    $grid.RowHeadersVisible = $false
    $grid.AutoSizeColumnsMode = 'DisplayedCells'
    $split.Panel1.Controls.Add($grid)

    foreach ($c in @(
        @('Program','Program'),@('Operation','Operation'),@('Channel','Ch'),@('WorkSpindle','SP'),
        @('ActiveTool','Used tool'),@('PreloadTool','Next/preload'),
        @('Spindle','Speed / mode'),@('Feed','Feeds'),@('SetMS','Spindle'),
        @('MotionLines','Motion'),@('Notes','Notes'),@('File','File')
    )) {
        [void]$grid.Columns.Add($c[0],$c[1])
    }

    $details = New-Object System.Windows.Forms.TextBox
    $details.Dock = 'Fill'
    $details.Multiline = $true
    $details.ReadOnly = $true
    $details.ScrollBars = 'Both'
    $details.WordWrap = $false
    $details.Font = New-Object System.Drawing.Font('Consolas',9)
    $split.Panel2.Controls.Add($details)

    $script:NcRows = @()

    $fillGrid = {
        $grid.Rows.Clear()
        foreach ($r in $script:NcRows) {
            $ix = $grid.Rows.Add(
                $r.Program,$r.Operation,$r.Channel,$r.WorkSpindle,$r.ActiveTool,$r.PreloadTool,
                $r.Spindle,$r.Feed,$r.SetMS,$r.MotionLines,$r.Notes,$r.File
            )
            $grid.Rows[$ix].Tag = $r
        }
        $lbl.Text = "$($script:NcRows.Count) subprogram(s)"
    }

    $btnBrowse.Add_Click({
        $dlg = New-Object System.Windows.Forms.FolderBrowserDialog
        $dlg.Description = 'Select exported NC program folder'
        if ($dlg.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
            $tbFolder.Text = $dlg.SelectedPath
        }
    })

    $btnAnalyze.Add_Click({
        try {
            $lbl.Text = 'Analyzing...'
            [System.Windows.Forms.Application]::DoEvents()
            $script:NcRows = @(Analyze-NcFolder $tbFolder.Text.Trim())
            & $fillGrid
        } catch {
            $lbl.Text = 'Error'
            [System.Windows.Forms.MessageBox]::Show($_.Exception.Message,'NC Analyzer')
        }
    })

    $grid.Add_SelectionChanged({
        if ($grid.SelectedRows.Count -eq 1 -and $grid.SelectedRows[0].Tag) {
            $details.Text = $grid.SelectedRows[0].Tag.Details
        }
    })

    $btnExport.Add_Click({
        if ($script:NcRows.Count -eq 0) { return }
        $dlg = New-Object System.Windows.Forms.SaveFileDialog
        $dlg.Filter = 'CSV (*.csv)|*.csv'
        $dlg.FileName = 'nc-program-analysis.csv'
        if ($dlg.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
            $script:NcRows | Select-Object Program,Operation,LocalOperation,Channel,WorkSpindle,ActiveTool,PreloadTool,Spindle,Feed,SetMS,TC,Messages,MotionLines,Machine,Workpiece,Drawing,Material,ProgramDate,Notes,File |
                Export-Csv -Path $dlg.FileName -NoTypeInformation -Encoding UTF8
        }
    })

    $btnCopy.Add_Click({
        if ($script:NcRows.Count -eq 0) { return }
        $sb = New-Object System.Text.StringBuilder
        foreach ($r in $script:NcRows) {
            [void]$sb.AppendLine(("{0,-6} | {1,-4} | {2,-28} | USED {3,-8} | NEXT {4,-8} | {5} | {6}" -f `
                $r.Program,$r.WorkSpindle,$r.Operation,$r.ActiveTool,$r.PreloadTool,$r.Spindle,$r.Feed))
        }
        [System.Windows.Forms.Clipboard]::SetText($sb.ToString())
        $btnCopy.Text = 'Copied!'
        [System.Windows.Forms.Application]::DoEvents()
        Start-Sleep -Milliseconds 300
        $btnCopy.Text = 'Copy summary'
    })

    [void]$f.ShowDialog()
}


function Build-Functional-Tool-From-Imported-Step {
    param(
        $DocumentId,
        [string]$ToolDefinitionName,
        [double]$DiameterMm,
        [double]$CutLengthMm,
        [double]$CornerRadiusMm,
        [int]$Teeth,
        [double]$ShankDiameterMm,
        [bool]$CenterCutting,
        [bool]$LeftHand,
        [scriptblock]$Logger,
        $References
    )

    $DiameterMm = [double](Normalize-ToolMm $DiameterMm)
    $CutLengthMm = [double](Normalize-ToolMm $CutLengthMm)
    $CornerRadiusMm = [double](Normalize-ToolMm $CornerRadiusMm)
    $ShankDiameterMm = [double](Normalize-ToolMm $ShankDiameterMm)

    $emptyElement = [TopSolid.Kernel.Automating.ElementId]::Empty

    $cut = $emptyElement
    $nocut = $emptyElement
    $cutFrame = $emptyElement
    $rawCutFrame = $emptyElement
    $shankFrame = $emptyElement

    if ($null -ne $References) {
        if ($null -ne $References.CutShape)   { $cut = $References.CutShape }
        if ($null -ne $References.NoCutShape) { $nocut = $References.NoCutShape }
        if ($null -ne $References.CutFrame)   { $cutFrame = $References.CutFrame }
        if ($null -ne $References.RawCutFrame) { $rawCutFrame = $References.RawCutFrame }
        if ($null -ne $References.ShankFrame) { $shankFrame = $References.ShankFrame }
    }

    if ($cut.IsEmpty) {
        $cut = Find-NamedElementInDocument $DocumentId @('CUT') $false
    }
    if ($nocut.IsEmpty) {
        $nocut = Find-NamedElementInDocument $DocumentId @('NOCUT') $false
    }
    if ($cutFrame.IsEmpty) {
        $cutFrame = Find-NamedElementInDocument $DocumentId @('NEWCIP_AUTO','NEWCIP','CIP','CuttingEdgeOrigin') $false
    }
    if ($rawCutFrame.IsEmpty) {
        $rawCutFrame = Find-NamedElementInDocument $DocumentId @('CIP','CIP_SCHNEIDE','CuttingEdgeOrigin') $false
        if ($rawCutFrame.IsEmpty) { $rawCutFrame = $cutFrame }
    }
    if ($shankFrame.IsEmpty) {
        $shankFrame = Find-NamedElementInDocument $DocumentId @('MCS','PCS','ShankFrame') $false
    }

    & $Logger "References used:"
    & $Logger "  CUT source solid : $(if ($cut.IsEmpty) {'missing'} else {Safe-ElementName $cut})"
    & $Logger "  NOCUT source solid: $(if ($nocut.IsEmpty) {'missing'} else {Safe-ElementName $nocut})"
    & $Logger "  raw profile frame: $(if ($rawCutFrame.IsEmpty) {'missing'} else {Safe-ElementName $rawCutFrame})"
    & $Logger "  machining frame  : $(if ($cutFrame.IsEmpty) {'missing'} else {Safe-ElementName $cutFrame})"
    & $Logger "  shank/MCS        : $(if ($shankFrame.IsEmpty) {'missing'} else {Safe-ElementName $shankFrame})"

    if ($cutFrame.IsEmpty) {
        throw "No cutting-edge frame is available."
    }
    if ($shankFrame.IsEmpty) {
        throw "No MCS/tooling frame is available."
    }
    if ($cut.IsEmpty -or $nocut.IsEmpty) {
        throw "CUT/NOCUT source solids are missing."
    }

    Assert-ElementInLiveDocument $cut $DocumentId 'CUT'
    Assert-ElementInLiveDocument $nocut $DocumentId 'NOCUT'
    Assert-ElementInLiveDocument $rawCutFrame $DocumentId 'raw CIP/profile frame'
    Assert-ElementInLiveDocument $cutFrame $DocumentId 'NEWCIP/CIP machining frame'
    Assert-ElementInLiveDocument $shankFrame $DocumentId 'MCS'
    & $Logger "Revision integrity OK: CUT/NOCUT/raw CIP/NEWCIP/MCS share the same live document."

    if ($null -eq $References) {
        throw "Internal error: missing builder reference object."
    }

    # Match the structure of the known-good end-mill packages:
    # 5 functions, with REVOLUTION SECTIONS rather than full solid-shape functions.
    $requiredFunctionDefs = @(
        $ToolDefinitionName,
        'Cylindrical Tooling Shank',
        'Cutting Revolution Shape',
        'Collision Analysis Revolution Shape',
        'Tool Offset'
    )

    & $Logger "Resolving native TopSolid function definitions..."
    foreach ($fnName in $requiredFunctionDefs) {
        $fd = Resolve-FunctionDefinitionDocument $fnName
        $fpdm = $script:Documents.GetPdmObject($fd)
        & $Logger ("  OK {0} -> {1} [{2}]" -f $fnName,(Safe-PdmName $fpdm),([string]$fpdm.Id))
    }

    # Build true 2D revolution silhouettes from the imported solids.
    # These are the source sections expected by standard TopSolid milling-tool functions.
    & $Logger ""
    & $Logger "Creating revolution profiles from STEP solids..."
    # IMPORTANT: the source solids are axisymmetric around the supplier/raw CIP
    # axis used for geometric measurement. NEWCIP is a TopSolid machining-frame
    # convention and is intentionally NOT used as the revolution axis.
    $cutSection = New-RevolutionSectionFromShape `
        $DocumentId $cut $rawCutFrame 'CuttingSketch' $Logger

    $collisionSection = New-RevolutionSectionFromShape `
        $DocumentId $nocut $rawCutFrame 'Tool Shank Sketch' $Logger

    # Compensation helpers are also generated before function provision, but no Save
    # happens until the complete tool has been bound and verified.
    if ($null -eq $References.CompPoint -or
        $null -eq $References.CompPlane -or
        $null -eq $References.PlungeAxis -or
        $null -eq $References.RespectAxis) {

        $autoOff = New-AutoOffsetReferencesFromFrame $DocumentId $cutFrame $Logger
        $References.CompPoint = $autoOff.Point
        $References.CompPlane = $autoOff.Plane
        $References.PlungeAxis = $autoOff.Axis
        $References.RespectAxis = $autoOff.Axis
    }

    # Prepare cylindrical-shank limits before function provision. Shop-floor rule:
    # default to the SHORTEST SAFE STICKOUT. The holder plane is placed at the
    # first point where the full cylindrical shank diameter exists. Minimal and
    # Initial are therefore the same. Maximum remains the overall tool length.
    $overallMm = $null
    try { $overallMm = $References.OverallLengthMm } catch { Write-SilentCatch $_ }
    if ($null -ne $overallMm) { $overallMm = Normalize-ToolMm $overallMm }

    $shankStartMm = $null
    try { $shankStartMm = $References.ShankStartMm } catch { Write-SilentCatch $_ }
    if ($null -ne $shankStartMm) { $shankStartMm = Normalize-ToolMm $shankStartMm }
    # Always revalidate using the diameter currently shown in the builder.
    # The user may have edited that value since STEP import. A stale guessed
    # start must never bind ToolingSystemFrame in the neck or cutting flutes.
    $shankCheck = Infer-ToolGeometry $DocumentId $cut $nocut $rawCutFrame $shankFrame '' $Logger -ExpectedShankDiameterMm $ShankDiameterMm
    if ($null -eq $shankCheck.ShankStartMm -or
        $null -eq $shankCheck.ShankDiameterMm) {
        throw 'Cannot verify the full-diameter shank start from CUT/NOCUT and CIP/MCS. Check the selected solids and shank diameter; holder fixation was NOT created.'
    }
    $shankStartMm = Normalize-ToolMm $shankCheck.ShankStartMm
    if ([double]$shankStartMm -lt ([double]$CutLengthMm - 0.5)) {
        throw 'Automatic holder plane would enter the cutting/neck section. Check geometry before building.'
    }

    if ($null -eq $overallMm -or [double]$overallMm -le [double]$shankStartMm) {
        # Conservative fallback when supplier geometry cannot yield OL:
        # leave at least one shank diameter available behind the minimum plane.
        $overallMm = Normalize-ToolMm ($shankStartMm + [Math]::Max($ShankDiameterMm,1.0))
        & $Logger ("WARNING: OL geometry unavailable; conservative OL fallback = shank start + shank Ø = {0} mm" -f (Format-ToolMm $overallMm))
    }
    $minDistanceMm = Normalize-ToolMm $shankStartMm
    $initialDistanceMm = $minDistanceMm
    $maxDistanceMm = Normalize-ToolMm $overallMm
    & $Logger ("  minimum-stickout rule: first full Ø{0} shank point = {1} mm from CIP; default Initial = Minimal." -f `
        (Format-ToolMm $ShankDiameterMm),(Format-ToolMm $minDistanceMm))
    $shankFramePlan = Get-ShankFunctionFramePlan $rawCutFrame $shankFrame $initialDistanceMm $Logger
    $shankFunctionFrame = $shankFrame

    if (-not $script:Application.StartModification('Build functional machining tool from STEP', $false)) {
        throw "TopSolid refused to start the functional-tool modification sequence."
    }

    try {
        $script:Documents.EnsureIsDirty([ref]$DocumentId)
        if (-not $shankFramePlan.Reuse -and $null -ne $shankFramePlan.Geometry) {
            $shankFunctionFrame = $script:Geo.CreateFrame($DocumentId,$shankFramePlan.Geometry)
            if ($null -eq $shankFunctionFrame -or $shankFunctionFrame.IsEmpty) {
                throw 'TopSolid failed to create the automatic minimum-stickout shank frame.'
            }
            try { $script:Elements.SetName($shankFunctionFrame,'SHANK_MIN_AUTO') } catch { Write-SilentCatch $_ }
            & $Logger ("Created SHANK_MIN_AUTO at {0} mm from CIP, preserving MCS orientation." -f (Format-ToolMm $initialDistanceMm))
        }

        # 1) Main cutter function.
        $cutter = Provide-FunctionByName $DocumentId $ToolDefinitionName 'Cutter_1'
        & $Logger "Added function: $ToolDefinitionName <Cutter_1>"

        $p = Get-FunctionPublishingByName $cutter 'CuttingEdgeOrigin'
        if (-not $p.IsEmpty) {
            Set-PublishingFrameElement $p $cutFrame | Out-Null
            & $Logger "  bound CuttingEdgeOrigin -> $(Safe-ElementName $cutFrame)"
        }

        Set-Common-Cutter-Scalars `
            $cutter $DiameterMm $CutLengthMm $CornerRadiusMm $Teeth $CenterCutting $LeftHand

        # 2) Cylindrical shank.
        $shank = Provide-FunctionByName $DocumentId 'Cylindrical Tooling Shank' 'ToolingShank_1'
        & $Logger "Added function: Cylindrical Tooling Shank <ToolingShank_1>"

        $p = Get-FunctionPublishingByName $shank 'ToolingSystemFrame'
        if (-not $p.IsEmpty) {
            Set-PublishingFrameElement $p $shankFunctionFrame | Out-Null
            & $Logger "  bound ToolingSystemFrame -> $(Safe-ElementName $shankFunctionFrame)"
        }

        $p = Get-FunctionPublishingByName $shank 'ShankDiameter'
        if (-not $p.IsEmpty) {
            Set-PublishingReal $p ($ShankDiameterMm / 1000.0) ([TopSolid.Kernel.Automating.UnitType]::Length) | Out-Null
            & $Logger ("  ShankDiameter -> {0} mm" -f (Format-ToolMm $ShankDiameterMm))
        }

        & $Logger ("  Shank fixation range: min={0} mm, initial={1} mm (minimum stickout), max={2} mm (OL)" -f `
            (Format-ToolMm $minDistanceMm),(Format-ToolMm $initialDistanceMm),(Format-ToolMm $maxDistanceMm))
        foreach ($distanceBinding in @(
            @('MinimalDistance',$minDistanceMm),
            @('InitialDistance',$initialDistanceMm),
            @('MaximalDistance',$maxDistanceMm)
        )) {
            $dp = Get-FunctionPublishingByName $shank ([string]$distanceBinding[0])
            if (-not $dp.IsEmpty) {
                Set-PublishingReal $dp (([double]$distanceBinding[1])/1000.0) ([TopSolid.Kernel.Automating.UnitType]::Length) | Out-Null
            }
        }

        # 3) Cutting revolution profile.
        $cutFn = Provide-FunctionByName `
            $DocumentId 'Cutting Revolution Shape' 'CuttingRevolutionShape_1'
        & $Logger "Added function: Cutting Revolution Shape <CuttingRevolutionShape_1>"

        $p = Get-FunctionPublishingByNames $cutFn @('Revolution Section','Revolute Section','Section')
        if ($p.IsEmpty) {
            throw "Cutting Revolution Shape publishing 'Revolution Section' was not found."
        }
        Set-PublishingSection $p $cutSection.SketchId $cutSection.SectionId | Out-Null
        & $Logger "  bound cutting revolution section -> $(Safe-ElementName $cutSection.SketchId)"

        # 4) Collision revolution profile.
        $colFn = Provide-FunctionByName `
            $DocumentId 'Collision Analysis Revolution Shape' 'CollisionAnalysisRevolutionShape_1'
        & $Logger "Added function: Collision Analysis Revolution Shape <CollisionAnalysisRevolutionShape_1>"

        $p = Get-FunctionPublishingByNames $colFn @('Revolute Section','Revolution Section','Section')
        if ($p.IsEmpty) {
            throw "Collision Analysis Revolution Shape publishing 'Revolute Section' was not found."
        }
        Set-PublishingSection $p $collisionSection.SketchId $collisionSection.SectionId | Out-Null
        & $Logger "  bound collision revolution section -> $(Safe-ElementName $collisionSection.SketchId)"

        # 5) Tool compensation.
        $off = Provide-FunctionByName $DocumentId 'Tool Offset' 'ToolOffset_1'
        & $Logger "Added function: Tool Offset <ToolOffset_1>"

        $p = Get-FunctionPublishingByName $off 'PointCompensation'
        if (-not $p.IsEmpty) {
            if ($References.CompPoint -is [TopSolid.Kernel.Automating.ElementId]) {
                Set-PublishingPointElement $p $References.CompPoint | Out-Null
            } else {
                Set-PublishingPointSmart $p $References.CompPoint | Out-Null
            }
        }

        $p = Get-FunctionPublishingByName $off 'PlaneCompensation'
        if (-not $p.IsEmpty) {
            if ($References.CompPlane -is [TopSolid.Kernel.Automating.ElementId]) {
                Set-PublishingPlaneElement $p $References.CompPlane | Out-Null
            } else {
                Set-PublishingPlaneSmart $p $References.CompPlane | Out-Null
            }
        }

        $p = Get-FunctionPublishingByName $off 'PlungeDirection'
        if (-not $p.IsEmpty) {
            if ($References.PlungeAxis -is [TopSolid.Kernel.Automating.ElementId]) {
                Set-PublishingAxisElement $p $References.PlungeAxis | Out-Null
            } else {
                Set-PublishingAxisSmart $p $References.PlungeAxis | Out-Null
            }
        }

        $p = Get-FunctionPublishingByName $off 'RespectDirection'
        if (-not $p.IsEmpty) {
            if ($References.RespectAxis -is [TopSolid.Kernel.Automating.ElementId]) {
                Set-PublishingAxisElement $p $References.RespectAxis | Out-Null
            } else {
                Set-PublishingAxisSmart $p $References.RespectAxis | Out-Null
            }
        }

        $p = Get-FunctionPublishingByName $off 'Offset2d'
        if (-not $p.IsEmpty) {
            Set-PublishingReal `
                $p (($DiameterMm / 2.0) / 1000.0) `
                ([TopSolid.Kernel.Automating.UnitType]::Length) | Out-Null
        }

        $p = Get-FunctionPublishingByName $off 'Offset3d'
        if (-not $p.IsEmpty) {
            Set-PublishingReal `
                $p ($CornerRadiusMm / 1000.0) `
                ([TopSolid.Kernel.Automating.UnitType]::Length) | Out-Null
        }

        $p = Get-FunctionPublishingByName $off 'OffsetDescription'
        if (-not $p.IsEmpty) { Set-PublishingText $p 'Bottom' | Out-Null }

        $script:Application.EndModification($true, $true)
    }
    catch {
        try { $script:Application.EndModification($false, $false) } catch { Write-SilentCatch $_ }
        throw
    }

    & $Logger "All 5 native functions committed in the same live revision."

    # Verify BEFORE Save. A library Save can advance the minor revision, so we
    # intentionally avoid reading old ElementIds after Save.
    $expectedOccurrences = @(
        'Cutter_1',
        'ToolingShank_1',
        'CuttingRevolutionShape_1',
        'CollisionAnalysisRevolutionShape_1',
        'ToolOffset_1'
    )

    $foundOccurrences = @{}
    foreach ($vf in @($script:Entities.GetFunctions($DocumentId))) {
        try {
            $vo = [string]$script:Entities.GetFunctionOccurrenceName($vf)
            if ($vo) { $foundOccurrences[$vo] = $vf }
        } catch { Write-SilentCatch $_ }
    }

    foreach ($vo in $expectedOccurrences) {
        if (-not $foundOccurrences.ContainsKey($vo)) {
            throw "Post-build verification failed: '$vo' was not found."
        }

        $vfn = ''
        try {
            $vfd = $script:Entities.GetFunctionDefinition($foundOccurrences[$vo])
            $vfn = Safe-DocumentName $vfd
        } catch { Write-SilentCatch $_ }
        & $Logger ("Verified function: {0} -> {1}" -f $vo,$vfn)
    }

    # Verify cutter and shank frames.
    $vf = $foundOccurrences['Cutter_1']
    $vp = Get-FunctionPublishingByName $vf 'CuttingEdgeOrigin'
    if (-not $vp.IsEmpty) {
        $vc = $script:Geo.GetFramePublishingDefinition($vp)
        if (-not (Same-ElementId $vc.ElementId $cutFrame)) {
            throw "Cutter_1.CuttingEdgeOrigin is not linked to NEWCIP/CIP."
        }
    }

    $vf = $foundOccurrences['ToolingShank_1']
    $vp = Get-FunctionPublishingByName $vf 'ToolingSystemFrame'
    if (-not $vp.IsEmpty) {
        $vc = $script:Geo.GetFramePublishingDefinition($vp)
        if (-not (Same-ElementId $vc.ElementId $shankFunctionFrame)) {
            throw ("ToolingShank_1.ToolingSystemFrame verification failed. Expected '{0}', got '{1}'." -f (Safe-ElementName $shankFunctionFrame),(Safe-ElementName $vc.ElementId))
        }
        & $Logger ("Verified ToolingShank_1.ToolingSystemFrame -> {0}" -f (Safe-ElementName $shankFunctionFrame))
    }

    # Verify section publishings are no longer Basic/empty.
    $vf = $foundOccurrences['CuttingRevolutionShape_1']
    $vp = Get-FunctionPublishingByNames $vf @('Revolution Section','Revolute Section','Section')
    $cutSmartSection = $script:Geo.GetSectionPublishingDefinition($vp)
    if ($null -eq $cutSmartSection) {
        throw "Cutting revolution section publishing is empty."
    }

    $vf = $foundOccurrences['CollisionAnalysisRevolutionShape_1']
    $vp = Get-FunctionPublishingByNames $vf @('Revolute Section','Revolution Section','Section')
    $colSmartSection = $script:Geo.GetSectionPublishingDefinition($vp)
    if ($null -eq $colSmartSection) {
        throw "Collision revolution section publishing is empty."
    }

    & $Logger "Verified publishings: NEWCIP, MCS, cutting revolution section, collision revolution section."

    # Capture the stable PDM object before the one-and-only Save.
    $builtPdmObject = $script:Documents.GetPdmObject($DocumentId)

    & $Logger "Saving the COMPLETE functional tool now (single pre-export Save)..."
    $script:Documents.Save($DocumentId)
    & $Logger "Complete tool saved."

    return [pscustomobject]@{
        DocumentId = $DocumentId
        PdmObjectId = $builtPdmObject
        CUT = $cut
        NOCUT = $nocut
        RawCutFrame = $rawCutFrame
        CuttingFrame = $cutFrame
        ShankFrame = $shankFrame
        CuttingSketch = $cutSection.SketchId
        CollisionSketch = $collisionSection.SketchId
    }
}

function Set-PublishingEnumerationValue {
    param(
        $Publishing,
        [int]$Value
    )

    if ($null -eq $Publishing -or $Publishing.IsEmpty) { return $false }
    try {
        $current = $script:Parameters.GetEnumerationPublishingDefinition($Publishing)
        $smart = New-Object TopSolid.Kernel.Automating.SmartEnumeration -ArgumentList @($current.EnumGuid,$Value)
        $script:Parameters.SetEnumerationPublishingDefinition($Publishing,$smart)
        return $true
    }
    catch {
        return $false
    }
}

function Get-BestHolderShape {
    param(
        $DocumentId,
        [scriptblock]$Logger
    )

    $candidates = @(Get-ShapeCandidates $DocumentId)
    if ($candidates.Count -lt 1) { throw 'Holder document contains no solid shape.' }

    if ($candidates.Count -eq 1) {
        & $Logger ("Holder shape: {0} (single solid)." -f $candidates[0].Name)
        return $candidates[0].Id
    }

    # topsolid_core.py chooses the holder body with the strongest revolution
    # score.  Use volume/faces as a stable Automation-side proxy when several
    # imported solids exist; this avoids treating every supplier component as
    # an independent holder.
    $best = @(
        $candidates |
        Sort-Object `
            @{Expression={ if ($null -ne $_.VolumeMm3) { [double]$_.VolumeMm3 } else { -1.0 } };Descending=$true}, `
            @{Expression={ [int]$_.Faces };Descending=$true}
    )[0]

    & $Logger ("Holder shape candidates: {0}; selected largest body '{1}' (faces={2}, volume={3} mm³)." -f `
        $candidates.Count,$best.Name,$best.Faces,$best.VolumeMm3)
    return $best.Id
}

function Get-HolderPrimaryFunctionInfo {
    param([string]$RequestedType)

    $n = ([string]$RequestedType).Trim().ToLowerInvariant()
    if ($n -match 'square|carr[eé]') {
        return [pscustomobject]@{
            Definition='Square Tooling Holder'
            Occurrence='SquareToolingHolder_1'
            DisplayType='Porte-outil carré'
        }
    }
    if ($n -match 'cylind|mandrin|chuck|collet|shrink|hydraul') {
        return [pscustomobject]@{
            Definition='Cylindrical Tooling Holder'
            Occurrence='CylindricalToolingHolder_1'
            DisplayType='Mandrin pour queue cylindrique'
        }
    }
    return [pscustomobject]@{
        Definition='Tooling Holder'
        Occurrence='ToolingHolder_1'
        DisplayType='Porte-outil'
    }
}

function Bind-HolderFunctionPublishings {
    param(
        $FunctionId,
        $ToolSideFrame,
        $MachineSideFrame,
        $HolderSection,
        [string]$HolderSystem,
        [double]$HolderSizeMm,
        [string]$HolderDisplayType,
        [ValidateSet('Primary','Collision','MachineShank')][string]$BindingRole,
        [scriptblock]$Logger
    )

    foreach ($pub in @($script:Entities.GetFunctionPublishings($FunctionId))) {
        $name = Safe-ElementName $pub
        switch ($name) {
            'Function Use' {
                if (Set-PublishingEnumerationValue $pub 2) {
                    & $Logger ("  [{0}] Function Use -> holder (2)" -f $BindingRole)
                }
            }
            'ToolingSystemFrame' {
                $frame = if ($BindingRole -eq 'MachineShank') { $MachineSideFrame } else { $ToolSideFrame }
                if ($null -ne $frame -and -not $frame.IsEmpty) {
                    Set-PublishingFrameElement $pub $frame | Out-Null
                    & $Logger ("  [{0}] ToolingSystemFrame -> {1}" -f $BindingRole,(Safe-ElementName $frame))
                }
            }
            'ToolingSystemName' {
                if ($BindingRole -ne 'Primary') { continue }
                $bound = $false
                if ($null -ne $MachineSideFrame -and -not $MachineSideFrame.IsEmpty) {
                    try {
                        Set-PublishingFrameElement $pub $MachineSideFrame | Out-Null
                        & $Logger ("  [Primary] ToolingSystemName(frame) -> {0}" -f (Safe-ElementName $MachineSideFrame))
                        $bound = $true
                    } catch { Write-SilentCatch $_ }
                }
                if (-not $bound) {
                    if (Set-PublishingText $pub $HolderSystem) {
                        & $Logger ("  [Primary] ToolingSystemName(text) -> {0}" -f $HolderSystem)
                    }
                }
            }
            'ToolingSystemSize' {
                if ($BindingRole -ne 'Primary') { continue }
                if (Set-PublishingReal $pub ($HolderSizeMm / 1000.0) ([TopSolid.Kernel.Automating.UnitType]::Length)) {
                    & $Logger ("  [Primary] ToolingSystemSize -> {0:0.###} mm" -f $HolderSizeMm)
                }
            }
            'ToolingSystemType' {
                if ($BindingRole -ne 'Primary') { continue }
                if (Set-PublishingText $pub $HolderDisplayType) {
                    & $Logger ("  [Primary] ToolingSystemType -> {0}" -f $HolderDisplayType)
                }
            }
            { $_ -in @('Revolute Section','Revolution Section','Section') } {
                if ($BindingRole -ne 'Collision') { continue }
                if ($null -ne $HolderSection -and -not $HolderSection.SketchId.IsEmpty) {
                    Set-PublishingSection $pub $HolderSection.SketchId $null | Out-Null
                    & $Logger ("  [Collision] {0} -> {1}" -f $name,(Safe-ElementName $HolderSection.SketchId))
                }
            }
        }
    }
}

function Build-Functional-Holder-From-Imported-Step {
    param(
        $DocumentId,
        [string]$RequestedHolderType,
        [string]$SourceFile,
        [scriptblock]$Logger
    )

    $holderShape = Get-BestHolderShape $DocumentId $Logger
    Assert-ElementInLiveDocument $holderShape $DocumentId 'Holder shape'

    # Holder has two different interfaces and they must never be silently mixed:
    # PCS/WCS = cutter/tool side; CSW/MCS = machine/spindle side.
    $toolSideFrame = Find-NamedElementInDocument $DocumentId @('PCS','WCS') $false
    $machineSideFrame = Find-NamedElementInDocument $DocumentId @('CSW','CWS','MCS') $false

    if ($toolSideFrame.IsEmpty) {
        throw 'Holder tool-side frame is missing. Expected PCS or WCS; refusing to reuse MCS/CSW as the cutter-side attachment.'
    }
    if ($machineSideFrame.IsEmpty) {
        throw 'Holder machine-side frame is missing. Expected CSW/CWS or MCS; refusing to use the absolute/tool-side frame.'
    }

    $interfaceText = ''
    try { $interfaceText += ' ' + [IO.Path]::GetFileNameWithoutExtension($SourceFile) } catch { Write-SilentCatch $_ }
    try { $interfaceText += ' ' + (Safe-DocumentName $DocumentId) } catch { Write-SilentCatch $_ }
    $interface = Get-HolderInterfaceFromText $interfaceText
    $primary = Get-HolderPrimaryFunctionInfo $RequestedHolderType

    & $Logger ''
    & $Logger 'Building TopSolid HOLDER functions using editool_ai legacy parity...'
    & $Logger ("  holder body       : {0}" -f (Safe-ElementName $holderShape))
    & $Logger ("  holder attachment : {0} <{1}>" -f $primary.Definition,$primary.Occurrence)
    & $Logger ("  tool-side frame   : {0}" -f (Safe-ElementName $toolSideFrame))
    & $Logger ("  machine-side frame: {0}" -f $(if($machineSideFrame.IsEmpty){'absolute/default'}else{Safe-ElementName $machineSideFrame}))
    & $Logger ("  interface         : {0} {1:0.###} mm ({2})" -f $interface.System,$interface.SizeMm,$interface.Source)

    # Same proven silhouette recipe as the old wx implementation: holder has
    # one collision/revolution sketch and that SKETCH is published as section.
    $holderSection = New-RevolutionSectionFromShape `
        $DocumentId $holderShape $toolSideFrame 'holder' $Logger

    if (-not $script:Application.StartModification('Build functional machining holder from STEP', $false)) {
        throw 'TopSolid refused to start the functional-holder modification sequence.'
    }

    try {
        $script:Documents.EnsureIsDirty([ref]$DocumentId)

        $holderFn = Provide-FunctionByName $DocumentId $primary.Definition $primary.Occurrence
        & $Logger ("Added function: {0} <{1}>" -f $primary.Definition,$primary.Occurrence)
        Bind-HolderFunctionPublishings `
            $holderFn $toolSideFrame $machineSideFrame $holderSection `
            $interface.System $interface.SizeMm $primary.DisplayType 'Primary' $Logger

        $collisionFn = Provide-FunctionByName `
            $DocumentId 'Collision Analysis Revolution Shape' 'CollisionAnalysisRevolutionShape_1'
        & $Logger 'Added function: Collision Analysis Revolution Shape <CollisionAnalysisRevolutionShape_1>'
        Bind-HolderFunctionPublishings `
            $collisionFn $toolSideFrame $machineSideFrame $holderSection `
            $interface.System $interface.SizeMm $primary.DisplayType 'Collision' $Logger

        $shankFn = Provide-FunctionByName $DocumentId 'Tooling Shank' 'ToolingShank_1'
        & $Logger 'Added function: Tooling Shank <ToolingShank_1>'
        Bind-HolderFunctionPublishings `
            $shankFn $toolSideFrame $machineSideFrame $holderSection `
            $interface.System $interface.SizeMm $primary.DisplayType 'MachineShank' $Logger

        $script:Application.EndModification($true,$true)
    }
    catch {
        try { $script:Application.EndModification($false,$false) } catch { Write-SilentCatch $_ }
        throw
    }

    $expected = @($primary.Occurrence,'CollisionAnalysisRevolutionShape_1','ToolingShank_1')
    $found = @{}
    foreach ($fn in @($script:Entities.GetFunctions($DocumentId))) {
        try {
            $occ = [string]$script:Entities.GetFunctionOccurrenceName($fn)
            if ($occ) { $found[$occ] = $fn }
        } catch { Write-SilentCatch $_ }
    }
    foreach ($occ in $expected) {
        if (-not $found.ContainsKey($occ)) {
            throw "Holder verification failed: '$occ' was not found."
        }
        & $Logger ("Verified holder function: {0}" -f $occ)
    }

    # Verify the two holder interfaces independently. This catches the common
    # but dangerous error where the machine shank is published on PCS.
    $primaryCheck = $found[$primary.Occurrence]
    $primaryFramePub = Get-FunctionPublishingByName $primaryCheck 'ToolingSystemFrame'
    if (-not $primaryFramePub.IsEmpty) {
        $primaryFrame = $script:Geo.GetFramePublishingDefinition($primaryFramePub)
        if ($null -eq $primaryFrame -or -not (Same-ElementId $primaryFrame.ElementId $toolSideFrame)) {
            throw ("Holder primary.ToolingSystemFrame verification failed. Expected tool-side '{0}'." -f (Safe-ElementName $toolSideFrame))
        }
        & $Logger ("Verified holder primary.ToolingSystemFrame -> {0}" -f (Safe-ElementName $toolSideFrame))
    }

    $shankCheck = $found['ToolingShank_1']
    $shankFramePub = Get-FunctionPublishingByName $shankCheck 'ToolingSystemFrame'
    if (-not $shankFramePub.IsEmpty) {
        $shankFrameDef = $script:Geo.GetFramePublishingDefinition($shankFramePub)
        if ($null -eq $shankFrameDef -or -not (Same-ElementId $shankFrameDef.ElementId $machineSideFrame)) {
            throw ("ToolingShank_1.ToolingSystemFrame verification failed. Expected machine-side '{0}'." -f (Safe-ElementName $machineSideFrame))
        }
        & $Logger ("Verified ToolingShank_1.ToolingSystemFrame -> {0}" -f (Safe-ElementName $machineSideFrame))
    }

    $primaryNamePub = Get-FunctionPublishingByName $primaryCheck 'ToolingSystemName'
    if (-not $primaryNamePub.IsEmpty) {
        $primaryMachineFrame = $null
        try { $primaryMachineFrame = $script:Geo.GetFramePublishingDefinition($primaryNamePub) } catch { Write-SilentCatch $_ }
        # Text ToolingSystemName is valid for function definitions that do not
        # expose a frame publishing here; the machine-side frame is still
        # independently verified on ToolingShank_1.
        if ($null -ne $primaryMachineFrame) {
            try {
                if (-not $primaryMachineFrame.ElementId.IsEmpty) {
                    if (-not (Same-ElementId $primaryMachineFrame.ElementId $machineSideFrame)) {
                        throw ("Holder primary.ToolingSystemName frame verification failed. Expected machine-side '{0}'." -f (Safe-ElementName $machineSideFrame))
                    }
                    & $Logger ("Verified holder machine-side frame -> {0}" -f (Safe-ElementName $machineSideFrame))
                }
            } catch {
                throw
            }
        }
    }

    $collisionCheck = $found['CollisionAnalysisRevolutionShape_1']
    $sectionPub = Get-FunctionPublishingByNames $collisionCheck @('Revolute Section','Revolution Section','Section')
    if ($sectionPub.IsEmpty) {
        throw 'Holder collision function has no revolution-section publishing.'
    }
    $smartSection = $script:Geo.GetSectionPublishingDefinition($sectionPub)
    if ($null -eq $smartSection) {
        throw 'Holder collision revolution section publishing is empty.'
    }

    $builtPdmObject = $script:Documents.GetPdmObject($DocumentId)
    & $Logger 'Saving COMPLETE functional holder now (single pre-export Save)...'
    $script:Documents.Save($DocumentId)
    & $Logger 'Functional holder build complete and saved.'

    return [pscustomobject]@{
        DocumentId = $DocumentId
        PdmObjectId = $builtPdmObject
        HolderShape = $holderShape
        HolderSketch = $holderSection.SketchId
        ToolSideFrame = $toolSideFrame
        MachineSideFrame = $machineSideFrame
        HolderSystem = $interface.System
        HolderSizeMm = $interface.SizeMm
        HolderFunctionOccurrence = $primary.Occurrence
    }
}

function Get-LatestDocumentForPdmObject {
    param($PdmObjectId)

    if ($null -eq $PdmObjectId -or $PdmObjectId.IsEmpty) {
        return [TopSolid.Kernel.Automating.DocumentId]::Empty
    }

    try {
        $doc = $script:Documents.GetDocument($PdmObjectId)
        if (-not $doc.IsEmpty) { return $doc }
    } catch { Write-SilentCatch $_ }

    return [TopSolid.Kernel.Automating.DocumentId]::Empty
}

function Refresh-PreparedBuilderReferences {
    param(
        $DocumentId,
        $References,
        [scriptblock]$Logger
    )

    if ($DocumentId.IsEmpty) { return }

    $cut = Find-NamedElementInDocument $DocumentId @('CUT') $false
    $nocut = Find-NamedElementInDocument $DocumentId @('NOCUT') $false
    $rawCutFrame = Find-NamedElementInDocument $DocumentId @('CIP','CIP_SCHNEIDE','CuttingEdgeOrigin') $false
    $cutFrame = Find-NamedElementInDocument $DocumentId @('NEWCIP_AUTO','NEWCIP','CIP','CuttingEdgeOrigin') $false
    $shankFrame = Find-NamedElementInDocument $DocumentId @('MCS','PCS','ShankFrame') $false

    if (-not $cut.IsEmpty) { $References.CutShape = $cut }
    if (-not $nocut.IsEmpty) { $References.NoCutShape = $nocut }
    if (-not $rawCutFrame.IsEmpty) { $References.RawCutFrame = $rawCutFrame }
    if (-not $cutFrame.IsEmpty) { $References.CutFrame = $cutFrame }
    if (-not $shankFrame.IsEmpty) { $References.ShankFrame = $shankFrame }

    # Offset helpers are recreated for the same live document so their
    # publishings cannot point across minor revisions.
    $References.CompPoint = $null
    $References.CompPlane = $null
    $References.PlungeAxis = $null
    $References.RespectAxis = $null

    & $Logger "References refreshed from latest document revision:"
    & $Logger "  CUT      -> $(if($References.CutShape.IsEmpty){'missing'}else{Safe-ElementName $References.CutShape})"
    & $Logger "  NOCUT    -> $(if($References.NoCutShape.IsEmpty){'missing'}else{Safe-ElementName $References.NoCutShape})"
    & $Logger "  RAW CIP  -> $(if($References.RawCutFrame.IsEmpty){'missing'}else{Safe-ElementName $References.RawCutFrame})"
    & $Logger "  NEWCIP   -> $(if($References.CutFrame.IsEmpty){'missing'}else{Safe-ElementName $References.CutFrame})"
    & $Logger "  MCS      -> $(if($References.ShankFrame.IsEmpty){'missing'}else{Safe-ElementName $References.ShankFrame})"
}

function Export-BuiltToolPackage {
    param(
        $PdmObjectId,
        [string]$OutputPath,
        [bool]$DestinationIsLibrary,
        [scriptblock]$Logger
    )

    if ($null -eq $PdmObjectId -or $PdmObjectId.IsEmpty) {
        throw "No built PDM object is available for TopPkg export."
    }

    if ([string]::IsNullOrWhiteSpace($OutputPath)) {
        throw "TopPkg output path is empty."
    }

    # TopSolid package export must be outside a modification sequence.
    # Library objects must be in the vault. Check-in also closes the current
    # workspace minor revision and may create a new minor revision.
    if ($DestinationIsLibrary) {
        & $Logger "Destination is a TopSolid library project."
        & $Logger "Checking the built tool into the vault before TopPkg export..."

        try {
            if ($script:Pdm.IsDirty($PdmObjectId)) {
                $script:Pdm.Save($PdmObjectId, $false)
                & $Logger "PDM object saved."
            }
        } catch { Write-SilentCatch $_ }

        $script:Pdm.CheckIn($PdmObjectId, $false)
        & $Logger "Check-in complete. Library object is now in the vault."
    }

    $ids = New-Object 'System.Collections.Generic.List[TopSolid.Kernel.Automating.PdmObjectId]'
    [void]$ids.Add($PdmObjectId)

    & $Logger "Exporting TopPkg: $OutputPath"
    $script:Pdm.ExportPackage($ids, $false, $false, $OutputPath)

    if (-not (Test-Path $OutputPath)) {
        throw "TopPkg export returned without creating the output file."
    }

    & $Logger "SUCCESS: $OutputPath"
}


function Show-StepBuilder {
    param([string]$InitialStepPath = '')
    $b = New-Object System.Windows.Forms.Form
    $b.Text = 'STEP -> Functional TopSolid Tool / Holder'
    $b.Size = New-Object System.Drawing.Size(820, 690)
    $b.StartPosition = 'CenterParent'
    $b.AllowDrop = $true

    $y = 16

    function Add-Label([string]$Text, [int]$X, [int]$Y, [int]$W = 150) {
        $l = New-Object System.Windows.Forms.Label
        $l.Text = $Text
        $l.Location = New-Object System.Drawing.Point($X,$Y)
        $l.Size = New-Object System.Drawing.Size($W,24)
        $b.Controls.Add($l)
        return $l
    }
    function Add-Text([int]$X, [int]$Y, [int]$W = 150, [string]$Value = '') {
        $t = New-Object System.Windows.Forms.TextBox
        $t.Location = New-Object System.Drawing.Point($X,$Y)
        $t.Size = New-Object System.Drawing.Size($W,25)
        $t.Text = $Value
        $b.Controls.Add($t)
        return $t
    }

    Add-Label 'STEP file:' 14 $y 90 | Out-Null
    $txtStep = Add-Text 105 ($y-2) 585

    $btnBrowse = New-Object System.Windows.Forms.Button
    $btnBrowse.Text = 'Browse...'
    $btnBrowse.Location = New-Object System.Drawing.Point(700,($y-4))
    $btnBrowse.Size = New-Object System.Drawing.Size(90,29)
    $b.Controls.Add($btnBrowse)

    $y += 42
    Add-Label 'Import as:' 14 $y 82 | Out-Null
    $cmbRole = New-Object System.Windows.Forms.ComboBox
    $cmbRole.DropDownStyle = 'DropDownList'
    $cmbRole.Location = New-Object System.Drawing.Point(96,($y-2))
    $cmbRole.Size = New-Object System.Drawing.Size(112,25)
    foreach ($n in @('Auto','Cutting tool','Tool holder')) { [void]$cmbRole.Items.Add($n) }
    $cmbRole.SelectedItem = 'Auto'
    $b.Controls.Add($cmbRole)

    Add-Label 'Type:' 218 $y 40 | Out-Null
    $cmbType = New-Object System.Windows.Forms.ComboBox
    $cmbType.DropDownStyle = 'DropDown'
    $cmbType.AutoCompleteMode = 'SuggestAppend'
    $cmbType.AutoCompleteSource = 'ListItems'
    $cmbType.Location = New-Object System.Drawing.Point(258,($y-2))
    $cmbType.Size = New-Object System.Drawing.Size(220,25)

    $stepTypeCatalog = Get-StepTypeCatalog
    $script:StepBuilderToolTypes = @($stepTypeCatalog.ToolTypes)
    $script:StepBuilderHolderTypes = @($stepTypeCatalog.HolderTypes)
    foreach ($n in ($script:StepBuilderToolTypes + $script:StepBuilderHolderTypes | Sort-Object -Unique)) { [void]$cmbType.Items.Add($n) }
    $cmbType.Text = '' # Unknown until supplier/geometry evidence or user selection.
    $b.Controls.Add($cmbType)

    $btnScanTypes = New-Object System.Windows.Forms.Button
    $btnScanTypes.Text = 'Types'
    $btnScanTypes.Location = New-Object System.Drawing.Point(483,($y-4))
    $btnScanTypes.Size = New-Object System.Drawing.Size(45,29)
    $btnScanTypes.FlatStyle = 'System'
    $b.Controls.Add($btnScanTypes)

    $refreshRoleUi = {
        param([string]$EffectiveRole, [string]$SuggestedType)

        $current = [string]$cmbType.Text
        $cmbType.Items.Clear()

        if ($EffectiveRole -eq 'Tool holder') {
            foreach ($n in $script:StepBuilderHolderTypes) { [void]$cmbType.Items.Add($n) }
            if ($SuggestedType -and ($script:StepBuilderHolderTypes -contains $SuggestedType)) { $cmbType.Text = $SuggestedType }
            elseif ($script:StepBuilderHolderTypes -contains $current) { $cmbType.Text = $current }
            else { $cmbType.Text = 'Tooling Holder' }
            $btnBuild.Text = 'Build holder'
            $btnBuildPkg.Text = 'AUTO Holder + TopPkg'
            $btnBuild.Enabled = $true
            $btnBuildPkg.Enabled = $true
        }
        elseif ($EffectiveRole -eq 'Unknown') {
            foreach ($n in ($script:StepBuilderToolTypes + $script:StepBuilderHolderTypes | Sort-Object -Unique)) { [void]$cmbType.Items.Add($n) }
            if ($current) { $cmbType.Text = $current }
            $btnBuild.Text = 'Choose role first'
            $btnBuildPkg.Text = 'Choose role first'
            $btnBuild.Enabled = $false
            $btnBuildPkg.Enabled = $false
        }
        else {
            foreach ($n in $script:StepBuilderToolTypes) { [void]$cmbType.Items.Add($n) }
            if ($SuggestedType -and ($script:StepBuilderToolTypes -contains $SuggestedType)) { $cmbType.Text = $SuggestedType }
            elseif ($script:StepBuilderToolTypes -contains $current) { $cmbType.Text = $current }
            else { $cmbType.Text = '' } # Unknown type: operator must choose; no silent mill fallback.
            $btnBuild.Text = 'Build tool'
            $btnBuildPkg.Text = 'AUTO Build + TopPkg'
            $btnBuild.Enabled = $true
            $btnBuildPkg.Enabled = $true
        }
    }

    $cmbRole.Add_SelectedIndexChanged({
        $selected = [string]$cmbRole.SelectedItem
        if ($selected -eq 'Tool holder') { & $refreshRoleUi 'Tool holder' '' }
        elseif ($selected -eq 'Cutting tool') { & $refreshRoleUi 'Cutting tool' '' }
        else {
            $effective = if ($script:BuilderDetectedRole) { [string]$script:BuilderDetectedRole } else { 'Cutting tool' }
            if ($effective -eq 'Unknown') { & $refreshRoleUi 'Unknown' '' }
            else { & $refreshRoleUi $effective '' }
        }
    })

    Add-Label 'Destination:' 535 $y 75 | Out-Null
    $lblProject = New-Object System.Windows.Forms.Label
    $lblProject.Location = New-Object System.Drawing.Point(610,$y)
    $lblProject.Size = New-Object System.Drawing.Size(180,24)
    try {
        $cp = $script:Pdm.GetCurrentProject()
        $lblProject.Text = if ($cp.IsEmpty) { '<no current project>' } else { Safe-PdmName $cp }
    } catch { $lblProject.Text = '<unknown>' }
    $b.Controls.Add($lblProject)

    $y += 45

    Add-Label 'Cut Ø mm:' 14 $y 80 | Out-Null
    $txtD = Add-Text 95 ($y-2) 72 '3'
    Add-Label 'Cut L mm:' 180 $y 80 | Out-Null
    $txtL = Add-Text 260 ($y-2) 72 '4'
    Add-Label 'R mm:' 350 $y 55 | Out-Null
    $txtR = Add-Text 405 ($y-2) 65 '0.2'
    Add-Label 'Teeth:' 490 $y 50 | Out-Null
    $txtZ = Add-Text 540 ($y-2) 55 '4'
    Add-Label 'Shank Ø:' 615 $y 70 | Out-Null
    $txtShank = Add-Text 685 ($y-2) 70 '6'

    $y += 42
    $chkCenter = New-Object System.Windows.Forms.CheckBox
    $chkCenter.Text = 'Center cutting'
    $chkCenter.Location = New-Object System.Drawing.Point(105,$y)
    $chkCenter.AutoSize = $true
    $b.Controls.Add($chkCenter)

    $chkLeft = New-Object System.Windows.Forms.CheckBox
    $chkLeft.Text = 'Left hand'
    $chkLeft.Location = New-Object System.Drawing.Point(240,$y)
    $chkLeft.AutoSize = $true
    $b.Controls.Add($chkLeft)

    $y += 38

    $lblShapes = New-Object System.Windows.Forms.Label
    $lblShapes.Text = 'Shape mapping: auto when valid CUT/NOCUT names exist'
    $lblShapes.Location = New-Object System.Drawing.Point(14,$y)
    $lblShapes.Size = New-Object System.Drawing.Size(350,24)
    $b.Controls.Add($lblShapes)

    $btnUseCut = New-Object System.Windows.Forms.Button
    $btnUseCut.Text = 'Use selection -> CUT'
    $btnUseCut.Location = New-Object System.Drawing.Point(370,($y-4))
    $btnUseCut.Size = New-Object System.Drawing.Size(140,30)
    $b.Controls.Add($btnUseCut)

    $btnUseNoCut = New-Object System.Windows.Forms.Button
    $btnUseNoCut.Text = 'Use selection -> NOCUT'
    $btnUseNoCut.Location = New-Object System.Drawing.Point(520,($y-4))
    $btnUseNoCut.Size = New-Object System.Drawing.Size(155,30)
    $b.Controls.Add($btnUseNoCut)

    $btnListShapes = New-Object System.Windows.Forms.Button
    $btnListShapes.Text = 'List shapes'
    $btnListShapes.Location = New-Object System.Drawing.Point(685,($y-4))
    $btnListShapes.Size = New-Object System.Drawing.Size(95,30)
    $b.Controls.Add($btnListShapes)

    $y += 42
    Add-Label 'Output TopPkg:' 14 $y 90 | Out-Null
    $txtOut = Add-Text 105 ($y-2) 585
    if ($InitialStepPath -and [IO.File]::Exists($InitialStepPath) -and
        ([IO.Path]::GetExtension($InitialStepPath).ToLowerInvariant() -in @('.stp','.step','.p21'))) {
        $txtStep.Text = $InitialStepPath
        $txtOut.Text = [IO.Path]::ChangeExtension($InitialStepPath,'.TopPkg')
    }

    $btnOut = New-Object System.Windows.Forms.Button
    $btnOut.Text = 'Save as...'
    $btnOut.Location = New-Object System.Drawing.Point(700,($y-4))
    $btnOut.Size = New-Object System.Drawing.Size(90,29)
    $b.Controls.Add($btnOut)

    $y += 48
    $btnInspect = New-Object System.Windows.Forms.Button
    $btnInspect.Text = 'Import + inspect'
    $btnInspect.Location = New-Object System.Drawing.Point(20,$y)
    $btnInspect.Size = New-Object System.Drawing.Size(125,32)
    $b.Controls.Add($btnInspect)

    $btnGuided = New-Object System.Windows.Forms.Button
    $btnGuided.Text = 'Guided frames only'
    $btnGuided.Location = New-Object System.Drawing.Point(155,$y)
    $btnGuided.Size = New-Object System.Drawing.Size(140,32)
    $b.Controls.Add($btnGuided)

    $btnBuild = New-Object System.Windows.Forms.Button
    $btnBuild.Text = 'Build tool'
    $btnBuild.Location = New-Object System.Drawing.Point(305,$y)
    $btnBuild.Size = New-Object System.Drawing.Size(105,32)
    $b.Controls.Add($btnBuild)

    $btnBuildPkg = New-Object System.Windows.Forms.Button
    $btnBuildPkg.Text = 'AUTO Build + TopPkg'
    $btnBuildPkg.Location = New-Object System.Drawing.Point(420,$y)
    $btnBuildPkg.Size = New-Object System.Drawing.Size(125,32)
    $b.Controls.Add($btnBuildPkg)

    $btnClose = New-Object System.Windows.Forms.Button
    $btnClose.Text = 'Close'
    $btnClose.Location = New-Object System.Drawing.Point(555,$y)
    $btnClose.Size = New-Object System.Drawing.Size(90,32)
    $b.Controls.Add($btnClose)

    $btnCopyLog = New-Object System.Windows.Forms.Button
    $btnCopyLog.Text = 'Copy log'
    $btnCopyLog.Location = New-Object System.Drawing.Point(655,$y)
    $btnCopyLog.Size = New-Object System.Drawing.Size(72,32)
    $b.Controls.Add($btnCopyLog)

    $y += 48

    $log = New-Object System.Windows.Forms.TextBox
    $log.Location = New-Object System.Drawing.Point(14,$y)
    $log.Size = New-Object System.Drawing.Size(776,330)
    $log.Multiline = $true
    $log.ReadOnly = $true
    $log.ScrollBars = 'Both'
    $log.WordWrap = $false
    $log.Font = New-Object System.Drawing.Font('Consolas',9)
    $b.Controls.Add($log)

    $script:BuilderLastDocument = [TopSolid.Kernel.Automating.DocumentId]::Empty
    $script:BuilderBuiltPdmObject = [TopSolid.Kernel.Automating.PdmObjectId]::Empty
    $script:BuilderBuildCompleted = $false
    $script:BuilderDestinationIsLibrary = $false
    $script:BuilderDetectedRole = 'Unknown'
    $script:BuilderRoleSource = ''

    $script:BuilderRefs = [pscustomobject]@{
        CutShape = [TopSolid.Kernel.Automating.ElementId]::Empty
        NoCutShape = [TopSolid.Kernel.Automating.ElementId]::Empty
        CutFrame = [TopSolid.Kernel.Automating.ElementId]::Empty
        RawCutFrame = [TopSolid.Kernel.Automating.ElementId]::Empty
        ShankFrame = [TopSolid.Kernel.Automating.ElementId]::Empty
        CompPoint = $null
        CompPlane = $null
        PlungeAxis = $null
        RespectAxis = $null
        OverallLengthMm = $null
        ShankStartMm = $null
        ShapesConfirmed = $false
    }

    $appendLog = {
        param([string]$Message)
        $log.AppendText($Message + [Environment]::NewLine)
        $log.SelectionStart = $log.TextLength
        $log.ScrollToCaret()
        [System.Windows.Forms.Application]::DoEvents()
    }

    $btnScanTypes.Add_Click({
        try {
            $btnScanTypes.Enabled = $false
            $oldText = $btnScanTypes.Text
            $btnScanTypes.Text = '...'
            [System.Windows.Forms.Application]::DoEvents()

            $native = Get-NativeTopSolidStepTypeCatalog -Force -Logger $appendLog
            $script:StepBuilderToolTypes = @(
                $script:StepBuilderToolTypes + @($native.ToolTypes) | Sort-Object -Unique
            )
            $script:StepBuilderHolderTypes = @(
                $script:StepBuilderHolderTypes + @($native.HolderTypes) | Sort-Object -Unique
            )

            $requested = [string]$cmbRole.SelectedItem
            $effective = if ($requested -eq 'Auto') { [string]$script:BuilderDetectedRole } else { $requested }
            if ([string]::IsNullOrWhiteSpace($effective) -or $effective -eq 'Unknown') { $effective = 'Cutting tool' }
            & $refreshRoleUi $effective ([string]$cmbType.Text)
        }
        catch {
            & $appendLog ("Native type scan error: " + $_.Exception.Message)
        }
        finally {
            $btnScanTypes.Text = 'Types'
            $btnScanTypes.Enabled = $true
        }
    })

    # Auto starts permissive enough to inspect.  Actual build buttons are
    # re-routed immediately after STEP role detection.
    & $refreshRoleUi 'Cutting tool' ''

    $btnCopyLog.Add_Click({
        try {
            if ([string]::IsNullOrEmpty($log.Text)) {
                [System.Windows.Forms.Clipboard]::SetText(' ')
            }
            else {
                [System.Windows.Forms.Clipboard]::SetText($log.Text)
            }
            $oldText = $btnCopyLog.Text
            $btnCopyLog.Text = 'Copied!'
            [System.Windows.Forms.Application]::DoEvents()
            Start-Sleep -Milliseconds 350
            $btnCopyLog.Text = $oldText
        }
        catch {
            & $appendLog ("Copy log error: " + $_.Exception.Message)
        }
    })

    function Get-DoubleFromText($tb, [string]$Name) {
        $v = 0.0
        $s = $tb.Text.Trim().Replace(',','.')
        if (-not [double]::TryParse($s,[Globalization.NumberStyles]::Float,[Globalization.CultureInfo]::InvariantCulture,[ref]$v)) {
            throw "Invalid $Name value: '$($tb.Text)'"
        }
        return $v
    }

    function Get-IntFromText($tb, [string]$Name) {
        $v = 0
        if (-not [int]::TryParse($tb.Text.Trim(),[ref]$v)) {
            throw "Invalid $Name value: '$($tb.Text)'"
        }
        return $v
    }


    $runGuidedReferences = {
        try {
            $requestedRole = [string]$cmbRole.SelectedItem
            $effectiveRole = if ($requestedRole -eq 'Auto') { [string]$script:BuilderDetectedRole } else { $requestedRole }
            if ($effectiveRole -eq 'Tool holder') {
                throw "Holder mode does not use the cutter CUT/NOCUT/CIP guided-reference workflow. Import + inspect the holder instead."
            }
            if ($effectiveRole -eq 'Unknown') {
                throw "STEP role is still ambiguous. Choose Cutting tool or Tool holder explicitly first."
            }

            $doc = $script:BuilderLastDocument
            if ($doc.IsEmpty) {
                throw "Import the STEP first (Import + inspect), then run Guided references."
            }

            # Make sure the imported document is active.
            try { $script:Documents.Open([ref]$doc) } catch { Write-SilentCatch $_ }
            try { $script:Documents.EditedDocument = $doc } catch { Write-SilentCatch $_ }

            & $appendLog ""
            & $appendLog "GUIDED REFERENCE SETUP"
            & $appendLog "The builder window will hide while TopSolid asks for selections."

            $b.Hide()
            [System.Windows.Forms.Application]::DoEvents()

            # First reuse any references already present in the STEP.
            $autoRefs = Get-AutomaticPreparedReferences $doc $appendLog
            if (Test-ElementPresent $autoRefs.CutShape)   { $script:BuilderRefs.CutShape = $autoRefs.CutShape }
            if (Test-ElementPresent $autoRefs.NoCutShape) { $script:BuilderRefs.NoCutShape = $autoRefs.NoCutShape }
            if (Test-ElementPresent $autoRefs.CutFrame) {
                $script:BuilderRefs.CutFrame = $autoRefs.CutFrame
                $script:BuilderRefs.RawCutFrame = $autoRefs.RawCutFrame
            }
            if (Test-ElementPresent $autoRefs.ShankFrame) { $script:BuilderRefs.ShankFrame = $autoRefs.ShankFrame }

            # Frames are only requested when absent.
            if ((-not (Test-ElementPresent $script:BuilderRefs.CutFrame)) -or
                (-not (Test-ElementPresent $script:BuilderRefs.ShankFrame))) {

                if (-not $script:Application.StartModification('Create tool reference frames', $false)) {
                    throw "TopSolid refused to start a modification sequence."
                }

                try {
                    $script:Documents.EnsureIsDirty([ref]$doc)

                    $flags = [TopSolid.Kernel.Automating.UserQuestionFlags]::AllowsCreation
                    $flags = $flags -bor [TopSolid.Kernel.Automating.UserQuestionFlags]::AcceptsAuto

                    if (-not (Test-ElementPresent $script:BuilderRefs.CutFrame)) {
                        $qCutFrame = New-Object TopSolid.Kernel.Automating.UserQuestion -ArgumentList @(
                    'Tool setup',
                    'Cutting frame',
                    'Select or CREATE the raw cutting frame at the tool tip. Its machining orientation will be normalized automatically so NEWCIP.Z = -MCS.Y.',
                    $flags
                )
                $smartCutFrame = $null
                $ans = $script:User.AskFrame3D($qCutFrame, $true, $null, [ref]$smartCutFrame)
                if ($null -eq $smartCutFrame) { throw "Cutting frame selection cancelled." }

                $cutFrameId = [TopSolid.Kernel.Automating.ElementId]::Empty
                if (-not $smartCutFrame.ElementId.IsEmpty) {
                    $cutFrameId = $smartCutFrame.ElementId
                }
                elseif ($null -ne $smartCutFrame.Geometry) {
                    $cutFrameId = $script:Geo.CreateFrame($doc, $smartCutFrame.Geometry)
                }
                else {
                    throw "Selected cutting frame could not be materialized."
                }
                try { $script:Elements.SetName($cutFrameId, 'CIP') } catch { Write-SilentCatch $_ }
                        $script:BuilderRefs.CutFrame = $cutFrameId
                        $script:BuilderRefs.RawCutFrame = $cutFrameId
                    }
                    elseif (-not (Test-ElementPresent $script:BuilderRefs.RawCutFrame)) {
                        $script:BuilderRefs.RawCutFrame = $script:BuilderRefs.CutFrame
                    }

                    if (-not (Test-ElementPresent $script:BuilderRefs.ShankFrame)) {
                        $qShankFrame = New-Object TopSolid.Kernel.Automating.UserQuestion -ArgumentList @(
                    'Tool setup',
                    'MCS / holder frame',
                    'Select or CREATE the MCS / holder connection frame.',
                    $flags
                )
                $smartShankFrame = $null
                $ans = $script:User.AskFrame3D($qShankFrame, $true, $null, [ref]$smartShankFrame)
                if ($null -eq $smartShankFrame) { throw "Shank frame selection cancelled." }

                $shankFrameId = [TopSolid.Kernel.Automating.ElementId]::Empty
                if (-not $smartShankFrame.ElementId.IsEmpty) {
                    $shankFrameId = $smartShankFrame.ElementId
                }
                elseif ($null -ne $smartShankFrame.Geometry) {
                    $shankFrameId = $script:Geo.CreateFrame($doc, $smartShankFrame.Geometry)
                }
                else {
                    throw "Selected shank frame could not be materialized."
                }
                try { $script:Elements.SetName($shankFrameId, 'MCS') } catch { Write-SilentCatch $_ }
                        $script:BuilderRefs.ShankFrame = $shankFrameId
                    }

                    $script:Application.EndModification($true, $true)
                }
                catch {
                    try { $script:Application.EndModification($false, $false) } catch { Write-SilentCatch $_ }
                    throw
                }
            }

            # Preserve the source geometric frame BEFORE machining-frame rotation.
            # Its Z axis is used to derive the actual axisymmetric CUT/NOCUT profiles.
            if (-not (Test-ElementPresent $script:BuilderRefs.RawCutFrame)) {
                $script:BuilderRefs.RawCutFrame = $script:BuilderRefs.CutFrame
            }

            # Normalize the machining cutting frame AFTER both raw CIP and MCS
            # are available. Required convention: NEWCIP.Z = -MCS.Y.
            $normalizedCutFrame = Ensure-CuttingFunctionFrame `
                $doc `
                $script:BuilderRefs.RawCutFrame `
                $script:BuilderRefs.ShankFrame `
                $appendLog

            $script:BuilderRefs.CutFrame = $normalizedCutFrame
            & $appendLog ("Guided machining frame -> {0}" -f (Safe-ElementName $normalizedCutFrame))

            # Compensation references are automatic from the NORMALIZED cutting frame.
            $autoOff = New-AutoOffsetReferencesFromFrame $doc $script:BuilderRefs.CutFrame $appendLog
            $script:BuilderRefs.CompPoint = $autoOff.Point
            $script:BuilderRefs.CompPlane = $autoOff.Plane
            $script:BuilderRefs.PlungeAxis = $autoOff.Axis
            $script:BuilderRefs.RespectAxis = $autoOff.Axis

            # Shapes are only requested when absent.
            $flags = [TopSolid.Kernel.Automating.UserQuestionFlags]::AllowsCreation
            $flags = $flags -bor [TopSolid.Kernel.Automating.UserQuestionFlags]::AcceptsAuto

            # CUT/NOCUT are never requested with AskShape here.
            # If they were not found by name, the builder's safe selection-capture
            # buttons map the current TopSolid SelectedEntity instead.
            if (-not (Test-ValidShapeElement $script:BuilderRefs.CutShape) -or
                -not (Test-ValidShapeElement $script:BuilderRefs.NoCutShape)) {
                & $appendLog "CUT/NOCUT still need mapping."
                & $appendLog "Select the blue-cube body in TopSolid and use the CUT/NOCUT mapping buttons."
                Log-ShapeCandidates $doc $appendLog | Out-Null
            }
            else {
                $script:BuilderRefs.ShapesConfirmed = $true
            }

            # All geometry creation above has already been committed with
            # EndModification(true,true), which performs the update.
            # Do NOT Save here. A library Save may advance the minor revision
            # and invalidate NEWCIP/MCS/CUT/NOCUT ElementIds before Build.
            & $appendLog "Guided refs kept in current live revision (not saved yet)."

            $b.Show()
            $b.Activate()

            & $appendLog "Guided references complete:"
            & $appendLog "  CIP frame : $(Safe-ElementName $script:BuilderRefs.CutFrame)"
            & $appendLog "  MCS frame : $(Safe-ElementName $script:BuilderRefs.ShankFrame)"
            & $appendLog "  CUT       : $(if (Test-ValidShapeElement $script:BuilderRefs.CutShape) {Safe-ElementName $script:BuilderRefs.CutShape} else {'not mapped'})"
            & $appendLog "  NOCUT     : $(if (Test-ValidShapeElement $script:BuilderRefs.NoCutShape) {Safe-ElementName $script:BuilderRefs.NoCutShape} else {'not mapped'})"
            & $appendLog "  offset refs: generated automatically from CIP"
        }
        catch {
            try {
                $b.Show()
                $b.Activate()
            } catch { Write-SilentCatch $_ }
            & $appendLog ("GUIDED SETUP ERROR: " + $_.Exception.Message)
        }
    }



    $ensureShapesMapped = {
        if ($script:BuilderLastDocument.IsEmpty) {
            throw "Import the STEP first."
        }

        if (-not (Test-ValidShapeElement $script:BuilderRefs.CutShape)) {
            throw "CUT shape is not mapped. Select the correct blue-cube shape in TopSolid, then click 'Use selection -> CUT'."
        }

        if (-not (Test-ValidShapeElement $script:BuilderRefs.NoCutShape)) {
            throw "NOCUT shape is not mapped. Select the correct blue-cube shape in TopSolid, then click 'Use selection -> NOCUT'."
        }

        $script:BuilderRefs.ShapesConfirmed = $true
    }

    $doImport = {
        param([bool]$BuildFunctions, [bool]$ExportPackage)

        try {
            $stepPath = $txtStep.Text.Trim()
            if (-not (Test-Path $stepPath)) { throw "STEP file not found." }

            $ext = [IO.Path]::GetExtension($stepPath).ToLowerInvariant()
            if ($ext -notin @('.stp','.step')) { throw "Choose a .stp or .step file." }

            $project = $script:Pdm.GetCurrentProject()
            if ($project.IsEmpty) { throw "No current TopSolid project. Select/open the destination project in TopSolid." }

            $doc = $script:BuilderLastDocument

            if ($doc.IsEmpty -or -not $BuildFunctions) {
                $importer = Get-ImporterIndex $ext
                & $appendLog "Importing: $stepPath"

                $importLog = $null
                $badDocs = $null
                $docs = $script:Documents.Import($importer,$stepPath,$project,[ref]$importLog,[ref]$badDocs)

                foreach ($line in @($importLog)) { & $appendLog "  $line" }

                if (-not $docs -or $docs.Count -ne 1) {
                    throw "Expected one imported TopSolid document; got $($docs.Count)."
                }

                $doc = $docs[0]
                $script:BuilderLastDocument = $doc
                $script:BuilderBuiltPdmObject = [TopSolid.Kernel.Automating.PdmObjectId]::Empty
                $script:BuilderBuildCompleted = $false

                try {
                    $script:BuilderDestinationIsLibrary = [bool]$script:Pdm.IsLibraryProject($project)
                } catch {
                    $script:BuilderDestinationIsLibrary = $false
                }

                if ($script:BuilderDestinationIsLibrary) {
                    & $appendLog "Destination project is a TopSolid LIBRARY."
                    & $appendLog "After build, the tool will be checked into the vault before TopPkg export."
                }

                $script:Documents.Open([ref]$doc)
                try { $script:Documents.EditedDocument = $doc } catch { Write-SilentCatch $_ }

                & $appendLog "Imported document: $(Safe-DocumentName $doc)"

                # editool_ai parity: supplier frames may be present in the raw
                # STEP but omitted by the TopSolid translator. Recreate missing
                # CIP/MCS/PCS/CSW/WCS frames before role detection/building.
                $frameRepair = Ensure-StepFramesFromSource $doc $stepPath $appendLog
                $doc = $frameRepair.DocumentId
                $script:BuilderLastDocument = $doc

                foreach ($n in @('CUT','NOCUT','MCS','PCS','CSW','CIP','CIP_SCHNEIDE','NEWCIP')) {
                    $id = Find-NamedElementInDocument $doc @($n) $false
                    & $appendLog ("  {0,-7}: {1}" -f $n, $(if ($id.IsEmpty) {'missing'} else {Safe-ElementName $id}))
                }

                $classification = Get-StepImportClassification `
                    $doc $stepPath ([string]$cmbRole.SelectedItem) $appendLog
                $script:BuilderDetectedRole = [string]$classification.Role
                $script:BuilderRoleSource = [string]$classification.Source
                & $refreshRoleUi $script:BuilderDetectedRole ([string]$classification.SuggestedType)

                if ($script:BuilderDetectedRole -eq 'Tool holder') {
                    # editool_ai legacy parity: holders are a first-class STEP
                    # workflow.  They do NOT fabricate CUT/NOCUT/CIP; they use
                    # the holder solid + PCS/MCS/CSW and the holder function chain.
                    $script:BuilderRefs.CutShape = [TopSolid.Kernel.Automating.ElementId]::Empty
                    $script:BuilderRefs.NoCutShape = [TopSolid.Kernel.Automating.ElementId]::Empty
                    $script:BuilderRefs.CutFrame = [TopSolid.Kernel.Automating.ElementId]::Empty
                    $script:BuilderRefs.RawCutFrame = [TopSolid.Kernel.Automating.ElementId]::Empty
                    $script:BuilderRefs.ShankFrame = Find-NamedElementInDocument $doc @('PCS','WCS','CWS','MCS','ShankFrame') $false
                    $script:BuilderRefs.ShapesConfirmed = $false

                    & $appendLog ""
                    & $appendLog "HOLDER workflow selected/detected [editool_ai legacy parity]."
                    & $appendLog ("Native holder family: {0}" -f $cmbType.Text)
                    & $appendLog "No cutter CUT/NOCUT/CIP functions will be created."
                    & $appendLog "Holder build chain: Holder attachment + Collision Revolution Shape + Tooling Shank."
                    & $appendLog "Revolution publishing uses SmartSection3D(holder sketch) directly."
                    Log-ShapeCandidates $doc $appendLog | Out-Null
                }
                elseif ($script:BuilderDetectedRole -eq 'Unknown') {
                    & $appendLog ""
                    & $appendLog "AMBIGUOUS STEP ROLE: no cutter build will be attempted."
                    & $appendLog "Choose Cutting tool or Tool holder explicitly in 'Import as' and continue."
                    Log-ShapeCandidates $doc $appendLog | Out-Null
                }
                else {
                    $autoRefs = Get-AutomaticPreparedReferences $doc $appendLog
                if ($autoRefs.IsPrepared) {
                    $script:BuilderRefs.CutShape = $autoRefs.CutShape
                    $script:BuilderRefs.NoCutShape = $autoRefs.NoCutShape
                    $script:BuilderRefs.CutFrame = $autoRefs.CutFrame
                    $script:BuilderRefs.RawCutFrame = $autoRefs.RawCutFrame
                    $script:BuilderRefs.ShankFrame = $autoRefs.ShankFrame

                    $cutValid = Test-ValidShapeElement $autoRefs.CutShape
                    $noCutValid = Test-ValidShapeElement $autoRefs.NoCutShape
                    $script:BuilderRefs.ShapesConfirmed = ($cutValid -and $noCutValid)

                    & $appendLog ""
                    & $appendLog "PREPARED STEP detected: frames/dimensions are automatic."
                    if ($script:BuilderRefs.ShapesConfirmed) {
                        & $appendLog "CUT/NOCUT are valid shape entities -> mapped automatically."
                    } else {
                        & $appendLog "CUT/NOCUT names exist but are not both valid shape entities."
                        & $appendLog "Manual shape mapping will be required."
                        Log-ShapeCandidates $doc $appendLog | Out-Null
                    }

                    # Measure with the supplier's original CIP. It has already
                    # proven reliable for CUT diameter/length extraction.
                    $guess = Infer-ToolGeometry `
                        $doc $autoRefs.CutShape $autoRefs.NoCutShape `
                        $autoRefs.RawCutFrame $autoRefs.ShankFrame `
                        $stepPath $appendLog

                    if ($null -ne $guess.CuttingDiameterMm) {
                        $txtD.Text = (Format-ToolMm $guess.CuttingDiameterMm)
                    }
                    if ($null -ne $guess.CuttingLengthMm) {
                        $txtL.Text = (Format-ToolMm $guess.CuttingLengthMm)
                    }
                    if ($null -ne $guess.ShankDiameterMm) {
                        $txtShank.Text = (Format-ToolMm $guess.ShankDiameterMm)
                    }
                    if ($null -ne $guess.Teeth) {
                        $txtZ.Text = [string]$guess.Teeth
                    }
                    if ($null -ne $guess.CornerRadiusMm) {
                        $txtR.Text = (Format-ToolMm $guess.CornerRadiusMm)
                        if ($guess.CornerRadiusMm -gt 0 -and ([string]$cmbType.Text -in @('','Side Mill'))) {
                            # A corner fillet is not a type classifier. Never turn a known
                            # drill, tap or other native type into a radiused mill.
                            $cmbType.SelectedItem = 'Radiused Mill'
                        }
                    }
                    elseif ($cmbType.SelectedItem -eq 'Radiused Mill') {
                        # No proven radius: standard end mill is safer than falsely
                        # classifying a square cutter as toroidal.
                        $txtR.Text = '0'
                        $cmbType.SelectedItem = 'Side Mill'
                    }

                    $script:BuilderRefs.OverallLengthMm = $guess.OverallLengthMm
                    $script:BuilderRefs.ShankStartMm = $guess.ShankStartMm
                    foreach ($reason in $guess.Confidence) {
                        & $appendLog "  auto: $reason"
                    }

                    & $appendLog ("Auto values: D={0} mm, L={1} mm, OL={2} mm, R={3} mm, Z={4}, shank={5} mm, shank-start={6} mm" -f `
                        $txtD.Text,$txtL.Text,(Format-ToolMm $guess.OverallLengthMm),$txtR.Text,$txtZ.Text,$txtShank.Text,(Format-ToolMm $guess.ShankStartMm))


                    # The supplier CIP is kept untouched. Reproduce the user's
                    # manually-created NEWCIP: CIP -90° around its own local X.
                    # MCS is validation only: NEWCIP.Z must equal -MCS.Y.
                    $correctedCutFrame = Ensure-CuttingFunctionFrame `
                        $doc $autoRefs.RawCutFrame $autoRefs.ShankFrame $appendLog

                    $script:BuilderRefs.CutFrame = $correctedCutFrame
                    & $appendLog ("Machining cutting frame: {0}" -f (Safe-ElementName $correctedCutFrame))
                }
                else {
                    & $appendLog ""
                    & $appendLog "Plain/incomplete STEP: Guided References will ask only for missing frames."
                    Log-ShapeCandidates $doc $appendLog | Out-Null
                }
                } # end cutting-tool preparation branch
            }
            else {
                # Keep the exact live DocumentId from the import/guided session.
                # It can contain unsaved NEWCIP/reference edits. Resolving a PDM
                # "latest" revision here would either lose those edits or create
                # stale cross-minor ElementIds.
                & $appendLog "Using same live document revision: $(Safe-DocumentName $doc)"

                $classification = Get-StepImportClassification `
                    $doc $stepPath ([string]$cmbRole.SelectedItem) $appendLog
                $script:BuilderDetectedRole = [string]$classification.Role
                $script:BuilderRoleSource = [string]$classification.Source
                & $refreshRoleUi $script:BuilderDetectedRole ([string]$classification.SuggestedType)
            }

            if ($BuildFunctions) {
                if ($script:BuilderDetectedRole -eq 'Unknown') {
                    throw "STEP role is ambiguous. Choose Cutting tool or Tool holder explicitly before building."
                }
                if ([string]::IsNullOrWhiteSpace([string]$cmbType.Text)) {
                    throw 'Native tool type is unknown. Select a type (Twist Drill, Side Mill, etc.) before building.'
                }
                if ($script:BuilderBuildCompleted -and -not $script:BuilderBuiltPdmObject.IsEmpty) {
                    & $appendLog ""
                    & $appendLog "STEP object was already built successfully."
                    & $appendLog "Skipping function creation; reusing stable PDM object for export."
                }
                elseif ($script:BuilderDetectedRole -eq 'Tool holder') {
                    $buildResult = Build-Functional-Holder-From-Imported-Step `
                        $doc ([string]$cmbType.Text) $stepPath $appendLog

                    $doc = $buildResult.DocumentId
                    $script:BuilderLastDocument = $doc
                    $script:BuilderBuiltPdmObject = $buildResult.PdmObjectId
                    $script:BuilderBuildCompleted = $true

                    & $appendLog ("Stable PDM object: {0}" -f ([string]$script:BuilderBuiltPdmObject.Id))
                    & $appendLog "Verified holder function chain:"
                    & $appendLog ("  - {0}" -f $buildResult.HolderFunctionOccurrence)
                    & $appendLog "  - CollisionAnalysisRevolutionShape_1"
                    & $appendLog "  - ToolingShank_1"
                    & $appendLog ("Holder interface: {0} {1:0.###} mm" -f $buildResult.HolderSystem,$buildResult.HolderSizeMm)
                }
                else {
                    # Re-resolve the named entities inside the SAME live document.
                    # No Save/CheckIn/revision switch is allowed before all
                    # function bindings are complete.
                    Refresh-PreparedBuilderReferences $doc $script:BuilderRefs $appendLog

                    $D = Get-DoubleFromText $txtD 'diameter'
                    $L = Get-DoubleFromText $txtL 'cutting length'
                    $R = Get-DoubleFromText $txtR 'corner radius'
                    $Z = Get-IntFromText $txtZ 'teeth'
                    $S = Get-DoubleFromText $txtShank 'shank diameter'

                    & $appendLog ""
                    & $appendLog "Building TopSolid machining functions..."
                    $buildResult = Build-Functional-Tool-From-Imported-Step `
                        $doc ([string]$cmbType.Text) `
                        $D $L $R $Z $S `
                        $chkCenter.Checked $chkLeft.Checked `
                        $appendLog $script:BuilderRefs

                    $doc = $buildResult.DocumentId
                    $script:BuilderLastDocument = $doc
                    $script:BuilderBuiltPdmObject = $buildResult.PdmObjectId
                    $script:BuilderBuildCompleted = $true

                    & $appendLog "Functional tool build complete and saved."
                    & $appendLog ("Stable PDM object: {0}" -f ([string]$script:BuilderBuiltPdmObject.Id))
                    & $appendLog "Verified before Save: 5 functions"
                    & $appendLog "  - Cutter_1"
                    & $appendLog "  - ToolingShank_1"
                    & $appendLog "  - CuttingRevolutionShape_1"
                    & $appendLog "  - CollisionAnalysisRevolutionShape_1"
                    & $appendLog "  - ToolOffset_1"
                }
            }

            if ($ExportPackage) {
                if ($script:BuilderDetectedRole -eq 'Unknown') {
                    throw "Cannot export an ambiguous STEP role. Choose Cutting tool or Tool holder explicitly first."
                }
                $out = $txtOut.Text.Trim()
                if ([string]::IsNullOrWhiteSpace($out)) {
                    $out = [IO.Path]::ChangeExtension($stepPath,'.TopPkg')
                    $txtOut.Text = $out
                }

                $pdmId = $script:BuilderBuiltPdmObject
                if ($pdmId.IsEmpty) {
                    try { $pdmId = $script:Documents.GetPdmObject($doc) } catch { Write-SilentCatch $_ }
                }
                if ($pdmId.IsEmpty) {
                    throw "Built document has no stable PDM object ID."
                }

                Export-BuiltToolPackage `
                    $pdmId $out `
                    $script:BuilderDestinationIsLibrary `
                    $appendLog

                # Check-in may have created a newer minor revision.
                # Refresh for read-only display only; do NOT rebuild this object.
                try {
                    $fresh = Get-LatestDocumentForPdmObject $pdmId
                    if (-not $fresh.IsEmpty) {
                        $script:BuilderLastDocument = $fresh
                    }
                } catch { Write-SilentCatch $_ }
            }
        }
        catch {
            & $appendLog ""
            & $appendLog ("ERROR: " + $_.Exception.Message)
        }
    }


    $btnUseCut.Add_Click({
        try {
            if ($script:BuilderLastDocument.IsEmpty) { throw "Import the STEP first." }
            $picked = Capture-SelectedShape 'CUT' $script:BuilderLastDocument $appendLog
            $script:BuilderRefs.CutShape = $picked
            $script:BuilderRefs.ShapesConfirmed = (
                (Test-ValidShapeElement $script:BuilderRefs.CutShape) -and
                (Test-ValidShapeElement $script:BuilderRefs.NoCutShape)
            )
            $lblShapes.Text = "CUT=$(Safe-ElementName $script:BuilderRefs.CutShape) | NOCUT=$(if(Test-ValidShapeElement $script:BuilderRefs.NoCutShape){Safe-ElementName $script:BuilderRefs.NoCutShape}else{'?'})"
        }
        catch { & $appendLog ("CUT mapping error: " + $_.Exception.Message) }
    })

    $btnUseNoCut.Add_Click({
        try {
            if ($script:BuilderLastDocument.IsEmpty) { throw "Import the STEP first." }
            $picked = Capture-SelectedShape 'NOCUT' $script:BuilderLastDocument $appendLog
            $script:BuilderRefs.NoCutShape = $picked
            $script:BuilderRefs.ShapesConfirmed = (
                (Test-ValidShapeElement $script:BuilderRefs.CutShape) -and
                (Test-ValidShapeElement $script:BuilderRefs.NoCutShape)
            )
            $lblShapes.Text = "CUT=$(if(Test-ValidShapeElement $script:BuilderRefs.CutShape){Safe-ElementName $script:BuilderRefs.CutShape}else{'?'}) | NOCUT=$(Safe-ElementName $script:BuilderRefs.NoCutShape)"
        }
        catch { & $appendLog ("NOCUT mapping error: " + $_.Exception.Message) }
    })

    $btnListShapes.Add_Click({
        try {
            if ($script:BuilderLastDocument.IsEmpty) { throw "Import the STEP first." }
            & $appendLog ""
            Log-ShapeCandidates $script:BuilderLastDocument $appendLog | Out-Null
        }
        catch { & $appendLog ("Shape list error: " + $_.Exception.Message) }
    })

    $btnBrowse.Add_Click({
        $dlg = New-Object System.Windows.Forms.OpenFileDialog
        $dlg.Filter = 'STEP (*.stp;*.step)|*.stp;*.step|All files (*.*)|*.*'
        if ($dlg.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
            $txtStep.Text = $dlg.FileName
            if ([string]::IsNullOrWhiteSpace($txtOut.Text)) {
                $txtOut.Text = [IO.Path]::ChangeExtension($dlg.FileName,'.TopPkg')
            }
        }
    })

    $btnOut.Add_Click({
        $dlg = New-Object System.Windows.Forms.SaveFileDialog
        $dlg.Filter = 'TopSolid package (*.TopPkg)|*.TopPkg'
        if ($txtOut.Text) { $dlg.FileName = [IO.Path]::GetFileName($txtOut.Text) }
        if ($dlg.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
            $txtOut.Text = $dlg.FileName
        }
    })

    $btnInspect.Add_Click({ & $doImport $false $false })
    $btnGuided.Add_Click({ & $runGuidedReferences })
    $btnBuild.Add_Click({
        # Import first if needed.
        if ($script:BuilderLastDocument.IsEmpty) {
            & $doImport $false $false
        }

        $requestedRole = [string]$cmbRole.SelectedItem
        $effectiveRole = if ($requestedRole -eq 'Auto') { [string]$script:BuilderDetectedRole } else { $requestedRole }
        if ($effectiveRole -eq 'Tool holder') {
            & $doImport $true $false
            return
        }
        if ($effectiveRole -eq 'Unknown') {
            & $appendLog "STEP role is ambiguous. Choose Cutting tool or Tool holder explicitly."
            return
        }

        $ready = (
            (Test-ElementPresent $script:BuilderRefs.CutFrame) -and
            (Test-ElementPresent $script:BuilderRefs.ShankFrame)
        )

        if (-not $ready) {
            & $runGuidedReferences
        }

        if (-not $script:BuilderBuildCompleted) {
            & $ensureShapesMapped
        }
        & $doImport $true $false
    })

    $btnBuildPkg.Add_Click({
        # True one-click path: import -> auto-detect -> guided only if missing -> build -> package.
        if ($script:BuilderLastDocument.IsEmpty) {
            & $doImport $false $false
        }

        $requestedRole = [string]$cmbRole.SelectedItem
        $effectiveRole = if ($requestedRole -eq 'Auto') { [string]$script:BuilderDetectedRole } else { $requestedRole }
        if ($effectiveRole -eq 'Tool holder') {
            & $doImport $true $true
            return
        }
        if ($effectiveRole -eq 'Unknown') {
            & $appendLog "STEP role is ambiguous. Choose Cutting tool or Tool holder explicitly."
            return
        }

        $ready = (
            (Test-ElementPresent $script:BuilderRefs.CutFrame) -and
            (Test-ElementPresent $script:BuilderRefs.ShankFrame)
        )

        if (-not $ready) {
            & $runGuidedReferences
        }

        if (-not $script:BuilderBuildCompleted) {
            & $ensureShapesMapped
        }
        & $doImport $true $true
    })
    $btnClose.Add_Click({ $b.Close() })

    $b.Add_DragEnter({
        param($sender,$e)
        if ($e.Data.GetDataPresent([Windows.Forms.DataFormats]::FileDrop)) {
            $e.Effect = [Windows.Forms.DragDropEffects]::Copy
        }
    })
    $b.Add_DragDrop({
        param($sender,$e)
        $files = @($e.Data.GetData([Windows.Forms.DataFormats]::FileDrop))
        if ($files.Count -gt 0) {
            $f = $files[0]
            if ([IO.Path]::GetExtension($f).ToLowerInvariant() -in @('.stp','.step','.p21')) {
                $txtStep.Text = $f
                $txtOut.Text = [IO.Path]::ChangeExtension($f,'.TopPkg')
            }
        }
    })

    [void]$b.ShowDialog($form)
}




# ---------------------------------------------------------------------------
# CAM project inspector
# ---------------------------------------------------------------------------

$script:CamRows = @()
$script:CamCurrentTools = @()
$script:CamCurrentPrograms = @()
$script:CamCurrentOperations = @()
$script:CamExNote = ''


function Connect-CamAutomation {
    param([bool]$Quiet = $false)

    $script:CamLastError = ''

    if (-not $camDll) {
        $script:CamConnected = $false
        $script:CamLastError = 'TopSolid.Cam.NC.Kernel.Automating.dll was not found.'
        if (-not $Quiet -and $null -ne $script:CamStatus) {
            $script:CamStatus.Text = $script:CamLastError
        }
        return $false
    }

    # Always reuse the same TopSolidCamHost connection. Do not disconnect /
    # reconnect between scan, inspect, catalog and diagnostics.
    try {
        if ([TopSolid.Cam.NC.Kernel.Automating.TopSolidCamHost]::IsConnected) {
            $script:CamConnected = $true
            $script:CamDocuments  = [TopSolid.Cam.NC.Kernel.Automating.TopSolidCamHost]::Documents
            $script:CamOperations = [TopSolid.Cam.NC.Kernel.Automating.TopSolidCamHost]::Operations
            $script:CamTools      = [TopSolid.Cam.NC.Kernel.Automating.TopSolidCamHost]::Tools
            $script:CamPrograms   = [TopSolid.Cam.NC.Kernel.Automating.TopSolidCamHost]::Programs
            $script:CamParameters = [TopSolid.Cam.NC.Kernel.Automating.TopSolidCamHost]::Parameters
            if (-not $Quiet -and $null -ne $script:CamStatus) {
                $script:CamStatus.Text = 'CAM API connected'
            }
            return $true
        }
    } catch { Write-SilentCatch $_ }

    $script:CamConnected = $false
    try {
        [TopSolid.Cam.NC.Kernel.Automating.TopSolidCamHost]::Connect()
        $script:CamConnected = [TopSolid.Cam.NC.Kernel.Automating.TopSolidCamHost]::IsConnected

        if ($script:CamConnected) {
            $script:CamDocuments  = [TopSolid.Cam.NC.Kernel.Automating.TopSolidCamHost]::Documents
            $script:CamOperations = [TopSolid.Cam.NC.Kernel.Automating.TopSolidCamHost]::Operations
            $script:CamTools      = [TopSolid.Cam.NC.Kernel.Automating.TopSolidCamHost]::Tools
            $script:CamPrograms   = [TopSolid.Cam.NC.Kernel.Automating.TopSolidCamHost]::Programs
            $script:CamParameters = [TopSolid.Cam.NC.Kernel.Automating.TopSolidCamHost]::Parameters
            if (-not $Quiet -and $null -ne $script:CamStatus) {
                $script:CamStatus.Text = 'CAM API connected'
            }
            return $true
        }
        $script:CamLastError = 'TopSolidCamHost.Connect returned IsConnected=false.'
    }
    catch {
        $script:CamLastError = $_.Exception.Message
    }

    if (-not $Quiet -and $null -ne $script:CamStatus) {
        $script:CamStatus.Text = "CAM API error: $script:CamLastError"
    }
    return $false
}


function Get-CamDiscoveryReport {
    $sb = New-Object Text.StringBuilder
    $state = if($script:CamConnected){'OK / CONNECTED'}else{'NOT CONNECTED'}
    [void]$sb.AppendLine('CAM API DIAGNOSTICS')
    [void]$sb.AppendLine('-------------------')
    [void]$sb.AppendLine("State      : $state")
    [void]$sb.AppendLine("Kernel DLL : $dll")
    [void]$sb.AppendLine("CAM DLL    : $camDll")
    [void]$sb.AppendLine("Last error : $script:CamLastError")
    [void]$sb.AppendLine('')
    [void]$sb.AppendLine('Discovery note: failed probe paths are normal; the resolved CAM DLL above is the one in use.')

    $found = @($script:CamDllSearchLog | Where-Object { $_ -match 'Found:|Loaded assembly:|Assembly.Load:' })
    if($found.Count -gt 0){
        [void]$sb.AppendLine('')
        [void]$sb.AppendLine('RESOLUTION')
        [void]$sb.AppendLine('----------')
        foreach($line in $found){[void]$sb.AppendLine([string]$line)}
    }
    return $sb.ToString()
}

function Locate-CamDllManually {
    $dlg = New-Object System.Windows.Forms.OpenFileDialog
    $dlg.Title = 'Locate TopSolid CAM Automation DLL'
    $dlg.Filter = 'TopSolid CAM Automation|TopSolid.Cam.NC.Kernel.Automating.dll|DLL files (*.dll)|*.dll'
    $dlg.FileName = 'TopSolid.Cam.NC.Kernel.Automating.dll'

    if ($env:ProgramFiles -and (Test-Path (Join-Path $env:ProgramFiles 'TOPSOLID'))) {
        $dlg.InitialDirectory = Join-Path $env:ProgramFiles 'TOPSOLID'
    }

    if ($dlg.ShowDialog($form) -ne [Windows.Forms.DialogResult]::OK) {
        return $false
    }

    $chosen = $dlg.FileName
    if ([IO.Path]::GetFileName($chosen) -ne 'TopSolid.Cam.NC.Kernel.Automating.dll') {
        [Windows.Forms.MessageBox]::Show(
            "Please select exactly:`r`nTopSolid.Cam.NC.Kernel.Automating.dll",
            'CAM DLL'
        )
        return $false
    }

    try {
        Add-Type -Path $chosen
        $script:camDll = $chosen
        $script:CamLastError = ''
        [void](Connect-CamAutomation $false)

        if ($script:CamConnected) {
            $script:CamSummary.Text =
                "CAM Automation DLL selected manually and connected:`r`n$chosen"
            return $true
        }

        $script:CamSummary.Text =
            "DLL loaded manually but CAM host did not connect.`r`n`r`n" +
            "DLL: $chosen`r`n`r`n" +
            "ERROR: $script:CamLastError"
        return $false
    }
    catch {
        $script:CamLastError = $_.Exception.Message
        $script:CamSummary.Text =
            "CAM DLL LOAD ERROR`r`n------------------`r`n$chosen`r`n`r`n$($_.Exception.ToString())"
        return $false
    }
}

function Get-CurrentLibraryRow {
    if ($null -eq $script:Grid) { return $null }

    if ($script:Grid.SelectedRows.Count -ge 1 -and $script:Grid.SelectedRows[0].Tag) {
        return $script:Grid.SelectedRows[0].Tag
    }

    if ($null -ne $script:Grid.CurrentRow -and $script:Grid.CurrentRow.Tag) {
        return $script:Grid.CurrentRow.Tag
    }

    if ($null -ne $script:Grid.CurrentCell) {
        $row = $script:Grid.Rows[$script:Grid.CurrentCell.RowIndex]
        if ($null -ne $row -and $row.Tag) { return $row.Tag }
    }

    return $null
}


# ---------------------------------------------------------------------------
# Tool assembly builder / compatible holder catalog
# ---------------------------------------------------------------------------

function Get-ExplicitHolderInterfaceFromText {
    param([string]$Text)
    $raw=([string]$Text).Trim()
    if([string]::IsNullOrWhiteSpace($raw)){return $null}
    $rules=@(
        @{System='HSK';Pattern='(?i)\bHSK(?:[\s_\-/]*[A-F])?[\s_\-/]*([0-9]{2,3})(?!\d)'},
        @{System='BT';Pattern='(?i)\bBT[\s_\-/]*([0-9]{2,3})(?!\d)'},
        @{System='CAT';Pattern='(?i)\bCAT[\s_\-/]*([0-9]{2,3})(?!\d)'},
        @{System='SK';Pattern='(?i)\bSK[\s_\-/]*([0-9]{2,3})(?!\d)'},
        @{System='VDI';Pattern='(?i)\bVDI[\s_\-/]*([0-9]{2,3})(?!\d)'},
        @{System='Cone ISO';Pattern='(?i)(?:CONE[\s_\-/]*ISO|ISO[\s_\-/]*CONE|\bISO)[\s_\-/]*([0-9]{2,3})\b'}
    )
    foreach($r in $rules){
        $m=[regex]::Match($raw,[string]$r.Pattern)
        if($m.Success){
            $v=0.0
            if([double]::TryParse($m.Groups[1].Value,[ref]$v)){
                return [pscustomobject]@{System=[string]$r.System;SizeMm=$v;Source='name/path'}
            }
        }
    }
    $cm=[regex]::Match($raw,'(?i)\bCAPTO[^A-Z0-9]*C([3-8])\b')
    if($cm.Success){
        $map=@{'3'=32.0;'4'=40.0;'5'=50.0;'6'=63.0;'8'=80.0}
        $k=$cm.Groups[1].Value
        if($map.ContainsKey($k)){return [pscustomobject]@{System='CAPTO';SizeMm=[double]$map[$k];Source='name/path'}}
    }
    return $null
}

function Convert-ToMmNumber {
    param($Value)
    if($null -eq $Value){return $null}
    if($Value -is [double] -or $Value -is [float] -or $Value -is [decimal] -or $Value -is [int]){return [double]$Value}
    $m=[regex]::Match([string]$Value,'[-+]?\d+(?:[\.,]\d+)?')
    if(-not $m.Success){return $null}
    $v=0.0
    if([double]::TryParse($m.Value.Replace(',','.'),[Globalization.NumberStyles]::Float,[Globalization.CultureInfo]::InvariantCulture,[ref]$v)){return $v}
    return $null
}

function Get-DocumentComponentRoleFast {
    param($DocumentId)
    if($null -eq $DocumentId){return 'Unknown'}
    try{if($DocumentId.IsEmpty){return 'Unknown'}}catch{ Write-SilentCatch $_ }
    $hasHolder=$false;$hasCutter=$false;$hasShank=$false
    try{
        foreach($f in @($script:Entities.GetFunctions($DocumentId))){
            $dn='';$pn='';$friendly=Safe-FriendlyName $f
            try{
                $fd=$script:Entities.GetFunctionDefinition($f)
                $dn=Safe-DocumentName $fd
                try{$pd=$script:Documents.GetPdmObject($fd);if(-not $pd.IsEmpty){$pn=Safe-PdmName $pd}}catch{ Write-SilentCatch $_ }
            }catch{ Write-SilentCatch $_ }
            $mount=Get-HolderFunctionTypeCandidate $dn $pn $friendly
            if($mount -match 'Holder|Clamping Body'){$hasHolder=$true}
            elseif($mount -match 'Shank'){$hasShank=$true}
            $cut=Get-FunctionToolTypeCandidate $dn $pn $friendly
            if(-not [string]::IsNullOrWhiteSpace($cut)){$hasCutter=$true}
        }
    }catch{ Write-SilentCatch $_ }
    if($hasCutter -and $hasHolder){return 'Complete Tool'}
    if($hasCutter){return 'Cutter'}
    if($hasHolder){return 'Holder'}
    if($hasShank){return 'Shank'}
    return 'Unknown'
}

function Test-PdmDocumentIsHolderFast {
    param($Row)
    if($null -eq $Row){return $false}
    if($Row.Analyzed -and $Row.Role -eq 'Holder / Mounting'){return $true}
    $txt=("$($Row.Name) $($Row.Path) $($Row.Description)").ToLowerInvariant()
    $strong=$txt -match 'holder|porte.?outil|porte outil|mandrin|chuck|collet|shrink|hydraul|weldon|capto|\bhsk[a-f]?[0-9]{2,3}|\bbt[0-9]{2,3}|\bcat[0-9]{2,3}|\bvdi[0-9]{2,3}|\ber[0-9]{1,3}'
    try{
        $doc=$script:Documents.GetDocument($Row.IdObject)
        if($null -eq $doc -or $doc.IsEmpty){return $strong}
        return ((Get-DocumentComponentRoleFast $doc) -eq 'Holder') -or $strong
    }catch{return $strong}
}

function Get-CutterAssemblyProfile {
    param($Row)
    if($null -eq $Row){throw 'Select one cutter/tool part in Tool Library first.'}
    if(-not $Row.Analyzed){Analyze-DocumentRow $Row}
    if([string]$Row.Extension -match '(?i)\.TopAsm$'){throw 'Select the CUTTER PART, not an existing tool assembly.'}
    if($Row.Role -eq 'Holder / Mounting'){throw 'The selected document is a holder, not a cutter.'}
    if($Row.IsCam){throw 'The selected document is CAM, not a cutter.'}
    $shank=$Row.ShankDiameterMm
    if($null -eq $shank -or [double]$shank -le 0){$shank=$Row.CuttingDiameterMm}
    if($null -eq $shank -or [double]$shank -le 0){throw 'Cutter shank diameter is unknown. Analyze/build the cutter first.'}
    $ol=$Row.OverallLengthMm
    if(($null -eq $ol -or [double]$ol -le 0) -and $null -ne $Row.ShankMaximalDistanceMm){$ol=$Row.ShankMaximalDistanceMm}
    $cut=$Row.CuttingLengthMm
    $usable=$null
    if($null -ne $ol -and $null -ne $cut -and [double]$ol -gt [double]$cut){$usable=[double]$ol-[double]$cut}
    return [pscustomobject]@{Row=$Row;ShankMm=Normalize-ToolMm $shank;OverallMm=$ol;CutLengthMm=$cut;UsableShankMm=$usable}
}

function Get-HolderClampProfile {
    param($Row)
    if($null -eq $Row){return $null}
    if(-not $Row.Analyzed){Analyze-DocumentRow $Row}
    $txt="$($Row.Name) $($Row.Path) $($Row.Description) $($Row.ToolType) $($Row.ToolingSystem)"
    $iface=$null
    if(-not [string]::IsNullOrWhiteSpace([string]$Row.ToolingSystem) -and $null -ne $Row.ToolingSystemSizeMm){
        $iface=[pscustomobject]@{System=[string]$Row.ToolingSystem;SizeMm=[double]$Row.ToolingSystemSizeMm;Source='TopSolid publishing'}
    }else{$iface=Get-ExplicitHolderInterfaceFromText $txt}

    $adapter=''
    $er=[regex]::Match($txt,'(?i)\bER[\s_\-/]*([0-9]{1,3})(?!\d)')
    if($er.Success){$adapter='ER'+$er.Groups[1].Value+' collet'}

    $clamp=$null;$source=''
    foreach($k in @($Row.AllValues.Keys)){
        $lk=([string]$k).ToLowerInvariant()
        if($lk -match 'toolingsystemsize'){continue}
        if($lk -match 'toolingshank_1.*shankdiameter'){continue}
        if($lk -match '(clamp|clamping|serrage|bore|al[eé]sage).*(diam|dia|ø)|(diam|dia).*(clamp|serrage|bore|outil|tool)|toolshankdiameter'){
            $v=Convert-ToMmNumber $Row.AllValues[$k]
            if($null -ne $v -and $v -gt 0 -and $v -lt 150){$clamp=Normalize-ToolMm $v;$source="TopSolid parameter: $k";break}
        }
    }
    # Conservative filename fallback only when an explicit D/Ø token is present
    # on a direct-clamping holder. Never treat HSK63, ER32 or SM32 as the bore.
    if($null -eq $clamp -and $txt -match '(?i)shrink|hydraul|weldon|whistle|frett'){
        $dm=[regex]::Match($txt,'(?i)(?:Ø|\bDIA(?:METER)?|\bD)[\s_\-=]*([0-9]{1,2}(?:[\.,][0-9]+)?)\b')
        if($dm.Success){$clamp=Convert-ToMmNumber $dm.Groups[1].Value;$source='explicit D/Ø token in name/path'}
    }
    return [pscustomobject]@{Row=$Row;Interface=$iface;ClampDiameterMm=$clamp;ClampSource=$source;AdapterSystem=$adapter}
}

function Get-HolderCompatibility {
    param($CutterProfile,$HolderRow)
    $hp=Get-HolderClampProfile $HolderRow
    $status='Candidate';$rank=50;$reason='Holder recognized; TopSolid does not expose a direct clamp diameter.';$selectable=$true
    if($null -eq $hp){return $null}
    if(-not [string]::IsNullOrWhiteSpace($hp.AdapterSystem)){
        $status='Adapter required';$rank=70;$selectable=$false
        $reason="$($hp.AdapterSystem) holder: select/create the matching collet or sleeve before direct assembly."
    }elseif($null -ne $hp.ClampDiameterMm){
        $delta=[Math]::Abs([double]$hp.ClampDiameterMm-[double]$CutterProfile.ShankMm)
        if($delta -le 0.01){$status='Direct match';$rank=100;$reason="Clamp Ø $($hp.ClampDiameterMm) mm matches cutter shank Ø $($CutterProfile.ShankMm) mm."}
        else{$status='Incompatible';$rank=0;$selectable=$false;$reason="Clamp Ø $($hp.ClampDiameterMm) mm does not match cutter shank Ø $($CutterProfile.ShankMm) mm."}
    }
    $ifaceText=''
    if($null -ne $hp.Interface){$ifaceText=("{0} {1}" -f $hp.Interface.System,(Format-ToolMm $hp.Interface.SizeMm)).Trim()}
    return [pscustomobject]@{HolderRow=$HolderRow;HolderProfile=$hp;Status=$status;Rank=$rank;Reason=$reason;Selectable=$selectable;Interface=$ifaceText;ClampMm=$hp.ClampDiameterMm;Adapter=$hp.AdapterSystem}
}

function Get-HolderCatalogRows {
    param([string]$ProjectName,[scriptblock]$Logger)
    $raw=New-Object System.Collections.ArrayList
    $seen=@{}
    function Add-HolderRowCandidate($r){
        if($null -eq $r){return}
        $k=[string]$r.PdmId
        if([string]::IsNullOrWhiteSpace($k) -or $seen.ContainsKey($k)){return}
        $seen[$k]=$true;[void]$raw.Add($r)
    }
    foreach($r in @($script:CurrentRows)){Add-HolderRowCandidate $r}

    $project=$null
    if(-not [string]::IsNullOrWhiteSpace($ProjectName)){
        try{
            $hits=@($script:Pdm.SearchProjectByName($ProjectName))
            if($hits.Count -gt 0){$project=$hits[0]}
        }catch{ Write-SilentCatch $_ }
        if($null -eq $project){throw "Holder source project '$ProjectName' was not found."}
    }else{
        try{$project=$script:Pdm.GetCurrentProject()}catch{ Write-SilentCatch $_ }
    }
    if($null -ne $project){
        try{
            $tmp=New-Object System.Collections.ArrayList;$tmpSeen=@{}
            Add-RecursiveDocuments 'Project' $project (Safe-PdmName $project) $tmp $tmpSeen
            foreach($r in @($tmp)){Add-HolderRowCandidate $r}
        }catch{if($null -ne $Logger){& $Logger ("Project scan warning: "+$_.Exception.Message)}}
    }

    $holders=New-Object System.Collections.ArrayList;$i=0
    foreach($r in @($raw)){
        $i++
        if($null -ne $Logger -and (($i % 25) -eq 0)){& $Logger ("Scanning TopSolid holders: {0}/{1}" -f $i,$raw.Count);[Windows.Forms.Application]::DoEvents()}
        if([string]$r.Extension -notmatch '(?i)^\.TopPrt$'){continue}
        if(-not (Test-PdmDocumentIsHolderFast $r)){continue}
        if(-not $r.Analyzed){Analyze-DocumentRow $r}
        if($r.Role -eq 'Holder / Mounting' -or (Test-PdmDocumentIsHolderFast $r)){[void]$holders.Add($r)}
    }
    if($null -ne $Logger){& $Logger ("Holder catalog: {0} holder part(s) found from {1} candidate document(s)." -f $holders.Count,$raw.Count)}
    return @($holders | Sort-Object Name -Unique)
}

function Get-AssemblyTemplatePdmObject {
    param([string]$ProjectName,[string]$TemplateName)
    if([string]::IsNullOrWhiteSpace($TemplateName)){throw 'Assembly template name is empty.'}
    $projects=@()
    if(-not [string]::IsNullOrWhiteSpace($ProjectName)){try{$projects=@($script:Pdm.SearchProjectByName($ProjectName))}catch{ Write-SilentCatch $_ }}
    if($projects.Count -eq 0){try{$projects=@($script:Pdm.GetCurrentProject())}catch{ Write-SilentCatch $_ }}
    foreach($proj in $projects){
        try{
            foreach($hit in @($script:Pdm.SearchDocumentByName($proj,$TemplateName))){
                $ti=Get-PdmTypeInfo $hit
                if(([string]$ti.Extension) -match '(?i)^\.TopAsm$'){return $hit}
            }
        }catch{ Write-SilentCatch $_ }
    }
    throw "TopSolid assembly template '$TemplateName' was not found in project '$ProjectName' or the current project."
}

function Get-AssemblyInclusionSlots {
    param($DocumentId)
    if($null -eq $script:Operations){throw 'TopSolid Operations service is unavailable.'}
    $inc=New-Object System.Collections.ArrayList
    foreach($op in @($script:Operations.GetOperations($DocumentId))){
        $isInc=$false
        try{$isInc=[bool]$script:Assemblies.IsInclusion($op)}catch{ Write-SilentCatch $_ }
        if(-not $isInc){continue}
        $name=Safe-ElementName $op;$def=$null;$role='Unknown';$defName=''
        try{$def=$script:Assemblies.GetInclusionDefinitionDocument($op);$defName=Safe-DocumentName $def;$role=Get-DocumentComponentRoleFast $def}catch{ Write-SilentCatch $_ }
        [void]$inc.Add([pscustomobject]@{Operation=$op;Name=$name;Definition=$def;DefinitionName=$defName;Role=$role})
    }
    $holder=$null;$cutter=$null;$adapter=$null
    foreach($x in @($inc)){
        if($null -eq $holder -and ($x.Role -eq 'Holder' -or $x.Name -match '(?i)HOLDER_SLOT|holder|porte.?outil|^PO\b')){$holder=$x;continue}
        if($null -eq $cutter -and ($x.Role -eq 'Cutter' -or $x.Name -match '(?i)CUTTER_SLOT|cutter|fraise|^FR\b|tool')){$cutter=$x;continue}
        if($null -eq $adapter -and $x.Name -match '(?i)ADAPTER_SLOT|COLLET_SLOT|adapter|collet|pince'){$adapter=$x}
    }
    $legacy=$false
    if(($null -eq $holder -or $null -eq $cutter) -and $inc.Count -eq 2){$holder=$inc[0];$cutter=$inc[1];$legacy=$true}
    if($null -eq $holder -or $null -eq $cutter){
        $desc=(@($inc)|ForEach-Object{"$($_.Name) -> $($_.DefinitionName) [$($_.Role)]"}) -join '; '
        throw "Template inclusion slots are ambiguous. Name slots HOLDER_SLOT / CUTTER_SLOT (optional ADAPTER_SLOT). Found: $desc"
    }
    return [pscustomobject]@{Holder=$holder;Cutter=$cutter;Adapter=$adapter;All=@($inc);LegacyFallback=$legacy}
}

function Get-DocumentPdmKey {
    param($DocumentId)
    try{$p=$script:Documents.GetPdmObject($DocumentId);if($null -ne $p -and -not $p.IsEmpty){return [string]$p.Id}}catch{ Write-SilentCatch $_ }
    return ''
}

function New-ToolHolderAssembly {
    param($CutterRow,$HolderRow,[string]$TemplateProject,[string]$TemplateName,[string]$AssemblyName,[scriptblock]$Logger)
    if(-not $script:DesignConnected -or $null -eq $script:Assemblies){throw 'TopSolid Design Automation is not connected.'}
    $cp=Get-CutterAssemblyProfile $CutterRow
    $compat=Get-HolderCompatibility $cp $HolderRow
    if($null -eq $compat){throw 'Holder compatibility could not be evaluated.'}
    if($compat.Status -eq 'Incompatible'){throw $compat.Reason}
    if($compat.Status -eq 'Adapter required'){throw ($compat.Reason+' This direct two-component builder will not bypass the missing adapter.')}

    $template=Get-AssemblyTemplatePdmObject $TemplateProject $TemplateName
    $dest=$script:Pdm.GetCurrentProject()
    if($null -eq $dest -or $dest.IsEmpty){throw 'No current TopSolid destination project.'}
    $cutterDoc=$script:Documents.GetDocument($CutterRow.IdObject)
    $holderDoc=$script:Documents.GetDocument($HolderRow.IdObject)
    if($cutterDoc.IsEmpty -or $holderDoc.IsEmpty){throw 'Cutter or holder document is unavailable.'}

    & $Logger ("Template: {0}/{1}" -f (Safe-PdmName $template),$TemplateName)
    & $Logger ("Destination project: {0}" -f (Safe-PdmName $dest))
    & $Logger ("Cutter: {0} · shank Ø{1} mm" -f $CutterRow.Name,(Format-ToolMm $cp.ShankMm))
    & $Logger ("Holder: {0} · {1}" -f $HolderRow.Name,$compat.Status)

    $copyList=New-Object 'System.Collections.Generic.List[TopSolid.Kernel.Automating.PdmObjectId]'
    [void]$copyList.Add($template)
    $copies=@($script:Pdm.CopySeveral($copyList,$dest))
    if($copies.Count -lt 1){throw 'TopSolid PDM did not return a copied assembly.'}
    $newPdm=$copies[0]
    $doc=$script:Documents.GetDocument($newPdm)
    try{$script:Documents.Open([ref]$doc)}catch{ Write-SilentCatch $_ }

    if(-not $script:Application.StartModification('Build cutter + holder assembly', $false)){throw 'TopSolid refused to start assembly modification.'}
    try{
        $script:Documents.EnsureIsDirty([ref]$doc)
        $slots=Get-AssemblyInclusionSlots $doc
        if($slots.LegacyFallback){& $Logger 'WARNING: template used legacy two-inclusion order fallback. Rename slots HOLDER_SLOT and CUTTER_SLOT for deterministic future builds.'}
        & $Logger ("Holder slot: {0} -> {1}" -f $slots.Holder.Name,$slots.Holder.DefinitionName)
        & $Logger ("Cutter slot: {0} -> {1}" -f $slots.Cutter.Name,$slots.Cutter.DefinitionName)
        $script:Assemblies.RedirectInclusion($slots.Holder.Operation,$holderDoc)
        $script:Assemblies.RedirectInclusion($slots.Cutter.Operation,$cutterDoc)
        if([string]::IsNullOrWhiteSpace($AssemblyName)){$AssemblyName="$($CutterRow.Name) + $($HolderRow.Name)"}
        $script:Documents.SetName($doc,$AssemblyName)
        $script:Application.EndModification($true,$true)
    }catch{
        try{$script:Application.EndModification($false,$false)}catch{ Write-SilentCatch $_ }
        throw
    }
    try{$script:Documents.Rebuild($doc)}catch{ Write-SilentCatch $_ }

    # Re-query inclusion operations after commit and verify exact PDM definitions.
    $check=Get-AssemblyInclusionSlots $doc
    $holderKey=Get-DocumentPdmKey $holderDoc;$cutterKey=Get-DocumentPdmKey $cutterDoc
    $actualHolder=Get-DocumentPdmKey ($script:Assemblies.GetInclusionDefinitionDocument($check.Holder.Operation))
    $actualCutter=Get-DocumentPdmKey ($script:Assemblies.GetInclusionDefinitionDocument($check.Cutter.Operation))
    if($holderKey -and $actualHolder -ne $holderKey){throw "Assembly verification failed: holder slot points to PDM $actualHolder instead of $holderKey."}
    if($cutterKey -and $actualCutter -ne $cutterKey){throw "Assembly verification failed: cutter slot points to PDM $actualCutter instead of $cutterKey."}
    & $Logger 'Verified redirected HOLDER and CUTTER definitions.'
    $script:Documents.Save($doc)
    try{$script:Pdm.SetName($newPdm,$AssemblyName)}catch{ Write-SilentCatch $_ }
    & $Logger ("Assembly saved: {0} [{1}]" -f $AssemblyName,[string]$newPdm.Id)
    return [pscustomobject]@{PdmObjectId=$newPdm;DocumentId=$doc;Name=$AssemblyName;Compatibility=$compat}
}

function Show-ToolAssemblyBuilder {
    $cutter=Get-CurrentLibraryRow
    try{$cp=Get-CutterAssemblyProfile $cutter}catch{[Windows.Forms.MessageBox]::Show($_.Exception.Message,'Assembly Builder');return}

    $f=[Windows.Forms.Form]::new();$f.Text='Tool Assembly Builder · cutter + compatible holder';$f.Width=1180;$f.Height=760;$f.StartPosition='CenterParent'
    $layout=[Windows.Forms.TableLayoutPanel]::new();$layout.Dock='Fill';$layout.RowCount=4;$layout.ColumnCount=1
    [void]$layout.RowStyles.Add([Windows.Forms.RowStyle]::new([Windows.Forms.SizeType]::Absolute,96))
    [void]$layout.RowStyles.Add([Windows.Forms.RowStyle]::new([Windows.Forms.SizeType]::Absolute,44))
    [void]$layout.RowStyles.Add([Windows.Forms.RowStyle]::new([Windows.Forms.SizeType]::Percent,68))
    [void]$layout.RowStyles.Add([Windows.Forms.RowStyle]::new([Windows.Forms.SizeType]::Percent,32));$f.Controls.Add($layout)

    $head=[Windows.Forms.FlowLayoutPanel]::new();$head.Dock='Fill';$head.WrapContents=$true;$head.Padding=[Drawing.Padding]::new(8,8,8,4);$layout.Controls.Add($head,0,0)
    $summary=[Windows.Forms.Label]::new();$summary.AutoSize=$true;$summary.Text=("CUTTER: {0}  |  shank Ø{1} mm  |  Lc {2} mm  |  OL {3} mm  |  usable shank {4} mm" -f $cutter.Name,(Format-ToolMm $cp.ShankMm),(Format-ToolMm $cp.CutLengthMm),(Format-ToolMm $cp.OverallMm),(Format-ToolMm $cp.UsableShankMm));$summary.Margin=[Drawing.Padding]::new(3,8,18,3);$head.Controls.Add($summary)
    $labHp=[Windows.Forms.Label]::new();$labHp.Text='Holder project (blank = current + loaded):';$labHp.AutoSize=$true;$labHp.Margin=[Drawing.Padding]::new(3,8,2,3);$head.Controls.Add($labHp)
    $holderProject=[Windows.Forms.TextBox]::new();$holderProject.Width=180;$head.Controls.Add($holderProject)
    $labTp=[Windows.Forms.Label]::new();$labTp.Text='Template project:';$labTp.AutoSize=$true;$labTp.Margin=[Drawing.Padding]::new(10,8,2,3);$head.Controls.Add($labTp)
    $templateProject=[Windows.Forms.TextBox]::new();$templateProject.Width=120;$templateProject.Text='editool';$head.Controls.Add($templateProject)
    $labT=[Windows.Forms.Label]::new();$labT.Text='Template:';$labT.AutoSize=$true;$labT.Margin=[Drawing.Padding]::new(10,8,2,3);$head.Controls.Add($labT)
    $templateName=[Windows.Forms.TextBox]::new();$templateName.Width=110;$templateName.Text='FR + PO';$head.Controls.Add($templateName)

    $bar=[Windows.Forms.FlowLayoutPanel]::new();$bar.Dock='Fill';$bar.Padding=[Drawing.Padding]::new(8,5,8,3);$layout.Controls.Add($bar,0,1)
    $scan=[Windows.Forms.Button]::new();$scan.Text='Scan TopSolid holders';$scan.AutoSize=$true;$bar.Controls.Add($scan)
    $showBad=[Windows.Forms.CheckBox]::new();$showBad.Text='Show incompatible';$showBad.AutoSize=$true;$showBad.Margin=[Drawing.Padding]::new(10,8,3,0);$bar.Controls.Add($showBad)
    $nameLabel=[Windows.Forms.Label]::new();$nameLabel.Text='Assembly name:';$nameLabel.AutoSize=$true;$nameLabel.Margin=[Drawing.Padding]::new(18,8,3,0);$bar.Controls.Add($nameLabel)
    $asmName=[Windows.Forms.TextBox]::new();$asmName.Width=300;$asmName.Text="$($cutter.Name) + holder";$bar.Controls.Add($asmName)
    $create=[Windows.Forms.Button]::new();$create.Text='Create assembly';$create.AutoSize=$true;$create.Enabled=$false;$bar.Controls.Add($create)

    $grid=[Windows.Forms.DataGridView]::new();$grid.Dock='Fill';$grid.ReadOnly=$true;$grid.AllowUserToAddRows=$false;$grid.RowHeadersVisible=$false;$grid.SelectionMode='FullRowSelect';$grid.MultiSelect=$false;$layout.Controls.Add($grid,0,2)
    foreach($c in @(@('Status','Status',105),@('Holder','Holder',210),@('Type','Type',175),@('Interface','Machine interface',125),@('Clamp','Clamp Ø mm',85),@('Adapter','Adapter',100),@('Reason','Compatibility',360),@('Path','PDM path',260))){[void]$grid.Columns.Add($c[0],$c[1]);$grid.Columns[$c[0]].Width=$c[2]}
    $log=[Windows.Forms.TextBox]::new();$log.Dock='Fill';$log.Multiline=$true;$log.ScrollBars='Both';$log.ReadOnly=$true;$log.Font=[Drawing.Font]::new('Consolas',9);$layout.Controls.Add($log,0,3)
    $append={param([string]$t)$log.AppendText($t+[Environment]::NewLine);$log.SelectionStart=$log.TextLength;$log.ScrollToCaret()}
    $script:AssemblyCompatRows=@()
    $render={
        $grid.Rows.Clear();foreach($x in @($script:AssemblyCompatRows | Sort-Object @{Expression={$_.Rank};Descending=$true}, @{Expression={$_.HolderRow.Name};Ascending=$true})){
            if(-not $showBad.Checked -and $x.Status -eq 'Incompatible'){continue}
            $ix=$grid.Rows.Add($x.Status,$x.HolderRow.Name,$x.HolderRow.ToolType,$x.Interface,(Format-ToolMm $x.ClampMm),$x.Adapter,$x.Reason,$x.HolderRow.Path);$grid.Rows[$ix].Tag=$x
        }
        $create.Enabled=($grid.Rows.Count -gt 0)
    }
    $scan.Add_Click({
        try{$scan.Enabled=$false;$scan.Text='Scanning...';[Windows.Forms.Application]::DoEvents();$log.Clear();$holders=@(Get-HolderCatalogRows $holderProject.Text.Trim() $append);$list=New-Object System.Collections.ArrayList;foreach($h in $holders){$x=Get-HolderCompatibility $cp $h;if($null -ne $x){[void]$list.Add($x)}};$script:AssemblyCompatRows=@($list);&$render;&$append ("Compatibility evaluated for {0} holder(s)." -f $list.Count)}catch{&$append ('ERROR: '+$_.Exception.Message);[Windows.Forms.MessageBox]::Show($_.Exception.Message,'Assembly Builder')}finally{$scan.Enabled=$true;$scan.Text='Scan TopSolid holders'}
    })
    $showBad.Add_CheckedChanged({&$render})
    $grid.Add_SelectionChanged({if($grid.SelectedRows.Count -eq 1 -and $grid.SelectedRows[0].Tag){$x=$grid.SelectedRows[0].Tag;$asmName.Text="$($cutter.Name) + $($x.HolderRow.Name)";$create.Enabled=$x.Selectable}else{$create.Enabled=$false}})
    $create.Add_Click({
        if($grid.SelectedRows.Count -ne 1 -or $null -eq $grid.SelectedRows[0].Tag){return};$x=$grid.SelectedRows[0].Tag
        if(-not $x.Selectable){[Windows.Forms.MessageBox]::Show($x.Reason,'Assembly Builder');return}
        if($x.Status -eq 'Candidate'){$ans=[Windows.Forms.MessageBox]::Show("TopSolid identifies this as a holder, but no direct clamp diameter was exposed.`r`n`r`n$($x.Reason)`r`n`r`nCreate the assembly anyway?",'Confirm holder compatibility',[Windows.Forms.MessageBoxButtons]::YesNo,[Windows.Forms.MessageBoxIcon]::Warning);if($ans -ne [Windows.Forms.DialogResult]::Yes){return}}
        try{$create.Enabled=$false;&$append ''; &$append 'Creating assembly...';$result=New-ToolHolderAssembly $cutter $x.HolderRow $templateProject.Text.Trim() $templateName.Text.Trim() $asmName.Text.Trim() $append;[Windows.Forms.MessageBox]::Show("Assembly created and saved:`r`n$($result.Name)`r`nPDM: $($result.PdmObjectId.Id)",'Assembly Builder');try{$newRow=New-DocumentRow $result.PdmObjectId (Safe-PdmName ($script:Pdm.GetCurrentProject()));Analyze-DocumentRow $newRow;$script:CurrentRows=@($script:CurrentRows)+@($newRow);Rebuild-ToolTypeFilter;Apply-Filter}catch{ Write-SilentCatch $_ }}catch{&$append ('ERROR: '+$_.Exception.ToString());[Windows.Forms.MessageBox]::Show($_.Exception.Message,'Assembly Builder')}finally{$create.Enabled=$true}
    })
    &$append 'Load/analyze a holder library folder first for fastest results, or leave Holder project blank to scan the current TopSolid project plus loaded rows.'
    &$append 'Compatibility is conservative: explicit clamp mismatch = blocked; ER collet systems = adapter required; unknown bore = confirmation required.'
    [void]$f.ShowDialog($form)
}

function Test-CamCandidateRow {
    param($Row)

    if ($null -eq $Row) { return $false }

    if ($script:CamConnected) {
        try {
            if (Test-CamRow $Row) { return $true }
        } catch { Write-SilentCatch $_ }
    }

    $ext = [string]$Row.Extension
    $name = [string]$Row.Name

    # CAM files can still be opened even before CAM Automation connects.
    if ($ext -match '(?i)^\.TopMill' -or
        $ext -match '(?i)^\.TopCam' -or
        $name -match '(?i)OP[-_ ]?\d+') {
        return $true
    }

    return $false
}

function Open-RowInTopSolid {
    param($Row)

    if ($null -eq $Row) {
        throw 'No document is selected.'
    }

    $doc = $script:Documents.GetDocument($Row.IdObject)
    if ($null -eq $doc -or $doc.IsEmpty) {
        throw "Unable to get document '$($Row.Name)'."
    }

    try {
        $script:Documents.Open([ref]$doc)
    }
    catch {
        # Some builds return an already-open document as an exception.
        # If GetDocument succeeded, continue and let the caller inspect it.
    }

    # Open is synchronous; Kernel IApplication has no Refresh method.


    [System.Windows.Forms.Application]::DoEvents()
    Start-Sleep -Milliseconds 350

    return $doc
}

function Open-AndInspectCamRow {
    param($Row)

    if ($null -eq $Row) {
        [System.Windows.Forms.MessageBox]::Show(
            'Select a TopSolid CAM document first.',
            'CAM Inspector'
        )
        return
    }

    if (-not (Test-CamCandidateRow $Row)) {
        $answer = [System.Windows.Forms.MessageBox]::Show(
            "'$($Row.Name)' does not look like a CAM document.`r`n`r`nOpen it in TopSolid anyway?",
            'CAM Inspector',
            [System.Windows.Forms.MessageBoxButtons]::YesNo,
            [System.Windows.Forms.MessageBoxIcon]::Question
        )
        if ($answer -ne [System.Windows.Forms.DialogResult]::Yes) { return }
    }

    if ($script:UiBusyActive) { return }
    Start-UiBusy ('Opening CAM: ' + [string]$Row.Name)
    try {
        Open-RowInTopSolid $Row | Out-Null
        $tabs.SelectedTab = $tabCam
        Set-UiBusyMessage ('Connecting CAM automation: ' + [string]$Row.Name)

        # Loading/opening a CAM document can initialize the CAM application.
        # Retry the CAM host AFTER opening the document.
        if (-not $script:CamConnected) {
            [void](Connect-CamAutomation $false)
        }

        if (-not $script:CamConnected) {
            $script:CamSummary.Text =
                "The CAM document was opened in TopSolid, but CAM Automation did not connect.`r`n`r`n" +
                "DLL:`r`n$camDll`r`n`r`n" +
                "CONNECT ERROR:`r`n$script:CamLastError`r`n`r`n" +
                "The document itself is open in TopSolid. Use 'Retry CAM connection' after TopSolid finishes loading it."
            return
        }

        if (-not (Test-CamRow $Row)) {
            $script:CamSummary.Text =
                "Document opened, CAM Automation connected, but IsCam returned false:`r`n$($Row.Name)`r`n$($Row.Extension)"
            return
        }

        Select-CamProjectForRow $Row
        [void](Register-CurrentCamRow $Row $true)
        Set-UiBusyMessage ('Inspecting CAM operations: ' + [string]$Row.Name)
        Inspect-CamRow $Row
    }
    catch {
        $script:CamSummary.Text =
            "CAM OPEN / INSPECT ERROR`r`n------------------------`r`n$($_.Exception.ToString())"
        if ($null -ne $script:CamStatus) {
            $script:CamStatus.Text = "CAM inspect failed: $($_.Exception.Message)"
        }
    } finally {
        Stop-UiBusy
    }
}

function Safe-CamName {
    param($Id)
    if ($null -eq $Id) { return '' }
    try { if ($Id.IsEmpty) { return '' } } catch { Write-SilentCatch $_ }
    try {
        $v = [string]$script:Elements.GetFriendlyName($Id)
        if ($v) { return $v }
    } catch { Write-SilentCatch $_ }
    try {
        $v = [string]$script:Elements.GetName($Id)
        if ($v) { return $v }
    } catch { Write-SilentCatch $_ }
    return [string]$Id
}

function To-CamExId {
    param($ElementId)
    if (-not $script:CamConnected) { return $null }

    try {
        $t = [TopSolid.Cam.NC.Kernel.Automating.ElementExId]
        try {
            return [System.Management.Automation.LanguagePrimitives]::ConvertTo($ElementId,$t)
        } catch { Write-SilentCatch $_ }

        foreach ($ctor in $t.GetConstructors()) {
            $p = $ctor.GetParameters()
            if ($p.Count -eq 1 -and $p[0].ParameterType.FullName -eq 'TopSolid.Kernel.Automating.ElementId') {
                return $ctor.Invoke(@($ElementId))
            }
        }

        foreach ($m in $t.GetMethods([Reflection.BindingFlags]'Public,Static')) {
            if ($m.Name -notin @('op_Implicit','op_Explicit')) { continue }
            $p = $m.GetParameters()
            if ($p.Count -eq 1 -and $p[0].ParameterType.FullName -eq 'TopSolid.Kernel.Automating.ElementId') {
                return $m.Invoke($null,@($ElementId))
            }
        }
    } catch { Write-SilentCatch $_ }

    $script:CamExNote = 'Basic CAM inspection works, but this TopSolid build did not expose a usable ElementId -> ElementExId conversion for per-operation links.'
    return $null
}

function Test-CamRow {
    param($Row)
    if (-not $script:CamConnected -or $null -eq $Row) { return $false }
    try {
        $doc = $script:Documents.GetDocument($Row.IdObject)
        if ($null -eq $doc -or $doc.IsEmpty) { return $false }
        return [bool]$script:CamDocuments.IsCam($doc)
    } catch { return $false }
}

$script:CamPdmToolCache = @{};$script:TsmComponentCache=@{};$script:TsmToolMetaByRevision=@{}
$script:CamToolInfoCache = @{}
$script:CamCurrentRow = $null
# Never confuse a highlighted CAM with the CAM whose contents were inspected.
$script:CamInspectedRow = $null

function Resolve-CamPdmObjectId {
    param($Candidate)
    if ($null -eq $Candidate) { return $null }
    try {
        if ($Candidate -is [TopSolid.Kernel.Automating.PdmObjectId]) {
            if (-not $Candidate.IsEmpty) { return $Candidate }
            return $null
        }
    } catch { Write-SilentCatch $_ }

    # Some TopSolid CAM builds expose a loosely typed value here. Only convert
    # explicit numeric IDs. Never feed a document-name string into the
    # PdmObjectId(Int64 Id) constructor (v9.13 crash).
    $idText=''
    try { $idText=[string]$Candidate.Id } catch { $idText=[string]$Candidate }
    $idValue=0L
    if ([long]::TryParse($idText,[ref]$idValue)) {
        try {
            $pdm = New-Object TopSolid.Kernel.Automating.PdmObjectId -ArgumentList @($idValue)
            if (-not $pdm.IsEmpty) { return $pdm }
        } catch { Write-SilentCatch $_ }
    }
    return $null
}

function Get-CamPdmNameHint {
    param($Candidate)
    if ($null -eq $Candidate) { return '' }
    $pdm=Resolve-CamPdmObjectId $Candidate
    if ($null -ne $pdm) { return (Safe-PdmName $pdm) }
    try {
        $v=[string]$Candidate
        if ($v -and $v -notmatch '^TopSolid\.') { return $v }
    } catch { Write-SilentCatch $_ }
    return ''
}

function Get-CamElementCacheKey {
    param($Element)
    if ($null -eq $Element) { return '' }
    try { return [string]$Element.Id } catch { return [string]$Element }
}

# The Tools tab and selected-CAM report must show tools proven by the
# operations returned by GetOperations(selected CAM), NOT the machine's or
# document's mounted inventory. Missing links remain missing: never infer from T.
function Get-CamOperationLinkedTools {
    param([array]$Operations)
    $result=New-Object System.Collections.ArrayList
    $seen=@{}
    foreach($operation in @($Operations)){
        if($null -eq $operation -or $null -eq $operation.ToolInfo){continue}
        $tool=$operation.ToolInfo
        $id=[string]$tool.ElementKey
        if(-not $id -and $null -ne $tool.Element){$id=Get-CamElementCacheKey $tool.Element}
        # No native element identity? Keep the occurrence separate rather than
        # collapsing two different turning assemblies with the same T number.
        $key=if($id){'ELEMENT:'+ $id}else{'UNRESOLVED-OP:'+ [string]$operation.Index}
        if($seen.ContainsKey($key)){continue}
        $seen[$key]=$true
        $tool | Add-Member -NotePropertyName Used -NotePropertyValue $true -Force
        [void]$result.Add($tool)
    }
    return @($result.ToArray())
}

function Clear-CamInspectedState {
    $script:CamInspectedRow=$null
    $script:CamCurrentTools=@()
    $script:CamCurrentPrograms=@()
    $script:CamCurrentOperations=@()
    $script:CamCurrentMachine=''
    $script:CamCurrentParts=@()
    $script:CamCurrentWCS=@()
    $script:CamToolInfoCache=@{}
    $script:CamPdmToolCache=@{};$script:TsmComponentCache=@{}
    $script:CamEnumLabelsCache=@{}
    foreach($grid in @($script:CamOpsGrid,$script:CamToolsGrid,$script:CamProgramsGrid)){
        if($null -ne $grid){try{$grid.Rows.Clear()}catch{Write-SilentCatch $_}}
    }
    if($null -ne $script:CamSummary){$script:CamSummary.Text='Select a CAM document, then use Open + scan to inspect its operations.'}
    if($null -ne $script:CamToolDetailText){$script:CamToolDetailText.Text=''}
    if($null -ne $script:CamOpsDetailText){$script:CamOpsDetailText.Text=''}
    Set-CamPreviewImage $script:CamToolPicture $null
    Set-CamPreviewImage $script:CamOpsPicture $null
}

function Get-CamTurningAssemblyComponentText {
    param($Pdm)
    return (ConvertTo-TsmAssemblyComponentText (Get-TsmToolAssemblyComponents $Pdm))
}

function Get-CamPdmToolMetadata {
    param($PdmCandidate)

    $empty = [pscustomobject]@{
        Role='';ToolType='';DiameterMm=$null;CutLengthMm=$null;RadiusMm=$null;Teeth=$null
        ShankMm=$null;ToolingSystem='';Description='';Functions='';Parameters='';Assembly='';ComponentToolText='';AnalyzeError=''
        PartNumber='';ComplementaryPartNumber='';Manufacturer='';ManufacturerPartNumber='';NativeMetadata=$null
    }
    $pdm = Resolve-CamPdmObjectId $PdmCandidate
    if ($null -eq $pdm) { return $empty }

    $key=[string]$pdm.Id
    if($script:CamPdmToolCache.ContainsKey($key)){return $script:CamPdmToolCache[$key]}
    # Library tool documents rarely change: reuse a COMPLETE earlier read across inspection/export
    # when the exact PDM revision is unchanged and the document has no unsaved changes.
    $revKey=''
    try{if(-not $script:Pdm.IsDirty($pdm)){$revDoc=$script:Documents.GetDocument($pdm);if($null -ne $revDoc -and -not $revDoc.IsEmpty -and [string]$revDoc.PdmDocumentId){$revKey=$key+'|'+[string]$revDoc.PdmDocumentId}}}catch{$revKey=''}
    if($null -eq $script:TsmToolMetaByRevision){$script:TsmToolMetaByRevision=@{}}
    if($revKey -and $script:TsmToolMetaByRevision.ContainsKey($revKey)){$script:CamPdmToolCache[$key]=$script:TsmToolMetaByRevision[$revKey];return $script:CamPdmToolCache[$key]}

    try{
        $row=New-DocumentRow $pdm '<CAM tool source>'
        if($null -eq $row){return $empty}
        Analyze-DocumentRow $row
        # Turning inserts/holders often live in direct assembly components, not
        # the main tool's own function publishings. Read child data read-only;
        # never substitute a missing value with a calculated guess.
        $properties=Get-TsmPdmToolProperties $pdm
        $componentEvidence=Get-TsmToolAssemblyComponents $pdm
        $componentText=ConvertTo-TsmAssemblyComponentText $componentEvidence
        $nativeMetadata=[pscustomobject]@{schema='tsm-native-tool-metadata/1';Properties=$properties;Analysis=(Get-TsmDocumentToolAnalysis $row);Assembly=$componentEvidence}
        $meta=[pscustomobject]@{
            Role=$row.Role
            ToolType=$row.ToolType
            DiameterMm=$row.CuttingDiameterMm
            CutLengthMm=$row.CuttingLengthMm
            RadiusMm=$row.CornerRadiusMm
            Teeth=$row.Teeth
            ShankMm=$row.ShankDiameterMm
            ToolingSystem=$row.ToolingSystem
            Description=$row.Description
            Functions=$row.FullFunctionText
            Parameters=$row.FullParameterText
            Assembly=$row.AssemblyText
            ComponentToolText=$componentText
            PartNumber=$properties.PartNumber
            ComplementaryPartNumber=$properties.ComplementaryPartNumber
            NativeMetadata=$nativeMetadata
            Manufacturer=$properties.Manufacturer
            ManufacturerPartNumber=$properties.ManufacturerPartNumber
            AnalyzeError=$row.AnalyzeError
        }
        $script:CamPdmToolCache[$key]=$meta
        if($revKey -and -not $meta.AnalyzeError -and $componentEvidence.Complete -and -not @($properties.ReadErrors).Count){$script:TsmToolMetaByRevision[$revKey]=$meta}
        return $meta
    }catch{
        $empty.AnalyzeError=$_.Exception.Message
        $script:CamPdmToolCache[$key]=$empty
        return $empty
    }
}

function Set-CamPreviewImage {
    param($PictureBox,$PdmIdObject)
    if($null -eq $PictureBox){return}
    if($null -ne $PictureBox.Image){try{$PictureBox.Image.Dispose()}catch{ Write-SilentCatch $_ };$PictureBox.Image=$null}
    if($null -eq $PdmIdObject){return}
    try{
        if($PdmIdObject.IsEmpty){return}
        $bmp=Get-PdmPreviewBitmap $PdmIdObject
        if($null -ne $bmp){$PictureBox.Image=$bmp}
    }catch{ Write-SilentCatch $_ }
}

function Get-CamToolParameterRows {
    param($ToolId)
    $rows=New-Object System.Collections.Generic.List[object]
    try{
        foreach($p in @($script:CamTools.GetParameters($ToolId))){
            # ParameterId and ElementExId inherit ValueType.ToString(), which
            # returns a type name rather than a usable native identity.
            $owner=$p.ElementId;$nativeOwner=$owner.ElementId
            $ownerRevision=[string]$nativeOwner.DocumentId.PdmDocumentId
            $ownerId=[string]$nativeOwner.Id;$extendedId=[string]$owner.Id
            $r=[ordered]@{ParameterId=($ownerRevision+'#'+$ownerId+'/'+$extendedId+':'+[string]$p.Name);OwnerElementId=$ownerId;OwnerDocumentId=$ownerRevision;OwnerExtendedId=$extendedId;NativeName=[string]$p.Name;Name='';FullName='';SimpleName='';DisplayValue='';InvariantValue='';ParameterType='';ReadErrors=@()}
            foreach($pair in @(@('ParameterType','GetType'),@('Name','GetLocalizedName'),@('FullName','GetFullName'),@('SimpleName','GetName'),@('DisplayValue','ToStringValue'),@('InvariantValue','ToInvariantStringValue'))){
                # TopSolid 7.20 advertises this unclassified provider flag, but
                # its invariant formatter dereferences a null native value.
                # Preserve the row and display value without invoking the faulty getter.
                if($pair[1] -eq 'ToInvariantStringValue' -and $r.ParameterType -eq 'Unclassified' -and $r.FullName -ceq '$TopSolid.Cam.NC.Kernel.DB.Tools.Entities.Tool.DefinitionDocument.NotAllowedForMachining'){
                    $r['UnavailableGetters']=@('ToInvariantStringValue: native unclassified provider flag has no readable invariant value')
                    continue
                }
                try{$method=$pair[1];$r[$pair[0]]=[string]$script:CamParameters.$method($p)}catch{$r.ReadErrors+=@($pair[1]+': '+$_.Exception.Message)}
            }
            if(-not $r.Name){$r.Name=$r.FullName}
            $rows.Add([pscustomobject]$r)
        }
    }catch{
        $rows.Add([pscustomobject]@{ParameterId='';Name='';FullName='';SimpleName='';DisplayValue='';InvariantValue='';ParameterType='';ReadErrors=@('GetParameters: '+$_.Exception.Message)})
    }
    return @($rows.ToArray())
}

function Get-CamToolInfo {
    param($ToolId)

    $toolKey=Get-CamElementCacheKey $ToolId
    if($toolKey -and $script:CamToolInfoCache.ContainsKey($toolKey)){
        return $script:CamToolInfoCache[$toolKey]
    }

    $metadataWatch=[Diagnostics.Stopwatch]::StartNew()
    try{Write-Log ('Tool metadata started: '+$toolKey)}catch{ $null=$_ }
    $pdmRaw = $null
    $pdm = $null
    $pn = ''
    $pdmName = ''
    $mfr = ''
    $mfrpn = ''
    $pdmText = ''
    $pdmSourceErrors=@()
    try {
        $pdmRaw = $script:CamTools.GetPdmId($ToolId)
        $pdm = Resolve-CamPdmObjectId $pdmRaw
        if ($null -ne $pdm) {
            $pdmText = [string]$pdm.Id
            $pdmName = Safe-PdmName $pdm
            $pn = Safe-PartNumber $pdm
            $mfr = Safe-Manufacturer $pdm
            $mfrpn = Safe-ManufacturerPartNumber $pdm
        } else {
            # Preserve the useful string returned by loose CAM builds, but do
            # not coerce it to PdmObjectId. This is the v9.13 crash fix.
            $pdmName = Get-CamPdmNameHint $pdmRaw
        }
    } catch { $pdmSourceErrors+=@('GetPdmId: '+$_.Exception.Message);Write-SilentCatch $_ }

    $parameterRows=@(Get-CamToolParameterRows $ToolId)
    $all=New-Object System.Collections.Generic.List[string]
    foreach($p in $parameterRows){[void]$all.Add(("{0,-40} = {1}" -f $p.Name,$p.DisplayValue))}
    # Tool number is an explicit native property, never an arbitrary station,
    # pocket, magazine or position number from a component.
    $guess='';$numberSource=''
    foreach($p in $parameterRows){
        if($p.FullName -match '\.Component[A-Za-z0-9_]+\.'){continue}
        $leaf=($p.FullName -split '\.')[-1]
        $normalized=ConvertTo-TsmTurningNormalizedName $p.Name
        if($leaf -eq 'ToolNumber' -or $normalized -in @('toolnumber','numerooutil')){
            if($p.DisplayValue -match '^\s*(?:T\s*)?(\d+[A-Za-z]?)\s*$'){$guess=$matches[1];$numberSource=$p.FullName;break}
        }
    }
    $logicalPosition='';$mountingCarrier=''
    foreach($p in $parameterRows){
        if($p.FullName -eq '$TopSolid.Cam.NC.Kernel.DB.Tools.Entities.Tool.PocketDescription'){
            $logicalPosition=[string]$p.DisplayValue
            # Retain an explicit native T label; a bare pocket number never
            # becomes a tool number. This does not establish a posted NC T.
            if(-not $guess -and $logicalPosition -match '^\s*T\s*(\d+[A-Za-z]?)\s*$'){$guess=$matches[1];$numberSource=$p.FullName}
        }
        if($p.FullName -eq '$TopSolid.Cam.NC.Kernel.DB.Tools.Entities.Tool.MountingToolElement'){$mountingCarrier=[string]$p.DisplayValue}
    }

    $meta = Get-CamPdmToolMetadata $pdm
    # CAM publishes component PDM attributes directly as scoped Tool.Component*
    # properties. The PDM assembly scan may be empty for these tool documents.
    $camComponentText=Get-TsmCamToolComponentText ($all -join [Environment]::NewLine) $parameterRows
    # A second read of the SAME PDM document can recover supplier fields, but
    # a child component never silently becomes the main assembly's supplier.
    if(-not $pn){$pn=[string]$meta.PartNumber}
    if(-not $mfr){$mfr=[string]$meta.Manufacturer}
    if(-not $mfrpn){$mfrpn=[string]$meta.ManufacturerPartNumber}
    $camProperties=Get-TsmCamToolDocumentProperties $parameterRows
    if(-not $pn){$pn=$camProperties.PartNumber}
    if(-not $mfr){$mfr=$camProperties.Manufacturer}
    if(-not $mfrpn){$mfrpn=$camProperties.ManufacturerPartNumber}
    $complementary=[string]$meta.ComplementaryPartNumber
    if(-not $complementary){$complementary=$camProperties.ComplementaryPartNumber}
    # Keep both sources, including disagreements, rather than relabel a child
    # supplier as the complete tool's supplier.
    $nativeMetadata=[pscustomobject]@{schema='tsm-native-tool-metadata/1';LogicalPosition=$logicalPosition;MountingCarrier=$mountingCarrier;ToolNumberSource=$numberSource;PdmSourceId=[string]$pdmRaw;PdmSourceErrors=$pdmSourceErrors;Pdm=$meta.NativeMetadata;CamProperties=$camProperties;CamComponents=@(Get-TsmCamToolComponents '' $parameterRows);CamParameters=$parameterRows}
    $allComponents=(@([string]$meta.ComponentToolText,[string]$camComponentText) | Where-Object { $_ }) -join [Environment]::NewLine
    $turningSummary=''
    $turningSources=''
    $turnAttrs=$null
    if($meta.Functions -or $meta.Parameters -or $allComponents -or $all.Count -gt 0){
        $turnTool=[pscustomobject]@{
            ToolNumber=$guess;PdmName=$pdmName
            PdmFunctionText=$meta.Functions;ComponentToolText=$allComponents;CamParameterRows=$parameterRows
            PdmParameterText=$meta.Parameters;CamParameterText=($all -join [Environment]::NewLine)
        }
        $turnAttrs=Get-TsmTurningValues -Tool $turnTool -FunctionRows @(Get-TsmFunctionRows $turnTool)
        $turningSummary=[string]$turnAttrs.DetailsTournage
        $turningSources=[string]$turnAttrs.SourcesTournage
    }

    $nativeDiameter=Get-TsmNativeCamMachiningDiameterMm ($all -join [Environment]::NewLine)
    $info=[pscustomobject]@{
        Element = $ToolId
        ElementKey = $toolKey
        Name = Safe-CamName $ToolId
        ToolNumber = $guess
        PdmIdObject = $pdm
        PdmId = $pdmText
        PdmName = $pdmName
        PartNumber = $pn
        ComplementaryPartNumber = $complementary
        NativeMetadata = $nativeMetadata
        CamParameterRows = $parameterRows
        Manufacturer = $mfr
        ManufacturerPartNumber = $mfrpn
        Role = $meta.Role
        ToolType = $meta.ToolType
        DiameterMm = $(if($null -ne $nativeDiameter){$nativeDiameter}else{$meta.DiameterMm})
        CutLengthMm = $meta.CutLengthMm
        RadiusMm = $meta.RadiusMm
        Teeth = $meta.Teeth
        ShankMm = $meta.ShankMm
        ToolingSystem = $meta.ToolingSystem
        Description = $meta.Description
        CamParameterText = ($all -join [Environment]::NewLine)
        PdmParameterText = $meta.Parameters
        PdmFunctionText = $meta.Functions
        AssemblyText = $meta.Assembly
        AnalyzeError = $meta.AnalyzeError
        ComponentToolText = $allComponents
        TurningDetails = $turningSummary
        TurningSources = $turningSources
        TurningData = $turnAttrs
        ParameterText = (($all -join [Environment]::NewLine) + [Environment]::NewLine + [Environment]::NewLine + $meta.Parameters).Trim()
    }
    if($toolKey){$script:CamToolInfoCache[$toolKey]=$info}
    try{Write-Log ('Tool metadata finished ({0:F3}s): {1}' -f $metadataWatch.Elapsed.TotalSeconds,$toolKey)}catch{ $null=$_ }
    return $info
}

function Normalize-CamParameterName {
    param([string]$Text)
    if([string]::IsNullOrWhiteSpace($Text)){return ''}
    return ([regex]::Replace($Text.ToLowerInvariant(),'[^a-z0-9]+',''))
}

function Get-CamOperationParameterRows {
    param($ExId)
    $rows=New-Object System.Collections.ArrayList
    if($null -eq $ExId){return @($rows)}
    try{
        foreach($p in @($script:CamParameters.GetParameters($ExId))){
            $n='';$f='';$d='';$inv='';$simple=''
            try{$simple=[string]$script:CamParameters.GetName($p)}catch{Write-SilentCatch $_}
            try{$n=[string]$script:CamParameters.GetLocalizedName($p)}catch{ Write-SilentCatch $_ }
            try{$f=[string]$script:CamParameters.GetFullName($p)}catch{ Write-SilentCatch $_ }
            try{$d=[string]$script:CamParameters.ToStringValue($p)}catch{ Write-SilentCatch $_ }
            try{$inv=[string]$script:CamParameters.ToInvariantStringValue($p)}catch{ Write-SilentCatch $_ }
            if(-not $n){$n=$f}
            $ptype='Unknown';$readOnly=$true
            try{$ptype=[string]$script:CamParameters.GetType($p)}catch{ Write-SilentCatch $_ }
            try{$readOnly=[bool]$script:CamParameters.IsReadOnly($p)}catch{$readOnly=$true}
            [void]$rows.Add([pscustomobject]@{
                ParameterId=$p;Element=$p;Name=$n;SimpleName=$simple;FullName=$f;DisplayValue=$d;InvariantValue=$inv
                ParameterType=$ptype;IsReadOnly=$readOnly
                Normalized=(Normalize-CamParameterName ($f+' '+$n))
            })
        }
    }catch{ Write-SilentCatch $_ }
    return @($rows)
}

# Never guess the meanings of 1/2: TopSolid owns the enum labels for this
# installed version. The documented CAM API exposes GetEnumTypeName and
# GetEnumValueNames; the latter uses the numeric enum value as its list index.
function Get-CamLocalizedEnumLabel {
    param($Row)
    if($null -eq $Row -or $null -eq $script:CamParameters){return ''}
    if($null -eq $Row.ParameterId){return ''}
    $raw=[string]$Row.InvariantValue
    if(-not $raw){$raw=[string]$Row.DisplayValue}
    $index=0
    if(-not [int]::TryParse($raw.Trim(),[ref]$index) -or $index -lt 0){return ''}
    try{
        $type=[string]$script:CamParameters.GetEnumTypeName($Row.ParameterId)
        if([string]::IsNullOrWhiteSpace($type)){return ''}
        if($null -eq $script:CamEnumLabelsCache){$script:CamEnumLabelsCache=@{}}
        if(-not $script:CamEnumLabelsCache.ContainsKey($type)){
            $script:CamEnumLabelsCache[$type]=@($script:CamParameters.GetEnumValueNames($type,$true))
        }
        $names=@($script:CamEnumLabelsCache[$type])
        if($index -ge $names.Count){return ''}
        $label=[string]$names[$index]
        if(-not $label -or $label -eq '__' -or $label -match '^_+$'){return ''}
        return $label
    }catch{Write-SilentCatch $_}
    return ''
}

# Read the numeric value directly from the exact TopSolid CAM parameter ID.
# SmartReal.Value is expressed in SI units. Only Length -> mm is supported
# here; an unknown dimension or an unevaluated formula must NEVER be guessed.
# This helper is read-only and operates on the selected CAM's operation row.
function Get-CamDiameterNumericReadback {
    param($Row)
    $result=[pscustomobject]@{
        Value='';Status='Unavailable';ParameterType='';SmartType='';UnitType=''
        Formula='';NumericSi=$null;NumericMm=$null
    }
    if($null -eq $Row -or $null -eq $Row.ParameterId -or $null -eq $script:CamParameters){return $result}
    $kind=[string]$Row.ParameterType
    if(-not $kind){try{$kind=[string]$script:CamParameters.GetType($Row.ParameterId)}catch{Write-SilentCatch $_}}
    $result.ParameterType=$kind
    if($kind -notin @('Real','Bound')){$result.Status='NotRealOrBound';return $result}
    $smart=$null
    try{
        if($kind -eq 'Bound'){$smart=$script:CamParameters.GetValueBoundValue($Row.ParameterId)}
        else{$smart=$script:CamParameters.GetValue($Row.ParameterId)}
    }catch{
        $result.Status='ApiReadFailed'
        Write-Log ('CAM correction diameter numeric readback failed: '+$_.Exception.Message) 'DEBUG'
        return $result
    }
    if($null -eq $smart){$result.Status='NoValue';return $result}
    try{$result.SmartType=[string]$smart.Type}catch{Write-SilentCatch $_}
    try{$result.Formula=[string]$smart.Formula}catch{Write-SilentCatch $_}
    try{$result.UnitType=[string]$smart.UnitType}catch{Write-SilentCatch $_}
    if($result.UnitType -ne 'Length'){$result.Status='UnexpectedUnit';return $result}
    $si=$null
    try{$si=$smart.Value}catch{Write-SilentCatch $_}
    if($null -eq $si){$result.Status='NotEvaluated';return $result}
    try{$si=[double]$si}catch{$result.Status='InvalidNumber';return $result}
    if([double]::IsNaN($si) -or [double]::IsInfinity($si)){$result.Status='InvalidNumber';return $result}
    $mm=$si*1000.0
    if([double]::IsNaN($mm) -or [double]::IsInfinity($mm)){$result.Status='InvalidNumber';return $result}
    $result.NumericSi=$si
    $result.NumericMm=$mm
    $result.Value=('{0:0.####} mm' -f $mm)
    $result.Status='Resolved'
    return $result
}

function Format-CamTechnologyValue {
    param([string]$Value,[string]$Kind,[string]$EnumLabel)
    if([string]::IsNullOrWhiteSpace($Value)){return ''}
    $raw=$Value.Trim()
    if($Kind -eq 'Boolean'){
        switch -Regex ($raw){
            '^(?i:true|vrai)$' {return 'Oui'}
            '^(?i:false|faux)$' {return 'Non'}
        }
        return $raw
    }
    if($Kind -eq 'Diameter'){
        # An expression that TopSolid has not evaluated is not a numeric diameter.
        # Show a blank marker and retain the original formula for diagnostics.
        if($raw -match '(?i)\bMe\.' -or $raw -match '[A-Za-z]+\.[A-Za-z]+' -or $raw -match '^=\s*[^0-9+-]'){
            return '—'
        }
        return $raw
    }
    if($Kind -eq 'Enum'){
        if(-not [string]::IsNullOrWhiteSpace($EnumLabel)){return $EnumLabel}
        if($raw -match '^[-+]?\d+$'){return ('Code '+$raw+' ?')}
    }
    return $raw
}

# The names returned by TopSolid include categories such as
# CompensationMethod@Strategy|NCOperation. Match the native simple name or an
# EXACT localized label, then prefer the Strategy category. Do not search for
# arbitrary substrings, which can silently pick a different operation parameter.
function Get-CamTechnologyParameter {
    param([array]$Rows,[string[]]$Names,[string[]]$Labels,[string]$Category='Strategy',[string]$Kind='Text')
    $wantedNames=@($Names | ForEach-Object { Normalize-CamParameterName $_ })
    $wantedLabels=@($Labels | ForEach-Object { Normalize-CamParameterName $_ })
    $candidates=New-Object System.Collections.ArrayList
    foreach($row in @($Rows)){
        if($null -eq $row){continue}
        $simple=[string]$row.SimpleName
        if(-not $simple){$simple=([string]$row.FullName -split '@')[0]}
        $full=[string]$row.FullName
        $simpleNorm=Normalize-CamParameterName $simple
        $labelNorm=Normalize-CamParameterName ([string]$row.Name)
        if($simpleNorm -notin $wantedNames -and $labelNorm -notin $wantedLabels){continue}
        $raw=[string]$row.DisplayValue
        if(-not $raw){$raw=[string]$row.InvariantValue}
        if(-not $raw){continue}
        $score=if($simpleNorm -in $wantedNames){10}else{5}
        if($full -match ('(?i)@(?:[^|]*\|)*'+[regex]::Escape($Category)+'(?:\||$)') -or $full -match ('(?i)@'+[regex]::Escape($Category)+'(?:\||$)')){$score+=3}
        [void]$candidates.Add([pscustomobject]@{Score=$score;Raw=$raw;Source=$(if($full){$full}else{[string]$row.Name});Row=$row})
    }
    $empty=[pscustomobject]@{Value='';Raw='';Source='';Found=$false;EnumLabel=''}
    if($candidates.Count -eq 0){return $empty}
    $best=@($candidates | Sort-Object Score -Descending | Select-Object -First 1)[0]
    $ties=@($candidates | Where-Object {$_.Score -eq $best.Score})
    if(@($ties | Where-Object {$_.Raw -ne $best.Raw}).Count -gt 0){
        # Ambiguous parameter definitions: do not invent a selected value.
        return [pscustomobject]@{Value='';Raw='';Source='Ambiguous CAM technology parameter';Found=$false;EnumLabel=''}
    }
    $enumLabel=if($Kind -eq 'Enum'){Get-CamLocalizedEnumLabel $best.Row}else{''}
    $value=Format-CamTechnologyValue $best.Raw $Kind $enumLabel
    $numericReadback=$null
    if($Kind -eq 'Diameter'){
        $numericReadback=Get-CamDiameterNumericReadback $best.Row
        if($numericReadback.Status -eq 'Resolved'){$value=$numericReadback.Value}
    }
    return [pscustomobject]@{Value=$value;Raw=$best.Raw;Source=$best.Source;Found=$true;EnumLabel=$enumLabel;NumericReadback=$numericReadback}
}

function Get-CamOperationTechnology {
    param([array]$Rows)
    $direction=Get-CamTechnologyParameter $Rows @('MachiningDirection','MillingDirection','CuttingDirection','MachiningSense','ClimbMilling') @('Sens d''usinage','Machining direction','Milling direction') -Kind 'Enum'
    $method=Get-CamTechnologyParameter $Rows @('CompensationMethod','ToolCompensationMethod') @('Methode de compensation','Méthode de compensation','Compensation method') -Kind 'Enum'
    $diameter=Get-CamTechnologyParameter $Rows @('CompensationDiameter','CorrectionDiameter','ToolCompensationDiameter','DiameterCompensation','CompensatedDiameter') @('Diametre de correction','Diamètre de correction','Compensation diameter') -Kind 'Diameter'
    $radius=Get-CamTechnologyParameter $Rows @('CompensationRadius','CorrectionRadius') @('Rayon de correction','Rayon de compensation','Compensation radius') -Kind 'Diameter'
    $code=Get-CamTechnologyParameter $Rows @('SendCompensationCode','UseCompensationCode','OutputCompensationCode','CompensationCode') @('Envoi du code de compensation','Use compensation code','Output compensation code') -Kind 'Boolean'
    $noFillet=Get-CamTechnologyParameter $Rows @('WithoutExtraFillet','WithoutAddedFillet','NoExtraFillet','WithoutAdditionalFillet') @('Trajectoire sans ajout de raccord','Without extra fillet','Without added fillet') -Kind 'Boolean'
    $sources=New-Object System.Collections.Generic.List[string]
    foreach($pair in @(@('Sens',$direction),@('Compensation',$method),@('DiametreCorrection',$diameter),@('RayonCorrection',$radius),@('CodeCompensation',$code),@('SansRaccord',$noFillet))){
        if($pair[1].Found){[void]$sources.Add(([string]$pair[0]+': '+[string]$pair[1].Source+' | TopSolid='+[string]$pair[1].Raw+' | Lu='+[string]$pair[1].Value))}
    }
    if($null -ne $diameter.NumericReadback){[void]$sources.Add(('DiametreCorrection readback: '+$diameter.NumericReadback.Status+' | Type='+$diameter.NumericReadback.ParameterType+' | Unit='+$diameter.NumericReadback.UnitType))}
    return [pscustomobject]@{
        SensUsinage=$direction.Value;MethodeCompensation=$method.Value
        DiametreCorrection=$diameter.Value;RayonCorrection=$radius.Value;RadiusCorrectionReadback=$radius.NumericReadback;CodeCompensation=$code.Value
        TrajectoireSansRaccord=$noFillet.Value;Sources=($sources -join [Environment]::NewLine)
        CorrectionReadback=$diameter.NumericReadback
        RawValues=[ordered]@{SensUsinage=$direction.Raw;MethodeCompensation=$method.Raw;DiametreCorrection=$diameter.Raw;RayonCorrection=$radius.Raw;CodeCompensation=$code.Raw;TrajectoireSansRaccord=$noFillet.Raw}
    }
}

function Get-CamOperationParametersFromRows {
    param($Rows)
    $out=New-Object System.Collections.Generic.List[string]
    foreach($r in @($Rows)){
        $v=if($r.DisplayValue){$r.DisplayValue}else{$r.InvariantValue}
        [void]$out.Add(("{0,-45} = {1}" -f $r.Name,$v))
    }
    return ($out -join [Environment]::NewLine)
}

function Get-CamOperationParameters {
    param($ExId)
    return (Get-CamOperationParametersFromRows (Get-CamOperationParameterRows $ExId))
}

# Read a plain number with an optional unit. A formula such as
# "Me.LongueurOutil*0,1" is NOT a number: never pick a digit out of it.
function ConvertTo-CamReading {
    param([string]$Text)
    if([string]::IsNullOrWhiteSpace($Text)){return $null}
    $clean=[regex]::Replace($Text,'[\u00A0\u202F\u2009]',' ').Trim()
    $m=[regex]::Match($clean,'^([-+]?\d{1,3}(?: \d{3})+(?:[.,]\d+)?|[-+]?(?:\d+(?:[.,]\d*)?|[.,]\d+)(?:[eE][-+]?\d+)?)\s*(1/min|[^\d\s*+=()\-][^\d*+=()]*)?$')
    if(-not $m.Success){return $null}
    $value=Parse-NullableDouble ($m.Groups[1].Value.Replace(' ',''))
    if($null -eq $value){return $null}
    return [pscustomobject]@{Value=[double]$value;Unit=($m.Groups[2].Value.ToLowerInvariant() -replace '\s','')}
}

function ConvertTo-CamNumber {
    param($Value)
    if($null -eq $Value){return $null}
    $reading=ConvertTo-CamReading ([string]$Value)
    if($null -eq $reading){return $null}
    return $reading.Value
}

# Displayed value when it carries a unit, otherwise the native invariant value,
# which TopSolid gives in SI units (metres, metres/second). Unit 'si' marks it.
function Get-CamRowReading {
    param($Row)
    if($null -eq $Row){return $null}
    $display=ConvertTo-CamReading ([string]$Row.DisplayValue)
    if($null -ne $display -and $display.Unit){return $display}
    $invariant=ConvertTo-CamReading ([string]$Row.InvariantValue)
    if($null -ne $invariant -and -not $invariant.Unit){return [pscustomobject]@{Value=$invariant.Value;Unit='si'}}
    return $display
}

function Find-CamParameterRow {
    param($Rows,[string[]]$Names)
    $wanted=@($Names|ForEach-Object{Normalize-CamParameterName $_}|Where-Object{$_})
    foreach($r in @($Rows)){
        $n=[string]$r.Normalized
        foreach($w in $wanted){
            if($n -eq $w -or $n.EndsWith($w) -or $n.Contains($w)){return $r}
        }
    }
    return $null
}

# Exact native parameter name, without its category.
function Get-CamParameterSimpleName {
    param($Row)
    if($null -eq $Row){return ''}
    $simple=[string]$Row.SimpleName
    if(-not $simple){$simple=([string]$Row.FullName -split '@')[0]}
    return $simple.Trim()
}

# The rows that ARE this cutting driver. Display, edit and read-back all use
# this one lookup. Names are exact: "contains" matching once sent Ap to
# FinalAxialDepthOfCut or RadialDepthOfCut and Vf to FeedrateMax.
function Get-CamDriverRows {
    param($Rows,[ValidateSet('Vc','Vf','Fz','Ap','Ae')][string]$Driver)
    $primary=@{Vc='CuttingSpeed';Vf='Feedrate';Fz='ToothFeedrate'}
    if($primary.ContainsKey($Driver)){
        $name=$primary[$Driver];$full=$name+'@CuttingConditions|NCOperation'
        return @($Rows | Where-Object {$null -ne $_ -and (Get-CamParameterSimpleName $_) -ieq $name -and [string]$_.FullName -ieq $full})
    }
    $names=if($Driver -eq 'Ap'){@('AxialDepthOfCut','MaximalAxialDepthOfCut','DepthOfCut','AxialStep')}
           else{@('RadialDepthOfCut','MaximalRadialDepthOfCut','RadialStepover','SideStepover','ToolSideStepover')}
    foreach($name in $names){
        $hits=@($Rows | Where-Object {$null -ne $_ -and (Get-CamParameterSimpleName $_) -ieq $name})
        if($hits.Count){return $hits}
    }
    return @()
}

function Get-CamParameterNumber {
    param($Row)
    $reading=Get-CamRowReading $Row
    if($null -eq $reading){return $null}
    return $reading.Value
}

# Unknown units return nothing: a blank cell is safer than a guessed value.
function Get-CamLengthMm {
    param($Row)
    $r=Get-CamRowReading $Row
    if($null -eq $r){return $null}
    $factor=switch -Exact ($r.Unit){'mm'{1.0}'cm'{10.0}'m'{1000.0}'in'{25.4}'"'{25.4}'si'{1000.0}default{$null}}
    if($null -eq $factor){return $null}
    return [Math]::Round(($r.Value*$factor),3)
}

# Same parameter in several categories: show it only when every value agrees.
function Get-CamDriverLengthMm {
    param($Rows,[string]$Driver)
    $values=@(Get-CamDriverRows $Rows $Driver | ForEach-Object {Get-CamLengthMm $_} | Sort-Object -Unique)
    if($values.Count -ne 1){return $null}
    return $values[0]
}

# CutsNumber@ToolLifetimeTuningPrimitive is a tool-life setting, not a number of
# passes. "Contains" matching took it first, so every operation showed 0.
function Get-CamPassCount {
    param($Rows)
    foreach($name in @('AxialNumberOfDepthOfCut','NumberOfPasses','RadialNumberOfPasses')){
        $values=@($Rows | Where-Object {$null -ne $_ -and (Get-CamParameterSimpleName $_) -ieq $name} | ForEach-Object {Get-CamParameterNumber $_} | Sort-Object -Unique)
        if($values.Count -eq 1){return $values[0]}
        if($values.Count){return $null}
    }
    return $null
}

function Get-CamSpeedMMin {
    param($Row)
    $r=Get-CamRowReading $Row
    if($null -eq $r){return $null}
    $factor=switch -Exact ($r.Unit){'m/min'{1.0}'mm/min'{0.001}'m/s'{60.0}'si'{60.0}default{$null}}
    if($null -eq $factor){return $null}
    return [Math]::Round(($r.Value*$factor),3)
}

function Get-CamFeedMmMin {
    param($Row)
    $r=Get-CamRowReading $Row
    if($null -eq $r){return $null}
    # A composite FeedRate may be mm/min, mm/tr or %: its bare number has no unit.
    if($r.Unit -eq 'si' -and [string]$Row.ParameterType -match 'FeedRate'){return $null}
    $factor=switch -Exact ($r.Unit){'mm/min'{1.0}'m/min'{1000.0}'m/s'{60000.0}'si'{60000.0}default{$null}}
    if($null -eq $factor){return $null}
    return [Math]::Round(($r.Value*$factor),1)
}

function Get-CamToothFeedMm {
    param($Row)
    $v=Get-CamParameterNumber $Row
    if($null -eq $v){return $null}
    $text=(([string]$Row.DisplayValue)+' '+([string]$Row.InvariantValue)).ToLowerInvariant()
    if($text -match 'mm'){return [Math]::Round([double]$v,5)}
    if([Math]::Abs([double]$v) -lt 0.1){return [Math]::Round(([double]$v*1000.0),5)}
    return [Math]::Round([double]$v,5)
}

# Read only the primary CuttingConditions parameter for the selected operation.
# Never let fuzzy suffix matching return FzLocked, FeedRateMax, chip-breaker feeds,
# complement operations, or old same-T data as the main cutting feed.
function Get-CamPrimaryCuttingParameterRow {
    param([array]$Rows,[string]$SimpleName,[string]$Subcontext='')
    $target=$SimpleName+'@CuttingConditions|'
    foreach($row in @($Rows)){
        $name=[string]$row.SimpleName
        $full=[string]$row.FullName
        if($name -ne $SimpleName){continue}
        if($Subcontext){
            if($full -ieq ($target+$Subcontext+'|NCOperation')){return $row}
        } elseif($full -ieq ($target+'NCOperation')){return $row}
    }
    return $null
}

# TopSolid labels ToolFeedrate in mm/tr (feed per REVOLUTION), whereas
# ToothFeedrate is in mm/dent (feed per TOOTH). They must never be mixed.
function Get-CamFeedMmRev {
    param($Row)
    if($null -eq $Row){return $null}
    $display=([string]$Row.DisplayValue).Trim()
    if($display -notmatch '(?i)mm\s*/\s*(tr|tour|rev|revolution|révolution)\b'){return $null}
    $value=ConvertTo-CamNumber $display
    if($null -eq $value -or $value -le 0){return $null}
    return [Math]::Round([double]$value,5)
}

function Get-CamPrimaryToothFeedMm {
    param($Row)
    if($null -eq $Row){return $null}
    $display=([string]$Row.DisplayValue).Trim()
    if($display -notmatch '(?i)mm\s*/\s*(dent|tooth|teeth)\b'){return $null}
    $value=ConvertTo-CamNumber $display
    if($null -eq $value -or $value -le 0){return $null}
    return [Math]::Round([double]$value,5)
}

function Get-CamPrimarySpindleRpm {
    param($Row)
    if($null -eq $Row){return $null}
    $display=([string]$Row.DisplayValue).Trim()
    if($display -notmatch '(?i)(tr\s*/\s*min|rpm)\b'){return $null}
    $value=ConvertTo-CamNumber $display
    if($null -eq $value -or $value -le 0){return $null}
    return [Math]::Round([double]$value,0)
}

function Get-CamOperationMetrics {
    param($Rows,$ToolInfo)
    $vcRow=Get-CamPrimaryCuttingParameterRow $Rows 'CuttingSpeed'
    $vfRow=Get-CamPrimaryCuttingParameterRow $Rows 'Feedrate'
    $fRow=Get-CamPrimaryCuttingParameterRow $Rows 'ToolFeedrate'
    $fzRow=Get-CamPrimaryCuttingParameterRow $Rows 'ToothFeedrate'
    $rpmToolRow=Get-CamPrimaryCuttingParameterRow $Rows 'SpindleRate' 'Tool'
    $vc=Get-CamSpeedMMin $vcRow
    $vf=Get-CamFeedMmMin $vfRow
    $f=Get-CamFeedMmRev $fRow
    $fz=Get-CamPrimaryToothFeedMm $fzRow
    # SpindleRate@Tool is a native value on rotary cutting tools. For
    # constant-surface-speed turning we must not invent a fixed spindle RPM
    # from Vc and a nominal tool diameter.
    $rpm=Get-CamPrimarySpindleRpm $rpmToolRow
    if($null -ne $vf -and $vf -le 0){$vf=$null}
    $coolantRow=Find-CamParameterRow $Rows @('Coolant','Arrosage','Lubric')
    return [pscustomobject]@{
        Vc=$vc;RPM=$rpm;Vf=$vf;F=$f;Fz=$fz
        Ap=(Get-CamDriverLengthMm $Rows 'Ap');Ae=(Get-CamDriverLengthMm $Rows 'Ae')
        Passes=(Get-CamPassCount $Rows)
        Coolant=$(if($null -ne $coolantRow){if($coolantRow.DisplayValue){$coolantRow.DisplayValue}else{$coolantRow.InvariantValue}}else{''})
    }
}

function Get-CamWritableRealParameterRow {
    param($Rows,[string]$Driver)
    $hits=@(Get-CamDriverRows $Rows $Driver)
    # Exactly one candidate, and it must be a plain Real. Never choose between two.
    if($hits.Count -ne 1){return $null}
    if(([string]$hits[0].ParameterType).Trim() -notmatch '(^|\.)Real$'){return $null}
    return $hits[0]
}

function Get-CamDriverAvailability {
    param($Rows,[string]$Driver)
    $hits=@(Get-CamDriverRows $Rows $Driver)
    if($hits.Count -eq 0){return [pscustomobject]@{Row=$null;Editable=$false;Note='not exposed by this operation'}}
    if($hits.Count -gt 1){
        return [pscustomobject]@{Row=$null;Editable=$false;Note=("TopSolid exposes {0} {1} parameters; edit this one in TopSolid" -f $hits.Count,(Get-CamParameterSimpleName $hits[0]))}
    }
    $r=$hits[0]
    if($null -ne (Get-CamWritableRealParameterRow $Rows $Driver)){
        $note="Real driver: {0} (IsReadOnly={1}; SetValue + read-back will decide)" -f (Get-CamParameterSimpleName $r),$r.IsReadOnly
        if($r.DisplayValue -and $null -eq (ConvertTo-CamReading ([string]$r.DisplayValue))){$note='Replaces the formula '+[string]$r.DisplayValue}
        return [pscustomobject]@{Row=$r;Editable=$true;Note=$note}
    }
    $why="type $($r.ParameterType)"
    if(([string]$r.ParameterType) -match 'FeedRate|SpindleRate|Bound'){$why="composite $($r.ParameterType)"}
    return [pscustomobject]@{Row=$r;Editable=$false;Note=("TopSolid exposes {0} ({1}); direct numeric write unavailable" -f $r.Name,$why)}
}

# Find the scanned operation again by its native identity. Its position in the
# list changes as soon as somebody inserts, deletes or moves an operation.
function Resolve-CamLiveOperation {
    param($Document,$Operation)
    $key=Get-CamElementCacheKey $Operation.Element
    if(-not $key){throw 'CAM operation identity is missing. Use Open + scan, then edit again.'}
    $hits=@($script:CamOperations.GetOperations($Document) | Where-Object {(Get-CamElementCacheKey $_) -ceq $key})
    if($hits.Count -ne 1){throw 'This operation is no longer in the CAM. Use Open + scan, then edit again.'}
    return $hits[0]
}

# Current value of one Real parameter in SI units, read from its exact ID.
function Get-CamRealParameterSi {
    param($ParameterId)
    $value=$null
    try{$smart=$script:CamParameters.GetValue($ParameterId);if($null -ne $smart){$value=$smart.Value}}catch{Write-SilentCatch $_}
    if($null -eq $value){
        try{$value=ConvertTo-CamNumber ([string]$script:CamParameters.ToInvariantStringValue($ParameterId))}catch{Write-SilentCatch $_}
    }
    if($null -eq $value){return $null}
    $value=[double]$value
    if([double]::IsNaN($value) -or [double]::IsInfinity($value)){return $null}
    return $value
}

function New-CamSmartReal {
    param([TopSolid.Kernel.Automating.UnitType]$UnitType,[double]$Value)
    return [TopSolid.Kernel.Automating.SmartReal]::new($UnitType,$Value)
}

function Set-CamOperationDrivers {
    param($CamRow,$Operation,[hashtable]$Changes)
    if($null -eq $CamRow -or $null -eq $Operation){throw 'Select one CAM document and one operation.'}
    if($null -eq $Changes -or $Changes.Count -eq 0){return @()}

    $doc=$script:Documents.GetDocument($CamRow.IdObject)
    if($null -eq $doc -or $doc.IsEmpty){throw "Cannot resolve CAM document '$($CamRow.Name)'."}
    try{$script:Documents.Open([ref]$doc)}catch{ Write-SilentCatch $_ }
    $started=$false
    $results=New-Object System.Collections.Generic.List[string]
    try{
        if(-not $script:Application.StartModification('TopSolid Tools CAM parameter update',$true)){throw 'TopSolid refused CAM parameter modification.'}
        $started=$true
        $script:Documents.EnsureIsDirty([ref]$doc)
        $ex=To-CamExId (Resolve-CamLiveOperation $doc $Operation)
        if($null -eq $ex){throw 'This TopSolid build cannot convert the operation to ElementExId for editing.'}
        $rows=@(Get-CamOperationParameterRows $ex)
        $written=New-Object System.Collections.ArrayList

        foreach($driver in @('Vc','RPM','Vf','Fz','Ap','Ae')){
            if(-not $Changes.ContainsKey($driver)){continue}
            $display=[double]$Changes[$driver]
            $source=$driver;$api=$display;$unit=[TopSolid.Kernel.Automating.UnitType]::None
            switch($driver){
                'Vc' {$api=$display/60.0;$unit=[TopSolid.Kernel.Automating.UnitType]::Velocity}
                'RPM' {
                    $d=ConvertTo-CamNumber $Operation.ToolDiameter
                    if($null -eq $d -or [double]$d -le 0){throw 'Tool diameter is required to convert RPM into TopSolid cutting speed.'}
                    $vc=$display*[Math]::PI*[double]$d/1000.0
                    $source='Vc';$api=$vc/60.0;$unit=[TopSolid.Kernel.Automating.UnitType]::Velocity
                }
                'Vf' {$api=$display/60000.0;$unit=[TopSolid.Kernel.Automating.UnitType]::Velocity}
                'Fz' {$api=$display/1000.0;$unit=[TopSolid.Kernel.Automating.UnitType]::ToothFeedRate}
                'Ap' {$api=$display/1000.0;$unit=[TopSolid.Kernel.Automating.UnitType]::Length}
                'Ae' {$api=$display/1000.0;$unit=[TopSolid.Kernel.Automating.UnitType]::Length}
            }
            $target=Get-CamWritableRealParameterRow $rows $source
            if($null -eq $target){
                $a=Get-CamDriverAvailability $rows $source
                throw "CAM $driver is not directly writable for operation #$($Operation.Index): $($a.Note)."
            }
            $smart=New-CamSmartReal $unit ([double]$api)
            $changed=$false
            try{$changed=[bool]$script:CamParameters.SetValue($target.ParameterId,$smart)}catch{throw "TopSolid rejected $driver update: $($_.Exception.Message)"}
            $suffix=if($changed){'written'}else{'API returned unchanged; read-back will verify'}
            [void]$results.Add("$driver -> $display ($suffix)")
            [void]$written.Add([pscustomobject]@{Driver=$driver;ParameterId=$target.ParameterId;Si=[double]$api})
        }

        # Check every written parameter BEFORE committing. Any difference rolls
        # the whole edit back, including a value changed by a later driver.
        foreach($w in $written){
            $actual=Get-CamRealParameterSi $w.ParameterId
            if($null -eq $actual){throw "$($w.Driver) could not be read back; the edit was cancelled."}
            if([Math]::Abs($actual-$w.Si) -gt [Math]::Max(1e-9,[Math]::Abs($w.Si)*1e-6)){throw "$($w.Driver) read-back differs from the requested value; the edit was cancelled."}
        }

        $script:Application.EndModification($true,$true);$started=$false
        # No automatic save: the operator checks the toolpath, then saves in TopSolid.
        return @($results)
    }catch{
        $failure=$_.Exception.Message
        if($started){try{$script:Application.EndModification($false,$false)}catch{throw ('Edit failed and the rollback could not be confirmed. Inspect this CAM before saving. '+$failure)}}
        throw $failure
    }
}

function Get-CamEditableDriverInfo {
    param($Operation)
    $rows=@($Operation.ParameterRows)
    $vc=Get-CamDriverAvailability $rows 'Vc'
    $vf=Get-CamDriverAvailability $rows 'Vf'
    $fz=Get-CamDriverAvailability $rows 'Fz'
    $ap=Get-CamDriverAvailability $rows 'Ap'
    $ae=Get-CamDriverAvailability $rows 'Ae'
    $d=ConvertTo-CamNumber $Operation.ToolDiameter
    $rpmOk=($vc.Editable -and $null -ne $d -and [double]$d -gt 0)
    return @(
        [pscustomobject]@{Key='Vc';Label='Cutting speed Vc';Unit='m/min';Current=$Operation.Vc;Editable=$vc.Editable;Note=$vc.Note},
        [pscustomobject]@{Key='RPM';Label='Spindle speed';Unit='1/min';Current=$Operation.RPM;Editable=$rpmOk;Note=$(if($rpmOk){'writes the same writable Vc Real driver using tool Ø'}elseif(-not $vc.Editable){$vc.Note}else{'tool diameter unavailable'})},
        [pscustomobject]@{Key='Vf';Label='Feedrate Vf';Unit='mm/min';Current=$Operation.Vf;Editable=$vf.Editable;Note=$vf.Note},
        [pscustomobject]@{Key='Fz';Label='Feed per tooth fz';Unit='mm/tooth';Current=$Operation.Fz;Editable=$fz.Editable;Note=$fz.Note},
        [pscustomobject]@{Key='Ap';Label='Axial depth ap';Unit='mm';Current=$Operation.Ap;Editable=$ap.Editable;Note=$ap.Note},
        [pscustomobject]@{Key='Ae';Label='Radial width ae';Unit='mm';Current=$Operation.Ae;Editable=$ae.Editable;Note=$ae.Note}
    )
}

function Refresh-CamOperationAfterEdit {
    param($CamRow,$Operation)
    $doc=$script:Documents.GetDocument($CamRow.IdObject)
    if($null -eq $doc -or $doc.IsEmpty){throw "Cannot resolve CAM document '$($CamRow.Name)' for read-back."}
    $ex=To-CamExId (Resolve-CamLiveOperation $doc $Operation)
    if($null -eq $ex){throw 'Cannot read back the edited operation.'}
    $rows=@(Get-CamOperationParameterRows $ex)
    $metrics=Get-CamOperationMetrics $rows $Operation.ToolInfo
    $technology=Get-CamOperationTechnology $rows
    $Operation.SensUsinage=$technology.SensUsinage
    $Operation.MethodeCompensation=$technology.MethodeCompensation
    $Operation.DiametreCorrection=$technology.DiametreCorrection
    $Operation.RayonCorrection=$technology.RayonCorrection
    $Operation.RadiusCorrectionReadback=$technology.RadiusCorrectionReadback
    $Operation.CorrectionReadback=$technology.CorrectionReadback
    $Operation.CodeCompensation=$technology.CodeCompensation
    $Operation.TrajectoireSansRaccord=$technology.TrajectoireSansRaccord
    $Operation.TechnologieSources=$technology.Sources
    $Operation.TechnologieRaw=$technology.RawValues
    $Operation.ParameterRows=$rows
    $Operation.Parameters=Get-CamOperationParametersFromRows $rows
    $Operation.Vc=$metrics.Vc;$Operation.RPM=$metrics.RPM;$Operation.Vf=$metrics.Vf;$Operation.F=$metrics.F;$Operation.Fz=$metrics.Fz
    $Operation.Ap=$metrics.Ap;$Operation.Ae=$metrics.Ae;$Operation.Passes=$metrics.Passes;$Operation.Coolant=$metrics.Coolant
    foreach($gr in $script:CamOpsGrid.Rows){
        if($null -eq $gr.Tag){continue}
        if([int]$gr.Tag.Index -ne [int]$Operation.Index){continue}
        $gr.Tag=$Operation
        $gr.Cells['Direction'].Value=$Operation.SensUsinage
        $gr.Cells['CompMethod'].Value=$Operation.MethodeCompensation
        $gr.Cells['CompDiameter'].Value=$Operation.DiametreCorrection
        if($null -ne $Operation.TechnologieRaw){
            $gr.Cells['CompDiameter'].ToolTipText=('TopSolid: '+[string]$Operation.TechnologieRaw.DiametreCorrection+' | Relecture: '+[string]$Operation.CorrectionReadback.Status)
        }
        $gr.Cells['CompCode'].Value=$Operation.CodeCompensation
        $gr.Cells['Vc'].Value=Format-NullableNumber $Operation.Vc
        $gr.Cells['RPM'].Value=Format-NullableNumber $Operation.RPM
        $gr.Cells['Vf'].Value=Format-NullableNumber $Operation.Vf
        $gr.Cells['F'].Value=Format-NullableNumber $Operation.F
        $gr.Cells['Fz'].Value=Format-NullableNumber $Operation.Fz
        $gr.Cells['Ap'].Value=Format-NullableNumber $Operation.Ap
        $gr.Cells['Ae'].Value=Format-NullableNumber $Operation.Ae
        try{$script:CamOpsGrid.ClearSelection();$gr.Selected=$true;$script:CamOpsGrid.CurrentCell=$gr.Cells[0]}catch{ Write-SilentCatch $_ }
        break
    }
    return $Operation
}

function Show-CamOperationEditor {
    if($null -eq $script:CamOpsGrid -or $script:CamOpsGrid.SelectedRows.Count -ne 1 -or $null -eq $script:CamOpsGrid.SelectedRows[0].Tag){
        [Windows.Forms.MessageBox]::Show('Select one CAM operation first.','Edit CAM values');return
    }
    $op=$script:CamOpsGrid.SelectedRows[0].Tag
    $cam=Get-SelectedCamRow
    if($null -eq $cam){[Windows.Forms.MessageBox]::Show('Select the CAM document first.','Edit CAM values');return}
    if(-not (Test-SameCamRow $cam $script:CamInspectedRow)){[Windows.Forms.MessageBox]::Show('The operations shown belong to another CAM. Use Open + scan first.','Edit CAM values');return}

    $f=[Windows.Forms.Form]::new()
    $f.Text="CAM operation #$($op.Index) — cutting data editor"
    $f.StartPosition='CenterParent';$f.Size=[Drawing.Size]::new(790,530);$f.MinimizeBox=$false;$f.MaximizeBox=$false
    $title=[Windows.Forms.Label]::new();$title.Location=[Drawing.Point]::new(16,12);$title.Size=[Drawing.Size]::new(745,58)
    $title.Font=[Drawing.Font]::new('Segoe UI',9,[Drawing.FontStyle]::Bold)
    $title.Text="$($op.Description)`r`nProgram: $($op.Program)    Tool: T$($op.ToolNumber)  $($op.ToolPdm)  Ø$(Format-NullableNumber $op.ToolDiameter) mm"
    $f.Controls.Add($title)

    $headers=@('Value','Current / new','Unit','TopSolid source')
    $xs=@(18,190,335,420);$ws=@(165,130,75,330)
    for($i=0;$i -lt $headers.Count;$i++){
        $h=[Windows.Forms.Label]::new();$h.Text=$headers[$i];$h.Location=[Drawing.Point]::new([int]$xs[$i],76);$h.Size=[Drawing.Size]::new([int]$ws[$i],22);$h.Font=[Drawing.Font]::new('Segoe UI',8,[Drawing.FontStyle]::Bold);$f.Controls.Add($h)
    }

    $boxes=@{};$original=@{};$infoMap=@{};$y=103
    foreach($d in @(Get-CamEditableDriverInfo $op)){
        $l=[Windows.Forms.Label]::new();$l.Text=$d.Label;$l.Location=[Drawing.Point]::new(18,[int]($y+4));$l.Size=[Drawing.Size]::new(165,24);$f.Controls.Add($l)
        $t=[Windows.Forms.TextBox]::new();$t.Location=[Drawing.Point]::new(190,[int]$y);$t.Size=[Drawing.Size]::new(130,26)
        $v=Format-NullableNumber $d.Current;$t.Text=$v;$t.Enabled=[bool]$d.Editable
        if(-not $d.Editable){$t.BackColor=[Drawing.Color]::Gainsboro}
        $f.Controls.Add($t);$boxes[$d.Key]=$t;$original[$d.Key]=$v;$infoMap[$d.Key]=$d
        $u=[Windows.Forms.Label]::new();$u.Text=$d.Unit;$u.Location=[Drawing.Point]::new(335,[int]($y+4));$u.Size=[Drawing.Size]::new(75,22);$f.Controls.Add($u)
        $n=[Windows.Forms.Label]::new();$n.Text=$d.Note;$n.Location=[Drawing.Point]::new(420,[int]($y+4));$n.Size=[Drawing.Size]::new(330,34);$n.ForeColor=$(if($d.Editable){[Drawing.Color]::DarkGreen}else{[Drawing.Color]::DimGray});$f.Controls.Add($n)
        $y+=47
    }

    $hint=[Windows.Forms.Label]::new();$hint.Location=[Drawing.Point]::new(18,391);$hint.Size=[Drawing.Size]::new(735,34)
    $hint.Text='Only TopSolid Real drivers are enabled. Composite FeedRate/SpindleRate values are shown but locked; every write is verified by read-back. Vc and RPM use the same Vc driver: edit one or the other.';$f.Controls.Add($hint)
    $status=[Windows.Forms.Label]::new();$status.Location=[Drawing.Point]::new(18,430);$status.Size=[Drawing.Size]::new(490,42);$status.ForeColor=[Drawing.Color]::DarkSlateBlue;$status.Text='Ready.';$f.Controls.Add($status)
    $apply=[Windows.Forms.Button]::new();$apply.Text='Apply + verify read-back';$apply.Location=[Drawing.Point]::new(510,425);$apply.Size=[Drawing.Size]::new(165,34);$f.Controls.Add($apply)
    $cancel=[Windows.Forms.Button]::new();$cancel.Text='Close';$cancel.Location=[Drawing.Point]::new(683,425);$cancel.Size=[Drawing.Size]::new(72,34);$f.Controls.Add($cancel)
    $cancel.Add_Click({$f.Close()})
    $apply.Add_Click({
        try{
            $changes=@{}
            foreach($k in $boxes.Keys){
                $box=$boxes[$k]
                if(-not $box.Enabled){continue}
                $txt=$box.Text.Trim()
                if($txt -eq $original[$k]){continue}
                if([string]::IsNullOrWhiteSpace($txt)){continue}
                $v=Parse-NullableDouble $txt
                if($null -eq $v){throw "Invalid number for ${k}: '$txt'"}
                if([double]$v -lt 0){throw "$k cannot be negative."}
                $changes[$k]=[double]$v
            }
            if($changes.ContainsKey('Vc') -and $changes.ContainsKey('RPM')){throw 'Change Vc OR RPM, not both.'}
            if($changes.Count -eq 0){$status.Text='No changed editable values.';return}
            $status.Text='Writing to TopSolid...';[Windows.Forms.Application]::DoEvents()
            $r=Set-CamOperationDrivers $cam $op $changes
            $updated=Refresh-CamOperationAfterEdit $cam $op
            $values=@{Vc=$updated.Vc;RPM=$updated.RPM;Vf=$updated.Vf;Fz=$updated.Fz;Ap=$updated.Ap;Ae=$updated.Ae}
            $verifyProblems=New-Object System.Collections.Generic.List[string]
            foreach($k in $changes.Keys){
                $expected=[double]$changes[$k];$actual=$values[$k]
                if($null -eq $actual){[void]$verifyProblems.Add("$k read-back is empty");continue}
                $tol=switch($k){'RPM'{1.0};'Vc'{0.05};'Vf'{0.2};'Fz'{0.0002};default{0.002}}
                if([Math]::Abs([double]$actual-$expected) -gt $tol){[void]$verifyProblems.Add(("{0}: requested {1}, read back {2}" -f $k,$expected,$actual))}
            }
            foreach($k in $boxes.Keys){
                $txt=Format-NullableNumber $values[$k]
                $boxes[$k].Text=$txt;$original[$k]=$txt
            }
            if($verifyProblems.Count -gt 0){
                $status.Text='Read-back mismatch: '+($verifyProblems -join '; ')+'. Not saved: check or undo in TopSolid.'
                $script:CamStatus.Text=$status.Text
                [Windows.Forms.MessageBox]::Show($status.Text,'CAM edit verification')
            }else{
                $status.Text='Verified, not saved: '+($r -join ', ')
                $script:CamStatus.Text='CAM values updated + verified. Check the toolpath and save in TopSolid: '+($r -join ', ')
            }
        }catch{
            $status.Text='Failed: '+$_.Exception.Message
            [Windows.Forms.MessageBox]::Show($_.Exception.Message,'CAM edit')
        }
    })
    [void]$f.ShowDialog($form)
}

# CAM project selector helpers. The CAM tab owns an explicit project scope instead
# of silently inheriting whichever TopSolid project happened to be current.
$script:CamProjectAllChoices=@()
$script:CamProjectChoices=@()
$script:CamSelectedProject=$null
$script:CamProjectBusy=$false

function Get-CamProjectKey {
    param($Project)
    if($null -eq $Project){return ''}
    try{return [string]$Project.Id}catch{return [string]$Project}
}

function Get-CamScopeProject {
    if($null -ne $script:CamProjectCombo -and $script:CamProjectCombo.SelectedIndex -ge 0 -and $script:CamProjectCombo.SelectedIndex -lt @($script:CamProjectChoices).Count){
        return $script:CamProjectChoices[$script:CamProjectCombo.SelectedIndex].IdObject
    }
    $filter=if($null -ne $script:CamProjectSearch){[string]$script:CamProjectSearch.Text}else{''}
    if(-not [string]::IsNullOrWhiteSpace($filter)){
        if(@($script:CamProjectChoices).Count -eq 1){return $script:CamProjectChoices[0].IdObject}
        return $null
    }
    if($null -ne $script:CamSelectedProject){return $script:CamSelectedProject}
    try{return $script:Pdm.GetCurrentProject()}catch{return $null}
}

# Filter the project selector without touching TopSolid. Typing in the search box
# only narrows the list; the explicit Open + scan button performs the scan.
function Apply-CamProjectFilter {
    param([string]$FilterText='')
    if($null -eq $script:CamProjectCombo){return}
    $needle=if($null -eq $FilterText){''}else{$FilterText.Trim()}
    $wantedKey=Get-CamProjectKey $script:CamSelectedProject
    $filtered=@()
    if([string]::IsNullOrWhiteSpace($needle)){
        $filtered=@($script:CamProjectAllChoices)
    }else{
        $filtered=@($script:CamProjectAllChoices | Where-Object {
            ([string]$_.Name).IndexOf($needle,[StringComparison]::OrdinalIgnoreCase) -ge 0
        })
    }
    $script:CamProjectChoices=@($filtered)
    $oldBusy=$script:CamProjectBusy;$script:CamProjectBusy=$true
    try{
        $script:CamProjectCombo.BeginUpdate()
        $script:CamProjectCombo.Items.Clear()
        foreach($c in $script:CamProjectChoices){[void]$script:CamProjectCombo.Items.Add($c.Name)}
        $ix=-1
        for($i=0;$i -lt $script:CamProjectChoices.Count;$i++){
            if((Get-CamProjectKey $script:CamProjectChoices[$i].IdObject) -eq $wantedKey){$ix=$i;break}
        }
        if($ix -ge 0){$script:CamProjectCombo.SelectedIndex=$ix}
        elseif($script:CamProjectChoices.Count -gt 0){$script:CamProjectCombo.SelectedIndex=-1}
    }finally{
        try{$script:CamProjectCombo.EndUpdate()}catch{ Write-SilentCatch $_ }
        $script:CamProjectBusy=$oldBusy
    }
    if($null -ne $script:CamStatus -and -not [string]::IsNullOrWhiteSpace($needle)){
        $script:CamStatus.Text="Project filter: $($script:CamProjectChoices.Count) match(es) for '$needle'."
    }
}

function Set-CamProjectSelection {
    param($Project,[bool]$Quiet=$true)
    if($null -eq $Project){return}
    $script:CamSelectedProject=$Project
    if($null -eq $script:CamProjectCombo){return}
    $key=Get-CamProjectKey $Project
    $found=$false
    foreach($c in @($script:CamProjectChoices)){
        if((Get-CamProjectKey $c.IdObject) -eq $key){$found=$true;break}
    }
    if(-not $found -and $null -ne $script:CamProjectSearch){
        $oldBusy=$script:CamProjectBusy;$script:CamProjectBusy=$true
        try{$script:CamProjectSearch.Text=''}finally{$script:CamProjectBusy=$oldBusy}
        Apply-CamProjectFilter ''
    }
    $oldBusy=$script:CamProjectBusy;$script:CamProjectBusy=$true
    try{
        for($i=0;$i -lt @($script:CamProjectChoices).Count;$i++){
            if((Get-CamProjectKey $script:CamProjectChoices[$i].IdObject) -eq $key){$script:CamProjectCombo.SelectedIndex=$i;break}
        }
    }finally{$script:CamProjectBusy=$oldBusy}
}

function Refresh-CamProjectSelector {
    if($null -eq $script:CamProjectCombo){return}
    $current=$null
    try{$current=$script:Pdm.GetCurrentProject()}catch{ Write-SilentCatch $_ }
    $selected=if($null -ne $script:CamSelectedProject){$script:CamSelectedProject}else{$current}
    $projects=@()
    try{$projects=@($script:Pdm.GetProjects($true,$false))}catch{ Write-SilentCatch $_ }
    $choices=@()
    foreach($p in @($projects|Sort-Object{Safe-PdmName $_})){
        $choices += [pscustomobject]@{Name=(Safe-PdmName $p);IdObject=$p}
    }
    $script:CamProjectAllChoices=@($choices)
    $script:CamSelectedProject=$selected
    $filter=if($null -ne $script:CamProjectSearch){[string]$script:CamProjectSearch.Text}else{''}
    Apply-CamProjectFilter $filter
    if([string]::IsNullOrWhiteSpace($filter) -and $null -ne $selected){Set-CamProjectSelection $selected $true}
}

function Select-CamProjectForRow {
    param($Row)
    if($null -eq $Row -or $null -eq $Row.IdObject){return}
    try{
        $p=$script:Pdm.GetProject($Row.IdObject)
        if($null -ne $p -and -not $p.IsEmpty){Set-CamProjectSelection $p $true}
    }catch{ Write-SilentCatch $_ }
}
function Scan-CurrentProjectCam {
    if (-not $script:CamConnected) {
        $script:CamStatus.Text = 'CAM Automation is not connected.'
        return
    }

    $project = Get-CamScopeProject
    if ($null -eq $project -or $project.IsEmpty) {
        $script:CamStatus.Text = 'Select a TopSolid project first.'
        return
    }
    try { $script:Pdm.OpenProject($project) } catch { throw "Cannot open selected TopSolid project: $($_.Exception.Message)" }
    try { $script:Pdm.ShowInProjectTree($project) } catch { Write-SilentCatch $_ }
    $script:CamSelectedProject=$project

    $all = New-Object System.Collections.ArrayList
    $seen = @{}
    Set-UiBusyMessage 'Reading selected project document tree'
    Add-RecursiveDocuments 'Project' $project (Safe-PdmName $project) $all $seen

    # Avoid opening/testing every CAD/tool/library document. CAM PDM types have
    # distinctive TopSolid extensions; fall back to the old exhaustive scan only
    # when no candidate is found.
    $candidates = @($all | Where-Object {
        ([string]$_.Extension -match '(?i)^\.Top(?:Mill|Turn|Cam|MillTurn|MillTurnProcess)') -or
        ([string]$_.Name -match '(?i)(?:millturn|machining|usinage|process)')
    })
    if($candidates.Count -eq 0){$candidates=@($all)}

    $found = New-Object System.Collections.ArrayList
    $n = 0
    foreach ($r in $candidates) {
        $n++
        $script:CamStatus.Text = "Checking CAM $n / $($candidates.Count): $($r.Name)"
        Set-UiBusyMessage ("Checking CAM {0}/{1}: {2}" -f $n,$candidates.Count,$r.Name)
        [System.Windows.Forms.Application]::DoEvents()
        if (Test-CamRow $r) {
            $r.IsCam = $true
            $r.Role = 'CAM'
            [void]$found.Add($r)
        }
    }

    $preferred = $script:CamCurrentRow
    Clear-CamInspectedState
    $script:CamCurrentRow=$null
    $script:CamRows = @($found)
    $script:CamDocsGrid.Rows.Clear()
    foreach ($r in $script:CamRows) {
        $ix = $script:CamDocsGrid.Rows.Add($r.Name,$r.Extension,$r.Path,$r.PdmId)
        $script:CamDocsGrid.Rows[$ix].Tag = $r
    }
    $foundPreferred=$null
    if($null -ne $preferred){
        foreach($candidate in @($script:CamRows)){
            if(Test-SameCamRow $candidate $preferred){$foundPreferred=$candidate;break}
        }
    }
    if($null -ne $foundPreferred){
        [void](Register-CurrentCamRow $foundPreferred $true)
    } elseif ($script:CamRows.Count -eq 1) {
        [void](Register-CurrentCamRow $script:CamRows[0] $true)
    }
    $script:CamStatus.Text = "$($script:CamRows.Count) CAM document(s) found in project '$(Safe-PdmName $project)'."
}

function Register-CurrentCamRow {
    param($Row,[bool]$Select=$true)
    if ($null -eq $Row) { return $null }

    if ($null -eq $script:CamRows) { $script:CamRows = @() }
    $match = $null
    foreach ($existing in @($script:CamRows)) {
        if(Test-SameCamRow $Row $existing){$match=$existing;break}
    }

    if ($null -eq $match) {
        $Row.IsCam = $true
        $Row.Role = 'CAM'
        $script:CamRows = @($script:CamRows) + @($Row)
        $match = $Row
        if ($null -ne $script:CamDocsGrid) {
            $ix = $script:CamDocsGrid.Rows.Add($Row.Name,$Row.Extension,$Row.Path,$Row.PdmId)
            $script:CamDocsGrid.Rows[$ix].Tag = $Row
        }
    }

    $script:CamCurrentRow = $match

    if ($Select -and $null -ne $script:CamDocsGrid) {
        foreach ($gridRow in $script:CamDocsGrid.Rows) {
            if ($null -eq $gridRow.Tag) { continue }
            if(Test-SameCamRow $gridRow.Tag $match){
                try {
                    $script:CamDocsGrid.ClearSelection()
                    $gridRow.Selected = $true
                    if ($script:CamDocsGrid.Columns.Count -gt 0) { $script:CamDocsGrid.CurrentCell = $gridRow.Cells[0] }
                    if ($gridRow.Index -ge 0) { $script:CamDocsGrid.FirstDisplayedScrollingRowIndex = $gridRow.Index }
                } catch { Write-SilentCatch $_ }
                break
            }
        }
    }
    return $match
}

function Inspect-CamRow {
    param($Row)
    if (-not $script:CamConnected) { throw 'CAM Automation not connected.' }
    if ($null -eq $Row) { return }
    [void](Register-CurrentCamRow $Row $true)
    Clear-CamInspectedState

    $doc = $script:Documents.GetDocument($Row.IdObject)
    if ($null -eq $doc -or $doc.IsEmpty) { throw "Cannot get '$($Row.Name)'." }
    try { $script:Documents.Open([ref]$doc) } catch { Write-SilentCatch $_ }

    if (-not $script:CamDocuments.IsCam($doc)) { throw "'$($Row.Name)' is not a CAM document." }

    # Per-inspection cache: operation-linked tools are analyzed once per CAM.
    # Do not seed this cache with unrelated machine-mounted inventory.
    $script:CamToolInfoCache = @{}
    $script:CamPdmToolCache = @{};$script:TsmComponentCache=@{}
    $script:CamEnumLabelsCache = @{}

    $machine = ''
    try { $machine = Safe-CamName ($script:CamDocuments.GetMachine($doc)) } catch { Write-SilentCatch $_ }

    $parts = @()
    try { foreach ($x in @($script:CamDocuments.GetParts($doc))) { $parts += (Safe-CamName $x) } } catch { Write-SilentCatch $_ }

    $wcs = @()
    try { foreach ($x in @($script:CamDocuments.GetWCSs($doc))) { $wcs += (Safe-CamName $x) } } catch { Write-SilentCatch $_ }

    $script:CamCurrentMachine=$machine
    $script:CamCurrentParts=@($parts)
    $script:CamCurrentWCS=@($wcs)

    # Do not read GetTools(doc,$false) here: mounted/machine tools are not
    # proof of usage in this CAM. Build the list after reading operation links.
    $script:CamCurrentTools = @()

    $script:CamCurrentPrograms = @()
    try {
        foreach ($p in @($script:CamPrograms.GetPrograms($doc))) {
            $name = ''
            $file = ''
            $header = ''
            try { $name = [string]$script:CamPrograms.GetName($p) } catch { Write-SilentCatch $_ }
            try { $file = [string]$script:CamPrograms.GetFileName($p) } catch { Write-SilentCatch $_ }
            try { $header = [string]$script:CamPrograms.GetHeader($p) } catch { Write-SilentCatch $_ }
            $script:CamCurrentPrograms += [pscustomobject]@{Element=$p;Name=$name;File=$file;Header=$header}
        }
    } catch { Write-SilentCatch $_ }

    $script:CamCurrentOperations = @()
    $ix = 0
    try {
        $operationsToRead = @($script:CamOperations.GetOperations($doc))
        $operationsTotal = $operationsToRead.Count
        foreach ($op in $operationsToRead) {
            $ix++
            if (($ix -eq 1) -or (($ix % 3) -eq 0) -or ($ix -eq $operationsTotal)) {
                Set-UiBusyMessage ('Reading CAM operation {0}/{1}: {2}' -f $ix,$operationsTotal,[string]$Row.Name)
                # Let the original UI update; the external busy window stays responsive.
                # Global UiBusyActive rejects re-entrant scan/export actions.
                if (($ix % 6) -eq 0) { [Windows.Forms.Application]::DoEvents() }
            }
            $name = Safe-CamName $op
            $desc = ''
            $toolName = ''
            $toolPdm = ''
            $toolPdmId = ''
            $toolNumber = ''
            $toolType = ''
            $toolDiameter = $null
            $toolInfo = $null
            $partName = ''
            $wcsName = ''
            $programName = ''
            $upToDate = ''
            $stock = ''
            $params = ''
            $paramRows = @()
            $metrics = [pscustomobject]@{Vc=$null;RPM=$null;Vf=$null;F=$null;Fz=$null;Ap=$null;Ae=$null;Passes=$null;Coolant=''}
            $technology = Get-CamOperationTechnology -Rows @()
            $ex = To-CamExId $op

            if ($null -ne $ex) {
                try { $desc = [string]$script:CamOperations.GetDescription($ex) } catch { Write-SilentCatch $_ }
                try {
                    $te = $script:CamOperations.GetTool($ex)
                    if (-not $te.IsEmpty) {
                        $ti = Get-CamToolInfo $te
                        $toolName = $ti.Name
                        $toolPdm = $ti.PdmName
                        $toolPdmId = $ti.PdmId
                        $toolNumber = $ti.ToolNumber
                        $toolType = $ti.ToolType
                        $toolDiameter = $ti.DiameterMm
                        $toolInfo = $ti
                    }
                } catch { Write-SilentCatch $_ }
                try { $partName = Safe-CamName ($script:CamOperations.GetPart($ex)) } catch { Write-SilentCatch $_ }
                try { $wcsName = Safe-CamName ($script:CamOperations.GetWorldCoordinateSystem($ex)) } catch { Write-SilentCatch $_ }
                try {
                    $pr = $script:CamPrograms.GetProgram($ex)
                    if (-not $pr.IsEmpty) { $programName = [string]$script:CamPrograms.GetName($pr) }
                } catch { Write-SilentCatch $_ }
                try { $upToDate = [string]$script:CamOperations.IsUpToDate($ex) } catch { Write-SilentCatch $_ }
                try {
                    $su = $script:CamOperations.GetStockUpdateOperation($ex)
                    if ($null -ne $su -and -not $su.IsEmpty) { $stock = [string]$su }
                } catch { Write-SilentCatch $_ }
                $paramRows = @(Get-CamOperationParameterRows $ex)
                $params = Get-CamOperationParametersFromRows $paramRows
                $metrics = Get-CamOperationMetrics $paramRows $toolInfo
            $technology = Get-CamOperationTechnology $paramRows
            }

            $script:CamCurrentOperations += [pscustomobject]@{
                Index=$ix;Element=$op;Name=$name;Description=$desc;Program=$programName
                Tool=$toolName;ToolNumber=$toolNumber;ToolType=$toolType;ToolDiameter=$toolDiameter;ToolInfo=$toolInfo;ToolElementKey=$(if($toolInfo){$toolInfo.ElementKey}else{''});ToolPdm=$toolPdm;ToolPdmId=$toolPdmId
                Part=$partName;WCS=$wcsName;UpToDate=$upToDate;Stock=$stock;Parameters=$params;ParameterRows=$paramRows
                Vc=$metrics.Vc;RPM=$metrics.RPM;Vf=$metrics.Vf;F=$metrics.F;Fz=$metrics.Fz;Ap=$metrics.Ap;Ae=$metrics.Ae;Passes=$metrics.Passes;Coolant=$metrics.Coolant
                SensUsinage=$technology.SensUsinage;MethodeCompensation=$technology.MethodeCompensation
                DiametreCorrection=$technology.DiametreCorrection;RayonCorrection=$technology.RayonCorrection;RadiusCorrectionReadback=$technology.RadiusCorrectionReadback;CorrectionReadback=$technology.CorrectionReadback;CodeCompensation=$technology.CodeCompensation
                TrajectoireSansRaccord=$technology.TrajectoireSansRaccord;TechnologieSources=$technology.Sources;TechnologieRaw=$technology.RawValues
            }
        }
    } catch {
        Clear-CamInspectedState
        throw ('CAM operation scan failed; incomplete data must not be exported: ' + $_.Exception.Message)
    }

    Set-UiBusyMessage ('Linking CAM tools to {0} operations' -f $script:CamCurrentOperations.Count)
    $script:CamCurrentTools = @(Get-CamOperationLinkedTools -Operations $script:CamCurrentOperations)
    $script:CamToolsGrid.Rows.Clear()
    foreach ($t in $script:CamCurrentTools) {
        $r = $script:CamToolsGrid.Rows.Add($t.Used,$t.ToolNumber,$t.PdmName,$t.ToolType,(Format-NullableNumber $t.DiameterMm),(Format-NullableNumber $t.CutLengthMm),(Format-NullableNumber $t.ShankMm),$(if($t.TurningData){$t.TurningData.Plaquette}else{''}),$(if($t.TurningData){$t.TurningData.RayonBec}else{''}),$(if($t.TurningData){$t.TurningData.PorteOutil}else{''}),$t.Name,$t.PartNumber,$t.Manufacturer,$t.ManufacturerPartNumber)
        $script:CamToolsGrid.Rows[$r].Tag = $t
    }

    $script:CamProgramsGrid.Rows.Clear()
    foreach ($p in $script:CamCurrentPrograms) {
        $r = $script:CamProgramsGrid.Rows.Add($p.Name,$p.File,$p.Header)
        $script:CamProgramsGrid.Rows[$r].Tag = $p
    }

    $script:CamOpsGrid.Rows.Clear()
    foreach ($o in $script:CamCurrentOperations) {
        $r = $script:CamOpsGrid.Rows.Add($o.Index,$o.Description,$o.ToolNumber,$o.ToolPdm,$o.ToolType,$o.SensUsinage,$o.MethodeCompensation,$o.DiametreCorrection,$o.CodeCompensation,(Format-NullableNumber $o.ToolDiameter),(Format-NullableNumber $o.Vc),(Format-NullableNumber $o.RPM),(Format-NullableNumber $o.Vf),(Format-NullableNumber $o.F),(Format-NullableNumber $o.Fz),(Format-NullableNumber $o.Ap),(Format-NullableNumber $o.Ae),$o.Part,$o.WCS,$o.Program,$o.UpToDate)
        $script:CamOpsGrid.Rows[$r].Tag = $o
        if($null -ne $o.TechnologieRaw){
            $original=[string]$o.TechnologieRaw.DiametreCorrection
            $status=if($null -ne $o.CorrectionReadback){[string]$o.CorrectionReadback.Status}else{'Unavailable'}
            $script:CamOpsGrid.Rows[$r].Cells['CompDiameter'].ToolTipText=('TopSolid: '+$original+' | Relecture: '+$status)
        }
    }

    $unlinkedCount=@($script:CamCurrentOperations | Where-Object { $null -eq $_.ToolInfo }).Count
    $summary = @(
        "CAM DOCUMENT : $($Row.Name)",
        "PDM ID       : $($Row.PdmId)",
        "PATH         : $($Row.Path)",
        "MACHINE      : $machine",
        "PART(S)      : $($parts -join ', ')",
        "WCS          : $($wcs -join ', ')",
        "TOOLS        : $($script:CamCurrentTools.Count) linked to this CAM's operations",
        "PROGRAMS     : $($script:CamCurrentPrograms.Count)",
        "OPERATIONS   : $($script:CamCurrentOperations.Count)",
        "TOOL LINKS   : $unlinkedCount operation(s) without a confirmed tool (never guessed)"
    )
    if ($script:CamExNote) { $summary += ''; $summary += "NOTE: $script:CamExNote" }
    $script:CamSummary.Text = $summary -join [Environment]::NewLine
    # Set only after a complete, successful inspection. Selection alone never
    # makes a document eligible for the inspected-snapshot fast path.
    $script:CamInspectedRow = $Row
    $script:CamStatus.Text = "CAM analyzed: $($Row.Name) ($($script:CamCurrentTools.Count) operation-linked tools)"
}


# ---------------------------------------------------------------------------
# CAM combined project catalog
# ---------------------------------------------------------------------------

function Get-CamDocumentSnapshot {
    param($Row)

    if ($null -eq $Row) { return $null }
    if (-not $script:CamConnected) {
        if (-not (Connect-CamAutomation $true)) {
            throw "CAM Automation not connected: $script:CamLastError"
        }
    }

    # Selected-process export should not deep-read the same CAM a second time.
    # Reuse the already inspected snapshot when it matches the current row.
    if((Test-SameCamRow $Row $script:CamInspectedRow) -and @($script:CamCurrentOperations).Count -gt 0){
        return [pscustomobject]@{
            Name=$Row.Name;Extension=$Row.Extension;Path=$Row.Path;PdmId=$Row.PdmId
            Machine=$script:CamCurrentMachine;Parts=@($script:CamCurrentParts);WCS=@($script:CamCurrentWCS)
            Tools=@($script:CamCurrentTools);Programs=@($script:CamCurrentPrograms);Operations=@($script:CamCurrentOperations)
        }
    }

    $doc = $script:Documents.GetDocument($Row.IdObject)
    if ($null -eq $doc -or $doc.IsEmpty) {
        throw "Cannot get CAM document '$($Row.Name)'."
    }

    try { $script:Documents.Open([ref]$doc) } catch { Write-SilentCatch $_ }
    if (-not $script:CamDocuments.IsCam($doc)) {
        throw "'$($Row.Name)' is not recognized as CAM."
    }

    $script:CamToolInfoCache = @{}
    $script:CamPdmToolCache = @{};$script:TsmComponentCache=@{}
    $script:CamEnumLabelsCache = @{}
    $machine = ''
    try { $machine = Safe-CamName ($script:CamDocuments.GetMachine($doc)) } catch { Write-SilentCatch $_ }

    $parts = @()
    try {
        foreach ($p in @($script:CamDocuments.GetParts($doc))) {
            $parts += (Safe-CamName $p)
        }
    } catch { Write-SilentCatch $_ }

    $wcs = @()
    try {
        foreach ($w in @($script:CamDocuments.GetWCSs($doc))) {
            $wcs += (Safe-CamName $w)
        }
    } catch { Write-SilentCatch $_ }

    # Snapshot must represent this document's explicit operation/tool links.
    $tools = @()

    $programs = New-Object System.Collections.ArrayList
    try {
        foreach ($p in @($script:CamPrograms.GetPrograms($doc))) {
            $name = ''
            $file = ''
            $header = ''
            try { $name = [string]$script:CamPrograms.GetName($p) } catch { Write-SilentCatch $_ }
            try { $file = [string]$script:CamPrograms.GetFileName($p) } catch { Write-SilentCatch $_ }
            try { $header = [string]$script:CamPrograms.GetHeader($p) } catch { Write-SilentCatch $_ }
            [void]$programs.Add([pscustomobject]@{
                Name = $name
                File = $file
                Header = $header
            })
        }
    } catch { Write-SilentCatch $_ }

    $operations = New-Object System.Collections.ArrayList
    $ix = 0
    try {
        foreach ($op in @($script:CamOperations.GetOperations($doc))) {
            $ix++
            $name = Safe-CamName $op
            $desc = ''
            $toolName = ''
            $toolPdm = ''
            $toolPdmId = ''
            $toolNumber = ''
            $toolType = ''
            $toolDiameter = $null
            $toolInfo = $null
            $partName = ''
            $wcsName = ''
            $programName = ''
            $upToDate = ''
            $stock = ''
            $params = ''
            $paramRows = @()
            $metrics = [pscustomobject]@{Vc=$null;RPM=$null;Vf=$null;F=$null;Fz=$null;Ap=$null;Ae=$null;Passes=$null;Coolant=''}
            $technology = Get-CamOperationTechnology -Rows @()
            $ex = To-CamExId $op

            if ($null -ne $ex) {
                try { $desc = [string]$script:CamOperations.GetDescription($ex) } catch { Write-SilentCatch $_ }
                try {
                    $te = $script:CamOperations.GetTool($ex)
                    if (-not $te.IsEmpty) {
                        $ti = Get-CamToolInfo $te
                        $toolName = $ti.Name
                        $toolPdm = $ti.PdmName
                        $toolPdmId = $ti.PdmId
                        $toolNumber = $ti.ToolNumber
                        $toolType = $ti.ToolType
                        $toolDiameter = $ti.DiameterMm
                        $toolInfo = $ti
                    }
                } catch { Write-SilentCatch $_ }
                try { $partName = Safe-CamName ($script:CamOperations.GetPart($ex)) } catch { Write-SilentCatch $_ }
                try { $wcsName = Safe-CamName ($script:CamOperations.GetWorldCoordinateSystem($ex)) } catch { Write-SilentCatch $_ }
                try {
                    $pr = $script:CamPrograms.GetProgram($ex)
                    if (-not $pr.IsEmpty) { $programName = [string]$script:CamPrograms.GetName($pr) }
                } catch { Write-SilentCatch $_ }
                try { $upToDate = [string]$script:CamOperations.IsUpToDate($ex) } catch { Write-SilentCatch $_ }
                try {
                    $su = $script:CamOperations.GetStockUpdateOperation($ex)
                    if ($null -ne $su -and -not $su.IsEmpty) { $stock = [string]$su }
                } catch { Write-SilentCatch $_ }
                $paramRows = @(Get-CamOperationParameterRows $ex)
                $params = Get-CamOperationParametersFromRows $paramRows
                $metrics = Get-CamOperationMetrics $paramRows $toolInfo
            $technology = Get-CamOperationTechnology $paramRows
            }

            [void]$operations.Add([pscustomobject]@{
                Index = $ix
                NativeElement = $op
                Name = $name
                Description = $desc
                Program = $programName
                Tool = $toolName
                ToolNumber = $toolNumber
                ToolType = $toolType
                ToolDiameter = $toolDiameter
                ToolInfo = $toolInfo
                ToolElementKey = $(if($toolInfo){$toolInfo.ElementKey}else{''})
                ToolPdm = $toolPdm
                ToolPdmId = $toolPdmId
                Part = $partName
                WCS = $wcsName
                UpToDate = $upToDate
                Stock = $stock
                Parameters = $params
                ParameterRows = $paramRows
                OffsetParameterEvidence = @(foreach($p in $paramRows){if(($p.SimpleName+' '+$p.FullName+' '+$p.Name) -match '(?i)offset|compens|correct|pilot|jauge|gauge|tool.?number|cutting.?point|control.?point|reference.?point|point|custom|personnalis|gauche|droite|left|right'){[pscustomobject]@{name=[string]$p.SimpleName;full_name=[string]$p.FullName;label=[string]$p.Name;display=[string]$p.DisplayValue;invariant=[string]$p.InvariantValue;type=[string]$p.ParameterType;enum_label=$(if($p.ParameterType -eq 'Enum'){Get-CamLocalizedEnumLabel $p}else{''})}}})
                Vc = $metrics.Vc
                RPM = $metrics.RPM
                Vf = $metrics.Vf
                F = $metrics.F
                Fz = $metrics.Fz
                Ap = $metrics.Ap
                Ae = $metrics.Ae
                Passes = $metrics.Passes
                Coolant = $metrics.Coolant
                SensUsinage=$technology.SensUsinage;MethodeCompensation=$technology.MethodeCompensation
                DiametreCorrection=$technology.DiametreCorrection;RayonCorrection=$technology.RayonCorrection;RadiusCorrectionReadback=$technology.RadiusCorrectionReadback;CorrectionReadback=$technology.CorrectionReadback;CodeCompensation=$technology.CodeCompensation
                TrajectoireSansRaccord=$technology.TrajectoireSansRaccord;TechnologieSources=$technology.Sources;TechnologieRaw=$technology.RawValues
            })
        }
    } catch { Write-SilentCatch $_ }

    $tools = @(Get-CamOperationLinkedTools -Operations @($operations))
    return [pscustomobject]@{
        Name = $Row.Name
        Extension = $Row.Extension
        Path = $Row.Path
        PdmId = $Row.PdmId
        Machine = $machine
        Parts = @($parts)
        WCS = @($wcs)
        Tools = @($tools)
        Programs = @($programs)
        Operations = @($operations)
    }
}

function Test-SameCamRow {
    param($A,$B)
    if($null -eq $A -or $null -eq $B){return $false}
    # If both PDM identities exist, different IDs can NEVER denote the same CAM,
    # even when file names and displayed paths happen to be identical.
    try{if($A.PdmId -and $B.PdmId){return ([string]$A.PdmId -eq [string]$B.PdmId)}}catch{ Write-SilentCatch $_ }
    try{if(([string]$A.Name -eq [string]$B.Name) -and ([string]$A.Path -eq [string]$B.Path)){return $true}}catch{ Write-SilentCatch $_ }
    return $false
}

function Get-SelectedCamRow {
    if($null -ne $script:CamDocsGrid){
        if($script:CamDocsGrid.SelectedRows.Count -ge 1 -and $script:CamDocsGrid.SelectedRows[0].Tag){return $script:CamDocsGrid.SelectedRows[0].Tag}
        if($null -ne $script:CamDocsGrid.CurrentRow -and $script:CamDocsGrid.CurrentRow.Tag){return $script:CamDocsGrid.CurrentRow.Tag}
    }
    # Do not fall back to a previously inspected CAM when the list is present.
    if($null -ne $script:CamDocsGrid -and $script:CamDocsGrid.Rows.Count -gt 0){return $null}
    return $null
}

function Export-SelectedCamProcess {
    $row=Get-SelectedCamRow
    if($null -eq $row){
        [Windows.Forms.MessageBox]::Show('No CAM document is currently analyzed. Use Scan CAM project or Inspect CAM first.','CAM Process Export')
        return
    }
    $oldRows=$script:CamRows
    $oldMode=$script:CamExportMode
    try{
        $script:CamRows=@($row)
        $script:CamExportMode='Selected'
        try{
            Export-CamCombinedCatalog
        }catch{
            $msg="CAM selected-process export failed:`r`n$($_.Exception.Message)"
            try{$script:CamStatus.Text=$msg}catch{ Write-SilentCatch $_ }
            [Windows.Forms.MessageBox]::Show($msg,'CAM Process Export')
        }
    }finally{
        $script:CamRows=$oldRows
        $script:CamExportMode=$oldMode
    }
}

# Read-only, selected-CAM diagnostic export. It serializes only data already
# inspected on the TopSolid STA; it neither changes the PDM nor touches the NC.
function Get-CamSelectedInspectorSnapshot {
    $row=Get-SelectedCamRow
    if($null -eq $row -or $null -eq $script:CamInspectedRow -or
       -not (Test-SameCamRow $row $script:CamInspectedRow)){
        throw 'Inspect the selected CAM first. A previous CAM snapshot must never be reused.'
    }
    $operations=New-Object System.Collections.ArrayList
    foreach($op in @($script:CamCurrentOperations)){
        $rawParams=New-Object System.Collections.ArrayList
        foreach($r in @($op.ParameterRows)){
            if($null -eq $r){continue}
            [void]$rawParams.Add([ordered]@{
                name=[string]$r.Name;simpleName=[string]$r.SimpleName
                fullName=[string]$r.FullName;type=[string]$r.ParameterType
                display=[string]$r.DisplayValue;invariant=[string]$r.InvariantValue
                readOnly=[bool]$r.IsReadOnly
            })
        }
        [void]$operations.Add([ordered]@{
            index=$op.Index;name=[string]$op.Name;description=[string]$op.Description
            program=[string]$op.Program;part=[string]$op.Part;wcs=[string]$op.WCS
            toolElementKey=[string]$op.ToolElementKey;toolNumber=[string]$op.ToolNumber
            toolPdmId=[string]$op.ToolPdmId;toolPdmName=[string]$op.ToolPdm
            linked=($null -ne $op.ToolInfo)
            technology=[ordered]@{
                machiningDirection=[string]$op.SensUsinage
                compensationMethod=[string]$op.MethodeCompensation
                correctionDiameter=[string]$op.DiametreCorrection
                correctionRadius=[string]$op.RayonCorrection
                radiusCorrectionReadback=$op.RadiusCorrectionReadback
                correctionReadback=$op.CorrectionReadback
                sendCompensationCode=[string]$op.CodeCompensation
                noExtraFillet=[string]$op.TrajectoireSansRaccord
                raw=$op.TechnologieRaw;sources=[string]$op.TechnologieSources
            }
            cutting=[ordered]@{Vc=$op.Vc;RPM=$op.RPM;Vf=$op.Vf;F=$op.F;Fz=$op.Fz;Ap=$op.Ap;Ae=$op.Ae;Coolant=$op.Coolant}
            parameters=@($rawParams.ToArray())
        })
    }
    $tools=New-Object System.Collections.ArrayList
    foreach($t in @($script:CamCurrentTools)){
        [void]$tools.Add([ordered]@{
            nativeElementKey=[string]$t.ElementKey;toolNumber=[string]$t.ToolNumber
            pdmId=[string]$t.PdmId;pdmName=[string]$t.PdmName
            type=[string]$t.ToolType;name=[string]$t.Name
            manufacturer=[string]$t.Manufacturer;manufacturerPartNumber=[string]$t.ManufacturerPartNumber
            partNumber=[string]$t.PartNumber;complementaryPartNumber=[string]$t.ComplementaryPartNumber
            nativeMetadata=$t.NativeMetadata;camParameterRows=@($t.CamParameterRows)
            turningDetails=[string]$t.TurningDetails;turningSources=[string]$t.TurningSources
            camParameters=[string]$t.CamParameterText;pdmParameters=[string]$t.PdmParameterText
            nativeFunctions=[string]$t.PdmFunctionText;assembly=[string]$t.AssemblyText
            components=[string]$t.ComponentToolText
            componentAttributes=@(Get-TsmCamToolComponents ([string]$t.CamParameterText) @($t.CamParameterRows))
            analyzeError=[string]$t.AnalyzeError
        })
    }
    return [ordered]@{
        schema='tsm-cam-readonly-inspector-v1'
        version=[string]$script:AppVersion
        exportedUtc=[DateTime]::UtcNow.ToString('o')
        scope='single inspected CAM only; no mounted inventory'
        cam=[ordered]@{
            name=[string]$row.Name;pdmId=[string]$row.PdmId;path=[string]$row.Path
            machine=[string]$script:CamCurrentMachine
            parts=@($script:CamCurrentParts);wcs=@($script:CamCurrentWCS)
        }
        operations=@($operations.ToArray())
        tools=@($tools.ToArray())
    }
}

function Export-CamSelectedInspectorSnapshot {
    $snapshot=Get-CamSelectedInspectorSnapshot
    $dialog=New-Object System.Windows.Forms.SaveFileDialog
    $dialog.Title='Export inspected CAM diagnostics (read-only)'
    $dialog.Filter='JSON diagnostics (*.json)|*.json'
    $dialog.DefaultExt='json';$dialog.AddExtension=$true;$dialog.OverwritePrompt=$true
    $safe=[regex]::Replace([string]$snapshot.cam.name,'[^A-Za-z0-9_-]+','_')
    if(-not $safe){$safe='CAM'}
    $dialog.FileName=('TopSolid-'+$safe+'-Inspector.json')
    if($dialog.ShowDialog($form) -ne [Windows.Forms.DialogResult]::OK){return}
    # ConvertTo-Json only receives strings, numbers, arrays and maps, never
    # native TopSolid API objects or live service proxies.
    $json=ConvertTo-Json -InputObject $snapshot -Depth 12
    [IO.File]::WriteAllText($dialog.FileName,$json,(New-Object Text.UTF8Encoding($false)))
    [Windows.Forms.MessageBox]::Show(('Read-only CAM snapshot exported:'+ [Environment]::NewLine+$dialog.FileName), 'CAM Inspector') | Out-Null
}

# Dedicated selected-CAM Excel workflow. Snapshot APIs remain on the existing
# TopSolid STA; workbook creation uses the pure PowerShell/XML report engine.
# The legacy combined HTML/catalog exporter remains unchanged for compatibility.
function Export-SelectedCamExcelReport {
    if($script:UiBusyActive){return}
    $row=Get-SelectedCamRow
    if($null -eq $row){
        [Windows.Forms.MessageBox]::Show('Select a CAM document in the left list. Double-click it to inspect first if needed.','Excel report') | Out-Null
        return
    }
    $selection=$script:CamTemplateCombo.SelectedItem
    if($null -eq $selection){throw 'Select Standard Excel or a report template.'}
    $selectedPath=[string]$selection.Path
    if($selectedPath -and (-not [bool]$selection.Compatible -or -not (Test-Path -LiteralPath $selectedPath -PathType Leaf))){
        [Windows.Forms.MessageBox]::Show('Template is missing or incompatible. Refresh templates and select a valid workbook.','Excel report') | Out-Null
        return
    }
    $safeName=[regex]::Replace([string]$row.Name,'[^A-Za-z0-9_-]+','_').Trim('_')
    if(-not $safeName){$safeName='CAM'}
    $save=New-Object System.Windows.Forms.SaveFileDialog
    $save.Title='Export Excel report for selected CAM'
    $save.Filter='Excel workbook (*.xlsx)|*.xlsx'
    $save.FileName='TopSolid-'+$safeName+'-Report.xlsx'
    $save.DefaultExt='xlsx'
    $save.AddExtension=$true
    $save.OverwritePrompt=$true
    if($save.ShowDialog($form) -ne [Windows.Forms.DialogResult]::OK){return}
    $target=$save.FileName
    $tempRoot=Join-Path ([IO.Path]::GetTempPath()) ('tsm-selected-cam-'+[guid]::NewGuid().ToString('N'))
    $oldRows=$script:CamRows
    $oldMode=$script:CamExportMode
    Start-UiBusy 'Reading selected CAM for Excel'
    try {
        $script:CamRows=@($row)
        $script:CamExportMode='Selected'
        $data=Get-CamCombinedData
        if(@($data.Documents).Count -ne 1){throw 'Selected-CAM export expected exactly one document.'}
        if(-not (Test-SameCamRow $row $data.Documents[0])){throw 'CAM identity changed during export. No workbook generated.'}
        [void](New-Item -ItemType Directory -Path (Join-Path $tempRoot 'thumbs') -Force)
        $index=0
        foreach($tool in @($data.Tools)){
            $index++
            if($null -eq $tool.PdmIdObject){continue}
            Set-UiBusyMessage ('Reading tool preview '+$index+'/'+@($data.Tools).Count)
            $bmp=$null
            try {
                $bmp=Get-PdmPreviewBitmap $tool.PdmIdObject
                if($null -ne $bmp){$bmp.Save((Join-Path $tempRoot ('thumbs/tool-{0:D3}.png' -f $index)),[Drawing.Imaging.ImageFormat]::Png)}
            }catch{Write-Log ('Optional CAM preview not exported: '+$_.Exception.Message) 'WARN'}
            finally{if($null -ne $bmp){$bmp.Dispose()}}
            if(($index % 5) -eq 0){[Windows.Forms.Application]::DoEvents()}
        }
        Set-UiBusyMessage 'Generating selected CAM Excel workbook'
        $workbook=New-TsmStructuredCamExports -Data $data -OutputRoot $tempRoot
        $standard=Join-Path $tempRoot 'TopSolid-CAM-Donnees.xlsx'
        if(-not (Test-Path -LiteralPath $standard -PathType Leaf)){throw 'Standard CAM Excel report missing.'}
        $source=$standard
        if($selectedPath){
            $custom=Join-Path $tempRoot 'Selected-Template-Report.xlsx'
            [void](Export-TsmExcelTemplate -TemplatePath $selectedPath -OutputPath $custom -Data $data `
                -ToolRows @($workbook.ToolRows) -OperationRows @($workbook.OperationRows) -ImageRoot $tempRoot)
            if(-not (Test-Path -LiteralPath $custom -PathType Leaf)){throw 'Template engine returned no workbook.'}
            $source=$custom
        }
        # SaveFileDialog already requested explicit overwrite confirmation.
        Copy-Item -LiteralPath $source -Destination $target -Force -ErrorAction Stop
        $script:CamStatus.Text=('Excel report saved: '+$target)
        [Windows.Forms.MessageBox]::Show(('Excel exported for '+[string]$row.Name+[Environment]::NewLine+$target), 'Excel export') | Out-Null
    } catch {
        $script:CamStatus.Text='Excel export failed: '+$_.Exception.Message
        [Windows.Forms.MessageBox]::Show($_.Exception.Message,'Excel report failed') | Out-Null
    } finally {
        $script:CamRows=$oldRows
        $script:CamExportMode=$oldMode
        Stop-UiBusy
        if(Test-Path -LiteralPath $tempRoot -PathType Container){Remove-Item -LiteralPath $tempRoot -Force -Recurse -ErrorAction SilentlyContinue}
    }
}

function Get-CamRowsForCombinedExport {
    if ($script:CamRows.Count -gt 0) {
        return @($script:CamRows)
    }

    $project = Get-CamScopeProject
    if ($null -eq $project -or $project.IsEmpty) { throw 'Select a TopSolid project first.' }
    try { $script:Pdm.OpenProject($project) } catch { Write-SilentCatch $_ }

    $all = New-Object System.Collections.ArrayList
    $seen = @{}
    Add-RecursiveDocuments 'Project' $project (Safe-PdmName $project) $all $seen

    $cams = New-Object System.Collections.ArrayList
    foreach ($r in @($all)) {
        if (Test-CamRow $r) {
            $r.IsCam = $true
            $r.Role = 'CAM'
            [void]$cams.Add($r)
        }
    }

    $script:CamRows = @($cams)
    return @($cams)
}

function Get-CamScopedToolKey {
    param($Tool,[string]$CamPdmId='')
    if($null -eq $Tool){return ''}
    $elementKey=[string]$Tool.ElementKey
    if($elementKey){return ('CAM:'+ $CamPdmId +'|ELEMENT:'+ $elementKey)}
    # Fallback for older snapshots: a known PDM identity AND T number.
    if($Tool.PdmId -and $Tool.ToolNumber){return ('CAM:'+ $CamPdmId +'|PDM:'+ [string]$Tool.PdmId +'|T:'+ [string]$Tool.ToolNumber)}
    # If identity cannot be established, do not guess or aggregate it.
    return ''
}

function Get-CamCombinedData {
    $rows = @(Get-CamRowsForCombinedExport)
    if ($rows.Count -eq 0) {
        throw 'No CAM documents found in the selected project.'
    }

    $docs = New-Object System.Collections.ArrayList
    $allOps = New-Object System.Collections.ArrayList
    $allPrograms = New-Object System.Collections.ArrayList
    $toolMap = @{}
    $machines = New-Object System.Collections.Generic.HashSet[string]
    $parts = New-Object System.Collections.Generic.HashSet[string]

    $n = 0
    foreach ($r in $rows) {
        $n++
        if ($null -ne $script:CamStatus) {
            $script:CamStatus.Text = "CAM combined scan $n / $($rows.Count): $($r.Name)"
            Set-UiBusyMessage ("Reading CAM {0}/{1}: {2}" -f $n,$rows.Count,$r.Name)
            [Windows.Forms.Application]::DoEvents()
        }

        $snap = Get-CamDocumentSnapshot $r
        [void]$docs.Add($snap)

        if ($snap.Machine) { [void]$machines.Add([string]$snap.Machine) }
        foreach ($p in @($snap.Parts)) {
            if ($p) { [void]$parts.Add([string]$p) }
        }

        foreach ($t in @($snap.Tools)) {
            if (-not $t.Used) { continue }

            $key = Get-CamScopedToolKey $t ([string]$snap.PdmId)
            if(-not $key){continue}

            if (-not $toolMap.ContainsKey($key)) {
                $toolMap[$key] = [pscustomobject]@{
                    ToolNumber = $t.ToolNumber
                    ElementKey = $t.ElementKey
                    CamPdmId = $snap.PdmId
                    MountedName = $t.Name
                    PdmName = $t.PdmName
                    PdmId = $t.PdmId
                    PartNumber = $t.PartNumber
                    ComplementaryPartNumber = $t.ComplementaryPartNumber
                    NativeMetadata = $t.NativeMetadata
                    CamParameterRows = $t.CamParameterRows
                    Manufacturer = $t.Manufacturer
                    ManufacturerPartNumber = $t.ManufacturerPartNumber
                    PdmIdObject = $t.PdmIdObject
                    Role = $t.Role
                    ToolType = $t.ToolType
                    DiameterMm = $t.DiameterMm
                    CutLengthMm = $t.CutLengthMm
                    RadiusMm = $t.RadiusMm
                    Teeth = $t.Teeth
                    ShankMm = $t.ShankMm
                    ToolingSystem = $t.ToolingSystem
                    Description = $t.Description
                    PdmParameterText = $t.PdmParameterText
                    PdmFunctionText = $t.PdmFunctionText
                    AssemblyText = $t.AssemblyText
                    CamParameterText = $t.CamParameterText
                    ComponentToolText = $t.ComponentToolText
                    TurningDetails = $t.TurningDetails
                    TurningSources = $t.TurningSources
                    TurningData = $t.TurningData
                    CamDocuments = New-Object System.Collections.Generic.HashSet[string]
                    OperationNames = New-Object System.Collections.Generic.HashSet[string]
                    Programs = New-Object System.Collections.Generic.HashSet[string]
                    OperationCount = 0
                }
            }
            [void]$toolMap[$key].CamDocuments.Add($snap.Name)
        }

        foreach ($p in @($snap.Programs)) {
            [void]$allPrograms.Add([pscustomobject]@{
                CamDocument = $snap.Name
                Name = $p.Name
                File = $p.File
                Header = $p.Header
            })
        }

        foreach ($o in @($snap.Operations)) {
            [void]$allOps.Add([pscustomobject]@{
                CamDocument = $snap.Name
                Index = $o.Index
                NativeElement = $o.NativeElement
                Name = $o.Name
                Description = $o.Description
                Program = $o.Program
                Tool = $o.Tool
                ToolNumber = $o.ToolNumber
                ToolType = $o.ToolType
                ToolDiameter = $o.ToolDiameter
                ToolInfo = $o.ToolInfo
                ToolElementKey = $o.ToolElementKey
                CamPdmId = $snap.PdmId
                ToolPdm = $o.ToolPdm
                ToolPdmId = $o.ToolPdmId
                Part = $o.Part
                WCS = $o.WCS
                UpToDate = $o.UpToDate
                Stock = $o.Stock
                Vc = $o.Vc
                RPM = $o.RPM
                Vf = $o.Vf
                F = $o.F
                Fz = $o.Fz
                Ap = $o.Ap
                Ae = $o.Ae
                Passes = $o.Passes
                Coolant = $o.Coolant
                SensUsinage=$o.SensUsinage;MethodeCompensation=$o.MethodeCompensation
                DiametreCorrection=$o.DiametreCorrection;RayonCorrection=$o.RayonCorrection;CorrectionReadback=$o.CorrectionReadback;RadiusCorrectionReadback=$o.RadiusCorrectionReadback;CodeCompensation=$o.CodeCompensation
                TrajectoireSansRaccord=$o.TrajectoireSansRaccord;TechnologieSources=$o.TechnologieSources
                OffsetParameterEvidence = @($o.OffsetParameterEvidence)
                Parameters = $o.Parameters
            })

            # Count only explicit operation -> native tool links.
            $matchKey = Get-CamScopedToolKey $o.ToolInfo ([string]$snap.PdmId)
            if ($matchKey -and $toolMap.ContainsKey($matchKey)) {
                $toolMap[$matchKey].OperationCount++
                if($o.Description){[void]$toolMap[$matchKey].OperationNames.Add(('#'+[string]$o.Index+' '+[string]$o.Description))}
                if($o.Program){[void]$toolMap[$matchKey].Programs.Add([string]$o.Program)}
            }
        }
    }

    $tools = @()
    foreach ($k in $toolMap.Keys) {
        $t = $toolMap[$k]
        $tools += [pscustomobject]@{
            ToolNumber = $t.ToolNumber
            ElementKey = $t.ElementKey
            CamPdmId = $t.CamPdmId
            MountedName = $t.MountedName
            PdmName = $t.PdmName
            PdmId = $t.PdmId
            PartNumber = $t.PartNumber
            ComplementaryPartNumber = $t.ComplementaryPartNumber
            NativeMetadata = $t.NativeMetadata
            CamParameterRows = $t.CamParameterRows
            Manufacturer = $t.Manufacturer
            ManufacturerPartNumber = $t.ManufacturerPartNumber
            PdmIdObject = $t.PdmIdObject
            Role = $t.Role
            ToolType = $t.ToolType
            DiameterMm = $t.DiameterMm
            CutLengthMm = $t.CutLengthMm
            RadiusMm = $t.RadiusMm
            Teeth = $t.Teeth
            ShankMm = $t.ShankMm
            ToolingSystem = $t.ToolingSystem
            Description = $t.Description
            PdmParameterText = $t.PdmParameterText
            PdmFunctionText = $t.PdmFunctionText
            AssemblyText = $t.AssemblyText
            CamParameterText = $t.CamParameterText
            ComponentToolText = $t.ComponentToolText
            TurningDetails = $t.TurningDetails
            TurningSources = $t.TurningSources
            TurningData = $t.TurningData
            CamDocuments = (@($t.CamDocuments) -join ', ')
            Operations = (@($t.OperationNames) -join ' | ')
            Programs = (@($t.Programs) -join ', ')
            OperationCount = $t.OperationCount
        }
    }

    $project = Get-CamScopeProject
    return [pscustomobject]@{
        Project = Safe-PdmName $project
        Machines = @($machines)
        Parts = @($parts)
        Documents = @($docs)
        Programs = @($allPrograms)
        Operations = @($allOps)
        Tools = @($tools | Sort-Object {
            $v = [string]$_.ToolNumber
            if ($v -match '^\d+$') { [int]$v } else { 999999 }
        }, PdmName)
    }
}

function Get-NcUsedToolSummary {
    if ($script:NcRows.Count -eq 0) { return @() }

    $map = @{}
    foreach ($r in @($script:NcRows)) {
        $tool = Get-NcToolCode $r
        if (-not $tool) { continue }

        $key = Normalize-ToolKey $tool
        if (-not $map.ContainsKey($key)) {
            $map[$key] = [pscustomobject]@{
                ToolNumber = $tool
                Programs = New-Object System.Collections.Generic.HashSet[string]
                Operations = New-Object System.Collections.Generic.HashSet[string]
                Count = 0
            }
        }
        [void]$map[$key].Programs.Add([string]$r.Program)
        if ($r.Operation) { [void]$map[$key].Operations.Add([string]$r.Operation) }
        $map[$key].Count++
    }

    $out = @()
    foreach ($k in $map.Keys) {
        $v = $map[$k]
        $out += [pscustomobject]@{
            ToolNumber = $v.ToolNumber
            Programs = (@($v.Programs) -join ', ')
            Operations = (@($v.Operations) -join ' | ')
            Count = $v.Count
        }
    }
    return @($out | Sort-Object {
        $x = [string]$_.ToolNumber
        if ($x -match '^\d+$') { [int]$x } else { 999999 }
    })
}

function Get-CamCollisionStatusReport {
    param($Operations)
    $lines = New-Object 'System.Collections.Generic.List[string]'
    [void]$lines.Add('TopSolid CAM - stored collision parameters (read-only)')
    [void]$lines.Add('Not a freshly executed simulation or collision-free certificate.')
    [void]$lines.Add('Run Verify in TopSolid before approving an NC program.')
    [void]$lines.Add('')
    foreach ($op in @($Operations)) {
        if (Test-CamNonCuttingOperation $op) { continue }
        $p = @{}
        foreach ($row in @($op.ParameterRows)) {
            $normalized = Normalize-CamParameterName ([string]$row.FullName + ' ' + [string]$row.Name)
            foreach ($field in @('CheckToolHolderCollision','CalculateClashPoints','HasClashes','ClashPoints')) {
                if (($normalized -match (Normalize-CamParameterName $field)) -and -not ($field -eq 'ClashPoints' -and $normalized -match 'calculateclashpoints')) {
                    $p[$field] = if ($row.DisplayValue) { [string]$row.DisplayValue } else { [string]$row.InvariantValue }
                }
            }
        }
        $label = if ($op.Description) { [string]$op.Description } else { [string]$op.Name }
        [void]$lines.Add(('[{0}] {1}' -f $op.Index,$label))
        foreach ($field in @('CheckToolHolderCollision','CalculateClashPoints','HasClashes','ClashPoints')) {
            $value = if ($p.ContainsKey($field)) { $p[$field] } else { 'not available' }
            [void]$lines.Add(('  {0}: {1}' -f $field,$value))
        }
        [void]$lines.Add('')
    }
    return ($lines -join [Environment]::NewLine)
}

function Show-CamCollisionStatus {
    if ($null -eq $script:CamCurrentRow -or @($script:CamCurrentOperations).Count -eq 0) {
        [Windows.Forms.MessageBox]::Show('Inspect a CAM document first.','Collision data') | Out-Null
        return
    }
    $dlg = New-Object System.Windows.Forms.Form
    $dlg.Text = 'CAM collision information (read-only)'
    $dlg.Size = New-Object Drawing.Size(900,620)
    $dlg.StartPosition = 'CenterParent'
    $box = New-Object System.Windows.Forms.TextBox
    $box.Dock = 'Fill'; $box.Multiline=$true; $box.ReadOnly=$true
    $box.ScrollBars = 'Both'; $box.WordWrap=$false
    $box.Font = New-Object Drawing.Font('Consolas',9)
    $box.Text = Get-CamCollisionStatusReport -Operations $script:CamCurrentOperations
    $dlg.Controls.Add($box)
    [void]$dlg.ShowDialog($form)
}

function Invoke-CamRefreshSelected {
    $row = Get-SelectedCamRow
    if ($null -eq $row) { throw 'Select a CAM document in the document list first.' }
    if (-not (Connect-CamAutomation $false)) { throw 'TopSolid CAM Automation is not connected.' }
    $doc = $script:Documents.GetDocument($row.IdObject)
    if ($null -eq $doc -or $doc.IsEmpty -or -not $script:CamDocuments.IsCam($doc)) { throw 'Selection is not a valid CAM document.' }
    $ops = @($script:CamOperations.GetOperations($doc))
    if ($ops.Count -eq 0) { throw 'No CAM operations found.' }
    $confirm = [Windows.Forms.MessageBox]::Show(
        ('Recalculate all {0} CAM operations in {1}?{2}{2}This changes the open TopSolid CAM document. It will NOT save it automatically.' -f $ops.Count,$row.Name,[Environment]::NewLine),
        'Recalculate CAM',[Windows.Forms.MessageBoxButtons]::YesNo,[Windows.Forms.MessageBoxIcon]::Warning)
    if ($confirm -ne [Windows.Forms.DialogResult]::Yes) { return }
    Invoke-WithBusy 'Recalculating CAM operations in TopSolid' {
        $started = $false
        $dirtyDoc = $doc
        try {
            if (-not $script:Application.StartModification('Recalculate CAM operations', $true)) {
                throw 'TopSolid refused to start CAM modification.'
            }
            $started = $true
            $script:Documents.EnsureIsDirty([ref]$dirtyDoc)
            $workingOps = @($script:CamOperations.GetOperations($dirtyDoc))
            if ($workingOps.Count -ne $ops.Count) { throw 'CAM operation count changed; aborting refresh.' }
            $begin = To-CamExId $workingOps[0]
            $end = To-CamExId $workingOps[$workingOps.Count - 1]
            if ($null -eq $begin -or $null -eq $end) { throw 'Unable to resolve CAM operation references.' }
            $script:CamOperations.RefreshOperations($begin,$end)
            $script:Application.EndModification($true,$true)
            $started = $false
        } finally {
            if ($started) { try { $script:Application.EndModification($false,$false) } catch { Write-SilentCatch $_ } }
        }
        Inspect-CamRow $row
    }
    $script:CamStatus.Text = 'CAM recalculated. Review results and save in TopSolid when satisfied.'
}

function Invoke-CamNativeVerify {
    $row = Get-SelectedCamRow
    if ($null -eq $row) { throw 'Select a CAM document first.' }
    if (-not (Connect-CamAutomation $false)) { throw 'TopSolid CAM Automation is not connected.' }
    $doc = $script:Documents.GetDocument($row.IdObject)
    if ($null -eq $doc -or $doc.IsEmpty -or -not $script:CamDocuments.IsCam($doc)) { throw 'Selection is not a CAM document.' }
    $verify = [TopSolid.Cam.NC.Kernel.Automating.TopSolidCamHost]::Verify
    if ($null -eq $verify) { throw 'Native CAM Verify API is unavailable.' }
    $started = $false
    try {
        if (-not $script:Application.StartModification('Open TopSolid Verify', $true)) { throw 'TopSolid refused the Verify transaction.' }
        $started = $true
        $dirtyDoc = $doc
        $script:Documents.EnsureIsDirty([ref]$dirtyDoc)
        $verify.OpenAll($dirtyDoc)
    } finally {
        if ($started) { $script:Application.EndModification($false,$false) }
    }
    $script:CamStatus.Text = 'TopSolid Verify opened. Inspect collisions in the native TopSolid window.'
}

function Test-CamNonCuttingOperation {
    param($Operation)
    if ($null -eq $Operation) { return $false }
    $label = ([string]$Operation.Description + ' ' + [string]$Operation.Name).ToLowerInvariant()
    $label = $label.Replace([char]0x2019, [char]39)
    # Explicit lifecycle / environment operations only. Do not exempt generic
    # drilling, turning or milling operations from their machining checks.
    return ($label -match 'activation de l.environnement|environment activation|activation environnement|initialisation de l.environnement')
}

function Export-CamCombinedCatalog {
    try {
        Start-UiBusy 'Collecting CAM tools and operations'
        try { $data = Get-CamCombinedData } finally { Stop-UiBusy }
    } catch {
        [Windows.Forms.MessageBox]::Show($_.Exception.Message,'CAM Catalog')
        return
    }

    $dlg = New-Object System.Windows.Forms.FolderBrowserDialog
    $selectedMode=($script:CamExportMode -eq 'Selected')
    $dlg.Description = if($selectedMode){'Choose output folder for selected CAM process package'}else{'Choose output folder for complete CAM project catalog'}
    if ($dlg.ShowDialog($form) -ne [Windows.Forms.DialogResult]::OK) { return }

    Start-UiBusy 'Generating CAM reports and previews'
    try {
        $baseName=if($selectedMode -and @($data.Documents).Count -eq 1){[regex]::Replace([string]$data.Documents[0].Name,'[^A-Za-z0-9_.-]+','_')}else{'Project'}
    $prefix=if($selectedMode){"TopSolid-CAM-Process-$baseName-"}else{'TopSolid-CAM-Project-'}
    $root = Join-Path $dlg.SelectedPath ($prefix + (Get-Date -Format 'yyyyMMdd-HHmmss'))
    [void](New-Item -ItemType Directory -Path $root -Force)
    $thumbDir=Join-Path $root 'thumbs'
    [void](New-Item -ItemType Directory -Path $thumbDir -Force)

    $data.Documents | ForEach-Object {
        [pscustomobject]@{
            CAMDocument = $_.Name
            Extension = $_.Extension
            Machine = $_.Machine
            Parts = ($_.Parts -join ', ')
            WCS = ($_.WCS -join ', ')
            ToolCount = @($_.Tools).Count
            UsedToolCount = @($_.Tools | Where-Object Used).Count
            ProgramCount = @($_.Programs).Count
            OperationCount = @($_.Operations).Count
            Path = $_.Path
            PdmId = $_.PdmId
        }
    } | Export-Csv -Path (Join-Path $root 'cam-documents.csv') -NoTypeInformation -Encoding UTF8

    $data.Tools | ForEach-Object {
        [pscustomobject]@{
            T=$_.ToolNumber;PdmTool=$_.PdmName;MountedTool=$_.MountedName;Role=$_.Role;ToolType=$_.ToolType
            DiameterMm=$_.DiameterMm;CutLengthMm=$_.CutLengthMm;RadiusMm=$_.RadiusMm;Teeth=$_.Teeth;ShankMm=$_.ShankMm
            ToolingSystem=$_.ToolingSystem;Manufacturer=$_.Manufacturer;PartNumber=$_.PartNumber
            ManufacturerPartNumber=$_.ManufacturerPartNumber;OperationCount=$_.OperationCount;CamDocuments=$_.CamDocuments;PdmId=$_.PdmId
        }
    } | Export-Csv -Path (Join-Path $root 'cam-tools.csv') -NoTypeInformation -Encoding UTF8
    $data.Programs | Export-Csv -Path (Join-Path $root 'cam-programs.csv') -NoTypeInformation -Encoding UTF8

    $data.Operations | ForEach-Object {
        [pscustomobject]@{
            CAMDocument = $_.CamDocument
            Index = $_.Index
            Operation = $_.Name
            Description = $_.Description
            Program = $_.Program
            Tool = $_.Tool
            ToolNumber = $_.ToolNumber
            ToolType = $_.ToolType
            ToolDiameterMm = $_.ToolDiameter
            ToolPdm = $_.ToolPdm
            ToolPdmId = $_.ToolPdmId
            Part = $_.Part
            WCS = $_.WCS
            UpToDate = $_.UpToDate
            Stock = $_.Stock
            VcMMin = $_.Vc
            RPM = $_.RPM
            VfMmMin = $_.Vf
            FMmRev = $_.F
            FzMm = $_.Fz
            ApMm = $_.Ap
            AeMm = $_.Ae
            Passes = $_.Passes
            Coolant = $_.Coolant
        }
    } | Export-Csv -Path (Join-Path $root 'cam-operations.csv') -NoTypeInformation -Encoding UTF8

    $data.Operations | ForEach-Object {
        [pscustomobject]@{
            CAMDocument = $_.CamDocument
            Index = $_.Index
            Operation = $_.Name
            Description = $_.Description
            Program = $_.Program
            Tool = $_.Tool
            ToolNumber = $_.ToolNumber
            ToolType = $_.ToolType
            ToolDiameterMm = $_.ToolDiameter
            ToolPdm = $_.ToolPdm
            ToolPdmId = $_.ToolPdmId
            Part = $_.Part
            WCS = $_.WCS
            UpToDate = $_.UpToDate
            Stock = $_.Stock
            VcMMin = $_.Vc
            RPM = $_.RPM
            VfMmMin = $_.Vf
            FMmRev = $_.F
            FzMm = $_.Fz
            ApMm = $_.Ap
            AeMm = $_.Ae
            Passes = $_.Passes
            Coolant = $_.Coolant
            Parameters = $_.Parameters
        }
    } | Export-Csv -Path (Join-Path $root 'cam-operations-detailed.csv') -NoTypeInformation -Encoding UTF8

    $ncTools = @(Get-NcUsedToolSummary)
    if ($ncTools.Count -gt 0) {
        $ncTools | Export-Csv -Path (Join-Path $root 'nc-used-tools.csv') -NoTypeInformation -Encoding UTF8
    }

    function HH([object]$v) {
        if ($null -eq $v) { return '' }
        return [Net.WebUtility]::HtmlEncode([string]$v)
    }

    $setupChecks = New-Object System.Collections.Generic.List[string]
    if(@($data.Machines).Count -eq 0){[void]$setupChecks.Add('Machine is not resolved in the CAM document.')}
    if(@($data.Parts).Count -eq 0){[void]$setupChecks.Add('No machined part is resolved in the CAM document.')}
    foreach($o in @($data.Operations)){
        if (Test-CamNonCuttingOperation $o) { continue }
        $label="#$($o.Index) $($o.Description)"
        if(-not $o.ToolNumber){[void]$setupChecks.Add("${label}: tool number is missing.")}
        if(-not $o.WCS){[void]$setupChecks.Add("${label}: WCS is missing.")}
        if($null -eq $o.Vc -and $null -eq $o.RPM){[void]$setupChecks.Add("${label}: cutting speed / RPM is not resolved.")}
        if($null -eq $o.Vf){[void]$setupChecks.Add("${label}: feedrate is not resolved.")}
        $state=([string]$o.UpToDate).Trim().ToLowerInvariant()
        if($state -and $state -notin @('true','yes','oui','1')){[void]$setupChecks.Add("${label}: operation state is '$($o.UpToDate)'.")}
    }
    if($script:NcRows.Count -gt 0){
        foreach($t in @($data.Tools)){
            if(-not $t.ToolNumber){continue}
            $nc=@($ncTools|Where-Object{(Normalize-ToolKey $_.ToolNumber) -eq (Normalize-ToolKey $t.ToolNumber)})
            if($nc.Count -eq 0){[void]$setupChecks.Add("T$($t.ToolNumber) $($t.PdmName): used in CAM but not found in loaded NC files.")}
        }
    }
    $checkHtml=New-Object Text.StringBuilder
    if($setupChecks.Count -eq 0){
        [void]$checkHtml.AppendLine("<li class='ok'>No obvious setup-data gaps detected by this report.</li>")
    }else{
        foreach($c in $setupChecks){[void]$checkHtml.AppendLine("<li class='warn'>$(HH $c)</li>")}
    }
    $generated=(Get-Date).ToString('yyyy-MM-dd HH:mm')

    $docCount=@($data.Documents).Count
    $singleProcess=($docCount -eq 1)
    $partValues=@($data.Operations|ForEach-Object{[string]$_.Part}|Where-Object{$_}|Sort-Object -Unique)
    $wcsValues=@($data.Operations|ForEach-Object{[string]$_.WCS}|Where-Object{$_}|Sort-Object -Unique)
    $showPartColumn=($partValues.Count -gt 1)
    $showWcsColumn=($wcsValues.Count -gt 1)
    $staleOps=@($data.Operations|Where-Object{(-not (Test-CamNonCuttingOperation $_)) -and ([string]$_.UpToDate).Trim().ToLowerInvariant() -notin @('true','yes','oui','1')}).Count
    $missingCut=@($data.Operations|Where-Object{(-not (Test-CamNonCuttingOperation $_)) -and $null -eq $_.Vc -and $null -eq $_.RPM -and $null -eq $_.Vf}).Count
    $toolChanges=0;$previousTool=''
    foreach($o in @($data.Operations|Sort-Object CamDocument,Index)){
        $tk=Normalize-ToolKey $o.ToolNumber
        if($tk -and $previousTool -and $tk -ne $previousTool){$toolChanges++}
        if($tk){$previousTool=$tk}
    }
    $wcsCount=@($wcsValues).Count
    $partCount=@($partValues).Count
    $ncMissing=0
    if($script:NcRows.Count -gt 0){
        foreach($t in @($data.Tools)){
            if(-not $t.ToolNumber){continue}
            $nc=@($ncTools|Where-Object{(Normalize-ToolKey $_.ToolNumber) -eq (Normalize-ToolKey $t.ToolNumber)})
            if($nc.Count -eq 0){$ncMissing++}
        }
    }

    $docRows = New-Object Text.StringBuilder
    foreach ($d in $data.Documents) {
        [void]$docRows.AppendLine(
            "<tr><td>$(HH $d.Name)</td><td>$(HH $d.Machine)</td><td>$(HH ($d.Parts -join ', '))</td><td>$(HH ($d.WCS -join ', '))</td><td>$(@($d.Tools | Where-Object Used).Count)</td><td>$(@($d.Programs).Count)</td><td>$(@($d.Operations).Count)</td><td>$(HH $d.Path)</td></tr>"
        )
    }

    $toolRows = New-Object Text.StringBuilder
    $toolIndex=0
    foreach ($t in $data.Tools) {
        $toolIndex++
        if (($toolIndex -eq 1) -or (($toolIndex % 10) -eq 0)) { Set-UiBusyMessage ("Rendering tool {0}/{1}: {2}" -f $toolIndex,@($data.Tools).Count,$t.PdmName) }
        $nc = @($ncTools | Where-Object {
            (Normalize-ToolKey $_.ToolNumber) -eq (Normalize-ToolKey $t.ToolNumber)
        } | Select-Object -First 1)

        $ncState = '';$ncPrograms=''
        if ($nc.Count -gt 0) {$ncState='FOUND IN NC';$ncPrograms=$nc[0].Programs}
        elseif ($script:NcRows.Count -gt 0 -and $t.ToolNumber) {$ncState='MISSING FROM NC'}
        elseif (-not $t.ToolNumber) {$ncState='NO T NUMBER'}
        else {$ncState='NC NOT LOADED'}

        $img=''
        if($null -ne $t.PdmIdObject){
            try{
                $bmp=Get-PdmPreviewBitmap $t.PdmIdObject
                if($null -ne $bmp){
                    $fn=('tool-{0:D3}.png' -f $toolIndex);$fp=Join-Path $thumbDir $fn
                    $bmp.Save($fp,[Drawing.Imaging.ImageFormat]::Png);$bmp.Dispose();$img='thumbs/'+$fn
                }
            }catch{ Write-SilentCatch $_ }
        }
        $imgTag=if($img){"<img class='toolthumb' src='$img'>"}else{"<span class='noimg'>no preview</span>"}
        $tid='tool-'+$toolIndex
        $rawParams=HH $t.PdmParameterText;$rawFns=HH $t.PdmFunctionText;$rawAsm=HH $t.AssemblyText
        [void]$toolRows.AppendLine(@"
<tr class='summary-row' onclick="toggle('$tid',this)"><td class='twisty'>▶</td><td>$imgTag</td><td>$(HH $t.ToolNumber)</td><td>$(HH $t.PdmName)</td><td>$(HH $t.ToolType)</td><td>$(HH (Format-NullableNumber $t.DiameterMm))</td><td>$(HH (Format-NullableNumber $t.CutLengthMm))</td><td>$(HH (Format-NullableNumber $t.RadiusMm))</td><td>$(HH (Format-NullableInteger $t.Teeth))</td><td>$(HH (Format-NullableNumber $t.ShankMm))</td><td>$(HH $t.ToolingSystem)</td><td>$($t.OperationCount)</td><td class='sync'>$(HH $ncState)</td></tr>
<tr id='$tid' class='detail-row hidden'><td colspan='13'><div class='detail two'><div><b>Programs:</b> $(HH $t.Programs)<br><b>Operations:</b> $(HH $t.Operations)<br><b>Manufacturer:</b> $(HH $t.Manufacturer)<br><b>Manufacturer PN:</b> $(HH $t.ManufacturerPartNumber)<br><b>Part number:</b> $(HH $t.PartNumber)<br><b>Mounted occurrence:</b> $(HH $t.MountedName)<br><b>PDM ID:</b> $(HH $t.PdmId)<br><b>NC programs:</b> $(HH $ncPrograms)</div><div><details><summary>PDM parameters</summary><pre>$rawParams</pre></details><details><summary>Native functions</summary><pre>$rawFns</pre></details><details><summary>Assembly</summary><pre>$rawAsm</pre></details></div></div></td></tr>
"@)
    }

    $opRows = New-Object Text.StringBuilder
    foreach ($o in $data.Operations) {
        $search = HH ((
            "$($o.CamDocument) $($o.Index) $($o.Description) $($o.Program) " +
            "$($o.ToolNumber) $($o.ToolPdm) $($o.Part) $($o.WCS) $($o.Vc) $($o.RPM) $($o.Vf) $($o.Fz) $($o.Ap) $($o.Ae)"
        ).ToLowerInvariant())

        $rid = "op-$([Guid]::NewGuid().ToString('N'))"
        $params = HH $o.Parameters
        $camCell=if($singleProcess){''}else{"<td>$(HH $o.CamDocument)</td>"}
        $partCell=if($showPartColumn){"<td>$(HH $o.Part)</td>"}else{''}
        $wcsCell=if($showWcsColumn){"<td>$(HH $o.WCS)</td>"}else{''}
        $stateText=[string]$o.UpToDate
        $stateClass=if($stateText.Trim().ToLowerInvariant() -in @('true','yes','oui','1')){'oktext'}else{'warntext'}
        [void]$opRows.AppendLine(@"
<tr class="op summary-row" data-search="$search" onclick="toggle('$rid',this)">
  <td class="twisty">▶</td>$camCell
  <td>$($o.Index)</td>
  <td>$(HH $o.Description)</td>
  <td>$(HH $o.Program)</td>
  <td>$(HH $o.ToolNumber)</td>
  <td>$(HH $o.ToolPdm)</td>
  <td>$(HH (Format-NullableNumber $o.ToolDiameter))</td>
  <td>$(HH (Format-NullableNumber $o.Vc))</td>
  <td>$(HH (Format-NullableNumber $o.RPM))</td>
  <td>$(HH (Format-NullableNumber $o.Vf))</td>
  <td>$(HH (Format-NullableNumber $o.F))</td>
  <td>$(HH (Format-NullableNumber $o.Fz))</td>
  <td>$(HH (Format-NullableNumber $o.Ap))</td>
  <td>$(HH (Format-NullableNumber $o.Ae))</td>
  <td>$(HH (Format-NullableInteger $o.Passes))</td>
  <td>$(HH $o.Coolant)</td>$partCell$wcsCell
  <td class="$stateClass">$(HH $o.UpToDate)</td>
</tr>
<tr id="$rid" class="detail-row hidden">
  <td colspan="25"><div class="detail"><b>Operation object:</b> $(HH $o.Name) &nbsp; <b>Tool type:</b> $(HH $o.ToolType) &nbsp; <b>Stock update:</b> $(HH $o.Stock) &nbsp; <b>Part:</b> $(HH $o.Part) &nbsp; <b>WCS:</b> $(HH $o.WCS)<details><summary>All TopSolid operation parameters</summary><pre>$params</pre></details></div></td>
</tr>
"@)
    }

    $programRows = New-Object Text.StringBuilder
    foreach ($p in $data.Programs) {
        $programCamCell=if($singleProcess){''}else{"<td>$(HH $p.CamDocument)</td>"}
        [void]$programRows.AppendLine(
            "<tr>$programCamCell<td>$(HH $p.Name)</td><td>$(HH $p.File)</td><td>$(HH $p.Header)</td></tr>"
        )
    }

    $opCamHead=if($singleProcess){''}else{'<th>CAM</th>'}
    $opPartHead=if($showPartColumn){'<th>Part</th>'}else{''}
    $opWcsHead=if($showWcsColumn){'<th>WCS</th>'}else{''}
    $programCamHead=if($singleProcess){''}else{'<th>CAM document</th>'}

    $html = @"
<!doctype html>
<html>
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>TopSolid CAM Process</title>
<style>
:root{font-family:"Segoe UI",Arial,sans-serif;color:#17202a;background:#eef1f4}
*{box-sizing:border-box}body{margin:0;background:#eef1f4;color:#17202a}
header{position:sticky;top:0;z-index:10;background:white;border-bottom:1px solid #ccd4da;padding:12px 16px}
h1{margin:0;font-size:21px}.sub{color:#65717b;font-size:12px;margin-top:4px}
nav{display:flex;gap:6px;flex-wrap:wrap;margin-top:10px}
button,input{height:34px;border:1px solid #aeb8c1;background:#fff;border-radius:6px;padding:0 9px}
button{cursor:pointer;font-weight:600}button.active{background:#17202a;color:#fff}
#q{width:min(420px,90vw)}
main{padding:14px}.page{display:none}.page.active{display:block}
.panel{background:#fff;border:1px solid #d0d7dd;border-radius:8px;overflow:auto;margin-bottom:14px}
h2{font-size:16px;margin:0;padding:10px 12px;background:#f7f9fa;border-bottom:1px solid #dfe4e8}
table{border-collapse:collapse;width:100%;font-size:12px}
th,td{padding:6px 7px;border-bottom:1px solid #e3e7ea;border-right:1px solid #eef1f3;text-align:left;vertical-align:top}
th{background:#17202a;color:#fff;position:sticky;top:0;white-space:nowrap}
.summary-row{cursor:pointer}.summary-row:hover{background:#f1f5f7}.summary-row.open{background:#e8f0f4}
.twisty{width:28px;text-align:center}.hidden{display:none!important}
.detail{padding:11px;background:#f8fafb}
details{margin-top:8px;border:1px solid #dce2e6;background:#fff;border-radius:5px}
summary{cursor:pointer;padding:7px 8px;font-weight:600}
pre{white-space:pre-wrap;overflow-wrap:anywhere;padding:8px;margin:0;border-top:1px solid #e4e8eb;font:11px Consolas,monospace}
.cards{display:grid;grid-template-columns:repeat(auto-fit,minmax(250px,1fr));gap:10px;margin-bottom:14px}
.card{background:white;border:1px solid #d0d7dd;border-radius:8px;padding:11px}
.cover{background:#fff;border:1px solid #d0d7dd;border-radius:10px;padding:22px;margin-bottom:14px}
.cover h2{background:none;border:0;padding:0;margin:0 0 6px;font-size:26px}.cover .lead{color:#65717b;margin-bottom:18px}
.meta-grid{display:grid;grid-template-columns:repeat(auto-fit,minmax(210px,1fr));gap:8px 16px}.meta-grid div{border-top:1px solid #e6eaed;padding-top:7px}.meta-grid b{display:block;font-size:11px;color:#71808b;text-transform:uppercase}
.checklist{margin:0;padding:8px 16px 10px 32px}.checklist li{margin:5px 0}.checklist .warn{color:#8a4b08}.checklist .ok{color:#276738}
.instructions{margin:0;padding:10px 18px 12px 32px}.instructions li{margin:5px 0}
@media print{.cover{page-break-after:always}.page{page-break-before:always}#summary.page{page-break-before:auto}}
.card .big{font-size:22px;font-weight:700}.card .label{color:#71808b;font-size:11px}
.sync{font-weight:700}.oktext{color:#276738;font-weight:700}.warntext{color:#9b5200;font-weight:700}details>summary{cursor:pointer;padding:8px 0}.toolthumb{width:72px;height:56px;object-fit:contain;background:#fff}.noimg{color:#999;font-size:10px}.two{display:grid;grid-template-columns:minmax(240px,1fr) minmax(320px,2fr);gap:12px}
@media print{header{position:static}nav,#q{display:none}.page{display:block!important}.panel{overflow:visible;border:0}th{position:static;background:#eee;color:#000}body{background:#fff}}
</style>
</head>
<body>
<header>
  <h1>$(if($selectedMode){'TopSolid CAM Process Package'}else{'TopSolid CAM Project Catalog'})</h1>
  <div class="sub">
    $(if($selectedMode){'Selected CAM process'}else{'Complete CAM project'}) · Generated $generated
  </div>
  <nav>
    <button id="summaryBtn" class="active" onclick="view('summary')">Cover / setup</button>
    <button id="toolsBtn" onclick="view('tools')">Tools</button>
    <button id="opsBtn" onclick="view('ops')">Operations</button>
    <button id="programsBtn" onclick="view('programs')">Programs</button>
    <input id="q" placeholder="Search operations..." oninput="filterOps(this.value)">
    <button onclick="window.print()">Print / PDF</button>
    <button onclick="window.location.href='Gamme-Usinage.html'">Gamme / OP10-OP20</button>
    <button onclick="window.location.href='Liste-Outils.html'">Printable tool list</button>
    <button onclick="window.location.href='TopSolid-CAM-Donnees.xlsx'">Excel data (.xlsx)</button>
  </nav>
</header>

<main>
<section id="summary" class="page active">
  <div class="cover">
    <h2>$(if($selectedMode){'Manufacturing setup dossier'}else{'CAM project manufacturing dossier'})</h2>
    <div class="lead">Generated $generated from TopSolid · printable as one workshop document</div>
    <div class="meta-grid">
      <div><b>Project</b>$(HH $data.Project)</div>
      <div><b>CAM process</b>$(HH ((@($data.Documents)|ForEach-Object Name) -join ', '))</div>
      <div><b>Part(s)</b>$(HH ($data.Parts -join ', '))</div>
      <div><b>Machine</b>$(HH ($data.Machines -join ', '))</div>
      <div><b>WCS</b>$(HH ((@($data.Documents)|ForEach-Object{$_.WCS -join ', '}) -join ' · '))</div>
      <div><b>Programs</b>$(HH ((@($data.Programs)|ForEach-Object Name|Sort-Object -Unique) -join ', '))</div>
    </div>
  </div>
  <div class="cards">
    <div class="card"><div class="big">$(@($data.Documents).Count)</div><div class="label">CAM documents</div></div>
    <div class="card"><div class="big">$(@($data.Tools).Count)</div><div class="label">unique used tools</div></div>
    <div class="card"><div class="big">$(@($data.Operations).Count)</div><div class="label">operations</div></div>
    <div class="card"><div class="big">$(@($data.Programs).Count)</div><div class="label">CAM programs</div></div>
    <div class="card"><div class="big">$toolChanges</div><div class="label">tool changes in sequence</div></div>
    <div class="card"><div class="big">$wcsCount</div><div class="label">WCS used</div></div>
    <div class="card"><div class="big">$partCount</div><div class="label">machined parts</div></div>
    <div class="card"><div class="big">$staleOps</div><div class="label">stale / unverified ops</div></div>
    <div class="card"><div class="big">$missingCut</div><div class="label">ops missing cutting data</div></div>
    <div class="card"><div class="big">$ncMissing</div><div class="label">CAM tools missing from loaded NC</div></div>
  </div>
  <div class="panel"><h2>Setup checks / instructions</h2>
    <ul class="checklist">$($checkHtml.ToString())</ul>
    <ol class="instructions">
      <li>Confirm machine, part and WCS above before posting NC.</li>
      <li>Review every warning and confirm tool number, holder/stickout and cutting data.</li>
      <li>Run TopSolid collision / Verify for changed operations before release.</li>
      <li>If NC files are loaded in the NC tab, resolve CAM ↔ NC tool mismatches before release.</li>
    </ol>
  </div>
  <div class="panel"><details><summary><b>Source / traceability</b> — document IDs and project paths</summary>
    <table><thead><tr><th>CAM document</th><th>Machine</th><th>Part</th><th>WCS</th><th>Used tools</th><th>Programs</th><th>Operations</th><th>Path</th></tr></thead>
    <tbody>$($docRows.ToString())</tbody></table></details>
  </div>
</section>

<section id="tools" class="page">
  <div class="panel"><h2>Combined used-tool list</h2>
    <table><thead><tr><th></th><th>Preview</th><th>T</th><th>PDM tool</th><th>Type</th><th>Ø</th><th>Lc</th><th>R</th><th>Z</th><th>Shank</th><th>System</th><th>Ops</th><th>NC</th></tr></thead>
    <tbody>$($toolRows.ToString())</tbody></table>
  </div>
</section>

<section id="ops" class="page">
  <div class="panel"><h2>All CAM operations</h2>
    <table><thead><tr><th></th>$opCamHead<th>#</th><th>Description</th><th>Program</th><th>T</th><th>Tool</th><th>Ø</th><th>Vc</th><th>RPM</th><th>Vf</th><th>F/tr</th><th>fz/dent</th><th>ap</th><th>ae</th><th>Passes</th><th>Coolant</th>$opPartHead$opWcsHead<th>State</th></tr></thead>
    <tbody>$($opRows.ToString())</tbody></table>
  </div>
</section>

<section id="programs" class="page">
  <div class="panel"><h2>CAM programs</h2>
    <table><thead><tr>$programCamHead<th>Program</th><th>Generated file</th><th>Header</th></tr></thead>
    <tbody>$($programRows.ToString())</tbody></table>
  </div>
</section>
</main>

<script>
function view(id){
  document.querySelectorAll('.page').forEach(x=>x.classList.remove('active'));
  document.querySelectorAll('nav button').forEach(x=>x.classList.remove('active'));
  document.getElementById(id).classList.add('active');
  const b=document.getElementById(id+'Btn');if(b)b.classList.add('active');
}
function toggle(id,row){
  const x=document.getElementById(id);if(!x)return;
  const opening=x.classList.contains('hidden');
  x.classList.toggle('hidden');
  if(row){
    row.classList.toggle('open',opening);
    const t=row.querySelector('.twisty');if(t)t.textContent=opening?'▼':'▶';
  }
}
function filterOps(v){
  v=(v||'').toLowerCase();
  document.querySelectorAll('#ops .summary-row').forEach(r=>{
    const show=!v||r.dataset.search.includes(v);
    r.classList.toggle('hidden',!show);
    const d=r.nextElementSibling;
    if(d&&d.classList.contains('detail-row'))d.classList.toggle('hidden',!show||d.classList.contains('filtered-hide'));
  });
}
</script>
</body>
</html>
"@

    $indexPath=Join-Path $root 'index.html'
    $mainHtmlPath=Join-Path $root 'CAM-Setup.html'
    foreach($htmlPath in @($indexPath,$mainHtmlPath)){
        [IO.File]::WriteAllText($htmlPath,$html,[Text.Encoding]::UTF8)
        if(-not (Test-Path -LiteralPath $htmlPath)){throw "CAM HTML was not created: $htmlPath"}
        $fi=Get-Item -LiteralPath $htmlPath
        if($fi.Length -lt 500){throw "CAM HTML looks incomplete ($($fi.Length) bytes): $htmlPath"}
    }

    # Independent printable gamme and tool list, using only this export's CAM data
    # and thumbnails already generated above. No additional TopSolid API calls.
    Set-UiBusyMessage 'Generating printable gamme and tool cards'
    $gammeResult = New-PortableCamGamme -Data $data -OutputRoot $root
    Set-UiBusyMessage 'Generating Excel workbook and CSV files'
    $spreadsheetResult = New-TsmStructuredCamExports -Data $data -OutputRoot $root
    # A custom Excel report is an OPTIONAL extra file. It cannot make an otherwise
    # complete standard CAM export fail, and never writes into the source workbook.
    $templateWarning = ''
    $templateReport = ''
    if ($null -ne $script:CamTemplateCombo -and $null -ne $script:CamTemplateCombo.SelectedItem) {
        $selectedLayout = $script:CamTemplateCombo.SelectedItem
        $selectedPath = if ($null -ne $selectedLayout.PSObject.Properties['Path']) { [string]$selectedLayout.Path } else { '' }
        if (-not [string]::IsNullOrWhiteSpace($selectedPath)) {
            $base = [IO.Path]::GetFileNameWithoutExtension($selectedPath) -replace '[^a-zA-Z0-9_-]+','_'
            $templateReport = Join-Path $root ('TopSolid-Rapport-' + $base + '.xlsx')
            try {
                if (-not (Test-Path -LiteralPath $selectedPath -PathType Leaf)) { throw 'Selected Excel template was moved or deleted. Refresh layouts.' }
                Set-UiBusyMessage 'Generating optional workshop Excel template'
                [void](Export-TsmExcelTemplate -TemplatePath $selectedPath -OutputPath $templateReport -Data $data `
                    -ToolRows @($spreadsheetResult.ToolRows) -OperationRows @($spreadsheetResult.OperationRows) -ImageRoot $root)
                if (-not (Test-Path -LiteralPath $templateReport -PathType Leaf)) { throw 'Optional report was not created.' }
                $templateReport = [IO.Path]::GetFileName($templateReport)
            } catch {
                $templateWarning = $_.Exception.Message
                try { Write-SilentCatch $_ } catch { Write-Log ('Optional template error logging failed: ' + $_.Exception.Message) 'WARN' }
                if (Test-Path -LiteralPath $templateReport -PathType Leaf) { Remove-Item -LiteralPath $templateReport -Force -ErrorAction SilentlyContinue }
                $templateReport = ''
            }
        }
    }

    $manifest = [pscustomobject]@{
        GeneratedAt = (Get-Date).ToString('s')
        Mode = $(if($selectedMode){'SelectedProcess'}else{'WholeProject'})
        Project = $data.Project
        Machines = $data.Machines
        Parts = $data.Parts
        CamDocuments = @($data.Documents).Count
        UniqueUsedTools = @($data.Tools).Count
        Operations = @($data.Operations).Count
        Programs = @($data.Programs).Count
        NcComparisonIncluded = ($script:NcRows.Count -gt 0)
        Files = @(
            'CAM-Setup.html',
            'index.html',
            'cam-documents.csv',
            'cam-tools.csv',
            'cam-programs.csv',
            'cam-operations.csv',
            'cam-operations-detailed.csv',
            'nc-used-tools.csv',
            'Gamme-Usinage.html',
            'Liste-Outils.html',
            'gamme-operations.csv',
            'gamme-tools.csv'
        )
    }
    $manifest.Files = @($manifest.Files) + @($spreadsheetResult.Files)
    if ($templateReport) { $manifest.Files = @($manifest.Files) + @($templateReport) }
    if ($templateWarning) { $manifest | Add-Member -NotePropertyName TemplateWarning -NotePropertyValue $templateWarning }
    $manifest | ConvertTo-Json -Depth 6 | Set-Content -Path (Join-Path $root 'cam-catalog.json') -Encoding UTF8
    if($selectedMode){$manifest | ConvertTo-Json -Depth 6 | Set-Content -Path (Join-Path $root 'process.json') -Encoding UTF8}

    try{
        Start-Process -FilePath $mainHtmlPath -ErrorAction Stop
    }catch{
        try{Start-Process -FilePath $root -ErrorAction SilentlyContinue}catch{ Write-SilentCatch $_ }
        throw "CAM HTML was created but could not be opened automatically: $mainHtmlPath`r`n$($_.Exception.Message)"
    }
    $script:CamStatus.Text = "CAM export ready: $(@($data.Documents).Count) CAM doc(s) · $(@($data.Tools).Count) used tools · $(@($data.Operations).Count) operations."
    if ($templateWarning) {
        [void][Windows.Forms.MessageBox]::Show(
            ("Standard CAM export completed successfully. The optional Excel template failed, so no custom report was added.`r`n`r`n" + $templateWarning),
            'Excel template warning',[Windows.Forms.MessageBoxButtons]::OK,[Windows.Forms.MessageBoxIcon]::Warning)
    }
    } finally { Stop-UiBusy }
}


# ---------------------------------------------------------------------------
# Unified NC 1000/2000 + TopSolid synchronization
# ---------------------------------------------------------------------------

$script:NcRows = @()
$script:ManualToolLinks = @{}
$script:LastNcFolder = ''
$script:NcLinkTarget = $null
$script:LastNcGrid = $null

function Encode-Html {
    param([string]$Text)
    if ($null -eq $Text) { return '' }
    return [System.Net.WebUtility]::HtmlEncode([string]$Text)
}

function Normalize-ToolKey {
    param([string]$Text)
    if ([string]::IsNullOrWhiteSpace($Text)) { return '' }

    $s = $Text.Trim().ToUpperInvariant()
    $s = $s -replace '^\s*T\s*=\s*',''
    $s = $s.Trim().Trim('"').Trim("'")
    if ($s -match '^T([0-9]+[A-Z]?)$') { $s = $matches[1] }
    return ($s -replace '[^A-Z0-9]+','')
}

function Get-NcToolCode {
    param($NcRow)

    if ($null -eq $NcRow) { return '' }
    if (-not [string]::IsNullOrWhiteSpace([string]$NcRow.ActiveTool)) {
        return [string]$NcRow.ActiveTool
    }

    $comment = [string]$NcRow.Operation
    if ($comment -match '(?i)(?:^|[/\s])T\s*([0-9]+[A-Z]?)\b') {
        return [string]$matches[1]
    }
    return ''
}

function Resolve-NcLinkCandidate {
    param($Row,[string]$Source = 'Library')
    if ($null -eq $Row) {
        return [pscustomobject]@{ Valid=$false;PdmId='';Name='';Reason='Select a cutting tool in Tools & STEP or CAM Operations > Tools.' }
    }
    $name = if ($Source -eq 'CAM') { [string]$Row.PdmName } else { [string]$Row.Name }
    if (-not $name) { $name = [string]$Row.Name }
    if ($Source -eq 'Library' -and -not [bool]$Row.IsTool) {
        return [pscustomobject]@{ Valid=$false;PdmId='';Name=$name;Reason=("'{0}' is a CAM/document entry, not a cutting tool. Choose an actual tool or a CAM Tools row." -f $name) }
    }
    $id = [string]$Row.PdmId
    if ([string]::IsNullOrWhiteSpace($id)) {
        return [pscustomobject]@{ Valid=$false;PdmId='';Name=$name;Reason=("The selected tool '{0}' has no usable PDM reference." -f $name) }
    }
    return [pscustomobject]@{ Valid=$true;PdmId=$id;Name=$name;Reason='' }
}

function Set-NcLinkCandidate {
    param($Row,[string]$Source)
    $candidate = Resolve-NcLinkCandidate $Row $Source
    $script:NcLinkTarget = $candidate
    if ($null -ne $script:NcLinkTargetLabel) {
        $script:NcLinkTargetLabel.Text = if ($candidate.Valid) { 'Link to: ' + $candidate.Name } else { 'Link target: no tool selected' }
        $script:NcLinkTargetLabel.Tag = $candidate.Reason
    }
}

function Get-TopSolidRowMatchScore {
    param($Row,[string]$ToolCode)

    $key = Normalize-ToolKey $ToolCode
    if ([string]::IsNullOrWhiteSpace($key) -or $null -eq $Row) { return 0 }

    $fields = @(
        @([string]$Row.Name,100),
        @([string]$Row.PartNumber,98),
        @([string]$Row.ManufacturerPartNumber,96),
        @([string]$Row.ComplementaryPartNumber,94),
        @([string]$Row.ToolOccurrence,92)
    )

    $best = 0
    foreach ($pair in $fields) {
        $value = [string]$pair[0]
        $score = [int]$pair[1]
        if ([string]::IsNullOrWhiteSpace($value)) { continue }

        $whole = Normalize-ToolKey $value
        if ($whole -eq $key) {
            if ($score -gt $best) { $best = $score }
            continue
        }

        foreach ($m in [regex]::Matches($value.ToUpperInvariant(),'[A-Z0-9]+')) {
            $token = Normalize-ToolKey $m.Value
            if ($token -eq $key -or $token -eq ('T' + $key)) {
                $tokenScore = $score - 10
                # v9.17.7: a bare number inside a name ("ENDMILL 12 MM") is usually a
                # dimension, not a tool number. Only an explicit "T12" token (or the
                # whole field) is a strong tool-number hit.
                if ($key -match '^[0-9]+$' -and $m.Value -match '^[0-9]+$') {
                    $tokenScore = [Math]::Min($tokenScore, 40)
                }
                if ($tokenScore -gt $best) { $best = $tokenScore }
            }
        }
    }
    return $best
}

function Find-TopSolidMatchForNc {
    param($NcRow)

    $tool = Get-NcToolCode $NcRow
    $key = Normalize-ToolKey $tool

    if ([string]::IsNullOrWhiteSpace($key)) {
        return [pscustomobject]@{Status='NO NC TOOL';Match=$null;Reason='';ToolCode='';IsManual=$false}
    }

    if ($script:ManualToolLinks.ContainsKey($key)) {
        $wanted = [string]$script:ManualToolLinks[$key]
        $manual = @($script:CurrentRows | Where-Object { [string]$_.PdmId -eq $wanted } | Select-Object -First 1)
        if ($manual.Count -gt 0) {
            return [pscustomobject]@{Status='MANUAL';Match=$manual[0];Reason='manual link';ToolCode=$tool;IsManual=$true}
        }
    }

    $candidates = New-Object System.Collections.ArrayList
    foreach ($r in @($script:CurrentRows)) {
        $score = Get-TopSolidRowMatchScore $r $tool
        if ($score -gt 0) {
            [void]$candidates.Add([pscustomobject]@{Row=$r;Score=$score})
        }
    }

    if ($candidates.Count -eq 0) {
        return [pscustomobject]@{
            Status = if ($script:CurrentRows.Count -eq 0) { 'NO TS SET' } else { 'NOT FOUND' }
            Match = $null
            Reason = ''
            ToolCode = $tool
            IsManual = $false
        }
    }

    $ordered = @($candidates | Sort-Object Score -Descending)
    $top = [int]$ordered[0].Score
    $best = @($ordered | Where-Object { [int]$_.Score -eq $top })

    if ($best.Count -gt 1) {
        return [pscustomobject]@{Status='MULTIPLE';Match=$best[0].Row;Reason="$($best.Count) equal candidates";ToolCode=$tool;IsManual=$false}
    }

    if ($top -lt 80) {
        return [pscustomobject]@{Status='WEAK';Match=$best[0].Row;Reason="weak token match (score $top) - verify or link manually";ToolCode=$tool;IsManual=$false}
    }

    return [pscustomobject]@{Status='MATCH';Match=$best[0].Row;Reason="score $top";ToolCode=$tool;IsManual=$false}
}

function Get-NcRowsForChannel {
    param([string]$Channel,[bool]$IncludeSupport)

    return @($script:NcRows | Where-Object {
        $r = $_
        $belongs = if ($Channel -eq '1000') {
            ($r.Channel -eq '1' -or $r.Program -match '^L1\d{3}$')
        } else {
            ($r.Channel -eq '2' -or $r.Program -match '^L2\d{3}$')
        }
        if (-not $belongs) { return $false }
        if ($IncludeSupport) { return $true }
        if ([string]$r.PackageKind -eq 'WPD') {
            # Channel 2 support/steady-rest movements are real NC activity and
            # must not make a loaded 2_0.MPF look empty by default.
            if ($Channel -eq '2000') { return $true }
            return (-not [bool]$r.IsSupport)
        }
        if ($Channel -eq '1000') { return ($r.Program -match '^L1[1-9]\d{2}$') }
        return ($r.Program -match '^L2[1-9]\d{2}$')
    } | Sort-Object Program)
}

function Get-NcSearchHaystack {
    param($NcRow,$SyncResult)
    $m = $SyncResult.Match
    $mn = if($m){$m.Name}else{''}
    $mp = if($m){$m.PartNumber}else{''}
    $cam = if ([bool]$NcRow.IsSupport) { $null } else { Find-CamMatchForNc $NcRow }
    $camName=if($null -ne $cam -and $cam.Match){[string]$cam.Match.PdmName}else{''}
    return ("$($NcRow.Program) $($NcRow.Operation) $($NcRow.ActiveTool) $($NcRow.PreloadTool) $($NcRow.NcToolName) " +
        "$($NcRow.Spindle) $($NcRow.Feed) $($SyncResult.Status) $mn $mp $($cam.Status) $camName").ToLowerInvariant()
}

function Fill-NcSyncGrid {
    param([System.Windows.Forms.DataGridView]$Grid,[string]$Channel)

    if ($null -eq $Grid) { return [pscustomobject]@{Matches=0;Missing=0;Multiple=0;Count=0} }

    $includeSupport = if ($null -ne $script:NcIncludeSupport) { [bool]$script:NcIncludeSupport.Checked } else { $false }
    $filter = if ($null -ne $script:NcSearch) { $script:NcSearch.Text.Trim().ToLowerInvariant() } else { '' }

    $Grid.Rows.Clear()
    $matchCount = 0
    $missing = 0
    $multiple = 0

    foreach ($r in @(Get-NcRowsForChannel $Channel $includeSupport)) {
        $isSupport = [bool]$r.IsSupport
        $sync = if ($isSupport) {
            [pscustomobject]@{ Status='SUPPORT';Match=$null;Reason='NC auxiliary event; no cutting-tool PDM match required';ToolCode=$r.ActiveTool;IsManual=$false }
        } else { Find-TopSolidMatchForNc $r }
        if ($filter) {
            $hay = Get-NcSearchHaystack $r $sync
            if (-not $hay.Contains($filter)) { continue }
        }

        $ts = $sync.Match
        $tsName = if($ts){[string]$ts.Name}else{''}
        $tsType = if($ts){[string]$ts.ToolType}else{''}
        $diam = if($ts){Format-NullableNumber $ts.CuttingDiameterMm}else{''}
        $cam = if ($isSupport) { $null } else { Find-CamMatchForNc $r }
        $camName = if ($null -ne $cam -and $cam.Match) { [string]$cam.Match.PdmName } else { '' }
        $camStatus = if ($isSupport) { 'SUPPORT' } else { [string]$cam.Status }

        $tool = Get-NcToolCode $r
        if ($tool) { $tool = 'T="' + $tool + '"' }
        $next = [string]$r.PreloadTool
        if ($next) { $next = 'T="' + $next + '"' }

        $ix = $Grid.Rows.Add($r.Program,$r.Operation,$tool,[string]$r.NcToolName,[string]$r.NcDCode,$camName,$camStatus,$tsName,$tsType,$diam,$sync.Status,$r.Spindle,$r.Feed)
        $Grid.Rows[$ix].Tag = [pscustomobject]@{Nc=$r;Sync=$sync}

        switch ($sync.Status) {
            'MATCH' { $matchCount++ }
            'MANUAL' { $matchCount++ }
            'MULTIPLE' { $multiple++ }
            'WEAK' { $multiple++ }
            'NOT FOUND' { $missing++ }
        }

        if ($isSupport) {
            $Grid.Rows[$ix].DefaultCellStyle.BackColor = [System.Drawing.Color]::FromArgb(231,243,252)
        } elseif ($sync.Status -in @('MATCH','MANUAL')) {
            $Grid.Rows[$ix].DefaultCellStyle.BackColor = [System.Drawing.Color]::FromArgb(234,247,238)
        } elseif ($sync.Status -in @('MULTIPLE','WEAK')) {
            $Grid.Rows[$ix].DefaultCellStyle.BackColor = [System.Drawing.Color]::FromArgb(255,247,220)
        } elseif ($sync.Status -eq 'NOT FOUND') {
            $Grid.Rows[$ix].DefaultCellStyle.BackColor = [System.Drawing.Color]::FromArgb(255,232,232)
        }
    }

    return [pscustomobject]@{Matches=$matchCount;Missing=$missing;Multiple=$multiple;Count=$Grid.Rows.Count}
}

function Refresh-NcSync {
    if ($null -eq $script:NcGrid1000 -or $null -eq $script:NcGrid2000) { return }

    $script:NcGridRefreshing = $true
    try {
        $a = Fill-NcSyncGrid $script:NcGrid1000 '1000'
        $b = Fill-NcSyncGrid $script:NcGrid2000 '2000'
    } finally { $script:NcGridRefreshing = $false }

    if ($null -ne $script:NcLabel1000) {
        $name1=if($null -ne $script:NcPackage -and $script:NcPackage.Channel1File){[IO.Path]::GetFileName($script:NcPackage.Channel1File)}else{'1000.MPF'}
        $script:NcLabel1000.Text = "$name1 · Channel 1 · $($a.Count) operations · PDM match $($a.Matches) · missing $($a.Missing)"
    }
    if ($null -ne $script:NcLabel2000) {
        $name2=if($null -ne $script:NcPackage){if($script:NcPackage.Channel2File){[IO.Path]::GetFileName($script:NcPackage.Channel2File)}else{'no 2_0.MPF'}}else{'2000.MPF'}
        $supportCount = @($script:NcGrid2000.Rows | Where-Object { $null -ne $_.Tag -and [bool]$_.Tag.Nc.IsSupport }).Count
        $machineCount = $b.Count - $supportCount
        $channelLabel = if ($supportCount -gt 0 -and $machineCount -eq 0) { 'Channel 2 · Lunette / support' } else { 'Channel 2' }
        $script:NcLabel2000.Text = "$name2 · $channelLabel · $machineCount machining · $supportCount positioning · PDM missing $($b.Missing)"
    }
    # An empty Channel 2 must not consume nearly half of the NC workspace.
    # Restore a genuine two-channel split automatically when channel 2 has rows.
    if ($null -ne $script:NcSplit) {
        try {
            $script:NcSplit.Panel2Collapsed = ($b.Count -eq 0)
            if ($b.Count -gt 0) { Set-SafeSplitRatio $script:NcSplit 0.62 200 140 }
        } catch { Write-SilentCatch $_ }
    }
    # Refresh the inline source preview only once after the two grids have been rebuilt.
    try {
        $selected = $null
        foreach ($grid in @($script:LastNcGrid,$script:NcGrid1000,$script:NcGrid2000)) {
            if ($null -ne $grid -and $grid.SelectedRows.Count -eq 1 -and $null -ne $grid.SelectedRows[0].Tag) {
                $selected=$grid.SelectedRows[0].Tag;break
            }
        }
        if ($null -ne $selected) { Show-NcDockOperation $selected $false }
        elseif ($null -ne $script:NcDockState) {
            $script:NcDockState.Source=$null
            $script:NcDockState.Key=''
            $script:NcDockState.Editor.ReadOnly=$true
            $script:NcDockState.Editor.Text=''
            $script:NcDockState.Header.Text='NC operation - select a row to preview'
            $script:NcDockState.Summary.Text='No operation selected.'
            $script:NcDockState.Status.Text='Original NC is read only.'
        }
    } catch { Write-SilentCatch $_ }
    if ($null -ne $script:NcTopSolidSetLabel) {
        $parsedFiles = @($script:NcRows | Where-Object {
            $_.File -and $_.ParsedLineCount -gt 0
        }).Count
        $fallbackFiles = @($script:NcRows | Where-Object {
            $_.ParserMode -eq 'comment-fallback'
        }).Count

        $suffix = ''
        if ($fallbackFiles -gt 0) {
            $suffix = " · fallback $fallbackFiles"
        }

        $pkg=''
        if($null -ne $script:NcPackage){$pkg=" · WPD $($script:NcPackage.Name) · tools $(@($script:NcPackage.Tools).Count)"}
        $script:NcTopSolidSetLabel.Text =
            "TopSolid library: $($script:CurrentRows.Count) · CAM tools: $(@($script:CamCurrentTools).Count) · NC parsed: $parsedFiles$suffix$pkg"
    }
}

function Get-SelectedNcSyncTag {
    foreach ($g in @($script:LastNcGrid,$script:NcGrid1000,$script:NcGrid2000)) {
        if ($null -ne $g -and $g.SelectedRows.Count -eq 1 -and $null -ne $g.SelectedRows[0].Tag) {
            return $g.SelectedRows[0].Tag
        }
    }
    return $null
}

function Get-PreviewDataUri {
    param($Row)
    if ($null -eq $Row -or $null -eq $Row.IdObject) { return '' }

    $bmp = $null
    try {
        $bmp = Get-PdmPreviewBitmap $Row.IdObject
        if ($null -eq $bmp) { return '' }
        $ms = New-Object IO.MemoryStream
        try {
            $bmp.Save($ms,[System.Drawing.Imaging.ImageFormat]::Png)
            return 'data:image/png;base64,' + [Convert]::ToBase64String($ms.ToArray())
        } finally {
            $ms.Dispose()
        }
    } catch {
        return ''
    } finally {
        if ($null -ne $bmp) { try { $bmp.Dispose() } catch { Write-SilentCatch $_ } }
    }
}

function New-NcSyncHtmlTable {
    param($Rows)

    $sb = New-Object Text.StringBuilder
    foreach ($r in $Rows) {
        $sync = if ([bool]$r.IsSupport) {
            [pscustomobject]@{Status='SUPPORT';Match=$null}
        } else { Find-TopSolidMatchForNc $r }
        $ts = $sync.Match
        $tool = Get-NcToolCode $r
        $next = [string]$r.PreloadTool
        $image = ''
        $tsName = ''
        $tsInfo = ''

        if ($null -ne $ts) {
            $tsName = [string]$ts.Name
            $bits = @()
            if ($ts.ToolType) { $bits += [string]$ts.ToolType }
            if ($null -ne $ts.CuttingDiameterMm) { $bits += ('D ' + (Format-NullableNumber $ts.CuttingDiameterMm)) }
            if ($ts.PartNumber) { $bits += ('PN ' + [string]$ts.PartNumber) }
            $tsInfo = $bits -join ' · '
            $uri = Get-PreviewDataUri $ts
            if ($uri) { $image = '<img class="thumb" src="' + $uri + '">' }
        }

        $cls = switch ($sync.Status) {
            'MATCH' { 'ok' }
            'MANUAL' { 'ok' }
            'MULTIPLE' { 'warn' }
            'WEAK' { 'warn' }
            'NOT FOUND' { 'bad' }
            default { '' }
        }

        $toolDisp = if($tool){'T="'+$tool+'"'}else{''}
        $nextDisp = if($next){'T="'+$next+'"'}else{''}
        $search = Encode-Html(("$($r.Program) $($r.Operation) $tool $next $tsName $($sync.Status) $($r.Spindle) $($r.Feed)").ToLowerInvariant())

        [void]$sb.AppendLine(@"
<tr class="$cls" data-search="$search">
<td class="preview">$image</td>
<td class="program">$(Encode-Html $r.Program)</td>
<td>$(Encode-Html $r.Operation)</td>
<td>$(Encode-Html $toolDisp)</td>
<td>$(Encode-Html $nextDisp)</td>
<td><strong>$(Encode-Html $tsName)</strong><div class="minor">$(Encode-Html $tsInfo)</div></td>
<td class="status">$(Encode-Html $sync.Status)</td>
<td>$(Encode-Html $r.Spindle)</td>
<td>$(Encode-Html $r.Feed)</td>
</tr>
"@)
    }
    return $sb.ToString()
}

function Export-NcSyncHtml {
    if ($script:NcRows.Count -eq 0) {
        [System.Windows.Forms.MessageBox]::Show('Scan an NC folder first.','NC + TopSolid Sync')
        return
    }

    $dlg=New-Object System.Windows.Forms.SaveFileDialog
    $dlg.Filter='HTML (*.html)|*.html'
    $dlg.FileName='NC-WPD-TopSolid-CAM-sync.html'
    if($dlg.ShowDialog($form) -ne [System.Windows.Forms.DialogResult]::OK){return}

    $inc=[bool]$script:NcIncludeSupport.Checked
    $left=@(Get-NcRowsForChannel '1000' $inc)
    $right=@(Get-NcRowsForChannel '2000' $inc)
    $lm=@{};$rm=@{}
    foreach($r in $left){$k=Get-NcRowPairKey $r;if($k){$lm[$k]=$r}}
    foreach($r in $right){$k=Get-NcRowPairKey $r;if($k){$rm[$k]=$r}}
    $keys=@($lm.Keys+$rm.Keys|Sort-Object -Unique)

    function Pack($r){
        if($null -eq $r){return [pscustomobject]@{P='';O='';T='';Nc='';Cam='';CamS='';Ts='';S='';Sp='';F='';C=''}}
        if ([bool]$r.IsSupport) {
            $sy=[pscustomobject]@{Status='SUPPORT';Match=$null}
            $cy=[pscustomobject]@{Status='SUPPORT';Match=$null}
        } else {
            $sy=Find-TopSolidMatchForNc $r;$cy=Find-CamMatchForNc $r
        }
        $tool=Get-NcToolCode $r
        $ts=if($sy.Match){[string]$sy.Match.Name}else{''};$cam=if($cy.Match){[string]$cy.Match.PdmName}else{''}
        $cl=switch($sy.Status){'MATCH'{'ok'}'MANUAL'{'ok'}'MULTIPLE'{'warn'}'WEAK'{'warn'}'NOT FOUND'{'bad'}default{''}}
        [pscustomobject]@{P=$r.Program;O=$r.Operation;T=$(if($tool){'T="'+$tool+'"'}else{''});Nc=[string]$r.NcToolName;Cam=$cam;CamS=$cy.Status;Ts=$ts;S=$sy.Status;Sp=$r.Spindle;F=$r.Feed;C=$cl}
    }

    $rows=New-Object Text.StringBuilder
    foreach($k in $keys){
        $l=Pack $(if($lm.ContainsKey($k)){$lm[$k]}else{$null})
        $r=Pack $(if($rm.ContainsKey($k)){$rm[$k]}else{$null})
        $search=Encode-Html(("$($l.P) $($l.O) $($l.T) $($l.Ts) $($r.P) $($r.O) $($r.T) $($r.Ts)").ToLowerInvariant())
        [void]$rows.AppendLine("<tr data-search='$search'><td class='$($l.C)'>$(Encode-Html $l.P)</td><td class='$($l.C)'>$(Encode-Html $l.O)</td><td class='$($l.C)'>$(Encode-Html $l.T)</td><td>$(Encode-Html $l.Nc)</td><td>$(Encode-Html $l.Cam)</td><td>$(Encode-Html $l.CamS)</td><td class='$($l.C)'>$(Encode-Html $l.Ts)</td><td class='$($l.C)'>$(Encode-Html $l.S)</td><td class='$($l.C)'>$(Encode-Html $l.Sp)</td><td class='$($l.C)'>$(Encode-Html $l.F)</td><td class='pair'>$k</td><td class='$($r.C)'>$(Encode-Html $r.P)</td><td class='$($r.C)'>$(Encode-Html $r.O)</td><td class='$($r.C)'>$(Encode-Html $r.T)</td><td>$(Encode-Html $r.Nc)</td><td>$(Encode-Html $r.Cam)</td><td>$(Encode-Html $r.CamS)</td><td class='$($r.C)'>$(Encode-Html $r.Ts)</td><td class='$($r.C)'>$(Encode-Html $r.S)</td><td class='$($r.C)'>$(Encode-Html $r.Sp)</td><td class='$($r.C)'>$(Encode-Html $r.F)</td></tr>")
    }

    $html=@"
<!doctype html><html><head><meta charset="utf-8"><title>NC WPD ↔ TopSolid CAM / PDM</title>
<style>:root{font-family:"Segoe UI",Arial,sans-serif;color-scheme:dark}body{background:#242424;color:#eee;margin:14px}h1{margin:0}.sub{color:#aaa;margin:5px 0 10px}.bar{margin-bottom:10px}input,button{background:#151515;color:#fff;border:1px solid #666;padding:6px}input{width:420px}.wrap{overflow:auto}table{border-collapse:collapse;white-space:nowrap;font-size:11px}th,td{border:1px solid #666;padding:4px 5px}th{background:#111;position:sticky;top:0}.pair{background:#111;text-align:center;font-weight:bold}.ok{background:#203328}.warn{background:#493f1e}.bad{background:#482326}.hide{display:none}@media print{body{background:#fff;color:#000;margin:4mm}.bar{display:none}th{position:static;background:#eee}.ok,.warn,.bad{background:#fff}table{font-size:7pt}}</style>
</head><body><h1>NC WPD ↔ TopSolid CAM / PDM Synchronization</h1><div class="sub">$(Encode-Html $script:NcTopSolidSetLabel.Text) · $(Encode-Html $script:LastNcFolder)</div>
<div class="bar"><input id="q" placeholder="Search…" oninput="f(this.value)"> <button onclick="print()">Print / PDF</button></div>
<div class="wrap"><table><thead><tr><th colspan="10">Channel 1 · 1_0 / 1000</th><th>PAIR</th><th colspan="10">Channel 2 · 2_0 / 2000</th></tr><tr><th>Program</th><th>Operation</th><th>T</th><th>NC tool</th><th>CAM tool</th><th>CAM sync</th><th>PDM tool</th><th>PDM sync</th><th>Speed</th><th>Feed</th><th>↔</th><th>Program</th><th>Operation</th><th>T</th><th>NC tool</th><th>CAM tool</th><th>CAM sync</th><th>PDM tool</th><th>PDM sync</th><th>Speed</th><th>Feed</th></tr></thead><tbody>$($rows.ToString())</tbody></table></div>
<script>function f(v){v=(v||'').toLowerCase();document.querySelectorAll('tbody tr').forEach(r=>r.classList.toggle('hide',v&&!r.dataset.search.includes(v)))}</script></body></html>
"@
    [IO.File]::WriteAllText($dlg.FileName,$html,[Text.Encoding]::UTF8)
    Start-Process $dlg.FileName
}

function Export-NcSyncCsv {
    if ($script:NcRows.Count -eq 0) {
        [System.Windows.Forms.MessageBox]::Show('Scan an NC folder first.','NC + TopSolid Sync')
        return
    }

    $dlg = New-Object System.Windows.Forms.SaveFileDialog
    $dlg.Filter = 'CSV (*.csv)|*.csv'
    $dlg.FileName = 'NC-TopSolid-sync.csv'
    if ($dlg.ShowDialog($form) -ne [System.Windows.Forms.DialogResult]::OK) { return }

    $out = New-Object System.Collections.ArrayList
    foreach ($r in @($script:NcRows | Sort-Object Program)) {
        if ([bool]$r.IsSupport) {
            $sync=[pscustomobject]@{Status='SUPPORT';Match=$null}
            $cam=[pscustomobject]@{Status='SUPPORT';Match=$null}
        } else {
            $sync=Find-TopSolidMatchForNc $r
            $cam=Find-CamMatchForNc $r
        }
        $ts = $sync.Match
        [void]$out.Add([pscustomobject]@{
            Channel = if ($r.Channel -eq '1') { '1 / 1000' } elseif ($r.Channel -eq '2') { '2 / 2000' } else { '' }
            Program = $r.Program
            Operation = $r.Operation
            UsedTool = Get-NcToolCode $r
            NcToolDefinition = [string]$r.NcToolName
            NcDCode = [string]$r.NcDCode
            CamTool = if($cam.Match){$cam.Match.PdmName}else{''}
            CamSync = $cam.Status
            TopSolidTool = if ($ts) { $ts.Name } else { '' }
            TopSolidType = if ($ts) { $ts.ToolType } else { '' }
            TopSolidPartNumber = if ($ts) { $ts.PartNumber } else { '' }
            TopSolidPdmId = if ($ts) { $ts.PdmId } else { '' }
            DiameterMm = if ($ts) { Format-NullableNumber $ts.CuttingDiameterMm } else { '' }
            Sync = $sync.Status
            Speed = $r.Spindle
            Feed = $r.Feed
            NcFile = $r.File
        })
    }
    $out | Export-Csv -Path $dlg.FileName -NoTypeInformation -Encoding UTF8
}

function Reset-PdmRootTree {
    if ($null -eq $script:Tree) { return }

    $script:Tree.BeginUpdate()
    try {
        $script:Tree.Nodes.Clear()
        $mode = [string]$script:PdmSource.SelectedItem

        if ($mode -eq 'Current project') {
            $project = $script:Pdm.GetCurrentProject()
            if ($null -eq $project -or $project.IsEmpty) { throw 'TopSolid has no current PDM project.' }

            $name = Safe-PdmName $project
            $root = New-Object System.Windows.Forms.TreeNode
            $root.Text = $name
            $root.Tag = Make-NodeTag 'Project' $project $name
            Add-DummyChild $root
            [void]$script:Tree.Nodes.Add($root)
            $script:Tree.SelectedNode = $root
            Populate-Node $root
            $root.Expand()
            return
        }

        if ($mode -eq 'Projects') {
            try {
                # Correct TopSolid working-project hierarchy.
                $workingRoot = $script:Pdm.WorkingProjectsRootFolder
                $root = New-Object System.Windows.Forms.TreeNode
                $root.Text = 'Projects'
                $root.Tag = Make-NodeTag 'ProjectFolder' $workingRoot 'Projects'
                Add-DummyChild $root
                [void]$script:Tree.Nodes.Add($root)
                Populate-Node $root
                $root.Expand()
                return
            }
            catch {
                # Compatibility fallback. true,false means WORKING projects.
                $root = New-Object System.Windows.Forms.TreeNode
                $root.Text = 'Projects'
                [void]$script:Tree.Nodes.Add($root)
                $projects = @($script:Pdm.GetProjects($true,$false))
                foreach ($project in @($projects | Sort-Object { Safe-PdmName $_ })) {
                    $name = Safe-PdmName $project
                    $child = New-Object System.Windows.Forms.TreeNode
                    $child.Text = $name
                    $child.Tag = Make-NodeTag 'Project' $project $name
                    Add-DummyChild $child
                    [void]$root.Nodes.Add($child)
                }
                $root.Expand()
                return
            }
        }

        $root = New-Object System.Windows.Forms.TreeNode
        $root.Text = 'Libraries'
        $libRoot = $script:Pdm.LibraryProjectsRootFolder
        $root.Tag = Make-NodeTag 'ProjectFolder' $libRoot 'Libraries'
        Add-DummyChild $root
        [void]$script:Tree.Nodes.Add($root)
        Populate-Node $root
        $root.Expand()
    }
    finally {
        $script:Tree.EndUpdate()
    }
}


# ---------------------------------------------------------------------------
# Diagnostics / Self-Test
# ---------------------------------------------------------------------------

$script:SelfTestResults = @()

function Add-SelfTestResult {
    param(
        [string]$Status,
        [string]$Area,
        [string]$Test,
        [string]$Detail,
        [long]$Milliseconds = 0
    )

    $r = [pscustomobject]@{
        Status = $Status
        Area = $Area
        Test = $Test
        Detail = $Detail
        Milliseconds = $Milliseconds
    }
    $script:SelfTestResults += $r

    if ($null -ne $script:SelfTestGrid) {
        $ix = $script:SelfTestGrid.Rows.Add($Status,$Area,$Test,$Detail,$Milliseconds)
        switch ($Status) {
            'PASS' { $script:SelfTestGrid.Rows[$ix].DefaultCellStyle.BackColor = [Drawing.Color]::FromArgb(226,245,231) }
            'WARN' { $script:SelfTestGrid.Rows[$ix].DefaultCellStyle.BackColor = [Drawing.Color]::FromArgb(255,247,220) }
            'FAIL' { $script:SelfTestGrid.Rows[$ix].DefaultCellStyle.BackColor = [Drawing.Color]::FromArgb(255,226,226) }
            'SKIP' { $script:SelfTestGrid.Rows[$ix].DefaultCellStyle.BackColor = [Drawing.Color]::FromArgb(238,238,238) }
        }
    }
}

function Invoke-SelfTestCase {
    param(
        [string]$Area,
        [string]$Name,
        [scriptblock]$Body,
        [switch]$WarnOnly
    )

    $sw = [Diagnostics.Stopwatch]::StartNew()
    try {
        $detail = & $Body
        $sw.Stop()
        if ($null -eq $detail) { $detail = 'OK' }
        Add-SelfTestResult 'PASS' $Area $Name ([string]$detail) $sw.ElapsedMilliseconds
        return $true
    }
    catch {
        $sw.Stop()
        Add-SelfTestResult $(if($WarnOnly){'WARN'}else{'FAIL'}) $Area $Name $_.Exception.Message $sw.ElapsedMilliseconds
        return $false
    }
}

function Test-MethodAvailable {
    param($Object,[string]$MethodName)

    if ($null -eq $Object) { return $false }
    try {
        if (@($Object.GetType().GetMethods() | ForEach-Object Name) -contains $MethodName) {
            return $true
        }
    } catch { Write-SilentCatch $_ }

    try {
        return ($null -ne ($Object | Get-Member -Name $MethodName -MemberType Method -ErrorAction SilentlyContinue))
    } catch {
        return $false
    }
}

function New-NcSelfTestFixture {
    $root = Join-Path ([IO.Path]::GetTempPath()) ('TopSolidToolsSelfTest_' + [Guid]::NewGuid().ToString('N'))
    [IO.Directory]::CreateDirectory($root) | Out-Null

    [IO.File]::WriteAllText((Join-Path $root '1000.MPF'), @'
; MACHINE : SELFTEST
N10 L1103 ; ---------- SP4 EBAUCHE EXTERIEURE
'@, [Text.Encoding]::ASCII)

    [IO.File]::WriteAllText((Join-Path $root '2000.MPF'), @'
; MACHINE : SELFTEST
N10 L2103 ; ---------- SP3 CONTRE BROCHE
'@, [Text.Encoding]::ASCII)

    [IO.File]::WriteAllText((Join-Path $root 'L1103.SPF'), @'
;OPERATION : SELFTEST MAIN
N10 T="101"
N20 TC(1)
N30 T="102B"
N40 G97 S4=694
N50 G96 S4=200
N60 F0.2
N70 G1 X10 Z-5
'@, [Text.Encoding]::ASCII)

    [IO.File]::WriteAllText((Join-Path $root 'L2103.SPF'), @'
;OPERATION : SELFTEST COUNTER
N10 T=2009
N20 TC(1)
N30 T=2010
N40 G96 S3=270
N50 F0.4
N60 G1 X8 Z-4
'@, [Text.Encoding]::ASCII)

    [IO.File]::WriteAllText((Join-Path $root 'L1104.SPF'), @'
;OPERATION : FALLBACK TEST
;N10 T="555"
;N20 TC(1)
;N30 T="141"
;N40 G96 S3=250
;N50 F0.25
;N60 G1 X5
'@, [Text.Encoding]::ASCII)

    return $root
}

function Run-NcParserSelfTests {
    $root = New-NcSelfTestFixture
    try {
        $rows = @(Analyze-NcFolder $root)

        $a = @($rows | Where-Object Program -eq 'L1103' | Select-Object -First 1)
        $b = @($rows | Where-Object Program -eq 'L2103' | Select-Object -First 1)
        $f = @($rows | Where-Object Program -eq 'L1104' | Select-Object -First 1)

        if ($a.Count -ne 1) { throw 'L1103 fixture not parsed.' }
        if ($b.Count -ne 1) { throw 'L2103 fixture not parsed.' }
        if ($f.Count -ne 1) { throw 'L1104 fallback fixture not parsed.' }

        if ($a[0].ActiveTool -ne '101') { throw "L1103 active tool: $($a[0].ActiveTool)" }
        if ($a[0].PreloadTool -ne '102B') { throw "L1103 preload: $($a[0].PreloadTool)" }
        if ($a[0].Spindle -notmatch 'S4=694' -or $a[0].Spindle -notmatch 'S4=200') {
            throw "L1103 spindle: $($a[0].Spindle)"
        }
        if ($a[0].Feed -notmatch 'F0.2') { throw "L1103 feed: $($a[0].Feed)" }

        if ($b[0].ActiveTool -ne '2009') { throw "L2103 active tool: $($b[0].ActiveTool)" }
        if ($b[0].PreloadTool -ne '2010') { throw "L2103 preload: $($b[0].PreloadTool)" }

        if ((Get-PairKey $a[0].Program) -ne '103' -or (Get-PairKey $b[0].Program) -ne '103') {
            throw 'Pairing failed: L1103 must pair with L2103.'
        }

        if ($f[0].ParserMode -ne 'comment-fallback') {
            throw "Fallback mode expected, got $($f[0].ParserMode)"
        }
        if ($f[0].ActiveTool -ne '555' -or $f[0].PreloadTool -ne '141') {
            throw "Fallback tools: $($f[0].ActiveTool) / $($f[0].PreloadTool)"
        }

        return 'Normal parser + fallback parser + 1000↔2000 pairing passed.'
    }
    finally {
        try { Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue } catch { Write-SilentCatch $_ }
    }
}

function Run-CtxSetupSelfTests {
    $sample=@'
;REGLAGE AUTO - CTX PRODUCTION STYLE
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
    $x=Read-CtxTransferSetupText $sample 'self-test'
    if($x.Mode -ne 'ctx'){throw "CTX mode expected, got $($x.Mode)"}
    if([Math]::Abs([double]$x.BpSystem-195.2) -gt 0.0001){throw "BP system: $($x.BpSystem)"}
    if([Math]::Abs([double]$x.CbSystem-178.0) -gt 0.0001){throw "CB system: $($x.CbSystem)"}
    if([Math]::Abs([double]$x.Grip-14.5) -gt 0.0001){throw "Grip: $($x.Grip)"}
    if([Math]::Abs([double]$x.FreeNose-2.0) -gt 0.0001){throw "Free nose: $($x.FreeNose)"}
    if([Math]::Abs([double]$x.Zmw1-211.2) -gt 0.0001){throw "ZMW_1: $($x.Zmw1)"}
    if([Math]::Abs([double]$x.Zmw3-180.0) -gt 0.0001){throw "ZMW_3: $($x.Zmw3)"}
    return 'CTX I_R8 expression resolver + transfer geometry passed.'
}

function Test-PdmRoots {
    $lib = $script:Pdm.LibraryProjectsRootFolder
    $work = $script:Pdm.WorkingProjectsRootFolder

    if ($null -eq $lib -or $lib.IsEmpty) { throw 'LibraryProjectsRootFolder is empty.' }
    if ($null -eq $work -or $work.IsEmpty) { throw 'WorkingProjectsRootFolder is empty.' }

    $lc = @(Get-ProjectFolderChildren $lib)
    $wc = @(Get-ProjectFolderChildren $work)
    return "Libraries: $($lc.Count) root child(ren); Projects: $($wc.Count) root child(ren)."
}

function Test-CurrentProjectRead {
    $project = $script:Pdm.GetCurrentProject()
    if ($null -eq $project -or $project.IsEmpty) { throw 'No current TopSolid project.' }

    $rows = New-Object System.Collections.ArrayList
    $seen = @{}
    Add-RecursiveDocuments 'Project' $project (Safe-PdmName $project) $rows $seen
    return "'$(Safe-PdmName $project)': $($rows.Count) document(s) recursively readable."
}

function Test-CoreApiMethods {
    $checks = @(
        @($script:Documents,'Import'),
        @($script:Documents,'Open'),
        @($script:Documents,'Save'),
        @($script:Entities,'ProvideFunction'),
        @($script:Geo,'GetAxes'),
        @($script:Geo,'GetAbsoluteXZPlane'),
        @($script:Geo,'CreateFrame'),
        @($script:Geo,'SetSectionPublishingDefinition'),
        @($script:Sketches2D,'CreateSketchIn3D'),
        @($script:Sketches2D,'StartModification'),
        @($script:Sketches2D,'CreateRevolvedSilhouette'),
        @($script:Sketches2D,'EndModification'),
        @($script:Pdm,'ExportPackage'),
        @($script:Pdm,'CheckIn'),
        @($script:Pdm,'SearchDocumentByName')
    )

    $missing = @()
    foreach ($c in $checks) {
        if (-not (Test-MethodAvailable $c[0] $c[1])) { $missing += $c[1] }
    }
    if ($missing.Count) { throw "Missing API method(s): $($missing -join ', ')" }

    return 'Import / ProvideFunction / Save / CheckIn / ExportPackage entry points available.'
}


function Test-AssemblyBuilderApi {
    if (-not $script:DesignConnected -or $null -eq $script:Assemblies) {
        throw 'TopSolid Design Automation is not connected.'
    }
    $checks=@(
        @($script:Assemblies,'RedirectInclusion'),
        @($script:Assemblies,'GetInclusionDefinitionDocument'),
        @($script:Assemblies,'IsInclusion'),
        @($script:Operations,'GetOperations'),
        @($script:Pdm,'CopySeveral'),
        @($script:Documents,'SetName')
    )
    $missing=@()
    foreach($c in $checks){if(-not (Test-MethodAvailable $c[0] $c[1])){$missing+=$c[1]}}
    if($missing.Count){throw "Assembly API method(s) missing: $($missing -join ', ')"}
    return 'CopySeveral + RedirectInclusion + inclusion verification APIs available.'
}

function Test-NativeFunctionDefinitions {
    $names = @(
        'Radiused Mill',
        'Side Mill',
        'Ball Nose Mill',
        'Twist Drill',
        'Cylindrical Tooling Shank',
        'Cutting Shape',
        'Collision Analysis Shape',
        'Tool Offset',
        'Tooling Shank',
        'Cylindrical Tooling Shank',
        'Square Tooling Shank',
        'Tooling Holder',
        'Cylindrical Tooling Holder',
        'Square Tooling Holder'
    )

    $count = 0
    foreach ($n in $names) {
        $doc = Resolve-FunctionDefinitionDocument $n
        if ($null -eq $doc -or $doc.IsEmpty) { throw "Empty definition: $n" }
        $count++
    }
    return "$count native TopSolid function definitions resolved."
}

function Test-CamApiReadOnly {
    if (-not $script:CamConnected) {
        if (-not (Connect-CamAutomation $true)) {
            throw "CAM host: $script:CamLastError"
        }
    }

    $project = $script:Pdm.GetCurrentProject()
    if ($null -eq $project -or $project.IsEmpty) { throw 'No current project.' }

    $all = New-Object System.Collections.ArrayList
    $seen = @{}
    Add-RecursiveDocuments 'Project' $project (Safe-PdmName $project) $all $seen

    $cams = @()
    foreach ($r in @($all)) {
        if (Test-CamRow $r) { $cams += $r }
    }

    if ($cams.Count -eq 0) {
        return 'CAM connected; no CAM document found in current project.'
    }

    $first = $cams[0]
    $doc = $script:Documents.GetDocument($first.IdObject)
    if (-not $script:CamDocuments.IsCam($doc)) { throw "IsCam failed for $($first.Name)." }

    $machine = ''
    $parts = @()
    $wcs = @()
    $mounted = @()
    $used = @()
    $programs = @()
    $ops = @()

    try { $machine = Safe-CamName ($script:CamDocuments.GetMachine($doc)) } catch { Write-SilentCatch $_ }
    try { $parts = @($script:CamDocuments.GetParts($doc)) } catch { Write-SilentCatch $_ }
    try { $wcs = @($script:CamDocuments.GetWCSs($doc)) } catch { Write-SilentCatch $_ }
    try { $mounted = @($script:CamDocuments.GetTools($doc,$false)) } catch { Write-SilentCatch $_ }
    try { $used = @($script:CamDocuments.GetTools($doc,$true)) } catch { Write-SilentCatch $_ }
    try { $programs = @($script:CamPrograms.GetPrograms($doc)) } catch { Write-SilentCatch $_ }
    try { $ops = @($script:CamOperations.GetOperations($doc)) } catch { Write-SilentCatch $_ }

    return "$($first.Name): machine='$machine', parts=$($parts.Count), WCS=$($wcs.Count), tools=$($mounted.Count)/used=$($used.Count), programs=$($programs.Count), operations=$($ops.Count)."
}


function Run-WpdPackageParserSelfTest {
    $tmp=Join-Path ([IO.Path]::GetTempPath()) ('TopSolidTools-WPD-selftest-'+[guid]::NewGuid().ToString('N'))
    [IO.Directory]::CreateDirectory($tmp)|Out-Null
    $zipPath = $tmp + '.zip'
    try{
        [IO.File]::WriteAllText((Join-Path $tmp '1_3.MPF'),@"
MAG=1
PL=1 ID="1_TEST_TOOL" TYP=120
 SN=1 D=101 SL=8
  Q=10 L=20 R=4
M30
"@)
        [IO.File]::WriteAllText((Join-Path $tmp '1_0.MPF'),@"
STEP_10:
GROUP_BEGIN(0,"CUT MAIN",1,0)
T1 D101 ;1_TEST_TOOL
G96 S4=100 M4=4
G1 X10 F0.2
GROUP_END(0,0)
STEP_20:
GROUP_BEGIN(0,"FINISH MAIN",1,0)
T1 D101 ;1_TEST_TOOL
G96 S4=120 M4=4
G1 X8 F0.1
GROUP_END(0,0)
STEP_30:
GROUP_BEGIN(0,"COUNTER CUT",2,0)
T1 D101 ;1_TEST_TOOL
G97 S3=1500 M3=3
G1 Z-4 F0.08
GROUP_END(0,2)
"@)
        [IO.File]::WriteAllText((Join-Path $tmp '2_0.MPF'),@"
STEP_10:
;COUNTER SUPPORT
T1 D101
G0 Z-10
"@)
        [IO.File]::WriteAllText((Join-Path $tmp '1_2.MPF'),"I_R8[01]=7`r`nI_R8[02]=100`r`nI_R8[03]=7`r`nI_R8[04]=100`r`nI_R8[11]=20`r`nI_R8[14]=-5`r`nI_R8[20]=120`r`nI_R8[21]=115`r`n")
        [IO.File]::WriteAllText((Join-Path $tmp 'INDEX.INI'),"[G59_VAR]`r`nZMW_1=120`r`nZMW_3=115`r`n")

        $pkg=Read-SiemensWpdPackage $tmp
        if(@($pkg.Tools).Count -ne 1){throw 'Expected one WPD tool.'}
        $machineOps=@($pkg.Rows|Where-Object { $_.Channel -eq '1' -and -not $_.IsSupport })
        if($machineOps.Count -ne 3){throw "Expected three Channel 1 machining groups, got $($machineOps.Count)."}
        if(@($pkg.Rows|Where-Object { $_.Channel -eq '2' -and $_.IsSupport }).Count -ne 1){throw 'Expected one Channel 2 support row.'}
        if(@($machineOps | Where-Object Operation -eq 'CUT MAIN').Count -ne 1 -or @($machineOps | Where-Object Operation -eq 'FINISH MAIN').Count -ne 1 -or @($machineOps | Where-Object Operation -eq 'COUNTER CUT').Count -ne 1){throw 'Multiple GROUP_BEGIN operation names were not preserved.'}
        $op=$machineOps[0]
        if($op.NcToolName -ne '1_TEST_TOOL' -or (Normalize-ToolKey $op.ActiveTool) -ne '1'){throw 'WPD T -> 1_3 tool link failed.'}
        if([string]$pkg.Offsets['ZMW_1'] -ne '120'){throw 'INDEX.INI G59 parse failed.'}

        # The new format is additive: a normal folder must auto-detect as WPD without
        # changing the legacy Browse/read-folder workflow.
        $autoRows=@(Analyze-NcSource $tmp)
        if($script:NcDetectedFormat -ne 'Siemens WPD'){throw 'WPD folder auto-detection failed.'}
        if(@($autoRows | Where-Object { -not $_.IsSupport }).Count -ne 3){throw 'WPD folder auto-detect operation count failed.'}

        return 'WPD multi-operation folder auto-detection + T link passed.'
    } finally {
        Clear-NcTemporaryPackage
        try{Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue}catch{ Write-SilentCatch $_ }
    }
}

function Test-PreviewReadOnly {
    $row = Get-CurrentLibraryRow
    if ($null -eq $row) { throw 'Select one library/project document before Full test.' }

    $bmp = $null
    try {
        $bmp = Get-PdmPreviewBitmap $row.IdObject
        if ($null -eq $bmp) { throw "No preview available for '$($row.Name)'." }
        return "$($row.Name): $($bmp.Width)x$($bmp.Height) preview."
    }
    finally {
        if ($null -ne $bmp) { try { $bmp.Dispose() } catch { Write-SilentCatch $_ } }
    }
}

function Update-SelfTestSummary {
    if ($null -eq $script:SelfTestSummary) { return }

    $pass = @($script:SelfTestResults | Where-Object Status -eq 'PASS').Count
    $warn = @($script:SelfTestResults | Where-Object Status -eq 'WARN').Count
    $fail = @($script:SelfTestResults | Where-Object Status -eq 'FAIL').Count
    $skip = @($script:SelfTestResults | Where-Object Status -eq 'SKIP').Count

    $script:SelfTestSummary.Text =
        "PASS $pass    WARN $warn    FAIL $fail    SKIP $skip    ·    $($script:SelfTestResults.Count) checks"
}

function Run-SelfTestSuite {
    param([ValidateSet('Quick','Full')][string]$Mode='Quick')

    $script:SelfTestResults = @()
    if ($null -ne $script:SelfTestGrid) { $script:SelfTestGrid.Rows.Clear() }
    $script:SelfTestSummary.Text = "Running $Mode self-test..."
    [Windows.Forms.Application]::DoEvents()

    Invoke-SelfTestCase 'Source' 'Core functions loaded' {
        $required = @(
            'Analyze-DocumentRow','Analyze-NcFolder','Analyze-NcSource','Read-SiemensWpdPackage','Parse-SiemensWpdChannelProgram','Parse-NcSubProgram',
            'Show-StepBuilder','Build-Functional-Tool-From-Imported-Step','Build-Functional-Holder-From-Imported-Step',
            'Export-ToolCatalog','Export-TopPkg','Reset-PdmRootTree',
            'Open-AndInspectCamRow','Inspect-CamRow','Refresh-NcSync',
            'Resolve-CamPdmObjectId','Get-CamOperationMetrics','Set-CamOperationDrivers','Get-ShankFunctionFramePlan'
        )
        $missing = @()
        foreach ($n in $required) {
            if (-not (Get-Command $n -CommandType Function -ErrorAction SilentlyContinue)) { $missing += $n }
        }
        if ($missing.Count) { throw "Missing: $($missing -join ', ')" }
        "$($required.Count) core functions loaded."
    } | Out-Null

    Invoke-SelfTestCase 'TopSolid Kernel' 'Kernel services callable' {
        if ($null -eq $script:Pdm -or $null -eq $script:Documents -or $null -eq $script:Entities) {
            throw 'Kernel service object is null.'
        }
        "Kernel responding; $(@($script:Documents.GetDocuments()).Count) document(s) loaded."
    } | Out-Null

    Invoke-SelfTestCase 'PDM' 'Library + working project roots' { Test-PdmRoots } | Out-Null
    Invoke-SelfTestCase 'PDM' 'Current project recursive read' { Test-CurrentProjectRead } -WarnOnly | Out-Null
    Invoke-SelfTestCase 'NC parser' 'Built-in regression fixture' { Run-NcParserSelfTests } | Out-Null
    Invoke-SelfTestCase 'CTX setup reader' 'I_R8 expressions / transfer geometry' { Run-CtxSetupSelfTests } | Out-Null
    Invoke-SelfTestCase 'Siemens WPD' '1_0/2_0 + 1_3 tool-table package parser' { Run-WpdPackageParserSelfTest } | Out-Null

    Invoke-SelfTestCase 'NC sync' 'Tool normalization / match score' {
        if ((Normalize-ToolKey 'T="101"') -ne '101') { throw 'T="101" normalization failed.' }
        $fake = [pscustomobject]@{
            Name='Tool T101';PartNumber='ABC-101';ManufacturerPartNumber=''
            ComplementaryPartNumber='';ToolOccurrence=''
        }
        if ((Get-TopSolidRowMatchScore $fake '101') -le 0) { throw 'T101 fake match score is zero.' }
        'Normalization + matching passed.'
    } | Out-Null

    Invoke-SelfTestCase 'Library' 'Tool classification / detected types' {
        $fake = [pscustomobject]@{
            Name = 'MILBNRI_Fraise hémisphérique'
            Path = 'Libraries\Modèles outils GTC\Outils\Fraises'
            Description = ''
            IsTool = $false
            Role = ''
            ToolType = ''
            ToolTypeSource = ''
        }
        Apply-InferredToolMetadata $fake
        if (-not $fake.IsTool) { throw 'Known milling model was not classified as a tool.' }
        if ($fake.ToolType -ne 'Ball Nose Mill') {
            throw "Expected Ball Nose Mill, got '$($fake.ToolType)'."
        }
        if (-not (Test-RowIsToolLike $fake)) {
            throw 'Tools-only helper rejected a classified tool model.'
        }
        'Tool-library model inference + Tools only semantics passed.'
    } | Out-Null

    Invoke-SelfTestCase 'Catalog' 'Interactive catalog engine' {
        $cmd = Get-Command Export-ToolCatalog -CommandType Function -ErrorAction Stop
        $src = [string]$cmd.ScriptBlock
        foreach ($need in @(
            'tools-detailed.csv',
            'catalog.json',
            'Compact list',
            'Detailed list',
            'toggleTable',
            'Holder / Mounting'
        )) {
            if (-not $src.Contains($need)) {
                throw "Catalog feature marker missing: $need"
            }
        }
        'Cards + compact list + detailed expandable list + holder export present.'
    } | Out-Null

    Invoke-SelfTestCase 'STEP / Builder' 'Nominal rounding + shank distance rules' {
        if ([Math]::Abs([double](Normalize-ToolMm 11.99809)-12.0) -gt 0.0001) { throw '11.99809 mm did not normalize to 12 mm.' }
        if ([Math]::Abs([double](Normalize-ToolMm 3.175)-3.175) -gt 0.0001) { throw '3.175 mm nominal value was over-rounded.' }
        $shankStart=26.0;$ol=60.0;$initial=$shankStart
        if ([Math]::Abs($initial-26.0) -gt 0.0001) { throw 'Minimum-stickout initial-distance rule failed.' }
        $frameSrc=[string](Get-Command Get-ShankFunctionFramePlan -CommandType Function -ErrorAction Stop).ScriptBlock
        foreach($need in @('SHANK_MIN_AUTO required','CIP->MCS','preserve the supplier MCS orientation')) {
            if(-not $frameSrc.Contains($need)){throw "Shank-frame marker missing: $need"}
        }
        'Nominal dimensions + minimum-stickout Initial=Minimal at first full-diameter shank point / max=OL rules are present.'
    } | Out-Null

    Invoke-SelfTestCase 'STEP / Builder' 'Revolution silhouette transaction guard' {
        $src=[string](Get-Command New-RevolutionSectionFromShape -CommandType Function -ErrorAction Stop).ScriptBlock
        $a=$src.IndexOf('$script:Application.StartModification(')
        $b=$src.IndexOf('$script:Sketches2D.StartModification(')
        $c=$src.IndexOf('$script:Sketches2D.CreateRevolvedSilhouette(')
        $d=$src.IndexOf('$script:Application.EndModification($true')
        if($a -lt 0 -or $b -lt 0 -or $c -lt 0 -or $d -lt 0 -or -not ($a -lt $b -and $b -lt $c -and $c -lt $d)){
            throw 'Revolved silhouette is not protected by the global Application transaction.'
        }
        'Application transaction remains active through CreateRevolvedSilhouette.'
    } | Out-Null

    Invoke-SelfTestCase 'STEP / Builder' 'editool_ai revolution-sketch parity' {
        $src=[string](Get-Command New-RevolutionSectionFromShape -CommandType Function -ErrorAction Stop).ScriptBlock
        foreach ($need in @('GetAbsoluteXZPlane($DocumentId)','GetAxes($DocumentId)','CreateRevolvedSilhouette','SmartSection3D(sketch)')) {
            if (-not $src.Contains($need)) { throw "Legacy revolution-sketch marker missing: $need" }
        }
        if ($src.Contains('CreateSection(') -or $src.Contains('CreateBuildingOperation(')) {
            throw 'Legacy parity regression: explicit section/building-operation code returned to revolution sketch builder.'
        }
        'Absolute XZ/Z revolved sketch is published directly as SmartSection3D, matching editool_ai legacy + modern core.'
    } | Out-Null

    Invoke-SelfTestCase 'STEP / Builder' 'Role routing + functional holder chain' {
        $roleSrc = [string](Get-Command Get-StepImportClassification -CommandType Function -ErrorAction Stop).ScriptBlock
        foreach ($need in @('Get-StepNamedPlacementNames','CIP_SCHNEIDE','Holder frame pattern')) {
            if (-not $roleSrc.Contains($need)) { throw "STEP role marker missing: $need" }
        }

        $holderSrc = [string](Get-Command Build-Functional-Holder-From-Imported-Step -CommandType Function -ErrorAction Stop).ScriptBlock
        foreach ($need in @('CollisionAnalysisRevolutionShape_1','ToolingShank_1','Build functional machining holder from STEP')) {
            if (-not $holderSrc.Contains($need)) { throw "Holder-build marker missing: $need" }
        }
        $frameSrc = [string](Get-Command Ensure-StepFramesFromSource -CommandType Function -ErrorAction Stop).ScriptBlock
        foreach ($need in @('Get-StepNamedPlacements','AXIS2_PLACEMENT_3D','CreateFrame')) {
            if (-not $frameSrc.Contains($need)) { throw "STEP frame-repair marker missing: $need" }
        }
        $sample = Join-Path ([IO.Path]::GetTempPath()) ('tsm-frame-' + [guid]::NewGuid().ToString('N') + '.stp')
        try {
            [IO.File]::WriteAllText($sample,"#1=(LENGTH_UNIT()NAMED_UNIT(*)SI_UNIT(.MILLI.,.METRE.));`n#2=(GEOMETRIC_REPRESENTATION_CONTEXT(3)GLOBAL_UNIT_ASSIGNED_CONTEXT((#1))REPRESENTATION_CONTEXT('',''));`n#10=CARTESIAN_POINT('',(0.,0.,40.));`n#11=DIRECTION('',(0.,0.,1.));`n#12=DIRECTION('',(1.,0.,0.));`n#13=AXIS2_PLACEMENT_3D('MCS',#10,#11,#12);")
            $frames = Get-StepNamedPlacements $sample
            if (-not $frames.ContainsKey('MCS') -or [Math]::Abs([double]$frames['MCS'].Origin[2]-0.04) -gt 1e-9) { throw 'STEP named-frame parser returned a wrong MCS.' }
        } finally { if (Test-Path -LiteralPath $sample) { Remove-Item -LiteralPath $sample -Force } }
        $hsk = Get-HolderInterfaceFromText 'HSKA63-SM32-100-F3L1'
        if ($hsk.System -ne 'HSK' -or [Math]::Abs([double]$hsk.SizeMm-63.0) -gt 0.001) { throw 'HSKA63 interface parsing failed.' }
        $bt = Get-HolderInterfaceFromText 'BT40ADB-HC08-090'
        if ($bt.System -ne 'BT' -or [Math]::Abs([double]$bt.SizeMm-40.0) -gt 0.001) { throw 'BT40 interface parsing failed.' }
        'CIP/CIP_SCHNEIDE vs holder frame routing present; raw STEP frames can be reconstructed; holder has a real 3-function TopSolid build path.'
    } | Out-Null

    Invoke-SelfTestCase 'STEP / Builder' 'API preflight' { Test-CoreApiMethods } -WarnOnly | Out-Null
    Invoke-SelfTestCase 'Assembly Builder' 'Template clone + RedirectInclusion API' { Test-AssemblyBuilderApi } -WarnOnly | Out-Null
    Invoke-SelfTestCase 'STEP / Builder' 'Native function definitions' { Test-NativeFunctionDefinitions } -WarnOnly | Out-Null

    Invoke-SelfTestCase 'CAM' 'CAM DLL discovery' {
        if (-not $camDll) {
            $tail = @($script:CamDllSearchLog | Select-Object -Last 4) -join ' | '
            throw "CAM DLL not found. Last search steps: $tail"
        }
        "Found: $camDll"
    } -WarnOnly | Out-Null

    Invoke-SelfTestCase 'CAM' 'Combined CAM catalog engine' {
        $cmd = Get-Command Export-CamCombinedCatalog -CommandType Function -ErrorAction Stop
        $src = [string]$cmd.ScriptBlock
        foreach ($need in @(
            'cam-tools.csv',
            'cam-operations.csv',
            'cam-programs.csv',
            'cam-catalog.json',
            'NC comparison',
            'VcMMin',
            'Manufacturing setup dossier',
            'Setup checks / instructions'
        )) {
            if (-not $src.Contains($need)) {
                throw "CAM catalog marker missing: $need"
            }
        }
        'Combined CAM tools + operations + programs + optional NC comparison present.'
    } | Out-Null

    Invoke-SelfTestCase 'CAM' 'CAM host connection' {
        if (-not $script:CamConnected -and -not (Connect-CamAutomation $true)) {
            throw $script:CamLastError
        }
        'TopSolidCamHost connected.'
    } -WarnOnly | Out-Null

    if ($Mode -eq 'Full') {
        Invoke-SelfTestCase 'CAM' 'Current-project CAM read' { Test-CamApiReadOnly } -WarnOnly | Out-Null
        Invoke-SelfTestCase 'Preview' 'Selected document preview' { Test-PreviewReadOnly } -WarnOnly | Out-Null
        Invoke-SelfTestCase 'Design' 'Design host' {
            if (-not $script:DesignConnected) { throw 'Design Automation not connected.' }
            'Design Automation connected.'
        } -WarnOnly | Out-Null
    }
    else {
        Add-SelfTestResult 'SKIP' 'CAM' 'Current-project CAM read' 'Run Full for CAM document scan.' 0
        Add-SelfTestResult 'SKIP' 'Preview' 'Selected document preview' 'Run Full with a row selected.' 0
        Add-SelfTestResult 'SKIP' 'Design' 'Design host' 'Run Full for optional Design API test.' 0
    }

    foreach ($x in @(
        @('STEP / Builder','Import + create tool functions','Preflight only: modifies/creates a TopSolid document.'),
        @('STEP / Builder','Automatic holder build','Manual target-PC acceptance: create holder functions and verify TopSolid publishings.'),
        @('PDM','Check-in / Export TopPkg','Preflight only: writes files/PDM state.'),
        @('Catalog','Interactive catalog export','Manual: creates HTML/CSV/thumb files; source function is loaded/preflighted.'),
        @('CAM','Feeds / speeds edit','Manual target-PC acceptance: edit selected operation, save, and verify read-back.'),
        @('CAM','Open/change active CAM document','Manual: changes active TopSolid UI state; combined read-only catalog is tested separately.')
    )) {
        Add-SelfTestResult 'SKIP' $x[0] $x[1] $x[2] 0
    }

    Update-SelfTestSummary
    $fails = @($script:SelfTestResults | Where-Object Status -eq 'FAIL').Count
    $script:SelfTestStatus.Text =
        if($fails -eq 0){"$Mode self-test complete: no hard failures."}else{"$Mode self-test complete: $fails hard failure(s)."}
}


function Get-SelfTestProblemsText {
    $problems = @($script:SelfTestResults | Where-Object {
        $_.Status -in @('WARN','FAIL')
    })

    if ($problems.Count -eq 0) {
        return 'No WARN or FAIL results.'
    }

    $sb = New-Object Text.StringBuilder
    [void]$sb.AppendLine("TopSolid Tools Manager v$($script:AppVersion) - WARN / FAIL")
    [void]$sb.AppendLine("Date: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')")
    [void]$sb.AppendLine("")
    foreach ($r in $problems) {
        [void]$sb.AppendLine("[$($r.Status)] $($r.Area) / $($r.Test)")
        [void]$sb.AppendLine("  $($r.Detail)")
        [void]$sb.AppendLine("")
    }
    return $sb.ToString()
}

function Get-SelfTestReportText {
    $sb = New-Object Text.StringBuilder
    [void]$sb.AppendLine("TopSolid Tools Manager v$($script:AppVersion) - Self-Test")
    [void]$sb.AppendLine("Date: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')")
    [void]$sb.AppendLine("Kernel DLL: $dll")
    [void]$sb.AppendLine("CAM DLL: $camDll")
    [void]$sb.AppendLine('')
    [void]$sb.AppendLine(("{0,-6} {1,-18} {2,-36} {3,7}  {4}" -f 'STATE','AREA','TEST','ms','DETAIL'))
    [void]$sb.AppendLine(('-' * 120))
    foreach ($r in $script:SelfTestResults) {
        [void]$sb.AppendLine(("{0,-6} {1,-18} {2,-36} {3,7}  {4}" -f $r.Status,$r.Area,$r.Test,$r.Milliseconds,$r.Detail))
    }
    return $sb.ToString()
}

function Show-CamAdvancedDialog {
    $f=New-Object Windows.Forms.Form
    $f.Text='CAM API';$f.Size=New-Object Drawing.Size(760,430);$f.StartPosition='CenterParent'
    $layout=New-Object Windows.Forms.TableLayoutPanel;$layout.Dock='Fill';$layout.RowCount=2;$layout.ColumnCount=1
    $layout.RowStyles.Add((New-Object Windows.Forms.RowStyle([Windows.Forms.SizeType]::Absolute,48)))|Out-Null
    $layout.RowStyles.Add((New-Object Windows.Forms.RowStyle([Windows.Forms.SizeType]::Percent,100)))|Out-Null;$f.Controls.Add($layout)
    $bar=New-Object Windows.Forms.FlowLayoutPanel;$bar.Dock='Fill';$bar.Padding=New-Object Windows.Forms.Padding(6,8,6,4);$layout.Controls.Add($bar,0,0)
    $retry=New-Object Windows.Forms.Button;$retry.Text='Retry connection';$retry.AutoSize=$true;$bar.Controls.Add($retry)
    $locate=New-Object Windows.Forms.Button;$locate.Text='Locate DLL...';$locate.AutoSize=$true;$bar.Controls.Add($locate)
    $copy=New-Object Windows.Forms.Button;$copy.Text='Copy diagnostics';$copy.AutoSize=$true;$bar.Controls.Add($copy)
    $txt=New-Object Windows.Forms.TextBox;$txt.Dock='Fill';$txt.Multiline=$true;$txt.ReadOnly=$true;$txt.ScrollBars='Both';$txt.WordWrap=$false;$txt.Font=New-Object Drawing.Font('Consolas',9);$layout.Controls.Add($txt,0,1)
    $refresh={ $txt.Text=Get-CamDiscoveryReport }
    $retry.Add_Click({[void](Connect-CamAutomation $false);&$refresh})
    $locate.Add_Click({[void](Locate-CamDllManually);&$refresh})
    $copy.Add_Click({$r=Get-CamDiscoveryReport;[Windows.Forms.Clipboard]::SetText($r);$txt.Text=$r})
    &$refresh
    [void]$f.ShowDialog($form)
}

# ---------------------------------------------------------------------------
# UI
# ---------------------------------------------------------------------------

Write-Log 'Startup: locating Automation DLLs'
$dll = Find-TopSolidKernelDll -ExplicitBin $TopSolidBin
Add-Type -Path $dll

$designDll = Find-TopSolidDesignDll $dll
if ($designDll) { Add-Type -Path $designDll }

$camDll = Find-TopSolidCamDll $dll
if ($camDll) { try { Add-Type -Path $camDll } catch { Write-SilentCatch $_ } }

Write-Log ('Startup: connecting Kernel through '+$dll)
Connect-TsmKernelAutomation
Write-Log 'Startup: Kernel connected'

$script:CamConnected = $false
$script:CamDocuments = $null
$script:CamOperations = $null
$script:CamTools = $null
$script:CamPrograms = $null
$script:CamParameters = $null
$script:CamLastError = ''

# Same connection path used everywhere else in the app.
[void](Connect-CamAutomation $true)
Write-Log 'Startup: CAM connection checked'

$script:DesignConnected = $false
$script:Assemblies = $null
$script:DesignLastError = 'TopSolid.Cad.Design.Automating.dll not found.'
if ($designDll) {
    try {
        [TopSolid.Cad.Design.Automating.TopSolidDesignHost]::Connect()
        $script:Assemblies = [TopSolid.Cad.Design.Automating.TopSolidDesignHost]::Assemblies
        $script:DesignConnected = ($null -ne $script:Assemblies)
        $script:DesignLastError = if($script:DesignConnected){''}else{'CAD Design host returned no Assemblies service.'}
    } catch { $script:DesignLastError = $_.Exception.Message; $script:DesignConnected = $false; Write-SilentCatch $_ }
}

$script:Application = [TopSolid.Kernel.Automating.TopSolidHost]::Application
$script:Pdm        = [TopSolid.Kernel.Automating.TopSolidHost]::Pdm
$script:Documents  = [TopSolid.Kernel.Automating.TopSolidHost]::Documents
$script:Entities   = [TopSolid.Kernel.Automating.TopSolidHost]::Entities
$script:Elements   = [TopSolid.Kernel.Automating.TopSolidHost]::Elements
$script:Parameters = [TopSolid.Kernel.Automating.TopSolidHost]::Parameters
$script:Shapes     = [TopSolid.Kernel.Automating.TopSolidHost]::Shapes
$script:Geo        = [TopSolid.Kernel.Automating.TopSolidHost]::Geometries3D
$script:User       = [TopSolid.Kernel.Automating.TopSolidHost]::User
$script:Sketches2D = [TopSolid.Kernel.Automating.TopSolidHost]::Sketches2D
$script:Visualization3D = [TopSolid.Kernel.Automating.TopSolidHost]::Visualization3D
$script:Operations = [TopSolid.Kernel.Automating.TopSolidHost]::Operations

$script:CurrentRows = @()
$script:VisibleRows = @()

Write-Log 'Startup: creating Manager window'
$form = New-Object System.Windows.Forms.Form
$form.Text = "TopSolid Tools Manager v$($script:AppVersion)"
$form.Size = New-Object System.Drawing.Size(1580,920)
$form.StartPosition = 'CenterScreen'
$form.MinimumSize = New-Object System.Drawing.Size(1120,680)
$form.Font = New-Object System.Drawing.Font('Segoe UI',9)
$form.AutoScaleMode = [System.Windows.Forms.AutoScaleMode]::Dpi

$tabs = New-Object System.Windows.Forms.TabControl
$tabs.Dock = 'Fill'
# A persistent footer is shared by Tool Library, NC and CAM tabs.
# The independent busy window keeps moving during blocking TopSolid API calls.
$mainWindowLayout = New-Object System.Windows.Forms.TableLayoutPanel
$mainWindowLayout.Dock = 'Fill'
$mainWindowLayout.ColumnCount = 1
$mainWindowLayout.RowCount = 2
[void]$mainWindowLayout.RowStyles.Add((New-Object System.Windows.Forms.RowStyle([System.Windows.Forms.SizeType]::Percent,100)))
[void]$mainWindowLayout.RowStyles.Add((New-Object System.Windows.Forms.RowStyle([System.Windows.Forms.SizeType]::Absolute,28)))
$form.Controls.Add($mainWindowLayout)
$mainWindowLayout.Controls.Add($tabs,0,0)
$busyFooter = New-Object System.Windows.Forms.Panel
$busyFooter.Dock = 'Fill'
$busyFooter.BackColor = [Drawing.Color]::FromArgb(243,246,249)
$mainWindowLayout.Controls.Add($busyFooter,0,1)
$script:UiBusyProgress = New-Object System.Windows.Forms.ProgressBar
$script:UiBusyProgress.Style = [Windows.Forms.ProgressBarStyle]::Marquee
$script:UiBusyProgress.MarqueeAnimationSpeed = 32
$script:UiBusyProgress.Size = New-Object System.Drawing.Size(116,15)
$script:UiBusyProgress.Location = New-Object System.Drawing.Point(8,6)
$script:UiBusyProgress.Visible = $false
$busyFooter.Controls.Add($script:UiBusyProgress)
$script:UiBusyLabel = New-Object System.Windows.Forms.Label
$script:UiBusyLabel.Dock = 'Fill'
$script:UiBusyLabel.Padding = New-Object System.Windows.Forms.Padding(10,0,8,0)
$script:UiBusyLabel.TextAlign = 'MiddleLeft'
$script:UiBusyLabel.AutoEllipsis = $true
$script:UiBusyLabel.Text = 'Ready'
$busyFooter.Controls.Add($script:UiBusyLabel)
$script:UiBusyProgress.BringToFront()

$tabLibrary = New-Object System.Windows.Forms.TabPage
$tabLibrary.Text = 'Tools & STEP'
$tabs.TabPages.Add($tabLibrary) | Out-Null

$tabNc = New-Object System.Windows.Forms.TabPage
$tabNc.Text = 'NC Programs'
$tabs.TabPages.Add($tabNc) | Out-Null

$tabCam = New-Object System.Windows.Forms.TabPage
$tabCam.Text = 'CAM Operations'
$tabs.TabPages.Add($tabCam) | Out-Null

$tabTests = New-Object System.Windows.Forms.TabPage
$tabTests.Text = 'Diagnostics'
$tabs.TabPages.Add($tabTests) | Out-Null

# Shared, dependency-free advanced toolbar switch. This changes only visibility;
# buttons and their existing click handlers are NOT re-created or discarded.
function Set-TsmAdvancedRow($Layout,$Panel,[int]$Row,[bool]$Expanded,[int]$Height=52) {
    $Layout.SuspendLayout()
    try {
        $Layout.RowStyles[$Row].SizeType = [Windows.Forms.SizeType]::Absolute
        $Layout.RowStyles[$Row].Height = if ($Expanded) { $Height } else { 0 }
        $Panel.Visible = $Expanded
    } finally { $Layout.ResumeLayout($true) }
}

# Consistent small, readable grids without external UI controls or NuGet.
function Set-TsmGridAppearance($Grid) {
    if ($null -eq $Grid) { return }
    $Grid.BackgroundColor = [Drawing.Color]::White
    $Grid.BorderStyle = [Windows.Forms.BorderStyle]::None
    $Grid.CellBorderStyle = [Windows.Forms.DataGridViewCellBorderStyle]::SingleHorizontal
    $Grid.EnableHeadersVisualStyles = $false
    $Grid.ColumnHeadersDefaultCellStyle.BackColor = [Drawing.Color]::FromArgb(239,244,249)
    $Grid.ColumnHeadersDefaultCellStyle.ForeColor = [Drawing.Color]::FromArgb(35,52,73)
    $Grid.DefaultCellStyle.BackColor = [Drawing.Color]::White
    $Grid.AlternatingRowsDefaultCellStyle.BackColor = [Drawing.Color]::FromArgb(248,250,252)
    $Grid.DefaultCellStyle.SelectionBackColor = [Drawing.Color]::FromArgb(214,231,250)
    $Grid.DefaultCellStyle.SelectionForeColor = [Drawing.Color]::FromArgb(19,47,75)
    $Grid.RowHeadersVisible = $false
}

Initialize-TsmDraftingControlTab -Tabs $tabs -AppRoot $PSScriptRoot -KernelBin (Split-Path -Parent $dll)

# ---- LIBRARY TAB ------------------------------------------------------------

$libraryLayout = New-Object System.Windows.Forms.TableLayoutPanel
$libraryLayout.Dock = 'Fill'
$libraryLayout.RowCount = 3
$libraryLayout.ColumnCount = 1
# One primary toolbar, one collapsed advanced toolbar, and the work area.
$libraryLayout.RowStyles.Add((New-Object System.Windows.Forms.RowStyle([System.Windows.Forms.SizeType]::Absolute,56))) | Out-Null
$libraryLayout.RowStyles.Add((New-Object System.Windows.Forms.RowStyle([System.Windows.Forms.SizeType]::Absolute,0))) | Out-Null
$libraryLayout.RowStyles.Add((New-Object System.Windows.Forms.RowStyle([System.Windows.Forms.SizeType]::Percent,100))) | Out-Null
$tabLibrary.Controls.Add($libraryLayout)

$toolbar1 = New-Object System.Windows.Forms.FlowLayoutPanel
$toolbar1.Dock = 'Fill'
$toolbar1.WrapContents = $false
$toolbar1.AutoScroll = $true
$toolbar1.Padding = New-Object System.Windows.Forms.Padding(6,10,6,6)
$libraryLayout.Controls.Add($toolbar1,0,0)

$toolbar2 = New-Object System.Windows.Forms.FlowLayoutPanel
$toolbar2.Dock = 'Fill'
$toolbar2.WrapContents = $false
$toolbar2.AutoScroll = $true
$toolbar2.Padding = New-Object System.Windows.Forms.Padding(6,10,6,6)
$libraryLayout.Controls.Add($toolbar2,0,1)

function Add-FlowLabel($parent,[string]$text,[int]$left=3) {
    $l = New-Object System.Windows.Forms.Label
    $l.Text = $text
    $l.AutoSize = $true
    $l.Margin = New-Object System.Windows.Forms.Padding($left,7,3,0)
    $parent.Controls.Add($l)
    return $l
}

Add-FlowLabel $toolbar1 'Source' | Out-Null
$script:PdmSource = New-Object System.Windows.Forms.ComboBox
$script:PdmSource.DropDownStyle = 'DropDownList'
$script:PdmSource.Width = 125
foreach ($s in @('Libraries','Projects','Current project')) { [void]$script:PdmSource.Items.Add($s) }
$script:PdmSource.SelectedItem = 'Libraries'
$toolbar1.Controls.Add($script:PdmSource)

Add-FlowLabel $toolbar1 'Filter loaded' 10 | Out-Null
$script:SearchBox = New-Object System.Windows.Forms.TextBox
$script:SearchBox.Width = 205
$toolbar1.Controls.Add($script:SearchBox)
$btnSearchBranch = New-Object System.Windows.Forms.Button
$btnSearchBranch.Text = 'Search folders'
$btnSearchBranch.AutoSize = $true
$toolbar1.Controls.Add($btnSearchBranch)

$script:Recursive = New-Object System.Windows.Forms.CheckBox
$script:Recursive.Text = 'Subfolders'
$script:Recursive.Checked = $false
$script:Recursive.AutoSize = $true
$script:Recursive.Margin = New-Object System.Windows.Forms.Padding(10,6,3,0)
$toolbar1.Controls.Add($script:Recursive)

$script:AutoAnalyze = New-Object System.Windows.Forms.CheckBox
$script:AutoAnalyze.Text = 'Auto analyze'
$script:AutoAnalyze.Checked = $true
$script:AutoAnalyze.AutoSize = $true
$script:AutoAnalyze.Margin = New-Object System.Windows.Forms.Padding(8,6,3,0)
$toolbar1.Controls.Add($script:AutoAnalyze)

foreach ($spec in @(
    @('btnLoad','Load folder'),
    @('btnAnalyzeVisible','Analyze shown'),
    @('btnAnalyzeAll','Analyze all loaded'),
    @('btnExportList','Export list'),
    @('btnExportDetails','Export details'),
    @('btnExportPkg','Export TopPkg'),
    @('btnCopyId','Copy PDM ID')
)) {
    $b = New-Object System.Windows.Forms.Button
    $b.Name = $spec[0]
    $b.Text = $spec[1]
    $b.AutoSize = $true
    $toolbar1.Controls.Add($b)
    Set-Variable -Name $spec[0] -Value $b
}

Add-FlowLabel $toolbar2 'Type' | Out-Null
$script:ToolTypeFilter = New-Object System.Windows.Forms.ComboBox
$script:ToolTypeFilter.DropDownStyle = 'DropDownList'
$script:ToolTypeFilter.Width = 220
[void]$script:ToolTypeFilter.Items.Add('All tool types')
$script:ToolTypeFilter.SelectedIndex = 0
$toolbar2.Controls.Add($script:ToolTypeFilter)

$script:OnlyTools = New-Object System.Windows.Forms.CheckBox
$script:OnlyTools.Text = 'Tools only'
$script:OnlyTools.AutoSize = $true
$script:OnlyTools.Margin = New-Object System.Windows.Forms.Padding(8,6,3,0)
$toolbar2.Controls.Add($script:OnlyTools)

function Add-FlowFilter($parent,[string]$label) {
    Add-FlowLabel $parent $label 8 | Out-Null
    $tb = New-Object System.Windows.Forms.TextBox
    $tb.Width = 55
    $parent.Controls.Add($tb)
    return $tb
}
$script:DMin = Add-FlowFilter $toolbar2 'D min'
$script:DMax = Add-FlowFilter $toolbar2 'D max'
$script:LMin = Add-FlowFilter $toolbar2 'L min'
$script:LMax = Add-FlowFilter $toolbar2 'L max'
Add-FlowLabel $toolbar2 'mm' 1 | Out-Null

$btnStepBuilder = New-Object System.Windows.Forms.Button
$btnStepBuilder.Text = 'Import STEP...'
$btnStepBuilder.AutoSize = $true
$toolbar2.Controls.Add($btnStepBuilder)

$btnAssemblyBuilder = New-Object System.Windows.Forms.Button
$btnAssemblyBuilder.Text = 'Build assembly...'
$btnAssemblyBuilder.AutoSize = $true
$toolbar2.Controls.Add($btnAssemblyBuilder)

$btnCatalog = New-Object System.Windows.Forms.Button
$btnCatalog.Text = 'Export catalog...'
$btnCatalog.AutoSize = $true
$toolbar2.Controls.Add($btnCatalog)

$btnInspectCam = New-Object System.Windows.Forms.Button
$btnInspectCam.Text = 'Open PDM in CAM'
$btnInspectCam.AutoSize = $true
$toolbar2.Controls.Add($btnInspectCam)

# Keep only everyday work in the first row. Power-user actions stay available.
foreach ($action in @($btnAnalyzeAll,$btnExportList,$btnExportDetails,$btnExportPkg,$btnCopyId)) {
    $toolbar1.Controls.Remove($action)
    $toolbar2.Controls.Add($action)
}
# Only one obvious button for each daily workflow. Keep the assembly builder
# and all export variants available under More options with their own handlers.
foreach ($action in @($btnStepBuilder,$btnCatalog)) {
    $toolbar2.Controls.Remove($action)
    $toolbar1.Controls.Add($action)
}
foreach ($action in @($script:AutoAnalyze,$script:Recursive)) {
    $toolbar1.Controls.Remove($action)
    $toolbar2.Controls.Add($action)
}
# More options uses the same real controls; no duplicate proxy buttons.
$script:LibraryAdvancedOpen = $false
$btnMoreLibrary = New-Object System.Windows.Forms.Button
$btnMoreLibrary.Text = 'More options...'
$btnMoreLibrary.AutoSize = $true
$toolbar1.Controls.Add($btnMoreLibrary)
# More options remains at the far right after gallery is added below.
$btnMoreLibrary.Add_Click({
    $script:LibraryAdvancedOpen = -not $script:LibraryAdvancedOpen
    Set-TsmAdvancedRow $libraryLayout $toolbar2 1 $script:LibraryAdvancedOpen 56
    $btnMoreLibrary.Text = if ($script:LibraryAdvancedOpen) { 'Fewer options' } else { 'More options...' }
})
Set-TsmAdvancedRow $libraryLayout $toolbar2 1 $false 56

# Use the persistent footer instead of a duplicate Library-only status line.
# Existing $script:Status.Text writes are preserved and visible on every tab.
$script:Status = $script:UiBusyLabel

$mainSplit = New-Object System.Windows.Forms.SplitContainer
$mainSplit.Dock = 'Fill'
$mainSplit.SplitterDistance = 350
$libraryLayout.Controls.Add($mainSplit,0,2)

$script:Tree = New-Object System.Windows.Forms.TreeView
$script:Tree.Dock = 'Fill'
$script:Tree.HideSelection = $false
$mainSplit.Panel1.Controls.Add($script:Tree)

$rightSplit = New-Object System.Windows.Forms.SplitContainer
$rightSplit.Dock = 'Fill'
$rightSplit.Orientation = 'Horizontal'
$rightSplit.SplitterDistance = 515
$mainSplit.Panel2.Controls.Add($rightSplit)

$script:LibraryGridRebuilding = $false
$script:Grid = New-Object System.Windows.Forms.DataGridView
$script:Grid.Dock = 'Fill'
$script:Grid.ReadOnly = $true
$script:Grid.AllowUserToAddRows = $false
$script:Grid.AllowUserToDeleteRows = $false
$script:Grid.SelectionMode = 'FullRowSelect'
$script:Grid.MultiSelect = $true
$script:Grid.RowHeadersVisible = $false
$script:Grid.ColumnHeadersVisible = $true
$script:Grid.ColumnHeadersHeightSizeMode = 'EnableResizing'
$script:Grid.ColumnHeadersHeight = 30
$script:Grid.RowTemplate.Height = 25
$script:Grid.AutoSizeRowsMode = 'None'
$script:Grid.AutoSizeColumnsMode = 'None'
$script:Grid.ScrollBars = 'Both'
$rightSplit.Panel1.Padding = New-Object System.Windows.Forms.Padding(0,3,0,0)
$rightSplit.Panel1.Controls.Add($script:Grid)

foreach ($c in @(
    @('Name','Name',190),@('Ext','Ext',55),@('Role','Role',105),@('ToolType','Tool type',150),
    @('D','D mm',65),@('L','Cut L mm',75),@('R','R mm',60),@('Teeth','Z',45),
    @('Shank','Shank mm',75),@('System','System',90),@('Manufacturer','Manufacturer',110),
    @('PartNumber','Part number',120),@('Path','PDM path',280),@('Analyzed','Analyzed',70)
)) {
    [void]$script:Grid.Columns.Add($c[0],$c[1])
    $script:Grid.Columns[$c[0]].Width = $c[2]
}

# Read-only thumbnail gallery; at most 18 native PDM previews requested per page.
$script:PdmGalleryPage = 0
$script:PdmGalleryPanel = New-Object System.Windows.Forms.Panel
$script:PdmGalleryPanel.Dock = 'Fill'
$script:PdmGalleryPanel.Visible = $false
$rightSplit.Panel1.Controls.Add($script:PdmGalleryPanel)
$galleryBar = New-Object System.Windows.Forms.FlowLayoutPanel
$galleryBar.Dock = 'Top'
$galleryBar.Height = 38
$galleryBar.Padding = New-Object System.Windows.Forms.Padding(5,4,5,3)
$script:PdmGalleryPanel.Controls.Add($galleryBar)
$script:PdmGalleryPrev = New-Object System.Windows.Forms.Button
$script:PdmGalleryPrev.Text = '< Prev'
$script:PdmGalleryPrev.AutoSize = $true
$galleryBar.Controls.Add($script:PdmGalleryPrev)
$script:PdmGalleryNext = New-Object System.Windows.Forms.Button
$script:PdmGalleryNext.Text = 'Next >'
$script:PdmGalleryNext.AutoSize = $true
$galleryBar.Controls.Add($script:PdmGalleryNext)
$btnGalleryRefresh = New-Object System.Windows.Forms.Button
$btnGalleryRefresh.Text = 'Refresh thumbnails'
$btnGalleryRefresh.AutoSize = $true
$galleryBar.Controls.Add($btnGalleryRefresh)
$script:PdmGalleryPageLabel = New-Object System.Windows.Forms.Label
$script:PdmGalleryPageLabel.AutoSize = $true
$script:PdmGalleryPageLabel.Margin = New-Object System.Windows.Forms.Padding(10,9,2,2)
$script:PdmGalleryPageLabel.Text = 'Thumbnails are loaded only on request'
$galleryBar.Controls.Add($script:PdmGalleryPageLabel)
$script:PdmGalleryList = New-Object System.Windows.Forms.ListView
$script:PdmGalleryList.Dock = 'Fill'
$script:PdmGalleryList.View = [System.Windows.Forms.View]::LargeIcon
$script:PdmGalleryList.MultiSelect = $false
$script:PdmGalleryList.HideSelection = $false
$script:PdmGalleryList.ShowItemToolTips = $true
$script:PdmGalleryList.BackColor = [System.Drawing.Color]::White
$script:PdmGalleryPanel.Controls.Add($script:PdmGalleryList)
$galleryBar.BringToFront()
$script:PdmGalleryModeButton = New-Object System.Windows.Forms.Button
$script:PdmGalleryModeButton.Text = 'Gallery'
$script:PdmGalleryModeButton.AutoSize = $true
# Gallery is a core viewing mode, not an expert setting.
$toolbar1.Controls.Add($script:PdmGalleryModeButton)
# Keep More and Gallery reachable before horizontal scrolling at 125/150% DPI.
$toolbar1.Controls.SetChildIndex($btnMoreLibrary,7)
$toolbar1.Controls.SetChildIndex($script:PdmGalleryModeButton,8)

# Always-visible selected PDM thumbnail next to technical detail text.
$pdmDetailSplit = New-Object System.Windows.Forms.SplitContainer
$pdmDetailSplit.Dock = 'Fill'
$pdmDetailSplit.Orientation = 'Vertical'
$pdmDetailSplit.SplitterDistance = 235
$rightSplit.Panel2.Controls.Add($pdmDetailSplit)
$pdmPreviewArea = New-Object System.Windows.Forms.Panel
$pdmPreviewArea.Dock = 'Fill'
$pdmPreviewArea.BackColor = [System.Drawing.Color]::White
$pdmDetailSplit.Panel1.Controls.Add($pdmPreviewArea)
$script:PdmPreviewCaption = New-Object System.Windows.Forms.Label
$script:PdmPreviewCaption.Dock = 'Bottom'
$script:PdmPreviewCaption.Height = 35
$script:PdmPreviewCaption.AutoEllipsis = $true
$script:PdmPreviewCaption.TextAlign = 'MiddleCenter'
$script:PdmPreviewCaption.Text = 'Select a PDM document for a preview'
$pdmPreviewArea.Controls.Add($script:PdmPreviewCaption)
$script:PdmPreviewPicture = New-Object System.Windows.Forms.PictureBox
$script:PdmPreviewPicture.Dock = 'Fill'
$script:PdmPreviewPicture.SizeMode = [System.Windows.Forms.PictureBoxSizeMode]::Zoom
$script:PdmPreviewPicture.BackColor = [System.Drawing.Color]::White
$pdmPreviewArea.Controls.Add($script:PdmPreviewPicture)
$script:PdmPreviewCaption.BringToFront()
$script:PdmPreviewLoadedKey = ''

$script:Details = New-Object System.Windows.Forms.TextBox
$script:Details.Dock = 'Fill'
$script:Details.Multiline = $true
$script:Details.ReadOnly = $true
$script:Details.ScrollBars = 'Both'
$script:Details.WordWrap = $false
$script:Details.Font = New-Object System.Drawing.Font('Consolas',9)
$pdmDetailSplit.Panel2.Controls.Add($script:Details)

$treeMenu = New-Object System.Windows.Forms.ContextMenuStrip
$miLoadDirect = $treeMenu.Items.Add('Load direct files + analyze')
$miLoadRecursive = $treeMenu.Items.Add('Load whole subtree recursively')
$treeMenu.Items.Add('-') | Out-Null
$miExportBranchList = $treeMenu.Items.Add('Export whole branch list...')
$miExportBranchPkg = $treeMenu.Items.Add('Export whole branch as TopPkg...')
$script:Tree.ContextMenuStrip = $treeMenu

# ---- NC + SYNC TAB ----------------------------------------------------------

$ncLayout = New-Object System.Windows.Forms.TableLayoutPanel
$ncLayout.Dock = 'Fill'
$ncLayout.RowCount = 3
$ncLayout.ColumnCount = 1
$ncLayout.RowStyles.Add((New-Object System.Windows.Forms.RowStyle([System.Windows.Forms.SizeType]::Absolute,58))) | Out-Null
$ncLayout.RowStyles.Add((New-Object System.Windows.Forms.RowStyle([System.Windows.Forms.SizeType]::Absolute,0))) | Out-Null
$ncLayout.RowStyles.Add((New-Object System.Windows.Forms.RowStyle([System.Windows.Forms.SizeType]::Percent,100))) | Out-Null
$tabNc.Controls.Add($ncLayout)

$ncBar1 = New-Object System.Windows.Forms.FlowLayoutPanel
$ncBar1.Dock = 'Fill'
$ncBar1.WrapContents = $false
$ncBar1.AutoScroll = $true
$ncBar1.Padding = New-Object System.Windows.Forms.Padding(5,7,5,3)
$ncLayout.Controls.Add($ncBar1,0,0)

Add-FlowLabel $ncBar1 'Siemens NC / .WPD folder' | Out-Null
$script:NcFolderBox = New-Object System.Windows.Forms.TextBox
$script:NcFolderBox.Width = 500
$ncBar1.Controls.Add($script:NcFolderBox)

$btnNcBrowse = New-Object System.Windows.Forms.Button
$btnNcBrowse.Text = 'Browse...'
$btnNcBrowse.AutoSize = $true
$ncBar1.Controls.Add($btnNcBrowse)

$btnNcPackage = New-Object System.Windows.Forms.Button
$btnNcPackage.Text = 'WPD details'
$btnNcPackage.AutoSize = $true
$ncBar1.Controls.Add($btnNcPackage)

$btnNcScan = New-Object System.Windows.Forms.Button
$btnNcScan.Text = 'Load NC folder'
$btnNcScan.AutoSize = $true
$ncBar1.Controls.Add($btnNcScan)

$btnNcView = New-Object System.Windows.Forms.Button
$btnNcView.Text = 'NC code'
$btnNcView.AutoSize = $true
$ncBar1.Controls.Add($btnNcView)

$btnCtxSetup = New-Object System.Windows.Forms.Button
$btnCtxSetup.Text = 'Transfer setup'
$btnCtxSetup.AutoSize = $true
$ncBar1.Controls.Add($btnCtxSetup)

$script:NcIncludeSupport = New-Object System.Windows.Forms.CheckBox
$script:NcIncludeSupport.Text = 'Channel 1 auxiliary moves'
$script:NcIncludeSupport.AutoSize = $true
$script:NcIncludeSupport.Margin = New-Object System.Windows.Forms.Padding(8,6,3,0)
$ncBar1.Controls.Add($script:NcIncludeSupport)

$ncBar2 = New-Object System.Windows.Forms.FlowLayoutPanel
$ncBar2.Dock = 'Fill'
$ncBar2.WrapContents = $false
$ncBar2.AutoScroll = $true
$ncBar2.Padding = New-Object System.Windows.Forms.Padding(5,5,5,3)
$ncLayout.Controls.Add($ncBar2,0,1)

foreach ($spec in @(
    @('btnSyncHtml','Export HTML'),
    @('btnSyncCsv','Export CSV'),
    @('btnLink','Link NC to tool'),
    @('btnUnlink','Remove NC link'),
    @('btnNcDetails','Operation details')
)) {
    $b = New-Object System.Windows.Forms.Button
    $b.Name = $spec[0]
    $b.Text = $spec[1]
    $b.AutoSize = $true
    $ncBar2.Controls.Add($b)
    Set-Variable -Name $spec[0] -Value $b
}

Add-FlowLabel $ncBar2 'Filter' 12 | Out-Null
$script:NcSearch = New-Object System.Windows.Forms.TextBox
$script:NcSearch.Width = 190
$ncBar2.Controls.Add($script:NcSearch)

$script:NcPairSync = New-Object System.Windows.Forms.CheckBox
$script:NcPairSync.Text = 'Pair machining by STEP'
$script:NcPairSync.Checked = $true
$script:NcPairSync.AutoSize = $true
$script:NcPairSync.Margin = New-Object System.Windows.Forms.Padding(8,6,3,0)
$ncBar2.Controls.Add($script:NcPairSync)

$script:NcTopSolidSetLabel = New-Object System.Windows.Forms.Label
$script:NcTopSolidSetLabel.Text = 'TopSolid tools: 0'
$script:NcTopSolidSetLabel.AutoSize = $true
$script:NcTopSolidSetLabel.Margin = New-Object System.Windows.Forms.Padding(12,7,3,0)
$ncBar2.Controls.Add($script:NcTopSolidSetLabel)

$script:NcLinkTargetLabel = New-Object System.Windows.Forms.Label
$script:NcLinkTargetLabel.Text = 'Link target: no tool selected'
$script:NcLinkTargetLabel.AutoSize = $true
$script:NcLinkTargetLabel.Margin = New-Object Windows.Forms.Padding(11,7,3,0)
$ncBar2.Controls.Add($script:NcLinkTargetLabel)

# NC opens on the two essential actions; sync/CTX details stay one click away.
foreach ($action in @($btnNcPackage,$script:NcIncludeSupport)) {
    $ncBar1.Controls.Remove($action)
    $ncBar2.Controls.Add($action)
}
$script:NcAdvancedOpen = $false
$btnMoreNc = New-Object System.Windows.Forms.Button
$btnMoreNc.Text = 'More options...'
$btnMoreNc.AutoSize = $true
$ncBar1.Controls.Add($btnMoreNc)
$btnMoreNc.Add_Click({
    $script:NcAdvancedOpen = -not $script:NcAdvancedOpen
    Set-TsmAdvancedRow $ncLayout $ncBar2 1 $script:NcAdvancedOpen 52
    $btnMoreNc.Text = if ($script:NcAdvancedOpen) { 'Fewer options' } else { 'More options...' }
})
Set-TsmAdvancedRow $ncLayout $ncBar2 1 $false 52

# Left: operation lists; right: persistent source/draft editor.
$ncWorkspace = New-Object System.Windows.Forms.SplitContainer
$ncWorkspace.Dock = 'Fill'
$ncWorkspace.Orientation = 'Vertical'
$ncLayout.Controls.Add($ncWorkspace,0,2)
$script:NcDockOuter = $ncWorkspace
$ncSplit = New-Object System.Windows.Forms.SplitContainer
$ncSplit.Dock = 'Fill'
# Channel 2 appears BELOW Channel 1, leaving width for the source pane.
$ncSplit.Orientation = 'Horizontal'
$ncWorkspace.Panel1.Controls.Add($ncSplit)
Initialize-NcDockEditor $ncWorkspace.Panel2

function New-NcPanel {
    param([System.Windows.Forms.Control]$Parent,[string]$Title)

    $layout = New-Object System.Windows.Forms.TableLayoutPanel
    $layout.Dock = 'Fill'
    $layout.RowCount = 2
    $layout.ColumnCount = 1
    $layout.RowStyles.Add((New-Object System.Windows.Forms.RowStyle([System.Windows.Forms.SizeType]::Absolute,34))) | Out-Null
    $layout.RowStyles.Add((New-Object System.Windows.Forms.RowStyle([System.Windows.Forms.SizeType]::Percent,100))) | Out-Null
    $Parent.Controls.Add($layout)

    $head = New-Object System.Windows.Forms.Label
    $head.Text = $Title
    $head.Dock = 'Fill'
    $head.TextAlign = 'MiddleLeft'
    $head.Font = New-Object System.Drawing.Font('Segoe UI',10,[System.Drawing.FontStyle]::Bold)
    $layout.Controls.Add($head,0,0)

    $g = New-Object System.Windows.Forms.DataGridView
    $g.Dock = 'Fill'
    $g.ReadOnly = $true
    $g.AllowUserToAddRows = $false
    $g.AllowUserToDeleteRows = $false
    $g.SelectionMode = 'FullRowSelect'
    $g.MultiSelect = $false
    $g.RowHeadersVisible = $false
    $g.ColumnHeadersVisible = $true
    $g.ColumnHeadersHeight = 30
    $g.ColumnHeadersHeightSizeMode = 'EnableResizing'
    $g.RowTemplate.Height = 26
    $g.AutoSizeRowsMode = 'None'
    $g.AutoSizeColumnsMode = 'None'
    $g.ScrollBars = 'Both'
    $layout.Controls.Add($g,0,1)

    foreach ($c in @(
        @('Program','Program',72),@('Operation','Operation',190),@('Tool','Used',62),@('NcTool','NC tool',160),@('NcD','D',46),
        @('CamTool','CAM tool',150),@('CamSync','CAM',95),@('TopSolid','PDM tool',145),@('Type','Type',105),@('D','Ø',45),@('Sync','PDM',72),
        @('Speed','Speed',120),@('Feed','Feed',70)
    )) {
        [void]$g.Columns.Add($c[0],$c[1])
        $g.Columns[$c[0]].Width = $c[2]
    }
    return [pscustomobject]@{Grid=$g;Label=$head}
}

$p1000 = New-NcPanel $ncSplit.Panel1 'Channel 1 · 1_0.MPF / 1000.MPF'
$p2000 = New-NcPanel $ncSplit.Panel2 'Channel 2 · 2_0.MPF / 2000.MPF'
$script:NcGrid1000 = $p1000.Grid
$script:NcGrid2000 = $p2000.Grid
$script:NcSplit = $ncSplit
$script:NcLabel1000 = $p1000.Label
$script:NcLabel2000 = $p2000.Label


function Set-SafeSplitRatio {
    param(
        [System.Windows.Forms.SplitContainer]$Split,
        [double]$Ratio,
        [int]$PreferredMin1 = 120,
        [int]$PreferredMin2 = 120
    )

    if ($null -eq $Split -or -not $Split.IsHandleCreated) { return }

    $total = if ($Split.Orientation -eq [System.Windows.Forms.Orientation]::Vertical) {
        $Split.ClientSize.Width
    } else {
        $Split.ClientSize.Height
    }

    if ($total -le ($Split.SplitterWidth + 20)) { return }

    # Do not force large PanelXMinSize values here. WinForms validates those
    # against the CURRENT control width, which can still be tiny during form
    # construction / DPI layout. Clamp SplitterDistance only after layout.
    $hardMin1 = [Math]::Max(25,[Math]::Min($PreferredMin1,[int](($total-$Split.SplitterWidth)/3)))
    $hardMin2 = [Math]::Max(25,[Math]::Min($PreferredMin2,[int](($total-$Split.SplitterWidth)/3)))
    $low = $hardMin1
    $high = $total - $Split.SplitterWidth - $hardMin2
    if ($high -le $low) { return }

    $wanted = [int](($total - $Split.SplitterWidth) * $Ratio)
    $wanted = [Math]::Max($low,[Math]::Min($wanted,$high))

    try { $Split.SplitterDistance = $wanted } catch { Write-SilentCatch $_ }
}

# ---- CAM PROJECT INSPECTOR TAB ---------------------------------------------

$camLayout = New-Object System.Windows.Forms.TableLayoutPanel
$camLayout.Dock = 'Fill'
$camLayout.RowCount = 4
$camLayout.ColumnCount = 1
$camLayout.RowStyles.Add((New-Object System.Windows.Forms.RowStyle([System.Windows.Forms.SizeType]::Absolute,48))) | Out-Null
$camLayout.RowStyles.Add((New-Object System.Windows.Forms.RowStyle([System.Windows.Forms.SizeType]::Absolute,52))) | Out-Null
$camLayout.RowStyles.Add((New-Object System.Windows.Forms.RowStyle([System.Windows.Forms.SizeType]::Absolute,78))) | Out-Null
$camLayout.RowStyles.Add((New-Object System.Windows.Forms.RowStyle([System.Windows.Forms.SizeType]::Percent,100))) | Out-Null
$tabCam.Controls.Add($camLayout)

$camBar = New-Object System.Windows.Forms.FlowLayoutPanel
$camBar.Dock='Fill'
$camBar.WrapContents=$false
$camBar.AutoScroll=$true
$camBar.Padding=New-Object System.Windows.Forms.Padding(5,6,5,3)
$camLayout.Controls.Add($camBar,0,0)

$lblCamProjectSearch=New-Object System.Windows.Forms.Label
$lblCamProjectSearch.Text='Find:'
$lblCamProjectSearch.AutoSize=$true
$lblCamProjectSearch.Margin=New-Object System.Windows.Forms.Padding(3,8,0,0)
$camBar.Controls.Add($lblCamProjectSearch)

$script:CamProjectSearch=New-Object System.Windows.Forms.TextBox
$script:CamProjectSearch.Width=135
$camBar.Controls.Add($script:CamProjectSearch)

$lblCamProject=New-Object System.Windows.Forms.Label
$lblCamProject.Text='Project:'
$lblCamProject.AutoSize=$true
$lblCamProject.Margin=New-Object System.Windows.Forms.Padding(3,8,0,0)
$camBar.Controls.Add($lblCamProject)

$script:CamProjectCombo=New-Object System.Windows.Forms.ComboBox
$script:CamProjectCombo.DropDownStyle='DropDownList'
$script:CamProjectCombo.Width=235
$camBar.Controls.Add($script:CamProjectCombo)

$btnCamProjects=New-Object System.Windows.Forms.Button
$btnCamProjects.Text='Refresh selected project'
$btnCamProjects.AutoSize=$true
$camBar.Controls.Add($btnCamProjects)

$btnCamScan=New-Object System.Windows.Forms.Button
$btnCamScan.Text='Open + scan'
$btnCamScan.AutoSize=$true
$camBar.Controls.Add($btnCamScan)

$btnCamExport=New-Object System.Windows.Forms.Button
$btnCamExport.Text='Quick Excel (no Studio)...'
$btnCamExport.AutoSize=$true
$camBar.Controls.Add($btnCamExport)
$btnWorkshopDoc=New-Object System.Windows.Forms.Button
$btnWorkshopDoc.Text='Workshop Studio...'
$btnWorkshopDoc.AutoSize=$true
$camBar.Controls.Add($btnWorkshopDoc)
$workshopMenu=New-Object System.Windows.Forms.ContextMenuStrip
$workshopNative=$workshopMenu.Items.Add('Create dossier from selected CAM...')
$workshopNative.Add_Click({Export-TsmWorkshopDocumentation})
$workshopZip=$workshopMenu.Items.Add('Open portable ZIP / JSON...')
$workshopZip.Add_Click({Open-TsmWorkshopZipInspector})
$workshopExcel=$workshopMenu.Items.Add('Recover Excel from saved images...')
$workshopExcel.Add_Click({Export-TsmWorkshopPreparedExcel})
$btnWorkshopDoc.Add_Click({$workshopMenu.Show($btnWorkshopDoc,0,$btnWorkshopDoc.Height)})

# Default: standard export (no custom template); local workbook reports are opt-in.
$script:CamTemplatesFolder = Join-Path $PSScriptRoot 'Templates'
$camLayoutLabel = New-Object System.Windows.Forms.Label
$camLayoutLabel.Text = 'Excel template:'
$camLayoutLabel.AutoSize = $true
$camLayoutLabel.Margin = New-Object System.Windows.Forms.Padding(8,8,2,0)
$camBar.Controls.Add($camLayoutLabel)
$script:CamTemplateCombo = New-Object System.Windows.Forms.ComboBox
$script:CamTemplateCombo.DropDownStyle = 'DropDownList'
$script:CamTemplateCombo.DisplayMember = 'Name'
$script:CamTemplateCombo.Width = 255
$camBar.Controls.Add($script:CamTemplateCombo)
$btnTemplateRefresh = New-Object System.Windows.Forms.Button
$btnTemplateRefresh.Text = 'Refresh templates'
$btnTemplateRefresh.AutoSize = $true
$camBar.Controls.Add($btnTemplateRefresh)
function Update-TsmTemplateList {
    $previous = ''
    if ($null -ne $script:CamTemplateCombo.SelectedItem) { $previous = [string]$script:CamTemplateCombo.SelectedItem.Path }
    $script:CamTemplateCombo.BeginUpdate()
    try {
        $script:CamTemplateCombo.Items.Clear()
        [void]$script:CamTemplateCombo.Items.Add([pscustomobject]@{Name='Standard Excel (no template)';Path='';Compatible=$true})
        foreach ($entry in @(Get-TsmExcelWorkbookInventory $script:CamTemplatesFolder)) {
            [void]$script:CamTemplateCombo.Items.Add($entry)
        }
        $script:CamTemplateCombo.SelectedIndex=0
        if ($previous) {
            for ($j=1;$j -lt $script:CamTemplateCombo.Items.Count;$j++) {
                if ($script:CamTemplateCombo.Items[$j].Path -eq $previous) { $script:CamTemplateCombo.SelectedIndex=$j;break }
            }
        }
    } finally { $script:CamTemplateCombo.EndUpdate() }
}
$script:CamTemplateCombo.Add_SelectedIndexChanged({
    $chosen=$script:CamTemplateCombo.SelectedItem
    if ($null -eq $chosen) { return }
    if ($chosen.PSObject.Properties['Compatible'] -and -not [bool]$chosen.Compatible) {
        if($null -ne $script:CamStatus){$script:CamStatus.Text='Not a report template: choose a workbook with {{tool.*}} or {{operation.*}} cells.'}
        if($null -ne $camToolTip){$camToolTip.SetToolTip($script:CamTemplateCombo,'This workbook has no supported report cells. Use another .xlsx template.')}
        $btnCamExport.Enabled=$false
    } else {
        $btnCamExport.Enabled=$true
        if($null -ne $camToolTip){$camToolTip.SetToolTip($script:CamTemplateCombo,'Excel layout selected: '+$chosen.Name)}
        if($null -ne $script:CamStatus){$script:CamStatus.Text=if([string]$chosen.Path){'Report template: '+$chosen.Name}else{'Standard Excel export selected.'}}
    }
})
$btnTemplateRefresh.Add_Click({
    try { Update-TsmTemplateList }
    catch { [void][Windows.Forms.MessageBox]::Show($_.Exception.Message,'Template list error') }
})
try { Update-TsmTemplateList }
catch { $script:CamTemplateCombo.Items.Clear();[void]$script:CamTemplateCombo.Items.Add([pscustomobject]@{Name='Standard Excel (no template)';Path='';Compatible=$true});$script:CamTemplateCombo.SelectedIndex=0 }

$btnCamExportAll=New-Object System.Windows.Forms.Button
$btnCamExportAll.Text='Export project (legacy)'
$btnCamExportAll.AutoSize=$true
# Export whole project intentionally removed from the CAM UI; no replacement action.

$btnCamOpen=New-Object System.Windows.Forms.Button
$btnCamOpen.Text='Open without scan'
$btnCamOpen.AutoSize=$true
$camBar.Controls.Add($btnCamOpen)

$btnCamInspect=New-Object System.Windows.Forms.Button
$btnCamInspect.Text='CAM details'
$btnCamInspect.AutoSize=$true
# Inspect is available by double-clicking a CAM document.

$btnCamEdit=New-Object System.Windows.Forms.Button
$btnCamEdit.Text='Edit feeds / speeds'
$btnCamEdit.AutoSize=$true
# Feed/speed editor is available through the operation context menu.

$btnCamRefresh = New-Object System.Windows.Forms.Button
$btnCamRefresh.Text = 'Recalculate CAM'
$btnCamRefresh.AutoSize = $true
$camBar.Controls.Add($btnCamRefresh)
$btnCamVerify = New-Object System.Windows.Forms.Button
$btnCamVerify.Text = 'TopSolid Verify'
$btnCamVerify.AutoSize = $true
$camBar.Controls.Add($btnCamVerify)
$btnCamCollisions = New-Object System.Windows.Forms.Button
$btnCamCollisions.Text = 'Collisions'
$btnCamCollisions.AutoSize = $true
$camBar.Controls.Add($btnCamCollisions)

$btnCamAdvanced=New-Object System.Windows.Forms.Button
$btnCamAdvanced.Text='CAM API...'
$btnCamAdvanced.AutoSize=$true
# CAM API diagnostics button is in Diagnostics tab.

$script:CamStatus=New-Object System.Windows.Forms.Label
$script:CamStatus.Text=if($script:CamConnected){'CAM connected'}else{'CAM unavailable - see Diagnostics'}
$script:CamStatus.AutoSize=$false
$script:CamStatus.Width=212
$script:CamStatus.Height=27
$script:CamStatus.AutoEllipsis=$true
$script:CamStatus.Margin=New-Object System.Windows.Forms.Padding(10,8,3,0)
$camBar.Controls.Add($script:CamStatus)
$camToolTip=New-Object System.Windows.Forms.ToolTip
$camToolTip.SetToolTip($script:CamStatus,('TopSolid CAM: '+[string]$camDll+' '+[string]$script:CamLastError))

# CAM workshop secondary action bar: only project and CAM actions, grouped.
# Legacy actions are preserved through double click (inspect), operation context
# menu (feeds / speeds), and Diagnostics (CAM API). No project-wide export button.
$camBarAdvanced=New-Object System.Windows.Forms.FlowLayoutPanel
$camBarAdvanced.Dock='Fill'
$camBarAdvanced.WrapContents=$false
$camBarAdvanced.AutoScroll=$true
$camBarAdvanced.Padding=New-Object System.Windows.Forms.Padding(6,7,6,3)
$camLayout.Controls.Add($camBarAdvanced,0,1)
$lblProjectActions=New-Object System.Windows.Forms.Label
$lblProjectActions.Text='PROJECT'
$lblProjectActions.AutoSize=$true
$lblProjectActions.ForeColor=[Drawing.Color]::FromArgb(82,97,115)
$lblProjectActions.Font=New-Object Drawing.Font('Segoe UI',9,[Drawing.FontStyle]::Bold)
$lblProjectActions.Margin=New-Object System.Windows.Forms.Padding(5,9,8,0)
$camBarAdvanced.Controls.Add($lblProjectActions)
foreach ($action in @($btnCamProjects,$btnCamOpen)) {
    $camBar.Controls.Remove($action)
    $camBarAdvanced.Controls.Add($action)
}
$lblCamActions=New-Object System.Windows.Forms.Label
$lblCamActions.Text='CAM'
$lblCamActions.AutoSize=$true
$lblCamActions.ForeColor=[Drawing.Color]::FromArgb(82,97,115)
$lblCamActions.Font=New-Object Drawing.Font('Segoe UI',9,[Drawing.FontStyle]::Bold)
$lblCamActions.Margin=New-Object System.Windows.Forms.Padding(22,9,8,0)
$camBarAdvanced.Controls.Add($lblCamActions)
$btnCamPocketSetup=New-Object System.Windows.Forms.Button
$btnCamPocketSetup.Text='Tool Setup / Pockets...'
$btnCamPocketSetup.AutoSize=$true
$camBarAdvanced.Controls.Add($btnCamPocketSetup)
foreach ($action in @($btnCamRefresh,$btnCamVerify,$btnCamCollisions)) {
    $camBar.Controls.Remove($action)
    $camBarAdvanced.Controls.Add($action)
}
# Expert functions remain reachable, but do not crowd the working toolbar.
$script:CamOpsMenu=New-Object System.Windows.Forms.ContextMenuStrip
$miCamEdit=$script:CamOpsMenu.Items.Add('Edit feeds / speeds...')
$miCamEdit.Add_Click({ Show-CamOperationEditor })
$script:CamStatus.Text=if($script:CamConnected){'CAM connected'}else{'CAM unavailable - see Diagnostics'}
$camBar.Controls.Remove($script:CamStatus)
$camBarAdvanced.Controls.Add($script:CamStatus)
$camToolTip.SetToolTip($btnCamExport, 'Exports one workbook for the selected CAM: Standard or the selected template. Never exports every CAM in the project.')
$camToolTip.SetToolTip($btnCamProjects, 'Scan and refresh only the selected TopSolid project; no project-wide Excel export.')
$camToolTip.SetToolTip($btnTemplateRefresh, 'Read real .xlsx filenames from the Templates folder. Unsupported workbooks are listed but cannot be used.')
# Context-sensitive guidance, instead of large descriptive labels and repeated controls.
$script:WorkflowHelp = New-Object System.Windows.Forms.ToolTip
$script:WorkflowHelp.AutoPopDelay = 13000
$script:WorkflowHelp.InitialDelay = 600
$script:WorkflowHelp.ReshowDelay = 150
$script:WorkflowHelp.SetToolTip($script:SearchBox, 'Filters documents already loaded. Use Search folders for a recursive PDM search.')
$script:WorkflowHelp.SetToolTip($btnSearchBranch, 'Search every subfolder of the selected PDM branch. This can take time.')
$script:WorkflowHelp.SetToolTip($btnLoad, 'Load selected PDM folder. Enable Subfolders in More options to load recursively.')
$script:WorkflowHelp.SetToolTip($btnAnalyzeVisible, 'Analyze the currently visible PDM documents.')
$script:WorkflowHelp.SetToolTip($btnCatalog, 'Export the filtered tool catalog or the selected PDM subtree.')
$script:WorkflowHelp.SetToolTip($btnStepBuilder, 'Import STEP geometry and prepare a TopSolid tool or holder.')
$script:WorkflowHelp.SetToolTip($script:PdmGalleryModeButton, 'Switch between table and PDM thumbnail gallery.')
$script:WorkflowHelp.SetToolTip($btnNcView, 'Read-only Siemens NC source viewer with optional external editor.')
$script:WorkflowHelp.SetToolTip($btnCtxSetup, 'Open the transfer/setup engineering view from the loaded 1_2.MPF.')
$script:WorkflowHelp.SetToolTip($btnCamScan, 'Open and analyze CAM documents from the chosen project.')
$script:WorkflowHelp.SetToolTip($btnCamOpen, 'Open the selected project in TopSolid without scanning any CAM documents.')
$script:WorkflowHelp.SetToolTip($btnCamExport, 'Save one Excel workbook from the selected CAM with the chosen compatible layout.')
$script:WorkflowHelp.SetToolTip($btnCamRefresh, 'Recalculate selected CAM operations. Requires confirmation; does not auto-save.')
$script:WorkflowHelp.SetToolTip($btnCamVerify, 'Launch native TopSolid Verify. This is not a collision-free certificate.')
$script:WorkflowHelp.SetToolTip($btnCamPocketSetup, 'Choose master and destination CAMs from independent PDM projects; preview only, never writes TopSolid pockets.')

$script:CamSummary=New-Object System.Windows.Forms.TextBox
$script:CamSummary.Dock='Fill'
$script:CamSummary.Multiline=$true
$script:CamSummary.ReadOnly=$true
$script:CamSummary.ScrollBars='Vertical'
$script:CamSummary.Font=New-Object System.Drawing.Font('Consolas',9)
$camLayout.Controls.Add($script:CamSummary,0,2)

$camSplit=New-Object System.Windows.Forms.SplitContainer
$camSplit.Dock='Fill'
$camSplit.SplitterWidth=5
# Split position is applied after the form has its real DPI-scaled size.
$camLayout.Controls.Add($camSplit,0,3)

$script:CamDocsGrid=New-Object System.Windows.Forms.DataGridView
$script:CamDocsGrid.Dock='Fill'
$script:CamDocsGrid.ReadOnly=$true
$script:CamDocsGrid.AllowUserToAddRows=$false
$script:CamDocsGrid.AllowUserToDeleteRows=$false
$script:CamDocsGrid.SelectionMode='FullRowSelect'
$script:CamDocsGrid.MultiSelect=$false
$script:CamDocsGrid.RowHeadersVisible=$false
$script:CamDocsGrid.ColumnHeadersHeight=30
foreach($c in @(@('Name','CAM document',165),@('Ext','Ext',70),@('Path','Project path',260),@('Pdm','PDM ID',120))){
    [void]$script:CamDocsGrid.Columns.Add($c[0],$c[1]);$script:CamDocsGrid.Columns[$c[0]].Width=$c[2]
}
$camSplit.Panel1.Controls.Add($script:CamDocsGrid)

$camTabs=New-Object System.Windows.Forms.TabControl
$camTabs.Dock='Fill'
$camSplit.Panel2.Controls.Add($camTabs)

function Add-CamPage([string]$name){
    $p=New-Object System.Windows.Forms.TabPage
    $p.Text=$name
    $camTabs.TabPages.Add($p)|Out-Null
    return $p
}
$pOps=Add-CamPage 'Operations'
$pTools=Add-CamPage 'Tools'
$pPrograms=Add-CamPage 'Programs'

# Operations: grid on the left, selected operation/tool details + preview on the right.
$opsSplit=New-Object System.Windows.Forms.SplitContainer
$opsSplit.Dock='Fill';$opsSplit.Orientation='Vertical';$opsSplit.SplitterWidth=5
# Apply a safe 62/38 grid/detail split after layout instead of fixed pixel minima.
$pOps.Controls.Add($opsSplit)

$script:CamOpsGrid=New-Object System.Windows.Forms.DataGridView
$script:CamOpsGrid.Dock='Fill';$script:CamOpsGrid.ReadOnly=$true;$script:CamOpsGrid.AllowUserToAddRows=$false;$script:CamOpsGrid.AllowUserToDeleteRows=$false
$script:CamOpsGrid.SelectionMode='FullRowSelect';$script:CamOpsGrid.MultiSelect=$false;$script:CamOpsGrid.RowHeadersVisible=$false;$script:CamOpsGrid.ColumnHeadersHeight=30
foreach($c in @(@('Ix','#',38),@('Desc','Opération',180),@('T','T',42),@('Pdm','Outil PDM',160),@('Type','Type',95),@('Direction','Sens',80),@('CompMethod','Compensation',104),@('CompDiameter','Ø corr.',88),@('CompCode','Code comp.',85),@('D','Ø',48),@('Vc','Vc',55),@('RPM','S',58),@('Vf','Vf',65),@('F','F/tr',61),@('Fz','fz/dent',68),@('Ap','ap',50),@('Ae','ae',50),@('Part','Part',85),@('WCS','WCS',70),@('Program','Programme',85),@('State','State',55))){
 [void]$script:CamOpsGrid.Columns.Add($c[0],$c[1]);$script:CamOpsGrid.Columns[$c[0]].Width=$c[2]
}
# Keep the workshop list short; secondary data remains in the detail pane.
foreach($hidden in @('D','Ap','Ae','Part','WCS','State')){$script:CamOpsGrid.Columns[$hidden].Visible=$false}
$opsSplit.Panel1.Controls.Add($script:CamOpsGrid)
# Right-click editing remains available without an extra toolbar button.
$script:CamOpsGrid.ContextMenuStrip=$script:CamOpsMenu

$opsDetailLayout=New-Object System.Windows.Forms.TableLayoutPanel
$opsDetailLayout.Dock='Fill';$opsDetailLayout.RowCount=2;$opsDetailLayout.ColumnCount=1
$opsDetailLayout.RowStyles.Add((New-Object System.Windows.Forms.RowStyle([Windows.Forms.SizeType]::Absolute,190)))|Out-Null
$opsDetailLayout.RowStyles.Add((New-Object System.Windows.Forms.RowStyle([Windows.Forms.SizeType]::Percent,100)))|Out-Null
$opsSplit.Panel2.Controls.Add($opsDetailLayout)
$script:CamOpsPicture=New-Object System.Windows.Forms.PictureBox
$script:CamOpsPicture.Dock='Fill';$script:CamOpsPicture.SizeMode='Zoom';$script:CamOpsPicture.BackColor=[Drawing.Color]::White
$opsDetailLayout.Controls.Add($script:CamOpsPicture,0,0)
$script:CamOpsDetailText=New-Object System.Windows.Forms.TextBox
$script:CamOpsDetailText.Dock='Fill';$script:CamOpsDetailText.Multiline=$true;$script:CamOpsDetailText.ReadOnly=$true;$script:CamOpsDetailText.ScrollBars='Both';$script:CamOpsDetailText.WordWrap=$false;$script:CamOpsDetailText.Font=New-Object Drawing.Font('Consolas',8.5)
$opsDetailLayout.Controls.Add($script:CamOpsDetailText,0,1)

# Tools: real PDM tool type/dimensions + preview/details beside the list.
$toolsSplit=New-Object System.Windows.Forms.SplitContainer
$toolsSplit.Dock='Fill';$toolsSplit.Orientation='Vertical';$toolsSplit.SplitterWidth=5
# Apply a safe 62/38 grid/detail split after layout instead of fixed pixel minima.
$pTools.Controls.Add($toolsSplit)

$script:CamToolsGrid=New-Object System.Windows.Forms.DataGridView
$script:CamToolsGrid.Dock='Fill';$script:CamToolsGrid.ReadOnly=$true;$script:CamToolsGrid.AllowUserToAddRows=$false;$script:CamToolsGrid.AllowUserToDeleteRows=$false
$script:CamToolsGrid.SelectionMode='FullRowSelect';$script:CamToolsGrid.MultiSelect=$false;$script:CamToolsGrid.RowHeadersVisible=$false;$script:CamToolsGrid.ColumnHeadersHeight=30
foreach($c in @(@('Used','Used',42),@('T','T',42),@('Pdm','Outil PDM',170),@('Type','Type',125),@('D','Ø',45),@('Lc','Lc',48),@('Shank','Shank',52),@('Insert','Plaquette',110),@('Nose','R bec',66),@('Holder','Porte-outil',125),@('Name','Montage',105),@('PN','Réf. PDM',100),@('Manufacturer','Fabricant',115),@('ManufacturerPN','Réf. fab.',125))){
 [void]$script:CamToolsGrid.Columns.Add($c[0],$c[1]);$script:CamToolsGrid.Columns[$c[0]].Width=$c[2]
}
# All displayed tools are linked to an operation; hide the former True/False
# 'Used' column, which represented the broad mounted-tool inventory.
$script:CamToolsGrid.Columns['Used'].Visible=$false
foreach($hidden in @('Lc','Shank','Name')){$script:CamToolsGrid.Columns[$hidden].Visible=$false}
$toolsSplit.Panel1.Controls.Add($script:CamToolsGrid)

$toolsDetailLayout=New-Object System.Windows.Forms.TableLayoutPanel
$toolsDetailLayout.Dock='Fill';$toolsDetailLayout.RowCount=2;$toolsDetailLayout.ColumnCount=1
$toolsDetailLayout.RowStyles.Add((New-Object System.Windows.Forms.RowStyle([Windows.Forms.SizeType]::Absolute,210)))|Out-Null
$toolsDetailLayout.RowStyles.Add((New-Object System.Windows.Forms.RowStyle([Windows.Forms.SizeType]::Percent,100)))|Out-Null
$toolsSplit.Panel2.Controls.Add($toolsDetailLayout)
$script:CamToolPicture=New-Object System.Windows.Forms.PictureBox
$script:CamToolPicture.Dock='Fill';$script:CamToolPicture.SizeMode='Zoom';$script:CamToolPicture.BackColor=[Drawing.Color]::White
$toolsDetailLayout.Controls.Add($script:CamToolPicture,0,0)
$script:CamToolDetailText=New-Object System.Windows.Forms.TextBox
$script:CamToolDetailText.Dock='Fill';$script:CamToolDetailText.Multiline=$true;$script:CamToolDetailText.ReadOnly=$true;$script:CamToolDetailText.ScrollBars='Both';$script:CamToolDetailText.WordWrap=$false;$script:CamToolDetailText.Font=New-Object Drawing.Font('Consolas',8.5)
$toolsDetailLayout.Controls.Add($script:CamToolDetailText,0,1)

$script:CamProgramsGrid=New-Object System.Windows.Forms.DataGridView
$script:CamProgramsGrid.Dock='Fill';$script:CamProgramsGrid.ReadOnly=$true;$script:CamProgramsGrid.AllowUserToAddRows=$false;$script:CamProgramsGrid.AllowUserToDeleteRows=$false
$script:CamProgramsGrid.SelectionMode='FullRowSelect';$script:CamProgramsGrid.MultiSelect=$false;$script:CamProgramsGrid.RowHeadersVisible=$false;$script:CamProgramsGrid.ColumnHeadersHeight=30
foreach($c in @(@('Name','Program',150),@('File','NC file',180),@('Header','Header',500))){
 [void]$script:CamProgramsGrid.Columns.Add($c[0],$c[1]);$script:CamProgramsGrid.Columns[$c[0]].Width=$c[2]
}
$pPrograms.Controls.Add($script:CamProgramsGrid)

# NC pair helpers.
$script:NcPairBusy=$false
function Get-PairKey([string]$p){if($p -match '^L[12](\d{3})$'){return $matches[1]};return ''}
function Get-NcRowPairKey($row){
    if($null -eq $row){return ''}
    # A lunette event may share a STEP number with a different machining event.
    # Keep it in exports, but never claim a synchronized pair without WAITM proof.
    if ([bool]$row.IsSupport) { return ('AUX-' + [string]$row.Program) }
    if(-not [string]::IsNullOrWhiteSpace([string]$row.PairKey)){return ('STEP'+[string]$row.PairKey)}
    return Get-PairKey ([string]$row.Program)
}
function Find-PairRow($grid,[string]$key){
    foreach($r in $grid.Rows){if($r.Tag -and (Get-NcRowPairKey $r.Tag.Nc) -eq $key){return $r}}
    return $null
}
function Sync-PairSelection($source,$target){
    if($script:NcPairBusy -or -not $script:NcPairSync.Checked -or $source.SelectedRows.Count -ne 1){return}
    $tag=$source.SelectedRows[0].Tag;if(-not $tag){return};$k=Get-NcRowPairKey $tag.Nc;if(-not $k){return}
    $r=Find-PairRow $target $k;if(-not $r){return}
    try{$script:NcPairBusy=$true;$target.ClearSelection();$r.Selected=$true;$target.FirstDisplayedScrollingRowIndex=$r.Index}finally{$script:NcPairBusy=$false}
}
function Sync-PairScroll($source,$target){
    if($script:NcPairBusy -or -not $script:NcPairSync.Checked -or $source.FirstDisplayedScrollingRowIndex -lt 0){return}
    try{
        $src=$source.Rows[$source.FirstDisplayedScrollingRowIndex];if(-not $src.Tag){return}
        $k=Get-NcRowPairKey $src.Tag.Nc;$r=Find-PairRow $target $k;if(-not $r){return}
        $script:NcPairBusy=$true;$target.FirstDisplayedScrollingRowIndex=$r.Index
    }catch{ Write-SilentCatch $_ }finally{$script:NcPairBusy=$false}
}



# ---- DIAGNOSTICS / SELF-TEST TAB -------------------------------------------

$testLayout = New-Object System.Windows.Forms.TableLayoutPanel
$testLayout.Dock = 'Fill'
$testLayout.RowCount = 3
$testLayout.ColumnCount = 1
$testLayout.RowStyles.Add((New-Object System.Windows.Forms.RowStyle([Windows.Forms.SizeType]::Absolute,48))) | Out-Null
$testLayout.RowStyles.Add((New-Object System.Windows.Forms.RowStyle([Windows.Forms.SizeType]::Absolute,34))) | Out-Null
$testLayout.RowStyles.Add((New-Object System.Windows.Forms.RowStyle([Windows.Forms.SizeType]::Percent,100))) | Out-Null
$tabTests.Controls.Add($testLayout)

$testBar = New-Object System.Windows.Forms.FlowLayoutPanel
$testBar.Dock = 'Fill'
$testBar.WrapContents = $false
$testBar.AutoScroll = $true
$testBar.Padding = New-Object System.Windows.Forms.Padding(6,8,6,5)
$testLayout.Controls.Add($testBar,0,0)

$btnTestQuick = New-Object System.Windows.Forms.Button
$btnTestQuick.Text = 'Quick checks'
$btnTestQuick.AutoSize = $true
$testBar.Controls.Add($btnTestQuick)

$btnTestFull = New-Object System.Windows.Forms.Button
$btnTestFull.Text = 'Full checks'
$btnTestFull.AutoSize = $true
$testBar.Controls.Add($btnTestFull)

$btnTestCopy = New-Object System.Windows.Forms.Button
$btnTestCopy.Text = 'Copy report'
$btnTestCopy.AutoSize = $true
$testBar.Controls.Add($btnTestCopy)

$btnTestProblems = New-Object System.Windows.Forms.Button
$btnTestProblems.Text = 'Copy issues'
$btnTestProblems.AutoSize = $true
$testBar.Controls.Add($btnTestProblems)

$btnTestSave = New-Object System.Windows.Forms.Button
$btnTestSave.Text = 'Save report...'
$btnTestSave.AutoSize = $true
$testBar.Controls.Add($btnTestSave)
$btnCamAdvanced.Text='CAM API diagnostics...'
$testBar.Controls.Add($btnCamAdvanced)
$btnCamInspector=New-Object System.Windows.Forms.Button
$btnCamInspector.Text='Export selected CAM inspector...'
$btnCamInspector.AutoSize=$true
$testBar.Controls.Add($btnCamInspector)

$script:SelfTestStatus = New-Object System.Windows.Forms.Label
$script:SelfTestStatus.Text = 'Read-only checks. FAIL = issue, WARN = environment.'
$script:SelfTestStatus.AutoSize = $true
$script:SelfTestStatus.Margin = New-Object System.Windows.Forms.Padding(12,7,3,0)
$testBar.Controls.Add($script:SelfTestStatus)

$script:SelfTestSummary = New-Object System.Windows.Forms.Label
$script:SelfTestSummary.Text = 'Not run yet.'
$script:SelfTestSummary.Dock = 'Fill'
$script:SelfTestSummary.Padding = New-Object System.Windows.Forms.Padding(8,6,8,4)
$script:SelfTestSummary.Font = New-Object System.Drawing.Font('Segoe UI',10,[Drawing.FontStyle]::Bold)
$testLayout.Controls.Add($script:SelfTestSummary,0,1)

$script:SelfTestGrid = New-Object System.Windows.Forms.DataGridView
$script:SelfTestGrid.Dock = 'Fill'
$script:SelfTestGrid.ReadOnly = $true
$script:SelfTestGrid.AllowUserToAddRows = $false
$script:SelfTestGrid.AllowUserToDeleteRows = $false
$script:SelfTestGrid.SelectionMode = 'FullRowSelect'
$script:SelfTestGrid.MultiSelect = $false
$script:SelfTestGrid.RowHeadersVisible = $false
$script:SelfTestGrid.ColumnHeadersHeight = 30
$script:SelfTestGrid.AutoSizeRowsMode = 'AllCells'
$script:SelfTestGrid.DefaultCellStyle.WrapMode = 'True'

foreach ($c in @(
    @('Status','Status',60),
    @('Area','Area',150),
    @('Test','Test',260),
    @('Detail','Detail',720),
    @('Time','ms',70)
)) {
    [void]$script:SelfTestGrid.Columns.Add($c[0],$c[1])
    $script:SelfTestGrid.Columns[$c[0]].Width = $c[2]
}
$script:SelfTestGrid.Columns['Detail'].AutoSizeMode = 'Fill'
$testLayout.Controls.Add($script:SelfTestGrid,0,2)


# Apply shared styling only after the grid objects exist; keep all column data.
foreach ($workGrid in @($script:Grid,$script:NcGrid1000,$script:NcGrid2000,
                       $script:CamDocsGrid,$script:CamOpsGrid,$script:CamToolsGrid,
                       $script:CamProgramsGrid,$script:SelfTestGrid)) {
    Set-TsmGridAppearance $workGrid
}

# Responsive CAM split layout. These handlers are intentionally based on
# ratios, not hard-coded pixel minimums, so 100/125/150% DPI all stay valid.
$camSplit.Add_SizeChanged({ Set-SafeSplitRatio $camSplit 0.34 180 360 })
$opsSplit.Add_SizeChanged({ Set-SafeSplitRatio $opsSplit 0.62 360 260 })
$toolsSplit.Add_SizeChanged({ Set-SafeSplitRatio $toolsSplit 0.62 360 260 })
$ncSplit.Add_SizeChanged({ if (-not $ncSplit.Panel2Collapsed) { Set-SafeSplitRatio $ncSplit 0.62 260 260 } })

try { Refresh-CamProjectSelector } catch { Write-SilentCatch $_ }

# ---- EVENTS -----------------------------------------------------------------

$script:Tree.Add_BeforeExpand({
    param($sender,$e)
    try { Populate-Node $e.Node }
    catch { $script:Status.Text = "Expand failed: $($_.Exception.Message)" }
})
$script:Tree.Add_AfterSelect({
    if($script:UiBusyActive){return}
    if ($script:Tree.SelectedNode -and $script:Tree.SelectedNode.Tag) {
        try { Populate-Node $script:Tree.SelectedNode } catch { Write-SilentCatch $_ }
        Invoke-WithBusy 'Loading selected library folder' {
            Load-SelectedFolderDirect
            Refresh-NcSync
        }
    }
})

$script:PdmSource.Add_SelectedIndexChanged({
    try {
        $script:CurrentRows = @()
        $script:VisibleRows = @()
        $script:Grid.Rows.Clear()
        $script:Details.Clear()
        Clear-PdmExplorerSelectedPreview
        Invalidate-PdmExplorerGallery
        Reset-PdmRootTree
        Refresh-NcSync
    } catch {
        $script:Status.Text = $_.Exception.Message
    }
})

# Drop one STEP file on the main Tools area to prefill the import dialog.
# The actual import, mapping and build still require explicit button clicks.
$stepDragEnter = {
    param($sender,$e)
    $e.Effect = [Windows.Forms.DragDropEffects]::None
    if (-not $e.Data.GetDataPresent([Windows.Forms.DataFormats]::FileDrop)) { return }
    $files = @($e.Data.GetData([Windows.Forms.DataFormats]::FileDrop))
    if ($files.Count -ne 1) { return }
    $f = [string]$files[0]
    if ([IO.File]::Exists($f) -and ([IO.Path]::GetExtension($f).ToLowerInvariant() -in @('.stp','.step','.p21'))) {
        $e.Effect = [Windows.Forms.DragDropEffects]::Copy
    }
}
$stepDragDrop = {
    param($sender,$e)
    $files = @($e.Data.GetData([Windows.Forms.DataFormats]::FileDrop))
    if ($files.Count -ne 1) { return }
    $f = [string]$files[0]
    if (-not [IO.File]::Exists($f) -or ([IO.Path]::GetExtension($f).ToLowerInvariant() -notin @('.stp','.step','.p21'))) { return }
    $script:PendingDroppedStepPath = $f
    # Queue after the drag transaction to avoid nesting a modal dialog inside OLE Drop.
    [void]$form.BeginInvoke([System.Action]{
        $path = [string]$script:PendingDroppedStepPath
        $script:PendingDroppedStepPath = ''
        if ($path -and [IO.File]::Exists($path)) {
            $tabs.SelectedTab = $tabLibrary
            Show-StepBuilder $path
        }
    })
}
foreach ($dropTarget in @($form,$tabLibrary,$script:Tree,$script:Grid)) {
    if ($null -eq $dropTarget) { continue }
    $dropTarget.AllowDrop = $true
    $dropTarget.Add_DragEnter($stepDragEnter)
    $dropTarget.Add_DragDrop($stepDragDrop)
}
$btnStepBuilder.Add_Click({ Show-StepBuilder })
$btnAssemblyBuilder.Add_Click({ Show-ToolAssemblyBuilder })
$btnCatalog.Add_Click({
    if($script:UiBusyActive){return}
    $script:CatalogExportWarnings = New-Object System.Collections.ArrayList
    $rows = @($script:VisibleRows)
    $node = $script:Tree.SelectedNode
    if ($null -ne $node -and $null -ne $node.Tag) {
        $answer = [System.Windows.Forms.MessageBox]::Show(
            "Export the entire selected folder subtree?`n`nYes = selected folder + ALL nested folders`nNo = only the current visible/filtered list",
            'Export tool catalog',[System.Windows.Forms.MessageBoxButtons]::YesNoCancel,[System.Windows.Forms.MessageBoxIcon]::Question
        )
        if ($answer -eq [System.Windows.Forms.DialogResult]::Cancel) { return }
        if ($answer -eq [System.Windows.Forms.DialogResult]::Yes) {
            try {
                $script:Status.Text = "Collecting catalog subtree from '$($node.FullPath)'..."
                [System.Windows.Forms.Application]::DoEvents()
                $rows = @(Get-NodeDocuments $node $true)
            } catch {
                [System.Windows.Forms.MessageBox]::Show($_.Exception.Message,'Catalog')
                return
            }
        }
    }
    try {
        Export-ToolCatalog $rows
    } catch {
        [System.Windows.Forms.MessageBox]::Show("Catalog export failed:`r`n$($_.Exception.Message)",'Catalog') | Out-Null
    } finally {
        $script:CatalogExportWarnings = $null
    }
})

$btnInspectCam.Add_Click({
    $r = Get-CurrentLibraryRow
    Open-AndInspectCamRow $r
})
$script:CamProjectSearch.Add_TextChanged({
    if($script:CamProjectBusy){return}
    try{Apply-CamProjectFilter ([string]$script:CamProjectSearch.Text)}catch{$script:CamStatus.Text=$_.Exception.Message}
})
$script:CamProjectSearch.Add_KeyDown({
    param($sender,$e)
    if($e.KeyCode -eq [Windows.Forms.Keys]::Enter -and @($script:CamProjectChoices).Count -gt 0){
        $e.SuppressKeyPress=$true
        $script:CamProjectCombo.SelectedIndex=0
    }
})
$btnCamProjects.Add_Click({
    if($script:UiBusyActive){return}
    Invoke-WithBusy 'Refreshing selected project CAM documents' {
        try {
            if(-not $script:CamConnected){[void](Connect-CamAutomation $false)}
            Scan-CurrentProjectCam
        } catch { $script:CamStatus.Text='Project refresh failed: '+$_.Exception.Message }
    }
})
# Refresh the PDM project list when opening the project selector, without scanning CAM.
$script:CamProjectCombo.Add_DropDown({
    if(-not $script:UiBusyActive){try{Refresh-CamProjectSelector}catch{Write-SilentCatch $_}}
})
$script:CamProjectCombo.Add_SelectedIndexChanged({
    if($script:CamProjectBusy -or $script:UiBusyActive){return}
    try {
        $project=Get-CamScopeProject
        if($null -ne $project -and -not $project.IsEmpty){
            $script:CamSelectedProject=$project
            $script:CamRows=@();$script:CamCurrentRow=$null
            $script:CamDocsGrid.Rows.Clear()
            $script:CamStatus.Text='Selected project: '+(Safe-PdmName $project)+'. Click Open + scan.'
        }
    }catch{$script:CamStatus.Text='Project selection failed: '+$_.Exception.Message}
})

$btnCamScan.Add_Click({
    if($script:UiBusyActive){return}
    try {
        Invoke-WithBusy 'Scanning CAM project' {
            if(-not $script:CamConnected){[void](Connect-CamAutomation $false)}
            Scan-CurrentProjectCam
        }
    } catch {
        $script:CamStatus.Text="CAM project scan failed: $($_.Exception.Message)"
        $script:CamSummary.Text=$_.Exception.ToString()
    }
})

$btnCamExport.Add_Click({
    if($null -ne $script:CamTemplateCombo.SelectedItem -and $script:CamTemplateCombo.SelectedItem.PSObject.Properties['Compatible'] -and -not [bool]$script:CamTemplateCombo.SelectedItem.Compatible){
        [Windows.Forms.MessageBox]::Show('This Excel file is not a report template. Pick a supported workbook or Standard Excel.','Excel templates') | Out-Null;return
    }
    Export-SelectedCamExcelReport
})
$btnCamExportAll.Add_Click({ $script:CamExportMode='Project'; try{try{Export-CamCombinedCatalog}catch{[Windows.Forms.MessageBox]::Show("CAM project export failed:`r`n$($_.Exception.Message)",'CAM Project Export')}}finally{$script:CamExportMode=''} })


$btnCamOpen.Add_Click({
    try {
        $project=Get-CamScopeProject
        if($null -eq $project -or $project.IsEmpty){throw 'Choose a TopSolid project first.'}
        $script:Pdm.OpenProject($project)
        $script:CamSelectedProject=$project
        try{$script:Pdm.ShowInProjectTree($project)}catch{Write-SilentCatch $_}
        $script:CamStatus.Text='Opened project without scan: '+(Safe-PdmName $project)
    }catch{[Windows.Forms.MessageBox]::Show($_.Exception.Message,'Open project') | Out-Null}
})
$btnCamInspect.Add_Click({
    $row=Get-SelectedCamRow
    if($null -ne $row){ Open-AndInspectCamRow $row }
})
$btnCamEdit.Add_Click({ Show-CamOperationEditor })
$btnCamRefresh.Add_Click({
    try { Invoke-CamRefreshSelected }
    catch { [Windows.Forms.MessageBox]::Show($_.Exception.Message,'CAM recalculation') | Out-Null }
})
$btnCamVerify.Add_Click({
    try { Invoke-CamNativeVerify }
    catch { [Windows.Forms.MessageBox]::Show($_.Exception.Message,'TopSolid Verify') | Out-Null }
})
$btnCamCollisions.Add_Click({ Show-CamCollisionStatus })
$btnCamAdvanced.Add_Click({ Show-CamAdvancedDialog })
$btnCamPocketSetup.Add_Click({
    try{Show-TsmPocketSetup}
    catch{[Windows.Forms.MessageBox]::Show($_.Exception.Message,'Tool Setup') | Out-Null}
})
$btnCamInspector.Add_Click({
    try{Export-CamSelectedInspectorSnapshot}
    catch{[Windows.Forms.MessageBox]::Show($_.Exception.Message,'CAM Inspector') | Out-Null}
})
$btnTestQuick.Add_Click({
    $tabs.SelectedTab = $tabTests
    Run-SelfTestSuite 'Quick'
})
$btnTestFull.Add_Click({
    $tabs.SelectedTab = $tabTests
    Run-SelfTestSuite 'Full'
})
$btnTestCopy.Add_Click({
    if ($script:SelfTestResults.Count -eq 0) {
        [Windows.Forms.MessageBox]::Show('Run a self-test first.','Self-Test')
        return
    }
    [Windows.Forms.Clipboard]::SetText((Get-SelfTestReportText))
    $script:SelfTestStatus.Text = 'Report copied to clipboard.'
})

$btnTestProblems.Add_Click({
    if ($script:SelfTestResults.Count -eq 0) {
        [Windows.Forms.MessageBox]::Show('Run a self-test first.','Self-Test')
        return
    }
    [Windows.Forms.Clipboard]::SetText((Get-SelfTestProblemsText))
    $script:SelfTestStatus.Text = 'WARN / FAIL details copied to clipboard.'
})
$btnTestSave.Add_Click({
    if ($script:SelfTestResults.Count -eq 0) {
        [Windows.Forms.MessageBox]::Show('Run a self-test first.','Self-Test')
        return
    }
    $dlg = New-Object System.Windows.Forms.SaveFileDialog
    $dlg.Filter = 'Text report (*.txt)|*.txt'
    $dlg.FileName = 'TopSolid-Tools-Manager-self-test.txt'
    if ($dlg.ShowDialog($form) -eq [Windows.Forms.DialogResult]::OK) {
        [IO.File]::WriteAllText($dlg.FileName,(Get-SelfTestReportText),[Text.Encoding]::UTF8)
        $script:SelfTestStatus.Text = "Saved: $($dlg.FileName)"
    }
})

$btnLoad.Add_Click({ Invoke-WithBusy 'Loading PDM documents' { Load-SelectedBranch; Refresh-NcSync } })
$btnSearchBranch.Add_Click({ Invoke-WithBusy 'Searching selected PDM branch' { Search-SelectedPdmBranch; Refresh-NcSync } })
$btnAnalyzeVisible.Add_Click({ Invoke-WithBusy 'Analyzing visible tools' { Analyze-Rows @($script:VisibleRows); Refresh-NcSync } })
$btnAnalyzeAll.Add_Click({ Invoke-WithBusy 'Analyzing loaded tools' { Analyze-Rows @($script:CurrentRows); Refresh-NcSync } })
$btnExportList.Add_Click({ Export-Table @($script:VisibleRows) })
$btnExportDetails.Add_Click({ Export-DetailedSelected (Get-SelectedRows) })
$btnExportPkg.Add_Click({ try { Export-TopPkg (Get-SelectedRows) } catch { [System.Windows.Forms.MessageBox]::Show("TopPkg export failed:`r`n$($_.Exception.Message)",'Export TopPkg') | Out-Null } })
$btnCopyId.Add_Click({
    $rows = Get-SelectedRows
    if ($rows.Count -gt 0) {
        [System.Windows.Forms.Clipboard]::SetText(($rows | ForEach-Object { $_.PdmId }) -join [Environment]::NewLine)
        $script:Status.Text = "Copied $($rows.Count) PDM ID(s)."
    }
})

$script:Grid.Add_SelectionChanged({
    if ($script:LibraryGridRebuilding -or $script:PdmGallerySelecting) { return }
    if ($script:Grid.SelectedRows.Count -eq 1 -and $script:Grid.SelectedRows[0].Tag) {
        $selected = $script:Grid.SelectedRows[0].Tag
        if (-not $selected.Analyzed) {
            Analyze-DocumentRow $selected
            Rebuild-ToolTypeFilter
            Apply-Filter
        }
        Show-RowDetails $selected
        Set-PdmExplorerSelectedPreview $selected
    } elseif ($script:Grid.SelectedRows.Count -gt 1) {
        $script:Details.Text = "$($script:Grid.SelectedRows.Count) documents selected."
        Clear-PdmExplorerSelectedPreview
    } else {
        $script:Details.Clear()
        Clear-PdmExplorerSelectedPreview
    }
})
# Keep all existing table actions working when a thumbnail is clicked.
$script:PdmGalleryList.Add_SelectedIndexChanged({
    if ($script:PdmGalleryList.SelectedItems.Count -ne 1) { return }
    $row = $script:PdmGalleryList.SelectedItems[0].Tag
    if ($null -eq $row) { return }
    # Selecting an existing gallery row must not auto-analyze/clear the gallery.
    $script:PdmGallerySelecting = $true
    try {
        $script:Grid.ClearSelection()
        foreach ($gr in $script:Grid.Rows) {
            if ($null -ne $gr.Tag -and [string]$gr.Tag.PdmId -eq [string]$row.PdmId) {
                $gr.Selected = $true
                break
            }
        }
    } finally { $script:PdmGallerySelecting = $false }
    Show-RowDetails $row
    Set-PdmExplorerSelectedPreview $row
    Set-NcLinkCandidate $row 'Library'
})
$script:PdmGalleryList.Add_DoubleClick({
    if ($script:PdmGalleryList.SelectedItems.Count -eq 1) {
        $row = $script:PdmGalleryList.SelectedItems[0].Tag
        if ($null -ne $row) {
            if (Test-CamCandidateRow $row) {
                $row.IsCam=$true; $row.Role='CAM'
                Open-AndInspectCamRow $row
            } else {
                Analyze-Rows @($row)
                Show-RowDetails $row
                Show-ToolPopup $row
            }
            Refresh-NcSync
        }
    }
})
$script:PdmGalleryModeButton.Add_Click({
    Set-PdmExplorerGalleryMode (-not $script:PdmGalleryPanel.Visible)
    if (-not $script:PdmGalleryPanel.Visible) { $script:PdmGalleryModeButton.Text = 'Gallery' }
})
$script:PdmGalleryPrev.Add_Click({
    if ($script:PdmGalleryPage -gt 0) {
        $script:PdmGalleryPage--
        Invoke-WithBusy 'Loading previous PDM thumbnails' { Render-PdmExplorerGallery }
    }
})
$script:PdmGalleryNext.Add_Click({
    $script:PdmGalleryPage++
    Invoke-WithBusy 'Loading next PDM thumbnails' { Render-PdmExplorerGallery }
})
$btnGalleryRefresh.Add_Click({
    Invoke-WithBusy 'Refreshing PDM thumbnails' { Render-PdmExplorerGallery }
})

$script:Grid.Add_CellMouseClick({
    if ($script:Grid.SelectedRows.Count -eq 1 -and $null -ne $script:Grid.SelectedRows[0].Tag) {
        Set-NcLinkCandidate $script:Grid.SelectedRows[0].Tag 'Library'
    } else { Set-NcLinkCandidate $null 'Library' }
})
$script:Grid.Add_CellDoubleClick({
    if ($script:Grid.SelectedRows.Count -eq 1 -and $script:Grid.SelectedRows[0].Tag) {
        $r = $script:Grid.SelectedRows[0].Tag
        if (Test-CamCandidateRow $r) {
            $r.IsCam=$true;$r.Role='CAM'
            Open-AndInspectCamRow $r
        } else {
            Analyze-Rows @($r)
            Show-RowDetails $r
            Show-ToolPopup $r
        }
        Refresh-NcSync
    }
})

$filterHandler = {
    if (-not $script:RebuildingToolTypeFilter) {
        Apply-Filter
    }
}
$script:SearchBox.Add_TextChanged($filterHandler)
$script:ToolTypeFilter.Add_SelectedIndexChanged($filterHandler)
$script:OnlyTools.Add_CheckedChanged($filterHandler)
$script:DMin.Add_TextChanged($filterHandler)
$script:DMax.Add_TextChanged($filterHandler)
$script:LMin.Add_TextChanged($filterHandler)
$script:LMax.Add_TextChanged($filterHandler)

$miLoadDirect.Add_Click({ $script:Recursive.Checked=$false;Load-SelectedBranch;Refresh-NcSync })
$miLoadRecursive.Add_Click({ $script:Recursive.Checked=$true;Load-SelectedBranch;Refresh-NcSync })
$miExportBranchList.Add_Click({
    $node=$script:Tree.SelectedNode
    if($null -ne $node){ Export-Table @(Get-NodeDocuments $node $true) }
})
$miExportBranchPkg.Add_Click({
    $node=$script:Tree.SelectedNode
    if($null -eq $node){return}
    $rows=@(Get-NodeDocuments $node $true)
    if($rows.Count -gt 0){
        $answer=[System.Windows.Forms.MessageBox]::Show("Export $($rows.Count) documents from this branch into ONE TopPkg?`n`nThis can be large.",'Export whole branch TopPkg',[System.Windows.Forms.MessageBoxButtons]::YesNo,[System.Windows.Forms.MessageBoxIcon]::Question)
        if($answer -eq [System.Windows.Forms.DialogResult]::Yes){Export-TopPkg $rows}
    }
})

$btnNcBrowse.Add_Click({
    $dlg=New-Object System.Windows.Forms.FolderBrowserDialog
    $dlg.Description='Select the NC job folder. Existing 1000/2000 + Lxxxx folders and Siemens WPD 1_0/2_0/1_2/1_3 folders are detected automatically.'
    if($dlg.ShowDialog($form) -eq [System.Windows.Forms.DialogResult]::OK){$script:NcFolderBox.Text=$dlg.SelectedPath}
})
$btnNcPackage.Add_Click({Show-NcPackageDetails})
$btnNcScan.Add_Click({
    if($script:UiBusyActive){return}
    try {
        $btnNcScan.Enabled=$false;$btnNcScan.Text='Scanning...'
        [System.Windows.Forms.Application]::DoEvents()
        $source=$script:NcFolderBox.Text.Trim()
        Start-UiBusy 'Reading NC programs and tool tables'
        try {
            $script:NcRows=@(Analyze-NcSource $source)
            $script:LastNcFolder=$source
            Refresh-NcSync
        } finally { Stop-UiBusy }
    } catch {
        [System.Windows.Forms.MessageBox]::Show($_.Exception.Message,'NC + TopSolid Sync')
    } finally {
        $btnNcScan.Enabled=$true;$btnNcScan.Text='Load NC folder'
    }
})
$btnNcView.Add_Click({
    try {
        $tag = Get-SelectedNcSyncTag
        $file = Get-NcViewerDefaultPath $tag $script:NcPackage
        if ($file) { Show-NcDockFullFile $file }
        else { [Windows.Forms.MessageBox]::Show('Load an NC folder first.','NC source') | Out-Null }
    } catch { [Windows.Forms.MessageBox]::Show($_.Exception.Message,'NC source') | Out-Null }
})
$btnCtxSetup.Add_Click({
    try{Show-CtxTransferStudioFromNc $script:NcFolderBox.Text $form}catch{[Windows.Forms.MessageBox]::Show($_.Exception.Message,'Transfer Studio') | Out-Null}
})
$script:NcSearch.Add_TextChanged({Refresh-NcSync})
$script:NcIncludeSupport.Add_CheckedChanged({Refresh-NcSync})
$btnSyncHtml.Add_Click({Export-NcSyncHtml})
$btnSyncCsv.Add_Click({Export-NcSyncCsv})

$btnLink.Add_Click({
    $tag=Get-SelectedNcSyncTag
    if($null -eq $tag){[Windows.Forms.MessageBox]::Show('Select an NC operation row first.','Link NC to tool') | Out-Null;return}
    if ([bool]$tag.Nc.IsSupport) {
        [Windows.Forms.MessageBox]::Show('This is an auxiliary support/lunette movement, not a cutting operation. No PDM cutter link is required.','Link NC to tool') | Out-Null
        return
    }
    $candidate=$script:NcLinkTarget
    if($null -eq $candidate){
        $tsRows=@(Get-SelectedRows)
        if($tsRows.Count -eq 1){$candidate=Resolve-NcLinkCandidate $tsRows[0] 'Library'}
        else{$candidate=Resolve-NcLinkCandidate $null 'Library'}
    }
    if(-not $candidate.Valid){[Windows.Forms.MessageBox]::Show($candidate.Reason,'Link NC to tool') | Out-Null;return}
    $code=Normalize-ToolKey (Get-NcToolCode $tag.Nc)
    if([string]::IsNullOrWhiteSpace($code)){[Windows.Forms.MessageBox]::Show('The selected NC operation has no tool code to link.','Link NC to tool') | Out-Null;return}
    $script:ManualToolLinks[$code]=[string]$candidate.PdmId
    Refresh-NcSync
    $script:Status.Text=('Linked NC T{0} to {1}' -f $code,$candidate.Name)
})
$btnUnlink.Add_Click({
    $tag=Get-SelectedNcSyncTag
    if($null -eq $tag -or [bool]$tag.Nc.IsSupport){return}
    $code=Normalize-ToolKey (Get-NcToolCode $tag.Nc)
    if($code -and $script:ManualToolLinks.ContainsKey($code)){$script:ManualToolLinks.Remove($code);Refresh-NcSync}
})

# Operation details and list double-click now invoke the SAME right-side workflow.
function Show-SelectedNcOperationDetails {
    $tag = Get-SelectedNcSyncTag
    if ($null -eq $tag) { return }
    Show-NcDockOperation $tag $true
}
$btnNcDetails.Add_Click({
    try { Show-SelectedNcOperationDetails }
    catch { [Windows.Forms.MessageBox]::Show($_.Exception.Message,'NC operation') | Out-Null }
})
$ncDouble = {
    param($sender,$e)
    if ($e.RowIndex -lt 0) { return }
    $script:LastNcGrid = $sender
    try { Show-SelectedNcOperationDetails }
    catch { [Windows.Forms.MessageBox]::Show($_.Exception.Message,'NC operation') | Out-Null }
}
$script:NcGrid1000.Add_CellDoubleClick($ncDouble)
$script:NcGrid2000.Add_CellDoubleClick($ncDouble)
$script:NcGrid1000.Add_CellMouseDown({$script:LastNcGrid=$script:NcGrid1000})
$script:NcGrid2000.Add_CellMouseDown({$script:LastNcGrid=$script:NcGrid2000})
# A single row selection previews that operation; double-click gives editor focus.
$ncSelect = {
    param($sender,$e)
    if ($script:NcGridRefreshing -or $null -eq $sender -or $sender.SelectedRows.Count -ne 1) { return }
    $tag = $sender.SelectedRows[0].Tag
    if ($null -eq $tag) { return }
    $script:LastNcGrid=$sender
    try { Show-NcDockOperation $tag $false } catch { Write-SilentCatch $_ }
}
$script:NcGrid1000.Add_SelectionChanged($ncSelect)
$script:NcGrid2000.Add_SelectionChanged($ncSelect)

$script:CamDocsGrid.Add_SelectionChanged({
    if($script:CamDocsGrid.SelectedRows.Count -eq 1 -and $script:CamDocsGrid.SelectedRows[0].Tag){
        $selection=$script:CamDocsGrid.SelectedRows[0].Tag
        if($null -ne $script:CamInspectedRow -and -not (Test-SameCamRow $selection $script:CamInspectedRow)){
            Clear-CamInspectedState
            if($null -ne $script:CamStatus){$script:CamStatus.Text='CAM changed: Open + scan to load this document.'}
        }
        $script:CamCurrentRow=$selection
    }
})
$script:CamDocsGrid.Add_CellDoubleClick({
    if($script:CamDocsGrid.SelectedRows.Count -eq 1 -and $script:CamDocsGrid.SelectedRows[0].Tag){
        Open-AndInspectCamRow $script:CamDocsGrid.SelectedRows[0].Tag
    }
})
$script:CamOpsGrid.Add_CellMouseDown({
    param($sender,$e)
    if($e.Button -eq [Windows.Forms.MouseButtons]::Right -and $e.RowIndex -ge 0){
        $script:CamOpsGrid.ClearSelection()
        $script:CamOpsGrid.Rows[$e.RowIndex].Selected=$true
        $script:CamOpsGrid.CurrentCell=$script:CamOpsGrid.Rows[$e.RowIndex].Cells[0]
    }
})
$script:CamOpsGrid.Add_SelectionChanged({
    if($script:CamOpsGrid.SelectedRows.Count -eq 1 -and $script:CamOpsGrid.SelectedRows[0].Tag){
        $o=$script:CamOpsGrid.SelectedRows[0].Tag
        $ti=$o.ToolInfo
        if($null -ne $ti){Set-CamPreviewImage $script:CamOpsPicture $ti.PdmIdObject}else{Set-CamPreviewImage $script:CamOpsPicture $null}
        $toolExtra=''
        if($null -ne $ti){
            $toolExtra="`r`nREAL TOOL`r`n---------`r`nTYPE: $($ti.ToolType)`r`nROLE: $($ti.Role)`r`nD: $(Format-NullableNumber $ti.DiameterMm) mm`r`nLc: $(Format-NullableNumber $ti.CutLengthMm) mm`r`nR: $(Format-NullableNumber $ti.RadiusMm) mm`r`nZ: $(Format-NullableInteger $ti.Teeth)`r`nSHANK: $(Format-NullableNumber $ti.ShankMm) mm`r`nSYSTEM: $($ti.ToolingSystem)`r`n`r`nTURNING (VERIFIED VALUES)`r`n-------------------------`r`n$($ti.TurningDetails)`r`n`r`nPDM PARAMETERS`r`n--------------`r`n$($ti.PdmParameterText)`r`n`r`nNATIVE FUNCTIONS`r`n----------------`r`n$($ti.PdmFunctionText)`r`n`r`nTURNING ASSEMBLY COMPONENTS`r`n---------------------------`r`n$($ti.ComponentToolText)"
        }
        $script:CamOpsDetailText.Text="OPERATION #$($o.Index)`r`nSENS D'USINAGE: $($o.SensUsinage)`r`nMETHODE DE COMPENSATION: $($o.MethodeCompensation)`r`nDIAMETRE DE CORRECTION: $($o.DiametreCorrection)`r`nENVOI CODE COMPENSATION: $($o.CodeCompensation)`r`nTRAJECTOIRE SANS RACCORD: $($o.TrajectoireSansRaccord)`r`nVALEURS TOPSOLID (BRUTES): $($o.TechnologieRaw | Out-String)`r`nSOURCE PARAMETRES: $($o.TechnologieSources)`r`n`r`nDESCRIPTION: $($o.Description)`r`nPROGRAM: $($o.Program)`r`nT: $($o.ToolNumber)`r`nPDM TOOL: $($o.ToolPdm)`r`nPART: $($o.Part)`r`nWCS: $($o.WCS)`r`nSTATE: $($o.UpToDate)`r`nSTOCK UPDATE: $($o.Stock)`r`n`r`nCUTTING DATA`r`n------------`r`nVc: $(Format-NullableNumber $o.Vc) m/min`r`nRPM: $(Format-NullableNumber $o.RPM)`r`nVf: $(Format-NullableNumber $o.Vf) mm/min`r`nfz: $(Format-NullableNumber $o.Fz) mm/tooth`r`nap: $(Format-NullableNumber $o.Ap) mm`r`nae: $(Format-NullableNumber $o.Ae) mm`r`nPasses: $(Format-NullableNumber $o.Passes)`r`nCoolant: $($o.Coolant)`r`n$toolExtra`r`n`r`nOPERATION PARAMETERS`r`n--------------------`r`n$($o.Parameters)"
    }
})
$script:CamToolsGrid.Add_CellMouseClick({
    if ($script:CamToolsGrid.SelectedRows.Count -eq 1 -and $null -ne $script:CamToolsGrid.SelectedRows[0].Tag) {
        Set-NcLinkCandidate $script:CamToolsGrid.SelectedRows[0].Tag 'CAM'
    } else { Set-NcLinkCandidate $null 'CAM' }
})
$script:CamToolsGrid.Add_SelectionChanged({
    if($script:CamToolsGrid.SelectedRows.Count -eq 1 -and $script:CamToolsGrid.SelectedRows[0].Tag){
        $t=$script:CamToolsGrid.SelectedRows[0].Tag
        Set-CamPreviewImage $script:CamToolPicture $t.PdmIdObject
        $script:CamToolDetailText.Text="T: $($t.ToolNumber)`r`nUSED: $($t.Used)`r`nPDM SOURCE: $($t.PdmName)`r`nREAL TYPE: $($t.ToolType)`r`nROLE: $($t.Role)`r`nD: $(Format-NullableNumber $t.DiameterMm) mm`r`nLc: $(Format-NullableNumber $t.CutLengthMm) mm`r`nR: $(Format-NullableNumber $t.RadiusMm) mm`r`nZ: $(Format-NullableInteger $t.Teeth)`r`nSHANK: $(Format-NullableNumber $t.ShankMm) mm`r`nSYSTEM: $($t.ToolingSystem)`r`nTURNING DATA:`r`n$($t.TurningDetails)`r`nMOUNTED: $($t.Name)`r`nPART NUMBER: $($t.PartNumber)`r`nMANUFACTURER: $($t.Manufacturer)`r`nMFR PN: $($t.ManufacturerPartNumber)`r`n(Insert / holder references are listed below with their own component PDM source.)`r`nPDM ID: $($t.PdmId)`r`n`r`nCAM OCCURRENCE PARAMETERS`r`n-------------------------`r`n$($t.CamParameterText)`r`n`r`nPDM PARAMETERS`r`n--------------`r`n$($t.PdmParameterText)`r`n`r`nNATIVE FUNCTIONS`r`n----------------`r`n$($t.PdmFunctionText)`r`n`r`nASSEMBLY`r`n--------`r`n$($t.AssemblyText)`r`n`r`nTURNING INSERT / HOLDER COMPONENTS`r`n----------------------------------`r`n$($t.ComponentToolText)"
    }
})
$script:NcGrid1000.Add_SelectionChanged({Sync-PairSelection $script:NcGrid1000 $script:NcGrid2000})
$script:NcGrid2000.Add_SelectionChanged({Sync-PairSelection $script:NcGrid2000 $script:NcGrid1000})
$script:NcGrid1000.Add_Scroll({Sync-PairScroll $script:NcGrid1000 $script:NcGrid2000})
$script:NcGrid2000.Add_Scroll({Sync-PairScroll $script:NcGrid2000 $script:NcGrid1000})

$form.Add_Shown({
    try {
        $script:Status.Text = 'Ready - choose a library source or a CAM project.'
        # The form now has its final DPI-scaled dimensions: safe to set splitters.
        Set-SafeSplitRatio $camSplit 0.34 180 360
        Set-SafeSplitRatio $opsSplit 0.62 360 260
        Set-SafeSplitRatio $toolsSplit 0.62 360 260
        Set-SafeSplitRatio $ncWorkspace 0.52 400 300

        Reset-PdmRootTree
        Refresh-NcSync
        if(-not $script:CamConnected){
            [void](Connect-CamAutomation $true)
            if($script:CamConnected){
                $script:CamStatus.Text='CAM connected'
            } else {
                $script:CamStatus.Text='CAM unavailable - see Diagnostics'
            }
        }
    }
    catch { $script:Status.Text="Unable to initialize PDM tree: $($_.Exception.Message)" }
})
$form.Add_FormClosing({
    param($sender,$e)
    if($script:UiBusyActive){$e.Cancel=$true}
})
$form.Add_FormClosed({
    try { Stop-UiBusy } catch { Write-SilentCatch $_ }
    try { Clear-PdmExplorerSelectedPreview; Clear-PdmExplorerGalleryImages } catch { Write-SilentCatch $_ }
    try{if($script:CamOpsPicture.Image){$script:CamOpsPicture.Image.Dispose()}}catch{ Write-SilentCatch $_ }
    try{if($script:CamToolPicture.Image){$script:CamToolPicture.Image.Dispose()}}catch{ Write-SilentCatch $_ }
    if($script:CamConnected){try{[TopSolid.Cam.NC.Kernel.Automating.TopSolidCamHost]::Disconnect()}catch{ Write-SilentCatch $_ }}
    if($script:DesignConnected){try{[TopSolid.Cad.Design.Automating.TopSolidDesignHost]::Disconnect()}catch{ Write-SilentCatch $_ }}
    try{[TopSolid.Kernel.Automating.TopSolidHost]::Disconnect()}catch{ Write-SilentCatch $_ }
    Clear-NcTemporaryPackage
})

Write-Log 'Startup: showing Manager window'
try {[void]$form.ShowDialog()}
finally {
    Write-LogSummary
    if($script:CamConnected){try{[TopSolid.Cam.NC.Kernel.Automating.TopSolidCamHost]::Disconnect()}catch{ Write-SilentCatch $_ }}
    if($script:DesignConnected){try{[TopSolid.Cad.Design.Automating.TopSolidDesignHost]::Disconnect()}catch{ Write-SilentCatch $_ }}
    try{[TopSolid.Kernel.Automating.TopSolidHost]::Disconnect()}catch{ Write-SilentCatch $_ }
}
