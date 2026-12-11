#!/bin/bash
# App Sandbox guest tools for "Other OS" Linux VMs.
#
# Sets up a Linux distribution you installed yourself:
#   - the App Sandbox agent (mounts the host's GPU driver libraries, lets
#     App Sandbox shut the VM down),
#   - the App Sandbox window: the asb_drm virtual screen plus the display,
#     input, sound and clipboard services, so the VM opens in the App
#     Sandbox window with its title-bar options (match window size, full
#     screen, sound, shared clipboard),
#   - GPU acceleration (GPU-PV): the dxgkrnl kernel module (exposes the host
#     GPU as /dev/dxg) and Mesa's D3D12 driver for OpenGL and Vulkan.
# Run it from the App Sandbox Tools disc:
#
#     sudo bash /path/to/the/disc/install.sh
#
# Supported package managers: apt (Debian, Ubuntu, Linux Mint, Pop!_OS),
# dnf (Fedora, RHEL-likes), pacman (Arch, EndeavourOS, Manjaro) and
# zypper (openSUSE). The VM needs internet access to download build tools.
# A log is written to /var/log/appsandbox-install.log.

set -o pipefail

if [ "$(id -u)" -ne 0 ]; then
    exec sudo bash "$0" "$@"
fi

DISC=$(cd "$(dirname "$(readlink -f "$0")")" && pwd)
DEST=/opt/appsandbox
LOG=/var/log/appsandbox-install.log
KVER=$(uname -r)
WARNINGS=()

exec > >(tee -a "$LOG") 2>&1

step() { echo; echo "==== $* ===="; }
warn() { echo "WARNING: $*"; WARNINGS+=("$*"); }
die()  { echo; echo "ERROR: $*"; echo "Full log: $LOG"; exit 1; }

echo "App Sandbox guest tools installer - $(date)"
echo "Kernel: $KVER   Disc: $DISC"

[ "$(uname -m)" = x86_64 ] || die "Only x86_64 guests are supported."
[ -d /run/systemd/system ] || die "This installer needs a distribution that uses systemd."
[ -d "$DISC/dxgkrnl-src" ] && [ -d "$DISC/agent-src" ] || \
    die "Run this script from the App Sandbox Tools disc (dxgkrnl-src and agent-src were not found next to it)."

if [ -r /etc/os-release ]; then . /etc/os-release; fi
echo "Distribution: ${PRETTY_NAME:-unknown}"

# ---------------------------------------------------------------------------
# 1. Build tools, kernel headers and Mesa
# ---------------------------------------------------------------------------
step "1/7 Installing build tools, kernel headers and Mesa"

# Try optional packages one by one, so a name a distro doesn't have only
# costs that package.
try_each() {
    local cmd=$1; shift
    for p in "$@"; do
        $cmd "$p" >/dev/null 2>&1 && echo "  installed $p" || echo "  (not available: $p)"
    done
}

if command -v apt-get >/dev/null 2>&1; then
    PM=apt
    export DEBIAN_FRONTEND=noninteractive
    apt-get update || warn "apt-get update failed"
    apt-get install -y build-essential dkms pkg-config libdrm-dev libsystemd-dev \
        || die "Could not install the build tools with apt."
    apt-get install -y "linux-headers-$KVER" \
        || apt-get install -y linux-headers-amd64 \
        || apt-get install -y linux-headers-generic \
        || warn "Could not install kernel headers for $KVER."
    try_each "apt-get install -y" libgl1-mesa-dri mesa-vulkan-drivers mesa-utils vulkan-tools zstd \
        patch libasound2-dev libxcb1-dev libxcb-xfixes0-dev directx-headers-dev x11-xserver-utils
elif command -v dnf >/dev/null 2>&1; then
    PM=dnf
    dnf install -y gcc make dkms pkgconf-pkg-config libdrm-devel systemd-devel elfutils-libelf-devel \
        || die "Could not install the build tools with dnf."
    dnf install -y "kernel-devel-$KVER" || dnf install -y kernel-devel \
        || warn "Could not install kernel headers for $KVER."
    try_each "dnf install -y" mesa-dri-drivers mesa-vulkan-drivers glx-utils vulkan-tools zstd \
        patch alsa-lib-devel libxcb-devel 'pkgconfig(DirectX-Headers)' xrandr
