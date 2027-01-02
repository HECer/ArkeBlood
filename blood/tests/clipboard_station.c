// Standalone, short-lived process. A desktop alone shares the clipboard.
// Do not call ANY clipboard function before validating both object names
// and the noninteractive station flag. Process exit releases the objects.
#include "../clipboard_win.c"
#include <stdio.h>
#include <shellapi.h>

static int named(HANDLE object, const WCHAR *name) {
    WCHAR actual[256];
    DWORD size;
    return GetUserObjectInformationW(object, UOI_NAME, actual, sizeof(actual), &size)
        && !wcscmp(actual, name);
}

static int isolated(const WCHAR *name) {
    USEROBJECTFLAGS flags;
    DWORD size;
    HWINSTA station = GetProcessWindowStation();
    return station && named(station, name) &&
        GetUserObjectInformationW(station, UOI_FLAGS, &flags, sizeof(flags), &size) &&
        !(flags.dwFlags & WSF_VISIBLE) &&
        named(GetThreadDesktop(GetCurrentThreadId()), name);
}

#define REQUIRE(x) do { if (!(x)) { fprintf(stderr, "Station check failed at %d (%lu)\n", \
    __LINE__, GetLastError()); return 1; } } while (0)

int main(void) {
    WCHAR name[128];
    swprintf(name, ARRAYSIZE(name), L"ArkeClip%lu_%llu", GetCurrentProcessId(), GetTickCount64());
    DWORD access = WINSTA_CREATEDESKTOP | WINSTA_READATTRIBUTES | WINSTA_ACCESSCLIPBOARD | WINSTA_ACCESSGLOBALATOMS;
    HWINSTA station = CreateWindowStationW(name, CWF_CREATE_ONLY, access, NULL);
    if (!station && GetLastError() == ERROR_ACCESS_DENIED) {
        puts("SKIP private clipboard station: Windows denied station creation before clipboard access");
        return 0;
    }
    REQUIRE(station);
    REQUIRE(SetProcessWindowStation(station));
    HDESK desktop = CreateDesktopW(name, NULL, NULL, 0,
        DESKTOP_CREATEWINDOW | DESKTOP_READOBJECTS | DESKTOP_WRITEOBJECTS, NULL);
    REQUIRE(desktop);
    REQUIRE(SetThreadDesktop(desktop));
    REQUIRE(isolated(name));
    // The test runner marks private desktop processes. This process is
    // now attached to its own station and never returns to the original.
    SetEnvironmentVariableW(L"ARKE_TEST_DESKTOP", NULL);
    REQUIRE(!GetEnvironmentVariableW(L"ARKE_BLOOD_TEST_ROOT", NULL, 0));
    REQUIRE(isolated(name));
    REQUIRE(OpenClipboard(NULL));
    REQUIRE(EmptyClipboard());
    REQUIRE(CloseClipboard());
    const WCHAR list[] = L"C:\\fake\\one.txt\0D:\\fake\\\x8cc7\x6599\0";
    WCHAR out[128];
    for (int mode = 1; mode <= 2; mode++) {
        DWORD prior = arke_clipboard_sequence();
        REQUIRE(prior && arke_publish(list, ARRAYSIZE(list), prior, mode) == 1);
        DWORD seq = arke_clipboard_sequence();
        REQUIRE(seq && seq != prior);
        REQUIRE(!arke_clear_cut(prior));
        REQUIRE(OpenClipboard(NULL));
        HDROP drop = GetClipboardData(CF_HDROP);
        REQUIRE(drop && DragQueryFileW(drop, 0xffffffff, NULL, 0) == 2);
        REQUIRE(DragQueryFileW(drop, 1, out, ARRAYSIZE(out)) && !wcscmp(out, L"D:\\fake\\\x8cc7\x6599"));
        REQUIRE(CloseClipboard());
        int n = (int)ARRAYSIZE(list);
        REQUIRE(arke_read_drop(seq, out, ARRAYSIZE(out)) == (mode == 1 ? n : -n));
        REQUIRE(!memcmp(list, out, sizeof(list)));
        if (mode == 2) REQUIRE(arke_clear_cut(seq));
    }
    const WCHAR text[] = L"C:\\fake\\one.txt\r\nD:\\fake\\\x8cc7\x6599";
    REQUIRE(arke_publish(text, ARRAYSIZE(text), arke_clipboard_sequence(), 0) == 1);
    REQUIRE(OpenClipboard(NULL));
    HGLOBAL h = GetClipboardData(CF_UNICODETEXT);
    REQUIRE(h && GlobalSize(h) >= sizeof(text));
    const WCHAR *p = GlobalLock(h);
    REQUIRE(p && !wcscmp(text, p));
    GlobalUnlock(h);
    REQUIRE(CloseClipboard());
    REQUIRE(isolated(name));
    puts("Private window station passed Windows clipboard and Shell file-list checks");
    return 0;
}
