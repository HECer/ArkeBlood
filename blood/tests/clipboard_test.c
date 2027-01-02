// Compile without user32. All clipboard and window functions below are fakes.
#include <windows.h>
#include <shlobj.h>
#include <stdint.h>
#include <assert.h>
#include <stdio.h>

static int fail, allocations, frees, opens, closes, empties, sets, destroyed;
static HGLOBAL owned[2];
static UINT formats[2];

static HGLOBAL allocate(UINT flags, SIZE_T n) {
    if (++allocations == fail) return NULL;
    return GlobalAlloc(flags, n);
}
static HGLOBAL release(HGLOBAL h) {
    assert(h != owned[0] && h != owned[1]);
    ++frees;
    return GlobalFree(h);
}
static BOOL clear(void) {
    ++empties;
    for (int i = 0; i < 2; i++) {
        if (owned[i]) assert(GlobalFree(owned[i]) == NULL);
        owned[i] = NULL;
    }
    return TRUE;
}
static HANDLE publish(UINT fmt, HANDLE h) {
    assert(opens && !closes && empties && sets < 2);
    if (fail == 5 + sets) return NULL;
    formats[sets] = fmt;
    owned[sets++] = h;
    return h;
}

static HANDLE lookup(UINT fmt) {
    for (int i=0; i<2; ++i) if (formats[i] == fmt && owned[i]) return owned[i];
    return NULL;
}

#define IsClipboardFormatAvailable(fmt) (lookup(fmt) != NULL)
#define GetClipboardData lookup

#define GlobalAlloc allocate
#define GlobalFree release
#define RegisterClipboardFormatW(name) (wcscmp(name, L"Preferred DropEffect") ? 0 : 50000)
#define CreateWindowExW(...) ((HWND)1)
#define DestroyWindow(w) (++destroyed)
#define OpenClipboard(w) (++opens && fail != 3)
#define CloseClipboard() (++closes)
#define GetClipboardSequenceNumber() (fail == 4 ? 8 : 7)
#define GetEnvironmentVariableW(name, buf, size) (fail == 7)
#define EmptyClipboard clear
#define SetClipboardData publish
#include "../clipboard_win.c"
#undef GlobalFree

int main(void) {
    const WCHAR names[] = L"C:\\a\0C:\\\x8cc7\0";
    for (fail = 0; fail <= 6; fail++) {
        allocations = frees = opens = closes = empties = sets = destroyed = 0;
        int result = arke_publish(names, ARRAYSIZE(names), 7, 1);
        assert(result == (!fail ? 1 : fail == 4 ? -1 : fail >= 5 ? -2 : 0));
        assert(frees + sets == (fail == 1 ? 0 : fail == 2 ? 1 : 2));
        assert(opens == (fail != 1 && fail != 2) && destroyed == opens);
        assert(closes == (opens && fail != 3));
        assert(empties == (fail == 6 ? 2 : !fail || fail == 5));
        if (!fail) {
            assert(sets == 2 && formats[0] == 50000 && formats[1] == CF_HDROP);
            assert(*(DWORD *)GlobalLock(owned[0]) == DROPEFFECT_COPY);
            GlobalUnlock(owned[0]);
            DROPFILES *drop = GlobalLock(owned[1]);
            assert(drop->pFiles == sizeof(*drop) && drop->fWide);
            assert(!memcmp(drop + 1, names, sizeof(names)));
            GlobalUnlock(owned[1]);
            clear();
        } else assert(!owned[0] && !owned[1]);
    }
    fail = sets = closes = 0;
    const WCHAR paths[] = L"C:\\a\r\nC:\\b";
    assert(arke_publish(paths, ARRAYSIZE(paths), 7, 0) == 1);
    assert(sets == 1 && formats[0] == CF_UNICODETEXT);
    assert(!memcmp(GlobalLock(owned[0]), paths, sizeof(paths)));
    GlobalUnlock(owned[0]);
    clear();
    assert(!arke_publish(paths, ARRAYSIZE(paths), 7, 1));
    assert(!arke_publish(paths, ARRAYSIZE(paths), 0, 0));
    fail = 7;
    assert(!arke_clipboard_sequence());
    fail = sets = closes = 0;
    assert(arke_publish(names, ARRAYSIZE(names), 7, 2) == 1);
    WCHAR out[128] = {0};
    int32_t n = (int32_t)ARRAYSIZE(names);
    assert(!arke_read_drop(8, out, 128));
    assert(!arke_read_drop(7, out, n-1));
    assert(arke_read_drop(7, out, 128) == -n);
    assert(!memcmp(out, names, sizeof(names)));
    DWORD *effect = GlobalLock(owned[0]);
    *effect = DROPEFFECT_COPY | DROPEFFECT_LINK;
    GlobalUnlock(owned[0]);
    assert(arke_read_drop(7, out, 128) == n);
    effect = GlobalLock(owned[0]);
    *effect = DROPEFFECT_COPY | DROPEFFECT_MOVE;
    GlobalUnlock(owned[0]);
    assert(!arke_read_drop(7, out, 128));
    assert(!GlobalFree(owned[0]));
    owned[0] = NULL;
    assert(arke_read_drop(7, out, 128) == n);
    DWORD offsets[] = {0, 1, sizeof(DROPFILES)+1, 0xffffffffu};
    for (int i=0; i<4; ++i) {
        DROPFILES *drop = GlobalLock(owned[1]);
        drop->pFiles = offsets[i];
        GlobalUnlock(owned[1]);
        assert(!arke_read_drop(7, out, 128));
    }
    DROPFILES *drop = GlobalLock(owned[1]);
    drop->pFiles = sizeof(*drop);
    drop->fWide = FALSE;
    GlobalUnlock(owned[1]);
    assert(!arke_read_drop(7, out, 128));
    assert(!arke_clear_cut(8) && owned[1]);
    assert(arke_clear_cut(7) && !owned[1]);
    puts("Isolated clipboard formats and failure paths passed");
}
