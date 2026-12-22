int eiwa_neg_one(void) { return -1; }
int eiwa_neg_answer(void) { return -42; }
int eiwa_echo_int(int x) { return x; }
long long eiwa_mix_int(int a, long long b, int c) { return (long long)a + b + (long long)c; }
int eiwa_gt_int_max(long long x) { return x > 2147483647LL ? 1 : 0; }
