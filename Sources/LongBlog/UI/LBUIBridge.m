#import "LBDraftCloud.h"
#import "LBUIBridge.h"
#import "LB.h"
#import "LBAuth.h"
#import "LBInboxCache.h"
#import "LBMdStore.h"
#import "LBPlatform.h"
#import "LBMemosCache.h"
#import "LBMemosDiskCache.h"
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

static NSError *UIError(NSString *message) { return [NSError errorWithDomain:@"LongBlog.UI" code:1 userInfo:@{NSLocalizedDescriptionKey:message}]; }
static void Finish(void (^done)(NSDictionary *, NSError *), NSDictionary *result, NSError *error) {
    dispatch_async(dispatch_get_main_queue(), ^{ done(result, error); });
}
static dispatch_queue_t ArticleQueue(void) {
    static dispatch_queue_t q; static dispatch_once_t once;
    dispatch_once(&once, ^{ q = dispatch_queue_create("com.longblog.mac.ui.article-io", DISPATCH_QUEUE_SERIAL); });
    return q;
}
static BOOL OwnerActive(void) {
    LBAuthSession *owner = LBAuthSession.shared;
    return owner.signedIn && !owner.reauthenticationRequired;
}
static NSArray<NSString *> *OwnerScope(void) {
    LBAuthSession *owner = LBAuthSession.shared;
    return @[owner.gatewayOrigin, owner.siteID ?: @"", owner.subject ?: @"", owner.repositoryID.stringValue ?: @""];
}
void LBStartDraftCloud(void) {
    [LBDraftCloud.shared startWithLocalQueue:ArticleQueue() allowed:^{ return OwnerActive(); }];
}
void LBResetOwnerServices(void) {
    [LBSync.shared resetBaseline];
    [LBSiteData.shared resetConnection];
}
static dispatch_queue_t KeychainQueue(void) {
    static dispatch_queue_t q; static dispatch_once_t once;
    dispatch_once(&once, ^{ q = dispatch_queue_create("com.longblog.mac.ui.keychain", DISPATCH_QUEUE_SERIAL); });
    return q;
}
static BOOL RequiresOwner(NSString *op) {
    return [op hasPrefix:@"posts."] || [op hasPrefix:@"inbox."] || [op hasPrefix:@"memos."] ||
        [op hasPrefix:@"env."] || [op hasPrefix:@"site."];
}
NSDictionary *LBUIConnectionSettings(void) {
    return @{ @"site":LBStore.siteURL ?: @"", @"hosts":[LBStore.certHosts componentsJoinedByString:@", "],
        @"folder":LBMdStore.shared.folderDisplayName ?: @"Posts",
        @"folderPath":LBMdStore.shared.isCustomFolder ? (LBMdStore.shared.articlesFolderURL.path ?: @"") : @"",
        @"customFolder":LBMdStore.shared.isCustomFolder ? @"1" : @"" };
}
static NSDictionary *Message(LBMessage *m) {
    return @{ @"id":m.mid ?: @"", @"text":m.text ?: @"", @"visitor":@([m fromVisitor]), @"createdAt":@(m.createdAt), @"sequence":@(m.sequence), @"pending":@(m.pending), @"failed":@(m.failed) };
}
static NSArray *Sessions(NSArray<LBSession *> *rows) {
    NSMutableArray *result = [NSMutableArray array];
    for (LBSession *s in rows) [result addObject:@{ @"id":s.sessionId, @"title":s.shortId, @"createdAt":@(s.createdAt), @"expiresAt":@(s.expiresAt), @"archived":@(s.archived), @"lastUserSequence":@(s.lastUserSequence), @"unread":@([LBSync.shared isUnread:s]), @"last":s.last ? Message(s.last) : @{} }];
    return result;
}
// Persist only the gateway’s public projection and its optimistic-lock revisions.
static NSDictionary *PublicEnv(NSDictionary *result) {
    NSMutableDictionary *values = [NSMutableDictionary dictionary];
    for (NSString *key in result[@"values"]) if ([key hasPrefix:@"PUBLIC_"]) values[key] = result[@"values"][key];
    NSMutableArray *sections = [NSMutableArray array];
    for (NSDictionary *section in result[@"sections"]) {
        NSMutableDictionary *copy = [section mutableCopy];
        NSMutableArray *keys = [NSMutableArray array];
        for (NSDictionary *key in section[@"keys"]) {
            NSMutableDictionary *field = [key mutableCopy]; [field removeObjectForKey:@"help"]; [keys addObject:field];
        }
        copy[@"keys"] = keys; [sections addObject:copy];
    }
    NSString *text = [LBEnvFile parse:result[@"text"]].publicSnapshotText;
    if (!text) return nil;
    return @{@"text":text, @"values":values, @"sections":sections, @"repo":result[@"repo"],
             @"sha":result[@"sha"], @"head":result[@"head"], @"ownerScope":OwnerScope()};
}
static NSDictionary *EnvResult(NSString *text, NSString *sha, NSString *head, NSString *repo) {
    LBEnvFile *f = [LBEnvFile parse:text];
    NSMutableArray *sections = [NSMutableArray array];
    for (NSDictionary *original in f.sections) {
        NSMutableDictionary *s = [original mutableCopy]; NSMutableArray *keys = [s[@"keys"] mutableCopy];
        NSUInteger baseKeyCount = keys.count;
        if ([s[@"friends"] boolValue]) {
            s[@"friendCount"] = @(f.friendIndexes.count);
            s[@"baseKeyCount"] = @(baseKeyCount);
            for (NSNumber *index in f.friendIndexes) {
                NSString *prefix = [NSString stringWithFormat:@"PUBLIC_FRIEND_%@_", index];
                for (LBEnvLine *line in f.lines) if ([line.key hasPrefix:prefix]) [keys addObject:@{@"key":line.key, @"help":@"友链公开配置", @"friendIndex":index}];
            }
        }
        for (NSUInteger i = 0; i < keys.count; i++) {
            NSMutableDictionary *key = [keys[i] mutableCopy]; key[@"label"] = [LBEnvFile labelFor:key[@"key"]]; key[@"boolean"] = @([LBEnvFile isBoolean:key[@"key"]]); keys[i] = key;
        }
        s[@"keys"] = keys; [sections addObject:s];
    }
    return @{@"text":text, @"sha":sha ?: @"", @"head":head ?: @"", @"repo":repo ?: @"", @"values":f.values, @"sections":sections};
}
static NSDictionary *DashboardSnapshot(void) {
    LBSiteData *s = LBSiteData.shared; NSMutableDictionary *errors = [NSMutableDictionary dictionary];
    [s.errors enumerateKeysAndObjectsUsingBlock:^(NSString *k, NSError *e, BOOL *stop){ errors[k] = e.localizedDescription; }];
    NSMutableDictionary *certs = [NSMutableDictionary dictionary];
    [s.certs enumerateKeysAndObjectsUsingBlock:^(NSString *k, id value, BOOL *stop){ certs[k] = [value isKindOfClass:NSError.class] ? [value localizedDescription] : value; }];
    long long latestMemoAt = 0;
    for (NSDictionary *m in s.memos ?: @[]) {
        long long ts = ([m[@"displayTs"] longLongValue] ?: [m[@"createdTs"] longLongValue]) * 1000LL;
        if (ts > latestMemoAt) latestMemoAt = ts;
    }
    BOOL deployPending = NO;
    NSString *deployState = [s deployState:nil pending:&deployPending];
    return @{@"postsCount":s.publicArticleStats[@"count"] ?: NSNull.null, @"publicMemosCount":s.memos ? @(s.memos.count) : NSNull.null,
        @"friendsCount":s.envText ? @([LBEnvFile parse:s.envText].friendIndexes.count) : NSNull.null,
        @"latestPostAt":s.publicArticleStats[@"latest"] ?: @0, @"latestMemoAt":@(latestMemoAt),
        @"head":s.head ?: @{}, @"build":s.build ?: @{}, @"memosVersion":s.memosVersion ?: @{}, @"certs":certs, @"errors":errors,
        @"deployState":deployState, @"deployPending":@(deployPending),
        @"siteURL":LBStore.siteURL ?: @"", @"repo":LBStore.repo ?: @"",
        @"githubConfigured":@(LBGitHub.shared.configured), @"inboxConfigured":@(LBAPI.shared.configured),
        @"memosConfigured":@(LBMemosClient.shared.configured)};
}
void LBUIRequest(NSString *op, NSDictionary *a, void (^done)(NSDictionary *, NSError *)) {
    NSCAssert(NSThread.isMainThread, @"UI requests must start on main");
    LBAuthSession *auth = LBAuthSession.shared;
    if (RequiresOwner(op)) {
        if (!OwnerActive()) { Finish(done,nil,UIError(@"请使用 GitHub 登录 longBlog。")); return; }
        NSUInteger identityEra = auth.identityEra;
        void (^reply)(NSDictionary *, NSError *) = [done copy];
        done = ^(NSDictionary *result, NSError *error) {
            if (auth.identityEra != identityEra || !OwnerActive()) {
                reply(nil, UIError(@"登录状态已变化，请重新操作。"));
                return;
            }
            reply(result, error);
        };
    }
    LBMdStore *store = LBMdStore.shared;
    NSURL *articleIndex = [[LBApplicationSupportURL() URLByAppendingPathComponent:@"WorkspaceIndex"] URLByAppendingPathComponent:@"articles.plist"];
    if ([op isEqual:@"posts.cached"]) {
        dispatch_async(ArticleQueue(), ^{
            NSArray *rows = [store cachedArticleListAtURL:articleIndex];
            Finish(done,rows ? @{@"rows":rows, @"folder":store.folderDisplayName} : @{},nil);
        }); return;
    }
    if ([op isEqual:@"posts.list"] || [op isEqual:@"posts.load"] || [op isEqual:@"posts.new"] || [op isEqual:@"posts.save"] || [op isEqual:@"posts.stage"] || [op isEqual:@"posts.delete"] || [op isEqual:@"posts.import"]) {
        dispatch_async(ArticleQueue(), ^{
            NSError *error = nil; NSDictionary *result = nil;
            if ([op isEqual:@"posts.list"]) { NSArray *rows = [store listArticlesWithIndexAtURL:articleIndex]; result = @{@"rows":rows, @"staged":[store stagedArticlesForArticles:rows], @"folder":store.folderDisplayName}; }
            if ([op isEqual:@"posts.new"]) result = @{@"id":store.generateUniqueNoteID, @"title":@"", @"markdown":@"", @"summary":@"", @"publish":@NO, @"tags":@[]};
            if ([op isEqual:@"posts.load"]) {
                NSMutableDictionary *row = [[store loadArticle:a[@"id"]] mutableCopy];
                if (row) { NSURL *dir = [store articleDirectoryURLForNote:a[@"id"]]; if (dir) row[@"directory"] = dir; result = row; }
                else error = UIError(@"文章无法读取；原文件未修改。");
            }
            if ([op isEqual:@"posts.save"]) {
                NSDictionary *savedPost = nil;
                BOOL ok = [store saveArticleWithId:a[@"id"] title:a[@"title"] markdown:a[@"markdown"] summary:a[@"summary"] publish:[a[@"publish"] boolValue] tags:a[@"tags"] expectedRevision:a[@"sourceRevision"] ?: @"" savedPost:&savedPost error:&error];
                if (ok) {
                    NSMutableDictionary *row = [savedPost mutableCopy];
                    NSURL *directory = [store articleDirectoryURLForNote:a[@"id"]];
                    if (directory) row[@"directory"] = directory;
                    result = row;
                    if (!row) error = UIError(@"文件已保存，但重新读取失败；请检查工作区后刷新。");
                }
            }
            if ([op isEqual:@"posts.stage"]) {
                BOOL ok = [a[@"publish"] boolValue] ? [store stagePublishArticle:a[@"id"] error:&error] : [store stageUnpublishArticle:a[@"id"] error:&error];
                if (ok) result = @{};
            }
            if ([op isEqual:@"posts.delete"]) {
                [store deleteLocalDraft:a[@"id"] done:^(NSError *deleteError){
                    Finish(done,deleteError ? nil : @{},deleteError);
                }];
                return;
            }
            if ([op isEqual:@"posts.import"]) {
                NSURL *source = a[@"url"]; BOOL access = [source startAccessingSecurityScopedResource];
                NSNumber *size = nil; [source getResourceValue:&size forKey:NSURLFileSizeKey error:&error];
                if (!error && (!size || size.unsignedLongLongValue > 32*1024*1024)) error = UIError(@"附件必须是 32 MiB 以内的常规文件。");
                NSNumber *regular = nil; [source getResourceValue:&regular forKey:NSURLIsRegularFileKey error:&error];
                if (!error && !regular.boolValue) error = UIError(@"只能导入常规文件。");
                if (!error) {
                    NSString *filename = [NSString stringWithFormat:@"%@-%@", NSUUID.UUID.UUIDString, source.lastPathComponent];
                    NSURL *dir = [store assetsFolderForNote:a[@"id"]]; NSURL *target = [dir URLByAppendingPathComponent:filename];
                    if ([[NSFileManager defaultManager] copyItemAtURL:source toURL:target error:&error]) result = @{@"path":[NSString stringWithFormat:@"/assets/%@/%@", a[@"id"], filename], @"filename":source.lastPathComponent, @"directory":[store articleDirectoryURLForNote:a[@"id"]] ?: dir};
                }
                if (access) [source stopAccessingSecurityScopedResource];
            }
            Finish(done, result, error);
        }); return;
    }
    if ([op isEqual:@"posts.check"]) {
        NSString *repo = LBStore.repo, *last = store.lastPulledHead;
        NSURL *folder = store.articlesFolderURL;
        if (!LBGitHub.shared.configured) { Finish(done,@{},nil); return; }
        if (!last) { Finish(done,@{},nil); return; }
        if (!last.length) { Finish(done,@{@"changed":@YES},nil); return; }
        [[[LBGitHub alloc] initWithRepository:repo] headCommit:^(NSDictionary *head, NSError *error){
            BOOL changed = !error && head && ![head[@"sha"] isEqual:last] && [folder isEqual:store.articlesFolderURL];
            Finish(done,@{@"changed":@(changed)},error);
        }]; return;
    }
    if ([op isEqual:@"posts.sync"]) { [store syncFromGitHub:^(NSError *e){ Finish(done, @{}, e); }]; return; }
    if ([op isEqual:@"posts.commit"]) { [store commitStagedArticles:a[@"rows"] message:a[@"message"] done:^(NSError *e){ Finish(done, @{}, e); }]; return; }
    if ([op isEqual:@"posts.revert"]) { [store revertStagedArticles:a[@"rows"] done:^(NSError *e){ Finish(done, @{}, e); }]; return; }
    if ([op isEqual:@"site.live"]) { Finish(done,DashboardSnapshot(),nil); return; }
    if ([op isEqual:@"site.cached"]) {
        NSDictionary *saved = [NSUserDefaults.standardUserDefaults dictionaryForKey:@"LBDashboardSnapshot"];
        NSMutableDictionary *result = [NSMutableDictionary dictionary];
        if ([saved[@"ownerScope"] isEqual:OwnerScope()] && [saved[@"siteURL"] isEqual:LBStore.siteURL] && [saved[@"repo"] isEqual:LBStore.repo]) [result addEntriesFromDictionary:saved];
        NSDictionary *env = [NSUserDefaults.standardUserDefaults dictionaryForKey:@"LBPublicEnvSnapshot"];
        if (!result[@"friendsCount"] && [env[@"ownerScope"] isEqual:OwnerScope()] && [env[@"repo"] isEqual:LBStore.repo] && [env[@"text"] isKindOfClass:NSString.class])
            result[@"friendsCount"] = @([LBEnvFile parse:env[@"text"]].friendIndexes.count);
        result[@"repo"] = LBStore.repo; result[@"siteURL"] = LBStore.siteURL;
        Finish(done,result,nil); return;
    }
    if ([op isEqual:@"inbox.pollIfUnlocked"]) {
        if (LBAPI.shared.configured) [LBSync.shared startForegroundPolling];
        Finish(done,@{},nil); return;
    }
    static NSUInteger dashboardConnection;
    if ([op isEqual:@"site.refresh"]) {
        NSUInteger connection = dashboardConnection, era = auth.identityEra;
        NSString *site = LBStore.siteURL, *repo = LBStore.repo;
        NSArray *scope = OwnerScope();
        [LBSiteData.shared refreshDashboardForUserAction:[a[@"manual"] boolValue] done:^{
            if (era != auth.identityEra || connection != dashboardConnection ||
                ![repo isEqual:LBStore.repo] || ![site isEqual:LBStore.siteURL]) { Finish(done,nil,nil); return; }
            NSDictionary *result = DashboardSnapshot();
            NSDictionary *previous = [NSUserDefaults.standardUserDefaults dictionaryForKey:@"LBDashboardSnapshot"];
            NSMutableDictionary *summary = [previous[@"ownerScope"] isEqual:scope] && [previous[@"siteURL"] isEqual:site] ?
                [previous mutableCopy] : [NSMutableDictionary dictionary];
            for (NSString *key in @[@"siteURL",@"repo",@"publicMemosCount",@"friendsCount",@"latestMemoAt",@"deployState",@"githubConfigured",@"inboxConfigured",@"memosConfigured",@"head",@"build",@"certs",@"deployPending",@"memosVersion"]) {
                id value = result[key];
                if ([value isKindOfClass:NSDictionary.class] && ![value count]) continue;
                if (value && [NSPropertyListSerialization propertyList:value isValidForFormat:NSPropertyListBinaryFormat_v1_0]) summary[key] = value;
            }
            summary[@"ownerScope"] = scope;
            summary[@"checkedAt"] = NSDate.date;
            [NSUserDefaults.standardUserDefaults setObject:summary forKey:@"LBDashboardSnapshot"];
            Finish(done,result,nil);
        }]; return;
    }
    if ([op isEqual:@"inbox.list"]) {
        if (!LBAPI.shared.configured) { Finish(done,nil,UIError(@"当前账号的留言服务尚未启用。")); return; }
        [LBSync.shared refresh:^(BOOL fresh){
            Finish(done, @{@"rows":Sessions(LBSync.shared.sessions), @"unread":@(LBSync.shared.unreadCount),
                @"lastSync":LBSync.shared.lastSync ?: NSNull.null}, LBSync.shared.lastError);
        }]; return;
    }
    if ([op isEqual:@"inbox.syncState"]) {
        Finish(done, @{@"rows":Sessions(LBSync.shared.sessions), @"unread":@(LBSync.shared.unreadCount),
            @"lastSync":LBSync.shared.lastSync ?: NSNull.null}, nil); return;
    }
    if ([op isEqual:@"inbox.active"]) {
        NSString *sid = [a[@"id"] isKindOfClass:NSString.class] ? a[@"id"] : @"";
        LBSync.shared.activeSession = sid.length ? sid : nil;
        Finish(done, @{}, nil); return;
    }
    if ([op isEqual:@"inbox.polling"]) {
        BOOL smoke = [NSProcessInfo.processInfo.arguments containsObject:@"--smoke-test"];
        if ([a[@"active"] boolValue] && LBAPI.shared.configured && !smoke) [LBSync.shared startForegroundPolling];
        else [LBSync.shared stopForegroundPolling];
        Finish(done, @{@"configured":@(LBAPI.shared.configured)}, nil); return;
    }
    if ([op isEqual:@"inbox.archives"]) { [LBAPI.shared fetchArchivedSessions:a[@"cursor"] done:^(NSArray *rows, NSString *cursor, NSError *e){ Finish(done,@{@"rows":Sessions(rows ?: @[]), @"cursor":cursor ?: @""},e); }]; return; }
    if ([op isEqual:@"inbox.deleteArchive"]) { [LBAPI.shared deleteArchivedSession:a[@"id"] done:^(NSError *e){ Finish(done, e ? nil : @{}, e); }]; return; }
    if ([op isEqual:@"inbox.cachedMessages"] || [op isEqual:@"inbox.messages"]) {
        LBInboxMessageResult completion = ^(NSArray<LBMessage *> *rows, NSInteger cursor, NSError *error) {
            NSMutableArray *messages = [NSMutableArray array];
            for (LBMessage *message in rows) [messages addObject:Message(message)];
            Finish(done, rows ? @{@"rows":messages, @"cursor":@(cursor)} : nil, error);
        };
        BOOL archived = [a[@"archived"] boolValue];
        if ([op isEqual:@"inbox.cachedMessages"]) [LBInboxCache.shared cachedMessagesForSession:a[@"id"] archived:archived done:completion];
        else [LBInboxCache.shared refreshMessagesForSession:a[@"id"] archived:archived after:[a[@"cursor"] integerValue] done:completion];
        return;
    }
    if ([op isEqual:@"inbox.read"]) { [LBSync.shared markRead:a[@"id"] upTo:[a[@"sequence"] integerValue]]; Finish(done,@{@"unread":@(LBSync.shared.unreadCount)},nil); return; }
    if ([op isEqual:@"inbox.contact"]) { [LBAPI.shared fetchSessionContact:a[@"id"] done:^(NSDictionary *contact, NSError *e){ Finish(done,contact ?: @{},e); }]; return; }
    if ([op isEqual:@"inbox.reply"]) { [LBAPI.shared reply:a[@"id"] messageId:a[@"messageID"] text:a[@"text"] done:^(LBMessage *m, NSError *e){ Finish(done,m ? Message(m) : nil,e); }]; return; }
    LBMemosClient *memos = LBMemosClient.shared;
    if ([op isEqual:@"memos.cached"]) {
        if ([NSProcessInfo.processInfo.arguments containsObject:@"--smoke-test"]) { Finish(done,@{},nil); return; }
        [memos offlineState:a[@"state"] done:^(NSArray *list){ Finish(done,list ? @{@"rows":list} : @{},nil); }]; return;
    }
    if ([op isEqual:@"memos.check"]) {
        void (^sync)(NSDictionary *, NSError *) = ^(NSDictionary *user, NSError *error) {
            if (error) { Finish(done,nil,error); return; }
            [memos allState:a[@"state"] text:@"" tag:@"" done:^(NSArray *list, NSError *e){
                dispatch_block_t complete = ^{
                    Finish(done, list ? @{@"rows":list, @"username":user[@"nickname"] ?: user[@"username"] ?: @""} : nil, e);
                };
                if (e || ![memos.cacheProgress[@"initialPending"] boolValue]) { complete(); return; }
                BOOL archive = [a[@"state"] isEqual:@"ARCHIVED"];
                [memos allState:archive ? @"NORMAL" : @"ARCHIVED" text:@"" tag:@"" done:^(NSArray *other, NSError *otherError) {
                    if (!otherError) [memos reconcileCacheNormal:archive ? other : list archived:archive ? list : other];
                    complete();
                }];
            }];
        };
        if (memos.user && ![a[@"manual"] boolValue]) sync(memos.user, nil); else [memos validate:sync];
        return;
    }
    if ([op isEqual:@"memos.validate"]) { [memos validate:^(NSDictionary *user, NSError *e){ Finish(done,user,e); }]; return; }
    if ([op isEqual:@"memos.list"]) { [memos listState:a[@"state"] text:a[@"text"] ?: @"" tag:@"" offset:[a[@"offset"] unsignedIntegerValue] done:^(NSArray *rows, BOOL more, NSError *e){ Finish(done,@{@"rows":rows ?: @[], @"more":@(more)},e); }]; return; }
    if ([op isEqual:@"memos.save"]) { [memos saveOriginal:a[@"original"] content:a[@"content"] visibility:a[@"visibility"] resourceIDs:a[@"resourceIDs"] done:^(NSDictionary *row, NSError *e){ Finish(done,row,e); }]; return; }
    if ([op isEqual:@"memos.update"]) { [memos updateMemo:a[@"original"] fields:a[@"fields"] done:^(NSDictionary *row, NSError *e){ Finish(done,row,e); }]; return; }
    if ([op isEqual:@"memos.delete"]) { [memos deleteArchived:a[@"original"] done:^(NSError *e){ Finish(done,@{},e); }]; return; }
    if ([op isEqual:@"memos.prefetch"]) { [memos prefetchAllResources]; Finish(done,memos.cacheProgress ?: @{},nil); return; }
    if ([op isEqual:@"memos.cacheProgress"]) { Finish(done,memos.cacheProgress ?: @{},nil); return; }
    if ([op isEqual:@"memos.cachedResource"]) {
        NSURL *url = [memos cachedResource:a[@"resource"]];
        Finish(done, url ? @{@"url":url} : @{}, nil);
        return;
    }
    if ([op isEqual:@"memos.upload"]) {
        NSURL *url = a[@"url"]; BOOL access = [url startAccessingSecurityScopedResource];
        UTType *type = [UTType typeWithFilenameExtension:url.pathExtension];
        [memos uploadFile:url filename:url.lastPathComponent type:type.preferredMIMEType ?: @"application/octet-stream" progress:nil done:^(NSDictionary *resource, NSError *e){ if (access) [url stopAccessingSecurityScopedResource]; Finish(done,resource,e); }]; return;
    }
    if ([op isEqual:@"memos.download"]) { [memos downloadResource:a[@"resource"] done:^(NSURL *url, NSError *e){ Finish(done,url ? @{@"url":url} : nil,e); }]; return; }
    static NSUInteger envRequest;
    if ([op isEqual:@"env.cached"]) {
        NSDictionary *cached = [NSUserDefaults.standardUserDefaults dictionaryForKey:@"LBPublicEnvSnapshot"];
        Finish(done, [cached[@"ownerScope"] isEqual:OwnerScope()] && [cached[@"repo"] isEqual:LBStore.repo] ? cached : @{}, nil); return;
    }
    if ([op isEqual:@"env.load"]) {
        NSString *repo = LBStore.repo;
        NSUInteger revision = ++envRequest, era = auth.identityEra;
        [LBGitHub.shared fetchSiteConfig:^(NSDictionary *config, NSError *error){
            if (revision != envRequest || era != auth.identityEra) { Finish(done,@{@"unchanged":@YES},nil); return; }
            if (error || !config) { Finish(done,nil,error ?: UIError(@"无法读取站点配置。")); return; }
            NSString *head = config[@"head"], *sha = config[@"base_blob"];
            if ([head isEqual:a[@"head"]] && [sha isEqual:a[@"sha"]]) { Finish(done,@{@"unchanged":@YES},nil); return; }
            NSDictionary *result = EnvResult(config[@"public_text"], sha, head, repo);
            [NSUserDefaults.standardUserDefaults setObject:PublicEnv(result) forKey:@"LBPublicEnvSnapshot"];
            Finish(done, result, nil);
        }]; return;
    }
    if ([op isEqual:@"settings.load"]) { Finish(done,LBUIConnectionSettings(),nil); return; }
    if ([op isEqual:@"settings.cleanupLegacy"]) {
        BOOL allowPrompt = [a[@"interactive"] boolValue];
        dispatch_async(KeychainQueue(), ^{
            NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
            NSString *migration = @"LBUnifiedOwnerCredentialCleanupCompleted";
            if ([NSProcessInfo.processInfo.arguments containsObject:@"--smoke-test"] || [defaults boolForKey:migration]) {
                Finish(done,@{@"complete":@YES},nil); return;
            }
            BOOL complete = [LBKeychain deleteLegacyOwnerCredentialsAllowingPrompt:allowPrompt];
            [LBMemosDiskCache removeLegacyCredentialBindings];
            for (NSString *key in @[@"LBAPIBase", @"LBRepo"]) [defaults removeObjectForKey:key];
            for (NSString *key in @[@"LBDashboardSnapshot", @"LBPublicEnvSnapshot"]) {
                if (![defaults dictionaryForKey:key][@"ownerScope"]) [defaults removeObjectForKey:key];
            }
            if (complete) [defaults setBool:YES forKey:migration];
            Finish(done,@{@"complete":@(complete)},nil);
        }); return;
    }
    if ([op isEqual:@"ai.key.load"]) {
        dispatch_async(KeychainQueue(), ^{
            NSString *k = [LBKeychain get:@"ai-api-key"] ?: @"";
            Finish(done, @{@"key":k}, nil);
        }); return;
    }
    if ([op isEqual:@"ai.key.save"]) {
        NSString *wanted = [a[@"key"] isKindOfClass:NSString.class] ? a[@"key"] : @"";
        dispatch_async(KeychainQueue(), ^{
            [LBKeychain set:wanted.length ? wanted : nil account:@"ai-api-key"];
            NSString *stored = [LBKeychain get:@"ai-api-key"] ?: @"";
            if (![stored isEqualToString:[wanted stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet]]) {
                Finish(done, nil, UIError(@"Keychain 保存失败，请检查系统授权；API Key 未写入普通设置。"));
            } else { Finish(done, @{}, nil); }
        }); return;
    }
    if ([op isEqual:@"env.preview"] || [op isEqual:@"env.save"]) {
        LBEnvFile *file = [LBEnvFile parse:a[@"text"]];
        NSString *failure = nil;
        NSDictionary *values = a[@"values"];
        NSMutableDictionary *changes = [NSMutableDictionary dictionary];
        for (NSString *key in values) {
            id value = values[key];
            if (![key hasPrefix:@"PUBLIC_"] || ![value isKindOfClass:NSString.class]) { failure = @"只能修改公开配置字段。"; break; }
            if ([[file valueFor:key] isEqual:value]) continue;
            failure = [file updateValue:value forKey:key];
            if (failure) break;
            changes[key] = value;
        }
        if (!failure && file.validate.count) failure = [file.validate componentsJoinedByString:@"\n"];
        if (failure) { Finish(done,nil,UIError(failure)); return; }
        NSString *edited = file.publicSnapshotText;
        if ([op isEqual:@"env.preview"]) { Finish(done,EnvResult(edited,a[@"sha"],a[@"head"],a[@"repo"]),nil); return; }
        if (![a[@"repo"] isEqual:LBStore.repo] || ![a[@"sha"] length] || ![a[@"head"] length]) {
            Finish(done,nil,UIError(@"仓库已变化或缺少基准版本，请重新载入配置。")); return;
        }
        if (!changes.count) { Finish(done,@{},nil); return; }
        NSUInteger era = auth.identityEra;
        [LBGitHub.shared publishSiteConfigChanges:changes baseHead:a[@"head"] baseBlob:a[@"sha"]
            message:a[@"message"] ?: @"Update site configuration from longBlog macOS" done:^(NSString *sha, NSError *error){
            if (era == auth.identityEra && sha && !error) {
                envRequest++;
                [NSUserDefaults.standardUserDefaults removeObjectForKey:@"LBPublicEnvSnapshot"];
                [LBSiteData.shared didCommitEnv:edited commit:sha];
            }
            Finish(done,sha ? @{@"commit":sha, @"text":edited} : nil,error);
        }]; return;
    }
    if ([op isEqual:@"settings.folder"] || [op isEqual:@"settings.resetFolder"]) {
        // Barrier behind any in-flight list/load on the serial article queue so the folder never
        // changes underneath a scan; the store mutation itself stays on main like every reader.
        NSURL *url = a[@"url"];
        dispatch_async(ArticleQueue(), ^{
            dispatch_sync(dispatch_get_main_queue(), ^{
                NSError *error = nil; BOOL ok = YES;
                if (url) ok = [store setFolderURL:url error:&error]; else [store resetFolderToDefault];
                Finish(done, ok ? @{} : nil, error);
            });
        }); return;
    }
    if ([op isEqual:@"settings.save"]) {
        NSString *site = [a[@"site"] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        NSURL *siteURL = [NSURL URLWithString:site];
        if (site.length && (![siteURL.scheme isEqual:@"https"] || !siteURL.host.length || siteURL.user || siteURL.password || siteURL.query || siteURL.fragment)) {
            Finish(done,nil,UIError(@"站点 URL 必须是没有内嵌凭据的 HTTPS 地址。")); return;
        }
        NSString *hosts = a[@"hosts"] ?: @"";
        for (NSString *item in [hosts componentsSeparatedByString:@","]) {
            NSString *host = [item stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
            if (host.length && (host.length > 253 || [host rangeOfString:@"^[A-Za-z0-9](?:[A-Za-z0-9.-]*[A-Za-z0-9])?$" options:NSRegularExpressionSearch].location == NSNotFound)) {
                Finish(done,nil,UIError(@"证书监控只接受逗号分隔的域名。")); return;
            }
        }
        dashboardConnection++;
        [NSUserDefaults.standardUserDefaults removeObjectForKey:@"LBDashboardSnapshot"];
        LBStore.siteURL = site;
        [LBStore setCertHosts:hosts];
        [LBSiteData.shared resetConnection];
        Finish(done,@{},nil); return;
    }
    Finish(done,nil,UIError([@"未实现的 UI 操作：" stringByAppendingString:op]));
}
