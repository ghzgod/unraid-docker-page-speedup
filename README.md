# Unraid Docker Page Speedup

An Unraid plugin that makes the **Docker** page load dramatically faster **and**
reduces its CPU/GPU load on systems with many containers, with a settings page
to tune both.

## Three optimizations

### 1. Page-load speedup (template caching)

Every time the Docker page renders, Unraid's `DockerClient.php` calls
`getTemplateValue()` about **nine times per container** (WebUI, MyIP, Shell,
Registry, Support, Project, DonateLink, ReadMe, icon). Each call **re-parses
every container-template XML on the USB flash** from scratch, with no caching, so the
work is `O(containers × ~9 fields × templates)`. On a busy box that's tens of
thousands of flash reads on **every page load** (1–2 minute loads).

The plugin adds two in-request caches to `DockerClient.php`:

- `getTemplates()` memoizes the template directory listing per request.
- `getTemplateValue()` parses each template XML at most once per request.

Behaviour is identical; only the redundant flash reads are removed.
`O(containers × fields × templates)` → `O(templates)`.

**Measured on a busy server (well over 100 containers), real `getAllInfo()`:**

| Load type | Stock | With plugin | Speedup |
|---|---|---|---|
| Cold (cache empty / after boot) | 38.46 s | 4.10 s | ~9× |
| Warm (steady state) | 3.93 s | 0.07 s | ~56× |

### 2. Docker stats refresh interval (CPU/GPU load)

While the Docker page is open, Unraid's `nchan/docker_load` pusher runs
`docker stats` on **every** container **every second** and the browser repaints
the whole table each second, which is heavy on CPU and on the client GPU. The plugin lets
you throttle that interval (default **5 s**), sharply cutting the load. Setting it
to `1` is the Unraid stock behaviour.

### 3. Live stats in the browser (single-pass updates)

On every stats refresh, the stock page searches for the CPU and memory label of
each running container separately. Firefox walks the whole page for each search,
so 150 running containers mean about 300 full page walks per refresh. The plugin
finds all the labels in one search per refresh and only rewrites the ones that
changed. The page looks and behaves the same, so there is no setting for it.

## Settings

**Settings → Utilities → Unraid Docker Page Speedup** (or click the plugin's bolt icon on
the Plugins page):

- **Page-load speedup**: Enabled / Disabled (Disabled restores the stock file).
- **Docker stats refresh interval**: 1 (stock) / 2 / 3 / 5 / 10 / 15 seconds.

Config persists at `/boot/config/plugins/docker.page.speedup/docker.page.speedup.cfg`.

## How it works / safety

- The webGUI lives in RAM and is rebuilt stock on every boot, so the patches are
  re-applied at boot. This uses Unraid's **documented** behaviour: at boot
  `rc.local` runs `plugin install` for every `.plg` in `/boot/config/plugins`,
  which runs the plugin's install script (`apply.sh`).
- **Config-driven and idempotent**. `apply.sh` reads the saved config and makes the
  live files match; never double-patches.
- **Anchor-guarded**. The `DockerClient.php` and `DockerContainers.page` patches only
  edit if every exact code anchor matches, so on any Unraid build whose code differs
  they do nothing (verified: they abort and leave the file byte-for-byte untouched).
- **Verified**. Builds and checks each patched file on a side copy (`php -l`), saves
  the stock file, then swaps the copy in. If any step fails, the stock file stays
  in place.
- **Reversible**. A stock backup of each file is kept; uninstall restores them all,
  and a reboot restores stock regardless. Logs to syslog tag `docker-page-speedup`.

> Note: there is no official Unraid hook to change these functions, so the plugin
> patches three stock webGUI files (`DockerClient.php`, `nchan/docker_load`,
> `DockerContainers.page`) in place.
> This is inherently invasive by necessity, but done with the safeguards above.

Verified on **Unraid 7.2.3 → 7.4.1**. The live-stats patch matches the stock page of
every stable release from 6.12.0 to 7.4.1.

## Install

**Plugins → Install Plugin**:

```
https://raw.githubusercontent.com/ghzgod/unraid-docker-page-speedup/main/docker.page.speedup.plg
```

## Uninstall

Remove it from the **Plugins** page. That restores stock `DockerClient.php`,
`docker_load` and `DockerContainers.page`.

## Build

`./build.sh [version]` regenerates `docker.page.speedup.plg` from `src/` (inline,
secret-free).
