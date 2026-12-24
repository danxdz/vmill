# Explicit bindings to native stock documents extracted by the operator. Never
# starts verification, creates native documents or guesses a stock from its name.
function Export-TsmBoundResultStock {
    param($Document,$Setup,$Step,[string]$Root,[hashtable]$Budget)
    $bindings=Join-Path $PSScriptRoot '../Data/ResultStock-bindings.json'
    if(-not (Test-Path -LiteralPath $bindings -PathType Leaf)){return}
    $pack=Get-Content -LiteralPath $bindings -Raw -Encoding UTF8|ConvertFrom-Json
    if($pack.schema -cne 'tsm-result-stock-bindings/1'){return}
    $revision=Get-TsmWorkshopRevision $Document
    foreach($binding in @($pack.bindings|Where-Object {$_.cam_document_id -ceq $revision})){
        $parts=@($Setup.parts|Where-Object {$_.native_key -ceq $binding.part_key});if($parts.Count -ne 1){continue}
        $source=@($script:Documents.GetOpenDocuments()|Where-Object {(Get-TsmWorkshopRevision $_) -ceq $binding.source_document_id})
        if($source.Count -eq 0 -and $binding.source_document_id -cmatch '^(.+)_[0-9]+_[0-9]+$'){
            # Not open (e.g. after a TopSolid restart): load the exact PDM object read-only and accept
            # it only when its current revision is the bound revision. No edits, no save.
            try{
                $stockPdm=New-Object TopSolid.Kernel.Automating.PdmObjectId -ArgumentList @($matches[1])
                $stockDoc=$script:Documents.GetDocument($stockPdm)
                $currentRevision=if($null -ne $stockDoc -and -not $stockDoc.IsEmpty){Get-TsmWorkshopRevision $stockDoc}else{''}
                if($currentRevision -ceq $binding.source_document_id){
                    try{$script:Documents.Open([ref]$stockDoc)}catch{}
                    $source=@($stockDoc)
                }elseif($currentRevision -and $binding.shape_key -cmatch '#([0-9]+)$'){
                    # Same PDM document, newer revision: accepted only when it still holds exactly one
                    # ShapeEntity with the same element id. Recorded as a newer revision, never silently.
                    $shapeId=[int]$matches[1]
                    try{$script:Documents.Open([ref]$stockDoc)}catch{}
                    $newShape=[TopSolid.Kernel.Automating.ElementId]::new($stockDoc,$shapeId)
                    $newShapes=@($script:Shapes.GetShapes($stockDoc))
                    if($script:Elements.Exists($newShape) -and $script:Elements.GetTypeFullName($newShape) -ceq 'TopSolid.Kernel.DB.D3.Shapes.ShapeEntity' -and $newShapes.Count -eq 1 -and (Get-TsmWorkshopNativeKey $newShapes[0]) -ceq ($currentRevision+'#'+$shapeId)){
                        $binding=$binding|Select-Object *
                        $binding|Add-Member NoteProperty bound_revision $binding.source_document_id -Force
                        $binding.source_document_id=$currentRevision;$binding.shape_key=$currentRevision+'#'+$shapeId
                        $binding.status='native_extracted_snapshot_newer_revision'
                        $source=@($stockDoc)
                        if(Get-Command Write-Log -ErrorAction SilentlyContinue){Write-Log ('Result stock: bound revision '+$binding.bound_revision+' replaced by current revision '+$currentRevision+' (same document, same single shape id).') 'WARN'}
                    }elseif(Get-Command Write-Log -ErrorAction SilentlyContinue){Write-Log ('Result stock: current revision '+$currentRevision+' no longer holds the single bound shape; not exported.') 'WARN'}
                }elseif(Get-Command Write-Log -ErrorAction SilentlyContinue){Write-Log ('Result stock: bound document '+$binding.source_document_id+' not found in PDM; not exported.') 'WARN'}
            }catch{if(Get-Command Write-Log -ErrorAction SilentlyContinue){Write-Log ('Result stock source unavailable: '+$_.Exception.Message) 'WARN'}}
        }
        if($source.Count -ne 1 -or $binding.shape_key -cnotmatch ('^'+[regex]::Escape($binding.source_document_id)+'#([0-9]+)$')){continue}
        $shape=[TopSolid.Kernel.Automating.ElementId]::new($source[0],[int]$matches[1])
        if(-not $script:Elements.Exists($shape) -or $script:Elements.GetTypeFullName($shape) -cne 'TopSolid.Kernel.DB.D3.Shapes.ShapeEntity'){continue}
        $shapes=@($script:Shapes.GetShapes($source[0]));if($shapes.Count -ne 1 -or (Get-TsmWorkshopNativeKey $shapes[0]) -cne $binding.shape_key){continue}
        $stockLabel='Brut usiné · extraction native';if($binding.bound_revision){$stockLabel+=' (révision plus récente que la liaison)'}
        $asset=New-TsmWorkshopAsset -Id $binding.asset -Group ResultStock -Label $stockLabel -Scope 'Instantané natif extrait ; plage des opérations non enregistrée' -Document $source[0] -Step $Step -Root $Root -Budget $Budget
        if(-not $asset.step){continue}
        $binding.face_count=$script:Shapes.GetFaceCount($shape);$binding.category=[string]$script:Shapes.GetShapeCategoryType($shape)
        $asset|Add-Member NoteProperty result_stock_evidence $binding -Force
        $asset|Add-Member NoteProperty source_document_id $binding.source_document_id -Force
        $parts[0].result_stock=[ordered]@{geometry_status=[string]$binding.status;bound_revision=[string]$binding.bound_revision;shape_key=$binding.shape_key;asset=$asset.id;source_document_id=$binding.source_document_id;operation_range='not_recorded'}
        [IO.File]::WriteAllText((Join-Path $Root 'Workshop-result-stock.json'),(ConvertTo-Json -InputObject $binding -Depth 12),(New-Object Text.UTF8Encoding($false)))
        $asset
    }
}
