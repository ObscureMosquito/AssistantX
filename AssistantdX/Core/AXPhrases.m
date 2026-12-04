#import "AXPhrases.h"
#import "AXLog.h"
#import <fcntl.h>
#import <pthread.h>
#import <stdlib.h>
#import <string.h>
#import <sys/mman.h>
#import <sys/stat.h>
#import <unistd.h>

#define AX_LOG(...) AXLogWrite(@"[AX/Phrases] " __VA_ARGS__)

enum { AXP_NEEDS_NAME = 1 };

typedef struct
{
    char magic[4];
    uint16_t version, headerSize;
    uint32_t topicCount, topicsOff, exactCount, exactOff;
    uint32_t patternCount, patternsOff, fillerCount, fillersOff;
    uint32_t levelCount, levelsOff, lineCount, linesOff;
    uint32_t languageOff, stringsOff, stringsSize;
} AXPHeader;

typedef struct
{
    uint32_t name;
    uint16_t flags, levelCount;
    uint32_t firstLevel;
} AXPTopic;
typedef struct
{
    uint32_t firstLine, lineCount;
} AXPLevel;
typedef struct
{
    uint32_t shown, spoken, flags;
} AXPLine;
typedef struct
{
    uint32_t hash, text, topic;
} AXPExact;
typedef struct
{
    uint32_t text, topic, literalWords;
} AXPPattern;

#define AXP_MAX_WORDS 64
#define AXP_MAX_FORMS 12
#define AXP_MAX_PICK 256

typedef struct
{
    const char* p;
    size_t n;
} AXPWord;
typedef struct
{
    size_t start, end;
} AXPForm;

@implementation AXPhraseFile {
    void* _map;
    size_t _size;
    const AXPHeader* _h;
    const AXPTopic* _topics;
    const AXPLevel* _levels;
    const AXPLine* _lines;
    const AXPExact* _exact;
    const AXPPattern* _patterns;
    const uint32_t* _fillers;
    const char* _strings;
    uint32_t* _lastPicked;
    uint32_t _pickCount;
    pthread_mutex_t _lock;
    NSString* _language;
}

@synthesize language = _language;

static BOOL AXPSection(size_t size, uint32_t off, uint32_t count, size_t item)
{
    if (off % 4 || off > size) {
        return NO;
    }

    return (uint64_t)count * item <= size - off;
}

- (BOOL)validate
{
    if (_size < sizeof(AXPHeader)) {
        return NO;
    }

    const AXPHeader* h = _map;
    if (memcmp(h->magic, "AXPL", 4) != 0 || h->version != 1 || h->headerSize < sizeof(AXPHeader)) {
        return NO;
    }

    if (!AXPSection(_size, h->topicsOff, h->topicCount, sizeof(AXPTopic)) ||
        !AXPSection(_size, h->exactOff, h->exactCount, sizeof(AXPExact)) ||
        !AXPSection(_size, h->patternsOff, h->patternCount, sizeof(AXPPattern)) ||
        !AXPSection(_size, h->fillersOff, h->fillerCount, sizeof(uint32_t)) ||
        !AXPSection(_size, h->levelsOff, h->levelCount, sizeof(AXPLevel)) ||
        !AXPSection(_size, h->linesOff, h->lineCount, sizeof(AXPLine)) ||
        !AXPSection(_size, h->stringsOff, h->stringsSize, 1) || h->stringsSize == 0) {
        return NO;
    }
    const uint8_t* base = _map;
    _h = h;
    _topics = (const AXPTopic*)(base + h->topicsOff);
    _levels = (const AXPLevel*)(base + h->levelsOff);
    _lines = (const AXPLine*)(base + h->linesOff);
    _exact = (const AXPExact*)(base + h->exactOff);
    _patterns = (const AXPPattern*)(base + h->patternsOff);
    _fillers = (const uint32_t*)(base + h->fillersOff);
    _strings = (const char*)(base + h->stringsOff);
    if (_strings[0] != 0 || _strings[h->stringsSize - 1] != 0) {
        return NO;
    }

    uint32_t n = h->stringsSize;
    if (h->languageOff >= n) {
        return NO;
    }

    for (uint32_t i = 0; i < h->topicCount; i++) {
        const AXPTopic* t = &_topics[i];
        if (t->name >= n || t->levelCount == 0 || t->firstLevel > h->levelCount ||
            t->levelCount > h->levelCount - t->firstLevel) {
            return NO;
        }
        if (i > 0 && strcmp(_strings + _topics[i - 1].name, _strings + t->name) >= 0) {
            return NO;
        }
    }
    for (uint32_t i = 0; i < h->levelCount; i++) {
        const AXPLevel* l = &_levels[i];
        if (l->firstLine > h->lineCount || l->lineCount > h->lineCount - l->firstLine) {
            return NO;
        }
    }
    for (uint32_t i = 0; i < h->lineCount; i++) {
        if (_lines[i].shown >= n || _lines[i].spoken >= n) {
            return NO;
        }
    }
    for (uint32_t i = 0; i < h->exactCount; i++) {
        if (_exact[i].text >= n || _exact[i].topic >= h->topicCount) {
            return NO;
        }

        if (i > 0 && _exact[i - 1].hash > _exact[i].hash) {
            return NO;
        }
    }
    for (uint32_t i = 0; i < h->patternCount; i++) {
        if (_patterns[i].text >= n || _patterns[i].topic >= h->topicCount) {
            return NO;
        }
    }
    for (uint32_t i = 0; i < h->fillerCount; i++) {
        if (_fillers[i] >= n) {
            return NO;
        }
    }
    return YES;
}

