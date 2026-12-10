/* OSSys's libffi for programs linked with OSSYS_CC_FPCAST=1 (GObject's generic marshaller, in GLib).
 *
 * The interface is the one python-sci's libffi declares (toolchains/ports/python-sci/ffi/ffi.h); the
 * call is made here, in C. Binaryen's --fpcast-emu, which such a program is linked with, gives every
 * function in the table one type, sixteen 64-bit integers in and one out (an i32 widened unsigned, an
 * f32 or f64 passed by its bits; missing parameters are zero), and makes every indirect call convert to
 * it. So any function can be called through a pointer of that type, whatever its own signature, with no
 * JavaScript frame on the stack: Asyncify can unwind through such a call (fork, longjmp in a signal
 * handler). In a program not linked so, the call traps (the pointer's type does not match).
 *
 * The C ABI followed is WebAssembly's: integers and pointers by value (narrower than 32 bits extended to
 * them), 64-bit integers and doubles by value, a long double as two 64-bit halves, a structure by its
 * address unless it holds a single scalar (then as that scalar), a variadic call's extra arguments in a
 * buffer whose address is passed last, and a result that is a long double or a structure (not of a
 * single scalar) written through an address passed first. Closures are not provided (GLib uses none).
 * components/ossys-lgpl/ports/gtk3/NOTES.md, "Calls through libffi". */
#include "ffi.h"
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

#define SCALAR(name, t, code) ffi_type ffi_type_##name = { sizeof(t), _Alignof(t), code, NULL }
ffi_type ffi_type_void = { 1, 1, FFI_TYPE_VOID, NULL };
SCALAR(uint8, uint8_t, FFI_TYPE_UINT8);
SCALAR(sint8, int8_t, FFI_TYPE_SINT8);
SCALAR(uint16, uint16_t, FFI_TYPE_UINT16);
SCALAR(sint16, int16_t, FFI_TYPE_SINT16);
SCALAR(uint32, uint32_t, FFI_TYPE_UINT32);
SCALAR(sint32, int32_t, FFI_TYPE_SINT32);
SCALAR(uint64, uint64_t, FFI_TYPE_UINT64);
SCALAR(sint64, int64_t, FFI_TYPE_SINT64);
SCALAR(float, float, FFI_TYPE_FLOAT);
SCALAR(double, double, FFI_TYPE_DOUBLE);
SCALAR(longdouble, long double, FFI_TYPE_LONGDOUBLE);
SCALAR(pointer, void *, FFI_TYPE_POINTER);
static ffi_type *complex_float[] = { &ffi_type_float, NULL };
static ffi_type *complex_double[] = { &ffi_type_double, NULL };
static ffi_type *complex_longdouble[] = { &ffi_type_longdouble, NULL };
ffi_type ffi_type_complex_float = { 2 * sizeof(float), _Alignof(float), FFI_TYPE_COMPLEX, complex_float };
ffi_type ffi_type_complex_double = { 2 * sizeof(double), _Alignof(double), FFI_TYPE_COMPLEX, complex_double };
ffi_type ffi_type_complex_longdouble = { 2 * sizeof(long double), _Alignof(long double), FFI_TYPE_COMPLEX, complex_longdouble };

/* A structure's size and alignment, worked out from its elements the first time it is used. */
static ffi_status layout(ffi_type *t) {
  if (!t) return FFI_BAD_TYPEDEF;
  if (t->type != FFI_TYPE_STRUCT || t->size) return t->type <= FFI_TYPE_LAST ? FFI_OK : FFI_BAD_TYPEDEF;
  if (!t->elements) return FFI_BAD_TYPEDEF;
  size_t size = 0, align = 1;
  for (ffi_type **e = t->elements; *e; e++) {
    if (layout(*e) != FFI_OK) return FFI_BAD_TYPEDEF;
    size = (size + (*e)->alignment - 1) / (*e)->alignment * (*e)->alignment;
    size += (*e)->size;
    if ((*e)->alignment > align) align = (*e)->alignment;
  }
  t->size = (size + align - 1) / align * align;
  t->alignment = (unsigned short)align;
  return t->size ? FFI_OK : FFI_BAD_TYPEDEF;
}

