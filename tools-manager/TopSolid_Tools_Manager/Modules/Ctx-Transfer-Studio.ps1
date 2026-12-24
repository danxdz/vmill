# TopSolid Tools Manager - native, offline Siemens CTX setup review studio.
# This is an engineering review aid, NOT a verified machine program generator.
# Values come from the loaded WPD 1_2.MPF or an explicitly selected Siemens file.

function Get-CtxStudioWhatIfSetup {
    param($SourceSetup,[hashtable]$Overrides=@{})
    if($null -eq $SourceSetup){throw 'No Siemens setup was loaded.'}
    $lines=New-Object 'System.Collections.Generic.List[string]'
    foreach($key in @($SourceSetup.RawExpressions.Keys | Sort-Object)){
        $idx=[int]$key
        $expr=[string]$SourceSetup.RawExpressions[$idx]
        if($Overrides.ContainsKey($idx)){
            $expr=([double]$Overrides[$idx]).ToString('R',[Globalization.CultureInfo]::InvariantCulture)
        }
        $lines.Add(('I_R8[{0}]={1}' -f $idx,$expr))
    }
    foreach($name in @($SourceSetup.ZmwExpressions.Keys | Sort-Object)){
        $lines.Add(('{0}={1}' -f $name,[string]$SourceSetup.ZmwExpressions[$name]))
    }
    return Read-CtxTransferSetupText ($lines -join "`r`n") $SourceSetup.Source
}

function Get-CtxStudioChecks {
    param($Setup)
    $issues=New-Object 'System.Collections.Generic.List[string]'
    if($null -eq $Setup){$issues.Add('NO DATA - load a Siemens transfer setup.');return @($issues)}
    if($Setup.Mode -notin @('ctx','classic')){$issues.Add('REVIEW - formula family could not be determined.')}
    $requiredIndices=@(2,4,14)
    if($Setup.Mode -eq 'classic'){$requiredIndices+=9}else{$requiredIndices+=11}
    foreach($required in $requiredIndices){
        if(-not $Setup.Values.ContainsKey([int]$required)){
            $issues.Add(('MISSING - I_R8[{0}] has no numeric value.' -f [int]$required))
        }
    }
    foreach($msg in @($Setup.Warnings)){if(-not [string]::IsNullOrWhiteSpace([string]$msg)){$issues.Add(('CHECK - {0}' -f $msg))}}
    if($null -ne $Setup.FreeNose -and [double]$Setup.FreeNose -ge 0 -and [double]$Setup.FreeNose -lt 1){$issues.Add('CHECK - less than 1 mm free nose (geometric review).')}
    if($Setup.Mode -eq 'ctx'){
        # I_R8[09] is optional reference-face cleanup; actual CTX formulas may omit it.
        foreach($key in @(6,8,11,14,20,21)){
            if(-not $Setup.Values.ContainsKey($key)){$issues.Add(('MISSING - CTX parameter I_R8[{0}] not resolved.' -f $key))}
        }
    }
    if($Setup.Mode -eq 'classic'){
        foreach($key in @(9,10,12,13,14,19)){
            if(-not $Setup.Values.ContainsKey($key)){$issues.Add(('MISSING - classic parameter I_R8[{0}] not resolved.' -f $key))}
        }
    }
    if($issues.Count -eq 0){$issues.Add('No arithmetic inconsistency detected. Machine setup NOT verified.')}
    return @($issues)
}

function Format-CtxStudioValue {
    param($Value)
    if($null -eq $Value){return '--'}
    return ([double]$Value).ToString('0.###',[Globalization.CultureInfo]::InvariantCulture)
}

function Get-CtxStudioReviewText {
    param($SourceSetup,$WorkingSetup,[hashtable]$Overrides=@{})
    $lines=New-Object 'System.Collections.Generic.List[string]'
    $lines.Add('CTX TRANSFER SETUP - ENGINEERING REVIEW ONLY')
    $lines.Add('NOT A VERIFIED SIEMENS PROGRAM. DO NOT EXECUTE ON MACHINE.')
    $lines.Add('Source: '+[string]$SourceSetup.Source)
    $lines.Add('Formula family: '+[string]$WorkingSetup.Mode)
    $lines.Add('Edits: '+$(if($Overrides.Count){'WHAT-IF (source file unchanged)'}else{'none (read-only source)'}))
    $lines.Add('')
    foreach($key in @($WorkingSetup.RawExpressions.Keys | Sort-Object)){
        $idx=[int]$key
        $v=if($WorkingSetup.Values.ContainsKey($idx)){Format-CtxStudioValue $WorkingSetup.Values[$idx]}else{'UNRESOLVED'}
        $mark=if($Overrides.ContainsKey($idx)){' [EDIT]'}else{''}
        $lines.Add(('; I_R8[{0:00}] = {1}  | {2}{3}' -f $idx,$v,(Get-CtxVariableMeaning $idx $WorkingSetup.Mode),$mark))
    }
    $lines.Add('')
    foreach($k in @('BpSystem','CbSystem','Finished','Grip','FreeNose','Zmw1','Zmw3')){
        $lines.Add(('{0} = {1}' -f $k,(Format-CtxStudioValue $WorkingSetup.$k)))
    }
    $lines.Add('')
    $lines.Add('VALIDATION (geometric/arithmetic checks only)')
    foreach($check in @(Get-CtxStudioChecks $WorkingSetup)){$lines.Add('- '+[string]$check)}
    $lines.Add('')
    $lines.Add('All I_R8 values above are commented review annotations, not executable Siemens statements.')
    $lines.Add('Machine clearance, collision, transfer sequence, origin signs and safety PLC not checked.')
    return ($lines -join "`r`n")
}

