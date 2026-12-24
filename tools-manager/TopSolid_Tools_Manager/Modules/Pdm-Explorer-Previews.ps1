# PDM Explorer native previews. Loads PDM preview bitmaps only on demand.
# Runs on the original TopSolid UI/automation thread; never mutates PDM.

function Get-PdmExplorerPageRows {
    param($Rows,[int]$Page=0,[int]$PageSize=18)
    if ($null -eq $Rows) { return @() }
    $source = @($Rows)
    $size = [Math]::Max(1,[Math]::Min(36,$PageSize))
    $index = [Math]::Max(0,$Page) * $size
    if ($index -ge $source.Count) { return @() }
    $last = [Math]::Min($source.Count,$index + $size)
    for ($i=$index; $i -lt $last; $i++) { Write-Output $source[$i] }
}

function Clear-PdmExplorerSelectedPreview {
    if ($null -eq $script:PdmPreviewPicture) { return }
    $old = $script:PdmPreviewPicture.Image
    $script:PdmPreviewPicture.Image = $null
    $script:PdmPreviewLoadedKey = ''
    if ($null -ne $old) { try { $old.Dispose() } catch { Write-SilentCatch $_ } }
    if ($null -ne $script:PdmPreviewCaption) { $script:PdmPreviewCaption.Text = 'Select a PDM document for a preview' }
}

function Set-PdmExplorerSelectedPreview {
    param($Row)
    if ($null -eq $script:PdmPreviewPicture) { return }
    if ($null -eq $Row) { Clear-PdmExplorerSelectedPreview; return }
    $key = [string]$Row.PdmId
    if ($key -and $key -eq $script:PdmPreviewLoadedKey) { return }
    Clear-PdmExplorerSelectedPreview
    if ($null -ne $script:PdmPreviewCaption) { $script:PdmPreviewCaption.Text = [string]$Row.Name }
    $script:PdmPreviewLoadedKey = $key
    $sourceImage = $null
    try {
        $id = Resolve-RowPdmObjectId $Row $false
        if ($null -eq $id -or -not (Test-IsPdmObjectId $id)) { throw 'PDM ID not available' }
        $sourceImage = Get-PdmPreviewBitmap $id
        if ($null -eq $sourceImage) { throw 'No native PDM preview' }
        $script:PdmPreviewPicture.Image = New-Object System.Drawing.Bitmap($sourceImage)
        if ($null -ne $script:PdmPreviewCaption) {
            $script:PdmPreviewCaption.Text = ('{0}  |  {1} x {2} px' -f $Row.Name,$sourceImage.Width,$sourceImage.Height)
        }
    } catch {
        if ($null -ne $script:PdmPreviewCaption) { $script:PdmPreviewCaption.Text = ('{0}  |  Preview unavailable' -f $Row.Name) }
        Write-SilentCatch $_
    } finally {
        if ($null -ne $sourceImage) { try { $sourceImage.Dispose() } catch { Write-SilentCatch $_ } }
    }
}

function New-PdmExplorerTileBitmap {
    param($Row,[int]$Width=138,[int]$Height=112)
    $target = [System.Drawing.Bitmap]::new($Width,$Height)
    $g = $null
    $native = $null
    try {
        $g = [System.Drawing.Graphics]::FromImage($target)
        $g.Clear([System.Drawing.Color]::White)
        $id = Resolve-RowPdmObjectId $Row $false
        if ($null -ne $id -and (Test-IsPdmObjectId $id)) { $native = Get-PdmPreviewBitmap $id }
        if ($null -ne $native -and $native.Width -gt 0 -and $native.Height -gt 0) {
            $factor = [Math]::Min(($Width-10) / [double]$native.Width,($Height-10) / [double]$native.Height)
            $w = [Math]::Max(1,[int][Math]::Round($native.Width*$factor))
            $h = [Math]::Max(1,[int][Math]::Round($native.Height*$factor))
            $rect = New-Object System.Drawing.Rectangle(([int](($Width-$w)/2)),([int](($Height-$h)/2)),$w,$h)
            $g.DrawImage($native,$rect)
        } else {
            $g.DrawString('No preview',[System.Drawing.SystemFonts]::DefaultFont,[System.Drawing.Brushes]::Gray,[float]26,[float]49)
        }
        $g.DrawRectangle([System.Drawing.Pens]::LightGray,0,0,$Width-1,$Height-1)
        return $target
    } catch {
        Write-SilentCatch $_
        return $target
    } finally {
        if ($null -ne $g) { $g.Dispose() }
        if ($null -ne $native) { try { $native.Dispose() } catch { Write-SilentCatch $_ } }
    }
}

