# DualSpecBars

A small World of Warcraft: Forever addon that keeps a separate action bar layout for each dual spec group (Primary and Secondary) and swaps it when you change spec.

## How it works

- Whenever you change a slot on your bars, the layout is saved for the active spec about a second later. It is also saved when you log out.
- When you switch spec, the other spec's saved layout is put back.
- The first time you switch to a spec, your current bars are kept and saved for it. Set them up, and from then on each spec has its own bars.

## Commands

| Command | What it does |
| --- | --- |
| `/dsb` | Shows the active spec and how many actions are saved for each |
| `/dsb save` | Saves the current bars for the active spec right away |
| `/dsb restore` | Loads the active spec's saved bars again |
| `/dsb reset` | Forgets both layouts and saves the current bars for this spec |

## Notes

- Restores spells, items, macros (by name), mounts, battle pets and equipment sets. Other action types are left untouched.
- If a spell isn't known on the new spec, it retries twice, then lists what it could not place in chat.
- If you are in combat after switching, the bars load when combat ends.
- Covers action slots 1–120 and 145–180. Slots 121–144 (override and vehicle bars) and the pet bar are not changed.
- Layouts are saved per character.

## Install

Copy the `DualSpecBars` folder into `World of Warcraft/_forever_/Interface/AddOns/`.
