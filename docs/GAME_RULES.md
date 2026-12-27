# Pinoy Mahjong — Canonical Rules

This is the exact game the app implements. The engine (`MahjongKit/Sources/
MahjongCore`) is the only place these rules live; every value that varies by
table is data in `RuleSet.standard`. If this document and the engine ever
disagree, the engine is wrong or this document is stale — fix one of them in
the same change.

Filipino mahjong is played many ways. Where tables differ, the app keeps the
version listed under [House rules](#house-rules).

## 1. Tiles

144 tiles:

| Group | Tiles | Copies | Count |
| --- | --- | --- | --- |
| Balls (dots, *bilog*) | 1–9 | 4 each | 36 |
| Sticks (bamboo) | 1–9 | 4 each | 36 |
| Characters (*crak*, 萬) | 1–9 | 4 each | 36 |
| Flowers | every wind, dragon, flower and season tile | — | 36 |

All 36 non-suit tiles are treated identically as **Flowers**: they are never
part of a playing hand, they are only counted. (In this variant winds and
dragons are not played as honour sets.)

Engine: `Tile`, `Wall.standard`. The shuffle is a seeded Fisher–Yates, so the
same seed always produces the same wall.

## 2. Seats, dealer and turn order

- Four seats: East, South, West, North. Play passes East → South → West →
  North (`Seat.next`).
- The first dealer is chosen by a seeded two-dice roll counted from East
  (total 5 wraps back to East).
- The dealer (*máno*) keeps the deal after winning **and** after a drawn hand.
  When anyone else wins, the deal passes to the next seat.
- The round wind is East for the first four passes of the deal, then South,
  West, North, and wraps back to East after sixteen. A session has no fixed
  end; players stop when they like.

Engine: `GameState.newGame`, `HandRotation`.

## 3. Dealing and flowers

- Everyone receives 16 tiles; the dealer takes a 17th and discards first
  without drawing.
- Any Flower in a dealt hand is set aside face-up, counted, and replaced from
  the **back** of the wall (dealer first, then in turn order) until no hand
  holds a Flower.
- During play, a Flower drawn from the wall is set aside the same way and
  replaced from the back of the wall, repeatedly, until a suit tile arrives.

There is no separately counted dead wall: replacement tiles simply come from
the back end of the same wall.

## 4. A turn

1. **Draw** one tile from the front of the wall (automatic in the app).
2. Optionally declare **Kang** (see §6) or **Win** (§7).
3. **Discard** one tile face-up.

After a discard the other three players may claim it (§5). If nobody does,
the tile stays in the discarder's river and the next seat draws.

## 5. Claiming a discard

Each of the three other players answers every discard: pass, or one legal
claim.

| Claim | Who may claim | Needs in hand | Result |
| --- | --- | --- | --- |
| **Win** | anyone | the discard completes a winning hand | hand ends |
| **Kang** | anyone | three copies of the discard | exposed four-of-a-kind, replacement draw, then discard |
| **Pung** | anyone | two copies of the discard | exposed triple, then discard |
| **Chow** | only the next seat after the discarder | two tiles that make a run with it | exposed run, then discard |

**Priority:** Win beats Pung/Kang, which beats Chow. If two or more players
claim a Win on the same tile, the player nearest after the discarder in turn
order wins it. Only three other copies of a tile exist, so at most one Pung or
Kang claim is possible. A claimant who is outranked is told so in the app.

Turn order skips to whoever claimed: after a Pung or Kang the claimant
discards and play continues from them. If the claim itself completed the hand
(the player chose Pung or Chow where Win was also possible), they may declare
Win instead of discarding. It scores as a tódas with that set exposed, so
claiming Win outright is never worse and also keeps Win's priority.

Engine: `Reducer.legalClaims`, `Reducer.resolveClaims`.

## 6. Kang (four of a kind)

- **Concealed kang:** four identical tiles all from your own draws. Declared
  on your turn; shown to other players as four face-down tiles. It does not
  count as exposed.
- **Claimed kang:** three in hand plus another player's discard. Exposed.
- **Upgrade to kang:** on your turn, add the fourth tile to a Pung you already
  exposed. Before it completes, the other players may **rob** it: anyone whose
  hand that fourth tile would complete may win on it (*robbed kang*). Only Win
  or Pass is possible in that window.
- Every kang draws a replacement tile from the back of the wall, so a hand
  with kangs holds one extra tile per kang.
- **No kang on an empty wall.** A kang is only legal while at least one tile is
  left to replace it. (Fixed in this release: previously the app allowed it
  and the hand ended as a draw.)

## 7. Winning

A winning hand is exactly **five sets plus one pair** — 17 tiles, plus one
extra tile per kang. Sets are:

- **Chow** — a run of three consecutive tiles in one suit (e.g. 4-5-6 Sticks).
- **Pung** — three identical tiles.
- **Kang** — four identical tiles (counts as one set).

The pair (*eyes*) is two identical tiles. Exposed sets count toward the five.

Ways to win:

| Win | Filipino term | How |
| --- | --- | --- |
| Self-draw | **Búnot** | complete the hand with a tile you drew (including a replacement tile after a Flower or Kang, and a dealer's dealt-complete hand) |
| Off a discard | **Tódas** | claim another player's discard as Win |
| Robbed kang | — | take the fourth tile of another player's Pung upgrade |

There are no special non-standard hands (no seven pairs, no thirteen orphans)
in this ruleset.

Engine: `WinDetector` (shape), `Reducer` (win types).

## 8. Scoring

Scoring counts **markers** only (no money, no payout table). Each win scores
every item that applies, and the items stack:

| Item | Markers | Applies when |
| --- | --- | --- |
| Tódas | 1 | won off a discard |
| Búnot | 2 | self-drawn win |
| Robbed kang | 1 | won by robbing a kang upgrade |
| All Chow | +1 | all five sets are runs |
| All Pung | +1 | all five sets are pungs or kangs |
| All Up | +1 | no set was exposed by claiming (concealed kangs allowed) |
| Escalera | +1 | 1-2-3, 4-5-6 and 7-8-9 runs all in one suit |
| No Flower | +1 | the winner collected no Flowers this hand |

When a hand can be read more than one way (for example 1-1-1 2-2-2 3-3-3 as
three pungs or as three 1-2-3 runs), the app scores the reading worth the most
markers. (Fixed in this release: it previously always read triples first.)

The winner's markers are added to their session total. Nobody loses markers;
the scoreboard is a running count of markers won.

Engine: `Ambitions`, `Scoring`, `RuleSet.standard.ambitionMarkers`.

## 9. End of a hand

- A hand ends immediately on a declared Win.
- If a player must draw (or needs a replacement tile) and the wall is empty,
  the hand is a **draw**: no markers, the dealer keeps the deal.
- The last discard of the wall can still be claimed (Win, Pung, Kang is not
  possible — see §6, or Chow).

## House rules

Decided on 27 December 2026, at the owner's request, after comparing the app
with five published accounts of Filipino mahjong (listed below). There is no
official rulebook. No rule changed for 1.0.

| Choice in this app | What the sources say |
| --- | --- |
| **Winds and dragons are Flowers** (36 in all) | All agree. |
| **No dead wall:** replacements come from the back of the wall, and play runs to the last tile | Agrees. The "flower wall" is the back end of the same wall, and a hand is drawn when the tiles run out. |
| **The dealer stays** after winning, otherwise the deal passes to the next seat | Most agree. Two have the last winner start the next hand. None says what happens after a draw; the app keeps the dealer. |
| **Búnot 2, tódas 1** | Agrees with the jai-alái count (one marker for a win, two for búnot) and with búnot paying double. |
| **All Up can apply to a tódas win** | "None of your tiles are declared" before the win; the app follows that. |
| **A Kang counts as a Pung** for All Pung | Agrees. |
| **Pung and Chow on the last discard** are allowed | Not covered. |
| **You may win on a tile you discarded earlier** | None mentions a restriction. |
| **A dealt-complete dealer hand** scores as Búnot (2) | Some add a bonus (*bisaklat*). |
| **Every ambition is +1** | A simplification. Most pay more for Escalera than for All Chow, All Pung or All Up, but the amounts differ. |
| **Markers only, nobody pays** | Tables usually play for money, with the discarder paying double. The app has no betting, on purpose. |

Not in 1.0: **siete pares** (seven pairs plus a set), flush, before the fifth,
thirteen flowers, wait bonuses (single, back to back, *paningit*), all down,
instant Kang payments, jokers, the jai-alái pot and dice doubles.

**Siete pares is the first rule to add after 1.0:** every source below lists it
as a second winning shape. It was left out of 1.0 because it changes win
detection, claims, scoring, the bots, the coach, the lessons and the nearby-play
protocol version together. The in-app glossary says it does not win here.

Sources: [Mahjong Pros](https://mahjongpros.com/blogs/mahjong-rules-and-scoring-tables/official-filipino-mahjong-rules),
[Mahjongero](https://mahjongero.com/2020/09/26/mahjong-as-we-play-it/),
[Mahjong Tayo](https://www.mahjongtayo.com/filipino-mahjong-scoring),
[How to Play Filipino Mahjong (2010)](https://gingsbrain.blogspot.com/2010/10/how-to-play-filipino-mahjong.html),
[Pinoy Mahjong guide](https://pinoy-mahjong.pages.dev/how-to-play-filipino-mahjong).
