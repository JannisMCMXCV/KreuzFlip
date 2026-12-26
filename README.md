# Kreuz-Flip

A minimal puzzle game for iPhone, built with SwiftUI and Metal.

Every tile is black on one side and white on the other. Flip whole rows and columns until the board matches the target picture.

## Controls

| Gesture | Effect |
| --- | --- |
| Swipe across a row or column | Flips the line (free, unlimited) |
| Flick | Spins it 3, 5 or 7 half turns, depending on speed |
| Start between two lines, or use several fingers | Flips several lines at once |
| Swipe with a flat finger or the edge of your hand | Flips all lines under the contact area |
| Long press a tile | **Cross flip**: row and column together, the crossing tile once |

The app itself deliberately contains no instructions.

## Levels

| Size | Levels |
| --- | --- |
| 2×2 | 8 |
| 3×3 | 16 |
| 4×4 | 32 |
| 5×5 | 64 |
| 6×6 | open-ended |

Levels are generated from fixed seeds, so every device gets the same ones, and each is solvable. Every fifth level from 3×3 on is *cross only*.

Cross flips are limited: unlimited on 2×2 and cross-only levels, twice the minimum (at least two) on 3×3, exactly the minimum from 4×4 on. Once used up, they come back after 24 hours.

There is also a **Fidget** mode (2×2 to 10×10) without target or limits.

## Project layout

| File | Content |
| --- | --- |
| `BoardView.swift` | Board, gestures, animation, device tilt |
| `TileShader.metal`, `TileRenderer.swift` | Glass tiles, ray-marched in Metal |
| `Model.swift`, `Levels.swift` | Rules and level generator |
| `Store.swift` | Game state and persistence |
| `ContentView.swift`, `PauseView.swift`, `SheetView.swift` | SwiftUI interface |
| `SegmentDisplay.swift` | Animated seven-segment digits |
| `Haptics.swift` | Core Haptics patterns |
| `Theme.swift`, `WinPatterns.swift` | Themes and win animations |

## Building

Open `KreuzFlip.xcodeproj` in Xcode 27.3 or later and run on a device with iOS 27. Haptics and device tilt only work on real hardware.

## Status

Prototype. Ads and in-app purchases are only simulated, and the leaderboard is local.
