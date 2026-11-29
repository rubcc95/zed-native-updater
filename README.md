# zed-native-updater

Stable and Nightly [Zed](https://github.com/zed-industries/zed) builds compiled with
`-C target-cpu=<your CPU>` that **keep themselves up to date**: Zed detects
your CPU and each new version, asks GitHub Actions to build it for that CPU
and installs it.

## Getting started

1. Install the **bootstrap build** for your system over your current Zed
   (your settings and extensions are kept).

   **Linux and macOS**: one command, which works like Zed's official
   `install.sh` and so replaces an official installation:

   ```sh
   curl -fsSL https://raw.githubusercontent.com/rubcc95/zed-native-updater/main/install.sh | sh
   ```

   - Linux: into `~/.local/zed.app`, with the `zed` command and the menu entry.
   - macOS: into `/Applications`, with the `zed` command. Installed this way,
     Gatekeeper doesn't stop it although it is not signed by Zed Industries.

   For **Zed Nightly**, run it with `ZED_CHANNEL=nightly` (`... | ZED_CHANNEL=nightly sh`):
   it installs as "Zed Nightly", next to your stable Zed.

   A Zed installed with a package manager (apt, pacman, Flatpak, Snap) is not
   replaced, and Homebrew may put the official build back on `brew upgrade`:
   the script warns about both.

   **Windows**, or to install by hand: download the asset for your system from
   the [latest release](https://github.com/rubcc95/zed-native-updater/releases)
   (for Nightly, from the
   [`nightly` release](https://github.com/rubcc95/zed-native-updater/releases/tag/nightly),
   whose names end in `-nightly.<number>`):

   | System | Asset |
   |---|---|
   | Windows x64 | `zed-windows-x86_64-x86-64.exe` |
   | Windows ARM (Snapdragon X…) | `zed-windows-aarch64-generic.exe` |
   | Linux x64 | `zed-linux-x86_64-x86-64.tar.gz` |
   | Linux ARM (Raspberry Pi, Ampere, Graviton…) | `zed-linux-aarch64-generic.tar.gz` |
   | macOS Apple Silicon | `zed-macos-aarch64-apple-m1.dmg` |
   | macOS Intel | `zed-macos-x86_64-x86-64.dmg` |

   Bootstrap builds target the baseline of each architecture, so they run on
   any machine Zed supports.

2. That's it. As soon as Zed starts it detects your CPU and, if it is more
   specific than the bootstrap's, fetches (or requests) the same version built
   for it and offers "Restart to Update", without waiting for a new Zed
   version. From then on every new Zed version arrives optimized for your CPU.

## How it works

**Official Zed** checks for updates every hour (every 15 minutes on Nightly):

```
Is there a newer version?            no  → nothing to do
                                     yes → download the official build and
                                           offer "Restart to Update"
```

**This Zed** does the same check, but before downloading it looks for that
version built for your CPU:

```
Is there a newer version?            no  → nothing to do
                                     yes ↓
Is it already built for your CPU?    yes → download it and offer "Restart to Update"
                                     no  ↓
Ask GitHub to build it and wait      done → download it and offer "Restart to Update"
("Building Zed Update…")             failed → show "Native Build Failed" and
                                              let you choose what to do
```

Everything else is the official Zed: settings, extensions, the installer and
how updates are installed.

- Each build is shared: the first person with your CPU to need a version
  triggers the build, and everyone else with that CPU just downloads it.
- If a version can't be built, Zed tells you and lets you install the official
  one instead (see [When a build fails](#when-a-build-fails)).
- On Nightly, upstream publishes a new version every 12 hours and a build
  takes several, so you will usually be a little behind the official Nightly.
  Once an update is ready, Zed doesn't request another one until you restart.
- Connecting to remote machines over SSH still uses Zed's official servers.

## When a build fails

The title bar shows **Native Build Failed**, and nothing is installed until you
choose. Clicking it opens the run on GitHub, and its tooltip names the step
that failed. Next to it there are **Retry Build** and **Install Official**,
and whether Retry Build can be used depends on that step:

| Failure | Retry Build |
|---|---|
| Network or GitHub trouble (runner setup or lost, checkout, disk cleanup, clone, any `Download …` step, uploading the bundle, publishing), the 6 h time limit or a cancelled run | Enabled |
| Anything else: invalid CPU, the patch doesn't apply, compilation or packaging errors | Disabled: building again would fail the same way until the repository is fixed, as its tooltip explains |

Some of Zed's own build scripts download files while they compile or package.
A network error there counts as a compilation or packaging error.

- **Retry Build** requests the build again and goes back to "Building Zed
  Update…".
- **Install Official** downloads the official release, as official Zed would.
  **The official build doesn't come back to native builds.** To return, install
  a [bootstrap build](#getting-started) again.

Zed never requests a failed build again by itself, with two exceptions:

- **The repository fixed it.** On every check (at startup and then every hour,
  or every 15 minutes on Nightly), Zed compares the commit the failed run was
  made from with the repository's branch. If the patch, `scripts/` or
  `build.yml` changed since, it requests the build again by itself. Other
  changes, like this README, don't count. "Check for Updates" makes Zed notice
  a fix right away.
- **A newer version comes out.** Failures of an older version don't count, so
  Zed requests the build of the new one as usual.

None of this applies when Zed can't tell how the build went, and it stays on
its version: a request service that rejects the request or a successful run
that publishes nothing show "Failed to Update", and an unreachable GitHub is
retried quietly on the next check, like any other network error.

## CPU detection

| Platform | Source | Examples |
|---|---|---|
| x86_64 (Windows, Linux, Intel Mac) | `cpuid` vendor/family/model; unknown models fall back to the highest `x86-64-v4/v3/v2` level supported | `skylake`, `alderlake`, `znver4` |
| macOS ARM | `machdep.cpu.brand_string` | `apple-m1` … `apple-m4` |
| Windows ARM | processor name | `oryon-1` |
| Linux ARM | `/proc/cpuinfo` implementer/part | `cortex-a76`, `neoverse-n1`, `apple-m2` |

When the CPU can't be identified, the CPU the installed build was made for is
kept.

Whenever the detected CPU differs from the one the running build was made for
(right after installing a bootstrap build, after moving to another machine or
after forcing one below), Zed installs the same version built for it straight
away, as if it were an update. If that build fails, **Install Official** is
still offered, but there is little point to it: it brings the same version
without native updates.

To force a CPU, create `native_update.json` in Zed's config directory
(`%APPDATA%\Zed` on Windows, `~/.config/zed` on Linux and macOS):

```json
{
  "cpu": "znver4",
  "repository": "rubcc95/zed-native-updater",
  "request_url": "https://zed-native-updater.rubcc95.workers.dev"
}
```

All fields are optional. Names are LLVM's
(`rustc --print target-cpus --target <triple>`); **don't use `native`**, on
GitHub it would mean the runner's CPU.

## Setting up your own copy

1. A **public** repository with this content (Actions minutes are free for
   public repositories).
2. A fine-grained **token** (Settings → Developer settings → Fine-grained
   tokens):
   - *Repository access*: only this repository.
   - *Permissions*: **Actions: Read and write**. Nothing else.
3. Create a Cloudflare Worker (the free plan is enough) connected to this
   repository, so every push redeploys it, with this **Deploy command**:

   ```sh
   npx wrangler deploy worker.js --name zed-native-updater --compatibility-date 2026-11-01 --keep-vars
   ```

   In its Settings → Variables and Secrets add:
   - the **secret** `GITHUB_TOKEN` with the token above;
   - the variable `GITHUB_REPOSITORY` with your repository (`owner/name`).
4. Store your worker's URL
   (e.g. `https://zed-native-updater.<subdomain>.workers.dev`) as the
   repository **variable** `NATIVE_REQUEST_URL`
   (Settings → Secrets and variables → Actions → Variables). Without it,
   builds have no request service and never ask for new builds.
5. Run the bootstrap builds by hand: Actions → **Build** → *Run workflow* with
   each `os`, `arch` and baseline `cpu` from the table above. Run them with
   `channel` `nightly` as well if you want Nightly.

## The request service

Installed builds ask for new builds with an unauthenticated
`POST <request_url>/request` with `{"os", "arch", "cpu", "channel"}`
(`channel` is `stable` or `nightly`, and `stable` when missing). The worker checks
the target and dispatches the workflow with the token, which only exists as a
Worker secret and never leaves it. So anyone can request builds, as before,
but nobody can use the token to cancel runs or disable the workflow.

When the token expires, replace the `GITHUB_TOKEN` secret in the Worker's
settings. Installed builds keep working; nothing has to be rebuilt.

The free Workers plan allows 100,000 requests a day. Clients only call the
worker when a build is missing, and status checks go straight to GitHub.

## When upstream breaks the patch

The job fails at the "Apply patch" step and GitHub notifies you by email.
Installed builds that check for that version show "Native Build Failed" with
**Retry Build** disabled (see [When a build fails](#when-a-build-fails)), so
update the patch soon:

```bash
bash scripts/regenerate-patch.sh 1.31.0   # moves .work/zed to v1.31.0 and applies the patch
# resolve conflicts in .work/zed, if any
bash scripts/regenerate-patch.sh          # regenerates native-auto-update.patch
git commit -am "Update the patch for v1.31.0" && git push
```

Installed builds then notice the new patch on their next check and request the
build by themselves.

The patch covers `crates/auto_update` and, for the title bar buttons,
`crates/title_bar`. In upstream's files it only adds lines and changes none, so
that it keeps applying for as many versions as possible: keep it that way when
resolving conflicts.

The same patch is used for Stable and Nightly; to update it for Nightly, start
with `bash scripts/regenerate-patch.sh nightly`.

## Known limitations

- "Native Build Failed" disappears for a moment while Zed checks for updates,
  and until the next check if that check fails (e.g. offline). Upstream Zed does
  the same with "Restart to Update".
- Free runners have 4 vCPUs (3 on Apple Silicon): a build takes several hours
  (the job limit is 6 h).
- Binaries are not signed: SmartScreen (Windows) or Gatekeeper (macOS) may
  warn on the **first** manual install. Later updates don't go through that.
- macOS builds are ad-hoc signed, without Zed Industries' identity: universal
  links don't work, and macOS may ask again for keychain access after an
  update.
