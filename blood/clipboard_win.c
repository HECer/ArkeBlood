// Eager file drops and Unicode path export. Never own incoming blocks.
#include <windows.h>
#include <shlobj.h>
#include <stdint.h>
#include <string.h>

// Private desktops share the interactive window station's clipboard.
uint32_t arke_clipboard_sequence(void) {
    if (GetEnvironmentVariableW(L"ARKE_BLOOD_TEST_ROOT", NULL, 0) ||
        GetEnvironmentVariableW(L"ARKE_TEST_DESKTOP", NULL, 0)) return 0;
    return GetClipboardSequenceNumber();
}

static HGLOBAL clipboard_block(const uint16_t *data, size_t count, int files) {
    size_t offset = files ? sizeof(DROPFILES) : 0;
    HGLOBAL block = GlobalAlloc(GMEM_MOVEABLE | GMEM_ZEROINIT, offset + count * 2);
    if (!block) return NULL;
    void *p = GlobalLock(block);
    if (!p) {
        GlobalFree(block);
        return NULL;
    }
    if (files) {
        DROPFILES *drop = p;
        drop->pFiles = sizeof(*drop);
        drop->fWide = TRUE;
    }
    memcpy((BYTE *)p + offset, data, count * 2);
    GlobalUnlock(block);
    return block;
}

int32_t arke_publish(const uint16_t *data, size_t count, uint32_t sequence, int32_t files) {
    if (!data || count < 2 || count > 2097152 || !sequence || data[count-1] ||
        !data[0] || (files && data[count-2])) return 0;
    UINT preferred = files ? RegisterClipboardFormatW(L"Preferred DropEffect") : 0;
    if (files && !preferred) return 0;
    HGLOBAL body = clipboard_block(data, count, files);
    if (!body) return 0;
    DWORD copy = files == 2 ? DROPEFFECT_MOVE : DROPEFFECT_COPY;
    HGLOBAL effect = files ? clipboard_block((const uint16_t *)&copy, 2, 0) : NULL;
    int32_t result = 0;
    HWND owner = NULL;
    if (files && !effect) goto cleanup;
    owner = CreateWindowExW(0, L"STATIC", L"", 0, 0, 0, 0, 0, HWND_MESSAGE, NULL, NULL, NULL);
    if (!owner || !OpenClipboard(owner)) goto cleanup;
    if (arke_clipboard_sequence() != sequence) {
        result = -1;
        goto close;
    }
    if (!EmptyClipboard()) goto close;
    result = -2;
    if (files) {
        if (!SetClipboardData(preferred, effect)) goto close;
        effect = NULL;
    }
    if (!SetClipboardData(files ? CF_HDROP : CF_UNICODETEXT, body)) {
        if (files) EmptyClipboard();
        goto close;
    }
    body = NULL;
    result = 1;
close:
    if (!CloseClipboard() && result == 1) result = -2;
cleanup:
    if (owner) DestroyWindow(owner);
    if (body) GlobalFree(body);
    if (effect) GlobalFree(effect);
    return result;
}

static int drop_effect(UINT fmt) {
    if (!IsClipboardFormatAvailable(fmt)) return 1;
    HGLOBAL h = GetClipboardData(fmt);
    if (!h || GlobalSize(h) < sizeof(DWORD)) return 0;
    const void *p = GlobalLock(h);
    if (!p) return 0;
    DWORD effect;
    memcpy(&effect, p, sizeof(effect));
    GlobalUnlock(h);
    effect &= ~DROPEFFECT_LINK;
    return effect == DROPEFFECT_COPY ? 1 : effect == DROPEFFECT_MOVE ? 2 : 0;
}

// Signed number of UTF-16 units including both NULs. Negative means cut.
int32_t arke_read_drop(uint32_t sequence, uint16_t *out, size_t capacity) {
    if (!sequence || sequence != arke_clipboard_sequence() || !out || capacity > 2097152) return 0;
    UINT fmt = RegisterClipboardFormatW(L"Preferred DropEffect");
    if (!fmt || !OpenClipboard(NULL)) return 0;
    int32_t result = 0;
    if (sequence != arke_clipboard_sequence() || !IsClipboardFormatAvailable(CF_HDROP)) goto done;
    int effect = drop_effect(fmt);
    if (!effect) goto done;
    HGLOBAL h = GetClipboardData(CF_HDROP);
    SIZE_T size = h ? GlobalSize(h) : 0;
    if (size < sizeof(DROPFILES)) goto done;
    const DROPFILES *drop = GlobalLock(h);
    if (!drop) goto done;
    size_t off = drop->pFiles;
    if (drop->fWide && !(off & 1) && off >= sizeof(*drop) && off <= size) {
        const WCHAR *list = (const WCHAR *)((const BYTE *)drop + off);
        size_t n = (size - off) / sizeof(WCHAR);
        if (n > capacity) n = capacity;
        if (n >= 3 && list[0]) {
            for (size_t i = 2; i < n; ++i) {
                if (!list[i] && !list[i-1]) {
                    memcpy(out, list, (i+1)*sizeof(WCHAR));
                    result = (int32_t)(i+1) * (effect == 2 ? -1 : 1);
                    break;
                }
            }
        }
    }
    GlobalUnlock(h);
done:
    if (sequence != arke_clipboard_sequence()) result = 0;
    if (!CloseClipboard()) result = 0;
    return result;
}

int32_t arke_clear_cut(uint32_t sequence) {
    if (!sequence || sequence != arke_clipboard_sequence() || !OpenClipboard(NULL)) return 0;
    int ok = sequence == arke_clipboard_sequence() && EmptyClipboard();
    return CloseClipboard() && ok;
}