function Clear-PdmExplorerGalleryImages {
    if ($null -eq $script:PdmGalleryList) { return }
    $oldImages = $script:PdmGalleryList.LargeImageList
    $script:PdmGalleryList.Items.Clear()
    $script:PdmGalleryList.LargeImageList = $null
    if ($null -ne $oldImages) { try { $oldImages.Dispose() } catch { Write-SilentCatch $_ } }
}

function Invalidate-PdmExplorerGallery {
    if ($null -eq $script:PdmGalleryPanel) { return }
    $script:PdmGalleryPage = 0
    Clear-PdmExplorerGalleryImages
    if ($null -ne $script:PdmGalleryPageLabel) {
        $script:PdmGalleryPageLabel.Text = 'Results changed - click Refresh thumbnails'
    }
}

function Render-PdmExplorerGallery {
    if ($null -eq $script:PdmGalleryPanel -or -not $script:PdmGalleryPanel.Visible) { return }
    $total = @($script:VisibleRows).Count
    $perPage = 18
    $lastPage = [Math]::Max(0,[int][Math]::Ceiling($total/[double]$perPage)-1)
    $script:PdmGalleryPage = [Math]::Max(0,[Math]::Min($lastPage,[int]$script:PdmGalleryPage))
    $rows = @(Get-PdmExplorerPageRows @($script:VisibleRows) $script:PdmGalleryPage $perPage)
    # A page switch must not retain the previous page's selected cutter.
    $script:PdmGallerySelecting = $true
    try { $script:Grid.ClearSelection() } finally { $script:PdmGallerySelecting = $false }
    Clear-PdmExplorerSelectedPreview
    $script:Details.Clear()
    Clear-PdmExplorerGalleryImages
    $images = New-Object System.Windows.Forms.ImageList
    $images.ImageSize = New-Object System.Drawing.Size(138,112)
    $images.ColorDepth = [System.Windows.Forms.ColorDepth]::Depth32Bit
    try {
        for ($i=0; $i -lt $rows.Count; $i++) {
            $row = $rows[$i]
            Set-UiBusyMessage ('PDM thumbnail {0}/{1}: {2}' -f ($i+1),$rows.Count,$row.Name)
            $bmp = New-PdmExplorerTileBitmap $row
            try { [void]$images.Images.Add($bmp) } finally { if ($null -ne $bmp) { $bmp.Dispose() } }
            $item = [System.Windows.Forms.ListViewItem]::new([string]$row.Name)
            $item.ImageIndex = $i
            $item.Tag = $row
            $item.ToolTipText = ('{0}  |  {1}' -f $row.Name,$row.Path)
            [void]$script:PdmGalleryList.Items.Add($item)
        }
        $script:PdmGalleryList.LargeImageList = $images
        $images = $null
    } finally {
        if ($null -ne $images) { $images.Dispose() }
    }
    $script:PdmGalleryPageLabel.Text = ('{0} / {1}  -  {2} matching documents  |  thumbnails loaded on demand' -f ($script:PdmGalleryPage+1),($lastPage+1),$total)
    $script:PdmGalleryPrev.Enabled = $script:PdmGalleryPage -gt 0
    $script:PdmGalleryNext.Enabled = $script:PdmGalleryPage -lt $lastPage
}

function Set-PdmExplorerGalleryMode {
    param([bool]$Show)
    if ($null -eq $script:PdmGalleryPanel) { return }
    $script:Grid.Visible = -not $Show
    $script:PdmGalleryPanel.Visible = $Show
    if ($Show) {
        $script:PdmGalleryPanel.BringToFront()
        if ($null -ne $script:PdmGalleryModeButton) { $script:PdmGalleryModeButton.Text = 'Table view' }
        Invoke-WithBusy 'Loading PDM thumbnails' { Render-PdmExplorerGallery }
    } else {
        if ($null -ne $script:PdmGalleryModeButton) { $script:PdmGalleryModeButton.Text = 'Thumbnail gallery' }
        Clear-PdmExplorerGalleryImages
        $script:Grid.BringToFront()
    }
}
