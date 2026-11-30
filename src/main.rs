#![windows_subsystem = "windows"]

use std::ffi::c_void;
use std::os::windows::process::CommandExt;
use std::panic::{catch_unwind, AssertUnwindSafe};
use std::path::Path;
use std::ptr::{null, null_mut};
use std::sync::atomic::{AtomicBool, AtomicPtr, AtomicU32, Ordering};
use std::sync::{Mutex, OnceLock};
use std::time::{Duration, Instant};

use windows_sys::Win32::Foundation::{
    CloseHandle, GetLastError, ERROR_ALREADY_EXISTS, HANDLE, HINSTANCE, HWND, INVALID_HANDLE_VALUE,
    LPARAM, LRESULT, POINT, RECT, WPARAM,
};
use windows_sys::Win32::Graphics::Gdi::{
    BeginPaint, CreateSolidBrush, DeleteObject, DrawTextW, EndPaint, FillRect, FrameRect,
    GetDC, GetStockObject, GetSysColorBrush, InvalidateRect, ReleaseDC,
    SelectObject, SetBkMode, SetTextColor, UpdateWindow, COLOR_3DSHADOW, COLOR_BTNFACE,
    COLOR_WINDOW, DEFAULT_GUI_FONT, DT_CALCRECT, DT_LEFT, DT_NOPREFIX, DT_SINGLELINE,
    DT_WORDBREAK, HBRUSH, PAINTSTRUCT, TRANSPARENT,
};
use windows_sys::Win32::System::Diagnostics::ToolHelp::{
    CreateToolhelp32Snapshot, Process32FirstW, Process32NextW, PROCESSENTRY32W, TH32CS_SNAPPROCESS,
};
use windows_sys::Win32::System::LibraryLoader::{
    GetModuleFileNameW, GetModuleHandleW, GetProcAddress, LoadLibraryW,
};
use windows_sys::Win32::System::Registry::{
    RegCloseKey, RegCreateKeyExW, RegDeleteValueW, RegOpenKeyExW, RegQueryValueExW, RegSetValueExW,
    HKEY, HKEY_CURRENT_USER, HKEY_LOCAL_MACHINE, KEY_READ, KEY_SET_VALUE, KEY_WRITE, REG_DWORD,
    REG_OPTION_NON_VOLATILE, REG_SZ,
};
use windows_sys::Win32::System::Threading::{
    CreateMutexW, GetExitCodeProcess, OpenProcess, SetProcessWorkingSetSize, TerminateProcess,
    WaitForSingleObject, PROCESS_QUERY_INFORMATION, PROCESS_SET_QUOTA, PROCESS_TERMINATE,
};
use windows_sys::Win32::UI::Input::KeyboardAndMouse::{
    RegisterHotKey, UnregisterHotKey, MOD_ALT, MOD_CONTROL, MOD_NOREPEAT,
};
use windows_sys::Win32::UI::Shell::{
    IsUserAnAdmin, ShellExecuteExW, ShellExecuteW, Shell_NotifyIconW, NIF_ICON, NIF_INFO,
    NIF_MESSAGE, NIF_TIP, NIIF_INFO, NIM_ADD, NIM_DELETE, NIM_MODIFY, NOTIFYICONDATAW,
    SEE_MASK_NOCLOSEPROCESS, SHELLEXECUTEINFOW,
};
use windows_sys::Win32::UI::WindowsAndMessaging::*;

const HOTKEY_TOGGLE: i32 = 1;
const HOTKEY_RESTORE: i32 = 2;
const TIMER_ID: usize = 1;
const TIMER_MENU_HINT: usize = 2;
const TRAY_ID: u32 = 1;
const TRAY_CALLBACK: u32 = WM_APP + 1;
const MENU_TOGGLE: u32 = 1001;
const MENU_RESTORE: u32 = 1002;
const MENU_EXIT: u32 = 1003;
const MENU_LATENCY_ENABLE: u32 = 1010;
const MENU_LATENCY_DISABLE: u32 = 1011;
const MENU_LATENCY_APPLY: u32 = 1012;
const MENU_LATENCY_RESTORE: u32 = 1013;
const MENU_ABOUT: u32 = 1014;
const MENU_GITHUB: u32 = 1015;
const MENU_POWER_ON: u32 = 1016;
const MENU_POWER_OFF: u32 = 1017;
const MENU_TIMER_STARTUP: u32 = 1018;
const MENU_CLOSE_EPIC: u32 = 1019;
const MENU_STEAM_TWEAKS: u32 = 1020;
const MENU_REPAIR_XBOX: u32 = 1021;
const MENU_XBOX_HELPER: u32 = 1022;
const MENU_TEXT_INPUT: u32 = 1023;
const MENU_REPAIR_SEARCH: u32 = 1024;
const MENU_SECURITY_TWEAKS: u32 = 1027;
const MENU_BACKGROUND_RAM: u32 = 1025;
const MENU_GPU_PANEL: u32 = 1026;
const MENU_DEFENDER_CORE: u32 = 1028;
const CLASS_NAME: &str = "ExplorerGameModeNativeWindow";
const HINT_CLASS_NAME: &str = "ExplorerGameModeHintWindow";
const STATUS_CLASS_NAME: &str = "ExplorerGameModeStatusWindow";
const STATUS_WIDTH: i32 = 480;
const STATUS_HEIGHT: i32 = 200;
const WM_APP_PROGRESS: u32 = WM_APP + 20;
const HINT_STATIC_ID: usize = 1;
const HINT_WIDTH: i32 = 380;
const HINT_PADDING: i32 = 10;
const SS_NOPREFIX: u32 = 0x0000_0080;

const APP_NAME: &str = "Explorer Game Mode";
const APP_TAGLINE: &str = "Lower Latency and Extra RAM Tweaks";
const EXTENDED_SCRIPT: &str = include_str!("extended_profile.ps1");
const GITHUB_URL: &str = "https://github.com/codyrainy-bit";

const REG_PRIORITY_CONTROL: &str = "SYSTEM\\CurrentControlSet\\Control\\PriorityControl";
const REG_SYSTEM_PROFILE: &str =
    "SOFTWARE\\Microsoft\\Windows NT\\CurrentVersion\\Multimedia\\SystemProfile";
const REG_GAMES_TASK: &str =
    "SOFTWARE\\Microsoft\\Windows NT\\CurrentVersion\\Multimedia\\SystemProfile\\Tasks\\Games";
const REG_KERNEL: &str = "SYSTEM\\CurrentControlSet\\Control\\Session Manager\\kernel";
const REG_BACKUP: &str = "Software\\CodyRainy\\ExplorerGameMode\\LatencyBackup";
const REG_RUN: &str = "SOFTWARE\\Microsoft\\Windows\\CurrentVersion\\Run";
const TIMER_RUN_NAME: &str = "TimerResolution";
const TIMER_TOOL: &str = "C:\\Explorer Game Mode Tools\\Timer Resolution\\SetTimerResolution.exe";
const TIMER_URL: &str = "https://raw.githubusercontent.com/codyrainy-bit/ExplorerGameMode/main/tools/SetTimerResolution.exe";
const REG_SETTINGS: &str = "Software\\CodyRainy\\ExplorerGameMode";
const REG_MACHINE_SETTINGS: &str = "SOFTWARE\\CodyRainy\\ExplorerGameMode";
const DEFENDER_CORE_SERVICE_KEY: &str = "SYSTEM\\CurrentControlSet\\Services\\MDCoreSvc";
const DEFENDER_CORE_FOLDER: &str = "C:\\Program Files\\Windows Defender";
const DEFENDER_CORE_BACKUP: &str =
    "C:\\ProgramData\\CodyRainy\\ExplorerGameMode\\defender-core-backup";
const DEFENDER_CORE_STATE: &str =
    "C:\\ProgramData\\CodyRainy\\ExplorerGameMode\\defender-core-state.json";
const STEAM_MOD_DLL_URL: &str =
    "https://raw.githubusercontent.com/codyrainy-bit/ExplorerGameMode/main/tools/steam/umpdc.dll";
const STEAM_MOD_SYSTEM_URL: &str =
    "https://raw.githubusercontent.com/codyrainy-bit/ExplorerGameMode/main/tools/steam/umpdc_system.dll";
const STEAM_MOD_DLL_SIZE: u64 = 111_616;
const STEAM_MOD_SYSTEM_SIZE: u64 = 92_448;
const STEAM_TRIM_INTERVAL_SECS: u64 = 10;

static GAME_MODE: AtomicBool = AtomicBool::new(false);
static TIMER_ENABLED: AtomicBool = AtomicBool::new(false);
static STEAM_TRIM_ENABLED: AtomicBool = AtomicBool::new(false);
static STATUS_ACTIVE: AtomicBool = AtomicBool::new(false);
static STATUS_WINDOW: AtomicPtr<c_void> = AtomicPtr::new(null_mut());
static STATUS_HEADING: OnceLock<Mutex<String>> = OnceLock::new();
static OPERATION_PROGRESS: OnceLock<Mutex<(u32, String)>> = OnceLock::new();
static MENU_OPEN: AtomicBool = AtomicBool::new(false);
static MENU_HINT_ID: AtomicU32 = AtomicU32::new(0);
static MENU_HANDLE: AtomicPtr<c_void> = AtomicPtr::new(null_mut());
static HINT_WINDOW: AtomicPtr<c_void> = AtomicPtr::new(null_mut());
static HINT_TEXT_HANDLE: AtomicPtr<c_void> = AtomicPtr::new(null_mut());
static TASKBAR_CREATED: AtomicU32 = AtomicU32::new(0);
static CUSTOM_ICON: AtomicPtr<c_void> = AtomicPtr::new(null_mut());
static WINDOW_HANDLE: AtomicPtr<c_void> = AtomicPtr::new(null_mut());

type NtSetTimerResolutionFn = unsafe extern "system" fn(u32, u8, *mut u32) -> i32;
type NtQueryTimerResolutionFn = unsafe extern "system" fn(*mut u32, *mut u32, *mut u32) -> i32;

fn wide(value: &str) -> Vec<u16> {
    value.encode_utf16().chain(std::iter::once(0)).collect()
}

fn set_wide(destination: &mut [u16], value: &str) {
    let source: Vec<u16> = value.encode_utf16().collect();
    let count = source.len().min(destination.len().saturating_sub(1));
    destination[..count].copy_from_slice(&source[..count]);
    destination[count] = 0;
}

unsafe fn app_icon(fallback: *const u16) -> HICON {
    let custom = CUSTOM_ICON.load(Ordering::SeqCst);
    if custom.is_null() {
        LoadIconW(null_mut(), fallback)
    } else {
        custom
    }
}

unsafe fn load_custom_icon(instance: HINSTANCE) {
    let icon = LoadIconW(instance, 1usize as *const u16);
    CUSTOM_ICON.store(icon, Ordering::SeqCst);
}

unsafe fn for_each_explorer(mut action: impl FnMut(u32)) {
    let snapshot = CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0);
    if snapshot == INVALID_HANDLE_VALUE {
        return;
    }

    let mut entry: PROCESSENTRY32W = std::mem::zeroed();
    entry.dwSize = std::mem::size_of::<PROCESSENTRY32W>() as u32;

    if Process32FirstW(snapshot, &mut entry) != 0 {
        loop {
            let length = entry
                .szExeFile
                .iter()
                .position(|character| *character == 0)
                .unwrap_or(entry.szExeFile.len());
            let name = String::from_utf16_lossy(&entry.szExeFile[..length]);
            if name.eq_ignore_ascii_case("explorer.exe") {
                action(entry.th32ProcessID);
            }

            if Process32NextW(snapshot, &mut entry) == 0 {
                break;
            }
        }
    }

    CloseHandle(snapshot);
}

unsafe fn process_running(name: &str) -> bool {
    let snapshot = CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0);
    if snapshot == INVALID_HANDLE_VALUE {
        return false;
    }
    let mut entry: PROCESSENTRY32W = std::mem::zeroed();
    entry.dwSize = std::mem::size_of::<PROCESSENTRY32W>() as u32;
    let mut found = false;
    if Process32FirstW(snapshot, &mut entry) != 0 {
        loop {
            let length = entry
                .szExeFile
                .iter()
                .position(|character| *character == 0)
                .unwrap_or(entry.szExeFile.len());
            if String::from_utf16_lossy(&entry.szExeFile[..length]).eq_ignore_ascii_case(name) {
                found = true;
                break;
            }
            if Process32NextW(snapshot, &mut entry) == 0 {
                break;
            }
        }
    }
    CloseHandle(snapshot);
    found
}

unsafe fn terminate_processes(name: &str) -> usize {
    let snapshot = CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0);
    if snapshot == INVALID_HANDLE_VALUE {
        return 0;
    }
    let mut entry: PROCESSENTRY32W = std::mem::zeroed();
    entry.dwSize = std::mem::size_of::<PROCESSENTRY32W>() as u32;
    let mut terminated = 0;
    if Process32FirstW(snapshot, &mut entry) != 0 {
        loop {
            let length = entry
                .szExeFile
                .iter()
                .position(|character| *character == 0)
                .unwrap_or(entry.szExeFile.len());
            if String::from_utf16_lossy(&entry.szExeFile[..length]).eq_ignore_ascii_case(name) {
                let process = OpenProcess(PROCESS_TERMINATE, 0, entry.th32ProcessID);
                if !process.is_null() {
                    if TerminateProcess(process, 1) != 0 {
                        terminated += 1;
                    }
                    CloseHandle(process);
                }
            }
            if Process32NextW(snapshot, &mut entry) == 0 {
                break;
            }
        }
    }
    CloseHandle(snapshot);
    terminated
}

unsafe fn stop_explorer() {
    for_each_explorer(|process_id| {
        let process = OpenProcess(PROCESS_TERMINATE, 0, process_id);
        if !process.is_null() {
            TerminateProcess(process, 1);
            CloseHandle(process);
        }
    });
}

unsafe fn explorer_is_running() -> bool {
    let mut found = false;
    for_each_explorer(|_| found = true);
    found
}

unsafe fn restore_explorer() {
    GAME_MODE.store(false, Ordering::SeqCst);
    if !explorer_is_running() {
        let operation = wide("open");
        let executable = wide("explorer.exe");
        ShellExecuteW(
            null_mut(),
            operation.as_ptr(),
            executable.as_ptr(),
            null(),
            null(),
            SW_SHOWNORMAL,
        );
    }
}

unsafe fn tray_data(game_mode: bool, add_icon: bool) -> NOTIFYICONDATAW {
    let mut data: NOTIFYICONDATAW = std::mem::zeroed();
    data.cbSize = std::mem::size_of::<NOTIFYICONDATAW>() as u32;
    data.hWnd = WINDOW_HANDLE.load(Ordering::SeqCst);
    data.uID = TRAY_ID;
    data.uFlags = NIF_MESSAGE | NIF_ICON | NIF_TIP;
    data.uCallbackMessage = TRAY_CALLBACK;
    data.hIcon = app_icon(if game_mode {
        IDI_WARNING
    } else {
        IDI_APPLICATION
    });
    set_wide(
        &mut data.szTip,
        if game_mode {
            "Explorer Game Mode - ON"
        } else {
            "Explorer Game Mode - OFF"
        },
    );

    let result = if add_icon {
        Shell_NotifyIconW(NIM_ADD, &data)
    } else {
        Shell_NotifyIconW(NIM_MODIFY, &data)
    };
    if !add_icon && result == 0 {
        Shell_NotifyIconW(NIM_ADD, &data);
    }
    data
}

unsafe fn update_tray(add_icon: bool) {
    tray_data(GAME_MODE.load(Ordering::SeqCst), add_icon);
}

unsafe fn delete_tray() {
    let mut data: NOTIFYICONDATAW = std::mem::zeroed();
    data.cbSize = std::mem::size_of::<NOTIFYICONDATAW>() as u32;
    data.hWnd = WINDOW_HANDLE.load(Ordering::SeqCst);
    data.uID = TRAY_ID;
    Shell_NotifyIconW(NIM_DELETE, &data);
}

unsafe fn balloon(title: &str, message: &str) {
    let mut data: NOTIFYICONDATAW = std::mem::zeroed();
    data.cbSize = std::mem::size_of::<NOTIFYICONDATAW>() as u32;
    data.hWnd = WINDOW_HANDLE.load(Ordering::SeqCst);
    data.uID = TRAY_ID;
    data.uFlags = NIF_INFO;
    data.dwInfoFlags = NIIF_INFO;
    set_wide(&mut data.szInfoTitle, title);
    set_wide(&mut data.szInfo, message);
    Shell_NotifyIconW(NIM_MODIFY, &data);
}

unsafe fn show_balloon() {
    balloon(
        APP_NAME,
        "Right-click the tray icon for Lower Latency and Extra RAM Tweaks. Ctrl+Alt+G toggles game mode.",
    );
}

unsafe fn toggle_game_mode() {
    if GAME_MODE.load(Ordering::SeqCst) {
        restore_game_mode();
    } else {
        GAME_MODE.store(true, Ordering::SeqCst);
        update_tray(false);
        stop_explorer();
    }
}

unsafe fn restore_game_mode() {
    GAME_MODE.store(false, Ordering::SeqCst);
    restore_explorer();
    update_tray(true);
}

unsafe fn timer_proc(name: &[u8]) -> Option<*const c_void> {
    let module = LoadLibraryW(wide("ntdll.dll").as_ptr());
    if module.is_null() {
        return None;
    }
    GetProcAddress(module, name.as_ptr()).map(|function| function as *const c_void)
}

unsafe fn query_timer_ms() -> f64 {
    if let Some(proc) = timer_proc(b"NtQueryTimerResolution\0") {
        let query: NtQueryTimerResolutionFn = std::mem::transmute(proc);
        let mut minimum = 0u32;
        let mut maximum = 0u32;
        let mut current = 0u32;
        if query(&mut minimum, &mut maximum, &mut current) >= 0 {
            return current as f64 / 10_000.0;
        }
    }
    0.0
}

unsafe fn enable_timer() {
    let Some(proc) = timer_proc(b"NtSetTimerResolution\0") else {
        show_error("The Windows timer API could not be loaded.");
        return;
    };
    let set: NtSetTimerResolutionFn = std::mem::transmute(proc);
    let mut actual = 0u32;
    if set(5000, 1, &mut actual) >= 0 {
        TIMER_ENABLED.store(true, Ordering::SeqCst);
        let milliseconds = if actual > 0 {
            actual as f64 / 10_000.0
        } else {
            query_timer_ms()
        };
        show_info(
            "Lower Latency and Extra RAM Tweaks",
            &format!("Timer resolution is now {:.3} ms.", milliseconds),
        );
    } else {
        show_error("Windows refused the 0.5 ms timer request.");
    }
}

