<#
.SYNOPSIS
    BeyondZenith Charger Overlay — Windows 10/11 Control Panel & Synced Overlay Engine (v1.1).
.DESCRIPTION
    Plays a full-screen, click-through, transparent anime power-up overlay synced to
    the Windows audio hardware clock whenever your laptop switches from battery to AC.
    Features a dark-glass WPF Control Panel with Global Settings, hover tooltips,
    System Tray icon, instant preview, and one-click Start with Windows toggle.
#>

$ErrorActionPreference = "Stop"

# Parse CLI flags
$TestMode = $false
$SilentStart = $false
$SmokeTest = $false
$CliMode = $null

for ($i = 0; $i -lt $args.Count; $i++) {
    $arg = ([string]$args[$i]).Trim()
    if ($arg -ieq "--test" -or $arg -ieq "-test") {
        $TestMode = $true
        if ($i + 1 -lt $args.Count) {
            $next = ([string]$args[$i + 1]).Trim()
            if (-not $next.StartsWith("-")) {
                $CliMode = $next.ToLowerInvariant()
                $i++
            }
        }
    }
    elseif ($arg -ieq "--mode" -or $arg -ieq "-mode") {
        if ($i + 1 -lt $args.Count) {
            $CliMode = ([string]$args[$i + 1]).Trim().ToLowerInvariant()
            $i++
        }
    }
    elseif ($arg -ieq "--silent" -or $arg -ieq "-silent") {
        $SilentStart = $true
    }
    elseif ($arg -ieq "--smoke-test" -or $arg -ieq "-smoketest") {
        $SmokeTest = $true
    }
}

$AppDir = $PSScriptRoot
$RootDir = Split-Path -Parent $AppDir
$AssetsDir = Join-Path $RootDir "assets"
$ConfigPath = Join-Path $RootDir "config.json"
$LogPath = Join-Path $RootDir "listener.log"
$IconPath = Join-Path $AppDir "beyondzenith.ico"
$InstallScript = Join-Path $AppDir "install-autostart.ps1"
$UninstallScript = Join-Path $AppDir "uninstall-autostart.ps1"

$TaskName = "BeyondZenithChargerOverlay"
$ReleasesUrl = "https://github.com/naveenalt2026-cpu/charger-anime-overlay/releases/latest"
$RepoUrl = "https://github.com/naveenalt2026-cpu/charger-anime-overlay"
$InstagramUrl = "https://www.instagram.com/beyoundzenith/"

$GokuWav = Join-Path $AssetsDir "goku_powerup_epic.wav"
$GokuFrames = Join-Path $AssetsDir "goku_frames.bin"
$NarutoWav = Join-Path $AssetsDir "rasengan.wav"
$NarutoFrames = Join-Path $AssetsDir "rasengan_frames.bin"

# Load assemblies
Add-Type -AssemblyName PresentationFramework
Add-Type -AssemblyName PresentationCore
Add-Type -AssemblyName WindowsBase
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

function Show-FriendlyError([string]$Title, [string]$Message) {
    if ($SmokeTest) {
        Write-Error $Message
        return
    }
    try {
        [System.Windows.Forms.MessageBox]::Show(
            $Message,
            $Title,
            [System.Windows.Forms.MessageBoxButtons]::OK,
            [System.Windows.Forms.MessageBoxIcon]::Warning
        ) | Out-Null
    }
    catch {
        Write-Error $Message
    }
}

# Verify required media packs exist before heavy startup
$missingFiles = @()
foreach ($req in @($GokuWav, $GokuFrames, $NarutoWav, $NarutoFrames)) {
    if (-not (Test-Path -LiteralPath $req)) {
        $missingFiles += (Split-Path -Leaf $req)
    }
}
if ($missingFiles.Count -gt 0) {
    $msg = "Required media files are missing from the 'assets' folder:`r`n`r`n" +
           ($missingFiles -join "`r`n") +
           "`r`n`r`nPlease download the full release ZIP from:`r`n$ReleasesUrl`r`n(Not the source-code ZIP.)"
    Show-FriendlyError "BeyondZenith Charger Overlay — Missing Assets" $msg
    exit 2
}

# Read configured mode
function Get-SavedMode {
    if (Test-Path -LiteralPath $ConfigPath) {
        try {
            $cfg = Get-Content -LiteralPath $ConfigPath -Raw | ConvertFrom-Json
            if ($cfg.MODE) {
                $m = ([string]$cfg.MODE).Trim().ToLowerInvariant()
                if ($m -eq "goku" -or $m -eq "naruto") { return $m }
            }
        } catch { }
    }
    return "goku"
}

function Save-Mode([string]$Mode) {
    try {
        @{ MODE = $Mode } | ConvertTo-Json | Set-Content -LiteralPath $ConfigPath -Encoding UTF8
    } catch { }
}

$InitialMode = if ($CliMode -and ($CliMode -in @("goku", "naruto"))) { $CliMode } else { Get-SavedMode }

# Single-instance IPC (skip for --test and --smoke-test)
$mutex = $null
$showEvent = $null
if (-not $TestMode -and -not $SmokeTest) {
    $createdNew = $false
    $mutex = New-Object System.Threading.Mutex($true, "Local\BeyondZenithChargerOverlayMutex", [ref]$createdNew)
    $showEvent = New-Object System.Threading.EventWaitHandle($false, [System.Threading.EventResetMode]::AutoReset, "Local\BeyondZenithChargerOverlayShowUI")
    if (-not $createdNew) {
        if (-not $SilentStart) {
            [void]$showEvent.Set()
        }
        $showEvent.Dispose()
        $mutex.Dispose()
        exit 0
    }
}

# Compile strict C# 5 native Win32 transparent overlay + waveOut audio-clock engine
Add-Type -ReferencedAssemblies @("System.Windows.Forms", "System.Drawing") -TypeDefinition @"
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.IO.Compression;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;
using System.Threading.Tasks;
using System.Windows.Forms;
using Microsoft.Win32;

public static class Win32Native
{
    public const int WS_EX_LAYERED     = 0x00080000;
    public const int WS_EX_TRANSPARENT = 0x00000020;
    public const int WS_EX_NOACTIVATE  = 0x08000000;
    public const int WS_EX_TOOLWINDOW  = 0x00000080;
    public const int WS_EX_TOPMOST     = 0x00000008;

    public const int WM_MOUSEACTIVATE  = 0x0021;
    public const int WM_NCHITTEST      = 0x0084;
    public const int MA_NOACTIVATE     = 3;
    public const int HTTRANSPARENT     = -1;

    public const int SW_HIDE           = 0;

    public static readonly IntPtr HWND_TOPMOST = new IntPtr(-1);
    public const uint SWP_NOACTIVATE   = 0x0010;
    public const uint SWP_SHOWWINDOW   = 0x0040;

    public const byte AC_SRC_OVER      = 0x00;
    public const byte AC_SRC_ALPHA     = 0x01;
    public const int ULW_ALPHA         = 0x02;

    [StructLayout(LayoutKind.Sequential)]
    public struct POINT { public int X; public int Y; public POINT(int x, int y) { X = x; Y = y; } }

    [StructLayout(LayoutKind.Sequential)]
    public struct SIZE { public int CX; public int CY; public SIZE(int cx, int cy) { CX = cx; CY = cy; } }

    [StructLayout(LayoutKind.Sequential, Pack = 1)]
    public struct BLENDFUNCTION
    {
        public byte BlendOp;
        public byte BlendFlags;
        public byte SourceConstantAlpha;
        public byte AlphaFormat;
    }

    [StructLayout(LayoutKind.Sequential)]
    public struct BITMAPINFOHEADER
    {
        public uint biSize;
        public int biWidth;
        public int biHeight;
        public ushort biPlanes;
        public ushort biBitCount;
        public uint biCompression;
        public uint biSizeImage;
        public int biXPelsPerMeter;
        public int biYPelsPerMeter;
        public uint biClrUsed;
        public uint biClrImportant;
    }

    [StructLayout(LayoutKind.Sequential)]
    public struct BITMAPINFO
    {
        public BITMAPINFOHEADER bmiHeader;
        public uint bmiColors;
    }

    [StructLayout(LayoutKind.Sequential)]
    public struct WAVEFORMATEX
    {
        public ushort wFormatTag;
        public ushort nChannels;
        public uint nSamplesPerSec;
        public uint nAvgBytesPerSec;
        public ushort nBlockAlign;
        public ushort wBitsPerSample;
        public ushort cbSize;
    }

    [StructLayout(LayoutKind.Sequential)]
    public struct WAVEHDR
    {
        public IntPtr lpData;
        public uint dwBufferLength;
        public uint dwBytesRecorded;
        public IntPtr dwUser;
        public uint dwFlags;
        public uint dwLoops;
        public IntPtr lpNext;
        public IntPtr reserved;
    }

    [StructLayout(LayoutKind.Sequential)]
    public struct MMTIME
    {
        public uint wType;
        public uint u;
        public uint pad1;
        public uint pad2;
    }

    public const uint WAVE_MAPPER = 0xFFFFFFFF;
    public const uint TIME_BYTES  = 4;
    public const uint WHDR_DONE   = 0x00000001;

    [DllImport("user32.dll")]
    public static extern bool SetProcessDpiAwarenessContext(IntPtr value);

    [DllImport("user32.dll", SetLastError = true)]
    public static extern bool UpdateLayeredWindow(
        IntPtr hwnd, IntPtr hdcDst, ref POINT pptDst, ref SIZE psize,
        IntPtr hdcSrc, ref POINT pptSrc, int crKey, ref BLENDFUNCTION pblend, int dwFlags);

    [DllImport("user32.dll")]
    public static extern bool ShowWindow(IntPtr hWnd, int nCmdShow);

    [DllImport("user32.dll", SetLastError = true)]
    public static extern bool SetWindowPos(
        IntPtr hWnd, IntPtr hWndInsertAfter, int X, int Y, int cx, int cy, uint uFlags);

    [DllImport("user32.dll", SetLastError = true)]
    public static extern IntPtr GetDC(IntPtr hWnd);

    [DllImport("user32.dll")]
    public static extern int ReleaseDC(IntPtr hWnd, IntPtr hDC);

    [DllImport("gdi32.dll", SetLastError = true)]
    public static extern IntPtr CreateCompatibleDC(IntPtr hDC);

    [DllImport("gdi32.dll")]
    public static extern bool DeleteDC(IntPtr hdc);

    [DllImport("gdi32.dll")]
    public static extern IntPtr SelectObject(IntPtr hDC, IntPtr hObject);

    [DllImport("gdi32.dll")]
    public static extern bool DeleteObject(IntPtr hObject);

    [DllImport("gdi32.dll")]
    public static extern int SetStretchBltMode(IntPtr hdc, int mode);

    [DllImport("gdi32.dll")]
    public static extern bool StretchBlt(
        IntPtr hdcDest, int xDest, int yDest, int wDest, int hDest,
        IntPtr hdcSrc, int xSrc, int ySrc, int wSrc, int hSrc, int rop);

    [DllImport("gdi32.dll", SetLastError = true)]
    public static extern IntPtr CreateDIBSection(
        IntPtr hdc, ref BITMAPINFO pbmi, uint iUsage, out IntPtr ppvBits, IntPtr hSection, uint dwOffset);

    [DllImport("winmm.dll")]
    public static extern uint timeBeginPeriod(uint uMilliseconds);

