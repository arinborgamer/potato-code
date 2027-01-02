typedef __WCHAR_TYPE__ wchar_t;
typedef __INT32_TYPE__ int32_t;
typedef __UINT32_TYPE__ uint32_t;
typedef __UINT16_TYPE__ uint16_t;
typedef __UINT8_TYPE__ uint8_t;
#define NULL ((void *)0)

/* Windows x64 COM ABI declarations for the methods used below. Keep the
 * intervening vtable entries in SDK order so Blood's bundled clang can build
 * the picker on machines without the optional Windows SDK. */
typedef int32_t HResult;
typedef struct {
    uint32_t data1;
    uint16_t data2, data3;
    uint8_t data4[8];
} Guid;
typedef struct Dialog Dialog;
typedef struct Item Item;
typedef struct {
    void *query_interface, *add_ref;
    uint32_t (*release)(Dialog *);
    HResult (*show)(Dialog *, void *);
    void *set_file_types, *set_type_index, *get_type_index, *advise, *unadvise;
    HResult (*set_options)(Dialog *, uint32_t);
    HResult (*get_options)(Dialog *, uint32_t *);
    HResult (*set_default_folder)(Dialog *, Item *);
    void *set_folder, *get_folder, *get_selection, *set_name, *get_name;
    HResult (*set_title)(Dialog *, const wchar_t *);
    HResult (*set_ok_label)(Dialog *, const wchar_t *);
    void *set_name_label;
    HResult (*get_result)(Dialog *, Item **);
} DialogMethods;
struct Dialog { const DialogMethods *methods; };
typedef struct {
    void *query_interface, *add_ref;
    uint32_t (*release)(Item *);
    void *bind_to_handler, *get_parent;
    HResult (*get_display_name)(Item *, uint32_t, wchar_t **);
} ItemMethods;
struct Item { const ItemMethods *methods; };

static const Guid OPEN_DIALOG_CLASS = {0xDC1C5A9C, 0xE88A, 0x4DDE, {0xA5,0xA1,0x60,0xF8,0x2A,0x20,0xAE,0xF7}};
static const Guid OPEN_DIALOG_IID = {0xD57C7288, 0xD4AD, 0x4768, {0xBE,0x02,0x9D,0x96,0x95,0x32,0xD9,0x60}};
static const Guid ITEM_IID = {0x43826D1E, 0xE718, 0x42EE, {0xBC,0x55,0xA1,0xE2,0x61,0xC3,0x7B,0xFE}};

typedef void (*WinProc)(void);
__declspec(dllimport) void *LoadLibraryExW(const wchar_t *, void *, uint32_t);
__declspec(dllimport) int32_t FreeLibrary(void *);
__declspec(dllimport) WinProc GetProcAddress(void *, const char *);
__declspec(dllimport) int32_t MultiByteToWideChar(uint32_t, uint32_t, const char *, int32_t, wchar_t *, int32_t);
__declspec(dllimport) int32_t WideCharToMultiByte(uint32_t, uint32_t, const wchar_t *, int32_t, char *, int32_t, const char *, void *);

enum {
    FROM_SYSTEM32 = 0x800, UTF8 = 65001,
    REJECT_INVALID_UTF8 = 8, REJECT_INVALID_UTF16 = 0x80,
    APARTMENT_THREADED = 2, DISABLE_OLE1DDE = 4, INPROC_SERVER = 1,
    NO_CHANGE_DIR = 0x8, PICK_FOLDERS = 0x20, FORCE_FILESYSTEM = 0x40,
    PATH_MUST_EXIST = 0x800, FILE_MUST_EXIST = 0x1000, NO_RECENT = 0x02000000
};
#define FILESYSTEM_PATH 0x80058000u
#define DIALOG_CANCELED ((HResult)0x800704C7u)

/* 0 selects a directory, 1 selects a file, and 2 highlights folder creation.
 * Return the UTF-8 byte length, zero on cancel, or a negative error. */
int32_t potato_pick_path(const char *directory, uint32_t mode, char *out, int32_t cap) {
    void *ole = LoadLibraryExW(L"ole32.dll", NULL, FROM_SYSTEM32);
    void *shell = LoadLibraryExW(L"shell32.dll", NULL, FROM_SYSTEM32);
    int32_t result = -1;
    if (!ole || !shell) goto unload;
    HResult (*initialize)(void *, uint32_t) = (void *)GetProcAddress(ole, "CoInitializeEx");
    void (*uninitialize)(void) = (void *)GetProcAddress(ole, "CoUninitialize");
    void (*free_result)(void *) = (void *)GetProcAddress(ole, "CoTaskMemFree");
    HResult (*create)(const Guid *, void *, uint32_t, const Guid *, void **) =
        (void *)GetProcAddress(ole, "CoCreateInstance");
    HResult (*parse_item)(const wchar_t *, void *, const Guid *, void **) =
        (void *)GetProcAddress(shell, "SHCreateItemFromParsingName");
    if (!initialize || !uninitialize || !create || !free_result || !parse_item) goto unload;
    if (initialize(NULL, APARTMENT_THREADED | DISABLE_OLE1DDE) < 0) goto unload;

    Dialog *dialog = NULL;
    Item *start = NULL;
    Item *selected = NULL;
    wchar_t *path = NULL;
    if (create(&OPEN_DIALOG_CLASS, NULL, INPROC_SERVER, &OPEN_DIALOG_IID, (void **)&dialog) < 0) goto cleanup;
    const DialogMethods *methods = dialog->methods;
    uint32_t options;
    if (methods->get_options(dialog, &options) < 0) goto cleanup;
    options |= FORCE_FILESYSTEM | PATH_MUST_EXIST | NO_CHANGE_DIR | NO_RECENT;
    options |= mode == 1 ? FILE_MUST_EXIST : PICK_FOLDERS;
    if (methods->set_options(dialog, options) < 0) goto cleanup;

    const wchar_t *title = mode == 1 ? L"Potato Code - Open a file"
        : mode == 2 ? L"Potato Code - Create a folder using New folder"
                    : L"Potato Code - Choose a project folder";
    methods->set_title(dialog, title);
    if (mode != 1) methods->set_ok_label(dialog, L"Select folder");

    wchar_t initial[4096];
    if (MultiByteToWideChar(UTF8, REJECT_INVALID_UTF8, directory, -1, initial,
                            (int32_t)(sizeof initial / sizeof initial[0])) > 0 &&
        parse_item(initial, NULL, &ITEM_IID, (void **)&start) >= 0) {
        methods->set_default_folder(dialog, start);
    }

    HResult shown = methods->show(dialog, NULL);
    if (shown == DIALOG_CANCELED) result = 0;
    if (shown < 0) goto cleanup;
    if (methods->get_result(dialog, &selected) < 0) goto cleanup;
    if (selected->methods->get_display_name(selected, FILESYSTEM_PATH, &path) < 0) goto cleanup;
    const int32_t count = WideCharToMultiByte(UTF8, REJECT_INVALID_UTF16, path, -1,
                                              out, cap, NULL, NULL);
    result = count > 1 ? count - 1 : -2;

cleanup:
    free_result(path);
    if (selected) selected->methods->release(selected);
    if (start) start->methods->release(start);
    if (dialog) dialog->methods->release(dialog);
    uninitialize();
unload:
    if (shell) FreeLibrary(shell);
    if (ole) FreeLibrary(ole);
    return result;
}
