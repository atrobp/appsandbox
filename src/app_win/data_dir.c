/* First-launch prompt for the App Sandbox data folder (see backend_win/data_dir.h).

   Shown by the GUI before the core starts when:
     - no folder has been chosen yet,
     - the chosen folder no longer exists (e.g. a removed external drive), or
     - AppSandbox.exe was started with --choose-data-dir.
   The headless daemon never prompts; it uses whatever is configured. */

#include <windows.h>
#include <shlobj.h>
#include <wchar.h>
#include <stdlib.h>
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
BOOL asb_data_dir_pick(HWND owner, const wchar_t *initial, wchar_t *out, size_t cch)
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
const wchar_t *asb_data_dir_validate(const wchar_t *dir)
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

/* "Contains 2 VMs: Dev, Test" / "Empty - no VMs yet" for the prompts. */
static void describe_folder(const wchar_t *dir, wchar_t *out, size_t cch)
{
    int vms = 0, templates = 0;
    wchar_t names[400] = { 0 };
    asb_setup_summary(dir, &vms, &templates, names, ARRAYSIZE(names));
    if (!vms && !templates)
        swprintf_s(out, cch, L"(empty - no VMs yet)");
    else if (vms)
        swprintf_s(out, cch, L"(contains %d VM%s: %s%s)", vms, vms == 1 ? L"" : L"s", names,
                   templates ? L", plus templates" : L"");
    else
        swprintf_s(out, cch, L"(contains %d template%s, no VMs)", templates, templates == 1 ? L"" : L"s");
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
        wchar_t contents[600];
        describe_folder(current, contents, ARRAYSIZE(contents));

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
            } else if (!asb_data_dir_pick(owner, current, chosen, MAX_PATH)) {
                continue;
            }
        } else {
            swprintf_s(msg, ARRAYSIZE(msg),
                L"Where should App Sandbox keep its data?\n\n"
                L"This folder holds the VM list, templates, SSH keys, settings and, "
                L"by default, new VM disks.\n\n"
                L"%s:\n    %s\n    %s\n\n"
                L"Yes - use this folder\n"
                L"No - choose another folder\n"
                L"Cancel - quit\n\n"
                L"You can change it later by starting AppSandbox.exe --choose-data-dir.",
                configured ? L"Current folder" : L"Default", current, contents);
            answer = MessageBoxW(owner, msg, L"App Sandbox - Data Folder",
                                 MB_YESNOCANCEL | MB_ICONQUESTION | MB_DEFBUTTON1);
            if (answer == IDCANCEL) return FALSE;
            if (answer == IDYES) {
                wcscpy_s(chosen, MAX_PATH, current);
            } else if (!asb_data_dir_pick(owner, current, chosen, MAX_PATH)) {
                continue;
            }
        }

        error = asb_data_dir_validate(chosen);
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
    /* Make sure the chosen folder is in the setups list (named after the folder). */
    {
        AsbSetup list[ASB_MAX_SETUPS];
        asb_setups_list(list, ASB_MAX_SETUPS);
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

/* ---------------------------------------------------------------- setups --- */

static BOOL same_path(const wchar_t *a, const wchar_t *b)
{
    wchar_t fa[MAX_PATH], fb[MAX_PATH];
    size_t la, lb;
    if (!GetFullPathNameW(a, MAX_PATH, fa, NULL)) wcscpy_s(fa, MAX_PATH, a);
    if (!GetFullPathNameW(b, MAX_PATH, fb, NULL)) wcscpy_s(fb, MAX_PATH, b);
    la = wcslen(fa); lb = wcslen(fb);
    while (la > 3 && fa[la - 1] == L'\\') fa[--la] = 0;
    while (lb > 3 && fb[lb - 1] == L'\\') fb[--lb] = 0;
    return _wcsicmp(fa, fb) == 0;
}

static int cmp_setup(const void *a, const void *b)
{
    return _wcsicmp(((const AsbSetup *)a)->name, ((const AsbSetup *)b)->name);
}

static int read_setups(AsbSetup *out, int max)
{
    HKEY key;
    DWORD i, count = 0;
    if (RegOpenKeyExW(HKEY_LOCAL_MACHINE, ASB_SETUPS_REG_KEY, 0, KEY_READ, &key) != ERROR_SUCCESS)
        return 0;
    for (i = 0; (int)count < max; i++) {
        DWORD name_len = ASB_SETUP_NAME_MAX, type = 0, size = sizeof(out[count].path);
        LSTATUS rc = RegEnumValueW(key, i, out[count].name, &name_len, NULL, &type,
                                   (BYTE *)out[count].path, &size);
        if (rc == ERROR_NO_MORE_ITEMS) break;
        if (rc != ERROR_SUCCESS || type != REG_SZ || !out[count].name[0]) continue;
        out[count].path[MAX_PATH - 1] = 0;
        if (out[count].path[0]) count++;
    }
    RegCloseKey(key);
    return (int)count;
}

static LSTATUS write_setup(const wchar_t *name, const wchar_t *path)
{
    HKEY key;
    LSTATUS rc = RegCreateKeyExW(HKEY_LOCAL_MACHINE, ASB_SETUPS_REG_KEY, 0, NULL, 0,
                                 KEY_SET_VALUE, NULL, &key, NULL);
    if (rc != ERROR_SUCCESS) return rc;
    rc = RegSetValueExW(key, name, 0, REG_SZ, (const BYTE *)path,
                        (DWORD)((wcslen(path) + 1) * sizeof(wchar_t)));
    RegCloseKey(key);
    return rc;
}

static BOOL name_taken(const AsbSetup *list, int count, const wchar_t *name)
{
    int i;
    for (i = 0; i < count; i++)
        if (_wcsicmp(list[i].name, name) == 0) return TRUE;
    return FALSE;
}

int asb_setups_list(AsbSetup *out, int max)
{
    wchar_t active[MAX_PATH], legacy[MAX_PATH];
    int count = read_setups(out, max), i;

    asb_data_dir(active, MAX_PATH);
    if (asb_setups_active(out, count) < 0 && count < max) {
        /* Register the folder in use, so the list always shows it. */
        wchar_t base[ASB_SETUP_NAME_MAX], name[ASB_SETUP_NAME_MAX];
        const wchar_t *leaf = wcsrchr(active, L'\\');
        asb_data_dir_default(legacy, MAX_PATH);
        if (same_path(active, legacy)) wcscpy_s(base, ARRAYSIZE(base), L"Default");
        else _snwprintf_s(base, ARRAYSIZE(base), _TRUNCATE, L"%s", leaf && leaf[1] ? leaf + 1 : active);
        wcscpy_s(name, ARRAYSIZE(name), base);
        for (i = 2; name_taken(out, count, name) && i < 100; i++)
            _snwprintf_s(name, ARRAYSIZE(name), _TRUNCATE, L"%s (%d)", base, i);
        if (write_setup(name, active) == ERROR_SUCCESS) {
            wcscpy_s(out[count].name, ASB_SETUP_NAME_MAX, name);
            wcscpy_s(out[count].path, MAX_PATH, active);
            count++;
        }
    }
    qsort(out, (size_t)count, sizeof(*out), cmp_setup);
    return count;
}

int asb_setups_active(const AsbSetup *list, int count)
{
    wchar_t active[MAX_PATH];
    int i;
    asb_data_dir(active, MAX_PATH);
    for (i = 0; i < count; i++)
        if (same_path(list[i].path, active)) return i;
    return -1;
}

const wchar_t *asb_setup_add(const wchar_t *name, const wchar_t *path)
{
    AsbSetup list[ASB_MAX_SETUPS];
    int count = asb_setups_list(list, ASB_MAX_SETUPS), i;
    const wchar_t *error;

    if (!name || !name[0]) return L"Give the setup a name.";
    if (wcslen(name) >= ASB_SETUP_NAME_MAX) return L"That name is too long.";
    if (wcspbrk(name, L"\\/\"")) return L"Names cannot contain \\, / or quotes.";
    if (name_taken(list, count, name)) return L"A setup with that name already exists.";
    if (count >= ASB_MAX_SETUPS) return L"Too many setups. Remove one first.";
    for (i = 0; i < count; i++)
        if (same_path(list[i].path, path))
            return L"That folder is already a setup.";
    error = asb_data_dir_validate(path);
    if (error) return error;
    if (write_setup(name, path) != ERROR_SUCCESS) return L"Could not save the setup to the registry.";
    return NULL;
}

const wchar_t *asb_setup_remove(const wchar_t *name)
{
    AsbSetup list[ASB_MAX_SETUPS];
    int count = asb_setups_list(list, ASB_MAX_SETUPS), active = asb_setups_active(list, count);
    HKEY key;
    LSTATUS rc;
    if (active >= 0 && _wcsicmp(list[active].name, name) == 0)
        return L"You cannot remove the setup you are using. Switch to another one first.";
    if (RegOpenKeyExW(HKEY_LOCAL_MACHINE, ASB_SETUPS_REG_KEY, 0, KEY_SET_VALUE, &key) != ERROR_SUCCESS)
        return L"Could not open the setups list.";
    rc = RegDeleteValueW(key, name);
    RegCloseKey(key);
    return rc == ERROR_SUCCESS || rc == ERROR_FILE_NOT_FOUND ? NULL : L"Could not remove the setup.";
}

/* Reads <dir>\vms.cfg (UTF-8, "[VM]" / "[Template]" sections with Name= lines). */
void asb_setup_summary(const wchar_t *dir, int *vm_count, int *template_count,
                       wchar_t *vm_names, size_t cch)
{
    wchar_t path[MAX_PATH], line[1024];
    FILE *f = NULL;
    int section = 0;   /* 1 = VM, 2 = template */
    *vm_count = 0;
    *template_count = 0;
    if (cch) vm_names[0] = 0;
    swprintf_s(path, MAX_PATH, L"%s\\vms.cfg", dir);
    if (_wfopen_s(&f, path, L"r, ccs=UTF-8") != 0 || !f) return;
    while (fgetws(line, ARRAYSIZE(line), f)) {
        size_t n = wcslen(line);
        while (n && (line[n - 1] == L'\n' || line[n - 1] == L'\r')) line[--n] = 0;
        if (line[0] == L'[') {
            section = _wcsicmp(line, L"[VM]") == 0 ? 1 : _wcsicmp(line, L"[Template]") == 0 ? 2 : 0;
            if (section == 1) (*vm_count)++;
            else if (section == 2) (*template_count)++;
        } else if (section == 1 && _wcsnicmp(line, L"Name=", 5) == 0 && line[5] && cch) {
            size_t used = wcslen(vm_names);
            if (used + wcslen(line + 5) + 6 < cch) {
                if (used) wcscat_s(vm_names, cch, L", ");
                wcscat_s(vm_names, cch, line + 5);
            } else if (used + 4 < cch && !wcsstr(vm_names, L"...")) {
                wcscat_s(vm_names, cch, L"...");
            }
        }
    }
    fclose(f);
}

BOOL asb_relaunch_after_exit(void)
{
    wchar_t exe[MAX_PATH], cmd[MAX_PATH + 64];
    STARTUPINFOW si;
    PROCESS_INFORMATION pi;
    if (!GetModuleFileNameW(NULL, exe, MAX_PATH)) return FALSE;
    swprintf_s(cmd, ARRAYSIZE(cmd), L"\"%s\" --after-pid %lu", exe, GetCurrentProcessId());
    ZeroMemory(&si, sizeof(si)); si.cb = sizeof(si);
    ZeroMemory(&pi, sizeof(pi));
    if (!CreateProcessW(exe, cmd, NULL, NULL, FALSE, 0, NULL, NULL, &si, &pi)) return FALSE;
    CloseHandle(pi.hThread);
    CloseHandle(pi.hProcess);
    return TRUE;
}
