#ifndef ASB_DATA_DIR_H
#define ASB_DATA_DIR_H

/* AppSandbox host data folder.

   Everything App Sandbox keeps on the host -- vms.cfg (the VM list), templates,
   the SSH keypair, host.json/headless.log, WebView2 profiles and, by default,
   new VM disks -- lives in one folder. It used to be hard-coded to
   %ProgramData%\AppSandbox. The folder is now chosen by the user (the GUI asks
   on first launch, see src/app_win/data_dir.c) and remembered machine-wide in

       HKLM\SOFTWARE\AppSandbox  DataDirectory  (REG_SZ)

   so the GUI, the headless daemon, the core DLL and the Python SDK all agree.
   When the value is missing the old default %ProgramData%\AppSandbox is used,
   so existing installs keep working unchanged.

   Header-only (static functions) on purpose: both AppSandbox.exe and
   appsandbox_core.dll include it, and neither needs to export it. */

#include <windows.h>
#include <wchar.h>
#include <stdio.h>

#define ASB_DATA_DIR_REG_KEY   L"SOFTWARE\\AppSandbox"
#define ASB_DATA_DIR_REG_VALUE L"DataDirectory"

/* Legacy/default location: %ProgramData%\AppSandbox. */
static __inline void asb_data_dir_default(wchar_t *out, size_t cch)
{
    wchar_t base[MAX_PATH];
    DWORD n;
    if (!out || !cch) return;
    n = GetEnvironmentVariableW(L"ProgramData", base, MAX_PATH);
    if (!n || n >= MAX_PATH)
        wcscpy_s(base, MAX_PATH, L"C:\\ProgramData");
    _snwprintf_s(out, cch, _TRUNCATE, L"%s\\AppSandbox", base);
}

/* The folder the user picked, if any. FALSE when nothing is configured. */
static __inline BOOL asb_data_dir_configured(wchar_t *out, size_t cch)
{
    wchar_t value[MAX_PATH] = { 0 };
    DWORD size = sizeof(value);
    size_t len;
    if (!out || !cch) return FALSE;
    out[0] = L'\0';
    if (RegGetValueW(HKEY_LOCAL_MACHINE, ASB_DATA_DIR_REG_KEY, ASB_DATA_DIR_REG_VALUE,
                     RRF_RT_REG_SZ | RRF_RT_REG_EXPAND_SZ, NULL, value, &size) != ERROR_SUCCESS)
        return FALSE;
    value[MAX_PATH - 1] = L'\0';
    len = wcslen(value);
    while (len > 3 && (value[len - 1] == L'\\' || value[len - 1] == L'/'))
        value[--len] = L'\0';
    if (!len) return FALSE;
    wcscpy_s(out, cch, value);
    return TRUE;
}

/* Effective data folder: the configured one, else %ProgramData%\AppSandbox. */
static __inline void asb_data_dir(wchar_t *out, size_t cch)
{
    if (!asb_data_dir_configured(out, cch))
        asb_data_dir_default(out, cch);
}

/* <data folder>\<leaf>. */
static __inline void asb_data_path(wchar_t *out, size_t cch, const wchar_t *leaf)
{
    wchar_t dir[MAX_PATH];
    asb_data_dir(dir, MAX_PATH);
    if (leaf && leaf[0])
        _snwprintf_s(out, cch, _TRUNCATE, L"%s\\%s", dir, leaf);
    else
        _snwprintf_s(out, cch, _TRUNCATE, L"%s", dir);
}

/* Create the data folder (and its parents). */
static __inline void asb_data_dir_ensure(void)
{
    wchar_t dir[MAX_PATH], *p;
    asb_data_dir(dir, MAX_PATH);
    for (p = dir; *p; p++) {
        if ((*p == L'\\' || *p == L'/') && p > dir && p[-1] != L':' && p[-1] != L'\\') {
            wchar_t c = *p;
            *p = L'\0';
            CreateDirectoryW(dir, NULL);
            *p = c;
        }
    }
    CreateDirectoryW(dir, NULL);
}

/* Remember a folder (machine-wide). Needs admin, which AppSandbox.exe has. */
static __inline LSTATUS asb_data_dir_store(const wchar_t *dir)
{
    HKEY key;
    LSTATUS rc = RegCreateKeyExW(HKEY_LOCAL_MACHINE, ASB_DATA_DIR_REG_KEY, 0, NULL, 0,
                                 KEY_SET_VALUE, NULL, &key, NULL);
    if (rc != ERROR_SUCCESS) return rc;
    rc = RegSetValueExW(key, ASB_DATA_DIR_REG_VALUE, 0, REG_SZ, (const BYTE *)dir,
                        (DWORD)((wcslen(dir) + 1) * sizeof(wchar_t)));
    RegCloseKey(key);
    return rc;
}

/* ---- Named setups (GUI only, src/app_win/data_dir.c) ----
   A "setup" is a data folder with a name, e.g. "Working" -> C:\ProgramData\AppSandbox,
   "Fresh" -> D:\AppSandbox-Fresh. The list lives in HKLM\SOFTWARE\AppSandbox\Setups
   (value name = setup name, data = folder). Exactly one is active: the one whose
   folder equals DataDirectory. Removing a setup only forgets it; no files are touched. */

#define ASB_SETUPS_REG_KEY L"SOFTWARE\\AppSandbox\\Setups"
#define ASB_MAX_SETUPS     32
#define ASB_SETUP_NAME_MAX 64

typedef struct {
    wchar_t name[ASB_SETUP_NAME_MAX];
    wchar_t path[MAX_PATH];
} AsbSetup;

/* All known setups, sorted by name. The active data folder is registered first
   if it is missing ("Default" for %ProgramData%\AppSandbox, else the folder name). */
int  asb_setups_list(AsbSetup *out, int max);
/* Index of the active setup in a list from asb_setups_list, or -1. */
int  asb_setups_active(const AsbSetup *list, int count);
/* Add a setup. Returns NULL on success, else a message for the user. */
const wchar_t *asb_setup_add(const wchar_t *name, const wchar_t *path);
/* Forget a setup (never the active one). Returns NULL on success, else a message. */
const wchar_t *asb_setup_remove(const wchar_t *name);
/* What is in a data folder: VM and template counts plus "a, b, c" VM names. */
void asb_setup_summary(const wchar_t *dir, int *vm_count, int *template_count,
                       wchar_t *vm_names, size_t cch);
/* NULL if the folder can hold App Sandbox data (creates it), else a message. */
const wchar_t *asb_data_dir_validate(const wchar_t *dir);
/* Folder picker. FALSE if cancelled. */
BOOL asb_data_dir_pick(HWND owner, const wchar_t *initial, wchar_t *out, size_t cch);
/* Relaunch AppSandbox.exe after this process exits (used after switching setups). */
BOOL asb_relaunch_after_exit(void);

/* GUI only (src/app_win/data_dir.c). Asks where to keep App Sandbox's data when
   no folder is configured, when the configured folder is gone, or always when
   force is TRUE (AppSandbox.exe --choose-data-dir). Returns FALSE if the user
   cancelled, in which case the app should exit. */
BOOL asb_data_dir_prompt(HWND owner, BOOL force);

#endif /* ASB_DATA_DIR_H */
