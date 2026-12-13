// steamwebhelper.exe sarmalayıcısı: gerçek programı --in-process-gpu ile başlatır.
typedef unsigned short WCHAR; typedef unsigned long DWORD; typedef int BOOL; typedef void *HANDLE;
typedef struct { DWORD cb; WCHAR *r, *d, *t; DWORD x, y, xs, ys, xc, yc, fa, fl; unsigned short sw, cr2; void *r2; HANDLE i, o, e; } SI;
typedef struct { HANDLE p, t; DWORD pid, tid; } PI;
__declspec(dllimport) WCHAR *__stdcall GetCommandLineW(void);
__declspec(dllimport) DWORD __stdcall GetModuleFileNameW(HANDLE, WCHAR *, DWORD);
__declspec(dllimport) HANDLE __stdcall GetProcessHeap(void);
__declspec(dllimport) void *__stdcall HeapAlloc(HANDLE, DWORD, unsigned long long);
__declspec(dllimport) void __stdcall GetStartupInfoW(SI *);
__declspec(dllimport) BOOL __stdcall CreateProcessW(WCHAR *, WCHAR *, void *, void *, BOOL, DWORD, void *, WCHAR *, SI *, PI *);
__declspec(dllimport) DWORD __stdcall WaitForSingleObject(HANDLE, DWORD);
__declspec(dllimport) BOOL __stdcall GetExitCodeProcess(HANDLE, DWORD *);
__declspec(dllimport) void __stdcall ExitProcess(unsigned);

static const WCHAR suffix[] = L".real.exe";
static const WCHAR extra[] = L" --in-process-gpu";

void entry(void) {
    HANDLE heap = GetProcessHeap();
    WCHAR *path = HeapAlloc(heap, 8, 65536);
    DWORD n = GetModuleFileNameW(0, path, 32000);
    if (n < 4) ExitProcess(2);
    DWORD p = n - 4;                       /* ".exe" yerine ".real.exe" */
    for (int i = 0; suffix[i]; i++) path[p++] = suffix[i];
    path[p] = 0;
    WCHAR *cmd = GetCommandLineW();
    DWORD len = 0; while (cmd[len]) len++;
    WCHAR *line = HeapAlloc(heap, 8, (len + 64) * 2);
    DWORD k = 0;
    for (DWORD i = 0; i < len; i++) line[k++] = cmd[i];
    for (int i = 0; extra[i]; i++) line[k++] = extra[i];
    line[k] = 0;
    SI si; GetStartupInfoW(&si);
    PI pi;
    if (!CreateProcessW(path, line, 0, 0, 1, 0, 0, 0, &si, &pi)) ExitProcess(3);
    WaitForSingleObject(pi.p, 0xFFFFFFFF);
    DWORD code = 1; GetExitCodeProcess(pi.p, &code);
    ExitProcess(code);
}
