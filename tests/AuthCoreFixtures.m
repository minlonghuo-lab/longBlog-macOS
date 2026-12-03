#import "LBAuth.h"
#import "LB.h"

// A fixture-only store keeps production Keychain items outside this test.
static NSString *storedSession;
NSString *const LBDefaultAPIBase = @"https://terminal.invalid/terminal-chat";
@implementation LBKeychain
+ (NSString *)get:(NSString *)account { return [self getWithoutPrompt:account]; }
+ (NSString *)getWithoutPrompt:(NSString *)account {
  NSCAssert([account isEqualToString:@"unified-auth-session-v1"], @"unified account only");
  return storedSession;
}
+ (void)set:(NSString *)value account:(NSString *)account {
  NSCAssert([account isEqualToString:@"unified-auth-session-v1"], @"unified account only");
  storedSession = [value copy];
}
+ (void)detach:(NSString *)account { [self set:nil account:account]; }
+ (BOOL)deleteLegacyOwnerCredentialsAllowingPrompt:(BOOL)allowPrompt {
  (void)allowPrompt;
  NSCAssert(NO, @"auth core must not run legacy credential migration");
  return NO;
}
@end

static void checkCallback(NSString *suffix, NSString *expected, BOOL accepts, NSInteger errorCode) {
  NSError *error = nil;
  NSString *code = @"previous";
  NSURL *url = [NSURL URLWithString:[LBAuthCallbackScheme stringByAppendingString:suffix]];
  BOOL result = [LBAuthSession validateCallbackURL:url expectedState:expected code:&code error:&error];
  NSCAssert(result == accepts && error.code == errorCode, @"callback classification");
  NSCAssert(accepts ? [code isEqualToString:@"once"] : code == nil, @"callback output cleared on failure");
}

int main(void) {
  @autoreleasepool {
    NSString *challenge = [LBAuthSession pkceChallengeForVerifier:@"dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk"];
    NSCAssert([challenge isEqualToString:@"E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM"], @"RFC 7636 S256 example");
    NSCAssert([[LBAuthSession normalizeHTTPSOrigin:@" https://OWNER.EXAMPLE:443/ "] isEqualToString:@"https://owner.example"], @"gateway normalization");
    for (NSString *unsafe in @[@"http://owner.example", @"https://user@owner.example", @"https://owner.example/path", @"https://owner.example?token=a"]) {
      NSCAssert([LBAuthSession normalizeHTTPSOrigin:unsafe] == nil, @"non-origin URLs rejected");
    }
    checkCallback(@":/callback?code=once&state=state", @"state", YES, 0);
    checkCallback(@":/callback?code=once&state=other", @"state", NO, LBAuthErrorInvalidCallback);
    checkCallback(@":/wrong?code=once&state=state", @"state", NO, LBAuthErrorInvalidCallback);
    checkCallback(@":/callback?code=once&state=state#fragment", @"state", NO, LBAuthErrorInvalidCallback);
    checkCallback(@":/callback?code=once&state=state&state=state", @"state", NO, LBAuthErrorInvalidCallback);
    checkCallback(@":/callback?code=once&state=state&error=access_denied", @"state", NO, LBAuthErrorInvalidCallback);
    checkCallback(@":/callback?error=owner_forbidden&state=state", @"state", NO, LBAuthErrorForbidden);
    checkCallback(@":/callback?error=access_denied&state=state", @"state", NO, LBAuthErrorCancelled);

    LBAuthSession *locked = [[LBAuthSession alloc] init];
    NSCAssert(!locked.signedIn && ![locked hasCapability:@"chat.owner"], @"no legacy account grants access");
    [locked getValidAccessToken:^(NSString *token, NSError *error) {
      NSCAssert(!token && error.code == LBAuthErrorNotSignedIn, @"no bearer without a session");
    }];
    NSData *bundle = [NSJSONSerialization dataWithJSONObject:@{
      @"gatewayOrigin": locked.gatewayOrigin, @"subject": @"fixture-subject", @"siteID": @"fixture-site",
      @"refreshToken": @"fixture-rotate", @"accessToken": @"fixture-bearer", @"sessionID": @"fixture-session",
      @"accessExpiresAt": @(NSDate.date.timeIntervalSince1970 + 900), @"publishIdentityID": @"fixture-publish",
      @"capabilities": @[@"chat.owner", @"github.publish"], @"featureFlags": @{@"chat_ticket_enabled": @NO}
    } options:0 error:nil];
    storedSession = [[NSString alloc] initWithData:bundle encoding:NSUTF8StringEncoding];
    LBAuthSession *authenticated = [[LBAuthSession alloc] init];
    NSCAssert(authenticated.signedIn && [authenticated hasCapability:@"github.publish"], @"verified session restored");
    NSCAssert(![authenticated hasCapability:@"chat.owner"], @"service flags narrow capabilities");
    [authenticated getValidAccessToken:^(NSString *token, NSError *error) {
      NSCAssert([token isEqualToString:@"fixture-bearer"] && !error, @"cached access credential");
    }];
    [authenticated invalidateAccessTokenIfCurrent:@"different-token"];
    NSCAssert(authenticated.currentImmediateAccessToken, @"unrelated failure cannot invalidate newer token");
    [authenticated invalidateAccessTokenIfCurrent:@"fixture-bearer"];
    NSCAssert(!authenticated.currentImmediateAccessToken, @"rejected token is no longer immediately usable");
    [authenticated performGatewayRaw:@"GET" path:@"@untrusted.example" query:nil body:nil contentType:nil idempotent:YES timeout:1
        completion:^(NSData *data, NSHTTPURLResponse *response, NSError *error) {
      NSCAssert(!data && !response && error.code == LBAuthErrorInvalidConfig, @"gateway paths are relative to the trusted service");
    }];
  }
  puts("AuthCoreFixtures: PKCE, callback verification, restored identity and gateway boundary passed");
  return 0;
}
