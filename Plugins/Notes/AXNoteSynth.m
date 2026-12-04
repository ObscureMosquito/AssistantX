#import "AXNoteSynth.h"
#import "AssistantXPluginSDK.h"

id AXSynthNoteCreate(NSString* contents, NSString* refId)
{
    if (contents.length == 0) {
        return nil;
    }

    NSMutableDictionary* p = [NSMutableDictionary dictionaryWithObject:contents forKey:@"contents"];
    if (refId) {
        p[@"refId"] = refId;
    }

    return AXAceObject(@"SANoteCreate", p);
}

id AXSynthNoteSearch(NSString* query, NSDate* from, NSDate* to, NSString* refId)
{
    NSMutableDictionary* p = [NSMutableDictionary dictionary];
    if (query.length) {
        p[@"contentQuery"] = query;
    }

    if (from) {
        p[@"fromDate"] = from;
    }

    if (to) {
        p[@"toDate"] = to;
    }

    if (refId) {
        p[@"refId"] = refId;
    }

    return AXAceObject(@"SANoteSearch", p);
}

id AXNoteObject(NSURL* identifier, NSString* contents)
{
    NSMutableDictionary* p = [NSMutableDictionary dictionary];
    if (identifier) {
        p[@"identifier"] = identifier;
    }

    if (contents) {
        p[@"contents"] = contents;
    }

    return AXAceObject(@"SANoteObject", p);
}

NSArray* AXNoteSearchResults(id reply)
{
    id results = AXAceValue(reply, @"notes") ?: AXAceValue(reply, @"results");
    if (![results isKindOfClass:[NSArray class]]) {
        return @[];
    }

    NSMutableArray* out = [NSMutableArray array];
    for (id result in results) {
        NSURL* identifier = AXReplyIdentifier(result);
        if (!identifier) {
            continue;
        }

        NSMutableDictionary* p = [NSMutableDictionary dictionaryWithObject:identifier forKey:@"identifier"];
        for (NSString* key in @[ @"title", @"lastModifiedDate", @"contents" ]) {
            id value = AXAceValue(result, key);
            if (value) {
                p[key] = value;
            }
        }
        id note = AXAceObject(@"SANoteObject", p);
        if (note) {
            [out addObject:note];
        }
    }
    return out;
}

id AXNoteSnippet(NSArray* notes)
{
    return notes.count ? AXAceObject(@"SANoteSnippet", @{@"notes" : notes}) : nil;
}

id AXNoteAddViews(NSString* spoken, id snippet, NSString* dialogPhase, NSString* refId)
{
    if (spoken.length == 0) {
        return nil;
    }

    id utterance = AXBuildUtterance(spoken, spoken, nil);
    if (!utterance) {
        return nil;
    }

    NSArray* views = snippet ? @[ utterance, snippet ] : @[ utterance ];
    id addViews = AXBuildAddViews(views, refId, NO);
    if (addViews && dialogPhase) {
        @try {
            [addViews setValue:dialogPhase forKey:@"dialogPhase"];
        } @catch (NSException* e) {
        }
    }

    return addViews;
}
