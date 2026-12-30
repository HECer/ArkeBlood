// Windows COM adapter for the Blood transfer worker. The byte buffer carries
// an opaque absolute Shell item ID between recycle and restore in one session.
#define COBJMACROS
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <shlobj.h>
#include <shellapi.h>
#include <stdint.h>

typedef IFileOperationProgressSink Sink;
typedef IShellItem Item;
typedef struct {
    Sink iface;
    LONG refs;
    HRESULT result;
    PIDLIST_ABSOLUTE recycled;
} Receipt;

static ULONG STDMETHODCALLTYPE retain(Sink *self) {
    return InterlockedIncrement(&((Receipt *)self)->refs);
}
static ULONG STDMETHODCALLTYPE release(Sink *self) {
    Receipt *r = (Receipt *)self;
    LONG count = InterlockedDecrement(&r->refs);
    if (!count) {
        CoTaskMemFree((void *)r->recycled);
        CoTaskMemFree(r);
    }
    return count;
}
static HRESULT STDMETHODCALLTYPE query(Sink *s, REFIID id, void **out) {
    *out = NULL;
    if (!IsEqualIID(id, &IID_IUnknown) && !IsEqualIID(id, &IID_IFileOperationProgressSink))
        return E_NOINTERFACE;
    *out = s;
    retain(s);
    return S_OK;
}
static HRESULT STDMETHODCALLTYPE pre_delete(Sink *s, DWORD flags, Item *src) {
    return (flags & TSF_DELETE_RECYCLE_IF_POSSIBLE) ? S_OK : E_ABORT;
}
static HRESULT STDMETHODCALLTYPE post_delete(Sink *s, DWORD flags, Item *src, HRESULT hr, Item *bin) {
    Receipt *r = (Receipt *)s;
    r->result = hr;
    if (SUCCEEDED(hr) && bin && !r->recycled)
        r->result = SHGetIDListFromObject((IUnknown *)bin, &r->recycled);
    return S_OK;
}
static HRESULT STDMETHODCALLTYPE post_move(Sink *s, DWORD flags, Item *src, Item *dir, LPCWSTR name, HRESULT hr, Item *dst) {
    ((Receipt *)s)->result = SUCCEEDED(hr) && !dst ? E_FAIL : hr;
    return S_OK;
}
static HRESULT STDMETHODCALLTYPE ok(Sink *s) { return S_OK; }
static HRESULT STDMETHODCALLTYPE finish(Sink *s, HRESULT hr) { return S_OK; }
static HRESULT STDMETHODCALLTYPE before(Sink *s, DWORD f, Item *src, LPCWSTR name) { return S_OK; }
static HRESULT STDMETHODCALLTYPE after(Sink *s, DWORD f, Item *src, LPCWSTR name, HRESULT hr, Item *out) { return S_OK; }
static HRESULT STDMETHODCALLTYPE transfer(Sink *s, DWORD f, Item *src, Item *dir, LPCWSTR name) { return S_OK; }
static HRESULT STDMETHODCALLTYPE created(Sink *s, DWORD f, Item *dir, LPCWSTR name, LPCWSTR tmpl, DWORD attr, HRESULT hr, Item *out) { return S_OK; }
static HRESULT STDMETHODCALLTYPE progress(Sink *s, UINT total, UINT done) { return S_OK; }
static IFileOperationProgressSinkVtbl methods = {
    query, retain, release, ok, finish, before, after, transfer, post_move,
    transfer, post_move, pre_delete, post_delete, before, created, progress, ok, ok, ok
};

// Positive return is the number of bytes written, or 1 for a successful restore.
int32_t arke_bin_operation(const WCHAR *path, const WCHAR *leaf, uint8_t *bytes, size_t size, int32_t restore) {
    HRESULT hr = CoInitializeEx(NULL, COINIT_APARTMENTTHREADED);
    if (FAILED(hr)) return hr;
    IFileOperation *fo = NULL;
    Item *item = NULL, *dir = NULL;
    Receipt *r = CoTaskMemAlloc(sizeof(*r));
    int32_t result = E_FAIL;
    if (!r) { CoUninitialize(); return E_OUTOFMEMORY; }
    *r = (Receipt){ { &methods }, 1, E_ABORT, NULL };
    hr = CoCreateInstance(&CLSID_FileOperation, NULL, CLSCTX_INPROC_SERVER, &IID_IFileOperation, (void **)&fo);
    if (FAILED(hr)) goto done;
    DWORD flags = FOF_NO_UI | FOFX_EARLYFAILURE;
    if (restore) {
        // Only accept a complete, internally issued ID list. Check each segment.
        size_t pos = 0;
        while (pos + 2 <= size) {
            unsigned n = bytes[pos] | ((unsigned)bytes[pos + 1] << 8);
            if (!n || n < 2) break;
            pos += n;
        }
        if (!pos || pos + 2 != size || bytes[pos] || bytes[pos + 1]) { hr = E_INVALIDARG; goto done; }
        hr = SHCreateItemFromIDList((PCIDLIST_ABSOLUTE)bytes, &IID_IShellItem, (void **)&item);
        if (FAILED(hr)) goto done;
        hr = SHCreateItemFromParsingName(path, NULL, &IID_IShellItem, (void **)&dir);
        flags |= FOF_RENAMEONCOLLISION;
    } else {
        hr = SHCreateItemFromParsingName(path, NULL, &IID_IShellItem, (void **)&item);
        flags |= FOF_ALLOWUNDO | FOFX_RECYCLEONDELETE | FOF_WANTNUKEWARNING;
    }
    if (FAILED(hr)) goto done;
    hr = IFileOperation_SetOperationFlags(fo, flags);
    if (FAILED(hr)) goto done;
    hr = restore ? IFileOperation_MoveItem(fo, item, dir, leaf, &r->iface)
                 : IFileOperation_DeleteItem(fo, item, &r->iface);
    if (FAILED(hr)) goto done;
    hr = IFileOperation_PerformOperations(fo);
    if (FAILED(hr)) goto done;
    hr = r->result;
    if (FAILED(hr)) goto done;
    if (restore) result = 1;
    else if (r->recycled) {
        UINT len = ILGetSize(r->recycled);
        if (len && len <= size) { memcpy(bytes, (const void *)r->recycled, len); result = (int32_t)len; }
    }
done:
    if (fo) IFileOperation_Release(fo);
    if (dir) IShellItem_Release(dir);
    if (item) IShellItem_Release(item);
    release(&r->iface);
    CoUninitialize();
    return FAILED(hr) ? hr : result;
}
