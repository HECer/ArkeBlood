// Handle-relative NTFS operations for the Blood ZIP worker.
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <aclapi.h>
#include <winternl.h>
#include <shlobj.h>
#include <stdint.h>
#include <stddef.h>
#include <stdlib.h>
#include <wchar.h>

#define OPEN_LINK 0x00200000
#define DIR_ACCESS (FILE_READ_ATTRIBUTES | FILE_TRAVERSE | SYNCHRONIZE)

static HANDLE relative_mode(HANDLE dir, const WCHAR *leaf, ACCESS_MASK access,
                            ULONG share, ULONG disposition, ULONG options, NTSTATUS *result,
                            PSECURITY_DESCRIPTOR security) {
    size_t n = wcslen(leaf);
    if (!n || n > 280 || wcspbrk(leaf, L"\\/") || !wcscmp(leaf,L".") || !wcscmp(leaf,L".."))
        return NULL;
    UNICODE_STRING name = {(USHORT)(2*n), (USHORT)(2*n), (PWSTR)leaf};
    OBJECT_ATTRIBUTES attr;
    InitializeObjectAttributes(&attr, &name, OBJ_CASE_INSENSITIVE, dir, security);
    IO_STATUS_BLOCK io;
    HANDLE h = NULL;
    NTSTATUS status = NtCreateFile(&h, access | SYNCHRONIZE, &attr, &io, NULL,
        FILE_ATTRIBUTE_NORMAL, share, disposition, options | OPEN_LINK, NULL, 0);
    if (result) *result = status;
    return NT_SUCCESS(status) ? h : NULL;
}

static HANDLE relative_sd(HANDLE dir, const WCHAR *leaf, ACCESS_MASK access,
                          ULONG share, ULONG disposition, ULONG options, NTSTATUS *result,
                          PSECURITY_DESCRIPTOR security) {
    return relative_mode(dir,leaf,access,share,disposition,
                         options|FILE_SYNCHRONOUS_IO_NONALERT,result,security);
}

static HANDLE relative(HANDLE dir, const WCHAR *leaf, ACCESS_MASK access,
                       ULONG share, ULONG disposition, ULONG options, NTSTATUS *result) {
    return relative_sd(dir,leaf,access,share,disposition,options,result,NULL);
}

static int regular(HANDLE h, int directory) {
    FILE_ATTRIBUTE_TAG_INFO info;
    if (!GetFileInformationByHandleEx(h, FileAttributeTagInfo, &info, sizeof(info)) ||
        (info.FileAttributes & FILE_ATTRIBUTE_REPARSE_POINT) ||
        !!(info.FileAttributes & FILE_ATTRIBUTE_DIRECTORY) != directory) return 0;
    if (!directory) return 1;
    FILE_CASE_SENSITIVE_INFO cs;
    return GetFileInformationByHandleEx(h, FileCaseSensitiveInfo, &cs, sizeof(cs)) && !cs.Flags;
}

static int identity(HANDLE h, uint64_t *id) {
    FILE_ID_INFO info;
    if (!GetFileInformationByHandleEx(h, FileIdInfo, &info, sizeof(info))) return 0;
    id[0] = info.VolumeSerialNumber;
    memcpy(id+1, &info.FileId, 16);
    return 1;
}

// No UNC, device paths, substituted drives, junctions or case-sensitive parents.
static HANDLE walk_parent(const WCHAR *path, uint64_t *id, const uint64_t *excluded, size_t count) {
    if (!path || !((path[0] >= 'A' && path[0] <= 'Z') || (path[0] >= 'a' && path[0] <= 'z')) ||
        path[1] != ':' || path[2] != '\\' || wcspbrk(path+3,L":/")) return NULL;
    WCHAR drive[] = {path[0], ':', 0}, root[] = {path[0], ':', '\\', 0};
    WCHAR device[512], fs[32];
    if (!QueryDosDeviceW(drive,device,512) || wcsncmp(device,L"\\Device\\HarddiskVolume",22) ||
        GetDriveTypeW(root) != DRIVE_FIXED) return NULL;
    HANDLE h = CreateFileW(root, DIR_ACCESS, FILE_SHARE_READ | FILE_SHARE_WRITE, NULL,
                           OPEN_EXISTING, FILE_FLAG_BACKUP_SEMANTICS | OPEN_LINK, NULL);
    if (h == INVALID_HANDLE_VALUE) return NULL;
    if (!GetVolumeInformationByHandleW(h,NULL,0,NULL,NULL,NULL,fs,32) ||
        wcscmp(fs,L"NTFS") || !regular(h,1)) goto fail;
    const WCHAR *part = path + 3, *end;
    while ((end = wcschr(part,L'\\')) != NULL) {
        size_t n = end-part;
        if (!n || n > 255 || end[-1] == '.' || end[-1] == ' ') goto fail;
        WCHAR leaf[256];
        memcpy(leaf,part,n*sizeof(WCHAR));
        leaf[n] = 0;
        HANDLE child = relative(h,leaf,DIR_ACCESS,FILE_SHARE_READ | FILE_SHARE_WRITE,
                                FILE_OPEN,FILE_DIRECTORY_FILE,NULL);
        if (!child) goto fail;
        CloseHandle(h);
        h = child;
        if (!regular(h,1)) goto fail;
        if (count && !identity(h,id)) goto fail;
        for (size_t i=0; i<count; i+=3) if (!memcmp(id,excluded+i,24)) goto fail;
        part = end+1;
    }
    if (!*part || !identity(h,id)) goto fail;
    return h;
fail:
    CloseHandle(h);
    return NULL;
}

static HANDLE parent(const WCHAR *path, uint64_t *id) { return walk_parent(path,id,NULL,0); }

int32_t arke_paste_parent(const WCHAR *path, const uint64_t *excluded, size_t count,
                          const uint64_t *proof, size_t n) {
    if (!count || count%3 || count > 4096*3 || n != 13) return 0;
    uint64_t id[3];
    HANDLE h = walk_parent(path,id,excluded,count);
    if (!h) return 0;
    CloseHandle(h);
    return !memcmp(id,proof,24);
}

static HANDLE zone_stream(HANDLE dir, const WCHAR *name, HANDLE file, int create, NTSTATUS *status) {
    WCHAR leaf[280];
    if (wcslen(name) > 255 || wcschr(name,L':')) return NULL;
    wcscpy(leaf,name);
    wcscat(leaf,L":Zone.Identifier");
    HANDLE stream = relative(dir,leaf,create ? GENERIC_WRITE : GENERIC_READ,
        FILE_SHARE_READ | FILE_SHARE_DELETE, create ? FILE_CREATE : FILE_OPEN,
        FILE_NON_DIRECTORY_FILE,status);
    if (stream) {
        uint64_t a[3], b[3];
        if (!identity(file,a) || !identity(stream,b) || memcmp(a,b,sizeof(a))) {
            CloseHandle(stream);
            return NULL;
        }
    }
    return stream;
}

static int zone(HANDLE dir, const WCHAR *leaf, HANDLE file) {
    NTSTATUS status = 0;
    HANDLE stream = zone_stream(dir,leaf,file,0,&status);
    if (!stream) return (ULONG)status == 0xc0000034UL ? 3 : 0; // STATUS_OBJECT_NAME_NOT_FOUND
    char buf[16385];
    DWORD n = 0;
    int ok = ReadFile(stream,buf,sizeof(buf)-1,&n,NULL);
    CloseHandle(stream);
    if (!ok || !n || n >= sizeof(buf)-1 || memchr(buf,0,n)) return 0;
    buf[n] = 0;
    char *ctx = NULL, *line = strtok_s(buf,"\r\n",&ctx);
    if (!line || _stricmp(line,"[ZoneTransfer]")) return 0;
    int result = 0;
    while ((line = strtok_s(NULL,"\r\n",&ctx))) {
        if (!_strnicmp(line,"ZoneId=",7)) {
            if (result || strlen(line)!=8 || line[7]<'0' || line[7]>'4') return 0;
            result = line[7]=='4' ? 4 : 3;
        } else if (_strnicmp(line,"HostUrl=",8) && _strnicmp(line,"ReferrerUrl=",12)) return 0;
    }
    return result;
}

// Capture the source, zone and parent identity in the same open operation.
int32_t arke_zip_read(const WCHAR *path, uint8_t *bytes, size_t n, uint64_t *proof, size_t words) {
    if (words != 4 || !n || n > 67108864) return 0;
    HANDLE dir = parent(path, proof);
    if (!dir) return 0;
    const WCHAR *leaf = wcsrchr(path,L'\\') + 1;
    HANDLE file = relative(dir,leaf,GENERIC_READ,FILE_SHARE_READ,FILE_OPEN,FILE_NON_DIRECTORY_FILE,NULL);
    int ok = 0;
    if (file) {
        LARGE_INTEGER size;
        DWORD read;
        ok = regular(file,0) && GetFileSizeEx(file,&size) && size.QuadPart == n &&
             (proof[3] = zone(dir,leaf,file)) && ReadFile(file,bytes,(DWORD)n,&read,NULL) && read == n;
        CloseHandle(file);
    }
    CloseHandle(dir);
    return ok;
}

