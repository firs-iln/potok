// Verify a published Sparkle feed and the corresponding archive without the signing key.
import Foundation
import CryptoKit

func require(_ condition: Bool, _ message: String) {
    if !condition {
        FileHandle.standardError.write(Data(("Update validation failed: " + message + "\n").utf8))
        exit(1)
    }
}

func readKey(_ value: String) -> Data {
    guard let data = Data(base64Encoded: value) else { require(false,"invalid base64"); exit(1) }
    return data
}

require(CommandLine.arguments.count == 4, "usage: VerifyUpdate Info.plist appcast.xml Potok.zip")
let inputs = CommandLine.arguments.dropFirst().map { URL(fileURLWithPath:$0) }
let info = try PropertyListSerialization.propertyList(from:Data(contentsOf:inputs[0]),format:nil) as! [String:Any]
let key = try Curve25519.Signing.PublicKey(rawRepresentation:readKey(info["SUPublicEDKey"] as! String))
let version = info["CFBundleShortVersionString"] as! String
let name = "Potok-\(version)-macOS-arm64.zip"
let base = "https://github.com/firs-iln/potok/releases/"
require(info["SUFeedURL"] as? String == base + "latest/download/appcast.xml", "wrong feed")
for flag in ["SURequireSignedFeed","SURequireFeedBundleIdentifier","SUVerifyUpdateBeforeExtraction"] {
    require(info[flag] as? Bool == true,flag)
}

let xml = try Data(contentsOf:inputs[1])
guard let trailer = xml.range(of:Data("<!-- sparkle-signatures:\n".utf8),options:.backwards) else {
    require(false,"no feed signature"); exit(1)
}
let message = xml.prefix(upTo:trailer.lowerBound)
let fields = String(decoding:xml[trailer.upperBound...],as:UTF8.self).split(separator:"\n")
require(fields.count == 3 && fields[0].hasPrefix("edSignature: ") && fields[1] == "length: \(message.count)" && fields[2] == "-->", "invalid signature trailer")
let feedSignature = readKey(String(fields[0].dropFirst("edSignature: ".count)))
require(key.isValidSignature(feedSignature,for:message),"invalid feed signature")

let doc = try XMLDocument(data:message,options:[.nodeLoadExternalEntitiesNever])
func child(_ parent:XMLElement, _ tag:String) -> XMLElement {
    let elements = parent.children?.compactMap { $0 as? XMLElement }.filter { $0.name == tag } ?? []
    require(elements.count == 1, "expected one " + tag)
    return elements[0]
}
let channel = child(doc.rootElement()!,"channel")
require(child(channel,"sparkle:bundleIdentifier").stringValue == info["CFBundleIdentifier"] as? String,"wrong bundle identifier")
let item = child(channel,"item")
for (tag,field) in [("version","CFBundleVersion"),("shortVersionString","CFBundleShortVersionString"),("minimumSystemVersion","LSMinimumSystemVersion")] {
    require(child(item,"sparkle:" + tag).stringValue == info[field] as? String, "wrong " + field)
}
require(child(item,"sparkle:hardwareRequirements").stringValue == "arm64", "wrong architecture")
let enclosure = child(item,"enclosure")
require(enclosure.attribute(forName:"url")?.stringValue == base + "download/v\(version)/" + name, "wrong download URL")
let archive = try Data(contentsOf:inputs[2],options:.mappedIfSafe)
require(enclosure.attribute(forName:"length")?.stringValue == String(archive.count),"wrong archive size")
let signature = readKey(enclosure.attributes?.first { $0.name == "sparkle:edSignature" }?.stringValue ?? "")
require(key.isValidSignature(signature,for:archive),"invalid ZIP signature")
print("OK · signed appcast and archive for Поток \(version)")
