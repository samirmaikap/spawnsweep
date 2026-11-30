# SpawnSweep — Design Guidelines

## Design intent

**A calm, precise macOS utility that makes a busy development workspace feel under control.**

The interface should feel premium through proportion, spacing, material, and care. Warm orange, soft daylight surfaces, and a sculpted moon establish the identity. Detailed resource information stays clear and practical.

Reference mockups (2x PNGs): `~/Downloads/SpawnSweep UI Images/` — 01-sessions … 11-welcome-setup, session-*, worktree-detail, storage-*, resources-*, dialog-*, menu-bar-companion. Mockup data is illustrative; the app shows real data.

## 1. Color

Light only. The window and the menu bar popover always use the light appearance, whatever macOS is set to. There is no dark appearance and no appearance setting.

| Role | Hex |
|---|---|
| Background, top / bottom | `#FBF6F0` / `#F6EEE6` |
| Background glows 1 / 2 / 3 | `#FFD6BC` / `#FFE9C9` / `#F6D3CC` |
| Primary text | `#3A2A20` |
| Secondary text | `#6F5A4C` |
| Dividers / borders | `#EADFD4` |
| Accent: button fill, white text | `#CC4A0E` |
| Bright accent: dots and bars, never under text | `#F0661A` |
| Accent text / accent fill | `#B33F0B` / `#FFE2CC` |
| Lilac text / fill: to review | `#5B4B9A` / `#EAE4F7` |
| Keep text / tint: protected, neutral chips | `#6F6258` / `#F2EAE2` |
| Rose text / fill / button: security | `#9E3527` / `#FBE3DF` / `#B83A2B` |
| Clay shadow | `#9A6A48` at 18% |

Use the accent for the main next step, enabled switches, and selected controls. Keep large areas neutral. Whenever the orange appears as text or a small glyph, use accent text (`Theme.accentText`). Primary text, secondary text, and white on the accent each read at 4.5:1 or more against the surface they sit on.

Status: Active = neutral tint + dot + "Active" in accent text. Idle = neutral badge with elapsed time. Ended with running resources = orange-tinted badge. Pinned = neutral badge with pin icon. Warning = soft rose surface with explanation. Destructive = solid rose at the final confirmation. Color always accompanies a label or icon.

## 2. Typography

SF Pro (system font); SF Mono for ports, commands, commit hashes, paths.

| Role | Size | Weight |
|---|---:|---|
| Main page heading | 28–30 pt | Medium |
| Hero heading | 26–34 pt | Medium |
| Dialog heading | 23–25 pt | Medium |
| Prominent figure on a card | 24–28 pt | Medium |
| Section heading | 15 pt | Semibold |
| Row name / row detail | 14 pt / 12 pt | Medium / Regular |
| Body and controls | 12–13 pt | Regular |
| Metadata and badges | 11–12 pt | Regular |

Tighter tracking for large headings. Tabular numerals for values. Never shrink text to fit.

## 3. Layout and spacing

4 pt scale: 4, 8, 12, 16, 24, 32, 48. Sidebar 248, floating 10 pt in from the window edges. Page inset 60 top, 22 left, 32 right. Between sections 22. Card padding 18. Rows 11 vertical padding. Icon–label gap 12. Align headings, panels, lists to one left edge; values and row actions consistently on the right. Two columns for comparable items; one column for settings, activity, detailed lists.

## 4. Glass and surfaces

Clay with Liquid Glass. Large cards (panels, heroes) are glass with a broad, soft, low-contrast clay shadow under them; hero cards add a warm peach tint. Glass is `glassEffect` on macOS 26 and later, `.regularMaterial` under the fill at 60% on macOS 14 and 15, and solid white at 85% with Reduce Transparency. A dialog or the command palette dims the window with black at 22% and blurs nothing; with Reduce Transparency the dialog card gets a solid backing, so the page can't show through it. Never glass inside glass: what sits inside a card or the menu bar popover is solid. Lists are rows on one glass card with hairlines between them; only quick-win, step and tool cards stand in a grid. Soft peach glows on the canvas give the glass color to pick up. Support Increase Contrast.

Radius: dialog 28, hero card 26, bottom bar 24, list and grid cards 22, stat cards 18, inputs 12. Buttons, badges and chips are capsules.

## 5. The moon motif

Sculpted warm apricot moon, prominent on Home, smaller in onboarding and menu bar companion. Decorative only — never a gauge or score.

## 6. Navigation and page patterns