uint64_t arke_zip_parent(const WCHAR *path, const uint64_t *proof, size_t words) {
    uint64_t id[3];
    if (words != 4) return 0;
    HANDLE dir = parent(path,id);
    if (dir && memcmp(id,proof,sizeof(id))) { CloseHandle(dir); return 0; }
    return (uintptr_t)dir;
}

uint64_t arke_zip_create(uint64_t parent_id, const WCHAR *leaf, int32_t directory) {
    if (!parent_id || wcschr(leaf,L':') || wcslen(leaf)>255) return 0;
    HANDLE h = relative((HANDLE)(uintptr_t)parent_id,leaf,
        directory ? DIR_ACCESS : (GENERIC_WRITE | DELETE | FILE_READ_ATTRIBUTES),
        directory ? FILE_SHARE_READ : 0,FILE_CREATE,
        directory ? FILE_DIRECTORY_FILE : FILE_NON_DIRECTORY_FILE,NULL);
    return (uintptr_t)h;
}

int32_t arke_zip_mark(uint64_t dir, const WCHAR *name, uint64_t file, uint64_t level) {
    if (level != 3 && level != 4) return 0;
    HANDLE h = (HANDLE)(uintptr_t)file;
    if (!regular(h,0)) return 0;
    HANDLE stream = zone_stream((HANDLE)(uintptr_t)dir,name,h,1,NULL);
    if (!stream) return 0;
    const char *tag = level == 4 ? "[ZoneTransfer]\r\nZoneId=4\r\n" : "[ZoneTransfer]\r\nZoneId=3\r\n";
    DWORD count;
    int ok = WriteFile(stream,tag,(DWORD)strlen(tag),&count,NULL) && count == strlen(tag);
    return CloseHandle(stream) && ok;
}

int32_t arke_zip_write(uint64_t file, const uint8_t *data, size_t len) {
    DWORD count = 0;
    if (!len || len > 65536) return 0;
    if (!WriteFile((HANDLE)(uintptr_t)file,data,(DWORD)len,&count,NULL)) {
        DWORD error = GetLastError();
        return (error == ERROR_DISK_FULL || error == ERROR_HANDLE_DISK_FULL) ? -2 : 0;
    }
    return count == len ? 1 : -1;
}

int32_t arke_zip_close(uint64_t value, int32_t discard) {
    HANDLE h = (HANDLE)(uintptr_t)value;
    FILE_DISPOSITION_INFO del = {TRUE};
    int ok = !discard || SetFileInformationByHandle(h,FileDispositionInfo,&del,sizeof(del));
    return CloseHandle(h) && ok;
}

int32_t arke_zip_directory(uint64_t value) { return regular((HANDLE)(uintptr_t)value,1); }

static int compare_names(const void *a, const void *b) {
    const WCHAR *x = *(const WCHAR *const *)a, *y = *(const WCHAR *const *)b;
    if (*x != *y) return (int)*x - (int)*y;
    int order = CompareStringOrdinal(x+1,-1,y+1,-1,TRUE);
    return order ? order - CSTR_EQUAL : 0;
}

// Each zero-terminated name is preceded by its parent node number.
int32_t arke_zip_unique(const WCHAR *data, size_t len, uint64_t count) {
    if (!count) return len == 0;
    if (count > 40000) return 0;
    const WCHAR **names = calloc(count,sizeof(*names));
    if (!names) return 0;
    int ok = 0;
    size_t pos = 0;
    for (size_t i=0;i<count;i++) {
        if (pos >= len) goto done;
        names[i] = data + pos++;
        while (pos < len && data[pos]) pos++;
        if (pos++ == len) goto done;
    }
    if (pos != len) goto done;
    qsort(names,count,sizeof(*names),compare_names);
    for (size_t i=1;i<count;i++) if (!compare_names(names+i-1,names+i)) goto done;
    ok = 1;
done:
    free(names);
    return ok;
}

NTSYSAPI NTSTATUS NTAPI NtQueryDirectoryFile(HANDLE, HANDLE, PIO_APC_ROUTINE, PVOID,
    PIO_STATUS_BLOCK, PVOID, ULONG, FILE_INFORMATION_CLASS, BOOLEAN, UNICODE_STRING *, BOOLEAN);

// Guarded local transfers reuse the same NTFS walk as archive extraction.
// proof[0..9] identifies the two parents and the item. The last three
// words are handles returned to the worker only for the current attempt.
#define PANE_WORDS 13
#define PANE_COLLISION 2
int32_t arke_pane_folder(const WCHAR *path, uint64_t *stamp, size_t n) {
    if (n != 3) return 0;
    HANDLE dir = parent(path,stamp);
    if (!dir) return 0;
    return CloseHandle(dir);
}

static int safe_leaf(const WCHAR *name) {
    size_t n = wcslen(name);
    return n && n <= 255 && !wcspbrk(name,L":\\/") && name[n-1]!=L'.' && name[n-1]!=L' ';
}

static HANDLE checked_input(HANDLE dir, const WCHAR *leaf, int moving, uint64_t *id, uint64_t *kind, uint64_t *size) {
    if (!safe_leaf(leaf)) return NULL;
    HANDLE h = relative(dir,leaf,moving ? DELETE | FILE_READ_ATTRIBUTES : GENERIC_READ,
                        FILE_SHARE_READ,FILE_OPEN,0,NULL);
    if (!h) return NULL;
    BY_HANDLE_FILE_INFORMATION attrs;
    if (!GetFileInformationByHandle(h,&attrs)) goto reject;
    int directory = !!(attrs.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY);
    // The pinned child's handle is used directly. Only a top-level
    // item needs an ID for the later confirmation check.
    if ((attrs.dwFileAttributes & FILE_ATTRIBUTE_REPARSE_POINT) ||
        (directory && !regular(h,1)) || (id && !identity(h,id)) ||
        (!directory && attrs.nNumberOfLinks != 1) ||
        (attrs.dwFileAttributes & (FILE_ATTRIBUTE_ENCRYPTED | FILE_ATTRIBUTE_OFFLINE))) goto reject;
    *kind = directory;
    if (size) *size = ((uint64_t)attrs.nFileSizeHigh << 32) | attrs.nFileSizeLow;
    return h;
reject:
    CloseHandle(h);
    return NULL;
}

// 0 captures identities without writes, 1 and 2 recheck before copying
// or moving. 3 captures clipboard items including siblings, 4 rechecks
// a duplicate for exclusive sibling creation only. Never relax moves.
int32_t arke_pane_open(const WCHAR *src, const WCHAR *dst, uint64_t *proof, size_t n, int32_t op) {
    if (n != PANE_WORDS || op < 0 || op > 4) return 0;
    uint64_t actual[10] = {0};
    HANDLE a = parent(src,actual), b = NULL, item = NULL;
    if (!a) return 0;
    item = checked_input(a,wcsrchr(src,L'\\')+1,op == 2,actual+6,actual+9,NULL);
    if (!item) goto fail;
    b = walk_parent(dst,actual+3,actual+6,actual[9] ? 3 : 0);
    if (!b || !safe_leaf(wcsrchr(dst,L'\\')+1)) goto fail;
    int same = !memcmp(actual,actual+3,24);
    if ((same && op < 3) || (!same && op == 4)) goto fail;
    if (!op || op == 3) {
        memcpy(proof,actual,sizeof(actual));
        CloseHandle(a); CloseHandle(b); CloseHandle(item);
        return 1;
    }
    if (memcmp(proof,actual,sizeof(actual))) goto fail;
    proof[10] = (uintptr_t)a;
    proof[11] = (uintptr_t)b;
    proof[12] = (uintptr_t)item;
    return 1;
fail:
    if (item) CloseHandle(item);
    if (b) CloseHandle(b);
    CloseHandle(a);
    return 0;
}

NTSYSAPI NTSTATUS NTAPI NtSetInformationFile(HANDLE, PIO_STATUS_BLOCK, PVOID, ULONG, FILE_INFORMATION_CLASS);

int32_t arke_pane_rename(uint64_t file, uint64_t parent_id, const WCHAR *name) {
    if (!safe_leaf(name)) return 0;
    size_t bytes = wcslen(name)*sizeof(WCHAR);
    FILE_RENAME_INFO *info = calloc(1,sizeof(*info)+bytes);
    if (!info) return 0;
    info->RootDirectory = (HANDLE)(uintptr_t)parent_id;
    info->FileNameLength = (DWORD)bytes;
    memcpy(info->FileName,name,bytes);
    IO_STATUS_BLOCK io;
    NTSTATUS status = NtSetInformationFile((HANDLE)(uintptr_t)file,&io,info,
        (ULONG)(sizeof(*info)+bytes),(FILE_INFORMATION_CLASS)10); // FileRenameInformation
    free(info);
    if (NT_SUCCESS(status)) return 1;
    return (ULONG)status == 0xc0000035UL ? PANE_COLLISION : 0;
}

// Returning an explicit collision lets Blood retry with its normal naming
// policy. Other failures never trigger a retry.
int32_t arke_pane_create(uint64_t parent_id, const WCHAR *leaf, int32_t directory,
                         uint64_t *out, size_t n) {
    if (n!=1 || !safe_leaf(leaf)) return 0;
    NTSTATUS status = 0;
    HANDLE h = relative((HANDLE)(uintptr_t)parent_id,leaf,
        directory ? DIR_ACCESS : (GENERIC_WRITE | DELETE | FILE_READ_ATTRIBUTES),
        directory ? FILE_SHARE_READ : 0,FILE_CREATE,
        directory ? FILE_DIRECTORY_FILE : FILE_NON_DIRECTORY_FILE,&status);
    if (!h) return (ULONG)status == 0xc0000035UL ? PANE_COLLISION : 0;
    *out = (uintptr_t)h;
    return 1;
}

