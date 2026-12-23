# Host-specific dotfiles for desktop "devnull"

# Wayland compositor & Quickshell / Waybar
link hosts/devnull/hypr                 "$HOME/.config/hypr"
link hosts/devnull/waybar               "$HOME/.config/waybar"
link hosts/devnull/quickshell           "$HOME/.config/quickshell"
link hosts/devnull/fuzzel               "$HOME/.config/fuzzel"

# Terminal override (included by common/kitty.conf via globinclude)
link hosts/devnull/kitty/local.conf     "$HOME/.config/kitty/local.conf"

# GTK & MIME associations
link hosts/devnull/gtk-3.0/settings.ini "$HOME/.config/gtk-3.0/settings.ini"
link hosts/devnull/gtk-4.0/settings.ini "$HOME/.config/gtk-4.0/settings.ini"
link hosts/devnull/gtk-4.0/gtk.css      "$HOME/.config/gtk-4.0/gtk.css"
link hosts/devnull/mimeapps.list        "$HOME/.config/mimeapps.list"
link hosts/devnull/applications/firefox-esr.desktop "$HOME/.local/share/applications/firefox-esr.desktop"

# Host-specific helper scripts
link hosts/devnull/bin/audio-output     "$HOME/.local/bin/audio-output"
link hosts/devnull/bin/wm-term-status   "$HOME/.local/bin/wm-term-status"

# Logitech MX Master 3S rules (Solaar)
link hosts/devnull/solaar/rules.yaml    "$HOME/.config/solaar/rules.yaml"

# Background email-sync timer & IMAP IDLE push listener (desktop)
link hosts/devnull/systemd/user/email-sync.service   "$HOME/.config/systemd/user/email-sync.service"
link hosts/devnull/systemd/user/email-sync.timer     "$HOME/.config/systemd/user/email-sync.timer"
link hosts/devnull/systemd/user/goimapnotify.service "$HOME/.config/systemd/user/goimapnotify.service"

# On-demand WayVNC remote desktop (localhost-only, accessed via SSH tunnel)
link hosts/devnull/wayvnc                            "$HOME/.config/wayvnc"
link hosts/devnull/systemd/user/wayvnc.service       "$HOME/.config/systemd/user/wayvnc.service"