elif command -v pacman >/dev/null 2>&1; then
    PM=pacman
    pkgbase=$(cat "/usr/lib/modules/$KVER/pkgbase" 2>/dev/null || echo linux)
    pacman -Sy --needed --noconfirm base-devel dkms pkgconf libdrm systemd-libs \
        || die "Could not install the build tools with pacman."
    pacman -S --needed --noconfirm "${pkgbase}-headers" \
        || warn "Could not install ${pkgbase}-headers."
    try_each "pacman -S --needed --noconfirm" mesa vulkan-dzn mesa-utils vulkan-tools zstd \
        patch alsa-lib libxcb directx-headers xorg-xrandr
elif command -v zypper >/dev/null 2>&1; then
    PM=zypper
    zypper -n refresh || true
    zypper -n install gcc make dkms pkg-config libdrm-devel systemd-devel \
        || die "Could not install the build tools with zypper."
    zypper -n install kernel-default-devel || warn "Could not install kernel headers."
    try_each "zypper -n install" Mesa-dri Mesa-vulkan-device-select Mesa-demo-x vulkan-tools zstd \
        patch alsa-devel libxcb-devel 'pkgconfig(DirectX-Headers)' xrandr
else
    die "No supported package manager found (apt, dnf, pacman or zypper)."
fi

if [ ! -d "/lib/modules/$KVER/build" ]; then
    die "Kernel headers for the running kernel ($KVER) are not installed.
If your system just installed a newer kernel, update it fully, reboot, and run this installer again."
fi

# ---------------------------------------------------------------------------
# 2. Copy the sources off the read-only disc
# ---------------------------------------------------------------------------
step "2/7 Copying App Sandbox sources"
mkdir -p "$DEST"
for d in agent-src dxgkrnl-src asb_drm-src wsl-deps systemd; do
    # Keep what an earlier run installed when this disc lacks the folder.
    [ -d "$DISC/$d" ] || continue
    rm -rf "${DEST:?}/$d"
    cp -r "$DISC/$d" "$DEST/" && echo "  $DEST/$d"
done
chmod -R u+w "$DEST"

# Agent fixes for desktops other than GNOME: the agent finds X11 sessions
# (LightDM, SDDM, GDM on Xorg) so the shared clipboard and the "screen
# ready" signal work there too, and the display service falls back to plain
# frames when the desktop does not draw through the GPU (otherwise the
# App Sandbox window stays black with a GPU attached).
if [ -f "$DISC/agent-other-os.patch" ]; then
    if (cd "$DEST/agent-src" && patch -p1 -N -s < "$DISC/agent-other-os.patch"); then
        echo "  Applied agent-other-os.patch"
    else
        warn "Could not apply agent-other-os.patch; the App Sandbox window may only open on GNOME."
    fi
fi
# asb_drm fix for kernels up to 6.14 (Linux Mint 22, Ubuntu 24.04 HWE).
if [ -f "$DISC/asb_drm-compat.patch" ] && [ -d "$DEST/asb_drm-src" ]; then
    if (cd "$DEST/asb_drm-src" && patch -p1 -N -s < "$DISC/asb_drm-compat.patch"); then
        echo "  Applied asb_drm-compat.patch"
    else
        warn "Could not apply asb_drm-compat.patch; asb_drm may not build on kernels before 6.15."
    fi
fi

# Build and install a kernel module with DKMS, so it rebuilds on kernel
# updates. Returns non-zero (after printing the build log) on failure.
dkms_module() {
    local name=$1 src=$2 ver
    ver=$(awk -F= '/^PACKAGE_VERSION=/{gsub(/"/,"",$2); print $2}' "$src/dkms.conf" 2>/dev/null)
    [ -n "$ver" ] || ver=1.0.0
    dkms remove -m "$name" -v "$ver" --all >/dev/null 2>&1 || true
    rm -rf "/usr/src/$name-$ver"
    cp -r "$src" "/usr/src/$name-$ver"
    dkms add -m "$name" -v "$ver" || return 1
    if ! dkms build -m "$name" -v "$ver" -k "$KVER"; then
        for f in $(find /var/lib/dkms -path "*$name*" -name make.log 2>/dev/null); do
            echo "---- $f (last 40 lines) ----"; tail -40 "$f"
        done
        return 1
    fi
    dkms install -m "$name" -v "$ver" -k "$KVER" --force 2>/dev/null \
        || dkms install -m "$name" -v "$ver" -k "$KVER"
}