int32_t arke_pane_child(uint64_t dir, const WCHAR *name, uint64_t *out, size_t n) {
    if (n != 3) return 0;
    HANDLE h = checked_input((HANDLE)(uintptr_t)dir,name,0,NULL,out+1,out+2);
    if (!h) return 0;
    out[0] = (uintptr_t)h;
    return 1;
}

NTSYSAPI NTSTATUS NTAPI NtQueryInformationFile(HANDLE, PIO_STATUS_BLOCK, PVOID,
    ULONG, FILE_INFORMATION_CLASS);

// Read-only member proof for ZIP creation. Reopen relative to the pinned
// parent on every pass and retain the handle while reading this member.
uint64_t arke_pack_open(uint64_t parent_id, const WCHAR *leaf, uint64_t *proof, size_t count) {
    if (!parent_id || count!=8) return 0;
    HANDLE dir=(HANDLE)(uintptr_t)parent_id;
    HANDLE h=checked_input(dir,leaf,0,proof,proof+3,proof+4);
    if (!h) return 0;
    FILE_BASIC_INFO info;
    if (!GetFileInformationByHandleEx(h,FileBasicInfo,&info,sizeof(info)) ||
        (info.FileAttributes & (0x40000 | 0x400000))) goto fail;
    proof[5]=(uint64_t)info.ChangeTime.QuadPart;
    proof[6]=(uint64_t)info.LastWriteTime.QuadPart;
    proof[7]=3;
    if (proof[3]) proof[4]=0;
    // NTFS directories may have no streams. Use the actual returned
    // length to distinguish this from a failed or partial enumeration.
    uint64_t data[2048];
    IO_STATUS_BLOCK io;
    NTSTATUS status=NtQueryInformationFile(h,&io,data,sizeof(data),(FILE_INFORMATION_CLASS)22);
    if (!NT_SUCCESS(status) || io.Information>sizeof(data)) goto fail;
    size_t pos=0, remaining=io.Information;
    while (remaining) {
        size_t head=offsetof(FILE_STREAM_INFO,StreamName);
        if (remaining<head) goto fail;
        FILE_STREAM_INFO *entry=(FILE_STREAM_INFO*)((BYTE*)data+pos);
        size_t n=entry->StreamNameLength;
        if (n>remaining-head) goto fail;
        if (n==44 && !_wcsnicmp(entry->StreamName,L":Zone.Identifier:$DATA",22)) {
            int level=zone(dir,leaf,h);
            if (!level) goto fail;
            proof[7]=level;
        } else if (n!=14 || wcsncmp(entry->StreamName,L"::$DATA",7)) goto fail;
        size_t next=entry->NextEntryOffset;
        if (!next) break;
        if (next<head+n || next>=remaining || (next&7)) goto fail;
        pos+=next;
        remaining-=next;
    }
    return (uintptr_t)h;
fail:
    CloseHandle(h);
    return 0;
}

int32_t arke_pack_free(uint64_t parent_id, const WCHAR *leaf) {
    if (!parent_id || !safe_leaf(leaf)) return -1;
    NTSTATUS status=0;
    HANDLE h=relative((HANDLE)(uintptr_t)parent_id,leaf,FILE_READ_ATTRIBUTES,
        FILE_SHARE_READ|FILE_SHARE_WRITE|FILE_SHARE_DELETE,FILE_OPEN,0,&status);
    if (h) { CloseHandle(h); return 0; }
    if ((ULONG)status==0xc0000034UL) return 1; // STATUS_OBJECT_NAME_NOT_FOUND
    if ((ULONG)status==0xc0000043UL) return 0; // STATUS_SHARING_VIOLATION
    return -1;
}

int32_t arke_pack_flush(uint64_t parent_id, const WCHAR *leaf, uint64_t file, uint64_t length, uint64_t level) {
    HANDLE h=(HANDLE)(uintptr_t)file;
    LARGE_INTEGER actual;
    if (!h || !safe_leaf(leaf) || !regular(h,0) || !GetFileSizeEx(h,&actual) ||
        (uint64_t)actual.QuadPart!=length || !FlushFileBuffers(h)) return 0;
    HANDLE stream=zone_stream((HANDLE)(uintptr_t)parent_id,leaf,h,0,NULL);
    if (!stream) return 0;
    const char *tag=level==4 ? "[ZoneTransfer]\r\nZoneId=4\r\n" : "[ZoneTransfer]\r\nZoneId=3\r\n";
    char buf[64];
    DWORD got=0;
    int ok=ReadFile(stream,buf,sizeof(buf),&got,NULL) && got==strlen(tag) && !memcmp(buf,tag,got);
    return CloseHandle(stream) && ok;
}

// A fresh directory handle has a private enumeration cursor.
int32_t arke_pane_next(uint64_t dir, WCHAR *out, size_t n) {
    if (n != 256) return -1;
    uint64_t buf[128];
    for (;;) {
        IO_STATUS_BLOCK io;
        NTSTATUS status = NtQueryDirectoryFile((HANDLE)(uintptr_t)dir,NULL,NULL,NULL,
            &io,buf,sizeof(buf),(FILE_INFORMATION_CLASS)12,TRUE,NULL,FALSE);
        if ((ULONG)status == 0x80000006UL) return 0;
        if (!NT_SUCCESS(status) || io.Information < 12) return -1;
        DWORD bytes;
        memcpy(&bytes,(BYTE*)buf+8,4);
        if (bytes < 2 || bytes%2 || bytes > 510 || 12+bytes > io.Information) return -1;
        memcpy(out,(BYTE*)buf+12,bytes);
        out[bytes/2] = 0;
        if (wcscmp(out,L".") && wcscmp(out,L"..")) return (int32_t)(bytes/2);
    }
}

int32_t arke_pane_chunk(uint64_t src, uint64_t dst, uint8_t *buf, size_t n) {
    if (n!=8192 && n!=262144) return -1;
    DWORD got, written;
    if (!ReadFile((HANDLE)(uintptr_t)src,buf,(DWORD)n,&got,NULL)) return -1;
    if (!got) return 0;
    return WriteFile((HANDLE)(uintptr_t)dst,buf,got,&written,NULL) && written==got ? (int32_t)written : -1;
}

// Preserve the download marker byte-for-byte. Refuse files with unhandled
// alternate streams rather than silently dropping data.
int32_t arke_pane_streams(uint64_t src, uint64_t dst, uint64_t a, uint64_t b,
                           const WCHAR *from, const WCHAR *to) {
    HANDLE source = (HANDLE)(uintptr_t)src, target = (HANDLE)(uintptr_t)dst;
    uint64_t buf[2048];
    if (!GetFileInformationByHandleEx(source,FileStreamInfo,buf,sizeof(buf))) return 0;
    FILE_STREAM_INFO *info = (FILE_STREAM_INFO*)buf;
    int marker = 0;
    for (;;) {
        size_t len = info->StreamNameLength/2;
        if (len == 22 && !_wcsnicmp(info->StreamName,L":Zone.Identifier:$DATA",len)) marker = 1;
        else if (len != 7 || wcsncmp(info->StreamName,L"::$DATA",7)) return 0;
        if (!info->NextEntryOffset) break;
        info = (FILE_STREAM_INFO*)((BYTE*)info+info->NextEntryOffset);
    }
    if (!marker) return 1;
    HANDLE in = zone_stream((HANDLE)(uintptr_t)a,from,source,0,NULL);
    if (!in) return 0;
    HANDLE out = zone_stream((HANDLE)(uintptr_t)b,to,target,1,NULL);
    DWORD got, written;
    LARGE_INTEGER size;
    int ok = out && GetFileSizeEx(in,&size) && size.QuadPart <= sizeof(buf) &&
             ReadFile(in,buf,sizeof(buf),&got,NULL) && got==size.QuadPart &&
             WriteFile(out,buf,got,&written,NULL) && got==written;
    if (out) CloseHandle(out);
    CloseHandle(in);
    return ok;
}

// Profile transactions use the same local NTFS walk as pane transfers.
static int exact_path(HANDLE h, const WCHAR *path);
// The private test desktop cannot fall back to the signed-in user's data.
int32_t arke_profile_path(WCHAR *out, size_t capacity) {
    WCHAR desktop[256];
    DWORD needed=0;
    if (capacity!=32768 || !GetUserObjectInformationW(GetThreadDesktop(GetCurrentThreadId()),
            UOI_NAME,desktop,sizeof(desktop),&needed)) return -1;
    if (!wcsncmp(desktop,L"ArkeTest-",9)) {
        DWORD length=GetEnvironmentVariableW(L"ARKE_BLOOD_TEST_ROOT",out,(DWORD)capacity);
        if (!length || length>=capacity-20) return -1;
        const WCHAR *part=wcsrchr(out,L'\\');
        if (!part || wcsncmp(part+1,L"ArkePreferences-",16) || !part[17]) return -1;
        uint64_t stamp[3];
        wcscat(out,L"\\ArkeBlood");
        HANDLE h=parent(out,stamp);
        out[length]=0;
        if (!h) return -1;
        int safe=exact_path(h,out);
        CloseHandle(h);
        return safe ? (int32_t)length : -1;
    }
    if (GetEnvironmentVariableW(L"ARKE_BLOOD_TEST_ROOT",NULL,0)) return -1;
    PWSTR local=NULL;
    HRESULT hr=SHGetKnownFolderPath(&FOLDERID_LocalAppData,KF_FLAG_DONT_VERIFY,NULL,&local);
    size_t length=SUCCEEDED(hr) && local ? wcslen(local) : 0;
    if (length && length<capacity) memcpy(out,local,length*sizeof(WCHAR));
    CoTaskMemFree(local);
    return length<capacity ? (int32_t)length : 0;
}

