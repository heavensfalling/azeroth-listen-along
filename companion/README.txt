# Azeroth Listen Along 2.0.0

Host or join a live radio session in OctoWoW by character name. Players can listen outside a party.

- [Listener download](https://github.com/heavensfalling/azeroth-listen-along/releases/download/v2.0.0/AzerothListenAlong-2.0.0.zip) includes the addon.
- [Host download](https://github.com/heavensfalling/azeroth-listen-along/releases/download/v2.0.0/AzerothRadio-2.0.0.zip) includes the addon and Windows companion.

Extract the ZIP. Copy AzerothListenAlong into Interface/AddOns and restart OctoWoW. Both players need version 2.0.0. Click the horn on the minimap or type /aradio.

## Host

1. Start OctoWoW through OctoLauncher with SuperWoW enabled. Play a song in Spotify desktop.
2. Run AzerothRadio.exe from the extracted Windows package. Leave it open. It waits for the addon.
3. Click Host in WoW. Once the chat shows Hosting, tell friends your character name.
4. Click Leave to end the session. Stop in the companion also ends capture.

Hosting requires Windows 11 x64, Windows OpenSSH Client and SuperWoW ImportFile and ExportFile. The companion finds the running WoW.exe and exchanges small status files with the addon in the game's Imports folder. It creates a separate SSH key under LocalAppData/AzerothRadio.

## Join

Install the addon only. Click Join, type the online host's character name and press Enter. Use Volume and Leave to control playback. No party required.

Pinggy free tunnels expire after 60 minutes. The companion opens a new tunnel when the old one closes. The host addon sends the new address to connected listeners. Expect a short gap while WoW buffers the new stream. Keep the game and companion open.

Upload bandwidth grows with each listener. Each connection carries around 160 kbit/s of audio plus network overhead.

Anyone who can whisper the host can request the station. Pinggy relays the audio. The public address can reveal the host IP. Listeners use plain HTTP. Join trusted hosts and share audio you have permission to broadcast.

## Commands

- /aradio opens the controls.
- /aradio host starts a session.
- /aradio join Name connects by character name.
- /aradio leave stops hosting or listening.

LAME from NAudio.Lame 2.1.0. Source https://sourceforge.net/projects/lame/files/lame/
