# Read-only native CAM component placement capture. Geometry is composed offline.
function Export-TsmCamStickout {
 param($Document,[array]$Assets,[array]$Tools,$Step,[string]$Root,[hashtable]$Budget)
 $revision=Get-TsmWorkshopRevision $Document;$inventory=@();$out=@();$exported=@{};$skipped=@()
 $asm=[TopSolid.Cad.Design.Automating.TopSolidDesignHost]::Assemblies
 # Read this CAM revision directly; cached tool rows may belong to a previous revision.
 $liveTools=@{};foreach($live in @($script:CamDocuments.GetTools($Document,$false))){$liveTools[(Get-TsmWorkshopNativeKey $live)]=$live}

 foreach($el in @($script:Elements.GetElements($Document))){
  if(-not $asm.IsInclusion($el)){continue}
  $def=$asm.GetInclusionDefinitionDocument($el);$child=$asm.GetInclusionChildOccurrence($el)
  if(-not $child.IsEmpty){$inventory+=@{key=(Get-TsmWorkshopNativeKey $child);source_document_id=(Get-TsmWorkshopRevision $def)}}
 }
 foreach($tool in @($Tools)){
  if($Budget.Busy){break}
  try{
  $asset=@($Assets|Where-Object id -eq $tool.asset)[0];if($null -eq $asset){throw 'Missing source asset'};$roots=@($inventory|Where-Object source_document_id -ceq $asset.source_document_id);if($roots.Count -ne 1){throw ('Ambiguous CAM assembly: '+$roots.Count+' matching inclusions')}
  $parent=[TopSolid.Kernel.Automating.ElementId]::new($Document,[int]$roots[0].key.Split('#')[-1]);$components=@()
  foreach($occ in @($script:Elements.GetConstituents($parent))){if(-not ($script:Assemblies.IsAssemblyOccurrence($occ) -or $script:Assemblies.IsPartOccurrence($occ))){continue};$def=$script:Assemblies.GetOccurrenceDefinition($occ);$componentRevision=Get-TsmWorkshopRevision $def;$transform=Convert-TsmWorkshopTransform $script:Geo.GetOccurrenceDefinitionTransform($occ);$pubs=@()
   foreach($fn in @($script:Entities.GetFunctions($def))){foreach($pub in @($script:Entities.GetFunctionPublishings($fn))){if($script:Elements.GetTypeFullName($pub) -notmatch 'PublishingFrameEntity$'){continue};$smart=$script:Geo.GetFramePublishingDefinition($pub);$frame=$null;if([string]$smart.Type -eq 'Basic'){$frame=Convert-TsmWorkshopFrame $smart.Geometry}elseif(-not $smart.ElementId.IsEmpty){$frame=Convert-TsmWorkshopFrame $script:Geo.GetFrameGeometry($smart.ElementId)};$pubs+=@{asset=($asset.id+'-cam-mounted');source_document_id=$componentRevision;cam_document_id=$revision;occurrence_key=(Get-TsmWorkshopNativeKey $occ);component_document_id=$componentRevision;transform=$transform;function_key=(Get-TsmWorkshopNativeKey $fn);definition=$script:Documents.GetName($script:Entities.GetFunctionDefinition($fn));publication_key=(Get-TsmWorkshopNativeKey $pub);publication_name=$script:Elements.GetName($pub);frame=$frame}}}
   if(-not $exported.ContainsKey($componentRevision)){$id='cam-component-'+$exported.Count;$export=New-TsmWorkshopAsset -Id $id -Group CamComponent -Label $script:Documents.GetName($def) -Scope 'Exact CAM occurrence definition' -Document $def -Step $step -Root $Root -Budget $Budget;if(-not $export.step){throw $export.detail};$exported[$componentRevision]=$export}
   $components+=@{occurrence_key=(Get-TsmWorkshopNativeKey $occ);source_document_id=$componentRevision;transform=$transform;step=$exported[$componentRevision].step;publications=$pubs}
  }
  $toolKey=$revision+'#'+$asset.native_element_id;$liveValue=$null;$valueEvidence=$null
  if($liveTools.ContainsKey($toolKey)){
   $matches=@($script:CamTools.GetParameters($liveTools[$toolKey])|Where-Object {$script:CamParameters.GetFullName($_) -ceq '$TopSolid.Cam.NC.Kernel.DB.Tools.Entities.Tool.ShankDistance'})
   if($matches.Count -eq 1){
    $smart=$script:CamParameters.GetValue($matches[0])
    if($smart -is [TopSolid.Kernel.Automating.SmartReal]){
     $number=[double]$smart.Value*1000
     if(-not [double]::IsNaN($number) -and -not [double]::IsInfinity($number) -and $number -gt 0){$liveValue=$number;$valueEvidence=[ordered]@{cam_document_id=$revision;tool_key=$toolKey;parameter_name='$TopSolid.Cam.NC.Kernel.DB.Tools.Entities.Tool.ShankDistance';units='mm';method='Current CAM SmartReal.Value multiplied by 1000'}}
    }
   }
  }
  $out+=@{asset=$asset.id;cam_asset=($asset.id+'-cam-mounted');cam_document_id=$revision;tool_key=$toolKey;assembly_key=$roots[0].key;source_document_id=$asset.source_document_id;value_mm=$liveValue;value_evidence=$valueEvidence;components=$components}
  }catch{$skipped+=@([ordered]@{asset=$tool.asset;reason=$_.Exception.Message});if(Get-Command Write-Log -ErrorAction SilentlyContinue){Write-Log ('Native CAM stickout '+$tool.asset+': '+$_.Exception.Message) 'WARN'}}
 }
 [IO.File]::WriteAllText((Join-Path $Root 'Workshop-cam-stickout-skipped.json'),(ConvertTo-Json -InputObject @($skipped) -Depth 8),(New-Object Text.UTF8Encoding($false)))

 if(-not $out.Count){return}
 $capture=Join-Path $Root 'Workshop-cam-components.json'
 [IO.File]::WriteAllText($capture,(ConvertTo-Json -InputObject $out -Depth 24),(New-Object Text.UTF8Encoding($false)))
 $python=Join-Path $PSScriptRoot '../CadBackend/runtime/python.exe';$composer=Join-Path $PSScriptRoot '../CadBackend/compose_cam_tools.py'
 $start=[Diagnostics.ProcessStartInfo]::new()
 $start.FileName=[IO.Path]::GetFullPath($python)
 $start.Arguments=(@($composer,$capture,$Root,$Root)|ForEach-Object {'"'+[IO.Path]::GetFullPath($_)+'"'}) -join ' '
 $start.Arguments+=' --stream'
 $start.WorkingDirectory=Split-Path -Parent $start.FileName
 $start.UseShellExecute=$false;$start.CreateNoWindow=$true
 $start.RedirectStandardOutput=$true;$start.RedirectStandardError=$true
 $process=[Diagnostics.Process]::Start($start)
 $stdout=$process.StandardOutput.ReadToEndAsync();$stderr=$process.StandardError.ReadToEndAsync()
 $watch=[Diagnostics.Stopwatch]::StartNew()
 while(-not $process.WaitForExit(100)){
  if($watch.Elapsed.TotalSeconds -gt 180){$process.Kill();throw 'Native CAM composition timed out after 180 seconds'}
  if([type]::GetType('System.Windows.Forms.Application, System.Windows.Forms')){[Windows.Forms.Application]::DoEvents()}
 }
 $text=$stdout.Result;$marker=$text.LastIndexOf('TSM_CAM_RESULT:',[StringComparison]::Ordinal)
 $diagnostic=$(if($marker -ge 0){$text.Substring(0,$marker)}else{$text})+"`n"+$stderr.Result
 [IO.File]::WriteAllText((Join-Path $Root 'Workshop-cam-compose.log'),$diagnostic,(New-Object Text.UTF8Encoding($false)))
 if($process.ExitCode -ne 0 -or $marker -lt 0){throw ('Native CAM composition failed: '+$stderr.Result.Substring([math]::Max(0,$stderr.Result.Length-1200)))}
 $records=ConvertFrom-Json $text.Substring($marker+'TSM_CAM_RESULT:'.Length)
 $process.Dispose()
 foreach($record in @($records)){
  if($record.step -cne ('geometry/'+$record.cam_asset+'.stp')){throw 'Unexpected composed STEP path'}
  $path=Join-Path $Root $record.step
  [IO.File]::WriteAllBytes($path,[Convert]::FromBase64String($record.step_data))
  $record.PSObject.Properties.Remove('step_data')
  $original=@($Assets|Where-Object id -ceq $record.asset)[0]
  $entry=[pscustomobject]@{id=$record.cam_asset;group='CamToolGeometry';label=($original.label+' · montage CAM');scope='Native component definitions and actual CAM placements';status='native_cam_geometry_checked';step=$record.step;step_data=[Convert]::ToBase64String([IO.File]::ReadAllBytes($path));source_document_id=$record.source_document_id;native_element_id=$original.native_element_id;native_cam_stickout=$record;mesh=$null;fallback_png=''}
  $tool=@($Tools|Where-Object asset -ceq $record.asset)[0];$tool|Add-Member NoteProperty cam_geometry_asset $record.cam_asset -Force
  $entry
 }
 [IO.File]::WriteAllText((Join-Path $Root 'cam-stickout.json'),(ConvertTo-Json -InputObject @($records) -Depth 24),(New-Object Text.UTF8Encoding($false)))
}