# Produce an independent what-if preview from a partially edited numeric cell.
# Never mutate committed overrides or the underlying NC program during a keystroke.
function Get-CtxStudioLiveOverride {
    param([string]$Text,[int]$Index,[hashtable]$Overrides=@{})
    $parsed=0.0
    $numeric=([string]$Text).Trim().Replace(',','.')
    if(-not [double]::TryParse($numeric,[Globalization.NumberStyles]::Float,
        [Globalization.CultureInfo]::InvariantCulture,[ref]$parsed) -or
       [double]::IsNaN($parsed) -or [double]::IsInfinity($parsed)) {
        return [pscustomobject]@{Valid=$false;Value=$null;Overrides=$Overrides}
    }
    $copy=@{}
    foreach($key in @($Overrides.Keys)){$copy[[int]$key]=[double]$Overrides[$key]}
    $copy[$Index]=$parsed
    return [pscustomobject]@{Valid=$true;Value=$parsed;Overrides=$copy}
}

# Keep the PART aspect ratio in real millimetres when a stock diameter is known.
# Machine travel/gap and jaw geometry remain schematic and are NOT clearance data.
function Get-CtxStudioDiagramScale {
    param($FinishedMm,$StockDiameterMm,[double]$AvailableWidthPx=320,[double]$MaxHeightPx=78)
    if($null -eq $FinishedMm -or $null -eq $StockDiameterMm){return $null}
    $length=[double]$FinishedMm; $diameter=[double]$StockDiameterMm
    if([double]::IsNaN($length) -or [double]::IsInfinity($length) -or $length -le 0 -or
       [double]::IsNaN($diameter) -or [double]::IsInfinity($diameter) -or $diameter -le 0){return $null}
    $scale=[Math]::Min([Math]::Max(1,$AvailableWidthPx)/$length,[Math]::Max(1,$MaxHeightPx)/$diameter)
    return [pscustomobject]@{ LengthPx=$length*$scale;DiameterPx=$diameter*$scale;Ratio=$length/$diameter;MmPerPx=1/$scale }
}

# 2.5D stock-envelope illustration, NOT actual turned part CAD geometry.
function Draw-CtxStudioStockEnvelope {
    param([System.Drawing.Graphics]$Graphics,[double]$X,[double]$Y,[double]$Width,[double]$Height)
    if($Width -le 0 -or $Height -le 0){return}
    $stockRect=[Drawing.RectangleF]::new([single]$X,[single]($Y-$Height/2),[single]$Width,[single]$Height)
    $shade=[Drawing.Drawing2D.LinearGradientBrush]::new(
        $stockRect,[Drawing.Color]::FromArgb(85,135,178),
        [Drawing.Color]::FromArgb(193,217,231),
        [Drawing.Drawing2D.LinearGradientMode]::Vertical)
    try{$Graphics.FillRectangle($shade,$stockRect)}finally{$shade.Dispose()}
    $Graphics.DrawRectangle([Drawing.Pens]::SteelBlue,[single]$stockRect.X,[single]$stockRect.Y,[single]$stockRect.Width,[single]$stockRect.Height)
    if($Width -gt 8 -and $Height -gt 12){
        $capWidth=[Math]::Min(9,[Math]::Max(2,$Width*0.1))
        $Graphics.DrawEllipse([Drawing.Pens]::SteelBlue,[single]($X+$Width-$capWidth),[single]($Y-$Height/2),[single]$capWidth,[single]$Height)
    }
}

# Axial machine-view geometry. The workpiece stock envelope and any supplied
# chuck outside diameters share one mm/px scale. Chuck axial depths, jaw profiles,
# spindle approach and distances between spindle origins are NOT derived from MPF.
function Get-CtxStudioMachineMetrics {
    param($FinishedMm,$StockDiameterMm,$BpChuckDiameterMm=$null,$CbChuckDiameterMm=$null,
        [double]$ViewportWidthPx=920,[double]$ViewportHeightPx=460)
    if($null -eq $FinishedMm -or $null -eq $StockDiameterMm){return $null}
    $length=[double]$FinishedMm; $stock=[double]$StockDiameterMm
    if($length -le 0 -or $stock -le 0 -or [double]::IsNaN($length) -or
       [double]::IsNaN($stock) -or [double]::IsInfinity($length) -or [double]::IsInfinity($stock)) {return $null}
    $maxDiameter=$stock
    foreach($v in @($BpChuckDiameterMm,$CbChuckDiameterMm)){
        if($null -ne $v -and [double]$v -gt 0 -and -not [double]::IsInfinity([double]$v) -and
           -not [double]::IsNaN([double]$v)){$maxDiameter=[Math]::Max($maxDiameter,[double]$v)}
    }
    $availableLength=[Math]::Max(35,$ViewportWidthPx-330)
    $anyChuckDiameter=($null -ne $BpChuckDiameterMm -or $null -ne $CbChuckDiameterMm)
    # With no real chuck diameter the chuck silhouettes stay visual symbols;
    # constrain the stock thickness so a symbolic chuck is never narrower.
    $diameterBudget=if($anyChuckDiameter){104.0}else{58.0}
    $maxDiameterHeight=[Math]::Max(35,[Math]::Min($diameterBudget,($ViewportHeightPx-110)/3))
    $outer=Get-CtxStudioDiagramScale $length $maxDiameter $availableLength $maxDiameterHeight
    if($null -eq $outer){return $null}
    $scale=1/[double]$outer.MmPerPx
    $bpHeight=if($null -ne $BpChuckDiameterMm -and [double]$BpChuckDiameterMm -gt 0){[double]$BpChuckDiameterMm*$scale}else{[Math]::Max(70,[Math]::Min(112,$stock*$scale*1.8))}
    $cbHeight=if($null -ne $CbChuckDiameterMm -and [double]$CbChuckDiameterMm -gt 0){[double]$CbChuckDiameterMm*$scale}else{[Math]::Max(70,[Math]::Min(112,$stock*$scale*1.8))}
    return [pscustomobject]@{
        MmPerPx=$outer.MmPerPx; LengthPx=$length*$scale; StockDiameterPx=$stock*$scale
        BpDiameterPx=$bpHeight;CbDiameterPx=$cbHeight; Ratio=$length/$stock
        ChuckDiameterKnown=($null -ne $BpChuckDiameterMm -and $null -ne $CbChuckDiameterMm -and
          [double]$BpChuckDiameterMm -gt 0 -and [double]$CbChuckDiameterMm -gt 0)
    }
}

