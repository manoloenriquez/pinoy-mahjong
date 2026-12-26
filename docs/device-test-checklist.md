# Physical-device multiplayer checklist

The loopback tests prove the protocol in-process. This pass covers what only
real radios can: discovery, the Local Network permission prompt, real
disconnects, and backgrounding. Run it before any TestFlight build that
includes Host/Join. Two devices are the minimum; four is the full table.

Devices: ____________________  Build: ________  Date: ________

## Setup

- [ ] Every device is on the same Wi-Fi, or Wi-Fi and Bluetooth are both on.
- [ ] Fresh install on at least one device (so the permission prompt appears).
- [ ] Each device has a distinct name entered on the main menu.

## Discovery and join

- [ ] Host taps **Host**. The Local Network prompt appears on first use and
      explains why ("find friends nearby and play together. No internet connection is used.").
- [ ] Each joiner taps **Join** and sees the host within ~10 s.
- [ ] Joiner taps the host; the roster shows on every device within ~5 s,
      with the right names in the right seats (host is always East).
- [ ] A joiner that backs out disappears from the host's roster.
- [ ] The host starts with fewer than four humans; bots fill the empty seats
      and every device renders its own player at the bottom.

## Play a full hand

- [ ] Discards, claims, kangs, and flowers animate on every device in the
      same order. Nobody sees a "Waiting for …" chip stuck for more than a
      few seconds.
- [ ] A human claim on one device is refused for another device's seat
      (nothing to do here but note that only your own seat's prompts appear).
- [ ] The result sheet shows the same winner, ambitions, and markers on all
      devices. Peers see "Waiting for host…"; only the host has **Next Hand**.
- [ ] The host's **End Game** on the result sheet asks for confirmation.

## Disconnects

- [ ] Force-quit a **peer** mid-hand. Within a few seconds every remaining
      device shows a banner and the hand
      continues with the bot playing that seat ("<name> left — a bot plays
      their seat").
- [ ] Force-quit the **host** mid-hand. Every peer gets the "Game over"
      alert ("Lost connection to <host>'s table…") and returns to the menu on OK.
- [ ] Background a **peer** (swipe home). It leaves the table: the other
      devices see the bot-takeover banner, and the backgrounded device is on
      the main menu when brought back.
- [ ] Background the **host**. Peers get the "The host left the table."
      alert; the host is on the main menu when brought back.
- [ ] Pull down Control Center briefly on any device: nothing happens to the
      game (`.inactive` is deliberately ignored).

## Permission and failure paths (build 1.0 (2) additions)

- [ ] Settings → Privacy & Security → Local Network → turn Pinoy Mahjong
      **off**, then open Host and Join. Both show "Pinoy Mahjong can't look
      for nearby players" with **Open Settings**, not an endless spinner.
      (If iOS does not report the failure, note how long the spinner runs.)
- [ ] Joiner taps a host, then the host walks out of range or force-quits
      before accepting: within ~25 s the joiner returns to the list with
      "<host> didn't answer…" or "Couldn't connect to <host>…".
- [ ] A build older than 1.0 (2) and this build: the host refuses the joiner
      with the "Different app versions" message (protocol v2 vs v3).

## Additions after build 1.0 (5)

- [ ] While everyone waits on one slow player, screens stay on (no auto-lock)
      in the lobby and at the table; after leaving, auto-lock works again.
- [ ] The host taps **End Game** while peers are on the result sheet: each
      peer's sheet stays up and says the game is over, with no Next Hand.
- [ ] A joiner whose name is a long run of emoji can host and join.
- [ ] Walk one device to the edge of range for a few seconds and back without
      disconnecting: play continues within about ten seconds.

## Sanity

- [ ] Airplane mode on a joiner mid-lobby: host's roster drops them.
- [ ] Two different app builds: the older one sees "Different app versions —
      update Pinoy Mahjong on both devices."
- [ ] After the session, the solo **Resume** on each device still points to
      the solo game that was there before (multiplayer never overwrites it).

Notes / defects found:

```
```