int32_t arke_ui_locale(WCHAR *out,size_t count) {
    if (count < LOCALE_NAME_MAX_LENGTH) return 0;
    int n=LCIDToLocaleName(MAKELCID(GetUserDefaultUILanguage(),SORT_DEFAULT),
                           out,LOCALE_NAME_MAX_LENGTH,0);
    return n>1 ? n-1 : 0;
}

// The base is the known LocalAppData directory or an isolated fixture.
#define PROFILE_BYTES 262144
static int exact_path(HANDLE h, const WCHAR *path) {
    DWORD length = GetFinalPathNameByHandleW(h,NULL,0,FILE_NAME_NORMALIZED);
    if (!length || length > 32768) return 0;
    WCHAR *name = calloc(length,sizeof(WCHAR));
    if (!name) return 0;
    DWORD got = GetFinalPathNameByHandleW(h,name,length,FILE_NAME_NORMALIZED);
    int ok = got > 4 && got < length && !wcsncmp(name,L"\\\\?\\",4) &&
        CompareStringOrdinal(name+4,-1,path,-1,TRUE)==CSTR_EQUAL;
    free(name);
    return ok;
}

// The index lives beside the preferences directory. Require the exact
// protected user-only ACL even on reopen. Never repair a pre-existing ACL.
static int cache_private(HANDLE dir, PSID user, BYTE inheritance) {
    PSECURITY_DESCRIPTOR descriptor=NULL;
    PSID owner=NULL;
    PACL acl=NULL;
    SECURITY_DESCRIPTOR_CONTROL control=0;
    DWORD revision=0;
    ACCESS_ALLOWED_ACE *ace=NULL;
    DWORD error=GetSecurityInfo(dir,SE_FILE_OBJECT,OWNER_SECURITY_INFORMATION|DACL_SECURITY_INFORMATION,
                                &owner,NULL,&acl,NULL,&descriptor);
    int ok=error==ERROR_SUCCESS && owner && EqualSid(owner,user) &&
        GetSecurityDescriptorControl(descriptor,&control,&revision) && (control&SE_DACL_PROTECTED) &&
        acl && IsValidAcl(acl) && acl->AceCount==1 && GetAce(acl,0,(void **)&ace) &&
        ace->Header.AceType==ACCESS_ALLOWED_ACE_TYPE &&
        ace->Header.AceFlags==inheritance &&
        ace->Mask==FILE_ALL_ACCESS && EqualSid(&ace->SidStart,user);
    if (descriptor) LocalFree(descriptor);
    return ok;
}

static TOKEN_USER *cache_user(void) {
    HANDLE token=NULL;
    DWORD size=0;
    TOKEN_USER *user=NULL;
    if (!OpenProcessToken(GetCurrentProcess(),TOKEN_QUERY,&token)) return NULL;
    GetTokenInformation(token,TokenUser,NULL,0,&size);
    if (size && size<=65536 && (user=malloc(size)) && !GetTokenInformation(token,TokenUser,user,size,&size)) {
        free(user);
        user=NULL;
    }
    CloseHandle(token);
    return user;
}

static int cache_descriptor(SECURITY_DESCRIPTOR *descriptor, PSID user, BYTE inheritance,
                            PACL acl, DWORD capacity) {
    return InitializeAcl(acl,capacity,ACL_REVISION) &&
        AddAccessAllowedAceEx(acl,ACL_REVISION,inheritance,FILE_ALL_ACCESS,user) &&
        InitializeSecurityDescriptor(descriptor,SECURITY_DESCRIPTOR_REVISION) &&
        SetSecurityDescriptorOwner(descriptor,user,FALSE) &&
        SetSecurityDescriptorDacl(descriptor,TRUE,acl,FALSE) &&
        SetSecurityDescriptorControl(descriptor,SE_DACL_PROTECTED,SE_DACL_PROTECTED);
}

#define CACHE_INHERIT (OBJECT_INHERIT_ACE|CONTAINER_INHERIT_ACE)
// 0 unavailable, 1 writer, 2 reader, 3 not configured. Only explicit
// enrollment (mode 1) may create the directory. Mode 2 tries takeover.
int32_t arke_cache_open(const WCHAR *base, int32_t mode, uint64_t *handles, size_t count) {
    if (!base || mode<0 || mode>2 || count!=2 || handles[0] || handles[1]) return 0;
    const WCHAR leaf[]=L"ArkeBloodIndex-v1";
    size_t n=wcslen(base);
    if (n<4 || n>32700 || base[n-1]==L'\\') return 0;
    WCHAR *path=calloc(n+32,sizeof(WCHAR));
    if (!path) return 0;
    memcpy(path,base,n*sizeof(WCHAR));
    path[n]=L'\\';
    memcpy(path+n+1,leaf,sizeof(leaf));
    uint64_t ids[3];
    HANDLE root=parent(path,ids), dir=NULL, lock=NULL;
    int result=0;
    NTSTATUS status=0;
    TOKEN_USER *user=cache_user();
    SECURITY_DESCRIPTOR descriptor;
    DWORD buffer[128];
    PACL acl=(PACL)buffer;
    if (!root || !exact_path(root,base) || !user ||
        !cache_descriptor(&descriptor,user->User.Sid,CACHE_INHERIT,acl,sizeof(buffer))) goto done;
    dir=relative_sd(root,leaf,DIR_ACCESS|FILE_LIST_DIRECTORY|READ_CONTROL,
                    FILE_SHARE_READ|FILE_SHARE_WRITE,mode==1 ? FILE_OPEN_IF : FILE_OPEN,
                    FILE_DIRECTORY_FILE,&status,mode==1 ? &descriptor : NULL);
    if (!dir) {
        if (mode!=1 && (ULONG)status==0xc0000034UL) result=3;
        goto done;
    }
    if (!regular(dir,1) || !exact_path(dir,path) || !cache_private(dir,user->User.Sid,CACHE_INHERIT)) goto done;
    if (mode) {
        lock=relative(dir,L"writer.lock",DELETE,0,FILE_CREATE,
                      FILE_NON_DIRECTORY_FILE|FILE_DELETE_ON_CLOSE,&status);
        if (!lock && (ULONG)status!=0xc0000035UL && (ULONG)status!=0xc0000043UL &&
            (ULONG)status!=0xc0000056UL) goto done;
    }
    handles[0]=(uintptr_t)dir;
    handles[1]=(uintptr_t)lock;
    result=lock ? 1 : 2;
    dir=NULL;
done:
    if (dir) CloseHandle(dir);
    if (root) CloseHandle(root);
    free(user);
    free(path);
    return result;
}

int32_t arke_cache_close(uint64_t *handles, size_t count) {
    if (count!=2 || !handles[0]) return 0;
    int ok=!handles[1] || CloseHandle((HANDLE)(uintptr_t)handles[1]);
    if (!CloseHandle((HANDLE)(uintptr_t)handles[0])) ok=0;
    handles[0]=handles[1]=0;
    return ok;
}

// Fixed little-endian v1 header. The CRC detects damaged bytes, and access
// control and live file IDs are checked independently of this checksum.
// IEEE CRC-32, shared by location documents and snapshot frames. Each
// successive slice includes one more zero byte after the input byte.
static INIT_ONCE crc_once=INIT_ONCE_STATIC_INIT;
static uint32_t crc_slice[8][256];

static BOOL CALLBACK init_crc(PINIT_ONCE once, PVOID param, PVOID *context) {
    (void)once; (void)param; (void)context;
    for (unsigned i=0;i<256;i++) {
        uint32_t value=i;
        for (int slice=0;slice<8;slice++) {
            for (int bit=0;bit<8;bit++)
                value=(value>>1)^((value&1)?0xedb88320u:0);
            crc_slice[slice][i]=value;
        }
    }
    return TRUE;
}

static uint32_t cache_crc(const uint8_t *data, size_t count) {
    InitOnceExecuteOnce(&crc_once,init_crc,NULL,NULL);
    uint32_t crc=0xffffffffu;
    while (count>=8) {
        uint32_t first;
        memcpy(&first,data,4); // Windows targets are little endian.
        first^=crc;
        crc=crc_slice[7][first&255]^crc_slice[6][(first>>8)&255]^
            crc_slice[5][(first>>16)&255]^crc_slice[4][first>>24]^
            crc_slice[3][data[4]]^crc_slice[2][data[5]]^
            crc_slice[1][data[6]]^crc_slice[0][data[7]];
        data+=8;
        count-=8;
    }
    for (size_t i=0;i<count;i++) crc=crc_slice[0][(crc^data[i])&255]^(crc>>8);
    return ~crc;
}

