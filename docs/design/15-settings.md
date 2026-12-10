# 15. Setup, health, Settings

- **First launch** shows a setup sheet: Claude plugin (Install; Update while another version is installed), Ghostty access (Allow), Obsidian vault (found, or Choose…), GitHub (`gh` found and signed in, with the account; the fix when it isn't). One rule judges each of the four here and in Settings › Claude alike. It closes itself when the first three are green; GitHub is optional.
- **Settings**: one grouped form per tab, 520 pt wide. Only what works.
  - **General**: open at login, on from the first launch until the user turns it off, the switch reading back what macOS has: while it waits for the user's yes, "macOS waits for your yes in Login Items." with Open Login Items…, and a refusal says why; the vault.
  - **Appearance**: Appearance, System (the default: as macOS is set), Light or Dark, for the whole app (2026-12-10, Co); Theme, Slate (the default) or Synthwave, and under Synthwave its Texture, Film Grain, Scanlines (the default) or None (§12); Faces, Animals (the default) or People (§10); Sections, the page's sections in their order, each its tile and name, a drag onto another moving it there, the row under the drag filled as a drop target, and Reset to Default, off at the default (§4); Sky (None, Top or Top and Bottom, with its strength), Light when it needs you, Light while it works, Lit cards and Frosted cards, each a switch and its strength in 5% steps; Richer marks, a switch (§12).
  - **Projects**, its own size, 680 × 560, as Internet Accounts. On the left the projects, each its color dot, name and "7 tasks · 1 session", Default last; + adds "New Project", − deletes the selected one. On the right the selected one:
    - Name: Return or leaving the field renames it everywhere it's named: every task, file, artifact and session, archived tasks too, its folders, repositories, color and place in the Projects filter, one Undo. A name another project has asks "Merge CDN into Registry?", Merge or Cancel. Default's rename changes only its name.
    - Color; Folders (each with − on hover, the first "Sessions start here", one another project also has "Also in Workloads"; the folder its sessions ran in as a suggestion with Add; Add Folder…, several at once); GitHub repositories (each with −; a field that takes `owner/name` or a GitHub link, Add); and "Now in CDN: 7 open tasks · 1 session · 3 pull requests · 1 file · 2 artifacts".
    - Delete… asks where what names it goes, saying how many open tasks, files, artifacts, sessions and reminders name it: "Move them to" Default or another project (a merge), Delete or Cancel, one Undo.
    - A project chip's context menu has Edit Project…, which opens this tab on it.
  - **Claude**: the plugin's status, Installed only when its version is the app's, else "Version 20.1 installed" with Update; the last hook event.
  - **Ghostty**: the access status.
  - **GitHub**: the account, the last update; Replies and reviews, how far back a mention or a reply shows in Replies and a review asked has its banner, 3 to 30 days.
  - **Slack**: the account, a user token pasted and saved in the Keychain, Remove; the scopes it needs. HQ reads a linked message once to name it, never writes to Slack.
  - **Keys**: every shortcut.

Its decisions, dated: [DESIGN-HISTORY.md, §15](../DESIGN-HISTORY.md).
