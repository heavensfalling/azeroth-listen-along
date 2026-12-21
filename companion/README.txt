Azeroth Radio 1.4.0-beta2 | Windows 11 x64
Extract everything. Copy AzerothListenAlong into Interface/AddOns and restart WoW or /reload if Radio.lua was already loaded.
Play Spotify desktop, run AzerothRadio.exe and click Capture Spotify live on this PC. Type /aradio local in WoW. Use /aradio leave to restore the previous music setting and Stop in the companion to end capture.
The original Spotify output stays audible, so you may hear an echo. Low signals are automatically boosted. No microphone, recordings or remote Spotify listeners. Local apps can access the live feed on 127.0.0.1:18762 during capture. Restart capture if Spotify restarts.
Character-name tuning remains available for authorized network streams via /aradio host URL and /aradio join Name. Do not share the localhost address.
Build with Framework64 v4 csc /target:winexe /platform:x64 /out:AzerothRadio.exe Station.cs Loop.cs
Check.cs is a separate developer test comparing process signal levels in memory.
LAME dynamic library from https://www.nuget.org/packages/NAudio.Lame/2.1.0
LAME source https://sourceforge.net/projects/lame/files/lame/ (LGPL, see LAME-LICENSE.txt). The DLL can be replaced with a compatible 64-bit build.