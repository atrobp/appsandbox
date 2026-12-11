/* First-launch prompt for the App Sandbox data folder (see backend_win/data_dir.h).

   Shown by the GUI before the core starts when:
     - no folder has been chosen yet,
     - the chosen folder no longer exists (e.g. a removed external drive), or
     - AppSandbox.exe was started with --choose-data-dir.
   The headless daemon never prompts; it uses whatever is configured. */

#include <windows.h>
#include <shlobj.h>
#include <wchar.h>
#include "../backend_win/data_dir.h"

#pragma comment(lib, "shell32.lib")
#pragma comment(lib, "ole32.lib")
#pragma comment(lib, "advapi32.lib")

static int CALLBACK browse_init_proc(HWND hwnd, UINT msg, LPARAM lp, LPARAM data)
{
    (void)lp;
    if (msg == BFFM_INITIALIZED && data)
        SendMessageW(hwnd, BFFM_SETSELECTIONW, TRUE, data);
    return 0;
}

/* Folder picker. initial may be a folder that does not exist yet. */
static BOOL pick_folder(HWND owner, const wchar_t *initial, wchar_t *out, size_t cch)
{
    BROWSEINFOW bi;
    PIDLIST_ABSOLUTE pidl;
    wchar_t path[MAX_PATH] = { 0 }, start[MAX_PATH] = { 0 };
    BOOL ok = FALSE;

    /* Start at the deepest existing parent of the suggestion. */
    if (initial) {
        wchar_t *slash;
        wcscpy_s(start, MAX_PATH, initial);
        while (start[0] && GetFileAttributesW(start) == INVALID_FILE_ATTRIBUTES &&
               (slash = wcsrchr(start, L'\\')) != NULL)
            *slash = L'\0';
    }

    ZeroMemory(&bi, sizeof(bi));
    bi.hwndOwner = owner;
    bi.lpszTitle = L"Choose the folder where App Sandbox keeps its data "
                   L"(VM list, templates, keys, settings and new VM disks). "
                   L"An \"AppSandbox\" subfolder is a good choice.";
    bi.ulFlags = BIF_RETURNONLYFSDIRS | BIF_NEWDIALOGSTYLE | BIF_EDITBOX | BIF_VALIDATE;
    bi.lpfn = browse_init_proc;
    bi.lParam = (LPARAM)(start[0] ? start : NULL);

    pidl = SHBrowseForFolderW(&bi);
    if (!pidl) return FALSE;
    if (SHGetPathFromIDListW(pidl, path) && path[0]) {
        wcscpy_s(out, cch, path);
        ok = TRUE;
    }
    CoTaskMemFree(pidl);
    return ok;
}

/* Reject folders the app cannot use. Returns NULL when fine. */
static const wchar_t *validate_folder(const wchar_t *dir)
{
    wchar_t probe[MAX_PATH];
    HANDLE h;
    UINT type;
    wchar_t root[4] = { 0 };

    if (!dir[0] || wcslen(dir) > MAX_PATH - 64)
        return L"That path is too long. Pick a shorter folder.";
    if (dir[0] == L'\\' && dir[1] == L'\\')
        return L"Network folders are not supported. Pick a folder on a local drive.";
    if (dir[1] == L':') {
        root[0] = dir[0]; root[1] = L':'; root[2] = L'\\';
        type = GetDriveTypeW(root);
        if (type == DRIVE_REMOTE || type == DRIVE_CDROM || type == DRIVE_NO_ROOT_DIR)
            return L"Pick a folder on a local fixed or removable drive.";
    }

    CreateDirectoryW(dir, NULL);
    if (GetFileAttributesW(dir) == INVALID_FILE_ATTRIBUTES)
        return L"The folder could not be created.";
    swprintf_s(probe, MAX_PATH, L"%s\\.asb_write_test", dir);
    h = CreateFileW(probe, GENERIC_WRITE, 0, NULL, CREATE_ALWAYS,
                    FILE_ATTRIBUTE_TEMPORARY | FILE_FLAG_DELETE_ON_CLOSE, NULL);
    if (h == INVALID_HANDLE_VALUE)
        return L"App Sandbox cannot write to that folder.";
    CloseHandle(h);
    return NULL;
}