ffi_status ffi_get_struct_offsets(ffi_abi abi, ffi_type *t, size_t *offsets) {
  if (abi != FFI_WASM32 || !t || t->type != FFI_TYPE_STRUCT || layout(t) != FFI_OK) return FFI_BAD_TYPEDEF;
  size_t at = 0;
  for (ffi_type **e = t->elements; *e; e++) {
    at = (at + (*e)->alignment - 1) / (*e)->alignment * (*e)->alignment;
    if (offsets) *offsets++ = at;
    at += (*e)->size;
  }
  return FFI_OK;
}

ffi_status ffi_prep_cif_var(ffi_cif *cif, ffi_abi abi, unsigned nfixed, unsigned ntotal, ffi_type *rtype, ffi_type **atypes) {
  if (abi != FFI_WASM32) return FFI_BAD_ABI;
  if (layout(rtype) != FFI_OK) return FFI_BAD_TYPEDEF;
  unsigned bytes = 0;
  for (unsigned i = 0; i < ntotal; i++) {
    if (layout(atypes[i]) != FFI_OK || atypes[i]->type == FFI_TYPE_VOID) return FFI_BAD_ARGTYPE;
    bytes = (bytes + atypes[i]->alignment - 1) / atypes[i]->alignment * atypes[i]->alignment + atypes[i]->size;
  }
  *cif = (ffi_cif){ abi, ntotal, atypes, rtype, bytes, nfixed };
  return FFI_OK;
}

ffi_status ffi_prep_cif(ffi_cif *cif, ffi_abi abi, unsigned nargs, ffi_type *rtype, ffi_type **atypes) {
  return ffi_prep_cif_var(cif, abi, nargs, nargs, rtype, atypes);
}

/* The one scalar a structure holds (through nested ones), which the C ABI passes in its place; the
 * type itself if it is a scalar; NULL if it is a structure of anything else. */
static ffi_type *single(ffi_type *t) {
  while (t->type == FFI_TYPE_STRUCT) {
    if (!t->elements || !t->elements[0] || t->elements[1]) return NULL;
    t = t->elements[0];
  }
  return t->type == FFI_TYPE_COMPLEX ? NULL : t;
}

/* A 32-bit value as an argument of the emulated type: widened unsigned, as the pass widens an i32. */
static uint64_t i32(int32_t v) { return (uint32_t)v; }

/* One scalar argument at `p`, appended to a[] (a long double takes two). */
static unsigned put(uint64_t *a, unsigned n, ffi_type *s, void *p) {
  switch (s->type) {
    case FFI_TYPE_UINT8: a[n++] = i32(*(uint8_t *)p); break;
    case FFI_TYPE_SINT8: a[n++] = i32(*(int8_t *)p); break;
    case FFI_TYPE_UINT16: a[n++] = i32(*(uint16_t *)p); break;
    case FFI_TYPE_SINT16: a[n++] = i32(*(int16_t *)p); break;
    case FFI_TYPE_UINT64: case FFI_TYPE_SINT64: case FFI_TYPE_DOUBLE: memcpy(&a[n++], p, 8); break;
    case FFI_TYPE_FLOAT: { uint32_t b; memcpy(&b, p, 4); a[n++] = b; break; }
    case FFI_TYPE_LONGDOUBLE: memcpy(&a[n], p, 16); n += 2; break;
    default: a[n++] = i32(*(int32_t *)p); break; /* int, (u)int32, pointer */
  }
  return n;
}

#define SLOTS 16
typedef uint64_t (*uniform)(uint64_t, uint64_t, uint64_t, uint64_t, uint64_t, uint64_t, uint64_t, uint64_t,
  uint64_t, uint64_t, uint64_t, uint64_t, uint64_t, uint64_t, uint64_t, uint64_t);

