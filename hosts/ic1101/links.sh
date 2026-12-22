# Host-specific dotfiles for laptop "ic1101"

# Wayland compositor & Quickshell desktop shell (Tokyo Night technical style)
link hosts/ic1101/hypr                  "$HOME/.config/hypr"
link hosts/ic1101/quickshell            "$HOME/.config/quickshell"
link hosts/ic1101/fuzzel                "$HOME/.config/fuzzel"

# Kitty host override (included by common/kitty.conf via globinclude) + workspace themes
link hosts/ic1101/kitty/local.conf      "$HOME/.config/kitty/local.conf"
link hosts/ic1101/kitty/ws-ink.conf     "$HOME/.config/kitty/ws-ink.conf"
link hosts/ic1101/kitty/ws-rose.conf    "$HOME/.config/kitty/ws-rose.conf"
link hosts/ic1101/kitty/ws-synth.conf   "$HOME/.config/kitty/ws-synth.conf"
link hosts/ic1101/kitty/ws-phosphor.conf "$HOME/.config/kitty/ws-phosphor.conf"
link hosts/ic1101/kitty/ws-gruvbox.conf "$HOME/.config/kitty/ws-gruvbox.conf"

# Alacritty base + Hyprland workspace themes (fallback)
link hosts/ic1101/alacritty             "$HOME/.config/alacritty"

# GTK-3 / GTK-4 Tokyo Night dark styling & MIME defaults
link hosts/ic1101/gtk-3.0/settings.ini  "$HOME/.config/gtk-3.0/settings.ini"
link hosts/ic1101/gtk-4.0/settings.ini  "$HOME/.config/gtk-4.0/settings.ini"
link hosts/ic1101/gtk-4.0/gtk.css       "$HOME/.config/gtk-4.0/gtk.css"
link hosts/ic1101/mimeapps.list         "$HOME/.config/mimeapps.list"
link hosts/ic1101/applications/firefox-esr.desktop "$HOME/.local/share/applications/firefox-esr.desktop"

# Background email-sync timer & IMAP IDLE push listener (goimapnotify)
link hosts/ic1101/systemd/user/email-sync.service   "$HOME/.config/systemd/user/email-sync.service"
link hosts/ic1101/systemd/user/email-sync.timer     "$HOME/.config/systemd/user/email-sync.timer"
link hosts/ic1101/systemd/user/goimapnotify.service "$HOME/.config/systemd/user/goimapnotify.service"

# Hardware / kernel module overrides (installed only with --system)
system_file hosts/ic1101/etc/modprobe.d/module-blacklist.conf /etc/modprobe.d/module-blacklist.conf
system_file hosts/ic1101/etc/modprobe.d/iwlwifi.conf          /etc/modprobe.d/iwlwifi.conf
