$ErrorActionPreference='Stop'
Set-StrictMode -Version 2
$root=Split-Path -Parent $PSScriptRoot
foreach($relative in @('Read-DraftingDimensions.ps1','Modules\Drafting-Dimensions.ps1','Modules\Drafting-Control-UI.ps1')){
    $tokens=$null;$issues=$null
    [void][System.Management.Automation.Language.Parser]::ParseFile((Join-Path $root $relative),[ref]$tokens,[ref]$issues)
    if($issues.Count -gt 0){throw ($relative+': '+(($issues|ForEach-Object {$_.Message}) -join '; '))}
}
. (Join-Path $root 'Modules\Drafting-Dimensions.ps1')
$script:passed=0
function Assert-True([bool]$Condition,[string]$Label){
    if(-not $Condition){throw ('FAIL: '+$Label)}
    $script:passed++;Write-Host ('PASS: '+$Label)
}
function Assert-Throws([scriptblock]$Action,[string]$Expected,[string]$Label){
    $message=''
    try{[void](& $Action)}catch{$message=$_.Exception.Message}
    Assert-True ($message.Contains($Expected)) $Label
}
$a=[pscustomobject]@{native_id='11';name='P606455';revision='A';document='native A'}
$b=[pscustomobject]@{native_id='22';name='P606455';revision='B';document='native B'}
$c=[pscustomobject]@{native_id='33';name='P606455';revision='B';document='native C'}
$all=@($a,$b,$c)
Assert-Throws {Select-TsmDraftCandidate -Candidates @() -AllowPicker} 'Aucun plan' 'No open drawing is rejected'
$one=Select-TsmDraftCandidate -Candidates @($a) -AllowPicker -Picker {throw 'Unexpected picker'}
Assert-True ($one.native_id -ceq '11') 'Single open drawing is selected without a dialog'
Assert-Throws {Select-TsmDraftCandidate -Candidates $all} 'Plusieurs plans' 'Unattended multiple drawings fail closed'
$chosen=Select-TsmDraftCandidate -Candidates $all -AllowPicker -Picker {param($choices) if($choices.Count -ne 3){throw 'Missing candidates'};1}
Assert-True ($chosen.native_id -ceq '22') 'Second of three drawings selected by index, not name'
$chosen=Select-TsmDraftCandidate -Candidates $all -AllowPicker -Picker {2}
Assert-True ($chosen.native_id -ceq '33') 'Same name and revision remain independently selectable'
$cancelled=Select-TsmDraftCandidate -Candidates $all -AllowPicker -Picker {-1}
Assert-True ($null -eq $cancelled) 'Cancel does not select a drawing'
Assert-Throws {Select-TsmDraftCandidate -Candidates $all -AllowPicker -Picker {3}} 'invalide' 'Out-of-range selection rejected'
Assert-Throws {Select-TsmDraftCandidate -Candidates $all -AllowPicker -Picker {'1'}} 'invalide' 'Noninteger selection rejected'
$reordered=Confirm-TsmDraftCandidate $b @($c,$b,$a)
Assert-True ($reordered.document -ceq 'native B') 'Reordering does not change native identity'
Assert-Throws {Confirm-TsmDraftCandidate $b @($a,$c)} 'Relancer' 'Closed selection rejected'
Assert-Throws {Confirm-TsmDraftCandidate $b @($a,$b,$b)} 'Relancer' 'Duplicate identity rejected'
$replaced=[pscustomobject]@{native_id='22';name='P606455';revision='C';document='different revision'}
Assert-Throws {Confirm-TsmDraftCandidate $b @($a,$replaced)} 'Relancer' 'Changed revision rejected'
# Model the actual failure: DocumentId has PdmDocumentId but NO Id.
# Distinct handles can have equal display metadata. Equality must compare the
# native identity, not PDM text, list order or object reference.
Add-Type -TypeDefinition @'
public struct TsmDraftDocumentFixture {
    public int Token { get; private set; }
    public string PdmDocumentId { get; private set; }
    public string Name { get; private set; }
    public bool Drafting { get; private set; }
    public TsmDraftDocumentFixture(int token, string pdm, string name, bool drafting) : this() {
        Token = token; PdmDocumentId = pdm; Name = name; Drafting = drafting;
    }
}
'@
$nativeA=[TsmDraftDocumentFixture]::new(1,'PDM-A','P606455',$true)
$nativeB=[TsmDraftDocumentFixture]::new(2,'PDM-A','P606455',$true)
$nativeC=[TsmDraftDocumentFixture]::new(3,'PDM-C','P606455',$true)
$notDraft=[TsmDraftDocumentFixture]::new(4,'PDM-D','Part',$false)
$script:fixtureOpen=@($nativeA,$nativeB,$nativeC,$notDraft)
function Invoke-TsmDraftGetter($method,$service,[object[]]$arguments){
    switch($method){
        'open' {return ,$script:fixtureOpen}
        'isDraft' {return ($arguments[0].Drafting)}
        'name' {return ($arguments[0].Name)}
        default {throw 'Unexpected mock getter'}
    }
}
Assert-True ($null -eq $nativeA.PSObject.Properties['Id']) 'Native document fixture has no Id property'
$found=@(Get-TsmDraftCandidates 'open' $null 'isDraft' $null 'name')
Assert-True ($found.Count -eq 3) 'Three drawings enumerated without DocumentId.Id; nondrawing excluded'
Assert-True ($found[0].native_id -ceq 'PDM-A') 'PDM identity used for display and evidence'
$chosen=Select-TsmDraftCandidate -Candidates $found -AllowPicker -Picker {1}
Assert-True ($chosen.document.Token -eq 2) 'Same name and PDM identity do not change the selected native handle'
# Simulate a fresh GetOpenDocuments call returning new boxed DocumentId values.
$nativeBRefresh=[TsmDraftDocumentFixture]::new(2,'PDM-A','P606455',$true)
$script:fixtureOpen=@($nativeC,$nativeBRefresh,$nativeA)
$refresh=@(Get-TsmDraftCandidates 'open' $null 'isDraft' $null 'name')
$confirmed=Confirm-TsmDraftCandidate $chosen $refresh
Assert-True ($confirmed.document.Token -eq 2) 'Native value equality survives re-enumeration and reordered documents'
$script:fixtureOpen=@($nativeC,$nativeA)
$refresh=@(Get-TsmDraftCandidates 'open' $null 'isDraft' $null 'name')
Assert-Throws {Confirm-TsmDraftCandidate $chosen $refresh} 'Relancer' 'Closed handle cannot be replaced by a same-name same-PDM document'
$script:fixtureOpen=@($nativeB,$nativeBRefresh)
$refresh=@(Get-TsmDraftCandidates 'open' $null 'isDraft' $null 'name')
Assert-Throws {Confirm-TsmDraftCandidate $chosen $refresh} 'Relancer' 'Duplicate native handle is rejected'
$script:fixtureOpen=@([TsmDraftDocumentFixture]::new(5,'','Unidentified',$true))
Assert-Throws {Get-TsmDraftCandidates 'open' $null 'isDraft' $null 'name'} 'PDM' 'Missing PDM identity fails closed with a specific message'
# CAP admission must stay equal to CAP_KINDS / attribute_eligible in Export-DraftingSelection.py.
$uiAst=[System.Management.Automation.Language.Parser]::ParseFile((Join-Path $root 'Modules\Drafting-Control-UI.ps1'),[ref]$null,[ref]$null)
foreach($name in @('Test-TsmControlCapEligible','Test-TsmControlAttribute')){
    $definition=$uiAst.Find({param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq $name},$true)
    . ([scriptblock]::Create($definition.Extent.Text))
}
function New-CapRow($Unit,$Type,$Status='limits-from-native-review',$Chamfer=$null){[pscustomobject]@{unit=$Unit;type=$Type;status=$Status;chamfer_angle=$Chamfer;label='x'}}
Assert-True (Test-TsmControlCapEligible (New-CapRow 'mm' 'diameter') $false) 'Linear size exports without trial mode'
Assert-True (-not (Test-TsmControlCapEligible (New-CapRow 'mm' 'geometric') $false)) 'GPS row needs trial mode'
Assert-True (Test-TsmControlCapEligible (New-CapRow 'mm' 'geometric') $true) 'GPS row exports in trial mode'
Assert-True (Test-TsmControlCapEligible (New-CapRow '°' 'angle') $true) 'Angle exports in trial mode'
Assert-True (-not (Test-TsmControlCapEligible (New-CapRow 'mm' 'chamfer' 'limits-from-native-review' 45) $true)) 'Compound chamfer stays out'
Assert-True (-not (Test-TsmControlCapEligible (New-CapRow 'mm' 'linear' 'visual-review') $true)) 'Unresolved limits stay out'
Assert-True (Test-TsmControlAttribute (New-CapRow '' 'qualitative' 'visual-review')) 'Visual requirement can be a conformity check'
Assert-True (-not (Test-TsmControlAttribute (New-CapRow 'mm' 'linear' 'visual-review'))) 'Size cannot become a conformity check'
Write-Host ("PASS - $script:passed selection tests and three source parses. No TopSolid connection.") -ForegroundColor Green
