#include "diag_helpers.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#ifdef _WIN32
#include <io.h>
#else
#include <unistd.h>
#endif

int eiwa_diag_use_colors(void) {
    if (getenv("NO_COLOR") != NULL) return 0;
    const char *term = getenv("TERM");
    if (term != NULL && strcmp(term, "dumb") == 0) return 0;
#ifdef _WIN32
    return _isatty(_fileno(stderr)) != 0;
#else
    return isatty(2) != 0;
#endif
}

void eiwa_diag_write(const char *data, int length) {
    if (data == NULL || length <= 0) return;
    fwrite(data, 1, (size_t)length, stderr);
    fflush(stderr);
}