unsafe fn release_timer() {
    if !TIMER_ENABLED.swap(false, Ordering::SeqCst) {
        return;
    }
    if let Some(proc) = timer_proc(b"NtSetTimerResolution\0") {
        let set: NtSetTimerResolutionFn = std::mem::transmute(proc);
        let mut actual = 0u32;
        set(5000, 0, &mut actual);
    }
}

unsafe fn disable_timer() {
    release_timer();
    let current = query_timer_ms();
    let note = if current > 0.0 && current < 0.6 {
        "\n\nAnother timer tool is still holding a high-resolution request."
    } else {
        ""
    };
    show_info(
        "Lower Latency and Extra RAM Tweaks",
        &format!(
            "Timer request released. System timer: {:.3} ms.{}",
            current, note
        ),
    );
}

unsafe fn reg_open(root: HKEY, path: &str, access: u32) -> Option<HKEY> {
    let path_w = wide(path);
    let mut key: HKEY = null_mut();
    if RegOpenKeyExW(root, path_w.as_ptr(), 0, access, &mut key) == 0 {
        Some(key)
    } else {
        None
    }
}

unsafe fn reg_create(root: HKEY, path: &str) -> Option<HKEY> {
    let path_w = wide(path);
    let mut key: HKEY = null_mut();
    let status = RegCreateKeyExW(
        root,
        path_w.as_ptr(),
        0,
        null(),
        REG_OPTION_NON_VOLATILE,
        KEY_WRITE,
        null(),
        &mut key,
        null_mut(),
    );
    if status == 0 {
        Some(key)
    } else {
        None
    }
}

unsafe fn key_get_dword(key: HKEY, name: &str) -> Option<u32> {
    let name_w = wide(name);
    let mut value: u32 = 0;
    let mut size: u32 = 4;
    let mut kind: u32 = 0;
    let status = RegQueryValueExW(
        key,
        name_w.as_ptr(),
        null(),
        &mut kind,
        &mut value as *mut u32 as *mut u8,
        &mut size,
    );
    if status == 0 && kind == REG_DWORD && size == 4 {
        Some(value)
    } else {
        None
    }
}

unsafe fn key_get_string(key: HKEY, name: &str) -> Option<String> {
    let name_w = wide(name);
    let mut size: u32 = 0;
    let mut kind: u32 = 0;
    let status = RegQueryValueExW(
        key,
        name_w.as_ptr(),
        null(),
        &mut kind,
        null_mut(),
        &mut size,
    );
    if status != 0 && status != 234 {
        return None;
    }
    if kind != REG_SZ || size < 2 {
        return None;
    }

    let mut buffer = vec![0u16; (size as usize + 1) / 2 + 1];
    let mut buffer_size = (buffer.len() * 2) as u32;
    let status = RegQueryValueExW(
        key,
        name_w.as_ptr(),
        null(),
        &mut kind,
        buffer.as_mut_ptr() as *mut u8,
        &mut buffer_size,
    );
    if status != 0 {
        return None;
    }

    let length = buffer
        .iter()
        .position(|character| *character == 0)
        .unwrap_or(buffer.len());
    Some(String::from_utf16_lossy(&buffer[..length]))
}

unsafe fn key_set_dword(key: HKEY, name: &str, value: u32) -> bool {
    let name_w = wide(name);
    RegSetValueExW(
        key,
        name_w.as_ptr(),
        0,
        REG_DWORD,
        &value as *const u32 as *const u8,
        4,
    ) == 0
}

unsafe fn key_set_string(key: HKEY, name: &str, value: &str) -> bool {
    let name_w = wide(name);
    let data: Vec<u16> = value.encode_utf16().chain(std::iter::once(0)).collect();
    RegSetValueExW(
        key,
        name_w.as_ptr(),
        0,
        REG_SZ,
        data.as_ptr() as *const u8,
        (data.len() * 2) as u32,
    ) == 0
}

unsafe fn reg_get_dword(root: HKEY, path: &str, name: &str) -> Option<u32> {
    let key = reg_open(root, path, KEY_READ)?;
    let value = key_get_dword(key, name);
    RegCloseKey(key);
    value
}

unsafe fn reg_get_string(root: HKEY, path: &str, name: &str) -> Option<String> {
    let key = reg_open(root, path, KEY_READ)?;
    let value = key_get_string(key, name);
    RegCloseKey(key);
    value
}

unsafe fn profile_applied() -> bool {
    reg_get_dword(
        HKEY_LOCAL_MACHINE,
        REG_SYSTEM_PROFILE,
        "NetworkThrottlingIndex",
    ) == Some(0xFFFF_FFFF)
        && reg_get_dword(
            HKEY_LOCAL_MACHINE,
            REG_SYSTEM_PROFILE,
            "SystemResponsiveness",
        ) == Some(10)
        && reg_get_dword(HKEY_LOCAL_MACHINE, REG_GAMES_TASK, "Priority") == Some(6)
        && reg_get_string(HKEY_LOCAL_MACHINE, REG_GAMES_TASK, "Scheduling Category").as_deref()
            == Some("High")
        && reg_get_string(HKEY_LOCAL_MACHINE, REG_GAMES_TASK, "SFIO Priority").as_deref()
            == Some("High")
}

unsafe fn background_ram_applied() -> bool {
    reg_get_dword(
        HKEY_LOCAL_MACHINE,
        REG_MACHINE_SETTINGS,
        "BackgroundRamApplied",
    ) == Some(1)
}

unsafe fn reg_key_exists(root: HKEY, path: &str) -> bool {
    let Some(key) = reg_open(root, path, KEY_READ) else {
        return false;
    };
    RegCloseKey(key);
    true
}

struct GpuPanelTarget {
    vendor: &'static str,
    service: &'static str,
    label: &'static str,
    typical_mb: u32,
    breaks: &'static str,
}

fn gpu_panel_target() -> Option<GpuPanelTarget> {
    let candidates = [
        GpuPanelTarget {
            vendor: "NVIDIA",
            service: "NVDisplay.ContainerLocalSystem",
            label: "NVIDIA Control Panel",
            typical_mb: 120,
            breaks: "NVIDIA Control Panel, GeForce Experience integration, the NVIDIA overlay, and some display/color settings",
        },
        GpuPanelTarget {
            vendor: "NVIDIA",
            service: "NvContainerLocalSystem",
            label: "NVIDIA Container",
            typical_mb: 80,
            breaks: "GeForce Experience integration, the NVIDIA overlay, and some NVIDIA background features",
        },
        GpuPanelTarget {
            vendor: "AMD",
            service: "AMD External Events Utility",
            label: "AMD Radeon Software",
            typical_mb: 20,
            breaks: "AMD Radeon Software hotkeys, display event handling, and some Radeon features",
        },
        GpuPanelTarget {
            vendor: "AMD",
            service: "AMD Crash Defender Service",
            label: "AMD Graphics Service",
            typical_mb: 10,
            breaks: "AMD crash detection and recovery",
        },
        GpuPanelTarget {
            vendor: "Intel",
            service: "igfxCUIService",
            label: "Intel Graphics Command Center",
            typical_mb: 20,
            breaks: "Intel Graphics Command Center and some display features",
        },
        GpuPanelTarget {
            vendor: "Intel",
            service: "Intel(R) Graphics Command Center Service",
            label: "Intel Graphics Command Center",
            typical_mb: 20,
            breaks: "Intel Graphics Command Center and some display features",
        },
    ];
    for candidate in candidates {
        let path = format!(
            "SYSTEM\\CurrentControlSet\\Services\\{}",
            candidate.service
        );
        if unsafe { reg_key_exists(HKEY_LOCAL_MACHINE, &path) } {
            return Some(candidate);
        }
    }
    None
}

unsafe fn gpu_panel_disabled(target: &GpuPanelTarget) -> bool {
    let path = format!(
        "SYSTEM\\CurrentControlSet\\Services\\{}",
        target.service
    );
    reg_get_dword(HKEY_LOCAL_MACHINE, &path, "Start") == Some(4)
}

fn defender_core_present() -> bool {
    (unsafe { reg_key_exists(HKEY_LOCAL_MACHINE, DEFENDER_CORE_SERVICE_KEY) })
        || Path::new(DEFENDER_CORE_FOLDER).exists()
        || Path::new(DEFENDER_CORE_BACKUP).exists()
}

fn defender_core_disabled() -> bool {
    (unsafe {
        reg_get_dword(HKEY_LOCAL_MACHINE, DEFENDER_CORE_SERVICE_KEY, "Start") == Some(4)
    }) || !Path::new(DEFENDER_CORE_FOLDER).exists()
}

fn defender_core_pending_reboot() -> bool {
    (unsafe {
        reg_get_dword(HKEY_LOCAL_MACHINE, DEFENDER_CORE_SERVICE_KEY, "Start") == Some(4)
    }) && Path::new(DEFENDER_CORE_FOLDER).exists()
        && Path::new(DEFENDER_CORE_STATE).exists()
}

unsafe fn reg_set_dword(root: HKEY, path: &str, name: &str, value: u32) -> bool {
    let Some(key) = reg_open(root, path, KEY_SET_VALUE) else {
        return false;
    };
    let result = key_set_dword(key, name, value);
    RegCloseKey(key);
    result
}

unsafe fn reg_set_string(root: HKEY, path: &str, name: &str, value: &str) -> bool {
    let Some(key) = reg_open(root, path, KEY_SET_VALUE) else {
        return false;
    };
    let result = key_set_string(key, name, value);
    RegCloseKey(key);
    result
}

unsafe fn reg_delete(root: HKEY, path: &str, name: &str) -> bool {
    let Some(key) = reg_open(root, path, KEY_SET_VALUE) else {
        return false;
    };
    let name_w = wide(name);
    let status = RegDeleteValueW(key, name_w.as_ptr());
    RegCloseKey(key);
    status == 0 || status == 2
}

struct LatencyBackup {
    win32_priority: Option<u32>,
    network_throttling: Option<u32>,
    system_responsiveness: Option<u32>,
    games_gpu_priority: Option<u32>,
    games_priority: Option<u32>,
    games_scheduling: Option<String>,
    games_sfio: Option<String>,
    global_timer: Option<u32>,
}

unsafe fn capture_backup() -> LatencyBackup {
    LatencyBackup {
        win32_priority: reg_get_dword(
            HKEY_LOCAL_MACHINE,
            REG_PRIORITY_CONTROL,
            "Win32PrioritySeparation",
        ),
        network_throttling: reg_get_dword(
            HKEY_LOCAL_MACHINE,
            REG_SYSTEM_PROFILE,
            "NetworkThrottlingIndex",
        ),
        system_responsiveness: reg_get_dword(
            HKEY_LOCAL_MACHINE,
            REG_SYSTEM_PROFILE,
            "SystemResponsiveness",
        ),
        games_gpu_priority: reg_get_dword(HKEY_LOCAL_MACHINE, REG_GAMES_TASK, "GPU Priority"),
        games_priority: reg_get_dword(HKEY_LOCAL_MACHINE, REG_GAMES_TASK, "Priority"),
        games_scheduling: reg_get_string(HKEY_LOCAL_MACHINE, REG_GAMES_TASK, "Scheduling Category"),
        games_sfio: reg_get_string(HKEY_LOCAL_MACHINE, REG_GAMES_TASK, "SFIO Priority"),
        global_timer: reg_get_dword(
            HKEY_LOCAL_MACHINE,
            REG_KERNEL,
            "GlobalTimerResolutionRequests",
        ),
    }
}

unsafe fn backup_dword(key: HKEY, name: &str, value: Option<u32>) -> bool {
    let exists = value.is_some() as u32;
    let exists_name = format!("{}Exists", name);
    key_set_dword(key, name, value.unwrap_or(0)) && key_set_dword(key, &exists_name, exists)
}

unsafe fn backup_string(key: HKEY, name: &str, value: Option<&str>) -> bool {
    let exists = value.is_some() as u32;
    let exists_name = format!("{}Exists", name);
    key_set_string(key, name, value.unwrap_or("")) && key_set_dword(key, &exists_name, exists)
}

unsafe fn save_backup(backup: &LatencyBackup) -> bool {
    let Some(key) = reg_create(HKEY_CURRENT_USER, REG_BACKUP) else {
        return false;
    };

    let mut ok = true;
    ok &= backup_dword(key, "Win32PrioritySeparation", backup.win32_priority);
    ok &= backup_dword(key, "NetworkThrottlingIndex", backup.network_throttling);
    ok &= backup_dword(key, "SystemResponsiveness", backup.system_responsiveness);
    ok &= backup_dword(key, "GamesGpuPriority", backup.games_gpu_priority);
    ok &= backup_dword(key, "GamesPriority", backup.games_priority);
    ok &= backup_string(
        key,
        "GamesSchedulingCategory",
        backup.games_scheduling.as_deref(),
    );
    ok &= backup_string(key, "GamesSfioPriority", backup.games_sfio.as_deref());
    ok &= backup_dword(key, "GlobalTimerResolutionRequests", backup.global_timer);
    if ok {
        ok &= key_set_dword(key, "BackupValid", 1);
    }

    RegCloseKey(key);
    ok
}

unsafe fn optional_dword(key: HKEY, name: &str) -> Option<u32> {
    let exists = key_get_dword(key, &format!("{}Exists", name)).unwrap_or(0);
    if exists == 1 {
        key_get_dword(key, name)
    } else {
        None
    }
}

unsafe fn optional_string(key: HKEY, name: &str) -> Option<String> {
    let exists = key_get_dword(key, &format!("{}Exists", name)).unwrap_or(0);
    if exists == 1 {
        key_get_string(key, name)
    } else {
        None
    }
}

unsafe fn load_backup() -> Option<LatencyBackup> {
    let key = reg_open(HKEY_CURRENT_USER, REG_BACKUP, KEY_READ)?;
    if key_get_dword(key, "BackupValid").unwrap_or(0) != 1 {
        RegCloseKey(key);
        return None;
    }

    let backup = LatencyBackup {
        win32_priority: optional_dword(key, "Win32PrioritySeparation"),
        network_throttling: optional_dword(key, "NetworkThrottlingIndex"),
        system_responsiveness: optional_dword(key, "SystemResponsiveness"),
        games_gpu_priority: optional_dword(key, "GamesGpuPriority"),
        games_priority: optional_dword(key, "GamesPriority"),
        games_scheduling: optional_string(key, "GamesSchedulingCategory"),
        games_sfio: optional_string(key, "GamesSfioPriority"),
        global_timer: optional_dword(key, "GlobalTimerResolutionRequests"),
    };
    RegCloseKey(key);
    Some(backup)
}

unsafe fn apply_latency_settings(
    remove_webview2: bool,
    disable_text_input: bool,
    disable_background_ram: bool,
    safe_debloat: bool,
    remove_consumer_apps: bool,
) -> Result<(), String> {
    if load_backup().is_none() {
        let backup = capture_backup();
        if !save_backup(&backup) {
            return Err(
                "Could not save the current latency settings before changing them.".to_string(),
            );
        }
    }

    let mut failures: Vec<String> = Vec::new();

    if !reg_set_dword(
        HKEY_LOCAL_MACHINE,
        REG_PRIORITY_CONTROL,
        "Win32PrioritySeparation",
        42,
    ) {
        failures.push("Win32PrioritySeparation".to_string());
    }
    if !reg_set_dword(
        HKEY_LOCAL_MACHINE,
        REG_SYSTEM_PROFILE,
        "NetworkThrottlingIndex",
        0xFFFF_FFFF,
    ) {
        failures.push("NetworkThrottlingIndex".to_string());
    }
    if !reg_set_dword(
        HKEY_LOCAL_MACHINE,
        REG_SYSTEM_PROFILE,
        "SystemResponsiveness",
        10,
    ) {
        failures.push("SystemResponsiveness".to_string());
    }
    if !reg_set_dword(HKEY_LOCAL_MACHINE, REG_GAMES_TASK, "GPU Priority", 8) {
        failures.push("GPU Priority".to_string());
    }
    if !reg_set_dword(HKEY_LOCAL_MACHINE, REG_GAMES_TASK, "Priority", 6) {
        failures.push("Games Priority".to_string());
    }
    if !reg_set_string(
        HKEY_LOCAL_MACHINE,
        REG_GAMES_TASK,
        "Scheduling Category",
        "High",
    ) {
        failures.push("Scheduling Category".to_string());
    }
    if !reg_set_string(HKEY_LOCAL_MACHINE, REG_GAMES_TASK, "SFIO Priority", "High") {
        failures.push("SFIO Priority".to_string());
    }
    if !reg_set_dword(
        HKEY_LOCAL_MACHINE,
        REG_KERNEL,
        "GlobalTimerResolutionRequests",
        1,
    ) {
        failures.push("GlobalTimerResolutionRequests".to_string());
    }

    if !failures.is_empty() {
        return Err(format!("Could not update: {}.", failures.join(", ")));
    }

    let mut extra_args: Vec<&str> = Vec::new();
    if remove_webview2 {
        extra_args.push("-RemoveWebView2");
    }
    if disable_text_input {
        extra_args.push("-DisableTextInput");
    }
    if disable_background_ram {
        extra_args.push("-DisableBackgroundRam");
    }
    if safe_debloat {
        extra_args.push("-SafeDebloat");
    }
    if remove_consumer_apps {
        extra_args.push("-RemoveConsumerApps");
    }
    run_extended_profile_with_args("Apply", &extra_args)?;
    set_operation_progress(100, "Latency tweaks applied. Running Run-Installer.ps1...");
    run_installer_script()
}

unsafe fn restore_dword(
    root: HKEY,
    path: &str,
    name: &str,
    value: Option<u32>,
    failures: &mut Vec<String>,
) {
    let ok = match value {
        Some(value) => reg_set_dword(root, path, name, value),
        None => reg_delete(root, path, name),
    };
    if !ok {
        failures.push(name.to_string());
    }
}

unsafe fn restore_string(
    root: HKEY,
    path: &str,
    name: &str,
    value: Option<&str>,
    failures: &mut Vec<String>,
) {
    let ok = match value {
        Some(value) => reg_set_string(root, path, name, value),
        None => reg_delete(root, path, name),
    };
    if !ok {
        failures.push(name.to_string());
    }
}

