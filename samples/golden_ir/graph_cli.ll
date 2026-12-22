%helpers_Dependency = type { ptr, ptr, ptr, ptr, ptr, ptr, ptr, ptr }
%helpers_ProjectContext = type { ptr, ptr, ptr, ptr, ptr, ptr, i1 }
%helpers_CliArgs = type { ptr, ptr, ptr, ptr, ptr }
define ptr @helpers_parseArgs() {
entry:
  %arr_alloc = call ptr @GC_malloc(i64 16)
  %size_ptr = getelementptr i64, ptr %arr_alloc, i64 0
  store i64 0, ptr %size_ptr, align 4
  %cap_ptr = getelementptr i64, ptr %arr_alloc, i64 1
  store i64 0, ptr %cap_ptr, align 4
  %list_alloc = call ptr @GC_malloc(i64 16)
  %items = getelementptr inbounds nuw %collections_List_String, ptr %list_alloc, i32 0, i32 0
  store ptr %arr_alloc, ptr %items, align 8
  %calltmp = call ptr @collections_MutableList_String(ptr %list_alloc)
  %arr_alloc1 = call ptr @GC_malloc(i64 16)
  %size_ptr2 = getelementptr i64, ptr %arr_alloc1, i64 0
  store i64 0, ptr %size_ptr2, align 4
  %cap_ptr3 = getelementptr i64, ptr %arr_alloc1, i64 1
  store i64 0, ptr %cap_ptr3, align 4
  %list_alloc4 = call ptr @GC_malloc(i64 16)
  %items5 = getelementptr inbounds nuw %collections_List_String, ptr %list_alloc4, i32 0, i32 0
  store ptr %arr_alloc1, ptr %items5, align 8
  %calltmp6 = call ptr @collections_MutableList_String(ptr %list_alloc4)
  %arr_alloc7 = call ptr @GC_malloc(i64 16)
  %size_ptr8 = getelementptr i64, ptr %arr_alloc7, i64 0
  store i64 0, ptr %size_ptr8, align 4
  %cap_ptr9 = getelementptr i64, ptr %arr_alloc7, i64 1
  store i64 0, ptr %cap_ptr9, align 4
  %list_alloc10 = call ptr @GC_malloc(i64 16)
  %items11 = getelementptr inbounds nuw %collections_List_String, ptr %list_alloc10, i32 0, i32 0
  store ptr %arr_alloc7, ptr %items11, align 8
  %calltmp12 = call ptr @collections_MutableList_String(ptr %list_alloc10)
  %arr_alloc13 = call ptr @GC_malloc(i64 16)
  %size_ptr14 = getelementptr i64, ptr %arr_alloc13, i64 0
  store i64 0, ptr %size_ptr14, align 4
  %cap_ptr15 = getelementptr i64, ptr %arr_alloc13, i64 1
  store i64 0, ptr %cap_ptr15, align 4
  %list_alloc16 = call ptr @GC_malloc(i64 16)
  %items17 = getelementptr inbounds nuw %collections_List_String, ptr %list_alloc16, i32 0, i32 0
  store ptr %arr_alloc13, ptr %items17, align 8
  %calltmp18 = call ptr @collections_MutableList_String(ptr %list_alloc16)
  %arr_alloc19 = call ptr @GC_malloc(i64 16)
  %size_ptr20 = getelementptr i64, ptr %arr_alloc19, i64 0
  store i64 0, ptr %size_ptr20, align 4
  %cap_ptr21 = getelementptr i64, ptr %arr_alloc19, i64 1
  store i64 0, ptr %cap_ptr21, align 4
  %list_alloc22 = call ptr @GC_malloc(i64 16)
  %items23 = getelementptr inbounds nuw %collections_List_String, ptr %list_alloc22, i32 0, i32 0
  store ptr %arr_alloc19, ptr %items23, align 8
  %calltmp24 = call ptr @collections_MutableList_String(ptr %list_alloc22)
  %calltmp25 = call ptr @helpers_CliArgs(ptr %calltmp, ptr %calltmp6, ptr %calltmp12, ptr %calltmp18, ptr %calltmp24)
  br label %while.cond

while.cond:                                       ; preds = %if.merge105, %entry
  %i.0 = phi i64 [ 2, %entry ], [ %i.1, %if.merge105 ]
  %afterDoubleDash.0 = phi i1 [ false, %entry ], [ %afterDoubleDash.1, %if.merge105 ]
  %calltmp26 = call i64 @process_Process_argsCount()
  %lttmp = icmp slt i64 %i.0, %calltmp26
  br i1 %lttmp, label %while.body, label %while.after

while.body:                                       ; preds = %while.cond
  %calltmp28 = call ptr @process_Process_argAt_Int(i64 %i.0)
  %netmp = icmp ne ptr %calltmp28, null
  br i1 %netmp, label %if.then, label %if.merge

while.after:                                      ; preds = %while.cond
  ret ptr %calltmp25

if.then:                                          ; preds = %while.body
  br i1 %afterDoubleDash.0, label %if.then30, label %if.else

if.merge:                                         ; preds = %if.merge31, %while.body
  %consumedValue.0 = phi i1 [ %consumedValue.1, %if.merge31 ], [ false, %while.body ]
  %afterDoubleDash.1 = phi i1 [ %afterDoubleDash.2, %if.merge31 ], [ %afterDoubleDash.0, %while.body ]
  %addtmp103 = add i64 %i.0, 1
  br i1 %consumedValue.0, label %if.then104, label %if.merge105

if.then30:                                        ; preds = %if.then
  %programArgs = getelementptr inbounds nuw %helpers_CliArgs, ptr %calltmp25, i32 0, i32 4
  %get_val = load ptr, ptr %programArgs, align 8
  call void @collections_MutableList_String_add_String(ptr %get_val, ptr %calltmp28)
  br label %if.merge31

if.else:                                          ; preds = %if.then
  %str_buf = call ptr @GC_malloc_atomic(i64 3)
  %b_ptr = getelementptr i8, ptr %str_buf, i64 0
  store i8 45, ptr %b_ptr, align 1
  %b_ptr33 = getelementptr i8, ptr %str_buf, i64 1
  store i8 45, ptr %b_ptr33, align 1
  %nul_ptr = getelementptr i8, ptr %str_buf, i64 2
  store i8 0, ptr %nul_ptr, align 1
  %str_lit = call ptr @GC_malloc(i64 16)
  %f0_ptr = getelementptr inbounds nuw { ptr, i64 }, ptr %str_lit, i32 0, i32 0
  store ptr %str_buf, ptr %f0_ptr, align 8
  %lit_len = call i64 @strlen(ptr %str_buf)
  %f1_ptr = getelementptr inbounds nuw { ptr, i64 }, ptr %str_lit, i32 0, i32 1
  store i64 %lit_len, ptr %f1_ptr, align 4
  %streq_tmp = call i1 @eiwa_string_equals(ptr %calltmp28, ptr %str_lit)
  br i1 %streq_tmp, label %if.then34, label %if.else35

if.merge31:                                       ; preds = %if.merge36, %if.then30
  %consumedValue.1 = phi i1 [ false, %if.then30 ], [ %consumedValue.2, %if.merge36 ]
  %afterDoubleDash.2 = phi i1 [ %afterDoubleDash.0, %if.then30 ], [ %afterDoubleDash.3, %if.merge36 ]
  br label %if.merge

if.then34:                                        ; preds = %if.else
  br label %if.merge36

if.else35:                                        ; preds = %if.else
  %str_buf38 = call ptr @GC_malloc_atomic(i64 2)
  %b_ptr39 = getelementptr i8, ptr %str_buf38, i64 0
  store i8 45, ptr %b_ptr39, align 1
  %nul_ptr40 = getelementptr i8, ptr %str_buf38, i64 1
  store i8 0, ptr %nul_ptr40, align 1
  %str_lit41 = call ptr @GC_malloc(i64 16)
  %f0_ptr42 = getelementptr inbounds nuw { ptr, i64 }, ptr %str_lit41, i32 0, i32 0
  store ptr %str_buf38, ptr %f0_ptr42, align 8
  %lit_len43 = call i64 @strlen(ptr %str_buf38)
  %f1_ptr44 = getelementptr inbounds nuw { ptr, i64 }, ptr %str_lit41, i32 0, i32 1
  store i64 %lit_len43, ptr %f1_ptr44, align 4
  %calltmp45 = call i1 @helpers_startsWith_String_String(ptr %calltmp28, ptr %str_lit41)
  br i1 %calltmp45, label %if.then46, label %if.else47

if.merge36:                                       ; preds = %if.merge48, %if.then34
  %consumedValue.2 = phi i1 [ false, %if.then34 ], [ %consumedValue.3, %if.merge48 ]
  %afterDoubleDash.3 = phi i1 [ true, %if.then34 ], [ %afterDoubleDash.0, %if.merge48 ]
  br label %if.merge31

if.then46:                                        ; preds = %if.else35
  %str_buf50 = call ptr @GC_malloc_atomic(i64 2)
  %b_ptr51 = getelementptr i8, ptr %str_buf50, i64 0
  store i8 61, ptr %b_ptr51, align 1
  %nul_ptr52 = getelementptr i8, ptr %str_buf50, i64 1
  store i8 0, ptr %nul_ptr52, align 1
  %str_lit53 = call ptr @GC_malloc(i64 16)
  %f0_ptr54 = getelementptr inbounds nuw { ptr, i64 }, ptr %str_lit53, i32 0, i32 0
  store ptr %str_buf50, ptr %f0_ptr54, align 8
  %lit_len55 = call i64 @strlen(ptr %str_buf50)
  %f1_ptr56 = getelementptr inbounds nuw { ptr, i64 }, ptr %str_lit53, i32 0, i32 1
  store i64 %lit_len55, ptr %f1_ptr56, align 4
  %method_tmp = call i64 @core_String_indexOf(ptr %calltmp28, ptr %str_lit53, i64 0)
  %netmp57 = icmp ne i64 %method_tmp, -1
  br i1 %netmp57, label %if.then58, label %if.else59

if.else47:                                        ; preds = %if.else35
  %positionals = getelementptr inbounds nuw %helpers_CliArgs, ptr %calltmp25, i32 0, i32 0
  %get_val100 = load ptr, ptr %positionals, align 8
  call void @collections_MutableList_String_add_String(ptr %get_val100, ptr %calltmp28)
  br label %if.merge48

if.merge48:                                       ; preds = %if.else47, %if.merge60
  %consumedValue.3 = phi i1 [ %consumedValue.4, %if.merge60 ], [ false, %if.else47 ]
  br label %if.merge36

if.then58:                                        ; preds = %if.then46
  %keys = getelementptr inbounds nuw %helpers_CliArgs, ptr %calltmp25, i32 0, i32 2
  %get_val62 = load ptr, ptr %keys, align 8
  %method_tmp65 = call ptr @core_String_substring(ptr %calltmp28, i64 0, i64 %method_tmp)
  call void @collections_MutableList_String_add_String(ptr %get_val62, ptr %method_tmp65)
  %values = getelementptr inbounds nuw %helpers_CliArgs, ptr %calltmp25, i32 0, i32 3
  %get_val67 = load ptr, ptr %values, align 8
  %addtmp = add i64 %method_tmp, 1
  %str_len_ptr = getelementptr inbounds nuw { ptr, i64 }, ptr %calltmp28, i32 0, i32 1
  %str_len = load i64, ptr %str_len_ptr, align 4
  %method_tmp71 = call ptr @core_String_substring(ptr %calltmp28, i64 %addtmp, i64 %str_len)
  call void @collections_MutableList_String_add_String(ptr %get_val67, ptr %method_tmp71)
  br label %if.merge60

if.else59:                                        ; preds = %if.then46
  %calltmp73 = call i1 @helpers_isValueOption_String(ptr %calltmp28)
  br i1 %calltmp73, label %if.then74, label %if.else75

if.merge60:                                       ; preds = %if.merge76, %if.then58
  %consumedValue.4 = phi i1 [ false, %if.then58 ], [ %consumedValue.5, %if.merge76 ]
  br label %if.merge48

if.then74:                                        ; preds = %if.else59
  %addtmp78 = add i64 %i.0, 1
  %calltmp79 = call ptr @process_Process_argAt_Int(i64 %addtmp78)
  %netmp80 = icmp ne ptr %calltmp79, null
  br i1 %netmp80, label %if.then81, label %if.else82

if.else75:                                        ; preds = %if.else59
  %flags96 = getelementptr inbounds nuw %helpers_CliArgs, ptr %calltmp25, i32 0, i32 1
  %get_val97 = load ptr, ptr %flags96, align 8
  call void @collections_MutableList_String_add_String(ptr %get_val97, ptr %calltmp28)
  br label %if.merge76

if.merge76:                                       ; preds = %if.else75, %if.merge83
  %consumedValue.5 = phi i1 [ %consumedValue.6, %if.merge83 ], [ false, %if.else75 ]
  br label %if.merge60

if.then81:                                        ; preds = %if.then74
  %keys85 = getelementptr inbounds nuw %helpers_CliArgs, ptr %calltmp25, i32 0, i32 2
  %get_val86 = load ptr, ptr %keys85, align 8
  call void @collections_MutableList_String_add_String(ptr %get_val86, ptr %calltmp28)
  %values89 = getelementptr inbounds nuw %helpers_CliArgs, ptr %calltmp25, i32 0, i32 3
  %get_val90 = load ptr, ptr %values89, align 8
  call void @collections_MutableList_String_add_String(ptr %get_val90, ptr %calltmp79)
  br label %if.merge83

if.else82:                                        ; preds = %if.then74
  %flags = getelementptr inbounds nuw %helpers_CliArgs, ptr %calltmp25, i32 0, i32 1
  %get_val93 = load ptr, ptr %flags, align 8
  call void @collections_MutableList_String_add_String(ptr %get_val93, ptr %calltmp28)
  br label %if.merge83

if.merge83:                                       ; preds = %if.else82, %if.then81
  %consumedValue.6 = phi i1 [ true, %if.then81 ], [ false, %if.else82 ]
  br label %if.merge76

if.then104:                                       ; preds = %if.merge
  %addtmp107 = add i64 %addtmp103, 1
  br label %if.merge105

if.merge105:                                      ; preds = %if.then104, %if.merge
  %i.1 = phi i64 [ %addtmp107, %if.then104 ], [ %addtmp103, %if.merge ]
  br label %while.cond
}
define ptr @helpers_stripInlineComment_String(ptr %0) {
entry:
  br label %while.cond

while.cond:                                       ; preds = %if.merge, %entry
  %inDouble.0 = phi i1 [ false, %entry ], [ %inDouble.1, %if.merge ]
  %i.0 = phi i64 [ 0, %entry ], [ %addtmp84, %if.merge ]
  %inSingle.0 = phi i1 [ false, %entry ], [ %inSingle.1, %if.merge ]
  %str_len_ptr = getelementptr inbounds nuw { ptr, i64 }, ptr %0, i32 0, i32 1
  %str_len = load i64, ptr %str_len_ptr, align 4
  %lttmp = icmp slt i64 %i.0, %str_len
  br i1 %lttmp, label %while.body, label %while.after

while.body:                                       ; preds = %while.cond
  %addtmp = add i64 %i.0, 1
  %method_tmp = call ptr @core_String_substring(ptr %0, i64 %i.0, i64 %addtmp)
  %str_buf = call ptr @GC_malloc_atomic(i64 2)
  %b_ptr = getelementptr i8, ptr %str_buf, i64 0
  store i8 39, ptr %b_ptr, align 1
  %nul_ptr = getelementptr i8, ptr %str_buf, i64 1
  store i8 0, ptr %nul_ptr, align 1
  %str_lit = call ptr @GC_malloc(i64 16)
  %f0_ptr = getelementptr inbounds nuw { ptr, i64 }, ptr %str_lit, i32 0, i32 0
  store ptr %str_buf, ptr %f0_ptr, align 8
  %lit_len = call i64 @strlen(ptr %str_buf)
  %f1_ptr = getelementptr inbounds nuw { ptr, i64 }, ptr %str_lit, i32 0, i32 1
  store i64 %lit_len, ptr %f1_ptr, align 4
  %streq_tmp = call i1 @eiwa_string_equals(ptr %method_tmp, ptr %str_lit)
  br i1 %streq_tmp, label %sc_rhs, label %sc_merge

while.after:                                      ; preds = %while.cond
  ret ptr %0

sc_rhs:                                           ; preds = %while.body
  %eqtmp = icmp eq i1 %inDouble.0, false
  br label %sc_merge

sc_merge:                                         ; preds = %sc_rhs, %while.body
  %sc_res = phi i1 [ false, %while.body ], [ %eqtmp, %sc_rhs ]
  br i1 %sc_res, label %if.then, label %if.else

if.then:                                          ; preds = %sc_merge
  %eqtmp4 = icmp eq i1 %inSingle.0, false
  br label %if.merge

if.else:                                          ; preds = %sc_merge
  %str_buf6 = call ptr @GC_malloc_atomic(i64 2)
  %b_ptr7 = getelementptr i8, ptr %str_buf6, i64 0
  store i8 34, ptr %b_ptr7, align 1
  %nul_ptr8 = getelementptr i8, ptr %str_buf6, i64 1
  store i8 0, ptr %nul_ptr8, align 1
  %str_lit9 = call ptr @GC_malloc(i64 16)
  %f0_ptr10 = getelementptr inbounds nuw { ptr, i64 }, ptr %str_lit9, i32 0, i32 0
  store ptr %str_buf6, ptr %f0_ptr10, align 8
  %lit_len11 = call i64 @strlen(ptr %str_buf6)
  %f1_ptr12 = getelementptr inbounds nuw { ptr, i64 }, ptr %str_lit9, i32 0, i32 1
  store i64 %lit_len11, ptr %f1_ptr12, align 4
  %streq_tmp13 = call i1 @eiwa_string_equals(ptr %method_tmp, ptr %str_lit9)
  br i1 %streq_tmp13, label %sc_rhs14, label %sc_merge15

if.merge:                                         ; preds = %if.merge21, %if.then
  %inDouble.1 = phi i1 [ %inDouble.0, %if.then ], [ %inDouble.2, %if.merge21 ]
  %inSingle.1 = phi i1 [ %eqtmp4, %if.then ], [ %inSingle.0, %if.merge21 ]
  %addtmp84 = add i64 %i.0, 1
  br label %while.cond

sc_rhs14:                                         ; preds = %if.else
  %eqtmp17 = icmp eq i1 %inSingle.0, false
  br label %sc_merge15

sc_merge15:                                       ; preds = %sc_rhs14, %if.else
  %sc_res18 = phi i1 [ false, %if.else ], [ %eqtmp17, %sc_rhs14 ]
  br i1 %sc_res18, label %if.then19, label %if.else20

if.then19:                                        ; preds = %sc_merge15
  %eqtmp23 = icmp eq i1 %inDouble.0, false
  br label %if.merge21

if.else20:                                        ; preds = %sc_merge15
  %str_buf25 = call ptr @GC_malloc_atomic(i64 2)
  %b_ptr26 = getelementptr i8, ptr %str_buf25, i64 0
  store i8 35, ptr %b_ptr26, align 1
  %nul_ptr27 = getelementptr i8, ptr %str_buf25, i64 1
  store i8 0, ptr %nul_ptr27, align 1
  %str_lit28 = call ptr @GC_malloc(i64 16)
  %f0_ptr29 = getelementptr inbounds nuw { ptr, i64 }, ptr %str_lit28, i32 0, i32 0
  store ptr %str_buf25, ptr %f0_ptr29, align 8
  %lit_len30 = call i64 @strlen(ptr %str_buf25)
  %f1_ptr31 = getelementptr inbounds nuw { ptr, i64 }, ptr %str_lit28, i32 0, i32 1
  store i64 %lit_len30, ptr %f1_ptr31, align 4
  %streq_tmp32 = call i1 @eiwa_string_equals(ptr %method_tmp, ptr %str_lit28)
  br i1 %streq_tmp32, label %sc_rhs33, label %sc_merge34

if.merge21:                                       ; preds = %if.merge44, %if.then19
  %inDouble.2 = phi i1 [ %eqtmp23, %if.then19 ], [ %inDouble.0, %if.merge44 ]
  br label %if.merge

sc_rhs33:                                         ; preds = %if.else20
  %eqtmp36 = icmp eq i1 %inSingle.0, false
  br label %sc_merge34

sc_merge34:                                       ; preds = %sc_rhs33, %if.else20
  %sc_res37 = phi i1 [ false, %if.else20 ], [ %eqtmp36, %sc_rhs33 ]
  br i1 %sc_res37, label %sc_rhs38, label %sc_merge39

sc_rhs38:                                         ; preds = %sc_merge34
  %eqtmp41 = icmp eq i1 %inDouble.0, false
  br label %sc_merge39

sc_merge39:                                       ; preds = %sc_rhs38, %sc_merge34
  %sc_res42 = phi i1 [ false, %sc_merge34 ], [ %eqtmp41, %sc_rhs38 ]
  br i1 %sc_res42, label %if.then43, label %if.merge44

if.then43:                                        ; preds = %sc_merge39
  %eqtmp46 = icmp eq i64 %i.0, 0
  br i1 %eqtmp46, label %sc_merge48, label %sc_rhs47

if.merge44:                                       ; preds = %if.merge79, %sc_merge39
  br label %if.merge21

sc_rhs47:                                         ; preds = %if.then43
  %subtmp = sub i64 %i.0, 1
  %method_tmp52 = call ptr @core_String_substring(ptr %0, i64 %subtmp, i64 %i.0)
  %str_buf53 = call ptr @GC_malloc_atomic(i64 2)
  %b_ptr54 = getelementptr i8, ptr %str_buf53, i64 0
  store i8 32, ptr %b_ptr54, align 1
  %nul_ptr55 = getelementptr i8, ptr %str_buf53, i64 1
  store i8 0, ptr %nul_ptr55, align 1
  %str_lit56 = call ptr @GC_malloc(i64 16)
  %f0_ptr57 = getelementptr inbounds nuw { ptr, i64 }, ptr %str_lit56, i32 0, i32 0
  store ptr %str_buf53, ptr %f0_ptr57, align 8
  %lit_len58 = call i64 @strlen(ptr %str_buf53)
  %f1_ptr59 = getelementptr inbounds nuw { ptr, i64 }, ptr %str_lit56, i32 0, i32 1
  store i64 %lit_len58, ptr %f1_ptr59, align 4
  %streq_tmp60 = call i1 @eiwa_string_equals(ptr %method_tmp52, ptr %str_lit56)
  br label %sc_merge48

sc_merge48:                                       ; preds = %sc_rhs47, %if.then43
  %sc_res61 = phi i1 [ true, %if.then43 ], [ %streq_tmp60, %sc_rhs47 ]
  br i1 %sc_res61, label %sc_merge63, label %sc_rhs62

sc_rhs62:                                         ; preds = %sc_merge48
  %subtmp66 = sub i64 %i.0, 1
  %method_tmp68 = call ptr @core_String_substring(ptr %0, i64 %subtmp66, i64 %i.0)
  %str_buf69 = call ptr @GC_malloc_atomic(i64 2)
  %b_ptr70 = getelementptr i8, ptr %str_buf69, i64 0
  store i8 9, ptr %b_ptr70, align 1
  %nul_ptr71 = getelementptr i8, ptr %str_buf69, i64 1
  store i8 0, ptr %nul_ptr71, align 1
  %str_lit72 = call ptr @GC_malloc(i64 16)
  %f0_ptr73 = getelementptr inbounds nuw { ptr, i64 }, ptr %str_lit72, i32 0, i32 0
  store ptr %str_buf69, ptr %f0_ptr73, align 8
  %lit_len74 = call i64 @strlen(ptr %str_buf69)
  %f1_ptr75 = getelementptr inbounds nuw { ptr, i64 }, ptr %str_lit72, i32 0, i32 1
  store i64 %lit_len74, ptr %f1_ptr75, align 4
  %streq_tmp76 = call i1 @eiwa_string_equals(ptr %method_tmp68, ptr %str_lit72)
  br label %sc_merge63

sc_merge63:                                       ; preds = %sc_rhs62, %sc_merge48
  %sc_res77 = phi i1 [ true, %sc_merge48 ], [ %streq_tmp76, %sc_rhs62 ]
  br i1 %sc_res77, label %if.then78, label %if.merge79

if.then78:                                        ; preds = %sc_merge63
  %method_tmp82 = call ptr @core_String_substring(ptr %0, i64 0, i64 %i.0)
  ret ptr %method_tmp82

if.merge79:                                       ; preds = %sc_merge63
  br label %if.merge44
}
define i32 @__eiwa_prog_main() {
entry:
  %calltmp = call ptr @process_Process_argAt_Int(i64 1)
  %eqtmp = icmp eq ptr %calltmp, null
  br i1 %eqtmp, label %if.then, label %if.merge

if.then:                                          ; preds = %entry
  call void @helpers_printHelp()
  call void @system_exit_Int(i64 1)
  br label %if.merge

if.merge:                                         ; preds = %if.then, %entry
  %notnull_tmp = icmp ne ptr %calltmp, null
  %notnull_sel = select i1 %notnull_tmp, ptr %calltmp, ptr null
  %str_buf = call ptr @GC_malloc_atomic(i64 7)
  %b_ptr = getelementptr i8, ptr %str_buf, i64 0
  store i8 45, ptr %b_ptr, align 1
  %b_ptr2 = getelementptr i8, ptr %str_buf, i64 1
  store i8 45, ptr %b_ptr2, align 1
  %b_ptr3 = getelementptr i8, ptr %str_buf, i64 2
  store i8 104, ptr %b_ptr3, align 1
  %b_ptr4 = getelementptr i8, ptr %str_buf, i64 3
  store i8 101, ptr %b_ptr4, align 1
  %b_ptr5 = getelementptr i8, ptr %str_buf, i64 4
  store i8 108, ptr %b_ptr5, align 1
  %b_ptr6 = getelementptr i8, ptr %str_buf, i64 5
  store i8 112, ptr %b_ptr6, align 1
  %nul_ptr = getelementptr i8, ptr %str_buf, i64 6
  store i8 0, ptr %nul_ptr, align 1
  %str_lit = call ptr @GC_malloc(i64 16)
  %f0_ptr = getelementptr inbounds nuw { ptr, i64 }, ptr %str_lit, i32 0, i32 0
  store ptr %str_buf, ptr %f0_ptr, align 8
  %lit_len = call i64 @strlen(ptr %str_buf)
  %f1_ptr = getelementptr inbounds nuw { ptr, i64 }, ptr %str_lit, i32 0, i32 1
  store i64 %lit_len, ptr %f1_ptr, align 4
  %when_streq = call i1 @eiwa_string_equals(ptr %notnull_sel, ptr %str_lit)
  %str_buf7 = call ptr @GC_malloc_atomic(i64 3)
  %b_ptr8 = getelementptr i8, ptr %str_buf7, i64 0
  store i8 45, ptr %b_ptr8, align 1
  %b_ptr9 = getelementptr i8, ptr %str_buf7, i64 1
  store i8 104, ptr %b_ptr9, align 1
  %nul_ptr10 = getelementptr i8, ptr %str_buf7, i64 2
  store i8 0, ptr %nul_ptr10, align 1
  %str_lit11 = call ptr @GC_malloc(i64 16)
  %f0_ptr12 = getelementptr inbounds nuw { ptr, i64 }, ptr %str_lit11, i32 0, i32 0
  store ptr %str_buf7, ptr %f0_ptr12, align 8
  %lit_len13 = call i64 @strlen(ptr %str_buf7)
  %f1_ptr14 = getelementptr inbounds nuw { ptr, i64 }, ptr %str_lit11, i32 0, i32 1
  store i64 %lit_len13, ptr %f1_ptr14, align 4
  %when_streq16 = call i1 @eiwa_string_equals(ptr %notnull_sel, ptr %str_lit11)
  %when_or = or i1 %when_streq, %when_streq16
  br i1 %when_or, label %when.body, label %when.next

when.merge:                                       ; preds = %when.body147, %when.body131, %when.body115, %when.body99, %when.body86, %when.body72, %when.body17, %when.body
  ret i32 0

when.body:                                        ; preds = %if.merge
  call void @helpers_printHelp()
  br label %when.merge

when.next:                                        ; preds = %if.merge
  %str_buf19 = call ptr @GC_malloc_atomic(i64 6)
  %b_ptr20 = getelementptr i8, ptr %str_buf19, i64 0
  store i8 98, ptr %b_ptr20, align 1
  %b_ptr21 = getelementptr i8, ptr %str_buf19, i64 1
  store i8 117, ptr %b_ptr21, align 1
  %b_ptr22 = getelementptr i8, ptr %str_buf19, i64 2
  store i8 105, ptr %b_ptr22, align 1
  %b_ptr23 = getelementptr i8, ptr %str_buf19, i64 3
  store i8 108, ptr %b_ptr23, align 1
  %b_ptr24 = getelementptr i8, ptr %str_buf19, i64 4
  store i8 100, ptr %b_ptr24, align 1
  %nul_ptr25 = getelementptr i8, ptr %str_buf19, i64 5
  store i8 0, ptr %nul_ptr25, align 1
  %str_lit26 = call ptr @GC_malloc(i64 16)
  %f0_ptr27 = getelementptr inbounds nuw { ptr, i64 }, ptr %str_lit26, i32 0, i32 0
  store ptr %str_buf19, ptr %f0_ptr27, align 8
  %lit_len28 = call i64 @strlen(ptr %str_buf19)
  %f1_ptr29 = getelementptr inbounds nuw { ptr, i64 }, ptr %str_lit26, i32 0, i32 1
  store i64 %lit_len28, ptr %f1_ptr29, align 4
  %when_streq31 = call i1 @eiwa_string_equals(ptr %notnull_sel, ptr %str_lit26)
  %str_buf32 = call ptr @GC_malloc_atomic(i64 4)
  %b_ptr33 = getelementptr i8, ptr %str_buf32, i64 0
  store i8 114, ptr %b_ptr33, align 1
  %b_ptr34 = getelementptr i8, ptr %str_buf32, i64 1
  store i8 117, ptr %b_ptr34, align 1
  %b_ptr35 = getelementptr i8, ptr %str_buf32, i64 2
  store i8 110, ptr %b_ptr35, align 1
  %nul_ptr36 = getelementptr i8, ptr %str_buf32, i64 3
  store i8 0, ptr %nul_ptr36, align 1
  %str_lit37 = call ptr @GC_malloc(i64 16)
  %f0_ptr38 = getelementptr inbounds nuw { ptr, i64 }, ptr %str_lit37, i32 0, i32 0
  store ptr %str_buf32, ptr %f0_ptr38, align 8
  %lit_len39 = call i64 @strlen(ptr %str_buf32)
  %f1_ptr40 = getelementptr inbounds nuw { ptr, i64 }, ptr %str_lit37, i32 0, i32 1
  store i64 %lit_len39, ptr %f1_ptr40, align 4
  %when_streq42 = call i1 @eiwa_string_equals(ptr %notnull_sel, ptr %str_lit37)
  %str_buf43 = call ptr @GC_malloc_atomic(i64 5)
  %b_ptr44 = getelementptr i8, ptr %str_buf43, i64 0
  store i8 116, ptr %b_ptr44, align 1
  %b_ptr45 = getelementptr i8, ptr %str_buf43, i64 1
  store i8 101, ptr %b_ptr45, align 1
  %b_ptr46 = getelementptr i8, ptr %str_buf43, i64 2
  store i8 115, ptr %b_ptr46, align 1
  %b_ptr47 = getelementptr i8, ptr %str_buf43, i64 3
  store i8 116, ptr %b_ptr47, align 1
  %nul_ptr48 = getelementptr i8, ptr %str_buf43, i64 4
  store i8 0, ptr %nul_ptr48, align 1
  %str_lit49 = call ptr @GC_malloc(i64 16)
  %f0_ptr50 = getelementptr inbounds nuw { ptr, i64 }, ptr %str_lit49, i32 0, i32 0
  store ptr %str_buf43, ptr %f0_ptr50, align 8
  %lit_len51 = call i64 @strlen(ptr %str_buf43)
  %f1_ptr52 = getelementptr inbounds nuw { ptr, i64 }, ptr %str_lit49, i32 0, i32 1
  store i64 %lit_len51, ptr %f1_ptr52, align 4
  %when_streq54 = call i1 @eiwa_string_equals(ptr %notnull_sel, ptr %str_lit49)
  %str_buf55 = call ptr @GC_malloc_atomic(i64 6)
  %b_ptr56 = getelementptr i8, ptr %str_buf55, i64 0
  store i8 99, ptr %b_ptr56, align 1
  %b_ptr57 = getelementptr i8, ptr %str_buf55, i64 1
  store i8 104, ptr %b_ptr57, align 1
  %b_ptr58 = getelementptr i8, ptr %str_buf55, i64 2
  store i8 101, ptr %b_ptr58, align 1
  %b_ptr59 = getelementptr i8, ptr %str_buf55, i64 3
  store i8 99, ptr %b_ptr59, align 1
  %b_ptr60 = getelementptr i8, ptr %str_buf55, i64 4
  store i8 107, ptr %b_ptr60, align 1
  %nul_ptr61 = getelementptr i8, ptr %str_buf55, i64 5
  store i8 0, ptr %nul_ptr61, align 1
  %str_lit62 = call ptr @GC_malloc(i64 16)
  %f0_ptr63 = getelementptr inbounds nuw { ptr, i64 }, ptr %str_lit62, i32 0, i32 0
  store ptr %str_buf55, ptr %f0_ptr63, align 8
  %lit_len64 = call i64 @strlen(ptr %str_buf55)
  %f1_ptr65 = getelementptr inbounds nuw { ptr, i64 }, ptr %str_lit62, i32 0, i32 1
  store i64 %lit_len64, ptr %f1_ptr65, align 4
  %when_streq67 = call i1 @eiwa_string_equals(ptr %notnull_sel, ptr %str_lit62)
  %when_or68 = or i1 %when_streq31, %when_streq42
  %when_or69 = or i1 %when_or68, %when_streq54
  %when_or70 = or i1 %when_or69, %when_streq67
  br i1 %when_or70, label %when.body17, label %when.next18

when.body17:                                      ; preds = %when.next
  call void @helpers_compilerCommand_String(ptr %notnull_sel)
  br label %when.merge

when.next18:                                      ; preds = %when.next
  %str_buf74 = call ptr @GC_malloc_atomic(i64 5)
  %b_ptr75 = getelementptr i8, ptr %str_buf74, i64 0
  store i8 105, ptr %b_ptr75, align 1
  %b_ptr76 = getelementptr i8, ptr %str_buf74, i64 1
  store i8 110, ptr %b_ptr76, align 1
  %b_ptr77 = getelementptr i8, ptr %str_buf74, i64 2
  store i8 105, ptr %b_ptr77, align 1
  %b_ptr78 = getelementptr i8, ptr %str_buf74, i64 3
  store i8 116, ptr %b_ptr78, align 1
  %nul_ptr79 = getelementptr i8, ptr %str_buf74, i64 4
  store i8 0, ptr %nul_ptr79, align 1
  %str_lit80 = call ptr @GC_malloc(i64 16)
  %f0_ptr81 = getelementptr inbounds nuw { ptr, i64 }, ptr %str_lit80, i32 0, i32 0
  store ptr %str_buf74, ptr %f0_ptr81, align 8
  %lit_len82 = call i64 @strlen(ptr %str_buf74)
  %f1_ptr83 = getelementptr inbounds nuw { ptr, i64 }, ptr %str_lit80, i32 0, i32 1
  store i64 %lit_len82, ptr %f1_ptr83, align 4
  %when_streq85 = call i1 @eiwa_string_equals(ptr %notnull_sel, ptr %str_lit80)
  br i1 %when_streq85, label %when.body72, label %when.next73

when.body72:                                      ; preds = %when.next18
  call void @helpers_initCommand()
  br label %when.merge

when.next73:                                      ; preds = %when.next18
  %str_buf88 = call ptr @GC_malloc_atomic(i64 4)
  %b_ptr89 = getelementptr i8, ptr %str_buf88, i64 0
  store i8 97, ptr %b_ptr89, align 1
  %b_ptr90 = getelementptr i8, ptr %str_buf88, i64 1
  store i8 100, ptr %b_ptr90, align 1
  %b_ptr91 = getelementptr i8, ptr %str_buf88, i64 2
  store i8 100, ptr %b_ptr91, align 1
  %nul_ptr92 = getelementptr i8, ptr %str_buf88, i64 3
  store i8 0, ptr %nul_ptr92, align 1
  %str_lit93 = call ptr @GC_malloc(i64 16)
  %f0_ptr94 = getelementptr inbounds nuw { ptr, i64 }, ptr %str_lit93, i32 0, i32 0
  store ptr %str_buf88, ptr %f0_ptr94, align 8
  %lit_len95 = call i64 @strlen(ptr %str_buf88)
  %f1_ptr96 = getelementptr inbounds nuw { ptr, i64 }, ptr %str_lit93, i32 0, i32 1
  store i64 %lit_len95, ptr %f1_ptr96, align 4
  %when_streq98 = call i1 @eiwa_string_equals(ptr %notnull_sel, ptr %str_lit93)
  br i1 %when_streq98, label %when.body86, label %when.next87

when.body86:                                      ; preds = %when.next73
  call void @helpers_addCommand()
  br label %when.merge

when.next87:                                      ; preds = %when.next73
  %str_buf101 = call ptr @GC_malloc_atomic(i64 7)
  %b_ptr102 = getelementptr i8, ptr %str_buf101, i64 0
  store i8 114, ptr %b_ptr102, align 1
  %b_ptr103 = getelementptr i8, ptr %str_buf101, i64 1
  store i8 101, ptr %b_ptr103, align 1
  %b_ptr104 = getelementptr i8, ptr %str_buf101, i64 2
  store i8 109, ptr %b_ptr104, align 1
  %b_ptr105 = getelementptr i8, ptr %str_buf101, i64 3
  store i8 111, ptr %b_ptr105, align 1
  %b_ptr106 = getelementptr i8, ptr %str_buf101, i64 4
  store i8 118, ptr %b_ptr106, align 1
  %b_ptr107 = getelementptr i8, ptr %str_buf101, i64 5
  store i8 101, ptr %b_ptr107, align 1
  %nul_ptr108 = getelementptr i8, ptr %str_buf101, i64 6
  store i8 0, ptr %nul_ptr108, align 1
  %str_lit109 = call ptr @GC_malloc(i64 16)
  %f0_ptr110 = getelementptr inbounds nuw { ptr, i64 }, ptr %str_lit109, i32 0, i32 0
  store ptr %str_buf101, ptr %f0_ptr110, align 8
  %lit_len111 = call i64 @strlen(ptr %str_buf101)
  %f1_ptr112 = getelementptr inbounds nuw { ptr, i64 }, ptr %str_lit109, i32 0, i32 1
  store i64 %lit_len111, ptr %f1_ptr112, align 4
  %when_streq114 = call i1 @eiwa_string_equals(ptr %notnull_sel, ptr %str_lit109)
  br i1 %when_streq114, label %when.body99, label %when.next100

when.body99:                                      ; preds = %when.next87
  call void @helpers_removeCommand()
  br label %when.merge

when.next100:                                     ; preds = %when.next87
  %str_buf117 = call ptr @GC_malloc_atomic(i64 7)
  %b_ptr118 = getelementptr i8, ptr %str_buf117, i64 0
  store i8 102, ptr %b_ptr118, align 1
  %b_ptr119 = getelementptr i8, ptr %str_buf117, i64 1
  store i8 114, ptr %b_ptr119, align 1
  %b_ptr120 = getelementptr i8, ptr %str_buf117, i64 2
  store i8 101, ptr %b_ptr120, align 1
  %b_ptr121 = getelementptr i8, ptr %str_buf117, i64 3
  store i8 101, ptr %b_ptr121, align 1
  %b_ptr122 = getelementptr i8, ptr %str_buf117, i64 4
  store i8 122, ptr %b_ptr122, align 1
  %b_ptr123 = getelementptr i8, ptr %str_buf117, i64 5
  store i8 101, ptr %b_ptr123, align 1
  %nul_ptr124 = getelementptr i8, ptr %str_buf117, i64 6
  store i8 0, ptr %nul_ptr124, align 1
  %str_lit125 = call ptr @GC_malloc(i64 16)
  %f0_ptr126 = getelementptr inbounds nuw { ptr, i64 }, ptr %str_lit125, i32 0, i32 0
  store ptr %str_buf117, ptr %f0_ptr126, align 8
  %lit_len127 = call i64 @strlen(ptr %str_buf117)
  %f1_ptr128 = getelementptr inbounds nuw { ptr, i64 }, ptr %str_lit125, i32 0, i32 1
  store i64 %lit_len127, ptr %f1_ptr128, align 4
  %when_streq130 = call i1 @eiwa_string_equals(ptr %notnull_sel, ptr %str_lit125)
  br i1 %when_streq130, label %when.body115, label %when.next116

when.body115:                                     ; preds = %when.next100
  call void @helpers_freezeCommand()
  br label %when.merge

when.next116:                                     ; preds = %when.next100
  %str_buf133 = call ptr @GC_malloc_atomic(i64 7)
  %b_ptr134 = getelementptr i8, ptr %str_buf133, i64 0
  store i8 117, ptr %b_ptr134, align 1
  %b_ptr135 = getelementptr i8, ptr %str_buf133, i64 1
  store i8 112, ptr %b_ptr135, align 1
  %b_ptr136 = getelementptr i8, ptr %str_buf133, i64 2
  store i8 100, ptr %b_ptr136, align 1
  %b_ptr137 = getelementptr i8, ptr %str_buf133, i64 3
  store i8 97, ptr %b_ptr137, align 1
  %b_ptr138 = getelementptr i8, ptr %str_buf133, i64 4
  store i8 116, ptr %b_ptr138, align 1
  %b_ptr139 = getelementptr i8, ptr %str_buf133, i64 5
  store i8 101, ptr %b_ptr139, align 1
  %nul_ptr140 = getelementptr i8, ptr %str_buf133, i64 6
  store i8 0, ptr %nul_ptr140, align 1
  %str_lit141 = call ptr @GC_malloc(i64 16)
  %f0_ptr142 = getelementptr inbounds nuw { ptr, i64 }, ptr %str_lit141, i32 0, i32 0
  store ptr %str_buf133, ptr %f0_ptr142, align 8
  %lit_len143 = call i64 @strlen(ptr %str_buf133)
  %f1_ptr144 = getelementptr inbounds nuw { ptr, i64 }, ptr %str_lit141, i32 0, i32 1
  store i64 %lit_len143, ptr %f1_ptr144, align 4
  %when_streq146 = call i1 @eiwa_string_equals(ptr %notnull_sel, ptr %str_lit141)
  br i1 %when_streq146, label %when.body131, label %when.next132

when.body131:                                     ; preds = %when.next116
  call void @helpers_updateCommand()
  br label %when.merge

when.next132:                                     ; preds = %when.next116
  br label %when.body147

when.body147:                                     ; preds = %when.next132
  %str_buf148 = call ptr @GC_malloc_atomic(i64 18)
  %b_ptr149 = getelementptr i8, ptr %str_buf148, i64 0
  store i8 85, ptr %b_ptr149, align 1
  %b_ptr150 = getelementptr i8, ptr %str_buf148, i64 1
  store i8 110, ptr %b_ptr150, align 1
  %b_ptr151 = getelementptr i8, ptr %str_buf148, i64 2
  store i8 107, ptr %b_ptr151, align 1
  %b_ptr152 = getelementptr i8, ptr %str_buf148, i64 3
  store i8 110, ptr %b_ptr152, align 1
  %b_ptr153 = getelementptr i8, ptr %str_buf148, i64 4
  store i8 111, ptr %b_ptr153, align 1
  %b_ptr154 = getelementptr i8, ptr %str_buf148, i64 5
  store i8 119, ptr %b_ptr154, align 1
  %b_ptr155 = getelementptr i8, ptr %str_buf148, i64 6
  store i8 110, ptr %b_ptr155, align 1
  %b_ptr156 = getelementptr i8, ptr %str_buf148, i64 7
  store i8 32, ptr %b_ptr156, align 1
  %b_ptr157 = getelementptr i8, ptr %str_buf148, i64 8
  store i8 99, ptr %b_ptr157, align 1
  %b_ptr158 = getelementptr i8, ptr %str_buf148, i64 9
  store i8 111, ptr %b_ptr158, align 1
  %b_ptr159 = getelementptr i8, ptr %str_buf148, i64 10
  store i8 109, ptr %b_ptr159, align 1
  %b_ptr160 = getelementptr i8, ptr %str_buf148, i64 11
  store i8 109, ptr %b_ptr160, align 1
  %b_ptr161 = getelementptr i8, ptr %str_buf148, i64 12
  store i8 97, ptr %b_ptr161, align 1
  %b_ptr162 = getelementptr i8, ptr %str_buf148, i64 13
  store i8 110, ptr %b_ptr162, align 1
  %b_ptr163 = getelementptr i8, ptr %str_buf148, i64 14
  store i8 100, ptr %b_ptr163, align 1
  %b_ptr164 = getelementptr i8, ptr %str_buf148, i64 15
  store i8 58, ptr %b_ptr164, align 1
  %b_ptr165 = getelementptr i8, ptr %str_buf148, i64 16
  store i8 32, ptr %b_ptr165, align 1
  %nul_ptr166 = getelementptr i8, ptr %str_buf148, i64 17
  store i8 0, ptr %nul_ptr166, align 1
  %str_lit167 = call ptr @GC_malloc(i64 16)
  %f0_ptr168 = getelementptr inbounds nuw { ptr, i64 }, ptr %str_lit167, i32 0, i32 0
  store ptr %str_buf148, ptr %f0_ptr168, align 8
  %lit_len169 = call i64 @strlen(ptr %str_buf148)
  %f1_ptr170 = getelementptr inbounds nuw { ptr, i64 }, ptr %str_lit167, i32 0, i32 1
  store i64 %lit_len169, ptr %f1_ptr170, align 4
  %l_null = icmp eq ptr %str_lit167, null
  %r_null = icmp eq ptr %notnull_sel, null
  %str_buf172 = call ptr @GC_malloc_atomic(i64 1)
  %nul_ptr173 = getelementptr i8, ptr %str_buf172, i64 0
  store i8 0, ptr %nul_ptr173, align 1
  %str_lit174 = call ptr @GC_malloc(i64 16)
  %f0_ptr175 = getelementptr inbounds nuw { ptr, i64 }, ptr %str_lit174, i32 0, i32 0
  store ptr %str_buf172, ptr %f0_ptr175, align 8
  %lit_len176 = call i64 @strlen(ptr %str_buf172)
  %f1_ptr177 = getelementptr inbounds nuw { ptr, i64 }, ptr %str_lit174, i32 0, i32 1
  store i64 %lit_len176, ptr %f1_ptr177, align 4
  %safe_left = select i1 %l_null, ptr %str_lit174, ptr %str_lit167
  %safe_right = select i1 %r_null, ptr %str_lit174, ptr %notnull_sel
  %a_data_ptr = getelementptr inbounds nuw { ptr, i64 }, ptr %safe_left, i32 0, i32 0
  %a_data = load ptr, ptr %a_data_ptr, align 8
  %a_len_ptr = getelementptr inbounds nuw { ptr, i64 }, ptr %safe_left, i32 0, i32 1
  %a_len = load i64, ptr %a_len_ptr, align 4
  %b_data_ptr = getelementptr inbounds nuw { ptr, i64 }, ptr %safe_right, i32 0, i32 0
  %b_data = load ptr, ptr %b_data_ptr, align 8
  %b_len_ptr = getelementptr inbounds nuw { ptr, i64 }, ptr %safe_right, i32 0, i32 1
  %b_len = load i64, ptr %b_len_ptr, align 4
  %concat_len = add i64 %a_len, %b_len
  %concat_alloc = add i64 %concat_len, 1
  %concat_buf = call ptr @GC_malloc_atomic(i64 %concat_alloc)
  %mc1 = call ptr @memcpy(ptr %concat_buf, ptr %a_data, i64 %a_len)
  %buf_offset = getelementptr i8, ptr %concat_buf, i64 %a_len
  %mc2 = call ptr @memcpy(ptr %buf_offset, ptr %b_data, i64 %b_len)
  %nul_ptr178 = getelementptr i8, ptr %concat_buf, i64 %concat_len
  store i8 0, ptr %nul_ptr178, align 1
  %str_inst_alloc = call ptr @GC_malloc(i64 16)
  %f0_ptr179 = getelementptr inbounds nuw { ptr, i64 }, ptr %str_inst_alloc, i32 0, i32 0
  store ptr %concat_buf, ptr %f0_ptr179, align 8
  %f1_ptr180 = getelementptr inbounds nuw { ptr, i64 }, ptr %str_inst_alloc, i32 0, i32 1
  store i64 %concat_len, ptr %f1_ptr180, align 4
  %fat_data = insertvalue { ptr, ptr } undef, ptr %str_inst_alloc, 0
  %fat_vtable = insertvalue { ptr, ptr } %fat_data, ptr @core_String_Stringable_vtable, 1
  call void @io_println_core_StringableOpt({ ptr, ptr } %fat_vtable)
  call void @helpers_printHelp()
  call void @system_exit_Int(i64 1)
  br label %when.merge
}
