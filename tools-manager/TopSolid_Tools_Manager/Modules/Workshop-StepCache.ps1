# Portable, immutable native STEP snapshots. CAM state and placement are always read afresh.
function Get-TsmStepCacheDigest {
 param([byte[]]$Bytes)
 $sha=[Security.Cryptography.SHA256]::Create()
 try{return ([BitConverter]::ToString($sha.ComputeHash($Bytes))).Replace('-','').ToLowerInvariant()}finally{$sha.Dispose()}
}
function Get-TsmStepCacheDocumentToken {
 param($Document,[hashtable]$Context)
 $revision=Get-TsmWorkshopRevision $Document
 if(-not $revision){throw 'Missing native document revision'}
 $pdm=$script:Documents.GetPdmObject($Document)
 if($null -eq $pdm -or $pdm.IsEmpty -or $script:Documents.IsDirty($Document) -or $script:Pdm.IsDirty($pdm)){throw 'Modified or unsaved geometry'}
 $state=[string]$script:Pdm.GetState($pdm)
 # Checked-out working copies are mutable even when the editor is currently clean.
 if($state -notin @('CheckedIn','Validated','Obsolete')){throw ('Mutable PDM state: '+$state)}
 $minor=$script:Documents.GetPdmMinorRevision($Document)
 if($null -eq $minor -or $minor.IsEmpty -or -not $minor.Id){throw 'Missing native minor revision'}
 $token=[ordered]@{document=$revision;pdm=[string]$pdm.Id;minor=[string]$minor.Id;saved=[string]$script:Pdm.GetSavingDate($pdm);state=$state}
 $Context.Documents[$revision]=$token
 return $token
}
function Get-TsmStepCacheIdentity {
 param($Document,$Step,[string]$Group)
 $context=$script:TsmExportStepCacheContext
 if($null -eq $context){return $null}
 # The CAM contains live pose, stock and operation-dependent representations.
 # Only reusable source definitions may cross export boundaries.
 if($Group -notin @('Tools','Machine','MachineMember','References','CamComponent','NativeHolders')){return $null}
 try{
  if(-not $context.Exporter){
   $options=@($script:Application.GetExporterOptions($Step.Index)|ForEach-Object {[ordered]@{key=[string]$_.Key;value=[string]$_.Value}}|Sort-Object {$_['key']},{$_['value']})
   $context.Exporter=[ordered]@{name=[string]$Step.Name;index=[int]$Step.Index;extension=[string]$Step.Extension;sdk=[TopSolid.Kernel.Automating.TopSolidHost].Assembly.FullName;options=$options}
  }
  $queue=New-Object 'System.Collections.Generic.Queue[object]';$queue.Enqueue($Document)
  $visited=@{};$tokens=New-Object 'System.Collections.Generic.List[object]'
  while($queue.Count){
   $current=$queue.Dequeue();$revision=Get-TsmWorkshopRevision $current
   if($visited.ContainsKey($revision)){continue};$visited[$revision]=$true
   if($visited.Count -gt 256){throw 'Native dependency cache limit'}
   $tokens.Add((Get-TsmStepCacheDocumentToken -Document $current -Context $context))
   # Follow native dependencies recursively, including selected historical revisions.
   if(-not $context.References.ContainsKey($revision)){$context.References[$revision]=@($script:Documents.GetReferencedDocuments($current,$true))}
   foreach($child in $context.References[$revision]){if($child -and -not $child.IsEmpty){$queue.Enqueue($child)}}
  }
  $identity=[ordered]@{schema='tsm-native-step-cache/1';source=(Get-TsmWorkshopRevision $Document);exporter=$context.Exporter;dependencies=@($tokens.ToArray()|Sort-Object {$_['document']})}
  $json=ConvertTo-Json -InputObject $identity -Depth 12 -Compress
  return [pscustomobject]@{key=(Get-TsmStepCacheDigest ([Text.Encoding]::UTF8.GetBytes($json)));identity=$identity}
 }catch{
  $context.Bypassed++;$context['LastBypass']=$_.Exception.Message
  # A failed proof never permits cache reuse. The regular exporter still runs.
  return $null
 }
}
function Copy-TsmCachedStep {
 param($Identity,[string]$Destination)
 if(-not $Identity -or $env:TSM_FORCE_STEP_EXPORT -eq '1'){return $false}
 try{
  $base=Join-Path $script:TsmNativeStepCacheRoot $Identity.key
  $manifestPath=$base+'.json';$stepPath=$base+'.stp'
  if(-not (Test-Path -LiteralPath $manifestPath -PathType Leaf) -or -not (Test-Path -LiteralPath $stepPath -PathType Leaf)){return $false}
  $manifest=Get-Content -LiteralPath $manifestPath -Raw -Encoding UTF8|ConvertFrom-Json
  if($manifest.schema -cne 'tsm-native-step-cache/1' -or $manifest.key -cne $Identity.key){return $false}
  $item=Get-Item -LiteralPath $stepPath
  if($item.Length -ne $manifest.bytes -or $item.Length -gt 50MB){return $false}
  $bytes=[IO.File]::ReadAllBytes($stepPath)
  if((Get-TsmStepCacheDigest $bytes) -cne $manifest.sha256 -or [Text.Encoding]::ASCII.GetString($bytes,0,[math]::Min(128,$bytes.Length)) -notmatch '^ISO-10303-21'){return $false}
  if(Test-Path -LiteralPath $Destination){return $false}
  [IO.File]::WriteAllBytes($Destination,$bytes)
  return $true
 }catch{return $false}
}
function Save-TsmCachedStep {
 param($Identity,[string]$Source)
 if(-not $Identity){return}
 $temporaryStep=$null;$temporaryManifest=$null
 try{
  $bytes=[IO.File]::ReadAllBytes($Source)
  if($bytes.Length -gt 50MB -or [Text.Encoding]::ASCII.GetString($bytes,0,[math]::Min(128,$bytes.Length)) -notmatch '^ISO-10303-21'){return}
  [void][IO.Directory]::CreateDirectory($script:TsmNativeStepCacheRoot)
  $base=Join-Path $script:TsmNativeStepCacheRoot $Identity.key;$nonce=[guid]::NewGuid().ToString('N')
  $temporaryStep=$base+'.'+$nonce+'.stp.part';$temporaryManifest=$base+'.'+$nonce+'.json.part'
  [IO.File]::WriteAllBytes($temporaryStep,$bytes)
  $manifest=[ordered]@{schema='tsm-native-step-cache/1';key=$Identity.key;sha256=(Get-TsmStepCacheDigest $bytes);bytes=$bytes.Length;identity=$Identity.identity}
  [IO.File]::WriteAllText($temporaryManifest,(ConvertTo-Json -InputObject $manifest -Depth 14 -Compress),(New-Object Text.UTF8Encoding($false)))
  Move-Item -LiteralPath $temporaryStep -Destination ($base+'.stp') -Force
  Move-Item -LiteralPath $temporaryManifest -Destination ($base+'.json') -Force
 }catch{
  if(Get-Command Write-Log -ErrorAction SilentlyContinue){Write-Log ('STEP cache write skipped: '+$_.Exception.Message) 'WARN'}
 }finally{
  foreach($temporary in @($temporaryStep,$temporaryManifest)){if($temporary -and (Test-Path -LiteralPath $temporary -PathType Leaf)){Remove-Item -LiteralPath $temporary -Force -ErrorAction SilentlyContinue}}
 }
}
$script:TsmNativeStepCacheRoot=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../Cache/NativeSTEP'))
