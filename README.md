[![ContentDB](https://content.luanti.org/packages/wsor4035/minekart/shields/downloads/)](https://content.luanti.org/packages/wsor4035/minekart/)
![Luacheck](https://github.com/TerraQuest-Studios/MineKart/workflows/luacheck/badge.svg)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](https://opensource.org/licenses/MIT)

Kart Game

## About

fun side project to my main game project. licensed under MIT.  
Contributions in advice and PR's welcome

## Links

* [Play in your browser](https://terraqueststudios.net/minekart/)
* [Github](https://github.com/TerraQuest-Studios/minekart)
* [Contentdb](https://content.luanti.org/packages/wsor4035/minekart/)
* [Forums](https://forum.luanti.org/viewtopic.php?t=27295)

## Setup

clone the game and clone submodules

## Tracks

The game starts with a new random track.
`/gen_map` replaces the track with a new random one, and puts everyone at the start.
There are 4 cars on the starting grid. Players start in the ones farthest back, in their own color.
`/gen_map <seed>` makes the same track every time.

The pieces are in `mk_racing_kit`. They are made from [Kenney's Racing Kit](https://kenney.nl/assets/racing-kit)
with `python util/convert_racing_kit.py <extracted kit> mods/mk_racing_kit`.

## FAQ

*there currently are none*