The sidebar is a floating glass panel. Top to bottom:

| Group | Pages |
|---|---|
| Overview | Home, This Mac |
| Clean up | Storage, Recycle bin |
| Automate | Autopilot, Connections |
| Trust | Safety, Activity |

Settings is pinned at the bottom. Above it, the storage panel: free space, a bar of what's used with the part that can be freed, and a caption with both figures; the used part turns bright orange under 10% free, and a click opens Home. Sections scroll when the window is short. Item tiles are neutral; the selected item has an orange-tinted tile on a white plate. Counts: Home, sessions that need attention (orange tint); Recycle bin, items in it (neutral); Safety, open tunnels (solid rose). Onboarding reachable from setup/settings. ⌘K finds a project, port, session or page.

- Every page: a plain title and one factual line, its actions at the right, and the way back above the title on a page opened from another. No footer: ⌘R rescans, Home has Scan, and ⌘K finds Welcome & setup.
- This Mac, Junk, Large & old files, Space Lens: two gauge cards and a card per tool; rows with a bar below that adds up what would go and holds the one main action; Space Lens's moons beside the list that ticks them.
- Home: tunnels, the space that can be freed, then what's running and what's idle; owner, project, state, ports, memory, and the action to stop. Idle holds what finished sessions left and booted simulators no session owns; Running now holds everything else, so nothing running is missing. A session opens its detail page; right-click a row to protect its port. A Docker stack is one unit.
- Storage: one section each for worktrees (filter chips, Recycle and Slim All), build output, leftover branches, unused simulators and AI app storage; long lists fold. Explain exactly what slimming preserves.
- Recycle bin: branch, saved commit, removal date, time remaining, Restore.
- Autopilot: trigger, scope, action, dry-run status visible; budgets in their own section.
- Connections: status and setup steps; distinguish observing sessions from installing cleanup hooks.
- Safety: public tunnels, env-file locations, protected resources. Never display secret values.
- Activity: newest first, a card per day; what changed and which recovery actions exist, in a menu when there are more than two.
- Menu bar popover: Home in brief. Open tunnels first, then the storage panel's title and bar, three figures (Running, Idle, Can be freed) and up to three of Home's rows, with Stop only on idle ones and "Protected" where nothing may be stopped. Free Up Space is its one primary; Stop All Idle and Open SpawnSweep sit under it.

## 7. Components

One role per button: one solid orange primary per screen; an orange-tinted action capsule with an icon for row actions that change something, such as Stop, Shut Down, Stop All Idle, Restore, Remove and Slim; a quiet glass capsule for secondary actions and any action on an active session; solid rose for security actions such as Stop Tunnel and for confirming a permanent delete. Navigation = minimal chrome. Labels are Title Case: Review Cleanup, Free Port, Stop Stack, Slim All, Restore, Push & Remove….

Resource rows: Icon → name → ownership/context → value → action. Switches for persistent preferences, buttons for immediate actions. SF Symbols, restrained outline style.

## 8. Interaction and safety

Every resource-changing action begins with a preview: resources affected, operation, what stays untouched, interruption/data-loss consequences, a specific confirm button. A sweep (Stop All Idle) takes only what Idle lists, so open, active and pinned sessions and protected ports stay out of it. A simulator no session owns is offered unticked while an agent runs, in any folder (one built into an editor, or Copilot CLI, isn't seen), or for 30 minutes after it boots. Worktree removal shows uncommitted changes and merge/push status; verify a required push before removal, else keep the worktree. **Restore** for files, **Relaunch** for stopped processes, **Undo** only for truly reversible actions. In the menu bar, one click opens the relevant review.

## 9. Motion and feedback

Hover/press 100–150 ms; popover/dialog 150–220 ms; expanding details 180–240 ms. Honor Reduce Motion; no looping decoration. Progress state during cleanup, then a specific result ("Stopped 6 resources. Freed 2.4 GB of memory."). Partial failures stay visible with retry and explanation.

## 10. Voice

Calm precision. "2 finished sessions still have resources running." "Your code and local changes stay in place." "This worktree has 2 commits that haven't been pushed." "Nothing changed. Review this dry run." No vague promises, alarm, or claims that stopping preserves live state.

## Quality standard

Purpose and next action obvious; ownership and protection visible; technical details readable; keyboard navigation and focus; light appearance only, reduced transparency, increased contrast; destructive actions explain consequences; empty, loading, error, success and partial-success states designed.
