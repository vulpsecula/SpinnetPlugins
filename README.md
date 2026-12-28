# Spinnet Plugins

The Official Plugin packages, distributed under MIT. Spinnet ships no Plugins:
each package under `Plugins/` is installed like any other Plugin and is published
here as its own GitHub Release, which every manifest declares as its Update
Source. Being official grants no extra authority. Emoji remains a proof workload
and is not shipped here.

Tests depend one way on Spinnet's public `SpinnetPluginTestKit` and real
`SpinnetPluginHelper`, pinned by full Host commit in `Package.swift`. They import
no private Host modules. On macOS with Xcode's Swift toolchain:

```sh
swift test
```

The package dependency builds the real helper. No local Host checkout, git tag,
submodule or Host-specific test harness is required. Package behaviour tests and
recorded Host answers do not establish native permissions or actual App behaviour.

Optional evidence and resource measurements report a skipped test unless enabled:

```sh
COFFEE_ANSWERS_DIR=/tmp/coffee-answers swift test --filter CoffeeTests.testOptInExportOfRealHelperAnswersForPublicSchemaValidation
SYSTEM_MONITOR_MEASURE=1 swift test --filter SystemMonitorTests.testOptInNativeMetricsReadCost
```

The Coffee command exports five actual helper answers. Validate that fresh export
with the locked standard JSON Schema validator:

```sh
uv run --locked script/check_coffee_answers.py --answers-dir /tmp/coffee-answers
```

By default this checks the manifest, all five answers and requested operation
inputs against the clean `.build/checkouts/Spinnet/PluginAPI` at the revision in
`Package.resolved`. Run `swift package resolve` first on a clean checkout.
For a joint change, explicitly pass `--host-plugin-api /path/to/Spinnet/PluginAPI`.
Optional `format` annotations are not asserted. Unsupported ICU `pattern`
expressions fail validation; this Python check does not establish Host acceptance.
Export alone does not validate the answers. Neither export nor validation runs
native keep-awake effects. The System Monitor command reports 1000 fresh native reads
with p50/p95 timings and output sizes. Its normal functional test still checks
late-answer rejection, physical-memory totals and the output-size bound.

Check Homebrew's eight generated entry scripts and manifest IDs/scripts without
writing files. After resolving the pinned dependency, exercise generation and
schema validation failures and their write boundaries:

```sh
uv run --no-project python Sources/Homebrew/scripts/build.py --check
uv run --no-project python -B -m unittest discover -s Tests/Tooling -v
```

Run the generator without `--check` after editing `Sources/Homebrew/`; it also
removes retired `brew*.js` entry scripts. Both tools resolve repository paths
from their own location, so they also work when invoked from another directory.
For JavaScript syntax, run `node --check` on the generated entries.
Native resource measurements remain opt-in.

