#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import "fishhook.h"
#import <arpa/inet.h>
#import <netdb.h>

static NSString *customIP = nil;
static int customUDPPort = 20013;

// ១. អាន Config ពី Documents Folder
static void loadConfig() {
    NSString *documentsPath = [NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES) firstObject];
    NSString *configPath = [documentsPath stringByAppendingPathComponent:@"redirect_config.json"];
    
    if ([[NSFileManager defaultManager] fileExistsAtPath:configPath]) {
        NSData *data = [NSData dataWithContentsOfFile:configPath];
        NSDictionary *json = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
        if (json) {
            customIP = json[@"ip"];
            customUDPPort = [json[@"udp_port"] intValue];
            NSLog(@"[Redirector] Loaded Config: IP=%@, UDP=%d", customIP, customUDPPort);
        }
    } else {
        customIP = @"192.168.1.241"; // ដាក់ IP របស់អ្នកនៅទីនេះ បើគ្មាន File
        NSLog(@"[Redirector] No config found. Using default: %@", customIP);
    }
}

// ២. Hook getaddrinfo (សម្រាប់ប្តូរ Domain ទៅ IP)
int (*orig_getaddrinfo)(const char *nodename, const char *servname, const struct addrinfo *hints, struct addrinfo **res);
int my_getaddrinfo(const char *nodename, const char *servname, const struct addrinfo *hints, struct addrinfo **res) {
    if (nodename && customIP) {
        NSString *nodeStr = [NSString stringWithUTF8String:nodename];
        if ([nodeStr containsString:@"roslegacy.net"]) {
            NSLog(@"[Redirector] Intercepted getaddrinfo: %@ -> %@", nodeStr, customIP);
            return orig_getaddrinfo([customIP UTF8String], servname, hints, res);
        }
    }
    return orig_getaddrinfo(nodename, servname, hints, res);
}

// ៣. Hook connect (សម្រាប់ប្តូរ IP និង Port)
int (*orig_connect)(int socket, const struct sockaddr *address, socklen_t address_len);
int my_connect(int socket, const struct sockaddr *address, socklen_t address_len) {
    if (address && address->sa_family == AF_INET) {
        struct sockaddr_in *addr_in = (struct sockaddr_in *)address;
        int port = ntohs(addr_in->sin_port);
        
        if (port == 20013 || port == 20015) {
            struct sockaddr_in new_addr = *addr_in;
            inet_pton(AF_INET, [customIP UTF8String], &new_addr.sin_addr);
            new_addr.sin_port = htons(customUDPPort);
            NSLog(@"[Redirector] Intercepted connect: Port %d -> %@:%d", port, customIP, customUDPPort);
            return orig_connect(socket, (const struct sockaddr *)&new_addr, sizeof(new_addr));
        }
    }
    return orig_connect(socket, address, address_len);
}

// ៤. Hook NSURLSession (សម្រាប់ HTTP/HTTPS)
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
    if (originalURL && customIP) {
        NSURLComponents *components = [NSURLComponents componentsWithURL:originalURL resolvingAgainstBaseURL:NO];
        components.host = customIP; // ប្តូរទៅ IP របស់អ្នក
        
        NSMutableURLRequest *newRequest = [request mutableCopy];
        newRequest.URL = components.URL;
        NSLog(@"[Redirector] Swizzled NSURLSession: %@ -> %@", originalURL.absoluteString, newRequest.URL.absoluteString);
        
        return [self redirect_dataTaskWithRequest:newRequest completionHandler:completionHandler];
    }
    return [self redirect_dataTaskWithRequest:request completionHandler:completionHandler];
}
@end

// ៥. Constructor ពេល Dylib ត្រូវ Load
__attribute__((constructor))
static void initialize_redirector() {
    loadConfig();
    struct rebinding rebindings[] = {
        {"getaddrinfo", my_getaddrinfo, (void *)&orig_getaddrinfo},
        {"connect", my_connect, (void *)&orig_connect}
    };
    rebind_symbols(rebindings, 2);
    NSLog(@"[Redirector] Injected and hooked successfully!");
}
