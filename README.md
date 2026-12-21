# Azeroth Listen Along

Play live radio inside OctoWoW. Anyone with the addon can host or tune in by character name, even outside a party.

## Install

- **Only listening?** Download the [addon ZIP](downloads/AzerothListenAlong-1.4.0-beta2.zip?raw=1).
- **Hosting or playing Spotify locally?** Download the [Windows companion ZIP](downloads/AzerothRadio-1.4.0-beta2.zip?raw=1). It includes the addon and the Windows companion.
- Extract the ZIP and copy the `AzerothListenAlong` folder into `Interface/AddOns`. Reload WoW with `/reload`, or start the game if it is closed.

## If you want to stream to friends

1. Open `AzerothRadio.exe`. Paste a direct HTTP MP3 stream URL you have permission to share, then click **Use live stream** and **Copy command**. You can also enter `/aradio host http://host:port/radio.mp3` directly in WoW.
2. Paste the command in chat and tell your friends your character name. Use an address your friends can reach. Anyone who can whisper your character can ask the addon for the station address.
3. Type `/aradio stop` to stop sharing the station address. If you run the stream yourself, stop it at the source to disconnect current listeners.

## If you only want to listen

1. Type `/aradio join CharacterName` in WoW while the host is online.
2. Check the station address, then type `/aradio play` within 45 seconds. Audio plays through WoW. The station can see your IP address.
3. Type `/aradio leave` when you’re done. You only need the addon.

## Spotify on your own PC

On Windows 11 x64, start Spotify desktop and play a song. Open `AzerothRadio.exe`, click **Capture Spotify live on this PC**, then type `/aradio local` in WoW. Use `/aradio leave` in WoW and **Stop** in the companion when done. This capture is local to your PC. The in-game test measured about 3.2 seconds of delay.

## Commands

| Command | Action |
| --- | --- |
| `/aradio host URL` | Share a direct HTTP audio feed. |
| `/aradio join CharacterName` | Request a station. |
| `/aradio play` | Play the offered station. |
| `/aradio local` | Play your companion’s local Spotify stream. |
| `/aradio leave` | Stop listening and restore the previous music setting. |
| `/aradio stop` | Stop sharing your station. |
| `/oradio help` | Open the separate Spotify Jam guide. |