# ---------------------------------------------------------------------------
# 3. dxgkrnl kernel module
# ---------------------------------------------------------------------------
step "3/7 Building the GPU kernel module (dxgkrnl)"
dkms_module dxgkrnl "$DEST/dxgkrnl-src" \
    || die "The dxgkrnl module did not build for kernel $KVER. This kernel may be newer than the module supports."
echo dxgkrnl > /etc/modules-load.d/dxgkrnl.conf
printf 'hv_sock\n' > /etc/modules-load.d/appsandbox-vsock.conf
depmod -a "$KVER"
modprobe hv_sock 2>/dev/null || true
modprobe dxgkrnl || warn "dxgkrnl did not load now; it will load after a reboot."

# ---------------------------------------------------------------------------
# 4. App Sandbox agent (host GPU driver files, shutdown from App Sandbox)
# ---------------------------------------------------------------------------
step "4/7 Building the App Sandbox agent"
( cd "$DEST/agent-src" && make appsandbox-agent ) || die "The App Sandbox agent did not build."
install -m 0755 "$DEST/agent-src/appsandbox-agent" /usr/local/bin/appsandbox-agent
install -m 0644 "$DEST/systemd/appsandbox-agent.service" /etc/systemd/system/appsandbox-agent.service
systemctl daemon-reload
systemctl enable appsandbox-agent.service
systemctl restart appsandbox-agent.service || warn "The agent did not start."

# ---------------------------------------------------------------------------
# 5. Microsoft D3D12 libraries + Mesa D3D12 driver
# ---------------------------------------------------------------------------
step "5/7 Setting up OpenGL and Vulkan on the host GPU"
# Microsoft's D3D12 libraries (libd3d12, libd3d12core, libdxcore). The disc
# normally carries them; if App Sandbox could not download them when it
# built the disc, fetch them here from the same Microsoft package feed.
if [ ! -s "$DEST/wsl-deps/libd3d12.so" ] || [ ! -s "$DEST/wsl-deps/libdxcore.so" ]; then
    echo "  The disc has no D3D12 libraries; downloading them from Microsoft..."
    if command -v python3 >/dev/null 2>&1 && python3 - "$DEST/wsl-deps" <<'PY_EOF'
import io, os, sys, urllib.request, zipfile
feed = "https://pkgs.dev.azure.com/shine-oss/13eb32df-d33f-470f-b930-499535a958b4/_packaging/7925a3a1-b93c-4977-8a97-5b877bf2068b/nuget/v3/flat2"
d3d = "1.611.1-81528511"
dxc = "10.0.26100.1-240331-1435.ge-release"
out = sys.argv[1] if len(sys.argv) > 1 else "/opt/appsandbox/wsl-deps"
pkgs = [
    (f"{feed}/microsoft.direct3d.linux/{d3d}/microsoft.direct3d.linux.{d3d}.nupkg",
     {"build/native/lib/x64/libd3d12.so": "libd3d12.so",
      "build/native/lib/x64/libd3d12core.so": "libd3d12core.so"}),
    (f"{feed}/microsoft.dxcore.linux.amd64fre/{dxc}/microsoft.dxcore.linux.amd64fre.{dxc}.nupkg",
     {"build/native/lib/libDXCore.so": "libdxcore.so"}),
]
os.makedirs(out, exist_ok=True)
for url, files in pkgs:
    data = urllib.request.urlopen(url, timeout=120).read()
    with zipfile.ZipFile(io.BytesIO(data)) as z:
        for src, dst in files.items():
            with open(os.path.join(out, dst), "wb") as f:
                f.write(z.read(src))
            print("installed", os.path.join(out, dst))
PY_EOF
    then
        :
    else
        warn "Could not download Microsoft's D3D12 libraries; the GPU and window resizing will not work."
    fi
fi
if [ -d "$DEST/wsl-deps" ]; then
    echo "$DEST/wsl-deps" > /etc/ld.so.conf.d/appsandbox-wsl-deps.conf
fi
ldconfig

