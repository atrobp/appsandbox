App Sandbox Tools for Other OS (Linux) VMs
==========================================

This disc adds GPU acceleration to a Linux VM you installed yourself.

1. Finish installing your Linux distribution and log in.
2. Open a terminal and run the installer from this disc, for example:

     sudo bash /run/media/$USER/ASB_TOOLS/install.sh     (Fedora, Arch, openSUSE)
     sudo bash /media/$USER/ASB_TOOLS/install.sh         (Debian, Ubuntu, Mint)

   If the disc is not mounted, open it once in the file manager, or run:
     sudo mkdir -p /mnt/asb && sudo mount /dev/sr1 /mnt/asb && sudo bash /mnt/asb/install.sh

3. Shut the VM down, set GPU to Default GPU (Edit), and start it.
4. Run apps on the host GPU with:   appsandbox-gpu <program>
     appsandbox-gpu glxinfo -B          (the renderer should name your GPU)
     Steam launch options:  appsandbox-gpu %command%

The VM needs internet access (the installer downloads build tools and kernel
headers with your distribution's package manager) and a GPU chosen in
App Sandbox (Edit the VM, GPU: Default GPU).

What it installs: the dxgkrnl kernel module (DKMS), the App Sandbox agent
(mounts the host's GPU driver files and lets App Sandbox shut the VM down),
Microsoft's D3D12 libraries, and the appsandbox-gpu launcher. The desktop
itself keeps using its normal driver; only apps started with appsandbox-gpu
render on the host GPU.

Log: /var/log/appsandbox-install.log
