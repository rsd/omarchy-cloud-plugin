# Folio Clouds

Folio is the file manager of Omarchy 4.6 and newer. **Folio Clouds** is a small
add-on (a Folio "plugin") that puts your mounted clouds in Folio's sidebar, one
click from anywhere. It is optional, and nothing installs it for you.

## What you get

- A **Clouds** section in Folio's sidebar with one entry per cloud that is
  mounted right now. Click one to open it at `~/Cloud/<name>`.
- A **Clouds** view (from Folio's list of views) with the same clouds, and under
  each name the kind of service it is, such as `drive`, `onedrive` or `s3`. Select
  one to see where it is mounted: the folder your `~/Cloud/<name>` leads to,
  never another user's mount of a cloud with the same name.
- With nothing mounted, the sidebar section is hidden and the view says "No clouds
  are mounted".

It follows the bar icon: mount or unmount a cloud from the panel or the app, and
Folio shows or drops it within about 5 seconds.

It only shows what is mounted. Folio never mounts anything, and it shows no
warnings or error marks: a cloud that failed to mount is simply not listed. Mount
problems stay in the bar icon, the panel and the app ([troubleshooting.md](troubleshooting.md)).

## Install, update, remove

The easy way: open the app (**Configure…**), press `4` for **Maintenance** and
choose the **Folio Clouds** row.

- **Enter** installs it, or updates it when the row says it differs from this
  version.
- **`d`** removes it, after asking. Your mounts and files are not touched.
- **`r`** checks the state again.

The row says what it can do: both keys are off when Folio is not installed, and
when the app cannot tell the state (the details say why). Details:
[tui.md](tui.md#maintenance).

Afterwards press **F5 in Folio** (or restart it): Folio reads its plugins only
when it starts and on F5.

After you update Omarchy Cloud, running `./install.sh` again refreshes the plugin
by itself, but only if you had installed it. Without it, `install.sh` never
installs it. `./install.sh --uninstall` removes it ([install.md](install.md)).

## From a terminal

The installer puts a script in `~/.local/bin`:

```bash
install-folio-clouds-plugin-support.sh status      # prints one word
install-folio-clouds-plugin-support.sh install     # install, or update
install-folio-clouds-plugin-support.sh uninstall   # remove
```

`status` prints exactly one word and exits with a matching code, so a script can
use either:

| Word | Exit | Meaning |
|---|---|---|
| `installed` | 0 | The plugin is there and up to date |
| `outdated` | 3 | It is there but differs from this version: `install` updates it |
| `not-installed` | 4 | It is not there |
| `folio-missing` | 5 | There is no `folio` command: Folio is not installed |

When it cannot tell, it prints no word, says why on stderr and exits 1. That
happens when the plugin's folder is a link, is not a folder, or is not yours: the
script then refuses to install or remove it, and changes nothing. Move it aside
yourself, or remove it, and try again. A wrong use of the script exits 64.
`install` without Folio exits 5.

`install` and `uninstall` change only one folder, `~/.local/share/folio/plugins/cloud`
(under `$XDG_DATA_HOME` when you have set it to an absolute path). Folio ignores a
plugin that other users can write to, so the script sets the permissions itself.

## What it needs

Folio itself, and `systemctl` and `jq` (both are part of a normal Omarchy). A
cloud's service type is read with `rclone`; if rclone is missing or slow, the
clouds are still listed, only without the type under the name. The same goes for
an encrypted rclone config: the check never asks for its password and never runs
a password command you have set (`RCLONE_PASSWORD_COMMAND`).

## Why it is built this way

- **It lists mounted clouds only.** Folio shows no error states, so a cloud that
  is starting or failed would only be an entry that opens an empty folder. The bar
  icon and the app already report problems.
- **Folio does not mount.** Mounting and unmounting stay in the panel and the app,
  where they can ask, wait for open files and explain failures.
- **It is not installed by default.** Not everyone uses Folio, and the plugin
  changes a folder outside this plugin's own files, so you opt in.
- **It is re-read every 5 seconds.** That is the shortest interval Folio allows
  (its default is 15 seconds), chosen so Folio follows the bar icon quickly. Each
  check takes a moment, and it gives up on a slow `rclone` after 3 seconds so
  Folio never waits for it.

If something does not work, see
[troubleshooting.md](troubleshooting.md#the-clouds-section-is-missing-in-folio).