MESA_D3D12=$(find /usr/lib /usr/lib64 /usr/lib/x86_64-linux-gnu -name 'd3d12_dri.so' 2>/dev/null | head -1)
WSL_MESA_LIB=
if [ -n "$MESA_D3D12" ]; then
    echo "  Using the distribution's Mesa D3D12 driver: $MESA_D3D12"
elif [ -f "$DISC/wsl-mesa.tar.zst" ] && command -v zstd >/dev/null 2>&1; then
    echo "  The distribution's Mesa has no D3D12 driver; installing App Sandbox's Mesa build."
    zstd -d "$DISC/wsl-mesa.tar.zst" -c | tar -C / -x || warn "Could not extract the App Sandbox Mesa build."
    WSL_MESA_LIB=/opt/wsl-mesa/lib/x86_64-linux-gnu
    warn "App Sandbox's Mesa build is made for Ubuntu; on other distributions some apps may not start with it."
else
    warn "No Mesa D3D12 driver was found; OpenGL apps will use the CPU."
fi

DZN_ICD=$(ls /usr/share/vulkan/icd.d/dzn_icd*.json /opt/wsl-mesa/share/vulkan/icd.d/dzn_icd*.json 2>/dev/null | head -1)

LD_PREFIX=/usr/lib/wsl/lib
[ -n "$WSL_MESA_LIB" ] && LD_PREFIX="$WSL_MESA_LIB:$LD_PREFIX"
VK_LINE=
[ -n "$DZN_ICD" ] && VK_LINE="export VK_DRIVER_FILES=$DZN_ICD"

# appsandbox-gpu: run one app on the host GPU. Only apps started through it
# use the GPU: the desktop itself stays on its normal driver, because its
# compositor cannot show D3D12 buffers on the VM's display.
cat > /usr/local/bin/appsandbox-gpu <<EOF
#!/bin/sh
# Run a program on the host GPU (App Sandbox GPU-PV).
#   appsandbox-gpu glxinfo -B
#   Steam launch options: appsandbox-gpu %command%
if [ -e /dev/dxg ]; then
    export LD_LIBRARY_PATH="$LD_PREFIX\${LD_LIBRARY_PATH:+:\$LD_LIBRARY_PATH}"
    export GALLIUM_DRIVER=d3d12
    export MESA_LOADER_DRIVER_OVERRIDE=d3d12
    export __GLX_VENDOR_LIBRARY_NAME=mesa
    $VK_LINE
else
    echo "appsandbox-gpu: /dev/dxg not found (VM has no GPU, or dxgkrnl is not loaded); using the CPU." >&2
fi
exec "\$@"
EOF
chmod 0755 /usr/local/bin/appsandbox-gpu
echo "  Installed /usr/local/bin/appsandbox-gpu"
[ -n "$DZN_ICD" ] || warn "No Mesa Vulkan D3D12 (dzn) driver was found; Vulkan apps will not use the host GPU."

# ---------------------------------------------------------------------------
# 6. App Sandbox window: virtual screen, input, sound and clipboard
# ---------------------------------------------------------------------------
step "6/7 Setting up the App Sandbox window (screen, input, sound, clipboard)"

# asb_drm is App Sandbox's virtual screen: the App Sandbox window shows it
# and resizes it to fit. Unlike App Sandbox's own Ubuntu VMs, the Hyper-V
# screen (hyperv_drm) is kept, so the basic window still shows boot
# messages and the desktop falls back to it if asb_drm ever fails to load.
ASB_DRM_OK=0
if [ -d "$DEST/asb_drm-src" ]; then
    if dkms_module asb_drm "$DEST/asb_drm-src"; then
        ASB_DRM_OK=1
        echo asb_drm > /etc/modules-load.d/asb_drm.conf
        printf 'options asb_drm width=1920 height=1080 refresh=60\n' > /etc/modprobe.d/asb_drm.conf
        echo "  Installed asb_drm (loads at the next boot)"
    else
        rm -f /etc/modules-load.d/asb_drm.conf
        warn "The asb_drm screen module did not build for kernel $KVER. The App Sandbox window will show the Hyper-V screen, without resizing."
    fi
else
    warn "asb_drm-src is not on the Tools disc; the App Sandbox window cannot resize the screen."
fi
echo snd-aloop > /etc/modules-load.d/snd-aloop.conf
depmod -a "$KVER"
modprobe snd-aloop 2>/dev/null || warn "snd-aloop did not load; sound from the VM will not reach Windows."

