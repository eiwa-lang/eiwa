%server_MemberHit = type { ptr, i64, ptr, ptr, i1 }
%store_OpenDoc = type { ptr, ptr, i64 }
%analysis_Symbol = type { ptr, ptr, i64, ptr, ptr }
%analysis_Import = type { ptr, ptr }
%analysis_ImportPath = type { ptr, i64, i64, i64 }
%deps_Dep = type { ptr, ptr, ptr }
%diagnostics_Diag = type { ptr, i64, i64, i64, ptr }
@server_Server_shutdownRequested = global i1 false
@store_DocStore_docs = global ptr null
@store_Workspace_root = global ptr null
@toolchain_Toolchain_stdDir = global ptr null
@toolchain_Toolchain_probed = global i1 false
@index_StdIndex_ready = global i1 false
@index_StdIndex_files = global ptr null
@index_StdIndex_contracts = global ptr null
@index_StdIndex_contractFiles = global ptr null
define ptr @analysis_takeName_String(ptr %0) {
entry:
  %str_buf = call ptr @GC_malloc_atomic(i64 1)
  %nul_ptr = getelementptr i8, ptr %str_buf, i64 0
  store i8 0, ptr %nul_ptr, align 1
  %str_lit = call ptr @GC_malloc(i64 16)
  %f0_ptr = getelementptr inbounds nuw { ptr, i64 }, ptr %str_lit, i32 0, i32 0
  store ptr %str_buf, ptr %f0_ptr, align 8
  %lit_len = call i64 @strlen(ptr %str_buf)
  %f1_ptr = getelementptr inbounds nuw { ptr, i64 }, ptr %str_lit, i32 0, i32 1
  store i64 %lit_len, ptr %f1_ptr, align 4
  br label %while.cond

while.cond:                                       ; preds = %if.merge60, %entry
  %i.0 = phi i64 [ 0, %entry ], [ %i.1, %if.merge60 ]
  %scanning.0 = phi i1 [ true, %entry ], [ %scanning.1, %if.merge60 ]
  %out.0 = phi ptr [ %str_lit, %entry ], [ %out.1, %if.merge60 ]
  br i1 %scanning.0, label %while.body, label %while.after

while.body:                                       ; preds = %while.cond
  %str_len_ptr = getelementptr inbounds nuw { ptr, i64 }, ptr %0, i32 0, i32 1
  %str_len = load i64, ptr %str_len_ptr, align 4
  %getmp = icmp sge i64 %i.0, %str_len
  br i1 %getmp, label %if.then, label %if.else

while.after:                                      ; preds = %while.cond
  ret ptr %out.0

if.then:                                          ; preds = %while.body
  br label %if.merge

if.else:                                          ; preds = %while.body
  %static_tmp = call ptr @core_String_charAt_Int(ptr %0, i64 %i.0)
  %static_tmp3 = call i1 @core_String_isEmpty(ptr %out.0)
  br i1 %static_tmp3, label %sc_rhs, label %sc_merge

if.merge:                                         ; preds = %if.merge6, %if.then
  %scanning.1 = phi i1 [ false, %if.then ], [ %scanning.2, %if.merge6 ]
  %out.1 = phi ptr [ %out.0, %if.then ], [ %out.2, %if.merge6 ]
  br i1 %scanning.1, label %if.then59, label %if.merge60

sc_rhs:                                           ; preds = %if.else
  %calltmp = call i1 @analysis_isNameStartChar_String(ptr %static_tmp)
  br label %sc_merge

sc_merge:                                         ; preds = %sc_rhs, %if.else
  %sc_res = phi i1 [ false, %if.else ], [ %calltmp, %sc_rhs ]
  br i1 %sc_res, label %if.then4, label %if.else5

if.then4:                                         ; preds = %sc_merge
  %l_null = icmp eq ptr %out.0, null
  %r_null = icmp eq ptr %static_tmp, null
  %str_buf9 = call ptr @GC_malloc_atomic(i64 1)
  %nul_ptr10 = getelementptr i8, ptr %str_buf9, i64 0
  store i8 0, ptr %nul_ptr10, align 1
  %str_lit11 = call ptr @GC_malloc(i64 16)
  %f0_ptr12 = getelementptr inbounds nuw { ptr, i64 }, ptr %str_lit11, i32 0, i32 0
  store ptr %str_buf9, ptr %f0_ptr12, align 8
  %lit_len13 = call i64 @strlen(ptr %str_buf9)
  %f1_ptr14 = getelementptr inbounds nuw { ptr, i64 }, ptr %str_lit11, i32 0, i32 1
  store i64 %lit_len13, ptr %f1_ptr14, align 4
  %safe_left = select i1 %l_null, ptr %str_lit11, ptr %out.0
  %safe_right = select i1 %r_null, ptr %str_lit11, ptr %static_tmp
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
  %nul_ptr15 = getelementptr i8, ptr %concat_buf, i64 %concat_len
  store i8 0, ptr %nul_ptr15, align 1
  %str_inst_alloc = call ptr @GC_malloc(i64 16)
  %f0_ptr16 = getelementptr inbounds nuw { ptr, i64 }, ptr %str_inst_alloc, i32 0, i32 0
  store ptr %concat_buf, ptr %f0_ptr16, align 8
  %f1_ptr17 = getelementptr inbounds nuw { ptr, i64 }, ptr %str_inst_alloc, i32 0, i32 1
  store i64 %concat_len, ptr %f1_ptr17, align 4
  br label %if.merge6

if.else5:                                         ; preds = %sc_merge
  %static_tmp19 = call i1 @core_String_isEmpty(ptr %out.0)
  %eqtmp = icmp eq i1 %static_tmp19, false
  br i1 %eqtmp, label %sc_rhs20, label %sc_merge21

if.merge6:                                        ; preds = %if.merge27, %if.then4
  %scanning.2 = phi i1 [ %scanning.0, %if.then4 ], [ %scanning.3, %if.merge27 ]
  %out.2 = phi ptr [ %str_inst_alloc, %if.then4 ], [ %out.3, %if.merge27 ]
  br label %if.merge

sc_rhs20:                                         ; preds = %if.else5
  %calltmp23 = call i1 @analysis_isNameChar_String(ptr %static_tmp)
  br label %sc_merge21

sc_merge21:                                       ; preds = %sc_rhs20, %if.else5
  %sc_res24 = phi i1 [ false, %if.else5 ], [ %calltmp23, %sc_rhs20 ]
  br i1 %sc_res24, label %if.then25, label %if.else26

if.then25:                                        ; preds = %sc_merge21
  %l_null30 = icmp eq ptr %out.0, null
  %r_null31 = icmp eq ptr %static_tmp, null
  %str_buf32 = call ptr @GC_malloc_atomic(i64 1)
  %nul_ptr33 = getelementptr i8, ptr %str_buf32, i64 0
  store i8 0, ptr %nul_ptr33, align 1
  %str_lit34 = call ptr @GC_malloc(i64 16)
  %f0_ptr35 = getelementptr inbounds nuw { ptr, i64 }, ptr %str_lit34, i32 0, i32 0
  store ptr %str_buf32, ptr %f0_ptr35, align 8
  %lit_len36 = call i64 @strlen(ptr %str_buf32)
  %f1_ptr37 = getelementptr inbounds nuw { ptr, i64 }, ptr %str_lit34, i32 0, i32 1
  store i64 %lit_len36, ptr %f1_ptr37, align 4
  %safe_left38 = select i1 %l_null30, ptr %str_lit34, ptr %out.0
  %safe_right39 = select i1 %r_null31, ptr %str_lit34, ptr %static_tmp
  %a_data_ptr40 = getelementptr inbounds nuw { ptr, i64 }, ptr %safe_left38, i32 0, i32 0
  %a_data41 = load ptr, ptr %a_data_ptr40, align 8
  %a_len_ptr42 = getelementptr inbounds nuw { ptr, i64 }, ptr %safe_left38, i32 0, i32 1
  %a_len43 = load i64, ptr %a_len_ptr42, align 4
  %b_data_ptr44 = getelementptr inbounds nuw { ptr, i64 }, ptr %safe_right39, i32 0, i32 0
  %b_data45 = load ptr, ptr %b_data_ptr44, align 8
  %b_len_ptr46 = getelementptr inbounds nuw { ptr, i64 }, ptr %safe_right39, i32 0, i32 1
  %b_len47 = load i64, ptr %b_len_ptr46, align 4
  %concat_len48 = add i64 %a_len43, %b_len47
  %concat_alloc49 = add i64 %concat_len48, 1
  %concat_buf50 = call ptr @GC_malloc_atomic(i64 %concat_alloc49)
  %mc151 = call ptr @memcpy(ptr %concat_buf50, ptr %a_data41, i64 %a_len43)
  %buf_offset52 = getelementptr i8, ptr %concat_buf50, i64 %a_len43
  %mc253 = call ptr @memcpy(ptr %buf_offset52, ptr %b_data45, i64 %b_len47)
  %nul_ptr54 = getelementptr i8, ptr %concat_buf50, i64 %concat_len48
  store i8 0, ptr %nul_ptr54, align 1
  %str_inst_alloc55 = call ptr @GC_malloc(i64 16)
  %f0_ptr56 = getelementptr inbounds nuw { ptr, i64 }, ptr %str_inst_alloc55, i32 0, i32 0
  store ptr %concat_buf50, ptr %f0_ptr56, align 8
  %f1_ptr57 = getelementptr inbounds nuw { ptr, i64 }, ptr %str_inst_alloc55, i32 0, i32 1
  store i64 %concat_len48, ptr %f1_ptr57, align 4
  br label %if.merge27

if.else26:                                        ; preds = %sc_merge21
  br label %if.merge27

if.merge27:                                       ; preds = %if.else26, %if.then25
  %scanning.3 = phi i1 [ %scanning.0, %if.then25 ], [ false, %if.else26 ]
  %out.3 = phi ptr [ %str_inst_alloc55, %if.then25 ], [ %out.0, %if.else26 ]
  br label %if.merge6

if.then59:                                        ; preds = %if.merge
  %addtmp = add i64 %i.0, 1
  br label %if.merge60

if.merge60:                                       ; preds = %if.then59, %if.merge
  %i.1 = phi i64 [ %addtmp, %if.then59 ], [ %i.0, %if.merge ]
  br label %while.cond
}
define ptr @analysis_wordAt_String_Int(ptr %0, i64 %1) {
entry:
  %static_tmp = call i1 @core_String_isEmpty(ptr %0)
  br i1 %static_tmp, label %if.then, label %if.merge

if.then:                                          ; preds = %entry
  %str_buf = call ptr @GC_malloc_atomic(i64 1)
  %nul_ptr = getelementptr i8, ptr %str_buf, i64 0
  store i8 0, ptr %nul_ptr, align 1
  %str_lit = call ptr @GC_malloc(i64 16)
  %f0_ptr = getelementptr inbounds nuw { ptr, i64 }, ptr %str_lit, i32 0, i32 0
  store ptr %str_buf, ptr %f0_ptr, align 8
  %lit_len = call i64 @strlen(ptr %str_buf)
  %f1_ptr = getelementptr inbounds nuw { ptr, i64 }, ptr %str_lit, i32 0, i32 1
  store i64 %lit_len, ptr %f1_ptr, align 4
  ret ptr %str_lit

if.merge:                                         ; preds = %entry
  %str_len_ptr = getelementptr inbounds nuw { ptr, i64 }, ptr %0, i32 0, i32 1
  %str_len = load i64, ptr %str_len_ptr, align 4
  %gttmp = icmp sgt i64 %1, %str_len
  br i1 %gttmp, label %if.then2, label %if.merge3

if.then2:                                         ; preds = %if.merge
  %str_len_ptr5 = getelementptr inbounds nuw { ptr, i64 }, ptr %0, i32 0, i32 1
  %str_len6 = load i64, ptr %str_len_ptr5, align 4
  br label %if.merge3

if.merge3:                                        ; preds = %if.then2, %if.merge
  %pos.0 = phi i64 [ %str_len6, %if.then2 ], [ %1, %if.merge ]
  br label %while.cond

while.cond:                                       ; preds = %if.merge13, %if.merge3
  %start.0 = phi i64 [ %pos.0, %if.merge3 ], [ %subtmp15, %if.merge13 ]
  %gttmp8 = icmp sgt i64 %start.0, 0
  br i1 %gttmp8, label %while.body, label %while.after

while.body:                                       ; preds = %while.cond
  %subtmp = sub i64 %start.0, 1
  %static_tmp11 = call ptr @core_String_charAt_Int(ptr %0, i64 %subtmp)
  %calltmp = call i1 @analysis_isNameChar_String(ptr %static_tmp11)
  br i1 %calltmp, label %if.then12, label %if.else

while.after:                                      ; preds = %if.else, %while.cond
  br label %while.cond17

if.then12:                                        ; preds = %while.body
  %subtmp15 = sub i64 %start.0, 1
  br label %if.merge13

if.else:                                          ; preds = %while.body
  br label %while.after

if.merge13:                                       ; preds = %if.then12
  br label %while.cond

while.cond17:                                     ; preds = %if.merge29, %while.after
  %end.0 = phi i64 [ %pos.0, %while.after ], [ %addtmp, %if.merge29 ]
  %str_len_ptr21 = getelementptr inbounds nuw { ptr, i64 }, ptr %0, i32 0, i32 1
  %str_len22 = load i64, ptr %str_len_ptr21, align 4
  %lttmp = icmp slt i64 %end.0, %str_len22
  br i1 %lttmp, label %while.body18, label %while.after19

while.body18:                                     ; preds = %while.cond17
  %static_tmp25 = call ptr @core_String_charAt_Int(ptr %0, i64 %end.0)
  %calltmp26 = call i1 @analysis_isNameChar_String(ptr %static_tmp25)
  br i1 %calltmp26, label %if.then27, label %if.else28

while.after19:                                    ; preds = %if.else28, %while.cond17
  %getmp = icmp sge i64 %start.0, %end.0
  br i1 %getmp, label %if.then33, label %if.merge34

if.then27:                                        ; preds = %while.body18
  %addtmp = add i64 %end.0, 1
  br label %if.merge29

if.else28:                                        ; preds = %while.body18
  br label %while.after19

if.merge29:                                       ; preds = %if.then27
  br label %while.cond17

if.then33:                                        ; preds = %while.after19
  %str_buf35 = call ptr @GC_malloc_atomic(i64 1)
  %nul_ptr36 = getelementptr i8, ptr %str_buf35, i64 0
  store i8 0, ptr %nul_ptr36, align 1
  %str_lit37 = call ptr @GC_malloc(i64 16)
  %f0_ptr38 = getelementptr inbounds nuw { ptr, i64 }, ptr %str_lit37, i32 0, i32 0
  store ptr %str_buf35, ptr %f0_ptr38, align 8
  %lit_len39 = call i64 @strlen(ptr %str_buf35)
  %f1_ptr40 = getelementptr inbounds nuw { ptr, i64 }, ptr %str_lit37, i32 0, i32 1
  store i64 %lit_len39, ptr %f1_ptr40, align 4
  ret ptr %str_lit37

if.merge34:                                       ; preds = %while.after19
  %method_tmp = call ptr @core_String_substring(ptr %0, i64 %start.0, i64 %end.0)
  ret ptr %method_tmp
}
define ptr @analysis_scanImports_String(ptr %0) {
entry:
  %arr_alloc = call ptr @GC_malloc(i64 16)
  %size_ptr = getelementptr i64, ptr %arr_alloc, i64 0
  store i64 0, ptr %size_ptr, align 4
  %cap_ptr = getelementptr i64, ptr %arr_alloc, i64 1
  store i64 0, ptr %cap_ptr, align 4
  %list_alloc = call ptr @GC_malloc(i64 16)
  %items = getelementptr inbounds nuw %collections_List_analysis_Import, ptr %list_alloc, i32 0, i32 0
  store ptr %arr_alloc, ptr %items, align 8
  %calltmp = call ptr @collections_MutableList_analysis_Import(ptr %list_alloc)
  %str_buf = call ptr @GC_malloc_atomic(i64 2)
  %b_ptr = getelementptr i8, ptr %str_buf, i64 0
  store i8 10, ptr %b_ptr, align 1
  %nul_ptr = getelementptr i8, ptr %str_buf, i64 1
  store i8 0, ptr %nul_ptr, align 1
  %str_lit = call ptr @GC_malloc(i64 16)
  %f0_ptr = getelementptr inbounds nuw { ptr, i64 }, ptr %str_lit, i32 0, i32 0
  store ptr %str_buf, ptr %f0_ptr, align 8
  %lit_len = call i64 @strlen(ptr %str_buf)
  %f1_ptr = getelementptr inbounds nuw { ptr, i64 }, ptr %str_lit, i32 0, i32 1
  store i64 %lit_len, ptr %f1_ptr, align 4
  %static_tmp = call ptr @core_String_split_String(ptr %0, ptr %str_lit)
  br label %while.cond

while.cond:                                       ; preds = %if.merge, %entry
  %i.0 = phi i64 [ 0, %entry ], [ %addtmp112, %if.merge ]
  %method_tmp = call i64 @collections_List_String_size(ptr %static_tmp)
  %lttmp = icmp slt i64 %i.0, %method_tmp
  br i1 %lttmp, label %while.body, label %while.after

while.body:                                       ; preds = %while.cond
  %method_tmp3 = call ptr @collections_List_String_get(ptr %static_tmp, i64 %i.0)
  %static_tmp4 = call ptr @core_String_trim(ptr %method_tmp3)
  %str_buf5 = call ptr @GC_malloc_atomic(i64 3)
  %b_ptr6 = getelementptr i8, ptr %str_buf5, i64 0
  store i8 47, ptr %b_ptr6, align 1
  %b_ptr7 = getelementptr i8, ptr %str_buf5, i64 1
  store i8 47, ptr %b_ptr7, align 1
  %nul_ptr8 = getelementptr i8, ptr %str_buf5, i64 2
  store i8 0, ptr %nul_ptr8, align 1
  %str_lit9 = call ptr @GC_malloc(i64 16)
  %f0_ptr10 = getelementptr inbounds nuw { ptr, i64 }, ptr %str_lit9, i32 0, i32 0
  store ptr %str_buf5, ptr %f0_ptr10, align 8
  %lit_len11 = call i64 @strlen(ptr %str_buf5)
  %f1_ptr12 = getelementptr inbounds nuw { ptr, i64 }, ptr %str_lit9, i32 0, i32 1
  store i64 %lit_len11, ptr %f1_ptr12, align 4
  %static_tmp13 = call i1 @core_String_startsWith_String(ptr %static_tmp4, ptr %str_lit9)
  %eqtmp = icmp eq i1 %static_tmp13, false
  br i1 %eqtmp, label %sc_rhs, label %sc_merge

while.after:                                      ; preds = %while.cond
  %method_tmp114 = call ptr @collections_MutableList_analysis_Import_freeze(ptr %calltmp)
  ret ptr %method_tmp114

sc_rhs:                                           ; preds = %while.body
  %str_buf15 = call ptr @GC_malloc_atomic(i64 8)
  %b_ptr16 = getelementptr i8, ptr %str_buf15, i64 0
  store i8 105, ptr %b_ptr16, align 1
  %b_ptr17 = getelementptr i8, ptr %str_buf15, i64 1
  store i8 109, ptr %b_ptr17, align 1
  %b_ptr18 = getelementptr i8, ptr %str_buf15, i64 2
  store i8 112, ptr %b_ptr18, align 1
  %b_ptr19 = getelementptr i8, ptr %str_buf15, i64 3
  store i8 111, ptr %b_ptr19, align 1
  %b_ptr20 = getelementptr i8, ptr %str_buf15, i64 4
  store i8 114, ptr %b_ptr20, align 1
  %b_ptr21 = getelementptr i8, ptr %str_buf15, i64 5
  store i8 116, ptr %b_ptr21, align 1
  %b_ptr22 = getelementptr i8, ptr %str_buf15, i64 6
  store i8 32, ptr %b_ptr22, align 1
  %nul_ptr23 = getelementptr i8, ptr %str_buf15, i64 7
  store i8 0, ptr %nul_ptr23, align 1
  %str_lit24 = call ptr @GC_malloc(i64 16)
  %f0_ptr25 = getelementptr inbounds nuw { ptr, i64 }, ptr %str_lit24, i32 0, i32 0
  store ptr %str_buf15, ptr %f0_ptr25, align 8
  %lit_len26 = call i64 @strlen(ptr %str_buf15)
  %f1_ptr27 = getelementptr inbounds nuw { ptr, i64 }, ptr %str_lit24, i32 0, i32 1
  store i64 %lit_len26, ptr %f1_ptr27, align 4
  %static_tmp28 = call i1 @core_String_startsWith_String(ptr %static_tmp4, ptr %str_lit24)
  br label %sc_merge

sc_merge:                                         ; preds = %sc_rhs, %while.body
  %sc_res = phi i1 [ false, %while.body ], [ %static_tmp28, %sc_rhs ]
  br i1 %sc_res, label %if.then, label %if.merge

if.then:                                          ; preds = %sc_merge
  br label %while.cond31

if.merge:                                         ; preds = %if.merge108, %sc_merge
  %i.1 = phi i64 [ %j.0, %if.merge108 ], [ %i.0, %sc_merge ]
  %addtmp112 = add i64 %i.1, 1
  br label %while.cond

while.cond31:                                     ; preds = %while.body32, %if.then
  %chunk.0 = phi ptr [ %static_tmp4, %if.then ], [ %str_inst_alloc102, %while.body32 ]
  %j.0 = phi i64 [ %i.0, %if.then ], [ %addtmp55, %while.body32 ]
  %str_buf34 = call ptr @GC_malloc_atomic(i64 7)
  %b_ptr35 = getelementptr i8, ptr %str_buf34, i64 0
  store i8 102, ptr %b_ptr35, align 1
  %b_ptr36 = getelementptr i8, ptr %str_buf34, i64 1
  store i8 114, ptr %b_ptr36, align 1
  %b_ptr37 = getelementptr i8, ptr %str_buf34, i64 2
  store i8 111, ptr %b_ptr37, align 1
  %b_ptr38 = getelementptr i8, ptr %str_buf34, i64 3
  store i8 109, ptr %b_ptr38, align 1
  %b_ptr39 = getelementptr i8, ptr %str_buf34, i64 4
  store i8 32, ptr %b_ptr39, align 1
  %b_ptr40 = getelementptr i8, ptr %str_buf34, i64 5
  store i8 34, ptr %b_ptr40, align 1
  %nul_ptr41 = getelementptr i8, ptr %str_buf34, i64 6
  store i8 0, ptr %nul_ptr41, align 1
  %str_lit42 = call ptr @GC_malloc(i64 16)
  %f0_ptr43 = getelementptr inbounds nuw { ptr, i64 }, ptr %str_lit42, i32 0, i32 0
  store ptr %str_buf34, ptr %f0_ptr43, align 8
  %lit_len44 = call i64 @strlen(ptr %str_buf34)
  %f1_ptr45 = getelementptr inbounds nuw { ptr, i64 }, ptr %str_lit42, i32 0, i32 1
  store i64 %lit_len44, ptr %f1_ptr45, align 4
  %method_tmp46 = call i64 @core_String_indexOf(ptr %chunk.0, ptr %str_lit42, i64 0)
  %eqtmp47 = icmp eq i64 %method_tmp46, -1
  br i1 %eqtmp47, label %sc_rhs48, label %sc_merge49

while.body32:                                     ; preds = %sc_merge49
  %addtmp55 = add i64 %j.0, 1
  %str_buf57 = call ptr @GC_malloc_atomic(i64 2)
  %b_ptr58 = getelementptr i8, ptr %str_buf57, i64 0
  store i8 32, ptr %b_ptr58, align 1
  %nul_ptr59 = getelementptr i8, ptr %str_buf57, i64 1
  store i8 0, ptr %nul_ptr59, align 1
  %str_lit60 = call ptr @GC_malloc(i64 16)
  %f0_ptr61 = getelementptr inbounds nuw { ptr, i64 }, ptr %str_lit60, i32 0, i32 0
  store ptr %str_buf57, ptr %f0_ptr61, align 8
  %lit_len62 = call i64 @strlen(ptr %str_buf57)
  %f1_ptr63 = getelementptr inbounds nuw { ptr, i64 }, ptr %str_lit60, i32 0, i32 1
  store i64 %lit_len62, ptr %f1_ptr63, align 4
  %l_null = icmp eq ptr %chunk.0, null
  %r_null = icmp eq ptr %str_lit60, null
  %str_buf64 = call ptr @GC_malloc_atomic(i64 1)
  %nul_ptr65 = getelementptr i8, ptr %str_buf64, i64 0
  store i8 0, ptr %nul_ptr65, align 1
  %str_lit66 = call ptr @GC_malloc(i64 16)
  %f0_ptr67 = getelementptr inbounds nuw { ptr, i64 }, ptr %str_lit66, i32 0, i32 0
  store ptr %str_buf64, ptr %f0_ptr67, align 8
  %lit_len68 = call i64 @strlen(ptr %str_buf64)
  %f1_ptr69 = getelementptr inbounds nuw { ptr, i64 }, ptr %str_lit66, i32 0, i32 1
  store i64 %lit_len68, ptr %f1_ptr69, align 4
  %safe_left = select i1 %l_null, ptr %str_lit66, ptr %chunk.0
  %safe_right = select i1 %r_null, ptr %str_lit66, ptr %str_lit60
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
  %nul_ptr70 = getelementptr i8, ptr %concat_buf, i64 %concat_len
  store i8 0, ptr %nul_ptr70, align 1
  %str_inst_alloc = call ptr @GC_malloc(i64 16)
  %f0_ptr71 = getelementptr inbounds nuw { ptr, i64 }, ptr %str_inst_alloc, i32 0, i32 0
  store ptr %concat_buf, ptr %f0_ptr71, align 8
  %f1_ptr72 = getelementptr inbounds nuw { ptr, i64 }, ptr %str_inst_alloc, i32 0, i32 1
  store i64 %concat_len, ptr %f1_ptr72, align 4
  %method_tmp75 = call ptr @collections_List_String_get(ptr %static_tmp, i64 %addtmp55)
  %static_tmp76 = call ptr @core_String_trim(ptr %method_tmp75)
  %l_null77 = icmp eq ptr %str_inst_alloc, null
  %r_null78 = icmp eq ptr %static_tmp76, null
  %str_buf79 = call ptr @GC_malloc_atomic(i64 1)
  %nul_ptr80 = getelementptr i8, ptr %str_buf79, i64 0
  store i8 0, ptr %nul_ptr80, align 1
  %str_lit81 = call ptr @GC_malloc(i64 16)
  %f0_ptr82 = getelementptr inbounds nuw { ptr, i64 }, ptr %str_lit81, i32 0, i32 0
  store ptr %str_buf79, ptr %f0_ptr82, align 8
  %lit_len83 = call i64 @strlen(ptr %str_buf79)
  %f1_ptr84 = getelementptr inbounds nuw { ptr, i64 }, ptr %str_lit81, i32 0, i32 1
  store i64 %lit_len83, ptr %f1_ptr84, align 4
  %safe_left85 = select i1 %l_null77, ptr %str_lit81, ptr %str_inst_alloc
  %safe_right86 = select i1 %r_null78, ptr %str_lit81, ptr %static_tmp76
  %a_data_ptr87 = getelementptr inbounds nuw { ptr, i64 }, ptr %safe_left85, i32 0, i32 0
  %a_data88 = load ptr, ptr %a_data_ptr87, align 8
  %a_len_ptr89 = getelementptr inbounds nuw { ptr, i64 }, ptr %safe_left85, i32 0, i32 1
  %a_len90 = load i64, ptr %a_len_ptr89, align 4
  %b_data_ptr91 = getelementptr inbounds nuw { ptr, i64 }, ptr %safe_right86, i32 0, i32 0
  %b_data92 = load ptr, ptr %b_data_ptr91, align 8
  %b_len_ptr93 = getelementptr inbounds nuw { ptr, i64 }, ptr %safe_right86, i32 0, i32 1
  %b_len94 = load i64, ptr %b_len_ptr93, align 4
  %concat_len95 = add i64 %a_len90, %b_len94
  %concat_alloc96 = add i64 %concat_len95, 1
  %concat_buf97 = call ptr @GC_malloc_atomic(i64 %concat_alloc96)
  %mc198 = call ptr @memcpy(ptr %concat_buf97, ptr %a_data88, i64 %a_len90)
  %buf_offset99 = getelementptr i8, ptr %concat_buf97, i64 %a_len90
  %mc2100 = call ptr @memcpy(ptr %buf_offset99, ptr %b_data92, i64 %b_len94)
  %nul_ptr101 = getelementptr i8, ptr %concat_buf97, i64 %concat_len95
  store i8 0, ptr %nul_ptr101, align 1
  %str_inst_alloc102 = call ptr @GC_malloc(i64 16)
  %f0_ptr103 = getelementptr inbounds nuw { ptr, i64 }, ptr %str_inst_alloc102, i32 0, i32 0
  store ptr %concat_buf97, ptr %f0_ptr103, align 8
  %f1_ptr104 = getelementptr inbounds nuw { ptr, i64 }, ptr %str_inst_alloc102, i32 0, i32 1
  store i64 %concat_len95, ptr %f1_ptr104, align 4
  br label %while.cond31

while.after33:                                    ; preds = %sc_merge49
  %calltmp106 = call ptr @analysis_parseImportChunk_String(ptr %chunk.0)
  %eq_ptr = icmp eq ptr %calltmp106, null
  br i1 %eq_ptr, label %eq_merge, label %eq_guard

sc_rhs48:                                         ; preds = %while.cond31
  %addtmp = add i64 %j.0, 1
  %method_tmp51 = call i64 @collections_List_String_size(ptr %static_tmp)
  %lttmp52 = icmp slt i64 %addtmp, %method_tmp51
  br label %sc_merge49

sc_merge49:                                       ; preds = %sc_rhs48, %while.cond31
  %sc_res53 = phi i1 [ false, %while.cond31 ], [ %lttmp52, %sc_rhs48 ]
  br i1 %sc_res53, label %while.body32, label %while.after33

eq_guard:                                         ; preds = %while.after33
  %eq_a_nz = icmp ne ptr %calltmp106, null
  %eq_both_nz = and i1 %eq_a_nz, false
  br i1 %eq_both_nz, label %eq_call, label %eq_merge

eq_call:                                          ; preds = %eq_guard
  %eq_res = call i1 @analysis_Import_equals(ptr %calltmp106, { ptr, ptr } { ptr null, ptr @analysis_Import_Equatable_vtable })
  br label %eq_merge

eq_merge:                                         ; preds = %eq_call, %eq_guard, %while.after33
  %eq_phi = phi i1 [ true, %while.after33 ], [ false, %eq_guard ], [ %eq_res, %eq_call ]
  %custom_ne_tmp = icmp eq i1 %eq_phi, false
  br i1 %custom_ne_tmp, label %if.then107, label %if.merge108

if.then107:                                       ; preds = %eq_merge
  call void @collections_MutableList_analysis_Import_add_analysis_Import(ptr %calltmp, ptr %calltmp106)
  br label %if.merge108

if.merge108:                                      ; preds = %if.then107, %eq_merge
  br label %if.merge
}
define i32 @__eiwa_prog_main() {
entry:
  br label %while.cond

while.cond:                                       ; preds = %if.merge, %entry
  br i1 true, label %while.body, label %while.after

while.body:                                       ; preds = %while.cond
  %calltmp = call ptr @transport_readMessage()
  %eqtmp = icmp eq ptr %calltmp, null
  br i1 %eqtmp, label %if.then, label %if.merge

while.after:                                      ; preds = %if.then, %while.cond
  ret i32 0

if.then:                                          ; preds = %while.body
  br label %while.after

if.merge:                                         ; preds = %while.body
  call void @server_handleMessage_String(ptr %calltmp)
  br label %while.cond
}