function Draw-CtxStudioMachineSpindle {
    param([System.Drawing.Graphics]$Graphics,[double]$FaceX,[double]$AxisY,[double]$HeightPx,
        [double]$BodyWidthPx,[bool]$FacesRight,[string]$Label)
    $left=if($FacesRight){$FaceX-$BodyWidthPx}else{$FaceX}
    $top=$AxisY-$HeightPx/2
    $body=[Drawing.RectangleF]::new([single]$left,[single]$top,[single]$BodyWidthPx,[single]$HeightPx)
    $metal=[Drawing.Drawing2D.LinearGradientBrush]::new($body,[Drawing.Color]::FromArgb(110,123,139),
          [Drawing.Color]::FromArgb(207,214,221),[Drawing.Drawing2D.LinearGradientMode]::Vertical)
    $edge=[Drawing.Pen]::new([Drawing.Color]::FromArgb(70,83,98),1.3)
    try {
        $Graphics.FillRectangle($metal,$body)
        $Graphics.DrawRectangle($edge,[single]$body.X,[single]$body.Y,[single]$body.Width,[single]$body.Height)
        $rimX=if($FacesRight){$FaceX-17}else{$FaceX+4}
        $rim=[Drawing.RectangleF]::new([single]$rimX,[single]($top-4),[single]13,[single]($HeightPx+8))
        $Graphics.FillRectangle([Drawing.Brushes]::SlateGray,$rim)
        $Graphics.DrawRectangle($edge,[single]$rim.X,[single]$rim.Y,[single]$rim.Width,[single]$rim.Height)
        foreach($f in @(0.25,0.72)){
            $tick=if($FacesRight){$left+$BodyWidthPx*$f}else{$FaceX+$BodyWidthPx*$f}
            $Graphics.DrawLine([Drawing.Pens]::Gray,[single]$tick,[single]($top+4),[single]$tick,[single]($top+$HeightPx-4))
        }
        $labelFont=[Drawing.Font]::new('Segoe UI',8,[Drawing.FontStyle]::Bold)
        try {$Graphics.DrawString($Label,$labelFont,[Drawing.Brushes]::Black,[single]($left+14),[single]($top+5))}
        finally {$labelFont.Dispose()}
    } finally {$metal.Dispose();$edge.Dispose()}
}

function Draw-CtxStudioMachineJaws {
    param([System.Drawing.Graphics]$Graphics,[double]$StartX,[double]$EndX,[double]$Y,[double]$StockDiameterPx,
          [string]$Side='CB')
    $width=$EndX-$StartX
    if($width -le 0){return}
    $jawHeight=[Math]::Max(6,[Math]::Min(12,$StockDiameterPx*0.17))
    $stockTop=$Y-$StockDiameterPx/2
    $stockBottom=$Y+$StockDiameterPx/2
    $pen=[Drawing.Pen]::new([Drawing.Color]::FromArgb(96,66,49),1.2)
    try {
        foreach($jawTop in @(($stockTop-$jawHeight),$stockBottom)){
            $r=[Drawing.RectangleF]::new([single]$StartX,[single]$jawTop,[single]$width,[single]$jawHeight)
            $Graphics.FillRectangle([Drawing.Brushes]::DarkGoldenrod,$r)
            $Graphics.DrawRectangle($pen,[single]$r.X,[single]$r.Y,[single]$r.Width,[single]$r.Height)
        }
    }finally {$pen.Dispose()}
}

function Draw-CtxStudioDimension {
    param([System.Drawing.Graphics]$Graphics,[double]$X0,[double]$X1,[double]$Y,[string]$Label)
    if($X1 -le $X0 + 2){return}
    $p=[Drawing.Pen]::new([Drawing.Color]::FromArgb(65,79,99),1)
    $f=[Drawing.Font]::new('Segoe UI',8)
    try {
        $Graphics.DrawLine($p,[single]$X0,[single]$Y,[single]$X1,[single]$Y)
        foreach($xt in @($X0,$X1)){$Graphics.DrawLine($p,[single]$xt,[single]($Y-4),[single]$xt,[single]($Y+4))}
        $Graphics.DrawString($Label,$f,[Drawing.Brushes]::Black,[single](($X0+$X1)/2-17),[single]($Y+5))
    }finally {$p.Dispose();$f.Dispose()}
}

