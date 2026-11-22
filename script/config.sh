# shellcheck shell=bash disable=SC2034
# settings

readonly G0WM_URL=https://codeberg.org/frapank/G0wm.git
# wlroots 0.20.2, with the newer wayland 1.25.0, libdrm 2.4.131, xkbcommon 1.13.1,
# wayland-protocols 1.47 and pixman 0.46.4 it needs: Debian 13 has none of them
readonly WLR_URL=https://gitlab.freedesktop.org/wlroots/wlroots.git
readonly WLR_REV=d783533489e1f75d6886c2ab5c5960090ef268f8
readonly WLR_PREFIX=/usr/local/lib/wlroots-0.20
readonly WLR_DEPS=(
    'wayland https://gitlab.freedesktop.org/wayland/wayland.git 3e673a438b0a9749e3bdf5cac4befac86333024c'
    'libdrm https://gitlab.freedesktop.org/mesa/drm.git 6bfcfc725fbe0ece0918535556d61ee567b1ffff'
    'libxkbcommon https://github.com/xkbcommon/libxkbcommon.git 6f76d19db72b5d450e927b41e1e96cbe3252aba8'
    'wayland-protocols https://gitlab.freedesktop.org/wayland/wayland-protocols.git 88223018d1b578d0d8869866da66d9608e05f928'
    'pixman https://gitlab.freedesktop.org/pixman/pixman.git 9cc163c9da0fb4da430641715313d95a6ec466d9'
)
# libscfg 0.2.0 for the config of g0wm, not in Debian 13: in the same prefix
readonly SCFG_URL=https://codeberg.org/emersion/libscfg.git
readonly SCFG_REV=f7d74ce6c81e55976d85b824ba73c03f6c0f157a
readonly GEIST_URL=https://github.com/vercel/geist-font/releases/download/v1.7.2/geist-font-v1.7.2.zip
readonly GEIST_SHA256=7fc800d2ac6b92844895196e5041aca55d814c15db70c44f79b3b83ab82b04e2
readonly NERD_URL=https://github.com/ryanoasis/nerd-fonts/releases/download/v3.4.0/NerdFontsSymbolsOnly.tar.xz
readonly NERD_SHA256=7f8c090da3b0eaa7108646bf34cbbb6ed13d5358a72460522108b06c7ecd716a
# Papirus-Dark from Debian, the folders recolored by papirus-folders
readonly ICONS_DIR=/usr/share/icons/Papirus-Dark
readonly ICONS_COLOR=paleorange
readonly FOLDERS_URL=https://github.com/PapirusDevelopmentTeam/papirus-folders.git
readonly FOLDERS_TAG=v1.14.0
readonly FOLDERS_REV=0f838ee5679229e3a3e97e3b333c222c9e9615b4
readonly FOLDERS_BIN=/usr/local/libexec/papirus-folders
readonly OLD_ICONS_DIR=/usr/share/icons/AdwaitaLegacy
readonly CURSOR_URL=https://github.com/ful1e5/Bibata_Cursor/releases/download/v2.0.7/Bibata-Modern-Classic.tar.xz
readonly CURSOR_SHA256=7d3495864e5bbef02f5e77de760b2905903b63c71495a78ef6306d19a3b556d8
readonly CURSOR_DIR=/usr/share/icons/Bibata-Modern-Classic
readonly CURSOR_COLORS='0a0a0a e9e9e9 d8625e e0a86a c29d75 a8d8b5 93d9d9 88bcdb cba6ce'
readonly CURSOR_SIZE=20
readonly GRUB_THEME_URL=https://github.com/tomdewildt/minimal-grub-theme.git
readonly GRUB_THEME_REV=1f3fe66561f5e1f88e1467e0eb189117fd09e79c
readonly GRUB_THEME_DIR=/boot/grub/themes/minimal
# put in its theme.txt, written by script/g0wm-theme.py
readonly GRUB_COLORS=(desktop-color=#0a0a0a item_color=#b1b1b1 selected_item_color=#e9e9e9 color=#8a8a8a)
# 3 (brown) is the amber of the theme, the accent of the login
readonly VT_PALETTE=(0a0a0a d8625e 83b290 c29d75 79accb be95ba 6eb3b2 9d9d9d
    7d7d7d fb9795 a8d8b5 eac39a 9ed3f2 e5bbe1 93d9d9 ffffff)
readonly GRUB_QUIET_MARK='# debian-postinstall: no Loading messages'
readonly GRUB_BTRFS_URL=https://github.com/Antynea/grub-btrfs.git
readonly GRUB_BTRFS_REV=2fcfbe967637166b88dadd49c834807243a941bf
readonly HMALLOC_URL=https://github.com/GrapheneOS/hardened_malloc.git
readonly HMALLOC_REV=01df350c62441e163a8b9324fb7e156acdad2c1e
readonly HMALLOC_LIB=/usr/local/lib/libhardened_malloc-light.so
readonly TS=$(date +%Y%m%d-%H%M%S)
readonly LOG=/var/log/debian-postinstall-$TS.log
readonly BAK=/var/backups/debian-postinstall/$TS
readonly LOCK=/run/debian-postinstall.lock
readonly STATE=/var/lib/debian-postinstall
readonly BASHRC_LINE='[ -f "$HOME/.bashrc_dotfile" ] && . "$HOME/.bashrc_dotfile"'
readonly PROFILE_LINE='[ -f "$HOME/.bash_profile_dotfile" ] && . "$HOME/.bash_profile_dotfile"'
readonly SOURCES=/etc/apt/sources.list.d/debian.sources
readonly GRUB_D=/etc/default/grub.d
readonly COMPONENTS='main contrib non-free non-free-firmware'
# conffiles keep the local copy, the rest takes the package default
APT=(env DEBIAN_FRONTEND=noninteractive UCF_FORCE_CONFFOLD=1 NEEDRESTART_MODE=l apt-get -y -q
    -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold -o APT::Install-Recommends=false)

# do_packages reads PKG_<SECTION> by name
# shellcheck disable=SC2034
{
    PKG_CORE=(git build-essential ca-certificates)
    PKG_CLI=(bash bash-completion vim-nox neovim tmux universal-ctags fzf fd-find ripgrep bat
        xxd less binutils gdb ncurses-term wl-clipboard tree
        zoxide git-delta lazygit bear entr shellcheck nala)
    # taplo, zls, bash-language-server and yaml-language-server are not in Debian
    PKG_LSP=(clangd rust-analyzer)
    PKG_HARDEN=(nftables openssh-client python3)
    PKG_USB=(usbguard libnotify-bin)
    HARDEN_CMDLINE=(init_on_alloc=1 init_on_free=1 slab_nomerge page_alloc.shuffle=1
        randomize_kstack_offset=on vsyscall=none debugfs=off iommu.strict=1
        efi=disable_early_pci_dma lockdown=confidentiality module.sig_enforce=1 proc_mem.force_override=ptrace
        iommu.passthrough=0 kfence.sample_interval=100 random.trust_cpu=off random.trust_bootloader=off
        bdev_allow_write_mounted=0 intel_iommu=on amd_iommu=force_isolation tsx=off)
    PKG_APPARMOR=(apparmor apparmor-utils xdg-dbus-proxy bubblewrap python3-gi gir1.2-glib-2.0
        libwayland-dev wayland-protocols pkgconf)
    # weaker or unconfined profiles of the same programs: papers and libreoffice-common ship
    # the Ubuntu ones, apparmor an unconfined steam, librewolf and vesktop unconfined ones
    AA_DISABLE=(usr.bin.papers usr.lib.libreoffice.program.soffice.bin steam librewolf vesktop)
    PKG_NET=(network-manager wpasupplicant wireless-regdb dnscrypt-proxy chrony dbus curl)
    PKG_BOOT=(plymouth plymouth-themes console-setup)
    PKG_DESKTOP=(
        # g0wm build
        pkgconf libwayland-dev wayland-protocols
        libxkbcommon-dev libinput-dev libpixman-1-dev libfcft-dev libtllist-dev
        libdbus-1-dev libxcb1-dev libxcb-icccm4-dev libgdk-pixbuf-2.0-dev
        # wlroots build
        meson ninja-build libegl-dev libgles-dev libgbm-dev libvulkan-dev glslang-tools libseat-dev
        libudev-dev libdisplay-info-dev libliftoff-dev hwdata liblcms2-dev libxcb-composite0-dev
        libxcb-ewmh-dev libxcb-render0-dev libxcb-res0-dev libxcb-xfixes0-dev libxcb-errors-dev
        libffi-dev libexpat1-dev bison xkb-data
        # session
        dbus dbus-user-session libpam-systemd polkitd libgl1-mesa-dri xwayland pipewire wireplumber
        xdg-utils xdg-user-dirs fontconfig
        # the monitors of the g0wm config
        python3
        # apps
        foot thunar grim slurp swappy swayidle gtklock
        brightnessctl playerctl fonts-dejavu-core adwaita-icon-theme
    )
    PKG_MEDIA=(pipewire pipewire-pulse pipewire-alsa wireplumber rtkit xdg-desktop-portal
        xdg-desktop-portal-wlr xdg-desktop-portal-gtk librsvg2-common slurp dbus)
    PKG_APPS=(
        librewolf foot gtklock swayidle pavucontrol
        loupe showtime papers libreoffice-writer libreoffice-calc libreoffice-impress libreoffice-gtk3 qt6-wayland
        # thunar
        thunar thunar-volman thunar-archive-plugin tumbler ffmpegthumbnailer
        gvfs gvfs-backends udisks2 xarchiver
        # default apps
        xdg-utils libgtk-3-bin gtk-update-icon-cache desktop-file-utils shared-mime-info
        gsettings-desktop-schemas dconf-gsettings-backend dconf-service libglib2.0-bin librsvg2-common
        # screenshots, screen recording, night light
        grim slurp swappy wl-clipboard wf-recorder libnotify-bin wlsunset
        # terminal tools
        tree bat htop unzip zip 7zip wget curl rsync jq file lsof strace psmisc
        aria2 fzf python3
        ncdu fastfetch
        # qr
        qrencode zbar-tools
        # archives
        tar gzip bzip2 xz-utils zstd lz4 lzip libarchive-tools cpio unrar gnupg age
        # metadata
        mat2 libimage-exiftool-perl ffmpeg bubblewrap
    )
    PKG_SESSION=(gnome-keyring libsecret-1-0 libpam-gnome-keyring mate-polkit network-manager-gnome
        bluez blueman libspa-0.2-bluetooth)
    PKG_THEME=(gnome-themes-extra adwaita-icon-theme papirus-icon-theme gsettings-desktop-schemas dconf-gsettings-backend
        libglib2.0-bin qt-style-kvantum qt6ct git libgtk-3-bin gtk-update-icon-cache librsvg2-bin curl tar xz-utils python3)
    PKG_FONTS=(fontconfig curl unzip xz-utils fonts-noto-core fonts-noto-color-emoji fonts-noto-cjk)
    PKG_LOCALE=(locales)
    PKG_HW=(fwupd fwupd-amd64-signed)
    PKG_POWER=(power-profiles-daemon)
    PKG_LOGS=(pulseaudio-utils gawk less)
    PKG_DIRS=(xdg-user-dirs)
    PKG_SWAP=(systemd-zram-generator earlyoom)
    PKG_MAINT=(btrfs-progs util-linux python3 smartmontools curl debsums debsecan needrestart)
    # the snapshots of / boot with a throwaway overlay in RAM
    PKG_SNAPBOOT=(overlayroot)
    PKG_DOAS=(opendoas)
}
XDG_DEFAULT_DIRS=(Desktop Documents Downloads Music Pictures Public Templates Videos)
HOME_CLI=(bash ctags nvim vim tmux ripgrep fetch git lazygit)
HOME_DESKTOP=(foot g0wm gtklock services)
# nightlight is off until 'services enable nightlight' or Super+=
USER_UNITS=(idle polkit thunar)
HOME_APPS=(thunar mime bin fastfetch librewolf vesktop)
HOME_THEME=(gtk qt)
HOME_FONTS=(fontconfig)
HOME_MEDIA=(portal)
HOME_DIRS=(xdg)
USER_GROUPS=(wheel video)
# a section K is asked with the text of sections/K.txt, installs PKG_K (upper case)
# and runs the STEPS of K; '-' marks the steps that always run
SECTIONS=(update locale cli lsp harden usb apparmor net boot hw power logs swap maint dirs desktop media apps games session theme fonts doas)
STEPS=(-:do_helpers -:do_repos update:do_update -:do_packages hw:do_hw locale:do_locale harden:do_harden
    usb:do_usb apparmor:do_apparmor net:do_net_files -:do_groups logs:do_logs swap:do_swap
    maint:do_maint dirs:do_dirs maint:do_nosnap cli:do_home_cli desktop:do_g0wm media:do_media
    apps:do_apps games:do_games session:do_session fonts:do_fonts theme:do_theme boot:do_boot
    -:do_services -:do_post net:do_net_services -:verify doas:do_doas)
GEIST_DIR=/usr/local/share/fonts/Geist
GEIST_MONO_DIR=/usr/local/share/fonts/GeistMono
NERD_DIR=/usr/local/share/fonts/NerdFontsSymbolsOnly
OLD_FONT_DIRS=(/usr/local/share/fonts/SF-Mono /usr/local/share/fonts/SF-Pro)
# Thunar side pane: only home, Desktop, Trash, the bookmarks and File System
THUNAR_HIDDEN=(computer:/// recent:/// network:///)
MIME_DEFAULTS=(
    application/pdf=org.gnome.Papers.desktop
    image/png=org.gnome.Loupe.desktop
    image/jpeg=org.gnome.Loupe.desktop
    image/gif=org.gnome.Loupe.desktop
    image/webp=org.gnome.Loupe.desktop
    video/mp4=org.gnome.Showtime.desktop
    video/x-matroska=org.gnome.Showtime.desktop
    video/webm=org.gnome.Showtime.desktop
    video/x-msvideo=org.gnome.Showtime.desktop
    image/apng=org.gnome.Loupe.desktop
    image/bmp=org.gnome.Loupe.desktop
    image/jp2=org.gnome.Loupe.desktop
    image/qoi=org.gnome.Loupe.desktop
    image/tiff=org.gnome.Papers.desktop
    image/vnd.microsoft.icon=org.gnome.Loupe.desktop
    image/x-dds=org.gnome.Loupe.desktop
    image/x-exr=org.gnome.Loupe.desktop
    image/x-portable-anymap=org.gnome.Loupe.desktop
    image/x-portable-bitmap=org.gnome.Loupe.desktop
    image/x-portable-graymap=org.gnome.Loupe.desktop
    image/x-portable-pixmap=org.gnome.Loupe.desktop
    image/x-qoi=org.gnome.Loupe.desktop
    image/x-tga=org.gnome.Loupe.desktop
    image/x-win-bitmap=org.gnome.Loupe.desktop
    image/x-xbitmap=org.gnome.Loupe.desktop
    image/x-xpixmap=org.gnome.Loupe.desktop
    image/svg+xml=org.gnome.Loupe.desktop
    image/svg+xml-compressed=org.gnome.Loupe.desktop
    image/avif=org.gnome.Loupe.desktop
    image/heic=org.gnome.Loupe.desktop
    image/jxl=org.gnome.Loupe.desktop
    video/3gp=org.gnome.Showtime.desktop
    video/3gpp=org.gnome.Showtime.desktop
    video/3gpp2=org.gnome.Showtime.desktop
    video/dv=org.gnome.Showtime.desktop
    video/divx=org.gnome.Showtime.desktop
    video/fli=org.gnome.Showtime.desktop
    video/flv=org.gnome.Showtime.desktop
    video/mp2t=org.gnome.Showtime.desktop
    video/mp4v-es=org.gnome.Showtime.desktop
    video/mpeg=org.gnome.Showtime.desktop
    video/mpeg-system=org.gnome.Showtime.desktop
    video/msvideo=org.gnome.Showtime.desktop
    video/ogg=org.gnome.Showtime.desktop
    video/quicktime=org.gnome.Showtime.desktop
    video/vivo=org.gnome.Showtime.desktop
    video/vnd.divx=org.gnome.Showtime.desktop
    video/vnd.mpegurl=org.gnome.Showtime.desktop
    video/vnd.rn-realvideo=org.gnome.Showtime.desktop
    video/vnd.vivo=org.gnome.Showtime.desktop
    video/x-anim=org.gnome.Showtime.desktop
    video/x-avi=org.gnome.Showtime.desktop
    video/x-flc=org.gnome.Showtime.desktop
    video/x-fli=org.gnome.Showtime.desktop
    video/x-flic=org.gnome.Showtime.desktop
    video/x-flv=org.gnome.Showtime.desktop
    video/x-m4v=org.gnome.Showtime.desktop
    video/x-mjpeg=org.gnome.Showtime.desktop
    video/x-mpeg=org.gnome.Showtime.desktop
    video/x-mpeg2=org.gnome.Showtime.desktop
    video/x-ms-asf=org.gnome.Showtime.desktop
    video/x-ms-asf-plugin=org.gnome.Showtime.desktop
    video/x-ms-asx=org.gnome.Showtime.desktop
    video/x-ms-wm=org.gnome.Showtime.desktop
    video/x-ms-wmv=org.gnome.Showtime.desktop
    video/x-ms-wvx=org.gnome.Showtime.desktop
    video/x-nsv=org.gnome.Showtime.desktop
    video/x-ogm+ogg=org.gnome.Showtime.desktop
    video/x-theora=org.gnome.Showtime.desktop
    video/x-theora+ogg=org.gnome.Showtime.desktop
    application/vnd.comicbook-rar=org.gnome.Papers.desktop
    application/vnd.comicbook+zip=org.gnome.Papers.desktop
    application/x-cb7=org.gnome.Papers.desktop
    application/x-cbr=org.gnome.Papers.desktop
    application/x-cbt=org.gnome.Papers.desktop
    application/x-cbz=org.gnome.Papers.desktop
    application/x-ext-cb7=org.gnome.Papers.desktop
    application/x-ext-cbr=org.gnome.Papers.desktop
    application/x-ext-cbt=org.gnome.Papers.desktop
    application/x-ext-cbz=org.gnome.Papers.desktop
    application/x-ext-djv=org.gnome.Papers.desktop
    application/x-ext-djvu=org.gnome.Papers.desktop
    image/vnd.djvu=org.gnome.Papers.desktop
    image/vnd.djvu+multipage=org.gnome.Papers.desktop
    application/x-bzpdf=org.gnome.Papers.desktop
    application/x-ext-pdf=org.gnome.Papers.desktop
    application/x-gzpdf=org.gnome.Papers.desktop
    application/x-xzpdf=org.gnome.Papers.desktop
    application/illustrator=org.gnome.Papers.desktop
    text/html=librewolf.desktop
    application/xhtml+xml=librewolf.desktop
    x-scheme-handler/http=librewolf.desktop
    x-scheme-handler/https=librewolf.desktop
    x-scheme-handler/about=librewolf.desktop
    x-scheme-handler/unknown=librewolf.desktop
    inode/directory=thunar.desktop
    application/zip=xarchiver.desktop
    application/x-tar=xarchiver.desktop
    application/x-compressed-tar=xarchiver.desktop
    application/x-bzip2-compressed-tar=xarchiver.desktop
    application/x-xz-compressed-tar=xarchiver.desktop
    application/x-zstd-compressed-tar=xarchiver.desktop
    application/gzip=xarchiver.desktop
    application/x-xz=xarchiver.desktop
    application/x-bzip2=xarchiver.desktop
    application/zstd=xarchiver.desktop
    application/x-7z-compressed=xarchiver.desktop
    application/vnd.rar=xarchiver.desktop
    application/x-rar=xarchiver.desktop
    application/vnd.oasis.opendocument.text=libreoffice-writer.desktop
    application/vnd.openxmlformats-officedocument.wordprocessingml.document=libreoffice-writer.desktop
    application/msword=libreoffice-writer.desktop
    application/rtf=libreoffice-writer.desktop
    application/vnd.oasis.opendocument.spreadsheet=libreoffice-calc.desktop
    application/vnd.openxmlformats-officedocument.spreadsheetml.sheet=libreoffice-calc.desktop
    application/vnd.ms-excel=libreoffice-calc.desktop
    text/csv=libreoffice-calc.desktop
    application/vnd.oasis.opendocument.presentation=libreoffice-impress.desktop
    application/vnd.openxmlformats-officedocument.presentationml.presentation=libreoffice-impress.desktop
    application/vnd.ms-powerpoint=libreoffice-impress.desktop
    text/plain=vim-foot.desktop
    text/markdown=vim-foot.desktop
    text/x-c=vim-foot.desktop
    text/x-csrc=vim-foot.desktop
    text/x-chdr=vim-foot.desktop
    text/x-c++src=vim-foot.desktop
    text/x-rust=vim-foot.desktop
    text/x-python=vim-foot.desktop
    text/x-shellscript=vim-foot.desktop
    application/x-shellscript=vim-foot.desktop
    application/json=vim-foot.desktop
    application/toml=vim-foot.desktop
    application/x-yaml=vim-foot.desktop
    text/x-log=vim-foot.desktop
)

YES=0 ABORT=0 STAGE=preflight MENU_MSG= MENU_KEY= TUSER= TGID= THOME= REPO= UBAK=
AS_USER=()
HW_PKGS=() HW_DESC=() NEW_PKGS=() ENABLED=() REGEN=0 WLR_NEW=0 ZRAM_PCT=0 ZRAM_MIB=0 FONTS_NEW=0 DNS_NEW=0 GRUB_STALE=0 USB_NEW=0 SD_RELOAD=0 VERIFY_BAD=0 FSTAB_NEW=0
declare -A SEL=() BACKED=() BLOCK=()
