define ptr @GoldenCounter() {
entry:
  %box_ptr = call ptr @GC_malloc(i64 ptrtoint (ptr getelementptr (i64, ptr null, i32 1) to i64))
  store i64 0, ptr %box_ptr, align 4
  %env_mem = call ptr @GC_malloc(i64 ptrtoint (ptr getelementptr ({ ptr }, ptr null, i32 1) to i64))
  %env_field = getelementptr { ptr }, ptr %env_mem, i32 0, i32 0
  store ptr %box_ptr, ptr %env_field, align 8
  %closure_mem = call ptr @GC_malloc(i64 ptrtoint (ptr getelementptr ({ ptr, ptr }, ptr null, i32 1) to i64))
  %fn_ptr_field = getelementptr { ptr, ptr }, ptr %closure_mem, i32 0, i32 0
  store ptr @lambda_anon_0, ptr %fn_ptr_field, align 8
  %env_ptr_field = getelementptr { ptr, ptr }, ptr %closure_mem, i32 0, i32 1
  store ptr %env_mem, ptr %env_ptr_field, align 8
  ret ptr %closure_mem
}