function Draw-CtxStudioGeometry {
    param([System.Drawing.Graphics]$Graphics,[System.Drawing.Rectangle]$Bounds,$Setup,$StockDiameterMm=$null,
          $BpChuckDiameterMm=$null,$CbChuckDiameterMm=$null)
    $g=$Graphics
    $g.Clear([Drawing.Color]::FromArgb(249,251,253))
    $g.SmoothingMode=[Drawing.Drawing2D.SmoothingMode]::AntiAlias
    $w=[Math]::Max(260,$Bounds.Width);$h=[Math]::Max(270,$Bounds.Height)
    $font=[Drawing.Font]::new('Segoe UI',9)
    $small=[Drawing.Font]::new('Segoe UI',8)
    $emphasis=[Drawing.Font]::new('Segoe UI',9,[Drawing.FontStyle]::Bold)
    try {
        $g.DrawString('AXIAL MACHINE VIEW  |  workpiece dimensions from WPD; machine shapes are simplified',
            $emphasis,[Drawing.Brushes]::DarkSlateGray,12,7)
        if($null -eq $Setup -or $null -eq $Setup.Finished -or $null -eq $Setup.Grip){
            $g.DrawString('Unresolved finished length or transfer grip - cannot position the part.',
                $font,[Drawing.Brushes]::DarkOrange,12,52)
            return
        }
        $model=Get-CtxStudioMachineMetrics $Setup.Finished $StockDiameterMm $BpChuckDiameterMm $CbChuckDiameterMm $w $h
        if($null -eq $model){
            $g.DrawString('STOCK DIAMETER UNKNOWN - NOT TO SCALE. Enter an actual stock reference diameter.',
                $font,[Drawing.Brushes]::DarkOrange,12,44)
            $g.DrawString('No guessed physical part diameter is used for machine positioning.',
                $small,[Drawing.Brushes]::DimGray,12,64)
            return
        }
        $ratio=$model.Ratio
        $g.DrawString(('Finished L={0} mm | stock ref DIA={1} mm | L/D={2:0.00} | CB grip={3} mm' -f
                (Format-CtxStudioValue $Setup.Finished),(Format-CtxStudioValue $StockDiameterMm),$ratio,
                (Format-CtxStudioValue $Setup.Grip)), $small,[Drawing.Brushes]::DimGray,12,31)
        $g.DrawString('Stock envelope ONLY (not finished CAD profile). Spindle travel and jaw length not verified.',
                $small,[Drawing.Brushes]::SaddleBrown,12,48)
        $partW=[double]$model.LengthPx
        $partH=[double]$model.StockDiameterPx
        $gripW=[Math]::Max(0,[Math]::Min($partW,([double]$Setup.Grip/[double]$Setup.Finished)*$partW))
        $bpW=104.0;$cbW=104.0;$left=18.0
        $bpFace=$left+$bpW
        $csFaceBefore=$bpFace+$partW
        $csFaceAfter=$w-20-$cbW
        $y1=if($h -lt 400){145.0}else{[Math]::Max(160.0,[Math]::Min(195.0,$h*0.35))}
        $y2=if($h -lt 400){$h-80.0}else{[Math]::Max($y1+180.0,[Math]::Min($h-95.0,$h*0.77))}
        $showDetailed=($h -ge 400)
        $g.DrawString('1  CB GRIPPING BEFORE CUT-OFF',$emphasis,[Drawing.Brushes]::Black,12,[single]($y1-$model.BpDiameterPx/2-34))
        $g.DrawString('2  CB HOLDING AFTER CUT-OFF',$emphasis,[Drawing.Brushes]::Black,12,[single]($y2-$model.BpDiameterPx/2-34))
        foreach($yy in @($y1,$y2)){
            $axis=[Drawing.Pen]::new([Drawing.Color]::Silver,1)
            try {$axis.DashStyle=[Drawing.Drawing2D.DashStyle]::Dash
                $g.DrawLine($axis,[single]0,[single]$yy,[single]($w-7),[single]$yy)
            }finally{$axis.Dispose()}
        }
        # The spindle-body axial LENGTHS are pictograms; optional chuck OUTSIDE
        # diameters are to scale relative to the stock cross section.
        Draw-CtxStudioMachineSpindle $g $bpFace $y1 $model.BpDiameterPx $bpW $true 'BP / MAIN'
        Draw-CtxStudioMachineSpindle $g $csFaceBefore $y1 $model.CbDiameterPx $cbW $false 'CB / COUNTER'
        Draw-CtxStudioStockEnvelope $g $bpFace $y1 $partW $partH
        $bpJawW=[Math]::Min(20,[Math]::Max(4,$partW*0.12))
        Draw-CtxStudioMachineJaws $g $bpFace ($bpFace+$bpJawW) $y1 $partH 'BP'
        Draw-CtxStudioMachineJaws $g ($csFaceBefore-$gripW) $csFaceBefore $y1 $partH 'CB'
        $cut=[Drawing.Pen]::new([Drawing.Color]::Firebrick,2)
        try{$g.DrawLine($cut,[single]$bpFace,[single]($y1-$partH/2-11),[single]$bpFace,[single]($y1+$partH/2+11))}
        finally{$cut.Dispose()}
        if($showDetailed){
            if($partW -ge 75){Draw-CtxStudioDimension $g $bpFace $csFaceBefore ($y1+$model.BpDiameterPx/2+12) ('L {0} mm' -f (Format-CtxStudioValue $Setup.Finished))}
            if($gripW -ge 18){Draw-CtxStudioDimension $g ($csFaceBefore-$gripW) $csFaceBefore ($y1-$partH/2-24) ('Grip {0}' -f (Format-CtxStudioValue $Setup.Grip))}
        }
        # AFTER TRANSFER: the BP releases. Draw the part anchored at the CB end;
        # machine translations between these snapshots are not inferred.
        Draw-CtxStudioMachineSpindle $g $bpFace $y2 $model.BpDiameterPx $bpW $true 'BP / MAIN'
        Draw-CtxStudioMachineSpindle $g $csFaceAfter $y2 $model.CbDiameterPx $cbW $false 'CB / COUNTER'
        $partAfterX=$csFaceAfter-$partW
        Draw-CtxStudioStockEnvelope $g $partAfterX $y2 $partW $partH
        Draw-CtxStudioMachineJaws $g ($csFaceAfter-$gripW) $csFaceAfter $y2 $partH 'CB'
        if($showDetailed){
            $freeNose=[Math]::Max(0,$partW-$gripW)
            if($freeNose -ge 20){Draw-CtxStudioDimension $g $partAfterX ($csFaceAfter-$gripW) ($y2+$model.CbDiameterPx/2+11) ('Free {0} mm' -f (Format-CtxStudioValue $Setup.FreeNose))}
        }
        # Explicitly distinguish scale-controlled stock/jaws OD from symbols.
        $caption=if($model.ChuckDiameterKnown){'Stock and entered BP/CB chuck OUTSIDE diameters scaled together; jaws/nose travel symbolic.'}
                 else{'Stock L/D scaled; entered chuck OD scaled; unknown chuck OD and machine gap: NOT TO SCALE.'}
        $captionY=[single]([Math]::Min($h-35,$y2+$model.CbDiameterPx/2+31))
        $g.DrawString($caption,$small,[Drawing.Brushes]::SaddleBrown,12,$captionY)
        if($h -gt 350){
            $g.DrawString('Steel: spindle/chuck symbol | Gold: jaws | Blue: stock reference | Red: cut-off plane | dashed: spindle axis',
                $small,[Drawing.Brushes]::DimGray,12,[single]($h-19))
        }
    }finally{$font.Dispose();$small.Dispose();$emphasis.Dispose()}
}

