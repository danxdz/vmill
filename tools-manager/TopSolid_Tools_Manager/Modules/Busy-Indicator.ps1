# Portable busy indicator for blocking TopSolid workflows.
# WinForms animation runs on its OWN STA UI thread. All TopSolid API calls remain
# on the original application thread: never use this thread for COM/TopSolid work.
# No dependencies beyond Windows PowerShell 5.1 + installed .NET Framework.
$script:UiBusyActive = $false
$script:UiBusyWindow = $null
$script:UiBusyInitAttempted = $false
$script:UiBusyEngineAvailable = $false
$script:UiBusyProgress = $null
$script:UiBusyLabel = $null

function Initialize-UiBusyEngine {
    if ($script:UiBusyInitAttempted) { return $script:UiBusyEngineAvailable }
    $script:UiBusyInitAttempted = $true
    try {
        if (-not ('TsmBusyIndicator' -as [type])) {
            $source = @'
using System;
using System.Drawing;
using System.Diagnostics;
using System.Threading;
using System.Windows.Forms;

// A small independent window, not a TopSolid worker. Native progress marquee
// and elapsed clock remain responsive while the calling UI thread is blocked.
public sealed class TsmBusyIndicator {
    private readonly object gate = new object();
    private readonly string title;
    private readonly Stopwatch watch = new Stopwatch();
    private Thread worker;
    private Form window;
    private Label messageLabel;
    private bool stopping;
    private string message;

    public TsmBusyIndicator(string initialMessage) {
        title = "TopSolid Tools Manager - Working";
        message = initialMessage ?? "Working...";
    }

    public void Start() {
        lock (gate) {
            if (worker != null) return;
            watch.Start();
            worker = new Thread(new ThreadStart(Run));
            worker.IsBackground = true;
            worker.Name = "TSM Busy UI (not TopSolid)";
            worker.SetApartmentState(ApartmentState.STA);
            worker.Start();
        }
    }

    private void Run() {
        try {
            // Do not flash a progress window for sub-second work.
            Thread.Sleep(320);
            lock (gate) { if (stopping) return; }
            using (Form f = new Form()) {
                f.Text = title;
                f.FormBorderStyle = FormBorderStyle.FixedToolWindow;
                f.StartPosition = FormStartPosition.CenterScreen;
                f.ClientSize = new Size(440, 115);
                f.ControlBox = false;
                f.ShowInTaskbar = false;
                f.TopMost = true;
                f.BackColor = Color.White;

                Label heading = new Label();
                heading.Text = "TopSolid operation in progress";
                heading.Font = new Font("Segoe UI", 10f, FontStyle.Bold);
                heading.Location = new Point(16, 9);
                heading.Size = new Size(410, 23);
                f.Controls.Add(heading);

                Label m = new Label();
                m.Location = new Point(16, 34);
                m.Size = new Size(410, 20);
                m.AutoEllipsis = true;
                f.Controls.Add(m);

                ProgressBar bar = new ProgressBar();
                bar.Style = ProgressBarStyle.Marquee;
                bar.MarqueeAnimationSpeed = 28;
                bar.Location = new Point(16, 61);
                bar.Size = new Size(408, 13);
                f.Controls.Add(bar);

                Label elapsed = new Label();
                elapsed.ForeColor = Color.DimGray;
                elapsed.Location = new Point(16, 82);
                elapsed.Size = new Size(408, 20);
                f.Controls.Add(elapsed);

                lock (gate) {
                    if (stopping) return;
                    window = f;
                    messageLabel = m;
                    m.Text = message;
                }

                System.Windows.Forms.Timer timer = new System.Windows.Forms.Timer();
                timer.Interval = 400;
                timer.Tick += delegate(object sender, EventArgs e) {
                    bool shouldStop;
                    lock (gate) { shouldStop = stopping; }
                    if (shouldStop) { f.Close(); return; }
                    elapsed.Text = "Elapsed " + watch.Elapsed.ToString(@"mm\:ss") + "  -  please wait";
                };
                f.Shown += delegate(object sender, EventArgs e) {
                    timer.Start();
                    lock (gate) { if (stopping) f.Close(); }
                };
                try { f.ShowDialog(); }
                finally { timer.Stop(); timer.Dispose(); }
            }
        } catch (Exception) {
            // The main app remains usable even if this optional window fails.
        } finally {
            lock (gate) { window = null; messageLabel = null; }
            watch.Stop();
        }
    }

    public void SetMessage(string value) {
        Form f;
        Label label;
        lock (gate) {
            message = value ?? "Working...";
            f = window;
            label = messageLabel;
        }
        if (f == null || label == null) return;
        try {
            if (f.IsHandleCreated && !f.IsDisposed) {
                f.BeginInvoke(new MethodInvoker(delegate { if (!label.IsDisposed) label.Text = message; }));
            }
        } catch (InvalidOperationException) { }

    }

    public void Stop() {
        Form f;
        lock (gate) { stopping = true; f = window; }
        if (f == null) return;
        try {
            if (f.IsHandleCreated && !f.IsDisposed) {
                f.BeginInvoke(new MethodInvoker(delegate { if (!f.IsDisposed) f.Close(); }));
            }
        } catch (InvalidOperationException) { }

    }
}
'@
            Add-Type -TypeDefinition $source -ReferencedAssemblies @('System.Windows.Forms.dll','System.Drawing.dll') -ErrorAction Stop
        }
        $script:UiBusyEngineAvailable = $true
    } catch {
        $script:UiBusyEngineAvailable = $false
        try { Write-Log ('Busy animation unavailable: ' + $_.Exception.Message) 'WARN' } catch { $null = $_ }
    }
    return $script:UiBusyEngineAvailable
}