unsafe fn restore_latency_settings() -> Result<(), String> {
    let extended = run_extended_profile("Restore");
    let Some(backup) = load_backup() else {
        return match extended {
            Ok(()) => Err("No previous settings backup was found.".to_string()),
            Err(error) => Err(format!("No previous settings backup was found.\n\n{error}")),
        };
    };

    let mut failures: Vec<String> = Vec::new();
    restore_dword(
        HKEY_LOCAL_MACHINE,
        REG_PRIORITY_CONTROL,
        "Win32PrioritySeparation",
        backup.win32_priority,
        &mut failures,
    );
    restore_dword(
        HKEY_LOCAL_MACHINE,
        REG_SYSTEM_PROFILE,
        "NetworkThrottlingIndex",
        backup.network_throttling,
        &mut failures,
    );
    restore_dword(
        HKEY_LOCAL_MACHINE,
        REG_SYSTEM_PROFILE,
        "SystemResponsiveness",
        backup.system_responsiveness,
        &mut failures,
    );
    restore_dword(
        HKEY_LOCAL_MACHINE,
        REG_GAMES_TASK,
        "GPU Priority",
        backup.games_gpu_priority,
        &mut failures,
    );
    restore_dword(
        HKEY_LOCAL_MACHINE,
        REG_GAMES_TASK,
        "Priority",
        backup.games_priority,
        &mut failures,
    );
    restore_string(
        HKEY_LOCAL_MACHINE,
        REG_GAMES_TASK,
        "Scheduling Category",
        backup.games_scheduling.as_deref(),
        &mut failures,
    );
    restore_string(
        HKEY_LOCAL_MACHINE,
        REG_GAMES_TASK,
        "SFIO Priority",
        backup.games_sfio.as_deref(),
        &mut failures,
    );
    restore_dword(
        HKEY_LOCAL_MACHINE,
        REG_KERNEL,
        "GlobalTimerResolutionRequests",
        backup.global_timer,
        &mut failures,
    );

    if failures.is_empty() && extended.is_ok() {
        reg_delete(HKEY_CURRENT_USER, REG_BACKUP, "BackupValid");
        Ok(())
    } else {
        let mut message = String::new();
        if !failures.is_empty() {
            message.push_str(&format!("Could not restore: {}.", failures.join(", ")));
        }
        if let Err(error) = extended {
            if !message.is_empty() {
                message.push_str("\n\n");
            }
            message.push_str(&error);
        }
        Err(message)
    }
}

unsafe fn current_exe_path() -> Result<String, String> {
    let mut buffer = vec![0u16; 1024];
    let length = GetModuleFileNameW(null_mut(), buffer.as_mut_ptr(), buffer.len() as u32);
    if length == 0 {
        return Err("Could not determine the application path.".to_string());
    }
    buffer.truncate(length as usize);
    Ok(String::from_utf16_lossy(&buffer))
}

unsafe fn run_installer_script() -> Result<(), String> {
    let executable = current_exe_path()?;
    let exe_dir = std::path::Path::new(&executable)
        .parent()
        .ok_or_else(|| "Could not determine the application folder.".to_string())?;
    let mut candidates = vec![exe_dir.join("Run-Installer.ps1")];
    if let Some(parent) = exe_dir.parent() {
        candidates.push(parent.join("Run-Installer.ps1"));
        if let Some(grandparent) = parent.parent() {
            candidates.push(grandparent.join("Run-Installer.ps1"));
        }
    }
    let script = candidates
        .into_iter()
        .find(|path| path.is_file())
        .ok_or_else(|| {
            format!(
                "Latency tweaks were applied, but Run-Installer.ps1 was not found beside the app, in its parent folder, or in the project root ({executable})."
            )
        })?;

    let mut child = std::process::Command::new("powershell.exe")
        .args(["-NoProfile", "-ExecutionPolicy", "Bypass", "-File"])
        .arg(&script)
        .stdout(std::process::Stdio::piped())
        .stderr(std::process::Stdio::piped())
        .creation_flags(0x0800_0000) // CREATE_NO_WINDOW
        .spawn()
        .map_err(|error| format!("Could not start Run-Installer.ps1: {error}"))?;
    let stdout = child
        .stdout
        .take()
        .ok_or_else(|| "Could not capture the installer script output.".to_string())?;
    let stderr = child
        .stderr
        .take()
        .ok_or_else(|| "Could not capture the installer script errors.".to_string())?;
    let error_reader = std::thread::spawn(move || {
        for line in std::io::BufRead::lines(std::io::BufReader::new(stderr)).map_while(Result::ok) {
            let line = line.trim();
            if !line.is_empty() {
                // SAFETY: the status window is updated through its existing shared progress state.
                unsafe { set_operation_progress(100, &format!("Installer: {line}")) };
            }
        }
    });
    for line in std::io::BufRead::lines(std::io::BufReader::new(stdout)).map_while(Result::ok) {
        let line = line.trim();
        if !line.is_empty() {
            set_operation_progress(100, line);
        }
    }
    let status = child
        .wait()
        .map_err(|error| format!("Could not wait for Run-Installer.ps1: {error}"))?;
    let _ = error_reader.join();
    if status.success() {
        Ok(())
    } else {
        Err(format!(
            "Run-Installer.ps1 exited with status {}.",
            status.code().unwrap_or(-1)
        ))
    }
}

unsafe fn run_extended_profile(mode: &str) -> Result<(), String> {
    run_extended_profile_with_args(mode, &[])
}

unsafe fn run_extended_profile_with_args(
    mode: &str,
    extra_args: &[&str],
) -> Result<(), String> {
    let script_path = std::env::temp_dir().join("ExplorerGameMode-extended.ps1");
    std::fs::write(&script_path, EXTENDED_SCRIPT)
        .map_err(|error| format!("Could not write the extended tweak script: {error}"))?;

    let mut command = std::process::Command::new("powershell.exe");
    command
        .args(["-NoProfile", "-ExecutionPolicy", "Bypass", "-File"])
        .arg(&script_path)
        .args(["-Mode", mode]);
    for argument in extra_args {
        command.arg(argument);
    }
    if let Ok(executable) = current_exe_path() {
        if let Some(directory) = std::path::Path::new(&executable).parent() {
            command.arg("-AppDir").arg(directory);
        }
    }
    let mut child = command
        .creation_flags(0x0800_0000)
        .spawn()
        .map_err(|error| format!("Could not run the extended tweak script: {error}"))?;

    let started = Instant::now();
    let status = loop {
        match child.try_wait() {
            Ok(Some(status)) => break status,
            Ok(None) => {
                if STATUS_ACTIVE.load(Ordering::SeqCst) {
                    read_operation_progress();
                }
                if started.elapsed() >= Duration::from_secs(600) {
                    let _ = child.kill();
                    let _ = child.wait();
                    return Err(
                        "The extended tweak script did not finish within 2 minutes. Check the log and try again."
                            .to_string(),
                    );
                }
                std::thread::sleep(Duration::from_millis(200));
            }
            Err(error) => {
                return Err(format!(
                    "Could not wait for the extended tweak script: {error}"
                ))
            }
        }
    };

    if status.success() {
        return Ok(());
    }

    let log_path = std::env::var_os("ProgramData")
        .map(std::path::PathBuf::from)
        .map(|path| {
            path.join("CodyRainy")
                .join("ExplorerGameMode")
                .join("extended.log")
        })
        .unwrap_or_default();
    let tail = std::fs::read_to_string(&log_path)
        .ok()
        .map(|text| {
            let lines: Vec<&str> = text.lines().collect();
            lines[lines.len().saturating_sub(8)..].join("\n")
        })
        .unwrap_or_default();

    if tail.is_empty() {
        Err("Some extended tweaks could not be applied. Run the app as administrator and try again."
            .to_string())
    } else {
        Err(format!(
            "Some extended tweaks could not be applied:\n\n{tail}"
        ))
    }
}

unsafe fn run_elevated(argument: &str) -> Result<(), String> {
    let executable = current_exe_path()?;
    let verb = wide("runas");
    let file = wide(&executable);
    let parameters = wide(argument);

    let mut info: SHELLEXECUTEINFOW = std::mem::zeroed();
    info.cbSize = std::mem::size_of::<SHELLEXECUTEINFOW>() as u32;
    info.fMask = SEE_MASK_NOCLOSEPROCESS;
    info.lpVerb = verb.as_ptr();
    info.lpFile = file.as_ptr();
    info.lpParameters = parameters.as_ptr();
    info.nShow = SW_SHOWNORMAL;

    if ShellExecuteExW(&mut info) == 0 {
        let code = GetLastError();
        if code == 1223 {
            return Err("Administrator permission was cancelled.".to_string());
        }
        return Err(format!(
            "Could not start the elevated helper (error {}).",
            code
        ));
    }
    if info.hProcess.is_null() {
        return Err("The elevated helper did not start correctly.".to_string());
    }

    let started = Instant::now();
    let mut exit_code: u32 = 1;
    let mut finished = false;
    loop {
        let wait = WaitForSingleObject(info.hProcess, 200);
        if wait == 0 {
            GetExitCodeProcess(info.hProcess, &mut exit_code);
            finished = true;
            break;
        }
        if wait == 258 {
            if STATUS_ACTIVE.load(Ordering::SeqCst) {
                read_operation_progress();
            }
            if started.elapsed() >= Duration::from_secs(600) {
                break;
            }
            continue;
        }
        break;
    }
    CloseHandle(info.hProcess);

    if !finished {
        return Err("The elevated helper did not finish in time.".to_string());
    }
    if exit_code == 0 {
        Ok(())
    } else {
        Err("The elevated helper reported an error.".to_string())
    }
}

unsafe fn ask_remove_webview2() -> bool {
    let text = wide(
        "Remove/disable Microsoft Edge WebView2?\n\nRecommended for maximum RAM savings. WebView2 is a Chromium runtime used by many apps and can keep a lot of RAM in use.\n\nWarning: This will break Xbox and Minecraft sign-in, the Xbox app, and other apps that use WebView2 until it is repaired. You can use 'Repair Xbox/Minecraft Sign-In' in this menu afterward.\n\nRemove/disable WebView2?",
    );
    let title = wide("LowLatency/RAMTweaks");
    MessageBoxW(
        null_mut(),
        text.as_ptr(),
        title.as_ptr(),
        MB_YESNO | MB_ICONWARNING | MB_DEFBUTTON2,
    ) == IDYES
}

unsafe fn ask_disable_text_input() -> bool {
    let text = wide(
        "Also disable the Text Input Management Service, TextInputHost.exe, and SearchHost.exe?\n\nThis typically saves 150-200 MB of RAM, mostly from SearchHost.exe. The exact amount varies.\n\nWarning: This breaks the taskbar search box, IMEs, the touch keyboard, handwriting, emoji input, and some text input features. Start-menu search still works.\n\nTo repair it later, use 'Text Input + Search UI: ON' in this menu, or run 'Repair Windows Search'. A restart may be required.\n\nDisable text input and the taskbar search UI?",
    );
    let title = wide("LowLatency/RAMTweaks");
    MessageBoxW(
        null_mut(),
        text.as_ptr(),
        title.as_ptr(),
        MB_YESNO | MB_ICONWARNING | MB_DEFBUTTON2,
    ) == IDYES
}

unsafe fn ask_disable_background_ram() -> bool {
    let text = wide(
        "Also disable optional background services for RAM?\n\nThis typically saves 65-120 MB. It turns off Windows Search indexing, notification push, clipboard history/sync, Phone Link, media controls, diagnostics, backup, link tracking, compatibility prompts, troubleshooters, and error reporting.\n\nWhat stops working: Start menu/File Explorer search, toast notifications, Win+V clipboard history, Phone Link, some media keys/overlays, backup, and some troubleshooters.\n\nBackground RAM Tweaks in the menu restores the exact original startup types and starts services that were running.\n\nDisable optional background services?",
    );
    let title = wide("LowLatency/RAMTweaks");
    MessageBoxW(
        null_mut(),
        text.as_ptr(),
        title.as_ptr(),
        MB_YESNO | MB_ICONWARNING | MB_DEFBUTTON2,
    ) == IDYES
}

unsafe fn ask_safe_debloat() -> bool {
    let text = wide(
        "Also apply the safe consumer/telemetry debloat?\n\nThis turns off ads and suggested content, lock-screen Spotlight suggestions, Widgets/News, Copilot, search highlights, the advertising ID, tailored experiences, and telemetry/feedback scheduled tasks. It typically saves 20-50 MB of RAM.\n\nIt does not remove apps, Defender, firewall, Windows Update, Xbox, printing, Bluetooth, Wi-Fi, or drivers. Restore LowLatency/RAMTweaks puts the previous registry values back and re-enables the telemetry tasks.\n\nApply the safe debloat?",
    );
    let title = wide("LowLatency/RAMTweaks");
    MessageBoxW(
        null_mut(),
        text.as_ptr(),
        title.as_ptr(),
        MB_YESNO | MB_ICONWARNING | MB_DEFBUTTON2,
    ) == IDYES
}

unsafe fn ask_remove_consumer_apps() -> bool {
    let text = wide(
        "Also remove the optional consumer apps that your debloated build removed?\n\nThis removes Weather, News, Photos, Calculator, Camera, Clock, Mail/Calendar, Paint, Snipping Tool, Sound Recorder, Media Player, Solitaire, Office Hub, Clipchamp, Teams (consumer), Skype, Maps, People, Feedback Hub, Get Help, Tips, 3D Viewer, Print 3D, Mixed Reality, OneNote, To Do, Phone Link, and Copilot if installed.\n\nIt keeps Store, Notepad, Xbox, Minecraft, WSL, Hyper-V, hardware control panels, and drivers. It does not remove Defender, firewall, Windows Update, printing, Bluetooth, or Wi-Fi.\n\nWarning: Removed apps must be reinstalled from the Store. Restore LowLatency/RAMTweaks cannot reinstall them. This mainly removes Start menu clutter and may save a small amount of background RAM.\n\nRemove these apps?",
    );
    let title = wide("LowLatency/RAMTweaks");
    MessageBoxW(
        null_mut(),
        text.as_ptr(),
        title.as_ptr(),
        MB_YESNO | MB_ICONWARNING | MB_DEFBUTTON2,
    ) == IDYES
}

fn latency_message(
    apply: bool,
    remove_webview2: bool,
    disable_text_input: bool,
    disable_background_ram: bool,
    safe_debloat: bool,
    remove_consumer_apps: bool,
) -> String {
    let mut message = if apply {
        match (remove_webview2, disable_text_input) {
            (true, true) => "LowLatency/RAMTweaks applied.\n\nEdge WebView2 was disabled. Use Repair Xbox/Minecraft Sign-In if Xbox or Minecraft sign-in stops working.\n\nText Input Service and taskbar search UI were disabled to save RAM. To restore the taskbar search box, IMEs, the touch keyboard, handwriting, and emoji input, use 'Text Input + Search UI: ON' or 'Repair Windows Search' in this menu.\n\nRestart Windows for the global timer change to take effect.",
            (true, false) => "LowLatency/RAMTweaks applied.\n\nEdge WebView2 was disabled. Use Repair Xbox/Minecraft Sign-In if Xbox or Minecraft sign-in stops working.\n\nRestart Windows for the global timer change to take effect.",
            (false, true) => "LowLatency/RAMTweaks applied.\n\nText Input Service and taskbar search UI were disabled to save RAM. To restore the taskbar search box, IMEs, the touch keyboard, handwriting, and emoji input, use 'Text Input + Search UI: ON' or 'Repair Windows Search' in this menu.\n\nRestart Windows for the global timer change to take effect.",
            (false, false) => "LowLatency/RAMTweaks applied.\n\nRestart Windows for the global timer change to take effect.",
        }
        .to_string()
    } else {
        "Previous latency settings restored.".to_string()
    };

    if apply && disable_background_ram {
        message.push_str("\n\nBackground RAM Tweaks were included. If search, notifications, clipboard history, Phone Link, or media controls stop working, turn Background RAM Tweaks OFF in this menu to restore the exact original services.");
    }
    if apply && safe_debloat {
        message.push_str("\n\nThe safe consumer/telemetry debloat was included. Restore LowLatency/RAMTweaks puts the previous registry values back and re-enables the telemetry tasks.");
    }
    if apply && remove_consumer_apps {
        message.push_str("\n\nOptional consumer apps were removed. Restore LowLatency/RAMTweaks cannot reinstall them; use the Store if you want them back.");
    }
    message
}

unsafe fn run_latency_action(apply: bool) {
    if apply {
        let text = wide(
            "This applies the latency registry profile, BCD clock settings, process priorities, the svchost service-splitting setting, selected device changes, power plans, and the DPC Checker startup entry.\n\nYou will be asked whether to remove Edge WebView2, whether to disable the Text Input Service plus taskbar search UI, whether to disable optional background services, whether to apply the safe consumer/telemetry debloat, and whether to remove optional consumer apps. Each choice lists what it breaks. Registry, task, service, and WebView2 changes can be restored from this menu; removed apps must be reinstalled from the Store.\n\nBluetooth and Wi-Fi are not touched.\n\nContinue?",
        );
        let title = wide("Lower Latency and Extra RAM Tweaks");
        let choice = MessageBoxW(
            null_mut(),
            text.as_ptr(),
            title.as_ptr(),
            MB_YESNO | MB_ICONWARNING | MB_DEFBUTTON2,
        );
        if choice != IDYES {
            return;
        }
    }

    let remove_webview2 = apply && ask_remove_webview2();
    let disable_text_input = apply && ask_disable_text_input();
    let disable_background_ram = apply && ask_disable_background_ram();
    let safe_debloat = apply && ask_safe_debloat();
    let remove_consumer_apps = apply && ask_remove_consumer_apps();

    if STATUS_ACTIVE.swap(true, Ordering::SeqCst) {
        show_info(
            "LowLatency/RAMTweaks",
            "Another tweak operation is already running. Wait for it to finish before starting another one.",
        );
        return;
    }

    let admin = IsUserAnAdmin() != 0;
    let heading = if apply {
        "Apply LowLatency/RAMTweaks"
    } else {
        "Restore LowLatency/RAMTweaks"
    };
    let initial = if apply {
        "Starting LowLatency/RAMTweaks..."
    } else {
        "Restoring previous settings..."
    };
    open_operation_status(heading, initial);

    let argument = if apply {
        let flags = (remove_webview2 as u8)
            | ((disable_text_input as u8) << 1)
            | ((disable_background_ram as u8) << 2)
            | ((safe_debloat as u8) << 3)
            | ((remove_consumer_apps as u8) << 4);
        format!("--apply-latency-{flags}")
    } else {
        "--restore-latency".to_string()
    };

    std::thread::spawn(move || {
        let result = unsafe {
            if admin {
                if apply {
                    apply_latency_settings(
                        remove_webview2,
                        disable_text_input,
                        disable_background_ram,
                        safe_debloat,
                        remove_consumer_apps,
                    )
                } else {
                    restore_latency_settings()
                }
            } else {
                run_elevated(&argument)
            }
        };
        STATUS_ACTIVE.store(false, Ordering::SeqCst);

        match result {
            Ok(()) if admin => {
                unsafe {
                    set_operation_progress(100, "Complete. See the message for details.");
                }
                std::thread::sleep(Duration::from_millis(1500));
                unsafe {
                    let window = STATUS_WINDOW.load(Ordering::SeqCst);
                    if !window.is_null() {
                        PostMessageW(window, WM_CLOSE, 0, 0);
                    }
                }
                show_info(
                    "Lower Latency and Extra RAM Tweaks",
                    &latency_message(
                        apply,
                        remove_webview2,
                        disable_text_input,
                        disable_background_ram,
                        safe_debloat,
                        remove_consumer_apps,
                    ),
                );
                prompt_restart_if_needed();
            }
            Ok(()) => {
                unsafe {
                    set_operation_progress(100, "Complete.");
                }
                std::thread::sleep(Duration::from_millis(1500));
                unsafe {
                    let window = STATUS_WINDOW.load(Ordering::SeqCst);
                    if !window.is_null() {
                        PostMessageW(window, WM_CLOSE, 0, 0);
                    }
                }
            }
            Err(error) => {
                unsafe {
                    set_operation_progress(100, "Failed. See the error message.");
                }
                std::thread::sleep(Duration::from_millis(1500));
                unsafe {
                    let window = STATUS_WINDOW.load(Ordering::SeqCst);
                    if !window.is_null() {
                        PostMessageW(window, WM_CLOSE, 0, 0);
                    }
                }
                show_error(&error);
            }
        }
    });
}