    [DllImport("winmm.dll")]
    public static extern uint timeEndPeriod(uint uMilliseconds);

    [DllImport("winmm.dll")]
    public static extern int waveOutOpen(out IntPtr phwo, uint uDeviceID, ref WAVEFORMATEX pwfx, IntPtr dwCallback, IntPtr dwInstance, uint fdwOpen);

    [DllImport("winmm.dll")]
    public static extern int waveOutPrepareHeader(IntPtr hwo, IntPtr pwh, uint cbwh);

    [DllImport("winmm.dll")]
    public static extern int waveOutWrite(IntPtr hwo, IntPtr pwh, uint cbwh);

    [DllImport("winmm.dll")]
    public static extern int waveOutUnprepareHeader(IntPtr hwo, IntPtr pwh, uint cbwh);

    [DllImport("winmm.dll")]
    public static extern int waveOutGetPosition(IntPtr hwo, ref MMTIME pmmt, uint cbmmt);

    [DllImport("winmm.dll")]
    public static extern int waveOutReset(IntPtr hwo);

    [DllImport("winmm.dll")]
    public static extern int waveOutClose(IntPtr hwo);

    [DllImport("dwmapi.dll")]
    public static extern int DwmSetWindowAttribute(IntPtr hwnd, int dwAttribute, ref int pvAttribute, int cbAttribute);
}

public sealed class WarmWaveAudioPlayer : IDisposable
{
    private sealed class PcmClip
    {
        public Win32Native.WAVEFORMATEX Format;
        public IntPtr Ptr;
        public int LengthBytes;
        public double DurationSeconds;
    }

    [ComImport, Guid("BCDE0395-E52F-467C-8E3D-C4579291692E")]
    private class MMDeviceEnumerator { }

