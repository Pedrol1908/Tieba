import Foundation

func testThemePalette() {
    precondition(NightPalette.allCases.map(\.rawValue) == ["blue_dark","grey_dark","amoled_dark"])
    precondition(NightPalette.allCases.map { $0.sample(card:false).hex } == ["#17212B","#202020","#000000"])
    precondition(NightPalette.allCases.map { $0.sample(card:true).hex } == ["#202B37","#2A2A2A","#101010"])
    print("PASS: upstream night palette names and six sRGB surfaces")
    precondition(ThemePalette.Group.allCases.count == 5 && ThemePalette.tones.count == 13)
    let seeds:[(Double,Double,Double)] = [(0.0,0.45,1.0),(1,0,0),(0,1,0),(1,1,1),(0,0,0),(-0.1,1.3,0.5)]
    for seed in seeds {
        let colors = ThemePalette(red:seed.0,green:seed.1,blue:seed.2)
        for group in ThemePalette.Group.allCases {
            var last = 2.0
            for tone in ThemePalette.tones {
                let c = colors.swatch(group,tone)
                let channels = [c.red,c.green,c.blue]
                precondition(channels.allSatisfy { (0...1).contains($0) } && c.hex.count == 7)
                let linear = channels.map { $0 <= 0.04045 ? $0/12.92 : pow(($0+0.055)/1.055,2.4) }
                let y = 0.2126729*linear[0] + 0.7151522*linear[1] + 0.0721750*linear[2]
                precondition(y < last)
                last = y
                if tone == 100 { precondition(c.hex == "#FFFFFF") }
                if tone == 0 { precondition(c.hex == "#000000") }
            }
        }
    }
    print("PASS: five color ranges, 65 tonal stops, sRGB bounds and monotone luminance")
}