fn latency_helper(
    apply: bool,
    remove_webview2: bool,
    disable_text_input: bool,
    disable_background_ram: bool,
    safe_debloat: bool,
    remove_consumer_apps: bool,
) -> i32 {
    let result = unsafe {
        if apply {
            apply_latency_settings(
                remove_webview2,
                disable_text_input,
                disable_background_ram,
                safe_debloat,
                remove_consumer_apps,
            )
        } else {
            restore_latency_settings()
        }
    };
    match result {
        Ok(()) => {
            show_info(
                "Lower Latency and Extra RAM Tweaks",
                &latency_message(
                    apply,
                    remove_webview2,
                    disable_text_input,
                    disable_background_ram,
                    safe_debloat,
                    remove_consumer_apps,
                ),
            );
            prompt_restart_if_needed();
            0
        }
        Err(error) => {
            show_error(&error);
            1
        }
    }
}

fn operation_progress_path() -> std::path::PathBuf {
    std::env::var_os("ProgramData")
        .map(std::path::PathBuf::from)
        .map(|path| {
            path.join("CodyRainy")
                .join("ExplorerGameMode")
                .join("operation-progress.txt")
        })
        .unwrap_or_else(|| std::env::temp_dir().join("ExplorerGameMode-operation-progress.txt"))
}

fn operation_progress() -> &'static Mutex<(u32, String)> {
    OPERATION_PROGRESS.get_or_init(|| Mutex::new((0, "Starting...".to_string())))
}

fn status_heading() -> &'static Mutex<String> {
    STATUS_HEADING.get_or_init(|| Mutex::new("Explorer Game Mode".to_string()))
}

unsafe fn set_operation_progress(percent: u32, message: &str) {
    let percent = percent.min(100);
    let mut changed = false;
    {
        let mut state = match operation_progress().lock() {
            Ok(state) => state,
            Err(poisoned) => poisoned.into_inner(),
        };
        if state.0 != percent || state.1 != message {
            state.0 = percent;
            state.1.clear();
            state.1.push_str(message);
            changed = true;
        }
    }

    if changed {
        let window = STATUS_WINDOW.load(Ordering::SeqCst);
        if !window.is_null() {
            PostMessageW(window, WM_APP_PROGRESS, 0, 0);
        }
    }
}

unsafe fn read_operation_progress() {
    let path = operation_progress_path();
    let Ok(text) = std::fs::read_to_string(&path) else {
        return;
    };
    let line = text
        .lines()
        .next()
        .unwrap_or("")
        .trim()
        .trim_start_matches('\u{feff}');
    let Some((percent_text, message)) = line.split_once('|') else {
        return;
    };
    let Ok(percent) = percent_text.trim().parse::<u32>() else {
        return;
    };
    set_operation_progress(percent, message.trim());
}

unsafe fn paint_status_window(window: HWND) {
    let mut paint: PAINTSTRUCT = std::mem::zeroed();
    let dc = BeginPaint(window, &mut paint);
    if dc.is_null() {
        return;
    }

    let mut client: RECT = std::mem::zeroed();
    GetClientRect(window, &mut client);
    FillRect(dc, &client, GetSysColorBrush(COLOR_BTNFACE as i32));

    let old_font = SelectObject(dc, GetStockObject(DEFAULT_GUI_FONT));
    SetBkMode(dc, TRANSPARENT as i32);
    SetTextColor(dc, 0);

    let (percent, message) = match operation_progress().lock() {
        Ok(state) => (state.0.min(100), state.1.clone()),
        Err(poisoned) => {
            let state = poisoned.into_inner();
            (state.0.min(100), state.1.clone())
        }
    };

    let heading = match status_heading().lock() {
        Ok(heading) => heading.clone(),
        Err(poisoned) => poisoned.into_inner().clone(),
    };
    let title = wide(&heading);
    let mut title_rect = RECT {
        left: 20,
        top: 16,
        right: client.right - 20,
        bottom: 40,
    };
    DrawTextW(
        dc,
        title.as_ptr(),
        -1,
        &mut title_rect,
        DT_LEFT | DT_SINGLELINE,
    );

    let status = wide(&message);
    let mut status_rect = RECT {
        left: 20,
        top: 44,
        right: client.right - 20,
        bottom: client.bottom - 54,
    };
    DrawTextW(
        dc,
        status.as_ptr(),
        -1,
        &mut status_rect,
        DT_LEFT | DT_WORDBREAK | DT_NOPREFIX,
    );

    let percent_text = wide(&format!("{percent}%"));
    let mut percent_rect = RECT {
        left: 20,
        top: client.bottom - 48,
        right: client.right - 20,
        bottom: client.bottom - 30,
    };
    DrawTextW(
        dc,
        percent_text.as_ptr(),
        -1,
        &mut percent_rect,
        DT_LEFT | DT_SINGLELINE,
    );

    let bar = RECT {
        left: 20,
        top: client.bottom - 28,
        right: client.right - 20,
        bottom: client.bottom - 12,
    };
    FrameRect(dc, &bar, GetSysColorBrush(COLOR_3DSHADOW as i32));
    let inner = RECT {
        left: bar.left + 2,
        top: bar.top + 2,
        right: bar.right - 2,
        bottom: bar.bottom - 2,
    };
    FillRect(dc, &inner, GetSysColorBrush(COLOR_WINDOW as i32));
    let width = (inner.right - inner.left).max(0);
    let filled = (width as u32 * percent / 100) as i32;
    if filled > 0 {
        let fill = RECT {
            left: inner.left,
            top: inner.top,
            right: inner.left + filled,
            bottom: inner.bottom,
        };
        let brush = CreateSolidBrush(0x00D77800);
        FillRect(dc, &fill, brush);
        DeleteObject(brush);
    }

    SelectObject(dc, old_font);
    EndPaint(window, &paint);
}

unsafe extern "system" fn status_window_proc(
    window: HWND,
    message: u32,
    w_param: WPARAM,
    l_param: LPARAM,
) -> LRESULT {
    match message {
        WM_APP_PROGRESS => {
            InvalidateRect(window, null(), 0);
            0
        }
        WM_ERASEBKGND => 1,
        WM_PAINT => {
            paint_status_window(window);
            0
        }
        WM_CLOSE => {
            if STATUS_ACTIVE.load(Ordering::SeqCst) {
                0
            } else {
                DestroyWindow(window);
                0
            }
        }
        WM_DESTROY => {
            STATUS_WINDOW.store(null_mut(), Ordering::SeqCst);
            0
        }
        _ => DefWindowProcW(window, message, w_param, l_param),
    }
}

unsafe fn open_operation_status(heading: &str, initial: &str) {
    {
        let mut current = match status_heading().lock() {
            Ok(current) => current,
            Err(poisoned) => poisoned.into_inner(),
        };
        current.clear();
        current.push_str(heading);
    }

    let _ = std::fs::remove_file(operation_progress_path());
    set_operation_progress(0, initial);

    let existing = STATUS_WINDOW.load(Ordering::SeqCst);
    if !existing.is_null() {
        let title = wide(heading);
        SetWindowTextW(existing, title.as_ptr());
        ShowWindow(existing, SW_SHOW);
        SetForegroundWindow(existing);
        return;
    }

    let class_name = wide(STATUS_CLASS_NAME);
    let title = wide(heading);
    let instance = GetModuleHandleW(null());
    let screen_width = GetSystemMetrics(SM_CXSCREEN);
    let screen_height = GetSystemMetrics(SM_CYSCREEN);
    let x = (screen_width - STATUS_WIDTH) / 2;
    let y = (screen_height - STATUS_HEIGHT) / 2;
    let window = CreateWindowExW(
        0,
        class_name.as_ptr(),
        title.as_ptr(),
        WS_CAPTION | WS_SYSMENU | WS_VISIBLE,
        x,
        y,
        STATUS_WIDTH,
        STATUS_HEIGHT,
        null_mut(),
        null_mut(),
        instance,
        null(),
    );
    if window.is_null() {
        return;
    }

    STATUS_WINDOW.store(window, Ordering::SeqCst);
    ShowWindow(window, SW_SHOW);
    UpdateWindow(window);
    SetForegroundWindow(window);
}

unsafe fn run_repair_xbox_action() {
    if STATUS_ACTIVE.swap(true, Ordering::SeqCst) {
        show_info(
            "Xbox/Minecraft Sign-In Repair",
            "Another tweak operation is already running. Wait for it to finish before starting another one.",
        );
        return;
    }

    let admin = IsUserAnAdmin() != 0;
    open_operation_status(
        "Xbox/Minecraft Sign-In Repair",
        "Starting repair...",
    );

    std::thread::spawn(move || {
        let result = unsafe {
            if admin {
                run_extended_profile("RepairXbox")
            } else {
                run_elevated("--repair-xbox")
            }
        };
        STATUS_ACTIVE.store(false, Ordering::SeqCst);

        match result {
            Ok(()) if admin => {
                unsafe {
                    set_operation_progress(100, "Repair complete. See the message for details.");
                }
                std::thread::sleep(Duration::from_millis(1500));
                unsafe {
                    let window = STATUS_WINDOW.load(Ordering::SeqCst);
                    if !window.is_null() {
                        PostMessageW(window, WM_CLOSE, 0, 0);
                    }
                }
                show_info(
                    "Xbox/Minecraft Sign-In Repair",
                    "Xbox and Minecraft sign-in components were repaired.\n\nThis re-enabled the required Microsoft Account/Xbox services, restored or reinstalled Edge WebView2, and re-registered the Xbox/Gaming Services packages.\n\nIf Windows says a reboot is required, restart Windows before trying Xbox or Minecraft again.",
                );
            }
            Ok(()) => {
                unsafe {
                    set_operation_progress(100, "Repair complete.");
                }
                std::thread::sleep(Duration::from_millis(1500));
                unsafe {
                    let window = STATUS_WINDOW.load(Ordering::SeqCst);
                    if !window.is_null() {
                        PostMessageW(window, WM_CLOSE, 0, 0);
                    }
                }
            }
            Err(error) => {
                unsafe {
                    set_operation_progress(100, "Repair failed. See the error message.");
                }
                std::thread::sleep(Duration::from_millis(1500));
                unsafe {
                    let window = STATUS_WINDOW.load(Ordering::SeqCst);
                    if !window.is_null() {
                        PostMessageW(window, WM_CLOSE, 0, 0);
                    }
                }
                show_error(&error);
            }
        }
    });
}

fn repair_xbox_helper() -> i32 {
    match unsafe { run_extended_profile("RepairXbox") } {
        Ok(()) => {
            show_info(
                "Xbox/Minecraft Sign-In Repair",
                "Xbox and Minecraft sign-in components were repaired.\n\nThis re-enabled the required Microsoft Account/Xbox services, restored or reinstalled Edge WebView2, and re-registered the Xbox/Gaming Services packages.\n\nIf Windows says a reboot is required, restart Windows before trying Xbox or Minecraft again.",
            );
            0
        }
        Err(error) => {
            show_error(&error);
            1
        }
    }
}

unsafe fn run_repair_search_action() {
    let text = wide(
        "Repair Windows Search?\n\nThis restores the Search UI if its executable was disabled, enables and starts the Windows Search service, resets a damaged search index, and briefly restarts Windows Explorer (the taskbar). Open File Explorer windows will close.\n\nThe index rebuilds in the background and may take a while.\n\nContinue?",
    );
    let title = wide("Repair Windows Search");
    if MessageBoxW(
        null_mut(),
        text.as_ptr(),
        title.as_ptr(),
        MB_YESNO | MB_ICONWARNING | MB_DEFBUTTON2,
    ) != IDYES
    {
        return;
    }

    if STATUS_ACTIVE.swap(true, Ordering::SeqCst) {
        show_info(
            "Repair Windows Search",
            "Another tweak operation is already running. Wait for it to finish before starting another one.",
        );
        return;
    }

    let admin = IsUserAnAdmin() != 0;
    open_operation_status(
        "Repair Windows Search",
        "Starting Windows Search repair...",
    );

    std::thread::spawn(move || {
        let result = unsafe {
            if admin {
                run_extended_profile("RepairSearch")
            } else {
                run_elevated("--repair-search")
            }
        };
        STATUS_ACTIVE.store(false, Ordering::SeqCst);

        match result {
            Ok(()) if admin => {
                unsafe {
                    set_operation_progress(100, "Repair complete. See the message for details.");
                }
                std::thread::sleep(Duration::from_millis(1500));
                unsafe {
                    let window = STATUS_WINDOW.load(Ordering::SeqCst);
                    if !window.is_null() {
                        PostMessageW(window, WM_CLOSE, 0, 0);
                    }
                }
                show_info(
                    "Repair Windows Search",
                    "Windows Search was repaired.\n\nThe Search UI was restored if it had been disabled, and the Windows Search service is enabled and running. The search index will rebuild in the background, which can take a while on a large drive. The taskbar was restarted.\n\nIf the taskbar search box still does not respond, restart Windows.",
                );
            }
            Ok(()) => {
                unsafe {
                    set_operation_progress(100, "Repair complete.");
                }
                std::thread::sleep(Duration::from_millis(1500));
                unsafe {
                    let window = STATUS_WINDOW.load(Ordering::SeqCst);
                    if !window.is_null() {
                        PostMessageW(window, WM_CLOSE, 0, 0);
                    }
                }
            }
            Err(error) => {
                unsafe {
                    set_operation_progress(100, "Repair failed. See the error message.");
                }
                std::thread::sleep(Duration::from_millis(1500));
                unsafe {
                    let window = STATUS_WINDOW.load(Ordering::SeqCst);
                    if !window.is_null() {
                        PostMessageW(window, WM_CLOSE, 0, 0);
                    }
                }
                show_error(&error);
            }
        }
    });
}

fn repair_search_helper() -> i32 {
    match unsafe { run_extended_profile("RepairSearch") } {
        Ok(()) => {
            show_info(
                "Repair Windows Search",
                "Windows Search was repaired.\n\nThe Search UI was restored if it had been disabled, and the Windows Search service is enabled and running. The search index will rebuild in the background, which can take a while on a large drive. The taskbar was restarted.\n\nIf the taskbar search box still does not respond, restart Windows.",
            );
            0
        }
        Err(error) => {
            show_error(&error);
            1
        }
    }
}

fn power_message(mode: &str) -> &'static str {
    match mode {
        "PowerOn" => "CodyRainy LowLatency Power Plan is now active.",
        "PowerOff" => "The previous power plan was restored.",
        _ => "Power plan updated.",
    }
}

unsafe fn run_power_action(mode: &str) {
    if IsUserAnAdmin() != 0 {
        match run_extended_profile(mode) {
            Ok(()) => show_info("CodyRainy power plan", power_message(mode)),
            Err(error) => show_error(&error),
        }
        return;
    }

    let argument = match mode {
        "PowerOn" => "--power-on",
        _ => "--power-off",
    };
    match run_elevated(argument) {
        Ok(()) => {}
        Err(error) => show_error(&error),
    }
}

fn power_helper(mode: &str) -> i32 {
    match unsafe { run_extended_profile(mode) } {
        Ok(()) => {
            show_info("CodyRainy power plan", power_message(mode));
            0
        }
        Err(error) => {
            show_error(&error);
            1
        }
    }
}

unsafe fn windows_security_tweaks_enabled() -> bool {
    reg_get_dword(
        HKEY_CURRENT_USER,
        REG_SETTINGS,
        "WindowsSecurityTweaksEnabled",
    )
    .unwrap_or(0)
        != 0
}

unsafe fn run_windows_security_action(enable: bool) {
    if enable {
        let choice = MessageBoxW(
            null_mut(),
            wide("This disables Windows Defender features, SmartScreen, Windows Firewall, telemetry, Windows Defender Exploit Guard, and Windows Security Center.\n\nThis reduces system protection. Tamper Protection must already be OFF in Windows Security; it will not be bypassed. Your current values are backed up so OFF can restore them. A restart may be required.\n\nContinue?").as_ptr(),
            wide("Windows Security/RAMTweaks").as_ptr(),
            MB_YESNO | MB_ICONWARNING | MB_DEFBUTTON2,
        );
        if choice != IDYES {
            return;
        }
    }
    if IsUserAnAdmin() != 0 {
        let _ = windows_security_helper(enable);
        return;
    }
    let argument = if enable {
        "--security-on"
    } else {
        "--security-off"
    };
    if let Err(error) = run_elevated(argument) {
        show_error(&error);
    }
}

fn windows_security_helper(enable: bool) -> i32 {
    let mode = if enable { "SecurityOn" } else { "SecurityOff" };
    match unsafe { run_extended_profile(mode) } {
        Ok(()) => {
            let message = if enable {
                "Windows Security/RAMTweaks is ON.\n\nThe selected Defender, SmartScreen, Firewall, telemetry, Exploit Guard, and Security Center settings were disabled. Restart Windows to finish."
            } else {
                "Windows Security/RAMTweaks is OFF.\n\nYour previous security settings were restored. Restart Windows to finish restoring everything."
            };
            show_info("Windows Security/RAMTweaks", message);
            0
        }
        Err(error) => {
            show_error(&error);
            1
        }
    }
}

