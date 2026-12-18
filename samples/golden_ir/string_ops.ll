define ptr @GoldenGreet_String(ptr %0) {
entry:
  %str_buf = call ptr @GC_malloc_atomic(i64 4)
  %b_ptr = getelementptr i8, ptr %str_buf, i64 0
  store i8 104, ptr %b_ptr, align 1
  %b_ptr1 = getelementptr i8, ptr %str_buf, i64 1
  store i8 105, ptr %b_ptr1, align 1
  %b_ptr2 = getelementptr i8, ptr %str_buf, i64 2
  store i8 32, ptr %b_ptr2, align 1
  %nul_ptr = getelementptr i8, ptr %str_buf, i64 3
  store i8 0, ptr %nul_ptr, align 1
  %str_lit = call ptr @GC_malloc(i64 16)
  %f0_ptr = getelementptr inbounds nuw { ptr, i64 }, ptr %str_lit, i32 0, i32 0
  store ptr %str_buf, ptr %f0_ptr, align 8
  %lit_len = call i64 @strlen(ptr %str_buf)
  %f1_ptr = getelementptr inbounds nuw { ptr, i64 }, ptr %str_lit, i32 0, i32 1
  store i64 %lit_len, ptr %f1_ptr, align 4
  %str_buf3 = call ptr @GC_malloc_atomic(i64 5)
  %b_ptr4 = getelementptr i8, ptr %str_buf3, i64 0
  store i8 110, ptr %b_ptr4, align 1
  %b_ptr5 = getelementptr i8, ptr %str_buf3, i64 1
  store i8 117, ptr %b_ptr5, align 1
  %b_ptr6 = getelementptr i8, ptr %str_buf3, i64 2
  store i8 108, ptr %b_ptr6, align 1
  %b_ptr7 = getelementptr i8, ptr %str_buf3, i64 3
  store i8 108, ptr %b_ptr7, align 1
  %nul_ptr8 = getelementptr i8, ptr %str_buf3, i64 4
  store i8 0, ptr %nul_ptr8, align 1
  %str_lit9 = call ptr @GC_malloc(i64 16)
  %f0_ptr10 = getelementptr inbounds nuw { ptr, i64 }, ptr %str_lit9, i32 0, i32 0
  store ptr %str_buf3, ptr %f0_ptr10, align 8
  %lit_len11 = call i64 @strlen(ptr %str_buf3)
  %f1_ptr12 = getelementptr inbounds nuw { ptr, i64 }, ptr %str_lit9, i32 0, i32 1
  store i64 %lit_len11, ptr %f1_ptr12, align 4
  %is_null = icmp eq ptr %str_lit, null
  %safe_part = select i1 %is_null, ptr %str_lit9, ptr %str_lit
  %p_data_ptr = getelementptr inbounds nuw { ptr, i64 }, ptr %safe_part, i32 0, i32 0
  %p_data = load ptr, ptr %p_data_ptr, align 8
  %p_len_ptr = getelementptr inbounds nuw { ptr, i64 }, ptr %safe_part, i32 0, i32 1
  %p_len = load i64, ptr %p_len_ptr, align 4
  %accum_len = add i64 0, %p_len
  %str_buf13 = call ptr @GC_malloc_atomic(i64 5)
  %b_ptr14 = getelementptr i8, ptr %str_buf13, i64 0
  store i8 110, ptr %b_ptr14, align 1
  %b_ptr15 = getelementptr i8, ptr %str_buf13, i64 1
  store i8 117, ptr %b_ptr15, align 1
  %b_ptr16 = getelementptr i8, ptr %str_buf13, i64 2
  store i8 108, ptr %b_ptr16, align 1
  %b_ptr17 = getelementptr i8, ptr %str_buf13, i64 3
  store i8 108, ptr %b_ptr17, align 1
  %nul_ptr18 = getelementptr i8, ptr %str_buf13, i64 4
  store i8 0, ptr %nul_ptr18, align 1
  %str_lit19 = call ptr @GC_malloc(i64 16)
  %f0_ptr20 = getelementptr inbounds nuw { ptr, i64 }, ptr %str_lit19, i32 0, i32 0
  store ptr %str_buf13, ptr %f0_ptr20, align 8
  %lit_len21 = call i64 @strlen(ptr %str_buf13)
  %f1_ptr22 = getelementptr inbounds nuw { ptr, i64 }, ptr %str_lit19, i32 0, i32 1
  store i64 %lit_len21, ptr %f1_ptr22, align 4
  %is_null23 = icmp eq ptr %0, null
  %safe_part24 = select i1 %is_null23, ptr %str_lit19, ptr %0
  %p_data_ptr25 = getelementptr inbounds nuw { ptr, i64 }, ptr %safe_part24, i32 0, i32 0
  %p_data26 = load ptr, ptr %p_data_ptr25, align 8
  %p_len_ptr27 = getelementptr inbounds nuw { ptr, i64 }, ptr %safe_part24, i32 0, i32 1
  %p_len28 = load i64, ptr %p_len_ptr27, align 4
  %accum_len29 = add i64 %accum_len, %p_len28
  %str_buf30 = call ptr @GC_malloc_atomic(i64 2)
  %b_ptr31 = getelementptr i8, ptr %str_buf30, i64 0
  store i8 33, ptr %b_ptr31, align 1
  %nul_ptr32 = getelementptr i8, ptr %str_buf30, i64 1
  store i8 0, ptr %nul_ptr32, align 1
  %lit_len33 = call i64 @strlen(ptr %str_buf30)
  %accum_len34 = add i64 %accum_len29, %lit_len33
  %total_alloc = add i64 %accum_len34, 1
  %template_buf = call ptr @GC_malloc_atomic(i64 %total_alloc)
  %dest_ptr = getelementptr i8, ptr %template_buf, i64 0
  %mc = call ptr @memcpy(ptr %dest_ptr, ptr %p_data, i64 %p_len)
  %next_offset = add i64 0, %p_len
  %dest_ptr35 = getelementptr i8, ptr %template_buf, i64 %next_offset
  %mc36 = call ptr @memcpy(ptr %dest_ptr35, ptr %p_data26, i64 %p_len28)
  %next_offset37 = add i64 %next_offset, %p_len28
  %dest_ptr38 = getelementptr i8, ptr %template_buf, i64 %next_offset37
  %mc39 = call ptr @memcpy(ptr %dest_ptr38, ptr %str_buf30, i64 %lit_len33)
  %next_offset40 = add i64 %next_offset37, %lit_len33
  %nul_ptr41 = getelementptr i8, ptr %template_buf, i64 %accum_len34
  store i8 0, ptr %nul_ptr41, align 1
  %str_inst_alloc = call ptr @GC_malloc(i64 16)
  %f0_ptr42 = getelementptr inbounds nuw { ptr, i64 }, ptr %str_inst_alloc, i32 0, i32 0
  store ptr %template_buf, ptr %f0_ptr42, align 8
  %f1_ptr43 = getelementptr inbounds nuw { ptr, i64 }, ptr %str_inst_alloc, i32 0, i32 1
  store i64 %accum_len34, ptr %f1_ptr43, align 4
  ret ptr %str_inst_alloc
}
define i64 @GoldenLength_String(ptr %0) {
entry:
  %str_len_ptr = getelementptr inbounds nuw { ptr, i64 }, ptr %0, i32 0, i32 1
  %str_len = load i64, ptr %str_len_ptr, align 4
  ret i64 %str_len
}
