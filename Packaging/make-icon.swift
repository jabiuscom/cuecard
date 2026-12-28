// 앱 아이콘을 그린다:  swift Packaging/make-icon.swift <나올 PNG 경로>
// 뜻: 어두운 화면 위쪽, 카메라 바로 아래에 뜬 청록 큐카드. 주황 지시 딱지 하나와 읽을 말 두 줄.
// icns 로 바꾸기: AppIcon.iconset 폴더에 sips -z 로 16, 32, 128, 256, 512 와 그 두 배 크기를 뽑은 뒤
//   iconutil -c icns AppIcon.iconset -o Packaging/AppIcon.icns
import AppKit

let S: CGFloat = 1024
let cs = CGColorSpace(name: CGColorSpace.sRGB)!
let ctx = CGContext(data: nil, width: Int(S), height: Int(S), bitsPerComponent: 8, bytesPerRow: 0, space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor { CGColor(colorSpace: cs, components: [r / 255, g / 255, b / 255, a])! }
func gradient(_ a: CGColor, _ b: CGColor, from: CGPoint, to: CGPoint) {
    ctx.drawLinearGradient(CGGradient(colorsSpace: cs, colors: [a, b] as CFArray, locations: [0, 1])!, start: from, end: to, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
}
func rounded(_ r: CGRect, _ radius: CGFloat) -> CGPath { CGPath(roundedRect: r, cornerWidth: radius, cornerHeight: radius, transform: nil) }
func bar(_ r: CGRect, _ color: CGColor) { ctx.addPath(rounded(r, r.height / 2)); ctx.setFillColor(color); ctx.fillPath() }

// 바탕: 맥 아이콘 격자(1024 안의 824 둥근 사각형). 앱 화면과 같은 어두운 색.
let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 24, color: rgb(0, 0, 0, 0.3))
ctx.addPath(rounded(tile, 186)); ctx.setFillColor(rgb(26, 26, 29)); ctx.fillPath()
ctx.restoreGState()
ctx.saveGState()
ctx.addPath(rounded(tile, 186)); ctx.clip()
gradient(rgb(46, 46, 53), rgb(14, 14, 16), from: CGPoint(x: 512, y: 924), to: CGPoint(x: 512, y: 100))
// 위쪽에 은은한 빛
gradient(rgb(255, 255, 255, 0.10), rgb(255, 255, 255, 0), from: CGPoint(x: 512, y: 924), to: CGPoint(x: 512, y: 600))
ctx.restoreGState()
// 어두운 배경 위에서도 테두리가 보이게 가는 선
ctx.addPath(rounded(tile.insetBy(dx: 2, dy: 2), 184)); ctx.setStrokeColor(rgb(255, 255, 255, 0.07)); ctx.setLineWidth(4); ctx.strokePath()

// 카메라: 위쪽 가운데의 작은 렌즈
let lens = CGPoint(x: 512, y: 850)
ctx.addEllipse(in: CGRect(x: lens.x - 26, y: lens.y - 26, width: 52, height: 52)); ctx.setFillColor(rgb(8, 8, 10)); ctx.fillPath()
ctx.addEllipse(in: CGRect(x: lens.x - 26, y: lens.y - 26, width: 52, height: 52)); ctx.setStrokeColor(rgb(255, 255, 255, 0.22)); ctx.setLineWidth(5); ctx.strokePath()
ctx.addEllipse(in: CGRect(x: lens.x - 9, y: lens.y - 9, width: 18, height: 18)); ctx.setFillColor(rgb(33, 204, 214, 0.9)); ctx.fillPath()

// 뒤에 겹친 카드: 큐카드는 여러 장이다
let card = CGRect(x: 202, y: 282, width: 620, height: 470)
ctx.saveGState()
ctx.translateBy(x: card.midX, y: card.midY); ctx.rotate(by: -6.5 * .pi / 180); ctx.translateBy(x: -card.midX, y: -card.midY)
ctx.addPath(rounded(card.offsetBy(dx: 8, dy: -30), 66)); ctx.setFillColor(rgb(15, 112, 122)); ctx.fillPath()
ctx.restoreGState()

// 앞 카드: 청록
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -14), blur: 34, color: rgb(0, 0, 0, 0.45))
ctx.addPath(rounded(card, 66)); ctx.setFillColor(rgb(33, 204, 214)); ctx.fillPath()
ctx.restoreGState()
ctx.saveGState()
ctx.addPath(rounded(card, 66)); ctx.clip()
gradient(rgb(86, 230, 234), rgb(18, 172, 186), from: CGPoint(x: card.minX, y: card.maxY), to: CGPoint(x: card.maxX, y: card.minY))
ctx.restoreGState()

// 지시 딱지(주황)와 그 옆의 가는 지시 글
let chip = CGRect(x: 262, y: 624, width: 178, height: 76)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -5), blur: 12, color: rgb(0, 60, 70, 0.35))
ctx.addPath(rounded(chip, 24)); ctx.setFillColor(rgb(250, 184, 66)); ctx.fillPath()
ctx.restoreGState()
bar(CGRect(x: chip.minX + 36, y: chip.midY - 10, width: chip.width - 72, height: 20), rgb(20, 16, 6, 0.6))
bar(CGRect(x: chip.maxX + 30, y: chip.midY - 14, width: 236, height: 28), rgb(8, 44, 50, 0.42))

// 읽을 말 두 줄
let ink = rgb(10, 28, 32, 0.9)
bar(CGRect(x: 262, y: 486, width: 500, height: 70), ink)
bar(CGRect(x: 262, y: 362, width: 336, height: 70), ink)

let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "icon.png"
try! NSBitmapImageRep(cgImage: ctx.makeImage()!).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
