# AGENTS.md

**Single source of truth for coding agents** (`Codex`, Claude Code, Cursor, Copilot, Aider, etc.).  
Takes precedence over `README.md`, `.github/copilot-instructions.md`, and similar instruction files.

## Orchestration Contract
This file codifies project rules, boundaries, workflows, and repeatable skills. If same correction repeats, formalize it here instead of re-prompting it.

## Project Overview
`SYM-Lite` is macOS-only, root-run zsh workflow for executing approved software and management actions through one swiftDialog-driven experience. Primary artifact: `SYM-Lite.zsh`. Supported operation modes: **interactive** (default) and **silent**. Scope limited to Installomator labels, Jamf policy triggers, and approved Homebrew items.

## Key Commands
- Validate syntax after every Zsh edit: `zsh -n SYM-Lite.zsh`
- Inspect current script version: `rg -n '^scriptVersion=' SYM-Lite.zsh`
- Run Installomator label parser regression tests (temp fixtures only; no host mutation): `zsh tests/installomator-label-parser.zsh`
- Inspect current item inventories: `rg -n '^(installomatorLabels|jamfPolicyItems|homebrewItems)=\(' SYM-Lite.zsh`
- Find every version reference before bump: `rg -n '<old version>' -g '!.git' .`
- Review canonical runtime docs before behavior edits: `sed -n '1,240p' AGENTS.md`

## Agent Workflow
- Confirm this file is loaded before starting session.
- Default user-facing communication mode: `$caveman full`, except for security warnings, irreversible actions, or clear user confusion.
- Treat context like scalpel, not net; provide only files, lines, and examples needed.
- Use surgical edits; reference exact functions, arrays, or config blocks instead of pasting large sections.
- After any edit to `SYM-Lite.zsh`, run `zsh -n` immediately.
- For behavior changes, inspect affected paths end-to-end: pre-flight, selection parsing, execution, completion, restart.
- Keep interactive and silent behavior distinct; do not let GUI-only assumptions leak into silent flow.
- Use codified skills when they fit instead of re-describing workflow.
- Prefer batching related work into one well-scoped change.

## Skills
Invoke relevant skill name during planning.

### Add New Executable Item Skill
1. Start from matching array format in `installomatorLabels`, `jamfPolicyItems`, or `homebrewItems`.
2. Keep item list sorted case-insensitively by full Display Name (e.g., "OpenAI ChatGPT Codex" under O, not C) because UI merges and sorts groups together.
3. Set real `validationPath`; skip logic and Inspect Mode completion depend on it.
4. Validate affected parsing and execution flow in `SYM-Lite.zsh`.
5. Update `README.md` if user-visible configuration or behavior changed.
6. Add item to `HISTORY` and matching `CHANGELOG.md` entry.

### Runtime Flow Change Skill
1. Identify all touched functions with `rg`.
2. Make minimal surgical edits only.
3. Run `zsh -n SYM-Lite.zsh` immediately after edit.
4. Re-check pre-flight, selection, execution, and completion branches affected by change.
5. Update docs when runtime assumptions or operator workflow changed.

### Release Prep Skill
1. Keep `scriptVersion`, `CHANGELOG.md`, and released behavior aligned.
2. Version bump also updates `README.md` title (`# SYM-Lite (x.y.z)`) and footer (`**Version:** x.y.z`); `SECURITY.md` "Current stable/beta reference" tracks latest published release, so bump it only during release prep.
3. Update only files explicitly in scope.
4. Re-check syntax, regression tests, and release-facing docs.
5. Keep `SYM-Lite.zsh` `HISTORY` section limited to current in-development version only.

## Boundaries
**Always allowed without asking**
- Read any repository file.
- Run `zsh -n SYM-Lite.zsh`.
- Run `zsh tests/installomator-label-parser.zsh`.
- Make small targeted doc or script edits that follow rules below.
- Inspect arrays, functions, and logs referenced in code without executing live install workflows.

**Ask before doing**
- Add new production dependencies.
- Run commands that can install software, trigger Jamf policies, update Homebrew metadata, or otherwise mutate host state outside repo.
- Change default operation mode, parameter semantics, logging contract, or restart behavior.
- Rebuild release notes or prepare release versioning not explicitly requested.
- Run `.deploySYMLite.zsh` (local, gitignored; writes `VERSION.txt`, signs and pushes commit, force-pushes tag, creates draft GitHub release).

**Never do**
- Hardcode secrets, tokens, org-private endpoints, or credentials.
- Modify files outside current task scope without approval.
- Add arbitrary package workflows beyond Jamf triggers, Installomator labels, or explicitly configured Homebrew packages. Only exception: gated Command Line Tools bootstrap for Homebrew `git` (like `dialogCheck()` bootstrapping swiftDialog).
- Break macOS-only or root-run assumptions by accident.

