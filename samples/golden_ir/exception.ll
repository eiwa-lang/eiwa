%GoldenFailure = type { ptr }
define ptr @GoldenFailure(ptr %0) {
entry:
  %raw_inst = call ptr @GC_malloc(i64 ptrtoint (ptr getelementptr (%GoldenFailure, ptr null, i32 1) to i64))
  %field_gep = getelementptr inbounds nuw %GoldenFailure, ptr %raw_inst, i32 0, i32 0
  store ptr %0, ptr %field_gep, align 8
  ret ptr %raw_inst
}
define ptr @GoldenFailure_message(ptr %0) {
entry:
  %text = getelementptr inbounds nuw %GoldenFailure, ptr %0, i32 0, i32 0
  %prop_val = load ptr, ptr %text, align 8
  ret ptr %prop_val

entry1:                                           ; No predecessors!
  %this2 = alloca ptr, align 8
  store ptr %0, ptr %this2, align 8
  %this_val23 = load ptr, ptr %this2, align 8
  %text4 = getelementptr inbounds nuw %GoldenFailure, ptr %this_val23, i32 0, i32 0
  %prop_val5 = load ptr, ptr %text4, align 8
  ret ptr %prop_val5
}
define i64 @GoldenParse_Int(i64 %0) {
entry:
  %lttmp = icmp slt i64 %0, 0
  br i1 %lttmp, label %if.then, label %if.merge

if.then:                                          ; preds = %entry
  %str_buf = call ptr @GC_malloc_atomic(i64 9)
  %b_ptr = getelementptr i8, ptr %str_buf, i64 0
  store i8 110, ptr %b_ptr, align 1
  %b_ptr1 = getelementptr i8, ptr %str_buf, i64 1
  store i8 101, ptr %b_ptr1, align 1
  %b_ptr2 = getelementptr i8, ptr %str_buf, i64 2
  store i8 103, ptr %b_ptr2, align 1
  %b_ptr3 = getelementptr i8, ptr %str_buf, i64 3
  store i8 97, ptr %b_ptr3, align 1
  %b_ptr4 = getelementptr i8, ptr %str_buf, i64 4
  store i8 116, ptr %b_ptr4, align 1
  %b_ptr5 = getelementptr i8, ptr %str_buf, i64 5
  store i8 105, ptr %b_ptr5, align 1
  %b_ptr6 = getelementptr i8, ptr %str_buf, i64 6
  store i8 118, ptr %b_ptr6, align 1
  %b_ptr7 = getelementptr i8, ptr %str_buf, i64 7
  store i8 101, ptr %b_ptr7, align 1
  %nul_ptr = getelementptr i8, ptr %str_buf, i64 8
  store i8 0, ptr %nul_ptr, align 1
  %str_lit = call ptr @GC_malloc(i64 16)
  %f0_ptr = getelementptr inbounds nuw { ptr, i64 }, ptr %str_lit, i32 0, i32 0
  store ptr %str_buf, ptr %f0_ptr, align 8
  %lit_len = call i64 @strlen(ptr %str_buf)
  %f1_ptr = getelementptr inbounds nuw { ptr, i64 }, ptr %str_lit, i32 0, i32 1
  store i64 %lit_len, ptr %f1_ptr, align 4
  %calltmp = call ptr @GoldenFailure(ptr %str_lit)
  %fat_data = insertvalue { ptr, ptr } undef, ptr %calltmp, 0
  %fat_vtable = insertvalue { ptr, ptr } %fat_data, ptr @GoldenFailure_Throwable_vtable, 1
  %throw_data = extractvalue { ptr, ptr } %fat_vtable, 0
  %throw_table = extractvalue { ptr, ptr } %fat_vtable, 1
  call void @eiwa_exc_active_data_set(ptr %throw_data)
  call void @eiwa_exc_active_table_set(ptr %throw_table)
  %exc_get = call ptr @eiwa_exc_top_get()
  %has_handler = icmp ne ptr %exc_get, null
  br i1 %has_handler, label %throw.do, label %throw.unhandled

if.merge:                                         ; preds = %throw.dead, %entry
  %multmp = mul i64 %0, 2
  ret i64 %multmp

throw.do:                                         ; preds = %if.then
  %stack_buf = getelementptr inbounds nuw %EiwaExceptionFrame, ptr %exc_get, i32 0, i32 0
  call void @_longjmp(ptr %stack_buf, i32 1)
  unreachable

throw.unhandled:                                  ; preds = %if.then
  %exc_get8 = call ptr @eiwa_exc_active_data_get()
  %exc_get9 = call ptr @eiwa_exc_active_table_get()
  call void @eiwa_exc_active_data_set(ptr null)
  call void @eiwa_exc_active_table_set(ptr null)
  %unhandled_stderr = call ptr @fdopen(i32 2, ptr @unhandled_wmode)
  %unhandled_nc_ptr = call ptr @getenv(ptr @unhandled_nc)
  %unhandled_has_nc = icmp ne ptr %unhandled_nc_ptr, null
  %unhandled_term_ptr = call ptr @getenv(ptr @unhandled_term)
  %unhandled_term_null = icmp eq ptr %unhandled_term_ptr, null
  %unhandled_safe_term = select i1 %unhandled_term_null, ptr @unhandled_empty, ptr %unhandled_term_ptr
  %unhandled_cmp = call i32 @strcmp(ptr %unhandled_safe_term, ptr @unhandled_dumb)
  %unhandled_dumb_eq = icmp eq i32 %unhandled_cmp, 0
  %unhandled_term_set = xor i1 %unhandled_term_null, true
  %unhandled_is_dumb = and i1 %unhandled_term_set, %unhandled_dumb_eq
  %unhandled_tty = call i32 @isatty(i32 2)
  %unhandled_is_tty = icmp ne i32 %unhandled_tty, 0
  %unhandled_no_nc = xor i1 %unhandled_has_nc, true
  %unhandled_no_dumb = xor i1 %unhandled_is_dumb, true
  %unhandled_colors_ok = and i1 %unhandled_no_nc, %unhandled_no_dumb
  %unhandled_colors = and i1 %unhandled_colors_ok, %unhandled_is_tty
  %unhandled_red = select i1 %unhandled_colors, ptr @unhandled_c_red, ptr @unhandled_c_empty
  %unhandled_bold = select i1 %unhandled_colors, ptr @unhandled_c_bold, ptr @unhandled_c_empty
  %unhandled_cyan = select i1 %unhandled_colors, ptr @unhandled_c_cyan, ptr @unhandled_c_empty
  %unhandled_rst = select i1 %unhandled_colors, ptr @unhandled_c_rst, ptr @unhandled_c_empty
  %unhandled_active = load i32, ptr @eiwa_unhandled_active, align 4
  %unhandled_reentry = icmp ne i32 %unhandled_active, 0
  %unhandled_no_data = icmp eq ptr %exc_get8, null
  %unhandled_no_table = icmp eq ptr %exc_get9, null
  %unhandled_no_exc = or i1 %unhandled_no_data, %unhandled_no_table
  %unhandled_use_fallback = or i1 %unhandled_reentry, %unhandled_no_exc
  br i1 %unhandled_use_fallback, label %unhandled.fallback, label %unhandled.report

unhandled.report:                                 ; preds = %throw.unhandled
  store i32 1, ptr @eiwa_unhandled_active, align 4
  %unhandled_type_eq = icmp eq ptr %exc_get9, @GoldenFailure_Throwable_vtable
  %unhandled_type_sel = select i1 %unhandled_type_eq, ptr @unhandled_type, ptr @unhandled_type_dflt
  %unhandled_type_eq10 = icmp eq ptr %exc_get9, @exceptions_AssertionException_Throwable_vtable
  %unhandled_type_sel11 = select i1 %unhandled_type_eq10, ptr @unhandled_type.34, ptr %unhandled_type_sel
  %unhandled_type_eq12 = icmp eq ptr %exc_get9, @AssertionException_Throwable_vtable
  %unhandled_type_sel13 = select i1 %unhandled_type_eq12, ptr @unhandled_type.35, ptr %unhandled_type_sel11
  %unhandled_type_eq14 = icmp eq ptr %exc_get9, @exceptions_Exception_Throwable_vtable
  %unhandled_type_sel15 = select i1 %unhandled_type_eq14, ptr @unhandled_type.36, ptr %unhandled_type_sel13
  %unhandled_type_eq16 = icmp eq ptr %exc_get9, @Exception_Throwable_vtable
  %unhandled_type_sel17 = select i1 %unhandled_type_eq16, ptr @unhandled_type.37, ptr %unhandled_type_sel15
  %unhandled_type_eq18 = icmp eq ptr %exc_get9, @exceptions_EmbedReturn_ControlFlow_vtable
  %unhandled_type_sel19 = select i1 %unhandled_type_eq18, ptr @unhandled_type.38, ptr %unhandled_type_sel17
  %unhandled_type_eq20 = icmp eq ptr %exc_get9, @EmbedReturn_ControlFlow_vtable
  %unhandled_type_sel21 = select i1 %unhandled_type_eq20, ptr @unhandled_type.39, ptr %unhandled_type_sel19
  %unhandled_slot = getelementptr ptr, ptr %exc_get9, i64 0
  %unhandled_fn = load ptr, ptr %unhandled_slot, align 8
  %unhandled_fn_null = icmp eq ptr %unhandled_fn, null
  %unhandled_fn_sel = select i1 %unhandled_fn_null, ptr @eiwa_unhandled_nomsg, ptr %unhandled_fn
  %unhandled_msg_obj = call ptr %unhandled_fn_sel(ptr %exc_get8)
  %unhandled_msg_null = icmp eq ptr %unhandled_msg_obj, null
  br i1 %unhandled_msg_null, label %unhandled.msgfb, label %unhandled.msgok

unhandled.fallback:                               ; preds = %throw.unhandled
  %1 = call i32 (ptr, ptr, ...) @fprintf(ptr %unhandled_stderr, ptr @unhandled_fmt1d, ptr %unhandled_red, ptr %unhandled_rst, ptr %unhandled_bold, ptr @unhandled_detail, ptr %unhandled_rst)
  %2 = call i32 (ptr, ptr, ...) @fprintf(ptr %unhandled_stderr, ptr @unhandled_hintfmt, ptr %unhandled_cyan, ptr %unhandled_rst)
  call void @exit(i32 1)
  unreachable

unhandled.msgok:                                  ; preds = %unhandled.report
  %unhandled_field0 = load ptr, ptr %unhandled_msg_obj, align 8
  %unhandled_chars_null = icmp eq ptr %unhandled_field0, null
  %unhandled_chars_sel = select i1 %unhandled_chars_null, ptr @unhandled_no_msg, ptr %unhandled_field0
  br label %unhandled.print

unhandled.msgfb:                                  ; preds = %unhandled.report
  br label %unhandled.print

unhandled.print:                                  ; preds = %unhandled.msgfb, %unhandled.msgok
  %unhandled_chars = phi ptr [ @unhandled_no_msg, %unhandled.msgfb ], [ %unhandled_chars_sel, %unhandled.msgok ]
  %3 = call i32 (ptr, ptr, ...) @fprintf(ptr %unhandled_stderr, ptr @unhandled_fmt1, ptr %unhandled_red, ptr %unhandled_rst, ptr %unhandled_bold, ptr %unhandled_type_sel21, ptr %unhandled_chars, ptr %unhandled_rst)
  %4 = call i32 (ptr, ptr, ...) @fprintf(ptr %unhandled_stderr, ptr @unhandled_hintfmt, ptr %unhandled_cyan, ptr %unhandled_rst)
  call void @exit(i32 1)
  unreachable

throw.cont:                                       ; No predecessors!
  unreachable

throw.dead:                                       ; No predecessors!
  br label %if.merge
}