function Show-CtxTransferStudio {
    param($SourceSetup,[System.Windows.Forms.IWin32Window]$Owner)
    if($null -eq $SourceSetup){throw 'No valid transfer setup is loaded.'}
    $state=[pscustomobject]@{Source=$SourceSetup;Working=$SourceSetup;Overrides=@{};Updating=$false;DiameterEdited=$false;UpdatingDiameter=$false;EditingTextBox=$null;LiveHandler=$null}
    $f=[Windows.Forms.Form]::new()
    $f.Text='CTX Transfer Studio - axial machine view (engineering review)'
    $f.Width=1440;$f.Height=830;$f.MinimumSize=[Drawing.Size]::new(1050,630);$f.StartPosition='CenterParent'
    $f.Font=[Drawing.Font]::new('Segoe UI',9)
    $root=[Windows.Forms.TableLayoutPanel]::new();$root.Dock='Fill';$root.RowCount=3;$root.ColumnCount=1
    [void]$root.RowStyles.Add([Windows.Forms.RowStyle]::new([Windows.Forms.SizeType]::Absolute,62))
    [void]$root.RowStyles.Add([Windows.Forms.RowStyle]::new([Windows.Forms.SizeType]::Percent,100))
    [void]$root.RowStyles.Add([Windows.Forms.RowStyle]::new([Windows.Forms.SizeType]::Absolute,50))
    $f.Controls.Add($root)
    $head=[Windows.Forms.Label]::new();$head.Dock='Fill';$head.Padding=[Windows.Forms.Padding]::new(12,8,0,0)
    $head.Text="TRANSFER SETUP  |  $([string]$SourceSetup.Mode.ToUpperInvariant())  |  Source: $([string]$SourceSetup.Source)`r`nRead from NC file. Edits are a what-if scenario and never write back to the WPD."
    $root.Controls.Add($head,0,0)
    $split=[Windows.Forms.SplitContainer]::new();$split.Dock='Fill';$split.Orientation='Vertical';$split.Panel1MinSize=270
    $root.Controls.Add($split,0,1)
    $grid=[Windows.Forms.DataGridView]::new();$grid.Dock='Fill';$grid.RowHeadersVisible=$false
    $grid.AllowUserToAddRows=$false;$grid.AllowUserToDeleteRows=$false;$grid.AutoSizeColumnsMode='None'
    $grid.EditMode=[Windows.Forms.DataGridViewEditMode]::EditOnKeystrokeOrF2
    [void]$grid.Columns.Add('Variable','I_R8')
    [void]$grid.Columns.Add('Value','Value')
    [void]$grid.Columns.Add('Expression','Source expression')
    [void]$grid.Columns.Add('Meaning','Meaning')
    $grid.Columns['Variable'].Width=78;$grid.Columns['Value'].Width=96;$grid.Columns['Expression'].Width=115;$grid.Columns['Meaning'].Width=260
    $grid.Columns['Variable'].ReadOnly=$true;$grid.Columns['Expression'].ReadOnly=$true;$grid.Columns['Meaning'].ReadOnly=$true
    foreach($key in @($SourceSetup.RawExpressions.Keys | Sort-Object)){
        $idx=[int]$key;$expr=[string]$SourceSetup.RawExpressions[$idx]
        $numeric= $expr -match '^\s*[+\-]?(?:\d+(?:[.,]\d*)?|[.,]\d+)\s*$'
        $value=if($SourceSetup.Values.ContainsKey($idx)){Format-CtxStudioValue $SourceSetup.Values[$idx]}else{'--'}
        $ri=$grid.Rows.Add(('I_R8[{0:00}]' -f $idx),$value,$expr,(Get-CtxVariableMeaning $idx $SourceSetup.Mode))
        $grid.Rows[$ri].Tag=$idx
        $grid.Rows[$ri].Cells['Value'].ReadOnly=(-not $numeric)
        if(-not $numeric){$grid.Rows[$ri].DefaultCellStyle.BackColor=[Drawing.Color]::FromArgb(240,244,248)}
    }
    $left=[Windows.Forms.TableLayoutPanel]::new();$left.Dock='Fill';$left.RowCount=2;$left.ColumnCount=1
    [void]$left.RowStyles.Add([Windows.Forms.RowStyle]::new([Windows.Forms.SizeType]::Absolute,44))
    [void]$left.RowStyles.Add([Windows.Forms.RowStyle]::new([Windows.Forms.SizeType]::Percent,100))
    $note=[Windows.Forms.Label]::new();$note.Dock='Fill';$note.Text='LIVE preview while typing a number; Enter commits, Esc cancels. Siemens NC unchanged.'
    $note.Padding=[Windows.Forms.Padding]::new(8,9,0,0);$left.Controls.Add($note,0,0);$left.Controls.Add($grid,0,1)
    $split.Panel1.Controls.Add($left)
    $right=[Windows.Forms.TableLayoutPanel]::new();$right.Dock='Fill';$right.ColumnCount=1;$right.RowCount=3
    [void]$right.RowStyles.Add([Windows.Forms.RowStyle]::new([Windows.Forms.SizeType]::Absolute,42))
    [void]$right.RowStyles.Add([Windows.Forms.RowStyle]::new([Windows.Forms.SizeType]::Percent,74))
    [void]$right.RowStyles.Add([Windows.Forms.RowStyle]::new([Windows.Forms.SizeType]::Percent,26))
    $split.Panel2.Controls.Add($right)
    $diaBar=[Windows.Forms.FlowLayoutPanel]::new();$diaBar.Dock='Fill';$diaBar.WrapContents=$false
    $diaText=[Windows.Forms.Label]::new();$diaText.Text='Reference stock diameter (mm):';$diaText.AutoSize=$true;$diaText.Padding=[Windows.Forms.Padding]::new(4,7,2,0)
    $diaBar.Controls.Add($diaText)
    $diaInput=[Windows.Forms.TextBox]::new();$diaInput.Width=78;$diaBar.Controls.Add($diaInput)
    $bpDiaText=[Windows.Forms.Label]::new();$bpDiaText.Text='BP chuck OD:';$bpDiaText.AutoSize=$true;$bpDiaText.Padding=[Windows.Forms.Padding]::new(8,7,2,0)
    $diaBar.Controls.Add($bpDiaText)
    $bpDiaInput=[Windows.Forms.TextBox]::new();$bpDiaInput.Width=62
    $diaBar.Controls.Add($bpDiaInput)
    $cbDiaText=[Windows.Forms.Label]::new();$cbDiaText.Text='CB chuck OD:';$cbDiaText.AutoSize=$true;$cbDiaText.Padding=[Windows.Forms.Padding]::new(8,7,2,0)
    $diaBar.Controls.Add($cbDiaText)
    $cbDiaInput=[Windows.Forms.TextBox]::new();$cbDiaInput.Width=62;$diaBar.Controls.Add($cbDiaInput)
    $diaInfo=[Windows.Forms.Label]::new();$diaInfo.Text='ODs optional; source NC unchanged';$diaInfo.AutoSize=$true;$diaInfo.Padding=[Windows.Forms.Padding]::new(5,7,0,0)
    $diaBar.Controls.Add($diaInfo);$right.Controls.Add($diaBar,0,0)
    $diagram=[Windows.Forms.PictureBox]::new();$diagram.Dock='Fill';$diagram.BackColor=[Drawing.Color]::White
    $right.Controls.Add($diagram,0,1)
    $details=[Windows.Forms.TextBox]::new();$details.Dock='Fill';$details.ReadOnly=$true;$details.Multiline=$true
    $details.WordWrap=$false;$details.ScrollBars='Both';$details.Font=[Drawing.Font]::new('Consolas',9)
    $right.Controls.Add($details,0,2)
    $bar=[Windows.Forms.FlowLayoutPanel]::new();$bar.Dock='Fill';$bar.FlowDirection='RightToLeft';$bar.WrapContents=$false
    $root.Controls.Add($bar,0,2)
    $close=[Windows.Forms.Button]::new();$close.Text='Close';$close.AutoSize=$true;$bar.Controls.Add($close)
    $copy=[Windows.Forms.Button]::new();$copy.Text='Copy review';$copy.AutoSize=$true;$bar.Controls.Add($copy)
    $save=[Windows.Forms.Button]::new();$save.Text='Save review .txt';$save.AutoSize=$true;$bar.Controls.Add($save)
    $reset=[Windows.Forms.Button]::new();$reset.Text='Reset edits';$reset.AutoSize=$true;$bar.Controls.Add($reset)
    $recalc={
        param($PreviewOverrides=$null,[bool]$KeepEditing=$false)
        $effectiveOverrides=if($null -ne $PreviewOverrides){$PreviewOverrides}else{$state.Overrides}
        $state.Working=Get-CtxStudioWhatIfSetup $state.Source $effectiveOverrides
        if(-not $state.DiameterEdited){
            $stockDia=$null
            if($state.Working.Mode -eq 'classic' -and $state.Working.Values.ContainsKey(6)){
                $candidate=[double]$state.Working.Values[6]
                if($candidate -gt 0){$stockDia=$candidate}
            }
            $state.UpdatingDiameter=$true
            try{$diaInput.Text=if($null -ne $stockDia){Format-CtxStudioValue $stockDia}else{''}}
            finally{$state.UpdatingDiameter=$false}
        }
        $details.Text=(Get-CtxStudioReviewText $state.Source $state.Working $effectiveOverrides) +
            ("`r`n`r`nVIEW REFERENCE ONLY - NOT SIEMENS INPUT`r`nStock diameter: {0} mm | BP chuck OD: {1} mm | CB chuck OD: {2} mm`r`nChuck axial depth and jaw outline are illustrative; machine Z positions are not calculated.`r`n" -f
               $(if($diaInput.Text.Trim()){$diaInput.Text.Trim()}else{'UNRESOLVED'}),
               $(if($bpDiaInput.Text.Trim()){$bpDiaInput.Text.Trim()}else{'UNKNOWN'}),
               $(if($cbDiaInput.Text.Trim()){$cbDiaInput.Text.Trim()}else{'UNKNOWN'}))
        $diagram.Invalidate()
        $head.Text="TRANSFER SETUP  |  $($state.Working.Mode.ToUpperInvariant())  |  Source: $($state.Source.Source)`r`n" + $(if($KeepEditing){'LIVE PREVIEW - Enter to commit, Esc to cancel. Source NC unchanged.'}elseif($state.Overrides.Count){'WHAT-IF VALUES - the Siemens source is unchanged.'}else{'SOURCE VALUES - no changes made.'})
        # Derived values refresh immediately too, but NEVER replace the active
        # editing TextBox cell or interrupt the user's caret/selection.
        $state.Updating=$true
        try{
            foreach($row in @($grid.Rows)){
                if($KeepEditing -and $grid.CurrentCell -eq $row.Cells['Value']){continue}
                $idx=[int]$row.Tag
                $row.Cells['Value'].Value=if($state.Working.Values.ContainsKey($idx)){Format-CtxStudioValue $state.Working.Values[$idx]}else{'--'}
                $row.Cells['Value'].Style.ForeColor=if($effectiveOverrides.ContainsKey($idx)){[Drawing.Color]::DarkOrange}else{[Drawing.Color]::Black}
            }
        }finally{$state.Updating=$false}
    }.GetNewClosure()
    # WinForms CellEndEdit fires only after focus moves away. Use the editing
    # TextBox event for immediate redrawing without committing the NC scenario.
    $grid.Add_EditingControlShowing({
        param($sender,$eventArgs)
        if($null -ne $state.EditingTextBox -and $null -ne $state.LiveHandler){
            $state.EditingTextBox.Remove_TextChanged($state.LiveHandler)
        }
        $state.EditingTextBox=$null
        $state.LiveHandler=$null
        if($null -eq $grid.CurrentCell -or $grid.CurrentCell.OwningColumn.Name -ne 'Value') {return}
        if($grid.CurrentCell.ReadOnly){return}
        $editor=$eventArgs.Control -as [Windows.Forms.TextBox]
        if($null -eq $editor){return}
        $state.EditingTextBox=$editor
        $state.LiveHandler={
            if($state.Updating -or $null -eq $grid.CurrentCell -or
               $grid.CurrentCell.OwningColumn.Name -ne 'Value'){return}
            $activeRow=$grid.CurrentCell.OwningRow
            if($activeRow.Cells['Value'].ReadOnly){return}
            $idx=[int]$activeRow.Tag
            $candidate=Get-CtxStudioLiveOverride $editor.Text $idx $state.Overrides
            if($candidate.Valid){
                $note.Text='LIVE preview (not saved). Enter commits, Esc cancels. Siemens NC unchanged.'
                & $recalc $candidate.Overrides $true
            } else {
                $note.Text='Incomplete number - previous valid preview retained. Enter a numeric value.'
            }
        }.GetNewClosure()
        $editor.Add_TextChanged($state.LiveHandler)
    }.GetNewClosure())
    $grid.Add_CellEndEdit({
        param($sender,$eventArgs)
        if($state.Updating){return}
        $row=$grid.Rows[$eventArgs.RowIndex];$idx=[int]$row.Tag
        $value=([string]$row.Cells['Value'].Value).Trim().Replace(',','.')
        $number=0.0
        if(-not [double]::TryParse($value,[Globalization.NumberStyles]::Float,[Globalization.CultureInfo]::InvariantCulture,[ref]$number) -or [double]::IsNaN($number) -or [double]::IsInfinity($number)){
            [Windows.Forms.MessageBox]::Show('Enter a finite numeric value. The source file has not changed.','Transfer Studio') | Out-Null
        } else {$state.Overrides[$idx]=$number}
        $note.Text='LIVE preview while typing a number; Enter commits, Esc cancels. Siemens NC unchanged.'
        & $recalc
    }.GetNewClosure())
    $diaInput.Add_TextChanged({
        if(-not $state.UpdatingDiameter){$state.DiameterEdited=$true;& $recalc}
    }.GetNewClosure())
    $bpDiaInput.Add_TextChanged({& $recalc}.GetNewClosure())
    $cbDiaInput.Add_TextChanged({& $recalc}.GetNewClosure())
    $diagram.Add_Paint({
        param($sender,$eventArgs)
        $dia=$null;$parsed=0.0
        $inputText=([string]$diaInput.Text).Trim().Replace(',','.')
        if([double]::TryParse($inputText,[Globalization.NumberStyles]::Float,[Globalization.CultureInfo]::InvariantCulture,[ref]$parsed) -and
           $parsed -gt 0 -and -not [double]::IsNaN($parsed) -and -not [double]::IsInfinity($parsed)){$dia=$parsed}
        $bpDiameter=$null; $cbDiameter=$null
        $validNumber=0.0
        $bpText=([string]$bpDiaInput.Text).Trim().Replace(',','.')
        if([double]::TryParse($bpText,[Globalization.NumberStyles]::Float,[Globalization.CultureInfo]::InvariantCulture,[ref]$validNumber) -and
            $validNumber -gt 0 -and -not [double]::IsNaN($validNumber) -and -not [double]::IsInfinity($validNumber)){$bpDiameter=$validNumber}
        $validNumber=0.0
        $cbText=([string]$cbDiaInput.Text).Trim().Replace(',','.')
        if([double]::TryParse($cbText,[Globalization.NumberStyles]::Float,[Globalization.CultureInfo]::InvariantCulture,[ref]$validNumber) -and
            $validNumber -gt 0 -and -not [double]::IsNaN($validNumber) -and -not [double]::IsInfinity($validNumber)){$cbDiameter=$validNumber}
        Draw-CtxStudioGeometry $eventArgs.Graphics $diagram.ClientRectangle $state.Working $dia $bpDiameter $cbDiameter
    }.GetNewClosure())
    $reset.Add_Click({
        $state.Overrides.Clear();$state.DiameterEdited=$false
        $bpDiaInput.Text='';$cbDiaInput.Text=''
        & $recalc
    }.GetNewClosure())
    $copy.Add_Click({[Windows.Forms.Clipboard]::SetText($details.Text)}.GetNewClosure())
    $save.Add_Click({
        $sd=[Windows.Forms.SaveFileDialog]::new();$sd.Filter='Engineering review text|*.txt'
        $sd.FileName='CTX-transfer-review.txt';$sd.DefaultExt='txt';$sd.AddExtension=$true
        if($sd.ShowDialog($f) -eq [Windows.Forms.DialogResult]::OK){
            [IO.File]::WriteAllText($sd.FileName,$details.Text,[Text.UTF8Encoding]::new($false))
        }
    }.GetNewClosure())
    $close.Add_Click({$f.Close()}.GetNewClosure())
    $f.Add_FormClosed({
        if($null -ne $state.EditingTextBox -and $null -ne $state.LiveHandler){
            $state.EditingTextBox.Remove_TextChanged($state.LiveHandler)
        }
    }.GetNewClosure())
    $f.Add_Shown({$split.SplitterDistance=[Math]::Min(405,[Math]::Max(280,[int]($split.ClientSize.Width*0.38)))}.GetNewClosure())
    & $recalc
    [void]$f.ShowDialog($Owner)
}

