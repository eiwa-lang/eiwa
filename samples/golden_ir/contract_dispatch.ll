%GoldenRect = type { i64, i64 }
%GoldenTri = type { i64, i64 }
define ptr @GoldenRect(i64 %0, i64 %1) {
entry:
  %raw_inst = call ptr @GC_malloc(i64 ptrtoint (ptr getelementptr (%GoldenRect, ptr null, i32 1) to i64))
  %field_gep = getelementptr inbounds nuw %GoldenRect, ptr %raw_inst, i32 0, i32 0
  store i64 %0, ptr %field_gep, align 4
  %field_gep1 = getelementptr inbounds nuw %GoldenRect, ptr %raw_inst, i32 0, i32 1
  store i64 %1, ptr %field_gep1, align 4
  ret ptr %raw_inst
}
define i64 @GoldenRect_goldenArea(ptr %0) {
entry:
  %w = getelementptr inbounds nuw %GoldenRect, ptr %0, i32 0, i32 0
  %prop_val = load i64, ptr %w, align 4
  %h = getelementptr inbounds nuw %GoldenRect, ptr %0, i32 0, i32 1
  %prop_val2 = load i64, ptr %h, align 4
  %multmp = mul i64 %prop_val, %prop_val2
  ret i64 %multmp

entry3:                                           ; No predecessors!
  %this4 = alloca ptr, align 8
  store ptr %0, ptr %this4, align 8
  %this_val25 = load ptr, ptr %this4, align 8
  %w6 = getelementptr inbounds nuw %GoldenRect, ptr %this_val25, i32 0, i32 0
  %prop_val7 = load i64, ptr %w6, align 4
  %this_val28 = load ptr, ptr %this4, align 8
  %h9 = getelementptr inbounds nuw %GoldenRect, ptr %this_val28, i32 0, i32 1
  %prop_val10 = load i64, ptr %h9, align 4
  %multmp11 = mul i64 %prop_val7, %prop_val10
  ret i64 %multmp11
}
define ptr @GoldenTri(i64 %0, i64 %1) {
entry:
  %raw_inst = call ptr @GC_malloc(i64 ptrtoint (ptr getelementptr (%GoldenTri, ptr null, i32 1) to i64))
  %field_gep = getelementptr inbounds nuw %GoldenTri, ptr %raw_inst, i32 0, i32 0
  store i64 %0, ptr %field_gep, align 4
  %field_gep1 = getelementptr inbounds nuw %GoldenTri, ptr %raw_inst, i32 0, i32 1
  store i64 %1, ptr %field_gep1, align 4
  ret ptr %raw_inst
}
define i64 @GoldenTri_goldenArea(ptr %0) {
entry:
  %b = getelementptr inbounds nuw %GoldenTri, ptr %0, i32 0, i32 0
  %prop_val = load i64, ptr %b, align 4
  %h = getelementptr inbounds nuw %GoldenTri, ptr %0, i32 0, i32 1
  %prop_val2 = load i64, ptr %h, align 4
  %multmp = mul i64 %prop_val, %prop_val2
  %divtmp = sdiv i64 %multmp, 2
  ret i64 %divtmp

entry3:                                           ; No predecessors!
  %this4 = alloca ptr, align 8
  store ptr %0, ptr %this4, align 8
  %this_val25 = load ptr, ptr %this4, align 8
  %b6 = getelementptr inbounds nuw %GoldenTri, ptr %this_val25, i32 0, i32 0
  %prop_val7 = load i64, ptr %b6, align 4
  %this_val28 = load ptr, ptr %this4, align 8
  %h9 = getelementptr inbounds nuw %GoldenTri, ptr %this_val28, i32 0, i32 1
  %prop_val10 = load i64, ptr %h9, align 4
  %multmp11 = mul i64 %prop_val7, %prop_val10
  %divtmp12 = sdiv i64 %multmp11, 2
  ret i64 %divtmp12
}
define i64 @GoldenTotal_GoldenShape_GoldenShape({ ptr, ptr } %0, { ptr, ptr } %1) {
entry:
  %fat_data = extractvalue { ptr, ptr } %0, 0
  %fat_vtable = extractvalue { ptr, ptr } %0, 1
  %fat_data1 = extractvalue { ptr, ptr } %0, 0
  %is_vt_null = icmp eq ptr %fat_vtable, null
  br i1 %is_vt_null, label %vt_null, label %vt_ok

vt_ok:                                            ; preds = %entry
  %vtable_slot_gep = getelementptr { ptr }, ptr %fat_vtable, i32 0, i32 0
  %vtable_fn_ptr = load ptr, ptr %vtable_slot_gep, align 8
  %is_fn_null = icmp eq ptr %vtable_fn_ptr, null
  br i1 %is_fn_null, label %vt_null, label %vt_call

vt_call:                                          ; preds = %vt_ok
  %vcall_tmp = call i64 %vtable_fn_ptr(ptr %fat_data1)
  br label %vt_merge

vt_null:                                          ; preds = %vt_ok, %entry
  br label %vt_merge

vt_merge:                                         ; preds = %vt_null, %vt_call
  %vcall_res = phi i64 [ %vcall_tmp, %vt_call ], [ 0, %vt_null ]
  %fat_data2 = extractvalue { ptr, ptr } %1, 0
  %fat_vtable3 = extractvalue { ptr, ptr } %1, 1
  %fat_data4 = extractvalue { ptr, ptr } %1, 0
  %is_vt_null9 = icmp eq ptr %fat_vtable3, null
  br i1 %is_vt_null9, label %vt_null7, label %vt_ok5

vt_ok5:                                           ; preds = %vt_merge
  %vtable_slot_gep10 = getelementptr { ptr }, ptr %fat_vtable3, i32 0, i32 0
  %vtable_fn_ptr11 = load ptr, ptr %vtable_slot_gep10, align 8
  %is_fn_null12 = icmp eq ptr %vtable_fn_ptr11, null
  br i1 %is_fn_null12, label %vt_null7, label %vt_call6

vt_call6:                                         ; preds = %vt_ok5
  %vcall_tmp13 = call i64 %vtable_fn_ptr11(ptr %fat_data4)
  br label %vt_merge8

vt_null7:                                         ; preds = %vt_ok5, %vt_merge
  br label %vt_merge8

vt_merge8:                                        ; preds = %vt_null7, %vt_call6
  %vcall_res14 = phi i64 [ %vcall_tmp13, %vt_call6 ], [ 0, %vt_null7 ]
  %addtmp = add i64 %vcall_res, %vcall_res14
  ret i64 %addtmp
}
