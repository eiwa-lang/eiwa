define i64 @GoldenAdd_Int_Int(i64 %0, i64 %1) {
entry:
  %addtmp = add i64 %0, %1
  ret i64 %addtmp
}
define i64 @GoldenBits_Int_Int(i64 %0, i64 %1) {
entry:
  %bitandtmp = and i64 %0, %1
  %shltmp = shl i64 %0, 2
  %bitortmp = or i64 %bitandtmp, %shltmp
  %ashrtmp = ashr i64 %1, 1
  %bitxortmp = xor i64 %bitortmp, %ashrtmp
  ret i64 %bitxortmp
}
define i64 @GoldenNot_Int(i64 %0) {
entry:
  %bittmp = xor i64 %0, -1
  ret i64 %bittmp
}
