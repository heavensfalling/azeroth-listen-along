# Azeroth Listen Along 1.3.0

Azeroth Listen Along lets any player with the addon host an official Spotify Jam and lets others join by character name without forming a party. Playback takes place in each participant’s Spotify client. The addon requires no companion, API credentials, server, or custom DLL.

## Install

1. Download `AzerothListenAlong.zip` from the GitHub release. Close WoW and extract the archive. Place the entire `AzerothListenAlong` folder in the active client’s `Interface/AddOns` directory.
2. Verify that `Interface/AddOns/AzerothListenAlong/AzerothListenAlong.toc` exists. Start WoW and enable Azeroth Listen Along for the character if needed.
3. Hosts and listeners should both install the latest version. Hosting and joining a Jam remotely require Spotify Premium.

## First launch

The addon shows a welcome screen on the first load with this guide. Click **Open addon** to continue. Type `/oradio help` at any time to see the guide again.

## Listen together

- **Get a Jam invite.** In Spotify desktop, right-click a song or playlist and choose **Start a Jam → Invite → Share link**. On mobile, open the device picker and choose **Start a Jam → Invite → Share link**. Copy the invitation link rather than the link to the song or playlist.
- **Host in WoW.** Type `/oradio`, paste the invite, and click **Host**. Click **Share invite** and press Ctrl+C to copy your `/oradio join CharacterName` command, then send it to your friends. The command asks your addon to return the current Spotify invite. The addon also lists your Jam in your party or raid if you are in one.
- **Listener** — Type `/oradio join HostName` or pick a host from **Party and raid Jams**. Click **Select link**, press Ctrl+C, and open the link in your browser. Open it in Spotify, choose remote listening, and join. A player who just joined the group may wait up to about 25 seconds for an announcement.
- **Playback** — Spotify handles the shared queue, timing, playback controls, and remote audio. Use Spotify or Windows for your own device volume and mute.
- **Finish** — **Leave board** or **Stop hosting** closes your Azeroth Listen Along participation. Leave or end the actual Jam separately in Spotify.

[Spotify’s Jam instructions](https://support.spotify.com/us/article/jam/)

## Commands

| Command | Action |
| --- | --- |
| `/oradio` | Toggle the movable window. |
| `/oradio help` | Reopen the welcome screen. |
| `/oradio show`, `/oradio hide` | Show or hide the window. |
| `/oradio host [invite]` | Publish an invite from the command or the window. |
| `/oradio join PlayerName` | Request a Jam from an online host by character name. |
| `/oradio leave` | Clear your Azeroth Listen Along listener presence. |
| `/oradio stop` | Withdraw your listed invite. |
| `/oradio volume 50`, `/oradio mute` | Directs you to Spotify or Windows volume controls. |
| `/oradio debug` | Print version, addon-chat availability, scope, mode, and message counters. |

## Compatibility and limitations

- Targets the WoW 1.12.1 interface and Lua 5.0 syntax and APIs. It uses `SendAddonMessage` and `CHAT_MSG_ADDON` on PARTY or RAID. Party and raid listings use those addon channels. Direct joins use standard WoW whispers, which appear in chat and require the realm to allow whispers between the characters. Direct joins work without shared party or guild membership.
- Azeroth Listen Along stores the window position. Session links and presence are transient. Hosting, following, and available invites can change after a disconnect or reload. If a board disappears, wait for the host to publish and join again. Spotify manages any continuing audio session.
- The window reports Azeroth Listen Along followers. Spotify shows actual Jam membership, song, artist, and progress. Those details and volume are unavailable in the addon.
- Party and raid listings and presence expire after 80 seconds without an update. Direct joins send one request, with a 12-second timeout. Direct presence clears on explicit leave or stop and may remain stale after a disconnect. The addon rate-limits automatic whisper replies.
- Accepted links use HTTPS on `spotify.link` or `open.spotify.com/socialsession/`. An accepted link can still be expired. Copy a fresh invite from Spotify if it fails.

## Client research

The active install config lists ClassicAPI, Nampower, SuperWoW, UnitXP_SP3, DucielPerf, transmogfix, and WeirdUtils. I inspected the DLL inventory and searched binary strings for audio, Spotify, networking, and addon-chat names. The local AceComm code uses the same legacy addon-chat signature. ClassicAPI’s documented sound interface plays files and sound kits. The published SuperWoW, Nampower, and UnitXP surfaces did not establish a Spotify integration.

The installed `Data/patch-5.mpq` contains a `SoundEntries.dbc` with seven HTTP(S) URLs, including Booty Bay Pirate Radio and its Thematic Tower. Public OctoWoW compatibility notes describe the native minimap radio sending `.radio <n>`; the server then sends `SMSG_PLAY_MUSIC` with a sound-entry ID. That path is appropriate for the realm’s station URLs. Turtle WoW’s Everlook radio and its standalone UI replacement use the same general station model. A Spotify Jam link is an invitation for Spotify clients, with no documented way to treat it as a native station or query its playback from Lua.

Spotify’s developer terms restrict games, synchronization with visual media, and broadcasting from a single source. The addon exchanges the user-supplied official invite. It leaves audio, playback controls, and account authorization inside Spotify’s official Jam.

- [OctoWoW native radio compatibility notes](https://octowow.st/git/grom/benilla-octo/src/branch/main/docs/ADDON_COMPAT.md)
- [ClassicAPI sound reference](https://github.com/brues-code/ClassicAPI/blob/master/docs/api/Sound.md)
- [SuperWoW](https://github.com/balakethelock/SuperWoW), [Nampower](https://github.com/Emyrk/nampower), [UnitXP_SP3](https://github.com/MarcelineVQ/UnitXP_SP3)
- [Everlook Broadcasting Co.](https://www.turtlecraft.gg/radio), [standalone Everlook UI replacement](https://github.com/JeromeM/BetterEverlookBroadcastingCo)
- [Spotify Developer Policy](https://developer.spotify.com/policy)

## Test results

Run the simulated session test from the repository root with `lua5.1 sessions.lua`.

Passed in a mocked WoW session running under Lua 5.1. The welcome screen opens once, remembers dismissal, and can be reopened through Help. Tests also cover generating the host’s share command without sending a message. Tests covered party and raid flows, independent solo hosts, join by name, rejecting a reply from the wrong character, switching between hosts, stopping, and canceling or timing out a request. Live OctoWoW whispers, UI rendering, and Spotify playback still need a live check.

For a live check, keep two characters out of parties. One hosts a Jam, and the other runs `/oradio join HostName`. Verify that the invite appears and opens the correct Jam in Spotify. Reverse roles to check that both players can host.
