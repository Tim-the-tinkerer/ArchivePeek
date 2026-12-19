# Changelog

All notable changes to ArchivePeek are documented in this file.

## [1.0.46] — 2026-12-19

### Fixed
- **ZIP dates** — the Modified column shows the time stored in a ZIP, including folders.
- **Same name** — a file and a folder that share a name stay two items when extracting or removing.
- **Folder dates** — a folder keeps its modification time when a file inside it is listed first.
- **Busy state** — opening another archive while creating, adding, or removing no longer leaves the window busy or replaces the new archive’s status.
- **Extract to Folder** — cancelling or failing that extract removes the empty folder, so the next one is not named “Name 2”.
- **Symlinks** — choosing an archive name, an extract folder, or the files to compress no longer follows a symlink. A link whose target is missing still counts as a real item.

### Changed
- **Unused code** — removed helpers nothing called. That includes the old security-scope begin/end pair, the unused Finder window handler, an unused archive-type export, and leftover listing and compression helpers. Opening, browsing, extracting, and creating archives are unchanged.

## [1.0.45] — 2026-12-19

### Fixed
- **Symlinks** — preparing an archive, Finder Create, and the compress sheet no longer follow a selected symlink. A link whose target is on a dead mount no longer hangs the app. The link itself is still stored.
- **Cancel** — cancelling a TAR listing no longer starts a second listing, and cancelling a folder extract still removes links that point outside the destination.
- **Busy state** — closing an archive while creating, adding, or removing files no longer leaves the window stuck as busy. Opening another archive closes Quick Look.
- **Finder Extract Here** — cancelling, failing, or asking for a password removes the empty folder, so the next extract is not named “Name 2”.
- **Drag out** — a finished drag no longer drops a file from an archive that was already closed.
- **Store** — ZIP Store is written with zip’s store method.
- **Single-file compression** — gzip, bzip2, and xz follow one selected symlink and compress that file. ZIP, 7z, and tar still store the link.
- **Dash names** — creating a tar or zip keeps a member such as `-secret.txt`.
- **Exclusions** — a literal name that contains `[` or `]` is not handed to zip or tar as a character class.
- **Member names** — a backslash in a name is passed back to 7-Zip as listed. An extract that matches nothing is reported as a failure.
- **Folders** — 7-Zip rows marked `DA` or `HD` stay folders, so the method column stays blank.
- **Extract into an existing folder** — links that were already there are left in place. A link the archive adds that points outside the folder is still removed.
- **ZIP listing** — a central directory that claims fewer files than it contains, or a size that runs past the end of the file, is listed with 7-Zip.
- **Split volumes** — on a case-sensitive disk, `Set.PART1.RAR`, `Name.Z01`, and `Name.R00` still open with the rest of their set.
- **Dates** — modification times from 7-Zip 26.06 and from bsdtar listings that omit the year are shown with the right date.

## [1.0.44] — 2026-11-29

### Changed
- **Bundled 7-Zip 26.06** — updated from 26.05. Improves support for split files created by the Linux `split` utility, and includes bug and vulnerability fixes.

## [1.0.43] — 2026-11-29

### Changed
- **RAR is extract-only** — Create Archive no longer offers RAR. Opening, browsing, and extracting RAR, including split sets, still uses the bundled 7-Zip.

## [1.0.42] — 2026-10-25

### Changed
- **Bundled 7-Zip 26.05** — updated from 26.03. Improves unpacking of Z archives and Mach-O files, and includes the bug fixes from 26.04 and 26.05.

## [1.0.41] — 2026-10-02

### Added
- **Method column** — the file list shows each file’s compression method, such as Store, Deflate, Deflate64, or LZMA2.

## [1.0.40] — 2026-10-01

### Added
- **ZIP method** — Create Archive and Settings can write ZIP with Deflate64 (a 64 KB window) as well as the usual Deflate. Store still writes uncompressed files. Deflate64 is written with 7-Zip. ArchivePeek and unzip can open it. macOS ditto cannot.

## [1.0.39] — 2026-10-01

### Fixed
- **Cancel during verify** — cancelling while the new archive is being checked now says compression was cancelled. The previous archive is still left in place.

### Added
- **Swift tests** — `swift test` checks the save step itself: a successful replace, a failed verify, and a cancelled verify. Path checks, exclusions, versions, progress parsing, and split-volume identity are covered there too.

## [1.0.38] — 2026-10-01

