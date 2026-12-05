import Foundation
import ApplicationServices
import CoreGraphics

print("AXIsProcessTrusted=\(AXIsProcessTrusted())")
if #available(macOS 10.15, *) {
    print("CGPreflightScreenCaptureAccess=\(CGPreflightScreenCaptureAccess())")
}
// Post events require Accessibility; do not actually post anything.
print("CGPreflightPostEventAccess=\(CGPreflightPostEventAccess())")
