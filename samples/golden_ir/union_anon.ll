%GoldenCircle = type { i64 }
%GoldenSquare = type { i64 }
@GoldenCircle_descriptor = linkonce_odr constant { i64 } { i64 76607514051630556 }
@GoldenSquare_descriptor = linkonce_odr constant { i64 } { i64 -6575724488685379832 }
define ptr @GoldenCircle(i64 %0) {
entry:
  %raw_inst = call ptr @GC_malloc(i64 ptrtoint (ptr getelementptr (%GoldenCircle, ptr null, i32 1) to i64))
  %field_gep = getelementptr inbounds nuw %GoldenCircle, ptr %raw_inst, i32 0, i32 0
  store i64 %0, ptr %field_gep, align 4
  ret ptr %raw_inst
}
define ptr @GoldenSquare(i64 %0) {
entry:
  %raw_inst = call ptr @GC_malloc(i64 ptrtoint (ptr getelementptr (%GoldenSquare, ptr null, i32 1) to i64))
  %field_gep = getelementptr inbounds nuw %GoldenSquare, ptr %raw_inst, i32 0, i32 0
  store i64 %0, ptr %field_gep, align 4
  ret ptr %raw_inst
}
define ptr @GoldenCircle_fieldAnnotation_String_String(ptr %0, ptr %1) {
entry:
  ret ptr null
}
define ptr @GoldenCircle_methodAnnotation_String_String(ptr %0, ptr %1) {
entry:
  ret ptr null
}
define ptr @GoldenSquare_fieldAnnotation_String_String(ptr %0, ptr %1) {
entry:
  ret ptr null
}
define ptr @GoldenSquare_methodAnnotation_String_String(ptr %0, ptr %1) {
entry:
  ret ptr null
}
define i64 @GoldenArea_GoldenCircle_or_GoldenSquare({ ptr, ptr } %0) {
entry:
  %when_subj_data = extractvalue { ptr, ptr } %0, 0
  %when_subj_vtable = extractvalue { ptr, ptr } %0, 1
  %when_subj_int = ptrtoint ptr %when_subj_data to i64
  %is_heap = icmp uge i64 %when_subj_int, 4096
  %is_non_null = icmp ne ptr %when_subj_data, null
  %not_heap = xor i1 %is_heap, true
  %is_small = and i1 %is_non_null, %not_heap
  %when_is_vt_eq = icmp eq ptr %when_subj_vtable, @GoldenCircle_descriptor
  %fat_data_not_null = icmp ne ptr %when_subj_data, null
  %is_match_fat = and i1 %fat_data_not_null, %when_is_vt_eq
  br i1 %is_match_fat, label %when.body, label %when.next

when.merge:                                       ; preds = %when.body2, %when.next, %when.body
  %when_res.0 = phi i64 [ %multmp, %when.body ], [ %multmp17, %when.body2 ], [ undef, %when.next ]
  ret i64 %when_res.0

when.body:                                        ; preds = %entry
  %fat_data = extractvalue { ptr, ptr } %0, 0
  %r = getelementptr inbounds nuw %GoldenCircle, ptr %fat_data, i32 0, i32 0
  %get_val = load i64, ptr %r, align 4
  %multmp = mul i64 %get_val, 3
  br label %when.merge

when.next:                                        ; preds = %entry
  %when_subj_data4 = extractvalue { ptr, ptr } %0, 0
  %when_subj_vtable5 = extractvalue { ptr, ptr } %0, 1
  %when_subj_int6 = ptrtoint ptr %when_subj_data4 to i64
  %is_heap7 = icmp uge i64 %when_subj_int6, 4096
  %is_non_null8 = icmp ne ptr %when_subj_data4, null
  %not_heap9 = xor i1 %is_heap7, true
  %is_small10 = and i1 %is_non_null8, %not_heap9
  %when_is_vt_eq11 = icmp eq ptr %when_subj_vtable5, @GoldenSquare_descriptor
  %fat_data_not_null12 = icmp ne ptr %when_subj_data4, null
  %is_match_fat13 = and i1 %fat_data_not_null12, %when_is_vt_eq11
  br i1 %is_match_fat13, label %when.body2, label %when.merge

when.body2:                                       ; preds = %when.next
  %fat_data15 = extractvalue { ptr, ptr } %0, 0
  %s = getelementptr inbounds nuw %GoldenSquare, ptr %fat_data15, i32 0, i32 0
  %get_val16 = load i64, ptr %s, align 4
  %multmp17 = mul i64 %get_val16, 4
  br label %when.merge
}