#define INDEX_DOCUMENT_BYTES 2097152
// Positive length on success. -1 unsafe or corrupt, -2 absent, -3 stale,
// -4 publication/cleanup uncertain. Only a locked writer may publish.
int32_t arke_cache_document(const uint64_t *handles, size_t count, uint8_t *bytes, size_t capacity,
                            const uint8_t *expected, size_t prior, const uint8_t *next, size_t length) {
    if (count!=2 || !handles[0] || (length && !handles[1]) || capacity!=INDEX_DOCUMENT_BYTES ||
        length>capacity || prior>capacity) return -1;
    HANDLE dir=(HANDLE)(uintptr_t)handles[0], old=NULL, stage=NULL;
    TOKEN_USER *user=cache_user();
    int32_t result=-1;
    NTSTATUS status=0;
    const WCHAR dest[]=L"locations.v1";
    DWORD done=0;
    uint32_t header[3]={0x31494241,0,0};
    if (!user || !regular(dir,1) || !cache_private(dir,user->User.Sid,CACHE_INHERIT)) goto done;
    old=relative(dir,dest,GENERIC_READ,FILE_SHARE_READ|FILE_SHARE_DELETE,
                 FILE_OPEN,FILE_NON_DIRECTORY_FILE|0x00400000,&status);
    if (old) {
        BY_HANDLE_FILE_INFORMATION info;
        if (!regular(old,0) || !cache_private(old,user->User.Sid,0) ||
            !GetFileInformationByHandle(old,&info) || info.nNumberOfLinks!=1 || info.nFileSizeHigh ||
            (info.dwFileAttributes & (FILE_ATTRIBUTE_OFFLINE|FILE_ATTRIBUTE_RECALL_ON_OPEN|
             FILE_ATTRIBUTE_RECALL_ON_DATA_ACCESS)) ||
            !ReadFile(old,header,sizeof(header),&done,NULL) || done!=sizeof(header) ||
            header[0]!=0x31494241 || !header[1] || header[1]>capacity ||
            info.nFileSizeLow!=sizeof(header)+header[1] ||
            !ReadFile(old,bytes,header[1],&done,NULL) || done!=header[1] ||
            cache_crc(bytes,done)!=header[2]) goto done;
        if (!length) { result=(int32_t)done; goto done; }
        if (prior!=done || memcmp(expected,bytes,done)) { result=-3; goto done; }
    } else {
        if ((ULONG)status!=0xc0000034UL) goto done;
        if (!length) { result=-2; goto done; }
        if (prior) { result=-3; goto done; }
    }
    SECURITY_DESCRIPTOR descriptor;
    DWORD acl[128];
    if (!cache_descriptor(&descriptor,user->User.Sid,0,(PACL)acl,sizeof(acl))) goto done;
    WCHAR leaf[80];
    swprintf(leaf,80,L"locations-%lu-%llu.tmp",GetCurrentProcessId(),GetTickCount64());
    stage=relative_sd(dir,leaf,GENERIC_WRITE|FILE_READ_ATTRIBUTES|READ_CONTROL|DELETE,0,FILE_CREATE,
                      FILE_NON_DIRECTORY_FILE,NULL,&descriptor);
    header[1]=(uint32_t)length;
    header[2]=cache_crc(next,length);
    if (!stage || !regular(stage,0) || !cache_private(stage,user->User.Sid,0) ||
        !WriteFile(stage,header,sizeof(header),&done,NULL) || done!=sizeof(header) ||
        !WriteFile(stage,next,(DWORD)length,&done,NULL) || done!=length || !FlushFileBuffers(stage))
        goto done;
    FILE_RENAME_INFO *rename=calloc(1,sizeof(*rename)+sizeof(dest));
    if (!rename) goto done;
    rename->RootDirectory=dir;
    rename->ReplaceIfExists=old!=NULL;
    rename->FileNameLength=sizeof(dest)-sizeof(WCHAR);
    memcpy(rename->FileName,dest,sizeof(dest));
    if (old) { CloseHandle(old); old=NULL; }
    IO_STATUS_BLOCK io;
    status=NtSetInformationFile(stage,&io,rename,(ULONG)(sizeof(*rename)+sizeof(dest)),(FILE_INFORMATION_CLASS)10);
    free(rename);
    if (NT_SUCCESS(status)) {
        result=CloseHandle(stage) ? (int32_t)length : -4;
        stage=NULL;
    }
done:
    if (stage && !arke_zip_close((uintptr_t)stage,1)) result=-4;
    if (old) CloseHandle(old);
    free(user);
    return result;
}

// An enrollment owns at most one published snapshot and one staging file.
// Reserve 60 MiB per file across 16 active or retired slots. No path or
// filename is supplied by the caller.
#define SNAPSHOT_LIMIT (60ULL*1024*1024)
static void snapshot_name(WCHAR *out, uint64_t id, int stage) {
    swprintf(out,64,L"index-%016llx.%ls",(unsigned long long)id,stage ? L"part" : L"bin");
}

static int snapshot_private(HANDLE file, PSID user) {
    BY_HANDLE_FILE_INFORMATION info;
    return regular(file,0) && cache_private(file,user,0) &&
        GetFileInformationByHandle(file,&info) && info.nNumberOfLinks==1 &&
        !(info.dwFileAttributes & (FILE_ATTRIBUTE_OFFLINE|FILE_ATTRIBUTE_RECALL_ON_OPEN|
            FILE_ATTRIBUTE_RECALL_ON_DATA_ACCESS));
}

uint64_t arke_snapshot_open(const uint64_t *handles, size_t count, uint64_t id, int32_t writing) {
    if (count!=2 || !handles[0] || !id || (writing && !handles[1])) return 0;
    HANDLE dir=(HANDLE)(uintptr_t)handles[0], file=NULL;
    TOKEN_USER *user=cache_user();
    SECURITY_DESCRIPTOR descriptor;
    DWORD acl[128];
    WCHAR leaf[64];
    snapshot_name(leaf,id,writing);
    if (!user || !regular(dir,1) || !cache_private(dir,user->User.Sid,CACHE_INHERIT)) goto done;
    if (writing) {
        if (!cache_descriptor(&descriptor,user->User.Sid,0,(PACL)acl,sizeof(acl))) goto done;
        file=relative_sd(dir,leaf,GENERIC_WRITE|FILE_READ_ATTRIBUTES|READ_CONTROL|DELETE,
                         0,FILE_CREATE,FILE_NON_DIRECTORY_FILE,NULL,&descriptor);
    } else {
        file=relative(dir,leaf,GENERIC_READ,FILE_SHARE_READ|FILE_SHARE_DELETE,
                      FILE_OPEN,FILE_NON_DIRECTORY_FILE|0x00400000,NULL);
    }
    LARGE_INTEGER size;
    if (file && (!snapshot_private(file,user->User.Sid) || !GetFileSizeEx(file,&size) ||
                 size.QuadPart<0 || (uint64_t)size.QuadPart>SNAPSHOT_LIMIT)) {
        arke_zip_close((uintptr_t)file,writing);
        file=NULL;
    }
done:
    free(user);
    return (uintptr_t)file;
}

// Remove only a privately owned, single-link file with a valid snapshot
// header for this enrollment. An exclusive open prevents acknowledging
// cleanup while another window still holds the old file.
int32_t arke_snapshot_purge(const uint64_t *handles, size_t count, uint64_t id, int32_t staging) {
    if (count!=2 || !handles[0] || !handles[1] || !id) return 0;
    HANDLE dir=(HANDLE)(uintptr_t)handles[0];
    WCHAR leaf[64];
    snapshot_name(leaf,id,staging);
    TOKEN_USER *user=cache_user();
    NTSTATUS status=0;
    int ok=0;
    if (!user || !cache_private(dir,user->User.Sid,CACHE_INHERIT)) goto done;
    HANDLE file=relative(dir,leaf,GENERIC_READ|DELETE,0,FILE_OPEN,FILE_NON_DIRECTORY_FILE|0x00400000,&status);
    if (!file) {
        ok=(ULONG)status==0xc0000034UL;
        goto done;
    }
    uint32_t header[2];
    DWORD got=0;
    uint64_t *intro=NULL;
    int match=snapshot_private(file,user->User.Sid) &&
        ReadFile(file,header,sizeof(header),&got,NULL) && got==sizeof(header) &&
        header[0]>=68 && header[0]<=262144 && (intro=malloc(header[0])) &&
        ReadFile(file,intro,header[0],&got,NULL) && got==header[0] && cache_crc((uint8_t*)intro,got)==header[1] &&
        intro[0]==0 && !memcmp(intro+1,"ARKEIDX1",8) && intro[2]==id;
    free(intro);
    ok=arke_zip_close((uintptr_t)file,match) && match;
done:
    free(user);
    return ok;
}

uint32_t arke_snapshot_crc(const uint8_t *bytes, size_t size) {
    return cache_crc(bytes,size);
}

int32_t arke_snapshot_read(uint64_t value, uint8_t *bytes, size_t size) {
    DWORD got=0;
    if (!value || size>262144 || !ReadFile((HANDLE)(uintptr_t)value,bytes,(DWORD)size,&got,NULL)) return -1;
    return (int32_t)got;
}