unsafe fn timer_startup_enabled() -> bool {
    reg_get_string(HKEY_LOCAL_MACHINE, REG_RUN, TIMER_RUN_NAME)
        .map(|value| {
            value
                .to_ascii_lowercase()
                .contains("settimerresolution.exe")
        })
        .unwrap_or(false)
}

unsafe fn ensure_timer_tool() -> Result<(), String> {
    if std::path::Path::new(TIMER_TOOL).exists() {
        return Ok(());
    }
    let directory = std::path::Path::new(TIMER_TOOL)
        .parent()
        .ok_or_else(|| "The timer tool path is invalid.".to_string())?;
    std::fs::create_dir_all(directory)
        .map_err(|error| format!("Could not create {}: {error}", directory.display()))?;
    let script = format!(
        "[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12; \
         Invoke-WebRequest -Uri '{TIMER_URL}' -OutFile '{TIMER_TOOL}' -UseBasicParsing -TimeoutSec 60"
    );
    let status = std::process::Command::new("powershell")
        .args([
            "-NoProfile",
            "-ExecutionPolicy",
            "Bypass",
            "-Command",
            &script,
        ])
        .creation_flags(0x0800_0000)
        .status()
        .map_err(|error| format!("Could not start PowerShell: {error}"))?;
    if !status.success() || !std::path::Path::new(TIMER_TOOL).exists() {
        return Err(
            "Could not download SetTimerResolution.exe from GitHub. Check your internet connection and try again."
                .to_string(),
        );
    }
    Ok(())
}

unsafe fn set_timer_startup(enable: bool) -> Result<(), String> {
    if enable {
        ensure_timer_tool()?;
        let value = format!("\"{TIMER_TOOL}\" --resolution 5040 --no-console");
        if !reg_set_string(HKEY_LOCAL_MACHINE, REG_RUN, TIMER_RUN_NAME, &value) {
            return Err("Could not add the timer startup entry.".to_string());
        }
        if !process_running("SetTimerResolution.exe") {
            std::process::Command::new(TIMER_TOOL)
                .args(["--resolution", "5040", "--no-console"])
                .creation_flags(0x0800_0000)
                .spawn()
                .map_err(|error| format!("Could not start SetTimerResolution.exe: {error}"))?;
        }
    } else {
        if timer_startup_enabled() && !reg_delete(HKEY_LOCAL_MACHINE, REG_RUN, TIMER_RUN_NAME) {
            return Err("Could not remove the timer startup entry.".to_string());
        }
        if process_running("SetTimerResolution.exe") {
            let _ = std::process::Command::new("taskkill")
                .args(["/IM", "SetTimerResolution.exe", "/F"])
                .creation_flags(0x0800_0000)
                .status();
        }
    }
    Ok(())
}

fn timer_startup_message(enable: bool) -> &'static str {
    if enable {
        "SetTimerResolution.exe will run at startup at 0.504 ms."
    } else {
        "The timer startup entry was removed and SetTimerResolution.exe was stopped."
    }
}

unsafe fn run_timer_startup_action(enable: bool) {
    if IsUserAnAdmin() != 0 {
        match set_timer_startup(enable) {
            Ok(()) => show_info("Timer resolution", timer_startup_message(enable)),
            Err(error) => show_error(&error),
        }
        return;
    }
    let argument = if enable {
        "--timer-startup-on"
    } else {
        "--timer-startup-off"
    };
    match run_elevated(argument) {
        Ok(()) => {}
        Err(error) => show_error(&error),
    }
}

fn timer_startup_helper(enable: bool) -> i32 {
    match unsafe { set_timer_startup(enable) } {
        Ok(()) => {
            show_info("Timer resolution", timer_startup_message(enable));
            0
        }
        Err(error) => {
            show_error(&error);
            1
        }
    }
}

fn steam_tweaks_log(message: &str) {
    let base = std::env::var_os("ProgramData")
        .map(std::path::PathBuf::from)
        .unwrap_or_else(std::env::temp_dir)
        .join("CodyRainy")
        .join("ExplorerGameMode");
    let _ = std::fs::create_dir_all(&base);
    let timestamp = std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map(|duration| duration.as_secs())
        .unwrap_or(0);
    if let Ok(mut file) = std::fs::OpenOptions::new()
        .create(true)
        .append(true)
        .open(base.join("steam-tweaks.log"))
    {
        use std::io::Write;
        let _ = writeln!(file, "[{timestamp}] {message}");
    }
}

unsafe fn steam_install_dir() -> Option<std::path::PathBuf> {
    let candidates = [
        reg_get_string(HKEY_CURRENT_USER, "Software\\Valve\\Steam", "SteamPath"),
        reg_get_string(
            HKEY_LOCAL_MACHINE,
            "SOFTWARE\\WOW6432Node\\Valve\\Steam",
            "InstallPath",
        ),
        reg_get_string(HKEY_LOCAL_MACHINE, "SOFTWARE\\Valve\\Steam", "InstallPath"),
    ];
    for candidate in candidates.into_iter().flatten() {
        let path = std::path::PathBuf::from(candidate.replace('/', "\\"));
        if path.join("steam.exe").is_file() {
            return Some(path);
        }
    }
    None
}

fn steam_mod_file_matches(path: &Path, expected_size: u64) -> bool {
    std::fs::metadata(path)
        .map(|metadata| metadata.is_file() && metadata.len() == expected_size)
        .unwrap_or(false)
}

fn steam_mod_expected(directory: &Path) -> bool {
    steam_mod_file_matches(&directory.join("umpdc.dll"), STEAM_MOD_DLL_SIZE)
        && steam_mod_file_matches(&directory.join("umpdc_system.dll"), STEAM_MOD_SYSTEM_SIZE)
}

unsafe fn steam_tweaks_enabled() -> bool {
    reg_get_dword(HKEY_CURRENT_USER, REG_SETTINGS, "SteamRamTweaksEnabled")
        .or_else(|| reg_get_dword(HKEY_CURRENT_USER, REG_SETTINGS, "SteamModEnabled"))
        .unwrap_or(1)
        != 0
}

unsafe fn set_steam_tweaks_enabled(enabled: bool) -> bool {
    let Some(key) = reg_create(HKEY_CURRENT_USER, REG_SETTINGS) else {
        return false;
    };
    let result = key_set_dword(
        key,
        "SteamRamTweaksEnabled",
        if enabled { 1 } else { 0 },
    );
    RegCloseKey(key);
    result
}

unsafe fn steam_tweaks_active() -> bool {
    steam_tweaks_enabled()
        && steam_install_dir()
            .map(|directory| steam_mod_expected(&directory))
            .unwrap_or(false)
}

unsafe fn close_xbox_helper_enabled() -> bool {
    reg_get_dword(HKEY_CURRENT_USER, REG_SETTINGS, "CloseXboxHelperEnabled").unwrap_or(1) != 0
}

unsafe fn set_close_xbox_helper_enabled(enabled: bool) -> bool {
    let Some(key) = reg_create(HKEY_CURRENT_USER, REG_SETTINGS) else {
        return false;
    };
    let result = key_set_dword(
        key,
        "CloseXboxHelperEnabled",
        if enabled { 1 } else { 0 },
    );
    RegCloseKey(key);
    result
}

fn text_input_host_enabled() -> Option<bool> {
    let paths = [
        r"C:\Windows\SystemApps\MicrosoftWindows.Client.CBS_cw5n1h2txyewy\TextInputHost.exe",
        r"C:\Windows\SystemApps\Microsoft.Windows.Search_cw5n1h2txyewy\TextInputHost.exe",
    ];
    for path in paths {
        if Path::new(path).exists() {
            return Some(true);
        }
        let disabled = format!("{}.disabled", path);
        if Path::new(&disabled).exists() {
            return Some(false);
        }
    }
    None
}

fn search_host_enabled() -> Option<bool> {
    let paths = [
        r"C:\Windows\SystemApps\MicrosoftWindows.Client.CBS_cw5n1h2txyewy\SearchHost.exe",
        r"C:\Windows\SystemApps\Microsoft.Windows.Search_cw5n1h2txyewy\SearchHost.exe",
    ];
    for path in paths {
        if Path::new(path).exists() {
            return Some(true);
        }
        let disabled = format!("{}.disabled", path);
        if Path::new(&disabled).exists() {
            return Some(false);
        }
    }
    None
}

fn reboot_required() -> bool {
    std::env::var_os("ProgramData")
        .map(std::path::PathBuf::from)
        .map(|path| {
            path.join("CodyRainy")
                .join("ExplorerGameMode")
                .join("reboot-required.txt")
        })
        .map(|path| path.exists())
        .unwrap_or(false)
}

fn prompt_restart_if_needed() {
    if !reboot_required() {
        return;
    }
    let text = wide(
        "A restart is required for the changes to take effect.\n\nRestart Windows now?",
    );
    let title = wide("Restart required");
    let choice = unsafe {
        MessageBoxW(
            null_mut(),
            text.as_ptr(),
            title.as_ptr(),
            MB_YESNO | MB_ICONQUESTION | MB_DEFBUTTON1,
        )
    };
    if choice != IDYES {
        return;
    }
    match std::process::Command::new("shutdown")
        .args(["/r", "/t", "0"])
        .creation_flags(0x08000000)
        .spawn()
    {
        Ok(_) => {}
        Err(error) => show_error(&format!("Could not restart Windows: {error}")),
    }
}

unsafe fn text_input_service_enabled() -> bool {
    let service_enabled = reg_get_dword(
        HKEY_LOCAL_MACHINE,
        "SYSTEM\\CurrentControlSet\\Services\\TextInputManagementService",
        "Start",
    )
    .map(|start| start != 4)
    .unwrap_or(true);
    let search_enabled = search_host_enabled().unwrap_or(true);
    match text_input_host_enabled() {
        Some(host_enabled) => service_enabled && host_enabled && search_enabled,
        None => service_enabled && search_enabled,
    }
}

unsafe fn trim_steam_processes() -> usize {
    let snapshot = CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0);
    if snapshot == INVALID_HANDLE_VALUE {
        return 0;
    }

    let mut entry: PROCESSENTRY32W = std::mem::zeroed();
    entry.dwSize = std::mem::size_of::<PROCESSENTRY32W>() as u32;
    let mut trimmed = 0;

    if Process32FirstW(snapshot, &mut entry) != 0 {
        loop {
            let length = entry
                .szExeFile
                .iter()
                .position(|character| *character == 0)
                .unwrap_or(entry.szExeFile.len());
            let name = String::from_utf16_lossy(&entry.szExeFile[..length]);
            if name.eq_ignore_ascii_case("steam.exe")
                || name.eq_ignore_ascii_case("steamwebhelper.exe")
            {
                let process = OpenProcess(
                    PROCESS_QUERY_INFORMATION | PROCESS_SET_QUOTA,
                    0,
                    entry.th32ProcessID,
                );
                if !process.is_null() {
                    if SetProcessWorkingSetSize(process, usize::MAX, usize::MAX) != 0 {
                        trimmed += 1;
                    }
                    CloseHandle(process);
                }
            }

            if Process32NextW(snapshot, &mut entry) == 0 {
                break;
            }
        }
    }

    CloseHandle(snapshot);
    trimmed
}

fn ps_quote(path: &Path) -> String {
    path.to_string_lossy().replace('\'', "''")
}

fn download_steam_mod() -> Result<(std::path::PathBuf, std::path::PathBuf), String> {
    let directory = std::env::temp_dir().join("ExplorerGameModeSteamMod");
    std::fs::create_dir_all(&directory)
        .map_err(|error| format!("Could not create the Steam mod download folder: {error}"))?;
    let dll = directory.join("umpdc.dll");
    let system = directory.join("umpdc_system.dll");
    let _ = std::fs::remove_file(&dll);
    let _ = std::fs::remove_file(&system);

    let script = format!(
        "$ErrorActionPreference = 'Stop'; [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12; Invoke-WebRequest -Uri '{}' -OutFile '{}' -UseBasicParsing -TimeoutSec 60; Invoke-WebRequest -Uri '{}' -OutFile '{}' -UseBasicParsing -TimeoutSec 60",
        STEAM_MOD_DLL_URL,
        ps_quote(&dll),
        STEAM_MOD_SYSTEM_URL,
        ps_quote(&system)
    );
    let status = std::process::Command::new("powershell.exe")
        .args([
            "-NoProfile",
            "-NonInteractive",
            "-ExecutionPolicy",
            "Bypass",
            "-WindowStyle",
            "Hidden",
            "-Command",
            &script,
        ])
        .creation_flags(0x0800_0000)
        .status()
        .map_err(|error| {
            format!("Could not start PowerShell to download the Steam mod: {error}")
        })?;
    if !status.success() {
        return Err("Could not download the Steam mod from GitHub.".to_string());
    }
    if !steam_mod_file_matches(&dll, STEAM_MOD_DLL_SIZE)
        || !steam_mod_file_matches(&system, STEAM_MOD_SYSTEM_SIZE)
    {
        return Err("The downloaded Steam mod files are incomplete.".to_string());
    }
    Ok((dll, system))
}

fn backup_steam_mod_file(directory: &Path, name: &str, expected_size: u64) {
    let path = directory.join(name);
    let Ok(metadata) = std::fs::metadata(&path) else {
        return;
    };
    if !metadata.is_file() || metadata.len() == expected_size {
        return;
    }
    let backup = directory.join(format!("{name}.explorergamemode.bak"));
    let _ = std::fs::copy(&path, &backup);
}

fn copy_steam_mod_files(directory: &Path, dll: &Path, system: &Path) -> Result<(), String> {
    backup_steam_mod_file(directory, "umpdc.dll", STEAM_MOD_DLL_SIZE);
    backup_steam_mod_file(directory, "umpdc_system.dll", STEAM_MOD_SYSTEM_SIZE);

    std::fs::copy(dll, directory.join("umpdc.dll")).map_err(|error| {
        format!(
            "Could not install umpdc.dll into {}. Close Steam and try again. ({error})",
            directory.display()
        )
    })?;
    std::fs::copy(system, directory.join("umpdc_system.dll")).map_err(|error| {
        format!(
            "Could not install umpdc_system.dll into {}. Close Steam and try again. ({error})",
            directory.display()
        )
    })?;

    if !steam_mod_expected(directory) {
        return Err("The Steam mod files could not be verified after installation.".to_string());
    }
    Ok(())
}

unsafe fn close_steam_for_mod() -> Result<bool, String> {
    let was_running = process_running("steam.exe");
    let mut any_running = was_running;
    for name in ["steam.exe", "steamwebhelper.exe", "GameOverlayUI.exe"] {
        if !process_running(name) {
            continue;
        }
        any_running = true;
        let _ = std::process::Command::new("taskkill")
            .args(["/F", "/IM", name])
            .creation_flags(0x0800_0000)
            .status();
    }
    if !any_running {
        return Ok(false);
    }

    for _ in 0..30 {
        if !process_running("steam.exe") && !process_running("steamwebhelper.exe") {
            return Ok(true);
        }
        std::thread::sleep(std::time::Duration::from_millis(500));
    }
    Err("Steam is still running. Close Steam and try again.".to_string())
}

fn start_steam(directory: &Path) {
    let _ = std::process::Command::new("explorer.exe")
        .arg(directory.join("steam.exe"))
        .creation_flags(0x0800_0000)
        .spawn();
}

fn install_steam_mod(close_steam: bool, allow_elevate: bool) -> Result<(), String> {
    let directory = unsafe { steam_install_dir() }
        .ok_or_else(|| "Could not find the Steam folder. Install Steam first.".to_string())?;
    if steam_mod_expected(&directory) {
        return Ok(());
    }
    if !close_steam
        && unsafe { process_running("steam.exe") }
        && (directory.join("umpdc.dll").exists() || directory.join("umpdc_system.dll").exists())
    {
        return Err(
            "Steam is running. Close Steam and try again so the mod files can be replaced."
                .to_string(),
        );
    }

    let was_running = if close_steam {
        unsafe { close_steam_for_mod()? }
    } else {
        false
    };
    let result = (|| {
        let (dll, system) = download_steam_mod()?;
        copy_steam_mod_files(&directory, &dll, &system)
    })();
    if was_running {
        start_steam(&directory);
    }

    if let Err(error) = result {
        if allow_elevate && unsafe { IsUserAnAdmin() } == 0 {
            steam_tweaks_log("Requesting administrator permission to install Steam RAM Tweaks.");
            match unsafe { run_elevated("--steam-tweaks-auto") } {
                Ok(()) if steam_mod_expected(&directory) => return Ok(()),
                Ok(()) => return Err(error),
                Err(elevation_error) => {
                    return Err(format!("{error}\n\n{elevation_error}"));
                }
            }
        }
        return Err(error);
    }
    Ok(())
}

fn remove_steam_mod(close_steam: bool) -> Result<(), String> {
    let directory = unsafe { steam_install_dir() }
        .ok_or_else(|| "Could not find the Steam folder. Install Steam first.".to_string())?;
    let was_running = if close_steam {
        unsafe { close_steam_for_mod()? }
    } else {
        false
    };

    let mut errors = Vec::new();
    for name in ["umpdc.dll", "umpdc_system.dll"] {
        let path = directory.join(name);
        if path.is_file() {
            if let Err(error) = std::fs::remove_file(&path) {
                errors.push(format!("{name}: {error}"));
            }
        }
    }
    if was_running {
        start_steam(&directory);
    }

    if errors.is_empty() {
        Ok(())
    } else {
        Err(format!(
            "Could not remove the Steam mod files. Close Steam and try again.\n\n{}",
            errors.join("\n")
        ))
    }
}

fn set_steam_tweaks(enable: bool, close_steam: bool) -> Result<(), String> {
    if enable {
        install_steam_mod(close_steam, false)
    } else {
        remove_steam_mod(close_steam)
    }
}

fn steam_tweaks_message(enable: bool) -> &'static str {
    if enable {
        "Steam RAM Tweaks are on.\n\nThe Steam WebHelper mod is installed and Steam + Steam WebHelper working sets are trimmed every 10 seconds while Steam is running. Steam was restarted if it was running.\n\nTurn this off if you notice stutter."
    } else {
        "Steam RAM Tweaks are off.\n\nThe Steam WebHelper mod was removed and automatic RAM trimming stopped. Steam was restarted if it was running."
    }
}

unsafe fn run_xbox_helper_action(enable: bool) {
    if !set_close_xbox_helper_enabled(enable) {
        show_error("Could not save the Xbox background helper setting.");
        return;
    }
    if enable {
        show_info(
            "Xbox Background Helper",
            "On. XboxPcAppFT.exe will be closed about 20 seconds after the Xbox app and its tray icon exit. The tray icon is left alone.",
        );
    } else {
        show_info(
            "Xbox Background Helper",
            "Off. Windows may keep XboxPcAppFT.exe running after the Xbox app exits.",
        );
    }
}

