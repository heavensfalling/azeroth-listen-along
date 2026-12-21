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
