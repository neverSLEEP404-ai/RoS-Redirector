#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <WebKit/WebKit.h>
#import <UIKit/UIKit.h>
#import "fishhook.h"
#import <arpa/inet.h>
#import <netdb.h>
#import <sys/socket.h>

static NSString *customIP = @"192.168.1.241"; // IP កុំព្យូទ័ររបស់អ្នក
static int customUDPPort = 20013;

void sendLogToServer(NSString *type, NSString *data) {
    if (!data || [data containsString:customIP]) return;
    
    NSString *encodedData = [data stringByAddingPercentEncodingWithAllowedCharacters:[NSCharacterSet URLQueryAllowedCharacterSet]];
    NSString *logUrlStr = [NSString stringWithFormat:@"http://%@/log?type=%@&data=%@", customIP, type, encodedData];
    NSURL *logUrl = [NSURL URLWithString:logUrlStr];
    
    if (logUrl) {
        NSURLSessionDataTask *task = [[NSURLSession sharedSession] dataTaskWithURL:logUrl];
        [task resume];
    }
}

BOOL isGameDomain(NSString *host) {
    if (!host) return NO;
    return [host containsString:@"mirae-labs.com"] || 
           [host containsString:@"roslegacy.net"] || 
           [host containsString:@"roskhmer.net"] ||
           [host containsString:@"net.roskhmer.net"];
}

// ១. Hook getaddrinfo (DNS)
int (*orig_getaddrinfo)(const char *nodename, const char *servname, const struct addrinfo *hints, struct addrinfo **res);
int my_getaddrinfo(const char *nodename, const char *servname, const struct addrinfo *hints, struct addrinfo **res) {
    if (nodename && customIP) {
        NSString *nodeStr = [NSString stringWithUTF8String:nodename];
        if (isGameDomain(nodeStr)) {
            sendLogToServer(@"DNS", nodeStr);
            return orig_getaddrinfo([customIP UTF8String], servname, hints, res);
        }
    }
    return orig_getaddrinfo(nodename, servname, hints, res);
}

// ២. Hook connect (UDP Game Server)
int (*orig_connect)(int socket, const struct sockaddr *address, socklen_t address_len);
int my_connect(int socket, const struct sockaddr *address, socklen_t address_len) {
    if (address && address->sa_family == AF_INET) {
        struct sockaddr_in *addr_in = (struct sockaddr_in *)address;
        int port = ntohs(addr_in->sin_port);
        
        if (port == 20013 || port == 20015) {
            struct sockaddr_in new_addr = *addr_in;
            inet_pton(AF_INET, [customIP UTF8String], &new_addr.sin_addr);
            new_addr.sin_port = htons(customUDPPort);
            sendLogToServer(@"CONNECT", [NSString stringWithFormat:@"Port %d -> %d", port, customUDPPort]);
            return orig_connect(socket, (const struct sockaddr *)&new_addr, sizeof(new_addr));
        }
    }
    return orig_connect(socket, address, address_len);
}

// ៣. Hook NSURLSession
@implementation NSURLSession (Redirector)
+ (void)load {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        Class class = [self class];
        SEL originalSelector = @selector(dataTaskWithRequest:completionHandler:);
        SEL swizzledSelector = @selector(redirect_dataTaskWithRequest:completionHandler:);
        Method originalMethod = class_getInstanceMethod(class, originalSelector);
        Method swizzledMethod = class_getInstanceMethod(class, swizzledSelector);
        method_exchangeImplementations(originalMethod, swizzledMethod);
    });
}
- (NSURLSessionDataTask *)redirect_dataTaskWithRequest:(NSURLRequest *)request completionHandler:(void (^)(NSData *data, NSURLResponse *response, NSError *error))completionHandler {
    NSURL *originalURL = request.URL;
    if (originalURL && isGameDomain(originalURL.host)) {
        NSURLComponents *components = [NSURLComponents componentsWithURL:originalURL resolvingAgainstBaseURL:NO];
        components.host = customIP;
        if ([components.scheme isEqualToString:@"https"]) { components.scheme = @"http"; }
        NSMutableURLRequest *newRequest = [request mutableCopy];
        newRequest.URL = components.URL;
        sendLogToServer(@"NSURLSession", originalURL.absoluteString);
        return [self redirect_dataTaskWithRequest:newRequest completionHandler:completionHandler];
    }
    return [self redirect_dataTaskWithRequest:request completionHandler:completionHandler];
}
@end

// ៤. Hook WKWebView (Framework ថ្មី)
@implementation WKWebView (Redirector)
+ (void)load {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        Class class = [self class];
        SEL originalSelector = @selector(loadRequest:);
        SEL swizzledSelector = @selector(redirect_loadRequest:);
        Method originalMethod = class_getInstanceMethod(class, originalSelector);
        Method swizzledMethod = class_getInstanceMethod(class, swizzledSelector);
        method_exchangeImplementations(originalMethod, swizzledMethod);
    });
}
- (WKNavigation *)redirect_loadRequest:(NSURLRequest *)request {
    sendLogToServer(@"WKWebView_RAW", request.URL.absoluteString); // បង្ហាញរាល់ URL ទាំងអស់
    NSURL *originalURL = request.URL;
    if (originalURL && isGameDomain(originalURL.host)) {
        NSURLComponents *components = [NSURLComponents componentsWithURL:originalURL resolvingAgainstBaseURL:NO];
        components.host = customIP;
        if ([components.scheme isEqualToString:@"https"]) { components.scheme = @"http"; }
        NSMutableURLRequest *newRequest = [request mutableCopy];
        newRequest.URL = components.URL;
        sendLogToServer(@"WKWebView", originalURL.absoluteString);
        return [self redirect_loadRequest:newRequest];
    }
    return [self redirect_loadRequest:request];
}
@end

// ៥. Hook UIWebView (Framework ចាស់)
@interface UIWebView (Redirector)
@end
@implementation UIWebView (Redirector)
+ (void)load {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        Class class = [self class];
        SEL originalSelector = @selector(loadRequest:);
        SEL swizzledSelector = @selector(redirect_loadRequest:);
        Method originalMethod = class_getInstanceMethod(class, originalSelector);
        Method swizzledMethod = class_getInstanceMethod(class, swizzledSelector);
        method_exchangeImplementations(originalMethod, swizzledMethod);
    });
}
- (void)redirect_loadRequest:(NSURLRequest *)request {
    sendLogToServer(@"UIWebView_RAW", request.URL.absoluteString); // បង្ហាញរាល់ URL ទាំងអស់
    NSURL *originalURL = request.URL;
    if (originalURL && isGameDomain(originalURL.host)) {
        NSURLComponents *components = [NSURLComponents componentsWithURL:originalURL resolvingAgainstBaseURL:NO];
        components.host = customIP;
        if ([components.scheme isEqualToString:@"https"]) { components.scheme = @"http"; }
        NSMutableURLRequest *newRequest = [request mutableCopy];
        newRequest.URL = components.URL;
        sendLogToServer(@"UIWebView", originalURL.absoluteString);
        [self redirect_loadRequest:newRequest];
        return;
    }
    [self redirect_loadRequest:request];
}
@end

__attribute__((constructor))
static void initialize_redirector() {
    struct rebinding rebindings[] = {
        {"getaddrinfo", my_getaddrinfo, (void *)&orig_getaddrinfo},
        {"connect", my_connect, (void *)&orig_connect}
    };
    rebind_symbols(rebindings, 2);
}