# Display (screen capture), input (keyboard and mouse), audio and clipboard
# services. The agent starts the clipboard service itself, inside the
# logged-in user's session.
for b in appsandbox-display appsandbox-input appsandbox-audio appsandbox-clipboard; do
    if (cd "$DEST/agent-src" && make "$b"); then
        install -m 0755 "$DEST/agent-src/$b" "/usr/local/bin/$b"
        echo "  Installed /usr/local/bin/$b"
    else
        warn "$b did not build; see the log above."
    fi
done
for svc in display input audio; do
    if [ -x "/usr/local/bin/appsandbox-$svc" ] && [ -f "$DEST/systemd/appsandbox-$svc.service" ]; then
        install -m 0644 "$DEST/systemd/appsandbox-$svc.service" /etc/systemd/system/
        systemctl enable "appsandbox-$svc.service" >/dev/null 2>&1 \
            && echo "  Enabled appsandbox-$svc.service" \
            || warn "Could not enable appsandbox-$svc.service."
    fi
done

# Choose the screen the desktop draws on, before the login screen starts on
# each boot: the App Sandbox screen when it is there, else the Hyper-V one.
# Also fixes Xorg (LightDM, Cinnamon, MATE, Xfce) failing with "Cannot run
# in framebuffer mode" when a GPU partition moves the Hyper-V screen to card1.
cat > /usr/local/sbin/appsandbox-display-card <<'CARD_EOF'
#!/bin/sh
# Pick the screen the desktop uses (App Sandbox Other OS VMs).
CONF=/etc/X11/xorg.conf.d/10-appsandbox.conf
RULE=/run/udev/rules.d/71-appsandbox-display.rules
udevadm settle -t 5 2>/dev/null
asb=
hv=
tries=12
while [ "$tries" -gt 0 ]; do
    for c in /sys/class/drm/card[0-9]*; do
        case "$(basename "$c")" in *-*) continue ;; esac
        [ -e "$c/device/driver" ] || continue
        case "$(basename "$(readlink -f "$c/device/driver")")" in
            asb_drm) asb=$(basename "$c") ;;
            hyperv_drm|hyperv_fb) hv=$(basename "$c") ;;
        esac
    done
    [ -n "$asb" ] && break
    # Wait for asb_drm only when it is installed.
    modinfo asb_drm >/dev/null 2>&1 || break
    tries=$((tries - 1))
    sleep 0.5
done
if [ -n "$asb" ]; then
    card=$asb
elif [ -n "$hv" ] && [ "$hv" != card0 ]; then
    card=$hv
else
    card=
fi
if [ -n "$card" ]; then
    mkdir -p /etc/X11/xorg.conf.d
    printf 'Section "ServerFlags"\n    Option "AutoAddGPU" "false"\n    Option "AutoBindGPU" "false"\nEndSection\n\nSection "Device"\n    Identifier "appsandbox"\n    Driver "modesetting"\n    Option "kmsdev" "/dev/dri/%s"\nEndSection\n' "$card" > "$CONF"
else
    rm -f "$CONF"
fi
# GNOME on Wayland: hide the Hyper-V screen so it is not a second monitor.
if [ -n "$asb" ] && [ -n "$hv" ]; then
    mkdir -p /run/udev/rules.d
    echo 'SUBSYSTEM=="drm", KERNEL=="card*", DRIVERS=="hyperv_drm", TAG+="mutter-device-ignore"' > "$RULE"
    udevadm control --reload 2>/dev/null
    udevadm trigger --action=change "/sys/class/drm/$hv" 2>/dev/null
    udevadm settle -t 5 2>/dev/null
else
    rm -f "$RULE"
fi
exit 0
CARD_EOF
chmod 0755 /usr/local/sbin/appsandbox-display-card
cat > /etc/systemd/system/appsandbox-display-card.service <<'CARD_EOF'
[Unit]
Description=Choose the screen the desktop uses (App Sandbox)
After=systemd-udev-settle.service systemd-modules-load.service
Before=display-manager.service

[Service]
Type=oneshot
ExecStart=/usr/local/sbin/appsandbox-display-card

[Install]
WantedBy=graphical.target
CARD_EOF
systemctl daemon-reload
systemctl enable appsandbox-display-card.service
echo "  Installed appsandbox-display-card"