## Source of Truth
When files disagree, prefer:
1. `SYM-Lite.zsh` for implemented behavior, defaults, dependencies, and runtime flow.
2. `AGENTS.md` for agent workflow, boundaries, and validation expectations.
3. `README.md`, `CHANGELOG.md`, and `SECURITY.md` for current operator and release documentation.
4. `.github/copilot-instructions.md` for supplemental agent guidance when consistent with this file.

## Mission and Scope
Mission: give operators one lean swiftDialog workflow to run approved developer setup and management actions on macOS with clear progress, logging, and completion status.

In scope:
- swiftDialog-driven selection and Inspect Mode execution UX
- Installomator label execution
- Jamf policy trigger execution
- approved Homebrew formula and cask execution
- Command Line Tools bootstrap as Homebrew `git` prerequisite only (not a general package workflow)
- path-based validation, logging, completion reporting, and restart prompts

Out of scope:
- non-macOS support
- non-root execution as primary runtime model
- enrollment, inventory collection strategy, or broad device orchestration
- arbitrary package pipelines outside configured Jamf, Installomator, and Homebrew items

## Implementation Priorities
1. Preserve single-script architecture in `SYM-Lite.zsh`.
2. Keep interactive workflow reliable for logged-in GUI users.
3. Keep silent workflow automation-friendly and non-blocking.
4. Favor safe incremental changes over broad refactors.
5. Keep docs aligned with user-visible behavior and environment assumptions.

## Key Files
- `SYM-Lite.zsh`: single entrypoint; runtime parameters, arrays, pre-flight, selection UI, Inspect Mode, execution engine, completion and restart flow
- `README.md`: operator-facing usage, configuration, and behavior guide
- `CHANGELOG.md`: canonical long-term release history
- `SECURITY.md`: security policy and reporting process
- `tests/installomator-label-parser.zsh`: regression tests; extracts `parseInstallomatorItem`, `getAvailableInstallomatorLabels`, and `normalizeInstallomatorLabels` from `SYM-Lite.zsh` (stubs logging and `validateInstallomatorOwnership`) and runs them against temp Installomator fixtures
- `.github/workflows/security-scan.yml`: Semgrep, Gitleaks, `zsh -n`, regression tests, and ShellCheck automation
- `VERSION.txt`, `.deploySYMLite.zsh`: local-only (gitignored) release tooling
- `.github/copilot-instructions.md`: secondary agent instructions; do not let it override this file

