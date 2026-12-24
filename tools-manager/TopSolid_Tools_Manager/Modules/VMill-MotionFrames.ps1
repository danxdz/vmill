# Public native origin/WCS identities. Raw WCS frames are evidence, not offsets.
function ConvertTo-TsmVmillFrame($Frame) {
 return [ordered]@{origin_mm=@(($Frame.Origin.X*1000),($Frame.Origin.Y*1000),($Frame.Origin.Z*1000));x=@($Frame.XDirection.X,$Frame.XDirection.Y,$Frame.XDirection.Z);y=@($Frame.YDirection.X,$Frame.YDirection.Y,$Frame.YDirection.Z);z=@($Frame.ZDirection.X,$Frame.ZDirection.Y,$Frame.ZDirection.Z)}
}
function Get-TsmVmillMotionFrames {
 param($Document)
 $cam=[TopSolid.Cam.NC.Kernel.Automating.TopSolidCamHost]
 $out=[ordered]@{schema='vmill-native-motion-frames/1';cam_document_id=(Get-TsmWorkshopRevision $Document);origins=@();wcs=@();operations=@();errors=@();source_state_preserved=$false}
 $before=$script:Documents.IsDirty($Document)
 try {
  foreach($origin in $cam::Origins.GetOrigins($Document)){
   $out.origins+=@([ordered]@{key=(Get-TsmWorkshopNativeKey $origin);name=[string]$script:Elements.GetName($origin);part=(Get-TsmWorkshopNativeKey ($cam::Origins.GetOriginPart($origin)));group=(Get-TsmWorkshopNativeKey ($cam::Origins.GetOriginRigidGroup($origin)));frame=(ConvertTo-TsmVmillFrame ($cam::Origins.GetOriginFrameGeometry($origin)))})
  }
  foreach($wcs in $cam::WorldCoordinateSystems.GetWCSs($Document)){
   $out.wcs+=@([ordered]@{key=(Get-TsmWorkshopNativeKey $wcs);name=[string]$script:Elements.GetName($wcs);origin=(Get-TsmWorkshopNativeKey ($cam::WorldCoordinateSystems.GetWcsOrigin($wcs)));holder=(Get-TsmWorkshopNativeKey ($cam::WorldCoordinateSystems.GetWcsToolHolder($wcs)));raw_frame=(ConvertTo-TsmVmillFrame ($cam::WorldCoordinateSystems.GetWcsFrameGeometry($wcs)));raw_frame_mapping_validated=$false})
  }
  foreach($task in $cam::Operations.GetOperations($Document)){
   $nc=$cam::Operations.GetNCOperation([TopSolid.Cam.NC.Kernel.Automating.ElementExId]::new($task))
   if($nc.IsEmpty){continue}
   $out.operations+=@([ordered]@{task_key=(Get-TsmWorkshopNativeKey $task);nc_key=(Get-TsmWorkshopNativeKey $nc.ElementId);wcs=(Get-TsmWorkshopNativeKey ($cam::Operations.GetWorldCoordinateSystem($nc)));tool=(Get-TsmWorkshopNativeKey ($cam::Operations.GetTool($nc)));part=(Get-TsmWorkshopNativeKey ($cam::Operations.GetPart($nc)))})
  }
 }catch{$out.errors+=@($_.Exception.Message)}
 $out.source_state_preserved=($before -eq $script:Documents.IsDirty($Document)) -and ((Get-TsmWorkshopRevision $script:Documents.EditedDocument) -ceq $out.cam_document_id)
 return $out
}
