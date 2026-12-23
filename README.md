# DualSpecBars

A small World of Warcraft: Forever addon that keeps a separate action bar layout for each dual spec group (Primary and Secondary) and swaps it when you change spec.

## How it works

- Whenever you change a slot on your bars, the layout is saved for the active spec about a second later. It is also saved when you log out.
- When you switch spec, the other spec's saved layout is put back.
- The first time you switch to a spec, your current bars are kept and saved for it. Set them up, and from then on each spec has its own bars.

## Titan Panel

DualSpecBars adds a Titan Panel plugin (it's a LibDataBroker data source, so other LDB bars work too). Add it from Titan's plugin list: right-click the bar → **Plugins** → **DualSpecBars**.

- The bar shows the active spec by its leading talent tree, for example `Marksmanship`, with that tree's icon.
- Hovering shows both spec groups with their points per tree (`5/31/15`) and which one is active.
- **Left-click** switches to your other spec. It's the normal spec-change cast, so it can't be done in combat, and your bars swap as usual once it finishes.
- **Right-click** lets you rename your specs (for example `Raid` and `PvP`). Leave the name empty to go back to the talent tree's name.

## Commands

| Command | What it does |
| --- | --- |
| `/dsb` | Shows the active spec and how many actions are saved for each |
| `/dsb save` | Saves the current bars for the active spec right away |
| `/dsb restore` | Loads the active spec's saved bars again |
| `/dsb name 1 <name>` / `/dsb name 2 <name>` | Names your Primary / Secondary spec; no name goes back to the talent tree's name |
| `/dsb reset` | Forgets both layouts and saves the current bars for this spec |

## Notes

- Restores spells, items, macros (by name), mounts, battle pets and equipment sets. Other action types are left untouched.
- If a spell isn't known on the new spec, it retries twice, then lists what it could not place in chat.
- If you are in combat after switching, the bars load when combat ends.
- Covers action slots 1–120 and 145–180. Slots 121–144 (override and vehicle bars) and the pet bar are not changed.
- Layouts are saved per character.

## Installation

- **With [WowUp](https://wowup.io):** choose **Get Addons**, then **Install from URL**, and paste `https://github.com/tigertom00/DualSpecBars`. WowUp then keeps it up to date.
- **By hand:** download the zip of the [latest release](https://github.com/tigertom00/DualSpecBars/releases/latest) and unpack it in `World of Warcraft/_forever_/Interface/AddOns/`.

Restart the game if it's running, as it only finds new addons when it starts.