### Fixed
- **TAR archives** — a tar whose paths are listed as `./file` opens and extracts. Hard links and fifos stay in the list. Empty folders are created on extract.
- **Failed extract** — if extraction stops partway through, links that point outside the destination are still removed.
- **Delete** — removing `Readme` does not also remove `readme` when those are different members.
- **Exclusions** — `src/*.swift` no longer drops files in nested folders, and it applies when the folder being compressed is `src` itself. Cleaning macOS junk no longer deletes a file named `notes.DS_Store`.
- **Archive inside a folder** — saving over an archive that already sits in a subfolder is refused for 7z and RAR as well, including when a symlink is the parent of that folder.
- **Drag out** — dragging many files keeps every file. Selecting rows no longer copies them all into a temporary folder.
- **Password and Create Archive** — Escape cancels those sheets. A cancelled create does not keep the previous file list, and a cancelled password prompt does not leave the archive locked.
- **Busy state** — clicks and keys do not start another extract, open, or preview while one is already running.
- **Finder** — Extract Here and Create Archive from a cold start run once. Opening several archives keeps the first and says the others were not opened.
- **Default app** — Settings no longer reports ArchivePeek as the default archive app only because it owns its private file type.
- **Progress** — the bar does not jump backward while an archive is created, updated, or edited.
- **Split volumes** — on a case-sensitive disk, replacing `Backup.7z` does not delete `backup.7z.001`.

## [1.0.37] — 2026-10-01

### Fixed
- **Mixed ZIP passwords** — a wrong password no longer opens an archive that stores some files in the clear. The password is checked against an encrypted member.
- **Finder Extract Here** — cancelling that extract, or opening another archive while it runs, no longer clears the busy state of the operation that replaced it.
- **Extract names that differ only by case** — `Readme` and `readme` in the same archive are both extracted.

## [1.0.36] — 2026-10-01

### Fixed
- **Open, Quick Look, and drag-out** — a symlink inside an archive that points outside the extract folder is removed and the operation fails, including links stored inside an `.app` bundle. A link that stays inside the archive still opens.
- **Compress a dangling symlink** — creating an archive from a symlink whose target is missing keeps the link instead of failing with “could not find”. Finder → Create Archive accepts those items too.
- **Truncated archives** — extracting a folder from a listing that hit the entry limit is refused, with a message to extract individual files. Extract All already refused this case.
- **ZIP comment** — a comment that happens to contain the end-of-directory signature is no longer parsed as the directory. The archive still opens.
- **Settings** — a saved compression level other than Store, Fast, Normal, or Maximum shows the nearest choice. The Settings window scrolls on a shorter display so About and Check for Updates stay reachable.
- **Quick Look** — previewing a file in a subfolder no longer points cleanup at that subfolder, so a later extract does not delete the file Quick Look is showing.
- **Drag out of an archive** — a file that takes a moment to extract is written where Finder asked, so the drop is not nested one folder too deep.
- **DMG app installer** — the Settings default turns on in Create Archive once an `.app` is in the list.
- **Create Archive drop** — an archive dropped on the sheet is included as a file. A file dropped together with an archive onto the window is added to that archive after it opens.
- **Progress** — a filename that contains `100%` no longer fills the 7-Zip progress bar, and ZIP progress counts every file in a batch.
- **Default app** — Set as Default no longer claims document and book types such as `.odt` and `.epub`.
- **Updates** — a pre-release tag such as `1.0.35-beta` is not treated as newer than `1.0.35`.
- **Passwords** — a wrong password no longer opens an encrypted ZIP. The archive stays locked until the password decrypts a member.
- **Extract names** — a member named like a tool switch (`-spf`, `-P`) is extracted as that name. It is not applied as a 7-Zip or tar option.
- **TAR listing** — dates are read in the C locale, so a day-first clock no longer hides the file list.
- **Finder Extract Here** — an encrypted archive in a multi-file selection no longer causes a different archive to extract, and the remaining archives continue after the password.
- **Busy state** — cancelling one extract, open, or preview no longer clears the busy flag of the operation that replaced it.
- **Symlinks when compressing** — a selected symlink is stored as a link. ZIP uses `zip -y`, and a single symlink no longer goes through ditto, which was following the target. DMG staging copies the link text.
- **Exclusions** — wildcard patterns are applied while staging. They are not also handed to zip and tar, which treat `*` as crossing folders. Deleting a file from a ZIP no longer removes other members that match the exclusion list. `?` matches one character, and a pattern such as `café*` matches `Café.txt`.
- **Single-item ZIP** — ditto uses the chosen compression level.
- **Replacing a split archive** — saving a single `Name.7z`, `Name.zip`, or `Name.rar` removes leftover volumes (`Name.7z.001`, `Name.z01`, `Name.part1.rar`, `Name.r00`). Opening the new file opens that file. A real spanned ZIP (`Name.zip` + `Name.z01`) or old RAR (`Name.rar` + `Name.r00`) still opens as one set.
- **Archive inside its source folder** — on a case-insensitive disk, `Project` and `project` are the same folder, so the archive is not copied into itself.

