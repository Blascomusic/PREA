# PREA

<img src="https://raw.githubusercontent.com/Blascomusic/PREA/main/media/logo.png" alt="PREA logo" width="160">

Your PvP premade companion for World of Warcraft: Forever.

PREA connects PvP players and helps them build groups for Battlegrounds. PREA also gives quality of life tools during the battleground.

Please note that this is coded with the help of AI. I really wanted something to connect people and help them make PvP somewhat easier. 

PREA comes from the french sentence "Petit raid entre amis" that means Small raid between friends. 

## Features

- Queue solo: your class and talent spec are detected, you pick the roles your class can play and your battlegrounds.
- Create your group: choose the battlegrounds, the size of the party, the roles and the classes you want.
- See players and parties of your own level bracket and connect with them
- Filter it by language.
- The battleground of the week is highlighted when active.
- Also shows players and groups from the PvP section of Group Finder, in every language.
- Optional: list your group in Group Finder too.
- Recent players: keep in touch with the last 20 players you grouped with. Add them as friends and build a community! 
- Enemy list in battlegrounds: a health bar in class colour for each player your team sees, with the health left in percent, and who carries your flag. Click a player to target them, or right click to set your focus or call the target in the battleground chat (raid leader and assistants).
- Battleground timers: who holds each base, captures in progress, the flag, and who wins when (Arathi Basin and Darkspear Islands). Graveyards and towers under attack + bosses health in Alterac Valley.
- Missing buffs: in battleground lobby, the buffs you still miss among those the classes of your team can give.
- Calls: one click tells the battleground chat what is under attack or when it's safe. Nothing is sent without a click.
- Alerts when a matching player or group joins the queue. Can be turned off in the options.
- Addon in game language. You can choose in the options the language for the messages sent to other players.

## Install

Put the addon in a folder named `PREA` inside the `Interface/AddOns` folder of World of Warcraft: Forever as any other addon! :).

Type `/prea` or click the minimap button. Right-click that button for a menu. `/preafriends` opens your recent players, and `/preaen` shows or hides the enemy list, `/preatimer` the timers, `/preabuff` your missing buffs, `/preacalls` the call buttons. `/prea status` shows how many PREA users you can reach.

## What PREA sends and stores

PREA has no server, no website tracking and no analytics. It only uses the game's own addon messages.

- **While you are queued**, PREA sends this to other PREA users of your faction, by addon message: your character name (added by the game), class, spec, level, the languages you chose, roles or group needs, playstyle, battlegrounds, and the comment and voice text you typed.
- **When you open the window or refresh**, PREA sends a short request to those users, so they send you their listings. It shows your character name. While PREA is open or you are queued, you are also a member of a hidden chat channel, so that PREA users can find each other.
- Typed text uses the game's logged addon messages. PREA does not send it when your account is muted, and does not show other players' text when your chat is disabled.
- **Do not type personal information** such as a private address or a password in the comment or voice fields. Every PREA user of your faction can read them.
- **On your computer**, PREA saves your settings, the last form you filled in and the last 20 players you grouped with (name, class, level, character ID and time), in the game's SavedVariables folder. This list is never sent to anyone. Delete `PREA.lua` there to erase everything.
- PREA never invites, adds friends, sends messages or lists you without a click. It removes your listing by itself when your group is full, or when you join a group, enter a battleground or log out.
- Players on your `/ignore` list are hidden.

## Feedback

Please open an issue at <https://github.com/Blascomusic/PREA/issues>. Contributions are welcome under the same licence.

You can also reach me on Discord: 274911475544489984 - blascomusic :)

## Licence and credits

PREA is free software under the GNU General Public License, version 3. See `LICENSE.txt`. It comes with no warranty.

PREA contains no code from other addons and no game art files. It displays images and fonts that are already in your game client.

PREA is a community project, not affiliated with or endorsed by Blizzard Entertainment. World of Warcraft and Blizzard Entertainment are trademarks or registered trademarks of Blizzard Entertainment, Inc.