void ffi_call(ffi_cif *cif, void (*fn)(void), void *rvalue, void **avalue) {
  uint64_t a[SLOTS + 2] = { 0 };
  unsigned n = 0;
  ffi_type *rt = cif->rtype, *rs = single(rt);
  int sret = rt->type != FFI_TYPE_VOID && (!rs || rs->type == FFI_TYPE_LONGDOUBLE);
  if (sret) a[n++] = (uint32_t)(uintptr_t)rvalue;
  for (unsigned i = 0; i < cif->nfixed && n < SLOTS; i++) {
    ffi_type *s = single(cif->arg_types[i]);
    n = s ? put(a, n, s, avalue[i]) : (a[n] = (uint32_t)(uintptr_t)avalue[i], n + 1);
  }
  // (The variable arguments, as the C ABI passes them: each in turn at its own alignment, in a buffer.)
  unsigned char buf[cif->bytes + 16] __attribute__((aligned(16)));
  if (cif->nfixed < cif->nargs) {
    size_t at = 0;
    for (unsigned i = cif->nfixed; i < cif->nargs; i++) {
      ffi_type *t = cif->arg_types[i];
      // (A structure is passed by its address; a float is promoted to double, a short to int.)
      if (t->type == FFI_TYPE_STRUCT || t->type == FFI_TYPE_COMPLEX) {
        at = (at + 3) & ~(size_t)3; memcpy(buf + at, &avalue[i], 4); at += 4;
      } else if (t->type == FFI_TYPE_FLOAT) {
        double d = *(float *)avalue[i]; at = (at + 7) & ~(size_t)7; memcpy(buf + at, &d, 8); at += 8;
      } else if (t->size < 4) {
        int32_t v = t->type == FFI_TYPE_SINT8 ? *(int8_t *)avalue[i] : t->type == FFI_TYPE_UINT8 ? *(uint8_t *)avalue[i]
          : t->type == FFI_TYPE_SINT16 ? *(int16_t *)avalue[i] : *(uint16_t *)avalue[i];
        at = (at + 3) & ~(size_t)3; memcpy(buf + at, &v, 4); at += 4;
      } else {
        at = (at + t->alignment - 1) / t->alignment * t->alignment; memcpy(buf + at, avalue[i], t->size); at += t->size;
      }
    }
    a[n++] = (uint32_t)(uintptr_t)buf;
  }
  if (n > SLOTS) abort(); /* more than the pass gives any function */
  uint64_t r = ((uniform)(void *)fn)(a[0], a[1], a[2], a[3], a[4], a[5], a[6], a[7], a[8], a[9], a[10], a[11], a[12], a[13], a[14], a[15]);
  if (sret || rt->type == FFI_TYPE_VOID) return;
  // The result, as libffi gives it: an integer narrower than ffi_arg widened to it (by its sign), unless
  // it is a structure's one member, which is stored at its own size.
  uint32_t lo = (uint32_t)r;
  switch (rs->type) {
    case FFI_TYPE_UINT64: case FFI_TYPE_SINT64: case FFI_TYPE_DOUBLE: memcpy(rvalue, &r, 8); return;
    case FFI_TYPE_FLOAT: memcpy(rvalue, &lo, 4); return;
    case FFI_TYPE_UINT8: if (rs != rt) { *(uint8_t *)rvalue = (uint8_t)lo; return; } *(ffi_arg *)rvalue = (uint8_t)lo; return;
    case FFI_TYPE_SINT8: if (rs != rt) { *(int8_t *)rvalue = (int8_t)lo; return; } *(ffi_sarg *)rvalue = (int8_t)lo; return;
    case FFI_TYPE_UINT16: if (rs != rt) { *(uint16_t *)rvalue = (uint16_t)lo; return; } *(ffi_arg *)rvalue = (uint16_t)lo; return;
    case FFI_TYPE_SINT16: if (rs != rt) { *(int16_t *)rvalue = (int16_t)lo; return; } *(ffi_sarg *)rvalue = (int16_t)lo; return;
    default: memcpy(rvalue, &lo, 4); return;
  }
}

void *ffi_closure_alloc(size_t size, void **code) { (void)size; if (code) *code = NULL; return NULL; }
void ffi_closure_free(void *closure) { (void)closure; }
ffi_status ffi_prep_closure_loc(ffi_closure *closure, ffi_cif *cif, void (*fun)(ffi_cif *, void *, void **, void *), void *user_data, void *code) {
  (void)closure; (void)cif; (void)fun; (void)user_data; (void)code;
  return FFI_BAD_ABI;
}
ffi_status ffi_prep_closure(ffi_closure *closure, ffi_cif *cif, void (*fun)(ffi_cif *, void *, void **, void *), void *user_data) {
  return ffi_prep_closure_loc(closure, cif, fun, user_data, NULL);
}
