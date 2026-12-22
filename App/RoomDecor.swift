import AppKit

// The wall decorations share the room's pixel scale. Dots leave the wall visible.
struct RoomDecor {
    private let image: NSImage

    private init(_ pixels: String, colors: [Character: Int] = [:]) {
        let rows = pixels.split(separator: "\n")
        let width = rows[0].count
        precondition(rows.allSatisfy { $0.count == width })
        let size = CGSize(width: width, height: rows.count)
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: rows.count,
                                      bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                      colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        let bytes = bitmap.bitmapData!
        for (y, row) in rows.enumerated() {
            for (x, pixel) in row.enumerated() {
                let offset = y * bitmap.bytesPerRow + 4 * x
                let rgb = colors[pixel] ?? Self.palette[pixel] ?? 0
                bytes[offset] = UInt8(rgb >> 16)
                bytes[offset + 1] = UInt8((rgb >> 8) & 255)
                bytes[offset + 2] = UInt8(rgb & 255)
                bytes[offset + 3] = pixel == "." ? 0 : 255
            }
        }
        image = NSImage(size: size)
        image.addRepresentation(bitmap)
    }

    static let window = RoomDecor("""
    ..################################################..
    ..#WWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWW#..
    ..#WooooooooooooooooooooooooooooooooooooooooooooD#..
    ..#WoDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDod#..
    ..#WoD..................DWod..................Dod#..
    ..#WoD..................DWod..................Dod#..
    ..#WoD..................DWod..................Dod#..
    ..#WoD..................DWod..................Dod#..
    ..#WoD..................DWod..................Dod#..
    ..#WoD..................DWod..................Dod#..
    ..#WoD..................DWod..................Dod#..
    ..#WoD..................DWod..................Dod#..
    ..#WoD..................DWod..................Dod#..
    ..#WoD..................DWod..................Dod#..
    ..#WoD..................DWod..................Dod#..
    ..#WoD..................DWod..................Dod#..
    ..#WoD..................DWod..................Dod#..
    ..#WoD..................DWod..................Dod#..
    ..#WoD..................DWod..................Dod#..
    ..#WoD..................DWod..................Dod#..
    ..#WoD..................DWod..................Dod#..
    ..#WoD..................DWod..................Dod#..
    ..#WoD..................DWod..................Dod#..
    ..#WoD..................DWod..................Dod#..
    ..#WoD..................DWod..................Dod#..
    ..#WoD..................DWod..................Dod#..
    ..#WoDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDod#..
    ..#WWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWod#..
    .##################################################.
    #WWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWW#
    #oooooooooooooooooooooooooooooooooooooooooooooooooo#
    .DDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDD.
    ...~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~...
    """, colors: ["#": 0x252522, "D": 0x514F49, "d": 0x77746C, "o": 0xE6E0D3, "W": 0xFFFCF3, "~": 0xA3A097])

    static let shelf = RoomDecor("""
    ....................................tt..............
    ...................................tggt...tttt......
    ...................................tggt..tgggt......
    ....................................tgt.tgggt.......
    ...............................ttt..ttttggtt........
    ....####.......................tggtt..tttt..........
    ....#rr#....###.................tggtt.t..ttttt......
    ....#rr#####bb#...##.............tttttt.tgggggt.....
    ....#WW#Woo#bb#..#WW#................ttt.ttttt......
    ....#rr#Woo#cc#..#WW#...........###########.........
    ....#rr#Woo#bb#...#WW#..........#WWWWWWWWd#.........
    ....#rr#Wdd#bb#...#oo#...........#WWWWWWd#..........
    ....#rr#Woo#bb#....#WW#..........#WWWWWWd#..........
    ....#WW#Woo#cc#....#WW#...........#oooood#..........
    ....#rr#Woo#bb#.....#WW#..........#oooood#..........
    ....############....####..........########..........
    .##################################################.
    .#WWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWW#.
    .#oooooooooooooooooooooooooooooooooooooooooooooood#.
    .#dddddddddddddddddddddddddddddddddddddddddddddddd#.
    ..################################################..
    ...~~~#dddo#~~~~~~~~~~~~~~~~~~~~~~~~~~~~~#dddo#~~~..
    ......#ddo#..............................#ddo#......
    ......#do#...............................#do#.......
    ......###................................###........
    """)

    private static let palette: [Character: Int] = [
        "#": 0x634836, "D": 0x8c5838, "d": 0xa66d45, "o": 0xcf935c, "W": 0xf7d7a2,
        "s": 0x89c5d9, "a": 0xb7dfe0, "C": 0xfff4d7, "c": 0xe0ebdc, "h": 0x82b8ad,
        "g": 0x739b64, "t": 0x416958, "b": 0x527784, "r": 0xb45e41, "~": 0x7c9f90
    ]

    func draw(at center: CGPoint, unit: CGFloat) {
        let size = CGSize(width: image.size.width * unit, height: image.size.height * unit)
        let rect = CGRect(x: center.x - size.width / 2, y: center.y - size.height / 2,
                          width: size.width, height: size.height)
        image.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1,
                   respectFlipped: true, hints: [.interpolation: NSImageInterpolation.none])
    }
}
