# Combat design

Starting points for a 100-health brawler at normal walk speed. Playtests decide.

## The three phases

**Startup** (wind-up, can be interrupted), **active** (can hit), **recovery** (can be punished).

| Move | Startup | Active | Recovery to cancel | Damage | Stun | Guard damage |
|---|---|---|---|---|---|---|
| Fast poke | 0.10-0.18 s | 0.06-0.10 | 0.10-0.15 | 4-7 | 0.4-0.5 | 8-12 |
| Combo filler | 0.20-0.30 | 0.08-0.12 | 0.10-0.15 | 8-11 | 0.5-0.6 | 12-18 |
| Ender | 0.25-0.40 | 0.10-0.20 | 0.30-0.45 | 12-16 | launch | 20-30 |
| Heavy or guard breaker | 0.45-0.70 | 0.08-0.12 | 0.35-0.60 | 18-25 | 0.8-1.0 | 40-60 |

People react to something they see in roughly 0.25 s, and network delay adds to that. A move meant to be blocked or parried on sight needs 0.45 s or more of clear wind-up; anything faster has to be predicted.

## Advantage

After a hit or a block, who can act first?

- On hit: positive, so combos link. An ender should push away or knock down and return both to neutral.
- On block: slightly negative for light moves, strongly negative for heavy ones. If a string is safe on block forever, blocking is pointless and fights become mashing.

## Combos

- Three to five hits. Each link keeps the same rhythm so buffered presses feel right (buffer about 0.25 s).
- Give one branch: a light route for safety, a heavy ender for damage or guard break.
- One opening should cost about a fifth to a third of a health bar, never all of it. `Fighter` scales each later hit by 0.85 down to a floor of 0.35.
- Unbroken stun is capped (3 s, then a short escape). It protects against several attackers at once, which no single moveset check can see.

## Defense

- **Block** faces forward only; walking behind someone is an answer to it. The guard meter stops permanent turtling.
- **Parry** is a block raised just before contact (0.18 s), with a cooldown on raising it so tapping does not work. Its reward is a real punish: about 0.9 s of stun on the attacker.
- With high ping a parry window shrinks for the defender. Do not go below 0.15 s, and test at 150 ms.
- Add an escape or dash only with a clear cost or cooldown, or combos stop mattering.

## Why a hit feels weak

| Symptom | Usual cause |
|---|---|
| Feels like hitting air | No hit stop, reaction late, or spark not at the contact point |
| Feels floaty | Recovery and wind-up equally long; no contrast. Wind up slow, strike in 0.05-0.08 s |
| All hits feel the same | Same hit stop and shake everywhere. Light 0.04-0.06 s, ender 0.08, heavy 0.10-0.12 |
| Hit before the sword arrives | `active` starts before the contact pose, or the weapon lags behind the arm |
| Laggy | Swing waits for the server. Predict the swing; confirm only the damage |
| Mushy controls | No buffer, or cancel later than the pose suggests |
| Unreadable in groups | Effects too large or long. Keep light-hit sparks under 0.3 s and inside the character's size |

Sound carries half of an impact: a short whoosh on the swing, a hard transient on contact, a different one for block and parry.