## [1.0.35] — 2026-10-01

### Added
- **Custom exclusions** — Settings → Exclusions. Names and patterns (`node_modules`, `.git`, `*.log`, `dist/.staging`, `logs/**`) are left out when creating an archive or adding files to an open ZIP or 7z. macOS junk is still always removed. The list starts empty, so projects stay complete until you add a pattern.

## [1.0.34] — 2026-10-01

### Changed
- **Bundled 7-Zip 26.03** — updated from 26.02. Improves Joliet ISO and Compound archive support, and includes the bug fixes from that release.

## [1.0.33] — 2026-09-15

### Fixed
- **Finder Extract Here / Create Archive from a cold start** — choosing the command when ArchivePeek was not already open launched the app but dropped the files. The action now waits until the window is ready, then extracts or compresses.
- **Finder Services registration** — empty `NSRequiredContext` and `NSSendTypes` so items appear for real Finder files (not only selected path text). File lists are read from the pasteboard before the grant expires.
- **Finder Quick Actions** — enabling the setting installs working Automator workflows (`Extract Here` / `Create Archive`) that call ArchivePeek via the `archivepeek://` URL scheme.
- **Double-click archive opened blank windows** — Finder file opens were swallowed by the `archivepeek://` handler and extra WindowGroup scenes were left empty. Double-click now opens the archive in the main window.
- **Finder actions could run twice** — the same `archivepeek://` click is handled once.
- **Red close during a job** — closing the window cancels in-flight work and quits (no windowless Dock process).
- **Extract Selected on folders** — folders in the selection extract with their contents.
- **Symlink zip-slip** — after extract, links that resolve outside the destination are removed and the operation fails.
- **Set as default app** — also registers ZIP/TAR and other system types, not only the private ArchivePeek UTI.
- **Overlapping Create Archive** — a new compress/add/remove cancels the previous job; the progress overlay blocks the window.

## [1.0.32] — 2026-09-14

### Added
- **Finder contextual menu** — Settings → Finder → **Show in Finder contextual menu** enables **ArchivePeek: Extract Here** and **ArchivePeek: Create Archive**. They appear under Finder **Services** / **Quick Actions**. Extract unpacks into a folder next to the archive. Create uses your default format. Encrypted archives prompt for a password, then continue extracting.

### Fixed
- **Finder Extract Here / Create Archive did nothing** — Finder file lists were dropped, the service provider was registered too late, and the file-access grant expired before work started.

## [1.0.31] — 2026-09-14

### Added
- **Create split archives** — Compress sheet **Split into volumes** for ZIP, 7z, and RAR (1 MB through 4 GB). Writes `Name.7z.001` / `Name.zip.001` or RAR `Name.part1.rar`. Existing files at the destination are replaced only after the new volumes verify.
- **Create RAR** — new RAR format in Compress. Creating requires WinRAR’s `rar` command (`brew install --cask rar` or rarlab.com). Opening and extracting RAR still uses bundled 7-Zip.

### Fixed
- **Split create + verify** — volumes are integrity-tested in temp (where names still chain) before replace. A failed commit restores previous files.
- **Split detect** — a lone `file.001` is not treated as an archive unless the stem is `.7z`/`.zip`/`.rar` or siblings form a set.
- **Reveal after create** — Finder no longer jumps to leftover `.001` files from an earlier split.
- **Replace volumes** — Compress asks before overwriting existing `Name.7z.001` / `Name.part1.rar` files.

## [1.0.30] — 2026-09-14

### Added
- **Split archives** — browse, extract, Quick Look, and verify multi-volume sets: `archive.7z.001` / `.002`, ZIP `archive.zip` + `.z01`, RAR `archive.part1.rar` or `archive.rar` + `.r00`. Opening any part uses the first volume. All parts must stay in the same folder. Split archives cannot be edited in place.