# Timings use the existing session log; no extra worker or installation.
function Write-TsmBusyStage {
    param([string]$Message)
    $now=[Diagnostics.Stopwatch]::GetTimestamp()
    if($script:TsmBusyStageName){
        $elapsed=($now-$script:TsmBusyStageStarted)/[double][Diagnostics.Stopwatch]::Frequency
        try{Write-Log ('Stage finished ({0:F3}s): {1}' -f $elapsed,$script:TsmBusyStageName)}catch{}
    }
    $script:TsmBusyStageName=$Message;$script:TsmBusyStageStarted=$now
    if($Message){try{Write-Log ('Stage started: '+$Message)}catch{}}
}

function Start-UiBusy {
    param([string]$Message = 'Working')
    if ($script:UiBusyActive) {
        Set-UiBusyMessage $Message
        return
    }
    $script:UiBusyActive = $true
    Write-TsmBusyStage $Message
    try {
        if ($null -ne $script:UiBusyLabel) {
            $script:UiBusyLabel.Text = 'Working: ' + $Message
            $script:UiBusyLabel.Padding = New-Object System.Windows.Forms.Padding(142,0,8,0)
        }
        if ($null -ne $script:UiBusyProgress) { $script:UiBusyProgress.Visible = $true }
        # Unit tests and headless calls never construct a WinForms window.
        if ($null -ne $form -and (Initialize-UiBusyEngine)) {
            $script:UiBusyWindow = New-Object -TypeName TsmBusyIndicator -ArgumentList @($Message)
            $script:UiBusyWindow.Start()
        }
    } catch {
        try { Write-Log ('Busy indicator start failed: ' + $_.Exception.Message) 'WARN' } catch { $null = $_ }
    }
}

function Set-UiBusyMessage {
    param([string]$Message)
    if (-not $script:UiBusyActive) { return }
    if($Message -ne $script:TsmBusyStageName){Write-TsmBusyStage $Message}
    try {
        if ($null -ne $script:UiBusyLabel) { $script:UiBusyLabel.Text = 'Working: ' + $Message }
        if ($null -ne $script:UiBusyWindow) { $script:UiBusyWindow.SetMessage($Message) }
    } catch {
        try { Write-Log ('Busy status update failed: ' + $_.Exception.Message) 'WARN' } catch { $null = $_ }
    }
}

function Stop-UiBusy {
    if (-not $script:UiBusyActive) { return }
    Write-TsmBusyStage ''
    $script:UiBusyActive = $false
    try {
        if ($null -ne $script:UiBusyWindow) { $script:UiBusyWindow.Stop() }
    } catch {
        try { Write-Log ('Busy indicator stop failed: ' + $_.Exception.Message) 'WARN' } catch { $null = $_ }
    } finally {
        $script:UiBusyWindow = $null
        try {
            if ($null -ne $script:UiBusyProgress) { $script:UiBusyProgress.Visible = $false }
            if ($null -ne $script:UiBusyLabel) {
                $script:UiBusyLabel.Padding = New-Object System.Windows.Forms.Padding(10,0,8,0)
                $script:UiBusyLabel.Text = 'Ready'
            }
        } catch { $null = $_ }
    }
}

function Invoke-WithBusy {
    param([string]$Message, [scriptblock]$Action)
    if ($null -eq $Action) { throw 'Busy action is required.' }
    if ($script:UiBusyActive) {
        # DoEvents in legacy TopSolid loops can dispatch click handlers again.
        # Refuse re-entry instead of starting another native operation.
        return
    }
    Start-UiBusy $Message
    try { & $Action }
    finally { Stop-UiBusy }
}
