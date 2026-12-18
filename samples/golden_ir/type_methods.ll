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

entry3:                                           ; No predecessors!
  %this4 = alloca ptr, align 8
  store ptr %0, ptr %this4, align 8
  %this_val25 = load ptr, ptr %this4, align 8
  %x6 = getelementptr inbounds nuw %GoldenPoint, ptr %this_val25, i32 0, i32 0
  %prop_val7 = load i64, ptr %x6, align 4
  %this_val28 = load ptr, ptr %this4, align 8
  %y9 = getelementptr inbounds nuw %GoldenPoint, ptr %this_val28, i32 0, i32 1
  %prop_val10 = load i64, ptr %y9, align 4
  %addtmp11 = add i64 %prop_val7, %prop_val10
  ret i64 %addtmp11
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

entry5:                                           ; No predecessors!
  %this6 = alloca ptr, align 8
  store ptr %0, ptr %this6, align 8
  %k7 = alloca i64, align 8
  store i64 %1, ptr %k7, align 4
  %this_val28 = load ptr, ptr %this6, align 8
  %x9 = getelementptr inbounds nuw %GoldenPoint, ptr %this_val28, i32 0, i32 0
  %prop_val10 = load i64, ptr %x9, align 4
  %k_val11 = load i64, ptr %k7, align 4
  %multmp12 = mul i64 %prop_val10, %k_val11
  %this_val213 = load ptr, ptr %this6, align 8
  %y14 = getelementptr inbounds nuw %GoldenPoint, ptr %this_val213, i32 0, i32 1
  %prop_val15 = load i64, ptr %y14, align 4
  %k_val16 = load i64, ptr %k7, align 4
  %multmp17 = mul i64 %prop_val15, %k_val16
  %calltmp18 = call ptr @GoldenPoint(i64 %multmp12, i64 %multmp17)
  ret ptr %calltmp18
}