+ (instancetype)fileAtPath:(NSString*)path
{
    int fd = open(path.fileSystemRepresentation, O_RDONLY);
    if (fd < 0) {
        return nil;
    }

    struct stat st;
    void* map = MAP_FAILED;
    if (fstat(fd, &st) == 0 && st.st_size > 0 && st.st_size < (16 << 20)) {
        map = mmap(NULL, (size_t)st.st_size, PROT_READ, MAP_PRIVATE, fd, 0);
    }

    close(fd);
    if (map == MAP_FAILED) {
        AX_LOG(@"%@ could not be read", path.lastPathComponent);
        return nil;
    }

    AXPhraseFile* file = [[[self alloc] init] autorelease];
    file->_map = map;
    file->_size = (size_t)st.st_size;
    if (![file validate]) {
        AX_LOG(@"%@ ignored (not a valid phrase file)", path.lastPathComponent);
        return nil;
    }

    file->_lastPicked = calloc(file->_h->lineCount ?: 1, sizeof(uint32_t));
    pthread_mutex_init(&file->_lock, NULL);
    file->_language = [[NSString alloc] initWithUTF8String:file->_strings + file->_h->languageOff];
    AX_LOG(@"%@: %u topics, %u answers", path.lastPathComponent, file->_h->topicCount, file->_h->lineCount);
    return file;
}

- (void)dealloc
{
    if (_lastPicked) {
        free(_lastPicked);
        pthread_mutex_destroy(&_lock);
    }

    if (_map) {
        munmap(_map, _size);
    }

    [_language release];
    [super dealloc];
}

- (int32_t)indexOfTopic:(NSString*)topic
{
    const char* name = topic.UTF8String;
    if (!name) {
        return -1;
    }

    uint32_t lo = 0, hi = _h->topicCount;
    while (lo < hi) {
        uint32_t mid = lo + (hi - lo) / 2;
        int c = strcmp(_strings + _topics[mid].name, name);
        if (c == 0) {
            return (int32_t)mid;
        }

        if (c < 0) {
            lo = mid + 1;
        } else {
            hi = mid;
        }
    }
    return -1;
}

- (BOOL)hasTopic:(NSString*)topic
{
    return [self indexOfTopic:topic] >= 0;
}

- (AXPhraseTopicFlags)flagsOfTopic:(NSString*)topic
{
    int32_t t = [self indexOfTopic:topic];
    return t < 0 ? 0 : _topics[t].flags;
}

- (NSString*)nameOfTopic:(uint32_t)t
{
    return [NSString stringWithUTF8String:_strings + _topics[t].name];
}

static uint32_t AXPHash(const char* s, size_t n)
{
    uint32_t h = 0x811c9dc5u;
    for (size_t i = 0; i < n; i++) {
        h = (h ^ (uint8_t)s[i]) * 0x01000193u;
    }
    return h;
}

static size_t AXPSplit(const char* s, AXPWord* words, size_t max)
{
    size_t n = 0;
    while (*s) {
        while (*s == ' ') {
            s++;
        }
        if (!*s) {
            break;
        }

        if (n == max) {
            return max + 1;
        }

        const char* start = s;
        while (*s && *s != ' ') {
            s++;
        }
        words[n].p = start;
        words[n].n = (size_t)(s - start);
        n++;
    }
    return n;
}

static BOOL AXPWordsEqual(AXPWord a, AXPWord b)
{
    return a.n == b.n && memcmp(a.p, b.p, a.n) == 0;
}