## Current Runtime Hotspots
- `dialogCheck()` always runs in pre-flight and can auto-install or update swiftDialog from GitHub; blocked network breaks bootstrap.
- Installomator availability is optional for each run; missing or unparsable Installomator filters those labels instead of aborting Jamf or Homebrew execution.
- `validateInstallomatorOwnership()` walks `organizationInstallomatorFile` up to `/` (root-owned, no group/other write, no symlinked file) in pre-flight and again before each label runs.
- Missing Jamf binary empties `jamfPolicyItems` in pre-flight; do not reintroduce `/usr/local/bin/jamf` (user-writable on Intel Homebrew Macs).
- Homebrew user is pinned in `normalizeHomebrewItems()` (`homebrewExecutionUser`); a mid-run console-user change fails remaining Homebrew items.
- Fresh Mac, one run: no brew and empty `brewPath` sets `homebrewItemsDeferred="true"`; `normalizeHomebrewItems()` keeps Homebrew items (still pins user, validates prefixes) instead of hiding them. `finalizeDeferredHomebrewItems()` (pre-flight, after `normalizeInstallomatorLabels`) hides them if `getItemType homebrew` isn't `installomator`; `brewPath` set but unusable still hides them. `orderHomebrewLabelBeforeHomebrewItems()` (Main, before `separateSelectedItemsByType`) moves `homebrew` to front of `selectedItems` when Homebrew items are selected, or prepends it when deferred (both modes, interactive allowlist too), so Inspect Mode and `isCommandLineToolsBootstrapExpected()` see final order. `executeInstallomatorLabel()` clears deferred once `bootstrapHomebrewGitAfterLabel()` finds brew.
- After item loop, when Homebrew items ran, `executeSYMLiteItems()` calls `ensureHomebrewShellEnvironment()` (Apple silicon only; gated by `homebrewAddShellEnvironmentToZprofile`, default `true`; appends `brew shellenv` block to `~/.zprofile` via `runAsUser … /bin/sh -c` and greps it as user, never root; non-zsh `UserShell` only warns) then `logPython3Resolution()` (log only; `zsh -lc 'command -v python3'` with `setHomebrewCommandEnvironment` for `HOME`; never executes `/usr/bin/python3`, CLT stub prompts; `[WARNING]` only when `formula:python3` selected or brewed `python3` exists).
- `validationPath` drives both pre-execution skip logic and Inspect Mode completion detection; wrong path can suppress needed work or hide completion.
- Interactive mode needs active logged-in GUI user and exits after wait window if none appears.
- `operationsCSV` (Parameter 5) is dual-purpose: silent mode runs listed items; interactive mode uses non-empty value as selection dialog allowlist (`selectionDialogAllowedItemIDs`). `operationsCSVIsEmpty()` treats separator-only or quoted-empty input as empty (show all); zero valid IDs shows "No selectable items" dialog, never full list.
- `selectionDialogTitle` (Parameter 6) and `selectionDialogMessage` (Parameter 7) apply only to `showSelectionDialog()` and `showNoSelectableItemsDialog()` (title only); pre-flight trims whitespace (empty title falls back to `humanReadableScriptName`). Parameter 7 replaces built-in greeting and deferred-Homebrew note verbatim; `warningMessage` still appended. Inspect, completion, and restart dialogs keep own text.
- `dialogHeight` (Parameter 8, default `675`) sets height for `showSelectionDialog()` and `showCompletionDialog()` only; pre-flight strips whitespace, normalizes to base-10 positive integer (completion JSON embeds it unquoted), else warns and falls back to `675`. Below `500`, `createSYMLiteInspectConfig()` swaps `organizationPreset` for Preset 3 (Compact) and adds Inspect `width` 900 + `height` `dialogHeight` (swiftDialog applies them only as a pair). swiftDialog `Preset3Wrapper` copies `uiConfiguration` once and skips `logMonitorStatuses`/`failedItems`, so Preset 3 shows only first `sideMessage` (no rotation), no log-monitor status text, no failed state; CLT side message must stay first. Preset 3 also omits `button1text`: its button prefers `button1text` over `autoEnableButtonText` ("Continue"), so keeping it would leave "Please wait..." after completion. Button enables only when every Inspect item path exists; wrong `validationPath` leaves it disabled until SYM-Lite force-quits Inspect after 30 seconds.
- Homebrew execution runs in logged-in user context even though script itself runs as root; all brew commands set `HOMEBREW_NO_SUDO=1` so nothing blocks on a password prompt, and `HOMEBREW_NO_INSTALL_CLEANUP=1` so installs don't prune other formulae or user caches.
- Non-admin logged-in users get casks in `~/Applications` (`--appdir`); `resolveHomebrewValidationPath()` maps `/Applications/…` validation paths to either location.
- `homebrewAutoRemoveQuarantine` (default `false`) strips `com.apple.quarantine` only from cask `.app` validation paths, only after `spctl` accepts, and runs `xattr` as logged-in user (never root); wrong `validationPath` silently skips it. Non-`.app` casks (CLIs) go to `removeHomebrewCLIQuarantineIfNeeded()` instead, gated by `homebrewAutoRemoveQuarantineCLI` (default `true`): resolves `:A`, requires Mach-O with Developer ID Application + hardened runtime (`codesign --verify -R` plus `codesign -dv` checks), `xattr -d` on real file as logged-in user; never uses `spctl` (rejects bare Mach-O); failed check warns and keeps quarantine.
- `ensureHomebrewCompletionDirectories()` creates `share/zsh/site-functions` and `share/fish/vendor_completions.d` under `${effectiveBrewPath:h:h}` once per run as the Homebrew user when `homebrewCreateCompletionDirectories` is `true` (default); brew's completion child process gets EPERM creating them itself.
- `executeHomebrewItem()` scans brew output for child-process exceptions, `Operation not permitted`, and `Permission denied`; on exit `0` it logs `[WARNING]` and reports "Ready to use; Homebrew reported warnings" (item still counts as completed).
- `installCommandLineTools()` (gated by `homebrewAutoInstallCommandLineTools`, default `true`) runs `softwareupdate` as root once per run when `resolveHomebrewGitPath()` finds no `git`; hooks: before Installomator `homebrew` label install (`bootstrapHomebrewGitBeforeLabel()`; Homebrew.pkg postinstall resets its checkout only when `xcode-select -p` has `git`, else brew reports `-dirty`), after label install or skip (`bootstrapHomebrewGitAfterLabel()`, also `logHomebrewVersion()` once per run, `[WARNING]` on `-dirty`), and in `executeHomebrewItem()` before `updateHomebrewMetadataIfNeeded()`. Never run `/usr/bin/git` (CLT stub prompts user); keep `-x` tests. Trigger file in `/tmp` is removed, created with `NO_CLOBBER`, verified root-owned, and removed by `cleanup()` only if SYM-Lite created it. Missing `git` skips `brew update` (warn once) instead of failing items. Inspect Mode CLT row (`isCommandLineToolsBootstrapExpected()`) sits at the bootstrap's execution point and completes via marker file in `dialogRuntimeDirectory`, written by `markCommandLineToolsInspectItemComplete()` only once `git` is available.
- Jamf and Homebrew completion remain path-based, not rich progress parsed.

