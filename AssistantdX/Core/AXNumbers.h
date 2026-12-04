#ifndef AX_NUMBERS_H
#define AX_NUMBERS_H

#ifdef __cplusplus
extern "C" {
#endif

int ax_numbers_language(const char* language);

char* ax_numbers_to_digits(const char* text, const char* language);

char* ax_digits_to_words(const char* text, const char* language);

#ifdef __cplusplus
}
#endif

#endif
