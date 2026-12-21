%GoldenPoint = type { i64, i64 }
define ptr @GoldenPoint(i64 %0, i64 %1) {
entry:
  %raw_inst = call ptr @GC_malloc(i64 ptrtoint (ptr getelementptr (%GoldenPoint, ptr null, i32 1) to i64))
  %field_gep = getelementptr inbounds nuw %GoldenPoint, ptr %raw_inst, i32 0, i32 0
  store i64 %0, ptr %field_gep, align 4
  %field_gep1 = getelementptr inbounds nuw %GoldenPoint, ptr %raw_inst, i32 0, i32 1
  store i64 %1, ptr %field_gep1, align 4
  ret ptr %raw_inst
}
define i64 @GoldenPoint_sum(ptr %0) {
entry:
  %x = getelementptr inbounds nuw %GoldenPoint, ptr %0, i32 0, i32 0
  %prop_val = load i64, ptr %x, align 4
  %y = getelementptr inbounds nuw %GoldenPoint, ptr %0, i32 0, i32 1
  %prop_val2 = load i64, ptr %y, align 4
  %addtmp = add i64 %prop_val, %prop_val2
  ret i64 %addtmp
}
define ptr @GoldenPoint_scaled(ptr %0, i64 %1) {
entry:
  %x = getelementptr inbounds nuw %GoldenPoint, ptr %0, i32 0, i32 0
  %prop_val = load i64, ptr %x, align 4
  %multmp = mul i64 %prop_val, %1
  %y = getelementptr inbounds nuw %GoldenPoint, ptr %0, i32 0, i32 1
  %prop_val2 = load i64, ptr %y, align 4
  %multmp4 = mul i64 %prop_val2, %1
  %calltmp = call ptr @GoldenPoint(i64 %multmp, i64 %multmp4)
  ret ptr %calltmp
}
