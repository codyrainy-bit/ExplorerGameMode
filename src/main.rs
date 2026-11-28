#![windows_subsystem = "windows"]

use std::ffi::c_void;
use std::panic::{catch_unwind, AssertUnwindSafe};
use std::ptr::{null, null_mut};
use std::sync::atomic::{AtomicBool, AtomicPtr, AtomicU32, Ordering};

use windows_sys::Win32::Foundation::{
    CloseHandle, GetLastError, ERROR_ALREADY_EXISTS, HANDLE, HINSTANCE, HWND,
    INVALID_HANDLE_VALUE, LPARAM, LRESULT, POINT, WPARAM,
};
use windows_sys::Win32::System::Diagnostics::ToolHelp::{
    CreateToolhelp32Snapshot, Process32FirstW, Process32NextW, PROCESSENTRY32W,
    TH32CS_SNAPPROCESS,
};
use windows_sys::Win32::System::LibraryLoader::GetModuleHandleW;
use windows_sys::Win32::System::Threading::{
    CreateMutexW, OpenProcess, TerminateProcess, PROCESS_TERMINATE,
};
use windows_sys::Win32::UI::Input::KeyboardAndMouse::{
    RegisterHotKey, UnregisterHotKey, MOD_ALT, MOD_CONTROL, MOD_NOREPEAT,
};
use windows_sys::Win32::UI::Shell::{
    ShellExecuteW, Shell_NotifyIconW, NIF_ICON, NIF_INFO, NIF_MESSAGE, NIF_TIP, NIIF_INFO,
    NIM_ADD, NIM_DELETE, NIM_MODIFY, NOTIFYICONDATAW,
};
use windows_sys::Win32::UI::WindowsAndMessaging::*;

const HOTKEY_TOGGLE: i32 = 1;
const HOTKEY_RESTORE: i32 = 2;
const TIMER_ID: usize = 1;
const TRAY_ID: u32 = 1;
const TRAY_CALLBACK: u32 = WM_APP + 1;
const MENU_TOGGLE: u32 = 1001;
const MENU_RESTORE: u32 = 1002;
const MENU_EXIT: u32 = 1003;
const CLASS_NAME: &str = "ExplorerGameModeNativeWindow";

static GAME_MODE: AtomicBool = AtomicBool::new(false);
static TASKBAR_CREATED: AtomicU32 = AtomicU32::new(0);
static CUSTOM_ICON: AtomicPtr<c_void> = AtomicPtr::new(null_mut());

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
    data.hIcon = app_icon(if game_mode { IDI_WARNING } else { IDI_APPLICATION });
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

unsafe fn show_balloon() {
    let mut data: NOTIFYICONDATAW = std::mem::zeroed();
    data.cbSize = std::mem::size_of::<NOTIFYICONDATAW>() as u32;
    data.hWnd = WINDOW_HANDLE.load(Ordering::SeqCst);
    data.uID = TRAY_ID;
    data.uFlags = NIF_INFO;
    data.dwInfoFlags = NIIF_INFO;
    set_wide(&mut data.szInfoTitle, "Explorer Game Mode");
    set_wide(
        &mut data.szInfo,
        "Ctrl+Alt+G toggles game mode. Ctrl+Alt+E always restores Explorer.",
    );
    Shell_NotifyIconW(NIM_MODIFY, &data);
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

unsafe fn show_tray_menu(window: HWND) {
    let menu = CreatePopupMenu();
    if menu.is_null() {
        return;
    }

    let status = wide(if GAME_MODE.load(Ordering::SeqCst) {
        "Game mode: ON"
    } else {
        "Game mode: OFF"
    });
    let toggle = wide("Toggle game mode (Ctrl+Alt+G)");
    let restore = wide("Restore Explorer (Ctrl+Alt+E)");
    let exit = wide("Exit and restore Explorer");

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
    AppendMenuW(menu, MF_STRING, MENU_EXIT as usize, exit.as_ptr());

    let mut point: POINT = std::mem::zeroed();
    GetCursorPos(&mut point);
    SetForegroundWindow(window);
    let command = TrackPopupMenu(
        menu,
        TPM_RETURNCMD | TPM_RIGHTBUTTON,
        point.x,
        point.y,
        0,
        window,
        null(),
    );

    match command as u32 {
        MENU_TOGGLE => toggle_game_mode(),
        MENU_RESTORE => restore_game_mode(),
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
        WM_TIMER => {
            if w_param == TIMER_ID {
                if GAME_MODE.load(Ordering::SeqCst) {
                    stop_explorer();
                } else {
                    update_tray(false);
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
            restore_explorer();
            1
        }
        WM_ENDSESSION => {
            restore_explorer();
            0
        }
        WM_CLOSE => {
            DestroyWindow(window);
            0
        }
        WM_DESTROY => {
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

static WINDOW_HANDLE: AtomicPtr<c_void> = AtomicPtr::new(null_mut());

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
        let title = wide("Explorer Game Mode");
        MessageBoxW(null_mut(), text.as_ptr(), title.as_ptr(), MB_OK | MB_ICONERROR);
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

        let title = wide("Explorer Game Mode");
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

        TASKBAR_CREATED.store(RegisterWindowMessageW(wide("TaskbarCreated").as_ptr()), Ordering::SeqCst);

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

        let mut message: MSG = std::mem::zeroed();
        loop {
            let result = GetMessageW(&mut message, null_mut(), 0, 0);
            if result <= 0 {
                break;
            }
            TranslateMessage(&message);
            DispatchMessageW(&message);
        }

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
    let result = catch_unwind(AssertUnwindSafe(run));
    unsafe {
        restore_explorer();
    }

    match result {
        Ok(Err(message)) => show_error(&message),
        Err(_) => show_error("Explorer Game Mode stopped unexpectedly. Explorer was restored."),
        _ => {}
    }
}
