# Winamp plugins

Plugins for classic Winamp (5.666), each on its own: any of them works without the others.

| Plugin | What it does |
| --- | --- |
| [Playlist Covers](playlist_covers/README.md), `gen_playlist_covers.dll` | Album covers above the songs of each saved playlist in the Media Library, the way the library's Audio view shows its albums |
| [Playlist Folders](playlist_folders/README.md), `ml_playlist_folders.dll` | Folders under Library > Playlists, to put saved playlists in, and folders in folders |
| [Screen Layouts](screen_layouts/README.md), `gen_screen_layouts.dll` | An arrangement of Winamp's windows for each screen Winamp is used on, put back whenever the screen changes |
| Llama, `gen_llama.dll` | Plays Winamp's llama sound ("it really whips the llama's ass!") as Winamp starts, if its splash screen is on (`splash=1` in `winamp.ini`). The sound is Winamp's own `demo.mp3`, from the folder `winamp.ini` is in; without that file there it does nothing |

The browser in Winamp, Exodium, is in
[a repository of its own](https://github.com/3gS2595/winamp-5.666-web-browser). These
plugins were in it until December 2026, and their history came along.

## Installing

With Winamp closed, copy the plugins you want into Winamp's `Plugins` folder, and start
Winamp again. They need nothing else. To take one out, close Winamp and delete its file.

## Building

Requirements: Visual Studio 2026 with the C++ desktop workload (toolset v145).

Open `winamp-plugins.slnx`, or build from a command prompt:

```
msbuild winamp-plugins.slnx /p:Configuration=Release /p:Platform=x86
```

Classic Winamp is a 32-bit program, so **x86 is the build to use** (a single project calls
it `Win32`). Everything is built into one tree, `bin\<Platform>\<Configuration>\`, wherever
the build is started from. The C++ runtime is linked in (`/MT`, set in
`build\Common.props`), so nothing built here needs a Visual C++ redistributable on the PC
it runs on.

## Testing

Unit tests cover the parts of the plugins that need neither Winamp nor a window:

```
bin\Win32\Release\playlist_covers_tests.exe
bin\Win32\Release\playlist_folders_tests.exe
bin\Win32\Release\screen_layouts_tests.exe
```

The rest is covered by a script for each plugin, which runs it in a scratch copy of the
Winamp installed on the PC, beside the one in use and without touching it. Each plugin's
README says what its script does.

```
powershell -ExecutionPolicy Bypass -File tools\playlist-covers-test.ps1
powershell -ExecutionPolicy Bypass -File tools\playlist-folders-test.ps1
powershell -ExecutionPolicy Bypass -File tools\screen-layouts-test.ps1
```

They run on a desktop of their own, which Windows never shows, so they can be left running
while you work: their windows don't come up in front of yours or take the keyboard.
`-OnScreen` runs one where it can be watched. Each starts itself again through
`tools\own-desktop.ps1`, which makes the desktop, passes on what the run prints, and ends a
scratch Winamp left behind by a run that was stopped. What they share otherwise is in
`tools\test-common.ps1`: the scratch copy, starting and closing it, and playlists of silent
songs, made with ffmpeg (`C:\ffmpeg\bin\ffmpeg.exe`).

The llama has no test; it is tried by starting Winamp.

## Layout

```
build\Common.props       compiler and linker settings shared by every project
gen_llama\               the llama
playlist_covers\         Playlist Covers: src\ and its unit tests in tests\
playlist_folders\        Playlist Folders, the same
screen_layouts\          Screen Layouts, the same
tests\                   the small runner the unit tests use
third_party\             Winamp SDK headers, as they came
tools\                   the test scripts, and what they share
```

## Conventions

- C++23, warning level 4, and no warnings.
- `std::format` is kept out of the plugins (it is fine in the tests): it brings about
  190 KB of formatting tables into a DLL.
- Formatting is `clang-format` with the `.clang-format` at the root.