fn text_input_message(enable: bool) -> &'static str {
    if enable {
        "The Text Input Management Service is enabled, and TextInputHost.exe and SearchHost.exe were restored.\n\nIME, touch keyboard, handwriting, expressive input, and taskbar search are available again.\n\nIf a restart is required, you will be asked to restart now."
    } else {
        "The Text Input Management Service is disabled, and TextInputHost.exe and SearchHost.exe were renamed to .disabled.\n\nThis saves RAM, but the taskbar search box, IMEs, the touch keyboard, handwriting, expressive input, and some text input features may not work until you turn them back on from this menu. Start-menu search still works.\n\nIf a restart is required, you will be asked to restart now."
    }
}

unsafe fn run_text_input_action(enable: bool) {
    if !enable {
        let text = wide(
            "Disable the Text Input Management Service and taskbar search UI?\n\nThis saves RAM, but it breaks the taskbar search box, IMEs, the touch keyboard, handwriting, emoji input, and some text input features. It renames TextInputHost.exe and SearchHost.exe to .disabled. Start-menu search still works.\n\nYou can restore them from this menu at any time.\n\nDisable them?",
        );
        let title = wide("Text Input + Search UI");
        if MessageBoxW(
            null_mut(),
            text.as_ptr(),
            title.as_ptr(),
            MB_YESNO | MB_ICONWARNING | MB_DEFBUTTON2,
        ) != IDYES
        {
            return;
        }
    }

    let mode = if enable { "TextInputOn" } else { "TextInputOff" };
    if IsUserAnAdmin() != 0 {
        match run_extended_profile(mode) {
            Ok(()) => {
                show_info("Text Input + Search UI", text_input_message(enable));
                prompt_restart_if_needed();
            }
            Err(error) => show_error(&error),
        }
        return;
    }

    let argument = if enable {
        "--text-input-on"
    } else {
        "--text-input-off"
    };
    match run_elevated(argument) {
        Ok(()) => {}
        Err(error) => show_error(&error),
    }
}

fn text_input_helper(enable: bool) -> i32 {
    let mode = if enable { "TextInputOn" } else { "TextInputOff" };
    match unsafe { run_extended_profile(mode) } {
        Ok(()) => {
            show_info("Text Input + Search UI", text_input_message(enable));
            prompt_restart_if_needed();
            0
        }
        Err(error) => {
            show_error(&error);
            1
        }
    }
}

fn background_ram_message(enable: bool) -> String {
    if enable {
        "Background RAM Tweaks are ON.\n\nEstimated RAM savings: typically 65–120 MB (actual varies by PC).\n\nEach service's original startup type was saved. Missing and already-disabled services were skipped; standalone idle Manual services were left alone.\n\nIf search, notifications, clipboard history, media controls, diagnostics, link tracking, or backup stop working, click Background RAM Tweaks again to turn it OFF. That restores the exact saved startup types and starts the services that were running before.\n\nA restart may be required.".to_string()
    } else {
        "Background RAM Tweaks are OFF.\n\nRestored the saved startup types and started the services that were running before. Search, notifications, clipboard history, media controls, diagnostics, link tracking, and backup should work again.\n\nServices that were already disabled or missing before the tweak were left unchanged. A restart may be required.".to_string()
    }
}

unsafe fn run_background_ram_action(enable: bool) {
    if enable {
        let text = wide(
            "Disable optional background services to save RAM?\n\nThis will disable these optional services when they are present and active:\n• Windows Search — search indexing, Start menu search, File Explorer search, StartAllBack search\n• Connected Devices — Phone Link, nearby sharing\n• Push Notifications — toast and app notifications\n• Clipboard History — Win+V history and sync; normal copy/paste still works\n• Now Playing — media controls in Quick Settings\n• Diagnostics & Telemetry — troubleshooters, feedback, error reports, compatibility prompts, and diagnostic host services\n• Link Tracking — tracking links between files and shortcuts\n• Windows Backup — scheduled backups\n\nEstimated RAM savings: typically 65–120 MB. Actual savings vary by PC.\n\nEach service's current startup type is saved first. Missing and already-disabled services are skipped; standalone idle Manual services are left alone. If anything breaks, click Background RAM Tweaks again to turn it OFF. That restores the exact saved startup types and starts the services that were running before. Xbox, Bluetooth, Dolby, printing, Defender, firewall, Security Center, and Windows Update are not touched.\n\nA restart may be required. Continue?",
        );
        let title = wide("Background RAM Tweaks");
        if MessageBoxW(
            null_mut(),
            text.as_ptr(),
            title.as_ptr(),
            MB_YESNO | MB_ICONWARNING | MB_DEFBUTTON2,
        ) != IDYES
        {
            return;
        }
    }

    let mode = if enable {
        "BackgroundRamOn"
    } else {
        "BackgroundRamOff"
    };
    if IsUserAnAdmin() != 0 {
        match run_extended_profile(mode) {
            Ok(()) => {
                show_info("Background RAM Tweaks", &background_ram_message(enable));
                prompt_restart_if_needed();
            }
            Err(error) => show_error(&error),
        }
        return;
    }

    let argument = if enable {
        "--background-ram-on"
    } else {
        "--background-ram-off"
    };
    match run_elevated(argument) {
        Ok(()) => {}
        Err(error) => show_error(&error),
    }
}

fn background_ram_helper(enable: bool) -> i32 {
    let mode = if enable {
        "BackgroundRamOn"
    } else {
        "BackgroundRamOff"
    };
    match unsafe { run_extended_profile(mode) } {
        Ok(()) => {
            show_info("Background RAM Tweaks", &background_ram_message(enable));
            prompt_restart_if_needed();
            0
        }
        Err(error) => {
            show_error(&error);
            1
        }
    }
}

fn gpu_panel_message(enable: bool, target: &GpuPanelTarget) -> String {
    if enable {
        format!(
            "{} is ON.\n\nThe service startup type was restored or set to Automatic, and the service was started. {} and its settings should work again.\n\nA restart may be required.",
            target.label, target.label
        )
    } else {
        format!(
            "{} is OFF.\n\nEstimated RAM savings: up to ~{} MB (actual varies by PC). Games still render with the installed driver.\n\nIf you need {} back, turn it ON from this menu. That restores the saved startup type and starts the service again (or enables it if it was already disabled or no saved state exists).",
            target.label, target.typical_mb, target.label
        )
    }
}

unsafe fn run_gpu_panel_action(enable: bool, target: &GpuPanelTarget) {
    if !enable {
        let text = wide(&format!(
            "Disable the {} service?\n\nThis disables the {} service from {} ({}). It stops {}.\n\nGames still render with the installed driver.\n\nEstimated RAM savings: up to ~{} MB. The progress window reports the estimate.\n\nTurn it back ON from this menu to restore the service and {}. Continue?",
            target.label, target.label, target.vendor, target.service, target.breaks, target.typical_mb, target.label
        ));
        let title = wide(target.label);
        if MessageBoxW(
            null_mut(),
            text.as_ptr(),
            title.as_ptr(),
            MB_YESNO | MB_ICONWARNING | MB_DEFBUTTON2,
        ) != IDYES
        {
            return;
        }
    }

    let mode = if enable { "GpuPanelOn" } else { "GpuPanelOff" };
    if IsUserAnAdmin() != 0 {
        match run_extended_profile(mode) {
            Ok(()) => {
                show_info(target.label, &gpu_panel_message(enable, target));
                prompt_restart_if_needed();
            }
            Err(error) => show_error(&error),
        }
        return;
    }

    let argument = if enable {
        "--gpu-panel-on"
    } else {
        "--gpu-panel-off"
    };
    match run_elevated(argument) {
        Ok(()) => {}
        Err(error) => show_error(&error),
    }
}

fn gpu_panel_helper(enable: bool) -> i32 {
    let Some(target) = gpu_panel_target() else {
        show_error("No supported GPU control panel service was found.");
        return 1;
    };
    let mode = if enable { "GpuPanelOn" } else { "GpuPanelOff" };
    match unsafe { run_extended_profile(mode) } {
        Ok(()) => {
            show_info(target.label, &gpu_panel_message(enable, &target));
            prompt_restart_if_needed();
            0
        }
        Err(error) => {
            show_error(&error);
            1
        }
    }
}

fn defender_core_message(enable: bool) -> String {
    if enable {
        "Microsoft Defender Core Service is ON.\n\nThe Windows Defender folder was restored from the backup, MDCoreSvc was set back to its saved startup type, and the service was started.\n\nWindows Security, Defender status, scans, updates, and servicing operations that use the Defender folder should work again.\n\nA restart may be required.".to_string()
    } else if Path::new(DEFENDER_CORE_FOLDER).exists() {
        format!(
            "Microsoft Defender Core Service is OFF.\n\nMDCoreSvc is disabled. The Windows Defender folder is backed up to:\n{DEFENDER_CORE_BACKUP}\n\nThe folder removal is scheduled for the next restart. MpDefenderCoreService.exe is a protected process, so it may keep using about 20–25 MB until you restart.\n\nAfter the restart, Windows Security, Defender scans and updates, and some Windows repair or servicing operations that expect the Defender folder may fail. This is not a supported Microsoft configuration.\n\nTurn it ON from this menu to cancel the removal, restore the folder from the backup, and start the service again."
        )
    } else {
        "Microsoft Defender Core Service is OFF.\n\nThe Windows Defender folder is gone and MDCoreSvc is disabled. The backup remains in ProgramData so you can turn it ON again.\n\nWindows Security, Defender scans and updates, and some Windows repair or servicing operations that expect the Defender folder may fail. This is not a supported Microsoft configuration.\n\nTurn it ON from this menu to restore the folder from the backup and start the service again.".to_string()
    }
}

unsafe fn run_defender_core_action(enable: bool) {
    if !enable {
        let text = wide(
            "Disable Microsoft Defender Core Service and remove its Windows Defender folder?\n\nThis sets MDCoreSvc to Disabled, backs up C:\\Program Files\\Windows Defender, and schedules the folder for deletion at the next restart.\n\nMpDefenderCoreService.exe is a protected process. It may keep using about 20–25 MB until you restart, and the folder may not disappear immediately.\n\nWhat can break: Windows Security and Defender status, scans, updates, and some Windows repair or servicing operations that expect the Defender folder. This is not a supported Microsoft configuration. Windows Update, firewall, and Security Center services are not changed by this toggle.\n\nTurn it ON from this menu to cancel the removal, restore the folder from the backup, and start the service again. Continue?",
        );
        let title = wide("Microsoft Defender Core Service");
        if MessageBoxW(
            null_mut(),
            text.as_ptr(),
            title.as_ptr(),
            MB_YESNO | MB_ICONWARNING | MB_DEFBUTTON2,
        ) != IDYES
        {
            return;
        }
    }

    let mode = if enable {
        "DefenderCoreOn"
    } else {
        "DefenderCoreOff"
    };
    if IsUserAnAdmin() != 0 {
        match run_extended_profile(mode) {
            Ok(()) => {
                show_info(
                    "Microsoft Defender Core Service",
                    &defender_core_message(enable),
                );
                prompt_restart_if_needed();
            }
            Err(error) => show_error(&error),
        }
        return;
    }

    let argument = if enable {
        "--defender-core-on"
    } else {
        "--defender-core-off"
    };
    match run_elevated(argument) {
        Ok(()) => {}
        Err(error) => show_error(&error),
    }
}

fn defender_core_helper(enable: bool) -> i32 {
    let mode = if enable {
        "DefenderCoreOn"
    } else {
        "DefenderCoreOff"
    };
    match unsafe { run_extended_profile(mode) } {
        Ok(()) => {
            show_info(
                "Microsoft Defender Core Service",
                &defender_core_message(enable),
            );
            prompt_restart_if_needed();
            0
        }
        Err(error) => {
            show_error(&error);
            1
        }
    }
}

unsafe fn run_steam_tweaks_action(enable: bool) {
    if IsUserAnAdmin() != 0 {
        if enable {
            if !set_steam_tweaks_enabled(true) {
                show_error("Could not save the Steam RAM Tweaks setting.");
                return;
            }
            match set_steam_tweaks(true, true) {
                Ok(()) => {
                    STEAM_TRIM_ENABLED.store(true, Ordering::SeqCst);
                    trim_steam_processes();
                    show_info("Steam RAM Tweaks", steam_tweaks_message(true));
                }
                Err(error) => {
                    STEAM_TRIM_ENABLED.store(false, Ordering::SeqCst);
                    show_error(&error);
                }
            }
        } else {
            if !set_steam_tweaks_enabled(false) {
                show_error("Could not save the Steam RAM Tweaks setting.");
                return;
            }
            match set_steam_tweaks(false, true) {
                Ok(()) => {
                    STEAM_TRIM_ENABLED.store(false, Ordering::SeqCst);
                    show_info("Steam RAM Tweaks", steam_tweaks_message(false));
                }
                Err(error) => {
                    let _ = set_steam_tweaks_enabled(true);
                    let active = steam_tweaks_active();
                    STEAM_TRIM_ENABLED.store(active, Ordering::SeqCst);
                    show_error(&error);
                }
            }
        }
        return;
    }

    let argument = if enable {
        "--steam-tweaks-on"
    } else {
        "--steam-tweaks-off"
    };
    match run_elevated(argument) {
        Ok(()) => {
            let active = steam_tweaks_active();
            STEAM_TRIM_ENABLED.store(active, Ordering::SeqCst);
        }
        Err(error) => {
            let active = steam_tweaks_active();
            STEAM_TRIM_ENABLED.store(active, Ordering::SeqCst);
            show_error(&error);
        }
    }
}

fn steam_tweaks_helper(enable: bool) -> i32 {
    if enable {
        if !unsafe { set_steam_tweaks_enabled(true) } {
            show_error("Could not save the Steam RAM Tweaks setting.");
            return 1;
        }
        match set_steam_tweaks(true, true) {
            Ok(()) => {
                unsafe {
                    STEAM_TRIM_ENABLED.store(true, Ordering::SeqCst);
                    trim_steam_processes();
                }
                show_info("Steam RAM Tweaks", steam_tweaks_message(true));
                0
            }
            Err(error) => {
                STEAM_TRIM_ENABLED.store(false, Ordering::SeqCst);
                show_error(&error);
                1
            }
        }
    } else {
        if !unsafe { set_steam_tweaks_enabled(false) } {
            show_error("Could not save the Steam RAM Tweaks setting.");
            return 1;
        }
        match set_steam_tweaks(false, true) {
            Ok(()) => {
                STEAM_TRIM_ENABLED.store(false, Ordering::SeqCst);
                show_info("Steam RAM Tweaks", steam_tweaks_message(false));
                0
            }
            Err(error) => {
                let _ = unsafe { set_steam_tweaks_enabled(true) };
                let active = unsafe { steam_tweaks_active() };
                STEAM_TRIM_ENABLED.store(active, Ordering::SeqCst);
                show_error(&error);
                1
            }
        }
    }
}

fn steam_tweaks_auto_helper() -> i32 {
    if !unsafe { steam_tweaks_enabled() } {
        return 0;
    }
    match install_steam_mod(false, false) {
        Ok(()) => {
            steam_tweaks_log("Steam RAM Tweaks installed automatically.");
            0
        }
        Err(error) => {
            steam_tweaks_log(&format!(
                "Automatic Steam RAM Tweaks install failed: {error}"
            ));
            1
        }
    }
}

unsafe fn auto_install_steam_mod() {
    if !steam_tweaks_enabled() {
        STEAM_TRIM_ENABLED.store(false, Ordering::SeqCst);
        return;
    }
    let Some(directory) = steam_install_dir() else {
        STEAM_TRIM_ENABLED.store(false, Ordering::SeqCst);
        return;
    };
    if steam_mod_expected(&directory) {
        STEAM_TRIM_ENABLED.store(true, Ordering::SeqCst);
        let trimmed = trim_steam_processes();
        if trimmed > 0 {
            steam_tweaks_log(&format!("Trimmed {trimmed} Steam processes."));
        }
        return;
    }

    steam_tweaks_log("Steam RAM Tweaks files are missing; installing from GitHub.");
    match install_steam_mod(false, true) {
        Ok(()) => {
            STEAM_TRIM_ENABLED.store(true, Ordering::SeqCst);
            let trimmed = trim_steam_processes();
            steam_tweaks_log(&format!("Steam RAM Tweaks installed; trimmed {trimmed} processes."));
            if process_running("steam.exe") {
                steam_tweaks_log("Steam is running; restart Steam to activate the WebHelper mod.");
            }
        }
        Err(error) => {
            STEAM_TRIM_ENABLED.store(false, Ordering::SeqCst);
            steam_tweaks_log(&format!("Automatic install failed: {error}"));
        }
    }
}

unsafe fn close_epic_launcher() {
    let targets = [
        "EpicGamesLauncher.exe",
        "EpicOnlineServicesUserHelper.exe",
        "FortniteBootstrapper.exe",
    ];
    let mut closed = 0;
    let mut failed = Vec::new();
    for name in targets {
        if !process_running(name) {
            continue;
        }
        let success = std::process::Command::new("taskkill")
            .args(["/F", "/IM", name])
            .creation_flags(0x0800_0000)
            .status()
            .map(|status| status.success())
            .unwrap_or(false);
        if success {
            closed += 1;
        } else {
            failed.push(name);
        }
    }
    if !failed.is_empty() {
        show_error(&format!(
            "Could not close: {}\n\nTry running Explorer Game Mode as administrator.",
            failed.join(", ")
        ));
    } else if closed == 0 {
        show_info("Epic Games Launcher", "Epic Games Launcher is not running.");
    } else {
        show_info(
            "Epic Games Launcher",
            "Epic Games Launcher was closed. The game itself is not affected.",
        );
    }
}

unsafe fn show_about() {
    let text = format!(
        "{}\n{}\n\nCreated by CodyRainy\n{}\n\nCtrl+Alt+G  Toggle game mode\nCtrl+Alt+E  Restore Explorer\n\nRight-click the tray icon for the Lower Latency and Extra RAM Tweaks menu.\nHover over a menu item for a short description.",
        APP_NAME, APP_TAGLINE, GITHUB_URL
    );
    let text_w = wide(&text);
    let title_w = wide(&format!("About {}", APP_NAME));
    MessageBoxW(
        null_mut(),
        text_w.as_ptr(),
        title_w.as_ptr(),
        MB_OK | MB_ICONINFORMATION,
    );
}