int32_t arke_snapshot_write(uint64_t value, const uint8_t *bytes, size_t size) {
    HANDLE file=(HANDLE)(uintptr_t)value;
    DWORD sent=0;
    LARGE_INTEGER length;
    return value && size && size<=262144 && GetFileSizeEx(file,&length) &&
        (uint64_t)length.QuadPart<=SNAPSHOT_LIMIT-size &&
        WriteFile(file,bytes,(DWORD)size,&sent,NULL) && sent==size;
}

// The flushed snapshot contains its own manifest. A single rename switches
// it into view. Readers holding the old file must finish before replacement
// on systems that do not allow replacement of a shared destination.
int32_t arke_snapshot_publish(const uint64_t *handles, size_t count, uint64_t id, uint64_t value) {
    if (!value || count!=2 || !handles[0] || !handles[1] || !id) return 0;
    HANDLE dir=(HANDLE)(uintptr_t)handles[0], stage=(HANDLE)(uintptr_t)value;
    TOKEN_USER *user=cache_user();
    WCHAR leaf[64];
    snapshot_name(leaf,id,0);
    int ok=0;
    NTSTATUS status=0;
    if (!user || !cache_private(dir,user->User.Sid,CACHE_INHERIT) ||
        !snapshot_private(stage,user->User.Sid) || FlushFileBuffers(stage)==FALSE) goto done;
    HANDLE old=relative(dir,leaf,GENERIC_READ,FILE_SHARE_READ|FILE_SHARE_DELETE,
                        FILE_OPEN,FILE_NON_DIRECTORY_FILE|0x00400000,&status);
    if (old) {
        int safe=snapshot_private(old,user->User.Sid);
        CloseHandle(old);
        if (!safe) goto done;
    } else if ((ULONG)status!=0xc0000034UL) goto done;
    FILE_RENAME_INFO *rename=calloc(1,sizeof(*rename)+sizeof(leaf));
    if (!rename) goto done;
    rename->RootDirectory=dir;
    rename->ReplaceIfExists=old!=NULL;
    rename->FileNameLength=(DWORD)(wcslen(leaf)*sizeof(WCHAR));
    memcpy(rename->FileName,leaf,rename->FileNameLength);
    IO_STATUS_BLOCK io;
    status = NtSetInformationFile(stage,&io,rename,(ULONG)(sizeof(*rename)+sizeof(leaf)),(FILE_INFORMATION_CLASS)10);
    free(rename);
    ok=NT_SUCCESS(status);
done:
    free(user);
    return ok;
}

// One bounded enumeration buffer per open level. Only directory handles
// are opened. File ID, size and flags come from the parent enumeration.
typedef struct {
    HANDLE directory;
    DWORD offset;
    uint64_t buffer[2048];
} IndexCursor;

#define INDEX_SKIP_ATTRIBUTES (FILE_ATTRIBUTE_OFFLINE|FILE_ATTRIBUTE_REPARSE_POINT| \
    FILE_ATTRIBUTE_RECALL_ON_OPEN|FILE_ATTRIBUTE_RECALL_ON_DATA_ACCESS)

uint64_t arke_index_dir(uint64_t parent_id, const WCHAR *name, const uint64_t *expected, size_t count) {
    if (!name || count!=3) return 0;
    uint64_t id[3]={0};
    IndexCursor *outer=(IndexCursor*)(uintptr_t)parent_id;
    HANDLE base=outer ? outer->directory : parent(name,id);
    if (!base) return 0;
    const WCHAR *leaf=outer ? name : wcsrchr(name,L'\\');
    if (!outer && leaf) leaf++;
    HANDLE h=leaf ? relative(base,leaf,DIR_ACCESS|FILE_LIST_DIRECTORY,FILE_SHARE_READ|FILE_SHARE_WRITE,
                             FILE_OPEN,0x00400000,NULL) : NULL;
    if (!outer) CloseHandle(base);
    if (!h) return 0;
    IndexCursor *cursor=NULL;
    FILE_ATTRIBUTE_TAG_INFO info;
    if (regular(h,1) && GetFileInformationByHandleEx(h,FileAttributeTagInfo,&info,sizeof(info)) &&
        !(info.FileAttributes&INDEX_SKIP_ATTRIBUTES) && identity(h,id) &&
        !memcmp(id,expected,sizeof(id)) && (outer || exact_path(h,name))) {
        cursor=calloc(1,sizeof(*cursor));
        if (cursor) cursor->directory=h;
    }
    if (!cursor) CloseHandle(h);
    return (uintptr_t)cursor;
}

int32_t arke_index_end(uint64_t value) {
    IndexCursor *cursor=(IndexCursor*)(uintptr_t)value;
    if (!cursor) return 0;
    int ok=CloseHandle(cursor->directory);
    free(cursor);
    return ok;
}

int32_t arke_index_pressure(void) {
    MEMORYSTATUSEX memory={0};
    SYSTEM_POWER_STATUS power;
    memory.dwLength=sizeof(memory);
    if (!GlobalMemoryStatusEx(&memory) || memory.dwMemoryLoad>=90 ||
        memory.ullAvailPhys<256ULL*1024*1024) return 1;
    if (GetSystemPowerStatus(&power) && power.ACLineStatus==0 &&
        (power.SystemStatusFlag || (power.BatteryFlag!=255 && (power.BatteryFlag&6)))) return 1;
    return 0;
}

// The first implementation treats any event as a full repair. Attach to
// the verified directory before walking it. Never retain event names.
typedef struct {
    HANDLE directory;
    OVERLAPPED operation;
    DWORD buffer[8192];
} IndexWatch;

static int index_arm(IndexWatch *watch) {
    HANDLE event=watch->operation.hEvent;
    ZeroMemory(&watch->operation,sizeof(watch->operation));
    watch->operation.hEvent=event;
    return ResetEvent(event) && ReadDirectoryChangesW(watch->directory,watch->buffer,
        sizeof(watch->buffer),TRUE,FILE_NOTIFY_CHANGE_FILE_NAME|FILE_NOTIFY_CHANGE_DIR_NAME|
        FILE_NOTIFY_CHANGE_ATTRIBUTES|FILE_NOTIFY_CHANGE_SIZE|FILE_NOTIFY_CHANGE_LAST_WRITE|
        FILE_NOTIFY_CHANGE_SECURITY,NULL,&watch->operation,NULL);
}

uint64_t arke_index_watch(const WCHAR *name, const uint64_t *expected, size_t count) {
    if (!name || count!=3) return 0;
    uint64_t id[3]={0};
    HANDLE base=parent(name,id);
    if (!base) return 0;
    const WCHAR *leaf=wcsrchr(name,L'\\');
    // Open asynchronously relative to the verified parent. No link
    // traversal, backup privileges or long-lived rename exclusion.
    HANDLE dir=leaf ? relative_mode(base,leaf+1,DIR_ACCESS|FILE_LIST_DIRECTORY,
        FILE_SHARE_READ|FILE_SHARE_WRITE|FILE_SHARE_DELETE,FILE_OPEN,0x00400000,NULL,NULL) : NULL;
    CloseHandle(base);
    if (!dir) return 0;
    IndexWatch *watch=NULL;
    FILE_ATTRIBUTE_TAG_INFO info;
    if (regular(dir,1) && GetFileInformationByHandleEx(dir,FileAttributeTagInfo,&info,sizeof(info)) &&
        !(info.FileAttributes&INDEX_SKIP_ATTRIBUTES) && identity(dir,id) &&
        !memcmp(id,expected,sizeof(id)) && exact_path(dir,name))
        watch=calloc(1,sizeof(*watch));
    if (watch) {
        watch->directory=dir;
        watch->operation.hEvent=CreateEventW(NULL,TRUE,FALSE,NULL);
        if (watch->operation.hEvent) {
            if (index_arm(watch)) return (uintptr_t)watch;
            CloseHandle(watch->operation.hEvent);
        }
        free(watch);
    }
    CloseHandle(dir);
    return 0;
}

// 0 unchanged, 1 changed, 2 overflow, -1 lost watch.
int32_t arke_index_poll(uint64_t value) {
    IndexWatch *watch=(IndexWatch*)(uintptr_t)value;
    if (!watch) return -1;
    DWORD bytes=0;
    if (!GetOverlappedResult(watch->directory,&watch->operation,&bytes,FALSE))
        return GetLastError()==ERROR_IO_INCOMPLETE ? 0 : -1;
    if (!index_arm(watch)) return -1;
    return bytes ? 1 : 2;
}

void arke_index_unwatch(uint64_t value) {
    IndexWatch *watch=(IndexWatch*)(uintptr_t)value;
    if (!watch) return;
    DWORD bytes=0;
    CancelIoEx(watch->directory,&watch->operation);
    GetOverlappedResult(watch->directory,&watch->operation,&bytes,TRUE);
    CloseHandle(watch->operation.hEvent);
    CloseHandle(watch->directory);
    free(watch);
}