function Show-CtxTransferStudioFromNc {
    param([string]$InitialPath='',[System.Windows.Forms.IWin32Window]$Owner)
    $setup=$null
    if($script:NcPackage -and $script:NcPackage.Setup -and $InitialPath){
        $selectedPath=([IO.Path]::GetFullPath($InitialPath)).TrimEnd('\')
        $packagePath=([IO.Path]::GetFullPath([string]$script:NcPackage.Root)).TrimEnd('\')
        $lastReadPath=if($script:LastNcFolder){([IO.Path]::GetFullPath([string]$script:LastNcFolder)).TrimEnd('\')}else{''}
        if($selectedPath -ieq $packagePath -or ($lastReadPath -and $selectedPath -ieq $lastReadPath)){
            $setup=$script:NcPackage.Setup
        }
    }
    if($null -eq $setup -and $InitialPath -and (Test-Path -LiteralPath $InitialPath -PathType Container)){
        $candidateFile=Join-Path $InitialPath '1_2.MPF'
        if(Test-Path -LiteralPath $candidateFile -PathType Leaf){
            $setup=Read-CtxTransferSetupText (Read-NcFileText $candidateFile) $candidateFile
        }
    }
    if($null -eq $setup){
        $dlg=[Windows.Forms.OpenFileDialog]::new()
        $dlg.Title='Select a Siemens transfer setup file'
        $dlg.Filter='Siemens setup|*.mpf;*.spf;*.nc;*.txt|All files|*.*'
        if($InitialPath -and (Test-Path -LiteralPath $InitialPath -PathType Container)){$dlg.InitialDirectory=$InitialPath}
        if($dlg.ShowDialog($Owner) -ne [Windows.Forms.DialogResult]::OK){return}
        $setup=Read-CtxTransferSetupText (Read-NcFileText $dlg.FileName) $dlg.FileName
    }
    if($setup.AssignmentCount -eq 0){throw 'Selected file contains no I_R8 setup assignments.'}
    Show-CtxTransferStudio $setup $Owner
}
