# Design rules

The rules BlitzClean follows today. When a user request changes one, edit the rule here and add a dated entry
explaining why to [DESIGN-HISTORY.md](DESIGN-HISTORY.md). Never leave two rules that disagree.

## Principles

- Every page is a list on the left and the selected item's details on the right. The list answers "what is
  there"; the details answer "what is it, and what can I do".
- Say what is wrong and offer the one action that fixes it.
- Show each fact once. If the row says it, the details do not repeat it as a sentence.
- Promise only what an action will do. Show what it actually did, measured afterwards.
- Leave out what does not apply: no empty sections, no zero values, no "all good" badges.
- No layout shifts: rescans keep the last result on screen and swap in once; rows keep their order; selection
  never changes weight or size.

## Words

- Delete text people can act without. A subtitle has to change what someone does.
- One word per idea: **Delete** is permanent, **Move to Trash** is not, **Remove** is for Git worktrees,
  **Unfreeze** resumes a stopped app, **Stop** ends a project or session, **Quit** ends an app. The disk is
  **Storage**; what is left is **free**.
- Buttons name the action and, when it helps, the amount: "Free up to 12 GB", "Move 4 to Trash". Never "OK".
  An action that asks first ends in "…".
- Sentence case, no all caps, no small labels above titles. Never join facts with "·" or "|": use a column, a
  comma or a second sentence.
- Explain without internals: "The app or terminal that started it has closed", not "detached" or "orphaned".
- A control that cannot work says why, next to it or on hover.
- Sizes: `ByteText.full` in lists and details (one decimal from 1 GB), `ByteText.compact` in sentences.

## Look

- One flat dark canvas and one slightly lighter sidebar. No cards, gradients, glows, shadows or decorative
  icons; only the confirmation floats. Space groups things; a hairline separates only the main columns.
- System font through `BlitzType`. Monospace only for text a machine reads, such as a start command. Numbers
  use monospaced digits and align right under their column title.
- Color means something: mint is the one recommended button and controls that are on; amber and red are states
  that need attention. Normal values are gray. The drive bar is the one categorical chart (`DriveGroup.color`).
- `BlitzStatusTone` is the only status type. CPU tone follows `MenuBarTones.cpu`; disk tone follows the 30 GB
  reserve in `DiskSpacePolicy`.
- Real app icons and project logos where they exist. `BlitzIconTile` is the neutral fallback.

## Components

- `BlitzListDetail`: the page layout. `BlitzListRow` is one selectable row; the whole row is clickable and the
  up and down arrows move the selection (`blitzArrowKeys`). `BlitzColumn` keeps values under their titles.
  Lists hide the scroll bar, because an always-visible one moves values away from their titles.
- Details: `BlitzDetailHeader`, `BlitzFacts` for name and value pairs, `BlitzDetailButton` for actions,
  `BlitzDetailToggle` for choices, `BlitzDetailNote` for a sentence. Less common actions go in one "More" menu.
- Buttons: `.blitzButton(.accent | .secondary | .quiet)`. At most one `.accent` per view.
- Choices: `BlitzSegmentedPicker`, `BlitzSwitchStyle`, `BlitzCheckboxStyle`, `BlitzSearchField`.
- State: `BlitzStatusBadge` is colored words beside a name, for exceptions only. `BlitzStatusLine` is a result.
- Charts: `ResourcePlot` for history (straight lines, square latest-value mark), `SegmentedBar` for what fills
  the drive, `BlitzMeter` for a share in the menu bar panel.
- `BlitzConfirmation` for permanent or bulk actions: a floating card at the bottom of the page with a title,
  the items and sizes, one note, Cancel and a red button. Callers write "name · size" lines, a blank line, then
  the note; the separator is parsed and never shown. Stopping or pausing one thing runs immediately.

## Pages

- **Sidebar**: Apps, Projects, Storage (⌘1–⌘3) and Settings (⌘,). One line each, with one value: frozen apps,
  running agents, free space, permissions to allow.
- **Apps**: apps, AI sessions and project tools with CPU and memory. Rows that need the user stay on top. The
  first row is This Mac; its details list what to fix, worst first (`MacProblems.order`), then memory and CPU
  history. Only problems that are urgent count in "to fix"; things merely worth doing are listed without a
  count. Processes and Background are the other two lists on this page.
- **Projects**: Git repositories, other folders, processes left running by closed apps, and saved projects. A
  repository with one worktree in use is one row; with more, each worktree is a row below it. All AI agents
  says whether another one fits in memory.
- **Storage**: Usage groups what fills the drive and expands in place. Browse walks folders and ranks the
  largest files. Clean up lists each kind of reclaimable data with its size, and the removal log.
- **Settings**: permissions still missing, then the options.
- **Menu bar panel**: memory, CPU and storage; the worst problem with the one button that helps, or nothing;
  the three largest memory users; other drives; Open BlitzClean. Emergency controls and Quit are in its menu.
- **Menu bar**: the app icon, then the chosen readings. A dot on the icon is amber or red while memory is at
  risk and mint while an update is ready. The dev build shows only its icon and DEV while the released app runs.
- **Updates**: Sparkle checks quietly at launch and once a day, and installs on quit. A found update shows as
  the menu bar dot and a button in the panel; it never opens a window by itself.

## Safety

- Every removal passes `RemovalGate`; every signal re-checks the process identity. Failure to read state means
  do nothing and say why.
- Caches and rebuildable data may be deleted after one confirmation; personal files go to the Trash with Undo.
- "Remove anyway" on a worktree accepts losing local files. It never bypasses a worktree that is in use, kept
  running, or not on a branch.

## Verification

Inspect changed screens in the running app (`./script/build_and_run.sh`), at compact and standard sizes, with
loading, empty, long-name and busy states. `BLITZCLEAN_DESIGN_DIR=<dir> swift test --filter DesignRenderTests`
writes offscreen screenshots of real machine data; do not publish them. A successful build is not visual
acceptance.
