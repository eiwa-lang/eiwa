define i64 @GoldenSumTo_Int(i64 %0) {
entry:
  br label %while.cond

while.cond:                                       ; preds = %if.merge, %entry
  %total.0 = phi i64 [ 0, %entry ], [ %total.1, %if.merge ]
  %i.0 = phi i64 [ 0, %entry ], [ %addtmp5, %if.merge ]
  %lttmp = icmp slt i64 %i.0, %0
  br i1 %lttmp, label %while.body, label %while.after

while.body:                                       ; preds = %while.cond
  %remtmp = srem i64 %i.0, 2
  %eqtmp = icmp eq i64 %remtmp, 0
  br i1 %eqtmp, label %if.then, label %if.else

while.after:                                      ; preds = %while.cond
  ret i64 %total.0

if.then:                                          ; preds = %while.body
  %addtmp = add i64 %total.0, %i.0
  br label %if.merge

if.else:                                          ; preds = %while.body
  %subtmp = sub i64 %total.0, 1
  br label %if.merge

if.merge:                                         ; preds = %if.else, %if.then
  %total.1 = phi i64 [ %addtmp, %if.then ], [ %subtmp, %if.else ]
  %addtmp5 = add i64 %i.0, 1
  br label %while.cond
}
