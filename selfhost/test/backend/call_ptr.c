long long eiwa_call_i64_2(void *fn, long long a, long long b) {
    long long (*f)(long long, long long) = (long long (*)(long long, long long))fn;
    return f(a, b);
}