static BOOL AXPGlob(const AXPWord* pat, size_t np, const AXPWord* w, size_t nw)
{
    if (np == 0) {
        return nw == 0;
    }

    if (pat[0].n == 1 && pat[0].p[0] == '*') {
        for (size_t k = 0; k <= nw; k++) {
            if (AXPGlob(pat + 1, np - 1, w + k, nw - k)) {
                return YES;
            }
        }
        return NO;
    }

    return nw > 0 && AXPWordsEqual(pat[0], w[0]) && AXPGlob(pat + 1, np - 1, w + 1, nw - 1);
}

- (int32_t)wholeTopicForWords:(const AXPWord*)w count:(size_t)nw only:(int32_t)only
{
    const char* start = w[0].p;
    size_t len = (size_t)(w[nw - 1].p + w[nw - 1].n - start);
    uint32_t hash = AXPHash(start, len);
    uint32_t lo = 0, hi = _h->exactCount;
    while (lo < hi) {
        uint32_t mid = lo + (hi - lo) / 2;
        if (_exact[mid].hash < hash) {
            lo = mid + 1;
        } else {
            hi = mid;
        }
    }
    for (uint32_t i = lo; i < _h->exactCount && _exact[i].hash == hash; i++) {
        const char* text = _strings + _exact[i].text;
        if (strlen(text) != len || memcmp(text, start, len) != 0) {
            continue;
        }

        uint32_t t = _exact[i].topic;
        BOOL core = (_topics[t].flags & AXPhraseTopicCore) != 0;
        if (only >= 0 ? t == (uint32_t)only : !core) {
            return (int32_t)t;
        }
    }
    return -1;
}

- (int32_t)patternTopicForWords:(const AXPWord*)w count:(size_t)nw only:(int32_t)only
{
    AXPWord pat[AXP_MAX_WORDS];
    for (uint32_t i = 0; i < _h->patternCount; i++) {
        uint32_t t = _patterns[i].topic;
        if (only >= 0 ? t != (uint32_t)only : (_topics[t].flags & AXPhraseTopicCore) != 0) {
            continue;
        }

        size_t np = AXPSplit(_strings + _patterns[i].text, pat, AXP_MAX_WORDS);
        if (np <= AXP_MAX_WORDS && AXPGlob(pat, np, w, nw)) {
            return (int32_t)_patterns[i].topic;
        }
    }
    return -1;
}

- (size_t)forms:(AXPForm*)forms ofWords:(const AXPWord*)w count:(size_t)nw
{
    size_t n = 0, start = 0, end = nw;
    forms[n++] = (AXPForm){start, end};
    BOOL changed = YES;
    while (changed && n < AXP_MAX_FORMS) {
        changed = NO;
        for (uint32_t i = 0; i < _h->fillerCount && !changed; i++) {
            AXPWord fw[8];
            size_t k = AXPSplit(_strings + _fillers[i], fw, 8);
            if (k == 0 || k > 8 || end - start <= k) {
                continue;
            }

            BOOL lead = YES, trail = YES;
            for (size_t j = 0; j < k; j++) {
                if (!AXPWordsEqual(fw[j], w[start + j])) {
                    lead = NO;
                }

                if (!AXPWordsEqual(fw[j], w[end - k + j])) {
                    trail = NO;
                }
            }
            if (lead) {
                start += k;
            } else if (trail) {
                end -= k;
            } else {
                continue;
            }

            forms[n++] = (AXPForm){start, end};
            changed = YES;
        }
    }
    return n;
}

- (int32_t)indexForText:(NSString*)text match:(AXPhraseMatch)match only:(int32_t)only
{
    const char* said = AXPhrasesNormalize(text).UTF8String;
    if (!said) {
        return -1;
    }

    AXPWord w[AXP_MAX_WORDS];
    size_t nw = AXPSplit(said, w, AXP_MAX_WORDS);
    if (nw == 0 || nw > AXP_MAX_WORDS) {
        return -1;
    }

    AXPForm forms[AXP_MAX_FORMS];
    size_t nf = [self forms:forms ofWords:w count:nw];
    for (size_t i = 0; i < nf; i++) {
        const AXPWord* fw = w + forms[i].start;
        size_t fn = forms[i].end - forms[i].start;
        int32_t t = match == AXPhraseMatchWhole ? [self wholeTopicForWords:fw count:fn only:only]
                                                : [self patternTopicForWords:fw count:fn only:only];
        if (t >= 0) {
            return t;
        }
    }
    return -1;
}

- (NSString*)topicForText:(NSString*)text match:(AXPhraseMatch)match
{
    int32_t t = [self indexForText:text match:match only:-1];
    return t < 0 ? nil : [self nameOfTopic:(uint32_t)t];
}

- (BOOL)text:(NSString*)text reachesTopic:(NSString*)topic
{
    int32_t t = [self indexOfTopic:topic];
    if (t < 0) {
        return NO;
    }

    return [self indexForText:text match:AXPhraseMatchWhole only:t] >= 0 || [self indexForText:text
                                                                                         match:AXPhraseMatchPattern
                                                                                          only:t] >= 0;
}