// 0 end, -1 enumeration failure, -2 excluded placeholder or link.
int32_t arke_index_next(uint64_t value, WCHAR *leaf, size_t capacity, uint64_t *data, size_t words) {
    IndexCursor *cursor=(IndexCursor*)(uintptr_t)value;
    if (!cursor || capacity!=256 || words!=4) return -1;
    for (;;) {
        if (!cursor->offset && !GetFileInformationByHandleEx(cursor->directory,FileIdExtdDirectoryInfo,
                                                             cursor->buffer,sizeof(cursor->buffer)))
            return GetLastError()==ERROR_NO_MORE_FILES ? 0 : -1;
        size_t remaining=sizeof(cursor->buffer)-cursor->offset;
        size_t head=offsetof(FILE_ID_EXTD_DIR_INFO,FileName);
        if (remaining<head) return -1;
        FILE_ID_EXTD_DIR_INFO *entry=(FILE_ID_EXTD_DIR_INFO*)((BYTE*)cursor->buffer+cursor->offset);
        DWORD bytes=entry->FileNameLength, step=entry->NextEntryOffset;
        if (!bytes || bytes>510 || bytes%2 || head+bytes>remaining ||
            (step && (step<head+bytes || step%8 || step>=remaining))) return -1;
        cursor->offset=step ? cursor->offset+step : 0;
        memcpy(leaf,entry->FileName,bytes);
        leaf[bytes/2]=0;
        if (wcslen(leaf)!=bytes/2) return -1;
        if (!wcscmp(leaf,L".") || !wcscmp(leaf,L"..")) continue;
        if (entry->FileAttributes&INDEX_SKIP_ATTRIBUTES) return -2;
        if (entry->EndOfFile.QuadPart<0) return -1;
        memcpy(data,&entry->FileId,16);
        data[2]=(uint64_t)entry->EndOfFile.QuadPart;
        data[3]=entry->FileAttributes;
        return (int32_t)(bytes/2);
    }
}

// Keep every checked ancestor pinned until enumeration and reads finish.
// IndexCursor is first so arke_index_next can consume the same buffer.
typedef struct {
    IndexCursor cursor;
    size_t count;
    HANDLE chain[256];
} ContentDir;

static int content_regular(HANDLE h, int directory) {
    FILE_ATTRIBUTE_TAG_INFO info;
    return regular(h,directory) &&
        GetFileInformationByHandleEx(h,FileAttributeTagInfo,&info,sizeof(info)) &&
        !(info.FileAttributes & (INDEX_SKIP_ATTRIBUTES|FILE_ATTRIBUTE_DEVICE));
}

void arke_content_end(uint64_t value) {
    ContentDir *dir=(ContentDir*)(uintptr_t)value;
    while (dir->count) CloseHandle(dir->chain[--dir->count]);
    free(dir);
}

uint64_t arke_content_dir(const WCHAR *path, uint64_t low, uint64_t high) {
    if (!path || !((path[0]>='A' && path[0]<='Z') || (path[0]>='a' && path[0]<='z')) ||
        path[1]!=':' || path[2]!='\\' || wcspbrk(path+3,L":/")) return 0;
    WCHAR drive[]={path[0],':',0}, root[]={path[0],':','\\',0}, device[512], fs[32];
    if (!QueryDosDeviceW(drive,device,512) || wcsncmp(device,L"\\Device\\HarddiskVolume",22) ||
        GetDriveTypeW(root)!=DRIVE_FIXED) return 0;
    ContentDir *dir=calloc(1,sizeof(*dir));
    if (!dir) return 0;
    const WCHAR *part=path+3;
    HANDLE h=CreateFileW(root,DIR_ACCESS|(*part ? 0 : FILE_LIST_DIRECTORY),
        FILE_SHARE_READ|FILE_SHARE_WRITE,NULL,OPEN_EXISTING,
        FILE_FLAG_BACKUP_SEMANTICS|OPEN_LINK|FILE_FLAG_OPEN_NO_RECALL,NULL);
    if (h==INVALID_HANDLE_VALUE) goto fail;
    dir->chain[dir->count++]=h;
    if (!GetVolumeInformationByHandleW(h,NULL,0,NULL,NULL,NULL,fs,32) ||
        wcscmp(fs,L"NTFS") || !content_regular(h,1)) goto fail;
    while (*part) {
        size_t n=wcscspn(part,L"\\");
        if (!n || n>255 || part[n-1]=='.' || part[n-1]==' ' || dir->count>=256) goto fail;
        WCHAR leaf[256];
        memcpy(leaf,part,n*sizeof(WCHAR));
        leaf[n]=0;
        part+=n;
        if (*part) part++;
        h=relative(h,leaf,DIR_ACCESS|(*part ? 0 : FILE_LIST_DIRECTORY),
            FILE_SHARE_READ|FILE_SHARE_WRITE,FILE_OPEN,0x00400000,NULL);
        if (!h) goto fail;
        dir->chain[dir->count++]=h;
        if (!content_regular(h,1)) goto fail;
    }
    uint64_t id[3];
    if (!exact_path(h,path) || !identity(h,id) ||
        ((low || high) && (low!=id[1] || high!=id[2]))) goto fail;
    dir->cursor.directory=h;
    return (uintptr_t)dir;
fail:
    arke_content_end((uintptr_t)dir);
    return 0;
}

static int content_info(HANDLE h, uint64_t *info) {
    FILE_BASIC_INFO basic;
    LARGE_INTEGER size;
    if (!content_regular(h,0) || !GetFileSizeEx(h,&size) || size.QuadPart<0 ||
        !GetFileInformationByHandleEx(h,FileBasicInfo,&basic,sizeof(basic))) return 0;
    info[0]=size.QuadPart;
    info[1]=basic.LastWriteTime.QuadPart;
    info[2]=basic.ChangeTime.QuadPart;
    return 1;
}

uint64_t arke_content_open(uint64_t value, const WCHAR *path, uint64_t low, uint64_t high,
                           uint64_t *info, size_t count) {
    ContentDir *dir=(ContentDir*)(uintptr_t)value;
    const WCHAR *leaf=wcsrchr(path,L'\\');
    if (!leaf || !*++leaf || wcschr(leaf,L':') || count!=3 ||
        leaf[wcslen(leaf)-1]=='.' || leaf[wcslen(leaf)-1]==' ') return 0;
    HANDLE h=relative(dir->cursor.directory,leaf,FILE_READ_DATA|FILE_READ_ATTRIBUTES,
        FILE_SHARE_READ,FILE_OPEN,0x00400000|FILE_NON_DIRECTORY_FILE|FILE_SEQUENTIAL_ONLY,NULL);
    if (!h) return 0;
    uint64_t id[3];
    if (content_info(h,info) && identity(h,id) && id[1]==low && id[2]==high &&
        exact_path(h,path)) return (uintptr_t)h;
    CloseHandle(h);
    return 0;
}

int32_t arke_content_read(uint64_t value, BYTE *buffer, size_t count) {
    DWORD got;
    return count<=65536 && ReadFile((HANDLE)(uintptr_t)value,buffer,(DWORD)count,&got,NULL)
        ? (int32_t)got : -1;
}

int32_t arke_content_stable(uint64_t value, const uint64_t *info, size_t count) {
    uint64_t after[3];
    return count==3 && content_info((HANDLE)(uintptr_t)value,after) &&
        !memcmp(info,after,sizeof(after));
}

// Ordinary search only. Never use these path attributes as an identity
// proof, to authorize access or in place of the persistent index probe.
typedef struct {
    HANDLE handle;
    WIN32_FIND_DATAW data;
    int started;
} SearchCursor;

uint64_t arke_search_start(const WCHAR *pattern) {
    SearchCursor *search = calloc(1, sizeof(*search));
    if (!search) return 0;
    search->handle = FindFirstFileExW(pattern, FindExInfoBasic, &search->data,
                                     FindExSearchNameMatch, NULL, 0);
    if (search->handle == INVALID_HANDLE_VALUE) { free(search); return 0; }
    return (uint64_t)(uintptr_t)search;
}

int32_t arke_search_next(uint64_t cursor, WCHAR *name, size_t capacity, uint64_t *out, size_t words) {
    SearchCursor *search = (SearchCursor *)(uintptr_t)cursor;
    if (!search || !name || !out || (words != 2 && words != 3)) return -1;
    WIN32_FIND_DATAW *data = &search->data;
    if (search->started && !FindNextFileW(search->handle, data))
        return GetLastError() == ERROR_NO_MORE_FILES ? 0 : -1;
    search->started = 1;
    if (words == 2) {
        if (data->dwFileAttributes & (FILE_ATTRIBUTE_DIRECTORY | FILE_ATTRIBUTE_REPARSE_POINT)) return -2;
    } else {
        if (!wcscmp(data->cFileName, L".") || !wcscmp(data->cFileName, L"..")) return -2;
        if (data->dwFileAttributes & (FILE_ATTRIBUTE_REPARSE_POINT | FILE_ATTRIBUTE_OFFLINE |
            FILE_ATTRIBUTE_RECALL_ON_OPEN | FILE_ATTRIBUTE_RECALL_ON_DATA_ACCESS)) return -1;
        out[2] = data->dwFileAttributes;
    }
    size_t n = wcslen(data->cFileName);
    if (!n || n > capacity) return -1;
    memcpy(name, data->cFileName, n * sizeof(WCHAR));
    out[0] = ((uint64_t)data->nFileSizeHigh << 32) | data->nFileSizeLow;
    out[1] = ((uint64_t)data->ftLastWriteTime.dwHighDateTime << 32) | data->ftLastWriteTime.dwLowDateTime;
    return (int32_t)n;
}

