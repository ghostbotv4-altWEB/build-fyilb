// il2cpp_api.h — динамический доступ к Unity IL2CPP без единого хедера из игры.
// Всё через dlsym по хендлу UnityFramework: ничего не линкуем, ничего не палим.
#pragma once
#include <stddef.h>

namespace il2 {

void* unityHandle();                 // хендл UnityFramework (nullptr, пока не загрузился)
bool  bind();                        // подтянуть указатели на функции il2cpp
void* dom();                         // il2cpp_domain_get()

void* image(const char* asmName);    // "Assembly-CSharp.dll" / "UnityEngine.CoreModule.dll"
void* klass(const char* ns, const char* name);   // поиск класса по имени во всех сборках
void* klassIn(void* img, const char* ns, const char* name);

void* method(void* klass, const char* name, int argc);
void* field(void* klass, const char* name);

void* invoke(void* m, void* obj, void** params);  // il2cpp_runtime_invoke (return boxed)
void* objectNew(void* klass);
void* unbox(void* obj);                            // указатель на данные value-type
int   arrayLen(void* arr);
void* arrayAt(void* arr, int i);

bool  fieldGet(void* obj, void* fld, void* out);
bool  fieldSet(void* obj, void* fld, const void* val);

} // namespace il2
