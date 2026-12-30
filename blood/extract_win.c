// Handle-relative NTFS operations for the Blood ZIP worker.
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <winternl.h>
#include <stdint.h>
#include <stdlib.h>
#include <wchar.h>

#define OPEN_LINK 0x00200000
#define DIR_ACCESS (FILE_READ_ATTRIBUTES | FILE_TRAVERSE | SYNCHRONIZE)

static HANDLE relative(HANDLE dir, const WCHAR *leaf, ACCESS_MASK access,
                       ULONG share, ULONG disposition, ULONG options, NTSTATUS *result) {
    size_t n = wcslen(leaf);
    if (!n || n > 280 || wcspbrk(leaf, L"\\/") || !wcscmp(leaf,L".") || !wcscmp(leaf,L".."))
        return NULL;
    UNICODE_STRING name = {(USHORT)(2*n), (USHORT)(2*n), (PWSTR)leaf};
    OBJECT_ATTRIBUTES attr;
    InitializeObjectAttributes(&attr, &name, OBJ_CASE_INSENSITIVE, dir, NULL);
    IO_STATUS_BLOCK io;
    HANDLE h = NULL;
    NTSTATUS status = NtCreateFile(&h, access | SYNCHRONIZE, &attr, &io, NULL,
        FILE_ATTRIBUTE_NORMAL, share, disposition, options | FILE_SYNCHRONOUS_IO_NONALERT |
        OPEN_LINK, NULL, 0);
    if (result) *result = status;
    return NT_SUCCESS(status) ? h : NULL;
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
static HANDLE parent(const WCHAR *path, uint64_t *id) {
    if (!path || !((path[0] >= 'A' && path[0] <= 'Z') || (path[0] >= 'a' && path[0] <= 'z')) ||
        path[1] != ':' || path[2] != '\\' || wcspbrk(path+3,L":/")) return NULL;
    WCHAR drive[] = {path[0], ':', 0}, root[] = {path[0], ':', '\\', 0};
    WCHAR device[512], fs[32];
    if (GetDriveTypeW(root) != DRIVE_FIXED || !QueryDosDeviceW(drive,device,512) ||
        wcsncmp(device,L"\\Device\\HarddiskVolume",22)) return NULL;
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
        part = end+1;
    }
    if (!*part || !identity(h,id)) goto fail;
    return h;
fail:
    CloseHandle(h);
    return NULL;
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
    return WriteFile((HANDLE)(uintptr_t)file,data,(DWORD)len,&count,NULL) && count == len;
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
