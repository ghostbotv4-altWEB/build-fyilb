#include "il2cpp_api.h"

#include <dlfcn.h>
#include <string.h>
#include <stdint.h>
#include <mach-o/dyld.h>

namespace il2 {
namespace {

typedef void*  (*fn_domain_get)();
typedef void** (*fn_domain_assemblies)(void*, size_t*);
typedef void*  (*fn_asm_get_image)(void*);
typedef const char* (*fn_image_get_name)(void*);
typedef void*  (*fn_class_from_name)(void*, const char*, const char*);
typedef void*  (*fn_class_get_method)(void*, const char*, int);
typedef void*  (*fn_class_get_field)(void*, const char*);
typedef void*  (*fn_runtime_invoke)(void*, void*, void**, void**);
typedef void*  (*fn_class_new)(void*);
typedef void*  (*fn_object_unbox)(void*);
typedef void   (*fn_field_get)(void*, void*, void*);
typedef void   (*fn_field_set)(void*, void*, void*);

    void* gHandle = nullptr;

    fn_domain_get        f_domain_get        = nullptr;
    fn_domain_assemblies f_domain_assemblies = nullptr;
    fn_asm_get_image     f_asm_get_image     = nullptr;
    fn_image_get_name    f_image_get_name    = nullptr;
    fn_class_from_name   f_class_from_name   = nullptr;
    fn_class_get_method  f_class_get_method  = nullptr;
    fn_class_get_field   f_class_get_field   = nullptr;
    fn_runtime_invoke    f_runtime_invoke    = nullptr;
    fn_class_new         f_class_new         = nullptr;
    fn_object_unbox      f_object_unbox      = nullptr;
    fn_field_get         f_field_get         = nullptr;
    fn_field_set         f_field_set         = nullptr;

    void* S(const char* n) {
        void* p = nullptr;
        if (gHandle) p = dlsym(gHandle, n);
        if (!p)      p = dlsym(RTLD_DEFAULT, n);
        return p;
    }
}

void* unityHandle() {
    if (gHandle) return gHandle;

    uint32_t n = _dyld_image_count();
    for (uint32_t i = 0; i < n; i++) {
        const char* nm = _dyld_get_image_name(i);
        if (!nm) continue;
        if (strstr(nm, "UnityFramework")) {
            void* h = dlopen(nm, RTLD_LAZY | RTLD_NOLOAD | RTLD_GLOBAL);
            if (!h) h = dlopen(nm, RTLD_LAZY | RTLD_GLOBAL);
            if (h) gHandle = h;
            return gHandle;
        }
    }
    return nullptr;
}

bool bind() {
    if (f_runtime_invoke) return true;
    if (!unityHandle()) return false;

    f_domain_get        = (fn_domain_get)S("il2cpp_domain_get");
    f_domain_assemblies = (fn_domain_assemblies)S("il2cpp_domain_get_assemblies");
    f_asm_get_image     = (fn_asm_get_image)S("il2cpp_assembly_get_image");
    f_image_get_name    = (fn_image_get_name)S("il2cpp_image_get_name");
    f_class_from_name   = (fn_class_from_name)S("il2cpp_class_from_name");
    f_class_get_method  = (fn_class_get_method)S("il2cpp_class_get_method_from_name");
    f_class_get_field   = (fn_class_get_field)S("il2cpp_class_get_field_from_name");
    f_runtime_invoke    = (fn_runtime_invoke)S("il2cpp_runtime_invoke");
    f_class_new         = (fn_class_new)S("il2cpp_object_new");
    f_object_unbox      = (fn_object_unbox)S("il2cpp_object_unbox");
    f_field_get         = (fn_field_get)S("il2cpp_field_get_value");
    f_field_set         = (fn_field_set)S("il2cpp_field_set_value");

    return f_domain_get && f_domain_assemblies && f_class_from_name &&
           f_class_get_method && f_runtime_invoke;
}

void* dom() {
    if (!bind() || !f_domain_get) return nullptr;
    return f_domain_get();
}

void* image(const char* asmName) {
    if (!bind()) return nullptr;
    void* d = f_domain_get();
    if (!d) return nullptr;

    size_t count = 0;
    void** asms = f_domain_assemblies(d, &count);
    if (!asms || !f_image_get_name) return nullptr;

    for (size_t i = 0; i < count; i++) {
        void* img = f_asm_get_image(asms[i]);
        if (!img) continue;
        const char* nm = f_image_get_name(img);
        if (nm && strcmp(nm, asmName) == 0) return img;
    }
    return nullptr;
}

void* klassIn(void* img, const char* ns, const char* name) {
    if (!img || !f_class_from_name) return nullptr;
    return f_class_from_name(img, ns, name);
}

void* klass(const char* ns, const char* name) {
    if (!bind()) return nullptr;

    static const char* order[] = {
        "Assembly-CSharp.dll",
        "UnityEngine.CoreModule.dll",
        "UnityEngine.dll",
        nullptr
    };
    for (int i = 0; order[i]; i++) {
        void* img = image(order[i]);
        if (!img) continue;
        void* k = klassIn(img, ns, name);
        if (k) return k;
    }

    // фолбэк: перебрать все сборки
    void* d = f_domain_get();
    if (!d) return nullptr;
    size_t count = 0;
    void** asms = f_domain_assemblies(d, &count);
    if (!asms) return nullptr;
    for (size_t i = 0; i < count; i++) {
        void* img = f_asm_get_image(asms[i]);
        if (!img) continue;
        void* k = klassIn(img, ns, name);
        if (k) return k;
    }
    return nullptr;
}

void* method(void* k, const char* name, int argc) {
    if (!k || !f_class_get_method) return nullptr;
    return f_class_get_method(k, name, argc);
}

void* field(void* k, const char* name) {
    if (!k || !f_class_get_field) return nullptr;
    return f_class_get_field(k, name);
}

void* invoke(void* m, void* obj, void** params) {
    if (!m || !f_runtime_invoke) return nullptr;
    return f_runtime_invoke(m, obj, params, nullptr);
}

void* objectNew(void* k) {
    if (!k || !f_class_new) return nullptr;
    return f_class_new(k);
}

void* unbox(void* obj) {
    if (!obj || !f_object_unbox) return nullptr;
    return f_object_unbox(obj);
}

// Il2CppArray: 16 байт заголовка + bounds(8) + max_length(8) => данные с 0x20
int arrayLen(void* arr) {
    if (!arr) return 0;
    return *(int*)((char*)arr + 24);
}

void* arrayAt(void* arr, int i) {
    if (!arr) return nullptr;
    int len = arrayLen(arr);
    if (i < 0 || i >= len) return nullptr;
    void** data = (void**)((char*)arr + 32);
    return data[i];
}

bool fieldGet(void* obj, void* fld, void* out) {
    if (!obj || !fld || !out || !f_field_get) return false;
    f_field_get(obj, fld, out);
    return true;
}

bool fieldSet(void* obj, void* fld, const void* val) {
    if (!obj || !fld || !val || !f_field_set) return false;
    f_field_set(obj, fld, (void*)val);
    return true;
}

} // namespace il2
