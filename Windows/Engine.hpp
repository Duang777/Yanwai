#pragma once
#include <cstdint>

extern "C" {
void* yw_create(const char16_t* folder, int32_t count);
void yw_destroy(void*);
void yw_clear(void*);
int32_t yw_lookup(void*, const char* keys, int32_t length, const char16_t* prior, int32_t count);
int32_t yw_teach(void*, const char16_t*, int32_t count);
int32_t yw_copy(void*, int32_t slot, char16_t* result, int32_t capacity);
}
