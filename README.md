# Azeroth Listen Along 2.3.0 Preview

Listen together in OctoWoW without a party. Both players need the preview addon. Hosts also need the new Windows companion. Close older companions first.

- [Listener download](https://github.com/heavensfalling/azeroth-listen-along/releases/download/v2.3.0-preview/AzerothListenAlong-2.3.0-preview.zip) includes the addon only.
- [Host download](https://github.com/heavensfalling/azeroth-listen-along/releases/download/v2.3.0-preview/AzerothRadio-2.3.0-preview.zip) includes the addon and companion.

Extract your ZIP. Replace the AzerothListenAlong folder inside Interface/AddOns and restart OctoWoW. Keep one custom chat channel slot free. Open the minimap horn or type /aradio.

**Preview status** — Playback and track changes were verified in the host's WoW client. Two listener characters were simulated. A live test with another player is still pending.

## Host

1. Add your listeners to your character's Friends list. Start OctoWoW with SuperWoW on Windows 11 x64. Play audio you have permission to share in Spotify desktop.
2. Run AzerothRadio.exe from the extracted folder beside its DLL. Confirm hosting and leave the companion open.
3. Click Host, enter a unique room password of 10–24 letters or digits and press Enter. Never reuse an account password.
4. Wait for the hosting message. Share your character name and room password privately with friends.
5. Click Leave to end the session. Stop in the companion also ends capture.

## Join

Click Join, type the host's character name, press Enter, then enter the room password and press Enter. Only the host needs Spotify and the companion. Raise Radio volume if it starts at zero. Use Overlay to move or resize Now Playing from 50% to 200%. Click Leave to disconnect.

## Privacy and bandwidth

The companion sends Spotify audio over outgoing TLS connections to ppng.io, one per listener at about 128 kbit/s plus overhead. It opens no listening port or reverse tunnel. The public relay requires no account or card and can see IP addresses and audio. Availability may vary.

**Playback from the relay to WoW uses unencrypted HTTP.** Someone on the network could intercept or change the audio. The addon uses a password-protected game channel instead of whispers. Room members, other addons, chat logs and the game server may see titles and stream links. Someone with a link could take a listener's slot. Use only with trusted friends.

## Commands

- /aradio opens the controls.
- /aradio host starts a room.
- /aradio join Name joins a host.
- /aradio leave stops hosting or listening.
- /aradio forget clears your cached host password after leaving. Add a host name to clear a listener password.
- /aradio hud move unlocks the overlay. Right-click it to lock.
- /aradio hud reset restores the default layout.
