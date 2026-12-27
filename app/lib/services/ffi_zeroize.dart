import 'dart:ffi';
import 'package:ffi/ffi.dart';

void zeroAndFreeNativeBytes(Pointer<Uint8>? pointer, int length) {
  if (pointer == null) return;
  if (length > 0) {
    pointer.asTypedList(length).fillRange(0, length, 0);
  }
  calloc.free(pointer);
}

void zeroAndFreeNativeUtf8(Pointer<Utf8>? pointer, int byteLengthWithNull) {
  if (pointer == null) return;
  if (byteLengthWithNull > 0) {
    pointer
        .cast<Uint8>()
        .asTypedList(byteLengthWithNull)
        .fillRange(0, byteLengthWithNull, 0);
  }
  calloc.free(pointer);
}

void zeroAndFreeNativeUint32(Pointer<Uint32>? pointer) {
  if (pointer == null) return;
  pointer.value = 0;
  calloc.free(pointer);
}

void zeroAndFreeNativeIntPtr(Pointer<IntPtr>? pointer) {
  if (pointer == null) return;
  pointer.value = 0;
  calloc.free(pointer);
}

void zeroAndFreeNativePointerPtr(Pointer<Pointer<Uint8>>? pointer) {
  if (pointer == null) return;
  pointer.value = nullptr;
  calloc.free(pointer);
}