BOOL asb_data_dir_prompt(HWND owner, BOOL force)
{
    wchar_t current[MAX_PATH] = { 0 }, legacy[MAX_PATH], chosen[MAX_PATH] = { 0 };
    wchar_t msg[2048];
    BOOL configured = asb_data_dir_configured(current, MAX_PATH);
    BOOL missing = configured && GetFileAttributesW(current) == INVALID_FILE_ATTRIBUTES;
    int answer;

    if (configured && !missing && !force)
        return TRUE;

    asb_data_dir_default(legacy, MAX_PATH);
    if (!configured) wcscpy_s(current, MAX_PATH, legacy);

    for (;;) {
        const wchar_t *error;

        if (missing) {
            swprintf_s(msg, ARRAYSIZE(msg),
                L"The App Sandbox data folder was not found:\n\n    %s\n\n"
                L"Yes - choose a different folder\n"
                L"No - keep this folder (connect its drive first; if it is still "
                L"missing an empty one is created)\n"
                L"Cancel - quit",
                current);
            answer = MessageBoxW(owner, msg, L"App Sandbox - Data Folder",
                                 MB_YESNOCANCEL | MB_ICONWARNING | MB_DEFBUTTON1);
            if (answer == IDCANCEL) return FALSE;
            if (answer == IDNO) {
                wcscpy_s(chosen, MAX_PATH, current);
            } else if (!pick_folder(owner, current, chosen, MAX_PATH)) {
                continue;
            }
        } else {
            swprintf_s(msg, ARRAYSIZE(msg),
                L"Where should App Sandbox keep its data?\n\n"
                L"This folder holds the VM list, templates, SSH keys, settings and, "
                L"by default, new VM disks.\n\n"
                L"%s:\n    %s\n\n"
                L"Yes - use this folder\n"
                L"No - choose another folder\n"
                L"Cancel - quit\n\n"
                L"You can change it later by starting AppSandbox.exe --choose-data-dir.",
                configured ? L"Current folder" : L"Default", current);
            answer = MessageBoxW(owner, msg, L"App Sandbox - Data Folder",
                                 MB_YESNOCANCEL | MB_ICONQUESTION | MB_DEFBUTTON1);
            if (answer == IDCANCEL) return FALSE;
            if (answer == IDYES) {
                wcscpy_s(chosen, MAX_PATH, current);
            } else if (!pick_folder(owner, current, chosen, MAX_PATH)) {
                continue;
            }
        }

        error = validate_folder(chosen);
        if (error) {
            swprintf_s(msg, ARRAYSIZE(msg), L"%s\n\n%s", error, chosen);
            MessageBoxW(owner, msg, L"App Sandbox - Data Folder", MB_OK | MB_ICONERROR);
            continue;
        }
        break;
    }

    if (asb_data_dir_store(chosen) != ERROR_SUCCESS) {
        MessageBoxW(owner, L"Could not save the data folder setting to the registry "
                           L"(HKLM\\SOFTWARE\\AppSandbox).",
                    L"App Sandbox - Data Folder", MB_OK | MB_ICONERROR);
        return FALSE;
    }

    /* Data is not moved automatically: VM entries hold absolute disk paths, so
       VMs and templates in the old folder keep working from where they are.
       Offer to carry over the VM list and the SSH keypair. */
    {
        const wchar_t *from = configured ? current : legacy;
        wchar_t old_cfg[MAX_PATH], new_cfg[MAX_PATH];
        swprintf_s(old_cfg, MAX_PATH, L"%s\\vms.cfg", from);
        swprintf_s(new_cfg, MAX_PATH, L"%s\\vms.cfg", chosen);
        if (_wcsicmp(chosen, from) != 0 &&
            GetFileAttributesW(old_cfg) != INVALID_FILE_ATTRIBUTES &&
            GetFileAttributesW(new_cfg) == INVALID_FILE_ATTRIBUTES) {
            swprintf_s(msg, ARRAYSIZE(msg),
                L"Your existing VM list is in:\n    %s\n\n"
                L"Copy it (and the App Sandbox SSH key) to the new folder so your VMs "
                L"still show up?\n(VM disks stay where they are; nothing is deleted.)",
                from);
            if (MessageBoxW(owner, msg, L"App Sandbox - Data Folder",
                            MB_YESNO | MB_ICONQUESTION) == IDYES) {
                static const wchar_t *keys[] = { L"id_appsandbox", L"id_appsandbox.pub" };
                wchar_t src[MAX_PATH], dst[MAX_PATH];
                int i;
                CopyFileW(old_cfg, new_cfg, TRUE);
                swprintf_s(dst, MAX_PATH, L"%s\\ssh", chosen);
                CreateDirectoryW(dst, NULL);
                for (i = 0; i < 2; i++) {
                    swprintf_s(src, MAX_PATH, L"%s\\ssh\\%s", from, keys[i]);
                    swprintf_s(dst, MAX_PATH, L"%s\\ssh\\%s", chosen, keys[i]);
                    CopyFileW(src, dst, TRUE);
                }
            }
        }
    }
    return TRUE;
}
