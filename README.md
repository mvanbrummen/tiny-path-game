# Tiny Paths — Level One (Godot 4 port)

Godot 4.7.2 / GDScript port of the HTML5 game in `../ergo-test/`.
Mechanics, timings, and layout are ported 1:1 from `game.js`.

![Gameplay: Pip walks the bridged path](screenshots/02-gameplay.png)

| Intro | Mid-walk | Level complete |
| --- | --- | --- |
| ![Intro card](screenshots/01-intro.png) | ![Gameplay](screenshots/02-gameplay.png) | ![Win overlay](screenshots/03-win.png) |

## Run

Open the folder in Godot 4.7.2 and press F5, or run:

    Godot_v4.7.2-stable_linux.x86_64 --path /home/mvanbrummen/Downloads/ergo-test-godot

## Controls (same as the original)

- **Left / Right arrows:** move the falling piece
- **Up arrow / X:** rotate clockwise
- **Z:** rotate counter-clockwise
- **Down arrow:** soft drop
- **Space:** hard drop
- **R:** restart the level

Drop both T pieces into the dark gaps so Pip can walk to the house.

## Headless test

    Godot_v4.7.2-stable_linux.x86_64 --headless --path . res://test_scene.tscn

`test_scene.gd` drives a full win sequence and a full fail sequence and
exits with code 0 on success.

## Files

- `main.gd` — all game logic + rendering (ported from `game.js`)
- `game_view.gd` — scaled 480x272 game viewport inside the frame
- `next_preview.gd` — the "next piece" mini preview
- `test_scene.gd` / `test_scene.tscn` — headless logic test
- `screenshot_scene.gd` / `screenshot_scene.tscn` — renders the three README screenshots
- `screenshots/` — the README images (regenerate with the screenshot scene)