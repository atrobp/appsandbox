<img width="1028" height="446" alt="App Sandbox" src="https://github.com/user-attachments/assets/f66dcaff-201e-4cf5-8e23-bc480338f353" />


# App Sandbox

App Sandbox is a virtual machine app for Windows and macOS that's focused on performance and ease of use.

[![All-time downloads](https://img.shields.io/github/downloads/jamesstringer90/appsandbox/total?style=for-the-badge&label=All-time%20downloads)](https://github.com/jamesstringer90/appsandbox/releases) [![Discord](https://img.shields.io/badge/Discord-Join%20the%20community-5865F2?style=for-the-badge&logo=discord&logoColor=white)](https://discord.gg/gzKH2C3yzD)

Windows features:
- Works on Windows 11 Home or Pro, without Hyper-V
- Windows 11 or Ubuntu 26.04 LTS VM Support
- Zero touch install
- Copy and Paste
- 2 Channel Audio
- GPU Acceleration via Paravirtualization (GPU-PV) with support for DirectX 12, 11, 10, 9 (Windows only), OpenGL, Vulkan, CUDA, OpenCL
- When an NVIDIA GPU is shared, DLSS and CUDA is supported
- GPU Hardware Video Decoder/Encoder support
- SSH via Hyper-V socket proxy (no network required)
- Snapshots
- Multiple resolution options as well as optional dynamic resolution, and fullscreen mode
- Host to client hot-key support
- Provision and boot with / without internet
- Supports running Claude Cowork and Docker inside the VM thanks to Nested Virtualization Support
- Local API, MCP server, and Python SDK

Mac features:
- macOS or Windows 11 ARM VM support
- Zero touch install
- Copy and Paste
- 2 Channel Audio
- macOS: GPU Acceleration via Paravirtualization with support for Metal, Windows: No GPU Acceleration
- SSH via virtio-vsock (no network required)
- Dynamic display sizing (optional on Windows) and fullscreen mode
- Provision and boot with / without internet
- Local API, MCP server, and Python SDK

Requirements:
Windows 11 with an x64 Processor or macOS 27 or newer (M Series)

## What this fork adds

This is a fork of [jamesstringer90/appsandbox](https://github.com/jamesstringer90/appsandbox).
Its builds are on this fork's [Releases](https://github.com/atrobp/appsandbox/releases) page.
On a Windows host it adds:

- **Your own answer file.** Install a Windows VM with your own `autounattend.xml` instead
  of the generated one. See [Custom answer file](#custom-answer-file-windows-host).
- **Choose where App Sandbox keeps its data** instead of `C:\ProgramData\AppSandbox`.
  See [Data folder](#data-folder-windows-host).
- **Setups.** Keep several data folders, each with its own VM list, and switch between them
  from the **Setup** button. Each setup shows which VMs it holds.
- **Other OS.** Install Linux Mint, Fedora, Arch, Debian or another OS from its own installer
  ISO. Linux guests get the App Sandbox window (sound, shared clipboard, resizing) and GPU
  acceleration from a tools disc. See [Other OS](#other-os-windows-host).
- **Builds and releases from GitHub Actions.** See
  [Building and releasing](#building-and-releasing-this-fork).

Existing VMs and the old `C:\ProgramData\AppSandbox` data are left as they are.

## About App Sandbox

App Sandbox creates and runs full desktop virtual machines — Windows 11, Ubuntu, and
macOS. It is free and open-source (MIT), distributed as prebuilt binaries (EV-signed on
Windows, Apple-Developer-signed on macOS) on its
[Releases](https://github.com/jamesstringer90/appsandbox/releases) page. Use the graphical
UI or automate it through the API, MCP server, or Python SDK. Pick an OS and an installer
image, and App Sandbox provisions the disk, runs an unattended install, and boots the
guest. You supply a Windows or Ubuntu ISO; macOS guests download their restore image
automatically. It runs on a Windows 11 (x64) PC or an Apple Silicon Mac, including laptops.

**Runs on Windows 11 Home, without Hyper-V.** On Windows, App Sandbox does not use Hyper-V
or Hyper-V Manager; it creates and runs VMs through the Windows Host Compute System (HCS)
and Host Compute Network (HCN) APIs, which require only the *Virtual Machine Platform*
feature. Hyper-V is limited to Windows 11 Pro and Enterprise, while Virtual Machine
Platform is available on Windows 11 Home, so a Windows 11 Pro license is not required.
Virtual Machine Platform is the same Windows feature WSL2 uses.

**What you can use it for:**
- A full Windows or Ubuntu **desktop** VM — a complete graphical OS with GPU acceleration
  (OpenGL, Vulkan, CUDA, DLSS, D3D) — for building and testing your own software on a clean install.
- Running a program in a VM, kept separate from your main OS and files.
- Developing and testing Windows drivers: a built-in **Test Mode** enables test-signing
  inside the guest, so the host's Secure Boot and boot configuration are left unchanged.
- Running a computer-use AI agent (such as Claude's computer use model) in its own VM. App
  Sandbox provides the desktop and the VM; the agent's own model loop runs inside the guest.
  Several agents can run at once, each in its own VM, on a single laptop or desktop.
- Creating GPU-accelerated (**GPU-PV**) VMs, from the GUI or the headless API.
- Scripting the VM lifecycle from code — create, snapshot, branch, SSH into, and delete
  GPU-accelerated VMs — with the Python SDK.

**API and MCP.** App Sandbox supports automation through a local HTTP API, MCP
server, and Python SDK on Windows and macOS, with the GUI or in headless mode.
See the [API, MCP, and Python SDK documentation](tools/headless-api/README.md)
for setup and usage.

**How it works:** this repo also aims to be a working example of creating full desktop VMs
programmatically with the Windows HCS/HCN APIs and Apple's Virtualization.framework. On
Windows, App Sandbox submits a hand-built HCS machine document to `computecore.dll` /
`computenetwork.dll` — the HCS/HCN layer that also underlies WSL2 and Windows Sandbox —
rather than going through Hyper-V Manager. GPU acceleration uses GPU paravirtualization
(GPU-PV) to share the host's installed GPU with the guest — the same WSL2 path, not a
dedicated passthrough (no VFIO/IOMMU, no second GPU). Windows guests get DirectX 12, 11, 10, 9, OpenGL,
Vulkan, CUDA, and OpenCL; Ubuntu guests the same minus DirectX; macOS guests Metal. A custom
**IddCx** indirect display driver and a virtual audio device carry the screen and sound, and
guest↔host clipboard, audio, input, and SSH run over **Hyper-V sockets**. Guest disks are
built by an in-repo tool with support for ext4, squashfs, qcow2, and VHDX. On macOS, App
Sandbox uses Apple's **Virtualization.framework** (`VZVirtualMachine`, `VZMacOSInstaller`)
over **virtio-vsock**. On Windows, Linux (Ubuntu) guests reach the GPU through a custom
DRM/KMS kernel module (`asb_drm`), Microsoft's WSL2 `dxgkrnl`, and a custom Mesa build. The
apps are native C / Objective-C with an HTML/JS UI (WebView2 on Windows, WKWebView on macOS).

Windows guests on macOS use **QEMU 11.1.3** with HVF acceleration, built from our
public [asb-qemu fork](https://github.com/jamesstringer90/asb-qemu/tree/asb-ivshmem-11.1.3).
It preserves our four ivshmem changes, including support on macOS and the optional
`x-device-id` override. QEMU, its libraries, and firmware ship inside the macOS app.
See the [QEMU build notes](vendor/qemu-ivshmem/README.md) for the pinned source and
rebuild instructions.

# Tips:
The default username is `user` and the default password is `test123`

Want to give your old VM the new App Sandbox features? Download and run the new App Sandbox version and give your AI agent this [prompt](https://github.com/jamesstringer90/appsandbox/blob/main/VM-UPGRADE.md) to help with the upgrade

[Windows] Enter fullscreen mode my right clicking the title bar and selecting borderless fullscreen mode.  To exit this mode hold your mouse up on the top of the screen for about 1 second, then you'll see an option to exit.

When your VM is running and open, right clicking its title bar will show several options like transmit hotkeys, mute audio and match window size where your VM display dynamically resizes to your viewers size.

[Windows] Need a high performance remote desktop to remotely access your VM? [Phaze](https://phaze.app) works well  

[Windows] You can check if the GPU-PV driver setup is working by running gpu-test.exe inside your App Sandbox Windows VM, gpu-test.exe will show a box with 6 rotating cubes, each using a different rendering engine (D3D9, D3D10, D3D11, D3D12, OpenGL and Vulkan).  If one or more fail, they will not correctly show a rotating cube for that rendering API.  [gpu-test.zip](https://github.com/jamesstringer90/appsandbox/releases/download/v0.1.2/gpu-test.zip). Note: The rendering API succeeding means that the GPU-PV worked, but sometimes games or apps are coded in such a way that they will not detect the GPU-PV system correctly and still show an error.

## Custom answer file (Windows host)

By default App Sandbox writes its own answer file for a Windows guest. To use your own
`autounattend.xml`, pick it in **Answer File** in the New Sandbox dialog (or pass
`unattendPath` to the API's `vm_create`). It works when the VM is built from a Windows ISO,
not from a template, and it cannot be used to build a template.

App Sandbox applies the image to the virtual disk itself, so your file is staged as
`C:\Windows\Panther\unattend.xml`. Windows Setup then runs its `specialize` and
`oobeSystem` passes, and ignores any `windowsPE` pass (disk partitioning, image
selection). Your file must create the user account. You can leave Username/Password blank,
or fill them in with the same account so SSH logins use it. The App Sandbox guest agent and
drivers are still installed from `SetupComplete.cmd`.

## Data folder (Windows host)

App Sandbox used to keep its data (VM list `vms.cfg`, templates, SSH key, `host.json`,
logs, WebView2 profiles and, by default, new VM disks) in `C:\ProgramData\AppSandbox`.
Now it asks on first launch where to keep it. It asks again if that folder goes missing,
and whenever you start it with:

```
AppSandbox.exe --choose-data-dir
```

**Setups.** You can keep several data folders side by side, each with a name and its own VM
list, for example "Working" and "Fresh". The **Setup** button next to **+ New Sandbox** shows
the one in use and lists the others with what each holds ("3 VMs: Dev, Test, Gaming" or
"Empty"). From there you can add a setup (an empty folder starts fresh), switch to another
one (stop all VMs first; App Sandbox restarts), or remove one from the list, which never
deletes files. The list is stored under `HKLM\SOFTWARE\AppSandbox\Setups`.

The choice is stored in `HKLM\SOFTWARE\AppSandbox\DataDirectory`, which the headless
daemon and the Python SDK also read. When you switch folders, App Sandbox offers to copy
the VM list and SSH key. VM disks stay where they are.

## Other OS (Windows host)

Pick **Other OS (install it yourself)** as the OS Type to run an OS App Sandbox doesn't set
up for you, such as Linux Mint, Fedora, Arch, Debian or Pop!_OS. Choose its installer ISO,
then create the VM.

- The VM boots the ISO on a blank disk, and its window opens by itself. Install the OS there
  the way you would on a PC. You create the user account in the OS's own installer.
- When the installer finishes, restart from inside the VM. It boots the installed system
  from the disk. The installer ISO stays attached as a DVD drive.
- Networking defaults to **External**: the VM joins your network like another device and
  gets its address and internet from your router. NAT is not offered, because it needs the
  App Sandbox agent to set the address, and **Internal** is host-only (no internet). Some
  Wi-Fi adapters can't be bridged; use Ethernet if External gets no connection.
- With a GPU attached, the Hyper-V display comes up as a second display card, which stops
  Xorg-based login screens (LightDM on Linux Mint, for example) from starting. Install the
  OS with **GPU: None**, run the Tools disc installer (it fixes this on every boot), then
  turn the GPU on.
- Secure Boot is off, so any installer boots, and so do the GPU kernel module and other
  unsigned drivers.

### App Sandbox window and GPU acceleration (Linux guests)

Other OS VMs also get a second disc, **ASB_TOOLS**. App Sandbox builds it the first time
you create an Other OS VM (it downloads the pinned Linux guest sources), keeps it in the
data folder's `guest-tools` folder, and inserts it into the VM when it is ready.

1. Create the VM with **GPU: None**, install your distribution and log in. The VM needs
   internet access.
2. Open a terminal and run the installer from the disc:
   ```
   sudo bash /run/media/$USER/ASB_TOOLS/install.sh    # Fedora, Arch, openSUSE
   sudo bash /media/$USER/ASB_TOOLS/install.sh        # Debian, Ubuntu, Mint
   ```
   It uses apt, dnf, pacman or zypper to install build tools and kernel headers, builds
   the `dxgkrnl` GPU module and the `asb_drm` virtual screen with DKMS (so they are rebuilt
   after kernel updates), installs the App Sandbox agent with its display, input, sound and
   clipboard services, and sets up Microsoft's D3D12 libraries and Mesa's D3D12 driver.
3. Restart the VM from inside it and log in. App Sandbox switches from the basic window to
   its own window, like Ubuntu VMs: right-click the title bar to match the window size, go
   full screen, mute sound or send keyboard shortcuts to the VM. The clipboard is shared.
4. Stop the VM, set **GPU: Default GPU** in Edit, start it, then start apps on the host GPU with `appsandbox-gpu <program>`, for
   example `appsandbox-gpu glxinfo -B`. For Steam games, set the launch options to
   `appsandbox-gpu %command%`.

Only apps started with `appsandbox-gpu` render on the host GPU. The desktop itself keeps
its normal driver, because its compositor can't show D3D12 buffers on the VM display. Once
the agent is installed, App Sandbox's Shutdown button works too. Without it, shut down from
inside the VM or use Force Stop. The installer log is `/var/log/appsandbox-install.log`.

The GPU module is built against your distribution's kernel. A very new kernel can be ahead
of what the module supports; the installer says so if the build fails.

The basic window keeps showing Hyper-V's own screen (boot messages and the text console),
so if the App Sandbox window ever stays empty, open the VM with Connect before logging in,
or check `journalctl -u appsandbox-display`. On X11 desktops (Cinnamon, MATE, Xfce) a small
helper, `appsandbox-x11-resize`, applies the window size; GNOME does it by itself. KDE
Plasma on Wayland may show the Hyper-V screen as a second monitor.

Without the Tools disc installer, the VM keeps the basic window, without sound, clipboard
or resizing; most Linux desktops let you pick a larger resolution in their display
settings. Not available for Other OS: SSH, file transfers and the API's screenshots and
input.

## Building and releasing (this fork)

The **App Sandbox Windows Build** workflow (`.github/workflows/main.yml`) builds the Windows
app on every push to `main`, and whenever you run it by hand. It uploads the build as an
artifact. To publish a release:

1. Open **Actions**, pick **App Sandbox Windows Build** and choose **Run workflow**.
2. Pick the branch and enter a **release_tag**, for example `v0.1.15-custom.2`.

The workflow builds the app, zips `bin\Release` as
`AppSandbox-<tag>-win-x64.zip` and publishes it as a pre-release on the Releases page.
Unzip it anywhere and run `AppSandbox.exe`; it needs no installer.

## Keeping things organised (suggested layout)

```
D:\AppSandbox\
  App\            AppSandbox.exe and its files (or C:\Program Files\AppSandbox)
  Setups\
    Working\      a data folder: vms.cfg, SSH key, logs and VM disks
    Fresh\
  ISOs\           Windows and Ubuntu installer images
  AnswerFiles\    your autounattend.xml files
```

By default a new VM's disk goes into the active setup folder. If you pick another
**HDD Location**, for example a faster or bigger drive, App Sandbox creates a subfolder named
after the VM there (`E:\VMs\Gaming\`). Deleting a VM removes only that subfolder.

## How to support the project

Show people on Reddit, Twitter, Youtube, Tiktok or your favorite forum how you use App Sandbox to do something cool.  Even if you just mention it's one of the tools in your workflow that would be super helpful, and will bring a lot of awareness to the project!  

## Sharing fixes and features

Thank you for sharing fixes and ideas! Pull requests, including AI-assisted changes
from your own fork, are welcome as suggestions. They are unlikely to be formally
reviewed or merged, but contributions that help shape a change will be credited.
See the [contribution guidelines](CONTRIBUTING.md) for details.

## License

AppSandbox is licensed under the [MIT License](LICENSE) — Copyright (c) 2026 James Stringer.

Guest drivers and bundled third-party components retain their own licenses,
including [asb-dxgkrnl](https://github.com/jamesstringer90/asb-dxgkrnl),
[asb-mesa](https://github.com/jamesstringer90/asb-mesa), and QEMU.
AppSandbox's Linux DRM module (`tools/linux/asb_drm/`) is dual-licensed MIT OR
GPL-2.0. See [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md) for component
licenses and source links.

## Acknowledgements

Beyond my own experience building [Easy-GPU-PV](https://github.com/jamesstringerparsec/Easy-GPU-PV), I found [NanaBox](https://github.com/M2Team/NanaBox) to be a really helpful resource for understanding HCS.

## Author

[James Stringer](https://www.linkedin.com/in/jamesstringerphotography/) — author of [Easy-GPU-PV](https://github.com/jamesstringerparsec/Easy-GPU-PV).