## Repository Rules
- Always run `zsh -n` after modifying Zsh files.
- Do not add new production dependencies without explicit approval.
- Keep durable repo rules near top of this file; avoid timestamps, counters, or ephemeral task notes in stable sections.
- Preserve existing script style unless strong reason exists to refactor.
- Keep `installomatorLabels`, `jamfPolicyItems`, and `homebrewItems` sorted case-insensitively by full Display Name.
- If behavior, configuration semantics, or environment assumptions change, update `README.md` in same pass.
- `CHANGELOG.md` is long-term history; keep its top entry in sync with `scriptVersion` and `HISTORY`.
- When `SYM-Lite.zsh` `HISTORY` changes, add or update matching `CHANGELOG.md` entry in same pass.
- `SYM-Lite.zsh` `HISTORY` section should describe current version under development only.
- Check `git status` before editing shared docs so unrelated local work is not overwritten.

## Scripting Style
Match established `SYM-Lite.zsh` style unless user explicitly asks otherwise.

1. Preserve sectioned structure and hash-wall separators.
2. Keep lowerCamelCase variables and functions.
3. Keep `function name() { ... }` declarations.
4. Prefer braced variable expansion and explicit quoting.
5. Route operational logging through `preFlight`, `logComment`, `notice`, `info`, `warning`, `errorOut`, and `fatal`.
6. Keep helper flow explicit; avoid hiding critical branching inside dense one-liners.
7. Preserve array item formats exactly:
   - Installomator: `"label | Display Name | Validation Path | Icon URL"`
   - Jamf: `"trigger | Display Name | Validation Path | Icon URL"`
   - Homebrew: `"formula:token"` or `"cask:token"` item id with same four-field layout
8. Keep silent-mode parsing tolerant of operator input normalization when touching CSV or item ID logic.
9. Prefer degraded-but-continuable warnings over fatal exits unless workflow truly cannot proceed.
10. Keep user-facing strings concise and operator-friendly.

## Dependency and Platform Expectations
- Platform is macOS only.
- Script is designed to run as `root`.
- Effective minimum OS support is macOS 15 because repo requires swiftDialog 3.x.
- Minimum swiftDialog version is `3.1.0.4994`.
- Default Installomator path: `/Library/Application Support/AppAutoPatch/Installomator/Installomator.sh`
- Default Jamf binary path: `/usr/local/jamf/bin/jamf`
- Homebrew detection uses `brewPath` when set, else prefers `/opt/homebrew/bin/brew`, then `/usr/local/bin/brew`
- Default logging paths: `/var/log/org.churchofjesuschrist.log` and `/var/log/Installomator.log`

## Quality Bar
- Keep pre-flight behavior reliable across missing GUI user, missing swiftDialog, missing Installomator, missing Jamf, and missing Homebrew cases.
- Keep interactive UX valid: selection dialog, Inspect Mode JSON, command file, completion dialog, restart prompt.
- Keep silent mode deterministic: parameter parsing, item lookup, skip logic, and completion reporting must stay clear.
- Logging must remain structured and useful for operators.
- Temporary file creation and cleanup must stay safe and bounded to expected temp locations.

## Required Validation
1. Run `zsh -n` on every modified Zsh script.
2. Run `zsh tests/installomator-label-parser.zsh` when touching Installomator parsing, label normalization, or ownership checks (CI runs it on push and PR to `main` and `development`).
3. For script changes, review touched paths for obvious regressions in both `interactive` and `silent` flows.
4. For docs-only changes, review Markdown rendering, terminology, and cross-file consistency.
5. Update `README.md` when behavior, configuration, environment assumptions, or operator workflow changes.
6. Update `CHANGELOG.md` whenever `scriptVersion` or `HISTORY` changes; top entry must mirror current `HISTORY`.
7. Do not add new production dependencies without explicit approval.

## Release Checklist
Apply only for release prep.
1. Keep `scriptVersion`, top `CHANGELOG.md` entry, and shipped behavior aligned.
2. Ensure `README.md` matches current operation modes, dependencies, and item configuration semantics.
3. Confirm `SYM-Lite.zsh` `HISTORY` section reflects current in-development version only.
4. Verify security workflow and docs still reference current repository realities.
5. Remove or clarify stale version references when they would mislead contributors.

## Maintenance
This file is versioned with project. When core style rules, validation requirements, workflow boundaries, or agent expectations change, update `AGENTS.md`. Keep file concise enough for agent attention and specific enough to prevent repeated corrective prompting.
