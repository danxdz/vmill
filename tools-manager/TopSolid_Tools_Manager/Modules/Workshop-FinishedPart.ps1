
# A source document may contain the finished part and another solid. Export the
# unchanged source, then require every exported solid to match a unique native signature before
# retaining one BRep. No TopSolid geometry, visibility or PDM state is changed.
function Select-TsmWorkshopNativeShapeAsset {
 param($Asset,$Document,[string]$ShapeKey,[string]$Root)
 $native=@(foreach($shape in @($script:Shapes.GetShapes($Document))){
  $e=Get-TsmWorkshopNativeShapeEvidence -Shape $shape -Revision (Get-TsmWorkshopRevision $Document) -MaxFaces 5000
  if($null -eq $e){throw 'Native source shape measurement is unavailable'}
  $e
 })
 $capture=Join-Path $Root ($Asset.id+'-shape-selection.json')
 [IO.File]::WriteAllText($capture,(ConvertTo-Json -InputObject @{target=$ShapeKey;shapes=$native} -Depth 12),(New-Object Text.UTF8Encoding($false)))
 $python=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../CadBackend/runtime/python.exe'))
 $extractor=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../CadBackend/extract_native_shape.py'))
 $stepPath=[IO.Path]::GetFullPath((Join-Path $Root $Asset.step))
 $start=[Diagnostics.ProcessStartInfo]::new();$start.FileName=$python
 $start.Arguments=(@($extractor,$capture,$stepPath)|ForEach-Object {'"'+$_+'"'}) -join ' '
 $start.WorkingDirectory=Split-Path -Parent $python;$start.UseShellExecute=$false;$start.CreateNoWindow=$true
 $start.RedirectStandardOutput=$true;$start.RedirectStandardError=$true
 $process=[Diagnostics.Process]::Start($start);$stdout=$process.StandardOutput.ReadToEndAsync();$stderr=$process.StandardError.ReadToEndAsync()
 try{
  if(-not $process.WaitForExit(60000)){$process.Kill();throw 'Native shape isolation timed out'}
  $text=$stdout.Result;$marker=$text.LastIndexOf('TSM_SHAPE_RESULT:',[StringComparison]::Ordinal)
  if($process.ExitCode -ne 0 -or $marker -lt 0){
   $diagnostic=Join-Path $Root ($Asset.id+'-shape-selection.log')
   [IO.File]::WriteAllText($diagnostic,$stderr.Result,(New-Object Text.UTF8Encoding($false)))
   throw ('Native shape signature match failed; see '+[IO.Path]::GetFileName($diagnostic))
  }
  $selection=ConvertFrom-Json $text.Substring($marker+'TSM_SHAPE_RESULT:'.Length)
  if($selection.source_shape_key -cne $ShapeKey -or $selection.status -cne 'unique_native_signature_checked'){throw 'Invalid native shape selection result'}
  [IO.File]::WriteAllBytes($stepPath,[Convert]::FromBase64String($selection.step_data))
  $selection.PSObject.Properties.Remove('step_data')
  # Full-document face indices do not describe the isolated solid. STEP carries its colors.
  $Asset.PSObject.Properties.Remove('native_appearance')
  return $selection
 }finally{$process.Dispose()}
}

