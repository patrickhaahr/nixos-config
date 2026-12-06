# nixos-config

The NixOS and Home Manager configuration for these hosts and their users.

## Desktop

**Desktop session**:
What the user gets after logging in: keybinds, startup apps, where windows open, and monitor layout, independent of the window manager.
_Avoid_: WM config, niri config

**Window manager adapter**:
The aspect that turns the desktop session into one window manager's config and session command.
_Avoid_: WM module

**Background startup**:
An app started at login on a non-home workspace without taking focus.
_Avoid_: autostart workspace

## Homelab

**Kept URL**:
A name a service had before it moved to NixOS and still serves, because apps, git remotes and passkeys are bound to it.
_Avoid_: legacy URL, vanity domain

**Disposable boot drive**:
A host's boot stick, holding only NixOS, so reinstalling it never loses anything.
_Avoid_: system disk

**State**:
Data a service cannot rebuild, kept off the boot drive and backed up.
_Avoid_: data, config

**Migrated marker**:
The `.migrated` file in a service's state directory on lili; the service starts only once it exists, which is after its state has moved onto the HDD.
_Avoid_: init flag, ready file

**Media host**:
The host whose disk holds the media tree and exports it read-only: the pi until cutover, then lili.
_Avoid_: NFS server, media server

**Media tree**:
The directory on the media host that holds the libraries Jellyfin serves and qBittorrent's downloads, written through the `media` group.
_Avoid_: media share, downloads folder