## [1.0.29] — 2026-09-14

### Fixed
- **TAR add/remove disabled** — 7-Zip cannot update POSIX PAX tars produced by macOS `bsdtar` (including archives ArchivePeek creates). TAR is browse/extract only; add and remove apply to ZIP (including CBZ) and 7z.
- **Overlapping add/remove** — a replace/remove confirmation blocks other mutations; starting add or remove cancels any in-flight compress/update process so two edits cannot clobber each other.
- **Manual checklist version** — expects 1.0.29.

## [1.0.28] — 2026-09-14

### Added
- **Extract All to Folder** — unpacks the open archive into a new folder named after the archive, inside a location you choose (if that name exists, ArchivePeek uses `Name 2`, `Name 3`, …).
- **Add files to an open archive** — plus-icon **Add Files**, or drop files and folders onto the window while browsing. Items go into the current folder. ZIP (including CBZ) and 7z only.
- **Remove files from an open archive** — trash-icon **Remove**, right-click **Remove from Archive**, or Delete. Confirms first. The original archive is replaced only after the change is written and verified.

### Changed
- **Red close button quits** — closing the main window (red traffic light or ⌘W) now quits ArchivePeek instead of leaving it running in the Dock. **Close Archive** (⇧⌘W) still returns to the welcome screen.

### Fixed
- **Build ArchivePeek.command uses Xcode** — the builder now prefers `/Applications/Xcode.app` instead of Command Line Tools, which cannot compile SwiftUI `@State` macros.

### Notes
- RAR, TAR, DMG, ISO, compressed TAR (`.tar.gz` and similar), and single-file GZIP/BZIP2/XZ archives cannot be edited; extract and create a new archive instead.

## [1.0.27] — 2026-08-09

### Fixed
- **ZIP/7z blocked by DMG app-installer setting** — if “DMG app installer layout” was on as a default, Create Archive failed for ZIP, 7z, and other non-DMG formats (especially project folders that contain a nested `.app`). Installer layout is now applied only when the format is DMG; nested `.app` bundles inside a project folder are archived normally for ZIP/7z.

## [1.0.26] — 2026-08-09

