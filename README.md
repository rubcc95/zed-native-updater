# zed-native-updater

Stable [Zed](https://github.com/zed-industries/zed) builds compiled with
`-C target-cpu=<your CPU>` that **keep themselves up to date**: Zed detects
your CPU and each new version, asks GitHub Actions to build it for that CPU
and installs it.

## Getting started

1. Download the **bootstrap build** for your system from the
   [latest release](https://github.com/rubcc95/zed-native-updater/releases)
   and install it over your current Zed (your settings are kept):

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

2. That's it. On its next update check Zed detects your CPU, fetches (or
   requests) the build for it and offers "Restart to Update". From then on
   every new Zed version arrives optimized for your CPU.

If you later swap your CPU, Zed switches to the matching build on its own.
Moving to an **older** CPU that lacks instructions the installed build uses is
the exception: Zed would crash on startup before it can update, so reinstall
the bootstrap build first.

## How it works

```
Zed (native build), every hour
 ├─ Detect the CPU (or read native_update.json)
 ├─ Official Zed API → newer stable version?
 │   or the installed build is for a different CPU?        no → nothing to do
 ├─ Does the `builds` branch have vX.Y.Z/zed-<os>-<arch>-<cpu>.json
 │   for that version and CPU?                              yes → download from release vX.Y.Z,
 │                                                                verify SHA-256, install
 ├─ Is a run for that CPU in progress?                      yes → wait ("Building Zed Update…")
 ├─ Did the last run for that CPU fail on this version?     yes → error (retry with "Check for Updates")
 └─ Ask the request service (worker/) to dispatch the `build` workflow and wait
```

- The workflow only takes `os`, `arch` and `cpu`; it resolves the version
  itself from the official Zed API (always the current stable one).
- It clones the official `vX.Y.Z` tag, applies `patches/`, adds `target-cpu`
  and packages with Zed's own bundle scripts (Inno installer on Windows,
  `.tar.gz` on Linux, `.dmg` on macOS), so installing works as usual.
- The installer goes to release `vX.Y.Z` and its metadata (version, CPU,
  SHA-256) to `vX.Y.Z/` in the `builds` branch, so releases only list
  installers. The metadata is committed last: it marks the build as ready.
- Every build embeds this repository, its CPU and the URL of the request
  service, so the installed version does the same on the next update. No
  GitHub credential is embedded: reads use the public API without
  authentication.
- Duplicate builds are avoided: the client does nothing while a run is in
  progress, and the workflow uses `concurrency` per target and finishes in
  seconds if the build is already published.
- Only CPUs known to `rustc` are accepted.
- The SSH `remote_server` is still downloaded from the official servers.

## CPU detection

| Platform | Source | Examples |
|---|---|---|
| x86_64 (Windows, Linux, Intel Mac) | `cpuid` vendor/family/model; unknown models fall back to the highest `x86-64-v4/v3/v2` level supported | `skylake`, `alderlake`, `znver4` |
| macOS ARM | `machdep.cpu.brand_string` | `apple-m1` … `apple-m4` |
| Windows ARM | processor name | `oryon-1` |
| Linux ARM | `/proc/cpuinfo` implementer/part | `cortex-a76`, `neoverse-n1`, `apple-m2` |

When the CPU can't be identified, the CPU the installed build was made for is
kept.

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
   repository, with `worker/` as its root directory, so every push redeploys
   it. In its Settings → Variables and Secrets add:
   - the **secret** `GITHUB_TOKEN` with the token above;
   - if this is a fork, the variable `GITHUB_REPOSITORY` (`owner/name`).
4. If this is a fork, store your worker's URL
   (e.g. `https://zed-native-updater.<subdomain>.workers.dev`) as the
   repository **variable** `NATIVE_REQUEST_URL`
   (Settings → Secrets and variables → Actions → Variables). Without it,
   builds use `https://zed-native-updater.rubcc95.workers.dev`.
5. Run the bootstrap builds by hand: Actions → **build** → *Run workflow* with
   each `os`, `arch` and baseline `cpu` from the table above.

## The request service

Installed builds ask for new builds with an unauthenticated
`POST <request_url>/request` with `{"os", "arch", "cpu"}`. The worker checks
the target and dispatches the workflow with the token, which only exists as a
Worker secret and never leaves it. So anyone can request builds, as before,
but nobody can use the token to cancel runs or disable the workflow.

When the token expires, replace the `GITHUB_TOKEN` secret in the Worker's
settings. Installed builds keep working; nothing has to be rebuilt.

The free Workers plan allows 100,000 requests a day. Clients only call the
worker when a build is missing, and status checks go straight to GitHub.

## When upstream breaks the patch

The job fails at the "Apply patches" step and GitHub notifies you by email.
Installed builds stay on their current version and show the error. To update
the patch:

```bash
bash scripts/regenerate-patch.sh 1.31.0   # moves .work/zed to v1.31.0 and applies the patch
# resolve conflicts in .work/zed, if any
bash scripts/regenerate-patch.sh          # regenerates patches/0001-native-auto-update.patch
git commit -am "Update the patch for v1.31.0" && git push
```

Then "Check for Updates" in Zed requests the build again.

## Known limitations

- Free runners have 4 vCPUs (3 on Apple Silicon): a build takes several hours
  (the job limit is 6 h).
- Binaries are not signed: SmartScreen (Windows) or Gatekeeper (macOS) may
  warn on the **first** manual install. Later updates don't go through that.
- macOS builds are ad-hoc signed, without Zed Industries' identity: universal
  links don't work, and macOS may ask again for keychain access after an
  update.
