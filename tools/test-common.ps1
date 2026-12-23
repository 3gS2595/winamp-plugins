<#
.SYNOPSIS
    What the test scripts share: the scratch copy of Winamp, starting it and closing it, and
    working its windows and the media library's playlists.

.DESCRIPTION
    Not a test, and not run by itself. Each test script reads it in once it is on the desktop
    it runs on:

        . "$PSScriptRoot\test-common.ps1"

    The functions use what every test script has: its parameters -WinampDir, -SettingsDir,
    -ScratchDir and -Instance, and $wa and $ini, the folders of the scratch copy and of its
    settings. Checks that fail are counted in $script:failures, which is each test's exit code.

    What only one test needs stays in that test.
#>

$script:failures = 0

Add-Type -ReferencedAssemblies System.Drawing @"
using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Imaging;
using System.Runtime.InteropServices;
using System.Text;
public static class W {
    public delegate bool EnumProc(IntPtr h, IntPtr l);
    [StructLayout(LayoutKind.Sequential)] public struct RECT { public int L, T, R, B; }
    [StructLayout(LayoutKind.Sequential)] struct COPYDATASTRUCT { public IntPtr dwData; public int cbData; public IntPtr lpData; }

    [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
    [DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc cb, IntPtr l);
    [DllImport("user32.dll")] public static extern bool EnumChildWindows(IntPtr p, EnumProc cb, IntPtr l);
    [DllImport("user32.dll", CharSet=CharSet.Unicode)] static extern IntPtr FindWindowExW(IntPtr parent, IntPtr after, string className, string title);
    [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
    [DllImport("user32.dll", CharSet=CharSet.Unicode)] static extern int GetClassName(IntPtr h, StringBuilder s, int n);
    [DllImport("user32.dll", CharSet=CharSet.Unicode)] static extern int GetWindowText(IntPtr h, StringBuilder s, int n);
    [DllImport("user32.dll")] public static extern IntPtr GetWindow(IntPtr h, uint cmd);
    [DllImport("user32.dll")] public static extern IntPtr GetParent(IntPtr h);
    [DllImport("user32.dll")] public static extern int GetDlgCtrlID(IntPtr h);
    [DllImport("user32.dll")] public static extern IntPtr GetDlgItem(IntPtr h, int id);
    [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
    [DllImport("user32.dll")] public static extern bool IsZoomed(IntPtr h);
    [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int cmd);
    [DllImport("user32.dll")] public static extern bool ShowWindowAsync(IntPtr h, int cmd);
    [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
    [DllImport("user32.dll")] public static extern bool GetClientRect(IntPtr h, out RECT r);
    [DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int cx, int cy, uint flags);
    [DllImport("user32.dll")] static extern bool PrintWindow(IntPtr h, IntPtr dc, uint flags);

    [DllImport("user32.dll")] public static extern bool PostMessage(IntPtr h, uint m, IntPtr w, IntPtr l);
    [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern IntPtr SendMessage(IntPtr h, uint m, IntPtr w, string l);
    [DllImport("user32.dll", EntryPoint="SendMessageW")] public static extern IntPtr SendMessageP(IntPtr h, uint m, IntPtr w, IntPtr l);
    [DllImport("user32.dll", EntryPoint="SendMessageW")] static extern IntPtr SendCopyData(IntPtr h, uint m, IntPtr w, ref COPYDATASTRUCT l);
    // Handled as sent (not through the thread's queue and its accelerators), without waiting.
    [DllImport("user32.dll")] public static extern bool SendNotifyMessageW(IntPtr h, uint m, IntPtr w, IntPtr l);

    [DllImport("user32.dll")] public static extern int GetMenuItemCount(IntPtr menu);
    [DllImport("user32.dll")] public static extern uint GetMenuState(IntPtr menu, uint item, uint flags);
    [DllImport("user32.dll", CharSet=CharSet.Unicode)] static extern int GetMenuStringW(IntPtr menu, uint item, StringBuilder s, int n, uint flags);

    [DllImport("kernel32.dll", CharSet=CharSet.Unicode)] public static extern bool WritePrivateProfileString(string section, string key, string value, string file);
    [DllImport("kernel32.dll", CharSet=CharSet.Unicode)] static extern uint GetPrivateProfileString(string section, string key, string fallback, StringBuilder value, uint size, string file);

    public static string Class(IntPtr h) { var s = new StringBuilder(256); GetClassName(h, s, 256); return s.ToString(); }
    // A window's title, as Windows keeps it.
    public static string Title(IntPtr h) { var s = new StringBuilder(1024); GetWindowText(h, s, 1024); return s.ToString(); }
    public static string MenuText(IntPtr menu, int position) { var s = new StringBuilder(256); GetMenuStringW(menu, (uint)position, s, 256, 0x400); return s.ToString(); }
    public static string Ini(string file, string section, string key) { var s = new StringBuilder(256); GetPrivateProfileString(section, key, "", s, 256, file); return s.ToString(); }

    // A process's windows, from the front.
    public static List<IntPtr> TopLevel(uint pid) {
        var list = new List<IntPtr>();
        EnumWindows((h, l) => { uint p; GetWindowThreadProcessId(h, out p); if (p == pid) list.Add(h); return true; }, IntPtr.Zero);
        return list;
    }
    // Every window inside one, those inside others in it too.
    public static List<IntPtr> Children(IntPtr parent) {
        var list = new List<IntPtr>();
        EnumChildWindows(parent, (h, l) => { list.Add(h); return true; }, IntPtr.Zero);
        return list;
    }
    // The first of them of a class, or none (IntPtr.Zero).
    public static IntPtr ChildOfClass(IntPtr parent, string name) {
        foreach (IntPtr h in Children(parent)) { if (Class(h) == name) return h; }
        return IntPtr.Zero;
    }
    // A plugin's message-only window in a process.
    public static IntPtr MessageWindow(string className, uint pid) {
        IntPtr after = IntPtr.Zero;
        while (true) {
            after = FindWindowExW((IntPtr)(-3), after, className, null);
            if (after == IntPtr.Zero) return IntPtr.Zero;
            uint p; GetWindowThreadProcessId(after, out p);
            if (p == pid) return after;
        }
    }
    // A text sent with WM_COPYDATA, and what the window answers. `id` says what the text is for.
    public static long SendData(IntPtr h, int id, string text) {
        IntPtr data = Marshal.StringToHGlobalUni(text);
        try {
            var copy = new COPYDATASTRUCT { dwData = (IntPtr)id, cbData = text.Length * 2, lpData = data };
            return SendCopyData(h, 0x004A, IntPtr.Zero, ref copy).ToInt64();
        } finally { Marshal.FreeHGlobal(data); }
    }
    // A picture of a window as it is drawn, even where nothing shows it, saved as a PNG.
    public static void Capture(IntPtr h, string path) {
        RECT r; GetWindowRect(h, out r);
        using (var bitmap = new Bitmap(Math.Max(1, r.R - r.L), Math.Max(1, r.B - r.T), PixelFormat.Format24bppRgb)) {
            using (var graphics = Graphics.FromImage(bitmap)) {
                IntPtr dc = graphics.GetHdc();
                if (!PrintWindow(h, dc, 2)) PrintWindow(h, dc, 0);  // PW_RENDERFULLCONTENT
                graphics.ReleaseHdc(dc);
            }
            bitmap.Save(path, ImageFormat.Png);
        }
    }
}
"@
[void][W]::SetProcessDPIAware()  # so that the coordinates seen here are the real ones

function Check([bool]$ok, [string]$what) {
    if ($ok) { "  PASS  $what" } else { $script:failures++; "  FAIL  $what" }
}
function WaitFor([scriptblock]$cond, [int]$seconds = 30) {
    $until = (Get-Date).AddSeconds($seconds)
    while ((Get-Date) -lt $until) { if (& $cond) { return $true }; Start-Sleep -Milliseconds 100 }
    return [bool](& $cond)
}
# A picture of a window, in the scratch folder's "shots".
function Shot($window, [string]$name) {
    $shots = Join-Path $ScratchDir "shots"
    New-Item -ItemType Directory -Force $shots | Out-Null
    [W]::Capture($window, "$shots\$name")
    "        screenshot: $shots\$name"
}

# ---- the scratch copy of Winamp ----

# Copies Winamp to the scratch folder, for a test that hasn't got its copy yet. Left out are
# Exodium and its data, which screen-layouts-test.ps1 puts in itself, and the plugins that
# make a noise or reach outside Winamp: gen_llama (plays a sound at start-up), gen_tray,
# gen_hotkeys, gen_crasher (Nullsoft's crash reporter, which spins on a crash) and
# gen_screen_layouts (moves Winamp's windows when the screen isn't the one it kept them for).
function CopyWinamp {
    "Copying $WinampDir to $wa ..."
    robocopy $WinampDir $wa /E /XD "$WinampDir\Plugins\exodium_data" "$WinampDir\wv2_userdata" /XF gen_llama.dll gen_tray.dll gen_hotkeys.dll gen_crasher.dll gen_screen_layouts.dll "gen_browser.dll*" "in_exodium.dll*" "exodium_*" "*.bak" /NFL /NDL /NJH /NJS /NP /R:1 /W:1 | Out-Null
    Set-Content -Path "$wa\paths.ini" -Value "[Winamp]`r`ninidir=$ini" -Encoding ascii
}
# And its settings.
function CopySettings {
    robocopy $SettingsDir $ini /E /XD wavecache /XF "*.bak" "*.dmp" "report.zip" /NFL /NDL /NJH /NJS /NP /R:1 /W:1 | Out-Null
}
# Values in a section of an ini file.
function WriteIni([string]$file, [string]$section, [hashtable]$values) {
    foreach ($key in $values.Keys) { [void][W]::WritePrivateProfileString($section, $key, "$($values[$key])", $file) }
}

# ---- Winamp ----

function MainWindow($process) {
    @([W]::TopLevel([uint32]$process.Id) | Where-Object { [W]::Class($_) -eq $Instance })[0]
}
function LibraryWindow($process) {
    @([W]::TopLevel([uint32]$process.Id) | Where-Object { [W]::Class($_) -eq "Winamp Gen" -and [W]::Title($_) -eq "Winamp Library" })[0]
}
# Starts the copy, beside the Winamp in use, and waits until its main window is there.
function StartWinamp {
    $process = Start-Process "$wa\winamp.exe" -ArgumentList "/CLASS=$Instance" -PassThru
    [void]$process.Handle  # the exit code can't be read later without it
    if (-not (WaitFor { MainWindow $process })) { throw "Winamp didn't start" }
    $process
}
# Closes it as a user does, and checks that it ends without a crash.
function QuitWinamp($process) {
    if (-not $process.HasExited) {
        $main = MainWindow $process
        if ($main) { [void][W]::PostMessage($main, 0x0010, [IntPtr]::Zero, [IntPtr]::Zero) }  # WM_CLOSE
        if (-not $process.WaitForExit(30000)) {
            "  (Winamp is still running 30 s after it was told to close; ending it)"
            $process.Kill()
            $process.WaitForExit()
        }
    }
    Check ($process.ExitCode -eq 0) ("Winamp exits cleanly: exit code 0x{0:X8}" -f $process.ExitCode)
}
# What Winamp answers a message of its own (WM_WA_IPC), and one of its menu commands.
function Ipc($main, [int]$w, [int]$command) { [int64][W]::SendMessageP($main, 0x0400, [IntPtr]$w, [IntPtr]$command) }
function WinampCommand($main, [int]$id) { [void][W]::SendMessageP($main, 0x0111, [IntPtr]$id, [IntPtr]::Zero) }
# 1 playing, 3 paused, 0 stopped (IPC_ISPLAYING), and how long its playlist is (IPC_GETLISTLENGTH).
function WinampPlaying($main) { Ipc $main 0 104 }
function PlaylistLength($main) { Ipc $main 0 124 }
# Nothing of the user's is to be heard: whatever Winamp starts playing by itself is stopped.
function KeepQuiet($main) {
    if ((WinampPlaying $main) -ne 0) { WinampCommand $main 40047; "  (stopped what Winamp started playing by itself)" }
}
# Winamp's own playlist, with one song in it or none, so that nothing of the user's is ever played.
function WriteWinampPlaylist([string]$song = "") {
    [IO.File]::WriteAllLines("$ini\winamp.m3u8", [string[]](@("#EXTM3U", $song) | Where-Object { $_ }), (New-Object Text.UTF8Encoding($true)))
    Remove-Item "$ini\Winamp.m3u" -ErrorAction SilentlyContinue
    [IO.File]::WriteAllText("$ini\gen_jumpex.m3u8", "#EXTM3U`r`n")
}

# ---- the media library's playlists ----

$ffmpeg = "C:\ffmpeg\bin\ffmpeg.exe"
# A song of four seconds, silent, as a hidden desktop doesn't hide sound: with these tags, and a picture for its cover.
function MakeSong([string]$path, [hashtable]$tags, [string]$cover = "") {
    New-Item -ItemType Directory -Force (Split-Path $path) | Out-Null
    $arguments = @("-hide_banner", "-loglevel", "error", "-y", "-f", "lavfi", "-t", "4", "-i", "anullsrc=r=22050:cl=mono")
    if ($cover) { $arguments += @("-i", $cover, "-map", "0:a", "-map", "1:v", "-c:v", "copy", "-disposition:v", "attached_pic",
                                  "-metadata:s:v", "title=Album cover", "-metadata:s:v", "comment=Cover (front)") }
    $arguments += @("-c:a", "libmp3lame", "-b:a", "32k", "-id3v2_version", "3")
    foreach ($key in $tags.Keys) { $arguments += @("-metadata", "$key=$($tags[$key])") }
    $arguments += $path
    & $ffmpeg @arguments
}
$playlistsDir = Join-Path $ini "Plugins\ml\playlists"
# The library's saved playlists: the test's own, in place of the user's (in the copy). Each
# has a file, a title and songs, which are MakeSong's.
function WriteLibrary([hashtable[]]$lists) {
    New-Item -ItemType Directory -Force $playlistsDir | Out-Null
    Get-ChildItem $playlistsDir -File | Remove-Item
    $xml = "<?xml version=`"1.0`" encoding=`"UTF-16`"?><playlists playlists=`"$($lists.Count)`">"
    foreach ($list in $lists) {
        $lines = @("#EXTM3U")
        foreach ($entry in $list.songs) { $lines += "#EXTINF:4,$([IO.Path]::GetFileNameWithoutExtension($entry))"; $lines += $entry }
        [IO.File]::WriteAllLines((Join-Path $playlistsDir $list.file), $lines, (New-Object Text.UTF8Encoding($true)))
        $xml += "<playlist filename=`"$($list.file)`" title=`"$($list.title)`" id=`"{$([guid]::NewGuid().ToString().ToUpper())}`" songs=`"$($list.songs.Count)`" seconds=`"$(4 * $list.songs.Count)`"/>"
    }
    $xml += "</playlists>"
    [IO.File]::WriteAllText((Join-Path $playlistsDir "playlists.xml"), $xml, (New-Object Text.UnicodeEncoding($false, $true)))
}
# What the library opens on as Winamp starts. It doesn't scan the user's music folder meanwhile.
function OpenLibraryOn([string]$view) {
    WriteIni "$ini\Plugins\gen_ml.ini" "gen_ml_config" @{ last_view = $view; bgrescan_do = 0; visible = 1 }
}