void arke_search_end(uint64_t cursor) {
    SearchCursor *search = (SearchCursor *)(uintptr_t)cursor;
    FindClose(search->handle);
    free(search);
}

// Metadata only. Hold the root and every ancestor without delete sharing
// until the last identity is sampled. Directory listing access is required
// even when the caller can traverse to a child by its known name.
int32_t arke_index_probe(const WCHAR *base, const WCHAR *relative_name, int32_t flags,
                         uint64_t *stamp, size_t words) {
    if (!base || !relative_name || words!=9 || flags<0 || flags>3) return 0;
    size_t n=wcslen(base), m=wcslen(relative_name);
    if (n<4 || n+m+1>=32767 || base[n-1]==L'\\' || wcspbrk(relative_name,L":/")) return 0;
    WCHAR *path=calloc(n+m+2,sizeof(WCHAR));
    if (!path) return 0;
    wcscpy(path,base);
    HANDLE chain[257]={0};
    uint64_t ids[8]={0};
    HANDLE outer=parent(path,ids);
    int result=0;
    size_t depth=0;
    if (!outer) goto finish;
    const WCHAR *part=wcsrchr(base,L'\\');
    if (!part) goto finish;
    part++;
    while (depth<257) {
        const WCHAR *end=wcschr(part,L'\\');
        size_t length=end ? (size_t)(end-part) : wcslen(part);
        if (!length || length>255 || part[length-1]==L'.' || part[length-1]==L' ') goto finish;
        WCHAR leaf[256];
        memcpy(leaf,part,length*sizeof(WCHAR));
        leaf[length]=0;
        // Check the type after opening. FILE_DIRECTORY_FILE together
        // with FILE_OPEN_NO_RECALL rejects ordinary directories.
        int directory=!depth || end!=NULL;
        HANDLE h=relative(depth ? chain[depth-1] : outer,leaf,
            directory ? DIR_ACCESS|FILE_LIST_DIRECTORY : FILE_READ_ATTRIBUTES,
            FILE_SHARE_READ|FILE_SHARE_WRITE,FILE_OPEN,
            0x00400000 /* FILE_OPEN_NO_RECALL */,NULL);
        if (!h) goto finish;
        chain[depth++]=h;
        BY_HANDLE_FILE_INFORMATION info;
        if (!GetFileInformationByHandle(h,&info) ||
            (info.dwFileAttributes & (FILE_ATTRIBUTE_OFFLINE|FILE_ATTRIBUTE_REPARSE_POINT|
                FILE_ATTRIBUTE_RECALL_ON_OPEN|FILE_ATTRIBUTE_RECALL_ON_DATA_ACCESS))) goto finish;
        int folder=!!(info.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY);
        if (!regular(h,folder) || (directory && !folder)) goto finish;
        int hidden=(info.dwFileAttributes & FILE_ATTRIBUTE_HIDDEN) || ((flags&2) && leaf[0]==L'.');
        if (hidden && !(flags&1)) goto finish;
        if (depth==1) {
            if (!identity(h,ids) || !exact_path(h,path)) goto finish;
            if (m) {
                path[n]=L'\\';
                wcscpy(path+n+1,relative_name);
                part=relative_name;
                continue;
            }
        }
        if (!end) {
            if (!identity(h,ids+3) || ids[0]!=ids[3] || !exact_path(h,path)) goto finish;
            ids[6]=((uint64_t)info.nFileSizeHigh<<32)|info.nFileSizeLow;
            ids[7]=info.dwFileAttributes;
            memcpy(stamp,ids,sizeof(ids));
            stamp[8]=((uint64_t)info.ftLastWriteTime.dwHighDateTime<<32)|info.ftLastWriteTime.dwLowDateTime;
            result=folder ? 2 : 1;
            break;
        }
        part=end+1;
    }
finish:
    while (depth) CloseHandle(chain[--depth]);
    if (outer) CloseHandle(outer);
    free(path);
    return result;
}

// 0 failure, 1 loaded or committed, 2 absent, 3 conflict, 4 contended,
// 5 publication or cleanup needs inspection. No path-based deletion.
int32_t arke_profile(const WCHAR *base, uint8_t *bytes, size_t capacity,
                     uint64_t *stamp, size_t words, const uint8_t *expected, size_t previous,
                     const uint8_t *replacement, size_t size) {
    if (!base || capacity!=PROFILE_BYTES || words!=7 || size>capacity || previous>capacity) return 0;
    size_t n = wcslen(base);
    if (n<4 || n>32700 || base[n-1]==L'\\') return 0;
    WCHAR *path = calloc(n+40,sizeof(WCHAR));
    if (!path) return 0;
    wcscpy(path,base);
    wcscat(path,L"\\ArkeBlood");
    uint64_t ids[7]={0};
    HANDLE root = parent(path,ids), dir=NULL, lock=NULL, old=NULL, tmp=NULL;
    int result=0;
    DWORD done;
    NTSTATUS status=0;
    if (!root || !exact_path(root,base)) goto finish;
    dir = relative(root,L"ArkeBlood",DIR_ACCESS,FILE_SHARE_READ|FILE_SHARE_WRITE,
                   size ? FILE_OPEN_IF : FILE_OPEN,FILE_DIRECTORY_FILE,&status);
    if (!dir) {
        if (!size && (ULONG)status==0xc0000034UL) result=2;
        goto finish;
    }
    if (!regular(dir,1) || !identity(dir,ids) || !exact_path(dir,path)) goto finish;
    if (size) {
        lock=relative(dir,L"settings.lock",DELETE,0,FILE_CREATE,
                      FILE_NON_DIRECTORY_FILE|FILE_DELETE_ON_CLOSE,&status);
        if (!lock) {
            if ((ULONG)status==0xc0000035UL || (ULONG)status==0xc0000043UL) result=4;
            goto finish;
        }
    }
    wcscat(path,L"\\settings.json");
    old=relative(dir,L"settings.json",GENERIC_READ,FILE_SHARE_READ,FILE_OPEN,FILE_NON_DIRECTORY_FILE,&status);
    if (old) {
        BY_HANDLE_FILE_INFORMATION attrs;
        if (!regular(old,0) || !exact_path(old,path) || !identity(old,ids+3) ||
            !GetFileInformationByHandle(old,&attrs) || attrs.nNumberOfLinks!=1 ||
            (attrs.dwFileAttributes & (FILE_ATTRIBUTE_ENCRYPTED|FILE_ATTRIBUTE_OFFLINE)) ||
            attrs.nFileSizeHigh || attrs.nFileSizeLow>capacity) goto finish;
        if (!ReadFile(old,bytes,attrs.nFileSizeLow,&done,NULL) || done!=attrs.nFileSizeLow) goto finish;
        ids[6]=done;
        if (!size) {
            memcpy(stamp,ids,sizeof(ids));
            result=1;
            goto finish;
        }
        if (!previous || previous!=done || memcmp(stamp,ids,sizeof(ids)) || memcmp(expected,bytes,done)) {
            result=3;
            goto finish;
        }
    } else {
        if ((ULONG)status!=0xc0000034UL) goto finish;
        if (!size) { result=2; goto finish; }
        if (previous) { result=3; goto finish; }
    }

    WCHAR leaf[64];
    swprintf(leaf,64,L"settings-%lu-%lu.tmp",GetCurrentProcessId(),GetCurrentThreadId());
    tmp=relative(dir,leaf,GENERIC_WRITE|FILE_READ_ATTRIBUTES|DELETE,0,FILE_CREATE,
                 FILE_NON_DIRECTORY_FILE,NULL);
    if (!tmp || !regular(tmp,0) || !identity(tmp,ids+3) ||
        !WriteFile(tmp,replacement,(DWORD)size,&done,NULL) || done!=size ||
        !FlushFileBuffers(tmp)) goto finish;

    // Release the old file only at publication. Cooperating writers still
    // hold the lock. A non-cooperating editor can race this final replace.
    const WCHAR dest[]=L"settings.json";
    FILE_RENAME_INFO *info=calloc(1,sizeof(*info)+sizeof(dest));
    if (!info) goto finish;
    info->RootDirectory=dir;
    info->ReplaceIfExists=old!=NULL;
    info->FileNameLength=sizeof(dest)-sizeof(WCHAR);
    memcpy(info->FileName,dest,sizeof(dest));
    if (old) { CloseHandle(old); old=NULL; }
    IO_STATUS_BLOCK io;
    status=NtSetInformationFile(tmp,&io,info,(ULONG)(sizeof(*info)+sizeof(dest)),(FILE_INFORMATION_CLASS)10);
    free(info);
    if (NT_SUCCESS(status)) {
        ids[6]=size;
        memcpy(stamp,ids,sizeof(ids));
        result=CloseHandle(tmp) ? 1 : 5;
        tmp=NULL;
    }
finish:
    if (tmp && !arke_zip_close((uintptr_t)tmp,1)) result=5;
    if (old) CloseHandle(old);
    if (lock && !CloseHandle(lock)) result=5;
    if (dir) CloseHandle(dir);
    if (root) CloseHandle(root);
    free(path);
    return result;
}