# Resolve the native finished shape to its exact source document; no name matching.
function Export-TsmFinishedParts {
 param($Document,$Setup,$Step,[string]$Root,[hashtable]$Budget)
 $revision=Get-TsmWorkshopRevision $Document
 foreach($part in @($Setup.parts)){
  $trace=[ordered]@{status='unresolved';reason='';finish_shape_key=[string]$part.finish_shape_key;source_document_id='';source_shape_key='';source_shape_count=$null}
  if($part -is [System.Collections.IDictionary]){$part['finished_part_export']=$trace}else{$part|Add-Member NoteProperty finished_part_export $trace -Force}
  try{
   if($Budget.Busy){$trace.reason='Export budget busy';continue}
   if($part.finish_shape_key -cnotmatch ('^'+[regex]::Escape($revision)+'#([0-9]+)$')){$trace.reason='Native PartFinish shape reference missing or foreign';continue}
   $shape=[TopSolid.Kernel.Automating.ElementId]::new($Document,[int]$matches[1])
   if(-not $script:Elements.Exists($shape)){$trace.reason='Native PartFinish shape missing';continue}
   if($script:Elements.GetTypeFullName($shape) -cne 'TopSolid.Kernel.DB.D3.Shapes.ShapeEntity'){$trace.reason='PartFinish is not a ShapeEntity';continue}
   if(-not $script:Entities.IsOccurrence($shape)){$trace.reason='PartFinish is a local shape, not an occurrence; isolated STEP export not exposed';continue}
   $source=$script:Entities.GetOccurrenceDefinition($shape);$sourceDoc=$source.DocumentId
   $trace.source_document_id=Get-TsmWorkshopRevision $sourceDoc;$trace.source_shape_key=Get-TsmWorkshopNativeKey $source
   $shapes=@($script:Shapes.GetShapes($sourceDoc));$trace.source_shape_count=$shapes.Count
   if(@($shapes|Where-Object {(Get-TsmWorkshopNativeKey $_) -ceq $trace.source_shape_key}).Count -ne 1){$trace.reason='Exact source shape is missing';continue}
   $asset=New-TsmWorkshopAsset -Id ('finished-part-'+$part.native_key.Split('#')[-1]) -Group FinishedPart -Label ($part.name+' · pièce finie') -Scope 'Cible finie native ; document source exact' -Document $sourceDoc -Step $Step -Root $Root -Budget $Budget
   if(-not $asset.step){$trace.reason='STEP export unavailable: '+$asset.detail;continue}
   if($shapes.Count -gt 1){
    $selection=Select-TsmWorkshopNativeShapeAsset -Asset $asset -Document $sourceDoc -ShapeKey $trace.source_shape_key -Root $Root
    $trace['selection_evidence']=$selection
    $asset|Add-Member NoteProperty native_shape_selection $selection -Force
   }
   $asset|Add-Member NoteProperty source_document_id $trace.source_document_id -Force
   $asset|Add-Member NoteProperty finished_part_evidence ([ordered]@{schema='tsm-finished-part/1';cam_document_id=$revision;part_key=$part.native_key;finish_shape_key=$part.finish_shape_key;source_document_id=$trace.source_document_id;source_shape_key=$trace.source_shape_key;status='native_source_checked'}) -Force
   $trace.status='native_source_checked';$trace.reason='';$asset
  }catch{$trace.reason=$_.Exception.Message;if(Get-Command Write-Log -ErrorAction SilentlyContinue){Write-Log ('Finished part '+$part.name+': '+$trace.reason) 'WARN'}}
 }
}

# Initial stock: the CAM stock is an exact native solid in the CAM document (StockOccurrenceEntity).
# Its occurrence definition points to the setup document, whose STEP is the part, NOT the stock box,
# so no STEP is exported. The shape is measured from its native faces (document frame, mm). When its
# volume equals the bounding product it is an axis-aligned block and the dimensions are exact.
function Export-TsmInitialStocks {
 param($Document,$Setup,$Step,[string]$Root,[hashtable]$Budget)
 $revision=Get-TsmWorkshopRevision $Document
 foreach($part in @($Setup.parts)){
  $boxes=@()
  foreach($stock in @($part.initial_stock_shapes)){
   try{
    if([string]$stock.native_key -cnotmatch ('^'+[regex]::Escape($revision)+'#([0-9]+)$')){continue}
    $shape=[TopSolid.Kernel.Automating.ElementId]::new($Document,[int]$matches[1])
    if(-not $script:Elements.Exists($shape) -or $script:Elements.GetTypeFullName($shape) -cne 'TopSolid.Kernel.DB.D3.Shapes.ShapeEntity'){continue}
    $ev=Get-TsmWorkshopNativeShapeEvidence $shape $revision
    if($null -eq $ev){if(Get-Command Write-Log -ErrorAction SilentlyContinue){Write-Log ('Initial stock '+$stock.native_key+': faces/volume not readable; not measured.') 'WARN'};continue}
    $lo=$ev.bounds_mm[0];$hi=$ev.bounds_mm[1];$dims=@(0,1,2|ForEach-Object {[math]::Round($hi[$_]-$lo[$_],3)})
    $boxVolume=($hi[0]-$lo[0])*($hi[1]-$lo[1])*($hi[2]-$lo[2])
    $aligned=($ev.face_count -eq 6 -and $boxVolume -gt 0 -and [math]::Abs($boxVolume-$ev.volume_mm3)/$boxVolume -lt 1e-4)
    $box=[ordered]@{schema='tsm-initial-stock-box/1';status='native_shape_measured';cam_document_id=$revision;part_key=$part.native_key;stock_shape_key=$stock.native_key;occurrence_key=[string]$stock.occurrence_key;bounds_mm=@($lo,$hi);dimensions_mm=$dims;volume_mm3=[math]::Round($ev.volume_mm3,3);box_volume_mm3=[math]::Round($boxVolume,3);face_count=$ev.face_count;axis_aligned_block=$aligned;frame='CAM document absolute frame'}
    $boxes+=@($box)
    if(Get-Command Write-Log -ErrorAction SilentlyContinue){Write-Log ('Initial stock '+$stock.native_key+': '+($dims -join ' x ')+' mm; axis-aligned block='+$aligned)}
   }catch{if(Get-Command Write-Log -ErrorAction SilentlyContinue){Write-Log ('Initial stock '+$stock.native_key+': '+$_.Exception.Message) 'WARN'}}
  }
  if($part -is [System.Collections.IDictionary]){$part['initial_stock_boxes']=$boxes}else{$part|Add-Member NoteProperty initial_stock_boxes $boxes -Force}
 }
}
