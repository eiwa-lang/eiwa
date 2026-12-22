%GoldenMode = type { ptr, i64, ptr }
@GoldenMode_FAST = global ptr null
@GoldenMode_SAFE = global ptr null
@GoldenMode_OFF = global ptr null
define i64 @GoldenModeBonus_GoldenMode(ptr %0) {
entry:
  %obj_var_load = load ptr, ptr @GoldenMode_FAST, align 8
  %when_val_eq = icmp eq ptr %0, %obj_var_load
  br i1 %when_val_eq, label %when.body, label %when.next

when.merge:                                       ; preds = %when.body11, %when.body6, %when.body1, %when.body
  %when_res.0 = phi i64 [ 3, %when.body ], [ 2, %when.body1 ], [ 0, %when.body6 ], [ 1, %when.body11 ]
  ret i64 %when_res.0

when.body:                                        ; preds = %entry
  br label %when.merge

when.next:                                        ; preds = %entry
  %obj_var_load3 = load ptr, ptr @GoldenMode_SAFE, align 8
  %when_val_eq5 = icmp eq ptr %0, %obj_var_load3
  br i1 %when_val_eq5, label %when.body1, label %when.next2

when.body1:                                       ; preds = %when.next
  br label %when.merge

when.next2:                                       ; preds = %when.next
  %obj_var_load8 = load ptr, ptr @GoldenMode_OFF, align 8
  %when_val_eq10 = icmp eq ptr %0, %obj_var_load8
  br i1 %when_val_eq10, label %when.body6, label %when.next7

when.body6:                                       ; preds = %when.next2
  br label %when.merge

when.next7:                                       ; preds = %when.next2
  br label %when.body11

when.body11:                                      ; preds = %when.next7
  br label %when.merge
}