unsafe fn open_github() {
    let operation = wide("open");
    let url = wide(GITHUB_URL);
    ShellExecuteW(
        null_mut(),
        operation.as_ptr(),
        url.as_ptr(),
        null(),
        null(),
        SW_SHOWNORMAL,
    );
}

unsafe extern "system" fn hint_window_proc(
    window: HWND,
    message: u32,
    w_param: WPARAM,
    l_param: LPARAM,
) -> LRESULT {
    match message {
        WM_NCHITTEST => HTTRANSPARENT as LRESULT,
        WM_MOUSEACTIVATE => MA_NOACTIVATE as LRESULT,
        WM_ERASEBKGND => 1,
        _ => DefWindowProcW(window, message, w_param, l_param),
    }
}

unsafe fn hide_menu_hint() {
    let hint = HINT_WINDOW.load(Ordering::SeqCst);
    if !hint.is_null() {
        ShowWindow(hint, SW_HIDE);
    }
}

unsafe fn menu_item_position(menu: HMENU, item: u32) -> Option<u32> {
    let count = GetMenuItemCount(menu);
    if count <= 0 {
        return None;
    }
    for position in 0..count as u32 {
        if GetMenuItemID(menu, position as i32) == item {
            return Some(position);
        }
    }
    None
}

unsafe fn show_menu_hint(title: &str, message: &str, menu: HMENU, item: u32) {
    let mut hint = HINT_WINDOW.load(Ordering::SeqCst);
    if hint.is_null() {
        let class_name = wide(HINT_CLASS_NAME);
        let instance = GetModuleHandleW(null());
        hint = CreateWindowExW(
            WS_EX_TOPMOST | WS_EX_TOOLWINDOW | WS_EX_NOACTIVATE | WS_EX_TRANSPARENT,
            class_name.as_ptr(),
            null(),
            WS_POPUP | WS_BORDER,
            0,
            0,
            HINT_WIDTH,
            80,
            null_mut(),
            null_mut(),
            instance,
            null(),
        );
        if hint.is_null() {
            return;
        }
        HINT_WINDOW.store(hint, Ordering::SeqCst);

        let static_name = wide("STATIC");
        let text = CreateWindowExW(
            0,
            static_name.as_ptr(),
            null(),
            WS_CHILD | WS_VISIBLE | SS_NOPREFIX,
            HINT_PADDING,
            HINT_PADDING,
            HINT_WIDTH - HINT_PADDING * 2,
            60,
            hint,
            HINT_STATIC_ID as HMENU,
            instance,
            null(),
        );
        if text.is_null() {
            DestroyWindow(hint);
            HINT_WINDOW.store(null_mut(), Ordering::SeqCst);
            return;
        }
        HINT_TEXT_HANDLE.store(text, Ordering::SeqCst);
        SendMessageW(
            text,
            WM_SETFONT,
            GetStockObject(DEFAULT_GUI_FONT) as WPARAM,
            1,
        );
    }

    let text = HINT_TEXT_HANDLE.load(Ordering::SeqCst);
    if text.is_null() {
        return;
    }

    let full = format!("{title}\n{message}");
    let full_w = wide(&full);
    SetWindowTextW(text, full_w.as_ptr());

    let hdc = GetDC(hint);
    let old_font = SelectObject(hdc, GetStockObject(DEFAULT_GUI_FONT));
    let mut measure: RECT = std::mem::zeroed();
    measure.right = HINT_WIDTH - HINT_PADDING * 2;
    DrawTextW(
        hdc,
        full_w.as_ptr(),
        -1,
        &mut measure,
        DT_CALCRECT | DT_WORDBREAK | DT_NOPREFIX,
    );
    SelectObject(hdc, old_font);
    ReleaseDC(hint, hdc);

    let height = (measure.bottom + HINT_PADDING * 2).clamp(60, 220);
    let mut x = 8;
    let mut y = 8;
    let mut positioned = false;

    if !menu.is_null() {
        if let Some(position) = menu_item_position(menu, item) {
            let owner = WINDOW_HANDLE.load(Ordering::SeqCst);
            let mut item_rect: RECT = std::mem::zeroed();
            if !owner.is_null()
                && GetMenuItemRect(owner, menu, position, &mut item_rect) != 0
            {
                x = item_rect.right + 6;
                y = item_rect.top;
                if x + HINT_WIDTH > GetSystemMetrics(SM_CXSCREEN) {
                    x = item_rect.left - HINT_WIDTH - 6;
                }
                if x < 0 {
                    x = 8;
                }
                if y + height > GetSystemMetrics(SM_CYSCREEN) {
                    y = GetSystemMetrics(SM_CYSCREEN) - height - 8;
                }
                if y < 0 {
                    y = 8;
                }
                positioned = true;
            }
        }
    }

    if !positioned {
        let mut point: POINT = std::mem::zeroed();
        GetCursorPos(&mut point);
        x = point.x + 16;
        y = point.y + 16;
        if x + HINT_WIDTH > GetSystemMetrics(SM_CXSCREEN) {
            x = point.x - HINT_WIDTH - 16;
        }
        if y + height > GetSystemMetrics(SM_CYSCREEN) {
            y = point.y - height - 16;
        }
        if x < 0 {
            x = 8;
        }
        if y < 0 {
            y = 8;
        }
    }

    SetWindowPos(
        hint,
        HWND_TOPMOST,
        x,
        y,
        HINT_WIDTH,
        height,
        SWP_NOACTIVATE | SWP_SHOWWINDOW,
    );
    SetWindowPos(
        text,
        null_mut(),
        HINT_PADDING,
        HINT_PADDING,
        HINT_WIDTH - HINT_PADDING * 2,
        height - HINT_PADDING * 2,
        SWP_NOZORDER | SWP_NOACTIVATE,
    );
    InvalidateRect(hint, null(), 1);
    UpdateWindow(hint);
}

fn menu_hint(item: u32) -> Option<(&'static str, &'static str)> {
    match item {
        MENU_TOGGLE => Some((
            "Game mode",
            "Stops Windows Explorer to free memory and reduce shell overhead while gaming. Press Ctrl+Alt+G again, or Ctrl+Alt+E, to restore it.",
        )),
        MENU_RESTORE => Some((
            "Restore Explorer",
            "Starts Windows Explorer again and leaves game mode immediately.",
        )),
        MENU_LATENCY_ENABLE => Some((
            "0.5 ms timer",
            "Requests Windows' finest 0.5 ms timer resolution for this session. It can improve latency but increases timer interrupts, power use, and heat.",
        )),
        MENU_LATENCY_DISABLE => Some((
            "0.5 ms timer",
            "Releases Explorer Game Mode's 0.5 ms timer request.",
        )),
        MENU_TIMER_STARTUP => Some((
            "Timer at startup",
            "Adds or removes SetTimerResolution.exe from Windows startup. When ON, the 0.504 ms timer starts every time you sign in.",
        )),
        MENU_STEAM_TWEAKS => Some((
            "Steam RAM Tweaks",
            "Installs the Steam WebHelper mod and trims Steam + Steam WebHelper working sets every 10 seconds while Steam is running. Turn it off if you notice stutter.",
        )),
        MENU_SECURITY_TWEAKS => Some((
            "Windows Security/RAMTweaks",
            "Disables Windows Defender features, SmartScreen, Windows Firewall, telemetry, Exploit Guard, and Windows Security Center to reduce background use. This lowers system protection and requires a restart. Tamper Protection must already be OFF in Windows Security; it is never bypassed. Your previous values are backed up, and OFF restores them.",
        )),
        MENU_XBOX_HELPER => Some((
            "Close Xbox Background Helper",
            "Closes XboxPcAppFT.exe about 20 seconds after the Xbox app and its tray icon have fully exited. The Xbox tray icon is left alone.",
        )),
        MENU_TEXT_INPUT => Some((
            "Text Input + Search UI",
            "Disables the Text Input Management Service and renames TextInputHost.exe and SearchHost.exe to .disabled to save RAM. This breaks the taskbar search box, IMEs, the touch keyboard, handwriting, emoji input, and some text input features. Turn it back on here to restore them; Repair Windows Search also restores them.",
        )),
        MENU_BACKGROUND_RAM => Some((
            "Background RAM Tweaks",
            "Disables optional background services to save RAM: Windows Search, Connected Devices, Push Notifications, Clipboard History, Now Playing, Diagnostics, Link Tracking, and Windows Backup. Estimated savings: typically 65–120 MB. This breaks search indexing, notifications, Win+V history, media controls, troubleshooters, compatibility prompts, link tracking, and backups. It saves each service's original startup type first, so turning it OFF restores exactly what was there and starts the services that were running before. Xbox, Bluetooth, Dolby, printing, Defender, firewall, Security Center, and Windows Update are not touched.",
        )),
        MENU_GPU_PANEL => Some((
            "GPU Control Panel Service",
            "Turns off the detected GPU vendor's control-panel service: NVIDIA Display Container LS (NVDisplay.Container.exe) or NVIDIA Container (nvcontainer.exe), AMD External Events Utility, or Intel Graphics Command Center. This stops the control panel, overlay, and some display/color features, but games still render. Estimated savings: up to ~120 MB on NVIDIA, ~20 MB on AMD/Intel. Turning it back ON restores the saved startup type and starts the service again (or enables it if it was already disabled or no saved state exists).",
        )),
        MENU_DEFENDER_CORE => Some((
            "Microsoft Defender Core Service",
            "Disables MDCoreSvc and removes C:\\Program Files\\Windows Defender at the next restart to free about 20–25 MB. Keeps a backup; turn it ON to cancel removal, restore the folder, and start the service. Windows Security, Defender scans/updates, and some repair/servicing operations may fail while OFF.",
        )),
        MENU_REPAIR_SEARCH => Some((
            "Repair Windows Search",
            "Restores the Search UI if its executable was disabled, enables and starts the Windows Search service, resets a damaged search index, restarts the Search processes, and reloads the taskbar. The index rebuilds in the background.",
        )),
        MENU_LATENCY_APPLY => Some((
            "Apply LowLatency/RAMTweaks",
            "Applies the reversible low-latency profile and asks whether to remove Edge WebView2, disable the Text Input Service plus taskbar search UI, disable optional background services, and apply the safe consumer/telemetry debloat. The progress window shows cumulative estimated RAM savings. Each choice lists what it breaks and can be restored from this menu. Then it installs StartAllBack, a faster, cleaner taskbar with the classic Windows look. A successful install restarts Explorer.",
        )),
        MENU_LATENCY_RESTORE => Some((
            "Restore previous settings",
            "Restores every saved registry, scheduled task, service, process, device, power-plan, Edge WebView2, text-input, Background RAM, and safe debloat change. The GPU Control Panel Service toggle is separate.",
        )),
        MENU_REPAIR_XBOX => Some((
            "Repair Xbox/Minecraft Sign-In",
            "Fixes Xbox and Minecraft sign-in by re-enabling the required Microsoft Account/Xbox services, restoring or reinstalling Edge WebView2, and re-registering the Xbox/Gaming Services packages.",
        )),
        MENU_POWER_ON => Some((
            "CodyRainy LowLatency Power Plan",
            "Imports and activates the CodyRainy LowLatency Power Plan.",
        )),
        MENU_POWER_OFF => Some((
            "CodyRainy LowLatency Power Plan",
            "Restores the power plan that was active before the CodyRainy plan was turned on.",
        )),
        MENU_CLOSE_EPIC => Some((
            "Epic Games Launcher RAM Tweak",
            "Closes Epic Games Launcher and its helper processes to free RAM. The game itself is not closed.",
        )),
        MENU_ABOUT => Some((
            "About Explorer Game Mode",
            "Shows the version, credits, and keyboard shortcuts.",
        )),
        MENU_GITHUB => Some((
            "GitHub: CodyRainy",
            "Opens the CodyRainy GitHub page in your browser.",
        )),
        MENU_EXIT => Some((
            "Exit",
            "Exits Explorer Game Mode and restores Explorer if game mode is active.",
        )),
        _ => None,
    }
}

unsafe fn show_tray_menu(window: HWND) {
    let menu = CreatePopupMenu();
    if menu.is_null() {
        return;
    }
    let submenu = CreatePopupMenu();
    if submenu.is_null() {
        DestroyMenu(menu);
        return;
    }

    let title = wide("Explorer Game Mode");
    let status = wide(if GAME_MODE.load(Ordering::SeqCst) {
        "Explorer Game Mode: ON"
    } else {
        "Explorer Game Mode: OFF"
    });
    let toggle = wide("Toggle game mode (Ctrl+Alt+G)");
    let restore = wide("Restore Explorer (Ctrl+Alt+E)");
    let latency = wide("Lower Latency and Extra RAM Tweaks");
    let timer_on = wide(if TIMER_ENABLED.load(Ordering::SeqCst) {
        "0.5 ms timer: ON"
    } else {
        "Enable 0.5 ms timer"
    });
    let timer_off = wide("Disable 0.5 ms timer");
    let startup_on = timer_startup_enabled();
    let timer_startup = wide(if startup_on {
        "Timer at startup: ON"
    } else {
        "Timer at startup: OFF"
    });
    let steam_active = steam_tweaks_active();
    let steam_tweaks = wide(if steam_active {
        "Steam RAM Tweaks: ON"
    } else {
        "Steam RAM Tweaks: OFF"
    });
    let security_on = windows_security_tweaks_enabled();
    let security_tweaks = wide(if security_on {
        "Windows Security/RAMTweaks: ON"
    } else {
        "Windows Security/RAMTweaks: OFF"
    });
    let xbox_helper_on = close_xbox_helper_enabled();
    let xbox_helper = wide(if xbox_helper_on {
        "Close Xbox Background Helper: ON"
    } else {
        "Close Xbox Background Helper: OFF"
    });
    let text_input_on = text_input_service_enabled();
    let text_input = wide(if text_input_on {
        "Text Input + Search UI: ON"
    } else {
        "Text Input + Search UI: OFF"
    });
    let background_ram_on = background_ram_applied();
    let background_ram = wide(if background_ram_on {
        "Background RAM Tweaks: ON"
    } else {
        "Background RAM Tweaks: OFF"
    });
    let gpu_target = gpu_panel_target();
    let gpu_panel_on = gpu_target
        .as_ref()
        .map(|target| !gpu_panel_disabled(target))
        .unwrap_or(false);
    let gpu_panel = gpu_target.as_ref().map(|target| {
        let text = if gpu_panel_on {
            format!("{}: ON", target.label)
        } else {
            format!("{}: OFF", target.label)
        };
        wide(&text)
    });
    let defender_core_off = defender_core_disabled();
    let defender_core = if defender_core_present() {
        let text = if defender_core_off {
            if defender_core_pending_reboot() {
                "Defender Core Service: OFF (restart to finish)"
            } else {
                "Defender Core Service: OFF"
            }
        } else {
            "Defender Core Service: ON"
        };
        Some(wide(text))
    } else {
        None
    };
    let apply = wide("Apply LowLatency/RAMTweaks (admin)...");
    let close_epic = wide("Close Epic Game Launcher RAM Tweak");
    let restore_latency = wide("Restore previous settings (admin)...");
    let repair_xbox = wide("Repair Xbox/Minecraft Sign-In (admin)...");
    let repair_search = wide("Repair Windows Search (admin)...");
    let power_label = wide("CodyRainy LowLatency Power Plan");
    let power_on = wide("Turn on");
    let power_off = wide("Turn off (restore previous)");
    let current_timer = query_timer_ms();
    let timer_status_text = if current_timer > 0.0 {
        format!("System timer: {:.3} ms", current_timer)
    } else {
        "System timer: unavailable".to_string()
    };
    let timer_status = wide(&timer_status_text);
    let profile_status = wide(if profile_applied() {
        "LowLatency/RAMTweaks: applied"
    } else {
        "LowLatency/RAMTweaks: not applied"
    });
    let about = wide("About Explorer Game Mode");
    let github = wide("GitHub: CodyRainy");
    let exit = wide("Exit and restore Explorer");

    AppendMenuW(menu, MF_STRING, 0, title.as_ptr());
    AppendMenuW(
        menu,
        MF_STRING | MF_DISABLED | MF_GRAYED,
        0,
        status.as_ptr(),
    );
    AppendMenuW(menu, MF_SEPARATOR, 0, null());
    AppendMenuW(menu, MF_STRING, MENU_TOGGLE as usize, toggle.as_ptr());
    AppendMenuW(menu, MF_STRING, MENU_RESTORE as usize, restore.as_ptr());
    AppendMenuW(menu, MF_SEPARATOR, 0, null());

    let checked = if TIMER_ENABLED.load(Ordering::SeqCst) {
        MF_CHECKED
    } else {
        0
    };
    AppendMenuW(
        submenu,
        MF_STRING | checked,
        MENU_LATENCY_ENABLE as usize,
        timer_on.as_ptr(),
    );
    AppendMenuW(
        submenu,
        MF_STRING,
        MENU_LATENCY_DISABLE as usize,
        timer_off.as_ptr(),
    );
    AppendMenuW(
        submenu,
        MF_STRING | if startup_on { MF_CHECKED } else { 0 },
        MENU_TIMER_STARTUP as usize,
        timer_startup.as_ptr(),
    );
    AppendMenuW(
        submenu,
        MF_STRING | if steam_active { MF_CHECKED } else { 0 },
        MENU_STEAM_TWEAKS as usize,
        steam_tweaks.as_ptr(),
    );
    AppendMenuW(
        submenu,
        MF_STRING | if security_on { MF_CHECKED } else { 0 },
        MENU_SECURITY_TWEAKS as usize,
        security_tweaks.as_ptr(),
    );
    AppendMenuW(
        submenu,
        MF_STRING | if xbox_helper_on { MF_CHECKED } else { 0 },
        MENU_XBOX_HELPER as usize,
        xbox_helper.as_ptr(),
    );
    AppendMenuW(
        submenu,
        MF_STRING | if text_input_on { MF_CHECKED } else { 0 },
        MENU_TEXT_INPUT as usize,
        text_input.as_ptr(),
    );
    AppendMenuW(
        submenu,
        MF_STRING | if background_ram_on { MF_CHECKED } else { 0 },
        MENU_BACKGROUND_RAM as usize,
        background_ram.as_ptr(),
    );
    if let Some(gpu_panel) = &gpu_panel {
        AppendMenuW(
            submenu,
            MF_STRING | if gpu_panel_on { MF_CHECKED } else { 0 },
            MENU_GPU_PANEL as usize,
            gpu_panel.as_ptr(),
        );
    }
    if let Some(defender_core) = &defender_core {
        AppendMenuW(
            submenu,
            MF_STRING | if defender_core_off { 0 } else { MF_CHECKED },
            MENU_DEFENDER_CORE as usize,
            defender_core.as_ptr(),
        );
    }
    AppendMenuW(submenu, MF_SEPARATOR, 0, null());
    AppendMenuW(
        submenu,
        MF_STRING,
        MENU_LATENCY_APPLY as usize,
        apply.as_ptr(),
    );
    AppendMenuW(
        submenu,
        MF_STRING,
        MENU_LATENCY_RESTORE as usize,
        restore_latency.as_ptr(),
    );
    AppendMenuW(submenu, MF_SEPARATOR, 0, null());
    AppendMenuW(
        submenu,
        MF_STRING,
        MENU_REPAIR_XBOX as usize,
        repair_xbox.as_ptr(),
    );
    AppendMenuW(
        submenu,
        MF_STRING,
        MENU_REPAIR_SEARCH as usize,
        repair_search.as_ptr(),
    );

    let power_menu = CreatePopupMenu();
    if !power_menu.is_null() {
        AppendMenuW(
            power_menu,
            MF_STRING,
            MENU_POWER_ON as usize,
            power_on.as_ptr(),
        );
        AppendMenuW(power_menu, MF_SEPARATOR, 0, null());
        AppendMenuW(
            power_menu,
            MF_STRING,
            MENU_POWER_OFF as usize,
            power_off.as_ptr(),
        );
        AppendMenuW(submenu, MF_POPUP, power_menu as usize, power_label.as_ptr());
    }

    AppendMenuW(submenu, MF_SEPARATOR, 0, null());
    AppendMenuW(
        submenu,
        MF_STRING | MF_DISABLED | MF_GRAYED,
        0,
        profile_status.as_ptr(),
    );
    AppendMenuW(
        submenu,
        MF_STRING | MF_DISABLED | MF_GRAYED,
        0,
        timer_status.as_ptr(),
    );
    AppendMenuW(menu, MF_POPUP, submenu as usize, latency.as_ptr());

    AppendMenuW(menu, MF_SEPARATOR, 0, null());
    AppendMenuW(
        menu,
        MF_STRING,
        MENU_CLOSE_EPIC as usize,
        close_epic.as_ptr(),
    );
    AppendMenuW(menu, MF_SEPARATOR, 0, null());
    AppendMenuW(menu, MF_STRING, MENU_ABOUT as usize, about.as_ptr());
    AppendMenuW(menu, MF_STRING, MENU_GITHUB as usize, github.as_ptr());
    AppendMenuW(menu, MF_SEPARATOR, 0, null());
    AppendMenuW(menu, MF_STRING, MENU_EXIT as usize, exit.as_ptr());

    let mut point: POINT = std::mem::zeroed();
    GetCursorPos(&mut point);
    SetForegroundWindow(window);
    MENU_OPEN.store(true, Ordering::SeqCst);
    let command = TrackPopupMenu(
        menu,
        TPM_RETURNCMD | TPM_RIGHTBUTTON,
        point.x,
        point.y,
        0,
        window,
        null(),
    );
    MENU_OPEN.store(false, Ordering::SeqCst);
    KillTimer(window, TIMER_MENU_HINT);
    hide_menu_hint();

    match command as u32 {
        MENU_TOGGLE => toggle_game_mode(),
        MENU_RESTORE => restore_game_mode(),
        MENU_LATENCY_ENABLE => enable_timer(),
        MENU_LATENCY_DISABLE => disable_timer(),
        MENU_TIMER_STARTUP => run_timer_startup_action(!timer_startup_enabled()),
        MENU_STEAM_TWEAKS => run_steam_tweaks_action(!steam_tweaks_active()),
        MENU_SECURITY_TWEAKS => {
            run_windows_security_action(!windows_security_tweaks_enabled())
        }
        MENU_XBOX_HELPER => run_xbox_helper_action(!close_xbox_helper_enabled()),
        MENU_TEXT_INPUT => run_text_input_action(!text_input_service_enabled()),
        MENU_BACKGROUND_RAM => run_background_ram_action(!background_ram_applied()),
        MENU_GPU_PANEL => {
            match gpu_panel_target() {
                Some(target) => run_gpu_panel_action(gpu_panel_disabled(&target), &target),
                None => show_error("No supported GPU control panel service was found."),
            }
        }
        MENU_DEFENDER_CORE => run_defender_core_action(defender_core_disabled()),
        MENU_CLOSE_EPIC => close_epic_launcher(),
        MENU_LATENCY_APPLY => run_latency_action(true),
        MENU_LATENCY_RESTORE => {
            release_timer();
            run_latency_action(false);
        }
        MENU_REPAIR_XBOX => run_repair_xbox_action(),
        MENU_REPAIR_SEARCH => run_repair_search_action(),
        MENU_POWER_ON => run_power_action("PowerOn"),
        MENU_POWER_OFF => run_power_action("PowerOff"),
        MENU_ABOUT => show_about(),
        MENU_GITHUB => open_github(),
        MENU_EXIT => {
            PostMessageW(window, WM_CLOSE, 0, 0);
        }
        _ => {}
    }

    PostMessageW(window, WM_NULL, 0, 0);
    DestroyMenu(menu);
}

