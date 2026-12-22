import Foundation
import CryptoKit

let info = NSDictionary(contentsOfFile: "App/Info.plist")!
let key = try Curve25519.Signing.PublicKey(rawRepresentation: Data(base64Encoded: info["SUPublicEDKey"] as! String)!)
func verify(_ path: String, _ signature: String) throws {
    let data = try Data(contentsOf: URL(fileURLWithPath: path))
    guard key.isValidSignature(Data(base64Encoded: signature)!, for: data) else { fatalError("Invalid signature: " + path) }
    print("Verified", path)
}
let site = "build/site/"
let win = site + "windows.json"
try verify(win, String(contentsOfFile: win + ".sig", encoding: .utf8))
let update = try JSONSerialization.jsonObject(with: Data(contentsOf:URL(fileURLWithPath:win))) as! [String:String]
try verify("build/dist/Naifrog-Windows-x64.exe", update["Signature"]!)
let xml = try XMLDocument(contentsOf: URL(fileURLWithPath:site + "appcast.xml"))
let enclosure = try xml.nodes(forXPath:"//enclosure").first as! XMLElement
try verify("build/dist/Naifrog-universal.dmg", enclosure.attribute(forName:"sparkle:edSignature")!.stringValue!)
let raw = try Data(contentsOf: URL(fileURLWithPath: site + "appcast.xml"))
let marker = Data("<!-- sparkle-signatures:".utf8)
let split = raw.range(of: marker, options: .backwards)!.lowerBound
let trailer = String(decoding: raw[split...], as: UTF8.self)
let signature = trailer.components(separatedBy: "edSignature: ")[1].prefix(88)
precondition(key.isValidSignature(Data(base64Encoded: String(signature))!, for: raw.prefix(split)))
print("Verified appcast.xml")
