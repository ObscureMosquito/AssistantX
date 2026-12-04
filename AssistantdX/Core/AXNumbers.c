#include "AXNumbers.h"

#include <ctype.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef struct
{
    const char* start;
    int len;
    char core[32];
    int lead, trail;
} tok;

enum { K_NONE, K_UNIT, K_TEEN, K_TENS, K_HUNDRED, K_THOUSAND, K_AND, K_OH, K_POINT, K_A };

static const char* const UNITS[] = {"zero", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine"};
static const char* const TEENS[] = {"ten",     "eleven",  "twelve",    "thirteen", "fourteen",
                                    "fifteen", "sixteen", "seventeen", "eighteen", "nineteen"};
static const char* const TENS[] = {"twenty", "thirty", "forty", "fifty", "sixty", "seventy", "eighty", "ninety"};
static const char* const ORD_UNITS[] = {"zeroth", "first", "second",  "third",  "fourth",
                                        "fifth",  "sixth", "seventh", "eighth", "ninth"};
static const char* const ORD_TEENS[] = {"tenth",     "eleventh",  "twelfth",     "thirteenth", "fourteenth",
                                        "fifteenth", "sixteenth", "seventeenth", "eighteenth", "nineteenth"};
static const char* const ORD_TENS[] = {"twentieth", "thirtieth",  "fortieth",  "fiftieth",
                                       "sixtieth",  "seventieth", "eightieth", "ninetieth"};
static const char* const MONTHS[] = {"january", "february", "march",     "april",   "may",      "june",
                                     "july",    "august",   "september", "october", "november", "december"};
static const char* const UNITS_ANY[] = {
    "second", "seconds",   "minute",     "minutes",   "hour",       "hours",     "percent",  "degree",  "degrees",
    "dollar", "dollars",   "euro",       "euros",     "pound",      "pounds",    "cent",     "cents",   "mile",
    "miles",  "kilometer", "kilometers", "kilometre", "kilometres", "meter",     "meters",   "metre",   "metres",
    "am",     "pm",        "a.m",        "p.m",       "a.m.",       "p.m.",      "o'clock",  "million", "billion",
    "kilo",   "kilos",     "kilogram",   "kilograms", "gram",       "grams",     "liter",    "liters",  "litre",
    "litres", "inch",      "inches",     "foot",      "feet",       "gigabytes", "megabytes"};
static const char* const UNITS_NOT_ONE[] = {"day", "days", "week", "weeks", "month", "months", "year", "years"};
static const char* const TIME_BEFORE[] = {"at", "from", "to", "until", "till", "by"};
static const char* const JOIN[] = {"and", "to", "or", "through"};

static int in_list(const char* w, const char* const* list, int n)
{
    for (int i = 0; i < n; i++) {
        if (!strcmp(w, list[i])) {
            return i;
        }
    }
    return -1;
}
#define IN(w, list) in_list(w, list, (int)(sizeof(list) / sizeof(list[0])))

static int kind(const char* w, int* val)
{
    int i;
    if ((i = IN(w, UNITS)) >= 0) {
        *val = i;
        return K_UNIT;
    }

    if ((i = IN(w, TEENS)) >= 0) {
        *val = 10 + i;
        return K_TEEN;
    }

    if ((i = IN(w, TENS)) >= 0) {
        *val = 20 + 10 * i;
        return K_TENS;
    }

    if (!strcmp(w, "hundred")) {
        return K_HUNDRED;
    }

    if (!strcmp(w, "thousand")) {
        return K_THOUSAND;
    }

    if (!strcmp(w, "and")) {
        return K_AND;
    }

    if (!strcmp(w, "oh")) {
        *val = 0;
        return K_OH;
    }

    if (!strcmp(w, "point")) {
        return K_POINT;
    }

    if (!strcmp(w, "a")) {
        return K_A;
    }

    return K_NONE;
}

static int ordinal(const char* w)
{
    int i;
    if ((i = IN(w, ORD_UNITS)) >= 1) {
        return i;
    }

    if ((i = IN(w, ORD_TEENS)) >= 0) {
        return 10 + i;
    }

    if ((i = IN(w, ORD_TENS)) >= 0) {
        return 20 + 10 * i;
    }

    return -1;
}

static const char* ord_suffix(long v)
{
    if (v % 100 >= 11 && v % 100 <= 13) {
        return "th";
    }

    return v % 10 == 1 ? "st" : v % 10 == 2 ? "nd" : v % 10 == 3 ? "rd" : "th";
}

static int plain(const tok* t)
{
    return t->trail == 0 && t->lead == 0;
}
static int plain_end(const tok* t)
{
    return t->lead == 0;
}

static int sub100(const tok* t, int n, int i, long* v)
{
    int val, k;
    if (i >= n || !plain_end(&t[i])) {
        return 0;
    }

    k = kind(t[i].core, &val);
    if (k == K_TENS) {
        int v2;
        if (t[i].trail == 0 && i + 1 < n && plain_end(&t[i + 1]) && kind(t[i + 1].core, &v2) == K_UNIT && v2 > 0) {
            *v = val + v2;
            return 2;
        }

        *v = val;
        return 1;
    }

    if (k == K_TEEN || k == K_UNIT) {
        *v = val;
        return 1;
    }

    return 0;
}

static int sub1000(const tok* t, int n, int i, long* v, int* big)
{
    long h = 0, r;
    int val, used = sub100(t, n, i, &h), k;
    if (!used && i < n && plain(&t[i]) && kind(t[i].core, &val) == K_A) {
        h = 1;
        used = 1;
    } else if (!used) {
        return 0;
    }

    if (t[i + used - 1].trail == 0 && i + used < n && plain_end(&t[i + used]) &&
        kind(t[i + used].core, &val) == K_HUNDRED && h >= 1 && h <= 99) {
        long total = h * 100;
        int j = i + used + 1;
        *big = 1;
        if (t[j - 1].trail == 0) {
            int j2 = j;
            if (j2 < n && plain(&t[j2]) && kind(t[j2].core, &val) == K_AND) {
                j2++;
            }

            k = sub100(t, n, j2, &r);
            if (k) {
                *v = total + r;
                return j2 + k - i;
            }
        }

        *v = total;
        return j - i;
    }
    if (kind(t[i].core, &val) == K_A) {
        return 0;
    }

    *v = h;
    return used;
}

static int cardinal(const tok* t, int n, int i, long* v, int* big)
{
    long a, b;
    int val, bb = 0;
    *big = 0;
    int used = sub1000(t, n, i, &a, big);
    if (!used) {
        if (i + 1 < n && plain(&t[i]) && kind(t[i].core, &val) == K_A && plain_end(&t[i + 1]) &&
            kind(t[i + 1].core, &val) == K_THOUSAND) {
            a = 1;
            used = 1;
        } else {
            return 0;
        }
    }

    if (t[i + used - 1].trail == 0 && i + used < n && plain_end(&t[i + used]) &&
        kind(t[i + used].core, &val) == K_THOUSAND && a >= 1 && a <= 999) {
        long total = a * 1000;
        int j = i + used + 1;
        *big = 1;
        if (t[j - 1].trail == 0) {
            int j2 = j;
            if (j2 < n && plain(&t[j2]) && kind(t[j2].core, &val) == K_AND) {
                j2++;
            }

            int k = sub1000(t, n, j2, &b, &bb);
            if (k && b < 1000) {
                *v = total + b;
                return j2 + k - i;
            }
        }

        *v = total;
        return j - i;
    }
    *v = a;
    return used;
}

typedef struct
{
    char* s;
    size_t n, cap;
} sbuf;
static void put(sbuf* b, const char* s, size_t len)
{
    if (b->n + len + 1 > b->cap) {
        b->cap = (b->n + len + 1) * 2;
        b->s = realloc(b->s, b->cap);
    }

    memcpy(b->s + b->n, s, len);
    b->n += len;
    b->s[b->n] = 0;
}
static void puts_(sbuf* b, const char* s)
{
    put(b, s, strlen(s));
}

static void put_number(sbuf* b, long v)
{
    char tmp[32], out[48];
    snprintf(tmp, sizeof tmp, "%ld", v);
    int len = (int)strlen(tmp), o = 0;
    for (int i = 0; i < len; i++) {
        if (v >= 10000 && i > 0 && (len - i) % 3 == 0) {
            out[o++] = ',';
        }

        out[o++] = tmp[i];
    }
    out[o] = 0;
    puts_(b, out);
}

static const char* core_of(const tok* t, int n, int i)
{
    return i >= 0 && i < n ? t[i].core : "";
}

static int unit_after(const tok* t, int n, int i, long v)
{
    const char* w = core_of(t, n, i);
    if (!*w || (i < n && t[i].lead)) {
        return 0;
    }

    if (IN(w, UNITS_ANY) >= 0) {
        return 1;
    }

    if (v != 1 && IN(w, UNITS_NOT_ONE) >= 0) {
        return 1;
    }

    return 0;
}

static char* en_numbers_to_digits(const char* text)
{
    if (!text) {
        return NULL;
    }

    int cap = 64, n = 0;
    tok* t = malloc(sizeof(tok) * (size_t)cap);
    for (const char* p = text; *p;) {
        while (*p == ' ') {
            p++;
        }
        if (!*p) {
            break;
        }

        const char* s = p;
        while (*p && *p != ' ') {
            p++;
        }
        if (n == cap) {
            cap *= 2;
            t = realloc(t, sizeof(tok) * (size_t)cap);
        }

        tok* k = &t[n++];
        k->start = s;
        k->len = (int)(p - s);
        int a = 0, e = k->len;
        while (a < e && !isalnum((unsigned char)s[a]) && (unsigned char)s[a] < 0x80) {
            a++;
        }
        while (e > a && !isalnum((unsigned char)s[e - 1]) && (unsigned char)s[e - 1] < 0x80) {
            e--;
        }
        if (e - a == 3 && (s[a] == 'a' || s[a] == 'p' || s[a] == 'A' || s[a] == 'P') && s[a + 1] == '.' &&
            (s[a + 2] == 'm' || s[a + 2] == 'M') && e < k->len && s[e] == '.') {
            e++;
        }
        k->lead = a;
        k->trail = k->len - e;
        int m = 0;
        for (int i = a; i < e && m < 31; i++) {
            k->core[m++] = (char)tolower((unsigned char)s[i]);
        }
        k->core[m] = 0;
    }
    sbuf out = {NULL, 0, 0};
    put(&out, "", 0);
#define SEP()                                                                                                          \
    do {                                                                                                               \
        if (out.n)                                                                                                     \
            puts_(&out, " ");                                                                                          \
    } while (0)
#define COPY(i)                                                                                                        \
    do {                                                                                                               \
        SEP();                                                                                                         \
        put(&out, t[i].start, (size_t)t[i].len);                                                                       \
    } while (0)
#define TRAIL(i) put(&out, t[i].start + t[i].len - t[i].trail, (size_t)t[i].trail)
    int joined_after = -10;
    for (int i = 0; i < n;) {
        {
            long ov = -1;
            int used = 0, val;
            int o1 = ordinal(t[i].core);
            if (o1 >= 0 && t[i].lead == 0) {
                ov = o1;
                used = 1;
            } else if (t[i].lead == 0 && t[i].trail == 0 && kind(t[i].core, &val) == K_TENS && i + 1 < n &&
                       t[i + 1].lead == 0) {
                int o2 = ordinal(t[i + 1].core);
                if (o2 >= 1 && o2 <= 9) {
                    ov = val + o2;
                    used = 2;
                }
            }
            if (!used && plain(&t[i]) && kind(t[i].core, &val) == K_UNIT && val >= 1 && i + 2 < n && plain(&t[i + 1]) &&
                kind(t[i + 1].core, &(int){0}) == K_HUNDRED) {
                int hundreds = val * 100, k = i + 2, tv;
                if (plain(&t[k]) && kind(t[k].core, &tv) == K_AND && k + 1 < n) {
                    k++;
                }

                int o3 = t[k].lead == 0 ? ordinal(t[k].core) : -1;
                if (o3 >= 1 && o3 <= 99) {
                    ov = hundreds + o3;
                    used = k - i + 1;
                } else if (plain(&t[k]) && kind(t[k].core, &tv) == K_TENS && k + 1 < n && t[k + 1].lead == 0) {
                    int o4 = ordinal(t[k + 1].core);
                    if (o4 >= 1 && o4 <= 9) {
                        ov = hundreds + tv + o4;
                        used = k - i + 2;
                    }
                }
            }
            if (used) {
                int last = i + used - 1;
                int month_near = IN(core_of(t, n, i - 1), MONTHS) >= 0 ||
                                 (t[last].trail == 0 && !strcmp(core_of(t, n, last + 1), "of") &&
                                  IN(core_of(t, n, last + 2), MONTHS) >= 0);
                if (ov >= 10 || (month_near && ov >= 1)) {
                    char tmp[32];
                    SEP();
                    snprintf(tmp, sizeof tmp, "%ld%s", ov, ord_suffix(ov));
                    puts_(&out, tmp);
                    TRAIL(last);
                    i += used;
                    continue;
                }
            }
        }
        long vals[16];
        int big[16], ends[16], oh[16], nr = 0, j = i;
        while (nr < 16 && j < n) {
            long v;
            int b, val, used;
            if (nr > 0 && t[j - 1].trail) {
                break;
            }

            if (j > i && t[j].lead) {
                break;
            }

            if (kind(t[j].core, &val) == K_OH && nr > 0 && plain_end(&t[j]) && j + 1 < n && t[j].trail == 0 &&
                plain_end(&t[j + 1]) && kind(t[j + 1].core, &val) == K_UNIT) {
                vals[nr] = val;
                big[nr] = 0;
                oh[nr] = 1;
                ends[nr] = j + 2;
                nr++;
                j += 2;
                continue;
            }
            used = cardinal(t, n, j, &v, &b);
            if (!used) {
                break;
            }

            vals[nr] = v;
            big[nr] = b;
            oh[nr] = 0;
            ends[nr] = j + used;
            nr++;
            j += used;
        }
        if (nr == 0 || t[i].lead) {
            COPY(i);
            i++;
            continue;
        }

        int last = ends[nr - 1] - 1;
        const char* before = core_of(t, n, i - 1);
        char tmp[64];
        if (nr == 1 && t[last].trail == 0 && last + 2 < n + 1 && !strcmp(core_of(t, n, last + 1), "point") &&
            t[last + 1].trail == 0 && t[last + 1].lead == 0) {
            int q = last + 2, val, nd = 0;
            char digs[24];
            while (q < n && nd < 20 && t[q].lead == 0 &&
                   (kind(t[q].core, &val) == K_UNIT || kind(t[q].core, &val) == K_OH)) {
                digs[nd++] = (char)('0' + val);
                q++;
                if (t[q - 1].trail) {
                    break;
                }
            }
            if (nd > 0) {
                digs[nd] = 0;
                SEP();
                put_number(&out, vals[0]);
                puts_(&out, ".");
                puts_(&out, digs);
                int pct = t[q - 1].trail == 0 && !strcmp(core_of(t, n, q), "percent");
                if (pct) {
                    puts_(&out, "%");
                    TRAIL(q);
                    q++;
                } else {
                    TRAIL(q - 1);
                }

                i = q;
                continue;
            }
        }
        if (nr == 1) {
            long v = vals[0];
            int next = last + 1;
            int has_next = t[last].trail == 0 && next < n;
            int pct = has_next && !strcmp(t[next].core, "percent") && t[next].lead == 0;
            int digits = v >= 10 || big[0] || pct || (has_next && unit_after(t, n, next, v));
            if (big[0] && v >= 100 && v <= 1259 && v % 100 <= 59 && !strcmp(before, "at") &&
                !(has_next && unit_after(t, n, next, v)) && !pct) {
                SEP();
                snprintf(tmp, sizeof tmp, "%ld:%02ld", v / 100, v % 100);
                puts_(&out, tmp);
                TRAIL(last);
                i = last + 1;
                continue;
            }
            if (!digits && v >= 1 && i - 2 == joined_after && plain(&t[i - 1]) && IN(t[i - 1].core, JOIN) >= 0) {
                digits = 1;
            }

            if (!digits && v >= 1 && has_next && plain(&t[next]) && IN(t[next].core, JOIN) >= 0) {
                long v2;
                int b2, u2 = cardinal(t, n, next + 1, &v2, &b2);
                if (u2) {
                    long v3;
                    int b3, e2 = next + 1 + u2;
                    int lone = t[e2 - 1].trail || !cardinal(t, n, e2, &v3, &b3);
                    int p_digits =
                        v2 >= 10 || b2 ||
                        (t[e2 - 1].trail == 0 && (unit_after(t, n, e2, v2) || !strcmp(core_of(t, n, e2), "percent")));
                    if (lone && p_digits) {
                        digits = 1;
                    }
                }
            }

            if (digits) {
                joined_after = last;
            }

            if (!digits) {
                for (int q = i; q <= last; q++) {
                    COPY(q);
                }
                i = last + 1;
                continue;
            }

            SEP();
            put_number(&out, v);
            if (pct) {
                puts_(&out, "%");
                TRAIL(next);
                i = next + 1;
            } else {
                TRAIL(last);
                i = last + 1;
            }

            continue;
        }

        if (nr == 2 && !big[0] && !big[1]) {
            long a = vals[0], b = vals[1];
            int minutes = (b >= 10 && b <= 59 && !oh[1]) || (oh[1] && b <= 9);
            int unit_next = t[last].trail == 0 && unit_after(t, n, last + 1, 2) &&
                            IN(core_of(t, n, last + 1), UNITS_ANY) != IN("am", UNITS_ANY) &&
                            strncmp(core_of(t, n, last + 1), "a.m", 3) && strncmp(core_of(t, n, last + 1), "p.m", 3) &&
                            strcmp(core_of(t, n, last + 1), "pm");
            if (!unit_next && minutes &&
                ((a >= 1 && a <= 12) || (a >= 13 && a <= 23 && IN(before, TIME_BEFORE) >= 0))) {
                SEP();
                snprintf(tmp, sizeof tmp, "%ld:%02ld", a, b);
                puts_(&out, tmp);
                TRAIL(last);
                i = last + 1;
                continue;
            }
            if ((a >= 10 && a <= 99 && ((b >= 10 && b <= 99 && !oh[1]) || oh[1])) ||
                (a >= 1 && a <= 9 && !oh[0] && b >= 60 && b <= 99 && !oh[1] && !unit_next)) {
                SEP();
                snprintf(tmp, sizeof tmp, "%ld%02ld", a, b);
                puts_(&out, tmp);
                TRAIL(last);
                i = last + 1;
                continue;
            }
        }

        {
            int small = 1, counting = nr >= 3;
            for (int q = 0; q < nr; q++) {
                if (big[q] || vals[q] > 99) {
                    small = 0;
                }
            }
            for (int q = 1; q < nr; q++) {
                if (vals[q] - vals[q - 1] != vals[1] - vals[0]) {
                    counting = 0;
                }
            }
            if (counting && labs(vals[1] - vals[0]) != 1) {
                counting = 0;
            }

            if (nr >= 3 && small && !counting && nr <= 12) {
                SEP();
                for (int q = 0; q < nr; q++) {
                    snprintf(tmp, sizeof tmp, oh[q] ? "0%ld" : "%ld", vals[q]);
                    puts_(&out, tmp);
                }
                TRAIL(last);
                i = last + 1;
                continue;
            }

            int from = i;
            for (int q = 0; q < nr; q++) {
                int qlast = ends[q] - 1;
                int digits = nr >= 3 || vals[q] >= 10 || big[q] ||
                             (q == nr - 1 && t[qlast].trail == 0 && unit_after(t, n, qlast + 1, vals[q]));
                if (digits) {
                    SEP();
                    if (oh[q]) {
                        puts_(&out, "0");
                    }

                    put_number(&out, vals[q]);
                    TRAIL(qlast);
                } else {
                    for (int w = from; w <= qlast; w++) {
                        COPY(w);
                    }
                }

                from = ends[q];
            }
            i = last + 1;
            continue;
        }
    }
    free(t);
    return out.s;
}

static void words_sub100(sbuf* b, long v, int ord)
{
    if (v < 10) {
        puts_(b, ord ? ORD_UNITS[v] : UNITS[v]);
    } else if (v < 20) {
        puts_(b, ord ? ORD_TEENS[v - 10] : TEENS[v - 10]);
    } else if (v % 10 == 0) {
        puts_(b, ord ? ORD_TENS[v / 10 - 2] : TENS[v / 10 - 2]);
    } else {
        puts_(b, TENS[v / 10 - 2]);
        puts_(b, " ");
        puts_(b, ord ? ORD_UNITS[v % 10] : UNITS[v % 10]);
    }
}

static void words_sub1000(sbuf* b, long v, int ord)
{
    if (v >= 100) {
        puts_(b, UNITS[v / 100]);
        if (v % 100 == 0) {
            puts_(b, ord ? " hundredth" : " hundred");
            return;
        }

        puts_(b, " hundred ");
    }

    words_sub100(b, v % 100, ord);
}

static void words_cardinal(sbuf* b, long v, int ord)
{
    if (v >= 1000) {
        words_sub1000(b, v / 1000, 0);
        if (v % 1000 == 0) {
            puts_(b, ord ? " thousandth" : " thousand");
            return;
        }

        puts_(b, " thousand ");
    }

    words_sub1000(b, v % 1000, ord);
}

static int is_digit(char c)
{
    return c >= '0' && c <= '9';
}
static int is_letter(char c)
{
    return (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c & 0x80);
}

static char* en_digits_to_words(const char* text)
{
    if (!text) {
        return NULL;
    }

    sbuf out = {0};
    put(&out, "", 0);
    const char* p = text;
    while (*p) {
        if (!is_digit(*p) || (p > text && (is_letter(p[-1]) || is_digit(p[-1])))) {
            put(&out, p, 1);
            p++;
            continue;
        }

        const char* q = p;
        while (is_digit(*q)) {
            q++;
        }
        int digits = (int)(q - p);
        if (digits <= 2 && *q == ':' && is_digit(q[1]) && is_digit(q[2]) && !is_digit(q[3])) {
            long h = strtol(p, NULL, 10), m = strtol(q + 1, NULL, 10);
            if (h <= 24 && m < 60) {
                words_sub100(&out, h, 0);
                if (m > 0) {
                    puts_(&out, m < 10 ? " oh " : " ");
                    words_sub100(&out, m, 0);
                }

                p = q + 3;
                if (is_letter(*p)) {
                    puts_(&out, " ");
                }

                continue;
            }
        }

        char num[16];
        int n = 0, grouped = 0;
        const char* e = q;
        if (digits <= 3 && *p != '0') {
            const char* g = q;
            while (*g == ',' && is_digit(g[1]) && is_digit(g[2]) && is_digit(g[3]) && !is_digit(g[4])) {
                g += 4;
            }
            if (g > q) {
                grouped = 1;
                e = g;
            }
        }

        for (const char* c = p; c < e && n < 15; c++) {
            if (is_digit(*c)) {
                num[n++] = *c;
            }
        }
        num[n] = 0;
        int all = 0;
        for (const char* c = p; c < e; c++) {
            all += is_digit(*c);
        }
        if (all > 6 || (num[0] == '0' && n > 1)) {
            for (const char* c = p; c < q; c++) {
                if (c > p) {
                    puts_(&out, " ");
                }

                puts_(&out, UNITS[*c - '0']);
            }
            p = q;
            if (is_letter(*p)) {
                puts_(&out, " ");
            }

            continue;
        }

        long v = strtol(num, NULL, 10);
        p = e;
        int ord = 0;
        if (is_letter(p[0]) && is_letter(p[1]) && !is_letter(p[2]) && !is_digit(p[2])) {
            char a = p[0] | 0x20, c = p[1] | 0x20;
            if ((a == 's' && c == 't') || (a == 'n' && c == 'd') || (a == 'r' && c == 'd') || (a == 't' && c == 'h')) {
                ord = 1;
            }
        }

        if (!grouped && !ord && n == 4 && v >= 1100 && v <= 2099 && (v < 2000 || v > 2009)) {
            words_sub100(&out, v / 100, 0);
            if (v % 100 == 0) {
                puts_(&out, " hundred");
            } else {
                puts_(&out, v % 100 < 10 ? " oh " : " ");
                words_sub100(&out, v % 100, 0);
            }
        } else {
            words_cardinal(&out, v, ord);
        }

        if (ord) {
            p += 2;
            continue;
        }

        if (*p == '.' && is_digit(p[1])) {
            puts_(&out, " point");
            for (p++; is_digit(*p); p++) {
                puts_(&out, " ");
                puts_(&out, UNITS[*p - '0']);
            }
        }

        if (*p == '%') {
            puts_(&out, " percent");
            p++;
        }

        if (is_letter(*p)) {
            puts_(&out, " ");
        }
    }
    return out.s;
}

int ax_numbers_language(const char* language)
{
    return language && (language[0] == 'e' || language[0] == 'E') && (language[1] == 'n' || language[1] == 'N') &&
           (language[2] == '\0' || language[2] == '-' || language[2] == '_');
}

char* ax_numbers_to_digits(const char* text, const char* language)
{
    return ax_numbers_language(language) ? en_numbers_to_digits(text) : NULL;
}

char* ax_digits_to_words(const char* text, const char* language)
{
    return ax_numbers_language(language) ? en_digits_to_words(text) : NULL;
}