unsafe extern "system" fn window_proc(
    window: HWND,
    message: u32,
    w_param: WPARAM,
    l_param: LPARAM,
) -> LRESULT {
    match message {
        WM_HOTKEY => match w_param as i32 {
            HOTKEY_TOGGLE => {
                toggle_game_mode();
                0
            }
            HOTKEY_RESTORE => {
                restore_game_mode();
                0
            }
            _ => DefWindowProcW(window, message, w_param, l_param),
        },
        WM_MENUSELECT => {
            let item = (w_param & 0xFFFF) as u32;
            let menu = l_param as HMENU;
            if item == 0xFFFF || menu_hint(item).is_none() {
                KillTimer(window, TIMER_MENU_HINT);
                hide_menu_hint();
            } else {
                MENU_HANDLE.store(menu, Ordering::SeqCst);
                MENU_HINT_ID.store(item, Ordering::SeqCst);
                SetTimer(window, TIMER_MENU_HINT, 1800, None);
            }
            0
        }
        WM_TIMER => {
            if w_param == TIMER_ID {
                if GAME_MODE.load(Ordering::SeqCst) {
                    stop_explorer();
                } else {
                    update_tray(false);
                }
            } else if w_param == TIMER_MENU_HINT {
                KillTimer(window, TIMER_MENU_HINT);
                if MENU_OPEN.load(Ordering::SeqCst) {
                    let item = MENU_HINT_ID.load(Ordering::SeqCst);
                    if let Some((title, message)) = menu_hint(item) {
                        let menu = MENU_HANDLE.load(Ordering::SeqCst);
                        show_menu_hint(title, message, menu, item);
                    }
                }
            }
            0
        }
        TRAY_CALLBACK => {
            match l_param as u32 {
                WM_LBUTTONDBLCLK => toggle_game_mode(),
                WM_RBUTTONUP | WM_CONTEXTMENU => show_tray_menu(window),
                _ => {}
            }
            0
        }
        WM_QUERYENDSESSION => {
            release_timer();
            restore_explorer();
            1
        }
        WM_ENDSESSION => {
            release_timer();
            restore_explorer();
            0
        }
        WM_CLOSE => {
            DestroyWindow(window);
            0
        }
        WM_DESTROY => {
            release_timer();
            let status = STATUS_WINDOW.swap(null_mut(), Ordering::SeqCst);
            if !status.is_null() {
                DestroyWindow(status);
            }
            let hint = HINT_WINDOW.swap(null_mut(), Ordering::SeqCst);
            if !hint.is_null() {
                DestroyWindow(hint);
            }
            HINT_TEXT_HANDLE.store(null_mut(), Ordering::SeqCst);
            PostQuitMessage(0);
            0
        }
        _ => {
            let taskbar_created = TASKBAR_CREATED.load(Ordering::SeqCst);
            if taskbar_created != 0 && message == taskbar_created {
                update_tray(true);
                0
            } else {
                DefWindowProcW(window, message, w_param, l_param)
            }
        }
    }
}

struct MutexGuard(HANDLE);

impl Drop for MutexGuard {
    fn drop(&mut self) {
        unsafe {
            if !self.0.is_null() {
                CloseHandle(self.0);
            }
        }
    }
}

fn show_error(message: &str) {
    unsafe {
        let text = wide(message);
        let title = wide(APP_NAME);
        MessageBoxW(
            null_mut(),
            text.as_ptr(),
            title.as_ptr(),
            MB_OK | MB_ICONERROR,
        );
    }
}

fn show_info(title: &str, message: &str) {
    unsafe {
        let text = wide(message);
        let title_w = wide(title);
        MessageBoxW(
            null_mut(),
            text.as_ptr(),
            title_w.as_ptr(),
            MB_OK | MB_ICONINFORMATION,
        );
    }
}

fn run() -> Result<(), String> {
    unsafe {
        let mutex_name = wide("Local\\ExplorerGameMode.SingleInstance");
        let mutex = CreateMutexW(null(), 0, mutex_name.as_ptr());
        if mutex.is_null() {
            return Err("Could not create the single-instance mutex.".to_string());
        }
        if GetLastError() == ERROR_ALREADY_EXISTS {
            CloseHandle(mutex);
            return Err("Explorer Game Mode is already running.".to_string());
        }
        let _mutex = MutexGuard(mutex);

        let instance: HINSTANCE = GetModuleHandleW(null());
        if instance.is_null() {
            return Err("Could not get the application instance.".to_string());
        }
        load_custom_icon(instance);

        let class_name = wide(CLASS_NAME);
        let mut class: WNDCLASSW = std::mem::zeroed();
        class.lpfnWndProc = Some(window_proc);
        class.hInstance = instance;
        class.lpszClassName = class_name.as_ptr();
        class.hIcon = app_icon(IDI_APPLICATION);
        class.hCursor = LoadCursorW(null_mut(), IDC_ARROW);

        if RegisterClassW(&class) == 0 {
            return Err("Could not register the application window class.".to_string());
        }

        let hint_class_name = wide(HINT_CLASS_NAME);
        let mut hint_class: WNDCLASSW = std::mem::zeroed();
        hint_class.lpfnWndProc = Some(hint_window_proc);
        hint_class.hInstance = instance;
        hint_class.lpszClassName = hint_class_name.as_ptr();
        hint_class.hbrBackground = (COLOR_BTNFACE + 1) as HBRUSH;
        let _ = RegisterClassW(&hint_class);

        let status_class_name = wide(STATUS_CLASS_NAME);
        let mut status_class: WNDCLASSW = std::mem::zeroed();
        status_class.lpfnWndProc = Some(status_window_proc);
        status_class.hInstance = instance;
        status_class.lpszClassName = status_class_name.as_ptr();
        status_class.hIcon = app_icon(IDI_APPLICATION);
        status_class.hCursor = LoadCursorW(null_mut(), IDC_ARROW);
        status_class.hbrBackground = (COLOR_BTNFACE + 1) as HBRUSH;
        let _ = RegisterClassW(&status_class);

        let title = wide(APP_NAME);
        let window = CreateWindowExW(
            0,
            class_name.as_ptr(),
            title.as_ptr(),
            0,
            0,
            0,
            0,
            0,
            -3isize as HWND,
            null_mut(),
            instance,
            null(),
        );
        if window.is_null() {
            return Err("Could not create the application message window.".to_string());
        }
        WINDOW_HANDLE.store(window, Ordering::SeqCst);

        TASKBAR_CREATED.store(
            RegisterWindowMessageW(wide("TaskbarCreated").as_ptr()),
            Ordering::SeqCst,
        );

        if RegisterHotKey(
            window,
            HOTKEY_TOGGLE,
            MOD_CONTROL | MOD_ALT | MOD_NOREPEAT,
            b'G' as u32,
        ) == 0
        {
            DestroyWindow(window);
            return Err("Could not register Ctrl+Alt+G. Another app may be using it.".to_string());
        }

        if RegisterHotKey(
            window,
            HOTKEY_RESTORE,
            MOD_CONTROL | MOD_ALT | MOD_NOREPEAT,
            b'E' as u32,
        ) == 0
        {
            UnregisterHotKey(window, HOTKEY_TOGGLE);
            DestroyWindow(window);
            return Err("Could not register Ctrl+Alt+E. Another app may be using it.".to_string());
        }

        update_tray(true);
        show_balloon();
        SetTimer(window, TIMER_ID, 1200, None);
        STEAM_TRIM_ENABLED.store(steam_tweaks_active(), Ordering::SeqCst);
        std::thread::spawn(|| {
            std::thread::sleep(std::time::Duration::from_secs(3));
            auto_install_steam_mod();
            let mut xbox_idle_checks = 0u32;
            loop {
                std::thread::sleep(std::time::Duration::from_secs(STEAM_TRIM_INTERVAL_SECS));
                let active = steam_tweaks_active();
                STEAM_TRIM_ENABLED.store(active, Ordering::SeqCst);
                if active {
                    trim_steam_processes();
                }
                if close_xbox_helper_enabled()
                    && !process_running("XboxPcAppCE.exe")
                    && !process_running("XboxPcApp.exe")
                    && !process_running("XboxPcTray.exe")
                    && process_running("XboxPcAppFT.exe")
                {
                    xbox_idle_checks += 1;
                    if xbox_idle_checks >= 2 {
                        terminate_processes("XboxPcAppFT.exe");
                        xbox_idle_checks = 0;
                    }
                } else {
                    xbox_idle_checks = 0;
                }
            }
        });

        let mut message: MSG = std::mem::zeroed();
        loop {
            let result = GetMessageW(&mut message, null_mut(), 0, 0);
            if result <= 0 {
                break;
            }
            TranslateMessage(&message);
            DispatchMessageW(&message);
        }

        release_timer();
        GAME_MODE.store(false, Ordering::SeqCst);
        restore_explorer();
        KillTimer(window, TIMER_ID);
        UnregisterHotKey(window, HOTKEY_TOGGLE);
        UnregisterHotKey(window, HOTKEY_RESTORE);
        delete_tray();
        DestroyWindow(window);
        WINDOW_HANDLE.store(null_mut(), Ordering::SeqCst);
        Ok(())
    }
}

fn main() {
    let arguments: Vec<String> = std::env::args().collect();
    if let Some(argument) = arguments.iter().find(|argument| {
        argument
            .strip_prefix("--apply-latency-")
            .map(|suffix| !suffix.is_empty() && suffix.chars().all(|c| c.is_ascii_digit()))
            .unwrap_or(false)
    }) {
        let flags = argument
            .strip_prefix("--apply-latency-")
            .and_then(|suffix| suffix.parse::<u8>().ok())
            .unwrap_or(0);
        std::process::exit(latency_helper(
            true,
            flags & 1 != 0,
            flags & 2 != 0,
            flags & 4 != 0,
            flags & 8 != 0,
            flags & 16 != 0,
        ));
    }
    if arguments
        .iter()
        .any(|argument| argument == "--apply-latency-remove-webview2-disable-textinput")
    {
        std::process::exit(latency_helper(true, true, true, false, false, false));
    }
    if arguments
        .iter()
        .any(|argument| argument == "--apply-latency-disable-textinput")
    {
        std::process::exit(latency_helper(true, false, true, false, false, false));
    }
    if arguments
        .iter()
        .any(|argument| argument == "--apply-latency-remove-webview2")
    {
        std::process::exit(latency_helper(true, true, false, false, false, false));
    }
    if arguments
        .iter()
        .any(|argument| argument == "--apply-latency")
    {
        std::process::exit(latency_helper(true, false, false, false, false, false));
    }
    if arguments
        .iter()
        .any(|argument| argument == "--restore-latency")
    {
        std::process::exit(latency_helper(false, false, false, false, false, false));
    }
    if arguments
        .iter()
        .any(|argument| argument == "--repair-xbox")
    {
        std::process::exit(repair_xbox_helper());
    }
    if arguments
        .iter()
        .any(|argument| argument == "--repair-search")
    {
        std::process::exit(repair_search_helper());
    }
    if arguments.iter().any(|argument| argument == "--security-on") {
        std::process::exit(windows_security_helper(true));
    }
    if arguments
        .iter()
        .any(|argument| argument == "--security-off")
    {
        std::process::exit(windows_security_helper(false));
    }
    if arguments
        .iter()
        .any(|argument| argument == "--defender-core-on")
    {
        std::process::exit(defender_core_helper(true));
    }
    if arguments
        .iter()
        .any(|argument| argument == "--defender-core-off")
    {
        std::process::exit(defender_core_helper(false));
    }
    if arguments
        .iter()
        .any(|argument| argument == "--text-input-on")
    {
        std::process::exit(text_input_helper(true));
    }
    if arguments
        .iter()
        .any(|argument| argument == "--text-input-off")
    {
        std::process::exit(text_input_helper(false));
    }
    if arguments
        .iter()
        .any(|argument| argument == "--background-ram-on")
    {
        std::process::exit(background_ram_helper(true));
    }
    if arguments
        .iter()
        .any(|argument| argument == "--background-ram-off")
    {
        std::process::exit(background_ram_helper(false));
    }
    if arguments
        .iter()
        .any(|argument| argument == "--gpu-panel-on")
    {
        std::process::exit(gpu_panel_helper(true));
    }
    if arguments
        .iter()
        .any(|argument| argument == "--gpu-panel-off")
    {
        std::process::exit(gpu_panel_helper(false));
    }
    for (flag, mode) in [("--power-on", "PowerOn"), ("--power-off", "PowerOff")] {
        if arguments.iter().any(|argument| argument == flag) {
            std::process::exit(power_helper(mode));
        }
    }
    if arguments
        .iter()
        .any(|argument| argument == "--timer-startup-on")
    {
        std::process::exit(timer_startup_helper(true));
    }
    if arguments
        .iter()
        .any(|argument| argument == "--timer-startup-off")
    {
        std::process::exit(timer_startup_helper(false));
    }
    if arguments
        .iter()
        .any(|argument| argument == "--steam-tweaks-on" || argument == "--steam-mod-on")
    {
        std::process::exit(steam_tweaks_helper(true));
    }
    if arguments
        .iter()
        .any(|argument| argument == "--steam-tweaks-off" || argument == "--steam-mod-off")
    {
        std::process::exit(steam_tweaks_helper(false));
    }
    if arguments
        .iter()
        .any(|argument| argument == "--steam-tweaks-auto" || argument == "--steam-mod-auto")
    {
        std::process::exit(steam_tweaks_auto_helper());
    }

    let result = catch_unwind(AssertUnwindSafe(run));
    unsafe {
        release_timer();
        restore_explorer();
    }

    match result {
        Ok(Err(message)) => show_error(&message),
        Err(_) => show_error("Explorer Game Mode stopped unexpectedly. Explorer was restored."),
        _ => {}
    }
}

