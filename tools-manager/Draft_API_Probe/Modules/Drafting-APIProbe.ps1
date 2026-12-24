# Standalone, explicit diagnostic. Only public Automation getters and optional CSV export.
function Invoke-TsmApiProbe($record,$document,$drawingViews,$els,$elType,$di,$dim,$annotationService,$at,$docs,$docType,$appType,[string]$directory,[switch]$TryCsvExporter){
    $probe=[ordered]@{annotations=@();view_lists=@();exporters=@();exporter_status='not-tested';native_csv=[ordered]@{status='not-requested'};warnings=@()}
    $record['api_probe']=$probe
    $seen=@{}; $viewMap=@{}; $sources=@{}
    Write-TsmDraftStage 'Inventaire complet des annotations exposees par les vues'
    foreach($v in $drawingViews){
        $vid=[string]$v.Id
        foreach($method in @('GetAnnotations','GetDimensions','GetTolerancingAnnotations','GetSurfaceFinishAnnotations')){
            $list=[ordered]@{view_id=$vid;method=$method;status='unavailable';ids=@()};$probe.view_lists+=@($list)
            try{
                $iface=$at;$service=$annotationService
                if($method -eq 'GetDimensions'){$iface=$dim;$service=$di}
                if(-not $iface -or -not $service){throw 'Service unavailable'}
                $getter=Get-TsmDraftMethod $iface $method @('ElementId')
                foreach($e in (Invoke-TsmDraftGetter $getter $service @($v))){
                    if(-not $e.DocumentId.Equals($document)){continue}
                    $id=[string]$e.Id;$list.ids+=@($id);$seen[$id]=$e
                    if(-not $viewMap.ContainsKey($id)){$viewMap[$id]=@();$sources[$id]=@()}
                    if($viewMap[$id] -notcontains $vid){$viewMap[$id]+= $vid}
                    if($sources[$id] -notcontains $method){$sources[$id]+= $method}
                };$list.status='read'
            }catch{Assert-TsmDraftIdle;$list['error']=$_.Exception.GetBaseException().Message}
        }
    }
    # No class-name filter on the inventory: retain text notes and index labels too.
    $existing=@{};foreach($item in $record.dimensions){$existing[[string]$item.id]=$item}
    foreach($id in @($seen.Keys|Sort-Object)){
        $e=$seen[$id];$entry=[ordered]@{id=$id;views=@($viewMap[$id]);sources=@($sources[$id]);fields=[ordered]@{};dimension_data=$null;secondary_data=$null}
        $probe.annotations+=@($entry)
        foreach($m in @('GetTypeFullName','GetTypeGuid','GetName','GetFriendlyName','GetDescription','GetComment','GetOwner','GetParent','GetConstituents','GetProperties')){
            $entry.fields[$m]=Invoke-TsmDeepRead $elType $els $m @('ElementId') @($e)
        }
        $entry['annotation_type']=Invoke-TsmDeepRead $at $annotationService 'GetAnnotationType' @('ElementId') @($e)
        $native=[string]$entry.fields['GetTypeFullName'].value
        $kind=[string]$entry.annotation_type.value
        if($existing.ContainsKey($id) -and $existing[$id].data){
            $entry.dimension_data=[ordered]@{status=$existing[$id].status;value=$existing[$id].data;source='normal-read'}
        }elseif($entry.sources -contains 'GetDimensions' -or $kind -in @('LinearDimension','CircleDimension','AngularDimension','ChamferDimension')){
            $entry.dimension_data=Invoke-TsmDeepRead $dim $di 'GetDimensionData' @('ElementId') @($e) -Outputs
            if($entry.dimension_data.status -eq 'read' -and [string]::IsNullOrWhiteSpace([string]$entry.dimension_data.value.outDisplayedText) -and $null -eq $entry.dimension_data.value.outValue){$entry.dimension_data.status='empty-native-value'}
        }
        if($native -ceq 'TopSolid.Cad.Drafting.DB.Detailing.Chamfers.ChamferTextEntity'){$entry.dimension_data=[ordered]@{status='incompatible-dimension-getter-skipped';value=$null}}
        if($entry.dimension_data -and $native -cne 'TopSolid.Cad.Drafting.DB.Detailing.Chamfers.ChamferTextEntity'){
            $entry.secondary_data=Invoke-TsmDeepRead $dim $di 'GetDimensionSecondaryData' @('ElementId') @($e) -Outputs
            Write-TsmDraftStage ('Annotation '+$id+' : '+$native)
        }
    }
    Write-TsmDraftStage 'Recherche des exporteurs CSV installes'
    try{
        Assert-TsmDraftIdle
        $count=[int]$script:DAApplication.ExporterCount
        $get=Get-TsmDraftMethod $appType 'GetExporterFileType' @('Int32') -Outputs
        $valid=Get-TsmDraftMethod $appType 'IsExporterValid' @('Int32')
        $can=Get-TsmDraftMethod $docType 'CanExport' @('Int32','DocumentId')
        $signature=@($get.GetParameters());if($signature.Count -ne 3 -or $signature[1].ParameterType.GetElementType() -ne [string] -or $signature[2].ParameterType.GetElementType() -ne [string[]]){throw 'Unexpected exporter signature'}
        if($count -lt 0 -or $count -gt 1000){throw 'Exporter count outside diagnostic budget'}
        for($i=0;$i -lt $count;$i++){
            $x=[ordered]@{index=$i;name=$null;extensions=@();is_csv=$false;valid=$null;can_export_drawing=$null;status='unavailable'};$probe.exporters+=@($x)
            try{
                $a=[object[]]@([int]$i,$null,$null);[void](Invoke-TsmDraftGetter $get $script:DAApplication $a)
                $x.name=[string]$a[1];$x.extensions=@($a[2]);$x.is_csv=($x.extensions -contains '.csv');$x.status='read'
                if($x.is_csv){
                    $x.valid=[bool](Invoke-TsmDraftGetter $valid $script:DAApplication @([int]$i))
                    if($x.valid){
                        $x.can_export_drawing=[bool](Invoke-TsmDraftGetter $can $docs @([int]$i,$document))
                        try{
                            $options=Get-TsmDraftMethod $appType 'GetExporterOptions' @('Int32')
                            $x['options']=@(foreach($opt in (Invoke-TsmDraftGetter $options $script:DAApplication @([int]$i))){[ordered]@{key=[string]$opt.Key;value=[string]$opt.Value}})
                        }catch{Assert-TsmDraftIdle;$x['options_error']=$_.Exception.GetBaseException().Message}
                    }
                }
            }catch{Assert-TsmDraftIdle;$x['error']=$_.Exception.GetBaseException().Message}
        }
        $probe.exporter_status='enumerated'
        $matches=@($probe.exporters|Where-Object {$_.is_csv -and $_.valid -eq $true -and $_.can_export_drawing -eq $true})
        $probe.native_csv['eligible_exporters']=@($matches|ForEach-Object {$_.index})
        if($matches.Count -eq 0){$probe.native_csv.status='no-eligible-csv-exporter'}
        elseif($matches.Count -gt 1){$probe.native_csv.status='multiple-eligible-exporters-no-automatic-choice'}
        elseif($TryCsvExporter){
            $x=$matches[0];$probe.native_csv['exporter']=$x.name
            Write-Host ('Exporteur CSV accepte pour ce plan : '+$x.name)
            $answer=Read-Host 'Exporter ce plan vers un NOUVEAU fichier CSV de diagnostic ? (O/N)'
            if($answer -notin @('O','o','Y','y')){$probe.native_csv.status='declined'}else{
                # Explicit user approval, unique new file, no StartModification/Save or InvokeCommand.
                Assert-TsmDraftIdle
                [void][IO.Directory]::CreateDirectory($directory)
                $target=Join-Path $directory 'Native-Document-Export.csv'
                if(Test-Path -LiteralPath $target){throw 'Export target already exists'}
                $export=Get-TsmDraftMethod $docType 'Export' @('Int32','DocumentId','String')
                if($export.ReturnType -ne [void]){throw 'Unexpected Export return type'}
                [void](Invoke-TsmDraftGetter $export $docs @([int]$x.index,$document,[string]$target))
                $probe.native_csv.status=if(Test-Path -LiteralPath $target -PathType Leaf){'file-created-review-required'}else{'no-file-created'}
                $probe.native_csv['file']='Native-Document-Export.csv'
            }
        }else{$probe.native_csv.status='eligible-not-requested'}
    }catch{Assert-TsmDraftIdle;$probe.exporter_status='partial';$probe.native_csv.status='exporter-probe-error';$probe.warnings+=@($_.Exception.GetBaseException().Message)}
}
function Write-TsmProbeTables($report,[string]$directory){
    [void][IO.Directory]::CreateDirectory($directory)
    foreach($doc in $report.documents){
        if($doc.dirty_unchanged -ne $true){throw 'Drawing dirty-state check failed; CSV not produced'}
        foreach($table in $doc.tables){
            # Exact API strings; preserve blank cells, no guesses and no normalization.
            $map=@{};foreach($cell in $table.cells){$map[([string]$cell.row+':'+[string]$cell.column)]=$cell}
            $lines=New-Object 'System.Collections.Generic.List[string]'
            for($r=0;$r -lt $table.rows;$r++){
                $values=@(for($c=0;$c -lt $table.columns;$c++){
                    $cell=$map[([string]$r+':'+[string]$c)];$value=[string]$cell.text
                    '"'+$value.Replace('"','""')+'"'
                });$lines.Add(($values -join ';'))
            }
            $file='API-Table-'+$table.id+'.csv';$target=Join-Path $directory $file
            $bytes=[Text.UTF8Encoding]::new($true).GetPreamble()+[Text.Encoding]::UTF8.GetBytes(($lines -join "`r`n")+"`r`n")
            $stream=[IO.File]::Open($target,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
            try{$stream.Write([byte[]]$bytes,0,$bytes.Length)}finally{$stream.Dispose()}
            $table['api_csv']=$file
        }
    }
}
