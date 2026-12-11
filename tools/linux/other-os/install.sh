#!/bin/bash
# App Sandbox guest tools for "Other OS" Linux VMs.
#
# Sets up GPU acceleration (GPU-PV) on a Linux distribution you installed
# yourself: the dxgkrnl kernel module (exposes the host GPU as /dev/dxg),
# the App Sandbox agent (mounts the host's GPU driver libraries and lets
# App Sandbox shut the VM down), and Mesa's D3D12 driver for OpenGL and
# Vulkan. Run it from the App Sandbox Tools disc:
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
step "1/6 Installing build tools, kernel headers and Mesa"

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
    try_each "apt-get install -y" libgl1-mesa-dri mesa-vulkan-drivers mesa-utils vulkan-tools zstd
elif command -v dnf >/dev/null 2>&1; then
    PM=dnf
    dnf install -y gcc make dkms pkgconf-pkg-config libdrm-devel systemd-devel elfutils-libelf-devel \
        || die "Could not install the build tools with dnf."
    dnf install -y "kernel-devel-$KVER" || dnf install -y kernel-devel \
        || warn "Could not install kernel headers for $KVER."
    try_each "dnf install -y" mesa-dri-drivers mesa-vulkan-drivers glx-utils vulkan-tools zstd
elif command -v pacman >/dev/null 2>&1; then
    PM=pacman
    pkgbase=$(cat "/usr/lib/modules/$KVER/pkgbase" 2>/dev/null || echo linux)
    pacman -Sy --needed --noconfirm base-devel dkms pkgconf libdrm systemd-libs \
        || die "Could not install the build tools with pacman."
    pacman -S --needed --noconfirm "${pkgbase}-headers" \
        || warn "Could not install ${pkgbase}-headers."
    try_each "pacman -S --needed --noconfirm" mesa vulkan-dzn mesa-utils vulkan-tools zstd
elif command -v zypper >/dev/null 2>&1; then
    PM=zypper
    zypper -n refresh || true
    zypper -n install gcc make dkms pkg-config libdrm-devel systemd-devel \
        || die "Could not install the build tools with zypper."
    zypper -n install kernel-default-devel || warn "Could not install kernel headers."
    try_each "zypper -n install" Mesa-dri Mesa-vulkan-device-select Mesa-demo-x vulkan-tools zstd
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
step "2/6 Copying App Sandbox sources"
mkdir -p "$DEST"
for d in agent-src dxgkrnl-src wsl-deps systemd; do
    rm -rf "${DEST:?}/$d"
    [ -d "$DISC/$d" ] && cp -r "$DISC/$d" "$DEST/" && echo "  $DEST/$d"
done
chmod -R u+w "$DEST"

# ---------------------------------------------------------------------------
# 3. dxgkrnl kernel module (DKMS, so it rebuilds on kernel updates)
# ---------------------------------------------------------------------------
step "3/6 Building the GPU kernel module (dxgkrnl)"
ver=$(awk -F= '/^PACKAGE_VERSION=/{gsub(/"/,"",$2); print $2}' "$DEST/dxgkrnl-src/dkms.conf" 2>/dev/null)
[ -n "$ver" ] || ver=1.0.0
dkms remove -m dxgkrnl -v "$ver" --all >/dev/null 2>&1 || true
rm -rf "/usr/src/dxgkrnl-$ver"
cp -r "$DEST/dxgkrnl-src" "/usr/src/dxgkrnl-$ver"
dkms add -m dxgkrnl -v "$ver" || die "dkms add failed."
if ! dkms build -m dxgkrnl -v "$ver" -k "$KVER"; then
    for f in $(find /var/lib/dkms -path '*dxgkrnl*' -name make.log 2>/dev/null); do
        echo "---- $f (last 40 lines) ----"; tail -40 "$f"
    done
    die "The dxgkrnl module did not build for kernel $KVER. This kernel may be newer than the module supports."
fi
dkms install -m dxgkrnl -v "$ver" -k "$KVER" --force 2>/dev/null \
    || dkms install -m dxgkrnl -v "$ver" -k "$KVER" \
    || die "dkms install failed."