- (BOOL)pickAnswerOfTopic:(NSString*)topic
                    again:(NSUInteger)again
                 withName:(BOOL)withName
                    shown:(NSString**)shown
                   spoken:(NSString**)spoken
{
    int32_t t = [self indexOfTopic:topic];
    if (t < 0) {
        return NO;
    }

    const AXPTopic* tp = &_topics[t];
    const AXPLevel* level = &_levels[tp->firstLevel + MIN(again, (NSUInteger)tp->levelCount - 1)];
    uint32_t candidates[AXP_MAX_PICK], n = 0;
    for (uint32_t i = 0; i < level->lineCount && n < AXP_MAX_PICK; i++) {
        uint32_t line = level->firstLine + i;
        if (!withName && (_lines[line].flags & AXP_NEEDS_NAME)) {
            continue;
        }

        candidates[n++] = line;
    }
    if (n == 0) {
        for (uint32_t i = 0; i < level->lineCount && n < AXP_MAX_PICK; i++) {
            candidates[n++] = level->firstLine + i;
        }
    }

    if (n == 0) {
        return NO;
    }

    pthread_mutex_lock(&_lock);
    if (!(tp->flags & AXPhraseTopicRandom) && n > 1) {
        for (uint32_t i = 1; i < n; i++) {
            for (uint32_t j = i; j > 0 && _lastPicked[candidates[j]] > _lastPicked[candidates[j - 1]]; j--) {
                uint32_t tmp = candidates[j];
                candidates[j] = candidates[j - 1];
                candidates[j - 1] = tmp;
            }
        }
        uint32_t drop = 0;
        while (drop < n / 2 && _lastPicked[candidates[drop]] != 0) {
            drop++;
        }
        memmove(candidates, candidates + drop, (n - drop) * sizeof(uint32_t));
        n -= drop;
    }

    uint32_t line = candidates[arc4random_uniform(n)];
    _lastPicked[line] = ++_pickCount;
    pthread_mutex_unlock(&_lock);

    if (shown) {
        *shown = [NSString stringWithUTF8String:_strings + _lines[line].shown];
    }

    if (spoken) {
        *spoken = [NSString stringWithUTF8String:_strings + _lines[line].spoken];
    }

    return YES;
}

@end

static BOOL AXPhrasesUnspaced(unichar c)
{
    return (c >= 0x3400 && c <= 0x4DBF) || (c >= 0x4E00 && c <= 0x9FFF) || (c >= 0xF900 && c <= 0xFAFF) ||
           (c >= 0x3040 && c <= 0x30FF) || (c >= 0xFF66 && c <= 0xFF9F);
}

NSString* AXPhrasesNormalize(NSString* text)
{
    if (text.length == 0) {
        return @"";
    }

    NSString* folded = [[text lowercaseString] stringByFoldingWithOptions:NSDiacriticInsensitiveSearch locale:nil];
    NSCharacterSet* keep = [NSCharacterSet alphanumericCharacterSet];
    NSUInteger n = folded.length;
    unichar* buf = malloc((2 * n + 1) * sizeof(unichar));
    NSUInteger out = 0;
    BOOL space = YES;
    for (NSUInteger i = 0; i < n; i++) {
        unichar c = [folded characterAtIndex:i];
        if (c == '\'' || c == 0x2019 || c == 0x2018) {
            continue;
        }

        if (AXPhrasesUnspaced(c)) {
            if (!space) {
                buf[out++] = ' ';
            }

            buf[out++] = c;
            buf[out++] = ' ';
            space = YES;
        } else if ([keep characterIsMember:c]) {
            buf[out++] = c;
            space = NO;
        } else if (!space) {
            buf[out++] = ' ';
            space = YES;
        }
    }
    if (out > 0 && buf[out - 1] == ' ') {
        out--;
    }

    NSString* result = [[[NSString alloc] initWithCharacters:buf length:out] autorelease];
    free(buf);
    return [result precomposedStringWithCanonicalMapping];
}

NSString* AXPhrasesFill(NSString* text, NSDictionary* (^values)(void))
{
    if (!text || [text rangeOfString:@"{"].location == NSNotFound) {
        return text;
    }

    NSDictionary* map = values ? values() : nil;
    NSMutableString* out = [[text mutableCopy] autorelease];
    for (NSString* key in map) {
        id value = [map objectForKey:key];
        [out replaceOccurrencesOfString:[NSString stringWithFormat:@"{%@}", key] withString:[value description] ?: @""
                                options:0
                                  range:NSMakeRange(0, out.length)];
    }
    return out;
}