### Added
- **Check for Updates** — **ArchivePeek → Check for Updates…**, **Help → Check for Updates…**, Settings, and Help compare your version with the latest GitHub release and open [github.com/Tim-the-tinkerer/ArchivePeek](https://github.com/Tim-the-tinkerer/ArchivePeek) (or Releases) when appropriate.
- **Help → ArchivePeek on GitHub** opens the project repository.

## [1.0.25] — 2026-08-09

### Fixed
- **CBZ icons still wrong after 1.0.24** — Launch Services was still using a stale `/Applications/ArchivePeek.app` (1.0.22) that mapped `.cbz` to the generic archive type. `build-app.sh` now installs into `/Applications` and re-registers the app; ArchivePeek also re-registers its UTIs on launch. Correct presentation is the standard zipper document with a **CBZ** label (not ComicReader’s comic-book badge and not an unrelated coffee-cup graphic).

## [1.0.24] — 2026-08-09

### Fixed
- **CBZ Finder type** — comic book ZIP uses a dedicated type (`com.archivepeek.cbz`) that conforms to `public.zip-archive`, instead of the generic archive type.

## [1.0.23] — 2026-08-09

### Added
- **Comic book ZIP (CBZ)** — under the ZIP format, enable **Save as comic book ZIP** to create a standard ZIP archive with a `.cbz` extension for comic readers. Password, compression level, and verify options work the same as ZIP. Default is available in Settings when ZIP is the default format.

## [1.0.22] — 2026-08-08

### Fixed
- **Atomic destination commit** — after building in system temp, the archive is staged as a unique sibling of the final path (`.ArchivePeek-<uuid>.zip` etc.) **without** touching the existing final file, then committed with `replaceItemAt` / move. If staging or commit fails, only temps are removed; a pre-existing destination survives.
- **Verify before replace** — “Verify after compress” now integrity-tests the staged sibling **before** atomic commit. A failed verify leaves any existing archive at the destination intact.

## [1.0.21] — 2026-08-08

### Fixed
- **Failed compress no longer deletes an existing archive** — every format (ZIP, 7z, TAR, DMG, ditto) always writes to a unique temporary file and replaces the final path only after success. Error/cancel cleanup must not delete the destination the user was replacing (e.g. existing `Backup.zip`).
- **Case-insensitive staging name collisions** — `Foo` and `foo` are treated as the same top-level name on typical macOS volumes, matching how the staging directory actually collides.
- **ProcessRunner Swift 6 readiness** — pipe EOF completion uses a Sendable one-shot flag instead of nested non-Sendable local functions (avoids Swift 6.2 concurrent-closure warnings).

### Notes
- Cancel during prepare still polls **between** top-level sources; a single whole-tree `copyItem` of a very large folder is not mid-copy interruptible (intentional trade-off for correctness/performance of whole-tree staging).

## [1.0.20] — 2026-08-08

### Fixed
- **Partial archives after cancel-on-close** — cancel/error cleanup always removes half-written output even when `closeArchive` bumps `compressGeneration` (previously those cleanups were skipped).
- **Post-compress verify is cancellable** — integrity check after create uses the compress cancel handle, so close/stop does not leave a verify process running.
- **Table no longer steals keyboard focus** — the file list becomes first responder only when its contents change, not on every SwiftUI refresh.
- **Control characters in archive paths** — reject CR/LF/TAB and other C0 controls in entry path components (in addition to wildcards and `..`).

## [1.0.19] — 2026-08-08

### Fixed
- **List/reload cancel stops listing tools** — opening or closing an archive cancels the in-flight 7-Zip/bsdtar list process (not only the Swift task).
- **Preview cancel** — Quick Look extract uses the shared operation handle and is terminated on close/switch archive.
- **Drag-out cancel** — prepare-drag and file-promise extracts keep per-entry handles that are cancelled when the drag cache is cleared (close/switch/quit).
- **Common parent path for compress** — resolves symlink roots before computing the shared working directory (pairs with relative path matching).

## [1.0.18] — 2026-08-08

### Fixed
- **Archive path wildcards blocked** — entry paths containing `*`, `?`, or `[` are rejected so 7-Zip/unzip cannot expand them during extract.
- **Close / switch archive cancels extract & verify** — in-flight extract, open, and verify subprocesses are terminated via a shared operation handle (no orphaned tools after close).
- **Drag-out main-thread wait shortened** — prepared-URL wait reduced from 3s to 0.35s so slow extracts fall through to file promises without freezing the UI.

## [1.0.17] — 2026-08-08

### Fixed
- **Incomplete ZIP listings no longer under-validate Extract All** — undecodable central-directory names and short parses escalate to 7-Zip instead of silently omitting members from path safety checks.
- **Lossy ZIP name fallback** — remaining undecodable names use UTF-8 lossy decoding so entries stay listed when possible.
- **7-Zip Extract All creates the destination folder** — matches tar/unzip behavior when the target directory is missing.
- **Directory readability checks** — folder sources accept search (`x`) permission; plain symlinks are not rejected for unreadable targets.
- **Relative compress paths** — path prefix matching resolves symlink roots (`/var` vs `/private/var`) before computing relatives.
- **Open archive clears stale listing/drag cache** — switching archives no longer leaves the previous listing or drag-out temps associated with the new open.

## [1.0.16] — 2026-08-08

### Fixed
- **7z archives no longer store temp absolute paths** — after staging, 7-Zip is invoked with relative basenames (cwd = staging parent), so archives open with top-level project folders instead of `private/var/folders/…/ArchivePeek-input-…/…`.
- **Security-scope activate no longer hard-fails** — compress, verify, preview, and drag-out still try to activate scoped tokens, but only fail when the file is actually unreadable (matches extract behavior; fixes false “permission denied” on non-scoped paths).
- **Compress UI no longer clobbers closed-archive state** — cancel/error/success messaging, cleanup, and verify results are gated on `compressGeneration`.
- **DMG always stages into a folder** — single files and multi-source selections both go through staging so `hdiutil -srcfolder` is valid; cancel cleans the stage tree.
- **DMG app-installer “Applications” collision** — refuses to delete a real staged item named Applications; shows a clear error instead.
- **TAR symlink listing** — strips `name -> target` to the link name so open/extract target the real entry.
- **ZIP Unix directories** — treat Unix mode `S_IFDIR` in external attributes as directories (not only DOS bit / trailing slash).

## [1.0.15] — 2026-08-08

### Fixed
- **Password retry / reload loading race** — each `loadArchive()` now gets its own generation, so a cancelled prior load cannot clear `isLoading` while a newer unlock/reload is still running.
- **Legacy ZIP file names** — non-UTF-8 entry names fall back to Latin-1 / MacRoman instead of being dropped from the listing.
- **Temp extract disk growth** — extract/preview temp roots are capped (32) with oldest pruned; preview root is preserved while active.
- **DMG password stdin** — process stdin uses full-buffer write so encryption passwords are not truncated.
- **7-Zip progress false positives** — bare numeric lines are no longer treated as percent progress.

## [1.0.14] — 2026-08-08

### Fixed
- **Security-scoped access start/stop pairing** — tokens now stop access on the same URL instance that was started (bookmark re-resolve was unbalanced); removing/releasing tokens fully drops nested begins.
- **Extract destination access captured in the open panel** — bookmarks are taken in the panel callback before any async hop, so Extract / Extract All can write to the chosen folder reliably.
- **ContentView Open panel** — captures security-scoped tokens the same way as the app-menu Open path.

## [1.0.13] — 2026-08-08

### Fixed
- **Folder extract no longer fakes success** — failed folder extract (wrong password, tool error) used to create an empty temp folder and look like it worked for drag-out / open. Failures now surface; empty folders are only created when the archive truly has an empty directory.
- **ZIP open / Quick Look / drag-out without 7-Zip** — single-file and folder temp extract fall back to system `unzip` when 7-Zip is unavailable (same capability as selected extract).
- **Loading state stuck after cancelled ops** — extract / open / verify clear `isLoading` via `defer` so early generation mismatch returns cannot leave the UI stuck busy.
- **Verify integrity uses security-scoped archive tokens** — open-archive verify reuses the same access tokens as browse/extract.
- **Open from Finder / Open panel captures access tokens immediately** — bookmarks are taken while the system open grant is still valid.

## [1.0.12] — 2026-08-08

### Fixed
- **Temp archive cleanup on cancel/failure** — 7z/ZIP/TAR/DMG/ditto compress paths remove partial temp work files when the operation fails or is cancelled (previously 7z always wrote a temp UUID file that the UI cleanup path could miss).
- **Cancel race after process start** — if cancel wins between registration and `process.run()`, the process is terminated immediately after launch.
- **Process run failure no longer risks hanging pipe cleanup** — readability handlers are torn down if `process.run()` throws.
- **TAR compression stages sources** — same in-process staging as ZIP/7z so security-scoped folders and external volumes produce complete archives; cancel is honored during prepare.
- **DMG multi-source name collisions** — duplicate top-level basenames are rejected instead of silently overwriting; cancel is polled while staging.
- **Listing truncation false positive** — archives with exactly 10,000 entries are no longer marked truncated (and Extract All is no longer blocked incorrectly).
- **Extract All without 7-Zip for ZIP** — falls back to system `unzip` when 7-Zip is unavailable.
- **Stronger path safety** — rejects NUL bytes, `~` and Windows-style drive paths; resolves destination symlinks before containment checks; folder extract validates entry paths.
- **Source size status includes hidden trees** — progress size labels no longer skip `.git` / `.build` via `skipsHiddenFiles`.

## [1.0.11] — 2026-08-08

### Fixed
- **Passwords no longer written to compress.log** — arguments starting with `-p` (and `--password=`) are redacted before logging.
- **Real live 7-Zip progress** — `ProcessRunner` now uses `readabilityHandler` / incremental reads instead of `readDataToEndOfFile()` (which only delivered output after the process exited).
- **Cancel during prepare** — staging polls cancellation between top-level items; if cancel wins the race before process registration, the new process is terminated immediately; compressor does not start after cancel.
- **Duplicate top-level names rejected** — two sources that would stage to the same `lastPathComponent` (and silently overwrite) now fail with a clear error.
- **Fewer full-tree walks while staging** — removed post-copy file counting and size walks that undercounted hidden trees / risked symlink resolution.
- **Extract All uses path safety** — lists entries, validates every path (zip-slip), refuses truncated listings, then extracts.

### Changed
- Manual checklist staging section mirrors whole-tree `copyItem` + prune (production 1.0.10+), plus password-redaction / streaming / duplicate-name checks.

## [1.0.10] — 2026-08-08

### Fixed
- **Large Swift projects (e.g. DriveSense with a 200 MB+ `.build` tree)** — prepare now copies each source as a whole tree instead of walking file-by-file, which is faster and avoids hang/edge cases on packages and build caches.
- **7z progress UI** — intended live updates during solid/max compression (completed properly in 1.0.11 streaming fix).
- Clearer diagnostics while staging and starting 7-Zip.

## [1.0.9] — 2026-08-08

### Fixed
- **Coding project archives keep what they need** — compression no longer treats project files as disposable.
- **`.gitignore` is kept** in ZIP, 7z, and TAR. It was incorrectly stripped as “junk” alongside `.DS_Store`.
- **7z no longer drops entire trees** such as `.git`, `.build`, `node_modules`, or `DerivedData`. Project backups and source archives are complete; delete regenerable folders yourself if you want a leaner archive.
- **Symlinks no longer hang prepare** — staging used to ask `isDirectory` / `isPackage` on every entry; those APIs follow symlink targets and can stall forever on dead mounts or DMG loops. Symlinks are detected first and recreated from link text only (never open the target).
- **Symlinks no longer wipe later folders** — do not call `skipDescendants()` after file symlinks (that dropped trees such as `.git`). Link targets are never walked.
- **Symlinks are preserved** in the archive as links (not resolved content).
- **Empty directories** are retained when staging for compression.
- **ZIP prepare path** — ZIP (including single-folder ditto) now stages files in-process first, same as 7z, so external volumes and permission-scoped folders do not produce incomplete archives.
- **Staging path corruption on macOS** — `/var` vs `/private/var` mismatches no longer mangle relative paths (which could nest files under truncated folder names and look like “missing” project content).

### Changed
- Only true macOS noise is excluded: `.DS_Store`, AppleDouble (`._*`), and `__MACOSX`.

## [1.0.8] — 2026-07-18

### Fixed
- **7z compression no longer drops application and help bundles** — staging previously used `skipsPackageDescendants` and only copied regular files, so nested `.app` and `.help` packages (and other macOS bundles) were omitted entirely. Projects such as Fractal Explorer and Tesseract Viewer lost their built apps and Help books. Packages are now copied as whole units.
- **7z staging keeps normal project files** while still omitting junk (`.DS_Store`, `._*`, `__MACOSX`), **`.gitignore`**, and known build folders (`.build`, `node_modules`, `.git`, `DerivedData`, `dist/.staging`). The previous “skip all hidden files” pass was too aggressive.
- Staging no longer treats every folder named `dist` as excluded — only `dist/.staging` is skipped, matching the documented behavior.

## [1.0.7] — 2026-07-13

### Fixed
- **Drag and drop into the window** — drops are handled at the window level so archives and files are accepted reliably across the welcome screen, file list, and empty areas.
- **Drag files and folders out to Finder** — manual drag sessions start from the file list; folders extract with their contents (or as empty folders); the window drop handler ignores outbound drags.
- **Quick Look (Space)** — Space is handled directly by the file list (archive entries must be extracted before preview); preview extraction stays off the main thread and the panel opens once the temp file is ready.

### Changed
- Dropped files capture security-scoped bookmarks immediately so archives outside the sandbox open correctly.

## [1.0.6] — 2026-07-12

### Added
- **Settings** (ArchivePeek → Settings…, ⌘,) with persistent compression defaults: format, level, verify after creation, solid 7z, and DMG app installer layout.
- **Set ArchivePeek as Default for Archives** — registers one exported archive type for all supported extensions (single macOS confirmation).

### Fixed
- Security-scoped file access no longer leaks permissions across compress, drop, and extract operations.
- Right-click **Quick Look** and **Extract** in the archive list work correctly.
- **Return** opens the selected item when the file list is focused.
- Canceling the password prompt or a failed archive open returns to the welcome screen instead of a blank browser.
- Compress cancel/failure releases folder access and cleans up partial archives.
- Saving an archive no longer silently deletes an existing file with the same name inside the source folder.
- Toolbar actions are disabled during load and compression to prevent overlapping work.
- Closing an archive or quitting cancels in-flight compression.
- Settings window no longer shows a scrollbar — sized to fit all options at once.
- **Set as Default** no longer claims DMG or ISO — disk images keep their usual system handlers; ArchivePeek can still open them when chosen manually.

### Changed
- **New app icon** — stacked archive with a magnifying lens, reflecting the “peek inside archives” concept.
- Welcome screen icon updated to match (`doc.text.magnifyingglass`).
- Compress sheet defaults come from Settings and reload each time you open Compress.
- Welcome screen stays visible under the compression progress overlay.
- `build-app.sh` regenerates the icon when `generate-icon.swift` changes.

## [1.0.5] — 2026-07-12

### Fixed
- **7z compression** now completes reliably for large folders and developer projects.
- 7-Zip helper is copied to Application Support before use — macOS no longer kills the bundled `7zz` inside the app bundle (exit code 9).
- 7z creation **prepares files in a temp folder** first (in-process, with your granted access) so the compressor never reads live folders that trigger extra permission prompts.
- **Symlinks are skipped** during prepare and stored safely by 7-Zip (`-snl`/`-snh`), fixing hangs on symlink loops (for example DMG staging trees) and links pointing outside the selection.
- **Build artifacts** (`.build`, `node_modules`, `.git`, `DerivedData`, `dist/.staging`) are omitted from 7z archives by default.
- Finished archives save correctly to the chosen location (move with copy fallback).
- Compression diagnostics log to `~/Library/Logs/ArchivePeek/compress.log` on failure.

### Changed
- 7z compress shows **Preparing… N files** progress while files are staged.
- Add Files prompt clarifies selecting everything in one step to minimize permission prompts.

## [1.0.4] — 2026-07-12

### Added
- **DMG** output format when creating archives (native `hdiutil`, with optional AES-256 encryption).
- **App installer layout** for DMG: adds an Applications folder shortcut when compressing `.app` bundles.

## [1.0.3] — 2026-07-12

### Fixed
- Opening an archive from Finder while ArchivePeek is already running no longer spawns a second window.
- Compression works again — the save dialog is no longer closed by duplicate-window cleanup.

## [1.0.2] — 2026-07-12

### Added
- **Verify integrity** after creating an archive (optional, on by default in the Compress sheet).
- **Verify Integrity** toolbar action to test the currently open archive for corruption.
- **Close Archive** (⇧⌘W) to return to the welcome screen without quitting the app.

### Changed
- Toolbar uses compact icon buttons and an **Extract** menu to save space.
- Open archive name shown in the status bar instead of the toolbar.

### Fixed
- `.DS_Store`, `._*`, and `__MACOSX` metadata no longer included when using the ditto ZIP fast path.
- Strengthened Mac metadata exclusions across ZIP, 7z, and TAR compression backends.

## [1.0.1] — 2026-07-12

### Security
- Block zip-slip path traversal in archive entries before extract, open, or preview.
- Remove unused password exposure via process environment variables.

### Added
- **Solid archive** option when creating 7z archives for better compression on large sets of similar files.
- **Password prompt** when opening encrypted ZIP and 7z archives.
- **In-app Help** (Help → ArchivePeek Help, ⌘?) with usage guide, shortcuts, and links to documentation.
- **README** and **CHANGELOG** bundled with the app.

### Changed
- Replaced the archive file list with a native table for faster selection, reliable double-click navigation, and smoother multi-select.
- After creating an archive, ArchivePeek reveals the file in Finder but no longer opens it automatically in the browser.
- Password-protected archives no longer hang on “Reading…”; the password sheet appears immediately.

### Fixed
- Race when switching archives or entering passwords while a load is in progress.
- TAR flat extraction now honors `preservePaths: false`.
- ZIP64 archives fall back to 7-Zip instead of failing native listing.
- Compression cancel cleans up temporary work files.
- Temp extract directories cleaned up on quit; preview temps replaced per session.
- Security-scoped access held for the active archive and extract destinations.
- Ditto fast path wired for single-item ZIP creation.
- Double-click to open folders and files inside archives.
- Shift-click and drag-to-Finder for archive contents.
- TAR path parsing for archives with spaces in names.
- ZIP creation argument order, exclusions (`.DS_Store`, `__MACOSX`), and zip-in-itself when saving inside the source folder.
- Compression speed for ZIP (native `zip` / `ditto` fast paths).
- Individual file extraction now saves flat to the chosen folder.
- Quick Look and context-menu extract/preview actions.

## [1.0.0] — 2026-07-12

### Added
- Initial release of ArchivePeek for macOS 13+.
- Browse ZIP, 7z, RAR, TAR, and many other archive formats without full extraction.
- Create archives in ZIP, 7z, TAR, TAR.GZ, TAR.BZ2, TAR.XZ, GZIP, BZIP2, and XZ.
- Bundled 7-Zip 26.02 with native `zip`, `ditto`, and `bsdtar` backends.
- Compression progress with cancel support.
- Drag-and-drop to open archives, add compress sources, and extract files to Finder.
- Optional password protection for ZIP and 7z creation.
- Quick Look preview for files inside archives.