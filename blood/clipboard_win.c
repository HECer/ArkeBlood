// Outbound snapshots only. No clipboard data is requested from other apps.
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
    DWORD copy = DROPEFFECT_COPY;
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
