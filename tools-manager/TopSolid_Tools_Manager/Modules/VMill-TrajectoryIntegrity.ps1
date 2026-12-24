# Cursor completion does not prove that Automation preserved composite CL values.
function Get-TsmVmillClField($Row,[string]$Key) {
    if($Row -is [Collections.IDictionary]){return $Row[$Key]}
    $property=$Row.PSObject.Properties[$Key]
    if($property){return $property.Value}
    return $null
}
function Get-TsmVmillTrajectoryIntegrity {
    param($Trajectories)
    $operations=@();$emptyTotal=0;$coordinateTotal=0
    foreach($operation in @($Trajectories.operations)){
        $empty=@();$seen=0;$index=0
        foreach($row in @($operation.records)){
            $names=if($row -is [Collections.IDictionary]){@($row.Keys)}else{@($row.PSObject.Properties.Name)}
            # EVENT 1 is a full modal-state snapshot: unset defaults are expected.
            if((Get-TsmVmillClField $row 'EVENT') -ne 1){
                foreach($name in @('GOTO_XYZ_3D','3D_CENTER_XYZ','CYCLE_START_3D','CYCLE_END_3D')){
                    if($name -notin $names){continue}
                    $seen++;$v=Get-TsmVmillClField $row $name
                    if($null -eq $v -or ($v -is [string] -and [string]::IsNullOrWhiteSpace($v))){
                        $empty+=@([ordered]@{record=$index;column=$name})
                    }
                }
            }
            $index++
        }
        $emptyTotal+=$empty.Count;$coordinateTotal+=$seen
        $operations+=@([ordered]@{operation_key=[string]$operation.operation_key;cursor_complete=[bool]$operation.complete;coordinate_values=$seen;empty_coordinate_values=$empty.Count;missing=$empty})
    }
    return [ordered]@{
        schema='vmill-cl-integrity/1';cursor_complete=[bool]$Trajectories.complete
        status=$(if($emptyTotal){'missing_native_coordinates'}else{'not_verified'})
        coordinate_values=$coordinateTotal;empty_coordinate_values=$emptyTotal
        motion_ready=$false;operations=$operations
    }
}
function Get-TsmVmillClAxisIdentities {
    param($Document,$Trajectories)
    $numbers=@{}
    foreach($operation in @($Trajectories.operations)){
        foreach($column in @($operation.columns)){
            if([string]$column -match '@([0-9]+)$'){$numbers[[int]$matches[1]]=$true}
        }
    }
    foreach($number in @($numbers.Keys | Sort-Object)){
        $element=[TopSolid.Kernel.Automating.ElementId]::new($Document,[int]$number)
        if(-not $script:Elements.Exists($element)){continue}
        $type=[string]$script:Elements.GetTypeFullName($element)
        $kind=switch -Exact ($type){
            'TopSolid.Cam.NC.Kernel.DB.Machines.Entities.NCMachinePrismaticJointDefinitionEntity' {'Prismatic'}
            'TopSolid.Cam.NC.Kernel.DB.Machines.Entities.NCMachineRevoluteJointDefinitionEntity' {'Revolute'}
            default {''}
        }
        if(-not $kind){continue}
        [ordered]@{key=(Get-TsmWorkshopNativeKey $element);id=[int]$number;name=[string]$script:Elements.GetName($element);description=[string]$script:Elements.GetDescription($element);native_type=$type;kind=$kind;associated_joint_key=$null;binding_status='unresolved'}
    }
}