    [ComImport, Guid("A95664D2-9614-4F35-A746-DE8DB63617E6"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    private interface IMMDeviceEnumerator
    {
        int EnumAudioEndpoints(int dataFlow, int dwStateMask, out IntPtr ppDevices);
        int GetDefaultAudioEndpoint(int dataFlow, int role, out IMMDevice ppEndpoint);
    }

    [ComImport, Guid("D666063F-1587-4E43-81F1-B948E807363F"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    private interface IMMDevice
    {
        int Activate(ref Guid iid, int dwClsCtx, IntPtr pActivationParams, [MarshalAs(UnmanagedType.IUnknown)] out object ppInterface);
        int OpenPropertyStore(int stgmAccess, out IntPtr ppProperties);
        int GetId([MarshalAs(UnmanagedType.LPWStr)] out string ppstrId);
    }

    private readonly Dictionary<string, PcmClip> _clips = new Dictionary<string, PcmClip>(StringComparer.OrdinalIgnoreCase);
    private readonly IntPtr _hdrPtr;
    private readonly uint _hdrSize;
    private readonly object _syncLock = new object();
    private Win32Native.WAVEFORMATEX _openFormat;
    private PcmClip _activeClip;
    private IntPtr _hwo;
    private string _openedEndpointId;
    private bool _hdrPrepared;
    private uint _baselineBytes;
    private bool _disposed;

    public WarmWaveAudioPlayer()
    {
        _hdrSize = (uint)Marshal.SizeOf(typeof(Win32Native.WAVEHDR));
        _hdrPtr = Marshal.AllocHGlobal((int)_hdrSize);
    }

    public void LoadClip(string key, string wavPath)
    {
        byte[] bytes = File.ReadAllBytes(wavPath);
        int pos = 12;
        int dataOffset = -1;
        int dataSize = 0;
        bool hasFmt = false;
        Win32Native.WAVEFORMATEX fmt = new Win32Native.WAVEFORMATEX();

        while (pos + 8 <= bytes.Length)
        {
            string id = Encoding.ASCII.GetString(bytes, pos, 4);
            int sz = BitConverter.ToInt32(bytes, pos + 4);
            if (id == "fmt " && sz >= 16)
            {
                fmt = new Win32Native.WAVEFORMATEX
                {
                    wFormatTag = BitConverter.ToUInt16(bytes, pos + 8),
                    nChannels = BitConverter.ToUInt16(bytes, pos + 10),
                    nSamplesPerSec = BitConverter.ToUInt32(bytes, pos + 12),
                    nAvgBytesPerSec = BitConverter.ToUInt32(bytes, pos + 16),
                    nBlockAlign = BitConverter.ToUInt16(bytes, pos + 20),
                    wBitsPerSample = BitConverter.ToUInt16(bytes, pos + 22),
                    cbSize = 0
                };
                hasFmt = true;
            }
            else if (id == "data")
            {
                dataOffset = pos + 8;
                dataSize = Math.Min(sz, bytes.Length - dataOffset);
            }
            pos += 8 + sz + (sz % 2);
        }

        if (!hasFmt || dataOffset < 0 || dataSize <= 0 || fmt.wFormatTag != 1)
            throw new InvalidDataException("Unsupported PCM WAV format: " + wavPath);

        IntPtr ptr = Marshal.AllocHGlobal(dataSize);
        Marshal.Copy(bytes, dataOffset, ptr, dataSize);

        var clip = new PcmClip
        {
            Format = fmt,
            Ptr = ptr,
            LengthBytes = dataSize,
            DurationSeconds = (double)dataSize / fmt.nAvgBytesPerSec
        };
        lock (_syncLock)
        {
            _clips[key] = clip;
            if (_activeClip == null) _activeClip = clip;
        }
    }

    public string CurrentEndpointId
    {
        get { return _openedEndpointId != null ? _openedEndpointId : string.Empty; }
    }

    public double ActiveDurationSeconds
    {
        get { return _activeClip != null ? _activeClip.DurationSeconds : 0.0; }
    }

    public static string GetDefaultAudioEndpointId()
    {
        try
        {
            var enumerator = (IMMDeviceEnumerator)new MMDeviceEnumerator();
            try
            {
                IMMDevice dev;
                int hr = enumerator.GetDefaultAudioEndpoint(0, 1, out dev);
                if (hr == 0 && dev != null)
                {
                    try
                    {
                        string id;
                        if (dev.GetId(out id) == 0 && !string.IsNullOrEmpty(id))
                            return id;
                    }
                    finally
                    {
                        Marshal.ReleaseComObject(dev);
                    }
                }
            }
            finally
            {
                Marshal.ReleaseComObject(enumerator);
            }
        }
        catch { }
        return "default";
    }

    private static bool FormatsMatch(Win32Native.WAVEFORMATEX a, Win32Native.WAVEFORMATEX b)
    {
        return a.nSamplesPerSec == b.nSamplesPerSec && a.nChannels == b.nChannels && a.wBitsPerSample == b.wBitsPerSample;
    }

    public bool EnsureWarm(string preferredClipKey)
    {
        lock (_syncLock)
        {
            PcmClip targetClip = _activeClip;
            if (!string.IsNullOrEmpty(preferredClipKey) && _clips.ContainsKey(preferredClipKey))
            {
                targetClip = _clips[preferredClipKey];
            }
            if (targetClip == null) return false;

            string currentId = GetDefaultAudioEndpointId();
            if (_hwo != IntPtr.Zero && string.Equals(_openedEndpointId, currentId, StringComparison.Ordinal) && FormatsMatch(_openFormat, targetClip.Format))
            {
                return false;
            }

            CloseWaveOut();
            Win32Native.WAVEFORMATEX fmt = targetClip.Format;
            int rc = Win32Native.waveOutOpen(out _hwo, Win32Native.WAVE_MAPPER, ref fmt, IntPtr.Zero, IntPtr.Zero, 0);
            if (rc != 0)
            {
                _hwo = IntPtr.Zero;
                _openedEndpointId = null;
                return false;
            }
            _openFormat = fmt;
            _openedEndpointId = currentId;
            return true;
        }
    }

    private void WriteHeaderStruct(PcmClip clip)
    {
        var hdr = new Win32Native.WAVEHDR
        {
            lpData = clip.Ptr,
            dwBufferLength = (uint)clip.LengthBytes,
            dwFlags = 0,
            dwLoops = 0
        };
        Marshal.StructureToPtr(hdr, _hdrPtr, false);
    }

    public double StartAndWaitForHardwareStart(string clipKey, int maxWaitMs)
    {
        PcmClip clip;
        lock (_syncLock)
        {
            if (!_clips.TryGetValue(clipKey, out clip))
                throw new KeyNotFoundException("Audio clip not loaded: " + clipKey);
            _activeClip = clip;
        }

        EnsureWarm(clipKey);
        if (_hwo == IntPtr.Zero) return 0.0;

        EndPlayback();
        WriteHeaderStruct(clip);

        int prepRc = Win32Native.waveOutPrepareHeader(_hwo, _hdrPtr, _hdrSize);
        if (prepRc != 0)
        {
            CloseWaveOut();
            EnsureWarm(clipKey);
            if (_hwo == IntPtr.Zero) return 0.0;
            WriteHeaderStruct(clip);
            prepRc = Win32Native.waveOutPrepareHeader(_hwo, _hdrPtr, _hdrSize);
            if (prepRc != 0) return 0.0;
        }
        _hdrPrepared = true;

        _baselineBytes = GetRawPositionBytes();
        int writeRc = Win32Native.waveOutWrite(_hwo, _hdrPtr, _hdrSize);
        if (writeRc != 0)
        {
            EndPlayback();
            CloseWaveOut();
            EnsureWarm(clipKey);
            if (_hwo == IntPtr.Zero) return 0.0;
            WriteHeaderStruct(clip);
            Win32Native.waveOutPrepareHeader(_hwo, _hdrPtr, _hdrSize);
            _hdrPrepared = true;
            _baselineBytes = GetRawPositionBytes();
            Win32Native.waveOutWrite(_hwo, _hdrPtr, _hdrSize);
        }

        Stopwatch sw = Stopwatch.StartNew();
        while (sw.ElapsedMilliseconds < maxWaitMs)
        {
            if (GetPlayedBytes() > 0) break;
            Thread.Sleep(1);
        }
        return sw.Elapsed.TotalMilliseconds;
    }

    public uint GetPlayedBytes()
    {
        if (_hwo == IntPtr.Zero) return 0;
        uint cur = GetRawPositionBytes();
        return cur >= _baselineBytes ? (cur - _baselineBytes) : cur;
    }

    public bool IsFinished(uint playedBytes)
    {
        if (_hwo == IntPtr.Zero || _activeClip == null) return true;
        var hdr = (Win32Native.WAVEHDR)Marshal.PtrToStructure(_hdrPtr, typeof(Win32Native.WAVEHDR));
        return ((hdr.dwFlags & Win32Native.WHDR_DONE) != 0) || playedBytes >= (uint)_activeClip.LengthBytes;
    }

    public double GetPlayedSeconds(uint playedBytes)
    {
        if (_activeClip == null) return 0.0;
        return (double)playedBytes / _activeClip.Format.nAvgBytesPerSec;
    }

    private uint GetRawPositionBytes()
    {
        if (_hwo == IntPtr.Zero) return 0;
        var mm = new Win32Native.MMTIME { wType = Win32Native.TIME_BYTES };
        int rc = Win32Native.waveOutGetPosition(_hwo, ref mm, (uint)Marshal.SizeOf(typeof(Win32Native.MMTIME)));
        return rc == 0 ? mm.u : 0;
    }

    public void EndPlayback()
    {
        if (_hwo == IntPtr.Zero) return;
        Win32Native.waveOutReset(_hwo);
        if (_hdrPrepared)
        {
            Win32Native.waveOutUnprepareHeader(_hwo, _hdrPtr, _hdrSize);
            _hdrPrepared = false;
        }
        _baselineBytes = 0;
    }

    private void CloseWaveOut()
    {
        EndPlayback();
        if (_hwo != IntPtr.Zero)
        {
            Win32Native.waveOutClose(_hwo);
            _hwo = IntPtr.Zero;
            _openedEndpointId = null;
        }
    }

    public void Dispose()
    {
        if (_disposed) return;
        _disposed = true;
        CloseWaveOut();
        if (_hdrPtr != IntPtr.Zero) Marshal.FreeHGlobal(_hdrPtr);
        foreach (var clip in _clips.Values)
        {
            if (clip.Ptr != IntPtr.Zero) Marshal.FreeHGlobal(clip.Ptr);
        }
        _clips.Clear();
    }
}

public sealed class TransparentOverlayForm : Form
{
    public TransparentOverlayForm()
    {
        FormBorderStyle = FormBorderStyle.None;
        ShowInTaskbar = false;
        StartPosition = FormStartPosition.Manual;
        TopMost = true;
        Size = new Size(1, 1);
        Location = new Point(-32000, -32000);
    }

    protected override bool ShowWithoutActivation { get { return true; } }

    protected override CreateParams CreateParams
    {
        get
        {
            CreateParams cp = base.CreateParams;
            cp.ExStyle |= Win32Native.WS_EX_LAYERED
                        | Win32Native.WS_EX_TRANSPARENT
                        | Win32Native.WS_EX_NOACTIVATE
                        | Win32Native.WS_EX_TOOLWINDOW
                        | Win32Native.WS_EX_TOPMOST;
            return cp;
        }
    }

    protected override void WndProc(ref Message m)
    {
        if (m.Msg == Win32Native.WM_NCHITTEST)
        {
            m.Result = new IntPtr(Win32Native.HTTRANSPARENT);
            return;
        }
        if (m.Msg == Win32Native.WM_MOUSEACTIVATE)
        {
            m.Result = new IntPtr(Win32Native.MA_NOACTIVATE);
            return;
        }
        base.WndProc(ref m);
    }
}

public sealed class ChargerOverlayEngine : IDisposable
{
    private sealed class AnimationAsset
    {
        public string Name;
        public int AssetW;
        public int AssetH;
        public int FrameCount;
        public double Fps;
        public byte[][] CompressedFrames;
        public byte[] Frame0AssetBytes;
        public byte[] Frame0SurfaceBytes;
    }

    private const double CooldownSeconds = 3.0;
    private const int RingSlots = 4;

    private readonly string _configPath;
    private readonly string _logPath;
    private readonly string _gokuWav;
    private readonly string _gokuFrames;
    private readonly string _narutoWav;
    private readonly string _narutoFrames;

    private readonly WarmWaveAudioPlayer _audioPlayer = new WarmWaveAudioPlayer();
    private readonly Dictionary<string, AnimationAsset> _assets = new Dictionary<string, AnimationAsset>(StringComparer.OrdinalIgnoreCase);
    private AnimationAsset _activeAsset;

    private readonly byte[][] _ringBuffers = new byte[RingSlots][];
    private readonly int[] _ringFrameIndex = new int[RingSlots];
    private readonly object _ringLock = new object();
    private CancellationTokenSource _decodeCts;
    private Task _decodeTask;

    private TransparentOverlayForm _overlayForm;
    private IntPtr _screenDc;
    private IntPtr _memDc;
    private IntPtr _hBitmap;
    private IntPtr _oldBitmap;
    private IntPtr _bitsPtr;
    private IntPtr _stretchSrcDc;
    private IntPtr _stretchSrcBmp;
    private IntPtr _stretchSrcOldBmp;
    private IntPtr _stretchSrcBits;
    private int _stretchSrcW;
    private int _stretchSrcH;
    private int _surfaceW;
    private int _surfaceH;
    private int _dstX;
    private int _dstY;
    private byte[] _scratchSurface;
    private byte[] _scratchAsset;

    private readonly Stopwatch _postAudioStopwatch = new Stopwatch();
    private bool _audioFinishedLatched;
    private double _audioEndSeconds;
    private double _lastElapsedSeconds;
    private PowerLineStatus _lastPowerStatus;
    private long _lastTriggerTicks;
    private bool _hasTriggeredOnce;
    private int _lastDrawnFrame = -1;
    private bool _disposed;

    private volatile bool _isLoaded;
    private volatile bool _isPlaying;
    private volatile bool _isPaused;
    private volatile int _loadPercent;
    private volatile string _loadMessage = "Initializing...";
    private volatile string _loadError = "";
    private string _activeMode;

    public bool IsLoaded { get { return _isLoaded; } }
    public bool IsPlaying { get { return _isPlaying; } }
    public bool IsPaused
    {
        get { return _isPaused; }
        set { _isPaused = value; }
    }
    public int LoadPercent { get { return _loadPercent; } }
    public string LoadMessage { get { return _loadMessage; } }
    public string LoadError { get { return _loadError; } }
    public string ActiveMode { get { return _activeMode; } }
    public string AudioEndpointId { get { return _audioPlayer.CurrentEndpointId; } }
    public bool IsOnAcPower { get { return SystemInformation.PowerStatus.PowerLineStatus == PowerLineStatus.Online; } }
    public int BatteryPercent { get { return (int)Math.Round(SystemInformation.PowerStatus.BatteryLifePercent * 100.0); } }

    public string PowerSummary
    {
        get
        {
            PowerStatus ps = SystemInformation.PowerStatus;
            int pct = (int)Math.Round(ps.BatteryLifePercent * 100.0);
            if (ps.PowerLineStatus == PowerLineStatus.Online)
            {
                if (pct >= 0 && pct <= 100)
                    return string.Format("AC Connected · {0}%", pct);
                return "AC Connected";
            }
            if (pct >= 0 && pct <= 100)
                return string.Format("On Battery · {0}%", pct);
            return "On Battery";
        }
    }

    public static void EnableDpiAwareness()
    {
        try { Win32Native.SetProcessDpiAwarenessContext(new IntPtr(-4)); } catch { }
    }

    public ChargerOverlayEngine(
        string defaultMode,
        string configPath,
        string logPath,
        string gokuWav,
        string gokuFrames,
        string narutoWav,
        string narutoFrames)
    {
        _activeMode = NormalizeMode(defaultMode);
        _configPath = configPath;
        _logPath = logPath;
        _gokuWav = gokuWav;
        _gokuFrames = gokuFrames;
        _narutoWav = narutoWav;
        _narutoFrames = narutoFrames;
        _lastPowerStatus = SystemInformation.PowerStatus.PowerLineStatus;

        for (int i = 0; i < RingSlots; i++) _ringFrameIndex[i] = -1;
    }

    public static string NormalizeMode(string mode)
    {
        if (string.Equals(mode, "naruto", StringComparison.OrdinalIgnoreCase)) return "naruto";
        return "goku";
    }

    public void SetActiveMode(string mode)
    {
        string normalized = NormalizeMode(mode);
        _activeMode = normalized;
        if (_isLoaded && _assets.ContainsKey(normalized))
        {
            _activeAsset = _assets[normalized];
            if (!_isPlaying) _audioPlayer.EnsureWarm(normalized);
        }
    }

    public string VerifyAssetHeaders()
    {
        string[] paths = new string[] { _gokuFrames, _narutoFrames };
        StringBuilder sb = new StringBuilder();
        foreach (string p in paths)
        {
            using (var fs = File.OpenRead(p))
            using (var br = new BinaryReader(fs))
            {
                string magic = new string(br.ReadChars(4));
                if (magic != "RSGF")
                    throw new InvalidDataException("Invalid frame pack header in " + p);
                int w = br.ReadInt32();
                int h = br.ReadInt32();
                int count = br.ReadInt32();
                double fps = br.ReadDouble();
                if (sb.Length > 0) sb.Append(" | ");
                sb.AppendFormat("{0}: {1}x{2}, {3}f @ {4:F1}fps", Path.GetFileName(p), w, h, count, fps);
            }
        }
        return sb.ToString();
    }

    public void StartAsyncLoad()
    {
        Task.Run(() =>
        {
            try
            {
                LoadAssets();
            }
            catch (Exception ex)
            {
                _loadError = ex.Message;
                _loadMessage = "Failed to load assets";
                WriteLog("Asset load error: " + ex.Message);
            }
        });
    }

    public void LoadAssets()
    {
        _loadPercent = 10;
        _loadMessage = "Preloading Goku audio...";
        _audioPlayer.LoadClip("goku", _gokuWav);

        _loadPercent = 22;
        _loadMessage = "Preloading Naruto audio...";
        _audioPlayer.LoadClip("naruto", _narutoWav);
        _audioPlayer.EnsureWarm(_activeMode);

        _loadPercent = 38;
        _loadMessage = "Loading Goku Blue HD frames...";
        var gokuAsset = LoadAnimationAsset("goku", _gokuFrames);

        _loadPercent = 72;
        _loadMessage = "Loading Naruto Rasengan HD frames...";
        var narutoAsset = LoadAnimationAsset("naruto", _narutoFrames);

        _assets["goku"] = gokuAsset;
        _assets["naruto"] = narutoAsset;
        _activeAsset = _assets[_activeMode];

        _loadPercent = 100;
        _loadMessage = "Ready";
        _isLoaded = true;
        WriteLog(string.Format("Assets loaded. Mode={0}, Endpoint={1}, Power={2}",
            _activeMode, _audioPlayer.CurrentEndpointId, PowerSummary));
    }

    public void InitializeWindow()
    {
        if (_overlayForm != null) return;
        _overlayForm = new TransparentOverlayForm();
        IntPtr forceHandle = _overlayForm.Handle;
        try
        {
            int disableTransitions = 1;
            Win32Native.DwmSetWindowAttribute(forceHandle, 3, ref disableTransitions, 4);
        }
        catch { }

        EnsureSurfaceAndPrescaleFrame0();
        Array.Clear(_scratchSurface, 0, _scratchSurface.Length);
        BlitSurfaceBytes(_scratchSurface, 0);
        Win32Native.ShowWindow(_overlayForm.Handle, Win32Native.SW_HIDE);
    }

    private AnimationAsset LoadAnimationAsset(string name, string framesPath)
    {
        using (var fs = File.OpenRead(framesPath))
        using (var br = new BinaryReader(fs))
        {
            string magic = new string(br.ReadChars(4));
            if (magic != "RSGF")
                throw new InvalidDataException("Invalid frame pack magic in " + framesPath);

            var asset = new AnimationAsset
            {
                Name = name,
                AssetW = br.ReadInt32(),
                AssetH = br.ReadInt32(),
                FrameCount = br.ReadInt32(),
                Fps = br.ReadDouble()
            };
            asset.CompressedFrames = new byte[asset.FrameCount][];
            for (int i = 0; i < asset.FrameCount; i++)
            {
                int len = br.ReadInt32();
                asset.CompressedFrames[i] = br.ReadBytes(len);
            }
            asset.Frame0AssetBytes = new byte[asset.AssetW * asset.AssetH * 4];
            DecompressFrame(asset, 0, asset.Frame0AssetBytes);
            return asset;
        }
    }

    private static void DecompressFrame(AnimationAsset asset, int idx, byte[] target)
    {
        using (var ms = new MemoryStream(asset.CompressedFrames[idx], false))
        using (var ds = new DeflateStream(ms, CompressionMode.Decompress))
        {
            int offset = 0;
            while (offset < target.Length)
            {
                int read = ds.Read(target, offset, target.Length - offset);
                if (read <= 0) break;
                offset += read;
            }
        }
    }

    private void EnsureSurfaceAndPrescaleFrame0()
    {
        Rectangle bounds = Screen.PrimaryScreen.Bounds;
        int targetW = bounds.Width;
        int targetH = bounds.Height;
        _dstX = bounds.X;
        _dstY = bounds.Y;

        bool geometryChanged = (_surfaceW != targetW || _surfaceH != targetH || _hBitmap == IntPtr.Zero);
        if (geometryChanged)
        {
            ReleaseSurface();
            _surfaceW = targetW;
            _surfaceH = targetH;

            _screenDc = Win32Native.GetDC(IntPtr.Zero);
            _memDc = Win32Native.CreateCompatibleDC(_screenDc);

            var bmi = new Win32Native.BITMAPINFO();
            bmi.bmiHeader.biSize = (uint)Marshal.SizeOf(typeof(Win32Native.BITMAPINFOHEADER));
            bmi.bmiHeader.biWidth = _surfaceW;
            bmi.bmiHeader.biHeight = -_surfaceH;
            bmi.bmiHeader.biPlanes = 1;
            bmi.bmiHeader.biBitCount = 32;
            bmi.bmiHeader.biCompression = 0;

            _hBitmap = Win32Native.CreateDIBSection(_screenDc, ref bmi, 0, out _bitsPtr, IntPtr.Zero, 0);
            _oldBitmap = Win32Native.SelectObject(_memDc, _hBitmap);

            int surfaceBytes = _surfaceW * _surfaceH * 4;
            _scratchSurface = new byte[surfaceBytes];
            for (int i = 0; i < RingSlots; i++)
            {
                _ringBuffers[i] = new byte[surfaceBytes];
                _ringFrameIndex[i] = -1;
            }
        }

        int maxAssetBytes = 0;
        foreach (var asset in _assets.Values)
        {
            int b = asset.AssetW * asset.AssetH * 4;
            if (b > maxAssetBytes) maxAssetBytes = b;
            if (geometryChanged || asset.Frame0SurfaceBytes == null || asset.Frame0SurfaceBytes.Length != (_surfaceW * _surfaceH * 4))
            {
                asset.Frame0SurfaceBytes = new byte[_surfaceW * _surfaceH * 4];
                ScaleAssetToSurface(asset, asset.Frame0AssetBytes, asset.Frame0SurfaceBytes);
            }
        }
        if (_scratchAsset == null || _scratchAsset.Length != maxAssetBytes)
        {
            _scratchAsset = new byte[maxAssetBytes];
        }
    }

    private void ScaleAssetToSurface(AnimationAsset asset, byte[] srcAsset, byte[] dstSurface)
    {
        int aw = asset.AssetW;
        int ah = asset.AssetH;

        if (_surfaceW == aw && _surfaceH == ah)
        {
            Buffer.BlockCopy(srcAsset, 0, dstSurface, 0, srcAsset.Length);
            return;
        }

        if (_surfaceW * 2 == aw * 3 && _surfaceH * 2 == ah * 3)
        {
            int srcStride = aw * 4;
            int dstStride = _surfaceW * 4;
            int blocksY = ah / 2;
            int blocksX = aw / 2;

            Parallel.For(0, blocksY, by =>
            {
                int sy0 = by * 2;
                int row0 = sy0 * srcStride;
                int row1 = (sy0 + 1) * srcStride;
                int dy0 = by * 3;
                int dOff0 = dy0 * dstStride;
                int dOff1 = (dy0 + 1) * dstStride;
                int dOff2 = (dy0 + 2) * dstStride;

                for (int bx = 0; bx < blocksX; bx++)
                {
                    int s00 = row0 + bx * 8;
                    int s01 = s00 + 4;
                    int s10 = row1 + bx * 8;
                    int s11 = s10 + 4;
                    int d = bx * 12;

                    for (int c = 0; c < 4; c++)
                    {
                        int a = srcAsset[s00 + c];
                        int b = srcAsset[s01 + c];
                        int e = srcAsset[s10 + c];
                        int f = srcAsset[s11 + c];

                        dstSurface[dOff0 + d + c]     = (byte)a;
                        dstSurface[dOff0 + d + 4 + c] = (byte)((a + b) >> 1);
                        dstSurface[dOff0 + d + 8 + c] = (byte)b;

                        int m0 = (a + e) >> 1;
                        int m1 = (b + f) >> 1;
                        dstSurface[dOff1 + d + c]     = (byte)m0;
                        dstSurface[dOff1 + d + 4 + c] = (byte)((m0 + m1) >> 1);
                        dstSurface[dOff1 + d + 8 + c] = (byte)m1;

                        dstSurface[dOff2 + d + c]     = (byte)e;
                        dstSurface[dOff2 + d + 4 + c] = (byte)((e + f) >> 1);
                        dstSurface[dOff2 + d + 8 + c] = (byte)f;
                    }
                }
            });
            return;
        }

        lock (_ringLock)
        {
            if (_stretchSrcBmp == IntPtr.Zero || _stretchSrcW != aw || _stretchSrcH != ah)
            {
                if (_stretchSrcDc != IntPtr.Zero)
                {
                    if (_stretchSrcOldBmp != IntPtr.Zero) Win32Native.SelectObject(_stretchSrcDc, _stretchSrcOldBmp);
                    Win32Native.DeleteDC(_stretchSrcDc);
                }
                if (_stretchSrcBmp != IntPtr.Zero) Win32Native.DeleteObject(_stretchSrcBmp);

                _stretchSrcW = aw;
                _stretchSrcH = ah;
                _stretchSrcDc = Win32Native.CreateCompatibleDC(_screenDc);
                var bmi = new Win32Native.BITMAPINFO();
                bmi.bmiHeader.biSize = (uint)Marshal.SizeOf(typeof(Win32Native.BITMAPINFOHEADER));
                bmi.bmiHeader.biWidth = aw;
                bmi.bmiHeader.biHeight = -ah;
                bmi.bmiHeader.biPlanes = 1;
                bmi.bmiHeader.biBitCount = 32;
                bmi.bmiHeader.biCompression = 0;
                _stretchSrcBmp = Win32Native.CreateDIBSection(_screenDc, ref bmi, 0, out _stretchSrcBits, IntPtr.Zero, 0);
                _stretchSrcOldBmp = Win32Native.SelectObject(_stretchSrcDc, _stretchSrcBmp);
            }
            Marshal.Copy(srcAsset, 0, _stretchSrcBits, srcAsset.Length);
            Win32Native.SetStretchBltMode(_memDc, 3);
            Win32Native.StretchBlt(_memDc, 0, 0, _surfaceW, _surfaceH, _stretchSrcDc, 0, 0, aw, ah, 0x00CC0020);
            Marshal.Copy(_bitsPtr, dstSurface, 0, dstSurface.Length);
        }
    }

    private void BlitSurfaceBytes(byte[] surfaceBytes, byte constantAlpha)
    {
        if (_overlayForm == null || _overlayForm.IsDisposed) return;
        Marshal.Copy(surfaceBytes, 0, _bitsPtr, surfaceBytes.Length);

        var ptDst = new Win32Native.POINT(_dstX, _dstY);
        var size = new Win32Native.SIZE(_surfaceW, _surfaceH);
        var ptSrc = new Win32Native.POINT(0, 0);
        var blend = new Win32Native.BLENDFUNCTION
        {
            BlendOp = Win32Native.AC_SRC_OVER,
            BlendFlags = 0,
            SourceConstantAlpha = constantAlpha,
            AlphaFormat = Win32Native.AC_SRC_ALPHA
        };

        Win32Native.UpdateLayeredWindow(
            _overlayForm.Handle, _screenDc, ref ptDst, ref size,
            _memDc, ref ptSrc, 0, ref blend, Win32Native.ULW_ALPHA);
    }

    private void StartBackgroundDecode(AnimationAsset asset)
    {
        StopBackgroundDecode();
        lock (_ringLock)
        {
            for (int i = 0; i < RingSlots; i++) _ringFrameIndex[i] = -1;
        }
        var cts = new CancellationTokenSource();
        _decodeCts = cts;
        CancellationToken token = cts.Token;

        _decodeTask = Task.Run(() =>
        {
            byte[] assetBuf = new byte[asset.AssetW * asset.AssetH * 4];
            byte[] scaledBuf = new byte[_surfaceW * _surfaceH * 4];
            for (int f = 1; f < asset.FrameCount && !token.IsCancellationRequested; f++)
            {
                if (f <= _lastDrawnFrame) continue;
                DecompressFrame(asset, f, assetBuf);
                if (token.IsCancellationRequested || f <= _lastDrawnFrame) continue;
                ScaleAssetToSurface(asset, assetBuf, scaledBuf);
                while (!token.IsCancellationRequested)
                {
                    if (f <= _lastDrawnFrame) break;
                    bool placed = false;
                    lock (_ringLock)
                    {
                        int slot = f % RingSlots;
                        if (_ringFrameIndex[slot] < _lastDrawnFrame || _ringFrameIndex[slot] == -1)
                        {
                            Buffer.BlockCopy(scaledBuf, 0, _ringBuffers[slot], 0, scaledBuf.Length);
                            _ringFrameIndex[slot] = f;
                            placed = true;
                        }
                    }
                    if (placed) break;
                    Thread.Sleep(2);
                }
            }
        }, token);
    }

    private void StopBackgroundDecode()
    {
        if (_decodeCts != null)
        {
            _decodeCts.Cancel();
            try { if (_decodeTask != null) _decodeTask.Wait(150); } catch { }
            _decodeCts.Dispose();
            _decodeCts = null;
            _decodeTask = null;
        }
    }

    public bool CheckAudioWarm()
    {
        if (!_isLoaded || _isPlaying) return false;
        if (_audioPlayer.EnsureWarm(_activeMode))
        {
            WriteLog("Audio endpoint changed; re-warmed device " + _audioPlayer.CurrentEndpointId);
            return true;
        }
        return false;
    }

    public bool HandlePowerModeChanged(PowerModes mode)
    {
        PowerLineStatus current = SystemInformation.PowerStatus.PowerLineStatus;
        bool triggered = false;

        if (mode == PowerModes.StatusChange)
        {
            if (current == PowerLineStatus.Online && _lastPowerStatus != PowerLineStatus.Online)
            {
                if (!_isPaused && _isLoaded)
                {
                    triggered = TriggerPlayback("PowerOnline", null);
                }
                else
                {
                    WriteLog("Charger connected, skipped because paused or still loading.");
                }
            }
            else if (current != _lastPowerStatus)
            {
                WriteLog("Power status changed (" + _lastPowerStatus + " -> " + current + ").");
            }
        }
        else if (mode == PowerModes.Resume)
        {
            if (_isLoaded) _audioPlayer.EnsureWarm(_activeMode);
            WriteLog("System resumed; warmed audio endpoint.");
        }

        _lastPowerStatus = current;
        return triggered;
    }

    public bool TriggerPlayback(string reason, string modeOverride)
    {
        if (!_isLoaded || _isPlaying) return false;

        bool isManual = string.Equals(reason, "Preview", StringComparison.OrdinalIgnoreCase)
                     || string.Equals(reason, "TestMode", StringComparison.OrdinalIgnoreCase);

        long nowTicks = Stopwatch.GetTimestamp();
        if (!isManual && _hasTriggeredOnce)
        {
            double elapsedSinceLast = (double)(nowTicks - _lastTriggerTicks) / Stopwatch.Frequency;
            if (elapsedSinceLast < CooldownSeconds)
            {
                WriteLog(string.Format("Trigger debounced ({0}): {1:F2}s < {2:F1}s.", reason, elapsedSinceLast, CooldownSeconds));
                return false;
            }
        }

        string mode = string.IsNullOrEmpty(modeOverride) ? _activeMode : NormalizeMode(modeOverride);
        if (!_assets.ContainsKey(mode)) return false;

        _activeAsset = _assets[mode];
        _hasTriggeredOnce = true;
        _lastTriggerTicks = nowTicks;
        _isPlaying = true;
        _lastDrawnFrame = 0;
        _audioFinishedLatched = false;
        _audioEndSeconds = 0.0;
        _lastElapsedSeconds = 0.0;
        _postAudioStopwatch.Reset();

        InitializeWindow();
        EnsureSurfaceAndPrescaleFrame0();
        BlitSurfaceBytes(_activeAsset.Frame0SurfaceBytes, 255);

        Win32Native.timeBeginPeriod(1);
        StartBackgroundDecode(_activeAsset);

        double gateWaitMs = _audioPlayer.StartAndWaitForHardwareStart(mode, 1800);

        Win32Native.SetWindowPos(
            _overlayForm.Handle, Win32Native.HWND_TOPMOST,
            _dstX, _dstY, _surfaceW, _surfaceH,
            Win32Native.SWP_NOACTIVATE | Win32Native.SWP_SHOWWINDOW);

        WriteLog(string.Format("Triggered {0} overlay ({1}, audioGateWait={2:F1}ms).", mode, reason, gateWaitMs));
        return true;
    }

    public bool TickFrame()
    {
        if (!_isPlaying || _activeAsset == null) return false;

        double elapsedSec;
        uint playedBytes = _audioPlayer.GetPlayedBytes();
        if (!_audioFinishedLatched && !_audioPlayer.IsFinished(playedBytes))
        {
            elapsedSec = _audioPlayer.GetPlayedSeconds(playedBytes);
        }
        else
        {
            if (!_audioFinishedLatched)
            {
                _audioFinishedLatched = true;
                _audioEndSeconds = Math.Max(_lastElapsedSeconds, _audioPlayer.ActiveDurationSeconds);
                _postAudioStopwatch.Restart();
            }
            elapsedSec = _audioEndSeconds + _postAudioStopwatch.Elapsed.TotalSeconds;
        }

        if (elapsedSec < _lastElapsedSeconds) elapsedSec = _lastElapsedSeconds;
        _lastElapsedSeconds = elapsedSec;

        int targetIdx = (int)(elapsedSec * _activeAsset.Fps);
        if (targetIdx >= _activeAsset.FrameCount)
        {
            FinishPlayback();
            return true;
        }

        if (targetIdx <= _lastDrawnFrame) return false;

        byte[] frameBytes = null;
        int slot = targetIdx % RingSlots;
        lock (_ringLock)
        {
            if (_ringFrameIndex[slot] == targetIdx)
            {
                Buffer.BlockCopy(_ringBuffers[slot], 0, _scratchSurface, 0, _scratchSurface.Length);
                frameBytes = _scratchSurface;
            }
        }

        if (frameBytes == null)
        {
            DecompressFrame(_activeAsset, targetIdx, _scratchAsset);
            ScaleAssetToSurface(_activeAsset, _scratchAsset, _scratchSurface);
            frameBytes = _scratchSurface;
        }

        BlitSurfaceBytes(frameBytes, 255);
        _lastDrawnFrame = targetIdx;
        return false;
    }

    private void FinishPlayback()
    {
        _postAudioStopwatch.Stop();
        Win32Native.timeEndPeriod(1);

        Array.Clear(_scratchSurface, 0, _scratchSurface.Length);
        BlitSurfaceBytes(_scratchSurface, 0);
        Win32Native.ShowWindow(_overlayForm.Handle, Win32Native.SW_HIDE);
        StopBackgroundDecode();
        _audioPlayer.EndPlayback();

        _lastDrawnFrame = -1;
        _isPlaying = false;
    }

    private void WriteLog(string message)
    {
        try
        {
            if (File.Exists(_logPath) && new FileInfo(_logPath).Length > 131072)
                File.WriteAllText(_logPath, string.Empty);
            File.AppendAllText(_logPath, DateTime.Now.ToString("yyyy-MM-dd HH:mm:ss ") + message + Environment.NewLine);
        }
        catch { }
    }

    private void ReleaseSurface()
    {
        if (_stretchSrcDc != IntPtr.Zero)
        {
            if (_stretchSrcOldBmp != IntPtr.Zero) Win32Native.SelectObject(_stretchSrcDc, _stretchSrcOldBmp);
            Win32Native.DeleteDC(_stretchSrcDc);
            _stretchSrcDc = IntPtr.Zero;
            _stretchSrcOldBmp = IntPtr.Zero;
        }
        if (_stretchSrcBmp != IntPtr.Zero)
        {
            Win32Native.DeleteObject(_stretchSrcBmp);
            _stretchSrcBmp = IntPtr.Zero;
            _stretchSrcBits = IntPtr.Zero;
        }
        if (_memDc != IntPtr.Zero)
        {
            if (_oldBitmap != IntPtr.Zero) Win32Native.SelectObject(_memDc, _oldBitmap);
            Win32Native.DeleteDC(_memDc);
            _memDc = IntPtr.Zero;
            _oldBitmap = IntPtr.Zero;
        }
        if (_hBitmap != IntPtr.Zero)
        {
            Win32Native.DeleteObject(_hBitmap);
            _hBitmap = IntPtr.Zero;
            _bitsPtr = IntPtr.Zero;
        }
        if (_screenDc != IntPtr.Zero)
        {
            Win32Native.ReleaseDC(IntPtr.Zero, _screenDc);
            _screenDc = IntPtr.Zero;
        }
    }

    public void Dispose()
    {
        if (_disposed) return;
        _disposed = true;
        if (_isPlaying)
        {
            try { Win32Native.timeEndPeriod(1); } catch { }
        }
        StopBackgroundDecode();
        ReleaseSurface();
        if (_overlayForm != null && !_overlayForm.IsDisposed) _overlayForm.Dispose();
        _audioPlayer.Dispose();
        WriteLog("Engine stopped.");
    }
}

public static class BeyondZenithIconFactory
{
    public static Icon CreateTrayIcon()
    {
        Bitmap bmp = new Bitmap(32, 32);
        using (Graphics g = Graphics.FromImage(bmp))
        {
            g.SmoothingMode = System.Drawing.Drawing2D.SmoothingMode.AntiAlias;
            g.Clear(Color.Transparent);

            using (var bgBrush = new System.Drawing.Drawing2D.LinearGradientBrush(
                new Point(0, 0), new Point(32, 32),
                Color.FromArgb(14, 18, 30), Color.FromArgb(24, 28, 48)))
            using (var path = CreateRoundedRect(new Rectangle(1, 1, 30, 30), 8))
            {
                g.FillPath(bgBrush, path);
                using (var borderPen = new Pen(Color.FromArgb(180, 56, 189, 248), 1.5f))
                {
                    g.DrawPath(borderPen, path);
                }
            }

            PointF[] bolt = new PointF[]
            {
                new PointF(18.5f, 4.5f),
                new PointF(9.5f, 17.5f),
                new PointF(15.5f, 17.5f),
                new PointF(13.5f, 27.5f),
                new PointF(22.5f, 14.0f),
                new PointF(16.5f, 14.0f)
            };
            using (var boltBrush = new System.Drawing.Drawing2D.LinearGradientBrush(
                new Point(9, 4), new Point(23, 28),
                Color.FromArgb(251, 191, 36), Color.FromArgb(56, 189, 248)))
            {
                g.FillPolygon(boltBrush, bolt);
            }
        }
        return Icon.FromHandle(bmp.GetHicon());
    }

    private static System.Drawing.Drawing2D.GraphicsPath CreateRoundedRect(Rectangle bounds, int radius)
    {
        int d = radius * 2;
        var path = new System.Drawing.Drawing2D.GraphicsPath();
        path.AddArc(bounds.X, bounds.Y, d, d, 180, 90);
        path.AddArc(bounds.Right - d, bounds.Y, d, d, 270, 90);
        path.AddArc(bounds.Right - d, bounds.Bottom - d, d, d, 0, 90);
        path.AddArc(bounds.X, bounds.Bottom - d, d, d, 90, 90);
        path.CloseFigure();
        return path;
    }
}
"@

[ChargerOverlayEngine]::EnableDpiAwareness()

# Modern dark-glass WPF Control Panel XAML (v1.1: Global Settings + Dark ToolTips)
[xml]$xaml = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="BeyondZenith Charger Overlay"
        Width="680" Height="648"
        WindowStyle="None"
        AllowsTransparency="True"
        Background="Transparent"
        ResizeMode="NoResize"
        WindowStartupLocation="CenterScreen"
        UseLayoutRounding="True"
        SnapsToDevicePixels="True">

    <Window.Resources>
        <!-- Styled Dark ToolTip -->
        <Style TargetType="ToolTip">
            <Setter Property="OverridesDefaultStyle" Value="True"/>
            <Setter Property="HasDropShadow" Value="True"/>
            <Setter Property="Placement" Value="Top"/>
            <Setter Property="VerticalOffset" Value="-6"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="ToolTip">
                        <Border Background="#151C2C"
                                BorderBrush="#33415C"
                                BorderThickness="1"
                                CornerRadius="10"
                                Padding="11,7"
                                MaxWidth="290"
                                Margin="6">
                            <Border.Effect>
                                <DropShadowEffect BlurRadius="14" ShadowDepth="3" Opacity="0.55" Color="#000000"/>
                            </Border.Effect>
                            <TextBlock Text="{TemplateBinding Content}"
                                       Foreground="#E5E9F2"
                                       FontFamily="Segoe UI"
                                       FontSize="11.5"
                                       TextWrapping="Wrap"
                                       LineHeight="16"/>
                        </Border>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <Style x:Key="IconBtn" TargetType="Button">
            <Setter Property="Width" Value="32"/>
            <Setter Property="Height" Value="32"/>
            <Setter Property="Background" Value="#141A29"/>
            <Setter Property="Foreground" Value="#9AA3B5"/>
            <Setter Property="BorderBrush" Value="#263047"/>
            <Setter Property="BorderThickness" Value="1"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="FontSize" Value="13"/>
            <Setter Property="ToolTipService.InitialShowDelay" Value="250"/>
            <Setter Property="ToolTipService.ShowDuration" Value="8000"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border x:Name="bd" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}"
                                BorderThickness="{TemplateBinding BorderThickness}" CornerRadius="16">
                            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="bd" Property="Background" Value="#1F283E"/>
                                <Setter Property="Foreground" Value="#F3F5F9"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <Style x:Key="SettingToggleBtn" TargetType="Button">
            <Setter Property="Width" Value="148"/>
            <Setter Property="Height" Value="36"/>
            <Setter Property="Background" Value="#131927"/>
            <Setter Property="Foreground" Value="#E5E9F2"/>
            <Setter Property="BorderBrush" Value="#242E44"/>
            <Setter Property="BorderThickness" Value="1"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="FontFamily" Value="Segoe UI"/>
            <Setter Property="FontSize" Value="12.5"/>
            <Setter Property="FontWeight" Value="SemiBold"/>
            <Setter Property="ToolTipService.InitialShowDelay" Value="250"/>
            <Setter Property="ToolTipService.ShowDuration" Value="8000"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border x:Name="bd" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}"
                                BorderThickness="{TemplateBinding BorderThickness}" CornerRadius="18" Padding="12,0">
                            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="bd" Property="Opacity" Value="0.88"/>
                            </Trigger>
                            <Trigger Property="IsEnabled" Value="False">
                                <Setter Property="Opacity" Value="0.45"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <Style x:Key="PreviewBtn" TargetType="Button">
            <Setter Property="Height" Value="34"/>
            <Setter Property="Foreground" Value="#0A0D14"/>
            <Setter Property="BorderThickness" Value="0"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="FontFamily" Value="Segoe UI"/>
            <Setter Property="FontSize" Value="12.5"/>
            <Setter Property="FontWeight" Value="Bold"/>
            <Setter Property="ToolTipService.InitialShowDelay" Value="250"/>
            <Setter Property="ToolTipService.ShowDuration" Value="8000"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border x:Name="bd" Background="{TemplateBinding Background}" CornerRadius="10" Padding="14,0">
                            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="bd" Property="Opacity" Value="0.88"/>
                            </Trigger>
                            <Trigger Property="IsEnabled" Value="False">
                                <Setter Property="Opacity" Value="0.45"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <Style x:Key="LinkBtn" TargetType="Button">
            <Setter Property="Background" Value="Transparent"/>
            <Setter Property="BorderThickness" Value="0"/>
            <Setter Property="Foreground" Value="#8F9BB2"/>
            <Setter Property="FontFamily" Value="Segoe UI"/>
            <Setter Property="FontSize" Value="12"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="ToolTipService.InitialShowDelay" Value="250"/>
            <Setter Property="ToolTipService.ShowDuration" Value="8000"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <TextBlock x:Name="tb" Text="{TemplateBinding Content}" Foreground="{TemplateBinding Foreground}"/>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="tb" Property="Foreground" Value="#F3F5F9"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>
    </Window.Resources>

    <!-- Outer shadow margin -->
    <Border Margin="14" CornerRadius="22" Background="#0B0E16" BorderBrush="#232C42" BorderThickness="1">
        <Border.Effect>
            <DropShadowEffect BlurRadius="28" ShadowDepth="6" Opacity="0.65" Color="#000000"/>
        </Border.Effect>

        <Grid>
            <Grid.RowDefinitions>
                <RowDefinition Height="66"/>
                <RowDefinition Height="Auto"/>
                <RowDefinition Height="*"/>
                <RowDefinition Height="Auto"/>
                <RowDefinition Height="50"/>
            </Grid.RowDefinitions>

            <!-- Titlebar (draggable) -->
            <Border x:Name="TitleBar" Grid.Row="0" Background="Transparent" BorderBrush="#192030" BorderThickness="0,0,0,1" Padding="24,0,20,0">
                <Grid>
                    <StackPanel Orientation="Horizontal" VerticalAlignment="Center">
                        <Border Width="34" Height="34" CornerRadius="10" Background="#121826" BorderBrush="#2C3854" BorderThickness="1" Margin="0,0,12,0">
                            <Viewbox Width="20" Height="20">
                                <Canvas Width="32" Height="32">
                                    <Path Data="M 5,22 C 8.5,17 12.2,15 16,15 C 19.8,15 23.5,17 27,22" Stroke="#A78BFA" StrokeThickness="2" StrokeStartLineCap="Round" StrokeEndLineCap="Round"/>
                                    <Path Data="M 7.5,25 L 16,8 L 24.5,25" StrokeThickness="2.6" StrokeStartLineCap="Round" StrokeEndLineCap="Round" StrokeLineJoin="Round">
                                        <Path.Stroke>
                                            <LinearGradientBrush StartPoint="0,0" EndPoint="1,1">
                                                <GradientStop Color="#F59E0B" Offset="0"/>
                                                <GradientStop Color="#A78BFA" Offset="0.5"/>
                                                <GradientStop Color="#38BDF8" Offset="1"/>
                                            </LinearGradientBrush>
                                        </Path.Stroke>
                                    </Path>
                                    <Ellipse Canvas.Left="14" Canvas.Top="2.8" Width="4" Height="4" Fill="#FDE68A"/>
                                </Canvas>
                            </Viewbox>
                        </Border>
                        <StackPanel VerticalAlignment="Center">
                            <TextBlock Text="BeyondZenith" FontFamily="Segoe UI" FontSize="15.5" FontWeight="Bold" Foreground="#F3F5F9"/>
                            <TextBlock Text="CHARGER ANIME OVERLAY  ·  V1.1" FontFamily="Consolas" FontSize="9.5" Foreground="#6F7C94"/>
                        </StackPanel>
                    </StackPanel>

                    <StackPanel Orientation="Horizontal" HorizontalAlignment="Right" VerticalAlignment="Center">
                        <Button x:Name="BtnMinimize" Style="{StaticResource IconBtn}" Content="—" Margin="0,0,8,0"
                                ToolTip="Minimize window to your system tray (charger listener keeps running)."/>
                        <Button x:Name="BtnClose" Style="{StaticResource IconBtn}" Content="×" FontSize="16"
                                ToolTip="Hide window to your system tray — keeps listening for charger plug-in in the background."/>
                    </StackPanel>
                </Grid>
            </Border>

            <!-- Status & Live Power Strip -->
            <StackPanel Grid.Row="1" Margin="24,16,24,0">
                <Border CornerRadius="14" Background="#111624" BorderBrush="#1F283D" BorderThickness="1" Padding="14,10">
                    <Grid>
                        <StackPanel Orientation="Horizontal" VerticalAlignment="Center">
                            <Ellipse x:Name="StatusDot" Width="9" Height="9" Fill="#F59E0B" Margin="0,0,10,0"/>
                            <TextBlock x:Name="StatusText" Text="LOADING  ·  Preloading HD frames..." FontFamily="Consolas" FontSize="11.5" FontWeight="SemiBold" Foreground="#E5E9F2"/>
                        </StackPanel>

                        <Border HorizontalAlignment="Right" CornerRadius="10" Background="#171E30" BorderBrush="#27324A" BorderThickness="1" Padding="10,4"
                                ToolTip="Live laptop power &amp; battery status detected by Windows."
                                ToolTipService.InitialShowDelay="250">
                            <TextBlock x:Name="PowerText" Text="Checking power..." FontFamily="Consolas" FontSize="11" Foreground="#A7B3C8"/>
                        </Border>
                    </Grid>
                </Border>

                <ProgressBar x:Name="LoadBar" Height="4" Minimum="0" Maximum="100" Value="10" Margin="2,8,2,0"
                             Background="#151C2C" Foreground="#38BDF8" BorderThickness="0"/>
            </StackPanel>

            <!-- Mode Selector Section -->
            <Grid Grid.Row="2" Margin="24,16,24,0">
                <Grid.RowDefinitions>
                    <RowDefinition Height="Auto"/>
                    <RowDefinition Height="*"/>
                </Grid.RowDefinitions>

                <TextBlock Grid.Row="0" Text="CHOOSE ANIMATION MODE" FontFamily="Consolas" FontSize="9.5" FontWeight="SemiBold" Foreground="#7A88A3" Margin="2,0,0,10"/>

                <Grid Grid.Row="1">
                    <Grid.ColumnDefinitions>
                        <ColumnDefinition Width="*"/>
                        <ColumnDefinition Width="16"/>
                        <ColumnDefinition Width="*"/>
                    </Grid.ColumnDefinitions>

                    <!-- Goku Card -->
                    <Border x:Name="CardGoku" Grid.Column="0" CornerRadius="18" Background="#121828" BorderBrush="#38BDF8" BorderThickness="1.8" Cursor="Hand" Padding="18"
                            ToolTip="Select Goku (Super Saiyan Blue) as the animation that plays when you plug in your charger."
                            ToolTipService.InitialShowDelay="300" ToolTipService.ShowDuration="8000">
                        <Grid>
                            <Grid.RowDefinitions>
                                <RowDefinition Height="Auto"/>
                                <RowDefinition Height="*"/>
                                <RowDefinition Height="Auto"/>
                            </Grid.RowDefinitions>

                            <Grid Grid.Row="0">
                                <Border Width="44" Height="44" CornerRadius="13" Background="#0D253A" BorderBrush="#1F5B84" BorderThickness="1" HorizontalAlignment="Left">
                                    <TextBlock Text="⚡" FontSize="20" HorizontalAlignment="Center" VerticalAlignment="Center" Foreground="#38BDF8"/>
                                </Border>
                                <Border x:Name="BadgeGoku" HorizontalAlignment="Right" VerticalAlignment="Top" CornerRadius="10" Background="#0F2D42" BorderBrush="#38BDF8" BorderThickness="1" Padding="9,3">
                                    <TextBlock Text="SELECTED" FontFamily="Consolas" FontSize="9" FontWeight="Bold" Foreground="#7DD3FC"/>
                                </Border>
                            </Grid>

                            <StackPanel Grid.Row="1" Margin="0,14,0,12">
                                <TextBlock Text="Goku" FontFamily="Segoe UI" FontSize="20" FontWeight="Bold" Foreground="#F3F5F9"/>
                                <TextBlock Text="Super Saiyan Blue" FontFamily="Segoe UI" FontSize="13" FontWeight="SemiBold" Foreground="#38BDF8" Margin="0,2,0,8"/>
                                <TextBlock Text="5.0s · Remastered sub-bass drop, blazing blue ki aura, stereo crackle &amp; smooth fade-out." TextWrapping="Wrap" FontFamily="Segoe UI" FontSize="11.5" Foreground="#92A0B8" LineHeight="17"/>
                            </StackPanel>

                            <Button x:Name="BtnPreviewGoku" Grid.Row="2" Style="{StaticResource PreviewBtn}" Background="#38BDF8" Content="▶  Preview Overlay"
                                    ToolTip="Preview the full-screen Goku Blue overlay + sound right now without unplugging your charger."/>
                        </Grid>
                    </Border>

                    <!-- Naruto Card -->
                    <Border x:Name="CardNaruto" Grid.Column="2" CornerRadius="18" Background="#121828" BorderBrush="#232D44" BorderThickness="1.5" Cursor="Hand" Padding="18"
                            ToolTip="Select Naruto (Rasengan) as the animation that plays when you plug in your charger."
                            ToolTipService.InitialShowDelay="300" ToolTipService.ShowDuration="8000">
                        <Grid>
                            <Grid.RowDefinitions>
                                <RowDefinition Height="Auto"/>
                                <RowDefinition Height="*"/>
                                <RowDefinition Height="Auto"/>
                            </Grid.RowDefinitions>

                            <Grid Grid.Row="0">
                                <Border Width="44" Height="44" CornerRadius="13" Background="#2B1A10" BorderBrush="#7A3E18" BorderThickness="1" HorizontalAlignment="Left">
                                    <TextBlock Text="🌀" FontSize="20" HorizontalAlignment="Center" VerticalAlignment="Center" Foreground="#FB923C"/>
                                </Border>
                                <Border x:Name="BadgeNaruto" HorizontalAlignment="Right" VerticalAlignment="Top" CornerRadius="10" Background="#361E0D" BorderBrush="#F97316" BorderThickness="1" Padding="9,3" Visibility="Collapsed">
                                    <TextBlock Text="SELECTED" FontFamily="Consolas" FontSize="9" FontWeight="Bold" Foreground="#FDBA74"/>
                                </Border>
                            </Grid>

                            <StackPanel Grid.Row="1" Margin="0,14,0,12">
                                <TextBlock Text="Naruto" FontFamily="Segoe UI" FontSize="20" FontWeight="Bold" Foreground="#F3F5F9"/>
                                <TextBlock Text="Rasengan" FontFamily="Segoe UI" FontSize="13" FontWeight="SemiBold" Foreground="#FB923C" Margin="0,2,0,8"/>
                                <TextBlock Text="3.25s · Spinning chakra sphere eruption synced frame-for-frame with crisp Rasengan SFX." TextWrapping="Wrap" FontFamily="Segoe UI" FontSize="11.5" Foreground="#92A0B8" LineHeight="17"/>
                            </StackPanel>

                            <Button x:Name="BtnPreviewNaruto" Grid.Row="2" Style="{StaticResource PreviewBtn}" Background="#F97316" Content="▶  Preview Overlay"
                                    ToolTip="Preview the full-screen Naruto Rasengan overlay + sound right now without unplugging your charger."/>
                        </Grid>
                    </Border>
                </Grid>
            </Grid>

            <!-- Dedicated Full-Width Global Settings Card -->
            <Border Grid.Row="3" Margin="24,18,24,16" CornerRadius="16" Background="#101522" BorderBrush="#1F283D" BorderThickness="1" Padding="18,14">
                <StackPanel>
                    <TextBlock Text="GLOBAL SETTINGS  ·  APPLIES TO ANY SELECTED MODE" FontFamily="Consolas" FontSize="9.5" FontWeight="SemiBold" Foreground="#7A88A3" Margin="0,0,0,12"/>

                    <!-- Row A: Charger Plug-In Trigger -->
                    <Grid Margin="0,0,0,12">
                        <StackPanel VerticalAlignment="Center" Margin="0,0,164,0">
                            <TextBlock Text="Charger Plug-In Trigger" FontFamily="Segoe UI" FontSize="13" FontWeight="SemiBold" Foreground="#F3F5F9"/>
                            <TextBlock Text="Automatically plays your active overlay when AC power connects" FontFamily="Segoe UI" FontSize="11.5" Foreground="#8391AB" Margin="0,1,0,0"/>
                        </StackPanel>
                        <Button x:Name="BtnTogglePause" Style="{StaticResource SettingToggleBtn}" HorizontalAlignment="Right" VerticalAlignment="Center" Content="●  Active"/>
                    </Grid>

                    <Border Height="1" Background="#1B2336" Margin="0,0,0,12"/>

                    <!-- Row B: Start with Windows -->
                    <Grid>
                        <StackPanel VerticalAlignment="Center" Margin="0,0,164,0">
                            <TextBlock Text="Start with Windows" FontFamily="Segoe UI" FontSize="13" FontWeight="SemiBold" Foreground="#F3F5F9"/>
                            <TextBlock Text="Launches silently in the system tray whenever you sign in" FontFamily="Segoe UI" FontSize="11.5" Foreground="#8391AB" Margin="0,1,0,0"/>
                        </StackPanel>
                        <Button x:Name="BtnToggleAutoStart" Style="{StaticResource SettingToggleBtn}" HorizontalAlignment="Right" VerticalAlignment="Center" Content="○  Disabled"/>
                    </Grid>
                </StackPanel>
            </Border>

            <!-- Footer Row -->
            <Border Grid.Row="4" BorderBrush="#192030" BorderThickness="0,1,0,0" Padding="24,0">
                <Grid>
                    <StackPanel Orientation="Horizontal" VerticalAlignment="Center">
                        <Button x:Name="BtnInstagram" Style="{StaticResource LinkBtn}" Content="Instagram @beyoundzenith ↗" Margin="0,0,18,0"
                                ToolTip="Open @beyoundzenith on Instagram in your browser."/>
                        <Button x:Name="BtnGitHub" Style="{StaticResource LinkBtn}" Content="GitHub ↗"
                                ToolTip="View open-source code and releases on GitHub."/>
                    </StackPanel>

                    <StackPanel Orientation="Horizontal" HorizontalAlignment="Right" VerticalAlignment="Center">
                        <Button x:Name="BtnUninstall" Style="{StaticResource LinkBtn}" Content="Uninstall" Margin="0,0,16,0"
                                ToolTip="Disable Start with Windows, remove Desktop/Start Menu shortcuts, and quit the app."/>
                        <Button x:Name="BtnQuit" Style="{StaticResource LinkBtn}" Content="Quit App" Foreground="#FCA5A5"
                                ToolTip="Stop listening for charger events and exit the app completely."/>
                    </StackPanel>
                </Grid>
            </Border>
        </Grid>
    </Border>
</Window>
"@

# Parse WPF Window
$reader = New-Object System.Xml.XmlNodeReader $xaml
$window = [System.Windows.Markup.XamlReader]::Load($reader)

# Wire named controls
$titleBar         = $window.FindName("TitleBar")
$btnMinimize      = $window.FindName("BtnMinimize")
$btnClose         = $window.FindName("BtnClose")
$statusDot        = $window.FindName("StatusDot")
$statusText       = $window.FindName("StatusText")
$powerText        = $window.FindName("PowerText")
$loadBar          = $window.FindName("LoadBar")
$cardGoku         = $window.FindName("CardGoku")
$cardNaruto       = $window.FindName("CardNaruto")
$badgeGoku        = $window.FindName("BadgeGoku")
$badgeNaruto      = $window.FindName("BadgeNaruto")
$btnPreviewGoku   = $window.FindName("BtnPreviewGoku")
$btnPreviewNaruto = $window.FindName("BtnPreviewNaruto")
$btnTogglePause   = $window.FindName("BtnTogglePause")
$btnToggleAuto    = $window.FindName("BtnToggleAutoStart")
$btnInstagram     = $window.FindName("BtnInstagram")
$btnGitHub        = $window.FindName("BtnGitHub")
$btnUninstall     = $window.FindName("BtnUninstall")
$btnQuit          = $window.FindName("BtnQuit")

# Create engine
$engine = New-Object ChargerOverlayEngine($InitialMode, $ConfigPath, $LogPath, $GokuWav, $GokuFrames, $NarutoWav, $NarutoFrames)

# Automated smoke-test mode
if ($SmokeTest) {
    $headers = $engine.VerifyAssetHeaders()
    $icon = if (Test-Path -LiteralPath $IconPath) { New-Object System.Drawing.Icon($IconPath) } else { [BeyondZenithIconFactory]::CreateTrayIcon() }
    $icon.Dispose()
    $engine.Dispose()
    Write-Output "SMOKE_TEST_OK | Version=1.1.0 | Mode=$InitialMode | $headers"
    exit 0
}

# One-shot preview CLI mode (--test goku / --test naruto)
if ($TestMode) {
    $engine.LoadAssets()
    $engine.InitializeWindow()
    [void]$engine.TriggerPlayback("TestMode", $InitialMode)
    while ($engine.IsPlaying) {
        [void]$engine.TickFrame()
        Start-Sleep -Milliseconds 12
        [System.Windows.Forms.Application]::DoEvents()
    }
    $engine.Dispose()
    Write-Output "Synced overlay + audio test completed for mode '$InitialMode'."
    exit 0
}

function Test-AutoStartEnabled {
    $t = Get-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue
    return ($null -ne $t)
}

function New-Brush([string]$Hex) {
    return (New-Object System.Windows.Media.BrushConverter).ConvertFromString($Hex)
}

$brushGokuBorder   = New-Brush "#38BDF8"
$brushNarutoBorder = New-Brush "#F97316"
$brushIdleBorder   = New-Brush "#232D44"
$brushEmerald      = New-Brush "#34D399"
$brushAmber        = New-Brush "#F59E0B"
$brushMuted        = New-Brush "#6B7280"
$brushCyan         = New-Brush "#38BDF8"
$brushGreenBg      = New-Brush "#102420"
$brushGreenBd      = New-Brush "#1E5C48"
$brushGreenFg      = New-Brush "#6EE7B7"
$brushNeutralBg    = New-Brush "#131927"
$brushNeutralBd    = New-Brush "#242E44"
$brushNeutralFg    = New-Brush "#E5E9F2"
$brushAmberBg      = New-Brush "#261E10"
$brushAmberBd      = New-Brush "#6B4E16"
$brushAmberFg      = New-Brush "#FCD34D"

# System Tray Icon (use custom .ico if present)
$trayIcon = New-Object System.Windows.Forms.NotifyIcon
if (Test-Path -LiteralPath $IconPath) {
    $trayIcon.Icon = New-Object System.Drawing.Icon($IconPath)
} else {
    $trayIcon.Icon = [BeyondZenithIconFactory]::CreateTrayIcon()
}
$trayIcon.Text = "BeyondZenith Charger Overlay"
$trayIcon.Visible = $true

$trayMenu = New-Object System.Windows.Forms.ContextMenuStrip
$miOpen      = $trayMenu.Items.Add("Open Control Panel")
$trayMenu.Items.Add("-") | Out-Null
$miGoku      = $trayMenu.Items.Add("Goku (Super Saiyan Blue)")
$miNaruto    = $trayMenu.Items.Add("Naruto (Rasengan)")
$trayMenu.Items.Add("-") | Out-Null
$miPreview   = $trayMenu.Items.Add("Preview Active Overlay")
$miPause     = $trayMenu.Items.Add("Pause Charger Trigger")
$miAutoStart = $trayMenu.Items.Add("Start with Windows")
$trayMenu.Items.Add("-") | Out-Null
$miQuit      = $trayMenu.Items.Add("Quit")
$trayIcon.ContextMenuStrip = $trayMenu

$script:AllowRealClose = $false
$script:ShownTrayBalloon = $false
$script:AutoStartEnabled = Test-AutoStartEnabled

function Update-UiState {
    $mode = $engine.ActiveMode
    $loaded = $engine.IsLoaded
    $playing = $engine.IsPlaying
    $paused = $engine.IsPaused

    # Mode cards
    if ($mode -eq "goku") {
        $cardGoku.BorderBrush = $brushGokuBorder
        $cardGoku.BorderThickness = New-Object System.Windows.Thickness(1.8)
        $badgeGoku.Visibility = [System.Windows.Visibility]::Visible
        $cardNaruto.BorderBrush = $brushIdleBorder
        $cardNaruto.BorderThickness = New-Object System.Windows.Thickness(1.5)
        $badgeNaruto.Visibility = [System.Windows.Visibility]::Collapsed
    }
    else {
        $cardNaruto.BorderBrush = $brushNarutoBorder
        $cardNaruto.BorderThickness = New-Object System.Windows.Thickness(1.8)
        $badgeNaruto.Visibility = [System.Windows.Visibility]::Visible
        $cardGoku.BorderBrush = $brushIdleBorder
        $cardGoku.BorderThickness = New-Object System.Windows.Thickness(1.5)
        $badgeGoku.Visibility = [System.Windows.Visibility]::Collapsed
    }

    # Tray checked states
    $miGoku.Checked = ($mode -eq "goku")
    $miNaruto.Checked = ($mode -eq "naruto")
    $miAutoStart.Checked = $script:AutoStartEnabled
    $miPause.Text = if ($paused) { "Resume Charger Trigger" } else { "Pause Charger Trigger" }
    $miPreview.Enabled = $loaded -and (-not $playing)

    # Preview buttons
    $btnPreviewGoku.IsEnabled = $loaded -and (-not $playing)
    $btnPreviewNaruto.IsEnabled = $loaded -and (-not $playing)
    $btnTogglePause.IsEnabled = $loaded

    # Status strip
    if (-not [string]::IsNullOrEmpty($engine.LoadError)) {
        $statusDot.Fill = $brushAmber
        $statusText.Text = "ERROR  ·  " + $engine.LoadError
        $loadBar.Visibility = [System.Windows.Visibility]::Collapsed
    }
    elseif (-not $loaded) {
        $statusDot.Fill = $brushAmber
        $statusText.Text = "LOADING  ·  " + $engine.LoadMessage
        $loadBar.Value = $engine.LoadPercent
        $loadBar.Visibility = [System.Windows.Visibility]::Visible
    }
    elseif ($playing) {
        $statusDot.Fill = $brushCyan
        $statusText.Text = "PLAYING  ·  " + ($mode.ToUpperInvariant()) + " Overlay Active"
        $loadBar.Visibility = [System.Windows.Visibility]::Collapsed
    }
    elseif ($paused) {
        $statusDot.Fill = $brushMuted
        $statusText.Text = "PAUSED  ·  Charger trigger disabled"
        $loadBar.Visibility = [System.Windows.Visibility]::Collapsed
    }
    else {
        $statusDot.Fill = $brushEmerald
        $statusText.Text = "ACTIVE  ·  Listening for Charger (" + $mode.ToUpperInvariant() + ")"
        $loadBar.Visibility = [System.Windows.Visibility]::Collapsed
    }

    $powerText.Text = $engine.PowerSummary

    # Global Setting A: Charger Plug-In Trigger
    if ($paused) {
        $btnTogglePause.Content = "⏸  Paused"
        $btnTogglePause.Background = $brushAmberBg
        $btnTogglePause.BorderBrush = $brushAmberBd
        $btnTogglePause.Foreground = $brushAmberFg
        $btnTogglePause.ToolTip = "Global setting: Charger detection is PAUSED. Click to resume triggering overlays when you plug in your charger."
    }
    else {
        $btnTogglePause.Content = "●  Active"
        $btnTogglePause.Background = $brushGreenBg
        $btnTogglePause.BorderBrush = $brushGreenBd
        $btnTogglePause.Foreground = $brushGreenFg
        $btnTogglePause.ToolTip = "Global setting: Charger detection is ON. Click to temporarily pause overlays when plugging in (app stays open)."
    }

    # Global Setting B: Start with Windows
    if ($script:AutoStartEnabled) {
        $btnToggleAuto.Content = "✓  Enabled"
        $btnToggleAuto.Background = $brushGreenBg
        $btnToggleAuto.BorderBrush = $brushGreenBd
        $btnToggleAuto.Foreground = $brushGreenFg
        $btnToggleAuto.ToolTip = "Global setting: Auto-start is ON. Click to stop launching automatically when Windows starts."
    }
    else {
        $btnToggleAuto.Content = "○  Disabled"
        $btnToggleAuto.Background = $brushNeutralBg
        $btnToggleAuto.BorderBrush = $brushNeutralBd
        $btnToggleAuto.Foreground = $brushNeutralFg
        $btnToggleAuto.ToolTip = "Global setting: Click to automatically start this app silently in your system tray every time Windows starts."
    }
}

function Select-Mode([string]$Mode) {
    $engine.SetActiveMode($Mode)
    Save-Mode $Mode
    Update-UiState
}

function Toggle-AutoStart {
    try {
        if ($script:AutoStartEnabled) {
            & $UninstallScript -KeepRunning | Out-Null
            $script:AutoStartEnabled = $false
        }
        else {
            & $InstallScript | Out-Null
            $script:AutoStartEnabled = $true
        }
        Update-UiState
    }
    catch {
        Show-FriendlyError "BeyondZenith Charger Overlay" ("Could not update Start with Windows setting:`r`n" + $_.Exception.Message)
    }
}

function Show-ControlPanel {
    if (-not $window.IsVisible) { $window.Show() }
    if ($window.WindowState -eq [System.Windows.WindowState]::Minimized) {
        $window.WindowState = [System.Windows.WindowState]::Normal
    }
    $window.Activate() | Out-Null
    $window.Topmost = $true
    $window.Topmost = $false
}

function Hide-ToTray {
    $window.Hide()
    if (-not $script:ShownTrayBalloon) {
        $script:ShownTrayBalloon = $true
        $trayIcon.ShowBalloonTip(2500, "BeyondZenith Charger Overlay", "Still running in your system tray — plug in your charger anytime!", [System.Windows.Forms.ToolTipIcon]::Info)
    }
}

# Event handlers
$titleBar.Add_MouseLeftButtonDown({ $window.DragMove() })
$btnMinimize.Add_Click({ Hide-ToTray })
$btnClose.Add_Click({ Hide-ToTray })

$cardGoku.Add_MouseLeftButtonDown({ Select-Mode "goku" })
$cardNaruto.Add_MouseLeftButtonDown({ Select-Mode "naruto" })

$btnPreviewGoku.Add_Click({
    Select-Mode "goku"
    [void]$engine.TriggerPlayback("Preview", "goku")
    Update-UiState
})
$btnPreviewNaruto.Add_Click({
    Select-Mode "naruto"
    [void]$engine.TriggerPlayback("Preview", "naruto")
    Update-UiState
})

$btnTogglePause.Add_Click({
    $engine.IsPaused = -not $engine.IsPaused
    Update-UiState
})
$btnToggleAuto.Add_Click({ Toggle-AutoStart })

$btnInstagram.Add_Click({ Start-Process $InstagramUrl })
$btnGitHub.Add_Click({ Start-Process $RepoUrl })

$btnUninstall.Add_Click({
    $confirm = [System.Windows.Forms.MessageBox]::Show(
        "Remove 'Start with Windows' and Desktop/Start Menu shortcuts, then quit BeyondZenith Charger Overlay?`r`n`r`nAfter closing, you can delete the install folder to finish uninstalling.",
        "Uninstall BeyondZenith Charger Overlay",
        [System.Windows.Forms.MessageBoxButtons]::YesNo,
        [System.Windows.Forms.MessageBoxIcon]::Question
    )
    if ($confirm -eq [System.Windows.Forms.DialogResult]::Yes) {
        try { & $UninstallScript -KeepRunning -RemoveShortcuts | Out-Null } catch { }
        $script:AllowRealClose = $true
        $window.Close()
    }
})

$btnQuit.Add_Click({
    $script:AllowRealClose = $true
    $window.Close()
})

# Tray events
$trayIcon.Add_DoubleClick({ Show-ControlPanel })
$trayIcon.Add_MouseClick({
    param($s, $e)
    if ($e.Button -eq [System.Windows.Forms.MouseButtons]::Left) { Show-ControlPanel }
})
$miOpen.Add_Click({ Show-ControlPanel })
$miGoku.Add_Click({ Select-Mode "goku" })
$miNaruto.Add_Click({ Select-Mode "naruto" })
$miPreview.Add_Click({ [void]$engine.TriggerPlayback("Preview", $engine.ActiveMode); Update-UiState })
$miPause.Add_Click({ $engine.IsPaused = -not $engine.IsPaused; Update-UiState })
$miAutoStart.Add_Click({ Toggle-AutoStart })
$miQuit.Add_Click({ $script:AllowRealClose = $true; $window.Close() })

$window.Add_Closing({
    param($s, $e)
    if (-not $script:AllowRealClose) {
        $e.Cancel = $true
        Hide-ToTray
    }
})

# Power mode listener
$powerHandler = [Microsoft.Win32.PowerModeChangedEventHandler]{
    param($sender, $e)
    [void]$engine.HandlePowerModeChanged($e.Mode)
    $window.Dispatcher.BeginInvoke([Action]{ Update-UiState }) | Out-Null
}
[Microsoft.Win32.SystemEvents]::add_PowerModeChanged($powerHandler)

# Fast 12ms timer for video-audio sync frames
$frameTimer = New-Object System.Windows.Threading.DispatcherTimer
$frameTimer.Interval = [TimeSpan]::FromMilliseconds(12)
$frameTimer.Add_Tick({
    if ($engine.IsPlaying) {
        $ended = $engine.TickFrame()
        if ($ended) { Update-UiState }
    }
})
$frameTimer.Start()

# UI/loading/IPC polling timer (200ms)
$uiTimer = New-Object System.Windows.Threading.DispatcherTimer
$uiTimer.Interval = [TimeSpan]::FromMilliseconds(200)
$script:WindowInitDone = $false
$script:LastPowerSummary = ""
$uiTimer.Add_Tick({
    if ($engine.IsLoaded -and -not $script:WindowInitDone) {
        $script:WindowInitDone = $true
        $engine.InitializeWindow()
        Update-UiState
    }
    elseif (-not $engine.IsLoaded) {
        Update-UiState
    }
    elseif ($engine.PowerSummary -ne $script:LastPowerSummary) {
        $script:LastPowerSummary = $engine.PowerSummary
        $powerText.Text = $script:LastPowerSummary
    }

    if ($null -ne $showEvent -and $showEvent.WaitOne(0)) {
        Show-ControlPanel
    }
})
$uiTimer.Start()

# Audio endpoint warm timer (4s)
$audioTimer = New-Object System.Windows.Threading.DispatcherTimer
$audioTimer.Interval = [TimeSpan]::FromSeconds(4)
$audioTimer.Add_Tick({
    [void]$engine.CheckAudioWarm()
})
$audioTimer.Start()

# Kick off non-blocking RAM preload immediately
Update-UiState
$engine.StartAsyncLoad()

# Run WPF app loop (hidden to tray if --silent was passed)
$app = New-Object System.Windows.Application
$app.ShutdownMode = [System.Windows.ShutdownMode]::OnExplicitShutdown

$window.Add_Closed({
    $frameTimer.Stop()
    $uiTimer.Stop()
    $audioTimer.Stop()
    [Microsoft.Win32.SystemEvents]::remove_PowerModeChanged($powerHandler)
    $trayIcon.Visible = $false
    $trayIcon.Dispose()
    $engine.Dispose()
    if ($null -ne $showEvent) { $showEvent.Dispose() }
    if ($null -ne $mutex) {
        try { $mutex.ReleaseMutex() } catch { }
        $mutex.Dispose()
    }
    $app.Shutdown()
})

if ($SilentStart) {
    $app.Run() | Out-Null
}
else {
    $app.Run($window) | Out-Null
}
