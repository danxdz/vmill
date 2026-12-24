. (Join-Path $PSScriptRoot 'VMill-CamAssembly.ps1')
. (Join-Path $PSScriptRoot 'VMill-TrajectoryIntegrity.ps1')
. (Join-Path $PSScriptRoot 'VMill-Apt.ps1')
. (Join-Path $PSScriptRoot 'VMill-MotionFrames.ps1')
# Portable native machine transfer. Reads source documents; never modifies or saves them.
function ConvertTo-VmillVector($Vector,[double]$Scale=1) {
    if($null -eq $Vector){return $null}
    return ,@(([double]$Vector.X*$Scale),([double]$Vector.Y*$Scale),([double]$Vector.Z*$Scale))
}
function Get-VmillJointDefinition($Mechanisms,$Joint) {
    $kind=[string]$Mechanisms.GetJointType($Joint)
    $nativeType=[string]$script:Elements.GetTypeFullName($Joint)
    $out=[ordered]@{key=(Get-TsmWorkshopNativeKey $Joint);name=[string]$script:Elements.GetName($Joint);kind=$kind;native_type=$nativeType;groups=@($Mechanisms.GetJointRigidGroups($Joint)|ForEach-Object {Get-TsmWorkshopNativeKey $_});status='unsupported'}
    if($nativeType -eq 'TopSolid.Cad.Design.DB.Joints.RigidJointDefinitionEntity'){$out.kind='Rigid';$out.status='native_read';return $out}
    if($kind -notin @('Prismatic','Revolute')){return $out}
    $method=[TopSolid.Cad.Design.Automating.IMechanisms].GetMethod(('Get'+$kind+'Joint'))
    $parameters=$method.GetParameters();$values=New-Object 'object[]' $parameters.Count;$values[0]=$Joint
    for($i=1;$i -lt $parameters.Count;$i++){
        $type=$parameters[$i].ParameterType.GetElementType()
        if($type.IsValueType){$values[$i]=[Activator]::CreateInstance($type)}
    }
    [void]$method.Invoke($Mechanisms,$values)
    $out.groups=@((Get-TsmWorkshopNativeKey $values[1]),(Get-TsmWorkshopNativeKey $values[2]))
    if($kind -eq 'Prismatic'){
        $direction=$values[3];$out.direction=ConvertTo-VmillVector $direction.Geometry
        if($direction.IsReversed){$out.direction=@($out.direction|ForEach-Object {-$_})}
        $out.pivot_mm=@(0,0,0);$offset=4;$scale=1000.0;$out.unit='mm';$out.multi_turn=$false
    }else{
        $axis=$values[3];$out.direction=ConvertTo-VmillVector $axis.Geometry.Direction
        if($axis.IsReversed){$out.direction=@($out.direction|ForEach-Object {-$_})}
        $out.pivot_mm=ConvertTo-VmillVector $axis.Geometry.Origin 1000
        $offset=6;$scale=180.0/[math]::PI;$out.unit='deg';$out.multi_turn=[bool]$values[5]
    }
    $out.initial=[double]$values[$offset].Value*$scale
    $out.minimum=[double]$values[$offset+1].Value*$scale
    $out.maximum=[double]$values[$offset+2].Value*$scale
    $out.value_sources=@(foreach($i in $offset..($offset+2)){[ordered]@{type=[string]$values[$i].Type;formula=[string]$values[$i].Formula;native_value=[double]$values[$i].Value}})
    $out.frame='machine_document';$out.status='native_read'
    return $out
}
function Get-TsmVmillMachineEvidence {
    param($Document,$Step,[string]$Root,[hashtable]$Budget,[switch]$ExportGeometry)
    $mechanisms=[TopSolid.Cad.Design.Automating.TopSolidDesignHost]::Mechanisms
    if($null -eq $mechanisms){throw 'TopSolid Design mechanism service unavailable.'}
    $out=[ordered]@{schema='vmill-native-mechanism/1';cam_document_id=(Get-TsmWorkshopRevision $Document);units='mm';angles='deg';machines=@();assets=@();errors=@()}
    $sources=@{};$geometryIndex=0
    foreach($source in @($script:Documents.GetReferencedDocuments($Document,$true))){
        if([string]$script:Documents.GetTypeFullName($source) -notmatch '\.Machines\.Documents\.NCMachineDocument$'){continue}
        $machine=[ordered]@{key=(Get-TsmWorkshopRevision $source);name=[string]$script:Documents.GetName($source);ground='';groups=@();joints=@();dirty_before=[bool]$script:Documents.IsDirty($source);dirty_after=$null;errors=@()}
        try{
            if(-not $mechanisms.IsMechanism($source)){throw 'Machine document has no readable native mechanism.'}
            $machine.ground=Get-TsmWorkshopNativeKey ($mechanisms.GetGroundRigidGroup($source))
            foreach($group in @($mechanisms.GetRigidGroups($source))){
                $row=[ordered]@{key=(Get-TsmWorkshopNativeKey $group);name=[string]$script:Elements.GetName($group);members=@()}
                foreach($member in @($mechanisms.GetRigidGroupConstituents($group))){
                    $r=[ordered]@{key=(Get-TsmWorkshopNativeKey $member);native_type=[string]$script:Elements.GetTypeFullName($member);source_document_id='';source_key='';transform=$null;asset='';status='non_geometry'}
                    if($r.native_type -in @('TopSolid.Cad.Design.DB.PartEntity','TopSolid.Cad.Design.DB.AssemblyEntity')){
                        $r.status='unresolved'
                        try{
                            if(-not $script:Entities.IsOccurrence($member)){throw 'Local geometry member has no occurrence definition.'}
                            $definition=$script:Entities.GetOccurrenceDefinition($member);$definitionDoc=$definition.DocumentId
                            $r.source_document_id=Get-TsmWorkshopRevision $definitionDoc;$r.source_key=Get-TsmWorkshopNativeKey $definition
                            $r.transform=Convert-TsmWorkshopTransform ($script:Geo.GetOccurrenceDefinitionTransform($member))
                            if($null -eq $r.transform){throw 'Occurrence transform is not a readable rigid transform.'}
                            $r.status='native_occurrence_read'
                            if($ExportGeometry){
                                if(-not $sources.ContainsKey($r.source_document_id)){
                                    $geometryIndex++;$asset=New-TsmWorkshopAsset -Id ('machine-member-{0:D3}' -f $geometryIndex) -Group MachineMember -Label ([string]$script:Documents.GetName($definitionDoc)) -Scope 'Exact native rigid-group member definition; transform stored separately' -Document $definitionDoc -Step $Step -Root $Root -Budget $Budget
                                    $asset|Add-Member NoteProperty source_document_id $r.source_document_id -Force
                                    $sources[$r.source_document_id]=$asset;$out.assets+=@($asset)
                                }
                                $asset=$sources[$r.source_document_id]
                                if($asset.step){$r.asset=$asset.id}else{$r.status='geometry_unavailable'}
                            }
                        }catch{$r['error']=$_.Exception.Message;$machine.errors+=@('Member '+$r.key+': '+$_.Exception.Message)}
                    }
                    $row.members+=@($r)
                }
                $machine.groups+=@($row)
            }
            foreach($joint in @($mechanisms.GetJoints($source))){
                try{$machine.joints+=@(Get-VmillJointDefinition $mechanisms $joint)}catch{$machine.errors+=@('Joint '+(Get-TsmWorkshopNativeKey $joint)+': '+$_.Exception.Message)}
            }
        }catch{$machine.errors+=@($_.Exception.Message)}
        finally{$machine.dirty_after=[bool]$script:Documents.IsDirty($source)}
        $out.machines+=@($machine)
    }
    $out['nc']=Get-TsmVmillNcEvidence -Document $Document
    return $out
}
function Get-TsmVmillNcEvidence {
    param($Document)
    $out=[ordered]@{status='unavailable';postprocessor_id='';controller='';postprocessor_name='';files=@();errors=@();generation_attempted=$false}
    try{
        $post=[TopSolid.Cam.NC.Kernel.Automating.TopSolidCamHost]::NCPostProcessor
        $service=[TopSolid.Cam.NC.Kernel.Automating.TopSolidCamHost]::NCFiles
        $out.postprocessor_id=[string]$post.GetNCPostProcessorId($Document)
        if((Test-Path -LiteralPath $out.postprocessor_id -PathType Leaf) -and (Get-Item -LiteralPath $out.postprocessor_id).Length -lt 1MB){
            foreach($line in [IO.File]::ReadAllLines($out.postprocessor_id)){
                if($line -match '^#NUMERICAL CONTROL\s*=\s*(.+)$'){$out.controller=$Matches[1].Trim()}
                if($line -match '^#POST PROCESSOR NAME\s*=\s*(.+)$'){$out.postprocessor_name=$Matches[1].Trim()}
            }
        }
        $total=0
        foreach($ncDoc in @($service.GetNCFilesDocuments($Document,$out.postprocessor_id))){
            foreach($file in @($service.GetNCFiles($ncDoc))){
                $size=$service.GetNCCodesSize($file)
                if($size -gt 1000000 -or $out.files.Count -ge 100){throw 'Posted NC extraction limit exceeded.'}
                $lines=@($service.GetNCCodes($file));$content=$lines -join "`n";$total+=$content.Length
                if($total -gt 10MB){throw 'Posted NC exceeds 10 MB transfer limit.'}
                $out.files+=@([ordered]@{key=(Get-TsmWorkshopNativeKey $file);name=[string]$script:Elements.GetName($file);content=$content;origin='native_posted_nc';controller=$out.controller})
            }
        }
        $out.status=if($out.files.Count){'native_posted_nc_read'}else{'no_posted_nc'}
    }catch{$out.errors+=@($_.Exception.Message)}
    return $out
}
function Get-TsmVmillTrajectories {
    param($Document,[int]$MaxRowsPerOperation=200000,[double]$MaxSecondsPerOperation=30)
    $api=[TopSolid.Cam.NC.Kernel.Automating.TopSolidCamHost]::ToolPath
    $operations=[TopSolid.Cam.NC.Kernel.Automating.TopSolidCamHost]::Operations
    $out=[ordered]@{schema='vmill-native-cl/1';cam_document_id=(Get-TsmWorkshopRevision $Document);source='TopSolid stored ToolPath cursor';units=[ordered]@{distance='m';angle='rad';linear_speed='m/s';revolution_speed='rpm'};operations=@();complete=$true;errors=@();records=0;machine_mapping_validated=$false}
    foreach($operation in @($operations.GetOperations($Document))){
        $opened=$false;$watch=[Diagnostics.Stopwatch]::StartNew()
        $rows=New-Object 'System.Collections.Generic.List[object]'
        $r=[ordered]@{operation_key=(Get-TsmWorkshopNativeKey $operation);nc_operation_key='';tool_key='';name=[string]$script:Elements.GetName($operation);columns=@();records=@();complete=$false;errors=@();up_to_date=$null}
        try{
            if($out.records -ge 500000){throw 'CAM trajectory transfer limit reached.'}
            $ex=[TopSolid.Cam.NC.Kernel.Automating.ElementExId]::new($operation)
            $ncOperation=$operations.GetNCOperation($ex)
            if(-not $ncOperation.IsEmpty){$r.nc_operation_key=Get-TsmWorkshopNativeKey $ncOperation.ElementId}
            $r.tool_key=Get-TsmWorkshopNativeKey ($operations.GetTool($ex))
            $r.up_to_date=[bool]$operations.IsUpToDate($ex)
            $r.columns=@($api.StartToolPath($operation));$opened=$true
            while($rows.Count -lt $MaxRowsPerOperation -and $out.records -lt 500000 -and $watch.Elapsed.TotalSeconds -lt $MaxSecondsPerOperation){
                $item=$api.NextToolPathItem($operation)
                if($null -eq $item -or $item.Count -eq 0){$r.complete=$true;break}
                $record=[ordered]@{}
                foreach($key in $item.Keys){
                    $value=$item[$key]
                    if($null -eq $value){$record[$key]=$null}
                    elseif($value -is [double] -or $value -is [single]){if([double]::IsNaN($value) -or [double]::IsInfinity($value)){$record[$key]=[string]$value}else{$record[$key]=[double]$value}}
                    elseif($value -is [int] -or $value -is [long] -or $value -is [bool] -or $value -is [string]){$record[$key]=$value}
                    else{throw ('Unsupported native path value type: '+$value.GetType().FullName)}
                }
                $rows.Add($record);$out.records++
            }
            if(-not $r.complete){$r.errors+=@('Native trajectory scan limit reached; records are partial.')}
        }catch{$r.errors+=@($_.Exception.Message)}
        finally{if($opened){try{$api.EndToolPath($operation)}catch{$r.errors+=@($_.Exception.Message);$r.complete=$false}}}
        $r.records=@($rows.ToArray());$out.operations+=@($r)
        if(-not $r.complete -or $r.errors.Count){$out.complete=$false}
    }
    $out['coordinate_integrity']=Get-TsmVmillTrajectoryIntegrity $out
    $out['native_axes']=@();$out['axis_identity_errors']=@()
    try{$out.native_axes=@(Get-TsmVmillClAxisIdentities -Document $Document -Trajectories $out)}catch{$out.axis_identity_errors+=@($_.Exception.Message)}
    return $out
}
function Write-TsmVmillPackage {
    param($Payload,$MachineEvidence,[string]$Root)
    $assets=@();$total=0L
    foreach($entry in @($Payload.entries)){
        if(-not $entry.step){continue}
        $path=[IO.Path]::GetFullPath((Join-Path $Root $entry.step));$prefix=[IO.Path]::GetFullPath($Root).TrimEnd('\')+'\'
        if(-not $path.StartsWith($prefix,[StringComparison]::OrdinalIgnoreCase)){throw 'Asset path escapes export directory.'}
        $text=[IO.File]::ReadAllText($path);$total+=$text.Length
        if($total -gt 150MB){throw 'VMill package exceeds 150 MB STEP source limit.'}
        $assets+=@([ordered]@{id=[string]$entry.id;name=[IO.Path]::GetFileName($path);step=$text;source_document_id=[string]$entry.source_document_id;group=[string]$entry.group;label=[string]$entry.label})
    }
    $evidence=[ordered]@{}
    foreach($name in @('Workshop-setup.json','Workshop-result-stock.json','Workshop-appearance.json','Workshop-tool-metadata.json','Workshop-mounting.json','Workshop-point-geometry.json','Workshop-stickout.json','Workshop-operation-correctors.json','Workshop-cutting.json','Workshop-cam-stickout-skipped.json','Workshop-cam-components.json','cam-stickout.json')){
        $p=Join-Path $Root $name;if(Test-Path -LiteralPath $p){$evidence[$name]=Get-Content -LiteralPath $p -Raw -Encoding UTF8|ConvertFrom-Json}
    }
    $mechanism=[ordered]@{}
    if($MachineEvidence){foreach($key in $MachineEvidence.Keys){if($key -notin @('assets','nc')){$mechanism[$key]=$MachineEvidence[$key]}}}
    $trajectoryPath=Join-Path $Root 'VMill-Trajectories.json'
    $trajectories=if(Test-Path -LiteralPath $trajectoryPath){Get-Content -LiteralPath $trajectoryPath -Raw -Encoding UTF8|ConvertFrom-Json}else{$null}
    if($trajectories -and $trajectories.cam_document_id -cne $Payload.cam_document_id){throw 'Native trajectory CAM identity mismatch.'}
    $current=$script:Documents.EditedDocument
    if((Get-TsmWorkshopRevision $current) -cne $Payload.cam_document_id){throw 'Active CAM changed before trajectory export.'}
    if($trajectories){
        $frames=Get-TsmVmillMotionFrames -Document $current
        if(-not $frames.source_state_preserved){throw 'Active CAM state changed during native motion-frame capture.'}
        $trajectories|Add-Member -NotePropertyName motion_frames -NotePropertyValue $frames -Force
        [IO.File]::WriteAllText($trajectoryPath,(ConvertTo-Json -InputObject $trajectories -Depth 50 -Compress),(New-Object Text.UTF8Encoding($false)))
    }
    if($trajectories -and (Get-TsmVmillTrajectoryIntegrity $trajectories).empty_coordinate_values){
        Set-UiBusyMessage 'Exporting native APT cutting coordinates'
        $apt=Export-TsmVmillNativeApt -Document $current -Root $Root
        if($apt.native_call_started -and -not $apt.source_state_preserved){throw ('APT source-state validation failed: '+$apt.error)}
        $trajectories|Add-Member -NotePropertyName native_apt -NotePropertyValue $apt -Force
        [IO.File]::WriteAllText($trajectoryPath,(ConvertTo-Json -InputObject $trajectories -Depth 50 -Compress),(New-Object Text.UTF8Encoding($false)))
    }

    $geometry=@(foreach($entry in @($Payload.entries)){
        $row=[ordered]@{};foreach($property in $entry.PSObject.Properties){if($property.Name -in @('id','group','label','scope','status','source_document_id','native_component_role','native_element_id','finished_part_evidence','initial_stock_evidence','result_stock_evidence','source_revision_evidence','native_shape_selection','native_cam_stickout')){$row[$property.Name]=$property.Value}}
        [pscustomobject]$row
    })
    $pack=[ordered]@{schema='vmill-cam/1';source='TopSolid Tools Manager';cam_document_id=$Payload.cam_document_id;cam=$Payload.cam;machine=$mechanism;geometry=$geometry;native_setup=$Payload.native_setup;parts=$Payload.parts;wcs=$Payload.wcs;nc=$MachineEvidence.nc;trajectories=$trajectories;assets=$assets;tools=$Payload.tools;operations=$Payload.operations;mounting=$Payload.mounting;evidence=$evidence;warnings=@($Payload.warnings);simulation_ready=$false;blockers=@('NC controller/channel mapping not validated','Tool and work-offset mapping not validated','Native machine pose comparison pending')}
    if(-not $MachineEvidence.nc -or $MachineEvidence.nc.status -ne 'native_posted_nc_read'){$pack.blockers+=@('No native posted NC available; isolated postprocessor output settings must be verified before automatic generation')}
    if($trajectories -and -not $trajectories.machine_mapping_validated){$pack.blockers+=@('Native CL axis identities must be bound to mechanism joints before trajectory playback')}
    if($trajectories -and -not $trajectories.complete){$pack.blockers+=@('Native CL extraction is partial')}
    if($trajectories){$integrity=Get-TsmVmillTrajectoryIntegrity $trajectories;if($integrity.empty_coordinate_values){if($trajectories.native_apt.status -eq 'exported' -and $trajectories.native_apt.source_state_preserved){$pack.blockers+=@('Native APT recovered; exporter frames, tool mapping, arcs and cycles require playback validation')}else{$pack.blockers+=@(('Native ToolPath API omitted {0} coordinate values; full CL/APT or NC path required' -f $integrity.empty_coordinate_values))}}}
    if($evidence.Contains('Workshop-cam-stickout-skipped.json') -and @($evidence['Workshop-cam-stickout-skipped.json']).Count){$pack.blockers+=@('Source tool assemblies have unresolved CAM occurrence matches; see native stickout evidence')}
    $current=$script:Documents.EditedDocument
    if((Get-TsmWorkshopRevision $current) -cne $Payload.cam_document_id){throw 'Active CAM changed before assembled-scene capture.'}
    Set-UiBusyMessage 'Reading assembled CAM rigid groups, tool attachments and placed part'
    $pack.evidence['cam_assembly']=Get-TsmVmillCamAssembly -Document $current -Setup $Payload.native_setup
    $path=Join-Path $Root 'VMill-CAM.json';$temporary=$path+'.part'
    [IO.File]::WriteAllText($temporary,(ConvertTo-Json -InputObject $pack -Depth 50 -Compress),(New-Object Text.UTF8Encoding($false)))
    Move-Item -LiteralPath $temporary -Destination $path -Force
    Set-UiBusyMessage 'Assembling native tools and part; resolving overlapping machine subassemblies'
    $python=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../CadBackend/runtime/python.exe'))
    $helper=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../CadBackend/assemble_vmill_scene.py'))
    $start=[Diagnostics.ProcessStartInfo]::new();$start.FileName=$python
    $start.Arguments='"'+$helper+'" "'+$path+'"';$start.WorkingDirectory=Split-Path -Parent $python
    $start.UseShellExecute=$false;$start.CreateNoWindow=$true;$start.RedirectStandardOutput=$true;$start.RedirectStandardError=$true
    $process=[Diagnostics.Process]::Start($start);$stdout=$process.StandardOutput.ReadToEndAsync();$stderr=$process.StandardError.ReadToEndAsync()
    try{
     if(-not $process.WaitForExit(120000)){$process.Kill();throw 'Native CAM scene assembly timed out'}
     [IO.File]::WriteAllText((Join-Path $Root 'VMill-scene-assembly.log'),($stdout.Result+"`n"+$stderr.Result),(New-Object Text.UTF8Encoding($false)))
     if($process.ExitCode -ne 0){throw ('Native CAM scene assembly failed: '+$stderr.Result)}
    }finally{$process.Dispose()}
    return $path
}