Plugin workflow and package behaviour live here. The Host repository owns
authority checks, native rendering and the public [Documented Plugin
Interface](https://github.com/vulpsecula/Spinnet/tree/main/PluginAPI). Each current
package declares `"engines": {"spinnet": "^1.0.0"}` and uses the single current
catalogue, SDK and schemas. Only caret `^M.m.p` and exact `M.m.p` compatibility
ranges are supported. Legacy `api_level` and `candidate_contracts` declarations
are refused; package versions and test dependency pins remain independent.

To try a Host change together with a Plugin change, edit this package's SwiftPM
dependency locally (or use `swift package edit Spinnet --path /path/to/Spinnet`),
and install this checkout's packages into a Host built from that change:

```sh
/path/to/Spinnet/script/build_and_run.sh --install-plugins /path/to/SpinnetPlugins/Plugins --verify
```

Neither repository contains a git submodule or a git dependency on the other in
the reverse direction.

For a new Official Plugin, add its normally installable package under `Plugins/`,
declare Host compatibility and this repository as its Update Source, preserve IDs
and exact upstream notices, and add public kit tests here. Being official grants
no extra authority; additions need an implemented public contract before
onboarding. Emoji remains an external proof workload.

## Covering an App's actions

A Plugin offers only the Commands its manifest declares; Spinnet does not read
an App's actions. A Plugin with `control_external_app` or `open_app_links`
therefore keeps a record in
`Tests/Fixtures/AppInterfaces/<Package>.json` of every entry point the App
documents (URL scheme, scripting dictionary or automation guide). Give each one
its `commands`, or the reason it is `omitted`. `swift test` fails on a missing
record, an entry with neither, or a Command the record does not name.

Before releasing such a Plugin, find Apps updated since their record was checked:

```sh
CHECK_INSTALLED_APPS=1 swift test --filter AppInterfaceCoverageTests
```

For each one reported, read the record's `source` again, add what is new and set
`checked_app_version`.

## App Scripts

A Plugin controls an App through AppleScript handlers it packages under
`scripts/` and declares in `app_scripts`; see [App
Scripts](https://github.com/vulpsecula/Spinnet/blob/main/PluginAPI/reference/app-scripts.md).
Spinnet's Host knows none of the Apps, so a new one needs no Host change except
an entry in its list of Official Plugins. `AppScriptPluginTests` compiles every
packaged script whose App is installed and checks each call against the
handlers. Recorded answers do not establish what the App does: run every
Command once in the App before releasing.

## Writing Plugin text

Write plain, short and specific English for every official Plugin, and ship a
Simplified Chinese translation with it.

- **Use the tool's own words.** Name Commands and sections after the wrapped App
  or CLI (for Homebrew: `List`, `Outdated`, `Cleanup` and `Autoremove`,
  never an invented `Update Catalog`). Keep one name for an action across its
  Command, button, progress text and result.
- **Keep Command titles short.** Write titles that stand alone in a Slot under
  the Plugin's icon, without repeating the Plugin's name.
- **Say what each permission is for.** People agree to all of a Plugin's access
  at once and few read it closely, so give every Capability one sentence in
  `capability_purposes`: what this Plugin does with it, in words they know from
  its Commands ("Copies the paths or names of the selected items."). Say what
  happens, never that it is allowed or needed, and declare nothing a Command
  does not use.
- **Hide implementation terms.** Say "Spinnet", never "the Host", and keep
  internal names out of text people read.
- **Reserve `…` for extra input.** End a button or menu item with `…` only when
  the user must supply more input before it acts, not when it opens a
  confirmation dialog (`Clear History`). Keep `…` on work in progress
  (`Loading…`) and search placeholders.
- **Avoid dot separators.** Prefer a comma, colon, parentheses or a sentence
  over `•` or `·`, using a dot only when no clearer punctuation fits.
- **Localize every displayed string.** Keep English source text in
  `manifest.json` and scripts, pass every string a script shows to
  `spinnet.localized(text, values)` and store Simplified Chinese translations in
  `localizations/zh-Hans.json` as a flat JSON object mapping English text to its
  translation. See the [localization
  reference](https://github.com/vulpsecula/Spinnet/blob/main/PluginAPI/reference/localization.md).
- **Write whole sentences and use IDs.** Use `{name}` placeholders in complete
  sentences instead of joining fragments. Use IDs in code, and never branch on
  or store display text.
- **Check copy with `agy` and `swift test`.** Draft, review and translate text
  with `agy --model gemini-4-carbon-high`, then check the result. Run `swift
  test` so `PluginCopyTests` fails on missing or unused translations, text not
  passed to `spinnet.localized`, dot separators and unneeded `…`. Read every
  line yourself to verify tool vocabulary and natural wording.

## Choosing icons

A Plugin that stands for one App takes the App's own icon, as a 256 pixel sRGB
PNG in `icons/app.png`. Draw it from the App itself, not from an alias, which
adds an arrow. Every other Plugin, and every Command, takes the first of these
that fits:

1. an SF Symbol for the same thing. The oldest macOS in `Package.swift` must
   have it, and it must not be one that Apple keeps for its own products and
   features, such as `icloud` and `translate`;
2. a [Lucide](https://lucide.dev) icon, as for Homebrew. A manifest cannot name
   one, so package its shape as a one-colour PDF with `"template": true`, its
   lines 1.75 wide on the 24 grid and its page 23.4, the size at which a Menu
   shows it like a Lucide icon. Put Lucide's licence (ISC, and MIT for the icons
   from Feather) beside it, and name the icon in the package's `NOTICE`;
3. the icon of the App it works with;
4. a template PDF drawn in the style of SF Symbols, only when none of these
   exists.

## Releasing

Each Plugin version is published as its own GitHub Release, under the names the
Host's [Update Source](https://github.com/vulpsecula/Spinnet/blob/main/PluginAPI/reference/update-source.md)
contract looks up:

| Part | Value |
| --- | --- |
| Tag | `<id>/v<version>`, such as `com.spinnet.bob/v1.1.0` |
| Asset | `<id>.spinnetplugin.zip`, holding exactly the package folder |

To release a Plugin, bump `version` in its `manifest.json` (SemVer `M.m.p` with an
optional `-prerelease`, never `+build` metadata) above its highest released
version, commit and push to `main`. The
[Release Plugins](.github/workflows/release.yml) workflow then runs `swift test`
on macOS and, when it passes, publishes every version that has no release yet,
tagging the pushed commit. It can also be run by hand from the Actions tab,
optionally with a Plugin id to publish that Plugin alone. A version with a `-prerelease`
part is published as a GitHub prerelease, which the Host does not offer, and no
release is marked as the repository's latest.

A published version never changes: when a package's contents (its folder name
included) differ from its released asset and its version was not bumped, or its
version is not higher by SemVer than the highest released version of that id,
the workflow fails and publishes nothing. Tags and releases are never rewritten
or deleted by the tooling; to withdraw a version, publish a higher one.

A Plugin is blocked when its tag already exists without a release, its release is
a draft, or the release lacks its asset, as an interrupted run can leave behind.
The others are still planned and published, and the run then fails naming the
blocked Plugin. To recover, open the tag's release on GitHub and check that it
was never published (a draft, or no release at all, has not reached anyone).
Then delete the orphan draft release, or the tag
(`gh release delete <id>/v<version> --cleanup-tag` or
`git push origin :refs/tags/<id>/v<version>`), and run the workflow again. If the
version was ever public, bump the version instead.

Recommended repository settings, not configured by this repository: a tag
ruleset (tag protection) for `*/v*` that blocks updates and deletions, and
GitHub's immutable releases, so a published tag and asset cannot change.
Deleting an orphan tag then needs a ruleset bypass.

`script/release_plugins.py` (Python standard library, plus the `gh` CLI for
GitHub) builds each asset deterministically: sorted entries, fixed timestamps
and permissions, deflated, with every file in the package folder, licences and
notices included, and Finder junk such as `.DS_Store` left out. Before
publishing, it refuses a manifest whose id, version or `update_source` breaks the
Host's rules, an asset over the Host's size or entry bounds, and a `Plugins/`
folder with uncommitted, untracked or git-ignored files, so an asset holds
exactly the committed files. `--only <plugin-id>` (repeatable) limits `build`,
`plan` and `publish` to those Plugins. Dry runs:

```sh
# Build every asset without asking GitHub.
uv run --no-project python script/release_plugins.py build --out tmp/dist
# List released, unreleased and blocked versions and compare released ones with
# GitHub (needs `gh auth login`); --out also keeps the built assets.
uv run --no-project python script/release_plugins.py plan --out tmp/dist
uv run --no-project python script/release_plugins.py publish --only com.spinnet.bob --dry-run
```

`publish` creates the missing releases from a clean checkout at `HEAD`; the
workflow runs it, so it is rarely run by hand. `swift test` includes
`ReleaseAssetTests`, which builds every asset with the script and has the Host's
own updater unpack, offer and apply each one against recorded GitHub answers.
After a release, check it on github.com with the Host's updater over the real
network: it installs the repository's package as version `0.0.0-0`, expects the
released version to be offered without refusals, applies it and compares the
installed files with the package.

```sh
SPINNET_LIVE_RELEASE=com.spinnet.bob swift test --filter ReleaseAssetTests.testOptInLiveReleaseIsOfferedAndAppliedFromGitHub
```

Homebrew package changes request Host-owned Tasks; the Plugin supplies neither
shell commands nor passwords. The current Host runs native Homebrew as the user,
with system sudo/PAM authentication where needed.

Smart Jump recognises links, DOI identifiers, Bilibili AV/BV numbers, local
paths and arithmetic; other text becomes a web search. The first target in a
passage wins. A path keeps the spaces in its names and ends where the words
after it read as the sentence around it. When no path the text could name
exists, Smart Jump searches the web for the text instead, on a Host that reports
`path_not_found`; an earlier Host says that the file does not exist.
Downloads open in the default browser. In the Library's Plugin Settings,
edit the search engines row by row, each a name and an https URL with
`{query}`; the first is the default (Google initially). Arithmetic, or running
with no selection, opens a view whose field previews its target while typing.
Copying a result and opening a local path each require their own grant.

See [HISTORY.md](HISTORY.md) for the preserved history and licence provenance.
