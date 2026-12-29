# koreader-config

This KOReader plugins keeps fonts, settings, style tweaks and patches in a
Github repository to easily keep your KOReader devices in-sync between them.

I personally use them to sync my E-readers and my android devices so that
they have the same fonts.

This is my configuration. Fork it and change it to set your own changes :)

## Install

1. Copy `plugins/configsync.koplugin` into the `plugins` folder of KOReader:

| Platform   | Folder                           |
| ---------- | -------------------------------- |
| Kobo       | `.adds/koreader/plugins/`        |
| Kindle     | `koreader/plugins/`              |
| PocketBook | `applications/koreader/plugins/` |
| Android    | `/sdcard/koreader/plugins/`      |

2. Restart KOReader.
3. Open **Tools > More tools > Config sync**. It closes the open book first.

It downloads the files that changed, applies the settings and offers to restart.
The plugin updates itself the same way.

## Use your own configuration

1. Fork this repository and keep it public. The plugin reads the `main` branch.
2. Set `REPO` at the top of `plugins/configsync.koplugin/main.lua` to your fork.
3. Add or remove files:

| Path            | Contents                   |
| --------------- | -------------------------- |
| `settings.json` | KOReader settings to apply |
| `fonts/`        | font files                 |
| `styletweaks/`  | CSS style tweaks           |
| `patches/`      | user patches               |
| `icons/`        | custom icons               |
| `plugins/`      | other plugins              |

4. Run `./build.sh` to update `manifest.txt`, then commit and push.
5. Install the plugin from your fork.

Repeat step 4 after every change.

## Settings

`settings.json` uses the same keys as KOReader's `settings.reader.lua`. `all`
applies everywhere. `android`, `kindle`, `kobo`, `pocketbook` and `remarkable`
apply on top of it, on that platform only:

```json
{
  "all": { "cre_font": "Libron R" },
  "kobo": { "copt_line_spacing": 110 }
}
```

Settings you do not list stay as they are, also inside a table such as `footer`.
Lists are replaced as a whole.

### Settings of other plugins

Many plugins keep their settings in their own file in `settings/`. Use its path
as the key:

```json
{
  "all": {
    "settings/ZenOS/config.lua": { "search": { "substring": true } }
  }
}
```

Files that do not exist on the device are skipped. Never add files with logins or
tokens: the repository needs to be public for the plugin to work as-is.

## Shortcut

**Config sync** is also an action for gestures, profiles and plugins that run
KOReader actions, under **General**.

## Notes

- GitHub can take about 5 minutes to serve a new push.
- Files removed from the repository stay on the device.
- `cre_font` is the default for new books. Books you have already opened keep
  their font.

## Included fonts

- [Libron](https://github.com/nicoverbruggen/libron),
- [Literata](https://github.com/googlefonts/literata) and
- [Lora](https://github.com/cyrealtype/Lora-Cyrillic), under the SIL Open Font

License. `./build.sh --fonts` downloads their latest versions.