echo dxgkrnl > /etc/modules-load.d/dxgkrnl.conf
printf 'hv_sock\n' > /etc/modules-load.d/appsandbox-vsock.conf
depmod -a "$KVER"
modprobe hv_sock 2>/dev/null || true
modprobe dxgkrnl || warn "dxgkrnl did not load now; it will load after a reboot."

# ---------------------------------------------------------------------------
# 4. App Sandbox agent (host GPU driver files, shutdown from App Sandbox)
# ---------------------------------------------------------------------------
step "4/6 Building the App Sandbox agent"
( cd "$DEST/agent-src" && make appsandbox-agent ) || die "The App Sandbox agent did not build."
install -m 0755 "$DEST/agent-src/appsandbox-agent" /usr/local/bin/appsandbox-agent
install -m 0644 "$DEST/systemd/appsandbox-agent.service" /etc/systemd/system/appsandbox-agent.service
systemctl daemon-reload
systemctl enable appsandbox-agent.service
systemctl restart appsandbox-agent.service || warn "The agent did not start."

# ---------------------------------------------------------------------------
# 5. Microsoft D3D12 libraries + Mesa D3D12 driver
# ---------------------------------------------------------------------------
step "5/6 Setting up OpenGL and Vulkan on the host GPU"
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

# Display fix: with a GPU partition attached, the VM's Hyper-V display comes
# up as /dev/dri/card1 instead of card0, and Xorg (LightDM, Cinnamon, MATE,
# Xfce) then fails with "Cannot run in framebuffer mode". Before the display
# manager starts on each boot, point Xorg at whichever card the Hyper-V
# display driver owns, or remove the setting when it is card0 anyway.
cat > /usr/local/sbin/appsandbox-display-card <<'CARD_EOF'
#!/bin/sh
# Point Xorg at the Hyper-V display's DRM card (App Sandbox Other OS VMs).
CONF=/etc/X11/xorg.conf.d/10-appsandbox.conf
udevadm settle -t 5 2>/dev/null
card=
for i in 1 2 3 4 5 6 7 8 9 10; do
    for c in /sys/class/drm/card[0-9]*; do
        [ -e "$c/device/driver" ] || continue
        case "$(basename "$(readlink -f "$c/device/driver")")" in
            hyperv_drm|hyperv_fb) card=$(basename "$c"); break ;;
        esac
    done
    [ -n "$card" ] && break
    sleep 0.5
done
if [ -n "$card" ] && [ "$card" != card0 ]; then
    mkdir -p /etc/X11/xorg.conf.d
    printf 'Section "Device"\n    Identifier "appsandbox-hyperv"\n    Driver "modesetting"\n    Option "kmsdev" "/dev/dri/%s"\nEndSection\n' "$card" > "$CONF"
else
    rm -f "$CONF"
fi
exit 0
CARD_EOF
chmod 0755 /usr/local/sbin/appsandbox-display-card
cat > /etc/systemd/system/appsandbox-display-card.service <<'CARD_EOF'
[Unit]
Description=Point Xorg at the Hyper-V display card (App Sandbox)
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
/usr/local/sbin/appsandbox-display-card
echo "  Installed appsandbox-display-card (keeps the login screen working with a GPU attached)"

# ---------------------------------------------------------------------------
# 6. Check
# ---------------------------------------------------------------------------
step "6/6 Checking"
for i in $(seq 1 20); do
    [ -e /run/appsandbox/gpu-ready ] && break
    sleep 1
done
ok() { if eval "$2"; then echo "  [OK]      $1"; else echo "  [MISSING] $1"; fi; }
ok "dxgkrnl module loaded"            "lsmod | grep -q '^dxgkrnl'"
ok "/dev/dxg (VM has a GPU)"          "[ -e /dev/dxg ]"
ok "App Sandbox agent running"        "systemctl is-active --quiet appsandbox-agent.service"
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
  1. Restart the VM (from inside it).
  2. Start apps on the host GPU with:   appsandbox-gpu <program>
     For example:  appsandbox-gpu glxinfo -B   (should name your GPU, via D3D12)
     Steam: set a game's launch options to:  appsandbox-gpu %command%

If /dev/dxg is missing, the VM was created with GPU set to None: stop it,
choose a GPU in Edit, and start it again.
EOF