# X11 desktops do not follow a screen size change on their own (GNOME on
# Wayland does): this helper applies the size the App Sandbox window asks for.
cat > /usr/local/bin/appsandbox-x11-resize <<'RESIZE_EOF'
#!/bin/sh
# Follow the App Sandbox window's size on X11 desktops.
[ -n "$DISPLAY" ] && [ -z "$WAYLAND_DISPLAY" ] || exit 0
command -v xrandr >/dev/null 2>&1 || exit 0
grep -qs '^DRIVER=asb_drm' /sys/class/drm/card*/device/uevent || exit 0
apply() {
    out=$(xrandr --query 2>/dev/null | awk '$2 == "connected" { print $1; exit }')
    [ -n "$out" ] && xrandr --output "$out" --auto 2>/dev/null
}
apply
while :; do
    if command -v udevadm >/dev/null 2>&1; then
        udevadm monitor --udev --subsystem-match=drm 2>/dev/null | while read -r line; do
            case "$line" in *change*) sleep 0.2; apply ;; esac
        done
    fi
    sleep 2
    apply
done
RESIZE_EOF
chmod 0755 /usr/local/bin/appsandbox-x11-resize
mkdir -p /etc/xdg/autostart
cat > /etc/xdg/autostart/appsandbox-x11-resize.desktop <<'RESIZE_EOF'
[Desktop Entry]
Type=Application
Name=App Sandbox window size
Comment=Fits the screen to the App Sandbox window
Exec=/usr/local/bin/appsandbox-x11-resize
NoDisplay=true
X-GNOME-Autostart-enabled=true
RESIZE_EOF
echo "  Installed appsandbox-x11-resize (fits X11 desktops to the window)"

# ---------------------------------------------------------------------------
# 7. Check
# ---------------------------------------------------------------------------
step "7/7 Checking"
for i in $(seq 1 20); do
    [ -e /run/appsandbox/gpu-ready ] && break
    sleep 1
done
ok() { if eval "$2"; then echo "  [OK]      $1"; else echo "  [MISSING] $1"; fi; }
ok "dxgkrnl module loaded"            "lsmod | grep -q '^dxgkrnl'"
ok "/dev/dxg (VM has a GPU)"          "[ -e /dev/dxg ]"
ok "App Sandbox agent running"        "systemctl is-active --quiet appsandbox-agent.service"
ok "asb_drm screen module installed"  "modinfo asb_drm >/dev/null 2>&1"
ok "App Sandbox display service"      "[ -x /usr/local/bin/appsandbox-display ]"
ok "App Sandbox input service"        "[ -x /usr/local/bin/appsandbox-input ]"
ok "App Sandbox sound service"        "[ -x /usr/local/bin/appsandbox-audio ]"
ok "App Sandbox clipboard service"    "[ -x /usr/local/bin/appsandbox-clipboard ]"
ok "Host GPU libraries mounted"       "[ -e /usr/lib/wsl/lib/libd3d12.so ] || [ -e /usr/lib/wsl/lib/libdxcore.so ]"
if [ -e /dev/dxg ] && command -v glxinfo >/dev/null 2>&1 && [ -n "$DISPLAY$WAYLAND_DISPLAY" ]; then
    echo "  OpenGL renderer: $(/usr/local/bin/appsandbox-gpu glxinfo -B 2>/dev/null | grep -m1 'renderer string' | cut -d: -f2-)"
fi

echo
if [ ${#WARNINGS[@]} -gt 0 ]; then
    echo "Finished with warnings:"
    for w in "${WARNINGS[@]}"; do echo "  - $w"; done
else
    echo "Finished."
fi
cat <<'EOF'

Next steps:
  1. Restart the VM (from inside it). After you log in, App Sandbox
     switches to its own window: right-click its title bar for match
     window size, full screen, sound and keyboard shortcut options.
  2. Start apps on the host GPU with:   appsandbox-gpu <program>
     For example:  appsandbox-gpu glxinfo -B   (should name your GPU, via D3D12)
     Steam: set a game's launch options to:  appsandbox-gpu %command%

If /dev/dxg is missing, the VM was created with GPU set to None: stop it,
choose a GPU in Edit, and start it again.
EOF
