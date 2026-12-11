<img width="1028" height="446" alt="App Sandbox" src="https://github.com/user-attachments/assets/f66dcaff-201e-4cf5-8e23-bc480338f353" />


# App Sandbox

App Sandbox is a virtual machine app for Windows and macOS that's focused on performance and ease of use.

[![All-time downloads](https://img.shields.io/github/downloads/jamesstringer90/appsandbox/total?style=for-the-badge&label=All-time%20downloads)](https://github.com/jamesstringer90/appsandbox/releases) [![Discord](https://img.shields.io/badge/Discord-Join%20the%20community-5865F2?style=for-the-badge&logo=discord&logoColor=white)](https://discord.gg/gzKH2C3yzD)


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
- **Builds and releases from GitHub Actions.** See
  [Building and releasing](#building-and-releasing-this-fork).

Existing VMs and the old `C:\ProgramData\AppSandbox` data are left as they are.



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
