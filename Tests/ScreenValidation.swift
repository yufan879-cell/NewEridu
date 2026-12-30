import CoreGraphics
import Foundation

enum ScreenValidation {
    static var checked = 0
    static func check(_ label: String, _ result: Bool) {
        guard result else { print("FAIL", label); exit(1) }
        checked += 1
        print("通过", label)
    }
    static func run() {
        print("多屏坐标模拟")
        let home = CGRect(x: 0, y: 42, width: 1440, height: 818)
        let left = CGRect(x: -1920, y: -180, width: 1920, height: 1050)
        let right = CGRect(x: 1440, y: 50, width: 1220, height: 890)
        let upper = CGRect(x: -30, y: 900, width: 1400, height: 810)
        let lower = CGRect(x: -45, y: -960, width: 1400, height: 940)
        let screens = [home, left, right, upper, lower]
        let dock = CGRect(x: 1028, y: 54, width: 400, height: 500)
        func fit(_ rect: CGRect, _ list: [CGRect]? = nil, _ main: CGRect? = nil) -> CGRect {
            ScreenLayout.constrained(rect, screens: list ?? screens, primary: main ?? home)
        }
        func pet(_ x: CGFloat, _ y: CGFloat) -> CGRect { CGRect(x: x, y: y, width: 400, height: 500) }
        for (label, rect, display) in [("左", pet(-1300, 10), left),("右", pet(1640, 300), right),
                                       ("上", pet(44, 1140), upper),("下", pet(6, -900), lower)] {
            check(label + "屏原位保持", fit(rect) == rect)
            check(label + "屏断开，回主屏右下角", fit(rect, screens.filter { $0 != display }) == dock)
        }
        check("交叠较多落左屏", fit(pet(-230, 190)) == pet(-400, 190))
        check("交叠较多落主屏", fit(pet(-180, 190)) == pet(0, 190))
        check("交叠相同时优先主屏", fit(pet(-200, 170), [left, home]) == pet(0, 170))
        check("负 Y 交叠较多落下屏", fit(pet(200, -300)) == pet(200, -520))
        check("上屏边缘夹取", fit(pet(50, 1560)) == pet(50, 1210))
        check("右屏边缘夹取", fit(pet(2400, 60)) == pet(2260, 60))
        check("Dock 和菜单栏避让", fit(pet(20, -5), [home]) == pet(20, 42) && fit(pet(215, 375), [home]) == pet(215, 360))
        check("仅触边视为离屏", fit(pet(1440, 42), [home]) == dock)
        check("分辨率变小，保留尚有交叠的原位置", fit(pet(670, 270), [CGRect(x: 0, y: 0, width: 800, height: 600)]) == pet(400, 100))
        let tiny = CGRect(x: -250, y: -50, width: 180, height: 150)
        let compact = fit(pet(-270, -60), [tiny], tiny)
        check("小屏等比缩放", tiny.contains(compact) && compact.width == 120 && compact.height == 150)
        check("负坐标主屏召回", fit(pet(4000, 1200), [left], left) == pet(-412, -168))
        check("有效主屏且没有其他屏幕", fit(pet(4000, 4000), []) == dock)
        check("屏幕列表暂空仍保留主屏内坐标",fit(pet(320, 120), []) == pet(320, 120))
        check("屏幕切换时短暂清空列表", fit(pet(-355, 84), [], .zero) == pet(-355, 84))
        check("忽略无效屏幕", fit(pet(-1000, 25), [.null, .infinite, .zero, home]) == dock)
        check("异常偏好位置恢复为有限坐标", fit(CGRect(x: CGFloat.nan, y: CGFloat.infinity, width: 400, height: 500)) == dock)
        var total = 0
        for x in stride(from: -3000, through: 3500, by: 77) {
            for y in stride(from: -2000, through: 2500, by: 109) {
                for size: CGFloat in [1, 136.25, 950, 1370, 8000] {
                    let start = CGRect(x: CGFloat(x), y: CGFloat(y), width: size * 0.71, height: size)
                    let after = fit(start)
                    let repeatResult = fit(after)
                    precondition(screens.contains(where: { $0.insetBy(dx: -0.0001, dy: -0.0001).contains(after) }))
                    precondition(abs(after.width / after.height - 0.71) < 0.00001)
                    precondition(abs(repeatResult.minX - after.minX) < 0.00001 && abs(repeatResult.minY - after.minY) < 0.00001)
                    total += 1
                }
            }
        }
        print("固定场景", checked, "网格组合", total, "全部满足完整可见、比例稳定和重复调用位置不变")
    }
}
